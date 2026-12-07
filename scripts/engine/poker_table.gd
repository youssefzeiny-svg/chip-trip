extends RefCounted
## One No-Limit Texas Hold'em table. Pure logic: no nodes, no networking.
## The server owns one of these per table and is the only thing that mutates it.
##
## Typical use:
##   var t = PokerTable.new(6, 5, 10, 200, 1000)
##   t.sit(0, peer_id, "Alice", 500)
##   t.sit(1, peer_id2, "Bob", 500)
##   t.start_hand()
##   t.act(t.to_act, "raise", 30)     # raise TO 30 total this street
##   ... until t.phase == PokerTable.WAITING, then read t.result

const HandEvaluator = preload("res://scripts/engine/hand_evaluator.gd")

const WAITING := 0   # between hands
const PREFLOP := 1
const FLOP := 2
const TURN := 3
const RIVER := 4


class Seat:
	var occupied := false
	var player_id := 0          # whatever id the server uses (the network peer id)
	var player_name := ""
	var stack := 0              # chips behind
	var hole: Array = []
	var bet := 0                # chips put in on the current street
	var total_in := 0           # chips put in this whole hand (used for side pots)
	var folded := false
	var all_in := false
	var sitting_out := false    # skipped when dealing the next hand
	var has_acted := false      # acted since the last full raise
	var raise_locked := false   # faced only an incomplete all-in raise: may call/fold, not re-raise
	var in_hand := false
	var leaving := false        # will be removed when the hand ends
	var last_action := ""       # for display only: "FOLD", "CHECK", "CALL 20", "RAISE 60", "ALL-IN 500"

	func clear() -> void:
		occupied = false
		player_id = 0
		player_name = ""
		stack = 0
		hole = []
		bet = 0
		total_in = 0
		folded = false
		all_in = false
		sitting_out = false
		has_acted = false
		raise_locked = false
		in_hand = false
		leaving = false
		last_action = ""


var num_seats: int
var small_blind: int
var big_blind: int
var min_buy_in: int
var max_buy_in: int

var seats: Array = []
var rng := RandomNumberGenerator.new()

var phase := WAITING
var button := -1
var board: Array = []
var deck: Array = []
var current_bet := 0     # highest bet on this street
var min_raise := 0       # size of the last full raise (minimum next raise increment)
var to_act := -1
var hand_id := 0
var result: Dictionary = {}   # filled when a hand ends, cleared when the next starts
## Hand names of everyone who reached the last showdown, shown or not. Kept
## off the public result (a mucked hand stays secret); the server uses it
## for each player's own hand history.
var last_hands: Dictionary = {}


func _init(p_num_seats: int = 6, p_small_blind: int = 5, p_big_blind: int = 10,
		p_min_buy_in: int = 100, p_max_buy_in: int = 1000, seed_value: int = -1) -> void:
	num_seats = p_num_seats
	small_blind = p_small_blind
	big_blind = p_big_blind
	min_buy_in = p_min_buy_in
	max_buy_in = p_max_buy_in
	min_raise = big_blind
	for i in range(num_seats):
		seats.append(Seat.new())
	if seed_value >= 0:
		rng.seed = seed_value   # deterministic shuffles for tests
	else:
		rng.randomize()


# ------------------------------------------------------------------ seating

func valid_buy_in(amount: int) -> bool:
	return amount >= min_buy_in and amount <= max_buy_in


func sit(i: int, player_id: int, p_name: String, buy_in: int) -> bool:
	if i < 0 or i >= num_seats:
		return false
	var s: Seat = seats[i]
	if s.occupied:
		return false
	s.clear()
	s.occupied = true
	s.player_id = player_id
	s.player_name = p_name
	s.stack = buy_in
	return true


## Add chips for a busted player (only when out of chips and not in a hand).
func rebuy(i: int, amount: int) -> bool:
	var s: Seat = seats[i]
	if not s.occupied or s.stack > 0:
		return false
	if phase != WAITING and s.in_hand:
		return false
	s.stack = amount
	s.sitting_out = false
	return true


func sit_in(i: int) -> bool:
	var s: Seat = seats[i]
	if not s.occupied or s.stack <= 0:
		return false
	s.sitting_out = false
	return true


## Remove a player. Returns the chips to cash out right now, or -1 if the
## player is in a hand: they are folded and removed when the hand ends (their
## chips then show up in result["cashouts"]).
func stand(i: int) -> int:
	var s: Seat = seats[i]
	if not s.occupied:
		return 0
	if phase != WAITING and s.in_hand:
		s.leaving = true
		if not s.folded:
			if i == to_act:
				act(i, "fold")
			else:
				s.folded = true
				s.has_acted = true
				_check_progress()
		return -1
	var cash: int = s.stack
	s.clear()
	return cash


# ------------------------------------------------------------------ helpers

func _in_hand(s: Seat) -> bool:
	return s.in_hand


func _can_act(s: Seat) -> bool:
	return s.in_hand and not s.folded and not s.all_in


func _needs_action(s: Seat) -> bool:
	return _can_act(s) and ((not s.has_acted) or s.bet < current_bet)


## Seat index of the next seat (clockwise, excluding `start`) matching pred, or -1.
func _next_where(start: int, pred: Callable) -> int:
	for k in range(1, num_seats + 1):
		var i: int = posmod(start + k, num_seats)
		if pred.call(seats[i]):
			return i
	return -1


func _live_seats() -> Array:
	var out: Array = []
	for i in range(num_seats):
		var s: Seat = seats[i]
		if s.in_hand and not s.folded:
			out.append(i)
	return out


func pot_total() -> int:
	var total := 0
	for s in seats:
		total += s.total_in
	return total


func _put(s: Seat, amount: int) -> void:
	s.stack -= amount
	s.bet += amount
	s.total_in += amount
	if s.stack == 0:
		s.all_in = true


func _shuffle() -> void:
	deck = []
	for c in range(52):
		deck.append(c)
	for i in range(51, 0, -1):  # Fisher-Yates
		var j: int = rng.randi_range(0, i)
		var tmp = deck[i]
		deck[i] = deck[j]
		deck[j] = tmp


func _draw() -> int:
	return deck.pop_back()


# ------------------------------------------------------------------ hand flow

func can_start() -> bool:
	if phase != WAITING:
		return false
	var n := 0
	for s in seats:
		if s.occupied and not s.sitting_out and s.stack > 0:
			n += 1
	return n >= 2


func start_hand() -> bool:
	if not can_start():
		return false
	for s in seats:
		s.hole = []
		s.bet = 0
		s.total_in = 0
		s.folded = false
		s.all_in = false
		s.has_acted = false
		s.raise_locked = false
		s.last_action = ""
		s.in_hand = s.occupied and not s.sitting_out and s.stack > 0
	hand_id += 1
	result = {}
	board = []
	_shuffle()

	# Move the dealer button to the next player in the hand.
	var start_idx: int = button if button >= 0 else num_seats - 1
	button = _next_where(start_idx, _in_hand)

	var in_hand_count := 0
	for s in seats:
		if s.in_hand:
			in_hand_count += 1

	# Heads-up: the button posts the small blind and acts first preflop.
	var sb: int
	var bb: int
	if in_hand_count == 2:
		sb = button
		bb = _next_where(sb, _in_hand)
	else:
		sb = _next_where(button, _in_hand)
		bb = _next_where(sb, _in_hand)
	_put(seats[sb], mini(small_blind, seats[sb].stack))
	_put(seats[bb], mini(big_blind, seats[bb].stack))

	current_bet = 0
	for s in seats:
		current_bet = maxi(current_bet, s.bet)
	min_raise = big_blind

	for _round in range(2):
		for s in seats:
			if s.in_hand:
				s.hole.append(_draw())

	phase = PREFLOP
	to_act = _next_where(bb, _needs_action)
	_check_progress()
	return true


func _round_complete() -> bool:
	var actors: Array = []
	for s in seats:
		if _can_act(s):
			actors.append(s)
	if actors.size() == 0:
		return true
	if actors.size() == 1:
		return actors[0].bet >= current_bet   # nobody left to bet against
	for s in actors:
		if _needs_action(s):
			return false
	return true


## Called after every state change: ends the hand, moves to the next street, or
## makes sure `to_act` points at somebody who still has to act.
func _check_progress() -> void:
	if phase == WAITING:
		return
	var live: Array = _live_seats()
	if live.size() == 1:
		_award_uncontested(live[0])
		return
	if _round_complete():
		_end_street()
		return
	if to_act == -1 or not _needs_action(seats[to_act]):
		var start_idx: int = to_act if to_act >= 0 else button
		to_act = _next_where(start_idx, _needs_action)
		if to_act == -1:
			_end_street()


func _end_street() -> void:
	for s in seats:
		s.bet = 0
		s.has_acted = false
		s.raise_locked = false
		s.last_action = ""
	current_bet = 0
	min_raise = big_blind
	while true:
		if phase == RIVER:
			_showdown()
			return
		phase += 1
		_draw()  # burn card
		var n_cards := 3 if phase == FLOP else 1
		for _k in range(n_cards):
			board.append(_draw())
		var actors := 0
		for s in seats:
			if _can_act(s):
				actors += 1
		if actors >= 2:
			to_act = _next_where(button, _needs_action)
			return
		# Everyone left is all-in (or only one player can still bet): run out the board.


## action: "fold" | "check" | "call" | "raise" | "allin"
## amount: for "raise", the TOTAL bet size for this street ("raise to").
## Returns {"ok": true} or {"ok": false, "error": "..."}.
func act(i: int, action: String, amount: int = 0) -> Dictionary:
	if phase == WAITING or i != to_act:
		return {"ok": false, "error": "Not your turn"}
	var s: Seat = seats[i]
	var to_call: int = current_bet - s.bet

	# An all-in that does not exceed the current bet is just a call.
	if action == "allin" and s.bet + s.stack <= current_bet:
		action = "call"

	if action == "fold":
		s.folded = true
		s.has_acted = true
		s.last_action = "FOLD"
	elif action == "check":
		if to_call > 0:
			return {"ok": false, "error": "Cannot check, you must call or fold"}
		s.has_acted = true
		s.last_action = "CHECK"
	elif action == "call":
		if to_call <= 0:
			return {"ok": false, "error": "Nothing to call"}
		_put(s, mini(to_call, s.stack))
		s.has_acted = true
		s.last_action = "CALL %d" % s.bet
	elif action == "raise" or action == "allin":
		if action == "allin":
			amount = s.bet + s.stack
		if s.raise_locked:
			return {"ok": false, "error": "Betting was not re-opened, you can only call or fold"}
		if amount <= current_bet:
			return {"ok": false, "error": "A raise must be higher than the current bet"}
		var needed: int = amount - s.bet
		if needed > s.stack:
			return {"ok": false, "error": "Not enough chips"}
		var size: int = amount - current_bet
		var is_all_in: bool = (needed == s.stack)
		if size < min_raise and not is_all_in:
			return {"ok": false, "error": "Minimum raise is to %d" % (current_bet + min_raise)}
		var opening: bool = (current_bet == 0)
		_put(s, needed)
		current_bet = amount
		if size >= min_raise:
			# Full raise: everybody else gets to act again and may re-raise.
			min_raise = size
			for o in seats:
				if o != s and _can_act(o):
					o.has_acted = false
					o.raise_locked = false
		else:
			# Incomplete all-in raise: players who already acted must respond
			# (call or fold) but may not re-raise.
			for o in seats:
				if o != s and _can_act(o) and o.has_acted:
					o.raise_locked = true
		s.has_acted = true
		if s.stack == 0:
			s.last_action = "ALL-IN %d" % s.bet
		elif opening:
			s.last_action = "BET %d" % s.bet
		else:
			s.last_action = "RAISE %d" % s.bet
	else:
		return {"ok": false, "error": "Unknown action"}

	to_act = _next_where(i, _needs_action)
	_check_progress()
	return {"ok": true}


# ------------------------------------------------------------------ pots & showdown

## Builds the main pot and side pots from each player's total contribution.
## Returns [{"amount": int, "eligible": [seat indexes]}, ...]
func _build_pots() -> Array:
	var contributors: Array = []
	var levels: Array = []
	for s in seats:
		if s.in_hand and s.total_in > 0:
			contributors.append(s)
			if not levels.has(s.total_in):
				levels.append(s.total_in)
	levels.sort()
	var pots: Array = []
	var prev := 0
	for level in levels:
		var amount := 0
		for s in contributors:
			amount += mini(s.total_in, level) - mini(s.total_in, prev)
		var eligible: Array = []
		for i in range(num_seats):
			var s: Seat = seats[i]
			if s.in_hand and not s.folded and s.total_in >= level:
				eligible.append(i)
		if eligible.is_empty():
			if pots.size() > 0:
				pots[pots.size() - 1]["amount"] += amount
		else:
			pots.append({"amount": amount, "eligible": eligible})
		prev = level
	return pots


func _showdown() -> void:
	var scores := {}
	for i in _live_seats():
		scores[i] = HandEvaluator.best_score(seats[i].hole + board)

	var btn: int = button
	var n: int = num_seats
	var pots_out: Array = []
	for p in _build_pots():
		var best := -1
		for i in p["eligible"]:
			best = maxi(best, scores[i])
		var winners: Array = []
		for i in p["eligible"]:
			if scores[i] == best:
				winners.append(i)
		# The odd chip(s) go to the winner(s) closest to the left of the button.
		winners.sort_custom(func(a, b): return posmod(a - btn - 1, n) < posmod(b - btn - 1, n))
		var count: int = winners.size()
		var share: int = floori(p["amount"] / float(count))
		var remainder: int = p["amount"] - share * count
		for k in range(count):
			var bonus := 1 if k < remainder else 0
			seats[winners[k]].stack += share + bonus
		pots_out.append({
			"amount": p["amount"],
			"winners": winners,
			"hand": HandEvaluator.category_name(best),
		})

	# Who has to show: when anyone is all-in, every hand is turned face up
	# (nobody can act any more). Otherwise the winners show and the losers
	# muck; anyone may still choose to show afterwards (show_cards).
	var all_in := false
	for i in scores.keys():
		if seats[i].all_in:
			all_in = true
	var winners_all := {}
	for p in pots_out:
		for w in p["winners"]:
			winners_all[w] = true
	var reveal := {}
	var hands := {}
	last_hands = {}
	for i in scores.keys():
		last_hands[i] = HandEvaluator.category_name(scores[i])
		if all_in or winners_all.has(i):
			reveal[i] = seats[i].hole.duplicate()
			hands[i] = last_hands[i]
	_finish({
		"uncontested": false,
		"all_in": all_in,
		"pots": pots_out,
		"reveal": reveal,
		"hands": hands,
		"board": board.duplicate(),
	})


func _award_uncontested(i: int) -> void:
	var total: int = pot_total()
	seats[i].stack += total
	last_hands = {}
	_finish({
		"uncontested": true,
		"all_in": false,
		"pots": [{"amount": total, "winners": [i], "hand": ""}],
		"reveal": {},
		"hands": {},
		"board": board.duplicate(),
	})


func _finish(res: Dictionary) -> void:
	# everyone dealt in whose cards are still hidden may show them now
	var can_show: Array = []
	for i in range(num_seats):
		var s: Seat = seats[i]
		if s.occupied and s.in_hand and s.hole.size() == 2 and not s.leaving and not res["reveal"].has(i):
			can_show.append(i)
	res["can_show"] = can_show
	res["shown"] = {}
	var cashouts: Array = []
	for i in range(num_seats):
		var s: Seat = seats[i]
		if not s.occupied:
			continue
		if s.leaving:
			cashouts.append({"player_id": s.player_id, "seat": i, "amount": s.stack})
			s.clear()
		elif s.stack == 0:
			s.sitting_out = true   # busted: must rebuy
	res["cashouts"] = cashouts
	result = res
	phase = WAITING
	to_act = -1
	current_bet = 0


## After a hand: a player turns over one or both of their hidden cards.
## which = [0], [1] or [0, 1]. {"ok": true, "cards": {0: card, 1: card}}
## with every card of theirs now face up (earlier ones too).
func show_cards(i: int, which: Array) -> Dictionary:
	if phase != WAITING or result.is_empty():
		return {"ok": false, "error": "The hand is not over"}
	if not (result.get("can_show", []) as Array).has(i) or seats[i].hole.size() != 2:
		return {"ok": false, "error": "You have no cards to show"}
	var shown: Dictionary = result["shown"].get(i, {})
	for k in which:
		var idx: int = int(k)
		if idx == 0 or idx == 1:
			shown[idx] = seats[i].hole[idx]
	if shown.is_empty():
		return {"ok": false, "error": "Pick a card to show"}
	result["shown"][i] = shown
	return {"ok": true, "cards": shown.duplicate()}


# ------------------------------------------------------------------ views for the network layer

## Everything every player at the table may see (no hole cards).
func public_state() -> Dictionary:
	var seat_list: Array = []
	for i in range(num_seats):
		var s: Seat = seats[i]
		seat_list.append({
			"i": i,
			"occupied": s.occupied,
			"name": s.player_name,
			"stack": s.stack,
			"bet": s.bet,
			"folded": s.folded,
			"all_in": s.all_in,
			"sitting_out": s.sitting_out,
			"in_hand": s.in_hand,
			"has_cards": s.in_hand and not s.folded and s.hole.size() == 2,
			"last_action": s.last_action,
		})
	return {
		"phase": phase,
		"hand_id": hand_id,
		"board": board.duplicate(),
		"pot": pot_total() if phase != WAITING else 0,   # no pot between hands
		"current_bet": current_bet,
		"min_raise_to": current_bet + min_raise,
		"to_act": to_act,
		"button": button,
		"small_blind": small_blind,
		"big_blind": big_blind,
		"seats": seat_list,
	}


## What the player in seat i may do right now ({} if it is not their turn).
func legal_actions(i: int) -> Dictionary:
	if phase == WAITING or i != to_act:
		return {}
	var s: Seat = seats[i]
	var to_call: int = current_bet - s.bet
	var max_to: int = s.bet + s.stack
	return {
		"fold": true,
		"check": to_call <= 0,
		"call": mini(to_call, s.stack) if to_call > 0 else 0,
		"can_raise": (not s.raise_locked) and max_to > current_bet,
		"min_raise_to": mini(current_bet + min_raise, max_to),
		"max_raise_to": max_to,
	}
