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
	ENV.eq(#d, 5, "EOS rows count")
	ENV.eq(d[1].label, "STEAM ONLINE", "row1 label")
	ENV.eq(d[1].id, 1, "row1 id")
	ENV.eq(d[1].type, TYPE_BUTTON, "row1 type")
	ENV.eq(d[2].label, "EPIC ONLINE", "row2 label")
	ENV.eq(d[2].id, 6, "row2 id")
	ENV.eq(d[3].id, 2, "syslink row id")
	ENV.eq(d[3].label, "MULTI_GAMETYPE_1", "syslink row label")
	ENV.eq(d[4].id, 5, "epic link row id")
	ENV.eq(d[4].label, "MULTI_EOS_LINK_ACCOUNT", "link label")
	ENV.eq(d[5].id, 4, "options row id")
	ENV.eq(d[5].label, "COOP_OPTIONS", "options label")
	ENV.eq(ENV.HEADER.text, "MAINMENU_COOP", "top header")
	CONF.epic_linked = true
	top_rebuild()
	d = ENV.LIST.drawn
	ENV.eq(d[4].label, "MULTI_EOS_UNLINK_ACCOUNT", "unlink label when linked")
end

function TESTS.top_rows_steam()
	load_frontend()
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.steam_available = true
	CONF.epic_linked = false
	top_rebuild()
	local d = ENV.LIST.drawn
	ENV.eq(#d, 4, "Steam rows count (no Epic link row)")
	ENV.eq(d[1].label, "STEAM ONLINE", "row1 label")
	ENV.eq(d[1].id, 1, "row1 id")
	ENV.eq(d[2].label, "EPIC ONLINE", "row2 label")
	ENV.eq(d[2].id, 6, "row2 id")
	ENV.eq(d[3].id, 2, "syslink row id")
	ENV.eq(d[4].id, 4, "options row id")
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
	ENV.eq(last_prop("visible"), true, "steam row tooltip visible")
	local text = last_prop("text_tag")
	ENV.contains(text, "Steam friends list", "steam tooltip text")
	top_select(6)
	ENV.call("main_menu_coop_top_update_tooltip")
	text = last_prop("text_tag")
	ENV.contains(text, "mode=eos", "epic row tooltip in steam mode mentions mode=eos")
	top_select(2)
	ENV.call("main_menu_coop_top_update_tooltip")
	ENV.eq(last_prop("visible"), false, "syslink row hides tooltip")
	top_select(4)
	ENV.call("main_menu_coop_top_update_tooltip")
	ENV.eq(last_prop("visible"), false, "options row hides tooltip")

	-- EOS mode (tooltip handler stays installed; no re-init needed)
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	top_select(1)
	ENV.call("main_menu_coop_top_update_tooltip")
	ENV.contains(last_prop("text_tag"), "cross-play", "steam row tooltip in EOS mode")
	CONF.steam_available = false
	top_select(1)
	ENV.call("main_menu_coop_top_update_tooltip")
	ENV.contains(last_prop("text_tag"), "mode=eos", "steam unavailable notice")
	CONF.steam_available = true
	top_select(6)
	ENV.call("main_menu_coop_top_update_tooltip")
	ENV.contains(last_prop("text_tag"), "Epic friends list", "epic tooltip in EOS mode")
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
	ENV.contains(last_prop("text_tag"), "cross-play", "steam tooltip in EOS init")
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

	-- Steam row in Steam mode -> check thread, channel steam
	top_select(1)
	ENV.call("main_menu_coop_top_button_a")
	ENV.eq(count_thread("mm_coop_top_check_live"), 1, "steam row starts live check")
	ENV.eq(ENV.getg("Sr4_state").coop_channel, "steam", "channel steam")
	ENV.eq(#H.dialogs, 0, "no dialog on steam row")

	-- Epic row in Steam mode -> notice + input resubscribe, no thread
	top_select(6)
	ENV.call("main_menu_coop_top_button_a")
	ENV.eq(count_thread("mm_coop_top_check_live"), 1, "no live check for epic row in steam mode")
	ENV.eq(last_dialog().title, "MENU_TITLE_NOTICE", "epic row notice title")
	ENV.contains(last_dialog().body, "mode=eos", "epic notice mentions mode=eos")
	ENV.eq(H.subscribes[#H.subscribes].flag, true, "input resubscribed after notice")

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
	CONF.steam_available = false
	top_rebuild()
	top_select(1)
	ENV.call("main_menu_coop_top_button_a")
	ENV.eq(count_thread("mm_coop_top_check_live"), 1, "steam row blocked when steam unavailable in EOS mode")
	ENV.eq(last_dialog().title, "MENU_TITLE_NOTICE", "steam unavailable notice title")
	ENV.contains(last_dialog().body, "mode=eos", "steam unavailable body explains mode")
	ENV.eq(H.subscribes[#H.subscribes].flag, true, "input resubscribed after unavailable notice")

	CONF.steam_available = true
	top_select(1)
	ENV.call("main_menu_coop_top_button_a")
	ENV.eq(count_thread("mm_coop_top_check_live"), 2, "steam row works in EOS mode when steam available")
	ENV.eq(ENV.getg("Sr4_state").coop_channel, "steam", "channel steam in EOS mode")

	top_select(6)
	ENV.call("main_menu_coop_top_button_a")
	ENV.eq(count_thread("mm_coop_top_check_live"), 3, "epic row works in EOS mode")
	ENV.eq(ENV.getg("Sr4_state").coop_channel, "epic", "channel epic")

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
	ENV.eq(ENV.HEADER.text, "STEAM ONLINE", "steam header via channel")
	local d = ENV.LIST.drawn
	ENV.eq(d[1].label, "MULTI_JOIN_FRIEND", "join row common")
	ENV.eq(d[4].label, "MULTI_MATCHMAKING", "steam matchmaking label")
	ENV.eq(d[4].id, 4, "matchmaking index intact")
	-- fallback without explicit channel
	ENV.getg("Sr4_state").coop_channel = ""
	ENV.call("main_menu_coop_gained_focus")
	ENV.eq(ENV.HEADER.text, "STEAM ONLINE", "steam header fallback")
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
	ENV.eq(ENV.HEADER.text, "EPIC ONLINE", "epic header via channel")
	ENV.eq(ENV.LIST.drawn[4].label, "MULTI_MATCHMAKING_EPIC", "epic matchmaking label")
	ENV.getg("Sr4_state").coop_channel = "steam"
	ENV.call("main_menu_coop_gained_focus")
	ENV.eq(ENV.HEADER.text, "STEAM ONLINE", "steam header via channel in EOS mode")
	ENV.eq(ENV.LIST.drawn[4].label, "MULTI_MATCHMAKING_EPIC", "epic matchmaking persists")
	ENV.getg("Sr4_state").coop_channel = ""
	ENV.call("main_menu_coop_gained_focus")
	ENV.eq(ENV.HEADER.text, "EPIC ONLINE", "epic header fallback")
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
	ENV.getg("Sr4_state").pending_join_kind = ""
	ENV.getg("Sr4_state").pending_join_tag = ""
	ENV.getg("Sr4_state").coop_channel = ""
	ENV.getg("Sr4_state").invite_channel = ""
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

	-- Epic invite list: native Epic friends ONLY, Epic header + EOS overlay.
	S.invite_channel = "epic"
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.eq(ENV.HEADER.text, "INVITE EPIC FRIENDS", "epic invite header")
	ENV.eq(H.overlay.epic, 1, "epic overlay opened for epic invite list")
	ENV.eq(H.overlay.steam, 0, "steam overlay not opened for epic invite list")
	ENV.eq(#H.threads, 1, "init starts network check thread")
	ENV.eq(H.threads[1].fn, "pause_invite_check_for_network", "network check thread name")

	ENV.call("pause_invite_friends_do_responder")
	ENV.eq(#H.native_requests, 1, "native responder requested for epic invite")
	ENV.eq(H.native_requests[1].responder, "coop_list_responder", "responder name")
	ENV.eq(H.native_requests[1].fn, "pause_invite_friends_populate", "populate callback")
	local d = ENV.LIST.drawn
	ENV.eq(#d, 2, "epic invite list has only Epic friends (no Steam rows)")
	ENV.eq(d[1].label, "EpicAlice (Epic)", "epic row 1 label with (Epic) suffix")
	ENV.eq(d[1].raw_label, "EpicAlice", "epic row 1 raw label kept")
	ENV.eq(d[1].channel, "epic", "epic row 1 channel")
	ENV.eq(d[1].epic_index, 0, "epic row 1 epic_index")
	ENV.eq(d[1].invite_tag, "e_taga", "epic row 1 invite_tag")
	ENV.eq(d[1].invite_flags, 3, "epic row 1 invite_flags preserved")
	ENV.eq(d[1].id, 1, "epic row 1 id")
	ENV.eq(d[2].label, "EpicBob (Epic)", "epic row 2 label with (Epic) suffix")
	ENV.eq(d[2].epic_index, 1, "epic row 2 epic_index")
	ENV.truthy(#H.label_calls >= 2, "native names passed through label helper")
	ENV.eq(H.label_calls[#H.label_calls].suffix, " (Epic)", "native Epic row carries (Epic) suffix")
	ENV.eq(H.hints[#H.hints][1][1], CTRL_MENU_BUTTON_B, "invite hints start with back")
	ENV.eq(#H.hints[#H.hints], 1, "epic invite hints only back")

	-- Steam invite list in EOS mode: Steam friends ONLY, Steam header + overlay, no native call.
	S.invite_channel = "steam"
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.eq(ENV.HEADER.text, "INVITE STEAM FRIENDS", "steam invite header")
	ENV.eq(H.overlay.steam, 1, "steam overlay opened for steam invite list")
	ENV.eq(H.overlay.epic, 1, "epic overlay not opened again for steam invite list")
	ENV.call("pause_invite_friends_do_responder")
	ENV.eq(#H.native_requests, 1, "native responder not requested for steam invite list")
	d = ENV.LIST.drawn
	ENV.eq(#d, 3, "steam invite list has only Steam friends")
	ENV.eq(d[1].label, "JoinHost (Steam)", "steam row 1 label with (Steam) suffix")
	ENV.eq(d[1].channel, "steam", "steam row 1 channel")
	ENV.eq(d[1].tag, "1004", "steam row 1 tag")
	ENV.eq(d[1].invite_tag, "JoinHost", "steam row 1 invite_tag is persona name")
	ENV.eq(d[1].invite_flags, 7, "steam row 1 invite_flags joinable")
	ENV.eq(d[1].id, 1, "steam row 1 id")
	ENV.eq(d[2].label, "Zed (Steam)", "steam row 2 label (playing before online-only)")
	ENV.eq(d[3].label, "Amy (Steam)", "steam row 3 label")
	ENV.eq(d[3].invite_flags, 1, "steam row 3 invite_flags online only")
	for i = 1, #d do
		ENV.eq(d[i].channel, "steam", "steam-only row " .. i .. " channel")
	end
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
	ENV.eq(ENV.HEADER.text, "INVITE STEAM FRIENDS", "steam mode invite header")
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
	ENV.eq(#H.hints[#H.hints], 1, "steam mode invite hints only back")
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
	ENV.eq(#H.threads, 1, "init starts network check")
	ENV.call("pause_invite_friends_get_data")
	ENV.eq(H.threads[2].fn, "pause_invite_refresh_syslink", "online join uses refresh thread")
	-- Refresh is already in progress (Search_thread ~= -1): Y must not start another.
	ENV.call("pause_invite_friends_button_y")
	ENV.eq(#H.threads, 2, "button_y ignored while refresh thread is running")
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
	ENV.eq(#H.threads, 3, "button_y starts refresh after previous refresh finished")
	ENV.eq(H.threads[3].fn, "pause_invite_refresh_syslink", "button_y refresh thread name")
	ENV.eq(#H.hints[#H.hints], 2, "PC online join hints: back + refresh")
	ENV.eq(H.hints[#H.hints][2][1], CTRL_BUTTON_Y, "refresh hint on Y")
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
	ENV.eq(#d, 2, "epic invite list contains only Epic rows")
	ENV.eq(d[1].label, "EpicOne (Epic)", "epic row 1 label")
	ENV.eq(d[2].label, "EpicTwo (Epic)", "epic row 2 label")
	ENV.eq(d[2].epic_index, 1, "row 2 epic_index")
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

	-- Steam invite list in EOS mode: Steam friend only, Steam overlay, no native calls.
	CONF.can_send_invite = true
	CONF.send_invite_ok = true
	S.invite_channel = "steam"
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.eq(H.overlay.steam, 1, "steam overlay for steam invite list in EOS mode")
	ENV.eq(H.overlay.epic, 1, "epic overlay count unchanged for steam invite list")
	ENV.call("pause_invite_friends_do_responder")
	ENV.eq(#H.native_requests, 1, "native responder not called for steam invite list")
	d = ENV.LIST.drawn
	ENV.eq(#d, 1, "steam invite list contains only Steam rows")
	ENV.eq(d[1].label, "SteamPal (Steam)", "steam-only row label with suffix")
	ENV.eq(d[1].channel, "steam", "steam-only row channel")
	local native_sent = #H.invites_native
	select_row(1)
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
	ENV.truthy(find_row_index(8) ~= nil, "steam invite row present in EOS mode")
	ENV.truthy(find_row_index(9) ~= nil, "epic invite row present in EOS mode")
	ENV.eq(d[find_row_index(8)].label, "INVITE STEAM FRIENDS", "steam invite row label")
	ENV.eq(d[find_row_index(8)].disabled, false, "steam invite row enabled when joinable")
	ENV.eq(d[find_row_index(9)].label, "INVITE EPIC FRIENDS", "epic invite row label")
	ENV.eq(d[find_row_index(9)].disabled, false, "epic invite row enabled when joinable")
	-- not joinable disables both invite rows
	CONF.joinable = false
	ENV.call("pause_co_op_menu_init")
	d = ENV.LIST.drawn
	ENV.eq(d[find_row_index(8)].disabled, true, "steam invite row disabled when not joinable")
	ENV.eq(d[find_row_index(9)].disabled, true, "epic invite row disabled when not joinable")
	CONF.joinable = true
	ENV.call("pause_co_op_menu_init")
	-- Steam invite row pushes Steam invite channel even in EOS mode
	ENV.LIST:set_selection(find_row_index(8))
	ENV.setg("Coop_connect_operation", 1)
	ENV.call("pause_co_op_menu_button_a")
	ENV.eq(ENV.getg("Sr4_state").invite_channel, "steam", "steam invite row selects steam channel")
	ENV.eq(ENV.getg("Coop_connect_operation"), 0, "steam invite sets COOP_INVITE_LIST")
	ENV.truthy(ENV.has_transition("push", "pause_invite_friends"), "steam invite pushes pause_invite_friends")
	-- Epic invite row pushes Epic invite channel
	ENV.clear_events()
	ENV.LIST:set_selection(find_row_index(9))
	ENV.call("pause_co_op_menu_button_a")
	ENV.eq(ENV.getg("Sr4_state").invite_channel, "epic", "epic invite row selects epic channel")
	ENV.eq(ENV.getg("Coop_connect_operation"), 0, "epic invite sets COOP_INVITE_LIST")
	ENV.truthy(ENV.has_transition("push", "pause_invite_friends"), "epic invite pushes pause_invite_friends")
	-- Epic invite requires the EOS service; Steam invite does not
	ENV.clear_events()
	CONF.connected_service = false
	ENV.LIST:set_selection(find_row_index(9))
	ENV.call("pause_co_op_menu_button_a")
	ENV.eq(#H.transitions, 0, "epic invite blocked when EOS service offline")
	ENV.eq(last_dialog().title, "MENU_TITLE_WARNING", "epic offline warning title")
	ENV.eq(last_dialog().body, "NOT_LOGGED_IN_EPIC", "epic offline warning body")
	ENV.LIST:set_selection(find_row_index(8))
	ENV.call("pause_co_op_menu_button_a")
	ENV.truthy(ENV.has_transition("push", "pause_invite_friends"), "steam invite still opens when EOS service offline")
	CONF.connected_service = true
	-- Steam mode: only the Steam invite row (no Epic row)
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	ENV.call("pause_co_op_menu_init")
	d = ENV.LIST.drawn
	ENV.truthy(find_row_index(8) ~= nil, "steam mode shows steam invite row")
	ENV.eq(find_row_index(9), nil, "steam mode hides epic invite row")
	-- EOS mode without Steam client: only the Epic invite row
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = false
	ENV.call("pause_co_op_menu_init")
	d = ENV.LIST.drawn
	ENV.eq(find_row_index(8), nil, "EOS mode without Steam hides steam invite row")
	ENV.truthy(find_row_index(9) ~= nil, "EOS mode without Steam shows epic invite row")
	-- Main menu co-op options (In_pause_menu == false): no invite rows, settings still present
	CONF.steam_available = true
	ENV.setg("In_pause_menu", false)
	ENV.call("pause_co_op_menu_init")
	d = ENV.LIST.drawn
	ENV.eq(find_row_index(8), nil, "main menu coop options has no invite rows")
	ENV.eq(find_row_index(9), nil, "main menu coop options has no epic invite row")
	ENV.truthy(find_row_index(10) ~= nil, "main menu coop options still has SR4 config rows")
end

function TESTS.pause_coop_config_rows()
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CFG.mode = "auto"
	CFG.stability = "1"
	CFG.loading = "0"
	CFG.loading_async = "0"
	CFG.diagnostics = "0"
	CFG.verbose = "0"
	ENV.call("pause_co_op_menu_init")
	local d = ENV.LIST.drawn
	local function row(id) return d[find_row_index(id)] end
	ENV.truthy(row(10) ~= nil and row(15) ~= nil, "config rows present")
	ENV.eq(row(10).type, TYPE_TOGGLE, "mode row is toggle")
	ENV.eq(row(10).label, "SR4 MODE (RESTART)", "mode row label")
	ENV.eq(row(10).options[1], "auto", "mode option 1")
	ENV.eq(row(10).options[2], "steam", "mode option 2")
	ENV.eq(row(10).options[3], "eos", "mode option 3")
	ENV.eq(row(10).current_value, 1, "mode current index auto")
	ENV.eq(row(11).current_value, 2, "stability current ON")
	ENV.eq(row(12).options[1], "OFF", "boolean option 1 OFF")
	ENV.eq(row(12).options[2], "ON", "boolean option 2 ON")
	ENV.eq(row(12).current_value, 1, "loading current OFF")
	ENV.eq(row(13).label, "SR4 ASYNC LOADING (RESTART)", "loading_async row label")
	ENV.eq(row(14).label, "SR4 DIAGNOSTICS (RESTART)", "diagnostics row label")
	ENV.eq(row(15).label, "SR4 VERBOSE LOG (LIVE)", "verbose row label")

	-- Right on mode row: auto -> steam -> eos, saved through bridge
	ENV.LIST:set_selection(find_row_index(10))
	ENV.call("pause_co_op_menu_nav_right")
	ENV.eq(#H.cfg_sets, 1, "mode toggle calls cfg_set")
	ENV.eq(H.cfg_sets[1].key, "mode", "cfg_set key mode")
	ENV.eq(H.cfg_sets[1].value, "steam", "cfg_set value steam")
	ENV.eq(CFG.mode, "steam", "CFG mode updated to steam")
	ENV.eq(ENV.LIST:get_data_from_id(10).current_value, 2, "mode row index updated to 2")
	ENV.call("pause_co_op_menu_nav_right")
	ENV.eq(H.cfg_sets[2].value, "eos", "second right selects eos")
	ENV.call("pause_co_op_menu_nav_left")
	ENV.eq(H.cfg_sets[3].value, "steam", "left goes back to steam")
	-- Toggle wrap-around: stability ON -> OFF (index 2 -> 1)
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("pause_co_op_menu_nav_left")
	ENV.eq(H.cfg_sets[4].key, "stability", "stability toggle key")
	ENV.eq(H.cfg_sets[4].value, "0", "stability toggled off")
	-- Loading on via nav_right
	ENV.LIST:set_selection(find_row_index(12))
	ENV.call("pause_co_op_menu_nav_right")
	ENV.eq(H.cfg_sets[5].key, "loading", "loading toggle key")
	ENV.eq(H.cfg_sets[5].value, "1", "loading toggled on")
	-- Async loading, diagnostics and verbose via button_a (non-host client allowed)
	CONF.is_host = false
	ENV.LIST:set_selection(find_row_index(13))
	ENV.call("pause_co_op_menu_button_a")
	ENV.eq(H.cfg_sets[6].key, "loading_async", "button_a on async toggle")
	ENV.eq(H.cfg_sets[6].value, "1", "async toggled on")
	ENV.LIST:set_selection(find_row_index(14))
	ENV.call("pause_co_op_menu_button_a")
	ENV.eq(H.cfg_sets[7].key, "diagnostics", "button_a on diagnostics toggle")
	ENV.eq(H.cfg_sets[7].value, "1", "diagnostics toggled on")
	ENV.LIST:set_selection(find_row_index(15))
	ENV.call("pause_co_op_menu_button_a")
	ENV.eq(H.cfg_sets[8].key, "verbose", "verbose toggle key")
	ENV.eq(H.cfg_sets[8].value, "1", "verbose toggled on")
	-- Client non-host still cannot change FF toggle (original guard preserved)
	ENV.LIST:set_selection(find_row_index(4))
	ENV.call("pause_co_op_menu_nav_right")
	ENV.eq(#H.cfg_sets, 8, "non-host FF toggle ignored (no cfg_set)")
	-- Save failure shows a warning dialog
	CONF.is_host = true
	CONF.cfg_save_ok = false
	ENV.LIST:set_selection(find_row_index(14))
	ENV.call("pause_co_op_menu_nav_left")
	ENV.eq(last_dialog().title, "MENU_TITLE_WARNING", "save failure warning title")
	ENV.contains(last_dialog().body, "sr4fix.ini", "save failure warning mentions sr4fix.ini")
	-- Rebuild reflects saved CFG values in fresh rows
	CONF.cfg_save_ok = true
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	ENV.call("pause_co_op_menu_init")
	d = ENV.LIST.drawn
	ENV.eq(d[find_row_index(10)].current_value, 2, "rebuilt mode row reflects saved steam")
	ENV.eq(d[find_row_index(11)].current_value, 1, "rebuilt stability row reflects saved OFF")
	ENV.eq(d[find_row_index(12)].current_value, 2, "rebuilt loading row reflects saved ON")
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
	ENV.truthy(ENV.has_thread("game_lobby_retrieve_invite") or true, "show_invite recorded thread")
	ENV.eq(H.threads[1].fn, "game_lobby_retrieve_invite", "show_invite starts retrieve thread")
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
	ENV.eq(#H.hints[#H.hints], 1, "EOS lobby invite hint only back")
	ENV.eq(H.hints[#H.hints][1][2], "MENU_BACK", "EOS lobby invite hint back tag")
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
	ENV.eq(#H.hints[#H.hints], 1, "steam lobby invite hint only back")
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
