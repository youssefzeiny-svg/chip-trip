extends Control
## The emote wheel: a ring of wedges, one per body emote, coloured by mood.
## Click a wedge to play it, the middle to open the quick lines, anywhere else
## (or Esc) to close.
##
##   var w = EmoteWheel.new(); w.setup(GameOptions); w.picked.connect(...)

const GameOptions = preload("res://scripts/shared/game_options.gd")

signal picked(gesture_index: int)
signal say_requested

const INNER := 70.0
const OUTER := 188.0
const MOODS := {
	"happy": Color(0.93, 0.74, 0.20),
	"funny": Color(0.93, 0.50, 0.16),
	"sad": Color(0.34, 0.54, 0.92),
	"mean": Color(0.82, 0.24, 0.24),
	"neutral": Color(0.50, 0.58, 0.70),
}
const MOOD_NAMES := {"happy": "Happy", "funny": "Funny", "sad": "Sad", "mean": "Mean", "neutral": "Friendly"}

var _hover := -2          # -2 nothing, -1 the middle, 0.. a wedge
var _center := Vector2.ZERO


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	resized.connect(queue_redraw)


func open() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var pc := get_parent() as Control
	if pc != null:
		position = Vector2.ZERO
		size = pc.size
	move_to_front()
	visible = true
	_hover = -2
	queue_redraw()


func close() -> void:
	visible = false


func _wedge_at(pos: Vector2) -> int:
	var d: Vector2 = pos - _center
	var r: float = d.length()
	if r < INNER - 6.0:
		return -1
	if r > OUTER + 10.0:
		return -2
	var n: int = GameOptions.WHEEL.size()
	var ang: float = fposmod(atan2(d.x, -d.y), TAU)       # clockwise from the top
	var step: float = TAU / float(n)
	return int(floor(fposmod(ang + step * 0.5, TAU) / step)) % n


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		var h: int = _wedge_at((e as InputEventMouseMotion).position)
		if h != _hover:
			_hover = h
			queue_redraw()
	elif e is InputEventMouseButton and (e as InputEventMouseButton).pressed \
			and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var h: int = _wedge_at((e as InputEventMouseButton).position)
		close()
		if h >= 0:
			picked.emit(int(GameOptions.WHEEL[h][0]))
		elif h == -1:
			say_requested.emit()
		accept_event()
	elif e is InputEventKey and (e as InputEventKey).pressed and (e as InputEventKey).keycode == KEY_ESCAPE:
		close()
		accept_event()


func _draw() -> void:
	_center = size * 0.5
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.45))
	var n: int = GameOptions.WHEEL.size()
	var step: float = TAU / float(n)
	var font: Font = ThemeDB.fallback_font
	for i in range(n):
		var mood: String = str(GameOptions.WHEEL[i][1])
		var col: Color = MOODS.get(mood, MOODS["neutral"])
		var hot: bool = i == _hover
		var a0: float = float(i) * step - step * 0.5 - PI * 0.5 + 0.02
		var a1: float = a0 + step - 0.04
		var pts := PackedVector2Array()
		var segs := 14
		for k in range(segs + 1):
			var a: float = lerpf(a0, a1, float(k) / float(segs))
			pts.append(_center + Vector2(cos(a), sin(a)) * (OUTER + (8.0 if hot else 0.0)))
		for k in range(segs, -1, -1):
			var a: float = lerpf(a0, a1, float(k) / float(segs))
			pts.append(_center + Vector2(cos(a), sin(a)) * INNER)
		var fill: Color = col.lerp(Color(1, 1, 1), 0.25) if hot else col.darkened(0.30)
		fill.a = 0.96
		draw_colored_polygon(pts, fill)
		draw_polyline(pts + PackedVector2Array([pts[0]]), Color(0, 0, 0, 0.5), 2.0, true)
		var mid_a: float = (a0 + a1) * 0.5
		var tp: Vector2 = _center + Vector2(cos(mid_a), sin(mid_a)) * (INNER + OUTER) * 0.5
		var label: String = str(GameOptions.GESTURES[int(GameOptions.WHEEL[i][0])][1])
		draw_string(font, tp + Vector2(-60, 5), label, HORIZONTAL_ALIGNMENT_CENTER, 120, 13,
				Color(1, 1, 1) if hot else Color(1, 1, 1, 0.92))
	# the middle: quick lines, or the name of the mood being pointed at
	var mid_hot: bool = _hover == -1
	draw_circle(_center, INNER - 10.0, Color(0.10, 0.11, 0.16, 0.97) if not mid_hot else Color(0.22, 0.24, 0.34, 0.98))
	var top: String = "Say..."
	var sub: String = "quick lines"
	if _hover >= 0:
		var mood2: String = str(GameOptions.WHEEL[_hover][1])
		top = str(MOOD_NAMES.get(mood2, ""))
		sub = ""
	draw_string(font, _center + Vector2(-50, 2 if sub != "" else 6), top, HORIZONTAL_ALIGNMENT_CENTER, 100, 18, Color(1, 0.92, 0.6))
	if sub != "":
		draw_string(font, _center + Vector2(-50, 22), sub, HORIZONTAL_ALIGNMENT_CENTER, 100, 12, Color(1, 1, 1, 0.6))
