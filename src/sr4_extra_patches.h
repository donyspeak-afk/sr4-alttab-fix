/*
 * sr4_extra_patches.h - additional signature patches for the combined mod:
 *   group "stability"     : watchdog timeouts, presence refresh, login retry
 *   group "loading"       : scheduler/join polling Sleep(1/2) -> Sleep(0)
 *   group "loading_async" : async-cfile set 1A (overlapped cf_open + read pool)
 *
 * Same signature/patch engine as g_patches[] in sr4_display_fix.c, but each
 * group is applied and counted independently so a failure in one group never
 * disables the Alt+Tab display patches (or the other groups). All patches are
 * - unless noted "optional/default" in patch_plan.md - byte-verified against
 * sr_hv.exe build 10919019 (SHA-256 3528a583...).
 */
#ifndef SR4_EXTRA_PATCHES_H
#define SR4_EXTRA_PATCHES_H

/* Applies the requested groups. Call only after the build lock succeeded
 * (g_build_ok). stability/loading/loading_async are 0/1 enables.
 * Returns the number of patches applied across all enabled groups. */
int sr4_extra_patches_apply(int stability, int loading, int loading_async);

#endif /* SR4_EXTRA_PATCHES_H */
