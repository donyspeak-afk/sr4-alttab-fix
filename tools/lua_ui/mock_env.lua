-- mock_env.lua - simulated Saints Row IV interface Lua state for mock tests.
--
-- Replicates the engine's system_lib.lua dynamic-globals model (real globals
-- table G gets a metatable; load-time writes go to _DynamicGlobals[chunk],
-- runtime writes go to the first dynamic table that already defines the key)
-- and provides deterministic mocks for native bindings, the VDO widgets and
-- the sr4fix_* Lua bridge.
--
-- The Python runner injects the patched script sources into ENV.src before
-- calling ENV.setup().

local _rawset = rawset
local _rawget = rawget
local _getmetatable = getmetatable
local _setmetatable = setmetatable
local _loadstring = loadstring
local _pcall = pcall
local _error = error
local _type = type
local _tostring = tostring
local _pairs = pairs
local _ipairs = ipairs
local _tonumber = tonumber

local ENV = {}
ENV.src = {}
ENV.delay_stop = false
ENV.delay_stop_value = nil
ENV.assets = { asserts = 0, failures = {} }

-- ---------------------------------------------------------------------------
-- system_lib.lua (verbatim semantics, delay hooked separately below)
-- ---------------------------------------------------------------------------
_UGGlobals = _G
_DynamicGlobals = {}
_ActiveTable = ""

function _CatchNilAssignment(t, k, v)
	if (v == nil) then
		_error("attempted to initialize global variable '"..k.."' with nil value")
	elseif (_ActiveTable ~= "") then
		_rawset( _DynamicGlobals[ _ActiveTable ], k, v )
	else
		_rawset(t, k, v)
	end
end

function _CatchUndefinedGlobalWrite(t, k, v)
	if (v == nil) then
		_error("attempted to initialize global variable '"..k.."' with nil value")
		return
	end

	for i, table in _pairs( _DynamicGlobals ) do
		local val = _rawget( table, k )
		if (val ~= nil) then
			_rawset( table, k, v )
			return
		end
	end

	_error("attempted to write to undefined global variable '"..k.."'")
end

function _GetDynamicGlobal( t, k )
	for i, table in _pairs( _DynamicGlobals ) do
		local v = _rawget( table, k )
		if (v ~= nil) then
			return v
		end
	end

	delay(0.10)

	for i, table2 in _pairs( _DynamicGlobals ) do
		local v2 = _rawget( table2, k )
		if (v2 ~= nil) then
			return v2
		end
	end

	_error("attempted to read undefined global variable '"..k.."'")
end

function _GetAnyGlobalSilent( k )
	local v
	v = _rawget( _UGGlobals, k )
	if v ~= nil then
		return v
	end
	for i, table in _pairs( _DynamicGlobals ) do
		v = _rawget( table, k )
		if v ~= nil then
			return v
		end
	end
	return nil
end

function _PrepareForDynamicGlobals( filename )
	_DynamicGlobals[ filename ] = { }
	_ActiveTable = filename
	_setmetatable( _UGGlobals, {__index = _GetDynamicGlobal, __newindex = _CatchNilAssignment} )
end

function _DynamicGlobalsLoadComplete( )
	_ActiveTable = ""
	_setmetatable( _UGGlobals, {__index = _GetDynamicGlobal, __newindex = _CatchUndefinedGlobalWrite} )
end

function _UnloadDynamicGlobals( filename )
	_rawset( _DynamicGlobals, filename, nil )
end

-- ---------------------------------------------------------------------------
-- Harness state (raw in G)
-- ---------------------------------------------------------------------------
CONF = {}
H = {}
CFG = {}
FRIENDS = {}
EPIC_FRIENDS = {}
EPIC_REMOTE = {}

function ENV.default_conf()
	return {
		steam_mode = true,
		steam_available = true,
		pc_epicstore = false,
		platform = "PC",
		sub_platform = "PC",
		epic_version = "STEAM",
		epic_linked = false,
		joinable = true,
		can_send_invite = true,
		seen_cal = true,
		send_invite_ok = true,
		connected_network = true,
		connected_internet = true,
		validator_result = 1,
		is_host = true,
		coop_starting = false,
		coop_active = false,
		cfg_save_ok = true,
		mode_switch_status = 0,
		lang_live_ok = true,
		syslink = false,
		online_privilege = true,
		native_responder = false,
		epic_available = false,
		epic_refresh_status = 1,
		eos_available = true,
	}
end

function ENV.default_cfg()
	return {
		mode = "auto",
		stability = "1",
		loading = "0",
		loading_async = "0",
		diagnostics = "0",
		verbose = "0",
		language = "auto",
		subtitles_en = "0",
		skip_boot = "0",
	}
end

-- Selectable UI languages returned by the sr4fix_lang_* bridge (the real DLL
-- builds this from the game language table in sr4_config.c).
ENV.lang_options = {
	{ code = "auto", name = "AUTO (GAME)" },
	{ code = "us", name = "ENGLISH" },
	{ code = "fr", name = "FRANÇAIS" },
	{ code = "de", name = "DEUTSCH" },
	{ code = "it", name = "ITALIANO" },
	{ code = "es", name = "ESPAÑOL" },
	{ code = "pl", name = "POLSKI" },
	{ code = "ru", name = "РУССКИЙ" },
	{ code = "jp", name = "日本語" },
	{ code = "uk", name = "УКРАЇНСЬКА" },
}

function ENV.clear_events()
	H = {
		dialogs = {}, pushes = {}, pops = {}, transitions = {}, stack = {},
		threads = {}, killed_threads = {}, native_requests = {}, invites_native = {},
		joins = {}, subscribes = {}, steam_invites = {}, locks = {},
		headers = {}, hints = {}, draws = {}, delays = {}, link_calls = {},
		syslink_start = 0, syslink_stop = 0, syslink_join = {}, gamercard = {},
		joiner_in_progress = {}, audio = {}, misc = {}, props = {}, respawn = {},
		epic_join_calls = {}, acceptor = {}, lobby_invite_calls = {},
		overlay = { steam = 0, epic = 0 }, cfg_sets = {}, label_calls = {},
		epic_invites = {}, epic_joins = {}, epic_refresh_calls = 0,
		epic_refresh_last = nil,
		crumbs = {}, tween_props = {}, tween_last = {}, mouse_adds = {},
		inputs = {}, highlights = {}, confirm_calls = {}, coop_infos = {},
		trl_calls = {},
		list_props = {}, list_scrolls = {}, list_mouse_updates = {},
		scrollbar_drags = {}, scrollbar_releases = {}, order = {},
		menu_calls = {},
		search_begin = {}, search_show = {}, search_end = {},
		search = { active = false, x = 0, y = 0, w = 0, placeholder = "", query = "", revision = 0 },
		dialog_open_many = {}, dialog_creates = {},
		events = {},
	}
end

function ENV.reset()
	CONF = ENV.default_conf()
	CFG = ENV.default_cfg()
	FRIENDS = {}
	EPIC_FRIENDS = {}
	EPIC_REMOTE = {}
	ENV.obj_handles = { header = 101, list = 102, text_crumb = 103, logged_in_text = 104, screen_grp = 105 }
	ENV.obj_props = {}
	ENV.created_objects = {}
	ENV.destroyed_objects = {}
	ENV.next_handle = 1000
	ENV.scrollbar_drag_result = nil
	ENV.hint_targets = {}
	ENV.arrow_targets = {}
	ENV.button_targets = {}
	ENV.delay_stop = false
	ENV.delay_stop_value = nil
	ENV.delay_stop_after = nil
	ENV.on_delay = nil
	ENV.simulate_intro_anim = false
	ENV.simulate_label_blob = false
	ENV.trl = nil
	ENV.trl_auto = nil
	ENV.clear_events()
	_rawset(_G, "Online_validator_result", 0)
	-- Native friend-list row colours (runtime-overridden by Sr4_apply_colors).
	_rawset(_G, "COLOR_ONLINE_UNSELECTED", { R = 0.1, G = 0.2, B = 0.3 })
	_rawset(_G, "COLOR_ONLINE_SELECTED", { R = 0.4, G = 0.5, B = 0.6 })
	_rawset(_G, "COLOR_JOINABLE_UNSELECTED", { R = 0.7, G = 0.8, B = 0.9 })
	_rawset(_G, "COLOR_JOINABLE_SELECTED", { R = 1, G = 1, B = 1 })
	_rawset(_G, "Screen_in_anim", { handle = 1, play = function() end })
	_rawset(_G, "Screen_out_anim", { handle = 1 })
	_rawset(_G, "Screen_back_in_anim", { handle = 1 })
	_rawset(_G, "Screen_back_out_anim", { handle = 1 })
	_rawset(_G, "Screen_slide_in_anim", { handle = 1 })
	_rawset(_G, "Screen_slide_out_anim", { handle = 1 })
	_rawset(_G, "In_pause_menu", false)
	_rawset(_G, "First_time", false)
end

-- Direct helpers for tests (bypass script-level nil rules).
function ENV.getg(k) return _G[k] end
function ENV.setg(k, v) _G[k] = v end
function ENV.call(k, ...) return _G[k](...) end
function ENV.is_table(t) return _type(t) == "table" end

-- Simulates a script's dynamic global (e.g. Current_ticker defined by
-- vdo_newsticker.lua) so _GetAnyGlobalSilent() can find it.
function ENV.set_dynamic_global(chunk, k, v)
	if _DynamicGlobals[chunk] == nil then _DynamicGlobals[chunk] = {} end
	_rawset(_DynamicGlobals[chunk], k, v)
end

function ENV.make_mock_ticker()
	local t = { build_calls = 0 }
	function t:build() self.build_calls = self.build_calls + 1 end
	return t
end

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------
local function dump(v, depth)
	depth = depth or 0
	if _type(v) ~= "table" or depth > 3 then return _tostring(v) end
	local parts = {}
	for k, val in _pairs(v) do
		parts[#parts + 1] = _tostring(k) .. "=" .. dump(val, depth + 1)
	end
	return "{" .. table.concat(parts, ",") .. "}"
end

function ENV.eq(actual, expected, msg)
	ENV.assets.asserts = ENV.assets.asserts + 1
	if actual ~= expected then
		local text = "ASSERT FAILED: " .. _tostring(msg) .. " (expected " .. _tostring(expected) .. ", got " .. _tostring(actual) .. ")"
		ENV.assets.failures[#ENV.assets.failures + 1] = text
		_error(text, 2)
	end
end

function ENV.truthy(v, msg)
	ENV.assets.asserts = ENV.assets.asserts + 1
	if not v then
		local text = "ASSERT FAILED: " .. _tostring(msg) .. " (expected truthy, got " .. _tostring(v) .. ")"
		ENV.assets.failures[#ENV.assets.failures + 1] = text
		_error(text, 2)
	end
end

function ENV.contains(haystack, needle, msg)
	ENV.assets.asserts = ENV.assets.asserts + 1
	if _type(haystack) ~= "string" or not string.find(haystack, needle, 1, true) then
		local text = "ASSERT FAILED: " .. _tostring(msg) .. " (" .. _tostring(haystack) .. " does not contain " .. _tostring(needle) .. ")"
		ENV.assets.failures[#ENV.assets.failures + 1] = text
		_error(text, 2)
	end
end

-- ---------------------------------------------------------------------------
-- Mock widgets
-- ---------------------------------------------------------------------------
local function new_input_tracker(name)
	local t = { _name = name, inputs = {}, sub = nil, removed = 0 }
	function t:add_input(ev, fn, pri, ...)
		local extra = { ... }
		self.inputs[#self.inputs + 1] = { ev = ev, fn = fn, pri = pri, extra = extra }
		H.inputs[#H.inputs + 1] = { tracker = name, ev = ev, fn = fn, pri = pri, extra = extra }
	end
	function t:subscribe(flag)
		self.sub = flag
		H.subscribes[#H.subscribes + 1] = { name = self._name, flag = flag }
	end
	function t:remove_all() self.removed = self.removed + 1 end
	function t:add_mouse_inputs(...)
		H.mouse_adds[#H.mouse_adds + 1] = { target = name, args = { ... } }
	end
	return t
end

local tracker_seq = 0
local function make_tracker()
	tracker_seq = tracker_seq + 1
	return new_input_tracker("tracker" .. tracker_seq)
end

local LIST = {}
function LIST:draw_items(data, selection, width, max_buttons, ...)
	local extra = { ... }
	local font_scale = extra[1]
	local force_width = extra[2]
	local animate_list = extra[3]
	self.drawn = data
	self.data = data
	self.selection = selection or 1
	if data[self.selection] ~= nil then
		self.id = data[self.selection].id
	end
	-- Optional simulation of Vdo_mega_list's intro animation: default draw
	-- (animate_list nil/true) blocks cursor/selection until finished; the
	-- explicit animate_list=false in-place redraw does not.
	if ENV.simulate_intro_anim == true then
		self.intro_anim = (animate_list ~= false)
	end
	H.draws[#H.draws + 1] = {
		data = data, selection = selection, width = width, max_buttons = max_buttons,
		font_scale = font_scale, force_width = force_width, animate_list = animate_list,
		extra = extra,
	}
	H.events[#H.events + 1] = {
		name = "draw_items", selection = selection, animate_list = animate_list,
		count = #data, max_buttons = max_buttons,
	}
	H.order[#H.order + 1] = "draw_items"
end
function LIST:finish_intro_anim()
	self.intro_anim = false
end
function LIST:return_data() return self.drawn end
function LIST:return_selected_data()
	local row = self.drawn and self.drawn[self.selection or 1]
	return row or {}
end
function LIST:get_selection() return self.selection or 1 end
function LIST:set_selection(i)
	if ENV.simulate_intro_anim == true and self.intro_anim == true then return end
	self.selection = i
end
function LIST:get_id()
	local row = self.drawn and self.drawn[self.selection or 1]
	if row ~= nil then return row.id end
	return self.id
end
function LIST:set_visible(v) self.visible = v end
function LIST:get_button_index(h) return ENV.button_targets[h] or 0 end
function LIST:move_cursor(direction, snap)
	if direction == nil or direction == 0 then return end
	if ENV.simulate_intro_anim == true and self.intro_anim == true then return end
	local n = self.drawn and #self.drawn or 0
	if n == 0 then return end
	local s = (self.selection or 1) + direction
	if s > n then s = n elseif s < 1 then s = 1 end
	self.selection = s
end
function LIST:move_slider(direction)
	if direction == nil then return end
	local item = self.data and self.data[self.selection or 1]
	if item == nil then return end
	if item.type == TYPE_TOGGLE and item.options ~= nil then
		local n = #item.options
		if n > 0 then
			local v = item.current_value or 1
			local nv = v + direction
			if nv > n then
				nv = 1
			elseif nv < 1 then
				nv = n
			end
			item.current_value = nv
		end
	end
end
function LIST:button_a() H.list_button_a = (H.list_button_a or 0) + 1 end
function LIST:button_b() H.list_button_b = (H.list_button_b or 0) + 1 end
function LIST:set_highlight_color() end
function LIST:add_mouse_inputs(owner, tracker)
	H.mouse_adds[#H.mouse_adds + 1] = { target = "list", args = { owner, tracker } }
end
function LIST:is_left_arrow(h) return ENV.arrow_targets[h] == "left" end
function LIST:is_right_arrow(h) return ENV.arrow_targets[h] == "right" end
function LIST:enable_toggle_input() end
function LIST:highlight_show() end
function LIST:list_is_playing() return false end
function LIST:set_width_max() end
function LIST:get_data_from_id(id)
	if self.data == nil then return nil end
	for _, entry in _pairs(self.data) do
		if entry.id == id then return entry end
	end
	return nil
end
function LIST:update_mouse_inputs(prefix, tracker)
	H.list_mouse_updates[#H.list_mouse_updates + 1] = { prefix = prefix, tracker = tracker }
end
function LIST:scroll_list(scroll_lines, new_start_index)
	H.list_scrolls[#H.list_scrolls + 1] = { scroll_lines = scroll_lines, new_start_index = new_start_index }
	if new_start_index ~= nil then
		self.visible_start_idx = new_start_index
	elseif scroll_lines ~= nil then
		local max_start = (self.num_buttons or 0) - ((self.max_buttons or 1) - 1)
		if max_start < 1 then max_start = 1 end
		local idx = (self.visible_start_idx or 1) + scroll_lines
		if idx > max_start then idx = max_start elseif idx < 1 then idx = 1 end
		self.visible_start_idx = idx
	end
end
function LIST:get_visible_indices()
	return self.visible_start_idx or 1, self.visible_end_idx or self.num_buttons or 0
end
function LIST:set_properties(highlight_color, non_highlight_color, max_buttons, font_scale, width, force_width, include_scrollbar_in_width)
	local args = { highlight_color, non_highlight_color, max_buttons, font_scale, width, force_width, include_scrollbar_in_width }
	self.props = {
		highlight_color = highlight_color, non_highlight_color = non_highlight_color,
		max_buttons = max_buttons, font_scale = font_scale, width = width,
		force_width = force_width, include_scrollbar_in_width = include_scrollbar_in_width,
	}
	H.list_props[#H.list_props + 1] = { args = args }
	H.order[#H.order + 1] = "set_properties"
	if max_buttons ~= nil then self.max_buttons = max_buttons end
end
function LIST:get_scroll_region_handle()
	return self.clip_h
end

local SCROLLBAR = { tab_grp = { handle = 202 } }
function SCROLLBAR:drag_scrolltab(mouse_y, max_range)
	H.scrollbar_drags[#H.scrollbar_drags + 1] = { mouse_y = mouse_y, max_range = max_range }
	return ENV.scrollbar_drag_result or 1
end
function SCROLLBAR:release_scrolltab(start_index, max_range)
	H.scrollbar_releases[#H.scrollbar_releases + 1] = { start_index = start_index, max_range = max_range }
end

local HEADER = { texts = {}, handle = 1, doc_handle = 1 }
function HEADER:set_text(s, w)
	self.text = s
	H.headers[#H.headers + 1] = { s, w }
end
function HEADER:set_crumb(c)
	self.crumb = c
	H.crumbs[#H.crumbs + 1] = c
end
function HEADER:set_visible(v) self.visible = v end

local HINTBAR = { hints = nil }
function HINTBAR:set_hints(h)
	self.hints = h
	H.hints[#H.hints + 1] = h
end
function HINTBAR:set_width_max() end
function HINTBAR:set_visible(v) self.visible = v end
function HINTBAR:set_highlight(i)
	self.highlight = i or 0
	H.highlights[#H.highlights + 1] = self.highlight
end
function HINTBAR:add_mouse_inputs(...)
	H.mouse_adds[#H.mouse_adds + 1] = { target = "hint", args = { ... } }
end
function HINTBAR:cleanup() end
function HINTBAR:get_hint_index(target)
	return ENV.hint_targets[target] or 0
end

local function new_tween(name, handle)
	local t = { name = name, handle = handle or 1, props = {} }
	function t:set_property(prop, ...)
		local args = { ... }
		t.props[prop] = args
		H.tween_props[#H.tween_props + 1] = { name = name, handle = handle, prop = prop, args = args }
		H.tween_last[_tostring(name) .. ":" .. _tostring(prop)] = args
	end
	function t:set_end_event() end
	return t
end

local ANY = new_input_tracker("any")

-- Widget constructors raw in G
Vdo_input_tracker = { new = function() return make_tracker() end }
Vdo_mega_list = { new = function() return LIST end }
Vdo_pause_header = { new = function() return HEADER end }
Vdo_pause_header_mini = { new = function() return HEADER end }
Vdo_hint_bar = { new = function() return HINTBAR end }
Vdo_tween_object = { new = function(_, name, handle) return new_tween(name, handle) end }
Vdo_anim_object = { new = function() return { handle = 1 } end }

function ENV.reset_widgets()
	LIST.drawn = nil
	LIST.data = nil
	LIST.selection = 1
	LIST.id = nil
	LIST.visible = nil
	LIST.on_move_cursor = nil
	LIST.intro_anim = false
	LIST.num_buttons = 0
	LIST.max_buttons = 999
	LIST.visible_start_idx = 1
	LIST.visible_end_idx = nil
	LIST.clip_h = 201
	LIST.scrollbar = SCROLLBAR
	LIST.props = nil
	HEADER.text = nil
	HEADER.crumb = nil
	HEADER.handle = 1
	HEADER.doc_handle = 1
	HINTBAR.hints = nil
	HINTBAR.highlight = 0
	HINTBAR.visible = nil
	-- Reset synthetic VINT object registry (tool_tip_text created by the co-op
	-- screen, logged_in_text/crumb props, screen_grp parent handle).
	ENV.obj_handles = { header = 101, list = 102, text_crumb = 103, logged_in_text = 104, screen_grp = 105 }
	ENV.created_objects = {}
	ENV.destroyed_objects = {}
	ENV.next_handle = 1000
	ENV.scrollbar_drag_result = nil
	-- Document defaults for text_crumb (anchor relative to header, scale 1.0)
	-- and the main-menu CO-OP OPTIONS native bottom slot (logged_in_text).
	ENV.obj_props = {
		[ENV.obj_handles.text_crumb] = { anchor = { 2, -43 }, scale = { 1, 1 } },
		[ENV.obj_handles.logged_in_text] = { visible = { false }, word_wrap = { false }, wrap_width = { 0 } },
	}
	ENV.setg("List", LIST)
	ENV.setg("Header_obj", HEADER)
	ENV.setg("Menu_hint_bar", HINTBAR)
end

function ENV.obj_prop(name, prop)
	local h = ENV.obj_handles and ENV.obj_handles[name]
	local p = h and ENV.obj_props and ENV.obj_props[h]
	return p and p[prop]
end

function ENV.obj_prop_handle(h, prop)
	local p = ENV.obj_props and ENV.obj_props[h]
	return p and p[prop]
end

function ENV.created(name)
	for i = #(ENV.created_objects or {}), 1, -1 do
		local o = ENV.created_objects[i]
		if o.name == name then return o end
	end
	return nil
end

function ENV.is_destroyed(h)
	for _, d in _ipairs(ENV.destroyed_objects or {}) do
		if d == h then return true end
	end
	return false
end

function ENV.tween_value(name, prop, idx)
	local a = H.tween_last[_tostring(name) .. ":" .. _tostring(prop)]
	if a == nil then return nil end
	return a[idx or 1]
end

function ENV.find_input(fnname)
	for _, i in _ipairs(H.inputs) do
		if i.fn == fnname then return i end
	end
	return nil
end

-- ---------------------------------------------------------------------------
-- Constants / engine bindings
-- ---------------------------------------------------------------------------
TYPE_BUTTON = 1
TYPE_TOGGLE = 2
TYPE_SLIDER = 3
CTRL_MENU_BUTTON_A = 1
CTRL_MENU_BUTTON_B = 2
CTRL_BUTTON_X = 3
CTRL_BUTTON_Y = 4
CTRL_BUTTON_LB = 5
CTRL_BUTTON_RB = 6
ONLINE_VALIDATOR_IN_PROGRESS = 0
ONLINE_VALIDATOR_PASSED = 1
MENU_TITLE_NOTICE = "MENU_TITLE_NOTICE"
MENU_TITLE_WARNING = "MENU_TITLE_WARNING"
DIALOG_PRIORITY_INFORMATION = 0
DIALOG_PRIORITY_ACTION = 1
DIALOG_PRIORITY_GAME_CRITICAL = 2
DIALOG_PRIORITY_SYSTEM_CRITICAL = 3
DIALOG_WIDGET_TYPE_OPTION = 0
DIALOG_WIDGET_TYPE_TITLE = 1
DIALOG_WIDGET_TYPE_TEXT = 2
DIALOG_WIDGET_TYPE_IMAGE = 3
DIALOG_WIDGET_TYPE_SPINNER = 4
LIST_FONT_SCALE = 1
BG_TYPE_VIDEO = 1
BG_TYPE_PAUSE = 2
COLOR_STORE_REWARDS_PRIMARY = 1
COLOR_STORE_REWARDS_SECONDARY = 2

-- Bridge (sr4fix_*)
local function find_friend(tag)
	for _, f in _ipairs(FRIENDS) do
		if f.tag == tag or f.name == tag then return f end
	end
	return nil
end

function sr4fix_is_steam_mode() return CONF.steam_mode == true end
function sr4fix_steam_available() return CONF.steam_available == true end
function sr4fix_eos_available() return CONF.eos_available == true end
function sr4fix_steam_friend_count() return #FRIENDS end
function sr4fix_steam_friend(i)
	local f = FRIENDS[i]
	if not f then return nil end
	return f.name, f.tag, f.online == true, f.playing == true, f.joinable == true, f.has_connect == true
end
function sr4fix_steam_invite(tag)
	H.steam_invites[#H.steam_invites + 1] = tag
	local f = find_friend(tag)
	if not f then return false end
	if f.invite_ok ~= nil then return f.invite_ok == true end
	return true
end
function sr4fix_steam_can_join(tag)
	local f = find_friend(tag)
	if not f then return false end
	if f.can_join_ok ~= nil then return f.can_join_ok == true end
	return f.joinable == true and f.has_connect == true
end
function sr4fix_steam_join(tag)
	H.joins[#H.joins + 1] = tag
	local f = find_friend(tag)
	if f and f.join_ok == false then return false end
	return true
end
function sr4fix_open_steam_overlay()
	H.overlay.steam = H.overlay.steam + 1
	return CONF.steam_mode == true or CONF.steam_available == true
end
function sr4fix_open_epic_overlay()
	H.overlay.epic = H.overlay.epic + 1
	return CONF.steam_mode ~= true
end
function sr4fix_cfg_get(key)
	local v = CFG[key]
	if v == nil then return nil end
	return v
end
function sr4fix_cfg_set(key, value)
	H.cfg_sets[#H.cfg_sets + 1] = { key = key, value = _tostring(value) }
	H.events[#H.events + 1] = { name = "cfg_set", key = key, value = _tostring(value) }
	if CONF.cfg_save_ok == false then return false end
	CFG[key] = _tostring(value)
	return true
end
function sr4fix_mode_switch_status()
	return CONF.mode_switch_status or 0
end
function sr4fix_lang_live_ok()
	H.lang_live_calls = (H.lang_live_calls or 0) + 1
	return CONF.lang_live_ok ~= false
end
function sr4fix_loc_epoch()
	H.loc_epoch_calls = (H.loc_epoch_calls or 0) + 1
	if ENV.loc_epoch == nil then return 1 end
	return ENV.loc_epoch
end
function sr4fix_lang_count()
	H.lang_count_calls = (H.lang_count_calls or 0) + 1
	return #ENV.lang_options
end
function sr4fix_lang_code(i)
	H.lang_code_calls = (H.lang_code_calls or 0) + 1
	local e = ENV.lang_options[tonumber(i) or 0]
	return e and e.code or nil
end
function sr4fix_lang_name(i)
	H.lang_name_calls = (H.lang_name_calls or 0) + 1
	local e = ENV.lang_options[tonumber(i) or 0]
	return e and e.name or nil
end
function sr4fix_trl(en, uk)
	H.trl_calls[#H.trl_calls + 1] = { en = en, uk = uk }
	if ENV.trl == nil then return nil end
	if _type(ENV.trl) == "function" then
		return ENV.trl(en, uk)
	end
	if _type(ENV.trl) == "table" then
		local lang = CFG.language or "auto"
		if lang == "auto" then lang = ENV.trl_auto or "en" end
		if lang == "uk" then return uk end
		local entry = ENV.trl[en]
		if entry == nil then return nil end
		if _type(entry) == "table" then return entry[lang] end
		return entry
	end
	return nil
end
-- Compact-wide 0x81 blob encoder mirroring ui_label_encode_blob in sr4_ui.c.
-- Used only when ENV.simulate_label_blob is enabled so tests can distinguish
-- values that went through Sr4_make_label/sr4fix_label from raw UTF-8 strings.
local function utf8_codepoints(s)
	local cps = {}
	local i = 1
	local n = #s
	while i <= n do
		local b = string.byte(s, i)
		local cp, len
		if b < 0x80 then cp, len = b, 1
		elseif b >= 0xC0 and b < 0xE0 then cp, len = b - 0xC0, 2
		elseif b >= 0xE0 and b < 0xF0 then cp, len = b - 0xE0, 3
		elseif b >= 0xF0 and b < 0xF8 then cp, len = b - 0xF0, 4
		else cp, len = 0xFFFD, 1 end
		for k = 1, len - 1 do
			local b2 = string.byte(s, i + k)
			if b2 == nil or b2 < 0x80 or b2 >= 0xC0 then
				cp, len = 0xFFFD, 1
				break
			end
			cp = cp * 64 + (b2 - 0x80)
		end
		cps[#cps + 1] = cp
		i = i + len
	end
	return cps
end

function ENV.make_label_blob(s)
	local out = { string.char(0x81) }
	for _, cp in _ipairs(utf8_codepoints(_tostring(s or ""))) do
		local units
		if cp > 0xFFFF then
			cp = cp - 0x10000
			units = { 0xD800 + math.floor(cp / 1024), 0xDC00 + (cp % 1024) }
		else
			units = { cp }
		end
		for _, u in _ipairs(units) do
			local lo = u % 256
			local hi = math.floor(u / 256) % 256
			local flag = 1
			if lo == 0 then flag = flag + 2; lo = 255 end
			if hi == 0 then flag = flag + 4; hi = 255 end
			out[#out + 1] = string.char(flag, lo, hi)
		end
	end
	out[#out + 1] = string.char(0x80)
	return table.concat(out)
end

function sr4fix_label(s, suffix)
	if s == nil then s = "" end
	if suffix == nil then suffix = "" end
	H.label_calls[#H.label_calls + 1] = { name = s, suffix = suffix }
	local text = _tostring(s) .. suffix
	if ENV.simulate_label_blob == true then
		return ENV.make_label_blob(text)
	end
	return text
end
-- C overlay bottom description line (pause CO-OP sr4fix.ini rows).
function sr4fix_coop_info(s)
	local txt = _tostring(s or "")
	H.coop_infos[#H.coop_infos + 1] = txt
	H.events[#H.events + 1] = { name = "coop_info", value = txt }
end
function ENV.coop_info()
	return H.coop_infos[#H.coop_infos]
end

-- Inline friend-list search bridge (C overlay + WH_KEYBOARD_LL in the DLL).
local function utf8_lower(s)
	local out = {}
	local i = 1
	local n = #s
	while i <= n do
		local b = string.byte(s, i)
		if b < 0x80 then
			if b >= 65 and b <= 90 then b = b + 32 end
			out[#out + 1] = string.char(b)
			i = i + 1
		elseif b >= 0xC0 and b < 0xE0 and i + 1 <= n then
			local b2 = string.byte(s, i + 1)
			local cp = (b - 0xC0) * 64 + (b2 - 0x80)
			if (cp >= 0x410 and cp <= 0x42F) then
				cp = cp + 32
			elseif (cp >= 0x400 and cp <= 0x40F) then
				cp = cp + 80
			elseif cp == 0x490 then
				cp = 0x491
			end
			out[#out + 1] = string.char(0xC0 + math.floor(cp / 64), 0x80 + (cp % 64))
			i = i + 2
		else
			out[#out + 1] = string.char(b)
			i = i + 1
		end
	end
	return table.concat(out)
end
ENV.utf8_lower = utf8_lower

function sr4fix_search_begin(x, y, w, placeholder)
	H.search_begin[#H.search_begin + 1] = { x = _tonumber(x), y = _tonumber(y), w = _tonumber(w), placeholder = placeholder }
	H.search.active = true
	H.search.x = _tonumber(x) or 0
	H.search.y = _tonumber(y) or 0
	H.search.w = _tonumber(w) or 0
	H.search.placeholder = placeholder or ""
	H.search.query = ""
	H.search.revision = 0
end
function sr4fix_search_show(x, y, w, placeholder)
	H.search_show[#H.search_show + 1] = { x = _tonumber(x), y = _tonumber(y), w = _tonumber(w), placeholder = placeholder }
	H.search.x = _tonumber(x) or 0
	H.search.y = _tonumber(y) or 0
	H.search.w = _tonumber(w) or 0
	H.search.placeholder = placeholder or ""
end
function sr4fix_search_end()
	H.search_end[#H.search_end + 1] = true
	H.search.active = false
	if H.search.query ~= "" then
		H.search.query = ""
		H.search.revision = H.search.revision + 1
	end
end
function sr4fix_search_revision()
	return H.search.revision
end
function sr4fix_search_has_query()
	return H.search.query ~= ""
end
function sr4fix_search_match(name)
	if H.search.query == "" then return true end
	if _type(name) ~= "string" then return false end
	return string.find(utf8_lower(name), utf8_lower(H.search.query), 1, true) ~= nil
end
-- Test helpers for typing into the mock search field.
function ENV.search_set_query(q)
	H.search.query = q or ""
	H.search.revision = H.search.revision + 1
end
function ENV.search_query()
	return H.search.query
end

-- EOS-direct Epic friends bridge (1.1.2): real Epic friends queried/pushed by
-- sr4_ui.c via EOSSDK exports. EPIC_REMOTE holds { name, epic_id, online,
-- playing, joinable, invite_ok, can_join_ok, join_ok }. CONF.epic_available
-- toggles whether the bridge is active (false = native EOS list fallback);
-- CONF.epic_refresh_status / CONF.epic_refresh_statuses control 0/1/2 status.
local function find_epic_remote(epic_id)
	for _, f in _ipairs(EPIC_REMOTE) do
		if f.epic_id == epic_id or f.name == epic_id then return f end
	end
	return nil
end

function sr4fix_epic_available()
	return CONF.epic_available == true and CONF.steam_mode ~= true
end

function sr4fix_epic_refresh()
	H.epic_refresh_calls = H.epic_refresh_calls + 1
	local seq = CONF.epic_refresh_statuses
	local status
	if _type(seq) == "table" and #seq > 0 then
		if #seq > 1 then
			status = table.remove(seq, 1)
		else
			status = seq[1]
		end
	else
		status = CONF.epic_refresh_status
	end
	if _type(status) ~= "number" then status = 0 end
	H.epic_refresh_last = status
	return status
end

function sr4fix_epic_friend_count()
	return #EPIC_REMOTE
end

function sr4fix_epic_friend(i)
	local f = EPIC_REMOTE[i]
	if not f then return nil end
	local eid = f.epic_id
	if eid == nil then eid = f.tag end
	if eid == nil then eid = f.name end
	return f.name, eid, f.online == true, f.playing == true, f.joinable == true
end

function sr4fix_epic_invite(epic_id)
	H.epic_invites[#H.epic_invites + 1] = epic_id
	local f = find_epic_remote(epic_id)
	if not f then return false end
	if f.invite_ok ~= nil then return f.invite_ok == true end
	return true
end

function sr4fix_epic_can_join(epic_id)
	local f = find_epic_remote(epic_id)
	if not f then return false end
	if f.can_join_ok ~= nil then return f.can_join_ok == true end
	return f.joinable == true
end

function sr4fix_epic_join(epic_id)
	H.epic_joins[#H.epic_joins + 1] = epic_id
	local f = find_epic_remote(epic_id)
	if f and f.join_ok == false then return false end
	return true
end

-- Platform / game state
function game_get_platform() return CONF.platform end
function game_get_sub_platform() return CONF.sub_platform end
function game_is_pc_epicstore() return CONF.pc_epicstore == true end
function game_epic_get_version() return CONF.epic_version end
function game_epic_account_is_linked() return CONF.epic_linked == true end
function game_epic_link_account(cb) H.link_calls[#H.link_calls + 1] = { "link", cb } end
function game_epic_unlink_account() H.link_calls[#H.link_calls + 1] = { "unlink" } end
function game_epic_visit_account_connections() H.link_calls[#H.link_calls + 1] = { "visit" } end
function game_is_joinable() return CONF.joinable == true end
function game_can_send_player_invite(i)
	H.misc[#H.misc + 1] = { "can_send", i }
	return CONF.can_send_invite == true
end
function game_send_pause_menu_player_invite(i)
	H.invites_native[#H.invites_native + 1] = i
	return CONF.send_invite_ok == true
end
function game_main_menu_join_friend_in_progress(i)
	H.joiner_in_progress[#H.joiner_in_progress + 1] = i
end
function pause_menu_has_seen_display_cal_screen() return CONF.seen_cal == true end
function game_user_has_online_privilege() return CONF.online_privilege == true end
function game_is_connected_to_network() return CONF.connected_network == true end
function game_is_connected_to_internet() return CONF.connected_internet == true end
function game_is_connected_to_service() return CONF.connected_service ~= false end
function game_is_signed_in() return CONF.signed_in ~= false end
function game_lobby_get_remote_player_name() return CONF.remote_player_name or "RemotePlayer" end
function game_show_coop_partner_gamercard() end
function game_get_coop_join_type() return 0 end
function game_get_coop_friendly_fire() return 0 end
function game_get_coop_disable_xplay() return false end
function game_set_coop_join_type(v) H.misc[#H.misc + 1] = { "set_join_type", v } end
function game_set_coop_friendly_fire(v) H.misc[#H.misc + 1] = { "set_ff", v } end
function game_set_coop_disable_xplay(v) H.misc[#H.misc + 1] = { "set_disable_xplay", v == true } end
function coop_is_active() return CONF.coop_active == true end
function game_coop_kick_player(cb) H.misc[#H.misc + 1] = { "kick", cb } end
function main_menu_check_messages() H.misc[#H.misc + 1] = { "check_messages" } end
function game_get_is_host() return CONF.is_host == true end
function game_is_syslink() return CONF.syslink == true end
function game_coop_get_starting_coop() return CONF.coop_starting == true end
function game_coop_get_starting_syslink() return CONF.coop_starting_syslink == true end
function silverlink_get_login() return CONF.login_name or "Player" end
function game_get_party_member_count() return 1 end
function game_show_coop_gamercard(i) H.gamercard[#H.gamercard + 1] = i end
function game_coop_start_new_syslink() H.misc[#H.misc + 1] = { "start_new_syslink" } end
function game_coop_start_new_live() H.misc[#H.misc + 1] = { "start_new_live" } end
function game_start_find_syslink_servers() H.syslink_start = H.syslink_start + 1 end
function game_stop_find_syslink_servers() H.syslink_stop = H.syslink_stop + 1 end
function game_join_syslink_game(id) H.syslink_join[#H.syslink_join + 1] = id end
function game_set_syslink_type(t) H.misc[#H.misc + 1] = { "set_syslink_type", t } end
function game_UI_audio_play(s) H.audio[#H.audio + 1] = s end
function game_send_party_invites() end
function game_show_party_ui() end
function game_show_community_sessions_ui() end
function game_get_language() return "EN" end
function game_get_key_name(code)
	if code == 1 then return "ESC" end
	if code == 57 then return "Space" end
	if code == 59 then return "F1" end
	if code == 60 then return "F2" end
	if code == 61 then return "F3" end
	return "KEY" .. _tostring(code)
end
function game_invite_friends_refresh() end
function get_hvs_voice_coop_mode_override() return -1 end

-- UI / dialogs / screens
function dialog_box_message(title, body, ...)
	H.dialogs[#H.dialogs + 1] = { title = title, body = body, args = { ... } }
	H.events[#H.events + 1] = { name = "dialog_message", title = title, body = body }
end
function dialog_box_confirmation(title, body, cb, ...)
	H.confirm_calls[#H.confirm_calls + 1] = cb
	H.dialogs[#H.dialogs + 1] = { title = title, body = body, cb = cb, confirmation = true, args = { ... } }
	H.events[#H.events + 1] = { name = "dialog_confirmation", title = title, body = body, cb = cb }
end
function dialog_box_open(title, body, options, cb, default_result, priority, ...)
	H.dialogs[#H.dialogs + 1] = {
		title = title, body = body, options = options, cb = cb,
		default_result = default_result, priority = priority,
		open = { title, body, options, cb, default_result, priority, ... },
	}
	H.events[#H.events + 1] = { name = "dialog_open", title = title, body = body, cb = cb }
end
-- Native binding stub: the real dialog_box_create_internal reads exactly four
-- option strings at arguments 7..10 and returns a dialog handle. Record the
-- call so integration tests can inspect the labels/header/body/default.
function dialog_box_create_internal(header, body, callback, priority, is_confirmation, is_spinner, opt0, opt1, opt2, opt3, default, is_close_on_death, is_close_on_damage, is_close_on_mission_end, back_option)
	local handle = ENV.next_handle
	ENV.next_handle = ENV.next_handle + 1
	local options = {}
	if opt0 ~= nil then options[#options + 1] = opt0 end
	if opt1 ~= nil then options[#options + 1] = opt1 end
	if opt2 ~= nil then options[#options + 1] = opt2 end
	if opt3 ~= nil then options[#options + 1] = opt3 end
	local rec = {
		handle = handle,
		header = header, body = body, callback = callback, priority = priority,
		is_confirmation = is_confirmation, is_spinner = is_spinner,
		options = options, option_count = #options,
		default = default,
		is_close_on_death = is_close_on_death,
		is_close_on_damage = is_close_on_damage,
		is_close_on_mission_end = is_close_on_mission_end,
		back_option = back_option,
	}
	H.dialog_creates[#H.dialog_creates + 1] = rec
	H.dialogs[#H.dialogs + 1] = { create = rec }
	H.events[#H.events + 1] = { name = "dialog_create", handle = handle }
	return handle
end
-- Plan B opener stub for SR4 FIX integration tests. The real implementation
-- lives in patched dialog.lua and is exercised by the isolated dialog harness
-- tests; here we record the arguments and route the first four labels through
-- the native binding stub (so one dialog open = one dialog_create entry).
function dialog_box_open_many(header, body, labels, callback, default, priority)
	local rec = {
		header = header, body = body, labels = labels,
		callback = callback, default = default, priority = priority,
	}
	H.dialog_open_many[#H.dialog_open_many + 1] = rec
	if labels == nil or #labels < 1 then
		H.events[#H.events + 1] = { name = "dialog_open_many", handle = nil }
		return nil
	end
	local handle = dialog_box_create_internal(header, body,
		callback or "dialog_box_do_nothing",
		priority or DIALOG_PRIORITY_ACTION, false, false,
		labels[1], labels[2], labels[3], labels[4],
		default or 0, true, false, true, -1)
	rec.handle = handle
	H.events[#H.events + 1] = { name = "dialog_open_many", handle = handle }
	return handle
end
-- Simulates the engine formatter.  The value is concatenated verbatim, so a
-- compact-wide 0x81 blob passed by Sr4_make_label() stays intact byte-for-byte.
function vint_insert_values_in_string(tag, vals)
	local v = vals and vals[0]
	return _tostring(tag) .. "|" .. _tostring(v)
end
function vint_dataresponder_request(responder, fn, a, b)
	H.native_requests[#H.native_requests + 1] = { responder = responder, fn = fn, a = a, b = b }
	if responder == "coop_list_responder" and CONF.native_responder == true then
		local callback = _G[fn]
		for _, ef in _ipairs(EPIC_FRIENDS) do
			callback(ef.name, ef.id or 0, ef.invite_tag or ef.name, ef.flags or 0)
		end
	end
end
function push_screen(name) H.pushes[#H.pushes + 1] = name end
function thread_new(fn, ...)
	H.threads[#H.threads + 1] = { fn = fn, args = { ... } }
	return -2
end
function thread_kill(id) H.killed_threads[#H.killed_threads + 1] = id end
function thread_yield() end
function delay(d)
	H.delays[#H.delays + 1] = d
	if ENV.on_delay ~= nil then ENV.on_delay(d) end
	local hit = (ENV.delay_stop_value ~= nil and d == ENV.delay_stop_value)
	if hit and ENV.delay_stop_after ~= nil then
		ENV.delay_stop_after = ENV.delay_stop_after - 1
		if ENV.delay_stop_after > 0 then hit = false end
	end
	if ENV.delay_stop or hit then
		_error("SR4_TEST_DELAY_STOP", 0)
	end
end
function get_frame_time() return 0.016 end
function min(a, b) if a < b then return a end return b end
function max(a, b) if a > b then return a end return b end
function floor(x) return math.floor(x) end
function abs(x) if x < 0 then return -x end return x end
function round(x) return math.floor(x + 0.5) end
function clamp(x, a, b) if x < a then return a elseif x > b then return b end return x end

function menu_common_transition_push(name) H.transitions[#H.transitions + 1] = { "push", name } end
function menu_common_transition_pop(n) H.transitions[#H.transitions + 1] = { "pop", n } end
function menu_common_stack_add(v) H.stack[#H.stack + 1] = v end
function menu_common_stack_remove()
	if #H.stack > 0 then return table.remove(H.stack) end
	return nil
end
function menu_common_stack_get_index() return 1 end
function menu_common_set_list_style(...)
	H.menu_calls[#H.menu_calls + 1] = "list_style"
	H.order[#H.order + 1] = "set_list_style"
end
function menu_common_set_screen_data(...)
	H.menu_calls[#H.menu_calls + 1] = "screen_data"
	H.order[#H.order + 1] = "set_screen_data"
end
function menu_common_anim_in_cb() end
function menu_common_anim_out_cb() end
function pause_menu_accept_options() H.misc[#H.misc + 1] = { "accept_options" } end
function pause_menu_update_option(menu, idx, bool_val, float_val) H.misc[#H.misc + 1] = { "update_option", menu, idx, bool_val, float_val } end
function pause_menu_restore_defaults(menu) H.misc[#H.misc + 1] = { "restore_defaults", menu } end
function game_difficulty_select(v) H.misc[#H.misc + 1] = { "difficulty_select", v } end
function get_current_difficulty() return 1 end
function pause_menu_lut_effect() end
function pause_menu_control_scheme_init() end
function online_and_privilege_validator_begin(...)
	_rawset(_G, "Online_validator_result", CONF.validator_result)
end
function main_menu_supress_profile_change() end
function main_menu_check_open_nat() H.misc[#H.misc + 1] = { "check_open_nat" } end
function main_menu_set_coop_menu_type(t) H.misc[#H.misc + 1] = { "set_coop_menu_type", t } end
function main_menu_redeem_code() end
function main_menu_matchmaking() H.misc[#H.misc + 1] = { "matchmaking" } end
function main_menu_new_game() H.misc[#H.misc + 1] = { "new_game" } end
function bg_saints_slide_in() end
function bg_saints_slide_out() end
function bg_saints_show() end
function bg_saints_set_type() end
function pause_map_dump() end
function pause_map_restore() end
function game_peg_load_with_cb() end
function game_peg_unload() end
function os_set_gpu_reserve_state() end
function vint_is_std_res() return true end
function vint_object_find(name, ...)
	if ENV.obj_handles[name] == nil then
		ENV.obj_handles[name] = ENV.next_handle
		ENV.next_handle = ENV.next_handle + 1
	end
	return ENV.obj_handles[name]
end
INVALID_VDO_HANDLE = -1
function vint_object_create(name, kind, parent)
	local h = ENV.next_handle
	ENV.next_handle = ENV.next_handle + 1
	ENV.obj_handles[name] = h
	if ENV.obj_props[h] == nil then ENV.obj_props[h] = {} end
	ENV.created_objects[#ENV.created_objects + 1] = { name = name, kind = kind, parent = parent, handle = h }
	return h
end
function vint_object_destroy(h)
	ENV.destroyed_objects[#ENV.destroyed_objects + 1] = h
	local drop = {}
	for name, name_h in _pairs(ENV.obj_handles) do
		if name_h == h then
			drop[#drop + 1] = name
		end
	end
	for _, name in _ipairs(drop) do
		ENV.obj_handles[name] = nil
	end
	return 0
end
-- Minimal Vdo_base_object wrapper (legacy/interface/vdo_base_object.lua).
Vdo_base_object = {}
function Vdo_base_object:new_base(obj_handle, doc_handle, ...)
	local obj = { handle = obj_handle or INVALID_VDO_HANDLE, doc_handle = doc_handle }
	_setmetatable(obj, self)
	self.__index = self
	return obj
end
function Vdo_base_object:new(obj_name, parent_handle, doc_handle, ...)
	local handle = vint_object_find(obj_name, parent_handle, doc_handle)
	return self:new_base(handle, doc_handle, ...)
end
function Vdo_base_object:object_destroy()
	local handle = self.handle
	self.handle = INVALID_VDO_HANDLE
	self.doc_handle = nil
	return vint_object_destroy(handle)
end
function Vdo_base_object:get_property(prop_name) return vint_get_property(self.handle, prop_name) end
function Vdo_base_object:set_property(prop_name, ...) return vint_set_property(self.handle, prop_name, ...) end
function Vdo_base_object:set_text(s)
	if _type(s) == "string" then return vint_set_property(self.handle, "text_tag", s) end
	return vint_set_property(self.handle, "text_tag_crc", s)
end
function Vdo_base_object:set_anchor(x, y) return vint_set_property(self.handle, "anchor", x, y) end
function Vdo_base_object:set_depth(d) return vint_set_property(self.handle, "depth", d) end
function Vdo_base_object:set_alpha(a) return vint_set_property(self.handle, "alpha", a) end
function Vdo_base_object:set_visible(v) return vint_set_property(self.handle, "visible", v) end
function Vdo_base_object:set_scale(x, y) return vint_set_property(self.handle, "scale", x, y) end
function Vdo_base_object:set_color(r, g, b)
	if _type(r) == "number" then return vint_set_property(self.handle, "tint", r, g, b) end
	return vint_set_property(self.handle, "tint", r.R, r.G, r.B)
end
function vint_document_find() return 1 end
function vint_document_set_depth() end
function vint_apply_start_values() end
function vint_set_property(h, prop, ...)
	local args = { ... }
	H.props[#H.props + 1] = { h = h, prop = prop, args = args }
	if ENV.obj_props[h] == nil then ENV.obj_props[h] = {} end
	ENV.obj_props[h][prop] = args
end
function vint_get_property(h, prop)
	local p = ENV.obj_props[h]
	local a = p and p[prop]
	if a ~= nil then return unpack(a) end
	return 0, 0
end
function vint_dataitem_get() return 0 end
function lua_play_anim() end
function lua_stop_anim() end
function is_valid_handle() return true end
function pause_invite_boot_to_main_menu() H.misc[#H.misc + 1] = { "boot_to_main_menu" } end

-- ---------------------------------------------------------------------------
-- Loading patched scripts through the dynamic-globals model
-- ---------------------------------------------------------------------------
function ENV.load(names)
	for _, name in _ipairs(names) do
		local src = ENV.src[name]
		if src == nil then _error("missing source for " .. _tostring(name)) end
		local chunk, err = _loadstring(src, name)
		if not chunk then _error("syntax error in " .. name .. ": " .. _tostring(err)) end
		_PrepareForDynamicGlobals(name)
		local ok, run_err = _pcall(chunk)
		if not ok then _error("runtime error loading " .. name .. ": " .. _tostring(run_err)) end
		_DynamicGlobalsLoadComplete()
	end
end

-- Look up the screen's global function (through the real __index chain).
function ENV.fn(name)
	return _G[name]
end

-- Call a screen global function, returning ok/err.
function ENV.pcall(name, ...)
	local f = _G[name]
	if f == nil then return false, "no such global function: " .. _tostring(name) end
	return _pcall(f, ...)
end

-- Find the first dialog matching title or body substring.
function ENV.last_dialog()
	return H.dialogs[#H.dialogs]
end

function ENV.has_thread(fnname)
	for _, t in _ipairs(H.threads) do
		if t.fn == fnname then return true end
	end
	return false
end

function ENV.has_transition(kind, val)
	for _, t in _ipairs(H.transitions) do
		if t[1] == kind and t[2] == val then return true end
	end
	return false
end

ENV.LIST = LIST
ENV.HEADER = HEADER
ENV.HINTBAR = HINTBAR

_rawset(_G, "Online_validator_result", 0)
ENV.reset()
_rawset(_G, "ENV", ENV)
return ENV
