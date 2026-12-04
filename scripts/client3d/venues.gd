extends RefCounted
## The four venues. A venue is only LOOKS: environment, lights, props, and the
## colours of the table. The poker logic never knows which venue is active.
##
## SWAPPING IN BETTER MODELS LATER
##   "table_model" / "chair_model": path to a .glb/.tscn (e.g. "res://assets/models/rooftop_table.glb").
##   If the path is set and the file exists, table_view.gd uses it instead of the
##   built-in primitive table/chair. Keep the felt top at y = 0.8 and the table
##   roughly 3.4 m x 2.1 m so cards, chips and seats still line up.
##   To replace a whole venue, replace its _build_xxx() function with one that
##   instances your own scene into `root`.
##
## BACKGROUND LIFE
##   Every venue gets an Ambient node (ambient.gd) for people, cars, boats and
##   blinking lights. The player's own seat looks towards -Z, so each venue
##   puts its showpiece there. Keep people and props outside an ellipse of
##   about 4.2 m x 3.4 m around the main table, or they collide with the seats.
##
## CAMERA
##   "cam_min" / "cam_max": the box the camera must stay inside (walls, ceiling).
##   Anything hanging over the main table goes in the "overhead" group (see
##   overhead_begin/end); it is hidden while the camera looks down from above
##   "overhead_y", so the top view sees the cards and not the lamp.

const Ambient = preload("res://scripts/client3d/ambient.gd")

const VENUES := [
	{
		"name": "The Vault",
		"subtitle": "casino floor",
		"felt": Color(0.04, 0.30, 0.17),
		"rim": Color(0.09, 0.04, 0.03),
		"light_color": Color(1.0, 0.82, 0.55),
		"light_energy": 9.0,
		"table_model": "",
		"chair_model": "res://assets/models/ArmChair_01/ArmChair_01_1k.gltf",
		"cam_min": Vector3(-14.3, 0.35, -15.3),
		"cam_max": Vector3(14.3, 4.7, 9.3),
		"overhead_y": 3.4,
	},
	{
		"name": "Skyline Terrace",
		"subtitle": "Manhattan night bar",
		"felt": Color(0.07, 0.20, 0.30),
		"rim": Color(0.30, 0.18, 0.10),
		"light_color": Color(1.0, 0.88, 0.70),
		"light_energy": 10.0,
		"table_model": "",
		"chair_model": "res://assets/models/dining_chair_02/dining_chair_02_1k.gltf",
		"cam_min": Vector3(-10.6, 0.35, -9.6),
		"cam_max": Vector3(10.6, 8.0, 7.6),
		"overhead_y": 3.7,
	},
	{
		"name": "Neon Alley",
		"subtitle": "under the highways",
		"felt": Color(0.30, 0.05, 0.08),
		"rim": Color(0.08, 0.08, 0.10),
		"light_color": Color(1.0, 0.85, 0.60),
		"light_energy": 10.0,
		"table_model": "",
		"chair_model": "res://assets/models/ArmChair_01/ArmChair_01_1k.gltf",
		"cam_min": Vector3(-4.2, 0.35, -15.4),
		"cam_max": Vector3(4.2, 4.85, 11.4),     # under the lantern wires
		"overhead_y": 3.6,
	},
	{
		"name": "Sunset Cove",
		"subtitle": "marina restaurant at sunset",
		"felt": Color(0.05, 0.40, 0.42),
		"rim": Color(0.55, 0.38, 0.20),
		"light_color": Color(1.0, 0.80, 0.60),
		"light_energy": 8.0,
		"table_model": "",
		"chair_model": "res://assets/models/gallinera_chair/gallinera_chair_1k.gltf",
		"cam_min": Vector3(-10.6, 0.35, -6.6),
		"cam_max": Vector3(10.6, 7.0, 5.6),
		"overhead_y": 2.9,
	},
]


## Wrap the building of things that hang over the main table:
##   var k := overhead_begin(root)  ...lamps, beams...  overhead_end(root, k)
## Everything added in between, except the lights themselves, joins "overhead".
static func overhead_begin(root: Node3D) -> int:
	return root.get_child_count()


static func overhead_end(root: Node3D, start: int) -> void:
	for i in range(start, root.get_child_count()):
		var c: Node = root.get_child(i)
		if not (c is Light3D):
			c.add_to_group("overhead")


static func names() -> Array:
	var out: Array = []
	for v in VENUES:
		out.append("%s - %s" % [v["name"], v["subtitle"]])
	return out


static func build(index: int, root: Node3D) -> void:
	var amb = Ambient.new()
	amb.rng.seed = 1000 + index
	root.add_child(amb)
	match index:
		0:
			_build_vault(root, amb)
		1:
			_build_rooftop(root, amb)
		2:
			_build_alley(root, amb)
		3:
			_build_marina(root, amb)


# ====================================================================== helpers

static func mat(color: Color, rough: float = 0.8, metal: float = 0.0, emit: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emit
	return m


static func box(root: Node3D, pos: Vector3, size: Vector3, m: Material, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = pos
	mi.rotation_degrees = rot_deg
	root.add_child(mi)
	return mi


static func cyl(root: Node3D, pos: Vector3, radius: float, height: float, m: Material, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 24
	mi.mesh = cm
	mi.material_override = m
	mi.position = pos
	mi.rotation_degrees = rot_deg
	root.add_child(mi)
	return mi


static func cone(root: Node3D, pos: Vector3, bottom_radius: float, height: float, m: Material, segments: int = 24) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0
	cm.bottom_radius = bottom_radius
	cm.height = height
	cm.radial_segments = segments
	mi.mesh = cm
	mi.material_override = m
	mi.position = pos
	root.add_child(mi)
	return mi


static func sph(root: Node3D, pos: Vector3, radius: float, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 16
	sm.rings = 8
	mi.mesh = sm
	mi.material_override = m
	mi.position = pos
	root.add_child(mi)
	return mi


static func omni(root: Node3D, pos: Vector3, color: Color, energy: float, range_m: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = range_m
	l.position = pos
	root.add_child(l)
	return l


static func make_env(root: Node3D, sky_top: Color, sky_horizon: Color, ground: Color,
		ambient: Color, ambient_energy: float, fog_color: Color, fog_density: float) -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = sky_top
	sky_mat.sky_horizon_color = sky_horizon
	sky_mat.ground_horizon_color = sky_horizon
	sky_mat.ground_bottom_color = ground
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = ambient
	env.ambient_light_energy = ambient_energy
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.8
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.2
	env.fog_enabled = true
	env.fog_light_color = fog_color
	env.fog_density = fog_density
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)


## Tiny image of random lit windows (1 pixel = 1 window), used as an emission texture.
static func window_texture(seed_value: int, lit_chance: float) -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var w := 16
	var h := 32
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 1.0))
	for y in range(1, h, 2):
		for x in range(1, w, 2):
			if rng.randf() < lit_chance:
				var c := Color(1.0, 0.82, 0.50)
				if rng.randf() > 0.7:
					c = Color(0.60, 0.85, 1.0)
				img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


static var _building_mats: Dictionary = {}

## Shared between buildings of about the same size, so a skyline of 90 towers
## costs a handful of materials instead of 90.
static func building_mat(tex: ImageTexture, base: Color, w: float, h: float, glow: float) -> StandardMaterial3D:
	w = maxf(2.0, snappedf(w, 3.0))
	h = maxf(6.0, snappedf(h, 12.0))
	var key: String = "%d|%s|%.1f|%.1f|%.2f" % [tex.get_instance_id(), base.to_html(), w, h, glow]
	if _building_mats.has(key):
		return _building_mats[key]
	var m := StandardMaterial3D.new()
	_building_mats[key] = m
	m.albedo_color = base
	m.roughness = 0.85
	m.emission_enabled = true
	m.emission = Color(1.0, 1.0, 1.0)
	m.emission_texture = tex
	m.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY   # only the window pixels glow
	m.emission_energy_multiplier = glow
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.uv1_scale = Vector3(w / 3.0, h / 6.0, 1.0)
	return m


static func string_lights(root: Node3D, a: Vector3, b: Vector3, count: int, sag: float, color: Color, energy: float) -> void:
	var bulb := mat(color, 0.5, 0.0, energy)
	for i in range(count + 1):
		var t: float = float(i) / float(count)
		var p: Vector3 = a.lerp(b, t)
		p.y -= sin(t * PI) * sag
		sph(root, p, 0.07, bulb)


## Yaw (degrees) that makes something at `from` face `to` (models face +Z).
static func face(from: Vector3, to: Vector3) -> float:
	return rad_to_deg(atan2(to.x - from.x, to.z - from.z))


## A simple chair whose sitter faces `yaw_deg`. Returns the seat position.
static func chair(root: Node3D, pos: Vector3, yaw_deg: float, m: Material, seat_h: float = 0.47) -> void:
	var n := Node3D.new()
	n.position = pos
	n.rotation_degrees.y = yaw_deg
	root.add_child(n)
	box(n, Vector3(0, seat_h - 0.03, 0.02), Vector3(0.48, 0.06, 0.46), m)
	box(n, Vector3(0, seat_h + 0.30, -0.22), Vector3(0.48, 0.60, 0.05), m)
	cyl(n, Vector3(0, (seat_h - 0.06) * 0.5, 0.02), 0.035, seat_h - 0.06, m)


## A tall stool (bar, slot machine).
static func stool(root: Node3D, pos: Vector3, m: Material, seat_h: float = 0.72) -> void:
	cyl(root, pos + Vector3(0, seat_h - 0.03, 0), 0.20, 0.06, m)
	cyl(root, pos + Vector3(0, (seat_h - 0.06) * 0.5, 0), 0.03, seat_h - 0.06, m)
	cyl(root, pos + Vector3(0, 0.02, 0), 0.22, 0.04, m)


## A round table with a cloth, for diners / drinkers.
static func round_table(root: Node3D, pos: Vector3, radius: float, top: Material, leg: Material, h: float = 0.76) -> void:
	cyl(root, pos + Vector3(0, h - 0.02, 0), radius, 0.04, top)
	cyl(root, pos + Vector3(0, h * 0.5, 0), 0.05, h, leg)
	cyl(root, pos + Vector3(0, 0.02, 0), radius * 0.5, 0.04, leg)


## A car: body, cabin, headlights (front = +Z) and tail lights.
static func car(color: Color) -> Node3D:
	var n := Node3D.new()
	var paint := mat(color, 0.35, 0.5)
	box(n, Vector3(0, 0.45, 0), Vector3(1.8, 0.55, 4.2), paint)
	box(n, Vector3(0, 0.92, -0.2), Vector3(1.55, 0.45, 2.1), mat(Color(0.05, 0.06, 0.08), 0.1, 0.3))
	var head := mat(Color(1.0, 0.95, 0.8), 0.5, 0.0, 6.0)
	var tail := mat(Color(1.0, 0.08, 0.05), 0.5, 0.0, 5.0)
	for x in [-0.65, 0.65]:
		box(n, Vector3(x, 0.55, 2.11), Vector3(0.35, 0.14, 0.04), head)
		box(n, Vector3(x, 0.55, -2.11), Vector3(0.35, 0.12, 0.04), tail)
	return n


## A yacht: hull, deck, cabin, mast. Bow points +Z.
static func yacht(length: float, hull_color: Color) -> Node3D:
	var n := Node3D.new()
	var hull := mat(hull_color, 0.4)
	var w: float = length * 0.3
	box(n, Vector3(0, 0.0, 0), Vector3(w, 0.9, length * 0.8), hull)
	var bow := cone(n, Vector3(0, 0.0, length * 0.4 + 0.0), w * 0.5, 0.9, hull, 4)
	bow.rotation_degrees = Vector3(90, 45, 0)
	bow.scale = Vector3(1.0, length * 0.25, 0.7)
	box(n, Vector3(0, 0.47, -length * 0.05), Vector3(w * 0.95, 0.06, length * 0.75), mat(Color(0.75, 0.6, 0.42), 0.7))
	box(n, Vector3(0, 0.85, -length * 0.08), Vector3(w * 0.7, 0.7, length * 0.32), mat(Color(0.95, 0.95, 0.95), 0.4))
	box(n, Vector3(0, 0.95, length * 0.08), Vector3(w * 0.68, 0.32, 0.05), mat(Color(0.1, 0.15, 0.2), 0.1, 0.4))
	if length > 9.0:
		cyl(n, Vector3(0, length * 0.6, 0), 0.06, length * 1.1, mat(Color(0.85, 0.85, 0.85), 0.3, 0.6))
	return n


## A carpet pattern (casino-style diamonds and dots) as a repeating texture.
static func carpet_texture(base: Color, line: Color, dot: Color) -> ImageTexture:
	var n := 64
	var img := Image.create_empty(n, n, false, Image.FORMAT_RGBA8)
	for y in range(n):
		for x in range(n):
			var u: float = absf(float(x) - 31.5)
			var v: float = absf(float(y) - 31.5)
			var c: Color = base
			var diamond: float = u + v
			if absf(diamond - 28.0) < 1.6 or absf(diamond - 22.0) < 0.8:
				c = line
			elif diamond < 8.0:
				c = dot
			elif (x + y) % 16 == 0 and (x - y) % 16 == 0:
				c = dot.darkened(0.3)
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func glow_text(root: Node3D, pos: Vector3, text: String, color: Color, font_px: int, yaw_deg: float) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = font_px
	l.pixel_size = 0.01
	l.modulate = color
	l.outline_size = 14
	l.outline_modulate = Color(color.r * 0.3, color.g * 0.3, color.b * 0.3, 1.0)
	l.position = pos
	l.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	root.add_child(l)
	return l


# ====================================================================== rendering helpers (step 5)

static var _tex_cache: Dictionary = {}
static var _tex_mats: Dictionary = {}


static func _tex(path: String) -> Texture2D:
	if not _tex_cache.has(path):
		_tex_cache[path] = load(path) if ResourceLoader.exists(path) else null
	return _tex_cache[path]


## A material from a Poly Haven texture set in res://assets/textures/
## (name_diff.jpg, name_nor.jpg, name_rough.jpg). `tint` multiplies the colour,
## `tile` is how many metres one copy of the texture covers. `albedo` replaces
## the colour map (the casino carpet pattern keeps the carpet's bumps).
## Falls back to a plain colour if the files are missing.
static func tex_mat(tex_name: String, tint: Color = Color(1, 1, 1), tile: float = 2.0,
		rough_scale: float = 1.0, metal: float = 0.0, albedo: Texture2D = null) -> StandardMaterial3D:
	var key: String = "%s|%s|%.2f|%.2f|%.2f|%d" % [tex_name, tint.to_html(), tile, rough_scale, metal,
		albedo.get_instance_id() if albedo != null else 0]
	if _tex_mats.has(key):
		return _tex_mats[key]
	var base: String = "res://assets/textures/" + tex_name
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	var diff: Texture2D = albedo if albedo != null else _tex(base + "_diff.jpg")
	if diff != null:
		m.albedo_texture = diff
	var nor: Texture2D = _tex(base + "_nor.jpg")
	if nor != null:
		m.normal_enabled = true
		m.normal_texture = nor
		m.normal_scale = 1.0
	var rough: Texture2D = _tex(base + "_rough.jpg")
	if rough != null:
		m.roughness_texture = rough
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.roughness = rough_scale
	m.metallic = metal
	# world-space projection: the texture is the same size on every box, big or small
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE / maxf(0.1, tile)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_tex_mats[key] = m
	return m


## Lighting and sky from a real HDR photo (res://assets/hdri/name.hdr): the
## sky you see, the ambient light and the reflections all come from it.
## Falls back to a plain gradient sky if the file is missing.
static func sky_env(root: Node3D, hdri: String, sky_energy: float, ambient_energy: float,
		exposure: float, fog_color: Color, fog_density: float, show_sky: bool = true,
		ambient_tint: Color = Color(1, 1, 1)) -> Environment:
	var env := Environment.new()
	var panorama: Texture2D = _tex("res://assets/hdri/%s.hdr" % hdri)
	var sky := Sky.new()
	if panorama != null:
		var pm := PanoramaSkyMaterial.new()
		pm.panorama = panorama
		pm.energy_multiplier = sky_energy
		sky.sky_material = pm
	else:
		sky.sky_material = ProceduralSkyMaterial.new()
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.sky = sky
	if show_sky:
		env.background_mode = Environment.BG_SKY
	else:
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.01, 0.01, 0.012)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = ambient_energy
	env.ambient_light_color = ambient_tint
	env.ambient_light_sky_contribution = 0.85
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = exposure
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.8      # only real lights glow, not white cards under the lamp
	env.ssao_enabled = true
	env.ssao_radius = 0.8
	env.ssao_intensity = 1.6
	env.ssil_enabled = false
	env.ssr_enabled = false
	env.fog_enabled = fog_density > 0.0
	env.fog_light_color = fog_color
	env.fog_density = fog_density
	env.fog_sky_affect = 0.25
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.08
	env.adjustment_contrast = 1.05
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	return env


## A soft-edged spot light (pendant lamps, downlights over tables).
static func spot(root: Node3D, pos: Vector3, color: Color, energy: float, range_m: float, angle: float = 40.0, shadows: bool = false) -> SpotLight3D:
	var l := SpotLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.spot_range = range_m
	l.spot_angle = angle
	l.spot_angle_attenuation = 1.6
	l.shadow_enabled = shadows
	l.position = pos
	l.rotation_degrees = Vector3(-90, 0, 0)
	root.add_child(l)
	return l


## A door that swings on its hinge. Returns the hinge (Ambient turns it).
## `pos` is the middle of the doorway, the door faces `yaw_deg`.
static func swing_door(root: Node3D, pos: Vector3, yaw_deg: float, m: Material, frame_m: Material, window: bool = true) -> Node3D:
	var frame := Node3D.new()
	frame.position = pos
	frame.rotation_degrees.y = yaw_deg
	root.add_child(frame)
	box(frame, Vector3(-0.55, 1.1, 0), Vector3(0.08, 2.2, 0.16), frame_m)
	box(frame, Vector3(0.55, 1.1, 0), Vector3(0.08, 2.2, 0.16), frame_m)
	box(frame, Vector3(0, 2.24, 0), Vector3(1.18, 0.1, 0.16), frame_m)
	var hinge := Node3D.new()
	hinge.position = Vector3(-0.5, 0, 0)
	frame.add_child(hinge)
	box(hinge, Vector3(0.5, 1.08, 0), Vector3(1.0, 2.12, 0.05), m)
	if window:
		var glass := StandardMaterial3D.new()
		glass.albedo_color = Color(1.0, 0.9, 0.7)
		glass.emission_enabled = true
		glass.emission = Color(1.0, 0.85, 0.6)
		glass.emission_energy_multiplier = 1.5
		cyl(hinge, Vector3(0.5, 1.55, 0.03), 0.13, 0.02, glass, Vector3(90, 0, 0))
	return hinge


static func bottle_wall(root: Node3D, center: Vector3, width: float, shelves: int, yaw_deg: float, backlight: Color) -> void:
	var n := Node3D.new()
	n.position = center
	n.rotation_degrees.y = yaw_deg
	root.add_child(n)
	var glow := mat(backlight, 0.5, 0.0, 1.8)
	var bottle_mats: Array = []
	for col in [Color(0.15, 0.45, 0.15), Color(0.65, 0.35, 0.08), Color(0.85, 0.85, 0.9), Color(0.45, 0.08, 0.08), Color(0.2, 0.25, 0.6)]:
		var bm := mat(col, 0.08, 0.0, 0.35)
		bm.metallic_specular = 1.0
		bottle_mats.append(bm)
	var count: int = int(width / 0.24)
	for shelf in range(shelves):
		var y: float = 0.25 + 0.5 * float(shelf)
		box(n, Vector3(0, y - 0.03, 0), Vector3(width, 0.03, 0.26), glow)
		for b in range(count):
			var bx: float = -width * 0.5 + 0.12 + 0.24 * float(b)
			var tall: float = 0.24 + 0.06 * float((b * 7 + shelf) % 3)
			cyl(n, Vector3(bx, y + tall * 0.5, 0), 0.035, tall, bottle_mats[(b + shelf * 2) % bottle_mats.size()])


## Cards and chips lying on a side table, so other games look like they are on.
static func table_dressing(root: Node3D, center: Vector3, rx: float, rz: float, seats: int, felt_y: float) -> void:
	var card_back := mat(Color(0.62, 0.08, 0.10), 0.5)
	var chip_cols := [Color(0.85, 0.1, 0.1), Color(0.1, 0.25, 0.75), Color(0.1, 0.55, 0.2), Color(0.1, 0.1, 0.1)]
	for k in range(seats):
		var a: float = deg_to_rad(30.0 + 40.0 * float(k))
		var p: Vector3 = center + Vector3(cos(a) * rx * 0.62, felt_y + 0.004, sin(a) * rz * 0.62)
		for c in range(2):
			var card := box(root, p + Vector3(0.04 * float(c), 0.001 * float(c), 0), Vector3(0.063, 0.003, 0.088), card_back)
			card.rotation_degrees.y = rad_to_deg(a) + 90.0 + 12.0 * float(c)
		var cp: Vector3 = center + Vector3(cos(a) * rx * 0.42, felt_y, sin(a) * rz * 0.42)
		for h in range(2 + k % 3):
			cyl(root, cp + Vector3(0, 0.006 + 0.0075 * float(h), 0), 0.02, 0.007, mat(chip_cols[(k + h) % 4], 0.4))
	for i in range(3):
		var fc := box(root, center + Vector3(-0.12 + 0.09 * float(i), felt_y + 0.004, 0), Vector3(0.063, 0.003, 0.088), mat(Color(0.97, 0.96, 0.93), 0.4))
		fc.rotation_degrees.y = 90.0


static var _white: ImageTexture = null

## A plain white texture: pass it as `albedo` to keep a texture's bumps and
## roughness but drop its colour pattern (felt, leather in custom colours).
static func plain() -> ImageTexture:
	if _white == null:
		var img := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
		img.fill(Color(1, 1, 1))
		_white = ImageTexture.create_from_image(img)
	return _white


## A side poker / blackjack table with chairs and dealer. Registers the seats.
static func _side_table(root: Node3D, amb, center: Vector3, group: int, seats: int, half_moon: bool,
		felt: Material, wood: Material, leather: Material, importance: int) -> void:
	var rx := 1.25
	var rz := 0.82
	if half_moon:
		var top := cyl(root, center + Vector3(0, 0.77, 0), 1.2, 0.05, felt)
		top.scale = Vector3(1.0, 1.0, 0.75)
		var rim := cyl(root, center + Vector3(0, 0.74, 0), 1.3, 0.08, wood)
		rim.scale = Vector3(1.0, 1.0, 0.78)
	else:
		var top := cyl(root, center + Vector3(0, 0.77, 0), rx, 0.05, felt)
		top.scale = Vector3(1.0, 1.0, rz / rx)
		var rim := cyl(root, center + Vector3(0, 0.745, 0), rx + 0.1, 0.08, leather)
		rim.scale = Vector3(1.0, 1.0, (rz + 0.1) / (rx + 0.1))
	cyl(root, center + Vector3(0, 0.36, 0), 0.32, 0.72, wood)
	cyl(root, center + Vector3(0, 0.03, 0), 0.7, 0.06, wood)
	table_dressing(root, center, rx, rz, seats, 0.795)
	lamp(root, "chandelier", center + Vector3(0, 5.1, 0), 0.0, Color(1.0, 0.78, 0.52), 2.4, 7.0)
	spot(root, center + Vector3(0, 3.7, 0), Color(1.0, 0.82, 0.6), 4.5, 6.0, 40.0)
	amb.add_person(amb.outfit("dealer"), "work", center + Vector3(0, 0, -rz - 0.45), 0.0, 0)
	for k in range(seats):
		var a: float = deg_to_rad(18.0 + 144.0 * float(k) / float(maxi(1, seats - 1)))
		var sp: Vector3 = center + Vector3(cos(a) * (rx + 0.62), 0, sin(a) * (rz + 0.62))
		var yaw: float = face(sp, center)
		if model(root, "ArmChair_01", sp, yaw, 0.95) == null:
			chair(root, sp, yaw, leather)
		amb.add_seat(sp, yaw, 0.47, "poker", group)
	amb.block_ellipse(center, rx + 0.95, rz + 1.0)


# ====================================================================== models, paintings, lamps

static var _model_cache: Dictionary = {}

## A scanned model from res://assets/models/<name>/<name>_1k.gltf (Poly Haven).
## `height` > 0 scales it to that height. `hang` puts its top at `pos`
## (ceiling fittings) instead of its bottom. Models face +Z.
static func model(root: Node3D, model_name: String, pos: Vector3, yaw_deg: float = 0.0,
		height: float = 0.0, hang: bool = false, shadows: bool = true) -> Node3D:
	var path: String = "res://assets/models/%s/%s_1k.gltf" % [model_name, model_name]
	if not _model_cache.has(path):
		_model_cache[path] = load(path) if ResourceLoader.exists(path) else null
	var scene: PackedScene = _model_cache[path]
	if scene == null:
		return null
	var inst: Node3D = scene.instantiate()
	var holder := Node3D.new()
	holder.position = pos
	holder.rotation_degrees.y = yaw_deg
	root.add_child(holder)
	holder.add_child(inst)
	# measure it, then scale / shift so it sits (or hangs) where asked
	var box := AABB()
	var first := true
	for n in inst.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n
		if not shadows:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# the mesh's box in the model's own space (independent of where it is placed)
		var t := Transform3D.IDENTITY
		var node: Node = mi
		while node != inst and node != null:
			t = (node as Node3D).transform * t
			node = node.get_parent()
		var b: AABB = t * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	var k := 1.0
	if height > 0.0 and box.size.y > 0.0001:
		k = height / box.size.y
	inst.scale = Vector3.ONE * k
	var c: Vector3 = box.get_center() * k
	var y: float = -(box.position.y + box.size.y) * k if hang else -box.position.y * k
	inst.position = Vector3(-c.x, y, -c.z)
	return holder


## A framed painting from res://assets/paintings/<file>.jpg on a wall: gilded
## frame, canvas, and a brass picture light above it that really lights it.
## `center` is the middle of the picture, `yaw_deg` the way it faces,
## `height` the canvas height in metres (width follows the picture).
static func painting(root: Node3D, file: String, center: Vector3, yaw_deg: float, height: float,
		lamp: bool = true, framed: bool = true) -> void:
	var tex: Texture2D = _tex("res://assets/paintings/%s.jpg" % file)
	if tex == null:
		return
	var w: float = height * float(tex.get_width()) / float(tex.get_height())
	var n := Node3D.new()
	n.position = center
	n.rotation_degrees.y = yaw_deg
	root.add_child(n)
	var canvas := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(w, height)
	canvas.mesh = q
	var cm := StandardMaterial3D.new()
	cm.albedo_texture = tex
	cm.roughness = 0.75
	cm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if not framed:
		cm.albedo_color = Color(0.9, 0.88, 0.85)     # a poster pasted on a wall, a little faded
	canvas.material_override = cm
	canvas.position = Vector3(0, 0, 0.035 if framed else 0.012)
	n.add_child(canvas)
	if framed:
		var gold := mat(Color(0.83, 0.62, 0.28), 0.32, 1.0)
		var dark_gold := mat(Color(0.45, 0.32, 0.14), 0.45, 1.0)
		var t := 0.11
		for side in [-1.0, 1.0]:
			box(n, Vector3(0, side * (height * 0.5 + t * 0.5), 0.04), Vector3(w + t * 2.0, t, 0.08), gold)
			box(n, Vector3(side * (w * 0.5 + t * 0.5), 0, 0.04), Vector3(t, height, 0.08), gold)
			box(n, Vector3(0, side * (height * 0.5 + 0.012), 0.05), Vector3(w + 0.02, 0.024, 0.05), dark_gold)
			box(n, Vector3(side * (w * 0.5 + 0.012), 0, 0.05), Vector3(0.024, height, 0.05), dark_gold)
		box(n, Vector3(0, 0, 0.005), Vector3(w + 0.05, height + 0.05, 0.01), mat(Color(0.05, 0.04, 0.03), 0.9))
	if lamp:
		var brass := mat(Color(0.8, 0.6, 0.3), 0.3, 1.0)
		var top: float = height * 0.5 + (0.16 if framed else 0.08)
		cyl(n, Vector3(0, top + 0.02, 0.12), 0.012, 0.22, brass, Vector3(90, 0, 0))
		var hood := cyl(n, Vector3(0, top + 0.02, 0.24), 0.035, w * 0.55, brass, Vector3(0, 0, 90))
		hood.scale = Vector3(1.0, 1.0, 1.0)
		box(n, Vector3(0, top - 0.01, 0.24), Vector3(w * 0.5, 0.012, 0.04), mat(Color(1.0, 0.9, 0.7), 0.5, 0.0, 4.0))
		var l := SpotLight3D.new()
		l.light_color = Color(1.0, 0.86, 0.66)
		l.light_energy = 2.2
		l.spot_range = height + 1.2
		l.spot_angle = 48.0
		l.spot_angle_attenuation = 1.4
		l.position = Vector3(0, top - 0.02, 0.28)
		l.rotation_degrees = Vector3(-112, 0, 0)
		n.add_child(l)


## A lamp you can see, giving off the light: `kind` is "sconce" (on a wall,
## facing yaw), "pendant" (modern lamp hanging from pos), "chandelier"
## (classic, hanging from pos), "caged" (industrial cage light hanging from
## pos), "lantern" (standing ship lantern), "wall" (industrial wall lamp).
static func lamp(root: Node3D, kind: String, pos: Vector3, yaw_deg: float, color: Color,
		energy: float, range_m: float, shadows: bool = false) -> OmniLight3D:
	var bulb_offset := Vector3.ZERO
	match kind:
		"sconce":
			model(root, "industrial_wall_sconce", pos, yaw_deg, 0.42, false, false)
			bulb_offset = Vector3(0, 0.22, 0.16)
		"wall":
			model(root, "industrial_wall_lamp", pos, yaw_deg, 0.45, false, false)
			bulb_offset = Vector3(0, 0.12, 0.2)
		"pendant":
			model(root, "modern_ceiling_lamp_01", pos, yaw_deg, 0.75, true, false)
			cyl(root, pos + Vector3(0, 0.4, 0), 0.006, 0.8, mat(Color(0.05, 0.05, 0.05), 0.6))
			bulb_offset = Vector3(0, -0.62, 0)
		"chandelier":
			model(root, "Chandelier_03", pos, yaw_deg, 1.15, true, false)
			bulb_offset = Vector3(0, -0.7, 0)
		"grand":
			model(root, "Chandelier_01", pos, yaw_deg, 1.45, true, false)
			bulb_offset = Vector3(0, -0.85, 0)
		"caged":
			model(root, "caged_hanging_light", pos, yaw_deg, 0.55, true, false)
			bulb_offset = Vector3(0, -0.4, 0)
		"lantern":
			model(root, "wooden_lantern_01", pos, yaw_deg, 0.42, false, false)
			bulb_offset = Vector3(0, 0.2, 0)
	# glowing bulb so the light has a visible source
	var yaw: float = deg_to_rad(yaw_deg)
	var off := Vector3(bulb_offset.x * cos(yaw) + bulb_offset.z * sin(yaw), bulb_offset.y, -bulb_offset.x * sin(yaw) + bulb_offset.z * cos(yaw))
	sph(root, pos + off, 0.035, mat(color, 0.5, 0.0, 6.0))
	var l := OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = range_m
	l.omni_attenuation = 1.6
	l.position = pos + off
	l.shadow_enabled = false
	if shadows:
		l.set_meta("hq_shadow", true)      # shadows on High quality only
	root.add_child(l)
	return l


# ====================================================================== 1. THE VAULT (casino floor)

static func _build_vault(root: Node3D, amb) -> void:
	var env: Environment = sky_env(root, "warm_restaurant_night", 1.0, 0.16, 1.4, Color(0.08, 0.04, 0.03), 0.004, false, Color(1.0, 0.85, 0.75))
	env.volumetric_fog_density = 0.012
	env.volumetric_fog_albedo = Color(0.9, 0.85, 0.8)
	env.set_meta("volumetric", true)      # light haze in the lamp beams, on High
	var carpet := tex_mat("dirty_carpet", Color(1, 1, 1), 1.15, 1.0, 0.0,
			carpet_texture(Color(0.32, 0.04, 0.07), Color(0.62, 0.43, 0.14), Color(0.08, 0.16, 0.30)))
	var wall := tex_mat("grey_plaster", Color(0.42, 0.11, 0.12), 2.5)
	var walnut := tex_mat("black_walnut_veneer_01", Color(0.85, 0.75, 0.7), 1.2, 0.55)
	var dark_walnut := tex_mat("black_walnut_veneer_01", Color(0.22, 0.16, 0.14), 1.6, 0.7)
	var gold := mat(Color(0.95, 0.72, 0.3), 0.25, 1.0)
	var leather := tex_mat("leather_red_02", Color(0.75, 0.6, 0.55), 0.7, 0.85)
	var felt := tex_mat("fabric_pattern_07", Color(0.10, 0.38, 0.20), 0.35, 1.0, 0.0, plain())
	var blue_felt := tex_mat("fabric_pattern_07", Color(0.08, 0.20, 0.42), 0.35, 1.0, 0.0, plain())
	var marble := tex_mat("marble_01", Color(1, 1, 1), 1.5, 0.35)
	var dark_metal := mat(Color(0.08, 0.08, 0.10), 0.35, 0.8)
	var warm := mat(Color(1.0, 0.78, 0.45), 0.5, 0.0, 3.0)

	amb.set_floor(Rect2(-14.6, -15.6, 29.2, 25.2), 0.0)

	# room shell: 30 m wide, 26 m deep, the main table near the middle
	box(root, Vector3(0, -0.06, -3), Vector3(30, 0.12, 26), carpet)
	box(root, Vector3(0, 5.2, -3), Vector3(30, 0.2, 26), dark_walnut)
	box(root, Vector3(0, 2.6, -16), Vector3(30, 5.2, 0.3), wall)
	box(root, Vector3(0, 2.6, 10), Vector3(30, 5.2, 0.3), wall)
	box(root, Vector3(-15, 2.6, -3), Vector3(0.3, 5.2, 26), wall)
	box(root, Vector3(15, 2.6, -3), Vector3(0.3, 5.2, 26), wall)
	for z in [-15.8, 9.8]:
		box(root, Vector3(0, 0.6, z), Vector3(30, 1.2, 0.1), walnut)
		box(root, Vector3(0, 1.22, z), Vector3(30, 0.05, 0.12), gold)
		box(root, Vector3(0, 4.9, z), Vector3(30, 0.3, 0.14), walnut)
	for x in [-14.8, 14.8]:
		box(root, Vector3(x, 0.6, -3), Vector3(0.1, 1.2, 26), walnut)
		box(root, Vector3(x, 1.22, -3), Vector3(0.12, 0.05, 26), gold)
		box(root, Vector3(x, 4.9, -3), Vector3(0.14, 0.3, 26), walnut)
	# coffered ceiling with recessed lights
	for gx in range(-12, 13, 4):
		box(root, Vector3(gx + 2.0, 5.02, -3), Vector3(0.18, 0.18, 26), walnut)
		for gz in range(-14, 9, 4):
			cyl(root, Vector3(gx, 5.09, gz), 0.16, 0.02, warm)
	for gz in range(-14, 9, 4):
		box(root, Vector3(0, 5.02, gz + 2.0), Vector3(30, 0.18, 0.18), walnut)

	# two pillars
	for p in [Vector3(-11.5, 0, 0.5), Vector3(11.5, 0, 0.5)]:
		cyl(root, p + Vector3(0, 2.6, 0), 0.38, 5.2, marble)
		cyl(root, p + Vector3(0, 0.15, 0), 0.46, 0.3, gold)
		cyl(root, p + Vector3(0, 4.9, 0), 0.46, 0.3, gold)
		amb.block_circle(p, 0.46)

	# entrance: glass double doors on the left wall, with a lit sign
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.7, 0.8, 0.9, 0.18)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.03
	glass.metallic_specular = 1.0
	box(root, Vector3(-14.82, 1.25, 5.5), Vector3(0.06, 2.5, 2.4), glass)
	box(root, Vector3(-14.8, 2.55, 5.5), Vector3(0.14, 0.1, 2.6), gold)
	glow_text(root, Vector3(-14.75, 3.1, 5.5), "ENTRANCE", Color(2.4, 2.0, 1.2), 48, 90.0)
	amb.add_entrance("entrance", Vector3(-14.0, 0, 5.5), 90.0)

	# slot machines along the back wall
	var screen_colors := [Color(1.0, 0.25, 0.35), Color(0.25, 0.85, 1.0), Color(1.0, 0.8, 0.2), Color(0.5, 1.0, 0.4)]
	for i in range(7):
		var x: float = -7.5 + float(i) * 2.5
		box(root, Vector3(x, 0.95, -15.2), Vector3(1.0, 1.9, 1.0), dark_metal)
		var sm := mat(screen_colors[i % 4], 0.3, 0.0, 1.1)
		box(root, Vector3(x, 1.4, -14.69), Vector3(0.75, 0.55, 0.04), sm)
		box(root, Vector3(x, 0.95, -14.69), Vector3(0.78, 0.10, 0.05), gold)
		box(root, Vector3(x, 0.92, -14.55), Vector3(0.7, 0.04, 0.3), dark_metal)
		var top := mat(screen_colors[(i + 2) % 4], 0.5, 0.0, 0.9)
		box(root, Vector3(x, 2.05, -15.2), Vector3(0.9, 0.25, 0.9), top)
		amb.add_blinker(top, 0.6 + 0.15 * float(i), 0.6)
		stool(root, Vector3(x, 0, -14.0), leather, 0.70)
		amb.add_seat(Vector3(x, 0, -14.0), 180.0, 0.70, "slot", 50 + i)
		amb.add_interest(Vector3(x + 0.7, 0, -13.2), 200.0, "stand")
	amb.block_rect(Vector3(0, 0, -15.2), Vector2(18.2, 1.1))

	# casino bar on the left: counter, stools, bottle wall, bartender
	box(root, Vector3(-13.6, 0.55, -9.0), Vector3(0.7, 1.1, 6.2), walnut)
	box(root, Vector3(-13.6, 1.12, -9.0), Vector3(0.9, 0.05, 6.3), marble)
	box(root, Vector3(-13.25, 0.06, -9.0), Vector3(0.06, 0.06, 6.2), gold)
	box(root, Vector3(-14.75, 1.6, -9.0), Vector3(0.3, 3.2, 6.4), dark_walnut)
	bottle_wall(root, Vector3(-14.55, 1.1, -9.0), 6.0, 3, 90.0, Color(1.0, 0.7, 0.35))
	for z in [-11.0, -9.0, -7.0]:
		lamp(root, "pendant", Vector3(-13.5, 4.3, z), 0.0, Color(1.0, 0.76, 0.48), 2.0, 5.0)
	for k in range(6):
		model(root, "wine_bottles_01", Vector3(-13.75, 1.145, -11.6 + float(k) * 0.9 + (0.25 if k % 2 == 0 else 0.0)), float(k) * 40.0, 0.33)
	for k in range(5):
		var sp := Vector3(-12.55, 0, -11.5 + float(k) * 1.25)
		if model(root, "bar_chair_round_01", sp, -90.0, 0.76) == null:
			stool(root, sp, leather, 0.76)
		amb.add_seat(sp, -90.0, 0.76, "stool", 3)
	amb.add_person(amb.outfit("staff"), "work", Vector3(-14.25, 0, -9.3), 90.0, 0)
	amb.add_pickup("bar", Vector3(-12.6, 0, -5.2), -120.0)
	amb.block_rect(Vector3(-14.1, 0, -9.0), Vector2(1.9, 6.4), 0.1)

	# service door to the kitchen, back wall left
	var door_hinge := swing_door(root, Vector3(-10.6, 0, -15.83), 0.0, walnut, gold)
	glow_text(root, Vector3(-10.6, 2.6, -15.78), "STAFF ONLY", Color(1.4, 1.4, 1.5), 22, 0.0)
	amb.set_kitchen(Vector3(-10.6, 0, -15.1), 0.0, door_hinge)

	# two more poker tables and a blackjack table, all with dealers
	_side_table(root, amb, Vector3(-7.4, 0, -8.2), 1, 5, false, felt, walnut, leather, 0)
	_side_table(root, amb, Vector3(6.4, 0, -8.6), 2, 5, false, felt, walnut, leather, 1)
	_side_table(root, amb, Vector3(8.2, 0, 4.2), 4, 4, true, blue_felt, walnut, leather, 1)
	for c in [Vector3(-7.4, 0, -8.2), Vector3(6.4, 0, -8.6)]:
		amb.add_interest(c + Vector3(-1.9, 0, 1.7), 135.0, "stand")
		amb.add_interest(c + Vector3(1.9, 0, 1.8), -135.0, "talk")

	# roulette: wheel that spins, layout, croupier; people stand around it
	var rp := Vector3(-8.0, 0, 3.4)
	box(root, rp + Vector3(0, 0.45, 0), Vector3(1.4, 0.9, 3.0), walnut)
	box(root, rp + Vector3(0, 0.91, 0.3), Vector3(1.2, 0.02, 2.2), felt)
	for r in range(12):
		for c in range(3):
			var col: Color = Color(0.7, 0.05, 0.05) if (r + c) % 2 == 0 else Color(0.05, 0.05, 0.05)
			box(root, rp + Vector3(-0.38 + 0.38 * float(c), 0.925, -0.45 + 0.15 * float(r)), Vector3(0.34, 0.005, 0.13), mat(col, 0.6))
	cyl(root, rp + Vector3(0, 0.95, -1.0), 0.45, 0.12, walnut)
	var wheel := Node3D.new()
	wheel.position = rp + Vector3(0, 1.02, -1.0)
	root.add_child(wheel)
	for k in range(18):
		var seg := box(wheel, Vector3(0, 0, 0), Vector3(0.12, 0.03, 0.36), mat(Color(0.65, 0.04, 0.04) if k % 2 == 0 else Color(0.04, 0.04, 0.04), 0.4))
		seg.rotation_degrees.y = float(k) * 10.0
	cyl(wheel, Vector3(0, 0.03, 0), 0.12, 0.06, gold)
	box(wheel, Vector3(0, 0.07, 0), Vector3(0.36, 0.02, 0.02), gold)
	amb.add_spinner(wheel, 70.0)
	spot(root, rp + Vector3(0, 3.6, 0), Color(1.0, 0.82, 0.6), 5.0, 6.0, 45.0)
	amb.add_person(amb.outfit("dealer"), "work", rp + Vector3(1.05, 0, -0.9), -90.0, 0)
	amb.block_rect(rp, Vector2(1.6, 3.2))
	for k in range(4):
		amb.add_interest(rp + Vector3(-1.15, 0, -0.6 + 0.6 * float(k)), 90.0, ["stand", "talk"][k % 2])

	# cashier cage and ATM on the right wall
	box(root, Vector3(14.2, 0.55, 5.0), Vector3(1.2, 1.1, 4.0), walnut)
	box(root, Vector3(14.2, 1.12, 5.0), Vector3(1.25, 0.04, 4.05), marble)
	for z in range(0, 9):
		cyl(root, Vector3(13.65, 1.8, 3.2 + float(z) * 0.45), 0.012, 1.3, gold)
	glow_text(root, Vector3(14.75, 3.0, 5.0), "CASHIER", Color(2.5, 2.0, 1.0), 56, -90.0)
	amb.add_person(amb.outfit("staff"), "work", Vector3(14.45, 0, 5.0), -90.0, 1)
	amb.block_rect(Vector3(14.2, 0, 5.0), Vector2(1.3, 4.1))
	amb.add_interest(Vector3(13.1, 0, 4.6), 90.0, "talk")
	var atm := Vector3(14.55, 0, -2.0)
	box(root, atm + Vector3(0, 0.85, 0), Vector3(0.6, 1.7, 0.9), mat(Color(0.25, 0.27, 0.30), 0.3, 0.7))
	box(root, atm + Vector3(-0.31, 1.25, 0), Vector3(0.02, 0.32, 0.45), mat(Color(0.2, 0.5, 1.0), 0.5, 0.0, 2.0))
	box(root, atm + Vector3(-0.33, 0.95, 0), Vector3(0.06, 0.04, 0.4), dark_metal)
	glow_text(root, atm + Vector3(-0.31, 1.95, 0), "ATM", Color(0.6, 1.6, 2.5), 50, -90.0)
	amb.block_rect(atm, Vector2(0.7, 1.0))
	amb.add_interest(atm + Vector3(-0.8, 0, 0), 90.0, "reach")

	# smoking lounge behind glass, back right; open on the left side
	box(root, Vector3(10.5, 1.3, -12.2), Vector3(0.05, 2.6, 7.2), glass)
	box(root, Vector3(13.5, 1.3, -6.2), Vector3(3.0, 2.6, 0.05), glass)
	box(root, Vector3(10.5, 2.62, -12.2), Vector3(0.08, 0.05, 7.2), gold)
	glow_text(root, Vector3(10.45, 2.95, -12.0), "SMOKING LOUNGE", Color(1.4, 1.4, 1.6), 34, -90.0)
	model(root, "Sofa_01", Vector3(14.3, 0, -10.0), -90.0, 0.85)
	model(root, "ArmChair_01", Vector3(12.9, 0, -7.6), 200.0, 1.0)
	model(root, "Ottoman_01", Vector3(13.3, 0, -12.6), 0.0, 0.45)
	model(root, "potted_plant_01", Vector3(14.3, 0, -15.2), 0.0, 1.6)
	for p in [Vector3(12.2, 0, -9.6), Vector3(11.6, 0, -13.0)]:
		cyl(root, p + Vector3(0, 0.5, 0), 0.04, 1.0, dark_metal)
		cyl(root, p + Vector3(0, 1.0, 0), 0.16, 0.06, dark_metal)
	amb.add_person(amb.outfit("suit"), "smoke", Vector3(12.0, 0, -10.2), -100.0, 1)
	lamp(root, "sconce", Vector3(14.82, 2.4, -8.4), -90.0, Color(1.0, 0.72, 0.45), 1.5, 5.5)
	lamp(root, "sconce", Vector3(14.82, 2.4, -12.4), -90.0, Color(1.0, 0.72, 0.45), 1.5, 5.5)
	painting(root, "vault_musicians", Vector3(14.82, 2.5, -10.4), -90.0, 1.0)
	amb.block_rect(Vector3(10.5, 0, -12.2), Vector2(0.1, 7.2), 0.2)
	amb.block_rect(Vector3(13.5, 0, -6.2), Vector2(3.0, 0.1), 0.2)
	amb.block_rect(Vector3(13.2, 0, -12.0), Vector2(3.6, 7.6), 0.0)

	# pit boss keeping an eye on things, between the tables
	amb.add_person(amb.outfit("suit"), "stand", Vector3(-0.5, 0, -9.5), 10.0, 0)

	# a grand chandelier over your table: the room's main light
	var oh := overhead_begin(root)
	lamp(root, "grand", Vector3(0, 5.1, 0), 0.0, Color(1.0, 0.8, 0.55), 3.4, 11.0, true)
	overhead_end(root, oh)

	# wall sconces all round, each a real little light
	for x in [-12.5, -5.0, 5.0, 12.5]:
		lamp(root, "sconce", Vector3(x, 2.6, -15.82), 0.0, Color(1.0, 0.72, 0.45), 1.5, 5.5)
	for z in [-3.0, 1.5]:
		lamp(root, "sconce", Vector3(-14.82, 2.6, z), 90.0, Color(1.0, 0.72, 0.45), 1.5, 5.5)
	for z in [-4.5, 8.0]:
		lamp(root, "sconce", Vector3(14.82, 2.6, z), -90.0, Color(1.0, 0.72, 0.45), 1.5, 5.5)
	for x in [-8.0, 0.0, 8.0]:
		lamp(root, "sconce", Vector3(x, 2.6, 9.82), 180.0, Color(1.0, 0.72, 0.45), 1.5, 5.5)

	# paintings, each under its own picture light
	painting(root, "vault_card_players", Vector3(0.0, 3.55, -15.8), 0.0, 1.35)
	painting(root, "vault_fortune_teller", Vector3(-14.82, 2.75, -0.8), 90.0, 1.05)
	painting(root, "vault_young_woman", Vector3(14.82, 2.75, 0.9), -90.0, 1.15)

	# furnishings: grandfather clock and busts by the entrance, plants, vases
	model(root, "vintage_grandfather_clock_01", Vector3(-14.55, 0, 2.6), 90.0, 2.3)
	for z in [4.0, 7.0]:
		cyl(root, Vector3(-14.25, 0.55, z), 0.22, 1.1, marble)
		model(root, "marble_bust_01", Vector3(-14.25, 1.1, z), 90.0, 0.55)
	for p in [Vector3(-14.2, 0, -14.9), Vector3(9.8, 0, -15.1), Vector3(14.2, 0, 9.2), Vector3(-14.2, 0, 9.2),
			Vector3(-11.5, 0, -0.9), Vector3(11.5, 0, -0.9)]:
		model(root, "potted_plant_01", p, 0.0, 1.55)
	for p in [Vector3(14.2, 1.15, 3.6), Vector3(14.2, 1.15, 6.4)]:
		model(root, "brass_vase_01", p, 0.0, 0.42)
	model(root, "ornate_mirror_01", Vector3(-14.82, 2.7, -4.2), 90.0, 1.3)

	amb.block_ellipse(Vector3.ZERO, 2.95, 2.25)
	amb.set_crowd(9, 1)       # a calm room: the game is the focus
	amb.build("guest", 1, "staff")


# ====================================================================== 2. SKYLINE TERRACE (Manhattan night bar)

static func _build_rooftop(root: Node3D, amb) -> void:
	sky_env(root, "rooftop_night", 0.7, 0.3, 1.2, Color(0.10, 0.08, 0.16), 0.0005, true, Color(0.85, 0.85, 1.0))
	var deck := tex_mat("dark_wooden_planks", Color(0.85, 0.8, 0.78), 2.2, 0.75)
	var concrete := tex_mat("concrete_floor_02", Color(0.6, 0.6, 0.65), 2.0)
	var walnut := tex_mat("black_walnut_veneer_01", Color(0.85, 0.75, 0.7), 1.2, 0.5)
	var marble := tex_mat("marble_01", Color(1, 1, 1), 1.5, 0.3)
	var leather := tex_mat("leather_red_02", Color(0.35, 0.22, 0.2), 0.7, 0.8)
	var velvet := tex_mat("fabric_pattern_07", Color(0.30, 0.07, 0.14), 0.4, 1.0, 0.0, plain())
	var cloth := tex_mat("fabric_pattern_07", Color(0.95, 0.93, 0.88), 0.4, 1.0, 0.0, plain())
	var brass := mat(Color(0.92, 0.7, 0.35), 0.25, 1.0)
	var steel := mat(Color(0.6, 0.62, 0.66), 0.2, 1.0)
	var black_lacquer := mat(Color(0.02, 0.02, 0.025), 0.08, 0.1)
	var green := mat(Color(0.10, 0.33, 0.14), 0.9)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.6, 0.8, 1.0, 0.1)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.roughness = 0.02
	glass.metallic_specular = 1.0

	amb.set_floor(Rect2(-10.8, -9.6, 21.6, 17.4), 0.0)

	# roof deck, parapet, glass railing
	box(root, Vector3(0, -0.1, -1), Vector3(22, 0.2, 18), deck)
	box(root, Vector3(0, 0.4, -10.1), Vector3(22.4, 0.8, 0.3), concrete)
	box(root, Vector3(-11.1, 0.4, -1), Vector3(0.3, 0.8, 18.4), concrete)
	box(root, Vector3(11.1, 0.4, -1), Vector3(0.3, 0.8, 18.4), concrete)
	box(root, Vector3(0, 1.3, -10.1), Vector3(22.4, 1.0, 0.03), glass)
	box(root, Vector3(-11.1, 1.3, -1), Vector3(0.03, 1.0, 18.4), glass)
	box(root, Vector3(11.1, 1.3, -1), Vector3(0.03, 1.0, 18.4), glass)
	box(root, Vector3(-11.1, 1.82, -1), Vector3(0.08, 0.05, 18.4), steel)
	box(root, Vector3(11.1, 1.82, -1), Vector3(0.08, 0.05, 18.4), steel)

	# the city: towers rising from streets far below, lit windows
	var tex := window_texture(3, 0.45)
	var tex2 := window_texture(9, 0.30)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var street_y := -140.0
	var beacons: Array = []
	for i in range(90):
		var ang: float = rng.randf() * TAU
		var dist: float = rng.randf_range(48.0, 170.0)
		var w: float = rng.randf_range(8.0, 18.0)
		var top: float = rng.randf_range(-30.0, 60.0)
		var h: float = top - street_y
		var m := building_mat(tex if i % 2 == 0 else tex2, Color(0.04, 0.045, 0.07), w, h, 2.2)
		var pos := Vector3(cos(ang) * dist, street_y + h * 0.5, sin(ang) * dist)
		var b := box(root, pos, Vector3(w, h, w * rng.randf_range(0.7, 1.3)), m)
		b.rotation.y = rng.randf() * PI
		if top > 30.0:
			beacons.append(pos + Vector3(0, h * 0.5 + 0.6, 0))
	var tower_pos := Vector3(-25.0, 0.0, -70.0)
	box(root, tower_pos + Vector3(0, -60, 0), Vector3(14, 160, 14), building_mat(tex, Color(0.08, 0.08, 0.12), 14.0, 160.0, 1.8))
	box(root, tower_pos + Vector3(0, 35, 0), Vector3(9, 30, 9), building_mat(tex, Color(0.08, 0.08, 0.12), 9.0, 30.0, 1.8))
	box(root, tower_pos + Vector3(0, 58, 0), Vector3(5, 16, 5), building_mat(tex, Color(0.08, 0.08, 0.12), 5.0, 16.0, 1.8))
	cyl(root, tower_pos + Vector3(0, 76, 0), 0.3, 20.0, mat(Color(1.0, 0.6, 0.3), 0.5, 0.0, 3.0))
	beacons.append(tower_pos + Vector3(0, 86.5, 0))
	for bp in beacons:
		var bm := mat(Color(1.0, 0.1, 0.05), 0.5, 0.0, 8.0)
		sph(root, bp, 0.6, bm)
		amb.add_blinker(bm, 1.6, 0.35)
	box(root, Vector3(0, street_y, -40), Vector3(400, 0.5, 400), mat(Color(0.02, 0.02, 0.03), 0.9))
	for k in range(5):
		var x: float = -60.0 + 30.0 * float(k)
		for lane in [-1.5, 1.5]:
			for c in range(3):
				var lamp := Node3D.new()
				box(lamp, Vector3.ZERO, Vector3(1.0, 0.6, 2.2), mat(Color(1.0, 0.9, 0.7) if lane < 0 else Color(1.0, 0.15, 0.1), 0.5, 0.0, 10.0))
				var a := Vector3(x + lane, street_y + 0.6, -180.0)
				var b := Vector3(x + lane, street_y + 0.6, 100.0)
				amb.add_mover(lamp, a if lane < 0 else b, b if lane < 0 else a, rng.randf_range(12.0, 18.0), 1)

	# elevator lobby: back right, guests arrive and leave here
	var lobby := Vector3(8.9, 0, -9.4)
	box(root, lobby + Vector3(0, 1.6, -0.1), Vector3(3.4, 3.2, 0.6), concrete)
	box(root, lobby + Vector3(0, 1.15, 0.22), Vector3(1.3, 2.3, 0.04), steel)
	box(root, lobby + Vector3(0, 1.15, 0.23), Vector3(0.02, 2.3, 0.02), mat(Color(0.1, 0.1, 0.1), 0.5))
	box(root, lobby + Vector3(0, 2.45, 0.22), Vector3(1.5, 0.12, 0.05), mat(Color(1.0, 0.85, 0.6), 0.5, 0.0, 3.0))
	amb.add_entrance("elevator", lobby + Vector3(0, 0, 0.9), 0.0)
	amb.block_rect(lobby, Vector2(3.4, 0.8))

	# the bar along the back: counter, stools, bottle wall, bartender
	box(root, Vector3(-3.0, 0.55, -7.0), Vector3(7.0, 1.1, 0.7), walnut)
	box(root, Vector3(-3.0, 1.12, -7.0), Vector3(7.2, 0.05, 0.85), marble)
	box(root, Vector3(-3.0, 0.06, -6.6), Vector3(7.0, 0.06, 0.06), brass)
	box(root, Vector3(-3.0, 1.6, -8.6), Vector3(7.4, 3.2, 0.3), walnut)
	bottle_wall(root, Vector3(-3.0, 1.0, -8.35), 7.0, 3, 0.0, Color(1.0, 0.7, 0.35))
	# a canopy over the bar with pendant lamps (the bar's only light)
	box(root, Vector3(-3.0, 3.45, -7.4), Vector3(7.6, 0.12, 2.6), walnut)
	for i in range(4):
		lamp(root, "pendant", Vector3(-5.4 + float(i) * 1.6, 3.38, -6.9), 0.0, Color(1.0, 0.76, 0.48), 1.6, 4.5)
	for k in range(5):
		model(root, "wine_bottles_01", Vector3(-6.0 + float(k) * 1.4, 1.145, -7.15), float(k) * 50.0, 0.33)
	amb.add_person(amb.outfit("staff"), "work", Vector3(-3.4, 0, -7.75), 0.0, 0)
	for i in range(5):
		var sp := Vector3(-5.6 + float(i) * 1.3, 0, -6.15)
		if model(root, "bar_chair_round_01", sp, 180.0, 0.76) == null:
			stool(root, sp, velvet, 0.76)
		amb.add_seat(sp, 180.0, 0.76, "stool", 10)
	amb.add_pickup("bar", Vector3(1.0, 0, -6.6), -90.0)
	amb.block_rect(Vector3(-3.0, 0, -7.8), Vector2(7.4, 1.9), 0.1)

	# kitchen: a service block at the back left with a swing door
	box(root, Vector3(-9.0, 1.5, -9.4), Vector3(3.4, 3.0, 0.8), concrete)
	var hinge := swing_door(root, Vector3(-9.0, 0, -8.98), 0.0, walnut, steel)
	amb.set_kitchen(Vector3(-9.0, 0, -8.3), 0.0, hinge)
	amb.block_rect(Vector3(-9.0, 0, -9.4), Vector2(3.4, 0.8), 0.1)

	# grand piano with a pianist
	var pp := Vector3(6.8, 0, -4.6)
	var piano := Node3D.new()
	piano.position = pp
	piano.rotation_degrees.y = -90.0
	root.add_child(piano)
	box(piano, Vector3(0, 0.82, 0.0), Vector3(1.5, 0.32, 1.2), black_lacquer)
	var curve := cyl(piano, Vector3(0, 0.82, -0.75), 0.75, 0.32, black_lacquer)
	curve.scale = Vector3(1.0, 1.0, 1.1)
	var lid := box(piano, Vector3(0.1, 1.35, -0.4), Vector3(1.45, 0.03, 1.9), black_lacquer)
	lid.rotation_degrees = Vector3(0, 0, 32)
	box(piano, Vector3(0, 0.84, 0.66), Vector3(1.45, 0.06, 0.18), mat(Color(0.95, 0.95, 0.92), 0.3))
	for lx in [-0.65, 0.65]:
		cyl(piano, Vector3(lx, 0.33, 0.45), 0.05, 0.66, black_lacquer)
	cyl(piano, Vector3(0, 0.33, -1.2), 0.05, 0.66, black_lacquer)
	box(piano, Vector3(0, 0.25, 1.05), Vector3(0.9, 0.5, 0.4), velvet)
	amb.add_person(amb.outfit("suit"), "piano", pp + Vector3(1.05, 0, 0), -90.0, 0, [], 0.5)
	# a standing lamp by the piano
	cyl(root, pp + Vector3(1.4, 0.85, -1.0), 0.02, 1.7, steel)
	cyl(root, pp + Vector3(1.4, 0.02, -1.0), 0.18, 0.04, steel)
	var shade := cone(root, pp + Vector3(1.4, 1.78, -1.0), 0.24, 0.26, mat(Color(0.95, 0.88, 0.75), 0.9))
	shade.rotation_degrees.x = 0.0
	sph(root, pp + Vector3(1.4, 1.72, -1.0), 0.05, mat(Color(1.0, 0.85, 0.6), 0.5, 0.0, 5.0))
	omni(root, pp + Vector3(1.4, 1.7, -1.0), Color(1.0, 0.8, 0.55), 1.4, 4.5)
	amb.block_rect(pp + Vector3(0.2, 0, 0), Vector2(2.6, 2.2))
	amb.add_interest(pp + Vector3(0.6, 0, 1.7), 200.0, "stand")

	# dining tables with candles
	var tables := [Vector3(-7.8, 0, -3.0), Vector3(7.9, 0, 0.6), Vector3(-7.7, 0, 3.6), Vector3(3.2, 0, -5.2), Vector3(7.6, 0, 4.8)]
	for n in range(tables.size()):
		var p: Vector3 = tables[n]
		round_table(root, p, 0.7, cloth, walnut)
		cyl(root, p + Vector3(0, 0.84, 0), 0.03, 0.12, mat(Color(1.0, 0.8, 0.5), 0.5, 0.0, 3.5))
		omni(root, p + Vector3(0, 1.0, 0), Color(1.0, 0.75, 0.45), 0.6, 2.6)
		var count: int = 3 if n % 2 == 0 else 2
		for k in range(count):
			var a: float = TAU * float(k) / float(count) + 0.6 + float(n)
			var cp: Vector3 = p + Vector3(cos(a) * 1.0, 0, sin(a) * 1.0)
			var yaw: float = face(cp, p)
			if model(root, "dining_chair_02", cp, yaw, 0.97) == null:
				chair(root, cp, yaw, walnut)
			amb.add_seat(cp, yaw, 0.47, "chair", 1 + n)
		amb.block_circle(p, 0.75, 0.2)

	# a lounge corner: two sofas and a low table, front left
	var lp := Vector3(-8.6, 0, 6.6)
	model(root, "modern_coffee_table_01", lp, 0.0, 0.39)
	for side in [-1.0, 1.0]:
		var sp: Vector3 = lp + Vector3(side * 1.3, 0, 0)
		model(root, "sofa_02", sp + Vector3(side * 0.1, 0, 0), -90.0 * side, 0.75)
		for k in [-0.45, 0.45]:
			amb.add_seat(sp + Vector3(0, 0, k), -90.0 * side, 0.44, "chair", 6)
	model(root, "mid_century_lounge_chair", lp + Vector3(0, 0, -1.7), 0.0, 1.05)
	model(root, "potted_plant_01", lp + Vector3(2.4, 0, 0.9), 0.0, 1.5)
	amb.block_rect(lp, Vector2(3.6, 2.0), 0.1)

	# people like to stand at the rail and look at the city
	for z in [-6.0, -2.0, 2.0, 5.0]:
		amb.add_interest(Vector3(-10.4, 0, z), -90.0, "talk")
		amb.add_interest(Vector3(10.4, 0, z - 1.0), 90.0, "stand")

	# string lights along the back only (the near side would hang in front of your seat)
	string_lights(root, Vector3(-10.5, 3.4, -4.5), Vector3(10.5, 3.4, -4.5), 26, 0.5, Color(1.0, 0.85, 0.55), 3.0)
	for x in [-10.5, 10.5]:
		cyl(root, Vector3(x, 1.7, -4.5), 0.04, 3.4, steel)
	for x in [-6.0, 0.0, 6.0]:
		omni(root, Vector3(x, 3.0, -4.5), Color(1.0, 0.82, 0.55), 0.8, 5.0)   # the string's own glow

	# a steel frame over the poker table with three pendant lamps
	for x in [-3.6, 3.6]:
		cyl(root, Vector3(x, 2.3, 0.0), 0.06, 4.6, steel)
		amb.block_circle(Vector3(x, 0, 0), 0.1)
	var oh := overhead_begin(root)
	box(root, Vector3(0, 4.6, 0), Vector3(7.4, 0.1, 0.1), steel)
	for x in [-1.1, 0.0, 1.1]:
		lamp(root, "pendant", Vector3(x, 4.55, 0.0), 0.0, Color(1.0, 0.8, 0.55), 1.2, 5.0, x == 0.0)
	overhead_end(root, oh)

	# two paintings by the elevators, each with its picture light
	painting(root, "skyline_circus", Vector3(7.6, 1.75, -9.08), 0.0, 0.55)
	painting(root, "skyline_dance_class", Vector3(10.25, 1.75, -9.08), 0.0, 0.65)
	painting(root, "skyline_boulevard", Vector3(-10.3, 1.75, -8.98), 0.0, 0.55)

	# planters
	for p in [Vector3(-10.2, 0, -9.0), Vector3(10.2, 0, 7.2), Vector3(-10.2, 0, 1.0)]:
		box(root, p + Vector3(0, 0.35, 0), Vector3(1.0, 0.7, 1.0), concrete)
		sph(root, p + Vector3(0, 1.0, 0), 0.6, green)
		amb.block_rect(p, Vector2(1.0, 1.0), 0.1)

	var moon := DirectionalLight3D.new()
	moon.light_color = Color(0.55, 0.65, 1.0)
	moon.light_energy = 0.3
	moon.rotation_degrees = Vector3(-50, 30, 0)
	root.add_child(moon)

	amb.block_ellipse(Vector3.ZERO, 2.95, 2.25)
	amb.set_crowd(8, 0)
	amb.build("guest", 1, "staff")


# ====================================================================== 3. NEON ALLEY (under the highways)
# A street at the bottom of a hillside megacity: elevated roads stacked at
# several heights, traffic on all of them, towers climbing the slope behind.
# Signs are plain English words; the place is a working name and easy to rename.

static func _highway(root: Node3D, amb, y: float, z: float, length: float, importance: int, rng: RandomNumberGenerator) -> void:
	var concrete := tex_mat("concrete_floor_02", Color(0.55, 0.55, 0.6), 3.0)
	var edge := mat(Color(0.12, 0.12, 0.14), 0.8)
	box(root, Vector3(0, y, z), Vector3(length, 0.8, 9.0), concrete)
	box(root, Vector3(0, y + 0.7, z - 4.4), Vector3(length, 0.6, 0.2), edge)
	box(root, Vector3(0, y + 0.7, z + 4.4), Vector3(length, 0.6, 0.2), edge)
	box(root, Vector3(0, y - 0.42, z + 4.3), Vector3(length, 0.06, 0.12), mat(Color(1.0, 0.55, 0.25), 0.5, 0.0, 4.0))
	var x := -length * 0.5 + 6.0
	while x < length * 0.5:
		box(root, Vector3(x, (y - 0.4) * 0.5 - 1.0, z), Vector3(1.4, y + 1.2, 1.4), concrete)
		x += 22.0
	var lamp := mat(Color(1.0, 0.85, 0.55), 0.5, 0.0, 6.0)
	x = -length * 0.5 + 4.0
	while x < length * 0.5:
		cyl(root, Vector3(x, y + 2.2, z - 4.2), 0.06, 3.0, edge)
		box(root, Vector3(x, y + 3.7, z - 3.6), Vector3(0.5, 0.12, 1.3), lamp)
		x += 14.0
	var colors := [Color(0.8, 0.8, 0.85), Color(0.1, 0.1, 0.12), Color(0.7, 0.1, 0.1), Color(0.15, 0.3, 0.6), Color(0.9, 0.75, 0.2)]
	for lane in [-2.2, 2.2]:
		var dir: float = 1.0 if lane > 0 else -1.0
		for c in range(4):
			var a := Vector3(-length * 0.5 * dir, y + 0.4, z + lane)
			var b := Vector3(length * 0.5 * dir, y + 0.4, z + lane)
			amb.add_mover(car(colors[rng.randi() % colors.size()]), a, b, rng.randf_range(11.0, 17.0), importance)


static func _build_alley(root: Node3D, amb) -> void:
	var alley_env: Environment = sky_env(root, "shanghai_bund", 0.45, 0.22, 1.2, Color(0.12, 0.07, 0.16), 0.010, true, Color(0.85, 0.8, 1.0))
	alley_env.volumetric_fog_density = 0.008
	alley_env.volumetric_fog_albedo = Color(0.55, 0.55, 0.7)
	alley_env.set_meta("volumetric", true)
	var wet := tex_mat("asphalt_02", Color(0.55, 0.52, 0.6), 3.0, 0.45)
	var brick := tex_mat("painted_brick", Color(0.5, 0.42, 0.45), 2.5)
	var metal := mat(Color(0.16, 0.17, 0.19), 0.4, 0.7)
	var crate := tex_mat("brown_planks_05", Color(0.7, 0.55, 0.4), 0.8)
	var neon_colors := [Color(1.0, 0.2, 0.6), Color(0.2, 0.9, 1.0), Color(1.0, 0.5, 0.15), Color(0.3, 1.0, 0.5)]
	var rng := RandomNumberGenerator.new()
	rng.seed = 5

	amb.set_floor(Rect2(-4.6, -16.0, 9.2, 27.0), 0.0)
	amb.auto_serve = true

	box(root, Vector3(0, -0.05, -2), Vector3(11, 0.1, 30), wet)
	box(root, Vector3(0, -0.06, -60), Vector3(240, 0.1, 90), tex_mat("asphalt_02", Color(0.45, 0.45, 0.5), 4.0, 0.6))

	# buildings on both sides: brick shop fronts below, lit windows above
	var tex := window_texture(7, 0.35)
	for side in [-1, 1]:
		var z := -16.0
		while z < 12.0:
			var depth: float = rng.randf_range(3.0, 5.5)
			var h: float = rng.randf_range(14.0, 26.0)
			var inner: float = 5.0 + rng.randf_range(0.0, 0.7)
			var zc: float = z + depth * 0.5
			box(root, Vector3(float(side) * (inner + 2.0), h * 0.5, zc), Vector3(4.0, h, depth), building_mat(tex, Color(0.09, 0.08, 0.10), 4.0, h, 1.5))
			box(root, Vector3(float(side) * (inner + 1.9), 2.0, zc), Vector3(4.0, 4.0, depth - 0.02), brick)
			# a lit shop window on some of them
			if rng.randf() < 0.55:
				var wc: Color = [Color(1.0, 0.85, 0.6), Color(0.7, 0.9, 1.0), Color(1.0, 0.6, 0.8)][rng.randi() % 3]
				box(root, Vector3(float(side) * (inner - 0.08), 1.6, zc), Vector3(0.05, 1.6, depth * 0.55), mat(wc, 0.3, 0.0, 1.4))
				amb.add_interest(Vector3(float(side) * (inner - 0.8), 0, zc), 90.0 * float(side), "stand")
			if rng.randf() < 0.75:
				var nc: Color = neon_colors[rng.randi() % 4]
				var ny: float = rng.randf_range(4.5, 7.5)
				box(root, Vector3(float(side) * (inner - 0.05), ny, zc), Vector3(0.08, 0.22, depth * 0.7), mat(nc, 0.5, 0.0, 3.5))
				omni(root, Vector3(float(side) * (inner - 0.8), ny, zc), nc, 1.1, 6.0)
			if rng.randf() < 0.55 and zc < -3.0:
				var vc: Color = neon_colors[rng.randi() % 4]
				box(root, Vector3(float(side) * (inner - 0.04), h * 0.55, zc + depth * 0.3), Vector3(0.06, h * 0.7, 0.12), mat(vc, 0.5, 0.0, 2.2))
			if rng.randf() < 0.6:
				model(root, "exterior_aircon_unit", Vector3(float(side) * (inner - 0.2), rng.randf_range(4.5, 9.0), zc + 0.6),
						-90.0 * float(side), 0.75, false, false)
			z += depth
	amb.block_rect(Vector3(-4.9, 0, -2.5), Vector2(0.4, 27.0), 0.0)
	amb.block_rect(Vector3(4.9, 0, -2.5), Vector2(0.4, 27.0), 0.0)

	_highway(root, amb, 5.2, -21.0, 220.0, 0, rng)
	_highway(root, amb, 10.5, -32.0, 220.0, 1, rng)
	_highway(root, amb, 17.5, -46.0, 240.0, 2, rng)
	var ramp := box(root, Vector3(22.0, 7.9, -26.5), Vector3(9.0, 0.7, 13.0), tex_mat("concrete_floor_02", Color(0.55, 0.55, 0.6), 3.0))
	ramp.rotation_degrees = Vector3(-24.0, 0, 0)

	var tex2 := window_texture(17, 0.4)
	for i in range(40):
		var x: float = rng.randf_range(-120.0, 120.0)
		var zz: float = rng.randf_range(-70.0, -150.0)
		var ground: float = (-zz - 60.0) * 0.35
		var w: float = rng.randf_range(10.0, 20.0)
		var h: float = rng.randf_range(30.0, 90.0)
		box(root, Vector3(x, ground + h * 0.5, zz), Vector3(w, h, w), building_mat(tex2, Color(0.07, 0.07, 0.09), w, h, 1.7))
		if rng.randf() < 0.5:
			var vc2: Color = neon_colors[rng.randi() % 4]
			box(root, Vector3(x + w * 0.51, ground + h * 0.5, zz), Vector3(0.3, h * 0.9, 0.6), mat(vc2, 0.5, 0.0, 3.0))
	# street lamps at the end of the alley light the road beyond
	for x in [-4.2, 4.2]:
		model(root, "street_lamp_01", Vector3(x, 0, -15.6), 180.0 if x < 0 else 0.0, 4.2)
		omni(root, Vector3(x * 0.85, 4.0, -15.6), Color(1.0, 0.8, 0.6), 1.5, 9.0)
	# a security light on the wall
	model(root, "security_light", Vector3(-4.9, 3.4, -6.5), 90.0, 0.5)
	omni(root, Vector3(-4.6, 3.3, -6.5), Color(0.85, 0.9, 1.0), 1.2, 7.0)

	glow_text(root, Vector3(-4.85, 4.2, -4.0), "BAR", Color(0.5, 2.5, 3.0), 70, 90.0)
	glow_text(root, Vector3(4.85, 5.0, 1.0), "24H", Color(3.0, 1.4, 0.3), 70, -90.0)
	glow_text(root, Vector3(-4.85, 6.2, 3.5), "NOODLES", Color(3.0, 0.5, 2.0), 50, 90.0)
	glow_text(root, Vector3(4.85, 6.5, -9.0), "POKER", Color(3.0, 0.5, 2.0), 80, -90.0)

	var lantern := mat(Color(0.95, 0.15, 0.10), 0.5, 0.0, 3.0)
	for z in [-6.0, -1.0, 4.0]:
		cyl(root, Vector3(0, 5.6, z), 0.02, 10.4, metal, Vector3(0, 0, 90))
		for x in [-3.0, 0.0, 3.0]:
			sph(root, Vector3(x, 5.15, z), 0.26, lantern)
		omni(root, Vector3(0, 5.0, z), Color(1.0, 0.25, 0.12), 1.5, 6.0)

	# noodle stall on the left: counter with stools, the cook, steam
	var stall := Vector3(-3.9, 0, -8.0)
	box(root, stall + Vector3(0, 0.5, 0), Vector3(0.8, 1.0, 2.6), mat(Color(0.55, 0.12, 0.08), 0.6))
	box(root, stall + Vector3(0.15, 1.02, 0), Vector3(1.1, 0.04, 2.7), metal)
	box(root, stall + Vector3(-0.2, 2.35, 0), Vector3(1.6, 0.06, 3.0), tex_mat("fabric_pattern_07", Color(0.9, 0.85, 0.75), 0.6, 1.0, 0.0, plain()))
	for dz in [-1.3, 1.3]:
		cyl(root, stall + Vector3(-0.6, 1.2, dz), 0.03, 2.4, metal)
	cyl(root, stall + Vector3(-0.1, 1.1, -0.6), 0.2, 0.18, metal)
	var steam := CPUParticles3D.new()
	steam.amount = 16
	steam.lifetime = 2.0
	steam.direction = Vector3.UP
	steam.spread = 15.0
	steam.gravity = Vector3(0, 0.2, 0)
	steam.initial_velocity_min = 0.2
	steam.initial_velocity_max = 0.4
	var puff := SphereMesh.new()
	puff.radius = 0.08
	puff.height = 0.16
	puff.radial_segments = 6
	puff.rings = 3
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.9, 0.9, 0.95, 0.12)
	pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	puff.material = pm
	steam.mesh = puff
	steam.position = stall + Vector3(-0.1, 1.25, -0.6)
	root.add_child(steam)
	lamp(root, "caged", stall + Vector3(0.3, 2.3, 0.0), 0.0, Color(1.0, 0.75, 0.45), 1.5, 4.5)
	amb.add_person(amb.outfit("chef"), "work", stall + Vector3(-0.75, 0, 0), 90.0, 0)
	for k in range(4):
		var sp: Vector3 = stall + Vector3(1.05, 0, -0.95 + 0.63 * float(k))
		stool(root, sp, metal, 0.72)
		amb.add_seat(sp, -90.0, 0.72, "stool", 20)
	amb.block_rect(stall + Vector3(-0.1, 0, 0), Vector2(1.2, 2.8), 0.05)

	# a standing bar at the back right: two high tables with stools
	for tz in [-11.4, -13.6]:
		var tp := Vector3(3.3, 0, tz)
		cyl(root, tp + Vector3(0, 1.05, 0), 0.4, 0.04, metal)
		cyl(root, tp + Vector3(0, 0.52, 0), 0.04, 1.05, metal)
		for k in [-1.0, 1.0]:
			var sp2: Vector3 = tp + Vector3(0, 0, 0.75 * k)
			if model(root, "bar_chair_round_01", sp2, 0.0 if k < 0 else 180.0, 0.75) == null:
				stool(root, sp2, metal, 0.75)
			amb.add_seat(sp2, 0.0 if k < 0 else 180.0, 0.75, "stool", 21)
		amb.block_circle(tp, 0.45, 0.1)
	lamp(root, "wall", Vector3(4.88, 2.6, -12.5), -90.0, Color(0.55, 0.85, 1.0), 1.4, 5.5)

	# someone smoking by a doorway, two friends chatting by the bar sign
	box(root, Vector3(4.92, 1.1, -5.0), Vector3(0.05, 2.2, 1.1), tex_mat("black_walnut_veneer_01", Color(0.5, 0.4, 0.35), 1.0))
	amb.add_person(amb.outfit("street"), "smoke", Vector3(4.3, 0, -4.2), -70.0, 1)
	amb.add_person(amb.outfit("street"), "talk", Vector3(-4.1, 0, -3.4), 120.0, 1)
	amb.add_person(amb.outfit("street"), "talk", Vector3(-3.6, 0, -4.2), -40.0, 2)

	# crates, barrels, a steaming vent, bare bulb over the table
	model(root, "wooden_crate_01", Vector3(-4.1, 0, -12.6), 80.0, 0.35)
	model(root, "wooden_crate_01", Vector3(-4.1, 0.35, -12.6), 95.0, 0.35)
	model(root, "plastic_crate_01", Vector3(-3.7, 0, -13.4), 10.0, 0.26)
	model(root, "metal_trash_can", Vector3(4.3, 0, 6.4), 30.0, 0.95)
	model(root, "metal_trash_can", Vector3(-4.3, 0, -10.2), -20.0, 0.95)
	model(root, "fire_hydrant", Vector3(4.35, 0, -2.4), 0.0, 0.8)
	model(root, "utility_box_01", Vector3(-4.6, 0, 7.6), 90.0, 1.1)
	for p in [Vector3(-4.1, 0, -12.6), Vector3(-3.7, 0, -13.4), Vector3(4.3, 0, 6.4), Vector3(-4.3, 0, -10.2)]:
		amb.block_rect(p, Vector2(0.7, 0.7), 0.05)
	# a fire barrel: people keep warm by it
	model(root, "barrel_stove", Vector3(-4.2, 0, 5.4), 0.0, 0.86)
	var fire := omni(root, Vector3(-4.2, 1.0, 5.4), Color(1.0, 0.5, 0.18), 1.6, 4.0)
	fire.set_meta("flicker", true)
	amb.block_circle(Vector3(-4.2, 0, 5.4), 0.35)
	# posters pasted on a board, with a lamp over them
	box(root, Vector3(-4.62, 1.9, 2.6), Vector3(0.05, 2.0, 2.6), tex_mat("brown_planks_05", Color(0.45, 0.38, 0.32), 1.0))
	painting(root, "alley_la_goulue", Vector3(-4.58, 1.85, 2.0), 90.0, 1.3, false, false)
	painting(root, "alley_jane_avril", Vector3(-4.58, 1.85, 3.15), 90.0, 1.3, false, false)
	lamp(root, "wall", Vector3(-4.58, 3.05, 2.6), 90.0, Color(1.0, 0.78, 0.5), 1.2, 4.0)
	box(root, Vector3(4.62, 1.9, -8.2), Vector3(0.05, 2.0, 2.6), tex_mat("brown_planks_05", Color(0.45, 0.38, 0.32), 1.0))
	painting(root, "alley_divan_japonais", Vector3(4.58, 1.85, -7.6), -90.0, 1.3, false, false)
	painting(root, "alley_aristide_bruant", Vector3(4.58, 1.85, -8.75), -90.0, 1.3, false, false)
	lamp(root, "wall", Vector3(4.58, 3.05, -8.2), -90.0, Color(1.0, 0.78, 0.5), 1.2, 4.0)
	var vent := steam.duplicate() as CPUParticles3D
	vent.position = Vector3(2.5, 0.05, 7.5)
	vent.amount = 10
	root.add_child(vent)
	# a caged work light hanging over the table on a cable
	var oh := overhead_begin(root)
	cyl(root, Vector3(0, 5.0, 0), 0.008, 1.2, metal)
	lamp(root, "caged", Vector3(0, 4.4, 0), 0.0, Color(1.0, 0.82, 0.55), 1.2, 5.0, true)
	overhead_end(root, oh)

	# people: guests come in from either end of the alley; passers-by on the
	# sidewalks and out on the road at the end
	amb.add_entrance("north", Vector3(0.5, 0, -15.6), 180.0)
	amb.add_entrance("south", Vector3(-0.5, 0, 10.6), 0.0)
	amb.add_lane(Vector3(3.95, 0, 11.0), Vector3(3.95, 0, -16.5), 0.4, 1, "street")
	amb.add_lane(Vector3(-40.0, 0, -17.2), Vector3(40.0, 0, -17.2), 1.5, 3, "street")

	amb.block_ellipse(Vector3.ZERO, 2.95, 2.25)
	amb.set_crowd(4, 0)
	amb.build("street", 0, "staff")


# ====================================================================== 4. SUNSET COVE (marina restaurant)
# A restaurant terrace on a ledge above a marina at sunset. A generic
# Mediterranean marina, no real names or logos.

static func _palm(root: Node3D, base: Vector3, height: float, lean_deg: float) -> void:
	var trunk_mat := tex_mat("brown_planks_05", Color(0.6, 0.45, 0.32), 0.6)
	var leaf_mat := mat(Color(0.10, 0.42, 0.18), 0.8)
	var lean: float = deg_to_rad(lean_deg)
	var top_off := Vector3(-sin(lean) * height, cos(lean) * height, 0.0)
	var trunk := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = 0.10
	tm.bottom_radius = 0.20
	tm.height = height
	trunk.mesh = tm
	trunk.material_override = trunk_mat
	trunk.position = base + top_off * 0.5
	trunk.rotation = Vector3(0, 0, lean)
	root.add_child(trunk)
	var crown := Node3D.new()
	crown.position = base + top_off
	root.add_child(crown)
	for i in range(9):
		var pivot := Node3D.new()
		pivot.rotation.y = TAU * float(i) / 9.0
		crown.add_child(pivot)
		box(pivot, Vector3(1.1, -0.1, 0.0), Vector3(2.3, 0.03, 0.42), leaf_mat, Vector3(0, 0, -22))
	sph(crown, Vector3(0.0, -0.1, 0.0), 0.16, trunk_mat)


static func _build_marina(root: Node3D, amb) -> void:
	sky_env(root, "small_harbour_sunset", 1.0, 0.45, 0.95, Color(0.9, 0.55, 0.38), 0.0015, true, Color(1.0, 0.9, 0.85))
	var deck := tex_mat("brown_planks_05", Color(0.9, 0.8, 0.7), 2.2, 0.8)
	var stone := tex_mat("concrete_floor_02", Color(0.95, 0.88, 0.78), 2.5)
	var quay := tex_mat("cobblestone_pavement", Color(0.9, 0.85, 0.8), 2.0)
	var plaster := tex_mat("grey_plaster", Color(0.98, 0.95, 0.9), 2.5)
	var wood := tex_mat("black_walnut_veneer_01", Color(1.0, 0.85, 0.7), 1.2, 0.6)
	var cloth := tex_mat("fabric_pattern_07", Color(0.96, 0.95, 0.92), 0.4, 1.0, 0.0, plain())
	var rail := mat(Color(0.95, 0.95, 0.95), 0.35, 0.3)
	var navy := tex_mat("fabric_pattern_07", Color(0.12, 0.2, 0.38), 0.4, 1.0, 0.0, plain())
	var low := -2.8

	amb.set_floor(Rect2(-10.8, -6.7, 21.6, 12.4), 0.0)

	# the terrace on its ledge, railing along the sea side
	box(root, Vector3(0, -0.1, -0.5), Vector3(22, 0.2, 13), deck)
	box(root, Vector3(0, low * 0.5 - 0.1, -7.1), Vector3(22, -low, 0.4), stone)
	box(root, Vector3(-11.1, low * 0.5 - 0.1, -0.5), Vector3(0.4, -low, 13.4), stone)
	box(root, Vector3(11.1, low * 0.5 - 0.1, -0.5), Vector3(0.4, -low, 13.4), stone)
	box(root, Vector3(0, 0.95, -6.95), Vector3(22, 0.06, 0.08), rail)
	var x := -10.8
	while x <= 10.8:
		cyl(root, Vector3(x, 0.47, -6.95), 0.022, 0.95, rail)
		x += 0.5
	for k in range(8):
		box(root, Vector3(-9.6, -0.15 - 0.33 * float(k), -7.6 - 0.4 * float(k)), Vector3(1.6, 0.33, 0.4), stone)
	amb.add_entrance("steps", Vector3(-9.6, 0, -6.2), 180.0)
	amb.add_entrance("gate", Vector3(-10.4, 0, 4.9), -90.0)
	for px in [-9.0, 9.0]:
		for pz in [-6.2, 4.5]:
			cyl(root, Vector3(px, 1.6, pz), 0.08, 3.2, plaster)
		box(root, Vector3(px, 3.2, -0.85), Vector3(0.12, 0.12, 10.9), plaster)
	string_lights(root, Vector3(-9.0, 3.05, -6.2), Vector3(9.0, 3.05, -6.2), 26, 0.35, Color(1.0, 0.85, 0.5), 3.0)
	for sx in [-5.0, 0.0, 5.0]:
		omni(root, Vector3(sx, 2.75, -6.2), Color(1.0, 0.82, 0.5), 0.7, 4.5)   # the string's own glow
	# a wooden pergola over the poker table with three pendant lamps
	for px2 in [-3.6, 3.6]:
		cyl(root, Vector3(px2, 1.9, 0.0), 0.08, 3.8, wood)
		amb.block_circle(Vector3(px2, 0, 0), 0.12)
	var oh := overhead_begin(root)
	box(root, Vector3(0, 3.85, 0), Vector3(7.6, 0.14, 0.18), wood)
	for lx in [-1.1, 0.0, 1.1]:
		lamp(root, "pendant", Vector3(lx, 3.78, 0.0), 0.0, Color(1.0, 0.8, 0.55), 1.0, 4.5)
	overhead_end(root, oh)
	# the restaurant building behind you: plaster wall, door, paintings, lanterns
	box(root, Vector3(0, 1.8, 6.0), Vector3(22, 3.6, 0.3), plaster)
	box(root, Vector3(0, 1.2, 5.84), Vector3(1.6, 2.4, 0.05), wood)
	painting(root, "marina_palm_tree", Vector3(-5.0, 1.9, 5.84), 180.0, 1.05)
	painting(root, "marina_gulf_stream", Vector3(-1.9, 1.95, 5.84), 180.0, 0.8)
	painting(root, "marina_sloop", Vector3(4.2, 1.95, 5.84), 180.0, 0.85)
	for wx in [-8.0, 8.0]:
		lamp(root, "sconce", Vector3(wx, 2.4, 5.84), 180.0, Color(1.0, 0.78, 0.5), 1.2, 5.0)

	# dining tables
	var tables := [Vector3(-7.2, 0, -4.2), Vector3(-7.4, 0, 1.8), Vector3(7.0, 0, -4.4), Vector3(6.8, 0, 1.2),
		Vector3(0.0, 0, -5.4), Vector3(-3.7, 0, -5.5), Vector3(3.7, 0, -5.6)]
	for n in range(tables.size()):
		var p: Vector3 = tables[n]
		round_table(root, p, 0.62, cloth, wood)
		lamp(root, "lantern", p + Vector3(0, 0.78, 0), float(n) * 30.0, Color(1.0, 0.75, 0.45), 0.5, 2.6)
		for k in range(2):
			var a: float = PI * float(k) + (0.0 if p.z < -4.8 else 1.3)
			var cp: Vector3 = p + Vector3(cos(a) * 0.95, 0, sin(a) * 0.95)
			var yaw: float = face(cp, p)
			if model(root, "gallinera_chair", cp, yaw, 1.0) == null:
				chair(root, cp, yaw, wood)
			amb.add_seat(cp, yaw, 0.47, "chair", 1 + n)
		amb.block_circle(p, 0.7, 0.15)

	# a small bar on the right with stools, the kitchen door beside it
	var bp := Vector3(10.0, 0, 3.2)
	box(root, bp + Vector3(0, 0.55, 0), Vector3(0.7, 1.1, 3.2), plaster)
	box(root, bp + Vector3(0, 1.12, 0), Vector3(0.85, 0.05, 3.3), wood)
	box(root, bp + Vector3(0.75, 1.6, 0), Vector3(0.1, 2.0, 3.2), navy)
	bottle_wall(root, bp + Vector3(0.65, 1.0, 0), 3.0, 2, -90.0, Color(1.0, 0.75, 0.45))
	for dz in [-1.1, 1.1]:
		lamp(root, "lantern", bp + Vector3(0.05, 1.145, dz), 0.0, Color(1.0, 0.75, 0.45), 1.1, 4.0)
	amb.add_person(amb.outfit("staff"), "work", bp + Vector3(0.45, 0, 0.3), -90.0, 1)
	for k in range(3):
		var sp: Vector3 = bp + Vector3(-0.95, 0, -1.0 + float(k))
		if model(root, "bar_chair_round_01", sp, 90.0, 0.76) == null:
			stool(root, sp, wood, 0.76)
		amb.add_seat(sp, 90.0, 0.76, "stool", 30)
	amb.add_pickup("bar", bp + Vector3(-0.8, 0, -2.1), 60.0)
	amb.block_rect(bp + Vector3(0.3, 0, 0), Vector2(1.3, 3.4), 0.1)
	box(root, Vector3(10.9, 1.5, -1.5), Vector3(0.4, 3.0, 2.6), plaster)
	var hinge := swing_door(root, Vector3(10.68, 0, -1.5), -90.0, wood, plaster)
	amb.set_kitchen(Vector3(10.0, 0, -1.5), -90.0, hinge)

	_palm(root, Vector3(-10.3, 0, -6.3), 4.5, 6.0)
	_palm(root, Vector3(10.3, 0, -6.3), 4.8, -7.0)
	for p in [Vector3(-10.3, 0, -6.3), Vector3(10.3, 0, -6.3)]:
		cyl(root, p + Vector3(0, 0.35, 0), 0.45, 0.7, stone)
		amb.block_circle(p, 0.5, 0.1)
	for xx in [-8.0, -5.0, 4.0, 8.5]:
		amb.add_interest(Vector3(xx, 0, -6.55), 180.0, "talk")
	for p in [Vector3(-10.4, 0, 2.6), Vector3(10.4, 0, -4.0), Vector3(-6.3, 0, 5.4), Vector3(6.6, 0, 5.4)]:
		model(root, "potted_plant_01", p, 0.0, 1.5)
		amb.block_circle(p, 0.35)

	# the quay below: cobbles, lamp posts, people strolling past
	box(root, Vector3(0, low - 0.1, -10.5), Vector3(80, 0.2, 7.0), quay)
	box(root, Vector3(0, low - 0.4, -14.1), Vector3(80, 0.8, 0.3), stone)
	var lampm := mat(Color(1.0, 0.85, 0.6), 0.5, 0.0, 4.0)
	x = -36.0
	while x <= 36.0:
		cyl(root, Vector3(x, low + 1.6, -13.5), 0.06, 3.2, navy)
		sph(root, Vector3(x, low + 3.3, -13.5), 0.2, lampm)
		x += 9.0
	for xl in [-9.0, 9.0]:
		omni(root, Vector3(xl, low + 3.3, -13.5), Color(1.0, 0.75, 0.5), 1.8, 9.0)   # from the lamp posts
	for xl in [-13.0, 2.0, 16.0]:
		model(root, "lifebuoy", Vector3(xl, low + 0.3, -13.92), 0.0, 0.7)
	model(root, "wooden_barrels_01", Vector3(-17.0, low, -12.8), 30.0, 0.95)
	model(root, "wooden_barrels_01", Vector3(11.0, low, -13.0), -20.0, 0.95)
	amb.add_lane(Vector3(-36.0, low, -10.5), Vector3(36.0, low, -10.5), 4.0, 4, "beach")
	amb.add_person(amb.outfit("beach"), "talk", Vector3(4.0, low, -13.6), 180.0, 2)
	amb.add_person(amb.outfit("beach"), "talk", Vector3(4.7, low, -13.5), 170.0, 2)

	# the marina: water, pontoons, yachts bobbing, boats coming and going
	var sea := mat(Color(0.05, 0.22, 0.32), 0.04, 0.0)
	sea.metallic_specular = 1.0
	var water_y := low - 0.9
	box(root, Vector3(0, water_y, -110), Vector3(500, 0.2, 190), sea)
	var pontoon := tex_mat("brown_planks_05", Color(0.8, 0.7, 0.6), 1.5)
	for k in range(5):
		var px: float = -24.0 + 12.0 * float(k)
		box(root, Vector3(px, water_y + 0.25, -24.0), Vector3(1.6, 0.25, 18.0), pontoon)
		for side in [-1, 1]:
			for m in range(2):
				var length: float = 7.0 + float((k + m) % 3) * 2.5
				var hull: Color = [Color(0.95, 0.95, 0.95), Color(0.15, 0.2, 0.35), Color(0.95, 0.95, 0.95), Color(0.6, 0.1, 0.1)][(k + m + side + 2) % 4]
				var boat := yacht(length, hull)
				boat.position = Vector3(px + float(side) * (1.0 + length * 0.17), water_y + 0.35, -19.0 - 8.0 * float(m))
				boat.rotation_degrees.y = 180.0
				root.add_child(boat)
				amb.add_bobber(boat, 0.05, 0.25)
	for k in range(3):
		var b := yacht(9.0 + 3.0 * float(k), Color(0.95, 0.95, 0.95))
		var z: float = -45.0 - 12.0 * float(k)
		var a := Vector3(-90.0 if k % 2 == 0 else 90.0, water_y + 0.35, z)
		var c := Vector3(90.0 if k % 2 == 0 else -90.0, water_y + 0.35, z)
		amb.add_mover(b, a, c, 3.0 + float(k), 1 if k == 0 else 2)

	# across the water: low plastered buildings with warm windows, palms, hills
	var tex := window_texture(21, 0.55)
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var xx2 := -110.0
	while xx2 < 110.0:
		var w: float = rng.randf_range(8.0, 16.0)
		var h: float = rng.randf_range(5.0, 14.0)
		box(root, Vector3(xx2 + w * 0.5, water_y + h * 0.5, -75.0 - rng.randf_range(0.0, 8.0)), Vector3(w, h, 8.0),
				building_mat(tex, Color(0.62, 0.56, 0.50), w, h, 0.45))
		if rng.randf() < 0.5:
			_palm(root, Vector3(xx2 + w + 1.0, water_y, -70.0), rng.randf_range(5.0, 8.0), rng.randf_range(-8.0, 8.0))
		xx2 += w + rng.randf_range(1.0, 4.0)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.62, 0.36)
	sun.light_energy = 1.0
	sun.rotation_degrees = Vector3(-14, 160, 0)
	sun.shadow_enabled = true
	root.add_child(sun)

	amb.block_ellipse(Vector3.ZERO, 2.95, 2.25)
	amb.set_crowd(8, 0)
	amb.build("guest", 1, "staff")
