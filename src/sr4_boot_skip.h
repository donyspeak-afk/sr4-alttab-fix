/*
 * sr4_boot_skip.h - optional startup speed-up ([ui] skip_boot=1).
 *
 * Patches applied once from DllMain (before the game's entry point) when
 * skip_boot is enabled:
 *   - skip the two startup logo BIK videos (deep silver + volition, ~24 s)
 *   - shorten the Boot_render overlay's fixed waits 1000/2500/1000 ms -> 1 ms
 * Real loading gates and the Lua main-menu completion bridge are untouched.
 * Default 0 leaves every byte of the game unchanged.
 */
#ifndef SR4_BOOT_SKIP_H
#define SR4_BOOT_SKIP_H

#ifdef __cplusplus
extern "C" {
#endif

/* enable != 0: locate + verify all four sites, then patch them (all or
 * nothing). Returns the number of patch sites written (0 when disabled or on
 * any verification failure). */
int sr4_boot_skip_apply(int enable);

#ifdef __cplusplus
}
#endif

#endif /* SR4_BOOT_SKIP_H */
