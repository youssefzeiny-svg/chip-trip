extends SkeletonModifier3D
## Hand-made arm poses layered on top of a real animation. The animation
## (walk, idle, sit ...) moves the whole body; this then takes over only the
## arm bones a job needs: holding a tray, smoking, dealing, playing piano,
## or forearms resting on the poker table.
##
## It runs after the AnimationPlayer every frame (that is what a
## SkeletonModifier3D is for), so the two never fight.
##
## On top of that, a short GESTURE can play once (play_gesture): an emote a
## player picked (wave, clap, staredown ...) or a reaction to the game (fist
## pump on a win, a sigh on a loss). It blends in, plays, and blends back out
## to whatever pose was there.

var mode := "none"     # "none", "table", "tray", "smoke", "work", "piano"
var _t := 0.0
var _arm_bones: Array = []

const Gestures = preload("res://scripts/client3d/gestures.gd")
## Blends only matter when a gesture starts from something other than the
## seated table pose (gestures start and end at that pose themselves).
const BLEND_IN := 0.2
const BLEND_OUT := 0.25
## How far each part of the arm trails the upper arm (seconds): the forearm
## follows, the wrist and fingers follow that. Real arms move like this.
const LAG := {"bend": 0.03, "swing": 0.03, "raise": 0.03, "twist": 0.045,
	"wp": 0.06, "wy": 0.06, "wr": 0.06, "fist": 0.08, "thumb": 0.08, "flat": 0.08}
## every bone a gesture may move (the legs never do)
const UPPER := ["spine_01", "spine_02", "spine_03", "neck_01", "Head", "clavicle_l", "clavicle_r",
	"upperarm_l", "lowerarm_l", "hand_l", "upperarm_r", "lowerarm_r", "hand_r"]
const FINGERS := ["index", "middle", "ring", "pinky", "thumb"]

var gesture := ""
var gesture_t := 0.0
var look_yaw := 0.0       # staredown: which way to look, degrees round the body (0 = straight ahead)
var _bones: Array = []    # bone indices of UPPER + fingers, found once


var _g: Dictionary = {}    # the gesture playing: Gestures.get_gesture()


## Start a gesture now (one already playing is replaced). yaw is for "staredown".
func play_gesture(name: String, yaw: float = 0.0, standing: bool = false) -> void:
	var g: Dictionary = Gestures.get_gesture(name, standing)
	if g.is_empty():
		return
	_g = g
	gesture = name
	gesture_t = 0.0
	look_yaw = clampf(yaw, -85.0, 85.0)


## Seconds the gesture lasts (0 if there is no such gesture).
static func gesture_length(name: String) -> float:
	var g: Dictionary = Gestures.get_gesture(name)
	return float(g.get("len", 0.0))


func _ready() -> void:
	_t = randf() * 20.0


func _process_modification_with_delta(delta: float) -> void:
	_t += delta
	var sk: Skeleton3D = get_skeleton()
	if sk == null:
		return
	if mode != "none":
		_apply_mode(sk)
	if gesture != "":
		gesture_t += delta
		var length: float = _g["len"]
		if gesture_t >= length:
			gesture = ""
		else:
			_apply_gesture(sk, gesture_t, length)


func _apply_mode(sk: Skeleton3D) -> void:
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
		"admire":
			# showing off a ring: right hand raised in front of the chest,
			# fingers straight, back of the hand towards the viewer
			_reset_arms(sk, ["r"])
			var sway: float = sin(_t * 0.9) * 2.0
			_turn(sk, "upperarm_r", Vector3.BACK, 70.0)
			_turn(sk, "upperarm_r", Vector3.RIGHT, -38.0 + sway)
			_turn(sk, "upperarm_r", Vector3.UP, 18.0)
			_turn(sk, "lowerarm_r", Vector3.RIGHT, -88.0)
			_turn(sk, "lowerarm_r", Vector3.UP, 38.0)
			_local(sk, "lowerarm_r", Vector3.UP, 105.0)
			_turn(sk, "hand_r", Vector3.RIGHT, -12.0)
			_straight_fingers(sk, "r", 0.15)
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



## Turn a bone around one of its OWN axes (fingers curl, wrists twist).
func _local(sk: Skeleton3D, bone: String, axis: Vector3, degrees: float) -> void:
	var b: int = sk.find_bone(bone)
	if b < 0:
		return
	sk.set_bone_pose_rotation(b, sk.get_bone_pose_rotation(b) * Quaternion(axis.normalized(), deg_to_rad(degrees)))


## Fingers (nearly) straight whatever the animation did; relax 0..1 bends them a little.
func _straight_fingers(sk: Skeleton3D, side: String, relax: float) -> void:
	for f in FINGERS:
		for j in range(1, 4):
			var b: int = sk.find_bone("%s_0%d_%s" % [f, j, side])
			if b >= 0:
				sk.set_bone_pose_rotation(b, sk.get_bone_rest(b).basis.get_rotation_quaternion())
				if f != "thumb" and j > 1:
					_local(sk, "%s_0%d_%s" % [f, j, side], CURL_AXIS, 25.0 * relax)


## Curl a hand into a fist (amount 0..1); thumb_out leaves the thumb sticking out.
const CURL_AXIS := Vector3.RIGHT     # finger bones bend round their own X axis
func _fist(sk: Skeleton3D, side: String, amount: float, thumb_out: bool = false) -> void:
	var a: float = amount
	for f in ["index", "middle", "ring", "pinky"]:
		_local(sk, "%s_01_%s" % [f, side], CURL_AXIS, 70.0 * a)
		_local(sk, "%s_02_%s" % [f, side], CURL_AXIS, 90.0 * a)
		_local(sk, "%s_03_%s" % [f, side], CURL_AXIS, 60.0 * a)
	if not thumb_out:
		_local(sk, "thumb_02_" + side, CURL_AXIS, 40.0 * a)
		_local(sk, "thumb_03_" + side, CURL_AXIS, 50.0 * a)


## Gesture pose, blended over the pose underneath by a weight that rises at
## the start and falls at the end.
func _apply_gesture(sk: Skeleton3D, t: float, length: float) -> void:
	if _bones.is_empty():
		for name in UPPER:
			_bones.append(sk.find_bone(name))
		for side in ["l", "r"]:
			for f in FINGERS:
				for j in range(1, 4):
					_bones.append(sk.find_bone("%s_0%d_%s" % [f, j, side]))
	var base: Array = []
	for b in _bones:
		base.append(sk.get_bone_pose_rotation(b) if b >= 0 else Quaternion.IDENTITY)
	var w: float = smoothstep(0.0, BLEND_IN, t) * (1.0 - smoothstep(length - BLEND_OUT, length, t))
	var tracks: Dictionary = _g["tracks"]
	var p := {}
	for key in tracks.keys():
		var lag: float = float(LAG.get(str(key).substr(2), 0.0)) if str(key)[1] == "_" else 0.0
		p[key] = Gestures.sample(tracks[key], maxf(t - lag, 0.0))
	_pose_from(sk, p)
	for i in range(_bones.size()):
		var b: int = _bones[i]
		if b >= 0:
			sk.set_bone_pose_rotation(b, (base[i] as Quaternion).slerp(sk.get_bone_pose_rotation(b), w))


## Put the upper body in the pose these values describe (see gestures.gd).
## The spine and head are added to the animation underneath (so breathing
## carries on); the arms are set outright.
func _pose_from(sk: Skeleton3D, p: Dictionary) -> void:
	var look: float = float(p["look"]) * look_yaw * 0.25
	# a little life: slow, tiny drift so a held pose never looks frozen
	var drift: float = sin(_t * 1.3) * 0.8
	_turn(sk, "spine_02", Vector3.RIGHT, p["sp_p"])
	_turn(sk, "spine_02", Vector3.BACK, p["sp_r"])
	_turn(sk, "spine_03", Vector3.UP, p["sp_y"] + look)
	_turn(sk, "spine_03", Vector3.RIGHT, p["ch_p"])
	_turn(sk, "neck_01", Vector3.RIGHT, p["nk_p"])
	_turn(sk, "neck_01", Vector3.UP, p["nk_y"] + look)
	_turn(sk, "Head", Vector3.RIGHT, p["hd_p"] + drift)
	_turn(sk, "Head", Vector3.UP, p["hd_y"] + look + look)
	_turn(sk, "Head", Vector3.BACK, p["hd_r"])
	for side in ["r", "l"]:
		var m: float = 1.0 if side == "r" else -1.0
		var s: String = side + "_"
		_reset_arms(sk, [side])
		_turn(sk, "clavicle_" + side, Vector3.BACK, m * p[s + "drop"])
		_turn(sk, "upperarm_" + side, Vector3.BACK, m * p[s + "down"])
		_turn(sk, "upperarm_" + side, Vector3.RIGHT, p[s + "fwd"])
		_turn(sk, "upperarm_" + side, Vector3.UP, m * p[s + "in"])
		_turn(sk, "lowerarm_" + side, Vector3.RIGHT, p[s + "bend"])
		_turn(sk, "lowerarm_" + side, Vector3.UP, m * p[s + "swing"])
		_turn(sk, "lowerarm_" + side, Vector3.BACK, m * p[s + "raise"])
		_local(sk, "lowerarm_" + side, Vector3.UP, m * p[s + "twist"])
		_turn(sk, "hand_" + side, Vector3.RIGHT, p[s + "wp"])
		_turn(sk, "hand_" + side, Vector3.UP, m * p[s + "wy"])
		_turn(sk, "hand_" + side, Vector3.BACK, m * p[s + "wr"])
		if float(p[s + "flat"]) > 0.5:
			_straight_fingers(sk, side, 0.12)
		if float(p[s + "fist"]) > 0.01:
			_fist(sk, side, p[s + "fist"], float(p[s + "thumb"]) > 0.5)
