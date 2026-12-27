// The four C runtime symbols a Blood DLL needs that otherwise come from Microsoft's
// msvcrt.lib. The rest of the runtime is ucrtbase.dll, which ships with Windows.
#include <windows.h>

typedef void (*init_fn)(void);

int _fltused = 0x9875;

ULONG _tls_index = 0;
__attribute__((section(".tls"))) char _tls_start = 0;
__attribute__((section(".tls$ZZZ"))) char _tls_end = 0;
__attribute__((section(".CRT$XLA"))) PIMAGE_TLS_CALLBACK __xl_a = 0;
__attribute__((section(".CRT$XLZ"))) PIMAGE_TLS_CALLBACK __xl_z = 0;
__attribute__((section(".rdata$T"), used)) const IMAGE_TLS_DIRECTORY64 _tls_used = {
    (ULONGLONG)&_tls_start, (ULONGLONG)&_tls_end, (ULONGLONG)&_tls_index,
    (ULONGLONG)(&__xl_a + 1), 0, 0};

__attribute__((section(".CRT$XCA"))) init_fn __xc_a = 0;
__attribute__((section(".CRT$XCZ"))) init_fn __xc_z = 0;

BOOL WINAPI _DllMainCRTStartup(HINSTANCE self, DWORD reason, LPVOID reserved) {
    (void)self;
    (void)reserved;
    if (reason == DLL_PROCESS_ATTACH)
        for (init_fn *f = &__xc_a + 1; f < &__xc_z; f++)
            if (*f) (*f)();
    return TRUE;
}

// Touch each page between the stack pointer and rsp - rax. Keeps every register.
__asm__(".globl __chkstk\n"
        "__chkstk:\n"
        "    pushq %rcx\n"
        "    pushq %rax\n"
        "    cmpq $0x1000, %rax\n"
        "    leaq 24(%rsp), %rcx\n"
        "    jb 2f\n"
        "1:  subq $0x1000, %rcx\n"
        "    testq %rcx, (%rcx)\n"
        "    subq $0x1000, %rax\n"
        "    cmpq $0x1000, %rax\n"
        "    ja 1b\n"
        "2:  subq %rax, %rcx\n"
        "    testq %rcx, (%rcx)\n"
        "    popq %rax\n"
        "    popq %rcx\n"
        "    ret\n");
