/*
 * sr4_loc.c - runtime localization overrides (see sr4_loc.h).
 *
 * 1. loc_get detour (RVA 0x4B5570, build-locked sr_hv.exe 10919019):
 *    prologue 40 57 48 83 EC 20 (push rdi; sub rsp,0x20) is replaced with
 *    E9 rel32 + 90; the stub/trampoline live in a nearby RWX page.
 *    sr4_loc_get_hook(hash), __fastcall(ecx = hash):
 *      a. [ui] subtitles_en=1 and hash in the baked English subtitle table
 *         (src/sr4_sub_data.c) -> English string,
 *      b. [ui] language=uk and hash in the built-in full Ukrainian table
 *         (src/sr4_loc_data.c; includes 17,573 captions) -> Ukrainian string,
 *      c. otherwise the original loc_get (engine tables for the loaded
 *         official language, or US).
 *    With subtitles_en=0, Ukrainian mode therefore serves Ukrainian captions
 *    (the English table is only consulted while subtitles_en=1).
 *
 * 2. Engine language pre-seed: sr_hv.exe statically imports DINPUT8.dll, so
 *    DllMain runs before the exe entry point and before init_language
 *    (0x4B68A0). That function skips platform detection when the language
 *    index global (RVA 0x1826368) is != -1; writing the target code-table
 *    index there makes 0x4B690F load the matching *_<LANG>.le_strings tables
 *    and charlist through 0x4B6590. -localize_language still wins because
 *    0x4B690F prefers the override buffer. uk/us use index 0 (US); auto leaves
 *    the game's own detection untouched.
 *
 * 3. Engine subtitles flag setter (RVA 0x3D1E60, 8 bytes:
 *    88 0D disp32 C3 = mov [base+0x17D3744], cl; ret). Startup language init
 *    sets the flag to (language index != 0) and the native Gameplay toggle
 *    calls the same setter. Our post-load policy keeps that origin and also
 *    defaults captions ON for the built-in Ukrainian mode (language=uk); while
 *    [ui] subtitles_en=1 the detour forces the flag to 1, and the hook
 *    remembers the engine's own last value to restore it when the user
 *    switches our override off live (or changes language).
 *
 * 4. Live engine language switch (r131): after boot, sr4_loc_switch_engine_language
 *    replicates the engine's own language load sequence in memory:
 *    unregister the old loc tables (0x4B6B20) -> load_language_code
 *    (0x4B6590) -> reload DLC loc tables (0x4B5E20) -> rebuild the font
 *    registry/objects (0x233A00, the boot step the engine runs right after
 *    0x4B68A0; 0x4B6590 clears the font cache via 0xBF90F0 and the font-name
 *    registry via 0x233980, so skipping this leaves 0xBF8550(font) NULL and
 *    crashes glyph lookup) -> refresh CONTROL_OKAY/YES/NO via 0x4B5770 -> set
 *    the engine subtitle flag through the hook-aware helper ->
 *    text_refresh_all (0xCDFCC0).
 *    The engine loc map (0x1826370) is keyed by BASE table name ("menu", "hud",
 *    ..., "platform_PC", "dlc1".."dlc7"), not by the resource file name: both
 *    0x4B6B20 and 0x4AC7F0 take/compare the base name, and 0x4B5E20 formats
 *    "<name>_<code>.le_strings" internally. 0x4AC7F0 refuses duplicate keys and
 *    drops the new table, so old tables MUST be unregistered by base name
 *    before 0x4B6590 (verified live against the engine loc map, r131).
 *    DLC tables are registered by the DLC package loader, not by 0x4B6590, so
 *    they are unregistered/reloaded explicitly through 0x4B5E20.
 *    Loading a loc table also requires an active engine resource install
 *    context ([0x718B158], a package descriptor named e.g. "main_sr4_game"):
 *    0x4AB610 -> 0xCBA550 refuses to create a table when that global is NULL
 *    (verified live with cdb: the context is transient and already closed at
 *    the main menu, so a live reload must open it like the engine's DLC loc
 *    loader 0x4B52C0 does: 0xCBBB10(spec) -> 0x4B5E20(name) -> 0xCBBd90(spec)).
 *    Base tables use spec "main_sr4_game" (same name the engine's own context
 *    has during boot); DLC tables use "localization:<dlcname>" exactly like the
 *    DLC loader. The context is only opened when none is active, and closed
 *    only when we opened it.
 *    All required RVAs/signatures/data are validated once and fail closed.
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdint.h>
#include <string.h>

#include "sr4_loc.h"
#include "sr4_native_font.h"
#include "sr4_loc_data.h"
#include "sr4_sub_data.h"
#include "sr4_config.h"
#include "sr4_log.h"
#include "sr4_unicode.h"

#define SR4_LOC_RVA_GET        0x4B5570u
#define SR4_LOC_RVA_LANG_INDEX 0x1826368u  /* int g_lang_index */
#define SR4_LOC_RVA_SUB_SET    0x3D1E60u   /* void set_subtitles_flag(cl) */
#define SR4_LOC_RVA_SUB_FLAG   0x17D3744u  /* byte engine subtitles flag */
#define SR4_LOC_RVA_HUD_SUBTITLE 0x3D18F0u /* HUD subtitle funnel (rcx=text, xmm1, xmm2=dur, r9d) */

/* r131 live switch API RVAs and data globals (sr_hv.exe 10919019). */
#define SR4_LOC_RVA_LOAD_CODE         0x4B6590u
#define SR4_LOC_RVA_LOAD_TABLE        0x4B5E20u  /* al load_table_by_name(const char *base_name) */
#define SR4_LOC_RVA_UNREGISTER        0x4B6B20u
#define SR4_LOC_RVA_CTX_OPEN          0xCBBB10u  /* al resource_ctx_open(const char *spec) */
#define SR4_LOC_RVA_CTX_CLOSE         0xCBBd90u  /* al resource_ctx_close(const char *spec) */
#define SR4_LOC_RVA_CTX_PTR           0x718B158u /* active engine resource install context (object*) */
#define SR4_LOC_RVA_CTX_MAIN_SPEC     0x14276B0u /* "main_sr4_game" */
#define SR4_LOC_RVA_LOC_MAP_COUNT     0x182E3E8u /* int loc map element count (map + 0x8078) */
#define SR4_LOC_RVA_LOC_GET_DEFAULT   0x4B5770u
#define SR4_LOC_RVA_TEXT_REFRESH_ALL  0xCDFCC0u
#define SR4_LOC_RVA_FONT_SETUP        0x233A00u  /* void font_setup(void): rebuilds fonts after load */
#define SR4_LOC_RVA_ENGINE_INDEX_FN   0x4B5960u
#define SR4_LOC_RVA_ENGINE_CODE_FN    0x4B5970u
#define SR4_LOC_RVA_PLATFORM_DETECT   0x999880u
#define SR4_LOC_RVA_STEAM_LANG_INDEX  0x9976C0u

#define SR4_LOC_RVA_INIT_FLAG         0x5F9FFFAu  /* byte loc-system initialized */
#define SR4_LOC_RVA_CONTROL_OKAY      0x1824580u  /* const wchar_t * */
#define SR4_LOC_RVA_CONTROL_YES       0x1824570u  /* const wchar_t * */
#define SR4_LOC_RVA_CONTROL_NO        0x1824578u  /* const wchar_t * */
#define SR4_LOC_RVA_TABLE_NAMES       0x1824590u  /* 11 char* base table names */
#define SR4_LOC_RVA_TABLE_COUNT       0x18245E8u  /* int = 11 */
#define SR4_LOC_RVA_WHITELIST         0x1462CD8u  /* "US DE ES FR JP IT RU PL" */
#define SR4_LOC_RVA_CODE_TABLE        0x14614C0u  /* 14 char* code pointers */
#define SR4_LOC_RVA_TABLE_FMT         0x1462D30u  /* "%s_%s.%s_strings" */
#define SR4_LOC_RVA_TABLE_EXT         0x1462D2Cu  /* "le" */
#define SR4_LOC_RVA_PLATFORM_FMT      0x1462D50u  /* "platform_%s" */
#define SR4_LOC_RVA_PLATFORM_PC       0x1462CD0u  /* "PC" */

/* First 6 bytes of loc_get (push rdi; sub rsp,0x20). */
static const unsigned char g_loc_prologue[6] = { 0x40, 0x57, 0x48, 0x83, 0xEC, 0x20 };

typedef const wchar_t *(__fastcall *Sr4LocGetFn)(unsigned int hash);
static Sr4LocGetFn g_loc_tramp = NULL;
static int g_loc_active = 0;

/* First 5 bytes of HUD subtitle funnel 0x3D18F0: mov r11,rsp; push rbp;
 * push rsi (exactly one 5-byte rel32 detour; no relocations inside). */
static const unsigned char g_cap_prologue[5] = { 0x4C, 0x8B, 0xDC, 0x55, 0x56 };
typedef void (__fastcall *Sr4HudSubtitleFn)(const wchar_t *text, float a2, float a3, int a4);
static Sr4HudSubtitleFn g_cap_tramp = NULL;
static int g_cap_active = 0;
static volatile LONG g_cap_hits = 0;
static volatile LONG g_cap_miss_ascii = 0;
static volatile LONG g_cap_uk_pass = 0;

typedef void (__fastcall *Sr4SubSetFn)(unsigned char cl);
static Sr4SubSetFn g_sub_tramp = NULL;
static int g_sub_active = 0;
static unsigned char *g_sub_base = NULL;
static volatile LONG g_sub_orig = 0;
static volatile LONG g_sub_have_orig = 0;

/* Main module base captured by sr4_loc_install (for the engine language slot
 * getter); NULL until then, so offline test builds report "not attached". */
static void * volatile g_loc_base = NULL;

#ifdef SR4_SELFTEST
/* Test-only override for sr4_loc_engine_lang_index (-2 = no override). */
static int g_test_lang_index = -2;
#endif

/* ---- r131 live switch state ---------------------------------------------- */

/* Signature bytes as verified by tools/verify_build.py (first N bytes). */
static const unsigned char g_sig_load_code[16] = {
    0x4C, 0x8B, 0xDC, 0x53, 0x48, 0x81, 0xEC, 0x50, 0x02, 0x00, 0x00, 0x48, 0x8B, 0x05, 0x06, 0x8D
};
static const unsigned char g_sig_load_table[20] = {
    0x48, 0x89, 0x5C, 0x24, 0x10, 0x48, 0x89, 0x6C, 0x24, 0x18,
    0x56, 0x57, 0x41, 0x56, 0x48, 0x81, 0xEC, 0x50, 0x01, 0x00
};
static const unsigned char g_sig_unregister[20] = {
    0x48, 0x85, 0xC9, 0x0F, 0x84, 0xB2, 0x00, 0x00, 0x00, 0x57,
    0x48, 0x83, 0xEC, 0x20, 0x48, 0x8B, 0x05, 0x43, 0xF8, 0x36
};
static const unsigned char g_sig_ctx_open[20] = {
    0x48, 0x89, 0x5C, 0x24, 0x08, 0x48, 0x89, 0x74, 0x24, 0x10,
    0x57, 0x48, 0x83, 0xEC, 0x30, 0x48, 0x8B, 0xF9, 0x48, 0x8D
};
static const unsigned char g_sig_ctx_close[20] = {
    0x40, 0x53, 0x48, 0x83, 0xEC, 0x20, 0x48, 0x8B, 0xD9, 0x48,
    0x8D, 0x0D, 0x00, 0x09, 0x4F, 0x06, 0xE8, 0x0B, 0xD7, 0xF6
};
static const unsigned char g_sig_loc_get_default[20] = {
    0x48, 0x89, 0x5C, 0x24, 0x18, 0x57, 0x48, 0x81, 0xEC, 0x30,
    0x02, 0x00, 0x00, 0x48, 0x8B, 0x05, 0x24, 0x9B, 0x52, 0x01
};
static const unsigned char g_sig_text_refresh_all[16] = {
    0x40, 0x53, 0x48, 0x83, 0xEC, 0x20, 0x48, 0x8B, 0x1D, 0xBB, 0x63, 0xC9, 0x00, 0x48, 0x85, 0xDB
};
static const unsigned char g_sig_font_setup[20] = {
    0x40, 0x53, 0x56, 0x57, 0x48, 0x83, 0xEC, 0x50, 0x0F, 0x29,
    0x74, 0x24, 0x40, 0xE8, 0x4E, 0x1F, 0x28, 0x00, 0x83, 0xF8
};
static const unsigned char g_sig_engine_index[16] = {
    0x8B, 0x05, 0x02, 0x0A, 0x37, 0x01, 0xC3, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC
};
static const unsigned char g_sig_engine_code[16] = {
    0x48, 0x63, 0x05, 0xF1, 0x09, 0x37, 0x01, 0x85, 0xC0, 0x79, 0x08, 0x48, 0x8D, 0x05, 0x8E, 0x8E
};
static const unsigned char g_sig_platform_detect[20] = {
    0xB8, 0x02, 0x00, 0x00, 0x00, 0xC3, 0xCC, 0xCC, 0xCC, 0xCC,
    0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0xCC, 0x48, 0x83, 0xEC, 0x48
};
static const unsigned char g_sig_steam_lang_index[16] = {
    0x48, 0x83, 0xEC, 0x28, 0x48, 0x8D, 0x0D, 0xD5, 0x9E, 0xF7, 0x00, 0xFF, 0x15, 0x37, 0x9F, 0xA6
};

static const char *const g_loc_table_names[11] = {
    "static", "hud", "activity", "diversion", "mission", "menu",
    "multiplayer", "customize", "subtitle", "new_sr35", "optional_quests"
};
/* DLC loc tables registered by the DLC package loader (0x4B52C0) under the
 * same base-name keys; they are present in the loc map at runtime for every
 * mounted DLC pack (translation files dlc1..dlc7_<code>.le_strings exist for
 * all whitelisted languages except ru/dlc7, which simply fails to load and is
 * skipped). 0x4B6590 reloads only the 11 base tables + platform_PC, so the
 * live switch reloads these explicitly via 0x4B5E20. */
static const char *const g_loc_dlc_table_names[7] = {
    "dlc1", "dlc2", "dlc3", "dlc4", "dlc5", "dlc6", "dlc7"
};
#define SR4_LOC_DLC_TABLE_COUNT ((int)(sizeof(g_loc_dlc_table_names) / sizeof(g_loc_dlc_table_names[0])))
static const char *const g_loc_engine_code_table[14] = {
    "US", "ES", "IT", "JP", "DE", "FR", "NL", "SE", "DK", "CZ", "PL", "SK", "RU", "CH"
};

typedef unsigned char (__fastcall *Sr4LoadCodeFn)(const char *code);
typedef unsigned char (__fastcall *Sr4LoadTableFn)(const char *name);
typedef void (__fastcall *Sr4UnregisterFn)(const char *key);
typedef unsigned char (__fastcall *Sr4CtxOpenFn)(const char *spec);
typedef unsigned char (__fastcall *Sr4CtxCloseFn)(const char *spec);
typedef const wchar_t *(__fastcall *Sr4GetOrDefaultFn)(const char *tag, const wchar_t *fallback);
typedef void (__fastcall *Sr4RefreshAllFn)(void);
typedef int (__fastcall *Sr4NoArgIntFn)(void);
typedef const char *(__fastcall *Sr4NoArgStrFn)(void);

static Sr4LoadCodeFn g_fn_load_code = NULL;
static Sr4LoadTableFn g_fn_load_table = NULL;
static Sr4UnregisterFn g_fn_unregister = NULL;
static Sr4CtxOpenFn g_fn_ctx_open = NULL;
static Sr4CtxCloseFn g_fn_ctx_close = NULL;
static Sr4GetOrDefaultFn g_fn_get_or_default = NULL;
static Sr4RefreshAllFn g_fn_text_refresh_all = NULL;
static Sr4RefreshAllFn g_fn_font_setup = NULL;
static Sr4NoArgIntFn g_fn_engine_index = NULL;
static Sr4NoArgStrFn g_fn_engine_code = NULL;
static Sr4NoArgIntFn g_fn_platform_detect = NULL;
static Sr4NoArgIntFn g_fn_steam_lang_index = NULL;

/* 0 unchecked, 2 checking, 1 valid, -1 invalid (fail closed, log once). */
static volatile LONG g_switch_state = 0;
static volatile LONG g_switch_busy = 0;

static volatile LONG g_last_switch_ok = 0;
static volatile LONG g_last_switch_index = -1;
static char g_last_switch_code[8] = "";

/* Boot-auto tracking for sr4_loc_resolve_auto_index. */
static volatile LONG g_boot_auto = 0;          /* 1 = boot config [ui] language=auto */
static volatile LONG g_boot_auto_index = -1;   /* cached boot-detected engine index */
static volatile LONG g_ever_switched = 0;      /* first live switch already captured */

/* Bumped after every successful post-load pass (text_refresh_all ran): Lua
 * screens poll it through sr4fix_loc_epoch() to schedule one deferred relayout
 * on the next safe scheduler tick after a live language switch. */
static volatile LONG g_ui_epoch = 0;

int sr4_loc_hook_active(void) {
    return g_loc_active;
}

int sr4_loc_sub_hook_active(void) {
    return g_sub_active;
}

const wchar_t *sr4_loc_lookup_uk(unsigned int hash) {
    int lo = 0, hi = g_sr4_loc_hash_count - 1;
    while (lo <= hi) {
        int mid = lo + ((hi - lo) >> 1);
        unsigned int h = g_sr4_loc_hash[mid].hash;
        if (h == hash) return sr4_loc_blob_ptr(g_sr4_loc_hash[mid].offset);
        if (h < hash) lo = mid + 1;
        else hi = mid - 1;
    }
    return NULL;
}

const wchar_t *sr4_loc_lookup_sub(unsigned int hash) {
    int lo = 0, hi = g_sr4_sub_hash_count - 1;
    while (lo <= hi) {
        int mid = lo + ((hi - lo) >> 1);
        unsigned int h = g_sr4_sub_hash[mid].hash;
        if (h == hash) return g_sr4_sub_hash[mid].text;
        if (h < hash) lo = mid + 1;
        else hi = mid - 1;
    }
    return NULL;
}

const char *sr4_loc_lookup_uk_text(const char *en) {
    int i;
    if (!en) return NULL;
    for (i = 0; i < g_sr4_loc_text_count; i++) {
        if (strcmp(g_sr4_loc_text[i].en, en) == 0) return g_sr4_loc_text[i].uk;
    }
    return NULL;
}

/* ---- r135 reverse caption map (HUD subtitle funnel 0x3D18F0) ------------ */

int sr4_loc_caption_hook_active(void) {
    return g_cap_active;
}

/* FNV-1a 32-bit over UTF-16 code units; returns 0 when en is NULL, the table
 * is empty or the key is longer than the longest generated EN key. */
static int loc_caption_hash(const wchar_t *en, unsigned int *out_hash) {
    unsigned int h = 2166136261u;
    unsigned int i;
    if (!en || g_sr4_loc_rev_count <= 0 || g_sr4_loc_rev_max_wchars == 0u) return 0;
    for (i = 0; ; i++) {
        unsigned int c = (unsigned int)(unsigned short)en[i];
        if (!c) {
            if (out_hash) *out_hash = h;
            return 1;
        }
        if (i >= g_sr4_loc_rev_max_wchars) return 0;
        h ^= c;
        h *= 16777619u;
    }
}

const wchar_t *sr4_loc_lookup_caption_uk(const wchar_t *en) {
    unsigned int h, lo, hi;
    if (!en || g_sr4_loc_rev_count <= 0) return NULL;
    if (!loc_caption_hash(en, &h)) return NULL;
    lo = 0;
    hi = (unsigned int)g_sr4_loc_rev_count;
    while (lo < hi) {
        unsigned int mid = (lo + hi) >> 1;
        if (g_sr4_loc_rev[mid].hash < h) lo = mid + 1;
        else hi = mid;
    }
    for (; lo < (unsigned int)g_sr4_loc_rev_count && g_sr4_loc_rev[lo].hash == h; lo++) {
        const wchar_t *key = sr4_loc_rev_en_ptr(g_sr4_loc_rev[lo].en_offset);
        if (wcscmp(key, en) == 0) return sr4_loc_blob_ptr(g_sr4_loc_rev[lo].uk_offset);
    }
    return NULL;
}

static int loc_caption_is_ascii(const wchar_t *s) {
    for (; *s; s++) {
        if ((unsigned int)(unsigned short)*s >= 0x80u) return 0;
    }
    return 1;
}

/* Detour for the HUD subtitle funnel 0x3D18F0. In uk mode it translates raw
 * English caption text (from the Wwise/audio 14-language blob, which never
 * passes through loc_get) by exact reverse-map lookup to the UK glyph-coded
 * string; unknown and already-glyph-coded text passes through untouched.
 * Non-UK modes are a pure pass-through. */
static void __fastcall sr4_caption_hook(const wchar_t *text, float a2, float a3, int a4) {
    const wchar_t *use = text;
    if (g_cap_active && g_cap_tramp) {
        /* [ui] subtitles_en=1 forces English subtitles: keep audio captions
         * English too, matching the loc_get hook policy. */
        if (text && g_sr4_cfg.ui_language == SR4_LANG_UK && !g_sr4_cfg.subtitles_en) {
            const wchar_t *uk = sr4_loc_lookup_caption_uk(text);
            if (uk) {
                unsigned long hit = (unsigned long)InterlockedIncrement(&g_cap_hits);
                if (hit <= 16ul || hit == 32ul || hit == 64ul || (hit % 256ul) == 0ul) {
                    unsigned int h = 0;
                    (void)loc_caption_hash(text, &h);
                    sr4_log(SR4_LOG_INFO,
                            "caption: translated UK subtitle #%lu en_fnv=0x%08x (reverse entries=%d)",
                            hit, h, g_sr4_loc_rev_count);
                }
                use = uk;
                sr4_native_font_present();
            } else if (loc_caption_is_ascii(text)) {
                unsigned long miss = (unsigned long)InterlockedIncrement(&g_cap_miss_ascii);
                if (miss <= 8ul) {
                    unsigned int h = 0;
                    int ok = loc_caption_hash(text, &h);
                    sr4_log(SR4_LOG_INFO,
                            "caption: untranslated ASCII caption #%lu len_ok=%d en_fnv=0x%08x (passed through)",
                            miss, ok, ok ? h : 0u);
                }
            } else {
                (void)InterlockedIncrement(&g_cap_uk_pass);
            }
        }
        g_cap_tramp(use, a2, a3, a4);
    }
}

/* ---- live engine language switch: mapping + validation (r131) ------------ */

static const struct Sr4LocLangMap { int index; const char *code; } g_loc_lang_map[] = {
    { 0, "US" }, { 1, "ES" }, { 2, "IT" }, { 3, "JP" },
    { 4, "DE" }, { 5, "FR" }, { 10, "PL" }, { 12, "RU" }
};
#define SR4_LOC_LANG_MAP_COUNT ((int)(sizeof(g_loc_lang_map) / sizeof(g_loc_lang_map[0])))

static char loc_upper_ch(char c) {
    return (c >= 'a' && c <= 'z') ? (char)(c - 'a' + 'A') : c;
}

int sr4_loc_lang_index_for_code(const char *code) {
    int i;
    if (!code || !code[0] || !code[1] || code[2] != 0) return -1;
    for (i = 0; i < SR4_LOC_LANG_MAP_COUNT; i++) {
        const char *c = g_loc_lang_map[i].code;
        if (loc_upper_ch(code[0]) == c[0] && loc_upper_ch(code[1]) == c[1]) return g_loc_lang_map[i].index;
    }
    return -1;
}

const char *sr4_loc_lang_code_for_index(int index) {
    int i;
    for (i = 0; i < SR4_LOC_LANG_MAP_COUNT; i++) {
        if (g_loc_lang_map[i].index == index) return g_loc_lang_map[i].code;
    }
    return NULL;
}

static int loc_valid_whitelist_index(int idx) {
    return sr4_loc_lang_code_for_index(idx) != NULL;
}

static int loc_whitelist_clamp(int idx) {
    return loc_valid_whitelist_index(idx) ? idx : 0;
}

static int loc_sig_eq(const unsigned char *base, unsigned int rva, const unsigned char *sig, size_t n) {
    return memcmp(base + rva, sig, n) == 0;
}

/* Validates every engine RVA/signature/data invariant used by the live switch
 * exactly once. Any mismatch disables the feature fail-closed and is logged
 * once; later calls return 0 without logging again. */
static int loc_validate_switch(unsigned char *base) {
    LONG state;
    volatile int ok = 1;
    int i;
    const char *volatile fail = NULL;

    state = InterlockedCompareExchange(&g_switch_state, 2, 0);
    if (state == 1) return 1;
    if (state != 0) return 0;

    __try {
        if (!loc_sig_eq(base, SR4_LOC_RVA_LOAD_CODE, g_sig_load_code, sizeof(g_sig_load_code))) {
            ok = 0; fail = "load_language_code 0x4B6590";
        }
        if (ok && !loc_sig_eq(base, SR4_LOC_RVA_LOAD_TABLE, g_sig_load_table, sizeof(g_sig_load_table))) {
            ok = 0; fail = "load_table_by_name 0x4B5E20";
        }
        if (ok && !loc_sig_eq(base, SR4_LOC_RVA_UNREGISTER, g_sig_unregister, sizeof(g_sig_unregister))) {
            ok = 0; fail = "unregister_name 0x4B6B20";
        }
        if (ok && !loc_sig_eq(base, SR4_LOC_RVA_CTX_OPEN, g_sig_ctx_open, sizeof(g_sig_ctx_open))) {
            ok = 0; fail = "resource_ctx_open 0xCBBB10";
        }
        if (ok && !loc_sig_eq(base, SR4_LOC_RVA_CTX_CLOSE, g_sig_ctx_close, sizeof(g_sig_ctx_close))) {
            ok = 0; fail = "resource_ctx_close 0xCBBd90";
        }
        if (ok && strcmp((const char *)(base + SR4_LOC_RVA_CTX_MAIN_SPEC), "main_sr4_game") != 0) {
            ok = 0; fail = "main resource context spec 0x14276B0";
        }
        if (ok && !loc_sig_eq(base, SR4_LOC_RVA_LOC_GET_DEFAULT, g_sig_loc_get_default, sizeof(g_sig_loc_get_default))) {
            ok = 0; fail = "loc_get_or_default 0x4B5770";
        }
        if (ok && !loc_sig_eq(base, SR4_LOC_RVA_TEXT_REFRESH_ALL, g_sig_text_refresh_all, sizeof(g_sig_text_refresh_all))) {
            ok = 0; fail = "text_refresh_all 0xCDFCC0";
        }
        if (ok && !loc_sig_eq(base, SR4_LOC_RVA_FONT_SETUP, g_sig_font_setup, sizeof(g_sig_font_setup))) {
            ok = 0; fail = "font_setup 0x233A00";
        }
        if (ok && !loc_sig_eq(base, SR4_LOC_RVA_ENGINE_INDEX_FN, g_sig_engine_index, sizeof(g_sig_engine_index))) {
            ok = 0; fail = "engine_lang_index 0x4B5960";
        }
        if (ok && !loc_sig_eq(base, SR4_LOC_RVA_ENGINE_CODE_FN, g_sig_engine_code, sizeof(g_sig_engine_code))) {
            ok = 0; fail = "engine_lang_code 0x4B5970";
        }
        if (ok && !loc_sig_eq(base, SR4_LOC_RVA_PLATFORM_DETECT, g_sig_platform_detect, sizeof(g_sig_platform_detect))) {
            ok = 0; fail = "platform_detect 0x999880";
        }
        if (ok && !loc_sig_eq(base, SR4_LOC_RVA_STEAM_LANG_INDEX, g_sig_steam_lang_index, sizeof(g_sig_steam_lang_index))) {
            ok = 0; fail = "steam_lang_index 0x9976C0";
        }
        if (ok && strcmp((const char *)(base + SR4_LOC_RVA_WHITELIST), "US DE ES FR JP IT RU PL") != 0) {
            ok = 0; fail = "language whitelist string 0x1462CD8";
        }
        if (ok && (strcmp((const char *)(base + SR4_LOC_RVA_TABLE_FMT), "%s_%s.%s_strings") != 0 ||
                   strcmp((const char *)(base + SR4_LOC_RVA_TABLE_EXT), "le") != 0 ||
                   strcmp((const char *)(base + SR4_LOC_RVA_PLATFORM_FMT), "platform_%s") != 0 ||
                   strcmp((const char *)(base + SR4_LOC_RVA_PLATFORM_PC), "PC") != 0)) {
            ok = 0; fail = "table key format strings 0x1462D30/0x1462D2C/0x1462D50/0x1462CD0";
        }
        if (ok) {
            for (i = 0; i < 14; i++) {
                const char *p = *(const char *volatile *)(base + SR4_LOC_RVA_CODE_TABLE + (unsigned)i * 8u);
                if (!p || strcmp(p, g_loc_engine_code_table[i]) != 0) {
                    ok = 0; fail = "engine language code table 0x14614C0";
                    break;
                }
            }
        }
        if (ok && *(volatile int *)(base + SR4_LOC_RVA_TABLE_COUNT) != 11) {
            ok = 0; fail = "table name count 0x18245E8 != 11";
        }
        if (ok) {
            for (i = 0; i < 11; i++) {
                const char *p = *(const char *volatile *)(base + SR4_LOC_RVA_TABLE_NAMES + (unsigned)i * 8u);
                if (!p || strcmp(p, g_loc_table_names[i]) != 0) {
                    ok = 0; fail = "table name array 0x1824590";
                    break;
                }
            }
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        ok = 0; fail = "exception while validating engine data";
    }

    if (!ok) {
        InterlockedExchange(&g_switch_state, -1);
        sr4_log(SR4_LOG_INFO,
                "loc: live language switch disabled: engine validation failed (%s); fail closed",
                fail ? fail : "unknown");
        return 0;
    }
    g_fn_load_code = (Sr4LoadCodeFn)(void *)(base + SR4_LOC_RVA_LOAD_CODE);
    g_fn_load_table = (Sr4LoadTableFn)(void *)(base + SR4_LOC_RVA_LOAD_TABLE);
    g_fn_unregister = (Sr4UnregisterFn)(void *)(base + SR4_LOC_RVA_UNREGISTER);
    g_fn_ctx_open = (Sr4CtxOpenFn)(void *)(base + SR4_LOC_RVA_CTX_OPEN);
    g_fn_ctx_close = (Sr4CtxCloseFn)(void *)(base + SR4_LOC_RVA_CTX_CLOSE);
    g_fn_get_or_default = (Sr4GetOrDefaultFn)(void *)(base + SR4_LOC_RVA_LOC_GET_DEFAULT);
    g_fn_text_refresh_all = (Sr4RefreshAllFn)(void *)(base + SR4_LOC_RVA_TEXT_REFRESH_ALL);
    g_fn_font_setup = (Sr4RefreshAllFn)(void *)(base + SR4_LOC_RVA_FONT_SETUP);
    g_fn_engine_index = (Sr4NoArgIntFn)(void *)(base + SR4_LOC_RVA_ENGINE_INDEX_FN);
    g_fn_engine_code = (Sr4NoArgStrFn)(void *)(base + SR4_LOC_RVA_ENGINE_CODE_FN);
    g_fn_platform_detect = (Sr4NoArgIntFn)(void *)(base + SR4_LOC_RVA_PLATFORM_DETECT);
    g_fn_steam_lang_index = (Sr4NoArgIntFn)(void *)(base + SR4_LOC_RVA_STEAM_LANG_INDEX);
    InterlockedExchange(&g_switch_state, 1);
    sr4_log(SR4_LOG_INFO,
            "loc: live engine language switch validated (load=0x%x table=0x%x unregister=0x%x ctx=0x%x/0x%x controls=0x%x refresh=0x%x fonts=0x%x)",
            SR4_LOC_RVA_LOAD_CODE, SR4_LOC_RVA_LOAD_TABLE, SR4_LOC_RVA_UNREGISTER,
            SR4_LOC_RVA_CTX_OPEN, SR4_LOC_RVA_CTX_CLOSE, SR4_LOC_RVA_LOC_GET_DEFAULT,
            SR4_LOC_RVA_TEXT_REFRESH_ALL, SR4_LOC_RVA_FONT_SETUP);
    return 1;
}

/* ---- r131 live switch state helpers + auto resolution --------------------- */

static void loc_set_last_switch(int ok, const char *code, int index) {
    int i = 0;
    InterlockedExchange(&g_last_switch_ok, ok ? 1 : 0);
    if (code) {
        while (i < 3 && code[i]) {
            g_last_switch_code[i] = loc_upper_ch(code[i]);
            i++;
        }
    }
    g_last_switch_code[i] = 0;
    InterlockedExchange(&g_last_switch_index, (LONG)index);
}

int sr4_loc_switch_available(void) {
    unsigned char *base = (unsigned char *)InterlockedCompareExchangePointer(&g_loc_base, NULL, NULL);
    if (!base) return 0;
    return loc_validate_switch(base);
}

int sr4_loc_last_switch_ok(void) {
    return (int)InterlockedCompareExchange(&g_last_switch_ok, 0, 0);
}

int sr4_loc_last_switch_index(void) {
    return (int)InterlockedCompareExchange(&g_last_switch_index, 0, 0);
}

const char *sr4_loc_last_switch_code(void) {
    return g_last_switch_code;
}

static void loc_capture_boot_index_from(unsigned char *base) {
    int idx;
    if (!base) return;
    if (!InterlockedCompareExchange(&g_boot_auto, 0, 0)) return;
    if (InterlockedCompareExchange(&g_boot_auto_index, -1, -1) != -1) return;
    idx = *(volatile int *)(base + SR4_LOC_RVA_LANG_INDEX);
    if (loc_valid_whitelist_index(idx)) {
        InterlockedExchange(&g_boot_auto_index, (LONG)idx);
    }
}

int sr4_loc_resolve_auto_index(void) {
    unsigned char *base;
    int is_auto, cached;

    base = (unsigned char *)InterlockedCompareExchangePointer(&g_loc_base, NULL, NULL);
    is_auto = (int)InterlockedCompareExchange(&g_boot_auto, 0, 0);
    cached = (int)InterlockedCompareExchange(&g_boot_auto_index, 0, 0);
    if (is_auto && loc_valid_whitelist_index(cached)) {
        sr4_log(SR4_LOG_INFO, "loc: auto target -> cached boot engine index %d (%s)",
                cached, sr4_loc_lang_code_for_index(cached));
        return cached;
    }
    if (!base) {
        sr4_log(SR4_LOG_INFO, "loc: auto target -> game module not attached; fallback index 0 (US)");
        return 0;
    }
    if (!loc_validate_switch(base)) {
        sr4_log(SR4_LOG_INFO, "loc: auto target -> live switch APIs unavailable; fallback index 0 (US)");
        return 0;
    }
    {
        int plat = -1, detected = -1;
        volatile int fault = 0;
        __try {
            plat = g_fn_platform_detect();
            if (plat == 2) detected = g_fn_steam_lang_index();
        } __except (EXCEPTION_EXECUTE_HANDLER) {
            fault = 1;
        }
        if (fault) {
            sr4_log(SR4_LOG_INFO, "loc: auto target -> language detection raised an exception; fallback index 0 (US)");
            return 0;
        }
        if (plat != 2) {
            sr4_log(SR4_LOG_INFO, "loc: auto target -> platform_detect=%d; fallback index 0 (US)", plat);
            return 0;
        }
        {
            int idx = loc_whitelist_clamp(detected);
            sr4_log(SR4_LOG_INFO, "loc: auto target -> detected engine index %d (%s)%s",
                    idx, sr4_loc_lang_code_for_index(idx),
                    idx == detected ? "" : " (not whitelisted -> US)");
            return idx;
        }
    }
}

/* ---- r131 live switch call helpers --------------------------------------- */

/* Unregisters every loc table currently registered by the engine: the 11 base
 * tables + platform_PC + DLC tables. 0x4B6B20 takes the loc-map key, which is
 * the BASE table name (e.g. "menu"); 0x4B5E20 builds the language-specific
 * resource name "<name>_<code>.le_strings" internally and inserts under the
 * base name (0x4AC7F0 refuses duplicate keys). The map element count
 * (map+0x8078) is returned through before/after for log evidence. Returns the
 * number of keys passed or -1 if a call raised. */
static int loc_unregister_all_tables(unsigned char *base, int *before, int *after) {
    int i, count = 0;
    volatile int fault = 0;
    volatile int c0 = -1, c1 = -1;
    __try {
        c0 = *(volatile int *)(base + SR4_LOC_RVA_LOC_MAP_COUNT);
        for (i = 0; i < 11; i++) {
            g_fn_unregister(g_loc_table_names[i]);
            count++;
        }
        g_fn_unregister("platform_PC");
        count++;
        for (i = 0; i < SR4_LOC_DLC_TABLE_COUNT; i++) {
            g_fn_unregister(g_loc_dlc_table_names[i]);
            count++;
        }
        c1 = *(volatile int *)(base + SR4_LOC_RVA_LOC_MAP_COUNT);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        fault = 1;
    }
    if (before) *before = fault ? -1 : (int)c0;
    if (after) *after = fault ? -1 : (int)c1;
    return fault ? -1 : count;
}

/* Loads one loc table by base name through the engine's own loader 0x4B5E20
 * (uses the current language index [0x1826368] to build the translation
 * resource name and registers it under the base-name key). Returns 1 on
 * AL != 0, 0 on AL == 0 (e.g. missing translation file), -1 if it raised. */
static int loc_load_table(const char *name) {
    volatile unsigned char al = 0;
    __try {
        al = g_fn_load_table(name);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        sr4_log(SR4_LOG_INFO, "loc: load_table(%s) raised exception 0x%08lx",
                name, (unsigned long)GetExceptionCode());
        return -1;
    }
    return al ? 1 : 0;
}

/* ---- engine resource install context (needed by 0x4AB610/0xCBA550) ------- */

static void *loc_ctx_peek(unsigned char *base) {
    return *(void * volatile *)(base + SR4_LOC_RVA_CTX_PTR);
}

/* Reads the loc map element count (map+0x8078); returns -1 if it raised. */
static int loc_read_map_count(unsigned char *base) {
    volatile int c = -1;
    __try {
        c = *(volatile int *)(base + SR4_LOC_RVA_LOC_MAP_COUNT);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return -1;
    }
    return (int)c;
}

/* Opens an engine resource install context with 0xCBBB10(spec). Returns 1 if
 * opened, 0 if a context was already active (not ours to close), -1 if the
 * engine refused or the call raised. */
static int loc_ctx_open(unsigned char *base, const char *spec, int *already) {
    volatile unsigned char al = 0;
    volatile int fault = 0;
    volatile unsigned long code = 0;
    if (already) *already = 0;
    if (loc_ctx_peek(base) != NULL) {
        if (already) *already = 1;
        return 0;
    }
    __try {
        al = g_fn_ctx_open(spec);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        code = GetExceptionCode();
        fault = 1;
    }
    if (fault) {
        sr4_log(SR4_LOG_INFO, "loc: resource_ctx_open(%s) raised exception 0x%08lx",
                spec, (unsigned long)code);
        return -1;
    }
    if (!al) {
        sr4_log(SR4_LOG_INFO, "loc: resource_ctx_open(%s) returned 0", spec);
        return -1;
    }
    return 1;
}

/* Closes an engine resource install context with 0xCBBd90(spec). Returns 1 on
 * AL != 0, 0 on AL == 0, -1 if the call raised. */
static int loc_ctx_close(unsigned char *base, const char *spec) {
    volatile unsigned char al = 0;
    volatile int fault = 0;
    volatile unsigned long code = 0;
    (void)base;
    __try {
        al = g_fn_ctx_close(spec);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        code = GetExceptionCode();
        fault = 1;
    }
    if (fault) {
        sr4_log(SR4_LOG_INFO, "loc: resource_ctx_close(%s) raised exception 0x%08lx",
                spec, (unsigned long)code);
        return -1;
    }
    if (!al) sr4_log(SR4_LOG_INFO, "loc: resource_ctx_close(%s) returned 0", spec);
    return al ? 1 : 0;
}

/* Builds a DLC context spec "localization:<name>" (exact pattern the engine's
 * DLC loc loader 0x4B52C0 formats with "%s:%s" before calling 0xCBBB10). */
static void loc_make_dlc_spec(char *out, size_t cap, const char *name) {
    static const char prefix[] = "localization:";
    size_t n = 0;
    const char *p;
    if (!cap) return;
    for (p = prefix; *p && n + 1 < cap; p++) out[n++] = *p;
    for (p = name; p && *p && n + 1 < cap; p++) out[n++] = *p;
    out[n] = 0;
}

/* Reloads the DLC loc tables (not touched by 0x4B6590) after the base tables
 * were switched, using the engine DLC loader's own open -> load -> close
 * sequence per table. Tables already in the map are left untouched (the caller
 * unregisters them first). Returns the number loaded, or -1 if a load raised. */
static int loc_load_dlc_tables(unsigned char *base) {
    int i, loaded = 0;
    for (i = 0; i < SR4_LOC_DLC_TABLE_COUNT; i++) {
        const char *name = g_loc_dlc_table_names[i];
        char spec[48];
        int already = 0, opened, r, closed;
        loc_make_dlc_spec(spec, sizeof(spec), name);
        opened = loc_ctx_open(base, spec, &already);
        if (opened < 0) {
            sr4_log(SR4_LOG_INFO, "loc: DLC table %s skipped: context %s could not be opened",
                    name, spec);
            continue;
        }
        r = loc_load_table(name);
        if (opened == 1) {
            closed = loc_ctx_close(base, spec);
            if (closed != 1) {
                sr4_log(SR4_LOG_INFO, "loc: DLC table %s: close of context %s returned %d",
                        name, spec, closed);
            }
        }
        if (r < 0) return -1;
        if (r == 1) loaded++;
        else sr4_log(SR4_LOG_INFO, "loc: DLC table %s not available for this language (AL=0)", name);
    }
    return loaded;
}

/* Calls the engine's boot font setup 0x233A00 (rebuilds the font-name registry
 * and font objects that 0x4B6590 just cleared via 0xBF90F0/0x233980). The
 * engine runs it right after init_language (0x4B68A0) at boot. Returns 1 on
 * success, 0 if the call raised an exception. */
static int loc_font_setup(void) {
    volatile int fault = 0;
    __try {
        g_fn_font_setup();
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        fault = 1;
    }
    if (fault) {
        sr4_log(SR4_LOG_INFO, "loc: font setup 0x%x raised an exception", SR4_LOC_RVA_FONT_SETUP);
        return 0;
    }
    sr4_unicode_reset_metrics();
    sr4_native_font_on_font_setup();
    return 1;
}

/* Returns 1 on AL != 0, 0 on AL == 0, -1 if the call raised an exception. */
static int loc_load_code(const char *code) {
    volatile unsigned char al = 0;
    __try {
        al = g_fn_load_code(code);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        sr4_log(SR4_LOG_INFO, "loc: load_language_code(%s) raised exception 0x%08lx",
                code, (unsigned long)GetExceptionCode());
        return -1;
    }
    return al ? 1 : 0;
}

/* Calls 0x4B5960 (reads [0x1826368]) under SEH; returns -2 if it faulted. */
static int loc_read_engine_index(void) {
    volatile int idx = -2;
    __try {
        if (g_fn_engine_index) idx = g_fn_engine_index();
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return -2;
    }
    return (int)idx;
}

/* Returns the CURRENTLY loaded code for current_index: primary source is the
 * engine's own 0x4B5970(); when it yields a whitelisted 2-letter code matching
 * current_index it is used, otherwise fall back to the verified index -> code
 * mapping (0 US, 1 ES, 2 IT, 3 JP, 4 DE, 5 FR, 10 PL, 12 RU). Returns 1 with
 * out[3] filled, 0 when there is no usable current code. */
static int loc_current_engine_code(int current_index, char out[3]) {
    char eng[3];
    volatile int fault = 0;
    const char *p = NULL;
    const char *mapped;
    int idx = -1;

    eng[0] = 0; eng[1] = 0; eng[2] = 0;
    __try {
        if (g_fn_engine_code) p = g_fn_engine_code();
        if (p) {
            eng[0] = loc_upper_ch(p[0]);
            eng[1] = loc_upper_ch(p[1]);
            if (p[2] != 0) { eng[0] = 0; eng[1] = 0; }
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        fault = 1;
    }
    if (!fault && eng[0] && eng[1]) {
        idx = sr4_loc_lang_index_for_code(eng);
        if (idx >= 0 && idx == current_index) {
            out[0] = eng[0];
            out[1] = eng[1];
            out[2] = 0;
            return 1;
        }
        sr4_log(SR4_LOG_INFO,
                "loc: engine_lang_code 0x%x returned %s%s; using index map for current index %d",
                SR4_LOC_RVA_ENGINE_CODE_FN, eng,
                idx < 0 ? " (not whitelisted)" : " (index mismatch)", current_index);
    } else if (fault) {
        sr4_log(SR4_LOG_INFO,
                "loc: engine_lang_code 0x%x raised an exception; using index map for current index %d",
                SR4_LOC_RVA_ENGINE_CODE_FN, current_index);
    }
    mapped = sr4_loc_lang_code_for_index(current_index);
    if (!mapped) return 0;
    out[0] = mapped[0];
    out[1] = mapped[1];
    out[2] = 0;
    return 1;
}

/* Default subtitles flag origin for a given engine language index: the engine
 * auto-enables captions for its own localized languages (index != 0), and the
 * built-in Ukrainian localization ([ui] language=uk, engine index 0) wants
 * them ON too. A later native Subtitles toggle still overrides the origin
 * through sr4_sub_set_hook while [ui] subtitles_en=0. */
static int loc_subtitle_origin_on(int engine_index) {
    return engine_index != 0 || g_sr4_cfg.ui_language == SR4_LANG_UK;
}

/* Updates the hook's remembered engine subtitle origin and reapplies the
 * current [ui] subtitles_en policy through the hook-aware path (never calls
 * 0x3D1E60 directly, so subtitles_en=1 stays forced and a later toggle-off
 * restores this new engine-origin value). */
static void loc_set_subtitle_engine_origin(int engine_on) {
    InterlockedExchange(&g_sub_orig, engine_on ? 1 : 0);
    InterlockedExchange(&g_sub_have_orig, 1);
    sr4_loc_apply_subtitles();
}

/* Post-load steps replicated from 0x4B690F: CONTROL_* pointers, subtitle flag
 * policy, then mark all active text objects dirty (0xCDFCC0). */
static int loc_post_load(unsigned char *base, int engine_index) {
    volatile int ok = 1;

    __try {
        const wchar_t *okay = g_fn_get_or_default("CONTROL_OKAY", L"OK");
        const wchar_t *yes = g_fn_get_or_default("CONTROL_YES", L"Yes");
        const wchar_t *no = g_fn_get_or_default("CONTROL_NO", L"No");
        if (!okay) okay = L"OK";
        if (!yes) yes = L"Yes";
        if (!no) no = L"No";
        *(const wchar_t *volatile *)(base + SR4_LOC_RVA_CONTROL_OKAY) = okay;
        *(const wchar_t *volatile *)(base + SR4_LOC_RVA_CONTROL_YES) = yes;
        *(const wchar_t *volatile *)(base + SR4_LOC_RVA_CONTROL_NO) = no;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        ok = 0;
    }
    if (!ok) {
        sr4_log(SR4_LOG_INFO, "loc: CONTROL_* refresh via 0x%x raised an exception", SR4_LOC_RVA_LOC_GET_DEFAULT);
        return 0;
    }
    /* Subtitles default ON for the built-in Ukrainian localization (the
     * engine only auto-enables them for its own localized languages, index
     * != 0); the native Gameplay Subtitles toggle still turns them off while
     * [ui] subtitles_en=0. */
    loc_set_subtitle_engine_origin(loc_subtitle_origin_on(engine_index));
    /* [ui] language=uk on a same-index us<->uk switch does not reload fonts:
     * patch the already-loaded VF3 fonts before the engine re-measures text. */
    sr4_native_font_on_font_setup();
    __try {
        g_fn_text_refresh_all();
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        sr4_log(SR4_LOG_INFO, "loc: text_refresh_all 0x%x raised an exception", SR4_LOC_RVA_TEXT_REFRESH_ALL);
        ok = 0;
    }
    if (ok) sr4_unicode_reset_metrics();
    if (ok) InterlockedIncrement(&g_ui_epoch);
    return ok;
}

/* Rollback after a failed/partial target load: drop any tables the target
 * loader registered (0..12 partial), reload the old code, rebuild fonts and DLC
 * tables, then re-apply post-load steps. Returns 1 when old tables were
 * restored. */
static int loc_rollback_tables(unsigned char *base, const char *old_code, int old_index) {
    int rb, c0 = -1, c1 = -1, got, font_ok, dlc, already = 0, opened;
    loc_unregister_all_tables(base, &c0, &c1);
    sr4_log(SR4_LOG_INFO, "loc: rollback cleanup: loc map count %d -> %d after unregister", c0, c1);
    opened = loc_ctx_open(base, "main_sr4_game", &already);
    if (opened < 0) {
        sr4_log(SR4_LOG_INFO, "loc: rollback to %s failed: main resource context could not be opened (restart required)",
                old_code);
        return 0;
    }
    rb = loc_load_code(old_code);
    if (opened == 1) loc_ctx_close(base, "main_sr4_game");
    if (rb != 1) {
        sr4_log(SR4_LOG_INFO,
                "loc: rollback to %s failed (AL=%s); engine tables may be incomplete (restart required)",
                old_code, rb < 0 ? "exception" : "0");
        return 0;
    }
    font_ok = loc_font_setup();
    dlc = loc_load_dlc_tables(base);
    got = loc_read_engine_index();
    sr4_log(SR4_LOG_INFO,
            "loc: rollback to %s ok (AL=1 engine index %d expected %d fonts=%s dlc=%d); re-applying post-load steps",
            old_code, got, old_index, font_ok ? "ok" : "FAILED", dlc);
    loc_post_load(base, old_index);
    return 1;
}

int sr4_loc_switch_engine_language(const char *target_code, int target_index) {
    unsigned char *base;
    char code[3];
    char old_code[3];
    int index, ok = 0;
    int current_index = -1, reloaded = 0;
    const char *log_old = "?";
    DWORD tid, start;

    code[0] = 0; code[1] = 0; code[2] = 0;
    if (target_code && target_code[0] && target_code[1] && !target_code[2]) {
        code[0] = loc_upper_ch(target_code[0]);
        code[1] = loc_upper_ch(target_code[1]);
    }
    index = sr4_loc_lang_index_for_code(code);
    if (index < 0 || index != target_index) {
        loc_set_last_switch(0, code, target_index);
        sr4_log(SR4_LOG_INFO, "loc: switch refused: invalid target code '%s' index %d%s",
                code[0] ? code : "(null)", target_index,
                (index >= 0 && index != target_index) ? " (code/index mismatch)" : "");
        return 0;
    }
    base = (unsigned char *)InterlockedCompareExchangePointer(&g_loc_base, NULL, NULL);
    if (!base) {
        loc_set_last_switch(0, code, target_index);
        sr4_log(SR4_LOG_INFO, "loc: switch %s(%d) unavailable: game module not attached", code, target_index);
        return 0;
    }
    if (!loc_validate_switch(base)) {
        loc_set_last_switch(0, code, target_index);
        sr4_log(SR4_LOG_INFO, "loc: switch %s(%d) failed: live switch APIs unavailable (validation failed)",
                code, target_index);
        return 0;
    }
    if (InterlockedCompareExchange(&g_switch_busy, 1, 0) != 0) {
        sr4_log(SR4_LOG_INFO, "loc: switch %s(%d) refused: another switch is in progress (reentrant)",
                code, target_index);
        return 0;
    }
    tid = GetCurrentThreadId();
    start = GetTickCount();

    if (*(volatile unsigned char *)(base + SR4_LOC_RVA_INIT_FLAG) != 1) {
        sr4_log(SR4_LOG_INFO, "loc: switch %s(%d) refused: loc init flag [0x%x]=%u (engine not initialized)",
                code, target_index, SR4_LOC_RVA_INIT_FLAG,
                (unsigned)*(volatile unsigned char *)(base + SR4_LOC_RVA_INIT_FLAG));
        goto done;
    }

    /* Capture the boot auto-detected index before the first live switch can
     * overwrite [0x1826368]. */
    if (InterlockedCompareExchange(&g_ever_switched, 0, 0) == 0) {
        loc_capture_boot_index_from(base);
    }
    current_index = *(volatile int *)(base + SR4_LOC_RVA_LANG_INDEX);

    if (current_index == target_index && current_index != -1) {
        /* Same engine language (e.g. us <-> uk): no unregister/reload; still
         * refresh controls, subtitle policy and active text. */
        const char *mapped = sr4_loc_lang_code_for_index(current_index);
        if (loc_current_engine_code(current_index, old_code)) {
            log_old = old_code;
        } else {
            old_code[0] = code[0]; old_code[1] = code[1]; old_code[2] = 0;
            log_old = mapped ? mapped : code;
        }
        if (loc_post_load(base, target_index)) {
            ok = 1;
        } else {
            sr4_log(SR4_LOG_INFO, "loc: post-load refresh failed on same-index switch %s(%d)",
                    code, target_index);
        }
        InterlockedExchange(&g_ever_switched, 1);
        goto done;
    }

    if (!loc_current_engine_code(current_index, old_code)) {
        sr4_log(SR4_LOG_INFO, "loc: switch %s(%d) refused: current engine index %d has no whitelisted code",
                code, target_index, current_index);
        goto done;
    }
    log_old = old_code;

    {
        int c0 = -1, c1 = -1;
        int unreg = loc_unregister_all_tables(base, &c0, &c1);
        if (unreg < 0) {
            sr4_log(SR4_LOG_INFO, "loc: unregister loc tables (%s) raised an exception; aborting switch",
                    old_code);
            goto done;
        }
        sr4_log(SR4_LOG_INFO,
                "loc: unregistered %d loc table keys for code %s (loc map count %d -> %d; resource context %s)",
                unreg, old_code, c0, c1, loc_ctx_peek(base) ? "active" : "none");
    }
    InterlockedExchange(&g_ever_switched, 1);

    {
        int loaded, already = 0, opened;
        opened = loc_ctx_open(base, "main_sr4_game", &already);
        if (opened < 0) {
            sr4_log(SR4_LOG_INFO,
                    "loc: main resource context could not be opened for %s; tables (%s) were unregistered, rolling back",
                    code, old_code);
            loc_rollback_tables(base, old_code, current_index);
            goto done;
        }
        sr4_log(SR4_LOG_INFO, "loc: resource install context %s before load_language_code(%s)",
                already ? "was already active (left open)" : "opened (main_sr4_game)", code);
        loaded = loc_load_code(code);
        if (opened == 1) {
            int closed = loc_ctx_close(base, "main_sr4_game");
            if (closed != 1) {
                sr4_log(SR4_LOG_INFO, "loc: close of main resource context returned %d", closed);
            }
        }
        if (loaded != 1) {
            sr4_log(SR4_LOG_INFO,
                    "loc: load_language_code(%s) failed (AL=%s); tables (%s) were unregistered, rolling back",
                    code, loaded < 0 ? "exception" : "0", old_code);
            loc_rollback_tables(base, old_code, current_index);
            goto done;
        }
        reloaded = 1;
        sr4_log(SR4_LOG_INFO, "loc: after load_language_code(%s): loc map count %d (expected 12 base tables)",
                code, loc_read_map_count(base));
        if (!loc_font_setup()) {
            sr4_log(SR4_LOG_INFO, "loc: post-load font setup failed after loading %s (%d); rolling back",
                    code, target_index);
            loc_rollback_tables(base, old_code, current_index);
            goto done;
        }
        {
            int dlc = loc_load_dlc_tables(base);
            if (dlc < 0) {
                sr4_log(SR4_LOG_INFO,
                        "loc: DLC loc table reload raised after loading %s (%d); rolling back to %s",
                        code, target_index, old_code);
                loc_rollback_tables(base, old_code, current_index);
                goto done;
            }
            sr4_log(SR4_LOG_INFO, "loc: reloaded %d/%d DLC loc table(s) for %s",
                    dlc, SR4_LOC_DLC_TABLE_COUNT, code);
        }
        {
            int got = loc_read_engine_index();
            if (got != target_index) {
                sr4_log(SR4_LOG_INFO,
                        "loc: engine index verify mismatch after load %s: got %d expected %d",
                        code, got, target_index);
                loc_post_load(base, target_index);
                goto done;
            }
        }
        if (!loc_post_load(base, target_index)) {
            sr4_log(SR4_LOG_INFO, "loc: post-load refresh failed after loading %s (%d)", code, target_index);
            goto done;
        }
        ok = 1;
    }

done:
    if (ok) {
        loc_set_last_switch(1, code, target_index);
        sr4_log(SR4_LOG_INFO, "loc: live switch ok tid=%lu old=%s(%d) new=%s(%d) reload=%d elapsed=%lums",
                (unsigned long)tid, log_old, current_index, code, target_index, reloaded,
                (unsigned long)(GetTickCount() - start));
    } else {
        loc_set_last_switch(0, code, target_index);
        sr4_log(SR4_LOG_INFO,
                "loc: live switch FAILED tid=%lu current=%s(%d) target=%s(%d) elapsed=%lums (restart required for native menus)",
                (unsigned long)tid, log_old, current_index, code, target_index,
                (unsigned long)(GetTickCount() - start));
    }
    InterlockedExchange(&g_switch_busy, 0);
    return ok;
}

/* ---- r131 selftest hooks -------------------------------------------------- */

#ifdef SR4_SELFTEST
void sr4_loc_test_set_boot_auto(int is_auto, int cached_index) {
    InterlockedExchange(&g_boot_auto, is_auto ? 1 : 0);
    InterlockedExchange(&g_boot_auto_index, (LONG)cached_index);
    InterlockedExchange(&g_ever_switched, 0);
}

void sr4_loc_test_reset_boot_auto(void) {
    InterlockedExchange(&g_boot_auto, 0);
    InterlockedExchange(&g_boot_auto_index, -1);
    InterlockedExchange(&g_ever_switched, 0);
}

int sr4_loc_test_whitelist_index(int idx) {
    return loc_whitelist_clamp(idx);
}

void sr4_loc_test_set_last_switch(int ok, const char *code, int index) {
    loc_set_last_switch(ok, code, index);
}
#endif

int sr4_loc_engine_lang_index(void) {
    void *base;
#ifdef SR4_SELFTEST
    if (g_test_lang_index != -2) return g_test_lang_index;
#endif
    base = InterlockedCompareExchangePointer(&g_loc_base, NULL, NULL);
    if (!base) return -1;
    {
        int idx = *(volatile int *)((unsigned char *)base + SR4_LOC_RVA_LANG_INDEX);
        if (idx < -1 || idx > 64) return -1;
        if (loc_valid_whitelist_index(idx)) {
            if (InterlockedCompareExchange(&g_boot_auto, 0, 0) &&
                InterlockedCompareExchange(&g_boot_auto_index, -1, -1) == -1) {
                InterlockedExchange(&g_boot_auto_index, (LONG)idx);
            }
        }
        return idx;
    }
}

#ifdef SR4_SELFTEST
void sr4_loc_test_set_engine_lang_index(int idx) {
    g_test_lang_index = idx;
}

void sr4_loc_test_set_ui_epoch(int epoch) {
    InterlockedExchange(&g_ui_epoch, (LONG)epoch);
}
#endif

int sr4_loc_ui_epoch(void) {
    return (int)InterlockedCompareExchange(&g_ui_epoch, 0, 0);
}

static const wchar_t *__fastcall sr4_loc_get_hook(unsigned int hash) {
    /* Capture the boot auto-detected engine index on the first lookup after
     * engine language init (before any live switch can overwrite it). */
    if (InterlockedCompareExchange(&g_boot_auto, 0, 0) &&
        InterlockedCompareExchange(&g_boot_auto_index, -1, -1) == -1) {
        loc_capture_boot_index_from((unsigned char *)InterlockedCompareExchangePointer(&g_loc_base, NULL, NULL));
    }
    /* ui_language/subtitles_en are written by sr4_config_set (same UI thread
     * that resolves text tags); read them once per lookup. */
    if (g_sr4_cfg.subtitles_en) {
        const wchar_t *en = sr4_loc_lookup_sub(hash);
        if (en) return en;
    }
    if (g_sr4_cfg.ui_language == SR4_LANG_UK) {
        const wchar_t *uk = sr4_loc_lookup_uk(hash);
        if (uk) {
            /* Ensure the patched fonts' atlases are uploaded even if the
             * overlay Present hook is unavailable (fast no-op once done). */
            sr4_native_font_present();
            return uk;
        }
    }
    return g_loc_tramp(hash);
}

static void __fastcall sr4_sub_set_hook(unsigned char cl) {
    cl = cl ? 1 : 0;
    /* Track what the engine itself wants so a live switch-off of our toggle
     * restores the native Subtitles option value. */
    InterlockedExchange(&g_sub_orig, (LONG)cl);
    InterlockedExchange(&g_sub_have_orig, 1);
    if (g_sr4_cfg.subtitles_en) {
        g_sub_tramp(1);
        return;
    }
    g_sub_tramp(cl);
}

int sr4_loc_apply_subtitles(void) {
    int orig;
    if (!g_sub_active || !g_sub_tramp) return 0;
    if (!InterlockedCompareExchange(&g_sub_have_orig, 0, 0)) {
        /* No engine setter call observed yet: start from the native flag byte
         * (or the built-in Ukrainian default ON) and remember it as origin. */
        orig = (g_sub_base && g_sub_base[SR4_LOC_RVA_SUB_FLAG]) ? 1 : 0;
        if (loc_subtitle_origin_on(0)) orig = 1;
        InterlockedExchange(&g_sub_orig, (LONG)orig);
        InterlockedExchange(&g_sub_have_orig, 1);
    } else {
        orig = (int)InterlockedCompareExchange(&g_sub_orig, 0, 0);
    }
    if (g_sr4_cfg.subtitles_en) {
        g_sub_tramp(1);
    } else {
        g_sub_tramp((unsigned char)(orig ? 1 : 0));
    }
    return 1;
}

#ifdef SR4_SELFTEST
static unsigned char g_test_sub_flag = 0;
static int g_test_sub_calls = 0;

static void __fastcall loc_test_sub_tramp(unsigned char cl) {
    g_test_sub_flag = cl ? 1 : 0;
    g_test_sub_calls++;
}

void sr4_loc_test_sub_begin(void) {
    g_sub_active = 1;
    g_sub_base = NULL;
    g_sub_tramp = loc_test_sub_tramp;
    g_test_sub_flag = 0;
    g_test_sub_calls = 0;
    InterlockedExchange(&g_sub_orig, 0);
    InterlockedExchange(&g_sub_have_orig, 0);
}

void sr4_loc_test_sub_end(void) {
    g_sub_active = 0;
    g_sub_base = NULL;
    g_sub_tramp = NULL;
    InterlockedExchange(&g_sub_orig, 0);
    InterlockedExchange(&g_sub_have_orig, 0);
}

int sr4_loc_test_sub_flag(void) { return (int)g_test_sub_flag; }
int sr4_loc_test_sub_calls(void) { return g_test_sub_calls; }
void sr4_loc_test_sub_engine_set(unsigned char cl) { sr4_sub_set_hook(cl); }
int sr4_loc_test_sub_origin_on(int engine_index) { return loc_subtitle_origin_on(engine_index); }
void sr4_loc_test_sub_set_origin(int engine_index) {
    loc_set_subtitle_engine_origin(loc_subtitle_origin_on(engine_index));
}
#endif

/* Allocates one RWX page within rel32 range of `target`. */
static unsigned char *loc_alloc_near(const void *target, size_t size) {
    SYSTEM_INFO si;
    uintptr_t gran;
    uintptr_t base;
    uintptr_t step;
    GetSystemInfo(&si);
    gran = si.dwAllocationGranularity ? (uintptr_t)si.dwAllocationGranularity : 0x10000u;
    base = (uintptr_t)target & ~(gran - 1);
    for (step = gran; step < 0x60000000u; step += gran) {
        if (base + step > base) {
            void *p = VirtualAlloc((void *)(base + step), size, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
            if (p) return (unsigned char *)p;
        }
        if (base > step) {
            void *p = VirtualAlloc((void *)(base - step), size, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
            if (p) return (unsigned char *)p;
        }
    }
    return NULL;
}

/* Writes `mov rax, imm64(addr); jmp rax` (12 bytes) into dst. */
static void loc_emit_abs_jmp(unsigned char *dst, const void *addr) {
    uintptr_t p = (uintptr_t)addr;
    dst[0] = 0x48; dst[1] = 0xB8;
    memcpy(dst + 2, &p, sizeof(p));
    dst[10] = 0xFF; dst[11] = 0xE0;
}

/* Pre-seeds the engine language index before the game's language init. */
static void loc_preseed_engine_language(unsigned char *base) {
    volatile int *slot = (volatile int *)(base + SR4_LOC_RVA_LANG_INDEX);
    int before, after, want;
    want = sr4_lang_engine_index(g_sr4_cfg.ui_language);
    before = *slot;
    if (want < 0) {
        InterlockedExchange(&g_boot_auto, 1);
        InterlockedExchange(&g_boot_auto_index, -1);
        sr4_log(SR4_LOG_INFO, "loc: language=auto -> engine language left to the game (initial index %d; boot index will be cached)", before);
        return;
    }
    InterlockedExchange(&g_boot_auto, 0);
    InterlockedExchange(&g_boot_auto_index, -1);
    *slot = want;
    after = *slot;
    sr4_log(SR4_LOG_INFO, "loc: language=%s -> engine language index pre-set %d -> %d (%s)",
            sr4_config_language_name(g_sr4_cfg.ui_language), before, after,
            after == want ? "ok" : "WRITE FAILED");
}

/* Hooks the engine subtitles flag setter (0x3D1E60). */
static int loc_install_sub_hook(unsigned char *base) {
    unsigned char *target = base + SR4_LOC_RVA_SUB_SET;
    unsigned char *mem, *stub, *tramp;
    DWORD old_prot = 0, tmp_prot = 0;
    int32_t disp = 0, want_disp, t32;
    intptr_t delta, td;
    int32_t rel;

    want_disp = (int32_t)((int64_t)SR4_LOC_RVA_SUB_FLAG - (int64_t)(SR4_LOC_RVA_SUB_SET + 6));
    memcpy(&disp, target + 2, 4);
    if (target[0] != 0x88 || target[1] != 0x0D || target[6] != 0xC3 || disp != want_disp) {
        sr4_log(SR4_LOG_INFO, "loc: subtitles setter prologue mismatch at rva 0x%x; subtitles_en force disabled",
                SR4_LOC_RVA_SUB_SET);
        return 0;
    }
    mem = loc_alloc_near(target, 4096);
    if (!mem) {
        sr4_log(SR4_LOG_INFO, "loc: no memory near subtitles setter; subtitles_en force disabled");
        return 0;
    }
    stub = mem;        /* 32 bytes */
    tramp = mem + 64;  /* 32 bytes */
    loc_emit_abs_jmp(stub, (const void *)&sr4_sub_set_hook);

    /* tramp: mov byte ptr [rip+disp], cl ; ret  (disp re-based on tramp) */
    td = (intptr_t)(base + SR4_LOC_RVA_SUB_FLAG) - (intptr_t)(tramp + 6);
    if (td < INT32_MIN || td > INT32_MAX) {
        sr4_log(SR4_LOG_INFO, "loc: subtitles trampoline out of rel32 range; subtitles_en force disabled");
        VirtualFree(mem, 0, MEM_RELEASE);
        return 0;
    }
    t32 = (int32_t)td;
    tramp[0] = 0x88; tramp[1] = 0x0D;
    memcpy(tramp + 2, &t32, 4);
    tramp[6] = 0xC3;

    delta = (intptr_t)stub - (intptr_t)(target + 5);
    if (delta > 0x7FFFFFFFLL || delta < -0x80000000LL) {
        sr4_log(SR4_LOG_INFO, "loc: subtitles stub out of rel32 range; subtitles_en force disabled");
        VirtualFree(mem, 0, MEM_RELEASE);
        return 0;
    }
    rel = (int32_t)delta;
    g_sub_tramp = (Sr4SubSetFn)(void *)tramp;
    FlushInstructionCache(GetCurrentProcess(), mem, 128);

    if (!VirtualProtect(target, 7, PAGE_EXECUTE_READWRITE, &old_prot)) {
        sr4_log(SR4_LOG_INFO, "loc: VirtualProtect(subtitles setter) failed (err %lu); subtitles_en force disabled",
                (unsigned long)GetLastError());
        g_sub_tramp = NULL;
        VirtualFree(mem, 0, MEM_RELEASE);
        return 0;
    }
    target[0] = 0xE9;
    memcpy(target + 1, &rel, 4);
    target[5] = 0x90;
    target[6] = 0x90;
    VirtualProtect(target, 7, old_prot, &tmp_prot);
    FlushInstructionCache(GetCurrentProcess(), target, 7);

    g_sub_active = 1;
    g_sub_base = base;
    sr4_log(SR4_LOG_INFO, "loc: subtitles flag setter hooked at rva 0x%x (flag 0x%x; [ui] subtitles_en forces it on)",
            SR4_LOC_RVA_SUB_SET, SR4_LOC_RVA_SUB_FLAG);
    return 1;
}

/* Hooks the HUD subtitle funnel (0x3D18F0) with a 5-byte rel32 detour.
 * Fail closed on any prologue mismatch/allocation/rel32 failure. */
static int loc_install_caption_hook(unsigned char *base) {
    unsigned char *target = base + SR4_LOC_RVA_HUD_SUBTITLE;
    unsigned char *mem, *stub, *tramp;
    DWORD old_prot = 0, tmp_prot = 0;
    intptr_t delta;
    int32_t rel;
    const size_t n = sizeof(g_cap_prologue);

    if (memcmp(target, g_cap_prologue, n) != 0) {
        sr4_log(SR4_LOG_INFO, "caption: prologue mismatch at rva 0x%x; caption translation disabled",
                SR4_LOC_RVA_HUD_SUBTITLE);
        return 0;
    }
    mem = loc_alloc_near(target, 4096);
    if (!mem) {
        sr4_log(SR4_LOG_INFO, "caption: no memory within rel32 range of rva 0x%x; caption translation disabled",
                SR4_LOC_RVA_HUD_SUBTITLE);
        return 0;
    }
    stub = mem;        /* 32 bytes */
    tramp = mem + 64;  /* 32 bytes: original 5 prologue bytes + abs jmp target+5 */
    loc_emit_abs_jmp(stub, (const void *)&sr4_caption_hook);

    memcpy(tramp, g_cap_prologue, n);
    loc_emit_abs_jmp(tramp + n, (const void *)(target + n));

    delta = (intptr_t)stub - (intptr_t)(target + 5);
    if (delta > 0x7FFFFFFFLL || delta < -0x80000000LL) {
        sr4_log(SR4_LOG_INFO, "caption: stub out of rel32 range; caption translation disabled");
        VirtualFree(mem, 0, MEM_RELEASE);
        return 0;
    }
    rel = (int32_t)delta;
    g_cap_tramp = (Sr4HudSubtitleFn)(void *)tramp;
    FlushInstructionCache(GetCurrentProcess(), mem, 128);

    if (!VirtualProtect(target, n, PAGE_EXECUTE_READWRITE, &old_prot)) {
        sr4_log(SR4_LOG_INFO, "caption: VirtualProtect(subtitle funnel) failed (err %lu); caption translation disabled",
                (unsigned long)GetLastError());
        g_cap_tramp = NULL;
        VirtualFree(mem, 0, MEM_RELEASE);
        return 0;
    }
    target[0] = 0xE9;
    memcpy(target + 1, &rel, sizeof(rel));
    VirtualProtect(target, n, old_prot, &tmp_prot);
    FlushInstructionCache(GetCurrentProcess(), target, n);

    g_cap_active = 1;
    sr4_log(SR4_LOG_INFO,
            "caption: HUD subtitle funnel hooked at rva 0x%x (stub %p, tramp %p; %d reverse EN->UK entries, %u EN units, max %u wchars)",
            SR4_LOC_RVA_HUD_SUBTITLE, (void *)stub, (void *)tramp,
            g_sr4_loc_rev_count, g_sr4_loc_rev_en_units, g_sr4_loc_rev_max_wchars);
    return 1;
}

int sr4_loc_install(void) {
    unsigned char *base;
    unsigned char *target;
    unsigned char *mem;
    unsigned char *stub;
    unsigned char *tramp;
    DWORD old_prot = 0;
    intptr_t delta;
    int32_t rel;

    if (g_loc_active) return 1;
    base = (unsigned char *)GetModuleHandleW(NULL);
    if (!base) return 0;
    InterlockedExchangePointer(&g_loc_base, (void *)base);

    /* r131: validate the live switch APIs early (before the subtitle setter
     * below is detoured); fail closed and log once on any mismatch. */
    loc_validate_switch(base);

    /* Must run before the exe's language init (statically imported DLL). */
    loc_preseed_engine_language(base);

    target = base + SR4_LOC_RVA_GET;
    if (memcmp(target, g_loc_prologue, sizeof(g_loc_prologue)) != 0) {
        sr4_log(SR4_LOG_INFO, "loc: prologue mismatch at rva 0x%x; localization hooks disabled", SR4_LOC_RVA_GET);
        return 0;
    }
    mem = loc_alloc_near(target, 4096);
    if (!mem) {
        sr4_log(SR4_LOG_INFO, "loc: no memory within rel32 range of rva 0x%x; localization hooks disabled", SR4_LOC_RVA_GET);
        return 0;
    }
    stub = mem;          /* 32 bytes */
    tramp = mem + 64;    /* 32 bytes */
    loc_emit_abs_jmp(stub, (const void *)&sr4_loc_get_hook);

    /* tramp: original 6 prologue bytes; mov rax, imm64(target+6); jmp rax */
    memcpy(tramp, g_loc_prologue, sizeof(g_loc_prologue));
    loc_emit_abs_jmp(tramp + 6, (const void *)(target + 6));

    delta = (intptr_t)stub - (intptr_t)(target + 5);
    if (delta > 0x7FFFFFFFLL || delta < -0x80000000LL) {
        sr4_log(SR4_LOG_INFO, "loc: stub out of rel32 range; localization hooks disabled");
        VirtualFree(mem, 0, MEM_RELEASE);
        return 0;
    }
    rel = (int32_t)delta;
    g_loc_tramp = (Sr4LocGetFn)(void *)tramp;
    FlushInstructionCache(GetCurrentProcess(), mem, 128);

    if (!VirtualProtect(target, sizeof(g_loc_prologue), PAGE_EXECUTE_READWRITE, &old_prot)) {
        sr4_log(SR4_LOG_INFO, "loc: VirtualProtect failed (err %lu); localization hooks disabled", (unsigned long)GetLastError());
        g_loc_tramp = NULL;
        VirtualFree(mem, 0, MEM_RELEASE);
        return 0;
    }
    target[0] = 0xE9;
    memcpy(target + 1, &rel, sizeof(rel));
    target[5] = 0x90;
    VirtualProtect(target, sizeof(g_loc_prologue), old_prot, &old_prot);
    FlushInstructionCache(GetCurrentProcess(), target, sizeof(g_loc_prologue));

    g_loc_active = 1;
    sr4_log(SR4_LOG_INFO,
            "loc: loc_get hook active at rva 0x%x (stub %p, tramp %p; %d Ukrainian tags, %d English subtitle entries)",
            SR4_LOC_RVA_GET, (void *)stub, (void *)tramp, g_sr4_loc_hash_count, g_sr4_sub_hash_count);
    loc_install_sub_hook(base);
    /* r135: translate raw English audio captions in uk mode at the single HUD
     * subtitle funnel; fail closed. */
    (void)loc_install_caption_hook(base);
    /* In-memory VF3 font patch + atlas upload for [ui] language=uk (fail
     * closed; hooks only the build-locked loader before engine boot). */
    (void)sr4_native_font_install();
    return 1;
}
