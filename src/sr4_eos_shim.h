/*
 * sr4_eos_shim.h - EOS-API interposer for the Steam-native online backend.
 *
 * In STEAM mode the 92 EOSSDK-Win64-Shipping.dll IAT slots of sr_hv.exe are
 * redirected to C wrappers generated from sr4_eos_imports.h. Each wrapper
 * forwards the raw 64-bit argument registers/stack slots to sh_<name>() in
 * sr4_eos_ident.c, sr4_eos_core.c, sr4_eos_sessions.c, sr4_eos_social.c,
 * sr4_eos_p2p.c, sr4_eos_shim.c, which implement the EOS API surface on top
 * of Steamworks (see D:\sr4-re\reports\eos_shim_spec.md and
 * steamworks_shim_spec.md).
 *
 * In PASSTHROUGH mode nothing is installed (IAT untouched, real EOS runs).
 */
#ifndef SR4_EOS_SHIM_H
#define SR4_EOS_SHIM_H

typedef unsigned long long sr4_u64;

/* Logs a line for every EOS API call when verbose logging is enabled. */
void sr4_eos_trace(const char *name, sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4, sr4_u64 ret);

/* Installs all 92 IAT hooks. Returns 1 only if all 92 slots were patched and
 * every slot RVA matches the build-locked table; on any mismatch everything is
 * rolled back and 0 is returned. */
int sr4_eos_shim_install(void);
void sr4_eos_shim_uninstall(void);
int sr4_eos_shim_hooked_count(void);

#endif /* SR4_EOS_SHIM_H */
