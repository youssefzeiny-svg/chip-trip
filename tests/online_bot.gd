extends SceneTree
## A headless player for testing the real server end to end. It logs in (or
## registers), claims the daily reward, sits at a table, calls every bet, and
## reports its account as one line starting with RESULT.
##
##   godot --headless --path . --script res://tests/online_bot.gd -- \
##         --name=Ann --password=secret1 --port=7777 --mode=play --hands=3
##
## --mode=play     play --hands hands, leave the table, report
## --mode=quitmid  play --hands hands, then vanish in the middle of the next one
## --mode=check    just log in and report (add --token=... to use a saved login)
## --mode=sitout   play 1 hand, sit out for 9 seconds (no hand may be dealt to
##                 us), sit back in, play 1 more, leave, report
## --seats=6|9  --venue=-1..3   what kind of table to ask for

const NetScript = preload("res://scripts/net/net.gd")
const Transport = preload("res://scripts/net/transport.gd")

var net
var opts := {}
var tried_register := false
var hands_done := 0
var leaving := false
var want_report := false
var profile: Dictionary = {}
var started_ms := 0
var sat_out_ms := 0
var my_seat := -1
var token := ""
var dropped := false
var saw_sitout := false
var hands_at_sitout := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s: String = str(a).trim_prefix("--")
		var kv := s.split("=", true, 1)
		opts[kv[0]] = kv[1] if kv.size() > 1 else "true"
	started_ms = Time.get_ticks_msec()

	# Same node path as the game uses: /root/Main/Net
	var main := Node.new()
	main.name = "Main"
	root.add_child(main)
	net = NetScript.new()
	net.name = "Net"
	main.add_child(net)

	net.auth_ok.connect(_on_auth_ok)
	net.auth_failed.connect(_on_auth_failed)
	net.profile_received.connect(_on_profile)
	net.joined.connect(func(_r, seat):
		print("joined seat ", seat)
		if dropped and seat == my_seat:
			print("REJOIN ok: back in seat ", seat)
		my_seat = seat)
	net.left.connect(_on_left)
	net.table_state_received.connect(_on_state)
	net.hand_result_received.connect(_on_result)
	net.error_received.connect(func(m): print("server says: ", m))
	net.daily_claimed.connect(func(amount, streak): print("daily +%d (streak %d)" % [amount, streak]))
	net.level_up.connect(func(level): print("level up -> ", level))
	net.stats_received.connect(func(st):
		print("STATS played=%d won=%d net=%d biggest=%d best=%s history=%d chips_rank=%d/%d" % [st["hands_played"], st["hands_won"], st["net"], st["biggest_pot"], st["best_hand"], st["history"].size(), st["leaderboard"]["my_chips_rank"], st["leaderboard"]["players"]])
		for e in st["history"]:
			print("  hand net=%d won=%d hand=%s how=%s hole=%s board=%d cards" % [e["net"], e["won"], e["hand"], e["how"], e["hole"], e["board"].size()])
		if opts.has("dump"):
			var f := FileAccess.open(opts["dump"], FileAccess.WRITE)
			f.store_string(JSON.stringify(st))
			f.close()
		quit(0))
	net.chat_received.connect(func(seat, who, text): print("CHAT from %s: %s" % [who, text]))
	net.emote_received.connect(func(seat, i): print("EMOTE from seat %d: %s" % [seat, ["Nice hand!", "GG", "Good luck", "Wow!", "Haha", "Ouch", "Hurry up", "Thanks"][i]]))

	var mp: MultiplayerAPI = get_multiplayer()
	mp.connected_to_server.connect(_on_connected)
	mp.connection_failed.connect(func(): _fail("connection failed"))
	mp.server_disconnected.connect(func():
		if not dropped:
			_fail("server disconnected"))
	mp.multiplayer_peer = Transport.make_client("127.0.0.1", int(opts.get("port", 7777)))


func _process(_delta: float) -> bool:
	if Time.get_ticks_msec() - started_ms > int(opts.get("limit", "120")) * 1000:
		_fail("timed out")
	if sat_out_ms > 0 and Time.get_ticks_msec() - sat_out_ms > 9000:
		sat_out_ms = 0
		if hands_done != hands_at_sitout:
			_fail("was dealt a hand while sitting out")
		print("SITOUT ok: no hands dealt while sitting out")
		opts["mode"] = "play"
		opts["hands"] = str(hands_done + 1)
		net.rpc_sit_in.rpc_id(1)
	return false


func _fail(why: String) -> void:
	print("BOTFAIL ", opts.get("name", "?"), " ", why)
	quit(1)


func _on_connected() -> void:
	if dropped:
		net.rpc_login_token.rpc_id(1, opts["name"], token)
		return
	if opts.has("token"):
		net.rpc_login_token.rpc_id(1, opts["name"], opts["token"])
	else:
		net.rpc_login.rpc_id(1, opts["name"], opts["password"], true)


func _on_auth_failed(message: String) -> void:
	if opts.get("mode", "play") != "check" and not tried_register:
		tried_register = true
		net.rpc_register.rpc_id(1, opts["name"], opts["password"], true)
		return
	_fail("auth: " + message)


func _on_auth_ok(p: Dictionary, tok: String, is_new: bool) -> void:
	var token: String = tok
	profile = p
	print("logged in new=%s token=%s" % [is_new, token])
	if token != "":
		self.token = token
	if dropped:
		return        # the server puts us back in our seat by itself
	if opts.get("mode", "play") == "check":
		_report()
		return
	if p["daily_available"]:
		net.rpc_claim_daily.rpc_id(1)
	match opts.get("mode", "play"):
		"stats":
			net.rpc_request_stats.rpc_id(1)
		"host":
			net.rpc_create_private.rpc_id(1, 6, 0, 1, 500)
			opts["mode"] = "play"
			opts["talk"] = "Hello friends, welcome to my table"
		"guest":
			var code := ""
			for _i in range(40):
				if FileAccess.file_exists(opts["codefile"]):
					code = FileAccess.get_file_as_string(opts["codefile"]).strip_edges()
					if code != "":
						break
				await create_timer(0.5).timeout
			print("joining with code ", code)
			net.rpc_join_code.rpc_id(1, code, 0)
			opts["mode"] = "play"
			opts["emote"] = "1"
		_:
			net.rpc_find_game.rpc_id(1, int(opts.get("seats", 6)), int(opts.get("venue", -1)), 1, 500)


func _on_profile(p: Dictionary) -> void:
	profile = p
	if want_report:
		_report()


func _on_state(st: Dictionary) -> void:
	var legal: Dictionary = st["legal"]
	if str(st.get("code", "")) != "" and opts.has("codefile") and not opts.has("wrote"):
		opts["wrote"] = true
		print("CODE ", st["code"], " table ", st["room_id"])
		var f := FileAccess.open(opts["codefile"], FileAccess.WRITE)
		f.store_string(str(st["code"]))
		f.close()
	if not opts.has("table_seen"):
		opts["table_seen"] = true
		print("TABLE ", st["room_id"], " private=", str(st.get("code", "")) != "")
	if opts.has("talk"):
		var t: String = opts["talk"]
		opts.erase("talk")
		net.rpc_chat.rpc_id(1, t)
	if opts.has("emote"):
		opts.erase("emote")
		net.rpc_emote.rpc_id(1, 1)
	var me: Dictionary = st["seats"][st["you"]]
	if opts.get("mode", "") == "idle":
		if bool(me["sitting_out"]) and me.has("sitout_left") and not saw_sitout:
			saw_sitout = true
			print("IDLE ok: sat out after %d hands, removal in %.0f s" % [hands_done, float(me["sitout_left"])])
		return          # never press anything
	if legal.is_empty():
		return
	if opts.get("mode", "play") == "quitmid" and hands_done >= int(opts.get("hands", 1)):
		print("vanishing mid-hand with %d chips on the table" % st["seats"][st["you"]]["stack"])
		quit(0)
		return
	if legal["check"]:
		net.rpc_action.rpc_id(1, "check", 0)
	else:
		net.rpc_action.rpc_id(1, "call", 0)


func _on_result(_res: Dictionary) -> void:
	hands_done += 1
	print("hand ", hands_done, " done")
	if opts.get("mode", "play") == "reconnect" and hands_done == 1 and not dropped:
		dropped = true
		print("dropping the connection on purpose")
		var mp: MultiplayerAPI = get_multiplayer()
		mp.multiplayer_peer.close()
		mp.multiplayer_peer = null
		await create_timer(1.5).timeout
		mp.multiplayer_peer = Transport.make_client("127.0.0.1", int(opts.get("port", 7777)))
		opts["mode"] = "play"
		opts["hands"] = "3"
		return
	if opts.get("mode", "play") == "sitout" and hands_done == 1:
		hands_at_sitout = 1
		sat_out_ms = Time.get_ticks_msec()
		net.rpc_sit_out.rpc_id(1)
	if opts.get("mode", "play") == "play" and hands_done >= int(opts.get("hands", 3)) and not leaving:
		leaving = true
		net.rpc_leave.rpc_id(1)


func _on_left(bankroll: int) -> void:
	print("left the table, wallet ", bankroll)
	if opts.get("mode", "") == "idle":
		print("KICK ok: taken off the table after sitting out")
	want_report = true   # the server sends a fresh profile right after


func _report() -> void:
	print("RESULT name=%s chips=%d xp=%d level=%d played=%d won=%d daily=%s" % [
		profile["name"], profile["chips"], profile["xp"], profile["level"],
		profile["hands_played"], profile["hands_won"], profile["daily_available"]])
	quit(0)
