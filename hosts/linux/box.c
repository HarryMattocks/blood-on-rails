// A container widget and its layout. GtkBoxLayout does rows and columns; this adds wrapping
// lines and a fixed size, which GTK has no control for without libadwaita.
#include "host.h"

#define BOR_TYPE_LAYOUT (bor_layout_get_type())
G_DECLARE_FINAL_TYPE(BorLayout, bor_layout, BOR, LAYOUT, GtkLayoutManager)

struct _BorLayout {
  GtkLayoutManager parent;
  GtkLayoutManager *stack;
  gboolean wrap;
  int gap, width, height;
};
G_DEFINE_FINAL_TYPE(BorLayout, bor_layout, GTK_TYPE_LAYOUT_MANAGER)

typedef struct {
  GtkWidget *first, *end; // The children from `first` up to, not including, `end`.
  int width, height, expanding;
} Line;

static int natural_width(GtkWidget *child, int limit) {
  int smallest, natural;
  gtk_widget_measure(child, GTK_ORIENTATION_HORIZONTAL, -1, &smallest, &natural, NULL, NULL);
  return MAX(smallest, MIN(natural, limit));
}

// Takes children until the line is full, starting at line->end.
static gboolean next_line(BorLayout *self, Line *line, int limit) {
  GtkWidget *child = line->end;
  *line = (Line){.first = child};
  gboolean any = FALSE;
  for (; child; child = gtk_widget_get_next_sibling(child)) {
    if (!gtk_widget_should_layout(child)) continue;
    int width = natural_width(child, limit), height;
    if (any && line->width + self->gap + width > limit) break;
    gtk_widget_measure(child, GTK_ORIENTATION_VERTICAL, width, NULL, &height, NULL, NULL);
    line->width += width + (any ? self->gap : 0);
    line->height = MAX(line->height, height);
    line->expanding += gtk_widget_get_hexpand(child);
    any = TRUE;
  }
  line->end = child;
  return any;
}

static void measure_wrap(BorLayout *self, GtkWidget *widget, GtkOrientation orientation, int size, int *minimum, int *natural) {
  *minimum = *natural = 0;
  if (orientation == GTK_ORIENTATION_HORIZONTAL) {
    int count = 0;
    for (GtkWidget *child = gtk_widget_get_first_child(widget); child; child = gtk_widget_get_next_sibling(child)) {
      if (!gtk_widget_should_layout(child)) continue;
      int smallest, wanted;
      gtk_widget_measure(child, orientation, -1, &smallest, &wanted, NULL, NULL);
      *minimum = MAX(*minimum, smallest);
      *natural += wanted + (count++ ? self->gap : 0);
    }
    return;
  }
  Line line = {.end = gtk_widget_get_first_child(widget)};
  int count = 0;
  while (next_line(self, &line, size < 0 ? G_MAXINT / 2 : size)) *natural += line.height + (count++ ? self->gap : 0);
  *minimum = *natural;
}

static void bor_layout_measure(GtkLayoutManager *manager, GtkWidget *widget, GtkOrientation orientation, int size,
                               int *minimum, int *natural, int *minimum_baseline, int *natural_baseline) {
  BorLayout *self = BOR_LAYOUT(manager);
  gboolean horizontal = orientation == GTK_ORIENTATION_HORIZONTAL;
  if (!horizontal && size < 0 && self->width > 0) size = self->width;
  if (self->wrap) measure_wrap(self, widget, orientation, size, minimum, natural);
  else gtk_layout_manager_measure(self->stack, widget, orientation, size, minimum, natural, NULL, NULL);
  int fixed = horizontal ? self->width : self->height;
  if (fixed > 0) *minimum = *natural = MAX(fixed, *minimum);
  *minimum_baseline = *natural_baseline = -1;
}

static void bor_layout_allocate(GtkLayoutManager *manager, GtkWidget *widget, int width, int height, int baseline) {
  BorLayout *self = BOR_LAYOUT(manager);
  if (!self->wrap) {
    gtk_layout_manager_allocate(self->stack, widget, width, height, baseline);
    return;
  }
  gboolean mirrored = gtk_widget_get_direction(widget) == GTK_TEXT_DIR_RTL;
  Line line = {.end = gtk_widget_get_first_child(widget)};
  int y = 0;
  while (next_line(self, &line, width)) {
    int x = 0, spare = MAX(0, width - line.width);
    for (GtkWidget *child = line.first; child != line.end; child = gtk_widget_get_next_sibling(child)) {
      if (!gtk_widget_should_layout(child)) continue;
      int taken = natural_width(child, width);
      if (gtk_widget_get_hexpand(child)) taken += spare / line.expanding;
      gtk_widget_size_allocate(child, &(GtkAllocation){mirrored ? width - x - taken : x, y, taken, line.height}, -1);
      x += taken + self->gap;
    }
    y += line.height + self->gap;
  }
}

static GtkSizeRequestMode bor_layout_mode(GtkLayoutManager *manager, GtkWidget *widget) {
  return GTK_SIZE_REQUEST_HEIGHT_FOR_WIDTH;
}

static void bor_layout_dispose(GObject *object) {
  g_clear_object(&BOR_LAYOUT(object)->stack);
  G_OBJECT_CLASS(bor_layout_parent_class)->dispose(object);
}

static void bor_layout_class_init(BorLayoutClass *class) {
  G_OBJECT_CLASS(class)->dispose = bor_layout_dispose;
  GTK_LAYOUT_MANAGER_CLASS(class)->measure = bor_layout_measure;
  GTK_LAYOUT_MANAGER_CLASS(class)->allocate = bor_layout_allocate;
  GTK_LAYOUT_MANAGER_CLASS(class)->get_request_mode = bor_layout_mode;
}

static void bor_layout_init(BorLayout *self) {
  self->stack = gtk_box_layout_new(GTK_ORIENTATION_VERTICAL);
}

struct _BorBox {
  GtkWidget parent;
};
G_DEFINE_FINAL_TYPE(BorBox, bor_box, GTK_TYPE_WIDGET)

static void bor_box_dispose(GObject *object) {
  GtkWidget *child;
  while ((child = gtk_widget_get_first_child(GTK_WIDGET(object)))) gtk_widget_unparent(child);
  G_OBJECT_CLASS(bor_box_parent_class)->dispose(object);
}

static void bor_box_class_init(BorBoxClass *class) {
  G_OBJECT_CLASS(class)->dispose = bor_box_dispose;
  gtk_widget_class_set_layout_manager_type(GTK_WIDGET_CLASS(class), BOR_TYPE_LAYOUT);
  gtk_widget_class_set_css_name(GTK_WIDGET_CLASS(class), "box");
}

static void bor_box_init(BorBox *self) {}

GtkWidget *bor_box_new(void) {
  return g_object_new(BOR_TYPE_BOX, NULL);
}

void bor_box_set(BorBox *box, GtkOrientation orientation, gboolean wrap, int gap, int width, int height) {
  BorLayout *layout = BOR_LAYOUT(gtk_widget_get_layout_manager(GTK_WIDGET(box)));
  gtk_orientable_set_orientation(GTK_ORIENTABLE(layout->stack), orientation);
  gtk_box_layout_set_spacing(GTK_BOX_LAYOUT(layout->stack), gap);
  layout->wrap = wrap;
  layout->gap = gap;
  layout->width = width;
  layout->height = height;
  gtk_layout_manager_layout_changed(GTK_LAYOUT_MANAGER(layout));
}
