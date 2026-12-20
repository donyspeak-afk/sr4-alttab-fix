/*
 * sr4_eos_handlers.h - declarations of the 92 shim implementations.
 * Generated from sr4_eos_imports.h via the X-macro.
 */
#ifndef SR4_EOS_HANDLERS_H
#define SR4_EOS_HANDLERS_H

#include "sr4_eos_imports.h"
#include "sr4_eos_shim.h"

#define SR4_SHIM_DECL(name, kind, rva) \
    sr4_u64 sh_##name(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4, \
                      sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8);
SR4_EOS_IMPORT_LIST(SR4_SHIM_DECL)
#undef SR4_SHIM_DECL

#endif /* SR4_EOS_HANDLERS_H */
