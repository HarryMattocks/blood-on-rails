// The Linux host: calls the core, keeps its state and performs effects. See docs/PROTOCOL.md.
#include "core.h"
#include "host.h"
#include <libsoup/soup.h>
#include <string.h>
#include <sys/random.h>

#define REDRAW 4294967295u

static const char css[] =
  ".bor-title{font-size:1.75em;font-weight:700;}"
  ".bor-heading{font-size:1.25em;font-weight:600;}"
  ".bor-caption{font-size:0.875em;}"
  ".bor-bold{font-weight:700;}"
  ".bor-muted{opacity:0.7;}"
  ".bor-strike{text-decoration-line:line-through;}"
  ".bor-page{padding-top:16px;}"
  ".bor-tabs,.bor-tabs>header,.bor-tabs>stack{background:none;}";

typedef struct {
  GBytes *state;
  JsonNode *frame;
} Frame;

static Frame current;
static GtkWidget *window;
static SoupSession *session;

// ---- Core

static void frame_clear(Frame *frame) {
  g_clear_pointer(&frame->state, g_bytes_unref);
  g_clear_pointer(&frame->frame, json_node_unref);
}

// Runs bor_step, or bor_start when state is NULL. FALSE means the core trapped.
static gboolean call_core(GBytes *state, guint32 target, const char *value, Frame *next) {
  static guint8 *out;
  static gsize size = 65536;
  if (!out) out = g_malloc(size);
  g_autoptr(GDateTime) now = g_date_time_new_now_local();
  guint64 ms = g_get_real_time() / 1000, seed = 0;
  gint32 zone = g_date_time_get_utc_offset(now) / G_TIME_SPAN_MINUTE;
  if (getrandom(&seed, sizeof seed, 0) != sizeof seed) seed = ms;
  gsize state_size = 0;
  const guint8 *bytes = state ? g_bytes_get_data(state, &state_size) : NULL;

  guint64 length;
  while (TRUE) {
    length = state ? bor_step(bytes, state_size, target, (const guint8 *)value, strlen(value), ms, zone, seed, out, size)
                   : bor_start(ms, zone, seed, out, size);
    if (length <= size) break;
    size = length;
    out = g_realloc(out, size);
  }
  if (length < 4) {
    const char *message = blood_last_trap_msg();
    g_warning("core trapped: %s", message ? message : "no message");
    return FALSE;
  }
  guint32 split;
  memcpy(&split, out, 4);
  split = GUINT32_FROM_LE(split);
  if (split > length - 4) {
    g_warning("core sent a broken frame");
    return FALSE;
  }
  g_autoptr(GError) error = NULL;
  g_autoptr(JsonParser) parser = json_parser_new();
  const char *json = (const char *)out + 4 + split;
  if (!json_parser_load_from_data(parser, json, length - 4 - split, &error) || !JSON_NODE_HOLDS_OBJECT(json_parser_get_root(parser))) {
    g_warning("core sent bad JSON: %s", error ? error->message : "not an object");
    return FALSE;
  }
  next->state = g_bytes_new(out + 4, split);
  next->frame = json_parser_steal_root(parser);
  return TRUE;
}

// ---- State

static char *state_file(void) {
  return g_build_filename(g_get_user_state_dir(), BOR_APP_ID, "state", NULL);
}

static void save_state(GBytes *state) {
  g_autofree char *path = state_file(), *folder = g_path_get_dirname(path);
  g_autoptr(GError) error = NULL;
  gsize size;
  const char *data = g_bytes_get_data(state, &size);
  g_mkdir_with_parents(folder, 0700);
  if (!g_file_set_contents_full(path, data, size, G_FILE_SET_CONTENTS_CONSISTENT, 0600, &error)) g_warning("state not saved: %s", error->message);
}

static GBytes *load_state(void) {
  g_autofree char *path = state_file();
  char *data;
  gsize size;
  return g_file_get_contents(path, &data, &size, NULL) ? g_bytes_new_take(data, size) : NULL;
}

// ---- Fetch

typedef struct {
  SoupMessage *message; // NULL when the address was refused.
  GCancellable *cancel;
  FetchDone done;
  gpointer data;
} Fetch;

static void fetch_free(Fetch *fetch) {
  g_clear_object(&fetch->message);
  g_clear_object(&fetch->cancel);
  g_free(fetch);
}

static void fetched(GObject *source, GAsyncResult *result, gpointer data) {
  Fetch *fetch = data;
  g_autoptr(GError) error = NULL;
  g_autoptr(GBytes) body = soup_session_send_and_read_finish(SOUP_SESSION(source), result, &error);
  guint status = soup_message_get_status(fetch->message);
  if (g_cancellable_is_cancelled(fetch->cancel)) {
    // The caller may be gone.
  } else if (body && SOUP_STATUS_IS_SUCCESSFUL(status)) {
    fetch->done(body, NULL, fetch->data);
  } else if (body) {
    g_autofree char *text = g_strdup_printf("HTTP %u", status);
    fetch->done(NULL, text, fetch->data);
  } else {
    fetch->done(NULL, error->message, fetch->data);
  }
  fetch_free(fetch);
}

static gboolean refuse(gpointer data) {
  Fetch *fetch = data;
  if (!g_cancellable_is_cancelled(fetch->cancel)) fetch->done(NULL, "Not an http or https address", fetch->data);
  fetch_free(fetch);
  return G_SOURCE_REMOVE;
}

void host_fetch(const char *url, const char *method, const char *body, GCancellable *cancel, FetchDone done, gpointer data) {
  g_autoptr(GUri) uri = g_uri_parse(url, SOUP_HTTP_URI_FLAGS, NULL);
  gboolean web = uri && (g_str_equal(g_uri_get_scheme(uri), "http") || g_str_equal(g_uri_get_scheme(uri), "https"));
  SoupMessage *message = web && *(g_uri_get_host(uri) ?: "") ? soup_message_new_from_uri(method, uri) : NULL;
  Fetch *fetch = g_new(Fetch, 1);
  *fetch = (Fetch){message, cancel ? g_object_ref(cancel) : g_cancellable_new(), done, data};
  if (!message) {
    g_idle_add(refuse, fetch);
    return;
  }
  if (body) {
    g_autoptr(GBytes) bytes = g_bytes_new(body, strlen(body));
    soup_message_set_request_body_from_bytes(message, "text/plain;charset=UTF-8", bytes);
  }
  if (!session) session = g_object_new(SOUP_TYPE_SESSION, "timeout", 30, NULL);
  soup_session_send_and_read_async(session, message, G_PRIORITY_DEFAULT, fetch->cancel, fetched, fetch);
}

// ---- Effects

typedef struct {
  gint64 ok, err;
} Reply;

static void reply_fetch(GBytes *body, const char *error, gpointer data) {
  g_autofree Reply *reply = data;
  gsize size = 0;
  const char *bytes = body ? g_bytes_get_data(body, &size) : NULL;
  g_autofree char *text = body ? g_utf8_make_valid(bytes ? bytes : "", size) : g_strdup(error);
  host_dispatch(body ? reply->ok : reply->err, text);
}

typedef struct {
  double left;
  gint64 to;
} Timer;

static gboolean tick(gpointer data);

static void wait_for(Timer *timer) {
  guint ms = MIN(timer->left, G_MAXINT);
  timer->left -= ms;
  g_timeout_add(ms, tick, timer);
}

static gboolean tick(gpointer data) {
  Timer *timer = data;
  if (timer->left >= 1) {
    wait_for(timer);
  } else {
    host_dispatch(timer->to, "");
    g_free(timer);
  }
  return G_SOURCE_REMOVE;
}

static void opened(GObject *source, GAsyncResult *result, gpointer data) {
  g_autoptr(GError) error = NULL;
  if (!gtk_uri_launcher_launch_finish(GTK_URI_LAUNCHER(source), result, &error)) g_warning("open: %s", error->message);
}

static void open_url(const char *url) {
  g_autofree char *scheme = g_uri_parse_scheme(url);
  const char *const allowed[] = {"http", "https", "mailto", "tel", NULL};
  if (!scheme || !g_strv_contains(allowed, scheme)) {
    g_warning("open: refused %s", url);
    return;
  }
  g_autoptr(GtkUriLauncher) launcher = gtk_uri_launcher_new(url);
  gtk_uri_launcher_launch(launcher, GTK_WINDOW(window), NULL, opened, NULL);
}

static void run_effect(JsonObject *effect) {
  const char *kind = field_text(effect, "fx", "");
  if (g_str_equal(kind, "fetch")) {
    Reply *reply = g_new(Reply, 1);
    *reply = (Reply){field_target(effect, "ok"), field_target(effect, "err")};
    host_fetch(field_text(effect, "url", ""), field_text(effect, "method", "GET"), field_text(effect, "body", NULL), NULL, reply_fetch, reply);
  } else if (g_str_equal(kind, "after")) {
    Timer *timer = g_new(Timer, 1);
    *timer = (Timer){MAX(0, field_number(effect, "ms", 0)), field_target(effect, "to")};
    wait_for(timer);
  } else if (g_str_equal(kind, "open")) {
    open_url(field_text(effect, "url", ""));
  } else if (g_str_equal(kind, "copy")) {
    gdk_clipboard_set_text(gtk_widget_get_clipboard(window), field_text(effect, "text", ""));
  }
}

// ---- Frames

static void show(void) {
  JsonObject *frame = json_node_get_object(current.frame);
  JsonNode *tree = json_object_get_member(frame, "tree");
  gtk_window_set_title(GTK_WINDOW(window), field_text(frame, "title", ""));
  if (tree && JSON_NODE_HOLDS_OBJECT(tree)) draw_tree(window, json_node_get_object(tree));
}

static void accept_frame(Frame next, gboolean effects) {
  frame_clear(&current);
  current = next;
  show();
  JsonObject *frame = json_node_get_object(current.frame);
  if (field_flag(frame, "persist")) save_state(current.state);
  JsonArray *list = effects ? field_array(frame, "fx") : NULL;
  if (!list) return;
  json_array_ref(list); // An effect may bring in the next frame.
  for (guint i = 0; i < json_array_get_length(list); i++) {
    JsonNode *effect = json_array_get_element(list, i);
    if (JSON_NODE_HOLDS_OBJECT(effect)) run_effect(json_node_get_object(effect));
  }
  json_array_unref(list);
}

void host_dispatch(gint64 target, const char *value) {
  Frame next = {0};
  if (target < 0 || target > G_MAXUINT32 || !window) return;
  if (call_core(current.state, target, value, &next)) accept_frame(next, TRUE);
  else show(); // Puts the controls back to the state the core still has.
}

const char *host_data_dir(void) {
  static char *folder;
  if (!folder) {
    g_autofree char *program = g_file_read_link("/proc/self/exe", NULL);
    folder = program ? g_path_get_dirname(program) : g_strdup(".");
  }
  return folder;
}

// ---- Application

static void closed(GtkWidget *widget, gpointer data) {
  window = NULL;
}

static void activate(GtkApplication *app, gpointer data) {
  if (window) {
    gtk_window_present(GTK_WINDOW(window));
    return;
  }
  Frame first = {0};
  g_autoptr(GBytes) saved = load_state();
  gboolean restored = saved && call_core(saved, REDRAW, "", &first);
  if (!restored && !call_core(NULL, 0, "", &first)) {
    g_printerr("%s: the core did not start\n", BOR_NAME);
    exit(1);
  }
  g_autoptr(GtkCssProvider) provider = gtk_css_provider_new();
  gtk_css_provider_load_from_string(provider, css);
  gtk_style_context_add_provider_for_display(gdk_display_get_default(), GTK_STYLE_PROVIDER(provider), GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
  gtk_window_set_default_icon_name(BOR_APP_ID);

  window = gtk_application_window_new(app);
  gtk_window_set_default_size(GTK_WINDOW(window), 480, 720);
  g_signal_connect(window, "destroy", G_CALLBACK(closed), NULL);
  accept_frame(first, !restored);
  gtk_window_present(GTK_WINDOW(window));
}

static void quit(GSimpleAction *action, GVariant *value, gpointer app) {
  g_application_quit(app);
}

int main(int argc, char **argv) {
  g_set_application_name(BOR_NAME);
  g_autoptr(GtkApplication) app = gtk_application_new(BOR_APP_ID, G_APPLICATION_DEFAULT_FLAGS);
  g_application_set_version(G_APPLICATION(app), BOR_VERSION);
  g_autoptr(GSimpleAction) action = g_simple_action_new("quit", NULL);
  g_signal_connect(action, "activate", G_CALLBACK(quit), app);
  g_action_map_add_action(G_ACTION_MAP(app), G_ACTION(action));
  gtk_application_set_accels_for_action(app, "app.quit", (const char *[]){"<Control>q", NULL});
  gtk_application_set_accels_for_action(app, "window.close", (const char *[]){"<Control>w", NULL});
  g_signal_connect(app, "activate", G_CALLBACK(activate), NULL);
  return g_application_run(G_APPLICATION(app), argc, argv);
}
