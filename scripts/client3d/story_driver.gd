extends Node
## Story mode: one heads-up match against a computer opponent, played on this
## device with the real poker engine (no server, no account chips).
## Both players start with Story.START_STACK; the blinds go up every
## Story.BLIND_EVERY hands; whoever has all the chips wins.
##
## Set view, level, player_name, player_look, player_equipped, then add it.
## Emits finished(won) when the match is over (or you walk away: won = false).

signal finished(won: bool)

const PokerTable = preload("res://scripts/engine/poker_table.gd")
const PokerBot = preload("res://scripts/engine/poker_bot.gd")
const Story = preload("res://scripts/shared/story.gd")
const GameOptions = preload("res://scripts/shared/game_options.gd")

const YOU := 0
const BOT := 1
const TURN_SECONDS := 30
const FIRST_HAND_MS := 3500
const NEXT_HAND_MS := 6500
const ALL_IN_NEXT_HAND_MS := 16500
const THINK_BUDGET_USEC := 3000     # bot thinking per frame, so the game never stutters

var view = null
var level := 0
var player_name := "You"
var player_look: Dictionary = {}
var player_equipped: Dictionary = {}

var table = null
var bot = null
var _info: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _acting := -1
var _deadline_ms := 0
var _think_until_ms := 0
var _thought := false
var _next_hand_ms := 0
var _reported_hand := 0
var _bot_bet_street := -1           # street the bot last bet or raised on
var _over := false


func _ready() -> void:
	_rng.randomize()
	_info = Story.LEVELS[level]
	bot = PokerBot.new(int(_info["difficulty"]))
	var b: Array = Story.blinds_for(1)
	table = PokerTable.new(2, b[0], b[1], 0, 100000000)
	table.sit(YOU, YOU, player_name, Story.START_STACK)
	table.sit(BOT, BOT, str(_info["name"]), Story.START_STACK)
	_next_hand_ms = Time.get_ticks_msec() + FIRST_HAND_MS
	_push()
	# the opponent sizes you up before the first hand
	get_tree().create_timer(1.2).timeout.connect(func():
		if _over or not is_instance_valid(view):
			return
		_say("intro")
		var g: String = str(_info["gestures"].get("intro", ""))
		if g != "":
			_gesture(g))


# ---------------------------------------------------------------- hooks from the view (wired by the owner)

func on_action(action: String, amount: int) -> void:
	if _over or table.phase == PokerTable.WAITING or table.to_act != YOU:
		return
	var street: int = table.phase
	var to_call: int = table.current_bet - table.seats[YOU].bet
	var facing: bool = to_call > 0 and _bot_bet_street == street
	var frac: float = float(to_call) / float(maxi(table.pot_total() - to_call, 1))
	var res: Dictionary = table.act(YOU, action, amount)
	if not res["ok"]:
		view.show_message("! " + str(res["error"]))
		return
	bot.observe(action, street, facing, frac)
	_after_change()


func on_leave() -> void:
	if _over:
		return
	_end(false)


func on_chat(text: String) -> void:
	view.show_chat(YOU, player_name, text)


func on_emote(index: int) -> void:
	view.show_emote(YOU, index)


func on_gesture(index: int, target: int) -> void:
	view.show_gesture(YOU, index, target)


## After a hand: you turn over one or both of your hidden cards.
func on_show_cards(which: int) -> void:
	var pick: Array = []
	if which & 1:
		pick.append(0)
	if which & 2:
		pick.append(1)
	var res: Dictionary = table.show_cards(YOU, pick)
	if res["ok"]:
		view.show_cards(YOU, res["cards"])


# ---------------------------------------------------------------- the match

func _process(_delta: float) -> void:
	if _over:
		return
	var now: int = Time.get_ticks_msec()
	if table.phase == PokerTable.WAITING:
		if _next_hand_ms > 0 and now >= _next_hand_ms:
			_next_hand_ms = 0
			_start_hand()
		return
	if table.to_act != _acting:
		_turn_starts(now)
	if _acting == YOU:
		if now >= _deadline_ms:
			_timeout()
	elif _acting == BOT:
		if not _thought:
			_thought = bot.think(THINK_BUDGET_USEC)
		elif now >= _think_until_ms:
			_bot_acts()


func _start_hand() -> void:
	var b: Array = Story.blinds_for(table.hand_id + 1)
	if b[1] != table.big_blind and table.hand_id > 0:
		view.show_message("Blinds up: %d / %d" % [b[0], b[1]])
	table.small_blind = b[0]
	table.big_blind = b[1]
	_bot_bet_street = -1
	if table.start_hand():
		bot.new_hand()
		_after_change()


func _turn_starts(now: int) -> void:
	_acting = table.to_act
	_deadline_ms = now + TURN_SECONDS * 1000
	if _acting == BOT:
		_thought = false
		bot.start_thinking(PokerBot.context(table, BOT))
		var t: Array = _info["think"]
		var secs: float = _rng.randf_range(float(t[0]), float(t[1]))
		# a big decision (lots of chips to call) takes longer
		if table.current_bet - table.seats[BOT].bet > table.seats[BOT].stack / 3:
			secs += 1.2
		_think_until_ms = now + int(secs * 1000.0)
	_push()


func _bot_acts() -> void:
	var mv: Dictionary = bot.decide()
	var street: int = table.phase
	var res: Dictionary = table.act(BOT, str(mv["action"]), int(mv.get("amount", 0)))
	if not res["ok"]:
		# whatever it tried was not allowed: take the safest legal move
		table.act(BOT, "check" if table.current_bet <= table.seats[BOT].bet else "call")
	elif mv["action"] == "raise" or mv["action"] == "allin":
		_bot_bet_street = street
		if table.seats[BOT].all_in and _rng.randf() < 0.7:
			_say("allin")
	_after_change()


func _timeout() -> void:
	var action := "check" if table.current_bet <= table.seats[YOU].bet else "fold"
	view.show_message("Out of time: auto-%s" % action)
	on_action(action, 0)


func _after_change() -> void:
	var now: int = Time.get_ticks_msec()
	if table.phase == PokerTable.WAITING:
		_acting = -1
		_deadline_ms = 0
		if not table.result.is_empty() and _reported_hand != table.hand_id:
			_reported_hand = table.hand_id
			_push()
			view.show_result(table.result)
			_react(table.result)
			if table.seats[YOU].stack <= 0 or table.seats[BOT].stack <= 0:
				_match_over(table.seats[YOU].stack > 0)
			else:
				_next_hand_ms = now + (ALL_IN_NEXT_HAND_MS if bool(table.result.get("all_in", false)) else NEXT_HAND_MS)
			return
	elif table.to_act != _acting:
		_turn_starts(now)
		return
	_push()


## The opponent sometimes says something about a pot it won or lost.
func _react(result: Dictionary) -> void:
	var bot_won := 0
	var total := 0
	for p in result.get("pots", []):
		total += int(p["amount"])
		if (p["winners"] as Array).has(BOT):
			bot_won += int(p["amount"]) / maxi((p["winners"] as Array).size(), 1)
	if total < table.big_blind * 8 or _rng.randf() > 0.55:
		return
	var key: String = "win" if bot_won * 2 > total else "lose"
	get_tree().create_timer(1.4).timeout.connect(func():
		if _over or not is_instance_valid(view):
			return
		_say(key)
		var opts: Array = _info["gestures"].get(key, [])
		if not opts.is_empty() and _rng.randf() < 0.35:
			# after the automatic win/lose reaction has finished
			get_tree().create_timer(1.8).timeout.connect(func():
				if not _over and is_instance_valid(view):
					_gesture(str(opts[_rng.randi() % opts.size()]))))


func _match_over(you_won: bool) -> void:
	_over = true
	# the last hand is always an all-in: let the board run out and the pot land first
	var wait: float = 13.5 if bool(table.result.get("all_in", false)) else 4.0
	get_tree().create_timer(wait).timeout.connect(func():
		if not is_instance_valid(view):
			return
		_say("bust_me" if you_won else "bust_you")
		if not you_won:
			var g: Array = _info["gestures"].get("win", [])
			if not g.is_empty():
				_gesture(str(g[0]))
		view.show_message(("You beat %s!" if you_won else "%s wins the match.") % str(_info["name"]))
		get_tree().create_timer(4.5).timeout.connect(func(): _end(you_won)))


func _end(you_won: bool) -> void:
	_over = true
	finished.emit(you_won)


# ---------------------------------------------------------------- talking

func _say(key: String) -> void:
	var lines: Array = _info["lines"].get(key, [])
	if lines.is_empty() or not is_instance_valid(view):
		return
	view.show_chat(BOT, str(_info["name"]), str(lines[_rng.randi() % lines.size()]))


func _gesture(gesture_id: String) -> void:
	for i in range(GameOptions.GESTURES.size()):
		if str(GameOptions.GESTURES[i][0]) == gesture_id:
			view.show_gesture(BOT, i, YOU if gesture_id == "staredown" else -1)
			return


# ---------------------------------------------------------------- what the view shows

func _push() -> void:
	var now: int = Time.get_ticks_msec()
	var st: Dictionary = table.public_state()
	st["you"] = YOU
	st["hole"] = table.seats[YOU].hole.duplicate()
	st["legal"] = table.legal_actions(YOU)
	st["seconds_left"] = maxf(0.0, float(_deadline_ms - now) / 1000.0) if _deadline_ms > 0 else 0.0
	st["turn_seconds"] = TURN_SECONDS
	st["next_hand_seconds"] = maxf(0.0, float(_next_hand_ms - now) / 1000.0) if _next_hand_ms > 0 else 0.0
	st["bankroll"] = 0
	st["min_buy_in"] = 0
	st["max_buy_in"] = 0
	st["no_rebuy"] = true
	st["venue"] = int(_info["venue"])
	st["title"] = "Story  ·  Level %d of %d  ·  %s, %s" % [level + 1, Story.LEVELS.size(), _info["name"], _info["title"]]
	var seats: Array = st["seats"]
	seats[YOU]["look"] = player_look
	seats[YOU]["equipped"] = player_equipped
	seats[BOT]["look"] = _info["look"]
	seats[BOT]["equipped"] = _info["equipped"]
	view.apply_state(st)
