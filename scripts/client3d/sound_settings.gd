extends VBoxContainer
## The Settings panel, used in the lobby and in the in-game menu.
## Music, sound effects and crowd/ambience volumes (0-100 %), and a switch to
## mute everything. Changes apply at once and are saved on this computer by
## audio.gd, so each player keeps their own levels.

const Audio = preload("res://scripts/client3d/audio.gd")
const GOLD := Color(1.0, 0.84, 0.35)

var _sliders: Dictionary = {}
var _values: Dictionary = {}
var _mute: CheckButton


func _ready() -> void:
	add_theme_constant_override("separation", 10)
	custom_minimum_size = Vector2(380, 0)
	var title := Label.new()
	title.text = "Settings"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", GOLD)
	add_child(title)
	var a = Audio.instance
	_row("music", "Music", a.music_volume if a != null else 0.7)
	_row("effects", "Sound effects", a.sfx_volume if a != null else 0.9)
	_row("ambience", "Crowd & ambience", a.ambience_volume if a != null else 0.8)
	_mute = CheckButton.new()
	_mute.text = "Mute all sound"
	_mute.add_theme_font_size_override("font_size", 16)
	_mute.focus_mode = Control.FOCUS_NONE
	_mute.button_pressed = a.muted if a != null else false
	_mute.toggled.connect(func(on: bool):
		if Audio.instance != null:
			Audio.instance.set_muted(on)
		_refresh_enabled())
	add_child(_mute)
	var hint := Label.new()
	hint.text = "Tip: press M at the table to mute just this window."
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(0.75, 0.8, 0.9))
	add_child(hint)
	_refresh_enabled()


## Fresh values from audio.gd each time the panel is shown.
func refresh() -> void:
	var a = Audio.instance
	if a == null or _mute == null:
		return
	(_sliders["music"] as HSlider).set_value_no_signal(a.music_volume)
	(_sliders["effects"] as HSlider).set_value_no_signal(a.sfx_volume)
	(_sliders["ambience"] as HSlider).set_value_no_signal(a.ambience_volume)
	for key in _sliders.keys():
		_show_value(key)
	_mute.set_pressed_no_signal(a.muted)
	_refresh_enabled()


func _row(key: String, text: String, value: float) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	add_child(row)
	var l := Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(150, 0)
	l.add_theme_font_size_override("font_size", 16)
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = value
	s.custom_minimum_size = Vector2(160, 28)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.focus_mode = Control.FOCUS_NONE
	s.value_changed.connect(func(_v: float):
		_show_value(key)
		_changed())
	row.add_child(s)
	var v := Label.new()
	v.custom_minimum_size = Vector2(48, 0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.add_theme_font_size_override("font_size", 15)
	v.add_theme_color_override("font_color", GOLD)
	row.add_child(v)
	_sliders[key] = s
	_values[key] = v
	_show_value(key)


func _show_value(key: String) -> void:
	(_values[key] as Label).text = "%d%%" % int(roundf((_sliders[key] as HSlider).value * 100.0))


func _refresh_enabled() -> void:
	var on: bool = not _mute.button_pressed
	for key in _sliders.keys():
		(_sliders[key] as HSlider).editable = on
		(_sliders[key] as HSlider).modulate = Color(1, 1, 1, 1.0 if on else 0.4)


func _changed() -> void:
	if Audio.instance != null:
		Audio.instance.set_volumes((_sliders["music"] as HSlider).value,
				(_sliders["ambience"] as HSlider).value, (_sliders["effects"] as HSlider).value)
	# a sample click so you hear the effects level as you move it
	Audio.sfx("bet")
