extends RefCounted
## The things players put on the table in front of them: drinks and table
## items from the wardrobe shop (Wardrobe.TABLE_SLOTS). Each is built from
## simple shapes, sitting on y = 0 (the felt), facing +Z (towards its owner).
##   var n: Node3D = TableProps.build("beer")
## Unknown names give an empty node, so an old client never breaks.

const SCALE := 1.5      # bigger than life so they read from across the table


static func build(prop: String) -> Node3D:
	var root := Node3D.new()
	root.name = "Prop_" + prop
	var body := Node3D.new()
	body.scale = Vector3.ONE * SCALE
	root.add_child(body)
	match prop:
		"coffee": _coffee(body)
		"beer": _beer(body)
		"whiskey": _whiskey(body)
		"martini": _martini(body)
		"champagne": _champagne(body)
		"dice": _dice(body)
		"cigar": _cigar(body)
		"lighter": _lighter(body)
		"revolver": _revolver(body)
		"cash": _cash(body)
		"gold_bar": _gold_bar(body)
		"vodka": _vodka(body)
		"car_keys": _car_keys(body)
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return root


# ====================================================================== helpers

static func _mat(color: Color, rough: float = 0.5, metal: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	if color.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func _glass() -> StandardMaterial3D:
	var m := _mat(Color(0.85, 0.93, 1.0, 0.28), 0.05, 0.0)
	m.metallic_specular = 1.0
	return m


static func _glow(color: Color, energy: float) -> StandardMaterial3D:
	var m := _mat(color, 0.4)
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	return m


static func _cyl(p: Node3D, r_top: float, r_bot: float, h: float, y: float, m: Material, segs: int = 24) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = r_top
	mesh.bottom_radius = r_bot
	mesh.height = h
	mesh.radial_segments = segs
	mesh.rings = 1
	return _add(p, mesh, m, Vector3(0, y + h * 0.5, 0))


static func _box(p: Node3D, size: Vector3, pos: Vector3, m: Material, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := _add(p, mesh, m, pos)
	mi.rotation_degrees = rot_deg
	return mi


static func _sphere(p: Node3D, r: float, pos: Vector3, m: Material) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = r
	mesh.height = r * 2.0
	mesh.radial_segments = 16
	mesh.rings = 8
	return _add(p, mesh, m, pos)


static func _add(p: Node3D, mesh: Mesh, m: Material, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	p.add_child(mi)
	return mi


# ====================================================================== drinks

static func _coffee(p: Node3D) -> void:
	var cup := _mat(Color(0.95, 0.94, 0.90), 0.3)
	_cyl(p, 0.07, 0.075, 0.006, 0.0, cup, 32)                 # saucer
	_cyl(p, 0.042, 0.034, 0.07, 0.006, cup)                   # cup
	_cyl(p, 0.038, 0.038, 0.002, 0.066, _mat(Color(0.22, 0.12, 0.06), 0.2))
	var handle := TorusMesh.new()
	handle.inner_radius = 0.014
	handle.outer_radius = 0.021
	var h := _add(p, handle, cup, Vector3(0.045, 0.045, 0))
	h.rotation_degrees = Vector3(90, 0, 0)


static func _beer(p: Node3D) -> void:
	var brown := _mat(Color(0.30, 0.15, 0.04, 0.92), 0.15)
	_cyl(p, 0.032, 0.032, 0.13, 0.0, brown)                   # body
	_cyl(p, 0.013, 0.032, 0.05, 0.13, brown)                  # shoulder
	_cyl(p, 0.013, 0.013, 0.05, 0.18, brown)                  # neck
	_cyl(p, 0.015, 0.015, 0.008, 0.23, _mat(Color(0.85, 0.72, 0.25), 0.3, 0.8))   # cap
	_cyl(p, 0.0335, 0.0335, 0.06, 0.03, _mat(Color(0.92, 0.86, 0.70), 0.6))       # label
	_cyl(p, 0.0337, 0.0337, 0.012, 0.055, _mat(Color(0.75, 0.10, 0.12), 0.6))     # label stripe


static func _whiskey(p: Node3D) -> void:
	_cyl(p, 0.045, 0.042, 0.09, 0.0, _glass())
	_cyl(p, 0.040, 0.040, 0.012, 0.0, _mat(Color(0.85, 0.85, 0.9, 0.5), 0.05))     # thick base
	_cyl(p, 0.039, 0.038, 0.045, 0.012, _mat(Color(0.75, 0.40, 0.08, 0.75), 0.05))  # whiskey
	var ice := _mat(Color(0.92, 0.97, 1.0, 0.55), 0.05)
	_box(p, Vector3(0.035, 0.035, 0.035), Vector3(-0.008, 0.055, 0.004), ice, Vector3(12, 25, 8))
	_box(p, Vector3(0.028, 0.028, 0.028), Vector3(0.014, 0.06, -0.012), ice, Vector3(-10, 50, 18))


static func _martini(p: Node3D) -> void:
	var g := _glass()
	_cyl(p, 0.035, 0.038, 0.004, 0.0, g)                      # foot
	_cyl(p, 0.004, 0.004, 0.10, 0.004, g)                     # stem
	_cyl(p, 0.065, 0.004, 0.075, 0.104, g)                    # bowl
	_cyl(p, 0.052, 0.004, 0.06, 0.106, _mat(Color(0.92, 0.95, 0.80, 0.55), 0.05))
	_sphere(p, 0.011, Vector3(0.012, 0.15, 0), _mat(Color(0.35, 0.55, 0.15), 0.5))  # olive
	_box(p, Vector3(0.002, 0.002, 0.09), Vector3(0.012, 0.165, 0.0), _mat(Color(0.75, 0.6, 0.4)), Vector3(35, 0, 0))


static func _champagne(p: Node3D) -> void:
	var g := _glass()
	_cyl(p, 0.03, 0.033, 0.004, 0.0, g)
	_cyl(p, 0.004, 0.004, 0.09, 0.004, g)
	_cyl(p, 0.028, 0.012, 0.13, 0.094, g)
	_cyl(p, 0.025, 0.011, 0.10, 0.096, _mat(Color(0.98, 0.85, 0.45, 0.7), 0.05))
	var bubble := _mat(Color(1, 1, 1, 0.7), 0.1)
	for k in range(5):
		_sphere(p, 0.003, Vector3(sin(k * 2.1) * 0.01, 0.12 + k * 0.016, cos(k * 1.7) * 0.008), bubble)


## Viktor's vodka: a frosted bottle with a red label and a full shot glass.
static func _vodka(p: Node3D) -> void:
	var frost := _mat(Color(0.88, 0.94, 1.0, 0.45), 0.25)
	frost.metallic_specular = 1.0
	var bottle := Node3D.new()
	p.add_child(bottle)
	bottle.position = Vector3(-0.035, 0, -0.01)
	bottle.scale = Vector3.ONE * 0.8
	_cyl(bottle, 0.034, 0.036, 0.15, 0.0, frost)                                    # body
	_cyl(bottle, 0.031, 0.033, 0.13, 0.006, _mat(Color(0.95, 0.97, 1.0, 0.35), 0.05))  # the vodka
	_cyl(bottle, 0.014, 0.034, 0.04, 0.15, frost)                                   # shoulder
	_cyl(bottle, 0.012, 0.013, 0.045, 0.19, frost)                                  # neck
	_cyl(bottle, 0.014, 0.014, 0.022, 0.233, _mat(Color(0.70, 0.08, 0.10), 0.35, 0.4))  # red cap
	_cyl(bottle, 0.0365, 0.0375, 0.055, 0.045, _mat(Color(0.72, 0.06, 0.09), 0.5))   # label
	_cyl(bottle, 0.0368, 0.0378, 0.008, 0.085, _mat(Color(1.0, 0.78, 0.30), 0.3, 0.6))  # gold band
	_cyl(bottle, 0.0368, 0.0378, 0.008, 0.038, _mat(Color(1.0, 0.78, 0.30), 0.3, 0.6))
	# the shot glass, poured
	var shot := Node3D.new()
	p.add_child(shot)
	shot.position = Vector3(0.045, 0, 0.03)
	_cyl(shot, 0.019, 0.016, 0.05, 0.0, _glass())
	_cyl(shot, 0.016, 0.016, 0.01, 0.0, _mat(Color(0.85, 0.9, 0.95, 0.55), 0.05))   # thick base
	_cyl(shot, 0.0175, 0.0155, 0.03, 0.01, _mat(Color(0.95, 0.97, 1.0, 0.5), 0.05))


# ====================================================================== table items

static func _dice(p: Node3D) -> void:
	var red := _mat(Color(0.80, 0.06, 0.08, 0.95), 0.15)
	var pip := _mat(Color(0.98, 0.98, 0.98), 0.4)
	var s := 0.034
	for d in [[Vector3(-0.026, s * 0.5, 0.0), 18.0, 5], [Vector3(0.028, s * 0.5, 0.018), -27.0, 6]]:
		var die := Node3D.new()
		p.add_child(die)
		die.position = d[0]
		die.rotation_degrees.y = d[1]
		_box(die, Vector3(s, s, s), Vector3.ZERO, red)
		# pips on the top face
		var spots: Array = [[-1, -1], [1, 1], [0, 0], [-1, 1], [1, -1]] if d[2] == 5 else [[-1, -1], [-1, 0], [-1, 1], [1, -1], [1, 0], [1, 1]]
		for sp in spots:
			var c := CylinderMesh.new()
			c.top_radius = 0.0035
			c.bottom_radius = 0.0035
			c.height = 0.001
			c.radial_segments = 10
			_add(die, c, pip, Vector3(sp[0] * 0.009, s * 0.5 + 0.0003, sp[1] * 0.009))


static func _cigar(p: Node3D) -> void:
	# a heavy glass ashtray with a fat cigar resting across it, the tip glowing
	var tray := _mat(Color(0.20, 0.22, 0.25, 0.85), 0.1)
	_cyl(p, 0.075, 0.07, 0.025, 0.0, tray, 32)
	_cyl(p, 0.058, 0.058, 0.004, 0.024, _mat(Color(0.35, 0.33, 0.31), 0.9), 32)   # ash in the bowl
	var cigar := Node3D.new()
	p.add_child(cigar)
	cigar.position = Vector3(0.01, 0.035, 0.0)
	cigar.rotation_degrees = Vector3(0, 30, 6)
	var leaf := _mat(Color(0.40, 0.24, 0.12), 0.8)
	var body := CylinderMesh.new()
	body.top_radius = 0.0095
	body.bottom_radius = 0.0095
	body.height = 0.15
	body.radial_segments = 14
	var b := _add(cigar, body, leaf, Vector3.ZERO)
	b.rotation_degrees = Vector3(0, 0, 90)
	var band := CylinderMesh.new()
	band.top_radius = 0.0098
	band.bottom_radius = 0.0098
	band.height = 0.014
	var bb := _add(cigar, band, _mat(Color(0.78, 0.12, 0.12), 0.4), Vector3(-0.045, 0, 0))
	bb.rotation_degrees = Vector3(0, 0, 90)
	var tip := CylinderMesh.new()
	tip.top_radius = 0.0094
	tip.bottom_radius = 0.0094
	tip.height = 0.006
	var t := _add(cigar, tip, _glow(Color(1.0, 0.35, 0.05), 3.0), Vector3(0.078, 0, 0))
	t.rotation_degrees = Vector3(0, 0, 90)
	# a thin curl of smoke
	var smoke := CPUParticles3D.new()
	smoke.position = Vector3(0.08, 0.0, 0.0)
	smoke.amount = 14
	smoke.lifetime = 2.4
	smoke.direction = Vector3(0, 1, 0)
	smoke.spread = 8.0
	smoke.gravity = Vector3(0.01, 0.03, 0)
	smoke.initial_velocity_min = 0.04
	smoke.initial_velocity_max = 0.07
	smoke.scale_amount_min = 0.6
	smoke.scale_amount_max = 1.4
	var puff := QuadMesh.new()
	puff.size = Vector2(0.03, 0.03)
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.85, 0.85, 0.88, 0.16)
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	puff.material = sm
	smoke.mesh = puff
	cigar.add_child(smoke)


static func _lighter(p: Node3D) -> void:
	var gold := _mat(Color(1.0, 0.78, 0.30), 0.3, 0.55)
	var lighter := Node3D.new()
	p.add_child(lighter)
	lighter.rotation_degrees.y = 20.0
	_box(lighter, Vector3(0.038, 0.058, 0.014), Vector3(0, 0.029, 0), gold)          # body
	_box(lighter, Vector3(0.039, 0.003, 0.015), Vector3(0, 0.043, 0), _mat(Color(0.55, 0.42, 0.15), 0.4, 0.55))   # lid seam
	_box(lighter, Vector3(0.02, 0.02, 0.001), Vector3(0, 0.025, 0.0075), _mat(Color(0.75, 0.10, 0.12), 0.4, 0.3))  # badge


static func _revolver(p: Node3D) -> void:
	# lying flat on the felt, barrel pointing sideways
	var steel := _mat(Color(0.30, 0.31, 0.34), 0.3, 0.5)
	var wood := _mat(Color(0.40, 0.20, 0.09), 0.55)
	var gun := Node3D.new()
	p.add_child(gun)
	gun.position = Vector3(0, 0.014, 0)
	gun.rotation_degrees = Vector3(90, 15, 0)       # lying on its side
	var barrel := CylinderMesh.new()
	barrel.top_radius = 0.0075
	barrel.bottom_radius = 0.0075
	barrel.height = 0.13
	var br := _add(gun, barrel, steel, Vector3(0.065, 0.02, 0))
	br.rotation_degrees = Vector3(0, 0, 90)
	_box(gun, Vector3(0.13, 0.008, 0.008), Vector3(0.065, 0.031, 0), steel)            # top rib
	var drum := CylinderMesh.new()
	drum.top_radius = 0.019
	drum.bottom_radius = 0.019
	drum.height = 0.036
	drum.radial_segments = 6
	var dr := _add(gun, drum, steel, Vector3(-0.012, 0.012, 0))
	dr.rotation_degrees = Vector3(0, 0, 90)
	_box(gun, Vector3(0.05, 0.035, 0.018), Vector3(-0.03, 0.01, 0), steel)             # frame
	_box(gun, Vector3(0.03, 0.075, 0.022), Vector3(-0.065, -0.03, 0), wood, Vector3(0, 0, 22))   # grip
	_box(gun, Vector3(0.006, 0.014, 0.006), Vector3(-0.045, 0.034, 0), steel, Vector3(0, 0, -30))  # hammer
	var guard := TorusMesh.new()
	guard.inner_radius = 0.010
	guard.outer_radius = 0.013
	var g := _add(gun, guard, steel, Vector3(-0.025, -0.012, 0))
	g.rotation_degrees = Vector3(90, 0, 0)


static func _cash(p: Node3D) -> void:
	var bill := _mat(Color(0.55, 0.70, 0.50), 0.8)
	var edge := _mat(Color(0.88, 0.90, 0.82), 0.9)
	for k in range(3):
		var stack := Node3D.new()
		p.add_child(stack)
		stack.position = Vector3(0.0, k * 0.02, 0.0)
		stack.rotation_degrees.y = [0.0, 8.0, -6.0][k]
		_box(stack, Vector3(0.156, 0.02, 0.066), Vector3(0, 0.01, 0), edge)
		_box(stack, Vector3(0.157, 0.003, 0.067), Vector3(0, 0.0195, 0), bill)
		_box(stack, Vector3(0.03, 0.0215, 0.068), Vector3(0, 0.01, 0), _mat(Color(0.85, 0.65, 0.30), 0.6))   # paper band


static func _gold_bar(p: Node3D) -> void:
	var gold := _mat(Color(1.0, 0.76, 0.25), 0.25, 0.55)
	# a 4-sided tapered cylinder, turned square-on, then stretched into a bar
	var holder := Node3D.new()
	holder.scale = Vector3(1.9, 1.0, 0.9)
	p.add_child(holder)
	_cyl(holder, 0.045, 0.065, 0.04, 0.0, gold, 4).rotation_degrees.y = 45.0
	var stamp := _glow(Color(1.0, 0.9, 0.6), 0.15)
	_box(p, Vector3(0.06, 0.001, 0.025), Vector3(0, 0.0405, 0), stamp)


## The boss's car keys: a black key fob with a gold badge and two keys on a
## ring, lying on the felt. Only for whoever beat Viktor.
static func _car_keys(p: Node3D) -> void:
	var keys := Node3D.new()
	p.add_child(keys)
	keys.rotation_degrees.y = -25.0
	var black := _mat(Color(0.05, 0.05, 0.06), 0.35, 0.2)
	var gold := _mat(Color(1.0, 0.78, 0.30), 0.3, 0.6)
	var steel := _mat(Color(0.78, 0.80, 0.84), 0.25, 0.85)
	# the fob: a rounded black slab
	var fob := CapsuleMesh.new()
	fob.radius = 0.018
	fob.height = 0.075
	var f := _add(keys, fob, black, Vector3(-0.03, 0.008, 0))
	f.rotation_degrees = Vector3(0, 0, 90)
	f.scale = Vector3(0.45, 1.0, 1.0)            # flattened: local x is up once rotated
	_cyl(keys, 0.010, 0.010, 0.002, 0.0155, gold).position.x = -0.038              # badge
	_box(keys, Vector3(0.007, 0.002, 0.007), Vector3(-0.014, 0.0155, 0.0), _mat(Color(0.75, 0.1, 0.1), 0.4))  # lock button
	# the ring
	var ring := TorusMesh.new()
	ring.inner_radius = 0.013
	ring.outer_radius = 0.016
	_add(keys, ring, steel, Vector3(0.015, 0.002, 0.0))
	# two keys fanned out from the ring
	for k in range(2):
		var key := Node3D.new()
		keys.add_child(key)
		key.position = Vector3(0.028, 0.004 + 0.003 * k, 0.0)
		key.rotation_degrees.y = -20.0 + 40.0 * k
		_box(key, Vector3(0.022, 0.004, 0.02), Vector3(0.011, 0, 0), black if k == 0 else steel)   # head
		_box(key, Vector3(0.05, 0.003, 0.009), Vector3(0.046, 0, 0), steel)                       # blade
