local JOIN_FRIEND_INDEX		= 1
local NEW_GAME_INDEX			= 2
local LOAD_GAME_INDEX		= 3
local MATCHMAKING_INDEX		= 4

local ID_JOIN_FRIEND			= 1
local ID_NEW_GAME				= 2
local ID_LOAD_GAME			= 3
local ID_MATCHMAKING			= 4
local ID_CHECK_MESSAGES		= 5

-- DSFL-Begin n.pfaff: NX auto matchmaking result
local AUTO_MATCHMAKING_RESULT_FAILED = -1
local AUTO_MATCHMAKING_RESULT_HOST = 0
local AUTO_MATCHMAKING_RESULT_CLIENT = 1
-- DSFL-End

local Check_messages_button = {
	type = TYPE_BUTTON,
	label = "MAINMENU_CHECK_MESSAGES",
	id = ID_CHECK_MESSAGES,
}

local Syslink_join_button = {
	type = TYPE_BUTTON,
	label = "MULTI_FIND_GAMES",
	id = ID_JOIN_FRIEND,
}

local Live_join_button = {
	type = TYPE_BUTTON,
	label = "MULTI_JOIN_FRIEND",
	id = ID_JOIN_FRIEND,
}

local New_game_button = {
	type = TYPE_BUTTON,
	label = "MAINMENU_NEW",
	id = ID_NEW_GAME,
}

local Load_game_button = {
	type = TYPE_BUTTON,
	label = "SAVELOAD_LOAD_GAME",
	id = ID_LOAD_GAME,
}

local Matchmaking_button = {
	type = TYPE_BUTTON,
	label = "MULTI_MATCHMAKING",
	id = ID_MATCHMAKING,
}

local Data
local Anims = {}

local Input_tracker
local Mouse_input_tracker
local Should_lock = false

local Tween_done = true

local Screen_width
if vint_is_std_res() then
	Screen_width = 750
else
	Screen_width = 840
end

--------------------------------------------------------------------------- 
-- Initialize Pause Options Menu.
---------------------------------------------------------------------------
function main_menu_coop_init()
	-- Subscribe to the button presses we need
	 
	Input_tracker = Vdo_input_tracker:new()
	Input_tracker:add_input("select", "main_menu_coop_button_a", 50)
	Input_tracker:add_input("back", "main_menu_coop_button_b", 50)
	Input_tracker:add_input("nav_up", "main_menu_coop_nav_up", 50)
	Input_tracker:add_input("nav_down", "main_menu_coop_nav_down", 50)
	Input_tracker:add_input("nav_left", "main_menu_coop_nav_left", 50)
	Input_tracker:add_input("nav_right", "main_menu_coop_nav_right", 50)
	
	main_menu_coop_gained_focus()
end

function main_menu_coop_gained_focus()
	Input_tracker:subscribe(false)

	local coop_mode_override_temp = get_hvs_voice_coop_mode_override()

	if coop_mode_override_temp > -1 and coop_mode_override_temp < 2 then
		if coop_mode_override_temp == 0 then
			Main_menu_coop_is_xbox_live = false
		else
			Main_menu_coop_is_xbox_live = true
		end
	end
	
	local header_str = "MAINMENU_ONLINE_GAME"
	local header_crumb = ""
	Data = { }

	-- DAD - 9/10/11 - reset the indices (PS3) (last minute hack)
	JOIN_FRIEND_INDEX		= 1
	NEW_GAME_INDEX			= 2
	LOAD_GAME_INDEX		= 3
	MATCHMAKING_INDEX		= 4
	
	if game_get_platform() == "PS3" and Main_menu_coop_is_xbox_live then
		JOIN_FRIEND_INDEX = JOIN_FRIEND_INDEX + 1
		NEW_GAME_INDEX		= JOIN_FRIEND_INDEX + 1
		LOAD_GAME_INDEX	= JOIN_FRIEND_INDEX + 2
		MATCHMAKING_INDEX	= JOIN_FRIEND_INDEX + 3
		Data[1] = Check_messages_button
	end
	
	--Get menu specific data... 
	if Main_menu_coop_is_xbox_live then
		-- SR4 Fix: header reflects the chosen online entry row.
		if Sr4_state.coop_channel == "epic" then
			header_str = "EPIC ONLINE"
		elseif Sr4_state.coop_channel == "steam" then
			header_str = "STEAM ONLINE"
		elseif Sr4_is_steam_mode() then
			header_str = "STEAM ONLINE"
		else
			header_str = "EPIC ONLINE"
		end
		-- Xbox live
		Data[JOIN_FRIEND_INDEX] = Live_join_button
	else
		-- System link
		Data[JOIN_FRIEND_INDEX] = Syslink_join_button
		if Main_menu_syslink_is_ldn then -- DSFL timb: add LDN support
			header_str = "MAINMENU_LDN_TITLE"
		else
			header_str = "MAINMENU_SYSLINK_TITLE"
		end
	end
	Data[NEW_GAME_INDEX] = New_game_button
	Data[LOAD_GAME_INDEX] = Load_game_button	
	
	if Main_menu_coop_is_xbox_live == true then
		-- Xbox live
		Data[MATCHMAKING_INDEX] = Matchmaking_button
		if (not Sr4_is_steam_mode()) and game_is_pc_epicstore() == true then
			Data[MATCHMAKING_INDEX].label = "MULTI_MATCHMAKING_EPIC"
		end
	end
	
	--Initialize Header
	Header_obj:set_text(header_str, Screen_width)
	Header_obj:set_crumb(header_crumb)

	--Setup Button Hints 
	local hint_data = {
		{CTRL_MENU_BUTTON_B, "MENU_BACK"},
	}
	Menu_hint_bar:set_hints(hint_data)  
	
	--Get the selection option from when the menu was last loaded
	local last_option_selected = menu_common_stack_get_index(Data)

	List:draw_items(Data, last_option_selected, Screen_width)
	
	--Store some locals to the pause menu common for screen processing.
	menu_common_set_list_style(List, Header_obj, Screen_width)
	menu_common_set_screen_data(List, Header_obj, Input_tracker, Screen_back_out_anim, Screen_slide_out_anim, anim_finished)

	-- Add mouse inputs for the PC
	if game_get_platform() == "PC" then
		if Mouse_input_tracker == nil then
			Mouse_input_tracker = Vdo_input_tracker:new()
		end
		List:add_mouse_inputs("main_menu_coop", Mouse_input_tracker)
		Menu_hint_bar:add_mouse_inputs("main_menu_coop", Mouse_input_tracker)
		Menu_hint_bar:set_highlight(0)
		Mouse_input_tracker:subscribe(true)
		--menu_common_set_mouse_tracker(Mouse_input_tracker)
	end
end

function main_menu_coop_lost_focus()
	-- Nuke all button subscriptions
	Input_tracker:subscribe(false)
	if Mouse_input_tracker ~= nil then
		Mouse_input_tracker:subscribe(false)
	end
	List:enable_toggle_input(false)
end

function anim_finished()
	if Should_lock == false then
		main_menu_coop_lock_controls(false)
	end
end

function main_menu_coop_cleanup()
	-- Nuke all button subscriptions
	Input_tracker:subscribe(false)
	if Mouse_input_tracker ~= nil then
		Mouse_input_tracker:subscribe(false)
	end
	List:enable_toggle_input(false)
end

function main_menu_coop_nav_up(event, acceleration)
	-- Move highlight up
	List:move_cursor(-1)
end

function main_menu_coop_nav_down(event, acceleration)
	-- Move highlight down
	List:move_cursor(1)
end

function main_menu_coop_nav_left(event, acceleration)
	-- Move highlight left
	List:move_slider(-1)
end

function main_menu_coop_nav_right(event, acceleration)
	-- Move highlight right
	List:move_slider(1)
end

function main_menu_coop_button_a(event, acceleration)
	if Tween_done == true then
		--Set the screen data to the list data
		Data = List:return_data()
		local current_id = List:get_id()
		
		--pass off the input to the list
		--List:button_a()
		
		--Add current selection to the stack to store the selected position on the menu
		menu_common_stack_add(current_id)
		--Input_tracker:subscribe( false )
		if current_id == ID_JOIN_FRIEND then
			if Main_menu_coop_is_xbox_live == true then
				Coop_connect_operation = COOP_ONLINE_JOIN_LIST
			else 
				Coop_connect_operation = COOP_SYSLINK_JOIN_LIST
				game_coop_start_new_syslink()	-- HVS_JRS 8/28/2014 set to play a LAN game
			end
			menu_common_transition_push("pause_invite_friends")
			return
		elseif current_id == ID_NEW_GAME then
			if Main_menu_coop_is_xbox_live then
				game_coop_start_new_live()
			else 
				game_coop_start_new_syslink()
			end
			
			menu_common_transition_push("main_menu_new_game")
			return	
		elseif current_id == ID_LOAD_GAME then
			Load_for_coop = true
			menu_common_transition_push("pause_save_game")			
			return	
		elseif current_id == ID_MATCHMAKING then
			-- DSFL-Begin n.pfaff: Create or join game UI path for NX auto matchmaking
			if game_get_platform() == "NX64" then
				nx_auto_matchmake()
			elseif game_get_sub_platform() == "PCGP" then
				pcgp_auto_matchmake()
			else
				main_menu_matchmaking(false)
				main_menu_coop_lock_controls(true)
			end
			-- DFSL-End
		elseif current_id == ID_CHECK_MESSAGES then
			main_menu_check_messages()
		end
	end
end

function main_menu_coop_button_b(event, acceleration)
	if Tween_done == true then
			--pass off the input to the list
			List:button_b()
			
			main_menu_coop_lost_focus()
			
			--Remove current menu from the stack
			menu_common_stack_remove()
			
			--Pop Screen off the list
			menu_common_transition_pop(1)
		--else
			--back up a screen
			--Anims.list_in:stop()
			--Anims.list_out:play()
			--Anims.list_out_tween = Vdo_tween_object:new("list_anchor_twn_2")
			--Anims.list_out_tween:set_property("end_event", "ui_options_audio_anim_done")
			--Tween_done = false
		--end
	end
end

function main_menu_coop_mouse_click(event, target_handle)
	local hint_index = Menu_hint_bar:get_hint_index(target_handle)
	if hint_index == 1 then
		main_menu_coop_button_b()
	end

	local new_index = List:get_button_index(target_handle)
	if new_index ~= 0 then
		List:set_selection(new_index)
		main_menu_coop_button_a()
	end
end

function main_menu_coop_mouse_move(event, target_handle)
	Menu_hint_bar:set_highlight(0)
	
	local hint_index = Menu_hint_bar:get_hint_index(target_handle)
	if hint_index ~= 0 then
		Menu_hint_bar:set_highlight(hint_index)
	end
	
	local new_index = List:get_button_index(target_handle)
	if new_index ~= 0 then
		List:set_selection(new_index)
		List:move_cursor(0, true)
	end
end

function main_menu_coop_lock_controls(lock)
	Should_lock = lock
	
	if Should_lock then
		debug_print("vint", "Coop input locked!\n")
	else
		debug_print("vint", "Coop input unlocked!\n")
	end
	-- Nuke all button subscriptions
	Input_tracker:subscribe(not lock)
	if Mouse_input_tracker ~= nil then
		Mouse_input_tracker:subscribe(not lock)
	end
end

function nx_auto_matchmake_cb(result)
	if result == AUTO_MATCHMAKING_RESULT_FAILED then
		return
	end
	
	if result == AUTO_MATCHMAKING_RESULT_HOST then
		if Main_menu_coop_is_xbox_live then
			game_coop_start_new_live()
		else 
			game_coop_start_new_syslink()
		end
		menu_common_transition_push("main_menu_new_game")
	else
		main_menu_matchmaking(false)
		main_menu_coop_lock_controls(true)
	end
end

function nx_auto_matchmake()
	game_nx_auto_matchmake("nx_auto_matchmake_cb")
end

function pcgp_auto_matchmake()
	-- Use the same callback as the NX
	game_pcgp_auto_matchmake("nx_auto_matchmake_cb")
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
