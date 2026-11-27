extends SkeletonModifier3D
## Hand-made arm poses layered on top of a real animation. The animation
## (walk, idle, sit ...) moves the whole body; this then takes over only the
## arm bones a job needs: holding a tray, smoking, dealing, playing piano,
## or forearms resting on the poker table.
##
## It runs after the AnimationPlayer every frame (that is what a
## SkeletonModifier3D is for), so the two never fight.

var mode := "none"     # "none", "table", "tray", "smoke", "work", "piano"
var _t := 0.0
var _arm_bones: Array = []


func _ready() -> void:
	_t = randf() * 20.0


func _process_modification_with_delta(delta: float) -> void:
	_t += delta
	if mode == "none":
		return
	var sk: Skeleton3D = get_skeleton()
	if sk == null:
		return
	match mode:
		"table":
			_reset_arms(sk, ["l", "r"])
			_arms_down(sk)
			for side in ["l", "r"]:
				var k: float = 1.0 if side == "l" else -1.0
				_turn(sk, "upperarm_" + side, Vector3.RIGHT, -30.0 + sin(_t * 0.6 + k) * 2.0)
				_turn(sk, "lowerarm_" + side, Vector3.RIGHT, -58.0)
				_turn(sk, "lowerarm_" + side, Vector3.UP, k * -22.0)
		"tray":
			_reset_arms(sk, ["r"])
			_turn(sk, "upperarm_r", Vector3.BACK, 72.0)
			_turn(sk, "upperarm_r", Vector3.RIGHT, -12.0)
			_turn(sk, "lowerarm_r", Vector3.RIGHT, -95.0)
			_turn(sk, "hand_r", Vector3.RIGHT, 10.0)
		"smoke":
			_reset_arms(sk, ["r"])
			var cycle: float = fmod(_t, 7.0)
			var up: float = smoothstep(0.0, 0.8, cycle) * (1.0 - smoothstep(2.2, 3.0, cycle))
			_turn(sk, "upperarm_r", Vector3.BACK, 72.0)
			_turn(sk, "upperarm_r", Vector3.RIGHT, lerpf(-10.0, -38.0, up))
			_turn(sk, "upperarm_r", Vector3.UP, lerpf(0.0, 22.0, up))
			_turn(sk, "lowerarm_r", Vector3.RIGHT, lerpf(-70.0, -135.0, up))
		"work":
			_reset_arms(sk, ["l", "r"])
			_arms_down(sk)
			for side in ["l", "r"]:
				var k: float = 1.0 if side == "l" else -1.0
				_turn(sk, "upperarm_" + side, Vector3.RIGHT, -30.0)
				_turn(sk, "lowerarm_" + side, Vector3.RIGHT, -62.0 + sin(_t * 2.4 + k) * 8.0)
				_turn(sk, "lowerarm_" + side, Vector3.UP, k * (-25.0 + sin(_t * 1.3 + k * 1.5) * 10.0))
		"piano":
			_reset_arms(sk, ["l", "r"])
			_arms_down(sk)
			for side in ["l", "r"]:
				var k: float = 1.0 if side == "l" else -1.0
				_turn(sk, "upperarm_" + side, Vector3.RIGHT, -34.0 + sin(_t * 3.1 + k) * 4.0)
				_turn(sk, "lowerarm_" + side, Vector3.RIGHT, -50.0 + sin(_t * 5.3 + k * 2.0) * 5.0)
				_turn(sk, "lowerarm_" + side, Vector3.UP, k * (-18.0 + sin(_t * 1.7 + k) * 12.0))


## Put the arm bones back to their rest rotation, so the hand-made pose below
## starts from the same place every frame whatever the animation did.
func _reset_arms(sk: Skeleton3D, sides: Array) -> void:
	for side in sides:
		for part in ["upperarm_", "lowerarm_", "hand_"]:
			var b: int = sk.find_bone(part + side)
			if b >= 0:
				sk.set_bone_pose_rotation(b, sk.get_bone_rest(b).basis.get_rotation_quaternion())


func _arms_down(sk: Skeleton3D) -> void:
	_turn(sk, "upperarm_l", Vector3.BACK, -72.0)
	_turn(sk, "upperarm_r", Vector3.BACK, 72.0)


func _global(sk: Skeleton3D, b: int) -> Transform3D:
	var t: Transform3D = sk.get_bone_pose(b)
	var parent: int = sk.get_bone_parent(b)
	while parent >= 0:
		t = sk.get_bone_pose(parent) * t
		parent = sk.get_bone_parent(parent)
	return t


## Turn a bone around an axis in the model's own space (X = model's left,
## Y = up, Z = the way it faces). Parents before children.
func _turn(sk: Skeleton3D, bone: String, axis: Vector3, degrees: float) -> void:
	var b: int = sk.find_bone(bone)
	if b < 0:
		return
	var g: Basis = _global(sk, b).basis.orthonormalized()
	var wanted: Basis = Basis(axis.normalized(), deg_to_rad(degrees)) * g
	var parent: int = sk.get_bone_parent(b)
	var parent_basis: Basis = _global(sk, parent).basis.orthonormalized() if parent >= 0 else Basis.IDENTITY
	sk.set_bone_pose_rotation(b, (parent_basis.inverse() * wanted).get_rotation_quaternion())
