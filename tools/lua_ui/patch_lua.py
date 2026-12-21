#!/usr/bin/env python3
"""Generate the runtime-patched Lua UI sources embedded in dinput8.dll.

The game ships a cross-build (Epic UI baked into the Steam exe), so the
Steam-native online shim needs a small, mode-aware UI layer:
  * main_menu_coop_top.lua: separate "STEAM ONLINE" / "EPIC ONLINE" rows next
    to the untouched System Link row, mode-aware notices/tooltips;
  * main_menu_coop.lua: header matches the chosen online channel;
  * pause_invite_friends.lua: merged Epic + Steam friend lists (invite/join),
    channel-aware actions, fast PC online-join refresh;
  * game_lobby.lua: merged invite sub-view;
  * pause_co_op_menu.lua: force COOP_INVITE_LIST before opening invite screen;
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
	Sr4_state = { pending_join_kind = "", pending_join_tag = "", coop_channel = "", invite_channel = "" }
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

-- Channel of an open invite list ("steam" or "epic"). Explicitly chosen by
-- the Steam/Epic invite rows in pause_co_op_menu; falls back to mode/coop
-- channel when the screen was pushed from elsewhere.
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

-- Channel used for the lobby invite sub-view overlay: follows the online
-- entry row chosen in the main menu (Steam/Epic), mode fallback = Epic.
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

function Sr4_notice_steam_unavailable()
	return "Steam is not available. Start Steam and launch the game through Steam, or set mode=eos in sr4fix.ini to play through Epic Online Services."
end

function Sr4_notice_epic_unavailable()
	return "Epic Online Services is disabled while sr4fix.ini uses mode=steam. To play with Epic Games friends or cross-play, set mode=eos in sr4fix.ini and restart the game."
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
	local friend_count = sr4fix_steam_friend_count()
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
			if keep then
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
			if keep then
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
		dialog_box_message("MENU_TITLE_WARNING", "Could not join the Steam friend. Make sure the friend is hosting a joinable co-op game and try again.")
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
		dialog_box_message("MENU_TITLE_WARNING", "Could not join the Epic friend. Make sure the friend is hosting a joinable co-op game and try again.")
	end
	return ok
end
'''

TOP_PATCHES = [
    # 1. Add ID_EPIC_ONLINE + Epic button; relabel the ID 1 row Steam.
    (
        '''local ID_EOS_LINK           = 5 -- DSFL p.wuttke: added Epic link/unlink button

local Xbox_live_button = {
\ttype = TYPE_BUTTON,
\tlabel = "MAINMENU_ONLINE_GAME",
\tid = ID_XBOX_LIVE,
}
''',
        '''local ID_EOS_LINK           = 5 -- DSFL p.wuttke: added Epic link/unlink button
local ID_EPIC_ONLINE        = 6 -- SR4 Fix: Epic Online Services entry

local Xbox_live_button = {
\ttype = TYPE_BUTTON,
\tlabel = "STEAM ONLINE",
\tid = ID_XBOX_LIVE,
}

local Epic_online_button = {
\ttype = TYPE_BUTTON,
\tlabel = "EPIC ONLINE",
\tid = ID_EPIC_ONLINE,
}
''',
    ),
    # 2. Tooltip install on PC regardless of mode (init).
    (
        '''    -- BEGIN DSFL p.wuttke: Added hints to "online" and "link account" options.
\tif game_is_pc_epicstore() and game_epic_get_version() ~= "EPIC" then
\t\tList.on_move_cursor = main_menu_coop_top_update_tooltip
\t\tmain_menu_coop_top_update_tooltip()
\tend
    -- END DSFL
''',
        '''    -- BEGIN DSFL p.wuttke: Added hints to "online" and "link account" options.
\tif game_get_platform() == "PC" then
\t\tList.on_move_cursor = main_menu_coop_top_update_tooltip
\t\tmain_menu_coop_top_update_tooltip()
\tend
    -- END DSFL
''',
    ),
    # 3. Tooltip cleanup on PC regardless of mode.
    (
        '''    -- BEGIN DSFL p.wuttke: Added hints to "online" and "link account" options.
\tif game_is_pc_epicstore() and game_epic_get_version() ~= "EPIC" then
\t\tList.on_move_cursor = nil

\t\tlocal logged_in_text_h = vint_object_find("logged_in_text", 0, Main_menu_common_doc_h)
\t\tvint_set_property(logged_in_text_h, "visible", false)
\tend
    -- END DSFL
''',
        '''    -- BEGIN DSFL p.wuttke: Added hints to "online" and "link account" options.
\tif game_get_platform() == "PC" then
\t\tList.on_move_cursor = nil

\t\tlocal logged_in_text_h = vint_object_find("logged_in_text", 0, Main_menu_common_doc_h)
\t\tvint_set_property(logged_in_text_h, "visible", false)
\tend
    -- END DSFL
''',
    ),
    # 4. Mode-aware tooltip text.
    (
        '''function main_menu_coop_top_update_tooltip()
\tlocal HINT_TEXT_WIDTH = 830
\tlocal current_id = List:get_id()
\tlocal logged_in_text_h = vint_object_find("logged_in_text", 0, Main_menu_common_doc_h)
\t
\tvint_set_property(logged_in_text_h, "word_wrap", true)
\tvint_set_property(logged_in_text_h, "wrap_width", HINT_TEXT_WIDTH)

\tif current_id == ID_XBOX_LIVE then
\t\tvint_set_property(logged_in_text_h, "visible", true)
\t
\t\tif game_epic_get_version() == "STEAM" then
\t\t\tvint_set_property(logged_in_text_h, "text_tag", "MAIN_MENU_COOP_EPIC_ONLINE_HINT_STEAM")
\t\telse
\t\t\tvint_set_property(logged_in_text_h, "text_tag", "MAIN_MENU_COOP_EPIC_ONLINE_HINT_GOG")
\t\tend
\telseif current_id == ID_EOS_LINK then
\t\tvint_set_property(logged_in_text_h, "visible", true)
\t
\t\tif game_epic_get_version() == "STEAM" then
\t\t\tvint_set_property(logged_in_text_h, "text_tag", "MAIN_MENU_COOP_EPIC_LINK_HINT_STEAM")
\t\telse
\t\t\tvint_set_property(logged_in_text_h, "text_tag", "MAIN_MENU_COOP_EPIC_LINK_HINT_GOG")
\t\tend
\telse
\t\tvint_set_property(logged_in_text_h, "visible", false)
\tend
end''',
        '''function main_menu_coop_top_update_tooltip()
\tlocal HINT_TEXT_WIDTH = 830
\tlocal current_id = List:get_id()
\tlocal logged_in_text_h = vint_object_find("logged_in_text", 0, Main_menu_common_doc_h)
\t
\tvint_set_property(logged_in_text_h, "word_wrap", true)
\tvint_set_property(logged_in_text_h, "wrap_width", HINT_TEXT_WIDTH)

\tif current_id == ID_XBOX_LIVE then
\t\tvint_set_property(logged_in_text_h, "visible", true)
\t\tif Sr4_is_steam_mode() then
\t\t\tvint_set_property(logged_in_text_h, "text_tag", "Steam friends list (Steam native mode).")
\t\telseif Sr4_steam_available() then
\t\t\tvint_set_property(logged_in_text_h, "text_tag", "Steam friends list (cross-play with Epic friends is available).")
\t\telse
\t\t\tvint_set_property(logged_in_text_h, "text_tag", Sr4_notice_steam_unavailable())
\t\tend
\telseif current_id == ID_EPIC_ONLINE then
\t\tvint_set_property(logged_in_text_h, "visible", true)
\t\tif Sr4_is_steam_mode() then
\t\t\tvint_set_property(logged_in_text_h, "text_tag", Sr4_notice_epic_unavailable())
\t\telse
\t\t\tvint_set_property(logged_in_text_h, "text_tag", "Epic friends list (Epic Online Services, cross-play with Steam friends is available).")
\t\tend
\telseif current_id == ID_EOS_LINK then
\t\tvint_set_property(logged_in_text_h, "visible", true)
\t
\t\tif game_epic_get_version() == "STEAM" then
\t\t\tvint_set_property(logged_in_text_h, "text_tag", "MAIN_MENU_COOP_EPIC_LINK_HINT_STEAM")
\t\telse
\t\t\tvint_set_property(logged_in_text_h, "text_tag", "MAIN_MENU_COOP_EPIC_LINK_HINT_GOG")
\t\tend
\telse
\t\tvint_set_property(logged_in_text_h, "visible", false)
\tend
end''',
    ),
    # 5. Add separate Steam/Epic rows on PC; keep other platforms untouched.
    (
        '''\tData[#Data + 1] = Xbox_live_button\t\t\t--HVS_JRP[PRINCE] 4/28/2014 Changed from XBOX_LIVE_INDEX to "#Data + 1".
\tif game_get_platform() ~= "XBOX3" then\t\t--HVS_JRP[PRINCE] 4/28/2014 Remove System Link on XB1.
\t\tData[#Data + 1] = System_link_button\t--HVS_JRP[PRINCE] 4/28/2014 Changed from SYSTEM_LINK_INDEX to "#Data + 1".
\tend
''',
        '''\tif game_get_platform() == "PC" then
\t\t-- SR4 Fix: separate Steam and Epic online entries; LAN stays on System Link below.
\t\tData[#Data + 1] = Xbox_live_button\t\t\t-- Steam friends list (ID_XBOX_LIVE = 1)
\t\tData[#Data + 1] = Epic_online_button\t\t-- Epic friends list (ID_EPIC_ONLINE = 6)
\telse
\t\tData[#Data + 1] = Xbox_live_button\t\t\t--HVS_JRP[PRINCE] 4/28/2014 Changed from XBOX_LIVE_INDEX to "#Data + 1".
\tend
\tif game_get_platform() ~= "XBOX3" then\t\t--HVS_JRP[PRINCE] 4/28/2014 Remove System Link on XB1.
\t\tData[#Data + 1] = System_link_button\t--HVS_JRP[PRINCE] 4/28/2014 Changed from SYSTEM_LINK_INDEX to "#Data + 1".
\tend
''',
    ),
    # 6. Never show Epic link/unlink row in Steam mode.
    (
        '''\telseif game_is_pc_epicstore() and game_epic_get_version() ~= "EPIC" then -- shown in EOS version, but only on Steam/GOG
''',
        '''\telseif (not Sr4_is_steam_mode()) and game_is_pc_epicstore() and game_epic_get_version() ~= "EPIC" then -- shown in EOS version, but only on Steam/GOG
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
			if game_get_platform() == "PC" and (not Sr4_is_steam_mode()) and (not Sr4_steam_available()) then
				dialog_box_message("MENU_TITLE_NOTICE", Sr4_notice_steam_unavailable())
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
			Sr4_state.coop_channel = "steam"
			Online_check_thread = thread_new("mm_coop_top_check_live")
			return
		elseif current_id == ID_EPIC_ONLINE then
			if Sr4_is_steam_mode() then
				dialog_box_message("MENU_TITLE_NOTICE", Sr4_notice_epic_unavailable())
				Input_tracker:subscribe(true)
				return
			end
			Sr4_state.coop_channel = "epic"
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

COOP_PATCHES = [
    (
        '''\t--Get menu specific data... 
\tif Main_menu_coop_is_xbox_live then
\t\t-- Xbox live
\t\tData[JOIN_FRIEND_INDEX] = Live_join_button
\telse
''',
        '''\t--Get menu specific data... 
\tif Main_menu_coop_is_xbox_live then
\t\t-- SR4 Fix: header reflects the chosen online entry row.
\t\tif Sr4_state.coop_channel == "epic" then
\t\t\theader_str = "EPIC ONLINE"
\t\telseif Sr4_state.coop_channel == "steam" then
\t\t\theader_str = "STEAM ONLINE"
\t\telseif Sr4_is_steam_mode() then
\t\t\theader_str = "STEAM ONLINE"
\t\telse
\t\t\theader_str = "EPIC ONLINE"
\t\tend
\t\t-- Xbox live
\t\tData[JOIN_FRIEND_INDEX] = Live_join_button
\telse
''',
    ),
    (
        '''\t\tif game_is_pc_epicstore() == true then
\t\t\tData[MATCHMAKING_INDEX].label = "MULTI_MATCHMAKING_EPIC"
\t\tend
''',
        '''\t\tif (not Sr4_is_steam_mode()) and game_is_pc_epicstore() == true then
\t\t\tData[MATCHMAKING_INDEX].label = "MULTI_MATCHMAKING_EPIC"
\t\tend
''',
    ),
]

INVITE_PATCHES = [
    # build_hint_bar: hide gamercard hint in Steam mode.
    (
        '''\telseif Num_friends > 0 and game_is_pc_epicstore() == false then
\t\thint_data[#hint_data + 1] = {CTRL_BUTTON_X, "PLT_MENU_VIEW_GAMERCARD"}
\t\tHint_x_index = #hint_data
''',
        '''\telseif Num_friends > 0 and game_is_pc_epicstore() == false and Sr4_is_steam_mode() == false then
\t\thint_data[#hint_data + 1] = {CTRL_BUTTON_X, "PLT_MENU_VIEW_GAMERCARD"}
\t\tHint_x_index = #hint_data
''',
    ),
    # get_list responder call: native only in EOS mode, then append Steam rows.
    (
        '''\t\tNum_friends = 0
\t\tData = {}
\t\tvint_dataresponder_request("coop_list_responder", "pause_invite_friends_populate", 0, Coop_connect_operation)
\t\t
\t\tif Invite_friends_error ~= 0 then
''',
        '''\t\tNum_friends = 0
\t\tData = {}
\t\tlocal use_native_list = (Coop_connect_operation == COOP_SYSLINK_JOIN_LIST)
\t\tlocal invite_channel = ""
\t\tlocal epic_direct = (not Sr4_is_steam_mode()) and Sr4_epic_available()
\t\tlocal epic_wait = false
\t\tif Coop_connect_operation == COOP_INVITE_LIST then
\t\t\tinvite_channel = Sr4_invite_channel()
\t\t\tuse_native_list = (invite_channel == "epic") and (not epic_direct) and (game_is_pc_epicstore() == true)
\t\t\tif invite_channel == "epic" and epic_direct then
\t\t\t\tepic_wait = (Sr4_epic_refresh() ~= 1)
\t\t\tend
\t\telseif Coop_connect_operation == COOP_ONLINE_JOIN_LIST then
\t\t\tuse_native_list = (not epic_direct) and (game_is_pc_epicstore() == true)
\t\t\tif epic_direct then
\t\t\t\tepic_wait = (Sr4_epic_refresh() ~= 1)
\t\t\tend
\t\tend
\t\tif use_native_list then
\t\t\tvint_dataresponder_request("coop_list_responder", "pause_invite_friends_populate", 0, Coop_connect_operation)
\t\tend
\t\tif Coop_connect_operation == COOP_ONLINE_JOIN_LIST then
\t\t\tif epic_direct then
\t\t\t\tNum_friends = Sr4_append_epic_friend_rows(Data, Num_friends, "join")
\t\t\tend
\t\t\tNum_friends = Sr4_append_steam_friend_rows(Data, Num_friends, "join", true)
\t\telseif Coop_connect_operation == COOP_INVITE_LIST then
\t\t\tif invite_channel == "epic" and epic_direct then
\t\t\t\tNum_friends = Sr4_append_epic_friend_rows(Data, Num_friends, "invite")
\t\t\telseif invite_channel == "steam" then
\t\t\t\tNum_friends = Sr4_append_steam_friend_rows(Data, Num_friends, "invite", false)
\t\t\tend
\t\tend
\t\t
\t\tif Invite_friends_error ~= 0 then
''',
    ),
    # get_list: per-call wait counter + searching placeholder while the first
    # EOS friends query / display-name queries are still in flight.
    (
        '''\tNum_friends = 0
\tbuild_hint_bar(true)

\tdelay(.5) -- Make sure we show that "Searching" message for at least half a second.

\twhile true do          
\t\tInvite_friends_error = 0
''',
        '''\tNum_friends = 0
\tbuild_hint_bar(true)
\tlocal epic_wait_ticks = 0

\tdelay(.5) -- Make sure we show that "Searching" message for at least half a second.

\twhile true do          
\t\tInvite_friends_error = 0
''',
    ),
    (
        '''\t\tif Num_friends == 0 then
\t\t\tif Coop_connect_operation == COOP_INVITE_LIST then
\t\t\t\tData = { [1] = NO_FRIENDS_FOUND_OPTION }
\t\t\telse
\t\t\t\tData = { [1] = NO_GAMES_FOUND_OPTION }
\t\t\tend
\t\tend
''',
        '''\t\tif Num_friends == 0 then
\t\t\tif epic_wait then
\t\t\t\tData = { [1] = SEARCHING_OPTION }
\t\t\telseif Coop_connect_operation == COOP_INVITE_LIST then
\t\t\t\tData = { [1] = NO_FRIENDS_FOUND_OPTION }
\t\t\telse
\t\t\t\tData = { [1] = NO_GAMES_FOUND_OPTION }
\t\t\tend
\t\tend
''',
    ),
    # get_list: on PC keep re-looping briefly while the Epic bridge is pending.
    (
        '''\t\tif game_get_platform() == "PC" and (game_get_sub_platform() ~= "PCGP") then -- Only search once on PC
\t\t\tSearch_thread = -1
\t\t\tbreak
\t\tend
''',
        '''\t\tif game_get_platform() == "PC" and (game_get_sub_platform() ~= "PCGP") then -- Only search once on PC
\t\t\tif epic_wait and epic_wait_ticks < 24 then
\t\t\t\tepic_wait_ticks = epic_wait_ticks + 1
\t\t\t\tdelay(0.15)
\t\t\telse
\t\t\t\tSearch_thread = -1
\t\t\t\tbreak
\t\t\tend
\t\tend
''',
    ),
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
    # do_responder: channel-aware native/Steam population (Epic invite = Epic rows only,
    # Steam invite = Steam rows only, Join = merged Epic + Steam rows with suffixes).
    (
        '''function pause_invite_friends_do_responder()
\tNum_friends = 0
\tData = { }
\tvint_dataresponder_request("coop_list_responder", "pause_invite_friends_populate", 0, Coop_connect_operation)

\tif Num_friends == 0 then
''',
        '''function pause_invite_friends_do_responder()
\tNum_friends = 0
\tData = { }
\tlocal use_native_list = (Coop_connect_operation == COOP_SYSLINK_JOIN_LIST)
\tlocal invite_channel = ""
\tlocal epic_direct = (not Sr4_is_steam_mode()) and Sr4_epic_available()
\tif Coop_connect_operation == COOP_INVITE_LIST then
\t\tinvite_channel = Sr4_invite_channel()
\t\tuse_native_list = (invite_channel == "epic") and (not epic_direct) and (game_is_pc_epicstore() == true)
\t\tif invite_channel == "epic" and epic_direct then
\t\t\tSr4_epic_refresh()
\t\tend
\telseif Coop_connect_operation == COOP_ONLINE_JOIN_LIST then
\t\tuse_native_list = (not epic_direct) and (game_is_pc_epicstore() == true)
\t\tif epic_direct then
\t\t\tSr4_epic_refresh()
\t\tend
\tend
\tif use_native_list then
\t\tvint_dataresponder_request("coop_list_responder", "pause_invite_friends_populate", 0, Coop_connect_operation)
\tend
\tif Coop_connect_operation == COOP_ONLINE_JOIN_LIST then
\t\tif epic_direct then
\t\t\tNum_friends = Sr4_append_epic_friend_rows(Data, Num_friends, "join")
\t\tend
\t\tNum_friends = Sr4_append_steam_friend_rows(Data, Num_friends, "join", true)
\telseif Coop_connect_operation == COOP_INVITE_LIST then
\t\tif invite_channel == "epic" and epic_direct then
\t\t\tNum_friends = Sr4_append_epic_friend_rows(Data, Num_friends, "invite")
\t\telseif invite_channel == "steam" then
\t\t\tNum_friends = Sr4_append_steam_friend_rows(Data, Num_friends, "invite", false)
\t\tend
\tend

\tif Num_friends == 0 then
''',
    ),
    # init: channel-specific header + auto-open matching friends overlay for invites.
    (
        '''\t--Initialize Header
\tif Coop_connect_operation == COOP_INVITE_LIST then
\t\tHeader_obj:set_text("COOP_MENU_INVITE", List_width)
\telseif Coop_connect_operation == COOP_SYSLINK_JOIN_LIST then
\t\tHeader_obj:set_text("MULTI_FIND_GAMES", List_width)
\telse
\t\tHeader_obj:set_text("MULTI_JOIN_FRIEND", List_width)
\tend
''',
        '''\t--Initialize Header
\tif Coop_connect_operation == COOP_INVITE_LIST then
\t\tif Sr4_invite_channel() == "epic" then
\t\t\tHeader_obj:set_text("INVITE EPIC FRIENDS", List_width)
\t\telse
\t\t\tHeader_obj:set_text("INVITE STEAM FRIENDS", List_width)
\t\tend
\telseif Coop_connect_operation == COOP_SYSLINK_JOIN_LIST then
\t\tHeader_obj:set_text("MULTI_FIND_GAMES", List_width)
\telse
\t\tHeader_obj:set_text("MULTI_JOIN_FRIEND", List_width)
\tend

\t-- SR4 Fix: refresh the EOS friends cache for Epic lists, then open the matching overlay.
\tif Coop_connect_operation == COOP_INVITE_LIST then
\t\tlocal invite_channel = Sr4_invite_channel()
\t\tif invite_channel == "epic" and Sr4_epic_available() then
\t\t\tSr4_epic_refresh()
\t\tend
\t\tSr4_open_overlay_for_channel(invite_channel)
\telseif Coop_connect_operation == COOP_ONLINE_JOIN_LIST then
\t\tif Sr4_epic_available() then
\t\t\tSr4_epic_refresh()
\t\tend
\tend
''',
    ),
    # hint bar after responder: hide gamercard in Steam mode.
    (
        '''\telseif Num_friends == 0 or game_is_pc_epicstore() == true then
\t\thint_data = {
\t\t\t{CTRL_MENU_BUTTON_B, "MENU_BACK"},
\t\t\t}
''',
        '''\telseif Num_friends == 0 or game_is_pc_epicstore() == true or Sr4_is_steam_mode() == true then
\t\thint_data = {
\t\t\t{CTRL_MENU_BUTTON_B, "MENU_BACK"},
\t\t\t}
''',
    ),
]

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
			local insert_values = { [0] = row.invite_tag }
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
			local insert_values = { [0] = row.invite_tag }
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

GAME_LOBBY_PATCHES = [
    (
        '''\t\tif Num_friends == 0 or game_is_pc_epicstore() == true then
\t\t\thint_data = {
\t\t\t\t{CTRL_MENU_BUTTON_B, "MENU_BACK"},
\t\t\t}
''',
        '''\t\tif Num_friends == 0 or game_is_pc_epicstore() == true or Sr4_is_steam_mode() == true then
\t\t\thint_data = {
\t\t\t\t{CTRL_MENU_BUTTON_B, "MENU_BACK"},
\t\t\t}
''',
    ),
    (
        '''\t\tif (Connected or not game_get_is_host()) and game_is_syslink() == false and not game_is_pc_epicstore() then
''',
        '''\t\tif (Connected or not game_get_is_host()) and game_is_syslink() == false and not game_is_pc_epicstore() and not Sr4_is_steam_mode() then
''',
    ),
    (
        '''\t-- Populate the friends list
\twhile true do\t
\t\tData = { }
\t\tNum_friends = 0
\t\tvint_dataresponder_request("coop_list_responder", "game_lobby_invite_populate", 0, COOP_INVITE_LIST)

\t\t-- Check for no friends found
\t\tif Num_friends == 0 then
''',
        '''\t-- Populate the friends list
\tlocal epic_wait_ticks = 0
\twhile true do\t
\t\tData = { }
\t\tNum_friends = 0
\t\tlocal epic_direct = (not Sr4_is_steam_mode()) and Sr4_epic_available()
\t\tlocal epic_wait = false
\t\tif epic_direct then
\t\t\tepic_wait = (Sr4_epic_refresh() ~= 1)
\t\tend
\t\tif game_is_pc_epicstore() == true and not epic_direct then
\t\t\tvint_dataresponder_request("coop_list_responder", "game_lobby_invite_populate", 0, COOP_INVITE_LIST)
\t\tend
\t\tif epic_direct then
\t\t\tNum_friends = Sr4_append_epic_friend_rows(Data, Num_friends, "invite")
\t\tend
\t\tNum_friends = Sr4_append_steam_friend_rows(Data, Num_friends, "invite", false)
''',
    ),
    (
        '''\t\t\tData = {\t[1] = {\ttype = TYPE_BUTTON, label = "MENU_NO_FRIENDS_FOUND", id = -1, disabled = true\t}\t}
\t\tend
''',
        '''\t\t-- Check for no friends found
\t\tif Num_friends == 0 then
\t\t\tif epic_wait then
\t\t\t\tData = {\t[1] = { type = TYPE_BUTTON, label = "MENU_SEARCHING", id = -1,\tdisabled = true },\t}
\t\t\telse
\t\t\t\tData = {\t[1] = {\ttype = TYPE_BUTTON, label = "MENU_NO_FRIENDS_FOUND", id = -1, disabled = true\t}\t}
\t\t\tend
\t\tend
''',
    ),
    # Waiting for the first EOS query / display names: poll every 0.15s instead
    # of the 2s idle redraw, so rows appear as soon as the bridge has them.
    (
        '''\t\t\tMouse_input_tracker:subscribe(true)
\t\tend
\t\t
\t\tdelay(2.0)
\tend
\t
\t-- Clear thread
''',
        '''\t\t\tMouse_input_tracker:subscribe(true)
\t\tend
\t\t
\t\tif epic_wait and epic_wait_ticks < 24 then
\t\t\tepic_wait_ticks = epic_wait_ticks + 1
\t\t\tdelay(0.15)
\t\telse
\t\t\tdelay(2.0)
\t\tend
\tend
\t
\t-- Clear thread
''',
    ),
]

GAME_LOBBY_SHOW_INVITE_NEW = r'''function game_lobby_show_invite()
	In_invite = true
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
	local insert_values = { [0] = row.invite_tag or row.label }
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
local ID_INVITE_STEAM           = 8 -- SR4 Fix: Steam friends invite entry
local ID_INVITE_EPIC            = 9 -- SR4 Fix: Epic friends invite entry
local ID_CFG_MODE               = 10 -- SR4 Fix: sr4fix.ini online mode
local ID_CFG_STABILITY          = 11 -- SR4 Fix: sr4fix.ini stability patches
local ID_CFG_LOADING            = 12 -- SR4 Fix: sr4fix.ini loading patches
local ID_CFG_LOADING_ASYNC      = 13 -- SR4 Fix: sr4fix.ini async loading patches
local ID_CFG_DIAGNOSTICS        = 14 -- SR4 Fix: sr4fix.ini diagnostics
local ID_CFG_VERBOSE            = 15 -- SR4 Fix: sr4fix.ini verbose log (live)
''',
)

PAUSE_COOP_HELPERS_PATCH = (
    '''\tcurrent_value = game_get_coop_disable_xplay() and 2 or 1,
}
-- END DSFL
local Data = {}
''',
    r'''	current_value = game_get_coop_disable_xplay() and 2 or 1,
}
-- END DSFL
-- BEGIN SR4 Fix: in-game sr4fix.ini settings + separate Steam/Epic invite rows
local function Sr4_cfg_options(key)
	if key == "mode" then
		return { "auto", "steam", "eos" }
	end
	return { "OFF", "ON" }
end

local function Sr4_cfg_index(key)
	local v = nil
	if sr4fix_cfg_get ~= nil then
		v = sr4fix_cfg_get(key)
	end
	if key == "mode" then
		if v == "steam" then
			return 2
		elseif v == "eos" then
			return 3
		end
		return 1
	end
	if v == "1" or v == "ON" or v == "on" or v == "true" then
		return 2
	end
	return 1
end

local function Sr4_make_cfg_row(id, label, key)
	return {
		type = TYPE_TOGGLE,
		label = label,
		options = Sr4_cfg_options(key),
		current_value = Sr4_cfg_index(key),
		id = id,
	}
end

local function Sr4_make_invite_row(id, label, disabled)
	return {
		type = TYPE_BUTTON,
		label = label,
		id = id,
		disabled = disabled,
		toggle_disabled = disabled,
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

local function Sr4_apply_cfg_option(id)
	local key = Sr4_cfg_key_for_id(id)
	if key == nil then
		return
	end
	local item = List:get_data_from_id(id)
	local idx = 1
	if item ~= nil and item.current_value ~= nil then
		idx = item.current_value
	end
	local value = "0"
	if key == "mode" then
		if idx == 2 then
			value = "steam"
		elseif idx == 3 then
			value = "eos"
		else
			value = "auto"
		end
	elseif idx == 2 then
		value = "1"
	end
	local ok = false
	if sr4fix_cfg_set ~= nil then
		ok = sr4fix_cfg_set(key, value) == true
	end
	if not ok then
		dialog_box_message("MENU_TITLE_WARNING", "Could not save the SR4 Fix setting to sr4fix.ini. Check that the game folder is writable.")
	end
end

local function Sr4_invite_checks(channel)
	if game_is_connected_to_network() == false then
		if game_get_platform() ~= "NX64" then
			dialog_box_message("MENU_TITLE_WARNING", "NO_NETWORK_CONNECTION")
		end
		return false
	end
	if channel == "epic" and game_is_connected_to_service() == false then
		if game_get_platform() == "NX64" then
			dialog_box_message("MENU_TITLE_WARNING", "NOT_LOGGED_IN_NX64")
		elseif game_is_pc_epicstore() == true then
			dialog_box_message("MENU_TITLE_WARNING", "NOT_LOGGED_IN_EPIC")
		elseif game_get_platform() == "PC" and (game_get_sub_platform() ~= "PCGP") then
			dialog_box_message("MENU_TITLE_WARNING", "NOT_LOGGED_IN")
		elseif (game_get_platform() == "XBOX360") or (game_get_platform() == "XBOX3") or (game_get_sub_platform() == "PCGP") then
			dialog_box_message("MENU_TITLE_WARNING", "NOT_LOGGED_IN_XBOX")
		else
			dialog_box_message("MENU_TITLE_WARNING", "NOT_LOGGED_IN_PS3")
		end
		return false
	end
	if game_is_signed_in() == false then
		if game_get_platform() == "NX64" then
			dialog_box_message("MENU_TITLE_WARNING", "MULTI_NOT_SIGNED_IN_NX64")
		elseif game_get_platform() == "PC" and (game_get_sub_platform() ~= "PCGP") then
			dialog_box_message("MENU_TITLE_WARNING", "MULTI_NOT_SIGNED_IN")
		elseif (game_get_platform() == "XBOX360") or (game_get_platform() == "XBOX3") or (game_get_sub_platform() == "PCGP") then
			dialog_box_message("MENU_TITLE_WARNING", "MULTI_NOT_SIGNED_IN")
		else
			dialog_box_message("MENU_TITLE_WARNING", "MULTI_NOT_SIGNED_IN_PS3")
		end
		return false
	end
	return true
end
-- END SR4 Fix
local Data = {}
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
		-- In Game, coop not started
		if not game_is_syslink() and game_get_platform() ~= "NX64" and game_get_sub_platform() ~= "PCGP" then
			if game_get_platform() == "PC" then
				-- SR4 Fix: explicit Steam / Epic invite entries (separate friend lists + overlays).
				local can_invite = (game_is_joinable() ~= false)
				if Sr4_is_steam_mode() or Sr4_steam_available() then
					Data[#Data + 1] = Sr4_make_invite_row(ID_INVITE_STEAM, "INVITE STEAM FRIENDS", not can_invite)
				end
				if not Sr4_is_steam_mode() then
					Data[#Data + 1] = Sr4_make_invite_row(ID_INVITE_EPIC, "INVITE EPIC FRIENDS", not can_invite)
				end
			else
				Data[#Data + 1] = Invite_button
				if game_is_joinable() == false then
					Data[#Data].disabled = true
					Data[#Data].toggle_disabled = true
				else
					Data[#Data].disabled = false
					Data[#Data].toggle_disabled = false
				end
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

	-- BEGIN SR4 Fix: sr4fix.ini settings editable in-game (saved immediately).
	if game_get_platform() == "PC" then
		Data[#Data + 1] = Sr4_make_cfg_row(ID_CFG_MODE, "SR4 MODE (RESTART)", "mode")
		Data[#Data + 1] = Sr4_make_cfg_row(ID_CFG_STABILITY, "SR4 STABILITY PATCHES (RESTART)", "stability")
		Data[#Data + 1] = Sr4_make_cfg_row(ID_CFG_LOADING, "SR4 LOADING PATCHES (RESTART)", "loading")
		Data[#Data + 1] = Sr4_make_cfg_row(ID_CFG_LOADING_ASYNC, "SR4 ASYNC LOADING (RESTART)", "loading_async")
		Data[#Data + 1] = Sr4_make_cfg_row(ID_CFG_DIAGNOSTICS, "SR4 DIAGNOSTICS (RESTART)", "diagnostics")
		Data[#Data + 1] = Sr4_make_cfg_row(ID_CFG_VERBOSE, "SR4 VERBOSE LOG (LIVE)", "verbose")
	end
	-- END SR4 Fix
end'''

PAUSE_COOP_NAV_LEFT_NEW = r'''function pause_co_op_menu_nav_left(event, acceleration)
	-- only host can change this guy (SR4 Fix settings rows are exempt)
	if not game_get_is_host() and In_pause_menu == true and not Sr4_is_cfg_id(List:get_id()) then
		return
	end

	-- Move highlight left	
	List:move_slider(-1)
	
	update_option(List:get_id())
end'''

PAUSE_COOP_NAV_RIGHT_NEW = r'''function pause_co_op_menu_nav_right(event, acceleration)
	-- only host can change this guy (SR4 Fix settings rows are exempt)
	if not game_get_is_host() and In_pause_menu == true and not Sr4_is_cfg_id(List:get_id()) then
		return
	end

	-- Move highlight right
	List:move_slider(1)
	
	update_option(List:get_id())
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
		if current_id == ID_INVITE_STEAM then
			-- SR4 Fix: Steam friends invite only (Steam overlay opens on the invite screen).
			if Sr4_invite_checks("steam") == false then
				return
			end
			Sr4_state.invite_channel = "steam"
			Coop_connect_operation = COOP_INVITE_LIST
			menu_common_transition_push("pause_invite_friends")
			return
		elseif current_id == ID_INVITE_EPIC then
			-- SR4 Fix: Epic friends invite only (EOS friends overlay opens on the invite screen).
			if Sr4_invite_checks("epic") == false then
				return
			end
			Sr4_state.invite_channel = "epic"
			Coop_connect_operation = COOP_INVITE_LIST
			menu_common_transition_push("pause_invite_friends")
			return
		elseif current_id == ID_INVITE then
			-- Legacy single invite row (non-PC platforms).
			if Sr4_invite_checks("epic") == false then
				return
			end
			Sr4_state.invite_channel = Sr4_invite_channel()
			Coop_connect_operation = COOP_INVITE_LIST
			menu_common_transition_push("pause_invite_friends")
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
	-- BEGIN SR4 Fix: persist sr4fix.ini toggles
	elseif Sr4_is_cfg_id(option_id) then
		Sr4_apply_cfg_option(option_id)
	-- END SR4 Fix
	end
end'''


def _replace_once(src: str, old: str, new: str, label: str) -> str:
    n = src.count(old)
    if n != 1:
        raise AssertionError(f"{label}: expected exactly 1 match, found {n}")
    return src.replace(old, new, 1)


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
    out["main_menu_common.lua"] = s

    # ---- pause_menu_common.lua: append helper block for pause-only path ----
    s = originals["pause_menu_common.lua"]
    out["pause_menu_common.lua"] = s

    # ---- main_menu_coop_top.lua ----
    s = originals["main_menu_coop_top.lua"]
    for i, (old, new) in enumerate(TOP_PATCHES, 1):
        s = _replace_once(s, old, new, f"main_menu_coop_top patch {i}")
    s = _replace_function(s, "main_menu_coop_top_button_a", TOP_BUTTON_A_NEW, "main_menu_coop_top button_a")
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
    s = _replace_function(s, "pause_invite_friends_button_a", INVITE_BUTTON_A_NEW, "pause_invite_friends button_a")
    s = _replace_function(s, "pause_invite_refresh_syslink", INVITE_REFRESH_NEW, "pause_invite_refresh_syslink")
    out["pause_invite_friends.lua"] = s

    # ---- pause_co_op_menu.lua: split Steam/Epic invites + in-game sr4fix.ini settings ----
    s = originals["pause_co_op_menu.lua"]
    s = _replace_once(s, PAUSE_COOP_ID_PATCH[0], PAUSE_COOP_ID_PATCH[1], "pause_co_op_menu IDs")
    s = _replace_once(s, PAUSE_COOP_HELPERS_PATCH[0], PAUSE_COOP_HELPERS_PATCH[1], "pause_co_op_menu helpers")
    s = _replace_function(s, "pause_co_op_build_data", PAUSE_COOP_BUILD_DATA_NEW, "pause_co_op_build_data")
    s = _replace_function(s, "pause_co_op_menu_nav_left", PAUSE_COOP_NAV_LEFT_NEW, "pause_co_op_menu_nav_left")
    s = _replace_function(s, "pause_co_op_menu_nav_right", PAUSE_COOP_NAV_RIGHT_NEW, "pause_co_op_menu_nav_right")
    s = _replace_function(s, "pause_co_op_menu_button_a", PAUSE_COOP_BUTTON_A_NEW, "pause_co_op_menu_button_a")
    s = _replace_function(s, "update_option", PAUSE_COOP_UPDATE_OPTION_NEW, "update_option")
    out["pause_co_op_menu.lua"] = s

    # ---- pause_options_display_cal.lua ----
    s = originals["pause_options_display_cal.lua"]
    for i, (old, new) in enumerate(DISPLAY_CAL_PATCHES, 1):
        s = _replace_once(s, old, new, f"pause_options_display_cal patch {i}")
    out["pause_options_display_cal.lua"] = s

    # ---- game_lobby.lua ----
    s = originals["game_lobby.lua"]
    for i, (old, new) in enumerate(GAME_LOBBY_PATCHES, 1):
        s = _replace_once(s, old, new, f"game_lobby patch {i}")
    s = _replace_function(s, "game_lobby_show_invite", GAME_LOBBY_SHOW_INVITE_NEW, "game_lobby show_invite")
    s = _replace_function(s, "game_lobby_invite_populate", GAME_LOBBY_POPULATE_NEW, "game_lobby invite_populate")
    s = _replace_function(s, "game_lobby_invite_friend", GAME_LOBBY_INVITE_FRIEND_NEW, "game_lobby invite_friend")
    s = _replace_function(s, "game_lobby_button_a", GAME_LOBBY_BUTTON_A_NEW, "game_lobby button_a")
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
