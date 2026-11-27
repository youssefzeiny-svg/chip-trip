extends Control
## 2D things that follow 3D positions: player nameplates, bet amounts and the pot.
## The table view projects a world point to the screen and calls place_*(); this
## script only draws. Everything ignores the mouse so the camera can still be dragged.

const GOLD := Color(1.0, 0.84, 0.35)
const BORDER_IDLE := Color(0.30, 0.30, 0.36)
const FILL_IDLE := Color(0.06, 0.06, 0.09, 0.90)
const FILL_ACTING := Color(0.07, 0.34, 0.19, 0.95)
const FILL_WINNER := Color(0.52, 0.38, 0.05, 0.95)
const BORDER_ACTING := Color(0.30, 1.0, 0.50)
const BORDER_WINNER := Color(1.0, 0.84, 0.30)

var _plates: Array = []     # one Dictionary per seat
var _bets: Array = []       # one Dictionary per seat: {"panel", "label"}
var _pot_panel: PanelContainer
var _pot_label: Label


static func fmt(n: int) -> String:
	var s: String = str(absi(n))
	var out := ""
	var count := 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "," + out
	if n < 0:
		out = "-" + out
	return out


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_pot()


func _ignore_mouse(n: Node) -> void:
	if n is Control:
		(n as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in n.get_children():
		_ignore_mouse(c)


func _label(size_px: int, color: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("outline_size", 4)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func _panel_style(bg: Color, border: Color, radius: int, border_w: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	sb.content_margin_top = 5.0
	sb.content_margin_bottom = 6.0
	sb.shadow_color = Color(0, 0, 0, 0.5)
	sb.shadow_size = 5
	return sb


func _build_pot() -> void:
	_pot_panel = PanelContainer.new()
	_pot_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.05, 0.05, 0.07, 0.90), GOLD, 16, 0))
	_pot_label = _label(20, GOLD)
	_pot_panel.add_child(_pot_label)
	_pot_panel.visible = false
	add_child(_pot_panel)
	_ignore_mouse(_pot_panel)


## (Re)create one nameplate and one bet pill per seat.
func build(num_seats: int) -> void:
	for d in _plates:
		(d["panel"] as Control).queue_free()
	for d in _bets:
		(d["panel"] as Control).queue_free()
	_plates.clear()
	_bets.clear()
	for i in range(num_seats):
		var panel := PanelContainer.new()
		var style := _panel_style(FILL_IDLE, BORDER_IDLE, 12, 0)
		panel.add_theme_stylebox_override("panel", style)
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 1)
		panel.add_child(vb)
		var top := HBoxContainer.new()
		top.alignment = BoxContainer.ALIGNMENT_CENTER
		top.add_theme_constant_override("separation", 6)
		vb.add_child(top)
		var name_l := _label(15, Color(1, 1, 1))
		top.add_child(name_l)
		var dealer := Label.new()
		dealer.text = "D"
		dealer.add_theme_font_size_override("font_size", 12)
		dealer.add_theme_color_override("font_color", Color(0.1, 0.1, 0.1))
		var dsb := StyleBoxFlat.new()
		dsb.bg_color = Color(0.97, 0.97, 0.92)
		dsb.set_corner_radius_all(9)
		dsb.content_margin_left = 5.0
		dsb.content_margin_right = 5.0
		dealer.add_theme_stylebox_override("normal", dsb)
		dealer.visible = false
		top.add_child(dealer)
		var stack_l := _label(17, GOLD)
		vb.add_child(stack_l)
		var action_l := _label(13, Color(0.85, 0.9, 1.0))
		vb.add_child(action_l)
		var timer := ProgressBar.new()
		timer.min_value = 0.0
		timer.max_value = 1.0
		timer.show_percentage = false
		timer.custom_minimum_size = Vector2(110, 6)
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(0, 0, 0, 0.5)
		bg.set_corner_radius_all(3)
		var fill := StyleBoxFlat.new()
		fill.bg_color = BORDER_ACTING
		fill.set_corner_radius_all(3)
		timer.add_theme_stylebox_override("background", bg)
		timer.add_theme_stylebox_override("fill", fill)
		timer.visible = false
		vb.add_child(timer)
		panel.visible = false
		add_child(panel)
		_ignore_mouse(panel)
		_plates.append({
			"panel": panel, "style": style, "name": name_l, "dealer": dealer,
			"stack": stack_l, "action": action_l, "timer": timer, "fill": fill,
		})

		var bpanel := PanelContainer.new()
		var bsb := _panel_style(Color(0.05, 0.05, 0.07, 0.85), GOLD, 11, 0)
		bsb.content_margin_top = 2.0
		bsb.content_margin_bottom = 3.0
		bsb.content_margin_left = 9.0
		bsb.content_margin_right = 9.0
		bpanel.add_theme_stylebox_override("panel", bsb)
		var bl := _label(14, GOLD)
		bpanel.add_child(bl)
		bpanel.visible = false
		add_child(bpanel)
		_ignore_mouse(bpanel)
		_bets.append({"panel": bpanel, "label": bl})


## data: occupied, name, stack, all_in, folded, sitting_out, dealer, action,
##       acting, winner, timer (0..1, or -1 for no timer bar)
func update_plate(i: int, data: Dictionary) -> void:
	if i < 0 or i >= _plates.size():
		return
	var d: Dictionary = _plates[i]
	var panel: PanelContainer = d["panel"]
	if not data.get("occupied", false):
		panel.visible = false
		return
	(d["name"] as Label).text = str(data["name"])
	(d["dealer"] as Label).visible = bool(data.get("dealer", false))
	var stack_l: Label = d["stack"]
	var action_l: Label = d["action"]
	var action: String = str(data.get("action", ""))
	if data.get("sitting_out", false):
		stack_l.text = fmt(int(data["stack"]))
		action = "SITTING OUT"
		action_l.add_theme_color_override("font_color", Color(0.7, 0.7, 0.75))
	elif data.get("all_in", false):
		stack_l.text = "ALL-IN"
		action_l.add_theme_color_override("font_color", Color(1.0, 0.45, 0.35))
	elif data.get("folded", false):
		stack_l.text = fmt(int(data["stack"]))
		action = "FOLDED"
		action_l.add_theme_color_override("font_color", Color(0.7, 0.7, 0.75))
	else:
		stack_l.text = fmt(int(data["stack"]))
		action_l.add_theme_color_override("font_color", Color(0.80, 0.90, 1.0))
	if data.get("all_in", false):
		stack_l.add_theme_color_override("font_color", Color(1.0, 0.5, 0.4))
	else:
		stack_l.add_theme_color_override("font_color", GOLD)
	action_l.text = action
	action_l.visible = action != ""

	var fill_col: Color = FILL_IDLE
	if data.get("winner", false):
		fill_col = FILL_WINNER
	elif data.get("acting", false):
		fill_col = FILL_ACTING
	(d["style"] as StyleBoxFlat).bg_color = fill_col
	var t: float = float(data.get("timer", -1.0))
	var timer: ProgressBar = d["timer"]
	timer.visible = t >= 0.0
	if t >= 0.0:
		timer.value = t
		var fill: StyleBoxFlat = d["fill"]
		fill.bg_color = BORDER_ACTING.lerp(Color(1.0, 0.25, 0.2), clampf(1.0 - t * 2.0, 0.0, 1.0))
	panel.modulate = Color(1, 1, 1, 0.55 if data.get("folded", false) else 1.0)
	panel.visible = true


## Cheap per-frame update of just the turn timer bar (0..1, or -1 to hide it).
func set_timer(i: int, t: float) -> void:
	if i < 0 or i >= _plates.size():
		return
	var d: Dictionary = _plates[i]
	var timer: ProgressBar = d["timer"]
	timer.visible = t >= 0.0 and (d["panel"] as Control).visible
	if t >= 0.0:
		timer.value = t
		var fill: StyleBoxFlat = d["fill"]
		fill.bg_color = BORDER_ACTING.lerp(Color(1.0, 0.25, 0.2), clampf(1.0 - t * 2.0, 0.0, 1.0))


func place_plate(i: int, screen_pos: Vector2, on_screen: bool) -> void:
	if i < 0 or i >= _plates.size():
		return
	var panel: Control = _plates[i]["panel"]
	if not on_screen:
		panel.visible = false
		return
	panel.position = (screen_pos - Vector2(panel.size.x * 0.5, panel.size.y)).round()


func set_bet(i: int, amount: int, screen_pos: Vector2, on_screen: bool) -> void:
	if i < 0 or i >= _bets.size():
		return
	var panel: Control = _bets[i]["panel"]
	panel.visible = amount > 0 and on_screen
	if amount > 0:
		(_bets[i]["label"] as Label).text = fmt(amount)
		panel.position = (screen_pos - panel.size * 0.5).round()


func set_pot(amount: int, screen_pos: Vector2, on_screen: bool) -> void:
	_pot_panel.visible = amount > 0 and on_screen
	if amount > 0:
		_pot_label.text = "POT  " + fmt(amount)
		_pot_panel.position = (screen_pos - _pot_panel.size * 0.5).round()
