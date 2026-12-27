// Pairs the nodes of two frames, so a widget survives when its siblings come and go.
// Nodes have no key in the protocol, so this uses content, then label, then type.
#include "host.h"

static gboolean equal(JsonNode *a, JsonNode *b);

static gboolean equal_objects(JsonObject *a, JsonObject *b) {
  if (json_object_get_size(a) != json_object_get_size(b)) return FALSE;
  JsonObjectIter iter;
  const char *name;
  JsonNode *value;
  json_object_iter_init(&iter, a);
  while (json_object_iter_next(&iter, &name, &value)) {
    JsonNode *other = json_object_get_member(b, name);
    if (!other) return FALSE;
    if (g_str_equal(name, "on") || g_str_equal(name, "submit")) continue;
    if (!equal(value, other)) return FALSE;
  }
  return TRUE;
}

static gboolean equal(JsonNode *a, JsonNode *b) {
  if (json_node_get_node_type(a) != json_node_get_node_type(b)) return FALSE;
  if (JSON_NODE_HOLDS_OBJECT(a)) return equal_objects(json_node_get_object(a), json_node_get_object(b));
  if (!JSON_NODE_HOLDS_ARRAY(a)) return json_node_equal(a, b);
  JsonArray *x = json_node_get_array(a), *y = json_node_get_array(b);
  guint length = json_array_get_length(x);
  if (length != json_array_get_length(y)) return FALSE;
  for (guint i = 0; i < length; i++) {
    if (!equal(json_array_get_element(x, i), json_array_get_element(y, i))) return FALSE;
  }
  return TRUE;
}

static gboolean same_text(JsonObject *a, JsonObject *b, const char *name) {
  return g_str_equal(field_text(a, name, ""), field_text(b, name, ""));
}

gboolean match_reusable(JsonObject *a, JsonObject *b) {
  if (!same_text(a, b, "t")) return FALSE;
  const char *type = field_text(a, "t", "");
  if (g_str_equal(type, "text")) return same_text(a, b, "size");
  if (g_str_equal(type, "input")) return field_flag(a, "secure") == field_flag(b, "secure");
  return TRUE;
}

static gboolean similar(JsonObject *a, JsonObject *b) {
  if (!match_reusable(a, b)) return FALSE;
  return g_str_equal(field_text(a, "t", ""), "button") || (same_text(a, b, "label") && same_text(a, b, "placeholder"));
}

int *match_pair(JsonObject **before, int old_end, JsonObject **after, int new_end) {
  gboolean (*tests[])(JsonObject *, JsonObject *) = {equal_objects, similar, match_reusable};
  int *result = g_new(int, new_end + 1);
  int start = 0;
  for (int i = 0; i < new_end; i++) result[i] = -1;
  for (guint t = 0; t < G_N_ELEMENTS(tests); t++) {
    while (start < old_end && start < new_end && tests[t](before[start], after[start])) {
      result[start] = start;
      start++;
    }
    while (old_end > start && new_end > start && tests[t](before[old_end - 1], after[new_end - 1])) {
      result[--new_end] = --old_end;
    }
  }
  int from = start;
  for (int i = start; i < new_end; i++) {
    for (int j = from; j < old_end; j++) {
      if (!similar(before[j], after[i])) continue;
      result[i] = j;
      from = j + 1;
      break;
    }
  }
  return result;
}
