extends SubViewportContainer
## A small 3D window showing one standing avatar, for the character and
## wardrobe screens. It has its own little world (camera, light), so it is
## independent of the table behind the menus. Drag left/right to turn the
## character around.

const Avatar = preload("res://scripts/client3d/avatar.gd")
const Wardrobe = preload("res://scripts/shared/wardrobe.gd")
const TableProps = preload("res://scripts/client3d/table_props.gd")
const SIDE_TABLE := Vector3(0.62, 0.0, 0.25)     # a little round table beside the character
const SIDE_TOP := 0.72

var _viewport: SubViewport
var _avatar
var _pivot: Node3D
var _camera: Camera3D
var _dragging := false
var _side: Node3D                 # the side table, shown when a drink or table item is out
var _props: Node3D
var _props_key := ""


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

	_side = Node3D.new()
	_side.position = SIDE_TABLE
	_side.visible = false
	_viewport.add_child(_side)
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.30, 0.17, 0.09)
	wood.roughness = 0.4
	var felt := StandardMaterial3D.new()
	felt.albedo_color = Color(0.08, 0.36, 0.20)
	felt.roughness = 0.95
	for part in [[0.24, 0.03, SIDE_TOP - 0.015, felt], [0.03, SIDE_TOP - 0.03, (SIDE_TOP - 0.03) * 0.5, wood], [0.14, 0.02, 0.01, wood]]:
		var c := CylinderMesh.new()
		c.top_radius = part[0]
		c.bottom_radius = part[0]
		c.height = part[1]
		var mi := MeshInstance3D.new()
		mi.mesh = c
		mi.material_override = part[3]
		mi.position.y = part[2]
		_side.add_child(mi)
	_props = Node3D.new()
	_props.position.y = SIDE_TOP
	_side.add_child(_props)


func show_look(look: Dictionary, equipped: Dictionary) -> void:
	if _avatar != null:
		_avatar.set_look(look, equipped)
	_show_props(equipped)


## The drink and table item (if any) on the side table.
func _show_props(equipped: Dictionary) -> void:
	if _props == null:
		return
	var ids: Array = []
	for slot in Wardrobe.TABLE_SLOTS:
		if equipped.has(slot):
			ids.append(str(Wardrobe.item(str(equipped[slot]["id"])).get("prop", "")))
		else:
			ids.append("")
	var key: String = ",".join(ids)
	if key == _props_key:
		return
	_props_key = key
	for c in _props.get_children():
		c.queue_free()
	_side.visible = key != ","
	var spots := [Vector3(-0.06, 0, 0.07), Vector3(0.03, 0, -0.08)]
	for i in range(ids.size()):
		if ids[i] == "":
			continue
		var n: Node3D = TableProps.build(ids[i])
		n.position = spots[i]
		n.rotation_degrees.y = -20.0
		_props.add_child(n)


## Point the camera at the part being dressed: "body", "head", "feet" or "hand".
func frame(part: String) -> void:
	if _camera == null:
		return
	if _avatar != null:
		_avatar.set_pose("admire" if part == "hand" else "stand")
	match part:
		"head", "body", "feet", "chest":
			if _pivot != null and absf(_pivot.rotation_degrees.y + 18.0) > 0.1:
				_pivot.rotation_degrees.y = -18.0
	match part:
		"head":
			_camera.look_at_from_position(Vector3(0, 1.62, 1.45), Vector3(0, 1.62, 0), Vector3.UP)
		"chest":
			_camera.look_at_from_position(Vector3(0, 1.48, 1.7), Vector3(0, 1.40, 0), Vector3.UP)
		"prop":
			var top: Vector3 = SIDE_TABLE + Vector3(0, SIDE_TOP + 0.06, 0)
			_camera.look_at_from_position(top + Vector3(0.0, 0.42, 1.05), top + Vector3(0.0, 0.04, 0.0), Vector3.UP)
		"feet":
			_camera.look_at_from_position(Vector3(0, 0.75, 2.4), Vector3(0, 0.35, 0), Vector3.UP)
		"hand":
			# the character raises their hand to show the ring off; look at it
			# once the pose has taken hold (a couple of frames)
			if _pivot != null:
				_pivot.rotation_degrees.y = -10.0
			_camera.look_at_from_position(Vector3(0.0, 1.32, 1.1), Vector3(-0.08, 1.22, 0.2), Vector3.UP)
			_aim_at_ring()
		_:
			_camera.look_at_from_position(Vector3(0, 1.0, 4.1), Vector3(0, 0.92, 0), Vector3.UP)


func _aim_at_ring() -> void:
	for i in range(3):
		await get_tree().process_frame
	if _avatar == null or _avatar.pose != "admire":
		return
	var p: Vector3 = _avatar.ring_finger_position()
	_camera.look_at_from_position(p + Vector3(0.12, 0.08, 0.62), p + Vector3(0.0, 0.02, 0.0), Vector3.UP)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
	elif event is InputEventMouseMotion and _dragging and _pivot != null:
		_pivot.rotation.y += event.relative.x * 0.012
