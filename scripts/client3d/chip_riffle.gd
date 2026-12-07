extends Node3D
## Two short stacks of chips being riffled together with one hand, the way
## bored poker players do: the stacks are pressed side by side, the chips
## interleave into one stack, then the hand splits them again. table_view.gd
## keeps this under the player's hand while their "chip_shuffle" gesture plays.
##
##   var r = ChipRiffle.new(); add_child(r); r.start(seconds)

const PER_STACK := 5
const R := 0.026               # chip radius (a little over life size, so it reads)
const H := 0.0075              # chip thickness
const CYCLE := 0.62            # one riffle, in seconds (matches the gesture's finger rhythm)

var _chips: Array = []         # [MeshInstance3D, stack (0/1), index in its stack]
var _t := 0.0
var _len := 0.0
var _colors := [Color(0.80, 0.15, 0.15), Color(0.12, 0.12, 0.14)]


func _ready() -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = R
	mesh.bottom_radius = R
	mesh.height = H
	mesh.radial_segments = 20
	mesh.rings = 1
	for s in range(2):
		var m := StandardMaterial3D.new()
		m.albedo_color = _colors[s]
		m.roughness = 0.45
		for k in range(PER_STACK):
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.material_override = m
			add_child(mi)
			_chips.append([mi, s, k])
	visible = false


## Riffle for this many seconds, then disappear.
func start(seconds: float) -> void:
	_t = 0.0
	_len = seconds
	visible = true
	_place(0.0)


func _process(delta: float) -> void:
	if not visible:
		return
	_t += delta
	if _t >= _len:
		visible = false
		return
	_place(_t)


## Where every chip is at time t: split (two stacks touching), pushed
## together and interleaved (one tall stack, colours alternating), split again.
func _place(t: float) -> void:
	# come in and out of the hand: first and last 0.4 s just two stacks
	var active: float = smoothstep(0.35, 0.6, t) * (1.0 - smoothstep(_len - 0.6, _len - 0.3, t))
	var phase: float = fmod(maxf(t - 0.6, 0.0), CYCLE) / CYCLE
	# 0..0.45 squeeze in, 0.45..0.6 square up, 0.6..1 lift and split
	var merged: float = smoothstep(0.05, 0.45, phase) * (1.0 - smoothstep(0.62, 0.95, phase))
	merged *= active
	for c in _chips:
		var mi: MeshInstance3D = c[0]
		var s: int = c[1]
		var k: int = c[2]
		var side: float = -1.0 if s == 0 else 1.0
		var apart := Vector3(side * R * 1.02, H * (float(k) + 0.5), 0.0)
		# interleaved: alternate colours, one stack in the middle
		var slot: int = k * 2 + s
		var together := Vector3(0.0, H * (float(slot) + 0.5), 0.0)
		var p: Vector3 = apart.lerp(together, merged)
		# the inner edges lift as they are pushed in (the riffle "fan")
		var tilt: float = sin(merged * PI) * 14.0 * active
		mi.position = p
		mi.rotation_degrees = Vector3(0.0, 0.0, -side * tilt)
