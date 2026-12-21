local Data = {}

local Anims = {}

local Input_tracker
local Mouse_input_tracker
local Hint_bar_input_tracker = nil
local Hint_y_index = -1
local Hint_x_index = -1

local List_width
if vint_is_std_res() then
	List_width = 750
else
	List_width = 840
end

local MIN_SCROLL_ITEMS = 12
local HINT_BAR_OFFSET = 21

local Tween_done = true
local Started_syslink_search = false
local SYSLINK_UPDATE_DELAY = 3
local Search_thread = -1
local Num_friends = 0

local Party_invite = false
local Party_show = false

local Invite_friends_error = 0
local Network_check_thread = -1

local SEARCHING_OPTION = {
	type = TYPE_BUTTON,
	label = "MENU_SEARCHING",
	id = -1,
	disabled = true
}

local NO_GAMES_FOUND_OPTION = {
	type = TYPE_BUTTON,
	label = "MENU_NO_GAMES_FOUND",
	id = -1,
	disabled = true
}

local NO_FRIENDS_FOUND_OPTION = {
	type = TYPE_BUTTON,
	label = "MENU_NO_FRIENDS_FOUND",
	id = -1,
	disabled = true
}

local Data = {
	[1] = SEARCHING_OPTION
}

local function build_hint_bar(searching)
	--Setup Button Hints
	local hint_data = {
		{CTRL_MENU_BUTTON_B, "MENU_BACK"},
	}

	Hint_x_index = -1
	if game_get_platform() ~= "PC" and (Coop_connect_operation == COOP_SYSLINK_JOIN_LIST or Coop_connect_operation == COOP_ONLINE_JOIN_LIST) then -- DSFL jfk: Online doesn't automatically refresh anymore, but requires manual refresh as well.
		hint_data[#hint_data + 1] = {CTRL_BUTTON_X, "MENU_REFRESH_SYSLINK"}
		Hint_x_index = #hint_data
	elseif Num_friends > 0 and game_is_pc_epicstore() == false and Sr4_is_steam_mode() == false then
		hint_data[#hint_data + 1] = {CTRL_BUTTON_X, "PLT_MENU_VIEW_GAMERCARD"}
		Hint_x_index = #hint_data
	end

	Party_invite = false
	Party_show = false
	if (game_get_platform() == "XBOX360") or (game_get_platform() == "XBOX3") then
		if Coop_connect_operation == COOP_ONLINE_JOIN_LIST and game_get_party_member_count() > 1 then
			Party_show = true
		elseif Coop_connect_operation == COOP_INVITE_LIST and game_get_party_member_count() > 1 then
			Party_invite = true
		end
	end
	
	Hint_y_index = -1
	if Party_show == true then
		hint_data[#hint_data + 1] = { CTRL_BUTTON_Y, "MENU_XBOX_PARTY_JOIN" }
		Hint_y_index = #hint_data 
	elseif Party_invite == true then
		Input_tracker:add_input("exit", "pause_invite_friends_button_y", 50)
		hint_data[#hint_data + 1] = { CTRL_BUTTON_Y, "MENU_XBOX_PARTY_INVITE" }
		Hint_y_index = #hint_data
	elseif searching ~= true and game_get_platform() == "PC" then
		hint_data[#hint_data + 1] = {CTRL_BUTTON_Y, "MENU_REFRESH_SYSLINK"}
		Hint_y_index = #hint_data
	end 
	
	Menu_hint_bar:set_width_max(List_width - HINT_BAR_OFFSET)
	Menu_hint_bar:set_hints(hint_data)

	if Hint_bar_input_tracker ~= nil then
		Hint_bar_input_tracker:remove_all()
		Menu_hint_bar:add_mouse_inputs("pause_invite_friends", Hint_bar_input_tracker)
		Hint_bar_input_tracker:subscribe(true)
		--vint_force_mouse_move_event()
	end

	Menu_hint_bar:set_visible(true) 
end

function pause_invite_friends_init()
	--Initialize Header
	if Coop_connect_operation == COOP_INVITE_LIST then
		if Sr4_invite_channel() == "epic" then
			Header_obj:set_text("INVITE EPIC FRIENDS", List_width)
		else
			Header_obj:set_text("INVITE STEAM FRIENDS", List_width)
		end
	elseif Coop_connect_operation == COOP_SYSLINK_JOIN_LIST then
		Header_obj:set_text("MULTI_FIND_GAMES", List_width)
	else
		Header_obj:set_text("MULTI_JOIN_FRIEND", List_width)
	end

	-- SR4 Fix: refresh the EOS friends cache for Epic lists, then open the matching overlay.
	if Coop_connect_operation == COOP_INVITE_LIST then
		local invite_channel = Sr4_invite_channel()
		if invite_channel == "epic" and Sr4_epic_available() then
			Sr4_epic_refresh()
		end
		Sr4_open_overlay_for_channel(invite_channel)
	elseif Coop_connect_operation == COOP_ONLINE_JOIN_LIST then
		if Sr4_epic_available() then
			Sr4_epic_refresh()
		end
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

	build_hint_bar()
	
	--set up the list in twns
	local list_back_in = Vdo_tween_object:new("back_in_twn2", Screen_back_in_anim.handle)
	local header_back_in = Vdo_tween_object:new("back_in_twn3", Screen_back_in_anim.handle)
	
	list_back_in:set_property("start_value", 100, 140)
	header_back_in:set_property("start_value", 130, 83)
	
	list_back_in:set_property("end_value", 100, 140)
	header_back_in:set_property("end_value", 130, 83)
	
	--set up the list out twns
	local list_slide_out = Vdo_tween_object:new("screen_slide_out_twn2", Screen_slide_out_anim.handle)
	local header_slide_out = Vdo_tween_object:new("screen_slide_out_twn3", Screen_slide_out_anim.handle)
	
	list_slide_out:set_property("start_value", 100, 140)
	header_slide_out:set_property("start_value", 130, 83)
		
	list_slide_out:set_property("end_value", 100, 140)
	header_slide_out:set_property("end_value", 130, 83)
	
	local list_slide_in = Vdo_tween_object:new("screen_slide_in_twn2", Screen_slide_in_anim.handle)
	local header_slide_in = Vdo_tween_object:new("screen_slide_in_twn3", Screen_slide_in_anim.handle)
	
	list_slide_in:set_property("start_value", 100, 140)
	header_slide_in:set_property("start_value", 130, 83)
	
	list_slide_in:set_property("end_value", 100, 140)
	header_slide_in:set_property("end_value", 130, 83)
	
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
	
	if Coop_connect_operation ~= COOP_SYSLINK_JOIN_LIST then
		Network_check_thread = thread_new("pause_invite_check_for_network")
	end
end

function pause_invite_check_for_network()
	while true do
		if game_is_connected_to_internet() == false then
			delay(1.0) 

			-- Try again! If another user signs into their profile 
			-- game_is_connected_to_internet() may return the wrong thing for
			-- a frame.  CMD 6/12/2013
			if game_is_connected_to_internet() == false then
				if game_get_platform() == "PC" then
					if game_is_pc_epicstore() == true then
						dialog_box_message("MENU_TITLE_WARNING", "MENU_PC_SIGN_IN_ERROR_EPIC", false, false, "pause_invite_boot_to_main_menu")
					else
						dialog_box_message("MENU_TITLE_WARNING", "MENU_PC_SIGN_IN_ERROR", false, false, "pause_invite_boot_to_main_menu")
					end
				else
					dialog_box_message("MENU_TITLE_WARNING", "MENU_COOP_CONNECTION_ERROR", false, false, "pause_invite_boot_to_main_menu")
				end
				return
			end

		end
		thread_yield()
	end
end

function pause_invite_friends_get_data()
	if Coop_connect_operation == COOP_SYSLINK_JOIN_LIST or Coop_connect_operation == COOP_ONLINE_JOIN_LIST then -- DSFL jfk: Online doesn't automatically refresh anymore, but requires manual refresh as well.
		Search_thread = thread_new("pause_invite_refresh_syslink")
	else
		Search_thread = thread_new("pause_invite_friends_get_list")
	end
end

function pause_invite_friends_cleanup()

end

-- We want to perform this stuff when the screen is popped because the cleanup function can happen AFTER the "gained_focus" call back on the next screen. That messes with animations.
function pause_invite_friends_exited()
	thread_kill(Network_check_thread)
	Network_check_thread = -1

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
	
	list_slide_in:set_property("start_value", 100, 267)
	header_slide_in:set_property("start_value", 130, 210)
	
	list_slide_in:set_property("end_value", 100, 267)
	header_slide_in:set_property("end_value", 130, 210)
	
	list_back_in:set_property("start_value", 100, 267)
	header_back_in:set_property("start_value", 130, 210)
	
	list_back_in:set_property("end_value", 100, 267)
	header_back_in:set_property("end_value", 130, 210)

	list_slide_out:set_property("start_value", 100, 267)
	header_slide_out:set_property("start_value", 130, 210)
	
	list_slide_out:set_property("end_value", 100, 267)
	header_slide_out:set_property("end_value", 130, 210)
	
	list_back_out:set_property("start_value", 100, 267)
	header_back_out:set_property("start_value", 130, 210)
	
	list_back_out:set_property("end_value", 100, 267)
	header_back_out:set_property("end_value", 130, 210)
	
	-- Nuke all button subscriptions
	Input_tracker:subscribe(false)
end

function pause_invite_friends_get_list()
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
		local invite_channel = ""
		local epic_direct = (not Sr4_is_steam_mode()) and Sr4_epic_available()
		local epic_wait = false
		if Coop_connect_operation == COOP_INVITE_LIST then
			invite_channel = Sr4_invite_channel()
			use_native_list = (invite_channel == "epic") and (not epic_direct) and (game_is_pc_epicstore() == true)
			if invite_channel == "epic" and epic_direct then
				epic_wait = (Sr4_epic_refresh() ~= 1)
			end
		elseif Coop_connect_operation == COOP_ONLINE_JOIN_LIST then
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
			if invite_channel == "epic" and epic_direct then
				Num_friends = Sr4_append_epic_friend_rows(Data, Num_friends, "invite")
			elseif invite_channel == "steam" then
				Num_friends = Sr4_append_steam_friend_rows(Data, Num_friends, "invite", false)
			end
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
			elseif Coop_connect_operation == COOP_INVITE_LIST then
				Data = { [1] = NO_FRIENDS_FOUND_OPTION }
			else
				Data = { [1] = NO_GAMES_FOUND_OPTION }
			end
		end

		pause_invite_friends_update_list_width(#Data)
		local selection = List:get_selection()
		selection = min(selection, #Data)
		--REMOVED true FROM LIST DRAW CALL TO FIX ASSERT JAM 5/3/11
		List:draw_items(Data, selection, List_width, MIN_SCROLL_ITEMS, nil, false, false)
		build_hint_bar()
		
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
end

function pause_invite_friends_set_error(error_number)
	Invite_friends_error = error_number
end

function pause_invite_boot_to_main_menu()
	menu_common_stack_remove()
	--[[
	Forcing the player to always pop back out to the game instead of the pause menu.
	This fixes an issue if the player loads from the main menu into co-op invite and the game is 
		disconneted.
	I actually think its impossible for the In_pause_menu variable to be false ever since the 
		player always enters invite friends from a pause menu.
	If we want to pop the player to more specific places we'll have re-write how we detect where 
		the player originally came from
			-Mike Rossi 3-27-2013
	]]--
	if In_pause_menu then
		menu_common_transition_pop(6) -- Really only needs to be 3, but set to 6 just in case.
	else
		menu_common_transition_pop(3)
	end
end

--HVS_JPM[KING] 12/11/2014: added invite_flags from XBOX3 version to differentiate between friends online playing the game and ones just online
function pause_invite_friends_populate(name, id, invite_tag, invite_flags)
	Num_friends = Num_friends + 1
	local label_suffix = ""
	if Coop_connect_operation ~= COOP_SYSLINK_JOIN_LIST then
		label_suffix = " (Epic)"
	end
	Data[Num_friends] = { type = TYPE_BUTTON, label = Sr4_make_label(name, label_suffix), raw_label = name, id = Num_friends, invite_tag = invite_tag, invite_flags = invite_flags, channel = "epic", epic_index = (Num_friends - 1) }
end

function pause_invite_friends_do_responder()
	Num_friends = 0
	Data = { }
	local use_native_list = (Coop_connect_operation == COOP_SYSLINK_JOIN_LIST)
	local invite_channel = ""
	local epic_direct = (not Sr4_is_steam_mode()) and Sr4_epic_available()
	if Coop_connect_operation == COOP_INVITE_LIST then
		invite_channel = Sr4_invite_channel()
		use_native_list = (invite_channel == "epic") and (not epic_direct) and (game_is_pc_epicstore() == true)
		if invite_channel == "epic" and epic_direct then
			Sr4_epic_refresh()
		end
	elseif Coop_connect_operation == COOP_ONLINE_JOIN_LIST then
		use_native_list = (not epic_direct) and (game_is_pc_epicstore() == true)
		if epic_direct then
			Sr4_epic_refresh()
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
		if invite_channel == "epic" and epic_direct then
			Num_friends = Sr4_append_epic_friend_rows(Data, Num_friends, "invite")
		elseif invite_channel == "steam" then
			Num_friends = Sr4_append_steam_friend_rows(Data, Num_friends, "invite", false)
		end
	end

	if Num_friends == 0 then
		if Coop_connect_operation == COOP_INVITE_LIST then
			Data = {
				[1] = NO_FRIENDS_FOUND_OPTION
			}
		else
			Data = { 
				[1] = NO_GAMES_FOUND_OPTION
			}
		end
	end
	
	--Get the selection option from when the menu was last loaded
	pause_invite_friends_update_list_width(#Data)
	local selection = List:get_selection()
	selection = min(selection, #Data)
	--REMOVED true FROM LIST DRAW CALL TO FIX ASSERT JAM 5/3/11
	List:draw_items(Data, selection, List_width, MIN_SCROLL_ITEMS, nil, false, false)
	
	Hint_y_index = -1
	
	local hint_data
	if Coop_connect_operation == COOP_SYSLINK_JOIN_LIST or Coop_connect_operation == COOP_ONLINE_JOIN_LIST then -- DSFL jfk: Online doesn't automatically refresh anymore, but requires manual refresh as well.
		if game_get_platform() ~= "PC" then
			hint_data = {
				{CTRL_MENU_BUTTON_B, "MENU_BACK"},
				{CTRL_BUTTON_X, "MENU_REFRESH_SYSLINK"},
			}
			Hint_x_index = 2
		else
			hint_data = {
				{CTRL_MENU_BUTTON_B, "MENU_BACK"},
				{CTRL_BUTTON_Y, "MENU_REFRESH_SYSLINK"},
			}
			Hint_y_index = 2
		end
	elseif Num_friends == 0 or game_is_pc_epicstore() == true or Sr4_is_steam_mode() == true then
		hint_data = {
			{CTRL_MENU_BUTTON_B, "MENU_BACK"},
			}
		Hint_x_index = -1
	else
		hint_data = {
			{CTRL_MENU_BUTTON_B, "MENU_BACK"},
			{CTRL_BUTTON_X, "PLT_MENU_VIEW_GAMERCARD"},
		}
		Hint_x_index = 2
	end
	
	if Party_show == true then
		hint_data[#hint_data + 1] = { CTRL_BUTTON_Y, "MENU_XBOX_PARTY_JOIN" }
		Hint_y_index = #hint_data 
	elseif Party_invite == true then
		hint_data[#hint_data + 1] = { CTRL_BUTTON_Y, "MENU_XBOX_PARTY_INVITE" }
		Hint_y_index = #hint_data
	end
	
	Menu_hint_bar:set_width_max(List_width - HINT_BAR_OFFSET)
	Menu_hint_bar:set_hints(hint_data) 
	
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
end

function pause_invite_refresh_syslink(quick_refresh)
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
end

function pause_invite_friends_nav_up(event, acceleration)
	-- Move highlight up
	List:move_cursor(-1)
end

function pause_invite_friends_nav_down(event, acceleration)
	-- Move highlight down
	List:move_cursor(1)
end

function pause_invite_friends_nav_left(event, acceleration)
	-- Move highlight left
	List:move_slider(-1)
end

function pause_invite_friends_nav_right(event, acceleration)
	-- Move highlight right
	List:move_slider(1)
end

function pause_invite_friends_button_a(event, acceleration)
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
end

function pause_invite_friends_button_b(event, acceleration)
	if Tween_done == true then
		--pass off the input to the list
		List:button_b()
	
		--set up the list out twns
		local list_slide_out = Vdo_tween_object:new("screen_slide_out_twn2", Screen_slide_out_anim.handle)
		local header_slide_out = Vdo_tween_object:new("screen_slide_out_twn3", Screen_slide_out_anim.handle)
		
		list_slide_out:set_property("start_value", 100, 140)
		header_slide_out:set_property("start_value", 130, 83)
		
		list_slide_out:set_property("end_value", 100, 140)
		header_slide_out:set_property("end_value", 130, 83)
		
		local list_slide_in = Vdo_tween_object:new("screen_slide_in_twn2", Screen_slide_in_anim.handle)
		local header_slide_in = Vdo_tween_object:new("screen_slide_in_twn3", Screen_slide_in_anim.handle)
		
		list_slide_in:set_property("start_value", 100, 267)
		header_slide_in:set_property("start_value", 130, 210)
	
		list_slide_in:set_property("end_value", 100, 267)
		header_slide_in:set_property("end_value", 130, 210)
	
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
end

function pause_invite_friends_button_x(event, acceleration)
	if Tween_done == true and Hint_x_index ~= -1 then
		if game_get_platform() ~= "PC" and (Coop_connect_operation == COOP_SYSLINK_JOIN_LIST or Coop_connect_operation == COOP_ONLINE_JOIN_LIST) then -- DSFL jfk: Online doesn't automatically refresh anymore, but requires manual refresh as well.
		
		
			if Search_thread == -1 then
				Search_thread = thread_new("pause_invite_refresh_syslink", true)
			end
			
			return
		end
	
		local current_id = List:get_id()
		if current_id == -1 then
			return
		end
	
		game_show_coop_gamercard(List:get_selection() - 1)
	end
end

function pause_invite_friends_button_y(event, acceleration)
	if Party_invite then
		game_send_party_invites()
	elseif Party_show then
		if game_get_party_member_count() > 1 then
			game_show_community_sessions_ui()
		else
			game_show_party_ui()
		end
	elseif game_get_platform() == "PC" then
		if Search_thread == -1 then
			pause_invite_friends_get_data()
		end
	end
end

function pause_invite_friends_button_start(event, acceleration)
	if In_pause_menu == false then
		return
	end
	
	if Tween_done == true then
		menu_common_set_screen_data(List, Header_obj, nil, Screen_back_out_anim, Screen_out_anim)	
		Input_tracker:subscribe(false)
		-- stack is part of common, which is getting popped, so we don't update it.
		menu_common_transition_pop(4) -- invite_friends, pause_co_op_menu, pause_menu_top, menu_common
		bg_saints_slide_out()
	end
end

-- Update the list width (depending on if it will scroll or not)
function pause_invite_friends_update_list_width(list_items)
	--[[
	if list_items > MIN_SCROLL_ITEMS then
		List_width = 685
	else
		List_width = 700
	end
	]]
end

-- Mouse inputs
function pause_invite_friends_mouse_click(event, target_handle)
	local hint_index = Menu_hint_bar:get_hint_index(target_handle)
	if hint_index == 1 then
		pause_invite_friends_button_b()
	elseif hint_index == Hint_y_index then
		pause_invite_friends_button_y()
	elseif hint_index == Hint_x_index then
		pause_invite_friends_button_x()
	end

	local new_index = List:get_button_index(target_handle)
	if new_index ~= 0 then
		List:set_selection(new_index)
		pause_invite_friends_button_a()
	end
end

function pause_invite_friends_mouse_move(event, blah1, blah2, blah3, blah4, target_handle)
	
	local hint_index = Menu_hint_bar:get_hint_index(target_handle)
	if hint_index ~= 0 then
		Menu_hint_bar:set_highlight(hint_index)
	else
		Menu_hint_bar:set_highlight(0)	
	end
	
	local new_index = List:get_button_index(target_handle)
	if new_index ~= 0 then
		List:set_selection(new_index)
		List:move_cursor(0, true)
	end
end

function pause_invite_friends_mouse_scroll(event, target_handle, mouse_x, mouse_y, scroll_lines)
	if scroll_lines ~= 0 then
		if List:get_scroll_region_handle() == target_handle then
			List:scroll_list(scroll_lines * -1)
			List:update_mouse_inputs("pause_invite_friends", Mouse_input_tracker)
			Mouse_input_tracker:subscribe(true)
		end
	end
end

function pause_invite_friends_mouse_drag(event, target_handle, mouse_x, mouse_y)
	if List.scrollbar.tab_grp.handle == target_handle then
		local new_start_index = List.scrollbar:drag_scrolltab(mouse_y, List.num_buttons - (List.max_buttons - 1))
		List:scroll_list(0, new_start_index)
	end
end

-- Updates the mouse inputs for the list and snaps the scrolltab to the closest notch based on the visible index
--
function pause_invite_friends_mouse_drag_release(event, target_handle, mouse_x, mouse_y)
	if List.scrollbar.tab_grp.handle == target_handle then
		local start_index = List:get_visible_indices()
		List.scrollbar:release_scrolltab(start_index, List.num_buttons - (List.max_buttons - 1))
		List:update_mouse_inputs("pause_invite_friends", Mouse_input_tracker)
		Mouse_input_tracker:subscribe(true)
	end
end

function pause_invite_friends_lock_input(lock)
	-- Nuke all button subscriptions
	Input_tracker:subscribe(not lock)
	if Mouse_input_tracker ~= nil then
		Mouse_input_tracker:subscribe(not lock)
	end
end

--nasty hack because the load character popup calls this function to unlock input from C, yuck
function main_menu_coop_lock_controls(lock)
	pause_invite_friends_lock_input(lock)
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
