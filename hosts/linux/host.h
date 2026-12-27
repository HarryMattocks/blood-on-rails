#pragma once
#include <gtk/gtk.h>
#include <json-glib/json-glib.h>

// Sends an event to the core. A negative target is ignored.
void host_dispatch(gint64 target, const char *value);

// Folder that holds assets/.
const char *host_data_dir(void);

// Runs done(body, NULL) for a 2xx reply, done(NULL, message) for the rest. A cancelled
// request does not run it. Both strings are valid UTF-8 or raw bytes in a GBytes.
typedef void (*FetchDone)(GBytes *body, const char *error, gpointer data);
void host_fetch(const char *url, const char *method, const char *body, GCancellable *cancel, FetchDone done, gpointer data);

// Draws the tree into the window, reusing the widgets of the last frame.
void draw_tree(GtkWidget *window, JsonObject *tree);

// JSON fields; a missing or wrong field gives the default.
const char *field_text(JsonObject *node, const char *name, const char *none);
double field_number(JsonObject *node, const char *name, double none);
gint64 field_target(JsonObject *node, const char *name);
gboolean field_flag(JsonObject *node, const char *name);
JsonArray *field_array(JsonObject *node, const char *name);

// For each new node, the index of the old node it continues, or -1. Indexes only rise.
gboolean match_reusable(JsonObject *a, JsonObject *b);
int *match_pair(JsonObject **before, int old_count, JsonObject **after, int new_count);

// A container that stacks its children, or wraps them onto lines, at an optional fixed size.
#define BOR_TYPE_BOX (bor_box_get_type())
G_DECLARE_FINAL_TYPE(BorBox, bor_box, BOR, BOX, GtkWidget)
GtkWidget *bor_box_new(void);
void bor_box_set(BorBox *box, GtkOrientation orientation, gboolean wrap, int gap, int width, int height);
