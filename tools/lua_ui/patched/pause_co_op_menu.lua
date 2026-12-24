-- Global
local FFO_NONE						= 2	-- From code

local ID_INVITE					= 1
local ID_KICK						= 2
local ID_PRIV						= 3
local ID_FF							= 4
local ID_VIEW_GAMERCARD			= 5
local ID_CHECK_MESSAGES 		= 6
local ID_DISABLE_XPLAY          = 7 -- DSFL p.wuttke: Option to disable cross-play for Epic build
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
local Data = {}
local Input_tracker
local Mouse_input_tracker

local Screen_width = 840

local Tween_done = true

local Co_op_monitor_thread_h = -1

-- BEGIN SR4 Fix: in-game sr4fix.ini settings (staged, F2 Apply) + combined
-- Steam/Epic invite row. Local helpers are defined after all file locals so
-- they close over Data / List / Input_tracker / Mouse_input_tracker /
-- Screen_width.
local function Sr4_cfg_values(key)
	if key == "mode" then
		-- Only offer backends that are actually available (auto always works).
		local vals = { "auto" }
		if Sr4_is_steam_mode() or Sr4_steam_available() then
			vals[#vals + 1] = "steam"
		end
		if Sr4_eos_available() then
			vals[#vals + 1] = "eos"
		end
		return vals
	end
	return { "0", "1" }
end

local function Sr4_cfg_display(key, vals)
	local out = {}
	for i = 1, #vals do
		local v = vals[i]
		if key == "mode" then
			if v == "steam" then
				out[i] = "STEAM"
			elseif v == "eos" then
				out[i] = "EOS / EPIC"
			else
				out[i] = Sr4_trl("AUTO", "АВТО")
			end
		else
			if v == "1" then
				out[i] = Sr4_trl("ON", "УВІМК.")
			else
				out[i] = Sr4_trl("OFF", "ВИМК.")
			end
		end
	end
	return out
end

local function Sr4_cfg_index(key, vals)
	local v = nil
	if sr4fix_cfg_get ~= nil then
		v = sr4fix_cfg_get(key)
	end
	if v ~= nil then
		v = tostring(v)
	end
	if key == "mode" then
		for i = 1, #vals do
			if vals[i] == v then
				return i
			end
		end
		-- Saved value is not offered right now: show the first offered entry
		-- (no write; picking a value saves it).
		return 1
	end
	if v == "1" or v == "ON" or v == "on" or v == "true" then
		return 2
	end
	return 1
end

local function Sr4_make_cfg_row(id, label_en, label_uk, key)
	local vals = Sr4_cfg_values(key)
	local cur = Sr4_cfg_index(key, vals)
	-- Staged (unapplied) value from this screen session, if any.
	if Sr4_state.coop_pending ~= nil then
		local pv = Sr4_state.coop_pending[key]
		if pv ~= nil then
			for i = 1, #vals do
				if vals[i] == pv then
					cur = i
					break
				end
			end
		end
	end
	return {
		type = TYPE_TOGGLE,
		label = Sr4_trl(label_en, label_uk),
		options = Sr4_cfg_display(key, vals),
		option_values = vals,
		current_value = cur,
		id = id,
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

-- Native Settings-style description for the highlighted sr4fix.ini row
-- (shown in the bottom info line; EN in auto, UK when language=uk).
-- Kept short so the description and key hints fit on the bottom info line.
local function Sr4_cfg_description(id)
	if id == ID_CFG_MODE then
		return Sr4_L("Online mode: auto, Steam or EOS.",
			"Мережевий режим: auto, Steam чи EOS.")
	elseif id == ID_CFG_STABILITY then
		return Sr4_L("Stability patches: crashes, disconnects, loading.",
			"Стабільність: збої, розриви, завантаження.")
	elseif id == ID_CFG_LOADING then
		return Sr4_L("Loading patches: mods and cross-play missions.",
			"Патчі завантаження: моди й крос-плей.")
	elseif id == ID_CFG_LOADING_ASYNC then
		return Sr4_L("Async loading: experimental background missions.",
			"Асинхронне завантаження: фонові місії.")
	elseif id == ID_CFG_DIAGNOSTICS then
		return Sr4_L("Diagnostics: extra network and loading log details.",
			"Діагностика: деталі мережі й завантаження.")
	elseif id == ID_CFG_VERBOSE then
		return Sr4_L("Verbose log: detailed SR4 Fix messages in log.",
			"Детальний журнал: повідомлення SR4 Fix.")
	end
	return ""
end

local function Sr4_current_doc()
	local doc = nil
	if Header_obj ~= nil and Header_obj.doc_handle ~= nil and Header_obj.doc_handle ~= 0 then
		doc = Header_obj.doc_handle
	end
	if (doc == nil or doc == 0 or doc == -1) and _GetAnyGlobalSilent ~= nil then
		doc = _GetAnyGlobalSilent("Pause_menu_common_doc_h")
	end
	if doc == nil then
		doc = -1
	end
	return doc
end

-- Pause CO-OP bottom info line. Kept only to clear any leftover DirectWrite
-- overlay state from older builds; descriptions now use the native VINT
-- tool_tip_text slot (pause) / logged_in_text slot (main menu).
local function Sr4_coop_info(txt)
	if txt == nil then
		txt = ""
	end
	if sr4fix_coop_info ~= nil then
		sr4fix_coop_info(txt)
	end
end

local function Sr4_coop_mainmenu_doc()
	local doc = nil
	if _GetAnyGlobalSilent ~= nil then
		doc = _GetAnyGlobalSilent("Main_menu_common_doc_h")
	end
	if doc == nil then
		return nil
	end
	return doc
end

-- Main-menu CO-OP OPTIONS bottom info line: the game's own bottom-left
-- logged_in_text slot (same VINT object main_menu_coop_top_update_tooltip
-- uses: word_wrap=true, wrap_width=830). Never text_crumb.
local function Sr4_coop_mainmenu_info(id)
	local doc = Sr4_coop_mainmenu_doc()
	if doc == nil or doc == 0 or doc == -1 or vint_object_find == nil or vint_set_property == nil then
		return false
	end
	local h = vint_object_find("logged_in_text", 0, doc)
	if h == nil or h == 0 or h == -1 then
		return false
	end
	if id ~= nil and Sr4_is_cfg_id(id) then
		vint_set_property(h, "word_wrap", true)
		vint_set_property(h, "wrap_width", 830)
		vint_set_property(h, "text_tag", Sr4_make_label(Sr4_cfg_description(id)))
		vint_set_property(h, "visible", true)
	else
		vint_set_property(h, "visible", false)
	end
	return true
end

-- Native pause CO-OP description: create the same text object the game's
-- Display settings document has (tool_tip_text under screen_grp), with the
-- Display global text properties, anchored at the pause description spot
-- (screen_grp global anchor 118,0 -> effective 254,576).
local function Sr4_coop_tip_create()
	if In_pause_menu ~= true or game_get_platform() ~= "PC" then
		return
	end
	if Sr4_state.coop_tip_h ~= nil and Sr4_state.coop_tip_h ~= -1 and Sr4_state.coop_tip_h ~= 0 then
		return
	end
	if vint_object_create == nil or vint_object_find == nil or vint_set_property == nil then
		return
	end
	local doc = nil
	if _GetAnyGlobalSilent ~= nil then
		doc = _GetAnyGlobalSilent("Pause_menu_common_doc_h")
	end
	if doc == nil or doc == 0 or doc == -1 then
		doc = Sr4_current_doc()
	end
	if doc == nil or doc == 0 or doc == -1 then
		return
	end
	local grp = vint_object_find("screen_grp", 0, doc)
	if grp == nil or grp == 0 or grp == -1 then
		return
	end
	local h = vint_object_create("tool_tip_text", "text", grp)
	if h == nil or h == 0 or h == -1 then
		return
	end
	Sr4_state.coop_tip_h = h
	vint_set_property(h, "depth", -100)
	vint_set_property(h, "mouse_depth", -100)
	vint_set_property(h, "font", "thin")
	vint_set_property(h, "text_tag", Sr4_make_label(""))
	vint_set_property(h, "word_wrap", true)
	vint_set_property(h, "wrap_width", 600)
	vint_set_property(h, "text_scale", 0.8, 0.8)
	vint_set_property(h, "leading", -5)
	vint_set_property(h, "anchor", 136, 576)
	vint_set_property(h, "auto_offset", "sw")
	vint_set_property(h, "offset", 0, -49.6)
	vint_set_property(h, "tint", 0.6667, 0.6667, 0.6667)
	vint_set_property(h, "shadow_offset", 0, 0)
	vint_set_property(h, "line_frame_w", "")
	vint_set_property(h, "line_frame_m", "")
	vint_set_property(h, "line_frame_e", "")
	vint_set_property(h, "visible", false)
end

local function Sr4_coop_tip_show(id)
	if In_pause_menu ~= true then
		return
	end
	local h = Sr4_state.coop_tip_h
	if h == nil or h == -1 or h == 0 then
		return
	end
	if id ~= nil and Sr4_is_cfg_id(id) then
		vint_set_property(h, "text_tag", Sr4_make_label(Sr4_cfg_description(id)))
		vint_set_property(h, "visible", true)
	else
		vint_set_property(h, "visible", false)
	end
end

local function Sr4_coop_tip_destroy()
	local h = Sr4_state.coop_tip_h
	Sr4_state.coop_tip_h = -1
	if h ~= nil and h ~= -1 and h ~= 0 and vint_object_destroy ~= nil then
		vint_object_destroy(h)
	end
end

-- Shared screen tween slots (pause_menu_common / main_menu_common):
-- back_in_twn2/3, screen_slide_out_twn2/3 and screen_slide_in_twn2/3 carry
-- the active layout while the screen is open (list 100,140 / header 130,83);
-- back_out_twn2 is the header and back_out_twn3 the list (swapped names).
-- Rest values are native 100,267 / 130,210. Mirrors pause_options_display_pc.
local function Sr4_coop_set_tween(anim, name, x, y)
	if Vdo_tween_object == nil or anim == nil or anim.handle == nil then
		return
	end
	local t = Vdo_tween_object:new(name, anim.handle)
	if t ~= nil then
		t:set_property("start_value", x, y)
		t:set_property("end_value", x, y)
	end
end

local function Sr4_coop_set_active(list_y, header_y)
	Sr4_coop_set_tween(Screen_back_in_anim, "back_in_twn2", 100, list_y)
	Sr4_coop_set_tween(Screen_back_in_anim, "back_in_twn3", 130, header_y)
	Sr4_coop_set_tween(Screen_slide_out_anim, "screen_slide_out_twn2", 100, list_y)
	Sr4_coop_set_tween(Screen_slide_out_anim, "screen_slide_out_twn3", 130, header_y)
	Sr4_coop_set_tween(Screen_slide_in_anim, "screen_slide_in_twn2", 100, list_y)
	Sr4_coop_set_tween(Screen_slide_in_anim, "screen_slide_in_twn3", 130, header_y)
end

local function Sr4_coop_set_slide_out_active(list_y, header_y)
	Sr4_coop_set_tween(Screen_slide_out_anim, "screen_slide_out_twn2", 100, list_y)
	Sr4_coop_set_tween(Screen_slide_out_anim, "screen_slide_out_twn3", 130, header_y)
end

local function Sr4_coop_set_back_out(list_y, header_y)
	Sr4_coop_set_tween(Screen_back_out_anim, "back_out_twn3", 100, list_y)
	Sr4_coop_set_tween(Screen_back_out_anim, "back_out_twn2", 130, header_y)
end

local function Sr4_coop_reset_tweens()
	Sr4_coop_set_active(267, 210)
	Sr4_coop_set_back_out(267, 210)
end

local function Sr4_coop_redraw(sel)
	if List == nil or Data == nil then
		return
	end
	if type(sel) ~= "number" or sel < 1 then
		sel = 1
	end
	if sel > #Data then
		sel = #Data
	end
	if sel < 1 then
		sel = 1
	end
	List:set_properties(nil, nil, nil, nil, nil, nil, true)
	List:draw_items(Data, sel, Screen_width, 10)
end

-- Native hint bar (Vdo_hint_bar keycaps): B back always; on sr4fix.ini rows
-- (PC) X restore defaults (F1) and Y/F2 apply, matching native Display
-- settings. Descriptions use the native VINT tooltip object (pause) or
-- logged_in_text slot (main menu), never the DirectWrite overlay.
local function Sr4_coop_refresh_hints()
	if Menu_hint_bar == nil or Menu_hint_bar.set_hints == nil then
		return
	end
	local hint_data = {
		{CTRL_MENU_BUTTON_B, "MENU_BACK"},
	}
	local id = nil
	if List ~= nil and List.get_id ~= nil then
		id = List:get_id()
	end
	if game_get_platform() == "PC" and id ~= nil and Sr4_is_cfg_id(id) then
		hint_data[#hint_data + 1] = {CTRL_BUTTON_X, "MENU_RESTORE_DEFAULTS"}
		hint_data[#hint_data + 1] = {CTRL_BUTTON_Y, "PLT_MENU_APPLY", "F2"}
	end
	Menu_hint_bar:set_hints(hint_data)
	if In_pause_menu == true and Menu_hint_bar.set_visible ~= nil then
		Menu_hint_bar:set_visible(true)
	end
end

local function Sr4_coop_refresh_crumb()
	local id = nil
	if List ~= nil and List.get_id ~= nil then
		id = List:get_id()
	end
	if In_pause_menu == true then
		-- Pause CO-OP: native VINT tooltip object for sr4fix.ini rows only.
		Sr4_coop_tip_show(id)
		return
	end
	-- Main-menu CO-OP OPTIONS: native bottom-left VINT slot (logged_in_text);
	-- never write the header crumb.
	Sr4_coop_mainmenu_info(id)
end

local function Sr4_coop_refresh_ui()
	Sr4_coop_refresh_hints()
	Sr4_coop_refresh_crumb()
end

-- Dialog close callback: restore the pause CO-OP info line for the currently
-- selected row after a warning dialog opened by co-op/config flows closes.
function Sr4_coop_dialog_closed(result, action)
	Sr4_coop_refresh_ui()
end

local function Sr4_coop_bind_mouse()
	if Mouse_input_tracker ~= nil then
		Mouse_input_tracker:remove_all()
		if Menu_hint_bar ~= nil and Menu_hint_bar.add_mouse_inputs ~= nil then
			Menu_hint_bar:add_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
		end
		List:add_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
		Mouse_input_tracker:subscribe(true)
	end
	if Menu_hint_bar ~= nil and Menu_hint_bar.set_highlight ~= nil then
		Menu_hint_bar:set_highlight(0)
	end
end

local function Sr4_coop_push_invite()
	Sr4_state.coop_last_sel = List:get_selection()
	if In_pause_menu == true then
		-- Push animation of this screen uses back_out_twn2/3 at the active layout.
		Sr4_coop_set_back_out(140, 83)
		Sr4_coop_tip_show(nil)
	else
		-- Hide the main-menu bottom description while the invite screen is up;
		-- gained_focus restores it on return for cfg rows.
		Sr4_coop_mainmenu_info(nil)
	end
	menu_common_transition_push("pause_invite_friends")
end

local function Sr4_coop_after_data_change(keep_id)
	local sel = 1
	if keep_id ~= nil then
		for i = 1, #Data do
			if Data[i].id == keep_id then
				sel = i
				break
			end
		end
	end
	Sr4_coop_redraw(sel)
	Sr4_coop_bind_mouse()
	Sr4_coop_refresh_ui()
end

-- Rebuild rows + redraw keeping the current selection id (language/options
-- may change while staged sr4fix.ini values in Sr4_state.coop_pending stay).
local function Sr4_coop_rebuild_keep()
	local cur_id = nil
	if List ~= nil and List.get_id ~= nil then
		cur_id = List:get_id()
	end
	pause_co_op_build_data()
	Sr4_coop_after_data_change(cur_id)
end

-- Stage one settings-row change (called from update_option after the native
-- list slider moved): only records the pending value; nothing is written or
-- applied until F2/Y Apply, matching pause_options_display_pc.
local function Sr4_coop_stage_cfg_option(id)
	local key = Sr4_cfg_key_for_id(id)
	if key == nil then
		return
	end
	local item = List:get_data_from_id(id)
	if item == nil or item.current_value == nil or item.option_values == nil then
		return
	end
	local value = item.option_values[item.current_value]
	if value == nil then
		return
	end
	if key == "mode" and coop_is_active ~= nil and coop_is_active() then
		-- Native online shutdown/reinit cannot run inside an active co-op
		-- session; keep the saved mode and tell the player instead.
		local saved = nil
		if sr4fix_cfg_get ~= nil then
			saved = sr4fix_cfg_get("mode")
		end
		if saved ~= nil then
			saved = tostring(saved)
		end
		if saved == nil or value ~= saved then
			Sr4_coop_rebuild_keep()
			dialog_box_message("MENU_TITLE_WARNING", Sr4_trl(
				"Online mode cannot be changed during a co-op session. Leave the session and try again.",
				"Мережевий режим не можна змінити під час кооперативної сесії. Вийдіть із сесії та спробуйте ще раз."),
				nil, nil, "Sr4_coop_dialog_closed")
			return
		end
	end
	if Sr4_state.coop_pending == nil then
		Sr4_state.coop_pending = {}
	end
	Sr4_state.coop_pending[key] = value
	Sr4_state.coop_pending_defaults = false
	Sr4_state.coop_dirty = true
	if Menu_hint_bar ~= nil and Menu_hint_bar.set_visible ~= nil then
		Menu_hint_bar:set_visible(true)
	end
end

-- F1/X restore defaults: stage every sr4fix.ini default without writing
-- (mirrors options_display_revert). Blocked while an active co-op session
-- would need an online mode change.
local function Sr4_coop_stage_defaults()
	if coop_is_active ~= nil and coop_is_active() and sr4fix_cfg_get ~= nil then
		local cur = sr4fix_cfg_get("mode")
		if cur ~= nil then
			cur = tostring(cur)
		end
		if cur ~= "auto" then
			Sr4_coop_rebuild_keep()
			dialog_box_message("MENU_TITLE_WARNING", Sr4_trl(
				"Online mode cannot be changed during a co-op session. Leave the session and try again.",
				"Мережевий режим не можна змінити під час кооперативної сесії. Вийдіть із сесії та спробуйте ще раз."),
				nil, nil, "Sr4_coop_dialog_closed")
			return
		end
	end
	Sr4_state.coop_pending = {
		mode = "auto",
		stability = "1",
		loading = "0",
		loading_async = "0",
		diagnostics = "0",
		verbose = "0",
	}
	Sr4_state.coop_pending_defaults = true
	Sr4_state.coop_dirty = true
	if Menu_hint_bar ~= nil and Menu_hint_bar.set_visible ~= nil then
		Menu_hint_bar:set_visible(true)
	end
	Sr4_coop_rebuild_keep()
end

-- F2/Y Apply and the Apply button of the unsaved-changes dialog: write every
-- staged sr4fix.ini key once, rebuild rows from the real config and warn on
-- failure. Returns true when the screen may leave/continue normally.
local function Sr4_coop_apply_pending()
	if Sr4_state.coop_dirty ~= true and Sr4_state.coop_pending == nil then
		return true
	end
	local pending = Sr4_state.coop_pending or {}
	local was_defaults = Sr4_state.coop_pending_defaults == true
	local keys = { "mode", "stability", "loading", "loading_async", "diagnostics", "verbose" }
	local any_fail = false
	local mode_failed = false
	local mode_blocked = false
	local pending_mode = pending["mode"]
	if pending_mode ~= nil and coop_is_active ~= nil and coop_is_active() then
		local saved = nil
		if sr4fix_cfg_get ~= nil then
			saved = sr4fix_cfg_get("mode")
		end
		if saved ~= nil then
			saved = tostring(saved)
		end
		if saved == nil or pending_mode ~= saved then
			mode_blocked = true
			pending_mode = nil
		end
	end
	for i = 1, #keys do
		local key = keys[i]
		local value = pending[key]
		if key == "mode" then
			value = pending_mode
		end
		if value ~= nil then
			local saved = nil
			if sr4fix_cfg_get ~= nil then
				saved = sr4fix_cfg_get(key)
			end
			if saved ~= nil then
				saved = tostring(saved)
			end
			-- Only write keys whose staged value differs from the saved one
			-- (mirrors native apply without redundant ini writes).
			if saved == nil or saved ~= tostring(value) then
				local ok = false
				if sr4fix_cfg_set ~= nil then
					ok = sr4fix_cfg_set(key, value) == true
				end
				if not ok then
					any_fail = true
					if key == "mode" then
						local st = nil
						if sr4fix_mode_switch_status ~= nil then
							st = sr4fix_mode_switch_status()
						end
						if type(st) == "number" and st < 0 then
							mode_failed = true
						end
					end
				end
			end
		end
	end
	Sr4_state.coop_pending = nil
	Sr4_state.coop_pending_defaults = false
	Sr4_state.coop_dirty = false
	Sr4_coop_rebuild_keep()
	if mode_blocked then
		dialog_box_message("MENU_TITLE_WARNING", Sr4_trl(
			"Online mode cannot be changed during a co-op session. Leave the session and try again.",
			"Мережевий режим не можна змінити під час кооперативної сесії. Вийдіть із сесії та спробуйте ще раз."),
			nil, nil, "Sr4_coop_dialog_closed")
	elseif mode_failed then
		dialog_box_message("MENU_TITLE_WARNING", Sr4_trl(
			"Could not switch the online mode. The previous mode was kept.",
			"Не вдалося перемкнути мережевий режим. Залишено попередній режим."),
			nil, nil, "Sr4_coop_dialog_closed")
	elseif any_fail then
		if was_defaults then
			dialog_box_message("MENU_TITLE_WARNING", Sr4_trl(
				"Could not save the SR4 Fix defaults to sr4fix.ini. Check that the game folder is writable.",
				"Не вдалося зберегти типові налаштування SR4 Fix у sr4fix.ini. Перевірте, чи дозволено запис у теку гри."),
				nil, nil, "Sr4_coop_dialog_closed")
		else
			dialog_box_message("MENU_TITLE_WARNING", Sr4_trl(
				"Could not save the SR4 Fix setting to sr4fix.ini. Check that the game folder is writable.",
				"Не вдалося зберегти налаштування SR4 Fix у sr4fix.ini. Перевірте, чи дозволено запис у теку гри."),
				nil, nil, "Sr4_coop_dialog_closed")
		end
	end
	return not (any_fail or mode_blocked)
end

-- Leave the co-op screen after cleanup (native Display accept/cancel/back
-- sequence: active slide-out anchors, unsubscribe inputs, pop the stack).
local function Sr4_coop_pop_screen()
	if In_pause_menu == true then
		Sr4_coop_set_slide_out_active(140, 83)
	end
	Input_tracker:subscribe(false)
	if Mouse_input_tracker ~= nil then
		Mouse_input_tracker:subscribe(false)
	end
	List:enable_toggle_input(false)
	menu_common_stack_remove()
	menu_common_transition_pop(1)
end

local function Sr4_invite_checks(channel)
	if game_is_connected_to_network() == false then
		if game_get_platform() ~= "NX64" then
			dialog_box_message("MENU_TITLE_WARNING", "NO_NETWORK_CONNECTION", nil, nil, "Sr4_coop_dialog_closed")
		end
		return false
	end
	if channel == "epic" and game_is_connected_to_service() == false then
		if game_get_platform() == "NX64" then
			dialog_box_message("MENU_TITLE_WARNING", "NOT_LOGGED_IN_NX64", nil, nil, "Sr4_coop_dialog_closed")
		elseif game_is_pc_epicstore() == true then
			dialog_box_message("MENU_TITLE_WARNING", "NOT_LOGGED_IN_EPIC", nil, nil, "Sr4_coop_dialog_closed")
		elseif game_get_platform() == "PC" and (game_get_sub_platform() ~= "PCGP") then
			dialog_box_message("MENU_TITLE_WARNING", "NOT_LOGGED_IN", nil, nil, "Sr4_coop_dialog_closed")
		elseif (game_get_platform() == "XBOX360") or (game_get_platform() == "XBOX3") or (game_get_sub_platform() == "PCGP") then
			dialog_box_message("MENU_TITLE_WARNING", "NOT_LOGGED_IN_XBOX", nil, nil, "Sr4_coop_dialog_closed")
		else
			dialog_box_message("MENU_TITLE_WARNING", "NOT_LOGGED_IN_PS3", nil, nil, "Sr4_coop_dialog_closed")
		end
		return false
	end
	if game_is_signed_in() == false then
		if game_get_platform() == "NX64" then
			dialog_box_message("MENU_TITLE_WARNING", "MULTI_NOT_SIGNED_IN_NX64", nil, nil, "Sr4_coop_dialog_closed")
		elseif game_get_platform() == "PC" and (game_get_sub_platform() ~= "PCGP") then
			dialog_box_message("MENU_TITLE_WARNING", "MULTI_NOT_SIGNED_IN", nil, nil, "Sr4_coop_dialog_closed")
		elseif (game_get_platform() == "XBOX360") or (game_get_platform() == "XBOX3") or (game_get_sub_platform() == "PCGP") then
			dialog_box_message("MENU_TITLE_WARNING", "MULTI_NOT_SIGNED_IN", nil, nil, "Sr4_coop_dialog_closed")
		else
			dialog_box_message("MENU_TITLE_WARNING", "MULTI_NOT_SIGNED_IN_PS3", nil, nil, "Sr4_coop_dialog_closed")
		end
		return false
	end
	return true
end
-- END SR4 Fix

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
		-- In Game, coop not started (SR4 Fix: the native Invite row opens the
		-- combined Steam + Epic invite list on every platform).
		if not game_is_syslink() and game_get_platform() ~= "NX64" and game_get_sub_platform() ~= "PCGP" then
			Data[#Data + 1] = Invite_button
			if game_is_joinable() == false then
				Data[#Data].disabled = true
				Data[#Data].toggle_disabled = true
			else
				Data[#Data].disabled = false
				Data[#Data].toggle_disabled = false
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

	-- BEGIN SR4 Fix: sr4fix.ini settings editable in-game (native Settings style:
	-- saved immediately and applied live).
	if game_get_platform() == "PC" then
		Data[#Data + 1] = Sr4_make_cfg_row(ID_CFG_MODE, "ONLINE MODE", "МЕРЕЖЕВИЙ РЕЖИМ", "mode")
		Data[#Data + 1] = Sr4_make_cfg_row(ID_CFG_STABILITY, "STABILITY PATCHES", "ПАТЧІ СТАБІЛЬНОСТІ", "stability")
		Data[#Data + 1] = Sr4_make_cfg_row(ID_CFG_LOADING, "LOADING PATCHES", "ПАТЧІ ЗАВАНТАЖЕННЯ", "loading")
		Data[#Data + 1] = Sr4_make_cfg_row(ID_CFG_LOADING_ASYNC, "ASYNC LOADING", "АСИНХРОННЕ ЗАВАНТАЖЕННЯ", "loading_async")
		Data[#Data + 1] = Sr4_make_cfg_row(ID_CFG_DIAGNOSTICS, "DIAGNOSTICS", "ДІАГНОСТИКА", "diagnostics")
		Data[#Data + 1] = Sr4_make_cfg_row(ID_CFG_VERBOSE, "VERBOSE LOG", "ДЕТАЛЬНИЙ ЖУРНАЛ", "verbose")
	end
	-- END SR4 Fix
end

function pause_co_op_menu_init()
	-- Subscribe to the button presses we need
	Sr4_state.coop_active = true
	-- Fresh screen session: no staged (unapplied) sr4fix.ini edits yet.
	Sr4_state.coop_dirty = false
	Sr4_state.coop_pending = nil
	Sr4_state.coop_pending_defaults = false
	Sr4_loc_sync_epoch()
	
	Input_tracker = Vdo_input_tracker:new()
	Input_tracker:add_input("select", "pause_co_op_menu_button_a", 50)
	-- Input_tracker:add_input("pause", "pause_co_op_menu_button_start", 50) -- HVS_TJW, disabling to prevent hang
	Input_tracker:add_input("back", "pause_co_op_menu_button_b", 50)
	Input_tracker:add_input("nav_up", "pause_co_op_menu_nav_up", 50)
	Input_tracker:add_input("nav_down", "pause_co_op_menu_nav_down", 50)
	Input_tracker:add_input("nav_left", "pause_co_op_menu_nav_left", 50)
	Input_tracker:add_input("nav_right", "pause_co_op_menu_nav_right", 50)
	if game_get_platform() == "PC" then
		Input_tracker:add_input("alt_select", "pause_co_op_menu_button_x", 50)
		-- Native Display settings staging: F2 (scancode 60) / gamepad Y apply.
		Input_tracker:add_input("scancode", "pause_co_op_menu_apply", 50, false, 60) --'F2' key
		Input_tracker:add_input("gamepad_y", "pause_co_op_menu_apply", 50)
	end
	Input_tracker:subscribe(false)

	if vint_is_std_res() then
		Screen_width = 750
	else
		Screen_width = 840
	end

	-- SR4 Fix: remember whether the pause-menu instance is open so invite/back
	-- transitions return to the active layout (140/83) instead of rest 267/210.
	Sr4_state.coop_menu_open = (In_pause_menu == true)
	
	--Initialize Header
	Header_obj:set_text("MAINMENU_COOP", Screen_width)

	if In_pause_menu == true then
		-- Native Display settings layout: list (100,140), header (130,83) via
		-- the shared screen tween slots.
		Sr4_coop_set_active(140, 83)
	else
		-- The main-menu top screen installs its own on_move_cursor tooltip
		-- handler on the shared List; not used on the co-op settings screen.
		List.on_move_cursor = nil
	end
	Sr4_coop_tip_create()

	pause_co_op_build_data()

	-- SR4 Fix: the native stack stores the row id (not the row index), and our
	-- row ids (8, 9, 10..16) no longer match list positions.  Map the stored id
	-- back to its current row so returning from the invite screen keeps the
	-- cursor on the row that opened it.
	local last_option_selected = menu_common_stack_get_index(Data)
	
	-- draw it up (native Display init pattern: set_properties + draw_items)
	Sr4_coop_redraw(last_option_selected)
	
	--Store some locals to the pause menu common for screen processing.
	menu_common_set_list_style(List, Header_obj, Screen_width)
	menu_common_set_screen_data(List, Header_obj, Input_tracker, Screen_back_out_anim, Screen_slide_out_anim)
	
	-- Add mouse input subscriptions for the PC
	if game_get_platform() == "PC" then
		Mouse_input_tracker = Vdo_input_tracker:new()
		Sr4_coop_bind_mouse()
	end
	-- Hints (B back; X restore defaults on sr4fix.ini rows) + description
	Sr4_coop_refresh_ui()
	
	if In_pause_menu then
		Co_op_monitor_thread_h = thread_new("pause_co_op_monitor_co_op_active")
	end
end

function pause_co_op_menu_cleanup()
	-- Idempotent: the screen code calls cleanup before its pop transition and
	-- the engine may also invoke the cleanup lifecycle hook afterwards.
	if Sr4_state.coop_active ~= true then
		return
	end
	Sr4_state.coop_active = false
	Sr4_state.coop_dirty = false
	Sr4_state.coop_pending = nil
	Sr4_state.coop_pending_defaults = false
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

	-- SR4 Fix: pause instance restores the shared screen tween slots to their
	-- native rest anchors (mirrors pause_options_display_pc_cleanup); the
	-- main-menu instance never touches them. Destroy the pause description
	-- object and restore the main-menu description/tooltip hook.
	if In_pause_menu == true then
		Sr4_coop_reset_tweens()
	end
	Sr4_coop_tip_destroy()
	Sr4_coop_info("")
	if In_pause_menu ~= true then
		Sr4_coop_mainmenu_info(nil)
		if game_get_platform() == "PC" and _GetAnyGlobalSilent ~= nil then
			local handler = _GetAnyGlobalSilent("main_menu_coop_top_update_tooltip")
			if handler ~= nil and type(handler) == "function" then
				List.on_move_cursor = handler
				handler()
			end
		end
	end
	Sr4_state.coop_menu_open = false
end

function pause_co_op_menu_nav_up(event, acceleration)
	-- Move highlight up
	List:move_cursor(-1)
	Sr4_coop_refresh_ui()
end

function pause_co_op_menu_nav_down(event, acceleration)
	-- Move highlight down
	List:move_cursor(1)
	Sr4_coop_refresh_ui()
end

function pause_co_op_menu_nav_left(event, acceleration)
	-- only host can change this guy (SR4 Fix settings rows are exempt)
	if not game_get_is_host() and In_pause_menu == true and not Sr4_is_cfg_id(List:get_id()) then
		return
	end

	-- Move highlight left	
	List:move_slider(-1)
	
	update_option(List:get_id())
	Sr4_coop_refresh_ui()
end

function pause_co_op_menu_nav_right(event, acceleration)
	-- only host can change this guy (SR4 Fix settings rows are exempt)
	if not game_get_is_host() and In_pause_menu == true and not Sr4_is_cfg_id(List:get_id()) then
		return
	end

	-- Move highlight right
	List:move_slider(1)
	
	update_option(List:get_id())
	Sr4_coop_refresh_ui()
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
		if current_id == ID_INVITE then
			-- SR4 Fix: one combined invite row opens the merged Steam + Epic
			-- friends list; the primary backend validates sign-in.
			Sr4_state.invite_channel = ""
			if Sr4_invite_checks(Sr4_invite_channel()) == false then
				return
			end
			Coop_connect_operation = COOP_INVITE_LIST
			Sr4_coop_push_invite()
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
		local last_option_selected = 1
		if List ~= nil and List.get_selection ~= nil then
			last_option_selected = List:get_selection()
		end
		pause_co_op_build_data()
		-- draw it up
		Sr4_coop_redraw(last_option_selected)
		Sr4_coop_refresh_ui()
		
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
	-- BEGIN SR4 Fix: stage sr4fix.ini toggles (applied with F2 / Apply changes)
	elseif Sr4_is_cfg_id(option_id) then
		Sr4_coop_stage_cfg_option(option_id)
	-- END SR4 Fix
	end
end

function pause_co_op_menu_button_b(event, acceleration)
	if Tween_done == true then
		if Sr4_state.coop_dirty == true then
			-- Native Display unsaved-changes dialog: Apply / Discard / Cancel.
			local options = { "PLT_MENU_APPLY", "MENU_DISCARD", "CONTROL_CANCEL" }
			dialog_box_open("MENU_CHANGES_MADE_TITLE", "MENU_CHANGES_MADE_BODY", options, "pause_co_op_menu_accept_cancel", 2, DIALOG_PRIORITY_SYSTEM_CRITICAL, false, nil, false, false, nil, 2)
		else
			pause_co_op_menu_accept_cancel(1)
		end
	end
end

function pause_co_op_menu_accept_cancel(result, action)
	if result == 2 then
		-- Canceled: stay on the screen with the staged changes.
		return
	end
	if result == 0 then
		-- Apply staged sr4fix.ini values; on failure keep the screen open so
		-- the warning dialog is shown over the refreshed rows.
		if not Sr4_coop_apply_pending() then
			Sr4_coop_refresh_ui()
			return
		end
	end
	-- result 1 (discard) or applied changes: leave like Back / accept_cancel(1).
	List:button_b()
	pause_co_op_menu_cleanup()
	Sr4_coop_pop_screen()
end

function pause_co_op_menu_apply(event, acceleration)
	if Tween_done ~= true then
		return
	end
	if Sr4_state.coop_dirty == true then
		Sr4_coop_apply_pending()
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
	elseif hint_index == 2 then
		pause_co_op_menu_button_x()
	elseif hint_index == 3 then
		pause_co_op_menu_apply()
	end

	local new_index = List:get_button_index(target_handle)
	if new_index ~= 0 then
		-- Enter an option if the target_handle is in the Mega_list
		List:set_selection(new_index)
		local data = List:return_selected_data()
		if data ~= nil and data.type == TYPE_TOGGLE then
			pause_co_op_menu_nav_right()
		else
			Sr4_coop_refresh_ui()
			pause_co_op_menu_button_a()
		end
		return
	end
	if List:is_left_arrow(target_handle) then
		pause_co_op_menu_nav_left()
	elseif List:is_right_arrow(target_handle) then
		pause_co_op_menu_nav_right()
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
		Sr4_coop_refresh_ui()
	end

end

function pause_co_op_monitor_co_op_active()

	local prev_game_is_joinable = false
	local prev_coop_is_active = false
	
	while true do
		local cur_game_is_joinable = game_is_joinable()
		local cur_coop_is_active = coop_is_active()
		
		if prev_coop_is_active ~= cur_coop_is_active or prev_game_is_joinable ~= cur_game_is_joinable then
			local last_option_selected = 1
			if List ~= nil and List.get_selection ~= nil then
				last_option_selected = List:get_selection()
			end
			pause_co_op_build_data()
			-- draw it up
			Sr4_coop_redraw(last_option_selected)
			Sr4_coop_refresh_ui()
			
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

function pause_co_op_menu_gained_focus()
	-- SR4 Fix: the engine calls this when an invite screen is popped back to
	-- the co-op menu. Mirror pause_options_display_pc_reset: re-apply the
	-- active layout, rebuild localized rows, restore style/screen data, hints,
	-- description, selection and mouse inputs.
	Sr4_loc_sync_epoch()
	if In_pause_menu == true then
		Sr4_state.coop_menu_open = true
		Sr4_coop_set_active(140, 83)
	else
		List.on_move_cursor = nil
	end
	if vint_is_std_res() then
		Screen_width = 750
	else
		Screen_width = 840
	end
	Sr4_coop_tip_create()
	pause_co_op_build_data()
	local sel = Sr4_state.coop_last_sel
	if type(sel) ~= "number" or sel < 1 then
		sel = 1
	end
	Sr4_coop_redraw(sel)
	menu_common_set_list_style(List, Header_obj, Screen_width)
	menu_common_set_screen_data(List, Header_obj, Input_tracker, Screen_back_out_anim, Screen_slide_out_anim)
	Sr4_coop_refresh_ui()
	Sr4_coop_bind_mouse()
end

function pause_co_op_menu_button_x(event, acceleration)
	if game_get_platform() ~= "PC" then
		return
	end
	if not Sr4_is_cfg_id(List:get_id()) then
		return
	end
	dialog_box_confirmation("OPTIONS_MENU_DEFAULTS_TITLE", "OPTIONS_MENU_DEFAULTS_DESC", "pause_co_op_menu_revert", true, true, 1)
end

function pause_co_op_menu_revert(result, action)
	if result ~= 0 then
		Sr4_coop_refresh_ui()
		return
	end
	-- Staged defaults (native options_display_revert): marks dirty, writes
	-- nothing until the player presses F2 Apply / answers Apply.
	Sr4_coop_stage_defaults()
end

-- Deferred next-tick relayout for the co-op options screen (main menu or
-- pause instance) after a live language switch. Only acts while this screen
-- is open; keeps the current row selected and re-runs the native list measure
-- + description/hint refresh.
function Sr4_coop_loc_refresh()
	if Sr4_state.coop_active ~= true then
		return
	end
	if List == nil or Header_obj == nil or Data == nil then
		return
	end
	local sel = 1
	if List.get_selection ~= nil then
		local s = List:get_selection()
		if type(s) == "number" and s >= 1 then
			sel = s
		end
	end
	pause_co_op_build_data()
	if sel > #Data then
		sel = #Data
	end
	if sel < 1 then
		sel = 1
	end
	Sr4_coop_redraw(sel)
	Sr4_coop_refresh_ui()
	if Mouse_input_tracker ~= nil then
		Mouse_input_tracker:remove_all()
		Menu_hint_bar:add_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
		List:add_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
		Mouse_input_tracker:subscribe(true)
	end
end

function pause_co_op_menu_mouse_scroll(event, target_handle, mouse_x, mouse_y, scroll_lines)
	if scroll_lines ~= 0 then
		if List:get_scroll_region_handle() == target_handle then
			List:scroll_list(scroll_lines * -1)
			List:update_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
			Menu_hint_bar:add_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
			Mouse_input_tracker:subscribe(true)
		end
	end
end

function pause_co_op_menu_mouse_drag(event, target_handle, mouse_x, mouse_y)
	if List.scrollbar.tab_grp.handle == target_handle then
		local new_start_index = List.scrollbar:drag_scrolltab(mouse_y, List.num_buttons - (List.max_buttons - 1))
		List:scroll_list(0, new_start_index)
	end
end

function pause_co_op_menu_mouse_drag_release(event, target_handle, mouse_x, mouse_y)
	if List.scrollbar.tab_grp.handle == target_handle then
		local start_index = List:get_visible_indices()
		List.scrollbar:release_scrolltab(start_index, List.num_buttons - (List.max_buttons - 1))
		List:update_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
		Menu_hint_bar:add_mouse_inputs("pause_co_op_menu", Mouse_input_tracker)
		Mouse_input_tracker:subscribe(true)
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
	Sr4_state = { pending_join_kind = "", pending_join_tag = "", coop_channel = "", invite_channel = "", list_filter = "all", coop_menu_open = false, coop_last_sel = 1, coop_tip_h = -1, coop_dirty = false, coop_pending = nil, coop_pending_defaults = false, invite_search_thread = -1, invite_search_active = false, lobby_search_thread = -1, lobby_search_active = false, fix_lang_page = false, fix_last_sel = 1, coop_active = false, invite_active = false, lobby_active = false, coop_top_active = false, fix_active = false, loc_epoch = nil }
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
-- F1 ALL / F2 STEAM / F3 EPIC on the combined friend lists (join, invite,
-- lobby invite) on PC (allow_filter == true). Third tuple element is the PC
-- keycap text drawn by Vdo_hint_button:pc_set_key_text.
function Sr4_invite_hint_data(allow_filter)
	Sr4_apply_colors()
	local hint_data = {
		{CTRL_MENU_BUTTON_B, "MENU_BACK"},
	}
	if allow_filter == true then
		hint_data[#hint_data + 1] = {CTRL_BUTTON_X, Sr4_trl("ALL", "УСІ"), "F1"}
		hint_data[#hint_data + 1] = {CTRL_BUTTON_Y, Sr4_trl("STEAM", "STEAM"), "F2"}
		hint_data[#hint_data + 1] = {CTRL_BUTTON_LB, Sr4_trl("EPIC", "EPIC"), "F3"}
	end
	return hint_data
end

-- Pause co-op layout while open: native settings-style anchors header
-- (130,83), list (100,140) (same as pause_options_display_pc). Rest values
-- stay native 267/210. Invite screens return to these anchors when the co-op
-- screen is the pause-menu one currently open underneath.
function Sr4_coop_back_y()
	if Sr4_state.coop_menu_open == true then
		return 140
	end
	return 267
end

function Sr4_coop_back_header_y()
	if Sr4_state.coop_menu_open == true then
		return 83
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

-- Combined friend lists (invite, join, lobby invite) show Steam and Epic rows
-- in one mixed list; F1/F2/F3 narrow it. "all" = Steam + Epic, "steam" = Steam
-- only, "epic" = Epic only; the filter works even when only one backend is
-- active in this process (the other channel then lists as empty). Kept as an
-- informational helper: the filters themselves are never gated on it.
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
	Sr4_state.list_filter = f
	return f
end

function Sr4_filter_cycle()
	local f = Sr4_filter_state()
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

-- Primary online channel for the combined lists ("steam" or "epic"): used
-- only to pick which native friends overlay opens. EOS passthrough mode uses
-- the Epic overlay, Steam-native (shim) mode uses the Steam overlay.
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

-- Overlay channel for the lobby invite sub-view (same primary rule).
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

function Sr4_online_available()
	if Sr4_is_steam_mode() then
		return Sr4_steam_available()
	end
	return Sr4_steam_available() or Sr4_epic_available() or game_is_pc_epicstore() == true
end

function Sr4_notice_online_unavailable()
	return Sr4_trl("No online service is available. Start Steam or Epic Games and launch the game, or change Online Mode in CO-OP Options.",
		"Онлайн-сервіс недоступний. Запустіть Steam чи Epic Games і гру або змініть мережевий режим у налаштуваннях кооперативу.")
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
	if list_kind == "join" or list_kind == "merged" or list_kind == "invite" then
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
	if list_kind == "join" or list_kind == "merged" or list_kind == "invite" then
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
