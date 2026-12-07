extends RefCounted
## Server-side player records, kept in one JSON file.
##
## One record per account: chips, XP, hands played/won, unlocked and equipped
## items (wardrobe comes later; the fields exist now so saves stay compatible),
## daily-reward streak, and the login secrets.
##
## Secrets: passwords are never stored. We keep a random salt and a salted,
## many-times-repeated SHA-256 of the password. "Remember me" tokens are random
## strings; only their hash is stored, so a stolen save file cannot log anyone in.
##
## This class only reads and writes records. It never touches the network.

const Progression = preload("res://scripts/shared/progression.gd")
const Wardrobe = preload("res://scripts/shared/wardrobe.gd")
const HandEvaluator = preload("res://scripts/engine/hand_evaluator.gd")
const Story = preload("res://scripts/shared/story.gd")
const HISTORY_SIZE := 20         # recent hands kept per player

const VERSION := 1
const HASH_ROUNDS := 5000
const TOKEN_DAYS := 30
const MAX_TOKENS := 5            # remembered devices per account
const NAME_MIN := 3
const NAME_MAX := 16
const PASSWORD_MIN := 6
const PASSWORD_MAX := 64
const LOCK_AFTER_FAILURES := 5   # wrong passwords in a row before a short lock
const LOCK_SECONDS := 60

var path := "user://accounts.json"
var accounts: Dictionary = {}    # key (lower-case name) -> record Dictionary
var dirty := false

var _crypto := Crypto.new()
var _failures: Dictionary = {}   # key -> {"count": int, "until": unix seconds}


func _init(p_path: String = "user://accounts.json") -> void:
	path = p_path


# ------------------------------------------------------------------ load / save

## Returns true if a file was read. A missing file is fine (fresh server).
func load_file() -> bool:
	accounts = {}
	if not FileAccess.file_exists(path):
		return false
	var text: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("accounts file is unreadable, refusing to overwrite it: " + path)
		path = path + ".new"   # never clobber a file we could not understand
		return false
	var data: Dictionary = parsed
	var list: Variant = data.get("accounts", {})
	if typeof(list) != TYPE_DICTIONARY:
		return false
	var src: Dictionary = list
	for key in src.keys():
		var raw: Variant = src[key]
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = _normalize(raw)
		# Chips that were on a table when the server last stopped go back to the wallet.
		var stranded: int = rec["on_table"]
		if stranded > 0:
			rec["chips"] = int(rec["chips"]) + stranded
			rec["on_table"] = 0
			dirty = true
		accounts[str(key)] = rec
	return true


## Writes to a temporary file first, then swaps it in, so a crash half-way
## through a save can never leave a broken accounts file behind.
func save_file() -> bool:
	var tmp: String = path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("cannot write %s (error %d)" % [tmp, FileAccess.get_open_error()])
		return false
	f.store_string(JSON.stringify({"version": VERSION, "accounts": accounts}, "\t"))
	f.close()
	var dir := DirAccess.open(path.get_base_dir())
	if dir == null:
		push_error("cannot open folder of " + path)
		return false
	var err: int = dir.rename(tmp.get_file(), path.get_file())
	if err != OK:
		push_error("cannot replace %s (error %d)" % [path, err])
		return false
	dirty = false
	return true


func save_if_dirty() -> void:
	if dirty:
		save_file()


func mark_dirty() -> void:
	dirty = true


## JSON turns every number into a float; put the types back.
func _normalize(raw: Dictionary) -> Dictionary:
	var tokens: Array = []
	var raw_tokens: Variant = raw.get("tokens", [])
	if typeof(raw_tokens) == TYPE_ARRAY:
		for t in raw_tokens:
			if typeof(t) == TYPE_DICTIONARY:
				tokens.append({"hash": str(t.get("hash", "")), "expires": int(t.get("expires", 0))})
	var unlocked: Array = []
	var raw_unlocked: Variant = raw.get("unlocked", [])
	if typeof(raw_unlocked) == TYPE_ARRAY:
		for entry in raw_unlocked:
			var id: String = str(entry)
			if not Wardrobe.item(id).is_empty() and not unlocked.has(id):
				unlocked.append(id)
	var equipped: Dictionary = Wardrobe.clean_equipped(raw.get("equipped", {}), unlocked)
	return {
		"name": str(raw.get("name", "")),
		"salt": str(raw.get("salt", "")),
		"hash": str(raw.get("hash", "")),
		"chips": int(raw.get("chips", 0)),
		"on_table": int(raw.get("on_table", 0)),
		"xp": int(raw.get("xp", 0)),
		"hands_played": int(raw.get("hands_played", 0)),
		"hands_won": int(raw.get("hands_won", 0)),
		"biggest_pot": int(raw.get("biggest_pot", 0)),
		"best_hand": int(raw.get("best_hand", -1)),      # index into HandEvaluator.CATEGORY_NAMES
		"net": int(raw.get("net", 0)),                   # chips won minus lost at tables, all time
		"history": _clean_history(raw.get("history", [])),
		"look": Wardrobe.clean_look(raw.get("look", {})),
		"unlocked": unlocked,
		"equipped": equipped,
		"created": int(raw.get("created", 0)),
		"last_login": int(raw.get("last_login", 0)),
		"last_daily_day": int(raw.get("last_daily_day", -1)),
		"streak": int(raw.get("streak", 0)),
		"story": clean_story(raw.get("story", {})),
		"settings": clean_settings(raw.get("settings", {})),
		"tokens": tokens,
	}


# ------------------------------------------------------------------ names & passwords

static func key_of(p_name: String) -> String:
	return p_name.strip_edges().to_lower()


## "" if the name is fine, otherwise the reason to show the player.
static func name_problem(p_name: String) -> String:
	var n: String = p_name.strip_edges()
	if n.length() < NAME_MIN or n.length() > NAME_MAX:
		return "Name must be %d to %d characters" % [NAME_MIN, NAME_MAX]
	for i in range(n.length()):
		var c: int = n.unicode_at(i)
		var ok: bool = (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or c == 95
		if not ok:
			return "Name can only use letters, numbers and _"
	return ""


static func password_problem(password: String) -> String:
	if password.length() < PASSWORD_MIN:
		return "Password must be at least %d characters" % PASSWORD_MIN
	if password.length() > PASSWORD_MAX:
		return "Password is too long"
	return ""


func _sha(bytes: PackedByteArray) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish()


func _hash_password(password: String, salt_hex: String) -> String:
	var salt: PackedByteArray = salt_hex.hex_decode()
	var h: PackedByteArray = _sha(salt + password.to_utf8_buffer())
	for _i in range(HASH_ROUNDS):
		h = _sha(h + salt)
	return h.hex_encode()


func _hash_token(token: String) -> String:
	return _sha(token.to_utf8_buffer()).hex_encode()


## Compares every character even after a mismatch, so timing gives nothing away.
func _same(a: String, b: String) -> bool:
	if a.length() != b.length():
		return false
	var diff := 0
	for i in range(a.length()):
		diff |= a.unicode_at(i) ^ b.unicode_at(i)
	return diff == 0


# ------------------------------------------------------------------ accounts

func has_account(key: String) -> bool:
	return accounts.has(key)


## {"ok": true, "key": String} or {"ok": false, "error": String}
func register(p_name: String, password: String, now: int) -> Dictionary:
	var problem: String = name_problem(p_name)
	if problem == "":
		problem = password_problem(password)
	if problem != "":
		return {"ok": false, "error": problem}
	var key: String = key_of(p_name)
	if accounts.has(key):
		return {"ok": false, "error": "That name is already taken"}
	var salt: String = _crypto.generate_random_bytes(16).hex_encode()
	accounts[key] = {
		"name": p_name.strip_edges(),
		"salt": salt,
		"hash": _hash_password(password, salt),
		"chips": Progression.START_CHIPS,
		"on_table": 0,
		"xp": 0,
		"hands_played": 0,
		"hands_won": 0,
		"biggest_pot": 0,
		"best_hand": -1,
		"net": 0,
		"history": [],
		"look": Wardrobe.default_look(),
		"unlocked": [],
		"equipped": {},
		"created": now,
		"last_login": now,
		"last_daily_day": -1,
		"streak": 0,
		"story": clean_story({}),
		"settings": {},
		"tokens": [],
	}
	dirty = true
	return {"ok": true, "key": key}


## {"ok": true, "key": String} or {"ok": false, "error": String}
## The same message is used for "no such account" and "wrong password" on
## purpose, so nobody can use the login screen to find out which names exist.
func login(p_name: String, password: String, now: int) -> Dictionary:
	var key: String = key_of(p_name)
	var f: Dictionary = _failures.get(key, {"count": 0, "until": 0})
	if int(f["until"]) > now:
		return {"ok": false, "error": "Too many attempts. Try again in a minute"}
	var good := false
	if accounts.has(key) and password.length() <= PASSWORD_MAX:
		var rec: Dictionary = accounts[key]
		good = _same(_hash_password(password, rec["salt"]), rec["hash"])
	if not good:
		var count: int = int(f["count"]) + 1
		var until := 0
		if count >= LOCK_AFTER_FAILURES:
			count = 0
			until = now + LOCK_SECONDS
		_failures[key] = {"count": count, "until": until}
		return {"ok": false, "error": "Wrong name or password"}
	_failures.erase(key)
	accounts[key]["last_login"] = now
	dirty = true
	return {"ok": true, "key": key}


## Makes a new "remember me" token and returns it. Give it to the client once;
## only its hash stays here.
func issue_token(key: String, now: int) -> String:
	var token: String = _crypto.generate_random_bytes(32).hex_encode()
	var rec: Dictionary = accounts[key]
	var kept: Array = []
	for t in rec["tokens"]:
		if int(t["expires"]) > now:
			kept.append(t)
	kept.append({"hash": _hash_token(token), "expires": now + TOKEN_DAYS * Progression.SECONDS_PER_DAY})
	while kept.size() > MAX_TOKENS:
		kept.pop_front()
	rec["tokens"] = kept
	dirty = true
	return token


## {"ok": true, "key": String} or {"ok": false, "error": String}
func login_token(p_name: String, token: String, now: int) -> Dictionary:
	var key: String = key_of(p_name)
	if accounts.has(key) and token.length() == 64:
		var want: String = _hash_token(token)
		var rec: Dictionary = accounts[key]
		for t in rec["tokens"]:
			if int(t["expires"]) > now and _same(str(t["hash"]), want):
				rec["last_login"] = now
				dirty = true
				return {"ok": true, "key": key}
	return {"ok": false, "error": "Your saved login has expired. Please log in again"}


func revoke_token(key: String, token: String) -> void:
	if not accounts.has(key):
		return
	var want: String = _hash_token(token)
	var rec: Dictionary = accounts[key]
	var kept: Array = []
	for t in rec["tokens"]:
		if not _same(str(t["hash"]), want):
			kept.append(t)
	rec["tokens"] = kept
	dirty = true


# ------------------------------------------------------------------ chips

func chips(key: String) -> int:
	return int(accounts[key]["chips"])


## Wallet -> table. Returns false if the wallet is too small.
func to_table(key: String, amount: int) -> bool:
	var rec: Dictionary = accounts[key]
	if amount <= 0 or amount > int(rec["chips"]):
		return false
	rec["chips"] = int(rec["chips"]) - amount
	rec["on_table"] = int(rec["on_table"]) + amount
	dirty = true
	return true


## The stack this account has on a table right now (kept so a server crash
## returns it to the wallet on the next start).
func set_on_table(key: String, amount: int) -> void:
	if not accounts.has(key):
		return
	var rec: Dictionary = accounts[key]
	if int(rec["on_table"]) != amount:
		rec["on_table"] = amount
		dirty = true


## Table -> wallet, when a player stands up.
func cash_out(key: String, amount: int) -> void:
	if not accounts.has(key):
		return
	var rec: Dictionary = accounts[key]
	rec["chips"] = int(rec["chips"]) + maxi(0, amount)
	rec["on_table"] = 0
	dirty = true


# ------------------------------------------------------------------ progress

## Returns the level reached if this XP caused a level-up, otherwise 0.
static func _clean_history(raw: Variant) -> Array:
	var out: Array = []
	if typeof(raw) != TYPE_ARRAY:
		return out
	for e in raw:
		if typeof(e) != TYPE_DICTIONARY:
			continue
		var hole: Array = []
		for c in e.get("hole", []):
			hole.append(int(c))
		var board: Array = []
		for c in e.get("board", []):
			board.append(int(c))
		out.append({"time": int(e.get("time", 0)), "table": str(e.get("table", "")), "hole": hole,
			"board": board, "net": int(e.get("net", 0)), "won": int(e.get("won", 0)),
			"hand": str(e.get("hand", "")), "how": str(e.get("how", ""))})
	return out.slice(maxi(0, out.size() - HISTORY_SIZE))


## One finished hand for this player: what they held, what they made, and
## how many chips they won or lost. Keeps the last HISTORY_SIZE hands and
## the all-time records (biggest pot, best hand, net result).
func record_hand(key: String, entry: Dictionary) -> void:
	if not accounts.has(key):
		return
	var rec: Dictionary = accounts[key]
	for f in [["history", []], ["net", 0], ["biggest_pot", 0], ["best_hand", -1]]:
		if not rec.has(f[0]):
			rec[f[0]] = f[1]
	rec["history"].append(entry)
	while rec["history"].size() > HISTORY_SIZE:
		rec["history"].pop_front()
	rec["net"] = int(rec["net"]) + int(entry["net"])
	rec["biggest_pot"] = maxi(int(rec["biggest_pot"]), int(entry["won"]))
	var cat: int = HandEvaluator.CATEGORY_NAMES.find(str(entry["hand"]))
	if cat > int(rec["best_hand"]):
		rec["best_hand"] = cat
	dirty = true


## Top players by chips (wallet + on a table) and by level, and where this
## player ranks in each.
func leaderboard(key: String, count: int = 10) -> Dictionary:
	var rows: Array = []
	for k in accounts.keys():
		var r: Dictionary = accounts[k]
		rows.append({"key": k, "name": r["name"], "chips": int(r["chips"]) + int(r["on_table"]),
			"xp": int(r["xp"]), "level": Progression.level_for_xp(int(r["xp"]))})
	var by_chips: Array = rows.duplicate()
	by_chips.sort_custom(func(a, b): return a["chips"] > b["chips"])
	var by_level: Array = rows.duplicate()
	by_level.sort_custom(func(a, b): return a["xp"] > b["xp"])
	var out := {"chips": [], "level": [], "my_chips_rank": 0, "my_level_rank": 0, "players": rows.size()}
	for i in range(by_chips.size()):
		if i < count:
			out["chips"].append({"name": by_chips[i]["name"], "chips": by_chips[i]["chips"], "me": by_chips[i]["key"] == key})
		if by_chips[i]["key"] == key:
			out["my_chips_rank"] = i + 1
	for i in range(by_level.size()):
		if i < count:
			out["level"].append({"name": by_level[i]["name"], "level": by_level[i]["level"], "me": by_level[i]["key"] == key})
		if by_level[i]["key"] == key:
			out["my_level_rank"] = i + 1
	return out


## Everything the Stats screen shows for this player.
func stats(key: String) -> Dictionary:
	var rec: Dictionary = accounts[key]
	for f in [["history", []], ["net", 0], ["biggest_pot", 0], ["best_hand", -1]]:
		if not rec.has(f[0]):
			rec[f[0]] = f[1]
	var best: int = int(rec["best_hand"])
	var history: Array = rec["history"].duplicate(true)
	history.reverse()       # newest first
	return {
		"hands_played": int(rec["hands_played"]), "hands_won": int(rec["hands_won"]),
		"biggest_pot": int(rec["biggest_pot"]), "net": int(rec["net"]),
		"best_hand": HandEvaluator.CATEGORY_NAMES[best] if best >= 0 else "",
		"history": history, "leaderboard": leaderboard(key),
	}


func add_hand(key: String, won: bool) -> int:
	if not accounts.has(key):
		return 0
	var rec: Dictionary = accounts[key]
	var before: int = Progression.level_for_xp(int(rec["xp"]))
	var gain: int = Progression.XP_PER_HAND
	rec["hands_played"] = int(rec["hands_played"]) + 1
	if won:
		gain += Progression.XP_PER_WIN
		rec["hands_won"] = int(rec["hands_won"]) + 1
	rec["xp"] = int(rec["xp"]) + gain
	dirty = true
	var after: int = Progression.level_for_xp(int(rec["xp"]))
	return after if after > before else 0


func daily_available(key: String, now: int) -> bool:
	return int(accounts[key]["last_daily_day"]) < Progression.day_number(now)


## What the next claim would pay (it depends on the streak).
func next_daily_amount(key: String, now: int) -> int:
	return Progression.daily_reward(_next_streak(key, now))


func _next_streak(key: String, now: int) -> int:
	var rec: Dictionary = accounts[key]
	var today: int = Progression.day_number(now)
	if int(rec["last_daily_day"]) == today - 1:
		return int(rec["streak"]) + 1
	return 1


## {"ok": true, "amount": int, "streak": int} or {"ok": false, "error": String}
func claim_daily(key: String, now: int) -> Dictionary:
	if not daily_available(key, now):
		return {"ok": false, "error": "You already claimed today's reward"}
	var rec: Dictionary = accounts[key]
	var streak: int = _next_streak(key, now)
	var amount: int = Progression.daily_reward(streak)
	rec["streak"] = streak
	rec["last_daily_day"] = Progression.day_number(now)
	rec["chips"] = int(rec["chips"]) + amount
	dirty = true
	return {"ok": true, "amount": amount, "streak": streak}


# ------------------------------------------------------------------ look & wardrobe

## Body, skin and hair. Free, and can be changed any time.
func set_look(key: String, raw: Variant) -> Dictionary:
	var look: Dictionary = Wardrobe.clean_look(raw)
	if look["body"] == "":
		return {"ok": false, "error": "Choose a character first"}
	accounts[key]["look"] = look
	dirty = true
	return {"ok": true}


## Buy an item with chips. {"ok": true} or {"ok": false, "error": String}
func buy_item(key: String, id: String) -> Dictionary:
	var it: Dictionary = Wardrobe.item(id)
	if it.is_empty():
		return {"ok": false, "error": "No such item"}
	var rec: Dictionary = accounts[key]
	if rec["unlocked"].has(id):
		return {"ok": false, "error": "You already own that"}
	if it.has("exclusive"):
		return {"ok": false, "error": "%s can't be bought. %s." % [it["name"], it["exclusive"]]}
	if Progression.level_for_xp(int(rec["xp"])) < int(it["level"]):
		return {"ok": false, "error": "%s unlocks at level %d" % [it["name"], int(it["level"])]}
	if int(rec["chips"]) < int(it["price"]):
		return {"ok": false, "error": "Not enough chips for %s" % it["name"]}
	rec["chips"] = int(rec["chips"]) - int(it["price"])
	rec["unlocked"].append(id)
	dirty = true
	return {"ok": true}


## Wear an owned item in its slot (id "" takes the slot off). The colour can
## be changed freely on items that come in colours.
func equip(key: String, slot: String, id: String, color: int) -> Dictionary:
	if not Wardrobe.SLOTS.has(slot):
		return {"ok": false, "error": "No such slot"}
	var rec: Dictionary = accounts[key]
	if id == "":
		rec["equipped"].erase(slot)
		dirty = true
		return {"ok": true}
	var it: Dictionary = Wardrobe.item(id)
	if it.is_empty() or it["slot"] != slot:
		return {"ok": false, "error": "No such item"}
	if not rec["unlocked"].has(id):
		return {"ok": false, "error": "You do not own that"}
	rec["equipped"][slot] = {"id": id, "color": Wardrobe.color_index(it, color)}
	dirty = true
	return {"ok": true}


## What other players at the table may see of this account.
func appearance(key: String) -> Dictionary:
	if not accounts.has(key):
		return {"look": Wardrobe.default_look(), "equipped": {}}
	var rec: Dictionary = accounts[key]
	return {"look": rec["look"].duplicate(), "equipped": rec["equipped"].duplicate(true)}


## Everything a player may know about their own account. No secrets in here.
func profile(key: String, now: int) -> Dictionary:
	var rec: Dictionary = accounts[key]
	var p: Dictionary = Progression.progress(int(rec["xp"]))
	return {
		"name": rec["name"],
		"chips": int(rec["chips"]),
		"xp": int(rec["xp"]),
		"level": int(p["level"]),
		"xp_into": int(p["into"]),
		"xp_needed": int(p["needed"]),
		"hands_played": int(rec["hands_played"]),
		"hands_won": int(rec["hands_won"]),
		"look": rec["look"].duplicate(),
		"unlocked": rec["unlocked"].duplicate(),
		"equipped": rec["equipped"].duplicate(true),
		"daily_available": daily_available(key, now),
		"daily_amount": next_daily_amount(key, now),
		"streak": int(rec["streak"]),
		"story": rec["story"].duplicate(true),
		"settings": rec["settings"].duplicate(),
	}


# ------------------------------------------------------------------ story mode and settings

## Story progress: how many opponents beaten (they unlock in order), and
## wins / losses against each. Story matches use match chips only, so this
## never touches the account's real chips.
static func clean_story(raw: Variant) -> Dictionary:
	var n: int = Story.LEVELS.size()
	var out := {"beaten": 0, "wins": [], "losses": []}
	for i in range(n):
		out["wins"].append(0)
		out["losses"].append(0)
	if typeof(raw) != TYPE_DICTIONARY:
		return out
	out["beaten"] = clampi(int(raw.get("beaten", 0)), 0, n)
	var started: Variant = raw.get("started", null)
	if typeof(started) == TYPE_ARRAY and started.size() == 2:
		out["started"] = [clampi(int(started[0]), 0, n - 1), int(started[1])]
	for k in ["wins", "losses"]:
		var arr: Variant = raw.get(k, [])
		if typeof(arr) == TYPE_ARRAY:
			for i in range(mini(n, arr.size())):
				out[k][i] = maxi(0, int(arr[i]))
	return out


## The player sat down against this opponent (now = unix seconds). Kept
## with the account so a win can be checked against it, even across a
## reconnect or a server restart.
func story_start(key: String, level: int, now: int) -> void:
	var st: Dictionary = accounts[key]["story"]
	if level < 0 or level >= Story.LEVELS.size() or level > int(st["beaten"]):
		return
	st["started"] = [level, now]
	mark_dirty()


## A finished story match. Only an unlocked opponent can be played, so
## progress can only ever go up one level at a time. The first win against
## each opponent pays its reward (Story.LEVELS[level]["reward"]), but only if
## the match was started at least Story.MIN_MATCH_SECONDS earlier.
## {"ok": true, "reward": {"chips": int, "items": [ids]} (empty if none)}
func story_result(key: String, level: int, won: bool, now: int) -> Dictionary:
	var rec: Dictionary = accounts[key]
	var st: Dictionary = rec["story"]
	if level < 0 or level >= Story.LEVELS.size():
		return {"ok": false, "error": "No such opponent"}
	if level > int(st["beaten"]):
		return {"ok": false, "error": "That opponent is still locked"}
	var started: Array = st.get("started", [])
	st.erase("started")             # one start, one result
	var reward := {}
	if won:
		if level == int(st["beaten"]):
			if started.size() != 2 or int(started[0]) != level or now - int(started[1]) < Story.MIN_MATCH_SECONDS:
				mark_dirty()
				return {"ok": false, "error": "That win could not be checked. Play the match again."}
			var r: Dictionary = Story.LEVELS[level]["reward"]
			rec["chips"] = int(rec["chips"]) + int(r["chips"])
			for id in r["items"]:
				if not rec["unlocked"].has(id):
					rec["unlocked"].append(id)
			reward = {"chips": int(r["chips"]), "items": (r["items"] as Array).duplicate()}
		st["wins"][level] = int(st["wins"][level]) + 1
		st["beaten"] = maxi(int(st["beaten"]), level + 1)
	else:
		st["losses"][level] = int(st["losses"][level]) + 1
	mark_dirty()
	return {"ok": true, "reward": reward}


## Settings that follow the player to any computer. Only known keys, in range.
static func clean_settings(raw: Variant) -> Dictionary:
	var out := {}
	if typeof(raw) != TYPE_DICTIONARY:
		return out
	for k in ["music", "ambience", "effects"]:
		if raw.has(k):
			out[k] = clampf(float(raw[k]), 0.0, 1.0)
	if raw.has("muted"):
		out["muted"] = bool(raw["muted"])
	if raw.has("quality"):
		out["quality"] = clampi(int(raw["quality"]), 0, 3)
	return out


func save_settings(key: String, raw: Variant) -> void:
	var clean: Dictionary = clean_settings(raw)
	if clean != accounts[key]["settings"]:
		accounts[key]["settings"] = clean
		mark_dirty()
