extends SubViewportContainer
## A small 3D window showing one standing avatar, for the character and
## wardrobe screens. It has its own little world (camera, light), so it is
## independent of the table behind the menus. Drag left/right to turn the
## character around.

const Avatar = preload("res://scripts/client3d/avatar.gd")

var _viewport: SubViewport
var _avatar
var _pivot: Node3D
var _camera: Camera3D
var _dragging := false


func _init() -> void:
	stretch = true
	custom_minimum_size = Vector2(300, 470)
	mouse_filter = Control.MOUSE_FILTER_STOP


func _ready() -> void:
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	add_child(_viewport)

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0, 0, 0, 0)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(1.0, 0.97, 0.92)
	e.ambient_light_energy = 0.75
	env.environment = e
	_viewport.add_child(env)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-35, 150, 0)
	key.light_energy = 1.1
	_viewport.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-20, -40, 0)
	rim.light_energy = 0.5
	rim.light_color = Color(0.7, 0.8, 1.0)
	_viewport.add_child(rim)

	_camera = Camera3D.new()
	_camera.fov = 30.0
	_viewport.add_child(_camera)
	frame("body")

	_pivot = Node3D.new()
	_viewport.add_child(_pivot)
	_avatar = Avatar.new()
	_avatar.pose = "stand"
	_pivot.add_child(_avatar)
	_pivot.rotation_degrees.y = -18.0


func show_look(look: Dictionary, equipped: Dictionary) -> void:
	if _avatar != null:
		_avatar.set_look(look, equipped)


## Point the camera at the part being dressed: "body", "head", "feet" or "hand".
func frame(part: String) -> void:
	if _camera == null:
		return
	match part:
		"head", "body", "feet":
			if _pivot != null and _pivot.rotation_degrees.y > 30.0:
				_pivot.rotation_degrees.y = -18.0
	match part:
		"head":
			_camera.look_at_from_position(Vector3(0, 1.62, 1.45), Vector3(0, 1.62, 0), Vector3.UP)
		"feet":
			_camera.look_at_from_position(Vector3(0, 0.75, 2.4), Vector3(0, 0.35, 0), Vector3.UP)
		"hand":
			# turn the character so the ring hand faces the camera, then look at it
			if _pivot != null and _avatar != null:
				_pivot.rotation_degrees.y = 35.0
				var p: Vector3 = _avatar.ring_finger_position()
				_camera.look_at_from_position(p + Vector3(0.15, 0.12, 0.75), p, Vector3.UP)
				return
			_camera.look_at_from_position(Vector3(-0.05, 0.95, 1.25), Vector3(-0.30, 0.78, 0.05), Vector3.UP)
		_:
			_camera.look_at_from_position(Vector3(0, 1.0, 4.1), Vector3(0, 0.92, 0), Vector3.UP)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
	elif event is InputEventMouseMotion and _dragging and _pivot != null:
		_pivot.rotation.y += event.relative.x * 0.012
