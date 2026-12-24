#!/usr/bin/env python3
"""Generate the runtime-patched Lua UI sources embedded in dinput8.dll.

The game ships a cross-build (Epic UI baked into the Steam exe), so the
Steam-native online shim needs a small, mode-aware UI layer:
  * main_menu_coop_top.lua: one native "ONLINE GAME" row (combined Steam +
    Epic friends), combined tooltip/notice, untouched System Link row;
  * pause_invite_friends.lua: merged Epic + Steam friend lists (combined
    invite + join lists) with F1/F2/F3 filters, channel-aware actions, fast PC
    online-join refresh;
  * game_lobby.lua: merged invite sub-view with F1/F2/F3 filters;
  * pause_co_op_menu.lua: one native Invite row opening the merged invite list
    plus live sr4fix.ini settings rows (no restart required);
  * pause_options_menu.lua / pause_options_difficulty.lua: "SR4 FIX" submenu
    (LANGUAGE is a native TYPE_BUTTON row opening a native Vdo_dialog window
    with 10 language options via dialog_box_open_many; subtitle/startup toggles,
    config persistence);
  * dialog.lua: Lua-only multi-option native dialog hook (appends options 5..N
    as native OPTION widgets once the engine's 4-option push finishes);
  * pause_options_display_cal.lua: complete deferred Steam join;
  * main_menu_common.lua / pause_menu_common.lua: shared Sr4_* helpers.

All replacements are exact-once assertions against the extracted original
interface scripts. Outputs C byte arrays consumed by src/sr4_ui.c.

Usage:
  python patch_lua.py [--originals DIR] [--out DIR] [--dump DIR]
"""
from __future__ import annotations

import argparse
import re
from pathlib import Path

DEFAULT_ORIGINALS = Path(r"D:\sr4-re\extracted\relected\interface_unpacked")
DEFAULT_OUT = Path(__file__).resolve().parents[2] / "src"
DEFAULT_DUMP = Path(__file__).resolve().parent / "patched"

# Files are looked up below the unpacked interface directory (one subdir per screen).
ORIGINAL_RELPATHS = {
    "main_menu_common.lua": "main_menu_common/main_menu_common.lua",
    "pause_menu_common.lua": "pause_menu_common/pause_menu_common.lua",
    "main_menu_coop_top.lua": "main_menu_coop_top/main_menu_coop_top.lua",
    "main_menu_coop.lua": "main_menu_coop/main_menu_coop.lua",
    "pause_invite_friends.lua": "pause_invite_friends/pause_invite_friends.lua",
    "pause_co_op_menu.lua": "pause_co_op_menu/pause_co_op_menu.lua",
    "pause_options_display_cal.lua": "pause_options_display_cal/pause_options_display_cal.lua",
    "game_lobby.lua": "game_lobby/game_lobby.lua",
    "pause_options_menu.lua": "pause_options_menu/pause_options_menu.lua",
    "pause_options_difficulty.lua": "pause_options_difficulty/pause_options_difficulty.lua",
    "dialog.lua": "dialog/dialog.lua",
}

# Order used in the generated C table.
PATCH_ORDER = [
    "main_menu_common.lua",
    "pause_menu_common.lua",
    "main_menu_coop_top.lua",
    "main_menu_coop.lua",
    "pause_invite_friends.lua",
    "pause_co_op_menu.lua",
    "pause_options_display_cal.lua",
    "game_lobby.lua",
    "pause_options_menu.lua",
    "pause_options_difficulty.lua",
    "dialog.lua",
]

HELPER_BLOCK = r'''
-------------------------------------------------------------------------------
-- SR4 Fix: Steam/Epic online integration helpers (runtime Lua patch)
-- Keep this Lua 5.1 compatible and free of string/table/math standard
-- libraries: the game only opens Lua's base library plus custom bindings.
-- Mutable state lives in one shared table so that duplicate helper copies
-- (main_menu_common.lua + pause_menu_common.lua) never shadow each other in
-- the engine's _DynamicGlobals lookup.  All globals are assigned at load time
-- (dynamic globals reject new names and nil writes during screen execution).
-------------------------------------------------------------------------------
-- NOTE: assigning the result of _GetAnyGlobalSilent() directly would trip
-- _CatchNilAssignment when it returns nil (__newindex fires even for nil).
-- Only create the global once; later loads reuse it via _GetDynamicGlobal.
if _GetAnyGlobalSilent("Sr4_state") == nil then
	Sr4_state = { pending_join_kind = "", pending_join_tag = "", coop_channel = "", invite_channel = "", list_filter = "all", coop_menu_open = false, coop_last_sel = 1, coop_tip_h = -1, coop_dirty = false, coop_pending = nil, coop_pending_defaults = false, invite_search_thread = -1, invite_search_active = false, lobby_search_thread = -1, lobby_search_active = false, fix_lang_dialog_open = false, coop_active = false, invite_active = false, lobby_active = false, coop_top_active = false, fix_active = false, loc_epoch = nil }
end

function Sr4_is_steam_mode()
	return sr4fix_is_steam_mode() == true
end

function Sr4_steam_available()
	return sr4fix_steam_available() == true
end

-- Encodes a friend name (+ optional ASCII suffix such as " (Steam)") as a
-- VINT compact-wide string blob so Cyrillic/Unicode names render as proper
-- UTF-16 even under the game's "C" locale (see sr4fix_label in sr4_ui.c).
function Sr4_make_label(name, suffix)
	if name == nil then
		name = ""
	end
	if suffix == nil then
		suffix = ""
	end
	if sr4fix_label ~= nil then
		local out = sr4fix_label(name, suffix)
		if out ~= nil then
			return out
		end
	end
	if suffix ~= "" then
		return name .. suffix
	end
	return name
end

-- Picks the localized string via the all-language sr4fix_trl bridge when the
-- DLL provides it, falling back to the live [ui] language (uk) / English.
function Sr4_L(en, uk)
	if en == nil then
		en = ""
	end
	if uk == nil then
		uk = en
	end
	if _GetAnyGlobalSilent ~= nil then
		local trl = _GetAnyGlobalSilent("sr4fix_trl")
		if trl ~= nil then
			local out = trl(en, uk)
			if out ~= nil and out ~= "" then
				return out
			end
		end
	end
	if sr4fix_cfg_get ~= nil and sr4fix_cfg_get("language") == "uk" then
		return uk
	end
	return en
end

-- Localized custom SR4 Fix menu label. Always goes through Sr4_make_label so
-- the returned text is a VINT compact-wide blob that the DirectWrite overlay
-- renders in any locale (Cyrillic, Latin, CJK, symbols, emoji).
function Sr4_trl(en, uk)
	return Sr4_make_label(Sr4_L(en, uk))
end

-- Rebuilds the news ticker (main menu / store character) after a live language
-- switch. Vdo_newsticker:build() (vdo_newsticker.lua) resolves each line's
-- text_tag, measures its width with element_get_actual_size() and anchors the
-- clones once from those widths; self.lines keeps the tag names. Calling
-- build() again re-resolves the tags in the new language and recomputes the
-- anchors (without it the old-language widths make the longer translated lines
-- overlap until the ticker is re-created). Current_ticker is -1 when no ticker
-- exists (e.g. in-game pause menus).
function Sr4_refresh_newsticker()
	if _GetAnyGlobalSilent == nil then
		return false
	end
	local ticker = _GetAnyGlobalSilent("Current_ticker")
	if ticker == nil or ticker == -1 then
		return false
	end
	if ticker.build == nil then
		return false
	end
	ticker:build()
	return true
end

-- Live language switch notification. sr4fix_loc_epoch() (C bridge) increments
-- after every successful engine post-load refresh (text_refresh_all). The
-- first value seen is only recorded; a later change makes the screen that
-- applies the language schedule one deferred relayout tick. VDO widgets
-- (Vdo_pause_header, Vdo_toggle, Vdo_mega_list, Vdo_hint_bar) cache their
-- measured widths, so their own native rebuild paths must run again with the
-- new fonts. Never call those rebuilds synchronously inside the input
-- callback / 0xCDFCC0 pass: wait one scheduler tick first.
function Sr4_loc_epoch()
	if sr4fix_loc_epoch == nil then
		return nil
	end
	local e = tonumber(sr4fix_loc_epoch())
	if e == nil then
		return nil
	end
	return e
end

function Sr4_loc_sync_epoch()
	local e = Sr4_loc_epoch()
	if e ~= nil then
		Sr4_state.loc_epoch = e
	end
end

function Sr4_loc_epoch_changed()
	local e = Sr4_loc_epoch()
	if e == nil then
		return false
	end
	local prev = Sr4_state.loc_epoch
	Sr4_state.loc_epoch = e
	if prev == nil then
		return false
	end
	return e ~= prev
end

-- One-shot deferred fan-out: after a short scheduler delay, each currently
-- active patched screen re-runs its own native measurement path. Screens that
-- are not open return immediately from their Sr4_*_loc_refresh() guard.
function Sr4_loc_refresh_tick()
	delay(0.05)
	if _GetAnyGlobalSilent ~= nil then
		local names = {
			"Sr4_fix_loc_refresh",
			"Sr4_coop_loc_refresh",
			"Sr4_invite_loc_refresh",
			"Sr4_coop_top_loc_refresh",
			"Sr4_lobby_loc_refresh",
			"Sr4_refresh_newsticker",
		}
		for i = 1, #names do
			local fn = _GetAnyGlobalSilent(names[i])
			if fn ~= nil and type(fn) == "function" then
				fn()
			end
		end
	end
end

function Sr4_loc_schedule_refresh()
	if thread_new == nil then
		return false
	end
	thread_new("Sr4_loc_refresh_tick")
	return true
end

-- Polled at safe screen entry points/apply handlers: if C reports a new
-- language epoch, remember it and schedule the deferred relayout tick.
function Sr4_loc_check_refresh()
	if Sr4_loc_epoch_changed() then
		return Sr4_loc_schedule_refresh()
	end
	return false
end

-- Inline friend-list search helpers. The C overlay draws the search field
-- above the list and captures keyboard input (WH_KEYBOARD_LL + ToUnicodeEx);
-- Lua only drives show/hide/revision polling and case-insensitive Unicode
-- substring matching of raw friend names.
function Sr4_search_placeholder()
	return Sr4_L("Search friends...", "Пошук друзів...")
end

function Sr4_search_begin(x, y, w, placeholder)
	if sr4fix_search_begin ~= nil then
		sr4fix_search_begin(tostring(x), tostring(y), tostring(w), placeholder or "")
	end
end

function Sr4_search_show(x, y, w, placeholder)
	if sr4fix_search_show ~= nil then
		sr4fix_search_show(tostring(x), tostring(y), tostring(w), placeholder or "")
	end
end

function Sr4_search_end()
	if sr4fix_search_end ~= nil then
		sr4fix_search_end()
	end
end

function Sr4_search_revision()
	if sr4fix_search_revision ~= nil then
		local r = sr4fix_search_revision()
		if type(r) == "number" then
			return r
		end
	end
	return 0
end

function Sr4_search_has_query()
	if sr4fix_search_has_query ~= nil then
		return sr4fix_search_has_query() == true
	end
	return false
end

function Sr4_search_matches(name)
	if name == nil then
		return false
	end
	if not Sr4_search_has_query() then
		return true
	end
	if sr4fix_search_match ~= nil then
		return sr4fix_search_match(name) == true
	end
	return true
end

-- Friend-list row colours (native Vdo_mega_list invite_flags mapping):
--   online only (idle)      -> normal text grey, selected dark purple
--   in game / joinable      -> main SR4 purple accent, selected black
-- Called at runtime (screen init / populate / hint refresh) so the writes
-- update the engine's existing COLOR_* globals rather than creating shadows.
function Sr4_apply_colors()
	COLOR_ONLINE_UNSELECTED = { R = 190/255, G = 190/255, B = 190/255 }
	COLOR_ONLINE_SELECTED = { R = 86/255, G = 19/255, B = 108/255 }
	COLOR_JOINABLE_UNSELECTED = { R = 148/255, G = 0/255, B = 197/255 }
	COLOR_JOINABLE_SELECTED = { R = 0/255, G = 0/255, B = 0/255 }
end

-- Native keycap hint bar data for friend lists: Esc BACK always, plus
-- F1 ALL / F2 STEAM / F3 EPIC on the combined friend lists (join, invite,
-- lobby invite) on PC (allow_filter == true). Third tuple element is the PC
-- keycap text drawn by Vdo_hint_button:pc_set_key_text.
function Sr4_invite_hint_data(allow_filter)
	Sr4_apply_colors()
	local hint_data = {
		{CTRL_MENU_BUTTON_B, "MENU_BACK"},
	}
	if allow_filter == true then
		hint_data[#hint_data + 1] = {CTRL_BUTTON_X, Sr4_trl("ALL", "УСІ"), "F1"}
		hint_data[#hint_data + 1] = {CTRL_BUTTON_Y, Sr4_trl("STEAM", "STEAM"), "F2"}
		hint_data[#hint_data + 1] = {CTRL_BUTTON_LB, Sr4_trl("EPIC", "EPIC"), "F3"}
	end
	return hint_data
end

-- Pause co-op layout while open: native settings-style anchors header
-- (130,83), list (100,140) (same as pause_options_display_pc). Rest values
-- stay native 267/210. Invite screens return to these anchors when the co-op
-- screen is the pause-menu one currently open underneath.
function Sr4_coop_back_y()
	if Sr4_state.coop_menu_open == true then
		return 140
	end
	return 267
end

function Sr4_coop_back_header_y()
	if Sr4_state.coop_menu_open == true then
		return 83
	end
	return 210
end

function Sr4_eos_available()
	if sr4fix_eos_available ~= nil then
		return sr4fix_eos_available() == true
	end
	if Sr4_is_steam_mode() then
		return false
	end
	return Sr4_epic_available()
end

-- Combined friend lists (invite, join, lobby invite) show Steam and Epic rows
-- in one mixed list; F1/F2/F3 narrow it. "all" = Steam + Epic, "steam" = Steam
-- only, "epic" = Epic only; the filter works even when only one backend is
-- active in this process (the other channel then lists as empty). Kept as an
-- informational helper: the filters themselves are never gated on it.
function Sr4_filter_has_both()
	local steam_ok = Sr4_is_steam_mode() or Sr4_steam_available()
	local epic_ok = (not Sr4_is_steam_mode()) and (Sr4_epic_available() or game_is_pc_epicstore() == true)
	return steam_ok and epic_ok
end

function Sr4_filter_state()
	local f = Sr4_state.list_filter
	if f == "steam" or f == "epic" then
		return f
	end
	return "all"
end

function Sr4_filter_set(f)
	if f ~= "steam" and f ~= "epic" then
		f = "all"
	end
	Sr4_state.list_filter = f
	return f
end

function Sr4_filter_cycle()
	local f = Sr4_filter_state()
	if f == "all" then
		f = "steam"
	elseif f == "steam" then
		f = "epic"
	else
		f = "all"
	end
	Sr4_state.list_filter = f
	return f
end

function Sr4_filter_allows(ch)
	local f = Sr4_filter_state()
	if f == "all" then
		return true
	end
	return f == ch
end

function Sr4_update_filter_crumb(allow)
	-- Native invite/lobby screens have no header crumb; the active filter is
	-- shown by the native hint bar (F1 ALL / F2 STEAM / F3 EPIC) and the list.
	-- Never write text_crumb text: only make sure the crumb stays hidden.
	local doc = 0
	if _GetAnyGlobalSilent ~= nil then
		local d = _GetAnyGlobalSilent("Pause_menu_common_doc_h")
		if d ~= nil then
			doc = d
		end
	end
	if Header_obj ~= nil and Header_obj.handle ~= nil and vint_object_find ~= nil and vint_set_property ~= nil then
		local crumb_h = vint_object_find("text_crumb", Header_obj.handle, doc)
		if crumb_h ~= nil and crumb_h ~= 0 and crumb_h ~= -1 then
			vint_set_property(crumb_h, "visible", false)
		end
	end
end

-- Primary online channel for the combined lists ("steam" or "epic"): used
-- only to pick which native friends overlay opens. EOS passthrough mode uses
-- the Epic overlay, Steam-native (shim) mode uses the Steam overlay.
function Sr4_invite_channel()
	local ch = Sr4_state.invite_channel
	if ch == "steam" then
		if Sr4_is_steam_mode() or Sr4_steam_available() then
			return "steam"
		end
		return "epic"
	elseif ch == "epic" then
		if not Sr4_is_steam_mode() then
			return "epic"
		end
		return "steam"
	end
	if Sr4_is_steam_mode() then
		return "steam"
	end
	if Sr4_state.coop_channel == "steam" and Sr4_steam_available() then
		return "steam"
	end
	return "epic"
end

-- Overlay channel for the lobby invite sub-view (same primary rule).
function Sr4_lobby_invite_channel()
	if Sr4_is_steam_mode() then
		return "steam"
	end
	if Sr4_state.coop_channel == "steam" and Sr4_steam_available() then
		return "steam"
	end
	return "epic"
end

function Sr4_open_overlay_for_channel(ch)
	if ch == "steam" then
		if sr4fix_open_steam_overlay ~= nil then
			return sr4fix_open_steam_overlay() == true
		end
		return false
	end
	if sr4fix_open_epic_overlay ~= nil then
		return sr4fix_open_epic_overlay() == true
	end
	return false
end

function Sr4_online_available()
	if Sr4_is_steam_mode() then
		return Sr4_steam_available()
	end
	return Sr4_steam_available() or Sr4_epic_available() or game_is_pc_epicstore() == true
end

function Sr4_notice_online_unavailable()
	return Sr4_trl("No online service is available. Start Steam or Epic Games and launch the game, or change Online Mode in CO-OP Options.",
		"Онлайн-сервіс недоступний. Запустіть Steam чи Epic Games і гру або змініть мережевий режим у налаштуваннях кооперативу.")
end

local function Sr4_steam_friend_rank(row, list_kind)
	if list_kind == "join" then
		if row.joinable then
			return 0
		end
		return 2
	else
		if row.playing or row.joinable then
			return 0
		end
		if row.online then
			return 1
		end
		return 2
	end
end

local function Sr4_steam_friend_invite_flags(row)
	if row.joinable then
		return 7
	end
	if row.playing then
		return 3
	end
	if row.online then
		return 1
	end
	return 0
end

local function Sr4_sort_steam_rows(rows)
	local n = #rows
	for i = 2, n do
		local x = rows[i]
		local j = i - 1
		while j >= 1 do
			local y = rows[j]
			local swap = false
			if y.rank > x.rank then
				swap = true
			elseif y.rank == x.rank then
				if y.label > x.label then
					swap = true
				elseif y.label == x.label and y.tag > x.tag then
					swap = true
				end
			end
			if not swap then
				break
			end
			rows[j + 1] = y
			j = j - 1
		end
		rows[j + 1] = x
	end
end

function Sr4_epic_available()
	if Sr4_is_steam_mode() then
		return false
	end
	if sr4fix_epic_available == nil then
		return false
	end
	return sr4fix_epic_available() == true
end

-- Kicks a (throttled) EOS friends refresh and returns the bridge status:
-- 0 = unavailable, 1 = ready (friends list + display names resolved), 2 = pending.
-- On PC the list loop draws once, so pending lists keep looping briefly (0.15s
-- steps) until the first EOS query and display names have arrived.
function Sr4_epic_refresh()
	if Sr4_is_steam_mode() then
		return 0
	end
	if sr4fix_epic_refresh == nil then
		return 0
	end
	local status = sr4fix_epic_refresh()
	if type(status) ~= "number" then
		return 0
	end
	return status
end

function Sr4_append_steam_friend_rows(data, count, list_kind, merge_labels)
	if data == nil then
		data = {}
	end
	if count == nil then
		count = 0
		while data[count + 1] ~= nil do
			count = count + 1
		end
	end
	local friend_count = 0
	if list_kind == "join" or list_kind == "merged" or list_kind == "invite" then
		if not Sr4_filter_allows("steam") then
			return count
		end
	end
	friend_count = sr4fix_steam_friend_count()
	if type(friend_count) ~= "number" then
		friend_count = 0
	end
	local rows = {}
	for i = 1, friend_count do
		local name, tag, online, playing, joinable, has_connect = sr4fix_steam_friend(i)
		if name ~= nil and tag ~= nil then
			local keep = false
			if list_kind == "join" then
				keep = (joinable == true) and (has_connect == true)
			else
				keep = (online == true) or (playing == true) or (joinable == true)
			end
			if keep and Sr4_search_matches(name) then
				local row = {
					type = TYPE_BUTTON,
					label = Sr4_make_label(name, " (Steam)"),
					raw_label = name,
					invite_tag = name,
					channel = "steam",
					tag = tag,
					online = online == true,
					playing = playing == true,
					joinable = joinable == true,
					has_connect = has_connect == true,
				}
				row.rank = Sr4_steam_friend_rank(row, list_kind)
				row.invite_flags = Sr4_steam_friend_invite_flags(row)
				row.steam_flags = row.invite_flags
				rows[#rows + 1] = row
			end
		end
	end
	Sr4_sort_steam_rows(rows)
	for i = 1, #rows do
		local row = rows[i]
		count = count + 1
		row.id = count
		data[count] = row
	end
	return count
end

function Sr4_append_epic_friend_rows(data, count, list_kind)
	if data == nil then
		data = {}
	end
	if count == nil then
		count = 0
		while data[count + 1] ~= nil do
			count = count + 1
		end
	end
	if list_kind == "join" or list_kind == "merged" or list_kind == "invite" then
		if not Sr4_filter_allows("epic") then
			return count
		end
	end
	if not Sr4_epic_available() or sr4fix_epic_friend_count == nil or sr4fix_epic_friend == nil then
		return count
	end
	local friend_count = sr4fix_epic_friend_count()
	if type(friend_count) ~= "number" then
		friend_count = 0
	end
	local rows = {}
	for i = 1, friend_count do
		local name, epic_id, online, playing, joinable = sr4fix_epic_friend(i)
		if name ~= nil and epic_id ~= nil then
			local keep = false
			if list_kind == "join" then
				keep = (joinable == true)
			else
				keep = (online == true) or (playing == true) or (joinable == true)
			end
			if keep and Sr4_search_matches(name) then
				local row = {
					type = TYPE_BUTTON,
					label = Sr4_make_label(name, " (Epic)"),
					raw_label = name,
					invite_tag = name,
					channel = "epic",
					epic_remote = true,
					tag = epic_id,
					epic_id = epic_id,
					online = online == true,
					playing = playing == true,
					joinable = joinable == true,
				}
				row.rank = Sr4_steam_friend_rank(row, list_kind)
				row.invite_flags = Sr4_steam_friend_invite_flags(row)
				rows[#rows + 1] = row
			end
		end
	end
	Sr4_sort_steam_rows(rows)
	for i = 1, #rows do
		local row = rows[i]
		count = count + 1
		row.id = count
		data[count] = row
	end
	return count
end

function Sr4_join_steam_friend(tag)
	local ok = false
	if tag ~= nil and tag ~= "" then
		ok = sr4fix_steam_join(tag) == true
	end
	if not ok then
		pause_invite_friends_lock_input(false)
		dialog_box_message("MENU_TITLE_WARNING", Sr4_trl(
			"Could not join the Steam friend. Make sure the friend is hosting a joinable co-op game and try again.",
			"Не вдалося приєднатися до друга у Steam. Переконайтеся, що друг проводить гру в кооперативі й до неї можна приєднатися, і спробуйте ще раз."))
	end
	return ok
end

function Sr4_join_epic_friend(epic_id)
	local ok = false
	if epic_id ~= nil and epic_id ~= "" then
		if sr4fix_epic_can_join == nil or sr4fix_epic_can_join(epic_id) == true then
			if sr4fix_epic_join ~= nil then
				ok = sr4fix_epic_join(epic_id) == true
			end
		end
	end
	if not ok then
		pause_invite_friends_lock_input(false)
		dialog_box_message("MENU_TITLE_WARNING", Sr4_trl(
			"Could not join the Epic friend. Make sure the friend is hosting a joinable co-op game and try again.",
			"Не вдалося приєднатися до друга в Epic. Переконайтеся, що друг проводить гру в кооперативі й до неї можна приєднатися, і спробуйте ще раз."))
	end
	return ok
end
'''

TOP_PATCHES = [
    # 1. Tooltip install on PC regardless of mode (init).
    (
        r'''    -- BEGIN DSFL p.wuttke: Added hints to "online" and "link account" options.
	if game_is_pc_epicstore() and game_epic_get_version() ~= "EPIC" then
		List.on_move_cursor = main_menu_coop_top_update_tooltip
		main_menu_coop_top_update_tooltip()
	end
    -- END DSFL
''',
        r'''    -- BEGIN DSFL p.wuttke: Added hints to "online" and "link account" options.
	if game_get_platform() == "PC" then
		List.on_move_cursor = main_menu_coop_top_update_tooltip
		main_menu_coop_top_update_tooltip()
	end
    -- END DSFL
''',
    ),
    # 2. Tooltip cleanup on PC regardless of mode.
    (
        r'''    -- BEGIN DSFL p.wuttke: Added hints to "online" and "link account" options.
	if game_is_pc_epicstore() and game_epic_get_version() ~= "EPIC" then
		List.on_move_cursor = nil

		local logged_in_text_h = vint_object_find("logged_in_text", 0, Main_menu_common_doc_h)
		vint_set_property(logged_in_text_h, "visible", false)
	end
    -- END DSFL
''',
        r'''    -- BEGIN DSFL p.wuttke: Added hints to "online" and "link account" options.
	if game_get_platform() == "PC" then
		List.on_move_cursor = nil

		local logged_in_text_h = vint_object_find("logged_in_text", 0, Main_menu_common_doc_h)
		vint_set_property(logged_in_text_h, "visible", false)
	end
    -- END DSFL
''',
    ),
    # 3. Combined online tooltip (single native Online Game row, mixed list).
    (
        r'''	if current_id == ID_XBOX_LIVE then
		vint_set_property(logged_in_text_h, "visible", true)
	
		if game_epic_get_version() == "STEAM" then
			vint_set_property(logged_in_text_h, "text_tag", "MAIN_MENU_COOP_EPIC_ONLINE_HINT_STEAM")
		else
			vint_set_property(logged_in_text_h, "text_tag", "MAIN_MENU_COOP_EPIC_ONLINE_HINT_GOG")
		end
	elseif current_id == ID_EOS_LINK then''',
        r'''	if current_id == ID_XBOX_LIVE then
		vint_set_property(logged_in_text_h, "visible", true)
		if game_get_platform() == "PC" and not Sr4_online_available() then
			vint_set_property(logged_in_text_h, "text_tag", Sr4_notice_online_unavailable())
		else
			vint_set_property(logged_in_text_h, "text_tag", Sr4_trl("Online co-op: Steam and Epic friends in one list (F1 all, F2 Steam, F3 Epic).", "Мережевий кооператив: друзі Steam і Epic в одному списку (F1 — усі, F2 — Steam, F3 — Epic)."))
		end
	elseif current_id == ID_EOS_LINK then''',
    ),
    # 4. Never show Epic link/unlink row in Steam mode.
    (
        r'''	elseif game_is_pc_epicstore() and game_epic_get_version() ~= "EPIC" then -- shown in EOS version, but only on Steam/GOG
''',
        r'''	elseif (not Sr4_is_steam_mode()) and game_is_pc_epicstore() and game_epic_get_version() ~= "EPIC" then -- shown in EOS version, but only on Steam/GOG
''',
    ),
]

TOP_BUTTON_A_NEW = r'''function main_menu_coop_top_button_a(event, acceleration)
	if Tween_done == true then
		--Set the screen data to the list data
		Data = List:return_data()
		local current_id = List:get_id()
		Input_tracker:subscribe(false)
		if current_id == ID_XBOX_LIVE then
			if game_get_platform() == "PC" and not Sr4_online_available() then
				dialog_box_message("MENU_TITLE_NOTICE", Sr4_notice_online_unavailable())
				Input_tracker:subscribe(true)
				return
			end
			if game_get_platform() == "PS3" then
				if not game_user_has_online_privilege() then
					dialog_box_message( "MENU_TITLE_NOTICE", "PLATFORM_PS3_ONLINE_AGE_RESTRICTED" )
					Input_tracker:subscribe(true)
					return
				end
			end	
			Sr4_state.coop_channel = "online"
			Online_check_thread = thread_new("mm_coop_top_check_live")
			return
		elseif current_id == ID_SYSTEM_LINK then
			if game_is_connected_to_network() == false then
				if game_get_platform() ~= "NX64" then -- DSFL jfk
					dialog_box_message("MENU_TITLE_WARNING", "NO_NETWORK_CONNECTION")
					Input_tracker:subscribe(true)
				end
				return
			end
			Online_check_thread = thread_new("mm_coop_top_check_lan")
			return
		-- Begin DSFL timb: add LDN support
		elseif current_id == ID_LDN then
			Online_check_thread = thread_new("mm_coop_top_check_ldn")
			return
		-- End DSFL timb
		-- begin DSFL p.wuttke: added Epic account linking option
		elseif current_id == ID_EOS_LINK then
			if game_epic_account_is_linked() then
				-- unlink
				if game_epic_get_version() == "GOG" then
					dialog_box_confirmation("MENU_TITLE_WARNING", "EPIC_DLG_UNLINK_CONFIRM_BODY", "main_menu_coop_unlink_epic_dialog_cb")
				else
					dialog_box_confirmation("MENU_TITLE_WARNING", "EPIC_DLG_UNLINK_CONFIRM_BODY_STEAM", "main_menu_coop_unlink_epic_steam_dialog_cb")
				end
			else
				-- link
				game_epic_link_account("main_menu_coop_link_epic_cb")
			end
			return
		-- end DSFL
		elseif current_id == ID_COOP_OPTIONS then
			--Add current selection to the stack to store the selected position on the menu
			menu_common_stack_add(List:get_selection())
			menu_common_transition_push("pause_co_op_menu")
			return	-- Make sure we don't try to push the coop menu
		end
		--Add current selection to the stack to store the selected position on the menu
		menu_common_stack_add(List:get_selection())
		menu_common_transition_push("main_menu_coop")
	end
end'''


TOP_LOC_REFRESH_NEW = r'''-- Deferred next-tick relayout for the co-op top menu (the screen behind the
-- pause menu on the frontend) after a live language switch. Only acts while
-- that screen is the active screen in the stack; re-runs its native menu
-- build, header, hints and tooltip measurements.
function Sr4_coop_top_loc_refresh()
	if Sr4_state.coop_top_active ~= true then
		return
	end
	if List == nil or Header_obj == nil then
		return
	end
	local sel = 1
	if List.get_selection ~= nil then
		local s = List:get_selection()
		if type(s) == "number" and s >= 1 then
			sel = s
		end
	end
	main_menu_coop_top_set_menu()
	if Data == nil or #Data < 1 then
		return
	end
	if sel > #Data then
		sel = #Data
	end
	if sel < 1 then
		sel = 1
	end
	List:draw_items(Data, sel, Screen_width)
	Menu_hint_bar:set_hints({
		{CTRL_MENU_BUTTON_B, "MENU_BACK"},
	})
	if game_get_platform() == "PC" then
		main_menu_coop_top_update_tooltip()
	end
end'''

COOP_PATCHES = [
    (
        r'''		if game_is_pc_epicstore() == true then
			Data[MATCHMAKING_INDEX].label = "MULTI_MATCHMAKING_EPIC"
		end
''',
        r'''		if (not Sr4_is_steam_mode()) and game_is_pc_epicstore() == true then
			Data[MATCHMAKING_INDEX].label = "MULTI_MATCHMAKING_EPIC"
		end
''',
    ),
]

INVITE_PATCHES = [
    # populate: normalize label encoding + keep raw name/invite_tag + mark Epic channel/index.
    (
        '''function pause_invite_friends_populate(name, id, invite_tag, invite_flags)
\tNum_friends = Num_friends + 1
\tData[Num_friends] = { type = TYPE_BUTTON, label = name, id = Num_friends, invite_tag = invite_tag, invite_flags = invite_flags }
end''',
        '''function pause_invite_friends_populate(name, id, invite_tag, invite_flags)
\tNum_friends = Num_friends + 1
\tlocal label_suffix = ""
\tif Coop_connect_operation ~= COOP_SYSLINK_JOIN_LIST then
\t\tlabel_suffix = " (Epic)"
\tend
\tData[Num_friends] = { type = TYPE_BUTTON, label = Sr4_make_label(name, label_suffix), raw_label = name, id = Num_friends, invite_tag = invite_tag, invite_flags = invite_flags, channel = "epic", epic_index = (Num_friends - 1) }
end''',
    ),
]

INVITE_HINT_BAR_NEW = r'''local function build_hint_bar(searching)
	-- SR4 Fix: native Vdo_hint_bar keycaps. Esc BACK always; on the combined
	-- Join and Invite friend lists F1 ALL / F2 STEAM / F3 EPIC (PC keycaps).
	-- No gamercard hint here: on PC F1 also fires alt_select, so the hint is
	-- left free for the filter.
	Hint_x_index = -1
	Hint_y_index = -1
	Party_invite = false
	Party_show = false
	if (game_get_platform() == "XBOX360") or (game_get_platform() == "XBOX3") then
		if Coop_connect_operation == COOP_ONLINE_JOIN_LIST and game_get_party_member_count() > 1 then
			Party_show = true
		elseif Coop_connect_operation == COOP_INVITE_LIST and game_get_party_member_count() > 1 then
			Party_invite = true
		end
	end

	local allow_filter = (Coop_connect_operation == COOP_ONLINE_JOIN_LIST or Coop_connect_operation == COOP_INVITE_LIST)
	local hint_data = Sr4_invite_hint_data(allow_filter)
	if Party_show == true then
		hint_data[#hint_data + 1] = { CTRL_BUTTON_Y, "MENU_XBOX_PARTY_JOIN" }
		Hint_y_index = #hint_data
	elseif Party_invite == true then
		if game_get_platform() ~= "PC" then
			Input_tracker:add_input("exit", "pause_invite_friends_button_y", 50)
		end
		hint_data[#hint_data + 1] = { CTRL_BUTTON_Y, "MENU_XBOX_PARTY_INVITE" }
		Hint_y_index = #hint_data
	end

	Menu_hint_bar:set_width_max(List_width - HINT_BAR_OFFSET)
	Menu_hint_bar:set_hints(hint_data)
	if game_get_platform() == "PC" and Hint_bar_input_tracker ~= nil then
		Hint_bar_input_tracker:remove_all()
		Menu_hint_bar:add_mouse_inputs("pause_invite_friends", Hint_bar_input_tracker)
		Hint_bar_input_tracker:subscribe(true)
	end
	Menu_hint_bar:set_visible(true)
end'''

INVITE_INIT_NEW = r'''function pause_invite_friends_init()
	--Initialize Header
	Sr4_state.invite_active = true
	Sr4_loc_sync_epoch()
	if Coop_connect_operation == COOP_INVITE_LIST then
		Header_obj:set_text("COOP_MENU_INVITE", List_width)
	elseif Coop_connect_operation == COOP_SYSLINK_JOIN_LIST then
		Header_obj:set_text("MULTI_FIND_GAMES", List_width)
	else
		Header_obj:set_text("MULTI_JOIN_FRIEND", List_width)
	end

	-- Subscribe to the button presses we need
	Input_tracker = Vdo_input_tracker:new()
	Input_tracker:add_input("select", "pause_invite_friends_button_a", 60)
	Input_tracker:add_input("back", "pause_invite_friends_button_b", 60)
	Input_tracker:add_input("alt_select", "pause_invite_friends_button_x", 60)
	Input_tracker:add_input("exit", "pause_invite_friends_button_y", 60)
	Input_tracker:add_input("pause", "pause_invite_friends_button_start", 60)
	Input_tracker:add_input("nav_up", "pause_invite_friends_nav_up", 60)
	Input_tracker:add_input("nav_down", "pause_invite_friends_nav_down", 60)
	Input_tracker:add_input("nav_left", "pause_invite_friends_nav_left", 60)
	Input_tracker:add_input("nav_right", "pause_invite_friends_nav_right", 60)
	-- SR4 Fix: F1 all friends, F2 Steam only, F3 Epic only (combined Join + Invite lists).
	Input_tracker:add_input("scancode", "pause_invite_friends_filter_all", 60, false, 59)
	Input_tracker:add_input("scancode", "pause_invite_friends_filter_steam", 60, false, 60)
	Input_tracker:add_input("scancode", "pause_invite_friends_filter_epic", 60, false, 61)

	build_hint_bar()
	
	--set up the list in twns (SR4 Fix: header moved up to 64, search field at y 118, list at 151)
	local list_back_in = Vdo_tween_object:new("back_in_twn2", Screen_back_in_anim.handle)
	local header_back_in = Vdo_tween_object:new("back_in_twn3", Screen_back_in_anim.handle)
	
	list_back_in:set_property("start_value", 100, 151)
	header_back_in:set_property("start_value", 130, 64)
	
	list_back_in:set_property("end_value", 100, 151)
	header_back_in:set_property("end_value", 130, 64)
	
	--set up the list out twns
	local list_slide_out = Vdo_tween_object:new("screen_slide_out_twn2", Screen_slide_out_anim.handle)
	local header_slide_out = Vdo_tween_object:new("screen_slide_out_twn3", Screen_slide_out_anim.handle)
	
	list_slide_out:set_property("start_value", 100, 151)
	header_slide_out:set_property("start_value", 130, 64)
		
	list_slide_out:set_property("end_value", 100, 151)
	header_slide_out:set_property("end_value", 130, 64)
	
	local list_slide_in = Vdo_tween_object:new("screen_slide_in_twn2", Screen_slide_in_anim.handle)
	local header_slide_in = Vdo_tween_object:new("screen_slide_in_twn3", Screen_slide_in_anim.handle)
	
	list_slide_in:set_property("start_value", 100, 151)
	header_slide_in:set_property("start_value", 130, 64)
	
	list_slide_in:set_property("end_value", 100, 151)
	header_slide_in:set_property("end_value", 130, 64)
	
	--Store some locals to the pause menu common for screen processing.
	menu_common_set_list_style(List, Header_obj, List_width)
	menu_common_set_screen_data(List, Header_obj, Input_tracker, Screen_back_out_anim, Screen_slide_out_anim)
	List:set_visible(false)

	Input_tracker:subscribe(false)
	if game_get_platform() == "PC" then
		Mouse_input_tracker = Vdo_input_tracker:new()
		Mouse_input_tracker:subscribe(false)
		
		Hint_bar_input_tracker = Vdo_input_tracker:new()
		Hint_bar_input_tracker:subscribe(false)
	end

	-- SR4 Fix: friend-list filter crumb (combined Join + Invite lists) + native row colours.
	Sr4_apply_colors()
	if Coop_connect_operation == COOP_ONLINE_JOIN_LIST or Coop_connect_operation == COOP_INVITE_LIST then
		Sr4_update_filter_crumb(true)
	else
		Sr4_update_filter_crumb(false)
	end

	-- SR4 Fix: inline Unicode search box above the list (C overlay) + revision poll.
	if Coop_connect_operation == COOP_INVITE_LIST or Coop_connect_operation == COOP_ONLINE_JOIN_LIST then
		Sr4_search_begin(223, 118, 826, Sr4_search_placeholder())
		Sr4_state.invite_search_active = true
		if Sr4_state.invite_search_thread ~= nil and Sr4_state.invite_search_thread ~= -1 then
			thread_kill(Sr4_state.invite_search_thread)
			Sr4_state.invite_search_thread = -1
		end
		Sr4_state.invite_search_thread = thread_new("pause_invite_friends_search_poll")
	else
		Sr4_state.invite_search_active = false
		Sr4_search_end()
	end

	-- SR4 Fix: refresh the EOS cache for Epic rows, then open the matching overlay.
	if Coop_connect_operation == COOP_INVITE_LIST then
		local invite_channel = Sr4_invite_channel()
		if Sr4_epic_available() then
			Sr4_epic_refresh()
		end
		Sr4_open_overlay_for_channel(invite_channel)
	elseif Coop_connect_operation == COOP_ONLINE_JOIN_LIST then
		if Sr4_epic_available() then
			Sr4_epic_refresh()
		end
	end
	
	if Coop_connect_operation ~= COOP_SYSLINK_JOIN_LIST then
		Network_check_thread = thread_new("pause_invite_check_for_network")
	end
end'''

INVITE_GET_LIST_NEW = r'''function pause_invite_friends_get_list()
	Input_tracker:subscribe(true)
	
	Data = {
		[1] = SEARCHING_OPTION
	}

	List:set_visible(true)
	List:draw_items(Data, 1, List_width, MIN_SCROLL_ITEMS, nil, nil, false)

	Num_friends = 0
	build_hint_bar(true)
	local epic_wait_ticks = 0

	delay(.5) -- Make sure we show that "Searching" message for at least half a second.

	while true do          
		Invite_friends_error = 0
		
		Num_friends = 0
		Data = {}
		local use_native_list = (Coop_connect_operation == COOP_SYSLINK_JOIN_LIST)
		local epic_direct = (not Sr4_is_steam_mode()) and Sr4_epic_available()
		local epic_wait = false
		if Coop_connect_operation ~= COOP_SYSLINK_JOIN_LIST then
			use_native_list = (not epic_direct) and (game_is_pc_epicstore() == true)
			if epic_direct then
				epic_wait = (Sr4_epic_refresh() ~= 1)
			end
		end
		if use_native_list then
			vint_dataresponder_request("coop_list_responder", "pause_invite_friends_populate", 0, Coop_connect_operation)
		end
		if Coop_connect_operation == COOP_ONLINE_JOIN_LIST then
			if epic_direct then
				Num_friends = Sr4_append_epic_friend_rows(Data, Num_friends, "join")
			end
			Num_friends = Sr4_append_steam_friend_rows(Data, Num_friends, "join", true)
		elseif Coop_connect_operation == COOP_INVITE_LIST then
			if epic_direct then
				Num_friends = Sr4_append_epic_friend_rows(Data, Num_friends, "invite")
			end
			Num_friends = Sr4_append_steam_friend_rows(Data, Num_friends, "invite", false)
		end

		if Invite_friends_error ~= 0 then
			if game_get_platform() == "PC" and (game_get_sub_platform() ~= "PCGP") then
				dialog_box_message("MENU_TITLE_WARNING", "MENU_PC_SIGN_IN_ERROR", false, false, "pause_invite_boot_to_main_menu")
			else
				dialog_box_message("MENU_TITLE_WARNING", "MENU_COOP_CONNECTION_ERROR", false, false, "pause_invite_boot_to_main_menu")
			end
			
			Search_thread = -1
			return
		end

		if Num_friends == 0 then
			if epic_wait then
				Data = { [1] = SEARCHING_OPTION }
			elseif Sr4_search_has_query() then
				Data = { [1] = { type = TYPE_BUTTON, label = Sr4_trl("No friends match your search", "Немає друзів за запитом"), id = -1, disabled = true } }
			elseif (Coop_connect_operation == COOP_ONLINE_JOIN_LIST or Coop_connect_operation == COOP_INVITE_LIST) and Sr4_filter_state() ~= "all" then
				Data = { [1] = { type = TYPE_BUTTON, label = Sr4_trl("No friends in this filter (F1: all)", "Немає друзів за фільтром (F1 — усі)"), id = -1, disabled = true } }
			elseif Coop_connect_operation == COOP_INVITE_LIST then
				Data = { [1] = NO_FRIENDS_FOUND_OPTION }
			else
				Data = { [1] = NO_GAMES_FOUND_OPTION }
			end
		end

		pause_invite_friends_update_list_width(#Data)
		local selection = List:get_selection()
		if type(selection) ~= "number" then
			selection = 1
		end
		selection = min(selection, #Data)
		if selection < 1 then
			selection = 1
		end
		--REMOVED true FROM LIST DRAW CALL TO FIX ASSERT JAM 5/3/11
		Sr4_apply_colors()
		List:draw_items(Data, selection, List_width, MIN_SCROLL_ITEMS, nil, false, false)
		build_hint_bar(false)
		
		--do this after we have redrawn the list
		if Mouse_input_tracker ~= nil then
			Mouse_input_tracker:remove_all()
			List:add_mouse_inputs("pause_invite_friends", Mouse_input_tracker)
			Mouse_input_tracker:subscribe(true)
		end
	
		if game_get_platform() == "PC" and (game_get_sub_platform() ~= "PCGP") then -- Only search once on PC
			if epic_wait and epic_wait_ticks < 24 then
				epic_wait_ticks = epic_wait_ticks + 1
				delay(0.15)
			else
				Search_thread = -1
				break
			end
		end
	
		if game_get_platform() == "XBOX3" or (game_get_sub_platform() == "PCGP") then -- HVS_ASL[PRINCE] 05-14-2014: Since it takes a while to do, don't update the list so quickly on the Xbox One
			delay(3.0)
		else
			delay(2.0)
		end

	end
	
	Search_thread = -1
end'''

INVITE_DO_RESPONDER_NEW = r'''function pause_invite_friends_do_responder()
	Num_friends = 0
	Data = { }
	local use_native_list = (Coop_connect_operation == COOP_SYSLINK_JOIN_LIST)
	local epic_direct = (not Sr4_is_steam_mode()) and Sr4_epic_available()
	local epic_wait = false
	if Coop_connect_operation ~= COOP_SYSLINK_JOIN_LIST then
		use_native_list = (not epic_direct) and (game_is_pc_epicstore() == true)
		if epic_direct then
			epic_wait = (Sr4_epic_refresh() ~= 1)
		end
	end
	if use_native_list then
		vint_dataresponder_request("coop_list_responder", "pause_invite_friends_populate", 0, Coop_connect_operation)
	end
	if Coop_connect_operation == COOP_ONLINE_JOIN_LIST then
		if epic_direct then
			Num_friends = Sr4_append_epic_friend_rows(Data, Num_friends, "join")
		end
		Num_friends = Sr4_append_steam_friend_rows(Data, Num_friends, "join", true)
	elseif Coop_connect_operation == COOP_INVITE_LIST then
		if epic_direct then
			Num_friends = Sr4_append_epic_friend_rows(Data, Num_friends, "invite")
		end
		Num_friends = Sr4_append_steam_friend_rows(Data, Num_friends, "invite", false)
	end

	if Num_friends == 0 then
		if epic_wait then
			Data = { [1] = SEARCHING_OPTION }
		elseif Sr4_search_has_query() then
			Data = { [1] = { type = TYPE_BUTTON, label = Sr4_trl("No friends match your search", "Немає друзів за запитом"), id = -1, disabled = true } }
		elseif (Coop_connect_operation == COOP_ONLINE_JOIN_LIST or Coop_connect_operation == COOP_INVITE_LIST) and Sr4_filter_state() ~= "all" then
			Data = { [1] = { type = TYPE_BUTTON, label = Sr4_trl("No friends in this filter (F1: all)", "Немає друзів за фільтром (F1 — усі)"), id = -1, disabled = true } }
		elseif Coop_connect_operation == COOP_INVITE_LIST then
			Data = { [1] = NO_FRIENDS_FOUND_OPTION }
		else
			Data = { [1] = NO_GAMES_FOUND_OPTION }
		end
	end
	
	--Get the selection option from when the menu was last loaded
	pause_invite_friends_update_list_width(#Data)
	local selection = List:get_selection()
	if type(selection) ~= "number" then
		selection = 1
	end
	selection = min(selection, #Data)
	if selection < 1 then
		selection = 1
	end
	--REMOVED true FROM LIST DRAW CALL TO FIX ASSERT JAM 5/3/11
	Sr4_apply_colors()
	List:draw_items(Data, selection, List_width, MIN_SCROLL_ITEMS, nil, false, false)

	build_hint_bar(false)
	
	--UNLOCK INPUT HERE JAM 5/3/11
	Input_tracker:subscribe(true)
	if Mouse_input_tracker ~= nil then
		Mouse_input_tracker:remove_all()
		List:add_mouse_inputs("pause_invite_friends", Mouse_input_tracker)
		Mouse_input_tracker:subscribe(true)
	end
	
	if Hint_bar_input_tracker ~= nil then
		Hint_bar_input_tracker:remove_all()
		Menu_hint_bar:add_mouse_inputs("pause_invite_friends", Hint_bar_input_tracker)
		Hint_bar_input_tracker:subscribe(true)
	end
end'''

INVITE_SEARCH_POLL_NEW = r'''function pause_invite_friends_search_poll()
	-- SR4 Fix: redraw the list when the C search overlay query changes (or the
	-- EOS friends query finishes while a search/redraw was pending).
	local last_rev = Sr4_search_revision()
	local last_status = nil
	while Sr4_state.invite_search_active == true do
		local rev = Sr4_search_revision()
		local status = 1
		if (not Sr4_is_steam_mode()) and Sr4_epic_available() then
			status = Sr4_epic_refresh()
		end
		if rev ~= last_rev or (last_status ~= nil and status ~= last_status) then
			if Coop_connect_operation == COOP_ONLINE_JOIN_LIST or Coop_connect_operation == COOP_INVITE_LIST then
				pause_invite_friends_do_responder()
			end
		end
		last_rev = rev
		last_status = status
		delay(0.15)
	end
	Sr4_state.invite_search_thread = -1
end'''

INVITE_MOUSE_CLICK_NEW = r'''function pause_invite_friends_mouse_click(event, target_handle)
	local hint_index = Menu_hint_bar:get_hint_index(target_handle)
	if hint_index == 1 then
		pause_invite_friends_button_b()
	elseif hint_index ~= 0 then
		if Coop_connect_operation == COOP_ONLINE_JOIN_LIST or Coop_connect_operation == COOP_INVITE_LIST then
			if hint_index == 2 then
				pause_invite_friends_filter_all()
			elseif hint_index == 3 then
				pause_invite_friends_filter_steam()
			elseif hint_index == 4 then
				pause_invite_friends_filter_epic()
			end
		elseif Hint_y_index ~= -1 and hint_index == Hint_y_index then
			pause_invite_friends_button_y()
		elseif Hint_x_index ~= -1 and hint_index == Hint_x_index then
			pause_invite_friends_button_x()
		end
	end

	local new_index = List:get_button_index(target_handle)
	if new_index ~= 0 then
		List:set_selection(new_index)
		pause_invite_friends_button_a()
	end
end'''

INVITE_FILTER_FUNCS = r'''function pause_invite_friends_filter_apply(f)
	if Coop_connect_operation ~= COOP_ONLINE_JOIN_LIST and Coop_connect_operation ~= COOP_INVITE_LIST then
		return
	end
	if Sr4_filter_set ~= nil then
		Sr4_filter_set(f)
	end
	pause_invite_friends_do_responder()
	Sr4_update_filter_crumb(true)
end

function pause_invite_friends_filter_all(event, acceleration)
	if Coop_connect_operation ~= COOP_ONLINE_JOIN_LIST and Coop_connect_operation ~= COOP_INVITE_LIST then
		return
	end
	pause_invite_friends_filter_apply("all")
end

function pause_invite_friends_filter_steam(event, acceleration)
	if Coop_connect_operation ~= COOP_ONLINE_JOIN_LIST and Coop_connect_operation ~= COOP_INVITE_LIST then
		return
	end
	pause_invite_friends_filter_apply("steam")
end

function pause_invite_friends_filter_epic(event, acceleration)
	if Coop_connect_operation ~= COOP_ONLINE_JOIN_LIST and Coop_connect_operation ~= COOP_INVITE_LIST then
		return
	end
	pause_invite_friends_filter_apply("epic")
end'''

INVITE_BUTTON_A_NEW = r'''function pause_invite_friends_button_a(event, acceleration)
	if Tween_done == true then
		--set the screen data to the list data
		Data = List:return_data()
		local current_id = List:get_id()
				
		if current_id == -1 then
			return
		end
		
		if Coop_connect_operation == COOP_INVITE_LIST then
			
			local row = Data[List:get_selection()]
			if row == nil then
				return
			end
			local insert_values = { [0] = Sr4_make_label(row.invite_tag) }
			if row.channel == "steam" then
				if game_is_joinable() == false or sr4fix_steam_invite(row.tag) == false then
					local body = vint_insert_values_in_string("INVITE_FAILED_BODY", insert_values)
					dialog_box_message("INVITE_FAILED_TITLE", body)
				else
					local body = vint_insert_values_in_string("MP_INVITE_SENT_BODY", insert_values)
					dialog_box_message("MP_INVITE_SENT_TITLE", body)
				end
			elseif row.epic_remote == true then
				if game_is_joinable() == false or sr4fix_epic_invite == nil or sr4fix_epic_invite(row.epic_id) == false then
					local body = vint_insert_values_in_string("INVITE_FAILED_BODY", insert_values)
					dialog_box_message("INVITE_FAILED_TITLE", body)
				else
					local body = vint_insert_values_in_string("MP_INVITE_SENT_BODY", insert_values)
					dialog_box_message("MP_INVITE_SENT_TITLE", body)
				end
			else
				local epic_index = row.epic_index
				if epic_index == nil then
					epic_index = List:get_selection() - 1
				end
				if game_can_send_player_invite(epic_index) == false then
					local body = vint_insert_values_in_string("INVITE_FAILED_BODY", insert_values)
					dialog_box_message("INVITE_FAILED_TITLE", body)
					return
				end
				
				if game_send_pause_menu_player_invite(epic_index) == true and game_is_joinable() then -- offset index by 1
					local body = vint_insert_values_in_string("MP_INVITE_SENT_BODY", insert_values)
					dialog_box_message("MP_INVITE_SENT_TITLE", body)
				else
					local body = vint_insert_values_in_string("INVITE_FAILED_BODY", insert_values)
					dialog_box_message("INVITE_FAILED_TITLE", body)
				end
			end
			
			if Exit_after_closing == true then
				menu_common_transition_pop(3)
			end
		elseif Coop_connect_operation == COOP_ONLINE_JOIN_LIST then
		
			local row = Data[List:get_selection()]
			if row == nil then
				return
			end
			local insert_values = { [0] = Sr4_make_label(row.invite_tag) }
			if row.channel == "steam" then
				if sr4fix_steam_can_join(row.tag) == false then
					local body = vint_insert_values_in_string("INVITE_FAILED_BODY", insert_values)
					dialog_box_message("INVITE_FAILED_TITLE", body)
					return
				end
				local has_seen_cal_screen = pause_menu_has_seen_display_cal_screen()
				if has_seen_cal_screen then
					pause_invite_friends_lock_input(true)
					Sr4_state.pending_join_kind = ""
					Sr4_state.pending_join_tag = ""
					Sr4_join_steam_friend(row.tag)
				else
					Sr4_state.pending_join_kind = "steam"
					Sr4_state.pending_join_tag = row.tag
					Join_friend_after_display = List:get_selection() - 1
					push_screen("pause_options_display_cal")
				end
			elseif row.epic_remote == true then
				if sr4fix_epic_can_join == nil or sr4fix_epic_can_join(row.epic_id) == false then
					local body = vint_insert_values_in_string("INVITE_FAILED_BODY", insert_values)
					dialog_box_message("INVITE_FAILED_TITLE", body)
					return
				end
				local has_seen_cal_screen = pause_menu_has_seen_display_cal_screen()
				if has_seen_cal_screen then
					pause_invite_friends_lock_input(true)
					Sr4_state.pending_join_kind = ""
					Sr4_state.pending_join_tag = ""
					Sr4_join_epic_friend(row.epic_id)
				else
					Sr4_state.pending_join_kind = "epic"
					Sr4_state.pending_join_tag = row.epic_id
					Join_friend_after_display = List:get_selection() - 1
					push_screen("pause_options_display_cal")
				end
			else
				local epic_index = row.epic_index
				if epic_index == nil then
					epic_index = List:get_selection() - 1
				end
				if game_get_platform() ~= "NX64" and game_get_sub_platform() ~= "PCGP" -- DSFL jfk: Added this check because on Switch we can never send invites.
						and game_can_send_player_invite(epic_index) == false then
					local body = vint_insert_values_in_string("INVITE_FAILED_BODY", insert_values)
					dialog_box_message("INVITE_FAILED_TITLE", body)
					return
				end
			
				local has_seen_cal_screen = pause_menu_has_seen_display_cal_screen()
				if has_seen_cal_screen then
					if game_get_platform() == "XBOX3" then -- HVS_ASL[PRINCE] 05-14-2014: Don't lock the input on the Xbox One since we are using the shell UI and have no idea what the user actually does.
						
					else
						pause_invite_friends_lock_input(true)
					end
					Sr4_state.pending_join_kind = ""
					Sr4_state.pending_join_tag = ""
					game_main_menu_join_friend_in_progress(epic_index);
				else
					Sr4_state.pending_join_kind = ""
					Sr4_state.pending_join_tag = ""
					Join_friend_after_display = epic_index
					push_screen("pause_options_display_cal")
				end
			end
			
		elseif Coop_connect_operation == COOP_SYSLINK_JOIN_LIST then
			game_join_syslink_game(current_id)
		end
	
	end
end'''

INVITE_REFRESH_NEW = r'''function pause_invite_refresh_syslink(quick_refresh)
	local fast_online_join = (game_get_platform() == "PC" and Coop_connect_operation == COOP_ONLINE_JOIN_LIST)
	if not fast_online_join then
		game_start_find_syslink_servers()
		Started_syslink_search = true
	end
	
	Data = {
		[1] = SEARCHING_OPTION
	}
	pause_invite_friends_update_list_width(#Data)
	List:draw_items(Data, 1, List_width, MIN_SCROLL_ITEMS, nil, nil, false)
	List:set_visible(true)

	local hint_data = {
		{CTRL_MENU_BUTTON_B, "MENU_BACK"},
	}
	
	Menu_hint_bar:set_width_max(List_width - HINT_BAR_OFFSET)
	Menu_hint_bar:set_hints(hint_data)  
	Hint_y_index = -1
	Hint_x_index = -1

	--REMOVED quick_refresh FROM LIST DRAW CALL TO FIX ASSERT JAM 5/3/11
	pause_invite_friends_update_list_width(#Data)
	List:draw_items(Data, 1, List_width, MIN_SCROLL_ITEMS, nil, false, false)
	
	Input_tracker:subscribe(true)
	if Mouse_input_tracker ~= nil then
		Mouse_input_tracker:remove_all()
		List:add_mouse_inputs("pause_invite_friends", Mouse_input_tracker)
		Mouse_input_tracker:subscribe(true)
	end
	
	if Hint_bar_input_tracker ~= nil then
		Hint_bar_input_tracker:remove_all()
		Menu_hint_bar:add_mouse_inputs("pause_invite_friends", Hint_bar_input_tracker)
		Hint_bar_input_tracker:subscribe(true)
	end

	if fast_online_join then
		delay(0.25)
		pause_invite_friends_do_responder()
		Search_thread = -1
		return
	end
	
	delay(SYSLINK_UPDATE_DELAY)
	
	pause_invite_friends_do_responder()

	-- Does not live update.
	game_stop_find_syslink_servers()	
	Started_syslink_search = false
	
	Search_thread = -1
end'''

INVITE_EXITED_NEW = r'''function pause_invite_friends_exited()
	Sr4_state.invite_active = false
	thread_kill(Network_check_thread)
	Network_check_thread = -1

	-- SR4 Fix: hide/clear the inline search overlay and stop the revision poll.
	Sr4_search_end()
	Sr4_state.invite_search_active = false
	if Sr4_state.invite_search_thread ~= nil and Sr4_state.invite_search_thread ~= -1 then
		thread_kill(Sr4_state.invite_search_thread)
		Sr4_state.invite_search_thread = -1
	end

	--cleanup hintbar...
	Menu_hint_bar:set_width_max(nil)
	if Search_thread ~= -1 then
		thread_kill(Search_thread)
		Search_thread = -1
	end
	
	if Started_syslink_search == true then
		game_stop_find_syslink_servers();
	end

	if Mouse_input_tracker ~= nil then
		Mouse_input_tracker:subscribe(false)
	end

	List:enable_toggle_input(false)
	
	--used by screen
	--set up the list in twns
	local list_back_in = Vdo_tween_object:new("back_in_twn2", Screen_back_in_anim.handle)
	local header_back_in = Vdo_tween_object:new("back_in_twn3", Screen_back_in_anim.handle)
	
	--used by screen
	--set up the list out twns
	local list_slide_out = Vdo_tween_object:new("screen_slide_out_twn2", Screen_slide_out_anim.handle)
	local header_slide_out = Vdo_tween_object:new("screen_slide_out_twn3", Screen_slide_out_anim.handle)
	
	local list_back_out = Vdo_tween_object:new("back_out_twn3", Screen_back_out_anim.handle)
	local header_back_out = Vdo_tween_object:new("back_out_twn2", Screen_back_out_anim.handle)
	
	
	local list_slide_in = Vdo_tween_object:new("screen_slide_in_twn2", Screen_slide_in_anim.handle)
	local header_slide_in = Vdo_tween_object:new("screen_slide_in_twn3", Screen_slide_in_anim.handle)
	
	-- SR4 Fix: return to the compact pause co-op anchors (121/64) when that
	-- screen is open underneath; native 267/210 for every other caller.
	local back_y = Sr4_coop_back_y()
	local back_header_y = Sr4_coop_back_header_y()
	
	list_slide_in:set_property("start_value", 100, back_y)
	header_slide_in:set_property("start_value", 130, back_header_y)
	
	list_slide_in:set_property("end_value", 100, back_y)
	header_slide_in:set_property("end_value", 130, back_header_y)
	
	list_back_in:set_property("start_value", 100, back_y)
	header_back_in:set_property("start_value", 130, back_header_y)
	
	list_back_in:set_property("end_value", 100, back_y)
	header_back_in:set_property("end_value", 130, back_header_y)

	list_slide_out:set_property("start_value", 100, back_y)
	header_slide_out:set_property("start_value", 130, back_header_y)
	
	list_slide_out:set_property("end_value", 100, back_y)
	header_slide_out:set_property("end_value", 130, back_header_y)
	
	list_back_out:set_property("start_value", 100, back_y)
	header_back_out:set_property("start_value", 130, back_header_y)
	
	list_back_out:set_property("end_value", 100, back_y)
	header_back_out:set_property("end_value", 130, back_header_y)
	
	-- Nuke all button subscriptions
	Input_tracker:subscribe(false)
end'''

INVITE_BUTTON_B_NEW = r'''function pause_invite_friends_button_b(event, acceleration)
	if Tween_done == true then
		--pass off the input to the list
		List:button_b()
	
		--set up the list out twns
		local list_slide_out = Vdo_tween_object:new("screen_slide_out_twn2", Screen_slide_out_anim.handle)
		local header_slide_out = Vdo_tween_object:new("screen_slide_out_twn3", Screen_slide_out_anim.handle)
		
		list_slide_out:set_property("start_value", 100, 151)
		header_slide_out:set_property("start_value", 130, 64)
		
		list_slide_out:set_property("end_value", 100, 151)
		header_slide_out:set_property("end_value", 130, 64)
		
		local list_slide_in = Vdo_tween_object:new("screen_slide_in_twn2", Screen_slide_in_anim.handle)
		local header_slide_in = Vdo_tween_object:new("screen_slide_in_twn3", Screen_slide_in_anim.handle)
		
		-- SR4 Fix: slide back into the compact pause co-op layout when it is
		-- the screen underneath (native 267/210 otherwise).
		local back_y = Sr4_coop_back_y()
		local back_header_y = Sr4_coop_back_header_y()
		list_slide_in:set_property("start_value", 100, back_y)
		header_slide_in:set_property("start_value", 130, back_header_y)
	
		list_slide_in:set_property("end_value", 100, back_y)
		header_slide_in:set_property("end_value", 130, back_header_y)
	
		Input_tracker:subscribe(false)
		if Mouse_input_tracker ~= nil then
			Mouse_input_tracker:subscribe(false)
		end
		if Exit_after_closing == true then
			menu_common_transition_pop(3)
		else
			--Remove current menu from the stack
			menu_common_stack_remove()
			menu_common_transition_pop(1)
		end
	end
end'''

INVITE_LOC_REFRESH_NEW = r'''-- Deferred next-tick relayout for the invite/friend-list screen after a live
-- language switch (only acts while this screen is open). Re-applies the
-- localized header, native hint bar (width_max + hints), filter crumb and the
-- inline search placeholder through their existing native paths.
function Sr4_invite_loc_refresh()
	if Sr4_state.invite_active ~= true then
		return
	end
	if Header_obj == nil or List == nil then
		return
	end
	if Coop_connect_operation == COOP_INVITE_LIST then
		Header_obj:set_text("COOP_MENU_INVITE", List_width)
	elseif Coop_connect_operation == COOP_SYSLINK_JOIN_LIST then
		Header_obj:set_text("MULTI_FIND_GAMES", List_width)
	else
		Header_obj:set_text("MULTI_JOIN_FRIEND", List_width)
	end
	build_hint_bar()
	if Coop_connect_operation == COOP_ONLINE_JOIN_LIST or Coop_connect_operation == COOP_INVITE_LIST then
		Sr4_update_filter_crumb(true)
	else
		Sr4_update_filter_crumb(false)
	end
	if Sr4_state.invite_search_active == true then
		Sr4_search_show(223, 118, 826, Sr4_search_placeholder())
	end
end'''

GAME_LOBBY_PATCHES = [
    # SR4 Fix: F1 all friends, F2 Steam only, F3 Epic only (merged lobby invite list).
    (
        '''\tInput_tracker:add_input("nav_right", \t"game_lobby_nav_right", \t\t50)
''',
        '''\tInput_tracker:add_input("nav_right", \t"game_lobby_nav_right", \t\t50)
\tInput_tracker:add_input("scancode", "game_lobby_filter_all", 50, false, 59)
\tInput_tracker:add_input("scancode", "game_lobby_filter_steam", 50, false, 60)
\tInput_tracker:add_input("scancode", "game_lobby_filter_epic", 50, false, 61)
''',
    ),
    # SR4 Fix (issue 13): remote player names inserted into spinner tags must be
    # compact-wide 0x81 blobs; vint_insert_values_in_string widens raw UTF-8
    # byte-by-byte as Latin-1 (mojibake for Cyrillic/CJK names).  Only the
    # substituted value is wrapped; the template tags stay raw.
    (
        '\tlocal values = { [0] = game_lobby_get_remote_player_name(), }\n\tlocal tag = nil',
        '\tlocal values = { [0] = Sr4_make_label(game_lobby_get_remote_player_name()), }\n\tlocal tag = nil',
    ),
    (
        '\tlocal values = { [0] = game_lobby_get_remote_player_name(), }\n\tlocal tag = vint_insert_values_in_string("COOP_LOBBY_LEFT", values)',
        '\tlocal values = { [0] = Sr4_make_label(game_lobby_get_remote_player_name()), }\n\tlocal tag = vint_insert_values_in_string("COOP_LOBBY_LEFT", values)',
    ),
    (
        '\t\t\tlocal values = { [0] = game_lobby_get_remote_player_name() }\n\t\t\tlocal tag = vint_insert_values_in_string("COOP_LOBBY_WAITING_FOR_HOST", values)',
        '\t\t\tlocal values = { [0] = Sr4_make_label(game_lobby_get_remote_player_name()) }\n\t\t\tlocal tag = vint_insert_values_in_string("COOP_LOBBY_WAITING_FOR_HOST", values)',
    ),
]

GAME_LOBBY_HINT_BAR_NEW = r'''local function build_hint_bar(show_invite_friends)
	if game_get_platform() == "PC" then
		Hint_bar_mouse_input_tracker:subscribe(false)
		Hint_bar_mouse_input_tracker:remove_all()
	end

	Show_partner_gamercard = false
	Party_invite = false

	if show_invite_friends then
		-- SR4 Fix: native hint bar for the merged invite sub-view: Esc BACK plus
		-- F1 ALL / F2 STEAM / F3 EPIC (combined Steam + Epic rows).
		local hint_data = Sr4_invite_hint_data(true)
		if (game_get_platform() == "XBOX360" or game_get_platform() == "XBOX3") and game_get_party_member_count() > 1 then
			hint_data[#hint_data + 1] = { CTRL_BUTTON_Y, "MENU_XBOX_PARTY_INVITE" }
			Party_invite = true
		end
		Hint_bar:set_hints(hint_data)
		Hint_bar:set_visible(true)
	else
		Hint_bar:set_visible(false)
		if (Connected or not game_get_is_host()) and game_is_syslink() == false and not game_is_pc_epicstore() and not Sr4_is_steam_mode() then
			local hint_data = {
				{CTRL_BUTTON_X, "PLT_MENU_VIEW_PARTNER_GAMERCARD"},
			}
			Show_partner_gamercard = true
			Hint_bar:set_hints(hint_data)
			Hint_bar:set_visible(true)
		end
	end

	if game_get_platform() == "PC" then
		Hint_bar:set_highlight(0)
		Hint_bar:add_mouse_inputs( "game_lobby", Hint_bar_mouse_input_tracker, 1000)
		Hint_bar_mouse_input_tracker:subscribe(true)
	end
end'''

GAME_LOBBY_CLEANUP_NEW = r'''function game_lobby_cleanup()
	Sr4_state.lobby_active = false
	if Invite_show_thread ~= -1 then
		thread_kill(Invite_show_thread)
		Invite_show_thread = -1
	end
	Sr4_state.lobby_search_active = false
	if Sr4_state.lobby_search_thread ~= nil and Sr4_state.lobby_search_thread ~= -1 then
		thread_kill(Sr4_state.lobby_search_thread)
		Sr4_state.lobby_search_thread = -1
	end
	Sr4_search_end()
	game_peg_unload("ui_bms_lobby_coop")
	
	pause_map_restore()
end'''

GAME_LOBBY_SHOW_MAIN_NEW = r'''function game_lobby_show_main()
	if Invite_show_thread ~= -1 then
		thread_kill(Invite_show_thread)
		Invite_show_thread = -1
	end
	-- SR4 Fix: stop the invite search poll and hide the inline search box.
	Sr4_state.lobby_search_active = false
	if Sr4_state.lobby_search_thread ~= nil and Sr4_state.lobby_search_thread ~= -1 then
		thread_kill(Sr4_state.lobby_search_thread)
		Sr4_state.lobby_search_thread = -1
	end
	Sr4_search_end()
	In_invite = false	
	
	Num_friends = 0
	Party_invite = false

	build_hint_bar()
	
	Back_callback = -1	-- No back from here
	Data = Lobby_data
	Game_lobby_list:draw_items(Data, 1, LOBBY_LIST_WIDTH, LOBBY_LIST_MAX_ITEMS, LIST_FONT_SCALE, LOBBY_LIST_FORCE_SCALE, false)
	
	if Mouse_input_tracker ~= 0 then
		Mouse_input_tracker:subscribe(false)
		Mouse_input_tracker:remove_all()
		Game_lobby_list:add_mouse_inputs("game_lobby", Mouse_input_tracker)
		Mouse_input_tracker:subscribe(true)
	end

	Menu_has_shown = true
end'''

GAME_LOBBY_FILTER_FUNCS = r'''function game_lobby_filter_apply(f)
	if In_invite ~= true then
		return
	end
	if Sr4_filter_set ~= nil then
		Sr4_filter_set(f)
	end
	-- SR4 Fix: rebuild the invite rows with the active channel filter/search,
	-- keeping the same merged source as the retrieve loop ("merged" = filtered both).
	Data = { }
	Num_friends = 0
	local epic_direct = (not Sr4_is_steam_mode()) and Sr4_epic_available()
	local epic_wait = false
	if epic_direct then
		epic_wait = (Sr4_epic_refresh() ~= 1)
	end
	if game_is_pc_epicstore() == true and not epic_direct then
		vint_dataresponder_request("coop_list_responder", "game_lobby_invite_populate", 0, COOP_INVITE_LIST)
	end
	if epic_direct then
		Num_friends = Sr4_append_epic_friend_rows(Data, Num_friends, "merged")
	end
	Num_friends = Sr4_append_steam_friend_rows(Data, Num_friends, "merged", false)
	if Num_friends == 0 then
		if epic_wait then
			Data = { [1] = { type = TYPE_BUTTON, label = "MENU_SEARCHING", id = -1, disabled = true }, }
		elseif Sr4_search_has_query() then
			Data = { [1] = { type = TYPE_BUTTON, label = Sr4_trl("No friends match your search", "Немає друзів за запитом"), id = -1, disabled = true }, }
		elseif Sr4_filter_state() ~= "all" then
			Data = { [1] = { type = TYPE_BUTTON, label = Sr4_trl("No friends in this filter (F1: all)", "Немає друзів за фільтром (F1 — усі)"), id = -1, disabled = true }, }
		else
			Data = { [1] = { type = TYPE_BUTTON, label = "MENU_NO_FRIENDS_FOUND", id = -1, disabled = true } }
		end
	end
	local current_index = 1
	if Num_friends > 0 then
		current_index = min(Game_lobby_list:get_selection(), Num_friends)
	end
	if current_index < 1 then
		current_index = 1
	end
	Sr4_apply_colors()
	Game_lobby_list:draw_items(Data, current_index, LOBBY_LIST_WIDTH, LOBBY_LIST_MAX_ITEMS, LIST_FONT_SCALE, LOBBY_LIST_FORCE_SCALE, false)
	build_hint_bar(true)
	if Mouse_input_tracker ~= 0 and Mouse_input_tracker ~= nil then
		Mouse_input_tracker:subscribe(false)
		Mouse_input_tracker:remove_all()
		Game_lobby_list:add_mouse_inputs("game_lobby", Mouse_input_tracker)
		Mouse_input_tracker:subscribe(true)
	end
end

function game_lobby_filter_all(event, acceleration)
	if In_invite ~= true then
		return
	end
	game_lobby_filter_apply("all")
end

function game_lobby_filter_steam(event, acceleration)
	if In_invite ~= true then
		return
	end
	game_lobby_filter_apply("steam")
end

function game_lobby_filter_epic(event, acceleration)
	if In_invite ~= true then
		return
	end
	game_lobby_filter_apply("epic")
end
'''

GAME_LOBBY_RETRIEVE_INVITE_NEW = r'''function game_lobby_retrieve_invite()
	-- SR4 Fix: merged (filterable/searchable) invite list populated from the
	-- Steam + EOS-direct Epic bridge rows, falling back to the native list
	-- when running on the Epic store without the direct bridge.
	Data = {	[1] = { type = TYPE_BUTTON, label = "MENU_SEARCHING", id = -1,	disabled = true }, 	}
	Game_lobby_list:draw_items(Data, 1, LOBBY_LIST_WIDTH, LOBBY_LIST_MAX_ITEMS, LIST_FONT_SCALE, LOBBY_LIST_FORCE_SCALE, false)

	Num_friends = 0
	build_hint_bar(true)

	local epic_wait_ticks = 0
	delay(.5) -- Make sure we show that "Searching" message for at least half a second.

	while In_invite == true do
		Data = { }
		Num_friends = 0
		local epic_direct = (not Sr4_is_steam_mode()) and Sr4_epic_available()
		local epic_wait = false
		if epic_direct then
			epic_wait = (Sr4_epic_refresh() ~= 1)
		end
		if game_is_pc_epicstore() == true and not epic_direct then
			vint_dataresponder_request("coop_list_responder", "game_lobby_invite_populate", 0, COOP_INVITE_LIST)
		end
		if epic_direct then
			Num_friends = Sr4_append_epic_friend_rows(Data, Num_friends, "merged")
		end
		Num_friends = Sr4_append_steam_friend_rows(Data, Num_friends, "merged", false)

		if Num_friends == 0 then
			if epic_wait then
				Data = { [1] = { type = TYPE_BUTTON, label = "MENU_SEARCHING", id = -1, disabled = true }, }
			elseif Sr4_search_has_query() then
				Data = { [1] = { type = TYPE_BUTTON, label = Sr4_trl("No friends match your search", "Немає друзів за запитом"), id = -1, disabled = true }, }
			elseif Sr4_filter_state() ~= "all" then
				Data = { [1] = { type = TYPE_BUTTON, label = Sr4_trl("No friends in this filter (F1: all)", "Немає друзів за фільтром (F1 — усі)"), id = -1, disabled = true }, }
			else
				Data = { [1] = { type = TYPE_BUTTON, label = "MENU_NO_FRIENDS_FOUND", id = -1, disabled = true }, }
			end
		end

		local current_index = 1
		if Num_friends > 0 then
			current_index = min(Game_lobby_list:get_selection(), Num_friends)
		end
		if current_index < 1 then
			current_index = 1
		end
		Sr4_apply_colors()
		Game_lobby_list:draw_items(Data, current_index, LOBBY_LIST_WIDTH, LOBBY_LIST_MAX_ITEMS, LIST_FONT_SCALE, LOBBY_LIST_FORCE_SCALE, false)
		
		build_hint_bar(true)
		Input_tracker:subscribe(true)
		if Mouse_input_tracker ~= 0 then
			Mouse_input_tracker:subscribe(false)
			Mouse_input_tracker:remove_all()
			Game_lobby_list:add_mouse_inputs("game_lobby", Mouse_input_tracker)
			Mouse_input_tracker:subscribe(true)
		end
		
		if epic_wait and epic_wait_ticks < 24 then
			epic_wait_ticks = epic_wait_ticks + 1
			delay(0.15)
		else
			delay(2.0)
		end
	end
	
	-- Clear thread
	Invite_show_thread = -1
end'''

GAME_LOBBY_BUTTON_X_NEW = r'''function game_lobby_button_x(event, acceleration)
	if In_invite == true then
		return
	end
	if Game_lobby_list:list_is_playing() == false then
		local current_index = Game_lobby_list:get_selection()

		if Data[current_index].on_alt_select ~= nil then
			Data[current_index].on_alt_select()
		elseif Show_partner_gamercard then -- only show the gamercard while on the top menu
			game_show_coop_partner_gamercard()
		end
	end
end'''

GAME_LOBBY_MOUSE_CLICK_NEW = r'''function game_lobby_mouse_click(event, target_handle, mouse_x, mouse_y)
	if Game_lobby_list:list_is_playing() == false then
		local hint_index = Hint_bar:get_hint_index(target_handle)
		if hint_index ~= 0 then
			if In_invite == true then
				if hint_index == 1 then
					game_lobby_button_b()
				elseif hint_index == 2 then
					game_lobby_filter_all()
				elseif hint_index == 3 then
					game_lobby_filter_steam()
				elseif hint_index == 4 then
					game_lobby_filter_epic()
				end
			else
				game_lobby_button_x()
			end
			return
		end
		
		local new_index = Game_lobby_list:get_button_index(target_handle)
		if new_index ~= 0 then
			Game_lobby_list:set_selection(new_index)
			game_lobby_button_a()
		end
		
		local current_index = Game_lobby_list:get_selection()
		if Game_lobby_list:is_left_arrow(target_handle) then
			Game_lobby_list:move_slider(-1)
			if Data[current_index].on_change ~= nil then
				Data[current_index].on_change()
			end
		elseif Game_lobby_list:is_right_arrow(target_handle) then
			Game_lobby_list:move_slider(1)
			if Data[current_index].on_change ~= nil then
				Data[current_index].on_change()
			end
		end
		if Game_lobby_list:is_slider(target_handle) then
			Game_lobby_list:move_slider(0, mouse_x)
			if Data[current_index].on_change ~= nil then
				Data[current_index].on_change()
			end
		end
	end
end'''

GAME_LOBBY_SEARCH_POLL_NEW = r'''function game_lobby_search_poll()
	-- SR4 Fix: redraw the lobby invite list when the C search overlay query
	-- changes (or the EOS friends query finishes while a redraw was pending).
	local last_rev = Sr4_search_revision()
	local last_status = nil
	while Sr4_state.lobby_search_active == true do
		local rev = Sr4_search_revision()
		local status = 1
		if (not Sr4_is_steam_mode()) and Sr4_epic_available() then
			status = Sr4_epic_refresh()
		end
		if rev ~= last_rev or (last_status ~= nil and status ~= last_status) then
			if In_invite == true then
				game_lobby_filter_apply(Sr4_filter_state())
			end
		end
		last_rev = rev
		last_status = status
		delay(0.15)
	end
	Sr4_state.lobby_search_thread = -1
end'''

GAME_LOBBY_LOC_REFRESH_NEW = r'''-- Deferred next-tick relayout for the lobby screen after a live language
-- switch (only acts while this screen is open). Re-runs the active view's
-- native draw/measure + hint bar + inline search placeholder.
function Sr4_lobby_loc_refresh()
	if Sr4_state.lobby_active ~= true then
		return
	end
	if Game_lobby_list == nil or Hint_bar == nil then
		return
	end
	if In_invite == true then
		game_lobby_filter_apply(Sr4_filter_state())
		if Sr4_state.lobby_search_active == true then
			Sr4_search_show(223, 107, 470, Sr4_search_placeholder())
		end
	else
		game_lobby_show_main()
	end
end'''

GAME_LOBBY_SHOW_INVITE_NEW = r'''function game_lobby_show_invite()
	In_invite = true
	-- SR4 Fix: inline Unicode search box above the lobby invite list + poll.
	Sr4_search_begin(223, 107, 470, Sr4_search_placeholder())
	Sr4_state.lobby_search_active = true
	if Sr4_state.lobby_search_thread ~= nil and Sr4_state.lobby_search_thread ~= -1 then
		thread_kill(Sr4_state.lobby_search_thread)
		Sr4_state.lobby_search_thread = -1
	end
	Sr4_state.lobby_search_thread = thread_new("game_lobby_search_poll")
	if Invite_show_thread == -1 then
		-- SR4 Fix: refresh the EOS friends cache and open the overlay matching the active online channel.
		if Sr4_epic_available() then
			Sr4_epic_refresh()
		end
		Sr4_open_overlay_for_channel(Sr4_lobby_invite_channel())
		Invite_show_thread = thread_new("game_lobby_retrieve_invite")
	end
end'''

GAME_LOBBY_POPULATE_NEW = r'''function game_lobby_invite_populate(name, id, invite_tag, invite_flags)
	if In_invite == true then	-- HVS_JRS 11/25/2014 only populate invite when In_invite == true
		Num_friends = Num_friends + 1
		Data[Num_friends] = { type = TYPE_BUTTON, label = Sr4_make_label(name, " (Epic)"), raw_label = name, on_select = game_lobby_invite_friend, on_alt_select = game_lobby_view_gamercard, id = (Num_friends - 1), invite_flags = invite_flags, invite_tag = invite_tag, channel = "epic", epic_index = (Num_friends - 1) }
	end
end'''

GAME_LOBBY_INVITE_FRIEND_NEW = r'''function game_lobby_invite_friend()
	local selection = Game_lobby_list:get_selection()
	local row = Data[selection]
	if row == nil then
		return
	end
	local insert_values = { [0] = Sr4_make_label(row.invite_tag or row.label) }
	local body = vint_insert_values_in_string("MP_INVITE_SENT_BODY", insert_values)

	if row.channel == "steam" then
		if game_is_joinable() == false or sr4fix_steam_invite(row.tag) == false then
			local fail_body = vint_insert_values_in_string("INVITE_FAILED_BODY", insert_values)
			dialog_box_message("INVITE_FAILED_TITLE", fail_body)
			return
		end
		dialog_box_message("MP_INVITE_SENT_TITLE", body)
		return
	end

	if row.epic_remote == true then
		if game_is_joinable() == false or sr4fix_epic_invite == nil or sr4fix_epic_invite(row.epic_id) == false then
			local fail_body = vint_insert_values_in_string("INVITE_FAILED_BODY", insert_values)
			dialog_box_message("INVITE_FAILED_TITLE", fail_body)
			return
		end
		dialog_box_message("MP_INVITE_SENT_TITLE", body)
		return
	end

	local friend_index = row.epic_index
	if friend_index == nil then
		friend_index = Game_lobby_list:get_id()
	end
	if game_can_send_player_invite(friend_index) == false then
		return
	end

	game_send_pause_menu_player_invite(friend_index) -- offset index by 1
	dialog_box_message("MP_INVITE_SENT_TITLE", body)
end'''

# Steam rows appended by Sr4_append_steam_friend_rows carry no on_select, and the
# lobby list's button A only calls Data[current_index].on_select().  Route a
# Steam-row activation to game_lobby_invite_friend() explicitly; native (Epic)
# rows still go through their on_select.  Only this screen relies on on_select,
# so the change stays local to game_lobby.lua.
GAME_LOBBY_BUTTON_A_NEW = r'''function game_lobby_button_a(event, acceleration)
	if Game_lobby_list:list_is_playing() == false then
		local current_id = Game_lobby_list:get_id()
		local current_index = Game_lobby_list:get_selection()

		if Data[current_index] == nil then
			return
		end
		
		--Do something different on our toggle options...
		if Data[current_index].type == TYPE_TOGGLE then
			-- Move highlight right
			Game_lobby_list:move_slider(1)
			if Data[current_index].on_change ~= nil then
				Data[current_index].on_change()
			end
			return
		end
		
		if Data[current_index].on_select ~= nil then
			if Data[current_index].set_back_callback ~= nil then
				Back_callback = Data[current_index].set_back_callback
			end
			Data[current_index].on_select()
		elseif Data[current_index].channel == "steam" or Data[current_index].epic_remote == true then
			-- Bridge-appended Steam/Epic rows carry no on_select.
			game_lobby_invite_friend()
		end
	end
end'''

DISPLAY_CAL_PATCHES = [
    (
        '''\t\t\tgame_main_menu_join_friend_in_progress(Join_friend_after_display);
\t\t\treturn
''',
        '''\t\t\tif Sr4_state.pending_join_kind == "steam" then
\t\t\t\tlocal pending_join_tag = Sr4_state.pending_join_tag
\t\t\t\tSr4_state.pending_join_kind = ""
\t\t\t\tSr4_state.pending_join_tag = ""
\t\t\t\tSr4_join_steam_friend(pending_join_tag)
\t\t\telseif Sr4_state.pending_join_kind == "epic" then
\t\t\t\tlocal pending_join_epic_id = Sr4_state.pending_join_tag
\t\t\t\tSr4_state.pending_join_kind = ""
\t\t\t\tSr4_state.pending_join_tag = ""
\t\t\t\tSr4_join_epic_friend(pending_join_epic_id)
\t\t\telse
\t\t\t\tSr4_state.pending_join_kind = ""
\t\t\t\tSr4_state.pending_join_tag = ""
\t\t\t\tgame_main_menu_join_friend_in_progress(Join_friend_after_display);
\t\t\tend
\t\t\treturn
''',
    ),
    (
        '''\t\tmenu_common_stack_remove()
\t\tif Join_friend_after_display ~= -1 then
\t\t\tmenu_common_transition_pop(2)
\t\telse
\t\t\tmenu_common_transition_pop(1)
\t\tend
''',
        '''\t\tmenu_common_stack_remove()
\t\tif Join_friend_after_display ~= -1 then
\t\t\tSr4_state.pending_join_kind = ""
\t\t\tSr4_state.pending_join_tag = ""
\t\t\tmenu_common_transition_pop(2)
\t\telse
\t\t\tmenu_common_transition_pop(1)
\t\tend
''',
    ),
]

PAUSE_COOP_ID_PATCH = (
    '''local ID_DISABLE_XPLAY          = 7 -- DSFL p.wuttke: Option to disable cross-play for Epic build
''',
    '''local ID_DISABLE_XPLAY          = 7 -- DSFL p.wuttke: Option to disable cross-play for Epic build
local ID_CFG_MODE               = 10 -- SR4 Fix: sr4fix.ini online mode
local ID_CFG_STABILITY          = 11 -- SR4 Fix: sr4fix.ini stability patches
local ID_CFG_LOADING            = 12 -- SR4 Fix: sr4fix.ini loading patches
local ID_CFG_LOADING_ASYNC      = 13 -- SR4 Fix: sr4fix.ini async loading patches
local ID_CFG_DIAGNOSTICS        = 14 -- SR4 Fix: sr4fix.ini diagnostics
local ID_CFG_VERBOSE            = 15 -- SR4 Fix: sr4fix.ini verbose log (live)
''',
)

PAUSE_COOP_HELPERS_PATCH = (
    '''local Co_op_monitor_thread_h = -1
''',
    r'''local Co_op_monitor_thread_h = -1

-- BEGIN SR4 Fix: in-game sr4fix.ini settings (staged, F2 Apply) + combined
-- Steam/Epic invite row. Local helpers are defined after all file locals so
-- they close over Data / List / Input_tracker / Mouse_input_tracker /
-- Screen_width.
local function Sr4_cfg_values(key)
	if key == "mode" then
		-- Only offer backends that are actually available (auto always works).
		local vals = { "auto" }
		if Sr4_is_steam_mode() or Sr4_steam_available() then
			vals[#vals + 1] = "steam"
		end
		if Sr4_eos_available() then
			vals[#vals + 1] = "eos"
		end
		return vals
	end
	return { "0", "1" }
end

local function Sr4_cfg_display(key, vals)
	local out = {}
	for i = 1, #vals do
		local v = vals[i]
		if key == "mode" then
			if v == "steam" then
				out[i] = "STEAM"
			elseif v == "eos" then
				out[i] = "EOS / EPIC"
			else
				out[i] = Sr4_trl("AUTO", "АВТО")
			end
		else
			if v == "1" then
				out[i] = Sr4_trl("ON", "УВІМК.")
			else
				out[i] = Sr4_trl("OFF", "ВИМК.")
			end
		end
	end
	return out
end

local function Sr4_cfg_index(key, vals)
	local v = nil
	if sr4fix_cfg_get ~= nil then
		v = sr4fix_cfg_get(key)
	end
	if v ~= nil then
		v = tostring(v)
	end
	if key == "mode" then
		for i = 1, #vals do
			if vals[i] == v then
				return i
			end
		end
		-- Saved value is not offered right now: show the first offered entry
		-- (no write; picking a value saves it).
		return 1
	end
	if v == "1" or v == "ON" or v == "on" or v == "true" then
		return 2
	end
	return 1
end

local function Sr4_make_cfg_row(id, label_en, label_uk, key)
	local vals = Sr4_cfg_values(key)
	local cur = Sr4_cfg_index(key, vals)
	-- Staged (unapplied) value from this screen session, if any.
	if Sr4_state.coop_pending ~= nil then
		local pv = Sr4_state.coop_pending[key]
		if pv ~= nil then
			for i = 1, #vals do
				if vals[i] == pv then
					cur = i
					break
				end
			end
		end
	end
	return {
		type = TYPE_TOGGLE,
		label = Sr4_trl(label_en, label_uk),
		options = Sr4_cfg_display(key, vals),
		option_values = vals,
		current_value = cur,
		id = id,
	}
end

local function Sr4_is_cfg_id(id)
	return id == ID_CFG_MODE or id == ID_CFG_STABILITY or id == ID_CFG_LOADING
		or id == ID_CFG_LOADING_ASYNC or id == ID_CFG_DIAGNOSTICS or id == ID_CFG_VERBOSE
end

local function Sr4_cfg_key_for_id(id)
	if id == ID_CFG_MODE then
		return "mode"
	elseif id == ID_CFG_STABILITY then
		return "stability"
	elseif id == ID_CFG_LOADING then
		return "loading"
	elseif id == ID_CFG_LOADING_ASYNC then
		return "loading_async"
	elseif id == ID_CFG_DIAGNOSTICS then
		return "diagnostics"
	elseif id == ID_CFG_VERBOSE then
		return "verbose"
	end
	return nil
end

-- Native Settings-style description for the highlighted sr4fix.ini row
-- (shown in the bottom info line; EN in auto, UK when language=uk).
-- Kept short so the description and key hints fit on the bottom info line.
local function Sr4_cfg_description(id)
	if id == ID_CFG_MODE then
		return Sr4_L("Online mode: auto, Steam or EOS.",
			"Мережевий режим: auto, Steam чи EOS.")
	elseif id == ID_CFG_STABILITY then
		return Sr4_L("Stability patches: crashes, disconnects, loading.",
			"Стабільність: збої, розриви, завантаження.")
	elseif id == ID_CFG_LOADING then
		return Sr4_L("Loading patches: mods and cross-play missions.",
			"Патчі завантаження: моди й крос-плей.")
	elseif id == ID_CFG_LOADING_ASYNC then
		return Sr4_L("Async loading: experimental background missions.",
			"Асинхронне завантаження: фонові місії.")
	elseif id == ID_CFG_DIAGNOSTICS then
		return Sr4_L("Diagnostics: extra network and loading log details.",
			"Діагностика: деталі мережі й завантаження.")
	elseif id == ID_CFG_VERBOSE then
		return Sr4_L("Verbose log: detailed SR4 Fix messages in log.",
			"Детальний журнал: повідомлення SR4 Fix.")
	end
	return ""
end

local function Sr4_current_doc()
	local doc = nil
	if Header_obj ~= nil and Header_obj.doc_handle ~= nil and Header_obj.doc_handle ~= 0 then
		doc = Header_obj.doc_handle
	end
	if (doc == nil or doc == 0 or doc == -1) and _GetAnyGlobalSilent ~= nil then
		doc = _GetAnyGlobalSilent("Pause_menu_common_doc_h")
	end
	if doc == nil then
		doc = -1
	end
	return doc
end

-- Pause CO-OP bottom info line. Kept only to clear any leftover DirectWrite
-- overlay state from older builds; descriptions now use the native VINT
-- tool_tip_text slot (pause) / logged_in_text slot (main menu).
local function Sr4_coop_info(txt)
	if txt == nil then
		txt = ""
	end
	if sr4fix_coop_info ~= nil then
		sr4fix_coop_info(txt)
	end
end

local function Sr4_coop_mainmenu_doc()
	local doc = nil
	if _GetAnyGlobalSilent ~= nil then
		doc = _GetAnyGlobalSilent("Main_menu_common_doc_h")
	end
	if doc == nil then
		return nil
	end
	return doc
end

-- Main-menu CO-OP OPTIONS bottom info line: the game's own bottom-left
-- logged_in_text slot (same VINT object main_menu_coop_top_update_tooltip
-- uses: word_wrap=true, wrap_width=830). Never text_crumb.
local function Sr4_coop_mainmenu_info(id)
	local doc = Sr4_coop_mainmenu_doc()
	if doc == nil or doc == 0 or doc == -1 or vint_object_find == nil or vint_set_property == nil then
		return false
	end
	local h = vint_object_find("logged_in_text", 0, doc)
	if h == nil or h == 0 or h == -1 then
		return false
	end
	if id ~= nil and Sr4_is_cfg_id(id) then
		vint_set_property(h, "word_wrap", true)
		vint_set_property(h, "wrap_width", 830)
		vint_set_property(h, "text_tag", Sr4_make_label(Sr4_cfg_description(id)))
		vint_set_property(h, "visible", true)
	else
		vint_set_property(h, "visible", false)
	end
	return true
end

-- Native pause CO-OP description: create the same text object the game's
-- Display settings document has (tool_tip_text under screen_grp), with the
-- Display global text properties, anchored at the pause description spot
-- (screen_grp global anchor 118,0 -> effective 254,576).
local function Sr4_coop_tip_create()
	if In_pause_menu ~= true or game_get_platform() ~= "PC" then
		return
	end
	if Sr4_state.coop_tip_h ~= nil and Sr4_state.coop_tip_h ~= -1 and Sr4_state.coop_tip_h ~= 0 then
		return
	end
	if vint_object_create == nil or vint_object_find == nil or vint_set_property == nil then
		return
	end
	local doc = nil
	if _GetAnyGlobalSilent ~= nil then
		doc = _GetAnyGlobalSilent("Pause_menu_common_doc_h")
	end
	if doc == nil or doc == 0 or doc == -1 then
		doc = Sr4_current_doc()
	end
	if doc == nil or doc == 0 or doc == -1 then
		return
	end
	local grp = vint_object_find("screen_grp", 0, doc)
	if grp == nil or grp == 0 or grp == -1 then
		return
	end
	local h = vint_object_create("tool_tip_text", "text", grp)
	if h == nil or h == 0 or h == -1 then
		return
	end
	Sr4_state.coop_tip_h = h
	vint_set_property(h, "depth", -100)
	vint_set_property(h, "mouse_depth", -100)
	vint_set_property(h, "font", "thin")
	vint_set_property(h, "text_tag", Sr4_make_label(""))
	vint_set_property(h, "word_wrap", true)
	vint_set_property(h, "wrap_width", 600)
	vint_set_property(h, "text_scale", 0.8, 0.8)
	vint_set_property(h, "leading", -5)
	vint_set_property(h, "anchor", 136, 576)
	vint_set_property(h, "auto_offset", "sw")
	vint_set_property(h, "offset", 0, -49.6)
	vint_set_property(h, "tint", 0.6667, 0.6667, 0.6667)
	vint_set_property(h, "shadow_offset", 0, 0)
	vint_set_property(h, "line_frame_w", "")
	vint_set_property(h, "line_frame_m", "")
	vint_set_property(h, "line_frame_e", "")
	vint_set_property(h, "visible", false)
end

local function Sr4_coop_tip_show(id)
	if In_pause_menu ~= true then
		return
	end
	local h = Sr4_state.coop_tip_h
	if h == nil or h == -1 or h == 0 then
		return
	end
	if id ~= nil and Sr4_is_cfg_id(id) then
		vint_set_property(h, "text_tag", Sr4_make_label(Sr4_cfg_description(id)))
		vint_set_property(h, "visible", true)
	else
		vint_set_property(h, "visible", false)
	end
end

local function Sr4_coop_tip_destroy()
	local h = Sr4_state.coop_tip_h
	Sr4_state.coop_tip_h = -1
	if h ~= nil and h ~= -1 and h ~= 0 and vint_object_destroy ~= nil then
		vint_object_destroy(h)
	end
end

-- Shared screen tween slots (pause_menu_common / main_menu_common):
-- back_in_twn2/3, screen_slide_out_twn2/3 and screen_slide_in_twn2/3 carry
-- the active layout while the screen is open (list 100,140 / header 130,83);
-- back_out_twn2 is the header and back_out_twn3 the list (swapped names).
-- Rest values are native 100,267 / 130,210. Mirrors pause_options_display_pc.
local function Sr4_coop_set_tween(anim, name, x, y)
	if Vdo_tween_object == nil or anim == nil or anim.handle == nil then
		return
	end
	local t = Vdo_tween_object:new(name, anim.handle)
	if t ~= nil then
		t:set_property("start_value", x, y)
		t:set_property("end_value", x, y)
	end
end

local function Sr4_coop_set_active(list_y, header_y)
	Sr4_coop_set_tween(Screen_back_in_anim, "back_in_twn2", 100, list_y)
	Sr4_coop_set_tween(Screen_back_in_anim, "back_in_twn3", 130, header_y)
	Sr4_coop_set_tween(Screen_slide_out_anim, "screen_slide_out_twn2", 100, list_y)
	Sr4_coop_set_tween(Screen_slide_out_anim, "screen_slide_out_twn3", 130, header_y)
	Sr4_coop_set_tween(Screen_slide_in_anim, "screen_slide_in_twn2", 100, list_y)
	Sr4_coop_set_tween(Screen_slide_in_anim, "screen_slide_in_twn3", 130, header_y)
end

local function Sr4_coop_set_slide_out_active(list_y, header_y)
	Sr4_coop_set_tween(Screen_slide_out_anim, "screen_slide_out_twn2", 100, list_y)
	Sr4_coop_set_tween(Screen_slide_out_anim, "screen_slide_out_twn3", 130, header_y)
end

local function Sr4_coop_set_back_out(list_y, header_y)
	Sr4_coop_set_tween(Screen_back_out_anim, "back_out_twn3", 100, list_y)
	Sr4_coop_set_tween(Screen_back_out_anim, "back_out_twn2", 130, header_y)
end

local function Sr4_coop_reset_tweens()
	Sr4_coop_set_active(267, 210)
	Sr4_coop_set_back_out(267, 210)
end

local function Sr4_coop_redraw(sel)
	if List == nil or Data == nil then
		return
	end
	if type(sel) ~= "number" or sel < 1 then
		sel = 1
	end
	if sel > #Data then
		sel = #Data
	end
	if sel < 1 then
		sel = 1
	end
	List:set_properties(nil, nil, nil, nil, nil, nil, true)
	List:draw_items(Data, sel, Screen_width, 10)
end

-- Native hint bar (Vdo_hint_bar keycaps): B back always; on sr4fix.ini rows
-- (PC) X restore defaults (F1) and Y/F2 apply, matching native Display
-- settings. Descriptions use the native VINT tooltip object (pause) or
-- logged_in_text slot (main menu), never the DirectWrite overlay.
local function Sr4_coop_refresh_hints()
	if Menu_hint_bar == nil or Menu_hint_bar.set_hints == nil then
		return
	end
	local hint_data = {
		{CTRL_MENU_BUTTON_B, "MENU_BACK"},
	}
	local id = nil
	if List ~= nil and List.get_id ~= nil then
		id = List:get_id()
	end
	if game_get_platform() == "PC" and id ~= nil and Sr4_is_cfg_id(id) then
		hint_data[#hint_data + 1] = {CTRL_BUTTON_X, "MENU_RESTORE_DEFAULTS"}
		hint_data[#hint_data + 1] = {CTRL_BUTTON_Y, "PLT_MENU_APPLY", "F2"}
	end
	Menu_hint_bar:set_hints(hint_data)
	if In_pause_menu == true and Menu_hint_bar.set_visible ~= nil then
		Menu_hint_bar:set_visible(true)
	end
end

local function Sr4_coop_refresh_crumb()
	local id = nil
	if List ~= nil and List.get_id ~= nil then
		id = List:get_id()
	end
	if In_pause_menu == true then
		-- Pause CO-OP: native VINT tooltip object for sr4fix.ini rows only.
		Sr4_coop_tip_show(id)
		return
	end
	-- Main-menu CO-OP OPTIONS: native bottom-left VINT slot (logged_in_text);
	-- never write the header crumb.
	Sr4_coop_mainmenu_info(id)
end

local function Sr4_coop_refresh_ui()
	Sr4_coop_refresh_hints()
	Sr4_coop_refresh_crumb()
end

-- Dialog close callback: restore the pause CO-OP info line for the currently
-- selected row after a warning dialog opened by co-op/config flows closes.
function Sr4_coop_dialog_closed(result, action)
	Sr4_coop_refresh_ui()
end

local function Sr4_coop_bind_mouse()
	if Mouse_input_tracker ~= nil then
		Mouse_input_tracker:remove_all()
		if Menu_hint_bar ~= nil and Menu_hint_bar.add_mouse_inputs ~= nil then
			Menu_hint_bar:add_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
		end
		List:add_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
		Mouse_input_tracker:subscribe(true)
	end
	if Menu_hint_bar ~= nil and Menu_hint_bar.set_highlight ~= nil then
		Menu_hint_bar:set_highlight(0)
	end
end

local function Sr4_coop_push_invite()
	Sr4_state.coop_last_sel = List:get_selection()
	if In_pause_menu == true then
		-- Push animation of this screen uses back_out_twn2/3 at the active layout.
		Sr4_coop_set_back_out(140, 83)
		Sr4_coop_tip_show(nil)
	else
		-- Hide the main-menu bottom description while the invite screen is up;
		-- gained_focus restores it on return for cfg rows.
		Sr4_coop_mainmenu_info(nil)
	end
	menu_common_transition_push("pause_invite_friends")
end

local function Sr4_coop_after_data_change(keep_id)
	local sel = 1
	if keep_id ~= nil then
		for i = 1, #Data do
			if Data[i].id == keep_id then
				sel = i
				break
			end
		end
	end
	Sr4_coop_redraw(sel)
	Sr4_coop_bind_mouse()
	Sr4_coop_refresh_ui()
end

-- Rebuild rows + redraw keeping the current selection id (language/options
-- may change while staged sr4fix.ini values in Sr4_state.coop_pending stay).
local function Sr4_coop_rebuild_keep()
	local cur_id = nil
	if List ~= nil and List.get_id ~= nil then
		cur_id = List:get_id()
	end
	pause_co_op_build_data()
	Sr4_coop_after_data_change(cur_id)
end

-- Stage one settings-row change (called from update_option after the native
-- list slider moved): only records the pending value; nothing is written or
-- applied until F2/Y Apply, matching pause_options_display_pc.
local function Sr4_coop_stage_cfg_option(id)
	local key = Sr4_cfg_key_for_id(id)
	if key == nil then
		return
	end
	local item = List:get_data_from_id(id)
	if item == nil or item.current_value == nil or item.option_values == nil then
		return
	end
	local value = item.option_values[item.current_value]
	if value == nil then
		return
	end
	if key == "mode" and coop_is_active ~= nil and coop_is_active() then
		-- Native online shutdown/reinit cannot run inside an active co-op
		-- session; keep the saved mode and tell the player instead.
		local saved = nil
		if sr4fix_cfg_get ~= nil then
			saved = sr4fix_cfg_get("mode")
		end
		if saved ~= nil then
			saved = tostring(saved)
		end
		if saved == nil or value ~= saved then
			Sr4_coop_rebuild_keep()
			dialog_box_message("MENU_TITLE_WARNING", Sr4_trl(
				"Online mode cannot be changed during a co-op session. Leave the session and try again.",
				"Мережевий режим не можна змінити під час кооперативної сесії. Вийдіть із сесії та спробуйте ще раз."),
				nil, nil, "Sr4_coop_dialog_closed")
			return
		end
	end
	if Sr4_state.coop_pending == nil then
		Sr4_state.coop_pending = {}
	end
	Sr4_state.coop_pending[key] = value
	Sr4_state.coop_pending_defaults = false
	Sr4_state.coop_dirty = true
	if Menu_hint_bar ~= nil and Menu_hint_bar.set_visible ~= nil then
		Menu_hint_bar:set_visible(true)
	end
end

-- F1/X restore defaults: stage every sr4fix.ini default without writing
-- (mirrors options_display_revert). Blocked while an active co-op session
-- would need an online mode change.
local function Sr4_coop_stage_defaults()
	if coop_is_active ~= nil and coop_is_active() and sr4fix_cfg_get ~= nil then
		local cur = sr4fix_cfg_get("mode")
		if cur ~= nil then
			cur = tostring(cur)
		end
		if cur ~= "auto" then
			Sr4_coop_rebuild_keep()
			dialog_box_message("MENU_TITLE_WARNING", Sr4_trl(
				"Online mode cannot be changed during a co-op session. Leave the session and try again.",
				"Мережевий режим не можна змінити під час кооперативної сесії. Вийдіть із сесії та спробуйте ще раз."),
				nil, nil, "Sr4_coop_dialog_closed")
			return
		end
	end
	Sr4_state.coop_pending = {
		mode = "auto",
		stability = "1",
		loading = "0",
		loading_async = "0",
		diagnostics = "0",
		verbose = "0",
	}
	Sr4_state.coop_pending_defaults = true
	Sr4_state.coop_dirty = true
	if Menu_hint_bar ~= nil and Menu_hint_bar.set_visible ~= nil then
		Menu_hint_bar:set_visible(true)
	end
	Sr4_coop_rebuild_keep()
end

-- F2/Y Apply and the Apply button of the unsaved-changes dialog: write every
-- staged sr4fix.ini key once, rebuild rows from the real config and warn on
-- failure. Returns true when the screen may leave/continue normally.
local function Sr4_coop_apply_pending()
	if Sr4_state.coop_dirty ~= true and Sr4_state.coop_pending == nil then
		return true
	end
	local pending = Sr4_state.coop_pending or {}
	local was_defaults = Sr4_state.coop_pending_defaults == true
	local keys = { "mode", "stability", "loading", "loading_async", "diagnostics", "verbose" }
	local any_fail = false
	local mode_failed = false
	local mode_blocked = false
	local pending_mode = pending["mode"]
	if pending_mode ~= nil and coop_is_active ~= nil and coop_is_active() then
		local saved = nil
		if sr4fix_cfg_get ~= nil then
			saved = sr4fix_cfg_get("mode")
		end
		if saved ~= nil then
			saved = tostring(saved)
		end
		if saved == nil or pending_mode ~= saved then
			mode_blocked = true
			pending_mode = nil
		end
	end
	for i = 1, #keys do
		local key = keys[i]
		local value = pending[key]
		if key == "mode" then
			value = pending_mode
		end
		if value ~= nil then
			local saved = nil
			if sr4fix_cfg_get ~= nil then
				saved = sr4fix_cfg_get(key)
			end
			if saved ~= nil then
				saved = tostring(saved)
			end
			-- Only write keys whose staged value differs from the saved one
			-- (mirrors native apply without redundant ini writes).
			if saved == nil or saved ~= tostring(value) then
				local ok = false
				if sr4fix_cfg_set ~= nil then
					ok = sr4fix_cfg_set(key, value) == true
				end
				if not ok then
					any_fail = true
					if key == "mode" then
						local st = nil
						if sr4fix_mode_switch_status ~= nil then
							st = sr4fix_mode_switch_status()
						end
						if type(st) == "number" and st < 0 then
							mode_failed = true
						end
					end
				end
			end
		end
	end
	Sr4_state.coop_pending = nil
	Sr4_state.coop_pending_defaults = false
	Sr4_state.coop_dirty = false
	Sr4_coop_rebuild_keep()
	if mode_blocked then
		dialog_box_message("MENU_TITLE_WARNING", Sr4_trl(
			"Online mode cannot be changed during a co-op session. Leave the session and try again.",
			"Мережевий режим не можна змінити під час кооперативної сесії. Вийдіть із сесії та спробуйте ще раз."),
			nil, nil, "Sr4_coop_dialog_closed")
	elseif mode_failed then
		dialog_box_message("MENU_TITLE_WARNING", Sr4_trl(
			"Could not switch the online mode. The previous mode was kept.",
			"Не вдалося перемкнути мережевий режим. Залишено попередній режим."),
			nil, nil, "Sr4_coop_dialog_closed")
	elseif any_fail then
		if was_defaults then
			dialog_box_message("MENU_TITLE_WARNING", Sr4_trl(
				"Could not save the SR4 Fix defaults to sr4fix.ini. Check that the game folder is writable.",
				"Не вдалося зберегти типові налаштування SR4 Fix у sr4fix.ini. Перевірте, чи дозволено запис у теку гри."),
				nil, nil, "Sr4_coop_dialog_closed")
		else
			dialog_box_message("MENU_TITLE_WARNING", Sr4_trl(
				"Could not save the SR4 Fix setting to sr4fix.ini. Check that the game folder is writable.",
				"Не вдалося зберегти налаштування SR4 Fix у sr4fix.ini. Перевірте, чи дозволено запис у теку гри."),
				nil, nil, "Sr4_coop_dialog_closed")
		end
	end
	return not (any_fail or mode_blocked)
end

-- Leave the co-op screen after cleanup (native Display accept/cancel/back
-- sequence: active slide-out anchors, unsubscribe inputs, pop the stack).
local function Sr4_coop_pop_screen()
	if In_pause_menu == true then
		Sr4_coop_set_slide_out_active(140, 83)
	end
	Input_tracker:subscribe(false)
	if Mouse_input_tracker ~= nil then
		Mouse_input_tracker:subscribe(false)
	end
	List:enable_toggle_input(false)
	menu_common_stack_remove()
	menu_common_transition_pop(1)
end

local function Sr4_invite_checks(channel)
	if game_is_connected_to_network() == false then
		if game_get_platform() ~= "NX64" then
			dialog_box_message("MENU_TITLE_WARNING", "NO_NETWORK_CONNECTION", nil, nil, "Sr4_coop_dialog_closed")
		end
		return false
	end
	if channel == "epic" and game_is_connected_to_service() == false then
		if game_get_platform() == "NX64" then
			dialog_box_message("MENU_TITLE_WARNING", "NOT_LOGGED_IN_NX64", nil, nil, "Sr4_coop_dialog_closed")
		elseif game_is_pc_epicstore() == true then
			dialog_box_message("MENU_TITLE_WARNING", "NOT_LOGGED_IN_EPIC", nil, nil, "Sr4_coop_dialog_closed")
		elseif game_get_platform() == "PC" and (game_get_sub_platform() ~= "PCGP") then
			dialog_box_message("MENU_TITLE_WARNING", "NOT_LOGGED_IN", nil, nil, "Sr4_coop_dialog_closed")
		elseif (game_get_platform() == "XBOX360") or (game_get_platform() == "XBOX3") or (game_get_sub_platform() == "PCGP") then
			dialog_box_message("MENU_TITLE_WARNING", "NOT_LOGGED_IN_XBOX", nil, nil, "Sr4_coop_dialog_closed")
		else
			dialog_box_message("MENU_TITLE_WARNING", "NOT_LOGGED_IN_PS3", nil, nil, "Sr4_coop_dialog_closed")
		end
		return false
	end
	if game_is_signed_in() == false then
		if game_get_platform() == "NX64" then
			dialog_box_message("MENU_TITLE_WARNING", "MULTI_NOT_SIGNED_IN_NX64", nil, nil, "Sr4_coop_dialog_closed")
		elseif game_get_platform() == "PC" and (game_get_sub_platform() ~= "PCGP") then
			dialog_box_message("MENU_TITLE_WARNING", "MULTI_NOT_SIGNED_IN", nil, nil, "Sr4_coop_dialog_closed")
		elseif (game_get_platform() == "XBOX360") or (game_get_platform() == "XBOX3") or (game_get_sub_platform() == "PCGP") then
			dialog_box_message("MENU_TITLE_WARNING", "MULTI_NOT_SIGNED_IN", nil, nil, "Sr4_coop_dialog_closed")
		else
			dialog_box_message("MENU_TITLE_WARNING", "MULTI_NOT_SIGNED_IN_PS3", nil, nil, "Sr4_coop_dialog_closed")
		end
		return false
	end
	return true
end
-- END SR4 Fix
''',
)

PAUSE_COOP_BUILD_DATA_NEW = r'''function pause_co_op_build_data()

	if game_get_platform() == "NX64" or game_get_sub_platform() == "PCGP" then -- DSFL timb: remove COOP_MENU_PRIVATE option
		Privacy_button.options =  {"COOP_MENU_OPEN", "COOP_MENU_FRIENDS_ONLY"}
	end

	Data = {}
	
	if game_get_platform() == "PS3" then
		Data[#Data + 1] = Check_messages_button
		if not game_is_connected_to_service() then
			Data[#Data].disabled = true
			Data[#Data].toggle_disabled = true
		end
	end

	if In_pause_menu == false then
	-- Main Menu coop menu
		if game_get_platform() ~= "NX64" and game_get_sub_platform() ~= "PCGP" then -- DSFL n.pfaff: remove privacy choice
			Data[#Data + 1] = Privacy_button
		end
		Data[#Data + 1] = FF_button
	elseif coop_is_active() then
	-- During Coop Game menu
		if game_get_is_host() then
		-- The host's version
			Data[#Data + 1] = Kick_button
			if game_get_platform() ~= "NX64" and game_get_sub_platform() ~= "PCGP" then -- DSFL n.pfaff: remove privacy choice
				Data[#Data + 1] = Privacy_button
			end
			Data[#Data + 1] = FF_button
		else 
		-- The client's version
			Data[#Data + 1] = FF_button
			Data[#Data].disabled = true	-- can't change as client
		end

		if not game_is_syslink() and not game_is_pc_epicstore() then
			Data[#Data + 1] = Show_gamercard_button
		end

	else
		-- In Game, coop not started (SR4 Fix: the native Invite row opens the
		-- combined Steam + Epic invite list on every platform).
		if not game_is_syslink() and game_get_platform() ~= "NX64" and game_get_sub_platform() ~= "PCGP" then
			Data[#Data + 1] = Invite_button
			if game_is_joinable() == false then
				Data[#Data].disabled = true
				Data[#Data].toggle_disabled = true
			else
				Data[#Data].disabled = false
				Data[#Data].toggle_disabled = false
			end
		end
		if game_get_platform() ~= "NX64" and game_get_sub_platform() ~= "PCGP" then -- DSFL n.pfaff: remove privacy choice
			Data[#Data + 1] = Privacy_button
		end
		Data[#Data + 1] = FF_button
	end
	
	-- BEGIN DSFL p.wuttke: Option to disable cross-play for Epic build
	if game_is_pc_epicstore() then
		Data[#Data + 1] = Disable_xplay_button
	end
	-- END DSFL

	-- BEGIN SR4 Fix: sr4fix.ini settings editable in-game (native Settings style:
	-- saved immediately and applied live).
	if game_get_platform() == "PC" then
		Data[#Data + 1] = Sr4_make_cfg_row(ID_CFG_MODE, "ONLINE MODE", "МЕРЕЖЕВИЙ РЕЖИМ", "mode")
		Data[#Data + 1] = Sr4_make_cfg_row(ID_CFG_STABILITY, "STABILITY PATCHES", "ПАТЧІ СТАБІЛЬНОСТІ", "stability")
		Data[#Data + 1] = Sr4_make_cfg_row(ID_CFG_LOADING, "LOADING PATCHES", "ПАТЧІ ЗАВАНТАЖЕННЯ", "loading")
		Data[#Data + 1] = Sr4_make_cfg_row(ID_CFG_LOADING_ASYNC, "ASYNC LOADING", "АСИНХРОННЕ ЗАВАНТАЖЕННЯ", "loading_async")
		Data[#Data + 1] = Sr4_make_cfg_row(ID_CFG_DIAGNOSTICS, "DIAGNOSTICS", "ДІАГНОСТИКА", "diagnostics")
		Data[#Data + 1] = Sr4_make_cfg_row(ID_CFG_VERBOSE, "VERBOSE LOG", "ДЕТАЛЬНИЙ ЖУРНАЛ", "verbose")
	end
	-- END SR4 Fix
end'''

PAUSE_COOP_INIT_NEW = r'''function pause_co_op_menu_init()
	-- Subscribe to the button presses we need
	Sr4_state.coop_active = true
	-- Fresh screen session: no staged (unapplied) sr4fix.ini edits yet.
	Sr4_state.coop_dirty = false
	Sr4_state.coop_pending = nil
	Sr4_state.coop_pending_defaults = false
	Sr4_loc_sync_epoch()
	
	Input_tracker = Vdo_input_tracker:new()
	Input_tracker:add_input("select", "pause_co_op_menu_button_a", 50)
	-- Input_tracker:add_input("pause", "pause_co_op_menu_button_start", 50) -- HVS_TJW, disabling to prevent hang
	Input_tracker:add_input("back", "pause_co_op_menu_button_b", 50)
	Input_tracker:add_input("nav_up", "pause_co_op_menu_nav_up", 50)
	Input_tracker:add_input("nav_down", "pause_co_op_menu_nav_down", 50)
	Input_tracker:add_input("nav_left", "pause_co_op_menu_nav_left", 50)
	Input_tracker:add_input("nav_right", "pause_co_op_menu_nav_right", 50)
	if game_get_platform() == "PC" then
		Input_tracker:add_input("alt_select", "pause_co_op_menu_button_x", 50)
		-- Native Display settings staging: F2 (scancode 60) / gamepad Y apply.
		Input_tracker:add_input("scancode", "pause_co_op_menu_apply", 50, false, 60) --'F2' key
		Input_tracker:add_input("gamepad_y", "pause_co_op_menu_apply", 50)
	end
	Input_tracker:subscribe(false)

	if vint_is_std_res() then
		Screen_width = 750
	else
		Screen_width = 840
	end

	-- SR4 Fix: remember whether the pause-menu instance is open so invite/back
	-- transitions return to the active layout (140/83) instead of rest 267/210.
	Sr4_state.coop_menu_open = (In_pause_menu == true)
	
	--Initialize Header
	Header_obj:set_text("MAINMENU_COOP", Screen_width)

	if In_pause_menu == true then
		-- Native Display settings layout: list (100,140), header (130,83) via
		-- the shared screen tween slots.
		Sr4_coop_set_active(140, 83)
	else
		-- The main-menu top screen installs its own on_move_cursor tooltip
		-- handler on the shared List; not used on the co-op settings screen.
		List.on_move_cursor = nil
	end
	Sr4_coop_tip_create()

	pause_co_op_build_data()

	-- SR4 Fix: the native stack stores the row id (not the row index), and our
	-- row ids (8, 9, 10..16) no longer match list positions.  Map the stored id
	-- back to its current row so returning from the invite screen keeps the
	-- cursor on the row that opened it.
	local last_option_selected = menu_common_stack_get_index(Data)
	
	-- draw it up (native Display init pattern: set_properties + draw_items)
	Sr4_coop_redraw(last_option_selected)
	
	--Store some locals to the pause menu common for screen processing.
	menu_common_set_list_style(List, Header_obj, Screen_width)
	menu_common_set_screen_data(List, Header_obj, Input_tracker, Screen_back_out_anim, Screen_slide_out_anim)
	
	-- Add mouse input subscriptions for the PC
	if game_get_platform() == "PC" then
		Mouse_input_tracker = Vdo_input_tracker:new()
		Sr4_coop_bind_mouse()
	end
	-- Hints (B back; X restore defaults on sr4fix.ini rows) + description
	Sr4_coop_refresh_ui()
	
	if In_pause_menu then
		Co_op_monitor_thread_h = thread_new("pause_co_op_monitor_co_op_active")
	end
end'''

PAUSE_COOP_CLEANUP_NEW = r'''function pause_co_op_menu_cleanup()
	-- Idempotent: the screen code calls cleanup before its pop transition and
	-- the engine may also invoke the cleanup lifecycle hook afterwards.
	if Sr4_state.coop_active ~= true then
		return
	end
	Sr4_state.coop_active = false
	Sr4_state.coop_dirty = false
	Sr4_state.coop_pending = nil
	Sr4_state.coop_pending_defaults = false
	-- Nuke all button subscriptions
	Input_tracker:subscribe(false)
	if Mouse_input_tracker ~= nil then
		Mouse_input_tracker:subscribe(false)
	end
	List:enable_toggle_input(false)
	
	if Co_op_monitor_thread_h ~= -1 then
		thread_kill(Co_op_monitor_thread_h)
		Co_op_monitor_thread_h = -1
	end

	-- SR4 Fix: pause instance restores the shared screen tween slots to their
	-- native rest anchors (mirrors pause_options_display_pc_cleanup); the
	-- main-menu instance never touches them. Destroy the pause description
	-- object and restore the main-menu description/tooltip hook.
	if In_pause_menu == true then
		Sr4_coop_reset_tweens()
	end
	Sr4_coop_tip_destroy()
	Sr4_coop_info("")
	if In_pause_menu ~= true then
		Sr4_coop_mainmenu_info(nil)
		if game_get_platform() == "PC" and _GetAnyGlobalSilent ~= nil then
			local handler = _GetAnyGlobalSilent("main_menu_coop_top_update_tooltip")
			if handler ~= nil and type(handler) == "function" then
				List.on_move_cursor = handler
				handler()
			end
		end
	end
	Sr4_state.coop_menu_open = false
end'''

PAUSE_COOP_GAINED_FOCUS_NEW = r'''function pause_co_op_menu_gained_focus()
	-- SR4 Fix: the engine calls this when an invite screen is popped back to
	-- the co-op menu. Mirror pause_options_display_pc_reset: re-apply the
	-- active layout, rebuild localized rows, restore style/screen data, hints,
	-- description, selection and mouse inputs.
	Sr4_loc_sync_epoch()
	if In_pause_menu == true then
		Sr4_state.coop_menu_open = true
		Sr4_coop_set_active(140, 83)
	else
		List.on_move_cursor = nil
	end
	if vint_is_std_res() then
		Screen_width = 750
	else
		Screen_width = 840
	end
	Sr4_coop_tip_create()
	pause_co_op_build_data()
	local sel = Sr4_state.coop_last_sel
	if type(sel) ~= "number" or sel < 1 then
		sel = 1
	end
	Sr4_coop_redraw(sel)
	menu_common_set_list_style(List, Header_obj, Screen_width)
	menu_common_set_screen_data(List, Header_obj, Input_tracker, Screen_back_out_anim, Screen_slide_out_anim)
	Sr4_coop_refresh_ui()
	Sr4_coop_bind_mouse()
end'''

PAUSE_COOP_NAV_UP_NEW = r'''function pause_co_op_menu_nav_up(event, acceleration)
	-- Move highlight up
	List:move_cursor(-1)
	Sr4_coop_refresh_ui()
end'''

PAUSE_COOP_NAV_DOWN_NEW = r'''function pause_co_op_menu_nav_down(event, acceleration)
	-- Move highlight down
	List:move_cursor(1)
	Sr4_coop_refresh_ui()
end'''

PAUSE_COOP_KICK_COMPLETE_NEW = r'''function pause_co_op_kick_complete(kicked)
	if kicked then
		local last_option_selected = 1
		if List ~= nil and List.get_selection ~= nil then
			last_option_selected = List:get_selection()
		end
		pause_co_op_build_data()
		-- draw it up
		Sr4_coop_redraw(last_option_selected)
		Sr4_coop_refresh_ui()
		
		if Mouse_input_tracker ~= nil then
			Mouse_input_tracker:remove_all()
			Menu_hint_bar:add_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
			List:add_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
			Mouse_input_tracker:subscribe(true)
		end
	end
end'''

PAUSE_COOP_MONITOR_NEW = r'''function pause_co_op_monitor_co_op_active()

	local prev_game_is_joinable = false
	local prev_coop_is_active = false
	
	while true do
		local cur_game_is_joinable = game_is_joinable()
		local cur_coop_is_active = coop_is_active()
		
		if prev_coop_is_active ~= cur_coop_is_active or prev_game_is_joinable ~= cur_game_is_joinable then
			local last_option_selected = 1
			if List ~= nil and List.get_selection ~= nil then
				last_option_selected = List:get_selection()
			end
			pause_co_op_build_data()
			-- draw it up
			Sr4_coop_redraw(last_option_selected)
			Sr4_coop_refresh_ui()
			
			if Mouse_input_tracker ~= nil then
				Mouse_input_tracker:remove_all()
				Menu_hint_bar:add_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
				List:add_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
				Mouse_input_tracker:subscribe(true)
			end
		end
		
		prev_game_is_joinable = cur_game_is_joinable
		prev_coop_is_active = cur_coop_is_active
		delay(1.0)
	end

end'''

PAUSE_COOP_BUTTON_B_NEW = r'''function pause_co_op_menu_button_b(event, acceleration)
	if Tween_done == true then
		if Sr4_state.coop_dirty == true then
			-- Native Display unsaved-changes dialog: Apply / Discard / Cancel.
			local options = { "PLT_MENU_APPLY", "MENU_DISCARD", "CONTROL_CANCEL" }
			dialog_box_open("MENU_CHANGES_MADE_TITLE", "MENU_CHANGES_MADE_BODY", options, "pause_co_op_menu_accept_cancel", 2, DIALOG_PRIORITY_SYSTEM_CRITICAL, false, nil, false, false, nil, 2)
		else
			pause_co_op_menu_accept_cancel(1)
		end
	end
end

function pause_co_op_menu_accept_cancel(result, action)
	if result == 2 then
		-- Canceled: stay on the screen with the staged changes.
		return
	end
	if result == 0 then
		-- Apply staged sr4fix.ini values; on failure keep the screen open so
		-- the warning dialog is shown over the refreshed rows.
		if not Sr4_coop_apply_pending() then
			Sr4_coop_refresh_ui()
			return
		end
	end
	-- result 1 (discard) or applied changes: leave like Back / accept_cancel(1).
	List:button_b()
	pause_co_op_menu_cleanup()
	Sr4_coop_pop_screen()
end

function pause_co_op_menu_apply(event, acceleration)
	if Tween_done ~= true then
		return
	end
	if Sr4_state.coop_dirty == true then
		Sr4_coop_apply_pending()
	end
end'''

PAUSE_COOP_BUTTON_X_NEW = r'''function pause_co_op_menu_button_x(event, acceleration)
	if game_get_platform() ~= "PC" then
		return
	end
	if not Sr4_is_cfg_id(List:get_id()) then
		return
	end
	dialog_box_confirmation("OPTIONS_MENU_DEFAULTS_TITLE", "OPTIONS_MENU_DEFAULTS_DESC", "pause_co_op_menu_revert", true, true, 1)
end

function pause_co_op_menu_revert(result, action)
	if result ~= 0 then
		Sr4_coop_refresh_ui()
		return
	end
	-- Staged defaults (native options_display_revert): marks dirty, writes
	-- nothing until the player presses F2 Apply / answers Apply.
	Sr4_coop_stage_defaults()
end

-- Deferred next-tick relayout for the co-op options screen (main menu or
-- pause instance) after a live language switch. Only acts while this screen
-- is open; keeps the current row selected and re-runs the native list measure
-- + description/hint refresh.
function Sr4_coop_loc_refresh()
	if Sr4_state.coop_active ~= true then
		return
	end
	if List == nil or Header_obj == nil or Data == nil then
		return
	end
	local sel = 1
	if List.get_selection ~= nil then
		local s = List:get_selection()
		if type(s) == "number" and s >= 1 then
			sel = s
		end
	end
	pause_co_op_build_data()
	if sel > #Data then
		sel = #Data
	end
	if sel < 1 then
		sel = 1
	end
	Sr4_coop_redraw(sel)
	Sr4_coop_refresh_ui()
	if Mouse_input_tracker ~= nil then
		Mouse_input_tracker:remove_all()
		Menu_hint_bar:add_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
		List:add_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
		Mouse_input_tracker:subscribe(true)
	end
end'''

PAUSE_COOP_NAV_LEFT_NEW = r'''function pause_co_op_menu_nav_left(event, acceleration)
	-- only host can change this guy (SR4 Fix settings rows are exempt)
	if not game_get_is_host() and In_pause_menu == true and not Sr4_is_cfg_id(List:get_id()) then
		return
	end

	-- Move highlight left	
	List:move_slider(-1)
	
	update_option(List:get_id())
	Sr4_coop_refresh_ui()
end'''

PAUSE_COOP_NAV_RIGHT_NEW = r'''function pause_co_op_menu_nav_right(event, acceleration)
	-- only host can change this guy (SR4 Fix settings rows are exempt)
	if not game_get_is_host() and In_pause_menu == true and not Sr4_is_cfg_id(List:get_id()) then
		return
	end

	-- Move highlight right
	List:move_slider(1)
	
	update_option(List:get_id())
	Sr4_coop_refresh_ui()
end'''

PAUSE_COOP_BUTTON_A_NEW = r'''function pause_co_op_menu_button_a(event, acceleration)
	if Tween_done == true then
	
		local current_id = List:get_id()
		if current_id == ID_VIEW_GAMERCARD then
			game_show_coop_partner_gamercard()
			return
		end
	
		if not game_get_is_host() and In_pause_menu == true and not Sr4_is_cfg_id(current_id) then
			return
		end
		
		--set the screen data to the list data
		Data = List:return_data()
		
		current_id = List:get_id()
		menu_common_stack_add(current_id)
		if current_id == ID_INVITE then
			-- SR4 Fix: one combined invite row opens the merged Steam + Epic
			-- friends list; the primary backend validates sign-in.
			Sr4_state.invite_channel = ""
			if Sr4_invite_checks(Sr4_invite_channel()) == false then
				return
			end
			Coop_connect_operation = COOP_INVITE_LIST
			Sr4_coop_push_invite()
			return
		elseif current_id == ID_KICK then
			game_coop_kick_player("pause_co_op_kick_complete")
		elseif current_id == ID_CHECK_MESSAGES then
			main_menu_check_messages()
		else 
			--update_option(current_id)
			pause_co_op_menu_nav_right(event, acceleration)
		end
	end
end'''

PAUSE_COOP_MOUSE_CLICK_NEW = r'''function pause_co_op_menu_mouse_click(event, target_handle)
	-- First check if the target_handle refers to the hint bar
	local hint_index = Menu_hint_bar:get_hint_index(target_handle)
	if hint_index == 1 then
		pause_co_op_menu_button_b()
	elseif hint_index == 2 then
		pause_co_op_menu_button_x()
	elseif hint_index == 3 then
		pause_co_op_menu_apply()
	end

	local new_index = List:get_button_index(target_handle)
	if new_index ~= 0 then
		-- Enter an option if the target_handle is in the Mega_list
		List:set_selection(new_index)
		local data = List:return_selected_data()
		if data ~= nil and data.type == TYPE_TOGGLE then
			pause_co_op_menu_nav_right()
		else
			Sr4_coop_refresh_ui()
			pause_co_op_menu_button_a()
		end
		return
	end
	if List:is_left_arrow(target_handle) then
		pause_co_op_menu_nav_left()
	elseif List:is_right_arrow(target_handle) then
		pause_co_op_menu_nav_right()
	end
end'''

PAUSE_COOP_MOUSE_MOVE_NEW = r'''function pause_co_op_menu_mouse_move(event, target_handle)
	-- Reset highlights
	Menu_hint_bar:set_highlight(0)
	
	-- Check if the target_handle is the hint bar
	local hint_index = Menu_hint_bar:get_hint_index(target_handle)
	if hint_index ~= 0 then
		Menu_hint_bar:set_highlight(hint_index)
	end
	
	local new_index = List:get_button_index(target_handle)
	if new_index ~= 0 then
		-- Get the button's index and set it as the selected button
		List:set_selection(new_index)
		List:move_cursor(0, true)
		Sr4_coop_refresh_ui()
	end

end'''

PAUSE_COOP_MOUSE_SCROLL_NEW = r'''function pause_co_op_menu_mouse_scroll(event, target_handle, mouse_x, mouse_y, scroll_lines)
	if scroll_lines ~= 0 then
		if List:get_scroll_region_handle() == target_handle then
			List:scroll_list(scroll_lines * -1)
			List:update_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
			Menu_hint_bar:add_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
			Mouse_input_tracker:subscribe(true)
		end
	end
end'''

PAUSE_COOP_MOUSE_DRAG_NEW = r'''function pause_co_op_menu_mouse_drag(event, target_handle, mouse_x, mouse_y)
	if List.scrollbar.tab_grp.handle == target_handle then
		local new_start_index = List.scrollbar:drag_scrolltab(mouse_y, List.num_buttons - (List.max_buttons - 1))
		List:scroll_list(0, new_start_index)
	end
end'''

PAUSE_COOP_MOUSE_DRAG_RELEASE_NEW = r'''function pause_co_op_menu_mouse_drag_release(event, target_handle, mouse_x, mouse_y)
	if List.scrollbar.tab_grp.handle == target_handle then
		local start_index = List:get_visible_indices()
		List.scrollbar:release_scrolltab(start_index, List.num_buttons - (List.max_buttons - 1))
		List:update_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
		Menu_hint_bar:add_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
		Mouse_input_tracker:subscribe(true)
	end
end'''

PAUSE_COOP_UPDATE_OPTION_NEW = r'''function update_option(option_id)
	if option_id == ID_PRIV then
		game_set_coop_join_type(List:get_data_from_id(ID_PRIV).current_value - 1)
	elseif option_id == ID_FF then
		local value = List:get_data_from_id(ID_FF).current_value - 1
		game_set_coop_friendly_fire(List:get_data_from_id(ID_FF).current_value - 1)
	-- BEGIN DSFL p.wuttke: Option to disable cross-play for Epic build
	elseif option_id == ID_DISABLE_XPLAY then
		game_set_coop_disable_xplay(List:get_data_from_id(ID_DISABLE_XPLAY).current_value > 1)
	-- END DSFL
	-- BEGIN SR4 Fix: stage sr4fix.ini toggles (applied with F2 / Apply changes)
	elseif Sr4_is_cfg_id(option_id) then
		Sr4_coop_stage_cfg_option(option_id)
	-- END SR4 Fix
	end
end'''


def _replace_once(src: str, old: str, new: str, label: str) -> str:
    n = src.count(old)
    if n != 1:
        raise AssertionError(f"{label}: expected exactly 1 match, found {n}")
    return src.replace(old, new, 1)


def _replace_local_function(src: str, name: str, new_func: str, label: str) -> str:
    marker = f"local function {name}("
    start = src.find(marker)
    if start < 0:
        raise AssertionError(f"{label}: local function {name} not found")
    if src.find(marker, start + 1) >= 0:
        raise AssertionError(f"{label}: local function {name} occurs more than once")
    end_pos = src.find("\nend", start)
    if end_pos < 0:
        raise AssertionError(f"{label}: end of local function {name} not found")
    after = end_pos + len("\nend")
    if after < len(src) and src[after] not in "\r\n":
        raise AssertionError(f"{label}: non-top-level end marker for local function {name}")
    return src[:start] + new_func + src[after:]


def _replace_function(src: str, name: str, new_func: str, label: str) -> str:
    marker = f"function {name}("
    start = src.find(marker)
    if start < 0:
        raise AssertionError(f"{label}: function {name} not found")
    if src.find(marker, start + 1) >= 0:
        raise AssertionError(f"{label}: function {name} occurs more than once")
    end_pos = src.find("\nend", start)
    if end_pos < 0:
        raise AssertionError(f"{label}: end of function {name} not found")
    # Top-level closing end must be followed by newline or EOF.
    after = end_pos + len("\nend")
    if after < len(src) and src[after] not in "\r\n":
        raise AssertionError(f"{label}: non-top-level end marker for {name}")
    return src[:start] + new_func + src[after:]


# SR4 Fix: the engine invokes pause_menu_common_open_invite from native code
# when a hosted/joined co-op session starts loading (right after the lobby /
# load begins).  Pushing the invite list on top of the loading screen stalled
# loading behind the pause UI, auto-opened the Steam overlay and left the
# search box over the loading screen.  Keep the function as a no-op; inviting
# friends stays available in-game from pause -> Co-op options -> Invite.
PAUSE_MENU_OPEN_INVITE_NEW = r'''function pause_menu_common_open_invite()
	return
end'''

# ---- pause_options_menu.lua: add "SR4 FIX" entry to the regular Options list ----
OPTIONS_MENU_ID_PATCH = (
    "local ID_MOUSE\t\t\t\t\t= 7\n",
    "local ID_MOUSE\t\t\t\t\t= 7\nlocal ID_SR4FIX\t\t\t\t\t= 8 -- SR4 Fix: mod settings submenu\n",
)
OPTIONS_MENU_ROW_PATCH = (
    "\tAUDIO_INDEX = #Data\t\nend\n",
    "\tAUDIO_INDEX = #Data\t\n\t\n"
    "\t-- SR4 Fix: mod settings submenu (language, default subtitles, startup loading)\n"
    "\tData[#Data + 1] = {\n"
    "\t\ttype = TYPE_BUTTON,\n"
    "\t\tlabel = Sr4_trl(\"SR4 FIX\", \"SR4 FIX\"),\n"
    "\t\tid = ID_SR4FIX,\n"
    "\t}\n"
    "end\n",
)
OPTIONS_MENU_DIFFICULTY_PATCH = (
    "\t\telseif current_id == ID_DIFFICULTY then\n"
    "\t\t\tmenu_common_transition_push(\"pause_options_difficulty\")\t\t\t\n"
    "\t\t\treturn\t\n",
    "\t\telseif current_id == ID_DIFFICULTY then\n"
    "\t\t\tSr4_state.options_fix_mode = false\n"
    "\t\t\tmenu_common_transition_push(\"pause_options_difficulty\")\t\t\t\n"
    "\t\t\treturn\t\n"
    "\t\telseif current_id == ID_SR4FIX then\n"
    "\t\t\tSr4_state.options_fix_mode = true\n"
    "\t\t\tmenu_common_transition_push(\"pause_options_difficulty\")\n"
    "\t\t\treturn\n",
)

# ---- pause_options_difficulty.lua: reuse the native Gameplay options screen
# (shared by main menu and pause) for the "SR4 FIX" submenu when opened from
# pause_options_menu with Sr4_state.options_fix_mode = true. ----
OPTIONS_DIFF_INIT_PATCH = (
    "\tpause_options_difficulty_set_tool_tip(Data[1].tool_tip_text) --(\"X XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX X\") -- Use this to figure out the correct anchor for In_pause_menu\n",
    "\tif Sr4_state.options_fix_mode == true then\n"
    "\t\tSr4_fix_screen_enter()\n"
    "\t\treturn\n"
    "\tend\n\n"
    "\tpause_options_difficulty_set_tool_tip(Data[1].tool_tip_text) --(\"X XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX X\") -- Use this to figure out the correct anchor for In_pause_menu\n",
)
OPTIONS_DIFF_UPDATE_PATCH = (
    "function options_controls_update_option_value()\n\tlocal current_idx = List:get_selection()\n",
    "function options_controls_update_option_value()\n"
    "\tif Sr4_state.options_fix_mode == true then\n"
    "\t\tSr4_fix_apply_option()\n"
    "\t\treturn\n"
    "\tend\n"
    "\tlocal current_idx = List:get_selection()\n",
)
OPTIONS_DIFF_BACK_PATCH = (
    "function options_difficulty_button_b(event, acceleration)\n\t--back up a screen\n",
    "function options_difficulty_button_b(event, acceleration)\n"
    "\tif Sr4_state.options_fix_mode == true then\n"
    "\t\tSr4_fix_screen_leave()\n"
    "\t\treturn\n"
    "\tend\n"
    "\t--back up a screen\n",
)
OPTIONS_DIFF_BUTTON_A_PATCH = (
    "function options_difficulty_button_a(event, acceleration)\n"
    "\toptions_difficulty_nav_right(event, acceleration)\n"
    "end",
    "function options_difficulty_button_a(event, acceleration)\n"
    "\tif Sr4_state.options_fix_mode == true then\n"
    "\t\tlocal row = Data[List:get_selection()]\n"
    "\t\tif row ~= nil and row.sr4_key == \"language\" then\n"
    "\t\t\tList:button_a()\n"
    "\t\t\tSr4_fix_open_lang_dialog()\n"
    "\t\t\treturn\n"
    "\t\tend\n"
    "\t\tList:move_slider(1)\n"
    "\t\tSr4_fix_apply_option()\n"
    "\t\treturn\n"
    "\tend\n"
    "\toptions_difficulty_nav_right(event, acceleration)\n"
    "end",
)
OPTIONS_DIFF_NAV_LR_PATCH = (
    (
        "function options_difficulty_nav_left(event, acceleration)\n"
        "\tList:move_slider(-1)\n"
        "\toptions_controls_update_option_value()\n"
        "end",
        "function options_difficulty_nav_left(event, acceleration)\n"
        "\tif Sr4_state.options_fix_mode == true then\n"
        "\t\tlocal row = Data[List:get_selection()]\n"
        "\t\tif row ~= nil and row.sr4_key == \"language\" then\n"
        "\t\t\treturn\n"
        "\t\tend\n"
        "\t\tList:move_slider(-1)\n"
        "\t\tSr4_fix_apply_option()\n"
        "\t\treturn\n"
        "\tend\n"
        "\tList:move_slider(-1)\n"
        "\toptions_controls_update_option_value()\n"
        "end",
    ),
    (
        "function options_difficulty_nav_right(event, acceleration)\n"
        "\tList:move_slider(1)\n"
        "\toptions_controls_update_option_value()\n"
        "end",
        "function options_difficulty_nav_right(event, acceleration)\n"
        "\tif Sr4_state.options_fix_mode == true then\n"
        "\t\tlocal row = Data[List:get_selection()]\n"
        "\t\tif row ~= nil and row.sr4_key == \"language\" then\n"
        "\t\t\treturn\n"
        "\t\tend\n"
        "\t\tList:move_slider(1)\n"
        "\t\tSr4_fix_apply_option()\n"
        "\t\treturn\n"
        "\tend\n"
        "\tList:move_slider(1)\n"
        "\toptions_controls_update_option_value()\n"
        "end",
    ),
)
OPTIONS_DIFF_START_NEW = r'''function options_difficulty_button_start(event, acceleration)
	if Sr4_state.options_fix_mode == true then
		Sr4_fix_screen_reset(true)
	end
	menu_common_set_screen_data(List, Header_obj, Input_tracker, Screen_back_out_anim, Screen_out_anim)
	Input_tracker:subscribe(false)
	menu_common_transition_pop(4) -- options_difficulty, options, pause_menu_top, menu_common
	bg_saints_slide_out()
end'''
OPTIONS_DIFF_BUTTON_X_NEW = r'''function options_difficulty_button_x(event, acceleration)
	dialog_box_confirmation("OPTIONS_MENU_DEFAULTS_TITLE", "OPTIONS_MENU_DEFAULTS_DESC", "options_difficulty_revert", true, true,1)
end'''
OPTIONS_DIFF_MOUSE_CLICK_NEW = r'''function pause_options_difficulty_mouse_click(event, target_handle, mouse_x, mouse_y)
	if Sr4_state.options_fix_mode == true then
		local hint_index = Menu_hint_bar:get_hint_index(target_handle)
		if hint_index == 1 then
			options_difficulty_button_b()
			return
		end
		if hint_index == 2 then
			options_difficulty_button_x()
			return
		end
		local new_index = List:get_button_index(target_handle)
		if new_index ~= 0 then
			List:set_selection(new_index)
			local row = Data[List:get_selection()]
			if row ~= nil and row.sr4_key == "language" then
				options_difficulty_button_a()
			else
				options_difficulty_nav_right()
			end
			return
		end
		return
	end
	local hint_index = Menu_hint_bar:get_hint_index(target_handle)
	if hint_index == 1 then
		options_difficulty_button_b()
	end
	if hint_index == 2 then
		options_difficulty_button_x()
	end

	local new_index = List:get_button_index(target_handle)
	if new_index ~= 0 then
		List:set_selection(new_index)
		-- Because only toggles are used in this menu, this acts as nav_right
		options_difficulty_nav_right()
	end
	if List:is_left_arrow(target_handle) then
		List:move_slider(-1)
		options_controls_update_option_value()
	end
end'''
OPTIONS_DIFF_REVERT_PATCH = (
    "function options_difficulty_revert(result, action)\n\tif result == 0 then\n",
    "function options_difficulty_revert(result, action)\n"
    "\tif Sr4_state.options_fix_mode == true then\n"
    "\t\tSr4_fix_revert(result, action)\n"
    "\t\treturn\n"
    "\tend\n"
    "\tif result == 0 then\n",
)
OPTIONS_DIFF_POPULATE_PATCH = (
    "function options_difficulty_populate(airplane, subtitles, radio, minimap, pause_focus, film_grain)\n",
    "function options_difficulty_populate(airplane, subtitles, radio, minimap, pause_focus, film_grain)\n"
    "\tif Sr4_state.options_fix_mode == true then\n"
    "\t\treturn\n"
    "\tend\n",
)

OPTIONS_DIFF_FIX_BLOCK = r'''
-- BEGIN SR4 Fix: "SR4 FIX" options submenu (language / subtitles / startup)
local SR4_FIX_ID_LANGUAGE = 101
local SR4_FIX_ID_SUBTITLES = 102
local SR4_FIX_ID_SKIPBOOT = 103

local Sr4_fix_lang_cache = nil
local Sr4_fix_lang_dialog_codes = {}

-- Localized display names for the 10 language entries.  The engine's own
-- sr4fix_lang_name() returns endonyms (FRANÇAIS, ESPAÑOL, 日本語, РУССКИЙ...);
-- passing those raw strings to the native Vdo_dialog forced the compact-wide
-- label widening path / DirectWrite fallback and caused Cyrillic lag.  The
-- dialog now shows localized names from the same sr4fix_trl bridge as the rest
-- of the SR4 FIX UI, encoded through Sr4_make_label for native glyphs.
local Sr4_fix_lang_names = {
	auto = { "AUTO (GAME)", "АВТО (ГРА)" },
	us = { "ENGLISH", "АНГЛІЙСЬКА" },
	fr = { "FRENCH", "ФРАНЦУЗЬКА" },
	de = { "GERMAN", "НІМЕЦЬКА" },
	it = { "ITALIAN", "ІТАЛІЙСЬКА" },
	es = { "SPANISH", "ІСПАНСЬКА" },
	pl = { "POLISH", "ПОЛЬСЬКА" },
	ru = { "RUSSIAN", "РОСІЙСЬКА" },
	jp = { "JAPANESE", "ЯПОНСЬКА" },
	uk = { "UKRAINIAN", "УКРАЇНСЬКА" },
}

local function Sr4_fix_lang_cache_key()
	local lang = "auto"
	if sr4fix_cfg_get ~= nil then
		local v = sr4fix_cfg_get("language")
		if v ~= nil then
			lang = tostring(v)
		end
	end
	return lang
end

local function Sr4_fix_lang_entries()
	local key = Sr4_fix_lang_cache_key()
	if Sr4_fix_lang_cache ~= nil and Sr4_fix_lang_cache.lang == key then
		return Sr4_fix_lang_cache.codes, Sr4_fix_lang_cache.names
	end
	local codes = {}
	local labels = {}
	if sr4fix_lang_count ~= nil and sr4fix_lang_code ~= nil and sr4fix_lang_name ~= nil then
		local n = tonumber(sr4fix_lang_count()) or 0
		for i = 1, n do
			local code = sr4fix_lang_code(tostring(i))
			local name = sr4fix_lang_name(tostring(i))
			if code ~= nil and name ~= nil then
				code = tostring(code)
				name = tostring(name)
				local localized = Sr4_fix_lang_names[code]
				if localized ~= nil then
					name = Sr4_L(localized[1], localized[2])
				end
				codes[#codes + 1] = code
				labels[#labels + 1] = Sr4_make_label(name, "")
			end
		end
	end
	if #codes == 0 then
		codes = { "auto", "uk" }
		labels = {
			Sr4_make_label(Sr4_L("AUTO (GAME)", "АВТО (ГРА)"), ""),
			Sr4_make_label(Sr4_L("UKRAINIAN", "УКРАЇНСЬКА"), ""),
		}
	end
	Sr4_fix_lang_cache = { lang = key, codes = codes, names = labels }
	return codes, labels
end

local function Sr4_fix_cfg_is_on(key)
	local v = nil
	if sr4fix_cfg_get ~= nil then
		v = sr4fix_cfg_get(key)
	end
	return v == "1" or v == "ON" or v == "on" or v == "true" or v == true
end

local function Sr4_fix_make_toggle(id, key, label, options, values, current, tip)
	return {
		type = TYPE_TOGGLE,
		label = label,
		options = options,
		option_values = values,
		current_value = current,
		tool_tip_text = tip,
		id = id,
		sr4_key = key,
	}
end

local function Sr4_fix_make_button(id, key, label, tip)
	return {
		type = TYPE_BUTTON,
		label = label,
		tool_tip_text = tip,
		id = id,
		sr4_key = key,
	}
end

local function Sr4_fix_language_tip()
	return Sr4_trl("Language: switches the game's native menus and text immediately.",
		"Мова: одразу перемикає рідні меню та тексти гри.")
end

local function Sr4_fix_language_page_tip()
	return Sr4_trl("Choose the interface language.", "Виберіть мову інтерфейсу.")
end

local function Sr4_fix_build_data()
	local onoff = { Sr4_trl("OFF", "ВИМК."), Sr4_trl("ON", "УВІМК.") }
	Data = {}
	Data[#Data + 1] = Sr4_fix_make_button(SR4_FIX_ID_LANGUAGE, "language",
		Sr4_trl("LANGUAGE", "МОВА"), Sr4_fix_language_tip())
	Data[#Data + 1] = Sr4_fix_make_toggle(SR4_FIX_ID_SUBTITLES, "subtitles_en",
		Sr4_trl("DEFAULT SUBTITLES", "СУБТИТРИ ЗА ЗАМОВЧУВАННЯМ"),
		onoff, { "0", "1" }, Sr4_fix_cfg_is_on("subtitles_en") and 2 or 1,
		Sr4_trl("Subtitles: ON = force English; OFF = native subtitles. Live.",
			"Субтитри: УВІМК. — англійською; ВИМК. — рідні субтитри. Одразу."))
	Data[#Data + 1] = Sr4_fix_make_toggle(SR4_FIX_ID_SKIPBOOT, "skip_boot",
		Sr4_trl("SKIP STARTUP LOADING", "ПРОПУСТИТИ СТАРТОВЕ ЗАВАНТАЖЕННЯ"),
		onoff, { "0", "1" }, Sr4_fix_cfg_is_on("skip_boot") and 2 or 1,
		Sr4_trl("Skip startup loading: no logos; menu sooner after a restart.",
			"Пропуск стартового завантаження: без логотипів; меню швидше після перезапуску."))
end

local function Sr4_fix_set_tooltip_index(idx)
	local row = Data[idx]
	if row ~= nil and row.tool_tip_text ~= nil then
		pause_options_difficulty_set_tool_tip(row.tool_tip_text)
	end
end

local function Sr4_fix_refresh_hints()
	if Menu_hint_bar == nil or Menu_hint_bar.set_hints == nil then
		return
	end
	local hint_data = {
		{CTRL_MENU_BUTTON_B, "MENU_BACK"},
	}
	if game_get_platform() == "PC" then
		hint_data[2] = {CTRL_BUTTON_X, "MENU_RESTORE_DEFAULTS"}
	end
	Menu_hint_bar:set_hints(hint_data)
	if game_get_platform() == "PC" and Menu_hint_bar.set_highlight ~= nil then
		Menu_hint_bar:set_highlight(0)
	end
end

local function Sr4_fix_rebind_mouse()
	if Mouse_input_tracker ~= nil and game_get_platform() == "PC" then
		Mouse_input_tracker:remove_all()
		List:add_mouse_inputs("pause_options_difficulty", Mouse_input_tracker)
		Menu_hint_bar:add_mouse_inputs("pause_options_difficulty", Mouse_input_tracker)
		Mouse_input_tracker:subscribe(true)
	end
end

function Sr4_fix_redraw(keep_sel)
	Sr4_fix_build_data()
	if keep_sel == nil or Data[keep_sel] == nil then
		keep_sel = 1
	end
	if Header_obj ~= nil then
		Header_obj:set_text(Sr4_trl("SR4 FIX", "SR4 FIX"), Screen_width)
	end
	List:draw_items(Data, keep_sel, Screen_width, nil, nil, nil, false)
	Sr4_fix_set_tooltip_index(keep_sel)
	Sr4_fix_refresh_hints()
	Sr4_fix_rebind_mouse()
end

-- Resets the SR4 FIX screen state (dialog guard, cached entries, pending
-- dialog codes).  Passing true also clears the mode flags, used when Start
-- pops the menu stack (native quick-resume from the SR4 FIX screen).
function Sr4_fix_screen_reset(clear_fix_mode)
	Sr4_state.fix_lang_dialog_open = false
	Sr4_fix_lang_dialog_codes = {}
	Sr4_fix_lang_cache = nil
	if clear_fix_mode == true then
		Sr4_state.options_fix_mode = false
		Sr4_state.fix_active = false
	end
end

-- Opens the native Vdo_dialog window with all 10 language options via the
-- dialog.lua dialog_box_open_many() helper (first 4 labels native, the rest
-- appended as native OPTION widgets).  The dialog is modal; closing it returns
-- control to this SR4 FIX screen without touching the menu stack.
function Sr4_fix_open_lang_dialog()
	if Sr4_state.fix_lang_dialog_open == true then
		return
	end
	if dialog_box_open_many == nil then
		return
	end
	local codes, names = Sr4_fix_lang_entries()
	if #codes == 0 then
		return
	end
	local cur_lang = Sr4_fix_lang_cache_key()
	local cur_idx = 1
	for i = 1, #codes do
		if codes[i] == cur_lang then
			cur_idx = i
		end
	end
	local default_idx = cur_idx - 1
	if default_idx < 0 then
		default_idx = 0
	end
	Sr4_fix_lang_dialog_codes = codes
	Sr4_state.fix_lang_dialog_open = true
	local handle = dialog_box_open_many(
		Sr4_trl("LANGUAGE", "МОВА"),
		Sr4_fix_language_page_tip(),
		names,
		"Sr4_fix_lang_dialog_cb",
		default_idx,
		DIALOG_PRIORITY_ACTION)
	if handle == nil then
		Sr4_state.fix_lang_dialog_open = false
		Sr4_fix_lang_dialog_codes = {}
	end
end

function Sr4_fix_lang_dialog_cb(result, action)
	Sr4_state.fix_lang_dialog_open = false
	local codes = Sr4_fix_lang_dialog_codes
	Sr4_fix_lang_dialog_codes = {}
	if result == nil or result < 0 or result >= #codes then
		return
	end
	local code = codes[result + 1]
	if code == nil then
		return
	end
	code = tostring(code)
	local cur_lang = Sr4_fix_lang_cache_key()
	if code == cur_lang then
		return
	end
	local ok = false
	if sr4fix_cfg_set ~= nil then
		ok = sr4fix_cfg_set("language", code) == true
	end
	Sr4_fix_lang_cache = nil
	Sr4_fix_redraw(1)
	if ok then
		Sr4_refresh_newsticker()
		if sr4fix_lang_live_ok ~= nil and sr4fix_lang_live_ok() ~= true then
			dialog_box_message("MENU_TITLE_WARNING", Sr4_trl(
				"Language: if native menus do not change, restart the game.",
				"Мова: якщо рідні меню не змінилися, перезапустіть гру."))
		end
	else
		dialog_box_message("MENU_TITLE_WARNING", Sr4_trl(
			"Could not save the SR4 Fix setting to sr4fix.ini. Check that the game folder is writable.",
			"Не вдалося зберегти налаштування SR4 Fix у sr4fix.ini. Перевірте, чи дозволено запис у теку гри."))
	end
	-- The live engine switch ran inside sr4fix_cfg_set (tables + fonts +
	-- text_refresh_all). Schedule one deferred next-tick relayout for the
	-- active patched screens instead of rebuilding them inside this input
	-- callback; C bumps the epoch after the post-load pass.
	Sr4_loc_check_refresh()
end

-- Deferred next-tick relayout for this screen (scheduled by
-- Sr4_loc_refresh_tick after a live language switch). Rebuilds the SR4 FIX
-- rows through the same native draw_items/set_text paths, preserving selection.
function Sr4_fix_loc_refresh()
	if Sr4_state.fix_active ~= true or Sr4_state.options_fix_mode ~= true then
		return
	end
	if Header_obj == nil or List == nil then
		return
	end
	local sel = 1
	if List.get_selection ~= nil then
		local s = List:get_selection()
		if type(s) == "number" and s >= 1 then
			sel = s
		end
	end
	Sr4_fix_redraw(sel)
end

function Sr4_fix_screen_enter()
	Sr4_state.fix_active = true
	Sr4_loc_sync_epoch()
	Sr4_state.fix_lang_dialog_open = false
	Sr4_fix_lang_dialog_codes = {}
	Sr4_fix_lang_cache = nil
	Data = {}
	Sr4_fix_build_data()
	pause_options_difficulty_set_tool_tip(Data[1].tool_tip_text)
	local anim_h = vint_object_find("animate_in", 0, Difficulty_doc_handle)
	lua_play_anim(anim_h, 0, Difficulty_doc_handle)
	Header_obj:set_text(Sr4_trl("SR4 FIX", "SR4 FIX"), Screen_width)

	Input_tracker = Vdo_input_tracker:new()
	Input_tracker:add_input("select", "options_difficulty_button_a", 50)
	Input_tracker:add_input("back", "options_difficulty_button_b", 50)
	if In_pause_menu then
		Input_tracker:add_input("pause", "options_difficulty_button_start", 50)
	end
	Input_tracker:add_input("alt_select", "options_difficulty_button_x", 50)
	Input_tracker:add_input("nav_up", "options_difficulty_nav_up", 50)
	Input_tracker:add_input("nav_down", "options_difficulty_nav_down", 50)
	Input_tracker:add_input("nav_left", "options_difficulty_nav_left", 50)
	Input_tracker:add_input("nav_right", "options_difficulty_nav_right", 50)
	Input_tracker:subscribe(false)

	Sr4_fix_refresh_hints()

	List:draw_items(Data, 1, Screen_width)
	menu_common_set_list_style(List, Header_obj, Screen_width)
	menu_common_set_screen_data(List, Header_obj, Input_tracker, Screen_back_out_anim, Screen_slide_out_anim)

	if game_get_platform() == "PC" then
		Mouse_input_tracker = Vdo_input_tracker:new()
		List:add_mouse_inputs("pause_options_difficulty", Mouse_input_tracker)
		Menu_hint_bar:add_mouse_inputs("pause_options_difficulty", Mouse_input_tracker)
		Mouse_input_tracker:subscribe(true)
	end
end

function Sr4_fix_screen_leave()
	Sr4_state.fix_active = false
	Sr4_state.fix_lang_dialog_open = false
	Sr4_fix_lang_dialog_codes = {}
	Sr4_fix_lang_cache = nil
	List:button_b()
	Input_tracker:subscribe(false)
	if Mouse_input_tracker ~= nil then
		Mouse_input_tracker:subscribe(false)
	end
	List:enable_toggle_input(false)
	local anim_h = vint_object_find("animate_out", 0, Difficulty_doc_handle)
	lua_play_anim(anim_h, 0, Difficulty_doc_handle)
	menu_common_stack_remove()
	menu_common_transition_pop(1)
end

function Sr4_fix_apply_option()
	local idx = List:get_selection()
	local row = Data[idx]
	if row == nil or row.sr4_key == nil then
		return
	end
	if row.sr4_key == "language" then
		-- LANGUAGE is a TYPE_BUTTON row: only button_a / a mouse click on
		-- the row opens the native language dialog; slider keys and generic
		-- apply paths never change or open it (native move_slider is a no-op
		-- for buttons).
		return
	end
	local item = nil
	if List ~= nil and List.get_data_from_id ~= nil and row.id ~= nil then
		item = List:get_data_from_id(row.id)
	end
	if item == nil then
		item = row
	end
	local value = nil
	if item.option_values ~= nil and item.current_value ~= nil then
		value = item.option_values[item.current_value]
	end
	if value == nil then
		return
	end
	local ok = false
	if sr4fix_cfg_set ~= nil then
		ok = sr4fix_cfg_set(row.sr4_key, tostring(value)) == true
	end
	Sr4_fix_redraw(idx)
	if not ok then
		dialog_box_message("MENU_TITLE_WARNING", Sr4_trl(
			"Could not save the SR4 Fix setting to sr4fix.ini. Check that the game folder is writable.",
			"Не вдалося зберегти налаштування SR4 Fix у sr4fix.ini. Перевірте, чи дозволено запис у теку гри."))
		return
	end
end

function Sr4_fix_revert(result, action)
	if result ~= 0 then
		return
	end
	Sr4_state.fix_lang_dialog_open = false
	Sr4_fix_lang_dialog_codes = {}
	Sr4_fix_lang_cache = nil
	local defaults = {
		{ "language", "auto" },
		{ "subtitles_en", "0" },
		{ "skip_boot", "0" },
	}
	local ok = true
	if sr4fix_cfg_set ~= nil then
		for i = 1, #defaults do
			if sr4fix_cfg_set(defaults[i][1], defaults[i][2]) ~= true then
				ok = false
			end
		end
	else
		ok = false
	end
	Sr4_fix_redraw(1)
	if ok then
		Sr4_refresh_newsticker()
		-- Reset may have switched the live engine language (epoch bump):
		-- schedule the deferred next-tick relayout for the active screens.
		Sr4_loc_check_refresh()
	else
		dialog_box_message("MENU_TITLE_WARNING", Sr4_trl(
			"Could not save the SR4 Fix defaults to sr4fix.ini. Check that the game folder is writable.",
			"Не вдалося зберегти типові налаштування SR4 Fix у sr4fix.ini. Перевірте, чи дозволено запис у теку гри."))
	end
end
-- END SR4 Fix options submenu
'''

DIALOG_EXTRA_BLOCK = r'''
-- BEGIN SR4 Fix: multi-option native dialog (Lua-only Plan B)
-- Native dialog_box_open / dialog_box_create_internal pass only 4 option
-- strings, and dialog_populate is the engine's widget-push target.  This
-- block keeps native usage untouched and lets dialog_box_open_many() pass
-- the first 4 labels to the native binding, then append the remaining labels
-- as OPTION widgets once the engine's OPTION pushes for that handle finish.
local Sr4_dialog_extra_pending = {} -- handle -> { extras = { labels }, expected = k }
local Sr4_dialog_extra_active = {}  -- handle -> state while the engine pushes widgets

function Sr4_dialog_clear_extras(handle)
	Sr4_dialog_extra_pending[handle] = nil
	Sr4_dialog_extra_active[handle] = nil
end

function Sr4_dialog_populate_extra(handle, widget_type)
	if widget_type == DIALOG_WIDGET_TYPE_TITLE then
		local p = Sr4_dialog_extra_pending[handle]
		if p ~= nil then
			Sr4_dialog_extra_active[handle] = { extras = p.extras, expected = p.expected, seen = 0 }
		else
			Sr4_dialog_extra_active[handle] = nil
		end
		return
	end
	if widget_type ~= DIALOG_WIDGET_TYPE_OPTION then
		return
	end
	local st = Sr4_dialog_extra_active[handle]
	if st == nil then
		return
	end
	st.seen = st.seen + 1
	if st.seen < st.expected then
		return
	end
	Sr4_dialog_extra_active[handle] = nil
	local d = Dialogs[handle]
	if d == nil then
		return
	end
	for i = 1, #st.extras do
		local widget_num = d.widgets_count
		d[widget_num] = {
			type = DIALOG_WIDGET_TYPE_OPTION,
			has_second_option = false,
			disabled = false,
			tag_1 = st.extras[i],
			tag_2 = "",
			option_id = st.expected + i - 1,
		}
		d.widgets_count = widget_num + 1
	end
end

function dialog_box_open_many(header, body, labels, callback, default, priority)
	if labels == nil then
		return nil
	end
	local n = #labels
	local k = n
	if k > 4 then
		k = 4
	end
	if k < 1 then
		return nil
	end
	local handle = dialog_box_create_internal(header, body,
		callback or "dialog_box_do_nothing",
		priority or DIALOG_PRIORITY_ACTION, false, false,
		labels[1], labels[2], labels[3], labels[4],
		default or 0, true, false, true, -1)
	if n > k and handle ~= nil then
		local extras = {}
		for i = k + 1, n do
			extras[#extras + 1] = labels[i]
		end
		Sr4_dialog_extra_pending[handle] = { extras = extras, expected = k }
	end
	return handle
end
-- END SR4 Fix multi-option native dialog
'''
def load_originals(originals_dir: Path) -> dict[str, str]:
    files: dict[str, str] = {}
    for name, rel in ORIGINAL_RELPATHS.items():
        p = originals_dir / rel
        if not p.is_file():
            raise FileNotFoundError(p)
        text = p.read_bytes().decode("utf-8")
        if text.startswith("\ufeff"):
            text = text[1:]
        files[name] = text.replace("\r\n", "\n").replace("\r", "\n")
    return files


def patch_all(originals: dict[str, str]) -> dict[str, str]:
    out: dict[str, str] = {}

    # ---- main_menu_common.lua: append helper block ----
    s = originals["main_menu_common.lua"]
    # SR4 Fix (issue 13): the Silverlink/Steam/Epic login id is inserted into
    # SL_LOGIN_DISPLAY via vint_insert_values_in_string(), which widens raw
    # UTF-8 as Latin-1; wrap it in Sr4_make_label() to get a 0x81 wide blob.
    s = _replace_once(
        s,
        '\t\tlocal insert_values = { [0] = login_id_tag}\n',
        '\t\tlocal insert_values = { [0] = Sr4_make_label(login_id_tag)}\n',
        "main_menu_common login insert_values",
    )
    out["main_menu_common.lua"] = s

    # ---- pause_menu_common.lua: append helper block + suppress auto-invite ----
    s = originals["pause_menu_common.lua"]
    s = _replace_function(s, "pause_menu_common_open_invite", PAUSE_MENU_OPEN_INVITE_NEW,
                           "pause_menu_common open_invite")
    out["pause_menu_common.lua"] = s

    # ---- main_menu_coop_top.lua ----
    s = originals["main_menu_coop_top.lua"]
    for i, (old, new) in enumerate(TOP_PATCHES, 1):
        s = _replace_once(s, old, new, f"main_menu_coop_top patch {i}")
    s = _replace_function(s, "main_menu_coop_top_button_a", TOP_BUTTON_A_NEW, "main_menu_coop_top button_a")
    s = _replace_once(
        s,
        "function main_menu_coop_top_init()\n\t-- Subscribe to the button presses we need\n",
        "function main_menu_coop_top_init()\n\tSr4_state.coop_top_active = true\n\tSr4_loc_sync_epoch()\n\t-- Subscribe to the button presses we need\n",
        "main_menu_coop_top init loc state",
    )
    s = _replace_once(
        s,
        "function main_menu_coop_top_cleanup()\n\tif Online_check_thread ~= -1 then\n",
        "function main_menu_coop_top_cleanup()\n\tSr4_state.coop_top_active = false\n\tif Online_check_thread ~= -1 then\n",
        "main_menu_coop_top cleanup loc state",
    )
    s = s.rstrip("\n") + "\n\n" + TOP_LOC_REFRESH_NEW + "\n"
    out["main_menu_coop_top.lua"] = s

    # ---- main_menu_coop.lua ----
    s = originals["main_menu_coop.lua"]
    for i, (old, new) in enumerate(COOP_PATCHES, 1):
        s = _replace_once(s, old, new, f"main_menu_coop patch {i}")
    out["main_menu_coop.lua"] = s

    # ---- pause_invite_friends.lua ----
    s = originals["pause_invite_friends.lua"]
    for i, (old, new) in enumerate(INVITE_PATCHES, 1):
        s = _replace_once(s, old, new, f"pause_invite_friends patch {i}")
    s = _replace_local_function(s, "build_hint_bar", INVITE_HINT_BAR_NEW, "pause_invite_friends build_hint_bar")
    s = _replace_function(s, "pause_invite_friends_init", INVITE_INIT_NEW, "pause_invite_friends init")
    s = _replace_function(s, "pause_invite_friends_get_list", INVITE_GET_LIST_NEW, "pause_invite_friends get_list")
    s = _replace_function(s, "pause_invite_friends_do_responder", INVITE_DO_RESPONDER_NEW, "pause_invite_friends do_responder")
    s = _replace_function(s, "pause_invite_friends_button_a", INVITE_BUTTON_A_NEW, "pause_invite_friends button_a")
    s = _replace_function(s, "pause_invite_refresh_syslink", INVITE_REFRESH_NEW, "pause_invite_refresh_syslink")
    s = _replace_function(s, "pause_invite_friends_exited", INVITE_EXITED_NEW, "pause_invite_friends exited")
    s = _replace_function(s, "pause_invite_friends_mouse_click", INVITE_MOUSE_CLICK_NEW, "pause_invite_friends mouse_click")
    s = _replace_function(s, "pause_invite_friends_button_b", INVITE_BUTTON_B_NEW, "pause_invite_friends button_b")
    if "function pause_invite_friends_search_poll(" not in s:
        s = s.rstrip("\n") + "\n\n" + INVITE_SEARCH_POLL_NEW + "\n\n" + INVITE_FILTER_FUNCS + "\n"
    if "function Sr4_invite_loc_refresh(" not in s:
        s = s.rstrip("\n") + "\n\n" + INVITE_LOC_REFRESH_NEW + "\n"
    out["pause_invite_friends.lua"] = s

    # ---- pause_co_op_menu.lua: split Steam/Epic invites + in-game sr4fix.ini settings ----
    s = originals["pause_co_op_menu.lua"]
    s = _replace_once(s, PAUSE_COOP_ID_PATCH[0], PAUSE_COOP_ID_PATCH[1], "pause_co_op_menu IDs")
    s = _replace_once(s, PAUSE_COOP_HELPERS_PATCH[0], PAUSE_COOP_HELPERS_PATCH[1], "pause_co_op_menu helpers")
    s = _replace_function(s, "pause_co_op_build_data", PAUSE_COOP_BUILD_DATA_NEW, "pause_co_op_build_data")
    s = _replace_function(s, "pause_co_op_menu_init", PAUSE_COOP_INIT_NEW, "pause_co_op_menu_init")
    s = _replace_function(s, "pause_co_op_menu_cleanup", PAUSE_COOP_CLEANUP_NEW, "pause_co_op_menu_cleanup")
    s = _replace_function(s, "pause_co_op_menu_nav_up", PAUSE_COOP_NAV_UP_NEW, "pause_co_op_menu_nav_up")
    s = _replace_function(s, "pause_co_op_menu_nav_down", PAUSE_COOP_NAV_DOWN_NEW, "pause_co_op_menu_nav_down")
    s = _replace_function(s, "pause_co_op_menu_nav_left", PAUSE_COOP_NAV_LEFT_NEW, "pause_co_op_menu_nav_left")
    s = _replace_function(s, "pause_co_op_menu_nav_right", PAUSE_COOP_NAV_RIGHT_NEW, "pause_co_op_menu_nav_right")
    s = _replace_function(s, "pause_co_op_menu_button_a", PAUSE_COOP_BUTTON_A_NEW, "pause_co_op_menu_button_a")
    s = _replace_function(s, "pause_co_op_menu_button_b", PAUSE_COOP_BUTTON_B_NEW, "pause_co_op_menu_button_b")
    s = _replace_function(s, "pause_co_op_kick_complete", PAUSE_COOP_KICK_COMPLETE_NEW, "pause_co_op_kick_complete")
    s = _replace_function(s, "update_option", PAUSE_COOP_UPDATE_OPTION_NEW, "update_option")
    s = _replace_function(s, "pause_co_op_menu_mouse_click", PAUSE_COOP_MOUSE_CLICK_NEW, "pause_co_op_menu_mouse_click")
    s = _replace_function(s, "pause_co_op_menu_mouse_move", PAUSE_COOP_MOUSE_MOVE_NEW, "pause_co_op_menu_mouse_move")
    s = _replace_function(s, "pause_co_op_monitor_co_op_active", PAUSE_COOP_MONITOR_NEW, "pause_co_op_monitor_co_op_active")
    # SR4 Fix: gained_focus runs when an invite screen pops back to this
    # screen (new global function; engine invokes <screen>_gained_focus).
    if "function pause_co_op_menu_gained_focus(" not in s:
        s = s.rstrip("\n") + "\n\n" + PAUSE_COOP_GAINED_FOCUS_NEW + "\n"
    # X (restore defaults) confirmation handler (new global functions).
    if "function pause_co_op_menu_button_x(" not in s:
        s = s.rstrip("\n") + "\n\n" + PAUSE_COOP_BUTTON_X_NEW + "\n"
    # Mouse scroll / scrollbar drag handlers bound by Vdo_mega_list:add_mouse_inputs.
    for fname, fsrc in (
        ("pause_co_op_menu_mouse_scroll", PAUSE_COOP_MOUSE_SCROLL_NEW),
        ("pause_co_op_menu_mouse_drag", PAUSE_COOP_MOUSE_DRAG_NEW),
        ("pause_co_op_menu_mouse_drag_release", PAUSE_COOP_MOUSE_DRAG_RELEASE_NEW),
    ):
        if f"function {fname}(" not in s:
            s = s.rstrip("\n") + "\n\n" + fsrc + "\n"
    out["pause_co_op_menu.lua"] = s

    # ---- pause_options_display_cal.lua ----
    s = originals["pause_options_display_cal.lua"]
    for i, (old, new) in enumerate(DISPLAY_CAL_PATCHES, 1):
        s = _replace_once(s, old, new, f"pause_options_display_cal patch {i}")
    out["pause_options_display_cal.lua"] = s

    # ---- pause_options_menu.lua: add SR4 FIX entry to regular Options ----
    s = originals["pause_options_menu.lua"]
    s = _replace_once(s, OPTIONS_MENU_ID_PATCH[0], OPTIONS_MENU_ID_PATCH[1], "pause_options_menu ID")
    s = _replace_once(s, OPTIONS_MENU_ROW_PATCH[0], OPTIONS_MENU_ROW_PATCH[1], "pause_options_menu row")
    s = _replace_once(s, OPTIONS_MENU_DIFFICULTY_PATCH[0], OPTIONS_MENU_DIFFICULTY_PATCH[1],
                      "pause_options_menu button_a")
    out["pause_options_menu.lua"] = s

    # ---- pause_options_difficulty.lua: SR4 FIX submenu branch ----
    s = originals["pause_options_difficulty.lua"]
    diff_patches = (
        OPTIONS_DIFF_INIT_PATCH,
        OPTIONS_DIFF_UPDATE_PATCH,
        OPTIONS_DIFF_BACK_PATCH,
        OPTIONS_DIFF_REVERT_PATCH,
        OPTIONS_DIFF_POPULATE_PATCH,
        OPTIONS_DIFF_BUTTON_A_PATCH,
    ) + OPTIONS_DIFF_NAV_LR_PATCH
    for i, (old, new) in enumerate(diff_patches, 1):
        s = _replace_once(s, old, new, f"pause_options_difficulty patch {i}")
    s = _replace_function(s, "options_difficulty_button_start", OPTIONS_DIFF_START_NEW,
                          "pause_options_difficulty button_start")
    s = _replace_function(s, "options_difficulty_button_x", OPTIONS_DIFF_BUTTON_X_NEW,
                          "pause_options_difficulty button_x")
    s = _replace_function(s, "pause_options_difficulty_mouse_click", OPTIONS_DIFF_MOUSE_CLICK_NEW,
                          "pause_options_difficulty mouse_click")
    s = s.rstrip("\n") + "\n\n" + OPTIONS_DIFF_FIX_BLOCK + "\n"
    out["pause_options_difficulty.lua"] = s

    # ---- dialog.lua: Lua-only multi-option native dialog (Plan B) ----
    s = originals["dialog.lua"]
    s = _replace_once(
        s,
        "\tlocal widget_num = Dialogs[handle].widgets_count\n"
        "\tDialogs[handle][widget_num] = widget\n"
        "\tDialogs[handle].widgets_count = widget_num + 1\n"
        "end\n",
        "\tlocal widget_num = Dialogs[handle].widgets_count\n"
        "\tDialogs[handle][widget_num] = widget\n"
        "\tDialogs[handle].widgets_count = widget_num + 1\n"
        "\tSr4_dialog_populate_extra(handle, widget_type)\n"
        "end\n",
        "dialog_populate extra hook",
    )
    s = _replace_once(
        s,
        "\telseif dialog_operation == DIALOG_OPERATION_CLOSE then\n"
        "\t\tlocal dialog_data = Dialogs[handle]\n"
        "\t\tlocal dialog = dialog_data.object\n",
        "\telseif dialog_operation == DIALOG_OPERATION_CLOSE then\n"
        "\t\tlocal dialog_data = Dialogs[handle]\n"
        "\t\tSr4_dialog_clear_extras(handle)\n"
        "\t\tlocal dialog = dialog_data.object\n",
        "dialog_build close clears extras",
    )
    s = s.rstrip("\n") + "\n\n" + DIALOG_EXTRA_BLOCK + "\n"
    out["dialog.lua"] = s

    # ---- game_lobby.lua ----
    s = originals["game_lobby.lua"]
    for i, (old, new) in enumerate(GAME_LOBBY_PATCHES, 1):
        s = _replace_once(s, old, new, f"game_lobby patch {i}")
    s = _replace_local_function(s, "build_hint_bar", GAME_LOBBY_HINT_BAR_NEW, "game_lobby build_hint_bar")
    s = _replace_once(
        s,
        "function game_lobby_init()\n\tgame_lobby_peg_loaded_called = 0",
        "function game_lobby_init()\n\tSr4_state.lobby_active = true\n\tSr4_loc_sync_epoch()\n\tgame_lobby_peg_loaded_called = 0",
        "game_lobby init loc state",
    )
    s = _replace_function(s, "game_lobby_cleanup", GAME_LOBBY_CLEANUP_NEW, "game_lobby cleanup")
    s = _replace_function(s, "game_lobby_show_main", GAME_LOBBY_SHOW_MAIN_NEW, "game_lobby show_main")
    s = _replace_function(s, "game_lobby_retrieve_invite", GAME_LOBBY_RETRIEVE_INVITE_NEW, "game_lobby retrieve_invite")
    s = _replace_function(s, "game_lobby_show_invite", GAME_LOBBY_SHOW_INVITE_NEW, "game_lobby show_invite")
    s = _replace_function(s, "game_lobby_invite_populate", GAME_LOBBY_POPULATE_NEW, "game_lobby invite_populate")
    s = _replace_function(s, "game_lobby_invite_friend", GAME_LOBBY_INVITE_FRIEND_NEW, "game_lobby invite_friend")
    s = _replace_function(s, "game_lobby_button_a", GAME_LOBBY_BUTTON_A_NEW, "game_lobby button_a")
    s = _replace_function(s, "game_lobby_button_x", GAME_LOBBY_BUTTON_X_NEW, "game_lobby button_x")
    s = _replace_function(s, "game_lobby_mouse_click", GAME_LOBBY_MOUSE_CLICK_NEW, "game_lobby mouse_click")
    # SR4 Fix: F1/F2/F3 friend-list filter handlers + search revision poll.
    if "function game_lobby_filter_apply(" not in s:
        s = s.rstrip("\n") + "\n\n" + GAME_LOBBY_FILTER_FUNCS + "\n\n" + GAME_LOBBY_SEARCH_POLL_NEW + "\n"
    if "function Sr4_lobby_loc_refresh(" not in s:
        s = s.rstrip("\n") + "\n\n" + GAME_LOBBY_LOC_REFRESH_NEW + "\n"
    out["game_lobby.lua"] = s

    # Every patched script carries the helper block so that each entry-point
    # screen is self-contained no matter which common script the engine has
    # loaded in the current Lua state.  Helper functions are idempotent; the
    # mutable state is the single shared Sr4_state table created above.
    for name in PATCH_ORDER:
        out[name] = out[name].rstrip("\n") + "\n" + HELPER_BLOCK

    return out


def c_ident(name: str) -> str:
    return "sr4_lua_" + re.sub(r"[^0-9a-zA-Z_]", "_", name)


def generate_c(patched: dict[str, str]) -> tuple[str, str]:
    h_lines = [
        "/* sr4_ui_lua_data.h - GENERATED by tools/lua_ui/patch_lua.py; do not edit. */",
        "#ifndef SR4_UI_LUA_DATA_H",
        "#define SR4_UI_LUA_DATA_H",
        "",
        "#include <stddef.h>",
        "",
    ]
    c_lines = [
        "/* sr4_ui_lua_data.c - GENERATED by tools/lua_ui/patch_lua.py; do not edit. */",
        '#include "sr4_ui_lua_data.h"',
        "",
    ]
    for name in PATCH_ORDER:
        data = patched[name].encode("utf-8")
        ident = c_ident(name)
        h_lines.append(f"extern const unsigned char {ident}[];")
        h_lines.append(f"extern const size_t {ident}_len;")
        c_lines.append(f"const unsigned char {ident}[] = {{")
        for off in range(0, len(data), 16):
            chunk = data[off:off + 16]
            c_lines.append("    " + ", ".join(f"0x{b:02x}" for b in chunk) + ",")
        c_lines.append("};")
        c_lines.append(f"const size_t {ident}_len = {len(data)};")
        c_lines.append("")
    h_lines += ["", "#endif /* SR4_UI_LUA_DATA_H */", ""]
    return "\n".join(c_lines), "\n".join(h_lines)


BANNED_STDLIB_PATTERNS = [
    ("string library", r"%f[%w_]string%."),
    ("table library", r"%f[%w_]table%."),
    ("math library", r"%f[%w_]math%."),
    ("os library", r"%f[%w_]os%."),
    ("io library", r"%f[%w_]io%."),
    ("debug library", r"%f[%w_]debug%."),
    ("package library", r"%f[%w_]package%."),
    ("coroutine library", r"%f[%w_]coroutine%."),
]


def check_banned_stdlib(patched: dict[str, str]) -> None:
    """Game scripts only have Lua's base library; reject string/table/math/etc."""
    for name in PATCH_ORDER:
        code = re.sub(r"--[^\n]*", "", patched[name])
        for label, pat in BANNED_STDLIB_PATTERNS:
            m = re.search(pat, code)
            if m:
                line = code.count("\n", 0, m.start()) + 1
                snippet = code[m.start():m.start() + 40].splitlines()[0]
                raise AssertionError(f"{name}:{line}: uses {label}: {snippet!r}")


def check_lua_syntax(patched: dict[str, str]) -> None:
    """Compile each patched chunk with lupa (Lua 5.1) when available."""
    try:
        from lupa import lua51  # type: ignore
    except Exception:
        try:
            import lupa  # type: ignore
            lua51 = lupa.LuaRuntime
        except Exception as exc:  # pragma: no cover
            print(f"[patch_lua] WARNING: lupa unavailable, skipping syntax check ({exc})")
            return
    lua = lua51.LuaRuntime() if hasattr(lua51, "LuaRuntime") else lua51()
    for name in PATCH_ORDER:
        src = patched[name]
        fn = lua.eval("function(s, n) local f, err = loadstring(s, n); if not f then return err end; return nil end")
        err = fn(src, name)
        if err:
            raise AssertionError(f"Lua syntax error in patched {name}: {err}")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--originals", type=Path, default=DEFAULT_ORIGINALS)
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT)
    ap.add_argument("--dump", type=Path, default=DEFAULT_DUMP)
    ap.add_argument("--no-syntax-check", action="store_true")
    args = ap.parse_args()

    originals = load_originals(args.originals)
    patched = patch_all(originals)
    check_banned_stdlib(patched)
    if not args.no_syntax_check:
        check_lua_syntax(patched)

    args.dump.mkdir(parents=True, exist_ok=True)
    for name, text in patched.items():
        (args.dump / name).write_bytes(text.encode("utf-8"))

    c_src, c_hdr = generate_c(patched)
    args.out.mkdir(parents=True, exist_ok=True)
    (args.out / "sr4_ui_lua_data.c").write_bytes(c_src.encode("utf-8"))
    (args.out / "sr4_ui_lua_data.h").write_bytes(c_hdr.encode("utf-8"))
    print("[patch_lua] patched scripts:")
    for name in PATCH_ORDER:
        print(f"  {name:32s} {len(originals[name]):7d} -> {len(patched[name]):7d} bytes")
    print(f"[patch_lua] wrote {args.out / 'sr4_ui_lua_data.c'}")
    print(f"[patch_lua] wrote {args.out / 'sr4_ui_lua_data.h'}")
    print(f"[patch_lua] dumped patched Lua to {args.dump}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
