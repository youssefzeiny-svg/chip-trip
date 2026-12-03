extends CanvasLayer
## The opening animation: the Chip Trip chip spins in out of the dark, lands
## with a clack, flips once like a tossed chip, glows, and the whole thing
## fades away to reveal the start screen underneath.
## Click or press any key to skip.

signal finished

const Audio = preload("res://scripts/client3d/audio.gd")
const BG := Color(0.03, 0.09, 0.06)

var _root: Control
var _chip: TextureRect
var _glow: TextureRect
var _tag: Label
var _done := false
var _tween: Tween


func _ready() -> void:
	layer = 40
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(bg)

	var logo: Texture2D = load("res://assets/branding/logo.png") if ResourceLoader.exists("res://assets/branding/logo.png") else null
	var center := Control.new()
	center.set_anchors_preset(Control.PRESET_CENTER)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)
	# a soft golden glow behind the chip
	_glow = TextureRect.new()
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.78, 0.35, 0.55))
	g.set_color(1, Color(1.0, 0.78, 0.35, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	_glow.texture = gt
	_glow.size = Vector2(720, 720)
	_glow.position = Vector2(-360, -390)
	_glow.modulate.a = 0.0
	_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(_glow)
	_chip = TextureRect.new()
	_chip.texture = logo
	_chip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_chip.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_chip.size = Vector2(380, 380)
	_chip.position = Vector2(-190, -220)
	_chip.pivot_offset = Vector2(190, 190)
	_chip.scale = Vector2(0.15, 0.15)
	_chip.rotation = -TAU * 1.5
	_chip.modulate.a = 0.0
	_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(_chip)
	_tag = Label.new()
	_tag.text = "P O K E R   ·   A N Y W H E R E"
	_tag.add_theme_font_size_override("font_size", 20)
	_tag.add_theme_color_override("font_color", Color(0.96, 0.92, 0.82))
	_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tag.size = Vector2(600, 30)
	_tag.position = Vector2(-300, 190)
	_tag.modulate.a = 0.0
	_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(_tag)

	_tween = create_tween()
	# spin in and land
	_tween.set_parallel(true)
	_tween.tween_property(_chip, "modulate:a", 1.0, 0.35)
	_tween.tween_property(_chip, "scale", Vector2.ONE, 1.05).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_chip, "rotation", 0.0, 1.05).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.set_parallel(false)
	_tween.tween_callback(func(): Audio.sfx("pot", 4.0))
	# a flip, like a tossed chip (squash its width to an edge and back)
	_tween.tween_property(_chip, "scale:x", 0.04, 0.16).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_tween.tween_property(_chip, "scale:x", 1.0, 0.18).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tween.tween_callback(func(): Audio.sfx("win"))
	# glow and the tag line
	_tween.set_parallel(true)
	_tween.tween_property(_glow, "modulate:a", 1.0, 0.6)
	_tween.tween_property(_tag, "modulate:a", 1.0, 0.8).set_delay(0.2)
	_tween.set_parallel(false)
	_tween.tween_interval(1.1)
	_tween.tween_callback(_fade_out)


func _fade_out() -> void:
	if _done:
		return
	_done = true
	if _tween != null and _tween.is_valid():
		_tween.kill()
	var t := create_tween()
	t.set_parallel(true)
	t.tween_property(_chip, "scale", Vector2(0.5, 0.5), 0.6).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	t.tween_property(_root, "modulate:a", 0.0, 0.6)
	t.set_parallel(false)
	t.tween_callback(func():
		finished.emit()
		queue_free())


func _input(event: InputEvent) -> void:
	if _done:
		return
	var skip: bool = (event is InputEventKey and event.pressed) or (event is InputEventMouseButton and event.pressed)
	if skip:
		get_viewport().set_input_as_handled()
		_fade_out()
