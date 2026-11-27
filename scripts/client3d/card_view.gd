extends Node3D
## One playing card lying flat on the table: a thin card with a printed face
## (the same artwork as the HUD cards) and a printed back.
##   value: 0..51 (see hand_evaluator.gd), or -1 = unknown
##   set_value(v)  chooses what the face shows
##   flip(up)      turns the card over (animated)
## To use a real card model later, replace the meshes built in _init(); the rest
## of the game only ever calls set_value() and flip().

const W := 0.18      # width
const H := 0.25      # length
const T := 0.006     # thickness
const RANKS := ["2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K", "A"]
const SUITS := ["♣", "♦", "♥", "♠"]
const SUIT_LETTERS := ["C", "D", "H", "S"]
const USE_SUIT_LETTERS := false   # set to true if the suit symbols show up as empty boxes
const BACK_COLOR := Color(0.55, 0.07, 0.12)

var value := -1
var face_up := false

var _pivot: Node3D


const Card2D = preload("res://scripts/client3d/card_2d.gd")
const CardBack2D = preload("res://scripts/client3d/card_back_2d.gd")
const Audio = preload("res://scripts/client3d/audio.gd")
const TEX_W := 176     # pixels; the card picture is drawn once at this size

## One small off-screen viewport per card face (and one for the back), drawn
## once and shared by every card on every table.
static var _faces: Dictionary = {}      # value (-1 = back) -> ViewportTexture
static var _holder: Node = null

var _face_mat: StandardMaterial3D
var _face: MeshInstance3D


static func _texture(v: int) -> Texture2D:
	if _faces.has(v):
		return _faces[v]
	if _holder == null:
		_holder = Node.new()
		_holder.name = "CardFaces"
		var tree := Engine.get_main_loop() as SceneTree
		tree.root.add_child.call_deferred(_holder)
	var vp := SubViewport.new()
	vp.size = Vector2i(TEX_W, int(roundf(TEX_W * 1.41)))
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp.disable_3d = true
	var art: Control
	if v < 0:
		art = CardBack2D.new()
	else:
		art = Card2D.new(float(TEX_W))
		art.set_value(v)
	art.size = Vector2(vp.size)
	vp.add_child(art)
	_holder.add_child(vp)
	var tex: ViewportTexture = vp.get_texture()
	_faces[v] = tex
	return tex


static func _card_mat(tex: Texture2D) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR   # rounded corners
	m.alpha_scissor_threshold = 0.5
	m.roughness = 0.45
	m.albedo_color = Color(0.78, 0.78, 0.78)   # white card stock under a strong lamp would bloom
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


func _init() -> void:
	_pivot = Node3D.new()
	add_child(_pivot)
	_pivot.rotation.z = PI   # cards start face-down

	# thin white core, a hair smaller than the printed faces so the corners stay round
	var body := MeshInstance3D.new()
	var body_mesh := BoxMesh.new()
	body_mesh.size = Vector3(W * 0.94, T * 0.8, H * 0.96)
	body.mesh = body_mesh
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.97, 0.96, 0.92)
	body_mat.roughness = 0.5
	body.material_override = body_mat
	_pivot.add_child(body)

	# printed face on top, printed back underneath
	var quad := QuadMesh.new()
	quad.size = Vector2(W, H)
	_face = MeshInstance3D.new()
	_face.mesh = quad
	_face.rotation_degrees = Vector3(-90, 0, 0)
	_face.position = Vector3(0, T * 0.5, 0)
	_face_mat = _card_mat(_texture(-1))
	_face.material_override = _face_mat
	_face.visible = false
	_pivot.add_child(_face)
	var back := MeshInstance3D.new()
	back.mesh = quad
	back.rotation_degrees = Vector3(90, 180, 0)
	back.position = Vector3(0, -T * 0.5, 0)
	back.material_override = _back_mat()
	_pivot.add_child(back)


static var _shared_back: StandardMaterial3D = null

static func _back_mat() -> StandardMaterial3D:
	if _shared_back == null:
		_shared_back = _card_mat(_texture(-1))
	return _shared_back


func set_value(v: int) -> void:
	value = v
	_face.visible = v >= 0
	if v >= 0:
		_face_mat.albedo_texture = _texture(v)


## Turn the card face-up (true) or face-down (false).
func flip(up: bool, animate: bool = true) -> void:
	face_up = up
	var target: float = 0.0
	if not up:
		target = PI
	if not animate or not is_inside_tree():
		_pivot.rotation.z = target
		_pivot.position.y = 0.0
		return
	Audio.sfx("flip", -4.0)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(_pivot, "rotation:z", target, 0.30)
	tw.tween_property(_pivot, "position:y", 0.10, 0.15)
	tw.tween_property(_pivot, "position:y", 0.0, 0.15).set_delay(0.15)
