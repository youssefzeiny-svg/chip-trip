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
	net.joined.connect(func(_r, seat): print("joined seat ", seat))
	net.left.connect(_on_left)
	net.table_state_received.connect(_on_state)
	net.hand_result_received.connect(_on_result)
	net.error_received.connect(func(m): print("server says: ", m))
	net.daily_claimed.connect(func(amount, streak): print("daily +%d (streak %d)" % [amount, streak]))
	net.level_up.connect(func(level): print("level up -> ", level))

	var mp: MultiplayerAPI = get_multiplayer()
	mp.connected_to_server.connect(_on_connected)
	mp.connection_failed.connect(func(): _fail("connection failed"))
	mp.server_disconnected.connect(func(): _fail("server disconnected"))
	mp.multiplayer_peer = Transport.make_client("127.0.0.1", int(opts.get("port", 7777)))


func _process(_delta: float) -> bool:
	if Time.get_ticks_msec() - started_ms > 120000:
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


func _on_auth_ok(p: Dictionary, token: String, is_new: bool) -> void:
	profile = p
	print("logged in new=%s token=%s" % [is_new, token])
	if opts.get("mode", "play") == "check":
		_report()
		return
	if p["daily_available"]:
		net.rpc_claim_daily.rpc_id(1)
	net.rpc_find_game.rpc_id(1, int(opts.get("seats", 6)), int(opts.get("venue", -1)), 1, 500)


func _on_profile(p: Dictionary) -> void:
	profile = p
	if want_report:
		_report()


func _on_state(st: Dictionary) -> void:
	var legal: Dictionary = st["legal"]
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
	if opts.get("mode", "play") == "sitout" and hands_done == 1:
		hands_at_sitout = 1
		sat_out_ms = Time.get_ticks_msec()
		net.rpc_sit_out.rpc_id(1)
	if opts.get("mode", "play") == "play" and hands_done >= int(opts.get("hands", 3)) and not leaving:
		leaving = true
		net.rpc_leave.rpc_id(1)


func _on_left(bankroll: int) -> void:
	print("left the table, wallet ", bankroll)
	want_report = true   # the server sends a fresh profile right after


func _report() -> void:
	print("RESULT name=%s chips=%d xp=%d level=%d played=%d won=%d daily=%s" % [
		profile["name"], profile["chips"], profile["xp"], profile["level"],
		profile["hands_played"], profile["hands_won"], profile["daily_available"]])
	quit(0)
