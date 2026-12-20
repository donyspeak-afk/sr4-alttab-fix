/*
 * sr4_iat.c - PE import-address-table interposition for the main module.
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stddef.h>
#include "sr4_iat.h"
#include "sr4_log.h"

static int wstr_ieq(const wchar_t *a, const wchar_t *b) {
    while (*a && *b) {
        wchar_t ca = *a++, cb = *b++;
        if (ca >= L'A' && ca <= L'Z') ca = (wchar_t)(ca - L'A' + L'a');
        if (cb >= L'A' && cb <= L'Z') cb = (wchar_t)(cb - L'A' + L'a');
        if (ca != cb) return 0;
    }
    return *a == 0 && *b == 0;
}

static int str_eq(const char *a, const char *b) {
    while (*a && *b && *a == *b) { a++; b++; }
    return *a == 0 && *b == 0;
}

static int rva_in_image(const IMAGE_NT_HEADERS64 *nt, unsigned int rva, size_t len) {
    unsigned int i, nsec = nt->FileHeader.NumberOfSections;
    const IMAGE_SECTION_HEADER *sec = IMAGE_FIRST_SECTION(nt);
    for (i = 0; i < nsec; i++, sec++) {
        unsigned int vs = sec->Misc.VirtualSize ? sec->Misc.VirtualSize : sec->SizeOfRawData;
        if (rva >= sec->VirtualAddress && (unsigned long long)rva + len <= (unsigned long long)sec->VirtualAddress + vs)
            return 1;
    }
    return 0;
}

int sr4_iat_find_main_import(const wchar_t *dll_name, const char *name,
                             void ***slot_out, void **value_out, unsigned int *rva_out) {
    unsigned char *base = (unsigned char *)GetModuleHandleW(NULL);
    const IMAGE_DOS_HEADER *dos;
    const IMAGE_NT_HEADERS64 *nt;
    const IMAGE_DATA_DIRECTORY *imp_dir;
    const IMAGE_IMPORT_DESCRIPTOR *desc;
    int found = 0;
    if (!base || !dll_name || !name) return 0;
    dos = (const IMAGE_DOS_HEADER *)base;
    if (dos->e_magic != IMAGE_DOS_SIGNATURE) return 0;
    nt = (const IMAGE_NT_HEADERS64 *)(base + dos->e_lfanew);
    if (nt->Signature != IMAGE_NT_SIGNATURE || nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC) return 0;
    imp_dir = &nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT];
    if (!imp_dir->VirtualAddress || imp_dir->Size < sizeof(IMAGE_IMPORT_DESCRIPTOR)) return 0;
    desc = (const IMAGE_IMPORT_DESCRIPTOR *)(base + imp_dir->VirtualAddress);
    for (; desc->Name; desc++) {
        const char *modname = (const char *)(base + desc->Name);
        const IMAGE_THUNK_DATA64 *name_thunk, *iat_thunk;
        size_t i;
        wchar_t wmod[128];
        if (strlen(modname) >= 127) continue;
        for (i = 0; modname[i]; i++) wmod[i] = (unsigned char)modname[i];
        wmod[i] = 0;
        if (!wstr_ieq(wmod, dll_name)) continue;
        if (!desc->FirstThunk) continue;
        name_thunk = (const IMAGE_THUNK_DATA64 *)(base + (desc->OriginalFirstThunk ? desc->OriginalFirstThunk : desc->FirstThunk));
        iat_thunk = (const IMAGE_THUNK_DATA64 *)(base + desc->FirstThunk);
        for (i = 0; name_thunk[i].u1.AddressOfData; i++) {
            unsigned int rva = (unsigned int)(desc->FirstThunk + i * sizeof(IMAGE_THUNK_DATA64));
            const IMAGE_IMPORT_BY_NAME *ibn;
            if (!rva_in_image(nt, rva, sizeof(void *))) { sr4_log(SR4_LOG_DEBUG, "iat: slot rva 0x%x not in image?", rva); continue; }
            if (IMAGE_SNAP_BY_ORDINAL64(name_thunk[i].u1.Ordinal)) continue;
            if (!rva_in_image(nt, (unsigned int)name_thunk[i].u1.AddressOfData, 2)) continue;
            ibn = (const IMAGE_IMPORT_BY_NAME *)(base + name_thunk[i].u1.AddressOfData);
            if (!str_eq((const char *)ibn->Name, name)) continue;
            if (slot_out) *slot_out = (void **)&iat_thunk[i].u1.Function;
            if (value_out) *value_out = (void *)iat_thunk[i].u1.Function;
            if (rva_out) *rva_out = rva;
            found = 1;
            break;
        }
    }
    return found;
}

int sr4_iat_install(const wchar_t *dll_name, Sr4IatEntry *entries, int count) {
    int i, hooked = 0;
    for (i = 0; i < count; i++) {
        Sr4IatEntry *e = &entries[i];
        void **slot = NULL, *val = NULL;
        unsigned int rva = 0;
        DWORD old_prot = 0;
        e->hooked = 0;
        if (!e->replacement) continue;
        if (!sr4_iat_find_main_import(dll_name, e->name, &slot, &val, &rva)) {
            sr4_log(SR4_LOG_DEBUG, "iat: import %s not found", e->name);
            continue;
        }
        e->slot = slot;
        e->orig = val;
        e->iat_rva = rva;
        if (!VirtualProtect(slot, sizeof(void *), PAGE_READWRITE, &old_prot)) {
            sr4_log(SR4_LOG_INFO, "iat: VirtualProtect failed for %s (err %lu)", e->name, (unsigned long)GetLastError());
            continue;
        }
        InterlockedExchangePointer(slot, e->replacement);
        VirtualProtect(slot, sizeof(void *), old_prot, &old_prot);
        FlushInstructionCache(GetCurrentProcess(), slot, sizeof(void *));
        e->hooked = 1;
        hooked++;
    }
    return hooked;
}

void sr4_iat_uninstall(Sr4IatEntry *entries, int count) {
    int i;
    for (i = 0; i < count; i++) {
        Sr4IatEntry *e = &entries[i];
        DWORD old_prot = 0;
        if (!e->hooked || !e->slot || !e->orig) continue;
        if (!VirtualProtect(e->slot, sizeof(void *), PAGE_READWRITE, &old_prot)) continue;
        InterlockedExchangePointer(e->slot, e->orig);
        VirtualProtect(e->slot, sizeof(void *), old_prot, &old_prot);
        e->hooked = 0;
    }
}
