extends Node3D
## One player's body: guy or girl, skin tone, hair, and whatever they are
## wearing. Used at the table (seated) and in the wardrobe preview (standing).
##
##   var a = Avatar.new()
##   add_child(a)
##   a.set_look(look, equipped)      # dictionaries as described in shared/wardrobe.gd
##   a.set_pose("sit")               # or "stand"
##
## The body models are Quaternius "Universal Base Characters" (CC0); they move
## with Quaternius "Universal Animation Library" animations (same skeleton).
## pose_layer.gd adds hand-made arm poses on top (tray, cigarette, dealing).
## Clothes are a copy of the body mesh drawn slightly bigger with cloth.gdshader;
## hats, glasses and rings are small shapes attached to bones.
##
## The model faces +Z and stands on y = 0. Feet-on-the-floor when standing.

const Wardrobe = preload("res://scripts/shared/wardrobe.gd")
const BodyShader = preload("res://scripts/client3d/body.gdshader")
const PoseLayer = preload("res://scripts/client3d/pose_layer.gd")
const ANIM_FILE := "res://assets/animations/UAL1_Standard.glb"
const MIXAMO_LIB := "res://assets/mixamo/mixamo_lib.res"

## pose name -> [animation, arm layer]. Animations loop.
const POSES := {
	"stand": ["Idle", "none"],
	"talk": ["Idle_Talking", "none"],
	"walk": ["Walk", "none"],
	"walk_formal": ["Walk_Formal", "none"],
	"sit": ["mx_sitting_idle", "none"],        # at the poker table (motion-captured; falls back to SIT_FALLBACK)
	"sit_relaxed": ["Sitting_Idle", "none"],
	"sit_talk": ["Sitting_Talking", "none"],
	"work": ["Idle", "work"],                  # dealer, bartender, cook
	"reach": ["Interact", "none"],             # handing something over, picking up
	"tray": ["Idle", "tray"],                  # waiter standing with a tray
	"tray_walk": ["Walk_Formal", "tray"],      # waiter carrying a tray
	"smoke": ["Idle", "smoke"],
	"piano": ["Sitting_Idle", "piano"],
	"dance": ["Dance", "none"],
	"push": ["Push", "none"],                  # standing, shoving everything in (all-in)
	"admire": ["Idle", "admire"],              # wardrobe: hand raised to show off a ring
}
## If the motion-captured clips are not there, sit the old way.
const SIT_FALLBACK := ["Sitting_Idle", "table"]
## The two sitting idles a seated player alternates between.
const SIT_IDLES := ["mx_sitting_idle", "mx_sitting_idle_1"]
## Walk animations cover about this many metres per second at normal speed.
const WALK_SPEED := 1.05
## When sitting, the hips are this far behind the character's origin, and the
## seat surface this high above it.
const SIT_BACK := 0.31
const SIT_SEAT := 0.46

static var _anim_lib: AnimationLibrary = null

const BASE := "res://assets/characters/base/"
const HAIR_DIR := "res://assets/characters/hair/"
const BODY_FILE := {"m": "Superhero_Male_FullBody.gltf", "f": "Superhero_Female_FullBody.gltf"}
const SKIN_FILE := {
	"m": ["T_Superhero_Male_Dark.png", "T_Superhero_Male_Ligh.png"],
	"f": ["T_Superhero_Female_Dark_BaseColor.png", "T_Superhero_Female_Light_BaseColor.png"],
}
## Each hair file was modelled on one body's head; on the other body it is
## moved by the difference between the two head positions.
const HAIR_MADE_FOR := {
	"Hair_Buzzed": "m", "Hair_SimpleParted": "m", "Hair_Beard": "m",
	"Hair_Long": "f", "Hair_Buns": "f", "Hair_BuzzedFemale": "f",
}

static var _scenes: Dictionary = {}        # path -> PackedScene
static var _body_meshes: Dictionary = {}   # body -> ArrayMesh with rest positions baked in (CUSTOM0)
static var _head_rest: Dictionary = {}     # body -> Transform3D of the head bone at rest

var pose := "stand"
var _player: AnimationPlayer
var _layer
var _playing := ""

var _body := ""
var _model: Node3D
var _skel: Skeleton3D
var _body_mi: MeshInstance3D
var _skin_mat: ShaderMaterial    # skin + painted-on clothes (body.gdshader)
var _cloth_mat: ShaderMaterial   # the same material; the name is kept for the clothes code
## Background people do not cast shadows (they are many and far away);
## players at the table do. Set before set_look().
var casts_shadows := true
var _head_anchor: Node3D        # child of the head bone; place things in rest-pose model coordinates
var _hand_anchor: Node3D        # child of the right ring finger's first segment
var _hair: Node3D
var _beard: Node3D
var _extras: Array = []         # hat / glasses / ring nodes
var _neck_anchor: Node3D        # follows the neck / upper chest (made when first needed)
var _chest_anchor: Node3D
var _eye := Vector3(0.0, 1.70, 0.07)   # between the eyes, rest pose
var _dim := 0.0


func _ready() -> void:
	set_pose(pose)


## The shared animation library, loaded once for every character.
static func _animations() -> AnimationLibrary:
	if _anim_lib == null and ResourceLoader.exists(ANIM_FILE):
		var src: Node = (load(ANIM_FILE) as PackedScene).instantiate()
		var ap: AnimationPlayer = src.find_children("*", "AnimationPlayer", true, false)[0]
		_anim_lib = ap.get_animation_library("").duplicate(true)
		for n in _anim_lib.get_animation_list():
			var a: Animation = _anim_lib.get_animation(n)
			a.loop_mode = Animation.LOOP_LINEAR
		src.free()
		# the motion-captured clips (tools/convert_mixamo.gd), already on this skeleton
		if ResourceLoader.exists(MIXAMO_LIB):
			var mx: AnimationLibrary = load(MIXAMO_LIB)
			for n in mx.get_animation_list():
				_anim_lib.add_animation(n, mx.get_animation(n))
	return _anim_lib


static func _scene(path: String) -> PackedScene:
	if not _scenes.has(path):
		_scenes[path] = load(path) if ResourceLoader.exists(path) else null
	return _scenes[path]


## True if the look has a body chosen and the model files are present.
static func can_show(look: Dictionary) -> bool:
	var body: String = str(look.get("body", ""))
	return BODY_FILE.has(body) and _scene(BASE + str(BODY_FILE[body])) != null


func set_look(look: Dictionary, equipped: Dictionary) -> void:
	var clean: Dictionary = Wardrobe.clean_look(look)
	var body: String = clean["body"]
	if body == "":
		body = "m"
	if body != _body:
		_build_body(body)
	if _model == null:
		return
	_apply_skin(int(clean["skin"]))
	_apply_hair(body, int(clean["hair"]), int(clean["beard"]) == 1, equipped.has("hat"),
			Wardrobe.HAIR_COLORS[int(clean["hair_color"])])
	_apply_clothes(Wardrobe.clean_equipped(equipped))
	_apply_story_extras(look, Wardrobe.clean_equipped(equipped))
	set_pose(pose)


## 0 = normal, up to 1 = darkened (a folded player).
func set_dim(amount: float) -> void:
	if is_equal_approx(amount, _dim) or _skin_mat == null:
		return
	_dim = amount
	var k: float = 1.0 - 0.6 * amount
	_skin_mat.set_shader_parameter("skin_tint", Color(k, k, k))


# ====================================================================== body

func _build_body(body: String) -> void:
	if _model != null:
		_model.queue_free()
		_model = null
	_extras.clear()
	_hair = null
	_beard = null
	_neck_anchor = null
	_chest_anchor = null
	_probes.clear()
	_body = body
	var scene: PackedScene = _scene(BASE + str(BODY_FILE[body]))
	if scene == null:
		push_warning("character model missing: " + str(BODY_FILE[body]))
		return
	_model = scene.instantiate()
	add_child(_model)
	var skels: Array = _model.find_children("*", "Skeleton3D", true, false)
	if skels.is_empty():
		return
	_skel = skels[0]

	# The body is the biggest mesh; the others are eyes and eyebrows.
	_body_mi = null
	var eyes_mi: MeshInstance3D = null
	for n in _model.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n
		if _body_mi == null or mi.mesh.surface_get_array_len(0) > _body_mi.mesh.surface_get_array_len(0):
			_body_mi = mi
		if String(mi.name).to_lower().contains("eyes") or String(mi.name) == "Face_001":
			eyes_mi = mi
	if eyes_mi != null:
		var box: AABB = eyes_mi.mesh.get_aabb()
		_eye = box.get_center()

	_build_body_material(body)
	_dim = 0.0
	var shadow_mode: int = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if casts_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for n in _model.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n
		mi.cast_shadow = shadow_mode
		if mi != _body_mi:
			mi.visibility_range_end = 9.0      # eyes and eyebrows: nobody sees them from further away

	var lib: AnimationLibrary = _animations()
	if lib != null:
		_player = AnimationPlayer.new()
		_model.add_child(_player)
		_player.add_animation_library("", lib)
		_layer = PoseLayer.new()
		_skel.add_child(_layer)
		_playing = ""

	var head: int = _skel.find_bone("Head")
	if not _head_rest.has(body):
		_head_rest[body] = _skel.get_bone_global_rest(head)
	_head_anchor = _bone_anchor("Head")
	_hand_anchor = _bone_anchor("ring_01_r")   # ring_01 starts at the knuckle: the finger's first segment


## A node that follows a bone but whose children are placed in the model's
## rest-pose coordinates (so "5 cm above the eyes" is easy to say).
func _bone_anchor(bone: String) -> Node3D:
	var att := BoneAttachment3D.new()
	att.bone_name = bone
	_skel.add_child(att)
	var anchor := Node3D.new()
	anchor.transform = _skel.get_bone_global_rest(_skel.find_bone(bone)).affine_inverse()
	att.add_child(anchor)
	return anchor


func _apply_skin(skin: int) -> void:
	var files: Array = SKIN_FILE[_body]
	var path: String = BASE + str(files[clampi(skin, 0, files.size() - 1)])
	if ResourceLoader.exists(path):
		_skin_mat.set_shader_parameter("skin_tex", load(path))


func _apply_hair(body: String, hair: int, beard: bool, has_hat: bool, color: Color) -> void:
	if _hair != null:
		_hair.queue_free()
		_hair = null
	if _beard != null:
		_beard.queue_free()
		_beard = null
	var styles: Array = Wardrobe.HAIR[body]
	var file: String = str(styles[clampi(hair, 0, styles.size() - 1)]["file"])
	# Hair on top of the head pokes through hats; only long hair is kept under one.
	if file != "" and (not has_hat or file == "Hair_Long"):
		_hair = _attach_hair(file, color)
	if beard:
		_beard = _attach_hair("Hair_Beard", color)
	# eyebrows are part of the body model: give them the same colour
	for n in _model.find_children("*", "MeshInstance3D", true, false):
		if String(n.name).to_lower().contains("eyebrow"):
			_tint(n, color)


## The hair textures are grey on purpose: the colour is multiplied in.
func _tint(mi: MeshInstance3D, color: Color) -> void:
	var base: Material = mi.mesh.surface_get_material(0)
	if base is StandardMaterial3D:
		var m: StandardMaterial3D = base.duplicate()
		m.albedo_color = color
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		mi.set_surface_override_material(0, m)


func _attach_hair(file: String, color: Color) -> Node3D:
	var scene: PackedScene = _scene(HAIR_DIR + file + ".gltf")
	if scene == null:
		return null
	var node: Node3D = scene.instantiate()
	var here: Transform3D = _head_rest[_body]
	node.position = here.origin - _head_origin(str(HAIR_MADE_FOR.get(file, _body)))
	_head_anchor.add_child(node)
	for n in node.find_children("*", "MeshInstance3D", true, false):
		_tint(n, color)
	return node


## Where the head bone of body `b` sits at rest.
func _head_origin(b: String) -> Vector3:
	if not _head_rest.has(b):
		var scene: PackedScene = _scene(BASE + str(BODY_FILE[b]))
		var tmp: Node = scene.instantiate()
		var sk: Skeleton3D = tmp.find_children("*", "Skeleton3D", true, false)[0]
		_head_rest[b] = sk.get_bone_global_rest(sk.find_bone("Head"))
		tmp.free()
	var t: Transform3D = _head_rest[b]
	return t.origin


# ====================================================================== clothes

func _rest(bone: String) -> Vector3:
	return _skel.get_bone_global_rest(_skel.find_bone(bone)).origin


## The body mesh again, with every vertex's rest position stored in CUSTOM0
## (built once per body type), and one material for skin and clothes.
func _build_body_material(body: String) -> void:
	var src: Mesh = _body_mi.mesh
	if not _body_meshes.has(body):
		var arrays: Array = src.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var rest := PackedFloat32Array()
		rest.resize(verts.size() * 3)
		for i in range(verts.size()):
			rest[i * 3] = verts[i].x
			rest[i * 3 + 1] = verts[i].y
			rest[i * 3 + 2] = verts[i].z
		# keep only what the body needs; the source has extra UV sets in the
		# custom channels, which would clash with the rest positions
		var out: Array = []
		out.resize(Mesh.ARRAY_MAX)
		for k in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_TEX_UV,
				Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_INDEX]:
			out[k] = arrays[k]
		out[Mesh.ARRAY_CUSTOM0] = rest
		var flags: int = Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		if weights.size() == verts.size() * 8:
			flags |= Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out, [], {}, flags)
		_body_meshes[body] = mesh
	var base_mat: Material = src.surface_get_material(0)
	_body_mi.mesh = _body_meshes[body]
	_skin_mat = ShaderMaterial.new()
	_skin_mat.shader = BodyShader
	if base_mat is StandardMaterial3D:
		var sm: StandardMaterial3D = base_mat
		_skin_mat.set_shader_parameter("skin_tex", sm.albedo_texture)
		if sm.normal_texture != null:
			_skin_mat.set_shader_parameter("normal_tex", sm.normal_texture)
			_skin_mat.set_shader_parameter("has_normal", true)
		if sm.roughness_texture != null:
			_skin_mat.set_shader_parameter("rough_tex", sm.roughness_texture)
			_skin_mat.set_shader_parameter("has_rough", true)
	_body_mi.material_override = _skin_mat
	_cloth_mat = _skin_mat
	# where this body's neck, waist and ankles are
	_cloth_mat.set_shader_parameter("neck_y", _rest("neck_01").y + 0.03)
	_cloth_mat.set_shader_parameter("waist_y", _rest("pelvis").y + 0.09)
	_cloth_mat.set_shader_parameter("top_hem_y", _rest("pelvis").y + 0.01)
	_cloth_mat.set_shader_parameter("shoulder_x", absf(_rest("upperarm_l").x))
	_cloth_mat.set_shader_parameter("ankle_y", _rest("foot_l").y + 0.035)


func _apply_clothes(equipped: Dictionary) -> void:
	for n in _extras:
		(n as Node).queue_free()
	_extras.clear()
	if _cloth_mat == null:
		return
	var none := Color(0, 0, 0, 0)
	var top: Color = none
	var bottom: Color = none
	var shoes: Color = none
	if equipped.has("top"):
		var it: Dictionary = Wardrobe.item(equipped["top"]["id"])
		top = _item_color(it, equipped["top"])
		var shoulder: float = absf(_rest("upperarm_l").x)
		var elbow: float = absf(_rest("lowerarm_l").x)
		var wrist: float = absf(_rest("hand_l").x)
		var sleeve: float = lerpf(shoulder, elbow, 0.6)
		match str(it.get("sleeve", "short")):
			"none":
				sleeve = shoulder + 0.005
			"long":
				sleeve = wrist - 0.015
		_cloth_mat.set_shader_parameter("sleeve_x", sleeve)
	if equipped.has("bottom"):
		var it: Dictionary = Wardrobe.item(equipped["bottom"]["id"])
		bottom = _item_color(it, equipped["bottom"])
		var hem: float = _rest("foot_l").y + 0.05
		if str(it.get("leg", "long")) == "short":
			hem = _rest("calf_l").y + 0.10
		_cloth_mat.set_shader_parameter("leg_hem_y", hem)
		_cloth_mat.set_shader_parameter("denim", 1.0 if bool(it.get("denim", false)) else 0.0)
	if equipped.has("shoes"):
		var it: Dictionary = Wardrobe.item(equipped["shoes"]["id"])
		shoes = _item_color(it, equipped["shoes"])
		_cloth_mat.set_shader_parameter("shoe_shine", 1.0 if bool(it.get("shiny", false)) else 0.0)
	_cloth_mat.set_shader_parameter("top_color", top)
	_cloth_mat.set_shader_parameter("bottom_color", bottom)
	_cloth_mat.set_shader_parameter("shoe_color", shoes)

	if equipped.has("glasses"):
		_add_glasses(Wardrobe.item(equipped["glasses"]["id"]), equipped["glasses"])
	if equipped.has("hat"):
		_add_hat(Wardrobe.item(equipped["hat"]["id"]), equipped["hat"])
	if equipped.has("ring"):
		_add_ring(Wardrobe.item(equipped["ring"]["id"]))
	if equipped.has("neck") and _skin_mat != null:
		_add_chain()


func _item_color(it: Dictionary, worn: Dictionary) -> Color:
	var c: Color = Wardrobe.PALETTE[Wardrobe.color_index(it, int(worn.get("color", -1)))]
	return Color(c.r, c.g, c.b, 1.0)


func _mat(color: Color, rough: float, metal: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	if color.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


func _shape(parent: Node3D, mesh: Mesh, m: Material, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


func _add_glasses(it: Dictionary, worn: Dictionary) -> void:
	var root := Node3D.new()
	_head_anchor.add_child(root)
	_extras.append(root)
	root.position = Vector3(0.0, _eye.y, _eye.z + 0.022)
	var metal: bool = bool(it.get("metal", false))
	var frame: StandardMaterial3D = _mat(_item_color(it, worn), 0.35 if metal else 0.5, 1.0 if metal else 0.0)
	var dark: bool = str(it.get("lens", "clear")) == "dark"
	var lens: StandardMaterial3D = _mat(Color(0.05, 0.05, 0.07, 0.92) if dark else Color(0.75, 0.9, 1.0, 0.22), 0.1)
	for sx in [-1.0, 1.0]:
		var x: float = float(sx) * 0.033
		var rim := TorusMesh.new()
		rim.inner_radius = 0.022
		rim.outer_radius = 0.027
		rim.rings = 20
		rim.ring_segments = 8
		_shape(root, rim, frame, Vector3(x, 0.0, 0.0), Vector3(90, 0, 0))
		var glass := CylinderMesh.new()
		glass.top_radius = 0.023
		glass.bottom_radius = 0.023
		glass.height = 0.003
		glass.radial_segments = 20
		_shape(root, glass, lens, Vector3(x, 0.0, 0.0), Vector3(90, 0, 0))
		var arm := BoxMesh.new()
		arm.size = Vector3(0.004, 0.004, 0.11)
		_shape(root, arm, frame, Vector3(float(sx) * 0.062, 0.004, -0.055))
	var bridge := BoxMesh.new()
	bridge.size = Vector3(0.016, 0.004, 0.004)
	_shape(root, bridge, frame, Vector3(0.0, 0.004, 0.0))


func _add_hat(it: Dictionary, worn: Dictionary) -> void:
	var root := Node3D.new()
	_head_anchor.add_child(root)
	_extras.append(root)
	# centre of the skull, a little above and behind the eyes
	root.position = Vector3(0.0, _eye.y + 0.062, _eye.z - 0.085)
	var col: Color = _item_color(it, worn)
	var m: StandardMaterial3D = _mat(col, 0.85)
	match str(it.get("shape", "cap")):
		"cap", "backcap":
			var back: bool = str(it.get("shape")) == "backcap"
			var dome := SphereMesh.new()
			dome.radius = 0.104
			dome.height = 0.104
			dome.is_hemisphere = true
			_shape(root, dome, m, Vector3.ZERO)
			var brim := CylinderMesh.new()
			brim.top_radius = 0.085
			brim.bottom_radius = 0.085
			brim.height = 0.008
			var b: MeshInstance3D = _shape(root, brim, m, Vector3(0.0, 0.004, -0.10 if back else 0.10))
			b.scale = Vector3(1.0, 1.0, 1.1)
			var button := SphereMesh.new()
			button.radius = 0.012
			button.height = 0.012
			_shape(root, button, m, Vector3(0.0, 0.104, 0.0))
		"beanie":
			var dome := SphereMesh.new()
			dome.radius = 0.108
			dome.height = 0.124
			dome.is_hemisphere = true
			_shape(root, dome, m, Vector3.ZERO)
			var cuff := CylinderMesh.new()
			cuff.top_radius = 0.110
			cuff.bottom_radius = 0.110
			cuff.height = 0.04
			_shape(root, cuff, _mat(col.darkened(0.2), 0.9), Vector3(0.0, 0.012, 0.0))
		"bucket":
			var crown := CylinderMesh.new()
			crown.top_radius = 0.088
			crown.bottom_radius = 0.106
			crown.height = 0.085
			_shape(root, crown, m, Vector3(0.0, 0.045, 0.0))
			var brim := CylinderMesh.new()
			brim.top_radius = 0.110
			brim.bottom_radius = 0.165
			brim.height = 0.045
			_shape(root, brim, m, Vector3(0.0, 0.0, 0.0))
		"visor":
			var band := TorusMesh.new()
			band.inner_radius = 0.100
			band.outer_radius = 0.112
			_shape(root, band, _mat(Color(0.1, 0.1, 0.1), 0.6), Vector3(0.0, -0.005, 0.0))
			var shade := CylinderMesh.new()
			shade.top_radius = 0.09
			shade.bottom_radius = 0.09
			shade.height = 0.006
			var green := _mat(Color(col.r, col.g, col.b, 0.6), 0.2)
			var v: MeshInstance3D = _shape(root, shade, green, Vector3(0.0, 0.0, 0.11), Vector3(-12, 0, 0))
			v.scale = Vector3(1.1, 1.0, 0.85)
		"beret":
			var puff := SphereMesh.new()
			puff.radius = 0.125
			puff.height = 0.25
			var b: MeshInstance3D = _shape(root, puff, m, Vector3(0.018, 0.035, -0.01), Vector3(0, 0, -12))
			b.scale = Vector3(1.0, 0.32, 1.0)
			var stalk := CylinderMesh.new()
			stalk.top_radius = 0.004
			stalk.bottom_radius = 0.006
			stalk.height = 0.02
			_shape(root, stalk, m, Vector3(0.012, 0.075, -0.01))
		"bowler":
			var dome := SphereMesh.new()
			dome.radius = 0.106
			dome.height = 0.13
			dome.is_hemisphere = true
			_shape(root, dome, m, Vector3(0.0, 0.012, 0.0))
			var brim := TorusMesh.new()
			brim.inner_radius = 0.10
			brim.outer_radius = 0.142
			var br: MeshInstance3D = _shape(root, brim, m, Vector3(0.0, 0.014, 0.0))
			br.scale = Vector3(1.0, 0.35, 1.05)
			var band := CylinderMesh.new()
			band.top_radius = 0.107
			band.bottom_radius = 0.108
			band.height = 0.018
			_shape(root, band, _mat(Color(0.3, 0.3, 0.33), 0.6), Vector3(0.0, 0.026, 0.0))
		"tophat":
			var crown := CylinderMesh.new()
			crown.top_radius = 0.098
			crown.bottom_radius = 0.094
			crown.height = 0.19
			_shape(root, crown, m, Vector3(0.0, 0.11, 0.0))
			var brim := CylinderMesh.new()
			brim.top_radius = 0.155
			brim.bottom_radius = 0.155
			brim.height = 0.008
			var br: MeshInstance3D = _shape(root, brim, m, Vector3(0.0, 0.018, 0.0))
			br.scale = Vector3(0.95, 1.0, 1.05)
			var band := CylinderMesh.new()
			band.top_radius = 0.096
			band.bottom_radius = 0.096
			band.height = 0.03
			_shape(root, band, _mat(Color(0.55, 0.08, 0.10), 0.5), Vector3(0.0, 0.04, 0.0))
		"crown":
			var gold := _mat(Color(1.0, 0.78, 0.25), 0.25, 0.55)
			var ring := CylinderMesh.new()
			ring.top_radius = 0.108
			ring.bottom_radius = 0.104
			ring.height = 0.05
			_shape(root, ring, gold, Vector3(0.0, 0.03, 0.0))
			var velvet := SphereMesh.new()
			velvet.radius = 0.100
			velvet.height = 0.11
			velvet.is_hemisphere = true
			_shape(root, velvet, _mat(Color(0.55, 0.06, 0.12), 0.8), Vector3(0.0, 0.03, 0.0))
			var gem_cols := [Color(0.9, 0.1, 0.15), Color(0.1, 0.4, 1.0), Color(0.1, 0.8, 0.4)]
			for k in range(8):
				var a: float = TAU * k / 8.0
				var spike := CylinderMesh.new()
				spike.top_radius = 0.0
				spike.bottom_radius = 0.022
				spike.height = 0.05
				spike.radial_segments = 4
				_shape(root, spike, gold, Vector3(sin(a) * 0.104, 0.078, cos(a) * 0.104))
				var gem := SphereMesh.new()
				gem.radius = 0.009
				gem.height = 0.018
				var gm := _mat(gem_cols[k % 3], 0.05, 0.2)
				gm.emission_enabled = true
				gm.emission = gem_cols[k % 3]
				gm.emission_energy_multiplier = 0.6
				_shape(root, gem, gm, Vector3(sin(a) * 0.109, 0.03, cos(a) * 0.109))
		_:
			# fedora and cowboy: a crown with a band and a flat brim
			var wide: bool = str(it.get("shape")) == "cowboy"
			var crown := CylinderMesh.new()
			crown.top_radius = 0.092
			crown.bottom_radius = 0.108
			crown.height = 0.11 if wide else 0.095
			_shape(root, crown, m, Vector3(0.0, 0.07, 0.0))
			var brim := CylinderMesh.new()
			brim.top_radius = 0.23 if wide else 0.165
			brim.bottom_radius = brim.top_radius
			brim.height = 0.008
			_shape(root, brim, m, Vector3(0.0, 0.02, 0.0))
			var band := CylinderMesh.new()
			band.top_radius = 0.109
			band.bottom_radius = 0.110
			band.height = 0.02
			_shape(root, band, _mat(Color(0.75, 0.6, 0.3) if wide else Color(0.3, 0.3, 0.33), 0.6), Vector3(0.0, 0.035, 0.0))


func _add_ring(it: Dictionary) -> void:
	var root := Node3D.new()
	_hand_anchor.add_child(root)
	_extras.append(root)
	# on the ring finger, between the knuckle and the first joint (the arm points along -X at rest)
	# the band goes round the finger bone, wherever the finger points at rest
	var knuckle: Vector3 = _rest("ring_01_r")
	var joint: Vector3 = _rest("ring_02_r")
	var along: Vector3 = (joint - knuckle).normalized()
	root.position = knuckle.lerp(joint, 0.5)
	var side: Vector3 = along.cross(Vector3.UP)
	if side.length() < 0.1:
		side = along.cross(Vector3.FORWARD)
	side = side.normalized()
	# the torus's own Y axis becomes the finger's direction
	root.basis = Basis(side, along, side.cross(along).normalized())
	var color: Color = it.get("metal_color", Color(1.0, 0.8, 0.3))
	var band := TorusMesh.new()
	# measured from the meshes: this finger segment is about 14-16 mm round
	# from the bone on the guy, 12-15 mm on the girl
	var size: float = 1.0 if _body == "m" else 0.9
	band.inner_radius = 0.0152 * size
	band.outer_radius = 0.0198 * size
	band.rings = 20
	band.ring_segments = 10
	var mi := MeshInstance3D.new()
	mi.mesh = band
	mi.material_override = _mat(color, 0.22, 0.6)
	root.add_child(mi)
	if bool(it.get("gem", false)):
		var gem := SphereMesh.new()
		gem.radius = 0.0062
		gem.height = 0.011
		gem.radial_segments = 8          # a few facets catch the light
		gem.rings = 4
		var gm: StandardMaterial3D = _mat(Color(0.8, 0.95, 1.0), 0.05, 0.3)
		gm.emission_enabled = true
		gm.emission = Color(0.6, 0.85, 1.0)
		gm.emission_energy_multiplier = 0.35
		var g := MeshInstance3D.new()
		g.mesh = gem
		g.material_override = gm
		# on the back of the finger (away from the palm)
		# on the back of the finger: straight up in the rest pose (palms down).
		# root's basis turns local -> rest space, so undo it for a local offset
		var up_rest: Vector3 = (Vector3.UP - along * along.dot(Vector3.UP)).normalized()
		g.position = root.basis.inverse() * up_rest * 0.0205 * size
		root.add_child(g)


# ====================================================================== poses

## Where a bone is right now in the model's space, worked out from the local
## poses up the chain (so it is right even in the middle of posing).
## Poses (see POSES): "stand", "talk", "walk", "walk_formal", "sit",
## "sit_relaxed", "sit_talk", "work", "reach", "tray", "tray_walk", "smoke",
## "piano", "dance". `speed` scales the animation (walkers match their pace).
## Calling it again with the same pose does nothing, so it is cheap.
func set_pose(p: String, speed: float = 1.0, blend: float = 0.35) -> void:
	if Time.get_ticks_msec() < _clip_until_ms and p == pose:
		return          # a clip is playing over this pose: let it finish
	pose = p
	if _player == null:
		return
	var entry: Array = POSES.get(p, POSES["stand"])
	if p == "sit":
		if not _player.has_animation(str(entry[0])):
			entry = SIT_FALLBACK
		else:
			entry = [SIT_IDLES[_sit_variant], "none"]
	_layer.mode = entry[1]
	_player.speed_scale = speed
	if _playing != entry[0] and is_inside_tree():
		_playing = entry[0]
		_player.play(entry[0], blend)
		# start at a random point so a room full of people is not in step
		_player.seek(randf() * _player.current_animation_length, false)


var _sit_variant := randi() % 2
var _clip_until_ms := 0

## Seconds a motion-captured clip lasts (0 if it is not in the library).
static func clip_length(clip: String) -> float:
	var lib: AnimationLibrary = _animations()
	if lib == null or not lib.has_animation(clip):
		return 0.0
	return lib.get_animation(clip).length


## Play one clip once (see assets/mixamo), then go back to the current pose.
## Returns how long it lasts; 0 means the clip is missing and nothing happened.
func play_clip(clip: String, blend: float = 0.3, then_blend: float = 0.35) -> float:
	var len: float = clip_length(clip)
	if _player == null or len <= 0.0 or not is_inside_tree():
		return 0.0
	_layer.mode = "none"
	_player.speed_scale = 1.0
	_playing = clip
	_player.play(clip, blend)
	_clip_until_ms = Time.get_ticks_msec() + int(len * 1000.0)
	var mine: int = _clip_until_ms
	get_tree().create_timer(len).timeout.connect(func():
		if is_instance_valid(self) and _clip_until_ms == mine and _playing == clip:
			_clip_until_ms = 0
			var p: String = pose
			_playing = ""
			set_pose(p, 1.0, then_blend))
	return len


## Play a short emote or reaction (see pose_layer.gd GESTURES) over the
## current pose. yaw: for "staredown", degrees to turn towards (0 = ahead).
func play_gesture(name: String, yaw: float = 0.0) -> void:
	if _layer != null:
		_layer.play_gesture(name, yaw, not pose.begins_with("sit"))


## Seconds a gesture takes (0 if unknown).
static func gesture_length(name: String) -> float:
	return PoseLayer.gesture_length(name)


var _probes: Dictionary = {}

## Where a bone really is right now, after the hand-made poses are applied
## (bone_world_position() sees only the animation underneath).
func bone_probe_position(bone: String) -> Vector3:
	if _skel == null:
		return global_position
	if not _probes.has(bone) or not is_instance_valid(_probes[bone]):
		if _skel.find_bone(bone) < 0:
			return global_position
		var att := BoneAttachment3D.new()
		att.bone_name = bone
		_skel.add_child(att)
		_probes[bone] = att
	return (_probes[bone] as Node3D).global_position


## Kept for older callers: real animations keep the feet on the floor.
func walk_drop(_t: float) -> float:
	return 0.0


## Where a bone is right now, in world space (to put a tray or cigarette in a hand).
func bone_world_position(bone: String) -> Vector3:
	if _skel == null:
		return global_position
	var b: int = _skel.find_bone(bone)
	if b < 0:
		return global_position
	return _skel.global_transform * _skel.get_bone_global_pose(b).origin


## Where the ring finger is right now, in world space (for pointing a camera at it).
func ring_finger_position() -> Vector3:
	if _hand_anchor == null:
		return global_position + Vector3(0, 0.8, 0)
	return (_hand_anchor.get_parent() as Node3D).global_position


## The character's height (y) so that, seated, it rests on a seat whose top
## is at `seat_y`. Place it SIT_BACK metres in front of the seat's centre.
func seated_offset(seat_y: float) -> float:
	return seat_y - SIT_SEAT


# ====================================================================== story characters

## Extras only the story-mode opponents have (the server strips them from
## players' looks, and the shop does not sell them):
##   look.tone      [r, g, b]  multiplied into bare skin
##   look.tattoo    true       ink sleeves on both arms
##   look.hood      true       a hoodie's hood lying on the shoulders, with drawstrings
##   look.earphones true       white earbuds
##   look.chain     true       a heavy gold chain
##   look.tie       [r, g, b]  a necktie
func _apply_story_extras(look: Dictionary, equipped: Dictionary) -> void:
	if _skin_mat == null:
		return
	var tone: Variant = look.get("tone", null)
	_skin_mat.set_shader_parameter("skin_tone",
			Color(float(tone[0]), float(tone[1]), float(tone[2])) if tone is Array and tone.size() == 3 else Color(1, 1, 1))
	_skin_mat.set_shader_parameter("tattoo", 1.0 if bool(look.get("tattoo", false)) else 0.0)
	var neck: Vector3 = _rest("neck_01")
	var chest: Vector3 = _rest("spine_03")
	var front: float = chest.z + 0.105        # the front of the chest, rest pose
	if bool(look.get("hood", false)):
		var cloth: Color = Color(0.4, 0.4, 0.42)
		if equipped.has("top"):
			cloth = _item_color(Wardrobe.item(equipped["top"]["id"]), equipped["top"])
		var m: StandardMaterial3D = _mat(cloth.darkened(0.08), 0.95)
		# the hood, down: a soft roll of fabric lying across the upper back
		var hood := CapsuleMesh.new()
		hood.radius = 0.055
		hood.height = 0.30
		var mi: MeshInstance3D = _shape(_chest_root(), hood, m, Vector3(0.0, neck.y - 0.045, neck.z - 0.085), Vector3(0.0, 0.0, 90.0))
		mi.scale = Vector3(1.0, 1.0, 0.75)
		var back := SphereMesh.new()
		back.radius = 0.09
		back.height = 0.12
		var bi: MeshInstance3D = _shape(_chest_root(), back, m, Vector3(0.0, neck.y - 0.1, neck.z - 0.1))
		bi.scale = Vector3(1.3, 1.0, 0.45)
		var cord_m: StandardMaterial3D = _mat(Color(0.92, 0.92, 0.9), 0.7)
		for sx in [-1.0, 1.0]:
			var cord := CylinderMesh.new()
			cord.top_radius = 0.004
			cord.bottom_radius = 0.004
			cord.height = 0.15
			_shape(_chest_root(), cord, cord_m, Vector3(float(sx) * 0.035, neck.y - 0.13, front + 0.004), Vector3(-8.0, 0.0, 0.0))
	if bool(look.get("earphones", false)):
		var root := Node3D.new()
		_head_anchor.add_child(root)
		_extras.append(root)
		var white: StandardMaterial3D = _mat(Color(0.97, 0.97, 0.97), 0.25)
		for sx in [-1.0, 1.0]:
			var bud := SphereMesh.new()
			bud.radius = 0.011
			bud.height = 0.022
			var pos := Vector3(float(sx) * 0.074, _eye.y - 0.03, _eye.z - 0.075)
			_shape(root, bud, white, pos)
			var stem := CylinderMesh.new()
			stem.top_radius = 0.004
			stem.bottom_radius = 0.004
			stem.height = 0.032
			_shape(root, stem, white, pos + Vector3(float(sx) * 0.002, -0.018, 0.004))
	if bool(look.get("chain", false)) and not equipped.has("neck"):
		_add_chain()
	var tie: Variant = look.get("tie", null)
	if tie is Array and tie.size() == 3:
		var tm: StandardMaterial3D = _mat(Color(float(tie[0]), float(tie[1]), float(tie[2])), 0.55)
		var knot := BoxMesh.new()
		knot.size = Vector3(0.03, 0.025, 0.02)
		_shape(_chest_root(), knot, tm, Vector3(0.0, neck.y - 0.045, front - 0.005))
		var blade := PrismMesh.new()
		blade.size = Vector3(0.055, 0.24, 0.008)
		_shape(_chest_root(), blade, tm, Vector3(0.0, neck.y - 0.18, front + 0.006), Vector3(0.0, 0.0, 180.0))


## Big Dre's gold chain: links hanging in a U from the sides of the neck down
## over the chest, with a round pendant. Worn by Dre, and by anyone who beats him.
func _add_chain() -> void:
	var neck: Vector3 = _rest("neck_01")
	var chest: Vector3 = _rest("spine_03")
	var front: float = chest.z + 0.105
	var gold: StandardMaterial3D = _mat(Color(1.0, 0.78, 0.30), 0.3, 0.55)
	var link := SphereMesh.new()
	link.radius = 0.0075
	link.height = 0.015
	link.radial_segments = 8
	link.rings = 4
	var root := _chest_root()
	var low_y: float = neck.y - 0.19
	for k in range(31):
		var t: float = -1.0 + 2.0 * float(k) / 30.0
		var drop: float = 1.0 - t * t
		var p := Vector3(0.085 * t, neck.y - 0.025 - (neck.y - 0.025 - low_y) * drop,
				lerpf(chest.z + 0.085, front + 0.022, sqrt(drop)))
		_shape(root, link, gold, p)
	var pendant := CylinderMesh.new()
	pendant.top_radius = 0.022
	pendant.bottom_radius = 0.022
	pendant.height = 0.008
	_shape(root, pendant, gold, Vector3(0.0, low_y - 0.028, front + 0.024), Vector3(80.0, 0.0, 0.0))


func _neck_root() -> Node3D:
	if _neck_anchor == null:
		_neck_anchor = _bone_anchor("neck_01")
	var n := Node3D.new()
	_neck_anchor.add_child(n)
	_extras.append(n)
	return n


func _chest_root() -> Node3D:
	if _chest_anchor == null:
		_chest_anchor = _bone_anchor("spine_03")
	var n := Node3D.new()
	_chest_anchor.add_child(n)
	_extras.append(n)
	return n
