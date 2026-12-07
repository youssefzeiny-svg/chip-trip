extends SceneTree
## Converts the Mixamo clips in assets/mixamo/*.fbx into one AnimationLibrary
## on OUR skeleton (the Quaternius one), saved as assets/mixamo/mixamo_lib.res.
## Both rigs rest in a T-pose, so each bone's movement away from its rest
## pose (in model space) is simply handed to the matching bone of our rig.
##
## Run after adding or changing clips (from the poker_godot folder):
##   Godot --headless --path . --script res://tools/convert_mixamo.gd

const DIR := "res://assets/mixamo/"
const OUT := "res://assets/mixamo/mixamo_lib.res"
const TARGET := "res://assets/characters/base/Superhero_Male_FullBody.gltf"
const TRACK_PREFIX := "Armature/Skeleton3D:"
const FPS := 30.0
## Clips that repeat; every other clip plays once.
const LOOPING := ["sitting_idle", "sitting_idle_1", "male_sitting_pose"]

const BONES := {
	"Hips": "pelvis", "Spine": "spine_01", "Spine1": "spine_02", "Spine2": "spine_03",
	"Neck": "neck_01", "Head": "Head",
	"LeftShoulder": "clavicle_l", "LeftArm": "upperarm_l", "LeftForeArm": "lowerarm_l", "LeftHand": "hand_l",
	"RightShoulder": "clavicle_r", "RightArm": "upperarm_r", "RightForeArm": "lowerarm_r", "RightHand": "hand_r",
	"LeftUpLeg": "thigh_l", "LeftLeg": "calf_l", "LeftFoot": "foot_l", "LeftToeBase": "ball_l",
	"RightUpLeg": "thigh_r", "RightLeg": "calf_r", "RightFoot": "foot_r", "RightToeBase": "ball_r",
}
const FINGERS := {"Thumb": "thumb", "Index": "index", "Middle": "middle", "Ring": "ring", "Pinky": "pinky"}


static func find_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var r: Skeleton3D = find_skeleton(c)
		if r != null:
			return r
	return null


static func bone_map() -> Dictionary:
	var m: Dictionary = {}
	for k in BONES.keys():
		m["mixamorig_" + k] = BONES[k]
	for side in ["Left", "Right"]:
		var s: String = "l" if side == "Left" else "r"
		for f in FINGERS.keys():
			for i in range(1, 4):
				m["mixamorig_%sHand%s%d" % [side, f, i]] = "%s_%02d_%s" % [FINGERS[f], i, s]
	return m


func _initialize() -> void:
	var tscene: Node = (load(TARGET) as PackedScene).instantiate()
	root.add_child(tscene)
	var tsk: Skeleton3D = find_skeleton(tscene)
	var map: Dictionary = bone_map()
	var lib := AnimationLibrary.new()
	var da := DirAccess.open(DIR)
	var files: Array = []
	for f in da.get_files():
		if f.get_extension().to_lower() == "fbx":
			files.append(f)
	files.sort()
	# Sitting clips are lined up with how OUR characters sit: the first frame of
	# Mixamo's "Sitting Idle" is moved to where the Quaternius Sitting_Idle puts the hips.
	var offset := Vector3.ZERO
	var ual: Node = (load("res://assets/animations/UAL1_Standard.glb") as PackedScene).instantiate()
	var ual_ap: AnimationPlayer = ual.find_children("*", "AnimationPlayer", true, false)[0]
	var ual_sit: Animation = ual_ap.get_animation("Sitting_Idle")
	var ual_hips := Vector3.ZERO
	for t in range(ual_sit.get_track_count()):
		if ual_sit.track_get_type(t) == Animation.TYPE_POSITION_3D and str(ual_sit.track_get_path(t)).ends_with(":pelvis"):
			var pt: int = tsk.get_bone_parent(tsk.find_bone("pelvis"))
			ual_hips = tsk.get_bone_global_rest(pt) * (ual_sit.track_get_key_value(t, 0) as Vector3)
	var ref: Animation = convert_clip(DIR + "Sitting Idle.fbx", tsk, map, Vector3.ZERO)
	offset = ual_hips - (ref.get_meta("hips_start") as Vector3)
	print("seat offset ", offset, " (UAL sitting hips ", ual_hips, ")")
	for f in files:
		var name: String = f.get_basename().to_lower()
		var clean := ""
		for ch in name:
			clean += ch if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") else "_"
		while clean.contains("__"):
			clean = clean.replace("__", "_")
		clean = clean.trim_prefix("_").trim_suffix("_")
		var off: Vector3 = offset if clean.contains("sit") else Vector3.ZERO
		if clean == "stand_to_sit":
			# this clip walks back onto the chair: end it exactly on our sitting pose
			var raw: Animation = convert_clip(DIR + f, tsk, map, Vector3.ZERO)
			off = ual_hips - (raw.get_meta("hips_end") as Vector3)
		var anim: Animation = convert_clip(DIR + f, tsk, map, off)
		if anim == null:
			print("SKIPPED ", f)
			continue
		anim.loop_mode = Animation.LOOP_LINEAR if LOOPING.has(clean) else Animation.LOOP_NONE
		lib.add_animation("mx_" + clean, anim)
		if clean == "standing_clap":
			# this clip sits, stands, claps and sits again: keep only the standing
			# part, for someone who is already on their feet
			var ys: PackedFloat32Array = anim.get_meta("hips_y")
			var first := -1
			var last := -1
			for i in range(ys.size()):
				if ys[i] >= 0.90:
					if first < 0:
						first = i
					last = i
			if first >= 0:
				var t0: float = float(first) / FPS + 0.3
				var t1: float = float(last) / FPS - 0.3
				var cut: Animation = trim(anim, t0, t1)
				cut.loop_mode = Animation.LOOP_NONE
				lib.add_animation("mx_clap_standing", cut)
				print("   standing part ", snappedf(t0, 0.01), " - ", snappedf(t1, 0.01), " s")
		print("   hips start ", anim.get_meta("hips_start"), " end ", anim.get_meta("hips_end"))
		print("converted ", f, " -> mx_", clean, "  ", snappedf(anim.length, 0.01), " s, ", anim.get_track_count(), " tracks")
	var err: int = ResourceSaver.save(lib, OUT, ResourceSaver.FLAG_COMPRESS)
	print("saved ", OUT, " err=", err)
	quit()


func convert_clip(path: String, tsk: Skeleton3D, map: Dictionary, offset: Vector3 = Vector3.ZERO) -> Animation:
	var scene: Node = (load(path) as PackedScene).instantiate()
	root.add_child(scene)
	var ssk: Skeleton3D = find_skeleton(scene)
	var ap: AnimationPlayer = scene.find_children("*", "AnimationPlayer", true, false)[0]
	var src: Animation = ap.get_animation("mixamo_com") if ap.has_animation("mixamo_com") else null
	if src == null or ssk == null:
		scene.queue_free()
		return null

	# which track animates which source bone
	var rot_track: Dictionary = {}
	var pos_track: Dictionary = {}
	for t in range(src.get_track_count()):
		var bone: String = str(src.track_get_path(t)).get_slice(":", 1)
		if src.track_get_type(t) == Animation.TYPE_ROTATION_3D:
			rot_track[bone] = t
		elif src.track_get_type(t) == Animation.TYPE_POSITION_3D:
			pos_track[bone] = t

	var n_s: int = ssk.get_bone_count()
	var rest_g_s: Array = []
	for i in range(n_s):
		rest_g_s.append(ssk.get_bone_global_rest(i).basis.get_rotation_quaternion())
	var n_t: int = tsk.get_bone_count()
	var rest_g_t: Array = []
	for j in range(n_t):
		rest_g_t.append(tsk.get_bone_global_rest(j).basis.get_rotation_quaternion())

	var s_to_t: Dictionary = {}       # source bone index -> target bone index
	for i in range(n_s):
		var tn: String = str(map.get(ssk.get_bone_name(i), ""))
		if tn != "" and tsk.find_bone(tn) >= 0:
			s_to_t[i] = tsk.find_bone(tn)
	var t_order: Array = []           # target bones that get tracks, parents first
	for j in range(n_t):
		if s_to_t.values().has(j):
			t_order.append(j)
	var t_to_s: Dictionary = {}
	for i in s_to_t.keys():
		t_to_s[s_to_t[i]] = i

	var hips_s: int = ssk.find_bone("mixamorig_Hips")
	var hips_t: int = tsk.find_bone("pelvis")
	var hip_ratio: float = tsk.get_bone_global_rest(hips_t).origin.y / ssk.get_bone_global_rest(hips_s).origin.y
	var hips_rest_s: Vector3 = ssk.get_bone_global_rest(hips_s).origin
	var hips_rest_t: Vector3 = tsk.get_bone_global_rest(hips_t).origin
	var hips_parent_t: Transform3D = tsk.get_bone_global_rest(tsk.get_bone_parent(hips_t)) if tsk.get_bone_parent(hips_t) >= 0 else Transform3D.IDENTITY

	var out := Animation.new()
	out.length = src.length
	var tracks: Dictionary = {}
	for j in t_order:
		var tr: int = out.add_track(Animation.TYPE_ROTATION_3D)
		out.track_set_path(tr, NodePath(TRACK_PREFIX + tsk.get_bone_name(j)))
		tracks[j] = tr
	var pos_out: int = out.add_track(Animation.TYPE_POSITION_3D)
	out.track_set_path(pos_out, NodePath(TRACK_PREFIX + "pelvis"))

	var ys := PackedFloat32Array()
	var frames: int = maxi(2, int(round(src.length * FPS)) + 1)
	for f in range(frames):
		var time: float = minf(float(f) / FPS, src.length)
		# source: global rotation of every bone at this time
		var qg_s: Array = []
		qg_s.resize(n_s)
		for i in range(n_s):
			var bn: String = ssk.get_bone_name(i)
			var q: Quaternion = ssk.get_bone_rest(i).basis.get_rotation_quaternion()
			if rot_track.has(bn):
				q = src.rotation_track_interpolate(rot_track[bn], time)
			var p: int = ssk.get_bone_parent(i)
			qg_s[i] = (qg_s[p] * q) if p >= 0 else q
		# target: the same movement away from rest, bone by bone
		var qg_t: Array = rest_g_t.duplicate()
		for j in t_order:
			var i: int = t_to_s[j]
			var delta: Quaternion = (qg_s[i] as Quaternion) * (rest_g_s[i] as Quaternion).inverse()
			qg_t[j] = delta * (rest_g_t[j] as Quaternion)
			var p: int = tsk.get_bone_parent(j)
			var local_q: Quaternion = ((qg_t[p] as Quaternion).inverse() * (qg_t[j] as Quaternion)) if p >= 0 else (qg_t[j] as Quaternion)
			out.rotation_track_insert_key(tracks[j], time, local_q.normalized())
		# hips travel (sitting down, leaning), scaled to our character's size
		var pos_s: Vector3 = ssk.get_bone_rest(hips_s).origin
		if pos_track.has("mixamorig_Hips"):
			pos_s = src.position_track_interpolate(pos_track["mixamorig_Hips"], time)
		var moved: Vector3 = hips_rest_t + (pos_s - hips_rest_s) * hip_ratio + offset
		ys.append(moved.y)
		if f == 0:
			out.set_meta("hips_start", moved)
		out.set_meta("hips_end", moved)
		out.position_track_insert_key(pos_out, time, hips_parent_t.affine_inverse() * moved)
	out.set_meta("hips_y", ys)
	scene.queue_free()
	return out


## A copy of the animation holding only the keys between t0 and t1.
func trim(anim: Animation, t0: float, t1: float) -> Animation:
	var o := Animation.new()
	o.length = maxf(t1 - t0, 0.1)
	for t in range(anim.get_track_count()):
		var nt: int = o.add_track(anim.track_get_type(t))
		o.track_set_path(nt, anim.track_get_path(t))
		for k in range(anim.track_get_key_count(t)):
			var tm: float = anim.track_get_key_time(t, k)
			if tm >= t0 and tm <= t1:
				o.track_insert_key(nt, tm - t0, anim.track_get_key_value(t, k))
	return o
