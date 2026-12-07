extends RefCounted
## The story-mode opponent: a heads-up No-Limit Hold'em player at one of four
## skill levels. Pure logic, no nodes, so the tests can pit bots against each
## other without the 3D game.
##
##   EASY       scared money. Rarely bets, calls too much with weak hands, folds
##              good hands to big bets, never bluffs, misreads its own hand.
##   MODERATE   solid but predictable. Raises good hands, folds bad ones, sizes
##              every bet the same way, bluffs now and then.
##   HARD       aggressive. Raises most buttons, continuation-bets, semi-bluffs
##              draws, mixes its bet sizes, check-raises strong hands.
##   PRO        everything HARD does, plus it reads you: it works out what
##              hands your bets and raises mean, learns how often you fold or
##              call and adjusts its bluffs and value bets to that, overbets
##              the river, slow-plays monsters, and plays push/fold short.
##
## How it decides: it estimates its chance of winning ("equity") by dealing out
## the rest of the hand many times (Monte Carlo). PRO and HARD deal your cards
## from the hands your actions say you are likely to have, not from every hand.
## That work is spread over several frames (think()), so even the browser
## version never stutters while a bot is thinking.
##
## Use:
##   bot.new_hand()                          at the start of every hand
##   bot.observe(action, street, facing_bet) after each of the human's actions
##   bot.start_thinking(ctx)                 when it is the bot's turn
##   while not bot.think(4000): wait a frame
##   var move: Dictionary = bot.decide()    {"action": "raise", "amount": 120}

const EASY := 0
const MODERATE := 1
const HARD := 2
const PRO := 3

const LEVEL_NAMES := ["Easy", "Moderate", "Hard", "Professional"]
## Monte Carlo deals per decision, and how far off its read of its own hand is.
const SIMS := [70, 160, 320, 480]
const NOISE := [0.15, 0.06, 0.025, 0.0]

var level := EASY
var rng := RandomNumberGenerator.new()

# what it has learned about the human, over the whole match
var _seen_hands := 0
var _faced := [0, 0]          # times the human faced a bot bet after the flop: [small, big]
var _folded := [0, 0]         # ... and folded to it
var _post_aggr := 0           # human bets + raises after the flop
var _post_passive := 0        # human checks + calls after the flop

# this hand
var _opp_pre_raises := 0
var _opp_post_aggr := 0
var _i_raised_pre := false
var _i_bet_street := -1       # last street the bot bet or raised on

# the decision being worked on
var _ctx: Dictionary = {}
var _deck := PackedInt32Array()
var _sims_left := 0
var _sims_done := 0
var _score := 0.0
var _eq := 0.0

static var _rank: PackedInt32Array
static var _suit: PackedInt32Array
static var _pre_pct: Dictionary = {}    # preflop hand class -> 0 (best) .. 1 (worst)


func _init(p_level: int = EASY, seed_value: int = -1) -> void:
	level = clampi(p_level, EASY, PRO)
	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.randomize()
	_tables()


# ====================================================================== learning

func new_hand() -> void:
	_opp_pre_raises = 0
	_opp_post_aggr = 0
	_i_raised_pre = false
	_i_bet_street = -1
	_seen_hands += 1


## Something the human did. street: 1 preflop .. 4 river. facing_bet: whether
## the bot had bet or raised into them; bet_frac: that bet as a share of the pot.
func observe(action: String, street: int, facing_bet: bool, bet_frac: float = 0.5) -> void:
	var aggressive: bool = action == "raise" or action == "allin"
	if street <= 1:
		if aggressive:
			_opp_pre_raises += 1
		return
	if aggressive:
		_opp_post_aggr += 1
		_post_aggr += 1
	elif action == "call" or action == "check":
		_post_passive += 1
	if facing_bet:
		var big: int = 1 if bet_frac > 0.7 else 0
		_faced[big] += 1
		if action == "fold":
			_folded[big] += 1


## How often the human folds when the bot bets after the flop (a guess of 40%
## until it has seen enough). size: 0 small bets, 1 big bets, -1 all of them.
func fold_rate(size: int = -1) -> float:
	var f: float = float(_folded[0] + _folded[1]) if size < 0 else float(_folded[size])
	var n: float = float(_faced[0] + _faced[1]) if size < 0 else float(_faced[size])
	return (f + 0.4 * 5.0) / (n + 5.0)


## How aggressive the human is after the flop, 0..1 (0.35 until it has seen enough).
func aggression() -> float:
	return (float(_post_aggr) + 0.35 * 8.0) / (float(_post_aggr + _post_passive) + 8.0)


## What the bot in `seat` sees of a heads-up PokerTable, ready for start_thinking().
static func context(table, seat: int) -> Dictionary:
	var me = table.seats[seat]
	var opp_seat: int = 1 - seat if table.num_seats == 2 else -1
	if opp_seat < 0:
		for i in range(table.num_seats):
			if i != seat and table.seats[i].in_hand and not table.seats[i].folded:
				opp_seat = i
				break
	var opp = table.seats[opp_seat]
	var legal: Dictionary = table.legal_actions(seat)
	return {
		"hole": me.hole.duplicate(),
		"board": table.board.duplicate(),
		"pot": table.pot_total(),
		"to_call": maxi(0, table.current_bet - me.bet),
		"my_stack": me.stack,
		"my_bet": me.bet,
		"opp_stack": opp.stack,
		"current_bet": table.current_bet,
		"min_raise_to": int(legal.get("min_raise_to", 0)),
		"max_raise_to": int(legal.get("max_raise_to", 0)),
		"can_raise": bool(legal.get("can_raise", false)),
		"big_blind": table.big_blind,
		"street": table.phase,
		# heads-up the button acts first before the flop and last after it
		"in_position": table.button == seat,
	}


# ====================================================================== thinking

## ctx: hole, board, pot (everything in, this street's bets too), to_call,
## my_stack, my_bet, opp_stack, current_bet, min_raise_to, max_raise_to,
## can_raise, big_blind, street (1..4), in_position (acts last after the flop).
func start_thinking(ctx: Dictionary) -> void:
	_ctx = ctx
	var used := {}
	for c in ctx["hole"]:
		used[int(c)] = true
	for c in ctx["board"]:
		used[int(c)] = true
	_deck = PackedInt32Array()
	for c in range(52):
		if not used.has(c):
			_deck.append(c)
	_sims_left = SIMS[level]
	_sims_done = 0
	_score = 0.0


## Deals out more of the rest of the hand, for about budget_usec microseconds.
## True once the bot has seen enough to decide.
func think(budget_usec: int = 4000) -> bool:
	var until: int = Time.get_ticks_usec() + budget_usec
	var hole: Array = _ctx["hole"]
	var board: Array = _ctx["board"]
	var need: int = 5 - board.size()
	var reads: bool = level >= HARD
	while _sims_left > 0:
		var opp: Array = _deal_opponent(board, reads)
		var full: Array = board.duplicate()
		var n: int = _deck.size()
		var k := 0
		while k < need:
			var j: int = rng.randi_range(0, n - 1)
			var c: int = _deck[j]
			if c == opp[0] or c == opp[1] or full.has(c):
				continue
			full.append(c)
			k += 1
		var mine: int = eval7(hole + full)
		var theirs: int = eval7(opp + full)
		_score += 1.0 if mine > theirs else (0.5 if mine == theirs else 0.0)
		_sims_done += 1
		_sims_left -= 1
		if Time.get_ticks_usec() >= until:
			break
	if _sims_left <= 0:
		_eq = _score / float(maxi(_sims_done, 1))
		_eq = clampf(_eq + rng.randf_range(-NOISE[level], NOISE[level]), 0.0, 1.0)
		return true
	return false


## The human's two cards for one deal. When `reads`, hands that do not fit
## what they have done this hand are thrown back and dealt again.
func _deal_opponent(board: Array, reads: bool) -> Array:
	var n: int = _deck.size()
	var best: Array = []
	for _try in range(24):
		var a: int = _deck[rng.randi_range(0, n - 1)]
		var b: int = _deck[rng.randi_range(0, n - 1)]
		if a == b:
			continue
		best = [a, b]
		if not reads or rng.randf() < _range_weight(best, board):
			return best
	if best.is_empty():
		best = [_deck[0], _deck[1]]
	return best


## How likely the human is to hold these cards, given what they have done.
func _range_weight(cards: Array, board: Array) -> float:
	var w := 1.0
	var pct: float = preflop_percentile(cards)
	if _opp_pre_raises >= 2:
		w *= 1.0 if pct < 0.18 else 0.12
	elif _opp_pre_raises == 1:
		w *= 1.0 if pct < 0.55 else 0.30
	if level == PRO and _opp_post_aggr > 0 and board.size() >= 3:
		# bets after the flop usually mean a pair or better, or a draw;
		# how often they do not is how much this human bluffs
		var made: int = eval7(cards + board) >> 20
		var real: bool = made >= 1 or _has_draw(cards, board)
		if not real:
			var bluffy: float = clampf(aggression() * 0.9, 0.12, 0.6)
			w *= pow(bluffy, float(_opp_post_aggr))
		elif made >= 2:
			w *= 1.0
		else:
			w *= 0.75
	return w


# ====================================================================== deciding

## What to do, once think() has returned true.
func decide() -> Dictionary:
	var move: Dictionary
	match level:
		EASY:
			move = _easy()
		MODERATE:
			move = _moderate()
		HARD:
			move = _hard()
		_:
			move = _pro()
	if move["action"] == "raise" or move["action"] == "allin":
		if int(_ctx["street"]) <= 1:
			_i_raised_pre = true
		_i_bet_street = int(_ctx["street"])
	return move


func _pot_odds() -> float:
	var to_call: int = _ctx["to_call"]
	if to_call <= 0:
		return 0.0
	return float(to_call) / float(int(_ctx["pot"]) + to_call)


func _check_or_fold() -> Dictionary:
	return {"action": "check"} if int(_ctx["to_call"]) <= 0 else {"action": "fold"}


func _call() -> Dictionary:
	return {"action": "check"} if int(_ctx["to_call"]) <= 0 else {"action": "call"}


## A bet or raise of `frac` of the pot (after calling), as a legal raise-to.
func _raise(frac: float) -> Dictionary:
	if not bool(_ctx.get("can_raise", false)):
		return _call()
	var to_call: int = _ctx["to_call"]
	var pot_after_call: int = int(_ctx["pot"]) + to_call
	var target: int = int(_ctx["current_bet"]) + int(round(frac * float(pot_after_call)))
	return _raise_to(target)


## Preflop: a raise to `bbs` big blinds, or a re-raise to 3x the bet facing us.
func _raise_bb(bbs: float) -> Dictionary:
	if not bool(_ctx.get("can_raise", false)):
		return _call()
	var bb: int = _ctx["big_blind"]
	var cur: int = _ctx["current_bet"]
	var target: int = int(round(bbs * float(bb))) if cur <= bb else cur * 3
	return _raise_to(target)


func _raise_to(target: int) -> Dictionary:
	var lo: int = _ctx["min_raise_to"]
	var hi: int = _ctx["max_raise_to"]
	var unit: int = maxi(1, int(_ctx["big_blind"]) / 2)
	target = int(round(float(target) / float(unit))) * unit
	target = clampi(target, lo, hi)
	# a raise that leaves almost nothing behind is an all-in
	if target >= hi or float(hi - target) < float(hi) * 0.18:
		return {"action": "allin", "amount": hi}
	return {"action": "raise", "amount": target}


func _shove() -> Dictionary:
	if not bool(_ctx.get("can_raise", false)):
		return _call()
	return {"action": "allin", "amount": int(_ctx["max_raise_to"])}


func _chance(p: float) -> bool:
	return rng.randf() < p


func _calls_off_stack() -> bool:
	return int(_ctx["to_call"]) >= int(_ctx["my_stack"])


# ---------------------------------------------------------------- easy

func _easy() -> Dictionary:
	var eq: float = _eq
	var to_call: int = _ctx["to_call"]
	var bb: int = _ctx["big_blind"]
	if int(_ctx["street"]) <= 1:
		if to_call <= 0:
			return _raise_bb(2.0) if eq > 0.66 and _chance(0.35) else _call()
		if eq > 0.72 and _chance(0.3):
			return _raise_bb(2.5)
		# calls small raises with almost anything, then gets scared of big ones
		if to_call <= bb * 3:
			return _call() if eq > 0.34 or _chance(0.25) else {"action": "fold"}
		return _call() if eq > 0.58 else {"action": "fold"}
	if to_call <= 0:
		if eq > 0.72 and _chance(0.55):
			return _raise(0.33)
		return _call()
	if eq > 0.88 and _chance(0.5):
		return _raise(0.5)
	# a big bet scares it off decent hands; a small one it calls too often
	var size: float = float(to_call) / float(maxi(int(_ctx["pot"]), 1))
	if size > 0.75:
		return _call() if eq > 0.66 else {"action": "fold"}
	return _call() if eq > _pot_odds() - 0.05 else {"action": "fold"}


# ---------------------------------------------------------------- moderate

func _moderate() -> Dictionary:
	var eq: float = _eq
	var to_call: int = _ctx["to_call"]
	var po: float = _pot_odds()
	if int(_ctx["street"]) <= 1:
		if to_call <= int(_ctx["big_blind"]) / 2 and int(_ctx["current_bet"]) <= int(_ctx["big_blind"]):
			# first in on the button (or facing a limp in the big blind)
			if eq > 0.52:
				return _raise_bb(3.0)
			if to_call <= 0:
				return _call()
			return _call() if eq > 0.40 else {"action": "fold"}
		if eq > 0.64:
			return _raise_bb(3.0)
		return _call() if eq > maxf(0.42, po + 0.04) else _check_or_fold()
	if to_call <= 0:
		if eq > 0.62:
			return _raise(0.66)
		if eq < 0.30 and _chance(0.08):
			return _raise(0.66)
		return _call()
	if eq > 0.80:
		return _raise(0.66)
	if _calls_off_stack():
		return _call() if eq > po + 0.08 else {"action": "fold"}
	return _call() if eq > po + 0.05 else {"action": "fold"}


# ---------------------------------------------------------------- hard

func _hard() -> Dictionary:
	var eq: float = _eq
	var to_call: int = _ctx["to_call"]
	var po: float = _pot_odds()
	var street: int = _ctx["street"]
	var bb: int = _ctx["big_blind"]
	var eff_bb: float = float(mini(int(_ctx["my_stack"]) + int(_ctx["my_bet"]), int(_ctx["opp_stack"]) + int(_ctx["current_bet"]))) / float(bb)
	if street <= 1:
		var unopened: bool = int(_ctx["current_bet"]) <= bb
		if eff_bb <= 10.0:
			if unopened:
				return _shove() if eq > 0.46 else _check_or_fold()
			return _call() if eq > po + 0.03 else _check_or_fold()
		if unopened:
			if to_call > 0:     # on the button: raise most hands
				if eq > 0.40:
					return _raise_bb(rng.randf_range(2.2, 3.0))
				return {"action": "fold"}
			# big blind after a limp
			return _raise_bb(3.5) if eq > 0.56 or (eq > 0.45 and _chance(0.25)) else _call()
		if eq > 0.68:
			return _raise_bb(3.0) if eff_bb > 25.0 else _shove()
		if eq > 0.40 and eq < 0.48 and _chance(0.10):
			return _raise_bb(3.0)    # a light 3-bet now and then
		return _call() if eq > maxf(0.38, po) else {"action": "fold"}

	var draw: bool = street < 4 and _has_draw(_ctx["hole"], _ctx["board"])
	if to_call <= 0:
		if eq > 0.82 and not bool(_ctx["in_position"]) and _chance(0.35):
			return _call()        # check, hoping to check-raise
		if eq > 0.64:
			return _raise(rng.randf_range(0.6, 0.9))
		if draw and _chance(0.55):
			return _raise(0.55)
		if _i_raised_pre and street == 2 and _chance(0.65):
			return _raise(0.45)   # continuation bet
		if bool(_ctx["in_position"]) and _chance(0.18):
			return _raise(0.5)
		return _call()
	if eq > 0.78:
		return _raise(rng.randf_range(0.7, 1.0))
	if draw and eq > 0.30 and _chance(0.15) and not _calls_off_stack():
		return _raise(0.8)        # semi-bluff raise
	var implied: float = 0.04 if street < 4 and draw else 0.0
	return _call() if eq + implied > po else {"action": "fold"}


# ---------------------------------------------------------------- pro

func _pro() -> Dictionary:
	var eq: float = _eq
	var to_call: int = _ctx["to_call"]
	var po: float = _pot_odds()
	var street: int = _ctx["street"]
	var bb: int = _ctx["big_blind"]
	var eff_bb: float = float(mini(int(_ctx["my_stack"]) + int(_ctx["my_bet"]), int(_ctx["opp_stack"]) + int(_ctx["current_bet"]))) / float(bb)
	var folds: float = fold_rate()
	# Which bet size does this human fold to more? Bluff with that one, and
	# bet for value with the size they keep calling.
	var f_small: float = fold_rate(0)
	var f_big: float = fold_rate(1)
	var bluff_big: bool = f_big > f_small
	var bluff_size: float = rng.randf_range(0.85, 1.2) if bluff_big else rng.randf_range(0.4, 0.55)
	var value_size: float = rng.randf_range(0.8, 1.1) if f_big <= f_small + 0.08 else rng.randf_range(0.5, 0.66)
	var best_folds: float = maxf(f_small, f_big)
	# bluff more against someone who folds, value-bet thinner against a caller
	var bluff: float = clampf((best_folds - 0.22) * 0.9, 0.02, 0.45)
	var value_line: float = clampf(0.60 - (0.40 - folds) * 0.35, 0.52, 0.68)

	if street <= 1:
		var unopened: bool = int(_ctx["current_bet"]) <= bb
		var pct: float = preflop_percentile(_ctx["hole"])
		if eff_bb <= 13.0:
			# push or fold: the shorter the stacks, the wider it shoves
			if unopened and to_call > 0:
				return _shove() if pct < 0.35 + (13.0 - eff_bb) * 0.045 else {"action": "fold"}
			if unopened:
				return _shove() if pct < 0.25 else _call()
			return _call() if eq > po + 0.01 else _check_or_fold()
		if unopened:
			if to_call > 0:
				if pct < 0.72:
					return _raise_bb(2.5 if pct > 0.15 else rng.randf_range(2.2, 3.0))
				return {"action": "fold"}
			if pct < 0.22 or (pct < 0.5 and _chance(0.2)):
				return _raise_bb(3.5)
			return _call()
		if eq > 0.66 or (pct < 0.06):
			if eff_bb < 30.0 or (_opp_pre_raises >= 2 and eq > 0.6):
				return _shove()
			return _raise_bb(3.0)
		if pct < 0.55 and pct > 0.30 and _chance(bluff * 0.6):
			return _raise_bb(3.0)
		return _call() if eq > po + 0.01 else {"action": "fold"}

	var draw: bool = street < 4 and _has_draw(_ctx["hole"], _ctx["board"])
	var ip: bool = _ctx["in_position"]
	if to_call <= 0:
		if eq > 0.86 and street == 2 and _chance(0.28):
			return _call()                       # slow-play a monster
		if eq > 0.80 and not ip and _chance(0.4):
			return _call()                       # trap: check-raise
		if street == 4:
			# river: polarised. big bets are the nuts or air, medium hands check
			if eq > 0.85:
				return _raise(maxf(value_size, rng.randf_range(0.9, 1.3)))
			if eq > value_line + 0.08:
				return _raise(value_size)
			if eq < 0.25 and _chance(bluff):
				return _raise(bluff_size)
			return _call()
		if eq > value_line:
			return _raise(value_size)
		if draw and _chance(0.35 + best_folds * 0.6):
			return _raise(bluff_size)
		# continuation bet: often against a folder, rarely against a caller
		if _i_raised_pre and street == 2 and _chance(clampf((best_folds - 0.15) * 1.7, 0.08, 0.85)):
			return _raise(bluff_size)
		if ip and _chance(bluff):
			return _raise(bluff_size)
		return _call()
	# facing a bet
	if eq > 0.82:
		return _raise(rng.randf_range(0.75, 1.1))
	if draw and eq > 0.3 and _chance(0.2) and not _calls_off_stack():
		return _raise(0.85)
	if street == 4 and eq < 0.2 and _chance(bluff * 0.35) and not _calls_off_stack():
		return _raise(1.0)                       # a river bluff-raise, rarely
	var implied: float = 0.05 if street < 4 and draw else 0.0
	return _call() if eq + implied > po else {"action": "fold"}


# ====================================================================== hand reading

## Four to a flush, or four in a row, using at least one of your own cards.
static func _has_draw(hole: Array, board: Array) -> bool:
	if board.size() < 3:
		return false
	var all: Array = hole + board
	var suits := [0, 0, 0, 0]
	var mine := [0, 0, 0, 0]
	for c in all:
		suits[_suit[c]] += 1
	for c in hole:
		mine[_suit[c]] += 1
	for s in range(4):
		if suits[s] == 4 and mine[s] > 0:
			return true
	var mask := 0
	var my_mask := 0
	for c in all:
		mask |= 1 << _rank[c]
	for c in hole:
		my_mask |= 1 << _rank[c]
	if mask & (1 << 14):
		mask |= 2
	for lo in range(1, 11):
		var window: int = 0xF << lo
		if mask & window == window and my_mask & window != 0 and mask & (0x1F << lo) != 0x1F << lo:
			return true
	return false


## How good two starting cards are against everything else: 0 = aces, 1 = the worst.
static func preflop_percentile(cards: Array) -> float:
	_tables()
	return float(_pre_pct.get(_class_key(cards), 0.5))


static func _class_key(cards: Array) -> int:
	var a: int = _rank[cards[0]]
	var b: int = _rank[cards[1]]
	var hi: int = maxi(a, b)
	var lo: int = mini(a, b)
	var suited: int = 1 if _suit[cards[0]] == _suit[cards[1]] and a != b else 0
	return hi * 100 + lo * 2 + suited


## The Chen formula: a quick, well-known score for two starting cards.
static func _chen(hi: int, lo: int, suited: bool) -> float:
	var pts := {14: 10.0, 13: 8.0, 12: 7.0, 11: 6.0}
	var s: float = pts.get(hi, float(hi) / 2.0)
	if hi == lo:
		return maxf(5.0, s * 2.0)
	if suited:
		s += 2.0
	var gap: int = hi - lo - 1
	s -= [0.0, 1.0, 2.0, 4.0, 5.0][mini(gap, 4)]
	if gap <= 1 and hi < 12:
		s += 1.0
	return ceilf(s)


static func _tables() -> void:
	if _rank.size() == 52:
		return
	_rank = PackedInt32Array()
	_suit = PackedInt32Array()
	for c in range(52):
		_rank.append(c % 13 + 2)
		_suit.append(floori(c / 13.0))
	var classes: Array = []
	for hi in range(2, 15):
		for lo in range(2, hi + 1):
			if hi == lo:
				classes.append([_chen(hi, lo, false), hi, hi * 100 + lo * 2, 6])
			else:
				classes.append([_chen(hi, lo, true), hi, hi * 100 + lo * 2 + 1, 4])
				classes.append([_chen(hi, lo, false), hi, hi * 100 + lo * 2, 12])
	classes.sort_custom(func(x, y): return x[0] > y[0] or (x[0] == y[0] and x[1] > y[1]))
	var seen := 0.0
	for k in classes:
		_pre_pct[k[2]] = (seen + float(k[3]) * 0.5) / 1326.0
		seen += float(k[3])


# ====================================================================== fast evaluator

## The best five-card score out of 5 to 7 cards, the same numbers as
## HandEvaluator.best_score (category << 20 | five 4-bit tie-breaks), but
## without trying all 21 five-card combinations.
static func eval7(cards: Array) -> int:
	_tables()
	var rc := PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
	var sc := [0, 0, 0, 0]
	var sm := [0, 0, 0, 0]
	var rm := 0
	for c in cards:
		var r: int = _rank[c]
		var s: int = _suit[c]
		rc[r] += 1
		sc[s] += 1
		sm[s] |= 1 << r
		rm |= 1 << r
	var flush_suit := -1
	for s in range(4):
		if sc[s] >= 5:
			flush_suit = s
			var sf: int = _straight_high(sm[s])
			if sf > 0:
				return (8 << 20) | (sf << 16)
	var quad := 0
	var trips: Array = []
	var pairs: Array = []
	for r in range(14, 1, -1):
		match rc[r]:
			4:
				quad = r
			3:
				trips.append(r)
			2:
				pairs.append(r)
	if quad > 0:
		return (7 << 20) | _pack([quad], rm & ~(1 << quad), 1)
	if trips.size() > 0 and (trips.size() > 1 or pairs.size() > 0):
		var p: int = 0
		if trips.size() > 1:
			p = trips[1]
		if pairs.size() > 0 and pairs[0] > p:
			p = pairs[0]
		return (6 << 20) | (trips[0] << 16) | (p << 12)
	if flush_suit >= 0:
		return (5 << 20) | _pack([], sm[flush_suit], 5)
	var st: int = _straight_high(rm)
	if st > 0:
		return (4 << 20) | (st << 16)
	if trips.size() > 0:
		return (3 << 20) | _pack([trips[0]], rm & ~(1 << trips[0]), 2)
	if pairs.size() > 1:
		return (2 << 20) | _pack([pairs[0], pairs[1]], rm & ~(1 << pairs[0]) & ~(1 << pairs[1]), 1)
	if pairs.size() == 1:
		return (1 << 20) | _pack([pairs[0]], rm & ~(1 << pairs[0]), 3)
	return _pack([], rm, 5)


## The leading ranks, then the `n` highest ranks left in `mask`, as nibbles.
static func _pack(lead: Array, mask: int, n: int) -> int:
	var out := 0
	var shift := 16
	for r in lead:
		out |= int(r) << shift
		shift -= 4
	var r := 14
	while r >= 2 and n > 0:
		if mask & (1 << r):
			out |= r << shift
			shift -= 4
			n -= 1
		r -= 1
	return out


static func _straight_high(mask: int) -> int:
	var m: int = mask
	if m & (1 << 14):
		m |= 2          # the ace plays low too: A-2-3-4-5
	for h in range(14, 4, -1):
		if (m >> (h - 4)) & 0x1F == 0x1F:
			return h
	return 0
