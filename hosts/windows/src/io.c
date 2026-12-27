// Everything that touches the system outside the window: saved state, log, HTTP, images.
#define COBJMACROS
#define INITGUID
#include "bor.h"
#include <objbase.h>
#include <shellapi.h>
#include <shlobj.h>
#include <shlwapi.h>
#include <wincodec.h>
#include <winhttp.h>

#define MAX_BODY (64u << 20)

static wchar_t state_path[MAX_PATH + 64], temp_path[MAX_PATH + 64], log_path[MAX_PATH + 64], assets_dir[MAX_PATH + 64];

char *to_utf8(const wchar_t *w, int len, size_t *out_len) {
    if (len < 0) len = lstrlenW(w);
    int n = len ? WideCharToMultiByte(CP_UTF8, 0, w, len, NULL, 0, NULL, NULL) : 0;
    char *s = malloc((size_t)n + 1);
    if (n) WideCharToMultiByte(CP_UTF8, 0, w, len, s, n, NULL, NULL);
    s[n] = 0;
    if (out_len) *out_len = (size_t)n;
    return s;
}

wchar_t *to_wide(const char *s, size_t len) {
    int n = len ? MultiByteToWideChar(CP_UTF8, 0, s, (int)len, NULL, 0) : 0;
    wchar_t *w = malloc(((size_t)n + 1) * 2);
    if (n) MultiByteToWideChar(CP_UTF8, 0, s, (int)len, w, n);
    w[n] = 0;
    return w;
}

wchar_t *copy_wide(const wchar_t *s) {
    size_t n = ((size_t)lstrlenW(s) + 1) * 2;
    return memcpy(malloc(n), s, n);
}

void paths_init(void) {
    wchar_t base[MAX_PATH];
    if (!GetEnvironmentVariableW(L"LOCALAPPDATA", base, MAX_PATH) &&
        FAILED(SHGetFolderPathW(NULL, CSIDL_LOCAL_APPDATA, NULL, 0, base)))
        lstrcpyW(base, L".");
    wchar_t dir[MAX_PATH + 32];
    wsprintfW(dir, L"%s\\%s", base, APP_ID);
    CreateDirectoryW(dir, NULL);
    wsprintfW(state_path, L"%s\\state.bin", dir);
    wsprintfW(temp_path, L"%s\\state.tmp", dir);
    wsprintfW(log_path, L"%s\\host.log", dir);
    DWORD n = GetModuleFileNameW(NULL, assets_dir, MAX_PATH);
    while (n && assets_dir[n - 1] != '\\') n--;
    lstrcpyW(assets_dir + n, L"assets\\");
}

void log_line(const char *what, const char *detail) {
    SYSTEMTIME t;
    GetSystemTime(&t);
    char head[128];
    int n = wsprintfA(head, "%04d-%02d-%02dT%02d:%02d:%02dZ %s: ", t.wYear, t.wMonth, t.wDay, t.wHour, t.wMinute, t.wSecond, what);
    HANDLE f = CreateFileW(log_path, FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_ALWAYS, 0, NULL);
    if (f == INVALID_HANDLE_VALUE) return;
    LARGE_INTEGER size;
    if (GetFileSizeEx(f, &size) && size.QuadPart < (1 << 20)) {
        DWORD done;
        WriteFile(f, head, (DWORD)n, &done, NULL);
        WriteFile(f, detail, (DWORD)strlen(detail), &done, NULL);
        WriteFile(f, "\r\n", 2, &done, NULL);
    }
    CloseHandle(f);
}

static Bytes read_file(const wchar_t *path) {
    Bytes b = {0};
    HANDLE f = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
    if (f == INVALID_HANDLE_VALUE) return b;
    LARGE_INTEGER size;
    if (GetFileSizeEx(f, &size) && size.QuadPart > 0 && size.QuadPart <= MAX_BODY) {
        DWORD got = 0;
        b.p = malloc((size_t)size.QuadPart);
        if (ReadFile(f, b.p, (DWORD)size.QuadPart, &got, NULL) && got == size.QuadPart) {
            b.len = got;
        } else {
            free(b.p);
            b.p = NULL;
        }
    }
    CloseHandle(f);
    return b;
}

Bytes state_load(void) { return read_file(state_path); }

void state_save(const uint8_t *p, size_t len) {
    // Write a new file, then swap it in, so a crash cannot leave half a state.
    HANDLE f = CreateFileW(temp_path, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, 0, NULL);
    DWORD done = 0;
    bool ok = f != INVALID_HANDLE_VALUE && WriteFile(f, p, (DWORD)len, &done, NULL) && done == len;
    if (f != INVALID_HANDLE_VALUE) CloseHandle(f);
    if (!ok || !MoveFileExW(temp_path, state_path, MOVEFILE_REPLACE_EXISTING)) log_line("state", "could not be saved");
}

void state_clear(void) { DeleteFileW(state_path); }

// ---- HTTP

static void fetch_error(Fetch *f, DWORD code) {
    wchar_t msg[512];
    DWORD n = FormatMessageW(FORMAT_MESSAGE_FROM_HMODULE | FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS,
                             GetModuleHandleW(L"winhttp.dll"), code, 0, msg, 511, NULL);
    while (n && (msg[n - 1] == '\r' || msg[n - 1] == '\n' || msg[n - 1] == ' ')) n--;
    if (!n) n = (DWORD)wsprintfW(msg, L"Network error %u", code);
    free(f->data.p);
    f->good = false;
    f->data.p = (uint8_t *)to_utf8(msg, (int)n, &f->data.len);
}

static void fetch_run(Fetch *f) {
    URL_COMPONENTS u = {.dwStructSize = sizeof u, .dwHostNameLength = (DWORD)-1, .dwUrlPathLength = (DWORD)-1, .dwExtraInfoLength = (DWORD)-1};
    if (!WinHttpCrackUrl(f->url, 0, 0, &u)) return fetch_error(f, GetLastError());
    wchar_t host[256];
    if (!u.dwHostNameLength || u.dwHostNameLength > 255) return fetch_error(f, ERROR_WINHTTP_INVALID_URL);
    lstrcpynW(host, u.lpszHostName, (int)u.dwHostNameLength + 1);

    HINTERNET s = NULL, c = NULL, r = NULL;
    DWORD status = 0, size = sizeof status;
    size_t cap = 0;
    bool ok = false;
    s = WinHttpOpen(APP_NAME L"/" APP_VERSION, WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, NULL, NULL, 0);
    if (!s) goto done;
    WinHttpSetTimeouts(s, 15000, 15000, 30000, 30000);
    DWORD unpack = WINHTTP_DECOMPRESSION_FLAG_ALL;
    WinHttpSetOption(s, WINHTTP_OPTION_DECOMPRESSION, &unpack, sizeof unpack);
    c = WinHttpConnect(s, host, u.nPort, 0);
    if (!c) goto done;
    // lpszUrlPath runs on through the query. A fragment never goes to the server.
    wchar_t *path = copy_wide(u.dwUrlPathLength || u.dwExtraInfoLength ? u.lpszUrlPath : L"/");
    wchar_t *hash = wcschr(path, '#');
    if (hash) *hash = 0;
    r = WinHttpOpenRequest(c, f->method, *path == '/' ? path : L"/", NULL, WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES,
                           u.nScheme == INTERNET_SCHEME_HTTPS ? WINHTTP_FLAG_SECURE : 0);
    free(path);
    if (!r) goto done;
    const wchar_t *type = NULL;
    if (f->body_len) type = strchr("{[", f->body[0]) ? L"Content-Type: application/json" : L"Content-Type: text/plain; charset=utf-8";
    if (!WinHttpSendRequest(r, type, type ? (DWORD)-1 : 0, f->body_len ? f->body : NULL, (DWORD)f->body_len, (DWORD)f->body_len, 0)) goto done;
    if (!WinHttpReceiveResponse(r, NULL)) goto done;
    if (!WinHttpQueryHeaders(r, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, NULL, &status, &size, NULL)) goto done;
    for (;;) {
        if (cap - f->data.len < 65536) f->data.p = realloc(f->data.p, cap = cap * 2 + 131072);
        DWORD got = 0;
        if (!WinHttpReadData(r, f->data.p + f->data.len, 65536, &got)) goto done;
        if (!got) break;
        f->data.len += got;
        if (f->data.len > MAX_BODY) {
            SetLastError(ERROR_FILE_TOO_LARGE);
            goto done;
        }
    }
    ok = true;
done:;
    DWORD code = GetLastError();
    if (r) WinHttpCloseHandle(r);
    if (c) WinHttpCloseHandle(c);
    if (s) WinHttpCloseHandle(s);
    if (!ok) return fetch_error(f, code);
    f->good = status >= 200 && status < 300;
    if (!f->good) f->data.len = (size_t)wsprintfA((char *)f->data.p, "HTTP %u", status);
}

typedef struct {
    Fetch *f;
    UINT message;
} Job;

static DWORD WINAPI fetch_thread(void *p) {
    Job job = *(Job *)p;
    free(p);
    fetch_run(job.f);
    if (!PostMessageW(job.f->to, job.message, 0, (LPARAM)job.f)) fetch_free(job.f);
    return 0;
}

void fetch_start(Fetch *f, UINT message) {
    Job *job = malloc(sizeof *job);
    *job = (Job){f, message};
    HANDLE t = CreateThread(NULL, 0, fetch_thread, job, 0, NULL);
    if (t) {
        CloseHandle(t);
    } else {
        free(job);
        fetch_error(f, GetLastError());
        PostMessageW(f->to, message, 0, (LPARAM)f);
    }
}

void fetch_free(Fetch *f) {
    free(f->url);
    free(f->method);
    free(f->body);
    free(f->data.p);
    free(f);
}

static bool starts(const wchar_t *s, const wchar_t *head) { return !_wcsnicmp(s, head, wcslen(head)); }

void open_url(HWND w, const wchar_t *url) {
    if (starts(url, L"http://") || starts(url, L"https://") || starts(url, L"mailto:") || starts(url, L"tel:"))
        ShellExecuteW(w, L"open", url, NULL, NULL, SW_SHOWNORMAL);
    else
        log_line("open", "refused a URL that is not http, https, mailto or tel");
}

void copy_text(HWND w, const wchar_t *text) {
    size_t n = ((size_t)lstrlenW(text) + 1) * 2;
    HGLOBAL g = GlobalAlloc(GMEM_MOVEABLE, n);
    if (!g) return;
    memcpy(GlobalLock(g), text, n);
    GlobalUnlock(g);
    // Another program can hold the clipboard for a moment.
    for (int i = 0; i < 10; i++, Sleep(10)) {
        if (!OpenClipboard(w)) continue;
        EmptyClipboard();
        bool set = SetClipboardData(CF_UNICODETEXT, g) != NULL;
        CloseClipboard();
        if (set) return;
        break;
    }
    GlobalFree(g);
}

// ---- Images

static IWICImagingFactory *wic;
static Image *images;

static void decode(Image *im, const uint8_t *p, size_t len) {
    if (!wic && FAILED(CoCreateInstance(&CLSID_WICImagingFactory, NULL, CLSCTX_INPROC_SERVER, &IID_IWICImagingFactory, (void **)&wic))) return;
    IWICBitmapDecoder *dec = NULL;
    IWICBitmapFrameDecode *frame = NULL;
    IWICFormatConverter *conv = NULL;
    IWICBitmap *keep = NULL;
    IStream *st = SHCreateMemStream(p, (UINT)len);
    UINT w = 0, h = 0;
    if (st && SUCCEEDED(IWICImagingFactory_CreateDecoderFromStream(wic, st, NULL, WICDecodeMetadataCacheOnDemand, &dec)) &&
        SUCCEEDED(IWICBitmapDecoder_GetFrame(dec, 0, &frame)) && SUCCEEDED(IWICImagingFactory_CreateFormatConverter(wic, &conv)) &&
        SUCCEEDED(IWICFormatConverter_Initialize(conv, (IWICBitmapSource *)frame, &GUID_WICPixelFormat32bppPBGRA, WICBitmapDitherTypeNone, NULL, 0, WICBitmapPaletteTypeCustom)) &&
        SUCCEEDED(IWICImagingFactory_CreateBitmapFromSource(wic, (IWICBitmapSource *)conv, WICBitmapCacheOnLoad, &keep)) &&
        SUCCEEDED(IWICBitmap_GetSize(keep, &w, &h)) && w && h && w < 32768 && h < 32768) {
        im->w = (int)w;
        im->h = (int)h;
        im->source = keep;
        keep = NULL;
    } else {
        log_line("image", "could not be decoded");
    }
    if (keep) IWICBitmap_Release(keep);
    if (conv) IWICFormatConverter_Release(conv);
    if (frame) IWICBitmapFrameDecode_Release(frame);
    if (dec) IWICBitmapDecoder_Release(dec);
    if (st) IStream_Release(st);
}

Image *image_get(HWND w, const wchar_t *src) {
    for (Image *i = images; i; i = i->next)
        if (!wcscmp(i->src, src)) return i;
    Image *im = calloc(1, sizeof *im);
    im->src = copy_wide(src);
    im->next = images;
    images = im;
    if (starts(src, L"http://") || starts(src, L"https://")) {
        Fetch *f = calloc(1, sizeof *f);
        f->to = w;
        f->url = copy_wide(src);
        f->method = copy_wide(L"GET");
        fetch_start(f, WM_BOR_IMAGE);
        return im;
    }
    // Only files under assets\, named with or without the "assets/" prefix.
    if (starts(src, L"assets/")) src += 7;
    if (!*src || *src == '/' || wcschr(src, ':') || wcschr(src, '\\') || wcsstr(src, L"..") || lstrlenW(src) > 200) {
        log_line("image", "refused a name outside assets");
        return im;
    }
    wchar_t path[MAX_PATH + 300];
    lstrcpyW(path, assets_dir);
    lstrcatW(path, src);
    for (wchar_t *c = path; *c; c++)
        if (*c == '/') *c = '\\';
    Bytes b = read_file(path);
    if (b.p) decode(im, b.p, b.len);
    else log_line("image", "asset not found");
    free(b.p);
    return im;
}

void image_fetched(Fetch *f) {
    for (Image *i = images; i; i = i->next)
        if (!wcscmp(i->src, f->url)) {
            if (f->good && !i->source) decode(i, f->data.p, f->data.len);
            if (!f->good) log_line("image", "download failed");
        }
}

// The image scaled to fit w by h, centred over bg.
HBITMAP image_render(Image *im, int w, int h, COLORREF bg) {
    if (w <= 0 || h <= 0 || !im->source) return NULL;
    BITMAPINFO bi = {.bmiHeader = {sizeof(BITMAPINFOHEADER), w, -h, 1, 32, BI_RGB}};
    uint32_t *px;
    HBITMAP bmp = CreateDIBSection(NULL, &bi, DIB_RGB_COLORS, (void **)&px, NULL, 0);
    if (!bmp) return NULL;
    uint32_t back = (uint32_t)GetRValue(bg) << 16 | (uint32_t)GetGValue(bg) << 8 | GetBValue(bg);
    for (int i = 0; i < w * h; i++) px[i] = back;
    double k = min((double)w / im->w, (double)h / im->h);
    int iw = max(1, (int)(im->w * k + .5)), ih = max(1, (int)(im->h * k + .5));
    iw = min(iw, w);
    ih = min(ih, h);
    IWICBitmapScaler *sc = NULL;
    uint32_t *tmp = malloc((size_t)iw * (size_t)ih * 4);
    if (SUCCEEDED(IWICImagingFactory_CreateBitmapScaler(wic, &sc)) &&
        SUCCEEDED(IWICBitmapScaler_Initialize(sc, (IWICBitmapSource *)im->source, (UINT)iw, (UINT)ih, WICBitmapInterpolationModeFant)) &&
        SUCCEEDED(IWICBitmapScaler_CopyPixels(sc, NULL, (UINT)iw * 4, (UINT)iw * (UINT)ih * 4, (BYTE *)tmp))) {
        int ox = (w - iw) / 2, oy = (h - ih) / 2;
        for (int y = 0; y < ih; y++)
            for (int x = 0; x < iw; x++) {
                uint32_t s = tmp[y * iw + x], *d = &px[(y + oy) * w + x + ox], inv = 255 - (s >> 24), out = 0;
                for (int c = 0; c < 24; c += 8) {
                    uint32_t v = (s >> c & 255) + (*d >> c & 255) * inv / 255;
                    out |= (v > 255 ? 255 : v) << c;
                }
                *d = out; // alpha stays 0, so the static control does not make its own copy
            }
    }
    free(tmp);
    if (sc) IWICBitmapScaler_Release(sc);
    return bmp;
}
