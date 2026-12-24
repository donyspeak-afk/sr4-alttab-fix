-- test_ui_mock.lua - scenario tests for the runtime-patched Lua UI scripts.
-- Executed by test_ui_mock.py inside a fresh lupa Lua 5.1 state after
-- mock_env.lua.  Every TESTS.<name> function runs in its own fresh state.

TESTS = {}

local FRONTEND = { "main_menu_common.lua", "main_menu_coop_top.lua", "main_menu_coop.lua" }
local PAUSE = { "pause_menu_common.lua", "pause_co_op_menu.lua", "pause_invite_friends.lua", "pause_options_display_cal.lua" }
local LOBBY = { "pause_menu_common.lua", "game_lobby.lua" }

local function load_frontend()
	ENV.load(FRONTEND)
	ENV.reset()
	ENV.reset_widgets()
end

local function load_pause()
	ENV.load(PAUSE)
	ENV.reset()
	ENV.reset_widgets()
end

local function load_lobby()
	ENV.load(LOBBY)
	ENV.reset()
	ENV.reset_widgets()
end

-- Main-menu CO-OP OPTIONS runs inside main_menu_common / main_menu_coop_top
-- with pause_co_op_menu.lua patched in place (no pause_menu_common needed).
local function load_mainmenu_coop()
	ENV.load({ "main_menu_common.lua", "main_menu_coop_top.lua", "main_menu_coop.lua", "pause_co_op_menu.lua" })
	ENV.reset()
	ENV.reset_widgets()
end

local function last_prop(prop)
	for i = #H.props, 1, -1 do
		local p = H.props[i]
		if p.prop == prop then return p.args[1] end
	end
	return nil
end

local function count_thread(fnname)
	local n = 0
	for _, t in ipairs(H.threads) do
		if t.fn == fnname then n = n + 1 end
	end
	return n
end

local function last_thread()
	return H.threads[#H.threads]
end

local function last_dialog()
	return H.dialogs[#H.dialogs]
end

-- Last dialog event (message/confirmation/open) at or after start_idx, plus the
-- event immediately preceding it, for ordering assertions.
local function last_dialog_event(start_idx)
	local dlg = nil
	for i = start_idx, #H.events do
		local ev = H.events[i]
		if ev.name == "dialog_message" or ev.name == "dialog_confirmation" or ev.name == "dialog_open" then
			dlg = i
		end
	end
	if dlg == nil then return nil, nil end
	return dlg, H.events[dlg - 1]
end

local function has_event_after(after_idx, name)
	for i = after_idx + 1, #H.events do
		if H.events[i].name == name then return true end
	end
	return false
end

-- Native VINT description slots used by the co-op settings screen:
-- pause pc instance -> dynamically created tool_tip_text (under screen_grp);
-- main-menu instance -> existing logged_in_text slot. No DirectWrite overlay.
local function tip_handle()
	return ENV.obj_handles and ENV.obj_handles.tool_tip_text
end

local function tip_prop(prop)
	local h = tip_handle()
	if h == nil then return nil end
	local args = ENV.obj_prop_handle(h, prop)
	if args == nil then return nil end
	return args[1]
end

local function tip_visible()
	return tip_prop("visible") == true
end

local function tip_text()
	return tip_prop("text_tag")
end

local function prop1(name, prop)
	local args = ENV.obj_prop(name, prop)
	if args == nil then return nil end
	return args[1]
end

local function coop_desc()
	if tip_visible() then
		local t = tip_text()
		if t ~= nil then return t end
	end
	if prop1("logged_in_text", "visible") == true then
		local t = ENV.obj_prop("logged_in_text", "text_tag")
		if t ~= nil then return t[1] end
	end
	return nil
end

local function assert_tween_slot(name, x, y, label)
	ENV.eq(ENV.tween_value(name, "start_value", 1), x, (label or name) .. " start x")
	ENV.eq(ENV.tween_value(name, "start_value", 2), y, (label or name) .. " start y")
	ENV.eq(ENV.tween_value(name, "end_value", 1), x, (label or name) .. " end x")
	ENV.eq(ENV.tween_value(name, "end_value", 2), y, (label or name) .. " end y")
end

local function assert_active_tweens(list_y, header_y, label)
	local list_slots = { "back_in_twn2", "screen_slide_out_twn2", "screen_slide_in_twn2" }
	local header_slots = { "back_in_twn3", "screen_slide_out_twn3", "screen_slide_in_twn3" }
	for _, n in ipairs(list_slots) do
		assert_tween_slot(n, 100, list_y, (label or "") .. " " .. n)
	end
	for _, n in ipairs(header_slots) do
		assert_tween_slot(n, 130, header_y, (label or "") .. " " .. n)
	end
end

local function assert_back_out_tweens(list_y, header_y, label)
	assert_tween_slot("back_out_twn3", 100, list_y, (label or "") .. " back_out list")
	assert_tween_slot("back_out_twn2", 130, header_y, (label or "") .. " back_out header")
end

local function assert_rest_tweens(label)
	assert_active_tweens(267, 210, label)
	assert_back_out_tweens(267, 210, label)
end

-- ===========================================================================
-- main_menu_coop_top.lua
-- ===========================================================================
local function top_rebuild()
	ENV.setg("First_time", false)
	ENV.call("main_menu_coop_top_init")
end

local function top_select(id)
	local d = ENV.LIST.drawn
	ENV.truthy(d ~= nil, "top_select: list not drawn")
	for i = 1, #d do
		if d[i].id == id then
			ENV.LIST:set_selection(i)
			return
		end
	end
	error("top_select: id " .. tostring(id) .. " not found")
end

function TESTS.top_rows_eos()
	load_frontend()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CONF.epic_linked = false
	CONF.epic_version = "STEAM"
	top_rebuild()
	local d = ENV.LIST.drawn
	ENV.eq(#d, 4, "EOS rows count (one native online row)")
	ENV.eq(d[1].label, "MAINMENU_ONLINE_GAME", "row1 label is native single-player online tag")
	ENV.eq(d[1].id, 1, "row1 id")
	ENV.eq(d[1].type, TYPE_BUTTON, "row1 type")
	ENV.eq(d[2].id, 2, "syslink row id")
	ENV.eq(d[2].label, "MULTI_GAMETYPE_1", "syslink row label")
	ENV.eq(d[3].id, 5, "epic link row id")
	ENV.eq(d[3].label, "MULTI_EOS_LINK_ACCOUNT", "link label")
	ENV.eq(d[4].id, 4, "options row id")
	ENV.eq(d[4].label, "COOP_OPTIONS", "options label")
	ENV.eq(ENV.HEADER.text, "MAINMENU_COOP", "top header")
	CONF.epic_linked = true
	top_rebuild()
	d = ENV.LIST.drawn
	ENV.eq(d[3].label, "MULTI_EOS_UNLINK_ACCOUNT", "unlink label when linked")
end

function TESTS.top_rows_steam()
	load_frontend()
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.steam_available = true
	CONF.epic_linked = false
	top_rebuild()
	local d = ENV.LIST.drawn
	ENV.eq(#d, 3, "Steam rows count (one online row, no Epic link row)")
	ENV.eq(d[1].label, "MAINMENU_ONLINE_GAME", "row1 label is native online tag")
	ENV.eq(d[1].id, 1, "row1 id")
	ENV.eq(d[2].id, 2, "syslink row id")
	ENV.eq(d[3].id, 4, "options row id")
end

function TESTS.top_tooltip()
	load_frontend()
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.steam_available = true
	CONF.epic_version = "STEAM"
	CONF.epic_linked = false
	ENV.setg("First_time", false)
	ENV.call("main_menu_coop_top_init")
	ENV.truthy(ENV.LIST.on_move_cursor == ENV.fn("main_menu_coop_top_update_tooltip"), "tooltip handler installed on PC in steam mode")
	top_select(1)
	ENV.call("main_menu_coop_top_update_tooltip")
	ENV.eq(last_prop("visible"), true, "online row tooltip visible")
	local text = last_prop("text_tag")
	ENV.contains(text, "Steam and Epic friends in one list", "combined online tooltip text")
	ENV.contains(text, "F1", "combined tooltip mentions F1 filter")
	top_select(2)
	ENV.call("main_menu_coop_top_update_tooltip")
	ENV.eq(last_prop("visible"), false, "syslink row hides tooltip")
	top_select(4)
	ENV.call("main_menu_coop_top_update_tooltip")
	ENV.eq(last_prop("visible"), false, "options row hides tooltip")

	-- EOS mode: same single native row and combined tooltip.
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	top_rebuild()
	top_select(1)
	ENV.call("main_menu_coop_top_update_tooltip")
	ENV.contains(last_prop("text_tag"), "Steam and Epic friends in one list", "combined tooltip in EOS mode")
	-- Steam unavailable in Steam mode -> combined unavailable notice.
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.steam_available = false
	top_rebuild()
	top_select(1)
	ENV.call("main_menu_coop_top_update_tooltip")
	ENV.eq(last_prop("visible"), true, "unavailable notice tooltip visible")
	ENV.contains(last_prop("text_tag"), "No online service is available", "steam unavailable notice in tooltip")
end

function TESTS.top_tooltip_eos_init()
	load_frontend()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.epic_version = "STEAM"
	CONF.epic_linked = false
	ENV.setg("First_time", false)
	ENV.call("main_menu_coop_top_init")
	ENV.truthy(ENV.LIST.on_move_cursor == ENV.fn("main_menu_coop_top_update_tooltip"), "tooltip handler installed on PC in EOS mode")
	top_select(1)
	ENV.call("main_menu_coop_top_update_tooltip")
	ENV.contains(last_prop("text_tag"), "Steam and Epic friends in one list", "combined tooltip in EOS init")
	top_select(5)
	ENV.call("main_menu_coop_top_update_tooltip")
	ENV.eq(last_prop("text_tag"), "MAIN_MENU_COOP_EPIC_LINK_HINT_STEAM", "epic link hint preserved")
end

function TESTS.top_button_a()
	load_frontend()
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.steam_available = true
	CONF.epic_linked = false
	ENV.setg("First_time", false)
	ENV.call("main_menu_coop_top_init")
	top_rebuild()

	-- Combined online row in Steam mode -> check thread, channel online
	top_select(1)
	ENV.call("main_menu_coop_top_button_a")
	ENV.eq(count_thread("mm_coop_top_check_live"), 1, "online row starts live check")
	ENV.eq(ENV.getg("Sr4_state").coop_channel, "online", "channel online")
	ENV.eq(#H.dialogs, 0, "no dialog on online row")

	-- Steam unavailable in Steam mode -> combined unavailable notice, no thread
	CONF.steam_available = false
	ENV.call("main_menu_coop_top_button_a")
	ENV.eq(count_thread("mm_coop_top_check_live"), 1, "no live check when online unavailable")
	ENV.eq(last_dialog().title, "MENU_TITLE_NOTICE", "unavailable notice title")
	ENV.contains(last_dialog().body, "No online service is available", "unavailable notice body")
	ENV.eq(H.subscribes[#H.subscribes].flag, true, "input resubscribed after unavailable notice")
	CONF.steam_available = true

	-- LAN row still works
	top_select(2)
	ENV.call("main_menu_coop_top_button_a")
	ENV.eq(count_thread("mm_coop_top_check_lan"), 1, "syslink row starts lan check")
	CONF.connected_network = false
	top_select(2)
	ENV.call("main_menu_coop_top_button_a")
	ENV.eq(count_thread("mm_coop_top_check_lan"), 1, "no lan check when disconnected")
	ENV.eq(last_dialog().title, "MENU_TITLE_WARNING", "lan warning title")
	ENV.eq(last_dialog().body, "NO_NETWORK_CONNECTION", "lan warning body")
	CONF.connected_network = true

	-- Options row
	top_select(4)
	ENV.call("main_menu_coop_top_button_a")
	ENV.truthy(ENV.has_transition("push", "pause_co_op_menu"), "options opens pause_co_op_menu")

	-- EOS mode
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	top_rebuild()
	top_select(1)
	ENV.call("main_menu_coop_top_button_a")
	ENV.eq(count_thread("mm_coop_top_check_live"), 2, "online row works in EOS mode")
	ENV.eq(ENV.getg("Sr4_state").coop_channel, "online", "channel online in EOS mode")

	top_select(5)
	ENV.call("main_menu_coop_top_button_a")
	ENV.eq(H.link_calls[#H.link_calls][1], "link", "epic link row calls link account")
	ENV.eq(H.link_calls[#H.link_calls][2], "main_menu_coop_link_epic_cb", "epic link callback name")
end

-- ===========================================================================
-- main_menu_coop.lua
-- ===========================================================================
function TESTS.coop_header_steam()
	load_frontend()
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	ENV.setg("Main_menu_coop_is_xbox_live", true)
	ENV.getg("Sr4_state").coop_channel = "steam"
	ENV.call("main_menu_coop_init")
	ENV.eq(ENV.HEADER.text, "MAINMENU_ONLINE_GAME", "native online header via channel")
	local d = ENV.LIST.drawn
	ENV.eq(d[1].label, "MULTI_JOIN_FRIEND", "join row common")
	ENV.eq(d[4].label, "MULTI_MATCHMAKING", "steam matchmaking label")
	ENV.eq(d[4].id, 4, "matchmaking index intact")
	-- fallback without explicit channel
	ENV.getg("Sr4_state").coop_channel = ""
	ENV.call("main_menu_coop_gained_focus")
	ENV.eq(ENV.HEADER.text, "MAINMENU_ONLINE_GAME", "native online header fallback")
	-- LAN untouched
	ENV.setg("Main_menu_coop_is_xbox_live", false)
	ENV.setg("Main_menu_syslink_is_ldn", false)
	ENV.call("main_menu_coop_gained_focus")
	ENV.eq(ENV.HEADER.text, "MAINMENU_SYSLINK_TITLE", "LAN header")
	d = ENV.LIST.drawn
	ENV.eq(d[1].label, "MULTI_FIND_GAMES", "LAN find games label")
	ENV.eq(d[4], nil, "no matchmaking row in LAN")
	ENV.setg("Main_menu_syslink_is_ldn", true)
	ENV.call("main_menu_coop_gained_focus")
	ENV.eq(ENV.HEADER.text, "MAINMENU_LDN_TITLE", "LDN header")
end

function TESTS.coop_header_eos()
	load_frontend()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	ENV.setg("Main_menu_coop_is_xbox_live", true)
	ENV.getg("Sr4_state").coop_channel = "epic"
	ENV.call("main_menu_coop_init")
	ENV.eq(ENV.HEADER.text, "MAINMENU_ONLINE_GAME", "native online header via channel")
	ENV.eq(ENV.LIST.drawn[4].label, "MULTI_MATCHMAKING_EPIC", "epic matchmaking label")
	ENV.getg("Sr4_state").coop_channel = "steam"
	ENV.call("main_menu_coop_gained_focus")
	ENV.eq(ENV.HEADER.text, "MAINMENU_ONLINE_GAME", "native online header in EOS mode")
	ENV.eq(ENV.LIST.drawn[4].label, "MULTI_MATCHMAKING_EPIC", "epic matchmaking persists")
	ENV.getg("Sr4_state").coop_channel = ""
	ENV.call("main_menu_coop_gained_focus")
	ENV.eq(ENV.HEADER.text, "MAINMENU_ONLINE_GAME", "native online header fallback")
end

-- ===========================================================================
-- pause_invite_friends.lua / pause_co_op_menu.lua / pause_options_display_cal.lua
-- ===========================================================================
local function pause_reset_widgets()
	ENV.reset_widgets()
	for _, k in ipairs({ "Screen_back_in_anim", "Screen_back_out_anim", "Screen_slide_out_anim", "Screen_slide_in_anim", "Screen_in_anim", "Screen_out_anim" }) do
		ENV.setg(k, { handle = 1 })
	end
	ENV.setg("First_time", false)
	ENV.setg("Join_friend_after_display", -1)
	ENV.setg("Start_game_after_display", false)
	ENV.setg("Exit_after_closing", false)
	ENV.setg("In_pause_menu", true)
	local S = ENV.getg("Sr4_state")
	S.pending_join_kind = ""
	S.pending_join_tag = ""
	S.coop_channel = ""
	S.invite_channel = ""
	S.list_filter = "all"
	S.coop_menu_open = false
	S.coop_last_sel = 1
	S.coop_tip_h = -1
	S.coop_dirty = false
	S.coop_pending = nil
	S.coop_pending_defaults = false
	S.coop_active = false
end

local function find_row_index(id)
	local d = ENV.LIST.drawn
	if d == nil then return nil end
	for i = 1, #d do
		if d[i].id == id then return i end
	end
	return nil
end

local function pause_init(operation)
	ENV.setg("Coop_connect_operation", operation)
	ENV.call("pause_invite_friends_init")
end

local function standard_friends()
	return {
		{ name = "Zed", tag = "1001", online = true, playing = true, joinable = true },
		{ name = "Amy", tag = "1002", online = true, playing = false, joinable = false, has_connect = false },
		{ name = "Off", tag = "1003", online = false },
		{ name = "JoinHost", tag = "1004", online = true, playing = false, joinable = true, has_connect = true },
	}
end

local function select_row(i)
	ENV.LIST:set_selection(i)
end

function TESTS.invite_channels_eos()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.native_responder = true
	CONF.steam_available = true
	EPIC_FRIENDS = {
		{ name = "EpicAlice", id = 11, invite_tag = "e_taga", flags = 3 },
		{ name = "EpicBob", id = 22, invite_tag = "e_tagb" },
	}
	FRIENDS = standard_friends()
	local S = ENV.getg("Sr4_state")

	-- Combined invite list in EOS mode: one native header, merged Epic + Steam rows.
	S.invite_channel = "epic"
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.eq(ENV.HEADER.text, "COOP_MENU_INVITE", "combined invite header native tag")
	ENV.eq(H.overlay.epic, 1, "epic overlay opened for epic channel")
	ENV.eq(H.overlay.steam, 0, "steam overlay not opened for epic channel")
	ENV.eq(#H.threads, 2, "init starts search poll + network check threads")
	ENV.eq(H.threads[1].fn, "pause_invite_friends_search_poll", "search poll thread started first")
	ENV.eq(H.threads[2].fn, "pause_invite_check_for_network", "network check thread name")
	ENV.eq(H.search.active, true, "search box shown on invite list")
	ENV.eq(H.search.x, 223, "search box x")
	ENV.eq(H.search.y, 118, "search box y")
	ENV.eq(H.search.w, 826, "search box w (invite list)")
	ENV.eq(H.search.placeholder, "Search friends...", "search placeholder EN")
	ENV.eq(S.invite_search_active, true, "invite search active flag set")

	ENV.call("pause_invite_friends_do_responder")
	ENV.eq(#H.native_requests, 1, "native responder requested for EOS native rows")
	ENV.eq(H.native_requests[1].responder, "coop_list_responder", "responder name")
	ENV.eq(H.native_requests[1].fn, "pause_invite_friends_populate", "populate callback")
	local d = ENV.LIST.drawn
	ENV.eq(#d, 5, "combined invite list merges 2 Epic + 3 Steam friends")
	ENV.eq(d[1].label, "EpicAlice (Epic)", "epic row 1 label with (Epic) suffix")
	ENV.eq(d[1].raw_label, "EpicAlice", "epic row 1 raw label kept")
	ENV.eq(d[1].channel, "epic", "epic row 1 channel")
	ENV.eq(d[1].epic_index, 0, "epic row 1 epic_index")
	ENV.eq(d[1].invite_tag, "e_taga", "epic row 1 invite_tag")
	ENV.eq(d[1].invite_flags, 3, "epic row 1 invite_flags preserved")
	ENV.eq(d[1].id, 1, "epic row 1 id")
	ENV.eq(d[2].label, "EpicBob (Epic)", "epic row 2 label with (Epic) suffix")
	ENV.eq(d[2].epic_index, 1, "epic row 2 epic_index")
	ENV.eq(d[3].label, "JoinHost (Steam)", "steam row 1 label with (Steam) suffix")
	ENV.eq(d[3].channel, "steam", "steam row 1 channel")
	ENV.eq(d[3].tag, "1004", "steam row 1 tag")
	ENV.eq(d[3].invite_tag, "JoinHost", "steam row 1 invite_tag is persona name")
	ENV.eq(d[3].invite_flags, 7, "steam row 1 invite_flags joinable")
	ENV.eq(d[3].id, 3, "steam row 1 id")
	ENV.eq(d[4].label, "Zed (Steam)", "steam row 2 label (playing before online-only)")
	ENV.eq(d[5].label, "Amy (Steam)", "steam row 3 label")
	ENV.eq(d[5].invite_flags, 1, "steam row 3 invite_flags online only")
	ENV.truthy(#H.label_calls >= 5, "native names passed through label helper")
	local steam_suffix_seen = false
	for i = 1, #H.label_calls do
		if H.label_calls[i].name == "Amy" and H.label_calls[i].suffix == " (Steam)" then
			steam_suffix_seen = true
		end
	end
	ENV.eq(steam_suffix_seen, true, "steam row carries (Steam) suffix")
	ENV.eq(H.hints[#H.hints][1][1], CTRL_MENU_BUTTON_B, "invite hints start with back")
	ENV.eq(#H.hints[#H.hints], 4, "combined invite hints include F1/F2/F3")

	-- Steam channel in EOS mode: Steam overlay opens, rows stay merged.
	ENV.clear_events()
	S.invite_channel = "steam"
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.eq(ENV.HEADER.text, "COOP_MENU_INVITE", "steam channel keeps native invite header")
	ENV.eq(H.overlay.steam, 1, "steam overlay opened for steam channel")
	ENV.eq(H.overlay.epic, 0, "epic overlay not opened for steam channel")
	ENV.call("pause_invite_friends_do_responder")
	ENV.eq(#H.native_requests, 1, "native responder still requested for EOS rows")
	d = ENV.LIST.drawn
	ENV.eq(#d, 5, "steam channel list still merges Epic + Steam rows")
	for i = 3, 5 do
		ENV.eq(d[i].channel, "steam", "steam row " .. i .. " channel")
	end

	-- Steam mode: Steam rows only, no native responder, Steam overlay.
	ENV.clear_events()
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	S.invite_channel = ""
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.eq(ENV.HEADER.text, "COOP_MENU_INVITE", "steam mode native invite header")
	ENV.eq(H.overlay.steam, 1, "steam overlay opened in steam mode")
	ENV.eq(H.overlay.epic, 0, "epic overlay never opened in steam mode")
	ENV.call("pause_invite_friends_do_responder")
	ENV.eq(#H.native_requests, 0, "native responder skipped in steam mode")
	d = ENV.LIST.drawn
	ENV.eq(#d, 3, "steam mode list has online Steam friends only")
	ENV.eq(d[1].label, "JoinHost (Steam)", "steam row 1")
	ENV.eq(d[2].label, "Zed (Steam)", "steam row 2")
	ENV.eq(d[3].label, "Amy (Steam)", "steam row 3")
	for i = 1, #d do
		ENV.eq(d[i].channel, "steam", "steam-only row " .. i .. " channel")
	end
	ENV.eq(#H.hints[#H.hints], 4, "steam mode invite keeps F1/F2/F3 hints")
end

function TESTS.invite_steam_mode_only()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.native_responder = true
	EPIC_FRIENDS = { { name = "ShouldNotAppear", id = 1, invite_tag = "x", flags = 3 } }
	FRIENDS = standard_friends()
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.eq(ENV.HEADER.text, "COOP_MENU_INVITE", "steam mode native invite header")
	ENV.eq(H.overlay.steam, 1, "steam overlay opened for Steam mode invite list")
	ENV.eq(H.overlay.epic, 0, "epic overlay never opened in Steam mode")
	ENV.call("pause_invite_friends_do_responder")
	ENV.eq(#H.native_requests, 0, "native responder skipped in Steam mode for EOS lists")
	local d = ENV.LIST.drawn
	ENV.eq(#d, 3, "Steam-only list count")
	ENV.eq(d[1].label, "JoinHost (Steam)", "steam row always carries (Steam) suffix")
	ENV.eq(d[2].label, "Zed (Steam)", "second steam row")
	ENV.eq(d[3].label, "Amy (Steam)", "third steam row")
	for i = 1, #d do
		ENV.eq(d[i].channel, "steam", "row " .. i .. " channel steam")
	end
	ENV.eq(#H.hints[#H.hints], 4, "steam mode invite keeps F1/F2/F3 hints")
	ENV.eq(H.hints[#H.hints][1][2], "MENU_BACK", "steam mode hint back")
	ENV.eq(H.hints[#H.hints][2][2], "ALL", "steam mode hint ALL")
	-- gamercard hint via build_hint_bar is also suppressed (steam mode)
	ENV.truthy(H.subscribes[#H.subscribes].flag == true, "input subscribed after do_responder")
end

function TESTS.join_list_steam_fast_path()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.native_responder = true
	EPIC_FRIENDS = { { name = "ShouldNotAppear", id = 1, invite_tag = "x", flags = 3 } }
	FRIENDS = {
		{ name = "Zed", tag = "2001", online = true, playing = true, joinable = true, has_connect = true },
		{ name = "JoinHost", tag = "2002", online = true, joinable = true, has_connect = true, can_join_ok = false },
		{ name = "NoConn", tag = "2003", online = true, playing = true, joinable = true, has_connect = false },
		{ name = "NotJoin", tag = "2004", online = true, playing = true, joinable = false, has_connect = true },
	}
	pause_init(ENV.getg("COOP_ONLINE_JOIN_LIST"))
	ENV.eq(ENV.HEADER.text, "MULTI_JOIN_FRIEND", "join header")
	ENV.eq(H.overlay.steam, 0, "join list does not open steam overlay")
	ENV.eq(H.overlay.epic, 0, "join list does not open epic overlay")
	ENV.eq(#H.threads, 2, "init starts search poll + network check")
	ENV.eq(H.threads[1].fn, "pause_invite_friends_search_poll", "search poll thread")
	ENV.eq(H.threads[2].fn, "pause_invite_check_for_network", "network check thread")
	ENV.call("pause_invite_friends_get_data")
	ENV.eq(#H.threads, 3, "get_data starts refresh thread")
	ENV.eq(H.threads[3].fn, "pause_invite_refresh_syslink", "online join uses refresh thread")
	-- Refresh is already in progress (Search_thread ~= -1): Y must not start another.
	ENV.call("pause_invite_friends_button_y")
	ENV.eq(#H.threads, 3, "button_y ignored while refresh thread is running")
	ENV.call("pause_invite_refresh_syslink")
	ENV.eq(H.syslink_start, 0, "fast online join does not start syslink search")
	ENV.eq(H.syslink_stop, 0, "fast online join does not stop syslink search")
	ENV.eq(H.delays[#H.delays], 0.25, "fast online join delay 0.25")
	ENV.eq(#H.native_requests, 0, "native responder skipped in Steam mode")
	local d = ENV.LIST.drawn
	ENV.eq(#d, 2, "only joinable steam friends with connect string")
	ENV.eq(d[1].label, "JoinHost (Steam)", "row 1 sorted by name")
	ENV.eq(d[2].label, "Zed (Steam)", "row 2 sorted by name")
	ENV.eq(d[1].invite_flags, 7, "joinlist row flag joinable")
	-- Search_thread reset to -1 after fast refresh: Y starts a new refresh thread.
	ENV.call("pause_invite_friends_button_y")
	ENV.eq(#H.threads, 4, "button_y starts refresh after previous refresh finished")
	ENV.eq(H.threads[4].fn, "pause_invite_refresh_syslink", "button_y refresh thread name")
	-- Combined list hint bar stays available even when only Steam is present.
	ENV.eq(#H.hints[#H.hints], 4, "online join list keeps F1/F2/F3 filter hints")
	ENV.eq(H.hints[#H.hints][1][1], CTRL_MENU_BUTTON_B, "join hint is back")
	ENV.eq(H.hints[#H.hints][2][2], "ALL", "join hint F1 ALL")
	ENV.eq(ENV.HINTBAR.visible, true, "native hint bar visible on join list")
end

function TESTS.join_list_syslink_path()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.native_responder = true
	EPIC_FRIENDS = { { name = "LANGame", id = 5, invite_tag = "lan_host", flags = 0 } }
	FRIENDS = standard_friends()
	pause_init(ENV.getg("COOP_SYSLINK_JOIN_LIST"))
	ENV.eq(ENV.HEADER.text, "MULTI_FIND_GAMES", "syslink header")
	ENV.eq(H.overlay.steam, 0, "syslink list does not open steam overlay")
	ENV.eq(H.overlay.epic, 0, "syslink list does not open epic overlay")
	ENV.eq(#H.threads, 0, "no network check thread for syslink join list")
	ENV.call("pause_invite_friends_get_data")
	ENV.eq(H.threads[1].fn, "pause_invite_refresh_syslink", "syslink join uses refresh thread")
	ENV.call("pause_invite_refresh_syslink")
	ENV.eq(H.syslink_start, 1, "syslink search started")
	ENV.eq(H.syslink_stop, 1, "syslink search stopped")
	ENV.eq(H.delays[#H.delays], 3, "syslink delay 3s")
	local d = ENV.LIST.drawn
	ENV.eq(#d, 1, "syslink list uses native rows only")
	ENV.eq(d[1].label, "LANGame", "LAN game label (no suffix: no steam rows)")
	ENV.eq(d[1].channel, "epic", "native placeholder channel")
	ENV.eq(#H.native_requests, 1, "native responder called for syslink in steam mode")
	select_row(1)
	ENV.call("pause_invite_friends_button_a")
	ENV.eq(H.syslink_join[1], 1, "LAN game join called with row id")
end

function TESTS.invite_button_a_routing()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	FRIENDS = {
		{ name = "A_Host", tag = "3001", online = true, playing = true, joinable = true },
		{ name = "B_Nope", tag = "3002", online = true, playing = true, joinable = true, invite_ok = false },
	}
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.eq(H.overlay.steam, 1, "steam overlay opened for Steam invite list")
	ENV.call("pause_invite_friends_do_responder")
	ENV.setg("Exit_after_closing", true)
	select_row(1)
	ENV.call("pause_invite_friends_button_a")
	ENV.eq(H.steam_invites[1], "3001", "steam invite call tag")
	local dlg = last_dialog()
	ENV.eq(dlg.title, "MP_INVITE_SENT_TITLE", "invite sent dialog title")
	ENV.eq(dlg.body, "MP_INVITE_SENT_BODY|A_Host", "invite sent body uses persona name")
	ENV.truthy(ENV.has_transition("pop", 3), "Exit_after_closing pops 3")
	-- Failure: invite_ok false
	select_row(2)
	ENV.call("pause_invite_friends_button_a")
	ENV.eq(H.steam_invites[2], "3002", "steam invite attempted")
	dlg = last_dialog()
	ENV.eq(dlg.title, "INVITE_FAILED_TITLE", "invite failed dialog title")
	ENV.eq(dlg.body, "INVITE_FAILED_BODY|B_Nope", "invite failed body")
	-- Failure: host not joinable (short-circuit before bridge invite)
	CONF.joinable = false
	select_row(1)
	ENV.call("pause_invite_friends_button_a")
	ENV.eq(#H.steam_invites, 2, "not joinable short-circuits bridge invite")
	ENV.eq(last_dialog().title, "INVITE_FAILED_TITLE", "not joinable shows failure")
end

function TESTS.invite_button_a_epic_eos()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.native_responder = true
	EPIC_FRIENDS = {
		{ name = "EpicOne", id = 1, invite_tag = "etag1", flags = 7 },
		{ name = "EpicTwo", id = 2, invite_tag = "etag2", flags = 0 },
	}
	FRIENDS = { { name = "SteamPal", tag = "3101", online = true, joinable = true } }
	local S = ENV.getg("Sr4_state")
	S.invite_channel = "epic"
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.eq(H.overlay.epic, 1, "epic overlay for epic invite list")
	ENV.call("pause_invite_friends_do_responder")
	local d = ENV.LIST.drawn
	ENV.eq(#d, 3, "combined invite list has Epic rows plus Steam rows")
	ENV.eq(d[1].label, "EpicOne (Epic)", "epic row 1 label")
	ENV.eq(d[2].label, "EpicTwo (Epic)", "epic row 2 label")
	ENV.eq(d[2].epic_index, 1, "row 2 epic_index")
	ENV.eq(d[3].label, "SteamPal (Steam)", "steam row 3 label")
	ENV.eq(d[3].channel, "steam", "row 3 channel steam")
	-- row 2 = EpicTwo (epic_index 1)
	select_row(2)
	ENV.call("pause_invite_friends_button_a")
	ENV.eq(H.misc[#H.misc][1], "can_send", "can_send checked")
	ENV.eq(H.misc[#H.misc][2], 1, "can_send called with epic_index")
	ENV.eq(H.invites_native[1], 1, "native invite called with epic_index")
	ENV.eq(last_dialog().title, "MP_INVITE_SENT_TITLE", "epic invite sent title")
	ENV.eq(last_dialog().body, "MP_INVITE_SENT_BODY|etag2", "epic invite body uses invite_tag")
	-- send failure
	CONF.send_invite_ok = false
	select_row(1)
	ENV.call("pause_invite_friends_button_a")
	ENV.eq(last_dialog().title, "INVITE_FAILED_TITLE", "epic send failure dialog")
	ENV.eq(last_dialog().body, "INVITE_FAILED_BODY|etag1", "epic send failure body")
	-- can_send false: no send call
	CONF.can_send_invite = false
	local sent = #H.invites_native
	select_row(1)
	ENV.call("pause_invite_friends_button_a")
	ENV.eq(#H.invites_native, sent, "can_send false skips native send")
	ENV.eq(last_dialog().title, "INVITE_FAILED_TITLE", "can_send failure dialog")

	-- Combined invite list in EOS mode with Steam overlay channel: still merged rows.
	CONF.can_send_invite = true
	CONF.send_invite_ok = true
	S.invite_channel = "steam"
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.eq(H.overlay.steam, 1, "steam overlay for steam channel in EOS mode")
	ENV.eq(H.overlay.epic, 1, "epic overlay count unchanged for steam channel")
	ENV.call("pause_invite_friends_do_responder")
	ENV.eq(#H.native_requests, 2, "native responder requested again for EOS native rows")
	d = ENV.LIST.drawn
	ENV.eq(#d, 3, "combined invite list keeps Epic + Steam rows")
	ENV.eq(d[3].label, "SteamPal (Steam)", "merged Steam row label with suffix")
	ENV.eq(d[3].channel, "steam", "merged Steam row channel")
	local native_sent = #H.invites_native
	select_row(3)
	ENV.call("pause_invite_friends_button_a")
	ENV.eq(H.steam_invites[1], "3101", "steam row invite works in EOS mode")
	ENV.eq(#H.invites_native, native_sent, "steam invite does not call native send")
	ENV.eq(last_dialog().title, "MP_INVITE_SENT_TITLE", "steam invite sent in EOS mode")
	ENV.eq(last_dialog().body, "MP_INVITE_SENT_BODY|SteamPal", "steam invite body")
end

function TESTS.join_button_a_steam_seen_cal()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.seen_cal = true
	FRIENDS = {
		{ name = "A_Host", tag = "4001", online = true, joinable = true, has_connect = true },
		{ name = "B_Bad", tag = "4002", online = true, joinable = true, has_connect = true, can_join_ok = false },
		{ name = "C_JoinErr", tag = "4003", online = true, joinable = true, has_connect = true, join_ok = false },
	}
	pause_init(ENV.getg("COOP_ONLINE_JOIN_LIST"))
	ENV.call("pause_invite_friends_do_responder")
	-- B_Bad: can_join false
	select_row(2)
	ENV.call("pause_invite_friends_button_a")
	ENV.eq(#H.joins, 0, "can_join false does not call join")
	ENV.eq(last_dialog().title, "INVITE_FAILED_TITLE", "can_join false dialog title")
	ENV.eq(last_dialog().body, "INVITE_FAILED_BODY|B_Bad", "can_join false dialog body")
	-- A_Host: joins, locks input
	select_row(1)
	ENV.call("pause_invite_friends_button_a")
	ENV.eq(H.joins[1], "4001", "steam join called with tag")
	ENV.eq(H.subscribes[#H.subscribes].flag, false, "input locked during join")
	ENV.eq(#H.dialogs, 1, "no dialog on successful immediate join")
	-- C_JoinErr: bridge join fails -> warning + unlock
	select_row(3)
	ENV.call("pause_invite_friends_button_a")
	ENV.eq(H.joins[2], "4003", "join attempted for failing friend")
	ENV.eq(H.subscribes[#H.subscribes].flag, true, "input unlocked after join failure")
	ENV.eq(last_dialog().title, "MENU_TITLE_WARNING", "join failure warning title")
	ENV.contains(last_dialog().body, "Could not join the Steam friend", "join failure warning text")
	ENV.eq(ENV.getg("Join_friend_after_display"), -1, "display-cal not touched when already seen")
	ENV.eq(#H.pushes, 0, "no display-cal push when already seen")
end

function TESTS.join_button_a_no_cal_and_display_cal()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.seen_cal = false
	FRIENDS = {
		{ name = "A_Host", tag = "4101", online = true, joinable = true, has_connect = true },
	}
	pause_init(ENV.getg("COOP_ONLINE_JOIN_LIST"))
	ENV.call("pause_invite_friends_do_responder")
	select_row(1)
	ENV.call("pause_invite_friends_button_a")
	ENV.eq(#H.joins, 0, "no immediate join before display calibration")
	ENV.eq(ENV.getg("Join_friend_after_display"), 0, "Join_friend_after_display set to selection-1")
	ENV.eq(ENV.getg("Sr4_state").pending_join_kind, "steam", "pending join kind saved")
	ENV.eq(ENV.getg("Sr4_state").pending_join_tag, "4101", "pending join tag saved")
	ENV.eq(H.pushes[1], "pause_options_display_cal", "display calibration pushed")

	-- Emulate display calibration screen accepting.
	ENV.call("pause_options_display_cal_init")
	ENV.eq(ENV.getg("Join_friend_after_display"), 0, "display-cal init does not change Join_friend_after_display")
	ENV.call("options_display_cal_button_a")
	ENV.eq(H.joins[1], "4101", "pending steam join executed after display calibration")
	ENV.eq(ENV.getg("Sr4_state").pending_join_kind, "", "pending kind cleared")
	ENV.eq(ENV.getg("Sr4_state").pending_join_tag, "", "pending tag cleared")
	ENV.eq(#H.joins, 1, "single join call")
	local accepted = false
	for _, m in ipairs(H.misc) do
		if m[1] == "accept_options" then accepted = true end
	end
	ENV.truthy(accepted, "display options accepted before join")

	-- Cancel path: pending Steam join cleared, no join attempted.
	ENV.setg("Join_friend_after_display", 2)
	ENV.getg("Sr4_state").pending_join_kind = "steam"
	ENV.getg("Sr4_state").pending_join_tag = "4999"
	ENV.call("options_display_cal_button_b")
	ENV.eq(ENV.getg("Sr4_state").pending_join_kind, "", "cancel clears pending kind")
	ENV.eq(ENV.getg("Sr4_state").pending_join_tag, "", "cancel clears pending tag")
	ENV.eq(#H.joins, 1, "cancel does not join")
	ENV.eq(ENV.getg("Join_friend_after_display"), 2, "Join_friend_after_display untouched by cancel")
	ENV.truthy(ENV.has_transition("pop", 2), "cancel pops 2 from display cal")
end

function TESTS.join_button_a_epic_eos_and_no_cal()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.native_responder = true
	CONF.seen_cal = true
	EPIC_FRIENDS = { { name = "EpicA", id = 1, invite_tag = "tagA", flags = 6 } }
	FRIENDS = { { name = "SteamB", tag = "4202", online = true, joinable = true, has_connect = true } }
	pause_init(ENV.getg("COOP_ONLINE_JOIN_LIST"))
	ENV.eq(H.overlay.steam, 0, "join list does not open steam overlay")
	ENV.eq(H.overlay.epic, 0, "join list does not open epic overlay")
	ENV.call("pause_invite_friends_do_responder")
	local d = ENV.LIST.drawn
	ENV.eq(#d, 2, "EOS join list merged rows")
	ENV.eq(d[1].channel, "epic", "row 1 epic")
	ENV.eq(d[2].channel, "steam", "row 2 steam after Epic rows")
	ENV.eq(d[1].label, "EpicA (Epic)", "merged join epic row label suffix")
	ENV.eq(d[2].label, "SteamB (Steam)", "merged join steam row label suffix")
	-- Epic row, seen cal: native join with epic_index
	select_row(1)
	ENV.call("pause_invite_friends_button_a")
	ENV.eq(H.misc[#H.misc][1], "can_send", "epic join checks can_send")
	ENV.eq(H.misc[#H.misc][2], 0, "epic join can_send index 0")
	ENV.eq(H.joiner_in_progress[1], 0, "native join friend in progress with epic_index")
	ENV.getg("Sr4_state").pending_join_kind = "stale"
	-- can_send false blocks epic join
	CONF.can_send_invite = false
	select_row(1)
	ENV.call("pause_invite_friends_button_a")
	ENV.eq(#H.joiner_in_progress, 1, "can_send false blocks epic join")
	ENV.eq(last_dialog().title, "INVITE_FAILED_TITLE", "epic join check failure dialog")
	CONF.can_send_invite = true
	-- Steam row joins via bridge
	select_row(2)
	ENV.call("pause_invite_friends_button_a")
	ENV.eq(H.joins[1], "4202", "steam row joins via bridge in EOS mode")
	ENV.eq(ENV.getg("Sr4_state").pending_join_kind, "", "pending kind cleared on steam join")
	-- Epic row, unseen cal: defers to display calibration with original flow
	CONF.seen_cal = false
	select_row(1)
	ENV.call("pause_invite_friends_button_a")
	ENV.eq(ENV.getg("Join_friend_after_display"), 0, "epic unseen-cal stores epic_index")
	ENV.eq(ENV.getg("Sr4_state").pending_join_kind, "", "pending kind empty for epic join")
	ENV.eq(H.pushes[#H.pushes], "pause_options_display_cal", "display-cal pushed for epic")
	ENV.call("pause_options_display_cal_init")
	ENV.call("options_display_cal_button_a")
	ENV.eq(H.joiner_in_progress[2], 0, "epic join executes after calibration")
end

function TESTS.pause_coop_invite_sets_operation()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	ENV.setg("Coop_connect_operation", ENV.getg("COOP_ONLINE_JOIN_LIST"))
	local ID_INVITE = 1 -- pause_co_op_menu.lua local
	ENV.LIST:draw_items({ { id = ID_INVITE, type = TYPE_BUTTON, label = "COOP_MENU_INVITE" } }, 1)
	ENV.call("pause_co_op_menu_button_a")
	ENV.eq(ENV.getg("Coop_connect_operation"), 0, "ID_INVITE sets COOP_INVITE_LIST")
	ENV.truthy(ENV.has_transition("push", "pause_invite_friends"), "ID_INVITE pushes pause_invite_friends")
	-- network offline dialog path unchanged, no push
	ENV.setg("Coop_connect_operation", ENV.getg("COOP_ONLINE_JOIN_LIST"))
	CONF.connected_network = false
	ENV.call("pause_co_op_menu_button_a")
	ENV.eq(ENV.getg("Coop_connect_operation"), 1, "operation untouched when offline")
	ENV.eq(last_dialog().body, "NO_NETWORK_CONNECTION", "offline dialog")
end

function TESTS.pause_coop_invite_rows_split()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	ENV.call("pause_co_op_menu_init")
	local d = ENV.LIST.drawn
	ENV.truthy(d ~= nil, "coop menu drawn")
	ENV.truthy(find_row_index(1) ~= nil, "combined native invite row present in EOS mode")
	ENV.eq(find_row_index(8), nil, "no separate steam invite row")
	ENV.eq(find_row_index(9), nil, "no separate epic invite row")
	ENV.eq(d[find_row_index(1)].label, "COOP_MENU_INVITE", "combined invite row uses native tag")
	ENV.eq(d[find_row_index(1)].disabled, false, "invite row enabled when joinable")
	-- not joinable disables the invite row
	CONF.joinable = false
	ENV.call("pause_co_op_menu_init")
	d = ENV.LIST.drawn
	ENV.eq(d[find_row_index(1)].disabled, true, "invite row disabled when not joinable")
	CONF.joinable = true
	ENV.call("pause_co_op_menu_init")
	-- EOS mode: invite row resolves to the Epic channel (service required)
	local S = ENV.getg("Sr4_state")
	ENV.clear_events()
	ENV.LIST:set_selection(find_row_index(1))
	ENV.setg("Coop_connect_operation", 1)
	ENV.call("pause_co_op_menu_button_a")
	ENV.eq(S.invite_channel, "", "combined invite row clears invite channel override")
	ENV.eq(ENV.getg("Coop_connect_operation"), 0, "invite row sets COOP_INVITE_LIST")
	ENV.truthy(ENV.has_transition("push", "pause_invite_friends"), "invite row pushes pause_invite_friends")
	-- EOS service offline blocks the Epic channel
	ENV.clear_events()
	CONF.connected_service = false
	ENV.LIST:set_selection(find_row_index(1))
	ENV.call("pause_co_op_menu_button_a")
	ENV.eq(#H.transitions, 0, "epic channel invite blocked when EOS service offline")
	ENV.eq(last_dialog().title, "MENU_TITLE_WARNING", "epic offline warning title")
	ENV.eq(last_dialog().body, "NOT_LOGGED_IN_EPIC", "epic offline warning body")
	-- EOS mode with steam coop channel resolves to Steam (no EOS service needed)
	ENV.clear_events()
	S.coop_channel = "steam"
	ENV.LIST:set_selection(find_row_index(1))
	ENV.call("pause_co_op_menu_button_a")
	ENV.truthy(ENV.has_transition("push", "pause_invite_friends"), "steam channel invite opens while EOS service offline")
	S.coop_channel = ""
	CONF.connected_service = true
	-- Steam mode: same single native row, Steam channel
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	ENV.clear_events()
	ENV.call("pause_co_op_menu_init")
	d = ENV.LIST.drawn
	ENV.truthy(find_row_index(1) ~= nil, "steam mode shows combined native invite row")
	ENV.eq(find_row_index(8), nil, "steam mode has no separate steam invite row")
	ENV.eq(find_row_index(9), nil, "steam mode has no epic invite row")
	CONF.connected_service = false
	ENV.LIST:set_selection(find_row_index(1))
	ENV.call("pause_co_op_menu_button_a")
	ENV.truthy(ENV.has_transition("push", "pause_invite_friends"), "steam mode invite ignores EOS service state")
	CONF.connected_service = true
	-- EOS mode without Steam client still shows the same native row
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = false
	ENV.call("pause_co_op_menu_init")
	d = ENV.LIST.drawn
	ENV.truthy(find_row_index(1) ~= nil, "EOS mode without Steam shows combined invite row")
	ENV.eq(find_row_index(8), nil, "no separate steam invite row without Steam")
	ENV.eq(find_row_index(9), nil, "no separate epic invite row without Steam")
	-- Main menu co-op options (In_pause_menu == false): no invite row, settings still present
	CONF.steam_available = true
	ENV.setg("In_pause_menu", false)
	ENV.call("pause_co_op_menu_init")
	d = ENV.LIST.drawn
	ENV.eq(find_row_index(1), nil, "main menu coop options has no invite row")
	ENV.truthy(find_row_index(10) ~= nil, "main menu coop options still has SR4 config rows")
end

function TESTS.pause_coop_config_rows()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CONF.eos_available = true
	CFG.mode = "auto"
	CFG.stability = "1"
	CFG.loading = "0"
	CFG.loading_async = "0"
	CFG.diagnostics = "0"
	CFG.verbose = "0"
	CFG.language = "auto"
	ENV.call("pause_co_op_menu_init")
	local S = ENV.getg("Sr4_state")
	local d = ENV.LIST.drawn
	local function row(id)
		local dd = ENV.LIST.drawn
		local i = find_row_index(id)
		if i == nil then return nil end
		return dd[i]
	end
	ENV.truthy(row(10) ~= nil and row(15) ~= nil, "config rows present")
	ENV.eq(#d, 10, "pause coop list has 10 rows (combined invite + privacy + FF + crossplay toggle + 6 settings)")
	ENV.eq(H.draws[#H.draws].max_buttons, 10, "coop list drawn with max 10 visible rows")
	ENV.eq(d[1].id, 1, "first row is the single combined invite row")
	ENV.eq(d[1].label, "COOP_MENU_INVITE", "combined invite row uses native tag")
	ENV.eq(d[5].id, 10, "first setting row follows native rows")
	ENV.eq(d[10].id, 15, "verbose row is last")
	ENV.eq(find_row_index(16), nil, "language row moved out of co-op options (now in Settings)")
	ENV.eq(S.coop_dirty, false, "fresh pause coop session has no staged changes")
	ENV.eq(S.coop_pending, nil, "fresh pause coop session has no pending table")
	ENV.eq(row(10).type, TYPE_TOGGLE, "mode row is toggle")
	ENV.eq(row(10).label, "ONLINE MODE", "mode row label has no suffix")
	ENV.eq(row(10).options[1], "AUTO", "mode option 1 AUTO")
	ENV.eq(row(10).options[2], "STEAM", "mode option 2 STEAM")
	ENV.eq(row(10).options[3], "EOS / EPIC", "mode option 3 EOS / EPIC")
	ENV.eq(row(10).option_values[1], "auto", "mode value 1 auto")
	ENV.eq(row(10).option_values[2], "steam", "mode value 2 steam")
	ENV.eq(row(10).option_values[3], "eos", "mode value 3 eos")
	ENV.eq(row(10).current_value, 1, "mode current index auto")
	ENV.eq(row(11).label, "STABILITY PATCHES", "stability row label")
	ENV.eq(row(11).options[1], "OFF", "boolean option 1 OFF")
	ENV.eq(row(11).options[2], "ON", "boolean option 2 ON")
	ENV.eq(row(11).option_values[1], "0", "boolean value 1")
	ENV.eq(row(11).option_values[2], "1", "boolean value 2")
	ENV.eq(row(11).current_value, 2, "stability current ON")
	ENV.eq(row(12).label, "LOADING PATCHES", "loading row label")
	ENV.eq(row(12).current_value, 1, "loading current OFF")
	ENV.eq(row(13).label, "ASYNC LOADING", "loading_async row label")
	ENV.eq(row(14).label, "DIAGNOSTICS", "diagnostics row label")
	ENV.eq(row(15).label, "VERBOSE LOG", "verbose row label")
	ENV.eq(row(16), nil, "co-op options has no language row")
	for _, id in ipairs({ 10, 11, 12, 13, 14, 15 }) do
		local lbl = row(id).label
		ENV.eq(string.find(lbl, "(RESTART)", 1, true), nil, "row " .. id .. " has no (RESTART) suffix")
		ENV.eq(string.find(lbl, "(LIVE)", 1, true), nil, "row " .. id .. " has no (LIVE) suffix")
	end

	-- Right/Left on setting rows only stage the value; nothing is written
	-- until F2/Y Apply (native Display staging).
	ENV.LIST:set_selection(find_row_index(10))
	ENV.call("pause_co_op_menu_nav_right")
	ENV.eq(#H.cfg_sets, 0, "mode right only stages (no cfg_set)")
	ENV.eq(CFG.mode, "auto", "saved mode untouched by staging")
	ENV.eq(row(10).current_value, 2, "mode row shows staged steam")
	ENV.eq(S.coop_pending.mode, "steam", "pending mode steam")
	ENV.eq(S.coop_dirty, true, "dirty after staging mode")
	ENV.eq(ENV.LIST:get_id(), 10, "selection kept on mode row after staging")
	ENV.eq(#ENV.HINTBAR.hints, 3, "staged cfg row shows B + X + Apply")
	ENV.eq(ENV.HINTBAR.hints[3][1], CTRL_BUTTON_Y, "staged row Apply hint Y")
	ENV.eq(ENV.HINTBAR.hints[3][2], "PLT_MENU_APPLY", "staged row Apply tag")
	ENV.eq(ENV.HINTBAR.hints[3][3], "F2", "staged row Apply key F2")
	ENV.call("pause_co_op_menu_nav_right")
	ENV.eq(S.coop_pending.mode, "eos", "second right stages eos")
	ENV.eq(#H.cfg_sets, 0, "second mode stage still writes nothing")
	ENV.call("pause_co_op_menu_nav_left")
	ENV.eq(S.coop_pending.mode, "steam", "left stages back to steam")
	ENV.eq(#H.cfg_sets, 0, "mode staging never writes")
	-- Toggle wrap-around: stability ON -> OFF (index 2 -> 1)
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("pause_co_op_menu_nav_left")
	ENV.eq(#H.cfg_sets, 0, "stability toggle only stages")
	ENV.eq(CFG.stability, "1", "saved stability untouched by staging")
	ENV.eq(S.coop_pending.stability, "0", "pending stability 0")
	ENV.eq(row(11).current_value, 1, "stability row shows staged OFF")
	-- Loading on via nav_right
	ENV.LIST:set_selection(find_row_index(12))
	ENV.call("pause_co_op_menu_nav_right")
	ENV.eq(S.coop_pending.loading, "1", "pending loading 1")
	ENV.eq(CFG.loading, "0", "saved loading untouched by staging")
	-- Async loading, diagnostics and verbose via button_a (non-host client allowed)
	CONF.is_host = false
	ENV.LIST:set_selection(find_row_index(13))
	ENV.call("pause_co_op_menu_button_a")
	ENV.eq(S.coop_pending.loading_async, "1", "pending async loading 1")
	ENV.LIST:set_selection(find_row_index(14))
	ENV.call("pause_co_op_menu_button_a")
	ENV.eq(S.coop_pending.diagnostics, "1", "pending diagnostics 1")
	ENV.LIST:set_selection(find_row_index(15))
	ENV.call("pause_co_op_menu_button_a")
	ENV.eq(S.coop_pending.verbose, "1", "pending verbose 1")
	ENV.eq(#H.cfg_sets, 0, "all staged edits together wrote nothing")

	-- Save failure on F2: attempts only the staged keys, warns (EN while
	-- language=auto), clears staging and rebuilds rows from saved values.
	CONF.cfg_save_ok = false
	ENV.call("pause_co_op_menu_apply")
	ENV.eq(#H.cfg_sets, 6, "failed apply attempts the six staged keys")
	local keys = {}
	for i = 1, 6 do
		local s = H.cfg_sets[i]
		keys[#keys + 1] = s.key .. "=" .. s.value
	end
	ENV.eq(table.concat(keys, ","), "mode=steam,stability=0,loading=1,loading_async=1,diagnostics=1,verbose=1", "failed apply ordered staged writes")
	ENV.eq(last_dialog().title, "MENU_TITLE_WARNING", "save failure warning title")
	ENV.contains(last_dialog().body, "sr4fix.ini", "save failure warning mentions sr4fix.ini")
	ENV.contains(last_dialog().body, "Could not save the SR4 Fix setting", "EN save failure text")
	ENV.eq(S.coop_dirty, false, "failed apply clears dirty")
	ENV.eq(S.coop_pending, nil, "failed apply clears pending")
	ENV.eq(row(10).current_value, 1, "failed apply rebuilds saved mode")
	ENV.eq(row(11).current_value, 2, "failed apply rebuilds saved stability")
	CONF.cfg_save_ok = true
	-- Client non-host still cannot change FF toggle (original guard preserved)
	ENV.LIST:set_selection(find_row_index(4))
	local sets_before_ff = #H.cfg_sets
	ENV.call("pause_co_op_menu_nav_right")
	ENV.eq(#H.cfg_sets, sets_before_ff, "non-host FF toggle ignored (no cfg_set)")
	ENV.eq(S.coop_dirty, false, "non-host FF toggle does not stage")
	ENV.eq(ENV.LIST.drawn[find_row_index(4)].current_value, 1, "non-host FF row value unchanged")
	CONF.is_host = true

	-- Descriptions in the native tooltip, hints B/X/Apply on cfg rows
	ENV.LIST:set_selection(find_row_index(10) - 1)
	ENV.call("pause_co_op_menu_nav_down")
	ENV.eq(ENV.LIST:get_id(), 10, "nav_down selects mode row")
	ENV.eq(#ENV.HINTBAR.hints, 3, "cfg row shows B + X + Apply hints")
	ENV.eq(ENV.HINTBAR.hints[1][1], CTRL_MENU_BUTTON_B, "first hint B")
	ENV.eq(ENV.HINTBAR.hints[2][1], CTRL_BUTTON_X, "second hint X")
	ENV.eq(ENV.HINTBAR.hints[2][2], "MENU_RESTORE_DEFAULTS", "X hint tag")
	ENV.eq(ENV.HINTBAR.hints[3][1], CTRL_BUTTON_Y, "third hint Y apply")
	ENV.eq(ENV.HINTBAR.hints[3][2], "PLT_MENU_APPLY", "apply hint tag")
	ENV.eq(ENV.HINTBAR.hints[3][3], "F2", "apply hint key F2")
	ENV.contains(tip_text(), "Online mode", "EN mode description shown in pause tooltip")
	ENV.eq(tip_text(), "Online mode: auto, Steam or EOS.", "mode description exact (staged apply)")
	ENV.eq(string.find(tip_text(), "Applies immediately", 1, true), nil, "mode description no longer promises immediate apply")
	ENV.truthy(tip_visible(), "pause tooltip visible on cfg row")
	ENV.eq(string.find(tip_text(), "[Esc]", 1, true), nil, "EN tooltip has no custom Back legend")
	ENV.eq(string.find(tip_text(), "[X]", 1, true), nil, "EN tooltip has no custom Reset legend")
	ENV.eq(ENV.HEADER.crumb, nil, "pause info line leaves header crumb untouched")
	ENV.eq(ENV.HINTBAR.visible, true, "native hint bar visible")
	ENV.eq(#H.coop_infos, 0, "pause tooltip path never calls C overlay")
	ENV.call("pause_co_op_menu_nav_down")
	ENV.eq(ENV.LIST:get_id(), 11, "nav_down selects stability row")
	ENV.truthy(tip_visible(), "pause tooltip stays visible on stability row")
	ENV.contains(tip_text(), "Stability patches", "stability description shown")
	ENV.eq(string.find(tip_text(), "Saved.", 1, true), nil, "stability description has no Saved suffix")
	ENV.eq(string.find(tip_text(), "Restart required", 1, true), nil, "stability does not require restart")
	ENV.call("pause_co_op_menu_nav_up")
	ENV.eq(ENV.LIST:get_id(), 10)

	-- Labels follow [ui] language live: the language row now lives in regular
	-- Settings -> SR4 FIX, and the co-op menu rebuilds its rows on focus while
	-- staged sr4fix.ini values survive the rebuild.
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("pause_co_op_menu_nav_left")
	ENV.eq(S.coop_pending.stability, "0", "stability staged before language rebuild")
	local sets_before_lang = #H.cfg_sets
	CFG.language = "uk"
	ENV.call("pause_co_op_menu_gained_focus")
	ENV.eq(S.coop_dirty, true, "language rebuild keeps dirty flag")
	ENV.eq(S.coop_pending.stability, "0", "language rebuild keeps staged stability")
	ENV.eq(#H.cfg_sets, sets_before_lang, "language rebuild performs no writes")
	ENV.eq(row(10).label, "МЕРЕЖЕВИЙ РЕЖИМ", "uk mode label after language change")
	ENV.eq(row(10).options[1], "АВТО", "uk mode option AUTO")
	ENV.eq(row(10).options[2], "STEAM", "uk mode option STEAM")
	ENV.eq(row(11).label, "ПАТЧІ СТАБІЛЬНОСТІ", "uk stability label")
	ENV.eq(row(11).options[1], "ВИМК.", "uk OFF label")
	ENV.eq(row(11).options[2], "УВІМК.", "uk ON label")
	ENV.eq(row(11).current_value, 1, "uk stability row still shows staged OFF")
	ENV.eq(row(12).label, "ПАТЧІ ЗАВАНТАЖЕННЯ", "uk loading label")
	ENV.eq(row(13).label, "АСИНХРОННЕ ЗАВАНТАЖЕННЯ", "uk async label")
	ENV.eq(row(14).label, "ДІАГНОСТИКА", "uk diagnostics label")
	ENV.eq(row(15).label, "ДЕТАЛЬНИЙ ЖУРНАЛ", "uk verbose label")
	ENV.eq(row(1).label, "COOP_MENU_INVITE", "uk combined invite row keeps native tag")
	ENV.LIST:set_selection(find_row_index(10) - 1)
	ENV.call("pause_co_op_menu_nav_down")
	ENV.contains(tip_text(), "Мережевий режим", "uk mode description shown")
	ENV.eq(tip_text(), "Мережевий режим: auto, Steam чи EOS.", "uk mode description exact (staged apply)")
	ENV.eq(string.find(tip_text(), "Діє одразу", 1, true), nil, "uk mode description no longer promises immediate apply")
	ENV.eq(string.find(tip_text(), "[Esc]", 1, true), nil, "uk tooltip has no custom Back legend")
	ENV.eq(string.find(tip_text(), "[X]", 1, true), nil, "uk tooltip has no custom Reset legend")
	-- Save failure in Ukrainian (staged stability OFF applied with F2)
	CONF.cfg_save_ok = false
	local sets_before_uk = #H.cfg_sets
	ENV.call("pause_co_op_menu_apply")
	ENV.eq(#H.cfg_sets, sets_before_uk + 1, "uk failed apply attempts staged stability")
	ENV.eq(last_dialog().title, "MENU_TITLE_WARNING", "uk save failure warning title")
	ENV.contains(last_dialog().body, "Не вдалося зберегти", "uk save failure text")
	CONF.cfg_save_ok = true
	ENV.eq(S.coop_dirty, false, "uk failed apply clears dirty")
	ENV.eq(S.coop_pending, nil, "uk failed apply clears pending")
	-- Back to game language (English fallback) live
	CFG.language = "auto"
	ENV.call("pause_co_op_menu_gained_focus")
	ENV.eq(row(10).label, "ONLINE MODE", "EN mode label restored")
	ENV.eq(row(11).label, "STABILITY PATCHES", "EN stability label restored")
	ENV.eq(row(1).label, "COOP_MENU_INVITE", "EN combined invite label restored")

	-- Stage all six keys, then F2 applies every changed key once and rebuilds.
	local sets_before_apply = #H.cfg_sets
	ENV.LIST:set_selection(find_row_index(10))
	ENV.call("pause_co_op_menu_nav_right")
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("pause_co_op_menu_nav_left")
	ENV.LIST:set_selection(find_row_index(12))
	ENV.call("pause_co_op_menu_nav_right")
	ENV.LIST:set_selection(find_row_index(13))
	ENV.call("pause_co_op_menu_nav_right")
	ENV.LIST:set_selection(find_row_index(14))
	ENV.call("pause_co_op_menu_nav_right")
	ENV.LIST:set_selection(find_row_index(15))
	ENV.call("pause_co_op_menu_nav_right")
	ENV.eq(#H.cfg_sets, sets_before_apply, "six staged edits write nothing")
	ENV.eq(S.coop_dirty, true, "dirty after six staged edits")
	ENV.eq(ENV.LIST:get_id(), 15, "verbose row selected before apply")
	ENV.call("pause_co_op_menu_apply")
	ENV.eq(#H.cfg_sets, sets_before_apply + 6, "F2 apply writes six changed keys once")
	keys = {}
	for i = 1, 6 do
		local s = H.cfg_sets[sets_before_apply + i]
		keys[#keys + 1] = s.key .. "=" .. s.value
	end
	ENV.eq(table.concat(keys, ","), "mode=steam,stability=0,loading=1,loading_async=1,diagnostics=1,verbose=1", "successful apply key/value order")
	ENV.eq(CFG.mode, "steam", "mode applied")
	ENV.eq(CFG.stability, "0", "stability applied")
	ENV.eq(CFG.loading, "1", "loading applied")
	ENV.eq(CFG.loading_async, "1", "async loading applied")
	ENV.eq(CFG.diagnostics, "1", "diagnostics applied")
	ENV.eq(CFG.verbose, "1", "verbose applied")
	ENV.eq(S.coop_dirty, false, "dirty cleared after successful apply")
	ENV.eq(S.coop_pending, nil, "pending cleared after successful apply")
	ENV.eq(ENV.LIST:get_id(), 15, "apply keeps verbose row selected")
	ENV.eq(row(10).current_value, 2, "rebuilt mode row shows steam")
	ENV.eq(row(11).current_value, 1, "rebuilt stability row shows OFF")
	ENV.eq(row(12).current_value, 2, "rebuilt loading row shows ON")
	ENV.eq(row(13).current_value, 2, "rebuilt async row shows ON")
	ENV.eq(row(14).current_value, 2, "rebuilt diagnostics row shows ON")
	ENV.eq(row(15).current_value, 2, "rebuilt verbose row shows ON")
	-- Clean F2 (nothing staged) is a no-op
	ENV.call("pause_co_op_menu_apply")
	ENV.eq(#H.cfg_sets, sets_before_apply + 6, "F2 with no staged changes writes nothing")

	-- Rebuild reflects all saved CFG values in fresh rows; init clears staging
	ENV.call("pause_co_op_menu_init")
	ENV.eq(S.coop_dirty, false, "init resets dirty flag")
	ENV.eq(S.coop_pending, nil, "init resets pending table")
	ENV.eq(row(10).current_value, 2, "rebuilt mode row reflects saved steam")
	ENV.eq(row(11).current_value, 1, "rebuilt stability row reflects saved OFF")
	ENV.eq(row(12).current_value, 2, "rebuilt loading row reflects saved ON")
	ENV.eq(row(13).current_value, 2, "rebuilt async row reflects saved ON")
	ENV.eq(row(14).current_value, 2, "rebuilt diagnostics row reflects saved ON")
	ENV.eq(row(15).current_value, 2, "rebuilt verbose row reflects saved ON")
end

function TESTS.pause_coop_mode_availability()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.steam_available = true
	CONF.eos_available = false
	CFG.mode = "auto"
	ENV.call("pause_co_op_menu_init")
	local S = ENV.getg("Sr4_state")
	local function mode_row()
		return ENV.LIST.drawn[find_row_index(10)]
	end
	local r = mode_row()
	ENV.eq(#r.option_values, 2, "Steam mode without EOS offers auto + steam")
	ENV.eq(r.option_values[1], "auto", "value 1 auto")
	ENV.eq(r.option_values[2], "steam", "value 2 steam")
	ENV.eq(r.options[1], "AUTO", "display 1 AUTO")
	ENV.eq(r.options[2], "STEAM", "display 2 STEAM")
	ENV.eq(r.current_value, 1, "saved auto index 1")

	-- Saved value that is not currently offered shows AUTO without writing ini
	CFG.mode = "eos"
	ENV.call("pause_co_op_menu_gained_focus")
	r = mode_row()
	ENV.eq(r.current_value, 1, "unoffered saved eos shows AUTO")
	ENV.eq(#H.cfg_sets, 0, "building rows never writes sr4fix.ini")
	ENV.LIST:set_selection(find_row_index(10))
	ENV.call("pause_co_op_menu_nav_right")
	ENV.eq(#H.cfg_sets, 0, "right only stages the next offered value")
	ENV.eq(CFG.mode, "eos", "saved eos unchanged while staging")
	ENV.eq(S.coop_pending.mode, "steam", "right from clamped AUTO stages steam (skips unavailable eos)")
	ENV.eq(mode_row().current_value, 2, "row shows staged steam index 2")
	ENV.call("pause_co_op_menu_nav_right")
	ENV.eq(S.coop_pending.mode, "auto", "two-option toggle wraps staged steam -> auto")
	ENV.eq(#H.cfg_sets, 0, "wrapping stages without writing")
	ENV.eq(mode_row().current_value, 1, "row shows wrapped auto index 1")
	ENV.call("pause_co_op_menu_apply")
	ENV.eq(#H.cfg_sets, 1, "F2 apply writes the changed mode once")
	ENV.eq(H.cfg_sets[1].key, "mode", "applied key is mode")
	ENV.eq(H.cfg_sets[1].value, "auto", "pending auto written over unoffered saved eos")
	ENV.eq(CFG.mode, "auto", "mode saved as auto")
	ENV.eq(mode_row().current_value, 1, "rebuilt row shows applied auto")
	ENV.eq(S.coop_dirty, false, "apply clears dirty")

	-- Steam mode with EOS available offers all three modes
	CONF.eos_available = true
	CFG.mode = "steam"
	ENV.call("pause_co_op_menu_init")
	r = mode_row()
	ENV.eq(#r.option_values, 3, "Steam mode with EOS offers auto + steam + eos")
	ENV.eq(r.option_values[3], "eos", "third value eos")
	ENV.eq(r.current_value, 2, "saved steam index 2")
	ENV.eq(#H.cfg_sets, 1, "init clears staging without writing")

	-- EOS mode without Steam client: only auto + eos
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = false
	CONF.eos_available = true
	CFG.mode = "steam"
	ENV.call("pause_co_op_menu_init")
	r = mode_row()
	ENV.eq(#r.option_values, 2, "EOS mode without Steam offers auto + eos")
	ENV.eq(r.option_values[1], "auto", "value 1 auto")
	ENV.eq(r.option_values[2], "eos", "value 2 eos")
	ENV.eq(r.options[2], "EOS / EPIC", "eos display label")
	ENV.eq(r.current_value, 1, "unoffered saved steam shows AUTO")
	ENV.LIST:set_selection(find_row_index(10))
	ENV.call("pause_co_op_menu_nav_right")
	ENV.eq(#H.cfg_sets, 1, "staging eos over saved steam writes nothing")
	ENV.eq(CFG.mode, "steam", "saved mode still steam while staged")
	ENV.eq(S.coop_pending.mode, "eos", "right stages eos when steam unavailable")
	ENV.eq(mode_row().current_value, 2, "row shows staged eos")
	ENV.call("pause_co_op_menu_apply")
	ENV.eq(#H.cfg_sets, 2, "F2 applies staged eos once")
	ENV.eq(H.cfg_sets[2].value, "eos", "eos applied over unoffered saved steam")
	ENV.eq(CFG.mode, "eos", "right picks eos when steam unavailable")
	ENV.eq(mode_row().current_value, 2, "rebuilt row shows eos selected")

	-- EOS mode with Steam available but no EOS library: auto + steam
	CONF.steam_available = true
	CONF.eos_available = false
	CFG.mode = "eos"
	ENV.call("pause_co_op_menu_init")
	r = mode_row()
	ENV.eq(#r.option_values, 2, "mode offers auto + steam when only Steam detected")
	ENV.eq(r.option_values[2], "steam", "value 2 steam")
	ENV.eq(r.current_value, 1, "unoffered eos shows AUTO")

	-- No backend available: AUTO is still offered (never an empty toggle)
	CONF.steam_available = false
	CONF.eos_available = false
	ENV.call("pause_co_op_menu_init")
	r = mode_row()
	ENV.eq(#r.option_values, 1, "auto is always offered")
	ENV.eq(r.option_values[1], "auto", "only value auto")
	ENV.eq(r.options[1], "AUTO", "display AUTO")

	-- Language row moved to the regular Settings -> SR4 FIX submenu
	ENV.eq(find_row_index(16), nil, "no language row in co-op list")
	ENV.eq(#H.cfg_sets, 2, "mode list rebuilds never wrote extra config keys")
end

function TESTS.pause_coop_layout_hints_mouse()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CONF.eos_available = true
	CONF.epic_available = true
	ENV.call("pause_co_op_menu_init")
	local S = ENV.getg("Sr4_state")
	ENV.eq(S.coop_menu_open, true, "coop_menu_open set for pause instance")
	-- info line is drawn by the native VINT tooltip object (no C overlay)
	local ca = ENV.obj_prop("text_crumb", "anchor")
	local cs = ENV.obj_prop("text_crumb", "scale")
	ENV.eq(ca[1], 2, "pause layout leaves crumb anchor x untouched")
	ENV.eq(ca[2], -43, "pause layout leaves crumb anchor y untouched")
	ENV.eq(cs[1], 1, "pause layout leaves crumb scale x untouched")
	ENV.eq(cs[2], 1, "pause layout leaves crumb scale y untouched")
	ENV.eq(ENV.HEADER.crumb, nil, "pause init does not write header crumb")
	ENV.eq(#H.coop_infos, 0, "pause init never calls C overlay info line")
	-- pause tooltip object: created as native text child of screen_grp with
	-- Display's global text properties
	local grp = ENV.obj_handles.screen_grp
	local created = ENV.created("tool_tip_text")
	ENV.truthy(created ~= nil, "pause tooltip object created")
	ENV.eq(created.kind, "text", "tooltip kind text")
	ENV.eq(created.parent, grp, "tooltip parent is screen_grp")
	ENV.eq(created.handle, S.coop_tip_h, "tooltip handle stored in Sr4_state")
	ENV.eq(tip_prop("depth"), -100, "tooltip depth")
	ENV.eq(tip_prop("mouse_depth"), -100, "tooltip mouse_depth")
	ENV.eq(tip_prop("font"), "thin", "tooltip font")
	ENV.eq(tip_prop("word_wrap"), true, "tooltip word_wrap")
	ENV.eq(tip_prop("wrap_width"), 600, "tooltip wrap_width")
	ENV.eq(tip_prop("leading"), -5, "tooltip leading")
	ENV.eq(tip_prop("auto_offset"), "sw", "tooltip auto_offset")
	ENV.eq(ENV.obj_prop_handle(created.handle, "anchor")[1], 136, "tooltip anchor x")
	ENV.eq(ENV.obj_prop_handle(created.handle, "anchor")[2], 576, "tooltip anchor y")
	ENV.eq(ENV.obj_prop_handle(created.handle, "text_scale")[1], 0.8, "tooltip scale x")
	ENV.eq(ENV.obj_prop_handle(created.handle, "text_scale")[2], 0.8, "tooltip scale y")
	ENV.eq(ENV.obj_prop_handle(created.handle, "offset")[1], 0, "tooltip offset x")
	ENV.eq(ENV.obj_prop_handle(created.handle, "offset")[2], -49.6, "tooltip offset y")
	ENV.eq(ENV.obj_prop_handle(created.handle, "tint")[1], 0.6667, "tooltip tint r")
	ENV.eq(ENV.obj_prop_handle(created.handle, "tint")[2], 0.6667, "tooltip tint g")
	ENV.eq(ENV.obj_prop_handle(created.handle, "tint")[3], 0.6667, "tooltip tint b")
	ENV.eq(ENV.obj_prop_handle(created.handle, "shadow_offset")[1], 0, "tooltip shadow_offset x")
	ENV.eq(ENV.obj_prop_handle(created.handle, "line_frame_w")[1], "", "tooltip line_frame_w")
	ENV.eq(ENV.obj_prop_handle(created.handle, "line_frame_m")[1], "", "tooltip line_frame_m")
	ENV.eq(ENV.obj_prop_handle(created.handle, "line_frame_e")[1], "", "tooltip line_frame_e")
	ENV.eq(tip_visible(), false, "tooltip hidden on init non-setting invite row")
	ENV.eq(ENV.HINTBAR.visible, true, "native hint bar visible on pause layout")
	ENV.eq(#ENV.HINTBAR.hints, 1, "init non-setting row native hint B only")
	local ah = ENV.obj_prop("header", "anchor")
	local al = ENV.obj_prop("list", "anchor")
	ENV.eq(ah, nil, "header anchor not written directly")
	ENV.eq(al, nil, "list anchor not written directly")
	-- active layout lives in the six shared screen tween slots (140/83)
	assert_active_tweens(140, 83, "pause init")
	ENV.eq(ENV.tween_value("back_out_twn3", "start_value", 2), nil, "back_out list not touched on init")
	ENV.eq(ENV.tween_value("back_out_twn2", "start_value", 2), nil, "back_out header not touched on init")
	-- init draw order: set_properties(...,true) + draw_items (no animate arg),
	-- then set_list_style before set_screen_data, then mouse bind + hints
	ENV.eq(H.draws[#H.draws].max_buttons, 10, "max 10 rows visible in pause")
	ENV.eq(H.draws[#H.draws].animate_list, nil, "init draw_items has no animate arg")
	local lp = H.list_props[#H.list_props].args
	ENV.eq(lp[7], true, "init set_properties include_scrollbar_in_width true")
	local saw_draw_after_props = false
	for i = #H.order, 2, -1 do
		if H.order[i] == "draw_items" and H.order[i - 1] == "set_properties" then
			saw_draw_after_props = true
			break
		end
	end
	ENV.truthy(saw_draw_after_props, "init set_properties precedes draw_items")
	ENV.eq(#H.menu_calls >= 2, true, "init stores list style + screen data")
	ENV.eq(H.menu_calls[#H.menu_calls - 1], "list_style", "set_list_style called before set_screen_data")
	ENV.eq(H.menu_calls[#H.menu_calls], "screen_data", "set_screen_data called last")
	-- first row = combined native invite (non-setting): B hint only
	ENV.eq(ENV.LIST:get_id(), 1, "first row is combined invite")
	ENV.eq(#ENV.HINTBAR.hints, 1, "non-setting row shows only back hint")
	ENV.eq(ENV.HINTBAR.hints[1][1], CTRL_MENU_BUTTON_B, "back hint B")
	ENV.eq(ENV.HINTBAR.hints[1][2], "MENU_BACK", "back hint tag")
	ENV.eq(ENV.HINTBAR.visible, true, "native hint bar visible on pause")
	-- nav down to mode row: non-setting rows before it are invites/privacy/FF/crossplay
	local mode_pos = find_row_index(10)
	ENV.LIST:set_selection(mode_pos - 1)
	ENV.call("pause_co_op_menu_nav_down")
	ENV.eq(ENV.LIST:get_selection(), mode_pos, "nav_down moves cursor down")
	ENV.eq(ENV.LIST:get_id(), 10, "mode row selected")
	ENV.eq(#ENV.HINTBAR.hints, 3, "cfg row shows B + X + Apply")
	ENV.eq(ENV.HINTBAR.hints[2][1], CTRL_BUTTON_X, "second hint X")
	ENV.eq(ENV.HINTBAR.hints[2][2], "MENU_RESTORE_DEFAULTS", "X hint label")
	ENV.eq(ENV.HINTBAR.hints[3][1], CTRL_BUTTON_Y, "third hint Y apply")
	ENV.eq(ENV.HINTBAR.hints[3][2], "PLT_MENU_APPLY", "apply hint label")
	ENV.eq(ENV.HINTBAR.hints[3][3], "F2", "apply hint key F2")
	ENV.eq(ENV.HINTBAR.visible, true, "native hint bar visible on cfg row")
	ENV.truthy(tip_visible(), "tooltip visible on mode row")
	ENV.contains(tip_text(), "Online mode", "mode description in tooltip")
	ENV.eq(string.find(tip_text(), "[Esc]", 1, true), nil, "cfg tooltip has no custom Back legend")
	ENV.eq(string.find(tip_text(), "[X]", 1, true), nil, "cfg tooltip has no custom Reset legend")
	ENV.call("pause_co_op_menu_nav_down")
	ENV.eq(ENV.LIST:get_id(), 11, "stability row selected")
	ENV.truthy(tip_visible(), "tooltip visible on stability row")
	ENV.contains(tip_text(), "Stability patches", "stability description in tooltip")
	ENV.eq(#ENV.HINTBAR.hints, 3, "stability row native hints B + X + Apply")
	ENV.eq(ENV.HINTBAR.hints[3][1], CTRL_BUTTON_Y, "stability row apply hint Y")
	ENV.call("pause_co_op_menu_nav_up")
	ENV.eq(ENV.LIST:get_id(), 10, "nav_up returns to mode row")
	ENV.eq(tip_visible(), true, "tooltip remains visible on mode row")
	ENV.call("pause_co_op_menu_nav_up")
	ENV.eq(ENV.LIST:get_id(), 7, "nav_up returns to crossplay toggle row")
	ENV.eq(#ENV.HINTBAR.hints, 1, "non-setting toggle row hides X and Apply hints")
	ENV.eq(tip_visible(), false, "non-setting row hides tooltip")
	ENV.eq(#H.coop_infos, 0, "no overlay info calls during navigation")
	ENV.eq(ENV.HINTBAR.visible, true, "native hint bar stays visible on non-setting row")
	-- non-PC: no X hint even on a setting row
	CONF.platform = "PS3"
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("pause_co_op_menu_nav_down")
	ENV.eq(ENV.LIST:get_id(), 12, "non-PC nav moves to loading row")
	ENV.eq(#ENV.HINTBAR.hints, 1, "non-PC setting row has no X or Apply hint")
	ENV.truthy(tip_visible(), "tooltip still works on non-PC cfg row")
	CONF.platform = "PC"
	ENV.call("pause_co_op_menu_nav_up")
	ENV.eq(ENV.LIST:get_id(), 11, "PC nav returns to stability row")
	ENV.eq(#ENV.HINTBAR.hints, 3, "PC setting row shows X and Apply hints again")
	ENV.LIST:set_selection(1)
	ENV.call("pause_co_op_menu_nav_up")
	ENV.eq(ENV.LIST:get_selection(), 1, "nav_up clamps at top row")
	-- mouse hover over stability row (List button index = current row index)
	local stab_index = find_row_index(11)
	ENV.button_targets[701] = stab_index
	ENV.call("pause_co_op_menu_mouse_move", 0, 701)
	ENV.eq(ENV.LIST:get_selection(), stab_index, "mouse hover selects row")
	ENV.eq(ENV.LIST:get_id(), 11, "hovered row is stability")
	ENV.eq(#ENV.HINTBAR.hints, 3, "hover cfg row refreshes hints")
	ENV.truthy(tip_visible(), "hover cfg row shows tooltip")
	ENV.contains(tip_text(), "Stability patches", "hover cfg row refreshes tooltip")
	ENV.eq(ENV.HINTBAR.highlight, 0, "mouse move clears hint bar highlight")
	-- mouse click on a cfg toggle row only stages the value (native Display
	-- staging): no ini write and no list redraw until F2 / Apply
	local sets_before_mouse = #H.cfg_sets
	local draws_before_mouse = #H.draws
	ENV.call("pause_co_op_menu_mouse_click", 0, 701)
	ENV.eq(#H.cfg_sets, sets_before_mouse, "mouse click stages stability without writing")
	ENV.eq(CFG.stability, "1", "saved stability unchanged by mouse staging")
	ENV.eq(S.coop_pending.stability, "0", "mouse click stages stability OFF")
	ENV.eq(S.coop_dirty, true, "mouse click marks screen dirty")
	ENV.eq(ENV.LIST:get_selection(), stab_index, "mouse toggle keeps selection index")
	ENV.eq(ENV.LIST:get_id(), 11, "mouse toggle keeps selected row id")
	ENV.eq(#H.draws, draws_before_mouse, "mouse staging does not redraw the list")
	ENV.truthy(tip_visible(), "tooltip stays visible after mouse staging")
	ENV.contains(tip_text(), "Stability patches", "tooltip stays on stability after mouse staging")
	-- mouse click on left arrow stages back on (unchanged from saved)
	ENV.arrow_targets[702] = "left"
	ENV.call("pause_co_op_menu_mouse_click", 0, 702)
	ENV.eq(S.coop_pending.stability, "1", "left arrow stages stability back ON")
	ENV.eq(CFG.stability, "1", "saved stability still unchanged")
	ENV.eq(#H.cfg_sets, sets_before_mouse, "mouse staging still writes nothing")
	-- mouse click on hint bar 3 (Apply) applies staged values; value equals
	-- the saved one so no write is needed and dirty clears
	ENV.hint_targets[705] = 3
	ENV.call("pause_co_op_menu_mouse_click", 0, 705)
	ENV.eq(S.coop_dirty, false, "mouse Apply hint clears dirty")
	ENV.eq(S.coop_pending, nil, "mouse Apply hint clears pending")
	ENV.eq(#H.cfg_sets, sets_before_mouse, "mouse Apply hint skips unchanged staged value")
	-- mouse scroll: only matching scroll-region handle scrolls and rebinds mouse
	local scrolls_before = #H.list_scrolls
	ENV.call("pause_co_op_menu_mouse_scroll", 0, 9999, 0, 0, 2)
	ENV.eq(#H.list_scrolls, scrolls_before, "scroll ignores other handles")
	ENV.call("pause_co_op_menu_mouse_scroll", 0, ENV.LIST.clip_h, 0, 0, 0)
	ENV.eq(#H.list_scrolls, scrolls_before, "scroll ignores zero lines")
	ENV.call("pause_co_op_menu_mouse_scroll", 0, ENV.LIST.clip_h, 0, 0, 2)
	ENV.eq(#H.list_scrolls, scrolls_before + 1, "scroll on list clip handle")
	ENV.eq(H.list_scrolls[#H.list_scrolls].scroll_lines, -2, "scroll lines inverted for list")
	ENV.eq(#H.list_mouse_updates, 1, "scroll updates list mouse inputs")
	ENV.eq(H.list_mouse_updates[#H.list_mouse_updates].prefix, "pause_co_op_menu", "scroll mouse prefix")
	-- scrollbar drag + release: only matching tab handle drives the list
	local drags_before = #H.scrollbar_drags
	ENV.call("pause_co_op_menu_mouse_drag", 0, 12345, 0, 100)
	ENV.eq(#H.scrollbar_drags, drags_before, "drag ignores other handles")
	ENV.LIST.num_buttons = 14
	ENV.LIST.max_buttons = 10
	ENV.LIST.visible_start_idx = 3
	ENV.scrollbar_drag_result = 4
	ENV.call("pause_co_op_menu_mouse_drag", 0, ENV.LIST.scrollbar.tab_grp.handle, 0, 100)
	ENV.eq(#H.scrollbar_drags, drags_before + 1, "drag on scrollbar handle")
	ENV.eq(H.scrollbar_drags[#H.scrollbar_drags].mouse_y, 100, "drag receives mouse y")
	ENV.eq(H.scrollbar_drags[#H.scrollbar_drags].max_range, 5, "drag max range num_buttons-(max-1)")
	ENV.eq(H.list_scrolls[#H.list_scrolls].new_start_index, 4, "drag scrolls list to new start index")
	local rel_before = #H.scrollbar_releases
	ENV.call("pause_co_op_menu_mouse_drag_release", 0, 12345, 0, 100)
	ENV.eq(#H.scrollbar_releases, rel_before, "drag release ignores other handles")
	local lmu_before = #H.list_mouse_updates
	ENV.call("pause_co_op_menu_mouse_drag_release", 0, ENV.LIST.scrollbar.tab_grp.handle, 0, 100)
	ENV.eq(#H.scrollbar_releases, rel_before + 1, "drag release snaps scrollbar")
	ENV.eq(H.scrollbar_releases[#H.scrollbar_releases].start_index, 4, "release uses current visible start index")
	ENV.eq(H.scrollbar_releases[#H.scrollbar_releases].max_range, 5, "release max range")
	ENV.eq(#H.list_mouse_updates, lmu_before + 1, "release updates mouse inputs")
	-- mouse click on hint bar X opens restore-defaults confirmation and leaves
	-- the native tooltip visible behind the dialog
	ENV.hint_targets[703] = 2
	ENV.call("pause_co_op_menu_mouse_click", 0, 703)
	local dlg = last_dialog()
	ENV.truthy(dlg ~= nil, "X hint click opens dialog")
	ENV.eq(dlg.title, "OPTIONS_MENU_DEFAULTS_TITLE", "confirmation title")
	ENV.eq(dlg.body, "OPTIONS_MENU_DEFAULTS_DESC", "confirmation body")
	ENV.eq(dlg.cb, "pause_co_op_menu_revert", "confirmation callback")
	ENV.truthy(tip_visible(), "native tooltip stays visible behind X dialog")
	ENV.contains(tip_text(), "Stability patches", "tooltip text unchanged behind X dialog")
	-- mouse click on hint bar B goes back through native button_b cleanup
	local tip_h = tip_handle()
	ENV.hint_targets[704] = 1
	ENV.call("pause_co_op_menu_mouse_click", 0, 704)
	ENV.truthy(ENV.has_transition("pop", 1), "B hint click pops pause menu")
	ENV.truthy(ENV.is_destroyed(tip_h), "button_b destroys pause tooltip")
	ENV.eq(S.coop_tip_h, -1, "tooltip handle reset on button_b")
	ENV.eq(S.coop_menu_open, false, "coop_menu_open cleared on button_b")
	ENV.eq(ENV.coop_info(), "", "button_b cleanup resets legacy overlay state")
	ENV.eq(#H.coop_infos, 1, "button_b only emits the cleanup overlay reset")
	ENV.eq(#H.cfg_sets, 0, "mouse staging/apply in this scenario wrote no config keys")
end

function TESTS.pause_coop_reset_defaults()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CONF.eos_available = true
	CFG.mode = "steam"
	CFG.stability = "0"
	CFG.loading = "1"
	CFG.loading_async = "1"
	CFG.diagnostics = "1"
	CFG.verbose = "1"
	CFG.language = "uk"
	ENV.call("pause_co_op_menu_init")
	local S = ENV.getg("Sr4_state")
	local function row(id)
		return ENV.LIST.drawn[find_row_index(id)]
	end
	ENV.eq(row(10).label, "МЕРЕЖЕВИЙ РЕЖИМ", "uk labels on init")
	-- X on non-setting row is ignored
	ENV.LIST:set_selection(1)
	ENV.call("pause_co_op_menu_button_x")
	ENV.eq(#H.dialogs, 0, "X ignored on non-setting row")
	-- X on setting row opens the native restore-defaults confirmation
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("pause_co_op_menu_button_x")
	ENV.eq(#H.dialogs, 1, "X opens confirmation dialog")
	ENV.eq(last_dialog().title, "OPTIONS_MENU_DEFAULTS_TITLE", "confirmation title")
	ENV.eq(last_dialog().body, "OPTIONS_MENU_DEFAULTS_DESC", "confirmation body")
	ENV.eq(last_dialog().cb, "pause_co_op_menu_revert", "confirmation callback")
	ENV.eq(last_dialog().confirmation, true, "confirmation dialog flag")
	-- cancel (result 1) keeps all values and leaves no staging
	ENV.call("pause_co_op_menu_revert", 1, 1)
	ENV.eq(#H.cfg_sets, 0, "cancel does not save anything")
	ENV.eq(CFG.mode, "steam", "cancel keeps mode")
	ENV.eq(CFG.language, "uk", "cancel keeps language")
	ENV.eq(S.coop_dirty, false, "cancel leaves screen clean")
	ENV.eq(S.coop_pending, nil, "cancel leaves no pending table")
	-- confirm (result 0) stages defaults only (native options_display_revert):
	-- writes nothing until F2 Apply / dialog Apply
	ENV.call("pause_co_op_menu_revert", 0, 1)
	ENV.eq(#H.cfg_sets, 0, "confirm stages defaults without writing")
	ENV.eq(CFG.mode, "steam", "confirm keeps saved mode until Apply")
	ENV.eq(CFG.stability, "0", "confirm keeps saved stability until Apply")
	ENV.eq(CFG.loading, "1", "confirm keeps saved loading until Apply")
	ENV.eq(S.coop_dirty, true, "confirm marks dirty")
	ENV.eq(S.coop_pending_defaults, true, "confirm marks staged values as defaults")
	local p = S.coop_pending
	ENV.truthy(p ~= nil, "confirm creates pending table")
	ENV.eq(p.mode, "auto", "pending mode default")
	ENV.eq(p.stability, "1", "pending stability default")
	ENV.eq(p.loading, "0", "pending loading default")
	ENV.eq(p.loading_async, "0", "pending async loading default")
	ENV.eq(p.diagnostics, "0", "pending diagnostics default")
	ENV.eq(p.verbose, "0", "pending verbose default")
	ENV.eq(ENV.LIST:get_id(), 11, "staged reset keeps selected setting row")
	ENV.eq(row(10).label, "МЕРЕЖЕВИЙ РЕЖИМ", "labels follow language after staged reset")
	ENV.eq(row(10).current_value, 1, "mode row shows staged auto")
	ENV.eq(row(11).current_value, 2, "stability row shows staged ON")
	ENV.eq(row(12).current_value, 1, "loading row shows staged OFF")
	ENV.eq(row(13).current_value, 1, "async row shows staged OFF")
	ENV.eq(row(14).current_value, 1, "diagnostics row shows staged OFF")
	ENV.eq(row(15).current_value, 1, "verbose row shows staged OFF")
	ENV.eq(ENV.HINTBAR.visible, true, "hint bar visible after staged reset")
	ENV.eq(tip_text(), "Стабільність: збої, розриви, завантаження.", "tooltip kept on stability row after staged reset")
	-- F2 applies every staged default (all six differ from saved values)
	ENV.call("pause_co_op_menu_apply")
	ENV.eq(#H.cfg_sets, 6, "apply writes all six staged defaults")
	local keys = {}
	for i = 1, 6 do
		local s = H.cfg_sets[i]
		keys[#keys + 1] = s.key .. "=" .. s.value
	end
	ENV.eq(table.concat(keys, ","), "mode=auto,stability=1,loading=0,loading_async=0,diagnostics=0,verbose=0", "reset apply writes all co-op defaults")
	ENV.eq(CFG.mode, "auto", "mode reset")
	ENV.eq(CFG.stability, "1", "stability reset")
	ENV.eq(CFG.loading, "0", "loading reset")
	ENV.eq(CFG.loading_async, "0", "loading_async reset")
	ENV.eq(CFG.diagnostics, "0", "diagnostics reset")
	ENV.eq(CFG.verbose, "0", "verbose reset")
	ENV.eq(CFG.language, "uk", "co-op reset does not touch language (owned by Settings)")
	ENV.eq(S.coop_dirty, false, "apply clears dirty after reset")
	ENV.eq(S.coop_pending, nil, "apply clears pending after reset")
	ENV.eq(S.coop_pending_defaults, false, "apply clears defaults flag after reset")
	ENV.eq(ENV.LIST:get_id(), 11, "reset keeps selected setting row")
	ENV.eq(ENV.LIST.drawn[find_row_index(10)].label, "МЕРЕЖЕВИЙ РЕЖИМ", "labels follow language after reset")
	ENV.eq(row(11).current_value, 2, "stability row back ON")
	ENV.eq(row(12).current_value, 1, "loading row back OFF")
	-- failure on staged defaults: only keys differing from saved are written
	local sets_before_fail = #H.cfg_sets
	CFG.loading = "1"
	ENV.call("pause_co_op_menu_gained_focus")
	ENV.eq(row(12).current_value, 2, "focus rebuild reflects manually saved loading ON")
	ENV.eq(S.coop_dirty, false, "focus rebuild has no pending edits")
	CONF.cfg_save_ok = false
	ENV.LIST:set_selection(find_row_index(12))
	ENV.call("pause_co_op_menu_button_x")
	ENV.eq(last_dialog().cb, "pause_co_op_menu_revert", "confirmation opens for reset failure test")
	ENV.call("pause_co_op_menu_revert", 0, 1)
	ENV.eq(#H.cfg_sets, sets_before_fail, "staging defaults still writes nothing")
	ENV.eq(S.coop_pending.loading, "0", "staged default loading OFF")
	ENV.call("pause_co_op_menu_apply")
	ENV.eq(#H.cfg_sets, sets_before_fail + 1, "failed reset apply attempts only the changed key")
	ENV.eq(H.cfg_sets[#H.cfg_sets].key, "loading", "failed key is loading")
	ENV.eq(H.cfg_sets[#H.cfg_sets].value, "0", "failed value is default OFF")
	ENV.eq(last_dialog().title, "MENU_TITLE_WARNING", "reset save failure warning")
	ENV.contains(last_dialog().body, "типові налаштування SR4 Fix", "reset failure keeps defaults wording (uk)")
	ENV.contains(last_dialog().body, "sr4fix.ini", "reset failure mentions ini")
	ENV.eq(S.coop_dirty, false, "failed reset apply clears dirty")
	ENV.eq(S.coop_pending, nil, "failed reset apply clears pending")
	CONF.cfg_save_ok = true
	-- non-PC: X does nothing
	CONF.platform = "PS3"
	local nd = #H.dialogs
	ENV.call("pause_co_op_menu_button_x")
	ENV.eq(#H.dialogs, nd, "non-PC X ignored")
end

function TESTS.pause_coop_live_mode_guards()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CONF.eos_available = true
	CONF.coop_active = true
	CFG.mode = "steam"
	CFG.stability = "1"
	CFG.loading = "0"
	CFG.loading_async = "0"
	CFG.diagnostics = "0"
	CFG.verbose = "0"
	CFG.language = "auto"
	CONF.cfg_save_ok = true
	CONF.mode_switch_status = 0
	ENV.call("pause_co_op_menu_init")
	local S = ENV.getg("Sr4_state")
	local function row(id)
		return ENV.LIST.drawn[find_row_index(id)]
	end
	-- Active co-op session: changing mode is blocked before any cfg_set (at staging)
	local before = #H.cfg_sets
	ENV.LIST:set_selection(find_row_index(10))
	ENV.call("pause_co_op_menu_nav_right")
	ENV.eq(#H.cfg_sets, before, "mode change blocked during active co-op (no cfg_set)")
	ENV.eq(CFG.mode, "steam", "mode value kept during active co-op")
	ENV.eq(row(10).current_value, 2, "mode row snapped back to saved value")
	ENV.eq(S.coop_dirty, false, "blocked mode change does not dirty screen")
	ENV.eq(S.coop_pending, nil, "blocked mode change leaves no pending mode")
	ENV.eq(ENV.LIST:get_id(), 10, "selection kept on mode row after blocked toggle")
	ENV.eq(last_dialog().title, "MENU_TITLE_WARNING", "blocked mode change warning")
	ENV.contains(last_dialog().body, "co-op session", "blocked mode warning explains co-op session")
	ENV.eq(last_dialog().args[3], "Sr4_coop_dialog_closed", "blocked mode dialog callback")
	-- Left on the mode row is blocked the same way
	ENV.call("pause_co_op_menu_nav_left")
	ENV.eq(#H.cfg_sets, before, "left on mode row also blocked")
	ENV.eq(S.coop_pending, nil, "blocked left leaves no pending mode")
	-- Other settings stage during active co-op and apply with F2 without touching mode
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("pause_co_op_menu_nav_left")
	ENV.eq(#H.cfg_sets, before, "stability stages in co-op without immediate write")
	ENV.eq(S.coop_pending.stability, "0", "stability staged off in co-op")
	ENV.eq(CFG.stability, "1", "saved stability kept until apply")
	ENV.call("pause_co_op_menu_apply")
	ENV.eq(#H.cfg_sets, before + 1, "stability applies with F2 in co-op")
	ENV.eq(H.cfg_sets[#H.cfg_sets].key, "stability", "applied key stability")
	ENV.eq(H.cfg_sets[#H.cfg_sets].value, "0", "stability toggled off in co-op")
	ENV.eq(CFG.stability, "0", "saved stability now off")
	ENV.eq(S.coop_dirty, false, "stability apply clears dirty")
	-- Reset defaults is blocked while mode ~= auto during an active co-op session
	before = #H.cfg_sets
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("pause_co_op_menu_button_x")
	ENV.eq(last_dialog().cb, "pause_co_op_menu_revert", "reset confirmation opens")
	ENV.call("pause_co_op_menu_revert", 0, 1)
	ENV.eq(#H.cfg_sets, before, "reset defaults blocked during active co-op (mode change)")
	ENV.eq(CFG.mode, "steam", "reset blocked keeps mode")
	ENV.eq(CFG.stability, "0", "reset blocked keeps other saved values")
	ENV.eq(S.coop_dirty, false, "blocked reset leaves no pending edits")
	ENV.eq(S.coop_pending, nil, "blocked reset leaves no pending table")
	ENV.eq(last_dialog().title, "MENU_TITLE_WARNING", "reset blocked warning title")
	ENV.contains(last_dialog().body, "co-op session", "reset blocked warning explains co-op session")
	-- Reset defaults is allowed in co-op when mode is already auto: confirm
	-- stages defaults, F2 writes only changed keys
	CFG.mode = "auto"
	CFG.loading = "1"
	ENV.call("pause_co_op_menu_init")
	before = #H.cfg_sets
	ENV.LIST:set_selection(find_row_index(12))
	ENV.call("pause_co_op_menu_button_x")
	ENV.call("pause_co_op_menu_revert", 0, 1)
	ENV.eq(#H.cfg_sets, before, "reset staging allowed in co-op when mode already auto")
	ENV.eq(S.coop_pending.loading, "0", "loading default staged in co-op")
	ENV.eq(CFG.loading, "1", "saved loading unchanged before apply")
	ENV.call("pause_co_op_menu_apply")
	ENV.eq(#H.cfg_sets, before + 2, "co-op reset apply writes only changed default keys")
	ENV.eq(CFG.loading, "0", "reset loading back OFF")
	ENV.eq(CFG.stability, "1", "reset stability back ON")
	ENV.eq(S.coop_dirty, false, "reset apply clears dirty")
	-- Mode staged outside co-op, then co-op becomes active before F2: mode is
	-- blocked at apply while other staged keys still apply
	CONF.coop_active = false
	CFG.mode = "auto"
	CFG.stability = "1"
	CFG.loading = "0"
	CFG.loading_async = "0"
	CFG.diagnostics = "0"
	CFG.verbose = "0"
	ENV.call("pause_co_op_menu_init")
	before = #H.cfg_sets
	ENV.LIST:set_selection(find_row_index(10))
	ENV.call("pause_co_op_menu_nav_right")
	ENV.LIST:set_selection(find_row_index(12))
	ENV.call("pause_co_op_menu_nav_right")
	ENV.eq(#H.cfg_sets, before, "mode + loading staged outside co-op")
	ENV.eq(S.coop_pending.mode, "steam", "mode steam staged")
	ENV.eq(S.coop_pending.loading, "1", "loading 1 staged")
	CONF.coop_active = true
	ENV.call("pause_co_op_menu_apply")
	ENV.eq(#H.cfg_sets, before + 1, "apply during co-op skips blocked mode, writes loading")
	ENV.eq(H.cfg_sets[#H.cfg_sets].key, "loading", "only non-mode staged key written")
	ENV.eq(CFG.mode, "auto", "mode kept auto (blocked at apply)")
	ENV.eq(CFG.loading, "1", "non-mode staged key still applied during co-op")
	ENV.eq(last_dialog().title, "MENU_TITLE_WARNING", "apply blocked mode warning title")
	ENV.eq(last_dialog().args[3], "Sr4_coop_dialog_closed", "blocked apply warning callback")
	ENV.contains(last_dialog().body, "co-op session", "blocked apply warning explains co-op session")
	ENV.eq(S.coop_dirty, false, "apply clears dirty after blocked mode")
	ENV.eq(S.coop_pending, nil, "apply clears pending after blocked mode")
	ENV.eq(row(10).current_value, 1, "mode row rebuilt saved auto")
	ENV.eq(row(12).current_value, 2, "loading row rebuilt applied ON")
	-- Outside co-op: failed live mode switch shows the switch warning, not the save warning
	CONF.coop_active = false
	CFG.mode = "auto"
	CFG.stability = "1"
	CFG.loading = "0"
	CFG.loading_async = "0"
	CFG.diagnostics = "0"
	CFG.verbose = "0"
	ENV.call("pause_co_op_menu_init")
	before = #H.cfg_sets
	CONF.cfg_save_ok = false
	CONF.mode_switch_status = -2
	ENV.LIST:set_selection(find_row_index(10))
	ENV.call("pause_co_op_menu_nav_right")
	ENV.eq(#H.cfg_sets, before, "failed mode switch stage does not write yet")
	ENV.eq(S.coop_pending.mode, "steam", "mode steam staged before failed apply")
	ENV.call("pause_co_op_menu_apply")
	ENV.eq(#H.cfg_sets, before + 1, "mode change attempted with F2 outside co-op")
	ENV.eq(H.cfg_sets[#H.cfg_sets].key, "mode", "attempted key mode")
	ENV.eq(last_dialog().title, "MENU_TITLE_WARNING", "mode switch failure warning title")
	ENV.contains(last_dialog().body, "switch the online mode", "mode switch failure text")
	ENV.eq(string.find(last_dialog().body, "sr4fix.ini", 1, true), nil, "mode switch failure is not the generic ini warning")
	ENV.eq(row(10).current_value, 1, "failed mode switch row rebuilt to saved auto")
	ENV.eq(S.coop_dirty, false, "failed apply clears dirty")
	-- Generic save failure on a non-mode key still mentions sr4fix.ini
	CONF.mode_switch_status = 0
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("pause_co_op_menu_nav_left")
	ENV.eq(#H.cfg_sets, before + 1, "stability stage does not write")
	ENV.call("pause_co_op_menu_apply")
	ENV.eq(#H.cfg_sets, before + 2, "failed stability apply attempts one write")
	ENV.eq(last_dialog().title, "MENU_TITLE_WARNING", "non-mode save failure title")
	ENV.contains(last_dialog().body, "sr4fix.ini", "non-mode save failure mentions ini")
	-- Successful live mode switch (status 1, save ok) rebuilds the row live after F2
	CONF.cfg_save_ok = true
	CONF.mode_switch_status = 1
	ENV.LIST:set_selection(find_row_index(10))
	ENV.call("pause_co_op_menu_nav_right")
	ENV.eq(#H.cfg_sets, before + 2, "successful mode stage does not write yet")
	ENV.eq(S.coop_pending.mode, "steam", "mode steam staged")
	ENV.call("pause_co_op_menu_apply")
	ENV.eq(#H.cfg_sets, before + 3, "F2 attempts mode switch once")
	ENV.eq(CFG.mode, "steam", "mode saved to steam on live switch OK")
	ENV.eq(row(10).current_value, 2, "mode row shows steam after live switch")
	ENV.eq(S.coop_dirty, false, "dirty cleared after live switch")
	CONF.mode_switch_status = 0
end

function TESTS.pause_coop_staged_inputs_esc()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CONF.eos_available = true
	CFG.mode = "auto"
	CFG.stability = "1"
	CFG.loading = "0"
	CFG.loading_async = "0"
	CFG.diagnostics = "0"
	CFG.verbose = "0"
	CFG.language = "auto"
	ENV.call("pause_co_op_menu_init")
	local S = ENV.getg("Sr4_state")
	-- PC init registers native Display-style apply inputs: F2 scancode 60
	-- {false, 60} and gamepad_y, next to the normal menu inputs.
	local applies = {}
	for _, i in ipairs(H.inputs) do
		if i.fn == "pause_co_op_menu_apply" then applies[#applies + 1] = i end
	end
	ENV.eq(#applies, 2, "PC init registers exactly two apply inputs")
	ENV.eq(applies[1].ev, "scancode", "apply input 1 is scancode")
	ENV.eq(applies[1].pri, 50, "apply scancode priority 50")
	ENV.eq(applies[1].extra[1], false, "apply scancode repeat flag false")
	ENV.eq(applies[1].extra[2], 60, "apply scancode F2 keycode 60")
	ENV.eq(applies[2].ev, "gamepad_y", "apply input 2 is gamepad_y")
	ENV.eq(applies[2].pri, 50, "apply gamepad_y priority 50")
	ENV.truthy(ENV.find_input("pause_co_op_menu_button_a") ~= nil, "select input still registered")
	ENV.truthy(ENV.find_input("pause_co_op_menu_button_b") ~= nil, "back input still registered")
	ENV.truthy(ENV.find_input("pause_co_op_menu_button_x") ~= nil, "PC alt_select input registered")
	ENV.eq(ENV.getg("In_pause_menu"), true, "pause instance active")

	-- Clean Esc (dirty == false) leaves immediately: no dialog, List:button_b,
	-- cleanup, native slide-out active anchors and pop.
	ENV.call("pause_co_op_menu_button_b")
	ENV.eq(#H.dialogs, 0, "clean Esc opens no dialog")
	ENV.eq(H.list_button_b, 1, "clean Esc calls List:button_b once")
	ENV.eq(S.coop_active, false, "clean Esc cleans up screen")
	ENV.eq(S.coop_dirty, false, "clean Esc leaves clean state")
	ENV.eq(S.coop_pending, nil, "clean Esc leaves no pending")
	ENV.eq(S.coop_pending_defaults, false, "clean Esc leaves no defaults flag")
	ENV.eq(#H.transitions, 1, "clean Esc adds one transition")
	ENV.truthy(ENV.has_transition("pop", 1), "clean Esc pops screen")
	ENV.eq(ENV.tween_value("screen_slide_out_twn2", "start_value", 2), 140, "leave sets list slide-out active anchor 140")
	ENV.eq(ENV.tween_value("screen_slide_out_twn3", "start_value", 2), 83, "leave sets header slide-out active anchor 83")
	ENV.eq(ENV.tween_value("back_in_twn2", "start_value", 2), 267, "cleanup restored back_in list rest anchor")
	ENV.eq(ENV.tween_value("screen_slide_in_twn2", "start_value", 2), 267, "cleanup restored slide_in list rest anchor")
	ENV.eq(ENV.tween_value("screen_slide_in_twn3", "start_value", 2), 210, "cleanup restored slide_in header rest anchor")

	-- Dirty Esc opens the native Display unsaved-changes dialog.
	ENV.call("pause_co_op_menu_init")
	local sets_before = #H.cfg_sets
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("pause_co_op_menu_nav_left")
	ENV.eq(S.coop_dirty, true, "staged edit marks dirty")
	ENV.eq(S.coop_pending.stability, "0", "staged stability OFF")
	ENV.eq(#H.cfg_sets, sets_before, "staging writes nothing")
	ENV.call("pause_co_op_menu_button_b")
	ENV.eq(#H.dialogs, 1, "dirty Esc opens unsaved-changes dialog")
	local d = last_dialog()
	ENV.eq(d.title, "MENU_CHANGES_MADE_TITLE", "dialog title tag")
	ENV.eq(d.body, "MENU_CHANGES_MADE_BODY", "dialog body tag")
	ENV.truthy(d.options ~= nil, "dialog options present")
	ENV.eq(#d.options, 3, "dialog has three options")
	ENV.eq(d.options[1], "PLT_MENU_APPLY", "dialog option 1 Apply")
	ENV.eq(d.options[2], "MENU_DISCARD", "dialog option 2 Discard")
	ENV.eq(d.options[3], "CONTROL_CANCEL", "dialog option 3 Cancel")
	ENV.eq(d.cb, "pause_co_op_menu_accept_cancel", "dialog callback")
	ENV.eq(d.default_result, 2, "dialog default result Cancel (2)")
	ENV.eq(d.priority, DIALOG_PRIORITY_SYSTEM_CRITICAL, "dialog priority system critical")
	ENV.eq(d.open[7], false, "dialog arg 7 false")
	ENV.eq(d.open[9], false, "dialog arg 9 false")
	ENV.eq(d.open[10], false, "dialog arg 10 false")
	ENV.eq(d.open[12], 2, "dialog arg 12 is 2 (native Display call shape)")
	ENV.eq(H.events[#H.events].name, "dialog_open", "dialog open event recorded")
	ENV.eq(#H.cfg_sets, sets_before, "opening dialog writes nothing")
	ENV.eq(S.coop_active, true, "dialog leaves screen active")
	ENV.eq(S.coop_dirty, true, "dialog leaves dirty flag")
	ENV.eq(S.coop_pending.stability, "0", "dialog leaves staged value")
	ENV.eq(S.coop_pending_defaults, false, "manual staged edit not marked defaults")

	-- Result 2 Cancel: stay with staged changes untouched.
	ENV.call("pause_co_op_menu_accept_cancel", 2, 0)
	ENV.eq(S.coop_active, true, "Cancel stays on screen")
	ENV.eq(S.coop_dirty, true, "Cancel keeps dirty")
	ENV.eq(S.coop_pending.stability, "0", "Cancel keeps staged value")
	ENV.eq(H.list_button_b or 0, 1, "Cancel does not call List:button_b")
	ENV.eq(#H.transitions, 1, "Cancel does not add transitions")
	ENV.eq(#H.cfg_sets, sets_before, "Cancel writes nothing")

	-- Result 1 Discard: leave without writing, cleanup clears staging.
	ENV.call("pause_co_op_menu_button_b")
	ENV.eq(#H.dialogs, 2, "dirty Esc reopens dialog after Cancel")
	ENV.call("pause_co_op_menu_accept_cancel", 1, 0)
	ENV.eq(#H.cfg_sets, sets_before, "Discard writes nothing")
	ENV.eq(CFG.stability, "1", "Discard keeps saved stability")
	ENV.eq(S.coop_active, false, "Discard cleans up screen")
	ENV.eq(S.coop_dirty, false, "Discard cleanup clears dirty")
	ENV.eq(S.coop_pending, nil, "Discard cleanup clears pending")
	ENV.eq(H.list_button_b, 2, "Discard calls List:button_b once")
	ENV.eq(#H.transitions, 2, "Discard adds one transition")
	ENV.eq(H.transitions[#H.transitions][1], "pop", "Discard transition is pop")

	-- Result 0 Apply success: write staged key once, cleanup and leave.
	ENV.call("pause_co_op_menu_init")
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("pause_co_op_menu_nav_left")
	ENV.call("pause_co_op_menu_button_b")
	ENV.call("pause_co_op_menu_accept_cancel", 0, 0)
	ENV.eq(#H.cfg_sets, sets_before + 1, "dialog Apply writes staged stability once")
	ENV.eq(H.cfg_sets[#H.cfg_sets].key, "stability", "dialog Apply key stability")
	ENV.eq(H.cfg_sets[#H.cfg_sets].value, "0", "dialog Apply value OFF")
	ENV.eq(CFG.stability, "0", "dialog Apply updates saved stability")
	ENV.eq(S.coop_active, false, "dialog Apply cleans up and leaves")
	ENV.eq(S.coop_dirty, false, "dialog Apply clears dirty")
	ENV.eq(S.coop_pending, nil, "dialog Apply clears pending")
	ENV.eq(H.list_button_b, 3, "dialog Apply calls List:button_b once")
	ENV.eq(#H.transitions, 3, "dialog Apply adds one transition")
	ENV.eq(H.transitions[#H.transitions][1], "pop", "dialog Apply transition is pop")

	-- Result 0 Apply failure: write attempted, warning shown, refresh rows and
	-- stay on screen (no pop / no List:button_b).
	CFG.stability = "1"
	ENV.call("pause_co_op_menu_init")
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("pause_co_op_menu_nav_left")
	CONF.cfg_save_ok = false
	local sets_before_fail = #H.cfg_sets
	ENV.call("pause_co_op_menu_button_b")
	ENV.call("pause_co_op_menu_accept_cancel", 0, 0)
	ENV.eq(#H.cfg_sets, sets_before_fail + 1, "failed dialog Apply attempts one write")
	ENV.eq(last_dialog().title, "MENU_TITLE_WARNING", "failed dialog Apply shows warning")
	ENV.contains(last_dialog().body, "Could not save the SR4 Fix setting", "failed dialog Apply warning text")
	ENV.eq(last_dialog().args[3], "Sr4_coop_dialog_closed", "failed dialog Apply warning callback")
	ENV.eq(S.coop_active, true, "failed dialog Apply stays on screen")
	ENV.eq(S.coop_dirty, false, "failed dialog Apply clears dirty")
	ENV.eq(S.coop_pending, nil, "failed dialog Apply clears pending")
	ENV.eq(ENV.LIST.drawn[find_row_index(11)].current_value, 2, "failed dialog Apply rebuilds saved row value")
	ENV.eq(H.list_button_b, 3, "failed dialog Apply does not call List:button_b")
	ENV.eq(#H.transitions, 3, "failed dialog Apply does not pop screen")
	CONF.cfg_save_ok = true
	-- Screen remains usable: clean Esc now leaves directly without dialog.
	local dialogs_after_fail = #H.dialogs
	ENV.call("pause_co_op_menu_button_b")
	ENV.eq(#H.dialogs, dialogs_after_fail, "clean Esc after failed apply opens no dialog")
	ENV.eq(S.coop_active, false, "clean Esc after failed apply leaves")

	-- Non-PC init registers no PC-only X/F2/Y inputs and no settings rows.
	CONF.platform = "PS3"
	pause_reset_widgets()
	ENV.clear_events()
	ENV.call("pause_co_op_menu_init")
	ENV.eq(ENV.find_input("pause_co_op_menu_apply"), nil, "non-PC registers no apply input")
	ENV.eq(ENV.find_input("pause_co_op_menu_button_x"), nil, "non-PC registers no alt_select input")
	ENV.eq(find_row_index(10), nil, "non-PC build has no co-op settings rows")
	ENV.eq(#H.inputs, 6, "non-PC init registers only the six native inputs")
end

function TESTS.pause_coop_staged_preservation()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CONF.eos_available = true
	CFG.mode = "auto"
	CFG.stability = "1"
	CFG.loading = "0"
	CFG.loading_async = "0"
	CFG.diagnostics = "0"
	CFG.verbose = "0"
	CFG.language = "auto"
	ENV.call("pause_co_op_menu_init")
	local S = ENV.getg("Sr4_state")
	local function row(id)
		return ENV.LIST.drawn[find_row_index(id)]
	end
	-- Stage two values.
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("pause_co_op_menu_nav_left")
	ENV.LIST:set_selection(find_row_index(12))
	ENV.call("pause_co_op_menu_nav_right")
	ENV.eq(S.coop_dirty, true, "staged edits mark dirty")
	ENV.eq(S.coop_pending.stability, "0", "staged stability OFF")
	ENV.eq(S.coop_pending.loading, "1", "staged loading ON")
	ENV.eq(#H.cfg_sets, 0, "staging writes nothing")
	-- gained_focus rebuild keeps staged values and dirty flag.
	ENV.call("pause_co_op_menu_gained_focus")
	ENV.eq(S.coop_dirty, true, "gained_focus keeps dirty")
	ENV.eq(S.coop_pending_defaults, false, "gained_focus keeps non-defaults source")
	ENV.eq(S.coop_pending.stability, "0", "gained_focus keeps staged stability")
	ENV.eq(S.coop_pending.loading, "1", "gained_focus keeps staged loading")
	ENV.eq(#H.cfg_sets, 0, "gained_focus writes nothing")
	ENV.eq(row(11).current_value, 1, "gained_focus row shows staged stability OFF")
	ENV.eq(row(12).current_value, 2, "gained_focus row shows staged loading ON")

	-- Live language refresh rebuild keeps staged values, selection and labels.
	ENV.LIST:set_selection(find_row_index(11))
	local sel_before = ENV.LIST:get_selection()
	ENV.clear_events()
	CFG.language = "uk"
	ENV.call("Sr4_coop_loc_refresh")
	ENV.eq(S.coop_dirty, true, "loc_refresh keeps dirty")
	ENV.eq(S.coop_pending.stability, "0", "loc_refresh keeps staged stability")
	ENV.eq(S.coop_pending.loading, "1", "loc_refresh keeps staged loading")
	ENV.eq(#H.cfg_sets, 0, "loc_refresh writes nothing")
	ENV.eq(ENV.LIST:get_selection(), sel_before, "loc_refresh preserves selection index")
	ENV.eq(ENV.LIST:get_id(), 11, "loc_refresh keeps stability row selected")
	ENV.eq(row(11).label, "ПАТЧІ СТАБІЛЬНОСТІ", "loc_refresh rebuilds UK labels")
	ENV.eq(row(11).current_value, 1, "loc_refresh row shows staged stability OFF")
	ENV.eq(row(12).label, "ПАТЧІ ЗАВАНТАЖЕННЯ", "loc_refresh rebuilds UK loading label")
	ENV.eq(row(12).current_value, 2, "loc_refresh row shows staged loading ON")
	ENV.contains(tip_text(), "Стабільність", "loc_refresh tooltip uses UK description")
	ENV.eq(#ENV.HINTBAR.hints, 3, "loc_refresh restores staged-row hints")
	ENV.eq(ENV.HINTBAR.hints[3][2], "PLT_MENU_APPLY", "loc_refresh keeps Apply hint")

	-- Kick rebuild keeps staged values and dirty flag.
	ENV.LIST:set_selection(find_row_index(12))
	local draws_before_kick = #H.draws
	ENV.call("pause_co_op_kick_complete", true)
	ENV.eq(#H.draws, draws_before_kick + 1, "kick rebuild redraws once")
	ENV.eq(S.coop_dirty, true, "kick rebuild keeps dirty")
	ENV.eq(S.coop_pending.stability, "0", "kick rebuild keeps staged stability")
	ENV.eq(S.coop_pending.loading, "1", "kick rebuild keeps staged loading")
	ENV.eq(#H.cfg_sets, 0, "kick rebuild writes nothing")
	ENV.eq(row(11).current_value, 1, "kick rebuild row shows staged stability OFF")
	ENV.eq(row(12).current_value, 2, "kick rebuild row shows staged loading ON")

	-- F2 apply writes only the two staged keys in canonical order.
	ENV.call("pause_co_op_menu_apply")
	ENV.eq(#H.cfg_sets, 2, "F2 apply writes only staged keys")
	ENV.eq(H.cfg_sets[1].key, "stability", "apply key 1 stability")
	ENV.eq(H.cfg_sets[1].value, "0", "apply value 1 stability OFF")
	ENV.eq(H.cfg_sets[2].key, "loading", "apply key 2 loading")
	ENV.eq(H.cfg_sets[2].value, "1", "apply value 2 loading ON")
	ENV.eq(CFG.stability, "0", "saved stability updated")
	ENV.eq(CFG.loading, "1", "saved loading updated")
	ENV.eq(S.coop_dirty, false, "apply clears dirty")
	ENV.eq(S.coop_pending, nil, "apply clears pending")
	ENV.eq(S.coop_pending_defaults, false, "apply clears defaults flag")
	ENV.eq(row(11).current_value, 1, "applied row stability OFF")
	ENV.eq(row(12).current_value, 2, "applied row loading ON")
	ENV.eq(row(11).label, "ПАТЧІ СТАБІЛЬНОСТІ", "applied rows keep UK labels")

	-- cleanup resets staged defaults too.
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("pause_co_op_menu_button_x")
	ENV.call("pause_co_op_menu_revert", 0, 1)
	ENV.eq(S.coop_dirty, true, "staged defaults mark dirty")
	ENV.eq(S.coop_pending_defaults, true, "staged defaults mark defaults flag")
	ENV.eq(S.coop_pending.stability, "1", "staged defaults stability ON")
	ENV.call("pause_co_op_menu_cleanup")
	ENV.eq(S.coop_active, false, "cleanup clears active")
	ENV.eq(S.coop_dirty, false, "cleanup clears dirty")
	ENV.eq(S.coop_pending, nil, "cleanup clears pending")
	ENV.eq(S.coop_pending_defaults, false, "cleanup clears defaults flag")

	-- re-init resets dirty/pending and rebuilds rows from saved values.
	ENV.call("pause_co_op_menu_init")
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("pause_co_op_menu_nav_right")
	ENV.eq(S.coop_dirty, true, "staged edit before re-init")
	ENV.eq(S.coop_pending.stability, "1", "staged stability ON before re-init")
	local sets_before_reinit = #H.cfg_sets
	ENV.call("pause_co_op_menu_init")
	ENV.eq(S.coop_dirty, false, "re-init resets dirty")
	ENV.eq(S.coop_pending, nil, "re-init resets pending")
	ENV.eq(S.coop_pending_defaults, false, "re-init resets defaults flag")
	ENV.eq(#H.cfg_sets, sets_before_reinit, "re-init writes nothing")
	ENV.eq(row(11).current_value, 1, "re-init row shows saved stability OFF")

	-- Mouse hint 3 runs the same apply path for a changed staged value.
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("pause_co_op_menu_nav_right")
	ENV.eq(S.coop_pending.stability, "1", "staged stability ON for mouse apply")
	ENV.eq(#H.cfg_sets, sets_before_reinit, "staging before mouse apply writes nothing")
	ENV.hint_targets[777] = 3
	ENV.call("pause_co_op_menu_mouse_click", 0, 777)
	ENV.eq(#H.cfg_sets, sets_before_reinit + 1, "mouse hint 3 applies staged stability once")
	ENV.eq(H.cfg_sets[#H.cfg_sets].key, "stability", "mouse apply key stability")
	ENV.eq(H.cfg_sets[#H.cfg_sets].value, "1", "mouse apply value ON")
	ENV.eq(CFG.stability, "1", "mouse apply updates saved stability")
	ENV.eq(S.coop_dirty, false, "mouse apply clears dirty")
	ENV.eq(S.coop_pending, nil, "mouse apply clears pending")
	ENV.eq(row(11).current_value, 2, "mouse apply rebuilds row ON")
end

function TESTS.pause_coop_invite_transitions()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CONF.eos_available = true
	FRIENDS = standard_friends()
	ENV.call("pause_co_op_menu_init")
	local S = ENV.getg("Sr4_state")
	ENV.eq(S.coop_menu_open, true, "pause coop open flag")
	assert_active_tweens(140, 83, "coop init active")
	local tip_h = tip_handle()
	ENV.truthy(tip_h ~= nil, "pause tooltip created on init")
	-- show description on a cfg row, then move selection to the invite row
	-- without a navigation refresh so stale tooltip visibility is tested too
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("pause_co_op_menu_nav_down")
	ENV.eq(ENV.LIST:get_id(), 12, "cfg loading row selected")
	ENV.truthy(tip_visible(), "cfg row tooltip visible before push")
	ENV.LIST:set_selection(find_row_index(1))
	ENV.setg("Coop_connect_operation", ENV.getg("COOP_ONLINE_JOIN_LIST"))
	ENV.call("pause_co_op_menu_button_a")
	ENV.eq(S.invite_channel, "", "combined invite row clears invite channel override")
	ENV.eq(S.coop_last_sel, find_row_index(1), "coop_last_sel remembered on push")
	-- push animation: back_out_twn3 (list) / back_out_twn2 (header) at active 140/83
	assert_back_out_tweens(140, 83, "push invite")
	ENV.eq(tip_visible(), false, "push invite hides pause tooltip")
	ENV.truthy(ENV.has_transition("push", "pause_invite_friends"), "invite screen pushed")
	-- invite screen init + back: invite uses compact 151/64, slides back to active 140/83 underneath
	ENV.call("pause_invite_friends_init")
	ENV.eq(ENV.HEADER.text, "COOP_MENU_INVITE", "combined invite header native tag")
	assert_active_tweens(151, 64, "invite init compact")
	ENV.call("pause_invite_friends_button_b")
	assert_tween_slot("screen_slide_out_twn2", 100, 151, "invite button_b slide_out list")
	assert_tween_slot("screen_slide_out_twn3", 130, 64, "invite button_b slide_out header")
	assert_tween_slot("screen_slide_in_twn2", 100, 140, "invite button_b slide_in list active")
	assert_tween_slot("screen_slide_in_twn3", 130, 83, "invite button_b slide_in header active")
	ENV.truthy(ENV.has_transition("pop", 1), "invite button_b pops 1")
	-- invite exited with pause co-op open underneath: all 8 slots back to active 140/83
	ENV.call("pause_invite_friends_exited")
	assert_active_tweens(140, 83, "invite exited coop open")
	assert_back_out_tweens(140, 83, "invite exited coop open")
	-- invite exited with native parent (coop_menu_open false): native rest 267/210
	S.coop_menu_open = false
	ENV.call("pause_invite_friends_exited")
	assert_rest_tweens("invite exited native parent")
	-- gained_focus (after popping invite): re-apply active layout, rebuild rows,
	-- restore style/screen-data order, selection, tooltip, hints and mouse
	S.coop_menu_open = true
	local stab_pos = find_row_index(11)
	ENV.eq(stab_pos, 6, "stability row position in EOS pause list")
	S.coop_last_sel = stab_pos
	ENV.LIST:set_selection(1)
	local draws_before = #H.draws
	local madds_before = #H.mouse_adds
	local mcall_before = #H.menu_calls
	ENV.call("pause_co_op_menu_gained_focus")
	ENV.eq(ENV.LIST:get_selection(), stab_pos, "gained_focus restores saved selection")
	ENV.eq(ENV.LIST:get_id(), 11, "restored row is stability")
	ENV.eq(#H.draws, draws_before + 1, "gained_focus redraws list once")
	ENV.eq(H.draws[#H.draws].max_buttons, 10, "gained_focus redraws max 10")
	ENV.eq(H.draws[#H.draws].animate_list, nil, "gained_focus draw_items has no animate arg")
	ENV.eq(H.list_props[#H.list_props].args[7], true, "gained_focus set_properties include scrollbar width")
	assert_active_tweens(140, 83, "gained_focus active")
	ENV.eq(ENV.HEADER.crumb, nil, "gained_focus never writes header crumb")
	ENV.eq(#H.crumbs, 0, "gained_focus leaves crumbs untouched")
	ENV.eq(#H.menu_calls, mcall_before + 2, "gained_focus stores style + screen data")
	ENV.eq(H.menu_calls[mcall_before + 1], "list_style", "gained_focus set_list_style before screen data")
	ENV.eq(H.menu_calls[mcall_before + 2], "screen_data", "gained_focus set_screen_data after style")
	ENV.eq(#ENV.created_objects, 1, "gained_focus reuses existing tooltip object")
	ENV.eq(S.coop_tip_h, tip_h, "tooltip handle kept across invite roundtrip")
	ENV.truthy(tip_visible(), "gained_focus shows tooltip for restored cfg row")
	ENV.contains(tip_text(), "Stability patches", "gained_focus refreshes tooltip text")
	ENV.eq(#ENV.HINTBAR.hints, 3, "gained_focus refreshes hints (B+X+Apply)")
	ENV.eq(ENV.HINTBAR.hints[2][1], CTRL_BUTTON_X, "gained_focus X hint")
	ENV.eq(ENV.HINTBAR.hints[3][1], CTRL_BUTTON_Y, "gained_focus Y apply hint")
	ENV.eq(ENV.HINTBAR.hints[3][2], "PLT_MENU_APPLY", "gained_focus apply hint tag")
	ENV.eq(ENV.HINTBAR.hints[3][3], "F2", "gained_focus apply hint key F2")
	ENV.truthy(#H.mouse_adds > madds_before, "gained_focus rebinds mouse inputs")
	-- stale saved selection clamps to last row
	S.coop_last_sel = 99
	ENV.call("pause_co_op_menu_gained_focus")
	ENV.eq(ENV.LIST:get_selection(), #ENV.LIST.drawn, "stale selection clamped")
	ENV.eq(ENV.LIST:get_id(), 15, "clamped selection lands on verbose row")
	ENV.truthy(tip_visible(), "clamped cfg row tooltip visible")
	ENV.contains(tip_text(), "Verbose log", "clamped cfg row tooltip text")
	-- cleanup restores native tween anchors, destroys tooltip, resets legacy overlay, leaves crumb
	local kt = #H.killed_threads
	local d_before = #ENV.destroyed_objects
	ENV.call("pause_co_op_menu_cleanup")
	ENV.eq(S.coop_menu_open, false, "cleanup clears coop_menu_open")
	ENV.eq(S.coop_active, false, "cleanup clears coop_active")
	ENV.truthy(#H.killed_threads > kt, "cleanup kills monitor thread")
	ENV.eq(S.coop_tip_h, -1, "cleanup resets tooltip handle")
	ENV.eq(tip_handle(), nil, "cleanup removes tooltip name mapping")
	ENV.truthy(ENV.is_destroyed(tip_h), "cleanup destroys tooltip object")
	ENV.eq(#ENV.destroyed_objects, d_before + 1, "cleanup destroys exactly one object")
	ENV.eq(ENV.coop_info(), "", "cleanup resets legacy overlay info")
	ENV.eq(#H.coop_infos, 1, "cleanup emits only legacy overlay reset")
	local rca = ENV.obj_prop("text_crumb", "anchor")
	local rcs = ENV.obj_prop("text_crumb", "scale")
	ENV.eq(rca[1], 2, "cleanup leaves crumb anchor x native")
	ENV.eq(rca[2], -43, "cleanup leaves crumb anchor y native")
	ENV.eq(rcs[1], 1.0, "cleanup leaves crumb scale x native")
	ENV.eq(rcs[2], 1.0, "cleanup leaves crumb scale y native")
	assert_rest_tweens("cleanup")
	-- cleanup is idempotent (engine may also invoke the screen cleanup hook)
	ENV.call("pause_co_op_menu_cleanup")
	ENV.eq(#ENV.destroyed_objects, d_before + 1, "second cleanup destroys nothing")
	ENV.eq(#H.killed_threads, kt + 1, "second cleanup does not kill monitor again")
end

function TESTS.pause_coop_kick_monitor()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CONF.eos_available = true
	CONF.coop_active = true
	ENV.call("pause_co_op_menu_init")
	ENV.eq(#ENV.LIST.drawn, 10, "coop active host also has 10 rows (no language row)")
	ENV.LIST:set_selection(3)
	local draws = #H.draws
	ENV.call("pause_co_op_kick_complete", true)
	ENV.eq(#H.draws, draws + 1, "kick_complete redraws list")
	ENV.eq(H.draws[#H.draws].max_buttons, 10, "kick_complete draws max 10")
	ENV.eq(H.draws[#H.draws].selection, 3, "kick_complete preserves selection")
	ENV.eq(ENV.LIST:get_selection(), 3, "list selection kept after kick_complete")
	-- monitor loop: rebuild triggered by state change, stop via delay sentinel
	CONF.coop_active = false
	ENV.LIST:set_selection(3)
	draws = #H.draws
	ENV.delay_stop = true
	local ok, err = ENV.pcall("pause_co_op_monitor_co_op_active")
	ENV.delay_stop = false
	ENV.eq(ok, false, "monitor loop stopped by sentinel")
	ENV.contains(tostring(err), "SR4_TEST_DELAY_STOP", "monitor reached delay")
	ENV.eq(#H.draws, draws + 1, "monitor rebuilt after state changed")
	ENV.eq(H.draws[#H.draws].max_buttons, 10, "monitor redraws max 10")
	ENV.eq(H.draws[#H.draws].selection, 3, "monitor keeps clamped selection")
end

function TESTS.pause_coop_main_menu_unaffected()
	-- Main-menu CO-OP OPTIONS instance (In_pause_menu=false) loaded together
	-- with the real main-menu common/top scripts (native logged_in_text slot
	-- and main_menu_coop_top_update_tooltip handler available).
	load_mainmenu_coop()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CONF.eos_available = true
	CONF.epic_available = true
	CFG.mode = "auto"
	CFG.stability = "1"
	ENV.eq(ENV.getg("In_pause_menu"), false, "main-menu instance is not pause")
	ENV.setg("Main_menu_common_doc_h", 1)
	ENV.eq(ENV.getg("Main_menu_common_doc_h"), 1, "main-menu common doc available")
	local native_handler = ENV.getg("main_menu_coop_top_update_tooltip")
	ENV.truthy(type(native_handler) == "function", "native main-menu tooltip handler loaded")
	-- simulate the main-menu top screen having installed its on_move_cursor
	ENV.LIST.on_move_cursor = native_handler
	ENV.clear_events()
	ENV.call("pause_co_op_menu_init")
	local S = ENV.getg("Sr4_state")
	ENV.eq(S.coop_menu_open, false, "main-menu coop options is not compact pause")
	ENV.eq(S.coop_tip_h, -1, "main-menu instance creates no pause tooltip")
	ENV.eq(ENV.created("tool_tip_text"), nil, "no tool_tip_text object on main-menu instance")
	ENV.eq(S.coop_active, true, "main-menu co-op screen active")
	ENV.eq(ENV.LIST.on_move_cursor, nil, "init clears shared-list on_move_cursor")
	ENV.eq(#H.tween_props, 0, "main-menu init touches no shared screen tweens")
	ENV.eq(ENV.obj_prop("header", "anchor"), nil, "main-menu header anchor untouched")
	ENV.eq(ENV.obj_prop("list", "anchor"), nil, "main-menu list anchor untouched")
	local mca = ENV.obj_prop("text_crumb", "anchor")
	ENV.eq(mca[1], 2, "main-menu crumb anchor x untouched")
	ENV.eq(mca[2], -43, "main-menu crumb anchor y untouched")
	ENV.eq(ENV.obj_prop("text_crumb", "scale")[1], 1, "main-menu crumb scale untouched")
	ENV.eq(#H.crumbs, 0, "main-menu instance leaves header crumbs untouched")
	ENV.eq(#H.draws[#H.draws].data, 9, "main-menu coop options rows (privacy, FF, disable xplay + 6 settings)")
	ENV.eq(H.draws[#H.draws].max_buttons, 10, "main-menu draw uses max 10")
	-- non-setting row hides the native bottom description slot
	ENV.eq(prop1("logged_in_text", "visible"), false, "logged_in_text hidden on non-setting row")
	ENV.eq(#H.coop_infos, 0, "no DirectWrite overlay info calls on main menu")
	-- cfg rows show native logged_in_text description + X hint
	ENV.LIST:set_selection(find_row_index(10))
	ENV.call("pause_co_op_menu_nav_down")
	ENV.eq(ENV.LIST:get_id(), 11, "main-menu nav works on settings")
	ENV.eq(#ENV.HINTBAR.hints, 3, "main-menu cfg row shows B + X + Apply")
	ENV.eq(ENV.HINTBAR.hints[2][1], CTRL_BUTTON_X, "main-menu cfg row X hint")
	ENV.eq(ENV.HINTBAR.hints[3][1], CTRL_BUTTON_Y, "main-menu cfg row Y apply hint")
	ENV.eq(ENV.HINTBAR.hints[3][2], "PLT_MENU_APPLY", "main-menu cfg row apply hint tag")
	ENV.eq(ENV.HINTBAR.hints[3][3], "F2", "main-menu cfg row apply hint key F2")
	ENV.eq(prop1("logged_in_text", "visible"), true, "logged_in_text shown on cfg row")
	ENV.eq(prop1("logged_in_text", "word_wrap"), true, "logged_in_text word_wrap enabled")
	ENV.eq(prop1("logged_in_text", "wrap_width"), 830, "logged_in_text wrap_width 830")
	ENV.eq(ENV.obj_prop("logged_in_text", "text_tag")[1], "Stability patches: crashes, disconnects, loading.",
		"main-menu cfg description written into native slot")
	ENV.eq(ENV.HEADER.crumb, nil, "main-menu cfg row never writes header crumb")
	ENV.eq(#H.crumbs, 0, "main-menu cfg row leaves crumbs untouched")
	ENV.eq(#H.coop_infos, 0, "main-menu cfg row uses native slot only")
	-- gained_focus rebuild on main menu: clears list handler, restores selection
	-- + description, keeps tweens untouched, never creates a tooltip
	local stab_pos = find_row_index(11)
	ENV.eq(stab_pos, 5, "stability row position in main-menu list")
	S.coop_last_sel = stab_pos
	ENV.LIST.on_move_cursor = function() end
	ENV.LIST:set_selection(1)
	local draws_before = #H.draws
	local tween_before = #H.tween_props
	ENV.call("pause_co_op_menu_gained_focus")
	ENV.eq(ENV.LIST.on_move_cursor, nil, "main-menu gained_focus clears on_move_cursor")
	ENV.eq(ENV.LIST:get_selection(), stab_pos, "main-menu gained_focus restores saved selection")
	ENV.eq(ENV.LIST:get_id(), 11, "restored main-menu row is stability")
	ENV.eq(#H.draws, draws_before + 1, "main-menu gained_focus redraws once")
	ENV.eq(H.draws[#H.draws].max_buttons, 10, "main-menu gained_focus max 10")
	ENV.eq(#H.tween_props, tween_before, "main-menu gained_focus touches no tweens")
	ENV.eq(ENV.created("tool_tip_text"), nil, "main-menu gained_focus creates no tooltip")
	ENV.eq(prop1("logged_in_text", "visible"), true, "main-menu gained_focus shows description")
	ENV.eq(ENV.obj_prop("logged_in_text", "text_tag")[1], "Stability patches: crashes, disconnects, loading.",
		"main-menu gained_focus refreshes native description")
	-- moving to a non-setting row hides the native description slot; moving
	-- back to a cfg row shows its localized description again
	ENV.call("pause_co_op_menu_nav_up")
	ENV.eq(ENV.LIST:get_id(), 10, "main-menu nav_up to mode row")
	ENV.eq(prop1("logged_in_text", "visible"), true, "mode cfg row shows native description")
	ENV.eq(ENV.obj_prop("logged_in_text", "text_tag")[1], "Online mode: auto, Steam or EOS.",
		"mode description written into native slot")
	ENV.call("pause_co_op_menu_nav_up")
	ENV.eq(ENV.LIST:get_id(), 7, "main-menu nav_up to non-setting disable-xplay row")
	ENV.eq(prop1("logged_in_text", "visible"), false, "non-setting row hides native description slot")
	ENV.eq(#H.coop_infos, 0, "main-menu navigation emits no overlay event")
	ENV.call("pause_co_op_menu_nav_down")
	ENV.call("pause_co_op_menu_nav_down")
	ENV.eq(ENV.LIST:get_id(), 11, "main-menu nav back to stability row")
	ENV.eq(prop1("logged_in_text", "visible"), true, "stability row shows native description again")
	ENV.eq(ENV.obj_prop("logged_in_text", "text_tag")[1], "Stability patches: crashes, disconnects, loading.",
		"stability description restored on return")
	ENV.eq(ENV.LIST.on_move_cursor, nil, "main-menu navigation does not reinstall list handler")
	ENV.eq(#H.crumbs, 0, "main-menu navigation leaves header crumbs untouched")
	-- cleanup restores and invokes the native main-menu tooltip handler
	ENV.test_handler_calls = 0
	ENV.set_dynamic_global("main_menu_coop_top.lua", "main_menu_coop_top_update_tooltip", function()
		ENV.test_handler_calls = ENV.test_handler_calls + 1
	end)
	local before = #H.tween_props
	local destroyed_before = #ENV.destroyed_objects
	ENV.call("pause_co_op_menu_cleanup")
	ENV.eq(#H.tween_props, before, "main-menu cleanup does not rewrite tweens")
	ENV.eq(#ENV.destroyed_objects, destroyed_before, "main-menu cleanup destroys no tooltip")
	ENV.eq(ENV.created("tool_tip_text"), nil, "main-menu cleanup leaves no tooltip object")
	ENV.eq(S.coop_tip_h, -1, "main-menu cleanup keeps tooltip handle -1")
	ENV.eq(S.coop_menu_open, false, "main-menu cleanup keeps coop_menu_open false")
	ENV.eq(S.coop_active, false, "main-menu cleanup clears coop_active")
	ENV.eq(prop1("logged_in_text", "visible"), false, "main-menu cleanup hides native description slot")
	ENV.eq(ENV.test_handler_calls, 1, "main-menu cleanup calls restored native tooltip handler")
	ENV.truthy(ENV.LIST.on_move_cursor ~= nil, "main-menu cleanup restores on_move_cursor handler")
	ENV.LIST.on_move_cursor()
	ENV.eq(ENV.test_handler_calls, 2, "restored on_move_cursor points at native handler")
	ENV.eq(ENV.coop_info(), "", "main-menu cleanup clears legacy overlay reset")
	ENV.eq(#H.coop_infos, 1, "main-menu flow emits only the cleanup overlay reset")
	-- idempotent second cleanup: no extra handler call, no overlay event
	ENV.call("pause_co_op_menu_cleanup")
	ENV.eq(ENV.test_handler_calls, 2, "second main-menu cleanup does not call handler again")
	ENV.eq(#H.coop_infos, 1, "second main-menu cleanup emits no extra overlay event")
end

function TESTS.localization_top_menu()
	load_frontend()
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.steam_available = true
	CONF.epic_linked = false
	CFG.language = "uk"
	top_rebuild()
	local d = ENV.LIST.drawn
	ENV.eq(#d, 3, "steam mode rows in uk")
	ENV.eq(d[1].label, "MAINMENU_ONLINE_GAME", "native online tag unchanged by Lua language")
	ENV.eq(d[2].label, "MULTI_GAMETYPE_1", "syslink tag unchanged")
	CFG.language = "auto"
	top_rebuild()
	d = ENV.LIST.drawn
	ENV.eq(d[1].label, "MAINMENU_ONLINE_GAME", "native online tag in auto")
	CFG.language = "de"
	top_rebuild()
	ENV.eq(ENV.LIST.drawn[1].label, "MAINMENU_ONLINE_GAME", "native online tag in other languages")
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CFG.language = "uk"
	top_rebuild()
	d = ENV.LIST.drawn
	ENV.eq(#d, 4, "EOS mode rows in uk")
	ENV.eq(d[1].label, "MAINMENU_ONLINE_GAME", "EOS mode native online tag")
	ENV.eq(d[2].label, "MULTI_GAMETYPE_1", "EOS mode syslink tag")
	ENV.eq(d[3].label, "MULTI_EOS_LINK_ACCOUNT", "EOS link row")
	ENV.eq(d[4].label, "COOP_OPTIONS", "EOS options row")
end

function TESTS.localization_pause_uk()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CONF.eos_available = true
	CONF.epic_available = true
	CFG.language = "uk"
	ENV.call("pause_co_op_menu_init")
	local function row(id)
		return ENV.LIST.drawn[find_row_index(id)]
	end
	ENV.eq(row(1).label, "COOP_MENU_INVITE", "uk combined invite row keeps native tag")
	ENV.eq(row(8), nil, "no separate steam invite row")
	ENV.eq(row(9), nil, "no separate epic invite row")
	ENV.eq(row(10).label, "МЕРЕЖЕВИЙ РЕЖИМ", "uk network mode row")
	ENV.eq(row(10).options[1], "АВТО", "uk mode auto display")
	ENV.eq(row(10).options[2], "STEAM", "uk mode steam display")
	ENV.eq(row(10).options[3], "EOS / EPIC", "uk mode eos display")
	ENV.eq(row(11).label, "ПАТЧІ СТАБІЛЬНОСТІ", "uk stability row")
	ENV.eq(row(11).options[1], "ВИМК.", "uk off display")
	ENV.eq(row(11).options[2], "УВІМК.", "uk on display")
	ENV.eq(row(12).label, "ПАТЧІ ЗАВАНТАЖЕННЯ", "uk loading row")
	ENV.eq(row(13).label, "АСИНХРОННЕ ЗАВАНТАЖЕННЯ", "uk async loading row")
	ENV.eq(row(14).label, "ДІАГНОСТИКА", "uk diagnostics row")
	ENV.eq(row(15).label, "ДЕТАЛЬНИЙ ЖУРНАЛ", "uk verbose row")
	ENV.eq(row(16), nil, "no language row in co-op options")
	-- descriptions in Ukrainian
	ENV.LIST:set_selection(find_row_index(10) - 1)
	ENV.call("pause_co_op_menu_nav_down")
	ENV.eq(ENV.LIST:get_id(), 10, "mode row selected")
	ENV.truthy(tip_visible(), "uk pause tooltip visible on cfg row")
	ENV.contains(tip_text(), "Мережевий режим", "uk mode description")
	ENV.eq(string.find(tip_text(), "Діє одразу", 1, true), nil, "uk mode description no longer says applies immediately")
	ENV.contains(tip_text(), "EOS", "uk mode description lists modes")
	ENV.eq(string.find(tip_text(), "[Esc]", 1, true), nil, "uk tooltip has no custom Back legend")
	ENV.eq(string.find(tip_text(), "[X]", 1, true), nil, "uk tooltip has no custom Reset legend")
	ENV.eq(ENV.HEADER.crumb, nil, "uk pause tooltip leaves header crumb untouched")
	ENV.eq(ENV.HINTBAR.visible, true, "uk native hint bar visible")
	ENV.eq(#ENV.HINTBAR.hints, 3, "uk cfg row native hints B + X + Apply")
	ENV.eq(ENV.HINTBAR.hints[3][1], CTRL_BUTTON_Y, "uk cfg row apply hint Y")
	ENV.eq(ENV.HINTBAR.hints[3][2], "PLT_MENU_APPLY", "uk cfg row apply hint tag")
	ENV.call("pause_co_op_menu_nav_down")
	ENV.truthy(tip_visible(), "uk stability tooltip visible")
	ENV.contains(tip_text(), "Стабільність", "uk stability description")
	ENV.eq(#ENV.HINTBAR.hints, 3, "hints unaffected by language")
	-- switch uk -> auto (done in Settings -> SR4 FIX) and rebuild on focus
	CFG.language = "auto"
	ENV.getg("Sr4_state").coop_last_sel = find_row_index(11)
	ENV.call("pause_co_op_menu_gained_focus")
	ENV.eq(row(10).label, "ONLINE MODE", "EN mode label after language switch")
	ENV.eq(row(1).label, "COOP_MENU_INVITE", "EN invite label after language switch")
	ENV.truthy(tip_visible(), "EN pause tooltip visible after language switch")
	ENV.contains(tip_text(), "Stability patches", "EN stability tooltip after language switch")
	ENV.eq(tip_text(), "Stability patches: crashes, disconnects, loading.", "exact EN tooltip after language switch")
	-- invite headers use native tags on every channel
	CFG.language = "uk"
	local S = ENV.getg("Sr4_state")
	S.invite_channel = "epic"
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.eq(ENV.HEADER.text, "COOP_MENU_INVITE", "uk invite header native tag (epic channel)")
	S.invite_channel = "steam"
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.eq(ENV.HEADER.text, "COOP_MENU_INVITE", "uk invite header native tag (steam channel)")
	-- Sr4_L + notices + filter crumb localize live
	ENV.eq(ENV.call("Sr4_L", "EN", "УК"), "УК", "Sr4_L returns uk when language=uk")
	CFG.language = "auto"
	ENV.eq(ENV.call("Sr4_L", "EN", "УК"), "EN", "Sr4_L returns en when language=auto")
	ENV.contains(ENV.call("Sr4_notice_online_unavailable"), "No online service is available", "EN online unavailable notice")
	CFG.language = "uk"
	ENV.contains(ENV.call("Sr4_notice_online_unavailable"), "Онлайн-сервіс недоступний", "uk online unavailable notice")
	ENV.call("Sr4_filter_set", "steam")
	H.crumbs = {}
	ENV.call("Sr4_update_filter_crumb", true)
	ENV.eq(#H.crumbs, 0, "uk filter update never writes header crumb")
	ENV.eq(ENV.obj_prop("text_crumb", "visible")[1], false, "uk filter crumb stays hidden")
	ENV.eq(ENV.HEADER.crumb, nil, "uk header crumb stays untouched")
	CFG.language = "auto"
	ENV.call("Sr4_update_filter_crumb", true)
	ENV.eq(#H.crumbs, 0, "EN filter update never writes header crumb")
	ENV.eq(ENV.HEADER.crumb, nil, "EN header crumb stays untouched")
end


function TESTS.friend_list_filters_join()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CONF.eos_available = true
	CONF.epic_available = true
	ENV.getg("Sr4_state").list_filter = "all"
	EPIC_REMOTE = {
		{ name = "E1", epic_id = "eid1", online = true, joinable = true },
		{ name = "E2", epic_id = "eid2", online = true, joinable = true },
		{ name = "E3offline", epic_id = "eid3", online = false, joinable = false },
	}
	FRIENDS = {
		{ name = "S1", tag = "101", online = true, joinable = true, has_connect = true },
		{ name = "S2", tag = "102", online = true, joinable = true, has_connect = true },
		{ name = "S3off", tag = "103", online = false },
	}
	pause_init(ENV.getg("COOP_ONLINE_JOIN_LIST"))
	local S = ENV.getg("Sr4_state")
	local i1 = ENV.find_input("pause_invite_friends_filter_all")
	local i2 = ENV.find_input("pause_invite_friends_filter_steam")
	local i3 = ENV.find_input("pause_invite_friends_filter_epic")
	ENV.truthy(i1 ~= nil and i2 ~= nil and i3 ~= nil, "F1/F2/F3 filter inputs registered on invite screen")
	ENV.eq(i1.ev, "scancode", "filter all input is scancode")
	ENV.eq(i1.extra[2], 59, "filter all scancode F1 (59)")
	ENV.eq(i2.extra[2], 60, "filter steam scancode F2 (60)")
	ENV.eq(i3.extra[2], 61, "filter epic scancode F3 (61)")
	ENV.call("pause_invite_friends_do_responder")
	local d = ENV.LIST.drawn
	ENV.eq(#d, 4, "all join list has 4 joinable friends")
	ENV.eq(d[1].channel, "epic", "row 1 epic")
	ENV.eq(d[2].channel, "epic", "row 2 epic")
	ENV.eq(d[3].channel, "steam", "row 3 steam")
	ENV.eq(d[4].channel, "steam", "row 4 steam")
	ENV.eq(d[1].label, "E1 (Epic)", "epic row label intact")
	ENV.eq(d[3].label, "S1 (Steam)", "steam row label intact")
	ENV.eq(ENV.obj_prop("text_crumb", "visible")[1], false, "filter crumb hidden in merged join list")
	ENV.eq(ENV.HEADER.crumb, nil, "filter list never writes header crumb")
	-- Native hint bar: Esc BACK + F1 ALL / F2 STEAM / F3 EPIC with explicit PC keycaps.
	local h = ENV.HINTBAR.hints
	ENV.eq(#h, 4, "merged join list has 4 native hints")
	ENV.eq(h[1][1], CTRL_MENU_BUTTON_B, "hint 1 Esc")
	ENV.eq(h[1][2], "MENU_BACK", "hint 1 back tag")
	ENV.eq(h[2][1], CTRL_BUTTON_X, "hint 2 ctrl X (F1)")
	ENV.eq(h[2][2], "ALL", "hint 2 label ALL")
	ENV.eq(h[2][3], "F1", "hint 2 PC key text F1")
	ENV.eq(h[3][1], CTRL_BUTTON_Y, "hint 3 ctrl Y (F2)")
	ENV.eq(h[3][2], "STEAM", "hint 3 label STEAM")
	ENV.eq(h[3][3], "F2", "hint 3 PC key text F2")
	ENV.eq(h[4][1], CTRL_BUTTON_LB, "hint 4 ctrl LB (F3)")
	ENV.eq(h[4][2], "EPIC", "hint 4 label EPIC")
	ENV.eq(h[4][3], "F3", "hint 4 PC key text F3")
	ENV.eq(ENV.HINTBAR.visible, true, "native hint bar visible on join list")
	-- select last row then F2 -> steam only, selection clamped
	ENV.LIST:set_selection(4)
	ENV.call("pause_invite_friends_filter_steam")
	ENV.eq(S.list_filter, "steam", "F2 filters to steam only")
	d = ENV.LIST.drawn
	ENV.eq(#d, 2, "steam filter shows 2 steam friends")
	ENV.eq(d[1].channel, "steam", "steam filter row 1")
	ENV.eq(d[2].channel, "steam", "steam filter row 2")
	ENV.truthy(ENV.LIST:get_selection() <= 2, "selection clamped after filtering")
	ENV.eq(ENV.HEADER.crumb, nil, "steam filter never writes header crumb")
	ENV.eq(ENV.obj_prop("text_crumb", "visible")[1], false, "steam filter keeps crumb hidden")
	-- F3 -> epic only
	ENV.call("pause_invite_friends_filter_epic")
	ENV.eq(S.list_filter, "epic", "F3 filters to epic only")
	d = ENV.LIST.drawn
	ENV.eq(#d, 2, "epic filter shows 2 epic friends")
	ENV.eq(d[1].channel, "epic", "epic filter row 1")
	ENV.eq(ENV.HEADER.crumb, nil, "epic filter never writes header crumb")
	ENV.eq(ENV.obj_prop("text_crumb", "visible")[1], false, "epic filter keeps crumb hidden")
	-- F1 -> all
	ENV.call("pause_invite_friends_filter_all")
	ENV.eq(S.list_filter, "all", "F1 restores all friends")
	ENV.eq(#ENV.LIST.drawn, 4, "all rows back")
	-- F3 then F1 resets to all from a narrowed filter
	ENV.call("pause_invite_friends_filter_epic")
	ENV.eq(S.list_filter, "epic", "narrowed to epic before F1")
	ENV.call("pause_invite_friends_filter_all")
	ENV.eq(S.list_filter, "all", "F1 resets filter to all")
	ENV.eq(#ENV.LIST.drawn, 4, "F1 redraws all friends")
	-- combined invite list uses the same F1/F2/F3 filters and hint bar
	S.list_filter = "epic"
	S.invite_channel = "steam"
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.eq(ENV.HEADER.text, "COOP_MENU_INVITE", "combined invite header native tag")
	ENV.call("pause_invite_friends_do_responder")
	d = ENV.LIST.drawn
	ENV.eq(#d, 2, "invite list honours active epic filter")
	for i = 1, #d do
		ENV.eq(d[i].channel, "epic", "epic invite row " .. i .. " channel epic")
	end
	local hi = ENV.HINTBAR.hints
	ENV.eq(#hi, 4, "combined invite list has 4 native hints")
	ENV.eq(hi[1][1], CTRL_MENU_BUTTON_B, "invite hint 1 Esc")
	ENV.eq(hi[2][2], "ALL", "invite hint 2 ALL")
	ENV.eq(hi[3][2], "STEAM", "invite hint 3 STEAM")
	ENV.eq(hi[4][2], "EPIC", "invite hint 4 EPIC")
	ENV.call("pause_invite_friends_filter_steam")
	ENV.eq(S.list_filter, "steam", "F2 works on invite list")
	d = ENV.LIST.drawn
	ENV.eq(#d, 2, "invite steam filter shows 2 steam friends")
	for i = 1, #d do
		ENV.eq(d[i].channel, "steam", "steam invite row " .. i .. " channel steam")
	end
	ENV.call("pause_invite_friends_filter_epic")
	ENV.eq(S.list_filter, "epic", "F3 works on invite list")
	ENV.eq(#ENV.LIST.drawn, 2, "invite epic filter shows 2 epic friends")
	ENV.call("pause_invite_friends_filter_all")
	ENV.eq(S.list_filter, "all", "F1 restores combined invite list")
	ENV.eq(#ENV.LIST.drawn, 4, "invite all shows merged epic + steam rows")
	-- only one channel available: filter hints/keys still active (F2/F3 filter, F1 restores)
	S.list_filter = "all"
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.epic_available = false
	pause_init(ENV.getg("COOP_ONLINE_JOIN_LIST"))
	ENV.call("pause_invite_friends_do_responder")
	ENV.eq(#ENV.LIST.drawn, 2, "steam mode join list has only steam friends")
	ENV.eq(#ENV.HINTBAR.hints, 4, "single-channel join list keeps F1/F2/F3 hints")
	ENV.eq(ENV.HINTBAR.hints[1][2], "MENU_BACK", "single-channel join hint back")
	ENV.call("pause_invite_friends_filter_steam")
	ENV.eq(S.list_filter, "steam", "F2 filters steam even in steam mode")
	ENV.eq(#ENV.LIST.drawn, 2, "steam filter keeps the 2 steam rows")
	ENV.call("pause_invite_friends_filter_epic")
	ENV.eq(S.list_filter, "epic", "F3 sets epic filter even with no Epic rows")
	d = ENV.LIST.drawn
	ENV.eq(#d, 1, "epic filter with no epic friends shows placeholder row")
	ENV.eq(d[1].label, "No friends in this filter (F1: all)", "filter-empty placeholder label")
	ENV.eq(d[1].disabled, true, "filter-empty row disabled")
	ENV.call("pause_invite_friends_filter_all")
	ENV.eq(S.list_filter, "all", "F1 restores steam rows")
	ENV.eq(#ENV.LIST.drawn, 2, "rows restored after F1")
	ENV.eq(ENV.obj_prop("text_crumb", "visible")[1], false, "filter crumb stays hidden")
end

-- ===========================================================================
-- game_lobby.lua
-- ===========================================================================
local function lobby_setup()
	load_lobby()
	ENV.reset()
	ENV.reset_widgets()
	ENV.setg("Screen_back_in_anim", { handle = 1 })
	ENV.setg("Screen_back_out_anim", { handle = 1 })
	ENV.setg("Screen_slide_out_anim", { handle = 1 })
	ENV.setg("Screen_slide_in_anim", { handle = 1 })
	ENV.setg("Screen_in_anim", { handle = 1 })
	ENV.setg("Screen_out_anim", { handle = 1 })
	ENV.call("game_lobby_init")
	ENV.eq(ENV.getg("Game_lobby_list"), ENV.LIST, "lobby list initialized")
end

local function lobby_retrieve_invite()
	ENV.clear_events()
	ENV.reset_widgets()
	ENV.call("game_lobby_show_invite")
	ENV.delay_stop_value = 2.0
	local ok, err = ENV.pcall("game_lobby_retrieve_invite")
	ENV.delay_stop_value = nil
	ENV.eq(ok, false, "retrieve_invite stops at loop delay via sentinel")
	ENV.contains(tostring(err), "SR4_TEST_DELAY_STOP", "retrieve_invite sentinel error")
end

function TESTS.lobby_invite_eos_merge()
	lobby_setup()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.native_responder = true
	EPIC_FRIENDS = {
		{ name = "EOne", id = 0, invite_tag = "et1", flags = 5 },
		{ name = "ETwo", id = 1, invite_tag = "et2" },
	}
	FRIENDS = {
		{ name = "SOff", tag = "9003", online = false },
		{ name = "SOn", tag = "9002", online = true, invite_ok = false },
		{ name = "SPlay", tag = "9001", online = true, playing = true, joinable = true },
	}
	lobby_retrieve_invite()
	ENV.eq(H.threads[1].fn, "game_lobby_search_poll", "show_invite starts search poll thread first")
	ENV.eq(H.threads[2].fn, "game_lobby_retrieve_invite", "show_invite starts retrieve thread")
	ENV.eq(#H.search_begin, 1, "show_invite begins search box")
	ENV.eq(H.search_begin[1].w, 470, "show_invite search box width")
	ENV.eq(H.overlay.epic, 1, "lobby invite opens EOS overlay in EOS mode")
	ENV.eq(H.overlay.steam, 0, "lobby invite does not open Steam overlay in EOS mode")
	ENV.eq(#H.native_requests, 1, "native responder requested in EOS mode")
	ENV.eq(H.native_requests[1].fn, "game_lobby_invite_populate", "lobby populate callback")
	local d = ENV.LIST.drawn
	ENV.eq(#d, 4, "merged lobby invite rows")
	ENV.eq(d[1].label, "EOne (Epic)", "lobby epic row 1 label")
	ENV.eq(d[1].channel, "epic", "lobby epic row 1 channel")
	ENV.eq(d[1].epic_index, 0, "lobby epic row 1 index")
	ENV.eq(d[2].label, "ETwo (Epic)", "lobby epic row 2 label")
	ENV.eq(d[2].epic_index, 1, "lobby epic row 2 index")
	ENV.eq(d[3].label, "SPlay (Steam)", "lobby steam row 1 label")
	ENV.eq(d[3].tag, "9001", "lobby steam row tag")
	ENV.eq(d[4].label, "SOn (Steam)", "lobby steam row 2 label")
	ENV.eq(#H.hints[#H.hints], 4, "merged lobby invite hints: Esc + F1/F2/F3")
	ENV.eq(H.hints[#H.hints][1][2], "MENU_BACK", "EOS lobby invite hint back tag")
	ENV.eq(H.hints[#H.hints][2][2], "ALL", "lobby hint ALL")
	ENV.eq(H.hints[#H.hints][3][2], "STEAM", "lobby hint STEAM")
	ENV.eq(H.hints[#H.hints][4][2], "EPIC", "lobby hint EPIC")
	-- Steam row invite success / failure
	select_row(3)
	ENV.call("game_lobby_invite_friend")
	ENV.eq(H.steam_invites[1], "9001", "lobby steam invite call")
	ENV.eq(last_dialog().title, "MP_INVITE_SENT_TITLE", "lobby steam invite sent dialog")
	ENV.eq(last_dialog().body, "MP_INVITE_SENT_BODY|SPlay", "lobby steam invite body uses persona name")
	select_row(4)
	ENV.call("game_lobby_invite_friend")
	ENV.eq(H.steam_invites[2], "9002", "lobby steam invite attempted")
	ENV.eq(last_dialog().title, "INVITE_FAILED_TITLE", "lobby steam invite failure dialog")
	ENV.eq(last_dialog().body, "INVITE_FAILED_BODY|SOn", "lobby steam invite failure body")
	-- Epic row uses epic_index and invite_tag
	select_row(2)
	ENV.call("game_lobby_invite_friend")
	ENV.eq(H.misc[#H.misc][1], "can_send", "lobby epic checks can_send")
	ENV.eq(H.misc[#H.misc][2], 1, "lobby epic can_send index")
	ENV.eq(H.invites_native[1], 1, "lobby epic native invite index")
	ENV.eq(last_dialog().title, "MP_INVITE_SENT_TITLE", "lobby epic invite sent dialog")
	ENV.eq(last_dialog().body, "MP_INVITE_SENT_BODY|et2", "lobby epic body uses invite_tag")
	-- can_send false: no send, no dialog
	local dialog_count = #H.dialogs
	CONF.can_send_invite = false
	select_row(1)
	ENV.call("game_lobby_invite_friend")
	ENV.eq(#H.dialogs, dialog_count, "lobby epic can_send false shows nothing")
	ENV.eq(#H.invites_native, 1, "lobby epic can_send false skips send")
	-- button_a routes row.on_select -> game_lobby_invite_friend
	CONF.can_send_invite = true
	select_row(1)
	ENV.call("game_lobby_button_a")
	ENV.eq(#H.invites_native, 2, "lobby button_a invokes row on_select")
	ENV.eq(H.invites_native[2], 0, "lobby button_a epic row index 0")
	-- Regression: button_a on a Steam row must issue the Steam invite (Steam rows
	-- appended by Sr4_append_steam_friend_rows carry no on_select).
	local n_before = #H.steam_invites
	select_row(3)                               -- "SPlay [Steam]", tag 9001
	ENV.call("game_lobby_button_a")
	ENV.eq(#H.steam_invites, n_before + 1, "lobby button_a on steam row issues an invite")
	ENV.eq(H.steam_invites[#H.steam_invites], "9001", "lobby button_a steam row tag")
	ENV.eq(last_dialog().title, "MP_INVITE_SENT_TITLE", "lobby button_a steam row sent dialog")
	ENV.eq(last_dialog().body, "MP_INVITE_SENT_BODY|SPlay", "lobby button_a steam row body")
end

function TESTS.lobby_invite_steam_mode()
	lobby_setup()
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.native_responder = true
	EPIC_FRIENDS = { { name = "ShouldNotAppear", id = 0, invite_tag = "x", flags = 3 } }
	FRIENDS = {
		{ name = "HostPal", tag = "9101", online = true, playing = true, joinable = true },
		{ name = "JustOnline", tag = "9102", online = true },
		{ name = "Offline", tag = "9103", online = false },
	}
	lobby_retrieve_invite()
	ENV.eq(H.overlay.steam, 1, "lobby invite opens Steam overlay in Steam mode")
	ENV.eq(H.overlay.epic, 0, "lobby invite does not open Epic overlay in Steam mode")
	ENV.eq(#H.native_requests, 0, "lobby native responder skipped in Steam mode")
	local d = ENV.LIST.drawn
	ENV.eq(#d, 2, "lobby steam-only invite rows")
	ENV.eq(d[1].label, "HostPal (Steam)", "lobby steam row 1 with suffix")
	ENV.eq(d[2].label, "JustOnline (Steam)", "lobby steam row 2 with suffix")
	for i = 1, #d do
		ENV.eq(d[i].channel, "steam", "lobby row " .. i .. " channel steam")
	end
	ENV.eq(#H.hints[#H.hints], 4, "steam lobby invite keeps F1/F2/F3 hints")
	ENV.eq(H.hints[#H.hints][1][2], "MENU_BACK", "lobby steam hint back")
	ENV.eq(H.hints[#H.hints][2][2], "ALL", "lobby steam hint ALL")
	select_row(1)
	ENV.call("game_lobby_invite_friend")
	ENV.eq(H.steam_invites[1], "9101", "lobby steam invite called")
	ENV.eq(last_dialog().title, "MP_INVITE_SENT_TITLE", "lobby steam invite sent")
	-- Steam-only mode: row 1 is a Steam row, and pressing A must issue the invite.
	select_row(1)
	ENV.call("game_lobby_button_a")
	ENV.eq(#H.steam_invites, 2, "steam-only lobby button_a invokes Steam invite")
	ENV.eq(H.steam_invites[2], "9101", "steam-only lobby button_a steam row tag")
	ENV.eq(last_dialog().title, "MP_INVITE_SENT_TITLE", "steam-only lobby button_a sent dialog")
	ENV.eq(last_dialog().body, "MP_INVITE_SENT_BODY|HostPal", "steam-only lobby button_a body")
end

function TESTS.lobby_invite_empty_placeholder()
	lobby_setup()
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.native_responder = true
	EPIC_FRIENDS = {}
	FRIENDS = { { name = "Offline", tag = "9203", online = false } }
	lobby_retrieve_invite()
	local d = ENV.LIST.drawn
	ENV.eq(#d, 1, "empty invite list placeholder row")
	ENV.eq(d[1].label, "MENU_NO_FRIENDS_FOUND", "lobby placeholder label")
	ENV.eq(d[1].id, -1, "lobby placeholder id")
end

function TESTS.lobby_invite_overlay_channel()
	lobby_setup()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.native_responder = false
	CONF.steam_available = true
	ENV.getg("Sr4_state").coop_channel = "steam"
	FRIENDS = { { name = "SteamPal", tag = "9301", online = true, playing = true, joinable = true } }
	EPIC_FRIENDS = {}
	lobby_retrieve_invite()
	ENV.eq(H.overlay.steam, 1, "steam coop channel opens Steam overlay in lobby invite")
	ENV.eq(H.overlay.epic, 0, "steam coop channel does not open Epic overlay")
	local d = ENV.LIST.drawn
	ENV.eq(#d, 1, "steam-only lobby row when no Epic friends")
	ENV.eq(d[1].label, "SteamPal (Steam)", "single-channel lobby Steam row has suffix")
	ENV.eq(d[1].channel, "steam", "lobby row channel steam")
end

function TESTS.lobby_invite_overlay_fallback()
	lobby_setup()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.native_responder = true
	CONF.steam_available = false
	ENV.getg("Sr4_state").coop_channel = "steam"
	EPIC_FRIENDS = { { name = "EpicPal", id = 0, invite_tag = "ep", flags = 3 } }
	FRIENDS = {}
	lobby_retrieve_invite()
	ENV.eq(H.overlay.epic, 1, "Steam unavailable falls back to Epic overlay")
	ENV.eq(H.overlay.steam, 0, "Steam unavailable does not open Steam overlay")
	local d = ENV.LIST.drawn
	ENV.eq(#d, 1, "epic-only lobby row")
	ENV.eq(d[1].label, "EpicPal (Epic)", "single-channel Epic lobby row has suffix")
end

function TESTS.coop_join_buttons()
	load_frontend()
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	ENV.setg("Main_menu_coop_is_xbox_live", true)
	ENV.call("main_menu_coop_init")
	ENV.LIST:draw_items(ENV.LIST.drawn, 1)
	ENV.call("main_menu_coop_button_a")
	ENV.eq(ENV.getg("Coop_connect_operation"), 1, "online join sets COOP_ONLINE_JOIN_LIST")
	ENV.truthy(ENV.has_transition("push", "pause_invite_friends"), "join pushes pause_invite_friends")
	-- LAN join path
	ENV.setg("Main_menu_coop_is_xbox_live", false)
	ENV.setg("Main_menu_syslink_is_ldn", false)
	ENV.call("main_menu_coop_gained_focus")
	ENV.LIST:draw_items(ENV.LIST.drawn, 1)
	ENV.call("main_menu_coop_button_a")
	ENV.eq(ENV.getg("Coop_connect_operation"), 2, "LAN join sets COOP_SYSLINK_JOIN_LIST")
	local found = false
	for _, m in ipairs(H.misc) do
		if m[1] == "start_new_syslink" then found = true end
	end
	ENV.truthy(found, "LAN join calls game_coop_start_new_syslink")
	-- New game button in online mode still calls start_new_live
	ENV.setg("Main_menu_coop_is_xbox_live", true)
	ENV.call("main_menu_coop_gained_focus")
	ENV.LIST:draw_items(ENV.LIST.drawn, 2)
	ENV.call("main_menu_coop_button_a")
	found = false
	for _, m in ipairs(H.misc) do
		if m[1] == "start_new_live" then found = true end
	end
	ENV.truthy(found, "new game calls game_coop_start_new_live")
end


function TESTS.friend_list_filters_lobby()
	lobby_setup()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CONF.eos_available = true
	CONF.epic_available = true
	local S = ENV.getg("Sr4_state")
	ENV.eq(S.list_filter, "all", "default lobby filter state all")
	local i1 = ENV.find_input("game_lobby_filter_all")
	local i2 = ENV.find_input("game_lobby_filter_steam")
	local i3 = ENV.find_input("game_lobby_filter_epic")
	ENV.truthy(i1 ~= nil and i2 ~= nil and i3 ~= nil, "lobby F1/F2/F3 inputs registered")
	ENV.eq(i1.ev, "scancode", "lobby filter all input scancode")
	ENV.eq(i1.extra[2], 59, "lobby F1 scancode 59")
	ENV.eq(i2.extra[2], 60, "lobby F2 scancode 60")
	ENV.eq(i3.extra[2], 61, "lobby F3 scancode 61")
	-- before the invite sub-view is open the filter handlers do nothing
	ENV.call("game_lobby_filter_steam")
	ENV.eq(S.list_filter, "all", "lobby F2 ignored when invite view closed")
	ENV.eq(#H.draws, 0, "no lobby list draw before invite view")
	ENV.call("game_lobby_show_invite")
	ENV.eq(S.lobby_search_active, true, "lobby invite show activates search")
	ENV.eq(#H.search_begin, 1, "lobby invite begins search box")
	ENV.eq(H.search_begin[1].x, 223, "lobby search box x")
	ENV.eq(H.search_begin[1].y, 107, "lobby search box y")
	ENV.eq(H.search_begin[1].w, 470, "lobby search box w matches lobby list width")
	ENV.eq(H.threads[1].fn, "game_lobby_search_poll", "lobby invite starts search poll thread")
	ENV.eq(H.threads[2].fn, "game_lobby_retrieve_invite", "lobby invite starts retrieve thread")
	EPIC_REMOTE = {
		{ name = "E1", epic_id = "eid1", online = true, joinable = true },
		{ name = "E2", epic_id = "eid2", online = true, joinable = true },
	}
	FRIENDS = {
		{ name = "S1", tag = "201", online = true, joinable = true, has_connect = true },
		{ name = "S2", tag = "202", online = true },
	}
	ENV.clear_events()
	ENV.call("game_lobby_filter_all")
	local d = ENV.LIST.drawn
	ENV.eq(#d, 4, "lobby all list has 4 friends")
	ENV.eq(d[1].channel, "epic", "lobby row 1 epic")
	ENV.eq(d[2].channel, "epic", "lobby row 2 epic")
	ENV.eq(d[3].channel, "steam", "lobby row 3 steam")
	ENV.eq(d[4].channel, "steam", "lobby row 4 steam")
	ENV.eq(H.draws[#H.draws].max_buttons, 4, "lobby list draws native max 4 items")
	ENV.eq(H.draws[#H.draws].width, 470, "lobby list native width 470")
	local h = ENV.HINTBAR.hints
	ENV.eq(#h, 4, "lobby merged invite native hints Esc + F1/F2/F3")
	ENV.eq(h[1][1], CTRL_MENU_BUTTON_B, "lobby hint 1 Esc")
	ENV.eq(h[2][1], CTRL_BUTTON_X, "lobby hint 2 ctrl X (F1)")
	ENV.eq(h[2][2], "ALL", "lobby hint 2 ALL")
	ENV.eq(h[2][3], "F1", "lobby hint 2 key F1")
	ENV.eq(h[3][2], "STEAM", "lobby hint 3 STEAM")
	ENV.eq(h[3][3], "F2", "lobby hint 3 key F2")
	ENV.eq(h[4][2], "EPIC", "lobby hint 4 EPIC")
	ENV.eq(h[4][3], "F3", "lobby hint 4 key F3")
	-- F2 -> steam only
	local hints_before = #H.hints
	ENV.call("game_lobby_filter_steam")
	ENV.eq(S.list_filter, "steam", "lobby F2 filters to steam")
	d = ENV.LIST.drawn
	ENV.eq(#d, 2, "lobby steam filter shows 2 steam rows")
	ENV.eq(d[1].channel, "steam", "lobby steam row 1")
	ENV.eq(d[2].channel, "steam", "lobby steam row 2")
	ENV.truthy(#H.hints > hints_before, "lobby hint bar rebuilt after filter")
	-- selection clamps when filtered list shrinks
	ENV.call("game_lobby_filter_all")
	ENV.eq(S.list_filter, "all", "lobby F1 restores all")
	ENV.eq(#ENV.LIST.drawn, 4, "lobby all rows restored")
	ENV.LIST:set_selection(4)
	ENV.call("game_lobby_filter_steam")
	ENV.eq(S.list_filter, "steam", "lobby narrowed to steam")
	ENV.eq(#ENV.LIST.drawn, 2, "lobby narrowed rows")
	ENV.eq(ENV.LIST:get_selection(), 2, "lobby selection clamped to friend count")
	-- F3 -> epic only
	ENV.call("game_lobby_filter_epic")
	ENV.eq(S.list_filter, "epic", "lobby F3 filters to epic")
	d = ENV.LIST.drawn
	ENV.eq(#d, 2, "lobby epic filter shows 2 epic rows")
	ENV.eq(d[1].channel, "epic", "lobby epic row 1")
	ENV.eq(d[2].channel, "epic", "lobby epic row 2")
	-- F1 -> all
	ENV.call("game_lobby_filter_all")
	ENV.eq(S.list_filter, "all", "lobby F1 resets epic -> all")
	ENV.eq(#ENV.LIST.drawn, 4, "lobby full list restored")
	ENV.call("game_lobby_filter_epic")
	ENV.eq(S.list_filter, "epic", "lobby narrowed to epic before F1")
	ENV.call("game_lobby_filter_all")
	ENV.eq(S.list_filter, "all", "lobby F1 resets to all")
	ENV.eq(#ENV.LIST.drawn, 4, "lobby F1 redraws all")
	-- single channel available: F1/F2/F3 hints/filters still active
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.epic_available = false
	ENV.call("game_lobby_filter_all")
	ENV.eq(S.list_filter, "all", "lobby filter all in steam mode")
	ENV.eq(#ENV.LIST.drawn, 2, "steam mode lobby lists only steam rows")
	for i = 1, #ENV.LIST.drawn do
		ENV.eq(ENV.LIST.drawn[i].channel, "steam", "steam-mode lobby row " .. i)
	end
	ENV.eq(#ENV.HINTBAR.hints, 4, "single-channel lobby invite keeps 4 hints")
	ENV.eq(ENV.HINTBAR.hints[1][1], CTRL_MENU_BUTTON_B, "lobby hint back")
	ENV.call("game_lobby_filter_steam")
	ENV.eq(S.list_filter, "steam", "lobby F2 sets steam filter in steam mode")
	ENV.eq(#ENV.LIST.drawn, 2, "lobby steam rows kept")
	ENV.call("game_lobby_filter_epic")
	ENV.eq(S.list_filter, "epic", "lobby F3 sets epic filter")
	ENV.eq(#ENV.LIST.drawn, 1, "lobby epic filter placeholder row")
	ENV.eq(ENV.LIST.drawn[1].label, "No friends in this filter (F1: all)", "lobby filter-empty label")
	ENV.call("game_lobby_filter_all")
	ENV.eq(S.list_filter, "all", "lobby F1 restores all")
	ENV.eq(#ENV.LIST.drawn, 2, "lobby rows restored after F1")
	-- button X is a no-op while the invite sub-view is open
	ENV.clear_events()
	ENV.LIST:set_selection(1)
	ENV.call("game_lobby_button_x")
	ENV.eq(#H.gamercard, 0, "lobby button_x shows no gamercard in invite view")
end

-- ===========================================================================
-- Inline search box (C overlay + poll threads), colours, hint gating
-- ===========================================================================
function TESTS.search_invite_and_join()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CONF.eos_available = true
	CONF.epic_available = true
	local S = ENV.getg("Sr4_state")
	S.invite_channel = "steam"
	EPIC_REMOTE = {
		{ name = "陳文明", epic_id = "eid1", online = true, joinable = true },
		{ name = "Bob", epic_id = "eid2", online = true, joinable = true },
	}
	FRIENDS = {
		{ name = "Олексій", tag = "101", online = true, joinable = true, has_connect = true },
		{ name = "Alice", tag = "102", online = true, joinable = true, has_connect = true },
	}
	-- separate Steam invite list begins the search box with invite geometry
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.eq(#H.search_begin, 1, "invite list begins search box")
	ENV.eq(H.search_begin[1].x, 223, "invite search x")
	ENV.eq(H.search_begin[1].y, 118, "invite search y")
	ENV.eq(H.search_begin[1].w, 826, "invite search w")
	ENV.eq(H.search_begin[1].placeholder, "Search friends...", "invite search placeholder EN")
	ENV.eq(S.invite_search_active, true, "invite search active flag")
	ENV.eq(S.invite_search_thread, -2, "invite search poll thread started (mock id -2)")
	ENV.eq(H.threads[1].fn, "pause_invite_friends_search_poll", "invite search poll thread fn")
	ENV.eq(H.search.active, true, "search overlay active after begin")
	ENV.call("pause_invite_friends_do_responder")
	ENV.eq(#ENV.LIST.drawn, 4, "combined invite list shows Epic + Steam friends")
	-- Cyrillic case-insensitive filter
	ENV.search_set_query("олЕ")
	ENV.call("pause_invite_friends_do_responder")
	local d = ENV.LIST.drawn
	ENV.eq(#d, 1, "Cyrillic mixed-case query narrows list")
	ENV.eq(d[1].raw_label, "Олексій", "Cyrillic search matches Олексій")
	ENV.eq(d[1].label, "Олексій (Steam)", "filtered steam row keeps suffix")
	-- no-match placeholder
	ENV.search_set_query("zzz")
	ENV.call("pause_invite_friends_do_responder")
	d = ENV.LIST.drawn
	ENV.eq(#d, 1, "no-match placeholder row drawn")
	ENV.eq(d[1].label, "No friends match your search", "no-match message EN")
	ENV.eq(d[1].disabled, true, "no-match row disabled")
	ENV.eq(d[1].id, -1, "no-match row id -1")
	-- clearing the query restores every row
	ENV.search_set_query("")
	ENV.call("pause_invite_friends_do_responder")
	ENV.eq(#ENV.LIST.drawn, 4, "empty query restores all invite rows")
	-- Ukrainian runtime language: placeholder + no-match text
	CFG.language = "uk"
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.eq(H.search_begin[#H.search_begin].placeholder, "Пошук друзів...", "uk search placeholder")
	ENV.search_set_query("zzz")
	ENV.call("pause_invite_friends_do_responder")
	ENV.eq(ENV.LIST.drawn[1].label, "Немає друзів за запитом", "uk no-match message")
	CFG.language = "auto"
	ENV.eq(ENV.call("Sr4_search_placeholder"), "Search friends...", "auto language placeholder EN")
	-- Epic invite list uses the Epic bridge rows and the same search
	S.invite_channel = "epic"
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.call("pause_invite_friends_do_responder")
	ENV.eq(#ENV.LIST.drawn, 4, "combined invite list shows EOS-direct Epic + Steam friends")
	ENV.search_set_query("陳")
	ENV.call("pause_invite_friends_do_responder")
	d = ENV.LIST.drawn
	ENV.eq(#d, 1, "CJK query narrows epic invite list")
	ENV.eq(d[1].raw_label, "陳文明", "CJK query matches 陳文明")
	ENV.eq(d[1].channel, "epic", "CJK match epic channel")
	ENV.eq(d[1].label, "陳文明 (Epic)", "CJK epic row keeps suffix")
end

function TESTS.search_join_list_and_lang()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CONF.eos_available = true
	CONF.epic_available = true
	local S = ENV.getg("Sr4_state")
	EPIC_REMOTE = {
		{ name = "陳文明", epic_id = "eid1", online = true, joinable = true },
		{ name = "Bob", epic_id = "eid2", online = true, joinable = true },
	}
	FRIENDS = {
		{ name = "Олексій", tag = "101", online = true, joinable = true, has_connect = true },
		{ name = "Alice", tag = "102", online = true, joinable = true, has_connect = true },
	}
	pause_init(ENV.getg("COOP_ONLINE_JOIN_LIST"))
	ENV.eq(H.search_begin[#H.search_begin].x, 223, "join search x")
	ENV.eq(H.search_begin[#H.search_begin].y, 118, "join search y")
	ENV.eq(H.search_begin[#H.search_begin].w, 826, "join search w")
	ENV.eq(H.search_begin[#H.search_begin].placeholder, "Search friends...", "join search placeholder")
	ENV.eq(S.invite_search_active, true, "join search active")
	ENV.eq(S.invite_search_thread, -2, "join search poll thread started (mock id -2)")
	ENV.eq(H.threads[1].fn, "pause_invite_friends_search_poll", "join search poll fn (first thread)")
	ENV.call("pause_invite_friends_do_responder")
	ENV.eq(#ENV.LIST.drawn, 4, "common join list merges both backends")
	-- ASCII substring
	ENV.search_set_query("a")
	ENV.call("pause_invite_friends_do_responder")
	local d = ENV.LIST.drawn
	ENV.eq(#d, 1, "ASCII query narrows join list")
	ENV.eq(d[1].raw_label, "Alice", "ASCII query matches Alice (case-insensitive)")
	-- CJK
	ENV.search_set_query("文")
	ENV.call("pause_invite_friends_do_responder")
	d = ENV.LIST.drawn
	ENV.eq(#d, 1, "CJK query narrows join list")
	ENV.eq(d[1].raw_label, "陳文明", "CJK query matches 陳文明")
	ENV.eq(d[1].channel, "epic", "CJK join row epic channel")
	ENV.eq(d[1].label, "陳文明 (Epic)", "CJK join row epic suffix")
	-- Cyrillic
	ENV.search_set_query("ОЛЕ")
	ENV.call("pause_invite_friends_do_responder")
	d = ENV.LIST.drawn
	ENV.eq(#d, 1, "Cyrillic query narrows join list")
	ENV.eq(d[1].raw_label, "Олексій", "Cyrillic query matches Олексій")
	ENV.eq(d[1].label, "Олексій (Steam)", "Cyrillic join row steam suffix")
	-- combined filter + search: F2 steam then CJK query -> no match message
	ENV.call("pause_invite_friends_filter_steam")
	ENV.search_set_query("陳")
	ENV.call("pause_invite_friends_do_responder")
	d = ENV.LIST.drawn
	ENV.eq(#d, 1, "filtered query no-match placeholder row")
	ENV.eq(d[1].label, "No friends match your search", "query no-match takes precedence over filter message")
	-- clear query with steam filter -> only steam rows
	ENV.search_set_query("")
	ENV.call("pause_invite_friends_do_responder")
	d = ENV.LIST.drawn
	ENV.eq(#d, 2, "steam filter + empty query shows steam rows")
	ENV.eq(d[1].channel, "steam", "steam filter row 1 steam")
	ENV.eq(d[2].channel, "steam", "steam filter row 2 steam")
	-- F3 epic + query bob -> only Bob
	ENV.call("pause_invite_friends_filter_epic")
	ENV.search_set_query("bob")
	ENV.call("pause_invite_friends_do_responder")
	d = ENV.LIST.drawn
	ENV.eq(#d, 1, "epic filter + bob query -> one row")
	ENV.eq(d[1].raw_label, "Bob", "bob matches Bob")
	ENV.eq(d[1].channel, "epic", "Bob epic row")
	-- F1 all keeps the query active: still only Bob
	ENV.call("pause_invite_friends_filter_all")
	d = ENV.LIST.drawn
	ENV.eq(#d, 1, "F1 resets filter but keeps search query")
	ENV.eq(d[1].raw_label, "Bob", "F1 + bob still matches Bob")
	-- filter with zero matching rows and empty query -> filter-empty message
	ENV.search_set_query("")
	FRIENDS = {}
	ENV.call("pause_invite_friends_filter_steam")
	d = ENV.LIST.drawn
	ENV.eq(#d, 1, "filter-empty placeholder row")
	ENV.eq(d[1].label, "No friends in this filter (F1: all)", "filter-empty message EN")
	ENV.eq(d[1].disabled, true, "filter-empty row disabled")
	-- no friends at all -> native no-games placeholder
	EPIC_REMOTE = {}
	ENV.call("pause_invite_friends_filter_all")
	d = ENV.LIST.drawn
	ENV.eq(#d, 1, "join list empty placeholder row")
	ENV.eq(d[1].label, "MENU_NO_GAMES_FOUND", "join list empty uses native no-games label")
	-- Ukrainian: placeholder, no-match, filter-empty, crumb, hint labels
	CFG.language = "uk"
	FRIENDS = {}
	EPIC_REMOTE = { { name = "Богдан", epic_id = "eid9", online = true, joinable = true } }
	pause_init(ENV.getg("COOP_ONLINE_JOIN_LIST"))
	ENV.eq(H.search_begin[#H.search_begin].placeholder, "Пошук друзів...", "uk join search placeholder")
	ENV.eq(ENV.HINTBAR.hints[2][2], "УСІ", "uk F1 ALL hint label")
	ENV.call("pause_invite_friends_do_responder")
	ENV.eq(#ENV.LIST.drawn, 1, "uk join list shows Epic friend")
	ENV.eq(ENV.LIST.drawn[1].label, "Богдан (Epic)", "uk join row keeps suffix")
	ENV.search_set_query("бОг")
	ENV.call("pause_invite_friends_do_responder")
	d = ENV.LIST.drawn
	ENV.eq(#d, 1, "uk Cyrillic mixed-case query matches")
	ENV.eq(d[1].raw_label, "Богдан", "uk Cyrillic query Богдан")
	ENV.search_set_query("zzz")
	ENV.call("pause_invite_friends_do_responder")
	ENV.eq(ENV.LIST.drawn[1].label, "Немає друзів за запитом", "uk no-match message")
	ENV.call("pause_invite_friends_filter_steam")
	ENV.eq(ENV.HEADER.crumb, nil, "uk steam filter never writes crumb")
	ENV.eq(ENV.obj_prop("text_crumb", "visible")[1], false, "uk steam filter keeps crumb hidden")
	ENV.search_set_query("")
	ENV.call("pause_invite_friends_do_responder")
	d = ENV.LIST.drawn
	ENV.eq(#d, 1, "uk filter-empty placeholder row")
	ENV.eq(d[1].label, "Немає друзів за фільтром (F1 — усі)", "uk filter-empty message")
	ENV.call("pause_invite_friends_filter_epic")
	ENV.eq(ENV.HEADER.crumb, nil, "uk epic filter never writes crumb")
	ENV.call("pause_invite_friends_filter_all")
	ENV.eq(ENV.HEADER.crumb, nil, "uk all filter never writes crumb")
	ENV.eq(ENV.obj_prop("text_crumb", "visible")[1], false, "uk all filter keeps crumb hidden")
	CFG.language = "auto"
	ENV.eq(ENV.call("Sr4_search_placeholder"), "Search friends...", "auto language restores EN placeholder")
end

function TESTS.search_poll_and_cleanup()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CONF.eos_available = true
	CONF.epic_available = true
	CONF.syslink = false
	local S = ENV.getg("Sr4_state")
	S.invite_channel = "steam"
	EPIC_REMOTE = {}
	FRIENDS = {
		{ name = "Alice", tag = "101", online = true, joinable = true, has_connect = true },
		{ name = "Bob", tag = "102", online = true, joinable = true, has_connect = true },
	}
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.eq(S.invite_search_thread, -2, "poll thread created on init (mock id -2)")
	-- Poll loop: query typed after first tick -> one redraw; deactivate on tick 4.
	local tick = 0
	ENV.on_delay = function(d)
		tick = tick + 1
		if tick == 2 then ENV.search_set_query("ali") end
		if tick == 4 then S.invite_search_active = false end
	end
	local ok = ENV.pcall("pause_invite_friends_search_poll")
	ENV.on_delay = nil
	ENV.truthy(ok, "poll exits cleanly when screen deactivates")
	ENV.eq(tick, 4, "poll looped four ticks")
	ENV.eq(S.invite_search_thread, -1, "poll clears stored thread id")
	ENV.eq(#H.draws, 1, "poll redrew exactly once for the revision bump")
	local d = ENV.LIST.drawn
	ENV.eq(#d, 1, "poll redraw filtered the list")
	ENV.eq(d[1].raw_label, "Alice", "poll redraw matched Alice")
	-- Poll with no revision change does not redraw and exits when deactivated.
	tick = 0
	ENV.on_delay = function(d)
		tick = tick + 1
		if tick == 3 then S.invite_search_active = false end
	end
	ok = ENV.pcall("pause_invite_friends_search_poll")
	ENV.on_delay = nil
	ENV.truthy(ok, "poll exits cleanly without revision change")
	ENV.eq(#H.draws, 1, "no redraw when revision is unchanged")
	-- Poll watches EOS refresh status transitions for Epic rows.
	S.invite_active = nil
	S.invite_channel = "epic"
	CONF.epic_refresh_statuses = { 1, 0, 1 }
	EPIC_REMOTE = { { name = "EpicPal", epic_id = "eid1", online = true, joinable = true } }
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	S.invite_search_active = true
	tick = 0
	ENV.on_delay = function(d)
		tick = tick + 1
		if tick == 4 then S.invite_search_active = false end
	end
	ok = ENV.pcall("pause_invite_friends_search_poll")
	ENV.on_delay = nil
	CONF.epic_refresh_statuses = nil
	ENV.truthy(ok, "status poll exits cleanly")
	ENV.eq(#H.draws, 2, "poll redrew once when EOS status changed 0 -> 1")
	ENV.eq(H.draws[2].data[1].raw_label, "EpicPal", "status-triggered redraw shows Epic friend")
	-- Exited kills the active poll thread and ends/hides the search overlay.
	S.invite_channel = "steam"
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	local tid = S.invite_search_thread
	ENV.truthy(tid ~= nil and tid ~= -1, "re-init starts a fresh poll thread")
	ENV.eq(S.invite_search_active, true, "re-init reactivates search")
	ENV.search_set_query("a")
	local ends0 = #H.search_end
	local draws0 = #H.draws
	ENV.call("pause_invite_friends_exited")
	ENV.eq(S.invite_search_active, false, "exited deactivates search")
	ENV.eq(S.invite_search_thread, -1, "exited clears search thread id")
	ENV.eq(#H.search_end, ends0 + 1, "exited ends the search overlay")
	ENV.eq(H.search.active, false, "search overlay hidden after exited")
	ENV.eq(H.search.query, "", "query cleared after exited")
	local killed = false
	for _, id in ipairs(H.killed_threads) do
		if id == tid then killed = true end
	end
	ENV.eq(killed, true, "exited kills the search poll thread")
	-- Syslink list does not start a search box or poll thread.
	pause_init(ENV.getg("COOP_SYSLINK_JOIN_LIST"))
	ENV.eq(S.invite_search_active, false, "syslink list no search box")
	ENV.eq(S.invite_search_thread, -1, "syslink list no poll thread")
	ENV.eq(#H.draws, draws0, "no redraw on syslink init")
end

function TESTS.search_lobby_invite()
	lobby_setup()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CONF.eos_available = true
	CONF.epic_available = true
	local S = ENV.getg("Sr4_state")
	EPIC_REMOTE = {
		{ name = "陳文明", epic_id = "eid1", online = true, joinable = true },
		{ name = "Bob", epic_id = "eid2", online = true },
	}
	FRIENDS = {
		{ name = "Олексій", tag = "201", online = true, joinable = true },
		{ name = "Alice", tag = "202", online = true },
	}
	ENV.call("game_lobby_show_invite")
	ENV.eq(#H.search_begin, 1, "lobby invite begins search box")
	ENV.eq(H.search_begin[1].x, 223, "lobby search x")
	ENV.eq(H.search_begin[1].y, 107, "lobby search y")
	ENV.eq(H.search_begin[1].w, 470, "lobby search w")
	ENV.eq(H.search_begin[1].placeholder, "Search friends...", "lobby search placeholder EN")
	ENV.eq(S.lobby_search_active, true, "lobby search active")
	ENV.eq(H.threads[1].fn, "game_lobby_search_poll", "lobby search poll thread first")
	ENV.eq(H.threads[2].fn, "game_lobby_retrieve_invite", "lobby retrieve thread second")
	ENV.eq(S.lobby_search_thread, -2, "lobby search thread started (mock id -2)")
	ENV.call("game_lobby_filter_all")
	ENV.eq(#ENV.LIST.drawn, 4, "lobby all rows drawn")
	-- poll redraw on revision bump
	local tick = 0
	ENV.on_delay = function(d)
		tick = tick + 1
		if tick == 2 then ENV.search_set_query("ол") end
		if tick == 4 then S.lobby_search_active = false end
	end
	local ok = ENV.pcall("game_lobby_search_poll")
	ENV.on_delay = nil
	ENV.truthy(ok, "lobby poll exits cleanly")
	ENV.eq(tick, 4, "lobby poll looped four ticks")
	ENV.eq(S.lobby_search_thread, -1, "lobby poll clears stored thread id")
	local d = ENV.LIST.drawn
	ENV.eq(#d, 1, "lobby poll redraw filtered rows")
	ENV.eq(d[1].raw_label, "Олексій", "lobby Cyrillic query matches Олексій")
	ENV.eq(d[1].channel, "steam", "lobby steam row channel")
	ENV.eq(d[1].label, "Олексій (Steam)", "lobby steam row suffix")
	-- query filter + no match
	S.lobby_search_active = true
	ENV.search_set_query("bob")
	ENV.call("game_lobby_filter_all")
	d = ENV.LIST.drawn
	ENV.eq(#d, 1, "lobby ASCII query narrows to Bob")
	ENV.eq(d[1].raw_label, "Bob", "lobby bob match")
	ENV.eq(d[1].channel, "epic", "lobby Bob epic channel")
	ENV.eq(d[1].label, "Bob (Epic)", "lobby Bob epic suffix")
	ENV.search_set_query("zzz")
	ENV.call("game_lobby_filter_all")
	d = ENV.LIST.drawn
	ENV.eq(#d, 1, "lobby no-match placeholder row")
	ENV.eq(d[1].label, "No friends match your search", "lobby no-match message EN")
	ENV.eq(d[1].disabled, true, "lobby no-match row disabled")
	ENV.search_set_query("文")
	ENV.call("game_lobby_filter_all")
	d = ENV.LIST.drawn
	ENV.eq(#d, 1, "lobby CJK query narrows list")
	ENV.eq(d[1].raw_label, "陳文明", "lobby CJK query matches 陳文明")
	-- combined filter + search: F2 steam then CJK query -> no match
	ENV.search_set_query("")
	ENV.call("game_lobby_filter_steam")
	d = ENV.LIST.drawn
	ENV.eq(#d, 2, "lobby steam filter shows 2 steam rows")
	ENV.eq(d[1].channel, "steam", "lobby steam filtered row 1")
	ENV.eq(d[2].channel, "steam", "lobby steam filtered row 2")
	ENV.search_set_query("陳")
	ENV.call("game_lobby_filter_all")
	ENV.search_set_query("")
	ENV.call("game_lobby_filter_epic")
	ENV.eq(#ENV.LIST.drawn, 2, "lobby epic filter shows 2 epic rows")
	ENV.call("game_lobby_filter_steam")
	ENV.eq(#ENV.LIST.drawn, 2, "lobby back to steam filter")
	-- zero matching rows in a filter with no query -> filter-empty message
	FRIENDS = {}
	ENV.call("game_lobby_filter_steam")
	d = ENV.LIST.drawn
	ENV.eq(#d, 1, "lobby filter-empty row")
	ENV.eq(d[1].label, "No friends in this filter (F1: all)", "lobby filter-empty message EN")
	-- Ukrainian language
	CFG.language = "uk"
	ENV.call("game_lobby_show_invite")
	ENV.eq(H.search_begin[#H.search_begin].placeholder, "Пошук друзів...", "lobby uk search placeholder")
	S.lobby_search_active = true
	ENV.search_set_query("zzz")
	ENV.call("game_lobby_filter_all")
	ENV.eq(ENV.LIST.drawn[1].label, "Немає друзів за запитом", "lobby uk no-match message")
	ENV.search_set_query("")
	ENV.call("game_lobby_filter_steam")
	ENV.eq(ENV.LIST.drawn[1].label, "Немає друзів за фільтром (F1 — усі)", "lobby uk filter-empty message")
	CFG.language = "auto"
	-- show_main ends the search box and kills the poll thread
	local tid = S.lobby_search_thread
	ENV.truthy(tid ~= nil and tid ~= -1, "lobby poll thread running before show_main")
	local ends0 = #H.search_end
	ENV.call("game_lobby_show_main")
	ENV.eq(S.lobby_search_active, false, "show_main deactivates lobby search")
	ENV.eq(S.lobby_search_thread, -1, "show_main clears lobby search thread id")
	ENV.eq(#H.search_end, ends0 + 1, "show_main ends lobby search overlay")
	ENV.eq(H.search.active, false, "lobby search overlay hidden after show_main")
	local killed = false
	for _, id in ipairs(H.killed_threads) do
		if id == tid then killed = true end
	end
	ENV.eq(killed, true, "show_main kills the lobby poll thread")
	-- cleanup also ends the search box + poll thread
	ENV.call("game_lobby_show_invite")
	local tid2 = S.lobby_search_thread
	ENV.truthy(tid2 ~= nil and tid2 ~= -1, "show_invite restarts lobby poll thread")
	ENV.eq(S.lobby_search_active, true, "show_invite reactivates lobby search")
	ends0 = #H.search_end
	ENV.call("game_lobby_cleanup")
	ENV.eq(S.lobby_search_active, false, "cleanup deactivates lobby search")
	ENV.eq(S.lobby_search_thread, -1, "cleanup clears lobby search thread id")
	ENV.eq(#H.search_end, ends0 + 1, "cleanup ends lobby search overlay")
	killed = false
	for _, id in ipairs(H.killed_threads) do
		if id == tid2 then killed = true end
	end
	ENV.eq(killed, true, "cleanup kills the lobby poll thread")
end

function TESTS.colors_and_hint_gating()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = false
	CONF.steam_available = true
	CONF.eos_available = true
	CONF.epic_available = true
	-- row colours: grey idle rows, dark purple selected, main purple in-game, black selected
	ENV.eq(ENV.call("Sr4_filter_has_both"), true, "both backends available")
	ENV.call("Sr4_apply_colors")
	local c = ENV.getg("COLOR_ONLINE_UNSELECTED")
	ENV.eq(c.R, 190/255, "online unselected R grey 190")
	ENV.eq(c.G, 190/255, "online unselected G grey 190")
	ENV.eq(c.B, 190/255, "online unselected B grey 190")
	c = ENV.getg("COLOR_ONLINE_SELECTED")
	ENV.eq(c.R, 86/255, "online selected R dark purple 86")
	ENV.eq(c.G, 19/255, "online selected G dark purple 19")
	ENV.eq(c.B, 108/255, "online selected B dark purple 108")
	c = ENV.getg("COLOR_JOINABLE_UNSELECTED")
	ENV.eq(c.R, 148/255, "joinable unselected R main purple 148")
	ENV.eq(c.G, 0, "joinable unselected G 0")
	ENV.eq(c.B, 197/255, "joinable unselected B main purple 197")
	c = ENV.getg("COLOR_JOINABLE_SELECTED")
	ENV.eq(c.R, 0, "joinable selected R black")
	ENV.eq(c.G, 0, "joinable selected G black")
	ENV.eq(c.B, 0, "joinable selected B black")
	-- native hint data: Esc always; F1/F2/F3 only when allow_filter and both backends
	local h = ENV.call("Sr4_invite_hint_data", false)
	ENV.eq(#h, 1, "filter not allowed -> Esc only")
	ENV.eq(h[1][1], CTRL_MENU_BUTTON_B, "Esc hint ctrl")
	ENV.eq(h[1][2], "MENU_BACK", "Esc hint tag")
	ENV.eq(h[1][3], nil, "Esc hint has no explicit PC key text")
	h = ENV.call("Sr4_invite_hint_data", true)
	ENV.eq(#h, 4, "both backends + filter allowed -> 4 hints")
	ENV.eq(h[2][1], CTRL_BUTTON_X, "F1 ctrl X")
	ENV.eq(h[2][2], "ALL", "F1 label ALL")
	ENV.eq(h[2][3], "F1", "F1 explicit PC key text")
	ENV.eq(h[3][1], CTRL_BUTTON_Y, "F2 ctrl Y")
	ENV.eq(h[3][2], "STEAM", "F2 label STEAM")
	ENV.eq(h[3][3], "F2", "F2 explicit PC key text")
	ENV.eq(h[4][1], CTRL_BUTTON_LB, "F3 ctrl LB")
	ENV.eq(h[4][2], "EPIC", "F3 label EPIC")
	ENV.eq(h[4][3], "F3", "F3 explicit PC key text")
	CFG.language = "uk"
	h = ENV.call("Sr4_invite_hint_data", true)
	ENV.eq(h[2][2], "УСІ", "uk F1 label")
	ENV.eq(h[3][2], "STEAM", "uk F2 label")
	ENV.eq(h[4][2], "EPIC", "uk F3 label")
	ENV.eq(h[2][3], "F1", "uk F1 PC key text")
	CFG.language = "auto"
	ENV.call("Sr4_apply_colors")
	c = ENV.getg("COLOR_ONLINE_UNSELECTED")
	ENV.eq(c.R, 190/255, "uk apply_colors preserves greys")
	-- F1/F2/F3 hints are always shown when filters are allowed, even with one backend
	CONF.epic_available = false
	ENV.eq(ENV.call("Sr4_filter_has_both"), false, "only Steam available (informational)")
	ENV.eq(#ENV.call("Sr4_invite_hint_data", true), 4, "only Steam -> still shows F1/F2/F3 hints")
	CONF.steam_available = false
	CONF.epic_available = true
	ENV.eq(ENV.call("Sr4_filter_has_both"), false, "only Epic available (informational)")
	ENV.eq(#ENV.call("Sr4_invite_hint_data", true), 4, "only Epic -> still shows F1/F2/F3 hints")
	CONF.steam_mode = true
	CONF.steam_available = true
	ENV.eq(ENV.call("Sr4_filter_has_both"), false, "steam mode never has both backends")
	ENV.eq(#ENV.call("Sr4_invite_hint_data", true), 4, "steam mode -> still shows F1/F2/F3 hints")
	-- row invite_flags mapping and suffix
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CONF.epic_available = true
	local S = ENV.getg("Sr4_state")
	S.invite_channel = "steam"
	FRIENDS = {
		{ name = "Joinable", tag = "1", online = true, playing = false, joinable = true, has_connect = true },
		{ name = "Playing", tag = "2", online = true, playing = true, joinable = false },
		{ name = "Idle", tag = "3", online = true, playing = false, joinable = false },
		{ name = "Off", tag = "4", online = false },
	}
	CONF.pc_epicstore = false
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.call("pause_invite_friends_do_responder")
	local d = ENV.LIST.drawn
	ENV.eq(#d, 3, "steam invite list keeps online/playing/joinable only")
	local by = {}
	for i = 1, #d do by[d[i].raw_label] = d[i] end
	ENV.eq(by.Joinable.invite_flags, 7, "joinable friend flags 7 (purple)")
	ENV.eq(by.Playing.invite_flags, 3, "playing friend flags 3 (purple)")
	ENV.eq(by.Idle.invite_flags, 1, "online idle friend flags 1 (grey)")
	ENV.eq(by.Off, nil, "offline friend excluded from invite list")
	-- join list: only joinable + has_connect, flags 7
	pause_init(ENV.getg("COOP_ONLINE_JOIN_LIST"))
	ENV.call("pause_invite_friends_do_responder")
	d = ENV.LIST.drawn
	ENV.eq(#d, 1, "steam join list keeps only joinable + has_connect")
	ENV.eq(d[1].raw_label, "Joinable", "joinable row present")
	ENV.eq(d[1].invite_flags, 7, "join list row flags 7")
	-- epic invite rows get flags from the same mapping
	EPIC_REMOTE = {
		{ name = "EpicJoin", epic_id = "e1", online = true, joinable = true },
		{ name = "EpicIdle", epic_id = "e2", online = true, playing = false, joinable = false },
		{ name = "EpicPlay", epic_id = "e3", online = true, playing = true, joinable = false },
	}
	S.invite_channel = "epic"
	CONF.pc_epicstore = true
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.call("pause_invite_friends_do_responder")
	d = ENV.LIST.drawn
	ENV.eq(#d, 6, "combined invite list has 3 Epic bridge rows + 3 Steam rows")
	by = {}
	for i = 1, #d do by[d[i].raw_label] = d[i] end
	ENV.eq(by.EpicJoin.invite_flags, 7, "epic joinable flags 7")
	ENV.eq(by.EpicPlay.invite_flags, 3, "epic playing flags 3")
	ENV.eq(by.EpicIdle.invite_flags, 1, "epic online idle flags 1")
	ENV.eq(by.EpicJoin.label, "EpicJoin (Epic)", "epic label suffix")
	ENV.eq(by.EpicJoin.channel, "epic", "epic row channel")
	ENV.eq(by.Joinable.channel, "steam", "steam rows merged into invite list")
	ENV.eq(by.Off, nil, "offline Steam friend still excluded")
	-- filter updates only hide the crumb and never write text_crumb
	ENV.HEADER:set_crumb("OLD")
	H.crumbs = {}
	ENV.call("Sr4_update_filter_crumb", true, "all")
	ENV.eq(#H.crumbs, 0, "filter update never calls set_crumb")
	ENV.eq(ENV.HEADER.crumb, "OLD", "filter update leaves existing crumb text alone")
	ENV.eq(ENV.obj_prop("text_crumb", "visible")[1], false, "filter update hides text_crumb")
end

function TESTS.hint_mouse_click_merged()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CONF.eos_available = true
	CONF.epic_available = true
	local S = ENV.getg("Sr4_state")
	EPIC_REMOTE = { { name = "E1", epic_id = "eid1", online = true, joinable = true } }
	FRIENDS = { { name = "S1", tag = "101", online = true, joinable = true, has_connect = true } }
	pause_init(ENV.getg("COOP_ONLINE_JOIN_LIST"))
	ENV.call("pause_invite_friends_do_responder")
	ENV.eq(#H.gamercard, 0, "no gamercard when merged join list builds")
	-- mouse click on native hint 3 (F2 STEAM) filters the merged list, no gamercard
	ENV.hint_targets[801] = 3
	ENV.call("pause_invite_friends_mouse_click", 0, 801)
	ENV.eq(S.list_filter, "steam", "hint F2 click filters to Steam")
	ENV.eq(#ENV.LIST.drawn, 1, "steam hint click narrows list")
	ENV.eq(ENV.LIST.drawn[1].channel, "steam", "steam hint click row steam")
	ENV.eq(#H.gamercard, 0, "hint click never shows gamercard")
	-- hint 4 (F3 EPIC) filters to Epic
	ENV.hint_targets[802] = 4
	ENV.call("pause_invite_friends_mouse_click", 0, 802)
	ENV.eq(S.list_filter, "epic", "hint F3 click filters to Epic")
	ENV.eq(#ENV.LIST.drawn, 1, "epic hint click narrows list")
	ENV.eq(ENV.LIST.drawn[1].channel, "epic", "epic hint click row epic")
	-- hint 2 (F1 ALL) restores both
	ENV.hint_targets[803] = 2
	ENV.call("pause_invite_friends_mouse_click", 0, 803)
	ENV.eq(S.list_filter, "all", "hint F1 click restores all")
	ENV.eq(#ENV.LIST.drawn, 2, "all rows restored")
	-- hint 1 (Esc BACK) pops the screen
	ENV.hint_targets[804] = 1
	ENV.call("pause_invite_friends_mouse_click", 0, 804)
	ENV.truthy(ENV.has_transition("pop", 1), "Esc hint click pops screen")
	ENV.eq(#H.gamercard, 0, "no gamercard from any hint")
	-- combined invite list also has the 4 hints; clicking F2 filters it too
	S.invite_channel = "steam"
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.call("pause_invite_friends_do_responder")
	ENV.eq(#ENV.HINTBAR.hints, 4, "combined invite list hint bar has four entries")
	ENV.clear_events()
	ENV.hint_targets[805] = 3
	S.list_filter = "all"
	ENV.call("pause_invite_friends_mouse_click", 0, 805)
	ENV.eq(S.list_filter, "steam", "hint 3 click on combined invite list filters to Steam")
	ENV.eq(#ENV.LIST.drawn, 1, "combined invite list narrowed to steam row")
	ENV.eq(ENV.LIST.drawn[1].channel, "steam", "combined invite filtered row steam")
	ENV.eq(#H.gamercard, 0, "no gamercard on combined invite list hint click")
	ENV.eq(#H.pops, 0, "no pop on filter hint")
	ENV.eq(#H.locks, 0, "no lock change on filter hint")
	ENV.hint_targets[806] = 2
	ENV.call("pause_invite_friends_mouse_click", 0, 806)
	ENV.eq(S.list_filter, "all", "hint 2 click on combined invite list restores all")
	ENV.eq(#ENV.LIST.drawn, 2, "combined invite rows restored")
end

-- SR4 Fix: regular Options -> SR4 FIX submenu (language / subtitles / startup).
local OPTIONS_MENU = { "pause_menu_common.lua", "pause_options_menu.lua" }
local OPTIONS_DIFF = { "pause_menu_common.lua", "pause_options_difficulty.lua" }

local function load_options_menu()
	ENV.load(OPTIONS_MENU)
	ENV.reset()
	ENV.reset_widgets()
	ENV.setg("In_pause_menu", true)
end

local function load_options_diff()
	ENV.load(OPTIONS_DIFF)
	ENV.reset()
	ENV.reset_widgets()
	ENV.setg("In_pause_menu", true)
end

function TESTS.options_menu_sr4fix_entry()
	load_options_menu()
	ENV.call("pause_options_menu_init")
	local d = ENV.LIST.drawn
	ENV.eq(#d, 5, "PC options list has 5 rows")
	ENV.eq(d[1].id, 7, "mouse row first")
	ENV.eq(d[5].id, 8, "SR4 FIX row id 8")
	ENV.eq(d[5].type, ENV.getg("TYPE_BUTTON"), "SR4 FIX row is a button")
	ENV.eq(d[5].label, "SR4 FIX", "SR4 FIX label")
	-- activate SR4 FIX row -> pushes pause_options_difficulty with fix flag
	ENV.LIST:set_selection(5)
	ENV.call("options_menu_button_a")
	ENV.eq(ENV.getg("Sr4_state").options_fix_mode, true, "SR4 FIX sets options_fix_mode")
	ENV.truthy(ENV.has_transition("push", "pause_options_difficulty"), "pushes difficulty screen")
	ENV.eq(#H.stack, 1, "stack stores selection id")
	ENV.eq(H.stack[1], 8, "stack stores SR4 FIX id")
	-- regular Gameplay row clears the flag again
	ENV.call("pause_options_menu_init")
	ENV.LIST:set_selection(2)
	ENV.call("options_menu_button_a")
	ENV.eq(ENV.getg("Sr4_state").options_fix_mode, false, "Gameplay clears options_fix_mode")
	ENV.eq(H.stack[2], 3, "Gameplay stores difficulty id")
end

function TESTS.options_fix_screen()
	load_options_diff()
	local S = ENV.getg("Sr4_state")
	S.options_fix_mode = true
	CFG.language = "auto"
	ENV.call("pause_options_difficulty_init")
	local d = ENV.LIST.drawn
	ENV.eq(#d, 3, "SR4 FIX screen has 3 rows")
	ENV.eq(d[1].id, 101, "language row id")
	ENV.eq(d[1].sr4_key, "language", "language row key")
	ENV.eq(d[1].type, TYPE_BUTTON, "language row is native TYPE_BUTTON")
	ENV.eq(d[1].options, nil, "language row has no options")
	ENV.eq(d[1].option_values, nil, "language row has no option_values")
	ENV.eq(d[1].current_value, nil, "language row has no current_value")
	ENV.eq(d[2].sr4_key, "subtitles_en", "subtitles row key")
	ENV.eq(d[2].type, TYPE_TOGGLE, "subtitles row stays a toggle")
	ENV.eq(d[2].current_value, 1, "subtitles default off")
	ENV.eq(d[3].sr4_key, "skip_boot", "skip boot row key")
	ENV.eq(d[3].type, TYPE_TOGGLE, "skip boot row stays a toggle")
	ENV.eq(d[3].current_value, 1, "skip boot default off")
	ENV.eq(ENV.HEADER.text, "SR4 FIX", "header text")
	ENV.eq(#ENV.HINTBAR.hints, 2, "main hints B + X")
	ENV.eq(ENV.HINTBAR.hints[1][1], CTRL_MENU_BUTTON_B, "main hint 1 is B")
	ENV.eq(ENV.HINTBAR.hints[2][1], CTRL_BUTTON_X, "main hint 2 is X")
	local tip = ENV.obj_prop("tool_tip_text", "text_tag")
	ENV.contains(tip and tip[1] or "", "Language:", "language tooltip shown")
	-- nav down moves tooltip to subtitles row
	ENV.call("options_difficulty_nav_down")
	ENV.eq(ENV.LIST:get_selection(), 2, "nav down to subtitles row")
	tip = ENV.obj_prop("tool_tip_text", "text_tag")
	ENV.eq(tip and tip[1], "Subtitles: ON = force English; OFF = native subtitles. Live.", "subtitles tooltip shown")
	-- toggle subtitles ON -> writes sr4fix.ini key subtitles_en=1
	ENV.call("options_difficulty_nav_right")
	ENV.eq(H.cfg_sets[#H.cfg_sets].key, "subtitles_en", "subtitles set key")
	ENV.eq(H.cfg_sets[#H.cfg_sets].value, "1", "subtitles set on")
	ENV.eq(CFG.subtitles_en, "1", "mock cfg updated")
	ENV.eq(ENV.LIST.drawn[2].current_value, 2, "row redrawn ON")
	ENV.eq(ENV.LIST:get_selection(), 2, "selection kept after redraw")
	ENV.eq(H.draws[#H.draws].animate_list, false, "toggle redraw disables intro animation")
	-- nav down to skip startup row, toggle ON
	ENV.call("options_difficulty_nav_down")
	ENV.eq(ENV.LIST:get_selection(), 3, "nav down to skip boot row")
	ENV.call("options_difficulty_nav_right")
	ENV.eq(H.cfg_sets[#H.cfg_sets].key, "skip_boot", "skip boot set key")
	ENV.eq(H.cfg_sets[#H.cfg_sets].value, "1", "skip boot set on")
	ENV.eq(ENV.LIST.drawn[3].current_value, 2, "skip boot redrawn ON")
	-- wrap around: right on last option returns to first (OFF)
	ENV.call("options_difficulty_nav_right")
	ENV.eq(H.cfg_sets[#H.cfg_sets].value, "0", "skip boot toggled off again")
	-- nav up twice to language row: arrows never cycle, write or open dialog
	ENV.call("options_difficulty_nav_up")
	ENV.call("options_difficulty_nav_up")
	ENV.eq(ENV.LIST:get_selection(), 1, "back on language row")
	local lang_sets = #H.cfg_sets
	local draws_before = #H.draws
	for i = 1, 3 do
		ENV.call("options_difficulty_nav_right")
		ENV.call("options_difficulty_nav_left")
	end
	ENV.eq(#H.cfg_sets, lang_sets, "language row arrows never write sr4fix.ini")
	ENV.eq(CFG.language, "auto", "language row arrows do not change cfg")
	ENV.eq(ENV.LIST.drawn[1].type, TYPE_BUTTON, "language row stays TYPE_BUTTON")
	ENV.eq(ENV.LIST.drawn[1].options, nil, "language row still has no options")
	ENV.eq(S.fix_lang_dialog_open, false, "arrows do not open language dialog")
	ENV.eq(#H.dialog_open_many, 0, "arrows never call dialog_box_open_many")
	ENV.eq(H.list_button_a, nil, "arrows never call List:button_a")
	ENV.eq(#H.draws, draws_before, "arrows on language row do not redraw")
	ENV.eq(ENV.LIST:get_selection(), 1, "arrows keep cursor on language row")
	-- mouse left arrow area on LANGUAGE row is a no-op too
	ENV.arrow_targets[901] = "left"
	ENV.call("pause_options_difficulty_mouse_click", 0, 901)
	ENV.eq(#H.cfg_sets, lang_sets, "mouse left arrow on language row never writes")
	ENV.eq(S.fix_lang_dialog_open, false, "mouse left arrow does not open dialog")
	ENV.eq(#H.dialog_open_many, 0, "mouse left arrow never calls dialog_box_open_many")
	ENV.eq(#H.draws, draws_before, "mouse left arrow does not redraw")
	ENV.eq(ENV.LIST:get_selection(), 1, "mouse left arrow keeps cursor on language row")
	ENV.arrow_targets[901] = nil
	-- F1 restore defaults path
	CFG.language = "uk"
	CFG.subtitles_en = "1"
	CFG.skip_boot = "1"
	ENV.call("options_difficulty_button_x")
	ENV.eq(#H.confirm_calls, 1, "F1 opens native reset confirmation dialog")
	ENV.eq(last_dialog().title, "OPTIONS_MENU_DEFAULTS_TITLE", "F1 confirmation uses defaults title")
	ENV.eq(last_dialog().cb, "options_difficulty_revert", "F1 confirmation callback is revert")
	ENV.call("options_difficulty_revert", 1, 0)
	ENV.eq(CFG.language, "uk", "cancel revert keeps values")
	S.fix_lang_dialog_open = true
	ENV.call("options_difficulty_revert", 0, 0)
	ENV.eq(CFG.language, "auto", "revert resets language")
	ENV.eq(CFG.subtitles_en, "0", "revert resets subtitles")
	ENV.eq(CFG.skip_boot, "0", "revert resets skip boot")
	ENV.eq(S.fix_lang_dialog_open, false, "revert clears dialog guard")
	ENV.eq(ENV.LIST:get_selection(), 1, "revert puts cursor on language row")
	ENV.eq(H.draws[#H.draws].animate_list, false, "revert redraw disables intro animation")
	ENV.eq(ENV.LIST.drawn[1].type, TYPE_BUTTON, "revert redraw keeps language row button")
	-- Start pops four screens normally and resets SR4 FIX state (guard + cache)
	ENV.clear_events()
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "language dialog open before Start")
	ENV.eq(H.lang_count_calls, 1, "opening dialog built language cache once")
	ENV.call("options_difficulty_button_start")
	ENV.truthy(ENV.has_transition("pop", 4), "Start pops four screens")
	ENV.eq(#H.misc, 0, "Start never touches pause gameplay options")
	ENV.eq(S.fix_lang_dialog_open, false, "Start clears language dialog guard")
	ENV.eq(S.options_fix_mode, false, "Start clears SR4 FIX mode")
	ENV.eq(S.fix_active, false, "Start clears SR4 FIX active flag")
	-- re-enter SR4 FIX: enter resets dialog guard / cache but builds no entries
	S.options_fix_mode = true
	S.fix_lang_dialog_open = true
	H.lang_count_calls = 3
	ENV.call("pause_options_difficulty_init")
	ENV.eq(S.fix_lang_dialog_open, false, "re-enter resets language dialog guard")
	ENV.eq(S.fix_active, true, "re-enter sets fix_active")
	ENV.eq(H.lang_count_calls, 3, "re-enter itself does not build language entries")
	ENV.eq(#ENV.LIST.drawn, 3, "re-enter shows 3 main rows")
	ENV.eq(ENV.HEADER.text, "SR4 FIX", "re-enter restores header")
	ENV.clear_events()
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "dialog opens after re-enter")
	ENV.eq(H.lang_count_calls, 1, "re-enter cleared language cache (rebuilt on open)")
	ENV.eq(H.lang_code_calls, 10, "rebuild asks 10 language codes")
	ENV.eq(H.lang_name_calls, 10, "rebuild asks 10 native language names")
	-- Esc (B) leaves with single pop and List:button_b while clearing dialog guard
	ENV.clear_events()
	ENV.call("options_difficulty_button_b")
	ENV.truthy(ENV.has_transition("pop", 1), "Esc pops one screen")
	ENV.eq(H.list_button_b, 1, "Esc calls native List:button_b")
	ENV.eq(#H.misc, 0, "fix mode Esc never touches pause gameplay options")
	ENV.eq(S.fix_active, false, "Esc screen leave clears fix_active")
	ENV.eq(S.fix_lang_dialog_open, false, "B screen leave clears dialog guard")
end

function TESTS.options_gameplay_unaffected()
	load_options_diff()
	ENV.getg("Sr4_state").options_fix_mode = false
	ENV.call("pause_options_difficulty_init")
	local d = ENV.LIST.drawn
	ENV.eq(#d, 7, "native PC Gameplay screen keeps 7 rows")
	ENV.eq(d[1].label, "MENU_DIFFICULTY", "native difficulty row intact")
	ENV.eq(d[2].label, "MENU_AIRPLANE_HANDLING", "native airplane row intact")
	-- native nav right writes pause_menu_update_option, not sr4fix.ini
	ENV.call("options_difficulty_nav_right")
	ENV.eq(#H.cfg_sets, 0, "native gameplay toggle never writes sr4fix.ini")
	ENV.eq(H.misc[#H.misc][1], "update_option", "native toggle updates gameplay option")
end

local LANG_TIP_EN = "Language: switches the game's native menus and text immediately."
local LANG_TIP_UK = "Мова: одразу перемикає рідні меню та тексти гри."
local WARN_LANG_EN = "Language: if native menus do not change, restart the game."
local WARN_LANG_UK = "Мова: якщо рідні меню не змінилися, перезапустіть гру."
local SUBS_TIP_EN = "Subtitles: ON = force English; OFF = native subtitles. Live."
local SUBS_TIP_UK = "Субтитри: УВІМК. — англійською; ВИМК. — рідні субтитри. Одразу."
local SKIP_TIP_EN = "Skip startup loading: no logos; menu sooner after a restart."
local SKIP_TIP_UK = "Пропуск стартового завантаження: без логотипів; меню швидше після перезапуску."

function TESTS.options_fix_language_dialog()
	load_options_diff()
	local S = ENV.getg("Sr4_state")
	S.options_fix_mode = true
	CFG.language = "fr"
	ENV.call("pause_options_difficulty_init")
	local d = ENV.LIST.drawn
	ENV.eq(#d, 3, "main list has 3 rows")
	ENV.eq(d[1].type, TYPE_BUTTON, "language row is a button on main list")
	ENV.eq(d[1].options, nil, "language row has no options on main list")
	ENV.eq(d[1].current_value, nil, "language row shows no value on main list")
	ENV.eq(ENV.HEADER.text, "SR4 FIX", "main header")
	ENV.eq(#ENV.HINTBAR.hints, 2, "main hints B + X")
	ENV.eq(ENV.HINTBAR.hints[1][1], CTRL_MENU_BUTTON_B, "main first hint B")
	ENV.eq(ENV.HINTBAR.hints[2][1], CTRL_BUTTON_X, "main second hint X")
	ENV.eq(ENV.obj_prop("tool_tip_text", "text_tag")[1], LANG_TIP_EN, "main language tooltip")
	ENV.eq(S.fix_lang_dialog_open, false, "language dialog guard initially false")
	local ticker = ENV.make_mock_ticker()
	ENV.set_dynamic_global("vdo_newsticker.lua", "Current_ticker", ticker)
	local en_names = { "AUTO (GAME)", "ENGLISH", "FRENCH", "GERMAN", "ITALIAN", "SPANISH", "POLISH", "RUSSIAN", "JAPANESE", "UKRAINIAN" }
	-- arrows on LANGUAGE row are no-ops and never open the dialog
	ENV.clear_events()
	for i = 1, 5 do
		ENV.call("options_difficulty_nav_right")
		ENV.call("options_difficulty_nav_left")
	end
	ENV.eq(#H.cfg_sets, 0, "language row arrows never write")
	ENV.eq(CFG.language, "fr", "language row arrows never change cfg")
	ENV.eq(S.fix_lang_dialog_open, false, "arrows never open language dialog")
	ENV.eq(#H.dialog_open_many, 0, "arrows never call dialog_box_open_many")
	ENV.eq(H.list_button_a, nil, "arrows never call List:button_a")
	ENV.eq(ENV.LIST:get_selection(), 1, "arrows keep cursor on language row")
	ENV.eq(#H.draws, 0, "arrows on language row do not redraw")
	-- mouse left arrow click on LANGUAGE row is also a no-op
	ENV.arrow_targets[901] = "left"
	ENV.call("pause_options_difficulty_mouse_click", 0, 901)
	ENV.eq(#H.cfg_sets, 0, "mouse left arrow on language row never writes")
	ENV.eq(S.fix_lang_dialog_open, false, "mouse left arrow does not open dialog")
	ENV.eq(#H.dialog_open_many, 0, "mouse left arrow never calls dialog_box_open_many")
	ENV.eq(ENV.LIST:get_selection(), 1, "mouse left arrow keeps cursor on language row")
	ENV.arrow_targets[901] = nil

	-- Enter/A opens the native Vdo_dialog window with all 10 localized
	-- language labels as compact-wide 0x81 blobs
	ENV.simulate_label_blob = true
	local blob_header = ENV.make_label_blob("LANGUAGE")
	local blob_body = ENV.make_label_blob("Choose the interface language.")
	ENV.clear_events()
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "Enter opens language dialog guard")
	ENV.eq(#H.dialog_open_many, 1, "Enter calls dialog_box_open_many once")
	ENV.eq(H.list_button_a, 1, "Enter calls native List:button_a once")
	ENV.eq(#H.transitions, 0, "language dialog stays in same document (no push/pop)")
	ENV.eq(#H.stack, 0, "language dialog does not touch menu stack")
	ENV.eq(#H.cfg_sets, 0, "opening language dialog writes nothing")
	ENV.eq(#H.draws, 0, "opening language dialog does not redraw main list")
	ENV.eq(H.lang_count_calls, 1, "opening dialog builds language entries once")
	ENV.eq(H.lang_code_calls, 10, "opening dialog asks 10 language codes")
	ENV.eq(H.lang_name_calls, 10, "opening dialog asks 10 native names (localized before use)")
	local rec = H.dialog_open_many[1]
	ENV.eq(rec.header, blob_header, "dialog header is localized LANGUAGE blob")
	ENV.eq(rec.body, blob_body, "dialog body is localized instruction blob")
	ENV.eq(rec.callback, "Sr4_fix_lang_dialog_cb", "dialog callback name")
	ENV.eq(rec.default, 2, "dialog default is configured fr index-1")
	ENV.eq(rec.priority, DIALOG_PRIORITY_ACTION, "dialog priority ACTION")
	ENV.eq(#rec.labels, 10, "dialog receives 10 language labels")
	for i = 1, 10 do
		ENV.eq(rec.labels[i], ENV.make_label_blob(en_names[i]), "dialog label " .. i .. " compact-wide blob")
	end
	ENV.eq(#H.dialog_creates, 1, "open_many routes one native dialog create")
	local cre = H.dialog_creates[1]
	ENV.eq(cre.handle, rec.handle, "open_many returns native handle")
	ENV.eq(cre.header, blob_header, "native create header blob")
	ENV.eq(cre.body, blob_body, "native create body blob")
	ENV.eq(cre.callback, "Sr4_fix_lang_dialog_cb", "native create callback")
	ENV.eq(cre.priority, DIALOG_PRIORITY_ACTION, "native create priority")
	ENV.eq(cre.is_confirmation, false, "native create not confirmation")
	ENV.eq(cre.is_spinner, false, "native create not spinner")
	ENV.eq(cre.option_count, 4, "native create receives first four labels")
	for i = 1, 4 do
		ENV.eq(cre.options[i], ENV.make_label_blob(en_names[i]), "native option " .. i .. " blob")
	end
	ENV.eq(cre.default, 2, "native create default index")
	ENV.eq(cre.is_close_on_death, true, "native create close on death")
	ENV.eq(cre.is_close_on_damage, false, "native create not close on damage")
	ENV.eq(cre.is_close_on_mission_end, true, "native create close on mission end")
	ENV.eq(cre.back_option, -1, "native create back option -1")
	ENV.eq(#H.dialogs, 1, "native create recorded as one dialog")
	ENV.eq(ENV.HEADER.text, "SR4 FIX", "screen header unchanged by opening dialog")
	ENV.eq(#ENV.LIST.drawn, 3, "main list unchanged by opening dialog")
	-- double Enter / row click while dialog guard is up is ignored
	ENV.call("options_difficulty_button_a")
	ENV.call("options_difficulty_button_a")
	ENV.eq(#H.dialog_open_many, 1, "double Enter guarded while language dialog open")
	ENV.eq(#H.dialog_creates, 1, "double Enter creates no second native dialog")
	ENV.eq(S.fix_lang_dialog_open, true, "guard stays set after double Enter")
	ENV.button_targets[905] = 1
	ENV.call("pause_options_difficulty_mouse_click", 0, 905)
	ENV.eq(#H.dialog_open_many, 1, "mouse row click guarded while language dialog open")
	ENV.eq(S.fix_lang_dialog_open, true, "guard stays set after guarded row click")
	ENV.button_targets[905] = nil
	ENV.simulate_label_blob = false

	-- cancel callback (-1) clears the guard, writes nothing, allows reopen
	ENV.clear_events()
	ENV.call("Sr4_fix_lang_dialog_cb", -1, 1)
	ENV.eq(S.fix_lang_dialog_open, false, "cancel clears language dialog guard")
	ENV.eq(#H.cfg_sets, 0, "cancel writes nothing")
	ENV.eq(CFG.language, "fr", "cancel leaves cfg language untouched")
	ENV.eq(#H.draws, 0, "cancel does not redraw")
	ENV.eq(#H.transitions, 0, "cancel stays on SR4 FIX")
	ENV.eq(#H.dialogs, 0, "cancel shows no dialog")
	ENV.eq(#H.threads, 0, "cancel schedules nothing")
	-- reopen after cancel; cache hit does not rebuild entries
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "reopened language dialog after cancel")
	ENV.eq(#H.dialog_open_many, 1, "reopen calls dialog_box_open_many once")
	ENV.eq(H.lang_count_calls, nil, "reopen hits cached language entries")
	ENV.eq(H.lang_code_calls, nil, "reopen reuses cached language codes")
	ENV.eq(H.lang_name_calls, nil, "reopen reuses cached language names")
	local rec2 = H.dialog_open_many[1]
	ENV.eq(rec2.header, "LANGUAGE", "reopened dialog header")
	ENV.eq(rec2.body, "Choose the interface language.", "reopened dialog body")
	ENV.eq(rec2.default, 2, "reopened dialog default still configured fr")
	ENV.eq(#rec2.labels, 10, "reopened dialog keeps 10 labels")
	ENV.eq(rec2.labels[1], ENV.make_label_blob("AUTO (GAME)"), "reopened dialog auto label (cached blob)")
	ENV.eq(rec2.labels[3], ENV.make_label_blob("FRENCH"), "reopened dialog fr label localized (not FRANÇAIS)")
	ENV.eq(rec2.labels[3], rec.labels[3], "reopened dialog reuses cached encoded label")
	ENV.eq(rec2.labels[8], ENV.make_label_blob("RUSSIAN"), "reopened dialog ru label localized")
	ENV.eq(rec2.labels[10], ENV.make_label_blob("UKRAINIAN"), "reopened dialog uk label localized")
	ENV.eq(ENV.HEADER.text, "SR4 FIX", "reopen keeps SR4 FIX screen header")
	ENV.eq(#H.cfg_sets, 0, "reopen writes nothing")
	ENV.call("Sr4_fix_lang_dialog_cb", 10, 0)
	ENV.eq(S.fix_lang_dialog_open, false, "out-of-range result clears guard")
	ENV.eq(#H.cfg_sets, 0, "out-of-range result writes nothing")
	ENV.eq(#H.draws, 0, "out-of-range result does not redraw")
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "reopened after out-of-range result")
	ENV.call("Sr4_fix_lang_dialog_cb", nil, 0)
	ENV.eq(S.fix_lang_dialog_open, false, "nil result clears guard")
	ENV.eq(#H.cfg_sets, 0, "nil result writes nothing")
	-- unchanged selection (fr -> fr): closes guard, skips write/redraw/ticker/probe
	ENV.clear_events()
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "dialog open before unchanged confirm")
	ENV.eq(H.lang_count_calls, nil, "unchanged reopen still uses cache")
	ENV.clear_events()
	ENV.call("Sr4_fix_lang_dialog_cb", 2, 0)
	ENV.eq(S.fix_lang_dialog_open, false, "unchanged confirm clears guard")
	ENV.eq(#H.cfg_sets, 0, "unchanged confirm skips sr4fix_cfg_set")
	ENV.eq(CFG.language, "fr", "unchanged confirm keeps cfg")
	ENV.eq(#H.draws, 0, "unchanged confirm skips redraw")
	ENV.eq(ticker.build_calls, 0, "unchanged confirm skips ticker rebuild")
	ENV.eq(H.lang_live_calls, nil, "unchanged confirm skips live-switch probe")
	ENV.eq(#H.dialogs, 0, "unchanged confirm shows no warning")
	ENV.eq(#H.threads, 0, "unchanged confirm schedules no relayout")
	ENV.eq(#H.transitions, 0, "unchanged confirm stays on SR4 FIX")

	-- localized dialog + live change via sr4fix_trl bridge: the entry cache is
	-- cleared on screen enter, so re-enter after installing the bridge table
	ENV.trl = {
		["SR4 FIX"] = { fr = "SR4 FIX FR", de = "SR4 FIX DE" },
		["LANGUAGE"] = { fr = "LANGUE", de = "SPRACHE" },
		["Choose the interface language."] = { fr = "Choisissez la langue de l'interface.", de = "Wählen Sie die Sprache der Oberfläche." },
		["DEFAULT SUBTITLES"] = { fr = "SOUS-TITRES", de = "UNTERTITEL" },
		["SKIP STARTUP LOADING"] = { fr = "CHARGEMENT", de = "LADEVORGANG" },
		["OFF"] = { fr = "NON", de = "AUS" },
		["ON"] = { fr = "OUI", de = "EIN" },
		["AUTO (GAME)"] = { fr = "AUTO (JEU)", de = "AUTO (SPIEL)" },
		["ENGLISH"] = { fr = "ANGLAIS", de = "ENGLISCH" },
		["FRENCH"] = { fr = "FRANÇAIS", de = "FRANZÖSISCH" },
		["GERMAN"] = { fr = "ALLEMAND", de = "DEUTSCH" },
		["ITALIAN"] = { fr = "ITALIEN", de = "ITALIENISCH" },
		["SPANISH"] = { fr = "ESPAGNOL", de = "SPANISCH" },
		["POLISH"] = { fr = "POLONAIS", de = "POLNISCH" },
		["RUSSIAN"] = { fr = "RUSSE", de = "RUSSISCH" },
		["JAPANESE"] = { fr = "JAPONAIS", de = "JAPANISCH" },
		["UKRAINIAN"] = { fr = "UKRAINIEN", de = "UKRAINISCH" },
		[LANG_TIP_EN] = { fr = "Langue : change immédiatement les menus et textes natifs du jeu.", de = "Sprache: schaltet die nativen Menüs und Texte der Sprache sofort um." },
		[WARN_LANG_EN] = { fr = "Langue : si les menus natifs ne changent pas, redémarrez le jeu.", de = "Sprache: Falls sich die nativen Menüs nicht ändern, starten Sie das Spiel neu." },
		[SUBS_TIP_EN] = { fr = "Sous-titres : force l'anglais.", de = "Untertitel: EIN = Englisch erzwingen." },
		[SKIP_TIP_EN] = { fr = "Démarrage : saute les logos.", de = "Startladevorgang: keine Logos." },
		["Could not save the SR4 Fix setting to sr4fix.ini. Check that the game folder is writable."] = { fr = "Échec d'enregistrement du réglage SR4 Fix dans sr4fix.ini.", de = "SR4 Fix-Einstellung konnte nicht in sr4fix.ini gespeichert werden." },
		["Could not save the SR4 Fix defaults to sr4fix.ini. Check that the game folder is writable."] = { fr = "Échec d'enregistrement des valeurs par défaut SR4 Fix dans sr4fix.ini.", de = "SR4 Fix-Standardwerte konnten nicht in sr4fix.ini gespeichert werden." },
	}
	CFG.language = "fr"
	ENV.call("pause_options_difficulty_init")
	ENV.eq(ENV.HEADER.text, "SR4 FIX FR", "screen enter with bridge localizes header")
	ENV.clear_events()
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "language dialog reopened for localized confirm")
	ENV.eq(#H.dialog_open_many, 1, "localized reopen called dialog_box_open_many once")
	ENV.eq(H.lang_count_calls, 1, "bridge re-enter rebuilt language cache once")
	local rec3 = H.dialog_open_many[1]
	ENV.eq(rec3.header, "LANGUE", "bridge localizes dialog header")
	ENV.eq(rec3.body, "Choisissez la langue de l'interface.", "bridge localizes dialog body")
	ENV.eq(#rec3.labels, 10, "bridge dialog passes 10 labels")
	ENV.eq(rec3.labels[1], "AUTO (JEU)", "bridge localizes dialog auto label")
	ENV.eq(rec3.labels[2], "ANGLAIS", "bridge localizes English label")
	ENV.eq(rec3.labels[3], "FRANÇAIS", "bridge localizes French label")
	ENV.eq(rec3.labels[4], "ALLEMAND", "bridge localizes German label")
	ENV.eq(rec3.labels[8], "RUSSE", "bridge localizes Russian label")
	ENV.eq(rec3.labels[10], "UKRAINIEN", "bridge localizes Ukrainian label")
	ENV.eq(rec3.default, 2, "localized reopen default fr index-1")
	ENV.clear_events()
	ENV.call("Sr4_fix_lang_dialog_cb", 3, 0)
	ENV.eq(S.fix_lang_dialog_open, false, "confirm clears language dialog guard")
	ENV.eq(#H.cfg_sets, 1, "confirm writes exactly once")
	ENV.eq(H.cfg_sets[1].key, "language", "confirm writes language key")
	ENV.eq(H.cfg_sets[1].value, "de", "confirm writes de code")
	ENV.eq(CFG.language, "de", "cfg updated to de")
	ENV.eq(ENV.HEADER.text, "SR4 FIX DE", "header redrawn in German")
	local rd = ENV.LIST.drawn
	ENV.eq(#rd, 3, "confirm redraws 3 main rows")
	ENV.eq(rd[1].type, TYPE_BUTTON, "confirm redraw keeps language row TYPE_BUTTON")
	ENV.eq(rd[1].label, "SPRACHE", "language row label DE")
	ENV.eq(rd[1].options, nil, "language row still has no options")
	ENV.eq(rd[1].current_value, nil, "language row still has no current_value")
	ENV.eq(rd[2].label, "UNTERTITEL", "subtitles row label DE")
	ENV.eq(rd[3].label, "LADEVORGANG", "skip boot row label DE")
	ENV.eq(rd[2].options[1], "AUS", "OFF option DE")
	ENV.eq(rd[2].options[2], "EIN", "ON option DE")
	ENV.eq(ENV.LIST:get_selection(), 1, "confirm returns selection to row 1")
	ENV.eq(ENV.obj_prop("tool_tip_text", "text_tag")[1], ENV.trl[LANG_TIP_EN].de, "confirm redraws localized tooltip")
	ENV.eq(H.draws[#H.draws].animate_list, false, "confirm redraw disables intro animation")
	ENV.eq(H.draws[#H.draws].extra[3], false, "confirm draw_items 7th arg false")
	ENV.eq(#H.dialogs, 0, "confirm without save failure shows no warning")
	ENV.eq(#H.transitions, 0, "confirm stays on SR4 FIX")
	ENV.eq(ticker.build_calls, 1, "confirm rebuilds news ticker once after live switch")
	ENV.eq(H.lang_live_calls, 1, "confirm probes live switch once")
	ENV.eq(#H.threads, 0, "unchanged epoch schedules no deferred relayout")
	-- change invalidated the language cache: next open shows German labels
	ENV.clear_events()
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "dialog reopened after language change")
	ENV.eq(H.lang_count_calls, 1, "changed language invalidated cache (rebuilt once)")
	ENV.eq(H.lang_code_calls, 10, "rebuilt cache asks 10 codes")
	ENV.eq(H.lang_name_calls, 10, "rebuilt cache asks 10 names")
	local rec4 = H.dialog_open_many[1]
	ENV.eq(rec4.header, "SPRACHE", "German dialog header")
	ENV.eq(rec4.body, "Wählen Sie die Sprache der Oberfläche.", "German dialog body")
	ENV.eq(rec4.labels[1], "AUTO (SPIEL)", "German dialog auto label")
	ENV.eq(rec4.labels[2], "ENGLISCH", "German dialog English label")
	ENV.eq(rec4.labels[4], "DEUTSCH", "German dialog German label")
	ENV.eq(rec4.labels[8], "RUSSISCH", "German dialog Russian label")
	ENV.eq(rec4.labels[10], "UKRAINISCH", "German dialog Ukrainian label")
	ENV.eq(rec4.default, 3, "German dialog default de index-1")
	-- unchanged selection with bridge still skips write/redraw/ticker/probe
	ENV.clear_events()
	ENV.call("Sr4_fix_lang_dialog_cb", 3, 0)
	ENV.eq(S.fix_lang_dialog_open, false, "bridge unchanged confirm clears guard")
	ENV.eq(#H.cfg_sets, 0, "bridge unchanged confirm writes nothing")
	ENV.eq(#H.draws, 0, "bridge unchanged confirm does not redraw")
	ENV.eq(ticker.build_calls, 1, "bridge unchanged confirm skips ticker")
	ENV.eq(H.lang_live_calls, nil, "bridge unchanged confirm skips live probe")
	ENV.eq(#H.dialogs, 0, "bridge unchanged confirm shows no warning")

	-- saved but live engine switch failed: redraw first, then one localized
	-- restart-required warning dialog from sr4fix_lang_live_ok() == false
	CONF.lang_live_ok = false
	ENV.clear_events()
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "dialog open before live-fail confirm")
	ENV.eq(H.lang_count_calls, nil, "live-fail reopen hits cache")
	ENV.eq(#H.dialog_open_many, 1, "live-fail path dialog open recorded")
	ENV.eq(H.dialog_open_many[1].default, 3, "live-fail dialog default de")
	ENV.clear_events()
	ENV.call("Sr4_fix_lang_dialog_cb", 2, 0)
	ENV.eq(S.fix_lang_dialog_open, false, "live-fail confirm clears guard")
	ENV.eq(#H.cfg_sets, 1, "live-fail confirm writes once")
	ENV.eq(H.cfg_sets[1].key, "language", "live-fail confirm key")
	ENV.eq(H.cfg_sets[1].value, "fr", "live-fail confirm value")
	ENV.eq(CFG.language, "fr", "live-fail confirm cfg updated fr")
	ENV.eq(ENV.HEADER.text, "SR4 FIX FR", "live-fail confirm redraws header first")
	ENV.eq(#H.dialogs, 1, "live-fail confirm shows one warning dialog")
	ENV.eq(last_dialog().title, "MENU_TITLE_WARNING", "live-fail warning title")
	ENV.eq(last_dialog().body, ENV.trl[WARN_LANG_EN].fr, "live-fail warning body localized FR")
	ENV.eq(H.lang_live_calls, 1, "live-fail path queries sr4fix_lang_live_ok once")
	ENV.eq(ticker.build_calls, 2, "live-fail confirm with saved setting rebuilds ticker once")
	local lf_i, lf_prev = last_dialog_event(1)
	ENV.truthy(lf_i ~= nil, "live-fail warning event recorded")
	ENV.eq(H.events[lf_i].name, "dialog_message", "live-fail event is dialog_message")
	ENV.eq(lf_prev.name, "draw_items", "redraw immediately before live-fail warning")
	ENV.eq(lf_prev.animate_list, false, "live-fail warning redraw disables intro animation")
	ENV.eq(has_event_after(lf_i, "draw_items"), false, "no redraw while live-fail warning open")
	CONF.lang_live_ok = true

	-- save failure: redraw happens first, then localized warning dialog; a
	-- simultaneous live-switch failure must not add a second dialog
	CONF.cfg_save_ok = false
	CONF.lang_live_ok = false
	ENV.clear_events()
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "dialog open before save failure confirm")
	ENV.eq(H.lang_count_calls, 1, "save-fail reopen rebuilt cache after live-fail change")
	ENV.eq(#H.dialog_open_many, 1, "failure path dialog open recorded")
	ENV.eq(H.dialog_open_many[1].labels[3], "FRANÇAIS", "failure path labels in FR")
	ENV.eq(H.dialog_open_many[1].default, 2, "failure path default fr")
	ENV.clear_events()
	ENV.call("Sr4_fix_lang_dialog_cb", 4, 0)
	ENV.eq(S.fix_lang_dialog_open, false, "failing confirm clears guard")
	ENV.eq(#H.cfg_sets, 1, "failing confirm attempts one write")
	ENV.eq(H.cfg_sets[1].key, "language", "failing confirm key")
	ENV.eq(H.cfg_sets[1].value, "it", "failing confirm value")
	ENV.eq(CFG.language, "fr", "failed save leaves cfg as fr")
	ENV.eq(ENV.HEADER.text, "SR4 FIX FR", "failing confirm still redraws header first")
	ENV.eq(ENV.LIST.drawn[1].label, "LANGUE", "failing confirm still redraws rows")
	ENV.eq(ENV.LIST:get_selection(), 1, "failing confirm selection row 1")
	ENV.eq(#H.dialogs, 1, "failing confirm shows one warning dialog")
	ENV.eq(last_dialog().title, "MENU_TITLE_WARNING", "failure warning title")
	ENV.eq(last_dialog().body, ENV.trl["Could not save the SR4 Fix setting to sr4fix.ini. Check that the game folder is writable."].fr, "failure warning body localized FR")
	ENV.eq(ticker.build_calls, 2, "failed save does not rebuild the news ticker")
	ENV.eq(H.lang_live_calls, nil, "failed save never queries sr4fix_lang_live_ok")
	local dlg_i, prev_ev = last_dialog_event(1)
	ENV.truthy(dlg_i ~= nil, "failure warning event recorded")
	ENV.eq(H.events[dlg_i].name, "dialog_message", "failure event is dialog_message")
	ENV.eq(prev_ev.name, "draw_items", "redraw immediately before failure warning")
	ENV.eq(prev_ev.animate_list, false, "redraw before warning disables intro animation")
	ENV.eq(has_event_after(dlg_i, "draw_items"), false, "no redraw while warning dialog open")
	ENV.eq(#H.threads, 0, "failed save schedules no deferred relayout")
	CONF.cfg_save_ok = true
	CONF.lang_live_ok = true

	-- mouse row click on LANGUAGE opens the same native multi-option dialog
	ENV.trl = nil
	ENV.clear_events()
	ENV.button_targets[910] = 1
	ENV.call("pause_options_difficulty_mouse_click", 0, 910)
	ENV.eq(S.fix_lang_dialog_open, true, "mouse row click opens language dialog")
	ENV.eq(#H.dialog_open_many, 1, "mouse row click calls dialog_box_open_many once")
	ENV.eq(H.lang_count_calls, 1, "mouse open rebuilt cache after failed save")
	ENV.eq(H.list_button_a, 1, "mouse row click routes through options_difficulty_button_a")
	local mrec = H.dialog_open_many[1]
	ENV.eq(mrec.header, "LANGUAGE", "mouse-open header EN")
	ENV.eq(mrec.body, "Choose the interface language.", "mouse-open body EN")
	ENV.eq(mrec.callback, "Sr4_fix_lang_dialog_cb", "mouse-open callback")
	ENV.eq(mrec.default, 2, "mouse-open default configured fr index-1")
	ENV.eq(mrec.priority, DIALOG_PRIORITY_ACTION, "mouse-open priority ACTION")
	ENV.eq(#mrec.labels, 10, "mouse-open passes 10 labels")
	for i = 1, 10 do
		ENV.eq(mrec.labels[i], en_names[i], "mouse-open localized label " .. i)
	end
	ENV.eq(mrec.labels[3], "FRENCH", "mouse-open label 3 is localized FRENCH")
	ENV.eq(mrec.labels[8], "RUSSIAN", "mouse-open label 8 is localized RUSSIAN")
	ENV.eq(mrec.labels[10], "UKRAINIAN", "mouse-open label 10 is localized UKRAINIAN")
	ENV.eq(#H.dialog_creates, 1, "mouse-open creates one native dialog")
	ENV.eq(#H.cfg_sets, 0, "mouse-open writes nothing")
	ENV.eq(ENV.LIST:get_selection(), 1, "mouse-open keeps selection on language row")
	ENV.eq(#H.draws, 0, "mouse-open does not redraw main list")
	ENV.call("Sr4_fix_lang_dialog_cb", -1, 1)
	ENV.eq(S.fix_lang_dialog_open, false, "mouse-open cancel clears guard")
	ENV.button_targets[910] = nil

	-- B/Start/X keep normal SR4 FIX behavior (no chooser cancel branches)
	ENV.call("pause_options_difficulty_init")
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "dialog open before B")
	ENV.clear_events()
	ENV.call("options_difficulty_button_b")
	ENV.eq(S.fix_lang_dialog_open, false, "B screen leave clears dialog guard")
	ENV.eq(S.fix_active, false, "B screen leave clears fix_active")
	ENV.truthy(ENV.has_transition("pop", 1), "B pops one screen normally")
	ENV.eq(H.list_button_b, 1, "B calls native List:button_b")
	ENV.eq(#H.misc, 0, "B touches no gameplay options")
	ENV.eq(#H.cfg_sets, 0, "B writes nothing")
	ENV.call("pause_options_difficulty_init")
	ENV.eq(S.fix_lang_dialog_open, false, "re-init resets dialog guard")
	ENV.eq(S.fix_active, true, "re-init sets fix_active")
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "dialog open before Start")
	ENV.clear_events()
	ENV.call("options_difficulty_button_start")
	ENV.truthy(ENV.has_transition("pop", 4), "Start pops four screens normally")
	ENV.eq(#H.misc, 0, "Start touches no gameplay options")
	ENV.eq(S.fix_lang_dialog_open, false, "Start leaves dialog guard clear")
	ENV.eq(S.options_fix_mode, false, "Start clears SR4 FIX mode")
	ENV.eq(S.fix_active, false, "Start clears fix_active")
	S.options_fix_mode = true
	ENV.call("pause_options_difficulty_init")
	ENV.clear_events()
	ENV.call("options_difficulty_button_x")
	ENV.eq(#H.confirm_calls, 1, "X opens restore-defaults confirmation")
	ENV.eq(last_dialog().title, "OPTIONS_MENU_DEFAULTS_TITLE", "X confirmation title")
	ENV.eq(last_dialog().cb, "options_difficulty_revert", "X confirmation callback")
	ENV.eq(#H.cfg_sets, 0, "X confirmation writes nothing yet")
	ENV.eq(#H.transitions, 0, "X confirmation stays on SR4 FIX")

	-- cache invalidation on screen enter and revert
	CFG.language = "fr"
	ENV.call("pause_options_difficulty_init")
	ENV.call("options_difficulty_button_a")
	ENV.call("Sr4_fix_lang_dialog_cb", -1, 1)
	ENV.clear_events()
	ENV.call("options_difficulty_button_a")
	ENV.eq(H.lang_count_calls, nil, "cache hit before re-enter")
	ENV.eq(S.fix_lang_dialog_open, true, "dialog open before re-enter")
	ENV.call("Sr4_fix_lang_dialog_cb", -1, 1)
	ENV.call("pause_options_difficulty_init")
	ENV.clear_events()
	ENV.call("options_difficulty_button_a")
	ENV.eq(H.lang_count_calls, 1, "screen enter invalidated language cache")
	ENV.call("Sr4_fix_lang_dialog_cb", -1, 1)
	ENV.clear_events()
	ENV.call("options_difficulty_button_a")
	ENV.eq(H.lang_count_calls, nil, "cache still valid after cancel")
	ENV.call("Sr4_fix_lang_dialog_cb", -1, 1)
	ENV.call("Sr4_fix_revert", 0, 0)
	ENV.eq(CFG.language, "auto", "revert resets language to auto")
	ENV.eq(S.fix_lang_dialog_open, false, "revert keeps dialog guard clear")
	ENV.clear_events()
	ENV.call("options_difficulty_button_a")
	ENV.eq(H.lang_count_calls, 1, "revert invalidated language cache")
	ENV.eq(H.dialog_open_many[1].default, 0, "dialog after revert defaults to auto index 0")
	ENV.eq(H.dialog_open_many[1].labels[1], "AUTO (GAME)", "dialog after revert auto label")
	ENV.call("Sr4_fix_lang_dialog_cb", -1, 1)

	-- non-PC screen still has only the B hint and opens/cancels the dialog
	CONF.platform = "PS3"
	CFG.language = "fr"
	ENV.call("pause_options_difficulty_init")
	ENV.eq(#ENV.HINTBAR.hints, 1, "non-PC main hints B only")
	ENV.eq(ENV.HINTBAR.hints[1][1], CTRL_MENU_BUTTON_B, "non-PC main hint B")
	ENV.clear_events()
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "non-PC opens language dialog")
	ENV.eq(#H.dialog_open_many, 1, "non-PC calls dialog_box_open_many once")
	ENV.eq(H.dialog_open_many[1].default, 2, "non-PC dialog defaults fr")
	ENV.call("Sr4_fix_lang_dialog_cb", -1, 1)
	ENV.eq(S.fix_lang_dialog_open, false, "non-PC cancel clears dialog guard")
	ENV.eq(#ENV.HINTBAR.hints, 1, "non-PC main hints stay B only after cancel")
	ENV.clear_events()
	ENV.call("options_difficulty_button_b")
	ENV.truthy(ENV.has_transition("pop", 1), "non-PC B leaves screen")
	CONF.platform = "PC"
end

function TESTS.options_fix_tooltips()
	load_options_diff()
	local S = ENV.getg("Sr4_state")
	S.options_fix_mode = true
	CFG.language = "auto"
	ENV.call("pause_options_difficulty_init")
	local d = ENV.LIST.drawn
	ENV.eq(d[1].label, "LANGUAGE", "EN language label")
	ENV.eq(d[2].label, "DEFAULT SUBTITLES", "EN subtitles label")
	ENV.eq(d[3].label, "SKIP STARTUP LOADING", "EN skip boot label")
	ENV.eq(d[1].type, TYPE_BUTTON, "EN language row TYPE_BUTTON")
	ENV.eq(d[1].options, nil, "EN language row no options")
	ENV.eq(d[1].current_value, nil, "EN language row no current_value")
	ENV.eq(d[1].tool_tip_text, LANG_TIP_EN, "EN language tooltip exact")
	ENV.eq(d[2].tool_tip_text, SUBS_TIP_EN, "EN subtitles tooltip exact")
	ENV.eq(d[3].tool_tip_text, SKIP_TIP_EN, "EN skip boot tooltip exact")
	ENV.eq(ENV.obj_prop("tool_tip_text", "text_tag")[1], LANG_TIP_EN, "EN language tooltip displayed")
	ENV.call("options_difficulty_nav_down")
	ENV.eq(ENV.obj_prop("tool_tip_text", "text_tag")[1], SUBS_TIP_EN, "EN subtitles tooltip displayed")
	ENV.call("options_difficulty_nav_down")
	ENV.eq(ENV.obj_prop("tool_tip_text", "text_tag")[1], SKIP_TIP_EN, "EN skip boot tooltip displayed")
	-- EN language dialog uses localized names, not raw endonyms
	ENV.call("options_difficulty_nav_up")
	ENV.call("options_difficulty_nav_up")
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "EN language dialog open")
	local en_rec = H.dialog_open_many[#H.dialog_open_many]
	ENV.eq(en_rec.header, "LANGUAGE", "EN dialog header")
	ENV.eq(en_rec.body, "Choose the interface language.", "EN dialog body")
	ENV.eq(en_rec.labels[1], "AUTO (GAME)", "EN dialog auto label")
	ENV.eq(en_rec.labels[2], "ENGLISH", "EN dialog English label")
	ENV.eq(en_rec.labels[3], "FRENCH", "EN dialog French label localized")
	ENV.eq(en_rec.labels[4], "GERMAN", "EN dialog German label localized")
	ENV.eq(en_rec.labels[5], "ITALIAN", "EN dialog Italian label localized")
	ENV.eq(en_rec.labels[6], "SPANISH", "EN dialog Spanish label localized")
	ENV.eq(en_rec.labels[7], "POLISH", "EN dialog Polish label localized")
	ENV.eq(en_rec.labels[8], "RUSSIAN", "EN dialog Russian label localized")
	ENV.eq(en_rec.labels[9], "JAPANESE", "EN dialog Japanese label localized")
	ENV.eq(en_rec.labels[10], "UKRAINIAN", "EN dialog Ukrainian label localized")
	ENV.eq(en_rec.default, 0, "EN dialog default auto index-1")
	ENV.call("Sr4_fix_lang_dialog_cb", -1, 1)
	ENV.eq(S.fix_lang_dialog_open, false, "EN cancel clears dialog guard")
	-- Ukrainian strings (legacy fallback when sr4fix_trl returns nil)
	CFG.language = "uk"
	ENV.call("pause_options_difficulty_init")
	d = ENV.LIST.drawn
	ENV.eq(d[1].label, "МОВА", "UK language label")
	ENV.eq(d[2].label, "СУБТИТРИ ЗА ЗАМОВЧУВАННЯМ", "UK subtitles label")
	ENV.eq(d[3].label, "ПРОПУСТИТИ СТАРТОВЕ ЗАВАНТАЖЕННЯ", "UK skip boot label")
	ENV.eq(d[1].type, TYPE_BUTTON, "UK language row TYPE_BUTTON")
	ENV.eq(d[1].options, nil, "UK language row no options")
	ENV.eq(d[1].current_value, nil, "UK language row no current_value")
	ENV.eq(d[1].tool_tip_text, LANG_TIP_UK, "UK language tooltip exact")
	ENV.eq(d[2].tool_tip_text, SUBS_TIP_UK, "UK subtitles tooltip exact")
	ENV.eq(d[3].tool_tip_text, SKIP_TIP_UK, "UK skip boot tooltip exact")
	ENV.eq(ENV.obj_prop("tool_tip_text", "text_tag")[1], LANG_TIP_UK, "UK language tooltip displayed")
	ENV.eq(d[2].options[1], "ВИМК.", "UK OFF option")
	ENV.eq(d[2].options[2], "УВІМК.", "UK ON option")
	-- language dialog uses localized header/body and localized language names
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "UK language dialog open")
	local rec = H.dialog_open_many[#H.dialog_open_many]
	ENV.eq(#rec.labels, 10, "UK language dialog labels count")
	ENV.eq(rec.labels[1], "АВТО (ГРА)", "UK dialog auto label")
	ENV.eq(rec.labels[2], "АНГЛІЙСЬКА", "UK dialog English label")
	ENV.eq(rec.labels[3], "ФРАНЦУЗЬКА", "UK dialog French label")
	ENV.eq(rec.labels[4], "НІМЕЦЬКА", "UK dialog German label")
	ENV.eq(rec.labels[5], "ІТАЛІЙСЬКА", "UK dialog Italian label")
	ENV.eq(rec.labels[6], "ІСПАНСЬКА", "UK dialog Spanish label")
	ENV.eq(rec.labels[7], "ПОЛЬСЬКА", "UK dialog Polish label")
	ENV.eq(rec.labels[8], "РОСІЙСЬКА", "UK dialog Russian label")
	ENV.eq(rec.labels[9], "ЯПОНСЬКА", "UK dialog Japanese label")
	ENV.eq(rec.labels[10], "УКРАЇНСЬКА", "UK dialog Ukrainian label")
	ENV.eq(rec.header, "МОВА", "UK dialog header")
	ENV.eq(rec.body, "Виберіть мову інтерфейсу.", "UK dialog body")
	ENV.eq(rec.default, 9, "UK dialog default index uk-1")
	ENV.eq(rec.callback, "Sr4_fix_lang_dialog_cb", "UK dialog callback")
	ENV.eq(rec.priority, DIALOG_PRIORITY_ACTION, "UK dialog priority")
	ENV.eq(ENV.HEADER.text, "SR4 FIX", "UK screen header stays SR4 FIX")
	ENV.eq(#ENV.LIST.drawn, 3, "UK main list remains unchanged while dialog open")
	ENV.eq(ENV.obj_prop("tool_tip_text", "text_tag")[1], LANG_TIP_UK, "UK screen tooltip remains")
	ENV.call("Sr4_fix_lang_dialog_cb", -1, 1)
	ENV.eq(S.fix_lang_dialog_open, false, "UK cancel closes language dialog")
	-- non-EN/UK language without bridge falls back to EN labels/tooltips/names
	CFG.language = "de"
	ENV.call("pause_options_difficulty_init")
	d = ENV.LIST.drawn
	ENV.eq(d[1].label, "LANGUAGE", "de without bridge falls back to EN label")
	ENV.eq(d[1].tool_tip_text, LANG_TIP_EN, "de without bridge falls back to EN tooltip")
	ENV.eq(d[2].tool_tip_text, SUBS_TIP_EN, "de subtitles tooltip falls back to EN")
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "de without bridge opens dialog")
	local de_rec = H.dialog_open_many[#H.dialog_open_many]
	ENV.eq(de_rec.header, "LANGUAGE", "de without bridge dialog header EN")
	ENV.eq(de_rec.body, "Choose the interface language.", "de without bridge dialog body EN")
	ENV.eq(de_rec.labels[3], "FRENCH", "de without bridge label FR fallback EN")
	ENV.eq(de_rec.labels[8], "RUSSIAN", "de without bridge label RU fallback EN")
	ENV.eq(de_rec.labels[10], "UKRAINIAN", "de without bridge label UK fallback EN")
	ENV.eq(de_rec.default, 3, "de without bridge default de index-1")
	ENV.call("Sr4_fix_lang_dialog_cb", -1, 1)
	ENV.eq(S.fix_lang_dialog_open, false, "de cancel closes dialog")
end

function TESTS.localization_trl_bridge()
	load_frontend()
	-- legacy fallback when bridge yields nothing
	CFG.language = "uk"
	ENV.eq(ENV.call("Sr4_L", "EN", "УК"), "УК", "legacy uk returns uk arg when trl nil")
	CFG.language = "de"
	ENV.eq(ENV.call("Sr4_L", "EN", "УК"), "EN", "legacy non-uk returns en arg")
	CFG.language = "auto"
	ENV.eq(ENV.call("Sr4_L", "EN", "УК"), "EN", "legacy auto returns en arg")
	ENV.truthy(#H.trl_calls > 0, "sr4fix_trl bridge invoked")
	ENV.eq(H.trl_calls[#H.trl_calls].en, "EN", "bridge receives en text")
	ENV.eq(H.trl_calls[#H.trl_calls].uk, "УК", "bridge receives uk text")
	-- table-backed translations for every language
	ENV.trl = {
		["EN"] = { fr = "FR", de = "DE", ru = "RU", jp = "JP" },
		["SR4 FIX"] = { fr = "SR4 FIX FR", de = "SR4 FIX DE", ru = "SR4 FIX RU", jp = "SR4 FIX JP" },
		["LANGUAGE"] = { fr = "LANGUE", de = "SPRACHE", ru = "ЯЗЫК", jp = "言語" },
	}
	for _, lang in ipairs({ "fr", "de", "ru", "jp" }) do
		CFG.language = lang
		ENV.eq(ENV.call("Sr4_L", "EN", "УК"), ENV.trl["EN"][lang], "table translation for " .. lang)
	end
	CFG.language = "uk"
	ENV.eq(ENV.call("Sr4_L", "EN", "УК"), "УК", "table mode uk returns uk arg")
	CFG.language = "us"
	ENV.eq(ENV.call("Sr4_L", "EN", "УК"), "EN", "table mode us falls back to en")
	-- auto follows ENV.trl_auto
	CFG.language = "auto"
	ENV.trl_auto = "de"
	ENV.eq(ENV.call("Sr4_L", "EN", "УК"), "DE", "auto follows engine language de")
	ENV.trl_auto = "none"
	ENV.eq(ENV.call("Sr4_L", "EN", "УК"), "EN", "auto unknown language falls back to en")
	ENV.eq(ENV.call("Sr4_L", "Missing key", "УК"), "Missing key", "missing entry falls back to en")
	CFG.language = "uk"
	ENV.eq(ENV.call("Sr4_L", "Missing key", "УК"), "УК", "uk missing entry keeps uk arg")
	-- function form: non-empty result wins; empty/nil fall back
	ENV.trl = function(en, uk) return "F:" .. en end
	ENV.eq(ENV.call("Sr4_L", "EN", "УК"), "F:EN", "function translation overrides uk fallback")
	ENV.trl = function(en, uk) return "" end
	ENV.eq(ENV.call("Sr4_L", "EN", "УК"), "УК", "empty translation falls back to legacy uk")
	CFG.language = "fr"
	ENV.eq(ENV.call("Sr4_L", "EN", "УК"), "EN", "empty translation falls back to legacy en")
	ENV.trl = function(en, uk) return nil end
	ENV.eq(ENV.call("Sr4_L", "EN", "УК"), "EN", "nil translation falls back to legacy en")
	-- Sr4_trl wraps Sr4_L via Sr4_make_label
	ENV.trl = { ["MY LABEL"] = { jp = "ラベル" } }
	CFG.language = "jp"
	ENV.eq(ENV.call("Sr4_trl", "MY LABEL", "МІТКА"), "ラベル", "Sr4_trl returns translated label")
	ENV.eq(ENV.call("Sr4_trl", "MY LABEL", "МІТКА"), ENV.call("Sr4_make_label", "ラベル", ""), "Sr4_trl goes through Sr4_make_label")
	-- Live SR4 FIX UI uses the bridge for every language
	load_options_diff()
	local S = ENV.getg("Sr4_state")
	S.options_fix_mode = true
	ENV.trl = {
		["SR4 FIX"] = { fr = "SR4 FIX FR" },
		["LANGUAGE"] = { fr = "LANGUE" },
		["Choose the interface language."] = { fr = "Choisissez la langue de l'interface." },
		["DEFAULT SUBTITLES"] = { fr = "SOUS-TITRES" },
		["SKIP STARTUP LOADING"] = { fr = "CHARGEMENT" },
		["AUTO (GAME)"] = { fr = "AUTO (JEU)" },
		["ENGLISH"] = { fr = "ANGLAIS" },
		["FRENCH"] = { fr = "FRANÇAIS" },
		["GERMAN"] = { fr = "ALLEMAND" },
		["ITALIAN"] = { fr = "ITALIEN" },
		["SPANISH"] = { fr = "ESPAGNOL" },
		["POLISH"] = { fr = "POLONAIS" },
		["RUSSIAN"] = { fr = "RUSSE" },
		["JAPANESE"] = { fr = "JAPONAIS" },
		["UKRAINIAN"] = { fr = "UKRAINIEN" },
		["OFF"] = { fr = "NON" },
		["ON"] = { fr = "OUI" },
		[LANG_TIP_EN] = { fr = "Langue : change immédiatement les menus et textes natifs du jeu." },
	}
	CFG.language = "fr"
	ENV.call("pause_options_difficulty_init")
	local d = ENV.LIST.drawn
	ENV.eq(ENV.HEADER.text, "SR4 FIX FR", "bridge localizes SR4 FIX header")
	ENV.eq(d[1].label, "LANGUE", "bridge localizes language row label")
	ENV.eq(d[1].type, TYPE_BUTTON, "bridge keeps language row TYPE_BUTTON")
	ENV.eq(d[1].options, nil, "bridge language row has no options")
	ENV.eq(d[1].current_value, nil, "bridge language row has no current_value")
	ENV.eq(d[2].label, "SOUS-TITRES", "bridge localizes subtitles row label")
	ENV.eq(d[3].label, "CHARGEMENT", "bridge localizes skip boot row label")
	ENV.eq(d[2].options[1], "NON", "bridge localizes OFF")
	ENV.eq(d[2].options[2], "OUI", "bridge localizes ON")
	ENV.eq(d[1].tool_tip_text, "Langue : change immédiatement les menus et textes natifs du jeu.", "bridge localizes language tooltip")
	ENV.eq(ENV.obj_prop("tool_tip_text", "text_tag")[1], "Langue : change immédiatement les menus et textes natifs du jeu.", "bridge-localized tooltip displayed")
	ENV.clear_events()
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "bridge opens native language dialog")
	ENV.eq(#H.dialog_open_many, 1, "bridge calls dialog_box_open_many once")
	ENV.eq(#H.transitions, 0, "bridge dialog stays on same screen")
	local rec = H.dialog_open_many[1]
	ENV.eq(rec.header, "LANGUE", "bridge localizes dialog header")
	ENV.eq(rec.body, "Choisissez la langue de l'interface.", "bridge localizes dialog body")
	ENV.eq(#rec.labels, 10, "bridge dialog passes 10 labels")
	ENV.eq(rec.labels[1], "AUTO (JEU)", "bridge localizes dialog auto label")
	ENV.eq(rec.labels[2], "ANGLAIS", "bridge localizes dialog English label")
	ENV.eq(rec.labels[3], "FRANÇAIS", "bridge localizes dialog French label")
	ENV.eq(rec.labels[4], "ALLEMAND", "bridge localizes dialog German label")
	ENV.eq(rec.labels[7], "POLONAIS", "bridge localizes dialog Polish label")
	ENV.eq(rec.labels[8], "RUSSE", "bridge localizes dialog Russian label")
	ENV.eq(rec.labels[9], "JAPONAIS", "bridge localizes dialog Japanese label")
	ENV.eq(rec.labels[10], "UKRAINIEN", "bridge localizes dialog Ukrainian label")
	ENV.eq(rec.default, 2, "bridge dialog defaults to configured fr index-1")
	ENV.eq(rec.priority, DIALOG_PRIORITY_ACTION, "bridge dialog priority ACTION")
	ENV.eq(rec.callback, "Sr4_fix_lang_dialog_cb", "bridge dialog callback")
	ENV.eq(#H.dialog_creates, 1, "bridge dialog opens one native create")
	ENV.eq(H.dialog_creates[1].option_count, 4, "native create receives first 4 localized labels")
	ENV.eq(H.dialog_creates[1].options[4], "ALLEMAND", "native option 4 localized")
	ENV.eq(ENV.HEADER.text, "SR4 FIX FR", "bridge keeps SR4 FIX screen header while dialog open")
	ENV.eq(ENV.LIST.drawn[1].label, "LANGUE", "bridge main row still localized under dialog")
	ENV.eq(CFG.language, "fr", "bridge never rewrites configured language")
	ENV.eq(#H.cfg_sets, 0, "bridge dialog open writes nothing")
	ENV.eq(#H.draws, 0, "bridge dialog open does not redraw screen")
	ENV.eq(#ENV.HINTBAR.hints, 2, "bridge dialog open keeps main hints B + X")
	ENV.call("Sr4_fix_lang_dialog_cb", -1, 1)
	ENV.eq(S.fix_lang_dialog_open, false, "bridge dialog cancel clears guard")
	ENV.eq(#H.cfg_sets, 0, "bridge dialog cancel writes nothing")
	ENV.eq(#H.draws, 0, "bridge dialog cancel does not redraw")
	ENV.eq(ENV.HEADER.text, "SR4 FIX FR", "bridge cancel leaves localized screen intact")
	ENV.eq(ENV.LIST.drawn[1].label, "LANGUE", "bridge cancel leaves localized row intact")
end

function TESTS.options_fix_issue10_repeated_switches()
	load_options_diff()
	local S = ENV.getg("Sr4_state")
	S.options_fix_mode = true
	CFG.language = "auto"
	ENV.simulate_intro_anim = true
	ENV.call("pause_options_difficulty_init")
	ENV.eq(H.draws[#H.draws].animate_list, nil, "screen enter draw keeps default animation")
	ENV.eq(ENV.LIST.intro_anim, true, "entry draw starts intro animation in simulation")
	-- simulated intro animation blocks cursor movement until it finishes
	ENV.LIST:set_selection(1)
	ENV.LIST:move_cursor(1)
	ENV.eq(ENV.LIST:get_selection(), 1, "intro animation blocks nav until finished (simulation)")
	ENV.LIST:finish_intro_anim()
	ENV.LIST:move_cursor(1)
	ENV.eq(ENV.LIST:get_selection(), 2, "cursor moves once intro animation finished")
	ENV.LIST:set_selection(1)
	-- 10 rapid subtitle toggles: every press applies and writes exactly once
	ENV.call("options_difficulty_nav_down")
	ENV.eq(ENV.LIST:get_selection(), 2, "cursor on subtitles row")
	local sets_before = #H.cfg_sets
	for i = 1, 10 do
		local want_on = (i % 2 == 1)
		local before_draws = #H.draws
		ENV.call("options_difficulty_nav_right")
		ENV.eq(#H.cfg_sets, sets_before + i, "toggle " .. i .. " writes exactly once")
		ENV.eq(H.cfg_sets[#H.cfg_sets].key, "subtitles_en", "toggle " .. i .. " key")
		ENV.eq(H.cfg_sets[#H.cfg_sets].value, want_on and "1" or "0", "toggle " .. i .. " value")
		ENV.eq(CFG.subtitles_en, want_on and "1" or "0", "toggle " .. i .. " cfg updated")
		ENV.eq(ENV.LIST.drawn[2].current_value, want_on and 2 or 1, "toggle " .. i .. " row redrawn")
		ENV.eq(ENV.LIST:get_selection(), 2, "toggle " .. i .. " keeps selection")
		ENV.eq(#H.draws, before_draws + 1, "toggle " .. i .. " redraws once")
		ENV.eq(H.draws[#H.draws].animate_list, false, "toggle " .. i .. " redraw disables intro animation")
		ENV.eq(H.draws[#H.draws].extra[3], false, "toggle " .. i .. " draw_items 7th arg false")
		ENV.eq(ENV.LIST.intro_anim, false, "toggle " .. i .. " leaves no intro animation running")
		-- round-trip through language row does not drop input or write
		ENV.call("options_difficulty_nav_up")
		ENV.eq(ENV.LIST:get_selection(), 1, "nav up reaches language row after toggle " .. i)
		ENV.eq(#H.cfg_sets, sets_before + i, "nav up never writes")
		ENV.call("options_difficulty_nav_down")
		ENV.eq(ENV.LIST:get_selection(), 2, "nav down returns to subtitles after toggle " .. i)
	end
	-- 10 language changes through the native dialog callback: all applied live
	local codes = { "us", "fr", "de", "it", "es", "pl", "ru", "jp", "uk", "auto" }
	local code_idx = { auto = 0, us = 1, fr = 2, de = 3, it = 4, es = 5, pl = 6, ru = 7, jp = 8, uk = 9 }
	local en_names = { "AUTO (GAME)", "ENGLISH", "FRENCH", "GERMAN", "ITALIAN", "SPANISH", "POLISH", "RUSSIAN", "JAPANESE", "UKRAINIAN" }
	local uk_names = { "АВТО (ГРА)", "АНГЛІЙСЬКА", "ФРАНЦУЗЬКА", "НІМЕЦЬКА", "ІТАЛІЙСЬКА", "ІСПАНСЬКА", "ПОЛЬСЬКА", "РОСІЙСЬКА", "ЯПОНСЬКА", "УКРАЇНСЬКА" }
	local ticker = ENV.make_mock_ticker()
	ENV.set_dynamic_global("vdo_newsticker.lua", "Current_ticker", ticker)
	ENV.call("options_difficulty_nav_up")
	ENV.eq(ENV.LIST:get_selection(), 1, "cursor on language row")
	local lang_sets = #H.cfg_sets
	local cur = "auto"
	for i = 1, 10 do
		local code = codes[i]
		local result = code_idx[code]
		local draws_before = #H.draws
		local opens_before = #H.dialog_open_many
		ENV.call("options_difficulty_button_a")
		ENV.eq(S.fix_lang_dialog_open, true, "language dialog open for switch " .. i)
		ENV.eq(#H.dialog_open_many, opens_before + 1, "dialog_box_open_many once for switch " .. i)
		ENV.eq(#H.cfg_sets, lang_sets + i - 1, "opening dialog writes nothing for switch " .. i)
		ENV.eq(#H.draws, draws_before, "opening dialog does not redraw for switch " .. i)
		ENV.eq(H.lang_count_calls, i, "opening dialog built cache once for switch " .. i)
		ENV.eq(H.lang_code_calls, i * 10, "cache asked 10 codes for switch " .. i)
		ENV.eq(H.lang_name_calls, i * 10, "cache asked 10 names for switch " .. i)
		local rec = H.dialog_open_many[#H.dialog_open_many]
		ENV.eq(rec.default, code_idx[cur], "dialog default current language for switch " .. i)
		ENV.eq(rec.callback, "Sr4_fix_lang_dialog_cb", "dialog callback for switch " .. i)
		ENV.eq(rec.priority, DIALOG_PRIORITY_ACTION, "dialog priority for switch " .. i)
		ENV.eq(#rec.labels, 10, "dialog labels count for switch " .. i)
		local uk_ui = (cur == "uk")
		local names = uk_ui and uk_names or en_names
		for j = 1, 10 do
			ENV.eq(rec.labels[j], names[j], "dialog label " .. j .. " for switch " .. i)
		end
		ENV.eq(rec.header, uk_ui and "МОВА" or "LANGUAGE", "dialog header for switch " .. i)
		ENV.eq(rec.body, uk_ui and "Виберіть мову інтерфейсу." or "Choose the interface language.", "dialog body for switch " .. i)
		ENV.call("Sr4_fix_lang_dialog_cb", result, 0)
		ENV.eq(S.fix_lang_dialog_open, false, "dialog closed after switch " .. i)
		ENV.eq(#H.cfg_sets, lang_sets + i, "language switch " .. i .. " writes exactly once")
		ENV.eq(H.cfg_sets[#H.cfg_sets].key, "language", "language switch " .. i .. " key")
		ENV.eq(H.cfg_sets[#H.cfg_sets].value, code, "language switch " .. i .. " value")
		ENV.eq(CFG.language, code, "language switch " .. i .. " cfg updated")
		ENV.eq(#H.draws, draws_before + 1, "language switch " .. i .. " redraws once")
		ENV.eq(H.draws[#H.draws].animate_list, false, "language switch " .. i .. " redraw disables intro animation")
		ENV.eq(H.draws[#H.draws].extra[3], false, "language switch " .. i .. " draw_items 7th arg false")
		ENV.eq(ENV.LIST.intro_anim, false, "language switch " .. i .. " leaves no intro animation")
		ENV.eq(ENV.LIST:get_selection(), 1, "language switch " .. i .. " returns to row 1")
		ENV.eq(#ENV.LIST.drawn, 3, "language switch " .. i .. " redraws 3 main rows")
		ENV.eq(ENV.LIST.drawn[1].type, TYPE_BUTTON, "language switch " .. i .. " language row stays button")
		ENV.eq(ENV.LIST.drawn[1].options, nil, "language switch " .. i .. " language row has no options")
		ENV.eq(ENV.LIST.drawn[1].current_value, nil, "language switch " .. i .. " language row has no current_value")
		ENV.eq(ENV.LIST.drawn[1].label, code == "uk" and "МОВА" or "LANGUAGE", "language switch " .. i .. " main row localized")
		ENV.eq(ENV.HEADER.text, "SR4 FIX", "language switch " .. i .. " header restored")
		ENV.eq(ticker.build_calls, i, "language switch " .. i .. " rebuilds news ticker exactly once")
		ENV.eq(H.lang_live_calls, i, "language switch " .. i .. " probes live switch once")
		cur = code
	end
	ENV.eq(CFG.language, "auto", "final language back to auto")
	-- unchanged selection after the loop: closes dialog, skips write/redraw/ticker/probe
	ENV.clear_events()
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "dialog open on auto before unchanged confirm")
	ENV.eq(H.dialog_open_many[1].default, 0, "unchanged dialog defaults to auto index-1")
	ENV.eq(#H.draws, 0, "unchanged reopen does not redraw")
	ENV.clear_events()
	ENV.call("Sr4_fix_lang_dialog_cb", 0, 0)
	ENV.eq(S.fix_lang_dialog_open, false, "unchanged confirm closes dialog")
	ENV.eq(#H.cfg_sets, 0, "unchanged confirm skips cfg write")
	ENV.eq(#H.draws, 0, "unchanged confirm skips redraw")
	ENV.eq(ticker.build_calls, 10, "unchanged confirm skips ticker rebuild")
	ENV.eq(H.lang_live_calls, nil, "unchanged confirm skips live probe")
	ENV.eq(#H.dialogs, 0, "unchanged confirm shows no warning")
	ENV.eq(#H.threads, 0, "unchanged confirm schedules no relayout")
end

function TESTS.options_fix_newsticker_refresh()
	load_options_diff()
	local S = ENV.getg("Sr4_state")
	S.options_fix_mode = true
	-- Current_ticker == -1 (no ticker, e.g. in-game pause menu): no-op
	ENV.set_dynamic_global("vdo_newsticker.lua", "Current_ticker", -1)
	ENV.eq(ENV.call("Sr4_refresh_newsticker"), false, "no ticker (-1) returns false")
	-- nil ticker / incomplete object: no-op
	ENV.set_dynamic_global("vdo_newsticker.lua", "Current_ticker", nil)
	ENV.eq(ENV.call("Sr4_refresh_newsticker"), false, "nil ticker returns false")
	ENV.set_dynamic_global("vdo_newsticker.lua", "Current_ticker", {})
	ENV.eq(ENV.call("Sr4_refresh_newsticker"), false, "ticker without build returns false")
	-- live ticker: build called once per refresh
	local ticker = ENV.make_mock_ticker()
	ENV.set_dynamic_global("vdo_newsticker.lua", "Current_ticker", ticker)
	ENV.eq(ENV.call("Sr4_refresh_newsticker"), true, "ticker found and rebuilt")
	ENV.eq(ticker.build_calls, 1, "ticker build called once")
	-- F1 revert to defaults resets language, clears the dialog guard and
	-- rebuilds the ticker once
	CFG.language = "fr"
	CFG.subtitles_en = "1"
	CFG.skip_boot = "1"
	ENV.call("pause_options_difficulty_init")
	S.fix_lang_dialog_open = true
	ENV.clear_events()
	ENV.call("Sr4_fix_revert", 0, 0)
	ENV.eq(CFG.language, "auto", "revert resets language to auto")
	ENV.eq(CFG.subtitles_en, "0", "revert resets subtitles")
	ENV.eq(CFG.skip_boot, "0", "revert resets skip boot")
	ENV.eq(S.fix_lang_dialog_open, false, "revert clears dialog guard")
	ENV.eq(ticker.build_calls, 2, "successful revert rebuilds ticker once")
	-- cancel (result ~= 0): nothing written, no rebuild
	ENV.clear_events()
	ENV.call("Sr4_fix_revert", 1, 0)
	ENV.eq(#H.cfg_sets, 0, "cancelled revert writes nothing")
	ENV.eq(ticker.build_calls, 2, "cancelled revert leaves ticker alone")
	-- save failure: localized warning dialog, no ticker rebuild
	CONF.cfg_save_ok = false
	ENV.clear_events()
	ENV.call("Sr4_fix_revert", 0, 0)
	ENV.eq(#H.dialogs, 1, "failed revert shows warning dialog")
	ENV.eq(last_dialog().title, "MENU_TITLE_WARNING", "failed revert warning title")
	ENV.eq(last_dialog().body, "Could not save the SR4 Fix defaults to sr4fix.ini. Check that the game folder is writable.", "failed revert warning body")
	ENV.eq(ticker.build_calls, 2, "failed revert save does not rebuild ticker")
	CONF.cfg_save_ok = true
end

function TESTS.pause_coop_issue10_draws()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CONF.eos_available = true
	CFG.mode = "auto"
	CFG.stability = "1"
	CFG.loading = "0"
	CFG.loading_async = "0"
	CFG.diagnostics = "0"
	CFG.verbose = "0"
	ENV.simulate_intro_anim = true
	-- Every co-op (re)draw goes through Sr4_coop_redraw: set_properties(...,
	-- true) to include the scrollbar width, then draw_items(..., 10) with the
	-- native default animation (same sequence as pause_options_display_pc).
	local function check_redraw(label)
		ENV.eq(H.draws[#H.draws].max_buttons, 10, label .. " max_buttons 10")
		ENV.eq(H.draws[#H.draws].animate_list, nil, label .. " draw_items has no animate arg")
		ENV.eq(#H.draws[#H.draws].extra, 0, label .. " draw_items passes no extra args")
		local lp = H.list_props[#H.list_props].args
		ENV.eq(lp[7], true, label .. " set_properties include_scrollbar_in_width=true")
		local draw_idx = nil
		for i = #H.order, 1, -1 do
			if H.order[i] == "draw_items" then
				draw_idx = i
				break
			end
		end
		ENV.truthy(draw_idx ~= nil, label .. " draw_items recorded")
		ENV.eq(H.order[draw_idx - 1], "set_properties", label .. " set_properties precedes draw_items")
	end
	local S = ENV.getg("Sr4_state")
	ENV.call("pause_co_op_menu_init")
	check_redraw("coop init")
	ENV.eq(ENV.LIST.intro_anim, true, "coop init still animates in simulation")
	ENV.LIST:finish_intro_anim()
	-- 12 rapid co-op cfg changes stage values without writing or redrawing the
	-- list (native Display staging): no per-press animation work / lag.
	ENV.LIST:set_selection(find_row_index(11))
	ENV.eq(ENV.LIST:get_id(), 11, "stability row selected")
	local sets_before = #H.cfg_sets
	local redraws_before = #H.draws
	for i = 1, 12 do
		local want_on = (i % 2 == 0)
		ENV.call("pause_co_op_menu_nav_left")
		ENV.eq(#H.cfg_sets, sets_before, "coop stage " .. i .. " writes nothing")
		ENV.eq(CFG.stability, "1", "coop stage " .. i .. " keeps saved stability")
		ENV.eq(S.coop_pending.stability, want_on and "1" or "0", "coop stage " .. i .. " pending value")
		ENV.eq(S.coop_dirty, true, "coop stage " .. i .. " dirty flag")
		ENV.eq(#H.draws, redraws_before, "coop stage " .. i .. " redraws nothing")
		ENV.eq(ENV.LIST:get_id(), 11, "coop stage " .. i .. " keeps selection on stability")
	end
	-- After 12 presses the staged value equals the saved one: F2 Apply writes
	-- nothing but rebuilds once with the native redraw pattern.
	ENV.call("pause_co_op_menu_apply")
	ENV.eq(#H.cfg_sets, sets_before, "F2 with staged value == saved writes nothing")
	ENV.eq(#H.draws, redraws_before + 1, "F2 rebuild redraws once")
	check_redraw("coop apply unchanged")
	ENV.eq(S.coop_dirty, false, "F2 apply clears dirty")
	ENV.eq(S.coop_pending, nil, "F2 apply clears pending")
	ENV.LIST:finish_intro_anim()
	ENV.eq(ENV.LIST:get_id(), 11, "F2 apply keeps selection on stability")
	-- One staged change + F2: exactly one write and one native-pattern redraw.
	local redraws_before_apply = #H.draws
	ENV.call("pause_co_op_menu_nav_left")
	ENV.eq(#H.cfg_sets, sets_before, "single staged toggle writes nothing")
	ENV.call("pause_co_op_menu_apply")
	ENV.eq(#H.cfg_sets, sets_before + 1, "F2 apply writes the staged toggle once")
	ENV.eq(H.cfg_sets[#H.cfg_sets].key, "stability", "applied toggle key")
	ENV.eq(H.cfg_sets[#H.cfg_sets].value, "0", "applied toggle value")
	ENV.eq(CFG.stability, "0", "applied toggle updates cfg")
	ENV.eq(ENV.LIST.drawn[find_row_index(11)].current_value, 1, "applied toggle row shows OFF")
	ENV.eq(#H.draws, redraws_before_apply + 1, "apply redraws once")
	check_redraw("coop apply changed")
	ENV.LIST:finish_intro_anim()
	ENV.eq(ENV.LIST:get_id(), 11, "apply keeps selection on stability")
	ENV.eq(ENV.LIST:get_selection(), find_row_index(11), "apply selection index")
	-- reset defaults staging + apply redraw uses the same native redraw pattern
	ENV.clear_events()
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("pause_co_op_menu_revert", 0, 1)
	ENV.eq(#H.cfg_sets, 0, "coop reset staging writes nothing")
	ENV.eq(CFG.stability, "0", "coop reset keeps saved stability until apply")
	ENV.eq(S.coop_pending.stability, "1", "coop reset stages stability ON")
	check_redraw("coop reset stage")
	ENV.eq(ENV.LIST:get_id(), 11, "coop reset stage keeps stability row selected")
	ENV.LIST:finish_intro_anim()
	ENV.call("pause_co_op_menu_apply")
	ENV.eq(#H.cfg_sets, 1, "coop reset apply writes only changed default")
	ENV.eq(H.cfg_sets[1].value, "1", "coop reset apply writes stability ON")
	ENV.eq(CFG.stability, "1", "coop reset restores stability default")
	check_redraw("coop reset apply")
	ENV.eq(ENV.LIST:get_id(), 11, "coop reset apply keeps stability row selected")
	ENV.LIST:finish_intro_anim()
	-- kick_complete redraw uses the same pattern
	CONF.coop_active = true
	ENV.call("pause_co_op_menu_init")
	check_redraw("coop re-init")
	ENV.LIST:finish_intro_anim()
	ENV.LIST:set_selection(2)
	local kick_draws = #H.draws
	ENV.call("pause_co_op_kick_complete", true)
	ENV.eq(#H.draws, kick_draws + 1, "kick_complete redraws once")
	check_redraw("coop kick_complete")
	-- monitor redraw uses the same pattern
	CONF.coop_active = false
	ENV.delay_stop = true
	local monitor_draws = #H.draws
	local ok, err = ENV.pcall("pause_co_op_monitor_co_op_active")
	ENV.delay_stop = false
	ENV.eq(ok, false, "monitor stopped by sentinel")
	ENV.contains(tostring(err), "SR4_TEST_DELAY_STOP", "monitor reached delay")
	ENV.eq(#H.draws, monitor_draws + 1, "monitor redraws once after state change")
	check_redraw("coop monitor")
	ENV.eq(ENV.coop_info(), nil, "normal redraw flow never touches DirectWrite overlay")
	ENV.eq(#H.coop_infos, 0, "no overlay info events emitted")
end

function TESTS.pause_coop_dialog_info()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CONF.eos_available = true
	CFG.mode = "steam"
	CFG.stability = "0"
	CFG.loading = "1"
	CFG.loading_async = "1"
	CFG.diagnostics = "1"
	CFG.verbose = "1"
	ENV.call("pause_co_op_menu_init")
	local S = ENV.getg("Sr4_state")
	local tip_h = tip_handle()
	ENV.truthy(tip_h ~= nil, "pause tooltip created on init")
	ENV.eq(tip_visible(), false, "tooltip hidden on initial non-setting row")
	ENV.eq(#H.coop_infos, 0, "init does not touch legacy overlay")
	local function has_coop_info_event()
		for i = 1, #H.events do
			if H.events[i].name == "coop_info" then return true end
		end
		return false
	end
	local function last_draw_before(limit)
		local idx = nil
		for i = 1, limit - 1 do
			if H.events[i].name == "draw_items" then idx = i end
		end
		return idx
	end
	-- exact descriptions unchanged (wording assertions), now in native tooltip
	ENV.LIST:set_selection(find_row_index(10) - 1)
	ENV.call("pause_co_op_menu_nav_down")
	ENV.eq(ENV.LIST:get_id(), 10, "mode row selected")
	ENV.truthy(tip_visible(), "mode row shows native tooltip")
	local mode_info = tip_text()
	ENV.eq(mode_info, "Online mode: auto, Steam or EOS.", "coop mode description EN")
	ENV.call("pause_co_op_menu_nav_down")
	ENV.eq(ENV.LIST:get_id(), 11, "stability row selected")
	ENV.truthy(tip_visible(), "stability row shows native tooltip")
	local stab_info = tip_text()
	ENV.eq(stab_info, "Stability patches: crashes, disconnects, loading.", "coop stability description EN")
	ENV.eq(#H.coop_infos, 0, "navigation uses tooltip only, no overlay")
	-- X confirmation: native tooltip stays visible behind the dialog; no overlay
	ENV.clear_events()
	ENV.call("pause_co_op_menu_button_x")
	ENV.eq(#H.dialogs, 1, "X opens confirmation dialog")
	local dgi = last_dialog_event(1)
	ENV.truthy(dgi ~= nil, "confirmation event recorded")
	ENV.eq(H.events[dgi].name, "dialog_confirmation", "X dialog is a confirmation")
	ENV.eq(H.dialogs[1].cb, "pause_co_op_menu_revert", "confirmation callback")
	ENV.eq(tip_visible(), true, "tooltip stays visible behind X dialog")
	ENV.eq(tip_text(), stab_info, "tooltip text unchanged behind X dialog")
	ENV.eq(ENV.coop_info(), nil, "no legacy overlay value on X dialog")
	ENV.eq(has_coop_info_event(), false, "X dialog emits no overlay event")
	-- cancel callback keeps everything untouched (refresh restores tooltip)
	ENV.call("pause_co_op_menu_revert", 1, 1)
	ENV.eq(#H.cfg_sets, 0, "cancel writes nothing")
	ENV.eq(S.coop_dirty, false, "cancel leaves screen clean")
	ENV.eq(S.coop_pending_defaults, false, "cancel creates no defaults staging")
	ENV.eq(tip_visible(), true, "cancel keeps tooltip visible")
	ENV.eq(tip_text(), stab_info, "cancel restores current row tooltip")
	ENV.eq(ENV.coop_info(), nil, "cancel writes no overlay")
	ENV.eq(has_coop_info_event(), false, "cancel emits no overlay event")
	-- confirm callback stages defaults, rebuilds and refreshes tooltip for kept
	-- row; nothing is written until F2 Apply (native Display restore defaults).
	ENV.clear_events()
	ENV.call("pause_co_op_menu_button_x")
	ENV.call("pause_co_op_menu_revert", 0, 1)
	ENV.eq(#H.cfg_sets, 0, "confirm stages defaults without writing")
	ENV.eq(S.coop_dirty, true, "confirm marks screen dirty")
	ENV.eq(S.coop_pending_defaults, true, "confirm marks staged defaults")
	ENV.eq(CFG.mode, "steam", "confirm keeps saved mode until apply")
	ENV.eq(CFG.stability, "0", "confirm keeps saved stability until apply")
	ENV.eq(ENV.LIST:get_id(), 11, "confirm keeps stability row selected")
	ENV.eq(tip_visible(), true, "confirm keeps tooltip visible")
	ENV.eq(tip_text(), stab_info, "confirm restores tooltip after rebuild")
	ENV.eq(tip_text(), "Stability patches: crashes, disconnects, loading.", "restored description exact")
	ENV.eq(#H.coop_infos, 0, "confirm reset emits no overlay event")
	local redraw_events = 0
	for i = 1, #H.events do
		if H.events[i].name == "draw_items" then
			redraw_events = redraw_events + 1
			ENV.eq(H.events[i].animate_list, nil, "confirm reset draw uses native default animation")
			ENV.eq(H.events[i].max_buttons, 10, "confirm reset draw max 10")
		end
	end
	ENV.truthy(redraw_events >= 1, "confirm reset redrew list")
	ENV.call("pause_co_op_menu_apply")
	ENV.eq(#H.cfg_sets, 6, "F2 apply writes the six staged defaults")
	ENV.eq(CFG.mode, "auto", "apply resets mode")
	ENV.eq(CFG.stability, "1", "apply resets stability")
	ENV.eq(CFG.loading, "0", "apply resets loading")
	ENV.eq(CFG.loading_async, "0", "apply resets loading_async")
	ENV.eq(CFG.diagnostics, "0", "apply resets diagnostics")
	ENV.eq(CFG.verbose, "0", "apply resets verbose")
	ENV.eq(S.coop_dirty, false, "apply clears dirty after reset")
	ENV.eq(S.coop_pending, nil, "apply clears pending after reset")
	ENV.eq(S.coop_pending_defaults, false, "apply clears defaults flag")
	ENV.eq(ENV.LIST:get_id(), 11, "apply keeps stability row selected")
	ENV.eq(tip_visible(), true, "apply keeps tooltip visible")
	ENV.eq(tip_text(), stab_info, "apply keeps stability tooltip")
	-- apply failure on staged non-mode change: redraw/refresh tooltip, then
	-- warning dialog with callback
	CONF.cfg_save_ok = false
	ENV.clear_events()
	ENV.call("pause_co_op_menu_nav_left")
	ENV.eq(#H.cfg_sets, 0, "failed toggle stage writes nothing")
	ENV.eq(S.coop_pending.stability, "0", "failed toggle pending OFF")
	ENV.call("pause_co_op_menu_apply")
	ENV.eq(#H.cfg_sets, 1, "failed co-op apply attempts one write")
	ENV.eq(#H.dialogs, 1, "failed co-op apply shows warning")
	ENV.eq(last_dialog().title, "MENU_TITLE_WARNING", "coop save failure dialog title")
	ENV.contains(last_dialog().body, "Could not save the SR4 Fix setting", "coop save failure dialog body")
	ENV.eq(last_dialog().args[3], "Sr4_coop_dialog_closed", "coop save failure dialog close callback")
	dgi = last_dialog_event(1)
	ENV.truthy(dgi ~= nil, "save failure dialog event recorded")
	ENV.eq(H.events[dgi].name, "dialog_message", "save failure event is message")
	local last_draw = last_draw_before(dgi)
	ENV.truthy(last_draw ~= nil, "redraw happened before failure dialog")
	ENV.eq(H.events[last_draw].animate_list, nil, "redraw before failure dialog uses native animation")
	ENV.eq(H.events[last_draw].max_buttons, 10, "redraw before failure dialog max 10")
	ENV.eq(tip_visible(), true, "tooltip stays visible behind failure dialog")
	ENV.eq(tip_text(), stab_info, "tooltip refreshed before failure dialog")
	ENV.eq(ENV.coop_info(), nil, "failure dialog uses no overlay")
	ENV.eq(has_coop_info_event(), false, "failure dialog emits no overlay event")
	ENV.eq(has_event_after(dgi, "draw_items"), false, "no redraw while failure dialog open")
	ENV.call("Sr4_coop_dialog_closed", 0, 0)
	ENV.eq(tip_visible(), true, "dialog close callback keeps tooltip visible")
	ENV.eq(tip_text(), stab_info, "dialog close callback refreshes tooltip")
	ENV.eq(ENV.coop_info(), nil, "dialog close callback writes no overlay")
	CONF.cfg_save_ok = true
	-- reset defaults failure: save non-default values, then stage defaults and
	-- apply; rebuild/refresh, then warning dialog with defaults wording
	CFG.mode = "steam"
	CFG.stability = "0"
	CFG.loading = "1"
	CFG.loading_async = "1"
	CFG.diagnostics = "1"
	CFG.verbose = "1"
	ENV.call("pause_co_op_menu_gained_focus")
	ENV.LIST:set_selection(find_row_index(11))
	CONF.cfg_save_ok = false
	ENV.clear_events()
	ENV.call("pause_co_op_menu_button_x")
	ENV.call("pause_co_op_menu_revert", 0, 1)
	ENV.eq(#H.cfg_sets, 0, "reset failure staging writes nothing")
	ENV.eq(S.coop_pending_defaults, true, "reset failure staged defaults flag")
	ENV.call("pause_co_op_menu_apply")
	ENV.eq(#H.cfg_sets, 6, "reset failure attempted six writes")
	ENV.eq(#H.dialogs, 2, "reset failure adds warning dialog after confirmation")
	local last_dlg = last_dialog()
	ENV.eq(last_dlg.title, "MENU_TITLE_WARNING", "reset failure dialog title")
	ENV.contains(last_dlg.body, "Could not save the SR4 Fix defaults", "reset failure dialog body")
	ENV.eq(last_dlg.args[3], "Sr4_coop_dialog_closed", "reset failure dialog close callback")
	dgi = last_dialog_event(1)
	ENV.eq(H.events[dgi].name, "dialog_message", "reset failure event message")
	local reset_draw = last_draw_before(dgi)
	ENV.truthy(reset_draw ~= nil, "reset redraw happened before failure dialog")
	ENV.eq(tip_visible(), true, "tooltip visible after reset failure rebuild")
	ENV.eq(tip_text(), stab_info, "reset failure refreshes tooltip for kept row")
	ENV.eq(has_event_after(dgi, "draw_items"), false, "no redraw while reset failure dialog open")
	ENV.eq(has_coop_info_event(), false, "reset failure emits no overlay event")
	ENV.call("Sr4_coop_dialog_closed", 0, 0)
	ENV.eq(tip_visible(), true, "reset failure dialog close keeps tooltip visible")
	ENV.eq(tip_text(), stab_info, "reset failure dialog close restores tooltip")
	CONF.cfg_save_ok = true
	-- stale tooltip + offline steam invite: direct set_selection leaves stale
	-- description; dialog leaves it untouched; close refreshes to hidden row
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("Sr4_coop_dialog_closed", 0, 0)
	ENV.eq(tip_visible(), true, "tooltip restored on stability row before stale test")
	ENV.eq(tip_text(), stab_info, "stale test starts from stability tooltip")
	local invite_pos = find_row_index(1)
	ENV.truthy(invite_pos ~= nil, "combined invite row present")
	ENV.LIST:set_selection(invite_pos)
	ENV.eq(tip_text(), stab_info, "tooltip stale until refreshed on invite row")
	CONF.connected_network = false
	ENV.clear_events()
	ENV.call("pause_co_op_menu_button_a")
	ENV.eq(#H.dialogs, 1, "offline steam invite dialog")
	ENV.eq(last_dialog().body, "NO_NETWORK_CONNECTION", "offline steam invite body")
	ENV.eq(last_dialog().args[3], "Sr4_coop_dialog_closed", "offline steam invite callback")
	ENV.eq(tip_visible(), true, "offline invite dialog leaves tooltip untouched")
	ENV.eq(tip_text(), stab_info, "offline invite stale tooltip text untouched")
	ENV.eq(ENV.coop_info(), nil, "offline invite dialog uses no overlay")
	ENV.eq(has_coop_info_event(), false, "offline invite dialog emits no overlay event")
	ENV.call("Sr4_coop_dialog_closed", 0, 0)
	ENV.eq(tip_visible(), false, "offline invite close refreshes tooltip hidden on non-setting row")
	ENV.eq(ENV.coop_info(), nil, "offline invite close writes no overlay")
	-- stale tooltip + epic service offline
	CONF.connected_network = true
	CONF.connected_service = false
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("Sr4_coop_dialog_closed", 0, 0)
	ENV.eq(tip_visible(), true, "tooltip refreshed on stability row before epic check")
	ENV.LIST:set_selection(invite_pos)
	ENV.clear_events()
	ENV.call("pause_co_op_menu_button_a")
	ENV.eq(#H.dialogs, 1, "epic service offline dialog")
	ENV.eq(last_dialog().body, "NOT_LOGGED_IN_EPIC", "epic service offline body")
	ENV.eq(last_dialog().args[3], "Sr4_coop_dialog_closed", "epic service offline callback")
	ENV.eq(tip_visible(), true, "epic offline dialog leaves stale tooltip untouched")
	ENV.eq(has_coop_info_event(), false, "epic offline dialog emits no overlay event")
	ENV.call("Sr4_coop_dialog_closed", 0, 0)
	ENV.eq(tip_visible(), false, "epic offline close leaves non-setting row tooltip hidden")
	-- stale tooltip + not signed in
	CONF.connected_service = true
	CONF.signed_in = false
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("Sr4_coop_dialog_closed", 0, 0)
	ENV.eq(tip_visible(), true, "tooltip refreshed again before signed-in check")
	ENV.LIST:set_selection(invite_pos)
	ENV.clear_events()
	ENV.call("pause_co_op_menu_button_a")
	ENV.eq(#H.dialogs, 1, "not signed in dialog")
	ENV.eq(last_dialog().body, "MULTI_NOT_SIGNED_IN", "not signed in body")
	ENV.eq(last_dialog().args[3], "Sr4_coop_dialog_closed", "not signed in callback")
	ENV.eq(tip_visible(), true, "not-signed-in dialog leaves stale tooltip untouched")
	ENV.eq(has_coop_info_event(), false, "not-signed-in dialog emits no overlay event")
	CONF.signed_in = true
	ENV.call("Sr4_coop_dialog_closed", 0, 0)
	ENV.eq(tip_visible(), false, "signed-in close leaves non-setting row tooltip hidden")
	-- push invite hides the native tooltip; dialogs on the invite screen never
	-- touch the pause tooltip state or legacy overlay
	CONF.connected_network = true
	CONF.connected_service = true
	CONF.signed_in = true
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.steam_available = true
	ENV.call("pause_co_op_menu_cleanup")
	ENV.eq(ENV.is_destroyed(tip_h), true, "cleanup destroys first tooltip before re-init")
	ENV.eq(S.coop_tip_h, -1, "cleanup resets tooltip handle before re-init")
	ENV.clear_events()
	ENV.call("pause_co_op_menu_init")
	tip_h = tip_handle()
	ENV.truthy(tip_h ~= nil, "re-init creates a fresh tooltip object")
	ENV.eq(#ENV.created_objects, 2, "two tooltip objects created across cleanup/re-init")
	ENV.eq(S.coop_active, true, "re-init active")
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("Sr4_coop_dialog_closed", 0, 0)
	ENV.eq(tip_visible(), true, "steam-mode stability row shows tooltip")
	ENV.eq(tip_text(), stab_info, "steam-mode stability tooltip text")
	ENV.LIST:set_selection(find_row_index(1))
	ENV.eq(tip_visible(), true, "stale tooltip visible before invite push")
	ENV.setg("Coop_connect_operation", ENV.getg("COOP_ONLINE_JOIN_LIST"))
	ENV.clear_events()
	ENV.call("pause_co_op_menu_button_a")
	ENV.truthy(ENV.has_transition("push", "pause_invite_friends"), "steam invite pushes invite screen")
	ENV.eq(tip_visible(), false, "push invite hides native tooltip")
	ENV.eq(S.coop_active, true, "push invite keeps co-op screen active")
	ENV.eq(#H.coop_infos, 0, "push invite emits no overlay event")
	ENV.eq(ENV.coop_info(), nil, "push invite leaves no overlay value")
	assert_back_out_tweens(140, 83, "push invite")
	FRIENDS = { { name = "Fail", tag = "500", online = true, joinable = true, invite_ok = false } }
	ENV.getg("Sr4_state").invite_channel = "steam"
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.call("pause_invite_friends_do_responder")
	ENV.clear_events()
	ENV.truthy(#ENV.LIST.drawn >= 1, "invite list populated with failing friend")
	ENV.LIST:set_selection(1)
	ENV.call("pause_invite_friends_button_a")
	ENV.truthy(#H.dialogs > 0, "invite failure shows dialog on invite screen")
	ENV.eq(last_dialog().title, "INVITE_FAILED_TITLE", "invite failure dialog title")
	ENV.eq(last_dialog().args[3], nil, "invite-screen dialog keeps native callback")
	ENV.eq(has_coop_info_event(), false, "invite-screen dialog never touches overlay info")
	ENV.eq(#H.coop_infos, 0, "invite-screen dialog emits no overlay event")
	ENV.eq(ENV.coop_info(), nil, "invite-screen dialog leaves no overlay value")
	ENV.eq(tip_visible(), false, "invite-screen dialog leaves pause tooltip hidden")
	ENV.eq(tip_handle(), tip_h, "invite-screen dialog does not recreate tooltip")
	ENV.eq(S.coop_tip_h, tip_h, "tooltip handle unchanged on invite screen")
end

-- ===========================================================================
-- issue 13 (Lua part): dynamic names inserted via vint_insert_values_in_string
-- must be Sr4_make_label() 0x81 compact-wide blobs, not raw UTF-8 strings
-- ===========================================================================
function TESTS.issue13_insert_values_labels()
	local blob_olex = ENV.make_label_blob("Олексій")
	local blob_chen = ENV.make_label_blob("陈")
	ENV.eq(string.byte(blob_olex, 1), 0x81, "simulated blob starts with compact-wide 0x81 marker")
	ENV.eq(string.byte(blob_olex, #blob_olex), 0x80, "simulated blob ends with 0x80 terminator")
	ENV.truthy(blob_olex ~= "Олексій", "Cyrillic blob differs from raw UTF-8 name")
	ENV.truthy(blob_chen ~= "陈", "CJK blob differs from raw UTF-8 name")
	-- mock engine formatter preserves 0x81 blobs byte-for-byte
	ENV.eq(ENV.call("vint_insert_values_in_string", "TEST_TAG", { [0] = blob_olex }),
		"TEST_TAG|" .. blob_olex, "vint_insert_values_in_string leaves Cyrillic blob intact")
	ENV.eq(ENV.call("vint_insert_values_in_string", "TEST_TAG", { [0] = blob_chen }),
		"TEST_TAG|" .. blob_chen, "vint_insert_values_in_string leaves CJK blob intact")

	-- main_menu_common: silverlink/Steam/Epic login id wrapped before insertion
	load_frontend()
	ENV.simulate_label_blob = true
	CONF.login_name = "Олексій"
	ENV.setg("Main_menu_common_doc_h", 1)
	ENV.call("main_menu_silverlink_update_login", true)
	ENV.eq(ENV.obj_prop("logged_in_text", "text_tag")[1], "SL_LOGIN_DISPLAY|" .. blob_olex,
		"login display inserts Sr4_make_label blob")

	-- pause_invite_friends: invite dialog bodies carry the blob for Unicode names
	load_pause()
	pause_reset_widgets()
	ENV.simulate_label_blob = true
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.native_responder = true
	FRIENDS = {
		{ name = "Олексій", tag = "7001", online = true, playing = true, joinable = true },
		{ name = "陈", tag = "7002", online = true, playing = true, joinable = true, invite_ok = false },
	}
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.call("pause_invite_friends_do_responder")
	local d = ENV.LIST.drawn
	ENV.truthy(d ~= nil and #d == 2, "invite list populated with both Unicode personas")
	local idx_olex, idx_chen = nil, nil
	for i = 1, #d do
		if d[i].invite_tag == "Олексій" then idx_olex = i end
		if d[i].invite_tag == "陈" then idx_chen = i end
	end
	ENV.truthy(idx_olex ~= nil, "invite list keeps raw Cyrillic invite_tag")
	ENV.truthy(idx_chen ~= nil, "invite list keeps raw CJK invite_tag")
	select_row(idx_olex)
	ENV.call("pause_invite_friends_button_a")
	ENV.eq(last_dialog().title, "MP_INVITE_SENT_TITLE", "invite sent dialog for Cyrillic persona")
	ENV.eq(last_dialog().body, "MP_INVITE_SENT_BODY|" .. blob_olex,
		"invite sent dialog body receives Cyrillic blob, not raw UTF-8")
	select_row(idx_chen)
	ENV.call("pause_invite_friends_button_a")
	ENV.eq(last_dialog().title, "INVITE_FAILED_TITLE", "invite failed dialog for CJK persona")
	ENV.eq(last_dialog().body, "INVITE_FAILED_BODY|" .. blob_chen,
		"invite failed dialog body receives CJK blob, not raw UTF-8")

	-- game_lobby spinner tags: remote player name wrapped for all three texts
	lobby_setup()
	ENV.simulate_label_blob = true
	CONF.remote_player_name = "Олексій"
	CONF.coop_starting = true
	CONF.is_host = false
	ENV.call("game_lobby_set_waiting_prompt")
	ENV.eq(ENV.obj_prop("player_waiting_txt", "text_tag")[1],
		"COOP_LOBBY_WAITING_FOR_HOST|" .. blob_olex, "waiting-for-host spinner carries blob")
	CONF.is_host = true
	ENV.call("game_lobby_create_lobby")
	CONF.remote_player_name = "陈"
	ENV.call("game_lobby_joined", false)
	ENV.eq(ENV.obj_prop("player_waiting_txt", "text_tag")[1],
		"COOP_LOBBY_JOINING|" .. blob_chen, "joining spinner carries CJK blob")
	CONF.remote_player_name = "Олексій"
	ENV.call("game_lobby_disconnect")
	ENV.eq(ENV.obj_prop("player_waiting_txt", "text_tag")[1],
		"COOP_LOBBY_LEFT|" .. blob_olex, "left spinner carries blob")

	-- game_lobby invite dialog: persona / Epic invite_tag wrapped before insertion
	lobby_setup()
	ENV.simulate_label_blob = true
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.native_responder = true
	FRIENDS = {
		{ name = "Олексій", tag = "7101", online = true, playing = true, joinable = true },
		{ name = "陈", tag = "7102", online = true, playing = true, joinable = true },
	}
	lobby_retrieve_invite()
	d = ENV.LIST.drawn
	idx_olex, idx_chen = nil, nil
	for i = 1, #d do
		if d[i].invite_tag == "Олексій" then idx_olex = i end
		if d[i].invite_tag == "陈" then idx_chen = i end
	end
	ENV.truthy(idx_olex ~= nil and idx_chen ~= nil, "lobby invite list has both Unicode personas")
	select_row(idx_olex)
	ENV.call("game_lobby_invite_friend")
	ENV.eq(last_dialog().title, "MP_INVITE_SENT_TITLE", "lobby invite dialog for Cyrillic persona")
	ENV.eq(last_dialog().body, "MP_INVITE_SENT_BODY|" .. blob_olex,
		"lobby invite body receives Cyrillic blob, not raw UTF-8")
	select_row(idx_chen)
	ENV.call("game_lobby_invite_friend")
	ENV.eq(last_dialog().title, "MP_INVITE_SENT_TITLE", "lobby invite dialog for CJK persona")
	ENV.eq(last_dialog().body, "MP_INVITE_SENT_BODY|" .. blob_chen,
		"lobby invite body receives CJK blob, not raw UTF-8")
end

-- ===========================================================================
-- r133: deferred post-language-switch UI relayout (C epoch bridge)
-- ===========================================================================
function TESTS.loc_refresh_epoch_and_schedule()
	load_options_diff()
	local S = ENV.getg("Sr4_state")
	ENV.loc_epoch = 10
	-- screen enter syncs the remembered epoch and schedules nothing
	ENV.call("Sr4_loc_sync_epoch")
	ENV.eq(S.loc_epoch, 10, "sync stores current C epoch")
	ENV.eq(ENV.call("Sr4_loc_epoch"), 10, "epoch helper reads bridge value")
	ENV.eq(ENV.call("Sr4_loc_epoch_changed"), false, "unchanged epoch not reported")
	ENV.eq(#H.threads, 0, "no thread on unchanged epoch")
	ENV.loc_epoch = 11
	ENV.eq(ENV.call("Sr4_loc_epoch_changed"), true, "new epoch reported once")
	ENV.eq(S.loc_epoch, 11, "new epoch stored")
	ENV.eq(ENV.call("Sr4_loc_epoch_changed"), false, "same epoch not reported again")
	-- check_refresh consumes the change and schedules one deferred tick
	ENV.loc_epoch = 12
	ENV.clear_events()
	ENV.eq(ENV.call("Sr4_loc_check_refresh"), true, "check_refresh schedules on epoch bump")
	ENV.eq(#H.threads, 1, "one deferred tick thread started")
	ENV.eq(H.threads[1].fn, "Sr4_loc_refresh_tick", "thread name is deferred tick")
	ENV.eq(#H.delays, 0, "tick delay not run synchronously")
	ENV.eq(S.loc_epoch, 12, "epoch consumed on schedule")
	ENV.eq(ENV.call("Sr4_loc_check_refresh"), false, "second check no-op")
	ENV.eq(#H.threads, 1, "no duplicate deferred tick")
	ENV.eq(ENV.call("Sr4_loc_schedule_refresh"), true, "direct schedule returns true")
	ENV.eq(#H.threads, 2, "direct schedule adds thread")
	-- changed epoch inside check_refresh also schedules
	ENV.loc_epoch = 13
	ENV.eq(ENV.call("Sr4_loc_check_refresh"), true, "check_refresh schedules on next bump")
	ENV.eq(#H.threads, 3, "third thread for second bump")
	ENV.loc_epoch = nil
end

function TESTS.loc_refresh_options_fix_tick()
	load_options_diff()
	local S = ENV.getg("Sr4_state")
	S.options_fix_mode = true
	CFG.language = "fr"
	ENV.loc_epoch = 20
	ENV.call("pause_options_difficulty_init")
	ENV.eq(S.loc_epoch, 20, "screen enter syncs epoch")
	ENV.eq(#H.threads, 0, "enter schedules nothing")
	local ticker = ENV.make_mock_ticker()
	ENV.set_dynamic_global("vdo_newsticker.lua", "Current_ticker", ticker)
	-- open native language dialog and switch to German (result 3 -> de)
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "language dialog open")
	ENV.eq(H.dialog_open_many[1].default, 2, "dialog defaults current fr")
	ENV.loc_epoch = 21 -- C bumps epoch during sr4fix_cfg_set
	ENV.clear_events()
	ENV.call("Sr4_fix_lang_dialog_cb", 3, 0)
	ENV.eq(S.fix_lang_dialog_open, false, "dialog closed after language change")
	ENV.eq(CFG.language, "de", "language changed to de")
	ENV.eq(#H.threads, 1, "changed language scheduled one deferred relayout thread")
	ENV.eq(H.threads[1].fn, "Sr4_loc_refresh_tick", "scheduled deferred tick")
	ENV.eq(S.loc_epoch, 21, "epoch consumed at apply")
	ENV.eq(ENV.HEADER.text, "SR4 FIX", "sync redraw done before tick")
	ENV.eq(#H.draws, 1, "sync redraw happened once before deferred tick")
	ENV.eq(ticker.build_calls, 1, "sync apply rebuilt ticker once")
	-- run the deferred tick body manually: delay 0.05 then fan out
	ENV.clear_events()
	ENV.call("Sr4_loc_refresh_tick")
	ENV.eq(H.delays[1], 0.05, "deferred tick waits one scheduler delay")
	ENV.eq(#H.draws, 1, "deferred tick redraws active SR4 FIX list once")
	ENV.eq(H.draws[1].animate_list, false, "deferred relayout draw disables intro animation")
	ENV.eq(#H.draws[1].data, 3, "deferred relayout draws 3 rows")
	ENV.eq(ENV.HEADER.text, "SR4 FIX", "deferred relayout refreshes header")
	ENV.eq(ENV.LIST.drawn[1].type, TYPE_BUTTON, "deferred relayout keeps native button row")
	ENV.eq(ENV.LIST.drawn[1].label, "LANGUAGE", "deferred relayout relabels row")
	ENV.eq(ENV.LIST.drawn[1].options, nil, "deferred relayout button has no options")
	ENV.eq(#ENV.HINTBAR.hints, 2, "deferred relayout restores hints B + X")
	ENV.eq(ENV.obj_prop("tool_tip_text", "text_tag")[1], LANG_TIP_EN, "deferred relayout restores language tooltip")
	ENV.eq(ticker.build_calls, 2, "tick fan-out also refreshes newsticker")
	-- inactive guards: refresh is a no-op when mode off or screen inactive
	S.options_fix_mode = false
	ENV.clear_events()
	ENV.call("Sr4_fix_loc_refresh")
	ENV.eq(#H.draws, 0, "refresh no-op when options_fix_mode is false")
	S.options_fix_mode = true
	ENV.call("Sr4_fix_screen_leave")
	ENV.eq(S.fix_active, false, "leave clears fix_active")
	ENV.eq(S.fix_lang_dialog_open, false, "leave keeps dialog guard clear")
	ENV.clear_events()
	ENV.call("Sr4_fix_loc_refresh")
	ENV.eq(#H.draws, 0, "inactive fix screen refresh no-op")
	-- re-enter then revert that switches the live language schedules deferred relayout
	ENV.loc_epoch = 21
	ENV.call("pause_options_difficulty_init")
	ENV.eq(S.loc_epoch, 21, "re-enter syncs epoch")
	local tb = ticker.build_calls
	ENV.loc_epoch = 22
	ENV.clear_events()
	ENV.call("Sr4_fix_revert", 0, 0)
	ENV.eq(CFG.language, "auto", "revert resets language to auto")
	ENV.eq(S.fix_lang_dialog_open, false, "revert keeps dialog guard clear")
	ENV.eq(#H.threads, 1, "live revert schedules deferred relayout")
	ENV.eq(H.threads[1].fn, "Sr4_loc_refresh_tick", "revert schedules deferred tick")
	ENV.eq(S.loc_epoch, 22, "revert consumed new epoch")
	ENV.eq(ticker.build_calls, tb + 1, "revert rebuilt ticker once")
	-- revert without epoch bump writes defaults, rebuilds ticker, schedules nothing
	tb = ticker.build_calls
	CFG.subtitles_en = "1"
	ENV.clear_events()
	ENV.call("Sr4_fix_revert", 0, 0)
	ENV.eq(CFG.subtitles_en, "0", "revert without bump still resets subtitles")
	ENV.eq(#H.threads, 0, "revert without epoch change schedules nothing")
	ENV.eq(#H.draws, 1, "revert without bump still redraws screen")
	ENV.eq(ticker.build_calls, tb + 1, "revert without bump still rebuilds ticker")
	-- save failure during revert must not schedule
	tb = ticker.build_calls
	CFG.language = "de"
	ENV.loc_epoch = 23
	CONF.cfg_save_ok = false
	ENV.clear_events()
	ENV.call("Sr4_fix_revert", 0, 0)
	ENV.eq(#H.threads, 0, "failed revert schedules nothing")
	ENV.eq(CFG.language, "de", "failed revert keeps cfg language")
	ENV.eq(ticker.build_calls, tb, "failed revert does not rebuild ticker")
	ENV.eq(#H.dialogs, 1, "failed revert shows save warning")
	ENV.eq(last_dialog().title, "MENU_TITLE_WARNING", "failed revert warning title")
	ENV.eq(#H.draws, 1, "failed revert still redraws screen once")
	CONF.cfg_save_ok = true
	ENV.loc_epoch = nil
end

function TESTS.loc_refresh_pause_coop_and_invite()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.native_responder = true
	CONF.steam_available = true
	CONF.eos_available = true
	CONF.epic_available = true
	EPIC_FRIENDS = {
		{ name = "EpicAlice", id = 11, invite_tag = "e_taga", flags = 3 },
	}
	FRIENDS = standard_friends()
	local S = ENV.getg("Sr4_state")

	-- --- pause co-op options screen ---
	ENV.loc_epoch = 30
	ENV.call("pause_co_op_menu_init")
	ENV.eq(S.coop_active, true, "coop init marks screen active")
	ENV.eq(S.loc_epoch, 30, "coop init syncs epoch")
	local mode_pos = find_row_index(10)
	ENV.truthy(mode_pos ~= nil, "mode row present")
	for _ = 1, mode_pos - 1 do
		ENV.call("pause_co_op_menu_nav_down")
	end
	ENV.eq(ENV.LIST:get_id(), 10, "nav_down moves to mode row")
	local tip_h = tip_handle()
	ENV.truthy(tip_h ~= nil, "pause coop creates native tooltip object")
	ENV.truthy(tip_visible(), "mode row native tooltip visible before refresh")
	local desc_before = tip_text()
	ENV.truthy(desc_before ~= nil and desc_before ~= "", "mode row description shown before refresh")
	-- fake language change: bridge returns prefixed strings after the tick
	ENV.trl = function(en, uk) return "FR:" .. en end
	ENV.clear_events()
	ENV.call("Sr4_coop_loc_refresh")
	ENV.truthy(#H.draws >= 1, "coop loc refresh redraws list")
	ENV.eq(H.draws[#H.draws].max_buttons, 10, "coop refresh keeps 10-row cap")
	ENV.eq(ENV.LIST:get_selection(), mode_pos, "coop refresh preserves selection")
	ENV.eq(ENV.LIST:get_id(), 10, "coop refresh keeps mode row selected")
	ENV.eq(#ENV.HINTBAR.hints, 3, "coop refresh restores B+X+Apply hints on setting row")
	ENV.eq(ENV.HINTBAR.hints[2][1], CTRL_BUTTON_X, "coop refresh keeps X hint")
	ENV.eq(ENV.HINTBAR.hints[3][1], CTRL_BUTTON_Y, "coop refresh restores Apply hint")
	ENV.eq(ENV.HINTBAR.hints[3][2], "PLT_MENU_APPLY", "coop refresh Apply hint tag")
	ENV.truthy(tip_visible(), "native tooltip stays visible after coop refresh")
	ENV.truthy(tip_text() ~= desc_before, "coop refresh re-applies localized description")
	ENV.contains(tip_text(), "FR:", "coop refresh description uses bridge")
	ENV.eq(ENV.HEADER.crumb, nil, "coop refresh leaves header crumb untouched")
	ENV.eq(ENV.coop_info(), nil, "coop refresh never calls legacy overlay")
	ENV.eq(#H.coop_infos, 0, "coop refresh emits no overlay event")
	ENV.eq(#H.mouse_adds >= 2, true, "coop refresh rebinds mouse inputs")
	-- inactive after cleanup: reset body is a no-op
	ENV.call("pause_co_op_menu_cleanup")
	ENV.eq(S.coop_active, false, "coop cleanup clears active flag")
	ENV.eq(S.coop_tip_h, -1, "coop cleanup resets tooltip handle")
	ENV.eq(tip_handle(), nil, "coop cleanup removes tooltip name mapping")
	ENV.truthy(ENV.is_destroyed(tip_h), "coop cleanup destroys native tooltip object")
	ENV.eq(ENV.coop_info(), "", "coop cleanup emits only legacy overlay reset")
	ENV.eq(#H.coop_infos, 1, "coop cleanup emits one overlay reset event")
	ENV.clear_events()
	ENV.call("Sr4_coop_loc_refresh")
	ENV.eq(#H.draws, 0, "inactive coop refresh no-op")

	-- --- invite/friend-list screen ---
	ENV.trl = nil
	S.invite_channel = "epic"
	ENV.loc_epoch = 31
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.eq(S.invite_active, true, "invite init marks screen active")
	ENV.eq(S.loc_epoch, 31, "invite init syncs epoch")
	ENV.eq(ENV.HEADER.text, "COOP_MENU_INVITE", "invite header before refresh is native tag")
	ENV.trl = function(en, uk) return "FR:" .. en end
	ENV.clear_events()
	ENV.call("Sr4_invite_loc_refresh")
	ENV.eq(ENV.HEADER.text, "COOP_MENU_INVITE", "invite refresh keeps native header tag")
	ENV.truthy(#H.search_show >= 1, "invite refresh reshows search placeholder")
	ENV.eq(H.search_show[#H.search_show].placeholder, "FR:Search friends...", "invite refresh placeholder localized")
	ENV.eq(H.search_show[#H.search_show].w, 826, "invite refresh keeps search width")
	ENV.eq(#ENV.HINTBAR.hints >= 1, true, "invite refresh rebuilds hint bar")
	ENV.eq(ENV.HINTBAR.hints[1][2], "MENU_BACK", "invite refresh keeps native back hint")
	ENV.call("pause_invite_friends_exited")
	ENV.eq(S.invite_active, false, "invite exited clears active flag")
	ENV.clear_events()
	ENV.call("Sr4_invite_loc_refresh")
	ENV.eq(#H.search_show, 0, "inactive invite refresh no-op")
	ENV.eq(#H.draws, 0, "inactive invite refresh does not redraw")
	ENV.trl = nil
	ENV.loc_epoch = nil
end

function TESTS.loc_refresh_frontend_top_and_lobby()
	_ENV = ENV
	-- --- co-op top menu behind the frontend pause menu ---
	load_frontend()
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.steam_available = true
	ENV.setg("First_time", false)
	ENV.loc_epoch = 40
	ENV.call("main_menu_coop_top_init")
	local S = ENV.getg("Sr4_state")
	ENV.eq(S.coop_top_active, true, "coop top init marks screen active")
	ENV.eq(S.loc_epoch, 40, "coop top init syncs epoch")
	-- select the co-op options row (3rd row in Steam mode) to verify selection preservation
	top_select(4)
	ENV.trl = function(en, uk) return "FR:" .. en end
	ENV.clear_events()
	ENV.call("Sr4_coop_top_loc_refresh")
	ENV.truthy(#H.draws >= 1, "coop top refresh redraws list")
	ENV.eq(ENV.LIST.drawn[1].label, "MAINMENU_ONLINE_GAME", "coop top refresh keeps native online row tag")
	ENV.eq(ENV.HEADER.text, "MAINMENU_COOP", "coop top refresh keeps native header tag")
	ENV.eq(ENV.LIST:get_selection(), 3, "coop top refresh preserves selection")
	ENV.eq(ENV.LIST:get_id(), 4, "coop top refresh preserves selected options row")
	ENV.eq(#ENV.HINTBAR.hints, 1, "coop top refresh restores single back hint")
	ENV.eq(ENV.HINTBAR.hints[1][2], "MENU_BACK", "coop top refresh back hint tag")
	ENV.truthy(ENV.obj_prop("logged_in_text", "visible") ~= nil, "coop top refresh updates tooltip slot")
	ENV.call("main_menu_coop_top_cleanup")
	ENV.eq(S.coop_top_active, false, "coop top cleanup clears active flag")
	ENV.clear_events()
	ENV.call("Sr4_coop_top_loc_refresh")
	ENV.eq(#H.draws, 0, "inactive coop top refresh no-op")
	ENV.trl = nil

	-- --- game lobby screen ---
	lobby_setup()
	local S2 = ENV.getg("Sr4_state")
	ENV.eq(S2.lobby_active, true, "lobby init marks screen active")
	ENV.eq(S2.loc_epoch, ENV.loc_epoch or 1, "lobby init syncs current epoch")
	ENV.trl = function(en, uk) return "FR:" .. en end
	ENV.clear_events()
	ENV.call("Sr4_lobby_loc_refresh")
	ENV.truthy(#H.draws >= 1, "lobby main refresh redraws list")
	ENV.eq(ENV.LIST:get_selection() >= 1, true, "lobby main refresh keeps valid selection")
	-- invite sub-view active: refresh re-applies filter/hints/search placeholder
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.steam_available = true
	FRIENDS = {}
	ENV.call("game_lobby_show_invite")
	ENV.truthy(ENV.getg("Sr4_state").lobby_search_active == true, "lobby invite search active")
	ENV.clear_events()
	ENV.call("Sr4_lobby_loc_refresh")
	ENV.truthy(#H.draws >= 1, "lobby invite refresh redraws list")
	ENV.truthy(#H.search_show >= 1, "lobby invite refresh reshows search placeholder")
	ENV.eq(H.search_show[#H.search_show].placeholder, "FR:Search friends...", "lobby invite placeholder localized")
	ENV.eq(H.search_show[#H.search_show].w, 470, "lobby invite search width preserved")
	ENV.eq(ENV.LIST.drawn[1].label, "MENU_NO_FRIENDS_FOUND", "lobby invite empty rows use native tag")
	ENV.truthy(ENV.HINTBAR.visible == true, "lobby invite refresh shows hint bar")
	ENV.call("game_lobby_cleanup")
	ENV.eq(S2.lobby_active, false, "lobby cleanup clears active flag")
	ENV.clear_events()
	ENV.call("Sr4_lobby_loc_refresh")
	ENV.eq(#H.draws, 0, "inactive lobby refresh no-op")
	ENV.trl = nil
	ENV.loc_epoch = nil
end

-- ===========================================================================
-- Isolated patched dialog.lua harness: native multi-option dialog (Plan B)
-- ===========================================================================
local function make_dialog_harness()
	local env = {}
	env.assert = assert
	env.error = error
	env.pairs = pairs
	env.ipairs = ipairs
	env.type = type
	env.tostring = tostring
	env.tonumber = tonumber
	env.unpack = unpack
	env.select = select
	env.next = next
	env.setmetatable = setmetatable
	env.getmetatable = getmetatable
	env.rawget = rawget
	env.rawset = rawset
	env.pcall = pcall
	env.string = string
	env.table = table
	env.math = math
	env._GetAnyGlobalSilent = function(k) return rawget(env, k) end
	local st = {
		next_handle = 300,
		next_dialog_handle = 9001,
		creates = {},
		create_calls = {},
		nav_calls = {},
		trackers = {},
		props = {},
		audio = {},
		init_buttons = 0,
		init_constants = 0,
		document_finds = 0,
		doc_handle = 5001,
		obj_handles = {},
		next_obj_handle = 6000,
		assert_fails = {},
		force_create_nil = false,
	}
	env.assert_msg = function(cond, msg)
		if not cond then
			st.assert_fails[#st.assert_fails + 1] = tostring(msg)
			error(msg or "assert_msg failed", 2)
		end
	end
	env.vint_lib_init_buttons = function() st.init_buttons = st.init_buttons + 1 end
	env.vint_lib_init_constants = function() st.init_constants = st.init_constants + 1 end
	env.vint_document_find = function(name)
		st.document_finds = st.document_finds + 1
		st.document_name = name
		return st.doc_handle
	end
	env.vint_object_find = function(name, parent)
		local key = tostring(name) .. ":" .. tostring(parent)
		if st.obj_handles[key] == nil then
			st.obj_handles[key] = st.next_obj_handle
			st.next_obj_handle = st.next_obj_handle + 1
		end
		return st.obj_handles[key]
	end
	env.vint_set_property = function(h, prop, ...)
		st.props[#st.props + 1] = { h = h, prop = prop, value = ... }
	end
	env.vint_dataresponder_request = function(responder, fn, a, handle)
		if responder == "dialog_populate" and env.on_populate ~= nil then
			env.on_populate(handle)
		end
	end
	env.game_get_platform = function() return "PC" end
	env.game_UI_audio_play = function(name) st.audio[#st.audio + 1] = name end
	-- Widget type constants the engine normally provides alongside dialog.lua.
	env.DIALOG_WIDGET_TYPE_OPTION = 0
	env.DIALOG_WIDGET_TYPE_TITLE = 1
	env.DIALOG_WIDGET_TYPE_TEXT = 2
	env.DIALOG_WIDGET_TYPE_IMAGE = 3
	env.DIALOG_WIDGET_TYPE_SPINNER = 4
	env.dialog_box_create_internal = function(header, body, callback, priority, is_confirmation, is_spinner, opt0, opt1, opt2, opt3, default, is_close_on_death, is_close_on_damage, is_close_on_mission_end, back_option)
		local rec = {
			header = header, body = body, callback = callback, priority = priority,
			is_confirmation = is_confirmation, is_spinner = is_spinner,
			opt0 = opt0, opt1 = opt1, opt2 = opt2, opt3 = opt3,
			opt_count = (opt0 ~= nil and 1 or 0) + (opt1 ~= nil and 1 or 0) + (opt2 ~= nil and 1 or 0) + (opt3 ~= nil and 1 or 0),
			default = default,
			is_close_on_death = is_close_on_death,
			is_close_on_damage = is_close_on_damage,
			is_close_on_mission_end = is_close_on_mission_end,
			back_option = back_option,
		}
		st.creates[#st.creates + 1] = rec
		if st.force_create_nil then
			return nil
		end
		local handle = st.next_handle
		st.next_handle = handle + 1
		rec.handle = handle
		return handle
	end
	local function make_dialog_obj(kind)
		local obj = {
			kind = kind,
			handle = st.next_dialog_handle,
			morph_playing = false,
			opened = 0,
			closed = 0,
			mouse_adds = 0,
			create_calls = {},
		}
		st.next_dialog_handle = st.next_dialog_handle + 1
		function obj:set_color(a, b) self.color = { a, b } end
		function obj:hide() self.hidden = true end
		function obj:create(data, morph, cb)
			-- Mirror Vdo_dialog:create: it loops 0..widgets_count-1, so every
			-- slot must exist with a widget type or the real widget errors.
			local n = data.widgets_count or 0
			for i = 0, n - 1 do
				if data[i] == nil then
					error("dialog create: widget slot " .. tostring(i) .. " missing for widgets_count " .. tostring(n))
				end
				if type(data[i].type) ~= "number" then
					error("dialog create: widget slot " .. tostring(i) .. " has no type")
				end
			end
			local call = { data = data, count = n, morph = morph, cb = cb }
			self.create_calls[#self.create_calls + 1] = call
			st.create_calls[#st.create_calls + 1] = call
		end
		function obj:open(flag) self.opened = self.opened + 1; self.open_flag = flag end
		function obj:close() self.closed = self.closed + 1 end
		function obj:nav(step)
			st.nav_calls[#st.nav_calls + 1] = { obj = self, step = step }
			return true
		end
		function obj:add_mouse_inputs(a, b, tracker, prio)
			self.mouse_adds = self.mouse_adds + 1
			self.mouse_args = { a, b, tracker, prio }
		end
		return obj
	end
	env.Vdo_dialog = {
		new = function(self, name, idx, doc, script, global_name)
			local obj = make_dialog_obj("new")
			obj.name = name; obj.script = script; obj.global_name = global_name
			return obj
		end,
		clone = function(self, source, idx, doc, script, global_name)
			local obj = make_dialog_obj("clone")
			obj.source = source; obj.script = script; obj.global_name = global_name
			return obj
		end,
	}
	env.Vdo_input_tracker = {
		new = function()
			local tr = { inputs = {}, subscribes = {}, removed = 0 }
			function tr:add_input(name, fn, prio, ...) self.inputs[#self.inputs + 1] = { name = name, fn = fn, prio = prio } end
			function tr:remove_input(name) self.removed_input = name end
			function tr:subscribe(...) self.subscribes[#self.subscribes + 1] = { ... } end
			function tr:remove_all(flag) self.removed = self.removed + 1; self.removed_flag = flag end
			st.trackers[#st.trackers + 1] = tr
			return tr
		end,
	}
	local src = ENV.src["dialog.lua"]
		.. "\nreturn Dialogs, Sr4_dialog_extra_pending, Sr4_dialog_extra_active, Sr4_dialog_populate_extra, Sr4_dialog_clear_extras, Sr4_state\n"
	local chunk, err = loadstring(src, "dialog.lua")
	if chunk == nil then error("dialog harness loadstring failed: " .. tostring(err)) end
	setfenv(chunk, env)
	local Dialogs, pending, active, populate_extra, clear_extras, sr4_state = chunk()
	local h = {
		env = env,
		st = st,
		Dialogs = Dialogs,
		pending = pending,
		active = active,
		populate_extra = populate_extra,
		clear_extras = clear_extras,
		sr4_state = sr4_state,
		OP_NEW = 1,
		OP_CLOSE = 2,
		OP_TRANSITION = 3,
		OP_REBUILD = 16,
		W_OPTION = 0,
		W_TITLE = 1,
		W_TEXT = 2,
		W_IMAGE = 3,
		W_SPINNER = 4,
	}
	function h.init() env.dialog_init() end
	function h.build(op, handle, script)
		env.on_populate = nil
		if script ~= nil then
			env.on_populate = function(hh) script(h, hh) end
		end
		env.dialog_build(op, handle, nil)
		env.on_populate = nil
	end
	function h.push(handle, widget_type, ...)
		env.dialog_populate(handle, widget_type, ...)
	end
	function h.title(handle, title, default) h.push(handle, 1, title, default) end
	function h.text(handle, text) h.push(handle, 2, text, 0, false, false) end
	function h.option(handle, tag1, tag2, id) h.push(handle, 0, false, false, tag1, tag2, id) end
	return h
end

function TESTS.dialog_extra_ten_options()
	local labels = { "АВТО (ГРА)", "ENGLISH", "FRANÇAIS", "DEUTSCH", "ITALIANO", "ESPAÑOL", "POLSKI", "РУССКИЙ", "日本語", "УКРАЇНСЬКА" }
	local h = make_dialog_harness()
	h.init()
	local st = h.st
	ENV.eq(st.init_buttons, 1, "harness init inits button mappings")
	ENV.eq(st.init_constants, 1, "harness init inits constants")
	ENV.eq(st.document_name, "dialog", "harness init finds dialog document")
	ENV.eq(#st.trackers, 3, "PC init creates input, pause and mouse trackers")
	ENV.eq(#st.props, 2, "init sets depth on both dialog objects")
	ENV.eq(h.sr4_state.fix_lang_dialog_open, false, "helper Sr4_state created with guard false")
	-- 10 labels: first 4 native option slots, 6 appended by the Lua hook
	local handle = h.env.dialog_box_open_many("HEADER", "BODY", labels, "Sr4_fix_lang_dialog_cb", 2, h.env.DIALOG_PRIORITY_ACTION)
	ENV.eq(handle, 300, "open_many returns native handle")
	ENV.eq(#st.creates, 1, "open_many calls native create once")
	local cre = st.creates[1]
	ENV.eq(cre.header, "HEADER", "native create header")
	ENV.eq(cre.body, "BODY", "native create body")
	ENV.eq(cre.callback, "Sr4_fix_lang_dialog_cb", "native create callback")
	ENV.eq(cre.priority, 1, "native create priority ACTION")
	ENV.eq(cre.priority, h.env.DIALOG_PRIORITY_ACTION, "DIALOG_PRIORITY_ACTION is 1")
	ENV.eq(cre.is_confirmation, false, "native create not confirmation")
	ENV.eq(cre.is_spinner, false, "native create not spinner")
	ENV.eq(cre.opt0, labels[1], "native slot 0 = label 1")
	ENV.eq(cre.opt1, labels[2], "native slot 1 = label 2")
	ENV.eq(cre.opt2, labels[3], "native slot 2 = label 3")
	ENV.eq(cre.opt3, labels[4], "native slot 3 = label 4")
	ENV.eq(cre.opt_count, 4, "native create knows only first 4 labels")
	ENV.eq(cre.default, 2, "native create default index 2")
	ENV.eq(cre.is_close_on_death, true, "native create close on death")
	ENV.eq(cre.is_close_on_damage, false, "native create not close on damage")
	ENV.eq(cre.is_close_on_mission_end, true, "native create close on mission end")
	ENV.eq(cre.back_option, -1, "native create back option -1")
	local p = h.pending[handle]
	ENV.truthy(p ~= nil, "pending entry created for 10-label open")
	ENV.eq(p.expected, 4, "pending expects 4 engine option pushes")
	ENV.eq(#p.extras, 6, "pending keeps 6 extra labels")
	for i = 1, 6 do
		ENV.eq(p.extras[i], labels[4 + i], "pending extra " .. i .. " = label " .. (4 + i))
	end
	ENV.eq(h.active[handle], nil, "no active state before first TITLE")
	-- Engine pushes TITLE, TEXT, 4 OPTIONs (with non-OPTION noise in between)
	h.build(h.OP_NEW, handle, function(hh, hh_handle)
		ENV.eq(hh_handle, handle, "responder handle matches open handle")
		hh.title(handle, "HEADER", 2)
		ENV.truthy(hh.active[handle] ~= nil, "TITLE arms active state")
		ENV.eq(hh.active[handle].seen, 0, "TITLE resets seen")
		ENV.eq(hh.active[handle].expected, 4, "active keeps expected count")
		ENV.eq(#hh.active[handle].extras, 6, "active keeps extras reference")
		hh.text(handle, "BODY")
		ENV.eq(hh.active[handle].seen, 0, "TEXT does not count as option")
		for i = 1, 4 do
			hh.option(handle, labels[i], "", i - 1)
			if i < 4 then
				ENV.truthy(hh.active[handle] ~= nil, "active stays until 4th option (" .. i .. ")")
				ENV.eq(hh.active[handle].seen, i, "seen counts option " .. i)
				ENV.eq(hh.Dialogs[handle].widgets_count, i + 2, "no extras appended before 4th option (" .. i .. ")")
			else
				ENV.eq(hh.active[handle], nil, "active cleared after 4th option")
			end
		end
	end)
	local d = h.Dialogs[handle]
	ENV.truthy(d ~= nil, "Dialogs entry created by NEW_DIALOG")
	ENV.eq(d.widgets_count, 12, "TITLE + TEXT + 10 OPTION widgets")
	ENV.eq(d.default, 2, "populated default from TITLE push")
	ENV.eq(d[0].type, 1, "widget 0 is TITLE")
	ENV.eq(d[0].title, "HEADER", "TITLE title")
	ENV.eq(d[1].type, 2, "widget 1 is TEXT")
	ENV.eq(d[1].text_tag, "BODY", "TEXT text_tag")
	ENV.eq(d[1].num_lines, 0, "TEXT num_lines from push")
	ENV.eq(d[1].is_waiting, false, "TEXT is_waiting")
	ENV.eq(d[1].is_massive, false, "TEXT is_massive")
	for i = 0, 9 do
		local w = d[2 + i]
		ENV.truthy(w ~= nil, "OPTION widget exists for slot " .. (2 + i))
		ENV.eq(w.type, 0, "widget " .. (2 + i) .. " is OPTION")
		ENV.eq(w.tag_1, labels[i + 1], "OPTION " .. i .. " tag_1 = label " .. (i + 1))
		ENV.eq(w.tag_2, "", "OPTION " .. i .. " tag_2 empty")
		ENV.eq(w.option_id, i, "OPTION " .. i .. " option_id " .. i)
		ENV.eq(w.has_second_option, false, "OPTION " .. i .. " has no second option")
		ENV.eq(w.disabled, false, "OPTION " .. i .. " enabled")
	end
	ENV.eq(d[12], nil, "no 13th widget")
	ENV.eq(#st.create_calls, 1, "dialog create called once")
	ENV.eq(st.create_calls[1].count, 12, "create sees all 12 widgets")
	ENV.eq(st.create_calls[1].morph, false, "initial create non-morph")
	ENV.eq(st.create_calls[1].data, d, "create receives dialog table")
	ENV.eq(#st.nav_calls, 1, "default index > 0 triggers nav")
	ENV.eq(st.nav_calls[1].step, 2, "nav goes to default index 2")
	ENV.eq(#st.audio, 1, "NEW_DIALOG plays dialog sound")
	ENV.eq(st.audio[1], "UI_HUD_Dialog_Critical", "dialog open audio")
	ENV.truthy(h.pending[handle] ~= nil, "pending kept after extras appended (for REBUILD)")
	ENV.eq(h.pending[handle], p, "pending entry object unchanged")
	ENV.eq(h.active[handle], nil, "active cleared after append")
	ENV.eq(#st.assert_fails, 0, "dialog_build assertions all passed")
end

function TESTS.dialog_extra_native_boundaries()
	local h = make_dialog_harness()
	h.init()
	local st = h.st
	-- Native dialog_box_open with 2 options is untouched by the hook
	local nh = h.env.dialog_box_open("NATIVE", "NBODY", { [0] = "CONTROL_YES", [1] = "CONTROL_NO" }, "native_cb", 1, 1, true)
	ENV.eq(nh, 300, "native dialog_box_open returns handle")
	ENV.eq(#st.creates, 1, "native open calls create once")
	local cre = st.creates[1]
	ENV.eq(cre.header, "NATIVE", "native header")
	ENV.eq(cre.body, "NBODY", "native body")
	ENV.eq(cre.callback, "native_cb", "native callback")
	ENV.eq(cre.priority, 1, "native priority explicit")
	ENV.eq(cre.is_confirmation, true, "native confirmation flag")
	ENV.eq(cre.is_spinner, false, "native spinner false")
	ENV.eq(cre.opt0, "CONTROL_YES", "native opt0")
	ENV.eq(cre.opt1, "CONTROL_NO", "native opt1")
	ENV.eq(cre.opt2, nil, "native opt2 nil")
	ENV.eq(cre.opt3, nil, "native opt3 nil")
	ENV.eq(cre.opt_count, 2, "native create sees 2 option strings")
	ENV.eq(cre.default, 1, "native default 1")
	ENV.eq(h.pending[nh], nil, "native 2-option open creates no pending extras")
	ENV.eq(h.active[nh], nil, "native 2-option open creates no active extras")
	h.build(h.OP_NEW, nh, function(hh, handle)
		hh.title(handle, "NATIVE", 1)
		hh.text(handle, "NBODY")
		hh.option(handle, "CONTROL_YES", "", 0)
		hh.option(handle, "CONTROL_NO", "", 1)
	end)
	local d = h.Dialogs[nh]
	ENV.eq(d.widgets_count, 4, "native 2-option dialog has exactly 4 widgets")
	ENV.eq(d[0].type, 1, "native widget 0 TITLE")
	ENV.eq(d[1].type, 2, "native widget 1 TEXT")
	ENV.eq(d[2].type, 0, "native widget 2 OPTION")
	ENV.eq(d[2].tag_1, "CONTROL_YES", "native widget 2 tag")
	ENV.eq(d[2].option_id, 0, "native widget 2 option_id")
	ENV.eq(d[3].type, 0, "native widget 3 OPTION")
	ENV.eq(d[3].tag_1, "CONTROL_NO", "native widget 3 tag")
	ENV.eq(d[3].option_id, 1, "native widget 3 option_id")
	ENV.eq(d[4], nil, "native 2-option dialog has no 5th widget")
	ENV.eq(h.pending[nh], nil, "native dialog still has no pending after populate")
	ENV.eq(h.active[nh], nil, "native dialog has no active after populate")
	ENV.eq(st.create_calls[#st.create_calls].count, 4, "create sees 4 native widgets")
	ENV.eq(#st.nav_calls, 1, "native default 1 triggers nav once")
	ENV.eq(d.object.closed, 0, "native dialog not closed before close op")
	h.build(h.OP_CLOSE, nh)
	ENV.eq(d.object.closed, 1, "native dialog closed once")
	-- Native spinner/text-only dialog (0 options)
	local sh = h.env.dialog_box_open("SPIN", "SBODY", {}, "spin_cb", 0, 1, false, true)
	ENV.eq(h.pending[sh], nil, "spinner dialog has no pending")
	h.build(h.OP_NEW, sh, function(hh, handle)
		hh.title(handle, "SPIN", 0)
		hh.text(handle, "SBODY")
	end)
	local sd = h.Dialogs[sh]
	ENV.eq(sd.widgets_count, 2, "spinner dialog TITLE+TEXT only")
	ENV.eq(sd.default, 0, "spinner default 0")
	ENV.eq(#st.nav_calls, 1, "spinner default 0 does not nav")
	h.build(h.OP_CLOSE, sh)
	-- 0 labels and nil labels return nil and never call native create
	local creates_before = #st.creates
	ENV.eq(h.env.dialog_box_open_many("H", "B", {}, "cb", 0, 1), nil, "open_many with 0 labels returns nil")
	ENV.eq(h.env.dialog_box_open_many("H", "B", nil, "cb", 0, 1), nil, "open_many with nil labels returns nil")
	ENV.eq(#st.creates, creates_before, "open_many nil/empty labels never calls native create")
	ENV.eq(next(h.pending), nil, "no pending entries after rejected opens")
	-- Native create returning nil: open_many returns nil and registers no pending
	st.force_create_nil = true
	ENV.eq(h.env.dialog_box_open_many("H", "B", { "1", "2", "3", "4", "5" }, "cb", 0, 1), nil, "open_many propagates native create nil")
	ENV.eq(next(h.pending), nil, "failed native create leaves no pending entry")
	st.force_create_nil = false
	-- <= 4 labels: no pending, every label passed through the 4 native slots
	local handles = {}
	for n = 1, 4 do
		local ls = {}
		for i = 1, n do ls[i] = "L" .. i end
		local ph = h.env.dialog_box_open_many("H" .. n, "B" .. n, ls, "cb" .. n, 0, 1)
		ENV.truthy(ph ~= nil, "open_many " .. n .. " label(s) returns handle")
		ENV.eq(h.pending[ph], nil, n .. " label(s) creates no pending extras")
		local c = st.creates[#st.creates]
		ENV.eq(c.opt_count, n, n .. " label(s) all passed natively")
		ENV.eq(c.opt0, ls[1], n .. " label(s) opt0")
		if n >= 2 then ENV.eq(c.opt1, ls[2], n .. " label(s) opt1") end
		if n >= 3 then ENV.eq(c.opt2, ls[3], n .. " label(s) opt2") end
		if n >= 4 then ENV.eq(c.opt3, ls[4], n .. " label(s) opt3") end
		handles[n] = ph
	end
	h.build(h.OP_NEW, handles[4], function(hh, handle)
		hh.title(handle, "H4", 0)
		hh.text(handle, "B4")
		for i = 1, 4 do hh.option(handle, "L" .. i, "", i - 1) end
	end)
	local d4 = h.Dialogs[handles[4]]
	ENV.eq(d4.widgets_count, 6, "4-label dialog has TITLE+TEXT+4 options only")
	ENV.eq(d4[6], nil, "4-label dialog has no 7th widget")
	ENV.eq(h.active[handles[4]], nil, "4-label dialog leaves no active state")
	h.build(h.OP_CLOSE, handles[4])
	-- 5 labels: one extra appended after the 4 native OPTION pushes
	local ls5 = { "a", "b", "c", "d", "e" }
	local h5 = h.env.dialog_box_open_many("H5", "B5", ls5) -- callback/priority/default omitted
	ENV.eq(h.pending[h5] ~= nil, true, "5 labels creates pending")
	ENV.eq(h.pending[h5].expected, 4, "5 labels expected 4")
	ENV.eq(#h.pending[h5].extras, 1, "5 labels keeps 1 extra")
	ENV.eq(h.pending[h5].extras[1], "e", "5 labels extra is label 5")
	local c5 = st.creates[#st.creates]
	ENV.eq(c5.callback, "dialog_box_do_nothing", "open_many nil callback falls back to do_nothing")
	ENV.eq(c5.priority, 1, "open_many nil priority falls back to ACTION")
	ENV.eq(c5.default, 0, "open_many nil default falls back to 0")
	ENV.eq(c5.opt0, "a", "5-label opt0")
	ENV.eq(c5.opt3, "d", "5-label opt3")
	ENV.eq(c5.is_confirmation, false, "5-label open_many not confirmation")
	ENV.eq(c5.is_spinner, false, "5-label open_many not spinner")
	ENV.eq(c5.is_close_on_death, true, "5-label close on death")
	ENV.eq(c5.is_close_on_damage, false, "5-label close on damage false")
	ENV.eq(c5.is_close_on_mission_end, true, "5-label close on mission end")
	ENV.eq(c5.back_option, -1, "5-label back option -1")
	h.build(h.OP_NEW, h5, function(hh, handle)
		hh.title(handle, "H5", 0)
		hh.text(handle, "B5")
		for i = 1, 4 do hh.option(handle, ls5[i], "", i - 1) end
	end)
	local d5 = h.Dialogs[h5]
	ENV.eq(d5.widgets_count, 7, "5-label dialog has TITLE+TEXT+5 options")
	ENV.eq(d5[6].tag_1, "e", "5-label extra tag_1")
	ENV.eq(d5[6].option_id, 4, "5-label extra option_id 4")
	ENV.eq(d5[6].tag_2, "", "5-label extra tag_2 empty")
	ENV.eq(d5[6].has_second_option, false, "5-label extra no second option")
	ENV.eq(d5[6].disabled, false, "5-label extra enabled")
	ENV.eq(d5[7], nil, "5-label dialog has no 8th widget")
	h.build(h.OP_CLOSE, h5)
	ENV.eq(h.pending[h5], nil, "close clears 5-label pending")
	ENV.eq(h.active[h5], nil, "close clears 5-label active")
	ENV.eq(#st.assert_fails, 0, "dialog_build assertions all passed")
end

function TESTS.dialog_extra_rebuild_close_reuse()
	local labels = { "L1", "L2", "L3", "L4", "L5", "L6", "L7", "L8", "L9", "L10" }
	local h = make_dialog_harness()
	h.init()
	local st = h.st
	-- 1) Queue pending for a 10-label dialog (not built yet)
	local handle = h.env.dialog_box_open_many("HDR", "BODY", labels, "cb", 3, 1)
	ENV.eq(handle, 300, "10-label open handle")
	local pending_obj = h.pending[handle]
	ENV.truthy(pending_obj ~= nil, "pending queued before engine populate")
	-- 2) Native 2-option dialog on another handle opens/closes while pending waits
	local native_h = h.env.dialog_box_open("REAL", "RBODY", { [0] = "Y", [1] = "N" }, "rcb", 0, 1)
	ENV.truthy(native_h ~= handle, "native dialog uses another handle")
	ENV.eq(h.pending[native_h], nil, "native handle has no pending")
	h.build(h.OP_NEW, native_h, function(hh, hh_handle)
		-- A TITLE for this unrelated handle must not touch the other pending entry
		hh.title(hh_handle, "REAL", 0)
		hh.text(hh_handle, "RBODY")
		hh.option(hh_handle, "Y", "", 0)
		hh.option(hh_handle, "N", "", 1)
	end)
	local nd = h.Dialogs[native_h]
	ENV.eq(nd.widgets_count, 4, "unrelated native dialog has 4 widgets only")
	ENV.eq(nd[4], nil, "unrelated native dialog got no pending extras")
	ENV.eq(h.active[native_h], nil, "unrelated TITLE arms nothing for native handle")
	ENV.eq(h.active[handle], nil, "unrelated native dialog leaves pending handle inactive")
	ENV.eq(h.pending[handle], pending_obj, "unrelated native dialog leaves pending entry intact")
	ENV.eq(#h.pending[handle].extras, 6, "pending extras size intact")
	h.build(h.OP_CLOSE, native_h)
	ENV.eq(h.pending[handle], pending_obj, "closing unrelated native dialog leaves pending intact")
	ENV.eq(h.pending[native_h], nil, "closing unrelated dialog clears its (absent) pending")
	ENV.eq(h.active[native_h], nil, "closing unrelated dialog leaves no active")
	-- 3) Open the 10-label dialog; an unrelated live TITLE mid-stream must not disturb it
	local function push_ten(hh, hh_handle, noise_handle)
		hh.title(hh_handle, "HDR", 3)
		hh.text(hh_handle, "BODY")
		hh.option(hh_handle, labels[1], "", 0)
		hh.option(hh_handle, labels[2], "", 1)
		if noise_handle ~= nil and hh.Dialogs[noise_handle] ~= nil then
			local seen_before = hh.active[hh_handle] and hh.active[hh_handle].seen
			hh.push(noise_handle, hh.W_TITLE, "NOISE TITLE", 0)
			ENV.truthy(hh.active[hh_handle] ~= nil, "unrelated TITLE mid-stream keeps this handle active")
			ENV.eq(hh.active[hh_handle].seen, seen_before, "unrelated TITLE mid-stream keeps seen count")
		end
		hh.option(hh_handle, labels[3], "", 2)
		hh.option(hh_handle, labels[4], "", 3)
	end
	local function check_ten(tag)
		local td = h.Dialogs[handle]
		ENV.eq(td.widgets_count, 12, tag .. ": widgets_count 12")
		for i = 0, 11 do
			ENV.truthy(td[i] ~= nil, tag .. ": widget " .. i .. " present")
		end
		ENV.eq(td[12], nil, tag .. ": no 13th widget")
		ENV.eq(td.default, 3, tag .. ": default 3")
		ENV.eq(td[0].type, 1, tag .. ": widget 0 TITLE")
		ENV.eq(td[0].title, "HDR", tag .. ": TITLE title")
		ENV.eq(td[1].type, 2, tag .. ": widget 1 TEXT")
		ENV.eq(td[1].text_tag, "BODY", tag .. ": TEXT text_tag")
		for i = 0, 9 do
			ENV.eq(td[2 + i].type, 0, tag .. ": widget " .. (2 + i) .. " OPTION")
			ENV.eq(td[2 + i].tag_1, labels[i + 1], tag .. ": option " .. i .. " tag")
			ENV.eq(td[2 + i].option_id, i, tag .. ": option " .. i .. " id")
		end
		return td
	end
	h.build(h.OP_NEW, handle, function(hh, hh_handle) push_ten(hh, hh_handle, native_h) end)
	local d = check_ten("initial")
	ENV.eq(h.pending[handle], pending_obj, "pending entry kept after initial append")
	ENV.eq(h.active[handle], nil, "initial append leaves no active state")
	ENV.eq(st.create_calls[#st.create_calls].morph, false, "initial create non-morph")
	ENV.eq(st.create_calls[#st.create_calls].count, 12, "initial create sees 12 widgets")
	-- 4) REBUILD: engine resets widgets_count=0 and re-pushes TITLE/TEXT/4 OPTIONs
	local nav_before = #st.nav_calls
	h.build(h.OP_REBUILD, handle, function(hh, hh_handle) push_ten(hh, hh_handle, native_h) end)
	check_ten("rebuild")
	ENV.eq(h.pending[handle], pending_obj, "rebuild keeps the same pending entry")
	ENV.eq(h.active[handle], nil, "rebuild append leaves no active state")
	local rc = st.create_calls[#st.create_calls]
	ENV.eq(rc.morph, true, "rebuild create is a morph")
	ENV.eq(rc.count, 12, "rebuild create sees 12 widgets")
	ENV.eq(rc.cb, h.env.dialog_box_morph_done, "rebuild passes morph_done callback")
	ENV.eq(#st.nav_calls, nav_before + 1, "rebuild re-navigates to default")
	ENV.eq(st.nav_calls[#st.nav_calls].step, 3, "rebuild nav default 3")
	-- second rebuild must still produce exactly 12 (no duplicate accumulation)
	h.build(h.OP_REBUILD, handle, function(hh, hh_handle) push_ten(hh, hh_handle, nil) end)
	check_ten("second rebuild")
	-- 5) CLOSE clears pending and active (slot object is shared across dialogs)
	local closed_before = h.Dialogs[handle].object.closed
	h.build(h.OP_CLOSE, handle)
	local closed_table = h.Dialogs[handle]
	ENV.eq(closed_table.object.closed, closed_before + 1, "dialog object closed")
	ENV.eq(h.pending[handle], nil, "CLOSE clears pending entry")
	ENV.eq(h.active[handle], nil, "CLOSE clears active entry")
	-- 6) Handle reuse: same handle number for a 2-label dialog must not inherit extras
	st.next_handle = handle
	local h2 = h.env.dialog_box_open_many("H2", "B2", { "x", "y" }, "cb2", 0, 1)
	ENV.eq(h2, handle, "2-label dialog reuses closed handle")
	ENV.eq(h.pending[h2], nil, "reused handle has no pending for 2 labels")
	h.build(h.OP_NEW, h2, function(hh, hh_handle)
		hh.title(hh_handle, "H2", 0)
		hh.text(hh_handle, "B2")
		hh.option(hh_handle, "x", "", 0)
		hh.option(hh_handle, "y", "", 1)
	end)
	local rd = h.Dialogs[h2]
	ENV.truthy(rd ~= closed_table, "NEW_DIALOG replaces the Dialogs table for reused handle")
	ENV.eq(rd.widgets_count, 4, "reused handle 2-label dialog has 4 widgets")
	ENV.eq(rd[0].title, "H2", "reused handle TITLE")
	ENV.eq(rd[2].tag_1, "x", "reused handle first option")
	ENV.eq(rd[3].tag_1, "y", "reused handle second option")
	ENV.eq(rd[4], nil, "reused handle has no stale extra widgets")
	h.build(h.OP_CLOSE, h2)
	ENV.eq(h.pending[h2], nil, "reused handle stays pending-free after close")
	-- 7) Reuse the handle again for a fresh 10-label dialog, then for a native dialog
	st.next_handle = handle
	local h10 = h.env.dialog_box_open_many("H10", "B10", labels, "cb10", 1, 1)
	ENV.eq(h10, handle, "10-label dialog reuses closed handle")
	ENV.eq(h.pending[h10] ~= nil, true, "reused handle queues fresh pending for 10 labels")
	h.build(h.OP_NEW, h10, function(hh, hh_handle) push_ten(hh, hh_handle, nil) end)
	check_ten("reused 10-label dialog")
	h.build(h.OP_CLOSE, h10)
	ENV.eq(h.pending[h10], nil, "reused 10-label close clears pending")
	st.next_handle = handle
	local n2 = h.env.dialog_box_open("REAL2", "R2", { [0] = "Y", [1] = "N" }, "rcb2", 0, 1)
	ENV.eq(n2, handle, "native dialog reuses closed handle")
	ENV.eq(h.pending[n2], nil, "reused handle native open has no pending")
	h.build(h.OP_NEW, n2, function(hh, hh_handle)
		hh.title(hh_handle, "REAL2", 0)
		hh.text(hh_handle, "R2")
		hh.option(hh_handle, "Y", "", 0)
		hh.option(hh_handle, "N", "", 1)
	end)
	local nd2 = h.Dialogs[n2]
	ENV.eq(nd2.widgets_count, 4, "reused handle native dialog has 4 widgets")
	ENV.eq(nd2[4], nil, "reused handle native dialog has no extras")
	h.build(h.OP_CLOSE, n2)
	-- 8) CLOSE in the middle of the push sequence clears active + pending too
	local mid = h.env.dialog_box_open_many("MID", "MBODY", labels, "cbmid", 2, 1)
	ENV.truthy(h.pending[mid] ~= nil, "mid-sequence dialog pending queued")
	h.build(h.OP_NEW, mid, function(hh, hh_handle)
		hh.title(hh_handle, "MID", 2)
		hh.text(hh_handle, "MBODY")
		hh.option(hh_handle, labels[1], "", 0)
		hh.option(hh_handle, labels[2], "", 1)
	end)
	ENV.eq(h.Dialogs[mid].widgets_count, 4, "mid-sequence dialog has only 4 widgets so far")
	ENV.truthy(h.active[mid] ~= nil, "mid-sequence dialog active after 2 options")
	ENV.eq(h.active[mid].seen, 2, "mid-sequence seen count 2")
	ENV.truthy(h.pending[mid] ~= nil, "mid-sequence pending still queued")
	h.build(h.OP_CLOSE, mid)
	ENV.eq(h.active[mid], nil, "CLOSE mid-sequence clears active")
	ENV.eq(h.pending[mid], nil, "CLOSE mid-sequence clears pending")
	st.next_handle = mid
	local after = h.env.dialog_box_open_many("AFTER", "ABODY", { "p", "q" }, "cba", 0, 1)
	ENV.eq(after, mid, "post-mid-close handle reused")
	ENV.eq(h.pending[after], nil, "post-mid-close reused handle has no pending")
	h.build(h.OP_NEW, after, function(hh, hh_handle)
		hh.title(hh_handle, "AFTER", 0)
		hh.text(hh_handle, "ABODY")
		hh.option(hh_handle, "p", "", 0)
		hh.option(hh_handle, "q", "", 1)
	end)
	local ad = h.Dialogs[after]
	ENV.eq(ad.widgets_count, 4, "post-mid-close dialog has 4 widgets only")
	ENV.eq(ad[4], nil, "cleared active/pending leave no stale extras")
	h.build(h.OP_CLOSE, after)
	-- direct helper: Sr4_dialog_clear_extras clears both maps
	h.pending[555] = { extras = { "z" }, expected = 4 }
	h.active[555] = { extras = { "z" }, expected = 4, seen = 1 }
	h.clear_extras(555)
	ENV.eq(h.pending[555], nil, "Sr4_dialog_clear_extras clears pending")
	ENV.eq(h.active[555], nil, "Sr4_dialog_clear_extras clears active")
	ENV.eq(#st.assert_fails, 0, "dialog_build assertions all passed")
end
