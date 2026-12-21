Menu_hint_bar = -1

SAVE_OPERATION_SAVE_GAME = 0
SAVE_OPERATION_LOAD_GAME = 1
Save_system_operation = SAVE_OPERATION_LOAD_GAME

COOP_INVITE_LIST			= 0
COOP_ONLINE_JOIN_LIST  	= 1
COOP_SYSLINK_JOIN_LIST 	= 2
Coop_connect_operation = COOP_INVITE_LIST

In_pause_menu = true
Load_for_coop = false
Exit_after_closing = false
Save_message_displayed = false
Close_all_menu = false

Pause_menu_common_doc_h = -1

Header_obj = -1
List = -1

Screen_slide_out_anim = -1
Screen_slide_in_anim = -1
Screen_in_anim = -1
Screen_out_anim = -1
Screen_back_in_anim = -1
Screen_back_out_anim = -1

First_time = true
Start_game_after_display = false
Join_friend_after_display = -1

function pause_menu_common_init()
	
	Pause_menu_common_doc_h = vint_document_find("pause_menu_common")

	local hacking_doc_h = vint_document_find("hack_main_sticks")
	if Bg_saints_doc_handle ~= 0 then
		if hacking_doc_h ~= 0 then
			vint_document_set_depth( Bg_saints_doc_handle, -31 )
		else
			vint_document_set_depth( Bg_saints_doc_handle, 0 )
		end
	end
	
	--Apply purple lut!
	pause_menu_lut_effect("none")
	
	-- Play sound effect for pause menu starting up
	--play_ui_sound( "INT_PAUSE" )
	
	--Initialize Hint Bar store it to global Menu_hint_bar
	Menu_hint_bar = Vdo_hint_bar:new("hint_bar")
	
	
	
	Screen_in_anim = Vdo_anim_object:new("screen_in_anim",0,Pause_menu_common_doc_h)
	local twn = Vdo_tween_object:new("screen_in_twn", Screen_in_anim.handle)
	twn:set_end_event("menu_common_anim_in_cb")
	
	Screen_out_anim = Vdo_anim_object:new("screen_out_anim",0,Pause_menu_common_doc_h)
	local twn2 = Vdo_tween_object:new("screen_out_twn", Screen_out_anim.handle)
	twn2:set_end_event("menu_common_anim_out_cb")
	
	Screen_slide_out_anim = Vdo_anim_object:new("screen_slide_out_anim",0,Pause_menu_common_doc_h)
	local twn_out = Vdo_tween_object:new("screen_slide_out_twn1", Screen_slide_out_anim.handle)
	twn_out:set_end_event("menu_common_anim_out_cb")
	
	Screen_slide_in_anim = Vdo_anim_object:new("screen_slide_in_anim",0,Pause_menu_common_doc_h)
	local twn_in = Vdo_tween_object:new("screen_slide_in_twn1", Screen_slide_in_anim.handle)
	twn_in:set_end_event("menu_common_anim_in_cb")
	
	Screen_back_in_anim = Vdo_anim_object:new("screen_back_in_anim",0,Pause_menu_common_doc_h)
	local twn_back_in = Vdo_tween_object:new("back_in_twn1", Screen_back_in_anim.handle)
	twn_back_in:set_end_event("menu_common_anim_in_cb")
	
	Screen_back_out_anim = Vdo_anim_object:new("screen_back_out_anim",0,Pause_menu_common_doc_h)
	local twn_back_out = Vdo_tween_object:new("back_out_twn1", Screen_back_out_anim.handle)
	twn_back_out:set_end_event("menu_common_anim_out_cb")
	
	List = Vdo_mega_list:new("list", 0, Pause_menu_common_doc_h, "pause_menu_common.lua", "List")
	List:set_highlight_color(COLOR_STORE_REWARDS_PRIMARY, COLOR_STORE_REWARDS_SECONDARY)
	
	Header_obj = Vdo_pause_header:new("header",0,Pause_menu_common_doc_h)

	bg_saints_show(false)

	vint_apply_start_values(Screen_in_anim.handle)

  -- HVS_EC  Set GPU Reserve on  (Enable Kinect Eye)
	os_set_gpu_reserve_state(true)
end

function pause_menu_common_cleanup()
  -- HVS_EC  Set GPU Reserve off  (Disable Kinect Eye)
	os_set_gpu_reserve_state(false)
	-- Possibly, free up controller memory when document is unloaded...
	-- This also happens in pause_options_controls_config() but is done here in case the user presses
	-- The back button...
	pause_menu_control_scheme_init(false)

	--Remove purple lut...
	pause_menu_lut_effect("none")
	
	Menu_hint_bar:cleanup()
end

function pause_menu_common_server_drop()
	Save_system_operation = SAVE_OPERATION_SAVE_GAME
	Exit_after_closing = true
	push_screen("pause_save_game")
end

function pause_menu_common_open_invite()
	Exit_after_closing = true
	push_screen("pause_invite_friends")
end

function pause_menu_common_open_cheat_save()
	Save_system_operation = SAVE_OPERATION_SAVE_GAME
	Close_all_menu = true
	push_screen("pause_save_game")
end

function pause_menu_intro_done()

	-- Jeff: This needs to be setup properly
	--pause_menu_top_anim_in()

end

-- Make the pause menu megalist look pause menu
--
function pause_menu_set_style(list, header, width, num_pops)
	--get the list width
	local list_w, list_h = vint_get_property(List.handle, "screen_size")
	list_w = width or list_w
	
	header:set_visible(true)
	list:set_visible(true)
	
	local max_width = 650
	local back_out_twn1_h = vint_object_find("back_out_twn1", Screen_back_out_anim.handle)
	local back_out_twn2_h = vint_object_find("back_out_twn2", Screen_back_out_anim.handle)
	local back_out_twn3_h = vint_object_find("back_out_twn3", Screen_back_out_anim.handle)
	--[[
	if list_w > max_width then
		vint_set_property(back_out_twn1_h, "end_value", -1 * max_width, 652)
		vint_set_property(back_out_twn2_h, "end_value", -1 * max_width, 230)
		vint_set_property(back_out_twn3_h, "end_value", -1 * max_width, 267)
	else
		vint_set_property(back_out_twn1_h, "end_value", -300, 652)
		vint_set_property(back_out_twn2_h, "end_value", -300, 230)
		vint_set_property(back_out_twn3_h, "end_value", -300, 267)
	end
	]]
	local bg_anchor = 100
	if vint_is_std_res() then
		bg_anchor = 74
	end
	
	if not First_time then
		bg_saints_set_type(BG_TYPE_PAUSE, true, list_w, bg_anchor)
		
		
			
		if num_pops > 0 then
			vint_apply_start_values(Screen_slide_in_anim.handle)
			Screen_slide_in_anim:play(0)
		else
			vint_apply_start_values(Screen_back_in_anim.handle)
			Screen_back_in_anim:play(0)
		end
	else
		
		bg_saints_set_type(BG_TYPE_PAUSE, false, list_w, bg_anchor)
	end
end

function pause_menu_mask_morph( screen_type, size_end_x, anchor_end_x )
	--get handles for everyone
	
	
	--set up the left shadow start and end values
	--get the starting x position
	--create the center anchor point from the width of the mask, only if we are center aligned
	
	
	--setup the anchor for the mask
	--get the starting x position
	
	
	--setup the scale of the mask
	--get the starting scale
	
	
	
	
end



--Wrapper for c++ lut swap function...
function pause_menu_lut_effect(lut_table_string)

	if lut_table_string ~= "none" then
		local platform = game_get_platform()
		local lut_platform_string = ""
		
		if platform == "PS3" then
			lut_platform_string = "_ps3"
		elseif platform == "XBOX360" then
			lut_platform_string = "_xbox2"
		elseif platform == "XBOX3" then
			lut_platform_string = "_xbox3"
		elseif platform == "PS4" then
			lut_platform_string = "_ps4"
		elseif platform == "PC" then
			lut_platform_string = "_pc"
		elseif platform == "NX64" then
			lut_platform_string = "_nx64"
		end
		completion_load_lut(lut_table_string .. lut_platform_string)
	else
		completion_load_lut(lut_table_string)
	end
end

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
