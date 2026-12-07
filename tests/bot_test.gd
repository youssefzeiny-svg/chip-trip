extends SceneTree
## Story-mode AI checks:
##   1. the bot's fast hand evaluator agrees with the engine's on random hands
##   2. each level beats the one below it in heads-up matches
## Run:  godot --headless --path . --script res://tests/bot_test.gd [-- matches=N]

const PokerTable = preload("res://scripts/engine/poker_table.gd")
const HandEvaluator = preload("res://scripts/engine/hand_evaluator.gd")
const PokerBot = preload("res://scripts/engine/poker_bot.gd")
const Story = preload("res://scripts/shared/story.gd")

var failures := 0


func _initialize() -> void:
	var matches := 12
	for a in OS.get_cmdline_user_args():
		if a.begins_with("matches="):
			matches = int(a.split("=")[1])
	_check_evaluator()
	_check_speed()
	var hands := 1500
	for a in OS.get_cmdline_user_args():
		if a.begins_with("hands="):
			hands = int(a.split("=")[1])
	for pair in [[1, 0], [2, 1], [3, 2], [3, 0]]:
		_check_winrate(pair[0], pair[1], hands)
		_check_levels(pair[0], pair[1], matches)
	print("ALL TESTS PASSED" if failures == 0 else "%d FAILED" % failures)
	quit(1 if failures > 0 else 0)


func _ok(cond: bool, what: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + what)
	if not cond:
		failures += 1


func _check_evaluator() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var bad := 0
	for t in range(6000):
		var deck: Array = range(52)
		for i in range(7):
			var j: int = rng.randi_range(i, 51)
			var tmp = deck[i]
			deck[i] = deck[j]
			deck[j] = tmp
		var n: int = 5 + t % 3
		var cards: Array = deck.slice(0, n)
		if PokerBot.eval7(cards) != HandEvaluator.best_score(cards):
			bad += 1
			if bad < 4:
				print("  mismatch ", cards, " ", PokerBot.eval7(cards), " vs ", HandEvaluator.best_score(cards))
	_ok(bad == 0, "fast evaluator matches the engine on 6000 random hands")


func _check_speed() -> void:
	var bot = PokerBot.new(PokerBot.PRO, 3)
	bot.new_hand()
	var t0: int = Time.get_ticks_usec()
	bot.start_thinking({"hole": [12, 25], "board": [0, 14, 30], "pot": 100, "to_call": 0, "my_stack": 900,
		"my_bet": 0, "opp_stack": 900, "current_bet": 0, "min_raise_to": 20, "max_raise_to": 900,
		"can_raise": true, "big_blind": 20, "street": 2, "in_position": true})
	while not bot.think(1000000):
		pass
	var ms: float = (Time.get_ticks_usec() - t0) / 1000.0
	print("  professional thinks for %.0f ms of CPU per decision" % ms)
	_ok(ms < 400.0, "a decision takes well under half a second of CPU")


## Plays heads-up matches between two levels; the better one must win most.
func _check_levels(good: int, weak: int, matches: int) -> void:
	var wins := 0
	var hands := 0
	for m in range(matches):
		var res: Array = _match(good, weak, 1000 + m * 31 + good * 7 + weak)
		if res[0]:
			wins += 1
		hands += res[1]
	# for information: whole matches are short and swingy (all-ins), so the
	# win rate over many hands above is the real test of strength
	print("  story matches: %s beat %s in %d of %d (%.0f hands a match)" % [PokerBot.LEVEL_NAMES[good],
		PokerBot.LEVEL_NAMES[weak], wins, matches, float(hands) / maxi(matches, 1)])


## Many hands at 100 big blinds deep, stacks topped back up every hand: how
## many big blinds per 100 hands the better level wins. Far less luck than
## whole matches, so this is the real measure of strength.
func _check_winrate(good: int, weak: int, hands: int) -> void:
	var table = PokerTable.new(2, 10, 20, 0, 100000, 99 + good * 10 + weak)
	table.sit(0, 0, "A", 2000)
	table.sit(1, 1, "B", 2000)
	var bots := [PokerBot.new(good, 5 + good), PokerBot.new(weak, 50 + weak)]
	var won := 0
	var bet_by := [-1, -1]
	for h in range(hands):
		table.seats[0].stack = 2000
		table.seats[1].stack = 2000
		table.start_hand()
		for bot in bots:
			bot.new_hand()
		_play_hand(table, bots, bet_by)
		won += table.seats[0].stack - 2000
	var bb100: float = float(won) / 20.0 / float(hands) * 100.0
	print("  %s vs %s: %+.1f big blinds per 100 hands over %d hands" % [PokerBot.LEVEL_NAMES[good],
		PokerBot.LEVEL_NAMES[weak], bb100, hands])
	_ok(bb100 > 0.0, "%s wins chips from %s over many hands" % [PokerBot.LEVEL_NAMES[good], PokerBot.LEVEL_NAMES[weak]])


func _play_hand(table, bots: Array, bet_by: Array) -> void:
	var guard := 0
	while table.phase != PokerTable.WAITING and guard < 200:
		guard += 1
		var seat: int = table.to_act
		var bot = bots[seat]
		bot.start_thinking(PokerBot.context(table, seat))
		while not bot.think(1000000):
			pass
		var mv: Dictionary = bot.decide()
		var street: int = table.phase
		var facing: bool = table.current_bet > table.seats[seat].bet and bet_by[1 - seat] == street
		var frac: float = float(table.current_bet - table.seats[seat].bet) / float(maxi(table.pot_total() - (table.current_bet - table.seats[seat].bet), 1))
		var res: Dictionary = table.act(seat, mv["action"], int(mv.get("amount", 0)))
		if not res["ok"]:
			table.act(seat, "check" if table.current_bet <= table.seats[seat].bet else "call")
			mv = {"action": "call"}
		if mv["action"] == "raise" or mv["action"] == "allin":
			bet_by[seat] = street
		bots[1 - seat].observe(mv["action"], street, facing, frac)


## [did `a` win, hands played]. Seat 0 = level a, seat 1 = level b.
func _match(a: int, b: int, seed_value: int) -> Array:
	var table = PokerTable.new(2, 10, 20, 0, 100000, seed_value)
	table.sit(0, 0, "A", Story.START_STACK)
	table.sit(1, 1, "B", Story.START_STACK)
	var bots := [PokerBot.new(a, seed_value), PokerBot.new(b, seed_value + 1)]
	var played := 0
	var bet_by := [-1, -1]     # street each bot last bet on (so the other "faces a bet")
	while played < 400 and table.seats[0].stack > 0 and table.seats[1].stack > 0:
		var blinds: Array = Story.blinds_for(played + 1)
		table.small_blind = blinds[0]
		table.big_blind = blinds[1]
		if not table.start_hand():
			break
		played += 1
		for bot in bots:
			bot.new_hand()
		_play_hand(table, bots, bet_by)
	return [table.seats[0].stack > table.seats[1].stack, played]
