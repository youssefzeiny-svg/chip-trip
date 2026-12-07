extends Control
## 2D things over the table: player nameplates (following their heads), each
## player's bet (a chip pill just under their nameplate), and the pot (a fixed
## panel on the left: a pile of chips and the amount). The table view projects
## world points to the screen and calls place_*(); this script only draws.
## Everything ignores the mouse so the camera can still be dragged.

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
var _bubbles: Dictionary = {}    # seat -> {"panel", "until"}
var _pot_label: Label


static var _stop_tex: ImageTexture = null
static var _pile_tex: ImageTexture = null
static var _chip_tex: ImageTexture = null

const CHIP_COLS := [Color(0.80, 0.10, 0.14), Color(0.12, 0.45, 0.85), Color(0.12, 0.55, 0.28), Color(0.12, 0.12, 0.14), Color(0.95, 0.75, 0.20)]


## Paint one chip seen from slightly above: a coloured edge band with white
## stripes, then the top face with a white ring. Painted in order, so later
## chips cover earlier ones.
static func _paint_chip(img: Image, c: Vector2, rx: float, ry: float, thick: float, col: Color) -> void:
	var x0: int = maxi(0, int(c.x - rx - 1))
	var x1: int = mini(img.get_width() - 1, int(c.x + rx + 1))
	var y0: int = maxi(0, int(c.y - ry - 1))
	var y1: int = mini(img.get_height() - 1, int(c.y + thick + ry + 1))
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var px := Vector2(x + 0.5, y + 0.5)
			var dx: float = (px.x - c.x) / rx
			if absf(dx) > 1.0:
				continue
			var half: float = ry * sqrt(maxf(0.0, 1.0 - dx * dx))
			var top_d: float = (px.y - c.y) / ry
			var on_top: bool = dx * dx + top_d * top_d <= 1.0
			var on_side: bool = px.y >= c.y and px.y <= c.y + thick + half
			if on_top:
				var r: float = sqrt(dx * dx + top_d * top_d)
				var face: Color = col
				if r > 0.62 and r < 0.74:
					face = Color(0.97, 0.95, 0.9)
				elif r > 0.86:
					var a: float = atan2(top_d, dx)
					face = Color(0.97, 0.95, 0.9) if fmod(a + TAU, TAU / 6.0) < 0.35 else col.lightened(0.08)
				img.set_pixel(x, y, face)
			elif on_side:
				var stripe: bool = fmod(dx + 1.0, 0.5) < 0.16
				img.set_pixel(x, y, Color(0.97, 0.95, 0.9) if stripe else col.darkened(0.3))


## A pile of chips for the pot panel, drawn once.
static func pile_texture() -> ImageTexture:
	if _pile_tex != null:
		return _pile_tex
	var img := Image.create_empty(120, 96, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	# three stacks at the back, two at the front, a couple lying loose
	# [bottom chip centre, how many, first colour]; back row first so the front covers it
	var stacks := [[Vector2(34, 54), 5, 0], [Vector2(62, 50), 7, 1], [Vector2(90, 56), 4, 3],
		[Vector2(48, 74), 3, 4], [Vector2(78, 76), 4, 2]]
	for st in stacks:
		var base: Vector2 = st[0]
		for k in range(int(st[1])):
			_paint_chip(img, base - Vector2(0, k * 6.0), 15.0, 6.0, 5.0, CHIP_COLS[(int(st[2]) + k) % CHIP_COLS.size()])
	_paint_chip(img, Vector2(18, 82), 13.0, 5.0, 4.0, CHIP_COLS[1])
	_paint_chip(img, Vector2(104, 80), 13.0, 5.0, 4.0, CHIP_COLS[0])
	img.generate_mipmaps()
	_pile_tex = ImageTexture.create_from_image(img)
	return _pile_tex


## A single chip, face on, for the bet pills.
static func chip_texture() -> ImageTexture:
	if _chip_tex != null:
		return _chip_tex
	var n := 48
	var img := Image.create_empty(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	_paint_chip(img, Vector2(24, 24), 21.0, 21.0, 0.0, CHIP_COLS[0])
	img.generate_mipmaps()
	_chip_tex = ImageTexture.create_from_image(img)
	return _chip_tex

## A red octagon with a white border and "OUT", drawn once.
static func stop_texture() -> ImageTexture:
	if _stop_tex != null:
		return _stop_tex
	var n := 192
	var img := Image.create_empty(n, n, false, Image.FORMAT_RGBA8)
	var c := Vector2(n * 0.5, n * 0.5)
	for y in range(n):
		for x in range(n):
			var p := Vector2(x + 0.5, y + 0.5) - c
			# distance to an octagon edge: max over 8 face directions
			var d := 0.0
			for k in range(8):
				var a: float = TAU * (float(k) + 0.5) / 8.0
				d = maxf(d, p.dot(Vector2(cos(a), sin(a))))
			var r: float = n * 0.46
			var col := Color(0, 0, 0, 0)
			if d < r:
				col = Color(0.95, 0.95, 0.95, 1.0) if d > r - 10.0 else Color(0.85, 0.08, 0.08, 1.0)
				# soft glow at the very edge
				col.a = clampf((r - d) / 2.0, 0.0, 1.0)
			img.set_pixel(x, y, col)
	# a white hand-held-up bar: the "stop" mark
	for y in range(int(n * 0.44), int(n * 0.56)):
		for x in range(int(n * 0.24), int(n * 0.76)):
			img.set_pixel(x, y, Color(1, 1, 1, 1))
	img.generate_mipmaps()
	_stop_tex = ImageTexture.create_from_image(img)
	return _stop_tex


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


## The pot: pinned to the left edge, halfway down. A pile of chips, "POT", the amount.
func _build_pot() -> void:
	_pot_panel = PanelContainer.new()
	var sb := _panel_style(Color(0.04, 0.04, 0.06, 0.82), GOLD, 14, 1)
	sb.border_color = Color(GOLD.r, GOLD.g, GOLD.b, 0.35)
	sb.content_margin_left = 10.0
	sb.content_margin_right = 18.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	_pot_panel.add_theme_stylebox_override("panel", sb)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_pot_panel.add_child(row)
	var icon := TextureRect.new()
	icon.texture = pile_texture()
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(70, 56)
	row.add_child(icon)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", -4)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(col)
	var title := _label(13, Color(0.80, 0.84, 0.92))
	title.text = "POT"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	col.add_child(title)
	_pot_label = _label(26, GOLD)
	_pot_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	col.add_child(_pot_label)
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
		var bsb := _panel_style(Color(0.05, 0.05, 0.07, 0.88), GOLD, 11, 0)
		bsb.content_margin_top = 2.0
		bsb.content_margin_bottom = 3.0
		bsb.content_margin_left = 5.0
		bsb.content_margin_right = 10.0
		bpanel.add_theme_stylebox_override("panel", bsb)
		var brow := HBoxContainer.new()
		brow.add_theme_constant_override("separation", 5)
		bpanel.add_child(brow)
		var chip := TextureRect.new()
		chip.texture = chip_texture()
		chip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		chip.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		chip.custom_minimum_size = Vector2(18, 18)
		brow.add_child(chip)
		var bl := _label(15, GOLD)
		brow.add_child(bl)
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


## A speech bubble over a player's nameplate for a few seconds (chat, emote).
func show_bubble(i: int, text: String, emote: bool) -> void:
	if _bubbles.has(i):
		(_bubbles[i]["panel"] as Control).queue_free()
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1.0, 0.86, 0.40, 0.97) if emote else Color(0.97, 0.97, 0.95, 0.96)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 4.0
	sb.content_margin_bottom = 5.0
	sb.shadow_color = Color(0, 0, 0, 0.4)
	sb.shadow_size = 4
	panel.add_theme_stylebox_override("panel", sb)
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 15 if not emote else 17)
	l.add_theme_color_override("font_color", Color(0.08, 0.08, 0.1))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if text.length() > 26:
		# long messages wrap inside a fixed-width bubble
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(210, 0)
	else:
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
	panel.add_child(l)
	add_child(panel)
	panel.visible = false        # shown once place_plate puts it over the head
	_ignore_mouse(panel)
	_bubbles[i] = {"panel": panel, "until": Time.get_ticks_msec() + (3000 if emote else 4500)}


## Change just the small action line under a player's name (sit-out timer).
func set_action_text(i: int, text: String) -> void:
	if i < 0 or i >= _plates.size():
		return
	var l: Label = _plates[i]["action"]
	l.text = text
	l.visible = text != ""


## show_plate = false (your own seat): no nameplate, but speech bubbles still
## float over the head.
func place_plate(i: int, screen_pos: Vector2, on_screen: bool, show_plate: bool = true) -> void:
	if i < 0 or i >= _plates.size():
		return
	var panel: Control = _plates[i]["panel"]
	var bubble: Control = null
	if _bubbles.has(i):
		bubble = _bubbles[i]["panel"]
		if Time.get_ticks_msec() > int(_bubbles[i]["until"]):
			bubble.queue_free()
			_bubbles.erase(i)
			bubble = null
	if not on_screen or not show_plate:
		panel.visible = false
	if bubble != null:
		bubble.visible = on_screen
	if not on_screen:
		return
	# above the head, but never off the screen or under the top bar
	var pos: Vector2 = screen_pos - Vector2(panel.size.x * 0.5, panel.size.y)
	pos.x = clampf(pos.x, 6.0, size.x - panel.size.x - 6.0)
	pos.y = clampf(pos.y, 58.0, size.y - panel.size.y - 6.0)
	if show_plate:
		panel.position = pos.round()
	if bubble != null:
		var bpos: Vector2
		if show_plate:
			bpos = pos + Vector2(panel.size.x * 0.5 - bubble.size.x * 0.5, -bubble.size.y - 6.0)
			if bpos.y < 6.0:
				bpos.y = pos.y + panel.size.y + 6.0     # no room above: show it below the plate
		else:
			bpos = screen_pos - Vector2(bubble.size.x * 0.5, bubble.size.y + 6.0)
		bpos.x = clampf(bpos.x, 6.0, size.x - bubble.size.x - 6.0)
		bpos.y = clampf(bpos.y, 58.0, size.y - bubble.size.y - 6.0)
		bubble.position = bpos.round()


## A player's bet this street: tucked under their nameplate (call after
## place_plate), or, with no nameplate showing (your own seat), centred on
## head_pos, the point above their head.
func set_bet(i: int, amount: int, head_pos: Vector2, on_screen: bool) -> void:
	if i < 0 or i >= _bets.size():
		return
	var panel: Control = _bets[i]["panel"]
	panel.visible = amount > 0 and on_screen
	if amount <= 0 or not on_screen:
		return
	(_bets[i]["label"] as Label).text = fmt(amount)
	var plate: Control = _plates[i]["panel"] if i < _plates.size() else null
	if plate != null and plate.visible:
		panel.position = (plate.position + Vector2(plate.size.x * 0.5 - panel.size.x * 0.5, plate.size.y + 4.0)).round()
	else:
		panel.position = (head_pos - panel.size * 0.5).round()


func set_pot(amount: int) -> void:
	_pot_panel.visible = amount > 0
	if amount > 0:
		_pot_label.text = fmt(amount)
		# right-hand side, mid height: the chat sits on the left
		_pot_panel.position = Vector2(size.x - _pot_panel.size.x - 16.0, size.y * 0.40 - _pot_panel.size.y * 0.5).round()


## Someone has gone all-in: a white flash, then a big gold "ALL IN" with
## their name that punches in and fades away.
func flash_all_in(who: String) -> void:
	var flash := ColorRect.new()
	flash.color = Color(1, 1, 1, 0.55)
	flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(flash)
	var ft := flash.create_tween()
	ft.tween_property(flash, "color:a", 0.0, 0.35).set_ease(Tween.EASE_OUT)
	ft.tween_callback(flash.queue_free)

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	var big := Label.new()
	big.text = "ALL IN"
	big.add_theme_font_size_override("font_size", 96)
	big.add_theme_color_override("font_color", Color(1.0, 0.82, 0.30))
	big.add_theme_color_override("font_outline_color", Color(0.25, 0.05, 0.0))
	big.add_theme_constant_override("outline_size", 14)
	big.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	big.add_theme_constant_override("shadow_offset_y", 6)
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var name_l := Label.new()
	name_l.text = who
	name_l.add_theme_font_size_override("font_size", 30)
	name_l.add_theme_color_override("font_color", Color(1, 1, 1))
	name_l.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	name_l.add_theme_constant_override("outline_size", 8)
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(big)
	box.add_child(name_l)
	add_child(box)
	box.reset_size()
	box.position = ((size - box.size) * Vector2(0.5, 0.34)).round()
	box.pivot_offset = box.size * 0.5
	box.scale = Vector2(1.9, 1.9)
	box.modulate.a = 0.0
	var t := box.create_tween()
	t.set_parallel(true)
	t.tween_property(box, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_property(box, "modulate:a", 1.0, 0.12)
	t.chain().tween_interval(1.1)
	t.chain().tween_property(box, "modulate:a", 0.0, 0.4)
	t.chain().tween_callback(box.queue_free)
