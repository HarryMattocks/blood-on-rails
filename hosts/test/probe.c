// Loaded into the built Linux app with LD_PRELOAD by linux.mjs. On SIGUSR1 it writes what the
// window holds to $BOR_PROBE as JSON lines. BOR_PROBE_WIDTH sets the window width and
// BOR_PROBE_DARK the setting that GTK takes from the desktop's colour scheme.
#include <glib-unix.h>
#include <gtk/gtk.h>

static char utf8[129]; // The bytes g_strescape must leave alone.

static gboolean has(GtkWidget *w, GtkAccessibleProperty property) {
  return gtk_test_accessible_has_property(GTK_ACCESSIBLE(w), property);
}

static void dump(GtkWidget *w, GtkWidget *root, GString *out) {
  if (!gtk_widget_get_mapped(w)) return;
  graphene_rect_t r = {0};
  double left = 0, top = 0;
  gtk_native_get_surface_transform(GTK_NATIVE(root), &left, &top);
  if (!gtk_widget_compute_bounds(w, root, &r)) return;
  const char *text = GTK_IS_LABEL(w) ? gtk_label_get_text(GTK_LABEL(w)) : GTK_IS_BUTTON(w) ? gtk_button_get_label(GTK_BUTTON(w))
    : GTK_IS_ENTRY(w) || GTK_IS_PASSWORD_ENTRY(w) ? gtk_editable_get_text(GTK_EDITABLE(w)) : "";
  double value = GTK_IS_SWITCH(w) ? gtk_switch_get_active(GTK_SWITCH(w)) : GTK_IS_RANGE(w) ? gtk_range_get_value(GTK_RANGE(w))
    : GTK_IS_DROP_DOWN(w) ? gtk_drop_down_get_selected(GTK_DROP_DOWN(w)) : GTK_IS_PROGRESS_BAR(w) ? gtk_progress_bar_get_fraction(GTK_PROGRESS_BAR(w))
    : GTK_IS_SCROLLED_WINDOW(w) ? gtk_adjustment_get_value(gtk_scrolled_window_get_vadjustment(GTK_SCROLLED_WINDOW(w)))
    : GTK_IS_PICTURE(w) ? gtk_picture_get_paintable(GTK_PICTURE(w)) != NULL : 0;
  g_autofree char *quoted = g_strescape(text ? text : "", utf8);
  gboolean named = GTK_IS_BUTTON(w) || has(w, GTK_ACCESSIBLE_PROPERTY_LABEL) || (GTK_IS_PICTURE(w) && gtk_picture_get_alternative_text(GTK_PICTURE(w)))
    || gtk_test_accessible_has_relation(GTK_ACCESSIBLE(w), GTK_ACCESSIBLE_RELATION_LABELLED_BY);
  g_string_append_printf(out,
    "{\"id\":\"%p\",\"type\":\"%s\",\"text\":\"%s\",\"x\":%.0f,\"y\":%.0f,\"w\":%.0f,\"h\":%.0f,\"value\":%g,\"cursor\":%d,\"focus\":%s,\"on\":%s,\"named\":%s,\"heading\":%s}\n",
    (void *)w, G_OBJECT_TYPE_NAME(w), quoted, r.origin.x + left, r.origin.y + top, r.size.width, r.size.height, value,
    GTK_IS_EDITABLE(w) ? gtk_editable_get_position(GTK_EDITABLE(w)) : -1, gtk_widget_get_state_flags(w) & GTK_STATE_FLAG_FOCUS_WITHIN ? "true" : "false",
    gtk_widget_is_sensitive(w) ? "true" : "false", named ? "true" : "false",
    gtk_accessible_get_accessible_role(GTK_ACCESSIBLE(w)) == GTK_ACCESSIBLE_ROLE_HEADING ? "true" : "false");
  for (GtkWidget *c = gtk_widget_get_first_child(w); c; c = gtk_widget_get_next_sibling(c)) dump(c, root, out);
}

static gboolean asked(gpointer data) {
  g_autoptr(GString) out = g_string_new(NULL);
  GListModel *windows = gtk_window_get_toplevels();
  for (guint i = 0; i < g_list_model_get_n_items(windows); i++) {
    g_autoptr(GtkWidget) window = g_list_model_get_item(windows, i);
    g_string_append_printf(out, "{\"type\":\"Title\",\"text\":\"%s\"}\n", gtk_window_get_title(GTK_WINDOW(window)));
    dump(window, window, out);
  }
  g_file_set_contents(g_getenv("BOR_PROBE"), out->str, out->len, NULL);
  return G_SOURCE_CONTINUE;
}

static gboolean resize(gpointer data) {
  g_autoptr(GtkWindow) window = g_list_model_get_item(gtk_window_get_toplevels(), 0);
  if (!window) return G_SOURCE_CONTINUE;
  if (g_getenv("BOR_PROBE_DARK")) g_object_set(gtk_settings_get_default(), "gtk-interface-color-scheme", GTK_INTERFACE_COLOR_SCHEME_DARK, NULL);
  gtk_window_set_default_size(window, atoi(g_getenv("BOR_PROBE_WIDTH")), 640);
  return G_SOURCE_REMOVE;
}

__attribute__((constructor)) static void load(void) {
  if (!g_getenv("BOR_PROBE")) return;
  for (int i = 0; i < 128; i++) utf8[i] = (char)(128 + i);
  g_unix_signal_add(SIGUSR1, asked, NULL);
  if (g_getenv("BOR_PROBE_WIDTH")) g_timeout_add(100, resize, NULL);
}
