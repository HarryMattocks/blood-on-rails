// Shared declarations of the Windows host. The contract is docs/PROTOCOL.md.
#pragma once
#define UNICODE
#define _UNICODE
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <windowsx.h>
#include <commctrl.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

#include "app.h" // APP_NAME, APP_ID, APP_VERSION, written by build.sh

#define REPLY_BIT 0x80000000u
#define TARGET_REDRAW 0xFFFFFFFFu

enum { WM_BOR_EVENT = WM_APP + 1, WM_BOR_FETCHED, WM_BOR_IMAGE };

// ---- json.c

typedef struct J J;
struct J {
    char kind; // o a s n t f 0
    double num;
    wchar_t *s; // string value
    int len;
    char *key; // member name inside an object
    J *kids, *next;
    uint32_t sig; // see view.c
};

typedef struct Arena Arena;
Arena *arena_new(void);
void arena_free(Arena *a);
J *json_parse(Arena *a, const char *text, size_t len);
J *json_get(const J *o, const char *key);
const wchar_t *json_str(const J *o, const char *key); // NULL when absent
double json_num(const J *o, const char *key, double fallback);
bool json_bool(const J *o, const char *key);
bool json_target(const J *o, const char *key, uint32_t *out);

// ---- io.c

typedef struct {
    uint8_t *p;
    size_t len;
} Bytes;

char *to_utf8(const wchar_t *w, int len, size_t *out_len); // free() it
wchar_t *to_wide(const char *s, size_t len);               // free() it
wchar_t *copy_wide(const wchar_t *s);
void log_line(const char *what, const char *detail);
void paths_init(void);
Bytes state_load(void);
void state_save(const uint8_t *p, size_t len);
void state_clear(void);

typedef struct {
    HWND to;
    wchar_t *url, *method;
    char *body;
    size_t body_len;
    uint32_t ok, err;
    bool has_ok, has_err;
    // result
    bool good;
    Bytes data; // response body, or a UTF-8 message when !good
} Fetch;
void fetch_start(Fetch *f, UINT message);
void fetch_free(Fetch *f);
void open_url(HWND w, const wchar_t *url);
void copy_text(HWND w, const wchar_t *text);

typedef struct Image Image;
struct Image {
    wchar_t *src;
    int w, h; // 0 until decoded
    void *source; // IWICBitmapSource
    Image *next;
};
Image *image_get(HWND w, const wchar_t *src);
void image_fetched(Fetch *f);
HBITMAP image_render(Image *im, int w, int h, COLORREF bg);

// ---- view.c

void view_init(HWND main);
void view_frame(J *tree);  // reconcile controls with a new tree, then lay out
void view_layout(void);
void view_restyle(void);   // DPI, theme or font size changed
bool view_key(MSG *m);     // true when the key was used
bool view_event(void *ev, uint32_t *target, char **value, size_t *len);
void view_restore_focus(void);
LRESULT CALLBACK pane_proc(HWND w, UINT m, WPARAM wp, LPARAM lp);
