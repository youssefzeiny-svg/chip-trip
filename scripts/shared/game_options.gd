extends RefCounted
## The choices a player makes before sitting down: table size, map, stakes.
## Shared by the server (which enforces them) and the menus (which show them).
## Add a stake level or a table size here and both sides pick it up.

const SIZES := [6, 9]          # "6-max" and "9-max"
const VENUE_COUNT := 4         # must match the list in client3d/venues.gd
const ANY_VENUE := -1          # "Any map"

const STAKES := [
	{"name": "Penny",  "sb": 1,   "bb": 2,   "min_buy": 40,   "max_buy": 200},
	{"name": "Micro",  "sb": 5,   "bb": 10,  "min_buy": 200,  "max_buy": 1000},
	{"name": "Low",    "sb": 25,  "bb": 50,  "min_buy": 1000, "max_buy": 5000},
	{"name": "Mid",    "sb": 100, "bb": 200, "min_buy": 4000, "max_buy": 20000},
]


## Quick reactions at the table (sent by number, shown as a bubble).
const EMOTES := ["Nice hand!", "GG", "Good luck", "Wow!", "Haha", "Ouch", "Hurry up", "Thanks"]
const CHAT_MAX := 120          # characters per chat message
## Invite codes: no 0/O or 1/I/L, so they are easy to read out loud.
const CODE_LETTERS := "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
const CODE_LENGTH := 6


static func valid_size(seats: int) -> bool:
	return SIZES.has(seats)


static func valid_venue(venue: int) -> bool:
	return venue == ANY_VENUE or (venue >= 0 and venue < VENUE_COUNT)


static func valid_stakes(index: int) -> bool:
	return index >= 0 and index < STAKES.size()


## "Micro 5/10"
static func stakes_label(index: int) -> String:
	var s: Dictionary = STAKES[index]
	return "%s %d/%d" % [s["name"], int(s["sb"]), int(s["bb"])]
