extends SceneTree
## Headless self-test for accounts, saving, XP and the daily reward.
##   godot --headless --path . --script res://tests/account_test.gd
## Uses its own throw-away save file; it never touches real accounts.

const AccountStore = preload("res://scripts/server/account_store.gd")
const Progression = preload("res://scripts/shared/progression.gd")

const PATH := "user://account_test.json"
const DAY := 86400

var failures := 0


func check(cond: bool, label: String) -> void:
	if cond:
		print("PASS  ", label)
	else:
		print("FAIL  ", label)
		failures += 1


func _init() -> void:
	_cleanup()
	test_progression()
	test_register_and_login()
	test_tokens()
	test_chips_and_save()
	test_daily()
	test_xp()
	test_wardrobe()
	test_stats()
	_cleanup()
	if failures == 0:
		print("ALL TESTS PASSED")
	else:
		print("%d TEST(S) FAILED" % failures)
	quit(1 if failures > 0 else 0)


func _cleanup() -> void:
	for p in [PATH, PATH + ".tmp"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)


func test_progression() -> void:
	check(Progression.level_for_xp(0) == 1, "0 XP is level 1")
	check(Progression.level_for_xp(99) == 1 and Progression.level_for_xp(100) == 2, "level 2 at 100 XP")
	check(Progression.level_for_xp(299) == 2 and Progression.level_for_xp(300) == 3, "level 3 at 300 XP")
	var p: Dictionary = Progression.progress(150)
	check(p["level"] == 2 and p["into"] == 50 and p["needed"] == 200, "progress inside a level")
	check(Progression.daily_reward(1) == 1000 and Progression.daily_reward(3) == 1500, "daily reward grows with the streak")
	check(Progression.daily_reward(50) == Progression.daily_reward(7), "daily reward is capped")


func test_register_and_login() -> void:
	var s = AccountStore.new(PATH)
	var now := 1000 * DAY
	check(not s.register("ab", "secret1", now)["ok"], "name too short is refused")
	check(not s.register("bad name!", "secret1", now)["ok"], "name with odd characters is refused")
	check(not s.register("Alice", "123", now)["ok"], "short password is refused")
	var r: Dictionary = s.register("Alice", "secret1", now)
	check(r["ok"] and r["key"] == "alice", "register works")
	check(not s.register("ALICE", "other123", now)["ok"], "same name in another case is taken")
	check(s.chips("alice") == Progression.START_CHIPS, "new account gets the starting chips")
	var text: String = JSON.stringify(s.accounts)
	check(text.find("secret1") == -1, "the password is not stored")
	check(s.login("alice", "secret1", now)["ok"], "login works (name is not case sensitive)")
	check(not s.login("Alice", "wrong00", now)["ok"], "wrong password is refused")
	check(not s.login("Nobody", "secret1", now)["ok"], "unknown account is refused")
	check(s.login("Nobody", "x", now)["error"] == s.login("Alice", "wrong00", now)["error"],
			"unknown name and wrong password give the same message")
	# 2 wrong tries on Alice so far; 3 more lock the account for a minute
	for _i in range(3):
		s.login("Alice", "wrong00", now)
	check(not s.login("Alice", "secret1", now)["ok"], "locked after 5 wrong passwords")
	check(s.login("Alice", "secret1", now + 61)["ok"], "unlocked a minute later")


func test_tokens() -> void:
	var s = AccountStore.new(PATH)
	var now := 1000 * DAY
	s.register("Bob", "hunter22", now)
	var token: String = s.issue_token("bob", now)
	check(token.length() == 64, "token issued")
	check(JSON.stringify(s.accounts).find(token) == -1, "the token itself is not stored")
	check(s.login_token("Bob", token, now + DAY)["ok"], "token logs in")
	check(not s.login_token("Bob", token.reverse(), now)["ok"], "wrong token is refused")
	check(not s.login_token("Bob", token, now + 31 * DAY)["ok"], "token expires after 30 days")
	s.revoke_token("bob", token)
	check(not s.login_token("Bob", token, now)["ok"], "token is dead after logout")


func test_chips_and_save() -> void:
	var s = AccountStore.new(PATH)
	var now := 1000 * DAY
	s.register("Cara", "password1", now)
	check(not s.to_table("cara", 999999), "cannot buy in for more than the wallet")
	check(s.to_table("cara", 500) and s.chips("cara") == 9500, "buy-in leaves the wallet")
	s.set_on_table("cara", 730)
	check(s.save_file(), "save works")

	# Server "crashes" with Cara still at the table, then starts again.
	var s2 = AccountStore.new(PATH)
	check(s2.load_file(), "load works")
	check(s2.chips("cara") == 9500 + 730, "chips left on a table come back after a restart")
	check(typeof(s2.accounts["cara"]["chips"]) == TYPE_INT, "numbers come back as whole numbers")
	check(s2.login("Cara", "password1", now)["ok"], "password still works after a reload")

	s2.to_table("cara", 1000)
	s2.cash_out("cara", 1800)
	check(s2.chips("cara") == 9230 + 1800 and s2.accounts["cara"]["on_table"] == 0, "cash-out returns the stack")


func test_daily() -> void:
	var s = AccountStore.new(PATH)
	var now := 1000 * DAY + 3600
	s.register("Dina", "password1", now)
	check(s.daily_available("dina", now), "daily reward is ready for a new account")
	var r: Dictionary = s.claim_daily("dina", now)
	check(r["ok"] and r["amount"] == 1000 and r["streak"] == 1, "first claim pays 1000")
	check(not s.claim_daily("dina", now + 3600)["ok"], "cannot claim twice in one day")
	r = s.claim_daily("dina", now + DAY)
	check(r["ok"] and r["amount"] == 1250 and r["streak"] == 2, "next day continues the streak")
	r = s.claim_daily("dina", now + 4 * DAY)
	check(r["ok"] and r["amount"] == 1000 and r["streak"] == 1, "a missed day resets the streak")
	check(s.chips("dina") == Progression.START_CHIPS + 3250, "daily chips were added")


func test_xp() -> void:
	var s = AccountStore.new(PATH)
	var now := 1000 * DAY
	s.register("Evan", "password1", now)
	check(s.add_hand("evan", false) == 0 and s.accounts["evan"]["xp"] == 10, "a hand gives 10 XP")
	check(s.add_hand("evan", true) == 0 and s.accounts["evan"]["xp"] == 45, "a win gives 25 more")
	var up := 0
	for _i in range(2):
		up = maxi(up, s.add_hand("evan", true))
	check(up == 2, "crossing 100 XP reports the level-up")
	var p: Dictionary = s.profile("evan", now)
	check(p["level"] == 2 and p["hands_played"] == 4 and p["hands_won"] == 3, "profile shows level and hand counts")
	check(not p.has("hash") and not p.has("salt") and not p.has("tokens"), "profile has no secrets in it")


func test_wardrobe() -> void:
	var s = AccountStore.new(PATH)
	var now := 1000 * DAY
	s.register("Faye", "password1", now)
	check(s.profile("faye", now)["look"]["body"] == "", "a new account has no character yet")
	check(not s.set_look("faye", {"body": "robot"})["ok"], "an unknown body is refused")
	check(s.set_look("faye", {"body": "f", "skin": 1, "hair": 99, "beard": 1})["ok"], "choosing a character works")
	var look: Dictionary = s.accounts["faye"]["look"]
	check(look["body"] == "f" and look["skin"] == 1 and look["beard"] == 0 and look["hair"] < 5, "odd look values are cleaned up")
	check(not s.equip("faye", "top", "tee", 3)["ok"], "cannot wear what you do not own")
	check(s.buy_item("faye", "tee")["ok"] and s.chips("faye") == 10000 - 300, "buying a tee costs 300 chips")
	check(not s.buy_item("faye", "tee")["ok"], "cannot buy the same item twice")
	check(not s.buy_item("faye", "cowboy")["ok"], "level-locked items are refused")
	check(not s.buy_item("faye", "nonsense")["ok"], "unknown items are refused")
	check(s.equip("faye", "top", "tee", 3)["ok"] and s.accounts["faye"]["equipped"]["top"]["color"] == 3, "wearing it in red works")
	check(not s.equip("faye", "hat", "tee", 0)["ok"], "a tee cannot go in the hat slot")
	s.buy_item("faye", "jeans")
	s.equip("faye", "bottom", "jeans", 5)
	check(s.accounts["faye"]["equipped"]["bottom"]["color"] == 8, "jeans keep their own colour")
	s.accounts["faye"]["chips"] = 100
	check(not s.buy_item("faye", "sneakers")["ok"], "cannot buy without enough chips")
	s.save_file()
	var s2 = AccountStore.new(PATH)
	s2.load_file()
	var p: Dictionary = s2.profile("faye", now)
	check(p["look"]["body"] == "f" and p["unlocked"].has("tee") and p["equipped"]["top"]["id"] == "tee"
			and typeof(p["equipped"]["top"]["color"]) == TYPE_INT, "look, wardrobe and outfit survive a reload")
	check(s2.equip("faye", "top", "", 0)["ok"] and not s2.accounts["faye"]["equipped"].has("top"), "taking a top off works")


func test_stats() -> void:
	var s = AccountStore.new(PATH)
	var now := 1000 * DAY
	s.register("Gus", "password1", now)
	s.register("Hal", "password1", now)
	s.record_hand("gus", {"time": now, "table": "T", "hole": [12, 25], "board": [1, 2, 3, 4, 5], "net": 300, "won": 450, "hand": "Two Pair", "how": "showdown"})
	s.record_hand("gus", {"time": now, "table": "T", "hole": [0, 1], "board": [], "net": -20, "won": 0, "hand": "", "how": "folded"})
	var st: Dictionary = s.stats("gus")
	check(st["net"] == 280 and st["biggest_pot"] == 450 and st["best_hand"] == "Two Pair", "stats add up across hands")
	check(st["history"].size() == 2 and st["history"][0]["how"] == "folded", "recent hands, newest first")
	for i in range(30):
		s.record_hand("gus", {"time": now, "table": "T", "hole": [], "board": [], "net": 1, "won": 0, "hand": "", "how": "folded"})
	check(s.stats("gus")["history"].size() == 20, "only the last 20 hands are kept")
	s.accounts["hal"]["chips"] = 99999
	var lb: Dictionary = s.stats("gus")["leaderboard"]
	check(lb["chips"][0]["name"] == "Hal" and lb["my_chips_rank"] == 2, "leaderboard ranks by chips")
	s.save_file()
	var s2 = AccountStore.new(PATH)
	s2.load_file()
	check(s2.stats("gus")["best_hand"] == "Two Pair" and s2.stats("gus")["history"].size() == 20, "stats survive a reload")
