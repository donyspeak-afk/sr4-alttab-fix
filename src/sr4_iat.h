/*
 * sr4_iat.h - PE import-address-table interposition for the main module.
 *
 * Used to redirect the 92 EOSSDK-Win64-Shipping.dll imports of sr_hv.exe to
 * our dispatchers (see sr4_eos_shim.c). The real EOSSDK DLL stays loaded and
 * all original function pointers are saved so passthrough mode is a plain
 * tail call.
 */
#ifndef SR4_IAT_H
#define SR4_IAT_H

typedef struct Sr4IatEntry {
    const char *name;        /* imported function name */
    void *replacement;       /* our wrapper (input) */
    void *orig;              /* original target resolved from the IAT (output) */
    void **slot;             /* IAT slot address in the main module (output) */
    unsigned int iat_rva;    /* slot RVA relative to ImageBase (output) */
    int hooked;              /* 1 if this run patched the slot */
} Sr4IatEntry;

/* Patches every entry whose import is found in the main module's import table
   for `dll_name` (case-insensitive, e.g. L"EOSSDK-Win64-Shipping.dll").
   Returns the number of slots patched; fills entry->orig/slot/iat_rva/hooked. */
int sr4_iat_install(const wchar_t *dll_name, Sr4IatEntry *entries, int count);

/* Restores all previously patched slots to their original targets. */
void sr4_iat_uninstall(Sr4IatEntry *entries, int count);

/* Finds an import slot by name in the main module (for verification/tests).
   Returns 1 if found. */
int sr4_iat_find_main_import(const wchar_t *dll_name, const char *name,
                             void ***slot_out, void **value_out, unsigned int *rva_out);

/* Reads the current value of an import slot. */
static __inline void *sr4_iat_read_slot(void **slot) {
    return *(void * volatile *)slot;
}

#endif /* SR4_IAT_H */
