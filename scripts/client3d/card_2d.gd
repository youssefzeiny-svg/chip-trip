extends Control
## A flat 2D playing card for the HUD (your hand). The suits are drawn with
## shapes, so they never depend on a font. Values are 0..51 like everywhere else
## (rank = v % 13 + 2, suit = v / 13 with 0 = clubs, 1 = diamonds, 2 = hearts, 3 = spades).

const RANKS := ["2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K", "A"]
const RED := Color(0.84, 0.10, 0.14)
const BLACK := Color(0.08, 0.08, 0.11)

var value := -1
var dimmed := false


## width in pixels; everything on the card scales with it.
func _init(width: float = 88.0) -> void:
	custom_minimum_size = Vector2(width, roundf(width * 1.41))
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_value(v: int) -> void:
	value = v
	queue_redraw()


func set_dimmed(d: bool) -> void:
	dimmed = d
	queue_redraw()


func _draw() -> void:
	var body := StyleBoxFlat.new()
	body.bg_color = Color(0.98, 0.97, 0.93)
	var k: float = size.x / 88.0      # the card was designed 88 px wide
	body.set_corner_radius_all(int(9.0 * k))
	body.shadow_color = Color(0.0, 0.0, 0.0, 0.5)
	body.shadow_size = 5
	body.shadow_offset = Vector2(0, 2)
	draw_style_box(body, Rect2(Vector2.ZERO, size))
	if value < 0:
		return
	var rank_idx: int = value % 13
	var suit: int = floori(value / 13.0)
	var col: Color = RED if (suit == 1 or suit == 2) else BLACK
	if dimmed:
		col = col.lerp(Color(0.6, 0.6, 0.6), 0.6)
	var font: Font = ThemeDB.fallback_font
	var txt: String = RANKS[rank_idx]
	draw_string(font, Vector2(7.0, 31.0) * k, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, int(30.0 * k), col)
	_suit(Vector2(18.0, 48.0) * k, 8.5 * k, suit, col)
	_suit(Vector2(size.x * 0.5 + 6.0 * k, size.y * 0.62), 25.0 * k, suit, col)
	if dimmed:
		var shade := StyleBoxFlat.new()
		shade.bg_color = Color(0.0, 0.0, 0.0, 0.35)
		shade.set_corner_radius_all(int(9.0 * k))
		draw_style_box(shade, Rect2(Vector2.ZERO, size))


func _suit(c: Vector2, s: float, suit: int, col: Color) -> void:
	match suit:
		1:   # diamonds
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(0, -s), c + Vector2(s * 0.72, 0), c + Vector2(0, s), c + Vector2(-s * 0.72, 0)]), col)
		2:   # hearts
			draw_circle(c + Vector2(-s * 0.46, -s * 0.34), s * 0.56, col)
			draw_circle(c + Vector2(s * 0.46, -s * 0.34), s * 0.56, col)
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(-s * 0.98, -s * 0.12), c + Vector2(s * 0.98, -s * 0.12), c + Vector2(0, s * 0.98)]), col)
		3:   # spades
			draw_circle(c + Vector2(-s * 0.46, s * 0.14), s * 0.56, col)
			draw_circle(c + Vector2(s * 0.46, s * 0.14), s * 0.56, col)
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(-s * 0.98, s * 0.0), c + Vector2(s * 0.98, s * 0.0), c + Vector2(0, -s * 1.0)]), col)
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(0, s * 0.1), c + Vector2(-s * 0.36, s * 1.0), c + Vector2(s * 0.36, s * 1.0)]), col)
		_:   # clubs
			draw_circle(c + Vector2(0, -s * 0.50), s * 0.46, col)
			draw_circle(c + Vector2(-s * 0.50, s * 0.22), s * 0.46, col)
			draw_circle(c + Vector2(s * 0.50, s * 0.22), s * 0.46, col)
			draw_colored_polygon(PackedVector2Array([
				c + Vector2(0, -s * 0.1), c + Vector2(-s * 0.36, s * 1.0), c + Vector2(s * 0.36, s * 1.0)]), col)
