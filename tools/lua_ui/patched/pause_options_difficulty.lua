local PM_MENU_DIFFICULTY_OPTIONS			= 0

local DIFFICULTY_INDEX = 1
local AIRPLANE_INDEX = 2
local SUBTITLES_INDEX = 3
local RADIO_INDEX = 4
local MINIMAP_INDEX = 5
local PAUSE_FOCUS_INDEX = 6
local FILM_GRAIN_INDEX = 7

local Data = {
	[DIFFICULTY_INDEX] = {
		type = TYPE_TOGGLE,
		label = "MENU_DIFFICULTY",
		options = {"DLT_CASUAL", "DLT_NORMAL", "DLT_HARDCORE"},
		tool_tip_text = "MENU_OPTIONS_GAMEPLAY_DIFFICULTY_TIP",
		current_value = 1
	}
}

local Input_tracker
local Mouse_input_tracker

local Screen_width = 840

local Tween_done = true

local Difficulty_doc_handle
local Tool_tip_h

function pause_options_difficulty_set_tool_tip(new_tip_text)
	vint_set_property(Tool_tip_h, "text_tag", new_tip_text)
end

function pause_options_difficulty_init()

	Difficulty_doc_handle = vint_document_find("pause_options_difficulty")

	if vint_is_std_res() then
		Screen_width = 750
	else
		Screen_width = 840
	end
	
	Tool_tip_h = vint_object_find("tool_tip_text", 0, Difficulty_doc_handle)
	
	if game_get_platform() ~= "PC" then
		vint_set_property(Tool_tip_h, "visible", false)
	else
		-- Align the tooltip to the list
		--[[
		if In_pause_menu then
			local anchor_in_h = vint_object_find("new_tween2")
			local anchor_out_h = vint_object_find("new_tween4")
			local anchor_in_x,anchor_in_y = vint_get_property(anchor_in_h, "start_value")
			local anchor_out_x,anchor_out_y = vint_get_property(anchor_out_h, "start_value")
			
			if vint_is_std_res() then
				vint_set_property(anchor_in_h, "start_value", 282, anchor_in_y)
				vint_set_property(anchor_in_h, "end_value", 282, anchor_out_y)
				
				vint_set_property(anchor_out_h, "start_value", 282, anchor_out_y)
				vint_set_property(anchor_out_h, "end_value", 282, anchor_in_y)
			else
				vint_set_property(anchor_in_h, "start_value", 448, anchor_in_y)
				vint_set_property(anchor_in_h, "end_value", 448, anchor_out_y)
				
				vint_set_property(anchor_out_h, "start_value", 448, anchor_out_y)
				vint_set_property(anchor_out_h, "end_value", 448, anchor_in_y)
			end
		end
		]]
	end
	
	if Sr4_state.options_fix_mode == true then
		Sr4_fix_screen_enter()
		return
	end

	pause_options_difficulty_set_tool_tip(Data[1].tool_tip_text) --("X XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX X") -- Use this to figure out the correct anchor for In_pause_menu

	-- animate tooltip in
	local anim_h = vint_object_find("animate_in", 0, Difficulty_doc_handle)
	lua_play_anim(anim_h, 0, Difficulty_doc_handle)
	
	--game_peg_load_with_cb("pause_options_difficulty_finish_init", 1, "ui_cell_homies")
	--game_peg_load_with_cb("options_difficulty_finish_init", 1, "ui_bms_cell_homies")
	options_difficulty_finish_init()
end

function options_difficulty_add_pc_options()
	Data[#Data + 1] = {
		type = TYPE_TOGGLE,
		label = "MENU_AIRPLANE_HANDLING",
		options = {"MENU_ADVANCED", "MENU_NORMAL"},
		current_value = 1,
		tool_tip_text = "MENU_OPTIONS_GAMEPLAY_AIRPLANE_TIP",
		id = #Data
	}
	
	Data[#Data + 1] = {
		type = TYPE_TOGGLE,
		label = "MENU_CONTROLS_SUBTITLES",
		options = {"OPTION_NO", "OPTION_YES"},
		current_value = 1,
		tool_tip_text = "MENU_OPTIONS_GAMEPLAY_SUBTITLES_TIP",
		id = #Data
	}
	
	Data[#Data + 1] = {
		type = TYPE_TOGGLE,
		label = "MENU_AUDIO_RADIO",
		options = {"RADIO_ALWAYS_ON", "RADIO_HIJACK_ON", "RADIO_LIFE_LIKE" },
		current_value = 1,
		tool_tip_text = "MENU_OPTIONS_GAMEPLAY_RADIO_TIP",
		id = #Data
	}
	
	Data[#Data + 1] = {
		type = TYPE_TOGGLE,
		label = "CONTROLS_MINIMAP_VIEW",
		options = {"MINIMAP_ROTATIONAL", "MINIMAP_STATIC"},
		current_value = 1,
		tool_tip_text = "MENU_OPTIONS_GAMEPLAY_MINIMAP_TIP",
		id = #Data
	}
	--Data[#Data].current_value = Current_static_map and 2 or 1
	--Data[#Data].old_value = Data[#Data].current_value
	
	Data[#Data + 1] = {
		type = TYPE_TOGGLE,
		label = "PLT_MENU_PAUSE_FOCUS",
		options = {"OPTION_NO", "OPTION_YES"},
		current_value = 2,
		tool_tip_text = "MENU_OPTIONS_GAMEPLAY_FOCUS_TIP",
		id = #Data
	}

	Data[#Data + 1] = {
		type = TYPE_TOGGLE,
		label = "MENU_OPTION_SHOW_FILM_GRAIN",
		options = {"OPTION_NO", "OPTION_YES"},
		current_value = 2,
		tool_tip_text = "MENU_OPTION_SHOW_FILM_GRAIN",
		id = #Data
	}
end

function options_difficulty_finish_init()

	--Initialize Header
	if game_get_platform() == "PC" then
		Header_obj:set_text("MENU_GAMEPLAY", Screen_width)
		options_difficulty_add_pc_options()
	else
		Header_obj:set_text("MENU_DIFFICULTY", Screen_width)
	end

	-- Subscribe to the button presses we need
	
	Input_tracker = Vdo_input_tracker:new()
	Input_tracker:add_input("select", "options_difficulty_button_a", 50)
	Input_tracker:add_input("back", "options_difficulty_button_b", 50)
	if In_pause_menu then
		Input_tracker:add_input("pause", "options_difficulty_button_start", 50)
	end
	Input_tracker:add_input("nav_up", "options_difficulty_nav_up", 50)
	Input_tracker:add_input("nav_down", "options_difficulty_nav_down", 50)
	Input_tracker:add_input("nav_left", "options_difficulty_nav_left", 50)
	Input_tracker:add_input("nav_right", "options_difficulty_nav_right", 50)
	Input_tracker:subscribe(false)
	
	--Set Button hints
	local hint_data = {
		{CTRL_MENU_BUTTON_B, "MENU_BACK"},
	}
	if game_get_platform() == "PC" then
		hint_data[2] = {CTRL_BUTTON_X, "MENU_RESTORE_DEFAULTS"}
		Input_tracker:add_input("alt_select", "options_difficulty_button_x", 50)
	end
	Menu_hint_bar:set_hints(hint_data)  
	
	Data[DIFFICULTY_INDEX].current_value = get_current_difficulty() + 1	-- Difficulties start at 0
	vint_dataresponder_request("pause_menu_options", "options_difficulty_populate", 0, PM_MENU_DIFFICULTY_OPTIONS)
	List:draw_items(Data, 1, Screen_width)

	--Store some locals to the pause menu common for screen processing.
	menu_common_set_list_style(List, Header_obj, Screen_width)
	menu_common_set_screen_data(List, Header_obj, Input_tracker, Screen_back_out_anim, Screen_slide_out_anim)
	
	-- Add mouse inputs for the PC
	if game_get_platform() == "PC" then
		Menu_hint_bar:set_highlight(0)
		
		Mouse_input_tracker = Vdo_input_tracker:new()
		List:add_mouse_inputs("pause_options_difficulty", Mouse_input_tracker)
		Menu_hint_bar:add_mouse_inputs("pause_options_difficulty", Mouse_input_tracker)
		Mouse_input_tracker:subscribe(true)
		
		--menu_common_set_mouse_tracker(Mouse_input_tracker)
	end

end

function options_difficulty_populate(airplane, subtitles, radio, minimap, pause_focus, film_grain)
	if Sr4_state.options_fix_mode == true then
		return
	end
	Data[AIRPLANE_INDEX].previous_value = Data[AIRPLANE_INDEX].current_value
	Data[AIRPLANE_INDEX].current_value = airplane + 1
	Data[SUBTITLES_INDEX].previous_value = Data[SUBTITLES_INDEX].current_value
	Data[SUBTITLES_INDEX].current_value = subtitles and 2 or 1
	Data[RADIO_INDEX].previous_value = Data[RADIO_INDEX].current_value
	Data[RADIO_INDEX].current_value = radio + 1
	Data[MINIMAP_INDEX].previous_value = Data[MINIMAP_INDEX].current_value
	Data[MINIMAP_INDEX].current_value = minimap and 2 or 1
	Data[PAUSE_FOCUS_INDEX].previous_value = Data[PAUSE_FOCUS_INDEX].current_value
	Data[PAUSE_FOCUS_INDEX].current_value = pause_focus and 2 or 1
	Data[FILM_GRAIN_INDEX].previous_value = Data[FILM_GRAIN_INDEX].current_value
	Data[FILM_GRAIN_INDEX].current_value = film_grain and 2 or 1
end

function pause_options_difficulty_cleanup()
	-- Nuke all button subscriptions
	Input_tracker:subscribe(false)
	if Mouse_input_tracker ~= nil then
		Mouse_input_tracker:subscribe(false)
	end
	List:enable_toggle_input(false)
end

function options_difficulty_nav_up(event, acceleration)
	-- Move highlight up
	List:move_cursor(-1)
	
	-- Set the tool_tip_text
	local current_idx = List:get_selection()
	local menu_item = Data[current_idx]
	pause_options_difficulty_set_tool_tip(menu_item.tool_tip_text)
end

function options_difficulty_nav_down(event, acceleration)
	-- Move highlight down
	List:move_cursor(1)
	
	-- Set the tool_tip_text
	local current_idx = List:get_selection()
	local menu_item = Data[current_idx]
	pause_options_difficulty_set_tool_tip(menu_item.tool_tip_text)
end

function options_difficulty_nav_left(event, acceleration)
	if Sr4_state.options_fix_mode == true then
		if Sr4_state.fix_lang_page == true then
			return
		end
		List:move_slider(-1)
		Sr4_fix_apply_option()
		return
	end
	List:move_slider(-1)
	options_controls_update_option_value()
end

function options_difficulty_nav_right(event, acceleration)
	if Sr4_state.options_fix_mode == true then
		if Sr4_state.fix_lang_page == true then
			return
		end
		List:move_slider(1)
		Sr4_fix_apply_option()
		return
	end
	List:move_slider(1)
	options_controls_update_option_value()
end

function options_controls_update_option_value()
	if Sr4_state.options_fix_mode == true then
		Sr4_fix_apply_option()
		return
	end
	local current_idx = List:get_selection()
	local menu_item = Data[current_idx]
	
	local bool_val = true
	if menu_item.current_value == 1 then
		bool_val = false
	end
	
	local converted_float = menu_item.current_value
	
	pause_menu_update_option(PM_MENU_DIFFICULTY_OPTIONS, current_idx, bool_val, converted_float)
end

function options_difficulty_button_b(event, acceleration)
	if Sr4_state.options_fix_mode == true then
		if Sr4_state.fix_lang_page == true then
			List:button_b()
			Sr4_fix_lang_page_back()
			return
		end
		Sr4_fix_screen_leave()
		return
	end
	--back up a screen
	game_difficulty_select(Data[DIFFICULTY_INDEX].current_value - 1)	-- Difficulties indexed by 0
	pause_menu_accept_options()
	List:button_b()

	Input_tracker:subscribe(false)
	if Mouse_input_tracker ~= nil then
		Mouse_input_tracker:subscribe(false)
	end
	List:enable_toggle_input(false)
	
	-- animate tooltip out
	local anim_h = vint_object_find("animate_out", 0, Difficulty_doc_handle)
	lua_play_anim(anim_h, 0, Difficulty_doc_handle)
	
	--Remove current menu from the stack
	menu_common_stack_remove()
	menu_common_transition_pop(1)
end

function options_difficulty_button_a(event, acceleration)
	if Sr4_state.options_fix_mode == true then
		if Sr4_state.fix_lang_page == true then
			List:button_a()
			Sr4_fix_lang_page_apply()
			return
		end
		local row = Data[List:get_selection()]
		if row ~= nil and row.sr4_key == "language" then
			List:button_a()
			Sr4_fix_open_lang_dialog()
			return
		end
		List:move_slider(1)
		Sr4_fix_apply_option()
		return
	end
	options_difficulty_nav_right(event, acceleration)
end

function options_difficulty_button_x(event, acceleration)
	if Sr4_state.options_fix_mode == true and Sr4_state.fix_lang_page == true then
		return
	end
	dialog_box_confirmation("OPTIONS_MENU_DEFAULTS_TITLE", "OPTIONS_MENU_DEFAULTS_DESC", "options_difficulty_revert", true, true,1)
end

function options_difficulty_revert(result, action)
	if Sr4_state.options_fix_mode == true then
		Sr4_fix_revert(result, action)
		return
	end
	if result == 0 then
		pause_menu_restore_defaults(PM_MENU_DIFFICULTY_OPTIONS)
		vint_dataresponder_request("pause_menu_options", "options_difficulty_populate", 0, PM_MENU_DIFFICULTY_OPTIONS)	
		List:draw_items(Data, List:get_selection(), Screen_width, nil, nil, nil, false)
		if Mouse_input_tracker ~= nil then
			Mouse_input_tracker:remove_all()
			List:add_mouse_inputs("pause_options_difficulty", Mouse_input_tracker)
			Menu_hint_bar:add_mouse_inputs("pause_options_difficulty", Mouse_input_tracker)
			Mouse_input_tracker:subscribe(true)
		end
	end
end

function options_difficulty_button_start(event, acceleration)
	if Sr4_state.options_fix_mode == true then
		Sr4_fix_page_reset(true)
	end
	menu_common_set_screen_data(List, Header_obj, Input_tracker, Screen_back_out_anim, Screen_out_anim)
	Input_tracker:subscribe(false)
	menu_common_transition_pop(4) -- options_difficulty, options, pause_menu_top, menu_common
	bg_saints_slide_out()
end

-- Mouse inputs
function pause_options_difficulty_mouse_click(event, target_handle, mouse_x, mouse_y)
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
			if Sr4_state.fix_lang_page == true then
				options_difficulty_button_a()
				return
			end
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
end

function pause_options_difficulty_mouse_move(event, target_handle)
	Menu_hint_bar:set_highlight(0)
	
	local hint_index = Menu_hint_bar:get_hint_index(target_handle)
	if hint_index ~= 0 then
		Menu_hint_bar:set_highlight(hint_index)
	end
	
	local new_index = List:get_button_index(target_handle)
	if new_index ~= 0 then
		List:set_selection(new_index)
		List:move_cursor(0, true)
		-- Set the tool_tip_text
		local current_idx = List:get_selection()
		local menu_item = Data[current_idx]
		pause_options_difficulty_set_tool_tip(menu_item.tool_tip_text)
	end
end


-- BEGIN SR4 Fix: "SR4 FIX" options submenu (language / subtitles / startup)
local SR4_FIX_ID_LANGUAGE = 101
local SR4_FIX_ID_SUBTITLES = 102
local SR4_FIX_ID_SKIPBOOT = 103

local Sr4_fix_lang_cache = nil

-- Visible-row window for the in-screen LANGUAGE chooser.  The SR4 FIX screen
-- reuses the native 7-row PC Gameplay doc/list (clip = 7 * row pitch = 262
-- design px, ending above the tooltip and hint bar), so the 10-language
-- chooser must scroll inside a 7-row window (native scrollbar + scroll tween)
-- instead of clipping a taller 10-row region over the description and hints.
local Sr4_fix_lang_visible_rows = 7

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
	local names = {}
	if sr4fix_lang_count ~= nil and sr4fix_lang_code ~= nil and sr4fix_lang_name ~= nil then
		local n = tonumber(sr4fix_lang_count()) or 0
		for i = 1, n do
			local code = sr4fix_lang_code(tostring(i))
			local name = sr4fix_lang_name(tostring(i))
			if code ~= nil and name ~= nil then
				code = tostring(code)
				name = tostring(name)
				if code == "auto" then
					name = Sr4_L("AUTO (GAME)", "АВТО (ГРА)")
				elseif code == "ru" then
					-- Cyrillic endonyms collide with JP font glyph codes
					-- (offset table 0x400.. collides with real Unicode Cyrillic)
					name = Sr4_L("RUSSIAN", "РУССКИЙ")
				elseif code == "uk" then
					name = Sr4_L("UKRAINIAN", "УКРАЇНСЬКА")
				end
				codes[#codes + 1] = code
				names[#names + 1] = Sr4_make_label(name, "")
			end
		end
	end
	if #codes == 0 then
		codes = { "auto", "uk" }
		names = { Sr4_make_label(Sr4_L("AUTO (GAME)", "АВТО (ГРА)"), ""), Sr4_make_label(Sr4_L("UKRAINIAN", "УКРАЇНСЬКА"), "") }
	end
	Sr4_fix_lang_cache = { lang = key, codes = codes, names = names }
	return codes, names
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
	if Sr4_state.fix_lang_page ~= true and game_get_platform() == "PC" then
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

local Sr4_fix_lang_page_codes = {}

-- Clears the in-screen LANGUAGE chooser state (and optionally the SR4 FIX
-- mode when the pause key pops the whole pause stack). Safe from screen enter.
function Sr4_fix_page_reset(clear_fix_mode)
	Sr4_state.fix_lang_page = false
	Sr4_state.fix_last_sel = 1
	Sr4_fix_lang_page_codes = {}
	if clear_fix_mode == true then
		Sr4_state.options_fix_mode = false
		Sr4_state.fix_active = false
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

-- Opens the in-screen native Vdo_mega_list TYPE_BUTTON chooser page (same
-- document/list as this screen). A/click applies a language, B/back returns to
-- SR4 FIX without changing anything. Retires dialog_box_open_many.
function Sr4_fix_open_lang_dialog()
	if Sr4_state.fix_lang_page == true then
		return
	end
	local codes, names = Sr4_fix_lang_entries()
	if #codes == 0 then
		return
	end
	local page_tip = Sr4_fix_language_page_tip()
	local rows = {}
	for i = 1, #codes do
		rows[i] = {
			type = TYPE_BUTTON,
			label = names[i],
			tool_tip_text = page_tip,
			id = i,
		}
	end
	local prev_sel = 1
	if List ~= nil and List.get_selection ~= nil then
		prev_sel = List:get_selection()
	end
	if type(prev_sel) ~= "number" or prev_sel < 1 then
		prev_sel = 1
	end
	Sr4_state.fix_last_sel = prev_sel
	Sr4_fix_lang_page_codes = codes
	Sr4_state.fix_lang_page = true
	Data = rows
	local cur_lang = Sr4_fix_lang_cache_key()
	local sel = 1
	for i = 1, #codes do
		if codes[i] == cur_lang then
			sel = i
		end
	end
	List:draw_items(Data, sel, Screen_width, Sr4_fix_lang_visible_rows, nil, nil, false)
	if Header_obj ~= nil then
		Header_obj:set_text(Sr4_trl("LANGUAGE", "МОВА"), Screen_width)
	end
	pause_options_difficulty_set_tool_tip(page_tip)
	Sr4_fix_refresh_hints()
	Sr4_fix_rebind_mouse()
end

function Sr4_fix_lang_page_back()
	if Sr4_state.fix_lang_page ~= true then
		return
	end
	Sr4_state.fix_lang_page = false
	Sr4_fix_lang_page_codes = {}
	local sel = Sr4_state.fix_last_sel
	if type(sel) ~= "number" or sel < 1 then
		sel = 1
	end
	Sr4_fix_redraw(sel)
end

function Sr4_fix_lang_page_apply()
	if Sr4_state.fix_lang_page ~= true then
		return
	end
	local sel = 1
	if List ~= nil and List.get_selection ~= nil then
		sel = List:get_selection()
	end
	local code = nil
	if type(sel) == "number" then
		code = Sr4_fix_lang_page_codes[sel]
	end
	if code == nil then
		return
	end
	code = tostring(code)
	local cur_lang = Sr4_fix_lang_cache_key()
	local changed = (code ~= cur_lang)
	local ok = true
	if changed then
		ok = false
		if sr4fix_cfg_set ~= nil then
			ok = sr4fix_cfg_set("language", code) == true
		end
		Sr4_fix_lang_cache = nil
	end
	Sr4_state.fix_lang_page = false
	Sr4_fix_lang_page_codes = {}
	local sel_back = Sr4_state.fix_last_sel
	if type(sel_back) ~= "number" or sel_back < 1 then
		sel_back = 1
	end
	Sr4_fix_redraw(sel_back)
	if changed then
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
end

-- Deferred next-tick relayout for this screen (scheduled by
-- Sr4_loc_refresh_tick after a live language switch). Rebuilds the current
-- SR4 FIX rows or the open LANGUAGE chooser page through the same native
-- draw_items/set_text measurement paths, preserving selection.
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
	if Sr4_state.fix_lang_page == true then
		local codes, names = Sr4_fix_lang_entries()
		if #codes == 0 then
			return
		end
		local page_tip = Sr4_fix_language_page_tip()
		local rows = {}
		for i = 1, #codes do
			rows[i] = {
				type = TYPE_BUTTON,
				label = names[i],
				tool_tip_text = page_tip,
				id = i,
			}
		end
		Sr4_fix_lang_page_codes = codes
		Data = rows
		if sel > #Data then
			sel = #Data
		end
		if sel < 1 then
			sel = 1
		end
		List:draw_items(Data, sel, Screen_width, Sr4_fix_lang_visible_rows, nil, nil, false)
		Header_obj:set_text(Sr4_trl("LANGUAGE", "МОВА"), Screen_width)
		pause_options_difficulty_set_tool_tip(page_tip)
		Sr4_fix_refresh_hints()
		Sr4_fix_rebind_mouse()
		return
	end
	Sr4_fix_redraw(sel)
end

function Sr4_fix_screen_enter()
	Sr4_state.fix_active = true
	Sr4_loc_sync_epoch()
	Sr4_state.fix_lang_page = false
	Sr4_state.fix_last_sel = 1
	Sr4_fix_lang_page_codes = {}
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
	Sr4_state.fix_lang_page = false
	Sr4_fix_lang_page_codes = {}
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
	if Sr4_state.fix_lang_page == true then
		return
	end
	local idx = List:get_selection()
	local row = Data[idx]
	if row == nil or row.sr4_key == nil then
		return
	end
	if row.sr4_key == "language" then
		-- LANGUAGE is a TYPE_BUTTON row: only button_a / a mouse click on
		-- the row opens the chooser page; slider keys and generic apply paths
		-- never change or open it (native move_slider is a no-op for buttons).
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
	Sr4_state.fix_lang_page = false
	Sr4_state.fix_last_sel = 1
	Sr4_fix_lang_page_codes = {}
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
