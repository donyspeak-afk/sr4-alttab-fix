/*
 * sr4_eos_social.c - EOS Presence / PresenceModification / Friends / UserInfo /
 * UI / Achievements handlers backed by the Steam layer (sr4_steam.c).
 *
 * Design notes (verified against sr4_hv.exe disassembly):
 *   - Presence_Info follows the SDK 1.15 layout the game consumes:
 *       +0x00 ApiVersion, +0x04 Status (nonzero = online), +0x08 UserId,
 *       +0x10 ProductId, +0x30 RecordsCount, +0x38 Records ptr;
 *       DataRecord stride 0x18: {ApiVersion@0, Key@8, Value@0x10}.
 *   - Friends_GetStatus returns 3 (EOS_EFriendsStatus::Friends) for entries in
 *     the Steam friends snapshot; the game compares eax == 3.
 *   - UserInfo_CopyUserInfo returns 14 for a valid non-self identity whose name
 *     is not cached yet; the game then issues QueryUserInfo and calls
 *     CopyUserInfo again from the completion delegate.  Self always succeeds
 *     (callers 0x99CAB0 / 0x99CB50 need the local player's name).
 *   - Every asynchronous completion is queued via sr4_cb_push() and delivered
 *     from EOS_Platform_Tick; no delegate runs inside these entry points.
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <string.h>
#include <stdio.h>

#include "sr4_eos_internal.h"
#include "sr4_log.h"

/* ------------------------------------------------------------------ helpers */

static int s_ptr_in_pool(const void *p, const void *base, size_t count, size_t elem) {
    uintptr_t b = (uintptr_t)base, q = (uintptr_t)p;
    if (!p || q < b) return 0;
    if ((q - b) % elem != 0) return 0;
    return (q - b) / elem < count;
}

static SRWLOCK g_social_lock = SRWLOCK_INIT;

/* ------------------------------------------------------------------ presence modifications */

#define SR4_PMOD_MAX 16

typedef struct Sr4PMod {
    int used;
    int has_joinable;
    int joinable;
} Sr4PMod;

static Sr4PMod g_pmods[SR4_PMOD_MAX];
static int g_self_joinable = 0;

static Sr4PMod *pmod_from_handle(const void *h) {
    Sr4PMod *m;
    if (!s_ptr_in_pool(h, g_pmods, SR4_PMOD_MAX, sizeof(Sr4PMod))) return NULL;
    m = (Sr4PMod *)(uintptr_t)h;
    return m->used ? m : NULL;
}

static Sr4PMod *pmod_alloc_locked(void) {
    int i;
    for (i = 0; i < SR4_PMOD_MAX; i++) {
        if (!g_pmods[i].used) {
            memset(&g_pmods[i], 0, sizeof(g_pmods[i]));
            g_pmods[i].used = 1;
            return &g_pmods[i];
        }
    }
    memset(&g_pmods[0], 0, sizeof(g_pmods[0]));
    g_pmods[0].used = 1;
    return &g_pmods[0];
}

sr4_u64 sh_EOS_Presence_CreatePresenceModification(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                                    sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    const void *opts = (const void *)(uintptr_t)a2;
    Sr4PMod **out = (Sr4PMod **)(uintptr_t)a3;
    Sr4PMod *m;
    (void)a1; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (out) *out = NULL;
    if (!opts || !out) return SR4_EOS_EINVAL;
    AcquireSRWLockExclusive(&g_social_lock);
    m = pmod_alloc_locked();
    ReleaseSRWLockExclusive(&g_social_lock);
    *out = m;
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_PresenceModification_SetData(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                            sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    Sr4PMod *m = pmod_from_handle((const void *)(uintptr_t)a1);
    const void *opts = (const void *)(uintptr_t)a2;
    uint32_t count, i;
    const unsigned char *recs;
    (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!m || !opts) return SR4_EOS_EINVAL;
    count = sr4_rd32(opts, 4);
    if (count > 32) count = 32;
    recs = (const unsigned char *)(uintptr_t)sr4_rd64(opts, 8);
    AcquireSRWLockExclusive(&g_social_lock);
    if (m->used && recs) {
        for (i = 0; i < count; i++) {
            const unsigned char *rec = recs + (size_t)i * 0x18;
            const char *key = (const char *)(uintptr_t)sr4_rd64(rec, 8);
            const char *val = (const char *)(uintptr_t)sr4_rd64(rec, 0x10);
            if (key && _stricmp(key, "joinable") == 0) {
                m->has_joinable = 1;
                m->joinable = (val && val[0] && strcmp(val, "0") != 0) ? 1 : 0;
            }
        }
    }
    ReleaseSRWLockExclusive(&g_social_lock);
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_PresenceModification_DeleteData(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                               sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    Sr4PMod *m = pmod_from_handle((const void *)(uintptr_t)a1);
    const void *opts = (const void *)(uintptr_t)a2;
    uint32_t count, i;
    const unsigned char *recs;
    (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!m || !opts) return SR4_EOS_EINVAL;
    count = sr4_rd32(opts, 4);
    if (count > 32) count = 32;
    recs = (const unsigned char *)(uintptr_t)sr4_rd64(opts, 8);
    AcquireSRWLockExclusive(&g_social_lock);
    if (m->used && recs) {
        for (i = 0; i < count; i++) {
            const unsigned char *rec = recs + (size_t)i * 0x10;
            const char *key = (const char *)(uintptr_t)sr4_rd64(rec, 8);
            if (key && _stricmp(key, "joinable") == 0) {
                m->has_joinable = 1;
                m->joinable = 0;
            }
        }
    }
    ReleaseSRWLockExclusive(&g_social_lock);
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_PresenceModification_Release(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                            sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    Sr4PMod *m = pmod_from_handle((const void *)(uintptr_t)a1);
    (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (m) {
        AcquireSRWLockExclusive(&g_social_lock);
        m->used = 0;
        ReleaseSRWLockExclusive(&g_social_lock);
    }
    return 0;
}

sr4_u64 sh_EOS_Presence_SetPresence(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                    sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    const void *opts = (const void *)(uintptr_t)a2;
    Sr4PMod *m = NULL;
    unsigned char info[0x18];
    void *local = NULL;
    int rc = SR4_EOS_OK;
    (void)a1; (void)a5; (void)a6; (void)a7; (void)a8;
    if (opts) {
        m = pmod_from_handle((const void *)(uintptr_t)sr4_rd64(opts, 0x10));
        local = (void *)(uintptr_t)sr4_rd64(opts, 8);
    }
    if (!opts || !m) {
        rc = SR4_EOS_EINVAL;
    } else {
        AcquireSRWLockExclusive(&g_social_lock);
        if (m->used && m->has_joinable) {
            if (g_self_joinable != m->joinable) {
                sr4_log(SR4_LOG_DEBUG, "eos presence: local joinable=%d", m->joinable);
            }
            g_self_joinable = m->joinable;
        }
        ReleaseSRWLockExclusive(&g_social_lock);
    }
    if (!sr4_ident_is_valid(local, SR4_ID_EPIC)) local = sr4_ident_local_epic();
    memset(info, 0, sizeof(info));
    sr4_wr32(info, 0, (uint32_t)rc);
    sr4_wr64(info, 8, a3);                                 /* ClientData verbatim */
    sr4_wr64(info, 0x10, (uint64_t)(uintptr_t)local);
    if (a4) sr4_cb_push((Sr4CbFn)(uintptr_t)a4, info, 0x18);
    return SR4_EOS_OK;
}

/* ---- notification registrations (presence-changed / display-settings) ---- */

#define SR4_NTF_SLOTS 4

typedef struct Sr4NotifySlot {
    int reg;
    int in_use;
    void *cd;
    void *cb;
} Sr4NotifySlot;

static Sr4NotifySlot g_pres_ntf[SR4_NTF_SLOTS];
static Sr4NotifySlot g_ui_ntf[SR4_NTF_SLOTS];

static void *notify_register(Sr4NotifySlot *slots, void *cd, void *cb) {
    int i;
    void *id = NULL;
    AcquireSRWLockExclusive(&g_social_lock);
    for (i = 0; i < SR4_NTF_SLOTS; i++) {
        if (!slots[i].in_use) {
            slots[i].in_use = 1;
            slots[i].reg = 1;
            slots[i].cd = cd;
            slots[i].cb = cb;
            id = &slots[i].reg;
            break;
        }
    }
    if (!id) {
        /* Re-registration after Platform re-init: reuse slot 0. */
        slots[0].in_use = 1;
        slots[0].reg = 1;
        slots[0].cd = cd;
        slots[0].cb = cb;
        id = &slots[0].reg;
    }
    ReleaseSRWLockExclusive(&g_social_lock);
    return id;
}

sr4_u64 sh_EOS_Presence_AddNotifyOnPresenceChanged(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                                   sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a5; (void)a6; (void)a7; (void)a8;
    /* The handler (0x99B920) only stringifies [info+0x10]; the shim keeps the
     * registration but never has to synthesise change events. */
    return (sr4_u64)(uintptr_t)notify_register(g_pres_ntf, (void *)(uintptr_t)a3, (void *)(uintptr_t)a4);
}

sr4_u64 sh_EOS_UI_AddNotifyDisplaySettingsUpdated(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                                  sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a5; (void)a6; (void)a7; (void)a8;
    return (sr4_u64)(uintptr_t)notify_register(g_ui_ntf, (void *)(uintptr_t)a3, (void *)(uintptr_t)a4);
}

/* ------------------------------------------------------------------ presence queries */

/* Game-visible EOS_Presence_Info (SDK 1.15 layout, offsets verified in 0x97BDE0). */
typedef struct Sr4PresDataRec {
    uint32_t api;          /* +0x00 */
    uint32_t pad;
    const char *key;       /* +0x08 */
    const char *value;     /* +0x10 */
} Sr4PresDataRec;          /* size 0x18 */

typedef struct Sr4PresenceInfo {
    int32_t api;                       /* +0x00 */
    int32_t status;                    /* +0x04 (nonzero = online) */
    void *user_id;                     /* +0x08 EOS_EpicAccountId */
    const char *product_id;            /* +0x10 */
    const char *product_version;       /* +0x18 */
    const char *platform;              /* +0x20 */
    const char *rich_text;             /* +0x28 */
    int32_t records_count;             /* +0x30 */
    uint32_t pad34;                    /* +0x34 */
    const Sr4PresDataRec *records;     /* +0x38 */
    const char *product_name;          /* +0x40 */
} Sr4PresenceInfo;                     /* size 0x48 */

#define SR4_PRES_RING 4
static Sr4PresenceInfo g_pres_ring[SR4_PRES_RING];
static Sr4PresDataRec g_pres_rec_ring[SR4_PRES_RING];
static int g_pres_next = 0;

sr4_u64 sh_EOS_Presence_HasPresence(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                    sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    const void *opts = (const void *)(uintptr_t)a2;
    void *target;
    void *local_epic;
    uint64_t sid;
    Sr4Friend fr;
    (void)a1; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!opts) return 0;
    target = (void *)(uintptr_t)sr4_rd64(opts, 0x10);
    if (!sr4_ident_is_valid(target, SR4_ID_EPIC)) return 0;
    local_epic = sr4_ident_local_epic();
    if (local_epic && target == local_epic) return 1;
    sid = sr4_ident_steamid(target);
    if (!sid) return 0;
    if (sr4_steam_friend_get_by_id(sid, &fr)) return 1;
    if (sr4_eos_p2p_known(sid)) return 1;
    return 0;
}

sr4_u64 sh_EOS_Presence_CopyPresence(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                     sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    static const char k_joinable_key[] = "joinable";
    static const char k_joinable_val[] = "1";
    static const char k_product_version[] = "1.0";
    static const char k_platform[] = "Steam";
    static const char k_rich_text[] = "";
    static const char k_product_name[] = "Saints Row IV";
    const void *opts = (const void *)(uintptr_t)a2;
    Sr4PresenceInfo **out = (Sr4PresenceInfo **)(uintptr_t)a3;
    void *target, *local_epic;
    uint64_t sid;
    int known = 0, joinable = 0;
    Sr4PresenceInfo *info;
    Sr4PresDataRec *rec;
    int slot;
    (void)a1; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (out) *out = NULL;
    if (!opts || !out) return SR4_EOS_EINVAL;
    target = (void *)(uintptr_t)sr4_rd64(opts, 0x10);
    if (!sr4_ident_is_valid(target, SR4_ID_EPIC)) return SR4_EOS_EINVAL;
    local_epic = sr4_ident_local_epic();
    sid = sr4_ident_steamid(target);
    if (local_epic && target == local_epic) {
        known = 1;
        AcquireSRWLockExclusive(&g_social_lock);
        joinable = g_self_joinable;
        ReleaseSRWLockExclusive(&g_social_lock);
    } else if (sid) {
        Sr4Friend fr;
        if (sr4_steam_friend_get_by_id(sid, &fr)) {
            known = 1;
            joinable = fr.joinable ? 1 : 0;
        } else if (sr4_eos_p2p_known(sid)) {
            known = 1;
            joinable = 0;
        }
    }
    if (!known) return SR4_EOS_EINVAL;

    AcquireSRWLockExclusive(&g_social_lock);
    slot = g_pres_next % SR4_PRES_RING;
    g_pres_next++;
    ReleaseSRWLockExclusive(&g_social_lock);
    info = &g_pres_ring[slot];
    rec = &g_pres_rec_ring[slot];
    memset(info, 0, sizeof(*info));
    memset(rec, 0, sizeof(*rec));
    info->api = 2;
    info->status = 1;                          /* EOS_PS_Online */
    info->user_id = target;
    info->product_id = SR4_EOS_PRODUCT_ID;
    info->product_version = k_product_version;
    info->platform = k_platform;
    info->rich_text = k_rich_text;
    info->records_count = joinable ? 1 : 0;
    info->records = joinable ? rec : NULL;
    info->product_name = k_product_name;
    if (joinable) {
        rec->api = 1;
        rec->key = k_joinable_key;
        rec->value = k_joinable_val;
    }
    *out = info;
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_Presence_Info_Release(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                     sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    return 0; /* static ring: release is idempotent by design */
}

/* ------------------------------------------------------------------ friends */

sr4_u64 sh_EOS_Friends_QueryFriends(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                    sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    const void *opts = (const void *)(uintptr_t)a2;
    void *local = NULL;
    unsigned char info[0x18];
    (void)a1; (void)a5; (void)a6; (void)a7; (void)a8;
    sr4_steam_friends_dirty();
    if (opts) local = (void *)(uintptr_t)sr4_rd64(opts, 8);
    if (!sr4_ident_is_valid(local, SR4_ID_EPIC)) local = sr4_ident_local_epic();
    memset(info, 0, sizeof(info));
    sr4_wr32(info, 0, SR4_EOS_OK);
    sr4_wr64(info, 8, a3);
    sr4_wr64(info, 0x10, (uint64_t)(uintptr_t)local);
    if (a4) sr4_cb_push((Sr4CbFn)(uintptr_t)a4, info, 0x18);
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_Friends_GetFriendsCount(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                       sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    int n;
    (void)a1; (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    n = sr4_steam_friend_count();
    if (n < 0) n = 0;
    return (sr4_u64)(uint32_t)n;
}

sr4_u64 sh_EOS_Friends_GetFriendAtIndex(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                        sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    const void *opts = (const void *)(uintptr_t)a2;
    Sr4Friend fr;
    int index;
    (void)a1; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!opts) return 0;
    index = (int)sr4_rd32(opts, 0x10);
    if (!sr4_steam_friend_get(index, &fr)) return 0;
    return (sr4_u64)(uintptr_t)sr4_ident_from_steamid(fr.steamid, SR4_ID_EPIC);
}

sr4_u64 sh_EOS_Friends_GetStatus(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                 sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    const void *opts = (const void *)(uintptr_t)a2;
    void *target;
    uint64_t sid;
    Sr4Friend fr;
    (void)a1; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!opts) return 0;
    target = (void *)(uintptr_t)sr4_rd64(opts, 0x10);
    if (!sr4_ident_is_valid(target, SR4_ID_EPIC)) return 0;
    sid = sr4_ident_steamid(target);
    if (!sid) return 0;
    /* 0x9A4412: `cmp eax, 3; jne skip` -> only Friends (3) is accepted. */
    return sr4_steam_friend_get_by_id(sid, &fr) ? 3 : 0;
}

/* ------------------------------------------------------------------ user info */

#define SR4_UI_PEND_MAX 24
#define SR4_UI_PEND_TIMEOUT_MS 10000

typedef struct Sr4UiPend {
    int used;
    uint32_t t0;
    void *cd;
    void *cb;
    void *local;
    void *target;
    uint64_t steamid;
} Sr4UiPend;

static Sr4UiPend g_uip[SR4_UI_PEND_MAX];

static Sr4UiPend *uip_from_token(const void *tok) {
    Sr4UiPend *p;
    if (!s_ptr_in_pool(tok, g_uip, SR4_UI_PEND_MAX, sizeof(Sr4UiPend))) return NULL;
    p = (Sr4UiPend *)(uintptr_t)tok;
    return p->used ? p : NULL;
}

static void push_ui_cb(void *cb, void *cd, int rc, void *local, void *target) {
    unsigned char info[0x20];
    if (!cb) return;
    memset(info, 0, sizeof(info));
    sr4_wr32(info, 0, (uint32_t)rc);
    sr4_wr64(info, 8, (uint64_t)(uintptr_t)cd);
    sr4_wr64(info, 0x10, (uint64_t)(uintptr_t)local);
    sr4_wr64(info, 0x18, (uint64_t)(uintptr_t)target);
    sr4_cb_push((Sr4CbFn)cb, info, 0x20);
}

sr4_u64 sh_EOS_UserInfo_QueryUserInfo(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                       sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    const void *opts = (const void *)(uintptr_t)a2;
    void *local = NULL, *target = NULL;
    uint64_t sid;
    Sr4UiPend *slot = NULL;
    int i, queued;
    (void)a1; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!a4) return SR4_EOS_OK;
    if (opts) {
        local = (void *)(uintptr_t)sr4_rd64(opts, 8);
        target = (void *)(uintptr_t)sr4_rd64(opts, 0x10);
    }
    if (!sr4_ident_is_valid(local, SR4_ID_EPIC)) local = sr4_ident_local_epic();
    if (!sr4_ident_is_valid(target, SR4_ID_EPIC)) {
        push_ui_cb((void *)(uintptr_t)a4, (void *)(uintptr_t)a3, SR4_EOS_EINVAL, local, target);
        return SR4_EOS_OK;
    }
    sid = sr4_ident_steamid(target);
    if (!sid) {
        /* Opaque identity: nothing to look up on Steam; succeed so CopyUserInfo
         * can return the fallback display name. */
        push_ui_cb((void *)(uintptr_t)a4, (void *)(uintptr_t)a3, SR4_EOS_OK, local, target);
        return SR4_EOS_OK;
    }
    AcquireSRWLockExclusive(&g_social_lock);
    for (i = 0; i < SR4_UI_PEND_MAX; i++) {
        if (!g_uip[i].used) {
            slot = &g_uip[i];
            memset(slot, 0, sizeof(*slot));
            slot->used = 1;
            slot->t0 = sr4_eos_now_ms();
            slot->cd = (void *)(uintptr_t)a3;
            slot->cb = (void *)(uintptr_t)a4;
            slot->local = local;
            slot->target = target;
            slot->steamid = sid;
            break;
        }
    }
    ReleaseSRWLockExclusive(&g_social_lock);
    if (!slot) {
        push_ui_cb((void *)(uintptr_t)a4, (void *)(uintptr_t)a3, SR4_EOS_OK, local, target);
        return SR4_EOS_OK;
    }
    queued = sr4_steam_op_userinfo(slot, sid);
    if (!queued) {
        int have = 0;
        AcquireSRWLockExclusive(&g_social_lock);
        if (slot->used && slot->steamid == sid) {
            slot->used = 0;
            have = 1;
        }
        ReleaseSRWLockExclusive(&g_social_lock);
        if (have) push_ui_cb((void *)(uintptr_t)a4, (void *)(uintptr_t)a3, SR4_EOS_OK, local, target);
    }
    return SR4_EOS_OK;
}

/* Game-visible EOS_UserInfo: the game only reads DisplayName at +0x18. */
typedef struct Sr4UserInfoOut {
    unsigned char pad[0x18];
    const char *display_name;       /* +0x18 */
    char namebuf[128];
} Sr4UserInfoOut;

#define SR4_UI_OUT_RING 8
static Sr4UserInfoOut g_ui_out[SR4_UI_OUT_RING];
static int g_ui_out_next = 0;

sr4_u64 sh_EOS_UserInfo_CopyUserInfo(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                     sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    const void *opts = (const void *)(uintptr_t)a2;
    Sr4UserInfoOut **out = (Sr4UserInfoOut **)(uintptr_t)a3;
    void *target, *local_epic;
    uint64_t sid;
    char nm[128];
    int rc = SR4_EOS_EINVAL, have = 0, slot;
    Sr4UserInfoOut *ui;
    (void)a1; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (out) *out = NULL;
    if (!opts || !out) return SR4_EOS_EINVAL;
    target = (void *)(uintptr_t)sr4_rd64(opts, 0x10);
    if (!sr4_ident_is_valid(target, SR4_ID_EPIC)) return SR4_EOS_EINVAL;
    local_epic = sr4_ident_local_epic();
    sid = sr4_ident_steamid(target);
    nm[0] = 0;
    if (local_epic && target == local_epic) {
        /* Self: always succeed (0x99CAB0 / 0x99CB50 display the local name). */
        if (!sr4_steam_name_lookup(sid, nm, (int)sizeof(nm))) {
            (void)sr4_steam_self_info(nm, (int)sizeof(nm), NULL);
        }
        rc = SR4_EOS_OK;
        have = 1;
    } else if (sid) {
        have = sr4_steam_name_lookup(sid, nm, (int)sizeof(nm));
        rc = have ? SR4_EOS_OK : SR4_EOS_EINVAL;
    }
    if (!have) {
        /* Opaque identity: fall back to a generic display name. */
        if (!sid) {
            strcpy(nm, "Player");
            rc = SR4_EOS_OK;
            have = 1;
        }
    }
    if (rc != SR4_EOS_OK || !have) return SR4_EOS_EINVAL;
    if (!nm[0]) {
        strcpy(nm, "Player");
    }
    AcquireSRWLockExclusive(&g_social_lock);
    slot = g_ui_out_next % SR4_UI_OUT_RING;
    g_ui_out_next++;
    ReleaseSRWLockExclusive(&g_social_lock);
    ui = &g_ui_out[slot];
    memset(ui, 0, sizeof(*ui));
    strncpy(ui->namebuf, nm, sizeof(ui->namebuf) - 1);
    ui->namebuf[sizeof(ui->namebuf) - 1] = 0;
    ui->display_name = ui->namebuf;
    *out = ui;
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_UserInfo_Release(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    return 0;
}

/* ------------------------------------------------------------------ achievements */

sr4_u64 sh_EOS_Achievements_UnlockAchievements(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                               sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    unsigned char info[0x10];
    (void)a1; (void)a2; (void)a5; (void)a6; (void)a7; (void)a8;
    memset(info, 0, sizeof(info));
    sr4_wr32(info, 0, SR4_EOS_OK);
    sr4_wr64(info, 8, a3);
    if (a4) sr4_cb_push((Sr4CbFn)(uintptr_t)a4, info, 0x10); /* 0x99B610 is `ret 0` */
    return SR4_EOS_OK;
}

/* ------------------------------------------------------------------ tick service / steam events */

void sr4_eos_social_service(uint32_t now) {
    int i;
    uint32_t t0 = now;
    for (i = 0; i < SR4_UI_PEND_MAX; i++) {
        Sr4UiPend p;
        int have = 0;
        memset(&p, 0, sizeof(p));
        AcquireSRWLockExclusive(&g_social_lock);
        if (g_uip[i].used && (uint32_t)(t0 - g_uip[i].t0) >= SR4_UI_PEND_TIMEOUT_MS) {
            p = g_uip[i];
            g_uip[i].used = 0;
            have = 1;
        }
        ReleaseSRWLockExclusive(&g_social_lock);
        if (have) {
            sr4_log(SR4_LOG_DEBUG, "eos social: userinfo lookup timed out");
            push_ui_cb(p.cb, p.cd, SR4_EOS_OK, p.local, p.target);
        }
    }
}

void sr4_eos_social_on_steam_event(const Sr4SteamEvent *ev) {
    if (!ev) return;
    if (ev->type == SR4_SEV_USERINFO) {
        Sr4UiPend p;
        int have = 0;
        memset(&p, 0, sizeof(p));
        AcquireSRWLockExclusive(&g_social_lock);
        if (uip_from_token(ev->token) && ((Sr4UiPend *)(uintptr_t)ev->token)->steamid == ev->u0) {
            p = *(Sr4UiPend *)(uintptr_t)ev->token;
            ((Sr4UiPend *)(uintptr_t)ev->token)->used = 0;
            have = 1;
        }
        ReleaseSRWLockExclusive(&g_social_lock);
        if (have) {
            push_ui_cb(p.cb, p.cd, ev->code ? SR4_EOS_OK : SR4_EOS_EINVAL, p.local, p.target);
        }
    }
}

void sr4_eos_social_teardown(void) {
    AcquireSRWLockExclusive(&g_social_lock);
    memset(g_pmods, 0, sizeof(g_pmods));
    memset(g_uip, 0, sizeof(g_uip));
    memset(g_pres_ntf, 0, sizeof(g_pres_ntf));
    memset(g_ui_ntf, 0, sizeof(g_ui_ntf));
    g_self_joinable = 0;
    g_pres_next = 0;
    g_ui_out_next = 0;
    ReleaseSRWLockExclusive(&g_social_lock);
}
