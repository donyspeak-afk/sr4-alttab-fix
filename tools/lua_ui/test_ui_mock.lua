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
	local S = ENV.getg("Sr4_state")
	S.pending_join_kind = ""
	S.pending_join_tag = ""
	S.coop_channel = ""
	S.invite_channel = ""
	S.list_filter = "all"
	S.coop_menu_open = false
	S.coop_last_sel = 1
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
	-- Steam-only mode: hints contain only Esc BACK (no F1/F2/F3 filter keycaps).
	ENV.eq(#H.hints[#H.hints], 1, "single-channel online join hints: back only")
	ENV.eq(H.hints[#H.hints][1][1], CTRL_MENU_BUTTON_B, "join hint is back")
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
	CONF.eos_available = true
	CFG.mode = "auto"
	CFG.stability = "1"
	CFG.loading = "0"
	CFG.loading_async = "0"
	CFG.diagnostics = "0"
	CFG.verbose = "0"
	CFG.language = "auto"
	ENV.call("pause_co_op_menu_init")
	local d = ENV.LIST.drawn
	local function row(id)
		local dd = ENV.LIST.drawn
		local i = find_row_index(id)
		if i == nil then return nil end
		return dd[i]
	end
	ENV.truthy(row(10) ~= nil and row(15) ~= nil, "config rows present")
	ENV.eq(#d, 11, "pause coop list has 11 rows (2 invites + privacy + FF + crossplay toggle + 6 settings)")
	ENV.eq(H.draws[#H.draws].max_buttons, 10, "coop list drawn with max 10 visible rows (scrolls for 11)")
	ENV.eq(d[6].id, 10, "first setting row follows native rows")
	ENV.eq(d[11].id, 15, "verbose row is last")
	ENV.eq(find_row_index(16), nil, "language row moved out of co-op options (now in Settings)")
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

	-- Right on mode row: auto -> steam -> eos, saved through bridge + rebuilt live
	ENV.LIST:set_selection(find_row_index(10))
	ENV.call("pause_co_op_menu_nav_right")
	ENV.eq(#H.cfg_sets, 1, "mode toggle calls cfg_set")
	ENV.eq(H.cfg_sets[1].key, "mode", "cfg_set key mode")
	ENV.eq(H.cfg_sets[1].value, "steam", "cfg_set value steam")
	ENV.eq(CFG.mode, "steam", "CFG mode updated to steam")
	ENV.eq(row(10).current_value, 2, "mode row index updated to 2")
	ENV.eq(ENV.LIST:get_id(), 10, "selection kept on mode row after live rebuild")
	ENV.call("pause_co_op_menu_nav_right")
	ENV.eq(H.cfg_sets[2].value, "eos", "second right selects eos")
	ENV.call("pause_co_op_menu_nav_left")
	ENV.eq(H.cfg_sets[3].value, "steam", "left goes back to steam")
	-- Toggle wrap-around: stability ON -> OFF (index 2 -> 1)
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("pause_co_op_menu_nav_left")
	ENV.eq(H.cfg_sets[4].key, "stability", "stability toggle key")
	ENV.eq(H.cfg_sets[4].value, "0", "stability toggled off")
	ENV.eq(row(11).current_value, 1, "stability row shows OFF after toggle")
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
	-- Save failure shows a localized warning dialog (EN while language=auto)
	CONF.cfg_save_ok = false
	ENV.LIST:set_selection(find_row_index(14))
	ENV.call("pause_co_op_menu_nav_left")
	ENV.eq(last_dialog().title, "MENU_TITLE_WARNING", "save failure warning title")
	ENV.contains(last_dialog().body, "sr4fix.ini", "save failure warning mentions sr4fix.ini")
	ENV.contains(last_dialog().body, "Could not save the SR4 Fix setting", "EN save failure text")
	CONF.cfg_save_ok = true
	-- Client non-host still cannot change FF toggle (original guard preserved)
	ENV.LIST:set_selection(find_row_index(4))
	local sets_before_ff = #H.cfg_sets
	ENV.call("pause_co_op_menu_nav_right")
	ENV.eq(#H.cfg_sets, sets_before_ff, "non-host FF toggle ignored (no cfg_set)")
	CONF.is_host = true

	-- Descriptions in the header crumb (native Settings style), X hint on cfg rows
	ENV.LIST:set_selection(find_row_index(10) - 1)
	ENV.call("pause_co_op_menu_nav_down")
	ENV.eq(ENV.LIST:get_id(), 10, "nav_down selects mode row")
	ENV.eq(#ENV.HINTBAR.hints, 2, "cfg row shows B + X hints")
	ENV.eq(ENV.HINTBAR.hints[1][1], CTRL_MENU_BUTTON_B, "first hint B")
	ENV.eq(ENV.HINTBAR.hints[2][1], CTRL_BUTTON_X, "second hint X")
	ENV.eq(ENV.HINTBAR.hints[2][2], "MENU_RESTORE_DEFAULTS", "X hint tag")
	ENV.contains(ENV.coop_info(), "Online mode", "EN mode description shown in info line")
	ENV.contains(ENV.coop_info(), "Restart required", "mode description says restart required")
	ENV.eq(string.find(ENV.coop_info(), "[Esc]", 1, true), nil, "EN info line has no custom Back legend")
	ENV.eq(string.find(ENV.coop_info(), "[X]", 1, true), nil, "EN info line has no custom Reset legend")
	ENV.eq(ENV.HEADER.crumb, nil, "pause info line leaves header crumb untouched")
	ENV.eq(ENV.HINTBAR.visible, true, "native hint bar visible (native keycaps show Back + Reset)")
	ENV.call("pause_co_op_menu_nav_down")
	ENV.eq(ENV.LIST:get_id(), 11, "nav_down selects stability row")
	ENV.contains(ENV.coop_info(), "Stability patches", "stability description shown")
	ENV.contains(ENV.coop_info(), "Saved.", "stability description says saved")
	ENV.eq(string.find(ENV.coop_info(), "Restart required", 1, true), nil, "stability does not require restart")
	ENV.call("pause_co_op_menu_nav_up")
	ENV.eq(ENV.LIST:get_id(), 10)

	-- Labels follow [ui] language live: the language row now lives in regular
	-- Settings -> SR4 FIX, and the co-op menu rebuilds its rows on focus.
	CFG.language = "uk"
	ENV.call("pause_co_op_menu_gained_focus")
	ENV.eq(row(10).label, "МЕРЕЖЕВИЙ РЕЖИМ", "uk mode label after language change")
	ENV.eq(row(10).options[1], "АВТО", "uk mode option AUTO")
	ENV.eq(row(10).options[2], "STEAM", "uk mode option STEAM")
	ENV.eq(row(11).label, "ПАТЧІ СТАБІЛЬНОСТІ", "uk stability label")
	ENV.eq(row(11).options[1], "ВИМК.", "uk OFF label")
	ENV.eq(row(11).options[2], "УВІМК.", "uk ON label")
	ENV.eq(row(12).label, "ПАТЧІ ЗАВАНТАЖЕННЯ", "uk loading label")
	ENV.eq(row(13).label, "АСИНХРОННЕ ЗАВАНТАЖЕННЯ", "uk async label")
	ENV.eq(row(14).label, "ДІАГНОСТИКА", "uk diagnostics label")
	ENV.eq(row(15).label, "ДЕТАЛЬНИЙ ЖУРНАЛ", "uk verbose label")
	ENV.eq(row(8).label, "ЗАПРОСИТИ ДРУЗІВ STEAM", "uk steam invite row")
	ENV.eq(row(9).label, "ЗАПРОСИТИ ДРУЗІВ EPIC", "uk epic invite row")
	ENV.LIST:set_selection(find_row_index(10) - 1)
	ENV.call("pause_co_op_menu_nav_down")
	ENV.contains(ENV.coop_info(), "Мережевий режим", "uk mode description shown")
	ENV.contains(ENV.coop_info(), "Перезапуск", "uk mode description restart notice")
	ENV.eq(string.find(ENV.coop_info(), "[Esc]", 1, true), nil, "uk info line has no custom Back legend")
	ENV.eq(string.find(ENV.coop_info(), "[X]", 1, true), nil, "uk info line has no custom Reset legend")
	-- Save failure in Ukrainian
	CONF.cfg_save_ok = false
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("pause_co_op_menu_nav_left")
	ENV.contains(last_dialog().body, "Не вдалося зберегти", "uk save failure text")
	CONF.cfg_save_ok = true
	-- Back to game language (English fallback) live
	CFG.language = "auto"
	ENV.call("pause_co_op_menu_gained_focus")
	ENV.eq(row(10).label, "ONLINE MODE", "EN mode label restored")
	ENV.eq(row(11).label, "STABILITY PATCHES", "EN stability label restored")
	ENV.eq(row(8).label, "INVITE STEAM FRIENDS", "EN steam invite label restored")

	-- Rebuild reflects all saved CFG values in fresh rows
	ENV.call("pause_co_op_menu_init")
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
	ENV.eq(H.cfg_sets[#H.cfg_sets].key, "mode", "mode saved when picking next offered value")
	ENV.eq(CFG.mode, "steam", "right from clamped AUTO selects steam (skips unavailable eos)")
	ENV.call("pause_co_op_menu_nav_right")
	ENV.eq(CFG.mode, "auto", "two-option toggle wraps steam -> auto")

	-- Steam mode with EOS available offers all three modes
	CONF.eos_available = true
	CFG.mode = "steam"
	ENV.call("pause_co_op_menu_init")
	r = mode_row()
	ENV.eq(#r.option_values, 3, "Steam mode with EOS offers auto + steam + eos")
	ENV.eq(r.option_values[3], "eos", "third value eos")
	ENV.eq(r.current_value, 2, "saved steam index 2")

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
	ENV.eq(ENV.getg("Sr4_state").coop_menu_open, true, "coop_menu_open set for pause instance")
	-- info line is drawn by the C overlay; header crumb stays native
	local ca = ENV.obj_prop("text_crumb", "anchor")
	local cs = ENV.obj_prop("text_crumb", "scale")
	ENV.eq(ca[1], 2, "pause layout leaves crumb anchor x untouched")
	ENV.eq(ca[2], -43, "pause layout leaves crumb anchor y untouched")
	ENV.eq(cs[1], 1, "pause layout leaves crumb scale x untouched")
	ENV.eq(cs[2], 1, "pause layout leaves crumb scale y untouched")
	ENV.eq(ENV.HEADER.crumb, nil, "pause init does not write header crumb")
	ENV.eq(ENV.coop_info(), "", "init info line empty on non-setting row")
	ENV.eq(ENV.HINTBAR.visible, true, "native hint bar visible on compact pause")
	ENV.eq(#ENV.HINTBAR.hints, 1, "init non-setting row native hint B only")
	local ah = ENV.obj_prop("header", "anchor")
	local al = ENV.obj_prop("list", "anchor")
	ENV.truthy(ah ~= nil and al ~= nil, "anchors set on pause coop init")
	ENV.eq(ah[1], 130, "header anchor x")
	ENV.eq(ah[2], 64, "header anchor y moved up")
	ENV.eq(al[1], 100, "list anchor x")
	ENV.eq(al[2], 121, "list anchor y moved up")
	-- tweens for push/pop use the same compact anchors
	for _, n in ipairs({ "back_in_twn2", "screen_slide_out_twn2", "screen_slide_in_twn2" }) do
		ENV.eq(ENV.tween_value(n, "start_value", 2), 121, n .. " start y compact")
		ENV.eq(ENV.tween_value(n, "end_value", 2), 121, n .. " end y compact")
	end
	for _, n in ipairs({ "back_in_twn3", "screen_slide_out_twn3", "screen_slide_in_twn3" }) do
		ENV.eq(ENV.tween_value(n, "start_value", 2), 64, n .. " start header y compact")
		ENV.eq(ENV.tween_value(n, "end_value", 2), 64, n .. " end header y compact")
	end
	ENV.eq(H.draws[#H.draws].max_buttons, 10, "max 10 rows visible in pause")
	-- first row = steam invite (non-setting): B hint only, legend line in crumb
	ENV.eq(ENV.LIST:get_id(), 8, "first row is steam invite")
	ENV.eq(#ENV.HINTBAR.hints, 1, "non-setting row shows only back hint")
	ENV.eq(ENV.HINTBAR.hints[1][1], CTRL_MENU_BUTTON_B, "back hint B")
	ENV.eq(ENV.HINTBAR.hints[1][2], "MENU_BACK", "back hint tag")
	ENV.eq(ENV.HINTBAR.visible, true, "native hint bar visible on compact pause")
	ENV.eq(ENV.coop_info(), "", "non-setting row has empty info line (no custom legend)")
	-- nav down to mode row: non-setting rows before it are invites/privacy/FF/crossplay
	local mode_pos = find_row_index(10)
	ENV.LIST:set_selection(mode_pos - 1)
	ENV.call("pause_co_op_menu_nav_down")
	ENV.eq(ENV.LIST:get_selection(), mode_pos, "nav_down moves cursor down")
	ENV.eq(ENV.LIST:get_id(), 10, "mode row selected")
	ENV.eq(#ENV.HINTBAR.hints, 2, "cfg row shows B + X")
	ENV.eq(ENV.HINTBAR.hints[2][1], CTRL_BUTTON_X, "second hint X")
	ENV.eq(ENV.HINTBAR.hints[2][2], "MENU_RESTORE_DEFAULTS", "X hint label")
	ENV.eq(ENV.HINTBAR.visible, true, "native hint bar visible on cfg row")
	ENV.contains(ENV.coop_info(), "Online mode", "mode description in info line")
	ENV.eq(string.find(ENV.coop_info(), "[Esc]", 1, true), nil, "cfg row info line has no custom Back legend")
	ENV.eq(string.find(ENV.coop_info(), "[X]", 1, true), nil, "cfg row info line has no custom Reset legend")
	ENV.call("pause_co_op_menu_nav_down")
	ENV.eq(ENV.LIST:get_id(), 11, "stability row selected")
	ENV.contains(ENV.coop_info(), "Stability patches", "stability description in info line")
	ENV.eq(#ENV.HINTBAR.hints, 2, "stability row native hints B + X")
	ENV.call("pause_co_op_menu_nav_up")
	ENV.eq(ENV.LIST:get_id(), 10, "nav_up returns to mode row")
	ENV.call("pause_co_op_menu_nav_up")
	ENV.eq(ENV.LIST:get_id(), 7, "nav_up returns to crossplay toggle row")
	ENV.eq(#ENV.HINTBAR.hints, 1, "non-setting toggle row hides X hint")
	ENV.eq(ENV.coop_info(), "", "non-setting row keeps empty info line")
	ENV.eq(ENV.HINTBAR.visible, true, "native hint bar stays visible on non-setting row")
	ENV.LIST:set_selection(1)
	ENV.call("pause_co_op_menu_nav_up")
	ENV.eq(ENV.LIST:get_selection(), 1, "nav_up clamps at top row")
	-- mouse hover over stability row (List button index 7)
	ENV.button_targets[701] = 7
	ENV.call("pause_co_op_menu_mouse_move", 0, 701)
	ENV.eq(ENV.LIST:get_selection(), 7, "mouse hover selects row")
	ENV.eq(ENV.LIST:get_id(), 11, "hovered row is stability")
	ENV.eq(#ENV.HINTBAR.hints, 2, "hover cfg row refreshes hints")
	ENV.contains(ENV.coop_info(), "Stability patches", "hover cfg row refreshes info line")
	ENV.eq(ENV.HINTBAR.highlight, 0, "mouse move clears hint bar highlight")
	-- mouse click on toggle row toggles and preserves selection
	ENV.call("pause_co_op_menu_mouse_click", 0, 701)
	ENV.eq(H.cfg_sets[#H.cfg_sets].key, "stability", "mouse click toggles stability")
	ENV.eq(CFG.stability, "0", "stability now OFF")
	ENV.eq(ENV.LIST:get_selection(), 7, "mouse toggle keeps selection index")
	ENV.eq(ENV.LIST:get_id(), 11, "mouse toggle keeps selected row id")
	-- mouse click on left arrow toggles back on
	ENV.arrow_targets[702] = "left"
	ENV.call("pause_co_op_menu_mouse_click", 0, 702)
	ENV.eq(CFG.stability, "1", "left arrow click toggles stability back ON")
	-- mouse click on hint bar X opens restore-defaults confirmation
	ENV.hint_targets[703] = 2
	ENV.call("pause_co_op_menu_mouse_click", 0, 703)
	local dlg = last_dialog()
	ENV.truthy(dlg ~= nil, "X hint click opens dialog")
	ENV.eq(dlg.title, "OPTIONS_MENU_DEFAULTS_TITLE", "confirmation title")
	ENV.eq(dlg.body, "OPTIONS_MENU_DEFAULTS_DESC", "confirmation body")
	ENV.eq(dlg.cb, "pause_co_op_menu_revert", "confirmation callback")
	-- mouse click on hint bar B goes back
	ENV.hint_targets[704] = 1
	ENV.call("pause_co_op_menu_mouse_click", 0, 704)
	ENV.truthy(ENV.has_transition("pop", 1), "B hint click pops pause menu")
	-- non-PC: no X hint even on a setting row
	CONF.platform = "PS3"
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("pause_co_op_menu_nav_down")
	ENV.eq(#ENV.HINTBAR.hints, 1, "non-PC setting row has no X hint")
	CONF.platform = "PC"
	ENV.call("pause_co_op_menu_nav_up")
	ENV.eq(#ENV.HINTBAR.hints, 2, "PC setting row shows X hint again")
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
	ENV.eq(ENV.LIST.drawn[find_row_index(10)].label, "МЕРЕЖЕВИЙ РЕЖИМ", "uk labels on init")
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
	-- cancel (result 1) keeps all values
	local sets_before = #H.cfg_sets
	ENV.call("pause_co_op_menu_revert", 1, 1)
	ENV.eq(#H.cfg_sets, sets_before, "cancel does not save anything")
	ENV.eq(CFG.mode, "steam", "cancel keeps mode")
	ENV.eq(CFG.language, "uk", "cancel keeps language")
	-- confirm (result 0) resets every co-op key to defaults and rebuilds live
	ENV.call("pause_co_op_menu_revert", 0, 1)
	local keys = {}
	for i = 1, 6 do
		local s = H.cfg_sets[sets_before + i]
		ENV.truthy(s ~= nil, "reset save " .. i)
		keys[#keys + 1] = s.key .. "=" .. s.value
	end
	ENV.eq(table.concat(keys, ","), "mode=auto,stability=1,loading=0,loading_async=0,diagnostics=0,verbose=0", "reset writes all co-op defaults")
	ENV.eq(CFG.mode, "auto", "mode reset")
	ENV.eq(CFG.stability, "1", "stability reset")
	ENV.eq(CFG.loading, "0", "loading reset")
	ENV.eq(CFG.loading_async, "0", "loading_async reset")
	ENV.eq(CFG.diagnostics, "0", "diagnostics reset")
	ENV.eq(CFG.verbose, "0", "verbose reset")
	ENV.eq(CFG.language, "uk", "co-op reset does not touch language (owned by Settings)")
	ENV.eq(ENV.LIST:get_id(), 11, "reset keeps selected setting row")
	ENV.eq(ENV.LIST.drawn[find_row_index(10)].label, "МЕРЕЖЕВИЙ РЕЖИМ", "labels follow language after reset")
	ENV.eq(ENV.LIST.drawn[find_row_index(11)].current_value, 2, "stability row back ON")
	ENV.eq(ENV.LIST.drawn[find_row_index(12)].current_value, 1, "loading row back OFF")
	-- reset save failure warns and mentions sr4fix.ini
	CONF.cfg_save_ok = false
	ENV.LIST:set_selection(find_row_index(12))
	ENV.call("pause_co_op_menu_button_x")
	ENV.call("pause_co_op_menu_revert", 0, 1)
	ENV.eq(last_dialog().title, "MENU_TITLE_WARNING", "reset save failure warning")
	ENV.contains(last_dialog().body, "sr4fix.ini", "reset failure mentions ini")
	CONF.cfg_save_ok = true
	-- non-PC: X does nothing
	CONF.platform = "PS3"
	local nd = #H.dialogs
	ENV.call("pause_co_op_menu_button_x")
	ENV.eq(#H.dialogs, nd, "non-PC X ignored")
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
	-- select Steam invite row and press A -> push invite screen from compact anchors
	ENV.LIST:set_selection(find_row_index(8))
	ENV.setg("Coop_connect_operation", ENV.getg("COOP_ONLINE_JOIN_LIST"))
	ENV.call("pause_co_op_menu_button_a")
	ENV.eq(S.invite_channel, "steam", "steam invite sets invite channel")
	ENV.eq(S.coop_last_sel, find_row_index(8), "coop_last_sel remembered on push")
	ENV.eq(ENV.tween_value("back_out_twn3", "start_value", 2), 121, "push list back_out starts at compact list y")
	ENV.eq(ENV.tween_value("back_out_twn3", "end_value", 2), 121, "push list back_out ends at compact list y")
	ENV.eq(ENV.tween_value("back_out_twn2", "start_value", 2), 64, "push header back_out starts at compact header y")
	ENV.eq(ENV.tween_value("back_out_twn2", "end_value", 2), 64, "push header back_out ends at compact header y")
	ENV.truthy(ENV.has_transition("push", "pause_invite_friends"), "invite screen pushed")
	-- invite screen init + back: slide back to compact coop anchors
	ENV.call("pause_invite_friends_init")
	ENV.eq(ENV.HEADER.text, "INVITE STEAM FRIENDS", "steam invite header EN")
	ENV.call("pause_invite_friends_button_b")
	ENV.eq(ENV.tween_value("screen_slide_out_twn2", "start_value", 2), 151, "invite list slides out from own y 151")
	ENV.eq(ENV.tween_value("screen_slide_out_twn3", "start_value", 2), 64, "invite header slides out from own y 64")
	ENV.eq(ENV.tween_value("screen_slide_in_twn2", "start_value", 2), 121, "button_b slide_in list starts at compact y")
	ENV.eq(ENV.tween_value("screen_slide_in_twn2", "end_value", 2), 121, "button_b slide_in list ends at compact y")
	ENV.eq(ENV.tween_value("screen_slide_in_twn3", "start_value", 2), 64, "button_b slide_in header starts at compact y")
	ENV.eq(ENV.tween_value("screen_slide_in_twn3", "end_value", 2), 64, "button_b slide_in header ends at compact y")
	ENV.truthy(ENV.has_transition("pop", 1), "invite button_b pops 1")
	-- invite exited with compact coop underneath: all 8 tweens return to compact anchors
	ENV.call("pause_invite_friends_exited")
	for _, n in ipairs({ "back_in_twn2", "screen_slide_out_twn2", "screen_slide_in_twn2", "back_out_twn3" }) do
		ENV.eq(ENV.tween_value(n, "start_value", 2), 121, n .. " start y compact")
		ENV.eq(ENV.tween_value(n, "end_value", 2), 121, n .. " end y compact")
	end
	for _, n in ipairs({ "back_in_twn3", "screen_slide_out_twn3", "screen_slide_in_twn3", "back_out_twn2" }) do
		ENV.eq(ENV.tween_value(n, "start_value", 2), 64, n .. " start header y compact")
		ENV.eq(ENV.tween_value(n, "end_value", 2), 64, n .. " end header y compact")
	end
	-- invite exited with native parent (coop_menu_open false): native anchors
	S.coop_menu_open = false
	ENV.call("pause_invite_friends_exited")
	ENV.eq(ENV.tween_value("screen_slide_in_twn2", "start_value", 2), 267, "native slide_in list y")
	ENV.eq(ENV.tween_value("screen_slide_in_twn3", "start_value", 2), 210, "native slide_in header y")
	ENV.eq(ENV.tween_value("back_in_twn2", "start_value", 2), 267, "native back_in list y")
	ENV.eq(ENV.tween_value("back_in_twn3", "start_value", 2), 210, "native back_in header y")
	ENV.eq(ENV.tween_value("back_out_twn3", "start_value", 2), 267, "native back_out list y")
	ENV.eq(ENV.tween_value("back_out_twn2", "start_value", 2), 210, "native back_out header y")
	-- gained_focus (after popping invite): layout + selection + hints + crumb + mouse
	S.coop_menu_open = true
	local stab_pos = find_row_index(11)
	ENV.eq(stab_pos, 7, "stability row position in EOS pause list")
	S.coop_last_sel = stab_pos
	ENV.LIST:set_selection(1)
	local madds_before = #H.mouse_adds
	ENV.call("pause_co_op_menu_gained_focus")
	ENV.eq(ENV.LIST:get_selection(), stab_pos, "gained_focus restores saved selection")
	ENV.eq(ENV.LIST:get_id(), 11, "restored row is stability")
	ENV.eq(H.draws[#H.draws].max_buttons, 10, "gained_focus redraws max 10")
	ENV.eq(ENV.obj_prop("text_crumb", "anchor")[1], 2, "gained_focus leaves crumb anchor x untouched")
	ENV.eq(ENV.obj_prop("text_crumb", "anchor")[2], 43 * -1, "gained_focus leaves crumb anchor y untouched")
	ENV.eq(ENV.obj_prop("text_crumb", "scale")[1], 1, "gained_focus leaves crumb scale untouched")
	ENV.eq(ENV.obj_prop("header", "anchor")[2], 64, "gained_focus re-applies header anchor")
	ENV.eq(ENV.obj_prop("list", "anchor")[2], 121, "gained_focus re-applies list anchor")
	ENV.eq(#ENV.HINTBAR.hints, 2, "gained_focus refreshes hints (B+X)")
	ENV.contains(ENV.coop_info(), "Stability patches", "gained_focus refreshes info line")
	ENV.truthy(#H.mouse_adds > madds_before, "gained_focus rebinds mouse inputs")
	-- stale saved selection clamps to last row
	S.coop_last_sel = 99
	ENV.call("pause_co_op_menu_gained_focus")
	ENV.eq(ENV.LIST:get_selection(), #ENV.LIST.drawn, "stale selection clamped")
	-- cleanup restores native tween anchors, clears the info line and leaves crumb
	local kt = #H.killed_threads
	ENV.call("pause_co_op_menu_cleanup")
	ENV.eq(S.coop_menu_open, false, "cleanup clears coop_menu_open")
	ENV.truthy(#H.killed_threads > kt, "cleanup kills monitor thread")
	ENV.eq(ENV.coop_info(), "", "cleanup hides the bottom info line")
	local rca = ENV.obj_prop("text_crumb", "anchor")
	local rcs = ENV.obj_prop("text_crumb", "scale")
	ENV.eq(rca[1], 2, "cleanup leaves crumb anchor x native")
	ENV.eq(rca[2], -43, "cleanup leaves crumb anchor y native")
	ENV.eq(rcs[1], 1.0, "cleanup leaves crumb scale x native")
	ENV.eq(rcs[2], 1.0, "cleanup leaves crumb scale y native")
	for _, n in ipairs({ "back_in_twn2", "screen_slide_out_twn2", "screen_slide_in_twn2" }) do
		ENV.eq(ENV.tween_value(n, "start_value", 2), 267, n .. " restored list y")
		ENV.eq(ENV.tween_value(n, "end_value", 2), 267, n .. " restored list end y")
	end
	for _, n in ipairs({ "back_in_twn3", "screen_slide_out_twn3", "screen_slide_in_twn3" }) do
		ENV.eq(ENV.tween_value(n, "start_value", 2), 210, n .. " restored header y")
		ENV.eq(ENV.tween_value(n, "end_value", 2), 210, n .. " restored header end y")
	end
	ENV.eq(ENV.tween_value("back_out_twn3", "start_value", 2), 267, "back_out list restored y")
	ENV.eq(ENV.tween_value("back_out_twn2", "start_value", 2), 210, "back_out header restored y")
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
	load_pause()
	pause_reset_widgets()
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CONF.eos_available = true
	ENV.setg("In_pause_menu", false)
	ENV.clear_events()
	ENV.call("pause_co_op_menu_init")
	ENV.eq(ENV.getg("Sr4_state").coop_menu_open, false, "main-menu coop options is not compact pause")
	ENV.eq(ENV.obj_prop("header", "anchor"), nil, "main-menu header anchor untouched")
	ENV.eq(ENV.obj_prop("list", "anchor"), nil, "main-menu list anchor untouched")
	local mca = ENV.obj_prop("text_crumb", "anchor")
	ENV.eq(mca[1], 2, "main-menu crumb anchor x untouched")
	ENV.eq(mca[2], -43, "main-menu crumb anchor y untouched")
	ENV.eq(ENV.obj_prop("text_crumb", "scale")[1], 1, "main-menu crumb scale untouched")
	local touched = false
	for _, tp in ipairs(H.tween_props) do
		if tp.name == "back_in_twn2" or tp.name == "screen_slide_in_twn2" then touched = true end
	end
	ENV.eq(touched, false, "main-menu coop init does not touch screen tweens")
	ENV.eq(#H.draws[#H.draws].data, 9, "main-menu coop options rows (privacy, FF, disable xplay + 6 settings)")
	-- cfg rows still show descriptions + X hint on main menu
	ENV.LIST:set_selection(find_row_index(10))
	ENV.call("pause_co_op_menu_nav_down")
	ENV.eq(ENV.LIST:get_id(), 11, "main-menu nav works on settings")
	ENV.eq(#ENV.HINTBAR.hints, 2, "main-menu cfg row shows B + X")
	ENV.contains(ENV.HEADER.crumb, "Stability patches", "main-menu cfg description shown")
	-- cleanup on main-menu does not rewrite tweens
	local before = #H.tween_props
	ENV.call("pause_co_op_menu_cleanup")
	ENV.eq(#H.tween_props, before, "main-menu cleanup does not rewrite tweens")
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
	ENV.eq(d[1].label, "STEAM ОНЛАЙН", "uk Steam online row")
	ENV.eq(d[2].label, "EPIC ОНЛАЙН", "uk Epic online row")
	CFG.language = "auto"
	top_rebuild()
	d = ENV.LIST.drawn
	ENV.eq(d[1].label, "STEAM ONLINE", "auto Steam online row EN")
	ENV.eq(d[2].label, "EPIC ONLINE", "auto Epic online row EN")
	CFG.language = "de"
	top_rebuild()
	ENV.eq(ENV.LIST.drawn[1].label, "STEAM ONLINE", "other language falls back to EN")
	CONF.steam_mode = false
	CONF.pc_epicstore = true
	CONF.steam_available = true
	CFG.language = "uk"
	top_rebuild()
	d = ENV.LIST.drawn
	ENV.eq(d[1].label, "STEAM ОНЛАЙН", "uk Steam row in EOS mode")
	ENV.eq(d[2].label, "EPIC ОНЛАЙН", "uk Epic row in EOS mode")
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
	ENV.eq(row(8).label, "ЗАПРОСИТИ ДРУЗІВ STEAM", "uk steam invite row")
	ENV.eq(row(9).label, "ЗАПРОСИТИ ДРУЗІВ EPIC", "uk epic invite row")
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
	ENV.contains(ENV.coop_info(), "Мережевий режим", "uk mode description")
	ENV.contains(ENV.coop_info(), "Перезапуск", "uk mode restart notice")
	ENV.eq(string.find(ENV.coop_info(), "[Esc]", 1, true), nil, "uk info line has no custom Back legend")
	ENV.eq(string.find(ENV.coop_info(), "[X]", 1, true), nil, "uk info line has no custom Reset legend")
	ENV.eq(ENV.HEADER.crumb, nil, "uk pause info line leaves header crumb untouched")
	ENV.eq(ENV.HINTBAR.visible, true, "uk native hint bar visible")
	ENV.eq(#ENV.HINTBAR.hints, 2, "uk cfg row native hints B + X")
	ENV.call("pause_co_op_menu_nav_down")
	ENV.contains(ENV.coop_info(), "Стабільність", "uk stability description")
	ENV.eq(#ENV.HINTBAR.hints, 2, "hints unaffected by language")
	-- switch uk -> auto (done in Settings -> SR4 FIX) and rebuild on focus
	CFG.language = "auto"
	ENV.call("pause_co_op_menu_gained_focus")
	ENV.eq(row(10).label, "ONLINE MODE", "EN mode label after language switch")
	ENV.eq(row(8).label, "INVITE STEAM FRIENDS", "EN invite label after language switch")
	-- localized invite headers
	CFG.language = "uk"
	local S = ENV.getg("Sr4_state")
	S.invite_channel = "epic"
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.eq(ENV.HEADER.text, "ЗАПРОСИТИ ДРУЗІВ EPIC", "uk epic invite header")
	S.invite_channel = "steam"
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.eq(ENV.HEADER.text, "ЗАПРОСИТИ ДРУЗІВ STEAM", "uk steam invite header")
	-- Sr4_L + notices + filter crumb localize live
	ENV.eq(ENV.call("Sr4_L", "EN", "УК"), "УК", "Sr4_L returns uk when language=uk")
	CFG.language = "auto"
	ENV.eq(ENV.call("Sr4_L", "EN", "УК"), "EN", "Sr4_L returns en when language=auto")
	CFG.language = "uk"
	ENV.contains(ENV.call("Sr4_notice_steam_unavailable"), "Steam недоступний", "uk steam unavailable notice")
	ENV.contains(ENV.call("Sr4_notice_epic_unavailable"), "Epic Online Services вимкнено", "uk epic unavailable notice")
	ENV.call("Sr4_filter_set", "steam")
	ENV.call("Sr4_update_filter_crumb", true)
	ENV.contains(ENV.HEADER.crumb, "Фільтр: лише Steam", "uk filter crumb")
	ENV.eq(ENV.obj_prop("text_crumb", "visible")[1], true, "filter crumb visible")
	CFG.language = "auto"
	ENV.call("Sr4_update_filter_crumb", true)
	ENV.contains(ENV.HEADER.crumb, "Filter: Steam only", "EN filter crumb")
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
	ENV.eq(ENV.obj_prop("text_crumb", "visible")[1], true, "filter crumb visible in merged join list")
	ENV.contains(ENV.HEADER.crumb, "Filter: all friends", "crumb shows all filter")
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
	ENV.contains(ENV.HEADER.crumb, "Filter: Steam only", "crumb shows steam filter")
	-- F3 -> epic only
	ENV.call("pause_invite_friends_filter_epic")
	ENV.eq(S.list_filter, "epic", "F3 filters to epic only")
	d = ENV.LIST.drawn
	ENV.eq(#d, 2, "epic filter shows 2 epic friends")
	ENV.eq(d[1].channel, "epic", "epic filter row 1")
	ENV.contains(ENV.HEADER.crumb, "Filter: Epic only", "crumb shows epic filter")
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
	-- separate Steam/Epic invite lists ignore the filter state
	S.list_filter = "epic"
	S.invite_channel = "steam"
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.call("pause_invite_friends_do_responder")
	d = ENV.LIST.drawn
	ENV.eq(#d, 2, "steam invite list ignores active epic filter")
	for i = 1, #d do
		ENV.eq(d[i].channel, "steam", "steam invite row " .. i .. " channel steam")
	end
	ENV.truthy(#ENV.HINTBAR.hints == 1 and ENV.HINTBAR.hints[1][1] == CTRL_MENU_BUTTON_B, "separate invite list shows only Esc hint")
	S.list_filter = "all"
	S.invite_channel = "epic"
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.call("pause_invite_friends_do_responder")
	d = ENV.LIST.drawn
	ENV.eq(#d, 2, "epic invite list shows online epic friends only")
	for i = 1, #d do
		ENV.eq(d[i].channel, "epic", "epic invite row " .. i .. " channel epic")
	end
	-- F1/F2/F3 ignored on separate invite screens
	S.list_filter = "steam"
	ENV.call("pause_invite_friends_filter_all")
	ENV.call("pause_invite_friends_filter_steam")
	ENV.call("pause_invite_friends_filter_epic")
	ENV.eq(S.list_filter, "steam", "filter keys ignored outside the common Join list")
	-- only one channel available: F2/F3 are no-ops and hints show Esc only
	S.list_filter = "all"
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.epic_available = false
	pause_init(ENV.getg("COOP_ONLINE_JOIN_LIST"))
	ENV.call("pause_invite_friends_do_responder")
	ENV.eq(#ENV.LIST.drawn, 2, "steam mode join list has only steam friends")
	ENV.truthy(#ENV.HINTBAR.hints == 1 and ENV.HINTBAR.hints[1][2] == "MENU_BACK", "single-channel join list shows only Esc hint")
	ENV.call("pause_invite_friends_filter_steam")
	ENV.call("pause_invite_friends_filter_epic")
	ENV.eq(S.list_filter, "all", "F2/F3 no-op when only one channel is available")
	ENV.eq(#ENV.LIST.drawn, 2, "rows unchanged after no-op F2/F3")
	ENV.eq(ENV.obj_prop("text_crumb", "visible")[1], false, "filter crumb hidden when only one channel")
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
	-- single channel available: F2/F3 are no-ops, F1 keeps that channel; hints only Esc
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.epic_available = false
	ENV.call("game_lobby_filter_all")
	ENV.eq(S.list_filter, "all", "lobby filter all in steam mode")
	ENV.eq(#ENV.LIST.drawn, 2, "steam mode lobby lists only steam rows")
	for i = 1, #ENV.LIST.drawn do
		ENV.eq(ENV.LIST.drawn[i].channel, "steam", "steam-mode lobby row " .. i)
	end
	ENV.truthy(#ENV.HINTBAR.hints == 1 and ENV.HINTBAR.hints[1][1] == CTRL_MENU_BUTTON_B, "single-channel lobby invite hints only Esc")
	ENV.call("game_lobby_filter_steam")
	ENV.call("game_lobby_filter_epic")
	ENV.eq(S.list_filter, "all", "lobby F2/F3 no-op when single channel available")
	ENV.eq(#ENV.LIST.drawn, 2, "lobby rows unchanged after no-op F2/F3")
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
	ENV.eq(#ENV.LIST.drawn, 2, "steam invite list shows both online steam friends")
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
	ENV.eq(#ENV.LIST.drawn, 2, "empty query restores all invite rows")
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
	ENV.eq(#ENV.LIST.drawn, 2, "epic invite list shows EOS-direct Epic friends")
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
	ENV.contains(ENV.HEADER.crumb, "Фільтр: лише Steam", "uk steam filter crumb")
	ENV.search_set_query("")
	ENV.call("pause_invite_friends_do_responder")
	d = ENV.LIST.drawn
	ENV.eq(#d, 1, "uk filter-empty placeholder row")
	ENV.eq(d[1].label, "Немає друзів за фільтром (F1 — усі)", "uk filter-empty message")
	ENV.call("pause_invite_friends_filter_epic")
	ENV.contains(ENV.HEADER.crumb, "Фільтр: лише Epic", "uk epic filter crumb")
	ENV.call("pause_invite_friends_filter_all")
	ENV.contains(ENV.HEADER.crumb, "Фільтр: усі", "uk all filter crumb")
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
	-- only Steam: Esc only even with allow_filter
	CONF.epic_available = false
	ENV.eq(ENV.call("Sr4_filter_has_both"), false, "only Steam available")
	ENV.eq(#ENV.call("Sr4_invite_hint_data", true), 1, "only Steam -> Esc hint only")
	-- only Epic bridge (no Steam): Esc only
	CONF.steam_available = false
	CONF.epic_available = true
	ENV.eq(ENV.call("Sr4_filter_has_both"), false, "only Epic available")
	ENV.eq(#ENV.call("Sr4_invite_hint_data", true), 1, "only Epic -> Esc hint only")
	-- Steam mode is always single-backend
	CONF.steam_mode = true
	CONF.steam_available = true
	ENV.eq(ENV.call("Sr4_filter_has_both"), false, "steam mode never offers filters")
	ENV.eq(#ENV.call("Sr4_invite_hint_data", true), 1, "steam mode -> Esc hint only")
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
	ENV.eq(#d, 3, "epic invite list rows from bridge")
	by = {}
	for i = 1, #d do by[d[i].raw_label] = d[i] end
	ENV.eq(by.EpicJoin.invite_flags, 7, "epic joinable flags 7")
	ENV.eq(by.EpicPlay.invite_flags, 3, "epic playing flags 3")
	ENV.eq(by.EpicIdle.invite_flags, 1, "epic online idle flags 1")
	ENV.eq(by.EpicJoin.label, "EpicJoin (Epic)", "epic label suffix")
	ENV.eq(by.EpicJoin.channel, "epic", "epic row channel")
	-- hint labels and suffix recorded for Sr4_make_label
	ENV.call("Sr4_update_filter_crumb", true, "all")
	ENV.contains(ENV.HEADER.crumb, "Filter: all friends", "crumb EN all")
	ENV.contains(ENV.HEADER.crumb, "Filter: all friends", "crumb text from Sr4_make_label")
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
	-- separate Steam invite list has only Esc hint: clicking hint 2 does nothing
	S.invite_channel = "steam"
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.call("pause_invite_friends_do_responder")
	ENV.eq(#ENV.HINTBAR.hints, 1, "separate invite list hint bar has one entry")
	ENV.clear_events()
	ENV.hint_targets[805] = 2
	S.list_filter = "all"
	ENV.call("pause_invite_friends_mouse_click", 0, 805)
	ENV.eq(S.list_filter, "all", "hint 2 click on separate invite list is a no-op")
	ENV.eq(#H.gamercard, 0, "no gamercard on separate invite list hint click")
	ENV.eq(#H.pops, 0, "no pop on ignored hint")
	ENV.eq(#H.locks, 0, "no lock change on ignored hint")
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
	ENV.getg("Sr4_state").options_fix_mode = true
	ENV.call("pause_options_difficulty_init")
	local d = ENV.LIST.drawn
	ENV.eq(#d, 3, "SR4 FIX screen has 3 rows")
	ENV.eq(d[1].id, 101, "language row id")
	ENV.eq(d[1].sr4_key, "language", "language row key")
	ENV.eq(#d[1].options, 10, "language options: auto + 8 official + uk")
	ENV.eq(d[1].option_values[1], "auto", "first language value auto")
	ENV.eq(d[1].option_values[2], "us", "us listed")
	ENV.eq(d[1].option_values[3], "fr", "fr listed")
	ENV.eq(d[1].option_values[4], "de", "de listed")
	ENV.eq(d[1].option_values[5], "it", "it listed")
	ENV.eq(d[1].option_values[6], "es", "es listed")
	ENV.eq(d[1].option_values[7], "pl", "pl listed")
	ENV.eq(d[1].option_values[8], "ru", "ru listed")
	ENV.eq(d[1].option_values[9], "jp", "jp listed")
	ENV.eq(d[1].option_values[10], "uk", "last language value uk")
	local has_nlcz = false
	for i = 1, #d[1].option_values do
		if d[1].option_values[i] == "nl" or d[1].option_values[i] == "cz" then has_nlcz = true end
	end
	ENV.eq(has_nlcz, false, "nl/cz omitted (engine rejects them)")
	ENV.eq(d[1].current_value, 1, "auto selected by default")
	ENV.eq(d[2].sr4_key, "subtitles_en", "subtitles row key")
	ENV.eq(d[2].current_value, 1, "subtitles default off")
	ENV.eq(d[3].sr4_key, "skip_boot", "skip boot row key")
	ENV.eq(d[3].current_value, 1, "skip boot default off")
	ENV.eq(ENV.HEADER.text, "SR4 FIX", "header text")
	local tip = ENV.obj_prop("tool_tip_text", "text_tag")
	ENV.contains(tip and tip[1] or "", "Language:", "language tooltip shown")
	-- nav down moves tooltip to subtitles row
	ENV.call("options_difficulty_nav_down")
	ENV.eq(ENV.LIST:get_selection(), 2, "nav down to subtitles row")
	tip = ENV.obj_prop("tool_tip_text", "text_tag")
	ENV.eq(tip and tip[1], "Subtitles: force English in cutscenes. Applies immediately.", "subtitles tooltip shown")
	tip = nil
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
	-- nav up twice to language row: arrows never cycle or write LANGUAGE
	ENV.call("options_difficulty_nav_up")
	ENV.call("options_difficulty_nav_up")
	ENV.eq(ENV.LIST:get_selection(), 1, "back on language row")
	local lang_sets = #H.cfg_sets
	ENV.call("options_difficulty_nav_right")
	ENV.call("options_difficulty_nav_left")
	ENV.call("options_difficulty_nav_right")
	ENV.eq(#H.cfg_sets, lang_sets, "language row arrows never write sr4fix.ini")
	ENV.eq(CFG.language, "auto", "language row arrows do not cycle value")
	ENV.eq(ENV.LIST.drawn[1].current_value, 1, "language row still AUTO")
	ENV.eq(ENV.getg("Sr4_state").fix_lang_dialog_open, false, "arrows do not open language dialog")
	ENV.eq(ENV.LIST:get_selection(), 1, "arrows keep cursor on language row")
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
	ENV.call("options_difficulty_revert", 0, 0)
	ENV.eq(CFG.language, "auto", "revert resets language")
	ENV.eq(CFG.subtitles_en, "0", "revert resets subtitles")
	ENV.eq(CFG.skip_boot, "0", "revert resets skip boot")
	ENV.eq(ENV.LIST:get_selection(), 1, "revert puts cursor on language row")
	ENV.eq(H.draws[#H.draws].animate_list, false, "revert redraw disables intro animation")
	-- Start pops four screens normally without touching gameplay options
	ENV.clear_events()
	ENV.call("options_difficulty_button_start")
	ENV.truthy(ENV.has_transition("pop", 4), "Start pops four screens")
	ENV.eq(#H.misc, 0, "Start never touches pause gameplay options")
	-- re-enter SR4 FIX; Esc (B) leaves with single pop and tooltip animate_out
	ENV.call("pause_options_difficulty_init")
	ENV.eq(ENV.getg("Sr4_state").fix_lang_dialog_open, false, "re-enter resets dialog guard")
	ENV.clear_events()
	ENV.call("options_difficulty_button_b")
	ENV.truthy(ENV.has_transition("pop", 1), "Esc pops one screen")
	ENV.eq(#H.misc, 0, "fix mode Esc never touches pause gameplay options")
	ENV.eq(ENV.getg("Sr4_state").fix_lang_dialog_open, false, "B screen leave keeps dialog guard clear")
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
local SUBS_TIP_EN = "Subtitles: force English in cutscenes. Applies immediately."
local SUBS_TIP_UK = "Субтитри: завжди англійською в роликах. Діє одразу."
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
	ENV.eq(d[1].type, TYPE_TOGGLE, "language row stays a toggle on main list")
	ENV.eq(d[1].current_value, 3, "language row reflects configured fr")
	ENV.eq(ENV.HEADER.text, "SR4 FIX", "main header")
	ENV.eq(#ENV.HINTBAR.hints, 2, "main hints B + X")
	ENV.eq(ENV.HINTBAR.hints[1][1], CTRL_MENU_BUTTON_B, "main first hint B")
	ENV.eq(ENV.HINTBAR.hints[2][1], CTRL_BUTTON_X, "main second hint X")
	ENV.eq(ENV.obj_prop("tool_tip_text", "text_tag")[1], LANG_TIP_EN, "main language tooltip")
	ENV.eq(S.fix_lang_dialog_open, false, "language dialog guard initially false")
	local ticker = ENV.make_mock_ticker()
	ENV.set_dynamic_global("vdo_newsticker.lua", "Current_ticker", ticker)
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
	ENV.eq(ENV.LIST:get_selection(), 1, "arrows keep cursor on language row")
	ENV.eq(#H.draws, 0, "arrows on language row do not redraw")
	-- mouse left arrow click on LANGUAGE row is also a no-op
	ENV.arrow_targets[901] = "left"
	ENV.call("pause_options_difficulty_mouse_click", 0, 901)
	ENV.eq(#H.cfg_sets, 0, "mouse left arrow on language row never writes")
	ENV.eq(S.fix_lang_dialog_open, false, "mouse left arrow does not open dialog")
	ENV.eq(#H.dialog_open_many, 0, "mouse left arrow never calls dialog_box_open_many")
	ENV.eq(ENV.LIST:get_selection(), 1, "mouse left arrow keeps cursor on language row")

	-- Enter/A opens the native multi-option dialog with compact-wide blobs
	ENV.simulate_label_blob = true
	local blob_header = ENV.make_label_blob("LANGUAGE")
	local blob_body = ENV.make_label_blob("Choose the interface language.")
	local lang_names = { "AUTO (GAME)", "ENGLISH", "FRANÇAIS", "DEUTSCH", "ITALIANO", "ESPAÑOL", "POLSKI", "РУССКИЙ", "日本語", "УКРАЇНСЬКА" }
	ENV.clear_events()
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "Enter opens language dialog guard")
	ENV.eq(#H.dialog_open_many, 1, "Enter calls dialog_box_open_many once")
	ENV.eq(#H.transitions, 0, "language dialog stays in same document (no push/pop)")
	ENV.eq(#H.stack, 0, "language dialog does not touch menu stack")
	ENV.eq(#H.cfg_sets, 0, "opening language dialog writes nothing")
	local rec = H.dialog_open_many[1]
	ENV.eq(rec.header, blob_header, "dialog header is localized LANGUAGE blob")
	ENV.eq(rec.body, blob_body, "dialog body is localized instruction blob")
	ENV.eq(rec.callback, "Sr4_fix_lang_dialog_cb", "dialog callback name")
	ENV.eq(rec.default, 2, "dialog default is configured fr index-1")
	ENV.eq(rec.priority, DIALOG_PRIORITY_ACTION, "dialog priority ACTION")
	ENV.eq(#rec.labels, 10, "dialog receives 10 language labels")
	for i = 1, 10 do
		ENV.eq(rec.labels[i], ENV.make_label_blob(lang_names[i]), "dialog label " .. i .. " compact-wide blob")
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
		ENV.eq(cre.options[i], ENV.make_label_blob(lang_names[i]), "native option " .. i .. " blob")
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
	-- reopen after cancel; out-of-range and nil results also write nothing
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "reopened language dialog after cancel")
	ENV.eq(#H.dialog_open_many, 1, "reopen calls dialog_box_open_many once")
	local rec2 = H.dialog_open_many[1]
	ENV.eq(rec2.header, "LANGUAGE", "reopened dialog header")
	ENV.eq(rec2.body, "Choose the interface language.", "reopened dialog body")
	ENV.eq(rec2.default, 2, "reopened dialog default still configured fr")
	ENV.eq(#rec2.labels, 10, "reopened dialog keeps 10 labels")
	ENV.eq(rec2.labels[1], "AUTO (GAME)", "reopened dialog auto label")
	ENV.eq(rec2.labels[3], "FRANÇAIS", "reopened dialog fr label")
	ENV.eq(rec2.labels[10], "УКРАЇНСЬКА", "reopened dialog uk label")
	ENV.eq(ENV.HEADER.text, "SR4 FIX", "reopen keeps SR4 FIX screen header")
	ENV.eq(#H.cfg_sets, 0, "reopen writes nothing")
	ENV.call("Sr4_fix_lang_dialog_cb", 10, 0)
	ENV.eq(S.fix_lang_dialog_open, false, "out-of-range result clears guard")
	ENV.eq(#H.cfg_sets, 0, "out-of-range result writes nothing")
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "reopened after out-of-range result")
	ENV.call("Sr4_fix_lang_dialog_cb", nil, 0)
	ENV.eq(S.fix_lang_dialog_open, false, "nil result clears guard")
	ENV.eq(#H.cfg_sets, 0, "nil result writes nothing")

	-- callback result 2 writes language=fr once and redraws main rows in FR
	ENV.trl = {
		["SR4 FIX"] = { fr = "SR4 FIX FR" },
		["LANGUAGE"] = { fr = "LANGUE" },
		["Choose the interface language."] = { fr = "Choisissez la langue de l'interface." },
		["DEFAULT SUBTITLES"] = { fr = "SOUS-TITRES" },
		["SKIP STARTUP LOADING"] = { fr = "CHARGEMENT" },
		["OFF"] = { fr = "NON" },
		["ON"] = { fr = "OUI" },
		["AUTO (GAME)"] = { fr = "AUTO (JEU)" },
		[LANG_TIP_EN] = { fr = "Langue : change immédiatement les menus et textes natifs du jeu." },
		[WARN_LANG_EN] = { fr = "Langue : si les menus natifs ne changent pas, redémarrez le jeu." },
		[SUBS_TIP_EN] = { fr = "Sous-titres : force l'anglais." },
		[SKIP_TIP_EN] = { fr = "Démarrage : saute les logos." },
		["Could not save the SR4 Fix setting to sr4fix.ini. Check that the game folder is writable."] = { fr = "Échec d'enregistrement du réglage SR4 Fix dans sr4fix.ini." },
	}
	ENV.clear_events()
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "language dialog reopened for localized confirm")
	ENV.eq(#H.dialog_open_many, 1, "localized reopen called dialog_box_open_many once")
	local rec3 = H.dialog_open_many[1]
	ENV.eq(rec3.header, "LANGUE", "bridge localizes dialog header")
	ENV.eq(rec3.body, "Choisissez la langue de l'interface.", "bridge localizes dialog body")
	ENV.eq(rec3.labels[1], "AUTO (JEU)", "bridge localizes dialog auto label")
	ENV.eq(rec3.labels[3], "FRANÇAIS", "dialog endonym unchanged by bridge")
	ENV.eq(rec3.default, 2, "localized reopen default fr index-1")
	ENV.clear_events()
	ENV.call("Sr4_fix_lang_dialog_cb", 2, 0)
	ENV.eq(S.fix_lang_dialog_open, false, "confirm clears language dialog guard")
	ENV.eq(#H.cfg_sets, 1, "confirm writes exactly once")
	ENV.eq(H.cfg_sets[1].key, "language", "confirm writes language key")
	ENV.eq(H.cfg_sets[1].value, "fr", "confirm writes fr code")
	ENV.eq(CFG.language, "fr", "cfg updated to fr")
	ENV.eq(ENV.HEADER.text, "SR4 FIX FR", "header redrawn in French")
	local rd = ENV.LIST.drawn
	ENV.eq(#rd, 3, "confirm redraws 3 main rows")
	ENV.eq(rd[1].label, "LANGUE", "language row label FR")
	ENV.eq(rd[2].label, "SOUS-TITRES", "subtitles row label FR")
	ENV.eq(rd[3].label, "CHARGEMENT", "skip boot row label FR")
	ENV.eq(rd[1].options[1], "AUTO (JEU)", "language auto option FR")
	ENV.eq(rd[1].options[10], "УКРАЇНСЬКА", "language endonym option unchanged")
	ENV.eq(rd[2].options[1], "NON", "OFF option FR")
	ENV.eq(rd[2].options[2], "OUI", "ON option FR")
	ENV.eq(rd[1].current_value, 3, "language row shows selected fr")
	ENV.eq(ENV.LIST:get_selection(), 1, "confirm returns selection to row 1")
	ENV.eq(ENV.obj_prop("tool_tip_text", "text_tag")[1], "Langue : change immédiatement les menus et textes natifs du jeu.", "confirm redraws localized tooltip")
	ENV.eq(H.draws[#H.draws].animate_list, false, "confirm redraw disables intro animation")
	ENV.eq(H.draws[#H.draws].extra[3], false, "confirm draw_items 7th arg false")
	ENV.eq(#H.dialogs, 0, "confirm without save failure shows no warning")
	ENV.eq(#H.transitions, 0, "confirm stays on SR4 FIX")
	ENV.eq(ticker.build_calls, 1, "confirm rebuilds news ticker once after live switch")

	-- saved but live engine switch failed: redraw first, then one localized
	-- restart-required warning dialog from sr4fix_lang_live_ok() == false
	CONF.lang_live_ok = false
	ENV.clear_events()
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "dialog open before live-fail confirm")
	ENV.eq(#H.dialog_open_many, 1, "live-fail path dialog open recorded")
	ENV.clear_events()
	ENV.call("Sr4_fix_lang_dialog_cb", 2, 0)
	ENV.eq(S.fix_lang_dialog_open, false, "live-fail confirm clears guard")
	ENV.eq(#H.cfg_sets, 1, "live-fail confirm writes once")
	ENV.eq(H.cfg_sets[1].key, "language", "live-fail confirm key")
	ENV.eq(H.cfg_sets[1].value, "fr", "live-fail confirm value")
	ENV.eq(CFG.language, "fr", "live-fail confirm keeps cfg fr")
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
	ENV.eq(#H.dialog_open_many, 1, "failure path dialog open recorded")
	ENV.clear_events()
	ENV.call("Sr4_fix_lang_dialog_cb", 2, 0)
	ENV.eq(S.fix_lang_dialog_open, false, "failing confirm clears guard")
	ENV.eq(#H.cfg_sets, 1, "failing confirm attempts one write")
	ENV.eq(H.cfg_sets[1].key, "language", "failing confirm key")
	ENV.eq(H.cfg_sets[1].value, "fr", "failing confirm value")
	ENV.eq(CFG.language, "fr", "failed save leaves cfg as fr")
	ENV.eq(ENV.HEADER.text, "SR4 FIX FR", "failing confirm still redraws header first")
	ENV.eq(ENV.LIST.drawn[1].label, "LANGUE", "failing confirm still redraws rows")
	ENV.eq(ENV.LIST:get_selection(), 1, "failing confirm selection row 1")
	ENV.eq(#H.dialogs, 1, "failing confirm shows one warning dialog")
	ENV.eq(last_dialog().title, "MENU_TITLE_WARNING", "failure warning title")
	ENV.eq(last_dialog().body, "Échec d'enregistrement du réglage SR4 Fix dans sr4fix.ini.", "failure warning body localized FR")
	ENV.eq(ticker.build_calls, 2, "failed save does not rebuild the news ticker")
	ENV.eq(H.lang_live_calls, nil, "failed save never queries sr4fix_lang_live_ok")
	local dlg_i, prev_ev = last_dialog_event(1)
	ENV.truthy(dlg_i ~= nil, "failure warning event recorded")
	ENV.eq(H.events[dlg_i].name, "dialog_message", "failure event is dialog_message")
	ENV.eq(prev_ev.name, "draw_items", "redraw immediately before failure warning")
	ENV.eq(prev_ev.animate_list, false, "redraw before warning disables intro animation")
	ENV.eq(has_event_after(dlg_i, "draw_items"), false, "no redraw while warning dialog open")
	CONF.cfg_save_ok = true
	CONF.lang_live_ok = true

	-- mouse row click on LANGUAGE opens the same native multi-option dialog
	ENV.trl = nil
	ENV.clear_events()
	ENV.button_targets[910] = 1
	ENV.call("pause_options_difficulty_mouse_click", 0, 910)
	ENV.eq(S.fix_lang_dialog_open, true, "mouse row click opens language dialog")
	ENV.eq(#H.dialog_open_many, 1, "mouse row click calls dialog_box_open_many once")
	local mrec = H.dialog_open_many[1]
	ENV.eq(mrec.header, "LANGUAGE", "mouse-open header EN")
	ENV.eq(mrec.body, "Choose the interface language.", "mouse-open body EN")
	ENV.eq(mrec.callback, "Sr4_fix_lang_dialog_cb", "mouse-open callback")
	ENV.eq(mrec.default, 2, "mouse-open default configured fr index-1")
	ENV.eq(mrec.priority, DIALOG_PRIORITY_ACTION, "mouse-open priority ACTION")
	ENV.eq(#mrec.labels, 10, "mouse-open passes 10 labels")
	ENV.eq(mrec.labels[1], "AUTO (GAME)", "mouse-open label 1")
	ENV.eq(mrec.labels[3], "FRANÇAIS", "mouse-open label 3")
	ENV.eq(mrec.labels[10], "УКРАЇНСЬКА", "mouse-open label 10")
	ENV.eq(#H.dialog_creates, 1, "mouse-open creates one native dialog")
	ENV.eq(#H.cfg_sets, 0, "mouse-open writes nothing")
	ENV.eq(ENV.LIST:get_selection(), 1, "mouse-open keeps selection on language row")
	ENV.eq(#H.draws, 0, "mouse-open does not redraw main list")
	ENV.call("Sr4_fix_lang_dialog_cb", -1, 1)
	ENV.eq(S.fix_lang_dialog_open, false, "mouse-open cancel clears guard")

	-- B/Start/X keep normal SR4 FIX behavior (no chooser cancel branches)
	ENV.call("pause_options_difficulty_init")
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "dialog open before B")
	ENV.clear_events()
	ENV.call("options_difficulty_button_b")
	ENV.eq(S.fix_lang_dialog_open, false, "B screen leave clears dialog guard")
	ENV.truthy(ENV.has_transition("pop", 1), "B pops one screen normally")
	ENV.eq(#H.misc, 0, "B touches no gameplay options")
	ENV.eq(#H.cfg_sets, 0, "B writes nothing")
	ENV.call("pause_options_difficulty_init")
	ENV.eq(S.fix_lang_dialog_open, false, "re-init resets dialog guard")
	ENV.clear_events()
	ENV.call("options_difficulty_button_start")
	ENV.truthy(ENV.has_transition("pop", 4), "Start pops four screens normally")
	ENV.eq(#H.misc, 0, "Start touches no gameplay options")
	ENV.eq(S.fix_lang_dialog_open, false, "Start leaves dialog guard clear")
	ENV.call("pause_options_difficulty_init")
	ENV.clear_events()
	ENV.call("options_difficulty_button_x")
	ENV.eq(#H.confirm_calls, 1, "X opens restore-defaults confirmation")
	ENV.eq(last_dialog().title, "OPTIONS_MENU_DEFAULTS_TITLE", "X confirmation title")
	ENV.eq(last_dialog().cb, "options_difficulty_revert", "X confirmation callback")
	ENV.eq(#H.cfg_sets, 0, "X confirmation writes nothing yet")
	ENV.eq(#H.transitions, 0, "X confirmation stays on SR4 FIX")

	-- non-PC screen still has only the B hint and opens/cancels the dialog
	CONF.platform = "PS3"
	ENV.call("pause_options_difficulty_init")
	ENV.eq(#ENV.HINTBAR.hints, 1, "non-PC main hints B only")
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "non-PC opens language dialog")
	ENV.call("Sr4_fix_lang_dialog_cb", -1, 1)
	ENV.eq(S.fix_lang_dialog_open, false, "non-PC cancel clears dialog guard")
	ENV.eq(#ENV.HINTBAR.hints, 1, "non-PC main hints stay B only after cancel")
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
	ENV.eq(d[1].tool_tip_text, LANG_TIP_EN, "EN language tooltip exact")
	ENV.eq(d[2].tool_tip_text, SUBS_TIP_EN, "EN subtitles tooltip exact")
	ENV.eq(d[3].tool_tip_text, SKIP_TIP_EN, "EN skip boot tooltip exact")
	ENV.eq(ENV.obj_prop("tool_tip_text", "text_tag")[1], LANG_TIP_EN, "EN language tooltip displayed")
	ENV.call("options_difficulty_nav_down")
	ENV.eq(ENV.obj_prop("tool_tip_text", "text_tag")[1], SUBS_TIP_EN, "EN subtitles tooltip displayed")
	ENV.call("options_difficulty_nav_down")
	ENV.eq(ENV.obj_prop("tool_tip_text", "text_tag")[1], SKIP_TIP_EN, "EN skip boot tooltip displayed")
	-- Ukrainian strings (legacy fallback when sr4fix_trl returns nil)
	CFG.language = "uk"
	ENV.call("pause_options_difficulty_init")
	d = ENV.LIST.drawn
	ENV.eq(d[1].label, "МОВА", "UK language label")
	ENV.eq(d[2].label, "СУБТИТРИ ЗА ЗАМОВЧУВАННЯМ", "UK subtitles label")
	ENV.eq(d[3].label, "ПРОПУСТИТИ СТАРТОВЕ ЗАВАНТАЖЕННЯ", "UK skip boot label")
	ENV.eq(d[1].tool_tip_text, LANG_TIP_UK, "UK language tooltip exact")
	ENV.eq(d[2].tool_tip_text, SUBS_TIP_UK, "UK subtitles tooltip exact")
	ENV.eq(d[3].tool_tip_text, SKIP_TIP_UK, "UK skip boot tooltip exact")
	ENV.eq(ENV.obj_prop("tool_tip_text", "text_tag")[1], LANG_TIP_UK, "UK language tooltip displayed")
	ENV.eq(d[1].options[1], "АВТО (ГРА)", "UK auto language label in main options")
	ENV.eq(d[1].options[10], "УКРАЇНСЬКА", "UK endonym in options")
	ENV.eq(d[2].options[1], "ВИМК.", "UK OFF option")
	ENV.eq(d[2].options[2], "УВІМК.", "UK ON option")
	-- language dialog uses the localized header/body and endonym labels
	ENV.call("options_difficulty_nav_up")
	ENV.call("options_difficulty_nav_up")
	ENV.call("options_difficulty_button_a")
	local S = ENV.getg("Sr4_state")
	ENV.eq(S.fix_lang_dialog_open, true, "UK language dialog open")
	local rec = H.dialog_open_many[#H.dialog_open_many]
	ENV.eq(#rec.labels, 10, "UK language dialog labels count")
	ENV.eq(rec.labels[1], "АВТО (ГРА)", "UK dialog auto label")
	ENV.eq(rec.labels[2], "ENGLISH", "UK dialog keeps English endonym")
	ENV.eq(rec.labels[10], "УКРАЇНСЬКА", "UK dialog endonym label")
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
	-- non-EN/UK language without bridge falls back to EN
	CFG.language = "de"
	ENV.call("pause_options_difficulty_init")
	d = ENV.LIST.drawn
	ENV.eq(d[1].label, "LANGUAGE", "de without bridge falls back to EN label")
	ENV.eq(d[1].tool_tip_text, LANG_TIP_EN, "de without bridge falls back to EN tooltip")
	ENV.eq(d[2].tool_tip_text, SUBS_TIP_EN, "de subtitles tooltip falls back to EN")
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
		["OFF"] = { fr = "NON" },
		["ON"] = { fr = "OUI" },
		[LANG_TIP_EN] = { fr = "Langue : change immédiatement les menus et textes natifs du jeu." },
	}
	CFG.language = "fr"
	ENV.call("pause_options_difficulty_init")
	local d = ENV.LIST.drawn
	ENV.eq(ENV.HEADER.text, "SR4 FIX FR", "bridge localizes SR4 FIX header")
	ENV.eq(d[1].label, "LANGUE", "bridge localizes language row label")
	ENV.eq(d[2].label, "SOUS-TITRES", "bridge localizes subtitles row label")
	ENV.eq(d[3].label, "CHARGEMENT", "bridge localizes skip boot row label")
	ENV.eq(d[1].options[1], "AUTO (JEU)", "bridge localizes AUTO (GAME)")
	ENV.eq(d[1].options[2], "ENGLISH", "endonyms unchanged by bridge")
	ENV.eq(d[2].options[1], "NON", "bridge localizes OFF")
	ENV.eq(d[2].options[2], "OUI", "bridge localizes ON")
	ENV.eq(d[1].tool_tip_text, "Langue : change immédiatement les menus et textes natifs du jeu.", "bridge localizes language tooltip")
	ENV.eq(ENV.obj_prop("tool_tip_text", "text_tag")[1], "Langue : change immédiatement les menus et textes natifs du jeu.", "bridge-localized tooltip displayed")
	ENV.call("options_difficulty_button_a")
	ENV.eq(S.fix_lang_dialog_open, true, "bridge opens language dialog")
	ENV.eq(#H.dialog_open_many, 1, "bridge calls dialog_box_open_many once")
	local rec = H.dialog_open_many[1]
	ENV.eq(rec.header, "LANGUE", "bridge localizes dialog header")
	ENV.eq(rec.body, "Choisissez la langue de l'interface.", "bridge localizes dialog body")
	ENV.eq(#rec.labels, 10, "bridge dialog passes 10 labels")
	ENV.eq(rec.labels[1], "AUTO (JEU)", "bridge localizes dialog auto label")
	ENV.eq(rec.labels[2], "ENGLISH", "bridge keeps English endonym")
	ENV.eq(rec.labels[3], "FRANÇAIS", "bridge keeps French endonym")
	ENV.eq(rec.labels[10], "УКРАЇНСЬКА", "bridge keeps Ukrainian endonym")
	ENV.eq(rec.default, 2, "bridge dialog defaults to configured fr index-1")
	ENV.eq(rec.priority, DIALOG_PRIORITY_ACTION, "bridge dialog priority ACTION")
	ENV.eq(ENV.HEADER.text, "SR4 FIX FR", "bridge keeps SR4 FIX screen header while dialog open")
	ENV.eq(ENV.LIST.drawn[1].label, "LANGUE", "bridge main row still localized under dialog")
	ENV.eq(CFG.language, "fr", "bridge never rewrites configured language")
	ENV.eq(#H.cfg_sets, 0, "bridge dialog open writes nothing")
	ENV.call("Sr4_fix_lang_dialog_cb", -1, 1)
	ENV.eq(S.fix_lang_dialog_open, false, "bridge dialog cancel clears guard")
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
	local ticker = ENV.make_mock_ticker()
	ENV.set_dynamic_global("vdo_newsticker.lua", "Current_ticker", ticker)
	ENV.call("options_difficulty_nav_up")
	ENV.eq(ENV.LIST:get_selection(), 1, "cursor on language row")
	local lang_sets = #H.cfg_sets
	local cur = "auto"
	for i = 1, 10 do
		local code = codes[i]
		local result = code_idx[code]
		local opens_before = #H.dialog_open_many
		ENV.call("options_difficulty_button_a")
		ENV.eq(S.fix_lang_dialog_open, true, "language dialog open for switch " .. i)
		ENV.eq(#H.dialog_open_many, opens_before + 1, "dialog_box_open_many once for switch " .. i)
		ENV.eq(#H.cfg_sets, lang_sets + i - 1, "opening dialog writes nothing for switch " .. i)
		local rec = H.dialog_open_many[#H.dialog_open_many]
		ENV.eq(rec.default, code_idx[cur], "dialog default current language for switch " .. i)
		ENV.eq(rec.callback, "Sr4_fix_lang_dialog_cb", "dialog callback for switch " .. i)
		ENV.eq(rec.priority, DIALOG_PRIORITY_ACTION, "dialog priority for switch " .. i)
		ENV.eq(#rec.labels, 10, "dialog labels count for switch " .. i)
		local uk_ui = (cur == "uk")
		ENV.eq(rec.labels[1], uk_ui and "АВТО (ГРА)" or "AUTO (GAME)", "dialog auto label for switch " .. i)
		ENV.eq(rec.header, uk_ui and "МОВА" or "LANGUAGE", "dialog header for switch " .. i)
		ENV.eq(rec.body, uk_ui and "Виберіть мову інтерфейсу." or "Choose the interface language.", "dialog body for switch " .. i)
		ENV.eq(rec.labels[10], "УКРАЇНСЬКА", "dialog uk label for switch " .. i)
		ENV.call("Sr4_fix_lang_dialog_cb", result, 0)
		ENV.eq(S.fix_lang_dialog_open, false, "dialog closed after switch " .. i)
		ENV.eq(#H.cfg_sets, lang_sets + i, "language switch " .. i .. " writes exactly once")
		ENV.eq(H.cfg_sets[#H.cfg_sets].key, "language", "language switch " .. i .. " key")
		ENV.eq(H.cfg_sets[#H.cfg_sets].value, code, "language switch " .. i .. " value")
		ENV.eq(CFG.language, code, "language switch " .. i .. " cfg updated")
		ENV.eq(ENV.LIST:get_selection(), 1, "language switch " .. i .. " returns to row 1")
		ENV.eq(ENV.LIST.drawn[1].current_value, result + 1, "language switch " .. i .. " main row reflects new value")
		ENV.eq(H.draws[#H.draws].animate_list, false, "language switch " .. i .. " redraw disables intro animation")
		ENV.eq(H.draws[#H.draws].extra[3], false, "language switch " .. i .. " draw_items 7th arg false")
		ENV.eq(ENV.LIST.intro_anim, false, "language switch " .. i .. " leaves no intro animation")
		ENV.eq(ENV.HEADER.text, "SR4 FIX", "language switch " .. i .. " header restored")
		ENV.eq(ticker.build_calls, i, "language switch " .. i .. " rebuilds news ticker exactly once")
		cur = code
	end
	ENV.eq(CFG.language, "auto", "final language back to auto")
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
	-- F1 revert to defaults resets language and rebuilds the ticker once
	CFG.language = "fr"
	ENV.call("pause_options_difficulty_init")
	ENV.clear_events()
	ENV.call("Sr4_fix_revert", 0, 0)
	ENV.eq(CFG.language, "auto", "revert resets language to auto")
	ENV.eq(ticker.build_calls, 2, "successful revert rebuilds ticker once")
	-- cancel (result ~= 0): nothing written, no rebuild
	ENV.clear_events()
	ENV.call("Sr4_fix_revert", 1, 0)
	ENV.eq(#H.cfg_sets, 0, "cancelled revert writes nothing")
	ENV.eq(ticker.build_calls, 2, "cancelled revert leaves ticker alone")
	-- save failure: warning dialog, no ticker rebuild
	CONF.cfg_save_ok = false
	ENV.clear_events()
	ENV.call("Sr4_fix_revert", 0, 0)
	ENV.eq(#H.dialogs, 1, "failed revert shows warning dialog")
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
	ENV.simulate_intro_anim = true
	ENV.call("pause_co_op_menu_init")
	ENV.eq(H.draws[#H.draws].animate_list, nil, "coop init draw keeps default animation")
	ENV.eq(H.draws[#H.draws].max_buttons, 10, "coop init still draws max 10 rows")
	ENV.eq(ENV.LIST.intro_anim, true, "coop init animates in simulation")
	ENV.LIST:finish_intro_anim()
	-- 12 rapid co-op cfg switches: every press writes once and redraws with animate=false
	ENV.LIST:set_selection(find_row_index(11))
	ENV.eq(ENV.LIST:get_id(), 11, "stability row selected")
	local sets_before = #H.cfg_sets
	for i = 1, 12 do
		local want_on = (i % 2 == 0)
		ENV.call("pause_co_op_menu_nav_left")
		ENV.eq(#H.cfg_sets, sets_before + i, "coop toggle " .. i .. " writes exactly once")
		ENV.eq(H.cfg_sets[#H.cfg_sets].key, "stability", "coop toggle " .. i .. " key")
		ENV.eq(H.cfg_sets[#H.cfg_sets].value, want_on and "1" or "0", "coop toggle " .. i .. " value")
		ENV.eq(CFG.stability, want_on and "1" or "0", "coop toggle " .. i .. " cfg updated")
		ENV.eq(ENV.LIST.drawn[find_row_index(11)].current_value, want_on and 2 or 1, "coop toggle " .. i .. " row redrawn")
		ENV.eq(H.draws[#H.draws].max_buttons, 10, "coop toggle " .. i .. " keeps max 10")
		ENV.eq(H.draws[#H.draws].animate_list, false, "coop toggle " .. i .. " redraw disables intro animation")
		ENV.eq(H.draws[#H.draws].extra[3], false, "coop toggle " .. i .. " draw_items 7th arg false")
		ENV.eq(ENV.LIST.intro_anim, false, "coop toggle " .. i .. " leaves no intro animation")
		ENV.eq(ENV.LIST:get_id(), 11, "coop toggle " .. i .. " keeps selection on stability")
	end
	-- reset defaults redraw also disables intro animation
	ENV.clear_events()
	ENV.call("pause_co_op_menu_revert", 0, 1)
	ENV.eq(H.draws[#H.draws].animate_list, false, "coop reset redraw disables intro animation")
	ENV.eq(H.draws[#H.draws].max_buttons, 10, "coop reset keeps max 10")
	-- kick_complete redraw keeps native default animation
	CONF.coop_active = true
	ENV.call("pause_co_op_menu_init")
	ENV.eq(H.draws[#H.draws].animate_list, nil, "coop init keeps default animation after settings change")
	ENV.call("pause_co_op_kick_complete", true)
	ENV.eq(H.draws[#H.draws].animate_list, nil, "coop kick_complete redraw keeps default animation")
	ENV.eq(H.draws[#H.draws].max_buttons, 10, "coop kick_complete draws max 10")
	-- monitor redraw keeps native default animation
	CONF.coop_active = false
	ENV.delay_stop = true
	local ok, err = ENV.pcall("pause_co_op_monitor_co_op_active")
	ENV.delay_stop = false
	ENV.eq(ok, false, "monitor stopped by sentinel")
	ENV.contains(tostring(err), "SR4_TEST_DELAY_STOP", "monitor reached delay")
	ENV.eq(H.draws[#H.draws].animate_list, nil, "coop monitor redraw keeps default animation")
	ENV.eq(H.draws[#H.draws].max_buttons, 10, "coop monitor draws max 10")
end

function TESTS.pause_coop_dialog_info()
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
	ENV.call("pause_co_op_menu_init")
	-- exact descriptions unchanged (wording assertions)
	ENV.LIST:set_selection(find_row_index(10) - 1)
	ENV.call("pause_co_op_menu_nav_down")
	ENV.eq(ENV.LIST:get_id(), 10, "mode row selected")
	local mode_info = ENV.coop_info()
	ENV.eq(mode_info, "Online mode: auto, Steam or EOS. Restart required.", "coop mode description unchanged EN")
	ENV.call("pause_co_op_menu_nav_down")
	ENV.eq(ENV.LIST:get_id(), 11, "stability row selected")
	local stab_info = ENV.coop_info()
	ENV.eq(stab_info, "Stability patches: crashes, disconnects, loading. Saved.", "coop stability description unchanged EN")
	-- X confirmation clears the info line immediately before the dialog
	ENV.clear_events()
	ENV.call("pause_co_op_menu_button_x")
	ENV.eq(#H.dialogs, 1, "X opens confirmation dialog")
	local dgi = last_dialog_event(1)
	ENV.truthy(dgi ~= nil, "confirmation event recorded")
	ENV.eq(H.events[dgi].name, "dialog_confirmation", "X dialog is a confirmation")
	local prev = H.events[dgi - 1]
	ENV.eq(prev.name, "coop_info", "info line updated immediately before X dialog")
	ENV.eq(prev.value, "", "info line cleared before X dialog")
	ENV.eq(ENV.coop_info(), "", "info line stays clear while X dialog open")
	-- cancel callback restores info line via refresh
	ENV.call("pause_co_op_menu_revert", 1, 1)
	ENV.eq(ENV.coop_info(), stab_info, "cancel restores current row info line")
	ENV.eq(#H.cfg_sets, 0, "cancel writes nothing")
	-- confirm callback resets values, rebuilds and restores info for the kept row
	ENV.call("pause_co_op_menu_button_x")
	ENV.eq(ENV.coop_info(), "", "info cleared again for second X dialog")
	ENV.call("pause_co_op_menu_revert", 0, 1)
	ENV.eq(CFG.mode, "auto", "confirm resets mode")
	ENV.eq(ENV.LIST:get_id(), 11, "confirm keeps stability row selected")
	ENV.eq(ENV.coop_info(), stab_info, "confirm restores info line after rebuild")
	ENV.eq(ENV.coop_info(), "Stability patches: crashes, disconnects, loading. Saved.", "restored description exact")
	-- apply failure: redraw/refresh, clear info, then dialog with callback
	CONF.cfg_save_ok = false
	ENV.clear_events()
	ENV.call("pause_co_op_menu_nav_left")
	ENV.eq(#H.cfg_sets, 1, "failed co-op toggle attempts one write")
	ENV.eq(#H.dialogs, 1, "failed co-op toggle shows warning")
	ENV.eq(last_dialog().title, "MENU_TITLE_WARNING", "coop save failure dialog title")
	ENV.contains(last_dialog().body, "Could not save the SR4 Fix setting", "coop save failure dialog body")
	ENV.eq(last_dialog().args[3], "Sr4_coop_dialog_closed", "coop save failure dialog close callback")
	dgi = last_dialog_event(1)
	ENV.truthy(dgi ~= nil, "save failure dialog event recorded")
	ENV.eq(H.events[dgi].name, "dialog_message", "save failure event is message")
	local last_draw = nil
	for i = 1, dgi - 1 do
		if H.events[i].name == "draw_items" then last_draw = i end
	end
	ENV.truthy(last_draw ~= nil, "redraw happened before failure dialog")
	ENV.eq(H.events[last_draw].animate_list, false, "redraw before failure dialog disables intro animation")
	ENV.eq(H.events[dgi - 1].name, "coop_info", "info line cleared right before failure dialog")
	ENV.eq(H.events[dgi - 1].value, "", "cleared info line value empty")
	ENV.eq(has_event_after(dgi, "draw_items"), false, "no redraw while failure dialog open")
	ENV.call("Sr4_coop_dialog_closed", 0, 0)
	ENV.eq(ENV.coop_info(), stab_info, "dialog close callback restores info line")
	CONF.cfg_save_ok = true
	-- reset defaults failure: rebuild/refresh, clear info right before dialog with callback
	CONF.cfg_save_ok = false
	ENV.clear_events()
	ENV.call("pause_co_op_menu_button_x")
	ENV.call("pause_co_op_menu_revert", 0, 1)
	ENV.eq(#H.cfg_sets, 6, "reset failure attempted six writes")
	ENV.eq(#H.dialogs, 2, "reset failure adds warning dialog after confirmation")
	local last_dlg = last_dialog()
	ENV.eq(last_dlg.title, "MENU_TITLE_WARNING", "reset failure dialog title")
	ENV.contains(last_dlg.body, "Could not save the SR4 Fix defaults", "reset failure dialog body")
	ENV.eq(last_dlg.args[3], "Sr4_coop_dialog_closed", "reset failure dialog close callback")
	dgi = last_dialog_event(1)
	ENV.eq(H.events[dgi].name, "dialog_message", "reset failure event message")
	ENV.eq(H.events[dgi - 1].name, "coop_info", "info cleared right before reset failure dialog")
	ENV.eq(H.events[dgi - 1].value, "", "reset failure info cleared value")
	ENV.eq(has_event_after(dgi, "draw_items"), false, "no redraw while reset failure dialog open")
	ENV.call("Sr4_coop_dialog_closed", 0, 0)
	ENV.eq(ENV.coop_info(), stab_info, "reset failure dialog close restores info")
	CONF.cfg_save_ok = true
	-- stale info + offline steam invite
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("Sr4_coop_dialog_closed", 0, 0)
	ENV.eq(ENV.coop_info(), stab_info, "info restored on stability row before stale test")
	local steam_pos = find_row_index(8)
	ENV.truthy(steam_pos ~= nil, "steam invite row present")
	ENV.LIST:set_selection(steam_pos)
	ENV.eq(ENV.coop_info(), stab_info, "info line still shows previous row before invite check")
	CONF.connected_network = false
	ENV.clear_events()
	ENV.call("pause_co_op_menu_button_a")
	ENV.eq(#H.dialogs, 1, "offline steam invite dialog")
	ENV.eq(last_dialog().body, "NO_NETWORK_CONNECTION", "offline steam invite body")
	ENV.eq(last_dialog().args[3], "Sr4_coop_dialog_closed", "offline steam invite callback")
	dgi = last_dialog_event(1)
	ENV.eq(H.events[dgi - 1].name, "coop_info", "info cleared immediately before offline invite dialog")
	ENV.eq(H.events[dgi - 1].value, "", "offline invite cleared info value")
	ENV.call("Sr4_coop_dialog_closed", 0, 0)
	ENV.eq(ENV.coop_info(), "", "offline invite close refreshes info on non-setting row")
	-- stale info + epic service offline
	CONF.connected_network = true
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("Sr4_coop_dialog_closed", 0, 0)
	ENV.eq(ENV.coop_info(), stab_info, "info refreshed on stability row")
	ENV.LIST:set_selection(find_row_index(9))
	CONF.connected_service = false
	ENV.clear_events()
	ENV.call("pause_co_op_menu_button_a")
	ENV.eq(#H.dialogs, 1, "epic service offline dialog")
	ENV.eq(last_dialog().body, "NOT_LOGGED_IN_EPIC", "epic service offline body")
	ENV.eq(last_dialog().args[3], "Sr4_coop_dialog_closed", "epic service offline callback")
	dgi = last_dialog_event(1)
	ENV.eq(H.events[dgi - 1].name, "coop_info", "info cleared immediately before epic offline dialog")
	ENV.eq(H.events[dgi - 1].value, "", "epic offline cleared info value")
	ENV.call("Sr4_coop_dialog_closed", 0, 0)
	ENV.eq(ENV.coop_info(), "", "epic offline close leaves non-setting row info empty")
	-- stale info + not signed in (steam invite)
	CONF.connected_service = true
	CONF.signed_in = false
	ENV.LIST:set_selection(find_row_index(11))
	ENV.call("Sr4_coop_dialog_closed", 0, 0)
	ENV.eq(ENV.coop_info(), stab_info, "info refreshed again before signed-in check")
	ENV.LIST:set_selection(steam_pos)
	ENV.clear_events()
	ENV.call("pause_co_op_menu_button_a")
	ENV.eq(#H.dialogs, 1, "not signed in dialog")
	ENV.eq(last_dialog().body, "MULTI_NOT_SIGNED_IN", "not signed in body")
	ENV.eq(last_dialog().args[3], "Sr4_coop_dialog_closed", "not signed in callback")
	dgi = last_dialog_event(1)
	ENV.eq(H.events[dgi - 1].name, "coop_info", "info cleared immediately before signed-in dialog")
	ENV.eq(H.events[dgi - 1].value, "", "signed-in dialog cleared info value")
	CONF.signed_in = true
	ENV.call("Sr4_coop_dialog_closed", 0, 0)
	ENV.eq(ENV.coop_info(), "", "signed-in close leaves non-setting row info empty")
	-- dialogs in other screens (invite list) do not touch the co-op info line
	CONF.connected_network = true
	CONF.connected_service = true
	CONF.signed_in = true
	CONF.steam_mode = true
	CONF.pc_epicstore = false
	CONF.steam_available = true
	FRIENDS = { { name = "Fail", tag = "500", online = true, joinable = true, invite_ok = false } }
	ENV.call("pause_co_op_menu_init")
	ENV.LIST:set_selection(find_row_index(8))
	ENV.setg("Coop_connect_operation", ENV.getg("COOP_ONLINE_JOIN_LIST"))
	ENV.clear_events()
	ENV.call("pause_co_op_menu_button_a")
	ENV.truthy(ENV.has_transition("push", "pause_invite_friends"), "steam invite pushes invite screen")
	ENV.eq(ENV.coop_info(), "", "push clears info line")
	ENV.clear_events()
	ENV.getg("Sr4_state").invite_channel = "steam"
	pause_init(ENV.getg("COOP_INVITE_LIST"))
	ENV.call("pause_invite_friends_do_responder")
	ENV.clear_events()
	ENV.call("pause_invite_friends_button_a")
	ENV.truthy(#H.dialogs > 0, "invite failure shows dialog on invite screen")
	ENV.eq(last_dialog().title, "INVITE_FAILED_TITLE", "invite failure dialog title")
	local saw_info = false
	for i = 1, #H.events do
		if H.events[i].name == "coop_info" then saw_info = true end
	end
	ENV.eq(saw_info, false, "invite-screen dialog never clears co-op info line")
	ENV.eq(last_dialog().args[3], nil, "invite-screen dialog keeps native callback")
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
