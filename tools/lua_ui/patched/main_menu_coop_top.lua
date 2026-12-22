local XBOX_LIVE_INDEX		= 1
local SYSTEM_LINK_INDEX		= 2
local COOP_OPTIONS_INDEX	= 3

local ID_XBOX_LIVE			= 1
local ID_SYSTEM_LINK			= 2
local	ID_COOP_OPTIONS		= 4
local ID_LDN				= 3 -- DSDL timb: added LDN coop button
local ID_EOS_LINK           = 5 -- DSFL p.wuttke: added Epic link/unlink button
local ID_EPIC_ONLINE        = 6 -- SR4 Fix: Epic Online Services entry

local Xbox_live_button = {
	type = TYPE_BUTTON,
	label = "STEAM ONLINE",
	id = ID_XBOX_LIVE,
}

local Epic_online_button = {
	type = TYPE_BUTTON,
	label = "EPIC ONLINE",
	id = ID_EPIC_ONLINE,
}

local System_link_button = {
	type = TYPE_BUTTON,
	label = "MULTI_GAMETYPE_1",
	id = ID_SYSTEM_LINK,
}

local Coop_options_button = {
	type = TYPE_BUTTON,
	label = "COOP_OPTIONS",
	id = ID_COOP_OPTIONS,
}

local Ldn_button = {  -- DSDL timb: added LDN coop button
	type = TYPE_BUTTON,
	label = "MULTI_GAMETYPE_LDN",
	id = ID_LDN,
}

-- BEGIN DSFL p.wuttke: DSFL p.wuttke: added Epic link/unlink button
local Epic_link_button = {
	type = TYPE_BUTTON,
	label = "MULTI_EOS_LINK_ACCOUNT",
	id = ID_EOS_LINK
}

local Epic_unlink_button = {
	type = TYPE_BUTTON,
	label = "MULTI_EOS_UNLINK_ACCOUNT",
	id = ID_EOS_LINK
}
-- END DSFL

local Data = { }
local Input_tracker
local Mouse_input_tracker

local Screen_width
if vint_is_std_res() then
	Screen_width = 750
else
	Screen_width = 840
end

local Tween_done = true
local Online_check_thread = -1
--------------------------------------------------------------------------- 
-- Initialize Pause Options Menu.
---------------------------------------------------------------------------
function main_menu_coop_top_init()
	Sr4_state.coop_top_active = true
	Sr4_loc_sync_epoch()
	-- Subscribe to the button presses we need
	
	Input_tracker = Vdo_input_tracker:new()
	Input_tracker:add_input("select", "main_menu_coop_top_button_a", 50)
	Input_tracker:add_input("back", "main_menu_coop_top_button_b", 50)
	Input_tracker:add_input("nav_up", "main_menu_coop_top_nav", 50)
	Input_tracker:add_input("nav_down", "main_menu_coop_top_nav", 50)
	Input_tracker:add_input("nav_left", "main_menu_coop_top_nav", 50)
	Input_tracker:add_input("nav_right", "main_menu_coop_top_nav", 50)
	Input_tracker:subscribe(false)

	main_menu_coop_top_set_menu()
	
	--Setup Button Hints
	local hint_data = {
		{CTRL_MENU_BUTTON_B, "MENU_BACK"},
	}
	Menu_hint_bar:set_hints(hint_data)  
	
	--Get the selection option from when the menu was last loaded
	local last_option_selected = menu_common_stack_get_index()
	
	List:draw_items(Data, last_option_selected, Screen_width)
	
	--Store some locals to the pause menu common for screen processing.
	menu_common_set_list_style(List, Header_obj, Screen_width)
	menu_common_set_screen_data(List, Header_obj, Input_tracker, Screen_back_out_anim, Screen_out_anim)
	
	if First_time then
		Screen_in_anim:play(0)
		bg_saints_slide_in(Screen_width)
	
		First_time = false
	end
			
	-- Add mouse inputs for the PC
	if game_get_platform() == "PC" then
		Menu_hint_bar:set_highlight(0)
		
		Mouse_input_tracker = Vdo_input_tracker:new()
		List:add_mouse_inputs("main_menu_coop_top", Mouse_input_tracker)
		Menu_hint_bar:add_mouse_inputs("main_menu_coop_top", Mouse_input_tracker)
		Mouse_input_tracker:subscribe(true)
		
		--menu_common_set_mouse_tracker(Mouse_input_tracker)
	end

    -- BEGIN DSFL p.wuttke: Added hints to "online" and "link account" options.
	if game_get_platform() == "PC" then
		List.on_move_cursor = main_menu_coop_top_update_tooltip
		main_menu_coop_top_update_tooltip()
	end
    -- END DSFL
end

function main_menu_coop_top_cleanup()
	Sr4_state.coop_top_active = false
	if Online_check_thread ~= -1 then
		thread_kill(Online_check_thread)
	end
	-- Nuke all button subscriptions
	Input_tracker:subscribe(false)
	if Mouse_input_tracker ~= nil then
		Mouse_input_tracker:subscribe(false)
	end
	List:enable_toggle_input(false)

    -- BEGIN DSFL p.wuttke: Added hints to "online" and "link account" options.
	if game_get_platform() == "PC" then
		List.on_move_cursor = nil

		local logged_in_text_h = vint_object_find("logged_in_text", 0, Main_menu_common_doc_h)
		vint_set_property(logged_in_text_h, "visible", false)
	end
    -- END DSFL
end

-- BEGIN DSFL p.wuttke: Added hints to "online" and "link account" options.
function main_menu_coop_top_update_tooltip()
	local HINT_TEXT_WIDTH = 830
	local current_id = List:get_id()
	local logged_in_text_h = vint_object_find("logged_in_text", 0, Main_menu_common_doc_h)
	
	vint_set_property(logged_in_text_h, "word_wrap", true)
	vint_set_property(logged_in_text_h, "wrap_width", HINT_TEXT_WIDTH)

	if current_id == ID_XBOX_LIVE then
		vint_set_property(logged_in_text_h, "visible", true)
		if Sr4_is_steam_mode() then
			vint_set_property(logged_in_text_h, "text_tag", Sr4_trl("Steam friends list (Steam native mode).", "Список друзів Steam (рідний режим Steam)."))
		elseif Sr4_steam_available() then
			vint_set_property(logged_in_text_h, "text_tag", Sr4_trl("Steam friends list (cross-play with Epic friends is available).", "Список друзів Steam (доступний крос-плей із друзями Epic)."))
		else
			vint_set_property(logged_in_text_h, "text_tag", Sr4_notice_steam_unavailable())
		end
	elseif current_id == ID_EPIC_ONLINE then
		vint_set_property(logged_in_text_h, "visible", true)
		if Sr4_is_steam_mode() then
			vint_set_property(logged_in_text_h, "text_tag", Sr4_notice_epic_unavailable())
		else
			vint_set_property(logged_in_text_h, "text_tag", Sr4_trl("Epic friends list (Epic Online Services, cross-play with Steam friends is available).", "Список друзів Epic (Epic Online Services, доступний крос-плей із друзями Steam)."))
		end
	elseif current_id == ID_EOS_LINK then
		vint_set_property(logged_in_text_h, "visible", true)
	
		if game_epic_get_version() == "STEAM" then
			vint_set_property(logged_in_text_h, "text_tag", "MAIN_MENU_COOP_EPIC_LINK_HINT_STEAM")
		else
			vint_set_property(logged_in_text_h, "text_tag", "MAIN_MENU_COOP_EPIC_LINK_HINT_GOG")
		end
	else
		vint_set_property(logged_in_text_h, "visible", false)
	end
end
-- END DSFL

function main_menu_coop_top_set_menu()
	local header_str
	Data = { } 
	
	--Get Platform specific data...
	header_str = "MAINMENU_COOP"
		
	if game_get_platform() == "PC" then
		-- SR4 Fix: separate Steam and Epic online entries; LAN stays on System Link below.
		Xbox_live_button.label = Sr4_trl("STEAM ONLINE", "STEAM ОНЛАЙН")
		Epic_online_button.label = Sr4_trl("EPIC ONLINE", "EPIC ОНЛАЙН")
		Data[#Data + 1] = Xbox_live_button			-- Steam friends list (ID_XBOX_LIVE = 1)
		Data[#Data + 1] = Epic_online_button		-- Epic friends list (ID_EPIC_ONLINE = 6)
	else
		Data[#Data + 1] = Xbox_live_button			--HVS_JRP[PRINCE] 4/28/2014 Changed from XBOX_LIVE_INDEX to "#Data + 1".
	end
	if game_get_platform() ~= "XBOX3" then		--HVS_JRP[PRINCE] 4/28/2014 Remove System Link on XB1.
		Data[#Data + 1] = System_link_button	--HVS_JRP[PRINCE] 4/28/2014 Changed from SYSTEM_LINK_INDEX to "#Data + 1".
	end

	-- Begin DSFL timb: add LDN button
	if game_get_platform() == "NX64" then
		Data[#Data + 1] = Ldn_button
		Data[#Data + 1] = Coop_options_button
	elseif (not Sr4_is_steam_mode()) and game_is_pc_epicstore() and game_epic_get_version() ~= "EPIC" then -- shown in EOS version, but only on Steam/GOG
		if game_epic_account_is_linked() then
			Data[#Data + 1] = Epic_unlink_button
		else
			Data[#Data + 1] = Epic_link_button
		end
		Data[#Data + 1] = Coop_options_button
	else
		Data[#Data + 1] = Coop_options_button --HVS_JRP[PRINCE] 4/28/2014 Changed from COOP_OPTIONS_INDEX to "#Data + 1".
	end
	-- End DSFL timb		
	
	--Initialize Header
	Header_obj:set_text(header_str, Screen_width)
end

function main_menu_coop_top_nav(event, acceleration)
	if Tween_done == true then
		if event == "nav_up" then
			-- Move highlight up
			List:move_cursor(-1)
		elseif event == "nav_down" then
			-- Move highlight down
			List:move_cursor(1)
		elseif event == "nav_left" then
			-- Move highlight left
			List:move_slider(-1)
		elseif event == "nav_right" then
			-- Move highlight right
			List:move_slider(1)
		end
	end
end

function mm_coop_top_check_live()
	main_menu_supress_profile_change(true)
	
	Input_tracker:subscribe(false)
	if game_get_platform() == "PC" then	
		Mouse_input_tracker:subscribe(false)
	end
	
	online_and_privilege_validator_begin(true, true, true, true, false)
	while Online_validator_result == ONLINE_VALIDATOR_IN_PROGRESS do
		thread_yield()
	end
	
	Input_tracker:subscribe(true)
	if game_get_platform() == "PC" then	
		Mouse_input_tracker:subscribe(true)
	end
	
	main_menu_supress_profile_change(false)
			
	List:highlight_show(true)
		
	if Online_validator_result ~= ONLINE_VALIDATOR_PASSED then
		return
	end
			
	main_menu_coop_top_dlc_check_live(true, false)
	Online_check_thread = -1
end

function mm_coop_top_check_lan()
	main_menu_supress_profile_change(true)
	
	Input_tracker:subscribe(false)
	if game_get_platform() == "PC" then	
		Mouse_input_tracker:subscribe(false)
	end
	
	online_and_privilege_validator_begin(true, false, false, false, false)
	while Online_validator_result == ONLINE_VALIDATOR_IN_PROGRESS do
		thread_yield()
	end
	
	Input_tracker:subscribe(true)
	if game_get_platform() == "PC" then	
		Mouse_input_tracker:subscribe(true)
	end
	
	main_menu_supress_profile_change(false)
			
	List:highlight_show(true)
		
	if Online_validator_result ~= ONLINE_VALIDATOR_PASSED then
		Input_tracker:subscribe(true)
		return
	end
	
	main_menu_coop_top_dlc_check_lan(true, false)
	Online_check_thread = -1
end

-- Begin DSDL timb: add LDN support
function mm_coop_top_check_ldn()			
	List:highlight_show(true)
			
	main_menu_coop_top_dlc_check_ldn(true, false)
	
	Online_check_thread = -1
end
-- End DSDL timb

function mm_coop_top_redeem_check()
	main_menu_supress_profile_change(true)
	
	Input_tracker:subscribe(false)
	if game_get_platform() == "PC" then	
		Mouse_input_tracker:subscribe(false)
	end
	
	online_and_privilege_validator_begin(true, true, true, false, false)
	while Online_validator_result == ONLINE_VALIDATOR_IN_PROGRESS do
		thread_yield()
	end
	
	Input_tracker:subscribe(true)
	if game_get_platform() == "PC" then	
		Mouse_input_tracker:subscribe(true)
	end
	
	main_menu_supress_profile_change(false)
	
	List:highlight_show(true)	
	if Online_validator_result ~= ONLINE_VALIDATOR_PASSED then
		return
	end
	main_menu_redeem_code()
	Input_tracker:subscribe(true)
	Online_check_thread = -1
end

function mm_coop_top_dlc_cb(result, action)
	if game_get_platform() == "PC" then
		if result == 0 then
			Enter_dlc_menu = true
			main_menu_coop_top_button_b()
		end
	else
		if result == 0 then
			Input_tracker:subscribe(false)
			Online_check_thread = thread_new("mm_coop_top_redeem_check") 
		elseif result == 1 then
			Enter_dlc_menu = true
			main_menu_coop_top_button_b()
		end
	end
end

function main_menu_coop_top_dlc_dialog()
	local options
	if game_get_platform() == "PC" then
		options = { [0] = "GO_DLC_STORE", [1] = "CONTROL_CANCEL" }
	else
		options = { [0] = "REDEEM_CODE", [1] = "GO_DLC_STORE", [2] = "CONTROL_CANCEL" }
	end
	dialog_box_open("DIALOG_COOP_DLC_TITLE", "DLC_COOP_DLC_MAIN_BODY", options, "mm_coop_top_dlc_cb", 
						0, DIALOG_PRIORITY_ACTION, false, nil, false, false)
end

function main_menu_coop_top_dlc_check_live(has_dlc, cancelled)
	--why do this?
	--Input_tracker:subscribe(true)
	if has_dlc then
		main_menu_check_open_nat()
		Main_menu_coop_is_xbox_live = true
		Main_menu_syslink_is_ldn = false -- DSFL timb: add LDN support
		main_menu_set_coop_menu_type(true)
		game_set_syslink_type(false) -- DSFL timb: add LDN support
		menu_common_stack_add(List:get_selection())
		menu_common_transition_push("main_menu_coop")
	elseif not cancelled then
		main_menu_coop_top_dlc_dialog()
	end
end

function main_menu_coop_top_dlc_check_lan(has_dlc, cancelled)
	if has_dlc then
		Main_menu_coop_is_xbox_live = false
		Main_menu_syslink_is_ldn = false -- DSFL timb: add LDN support
		main_menu_set_coop_menu_type(false)
		game_set_syslink_type(false) -- DSFL timb: add LDN support
		
		menu_common_stack_add(List:get_selection())
		menu_common_transition_push("main_menu_coop")
	elseif not cancelled then
		main_menu_coop_top_dlc_dialog()
	end
	--why do this?
	--Input_tracker:subscribe(true)
end

-- Begin DSFL timb: add LDN support
function main_menu_coop_top_dlc_check_ldn(has_dlc, cancelled)
	if has_dlc then
		Main_menu_coop_is_xbox_live = false
		Main_menu_syslink_is_ldn = true
		main_menu_set_coop_menu_type(false)
		game_set_syslink_type(true)
		
		menu_common_stack_add(List:get_selection())
		menu_common_transition_push("main_menu_coop")
	elseif not cancelled then
		main_menu_coop_top_dlc_dialog()
	end
	--why do this?
	--Input_tracker:subscribe(true)
end
-- End DSFL timb

function main_menu_coop_top_button_a(event, acceleration)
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
end

function main_menu_coop_top_button_b(event, acceleration)
	if Tween_done == true then
	
		--pass off the input to the list
		List:button_b()
		
		--Remove current menu from the stack
		menu_common_stack_remove()
		
		--Pop Screen off the list
		menu_common_transition_pop(1)
		
		First_time = true
		bg_saints_slide_out()
	end
end

function main_menu_coop_top_mouse_click(event, target_handle)
	local hint_index = Menu_hint_bar:get_hint_index(target_handle)
	if hint_index == 1 then
		main_menu_coop_top_button_b()
	end

	local new_index = List:get_button_index(target_handle)
	if new_index ~= 0 then
		List:set_selection(new_index)
		main_menu_coop_top_button_a()
	end
end

function main_menu_coop_top_mouse_move(event, target_handle)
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

function main_menu_coop_unlink_epic_dialog_cb(result, action)
	if result == 0 then -- Ok
		game_epic_unlink_account()
		main_menu_coop_top_button_b()
	else -- Cancel
		
	end
end

function main_menu_coop_unlink_epic_steam_dialog_cb(result, action)
	if result == 0 then -- OK
		game_epic_visit_account_connections()
	else -- Cancel

	end
end

function main_menu_coop_link_epic_cb(result)
	-- success, reload menu
	main_menu_coop_top_set_menu()
end

-- Deferred next-tick relayout for the co-op top menu (the screen behind the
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
