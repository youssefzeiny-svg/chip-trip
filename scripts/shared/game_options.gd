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
## Body emotes everyone at the table sees: [gesture (pose_layer.gd), button text, chat line].
## Sent as an index, so only ever add to the end. "staredown" needs a target seat.
const GESTURES := [
	["wave", "Wave", "waves"],
	["thumbs_up", "Thumbs up", "gives a thumbs up"],
	["thumbs_down", "Thumbs down", "gives a thumbs down"],
	["clap", "Clap", "claps"],
	["dance", "Happy dance", "does a happy dance"],
	["cutthroat", "Cut-throat", "draws a thumb across the throat"],
	["staredown", "Staredown", "stares down"],
	["chip_shuffle", "Chip shuffle", "riffles some chips"],
	# motion-captured clips (ids start with mx_, see assets/mixamo)
	["mx_sitting_fist_pump", "Fist pump", "pumps a fist"],
	["mx_sitting_and_pointing", "Point", "points across the table"],
	["mx_chicken_dance", "Chicken dance", "stands up and does the chicken dance"],
	["mx_sitting_disapproval", "Disapprove", "shakes their head"],
	["mx_sitting_clap", "Applaud", "applauds"],
	["sigh", "Sigh", "sighs"],
]
## The emote wheel, clockwise from the top: [GESTURES index, mood]. Moods give
## the wedge its colour. Left OUT on purpose (they play by themselves): the
## sitting idles, "Sitting Disbelief" (when the river beats you) and the
## standing clap (when you are the favourite on the turn).
const WHEEL := [
	[0, "neutral"],    # wave
	[1, "happy"],      # thumbs up
	[12, "happy"],     # applaud
	[8, "happy"],      # fist pump
	[10, "funny"],     # chicken dance
	[9, "funny"],      # point
	[7, "funny"],      # chip shuffle
	[5, "mean"],       # cut-throat
	[2, "mean"],       # thumbs down
	[11, "sad"],       # disapprove
	[13, "sad"],       # sigh
]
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
