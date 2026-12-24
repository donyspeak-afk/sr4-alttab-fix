-- OLD CONSTANTS
DIALOG_RESULT_INVALID 		= -1
DIALOG_ACTION_INVALID 		= -1

DIALOG_ACTION_NONE 			= 0
DIALOG_ACTION_FORCE_CLOSED = 1
DIALOG_ACTION_CLOSE 			= 2
DIALOG_ACTION_NAVIGATE 		= 3

DIALOG_PRIORITY_INFORMATION 		= 0
DIALOG_PRIORITY_ACTION 				= 1
DIALOG_PRIORITY_GAME_CRITICAL		= 2
DIALOG_PRIORITY_SYSTEM_CRITICAL	= 3

DIALOG_RESULT_YES = 0
DIALOG_RESULT_NO 	= 1

-- New stuff...

-- CONSTANTS


-- Dialog Operations
local DIALOG_OPERATION_NEW_DIALOG	= 1
local DIALOG_OPERATION_CLOSE 	 		= 2
local DIALOG_OPERATION_TRANSITION 	= 3
local DIALOG_OPERATION_SUSPEND		= 4
local DIALOG_OPERATION_RESUME			= 8
local DIALOG_OPERATION_REBUILD 		= 16

local Input_tracker	-- Track input for dialogs...
local Pause_input_tracker -- Track input for the pause thing
local Mouse_input_tracker -- Track mouse inputs

local Pause_input_added = false

local Dialogs = {}	-- Where to store all the dialogs coming in from script...
local Dialog_objects = {}
Dialog_object_0 = -1
Dialog_object_1 = -1

local Dialog_current_idx = -1 	-- Index to the current dialog we are going to modify...
local Dialog_current_handle = -1 	-- Handle to the current dialog we are going to modify...

local Dialog_box =  { handles = { } }

local Ignore_input = false

-------------------------------
-- Init Dialog Box....
-------------------------------
function dialog_init()
	-- This is the first screen that can call an interface init...
	-- Spawn any processes that need to happen before anything else...
	
	--This is the first screen that can call an init... So we will take advantage...
	vint_lib_init_buttons()			--Inits all button mappings to globals...
	vint_lib_init_constants()		--Inits any constants that get used by the game...
	
	local Dialog_document_handle = vint_document_find("dialog")
	
	local dialog_box_h = vint_object_find("box")
 
	Dialog_objects[0] = Vdo_dialog:new("box", 0, Dialog_document_handle, "dialog.lua", "Dialog_object_0")
	Dialog_objects[1] = Vdo_dialog:clone(dialog_box_h, 0, Dialog_document_handle, "dialog.lua", "Dialog_object_1")

	Dialog_objects[0]:set_color(COLOR_STORE_REWARDS_PRIMARY, COLOR_STORE_REWARDS_PRIMARY)
	Dialog_objects[1]:set_color(COLOR_STORE_REWARDS_PRIMARY, COLOR_STORE_REWARDS_PRIMARY)

	Dialog_object_0 = Dialog_objects[0]
	Dialog_object_1 = Dialog_objects[1]
	
	--Clone objects...
	vint_set_property(Dialog_objects[0].handle, "depth", -1200)
	vint_set_property(Dialog_objects[1].handle, "depth", -1000)

	Dialog_current_idx = -1
	
	--Hide objects...
	Dialog_objects[0]:hide()
	Dialog_objects[1]:hide()
	
	--Input tracker for the dialog boxes...
	Input_tracker = Vdo_input_tracker:new()
	Input_tracker:add_input("select", 		"dialog_input", 200)
	Input_tracker:add_input("back", 			"dialog_input", 200)
	Input_tracker:add_input("nav_up", 		"dialog_input", 200)
	Input_tracker:add_input("nav_down", 	"dialog_input", 200)
	Input_tracker:add_input("nav_left", 	"dialog_input", 200)
	Input_tracker:add_input("nav_right", 	"dialog_input", 200)
	Input_tracker:add_input("pause", 		"dialog_input", 200)
	Input_tracker:add_input("map", 			"dialog_input", 200)
	Input_tracker:add_input("exit",			"dialog_input", 200)
	Input_tracker:add_input("alt_select", 	"dialog_input", 200)
	if game_get_platform() == "PC" then
		Input_tracker:add_input("scancode", "dialog_input_tab", 50, false, 15) -- tab key
	end

	Input_tracker:subscribe(false)

	-- Pause coop input
	Pause_input_tracker = Vdo_input_tracker:new()	
	Pause_input_tracker:add_input("map", 			"dialog_pause_input", 100)
	Pause_input_tracker:add_input("select", 		"dialog_pause_input", 150)
	Pause_input_tracker:add_input("back", 			"dialog_pause_input", 150)
	Pause_input_tracker:add_input("nav_up", 		"dialog_pause_input", 150)
	Pause_input_tracker:add_input("nav_down", 	"dialog_pause_input", 150)
	Pause_input_tracker:add_input("nav_left", 	"dialog_pause_input", 150)
	Pause_input_tracker:add_input("nav_right", 	"dialog_pause_input", 150)
	Pause_input_tracker:add_input("exit",			"dialog_pause_input", 150)
	Pause_input_tracker:add_input("alt_select", 	"dialog_pause_input", 150)
	Pause_input_tracker:subscribe(false)
	
	-- Mouse input
	if game_get_platform() == "PC" then
		Mouse_input_tracker = Vdo_input_tracker:new()
	end
	
	--Paused stuff
	local paused_h = vint_object_find("paused")
	Dialog_box.handles.paused = paused_h
	Dialog_box.handles.partner_paused = vint_object_find("partner_paused", paused_h)
	Dialog_box.handles.paused_bg = vint_object_find("background", paused_h)
end

function dialog_cleanup()
	--Unsubscribe all inputs...
	Input_tracker:subscribe(false)
	Pause_input_tracker:subscribe(false)
	
	if Mouse_input_tracker ~= nil then
		Mouse_input_tracker:remove_all()
	end
end

-- Dialog input...
function dialog_input(event, acceleration)
	if Ignore_input == false then
	
		-- Hack, only accept nav up, nav down, and select events while not morphing to fix this but where if you spam the enter key on a dialog box, it will render all funny.
		-- For reference, here's the bug "43070: [PC]: UI prompts go blank after accessing crib wardrobe, hitting random keys, then clicking on "save outfit""
		if not Dialog_objects[Dialog_current_idx].morph_playing then
			if event == "nav_up" then		
				if Dialog_objects[Dialog_current_idx]:nav(-1) then
					if Dialog_objects[Dialog_current_idx].current_dialog.options.option_count > 1 then
						game_UI_audio_play("UI_Reward_Store_Menu_Navigation")
					end
				end
			elseif event == "nav_down" then
				if Dialog_objects[Dialog_current_idx]:nav(1) then
					if Dialog_objects[Dialog_current_idx].current_dialog.options.option_count > 1 then
						game_UI_audio_play("UI_Reward_Store_Menu_Navigation")
					end
				end
			elseif event == "select" or event == "pause" then
				if Dialog_objects[Dialog_current_idx]:select() then
					game_UI_audio_play("UI_Main_Menu_Select")
				end
				
				local selected_option_idx = Dialog_objects[Dialog_current_idx]:get_selected()
				if game_get_platform() == "PC" and game_is_active_input_gamepad() == false and Dialog_objects[Dialog_current_idx]:has_second_option(selected_option_idx) == true then
					if Dialog_objects[Dialog_current_idx]:nav(1) then
						game_UI_audio_play("UI_Reward_Store_Menu_Navigation")
					end
				end
			end
		end

		-- Don't worry about the morph for Back events. Otherwise, spinner dialogs aren't cancelable
		if event == "back" then
			if Dialog_objects[Dialog_current_idx]:back() then
				game_UI_audio_play("UI_Main_Menu_Nav_Back")
			end
		end
	end
end

function dialog_input_tab()
	dialog_input("nav_down")
end

function dialog_build(dialog_operation, handle, previous_handle)
	
	if dialog_operation == DIALOG_OPERATION_TRANSITION then
		local dialog_data = Dialogs[previous_handle]
		Dialogs[previous_handle] = { }
		Dialogs[handle] = dialog_data
		
		local dialog = dialog_data.object		
		dialog.dialog_handle = handle
		Dialog_current_handle = handle
		
		-- Disable inputs (because this morphs the dialog)
		dialog_disable_mouse_input()
		
		--Send data to vdo...		
		dialog_data.widgets_count = 0
		vint_dataresponder_request("dialog_populate", "dialog_populate", 0, handle)
		
		dialog:create(dialog_data, true, dialog_box_morph_done)
		dialog:open()
		vint_set_property(dialog_data.object.handle, "depth", (Dialog_current_idx + 1) * -1000)
		
		-- DAD - 4/22/11 - Nav to the default option
		if dialog_data.default > 0 then
			dialog:nav(dialog_data.default)
		end

		-- Mouse inputs are added by dialog_box_morph_done
		Input_tracker:subscribe(true)
		
	elseif dialog_operation == DIALOG_OPERATION_NEW_DIALOG then
		-- determine which object the dialog should go into...
		Dialog_current_idx = Dialog_current_idx + 1
		assert_msg(Dialog_current_idx >= 0 and Dialog_current_idx <= 2, "Invalid Dialog_current_idx DIALOG_OPERATION_NEW_DIALOG")
		local dialog_object = Dialog_objects[Dialog_current_idx]
		dialog_object.dialog_handle = handle
		
		--Build table for dialog entry...
		Dialogs[handle] = {
			object = dialog_object,
			title = -1,
			widgets_count = 0,
		}
		Dialog_current_handle = handle
		
		-- Get dialog  data
		vint_dataresponder_request("dialog_populate", "dialog_populate", 0, handle)

		--Send data to vdo...
		local dialog_data = Dialogs[handle]
		local dialog = dialog_data.object
		dialog:create(dialog_data, false)
		dialog:open(true)
		vint_set_property(dialog_data.object.handle, "depth", (Dialog_current_idx + 1) * -1000)
		
		-- DAD - 4/22/11 - Nav to the default option
		if dialog_data.default > 0 then
			dialog:nav(dialog_data.default)
		end
		
		dialog_add_mouse_inputs(dialog)
		Input_tracker:subscribe(true)
		
		--play dialog sound
		game_UI_audio_play("UI_HUD_Dialog_Critical")
	
	elseif dialog_operation == DIALOG_OPERATION_REBUILD then
		local dialog_data = Dialogs[handle]
		local dialog = dialog_data.object		
		dialog.dialog_handle = handle
		Dialog_current_handle = handle
		
		-- Disable inputs (because this morphs the dialog)
		dialog_disable_mouse_input()
		
		--Send data to vdo...		
		dialog_data.widgets_count = 0
		vint_dataresponder_request("dialog_populate", "dialog_populate", 0, handle)
		
		dialog:create(dialog_data, true, dialog_box_morph_done)
		vint_set_property(dialog_data.object.handle, "depth", (Dialog_current_idx + 1) * -1000)
		
		-- DAD - 4/22/11 - Nav to the default option
		if dialog_data.default > 0 then
			dialog:nav(dialog_data.default)
		end

		--Mouse inputs are added by dialog_box_morph_done
		--Input_tracker:subscribe(true)

	elseif dialog_operation == DIALOG_OPERATION_CLOSE then
		local dialog_data = Dialogs[handle]
		Sr4_dialog_clear_extras(handle)
		local dialog = dialog_data.object
		dialog:close()
		
		local shift_index = -1
		for i, dlg in pairs(Dialog_objects) do
			if dlg.dialog_handle == handle then
				if i < Dialog_current_idx then
					shift_index = i
				end
			end
		end
		
		-- shuffle the dialogs so that Dialog_current_idx is correct
		-- and we don't lose any of the dialog objects
		if shift_index >= 0 then
			local temp = Dialog_objects[shift_index]	-- Store the closing dialog object
			
			-- Shift all the dialogs back one
			for i = shift_index + 1, #Dialog_objects do
				Dialog_objects[i - 1] = Dialog_objects[i]
			end
			
			-- Push the closing one to the end
			Dialog_objects[#Dialog_objects] = temp
			
			-- Current Index should now point correctly to the current dialog
		end
		
		Dialog_current_idx = Dialog_current_idx - 1
		assert_msg(Dialog_current_idx == -1 or Dialog_current_idx == 1, "Invalid Dialog_current_idx DIALOG_OPERATION_CLOSE")
		if Dialog_current_idx < 0 then 
			Input_tracker:subscribe(false)
			dialog_disable_mouse_input()
		else
			dialog_add_mouse_inputs(Dialog_objects[Dialog_current_idx])
		end
	end
end

-------------------------------------------------------------------------------
-- Populates our dialog box... this is called via dataresponder...
-------------------------------------------------------------------------------
function dialog_populate(handle, widget_type, ...)

	-- process standard type widgets...	
	local widget = {}
	widget.type = widget_type

	--process odd type widgets first...
	if widget_type == DIALOG_WIDGET_TYPE_TITLE then
		-- Populate title
		widget.title = arg[1]	--Title of the dialog.
		Dialogs[handle].default = arg[2] -- Default selection
	elseif widget_type == DIALOG_WIDGET_TYPE_OPTION then
		--Add option to dialog
		widget.has_second_option 	= arg[1]		--Do we have second option or not?
		widget.disabled 				= arg[2]		--Is the option disabled? So we can make it display differently and the user cannot select it.
		widget.tag_1		 			= arg[3]		--tag for first part of option
		widget.tag_2 		 			= arg[4]		--tag for second part of option
		widget.option_id 				= arg[5]		--ID of option... this gets passed back to game so we know what has been selected
	elseif widget_type == DIALOG_WIDGET_TYPE_TEXT then
		--Text field for dialog...
		widget.text_tag	 	= arg[1]		--The text tag for the widget.
		widget.num_lines 		= arg[2]		--How many lines we should make the widget...
		widget.is_waiting 	= arg[3]		--Determines if this text line should be a cancel/waiting button...(HACK FOR SPINNER TYPES)
		widget.is_massive 	= arg[4]		--If this is a massive text block... used for things like EULAs. This is so we can have a special way to display this.
	elseif widget_type == DIALOG_WIDGET_TYPE_IMAGE then
		--Image field for dialog...
		widget.image_name		= arg[1]		--Image name to display.
	elseif widget_type == DIALOG_WIDGET_TYPE_SPINNER then
		--Spinner field for dialog...
		widget.spinner_txt	= arg[1]		--This is the text that goes along with the spinner.
	end
	
	local widget_num = Dialogs[handle].widgets_count
	Dialogs[handle][widget_num] = widget
	Dialogs[handle].widgets_count = widget_num + 1
	Sr4_dialog_populate_extra(handle, widget_type)
end

function do_define_test(dialog_handle, widget_type, ...)
end

------------------------------------
--[	Lua Dialog Box Interface	]--
------------------------------------
function dialog_box_confirmation(header, body, callback, is_close_on_death, is_close_on_damage, default)
	if default == nil then
		default = 0
	end
	local priority = DIALOG_PRIORITY_ACTION
	local options = { [0] = "CONTROL_YES", [1] = "CONTROL_NO" }
	return dialog_box_open(header, body, options, callback, default, priority, true, nil, is_close_on_death, is_close_on_damage)
end

function dialog_box_destructive_confirmation(header, body, callback)
	local priority = DIALOG_PRIORITY_ACTION
	local options = { [0] = "CONTROL_YES", [1] = "CONTROL_NO" }
	local default = 1
	return dialog_box_open(header, body, options, callback, default, priority, true)
end

function dialog_box_message(header, body, is_close_on_death, is_close_on_damage, callback)
	local default = 0
	local priority = DIALOG_PRIORITY_ACTION
	local options = { [0] = "CONTROL_CONTINUE" }
	return dialog_box_open(header, body, options, callback, 0, priority, false, nil, is_close_on_death, is_close_on_damage)
end

function dialog_box_message_critical(header, body, is_close_on_death, is_close_on_damage)
	local default = 0
	local priority = DIALOG_PRIORITY_SYSTEM_CRITICAL
	local options = { [0] = "CONTROL_CONTINUE" }
	return dialog_box_open(header, body, options, nil, 0, priority, false, nil, is_close_on_death, is_close_on_damage)
end

function dialog_box_open(header, body, options, callback, default, priority, is_confirmation, is_spinner, is_close_on_death, is_close_on_damage, is_close_on_mission_end, back_option)
	priority = priority or DIALOG_PRIORITY_ACTION
	callback = callback or "dialog_box_do_nothing"
	is_confirmation = is_confirmation or false
	is_spinner = is_spinner or false
	is_close_on_death = is_close_on_death or true
	is_close_on_damage = is_close_on_damage or false
	is_close_on_mission_end = is_close_on_mission_end or true
	back_option = back_option or -1
	
	local handle = dialog_box_create_internal(header, body, callback, priority, is_confirmation, is_spinner, options[0], options[1], options[2], options[3], default, is_close_on_death, is_close_on_damage, is_close_on_mission_end, back_option)
	return handle
end

function dialog_box_do_nothing()
end

function dialog_box_morph_done()
	if Dialog_current_idx > -1 then
		dialog_add_mouse_inputs(Dialog_objects[Dialog_current_idx])
	end
end

-------------------------------------------------------------------------------
-- Mouse functions
-------------------------------------------------------------------------------

function dialog_add_mouse_inputs(dialog)
	if Mouse_input_tracker ~= nil then
		Mouse_input_tracker:remove_all(true)
		dialog:add_mouse_inputs("dialog_mouse_click", "dialog_mouse_move", Mouse_input_tracker, 150)
		Mouse_input_tracker:subscribe(true, true)
	end
end

function dialog_disable_mouse_input()
	if Mouse_input_tracker ~= nil then
		Mouse_input_tracker:remove_all(true)
	end
end

function dialog_mouse_move(event, target_handle)
	if Dialog_objects[Dialog_current_idx] ~= nil then
		if Ignore_input == false and not Dialog_objects[Dialog_current_idx].morph_playing then
			
			local hint_index = Dialog_objects[Dialog_current_idx].hint_bar:get_hint_index(target_handle)
			
			if hint_index == 1 then
				Dialog_objects[Dialog_current_idx].hint_bar:set_highlight(hint_index)
			else
				Dialog_objects[Dialog_current_idx].hint_bar:set_highlight(0)
			end

			local option_id = Dialog_objects[Dialog_current_idx]:get_option_index(target_handle)
			if option_id > -1 then
				Dialog_objects[Dialog_current_idx]:highlight_option(option_id)
				game_UI_audio_play("UI_Reward_Store_Menu_Navigation")	
			end
		end
	end
end

function dialog_mouse_click(event, target_handle)
	if Ignore_input == false and not Dialog_objects[Dialog_current_idx].morph_playing then
		local hint_index = Dialog_objects[Dialog_current_idx].hint_bar:get_hint_index(target_handle)
		if hint_index == 1 then
			if Dialog_objects[Dialog_current_idx]:back() then
				game_UI_audio_play("UI_Main_Menu_Nav_Back")
			end
		end
		local option_id = Dialog_objects[Dialog_current_idx]:get_option_index(target_handle)
		if option_id > -1 then
			Dialog_objects[Dialog_current_idx]:highlight_option(option_id)
			Dialog_objects[Dialog_current_idx]:select()
			game_UI_audio_play("UI_Main_Menu_Select")
		end
	end
end

-------------------------------------------------------------------------------
-- Paused....
-------------------------------------------------------------------------------
Dialog_pause_disconnect_dialog_handle = 0
Dialog_pause_partner_paused = false
Dialog_pause_allow_disconnect = false

-------------------------------------------------------------------------------
-- Shows the simplified pause screen... this is called via game code.
-- @param partner_paused				did the coop player pause the game?
-- @param	just_show_disconnect		does not indicate that the secondary player has paused.(used in special cases)
-------------------------------------------------------------------------------
function dialog_pause_show(partner_paused, just_show_disconnect)
	local h = Dialog_box.handles

	vint_set_property(h.paused, "visible", true)
	vint_set_property(h.paused, "alpha", 1)
	vint_set_property(h.paused_bg, "visible", true)
	
	if partner_paused or just_show_disconnect then
		vint_set_property(h.partner_paused, "visible", true)
		vint_set_property(h.partner_paused, "alpha", 1)
		if partner_paused then
			Dialog_pause_partner_paused = true
			vint_set_property(h.partner_paused, "text_tag", "DIALOG_PAUSE_START_TO_DISCONNECT")
		end
		if just_show_disconnect then
			Dialog_pause_allow_disconnect = true
			vint_set_property(h.partner_paused, "text_tag", "COOP_DISCONNECT")
		end
	else
		--Hide partner paused...
		vint_set_property(h.partner_paused, "visible", false)
		vint_set_property(h.partner_paused, "alpha", 0)
		Dialog_pause_partner_paused = false
		Dialog_pause_allow_disconnect = false
	end
	
	if partner_paused then
		--make sure we only remove the pause input once...
		if Pause_input_added == true then
			Pause_input_tracker:remove_input("pause")
			Pause_input_added = false 
		end
	else
		if Pause_input_added == false then
			Pause_input_tracker:add_input("pause", 		"dialog_pause_input", 100)
			Pause_input_added = true
		end 
	end

	Pause_input_tracker:subscribe(true)
end

-------------------------------------------------------------------------------
-- Hides the simplified pause screen... this is called via game code.
-------------------------------------------------------------------------------
function dialog_pause_hide()
	local h = Dialog_box.handles

	vint_set_property(h.paused, "visible", false)
	vint_set_property(h.partner_paused, "visible", false)
	vint_set_property(h.paused_bg, "visible", false)
		
	if Dialog_pause_disconnect_dialog_handle  ~= 0 then
		dialog_box_force_close(Dialog_pause_disconnect_dialog_handle)
		Dialog_pause_disconnect_dialog_handle = 0
	end
	
	--	Unsubscribe to input
	Pause_input_tracker:subscribe(false)
end

function dialog_pause_disconnect(result, action)
	if result == 0 then
		dialog_box_disconnect()
	else
		Pause_input_tracker:subscribe(true)
	end
	
	Dialog_pause_disconnect_dialog_handle = 0
end

function dialog_pause_input(event, accelleration)
	if Ignore_input == false then
		if Dialog_pause_partner_paused == true then
			if event == "map" then
				--Map is the button to exit out of a partner paused situation
				local options = { [0] = "CONTROL_YES", [1] = "CONTROL_NO" }
				Dialog_pause_disconnect_dialog_handle = dialog_box_open("MENU_TITLE_WARNING", "DIALOG_PAUSE_DISCONNECT_PROMPT", options, "dialog_pause_disconnect", 1, DIALOG_PRIORITY_SYSTEM_CRITICAL, true, nil, false, false)
				Pause_input_tracker:subscribe(false)
			end
		else
			if event == "map" and Dialog_pause_allow_disconnect == true then
				--Map is the button to exit out of a partner paused situation
				local options = { [0] = "CONTROL_YES", [1] = "CONTROL_NO" }
				Dialog_pause_disconnect_dialog_handle = dialog_box_open("MENU_TITLE_WARNING", "DIALOG_PAUSE_DISCONNECT_PROMPT", options, "dialog_pause_disconnect", 1, DIALOG_PRIORITY_SYSTEM_CRITICAL, true, nil, false, false)
				Pause_input_tracker:subscribe(false)
			elseif event == "pause" then
				--Pause is the event in a normal paused situation.
				dialog_pause_unpause()
			end
		end
	end
end

-------------------------------------------------------------------------------
-- UTILITY FUNCTIONS
-------------------------------------------------------------------------------
-- helper function to set a text tag
function dialog_box_set_tag(handle, value)
	if type(value) == "number" then
		vint_set_property(handle, "text_tag_crc", value)
	elseif type(value) == "string" then
		vint_set_property(handle, "text_tag", value)
	else
	
	end
end

-- set whether the dialog ignores input
function dialog_ignore_input(value)
	Ignore_input = value
end

function dialog_text_update(option_idx, new_text)
	assert_msg(Dialog_current_idx >= 0 and Dialog_current_idx <= 2, "Invalid Dialog_current_idx in dialog_text_update")
	Dialog_objects[Dialog_current_idx]:set_option_text(option_idx, new_text, true, dialog_box_morph_done)
end

function dialog_select_next()
	Dialog_objects[Dialog_current_idx]:nav(1)
	local selected_option_idx = Dialog_objects[Dialog_current_idx]:get_selected()
	if Dialog_objects[Dialog_current_idx]:has_second_option(selected_option_idx) == true then
		Dialog_objects[Dialog_current_idx]:select()
	end
end

-------------------------------------------------------------------------------
-- Test Functions...
-------------------------------------------------------------------------------
function dialog_test_populate(handle)
		dialog_populate(handle, DIALOG_WIDGET_TYPE_TITLE, 		"EULA!")
		dialog_populate(handle, DIALOG_WIDGET_TYPE_SPINNER, 	"Waiting for coop player. Waiting for coop player. Waiting for coop player. Waiting for coop player.")		

		--dialog_populate(handle, DIALOG_WIDGET_TYPE_TEXT,		"Lorem ipsum dolor sit amet, consectetur adipiscing elit. Vivamus sapien lectus, rhoncus eu malesuada at, sodales sed eros. Sed sollicitudin, lorem sed laoreet convallis, neque tortor placerat diam, vitae accumsan enim ante sit amet turpis. Curabitur tempor posuere mollis. Vivamus quam nisl, ultricies at tempus ut, varius id erat. Integer iaculis enim a velit sodales laoreet ultricies justo tincidunt. Vestibulum sagittis dolor lacus. Quisque varius ultrices risus sed adipiscing. Donec sit amet leo nec nisi mollis sodales. Nullam velit orci, ornare a dignissim quis, luctus in ipsum. Proin convallis felis leo, ac lacinia nunc. Donec eu ligula tellus, a molestie mauris. Quisque rutrum velit eget diam viverra vel congue ligula mollis. Etiam at consectetur nulla. Nunc et semper augue. Maecenas rutrum dui ut metus dapibus venenatis. In hac habitasse platea dictumst. Nullam aliquet metus non nibh porta eget convallis justo tristique. Cras erat augue, facilisis tempor suscipit a, placerat quis risus. ", 	"YES2", 	1)
--		dialog_populate(handle, DIALOG_WIDGET_TYPE_IMAGE, 		"ui_homie_pierce")
--		dialog_populate(handle, DIALOG_WIDGET_TYPE_IMAGE, 		"ui_homie_pierce")
	--	dialog_populate(handle, DIALOG_WIDGET_TYPE_IMAGE, 		"ui_hud_inv_melee_bat")
	--	dialog_populate(handle, DIALOG_WIDGET_TYPE_SPINNER, 	"This is some spinner text that i'm using to set everything to..")		
	--	dialog_populate(handle, DIALOG_WIDGET_TYPE_TEXT,		"Lorem ipsum dolor sit amet, consectetur adipiscing elit. Vivamus sapien lectus, rhoncus eu malesuada at, sodales sed eros. Sed sollicitudin, lorem sed laoreet convallis, neque tortor placerat diam, vitae accumsan enim ante sit amet turpis. Curabitur tempor posuere mollis. Vivamus quam nisl, ultricies at tempus ut, varius id erat. Integer iaculis enim a velit sodales laoreet ultricies justo tincidunt. Vestibulum sagittis dolor lacus. Quisque varius ultrices risus sed adipiscing. Donec sit amet leo nec nisi mollis sodales. Nullam velit orci, ornare a dignissim quis, luctus in ipsum. Proin convallis felis leo, ac lacinia nunc. Donec eu ligula tellus, a molestie mauris. Quisque rutrum velit eget diam viverra vel congue ligula mollis. Etiam at consectetur nulla. Nunc et semper augue. Maecenas rutrum dui ut metus dapibus venenatis.", 	0)
		
--	dialog_populate(handle, DIALOG_WIDGET_TYPE_TEXT,		"This is a block of text that we are using to represent word wrap. and more complicated matters", 	"YES2", 	1)

	--dialog_populate(handle, DIALOG_WIDGET_TYPE_TEXT,		"This is a block of text that we are using to", 	"YES2", 	1)
		--dialog_populate(handle, DIALOG_WIDGET_TYPE_SPINNER, 	"This is some spinner text that i'm using to set everything to..")		
	--	dialog_populate(handle, DIALOG_WIDGET_TYPE_OPTION,	 	"ZOMG WHAT UP?!",	nil, 	0)
		dialog_populate(handle, DIALOG_WIDGET_TYPE_OPTION,	 	"ACCEPT",	"", 	0)
	--	dialog_populate(handle, DIALOG_WIDGET_TYPE_OPTION, 		"REALLY LONG O...",	"FORTYNINE",	1)

	 dialog_populate(handle, DIALOG_WIDGET_TYPE_OPTION, 		"ZOMG REALLY LONG TEXT",	"YES2",	0)
	--	dialog_populate(handle, DIALOG_WIDGET_TYPE_OPTION, 		"RAD2",	"NO...",	4)
--		dialog_populate(handle, DIALOG_WIDGET_TYPE_OPTION, 		"RAD2",	"NOKAY",	5)
	--	dialog_populate(handle, DIALOG_WIDGET_TYPE_OPTION, 		"RAD2",	"NOKAY",	6)
end

function do_test_dialog()
	dialog_test_populate(0)
	Dialog_objects[0]:create(Dialogs[handle], false, false)
end


-- BEGIN SR4 Fix: multi-option native dialog (Lua-only Plan B)
-- Native dialog_box_open / dialog_box_create_internal pass only 4 option
-- strings, and dialog_populate is the engine's widget-push target.  This
-- block keeps native usage untouched and lets dialog_box_open_many() pass
-- the first 4 labels to the native binding, then append the remaining labels
-- as OPTION widgets once the engine's OPTION pushes for that handle finish.
local Sr4_dialog_extra_pending = {} -- handle -> { extras = { labels }, expected = k }
local Sr4_dialog_extra_active = {}  -- handle -> state while the engine pushes widgets

function Sr4_dialog_clear_extras(handle)
	Sr4_dialog_extra_pending[handle] = nil
	Sr4_dialog_extra_active[handle] = nil
end

function Sr4_dialog_populate_extra(handle, widget_type)
	if widget_type == DIALOG_WIDGET_TYPE_TITLE then
		local p = Sr4_dialog_extra_pending[handle]
		if p ~= nil then
			Sr4_dialog_extra_active[handle] = { extras = p.extras, expected = p.expected, seen = 0 }
		else
			Sr4_dialog_extra_active[handle] = nil
		end
		return
	end
	if widget_type ~= DIALOG_WIDGET_TYPE_OPTION then
		return
	end
	local st = Sr4_dialog_extra_active[handle]
	if st == nil then
		return
	end
	st.seen = st.seen + 1
	if st.seen < st.expected then
		return
	end
	Sr4_dialog_extra_active[handle] = nil
	local d = Dialogs[handle]
	if d == nil then
		return
	end
	for i = 1, #st.extras do
		local widget_num = d.widgets_count
		d[widget_num] = {
			type = DIALOG_WIDGET_TYPE_OPTION,
			has_second_option = false,
			disabled = false,
			tag_1 = st.extras[i],
			tag_2 = "",
			option_id = st.expected + i - 1,
		}
		d.widgets_count = widget_num + 1
	end
end

function dialog_box_open_many(header, body, labels, callback, default, priority)
	if labels == nil then
		return nil
	end
	local n = #labels
	local k = n
	if k > 4 then
		k = 4
	end
	if k < 1 then
		return nil
	end
	local handle = dialog_box_create_internal(header, body,
		callback or "dialog_box_do_nothing",
		priority or DIALOG_PRIORITY_ACTION, false, false,
		labels[1], labels[2], labels[3], labels[4],
		default or 0, true, false, true, -1)
	if n > k and handle ~= nil then
		local extras = {}
		for i = k + 1, n do
			extras[#extras + 1] = labels[i]
		end
		Sr4_dialog_extra_pending[handle] = { extras = extras, expected = k }
	end
	return handle
end
-- END SR4 Fix multi-option native dialog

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
	Sr4_state = { pending_join_kind = "", pending_join_tag = "", coop_channel = "", invite_channel = "", list_filter = "all", coop_menu_open = false, coop_last_sel = 1, coop_tip_h = -1, coop_dirty = false, coop_pending = nil, coop_pending_defaults = false, invite_search_thread = -1, invite_search_active = false, lobby_search_thread = -1, lobby_search_active = false, fix_lang_dialog_open = false, coop_active = false, invite_active = false, lobby_active = false, coop_top_active = false, fix_active = false, loc_epoch = nil }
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
