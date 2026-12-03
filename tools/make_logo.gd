extends SceneTree
## Draws the Chip Trip logo (a casino chip) and saves it as images:
##   assets/branding/logo.png   1024 px, transparent background
##   assets/branding/icon.png    512 px, the app / window icon
##   assets/branding/splash.png  the logo on the dark background, for startup
## Run once after changing the design:
##   godot --path . --script res://tools/make_logo.gd
## (needs a window, not --headless, so it can render)

const OUT := "res://assets/branding/"
const SIZE := 1024

const RED := Color(0.78, 0.07, 0.15)
const RED_DARK := Color(0.52, 0.03, 0.09)
const CREAM := Color(0.96, 0.92, 0.82)
const GOLD := Color(0.93, 0.74, 0.32)
const INK := Color(0.10, 0.06, 0.05)
const BG := Color(0.03, 0.09, 0.06)

var frame := 0
var vp: SubViewport
var splash_vp: SubViewport


class Logo extends Control:
	var heavy: Font
	var ring_font: Font

	func _ready() -> void:
		var h := SystemFont.new()
		h.font_names = PackedStringArray(["Arial Rounded MT Bold", "Arial Black", "Helvetica Neue"])
		h.font_weight = 900
		heavy = h
		var r := SystemFont.new()
		r.font_names = PackedStringArray(["Avenir Next", "Futura", "Helvetica Neue"])
		r.font_weight = 600
		ring_font = r
		queue_redraw()

	func _draw() -> void:
		var s: float = size.x
		var c := Vector2(s, s) * 0.5
		var R: float = s * 0.47
		# soft drop shadow
		for k in range(14):
			draw_circle(c + Vector2(0, s * 0.012), R + k * 1.2, Color(0, 0, 0, 0.035))
		# chip body: red with six white edge inserts (the classic chip stripes)
		draw_circle(c, R, RED)
		for k in range(8):
			var a0: float = TAU * k / 8.0 - 0.13
			var a1: float = a0 + 0.26
			var pts := PackedVector2Array()
			for j in range(13):
				var a: float = lerpf(a0, a1, j / 12.0)
				pts.append(c + Vector2(cos(a), sin(a)) * R)
			for j in range(12, -1, -1):
				var a: float = lerpf(a0, a1, j / 12.0)
				pts.append(c + Vector2(cos(a), sin(a)) * (R * 0.80))
			draw_colored_polygon(pts, CREAM)
		draw_arc(c, R, 0, TAU, 256, RED_DARK, s * 0.008, true)
		# the text ring: cream band with dark red letters running round
		var band_out: float = R * 0.79
		var band_in: float = R * 0.60
		draw_circle(c, band_out, CREAM)
		draw_arc(c, band_out, 0, TAU, 256, RED_DARK, s * 0.006, true)
		var text := "CHIP TRIP  •  CHIP TRIP  •  CHIP TRIP  •  "
		var fs: int = int(s * 0.052)
		var ring_r: float = (band_out + band_in) * 0.5 - fs * 0.36
		var total: float = 0.0
		for ch in text:
			total += ring_font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + fs * 0.18
		var a: float = -PI * 0.5 - (total / ring_r) * 0.5
		var scale_k: float = TAU / (total / ring_r)       # spread the text evenly round the ring
		for ch in text:
			var w: float = ring_font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + fs * 0.18
			var step: float = (w / ring_r) * scale_k
			var mid: float = a + step * 0.5
			var p: Vector2 = c + Vector2(cos(mid), sin(mid)) * ring_r
			draw_set_transform(p, mid + PI * 0.5, Vector2.ONE)
			draw_string(ring_font, Vector2(-w * 0.5 + fs * 0.09, 0), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, RED_DARK)
			a += step
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		# the centre: deep red inlay with a gold rim, "chip / trip" in heavy letters
		draw_circle(c, band_in, RED_DARK)
		draw_circle(c, band_in * 0.95, RED)
		draw_arc(c, band_in * 0.95, 0, TAU, 256, GOLD, s * 0.010, true)
		draw_arc(c, band_in * 0.88, 0, TAU, 256, Color(GOLD.r, GOLD.g, GOLD.b, 0.45), s * 0.003, true)
		var big: int = int(s * 0.135)
		for line in [["chip", -0.03], ["trip", 0.155]]:
			var word: String = line[0]
			var spaced := " ".join(word.split(""))
			var w2: float = heavy.get_string_size(spaced, HORIZONTAL_ALIGNMENT_LEFT, -1, big).x
			var pos := Vector2(c.x - w2 * 0.5, c.y + s * float(line[1]))
			# dark outline, then cream letters
			for o in [Vector2(-3, 0), Vector2(3, 0), Vector2(0, -3), Vector2(0, 4), Vector2(3, 4), Vector2(-3, 4)]:
				draw_string(heavy, pos + o * (s / 1024.0) * 2.0, spaced, HORIZONTAL_ALIGNMENT_LEFT, -1, big, INK)
			draw_string(heavy, pos, spaced, HORIZONTAL_ALIGNMENT_LEFT, -1, big, CREAM)
		# a soft highlight across the top, like a lacquered chip
		for k in range(40):
			var t: float = k / 40.0
			draw_arc(c + Vector2(0, -R * 0.06), R * (0.98 - t * 0.5), PI * 1.15, PI * 1.85, 96, Color(1, 1, 1, 0.012), s * 0.02, true)


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	vp = SubViewport.new()
	vp.size = Vector2i(SIZE, SIZE)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var logo := Logo.new()
	logo.size = Vector2(SIZE, SIZE)
	vp.add_child(logo)
	splash_vp = SubViewport.new()
	splash_vp.size = Vector2i(1280, 720)
	splash_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(splash_vp)
	var bg := ColorRect.new()
	bg.color = BG
	bg.size = Vector2(1280, 720)
	splash_vp.add_child(bg)
	var l2 := Logo.new()
	l2.size = Vector2(440, 440)
	l2.position = Vector2(420, 140)
	splash_vp.add_child(l2)


func _process(_d: float) -> bool:
	frame += 1
	if frame == 6:
		var img: Image = vp.get_texture().get_image()
		img.save_png(OUT + "logo.png")
		var icon: Image = img.duplicate()
		icon.resize(512, 512, Image.INTERPOLATE_LANCZOS)
		icon.save_png(OUT + "icon.png")
		splash_vp.get_texture().get_image().save_png(OUT + "splash.png")
		print("saved logo, icon and splash to ", ProjectSettings.globalize_path(OUT))
		quit()
	return false
