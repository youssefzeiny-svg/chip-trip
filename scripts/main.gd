extends Node
## Entry point. One project, several ways to start it (pass flags after "--"):
##
##   (no flag)   the online game, ready to play from the Godot editor's Play
##               button (F5). If no server is running on this computer it starts
##               one in the background (it stops itself after a minute with
##               nobody connected). Each window gets its own saved login, so
##               Debug > Customize Run Instances > 2 instances = two players.
##               (In a web browser there are no flags either: it starts online
##               and finds the server from the page address, see transport.gd.)
##   --demo      3D table OFFLINE against bots: no server. Keys 1-4 switch venues.
##   --story=N   a story-mode match OFFLINE against opponent N (1-4), for testing.
##               In the real game story mode is in the lobby menu.
##   --server    dedicated server (use with --headless)      --port=7777
##               --data=user://accounts.json   where player accounts are saved
##   --online    3D client for the real server: login screen, then the table.
##               then lobby -> table size -> map -> buy-in -> the table.
##               --address=127.0.0.1 --port=7777
##               (--address can also be a full one: wss://play.example.com/ws)
##               --name=Alice       pre-fills the login box
##               --profile=alice    keeps a separate "remember me" login, so two
##                                  windows on one computer can be two players
##   --text      the text-only debug client      --address=127.0.0.1
##               --name=Alice --password=secret  logs in (or registers) at once
##
##   Server:  godot --headless --path . -- --server --port=7777
##   Client:  godot --path . -- --online

const NetScript = preload("res://scripts/net/net.gd")
const Transport = preload("res://scripts/net/transport.gd")
const GameServerScript = preload("res://scripts/server/game_server.gd")
const DebugClientScript = preload("res://scripts/client/debug_client.gd")
const TableViewScript = preload("res://scripts/client3d/table_view.gd")
const DemoDriverScript = preload("res://scripts/client3d/demo_driver.gd")
const StoryDriverScript = preload("res://scripts/client3d/story_driver.gd")
const OnlineDriverScript = preload("res://scripts/client3d/online_driver.gd")
const AudioScript = preload("res://scripts/client3d/audio.gd")
const IntroScript = preload("res://scripts/client3d/intro.gd")

const DEFAULT_PORT := 7777


func _ready() -> void:
	var args := _parse_args()
	var port: int = int(args.get("port", DEFAULT_PORT))
	var address: String = str(args.get("address", "127.0.0.1"))
	var player_name: String = str(args.get("name", ""))
	var web_address: String = Transport.web_default_address()
	if web_address != "":
		args["online"] = "true"
		address = web_address

	if args.has("server"):
		var net = _make_net()
		_start_server(net, port, str(args.get("data", "user://accounts.json")))
		if args.has("auto"):
			_watch_idle()
	elif args.has("text"):
		var net = _make_net()
		var ui = DebugClientScript.new()
		ui.name = "DebugClient"
		ui.net = net
		ui.address = address
		ui.port = port
		ui.player_name = player_name
		ui.password = str(args.get("password", ""))
		add_child(ui)
	elif args.has("story"):
		_setup_window()
		add_child(AudioScript.new())
		var view = TableViewScript.new()
		view.name = "TableView"
		add_child(view)
		var story = StoryDriverScript.new()
		story.name = "StoryDriver"
		story.view = view
		story.level = clampi(int(args["story"]) - 1, 0, 3)
		view.action_requested.connect(story.on_action)
		view.leave_requested.connect(story.on_leave)
		view.chat_requested.connect(story.on_chat)
		view.emote_requested.connect(story.on_emote)
		view.gesture_requested.connect(story.on_gesture)
		story.finished.connect(func(won: bool):
			print("Story match over: ", "you won" if won else "you lost")
			get_tree().quit())
		add_child(story)
		view.set_ingame(true)
	elif not args.has("demo"):
		_setup_window()
		add_child(AudioScript.new())
		if not args.has("online") and web_address == "" and address == "127.0.0.1":
			_ensure_local_server(port)
		var net = _make_net()
		var view = TableViewScript.new()
		view.name = "TableView"
		add_child(view)
		var driver = OnlineDriverScript.new()
		driver.name = "OnlineDriver"
		driver.view = view
		driver.net = net
		driver.address = address
		driver.port = port
		driver.player_name = player_name
		driver.session_profile = str(args.get("profile", _claim_profile()))
		if not args.has("nointro"):
			add_child(IntroScript.new())     # the chip spins in, then fades to the start screen
		add_child(driver)
	else:
		_setup_window()
		add_child(AudioScript.new())
		var view = TableViewScript.new()
		view.name = "TableView"
		view.demo_mode = true
		add_child(view)
		var driver = DemoDriverScript.new()
		driver.name = "DemoDriver"
		driver.view = view
		add_child(driver)


## 3D windows: a 1280x720 design size that scales with the window, 60 fps cap.
## (project.godot says 900x600; this overrides it so you do not have to edit settings.)
## Started from the editor with no flags: make sure a server is listening on
## this computer, starting one in the background if the port is free.
func _ensure_local_server(port: int) -> void:
	# the server listens on every address, so test the same way
	var probe := TCPServer.new()
	if probe.listen(port, "*") != OK:
		return     # something is already listening: the server is up
	probe.stop()
	var args := PackedStringArray(["--headless", "--path", ProjectSettings.globalize_path("res://"),
			"--", "--server", "--port=%d" % port, "--auto"])
	var pid: int = OS.create_process(OS.get_executable_path(), args)
	if pid > 0:
		print("Started a local game server (process %d) on port %d" % [pid, port])
	else:
		push_error("Could not start a local game server")


## Each window started without --profile takes the first free "playerN"
## profile, so two windows on one computer are two different players with
## their own "remember me" login. A window keeps its slot by touching a lock
## file every few seconds; a lock nobody touched for 10 s is free again.
##
## In a browser, refreshing the page must not look like "a second player": the
## old page cannot tidy up its lock, which still looks fresh for 10 s. A tab
## remembers its own slot in sessionStorage (it survives a refresh, but a new
## tab starts empty and so still becomes a second player).
func _claim_profile() -> String:
	if OS.has_feature("web"):
		var saved: String = str(JavaScriptBridge.eval("window.sessionStorage.getItem('chiptrip_slot') || ''"))
		if saved.begins_with("player") and saved.substr(6).is_valid_int():
			var n: int = saved.substr(6).to_int()
			if n >= 1 and n <= 8:
				_keep_lock("user://instance_%d.lock" % n)
				return saved
	var now: int = int(Time.get_unix_time_from_system())
	for i in range(1, 9):
		var lock: String = "user://instance_%d.lock" % i
		if FileAccess.file_exists(lock) and now - int(FileAccess.get_modified_time(lock)) < 10:
			continue
		_keep_lock(lock)
		if OS.has_feature("web"):
			JavaScriptBridge.eval("window.sessionStorage.setItem('chiptrip_slot', 'player%d')" % i)
		return "player%d" % i
	return "player1"


func _keep_lock(lock: String) -> void:
	while is_inside_tree():
		var f := FileAccess.open(lock, FileAccess.WRITE)
		if f != null:
			f.store_string(str(OS.get_process_id()))
			f.close()
		await get_tree().create_timer(3.0).timeout


## A server started automatically quits after a minute with nobody connected,
## so the next Play always gets a server running the latest code.
func _watch_idle() -> void:
	var idle := 0.0
	while true:
		await get_tree().create_timer(5.0).timeout
		if multiplayer.get_peers().is_empty():
			idle += 5.0
			if idle >= 60.0:
				print("No players for a minute: the automatic server is stopping")
				get_tree().quit()
				return
		else:
			idle = 0.0


func _setup_window() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var w: Window = get_window()
	w.title = "Chip Trip"
	w.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	w.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	w.content_scale_size = Vector2i(1280, 720)
	w.min_size = Vector2i(960, 540)
	Engine.max_fps = 60
	if w.size.x < 1200:
		w.size = Vector2i(1280, 720)
		var screen: Vector2i = DisplayServer.screen_get_size()
		w.position = Vector2i(maxi(0, (screen.x - 1280) / 2), maxi(0, (screen.y - 720) / 2))


# The Net node MUST have the same name and path (/root/Main/Net) on the server
# and on every client, otherwise Godot's RPCs cannot find each other.
func _make_net():
	var net = NetScript.new()
	net.name = "Net"
	add_child(net)
	return net


func _start_server(net, port: int, data_path: String) -> void:
	var peer: MultiplayerPeer = Transport.make_server(port)
	if peer == null:
		get_tree().quit(1)
		return
	multiplayer.multiplayer_peer = peer

	var game_server = GameServerScript.new()
	game_server.name = "GameServer"
	game_server.net = net
	game_server.data_path = data_path
	var a := _parse_args()
	if a.has("sitout"):
		game_server.sitout_seconds = maxi(5, int(a["sitout"]))
	net.server = game_server
	add_child(game_server)
	print("Poker server listening on port ", port)


# Accepts "--key" and "--key=value" from both the engine args and the user args
# (the part after a bare "--"), so it also works with the editor's
# "Customize Run Instances" launch arguments.
func _parse_args() -> Dictionary:
	var known := ["server", "text", "online", "demo", "port", "name", "address", "table", "seat", "buyin",
			"password", "profile", "data", "auto", "sitout", "nointro", "story"]
	var out := {}
	var all_args: Array = []
	all_args.append_array(OS.get_cmdline_args())
	all_args.append_array(OS.get_cmdline_user_args())
	for a in all_args:
		var s: String = str(a)
		if not s.begins_with("--"):
			continue
		s = s.trim_prefix("--")
		var key := s
		var value := "true"
		if "=" in s:
			var kv := s.split("=", true, 1)
			key = kv[0]
			value = kv[1]
		if key in known:
			out[key] = value
	return out
