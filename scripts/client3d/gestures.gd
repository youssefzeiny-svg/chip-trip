extends RefCounted
## Keyframed upper-body gestures for seated players (played by pose_layer.gd).
##
## A gesture is a few key poses on a timeline. Between keys every value moves
## on a smooth curve (Catmull-Rom), so motion speeds up and settles like a
## real arm instead of the stop-start of simple easing. pose_layer.gd also
## lets the forearm, wrist and fingers trail the upper arm by a few
## hundredths of a second, which is what makes a movement read as natural.
##
## Each key only lists what changes; everything else holds its value. Every
## gesture starts from, and ends back at, the seated poker pose (TABLE:
## forearms resting on the felt), so it blends in and out without a pop.
##
## Values are degrees, written for the RIGHT side ("r_..."). The left side
## ("l_...") uses the same numbers and is mirrored automatically.
##   drop   clavicle: + lets the shoulder fall, - shrugs it up
##   down   upper arm out to the side: 72 hangs down, 0 straight out, - above
##   fwd    upper arm forwards: - lifts the elbow forwards / up
##   in     upper arm swung across the body (+) or back out (-)
##   bend   elbow: - bends the forearm up towards the face
##   swing  forearm swung in across the body (+) or out (-)
##   raise  forearm tipped up (-) / down (+) around the body's front axis
##   twist  forearm roll (palm down 0, + turns the palm in / up)
##   wp, wy, wr   wrist pitch, yaw, roll
##   fist   0 = relaxed .. 1 = closed;  thumb 1 = thumb sticks out of the fist
##   flat   1 = fingers held straight
## Body (added to whatever the seated animation does):
##   sp_p lean forwards (+), sp_r lean sideways, sp_y twist round (+ = to the left),
##   ch_p chest pitch, nk_p / nk_y neck, hd_p (+ = chin down) / hd_y / hd_r head,
##   look 0..1 = turn towards the staredown target.

const SIDE_PARAMS := ["drop", "down", "fwd", "in", "bend", "swing", "raise", "twist",
	"wp", "wy", "wr", "fist", "thumb", "flat"]
const BODY_PARAMS := ["sp_p", "sp_r", "sp_y", "ch_p", "nk_p", "nk_y", "hd_p", "hd_y", "hd_r", "look"]

## The pose a gesture starts and ends in: seated, forearms on the felt.
const TABLE_SIDE := {"drop": 0.0, "down": 72.0, "fwd": -30.0, "in": 0.0, "bend": -58.0, "swing": 22.0,
	"raise": 0.0, "twist": 0.0, "wp": 0.0, "wy": 0.0, "wr": 0.0, "fist": 0.0, "thumb": 0.0, "flat": 0.0}

## Standing players (an all-in showdown) start and end with their arms
## hanging relaxed at their sides instead.
const STAND_SIDE := {"drop": 0.0, "down": 74.0, "fwd": -6.0, "in": 0.0, "bend": -14.0, "swing": 8.0,
	"raise": 0.0, "twist": 0.0, "wp": 0.0, "wy": 0.0, "wr": 0.0, "fist": 0.0, "thumb": 0.0, "flat": 0.0}

static var _cache: Dictionary = {}


static func table_pose(standing: bool = false) -> Dictionary:
	var side: Dictionary = STAND_SIDE if standing else TABLE_SIDE
	var p := {}
	for s in ["r_", "l_"]:
		for k in side.keys():
			p[s + k] = side[k]
	for k in BODY_PARAMS:
		p[k] = 0.0
	return p


static func has(name: String) -> bool:
	return _keys(name).size() > 0


## {"len": seconds, "tracks": {param: [[time, value], ...]}} or {} if unknown.
static func get_gesture(name: String, standing: bool = false) -> Dictionary:
	var ck: String = name + ("@stand" if standing else "")
	if _cache.has(ck):
		return _cache[ck]
	var spec: Array = _keys(name)
	if spec.is_empty():
		return {}
	var length: float = spec[0]
	var keys: Array = spec[1]
	var base: Dictionary = table_pose(standing)
	# every key, filled in: what it lists, else what the key before it had
	var full: Array = [[0.0, base.duplicate()]]
	for k in keys:
		var t: float = k[0]
		var vals: Dictionary = (full.back()[1] as Dictionary).duplicate()
		for p in (k[1] as Dictionary).keys():
			vals[_expand(p)] = float(k[1][p])
		if t <= 0.0:
			full[0] = [0.0, vals]
		else:
			full.append([t, vals])
	full.append([length, base.duplicate()])
	var tracks := {}
	for p in base.keys():
		var pts: Array = []
		var changes := false
		for f in full:
			pts.append([f[0], f[1][p]])
			if absf(float(f[1][p]) - float(base[p])) > 0.001:
				changes = true
		tracks[p] = pts if changes else [[0.0, base[p]]]
	var out := {"len": length, "tracks": tracks}
	_cache[ck] = out
	return out


## "both_x" in a key means r_x and l_x together.
static func _expand(p: String) -> String:
	return p


## The value of one track at time t, on a smooth curve through the keys.
static func sample(track: Array, t: float) -> float:
	var n: int = track.size()
	if n == 1 or t <= float(track[0][0]):
		return float(track[0][1])
	if t >= float(track[n - 1][0]):
		return float(track[n - 1][1])
	var i := 0
	while i < n - 2 and t > float(track[i + 1][0]):
		i += 1
	var t0: float = track[i][0]
	var t1: float = track[i + 1][0]
	var v0: float = track[i][1]
	var v1: float = track[i + 1][1]
	var pre_t: float = (float(track[i - 1][0]) if i > 0 else t0 - (t1 - t0)) - t0
	var pre_v: float = float(track[i - 1][1]) if i > 0 else v0
	var post_t: float = (float(track[i + 2][0]) if i + 2 < n else t1 + (t1 - t0)) - t0
	var post_v: float = float(track[i + 2][1]) if i + 2 < n else v1
	var w: float = (t - t0) / maxf(t1 - t0, 0.0001)
	return cubic_interpolate_in_time(v0, v1, pre_v, post_v, w, t1 - t0, pre_t, post_t)


# ======================================================================== the gestures
# [length, [[time, {param: value}], ...]]. Keys are times in seconds.

static func _both(d: Dictionary) -> Dictionary:
	var out := {}
	for k in d.keys():
		if str(k).begins_with("b_"):
			out["r_" + str(k).substr(2)] = d[k]
			out["l_" + str(k).substr(2)] = d[k]
		else:
			out[k] = d[k]
	return out


static func _keys(name: String) -> Array:
	match name:
		"wave":
			# hand comes up beside the head, a few easy waves from the wrist and elbow
			var k: Array = [
				[0.30, {"r_down": 10.0, "r_fwd": -25.0, "r_in": 10.0, "r_bend": -10.0, "r_swing": 0.0,
					"r_raise": -75.0, "r_twist": 90.0, "r_flat": 1.0, "sp_r": 3.0, "hd_r": -4.0}],
			]
			var t := 0.52
			for i in range(4):
				k.append([t, {"r_raise": -55.0, "r_wy": -12.0}])
				k.append([t + 0.2, {"r_raise": -85.0, "r_wy": 12.0}])
				t += 0.4
			k.append([t + 0.15, {"r_raise": -72.0, "r_wy": 0.0}])
			return [t + 0.7, k]
		"thumbs_up", "thumbs_down":
			# fist comes up in front of the chest, thumb out, a couple of
			# short jabs towards the table
			var down: bool = name == "thumbs_down"
			var tw: float = 90.0 if not down else -90.0
			return [2.1, [
				[0.30, {"r_down": 72.0, "r_fwd": -55.0, "r_in": 15.0, "r_bend": -70.0, "r_swing": 25.0,
					"r_raise": -25.0 if not down else 10.0, "r_twist": tw, "r_fist": 1.0, "r_thumb": 1.0,
					"hd_p": 6.0 if down else -4.0, "nk_p": 4.0 if down else 0.0}],
				[0.55, {"r_fwd": -63.0, "r_bend": -60.0}],
				[0.85, {"r_fwd": -55.0, "r_bend": -70.0}],
				[1.15, {"r_fwd": -63.0, "r_bend": -60.0, "hd_y": -6.0 if down else 4.0}],
				[1.55, {"r_fwd": -58.0, "r_bend": -66.0}],
			]]
		"clap":
			# hands meet in front of the chest a few times
			var k: Array = [[0.3, _both({"b_down": 70.0, "b_fwd": -48.0, "b_in": 20.0, "b_bend": -62.0,
				"b_swing": 40.0, "b_twist": 75.0, "b_flat": 1.0, "hd_p": -3.0})]]
			var t := 0.42
			for i in range(5):
				k.append([t, _both({"b_swing": 64.0})])
				k.append([t + 0.14, _both({"b_swing": 42.0})])
				t += 0.3
			return [t + 0.55, k]
		"dance":
			# seated "raise the roof": palms pushing up, shoulders and head rolling
			var k: Array = [[0.35, _both({"b_down": 25.0, "b_fwd": -20.0, "b_bend": -10.0, "b_swing": 0.0,
				"b_raise": -95.0, "b_twist": 90.0, "b_wp": -30.0, "b_flat": 1.0})]]
			var t := 0.55
			for i in range(6):
				var s: float = 1.0 if i % 2 == 0 else -1.0
				k.append([t, _both({"b_down": 12.0, "b_raise": -105.0}).merged({"sp_r": 6.0 * s, "sp_y": 7.0 * s,
					"hd_r": -6.0 * s, "hd_p": -6.0})])
				k.append([t + 0.21, _both({"b_down": 32.0, "b_raise": -88.0})])
				t += 0.42
			return [t + 0.5, k]
		"cutthroat":
			# eyes on the victim, thumb drawn slowly across the throat
			return [2.3, [
				[0.40, {"r_down": 60.0, "r_fwd": -42.0, "r_in": 60.0, "r_bend": -96.0, "r_swing": 30.0,
					"r_twist": 0.0, "r_fist": 1.0, "r_thumb": 1.0, "hd_p": 6.0}],
				[0.65, {"r_in": 70.0}],
				[1.30, {"r_in": 28.0, "r_swing": 5.0}],
				[1.60, {"r_in": 28.0}],
			]]
		"staredown":
			# slow turn towards the target, lean in, chin down; hold it
			return [3.4, [
				[0.80, {"look": 1.0, "sp_p": 8.0, "hd_p": 6.0}],
				[1.40, {"look": 1.0, "sp_p": 12.0, "hd_p": 10.0}],
				[2.70, {"look": 1.0, "sp_p": 12.0, "hd_p": 9.0}],
			]]
		"fist_pump":
			# LET'S GO: fist thrown up and forward, then yanked down to the ribs, twice
			return [2.4, [
				[0.28, {"r_down": 45.0, "r_fwd": -80.0, "r_in": 10.0, "r_bend": -60.0, "r_swing": 10.0, "r_fist": 1.0,
					"sp_p": -4.0, "hd_p": -10.0}],
				[0.52, {"r_down": 72.0, "r_fwd": -8.0, "r_in": 0.0, "r_bend": -112.0, "sp_p": 7.0, "hd_p": 6.0,
					"r_drop": -4.0}],
				[0.78, {"r_down": 48.0, "r_fwd": -75.0, "r_bend": -65.0, "sp_p": -2.0, "hd_p": -8.0, "r_drop": 0.0}],
				[1.02, {"r_down": 74.0, "r_fwd": -5.0, "r_bend": -115.0, "sp_p": 9.0, "hd_p": 8.0, "r_drop": -5.0}],
				[1.65, {"r_fwd": -15.0, "r_bend": -100.0, "sp_p": 4.0, "hd_p": 2.0, "r_drop": 0.0}],
			]]
		"high_five":
			# both arms up over the head, fists shaking, then back down
			return [2.3, [
				[0.35, _both({"b_down": -50.0, "b_fwd": -35.0, "b_bend": -20.0, "b_swing": 0.0, "b_fist": 0.9}).merged(
					{"hd_p": -14.0, "sp_p": -6.0})],
				[0.60, _both({"b_down": -60.0, "b_bend": -10.0})],
				[0.85, _both({"b_down": -48.0, "b_bend": -25.0})],
				[1.10, _both({"b_down": -58.0, "b_bend": -12.0})],
				[1.60, _both({"b_down": 35.0, "b_fwd": -40.0, "b_bend": -60.0}).merged({"hd_p": -2.0, "sp_p": 0.0})],
			]]
		"sigh":
			# breathe in (shoulders rise), let it all out: shoulders drop, lean back,
			# rub the brow with one hand, shake the head a little
			return [3.2, [
				[0.45, _both({"b_drop": -7.0, "ch_p": -4.0, "hd_p": -5.0})],
				[0.95, _both({"b_drop": 8.0}).merged({"sp_p": -6.0, "ch_p": 2.0, "hd_p": 14.0, "nk_p": 8.0})],
				[1.35, {"r_down": 66.0, "r_fwd": -62.0, "r_in": 35.0, "r_bend": -128.0, "r_swing": 25.0,
					"r_twist": 30.0, "r_wp": 25.0, "r_flat": 1.0, "hd_p": 20.0, "hd_y": -4.0}],
				[1.75, {"r_in": 42.0, "hd_y": 4.0}],
				[2.15, {"r_in": 34.0, "hd_y": -4.0}],
				[2.55, _both({"b_drop": 4.0}).merged({"hd_y": 0.0, "hd_p": 10.0, "sp_p": -3.0})],
			]]
		"flail":
			# arms thrown up in disbelief, then dropped heavily on the table
			return [2.1, [
				[0.30, _both({"b_down": 5.0, "b_fwd": -55.0, "b_bend": -40.0, "b_swing": -10.0, "b_twist": 60.0,
					"b_flat": 1.0, "sp_p": -8.0, "hd_p": -16.0})],
				[0.80, _both({"b_down": 0.0, "b_fwd": -60.0, "hd_p": -18.0})],
				[1.05, _both({"b_down": 75.0, "b_fwd": -38.0, "b_bend": -50.0, "b_twist": 0.0, "b_flat": 0.0,
					"sp_p": 6.0, "hd_p": 10.0})],
				[1.30, _both({"b_fwd": -30.0, "b_bend": -58.0})],
			]]
		"chip_shuffle":
			# one-handed chip riffle beside the cards (table_view puts the chips
			# under the hand); fingers working, eyes on the table
			var k: Array = [[0.40, {"r_down": 72.0, "r_fwd": -50.0, "r_in": -6.0, "r_bend": -32.0, "r_swing": 6.0,
				"r_wp": -22.0, "r_fist": 0.35, "sp_p": 6.0, "hd_p": 10.0, "hd_y": -10.0}]]
			var t := 0.6
			for i in range(6):
				k.append([t, {"r_fist": 0.55, "r_wy": -6.0, "r_wp": -18.0}])
				k.append([t + 0.3, {"r_fist": 0.25, "r_wy": 6.0, "r_wp": -10.0}])
				t += 0.62
			return [t + 0.5, k]
		"rake":
			# lean in, both arms reach round the pot, sweep it back to the stack
			return [2.0, [
				[0.40, _both({"b_down": 70.0, "b_fwd": -62.0, "b_in": -12.0, "b_bend": -14.0, "b_swing": 30.0,
					"b_wp": 8.0, "b_flat": 1.0}).merged({"sp_p": 18.0, "hd_p": 10.0})],
				[0.62, _both({"b_fwd": -60.0, "b_in": -6.0, "b_swing": 40.0}).merged({"sp_p": 20.0})],
				[1.35, _both({"b_fwd": -32.0, "b_in": 4.0, "b_bend": -55.0, "b_swing": 38.0}).merged({"sp_p": 4.0, "hd_p": 6.0})],
				[1.60, _both({"b_flat": 0.0})],
			]]
		"shove":
			# all-in: lean in, both hands behind the whole stack, push it all forward
			return [1.7, [
				[0.30, _both({"b_down": 66.0, "b_fwd": -40.0, "b_in": 8.0, "b_bend": -60.0, "b_swing": 26.0,
					"b_wp": -14.0, "b_flat": 1.0}).merged({"sp_p": 8.0, "hd_p": 6.0})],
				[0.75, _both({"b_down": 70.0, "b_fwd": -66.0, "b_in": 2.0, "b_bend": -10.0, "b_swing": 22.0,
					"b_wp": -22.0}).merged({"sp_p": 22.0, "ch_p": 6.0, "hd_p": -6.0})],
				[1.05, _both({"b_fwd": -62.0, "b_bend": -14.0}).merged({"sp_p": 20.0, "hd_p": -4.0})],
				[1.35, _both({"b_flat": 0.0})],
			]]
		"bet":
			# slide a stack forward with the fingertips, let go, hand back
			return [1.15, [
				[0.25, {"r_fwd": -42.0, "r_bend": -40.0, "r_swing": 18.0, "r_wp": 6.0, "r_fist": 0.3, "sp_p": 4.0}],
				[0.55, {"r_fwd": -56.0, "r_bend": -16.0, "r_swing": 22.0, "sp_p": 8.0}],
				[0.70, {"r_fist": 0.0, "r_wp": -6.0}],
			]]
		"check":
			# two knocks on the felt with the fingers
			return [0.95, [
				[0.18, {"r_fwd": -38.0, "r_bend": -66.0, "r_wp": -22.0, "r_fist": 0.5}],
				[0.30, {"r_wp": 12.0}],
				[0.42, {"r_wp": -16.0}],
				[0.54, {"r_wp": 12.0}],
				[0.68, {"r_wp": -8.0}],
			]]
		"fold":
			# flick the cards away towards the middle
			return [1.0, [
				[0.22, {"r_fwd": -36.0, "r_bend": -62.0, "r_swing": 30.0, "r_wp": -10.0, "r_fist": 0.4, "sp_p": 2.0}],
				[0.45, {"r_fwd": -54.0, "r_bend": -22.0, "r_swing": 18.0, "r_wp": 14.0, "r_fist": 0.0, "r_flat": 1.0}],
				[0.62, {"r_flat": 0.0}],
			]]
	return []
