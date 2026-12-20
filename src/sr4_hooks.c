/*
 * sr4_hooks.c - inline-detour helper (see sr4_hooks.h).
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include "sr4_hooks.h"

int sr4_write_abs_jmp(void *dst, const void *target, int len) {
    unsigned char code[SR4_ABS_JMP_LEN + 32];
    DWORD old_prot = 0;
    int i;
    if (!dst || !target || len < SR4_ABS_JMP_LEN || len > (int)sizeof(code)) return 0;
    code[0] = 0xFF; code[1] = 0x25;
    code[2] = 0; code[3] = 0; code[4] = 0; code[5] = 0;
    *(const void **)(code + 6) = target;
    for (i = SR4_ABS_JMP_LEN; i < len; i++) code[i] = 0x90;
    if (!VirtualProtect(dst, (SIZE_T)len, PAGE_EXECUTE_READWRITE, &old_prot)) return 0;
    CopyMemory(dst, code, (size_t)len);
    VirtualProtect(dst, (SIZE_T)len, old_prot, &old_prot);
    FlushInstructionCache(GetCurrentProcess(), dst, (SIZE_T)len);
    return 1;
}

int sr4_hook_install(void *target, void *hook, int len,
                     unsigned char *orig_out, void **trampoline_out) {
    unsigned char *tramp;
    if (!target || !hook || len < SR4_ABS_JMP_LEN || !trampoline_out) return 0;
    tramp = (unsigned char *)VirtualAlloc(NULL, (SIZE_T)len + SR4_ABS_JMP_LEN,
                                          MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
    if (!tramp) return 0;
    CopyMemory(tramp, target, (size_t)len);
    if (orig_out) CopyMemory(orig_out, target, (size_t)len);
    tramp[len + 0] = 0xFF; tramp[len + 1] = 0x25;
    tramp[len + 2] = 0; tramp[len + 3] = 0; tramp[len + 4] = 0; tramp[len + 5] = 0;
    *(void **)(tramp + len + 6) = (unsigned char *)target + len;
    FlushInstructionCache(GetCurrentProcess(), tramp, (SIZE_T)len + SR4_ABS_JMP_LEN);
    if (!sr4_write_abs_jmp(target, hook, len)) {
        VirtualFree(tramp, 0, MEM_RELEASE);
        return 0;
    }
    *trampoline_out = tramp;
    return 1;
}
