// The tree: keeps native controls in step with each frame, lays them out and paints
// the few things that are not controls (box backgrounds and dividers).
#define COBJMACROS
#include "bor.h"
#include <math.h>
#include <stdio.h>
#include <oleacc.h>
#include <uxtheme.h>
#include <vssym32.h>

typedef enum { ROOT, COL, ROW, SCROLL, TEXT, BUTTON, FIELD, TOGGLE, SLIDER, PICKER, PROGRESS, IMAGE, SPACER, DIVIDER, TABS, TAB } Type;

typedef struct View View;
typedef struct {
    int avail, w, h, least; // least: the height it can shrink to
    unsigned pass;
} Size;
struct View {
    Type type;
    J *n;
    View *up, *pane; // pane: nearest ROOT or SCROLL above, whose window holds our controls
    View **kids;
    int count;
    HWND w, label;   // control and the text above it
    RECT r, label_r; // in the pane's coordinates, before scrolling
    COLORREF bg;     // what is behind the content
    bool on_bg;      // bg came from the core, not the system
    unsigned id;
    int pending;     // events posted and not handled yet
    bool cancel;     // the picker's list was closed without a choice
    bool force;      // take the core's text even without an `on`
    Size size[2];
    int size_at;
    int scroll, content, view_h; // panes only
    bool bar;
    HBITMAP bmp;
    int bmp_w, bmp_h;
    COLORREF bmp_bg;
    void *bmp_from;
    int wheel;
};

typedef struct {
    unsigned id;
    bool submit;
    char *value;
    size_t len;
} Event;

static HWND main_w;
static View *root;
static unsigned next_id = 1, pass = 1;
static int dpi = 96;
static bool dark, busy;
static HFONT fonts[4][2][2];
static wchar_t face[LF_FACESIZE];
static double text_scale = 1;
static IAccPropServices *acc;
static HWND last_focus;

static const GUID acc_name = {0x608d3df8, 0x8128, 0x4aa7, {0xa4, 0x28, 0xf5, 0x5e, 0x49, 0x26, 0x72, 0x91}};

static int S(double v) { return (int)floor(v * dpi / 96 + .5); }

// ---- Colours and fonts

static COLORREF window_bg(void) { return dark ? RGB(32, 32, 32) : GetSysColor(COLOR_WINDOW); }
static COLORREF field_bg(void) { return dark ? RGB(45, 45, 45) : GetSysColor(COLOR_WINDOW); }

static bool parse_color(const wchar_t *s, COLORREF *out) {
    if (!s || s[0] != '#' || lstrlenW(s) != 7) return false;
    wchar_t *end;
    unsigned long v = wcstoul(s + 1, &end, 16);
    if (*end) return false;
    *out = RGB(v >> 16, v >> 8 & 255, v & 255);
    return true;
}

static bool is_light(COLORREF c) { return GetRValue(c) * 299 + GetGValue(c) * 587 + GetBValue(c) * 114 > 140000; }

static COLORREF text_color(View *v) {
    COLORREF c;
    if (parse_color(json_str(v->n, "color"), &c)) return c;
    bool muted = v->type == TEXT && json_bool(v->n, "muted");
    if (v->on_bg) return is_light(v->bg) ? (muted ? RGB(90, 90, 90) : RGB(0, 0, 0)) : (muted ? RGB(200, 200, 200) : RGB(255, 255, 255));
    if (dark) return muted ? RGB(170, 170, 170) : RGB(255, 255, 255);
    return GetSysColor(muted ? COLOR_GRAYTEXT : COLOR_WINDOWTEXT);
}

// Sits on a button face, which follows the system rather than the box behind it.
static COLORREF danger_color(void) { return dark ? RGB(255, 153, 164) : RGB(196, 43, 28); }

static HFONT font(int size, bool bold, bool strike) {
    static const int px[] = {28, 20, 14, 12};
    HFONT *f = &fonts[size][bold][strike];
    if (!*f) {
        LOGFONTW lf = {.lfHeight = -S(px[size] * text_scale), .lfWeight = bold ? FW_SEMIBOLD : FW_NORMAL, .lfStrikeOut = strike, .lfCharSet = DEFAULT_CHARSET, .lfQuality = CLEARTYPE_QUALITY};
        lstrcpyW(lf.lfFaceName, face);
        *f = CreateFontIndirectW(&lf);
    }
    return *f;
}

static HFONT view_font(View *v) {
    if (v->type != TEXT) return font(2, false, false);
    const wchar_t *s = json_str(v->n, "size");
    int size = !s ? 2 : !wcscmp(s, L"title") ? 0 : !wcscmp(s, L"heading") ? 1 : !wcscmp(s, L"caption") ? 3 : 2;
    return font(size, size < 2 || json_bool(v->n, "bold"), json_bool(v->n, "strike"));
}

static void theme_control(HWND w, Type type) {
    const wchar_t *name = !dark ? NULL : type == FIELD || type == PICKER ? L"DarkMode_CFD" : L"DarkMode_Explorer";
    SetWindowTheme(w, name, NULL);
    COMBOBOXINFO ci = {sizeof ci};
    if (type == PICKER && GetComboBoxInfo(w, &ci)) SetWindowTheme(ci.hwndList, dark ? L"DarkMode_Explorer" : NULL, NULL);
}

static void read_style(void) {
    HIGHCONTRASTW hc = {sizeof hc};
    SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof hc, &hc, 0);
    DWORD light = 1, size = sizeof light, percent = 100;
    RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize", L"AppsUseLightTheme", RRF_RT_REG_DWORD, NULL, &light, &size);
    dark = !light && !(hc.dwFlags & HCF_HIGHCONTRASTON);
    size = sizeof percent;
    RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Accessibility", L"TextScaleFactor", RRF_RT_REG_DWORD, NULL, &percent, &size);
    text_scale = percent >= 100 && percent <= 225 ? percent / 100.0 : 1;
    NONCLIENTMETRICSW m = {sizeof m};
    SystemParametersInfoW(SPI_GETNONCLIENTMETRICS, sizeof m, &m, 0);
    lstrcpynW(face, m.lfMessageFont.lfFaceName, LF_FACESIZE);

    // Dark scroll bars and menus. Windows offers this only by ordinal; it is absent before 1903.
    HMODULE ux = GetModuleHandleW(L"uxtheme.dll");
    int (WINAPI *set_mode)(int) = (void *)GetProcAddress(ux, MAKEINTRESOURCEA(135));
    DWORD build = 0;
    LONG (WINAPI *version)(OSVERSIONINFOW *) = (void *)GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "RtlGetVersion");
    OSVERSIONINFOW os = {sizeof os};
    if (version && !version(&os)) build = os.dwBuildNumber;
    if (set_mode && build >= 18362) set_mode(1);
    BOOL on = dark;
    HRESULT (WINAPI *set_attr)(HWND, DWORD, const void *, DWORD) = (void *)GetProcAddress(LoadLibraryW(L"dwmapi.dll"), "DwmSetWindowAttribute");
    if (set_attr) set_attr(main_w, 20, &on, sizeof on);
}

// ---- Reading nodes

static Type type_of(const J *n) {
    static const struct { const wchar_t *t; Type type; } names[] = {
        {L"col", COL}, {L"row", ROW}, {L"scroll", SCROLL}, {L"text", TEXT}, {L"button", BUTTON}, {L"input", FIELD},
        {L"toggle", TOGGLE}, {L"slider", SLIDER}, {L"picker", PICKER}, {L"progress", PROGRESS}, {L"image", IMAGE},
        {L"spacer", SPACER}, {L"divider", DIVIDER}, {L"tabs", TABS}, {L"tab", TAB}};
    const wchar_t *t = json_str(n, "t");
    for (size_t i = 0; t && i < sizeof names / sizeof *names; i++)
        if (!wcscmp(t, names[i].t)) return names[i].type;
    return COL; // unknown types draw their kids
}

static bool boxed(Type t) { return t == COL || t == ROW || t == SCROLL || t == TAB || t == TABS || t == ROOT; }

static uint32_t mix(uint32_t h, const wchar_t *s) {
    for (; s && *s; s++) h = (h ^ *s) * 16777619u;
    return (h ^ 0xFFFF) * 16777619u;
}

// What a node looks like it is, without the values that change as people use it.
static uint32_t signature(J *n) {
    if (n->sig) return n->sig;
    uint32_t h = mix(2166136261u, json_str(n, "t"));
    static const char *keys[] = {"label", "placeholder", "s", "src"};
    for (int i = 0; i < 4; i++) h = mix(h, json_str(n, keys[i]));
    J *kids = json_get(n, "kids");
    for (J *k = kids && kids->kind == 'a' ? kids->kids : NULL; k; k = k->next) h = (h ^ signature(k)) * 16777619u;
    return n->sig = h ? h : 1;
}

static J *selected_tab(J *tabs, int *index) {
    J *kids = json_get(tabs, "kids"), *first = kids ? kids->kids : NULL;
    const wchar_t *value = json_str(tabs, "value");
    int i = 0;
    for (J *k = first; k; k = k->next, i++) {
        const wchar_t *l = json_str(k, "label");
        if (value && l && !wcscmp(l, value)) {
            if (index) *index = i;
            return k;
        }
    }
    if (index) *index = first ? 0 : -1;
    return first;
}

// ---- Creating controls

static LRESULT CALLBACK control_proc(HWND w, UINT m, WPARAM wp, LPARAM lp, UINT_PTR id, DWORD_PTR ref);

static HWND make(View *v, DWORD ex, const wchar_t *cls, DWORD style) {
    HWND w = CreateWindowExW(ex, cls, L"", WS_CHILD | WS_CLIPSIBLINGS | style, 0, 0, 0, 0, v->pane->w, NULL, GetModuleHandleW(NULL), NULL);
    SetWindowLongPtrW(w, GWLP_USERDATA, (LONG_PTR)v);
    return w;
}

static bool has_label(Type t) { return t == FIELD || t == SLIDER || t == PICKER || t == PROGRESS; }

static void create_control(View *v) {
    const DWORD tab = WS_TABSTOP;
    switch (v->type) {
    case SCROLL: v->w = make(v, WS_EX_CONTROLPARENT, L"BorPane", WS_CLIPCHILDREN | WS_VSCROLL); break;
    case TEXT: v->w = make(v, 0, WC_STATICW, SS_LEFT | SS_NOPREFIX | SS_EDITCONTROL); break;
    case BUTTON: v->w = make(v, 0, WC_BUTTONW, BS_PUSHBUTTON | tab); break;
    case FIELD: v->w = make(v, WS_EX_CLIENTEDGE, WC_EDITW, ES_LEFT | ES_AUTOHSCROLL | tab | (json_bool(v->n, "secure") ? ES_PASSWORD : 0)); break;
    case TOGGLE: v->w = make(v, 0, WC_BUTTONW, BS_CHECKBOX | BS_MULTILINE | tab); break;
    case SLIDER: v->w = make(v, 0, TRACKBAR_CLASSW, TBS_HORZ | TBS_NOTICKS | TBS_BOTH | tab); break;
    case PICKER: v->w = make(v, 0, WC_COMBOBOXW, CBS_DROPDOWNLIST | WS_VSCROLL | tab); break;
    case PROGRESS: v->w = make(v, 0, PROGRESS_CLASSW, 0); break;
    case IMAGE: v->w = make(v, 0, WC_STATICW, SS_BITMAP | SS_NOPREFIX); break;
    case TABS: v->w = make(v, 0, WC_TABCONTROLW, TCS_TABS | tab); break;
    default: return;
    }
    if (v->type == SCROLL) SetWindowTheme(v->w, dark ? L"DarkMode_Explorer" : NULL, NULL);
    else theme_control(v->w, v->type);
    if (v->type != SCROLL) SetWindowSubclass(v->w, control_proc, 1, 0);
    if (v->type == PROGRESS) SendMessageW(v->w, PBM_SETRANGE32, 0, 1000);
    SendMessageW(v->w, WM_SETFONT, (WPARAM)view_font(v), 0);
}

static void destroy(View *v) {
    for (int i = 0; i < v->count; i++) destroy(v->kids[i]);
    free(v->kids);
    if (acc && v->w) IAccPropServices_ClearHwndProps(acc, v->w, (DWORD)OBJID_CLIENT, CHILDID_SELF, &acc_name, 1);
    if (v->label) DestroyWindow(v->label);
    if (v->w) DestroyWindow(v->w);
    if (v->bmp) DeleteObject(v->bmp);
    free(v);
}

// ---- Applying a node to its control

static void set_text(HWND w, const wchar_t *s) {
    int n = GetWindowTextLengthW(w);
    if (n == lstrlenW(s)) {
        wchar_t *old = malloc(((size_t)n + 1) * 2);
        old[0] = 0;
        GetWindowTextW(w, old, n + 1);
        bool same = !wcscmp(old, s);
        free(old);
        if (same) return;
    }
    SetWindowTextW(w, s);
}

static void name_control(HWND w, const wchar_t *name) {
    static bool tried;
    if (!acc && !tried) {
        tried = true;
        static const GUID cls = {0xb5f8350b, 0x0548, 0x48b1, {0xa6, 0xee, 0x88, 0xbd, 0x00, 0xb4, 0xa5, 0xe7}};
        static const GUID iid = {0x6e26e776, 0x04f0, 0x495d, {0x80, 0xe4, 0x33, 0x30, 0x35, 0x2e, 0x31, 0x69}};
        CoCreateInstance(&cls, NULL, CLSCTX_INPROC_SERVER, &iid, (void **)&acc);
    }
    if (acc) IAccPropServices_SetHwndPropStr(acc, w, (DWORD)OBJID_CLIENT, CHILDID_SELF, acc_name, name);
}

// A push button and a check box read & as an access key.
static wchar_t *escape(const wchar_t *s) {
    wchar_t *out = malloc(((size_t)lstrlenW(s) * 2 + 1) * 2), *o = out;
    for (; *s; s++) {
        if (*s == '&') *o++ = '&';
        *o++ = *s;
    }
    *o = 0;
    return out;
}

typedef struct {
    double lo, hi, step;
    int count;
} Range;

static Range range_of(J *n) {
    Range r = {json_num(n, "min", 0), json_num(n, "max", 100), json_num(n, "step", 0), 0};
    if (!(r.hi > r.lo)) r.hi = r.lo + 1;
    if (!(r.step > 0)) r.step = (r.hi - r.lo) / 100;
    if ((r.hi - r.lo) / r.step > 100000) r.step = (r.hi - r.lo) / 100000;
    r.count = (int)floor((r.hi - r.lo) / r.step + 1e-9);
    if (r.count < 1) r.count = 1;
    return r;
}

static int slider_pos(J *n) {
    Range r = range_of(n);
    double p = floor((json_num(n, "value", r.lo) - r.lo) / r.step + .5);
    return p < 0 ? 0 : p > r.count ? r.count : (int)p;
}

static void apply_input(View *v, J *old) {
    const wchar_t *value = json_str(v->n, "value"), *before = json_str(old, "value");
    uint32_t t;
    SendMessageW(v->w, EM_SETCUEBANNER, TRUE, (LPARAM)(json_str(v->n, "placeholder") ? json_str(v->n, "placeholder") : L""));
    // More typing is on its way to the core, so this value is already out of date.
    if (!value || v->pending) return;
    // Nobody hears what is typed here until submit: keep it unless the core changes its value.
    if (!json_target(v->n, "on", &t) && !v->force && before && !wcscmp(before, value)) return;
    v->force = false;
    int n = GetWindowTextLengthW(v->w);
    wchar_t *now = malloc(((size_t)n + 1) * 2);
    now[0] = 0;
    GetWindowTextW(v->w, now, n + 1);
    if (wcscmp(now, value)) {
        DWORD a = 0, b = 0;
        SendMessageW(v->w, EM_GETSEL, (WPARAM)&a, (LPARAM)&b);
        bool at_end = (int)b >= n;
        SetWindowTextW(v->w, value);
        if (GetFocus() == v->w) {
            int len = lstrlenW(value);
            if (at_end) a = a == b ? (DWORD)len : a, b = (DWORD)len;
            SendMessageW(v->w, EM_SETSEL, a, b);
            SendMessageW(v->w, EM_SCROLLCARET, 0, 0);
        }
    }
    free(now);
}

static void apply_picker(View *v) {
    J *o = json_get(v->n, "options");
    J *k = o && o->kind == 'a' ? o->kids : NULL;
    int count = (int)SendMessageW(v->w, CB_GETCOUNT, 0, 0), i = 0, pick = -1;
    const wchar_t *value = json_str(v->n, "value");
    bool same = true;
    for (J *j = k; j; j = j->next, i++) {
        const wchar_t *s = j->s ? j->s : L"";
        if (pick < 0 && value && !wcscmp(s, value)) pick = i;
        if (!same) continue;
        LRESULT n = i < count ? SendMessageW(v->w, CB_GETLBTEXTLEN, (WPARAM)i, 0) : -1;
        if (n != lstrlenW(s)) { same = false; continue; }
        wchar_t *t = malloc(((size_t)n + 1) * 2);
        SendMessageW(v->w, CB_GETLBTEXT, (WPARAM)i, (LPARAM)t);
        same = !wcscmp(t, s);
        free(t);
    }
    if (!same || i != count) {
        SendMessageW(v->w, CB_RESETCONTENT, 0, 0);
        for (J *j = k; j; j = j->next) SendMessageW(v->w, CB_ADDSTRING, 0, (LPARAM)(j->s ? j->s : L""));
    }
    if (!SendMessageW(v->w, CB_GETDROPPEDSTATE, 0, 0) && SendMessageW(v->w, CB_GETCURSEL, 0, 0) != pick) SendMessageW(v->w, CB_SETCURSEL, (WPARAM)pick, 0);
}

static void apply_tabs(View *v) {
    J *kids = json_get(v->n, "kids");
    int i = 0, count = TabCtrl_GetItemCount(v->w), at;
    for (J *k = kids ? kids->kids : NULL; k; k = k->next, i++) {
        const wchar_t *l = json_str(k, "label");
        wchar_t *text = escape(l ? l : L""), old[256] = L"";
        TCITEMW it = {.mask = TCIF_TEXT, .pszText = old, .cchTextMax = 256};
        if (i >= count) {
            it.pszText = text;
            SendMessageW(v->w, TCM_INSERTITEMW, (WPARAM)i, (LPARAM)&it);
        } else if (SendMessageW(v->w, TCM_GETITEMW, (WPARAM)i, (LPARAM)&it), wcscmp(it.pszText, text)) {
            it.pszText = text;
            SendMessageW(v->w, TCM_SETITEMW, (WPARAM)i, (LPARAM)&it);
        }
        free(text);
    }
    while (count > i) SendMessageW(v->w, TCM_DELETEITEM, (WPARAM)--count, 0);
    selected_tab(v->n, &at);
    if (TabCtrl_GetCurSel(v->w) != at) TabCtrl_SetCurSel(v->w, at);
}

static void apply(View *v, J *old) {
    const wchar_t *label = json_str(v->n, "label"), *s;
    if (!label) label = L"";
    if (has_label(v->type)) {
        if (*label && !v->label) {
            v->label = make(v, 0, WC_STATICW, SS_LEFT | SS_NOPREFIX | SS_EDITCONTROL);
            SendMessageW(v->label, WM_SETFONT, (WPARAM)font(2, false, false), 0);
        }
        if (v->label && !*label) {
            DestroyWindow(v->label);
            v->label = NULL;
        }
        if (v->label) set_text(v->label, label);
        const wchar_t *name = *label ? label : v->type == FIELD && (s = json_str(v->n, "placeholder")) ? s : L"";
        const wchar_t *before = json_str(old, "label"), *hint = json_str(old, "placeholder");
        if (!old || wcscmp(before && *before ? before : v->type == FIELD && hint ? hint : L"", name)) name_control(v->w, name);
        if (v->type == SLIDER || v->type == PROGRESS) set_text(v->w, label); // never drawn, read by screen readers
    }
    switch (v->type) {
    case TEXT:
        s = json_str(v->n, "s");
        set_text(v->w, s ? s : L"");
        break;
    case BUTTON:
    case TOGGLE: {
        wchar_t *e = escape(label);
        set_text(v->w, e);
        free(e);
        if (v->type == TOGGLE) {
            WPARAM on = json_bool(v->n, "value") ? BST_CHECKED : BST_UNCHECKED;
            if ((WPARAM)SendMessageW(v->w, BM_GETCHECK, 0, 0) != on) SendMessageW(v->w, BM_SETCHECK, on, 0);
        } else {
            s = json_str(v->n, "role");
            LONG kind = s && !wcscmp(s, L"primary") ? BS_DEFPUSHBUTTON : BS_PUSHBUTTON;
            if ((GetWindowLongW(v->w, GWL_STYLE) & BS_TYPEMASK) != kind) SendMessageW(v->w, BM_SETSTYLE, (WPARAM)kind, TRUE);
        }
        break;
    }
    case FIELD: apply_input(v, old); break;
    case SLIDER: {
        Range r = range_of(v->n);
        if (SendMessageW(v->w, TBM_GETRANGEMAX, 0, 0) != r.count) {
            SendMessageW(v->w, TBM_SETRANGEMIN, FALSE, 0);
            SendMessageW(v->w, TBM_SETRANGEMAX, TRUE, r.count);
            SendMessageW(v->w, TBM_SETPAGESIZE, 0, max(1, r.count / 10));
        }
        int p = slider_pos(v->n);
        if (!v->pending && SendMessageW(v->w, TBM_GETPOS, 0, 0) != p) SendMessageW(v->w, TBM_SETPOS, TRUE, p);
        break;
    }
    case PICKER: apply_picker(v); break;
    case PROGRESS: {
        J *value = json_get(v->n, "value");
        LONG style = GetWindowLongW(v->w, GWL_STYLE);
        bool moving = style & PBS_MARQUEE, want = !value;
        if (moving != want) {
            SendMessageW(v->w, PBM_SETMARQUEE, (WPARAM)want, 30);
            SetWindowLongW(v->w, GWL_STYLE, want ? style | PBS_MARQUEE : style & ~PBS_MARQUEE);
            if (want) SendMessageW(v->w, PBM_SETMARQUEE, TRUE, 30);
        }
        if (value) {
            double x = json_num(v->n, "value", 0);
            SendMessageW(v->w, PBM_SETPOS, (WPARAM)(x <= 0 ? 0 : x >= 1 ? 1000 : x * 1000), 0);
        }
        break;
    }
    case IMAGE:
        set_text(v->w, label);
        if (!old) name_control(v->w, label);
        break;
    case TABS: apply_tabs(v); break;
    default: break;
    }
    if (v->type == TEXT) SendMessageW(v->w, WM_SETFONT, (WPARAM)view_font(v), FALSE);
    if (v->w && v->type >= BUTTON && v->type <= PICKER) {
        uint32_t t;
        bool live = !json_bool(v->n, "disabled") && (json_target(v->n, "on", &t) || json_target(v->n, "submit", &t));
        if (IsWindowEnabled(v->w) != live) EnableWindow(v->w, live);
    }
    if (v->type == TEXT || v->type == BUTTON) InvalidateRect(v->w, NULL, FALSE);
}

// ---- Matching the new tree to the controls on screen

static bool reusable(View *v, J *n) {
    Type t = type_of(n);
    if (v->type != t) return false;
    if (t == FIELD) return json_bool(v->n, "secure") == json_bool(n, "secure");
    if (t == TAB) {
        const wchar_t *a = json_str(v->n, "label"), *b = json_str(n, "label");
        return a && b ? !wcscmp(a, b) : a == b;
    }
    return true;
}

static bool alike(View *v, J *n) { return signature(v->n) == signature(n) && reusable(v, n); }

static void reconcile(View *v, J *n);

static View *create(View *up, J *n) {
    View *v = calloc(1, sizeof *v);
    v->type = type_of(n);
    v->n = n;
    v->up = up;
    v->id = next_id++;
    v->pane = up->type == ROOT || up->type == SCROLL ? up : up->pane;
    create_control(v);
    return v;
}

static void match_kids(View *v, J *first) {
    int m = 0;
    for (J *k = first; k; k = k->next) m++;
    J **want = malloc(((size_t)m + 1) * sizeof *want);
    View **got = calloc((size_t)m + 1, sizeof *got), **old = v->kids;
    m = 0;
    for (J *k = first; k; k = k->next)
        if (k->kind == 'o') want[m++] = k;
    int a = 0, end_new = m, end_old = v->count;
    for (; a < end_new && a < end_old && alike(old[a], want[a]); a++) got[a] = old[a], old[a] = NULL;
    for (; end_new > a && end_old > a && alike(old[end_old - 1], want[end_new - 1]); end_new--, end_old--)
        got[end_new - 1] = old[end_old - 1], old[end_old - 1] = NULL;
    // What is left changed, moved, came or went. Same content first, then same type.
    for (int round = 0; round < 2; round++)
        for (int i = a, from = a; i < end_new; i++) {
            if (got[i]) continue;
            while (from < end_old && !old[from]) from++;
            for (int k = from; k < end_old; k++)
                if (old[k] && (round ? reusable(old[k], want[i]) : alike(old[k], want[i]))) {
                    got[i] = old[k];
                    old[k] = NULL;
                    break;
                }
        }
    for (int i = a; i < end_old; i++)
        if (old[i]) destroy(old[i]);
    free(old);
    v->kids = got;
    v->count = m;
    for (int i = 0; i < m; i++) {
        bool fresh = !got[i];
        if (fresh) got[i] = create(v, want[i]);
        J *was = fresh ? NULL : got[i]->n;
        got[i]->n = want[i];
        apply(got[i], was);
        reconcile(got[i], want[i]);
    }
    free(want);
}

static void reconcile(View *v, J *n) {
    J *kids = json_get(n, "kids");
    if (v->type == TABS) {
        J *tab = selected_tab(n, NULL), *after = tab ? tab->next : NULL;
        if (tab) tab->next = NULL; // only the selected tab is on screen
        match_kids(v, tab);
        if (tab) tab->next = after;
    } else if (boxed(v->type)) {
        match_kids(v, kids && kids->kind == 'a' ? kids->kids : NULL);
    }
}

// ---- Layout. Sizes are device pixels.

static bool text_size(HFONT f, const wchar_t *s, int avail, UINT flags, int *w, int *h) {
    HDC dc = GetDC(main_w);
    HGDIOBJ old = SelectObject(dc, f);
    RECT r = {0, 0, max(avail, 1), 0};
    DrawTextW(dc, *s ? s : L" ", -1, &r, DT_CALCRECT | DT_NOPREFIX | flags);
    SelectObject(dc, old);
    ReleaseDC(main_w, dc);
    *w = r.right;
    *h = r.bottom;
    return true;
}

static int line_height(HFONT f) {
    int w, h;
    text_size(f, L"Ag", 1000, DT_SINGLELINE, &w, &h);
    return h;
}

static bool is_set(View *v, const char *key) {
    J *j = json_get(v->n, key);
    return j && j->kind == 'n';
}

static int len_of(View *v, const char *key) { return v->n ? S(json_num(v->n, key, 0)) : 0; }

static bool grows(View *v) { return v->type == SPACER || json_bool(v->n, "grow"); }

// Takes the full width of a column without being asked.
static bool fills(View *v) {
    if (is_set(v, "width")) return false;
    if (v->type == ROW || v->type == COL)
        for (int i = 0; i < v->count; i++)
            if (v->type == ROW ? grows(v->kids[i]) : fills(v->kids[i])) return true;
    return v->type == DIVIDER || v->type == SCROLL || v->type == TABS || v->type == TAB || json_bool(v->n, "grow");
}

static int align_of(View *v) { // -1 when absent
    const wchar_t *a = json_str(v->n, "align");
    return !a ? -1 : !wcscmp(a, L"start") ? 0 : !wcscmp(a, L"center") ? 1 : !wcscmp(a, L"end") ? 2 : -1;
}

static int gap_of(View *v) { return v->type == ROOT || v->type == TABS ? 0 : S(json_num(v->n, "gap", 0)); }

static Size measure(View *v, int avail);

static bool shrinks(View *v) { return v->type != BUTTON && v->type != IMAGE && v->type != SPACER && v->type != DIVIDER && !is_set(v, "width"); }

// Widths of the kids of a row that does not wrap.
static void row_widths(View *v, int inner, int *w) {
    int gap = gap_of(v), used = gap * max(0, v->count - 1), growers = 0, soft = 0;
    for (int i = 0; i < v->count; i++) {
        w[i] = measure(v->kids[i], inner).w;
        used += w[i];
        if (grows(v->kids[i])) growers++;
        if (shrinks(v->kids[i])) soft += w[i];
    }
    int spare = inner - used;
    if (spare > 0 && growers) {
        for (int i = 0; i < v->count; i++)
            if (grows(v->kids[i])) {
                int part = spare / growers--;
                w[i] += part;
                spare -= part;
            }
    } else if (spare < 0 && soft) {
        int cut = min(-spare, soft);
        for (int i = 0; i < v->count; i++)
            if (shrinks(v->kids[i]) && w[i]) {
                int part = (int)((long long)cut * w[i] / soft);
                soft -= w[i];
                cut -= part;
                w[i] = max(S(24), w[i] - part);
            }
    }
}

static int kid_width(View *v, View *k, int inner) {
    int natural = measure(k, inner).w;
    bool wide = fills(k) || (align_of(v) < 0 && !is_set(k, "width") && (boxed(k->type) || k->type == TEXT || k->type == FIELD || k->type == SLIDER || k->type == PROGRESS));
    return wide ? inner : min(natural, inner);
}

static int label_height(View *v, int avail, int *w) {
    if (!v->label) return 0;
    int h;
    text_size(font(2, false, false), json_str(v->n, "label"), avail, DT_WORDBREAK | DT_EDITCONTROL, w, &h);
    return h + S(4);
}

// Just the row of tabs. The control's own page area stays hidden: the pane draws the page.
static int tabs_height(View *v) {
    RECT r = {0};
    TabCtrl_GetItemRect(v->w, 0, &r);
    return r.bottom > 0 ? r.bottom + S(1) : line_height(font(2, false, false)) + S(12);
}

static Size measure_new(View *v, int avail) {
    Size z = {.avail = avail, .pass = pass};
    int fixed = is_set(v, "width") ? len_of(v, "width") : -1, lw = 0, body = line_height(font(2, false, false));
    if (fixed >= 0) avail = min(avail, fixed);
    const wchar_t *label = json_str(v->n, "label");
    if (!label) label = L"";
    switch (v->type) {
    case TEXT: {
        const wchar_t *s = json_str(v->n, "s");
        text_size(view_font(v), s ? s : L"", avail, DT_WORDBREAK | DT_EDITCONTROL | DT_EXPANDTABS, &z.w, &z.h);
        z.w = min(z.w + 1, max(avail, 1));
        break;
    }
    case BUTTON:
        text_size(font(2, false, false), label, 10000, DT_SINGLELINE, &z.w, &z.h);
        z.w += S(24);
        z.h += S(12);
        break;
    case TOGGLE: {
        int box = GetSystemMetricsForDpi(SM_CXMENUCHECK, (UINT)dpi) + S(8);
        text_size(font(2, false, false), label, max(1, avail - box), DT_WORDBREAK, &z.w, &z.h);
        z.w = min(avail, z.w + box);
        z.h = max(z.h, box) + S(4);
        break;
    }
    case FIELD:
        z.h = label_height(v, avail, &lw) + body + S(10);
        z.w = min(avail, max(lw, S(240)));
        break;
    case SLIDER:
        z.h = label_height(v, avail, &lw) + S(28);
        z.w = min(avail, max(lw, S(240)));
        break;
    case PROGRESS:
        z.h = label_height(v, avail, &lw) + S(8);
        z.w = min(avail, max(lw, S(240)));
        break;
    case PICKER: {
        J *o = json_get(v->n, "options");
        z.h = label_height(v, avail, &lw) + body + S(10);
        for (J *k = o ? o->kids : NULL; k; k = k->next) {
            int w, h;
            text_size(font(2, false, false), k->s ? k->s : L"", 10000, DT_SINGLELINE, &w, &h);
            z.w = max(z.w, w);
        }
        z.w = min(avail, max(lw, max(z.w + S(40), S(120))));
        break;
    }
    case IMAGE: {
        const wchar_t *src = json_str(v->n, "src");
        Image *im = src ? image_get(main_w, src) : NULL;
        bool has_h = is_set(v, "height");
        double iw = im && im->w ? im->w : 0, ih = im && im->h ? im->h : 0;
        z.w = fixed >= 0 ? fixed : has_h && ih ? (int)(len_of(v, "height") * iw / ih + .5) : S(iw);
        z.h = has_h ? len_of(v, "height") : iw ? (int)(z.w * ih / iw + .5) : 0;
        if (z.w > avail && z.w) {
            z.h = (int)((long long)z.h * avail / z.w);
            z.w = avail;
        }
        z.least = z.h;
        return z;
    }
    case SPACER: break;
    case DIVIDER:
        z.h = max(1, S(1));
        z.w = v->up->type == ROW ? z.h : avail;
        break;
    default: {
        int pad = v->type == ROOT ? 0 : len_of(v, "pad"), inner = max(1, avail - 2 * pad), gap = gap_of(v);
        if (v->type == TABS) z.h = z.least = tabs_height(v) + S(12);
        if (v->type == ROW && json_bool(v->n, "wrap")) {
            int x = 0, line = 0;
            for (int i = 0; i < v->count; i++) {
                Size k = measure(v->kids[i], inner);
                if (x && x + k.w > inner) z.h += line + gap, x = line = 0;
                line = max(line, k.h);
                z.w = max(z.w, x + k.w);
                x += k.w + gap;
            }
            z.h += line;
            z.least = z.h;
        } else if (v->type == ROW) {
            int *w = malloc(((size_t)v->count + 1) * sizeof *w);
            row_widths(v, inner, w);
            for (int i = 0; i < v->count; i++) {
                Size k = measure(v->kids[i], w[i]);
                z.w += w[i] + (i ? gap : 0);
                z.h = max(z.h, k.h);
                z.least = max(z.least, k.least);
            }
            free(w);
        } else {
            for (int i = 0; i < v->count; i++) {
                View *kid = v->kids[i];
                int w = kid_width(v, kid, inner);
                Size k = measure(kid, w);
                z.w = max(z.w, fills(kid) ? inner : k.w);
                z.h += k.h + (i ? gap : 0);
                z.least += k.least + (i ? gap : 0);
            }
        }
        z.w = min(avail, z.w + 2 * pad);
        z.h += 2 * pad;
        z.least += 2 * pad;
        if (v->type == SCROLL) z.least = min(z.h, S(96));
        if (fixed >= 0) z.w = avail;
        if (is_set(v, "height")) z.h = z.least = len_of(v, "height");
        return z;
    }
    }
    if (fixed >= 0) z.w = avail;
    if (is_set(v, "height")) z.h = len_of(v, "height");
    z.least = z.h;
    return z;
}

static Size measure(View *v, int avail) {
    for (int i = 0; i < 2; i++)
        if (v->size[i].pass == pass && v->size[i].avail == avail) return v->size[i];
    Size z = measure_new(v, avail);
    return v->size[v->size_at ^= 1] = z;
}

static void arrange(View *v, int x, int y, int w, int h);

static void arrange_col(View *v, int x, int y, int w, int h) {
    int gap = gap_of(v), align = align_of(v), used = gap * max(0, v->count - 1), growers = 0, soft = 0;
    int *hs = malloc(((size_t)v->count + 1) * sizeof *hs);
    for (int i = 0; i < v->count; i++) {
        Size z = measure(v->kids[i], kid_width(v, v->kids[i], w));
        hs[i] = z.h;
        used += z.h;
        soft += z.h - z.least;
        if (grows(v->kids[i])) growers++;
    }
    int spare = h - used;
    for (int i = 0; i < v->count; i++) {
        View *k = v->kids[i];
        Size z = measure(k, kid_width(v, k, w));
        if (spare > 0 && grows(k)) {
            int part = spare / growers--;
            hs[i] += part;
            spare -= part;
        } else if (spare < 0 && z.h > z.least) {
            int room = z.h - z.least, part = (int)((long long)min(-spare, soft) * room / soft);
            soft -= room;
            hs[i] -= part;
            spare += part;
        }
        int kw = kid_width(v, k, w), slack = w - kw;
        arrange(k, x + (align == 1 ? slack / 2 : align == 2 ? slack : 0), y, kw, hs[i]);
        y += hs[i] + gap;
    }
    free(hs);
}

static void arrange_row(View *v, int x, int y, int w, int h) {
    int gap = gap_of(v), align = align_of(v);
    if (align < 0) align = 1;
    int *ws = malloc(((size_t)v->count + 1) * sizeof *ws);
    bool wrap = json_bool(v->n, "wrap");
    if (!wrap) row_widths(v, w, ws);
    else for (int i = 0; i < v->count; i++) ws[i] = measure(v->kids[i], w).w;
    for (int i = 0; i < v->count;) {
        // One line: all kids, or as many as fit when wrapping.
        int end = i, line = 0, used = 0, growers = 0;
        for (; end < v->count; end++) {
            int next = used + ws[end] + (end > i ? gap : 0);
            if (wrap && end > i && next > w) break;
            used = next;
            line = max(line, measure(v->kids[end], ws[end]).h);
            growers += grows(v->kids[end]);
        }
        int spare = wrap ? max(0, w - used) : 0, at = x;
        if (!wrap) line = h;
        for (; i < end; i++) {
            View *k = v->kids[i];
            if (spare && grows(k)) {
                int part = spare / growers--;
                ws[i] += part;
                spare -= part;
            }
            Size z = measure(k, ws[i]);
            bool tall = k->type == DIVIDER || k->type == SCROLL || z.least != z.h || (boxed(k->type) && grows(k));
            int kh = tall ? line : min(z.h, line);
            arrange(k, at, y + (align == 1 ? (line - kh) / 2 : align == 2 ? line - kh : 0), ws[i], kh);
            at += ws[i] + gap;
        }
        y += line + gap;
    }
    free(ws);
}

static void arrange_pane(View *v, int w, int h) {
    int pad = v->type == ROOT ? 0 : len_of(v, "pad"), bar = GetSystemMetricsForDpi(SM_CXVSCROLL, (UINT)dpi);
    v->bar = false;
    v->view_h = h;
    for (int round = 0; round < 2; round++) {
        int inner = max(1, w - 2 * pad - (v->bar ? bar : 0)), need = 2 * pad + gap_of(v) * max(0, v->count - 1);
        for (int i = 0; i < v->count; i++) {
            Size z = measure(v->kids[i], kid_width(v, v->kids[i], inner));
            // The window itself scrolls only once the scroll nodes inside have given way.
            need += v->type == ROOT ? z.least : z.h;
        }
        v->content = max(need, h);
        if (need <= h || v->bar || round) {
            if (v->type == ROOT && v->count) arrange(v->kids[0], 0, 0, inner, v->content);
            else arrange_col(v, pad, pad, inner, v->content - 2 * pad);
            break;
        }
        v->bar = true;
    }
    v->scroll = max(0, min(v->scroll, v->content - h));
}

static void arrange(View *v, int x, int y, int w, int h) {
    v->r = (RECT){x, y, x + w, y + h};
    COLORREF c;
    v->bg = v->up->bg;
    v->on_bg = v->up->on_bg;
    if (boxed(v->type) && parse_color(json_str(v->n, "bg"), &c)) v->bg = c, v->on_bg = true;
    int pad = len_of(v, "pad");
    switch (v->type) {
    case SCROLL: arrange_pane(v, w, h); break;
    case ROW: arrange_row(v, x + pad, y + pad, max(1, w - 2 * pad), h - 2 * pad); break;
    case COL:
    case TAB: arrange_col(v, x + pad, y + pad, max(1, w - 2 * pad), h - 2 * pad); break;
    case TABS: {
        int head = tabs_height(v);
        v->r.bottom = y + head;
        if (v->count) arrange(v->kids[0], x, y + head + S(12), w, h - head - S(12));
        break;
    }
    default:
        if (v->label) {
            int lw, lh = label_height(v, w, &lw);
            v->label_r = (RECT){x, y, x + w, y + lh - S(4)};
            v->r.top += lh;
        }
    }
}

// ---- Putting windows in place

static void put(HWND w, RECT r, int scroll, HWND *above, int extra) {
    OffsetRect(&r, 0, -scroll);
    UINT flags = SWP_NOACTIVATE | (IsWindowVisible(w) ? 0 : SWP_SHOWWINDOW);
    // Tab order follows the tree: each control sits just below the one before it.
    HWND before = GetWindow(w, GW_HWNDPREV);
    if (before == *above) flags |= SWP_NOZORDER;
    RECT now;
    GetWindowRect(w, &now);
    MapWindowPoints(NULL, GetParent(w), (POINT *)&now, 2);
    if (flags != (SWP_NOACTIVATE | SWP_NOZORDER) || extra || !EqualRect(&now, &r))
        SetWindowPos(w, *above ? *above : HWND_TOP, r.left, r.top, r.right - r.left, r.bottom - r.top + extra, flags);
    // Windows keeps the old pixels when a control changes size, and a label then shows two layouts.
    if (now.right - now.left != r.right - r.left || now.bottom - now.top != r.bottom - r.top) InvalidateRect(w, NULL, TRUE);
    *above = w;
}

static void place(View *v, HWND *above) {
    int scroll = v->pane ? v->pane->scroll : 0;
    if (v->label) put(v->label, v->label_r, scroll, above, 0);
    if (v->type == IMAGE) {
        Image *im = json_str(v->n, "src") ? image_get(main_w, json_str(v->n, "src")) : NULL;
        int w = v->r.right - v->r.left, h = v->r.bottom - v->r.top;
        void *from = im ? im->source : NULL;
        if (w != v->bmp_w || h != v->bmp_h || v->bg != v->bmp_bg || from != v->bmp_from) {
            HBITMAP b = im ? image_render(im, w, h, v->bg) : NULL;
            SendMessageW(v->w, STM_SETIMAGE, IMAGE_BITMAP, (LPARAM)b);
            if (v->bmp) DeleteObject(v->bmp);
            v->bmp = b;
            v->bmp_w = w, v->bmp_h = h, v->bmp_bg = v->bg, v->bmp_from = from;
        }
    }
    // A closed drop-down list is part of the combo box's height.
    if (v->w) {
        if (v->type == PICKER) {
            int body = v->r.bottom - v->r.top, item = body - 2 * GetSystemMetricsForDpi(SM_CYFIXEDFRAME, (UINT)dpi);
            if (SendMessageW(v->w, CB_GETITEMHEIGHT, (WPARAM)-1, 0) != item) SendMessageW(v->w, CB_SETITEMHEIGHT, (WPARAM)-1, item);
        }
        put(v->w, v->r, scroll, above, v->type == PICKER ? S(240) : 0);
    }
    HWND inside = NULL;
    for (int i = 0; i < v->count; i++) place(v->kids[i], v->type == SCROLL ? &inside : above);
    if (v->type == SCROLL) {
        SCROLLINFO si = {sizeof si, SIF_RANGE | SIF_PAGE | SIF_POS, 0, v->content - 1, (UINT)v->view_h, v->scroll, 0};
        SetScrollInfo(v->w, SB_VERT, &si, TRUE);
        ShowScrollBar(v->w, SB_VERT, v->bar);
        InvalidateRect(v->w, NULL, FALSE);
    }
}

void view_layout(void) {
    if (busy || !root || !root->count) return;
    busy = true;
    pass++;
    RECT r;
    GetClientRect(main_w, &r);
    if (GetWindowLongW(main_w, GWL_STYLE) & WS_VSCROLL) r.right += GetSystemMetricsForDpi(SM_CXVSCROLL, (UINT)dpi);
    if (r.right > 0 && r.bottom > 0) {
        root->bg = window_bg();
        arrange_pane(root, r.right, r.bottom);
        SCROLLINFO si = {sizeof si, SIF_RANGE | SIF_PAGE | SIF_POS, 0, root->content - 1, (UINT)root->view_h, root->scroll, 0};
        ShowScrollBar(main_w, SB_VERT, root->bar);
        if (root->bar) SetScrollInfo(main_w, SB_VERT, &si, TRUE);
        HWND above = NULL;
        place(root->kids[0], &above);
        InvalidateRect(main_w, NULL, FALSE);
    }
    busy = false;
}

// ---- Painting

static uint32_t rgb(COLORREF c) { return (uint32_t)GetRValue(c) << 16 | (uint32_t)GetGValue(c) << 8 | GetBValue(c); }

static void fill(uint32_t *px, int pw, int ph, RECT r, COLORREF color, int radius) {
    uint32_t c = rgb(color);
    int w = r.right - r.left, h = r.bottom - r.top;
    radius = max(0, min(radius, min(w, h) / 2));
    for (int y = max(0, r.top); y < min(ph, r.bottom); y++)
        for (int x = max(0, r.left); x < min(pw, r.right); x++) {
            double a = 1;
            if (radius) {
                double dx = max(radius - (x - r.left + .5), (x - r.left + .5) - (w - radius));
                double dy = max(radius - (y - r.top + .5), (y - r.top + .5) - (h - radius));
                if (dx > 0 && dy > 0) a = radius - sqrt(dx * dx + dy * dy) + .5;
            }
            uint32_t *d = &px[y * pw + x];
            if (a >= 1) *d = c;
            else if (a > 0) {
                uint32_t out = 0;
                for (int s = 0; s < 24; s += 8) out |= (uint32_t)((c >> s & 255) * a + (*d >> s & 255) * (1 - a) + .5) << s;
                *d = out;
            }
        }
}

static void paint_boxes(View *v, View *pane, uint32_t *px, int w, int h) {
    COLORREF c;
    RECT r = v->r;
    OffsetRect(&r, 0, -pane->scroll);
    if (v != pane && v->type == DIVIDER) {
        COLORREF line = v->on_bg ? (is_light(v->bg) ? RGB(200, 200, 200) : RGB(110, 110, 110)) : dark ? RGB(70, 70, 70) : GetSysColor(COLOR_3DLIGHT);
        fill(px, w, h, r, line, 0);
    }
    if (v != pane && v->type != SCROLL && boxed(v->type) && parse_color(json_str(v->n, "bg"), &c)) fill(px, w, h, r, c, len_of(v, "radius"));
    if (v == pane || v->type != SCROLL)
        for (int i = 0; i < v->count; i++) paint_boxes(v->kids[i], pane, px, w, h);
}

static void paint(View *v, HDC dc) {
    RECT r;
    GetClientRect(v->w, &r);
    if (r.right <= 0 || r.bottom <= 0) return;
    BITMAPINFO bi = {.bmiHeader = {sizeof(BITMAPINFOHEADER), r.right, -r.bottom, 1, 32, BI_RGB}};
    uint32_t *px;
    HDC mem = CreateCompatibleDC(dc);
    HBITMAP bmp = CreateDIBSection(dc, &bi, DIB_RGB_COLORS, (void **)&px, NULL, 0);
    if (bmp) {
        HGDIOBJ old = SelectObject(mem, bmp);
        bool round = v->type == SCROLL && json_get(v->n, "bg") && len_of(v, "radius");
        fill(px, r.right, r.bottom, r, round ? v->up->bg : v->type == ROOT ? window_bg() : v->bg, 0);
        if (round) fill(px, r.right, r.bottom, r, v->bg, len_of(v, "radius"));
        paint_boxes(v, v, px, r.right, r.bottom);
        GdiFlush();
        BitBlt(dc, 0, 0, r.right, r.bottom, mem, 0, 0, SRCCOPY);
        SelectObject(mem, old);
        DeleteObject(bmp);
    }
    DeleteDC(mem);
}

static void draw_label(View *v, HDC dc, RECT r, UINT flags, COLORREF color) {
    const wchar_t *s = json_str(v->n, "label");
    HGDIOBJ old = SelectObject(dc, font(2, false, false));
    SetBkMode(dc, TRANSPARENT);
    SetTextColor(dc, color);
    DrawTextW(dc, s ? s : L"", -1, &r, DT_NOPREFIX | flags);
    SelectObject(dc, old);
}

// Themed buttons draw their text in the theme's colour, so danger and plain buttons,
// and check boxes on a dark or coloured background, draw their own text.
static LRESULT draw_button(View *v, NMCUSTOMDRAW *cd) {
    const wchar_t *role = json_str(v->n, "role");
    bool danger = v->type == BUTTON && role && !wcscmp(role, L"danger"), plain = v->type == BUTTON && role && !wcscmp(role, L"plain");
    bool box = v->type == TOGGLE && (dark || v->on_bg);
    if (!danger && !plain && !box) return CDRF_DODEFAULT;
    if (cd->dwDrawStage != CDDS_PREPAINT && !(plain && cd->dwDrawStage == CDDS_PREERASE)) return CDRF_DODEFAULT;
    HTHEME th = OpenThemeData(v->w, L"BUTTON");
    if (!th && !plain) return CDRF_DODEFAULT;
    UINT st = cd->uItemState;
    bool off = st & CDIS_DISABLED;
    RECT r = cd->rc;
    COLORREF color = off ? (dark ? RGB(110, 110, 110) : GetSysColor(COLOR_GRAYTEXT)) : danger ? danger_color() : text_color(v);
    if (box) {
        bool on = SendMessageW(v->w, BM_GETCHECK, 0, 0) == BST_CHECKED;
        int state = (on ? CBS_CHECKEDNORMAL : CBS_UNCHECKEDNORMAL) + (off ? 3 : st & CDIS_SELECTED ? 2 : st & CDIS_HOT ? 1 : 0);
        SIZE z = {S(13), S(13)};
        GetThemePartSize(th, cd->hdc, BP_CHECKBOX, state, NULL, TS_DRAW, &z);
        DrawThemeParentBackground(v->w, cd->hdc, &r);
        RECT b = {0, (r.bottom - z.cy) / 2, z.cx, (r.bottom - z.cy) / 2 + z.cy};
        DrawThemeBackground(th, cd->hdc, BP_CHECKBOX, state, &b, NULL);
        r.left = z.cx + S(4);
        int w, h;
        text_size(font(2, false, false), json_str(v->n, "label") ? json_str(v->n, "label") : L"", r.right - r.left, DT_WORDBREAK, &w, &h);
        r.top = (r.bottom - h) / 2;
        draw_label(v, cd->hdc, r, DT_WORDBREAK, color);
        r.right = r.left + w + 1;
        r.bottom = r.top + h;
    } else {
        DrawThemeParentBackground(v->w, cd->hdc, &r);
        if (danger) {
            DrawThemeBackground(th, cd->hdc, BP_PUSHBUTTON, off ? PBS_DISABLED : st & CDIS_SELECTED ? PBS_PRESSED : st & CDIS_HOT ? PBS_HOT : PBS_NORMAL, &r, NULL);
        } else if (!off && st & (CDIS_HOT | CDIS_SELECTED)) {
            int k = is_light(v->bg) ? (st & CDIS_SELECTED ? -28 : -16) : (st & CDIS_SELECTED ? 32 : 18);
            SetDCBrushColor(cd->hdc, RGB(max(0, min(255, GetRValue(v->bg) + k)), max(0, min(255, GetGValue(v->bg) + k)), max(0, min(255, GetBValue(v->bg) + k))));
            FillRect(cd->hdc, &r, GetStockObject(DC_BRUSH));
        }
        draw_label(v, cd->hdc, r, DT_SINGLELINE | DT_CENTER | DT_VCENTER, color);
        InflateRect(&r, -S(3), -S(3));
    }
    if (st & CDIS_FOCUS && !(SendMessageW(v->w, WM_QUERYUISTATE, 0, 0) & UISF_HIDEFOCUS)) {
        SetTextColor(cd->hdc, color);
        SetBkColor(cd->hdc, v->bg);
        DrawFocusRect(cd->hdc, &r);
    }
    if (th) CloseThemeData(th);
    return CDRF_SKIPDEFAULT;
}

// The tab control has no dark theme.
static void paint_tabs(View *v, HDC dc) {
    RECT all;
    GetClientRect(v->w, &all);
    SetDCBrushColor(dc, v->bg);
    FillRect(dc, &all, GetStockObject(DC_BRUSH));
    int count = TabCtrl_GetItemCount(v->w), at = TabCtrl_GetCurSel(v->w);
    HGDIOBJ old = SelectObject(dc, font(2, false, false));
    SetBkMode(dc, TRANSPARENT);
    for (int i = 0; i < count; i++) {
        RECT r;
        wchar_t s[256] = L"";
        TCITEMW it = {.mask = TCIF_TEXT, .pszText = s, .cchTextMax = 256};
        TabCtrl_GetItemRect(v->w, i, &r);
        SendMessageW(v->w, TCM_GETITEMW, (WPARAM)i, (LPARAM)&it);
        SetTextColor(dc, i == at ? RGB(255, 255, 255) : RGB(170, 170, 170));
        DrawTextW(dc, it.pszText, -1, &r, DT_SINGLELINE | DT_CENTER | DT_VCENTER);
        if (i == at) {
            RECT line = {r.left, r.bottom - S(2), r.right, r.bottom};
            SetDCBrushColor(dc, RGB(255, 255, 255));
            FillRect(dc, &line, GetStockObject(DC_BRUSH));
            if (GetFocus() == v->w && !(SendMessageW(v->w, WM_QUERYUISTATE, 0, 0) & UISF_HIDEFOCUS)) {
                InflateRect(&r, -S(2), -S(2));
                DrawFocusRect(dc, &r);
            }
        }
    }
    SelectObject(dc, old);
}

// ---- Events

static View *find(View *v, unsigned id) {
    if (v->id == id) return v;
    for (int i = 0; i < v->count; i++) {
        View *f = find(v->kids[i], id);
        if (f) return f;
    }
    return NULL;
}

static void post(View *v, bool submit) {
    if (busy) return;
    Event *e = calloc(1, sizeof *e);
    e->id = v->id;
    e->submit = submit;
    if (v->type == FIELD) {
        int n = GetWindowTextLengthW(v->w);
        wchar_t *s = malloc(((size_t)n + 1) * 2);
        s[0] = 0;
        n = GetWindowTextW(v->w, s, n + 1);
        e->value = to_utf8(s, n, &e->len);
        free(s);
    }
    v->pending++;
    // Not handled here: a frame may destroy the very control that is calling us.
    PostMessageW(main_w, WM_BOR_EVENT, 0, (LPARAM)e);
}

static char *number(double x) {
    char *s = malloc(64);
    snprintf(s, 64, "%.10f", x);
    char *end = s + strlen(s);
    while (end[-1] == '0') *--end = 0;
    if (end[-1] == '.') *--end = 0;
    if (!strcmp(s, "-0")) strcpy(s, "0");
    return s;
}

// Turns a posted event into a call for the core. False when there is nothing to send.
bool view_event(void *p, uint32_t *target, char **value, size_t *len) {
    Event e = *(Event *)p;
    free(p);
    View *v = root ? find(root, e.id) : NULL;
    *value = e.value;
    *len = e.len;
    if (!v) return false;
    v->pending--;
    if (!json_target(v->n, e.submit ? "submit" : "on", target)) return false;
    if (e.submit) v->force = true;
    if (v->type == PICKER && v->cancel) {
        apply_picker(v);
        return false;
    }
    switch (v->type) {
    case BUTTON:
        if (json_bool(v->n, "disabled")) return false;
        break;
    case TOGGLE: *value = _strdup(json_bool(v->n, "value") ? "false" : "true"); break;
    case SLIDER: {
        Range r = range_of(v->n);
        LRESULT pos = SendMessageW(v->w, TBM_GETPOS, 0, 0);
        if (pos == slider_pos(v->n)) return false;
        *value = number(min(r.hi, r.lo + (double)pos * r.step));
        break;
    }
    case PICKER:
    case TABS: {
        J *o = json_get(v->n, v->type == PICKER ? "options" : "kids"), *k = o ? o->kids : NULL;
        LRESULT at = SendMessageW(v->w, v->type == PICKER ? CB_GETCURSEL : TCM_GETCURSEL, 0, 0);
        for (LRESULT i = 0; k && i < at; i++) k = k->next;
        const wchar_t *s = at < 0 || !k ? NULL : v->type == PICKER ? k->s : json_str(k, "label"), *now = json_str(v->n, "value");
        if (!s || (now && !wcscmp(s, now))) return false;
        *value = to_utf8(s, -1, len);
        return true;
    }
    default: break;
    }
    if (*value) *len = strlen(*value);
    return true;
}

// ---- Scrolling and focus

static void scroll_to(View *p, int y) {
    y = max(0, min(y, p->content - p->view_h));
    if (y == p->scroll) return;
    p->scroll = y;
    busy = true;
    HWND above = NULL;
    for (int i = 0; i < p->count; i++) place(p->kids[i], &above);
    busy = false;
    SetScrollPos(p->w, SB_VERT, y, TRUE);
    RedrawWindow(p->w, NULL, NULL, RDW_INVALIDATE | RDW_UPDATENOW | RDW_ALLCHILDREN);
}

static void reveal(View *v) {
    for (View *p = v->pane; p; v = p, p = p->pane) {
        int top = (v->label ? v->label_r.top : v->r.top) - S(8), bottom = v->r.bottom + S(8);
        if (bottom - p->scroll > p->view_h) scroll_to(p, min(top, bottom - p->view_h));
        else if (top < p->scroll) scroll_to(p, top);
    }
}

static View *view_at(HWND w) {
    if (!w || (w != main_w && !IsChild(main_w, w))) return NULL;
    return (View *)GetWindowLongPtrW(w, GWLP_USERDATA);
}

void view_restore_focus(void) {
    if (last_focus && IsChild(main_w, last_focus) && IsWindowEnabled(last_focus)) SetFocus(last_focus);
}

static LRESULT CALLBACK control_proc(HWND w, UINT m, WPARAM wp, LPARAM lp, UINT_PTR id, DWORD_PTR ref) {
    (void)id;
    (void)ref;
    View *v = (View *)GetWindowLongPtrW(w, GWLP_USERDATA);
    switch (m) {
    case WM_MOUSEWHEEL: // the page scrolls, not the value under the pointer
        if (v->type == PICKER && SendMessageW(w, CB_GETDROPPEDSTATE, 0, 0)) break;
        return SendMessageW(v->pane->w, m, wp, lp);
    case WM_SETFOCUS:
        last_focus = w;
        if (!busy) reveal(v);
        break;
    case WM_ERASEBKGND:
        if (v->type == TABS) {
            RECT r;
            GetClientRect(w, &r);
            SetDCBrushColor((HDC)wp, v->bg);
            FillRect((HDC)wp, &r, GetStockObject(DC_BRUSH));
            return 1;
        }
        break;
    case WM_PAINT:
        if (v->type == TABS && dark) {
            PAINTSTRUCT ps;
            paint_tabs(v, BeginPaint(w, &ps));
            EndPaint(w, &ps);
            return 0;
        }
        break;
    case WM_CTLCOLORLISTBOX:
        if (dark) {
            SetTextColor((HDC)wp, RGB(255, 255, 255));
            SetBkColor((HDC)wp, field_bg());
            SetDCBrushColor((HDC)wp, field_bg());
            return (LRESULT)GetStockObject(DC_BRUSH);
        }
        break;
    case WM_NCDESTROY:
        if (last_focus == w) last_focus = NULL;
        RemoveWindowSubclass(w, control_proc, 1);
        break;
    }
    return DefSubclassProc(w, m, wp, lp);
}

bool view_key(MSG *m) {
    if (m->message != WM_KEYDOWN || GetKeyState(VK_CONTROL) < 0 || GetKeyState(VK_MENU) < 0) return false;
    HWND f = GetFocus();
    View *v = view_at(f);
    if (!v) return false;
    if (v->type == PICKER && SendMessageW(v->w, CB_GETDROPPEDSTATE, 0, 0)) return false;
    switch (m->wParam) {
    case VK_TAB: {
        SendMessageW(main_w, WM_CHANGEUISTATE, MAKEWPARAM(UIS_CLEAR, UISF_HIDEFOCUS), 0);
        HWND next = GetNextDlgTabItem(main_w, f == main_w ? NULL : f, GetKeyState(VK_SHIFT) < 0);
        if (next && next != f) {
            SetFocus(next);
            View *n = view_at(next);
            if (n && n->type == FIELD) SendMessageW(next, EM_SETSEL, 0, -1);
        }
        return true;
    }
    case VK_RETURN: {
        uint32_t t;
        if (v->type == FIELD && json_target(v->n, "submit", &t)) post(v, true);
        if (v->type == BUTTON) SendMessageW(v->w, BM_CLICK, 0, 0);
        return true;
    }
    case VK_PRIOR:
    case VK_NEXT:
        if (v->type == SLIDER || v->type == PICKER) return false;
        SendMessageW(v->type == ROOT || v->type == SCROLL ? v->w : v->pane->w, WM_VSCROLL, m->wParam == VK_PRIOR ? SB_PAGEUP : SB_PAGEDOWN, 0);
        return true;
    }
    return false;
}

LRESULT CALLBACK pane_proc(HWND w, UINT m, WPARAM wp, LPARAM lp) {
    View *v = (View *)GetWindowLongPtrW(w, GWLP_USERDATA);
    if (!v) return DefWindowProcW(w, m, wp, lp);
    switch (m) {
    case WM_ERASEBKGND: return 1;
    case WM_PRINTCLIENT: paint(v, (HDC)wp); return 0;
    case WM_PAINT: {
        PAINTSTRUCT ps;
        paint(v, BeginPaint(w, &ps));
        EndPaint(w, &ps);
        return 0;
    }
    case WM_CTLCOLORSTATIC:
    case WM_CTLCOLORBTN:
    case WM_CTLCOLOREDIT: {
        View *c = view_at((HWND)lp);
        if (!c) break;
        bool field = c->type == FIELD && (HWND)lp == c->w;
        if (field && !dark) break;
        COLORREF bg = field ? field_bg() : c->bg;
        SetTextColor((HDC)wp, field ? RGB(255, 255, 255) : text_color(c));
        SetBkColor((HDC)wp, bg);
        SetDCBrushColor((HDC)wp, bg);
        return (LRESULT)GetStockObject(DC_BRUSH);
    }
    case WM_COMMAND: {
        View *c = view_at((HWND)lp);
        if (!c || (HWND)lp != c->w) break;
        int code = HIWORD(wp);
        if ((c->type == BUTTON || c->type == TOGGLE) && code == BN_CLICKED) post(c, false);
        uint32_t t;
        if (c->type == FIELD && code == EN_CHANGE && json_target(c->n, "on", &t)) post(c, false);
        // An open list reports each row passed over; only a choice counts, and Escape undoes it.
        if (c->type == PICKER && (code == CBN_SELENDOK || code == CBN_SELENDCANCEL)) {
            c->cancel = code == CBN_SELENDCANCEL;
            post(c, false);
        }
        return 0;
    }
    case WM_HSCROLL: {
        View *c = view_at((HWND)lp);
        if (c && c->type == SLIDER) post(c, false);
        return 0;
    }
    case WM_NOTIFY: {
        NMHDR *n = (NMHDR *)lp;
        View *c = view_at(n->hwndFrom);
        if (!c || n->hwndFrom != c->w) break;
        if (n->code == TCN_SELCHANGE && c->type == TABS) post(c, false);
        if (n->code == NM_CUSTOMDRAW && (c->type == BUTTON || c->type == TOGGLE)) return draw_button(c, (NMCUSTOMDRAW *)lp);
        break;
    }
    case WM_MOUSEWHEEL: {
        if (v->content <= v->view_h && v->pane) return SendMessageW(v->pane->w, m, wp, lp);
        UINT lines = 3;
        SystemParametersInfoW(SPI_GETWHEELSCROLLLINES, 0, &lines, 0);
        v->wheel += GET_WHEEL_DELTA_WPARAM(wp) * (lines == WHEEL_PAGESCROLL ? v->view_h : (int)lines * S(20));
        int step = v->wheel / WHEEL_DELTA;
        v->wheel -= step * WHEEL_DELTA;
        scroll_to(v, v->scroll - step);
        return 0;
    }
    case WM_VSCROLL: {
        SCROLLINFO si = {sizeof si, SIF_TRACKPOS};
        int y = v->scroll;
        switch (LOWORD(wp)) {
        case SB_LINEUP: y -= S(40); break;
        case SB_LINEDOWN: y += S(40); break;
        case SB_PAGEUP: y -= v->view_h - S(40); break;
        case SB_PAGEDOWN: y += v->view_h - S(40); break;
        case SB_TOP: y = 0; break;
        case SB_BOTTOM: y = v->content; break;
        case SB_THUMBTRACK:
        case SB_THUMBPOSITION:
            GetScrollInfo(w, SB_VERT, &si);
            y = si.nTrackPos;
            break;
        }
        scroll_to(v, y);
        return 0;
    }
    case WM_LBUTTONDOWN: SetFocus(main_w); return 0;
    }
    return DefWindowProcW(w, m, wp, lp);
}

// ---- Entry points

void view_init(HWND w) {
    main_w = w;
    dpi = (int)GetDpiForWindow(w);
    read_style();
    root = calloc(1, sizeof *root);
    root->type = ROOT;
    root->w = w;
    root->id = next_id++;
    root->bg = window_bg();
    SetWindowTheme(w, dark ? L"DarkMode_Explorer" : NULL, NULL);
    SetWindowLongPtrW(w, GWLP_USERDATA, (LONG_PTR)root);
    SendMessageW(w, WM_CHANGEUISTATE, MAKEWPARAM(UIS_INITIALIZE, 0), 0);
}

void view_frame(J *tree) {
    HWND had = GetFocus();
    busy = true;
    J *next = tree ? tree->next : NULL;
    if (tree) tree->next = NULL;
    match_kids(root, tree);
    if (tree) tree->next = next;
    busy = false;
    view_layout();
    // The focused control went away or was switched off: keep the keyboard alive.
    if (had && had != main_w && (!IsWindow(had) || !IsWindowEnabled(had))) {
        HWND to = IsWindow(had) ? GetNextDlgTabItem(main_w, had, FALSE) : NULL;
        SetFocus(to && IsWindowEnabled(to) ? to : main_w);
    }
}

static void restyle(View *v) {
    if (v->type == SCROLL) SetWindowTheme(v->w, dark ? L"DarkMode_Explorer" : NULL, NULL);
    else if (v->w && v->type != ROOT) {
        theme_control(v->w, v->type);
        SendMessageW(v->w, WM_SETFONT, (WPARAM)view_font(v), TRUE);
    }
    if (v->label) SendMessageW(v->label, WM_SETFONT, (WPARAM)font(2, false, false), TRUE);
    for (int i = 0; i < v->count; i++) restyle(v->kids[i]);
}

void view_restyle(void) {
    HFONT old[16];
    memcpy(old, fonts, sizeof old);
    memset(fonts, 0, sizeof fonts);
    dpi = (int)GetDpiForWindow(main_w);
    read_style();
    SetWindowTheme(main_w, dark ? L"DarkMode_Explorer" : NULL, NULL);
    busy = true;
    restyle(root);
    busy = false;
    for (int i = 0; i < 16; i++)
        if (old[i]) DeleteObject(old[i]);
    view_layout();
    RedrawWindow(main_w, NULL, NULL, RDW_INVALIDATE | RDW_ERASE | RDW_FRAME | RDW_ALLCHILDREN);
}
