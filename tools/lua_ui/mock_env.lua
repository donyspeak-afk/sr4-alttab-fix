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
		syslink = false,
		online_privilege = true,
		native_responder = false,
		epic_available = false,
		epic_refresh_status = 1,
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
	}
end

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
	}
end

function ENV.reset()
	CONF = ENV.default_conf()
	CFG = ENV.default_cfg()
	FRIENDS = {}
	EPIC_FRIENDS = {}
	EPIC_REMOTE = {}
	ENV.delay_stop = false
	ENV.delay_stop_value = nil
	ENV.delay_stop_after = nil
	ENV.clear_events()
	_rawset(_G, "Online_validator_result", 0)
end

-- Direct helpers for tests (bypass script-level nil rules).
function ENV.getg(k) return _G[k] end
function ENV.setg(k, v) _G[k] = v end
function ENV.call(k, ...) return _G[k](...) end
function ENV.is_table(t) return _type(t) == "table" end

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
	function t:add_input(ev, fn, pri)
		self.inputs[#self.inputs + 1] = { ev = ev, fn = fn, pri = pri }
	end
	function t:subscribe(flag)
		self.sub = flag
		H.subscribes[#H.subscribes + 1] = { name = self._name, flag = flag }
	end
	function t:remove_all() self.removed = self.removed + 1 end
	function t:add_mouse_inputs() end
	return t
end

local tracker_seq = 0
local function make_tracker()
	tracker_seq = tracker_seq + 1
	return new_input_tracker("tracker" .. tracker_seq)
end

local LIST = {}
function LIST:draw_items(data, selection, width, ...)
	self.drawn = data
	self.data = data
	self.selection = selection or 1
	if data[self.selection] ~= nil then
		self.id = data[self.selection].id
	end
	H.draws[#H.draws + 1] = { data = data, selection = selection, width = width }
end
function LIST:return_data() return self.drawn end
function LIST:return_selected_data()
	local row = self.drawn and self.drawn[self.selection or 1]
	return row or {}
end
function LIST:get_selection() return self.selection or 1 end
function LIST:set_selection(i) self.selection = i end
function LIST:get_id()
	local row = self.drawn and self.drawn[self.selection or 1]
	if row ~= nil then return row.id end
	return self.id
end
function LIST:set_visible(v) self.visible = v end
function LIST:get_button_index() return 0 end
function LIST:move_cursor() end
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
function LIST:button_b() end
function LIST:set_highlight_color() end
function LIST:add_mouse_inputs() end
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
function LIST:update_mouse_inputs() end
function LIST:scroll_list() end
function LIST:get_visible_indices() return 1 end

local HEADER = { texts = {} }
function HEADER:set_text(s, w)
	self.text = s
	H.headers[#H.headers + 1] = { s, w }
end
function HEADER:set_crumb(c) self.crumb = c end
function HEADER:set_visible(v) self.visible = v end

local HINTBAR = { hints = nil }
function HINTBAR:set_hints(h)
	self.hints = h
	H.hints[#H.hints + 1] = h
end
function HINTBAR:set_width_max() end
function HINTBAR:set_visible(v) self.visible = v end
function HINTBAR:set_highlight() end
function HINTBAR:add_mouse_inputs() end
function HINTBAR:cleanup() end
function HINTBAR:get_hint_index() return 0 end

local function new_tween() return { handle = 1, set_property = function() end, set_end_event = function() end } end

local ANY = new_input_tracker("any")

-- Widget constructors raw in G
Vdo_input_tracker = { new = function() return make_tracker() end }
Vdo_mega_list = { new = function() return LIST end }
Vdo_pause_header = { new = function() return HEADER end }
Vdo_pause_header_mini = { new = function() return HEADER end }
Vdo_hint_bar = { new = function() return HINTBAR end }
Vdo_tween_object = { new = function() return new_tween() end }
Vdo_anim_object = { new = function() return { handle = 1 } end }

function ENV.reset_widgets()
	LIST.drawn = nil
	LIST.data = nil
	LIST.selection = 1
	LIST.id = nil
	LIST.visible = nil
	LIST.on_move_cursor = nil
	HEADER.text = nil
	HINTBAR.hints = nil
	ENV.setg("List", LIST)
	ENV.setg("Header_obj", HEADER)
	ENV.setg("Menu_hint_bar", HINTBAR)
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
ONLINE_VALIDATOR_IN_PROGRESS = 0
ONLINE_VALIDATOR_PASSED = 1
MENU_TITLE_NOTICE = "MENU_TITLE_NOTICE"
MENU_TITLE_WARNING = "MENU_TITLE_WARNING"
DIALOG_PRIORITY_ACTION = 1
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
	if CONF.cfg_save_ok == false then return false end
	CFG[key] = _tostring(value)
	return true
end
function sr4fix_label(s, suffix)
	if s == nil then s = "" end
	if suffix == nil then suffix = "" end
	H.label_calls[#H.label_calls + 1] = { name = s, suffix = suffix }
	if suffix == "" then return s end
	return _tostring(s) .. suffix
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
function game_lobby_get_remote_player_name() return "RemotePlayer" end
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
function game_invite_friends_refresh() end
function get_hvs_voice_coop_mode_override() return -1 end

-- UI / dialogs / screens
function dialog_box_message(title, body, ...)
	H.dialogs[#H.dialogs + 1] = { title = title, body = body, args = { ... } }
end
function dialog_box_confirmation(title, body, cb, ...)
	H.dialogs[#H.dialogs + 1] = { title = title, body = body, cb = cb, confirmation = true }
end
function dialog_box_open(...) H.dialogs[#H.dialogs + 1] = { open = { ... } } end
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
function menu_common_set_list_style(...) end
function menu_common_set_screen_data(...) end
function menu_common_anim_in_cb() end
function menu_common_anim_out_cb() end
function pause_menu_accept_options() H.misc[#H.misc + 1] = { "accept_options" } end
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
function vint_object_find() return 1 end
function vint_document_find() return 1 end
function vint_document_set_depth() end
function vint_apply_start_values() end
function vint_set_property(h, prop, ...)
	local args = { ... }
	H.props[#H.props + 1] = { h = h, prop = prop, args = args }
end
function vint_get_property() return 0, 0 end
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
