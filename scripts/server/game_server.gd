extends Node
## Authoritative game server: owns every table, validates every request,
## runs turn timers, and sends each player only what they may see.
##
## Clients never touch table state directly; they send requests (via net.gd)
## and the server answers with fresh snapshots.

const PokerTable = preload("res://scripts/engine/poker_table.gd")
const AccountStore = preload("res://scripts/server/account_store.gd")
const GameOptions = preload("res://scripts/shared/game_options.gd")
const Wardrobe = preload("res://scripts/shared/wardrobe.gd")

const TURN_SECONDS := 25
const FIRST_HAND_DELAY_MS := 2000
const NEXT_HAND_DELAY_MS := 5000
const SAVE_EVERY_MS := 1000      # how often changed accounts are written to disk
const MAX_AUTH_FAILURES := 8     # failed logins on one connection before it is dropped
const MAX_TIMEOUTS := 2         # timeouts in a row before a player is sat out

class Room:
	var id := 0
	var title := ""
	var venue := 0                # which map everyone at this table sees
	var stakes := 0               # index into GameOptions.STAKES
	var table = null              # PokerTable
	var peer_seat := {}           # peer id -> seat index
	var seat_key := {}            # seat index -> account key (survives a disconnect mid-hand)
	var timeouts := {}            # seat index -> consecutive timeouts
	var deadline_ms := 0          # when the current player's turn expires (0 = none)
	var next_hand_ms := 0         # when the next hand starts (0 = nothing scheduled)
	var acting_seat := -1
	var reported_hand := 0        # last hand_id whose result was sent


var net = null          # the Net node (set by main.gd)
var rooms := {}         # room id -> Room. Tables open when needed and close when empty.
var _next_room_id := 1
var _rng := RandomNumberGenerator.new()
var store = null        # AccountStore: every saved player record
var data_path := "user://accounts.json"   # set by main.gd (--data=...)
var players := {}       # peer id -> {"name": String, "key": account key, "room": int}  (logged-in only)
var online := {}        # account key -> peer id (one connection per account)
var _auth_failures := {}   # peer id -> failed login attempts on this connection
var _next_save_ms := 0


func _ready() -> void:
	store = AccountStore.new(data_path)
	store.load_file()
	store.save_if_dirty()
	print("Accounts: %d loaded from %s" % [store.accounts.size(), ProjectSettings.globalize_path(store.path)])
	_rng.randomize()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)


func _process(_delta: float) -> void:
	var now: int = Time.get_ticks_msec()
	if now >= _next_save_ms:
		_next_save_ms = now + SAVE_EVERY_MS
		store.save_if_dirty()
	for room in rooms.values():
		if room.next_hand_ms > 0 and now >= room.next_hand_ms:
			room.next_hand_ms = 0
			if room.table.start_hand():
				_after_change(room)
		elif room.deadline_ms > 0 and now >= room.deadline_ms:
			_on_turn_timeout(room)


# ------------------------------------------------------------------ connections

func _on_peer_connected(peer: int) -> void:
	print("peer connected: ", peer)


func _on_peer_disconnected(peer: int) -> void:
	print("peer disconnected: ", peer)
	_auth_failures.erase(peer)
	_drop_player(peer)


func _exit_tree() -> void:
	if store != null:
		store.save_if_dirty()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and store != null:
		store.save_if_dirty()


## Forget a logged-in connection. Chips on a table go back to the account:
## at once if they are between hands, or when the hand ends if they are in one.
func _drop_player(peer: int) -> void:
	if not players.has(peer):
		return
	var key: String = players[peer]["key"]
	var room = _room_of(peer)
	players.erase(peer)
	if online.get(key, 0) == peer:
		online.erase(key)
	if room != null:
		var seat: int = room.peer_seat[peer]
		room.peer_seat.erase(peer)
		var cash: int = room.table.stand(seat)   # folds them if they are in a hand
		if cash >= 0:
			store.cash_out(key, cash)
			room.seat_key.erase(seat)
			room.timeouts.erase(seat)
		_after_change(room)
		_close_if_empty(room)
	store.save_if_dirty()


# ------------------------------------------------------------------ accounts
# (called by net.gd; `peer` is the real sender id, never something the client claims)

func _now() -> int:
	return int(Time.get_unix_time_from_system())


func on_register(peer: int, p_name: String, password: String, remember: bool) -> void:
	if players.has(peer):
		_auth_fail(peer, "You are already logged in", false)
		return
	var res: Dictionary = store.register(p_name, password, _now())
	if not res["ok"]:
		_auth_fail(peer, res["error"], true)
		return
	_log_in(peer, res["key"], remember, true)


func on_login(peer: int, p_name: String, password: String, remember: bool) -> void:
	if players.has(peer):
		_auth_fail(peer, "You are already logged in", false)
		return
	var res: Dictionary = store.login(p_name, password, _now())
	if not res["ok"]:
		_auth_fail(peer, res["error"], true)
		return
	_log_in(peer, res["key"], remember, false)


func on_login_token(peer: int, p_name: String, token: String) -> void:
	if players.has(peer):
		_auth_fail(peer, "You are already logged in", false)
		return
	var res: Dictionary = store.login_token(p_name, token, _now())
	if not res["ok"]:
		_auth_fail(peer, res["error"], true)
		return
	_log_in(peer, res["key"], false, false)


func _auth_fail(peer: int, message: String, count: bool) -> void:
	net.rpc_auth_failed.rpc_id(peer, message)
	if not count:
		return
	var n: int = _auth_failures.get(peer, 0) + 1
	_auth_failures[peer] = n
	if n >= MAX_AUTH_FAILURES:
		print("dropping peer %d: too many failed logins" % peer)
		multiplayer.multiplayer_peer.disconnect_peer(peer)


func _log_in(peer: int, key: String, remember: bool, is_new: bool) -> void:
	# One connection per account: a new login replaces the old one (this is
	# also what lets you back in after a crash, before the old one times out).
	if online.has(key):
		var old: int = online[key]
		if old != peer:
			_error(old, "You logged in somewhere else")
			_drop_player(old)
			multiplayer.multiplayer_peer.disconnect_peer(old)
	_auth_failures.erase(peer)
	players[peer] = {"name": store.accounts[key]["name"], "key": key, "room": -1}
	online[key] = peer
	var token := ""
	if remember:
		token = store.issue_token(key, _now())
	store.save_if_dirty()
	net.rpc_auth_ok.rpc_id(peer, store.profile(key, _now()), token, is_new)
	_send_lobby(peer)


func on_logout(peer: int, token: String) -> void:
	if not players.has(peer):
		return
	var key: String = players[peer]["key"]
	if token != "":
		store.revoke_token(key, token)
	_drop_player(peer)


func on_claim_daily(peer: int) -> void:
	if not players.has(peer):
		_error(peer, "Log in first")
		return
	var key: String = players[peer]["key"]
	var res: Dictionary = store.claim_daily(key, _now())
	if not res["ok"]:
		_error(peer, res["error"])
		return
	store.save_if_dirty()
	net.rpc_daily_claimed.rpc_id(peer, res["amount"], res["streak"])
	_send_profile(peer)


# ------------------------------------------------------------------ look & wardrobe

func on_set_look(peer: int, look: Dictionary) -> void:
	if not players.has(peer):
		_error(peer, "Log in first")
		return
	var res: Dictionary = store.set_look(players[peer]["key"], look)
	if not res["ok"]:
		_error(peer, res["error"])
		return
	_appearance_changed(peer)


func on_buy_item(peer: int, id: String, color: int) -> void:
	if not players.has(peer):
		_error(peer, "Log in first")
		return
	var key: String = players[peer]["key"]
	var res: Dictionary = store.buy_item(key, id)
	if not res["ok"]:
		_error(peer, res["error"])
		return
	var it: Dictionary = Wardrobe.item(id)
	store.equip(key, it["slot"], id, color)   # new clothes go straight on
	_appearance_changed(peer)


func on_equip(peer: int, slot: String, id: String, color: int) -> void:
	if not players.has(peer):
		_error(peer, "Log in first")
		return
	var res: Dictionary = store.equip(players[peer]["key"], slot, id, color)
	if not res["ok"]:
		_error(peer, res["error"])
		return
	_appearance_changed(peer)


func _appearance_changed(peer: int) -> void:
	store.save_if_dirty()
	_send_profile(peer)
	var room = _room_of(peer)
	if room != null:
		_send_state(room)   # so the table sees the new outfit


func _send_profile(peer: int) -> void:
	if players.has(peer):
		net.rpc_profile.rpc_id(peer, store.profile(players[peer]["key"], _now()))


func _bankroll(peer: int) -> int:
	return store.chips(players[peer]["key"])


# ------------------------------------------------------------------ table requests

func on_request_lobby(peer: int) -> void:
	_send_lobby(peer)


## Matchmaking. Puts the player at a table with these settings that has a free
## seat (the fullest one, so tables fill up instead of spreading thin), or
## opens a new table if there is none.
func on_find_game(peer: int, seats: int, venue: int, stakes: int, buy_in: int) -> void:
	if not players.has(peer):
		_error(peer, "Log in first")
		return
	var p: Dictionary = players[peer]
	if p["room"] != -1:
		_error(peer, "You are already seated at a table")
		return
	if not GameOptions.valid_size(seats) or not GameOptions.valid_venue(venue) or not GameOptions.valid_stakes(stakes):
		_error(peer, "No such kind of table")
		return
	var cfg: Dictionary = GameOptions.STAKES[stakes]
	if buy_in < int(cfg["min_buy"]) or buy_in > int(cfg["max_buy"]):
		_error(peer, "Buy-in must be between %d and %d" % [int(cfg["min_buy"]), int(cfg["max_buy"])])
		return
	if buy_in > _bankroll(peer):
		_error(peer, "Not enough chips (you have %d)" % _bankroll(peer))
		return

	var room = null
	var best := -1
	for r in rooms.values():
		if r.table.num_seats != seats or r.stakes != stakes:
			continue
		if venue != GameOptions.ANY_VENUE and r.venue != venue:
			continue
		var n: int = _occupied(r)
		if n < seats and n > best:
			best = n
			room = r
	if room == null:
		var v: int = venue if venue != GameOptions.ANY_VENUE else _rng.randi_range(0, GameOptions.VENUE_COUNT - 1)
		room = _open_room(seats, v, stakes)

	var t = room.table
	var free: Array = []
	for i in range(t.num_seats):
		if not t.seats[i].occupied:
			free.append(i)
	var seat: int = free[_rng.randi_range(0, free.size() - 1)]
	if not store.to_table(p["key"], buy_in):
		_error(peer, "Not enough chips (you have %d)" % _bankroll(peer))
		return
	t.sit(seat, peer, p["name"], buy_in)
	p["room"] = room.id
	room.peer_seat[peer] = seat
	room.seat_key[seat] = p["key"]
	room.timeouts[seat] = 0
	net.rpc_joined.rpc_id(peer, room.id, seat)
	_after_change(room)


func _open_room(seats: int, venue: int, stakes: int):
	var cfg: Dictionary = GameOptions.STAKES[stakes]
	var room := Room.new()
	room.id = _next_room_id
	_next_room_id += 1
	room.venue = venue
	room.stakes = stakes
	room.title = "%s  %d-max" % [GameOptions.stakes_label(stakes), seats]
	room.table = PokerTable.new(seats, int(cfg["sb"]), int(cfg["bb"]), int(cfg["min_buy"]), int(cfg["max_buy"]))
	rooms[room.id] = room
	print("table %d opened: %s, venue %d" % [room.id, room.title, venue])
	return room


func _occupied(room) -> int:
	var n := 0
	for s in room.table.seats:
		if s.occupied:
			n += 1
	return n


## A table nobody sits at any more is thrown away.
func _close_if_empty(room) -> void:
	if rooms.has(room.id) and _occupied(room) == 0:
		rooms.erase(room.id)
		print("table %d closed" % room.id)


func on_leave(peer: int) -> void:
	var room = _room_of(peer)
	if room == null:
		_error(peer, "You are not at a table")
		return
	var seat: int = room.peer_seat[peer]
	var cash: int = room.table.stand(seat)
	if cash >= 0:
		# Not in a hand: leave immediately.
		store.cash_out(players[peer]["key"], cash)
		players[peer]["room"] = -1
		room.peer_seat.erase(peer)
		room.seat_key.erase(seat)
		room.timeouts.erase(seat)
		net.rpc_left.rpc_id(peer, _bankroll(peer))
		_send_profile(peer)
		_send_lobby(peer)
	# else: they were in a hand; they are folded and cashed out when it ends.
	_after_change(room)
	_close_if_empty(room)


func on_action(peer: int, action: String, amount: int) -> void:
	var room = _room_of(peer)
	if room == null:
		_error(peer, "You are not at a table")
		return
	var seat: int = room.peer_seat[peer]
	var res: Dictionary = room.table.act(seat, action, amount)
	if not res["ok"]:
		_error(peer, res["error"])
		return
	room.timeouts[seat] = 0
	_after_change(room)


func on_rebuy(peer: int, amount: int) -> void:
	var room = _room_of(peer)
	if room == null:
		_error(peer, "You are not at a table")
		return
	var t = room.table
	var seat: int = room.peer_seat[peer]
	if not t.valid_buy_in(amount):
		_error(peer, "Buy-in must be between %d and %d" % [t.min_buy_in, t.max_buy_in])
		return
	var s = t.seats[seat]
	if not s.occupied or s.stack > 0 or (t.phase != PokerTable.WAITING and s.in_hand):
		_error(peer, "You can only rebuy when you are out of chips")
		return
	if not store.to_table(players[peer]["key"], amount):
		_error(peer, "Not enough chips")
		return
	t.rebuy(seat, amount)
	room.timeouts[seat] = 0
	_after_change(room)


## Sit out: finish the current hand normally, then be skipped until sit-in.
func on_sit_out(peer: int) -> void:
	var room = _room_of(peer)
	if room == null:
		_error(peer, "You are not at a table")
		return
	var seat: int = room.peer_seat[peer]
	room.table.seats[seat].sitting_out = true
	_after_change(room)


func on_sit_in(peer: int) -> void:
	var room = _room_of(peer)
	if room == null:
		_error(peer, "You are not at a table")
		return
	var seat: int = room.peer_seat[peer]
	if room.table.sit_in(seat):
		room.timeouts[seat] = 0
		_after_change(room)
	else:
		_error(peer, "You have no chips: rebuy first")


# ------------------------------------------------------------------ core loop

## Call after ANY change to a table. Handles end-of-hand bookkeeping, turn
## timers, scheduling the next hand, and broadcasting fresh state.
func _after_change(room) -> void:
	var t = room.table
	if t.phase == PokerTable.WAITING:
		room.deadline_ms = 0
		room.acting_seat = -1
		if not t.result.is_empty() and room.reported_hand != t.hand_id:
			room.reported_hand = t.hand_id
			_finish_hand(room)    # also sends state
		else:
			_send_state(room)
		if room.next_hand_ms == 0 and t.can_start():
			var delay: int = NEXT_HAND_DELAY_MS if t.hand_id > 0 else FIRST_HAND_DELAY_MS
			room.next_hand_ms = Time.get_ticks_msec() + delay
	else:
		if t.to_act != room.acting_seat:
			room.acting_seat = t.to_act
			room.deadline_ms = Time.get_ticks_msec() + TURN_SECONDS * 1000
		_send_state(room)


func _finish_hand(room) -> void:
	var t = room.table
	var recipients: Array = room.peer_seat.keys()
	var left_peers: Array = []

	# Players who stood up (or disconnected) during the hand get their chips now.
	# The account is found by seat, so it works even if the connection is gone.
	for c in t.result["cashouts"]:
		var seat: int = c["seat"]
		var peer: int = c["player_id"]
		room.timeouts.erase(seat)
		if room.seat_key.has(seat):
			store.cash_out(room.seat_key[seat], c["amount"])
			room.seat_key.erase(seat)
		if players.has(peer) and room.peer_seat.get(peer, -1) == seat:
			players[peer]["room"] = -1
			room.peer_seat.erase(peer)
			left_peers.append(peer)

	# XP for everyone who was dealt in and is still seated, more for winning a pot.
	var winners := {}
	for p in t.result["pots"]:
		for w in p["winners"]:
			winners[w] = true
	var levelled := {}   # peer -> new level
	for seat in room.seat_key.keys():
		var s = t.seats[seat]
		var key: String = room.seat_key[seat]
		if s.occupied and s.in_hand:
			var new_level: int = store.add_hand(key, winners.has(seat))
			if new_level > 0 and online.has(key):
				levelled[online[key]] = new_level
		# Remember the stack, so a server crash hands it back on the next start.
		store.set_on_table(key, s.stack if s.occupied else 0)
	store.save_if_dirty()

	for peer in left_peers:
		net.rpc_left.rpc_id(peer, _bankroll(peer))
		_send_lobby(peer)
	_send_state(room)
	for peer in recipients:
		if players.has(peer):
			net.rpc_hand_result.rpc_id(peer, t.result)
			_send_profile(peer)
			if levelled.has(peer):
				net.rpc_level_up.rpc_id(peer, levelled[peer])
	_close_if_empty(room)


func _on_turn_timeout(room) -> void:
	var t = room.table
	var seat: int = t.to_act
	if seat < 0:
		room.deadline_ms = 0
		return
	var action := "fold"
	if t.current_bet <= t.seats[seat].bet:
		action = "check"
	var count: int = room.timeouts.get(seat, 0) + 1
	room.timeouts[seat] = count
	if count >= MAX_TIMEOUTS:
		t.seats[seat].sitting_out = true   # takes effect from the next hand
	t.act(seat, action)
	_after_change(room)


# ------------------------------------------------------------------ sending

func _room_of(peer: int):
	if not players.has(peer):
		return null
	var rid: int = players[peer]["room"]
	if rid < 0:
		return null
	return rooms.get(rid)


func _error(peer: int, message: String) -> void:
	if players.has(peer) or multiplayer.get_peers().has(peer):
		net.rpc_error.rpc_id(peer, message)


func _send_lobby(peer: int) -> void:
	if not players.has(peer):
		return
	var playing := 0
	for room in rooms.values():
		playing += _occupied(room)
	net.rpc_lobby.rpc_id(peer, {"online": players.size(), "playing": playing, "tables": rooms.size()})


## Sends every seated player their own view of the table. Other players' hole
## cards are NEVER included; only your own ("hole") is.
func _send_state(room) -> void:
	var t = room.table
	var base: Dictionary = t.public_state()
	base["room_id"] = room.id
	base["title"] = room.title
	base["venue"] = room.venue
	# what each seated player looks like (body, hair, clothes)
	for sv in base["seats"]:
		if room.seat_key.has(sv["i"]):
			var ap: Dictionary = store.appearance(room.seat_key[sv["i"]])
			sv["look"] = ap["look"]
			sv["equipped"] = ap["equipped"]
	var left_ms: int = maxi(0, room.deadline_ms - Time.get_ticks_msec()) if room.deadline_ms > 0 else 0
	base["seconds_left"] = left_ms / 1000.0
	base["turn_seconds"] = TURN_SECONDS
	var nh_ms: int = maxi(0, room.next_hand_ms - Time.get_ticks_msec()) if room.next_hand_ms > 0 else 0
	base["next_hand_seconds"] = nh_ms / 1000.0
	base["min_buy_in"] = t.min_buy_in
	base["max_buy_in"] = t.max_buy_in
	for peer in room.peer_seat.keys():
		if not players.has(peer):
			continue
		var seat: int = room.peer_seat[peer]
		var st: Dictionary = base.duplicate()
		st["you"] = seat
		st["hole"] = t.seats[seat].hole.duplicate()
		st["legal"] = t.legal_actions(seat)
		st["bankroll"] = _bankroll(peer)   # chips NOT on the table
		net.rpc_table_state.rpc_id(peer, st)
