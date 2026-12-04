extends Node3D
## Orbit camera for the table.
##   drag (left or right mouse)   orbit around the table
##   mouse wheel / trackpad scroll / pinch   zoom
##   arrow keys   orbit,   + / -   zoom
##   V   cycle the view presets (Seat, Table, Top),   R   reset
## UI buttons call set_preset(). It only reads UNHANDLED input, so dragging on a
## button or slider never moves the camera.
## Turning is a full 360 degrees. set_bounds() gives the room it must stay in:
## near a wall or the ceiling the camera simply comes in closer to the table.

const TARGET := Vector3(0.0, 0.62, 0.15)
const MIN_PITCH := 12.0
const MAX_PITCH := 88.0
const MIN_DIST := 2.2
const MAX_DIST := 9.0
const WALL_GAP := 0.25           # how close the camera may come to a wall or ceiling

# name, yaw (deg), pitch (deg), distance (m)
const PRESETS := [
	["Seat", 0.0, 36.0, 5.0],
	["Table", 0.0, 26.0, 3.7],
	["Top", 0.0, 86.0, 5.2],
]

var camera: Camera3D
var enabled := true

var _yaw := 0.0
var _pitch := 36.0
var _dist := 5.0
var _goal_yaw := 0.0
var _goal_pitch := 36.0
var _goal_dist := 5.0
var _preset := 0
var _dragging := false
var _box_min := Vector3(-1000, -1000, -1000)
var _box_max := Vector3(1000, 1000, 1000)


func _init() -> void:
	camera = Camera3D.new()
	camera.fov = 55.0
	camera.near = 0.05
	camera.far = 80.0
	add_child(camera)


func _ready() -> void:
	camera.make_current()
	set_preset(0, true)


## The room the camera has to stay inside (a box in world space).
func set_bounds(box_min: Vector3, box_max: Vector3) -> void:
	_box_min = box_min
	_box_max = box_max
	_apply()


## How high the camera is looking down from (degrees, 90 = straight down).
func pitch() -> float:
	return _pitch


func set_preset(index: int, instant: bool = false) -> void:
	_preset = posmod(index, PRESETS.size())
	var p: Array = PRESETS[_preset]
	# turning is unlimited, so go to the nearest matching angle, not back round
	_goal_yaw = float(p[1]) + 360.0 * roundf((_goal_yaw - float(p[1])) / 360.0)
	_goal_pitch = float(p[2])
	_goal_dist = float(p[3])
	if instant:
		_yaw = _goal_yaw
		_pitch = _goal_pitch
		_dist = _goal_dist
		_apply()


func preset_index() -> int:
	return _preset


func preset_names() -> Array:
	var out: Array = []
	for p in PRESETS:
		out.append(str(p[0]))
	return out


func _process(delta: float) -> void:
	# a release over a button is swallowed by the UI, so double-check the real state
	if _dragging and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) \
			and not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_dragging = false
	# ease toward the goal so every movement is smooth
	var k: float = 1.0 - exp(-delta * 12.0)
	_yaw = lerpf(_yaw, _goal_yaw, k)
	_pitch = lerpf(_pitch, _goal_pitch, k)
	_dist = lerpf(_dist, _goal_dist, k)
	_apply()


func _apply() -> void:
	var yaw: float = deg_to_rad(_yaw)
	var pitch: float = deg_to_rad(_pitch)
	var dir := Vector3(
		sin(yaw) * cos(pitch),
		sin(pitch),
		cos(yaw) * cos(pitch))
	var dist: float = minf(_dist, _room_left(dir))
	var up := Vector3.UP
	if _pitch > 80.0:
		# looking (almost) straight down: keep "up" on screen pointing across the table
		up = Vector3(-sin(yaw), 0.0, -cos(yaw))
	camera.look_at_from_position(TARGET + dir * dist, TARGET, up)


## How far the camera can go from the table in this direction before it
## would leave the room.
func _room_left(dir: Vector3) -> float:
	var t := 1000.0
	for axis in range(3):
		var d: float = dir[axis]
		if absf(d) < 0.0001:
			continue
		var wall: float = (_box_max[axis] - WALL_GAP) if d > 0.0 else (_box_min[axis] + WALL_GAP)
		t = minf(t, (wall - TARGET[axis]) / d)
	return maxf(t, 0.8)


func _orbit(dx: float, dy: float) -> void:
	_goal_yaw -= dx
	_goal_pitch = clampf(_goal_pitch + dy, MIN_PITCH, MAX_PITCH)


func _zoom(amount: float) -> void:
	_goal_dist = clampf(_goal_dist * (1.0 + amount), MIN_DIST, MAX_DIST)


func _unhandled_input(event: InputEvent) -> void:
	if not enabled:
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			_dragging = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(-0.08)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(0.08)
	elif event is InputEventMouseMotion and _dragging:
		var mm: InputEventMouseMotion = event
		_orbit(mm.relative.x * 0.35, mm.relative.y * 0.30)
	elif event is InputEventPanGesture:           # two-finger scroll on a Mac trackpad
		var pg: InputEventPanGesture = event
		_zoom(pg.delta.y * 0.04)
		_orbit(pg.delta.x * 1.2, 0.0)
	elif event is InputEventMagnifyGesture:       # pinch
		var mg: InputEventMagnifyGesture = event
		_zoom(-(mg.factor - 1.0))
	elif event is InputEventKey and event.pressed:
		var ke: InputEventKey = event
		match ke.keycode:
			KEY_LEFT:
				_orbit(-6.0, 0.0)
			KEY_RIGHT:
				_orbit(6.0, 0.0)
			KEY_UP:
				_orbit(0.0, 4.0)
			KEY_DOWN:
				_orbit(0.0, -4.0)
			KEY_EQUAL, KEY_PLUS, KEY_KP_ADD:
				_zoom(-0.10)
			KEY_MINUS, KEY_KP_SUBTRACT:
				_zoom(0.10)
			KEY_V:
				set_preset(_preset + 1)
			KEY_R:
				set_preset(_preset)
