extends RefCounted
## Poker hand evaluation (pure logic, no nodes).
##
## A card is an int 0..51:
##   suit = card / 13   (0 = clubs, 1 = diamonds, 2 = hearts, 3 = spades)
##   rank = card % 13 + 2   (2..14, where 14 = Ace)
##
## A hand score is one int. Higher score = better hand. Equal score = chop.
##   score = category << 20 | five 4-bit tiebreak values

const CATEGORY_NAMES := [
	"High Card", "Pair", "Two Pair", "Three of a Kind", "Straight",
	"Flush", "Full House", "Four of a Kind", "Straight Flush",
]
const RANK_CHARS := "23456789TJQKA"
const SUIT_CHARS := "cdhs"


static func rank_of(card: int) -> int:
	return card % 13 + 2


static func suit_of(card: int) -> int:
	return floori(card / 13.0)


static func card_name(card: int) -> String:
	return RANK_CHARS[card % 13] + SUIT_CHARS[suit_of(card)]


static func category_of(score: int) -> int:
	return score >> 20


static func category_name(score: int) -> String:
	return CATEGORY_NAMES[score >> 20]


## Score exactly five cards.
static func eval5(cards: Array) -> int:
	var ranks: Array = []
	var suits := {}
	var counts := {}
	for c in cards:
		var r: int = rank_of(c)
		ranks.append(r)
		suits[suit_of(c)] = true
		counts[r] = counts.get(r, 0) + 1
	ranks.sort()
	ranks.reverse()  # highest first

	var is_flush: bool = suits.size() == 1

	var straight_high := 0
	if counts.size() == 5:
		if ranks[0] - ranks[4] == 4:
			straight_high = ranks[0]
		elif ranks[0] == 14 and ranks[1] == 5:
			straight_high = 5  # the wheel: A-2-3-4-5

	# groups = [[count, rank], ...] sorted by count desc, then rank desc
	var groups: Array = []
	for r in counts.keys():
		groups.append([counts[r], r])
	groups.sort_custom(func(a, b): return a[0] > b[0] or (a[0] == b[0] and a[1] > b[1]))
	var ordered: Array = []
	for g in groups:
		ordered.append(g[1])
	var shape0: int = groups[0][0]
	var shape1: int = 0
	if groups.size() > 1:
		shape1 = groups[1][0]

	var cat := 0
	var tb: Array = ranks
	if straight_high > 0 and is_flush:
		cat = 8
		tb = [straight_high]
	elif shape0 == 4:
		cat = 7
		tb = ordered
	elif shape0 == 3 and shape1 == 2:
		cat = 6
		tb = ordered
	elif is_flush:
		cat = 5
		tb = ranks
	elif straight_high > 0:
		cat = 4
		tb = [straight_high]
	elif shape0 == 3:
		cat = 3
		tb = ordered
	elif shape0 == 2 and shape1 == 2:
		cat = 2
		tb = ordered
	elif shape0 == 2:
		cat = 1
		tb = ordered
	else:
		cat = 0
		tb = ranks

	var score: int = cat
	for i in range(5):
		var v := 0
		if i < tb.size():
			v = tb[i]
		score = (score << 4) | v
	return score


## Best five-card score out of 5, 6 or 7 cards (hole cards + board).
static func best_score(cards: Array) -> int:
	var n: int = cards.size()
	var best := -1
	for a in range(0, n - 4):
		for b in range(a + 1, n - 3):
			for c in range(b + 1, n - 2):
				for d in range(c + 1, n - 1):
					for e in range(d + 1, n):
						var s: int = eval5([cards[a], cards[b], cards[c], cards[d], cards[e]])
						if s > best:
							best = s
	return best
