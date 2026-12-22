local PM_MENU_DISPLAY_CAL_OPTIONS		= 3

local BRIGHTNESS_BASE_TINT					= 0.11

if game_get_platform() == "NX64" then
	BRIGHTNESS_BASE_TINT = 0.1
end

local BRIGHTNESS_GAME_VALUE_MIN			= 0.5
local BRIGHTNESS_GAME_VALUE_MAX			= 1.5

--local HINT_BAR_Y_MAIN = 611
--local HINT_BAR_Y_PAUSE = 652
local Screen_width = 840

local Data = {}

local Anims = {}

local Input_tracker
local Mouse_input_tracker

--local Hint_bar

local Display_doc
Display_list  = -1
local Texticles = {}

local Tween_done = true

local GAMMA_ID									= 1
local BRIGHTNESS_ID							= 2
local GAMMA_OPTION = {
	type = TYPE_SLIDER,
	label = "MENU_OPTIONS_GAMMA",
	min = 0,
	max = 100,
	step = 10,
	current_value = 100,
	id = GAMMA_ID,
	option_index = 1
}
local BRIGHTNESS_OPTION = {
	type = TYPE_SLIDER,
	label = "MENU_DISPLAY_BRIGHTNESS",
	min = 0,
	max = 100,
	step = 5,
	current_value = 100,
	id = BRIGHTNESS_ID,
	option_index = 2
}

function pause_options_display_cal_init()
	Display_doc = vint_document_find("pause_options_display_cal")
	
	if vint_is_std_res() then
		Screen_width = 750
	else
		Screen_width = 840
	end
	
	-- Subscribe to the button presses we need
	Input_tracker = Vdo_input_tracker:new()
	Input_tracker:add_input("select", "options_display_cal_button_a", 60)
	Input_tracker:add_input("back", "options_display_cal_button_b", 60)
	if not Start_game_after_display and Join_friend_after_display == -1 then
		Input_tracker:add_input("alt_select", "options_display_cal_button_x", 60)
	end
	Input_tracker:add_input("pause", "options_display_cal_button_start", 60)
	Input_tracker:add_input("nav_up", "options_display_cal_nav_up", 60)
	Input_tracker:add_input("nav_down", "options_display_cal_nav_down", 60)
	Input_tracker:add_input("nav_left", "options_display_cal_nav_left", 60)
	Input_tracker:add_input("nav_right", "options_display_cal_nav_right", 60)
	Input_tracker:subscribe(false)

	local hint_data
	if Start_game_after_display or Join_friend_after_display ~= -1 then
		hint_data = {
			{CTRL_MENU_BUTTON_B, "MENU_BACK"},
			{CTRL_MENU_BUTTON_A, "MAINMENU_CONTINUE"},
		}
	else
		hint_data = {
			{CTRL_MENU_BUTTON_B, "MENU_BACK"},
			{CTRL_BUTTON_X, "MENU_RESTORE_DEFAULTS"},
		}
	end
	Menu_hint_bar:set_hints(hint_data)
	--Hint_bar = Vdo_hint_bar:new("hint_bar", 0, Display_doc)
	--Hint_bar:set_hints(hint_data) 	
	
	--Initialize Header
	local ctrl_header_obj = Vdo_pause_header:new("display_header", 0, Display_doc)
	ctrl_header_obj:set_text("MENU_DISPLAY_MONITOR_ADJUSTMENT",Screen_width)

	Display_list = Vdo_mega_list:new("list", 0, Display_doc, "pause_options_display_cal.lua", "Display_list")
--	Display_list:set_input_tracker(Input_tracker)
	Display_list:set_highlight_color(COLOR_STORE_REWARDS_PRIMARY, COLOR_STORE_REWARDS_SECONDARY)
	
	--Get the selection option from when the menu was last loaded
	local last_option_selected = menu_common_stack_get_index()
	
	vint_dataresponder_request("pause_menu_options", "options_display_cal_populate", 0, PM_MENU_DISPLAY_CAL_OPTIONS)	
	
	local screen_anchor_x = 0
	
	if vint_is_std_res() then
		screen_anchor_x = 0
	else
		screen_anchor_x = 0
	end
	
	--adjust hint bar to match other screens
	--[[local hint_bar_x, hint_bar_y = Hint_bar:get_anchor()
	if In_pause_menu then
		Hint_bar:set_anchor(hint_bar_x,HINT_BAR_Y_PAUSE)
	else
		Hint_bar:set_anchor(hint_bar_x,HINT_BAR_Y_MAIN)
	end]]--
	
	local screen_grp_h = vint_object_find("screen_grp", 0, Display_doc)
	vint_set_property(screen_grp_h,"anchor",screen_anchor_x,0)
	
	local anim_in_h = vint_object_find("back_in_anim", 0, Display_doc)
	lua_play_anim(anim_in_h, 0, Display_doc)
	
	--Store some locals to the pause menu common for screen processing.
	menu_common_set_list_style(List, Header_obj, 700)
	menu_common_set_screen_data(List, Header_obj, Input_tracker, Screen_back_out_anim, Screen_slide_out_anim)
	
	Display_list:draw_items(Data, last_option_selected, Screen_width, 5, LIST_FONT_SCALE, nil, false)
	
	game_peg_load_with_cb("options_display_show_images", 1, "ui_bms_video_calibrate")
	
	options_display_set_display_type()
	
	List:set_visible(false)
	Header_obj:set_visible(false)
	--Menu_hint_bar:set_visible(false)
	
	-- Add mouse inputs for the PC
	if game_get_platform() == "PC" then
		Menu_hint_bar:set_highlight(0)
		--Hint_bar:set_highlight(0)
		
		Mouse_input_tracker = Vdo_input_tracker:new()
		Display_list:add_mouse_inputs("pause_options_display_cal", Mouse_input_tracker)
		Menu_hint_bar:add_mouse_inputs("pause_options_display_cal", Mouse_input_tracker)
		--Hint_bar:add_mouse_inputs("pause_options_display_cal", Mouse_input_tracker)
		Mouse_input_tracker:subscribe(true)
		
		--menu_common_set_mouse_tracker(Mouse_input_tracker)
	end
end

function pause_options_display_cal_cleanup()
	-- Nuke all button subscriptions
	Input_tracker:subscribe(false)
	if Mouse_input_tracker ~= nil then
		Mouse_input_tracker:subscribe(false)
	end
	List:enable_toggle_input(false)
	game_peg_unload("ui_bms_video_calibrate")
	
	Start_game_after_display = false
	
	--Menu_hint_bar:set_visible(true)
	
end

function options_display_cal_populate(gamma, brightness)

	GAMMA_OPTION.current_value = floor(gamma * 100)
	
	-- special conversion for brightness	
	brightness = (brightness - BRIGHTNESS_GAME_VALUE_MIN) / (BRIGHTNESS_GAME_VALUE_MAX - BRIGHTNESS_GAME_VALUE_MIN)
	if brightness < 0 then
		brightness = 0
	end
	if brightness > 1 then
		brightness = 1
	end
	
	BRIGHTNESS_OPTION.current_value = floor(brightness * 100)
	
	Data = {}
	if not Start_game_after_display and Join_friend_after_display == -1 and game_get_platform() ~= "PC" and game_get_platform() ~= "NX64" then
		Data[#Data + 1] = GAMMA_OPTION
	end
	Data[#Data + 1] = BRIGHTNESS_OPTION
end

function options_display_cal_nav_up(event, acceleration)
	-- Move highlight up
	if Start_game_after_display == false and Join_friend_after_display == -1 then
		Display_list:move_cursor(-1)
		options_display_set_display_type()
	end
end

function options_display_cal_nav_down(event, acceleration)
	-- Move highlight down
	if Start_game_after_display == false and Join_friend_after_display == -1 then
		Display_list:move_cursor(1)
		options_display_set_display_type()
	end
end

function options_display_cal_nav_left(event, acceleration)
	if Display_list:list_is_playing() == false then
		-- Move highlight left
		Display_list:move_slider(-1)
		options_display_cal_update_option_value()
	end
end

function options_display_cal_nav_right(event, acceleration)
	if Display_list:list_is_playing() == false then
		-- Move highlight right
		Display_list:move_slider(1)
		options_display_cal_update_option_value()
	end
end

function options_display_cal_button_a(event, acceleration)
	if Display_list:list_is_playing() == false then
		if Start_game_after_display then
			game_UI_audio_play("UI_Main_Menu_Select")
			-- save the gamma
			pause_menu_accept_options()
			options_display_cal_lock_input(true)
			main_menu_new_game()
			return
		end
		
		if Join_friend_after_display ~= -1 then
			game_UI_audio_play("UI_Main_Menu_Select")
			-- save the gamma
			pause_menu_accept_options()
			if game_get_platform() == "XBOX3" or (game_get_sub_platform() == "PCGP") then -- HVS_ASL[PRINCE] 05-27-2014: Don't lock the input on the Xbox One since we are using the shell UI and have no idea what the user actually does.

			else
				options_display_cal_lock_input(true)
			end
			if Sr4_state.pending_join_kind == "steam" then
				local pending_join_tag = Sr4_state.pending_join_tag
				Sr4_state.pending_join_kind = ""
				Sr4_state.pending_join_tag = ""
				Sr4_join_steam_friend(pending_join_tag)
			elseif Sr4_state.pending_join_kind == "epic" then
				local pending_join_epic_id = Sr4_state.pending_join_tag
				Sr4_state.pending_join_kind = ""
				Sr4_state.pending_join_tag = ""
				Sr4_join_epic_friend(pending_join_epic_id)
			else
				Sr4_state.pending_join_kind = ""
				Sr4_state.pending_join_tag = ""
				game_main_menu_join_friend_in_progress(Join_friend_after_display);
			end
			return
		end
	end
end

function options_display_cal_button_b(event, acceleration)
	if Tween_done == true then

		--pass off the input to the list
		Display_list:button_b()
		-- save the gamma
		pause_menu_accept_options()	
		
		Input_tracker:subscribe(false)
		if Mouse_input_tracker ~= nil then
			Mouse_input_tracker:subscribe(false)
		end
		
		local anim_out_h = vint_object_find("slide_out_anim", 0, Display_doc)
		lua_play_anim(anim_out_h, 0, Display_doc)
		--Remove current menu from the stack
		menu_common_stack_remove()
		if Join_friend_after_display ~= -1 then
			Sr4_state.pending_join_kind = ""
			Sr4_state.pending_join_tag = ""
			menu_common_transition_pop(2)
		else
			menu_common_transition_pop(1)
		end
		
	end
end

function options_display_cal_button_x(event, acceleration)
	dialog_box_confirmation("OPTIONS_MENU_DEFAULTS_TITLE", "OPTIONS_MENU_DEFAULTS_DESC", "options_display_cal_revert", true, true,1)
end

function options_display_cal_revert(result, action)
	if result == 0 then
		pause_menu_restore_defaults(PM_MENU_DISPLAY_CAL_OPTIONS)
		vint_dataresponder_request("pause_menu_options", "options_display_cal_populate", 0, PM_MENU_DISPLAY_CAL_OPTIONS)
		local current_idx = 	Display_list:get_selection()
		
		Display_list:draw_items(Data, current_idx, Screen_width, 5, LIST_FONT_SCALE, nil, false)
		
		update_brightness()
	end
end

function options_display_cal_update_option_value()
	local current_id = Display_list:get_id()
	local menu_item = Display_list:get_data_from_id(current_id)
	
	local bool_val = true
	if menu_item.current_value == 1 then
		bool_val = false
	end
	
	-- Convert the value to [0.0 - 1.0]
	local converted_float = menu_item.current_value
	if converted_float ~= 0 then
		converted_float = menu_item.current_value / 100
	end
	
	-- special conversion for brightness, also need to tint the box
	if current_id == BRIGHTNESS_ID then
		local brightness_img_h = vint_object_find("brightness_image",0,Display_doc)
		local new_tint = BRIGHTNESS_BASE_TINT * converted_float
		vint_set_property(brightness_img_h,"tint", new_tint, new_tint, new_tint)					
	
		-- convert to value used by game
		converted_float = ((BRIGHTNESS_GAME_VALUE_MAX - BRIGHTNESS_GAME_VALUE_MIN) * converted_float) + BRIGHTNESS_GAME_VALUE_MIN
	end
	
	pause_menu_update_option(PM_MENU_DISPLAY_CAL_OPTIONS, menu_item.option_index, bool_val, converted_float)
end

function update_brightness()

	-- Convert the value to [0.0 - 1.0]
	local brightness_item = Display_list:get_data_from_id(BRIGHTNESS_ID)
	local converted_float = brightness_item.current_value
	if converted_float ~= 0 then
		converted_float = converted_float / 100
	end

	local brightness_img_h = vint_object_find("brightness_image",0,Display_doc)
	local new_tint = BRIGHTNESS_BASE_TINT * converted_float
	vint_set_property(brightness_img_h,"tint", new_tint, new_tint, new_tint)

end

function options_display_cal_button_start(event, acceleration)
	if In_pause_menu and Tween_done == true then
		-- we still want to save the options?
		pause_menu_accept_options()
		
		local screen_grp_h = vint_object_find("screen_grp", 0, Display_doc)
		local screen_x,screen_y = vint_get_property(screen_grp_h, "anchor")
	
		local screen_out_anim_h = vint_object_find("screen_out_anim", 0, Display_doc)
		lua_play_anim(screen_out_anim_h, 0, Display_doc)
		
		menu_common_set_screen_data(List, Header_obj, Input_tracker, Screen_back_out_anim, Screen_out_anim, pause_menu_top_anim_in_done)

		bg_saints_slide_out()
		-- stack is part of common, which is getting popped, so we don't update it.
		menu_common_transition_pop(5)	-- options_display_cal, options_display, options_menu, pause_menu_top, menu_common
	end
end

function options_display_show_images()
	local image = vint_object_find("image_1")
	vint_set_property(image,"visible",true)
	image = vint_object_find("image_2")
	vint_set_property(image,"visible",true)
end

function options_display_set_display_type()
	local curr_id = Display_list:get_id()
	local brightness_grp_h = vint_object_find("brightness_grp",0,Display_doc)
	local image_grp_h = vint_object_find("image_grp",0,Display_doc)
	local text_h = vint_object_find("brightness_text",0,Display_doc)
	if curr_id == GAMMA_ID then
		vint_set_property(brightness_grp_h,"visible",false)
		vint_set_property(image_grp_h,"visible",true)
		if Start_game_after_display or Join_friend_after_display ~= -1 then
			vint_set_property(text_h,"text_tag","MENU_DISPLAY_CALIBRATION_DESCRIPTION_ONE_TIME")
		else
			vint_set_property(text_h,"text_tag","MENU_DISPLAY_CALIBRATION_DESCRIPTION")
		end
	else
		vint_set_property(brightness_grp_h,"visible",true)
		vint_set_property(image_grp_h,"visible",false)
		if Start_game_after_display or Join_friend_after_display ~= -1 then
			vint_set_property(text_h,"text_tag","MENU_BRIGHTNESS_CALIBRATION_DESCRIPTION_ONE_TIME")
		else
			vint_set_property(text_h,"text_tag","MENU_BRIGHTNESS_CALIBRATION_DESCRIPTION")
		end
		
		-- Convert the value to [0.0 - 1.0]
		local converted_float = Display_list:get_data_from_id(BRIGHTNESS_ID).current_value
		if converted_float ~= 0 then
			converted_float = Display_list:get_data_from_id(BRIGHTNESS_ID).current_value / 100
		end
		
		local brightness_img_h = vint_object_find("brightness_image",0,Display_doc)
		local new_tint = BRIGHTNESS_BASE_TINT * converted_float
		vint_set_property(brightness_img_h,"tint", new_tint, new_tint, new_tint)				
	end
end

-- Mouse inputs
function pause_options_display_cal_mouse_click(event, target_handle, mouse_x, mouse_y)
	if Display_list:list_is_playing() == false then
		local hint_index = Menu_hint_bar:get_hint_index(target_handle)
		--local hint_index = Hint_bar:get_hint_index(target_handle)
		if hint_index == 1 then
			options_display_cal_button_b()
		end
		
		if hint_index == 2 then
			if Start_game_after_display or Join_friend_after_display ~= -1 then
				options_display_cal_button_a()
			else
				options_display_cal_button_x()
			end
		end
		
		local new_index = Display_list:get_button_index(target_handle)
		--[[if new_index ~= 0 then
			Display_list:set_selection(new_index)
			options_display_cal_button_a()
		end]]
		
		if Display_list:is_left_arrow(target_handle) then
			Display_list:move_slider(-1)
			options_display_cal_update_option_value()
		elseif Display_list:is_right_arrow(target_handle) then
			Display_list:move_slider(1)
			options_display_cal_update_option_value()
		end
		if Display_list:is_slider(target_handle) then
			Display_list:move_slider(0, mouse_x)
			options_display_cal_update_option_value()
		end
	end
end

function pause_options_display_cal_mouse_move(event, target_handle)
	if Display_list:list_is_playing() == false then
		Menu_hint_bar:set_highlight(0)
		--Hint_bar:set_highlight(0)
		
		local hint_index = Menu_hint_bar:get_hint_index(target_handle)
		if hint_index ~= 0 then
			Menu_hint_bar:set_highlight(hint_index)
		end
		
		--local hint_index = Hint_bar:get_hint_index(target_handle)
		--[[if hint_index ~= 0 then
			Hint_bar:set_highlight(hint_index)
		end]]
		
		local new_index = Display_list:get_button_index(target_handle)
		if new_index ~= 0 then
			Display_list:set_selection(new_index)
			Display_list:move_cursor(0, true)
			options_display_set_display_type()
		end
	end
end

function pause_options_display_cal_mouse_drag(event, target_handle, mouse_x, mouse_y)
	if Display_list:list_is_playing() == false then
		if Display_list:is_slider(target_handle) then
			Display_list:move_slider(0, mouse_x)
			options_display_cal_update_option_value()
		end
	end
end

function pause_options_display_cal_mouse_drag_release(event, target_handle, mouse_x, mouse_y)
end

function options_display_cal_lock_input(locked)
		-- Nuke all button subscriptions
	Input_tracker:subscribe(not locked)
	if Mouse_input_tracker ~= nil then
		Mouse_input_tracker:subscribe(not locked)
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
