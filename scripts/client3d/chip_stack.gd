extends Node3D
## A small stack of stylized chips that shows an amount, with an optional label.
## Replace the chip mesh in _init() with a real model later; callers only use
## set_amount().

const DENOMS := [5000, 1000, 500, 100, 25, 5, 1]
const COLORS := [
	Color(0.95, 0.50, 0.10), Color(0.95, 0.78, 0.20), Color(0.55, 0.25, 0.80),
	Color(0.12, 0.12, 0.14), Color(0.15, 0.60, 0.30), Color(0.80, 0.15, 0.15),
	Color(0.92, 0.92, 0.92),
]
const RADIUS := 0.07
const HEIGHT := 0.016
const MAX_PER_COLUMN := 12
const MAX_COLUMNS := 3

static var _mesh: CylinderMesh = null
static var _mats: Dictionary = {}

var amount := 0
var show_label := true
var prefix := ""

var _label: Label3D
var _chips_root: Node3D


func _init() -> void:
	if _mesh == null:
		_mesh = CylinderMesh.new()
		_mesh.top_radius = RADIUS
		_mesh.bottom_radius = RADIUS
		_mesh.height = HEIGHT
		_mesh.radial_segments = 32
		_mesh.rings = 1
	_chips_root = Node3D.new()
	add_child(_chips_root)
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 36
	_label.pixel_size = 0.0035
	_label.outline_size = 10
	_label.modulate = Color(1.0, 0.92, 0.6)
	_label.no_depth_test = true
	add_child(_label)
	visible = false


const ChipShader = preload("res://scripts/client3d/chip.gdshader")


func _material(idx: int) -> ShaderMaterial:
	if not _mats.has(idx):
		var m := ShaderMaterial.new()
		m.shader = ChipShader
		m.set_shader_parameter("base_color", COLORS[idx])
		# white chips get dark spots, every other colour white ones
		var spot: Color = Color(0.15, 0.2, 0.45) if idx == COLORS.size() - 1 else Color(0.96, 0.95, 0.90)
		m.set_shader_parameter("spot_color", spot)
		m.set_shader_parameter("radius", RADIUS)
		m.set_shader_parameter("half_height", HEIGHT * 0.5)
		_mats[idx] = m
	return _mats[idx]


func set_amount(a: int) -> void:
	amount = a
	for c in _chips_root.get_children():
		_chips_root.remove_child(c)
		c.queue_free()
	if a <= 0:
		visible = false
		return
	visible = true

	# Break the amount into denominations, biggest first.
	var remaining: int = a
	var cols: Array = []
	for i in range(DENOMS.size()):
		var d: int = DENOMS[i]
		var n: int = floori(remaining / float(d))
		if n > 0:
			cols.append([i, n])
			remaining -= n * d
	if cols.size() > MAX_COLUMNS:
		cols = cols.slice(0, MAX_COLUMNS)

	var tallest := 0
	for j in range(cols.size()):
		var idx: int = cols[j][0]
		var count: int = mini(cols[j][1], MAX_PER_COLUMN)
		tallest = maxi(tallest, count)
		var x: float = (float(j) - float(cols.size() - 1) * 0.5) * (RADIUS * 2.2)
		for k in range(count):
			var mi := MeshInstance3D.new()
			mi.mesh = _mesh
			mi.material_override = _material(idx)
			mi.position = Vector3(x, HEIGHT * (float(k) + 0.5), 0.0)
			_chips_root.add_child(mi)

	_label.visible = show_label
	_label.text = prefix + str(a)
	_label.position = Vector3(0.0, HEIGHT * float(tallest) + 0.14, 0.0)
