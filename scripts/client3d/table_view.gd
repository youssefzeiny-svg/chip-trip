extends Node3D
## The 3D poker table. It ONLY DISPLAYS state and reports button presses:
##   apply_state(state)   state = the dictionary the server sends (see game_server.gd)
##   show_result(result)  end-of-hand result dictionary from the server
##   action_requested     the player pressed fold / check / call / raise / allin
## Where the state comes from (offline demo or the real server) does not matter
## here, so the same scene works for both.

signal action_requested(action: String, amount: int)
signal leave_requested
signal rebuy_requested(amount: int)
signal sit_in_requested
signal sit_out_requested
signal chat_requested(text: String)
signal emote_requested(index: int)
signal reload_requested     # demo only: refill an empty wallet

const Venues = preload("res://scripts/client3d/venues.gd")
const CardView = preload("res://scripts/client3d/card_view.gd")
const ChipStack = preload("res://scripts/client3d/chip_stack.gd")
const TableUI = preload("res://scripts/client3d/table_ui.gd")
const CameraRig = preload("res://scripts/client3d/camera_rig.gd")
const Overlay = preload("res://scripts/client3d/overlay.gd")
const HandEvaluator = preload("res://scripts/engine/hand_evaluator.gd")
const Avatar = preload("res://scripts/client3d/avatar.gd")
const Wardrobe = preload("res://scripts/shared/wardrobe.gd")
const TableProps = preload("res://scripts/client3d/table_props.gd")
const FeltShader = preload("res://scripts/client3d/felt.gdshader")
const Audio = preload("res://scripts/client3d/audio.gd")
const GameOptions = preload("res://scripts/shared/game_options.gd")

const PHASE_WAITING := 0

# Layout (metres). The felt surface is at TABLE_Y.
const TABLE_Y := 0.80
const SEAT_R := Vector2(2.45, 1.62)    # where chairs/players stand (x, z radii of an ellipse)
const HOLE_R := Vector2(1.30, 0.74)    # where each player's hole cards lie
const BET_R := Vector2(0.92, 0.50)     # where each player's current bet sits
const BTN_R := Vector2(1.20, 0.66)     # dealer button
const PROP_R := Vector2(1.40, 0.80)    # a player's drink and table item, either side of their cards
const PROP_SIDE := 0.36                # how far left/right of the cards (metres)
const BOARD_Z := -0.12
const BOARD_X0 := -0.60
const BOARD_DX := 0.30
const DECK_POS := Vector3(-1.05, TABLE_Y + 0.03, -0.12)
const POT_POS := Vector3(0.0, TABLE_Y + 0.01, 0.32)

const SHIRTS := [
	Color(0.80, 0.25, 0.25), Color(0.25, 0.50, 0.85), Color(0.30, 0.70, 0.40),
	Color(0.90, 0.70, 0.20), Color(0.60, 0.35, 0.75), Color(0.90, 0.50, 0.25),
	Color(0.25, 0.70, 0.75), Color(0.75, 0.40, 0.55), Color(0.55, 0.55, 0.60),
]

var venue_index := 0
var demo_mode := false      # shows the venue picker and enables keys 1-4

var _camera: Camera3D
var _rig
var _overlay
var _key_light: SpotLight3D
var _winners: Dictionary = {}
var _quality := 1
var _shown_preset := -1
var _pot_total := 0
var _ui
var _venue_root: Node3D
var _self_hidden := false       # your own body, hidden while the camera is right behind it
var _overhead_hidden := false    # lamps over the table, hidden while looking down past them
var _table_root: Node3D
var _seat_root: Node3D
var _card_root: Node3D
var _pot_stack
var _button: MeshInstance3D
var _seats: Array = []             # one Dictionary per seat (see _build_seats)
var _hole_cards: Dictionary = {}   # seat index -> [CardView, CardView]
var _board_cards: Array = []
var _state: Dictionary = {}
var _you := -1
var _num_seats := 0
var _last_hand := -1
var _time := 0.0
var _button_placed := false


func _ready() -> void:
	_rig = CameraRig.new()
	add_child(_rig)
	_camera = _rig.camera

	_card_root = Node3D.new()
	add_child(_card_root)

	# 2D things that follow 3D positions (nameplates, bets, pot) sit under the HUD
	var ol_layer := CanvasLayer.new()
	ol_layer.layer = 5
	add_child(ol_layer)
	_overlay = Overlay.new()
	ol_layer.add_child(_overlay)

	_ui = TableUI.new()
	add_child(_ui)
	_ui.setup_venues(Venues.names(), demo_mode)
	_ui.action_pressed.connect(func(a: String, amt: int): action_requested.emit(a, amt))
	_ui.leave_pressed.connect(func(): leave_requested.emit())
	_ui.rebuy_pressed.connect(func(amt: int): rebuy_requested.emit(amt))
	_ui.sit_in_pressed.connect(func(): sit_in_requested.emit())
	_ui.sit_out_pressed.connect(func(): sit_out_requested.emit())
	_ui.chat_sent.connect(func(t: String): chat_requested.emit(t))
	_ui.emote_sent.connect(func(i: int): emote_requested.emit(i))
	_ui.reload_pressed.connect(func(): reload_requested.emit())
	_ui.venue_selected.connect(set_venue)
	_ui.view_selected.connect(func(i: int): _rig.set_preset(i))
	_ui.quality_selected.connect(set_quality)
	_ui.allow_reload = demo_mode

	set_venue(venue_index)
	set_quality(_quality)
	if demo_mode:
		Audio.set_menu(false)     # the demo starts straight at the table


func _process(delta: float) -> void:
	_time += delta
	if _rig.preset_index() != _shown_preset:
		_shown_preset = _rig.preset_index()
		_ui.select_view(_shown_preset)
	_update_overlay()
	_update_overhead()
	_update_self()


## Your own character sits at the table like everyone else and stays in view
## as you move the camera round. It steps aside only when the camera is right
## behind your head (zoomed in close), where it would fill the screen.
func _update_self() -> void:
	if _you < 0 or _you >= _seats.size():
		return
	var seat: Vector3 = (_seats[_you]["root"] as Node3D).global_position
	var cam: Vector3 = _camera.global_position
	var to_seat := Vector2(seat.x, seat.z)
	var to_cam := Vector2(cam.x, cam.z)
	var head: Vector3 = seat + Vector3(0.0, 1.25, 0.0)
	var behind: bool = cam.distance_to(head) < 2.4 and to_cam.length() > 0.5 \
			and absf(rad_to_deg(to_seat.angle_to(to_cam))) < 50.0
	if behind == _self_hidden:
		return
	_self_hidden = behind
	var occupied: bool = _state.has("seats") and bool(_state["seats"][_you]["occupied"])
	_seats[_you]["avatar"].visible = occupied and not behind


## From above, the lamps hanging over the table would cover the cards: hide
## them (their light stays on) while the camera looks down from above them.
func _update_overhead() -> void:
	var v: Dictionary = Venues.VENUES[venue_index]
	var hide: bool = _rig.pitch() > 50.0 and _camera.global_position.y > float(v.get("overhead_y", 99.0))
	if hide == _overhead_hidden:
		return
	_overhead_hidden = hide
	if _venue_root == null:
		return
	for n in get_tree().get_nodes_in_group("overhead"):
		if n is Node3D and _venue_root.is_ancestor_of(n):
			(n as Node3D).visible = not hide


## Put the 2D nameplates, bet amounts and pot on top of their 3D positions.
func _update_overlay() -> void:
	var acting: int = int(_state.get("to_act", -1))
	var frac: float = _ui.timer_fraction()
	for i in range(_seats.size()):
		var d: Dictionary = _seats[i]
		if d["ring"].visible:
			d["ring_mat"].emission_energy_multiplier = 1.6 + 0.9 * sin(_time * 6.0)
		var stop: Sprite3D = d["stop"]
		if stop.visible:
			# hologram: a gentle bob, a slow pulse and a flicker now and then
			stop.position.y = 1.62 + sin(_time * 2.0 + float(i)) * 0.03
			var flick: float = 0.65 if fmod(_time * 1.7 + float(i), 5.0) < 0.06 else 1.0
			stop.modulate.a = (0.68 + 0.14 * sin(_time * 3.0 + float(i))) * flick
			if Engine.get_process_frames() % 20 == 0:
				var txt := "AWAY" if d.get("away", false) else "SITTING OUT"
				if int(d["sitout_deadline"]) > 0:
					var left: int = maxi(0, int(ceil(float(int(d["sitout_deadline"]) - Time.get_ticks_msec()) / 1000.0)))
					txt += "  %d:%02d" % [left / 60, left % 60]
				_overlay.set_action_text(i, txt)
		var hp: Array = _project(d["head"])
		_overlay.place_plate(i, hp[0], hp[1] and i != _you)
		_overlay.set_timer(i, frac if i == acting else -1.0)
		var bp: Array = hp if i != _you else _project(d["head"] - Vector3(0.0, 0.45, 0.0))
		_overlay.set_bet(i, int(d["bet_shown"]), bp[0], bp[1])
	_overlay.set_pot(_pot_total)


## [screen position, is it in front of the camera and on screen]
func _project(world: Vector3) -> Array:
	if _camera.is_position_behind(world):
		return [Vector2.ZERO, false]
	var p: Vector2 = _camera.unproject_position(world)
	var rect: Rect2 = get_viewport().get_visible_rect().grow(60.0)
	return [p, rect.has_point(p)]


func _unhandled_key_input(event: InputEvent) -> void:
	if not demo_mode:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var idx: int = event.keycode - KEY_1
		if idx >= 0 and idx < Venues.VENUES.size():
			set_venue(idx)


# ====================================================================== public API

func set_venue(index: int) -> void:
	venue_index = clampi(index, 0, Venues.VENUES.size() - 1)
	Audio.set_venue(venue_index)
	_ui.select_venue(venue_index)
	_free_node(_venue_root)
	_venue_root = Node3D.new()
	_venue_root.name = "Venue"
	add_child(_venue_root)
	Venues.build(venue_index, _venue_root)
	var vd: Dictionary = Venues.VENUES[venue_index]
	_rig.set_bounds(vd.get("cam_min", Vector3(-1000, -1000, -1000)), vd.get("cam_max", Vector3(1000, 1000, 1000)))
	_overhead_hidden = false
	_build_table()
	_apply_quality_to_scene()
	# re-draw whatever is currently happening, in the new surroundings
	_clear_cards()
	_free_node(_seat_root)
	_seat_root = null
	_seats.clear()
	_last_hand = -1
	if not _state.is_empty():
		apply_state(_state, false)


## False while the lobby screens cover the table, so Esc does not open the
## in-game menu behind them.
func set_ingame(on: bool) -> void:
	Audio.set_menu(not on)
	_ui.menu_enabled = on
	visible = on                  # the 3D table: not drawn behind the menus
	_ui.visible = on
	for c in get_children():
		if c is CanvasLayer:
			(c as CanvasLayer).visible = on
	if not on:
		_ui.close_menu()


## Someone at the table said something: a bubble over them and a log line.
func show_chat(seat: int, who: String, text: String) -> void:
	if seat != _you:
		_overlay.show_bubble(seat, text, false)
	_ui.add_chat_line(who, text, seat == _you)
	Audio.sfx("hover", 8.0)


func show_emote(seat: int, index: int) -> void:
	var text: String = str(GameOptions.EMOTES[clampi(index, 0, GameOptions.EMOTES.size() - 1)])
	var who := ""
	for sv in _state.get("seats", []):
		if int(sv["i"]) == seat:
			who = str(sv["name"])
	if seat != _you:
		_overlay.show_bubble(seat, text, true)
	_ui.add_chat_line(who, text, seat == _you, true)
	Audio.sfx("hover", 8.0)


func show_message(text: String) -> void:
	_ui.show_banner(text)


## Called by the driver every time the table changes.
func apply_state(state: Dictionary, animate: bool = true) -> void:
	if state.is_empty() or not state.has("seats"):
		return
	# Online, the server says which map this table is on.
	var want_venue: int = int(state.get("venue", venue_index))
	if want_venue != venue_index and want_venue >= 0 and want_venue < Venues.VENUES.size():
		_state = {}
		set_venue(want_venue)
	_state = state
	var n: int = state["seats"].size()
	var you: int = int(state.get("you", -1))
	if _seats.is_empty() or n != _num_seats or you != _you:
		_num_seats = n
		_you = you
		_clear_cards()
		_build_seats()
		_last_hand = -1

	var hand_id: int = int(state.get("hand_id", 0))
	if _last_hand != -1 and hand_id != _last_hand:
		_clear_cards()          # a new hand: sweep the old cards away
		Audio.sfx("shuffle")
		_ui.clear_banner()
		_winners.clear()
	var first_sync: bool = (_last_hand == -1)
	_last_hand = hand_id
	var anim: bool = animate and not first_sync

	_update_seats(state)
	_sync_hole_cards(state, anim)
	_sync_board(state, anim)
	_update_bets(state)
	_update_button(state, anim)
	_pot_total = int(state.get("pot", 0))
	_update_hand_tray(state)
	_ui.set_board(state.get("board", []))

	var v: Dictionary = Venues.VENUES[venue_index]
	_ui.set_title("%s   |   %s   |   blinds %d/%d" % [
		v["name"], str(state.get("title", "Table")), int(state.get("small_blind", 0)), int(state.get("big_blind", 0))])
	_ui.update_actions(state)


## Called once when a hand ends: reveal cards, send chips to the winners.
func show_result(result: Dictionary) -> void:
	var names := {}
	for sv in _state.get("seats", []):
		names[int(sv["i"])] = str(sv["name"])

	var reveal: Dictionary = result.get("reveal", {})
	for key in reveal.keys():
		var seat: int = int(key)
		if seat != _you and _hole_cards.has(seat):
			var pair: Array = _hole_cards[seat]
			var vals: Array = reveal[key]
			for k in range(2):
				pair[k].set_value(vals[k])
				pair[k].flip(true, true)

	var lines: Array = []
	for p in result.get("pots", []):
		var winners: Array = p["winners"]
		var share: int = floori(float(p["amount"]) / float(maxi(winners.size(), 1)))
		var who: Array = []
		for w in winners:
			var wi: int = int(w)
			_winners[wi] = true
			who.append(str(names.get(wi, "Seat %d" % wi)))
			_fly_chips(POT_POS, _on_ellipse(wi, HOLE_R, TABLE_Y + 0.01), share)
			Audio.sfx("win")
		var line: String = "%s wins %d" % [" & ".join(who), int(p["amount"])]
		if str(p.get("hand", "")) != "":
			line += " with " + str(p["hand"])
		lines.append(line)
	_pot_stack.set_amount(0)
	_pot_total = 0
	_ui.show_banner("\n".join(lines))
	_apply_winner_plates()


func _apply_winner_plates() -> void:
	var seats_arr: Array = _state.get("seats", [])
	for i in range(mini(_seats.size(), seats_arr.size())):
		var sv: Dictionary = seats_arr[i]
		_overlay.update_plate(i, {
			"occupied": sv["occupied"], "name": str(sv["name"]), "stack": int(sv["stack"]),
			"all_in": bool(sv["all_in"]), "folded": bool(sv["folded"]),
			"sitting_out": bool(sv["sitting_out"]), "dealer": false,
			"action": "WINNER" if _winners.has(i) else "", "acting": false,
			"winner": _winners.has(i), "timer": -1.0,
		})


## Your two cards in the HUD, plus a plain-words description of what you hold.
func _update_hand_tray(state: Dictionary) -> void:
	var seats_arr: Array = state["seats"]
	var hole: Array = state.get("hole", [])
	var waiting: bool = int(state.get("phase", 0)) == PHASE_WAITING
	if _you < 0 or _you >= seats_arr.size() or hole.size() != 2 or waiting or not seats_arr[_you]["in_hand"]:
		_ui.set_hand([], "", false)
		return
	_ui.set_hand(hole, _hand_text(hole, state.get("board", [])), bool(seats_arr[_you]["folded"]))


func _hand_text(hole: Array, board: Array) -> String:
	if board.size() >= 3:
		var cards: Array = hole.duplicate()
		cards.append_array(board)
		return HandEvaluator.category_name(HandEvaluator.best_score(cards))
	var r0: int = int(hole[0]) % 13
	var r1: int = int(hole[1]) % 13
	if r0 == r1:
		return "Pocket pair"
	if floori(int(hole[0]) / 13.0) == floori(int(hole[1]) / 13.0):
		return "Suited"
	return "Offsuit"


# ====================================================================== quality

func set_quality(level: int) -> void:
	_quality = clampi(level, 0, 3)     # 0 Low, 1 Medium, 2 High, 3 Ultra
	_ui.select_quality(_quality)
	var vp: Viewport = get_viewport()
	vp.scaling_3d_scale = 0.75 if _quality == 0 else 1.0
	# MSAA was the single most expensive setting; screen-space smoothing does
	# nearly as well for a fraction of the cost
	vp.msaa_3d = Viewport.MSAA_2X if _quality == 3 else Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA if _quality >= 2 else (
			Viewport.SCREEN_SPACE_AA_FXAA if _quality == 1 else Viewport.SCREEN_SPACE_AA_DISABLED)
	# ambient occlusion (soft contact shadows): half resolution, cheap preset
	# Ultra: full-resolution, higher quality shading effects; High: the cheap versions
	var ultra: bool = _quality == 3
	RenderingServer.environment_set_ssao_quality(
			RenderingServer.ENV_SSAO_QUALITY_MEDIUM if ultra else RenderingServer.ENV_SSAO_QUALITY_VERY_LOW,
			not ultra, 0.5, 2, 50.0, 300.0)
	# bounce light at half resolution, updated over a few frames: same look, much cheaper
	RenderingServer.gi_set_use_half_resolution(not ultra)
	RenderingServer.environment_set_ssil_quality(
			RenderingServer.ENV_SSIL_QUALITY_MEDIUM if ultra else RenderingServer.ENV_SSIL_QUALITY_LOW,
			not ultra, 0.5, 2, 50.0, 300.0)
	RenderingServer.environment_set_sdfgi_frames_to_converge(RenderingServer.ENV_SDFGI_CONVERGE_IN_5_FRAMES)
	RenderingServer.environment_set_sdfgi_frames_to_update_light(RenderingServer.ENV_SDFGI_UPDATE_LIGHT_IN_8_FRAMES)
	RenderingServer.environment_set_volumetric_fog_volume_size(96 if ultra else 64, 48 if ultra else 32)
	_apply_quality_to_scene()


func _apply_quality_to_scene() -> void:
	var rich: bool = _quality >= 1
	if _key_light != null and is_instance_valid(_key_light):
		_key_light.shadow_enabled = rich
	if _venue_root == null or not is_instance_valid(_venue_root):
		return
	for c in _venue_root.get_children():
		if c is WorldEnvironment:
			var env: Environment = (c as WorldEnvironment).environment
			if env != null:
				env.glow_enabled = rich
				env.fog_enabled = rich and env.fog_density > 0.0
				env.ssao_enabled = _quality >= 2      # soft contact shadows: High and Ultra
				env.ssr_enabled = false
				# High: light really bounces (walls light the room, the felt
				# tints nearby faces), plus haze in the lamp beams where wanted
				# SDFGI (full bounce light) hangs the GPU on Apple M1 / Metal: never use it
				env.sdfgi_enabled = false
				env.sdfgi_use_occlusion = true
				env.sdfgi_cascades = 2
				env.sdfgi_min_cell_size = 0.15
				env.sdfgi_energy = 0.9
				env.ssil_enabled = _quality >= 2      # cheap screen-space bounce light
				env.volumetric_fog_enabled = _quality >= 2 and bool(env.get_meta("volumetric", false))
		elif c is DirectionalLight3D:
			var sun: DirectionalLight3D = c
			sun.shadow_enabled = rich
			# shadows only where they matter: around the table
			sun.directional_shadow_max_distance = 18.0
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		elif c.has_method("set_density"):
			c.set_density(mini(_quality, 2))   # fewer background people on Low
	# the few lamps marked for it cast shadows on High
	for l in _venue_root.find_children("*", "Light3D", true, false):
		if l.has_meta("hq_shadow"):
			(l as Light3D).shadow_enabled = _quality >= 2


# ====================================================================== layout helpers

func _slot(seat: int) -> int:
	return posmod(seat - maxi(_you, 0), maxi(_num_seats, 1))


func _angle(seat: int) -> float:
	return PI * 0.5 + TAU * float(_slot(seat)) / float(maxi(_num_seats, 1))


## Point on an ellipse for a seat. Your own seat is always at the bottom, nearest the camera.
func _on_ellipse(seat: int, r: Vector2, y: float = 0.0) -> Vector3:
	var a: float = _angle(seat)
	return Vector3(r.x * cos(a), y, r.y * sin(a))


func _tangent(seat: int, r: Vector2) -> Vector3:
	var a: float = _angle(seat)
	return Vector3(-r.x * sin(a), 0.0, r.y * cos(a)).normalized()


func _hole_target(seat: int, k: int) -> Vector3:
	var base: Vector3 = _on_ellipse(seat, HOLE_R, TABLE_Y + 0.006)
	return base + _tangent(seat, HOLE_R) * ((float(k) - 0.5) * 0.21)


func _free_node(n: Node) -> void:
	if n != null and is_instance_valid(n):
		if n.get_parent() != null:
			n.get_parent().remove_child(n)
		n.queue_free()


func _ellipse_disc(parent: Node3D, y: float, height: float, rx: float, rz: float, color: Color, rough: float, metal: float, material: Material = null) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = height
	cm.radial_segments = 48
	mi.mesh = cm
	mi.scale = Vector3(rx, 1.0, rz)
	mi.position = Vector3(0.0, y, 0.0)
	mi.material_override = material if material != null else Venues.mat(color, rough, metal)
	parent.add_child(mi)


## The padded rail: a soft round tube following the oval of the table.
func _rail(parent: Node3D, rx: float, rz: float, tube: float, y: float, m: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var around := 96
	var sides := 16
	for i in range(around):
		for j in range(sides):
			for corner in [[0, 0], [1, 0], [1, 1], [0, 0], [1, 1], [0, 1]]:
				var a: float = TAU * float(i + corner[0]) / float(around)
				var b: float = TAU * float(j + corner[1]) / float(sides)
				var c := Vector3(cos(a) * rx, 0.0, sin(a) * rz)
				# outward direction of the oval at this point
				var out := Vector3(cos(a) * rz, 0.0, sin(a) * rx).normalized()
				var n: Vector3 = out * cos(b) + Vector3.UP * sin(b)
				st.set_normal(n)
				st.set_uv(Vector2(float(i + corner[0]) / float(around) * 12.0, float(j + corner[1]) / float(sides)))
				st.add_vertex(c + n * Vector3(tube, tube * 0.8, tube))
	st.generate_tangents()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = m
	mi.position = Vector3(0, y, 0)
	parent.add_child(mi)


# ====================================================================== building the scene

func _build_table() -> void:
	_free_node(_table_root)
	_table_root = Node3D.new()
	_table_root.name = "Table"
	add_child(_table_root)
	var v: Dictionary = Venues.VENUES[venue_index]

	var model_path: String = str(v.get("table_model", ""))
	if model_path != "" and ResourceLoader.exists(model_path):
		var scene: PackedScene = load(model_path)
		_table_root.add_child(scene.instantiate())
	else:
		# built table: walnut racetrack, felt with a betting line, padded
		# leather rail all the way round, wooden apron and pedestal
		var rim_col: Color = v["rim"]
		var wood: StandardMaterial3D = Venues.tex_mat("black_walnut_veneer_01", rim_col.lightened(0.45), 1.0, 0.45)
		var leather: StandardMaterial3D = Venues.tex_mat("leather_red_02", Color(0.16, 0.10, 0.08), 0.5, 0.75)
		_ellipse_disc(_table_root, TABLE_Y - 0.09, 0.16, 1.84, 1.20, rim_col, 0.6, 0.0, wood)
		var felt := ShaderMaterial.new()
		felt.shader = FeltShader
		felt.set_shader_parameter("felt_color", v["felt"])
		var weave: Texture2D = load("res://assets/textures/fabric_pattern_07_nor.jpg") if ResourceLoader.exists("res://assets/textures/fabric_pattern_07_nor.jpg") else null
		if weave != null:
			felt.set_shader_parameter("weave", weave)
			felt.set_shader_parameter("has_weave", true)
		_ellipse_disc(_table_root, TABLE_Y - 0.05, 0.10, 1.62, 0.98, v["felt"], 0.95, 0.0, felt)
		_rail(_table_root, 1.80, 1.16, 0.095, TABLE_Y + 0.02, leather)
		# a quiet logo printed in the felt
		var logo := Label3D.new()
		logo.text = "CHIP TRIP"
		logo.font_size = 64
		logo.pixel_size = 0.004
		logo.modulate = Color(1, 1, 1, 0.10)
		logo.outline_size = 0
		logo.rotation_degrees = Vector3(-90, 0, 0)
		logo.position = Vector3(0.0, TABLE_Y + 0.002, 0.55)
		_table_root.add_child(logo)
		Venues.cyl(_table_root, Vector3(0, (TABLE_Y - 0.17) * 0.5, 0), 0.38, TABLE_Y - 0.17, wood)
		Venues.cyl(_table_root, Vector3(0, 0.035, 0), 0.85, 0.07, wood)

	# key light over the table so cards and chips always read well
	var spot := SpotLight3D.new()
	_key_light = spot
	spot.light_color = v["light_color"]
	spot.light_energy = v["light_energy"]
	spot.spot_range = 9.0
	spot.spot_angle = 55.0
	spot.shadow_enabled = true
	spot.position = Vector3(0.0, 4.0, 0.3)
	spot.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	_table_root.add_child(spot)

	# deck, pot and dealer button
	var deck := MeshInstance3D.new()
	var dm := BoxMesh.new()
	dm.size = Vector3(0.18, 0.05, 0.25)
	deck.mesh = dm
	deck.material_override = Venues.mat(CardView.BACK_COLOR, 0.5)
	deck.position = Vector3(DECK_POS.x, TABLE_Y + 0.025, DECK_POS.z)
	_table_root.add_child(deck)

	_pot_stack = ChipStack.new()
	_pot_stack.show_label = false      # the pot amount is shown by the 2D pill
	_table_root.add_child(_pot_stack)
	_pot_stack.position = POT_POS
	_pot_stack.set_amount(0)

	_button = MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.07
	bm.bottom_radius = 0.07
	bm.height = 0.02
	_button.mesh = bm
	_button.material_override = Venues.mat(Color(0.95, 0.95, 0.9), 0.4)
	var d_label := Label3D.new()
	d_label.text = "D"
	d_label.font_size = 40
	d_label.pixel_size = 0.0025
	d_label.modulate = Color(0.1, 0.1, 0.1)
	d_label.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	d_label.position = Vector3(0.0, 0.012, 0.0)
	_button.add_child(d_label)
	_button.visible = false
	_table_root.add_child(_button)
	_button_placed = false


func _build_seats() -> void:
	_free_node(_seat_root)
	_seat_root = Node3D.new()
	_seat_root.name = "Seats"
	add_child(_seat_root)
	_seats.clear()
	var v: Dictionary = Venues.VENUES[venue_index]
	var chair_path: String = str(v.get("chair_model", ""))
	var rim_col: Color = v["rim"]
	var chair_mat: StandardMaterial3D = Venues.tex_mat("leather_red_02", Color(0.35, 0.18, 0.14), 0.5, 0.8)

	for i in range(_num_seats):
		var pos: Vector3 = _on_ellipse(i, SEAT_R)
		var root := Node3D.new()
		_seat_root.add_child(root)
		root.look_at_from_position(pos, Vector3(0.0, 0.0, 0.0), Vector3.UP)   # local -Z faces the table

		# chair (stand-in primitives, or your own model)
		if chair_path != "" and ResourceLoader.exists(chair_path):
			var model_name: String = chair_path.get_file().get_basename().trim_suffix("_1k")
			Venues.model(root, model_name, Vector3.ZERO, 180.0, 0.98)   # models face +Z; the table is at -Z
		else:
			Venues.box(root, Vector3(0, 0.46, 0), Vector3(0.55, 0.08, 0.55), chair_mat)
			Venues.box(root, Vector3(0, 0.80, 0.29), Vector3(0.55, 0.62, 0.07), chair_mat)
			Venues.cyl(root, Vector3(0, 0.21, 0), 0.05, 0.42, chair_mat)
			Venues.cyl(root, Vector3(0, 0.02, 0), 0.30, 0.04, chair_mat)

		# the player: a real character model, seated, facing the table
		var avatar = Avatar.new()
		avatar.pose = "sit"
		root.add_child(avatar)
		avatar.rotation.y = PI          # the model faces +Z, the table is at -Z
		avatar.position = Vector3(0.0, 0.04, -Avatar.SIT_BACK)   # hips over the seat

		# glowing ring on the floor when it is this player's turn
		var ring := MeshInstance3D.new()
		var rm := CylinderMesh.new()
		rm.top_radius = 0.62
		rm.bottom_radius = 0.62
		rm.height = 0.01
		ring.mesh = rm
		var ring_mat := Venues.mat(Color(0.3, 1.0, 0.5), 0.5, 0.0, 1.6)
		ring.material_override = ring_mat
		ring.position = Vector3(0.0, 0.015, 0.0)
		ring.visible = false
		root.add_child(ring)

		# this player's current bet, on the felt
		var bet = ChipStack.new()
		_seat_root.add_child(bet)
		bet.position = _on_ellipse(i, BET_R, TABLE_Y + 0.008)
		bet.show_label = false
		bet.set_amount(0)

		# a hovering stop sign, shown while this player sits out
		var stop := Sprite3D.new()
		stop.texture = Overlay.stop_texture()
		stop.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		stop.pixel_size = 0.0017
		stop.shaded = false
		stop.transparent = true
		stop.modulate = Color(1, 1, 1, 0.82)
		stop.no_depth_test = false
		stop.position = Vector3(0.0, 1.62, 0.0)
		stop.visible = false
		root.add_child(stop)

		# their drink and table item from the wardrobe, on the felt in front of them
		var props := Node3D.new()
		_seat_root.add_child(props)
		props.visible = false

		_seats.append({
			"props": props, "props_key": "",
			"stop": stop, "sitout_deadline": 0,
			"root": root, "avatar": avatar, "look_key": "",
			"head": pos + Vector3(0.0, 2.0, 0.0),
			"ring": ring, "ring_mat": ring_mat,
			"bet": bet, "bet_shown": 0,
		})
	_overlay.build(_num_seats)


# ====================================================================== state -> visuals

## Put a player's drink (to one side of their cards) and table item (the other
## side) on the felt. Rebuilt only when what they have out changes.
func _place_props(i: int, outfit: Dictionary) -> void:
	var d: Dictionary = _seats[i]
	var ids: Array = []
	for slot in Wardrobe.TABLE_SLOTS:
		var e: Variant = outfit.get(slot, null)
		ids.append(str(Wardrobe.item(str(e.get("id", ""))).get("prop", "")) if typeof(e) == TYPE_DICTIONARY else "")
	var key: String = ",".join(ids)
	if key == d["props_key"]:
		return
	d["props_key"] = key
	var holder: Node3D = d["props"]
	for c in holder.get_children():
		c.queue_free()
	var base: Vector3 = _on_ellipse(i, PROP_R, TABLE_Y + 0.002)
	var side: Vector3 = _tangent(i, PROP_R)
	var facing: float = atan2(-base.x, -base.z) + PI      # +Z of the prop points at its owner
	for k in range(ids.size()):
		if ids[k] == "":
			continue
		var n: Node3D = TableProps.build(ids[k])
		holder.add_child(n)
		n.position = base + side * (PROP_SIDE if k == 0 else -PROP_SIDE)
		n.rotation.y = facing + (0.3 if k == 0 else -0.4)


var _last_actions: Dictionary = {}

func _update_seats(state: Dictionary) -> void:
	var seats_arr: Array = state["seats"]
	# a knock on the table when someone checks
	for sv in seats_arr:
		var act: String = str(sv.get("last_action", ""))
		var key: int = int(sv["i"])
		if act != _last_actions.get(key, "") and act == "CHECK":
			Audio.sfx("check")
		_last_actions[key] = act
	var to_act: int = int(state.get("to_act", -1))
	var button: int = int(state.get("button", -1))
	var waiting: bool = int(state.get("phase", 0)) == PHASE_WAITING
	for i in range(_num_seats):
		var sv: Dictionary = seats_arr[i]
		var d: Dictionary = _seats[i]
		var occupied: bool = sv["occupied"]
		d["avatar"].visible = occupied and not (i == _you and _self_hidden)
		d["ring"].visible = occupied and i == to_act
		var folded: bool = sv["folded"]
		if occupied:
			# Online the server says what each player looks like; offline the
			# bots get a made-up look. Only rebuild when it actually changes.
			var look: Dictionary = sv.get("look", {})
			var outfit: Dictionary = sv.get("equipped", {})
			if str(look.get("body", "")) == "":
				var made_up: Dictionary = _demo_look(i, str(sv["name"]))
				look = made_up["look"]
				outfit = made_up["equipped"]
			var key: String = JSON.stringify([look, outfit])
			if key != d["look_key"]:
				d["look_key"] = key
				d["avatar"].set_look(look, outfit)
				d["avatar"].position.y = d["avatar"].seated_offset(0.50)
			d["avatar"].set_dim(1.0 if folded else 0.0)
			_place_props(i, outfit)
		d["props"].visible = occupied
		var out: bool = occupied and bool(sv["sitting_out"])
		d["stop"].visible = out and i != _you
		d["sitout_deadline"] = 0
		if out and sv.has("sitout_left"):
			d["sitout_deadline"] = Time.get_ticks_msec() + int(float(sv["sitout_left"]) * 1000.0)
		d["away"] = bool(sv.get("away", false))
		_overlay.update_plate(i, {
			"occupied": occupied,
			"name": str(sv["name"]),
			"stack": int(sv["stack"]),
			"all_in": bool(sv["all_in"]),
			"folded": folded,
			"sitting_out": bool(sv["sitting_out"]),
			"dealer": i == button and not waiting,
			"action": str(sv.get("last_action", "")) if not waiting else "",
			"acting": i == to_act,
			"winner": _winners.has(i),
			"timer": -1.0,
		})


## A stable, varied look for a player who has none (demo bots, or someone who
## has not picked a character): the same name always gets the same look.
func _demo_look(seat: int, player_name: String) -> Dictionary:
	var h: int = absi(hash(player_name)) + seat * 7
	var body: String = Wardrobe.BODIES[h % 2]
	var look := {"body": body, "skin": (h / 2) % 2, "hair": (h / 4) % Wardrobe.HAIR[body].size(),
		"hair_color": (h / 16) % 5, "beard": (h / 64) % 2}
	var tops: Array = ["tee", "longsleeve", "tank", "tee"]
	var bottoms: Array = ["jeans", "pants", "shorts", "black_jeans"]
	var outfit := {
		"top": {"id": tops[(h / 3) % tops.size()], "color": (h / 5) % Wardrobe.PALETTE.size()},
		"bottom": {"id": bottoms[(h / 7) % bottoms.size()], "color": (h / 11) % Wardrobe.PALETTE.size()},
		"shoes": {"id": "sneakers", "color": (h / 13) % Wardrobe.PALETTE.size()},
	}
	if (h / 17) % 3 == 0:
		outfit["glasses"] = {"id": ["glasses", "shades", "aviators"][(h / 19) % 3], "color": -1}
	if (h / 23) % 3 != 0:
		var hats: Array = Wardrobe.items_in("hat")
		outfit["hat"] = {"id": hats[(h / 29) % hats.size()]["id"], "color": (h / 31) % Wardrobe.PALETTE.size()}
	if (h / 37) % 3 != 0:
		var drinks: Array = Wardrobe.items_in("drink")
		outfit["drink"] = {"id": drinks[(h / 41) % drinks.size()]["id"], "color": -1}
	if (h / 43) % 2 == 0:
		var things: Array = Wardrobe.items_in("table")
		outfit["table"] = {"id": things[(h / 47) % things.size()]["id"], "color": -1}
	return {"look": look, "equipped": outfit}


func _sync_hole_cards(state: Dictionary, animate: bool) -> void:
	var seats_arr: Array = state["seats"]
	var hole: Array = state.get("hole", [])
	var in_hand := 0
	for sv in seats_arr:
		if sv["has_cards"]:
			in_hand += 1
	var order := 0
	for i in range(_num_seats):
		var has: bool = seats_arr[i]["has_cards"]
		if has and not _hole_cards.has(i):
			var pair: Array = []
			for k in range(2):
				var c = CardView.new()
				_card_root.add_child(c)
				var target: Vector3 = _hole_target(i, k)
				c.look_at_from_position(target, Vector3(0.0, target.y, 0.0), Vector3.UP)
				if i == _you:
					c.scale = Vector3(1.2, 1.2, 1.2)
					if hole.size() == 2:
						c.set_value(int(hole[k]))
				if animate:
					c.position = DECK_POS
					var delay: float = (float(k) * float(in_hand) + float(order)) * 0.10
					var tw: Tween = c.create_tween()
					tw.tween_interval(delay)
					tw.tween_callback(Audio.sfx.bind("deal", -4.0 if i != _you else 0.0))
					tw.tween_property(c, "position", target, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
					if i == _you:
						tw.tween_callback(c.flip.bind(true, true))
				else:
					if i == _you:
						c.flip(true, false)
				pair.append(c)
			_hole_cards[i] = pair
			order += 1
		elif not has and _hole_cards.has(i):
			_muck(i)


func _muck(seat: int) -> void:
	var pair: Array = _hole_cards[seat]
	_hole_cards.erase(seat)
	Audio.sfx("muck")
	for c in pair:
		var tw: Tween = c.create_tween()
		tw.tween_property(c, "position", DECK_POS, 0.3)
		tw.tween_callback(c.queue_free)


func _sync_board(state: Dictionary, animate: bool) -> void:
	var board: Array = state["board"]
	while _board_cards.size() > board.size():
		_free_node(_board_cards.pop_back())
	var first_new: int = _board_cards.size()
	for k in range(first_new, board.size()):
		var c = CardView.new()
		_card_root.add_child(c)
		var target := Vector3(BOARD_X0 + float(k) * BOARD_DX, TABLE_Y + 0.006, BOARD_Z)
		c.position = target
		c.set_value(int(board[k]))
		if animate:
			c.position = DECK_POS
			var tw: Tween = c.create_tween()
			tw.tween_interval(float(k - first_new) * 0.18)
			tw.tween_callback(Audio.sfx.bind("deal"))
			tw.tween_property(c, "position", target, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			tw.tween_callback(c.flip.bind(true, true))
		else:
			c.flip(true, false)
		_board_cards.append(c)


func _update_bets(state: Dictionary) -> void:
	var waiting: bool = int(state.get("phase", 0)) == PHASE_WAITING
	var seats_arr: Array = state["seats"]
	var total_bets := 0
	for i in range(_num_seats):
		var b: int = 0
		if not waiting:
			b = int(seats_arr[i]["bet"])
		total_bets += b
		var d: Dictionary = _seats[i]
		var shown: int = d["bet_shown"]
		if b != shown:
			if b == 0 and shown > 0 and not waiting:
				_fly_chips(d["bet"].position, POT_POS, shown)   # street over: bets sweep into the pot
				Audio.sfx("pot", -3.0)
			elif b > shown:
				var all_in: bool = bool(seats_arr[i]["all_in"])
				Audio.sfx("allin" if all_in else "bet")
			d["bet"].set_amount(b)
			d["bet_shown"] = b
	if not waiting:
		_pot_stack.set_amount(maxi(0, int(state.get("pot", 0)) - total_bets))


func _update_button(state: Dictionary, animate: bool) -> void:
	var b: int = int(state.get("button", -1))
	if b < 0 or b >= _num_seats:
		_button.visible = false
		return
	_button.visible = true
	var target: Vector3 = _on_ellipse(b, BTN_R, TABLE_Y + 0.012) + _tangent(b, BTN_R) * 0.42
	if animate and _button_placed:
		var tw: Tween = _button.create_tween()
		tw.tween_property(_button, "position", target, 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	else:
		_button.position = target
	_button_placed = true


func _clear_cards() -> void:
	for pair in _hole_cards.values():
		for c in pair:
			_free_node(c)
	_hole_cards.clear()
	for c in _board_cards:
		_free_node(c)
	_board_cards.clear()
	for d in _seats:
		d["bet"].set_amount(0)
		d["bet_shown"] = 0
	if _pot_stack != null:
		_pot_stack.set_amount(0)


## A short-lived stack of chips that slides from one spot to another.
func _fly_chips(start_pos: Vector3, end_pos: Vector3, amount: int) -> void:
	if amount <= 0:
		return
	var cs = ChipStack.new()
	cs.show_label = false
	_card_root.add_child(cs)
	cs.position = start_pos
	cs.set_amount(amount)
	var tw: Tween = cs.create_tween()
	tw.tween_property(cs, "position", end_pos, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(cs.queue_free)
