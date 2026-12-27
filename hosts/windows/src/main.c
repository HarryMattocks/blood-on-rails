// The window, the calls into the core, and effects.
#include "bor.h"
#include <objbase.h>
#include <stdio.h>

extern uint64_t bor_start(uint64_t now_ms, int32_t tz_min, uint64_t seed, uint8_t *out, size_t out_len);
extern uint64_t bor_step(const uint8_t *state, size_t state_len, uint32_t target, const uint8_t *value, size_t value_len,
                         uint64_t now_ms, int32_t tz_min, uint64_t seed, uint8_t *out, size_t out_len);
extern const char *blood_last_trap_msg(void);
BOOLEAN NTAPI SystemFunction036(PVOID, ULONG); // RtlGenRandom

#define RESTYLE ((UINT_PTR)1 << 40) // a timer id no effect reaches

static HWND window;
static Bytes state, saved;
static Arena *arena; // holds the frame on screen
static J *frame;
static uint8_t *out;
static size_t out_cap = 65536;

typedef struct Timer Timer;
struct Timer {
    UINT_PTR id;
    uint32_t to;
    Timer *next;
};
static Timer *timers;

static uint64_t now_ms(void) {
    FILETIME f;
    GetSystemTimePreciseAsFileTime(&f);
    return (((uint64_t)f.dwHighDateTime << 32 | f.dwLowDateTime) - 116444736000000000ull) / 10000;
}

static int32_t tz_min(void) {
    TIME_ZONE_INFORMATION z;
    DWORD k = GetTimeZoneInformation(&z);
    return -(int32_t)(z.Bias + (k == TIME_ZONE_ID_DAYLIGHT ? z.DaylightBias : k == TIME_ZONE_ID_STANDARD ? z.StandardBias : 0));
}

// Calls the core. True when `out` holds a new frame of *len bytes.
static bool call(bool start, uint32_t target, const char *value, size_t value_len, uint64_t *len) {
    uint64_t now = now_ms(), seed;
    int32_t tz = tz_min();
    SystemFunction036(&seed, sizeof seed);
    for (;;) {
        if (!out && !(out = malloc(out_cap))) return false;
        uint64_t n = start ? bor_start(now, tz, seed, out, out_cap)
                           : bor_step(state.p, state.len, target, (const uint8_t *)(value_len ? value : NULL), value_len, now, tz, seed, out, out_cap);
        if (!n) {
            const char *msg = blood_last_trap_msg();
            log_line("trap", msg ? msg : "unknown");
            return false;
        }
        if (n <= out_cap) {
            *len = n;
            return true;
        }
        free(out);
        out = NULL;
        out_cap = n + n / 2;
    }
}

static wchar_t *dup_str(J *o, const char *key, const wchar_t *fallback) {
    const wchar_t *s = json_str(o, key);
    return copy_wide(s ? s : fallback);
}

static void run_effects(J *list) {
    for (J *e = list && list->kind == 'a' ? list->kids : NULL; e; e = e->next) {
        const wchar_t *kind = json_str(e, "fx");
        if (!kind) continue;
        if (!wcscmp(kind, L"fetch")) {
            Fetch *f = calloc(1, sizeof *f);
            f->to = window;
            f->url = dup_str(e, "url", L"");
            f->method = dup_str(e, "method", L"GET");
            CharUpperW(f->method);
            const wchar_t *body = json_str(e, "body");
            if (body) f->body = to_utf8(body, -1, &f->body_len);
            f->has_ok = json_target(e, "ok", &f->ok);
            f->has_err = json_target(e, "err", &f->err);
            fetch_start(f, WM_BOR_FETCHED);
        } else if (!wcscmp(kind, L"after")) {
            static UINT_PTR next_id = 1;
            Timer *t = calloc(1, sizeof *t);
            if (!json_target(e, "to", &t->to)) {
                free(t);
                continue;
            }
            double ms = json_num(e, "ms", 0);
            t->id = next_id++;
            t->next = timers;
            timers = t;
            SetTimer(window, t->id, ms < USER_TIMER_MINIMUM ? USER_TIMER_MINIMUM : ms > USER_TIMER_MAXIMUM ? USER_TIMER_MAXIMUM : (UINT)ms, NULL);
        } else if (!wcscmp(kind, L"open")) {
            const wchar_t *url = json_str(e, "url");
            if (url) open_url(window, url);
        } else if (!wcscmp(kind, L"copy")) {
            const wchar_t *text = json_str(e, "text");
            if (text) copy_text(window, text);
        }
    }
}

// Takes the frame in `out`: state, title, tree, then effects.
static bool take_frame(uint64_t len, bool effects) {
    uint32_t n = len >= 4 ? (uint32_t)out[0] | (uint32_t)out[1] << 8 | (uint32_t)out[2] << 16 | (uint32_t)out[3] << 24 : 0;
    Arena *a = arena_new();
    J *j = len >= 4 && n <= len - 4 ? json_parse(a, (const char *)out + 4 + n, (size_t)(len - 4 - n)) : NULL;
    J *tree = json_get(j, "tree");
    if (!tree || json_num(j, "v", 0) != 1) {
        log_line("frame", "is not protocol version 1");
        arena_free(a);
        return false;
    }
    free(state.p);
    state.p = n ? memcpy(malloc(n), out + 4, n) : NULL;
    state.len = n;
    if (json_bool(j, "persist")) {
        if (saved.len != n || (n && memcmp(saved.p, state.p, n))) {
            state_save(state.p, n);
            free(saved.p);
            saved.p = n ? memcpy(malloc(n), state.p, n) : NULL;
            saved.len = n;
        }
    } else if (saved.p) {
        state_clear();
        free(saved.p);
        saved = (Bytes){0};
    }
    const wchar_t *title = json_str(j, "title"), *was = json_str(frame, "title");
    if (!title) title = APP_NAME;
    if (!was || wcscmp(title, was)) SetWindowTextW(window, title);
    view_frame(tree);
    arena_free(arena); // the views now point into the new frame
    arena = a;
    frame = j;
    if (effects) run_effects(json_get(j, "fx"));
    return true;
}

static void step(uint32_t target, const char *value, size_t len) {
    uint64_t n;
    if (!(call(false, target, value, len, &n) && take_frame(n, true)) && frame) view_frame(json_get(frame, "tree")); // put the controls back
}

static void boot(void) {
    uint64_t n;
    saved = state_load();
    if (saved.len) {
        state.p = memcpy(malloc(saved.len), saved.p, saved.len);
        state.len = saved.len;
        if (call(false, TARGET_REDRAW, NULL, 0, &n) && take_frame(n, false)) return;
        free(state.p);
        state = (Bytes){0};
    }
    if (!call(true, 0, NULL, 0, &n) || !take_frame(n, true)) {
        MessageBoxW(window, L"This app could not start. The reason is in host.log.", APP_NAME, MB_ICONERROR);
        ExitProcess(1);
    }
}

static LRESULT CALLBACK main_proc(HWND w, UINT m, WPARAM wp, LPARAM lp) {
    switch (m) {
    case WM_BOR_EVENT: {
        uint32_t target;
        char *value = NULL;
        size_t len = 0;
        if (view_event((void *)lp, &target, &value, &len)) step(target, value, len);
        free(value);
        return 0;
    }
    case WM_BOR_FETCHED: {
        Fetch *f = (Fetch *)lp;
        if (f->good ? f->has_ok : f->has_err) step(f->good ? f->ok : f->err, (char *)f->data.p, f->data.len);
        fetch_free(f);
        return 0;
    }
    case WM_BOR_IMAGE:
        image_fetched((Fetch *)lp);
        fetch_free((Fetch *)lp);
        view_layout();
        return 0;
    case WM_TIMER:
        if (wp == RESTYLE) {
            KillTimer(w, wp);
            view_restyle();
            return 0;
        }
        for (Timer **p = &timers; *p; p = &(*p)->next)
            if ((*p)->id == wp) {
                Timer *t = *p;
                uint32_t to = t->to;
                *p = t->next;
                free(t);
                KillTimer(w, wp);
                step(to, NULL, 0);
                break;
            }
        return 0;
    case WM_SIZE:
        if (wp != SIZE_MINIMIZED) view_layout();
        return 0;
    case WM_GETMINMAXINFO: {
        int dpi = (int)GetDpiForWindow(w);
        ((MINMAXINFO *)lp)->ptMinTrackSize = (POINT){MulDiv(280, dpi, 96), MulDiv(240, dpi, 96)};
        return 0;
    }
    case WM_SETFOCUS: view_restore_focus(); return 0;
    case WM_DPICHANGED: {
        RECT *r = (RECT *)lp;
        SetWindowPos(w, NULL, r->left, r->top, r->right - r->left, r->bottom - r->top, SWP_NOZORDER | SWP_NOACTIVATE);
        view_restyle();
        return 0;
    }
    case WM_SETTINGCHANGE:
    case WM_SYSCOLORCHANGE:
        SetTimer(w, RESTYLE, 100, NULL); // these arrive in bursts
        break;
    case WM_DESTROY: PostQuitMessage(0); return 0;
    }
    return pane_proc(w, m, wp, lp);
}

static int run(void) {
    HINSTANCE self = GetModuleHandleW(NULL);
    CoInitializeEx(NULL, COINIT_APARTMENTTHREADED);
    InitCommonControlsEx(&(INITCOMMONCONTROLSEX){sizeof(INITCOMMONCONTROLSEX), ICC_STANDARD_CLASSES | ICC_BAR_CLASSES | ICC_PROGRESS_CLASS | ICC_TAB_CLASSES});
    paths_init();
    HICON big = NULL, small = NULL;
    LoadIconMetric(self, MAKEINTRESOURCEW(1), LIM_LARGE, &big);
    LoadIconMetric(self, MAKEINTRESOURCEW(1), LIM_SMALL, &small);
    WNDCLASSEXW c = {.cbSize = sizeof c, .lpfnWndProc = main_proc, .hInstance = self, .hIcon = big, .hIconSm = small, .hCursor = LoadCursorW(NULL, IDC_ARROW), .lpszClassName = L"BorWindow"};
    RegisterClassExW(&c);
    c.lpfnWndProc = pane_proc;
    c.lpszClassName = L"BorPane";
    RegisterClassExW(&c);
    window = CreateWindowExW(WS_EX_CONTROLPARENT, L"BorWindow", APP_NAME, WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN, CW_USEDEFAULT, CW_USEDEFAULT, 0, 0, NULL, NULL, self, NULL);
    if (!window) return 1;
    int dpi = (int)GetDpiForWindow(window);
    MONITORINFO mi = {sizeof mi};
    GetMonitorInfoW(MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST), &mi);
    int w = min(MulDiv(560, dpi, 96), mi.rcWork.right - mi.rcWork.left), h = min(MulDiv(720, dpi, 96), mi.rcWork.bottom - mi.rcWork.top);
    RECT r;
    GetWindowRect(window, &r);
    SetWindowPos(window, NULL, min(r.left, mi.rcWork.right - w), min(r.top, mi.rcWork.bottom - h), w, h, SWP_NOZORDER | SWP_NOACTIVATE);
    view_init(window);
    boot();
    ShowWindow(window, SW_SHOWDEFAULT);
    MSG m;
    while (GetMessageW(&m, NULL, 0, 0) > 0) {
        if (view_key(&m)) continue;
        TranslateMessage(&m);
        DispatchMessageW(&m);
    }
    return (int)m.wParam;
}

void WinMainCRTStartup(void) { ExitProcess((UINT)run()); }
