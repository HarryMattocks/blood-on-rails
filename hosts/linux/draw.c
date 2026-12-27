// Draws the node tree with GTK controls and patches it between frames.
#include "host.h"
#include <math.h>
#include <string.h>

typedef struct View View;
typedef struct {
  const char *name;
  void (*make)(View *view);
  void (*patch)(View *view, JsonObject *old);
} Kind;

struct View {
  const Kind *kind;
  JsonObject *node;
  GtkWidget *outer;   // What the parent holds.
  GtkWidget *control; // The control, or the box that holds the kids.
  GtkWidget *label;
  GPtrArray *kids;
  char *style;
  gboolean fills; // Holds a scroll node, so it takes the height that is left.
  guint source; // An idle or timer that belongs to this view.
  GCancellable *loading;
};

static const Kind kinds[];
static gboolean drawing;
static View *typing; // The input whose "changed" signal is running.

// ---- Fields

static JsonNode *member(JsonObject *node, const char *name, JsonNodeType type) {
  JsonNode *value = node ? json_object_get_member(node, name) : NULL;
  return value && json_node_get_node_type(value) == type ? value : NULL;
}

const char *field_text(JsonObject *node, const char *name, const char *none) {
  JsonNode *value = member(node, name, JSON_NODE_VALUE);
  return value && json_node_get_value_type(value) == G_TYPE_STRING ? json_node_get_string(value) : none;
}

double field_number(JsonObject *node, const char *name, double none) {
  JsonNode *value = member(node, name, JSON_NODE_VALUE);
  GType type = value ? json_node_get_value_type(value) : G_TYPE_INVALID;
  return type == G_TYPE_INT64 || type == G_TYPE_DOUBLE ? json_node_get_double(value) : none;
}

gint64 field_target(JsonObject *node, const char *name) {
  return (gint64)field_number(node, name, -1);
}

gboolean field_flag(JsonObject *node, const char *name) {
  JsonNode *value = member(node, name, JSON_NODE_VALUE);
  return value && json_node_get_value_type(value) == G_TYPE_BOOLEAN && json_node_get_boolean(value);
}

JsonArray *field_array(JsonObject *node, const char *name) {
  JsonNode *value = member(node, name, JSON_NODE_ARRAY);
  return value ? json_node_get_array(value) : NULL;
}

static gboolean is(JsonObject *node, const char *type) {
  return g_str_equal(field_text(node, "t", ""), type);
}

static int length(JsonObject *node, const char *name) {
  return (int)CLAMP(field_number(node, name, 0), 0, 100000);
}

static JsonObject **objects(JsonArray *array, int *count) {
  guint size = array ? json_array_get_length(array) : 0;
  JsonObject **list = g_new(JsonObject *, size + 1);
  *count = 0;
  for (guint i = 0; i < size; i++) {
    JsonNode *item = json_array_get_element(array, i);
    if (JSON_NODE_HOLDS_OBJECT(item)) list[(*count)++] = json_node_get_object(item);
  }
  return list;
}

// ---- Views

static void send(View *view, const char *field, const char *value) {
  if (!drawing) host_dispatch(field_target(view->node, field), value);
}

static const Kind *kind_of(JsonObject *node) {
  const Kind *kind = kinds;
  while (kind->name && !is(node, kind->name)) kind++;
  return kind; // The last one has no name: an unknown type draws its kids.
}

static void view_free(gpointer data) {
  View *view = data;
  g_clear_handle_id(&view->source, g_source_remove);
  if (view->loading) g_cancellable_cancel(view->loading);
  g_clear_object(&view->loading);
  g_ptr_array_unref(view->kids);
  g_signal_handlers_disconnect_by_data(view->control, view);
  g_clear_pointer(&view->node, json_object_unref);
  g_object_unref(view->control);
  g_object_unref(view->outer);
  g_free(view->style);
  g_free(view);
}

static void update_style(View *view, JsonObject *node);

static void apply(View *view, JsonObject *node) {
  JsonObject *old = view->node;
  view->node = json_object_ref(node);
  view->fills = is(node, "scroll") && !length(node, "height");
  view->kind->patch(view, old);
  update_style(view, node);
  if (old) json_object_unref(old);
}

static View *create(JsonObject *node) {
  View *view = g_new0(View, 1);
  view->kind = kind_of(node);
  view->kids = g_ptr_array_new_with_free_func(view_free);
  view->node = json_object_ref(node);
  view->kind->make(view);
  if (!view->outer) view->outer = view->control;
  g_object_ref_sink(view->outer);
  g_object_ref(view->control);
  json_object_unref(g_steal_pointer(&view->node));
  apply(view, node);
  return view;
}

// ---- Style: one CSS class for each distinct look.

static gboolean colour(const char *text) {
  return text && strlen(text) == 7 && text[0] == '#' && strspn(text + 1, "0123456789abcdefABCDEF") == 6;
}

static gboolean light(const char *hex) {
  GdkRGBA c;
  gdk_rgba_parse(&c, hex);
  return 0.2126 * pow(c.red, 2.2) + 0.7152 * pow(c.green, 2.2) + 0.0722 * pow(c.blue, 2.2) > 0.18;
}

static const char *style_class(const char *rules) {
  static GHashTable *classes;
  static GString *css;
  static GtkCssProvider *provider;
  if (!classes) {
    classes = g_hash_table_new(g_str_hash, g_str_equal);
    css = g_string_new(NULL);
    provider = gtk_css_provider_new();
    gtk_style_context_add_provider_for_display(gdk_display_get_default(), GTK_STYLE_PROVIDER(provider), GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
  }
  char *name = g_hash_table_lookup(classes, rules);
  if (!name) {
    name = g_strdup_printf("bor-%u", g_hash_table_size(classes));
    g_hash_table_insert(classes, g_strdup(rules), name);
    g_string_append_printf(css, ".%s{%s}\n", name, rules);
    gtk_css_provider_load_from_string(provider, css->str);
  }
  return name;
}

static void update_style(View *view, JsonObject *node) {
  g_autoptr(GString) rules = g_string_new(NULL);
  if (length(node, "pad")) g_string_append_printf(rules, "padding:%dpx;", length(node, "pad"));
  if (length(node, "radius")) g_string_append_printf(rules, "border-radius:%dpx;", length(node, "radius"));
  const char *background = field_text(node, "bg", NULL);
  // Text on a filled box follows the box, not the system theme.
  if (colour(background)) g_string_append_printf(rules, "background:%s;color:%s;", background, light(background) ? "#1a1a1a" : "#ffffff");
  if (colour(field_text(node, "color", NULL))) g_string_append_printf(rules, "color:%s;", field_text(node, "color", NULL));
  if (g_strcmp0(view->style, rules->str) == 0) return;
  if (view->style && *view->style) gtk_widget_remove_css_class(view->control, style_class(view->style));
  if (rules->len) gtk_widget_add_css_class(view->control, style_class(rules->str));
  g_free(view->style);
  view->style = g_strdup(rules->str);
}

static void toggle_class(GtkWidget *widget, const char *name, gboolean on) {
  if (on) gtk_widget_add_css_class(widget, name);
  else gtk_widget_remove_css_class(widget, name);
}

// ---- Containers

// Sets how a kid sits in its parent. Expand is always explicit, so it never spreads upward.
static void place(View *kid, JsonObject *parent) {
  JsonObject *node = kid->node;
  GtkWidget *widget = kid->outer;
  gboolean row = is(parent, "row"), spacer = is(node, "spacer"), grow = field_flag(node, "grow");
  gboolean wide = is(node, "input") || is(node, "slider") || is(node, "progress");
  gboolean full = wide || is(node, "picker") || is(node, "scroll") || is(node, "tabs") || is(node, "divider") || spacer;
  const char *align = field_text(parent, "align", NULL);
  GtkAlign cross = g_strcmp0(align, "start") == 0 ? GTK_ALIGN_START
    : g_strcmp0(align, "center") == 0            ? GTK_ALIGN_CENTER
    : g_strcmp0(align, "end") == 0               ? GTK_ALIGN_END
                                                 : GTK_ALIGN_FILL;
  GtkAlign across = GTK_ALIGN_FILL, down = GTK_ALIGN_FILL;
  if (row) {
    if (is(node, "divider")) gtk_orientable_set_orientation(GTK_ORIENTABLE(kid->control), GTK_ORIENTATION_VERTICAL);
    else if (!kid->fills) down = cross == GTK_ALIGN_FILL ? GTK_ALIGN_CENTER : cross;
  } else if (!full) {
    gboolean compact = is(node, "button") || is(node, "image") || length(node, "width");
    across = cross == GTK_ALIGN_FILL && compact ? GTK_ALIGN_START : cross;
  }
  gtk_widget_set_halign(widget, across);
  gtk_widget_set_valign(widget, down);
  gtk_widget_set_hexpand(widget, row && (grow || spacer || wide));
  gtk_widget_set_vexpand(widget, !row && (grow || spacer || kid->fills));
  if (is(node, "text")) {
    gtk_label_set_xalign(GTK_LABEL(kid->control), across == GTK_ALIGN_END ? 1 : across == GTK_ALIGN_CENTER ? 0.5 : 0);
    gtk_label_set_justify(GTK_LABEL(kid->control), across == GTK_ALIGN_END ? GTK_JUSTIFY_RIGHT : across == GTK_ALIGN_CENTER ? GTK_JUSTIFY_CENTER : GTK_JUSTIFY_LEFT);
  }
  if (is(node, "toggle")) gtk_widget_set_hexpand(kid->label, !row && across == GTK_ALIGN_FILL);
}

static void patch_kids(View *view) {
  int count;
  g_autofree JsonObject **nodes = objects(field_array(view->node, "kids"), &count);
  int old_count = view->kids->len;
  View **old = (View **)g_ptr_array_steal(view->kids, NULL);
  g_autofree JsonObject **before = g_new(JsonObject *, old_count + 1);
  for (int i = 0; i < old_count; i++) before[i] = old[i]->node;
  g_autofree int *from = match_pair(before, old_count, nodes, count);

  GtkWidget *last = NULL;
  for (int i = 0, next = 0; i <= count; i++) {
    int keep = i == count ? old_count : from[i];
    // The kids between two kept ones are gone.
    for (; keep >= 0 && next < keep; next++) {
      gtk_widget_unparent(old[next]->outer);
      view_free(old[next]);
    }
    if (i == count) break;
    View *kid;
    if (keep < 0) {
      kid = create(nodes[i]);
      gtk_widget_insert_after(kid->outer, view->control, last);
    } else {
      kid = old[next++];
      apply(kid, nodes[i]);
    }
    place(kid, view->node);
    view->fills |= kid->fills;
    last = kid->outer;
    g_ptr_array_add(view->kids, kid);
  }
  g_free(old);
}

static void make_box(View *view) {
  view->control = bor_box_new();
}

static void patch_box(View *view, JsonObject *old) {
  JsonObject *node = view->node;
  int pad = 2 * length(node, "pad"), width = length(node, "width"), height = length(node, "height");
  gboolean row = is(node, "row"), scroll = is(node, "scroll");
  bor_box_set(BOR_BOX(view->control), row ? GTK_ORIENTATION_HORIZONTAL : GTK_ORIENTATION_VERTICAL, row && field_flag(node, "wrap"),
              (int)field_number(node, "gap", is(node, "tab") ? 16 : 0), scroll ? 0 : MAX(0, width - pad), scroll ? 0 : MAX(0, height - pad));
  gtk_widget_set_overflow(view->control, length(node, "radius") ? GTK_OVERFLOW_HIDDEN : GTK_OVERFLOW_VISIBLE);
  patch_kids(view);
  if (is(node, "scroll") && length(node, "height")) view->fills = FALSE;
}

static void make_scroll(View *view) {
  make_box(view);
  view->outer = gtk_scrolled_window_new();
  gtk_scrolled_window_set_policy(GTK_SCROLLED_WINDOW(view->outer), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC);
  gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(view->outer), view->control);
}

static void patch_scroll(View *view, JsonObject *old) {
  int width = length(view->node, "width"), height = length(view->node, "height");
  gtk_widget_set_size_request(view->outer, width ? width : -1, height ? height : 160);
  patch_box(view, old);
}

// ---- Text, spacer, divider, image

static void make_text(View *view) {
  const char *size = field_text(view->node, "size", "body");
  gboolean title = g_str_equal(size, "title"), heading = g_str_equal(size, "heading");
  view->control = g_object_new(GTK_TYPE_LABEL, "wrap", TRUE, "wrap-mode", PANGO_WRAP_WORD_CHAR, "accessible-role",
                               title || heading ? GTK_ACCESSIBLE_ROLE_HEADING : GTK_ACCESSIBLE_ROLE_LABEL, NULL);
  if (title || heading) gtk_accessible_update_property(GTK_ACCESSIBLE(view->control), GTK_ACCESSIBLE_PROPERTY_LEVEL, title ? 1 : 2, -1);
  if (!g_str_equal(size, "body")) {
    g_autofree char *name = g_strconcat("bor-", size, NULL);
    gtk_widget_add_css_class(view->control, name);
  }
}

static void patch_text(View *view, JsonObject *old) {
  GtkLabel *label = GTK_LABEL(view->control);
  const char *text = field_text(view->node, "s", "");
  if (!g_str_equal(gtk_label_get_text(label), text)) gtk_label_set_text(label, text);
  toggle_class(view->control, "bor-bold", field_flag(view->node, "bold"));
  toggle_class(view->control, "bor-muted", field_flag(view->node, "muted"));
  toggle_class(view->control, "bor-strike", field_flag(view->node, "strike"));
}

static void make_spacer(View *view) {
  view->control = bor_box_new();
}

static void make_divider(View *view) {
  view->control = gtk_separator_new(GTK_ORIENTATION_HORIZONTAL);
}

static void patch_nothing(View *view, JsonObject *old) {}

static void make_image(View *view) {
  view->outer = bor_box_new();
  view->control = gtk_picture_new();
  gtk_widget_set_vexpand(view->control, TRUE);
  gtk_widget_set_parent(view->control, view->outer);
}

static void show_image(GBytes *bytes, const char *error, gpointer data) {
  View *view = data;
  g_autoptr(GError) bad = NULL;
  g_autoptr(GdkTexture) texture = bytes ? gdk_texture_new_from_bytes(bytes, &bad) : NULL;
  if (!texture) g_warning("image %s: %s", field_text(view->node, "src", ""), bad ? bad->message : error);
  gtk_picture_set_paintable(GTK_PICTURE(view->control), GDK_PAINTABLE(texture));
}

static void patch_image(View *view, JsonObject *old) {
  GtkPicture *picture = GTK_PICTURE(view->control);
  const char *source = field_text(view->node, "src", "");
  bor_box_set(BOR_BOX(view->outer), GTK_ORIENTATION_VERTICAL, FALSE, 0, length(view->node, "width"), length(view->node, "height"));
  gtk_picture_set_alternative_text(picture, field_text(view->node, "label", NULL));
  if (old && g_str_equal(field_text(old, "src", ""), source)) return;

  if (view->loading) g_cancellable_cancel(view->loading);
  g_clear_object(&view->loading);
  gtk_picture_set_paintable(picture, NULL);
  if (g_str_has_prefix(source, "http://") || g_str_has_prefix(source, "https://")) {
    view->loading = g_cancellable_new();
    host_fetch(source, "GET", NULL, view->loading, show_image, view);
    return;
  }
  if (!*source) return;
  const char *name = g_str_has_prefix(source, "assets/") ? source + strlen("assets/") : source;
  g_autoptr(GError) error = NULL;
  g_autofree char *path = g_build_filename(host_data_dir(), "assets", name, NULL), *data = NULL;
  gsize size = 0;
  if (strstr(name, "..") || !g_file_get_contents(path, &data, &size, &error)) {
    g_warning("image %s: %s", source, error ? error->message : "not an asset name");
    return;
  }
  g_autoptr(GBytes) bytes = g_bytes_new_take(g_steal_pointer(&data), size);
  show_image(bytes, NULL, view);
}

// ---- Controls

static void name_control(View *view) {
  gtk_accessible_update_relation(GTK_ACCESSIBLE(view->control), GTK_ACCESSIBLE_RELATION_LABELLED_BY, view->label, NULL, -1);
}

// Puts the visible label above the control.
static void with_label(View *view) {
  view->outer = gtk_box_new(GTK_ORIENTATION_VERTICAL, 4);
  view->label = g_object_new(GTK_TYPE_LABEL, "xalign", 0.0, "wrap", TRUE, NULL);
  gtk_box_append(GTK_BOX(view->outer), view->label);
  gtk_box_append(GTK_BOX(view->outer), view->control);
}

static void patch_label(View *view, const char *fallback) {
  const char *label = field_text(view->node, "label", "");
  gtk_label_set_text(GTK_LABEL(view->label), label);
  gtk_widget_set_visible(view->label, *label);
  if (*label) {
    gtk_accessible_reset_property(GTK_ACCESSIBLE(view->control), GTK_ACCESSIBLE_PROPERTY_LABEL);
    name_control(view);
  } else {
    gtk_accessible_reset_relation(GTK_ACCESSIBLE(view->control), GTK_ACCESSIBLE_RELATION_LABELLED_BY);
    if (*fallback) gtk_accessible_update_property(GTK_ACCESSIBLE(view->control), GTK_ACCESSIBLE_PROPERTY_LABEL, fallback, -1);
  }
}

static void clicked(GtkButton *button, View *view) {
  send(view, "on", "");
}

static void make_button(View *view) {
  view->control = gtk_button_new_with_label("");
  g_signal_connect(view->control, "clicked", G_CALLBACK(clicked), view);
}

static void patch_button(View *view, JsonObject *old) {
  const char *label = field_text(view->node, "label", ""), *role = field_text(view->node, "role", "");
  if (!g_str_equal(gtk_button_get_label(GTK_BUTTON(view->control)), label)) gtk_button_set_label(GTK_BUTTON(view->control), label);
  gtk_widget_set_sensitive(view->control, !field_flag(view->node, "disabled"));
  toggle_class(view->control, "suggested-action", g_str_equal(role, "primary"));
  toggle_class(view->control, "destructive-action", g_str_equal(role, "danger"));
  toggle_class(view->control, "flat", g_str_equal(role, "plain"));
}

static void typed(GtkEditable *entry, View *view) {
  g_autofree char *text = g_strdup(gtk_editable_get_text(entry));
  typing = view;
  send(view, "on", text);
  typing = NULL;
}

static void entered(GtkWidget *entry, View *view) {
  g_autofree char *text = g_strdup(gtk_editable_get_text(GTK_EDITABLE(entry)));
  send(view, "submit", text);
}

static void make_input(View *view) {
  gboolean secure = field_flag(view->node, "secure");
  view->control = secure ? gtk_password_entry_new() : gtk_entry_new();
  if (secure) gtk_password_entry_set_show_peek_icon(GTK_PASSWORD_ENTRY(view->control), TRUE);
  with_label(view);
  g_signal_connect(view->control, "changed", G_CALLBACK(typed), view);
  g_signal_connect(view->control, "activate", G_CALLBACK(entered), view);
}

// Puts the core's text in the entry and keeps the cursor.
static void write_input(View *view) {
  GtkEditable *entry = GTK_EDITABLE(view->control);
  const char *value = field_text(view->node, "value", ""), *shown = gtk_editable_get_text(entry);
  if (g_str_equal(shown, value)) return;
  gboolean nested = drawing;
  drawing = TRUE;
  int at = gtk_editable_get_position(entry);
  gboolean end = at == g_utf8_strlen(shown, -1);
  gtk_editable_set_text(entry, value);
  gtk_editable_set_position(entry, end ? -1 : MIN(at, (int)g_utf8_strlen(value, -1)));
  drawing = nested;
}

static gboolean write_later(gpointer data) {
  View *view = data;
  view->source = 0;
  write_input(view);
  return G_SOURCE_REMOVE;
}

static void patch_input(View *view, JsonObject *old) {
  const char *hint = field_text(view->node, "placeholder", "");
  patch_label(view, hint);
  if (!old || !g_str_equal(field_text(old, "placeholder", ""), hint)) g_object_set(view->control, "placeholder-text", hint, NULL);
  // GTK cannot replace the text of an entry that is still handling a key.
  if (typing != view) write_input(view);
  else if (!view->source) view->source = g_idle_add_full(G_PRIORITY_HIGH, write_later, view, NULL);
}

static void flipped(GtkSwitch *control, GParamSpec *spec, View *view) {
  send(view, "on", gtk_switch_get_active(control) ? "true" : "false");
}

static void label_clicked(GtkGestureClick *gesture, int count, double x, double y, View *view) {
  gtk_widget_grab_focus(view->control);
  gtk_switch_set_active(GTK_SWITCH(view->control), !gtk_switch_get_active(GTK_SWITCH(view->control)));
}

static void make_toggle(View *view) {
  view->control = gtk_switch_new();
  view->outer = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8);
  view->label = g_object_new(GTK_TYPE_LABEL, "xalign", 0.0, "wrap", TRUE, NULL);
  gtk_widget_set_valign(view->control, GTK_ALIGN_CENTER);
  gtk_box_append(GTK_BOX(view->outer), view->label);
  gtk_box_append(GTK_BOX(view->outer), view->control);
  GtkGesture *click = gtk_gesture_click_new();
  g_signal_connect(click, "released", G_CALLBACK(label_clicked), view);
  gtk_widget_add_controller(view->label, GTK_EVENT_CONTROLLER(click));
  g_signal_connect(view->control, "notify::active", G_CALLBACK(flipped), view);
}

static void patch_toggle(View *view, JsonObject *old) {
  patch_label(view, "");
  gboolean on = field_flag(view->node, "value");
  if (gtk_switch_get_active(GTK_SWITCH(view->control)) != on) gtk_switch_set_active(GTK_SWITCH(view->control), on);
}

static double slider_step(JsonObject *node) {
  double step = field_number(node, "step", 1);
  return step > 0 ? step : 1;
}

static void slid(GtkRange *range, View *view) {
  double low = field_number(view->node, "min", 0), step = slider_step(view->node), high = field_number(view->node, "max", 100);
  double value = MIN(high, low + round((gtk_range_get_value(range) - low) / step) * step);
  // A drag reports every pixel; only a new step is an event.
  if (fabs(value - field_number(view->node, "value", low)) < step / 1000) return;
  char text[G_ASCII_DTOSTR_BUF_SIZE];
  send(view, "on", g_ascii_formatd(text, sizeof text, "%.10g", value));
}

static void make_slider(View *view) {
  view->control = gtk_scale_new_with_range(GTK_ORIENTATION_HORIZONTAL, 0, 100, 1);
  gtk_scale_set_draw_value(GTK_SCALE(view->control), FALSE);
  with_label(view);
  g_signal_connect(view->control, "value-changed", G_CALLBACK(slid), view);
}

static void patch_slider(View *view, JsonObject *old) {
  GtkRange *range = GTK_RANGE(view->control);
  double low = field_number(view->node, "min", 0), high = field_number(view->node, "max", 100), step = slider_step(view->node);
  patch_label(view, "");
  if (!old || low != field_number(old, "min", 0) || high != field_number(old, "max", 100) || step != slider_step(old)) {
    gtk_range_set_range(range, low, MAX(low, high));
    gtk_range_set_increments(range, step, step * 10);
    gtk_range_set_round_digits(range, -1);
  }
  gtk_range_set_value(range, field_number(view->node, "value", low));
}

static void picked(GtkDropDown *control, GParamSpec *spec, View *view) {
  GtkStringObject *item = gtk_drop_down_get_selected_item(control);
  if (!item) return;
  g_autofree char *text = g_strdup(gtk_string_object_get_string(item));
  send(view, "on", text);
}

static void make_picker(View *view) {
  view->control = gtk_drop_down_new(NULL, NULL);
  gtk_widget_set_halign(view->control, GTK_ALIGN_START);
  with_label(view);
  g_signal_connect(view->control, "notify::selected", G_CALLBACK(picked), view);
}

static void patch_picker(View *view, JsonObject *old) {
  GtkDropDown *control = GTK_DROP_DOWN(view->control);
  JsonArray *options = field_array(view->node, "options");
  const char *value = field_text(view->node, "value", NULL);
  guint count = options ? json_array_get_length(options) : 0, selected = GTK_INVALID_LIST_POSITION;
  g_autoptr(GtkStringList) list = gtk_string_list_new(NULL);
  GListModel *shown = gtk_drop_down_get_model(control);
  gboolean same = shown && g_list_model_get_n_items(shown) == count;
  for (guint i = 0; i < count; i++) {
    JsonNode *item = json_array_get_element(options, i);
    const char *option = JSON_NODE_HOLDS_VALUE(item) && json_node_get_value_type(item) == G_TYPE_STRING ? json_node_get_string(item) : "";
    gtk_string_list_append(list, option);
    if (same) same = g_str_equal(gtk_string_list_get_string(GTK_STRING_LIST(shown), i), option);
    if (selected == GTK_INVALID_LIST_POSITION && g_strcmp0(option, value) == 0) selected = i;
  }
  patch_label(view, "");
  if (!same) gtk_drop_down_set_model(control, G_LIST_MODEL(list));
  if (gtk_drop_down_get_selected(control) != selected) gtk_drop_down_set_selected(control, selected);
}

static gboolean pulse(gpointer data) {
  View *view = data;
  if (gtk_widget_get_mapped(view->control)) gtk_progress_bar_pulse(GTK_PROGRESS_BAR(view->control));
  return G_SOURCE_CONTINUE;
}

static void make_progress(View *view) {
  view->control = gtk_progress_bar_new();
  with_label(view);
}

static void patch_progress(View *view, JsonObject *old) {
  double value = field_number(view->node, "value", -1);
  patch_label(view, "");
  if (value >= 0) {
    g_clear_handle_id(&view->source, g_source_remove);
    gtk_progress_bar_set_fraction(GTK_PROGRESS_BAR(view->control), MIN(value, 1));
  } else if (!view->source) {
    view->source = g_timeout_add(100, pulse, view);
  }
}

// ---- Tabs

static void switched(GtkNotebook *book, GtkWidget *page, guint index, View *view) {
  g_autofree char *label = g_strdup(gtk_notebook_get_tab_label_text(book, page));
  if (g_strcmp0(label, field_text(view->node, "value", NULL)) != 0) send(view, "on", label);
}

static void make_tabs(View *view) {
  view->control = gtk_notebook_new();
  gtk_widget_add_css_class(view->control, "bor-tabs");
  gtk_notebook_set_show_border(GTK_NOTEBOOK(view->control), FALSE);
  gtk_notebook_set_scrollable(GTK_NOTEBOOK(view->control), TRUE);
  g_signal_connect_after(view->control, "switch-page", G_CALLBACK(switched), view);
}

static View *take_tab(GPtrArray *old, const char *label) {
  for (guint i = 0; i < old->len; i++) {
    View *tab = old->pdata[i];
    if (g_str_equal(field_text(tab->node, "label", ""), label)) return g_ptr_array_steal_index(old, i);
  }
  return NULL;
}

static void patch_tabs(View *view, JsonObject *previous) {
  GtkNotebook *book = GTK_NOTEBOOK(view->control);
  g_autoptr(GPtrArray) old = view->kids;
  view->kids = g_ptr_array_new_with_free_func(view_free);
  int count, selected = -1;
  g_autofree JsonObject **nodes = objects(field_array(view->node, "kids"), &count);
  for (int i = 0; i < count; i++) {
    const char *label = field_text(nodes[i], "label", "");
    View *tab = take_tab(old, label);
    if (tab) {
      apply(tab, nodes[i]);
      gtk_notebook_reorder_child(book, tab->outer, i);
    } else {
      tab = create(nodes[i]);
      gtk_widget_add_css_class(tab->outer, "bor-page");
      gtk_notebook_insert_page(book, tab->outer, gtk_label_new(label), i);
    }
    view->fills |= tab->fills;
    g_ptr_array_add(view->kids, tab);
    if (selected < 0 && g_strcmp0(label, field_text(view->node, "value", NULL)) == 0) selected = i;
  }
  for (guint i = 0; i < old->len; i++) gtk_notebook_remove_page(book, gtk_notebook_page_num(book, ((View *)old->pdata[i])->outer));
  if (selected >= 0 && gtk_notebook_get_current_page(book) != selected) gtk_notebook_set_current_page(book, selected);
}

static const Kind kinds[] = {
  {"col", make_box, patch_box},
  {"row", make_box, patch_box},
  {"scroll", make_scroll, patch_scroll},
  {"text", make_text, patch_text},
  {"button", make_button, patch_button},
  {"input", make_input, patch_input},
  {"toggle", make_toggle, patch_toggle},
  {"slider", make_slider, patch_slider},
  {"picker", make_picker, patch_picker},
  {"progress", make_progress, patch_progress},
  {"image", make_image, patch_image},
  {"spacer", make_spacer, patch_nothing},
  {"divider", make_divider, patch_nothing},
  {"tabs", make_tabs, patch_tabs},
  {"tab", make_box, patch_box},
  {NULL, make_box, patch_box},
};

void draw_tree(GtkWidget *window, JsonObject *tree) {
  static View *top;
  static GtkWidget *page;
  drawing = TRUE;
  if (!page) {
    page = bor_box_new();
    GtkWidget *scroller = gtk_scrolled_window_new();
    gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(scroller), page);
    gtk_window_set_child(GTK_WINDOW(window), scroller);
  }
  if (top && match_reusable(top->node, tree)) {
    apply(top, tree);
  } else {
    if (top) {
      gtk_widget_unparent(top->outer);
      view_free(top);
    }
    top = create(tree);
    gtk_widget_set_parent(top->outer, page);
  }
  gtk_widget_set_hexpand(top->outer, TRUE);
  gtk_widget_set_vexpand(top->outer, TRUE);
  drawing = FALSE;
}
