extends Node
## Connects the 3D table to the real server (the same one the text client uses).
##
## Flow: connect -> log in (saved "remember me" token, or the login screen)
##       -> welcome -> lobby -> table size -> map -> stakes and buy-in
##       -> the server finds a table -> play.  Leaving a table returns to the lobby.
##
## Flags:  --online --address=127.0.0.1 --port=7777
##         --name=Alice (pre-fills the login box)   --profile=alice (separate saved login)

const MenuScreen = preload("res://scripts/client3d/menu_screen.gd")
const SessionStore = preload("res://scripts/client/session_store.gd")
const Transport = preload("res://scripts/net/transport.gd")

var view = null
var net = null
var address := "127.0.0.1"
var port := 7777
var player_name := ""          # only used to pre-fill the login box
var session_profile := "default"

var _screen
var _session
var _profile: Dictionary = {}
var _joined := false
var _tried_token := false
var _save_login := true
var _live_token := ""          # this session's login token (in memory), for reconnecting
var _live_name := ""
var _reconnects := 0           # automatic reconnect attempts left
var _reveal := false           # joined a table, waiting for its first state before showing it


func _ready() -> void:
	_session = SessionStore.new(session_profile)
	_screen = MenuScreen.new()
	add_child(_screen)
	# Always ask for a login token: it is what lets the game reconnect by
	# itself if the connection drops. It is only saved to disk ("remember me")
	# when the box was ticked.
	_screen.login_submitted.connect(func(n: String, p: String, r: bool):
		_save_login = r
		net.rpc_login.rpc_id(1, n, p, true))
	_screen.register_submitted.connect(func(n: String, p: String, r: bool):
		_save_login = r
		net.rpc_register.rpc_id(1, n, p, true))
	_screen.find_game_requested.connect(_on_find_game)
	_screen.look_chosen.connect(func(look: Dictionary): net.rpc_set_look.rpc_id(1, look))
	_screen.buy_requested.connect(func(id: String, color: int): net.rpc_buy_item.rpc_id(1, id, color))
	_screen.equip_requested.connect(func(slot: String, id: String, color: int): net.rpc_equip.rpc_id(1, slot, id, color))
	_screen.daily_pressed.connect(func(): net.rpc_claim_daily.rpc_id(1))
	_screen.logout_pressed.connect(_on_logout)
	_screen.retry_pressed.connect(_connect)

	net.auth_ok.connect(_on_auth_ok)
	net.auth_failed.connect(_on_auth_failed)
	net.profile_received.connect(_on_profile)
	net.daily_claimed.connect(_on_daily_claimed)
	net.level_up.connect(func(level: int): view.show_message("Level up! You are now level %d" % level))
	net.lobby_received.connect(_on_lobby)
	net.joined.connect(_on_joined)
	net.left.connect(_on_left)
	net.table_state_received.connect(_on_state)
	net.hand_result_received.connect(_on_result)
	net.error_received.connect(_on_error)
	view.action_requested.connect(_on_action)
	view.leave_requested.connect(_on_leave)
	view.rebuy_requested.connect(func(amount: int): net.rpc_rebuy.rpc_id(1, amount))
	view.sit_in_requested.connect(func(): net.rpc_sit_in.rpc_id(1))
	view.sit_out_requested.connect(func(): net.rpc_sit_out.rpc_id(1))
	view.chat_requested.connect(func(t: String): net.rpc_chat.rpc_id(1, t))
	view.emote_requested.connect(func(i: int): net.rpc_emote.rpc_id(1, i))
	net.chat_received.connect(func(seat: int, who: String, text: String): view.show_chat(seat, who, text))
	net.emote_received.connect(func(seat: int, i: int): view.show_emote(seat, i))
	_screen.private_create_requested.connect(func(seats: int, venue: int, stakes: int, amount: int):
		net.rpc_create_private.rpc_id(1, seats, venue, stakes, amount))
	_screen.join_code_requested.connect(func(code: String): net.rpc_join_code.rpc_id(1, code, 0))
	_screen.stats_requested.connect(func(): net.rpc_request_stats.rpc_id(1))
	net.stats_received.connect(func(st: Dictionary): _screen.set_stats(st))
	view.set_ingame(false)

	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed)
	multiplayer.server_disconnected.connect(_on_dropped)
	_connect()


func _connect() -> void:
	_joined = false
	multiplayer.multiplayer_peer = null
	var peer: MultiplayerPeer = Transport.make_client(address, port)
	if peer == null:
		_screen.show_status("Could not start the connection", true)
		return
	multiplayer.multiplayer_peer = peer
	_screen.show_status("Connecting ...")


# ------------------------------------------------------------------ connection

func _on_connected() -> void:
	var who: String = _live_name if _live_token != "" else _session.player_name
	var token: String = _live_token if _live_token != "" else _session.token
	if token != "" and who != "":
		_tried_token = true
		_screen.show_status(("Reconnecting as %s ..." if _reconnects > 0 else "Signing in as %s ...") % who)
		net.rpc_login_token.rpc_id(1, who, token)
	else:
		_screen.show_login(_first_name())


func _on_failed() -> void:
	if _reconnects > 0:
		_retry_soon()
		return
	_screen.show_status("Could not reach the server. Is it running?", true)


## Connection lost: try to get back in by itself (your seat is kept for you).
func _on_dropped() -> void:
	var was_seated: bool = _joined
	_joined = false
	view.set_ingame(false)
	if _live_token != "":
		_reconnects = 6
		_screen.show_status("Connection lost. Reconnecting ..." + ("\nYour seat is being kept for you." if was_seated else ""))
		_retry_soon()
	else:
		_screen.show_status("Disconnected from the server.", true)


func _retry_soon() -> void:
	_reconnects -= 1
	if _reconnects < 0:
		_reconnects = 0
		_screen.show_status("Could not reconnect. Your seat is kept for 10 minutes: try again.", true)
		return
	await get_tree().create_timer(2.5).timeout
	_connect()


func _first_name() -> String:
	return player_name if player_name != "" else _session.player_name


# ------------------------------------------------------------------ account

func _on_auth_ok(profile: Dictionary, token: String, is_new: bool) -> void:
	_profile = profile
	var who: String = str(profile.get("name", ""))
	var reconnected: bool = _reconnects > 0
	_reconnects = 0
	if token != "":
		_live_token = token
		_live_name = who
		if _save_login:
			_session.remember(who, token)          # "remember me" was ticked
		else:
			_session.remember(who, "")             # keep only the name
	elif _tried_token and _live_token == "":
		_live_token = _session.token
		_live_name = who
	_tried_token = false
	if reconnected:
		_screen.show_lobby()       # rpc_joined follows if a seat was kept
	else:
		_screen.show_welcome(profile, is_new)


func _on_auth_failed(message: String) -> void:
	if _tried_token:
		# The saved login is no longer good: forget it and ask for the password.
		_tried_token = false
		_reconnects = 0
		if _live_token == _session.token:
			_session.forget_token()
		_live_token = ""
		_screen.show_login(_first_name(), message)
	else:
		_screen.show_login_error(message)


func _on_profile(profile: Dictionary) -> void:
	_profile = profile
	_screen.update_profile(profile)


func _on_daily_claimed(amount: int, streak: int) -> void:
	_screen.set_message("Daily reward: +%s chips (day %d in a row)" % [MenuScreen.commas(amount), streak])


func _on_logout() -> void:
	net.rpc_logout.rpc_id(1, _live_token if _live_token != "" else _session.token)
	_session.forget_token()
	_live_token = ""
	_profile = {}
	_screen.show_login(_session.player_name)


# ------------------------------------------------------------------ getting to a table

func _on_lobby(info: Dictionary) -> void:
	_screen.set_lobby_info(info)


func _on_find_game(seats: int, venue: int, stakes: int, amount: int) -> void:
	net.rpc_find_game.rpc_id(1, seats, venue, stakes, amount)


func _on_joined(_room_id: int, _seat: int) -> void:
	_joined = true
	view.show_message("")
	# Keep the menu up until the table's first state arrives: it says which map
	# this table is on, so the right room (and its music) is ready before we
	# show anything. A safety timer shows the table anyway if the state is slow.
	_reveal = true
	get_tree().create_timer(2.0).timeout.connect(_reveal_table)


func _reveal_table() -> void:
	if not _reveal or not _joined:
		return
	_reveal = false
	_screen.close()
	view.set_ingame(true)


func _on_left(_bankroll: int) -> void:
	_joined = false
	_reveal = false
	view.set_ingame(false)
	if not _profile.is_empty():
		_screen.show_lobby()


# ------------------------------------------------------------------ at the table

func _on_state(state: Dictionary) -> void:
	view.apply_state(state)
	_reveal_table()


func _on_result(result: Dictionary) -> void:
	view.show_result(result)


func _on_error(message: String) -> void:
	if _joined:
		view.show_message("! " + message)
	else:
		_screen.set_message(message, false)


func _on_action(action: String, amount: int) -> void:
	net.rpc_action.rpc_id(1, action, amount)


func _on_leave() -> void:
	net.rpc_leave.rpc_id(1)
