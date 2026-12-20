/*
 * sr4_hooks.h - minimal inline-detour helper for sr_hv.exe (x64, no CFG).
 *
 * Uses the s3fix-style 14-byte absolute jump:
 *     FF 25 00 00 00 00   jmp qword ptr [rip+0]
 *     <8-byte absolute target>
 * followed by NOP padding up to the verified instruction-boundary length.
 *
 * The trampoline is a separately VirtualAlloc'ed buffer containing a verbatim
 * copy of the overwritten bytes followed by the same absolute jump back to
 * target+len. The caller MUST pass a length that ends on an instruction boundary
 * and whose copied bytes contain no RIP-relative operands (the caller verifies
 * this statically; see patch_plan.md). The original bytes are returned for
 * logging/verification. No CFG function table exists in sr_hv.exe, so jumps to
 * dynamically allocated code are safe.
 */
#ifndef SR4_HOOKS_H
#define SR4_HOOKS_H

#define SR4_ABS_JMP_LEN 14

/* Returns 1 on success. On success *trampoline_out points to the executable
 * trampoline (calling it runs the original overwritten instructions and then
 * returns to target+len). orig_out receives len original bytes (optional). */
int sr4_hook_install(void *target, void *hook, int len,
                     unsigned char *orig_out, void **trampoline_out);

/* Patches len bytes at dst with an absolute jump to target (NOP padded). */
int sr4_write_abs_jmp(void *dst, const void *target, int len);

#endif /* SR4_HOOKS_H */
