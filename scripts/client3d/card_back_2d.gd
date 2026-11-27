extends Control
## The back of a playing card, drawn once into a texture (see card_view.gd):
## white border, deep red field with a fine diamond lattice, gold oval in the
## middle with the game's initials.

const RED := Color(0.55, 0.06, 0.10)
const RED_LIGHT := Color(0.70, 0.12, 0.16)
const GOLD := Color(0.92, 0.75, 0.35)


func _draw() -> void:
	var k: float = size.x / 88.0
	var body := StyleBoxFlat.new()
	body.bg_color = Color(0.98, 0.97, 0.93)
	body.set_corner_radius_all(int(9.0 * k))
	draw_style_box(body, Rect2(Vector2.ZERO, size))
	var inner := Rect2(Vector2(6, 6) * k, size - Vector2(12, 12) * k)
	var field := StyleBoxFlat.new()
	field.bg_color = RED
	field.set_corner_radius_all(int(5.0 * k))
	draw_style_box(field, inner)
	# diamond lattice
	var step: float = 9.0 * k
	var x: float = inner.position.x - inner.size.y
	while x < inner.end.x:
		draw_line(Vector2(x, inner.position.y), Vector2(x + inner.size.y, inner.end.y), RED_LIGHT, 1.2 * k)
		draw_line(Vector2(x + inner.size.y, inner.position.y), Vector2(x, inner.end.y), RED_LIGHT, 1.2 * k)
		x += step
	# re-draw the border over the lattice ends
	var frame := StyleBoxFlat.new()
	frame.draw_center = false
	frame.border_color = Color(0.98, 0.97, 0.93)
	frame.set_border_width_all(int(3.0 * k))
	frame.set_corner_radius_all(int(9.0 * k))
	draw_style_box(frame, Rect2(Vector2(3, 3) * k, size - Vector2(6, 6) * k))
	# gold oval with initials
	var c: Vector2 = size * 0.5
	var pts := PackedVector2Array()
	for i in range(40):
		var a: float = TAU * float(i) / 40.0
		pts.append(c + Vector2(cos(a) * 22.0 * k, sin(a) * 30.0 * k))
	draw_colored_polygon(pts, RED)
	pts.append(pts[0])
	draw_polyline(pts, GOLD, 2.5 * k, true)
	var font: Font = ThemeDB.fallback_font
	var fs: int = int(22.0 * k)
	var w: float = font.get_string_size("CT", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(font, c + Vector2(-w * 0.5, fs * 0.35), "CT", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, GOLD)
