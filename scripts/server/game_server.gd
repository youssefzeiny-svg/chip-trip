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
## Time between hands: the pot is pushed and raked in, losers may show cards.
const NEXT_HAND_DELAY_MS := 6500
## After an all-in showdown: cards face up, the board run out a card at a time.
const ALL_IN_HAND_DELAY_MS := 16500
const SAVE_EVERY_MS := 1000      # how often changed accounts are written to disk
const MAX_AUTH_FAILURES := 8     # failed logins on one connection before it is dropped
const IDLE_HANDS := 2           # hands in a row with no input before a player is sat out

class Room:
	var id := 0
	var title := ""
	var venue := 0                # which map everyone at this table sees
	var stakes := 0               # index into GameOptions.STAKES
	var table = null              # PokerTable
	var peer_seat := {}           # peer id -> seat index
	var seat_key := {}            # seat index -> account key (survives a disconnect mid-hand)
	var timeouts := {}            # seat index -> consecutive timeouts (kept for old callers)
	var away := {}                # seat index -> true while that player is disconnected
	var out_since := {}           # seat index -> ms when they started sitting out
	var idle_hands := {}          # seat index -> hands in a row with no input
	var acted := {}               # seat index -> true if they acted themselves this hand
	var timed_out := {}           # seat index -> true if the clock acted for them this hand
	var deadline_ms := 0          # when the current player's turn expires (0 = none)
	var next_hand_ms := 0         # when the next hand starts (0 = nothing scheduled)
	var acting_seat := -1
	var reported_hand := 0        # last hand_id whose result was sent
	var private := false          # only joinable with its invite code
	var code := ""
	var chat_at := {}             # peer -> ms of their last chat message / emote
	var start_stack := {}         # seat -> chips they had when this hand was dealt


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
## Seconds a player may sit out (by choice, disconnected, or out of chips)
## before they are removed from the table. --sitout=SECONDS changes it.
var sitout_seconds := 600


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
				room.start_stack.clear()
				for si in range(room.table.num_seats):
					var ss = room.table.seats[si]
					if ss.in_hand:
						room.start_stack[si] = ss.stack + ss.total_in     # before the blinds
				_after_change(room)
		elif room.deadline_ms > 0 and now >= room.deadline_ms:
			_on_turn_timeout(room)
	# sitting out too long: removed from the table (checked a few times a second)
	if Engine.get_process_frames() % 15 == 0:
		for room in rooms.values().duplicate():
			_sync_sitout(room)
			for seat in room.out_since.keys().duplicate():
				if now - int(room.out_since[seat]) >= sitout_seconds * 1000:
					var st = room.table.seats[seat]
					if not (st.in_hand and room.table.phase != PokerTable.WAITING):
						_kick(room, seat)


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
func _drop_player(peer: int, keep_seat: bool = true) -> void:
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
		if keep_seat:
			# Lost connection: the seat and chips wait. They are sat out (and
			# folded / checked when their turn comes) until they log back in,
			# or removed after the sit-out time like anyone else.
			room.away[seat] = true
			room.table.seats[seat].sitting_out = true
			print("seat %d at table %d kept for %s (disconnected)" % [seat, room.id, key])
			_after_change(room)
		else:
			var cash: int = room.table.stand(seat)   # folds them if they are in a hand
			if cash >= 0:
				store.cash_out(key, cash)
				_forget_seat(room, seat)
			_after_change(room)
			_close_if_empty(room)
	store.save_if_dirty()


## Back to your seat after a disconnect (called when the account logs in).
func _rejoin(peer: int, key: String) -> bool:
	for room in rooms.values():
		for seat in room.seat_key.keys():
			if room.seat_key[seat] != key or room.peer_seat.values().has(seat):
				continue
			var st = room.table.seats[seat]
			if not st.occupied:
				continue
			st.player_id = peer
			room.peer_seat[peer] = seat
			room.away.erase(seat)
			room.idle_hands[seat] = 0
			players[peer]["room"] = room.id
			if st.stack > 0:
				st.sitting_out = false     # deal them back in from the next hand
			print("%s is back in seat %d at table %d" % [key, seat, room.id])
			net.rpc_joined.rpc_id(peer, room.id, seat)
			_after_change(room)
			return true
	return false


## Remove a player who sat out too long; their stack goes back to their wallet.
func _kick(room, seat: int) -> void:
	var key: String = str(room.seat_key.get(seat, ""))
	var peer := 0
	for p in room.peer_seat.keys():
		if room.peer_seat[p] == seat:
			peer = p
	var cash: int = room.table.stand(seat)
	if cash < 0:
		return            # in a hand after all: try again later
	if key != "":
		store.cash_out(key, cash)
	_forget_seat(room, seat)
	print("seat %d at table %d removed after sitting out (%s)" % [seat, room.id, key])
	if peer != 0 and players.has(peer):
		room.peer_seat.erase(peer)
		players[peer]["room"] = -1
		net.rpc_left.rpc_id(peer, _bankroll(peer))
		net.rpc_error.rpc_id(peer, "You sat out for %d minutes, so you were taken off the table. Your chips are back in your wallet." % int(sitout_seconds / 60.0))
		_send_profile(peer)
		_send_lobby(peer)
	store.save_if_dirty()
	_after_change(room)
	_close_if_empty(room)


func _forget_seat(room, seat: int) -> void:
	for d in [room.seat_key, room.timeouts, room.away, room.out_since, room.idle_hands, room.acted, room.timed_out]:
		d.erase(seat)


## Keep the sit-out clocks in step with who is actually sitting out.
func _sync_sitout(room) -> void:
	var now: int = Time.get_ticks_msec()
	for i in range(room.table.num_seats):
		var st = room.table.seats[i]
		if st.occupied and st.sitting_out:
			if not room.out_since.has(i):
				room.out_since[i] = now
		else:
			room.out_since.erase(i)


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
	_rejoin(peer, key)     # still had a seat (lost connection): straight back to it


func on_logout(peer: int, token: String) -> void:
	if not players.has(peer):
		return
	var key: String = players[peer]["key"]
	if token != "":
		store.revoke_token(key, token)
	_drop_player(peer, false)


func on_request_stats(peer: int) -> void:
	if not players.has(peer):
		return
	net.rpc_stats.rpc_id(peer, store.stats(players[peer]["key"]))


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


## The player sat down for a story match (played on their own device).
func on_story_start(peer: int, level: int) -> void:
	if not players.has(peer):
		return
	store.story_start(players[peer]["key"], level, _now())
	store.save_if_dirty()


## The player finished a story match. A first win pays out chips and items.
func on_story_result(peer: int, level: int, won: bool) -> void:
	if not players.has(peer):
		return
	var res: Dictionary = store.story_result(players[peer]["key"], level, won, _now())
	store.save_if_dirty()
	if not res["ok"]:
		_error(peer, res["error"])
	_send_profile(peer)             # also undoes the client's guess if it was refused


## Volume and graphics settings, saved with the account.
func on_save_settings(peer: int, settings: Dictionary) -> void:
	if not players.has(peer):
		return
	store.save_settings(players[peer]["key"], settings)
	store.save_if_dirty()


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
		if r.private:
			continue            # private tables are only reached with their code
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

	_seat_player(peer, room, buy_in)


## Sit a logged-in player at a free seat of this room with this buy-in.
func _seat_player(peer: int, room, buy_in: int) -> bool:
	var p: Dictionary = players[peer]
	var t = room.table
	var free: Array = []
	for i in range(t.num_seats):
		if not t.seats[i].occupied:
			free.append(i)
	if free.is_empty():
		_error(peer, "That table is full")
		return false
	var seat: int = free[_rng.randi_range(0, free.size() - 1)]
	if not store.to_table(p["key"], buy_in):
		_error(peer, "Not enough chips (you have %d)" % _bankroll(peer))
		return false
	t.sit(seat, peer, p["name"], buy_in)
	p["room"] = room.id
	room.peer_seat[peer] = seat
	room.seat_key[seat] = p["key"]
	room.timeouts[seat] = 0
	net.rpc_joined.rpc_id(peer, room.id, seat)
	_after_change(room)
	return true


# ------------------------------------------------------------------ private tables

func on_create_private(peer: int, seats: int, venue: int, stakes: int, buy_in: int) -> void:
	if not players.has(peer):
		_error(peer, "Log in first")
		return
	if players[peer]["room"] != -1:
		_error(peer, "You are already seated at a table")
		return
	if not GameOptions.valid_size(seats) or not GameOptions.valid_venue(venue) or not GameOptions.valid_stakes(stakes):
		_error(peer, "No such kind of table")
		return
	var cfg: Dictionary = GameOptions.STAKES[stakes]
	if buy_in < int(cfg["min_buy"]) or buy_in > int(cfg["max_buy"]) or buy_in > _bankroll(peer):
		_error(peer, "Buy-in must be between %d and %d, and no more than you have" % [int(cfg["min_buy"]), int(cfg["max_buy"])])
		return
	var v: int = venue if venue != GameOptions.ANY_VENUE else _rng.randi_range(0, GameOptions.VENUE_COUNT - 1)
	var room = _open_room(seats, v, stakes)
	room.private = true
	room.code = _new_code()
	room.title += "  ·  private"
	print("private table %d, code %s" % [room.id, room.code])
	if not _seat_player(peer, room, buy_in):
		rooms.erase(room.id)


func on_join_code(peer: int, code: String, buy_in: int) -> void:
	if not players.has(peer):
		_error(peer, "Log in first")
		return
	if players[peer]["room"] != -1:
		_error(peer, "You are already seated at a table")
		return
	var want: String = code.strip_edges().to_upper().replace(" ", "")
	var room = null
	for r in rooms.values():
		if r.private and r.code == want:
			room = r
	if room == null:
		_error(peer, "No table with code %s. Check the code, or the table may have closed." % want)
		return
	var t = room.table
	if buy_in <= 0:
		buy_in = clampi(int(t.max_buy_in / 2.0), t.min_buy_in, t.max_buy_in)
		buy_in = mini(buy_in, _bankroll(peer))
	if buy_in < t.min_buy_in:
		_error(peer, "This table needs at least %d chips to sit" % t.min_buy_in)
		return
	if not t.valid_buy_in(buy_in):
		_error(peer, "Buy-in must be between %d and %d" % [t.min_buy_in, t.max_buy_in])
		return
	_seat_player(peer, room, buy_in)


func _new_code() -> String:
	while true:
		var c := ""
		for _i in range(GameOptions.CODE_LENGTH):
			c += GameOptions.CODE_LETTERS[_rng.randi_range(0, GameOptions.CODE_LETTERS.length() - 1)]
		var taken := false
		for r in rooms.values():
			if r.code == c:
				taken = true
		if not taken:
			return c
	return ""


# ------------------------------------------------------------------ chat & emotes

## Rate limit: one message or emote per second per player.
func _may_talk(peer: int, room) -> bool:
	var now: int = Time.get_ticks_msec()
	if now - int(room.chat_at.get(peer, -100000)) < 1000:
		return false
	room.chat_at[peer] = now
	return true


func on_chat(peer: int, text: String) -> void:
	var room = _room_of(peer)
	if room == null or not _may_talk(peer, room):
		return
	var clean: String = text.replace("\n", " ").replace("\r", " ").replace("\t", " ").strip_edges()
	clean = clean.left(GameOptions.CHAT_MAX)
	if clean == "":
		return
	var seat: int = room.peer_seat[peer]
	for p in room.peer_seat.keys():
		net.rpc_chat_msg.rpc_id(p, seat, players[peer]["name"], clean)


func on_emote(peer: int, index: int) -> void:
	var room = _room_of(peer)
	if room == null or index < 0 or index >= GameOptions.EMOTES.size() or not _may_talk(peer, room):
		return
	var seat: int = room.peer_seat[peer]
	for p in room.peer_seat.keys():
		net.rpc_emote_msg.rpc_id(p, seat, index)


## A body emote (wave, clap, staredown ...). Everyone at the table sees it at
## the same moment. Shares the chat speed limit, so nobody can spam it.
func on_gesture(peer: int, index: int, target: int) -> void:
	var room = _room_of(peer)
	if room == null or index < 0 or index >= GameOptions.GESTURES.size():
		return
	var seat: int = room.peer_seat[peer]
	if target < -1 or target >= room.table.seats.size() or target == seat:
		target = -1
	if str(GameOptions.GESTURES[index][0]) == "staredown" and target < 0:
		return
	if not _may_talk(peer, room):
		return
	for p in room.peer_seat.keys():
		net.rpc_gesture_msg.rpc_id(p, seat, index, target)


## After a hand: a player turns over one or both of their mucked cards
## (which: 1 = first, 2 = second, 3 = both). Everyone at the table sees them.
func on_show_cards(peer: int, which: int) -> void:
	var room = _room_of(peer)
	if room == null or which < 1 or which > 3:
		return
	var seat: int = room.peer_seat[peer]
	var pick: Array = []
	if which & 1:
		pick.append(0)
	if which & 2:
		pick.append(1)
	var res: Dictionary = room.table.show_cards(seat, pick)
	if not res["ok"]:
		_error(peer, res["error"])
		return
	for p in room.peer_seat.keys():
		net.rpc_cards_shown.rpc_id(p, seat, res["cards"])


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
		_forget_seat(room, seat)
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
	room.acted[seat] = true
	room.idle_hands[seat] = 0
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
		room.idle_hands[seat] = 0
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
			if bool(t.result.get("all_in", false)):
				delay = ALL_IN_HAND_DELAY_MS     # the board is run out slowly, players stand up
			room.next_hand_ms = Time.get_ticks_msec() + delay
	else:
		# a disconnected player's turn: check if free, otherwise fold, at once
		if room.away.has(t.to_act):
			var s_away = t.seats[t.to_act]
			t.act(t.to_act, "check" if t.current_bet <= s_away.bet else "fold")
			_after_change(room)
			return
		if t.to_act != room.acting_seat:
			room.acting_seat = t.to_act
			room.deadline_ms = Time.get_ticks_msec() + TURN_SECONDS * 1000
		_send_state(room)


func _finish_hand(room) -> void:
	var t = room.table
	var recipients: Array = room.peer_seat.keys()
	var left_peers: Array = []

	# No input for IDLE_HANDS hands in a row (the clock acted for them, they
	# never did): sit them out, which starts their sit-out timer.
	for seat in room.seat_key.keys():
		var sst = t.seats[seat]
		if not sst.occupied or not sst.in_hand or room.away.has(seat):
			continue
		if room.timed_out.get(seat, false) and not room.acted.get(seat, false):
			room.idle_hands[seat] = int(room.idle_hands.get(seat, 0)) + 1
			if int(room.idle_hands[seat]) >= IDLE_HANDS:
				sst.sitting_out = true
				room.idle_hands[seat] = 0
		elif room.acted.get(seat, false):
			room.idle_hands[seat] = 0
	room.acted.clear()
	room.timed_out.clear()

	# Each player's own record of this hand (Stats screen: recent hands).
	var res: Dictionary = t.result
	var won_by := {}
	for pot in res["pots"]:
		var ws: Array = pot["winners"]
		for w in ws:
			won_by[w] = int(won_by.get(w, 0)) + int(int(pot["amount"]) / ws.size())
	var cashed := {}
	for c in res["cashouts"]:
		cashed[int(c["seat"])] = int(c["amount"])
	for seat in room.start_stack.keys():
		if not room.seat_key.has(seat):
			continue
		var hs = t.seats[seat]
		var after: int = cashed.get(seat, hs.stack)
		var hand_name: String = str(t.last_hands.get(seat, ""))
		var how := "showdown" if hand_name != "" else ""
		if won_by.has(seat) and bool(res["uncontested"]):
			how = "everyone folded"
		elif hs.folded:
			how = "folded"
		store.record_hand(room.seat_key[seat], {
			"time": _now(), "table": room.title, "hole": hs.hole.duplicate(),
			"board": (res["board"] as Array).duplicate() if not hs.folded else [],
			"net": after - int(room.start_stack[seat]), "won": int(won_by.get(seat, 0)),
			"hand": hand_name, "how": how,
		})
	room.start_stack.clear()

	# Players who stood up (or disconnected) during the hand get their chips now.
	# The account is found by seat, so it works even if the connection is gone.
	for c in t.result["cashouts"]:
		var seat: int = c["seat"]
		var peer: int = c["player_id"]
		if room.seat_key.has(seat):
			store.cash_out(room.seat_key[seat], c["amount"])
		_forget_seat(room, seat)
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
	room.timeouts[seat] = room.timeouts.get(seat, 0) + 1
	room.timed_out[seat] = true      # counted at the end of the hand (IDLE_HANDS)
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
	base["code"] = room.code if room.private else ""
	_sync_sitout(room)
	var now_ms: int = Time.get_ticks_msec()
	for sv in base["seats"]:
		var i: int = sv["i"]
		sv["away"] = room.away.has(i)
		if room.out_since.has(i):
			sv["sitout_left"] = maxf(0.0, sitout_seconds - (now_ms - int(room.out_since[i])) / 1000.0)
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
