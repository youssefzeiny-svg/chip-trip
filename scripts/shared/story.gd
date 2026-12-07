extends RefCounted
## Story mode: four heads-up matches against computer opponents, each harder
## than the last, each in its own place. Beat one to unlock the next.
## Story chips are play chips for the match only: they never touch your
## account's chips, so playing bots cannot be used to farm the real game.
##
## Progress is saved with the player's account on the server (account_store.gd),
## so it follows them to any computer. The profile the server sends has
##   "story": {"beaten": 0..4, "wins": [per level], "losses": [per level]}

const PokerBot = preload("res://scripts/engine/poker_bot.gd")
const Wardrobe = preload("res://scripts/shared/wardrobe.gd")

const START_STACK := 2000
## A win is only rewarded if the server heard the match start at least this
## many seconds earlier (the fastest real match is a little longer than this).
const MIN_MATCH_SECONDS := 12
## Blinds go up every BLIND_EVERY hands, so a match always ends.
const BLIND_EVERY := 10
const BLINDS := [[10, 20], [15, 30], [25, 50], [40, 80], [60, 120], [100, 200], [150, 300], [250, 500]]

## Each opponent pays a reward the FIRST time you beat them: real account chips
## plus any exclusive wardrobe items (wardrobe.gd, "exclusive"). Beating them
## again pays nothing, so story mode cannot be farmed.
## Venue indices are Venues.VENUES: 0 The Vault, 1 Skyline Terrace, 2 Neon Alley, 3 Sunset Cove.
## look/equipped use the normal avatar format plus the story-only extras in
## avatar.gd (tone, tattoo, hood, earphones, chain, tie).
const LEVELS := [
	{
		"name": "Mei Lin",
		"title": "The Tourist",
		"difficulty": PokerBot.EASY,
		"venue": 3,
		"reward": {"chips": 500, "items": []},
		"blurb": "On holiday, a little nervous, calls far too much. A gentle start.",
		"think": [1.2, 2.6],
		"look": {"body": "f", "skin": 1, "hair": 0, "hair_color": 0, "beard": 0,
			"tone": [1.0, 0.93, 0.84]},
		"equipped": {"top": {"id": "longsleeve", "color": 3}, "bottom": {"id": "pants", "color": 9},
			"shoes": {"id": "sneakers", "color": 0}, "glasses": {"id": "glasses", "color": -1},
			"drink": {"id": "coffee", "color": -1}, "table": {"id": "dice", "color": -1}},
		"lines": {
			"intro": ["Oh! Is this the poker table? I only know the rules a little.", "Hi! Please go easy on me."],
			"win": ["Oh, I won? Lucky!", "Yay!", "Is that good? I think that's good."],
			"lose": ["Oh no...", "Hmm, I should have folded.", "Ahh, okay."],
			"allin": ["Um... all of it?", "I'm scared but okay!"],
			"bust_you": ["I can't believe I won! Want to try again?"],
			"bust_me": ["Well played! Good luck with the next one, they're much scarier."],
		},
		"gestures": {"win": ["clap", "wave"], "lose": ["sigh"], "intro": "wave"},
	},
	{
		"name": "Big Dre",
		"title": "The Neighbourhood King",
		"difficulty": PokerBot.MODERATE,
		"venue": 2,
		"reward": {"chips": 1000, "items": ["dre_chain"]},
		"blurb": "Runs the game under the highway. Solid and patient, punishes sloppy calls.",
		"think": [1.4, 3.0],
		"look": {"body": "m", "skin": 0, "hair": 0, "hair_color": 0, "beard": 1,
			"tone": [0.44, 0.31, 0.24], "tattoo": true, "chain": true},
		"equipped": {"top": {"id": "tank", "color": 1}, "bottom": {"id": "black_jeans", "color": -1},
			"shoes": {"id": "sneakers", "color": 0}, "hat": {"id": "backcap", "color": 1},
			"glasses": {"id": "shades", "color": -1}, "ring": {"id": "gold_ring", "color": -1},
			"drink": {"id": "beer", "color": -1}, "table": {"id": "cash", "color": -1}},
		"lines": {
			"intro": ["You lost, youngblood? This my table.", "Sit down. Let's see what you got."],
			"win": ["That's how we do it.", "Run it back, I'll take that too.", "Mmhm."],
			"lose": ["Aight, aight.", "Don't get comfortable.", "You lucky."],
			"allin": ["All of it. What you gonna do?", "Put up or shut up."],
			"bust_you": ["Come back when you grown."],
			"bust_me": ["Respect. You can play. Up on the roof they don't play nice though."],
		},
		"gestures": {"win": ["thumbs_down", "cutthroat"], "lose": ["flail"], "intro": "staredown"},
	},
	{
		"name": "Kai",
		"title": "The Prodigy",
		"difficulty": PokerBot.HARD,
		"venue": 1,
		"reward": {"chips": 2000, "items": []},
		"blurb": "Nineteen, plays online all night, raises everything. Never shuts up.",
		"think": [0.8, 2.2],
		"look": {"body": "m", "skin": 1, "hair": 2, "hair_color": 3, "beard": 0,
			"tone": [1.04, 0.96, 0.92], "hood": true, "earphones": true},
		"equipped": {"top": {"id": "longsleeve", "color": 2}, "bottom": {"id": "jeans", "color": -1},
			"shoes": {"id": "sneakers", "color": 3}, "hat": {"id": "beanie", "color": 1},
			"drink": {"id": "beer", "color": -1}, "table": {"id": "dice", "color": -1}},
		"lines": {
			"intro": ["Oh you're my opponent? Bro. This is gonna be quick.", "Hold on, let me pause my music. Okay, go."],
			"win": ["Ez.", "GG go next.", "You're kinda free ngl.", "That's a fold for 99% of players. I'm the 1%."],
			"lose": ["Bro that's so lucky.", "Literally rigged.", "Whatever, variance."],
			"allin": ["Send it.", "Call if you're not scared.", "YOLO."],
			"bust_you": ["GG. Get good. Don't cry about it."],
			"bust_me": ["...Okay you're actually good. The guy in the Vault though? Nah. Good luck."],
		},
		"gestures": {"win": ["dance", "thumbs_down"], "lose": ["flail"], "intro": "thumbs_down"},
	},
	{
		"name": "Viktor Morozov",
		"title": "The Boss",
		"difficulty": PokerBot.PRO,
		"venue": 0,
		"reward": {"chips": 5000, "items": ["boss_keys", "boss_vodka"]},
		"blurb": "Owns the Vault. Owns the people in it. Reads you like a newspaper. Do not lose.",
		"think": [1.6, 3.8],
		"look": {"body": "m", "skin": 0, "hair": 3, "hair_color": 5, "beard": 1,
			"tone": [0.98, 0.90, 0.86], "tie": [0.45, 0.04, 0.06]},
		"equipped": {"top": {"id": "longsleeve", "color": 1}, "bottom": {"id": "pants", "color": 1},
			"shoes": {"id": "dress_shoes", "color": -1}, "glasses": {"id": "aviators", "color": -1},
			"ring": {"id": "diamond_ring", "color": -1},
			"drink": {"id": "whiskey", "color": -1}, "table": {"id": "revolver", "color": -1}},
		"lines": {
			"intro": ["So. You are the one beating my friends.", "Sit. We play. Then we talk about what you owe."],
			"win": ["In my country, we call this a donation.", "Thank you.", "You play like my nephew. He is dead.", "Predictable."],
			"lose": ["Enjoy it.", "Hm. Interesting.", "You will give it back."],
			"allin": ["Everything. Like a man.", "You call, you better have it."],
			"bust_you": ["You are finished. Come back when you have more to lose."],
			"bust_me": ["...Nobody beats me in my own house. Take your money. Walk slowly."],
		},
		"gestures": {"win": ["cutthroat", "staredown"], "lose": ["staredown"], "intro": "staredown"},
	},
]


static func blinds_for(hand_number: int) -> Array:
	return BLINDS[mini((hand_number - 1) / BLIND_EVERY, BLINDS.size() - 1)]


## How many opponents this player has beaten (0..4), from their profile.
static func beaten(profile: Dictionary) -> int:
	var st: Variant = profile.get("story", {})
	if typeof(st) != TYPE_DICTIONARY:
		return 0
	return clampi(int(st.get("beaten", 0)), 0, LEVELS.size())


static func unlocked(profile: Dictionary, level: int) -> bool:
	return level >= 0 and level < LEVELS.size() and level <= beaten(profile)


## [wins, losses] against this opponent.
static func record(profile: Dictionary, level: int) -> Array:
	var st: Variant = profile.get("story", {})
	if typeof(st) != TYPE_DICTIONARY:
		return [0, 0]
	var w: Array = st.get("wins", [])
	var l: Array = st.get("losses", [])
	return [int(w[level]) if level < w.size() else 0, int(l[level]) if level < l.size() else 0]


## The same change the server makes, applied to our copy of the profile right
## away so the Story page is up to date before the server's reply arrives.
static func apply_result(profile: Dictionary, level: int, won: bool) -> void:
	var st: Dictionary = profile.get("story", {}).duplicate(true)
	var n: int = LEVELS.size()
	for k in ["wins", "losses"]:
		var arr: Array = st.get(k, [])
		while arr.size() < n:
			arr.append(0)
		st[k] = arr
	if won:
		st["wins"][level] = int(st["wins"][level]) + 1
		st["beaten"] = maxi(int(st.get("beaten", 0)), level + 1)
	else:
		st["losses"][level] = int(st["losses"][level]) + 1
	profile["story"] = st


## What beating this opponent for the first time pays, in words:
## "500 chips" or "5,000 chips + The Boss's Car Keys + Viktor's Vodka".
## secret = true keeps the item names a surprise (an opponent still locked).
static func reward_text(level: int, secret: bool = false) -> String:
	var r: Dictionary = LEVELS[level]["reward"]
	var parts: Array = []
	if int(r["chips"]) > 0:
		parts.append("%s chips" % _commas(int(r["chips"])))
	if secret and not (r["items"] as Array).is_empty():
		parts.append("exclusive items")
		return " + ".join(parts)
	for id in r["items"]:
		parts.append(str(Wardrobe.item(id).get("name", id)))
	return " + ".join(parts)


static func _commas(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out
