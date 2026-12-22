Menu_hint_bar = -1
Main_menu_coop_is_xbox_live = -1			-- bool to determine whether main_menu_coop is xbox live or system link...
Main_menu_syslink_is_ldn = -1				-- DSFL timb bool to determine whether main_menu_coop is LDN or LAN
Main_menu_common_doc_h = -1

Header_obj = -1
Header_mini_obj = -1
List = -1
Screen_mask = -1
Screen_slide_out_anim = -1
Screen_slide_in_anim = -1
Screen_in_anim = -1
Screen_out_anim = -1
Screen_back_in_anim = -1
Screen_back_out_anim = -1

SAVE_OPERATION_SAVE_GAME = 0
SAVE_OPERATION_LOAD_GAME = 1
Save_system_operation = SAVE_OPERATION_LOAD_GAME

COOP_INVITE_LIST			= 0
COOP_ONLINE_JOIN_LIST  	= 1
COOP_SYSLINK_JOIN_LIST 	= 2
Coop_connect_operation = COOP_ONLINE_JOIN_LIST

Enter_dlc_menu = false
Load_for_coop = false
In_pause_menu = false
Exit_after_closing = false
First_time = true
Save_message_displayed = false
Start_game_after_display = false
Show_continue = false
Press_start_called = false
Close_all_menu = false
Join_friend_after_display = -1
In_silverlink_menu = false
Silverlink_rewards_type = -1

-- PC Menu has height adjusted
local PC_menu_adjusted = false

function main_menu_common_init()
	Main_menu_common_doc_h = vint_document_find("main_menu_common")

	--sync the main menu logo anim if availble
	local bg_saints_doc_handle = vint_document_find("bg_saints")
	if bg_saints_doc_handle ~= 0 and bg_saints_doc_handle ~= nil then
		if Bg_staints_play_logo_slide == true then
			local intro_logo_slide_anim_h = vint_object_find("intro_logo_slide_anim", 0, Main_menu_common_doc_h)
			vint_apply_start_values(intro_logo_slide_anim_h)
			lua_play_anim(intro_logo_slide_anim_h)
		end
		Bg_staints_play_logo_slide = false
	end
	
	
	-- Japanese Logo version...
	local logo_jp_h = vint_object_find("logo_jp")
	
	--Adjust logo if we are japanese...
	if game_get_language() == "JP" then
		vint_set_property(logo_jp_h, "visible", true)
	else
		vint_set_property(logo_jp_h, "visible", false)
	end
	
	List = Vdo_mega_list:new("list", 0, Main_menu_common_doc_h, "main_menu_common.lua", "List")
	List:set_highlight_color(COLOR_STORE_REWARDS_PRIMARY, COLOR_STORE_REWARDS_SECONDARY)
	
	Header_obj = Vdo_pause_header:new("header",0,Main_menu_common_doc_h)

	List:set_visible(false)
	Header_obj:set_visible(false)
	
	--For silverlink menu...
	Header_mini_obj = Vdo_pause_header_mini:new("header_mini", 0, Main_menu_common_doc_h)
	Header_mini_obj:set_visible(false)
	
	Screen_mask = vint_object_find("screen_mask",0,Main_menu_common_doc_h)
	
	Screen_in_anim = Vdo_anim_object:new("screen_in_anim",0,Main_menu_common_doc_h)
	local twn = Vdo_tween_object:new("screen_in_twn", Screen_in_anim.handle)
	twn:set_end_event("menu_common_anim_in_cb")
	
	Screen_out_anim = Vdo_anim_object:new("screen_out_anim",0,Main_menu_common_doc_h)
	local twn2 = Vdo_tween_object:new("screen_out_twn", Screen_out_anim.handle)
	twn2:set_end_event("menu_common_anim_out_cb")
	
	Screen_slide_out_anim = Vdo_anim_object:new("screen_slide_out_anim",0,Main_menu_common_doc_h)
	local twn_out = Vdo_tween_object:new("screen_slide_out_twn1", Screen_slide_out_anim.handle)
	twn_out:set_end_event("menu_common_anim_out_cb")
	
	Screen_slide_in_anim = Vdo_anim_object:new("screen_slide_in_anim",0,Main_menu_common_doc_h)
	local twn_in = Vdo_tween_object:new("screen_slide_in_twn1", Screen_slide_in_anim.handle)
	twn_in:set_end_event("menu_common_anim_in_cb")
	
	Screen_back_in_anim = Vdo_anim_object:new("screen_back_in_anim",0,Main_menu_common_doc_h)
	local twn_back_in = Vdo_tween_object:new("back_in_twn1", Screen_back_in_anim.handle)
	twn_back_in:set_end_event("menu_common_anim_in_cb")
	
	Screen_back_out_anim = Vdo_anim_object:new("screen_back_out_anim",0,Main_menu_common_doc_h)
	local twn_back_out = Vdo_tween_object:new("back_out_twn1", Screen_back_out_anim.handle)
	twn_back_out:set_end_event("menu_common_anim_out_cb")
	
	bg_saints_set_type(BG_TYPE_VIDEO,true)
	
	--Hide everything on init...
	main_menu_logo_hide()
	
	-- Move the title up on PC to make room for the extra options
	if game_get_platform() == "PC" and PC_menu_adjusted == false then
		--[[
		local base_logo_h = vint_object_find("base_logo")
		local x, y = vint_get_property(base_logo_h, "anchor")
		if vint_is_std_res() then
			vint_set_property(base_logo_h, "anchor", x, y - 35)
		else
			vint_set_property(base_logo_h, "anchor", x, y - 25)
		end
		]]
		PC_menu_adjusted = true
	end
	
	--Hide silverlink logo...
	local silverlink_logo_h = vint_object_find("silverlink_logo")
	vint_set_property(silverlink_logo_h, "visible", false)
	
	--Hide silverlink logo...
	local logged_in_text_h = vint_object_find("logged_in_text", 0, Main_menu_common_doc_h)
	vint_set_property(logged_in_text_h, "visible", false)

  -- HVS_EC  Set GPU Reserve on  (Enable Kinect Eye)
	os_set_gpu_reserve_state(true)
end

function main_menu_common_cleanup()
  -- HVS_EC  Set GPU Reserve off  (Disable Kinect Eye)
	os_set_gpu_reserve_state(false)
end

-------------------------------------------------------------------------------
-- Start the bg video...
-------------------------------------------------------------------------------
function main_menu_start_video(has_pressed_start)
	--local intro_logo_slide_anim_h = vint_object_find("intro_logo_slide_anim", 0, Main_menu_common_doc_h)
	--vint_apply_start_values(intro_logo_slide_anim_h)
	--lua_play_anim(intro_logo_slide_anim_h)
	
	bg_saints_set_video("main_menu_bg.bik")
	if not has_pressed_start then
		--bg_saints_press_start_setup()
	end
	bg_saints_play_video(true, "video_stopped")
	
	if has_pressed_start == true then 
		--bg_saints_main_menu_setup()
	end
end

function main_menu_stop_video()
	bg_saints_play_video(false, "video_stopped")
end

function video_stopped()
	main_menu_video_has_stopped()
end

function main_menu_common_reset()
	--main_menu_restart_video()
	-- Move the title up on PC to make room for the extra options
	Header_obj:reset_width()
	if game_get_platform() == "PC" then
		--[[
		local base_logo_h = vint_object_find("base_logo")
		local x, y = vint_get_property(base_logo_h, "anchor")
		if vint_is_std_res() then
			vint_set_property(base_logo_h, "anchor", x, y - 35)
		else
			vint_set_property(base_logo_h, "anchor", x, y - 25)
		end
		]]
		PC_menu_adjusted = true
	end
end

-------------------------------------------------------------------------------
-- Show logo...
-------------------------------------------------------------------------------
function main_menu_logo_show()
	--show the main menu logo.
	
	local intro_logo_anim_h = vint_object_find("intro_logo_anim", 0, Main_menu_common_doc_h)
	lua_play_anim(intro_logo_anim_h, 0, Main_menu_common_doc_h)
	
	local logo_h = vint_object_find("base_logo", 0, Main_menu_common_doc_h)
	vint_set_property(logo_h, "alpha", 1)
	
	First_time = true
end

-------------------------------------------------------------------------------
-- Hide logo...
-------------------------------------------------------------------------------
function main_menu_logo_hide()
	--we probably don't need this...
	
	local intro_logo_anim_h = vint_object_find("intro_logo_anim", 0, Main_menu_common_doc_h)
	vint_set_property(intro_logo_anim_h, "is_paused", true)
	
	local logo_h = vint_object_find("base_logo", 0, Main_menu_common_doc_h)
	vint_set_property(logo_h, "alpha", 0)
	
end

-------------------------------------------------------------------------------
---LEGACY C++ stuff from the old main menu...
-- Lets clean this up.
-------------------------------------------------------------------------------
function main_menu_controller_selected(show_continue)
	Main_menu_controller_is_selected = true
	Show_continue = show_continue
	
	main_menu_top_press_start_hide()
	main_menu_top_menu_show()
	
	if Press_start_called == false then
		bg_saints_main_menu_setup()
		Press_start_called = true
	end
end

--FORCES the player to a specific menu...
function main_menu_force_to_menu()
	--Don't do anything because we shouldn't
--[[
	if Main_menu_controller_selected == false then
		Main_menu_first_menu = menu_name
	else
		main_menu_close_extra_screens(true)
		if menu_name == "top" then
			if Main_menu_controller_selected == true then
				menu_hide_active()
				vint_set_property(vint_object_find("safe_frame"), "visible", true)
				Main_menu_can_has_input = true
				menu_input_block(false)
				main_menu_screen_fade(0)
			end
			
			main_menu_grab_input()
			dialog_box_force_close_all()
		elseif menu_name == "coop_load" then
			credits_force_close()
			Pause_load_is_coop = true
			vint_set_property(vint_object_find("safe_frame"), "visible", true)
			main_menu_load_menu_select()
		elseif menu_name == "customize" then
			vint_set_property(vint_object_find("safe_frame"), "visible", true)
			main_menu_customize_menu_select()
		end
	end
]]
end

function main_menu_nav(target, event)
	-- We will try and use input tracker...
	--do nothing
end

function load_before_join()
	Load_for_coop = true
	push_screen("pause_save_game")
end

-- Make the megalist look main menuy
--
function main_menu_set_style(list, header, width, num_pops)
	
	header:set_visible(true)
	list:set_visible(true)
	
	--get the list width
	local list_w, list_h = vint_get_property(list.handle, "screen_size")
	list_w = width or list_w

	local new_x
	if vint_is_std_res() == false then
		new_x = 640
	else
		new_x = 320 * 1.5
	end
	new_x = new_x - (list_w * 0.5)
	
	local list_tween_h
	local header_tween_h
	local hint_bar_tween_h
	
	local max_width = 650
	local back_out_twn1_h = vint_object_find("back_out_twn1", Screen_back_out_anim.handle)
	local back_out_twn2_h = vint_object_find("back_out_twn2", Screen_back_out_anim.handle)
	local back_out_twn3_h = vint_object_find("back_out_twn3", Screen_back_out_anim.handle)
	
	local slide_out_twn1_h = vint_object_find("screen_slide_out_twn1", Screen_slide_out_anim.handle)
	local slide_out_twn2_h = vint_object_find("screen_slide_out_twn2", Screen_slide_out_anim.handle)
	local slide_out_twn3_h = vint_object_find("screen_slide_out_twn3", Screen_slide_out_anim.handle)
	--[[
	if list_w > max_width then
		vint_set_property(back_out_twn1_h, "end_value", -1 * max_width, 652)
		vint_set_property(back_out_twn2_h, "end_value", -1 * max_width, 230)
		vint_set_property(back_out_twn3_h, "end_value", -1 * max_width, 267)
		
		vint_set_property(slide_out_twn1_h, "end_value", 1100, 652)
		vint_set_property(slide_out_twn2_h, "end_value", 1100, 267)
		vint_set_property(slide_out_twn3_h, "end_value", 1150, 230)
	else
		vint_set_property(back_out_twn1_h, "end_value", -300, 652)
		vint_set_property(back_out_twn2_h, "end_value", -300, 230)
		vint_set_property(back_out_twn3_h, "end_value", -300, 267)
		
		vint_set_property(slide_out_twn1_h, "end_value", 900, 652)
		vint_set_property(slide_out_twn2_h, "end_value", 900, 267)
		vint_set_property(slide_out_twn3_h, "end_value", 950, 230)
	end
	]]
	if not First_time then
		
		
		
		bg_saints_set_type(BG_TYPE_PAUSE, true, list_w)
		local mask_x,mask_y = vint_get_property(Screen_mask, "anchor")
		--main_menu_mask_morph(BG_TYPE_CENTER, list_w, new_x)
		
		if num_pops > 0 then
			--main_menu_set_slide_in_values( new_x )
			vint_apply_start_values(Screen_slide_in_anim.handle)
			Screen_slide_in_anim:play(0)
		else
			--main_menu_set_back_in_values( new_x )
			vint_apply_start_values(Screen_back_in_anim.handle)
			Screen_back_in_anim:play(0)
		end
	else
		--main_menu_center_layout( new_x )
		--vint_set_property(Screen_mask,"screen_size", list_w, 800)
		--main_menu_mask_morph(BG_TYPE_CENTER, list_w, new_x)
		bg_saints_set_type(BG_TYPE_PAUSE, false, list_w)
		glitch_cell()
		ui_audio_post_event("UI_Hub_Menu_Forward")
		Screen_back_in_anim:play(0)
	end
end

function main_menu_mask_morph( screen_type, size_end_x, anchor_end_x )
	--[[
	--get handles for everyone
	local morph_anim_h = vint_object_find("screen_mask_anim", 0, Main_menu_common_doc_h)
	local morph_scale_twn_h = vint_object_find("screen_mask_scale_twn", 0, Main_menu_common_doc_h)
	local morph_anchor_twn_h = vint_object_find("screen_mask_anchor_twn", 0, Main_menu_common_doc_h) 
	
	--create the center anchor point from the width of the mask
	--anchor_end_x = (anchor_end_x) - (size_end_x * 0.5)

	--setup the anchor for the mask
	--get the starting x position
	local mask_anchor_start_x,mask_anchor_start_y = vint_get_property( Screen_mask, "anchor" )
	vint_set_property(morph_anchor_twn_h, "start_value", mask_anchor_start_x, mask_anchor_start_y )
	vint_set_property(morph_anchor_twn_h, "end_value", anchor_end_x, mask_anchor_start_y )
	
	--setup the scale of the mask
	--get the starting scale
	local size_start_x,size_start_y = vint_get_property(Screen_mask,"scale")
	--get the correct size, this fixes SD scale issues
	local adjusted_size_end_x,crap = element_get_scale_from_size(Screen_mask, size_end_x, 16)
	vint_set_property(morph_scale_twn_h, "start_value", size_start_x , size_start_y)
	vint_set_property(morph_scale_twn_h, "end_value", adjusted_size_end_x , size_start_y)
	
	--play the animation
	lua_play_anim(morph_anim_h, 0, Main_menu_common_doc_h)	
	]]
end

function main_menu_set_slide_in_values( new_x )
	local hint_anchor_twn_h = vint_object_find("screen_slide_in_twn1", 0, Main_menu_common_doc_h)
	local header_anchor_twn_h = vint_object_find("screen_slide_in_twn3", 0, Main_menu_common_doc_h) 
	local list_anchor_twn_h = vint_object_find("screen_slide_in_twn2", 0, Main_menu_common_doc_h) 
	
	local hint_x,hint_y = vint_get_property(hint_anchor_twn_h, "end_value")
	local header_x,header_y = vint_get_property(header_anchor_twn_h, "end_value")
	local list_x,list_y = vint_get_property(list_anchor_twn_h, "end_value")
	
	--vint_set_property(hint_anchor_twn_h, "end_value", new_x + 17, hint_y)
	--vint_set_property(header_anchor_twn_h, "end_value", new_x + 30, header_y)
	--vint_set_property(list_anchor_twn_h, "end_value", new_x, list_y)
end

function main_menu_set_back_in_values( new_x )
	local hint_anchor_twn_h = vint_object_find("back_in_twn1", 0, Main_menu_common_doc_h)
	local header_anchor_twn_h = vint_object_find("back_in_twn3", 0, Main_menu_common_doc_h) 
	local list_anchor_twn_h = vint_object_find("back_in_twn2", 0, Main_menu_common_doc_h) 
	
	local hint_x,hint_y = vint_get_property(hint_anchor_twn_h, "end_value")
	local header_x,header_y = vint_get_property(header_anchor_twn_h, "end_value")
	local list_x,list_y = vint_get_property(list_anchor_twn_h, "end_value")
	
	--vint_set_property(hint_anchor_twn_h, "end_value", new_x + 17, hint_y)
	--vint_set_property(header_anchor_twn_h, "end_value", new_x + 30, header_y)
	--vint_set_property(list_anchor_twn_h, "end_value", new_x, list_y)
end

function main_menu_center_layout( new_x )
	--get the list x and y
	local list_x, list_y = vint_get_property(List.handle, "anchor")
	local header_x, header_y = vint_get_property(Header_obj.handle, "anchor")
	local hint_anchor_twn_h = vint_object_find("back_in_twn1", 0, Main_menu_common_doc_h)
	local hint_x,hint_y = vint_get_property(hint_anchor_twn_h, "end_value")
	
	--vint_set_property(List.handle, "anchor", new_x, list_y)
	--vint_set_property(Header_obj.handle, "anchor", new_x + 30, header_y)
	--vint_set_property(Menu_hint_bar.handle, "anchor", new_x + 17, hint_y)
	--vint_set_property(Screen_mask, "anchor", new_x, -58)
end

-------------------------------------------------------------------------------
-- Shows the silverlink logo via animation...
-- @bool 	is_visible 		Should the logo be displayed?
--
function main_menu_silverlink_logo_show(is_visible)
	local silver_link_in_anim_h = vint_object_find("silverlink_in_anim", 0, Main_menu_common_doc_h)
	local silver_link_out_anim_h = vint_object_find("silverlink_out_anim", 0, Main_menu_common_doc_h)
	if is_visible then
		vint_set_property(silver_link_out_anim_h, "is_paused", true)
		lua_play_anim(silver_link_in_anim_h, 0, Main_menu_common_doc_h)
	else
		vint_set_property(silver_link_in_anim_h, "is_paused", true)
		lua_play_anim(silver_link_out_anim_h, 0, Main_menu_common_doc_h)
	end
end

-------------------------------------------------------------------------------
-- Shows the silverlink logo via visible flag...
-- @bool 	is_visible 		Should the logo be displayed?
--
function main_menu_silverlink_logo_is_visible(is_visible)
	local silverlink_logo_h = vint_object_find("silverlink_logo", 0, Main_menu_common_doc_h)
	vint_set_property(silverlink_logo_h, "visible", is_visible)
end

-------------------------------------------------------------------------------
-- Shows the silverlink login via animation...
-- @bool 	is_visible 		Should the logo be displayed?
--
function main_menu_silverlink_login_show(is_visible)
	local in_anim_h = vint_object_find("silverlink_login_in_anim", 0, Main_menu_common_doc_h)
	local out_anim_h = vint_object_find("silverlink_login_out_anim", 0, Main_menu_common_doc_h)
	if is_visible then
		vint_set_property(in_anim_h, "is_paused", true)
		lua_play_anim(in_anim_h, 0, Main_menu_common_doc_h)
	else
		vint_set_property(out_anim_h, "is_paused", true)
		lua_play_anim(out_anim_h, 0, Main_menu_common_doc_h)
	end
end

-------------------------------------------------------------------------------
-- Updates the display login...
--
function main_menu_silverlink_update_login(display_login)
	local logged_in_text_h = vint_object_find("logged_in_text", 0, Main_menu_common_doc_h)
	
	if display_login then
		--Get login data from game...
		local login_id_tag = silverlink_get_login()

		--prepare string with login data and update text tag...
		local insert_values = { [0] = Sr4_make_label(login_id_tag)}
		local login_string = vint_insert_values_in_string("SL_LOGIN_DISPLAY", insert_values)
		vint_set_property(logged_in_text_h, "text_tag", login_string)
	end
	vint_set_property(logged_in_text_h, "visible", display_login)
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
