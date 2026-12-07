extends SceneTree
## Headless self-test for the poker engine. Run from the project folder:
##   godot --headless --path . --script res://tests/engine_test.gd
## Prints PASS/FAIL lines and exits with code 0 only if everything passed.

const PokerTable = preload("res://scripts/engine/poker_table.gd")
const HandEvaluator = preload("res://scripts/engine/hand_evaluator.gd")

var failures := 0


func check(cond: bool, label: String) -> void:
	if cond:
		print("PASS  ", label)
	else:
		print("FAIL  ", label)
		failures += 1


func card(s: String) -> int:
	return "cdhs".find(s[1]) * 13 + "23456789TJQKA".find(s[0])


func hand(text: String) -> Array:
	var out: Array = []
	for part in text.split(" "):
		out.append(card(part))
	return out


func _init() -> void:
	test_evaluator()
	test_heads_up()
	test_side_pots()
	test_incomplete_raise()
	test_showing_cards()
	test_fuzz()
	if failures == 0:
		print("ALL TESTS PASSED")
	else:
		print("%d TEST(S) FAILED" % failures)
	quit(1 if failures > 0 else 0)


func test_evaluator() -> void:
	var ordered := [
		"2c 7d 9h Js Kc",   # high card
		"2c 2d 9h Js Kc",   # pair
		"2c 2d 9h 9s Kc",   # two pair
		"2c 2d 2h 9s Kc",   # trips
		"Ac 2d 3h 4s 5c",   # wheel
		"2c 3d 4h 5s 6c",   # six-high straight
		"Tc Jd Qh Ks Ac",   # broadway
		"2c 7c 9c Jc Kc",   # flush
		"2c 2d 2h 9s 9c",   # full house
		"2c 2d 2h 2s 9c",   # quads
		"Ac 2c 3c 4c 5c",   # steel wheel
		"Tc Jc Qc Kc Ac",   # royal flush
	]
	var scores: Array = []
	for h in ordered:
		scores.append(HandEvaluator.eval5(hand(h)))
	var increasing := true
	for i in range(1, scores.size()):
		if scores[i] <= scores[i - 1]:
			increasing = false
	check(increasing, "hand categories rank in the right order")
	check(HandEvaluator.eval5(hand("As Ad Kc 7h 2d")) > HandEvaluator.eval5(hand("As Ad Qc 7h 2d")), "kicker decides pair vs pair")
	check(HandEvaluator.eval5(hand("As Ad Ks Kd 2d")) > HandEvaluator.eval5(hand("As Ad Qs Qd Kd")), "two pair: higher second pair wins")
	check(HandEvaluator.best_score(hand("Ac 2d 3h 4s 9c Kd 5h")) >> 20 == 4, "wheel found inside 7 cards")
	check(HandEvaluator.best_score(hand("2c 7c 9c Jc Kc Ad As")) >> 20 == 5, "flush beats pair in 7 cards")
	check(HandEvaluator.best_score(hand("2c 2d 2h 9s 9c 9d Kc")) >> 20 == 6, "two trips make a full house")
	var board := "Tc Jd Qh Ks Ac"
	check(HandEvaluator.best_score(hand(board + " 2c 3d")) == HandEvaluator.best_score(hand(board + " 4c 5d")), "board plays = chop")


func test_heads_up() -> void:
	var t = PokerTable.new(6, 5, 10, 100, 1000, 3)
	t.sit(1, 1, "a", 1000)
	t.sit(4, 4, "b", 1000)
	t.start_hand()
	var btn: int = t.button
	var other := 4 if btn == 1 else 1
	check(t.seats[btn].bet == 5 and t.seats[other].bet == 10, "heads-up: button posts small blind")
	check(t.to_act == btn, "heads-up: button acts first preflop")
	t.act(btn, "call")
	check(t.to_act == other, "heads-up: big blind gets the option")
	t.act(other, "check")
	check(t.phase == PokerTable.FLOP and t.board.size() == 3, "flop dealt after preflop round")
	check(t.to_act == other, "heads-up: big blind acts first postflop")


func test_side_pots() -> void:
	var t = PokerTable.new(4, 5, 10, 1, 100000, 1)
	var stacks := [100, 300, 600, 600]
	var total := 0
	for i in range(4):
		t.sit(i, 100 + i, "p%d" % i, stacks[i])
		total += stacks[i]
	t.start_hand()
	var guard := 0
	while t.phase != PokerTable.WAITING and guard < 50:
		var res: Dictionary = t.act(t.to_act, "allin")
		if not res["ok"]:
			break
		guard += 1
	var sum := 0
	for s in t.seats:
		sum += s.stack
	check(t.phase == PokerTable.WAITING and sum == total, "all-in with side pots: chips conserved")
	check(t.result["pots"].size() >= 3, "side pots created (main + 2 side)")


func test_incomplete_raise() -> void:
	# An all-in that raises by less than the minimum must not re-open betting
	# for players who have already acted.
	var t = PokerTable.new(3, 5, 10, 1, 100000, 5)
	for i in range(3):
		t.sit(i, i, "p%d" % i, 1000)
	t.start_hand()
	var btn: int = t.button
	var sb: int = (btn + 1) % 3
	var bb: int = (btn + 2) % 3
	t.seats[sb].stack = 35
	t.act(btn, "raise", 30)
	t.act(sb, "allin")
	t.act(bb, "call")
	check(t.to_act == btn, "action returns to the original raiser")
	var res: Dictionary = t.act(btn, "raise", 200)
	check(not res["ok"], "cannot re-raise after an incomplete all-in raise")
	check(t.act(btn, "call")["ok"] and t.phase == PokerTable.FLOP, "calling closes the round")


func test_showing_cards() -> void:
	# a checked-down showdown: the winner shows, the loser mucks
	var t = PokerTable.new(2, 5, 10, 1, 100000, 7)
	t.sit(0, 0, "a", 1000)
	t.sit(1, 1, "b", 1000)
	t.start_hand()
	var guard := 0
	while t.phase != PokerTable.WAITING and guard < 20:
		t.act(t.to_act, "call" if t.current_bet > t.seats[t.to_act].bet else "check")
		guard += 1
	var res: Dictionary = t.result
	var winners: Array = res["pots"][0]["winners"]
	check(not res["all_in"], "a normal showdown is not an all-in showdown")
	if winners.size() == 1:
		var loser: int = 1 - int(winners[0])
		check(res["reveal"].has(winners[0]) and not res["reveal"].has(loser), "the winner shows, the loser mucks")
		check(not res["hands"].has(loser) and t.last_hands.has(loser), "a mucked hand's name stays private")
		check((res["can_show"] as Array).has(loser), "the loser may still show")
		check(not t.show_cards(winners[0], [0])["ok"], "cards already face up cannot be 'shown' again")
		var one: Dictionary = t.show_cards(loser, [1])
		check(one["ok"] and one["cards"].size() == 1 and int(one["cards"][1]) == t.seats[loser].hole[1], "show one card")
		var both: Dictionary = t.show_cards(loser, [0])
		check(both["ok"] and both["cards"].size() == 2, "then the other: both are face up")
	# everyone folds to a raise: the winner may show the bluff, the folder too
	t.start_hand()
	var raiser: int = t.to_act
	t.act(raiser, "raise", 40)
	var folder: int = t.to_act
	t.act(folder, "fold")
	check(t.result["reveal"].is_empty() and (t.result["can_show"] as Array).has(raiser)
			and (t.result["can_show"] as Array).has(folder), "after a fold both players may show")
	check(not t.show_cards(folder, [])["ok"], "showing nothing is refused")
	t.start_hand()
	check(not t.show_cards(folder, [0])["ok"], "a new hand ends the chance to show")
	# all-in and called: every hand is turned up
	while t.phase != PokerTable.WAITING:
		t.act(t.to_act, "allin" if t.current_bet <= t.seats[t.to_act].bet or true else "call")
	check(t.result["all_in"] and t.result["reveal"].size() == 2 and (t.result["can_show"] as Array).is_empty(),
			"all-in showdown: both hands face up")


func test_fuzz() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var hands := 0
	var ok := true
	for trial in range(300):
		var n: int = rng.randi_range(2, 9)
		var sb: int = [1, 5, 25][rng.randi() % 3]
		var t = PokerTable.new(n, sb, sb * 2, 1, 1000000, trial)
		var total := 0
		var cashed := 0
		for i in range(n):
			if rng.randf() < 0.15:
				continue
			var st: int = [sb + 1, 20, 100, 500, 1000, 3000][rng.randi() % 6]
			t.sit(i, i, "p", st)
			total += st
		for h in range(rng.randi_range(1, 10)):
			if not t.start_hand():
				break
			hands += 1
			var guard := 0
			while t.phase != PokerTable.WAITING:
				guard += 1
				if guard > 500:
					ok = false
					break
				var i: int = t.to_act
				var s = t.seats[i]
				var to_call: int = t.current_bet - s.bet
				var r: Dictionary
				var roll: float = rng.randf()
				if roll < 0.15:
					r = t.act(i, "fold")
				elif roll < 0.55:
					r = t.act(i, "check" if to_call <= 0 else "call")
				elif roll < 0.9:
					var target: int = mini(t.current_bet + t.min_raise * rng.randi_range(1, 4), s.bet + s.stack)
					r = t.act(i, "raise", target)
					if not r["ok"]:
						r = t.act(i, "check" if to_call <= 0 else "call")
				else:
					r = t.act(i, "allin")
				if not r["ok"]:
					r = t.act(i, "fold")
				if not r["ok"]:
					ok = false
					break
			if not ok:
				break
			for c in t.result["cashouts"]:
				cashed += c["amount"]
			var sum := 0
			for s in t.seats:
				sum += s.stack
				if s.stack < 0:
					ok = false
			if sum + cashed != total:
				ok = false
				break
		if not ok:
			break
	check(ok, "fuzz: %d random hands, chips conserved, no stuck hands" % hands)
