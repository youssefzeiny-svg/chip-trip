extends Control
## Minimal text client used to test the server before any 3D exists.
## It also shows the pattern the real 3D client will follow: listen to the
## signals on the Net node, and send requests with net.rpc_xxx.rpc_id(1, ...).

const Transport = preload("res://scripts/net/transport.gd")
const GameOptions = preload("res://scripts/shared/game_options.gd")

var net = null
var address := "127.0.0.1"
var port := 7777
var player_name := ""
var password := ""      # with a name: log in (or register) as soon as we connect

var out: RichTextLabel
var input: LineEdit
var last_state: Dictionary = {}
var _auto_register := false

const PHASE_NAMES := ["Waiting", "Preflop", "Flop", "Turn", "River"]
const RANKS := "23456789TJQKA"
const SUITS := "cdhs"

const HELP := """Commands:
  register <name> <password>  create an account (6+ characters) and log in
  login <name> <password>     log in to an existing account
  daily                      claim the daily chip reward
  logout
  lobby                      who is online, and the stake levels
  find <6|9> <stakes> <buyin> [map]   e.g.  find 6 1 500   (map 0-3, leave out for any)
  sitout                     skip the next hands but keep your seat
  fold | check | call | allin
  raise <total>              raise TO this total for the street, e.g.  raise 60
  rebuy <amount>             when you are out of chips
  sitin                      come back after being sat out
  leave                      stand up (after the hand if you are in one)
"""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var box := VBoxContainer.new()
	add_child(box)
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	out = RichTextLabel.new()
	out.size_flags_vertical = Control.SIZE_EXPAND_FILL
	out.scroll_following = true
	box.add_child(out)

	input = LineEdit.new()
	input.placeholder_text = "type a command (help)"
	input.text_submitted.connect(_on_submit)
	box.add_child(input)
	input.grab_focus()

	net.lobby_received.connect(_on_lobby)
	net.joined.connect(_on_joined)
	net.left.connect(_on_left)
	net.table_state_received.connect(_on_state)
	net.hand_result_received.connect(_on_result)
	net.error_received.connect(func(m): _say("! " + m))
	net.auth_ok.connect(_on_auth_ok)
	net.auth_failed.connect(_on_auth_failed)
	net.profile_received.connect(func(p): _say("  [%s: %d chips, level %d, %d/%d XP]" % [
		p["name"], p["chips"], p["level"], p["xp_into"], p["xp_needed"]]))
	net.daily_claimed.connect(func(amount, streak): _say("Daily reward: +%d chips (day %d in a row)" % [amount, streak]))
	net.level_up.connect(func(level): _say("*** Level up! You are now level %d ***" % level))

	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(func(): _say("Connection failed"))
	multiplayer.server_disconnected.connect(func(): _say("Server disconnected"))

	var peer: MultiplayerPeer = Transport.make_client(address, port)
	if peer == null:
		_say("Could not create client")
		return
	multiplayer.multiplayer_peer = peer
	_say("Connecting to %s:%d ..." % [address, port])


func _say(text: String) -> void:
	out.add_text(text + "\n")


func _on_connected() -> void:
	if player_name != "" and password != "":
		_say("Connected. Logging in as %s ..." % player_name)
		_auto_register = true
		net.rpc_login.rpc_id(1, player_name, password, false)
	else:
		_say("Connected. Type 'login <name> <password>' or 'register <name> <password>'.")


func _on_auth_ok(p: Dictionary, _token: String, is_new: bool) -> void:
	_auto_register = false
	_say("%s %s. Chips %d, level %d. Type 'help'." % [
		"Account created for" if is_new else "Welcome back,", p["name"], p["chips"], p["level"]])
	if p["daily_available"]:
		_say("Daily reward ready: type 'daily' for +%d chips." % p["daily_amount"])


func _on_auth_failed(message: String) -> void:
	# Started with --name/--password and the account does not exist yet: create it.
	if _auto_register:
		_auto_register = false
		_say("No login for %s yet, creating the account ..." % player_name)
		net.rpc_register.rpc_id(1, player_name, password, false)
		return
	_say("! " + message)


# ------------------------------------------------------------------ input

func _on_submit(text: String) -> void:
	input.clear()
	var parts := text.strip_edges().split(" ", false)
	if parts.is_empty():
		return
	var cmd: String = parts[0].to_lower()
	match cmd:
		"help":
			_say(HELP)
		"register", "login":
			if parts.size() < 3:
				_say("usage: %s <name> <password>" % cmd)
			elif cmd == "register":
				net.rpc_register.rpc_id(1, parts[1], parts[2], false)
			else:
				net.rpc_login.rpc_id(1, parts[1], parts[2], false)
		"daily":
			net.rpc_claim_daily.rpc_id(1)
		"logout":
			net.rpc_logout.rpc_id(1, "")
			_say("Logged out.")
		"lobby":
			net.rpc_request_lobby.rpc_id(1)
		"find":
			if parts.size() < 4:
				_say("usage: find <6|9> <stakes> <buyin> [map]")
			else:
				var venue: int = int(parts[4]) if parts.size() > 4 else GameOptions.ANY_VENUE
				net.rpc_find_game.rpc_id(1, int(parts[1]), venue, int(parts[2]), int(parts[3]))
		"sitout":
			net.rpc_sit_out.rpc_id(1)
		"leave":
			net.rpc_leave.rpc_id(1)
		"fold", "check", "call", "allin":
			net.rpc_action.rpc_id(1, cmd, 0)
		"raise":
			if parts.size() < 2:
				_say("usage: raise <total>")
			else:
				net.rpc_action.rpc_id(1, "raise", int(parts[1]))
		"rebuy":
			if parts.size() < 2:
				_say("usage: rebuy <amount>")
			else:
				net.rpc_rebuy.rpc_id(1, int(parts[1]))
		"sitin":
			net.rpc_sit_in.rpc_id(1)
		_:
			_say("Unknown command. Type 'help'.")


# ------------------------------------------------------------------ server messages

func _on_lobby(info: Dictionary) -> void:
	_say("--- %d online, %d at %d table(s). Stakes: ---" % [info["online"], info["playing"], info["tables"]])
	for i in range(GameOptions.STAKES.size()):
		var st: Dictionary = GameOptions.STAKES[i]
		_say("[%d] %s  buy-in %d-%d" % [i, GameOptions.stakes_label(i), st["min_buy"], st["max_buy"]])


func _on_joined(room_id: int, seat: int) -> void:
	_say("Seated at table %d, seat %d" % [room_id, seat])


func _on_left(bankroll: int) -> void:
	last_state = {}
	_say("You left the table. Bankroll: %d" % bankroll)


func _card(c: int) -> String:
	return RANKS[c % 13] + SUITS[floori(c / 13.0)]


func _cards(arr: Array) -> String:
	var parts: Array = []
	for c in arr:
		parts.append(_card(c))
	return " ".join(parts) if parts.size() > 0 else "-"


func _on_state(st: Dictionary) -> void:
	last_state = st
	var lines: Array = []
	lines.append("")
	lines.append("=== %s | hand #%d | %s | pot %d ===" % [
		st["title"], st["hand_id"], PHASE_NAMES[st["phase"]], st["pot"]])
	lines.append("Board: " + _cards(st["board"]))
	for s in st["seats"]:
		if not s["occupied"]:
			continue
		var marker := "  "
		if s["i"] == st["to_act"]:
			marker = "> "
		var flags: Array = []
		if s["i"] == st["button"]:
			flags.append("D")
		if s["folded"]:
			flags.append("folded")
		if s["all_in"]:
			flags.append("all-in")
		if s["sitting_out"]:
			flags.append("sitting out")
		if s["i"] == st["you"]:
			flags.append("YOU")
		lines.append("%sseat %d %s stack %d bet %d  %s" % [
			marker, s["i"], String(s["name"]).rpad(12), s["stack"], s["bet"], ",".join(flags)])
	if st["hole"].size() > 0:
		lines.append("Your cards: " + _cards(st["hole"]))
	var legal: Dictionary = st["legal"]
	if not legal.is_empty():
		var opts: Array = ["fold"]
		if legal["check"]:
			opts.append("check")
		else:
			opts.append("call %d" % legal["call"])
		if legal["can_raise"]:
			opts.append("raise %d-%d" % [legal["min_raise_to"], legal["max_raise_to"]])
		lines.append("YOUR TURN (%.0fs): %s" % [st["seconds_left"], " | ".join(opts)])
	_say("\n".join(lines))


func _on_result(res: Dictionary) -> void:
	var names := {}
	if last_state.has("seats"):
		for s in last_state["seats"]:
			names[s["i"]] = s["name"]
	_say("--- Hand over. Board: %s ---" % _cards(res["board"]))
	for seat_idx in res["reveal"].keys():
		_say("  %s shows %s (%s)" % [names.get(seat_idx, "seat %d" % seat_idx),
				_cards(res["reveal"][seat_idx]), res["hands"].get(seat_idx, "")])
	for p in res["pots"]:
		var who: Array = []
		for w in p["winners"]:
			who.append(str(names.get(w, "seat %d" % w)))
		var how: String = ""
		if p["hand"] != "":
			how = " with " + p["hand"]
		_say("  %s wins %d%s" % [", ".join(who), p["amount"], how])
