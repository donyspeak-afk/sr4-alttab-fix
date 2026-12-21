-- Global
local FFO_NONE						= 2	-- From code

local ID_INVITE					= 1
local ID_KICK						= 2
local ID_PRIV						= 3
local ID_FF							= 4
local ID_VIEW_GAMERCARD			= 5
local ID_CHECK_MESSAGES 		= 6
local ID_DISABLE_XPLAY          = 7 -- DSFL p.wuttke: Option to disable cross-play for Epic build
local ID_INVITE_STEAM           = 8 -- SR4 Fix: Steam friends invite entry
local ID_INVITE_EPIC            = 9 -- SR4 Fix: Epic friends invite entry
local ID_CFG_MODE               = 10 -- SR4 Fix: sr4fix.ini online mode
local ID_CFG_STABILITY          = 11 -- SR4 Fix: sr4fix.ini stability patches
local ID_CFG_LOADING            = 12 -- SR4 Fix: sr4fix.ini loading patches
local ID_CFG_LOADING_ASYNC      = 13 -- SR4 Fix: sr4fix.ini async loading patches
local ID_CFG_DIAGNOSTICS        = 14 -- SR4 Fix: sr4fix.ini diagnostics
local ID_CFG_VERBOSE            = 15 -- SR4 Fix: sr4fix.ini verbose log (live)

local Anims = {}
local Check_messages_button = {
	type = TYPE_BUTTON,
	label = "MAINMENU_CHECK_MESSAGES",
	id = ID_CHECK_MESSAGES,
}
local Invite_button = { 
	type = TYPE_BUTTON, 
	label = "COOP_MENU_INVITE",
	id = ID_INVITE,
}
local Kick_button = {
	type = TYPE_BUTTON, 
	label = "COOP_MENU_KICK", 
	id = ID_KICK,
}
local Privacy_button = { 
	type = TYPE_TOGGLE, 
	label = "COOP_MENU_PRIVACY", 
	options = {"COOP_MENU_OPEN", 
					"COOP_MENU_FRIENDS_ONLY", 
					"COOP_MENU_PRIVATE",
	},
	current_value = game_get_coop_join_type() + 1, id = ID_PRIV 
}
local FF_button = { 
	type = TYPE_TOGGLE, 
	label = "COOP_MENU_FRIENDLY_FIRE",
	options = {"COOP_MENU_FULL_DAMAGE", 
					"COOP_MENU_LIGHT_DAMAGE", 
					"MENU_NONE",
	},
	current_value = game_get_coop_friendly_fire() + 1,	id = ID_FF,	
}
local Show_gamercard_button = { 
	type = TYPE_BUTTON, 
	label = "PLT_MENU_VIEW_PARTNER_GAMERCARD",
	id = ID_VIEW_GAMERCARD,
}
-- BEGIN DSFL p.wuttke: Option to disable cross-play for Epic build
local Disable_xplay_button = {
	type = TYPE_TOGGLE,
	label = "EPIC_COOP_MENU_DISABLE_XPLAY",
	options = {
		"EPIC_COOP_MENU_XPLAY_ENABLED",
		"EPIC_COOP_MENU_XPLAY_DISABLED",
	},
	id = ID_DISABLE_XPLAY,
	current_value = game_get_coop_disable_xplay() and 2 or 1,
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
local Input_tracker
local Mouse_input_tracker

local Screen_width = 840

local Tween_done = true

local Co_op_monitor_thread_h = -1

function pause_co_op_build_data()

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
end

function pause_co_op_menu_init()
	-- Subscribe to the button presses we need
	
	Input_tracker = Vdo_input_tracker:new()
	Input_tracker:add_input("select", "pause_co_op_menu_button_a", 50)
	-- Input_tracker:add_input("pause", "pause_co_op_menu_button_start", 50) -- HVS_TJW, disabling to prevent hang
	Input_tracker:add_input("back", "pause_co_op_menu_button_b", 50)
	Input_tracker:add_input("nav_up", "pause_co_op_menu_nav_up", 50)
	Input_tracker:add_input("nav_down", "pause_co_op_menu_nav_down", 50)
	Input_tracker:add_input("nav_left", "pause_co_op_menu_nav_left", 50)
	Input_tracker:add_input("nav_right", "pause_co_op_menu_nav_right", 50)
	Input_tracker:subscribe(false)

	if vint_is_std_res() then
		Screen_width = 750
	else
		Screen_width = 840
	end
	
	--Initialize Header
	Header_obj:set_text("MAINMENU_COOP", Screen_width)

	--Setup Button Hints
	local hint_data = {
		{CTRL_MENU_BUTTON_B, "MENU_BACK"},
	}
	Menu_hint_bar:set_hints(hint_data)  
	
	--Get the selection option from when the menu was last loaded
	local last_option_selected = menu_common_stack_get_index()
	
	pause_co_op_build_data()
	
	-- draw it up
	List:draw_items(Data, last_option_selected, Screen_width)
	
	--Store some locals to the pause menu common for screen processing.
	menu_common_set_list_style(List, Header_obj, Screen_width)
	menu_common_set_screen_data(List, Header_obj, Input_tracker, Screen_back_out_anim, Screen_slide_out_anim)
	
	-- Add mouse input subscriptions for the PC
	if game_get_platform() == "PC" then
		Mouse_input_tracker = Vdo_input_tracker:new()
		Menu_hint_bar:add_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
		List:add_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
		
		Mouse_input_tracker:subscribe(true)
	end
	
	if In_pause_menu then
		Co_op_monitor_thread_h = thread_new("pause_co_op_monitor_co_op_active")
	end
end

function pause_co_op_menu_cleanup()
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
end

function pause_co_op_menu_nav_up(event, acceleration)
	-- Move highlight up
	List:move_cursor(-1)
end

function pause_co_op_menu_nav_down(event, acceleration)
	-- Move highlight down
	List:move_cursor(1)
end

function pause_co_op_menu_nav_left(event, acceleration)
	-- only host can change this guy (SR4 Fix settings rows are exempt)
	if not game_get_is_host() and In_pause_menu == true and not Sr4_is_cfg_id(List:get_id()) then
		return
	end

	-- Move highlight left	
	List:move_slider(-1)
	
	update_option(List:get_id())
end

function pause_co_op_menu_nav_right(event, acceleration)
	-- only host can change this guy (SR4 Fix settings rows are exempt)
	if not game_get_is_host() and In_pause_menu == true and not Sr4_is_cfg_id(List:get_id()) then
		return
	end

	-- Move highlight right
	List:move_slider(1)
	
	update_option(List:get_id())
end

function pause_co_op_menu_button_a(event, acceleration)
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
end

function pause_co_op_kick_complete(kicked)
	if kicked then
		pause_co_op_build_data()
		-- draw it up
		local last_option_selected = menu_common_stack_get_index()
		List:draw_items(Data, last_option_selected, Screen_width)
		
		if Mouse_input_tracker ~= nil then
			Mouse_input_tracker:remove_all()
			Menu_hint_bar:add_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
			List:add_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
			Mouse_input_tracker:subscribe(true)
		end
	end
end

function update_option(option_id)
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
end

function pause_co_op_menu_button_b(event, acceleration)
	if Tween_done == true then
		--pass off the input to the list
		List:button_b()
		--Remove current menu from the stack
		menu_common_stack_remove()
		menu_common_transition_pop(1)
	end
end

-- HVS_TJW, disabling to prevent hang
-- function pause_co_op_menu_button_start(event, acceleration)
	-- if Tween_done == true then
		-- menu_common_set_screen_data(List, Header_obj, Input_tracker, Screen_back_out_anim, Screen_out_anim)	
		-- Input_tracker:subscribe(false)
		-- menu_common_transition_pop(3)	-- save_load, pause_menu_top, menu_common
		-- bg_saints_slide_out()
	-- end
-- end

function pause_co_op_menu_mouse_click(event, target_handle)
	-- First check if the target_handle refers to the hint bar
	local hint_index = Menu_hint_bar:get_hint_index(target_handle)
	if hint_index == 1 then
		pause_co_op_menu_button_b()
	end

	local new_index = List:get_button_index(target_handle)
	if new_index ~= 0 then
		-- Enter an option if the target_handle is in the Mega_list
		List:set_selection(new_index)
		local data = List:return_selected_data()
		if data.type == TYPE_TOGGLE then
			pause_co_op_menu_nav_right()
		else
			pause_co_op_menu_button_a()
		end
	end
	if List:is_left_arrow(target_handle) then
		pause_co_op_menu_nav_left()
	end
end

function pause_co_op_menu_mouse_move(event, target_handle)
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
	end

end

function pause_co_op_monitor_co_op_active()

	local prev_game_is_joinable = false
	local prev_coop_is_active = false
	
	while true do
		local cur_game_is_joinable = game_is_joinable()
		local cur_coop_is_active = coop_is_active()
		
		if prev_coop_is_active ~= cur_coop_is_active or prev_game_is_joinable ~= cur_game_is_joinable then
			pause_co_op_build_data()
			-- draw it up
			local last_option_selected = menu_common_stack_get_index()
			List:draw_items(Data, last_option_selected, Screen_width)
			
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
