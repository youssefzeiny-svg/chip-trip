extends Node3D
## Background life for a venue. venues.gd describes the place (where people
## can walk, where the seats, the bar, the kitchen door and the entrance are)
## and this node runs everyone in it:
##
## - Guests arrive at an entrance, walk to a free seat (diner chair, bar or
##   slot stool, side poker table), stay a while, get up and leave. The venue
##   keeps refilling to its target crowd.
## - Waiters take orders at tables, collect drinks at the bar or kitchen pass,
##   carry them over, put them down in front of the guests, and now and then
##   disappear through the kitchen door.
## - Strollers wander between points of interest, stop to watch or chat.
## - Passers-by cross from one end of a lane to the other (quays, streets).
## - Static staff (dealers, bartender, cook, pianist) work in place.
## - Cars, boats and blinking lights for the scenery.
##
## Walking uses a grid path-finder (AStarGrid2D) over the floor, with the
## tables, counters and walls marked as blocked.
##
## Frame-rate budget: crowd size follows quality (set_density): Low 35 %,
## Medium 70 %, High 100 %. Staff marked importance 0 always show.

const Avatar = preload("res://scripts/client3d/avatar.gd")
const Wardrobe = preload("res://scripts/shared/wardrobe.gd")

const CELL := 0.5
const SERVE_DIST := 0.75     # waiters stand this far from the seat they serve

var rng := RandomNumberGenerator.new()

# --- the floor
var _floor_y := 0.0
var _grid: AStarGrid2D
var _origin := Vector2.ZERO          # world x,z of grid cell (0, 0)
var _blocks: Array = []              # [type, a, b, c] until build()

# --- places
var _seats: Array = []               # {"pos", "yaw", "top", "kind", "group", "taken", "drink"}
var _spots: Dictionary = {}          # name -> {"pos", "yaw"}
var _interest: Array = []            # {"pos", "yaw", "pose"} where strollers stop
var _entrances: Array = []           # spot names guests arrive / leave by
var _pickups: Array = []             # spot names where waiters collect drinks
var _kitchen := ""                   # spot name of the kitchen door (waiters vanish here)
var _doors: Array = []               # {"hinge", "pos", "open"}

# --- people
var _agents: Array = []              # see _new_agent()
var _target_guests := 0
var _target_strollers := 0
var _density := 2
var _statics: Array = []             # {"avatar", "importance", "carry", "smoke"}
var _lanes: Array = []               # passer-by lanes {"a", "b", "y", "width", "count", "role", "agents"}

# --- scenery
var _movers: Array = []
var _bobbers: Array = []
var _blinkers: Array = []
var _spinners: Array = []            # {"node", "speed"}
var _drink_mat: StandardMaterial3D

var _time := 0.0
var _frame := 0
var _walker_pos := PackedVector3Array()   # where everyone walking is, this frame
var _walker_ids: Array = []
var _built := false
## No waiters here (street food): guests get their bowl / drink as they sit.
var auto_serve := false


func _init() -> void:
	name = "Ambient"
	rng.seed = 1234
	_drink_mat = StandardMaterial3D.new()
	_drink_mat.albedo_color = Color(0.95, 0.75, 0.35, 0.8)
	_drink_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_drink_mat.roughness = 0.05
	_drink_mat.metallic_specular = 0.9


# ====================================================================== describing the place

## The walkable floor: a rectangle in x/z at height y.
func set_floor(rect: Rect2, y: float = 0.0) -> void:
	_floor_y = y
	_origin = rect.position
	_grid = AStarGrid2D.new()
	_grid.region = Rect2i(0, 0, int(ceil(rect.size.x / CELL)), int(ceil(rect.size.y / CELL)))
	_grid.cell_size = Vector2(CELL, CELL)
	_grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_EUCLIDEAN
	_grid.update()


## Mark furniture people must walk around. Centre and size in x/z.
func block_rect(center: Vector3, size: Vector2, margin: float = 0.25) -> void:
	_mark(Rect2(center.x - size.x * 0.5 - margin, center.z - size.y * 0.5 - margin,
			size.x + margin * 2.0, size.y + margin * 2.0), func(_p: Vector2) -> bool: return true)


func block_circle(center: Vector3, radius: float, margin: float = 0.25) -> void:
	var r: float = radius + margin
	var c := Vector2(center.x, center.z)
	_mark(Rect2(c.x - r, c.y - r, r * 2.0, r * 2.0), func(p: Vector2) -> bool: return p.distance_to(c) <= r)


func block_ellipse(center: Vector3, rx: float, rz: float, margin: float = 0.25) -> void:
	var a: float = rx + margin
	var b: float = rz + margin
	var c := Vector2(center.x, center.z)
	_mark(Rect2(c.x - a, c.y - b, a * 2.0, b * 2.0),
			func(p: Vector2) -> bool: return pow((p.x - c.x) / a, 2.0) + pow((p.y - c.y) / b, 2.0) <= 1.0)


func _mark(area: Rect2, inside: Callable) -> void:
	if _grid == null:
		return
	var x0: int = int(floor((area.position.x - _origin.x) / CELL))
	var y0: int = int(floor((area.position.y - _origin.y) / CELL))
	var x1: int = int(ceil((area.end.x - _origin.x) / CELL))
	var y1: int = int(ceil((area.end.y - _origin.y) / CELL))
	for gx in range(x0, x1 + 1):
		for gy in range(y0, y1 + 1):
			var id := Vector2i(gx, gy)
			if not _grid.is_in_boundsv(id):
				continue
			var p: Vector2 = _origin + Vector2(gx + 0.5, gy + 0.5) * CELL
			if inside.call(p):
				_grid.set_point_solid(id, true)


## A seat someone can come and sit on. `pos` is the seat's centre on the
## floor, `yaw` the way the sitter faces, `top` the seat height.
## kind: "chair", "stool", "slot", "poker"; group: the table it belongs to
## (waiters serve groups; -1 = not served).
func add_seat(pos: Vector3, yaw_deg: float, top: float, kind: String, group: int = -1) -> void:
	_seats.append({"pos": pos, "yaw": yaw_deg, "top": top, "kind": kind, "group": group,
		"taken": null, "drink": null})


func add_spot(spot_name: String, pos: Vector3, yaw_deg: float = 0.0) -> void:
	_spots[spot_name] = {"pos": pos, "yaw": yaw_deg}


func add_entrance(spot_name: String, pos: Vector3, yaw_deg: float = 0.0) -> void:
	add_spot(spot_name, pos, yaw_deg)
	_entrances.append(spot_name)


func add_pickup(spot_name: String, pos: Vector3, yaw_deg: float) -> void:
	add_spot(spot_name, pos, yaw_deg)
	_pickups.append(spot_name)


## The kitchen door: waiters sometimes walk through it and come back later.
## `hinge` is the door node (it swings open when someone is near).
func set_kitchen(pos: Vector3, yaw_deg: float, hinge: Node3D = null) -> void:
	add_spot("kitchen", pos, yaw_deg)
	_kitchen = "kitchen"
	if hinge != null:
		_doors.append({"hinge": hinge, "pos": pos, "open": 0.0})


## Somewhere strollers like to stop (watch the roulette, look at the view).
func add_interest(pos: Vector3, yaw_deg: float, pose: String = "stand") -> void:
	_interest.append({"pos": pos, "yaw": yaw_deg, "pose": pose})


## People crossing from a to b (and the other way) and leaving: quays, streets.
func add_lane(a: Vector3, b: Vector3, width: float, count: int, role: String) -> void:
	_lanes.append({"a": a, "b": b, "width": width, "count": count, "role": role, "agents": []})


func set_crowd(guests: int, strollers: int) -> void:
	_target_guests = guests
	_target_strollers = strollers


# ====================================================================== static staff & scenery

## Someone who stays in place doing a job (pose: "work", "piano", "smoke",
## "stand", "talk", "sit_talk" ...). For seated poses `pos` is the seat centre.
func add_person(look_equipped: Dictionary, pose: String, pos: Vector3, yaw_deg: float,
		importance: int = 1, _path: Array = [], seat_top: float = 0.47) -> Node3D:
	var a = _make_avatar(look_equipped)
	_place(a, pos, yaw_deg, pose, seat_top)
	a.set_pose(pose)
	var d := {"avatar": a, "importance": importance, "carry": null, "smoke": null}
	if pose == "smoke":
		d["smoke"] = _make_cigarette()
	_statics.append(d)
	return a


func add_mover(node: Node3D, a: Vector3, b: Vector3, speed: float, importance: int = 1) -> void:
	add_child(node)
	var dir: Vector3 = (b - a).normalized()
	node.rotation.y = atan2(dir.x, dir.z)
	_movers.append({"node": node, "a": a, "b": b, "speed": speed,
		"dist": rng.randf_range(0.0, a.distance_to(b)), "importance": importance})


func add_bobber(node: Node3D, amp: float = 0.08, freq: float = 0.5) -> void:
	_bobbers.append({"node": node, "base": node.position, "amp": amp, "freq": freq,
		"phase": rng.randf() * TAU, "roll": rng.randf_range(1.5, 3.5)})


func add_blinker(m: StandardMaterial3D, period: float, duty: float = 0.5) -> void:
	_blinkers.append({"mat": m, "on": m.emission_energy_multiplier, "period": period,
		"duty": duty, "phase": rng.randf() * period})


## Something that turns (roulette wheel, ceiling fan): degrees per second.
func add_spinner(node: Node3D, deg_per_s: float) -> void:
	_spinners.append({"node": node, "speed": deg_per_s})


# ====================================================================== looks for extras

## A random but sensible outfit for a role:
## "guest", "suit", "staff", "dealer", "beach", "street", "chef"
func outfit(role: String) -> Dictionary:
	var body: String = Wardrobe.BODIES[rng.randi() % 2]
	var hairs: Array = Wardrobe.HAIR[body]
	var look := {"body": body, "skin": rng.randi() % 2, "hair": rng.randi() % hairs.size(),
		"hair_color": rng.randi() % 6, "beard": 1 if (body == "m" and rng.randf() < 0.35) else 0}
	var pal: int = Wardrobe.PALETTE.size()
	var eq := {}
	match role:
		"suit":
			eq["top"] = {"id": "longsleeve", "color": [1, 9, 2][rng.randi() % 3]}
			eq["bottom"] = {"id": "pants", "color": 1}
			eq["shoes"] = {"id": "dress_shoes", "color": 1}
		"staff", "dealer":
			eq["top"] = {"id": "longsleeve", "color": 0}
			eq["bottom"] = {"id": "pants", "color": 1}
			eq["shoes"] = {"id": "dress_shoes", "color": 1}
		"chef":
			eq["top"] = {"id": "tee", "color": 0}
			eq["bottom"] = {"id": "pants", "color": 2}
			eq["shoes"] = {"id": "sneakers", "color": 1}
		"beach":
			eq["top"] = {"id": ["tank", "tee"][rng.randi() % 2], "color": rng.randi() % pal}
			eq["bottom"] = {"id": "shorts", "color": rng.randi() % pal}
			eq["shoes"] = {"id": "sneakers", "color": rng.randi() % pal}
			if rng.randf() < 0.4:
				eq["glasses"] = {"id": "shades", "color": 1}
			if rng.randf() < 0.25:
				eq["hat"] = {"id": "cap", "color": rng.randi() % pal}
		"street":
			eq["top"] = {"id": ["tee", "longsleeve", "tee"][rng.randi() % 3], "color": rng.randi() % pal}
			eq["bottom"] = {"id": ["jeans", "black_jeans", "pants"][rng.randi() % 3], "color": rng.randi() % pal}
			eq["shoes"] = {"id": "sneakers", "color": rng.randi() % pal}
			if rng.randf() < 0.3:
				eq["hat"] = {"id": ["cap", "beanie"][rng.randi() % 2], "color": rng.randi() % pal}
		_:   # guest: dressed up a little
			eq["top"] = {"id": ["tee", "longsleeve", "longsleeve"][rng.randi() % 3], "color": rng.randi() % pal}
			eq["bottom"] = {"id": ["jeans", "pants", "black_jeans"][rng.randi() % 3], "color": [1, 9, 2, 13][rng.randi() % 4]}
			eq["shoes"] = {"id": ["sneakers", "dress_shoes"][rng.randi() % 2], "color": 1}
			if rng.randf() < 0.2:
				eq["glasses"] = {"id": "glasses", "color": 1}
			if rng.randf() < 0.15:
				eq["ring"] = {"id": ["silver_ring", "gold_ring"][rng.randi() % 2], "color": 0}
	return {"look": look, "equipped": eq}


# ====================================================================== start

## Call once the venue has described everything. Creates the people.
func build(guest_role: String = "guest", waiters: int = 2, waiter_role: String = "staff") -> void:
	_built = true
	for i in range(waiters):
		var w := _new_agent("waiter", waiter_role)
		w["importance"] = 0 if i == 0 else 1
		_start_waiter(w, true)
	for i in range(_target_guests):
		var g := _new_agent("guest", guest_role)
		g["importance"] = 1 if i < _target_guests / 2 else 2
		# half the room is already seated when you arrive
		if i < int(_target_guests * 0.7) and _seat_guest_now(g):
			continue
		_hide(g, rng.randf_range(0.0, 25.0))
	for i in range(_target_strollers):
		var s := _new_agent("stroller", guest_role)
		s["importance"] = 1 if i == 0 else 2
		_place_at(s, _random_floor_point())
		_stroll_next(s)
	for lane in _lanes:
		for i in range(int(lane["count"])):
			var p := _new_agent("passer", str(lane["role"]))
			p["importance"] = [0, 1, 1, 2][i % 4]
			p["lane"] = lane
			_start_passer(p, true)
	set_density(_density)


func _new_agent(kind: String, role: String) -> Dictionary:
	var a = _make_avatar(outfit(role))
	var d := {
		"kind": kind, "role": role, "avatar": a, "state": "idle", "path": PackedVector3Array(),
		"next": 0, "timer": 0.0, "then": Callable(), "seat": null, "speed": rng.randf_range(1.0, 1.25),
		"importance": 1, "tray": null, "full": false, "group": -1, "lane": null, "active": true,
	}
	if kind == "waiter":
		d["tray"] = _make_tray()
		d["speed"] = rng.randf_range(1.15, 1.35)
	_agents.append(d)
	return d


func _make_avatar(le: Dictionary) -> Node3D:
	var a = Avatar.new()
	a.casts_shadows = false     # many people, far away: shadows would cost more than they show
	add_child(a)
	a.set_look(le["look"], le["equipped"])
	return a


## Put a still person on a spot. Seated poses sit on the seat at `pos`.
func _place(a: Node3D, pos: Vector3, yaw_deg: float, pose: String, seat_top: float) -> void:
	a.rotation_degrees.y = yaw_deg
	if pose.begins_with("sit") or pose == "piano":
		var fwd := Vector3(sin(deg_to_rad(yaw_deg)), 0, cos(deg_to_rad(yaw_deg)))
		a.position = pos + fwd * Avatar.SIT_BACK
		a.position.y = pos.y + a.seated_offset(seat_top)
	else:
		a.position = pos


# ====================================================================== behaviour

func _hide(d: Dictionary, seconds: float) -> void:
	d["state"] = "away"
	d["timer"] = seconds
	(d["avatar"] as Node3D).visible = false
	if d["tray"] != null:
		(d["tray"] as Node3D).visible = false


func _show(d: Dictionary) -> void:
	(d["avatar"] as Node3D).visible = _wanted(d)


func _wanted(d: Dictionary) -> bool:
	return int(d["importance"]) <= _density


func _place_at(d: Dictionary, p: Vector3) -> void:
	var a: Node3D = d["avatar"]
	a.position = Vector3(p.x, _floor_y if d["lane"] == null else p.y, p.z)
	_show(d)


## Walk to `to`, then call `then`.
func _go(d: Dictionary, to: Vector3, then: Callable) -> void:
	var a: Node3D = d["avatar"]
	var path: PackedVector3Array = _find_path(a.position, to)
	d["path"] = path
	d["next"] = 0
	d["then"] = then
	d["state"] = "walk"
	var pose: String = "walk"
	if d["kind"] == "waiter":
		pose = "tray_walk" if d["full"] else "walk_formal"
	a.set_pose(pose, float(d["speed"]) / Avatar.WALK_SPEED)
	if d["tray"] != null:
		(d["tray"] as Node3D).visible = d["full"] and a.visible


func _wait(d: Dictionary, seconds: float, pose: String, then: Callable) -> void:
	d["state"] = "wait"
	d["timer"] = seconds
	d["then"] = then
	(d["avatar"] as Node3D).set_pose(pose)


func _face(d: Dictionary, yaw_deg: float) -> void:
	d["face"] = deg_to_rad(yaw_deg)


# --- guests ------------------------------------------------------------

func _free_seats(kinds: Array = []) -> Array:
	var out: Array = []
	for s in _seats:
		if s["taken"] == null and (kinds.is_empty() or kinds.has(s["kind"])):
			out.append(s)
	return out


## For the opening crowd: sit someone straight down without walking in.
func _seat_guest_now(d: Dictionary) -> bool:
	var free: Array = _free_seats()
	if free.is_empty():
		return false
	var seat: Dictionary = free[rng.randi() % free.size()]
	seat["taken"] = d
	d["seat"] = seat
	_show(d)
	_sit(d, seat, rng.randf_range(10.0, 120.0))
	return true


func _guest_arrive(d: Dictionary) -> void:
	var free: Array = _free_seats()
	if free.is_empty() or _entrances.is_empty():
		_hide(d, rng.randf_range(8.0, 20.0))
		return
	var seat: Dictionary = free[rng.randi() % free.size()]
	seat["taken"] = d
	d["seat"] = seat
	_restyle(d)
	var door: Dictionary = _spots[_entrances[rng.randi() % _entrances.size()]]
	_place_at(d, door["pos"])
	_go(d, _approach(seat), func(): _sit(d, seat, rng.randf_range(40.0, 160.0)))


## Where to stand to sit down on a seat: just in front of it.
func _approach(seat: Dictionary) -> Vector3:
	var yaw: float = deg_to_rad(float(seat["yaw"]))
	return seat["pos"] + Vector3(sin(yaw), 0, cos(yaw)) * Avatar.SIT_BACK


func _sit(d: Dictionary, seat: Dictionary, stay: float) -> void:
	var a: Node3D = d["avatar"]
	var pose: String = "sit_relaxed"
	match str(seat["kind"]):
		"poker":
			pose = "sit"
		"chair":
			pose = "sit_talk" if rng.randf() < 0.6 else "sit_relaxed"
	_place(a, seat["pos"], seat["yaw"], pose, seat["top"])
	d.erase("face")
	if auto_serve and seat["drink"] == null and int(seat["group"]) >= 0:
		seat["drink"] = _make_drink(seat)
	d["state"] = "sit"
	d["timer"] = stay
	d["then"] = func(): _guest_leave(d)
	a.set_pose(pose)


func _guest_leave(d: Dictionary) -> void:
	var seat = d["seat"]
	if seat != null:
		seat["taken"] = null
		if seat["drink"] != null:
			(seat["drink"] as Node3D).queue_free()
			seat["drink"] = null
		var a: Node3D = d["avatar"]
		a.position = _approach(seat)
		a.position.y = _floor_y
	d["seat"] = null
	if _entrances.is_empty():
		_hide(d, rng.randf_range(10.0, 30.0))
		return
	var door: Dictionary = _spots[_entrances[rng.randi() % _entrances.size()]]
	_go(d, door["pos"], func(): _hide(d, rng.randf_range(6.0, 30.0)))


## A guest coming back in is a different person: new face, new clothes.
func _restyle(d: Dictionary) -> void:
	var le: Dictionary = outfit(str(d["role"]))
	# keep the same body type: swapping guy/girl rebuilds the whole model,
	# which costs a visible hitch; skin, hair and clothes are cheap to change
	var a: Node3D = d["avatar"]
	var keep: String = a.get("_body")
	if keep != "":
		le["look"]["body"] = keep
		var styles: Array = Wardrobe.HAIR[keep]
		le["look"]["hair"] = int(le["look"]["hair"]) % styles.size()
		if keep == "f":
			le["look"]["beard"] = 0
	a.set_look(le["look"], le["equipped"])


# --- waiters -----------------------------------------------------------

func _start_waiter(d: Dictionary, first: bool) -> void:
	if _pickups.is_empty():
		_hide(d, 9999.0)
		return
	var p: Dictionary = _spots[_pickups[rng.randi() % _pickups.size()]]
	if first:
		_place_at(d, p["pos"] + Vector3(rng.randf_range(-1.0, 1.0), 0, rng.randf_range(0.5, 1.5)))
	_waiter_take_order(d)


## Go to a table with guests and take their order (a short chat).
func _waiter_take_order(d: Dictionary) -> void:
	var seat = _seat_wanting_service()
	if seat == null:
		_waiter_to_pickup(d)
		return
	d["serve"] = seat
	d["full"] = false
	_go(d, _serve_point(seat), func():
		_face(d, _yaw_to(d, seat["pos"]))
		_wait(d, rng.randf_range(2.5, 4.0), "talk", func(): _waiter_to_pickup(d)))


func _waiter_to_pickup(d: Dictionary) -> void:
	d["full"] = false
	# a third of the time the drinks come out of the kitchen instead of the bar
	if _kitchen != "" and rng.randf() < 0.33:
		var k: Dictionary = _spots[_kitchen]
		_go(d, k["pos"], func(): _waiter_in_kitchen(d))
		return
	var p: Dictionary = _spots[_pickups[rng.randi() % _pickups.size()]]
	_go(d, p["pos"], func():
		_face(d, p["yaw"])
		_wait(d, rng.randf_range(2.0, 4.0), "reach", func(): _waiter_deliver(d)))


func _waiter_in_kitchen(d: Dictionary) -> void:
	_hide(d, rng.randf_range(5.0, 14.0))
	d["then_away"] = func():
		var k: Dictionary = _spots[_kitchen]
		_place_at(d, k["pos"])
		d["full"] = true
		_waiter_deliver(d)


func _waiter_deliver(d: Dictionary) -> void:
	d["full"] = true
	var seat = d.get("serve", null)
	if seat == null or seat["taken"] == null:
		seat = _seat_wanting_service()
	if seat == null:
		d["full"] = false
		_wait(d, rng.randf_range(3.0, 6.0), "stand", func(): _waiter_take_order(d))
		return
	d["serve"] = seat
	_go(d, _serve_point(seat), func():
		_face(d, _yaw_to(d, seat["pos"]))
		_wait(d, 1.8, "reach", func():
			if seat["taken"] != null and seat["drink"] == null:
				seat["drink"] = _make_drink(seat)
			seat["served_at"] = _time
			d["full"] = false
			d.erase("serve")
			_wait(d, 0.6, "stand", func(): _waiter_take_order(d))))


## A seated guest without a drink, at a table waiters serve.
func _seat_wanting_service():
	var best = null
	var best_score := -1.0
	for s in _seats:
		if s["taken"] == null or int(s["group"]) < 0 or s["drink"] != null:
			continue
		var t = s["taken"]
		if t["state"] != "sit":
			continue
		var score: float = _time - float(s.get("served_at", -999.0)) + rng.randf() * 10.0
		if score > best_score:
			best_score = score
			best = s
	return best


func _serve_point(seat: Dictionary) -> Vector3:
	# stand beside the guest, a little out from the table
	var yaw: float = deg_to_rad(float(seat["yaw"]))
	var side := Vector3(cos(yaw), 0, -sin(yaw))
	var back := Vector3(-sin(yaw), 0, -cos(yaw))
	return seat["pos"] + side * SERVE_DIST + back * 0.1


func _yaw_to(d: Dictionary, p: Vector3) -> float:
	var a: Node3D = d["avatar"]
	return rad_to_deg(atan2(p.x - a.position.x, p.z - a.position.z))


func _make_drink(seat: Dictionary) -> Node3D:
	var g := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.035
	cm.bottom_radius = 0.028
	cm.height = 0.12
	g.mesh = cm
	g.material_override = _drink_mat
	add_child(g)
	var yaw: float = deg_to_rad(float(seat["yaw"]))
	var fwd := Vector3(sin(yaw), 0, cos(yaw))
	var side := Vector3(cos(yaw), 0, -sin(yaw))
	# on the table in front of the guest (table tops are about 0.77 m, bars 1.12 m)
	var h: float = 0.83 if float(seat["top"]) < 0.6 else 1.18
	if seat["kind"] == "slot":
		h = 0.95
	g.position = seat["pos"] + fwd * 0.62 + side * 0.15 + Vector3(0, h - seat["pos"].y + _floor_y, 0)
	g.position.y = _floor_y + h
	return g


# --- strollers and passers-by --------------------------------------------

func _stroll_next(d: Dictionary) -> void:
	# now and then a stroller leaves and someone new comes in
	if not _entrances.is_empty() and rng.randf() < 0.15:
		var door: Dictionary = _spots[_entrances[rng.randi() % _entrances.size()]]
		_go(d, door["pos"], func():
			_hide(d, rng.randf_range(5.0, 20.0))
			d["then_away"] = func():
				_restyle(d)
				var door2: Dictionary = _spots[_entrances[rng.randi() % _entrances.size()]]
				_place_at(d, door2["pos"])
				_stroll_next(d))
		return
	var to: Vector3 = _random_floor_point()
	var pose := "stand"
	var yaw := 0.0
	if not _interest.is_empty() and rng.randf() < 0.7:
		var it: Dictionary = _interest[rng.randi() % _interest.size()]
		to = it["pos"] + Vector3(rng.randf_range(-0.4, 0.4), 0, rng.randf_range(-0.4, 0.4))
		pose = it["pose"]
		yaw = it["yaw"]
	_go(d, to, func():
		_face(d, yaw)
		_wait(d, rng.randf_range(6.0, 18.0), pose, func(): _stroll_next(d)))


func _start_passer(d: Dictionary, first: bool) -> void:
	var lane: Dictionary = d["lane"]
	var forward: bool = rng.randf() < 0.5
	var a: Vector3 = lane["a"] if forward else lane["b"]
	var b: Vector3 = lane["b"] if forward else lane["a"]
	var across := (b - a).normalized().cross(Vector3.UP) * rng.randf_range(-0.5, 0.5) * float(lane["width"])
	var start: Vector3 = a + across
	if first:
		start = a.lerp(b, rng.randf()) + across
	if not first:
		_restyle(d)
	_place_at(d, start)
	# lanes are straight and open: no path-finding, just walk
	d["path"] = PackedVector3Array([b + across])
	d["next"] = 0
	d["state"] = "walk"
	d["then"] = func(): _hide(d, rng.randf_range(1.0, 12.0))
	d["then_away"] = func(): _start_passer(d, false)
	(d["avatar"] as Node3D).set_pose("walk", float(d["speed"]) / Avatar.WALK_SPEED)


# ====================================================================== path-finding

func _cell(p: Vector3) -> Vector2i:
	return Vector2i(int(floor((p.x - _origin.x) / CELL)), int(floor((p.z - _origin.y) / CELL)))


func _world(c: Vector2i) -> Vector3:
	var v: Vector2 = _origin + (Vector2(c) + Vector2(0.5, 0.5)) * CELL
	return Vector3(v.x, _floor_y, v.y)


func _nearest_open(c: Vector2i) -> Vector2i:
	if _grid.is_in_boundsv(c) and not _grid.is_point_solid(c):
		return c
	for r in range(1, 8):
		for dx in range(-r, r + 1):
			for dy in [-r, r]:
				for cc in [Vector2i(c.x + dx, c.y + dy), Vector2i(c.x + dy, c.y + dx)]:
					if _grid.is_in_boundsv(cc) and not _grid.is_point_solid(cc):
						return cc
	return c


func _find_path(from: Vector3, to: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array()
	if _grid == null:
		out.append(to)
		return out
	var a: Vector2i = _nearest_open(_cell(from))
	var b: Vector2i = _nearest_open(_cell(to))
	var cells: Array[Vector2i] = _grid.get_id_path(a, b, true)
	# straighten: keep only the corners needed to walk around things
	var pts: Array = []
	for c in cells:
		pts.append(_world(c))
	var keep: Array = []
	var i := 0
	while i < pts.size():
		keep.append(pts[i])
		var j: int = pts.size() - 1
		while j > i + 1 and not _clear(pts[i], pts[j]):
			j -= 1
		i = j if j > i else i + 1
	for k in range(1, keep.size()):
		out.append(keep[k])
	out.append(Vector3(to.x, _floor_y, to.z))
	return out


func _clear(p: Vector3, q: Vector3) -> bool:
	var steps: int = int(ceil(p.distance_to(q) / (CELL * 0.5)))
	for s in range(1, steps):
		var c: Vector2i = _cell(p.lerp(q, float(s) / float(steps)))
		if not _grid.is_in_boundsv(c) or _grid.is_point_solid(c):
			return false
	return true


func _random_floor_point() -> Vector3:
	if _grid == null:
		return Vector3.ZERO
	for _k in range(40):
		var c := Vector2i(rng.randi_range(0, _grid.region.size.x - 1), rng.randi_range(0, _grid.region.size.y - 1))
		if not _grid.is_point_solid(c):
			return _world(c)
	return Vector3(_origin.x, _floor_y, _origin.y)


# ====================================================================== props

func _make_tray() -> Node3D:
	var tray := Node3D.new()
	add_child(tray)
	var disc := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.2
	cm.bottom_radius = 0.2
	cm.height = 0.015
	disc.mesh = cm
	var silver := StandardMaterial3D.new()
	silver.albedo_color = Color(0.8, 0.8, 0.82)
	silver.metallic = 0.7
	silver.roughness = 0.25
	disc.material_override = silver
	tray.add_child(disc)
	for p in [Vector3(-0.08, 0.06, 0.02), Vector3(0.07, 0.06, -0.05), Vector3(0.02, 0.06, 0.09)]:
		var g := MeshInstance3D.new()
		var gm := CylinderMesh.new()
		gm.top_radius = 0.03
		gm.bottom_radius = 0.025
		gm.height = 0.11
		g.mesh = gm
		g.material_override = _drink_mat
		g.position = p
		tray.add_child(g)
	tray.visible = false
	return tray


func _make_cigarette() -> Node3D:
	var root := Node3D.new()
	add_child(root)
	var stick := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.004
	cm.bottom_radius = 0.004
	cm.height = 0.07
	stick.mesh = cm
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.95, 0.95, 0.92)
	stick.material_override = white
	stick.rotation_degrees = Vector3(0, 0, 80)
	root.add_child(stick)
	var tip := StandardMaterial3D.new()
	tip.albedo_color = Color(1.0, 0.4, 0.1)
	tip.emission_enabled = true
	tip.emission = Color(1.0, 0.35, 0.05)
	tip.emission_energy_multiplier = 3.0
	var ember := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.005
	sm.height = 0.01
	ember.mesh = sm
	ember.material_override = tip
	ember.position = Vector3(-0.035, 0.006, 0)
	root.add_child(ember)
	var smoke := CPUParticles3D.new()
	smoke.amount = 10
	smoke.lifetime = 2.5
	smoke.direction = Vector3.UP
	smoke.spread = 12.0
	smoke.gravity = Vector3(0, 0.05, 0)
	smoke.initial_velocity_min = 0.08
	smoke.initial_velocity_max = 0.15
	smoke.scale_amount_min = 0.6
	smoke.scale_amount_max = 1.4
	var puff := SphereMesh.new()
	puff.radius = 0.03
	puff.height = 0.06
	puff.radial_segments = 6
	puff.rings = 3
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.85, 0.85, 0.88, 0.12)
	pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	puff.material = pm
	smoke.mesh = puff
	smoke.position = Vector3(-0.035, 0.01, 0)
	root.add_child(smoke)
	return root


# ====================================================================== quality

## 0 = Low, 1 = Medium, 2 = High
func set_density(level: int) -> void:
	_density = level
	for d in _statics:
		var show: bool = int(d["importance"]) <= level
		(d["avatar"] as Node3D).visible = show
		if d["smoke"] != null:
			(d["smoke"] as Node3D).visible = show
	for d in _agents:
		if d["state"] != "away":
			(d["avatar"] as Node3D).visible = _wanted(d)
	for d in _movers:
		(d["node"] as Node3D).visible = int(d["importance"]) <= level


# ====================================================================== every frame

func _process(delta: float) -> void:
	_time += delta
	_frame += 1
	# gather everyone on their feet once (walking or standing), so each walker
	# only checks those, not the seated crowd
	_walker_pos.clear()
	_walker_ids.clear()
	for d in _agents:
		if (d["state"] == "walk" or d["state"] == "wait") and (d["avatar"] as Node3D).visible:
			_walker_pos.append((d["avatar"] as Node3D).position)
			_walker_ids.append(d)
	for d in _statics:
		var sa: Node3D = d["avatar"]
		if sa.visible and not str(sa.get("pose")).begins_with("sit") and sa.get("pose") != "piano":
			_walker_pos.append(sa.position)
			_walker_ids.append(d)
	for d in _agents:
		_tick(d, delta)
	for d in _statics:
		if d["smoke"] != null and (d["avatar"] as Node3D).visible:
			var c: Node3D = d["smoke"]
			c.global_position = (d["avatar"] as Node3D).bone_world_position("index_02_r")
	for door in _doors:
		if _frame % 6 == 0:
			var near := 0.0
			for d in _agents:
				if d["kind"] == "waiter" and d["state"] != "away":
					if (d["avatar"] as Node3D).position.distance_to(door["pos"]) < 1.6:
						near = 1.0
			door["want"] = near
		door["open"] = move_toward(float(door["open"]), float(door.get("want", 0.0)), delta * 2.5)
		(door["hinge"] as Node3D).rotation_degrees.y = float(door["open"]) * 85.0
	for d in _movers:
		var n: Node3D = d["node"]
		if not n.visible:
			continue
		var a: Vector3 = d["a"]
		var b: Vector3 = d["b"]
		var length: float = a.distance_to(b)
		d["dist"] = fmod(float(d["dist"]) + delta * float(d["speed"]), length)
		n.position = a.lerp(b, float(d["dist"]) / length)
	for d in _bobbers:
		var n: Node3D = d["node"]
		var ph: float = _time * float(d["freq"]) * TAU + float(d["phase"])
		n.position = d["base"] + Vector3(0, sin(ph) * float(d["amp"]), 0)
		n.rotation_degrees.z = sin(ph * 0.7) * float(d["roll"])
		n.rotation_degrees.x = cos(ph * 0.5) * float(d["roll"]) * 0.4
	for d in _blinkers:
		var m: StandardMaterial3D = d["mat"]
		var lit: bool = fmod(_time + float(d["phase"]), float(d["period"])) < float(d["period"]) * float(d["duty"])
		m.emission_energy_multiplier = float(d["on"]) if lit else 0.0
	for d in _spinners:
		(d["node"] as Node3D).rotation_degrees.y += float(d["speed"]) * delta


func _tick(d: Dictionary, delta: float) -> void:
	var a: Node3D = d["avatar"]
	match str(d["state"]):
		"away":
			d["timer"] = float(d["timer"]) - delta
			if float(d["timer"]) <= 0.0:
				d["state"] = "idle"
				if d.has("then_away"):
					var cb: Callable = d["then_away"]
					d.erase("then_away")
					cb.call()
				elif d["kind"] == "guest":
					_guest_arrive(d)
				elif d["kind"] == "waiter":
					_start_waiter(d, false)
			return
		"walk":
			var path: PackedVector3Array = d["path"]
			var i: int = d["next"]
			if i >= path.size():
				d["state"] = "idle"
				var cb: Callable = d["then"]
				if cb.is_valid():
					cb.call()
				return
			var target: Vector3 = path[i]
			var flat := Vector3(target.x - a.position.x, 0, target.z - a.position.z)
			var dist: float = flat.length()
			var step: float = float(d["speed"]) * delta
			if dist <= maxf(step, 0.12):
				a.position = Vector3(target.x, a.position.y, target.z)
				d["next"] = i + 1
			else:
				# step around people instead of through them
				var steer: Array = _steer(d, flat / dist)
				var dir: Vector3 = steer[0]
				a.position += dir * step * float(steer[1])
				var want: float = atan2(dir.x, dir.z)
				a.rotation.y = lerp_angle(a.rotation.y, want, minf(1.0, delta * 8.0))
		"wait":
			d["timer"] = float(d["timer"]) - delta
			if d.has("face"):
				a.rotation.y = lerp_angle(a.rotation.y, float(d["face"]), minf(1.0, delta * 6.0))
			if float(d["timer"]) <= 0.0:
				d["state"] = "idle"
				d.erase("face")
				var cb: Callable = d["then"]
				if cb.is_valid():
					cb.call()
		"sit":
			d["timer"] = float(d["timer"]) - delta
			if float(d["timer"]) <= 0.0:
				d["state"] = "idle"
				var cb: Callable = d["then"]
				if cb.is_valid():
					cb.call()
	if d["tray"] != null and a.visible and d["full"] and d["state"] != "away":
		var tray: Node3D = d["tray"]
		tray.visible = true
		tray.global_position = a.bone_world_position("hand_r") + Vector3(0, 0.05, 0)
	elif d["tray"] != null:
		(d["tray"] as Node3D).visible = false


## Where to actually step: the way to the target, bent away from anyone
## close by. When someone is right ahead, keep to the right (both people do,
## so they pass each other). Returns [direction, speed factor].
func _steer(d: Dictionary, want: Vector3) -> Array:
	var a: Node3D = d["avatar"]
	var here: Vector3 = a.position
	var right := Vector3(-want.z, 0.0, want.x)
	var push := Vector3.ZERO
	var slow := 1.0
	for idx in range(_walker_pos.size()):
		if _walker_ids[idx] == d:
			continue
		var rel: Vector3 = _walker_pos[idx] - here
		rel.y = 0.0
		var dist: float = rel.length()
		if dist > 1.3 or dist < 0.001:
			continue
		var ahead: float = rel.dot(want)
		if ahead < -0.2:
			continue                       # behind us: not our problem
		var side: float = rel.dot(right)
		# keep personal space
		if dist < 0.75:
			push -= rel / dist * (0.75 - dist) / 0.75
		# someone in our path: veer right (or left if they are already on our right)
		if ahead > 0.0 and absf(side) < 0.6:
			var k: float = (1.3 - ahead) / 1.3
			push += right * (k if side <= 0.0 else -k) * 0.9
			if ahead < 0.5:
				slow = minf(slow, 0.55)
	var dir: Vector3 = (want + push * 1.4)
	dir.y = 0.0
	if dir.length_squared() < 0.0001:
		return [want, 0.3]
	dir = dir.normalized()
	# never walk backwards away from where we are going
	if dir.dot(want) < 0.15:
		dir = (dir + want * 0.6).normalized()
	return [dir, slow]


## 1.0 = free to walk; less when someone is right in front.
func _crowding(d: Dictionary, dir: Vector3) -> float:
	var a: Node3D = d["avatar"]
	if dir.length_squared() < 0.0001:
		return 1.0
	var f: Vector3 = dir.normalized()
	var k := 1.0
	var here: Vector3 = a.position
	for idx in range(_walker_pos.size()):
		if _walker_ids[idx] == d:
			continue
		var rel: Vector3 = _walker_pos[idx] - here
		rel.y = 0.0
		var ahead: float = rel.dot(f)
		if ahead > 0.0 and ahead < 0.9 and absf(rel.cross(f).y) < 0.45:
			k = minf(k, 0.35)
	return k
