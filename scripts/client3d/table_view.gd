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
signal gesture_requested(index: int, target: int)
signal quality_changed(level: int)     # the player picked a graphics quality
signal reload_requested     # demo only: refill an empty wallet
signal show_cards_requested(which: int)   # after a hand: 1 first card, 2 second, 3 both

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
const ChipRiffle = preload("res://scripts/client3d/chip_riffle.gd")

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
## Where a player's chips sit and where the pot is pushed to them, measured
## from where they sit: [metres to their right, metres in front of them].
const STACK_SPOT := Vector2(0.22, 0.56)
const RAKE_SPOT := Vector2(0.04, 0.72)
const STACK_SCALE := 0.6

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
var _allin_seen: Dictionary = {}    # seat -> hand id it last went all-in in (react once)
var _quality := 1
var _shown_preset := -1
var _pot_total := 0
var _ui
var _venue_root: Node3D
var _self_show_until_ms := 0     # your own body stays visible until then (it is doing an emote)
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
var _prev_state: Dictionary = {}
var _runout_turn_ms := 0         # all-in run-out: when the turn card lands (0 = not dealt that way)
var _runout_done_ms := 0         # an all-in board being dealt slowly: when the river lands
var _hand_over_ms := 0           # when the last hand ended (stacks wait for the pot to arrive)
var _riffles: Array = []         # [ChipRiffle, avatar] chip shuffles playing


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
	_ui.gesture_sent.connect(func(i: int, target: int): gesture_requested.emit(i, target))
	_ui.reload_pressed.connect(func(): reload_requested.emit())
	_ui.show_cards_pressed.connect(func(w: int): show_cards_requested.emit(w))
	_ui.venue_selected.connect(set_venue)
	_ui.view_selected.connect(func(i: int): _rig.set_preset(i))
	_ui.quality_selected.connect(func(i: int):
		set_quality(i)
		quality_changed.emit(_quality))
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
	_update_riffles()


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
	if Time.get_ticks_msec() < _self_show_until_ms:
		behind = false      # you are performing an emote: you want to see it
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
		_overlay.place_plate(i, hp[0], hp[1], i != _you)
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
	_talk(seat, text)
	_ui.add_chat_line(who, text, seat == _you)
	Audio.sfx("hover", 8.0)


## A body emote from someone at the table: their character does it, and a
## line in the chat log says so. Staredowns turn to face the target.
func show_gesture(seat: int, index: int, target: int) -> void:
	if index < 0 or index >= GameOptions.GESTURES.size() or seat < 0 or seat >= _seats.size():
		return
	var g: Array = GameOptions.GESTURES[index]
	var who: String = _seat_name(seat)
	var line: String = str(g[2])
	var yaw := 0.0
	if str(g[0]) == "staredown":
		if target < 0 or target >= _seats.size():
			return
		yaw = _yaw_towards(seat, target)
		line += " " + ("you" if target == _you else _seat_name(target))
	var dur: float = Avatar.clip_length(str(g[0])) if str(g[0]).begins_with("mx_") else Avatar.gesture_length(str(g[0]))
	if str(g[0]) == "mx_chicken_dance":
		dur += Avatar.clip_length("mx_sit_to_stand") + Avatar.clip_length("mx_stand_to_sit") + 0.8
	_show_self_for(seat, dur + 1.0)
	if str(g[0]) == "mx_chicken_dance":
		_standing_show(seat, "mx_chicken_dance")
	elif str(g[0]).begins_with("mx_"):
		var av: Node3D = _seats[seat]["avatar"]
		if not bool(_seats[seat].get("standing", false)) and av.pose.begins_with("sit"):
			av.set_pose("sit", 1.0, 0.3)
			av.play_clip(str(g[0]))
	else:
		_seats[seat]["avatar"].play_gesture(str(g[0]), yaw)
	if str(g[0]) == "chip_shuffle":
		_start_riffle(seat)
	_ui.add_chat_line(who, "*%s*" % line, seat == _you, true)
	Audio.sfx("hover", 6.0)


## Chips to riffle under this player's right hand for as long as the gesture lasts.
func _start_riffle(seat: int) -> void:
	var av: Node3D = _seats[seat]["avatar"]
	var r = ChipRiffle.new()
	_card_root.add_child(r)
	r.start(Avatar.gesture_length("chip_shuffle"))
	_riffles.append([r, av])
	_update_riffles()


func _update_riffles() -> void:
	for i in range(_riffles.size() - 1, -1, -1):
		var r: Node3D = _riffles[i][0]
		var av: Node3D = _riffles[i][1]
		if not is_instance_valid(r) or not is_instance_valid(av) or not r.visible:
			if is_instance_valid(r):
				r.queue_free()
			_riffles.remove_at(i)
			continue
		# on the felt (or the rail) right under the palm
		var hand: Vector3 = av.bone_probe_position("hand_r")
		var fingers: Vector3 = av.bone_probe_position("middle_01_r")
		var palm: Vector3 = hand.lerp(fingers, 0.55)
		r.global_position = Vector3(palm.x, maxf(palm.y - 0.085, TABLE_Y + 0.002), palm.z)
		r.global_rotation.y = av.global_rotation.y


func _seat_name(seat: int) -> String:
	for sv in _state.get("seats", []):
		if int(sv["i"]) == seat:
			return str(sv["name"])
	return "Seat %d" % seat


## Degrees a seated player turns (round their body) to face another seat.
func _yaw_towards(seat: int, target: int) -> float:
	var me: Node3D = _seats[seat]["avatar"]
	var them: Vector3 = (_seats[target]["root"] as Node3D).global_position
	var local: Vector3 = me.global_transform.basis.inverse() * (them - me.global_position)
	return rad_to_deg(atan2(local.x, local.z))


# ====================================================================== drama

## Someone just went all-in: they stand up and shove it all in, the screen
## flashes and says so. Once per player per hand, and not when you have just
## joined a hand already under way.
func _check_all_in(state: Dictionary, first_sync: bool) -> void:
	var hand_id: int = int(state.get("hand_id", 0))
	for sv in state.get("seats", []):
		var i: int = int(sv["i"])
		if not bool(sv.get("occupied", false)) or not bool(sv.get("all_in", false)):
			continue
		if int(_allin_seen.get(i, -1)) == hand_id:
			continue
		_allin_seen[i] = hand_id
		if not first_sync and i < _seats.size():
			_all_in_moment(i, str(sv["name"]))


func _all_in_moment(i: int, who: String) -> void:
	_overlay.flash_all_in("YOU" if i == _you else who)
	Audio.sfx("pot", 3.0)
	var av: Node3D = _seats[i]["avatar"]
	if not bool(_seats[i].get("standing", false)) and av.pose == "sit":
		av.play_gesture("shove")


## Stand up behind the chair (all-in showdowns) / sit back down.
func _stand_up(i: int) -> void:
	_show_self_for(i, 12.0)
	var d: Dictionary = _seats[i]
	var av: Node3D = d["avatar"]
	if bool(d.get("standing", false)):
		return
	var was_sitting: bool = av.pose.begins_with("sit")
	if was_sitting:
		d["sit_y"] = av.position.y
	d["standing"] = true
	var spot := Vector3(0.0, 0.0, -Avatar.SIT_BACK + 0.14)
	av.set_pose("stand", 1.0, 0.1)
	var len: float = av.play_clip("mx_sit_to_stand", 0.3, 0.3) if was_sitting else 0.0
	if len > 0.0:
		# the clip carries the hips up and forward from the chair; at its end the
		# body is handed to the standing idle, so move the anchor in step with that
		var old: Tween = d.get("move_tween", null)
		if old != null and old.is_valid():
			old.kill()
		var tw: Tween = av.create_tween()
		tw.tween_interval(len)
		tw.tween_property(av, "position", spot, 0.3)
		d["move_tween"] = tw
	else:
		_move_avatar(d, spot, 0.8)


func _sit_down(i: int) -> void:
	var d: Dictionary = _seats[i]
	var av: Node3D = d["avatar"]
	d["standing"] = false
	if av.pose.begins_with("sit"):
		return
	var seat_pos := Vector3(0.0, float(d.get("sit_y", av.seated_offset(0.50))), -Avatar.SIT_BACK)
	av.set_pose("sit", 1.0, 0.1)
	var len: float = av.play_clip("mx_stand_to_sit", 0.3, 0.35)
	if len > 0.0:
		var old: Tween = d.get("move_tween", null)
		if old != null and old.is_valid():
			old.kill()
		var tw: Tween = av.create_tween()
		tw.tween_property(av, "position", Vector3(0.0, 0.0, seat_pos.z), 0.3)
		tw.tween_property(av, "position:y", seat_pos.y, maxf(len - 0.3, 0.1))
		d["move_tween"] = tw
	else:
		_move_avatar(d, seat_pos, 0.75)


## Stand up from the chair, do a standing clip, sit back down (the chicken dance).
func _standing_show(seat: int, clip: String) -> void:
	if seat >= _seats.size():
		return
	var d: Dictionary = _seats[seat]
	if bool(d.get("show_busy", false)):
		return
	var av: Node3D = d["avatar"]
	var was_standing: bool = bool(d.get("standing", false))
	d["show_busy"] = true
	var hid: int = _last_hand
	var wait := 0.0
	if not was_standing:
		_stand_up(seat)
		wait = Avatar.clip_length("mx_sit_to_stand") + 0.35
	get_tree().create_timer(wait).timeout.connect(func():
		if not is_instance_valid(av) or hid != _last_hand:
			d["show_busy"] = false
			return
		var len: float = av.play_clip(clip, 0.3, 0.3)
		get_tree().create_timer(len + 0.2).timeout.connect(func():
			d["show_busy"] = false
			if is_instance_valid(av) and hid == _last_hand and not was_standing:
				_sit_down(seat)))


func _move_avatar(d: Dictionary, to: Vector3, seconds: float) -> void:
	var av: Node3D = d["avatar"]
	var old: Tween = d.get("move_tween", null)
	if old != null and old.is_valid():
		old.kill()
	var tw: Tween = av.create_tween()
	tw.tween_property(av, "position", to, seconds).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	d["move_tween"] = tw


## Chance each revealed hand has of winning, worked out with only the turn
## dealt (every possible river). {seat: 0..1}; empty unless the board is complete.
func _turn_equity(reveal: Dictionary, board: Array) -> Dictionary:
	var eq := {}
	if board.size() != 5 or reveal.size() < 2:
		return eq
	var used := {}
	var four: Array = board.slice(0, 4)
	for c in four:
		used[int(c)] = true
	for k in reveal.keys():
		for c in reveal[k]:
			used[int(c)] = true
	var wins := {}
	for k in reveal.keys():
		wins[int(k)] = 0.0
	var n := 0
	for r in range(52):
		if used.has(r):
			continue
		n += 1
		var best := -1
		var top: Array = []
		for k in reveal.keys():
			var sc: int = HandEvaluator.best_score(four + [r, reveal[k][0], reveal[k][1]])
			if sc > best:
				best = sc
				top = [int(k)]
			elif sc == best:
				top.append(int(k))
		for w in top:
			wins[w] += 1.0 / float(top.size())
	for k in wins.keys():
		eq[k] = float(wins[k]) / float(maxi(n, 1))
	return eq


## The hand is over: players who lost react (a sigh, a shake of the head, and
## total disbelief if the river beat them); winners who won something worth it
## celebrate once the pot is in front of them. Everyone sees the same reaction:
## it is picked from the hand number and the seat.
func _losers_react(result: Dictionary, equity: Dictionary) -> void:
	var won := {}
	for p in result.get("pots", []):
		for w in p["winners"]:
			won[int(w)] = true
	if bool(result.get("uncontested", false)):
		return
	for sv in _state.get("seats", []):
		var seat: int = int(sv["i"])
		if seat >= _seats.size() or not bool(sv.get("has_cards", false)) or won.has(seat):
			continue
		var av: Node3D = _seats[seat]["avatar"]
		_show_self_for(seat, 5.0)
		if float(equity.get(seat, 0.0)) >= 0.6 and av.play_clip("mx_sitting_disbelief") > 0.0:
			continue        # rivered
		if absi(hash([_last_hand, seat])) % 2 == 0 and av.play_clip("mx_sitting_disapproval") > 0.0:
			continue
		av.play_gesture("sigh")


func _celebrate(seat: int, amount: int, showdown: bool) -> void:
	_show_self_for(seat, 5.0)
	var bb: int = int(_state.get("big_blind", 10))
	if seat >= _seats.size() or (not showdown and amount < bb * 10):
		return
	var av: Node3D = _seats[seat]["avatar"]
	var pump: bool = absi(hash([_last_hand, seat])) % 2 == 0
	var clip: String = "mx_sitting_fist_pump" if pump else "mx_sitting_clap"
	if av.play_clip(clip) <= 0.0:
		av.play_gesture("fist_pump" if pump else "high_five")
	_overlay.show_bubble(seat, "LET'S GO!" if pump else "YES!", true)


## Your own character is hidden when the camera is right behind your head; not
## while it is acting something out.
func _show_self_for(seat: int, seconds: float) -> void:
	if seat == _you:
		_self_show_until_ms = maxi(_self_show_until_ms, Time.get_ticks_msec() + int(seconds * 1000.0))


## You (or someone) said something: the talking animation plays for about as
## long as it would take to say it.
func _talk(seat: int, text: String) -> void:
	if seat < 0 or seat >= _seats.size():
		return
	var d: Dictionary = _seats[seat]
	var av: Node3D = d["avatar"]
	if bool(d.get("standing", false)) or av.pose != "sit":
		return
	av.set_pose("sit_talk", 1.0, 0.4)
	var token: int = Time.get_ticks_msec()
	d["talk_token"] = token
	var secs: float = clampf(1.6 + float(text.length()) * 0.06, 2.0, 7.0)
	get_tree().create_timer(secs).timeout.connect(func():
		if is_instance_valid(av) and d.get("talk_token", 0) == token and av.pose == "sit_talk":
			av.set_pose("sit", 1.0, 0.5))


func show_emote(seat: int, index: int) -> void:
	var text: String = str(GameOptions.EMOTES[clampi(index, 0, GameOptions.EMOTES.size() - 1)])
	var who := ""
	for sv in _state.get("seats", []):
		if int(sv["i"]) == seat:
			who = str(sv["name"])
	if seat != _you:
		_overlay.show_bubble(seat, text, true)
	_talk(seat, text)
	_ui.add_chat_line(who, text, seat == _you, true)
	Audio.sfx("hover", 8.0)


func show_message(text: String) -> void:
	_ui.show_banner(text)


## Called by the driver every time the table changes.
func apply_state(state: Dictionary, animate: bool = true) -> void:
	if state.is_empty() or not state.has("seats"):
		return
	var prev_phase: int = int(_state.get("phase", PHASE_WAITING)) if not _state.is_empty() else PHASE_WAITING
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
		_ui.hide_show_offer()
		_winners.clear()
		_runout_done_ms = 0
		_runout_turn_ms = 0
		for i in range(_seats.size()):
			_seats[i]["stack_hold"] = false
			if bool(_seats[i].get("standing", false)):
				_sit_down(i)
	var first_sync: bool = (_last_hand == -1)
	# the hand just ended: stacks that grew wait for the pot to be raked in
	if not first_sync and int(state.get("phase", 0)) == PHASE_WAITING and prev_phase != PHASE_WAITING:
		_hand_over_ms = Time.get_ticks_msec()
		_ui.hold_bust_until_ms = _hand_over_ms + 2500   # show_result extends it
		for sv in state["seats"]:
			var i: int = int(sv["i"])
			if i < _seats.size() and bool(sv["occupied"]) and int(sv["stack"]) > int(_seats[i]["stack_shown"]) \
					and int(_seats[i]["stack_shown"]) >= 0:
				_seats[i]["stack_hold"] = true
	_last_hand = hand_id
	var anim: bool = animate and not first_sync

	# everybody was all-in and the rest of the board is still to come: keep
	# the name plates as they were (stacks, ALL-IN) until the river lands, so
	# nothing gives the ending away early
	var runout: bool = anim and int(state.get("phase", 0)) == PHASE_WAITING \
			and (state["board"] as Array).size() > _board_cards.size()
	if runout and not _prev_state.is_empty():
		_update_seats(_prev_state)
	else:
		_update_seats(state)
	_check_all_in(state, first_sync)
	_sync_hole_cards(state, anim)
	_sync_board(state, anim)
	_update_bets(state)
	_update_button(state, anim)
	_pot_total = int(state.get("pot", 0))
	_update_hand_tray(state)
	if not runout:
		_ui.set_board(state.get("board", []))
	else:
		var wait: float = float(_runout_done_ms - Time.get_ticks_msec()) / 1000.0
		get_tree().create_timer(maxf(wait, 0.0)).timeout.connect(func():
			if hand_id == _last_hand:
				_update_seats(_state))
	_prev_state = state

	var v: Dictionary = Venues.VENUES[venue_index]
	_ui.set_title("%s   |   %s   |   blinds %d/%d" % [
		v["name"], str(state.get("title", "Table")), int(state.get("small_blind", 0)), int(state.get("big_blind", 0))])
	_ui.update_actions(state)


## Called once when a hand ends. In order: cards that must be shown flip up
## (all-in: those players stand up to watch); the board finishes running out
## if it is still being dealt; losers sigh; the dealer pushes each pot to its
## winner, who rakes it into their stack; then the winner celebrates. If your
## cards are still hidden you may turn them over.
func show_result(result: Dictionary) -> void:
	var names := {}
	for sv in _state.get("seats", []):
		names[int(sv["i"])] = str(sv["name"])
	var hand_id: int = _last_hand
	var all_in: bool = bool(result.get("all_in", false))

	var reveal: Dictionary = result.get("reveal", {})
	var hands: Dictionary = result.get("hands", {})
	# hand names wait for the river when the board is still being dealt
	var running_out: bool = _runout_done_ms > Time.get_ticks_msec()
	for key in reveal.keys():
		var seat: int = int(key)
		var hand_name: String = str(hands.get(key, hands.get(seat, "")))
		_show_hole(seat, {0: reveal[key][0], 1: reveal[key][1]}, "" if running_out else hand_name)
		if all_in and seat < _seats.size():
			# a beat after the last shove, everyone still in rises to watch
			var hid: int = _last_hand
			get_tree().create_timer(1.4 + 0.18 * float(reveal.keys().find(key))).timeout.connect(func():
				if hid == _last_hand:
					_stand_up(seat))

	var lines: Array = []
	for p in result.get("pots", []):
		var winners: Array = p["winners"]
		var who: Array = []
		for w in winners:
			who.append(str(names.get(int(w), "Seat %d" % int(w))))
		var line: String = "%s wins %s" % [" & ".join(who), Overlay.fmt(int(p["amount"]))]
		if str(p.get("hand", "")) != "":
			line += " with " + str(p["hand"])
		lines.append(line)
	_pot_total = 0

	# with every hand showing: who was ahead when only the river was left?
	var equity: Dictionary = _turn_equity(reveal, _state.get("board", [])) if all_in else {}
	if not equity.is_empty() and _runout_turn_ms > Time.get_ticks_msec():
		var fav := -1
		var fav_eq := 0.0
		for k in equity.keys():
			if float(equity[k]) > fav_eq:
				fav_eq = float(equity[k])
				fav = int(k)
		if fav >= 0 and fav_eq >= 0.7 and fav < _seats.size():
			# the favourite, standing at the table, claps as the turn lands
			var now_ms: int = Time.get_ticks_msec()
			var at: float = maxf(float(_runout_turn_ms - now_ms) / 1000.0 + 0.9, 4.0)
			var river_in: float = float(_runout_done_ms - now_ms) / 1000.0 - 0.6
			var hid2: int = _last_hand
			var fav_seat: int = fav
			if at < river_in - 0.3:
				get_tree().create_timer(at).timeout.connect(func():
					var fd: Dictionary = _seats[fav_seat]
					if hid2 == _last_hand and bool(fd.get("standing", false)):
						fd["avatar"].play_clip("mx_clap_standing")
						_overlay.show_bubble(fav_seat, "Yes!", true))

	# wait for an all-in board to finish landing, then pay out
	var wait: float = maxf(0.0, float(_runout_done_ms - Time.get_ticks_msec()) / 1000.0) + 0.6
	if all_in:
		wait = maxf(wait, 4.8)     # time to stand up and look, even with the board already out
	_ui.hold_bust_until_ms = Time.get_ticks_msec() + int((wait + 6.0) * 1000.0)
	get_tree().create_timer(wait).timeout.connect(func():
		if hand_id != _last_hand:
			return
		_ui.show_banner("\n".join(lines))
		if running_out:
			for key in reveal.keys():
				_set_hand_label(int(key), str(hands.get(key, hands.get(int(key), ""))))
		var sat_down := false
		for i in range(_seats.size()):
			if bool(_seats[i].get("standing", false)):
				_sit_down(i)
				sat_down = true
		# everyone is back in their chairs before they react and the pot is raked in
		var settle: float = (Avatar.clip_length("mx_stand_to_sit") + 0.1) if sat_down else 0.0
		get_tree().create_timer(settle).timeout.connect(func():
			if hand_id != _last_hand:
				return
			_losers_react(result, equity)
			var k := 0
			for p in result.get("pots", []):
				var winners: Array = p["winners"]
				var share: int = floori(float(p["amount"]) / float(maxi(winners.size(), 1)))
				for w in winners:
					_winners[int(w)] = true
					_award(int(w), share, 0.25 * float(k), not bool(result.get("uncontested", false)))
					k += 1
			_pot_stack.set_amount(0)
			_apply_winner_plates()
			if _you >= 0 and (result.get("can_show", []) as Array).has(_you):
				_ui.offer_show()))


## The dealer pushes a pot across to the winner; they reach out and rake it
## into their stack; the stack grows when it arrives.
func _award(seat: int, amount: int, delay: float, showdown: bool) -> void:
	if seat >= _seats.size() or amount <= 0:
		return
	var hand_id: int = _last_hand
	var spot: Vector3 = _seat_spot(seat, RAKE_SPOT)
	var home: Vector3 = _seat_spot(seat, STACK_SPOT)
	var cs = ChipStack.new()
	cs.show_label = false
	_card_root.add_child(cs)
	cs.scale = Vector3.ONE * 0.8
	cs.position = POT_POS
	cs.set_amount(amount)
	var av: Node3D = _seats[seat]["avatar"]
	var tw: Tween = cs.create_tween()
	tw.tween_interval(delay)
	tw.tween_callback(Audio.sfx.bind("pot", -2.0))
	tw.tween_property(cs, "position", spot, 0.6).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func():
		if is_instance_valid(av):
			av.play_gesture("rake"))
	tw.tween_interval(0.55)          # the arms reach round it
	tw.tween_property(cs, "position", home, 0.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(func():
		Audio.sfx("win")
		cs.queue_free()
		if hand_id == _last_hand:
			_seats[seat]["stack_hold"] = false
			_show_stack(seat)
		_celebrate(seat, amount, showdown))


## Someone turned over cards they did not have to show.
func show_cards(seat: int, cards: Dictionary) -> void:
	if seat < 0 or seat >= _seats.size():
		return
	_show_hole(seat, cards, "")
	var which: String = "both cards" if cards.size() == 2 else "a card"
	_ui.add_chat_line(_seat_name(seat), "*shows %s*" % which, seat == _you, true)


## Turn a player's hole cards face up (making them if they had been mucked),
## with the hand's name above them when there is one.
func _show_hole(seat: int, cards: Dictionary, hand_name: String) -> void:
	if seat >= _seats.size():
		return
	if not _hole_cards.has(seat):
		var pair: Array = []
		for k in range(2):
			var c = CardView.new()
			_card_root.add_child(c)
			var target: Vector3 = _hole_target(seat, k)
			c.look_at_from_position(target, Vector3(0.0, target.y, 0.0), Vector3.UP)
			c.visible = false
			pair.append(c)
		_hole_cards[seat] = pair
	var pair: Array = _hole_cards[seat]
	for key in cards.keys():
		var k: int = int(key)
		if k < 0 or k > 1:
			continue
		var c = pair[k]
		c.visible = true
		c.set_value(int(cards[key]))
		if seat != _you or not c.face_up:
			c.flip(true, true)
	Audio.sfx("flip")
	_set_hand_label(seat, hand_name)


## The hand's name ("Two Pair") floating over a player's shown cards.
func _set_hand_label(seat: int, hand_name: String) -> void:
	if hand_name != "" and seat < _seats.size():
		var d: Dictionary = _seats[seat]
		var lbl: Label3D = d.get("hand_label", null)
		if lbl == null or not is_instance_valid(lbl):
			lbl = Label3D.new()
			lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			lbl.font_size = 40
			lbl.pixel_size = 0.0032
			lbl.outline_size = 12
			lbl.modulate = Color(1.0, 0.92, 0.6)
			lbl.no_depth_test = true
			_card_root.add_child(lbl)
			d["hand_label"] = lbl
		lbl.text = hand_name
		lbl.position = _on_ellipse(seat, HOLE_R, TABLE_Y + 0.22)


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

func get_quality() -> int:
	return _quality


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


## A spot on the felt measured from where a player sits: spot.x metres to
## their right, spot.y metres in front of them.
func _seat_spot(seat: int, spot: Vector2) -> Vector3:
	var root: Node3D = _seats[seat]["root"]
	var p: Vector3 = root.global_transform * Vector3(spot.x, 0.0, -Avatar.SIT_BACK - spot.y)
	return Vector3(p.x, TABLE_Y + 0.008, p.z)


## Show what a player has on the table (unless a pot is on its way to them).
func _show_stack(i: int) -> void:
	var d: Dictionary = _seats[i]
	if bool(d.get("stack_hold", false)):
		return
	var amount := 0
	var seats_arr: Array = _state.get("seats", [])
	if i < seats_arr.size() and bool(seats_arr[i]["occupied"]):
		amount = int(seats_arr[i]["stack"])
	if amount != int(d["stack_shown"]):
		d["stack_shown"] = amount
		d["stack"].set_amount(amount)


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

		# the chips they have on the table, in front of them
		var stack = ChipStack.new()
		_seat_root.add_child(stack)
		stack.show_label = false
		stack.scale = Vector3.ONE * STACK_SCALE
		stack.set_amount(0)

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
			"stack": stack, "stack_shown": -1, "stack_hold": false,
		})
		stack.position = _seat_spot(i, STACK_SPOT)
		stack.rotation.y = root.rotation.y + PI * 0.5   # columns run towards the player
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
		if act != _last_actions.get(key, "") and act != "":
			if act == "CHECK":
				Audio.sfx("check")
			_action_gesture(key, act)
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
		d["stack"].visible = occupied
		_show_stack(i)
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


## Players act with their hands: knock to check, slide chips in to bet,
## flick the cards away to fold. (All-ins have their own big moment.)
func _action_gesture(seat: int, act: String) -> void:
	if seat >= _seats.size() or bool(_seats[seat].get("standing", false)):
		return
	var av: Node3D = _seats[seat]["avatar"]
	if av.pose != "sit":
		return
	if act == "CHECK":
		av.play_gesture("check")
	elif act == "FOLD":
		av.play_gesture("fold")
	elif act.begins_with("CALL") or act.begins_with("BET") or act.begins_with("RAISE"):
		av.play_gesture("bet")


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
	# the hand is already over and cards are still coming: everybody was
	# all-in. Deal what is left a street at a time, with a pause for nerves.
	var runout: bool = animate and int(state.get("phase", 0)) == PHASE_WAITING and board.size() > first_new
	var street_at := {0: 0.0, 1: 0.0, 2: 0.0, 3: 0.0, 4: 0.0}
	if runout:
		# flop cards together, then 2 s before the turn and 2 s before the river
		var t := 1.2
		for k in range(first_new, board.size()):
			if k < 3:
				street_at[k] = t + 0.18 * float(k - first_new)
			else:
				if k > first_new:
					t += 2.0
				street_at[k] = t
		_runout_done_ms = Time.get_ticks_msec() + int((float(street_at[board.size() - 1]) + 0.6) * 1000.0)
		_runout_turn_ms = (Time.get_ticks_msec() + int(float(street_at[3]) * 1000.0)) if first_new <= 3 and board.size() == 5 else 0
	for k in range(first_new, board.size()):
		var c = CardView.new()
		_card_root.add_child(c)
		var target := Vector3(BOARD_X0 + float(k) * BOARD_DX, TABLE_Y + 0.006, BOARD_Z)
		c.position = target
		c.set_value(int(board[k]))
		if animate:
			c.position = DECK_POS
			var tw: Tween = c.create_tween()
			tw.tween_interval(float(street_at[k]) if runout else float(k - first_new) * 0.18)
			tw.tween_callback(Audio.sfx.bind("deal"))
			if runout:
				var shown: Array = board.slice(0, k + 1)
				tw.tween_callback(func(): _ui.set_board(shown))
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
			if b == 0 and shown > 0:
				_fly_chips(d["bet"].position, POT_POS, shown)   # street over: bets sweep into the pot
				Audio.sfx("pot", -3.0)
				d["bet"].set_amount(0)
			elif b > shown:
				var all_in: bool = bool(seats_arr[i]["all_in"])
				Audio.sfx("allin" if all_in else "bet")
				# the chips slide out of their stack into the bet, in time with the hand
				var bet_node: Node3D = d["bet"]
				_fly_chips(_seat_spot(i, STACK_SPOT), bet_node.position, b - shown, 0.18,
						func():
							if is_instance_valid(bet_node):
								bet_node.set_amount(int(_seats[i]["bet_shown"])))
			else:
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
		if d.has("hand_label") and is_instance_valid(d["hand_label"]):
			d["hand_label"].queue_free()
		d.erase("hand_label")
	for d in _seats:
		d["bet"].set_amount(0)
		d["bet_shown"] = 0
	if _pot_stack != null:
		_pot_stack.set_amount(0)


## A short-lived stack of chips that slides from one spot to another
## (then `landed` runs, if given).
func _fly_chips(start_pos: Vector3, end_pos: Vector3, amount: int, delay: float = 0.0, landed: Callable = Callable()) -> void:
	if amount <= 0:
		if landed.is_valid():
			landed.call()
		return
	var cs = ChipStack.new()
	cs.show_label = false
	_card_root.add_child(cs)
	cs.position = start_pos
	cs.scale = Vector3.ONE * 0.8
	cs.set_amount(amount)
	cs.visible = delay <= 0.0
	var tw: Tween = cs.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
		tw.tween_callback(func(): cs.visible = true)
	tw.tween_property(cs, "position", end_pos, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	if landed.is_valid():
		tw.tween_callback(landed)
	tw.tween_callback(cs.queue_free)
