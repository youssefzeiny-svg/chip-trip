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


func _ready() -> void:
	_session = SessionStore.new(session_profile)
	_screen = MenuScreen.new()
	add_child(_screen)
	_screen.login_submitted.connect(func(n: String, p: String, r: bool): net.rpc_login.rpc_id(1, n, p, r))
	_screen.register_submitted.connect(func(n: String, p: String, r: bool): net.rpc_register.rpc_id(1, n, p, r))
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
	if _session.token != "" and _session.player_name != "":
		_tried_token = true
		_screen.show_status("Signing in as %s ..." % _session.player_name)
		net.rpc_login_token.rpc_id(1, _session.player_name, _session.token)
	else:
		_screen.show_login(_first_name())


func _on_failed() -> void:
	_screen.show_status("Could not reach the server. Is it running?", true)


func _on_dropped() -> void:
	_joined = false
	view.set_ingame(false)
	_screen.show_status("Disconnected from the server.", true)


func _first_name() -> String:
	return player_name if player_name != "" else _session.player_name


# ------------------------------------------------------------------ account

func _on_auth_ok(profile: Dictionary, token: String, is_new: bool) -> void:
	_profile = profile
	var who: String = str(profile.get("name", ""))
	if token != "":
		_session.remember(who, token)          # "remember me" was ticked
	elif not _tried_token:
		_session.remember(who, "")             # password login without "remember me"
	_tried_token = false
	_screen.show_welcome(profile, is_new)


func _on_auth_failed(message: String) -> void:
	if _tried_token:
		# The saved login is no longer good: forget it and ask for the password.
		_tried_token = false
		_session.forget_token()
		_screen.show_login(_first_name(), message)
	else:
		_screen.show_login_error(message)


func _on_profile(profile: Dictionary) -> void:
	_profile = profile
	_screen.update_profile(profile)


func _on_daily_claimed(amount: int, streak: int) -> void:
	_screen.set_message("Daily reward: +%s chips (day %d in a row)" % [MenuScreen.commas(amount), streak])


func _on_logout() -> void:
	net.rpc_logout.rpc_id(1, _session.token)
	_session.forget_token()
	_profile = {}
	_screen.show_login(_session.player_name)


# ------------------------------------------------------------------ getting to a table

func _on_lobby(info: Dictionary) -> void:
	_screen.set_lobby_info(info)


func _on_find_game(seats: int, venue: int, stakes: int, amount: int) -> void:
	net.rpc_find_game.rpc_id(1, seats, venue, stakes, amount)


func _on_joined(_room_id: int, _seat: int) -> void:
	_joined = true
	_screen.close()
	view.set_ingame(true)
	view.show_message("")


func _on_left(_bankroll: int) -> void:
	_joined = false
	view.set_ingame(false)
	if not _profile.is_empty():
		_screen.show_lobby()


# ------------------------------------------------------------------ at the table

func _on_state(state: Dictionary) -> void:
	view.apply_state(state)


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
