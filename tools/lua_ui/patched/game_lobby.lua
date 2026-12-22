-- "Defines"
local COOP_INVITE_LIST 	= 0
local ID_PRIV 				= 1
local ID_FF					= 2

-- "Globals"
local Lobby_data = { }
local Data = {}
local LOBBY_LIST_WIDTH = 470 --440		-- 495
local LOBBY_LIST_MAX_ITEMS = 4
local LOBBY_LIST_FORCE_SCALE = false
local Menu_has_shown = false

local Local_ready = false
local Remote_ready = false

local	Host_char_bmp_h			
local	Host_info_grp_h			
local	Host_speak_bmp_h			
local	Host_name_txt_h			
local	Client_char_bmp_h			
local	Client_info_grp_h			
local	Client_speak_bmp_h		
local	Client_name_txt_h			

local In_invite = false

local Game_lobby_doc_h = -1

-- VDOs
local Input_tracker
local Mouse_input_tracker = 0
local Hint_bar
local Hint_bar_mouse_input_tracker = 0
local Header_obj

Game_lobby_list = {}

local Char_client_grp_h
local Char_host_grp_h

-- Menu Data
local Lobby_data 			= { }
local Cooptions_data		= { }
local Data 					= { }

-- "Globals"
local Back_callback 			= -1
local Invite_show_thread 	= -1
local Num_friends 			= 0
local Connected 				= false
local Join_completed 		= false

-- Main menu indices
local UNAVAILABLE_INDEX = -1
local INVITE_INDEX		= UNAVAILABLE_INDEX
local OPTIONS_INDEX		= UNAVAILABLE_INDEX
local START_INDEX 		= UNAVAILABLE_INDEX
local QUIT_INDEX			= UNAVAILABLE_INDEX

local Party_invite = false

local Show_partner_gamercard = false

local Game_lobby_joined = -1
local game_lobby_peg_loaded_called = 0	-- HVS_JRS 12/1/2014 wait for game_lobby_peg_loaded() to be called


local function build_hint_bar(show_invite_friends)
	if game_get_platform() == "PC" then
		Hint_bar_mouse_input_tracker:subscribe(false)
		Hint_bar_mouse_input_tracker:remove_all()
	end

	Show_partner_gamercard = false
	Party_invite = false

	if show_invite_friends then
		-- SR4 Fix: native hint bar for the merged invite sub-view: Esc BACK plus
		-- F1 ALL / F2 STEAM / F3 EPIC when both backends are available.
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
end

-- HVS_JRS 8/22/2014 go back after aborting invite
function game_lobby_back()
	game_lobby_button_b()
end

--------------------------------------------------------
-- Init/Clean up
function game_lobby_init()
	Sr4_state.lobby_active = true
	Sr4_loc_sync_epoch()
	game_lobby_peg_loaded_called = 0	-- HVS_JRS 12/1/2014 wait for game_lobby_peg_loaded() to be called

	Game_lobby_doc_h = vint_document_find("game_lobby")
	
	--Do we need to pause map dump?
	pause_map_dump()
	
	--Set background for "bg_saints"
	bg_saints_set_type(BG_TYPE_PAUSE, false)
	bg_saints_show(true)

	--Setup Button Hints
	Hint_bar = Vdo_hint_bar:new("hint_bar")
	
	--Setup the list
	Game_lobby_list = Vdo_mega_list:new("list", 0, Game_lobby_doc_h, "game_lobby.lua", "Game_lobby_list")
	Game_lobby_list:set_highlight_color(COLOR_STORE_REWARDS_PRIMARY)
	
	Char_client_grp_h = vint_object_find("client_char_bmp")
	Char_host_grp_h = vint_object_find("host_char_bmp")
	
	--Initialize Input Tracker
	Input_tracker = Vdo_input_tracker:new()
	Input_tracker:add_input("pause", 		"game_lobby_button_start", 	50)
	Input_tracker:add_input("select", 		"game_lobby_button_a", 			50)
	Input_tracker:add_input("alt_select", 	"game_lobby_button_x", 			50)
	Input_tracker:add_input("exit",			"game_lobby_button_y",			50)
	Input_tracker:add_input("back", 			"game_lobby_button_b", 			50)
	Input_tracker:add_input("nav_up", 		"game_lobby_nav_up", 			50)
	Input_tracker:add_input("nav_down", 	"game_lobby_nav_down", 			50)
	Input_tracker:add_input("nav_left", 	"game_lobby_nav_left", 			50)
	Input_tracker:add_input("nav_right", 	"game_lobby_nav_right", 		50)
	Input_tracker:add_input("scancode", "game_lobby_filter_all", 50, false, 59)
	Input_tracker:add_input("scancode", "game_lobby_filter_steam", 50, false, 60)
	Input_tracker:add_input("scancode", "game_lobby_filter_epic", 50, false, 61)
	
	-- Add mouse inputs for the PC
	if game_get_platform() == "PC" then
		Hint_bar:set_highlight(0)
		
		Mouse_input_tracker = Vdo_input_tracker:new()
		Hint_bar_mouse_input_tracker = Vdo_input_tracker:new()

		Mouse_input_tracker:subscribe(false)
		Hint_bar_mouse_input_tracker:subscribe(false)
	end
	
	if game_get_is_host() and game_coop_get_starting_coop() then
		game_lobby_show_spinner(true, "COOP_LOBBY_WAITING")
	else
		game_lobby_show_spinner(false, nil)
	end
	
	local base_grp_h = vint_object_find("base_grp")
	vint_set_property(base_grp_h, "visible", false)
	
	build_hint_bar()
	
end

function game_lobby_cleanup()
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
end

-------------------------------------------------------------------------------
-- Called from game after we've unloaded the pause map...
--
function game_lobby_init_done()
	--load coop 
	game_peg_load_with_cb("game_lobby_peg_loaded", 1, "ui_bms_lobby_coop")
end

function game_lobby_peg_loaded()
	--base group....
	local base_grp_h = vint_object_find("base_grp")
	vint_set_property(base_grp_h, "visible", true)

	-- Grab some common handles
	Host_char_bmp_h			= vint_object_find("host_char_bmp")
	Host_info_grp_h			= vint_object_find("host_info_grp")
	Host_speak_bmp_h			= vint_object_find("host_speak_bmp")
	Host_name_txt_h			= vint_object_find("host_name_txt")
	Client_char_bmp_h			= vint_object_find("client_char_bmp")
	Client_info_grp_h			= vint_object_find("client_info_grp")
	Client_speak_bmp_h		= vint_object_find("client_speak_bmp")
	Client_name_txt_h			= vint_object_find("client_name_txt")

	-- Set the waiting text, if necessary
	game_lobby_set_waiting_prompt()
	
	-- Adjust the screen layout
	game_lobby_set_screen_layout()
	
	-- Create the main lobby list
	game_lobby_create_lobby()
	
	-- Show the main coop lobby menu
	game_lobby_show_main()

	game_lobby_finished_loading()
	
	Input_tracker:subscribe(true)
	
	game_lobby_peg_loaded_called = 1	-- HVS_JRS 12/1/2014 wait for game_lobby_peg_loaded() to be called

	if Game_lobby_joined ~= -1 then
		game_lobby_joined(Game_lobby_joined)
	end
end

-------------------------------------------------------------------------------
--
-- Updates from code
--
-------------------------------------------------------------------------------
-- Called from code when a client connects, and again when finished connecting
-- @param 	join_complete				true when the client is fully connected, false when still connecting
--
function game_lobby_joined(join_complete)
	
	Game_lobby_joined = join_complete
	
	local values = { [0] = Sr4_make_label(game_lobby_get_remote_player_name()), }
	local tag = nil
	
	if In_invite == true then
		game_lobby_button_b()
	end
	
	if game_is_syslink() == false then
		if game_get_platform() == "NX64" or game_get_sub_platform() == "PCGP" then
			Lobby_data[1].disabled = false
		else
			Lobby_data[1] = Kick_button
		end
	end
		
	if join_complete then 
		-- HVS_JRS 12/1/2014 wait for game_lobby_peg_loaded() to be called
		while (game_lobby_peg_loaded_called == 0) do
			debug_print("always_on", "XX waiting for game_lobby_peg_loaded_called to be set\n")
			delay(0.1)
		end
		Lobby_data[START_INDEX].label = "COOP_LOBBY_COOP_START"
		Lobby_data[START_INDEX].disabled = false
				
		Join_completed = true
		tag = vint_insert_values_in_string("COOP_LOBBY_JOINED", values)
	
	else
		Join_completed = false
		tag = vint_insert_values_in_string("COOP_LOBBY_JOINING", values)
	end
	
	Connected = true
	game_lobby_show_spinner((join_complete ~= true), tag)

	if Data == Lobby_data then
		if Mouse_input_tracker ~= 0 then
			Mouse_input_tracker:remove_all()
		end
		
		local selection = Game_lobby_list:get_selection()
		Game_lobby_list:draw_items(Data, selection, LOBBY_LIST_WIDTH, LOBBY_LIST_MAX_ITEMS, LIST_FONT_SCALE, LOBBY_LIST_FORCE_SCALE, false)
		
		if Mouse_input_tracker ~= 0 then
			Game_lobby_list:add_mouse_inputs("game_lobby", Mouse_input_tracker)
			Mouse_input_tracker:subscribe(true)
		end
	end
	
	build_hint_bar()

end

------------------------------------------------
-- Called from code when the client disconnects
--
function game_lobby_disconnect()
	-- reset the globals, we're disconnected	
	Join_completed = false
	Connected = false
	
	-- Flag start button for not being enabled
	Lobby_data[START_INDEX].label = "COOP_LOBBY_START_GAME"
	
	-- Update the imagery
	game_lobby_set_screen_layout()
	
	-- Update the spinner to show "Left" text
	local values = { [0] = Sr4_make_label(game_lobby_get_remote_player_name()), }
	local tag = vint_insert_values_in_string("COOP_LOBBY_LEFT", values)
	game_lobby_show_spinner(false, tag)
	
	-- Spawn a thread to reset the text to "waiting for player" after 5 seconds
	thread_new("game_lobby_reset_waiting")
	
	-- Update the invite button
	if game_is_syslink() == false then 		
		if game_get_platform() == "NX64" or game_get_sub_platform() == "PCGP" then
			Lobby_data[1].disabled = true
		else
			Lobby_data[1] = Invite_button
		end
	end
	
	-- We're always ready when we're the only bros
	--game_lobby_update_local_ready(true)
	
	-- Redraw the list with the updated button
	if Data == Lobby_data then
		local selection = Game_lobby_list:get_selection()
		Game_lobby_list:draw_items(Data, selection, LOBBY_LIST_WIDTH, LOBBY_LIST_MAX_ITEMS, LIST_FONT_SCALE, LOBBY_LIST_FORCE_SCALE, false)
		
		if Mouse_input_tracker ~= 0 then
			Game_lobby_list:add_mouse_inputs("game_lobby", Mouse_input_tracker)
			Mouse_input_tracker:subscribe(true)
		end
	end
	
	build_hint_bar()
end

------------------------------------------------
-- Set the waiting text back to "waiting"
--
function game_lobby_reset_waiting()
	delay(5)
	game_lobby_show_spinner(true, "COOP_LOBBY_WAITING")
end

-------------------------------------------------------------------------------
--
-- MENU SETUP / INITIALIZATION
--
-------------------------------------------------------------------------------
-- Sets whether or not the map / character stuff is shown, and updates the
--
function game_lobby_set_screen_layout()
	local coop_grp_h = vint_object_find("coop_grp")
	local whored_char_info_grp_h = vint_object_find("whored_char_info_grp")
	
	vint_set_property(whored_char_info_grp_h, "visible", false)
	vint_set_property(coop_grp_h, "visible", true)

	game_lobby_set_logo(false)
		
	-- Set bitmaps
	-- Saints bitmap...
	local saints_bmp_h = vint_object_find("saints_bmp")
	vint_set_property(saints_bmp_h, "image", "ui_main_menu_coop_team")

end

-- Create the main lobby list
--
function game_lobby_create_lobby()
	local coop_client = false

	if game_get_platform() == "NX64" or game_get_sub_platform() == "PCGP" then -- DSFL timb: remove COOP_MENU_PRIVATE option
		Privacy_button.options =  {"COOP_MENU_OPEN", "COOP_MENU_FRIENDS_ONLY"}
		Kick_button.disabled = true
	end

	if game_get_is_host() then
		-- Host Lobby
		if game_coop_get_starting_syslink() == true then 
			OPTIONS_INDEX 		= 1	-- No invite button in sys link
			START_INDEX 		= 2
			QUIT_INDEX 			= 3
		else 
			INVITE_INDEX 		= 1
			OPTIONS_INDEX		= 2
			START_INDEX 		= 3
			QUIT_INDEX			= 4
		end
	end

	-- Set all the menu buttons based on the indexes	
	if  game_get_platform() == "NX64" or game_get_sub_platform() == "PCGP" then --DSFL timb: remove invite
		Lobby_data[INVITE_INDEX]		= Kick_button
	else
		Lobby_data[INVITE_INDEX]		= Invite_button
	end
	Lobby_data[OPTIONS_INDEX]		= Cooptions_button
	Lobby_data[START_INDEX]			= Start_game_button
	Lobby_data[QUIT_INDEX]			= Quit_game_button

	if game_is_syslink() == false then
		if game_get_platform() ~= "NX64" and game_get_sub_platform() ~= "PCGP" then -- DSFL n.pfaff: remove privacy choice for matchmaking 
			Cooptions_data[#Cooptions_data + 1]	= Privacy_button
		end
	end
	Cooptions_data[#Cooptions_data + 1] 		= FF_button

	-- Items that weren't available overwrote -1, so set it back to nil	
	Lobby_data[UNAVAILABLE_INDEX]	= nil

	-- Get the defaults for these buttons
	Privacy_button.current_value = game_get_coop_join_type() + 1
	FF_button.current_value = game_get_coop_friendly_fire() + 1 -- the values reverse the options
end

---------------------------
-- Show the main lobby Menu
--
function game_lobby_show_main()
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
end

-------------------------------------------------------------------------------
--
-- SPINNER FUNCTIONALTIY
--
-------------------------------------------------------------------------------
-- Set "Waiting for player" text if we're in coop. 
--
function game_lobby_set_waiting_prompt()
	if game_coop_get_starting_coop() then
		if game_get_is_host() == true then
			game_lobby_show_spinner(true, "COOP_LOBBY_WAITING")
		else
			local values = { [0] = Sr4_make_label(game_lobby_get_remote_player_name()) }
			local tag = vint_insert_values_in_string("COOP_LOBBY_WAITING_FOR_HOST", values)
			game_lobby_show_spinner(false, tag)
		end
	else 
		game_lobby_hide_spinner()
	end
end

------------------------------------------------------------
-- Shows spinner
-- @param	show_spinner		spinner on or off
-- @param	text					text to appear next to spinner
--
function game_lobby_show_spinner(show_spinner, text)
	local spinner_h = vint_object_find("spinner_grp")
	local player_waiting_txt_h = vint_object_find("player_waiting_txt")
	local spinny_anim_h = vint_object_find("spinny_anim")
	if show_spinner then
		lua_play_anim(spinny_anim_h)
		vint_set_property(spinner_h, "visible", true)
	else
		vint_set_property(spinner_h, "visible", false)
	end
	
	if Data == Lobby_data then
		local last_option_selected = Game_lobby_list:get_selection()
		Game_lobby_list:draw_items(Data, last_option_selected, LOBBY_LIST_WIDTH, LOBBY_LIST_MAX_ITEMS, LIST_FONT_SCALE, LOBBY_LIST_FORCE_SCALE, false)
		
		if Mouse_input_tracker ~= 0 then
			Game_lobby_list:add_mouse_inputs("game_lobby", Mouse_input_tracker)
			Mouse_input_tracker:subscribe(true)
		end
	end

	if text ~= nil then
		--Set Text
		vint_set_property(player_waiting_txt_h, "visible", true)
		vint_set_property(player_waiting_txt_h, "text_tag", text)
	else
		vint_set_property(player_waiting_txt_h, "visible", false)		
	end
	
	--Align text to left if no spinner present
	if text ~= nil and show_spinner == false then
		vint_set_property(player_waiting_txt_h, "anchor", 0, -11)
	else
		vint_set_property(player_waiting_txt_h, "anchor", 50, -11)
	end
	
end

------------------------------------------------------------
-- Hides the spinner and waiting text
function game_lobby_hide_spinner()
	local spinner_h = vint_object_find("spinner")
	local player_waiting_txt_h = vint_object_find("player_waiting_txt")
	vint_set_property(spinner_h, "visible", false)
	vint_set_property(player_waiting_txt_h, "visible", false)
end

-------------------------------------------------------------------------------
-- Sets the style logo depending on what mode we are in
function game_lobby_set_logo()
	local whored_logo_grp_h = vint_object_find("whored_logo_grp")
	vint_set_property(whored_logo_grp_h, "visible", false)

	local game_logo_grp_h = vint_object_find("game_logo_grp")
	vint_set_property(game_logo_grp_h, "visible", true)
	local logo_bmp_h = vint_object_find("game_logo_bmp")
	vint_set_property(logo_bmp_h, "image", "ui_whored_logo_game")
end

-------------------------------------------------------------------------------
--
-- LOBBY FUNCTIONALITY
--
-------------------------------------------------------------------------------
-- Initiate a single player game
--
function game_lobby_start_single_player()
	game_lobby_coop_finished()
	game_UI_audio_play("UI_Main_Menu_Select")
end

------------------------------------------------------------------------
-- Dialog Confirmation Callback for start with a joining client
-- @param 	result				Yes / No to kick the joining coop player
-- @param	action				Make sure this was closed (should always be in SR3)
--
function game_lobby_sp_start_confim(result, action)
	if result == 0 then
		game_kick_coop_player(true)
		game_lobby_start_single_player()
	end
end

--------------------------------------------------------
-- Called from C when the countdown to start is complete
--
function game_lobby_countdown_game_start()
	game_lobby_coop_finished()
end

------------------------------------------------------
-- Respond to Start game button
-- Prompts to kick a joining coop player if necessary
--
function game_lobby_start_game()
	if Join_completed == false then
		if Connected == true then
			-- If a join hasn't been completed, but someone is joining, prompt to kick them
			dialog_box_confirmation("CONTROL_START_GAME", "COOP_SINGLE_PLAYER_KICK_MSG", "game_lobby_sp_start_confim", nil, nil, 1)
		else 
			-- If the no one is connected, continue on with a start
			game_lobby_start_single_player()
		end
	else 
		-- Join's complete
		game_lobby_coop_finished()
	end
end

------------------------------------------------------------------------
-- Dialog Confirmation Callback for quitting to main menu
-- @param 	result				Yes / No 
-- @param	action				Make sure this was closed (should always be in SR3)
--
function game_lobby_confirm_quit(result, action)
	if result == 0 then
		Input_tracker:subscribe(false)
		if Mouse_input_tracker ~= 0 then
			Game_lobby_list:add_mouse_inputs("game_lobby", Mouse_input_tracker)
			Mouse_input_tracker:subscribe(true)
		end
		pause_menu_quit_game_internal()
	end
end

---------------------------------------------
-- Confirm we want to return to the main menu
--
function game_lobby_quit()
	dialog_box_confirmation("PAUSE_MENU_QUIT_TITLE","QUIT_GAME_TEXT_FULL","game_lobby_confirm_quit", nil, nil, 1)
end

------------------------------------------
-- Called when a toggle option is changed
--
function game_lobby_change_option()
	local option_id = Game_lobby_list:get_id()
	
	if option_id == ID_PRIV then
		game_set_coop_join_type(Privacy_button.current_value - 1)
	elseif option_id == ID_FF then
		game_set_coop_friendly_fire(FF_button.current_value - 1)
	end

	local selection = Game_lobby_list:get_selection()
	Game_lobby_list:draw_items(Data, selection, LOBBY_LIST_WIDTH, LOBBY_LIST_MAX_ITEMS, LIST_FONT_SCALE, LOBBY_LIST_FORCE_SCALE, false)
	
	if Mouse_input_tracker ~= 0 then
		Game_lobby_list:add_mouse_inputs("game_lobby", Mouse_input_tracker)
		Mouse_input_tracker:subscribe(true)
	end
end

------------------------------------------------------------------------------
-- Update the map image from global data.
--
function game_lobby_update_map_display()
	
end

-------------------------------------------------------------------------------
-- Update the character image and name
--
-- @host_update	true if we are the host, false for client
-- @value			internal name of the character.
--
function game_lobby_update_char_display(host_update, value)
	local char_name_h
	local char_bmp_h
	if host_update == true then
		char_bmp_h = Host_char_bmp_h
	else 
		game_lobby_show_char(false, true)
		vint_set_property(Client_speak_bmp_h, "visible", false)
		char_bmp_h = Client_char_bmp_h
	end
	local char_img_name = Char_image_names[Character_button.options_data[value].internal_name]
	vint_set_property(char_bmp_h, "image", char_img_name)
end

-------------------------------------------------------------------------------
-- Shows or hides client or host images and text
--
-- @host_update	true if we are the host, false for client
-- @value			internal name of the character.
--
function game_lobby_show_char(host_update, is_visible)
	local bmp_h
	local info_grp_h 
	if host_update then
		bmp_h			= Host_char_bmp_h
		info_grp_h	= Host_info_grp_h
	else
		bmp_h			= Client_char_bmp_h
		info_grp_h	= Client_info_grp_h
	end
	vint_set_property(bmp_h, "visible", is_visible)
	vint_set_property(info_grp_h, "visible", is_visible)
end


function game_lobby_cancel_ready()
	game_lobby_update_local_ready(false)
	if game_get_is_host() then
		game_lobby_show_main()
	end
end

function game_lobby_start_dialog_canceled()
	Local_ready = false
	Start_game_button.on_select = game_lobby_start_game
end

------------------------------------------------
-- Update the ready display for the local player
-- and send the changed ready state to C
function game_lobby_update_local_ready(ready)
	game_lobby_update_ready_state(ready)
	Local_ready = ready
	
	if game_get_is_host() == false then
		Start_game_button.equipped = ready
		game_UI_audio_play("UI_Main_Menu_Select")
	end
	
	-- Swap the list and add cancel
	if Local_ready then
		if Remote_ready ~= true then
			-- Set spinner text to "Waiting for <player name>"
		end

		Start_game_button.on_select = game_lobby_cancel_ready

		if Mouse_input_tracker ~= 0 then
			Game_lobby_list:add_mouse_inputs("game_lobby", Mouse_input_tracker)
			Mouse_input_tracker:subscribe(true)
		end
	else
		Start_game_button.on_select = game_lobby_start_game
	end
	
	local selection = Game_lobby_list:get_selection()
	Game_lobby_list:draw_items(Lobby_data, selection, LOBBY_LIST_WIDTH, LOBBY_LIST_MAX_ITEMS, LIST_FONT_SCALE, LOBBY_LIST_FORCE_SCALE, false)
	
	if game_get_is_host() and game_coop_get_starting_coop() == false then
		game_lobby_hide_spinner(true)
	end
end

-----------------------------------------------------
-- Kick the client. Prompts with a dialog internally
--
function game_lobby_kick()
	game_coop_kick_player()
end

---------------------------------
-- Show the coop options menu
--
function game_lobby_coop_options()
	Data = Cooptions_data
	Game_lobby_list:draw_items(Data, nil, nil, nil, nil, nil, false)
	
	game_UI_audio_play("UI_Main_Menu_Select")
	
	local hint_data = {
		{CTRL_MENU_BUTTON_B, "MENU_BACK"},
	}
	Hint_bar:set_hints(hint_data)
	Hint_bar:set_visible(true)
	
	if Mouse_input_tracker ~= 0 then
		Game_lobby_list:add_mouse_inputs("game_lobby", Mouse_input_tracker)
		Mouse_input_tracker:subscribe(true)
	end
end

--------------------------------------------------
-- When the Friendly Fire option changes, update it
-- (Client only)
--
function game_lobby_update_ff(data_item_handle, event_name)
	if game_get_is_host() or Menu_has_shown == false then
		return
	end
	
	local ff_option = vint_dataitem_get(data_item_handle)
	FF_button.current_value = ff_option + 1

	-- Redraw the current menu
	local last_option_selected = Game_lobby_list:get_selection()
	Game_lobby_list:draw_items(Data, last_option_selected, LOBBY_LIST_WIDTH, nil, nil, nil, false)
	
	if Mouse_input_tracker ~= 0 then
		Game_lobby_list:add_mouse_inputs("game_lobby", Mouse_input_tracker)
		Mouse_input_tracker:subscribe(true)
	end
end

-------------------------------------------------------------------------------
--
-- INVITE FRIEND
--
-------------------------------------------------------------------------------
-- Spawn a thread to show the invite interface
-- (It may have to yield for the dataresponder, so use another thread
-- 
function game_lobby_show_invite()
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
end

------------------------------------------
-- Thread to get the friends list
--
function game_lobby_retrieve_invite()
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
end

---------------------------------------------
-- Populate the invite list
-- @param 	name				Name of the friend
--
--HVS_JPM[KING] 12/12/2014: added invite_flags from XBOX3 version to differentiate between friends online playing the game and ones just online
function game_lobby_invite_populate(name, id, invite_tag, invite_flags)
	if In_invite == true then	-- HVS_JRS 11/25/2014 only populate invite when In_invite == true
		Num_friends = Num_friends + 1
		Data[Num_friends] = { type = TYPE_BUTTON, label = Sr4_make_label(name, " (Epic)"), raw_label = name, on_select = game_lobby_invite_friend, on_alt_select = game_lobby_view_gamercard, id = (Num_friends - 1), invite_flags = invite_flags, invite_tag = invite_tag, channel = "epic", epic_index = (Num_friends - 1) }
	end
end

---------------------------------------
-- Show the selected friend's gamercard
--
function game_lobby_view_gamercard()
	game_show_coop_gamercard(Game_lobby_list:get_selection() - 1)
end

-------------------------------
-- Invite the selected friend
--
function game_lobby_invite_friend()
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
end

---------------------------------
--
-- Input handlers
--
---------------------------------
function game_lobby_button_a(event, acceleration)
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
end

function game_lobby_button_b(event, acceleration)
	if Back_callback ~= nil and Back_callback ~= -1 then
		game_UI_audio_play("UI_Main_Menu_Nav_Back")
		Back_callback()
	end
end

function game_lobby_button_x(event, acceleration)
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
end

function game_lobby_button_y()
	if Party_invite then
		game_send_party_invites()
	end
end

function game_lobby_button_start()
end

function game_lobby_nav_up(event, acceleration)
	-- Move highlight up
	Game_lobby_list:move_cursor(-1)
end

function game_lobby_nav_down(event, acceleration)
	-- Move highlight down
	Game_lobby_list:move_cursor(1)
end

function game_lobby_nav_left(event, acceleration)
	if Game_lobby_list:list_is_playing() == false then
		local current_index = Game_lobby_list:get_selection()
		if current_index < 0 then
			return
		end
		
		-- Move highlight left	
		Game_lobby_list:move_slider(-1)
		if Data[current_index].on_change ~= nil then
			Data[current_index].on_change()
		end
	end
end

function game_lobby_nav_right(event, acceleration)
	if Game_lobby_list:list_is_playing() == false then
		local current_index = Game_lobby_list:get_selection()
		if current_index < 0 then
			return
		end

		-- Move highlight right
		Game_lobby_list:move_slider(1)
		if Data[current_index].on_change ~= nil then
			Data[current_index].on_change()
		end
	end
end

-- Mouse inputs
function game_lobby_mouse_click(event, target_handle, mouse_x, mouse_y)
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
end

function game_lobby_mouse_move(event, target_handle)
	if Game_lobby_list:list_is_playing() == false then
		Hint_bar:set_highlight(0)
		
		local hint_index = Hint_bar:get_hint_index(target_handle)
		if hint_index ~= 0 then
			Hint_bar:set_highlight(hint_index)
		end
		
		local new_index = Game_lobby_list:get_button_index(target_handle)
		if new_index ~= 0 then
			Game_lobby_list:set_selection(new_index)
			Game_lobby_list:move_cursor(0, true)
		end
	end
end

function game_lobby_mouse_scroll(event, target_handle, mouse_x, mouse_y, scroll_lines)
	if scroll_lines ~= 0 then
		if Game_lobby_list:get_scroll_region_handle() == target_handle then
			Game_lobby_list:scroll_list(scroll_lines * -1)
			Game_lobby_list:update_mouse_inputs("game_lobby", Mouse_input_tracker)
		end
	end
end

function game_lobby_mouse_drag(event, target_handle, mouse_x, mouse_y)
	local scrollbar = Game_lobby_list.scrollbar
	if Game_lobby_list.scrollbar.tab_grp.handle == target_handle then
		
		local max_items = Game_lobby_list.num_buttons - (Game_lobby_list.max_buttons - 1)
		
		local new_start_index = scrollbar:drag_scrolltab(mouse_y, max_items)
		
		Game_lobby_list:scroll_list(0, new_start_index)
	end
end

function game_lobby_mouse_drag_release(event, target_handle, mouse_x, mouse_y)
end

-- List data
-------------------------------------------------------------------------------
Invite_button 		= { 	type = TYPE_BUTTON, label = "COOP_MENU_INVITE", on_select = game_lobby_show_invite, set_back_callback = game_lobby_show_main 		}
Kick_button 		= { 	type = TYPE_BUTTON, label = "CONTROL_KICK_PLAYER", on_select = game_lobby_kick 																	}
Cooptions_button	= {	type = TYPE_BUTTON, label = "COOP_OPTIONS", on_select = game_lobby_coop_options, set_back_callback = game_lobby_show_main 			}
Start_game_button	= { 	type = TYPE_BUTTON, label = "COOP_LOBBY_START_GAME", on_select = game_lobby_start_game 														}
Quit_game_button	= {	type = TYPE_BUTTON, label = "COOP_LOBBY_QUIT", on_select = game_lobby_quit,																		}
-- Coop options, Cooptions.
Privacy_button		= { 	type = TYPE_TOGGLE,	label = "COOP_MENU_PRIVACY", on_change = game_lobby_change_option, id = ID_PRIV,
								options = {"COOP_MENU_OPEN", "COOP_MENU_FRIENDS_ONLY", "COOP_MENU_PRIVATE"}, current_value = 1 												}
FF_button 			= { 	type = TYPE_TOGGLE, label = "COOP_MENU_FRIENDLY_FIRE", on_change = game_lobby_change_option, id = ID_FF,
								options = {"COOP_MENU_FULL_DAMAGE", "COOP_MENU_LIGHT_DAMAGE", "MENU_NONE"},	current_value = 1 											}

function game_lobby_filter_apply(f)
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
	if not Sr4_filter_has_both() then
		return
	end
	game_lobby_filter_apply("steam")
end

function game_lobby_filter_epic(event, acceleration)
	if In_invite ~= true then
		return
	end
	if not Sr4_filter_has_both() then
		return
	end
	game_lobby_filter_apply("epic")
end


function game_lobby_search_poll()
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
end

-- Deferred next-tick relayout for the lobby screen after a live language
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
	Sr4_state = { pending_join_kind = "", pending_join_tag = "", coop_channel = "", invite_channel = "", list_filter = "all", coop_menu_open = false, coop_last_sel = 1, invite_search_thread = -1, invite_search_active = false, lobby_search_thread = -1, lobby_search_active = false, fix_lang_page = false, fix_last_sel = 1, coop_active = false, invite_active = false, lobby_active = false, coop_top_active = false, fix_active = false, loc_epoch = nil }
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
-- F1 ALL / F2 STEAM / F3 EPIC only on the common lists when both backends
-- are available (allow_filter == true). Third tuple element is the PC keycap
-- text drawn by Vdo_hint_button:pc_set_key_text.
function Sr4_invite_hint_data(allow_filter)
	Sr4_apply_colors()
	local hint_data = {
		{CTRL_MENU_BUTTON_B, "MENU_BACK"},
	}
	if allow_filter == true and Sr4_filter_has_both() then
		hint_data[#hint_data + 1] = {CTRL_BUTTON_X, Sr4_trl("ALL", "УСІ"), "F1"}
		hint_data[#hint_data + 1] = {CTRL_BUTTON_Y, Sr4_trl("STEAM", "STEAM"), "F2"}
		hint_data[#hint_data + 1] = {CTRL_BUTTON_LB, Sr4_trl("EPIC", "EPIC"), "F3"}
	end
	return hint_data
end

-- Compact co-op pause layout: header (130,64), list (100,121) so 10 rows fit
-- above the bottom info line. Invite screens return to these anchors when the co-op
-- screen is the pause-menu one currently open underneath.
function Sr4_coop_back_y()
	if Sr4_state.coop_menu_open == true then
		return 121
	end
	return 267
end

function Sr4_coop_back_header_y()
	if Sr4_state.coop_menu_open == true then
		return 64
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

-- Friend list filter for the merged lists (Join list + lobby invite sub-view):
-- "all" = Steam + Epic, "steam" = Steam only, "epic" = Epic only.
-- Separate Steam/Epic invite screens ignore the filter (never cross-list).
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
	if not Sr4_filter_has_both() then
		f = "all"
	end
	Sr4_state.list_filter = f
	return f
end

function Sr4_filter_cycle()
	local f = Sr4_filter_state()
	if not Sr4_filter_has_both() then
		Sr4_state.list_filter = "all"
		return "all"
	end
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
	return Sr4_trl("Steam is not available. Start Steam and launch the game through Steam, or set mode=eos in sr4fix.ini to play through Epic Online Services.",
		"Steam недоступний. Запустіть Steam і гру через Steam або встановіть mode=eos у sr4fix.ini, щоб грати через Epic Online Services.")
end

function Sr4_notice_epic_unavailable()
	return Sr4_trl("Epic Online Services is disabled while sr4fix.ini uses mode=steam. To play with Epic Games friends or cross-play, set mode=eos in sr4fix.ini and restart the game.",
		"Epic Online Services вимкнено, поки sr4fix.ini діє mode=steam. Щоб грати з друзями з Epic чи в крос-плеї, встановіть mode=eos у sr4fix.ini і перезапустіть гру.")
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
	if list_kind == "join" or list_kind == "merged" then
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
	if list_kind == "join" or list_kind == "merged" then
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
