extends Node
## Offline test harness: runs the REAL poker engine locally so you can try the 3D
## table without a server. It follows the same rules as the real server:
##   - chips are finite: you start with a 5,000 wallet and sit down with 1,000
##   - a 20 second turn clock (auto check/fold, sat out after 2 timeouts)
##   - when you lose your chips you must rebuy from your wallet
## The other five seats are crude bots that only exist to make the table move.

const PokerTable = preload("res://scripts/engine/poker_table.gd")

const YOU := 2
const START_WALLET := 5000
const BUY_IN := 1000
const TURN_SECONDS := 20
const FIRST_HAND_MS := 1500
const NEXT_HAND_MS := 6500
const ALL_IN_NEXT_HAND_MS := 16500
const MAX_TIMEOUTS := 2
const BOT_POOL := ["Mia", "Jon", "Ravi", "Lena", "Omar", "Zoe", "Kai", "Nina", "Theo", "Sam", "Ines", "Leo"]

var view = null
var table = null
var wallet := START_WALLET             # your chips that are NOT on the table
var _bot_wallets: Dictionary = {}      # seat -> chips the bot owns off the table
var _rng := RandomNumberGenerator.new()
var _acting := -1
var _deadline_ms := 0
var _think_until_ms := 0
var _next_hand_ms := 0
var _reported_hand := 0
var _timeouts := 0


func _ready() -> void:
	_rng.randomize()
	table = PokerTable.new(6, 5, 10, 200, 2000)
	var pool: Array = BOT_POOL.duplicate()
	pool.shuffle()
	for i in range(6):
		if i == YOU:
			table.sit(i, i, "You", BUY_IN)
			wallet -= BUY_IN
		else:
			table.sit(i, i, str(pool.pop_back()), BUY_IN)
			_bot_wallets[i] = _rng.randi_range(2000, 7000)
	view.action_requested.connect(_on_action)
	view.rebuy_requested.connect(_on_rebuy)
	view.sit_in_requested.connect(_on_sit_in)
	view.reload_requested.connect(_on_reload)
	view.leave_requested.connect(func(): get_tree().quit())
	# nobody else is real here: your chat and emotes just show at the table
	view.chat_requested.connect(func(t: String): view.show_chat(YOU, "You", t))
	view.emote_requested.connect(func(i: int): view.show_emote(YOU, i))
	view.gesture_requested.connect(func(i: int, target: int): view.show_gesture(YOU, i, target))
	view.show_cards_requested.connect(func(which: int):
		var pick: Array = []
		if which & 1: pick.append(0)
		if which & 2: pick.append(1)
		var res: Dictionary = table.show_cards(YOU, pick)
		if res["ok"]:
			view.show_cards(YOU, res["cards"]))
	_next_hand_ms = Time.get_ticks_msec() + FIRST_HAND_MS
	_push()


func _process(_delta: float) -> void:
	var now: int = Time.get_ticks_msec()
	if table.phase == PokerTable.WAITING:
		if _next_hand_ms == 0 and table.can_start():
			_next_hand_ms = now + FIRST_HAND_MS      # e.g. right after you rebought
			_push()
		elif _next_hand_ms > 0 and now >= _next_hand_ms:
			_next_hand_ms = 0
			_service_bots()
			if table.start_hand():
				_after_change()
		return

	if table.to_act != _acting:
		_acting = table.to_act
		_deadline_ms = now + TURN_SECONDS * 1000
		_think_until_ms = now + _rng.randi_range(1300, 3600)
		_push()
	if _acting == YOU:
		if now >= _deadline_ms:
			_timeout()
	elif now >= _think_until_ms:
		_bot_act(_acting)
		_after_change()


# ---------------------------------------------------------------- your actions

func _on_action(action: String, amount: int) -> void:
	if table.phase == PokerTable.WAITING or table.to_act != YOU:
		return
	var res: Dictionary = table.act(YOU, action, amount)
	if not res["ok"]:
		view.show_message("! " + str(res["error"]))
		return
	_timeouts = 0
	_after_change()


func _timeout() -> void:
	var action := "fold"
	if table.current_bet <= table.seats[YOU].bet:
		action = "check"
	_timeouts += 1
	if _timeouts >= MAX_TIMEOUTS:
		table.seats[YOU].sitting_out = true      # takes effect from the next hand
	table.act(YOU, action)
	view.show_message("Out of time: auto-%s" % action)
	_after_change()


func _on_rebuy(amount: int) -> void:
	var s = table.seats[YOU]
	if s.stack > 0 or s.in_hand and table.phase != PokerTable.WAITING:
		return
	if amount < table.min_buy_in or amount > table.max_buy_in:
		view.show_message("! Buy-in must be between %d and %d" % [table.min_buy_in, table.max_buy_in])
		return
	if amount > wallet:
		view.show_message("! Not enough chips in your wallet")
		return
	if table.rebuy(YOU, amount):
		wallet -= amount
		_timeouts = 0
		_after_change()


func _on_sit_in() -> void:
	if table.sit_in(YOU):
		_timeouts = 0
		_after_change()


## Demo only: with no accounts yet, this stands in for "come back tomorrow".
func _on_reload() -> void:
	if wallet < table.min_buy_in:
		wallet = START_WALLET
		_after_change()


# ---------------------------------------------------------------- bookkeeping

func _after_change() -> void:
	var now: int = Time.get_ticks_msec()
	if table.phase == PokerTable.WAITING:
		_deadline_ms = 0
		_acting = -1
		if not table.result.is_empty() and _reported_hand != table.hand_id:
			_reported_hand = table.hand_id
			# time to watch the pot raked in (longer when an all-in board runs out)
			_next_hand_ms = now + (ALL_IN_NEXT_HAND_MS if bool(table.result.get("all_in", false)) else NEXT_HAND_MS)
			_push()
			view.show_result(table.result)
			return
	elif table.to_act != _acting:
		_acting = table.to_act
		_deadline_ms = now + TURN_SECONDS * 1000
		_think_until_ms = now + _rng.randi_range(1300, 3600)
	_push()


## Bots that went broke rebuy from their own wallet, or leave and are replaced.
func _service_bots() -> void:
	for i in range(6):
		if i == YOU:
			continue
		var s = table.seats[i]
		if s.occupied and s.stack > 0:
			continue
		var w: int = int(_bot_wallets.get(i, 0))
		if s.occupied and w >= table.min_buy_in:
			var amt: int = mini(w, _rng.randi_range(5, 15) * 100)
			table.rebuy(i, amt)
			_bot_wallets[i] = w - amt
		else:
			if s.occupied:
				table.stand(i)
			var taken: Array = []
			for k in range(6):
				if table.seats[k].occupied:
					taken.append(table.seats[k].player_name)
			var free: Array = []
			for n in BOT_POOL:
				if not taken.has(n):
					free.append(n)
			var fresh: int = _rng.randi_range(3000, 7000)
			table.sit(i, i, str(free[_rng.randi() % free.size()]), BUY_IN)
			_bot_wallets[i] = fresh - BUY_IN


func _bot_act(seat: int) -> void:
	var s = table.seats[seat]
	var to_call: int = table.current_bet - s.bet
	var roll: float = _rng.randf()
	var res: Dictionary
	if to_call <= 0:
		if roll < 0.78:
			res = table.act(seat, "check")
		else:
			var target: int = mini(table.current_bet + table.min_raise * _rng.randi_range(1, 3), s.bet + s.stack)
			res = table.act(seat, "raise", target)
	else:
		# folds more often when the price is big compared to their stack
		var price: float = float(to_call) / float(maxi(s.stack, 1))
		var fold_chance: float = 0.15 + price * 0.8
		if roll < fold_chance:
			res = table.act(seat, "fold")
		elif roll < fold_chance + 0.70 * (1.0 - fold_chance):
			res = table.act(seat, "call")
		else:
			var target2: int = mini(table.current_bet + table.min_raise * 2, s.bet + s.stack)
			res = table.act(seat, "raise", target2)
	if not res["ok"]:
		# whatever we tried was illegal: fall back to the safest legal move
		if to_call <= 0:
			table.act(seat, "check")
		else:
			table.act(seat, "call")


func _push() -> void:
	var now: int = Time.get_ticks_msec()
	var st: Dictionary = table.public_state()
	st["you"] = YOU
	st["hole"] = table.seats[YOU].hole.duplicate()
	st["legal"] = table.legal_actions(YOU)
	st["seconds_left"] = maxf(0.0, float(_deadline_ms - now) / 1000.0) if _deadline_ms > 0 else 0.0
	st["turn_seconds"] = TURN_SECONDS
	st["next_hand_seconds"] = maxf(0.0, float(_next_hand_ms - now) / 1000.0) if _next_hand_ms > 0 else 0.0
	st["bankroll"] = wallet
	st["min_buy_in"] = table.min_buy_in
	st["max_buy_in"] = table.max_buy_in
	st["title"] = "Demo table"
	view.apply_state(st)
