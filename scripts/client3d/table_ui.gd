extends CanvasLayer
## The 2D HUD on top of the table. It only emits signals; the table view forwards
## them to whatever drives the game (offline demo or the real server).
##
##   top left      table name and blinds
##   top right     camera views, venue picker (demo), quality, leave
##   bottom left   your wallet, your two cards, what you hold
##   bottom right  turn timer + Fold / Check-Call / Raise / All-in
##   centre        rebuy / sit-in prompt when you are out of chips or sitting out
## Keys: F = fold, C = check/call, F3 = FPS counter.

const Card2D = preload("res://scripts/client3d/card_2d.gd")
const Overlay = preload("res://scripts/client3d/overlay.gd")
const Audio = preload("res://scripts/client3d/audio.gd")
const SoundSettings = preload("res://scripts/client3d/sound_settings.gd")
const EmoteWheel = preload("res://scripts/client3d/emote_wheel.gd")
const GameOptions = preload("res://scripts/shared/game_options.gd")

signal action_pressed(action: String, amount: int)
signal leave_pressed
signal venue_selected(index: int)
signal view_selected(index: int)
signal quality_selected(index: int)
signal rebuy_pressed(amount: int)
signal sit_in_pressed
signal sit_out_pressed
signal chat_sent(text: String)
signal emote_sent(index: int)
signal gesture_sent(index: int, target: int)
signal reload_pressed
signal show_cards_pressed(which: int)   # after a hand: 1 = first card, 2 = second, 3 = both

const GOLD := Color(1.0, 0.84, 0.35)
const C_BUTTON := Color(0.17, 0.19, 0.25, 0.95)   # ordinary buttons
const C_FOLD := Color(0.78, 0.20, 0.22)
const C_CALL := Color(0.14, 0.60, 0.34)
const C_RAISE := Color(0.96, 0.74, 0.20)
const C_ALLIN := Color(0.93, 0.36, 0.12)
const INK := Color(0.10, 0.08, 0.03)              # dark text on bright buttons
const CARD_W := 60.0
const ALLIN_CONFIRM_MS := 2200

var allow_reload := false          # demo only: lets you refill an empty wallet
const HUD_CFG := "user://hud.cfg"
var _clean_hud := false
var _wheel: Control
var _story_match := false          # a story-mode match: no sitting out, no wallet
var menu_enabled := true           # false while the lobby screens are in front

var _menu_panel: Control
var _menu_main: Control
var _menu_settings: Control
var _settings
var _menu_sit: Button
var _menu_leave: Button
var _sitting_out := false
var _seated := false
var _sitout_bar: Control
var _chat_root: Control
var _chat_log: VBoxContainer
var _chat_input: LineEdit
var _emote_grid: Control
var _stare_box: VBoxContainer    # "stare down who?" list, filled when opened
var _others: Array = []          # [[seat, name], ...] everyone else at the table
var _say_section: Array = []     # the "Say" label + grid, hidden while picking a staredown target
var _invite_panel: Control
var _invite_label: Label
var _invite_copy: Button
var _invite_code := ""
var _sitout_label: Label
var _sitout_deadline_ms := 0     # 0 = no removal timer running
## table_view sets this while a hand's result plays out, so the bust prompt
## does not give the ending away before the river and payout land.
var hold_bust_until_ms := 0
var _pending_bust: Array = []

var _title: Label
var _banner: Label
var _countdown: Label
var _venue_pick: OptionButton
var _quality_pick: OptionButton
var _fps: Label
var _help: Label
var _view_buttons: Array = []

var _wallet_name: Label
var _wallet_stack: Label
var _wallet_bank: Label
var _card_a
var _card_b
var _hand_label: Label
var _hand_box: Control

var _status: Label
var _timer_bar: ProgressBar
var _timer_fill: StyleBoxFlat
var _action_panel: Control
var _fold: Button
var _check_call: Button
var _raise: Button
var _turn_row: Control
var _board_box: Control
var _board_cards: Array = []
var _raise_is_allin := false
var _can_preact := false
var _slider: HSlider
var _pre_check: Button
var _show_row: Control          # "show your cards?" after a hand you did not have to show
var _show_btns: Array = []      # [first, second, both]
var _shown_mask := 0

var _center_panel: Control
var _center_title: Label
var _center_info: Label
var _center_amount: Label
var _center_slider: HSlider
var _center_rebuy: Button
var _center_sitin: Button
var _center_reload: Button
var _center_mode := ""

var _legal: Dictionary = {}
var _my_turn := false
var _deadline_ms := 0
var _turn_total := 25.0
var _next_hand_ms := 0
var _to_act_name := ""
var _waiting := true
var _pot := 0
var _cur_bet := 0
var _my_bet := 0
var _allin_armed_until := 0
var _last_turn_key := ""


func _ready() -> void:
	layer = 10
	var root := Control.new()
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_build_top(root)
	_build_banner(root)
	_build_sitout_bar(root)
	_build_chat(root)
	_build_invite(root)
	_build_wallet(root)
	_build_actions(root)
	_build_center(root)
	_build_help(root)
	_build_menu(root)
	_refresh_buttons()


# ====================================================================== building

func _label(size_px: int, color: Color = Color(1, 1, 1)) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("outline_size", 5)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Solid, rounded, with a darker lip along the bottom so it reads as a button
## you can press, not an outlined box.
func _flat(color: Color, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 14.0
	sb.content_margin_right = 14.0
	sb.content_margin_top = 5.0
	sb.content_margin_bottom = 9.0
	sb.border_color = Color(color.r * 0.6, color.g * 0.6, color.b * 0.6, color.a)
	sb.border_width_bottom = 4
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 4
	sb.shadow_offset = Vector2(0, 2)
	return sb


## Give a button its colour. on_color is the fill while a toggle button is on.
func _paint(b: Button, color: Color, text: Color = Color(1, 1, 1), radius: int = 12, on_color: Color = Color(0, 0, 0, 0)) -> void:
	var down: Color = on_color if on_color.a > 0.0 else color.darkened(0.18)
	var pressed := _flat(down, radius)
	pressed.border_width_bottom = 1
	pressed.content_margin_top = 8.0
	pressed.content_margin_bottom = 6.0
	var off := _flat(Color(0.20, 0.21, 0.25, 0.55), radius)
	off.shadow_size = 0
	b.add_theme_stylebox_override("normal", _flat(color, radius))
	b.add_theme_stylebox_override("hover", _flat(color.lightened(0.12), radius))
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("hover_pressed", pressed)
	b.add_theme_stylebox_override("disabled", off)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var down_text: Color = INK if on_color.a > 0.0 else text
	b.add_theme_color_override("font_color", text)
	b.add_theme_color_override("font_hover_color", text)
	b.add_theme_color_override("font_focus_color", text)
	b.add_theme_color_override("font_pressed_color", down_text)
	b.add_theme_color_override("font_hover_pressed_color", down_text)
	b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.35))


func _button(text: String, min_w: int, min_h: int = 44) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, min_h)
	b.focus_mode = Control.FOCUS_NONE        # so Space/Enter can never re-press a button
	_paint(b, C_BUTTON)
	return b


## The dark sheet behind a dialog (rebuy prompt, menu). No outline.
func _panel(bg: Color = Color(0.04, 0.04, 0.06, 0.78), radius: int = 12, margin: int = 10) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(margin)
	sb.shadow_color = Color(0, 0, 0, 0.5)
	sb.shadow_size = 12
	p.add_theme_stylebox_override("panel", sb)
	return p


## Pin a control to a screen corner/edge. h and v are 0, 0.5 or 1.
func _pin(c: Control, h: float, v: float, margin: Vector2) -> void:
	c.anchor_left = h
	c.anchor_right = h
	c.anchor_top = v
	c.anchor_bottom = v
	var ox: float = margin.x if h == 0.0 else (-margin.x if h == 1.0 else 0.0)
	var oy: float = margin.y if v == 0.0 else (-margin.y if v == 1.0 else 0.0)
	c.offset_left = ox
	c.offset_right = ox
	c.offset_top = oy
	c.offset_bottom = oy
	c.grow_horizontal = Control.GROW_DIRECTION_END if h == 0.0 else (Control.GROW_DIRECTION_BEGIN if h == 1.0 else Control.GROW_DIRECTION_BOTH)
	c.grow_vertical = Control.GROW_DIRECTION_END if v == 0.0 else (Control.GROW_DIRECTION_BEGIN if v == 1.0 else Control.GROW_DIRECTION_BOTH)


func _build_top(root: Control) -> void:
	_title = _label(16)
	root.add_child(_title)
	_pin(_title, 0.0, 0.0, Vector2(16, 16))

	var right := HBoxContainer.new()
	right.add_theme_constant_override("separation", 6)
	root.add_child(right)
	_pin(right, 1.0, 0.0, Vector2(14, 14))
	var names: Array = ["Seat", "Table", "Top"]
	for i in range(names.size()):
		var b := _button(str(names[i]), 58, 36)
		b.toggle_mode = true
		_paint(b, C_BUTTON, Color(1, 1, 1), 18, GOLD)
		var idx: int = i
		b.pressed.connect(func(): view_selected.emit(idx))
		right.add_child(b)
		_view_buttons.append(b)
	_quality_pick = OptionButton.new()
	_quality_pick.focus_mode = Control.FOCUS_NONE
	_paint(_quality_pick, C_BUTTON, Color(1, 1, 1), 18)
	for q in ["Low", "Medium", "High", "Ultra"]:
		_quality_pick.add_item("Quality: " + str(q))
	_quality_pick.item_selected.connect(func(i: int): quality_selected.emit(i))
	right.add_child(_quality_pick)
	_venue_pick = OptionButton.new()
	_venue_pick.focus_mode = Control.FOCUS_NONE
	_paint(_venue_pick, C_BUTTON, Color(1, 1, 1), 18)
	_venue_pick.item_selected.connect(func(i: int): venue_selected.emit(i))
	right.add_child(_venue_pick)
	var menu := _button("Menu", 70, 36)
	_paint(menu, C_BUTTON, Color(1, 1, 1), 18)
	menu.pressed.connect(toggle_menu)
	right.add_child(menu)

	_fps = _label(14, Color(0.6, 1.0, 0.6))
	_fps.visible = false
	root.add_child(_fps)
	_pin(_fps, 1.0, 0.0, Vector2(14, 104))


func _build_banner(root: Control) -> void:
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(box)
	_pin(box, 0.5, 0.0, Vector2(0, 58))
	_banner = _label(24, Color(1.0, 0.92, 0.55))
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.visible = false
	box.add_child(_banner)
	_countdown = _label(16, Color(0.85, 0.85, 0.9))
	_countdown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown.visible = false
	box.add_child(_countdown)


## Bottom left: your two cards, the community cards beside them, what you
## hold in words, and one line with your chips.
func _build_wallet(root: Control) -> void:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(col)
	_pin(col, 0.0, 1.0, Vector2(16, 30))

	var tray := HBoxContainer.new()
	tray.add_theme_constant_override("separation", 22)
	tray.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(tray)

	_hand_box = VBoxContainer.new()
	_hand_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hand_box.add_theme_constant_override("separation", 3)
	tray.add_child(_hand_box)
	var hand_title := _label(12, Color(1, 1, 1, 0.7))
	hand_title.text = "YOUR HAND"
	_hand_box.add_child(hand_title)
	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 6)
	cards.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hand_box.add_child(cards)
	_card_a = Card2D.new(CARD_W)
	_card_b = Card2D.new(CARD_W)
	cards.add_child(_card_a)
	cards.add_child(_card_b)
	_hand_box.visible = false

	_board_box = VBoxContainer.new()
	_board_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_board_box.add_theme_constant_override("separation", 3)
	tray.add_child(_board_box)
	var board_title := _label(12, Color(1, 1, 1, 0.7))
	board_title.text = "TABLE"
	_board_box.add_child(board_title)
	var board_row := HBoxContainer.new()
	board_row.add_theme_constant_override("separation", 6)
	board_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_board_box.add_child(board_row)
	for _i in range(5):
		var c = Card2D.new(CARD_W)
		c.visible = false
		board_row.add_child(c)
		_board_cards.append(c)
	_board_box.visible = false

	_hand_label = _label(17, Color(0.9, 0.95, 1.0))
	_hand_label.visible = false
	col.add_child(_hand_label)

	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 16)
	chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(chips)
	_wallet_name = _label(16)
	chips.add_child(_wallet_name)
	_wallet_stack = _label(16, GOLD)
	chips.add_child(_wallet_stack)
	_wallet_bank = _label(15, Color(0.7, 0.85, 1.0))
	chips.add_child(_wallet_bank)


## Bottom right. On your turn: Fold, Check/Call, Raise, and the raise meter
## under Raise. Slide the meter all the way up and Raise becomes All-in.
func _build_actions(root: Control) -> void:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	root.add_child(col)
	_pin(col, 1.0, 1.0, Vector2(16, 30))
	_action_panel = col

	_status = _label(18)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_status)
	_timer_bar = ProgressBar.new()
	_timer_bar.min_value = 0.0
	_timer_bar.max_value = 1.0
	_timer_bar.show_percentage = false
	_timer_bar.custom_minimum_size = Vector2(300, 8)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.55)
	bg.set_corner_radius_all(4)
	_timer_fill = StyleBoxFlat.new()
	_timer_fill.bg_color = Color(0.3, 1.0, 0.5)
	_timer_fill.set_corner_radius_all(4)
	_timer_bar.add_theme_stylebox_override("background", bg)
	_timer_bar.add_theme_stylebox_override("fill", _timer_fill)
	col.add_child(_timer_bar)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_END
	col.add_child(row)
	_turn_row = row

	_fold = _button("Fold", 120, 60)
	_fold.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_fold.add_theme_font_size_override("font_size", 20)
	_paint(_fold, C_FOLD, Color(1, 1, 1), 16)
	_fold.pressed.connect(func(): action_pressed.emit("fold", 0))
	row.add_child(_fold)

	_check_call = _button("Check", 150, 60)
	_check_call.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_check_call.add_theme_font_size_override("font_size", 20)
	_paint(_check_call, C_CALL, Color(1, 1, 1), 16)
	_check_call.pressed.connect(_on_check_call)
	row.add_child(_check_call)

	var raise_col := VBoxContainer.new()
	raise_col.add_theme_constant_override("separation", 8)
	row.add_child(raise_col)
	_raise = _button("Raise", 190, 60)
	_raise.add_theme_font_size_override("font_size", 20)
	_paint(_raise, C_RAISE, INK, 16)
	_raise.pressed.connect(_on_raise)
	raise_col.add_child(_raise)

	_slider = HSlider.new()
	_slider.custom_minimum_size = Vector2(190, 26)
	_slider.step = 1.0
	_slider.focus_mode = Control.FOCUS_NONE
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0, 0, 0, 0.6)
	track.set_corner_radius_all(6)
	track.content_margin_top = 6.0
	track.content_margin_bottom = 6.0
	var filled := StyleBoxFlat.new()
	filled.bg_color = C_RAISE
	filled.set_corner_radius_all(6)
	_slider.add_theme_stylebox_override("slider", track)
	_slider.add_theme_stylebox_override("grabber_area", filled)
	_slider.add_theme_stylebox_override("grabber_area_highlight", filled)
	var knob: ImageTexture = _knob(24, Color(1, 1, 1))
	_slider.add_theme_icon_override("grabber", knob)
	_slider.add_theme_icon_override("grabber_highlight", knob)
	_slider.add_theme_icon_override("grabber_disabled", knob)
	_slider.value_changed.connect(func(_v: float):
		_allin_armed_until = 0
		_refresh_raise_text())
	raise_col.add_child(_slider)

	# Shown instead of the three buttons while you wait for your turn.
	_pre_check = _button("Check / fold when it's my turn", 300, 44)
	_pre_check.toggle_mode = true
	_pre_check.size_flags_horizontal = Control.SIZE_SHRINK_END
	_paint(_pre_check, C_BUTTON, Color(1, 1, 1), 22, GOLD)
	col.add_child(_pre_check)

	# After a hand: your cards are face down (you folded, or lost and mucked).
	# Turn one or both over for the table, or do nothing.
	var show := HBoxContainer.new()
	show.add_theme_constant_override("separation", 8)
	show.alignment = BoxContainer.ALIGNMENT_END
	var show_l := _label(16, Color(1, 1, 1, 0.85))
	show_l.text = "Show your cards?"
	show.add_child(show_l)
	for spec in [["Left", 1], ["Right", 2], ["Both", 3]]:
		var b := _button(str(spec[0]), 84, 42)
		_paint(b, C_BUTTON, Color(1, 1, 1), 12)
		var which: int = spec[1]
		b.pressed.connect(func(): _on_show(which))
		show.add_child(b)
		_show_btns.append(b)
	show.visible = false
	col.add_child(show)
	_show_row = show


## A round, solid handle for the raise meter.
func _knob(px: int, color: Color) -> ImageTexture:
	var img := Image.create(px, px, false, Image.FORMAT_RGBA8)
	var c: float = (px - 1) * 0.5
	for y in range(px):
		for x in range(px):
			var d: float = Vector2(x - c, y - c).length()
			var a: float = clampf(c - d, 0.0, 1.0)      # soft one-pixel edge
			img.set_pixel(x, y, Color(color.r, color.g, color.b, a))
	return ImageTexture.create_from_image(img)


func _build_center(root: Control) -> void:
	var panel := _panel(Color(0.04, 0.04, 0.06, 0.92), 16, 18)
	panel.visible = false
	root.add_child(panel)
	_pin(panel, 0.5, 0.5, Vector2(0, 0))
	_center_panel = panel
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	col.custom_minimum_size = Vector2(340, 0)
	panel.add_child(col)
	_center_title = _label(22, GOLD)
	_center_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_center_title)
	_center_info = _label(15, Color(0.85, 0.9, 1.0))
	_center_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_center_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_center_info)
	_center_amount = _label(20)
	_center_amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_center_amount)
	_center_slider = HSlider.new()
	_center_slider.step = 1.0
	_center_slider.focus_mode = Control.FOCUS_NONE
	_center_slider.value_changed.connect(func(v: float): _center_amount.text = "Buy back in for %s" % Overlay.fmt(int(v)))
	col.add_child(_center_slider)
	_center_rebuy = _button("Rebuy", 160, 44)
	_center_rebuy.pressed.connect(func(): rebuy_pressed.emit(int(_center_slider.value)))
	col.add_child(_center_rebuy)
	_center_sitin = _button("Sit back in", 160, 44)
	_center_sitin.pressed.connect(func(): sit_in_pressed.emit())
	col.add_child(_center_sitin)
	_center_reload = _button("Reload wallet (demo only)", 160, 40)
	_center_reload.pressed.connect(func(): reload_pressed.emit())
	col.add_child(_center_reload)
	var leave := _button("Leave table", 160, 40)
	leave.pressed.connect(func(): leave_pressed.emit())
	col.add_child(leave)


## The in-game exit menu (the "Menu" button or Esc).
func _build_menu(root: Control) -> void:
	var panel := _panel(Color(0.04, 0.04, 0.06, 0.96), 16, 20)
	panel.visible = false
	root.add_child(panel)
	_pin(panel, 0.5, 0.5, Vector2(0, 0))
	_menu_panel = panel
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	col.custom_minimum_size = Vector2(300, 0)
	panel.add_child(col)
	var title := _label(22, GOLD)
	title.text = "Menu"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var resume := _button("Back to the game", 200, 46)
	resume.pressed.connect(toggle_menu)
	col.add_child(resume)
	_menu_sit = _button("Sit out next hand", 200, 46)
	_menu_sit.pressed.connect(func():
		if _sitting_out:
			sit_in_pressed.emit()
		else:
			sit_out_pressed.emit()
		_menu_panel.visible = false)
	col.add_child(_menu_sit)
	_menu_leave = _button("Leave table", 200, 46)
	_menu_leave.pressed.connect(func():
		_menu_panel.visible = false
		leave_pressed.emit())
	col.add_child(_menu_leave)
	var settings_btn := _button("Settings", 200, 46)
	settings_btn.pressed.connect(func(): _show_settings(true))
	col.add_child(settings_btn)
	# clean HUD: hide the key hints and the venue / blinds line (kept on this computer)
	var clean_btn := _button("", 200, 44)
	var apply_clean := func():
		clean_btn.text = "Clean HUD: On" if _clean_hud else "Clean HUD: Off"
		_help.visible = not _clean_hud
		_title.visible = not _clean_hud
	clean_btn.pressed.connect(func():
		_clean_hud = not _clean_hud
		var cf := ConfigFile.new()
		cf.load(HUD_CFG)
		cf.set_value("hud", "clean", _clean_hud)
		cf.save(HUD_CFG)
		apply_clean.call())
	col.add_child(clean_btn)
	var cf0 := ConfigFile.new()
	if cf0.load(HUD_CFG) == OK:
		_clean_hud = bool(cf0.get_value("hud", "clean", false))
	apply_clean.call.call_deferred()
	if not OS.has_feature("web"):   # a browser tab cannot be "quit"
		var quit := _button("Quit game", 200, 40)
		quit.pressed.connect(func(): get_tree().quit())
		col.add_child(quit)
	_menu_main = col

	# the settings page lives in the same panel; Back returns to the menu
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 14)
	page.visible = false
	panel.add_child(page)
	_settings = SoundSettings.new()
	page.add_child(_settings)
	var back := _button("Back", 200, 44)
	back.pressed.connect(func(): _show_settings(false))
	page.add_child(back)
	_menu_settings = page


func _show_settings(on: bool) -> void:
	_menu_main.visible = not on
	_menu_settings.visible = on
	if on:
		_settings.refresh()


func toggle_menu() -> void:
	if not menu_enabled:
		_menu_panel.visible = false
		return
	_menu_panel.visible = not _menu_panel.visible
	_show_settings(false)
	_refresh_menu()


func close_menu() -> void:
	_menu_panel.visible = false


func _refresh_menu() -> void:
	# The offline demo has no lobby to go back to and nobody to sit out from.
	_menu_sit.visible = not allow_reload and _seated and not _story_match
	_menu_leave.visible = not allow_reload
	_menu_sit.text = "Sit back in" if _sitting_out else "Sit out next hand"


func _build_help(root: Control) -> void:
	_help = _label(13, Color(1, 1, 1, 0.55))
	_help.text = "Drag: look around   Scroll / pinch: zoom   V: change view   R: reset view   F: fold   C: check/call   M: mute   Enter: chat   Esc: menu   F3: FPS"
	_help.add_theme_constant_override("outline_size", 3)
	root.add_child(_help)
	_pin(_help, 0.5, 1.0, Vector2(0, 6))


# ====================================================================== called by the table view

func setup_venues(names: Array, show_picker: bool) -> void:
	_venue_pick.clear()
	for n in names:
		_venue_pick.add_item(str(n))
	_venue_pick.visible = show_picker


func select_venue(index: int) -> void:
	_venue_pick.select(index)


func select_view(index: int) -> void:
	for i in range(_view_buttons.size()):
		(_view_buttons[i] as Button).button_pressed = (i == index)


func select_quality(index: int) -> void:
	_quality_pick.select(index)


func toggle_fps() -> void:
	_fps.visible = not _fps.visible


func set_title(text: String) -> void:
	_title.text = text


func show_banner(text: String) -> void:
	_banner.text = text
	_banner.visible = text != ""


func clear_banner() -> void:
	_banner.visible = false


## 0..1 of the current turn's time that is left, or -1 when no clock is running.
func timer_fraction() -> float:
	if _deadline_ms <= 0 or _turn_total <= 0.0:
		return -1.0
	var left: float = float(_deadline_ms - Time.get_ticks_msec()) / 1000.0
	return clampf(left / _turn_total, 0.0, 1.0)


## Your two cards and what they make. hole = [] hides them.
func set_hand(hole: Array, text: String, folded: bool) -> void:
	if hole.size() != 2:
		_hand_box.visible = false
		_hand_label.visible = false
		return
	_hand_box.visible = true
	_hand_label.visible = true
	_card_a.set_value(int(hole[0]))
	_card_b.set_value(int(hole[1]))
	_card_a.set_dimmed(folded)
	_card_b.set_dimmed(folded)
	_hand_label.text = "Folded" if folded else text


## The community cards (0 to 5 of them), drawn like your own cards.
func set_board(board: Array) -> void:
	_board_box.visible = board.size() > 0
	for i in range(_board_cards.size()):
		var c = _board_cards[i]
		c.visible = i < board.size()
		if i < board.size():
			c.set_value(int(board[i]))


func update_actions(state: Dictionary) -> void:
	_story_match = bool(state.get("no_rebuy", false))
	_legal = state.get("legal", {})
	var was_my_turn: bool = _my_turn
	_my_turn = not _legal.is_empty()
	if _my_turn and not was_my_turn:
		Audio.sfx("turn")
	_waiting = int(state.get("phase", 0)) == 0
	_pot = int(state.get("pot", 0))
	_cur_bet = int(state.get("current_bet", 0))
	_my_bet = 0
	_to_act_name = ""
	var you: int = int(state.get("you", -1))
	var seats: Array = state.get("seats", [])
	var my_stack := 0
	var my_name := "You"
	var seated := false
	var sitting_out := false
	var in_hand := false
	if you >= 0 and you < seats.size():
		var me: Dictionary = seats[you]
		_my_bet = int(me["bet"])
		my_stack = int(me["stack"])
		my_name = str(me["name"])
		seated = bool(me["occupied"])
		sitting_out = bool(me["sitting_out"])
		in_hand = bool(me["in_hand"]) and not _waiting     # the flag lingers after a hand ends
		_can_preact = in_hand and not bool(me["folded"]) and not bool(me["all_in"])
	else:
		_can_preact = false
	var to_act: int = int(state.get("to_act", -1))
	if to_act >= 0 and to_act < seats.size():
		_to_act_name = str(seats[to_act]["name"])

	_turn_total = float(state.get("turn_seconds", 25.0))
	var seconds: float = float(state.get("seconds_left", 0.0))
	_deadline_ms = Time.get_ticks_msec() + int(seconds * 1000.0) if seconds > 0.0 else 0
	var nh: float = float(state.get("next_hand_seconds", 0.0))
	_next_hand_ms = Time.get_ticks_msec() + int(nh * 1000.0) if nh > 0.0 else 0

	_sitting_out = sitting_out
	_seated = seated
	_refresh_menu()

	# wallet panel: chips on the table vs chips you own away from it
	_wallet_name.text = my_name
	_wallet_stack.text = "Stack %s" % Overlay.fmt(my_stack)
	# story matches are played with match chips only: no wallet, no rebuys
	var story: bool = _story_match
	_wallet_bank.text = "Story match" if story else "Wallet %s" % Overlay.fmt(int(state.get("bankroll", 0)))

	if _my_turn:
		if _legal["check"]:
			_check_call.text = "Check"
		else:
			_check_call.text = "Call %s" % Overlay.fmt(int(_legal["call"]))
		var lo: int = _legal["min_raise_to"]
		var hi: int = maxi(int(_legal["max_raise_to"]), lo)
		var keep: float = _slider.value
		_slider.min_value = lo
		_slider.max_value = hi
		_slider.value = clampf(keep, float(lo), float(hi))
		if keep < float(lo):
			_slider.value = lo
	else:
		_check_call.text = "Check"
		_allin_armed_until = 0
	if _waiting:
		_pre_check.button_pressed = false
	else:
		_show_row.visible = false        # a new hand has started
	_refresh_buttons()
	_refresh_raise_text()

	# the pre-action: fires once, the moment it becomes your turn
	var key: String = "%d:%d:%d" % [int(state.get("hand_id", 0)), int(state.get("phase", 0)), to_act]
	if _my_turn and _pre_check.button_pressed and key != _last_turn_key:
		_last_turn_key = key
		_pre_check.button_pressed = false
		action_pressed.emit("check" if _legal["check"] else "fold", 0)
		return
	if _my_turn:
		_last_turn_key = key

	# the removal countdown for your seat, if you are sitting out
	_sitout_deadline_ms = 0
	if you >= 0 and you < seats.size() and seats[you].has("sitout_left"):
		_sitout_deadline_ms = Time.get_ticks_msec() + int(float(seats[you]["sitout_left"]) * 1000.0)

	# busted (no chips): the rebuy prompt in the middle; sitting out: a
	# small bar at the top so the table stays in view
	var busted: bool = seated and my_stack == 0 and not in_hand and not story
	_pending_bust = []
	if busted and Time.get_ticks_msec() < hold_bust_until_ms:
		_pending_bust = [int(state.get("min_buy_in", 0)), int(state.get("max_buy_in", 0)), int(state.get("bankroll", 0))]
		if _center_mode != "rebuy":
			_center_panel.visible = false
	elif busted:
		_show_rebuy(int(state.get("min_buy_in", 0)), int(state.get("max_buy_in", 0)), int(state.get("bankroll", 0)))
	else:
		_center_panel.visible = false
		_center_mode = ""
	_sitout_bar.visible = seated and sitting_out and not busted and not allow_reload
	_chat_root.visible = true
	_others.clear()
	for sv in seats:
		if bool(sv.get("occupied", false)) and int(sv["i"]) != you:
			_others.append([int(sv["i"]), str(sv["name"])])
	set_invite_code(str(state.get("code", "")))
	_refresh_sitout_bar()


func _show_rebuy(min_buy: int, max_buy: int, wallet: int) -> void:
	var cap: int = mini(max_buy, wallet)
	_center_panel.visible = true
	_center_sitin.visible = false
	var first_time: bool = _center_mode != "rebuy"
	_center_mode = "rebuy"
	_center_title.text = "You're out of chips"
	if wallet < min_buy:
		_center_info.text = "Your wallet has %s. This table needs at least %s to sit." % [Overlay.fmt(wallet), Overlay.fmt(min_buy)]
		_center_amount.visible = false
		_center_slider.visible = false
		_center_rebuy.visible = false
		_center_reload.visible = allow_reload
		return
	_center_info.text = "Wallet: %s   (table buy-in %s - %s)" % [Overlay.fmt(wallet), Overlay.fmt(min_buy), Overlay.fmt(max_buy)]
	_center_amount.visible = true
	_center_slider.visible = true
	_center_rebuy.visible = true
	_center_reload.visible = false
	_center_slider.min_value = min_buy
	_center_slider.max_value = maxi(cap, min_buy)
	if first_time:
		_center_slider.value = clampi(min_buy * 2, min_buy, maxi(cap, min_buy))
	_center_amount.text = "Buy back in for %s" % Overlay.fmt(int(_center_slider.value))
	_center_rebuy.text = "Rebuy"


## Left side: the last few chat lines (they fade), a chat box (Enter or T),
## and the quick emotes.
func _build_chat(root: Control) -> void:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.custom_minimum_size = Vector2(300, 0)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(col)
	_pin(col, 0.0, 0.5, Vector2(16, 0))
	_chat_root = col
	_chat_log = VBoxContainer.new()
	_chat_log.add_theme_constant_override("separation", 2)
	_chat_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_chat_log)
	_chat_input = LineEdit.new()
	_chat_input.placeholder_text = "Say something ... (Enter to send)"
	_chat_input.max_length = GameOptions.CHAT_MAX
	_chat_input.custom_minimum_size = Vector2(300, 36)
	_chat_input.visible = false
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.04, 0.04, 0.06, 0.85)
	box.set_corner_radius_all(10)
	box.set_content_margin_all(8)
	_chat_input.add_theme_stylebox_override("normal", box)
	_chat_input.add_theme_stylebox_override("focus", box)
	_chat_input.text_submitted.connect(func(t: String):
		if t.strip_edges() != "":
			chat_sent.emit(t.strip_edges())
		_close_chat())
	_chat_input.gui_input.connect(func(e: InputEvent):
		if e is InputEventKey and e.pressed and (e as InputEventKey).keycode == KEY_ESCAPE:
			_close_chat()
			_chat_input.accept_event())
	col.add_child(_chat_input)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	col.add_child(row)
	var chat_btn := _button("Chat", 70, 32)
	_paint(chat_btn, C_BUTTON, Color(1, 1, 1), 16)
	chat_btn.pressed.connect(_open_chat)
	row.add_child(chat_btn)
	var emote_btn := _button("Emotes", 84, 32)
	_paint(emote_btn, C_BUTTON, Color(1, 1, 1), 16)
	emote_btn.pressed.connect(func():
		_close_stare_picker()
		_emote_grid.visible = false
		_wheel.open())
	row.add_child(emote_btn)
	# the wheel of body emotes; its middle opens the quick lines
	_wheel = EmoteWheel.new()
	root.add_child(_wheel)
	_wheel.picked.connect(func(idx: int): gesture_sent.emit(idx, -1))
	_wheel.say_requested.connect(func(): _emote_grid.visible = true)
	# the emote panel: "Moves" your character does, "Say" quick lines
	var panel := VBoxContainer.new()
	panel.add_theme_constant_override("separation", 4)
	panel.visible = false
	col.add_child(panel)
	_emote_grid = panel
	_stare_box = VBoxContainer.new()
	_stare_box.add_theme_constant_override("separation", 4)
	_stare_box.visible = false
	panel.add_child(_stare_box)
	var say_label := _section_label("SAY")
	panel.add_child(say_label)
	var grid := GridContainer.new()
	_say_section = [say_label, grid]
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	panel.add_child(grid)
	for i in range(GameOptions.EMOTES.size()):
		var idx: int = i
		var b := _button(str(GameOptions.EMOTES[i]), 70, 30)
		b.add_theme_font_size_override("font_size", 13)
		_paint(b, Color(0.20, 0.22, 0.30, 0.95), Color(1, 1, 1), 14)
		b.pressed.connect(func():
			emote_sent.emit(idx)
			_emote_grid.visible = false)
		grid.add_child(b)


func _section_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", Color(1, 1, 1, 0.6))
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	l.add_theme_constant_override("outline_size", 4)
	return l


## Staredown needs someone to stare at: list everyone else at the table.
func _open_stare_picker(idx: int) -> void:
	for c in _stare_box.get_children():
		c.queue_free()
	if _others.is_empty():
		var none := _section_label("Nobody else at the table to stare down")
		_stare_box.add_child(none)
	else:
		_stare_box.add_child(_section_label("STARE DOWN WHO?"))
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", 6)
		row.add_theme_constant_override("v_separation", 6)
		row.custom_minimum_size = Vector2(300, 0)
		_stare_box.add_child(row)
		for o in _others:
			var seat: int = int(o[0])
			var b := _button(str(o[1]), 0, 30)
			b.add_theme_font_size_override("font_size", 13)
			_paint(b, Color(0.55, 0.12, 0.12, 0.95), Color(1, 1, 1), 13)
			b.pressed.connect(func():
				gesture_sent.emit(idx, seat)
				_close_stare_picker()
				_emote_grid.visible = false)
			row.add_child(b)
	var cancel := _button("Cancel", 70, 26)
	cancel.add_theme_font_size_override("font_size", 12)
	_paint(cancel, Color(0.20, 0.22, 0.30, 0.95), Color(1, 1, 1), 12)
	cancel.pressed.connect(_close_stare_picker)
	_stare_box.add_child(cancel)
	_stare_box.visible = true
	for c in _say_section:
		c.visible = false


func _close_stare_picker() -> void:
	_stare_box.visible = false
	for c in _say_section:
		c.visible = true


func _open_chat() -> void:
	_chat_input.visible = true
	_chat_input.grab_focus()


func _close_chat() -> void:
	_chat_input.text = ""
	_chat_input.release_focus()
	_chat_input.visible = false


## A line in the chat log. Lines fade away after 15 seconds; at most 7 stay.
func add_chat_line(who: String, text: String, mine: bool, emote: bool = false) -> void:
	var l := _label(15, Color(1.0, 0.86, 0.45) if emote else Color(1, 1, 1))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(300, 0)
	l.text = "%s: %s" % ["You" if mine else who, text]
	l.set_meta("born", Time.get_ticks_msec())
	_chat_log.add_child(l)
	while _chat_log.get_child_count() > 7:
		var old: Node = _chat_log.get_child(0)
		_chat_log.remove_child(old)
		old.queue_free()


## Private tables: the code to give your friends, with a Copy button.
func _build_invite(root: Control) -> void:
	var panel := _panel(Color(0.05, 0.05, 0.08, 0.8), 14, 8)
	panel.visible = false
	root.add_child(panel)
	_pin(panel, 1.0, 0.0, Vector2(16, 60))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)
	_invite_label = _label(15, Color(1, 1, 1))
	_invite_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_invite_label)
	_invite_copy = _button("Copy", 64, 28)
	_paint(_invite_copy, GOLD, INK, 14)
	_invite_copy.pressed.connect(func():
		DisplayServer.clipboard_set(_invite_code)
		_invite_copy.text = "Copied!"
		await get_tree().create_timer(1.5).timeout
		_invite_copy.text = "Copy")
	row.add_child(_invite_copy)
	_invite_panel = panel


func set_invite_code(code: String) -> void:
	_invite_code = code
	_invite_panel.visible = code != ""
	_invite_label.text = "Private table  ·  invite code  %s" % code


## A small bar at the top while you sit out: the countdown to being taken
## off the table, and a button to sit back in.
func _build_sitout_bar(root: Control) -> void:
	var panel := _panel(Color(0.45, 0.06, 0.05, 0.82), 20, 8)
	panel.visible = false
	root.add_child(panel)
	_pin(panel, 0.5, 0.0, Vector2(0, 104))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	panel.add_child(row)
	var stop := TextureRect.new()
	stop.texture = Overlay.stop_texture()
	stop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	stop.custom_minimum_size = Vector2(26, 26)
	stop.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(stop)
	_sitout_label = _label(16)
	_sitout_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_sitout_label)
	var back := _button("Sit back in", 120, 32)
	_paint(back, Color(0.96, 0.96, 0.94), INK, 16)
	back.pressed.connect(func(): sit_in_pressed.emit())
	row.add_child(back)
	_sitout_bar = panel


func _refresh_sitout_bar() -> void:
	if _sitout_bar == null or not _sitout_bar.visible:
		return
	var text := "You are sitting out"
	if _sitout_deadline_ms > 0:
		var left: int = maxi(0, int(ceil(float(_sitout_deadline_ms - Time.get_ticks_msec()) / 1000.0)))
		text += "  ·  removed from the table in %d:%02d" % [left / 60, left % 60]
	_sitout_label.text = text


func _show_sitout() -> void:
	_center_panel.visible = true
	_center_mode = "sitout"
	_center_title.text = "You are sitting out"
	_center_info.text = "You are not being dealt in. Sit back in to play the next hand."
	_center_amount.visible = false
	_center_slider.visible = false
	_center_rebuy.visible = false
	_center_reload.visible = false
	_center_sitin.visible = true


func _refresh_raise_text() -> void:
	var amount: int = int(_slider.value)
	var top: int = int(_legal.get("max_raise_to", 0))
	var allin: bool = _my_turn and top > 0 and amount >= top
	if allin:
		if _allin_armed_until > Time.get_ticks_msec():
			_raise.text = "Confirm all-in?"
		else:
			_raise.text = "All-in %s" % Overlay.fmt(top)
	elif _cur_bet == 0:
		_raise.text = "Bet %s" % Overlay.fmt(amount)
	else:
		_raise.text = "Raise to %s" % Overlay.fmt(amount)
	if allin != _raise_is_allin:
		_raise_is_allin = allin
		if allin:
			_paint(_raise, C_ALLIN, Color(1, 1, 1), 16)
		else:
			_paint(_raise, C_RAISE, INK, 16)


## The hand is over and your cards are still hidden: offer to show them.
func offer_show() -> void:
	_shown_mask = 0
	for b in _show_btns:
		b.disabled = false
	_show_row.visible = true


func hide_show_offer() -> void:
	_show_row.visible = false


func _on_show(which: int) -> void:
	_shown_mask |= which
	show_cards_pressed.emit(which)
	_show_btns[0].disabled = (_shown_mask & 1) != 0
	_show_btns[1].disabled = (_shown_mask & 2) != 0
	_show_btns[2].disabled = _shown_mask == 3
	if _shown_mask == 3:
		_show_row.visible = false
	Audio.sfx("hover")


func _refresh_buttons() -> void:
	var can_raise: bool = _my_turn and bool(_legal.get("can_raise", false))
	_turn_row.visible = _my_turn
	_pre_check.visible = (not _my_turn) and _can_preact
	_raise.disabled = not can_raise
	_slider.editable = can_raise
	_slider.modulate = Color(1, 1, 1, 1.0 if can_raise else 0.3)
	_update_status()


func _update_status() -> void:
	var now: int = Time.get_ticks_msec()
	var frac: float = timer_fraction()
	if _my_turn:
		var left: int = 0
		if _deadline_ms > 0:
			left = maxi(0, int(ceil(float(_deadline_ms - now) / 1000.0)))
			_status.text = "YOUR TURN   %d s" % left
		else:
			_status.text = "YOUR TURN"
		_status.add_theme_color_override("font_color", Color(0.4, 1.0, 0.6))
	elif _waiting:
		_status.text = "Waiting for the next hand..."
		_status.add_theme_color_override("font_color", Color(0.85, 0.85, 0.9))
		frac = -1.0
	elif _to_act_name != "":
		_status.text = "Waiting for %s..." % _to_act_name
		_status.add_theme_color_override("font_color", Color(0.85, 0.85, 0.9))
	else:
		_status.text = ""
	_timer_bar.visible = frac >= 0.0
	if frac >= 0.0:
		_timer_bar.value = frac
		_timer_fill.bg_color = Color(0.3, 1.0, 0.5).lerp(Color(1.0, 0.25, 0.2), clampf(1.0 - frac * 2.0, 0.0, 1.0))


func _process(_delta: float) -> void:
	_update_status()
	# chat lines fade out after 12-15 s
	var now_ms: int = Time.get_ticks_msec()
	for l in _chat_log.get_children():
		var age: float = (now_ms - int(l.get_meta("born", now_ms))) / 1000.0
		if age > 15.0:
			l.queue_free()
		else:
			(l as Control).modulate.a = clampf((15.0 - age) / 3.0, 0.0, 1.0)
	_refresh_sitout_bar()
	if not _pending_bust.is_empty() and Time.get_ticks_msec() >= hold_bust_until_ms:
		_show_rebuy(_pending_bust[0], _pending_bust[1], _pending_bust[2])
		_pending_bust = []
	if _center_mode == "rebuy" and _sitout_deadline_ms > 0:
		var left: int = maxi(0, int(ceil(float(_sitout_deadline_ms - Time.get_ticks_msec()) / 1000.0)))
		_center_title.text = "You're out of chips  ·  %d:%02d" % [left / 60, left % 60]
	var now: int = Time.get_ticks_msec()
	if _allin_armed_until > 0 and now > _allin_armed_until:
		_allin_armed_until = 0
		_refresh_raise_text()
	if _next_hand_ms > 0 and _waiting:
		var left: int = maxi(0, int(ceil(float(_next_hand_ms - now) / 1000.0)))
		_countdown.text = "Next hand in %d..." % left
		_countdown.visible = left > 0
	else:
		_countdown.visible = false
	if _fps.visible:
		_fps.text = "%d FPS" % Engine.get_frames_per_second()


# ====================================================================== button logic

func _on_check_call() -> void:
	if _legal.get("check", false):
		action_pressed.emit("check", 0)
	else:
		action_pressed.emit("call", 0)


## Raise by the amount on the meter. With the meter at the top this is an
## all-in, which needs a second click so it can never happen by accident.
func _on_raise() -> void:
	if not _raise_is_allin:
		action_pressed.emit("raise", int(_slider.value))
		return
	var now: int = Time.get_ticks_msec()
	if _allin_armed_until > now:
		_allin_armed_until = 0
		action_pressed.emit("allin", 0)
	else:
		_allin_armed_until = now + ALLIN_CONFIRM_MS
		_refresh_raise_text()


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return
	var ke: InputEventKey = event
	if not ke.pressed or ke.echo:
		return
	if _chat_input.has_focus():
		return
	if (ke.keycode == KEY_ENTER or ke.keycode == KEY_T) and _chat_root.visible and not _menu_panel.visible:
		_open_chat()
		get_viewport().set_input_as_handled()
		return
	if ke.keycode == KEY_ESCAPE:
		toggle_menu()
	elif ke.keycode == KEY_F3:
		toggle_fps()
	elif _my_turn and ke.keycode == KEY_F:
		action_pressed.emit("fold", 0)
	elif _my_turn and ke.keycode == KEY_C:
		_on_check_call()
