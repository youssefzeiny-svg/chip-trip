extends CanvasLayer
## Every screen before you sit down, in order:
##   connecting -> log in / create account -> welcome back -> lobby
##   -> table size (6-max / 9-max) -> map -> stakes and buy-in -> finding a table
##
## Like the table HUD it decides nothing about the game. It shows what the
## driver tells it and emits signals when the player has chosen something.
## Drawn over the dimmed 3D table.

signal login_submitted(player_name: String, password: String, remember: bool)
signal register_submitted(player_name: String, password: String, remember: bool)
signal find_game_requested(seats: int, venue: int, stakes: int, buy_in: int)
signal private_create_requested(seats: int, venue: int, stakes: int, buy_in: int)
signal join_code_requested(code: String)
signal stats_requested
signal look_chosen(look: Dictionary)
signal buy_requested(id: String, color: int)
signal equip_requested(slot: String, id: String, color: int)
signal daily_pressed
signal logout_pressed
signal retry_pressed
signal story_requested(level: int)

const GameOptions = preload("res://scripts/shared/game_options.gd")
const Venues = preload("res://scripts/client3d/venues.gd")
const WardrobePanel = preload("res://scripts/client3d/wardrobe_panel.gd")
const SoundSettings = preload("res://scripts/client3d/sound_settings.gd")
const Card2D = preload("res://scripts/client3d/card_2d.gd")
const Credits = preload("res://scripts/client3d/credits.gd")
const Story = preload("res://scripts/shared/story.gd")
const PokerBot = preload("res://scripts/engine/poker_bot.gd")

const GOLD := Color(1.0, 0.84, 0.35)
const SOFT := Color(0.75, 0.8, 0.9)
const RED := Color(1.0, 0.45, 0.4)
const GREEN := Color(0.5, 0.95, 0.6)

var _pages: Dictionary = {}      # page name -> Control
var _page := ""
var _profile: Dictionary = {}
var _wardrobe
var _settings
var _creating := false           # first login: choosing a character before anything else
var _welcome_is_new := false
var _credits_from := "lobby"     # the page the Credits button was pressed on

# status
var _status_label: Label
var _retry: Button
# login
var _name_edit: LineEdit
var _pass_edit: LineEdit
var _remember: CheckBox
var _login_msg: Label
var _login_btn: Button
var _register_btn: Button
# welcome
var _hello: Label
var _welcome_chips: Label
# lobby
var _lobby_name: Label
var _lobby_chips: Label
var _level: Label
var _xp_bar: ProgressBar
var _xp_text: Label
var _stats: Label
var _online: Label
var _play: Button
# shared between welcome and lobby
var _daily_buttons: Array = []
var _daily_notes: Array = []
var _messages: Array = []
# game choice
var _choice_seats := 6
var _choice_venue := GameOptions.ANY_VENUE
var _choice_stakes := 1
var _private := false            # creating a private table instead of matchmaking
var _return_page := "play"      # where a refused request sends you back to
var _code_edit: LineEdit
var _center: Control
var _play_root: Control
var _watermark: TextureRect
var _panel_logo: TextureRect
var _size_cards: Dictionary = {}
var _map_cards: Dictionary = {}
var _play_title: Label
var _play_wallet: Label
var _friends_msg: Label
var _stats_data: Dictionary = {}
var _stats_tab := "me"
var _stats_body: VBoxContainer
var _stats_tabs: Dictionary = {}
var _stake_buttons: Array = []
var _buyin_slider: HSlider
var _buyin_label: Label
var _buyin_range: Label
var _buyin_summary: Label
var _buyin_msg: Label
var _find_btn: Button
var _story_root: Control
var _story_cards: VBoxContainer   # rebuilt each time the page opens (progress changes)
var _story_row: HBoxContainer
var _story_msg: Label
var _story_last_msg: Array = ["", true]


func _ready() -> void:
	layer = 20
	var root := Control.new()
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# a solid felt-green backdrop: the 3D game is hidden behind the menus
	var bg := TextureRect.new()
	bg.texture = _backdrop()
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.mouse_filter = Control.MOUSE_FILTER_STOP   # nothing behind is clickable
	root.add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# a big faint chip turning slowly in the corner
	_watermark = TextureRect.new()
	_watermark.texture = load("res://assets/branding/logo.png") if ResourceLoader.exists("res://assets/branding/logo.png") else null
	_watermark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_watermark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_watermark.size = Vector2(760, 760)
	_watermark.pivot_offset = Vector2(380, 380)
	_watermark.modulate = Color(1, 1, 1, 0.035)
	_watermark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_watermark)
	_watermark.anchor_left = 1.0
	_watermark.anchor_right = 1.0
	_watermark.anchor_top = 1.0
	_watermark.anchor_bottom = 1.0
	_watermark.position = Vector2(-470, -470)
	_watermark.offset_left = -470
	_watermark.offset_top = -470
	_watermark.offset_right = 290
	_watermark.offset_bottom = 290

	var center := CenterContainer.new()
	root.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_center = center
	_play_root = Control.new()
	root.add_child(_play_root)
	_play_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_play_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_play_root.visible = false
	_story_root = Control.new()
	root.add_child(_story_root)
	_story_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_story_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_story_root.visible = false

	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.07, 0.10, 0.96)
	sb.set_corner_radius_all(16)
	sb.set_content_margin_all(28)
	sb.border_color = Color(1, 1, 1, 0.10)
	sb.set_border_width_all(1)
	panel.add_theme_stylebox_override("panel", sb)
	panel.custom_minimum_size = Vector2(480, 0)
	center.add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	panel.add_child(col)

	var logo := TextureRect.new()
	logo.texture = _watermark.texture
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size = Vector2(0, 118)
	col.add_child(logo)
	_panel_logo = logo

	_build_status(_new_page(col, "status"))
	_build_login(_new_page(col, "login"))
	_build_welcome(_new_page(col, "welcome"))
	_build_lobby(_new_page(col, "lobby"))
	_build_play(_play_root)
	_build_story(_story_root)
	_build_wardrobe(_new_page(col, "wardrobe"))
	_build_settings(_new_page(col, "settings"))
	_build_friends(_new_page(col, "friends"))
	_build_stats(_new_page(col, "stats"))
	_build_credits(_new_page(col, "credits"))
	show_status("")


# ====================================================================== small builders

func _new_page(col: VBoxContainer, page_name: String) -> VBoxContainer:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 12)
	col.add_child(page)
	_pages[page_name] = page
	return page


func _label(text: String, size_px: int, color: Color = Color(1, 1, 1), centered: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if centered:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func _button(text: String, height: int = 46) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, height)
	b.add_theme_font_size_override("font_size", 18)
	return b


## The one button on each page you are most likely to want.
func _primary(b: Button) -> void:
	for state in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = GOLD if state == "normal" else (GOLD.lightened(0.15) if state == "hover" else GOLD.darkened(0.15))
		sb.set_corner_radius_all(8)
		b.add_theme_stylebox_override(state, sb)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, Color(0.08, 0.07, 0.03))


func _back(page: VBoxContainer, target: String) -> void:
	var b := _button("Back", 38)
	b.add_theme_font_size_override("font_size", 15)
	b.pressed.connect(func(): _show(target))
	page.add_child(b)


func _edit(placeholder: String) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.custom_minimum_size = Vector2(0, 44)
	e.add_theme_font_size_override("font_size", 18)
	return e


## Daily reward button + "already claimed" note + a message line. The welcome
## page and the lobby both have a set; they are always updated together.
func _add_daily(page: VBoxContainer) -> void:
	var b := _button("")
	b.pressed.connect(func(): daily_pressed.emit())
	page.add_child(b)
	_daily_buttons.append(b)
	var note := _label("", 15, SOFT, true)
	page.add_child(note)
	_daily_notes.append(note)
	var msg := _label("", 16, GREEN, true)
	msg.visible = false
	page.add_child(msg)
	_messages.append(msg)


# ====================================================================== pages

func _build_status(page: VBoxContainer) -> void:
	_status_label = _label("", 18, SOFT, true)
	page.add_child(_status_label)
	_retry = _button("Try again")
	_retry.pressed.connect(func(): retry_pressed.emit())
	page.add_child(_retry)


func _build_login(page: VBoxContainer) -> void:
	page.add_child(_label("Log in, or create an account to start with free chips.", 16, SOFT, true))

	_name_edit = _edit("Name")
	_name_edit.max_length = 16
	_name_edit.text_submitted.connect(func(_t: String): _pass_edit.grab_focus())
	page.add_child(_name_edit)

	_pass_edit = _edit("Password")
	_pass_edit.secret = true
	_pass_edit.max_length = 64
	_pass_edit.text_submitted.connect(func(_t: String): _submit(false))
	page.add_child(_pass_edit)

	_remember = CheckBox.new()
	_remember.text = "Remember me on this computer"
	_remember.button_pressed = true
	_remember.add_theme_font_size_override("font_size", 16)
	page.add_child(_remember)

	_login_msg = _label("", 16, RED, true)
	page.add_child(_login_msg)

	_login_btn = _button("Log in", 50)
	_primary(_login_btn)
	_login_btn.pressed.connect(func(): _submit(false))
	page.add_child(_login_btn)

	_register_btn = _button("Create account")
	_register_btn.pressed.connect(func(): _submit(true))
	page.add_child(_register_btn)
	page.add_child(_credits_button("login"))


func _build_welcome(page: VBoxContainer) -> void:
	_hello = _label("", 26, Color(1, 1, 1), true)
	page.add_child(_hello)
	_welcome_chips = _label("", 30, GOLD, true)
	page.add_child(_welcome_chips)
	_add_daily(page)
	var go := _button("Continue", 54)
	go.add_theme_font_size_override("font_size", 22)
	_primary(go)
	go.pressed.connect(func(): _show("lobby"))
	page.add_child(go)


func _build_lobby(page: VBoxContainer) -> void:
	var head := HBoxContainer.new()
	page.add_child(head)
	_lobby_name = _label("", 22)
	_lobby_name.autowrap_mode = TextServer.AUTOWRAP_OFF
	_lobby_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_lobby_name)
	_lobby_chips = _label("", 22, GOLD)
	_lobby_chips.autowrap_mode = TextServer.AUTOWRAP_OFF
	head.add_child(_lobby_chips)

	var level_row := HBoxContainer.new()
	level_row.add_theme_constant_override("separation", 10)
	page.add_child(level_row)
	_level = _label("", 17)
	_level.autowrap_mode = TextServer.AUTOWRAP_OFF
	level_row.add_child(_level)
	_xp_bar = ProgressBar.new()
	_xp_bar.show_percentage = false
	_xp_bar.custom_minimum_size = Vector2(0, 14)
	_xp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_xp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var fill := StyleBoxFlat.new()
	fill.bg_color = GOLD
	fill.set_corner_radius_all(7)
	_xp_bar.add_theme_stylebox_override("fill", fill)
	var back := StyleBoxFlat.new()
	back.bg_color = Color(1, 1, 1, 0.10)
	back.set_corner_radius_all(7)
	_xp_bar.add_theme_stylebox_override("background", back)
	level_row.add_child(_xp_bar)
	_xp_text = _label("", 14, SOFT)
	_xp_text.autowrap_mode = TextServer.AUTOWRAP_OFF
	level_row.add_child(_xp_text)

	_stats = _label("", 15, SOFT, true)
	page.add_child(_stats)

	_play = _button("Play", 58)
	_play.add_theme_font_size_override("font_size", 24)
	_primary(_play)
	_play.pressed.connect(func():
		_private = false
		_show("play"))
	page.add_child(_play)
	var story_btn := _button("Story mode  ·  beat the bosses", 48)
	story_btn.add_theme_font_size_override("font_size", 19)
	story_btn.pressed.connect(func(): show_story())
	page.add_child(story_btn)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	page.add_child(grid)
	var friends := _button("Play with friends")
	friends.pressed.connect(func(): _show("friends"))
	var stats_btn := _button("Stats & leaderboard")
	stats_btn.pressed.connect(func(): _show("stats"))
	var wardrobe := _button("Wardrobe")
	wardrobe.pressed.connect(func():
		_creating = false
		_wardrobe.open("wardrobe", _profile)
		_show("wardrobe"))
	var settings_btn := _button("Settings")
	settings_btn.pressed.connect(func(): _show("settings"))
	for b in [friends, stats_btn, wardrobe, settings_btn]:
		(b as Button).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(b)

	_add_daily(page)

	_online = _label("", 14, SOFT, true)
	page.add_child(_online)


	var logout := _button("Log out", 38)
	logout.add_theme_font_size_override("font_size", 15)
	logout.pressed.connect(func(): logout_pressed.emit())
	page.add_child(logout)
	page.add_child(_credits_button("lobby"))


func _build_wardrobe(page: VBoxContainer) -> void:
	_wardrobe = WardrobePanel.new()
	page.add_child(_wardrobe)
	_wardrobe.look_chosen.connect(func(look: Dictionary): look_chosen.emit(look))
	_wardrobe.buy_requested.connect(func(id: String, color: int): buy_requested.emit(id, color))
	_wardrobe.equip_requested.connect(func(slot: String, id: String, color: int): equip_requested.emit(slot, id, color))
	_wardrobe.closed.connect(func(): show_lobby())


func _build_friends(page: VBoxContainer) -> void:
	page.add_child(_label("Play with friends", 22, Color(1, 1, 1), true))
	page.add_child(_label("Make a private table and send your friends its code. Only people with the code can join.", 15, SOFT, true))
	var create := _button("Create a private table", 52)
	_primary(create)
	create.pressed.connect(func():
		_private = true
		_show("play"))
	page.add_child(create)
	page.add_child(_label("Got a code from a friend?", 16, Color(1, 1, 1), true))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	page.add_child(row)
	_code_edit = _edit("Invite code, e.g. K7PQ2M")
	_code_edit.max_length = 8
	_code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code_edit.text_changed.connect(func(t: String):
		var caret: int = _code_edit.caret_column
		_code_edit.text = t.to_upper()
		_code_edit.caret_column = caret)
	_code_edit.text_submitted.connect(func(_t: String): _join_code())
	row.add_child(_code_edit)
	var join := _button("Join", 46)
	join.custom_minimum_size.x = 100
	join.pressed.connect(_join_code)
	row.add_child(join)
	page.add_child(_label("You sit down with half the table's maximum buy-in.", 14, SOFT, true))
	_friends_msg = _label("", 15, RED, true)
	page.add_child(_friends_msg)
	_back(page, "lobby")


func _build_stats(page: VBoxContainer) -> void:
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	page.add_child(tabs)
	for t in [["me", "My stats"], ["hands", "Recent hands"], ["board", "Leaderboard"]]:
		var id: String = t[0]
		var b := _button(str(t[1]), 38)
		b.toggle_mode = true
		b.add_theme_font_size_override("font_size", 15)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func():
			_stats_tab = id
			_fill_stats())
		tabs.add_child(b)
		_stats_tabs[id] = b
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(560, 360)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(scroll)
	_stats_body = VBoxContainer.new()
	_stats_body.add_theme_constant_override("separation", 8)
	_stats_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_stats_body)
	_back(page, "lobby")


## Called by the driver when the server's numbers arrive.
func set_stats(stats: Dictionary) -> void:
	_stats_data = stats
	if _page == "stats":
		_fill_stats()


func _fill_stats() -> void:
	for id in _stats_tabs.keys():
		(_stats_tabs[id] as Button).button_pressed = id == _stats_tab
	for c in _stats_body.get_children():
		c.queue_free()
	if _stats_data.is_empty():
		_stats_body.add_child(_label("Loading ...", 16, SOFT, true))
		return
	match _stats_tab:
		"me":
			var played: int = int(_stats_data["hands_played"])
			var won: int = int(_stats_data["hands_won"])
			var rate: String = ("%d%%" % int(roundf(100.0 * won / played))) if played > 0 else "-"
			var net: int = int(_stats_data["net"])
			var lb: Dictionary = _stats_data["leaderboard"]
			_stat_row("Hands played", commas(played))
			_stat_row("Hands won", "%s  (%s)" % [commas(won), rate])
			_stat_row("Net result at tables", ("+" if net > 0 else "") + commas(net) + " chips", GREEN if net > 0 else (RED if net < 0 else Color(1, 1, 1)))
			_stat_row("Biggest pot won", commas(int(_stats_data["biggest_pot"])) + " chips", GOLD)
			_stat_row("Best hand ever", str(_stats_data["best_hand"]) if str(_stats_data["best_hand"]) != "" else "-")
			_stat_row("Rank by chips", "#%d of %d" % [int(lb["my_chips_rank"]), int(lb["players"])])
			_stat_row("Rank by level", "#%d of %d" % [int(lb["my_level_rank"]), int(lb["players"])])
		"hands":
			var hist: Array = _stats_data["history"]
			if hist.is_empty():
				_stats_body.add_child(_label("No hands yet. Your last 20 hands show up here.", 16, SOFT, true))
			for e in hist:
				_hand_row(e)
		"board":
			var lb2: Dictionary = _stats_data["leaderboard"]
			_stats_body.add_child(_label("Most chips", 18, GOLD))
			var i := 1
			for r in lb2["chips"]:
				_rank_row(i, str(r["name"]), commas(int(r["chips"])) + " chips", bool(r["me"]))
				i += 1
			_stats_body.add_child(_label("Highest level", 18, GOLD))
			i = 1
			for r in lb2["level"]:
				_rank_row(i, str(r["name"]), "Level %d" % int(r["level"]), bool(r["me"]))
				i += 1


func _stat_row(name_text: String, value: String, color: Color = Color(1, 1, 1)) -> void:
	var row := HBoxContainer.new()
	_stats_body.add_child(row)
	var l := _label(name_text, 17, SOFT)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	row.add_child(l)
	var v := _label(value, 18, color)
	v.autowrap_mode = TextServer.AUTOWRAP_OFF
	row.add_child(v)


func _rank_row(rank: int, who: String, value: String, me: bool) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_stats_body.add_child(row)
	var col: Color = GOLD if me else Color(1, 1, 1)
	var r := _label("%d." % rank, 16, SOFT)
	r.autowrap_mode = TextServer.AUTOWRAP_OFF
	r.custom_minimum_size.x = 34
	row.add_child(r)
	var n := _label(who + ("  (you)" if me else ""), 16, col)
	n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	n.autowrap_mode = TextServer.AUTOWRAP_OFF
	row.add_child(n)
	var v := _label(value, 16, col)
	v.autowrap_mode = TextServer.AUTOWRAP_OFF
	row.add_child(v)


## One recent hand: your two cards, the board, what you made, chips won or lost.
func _hand_row(e: Dictionary) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	_stats_body.add_child(row)
	for c in e["hole"]:
		var card = Card2D.new(30.0)
		card.set_value(int(c))
		row.add_child(card)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(10, 0)
	row.add_child(gap)
	var board: Array = e["board"]
	for k in range(5):
		var card2 = Card2D.new(24.0)
		if k < board.size():
			card2.set_value(int(board[k]))
		else:
			card2.modulate = Color(1, 1, 1, 0.12)
		card2.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(card2)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 0)
	row.add_child(info)
	var what: String = str(e["hand"])
	match str(e["how"]):
		"folded":
			what = "Folded"
		"everyone folded":
			what = "Won, everyone folded"
	var l := _label("  " + (what if what != "" else "-"), 15, Color(1, 1, 1))
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	info.add_child(l)
	var sub := _label("  " + str(e["table"]), 12, SOFT)
	sub.autowrap_mode = TextServer.AUTOWRAP_OFF
	info.add_child(sub)
	var net: int = int(e["net"])
	var nl := _label(("+" if net > 0 else "") + commas(net), 17, GREEN if net > 0 else (RED if net < 0 else SOFT))
	nl.custom_minimum_size.x = 80
	nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	nl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(nl)


func _join_code() -> void:
	var code: String = _code_edit.text.strip_edges().to_upper()
	if code.length() < 4:
		_friends_msg.text = "Type the code your friend sent you"
		return
	_friends_msg.text = ""
	_return_page = "friends"
	show_status("Joining table %s ..." % code)
	join_code_requested.emit(code)


func _build_settings(page: VBoxContainer) -> void:
	_settings = SoundSettings.new()
	page.add_child(_settings)
	_back(page, "lobby")


## A small, quiet "Credits" link under a page.
func _credits_button(from_page: String) -> Button:
	var b := Button.new()
	b.text = "Credits"
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_color_override("font_color", SOFT.darkened(0.15))
	b.add_theme_color_override("font_hover_color", GOLD)
	b.pressed.connect(func():
		_credits_from = from_page
		_show("credits"))
	return b


## Everyone whose art, music and models are in the game (see credits.gd).
func _build_credits(page: VBoxContainer) -> void:
	page.add_child(_label("Credits", 24, GOLD, true))
	var text := RichTextLabel.new()
	text.bbcode_enabled = true
	text.text = Credits.bbcode(GOLD, SOFT)
	text.custom_minimum_size = Vector2(560, 380)
	text.scroll_active = true
	text.selection_enabled = true
	page.add_child(text)
	var b := _button("Back", 38)
	b.add_theme_font_size_override("font_size", 15)
	b.pressed.connect(func(): _show(_credits_from))
	page.add_child(b)


## The dark felt-green backdrop behind every menu.
static func _backdrop() -> Texture2D:
	var g := Gradient.new()
	g.set_color(0, Color(0.09, 0.25, 0.17))
	g.set_color(1, Color(0.01, 0.04, 0.03))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.42)
	t.fill_to = Vector2(1.05, 1.05)
	t.width = 512
	t.height = 512
	return t


func _process(delta: float) -> void:
	if _watermark != null and _watermark.visible:
		_watermark.rotation += delta * 0.05


## A selectable card: dark panel, gold border when chosen.
func _card(parent: Control, min_size: Vector2, on_press: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = min_size
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		var sb := StyleBoxFlat.new()
		var on: bool = state.contains("pressed")
		sb.bg_color = Color(0.05, 0.06, 0.08, 0.92) if not state.begins_with("hover") else Color(0.09, 0.10, 0.13, 0.95)
		sb.set_corner_radius_all(14)
		sb.border_color = GOLD if on else Color(1, 1, 1, 0.10)
		sb.set_border_width_all(3 if on else 1)
		sb.shadow_color = Color(0, 0, 0, 0.45)
		sb.shadow_size = 8
		b.add_theme_stylebox_override(state, sb)
	b.pressed.connect(on_press)
	parent.add_child(b)
	return b


func _section(parent: Control, text: String) -> void:
	var l := _label(text, 18, GOLD)
	parent.add_child(l)


## The full-screen "Choose your game" page: table size, map (with pictures),
## stakes and buy-in, all at once.
func _build_play(root: Control) -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 56)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 28)
	root.add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	margin.add_child(col)

	# header: logo, title, wallet, back
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	col.add_child(head)
	var logo := TextureRect.new()
	logo.texture = _watermark.texture
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size = Vector2(72, 72)
	head.add_child(logo)
	_play_title = _label("Choose your game", 34, Color(1, 1, 1))
	_play_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_play_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_play_title.autowrap_mode = TextServer.AUTOWRAP_OFF
	head.add_child(_play_title)
	_play_wallet = _label("", 22, GOLD)
	_play_wallet.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_play_wallet.autowrap_mode = TextServer.AUTOWRAP_OFF
	head.add_child(_play_wallet)
	var back := _button("Back", 44)
	back.custom_minimum_size.x = 110
	back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	back.pressed.connect(func(): _show("friends" if _private else "lobby"))
	head.add_child(back)

	# table size
	_section(col, "Table")
	var sizes := HBoxContainer.new()
	sizes.add_theme_constant_override("separation", 14)
	col.add_child(sizes)
	var blurbs := {6: "Up to 6 players  ·  faster, more hands, more action", 9: "Up to 9 players  ·  a full ring, slower and more patient"}
	for seats in GameOptions.SIZES:
		var n: int = seats
		var card := _card(sizes, Vector2(0, 74), func(): _pick_size(n))
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var v := VBoxContainer.new()
		v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 12)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		card.add_child(v)
		var t := _label("%d-max" % n, 24, Color(1, 1, 1), true)
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(t)
		var d := _label(str(blurbs.get(n, "")), 14, SOFT, true)
		d.autowrap_mode = TextServer.AUTOWRAP_OFF
		d.clip_text = true
		d.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(d)
		_size_cards[n] = card

	# map, with a picture of each place
	_section(col, "Map")
	var maps := HBoxContainer.new()
	maps.add_theme_constant_override("separation", 12)
	col.add_child(maps)
	var entries: Array = [[GameOptions.ANY_VENUE, "Any map", "quickest into a game", "res://assets/branding/logo.png"]]
	for i in range(Venues.VENUES.size()):
		var vv: Dictionary = Venues.VENUES[i]
		entries.append([i, vv["name"], vv["subtitle"], "res://assets/branding/venue_%d.jpg" % i])
	for e in entries:
		var idx: int = e[0]
		var card := _card(maps, Vector2(100, 200), func(): _pick_map(idx))
		card.size_flags_stretch_ratio = 1.0
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var v := VBoxContainer.new()
		v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
		v.add_theme_constant_override("separation", 4)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(v)
		var pic := TextureRect.new()
		pic.texture = load(e[3]) if ResourceLoader.exists(e[3]) else null
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED if idx >= 0 else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.custom_minimum_size = Vector2(1, 124)
		pic.size_flags_vertical = Control.SIZE_EXPAND_FILL
		pic.clip_contents = true
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(pic)
		var t := _label(str(e[1]), 17, Color(1, 1, 1), true)
		t.autowrap_mode = TextServer.AUTOWRAP_OFF
		t.clip_text = true
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(t)
		var d := _label(str(e[2]), 13, SOFT, true)
		d.autowrap_mode = TextServer.AUTOWRAP_OFF
		d.clip_text = true
		d.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(d)
		_map_cards[idx] = card

	# stakes, buy-in, go
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 28)
	col.add_child(bottom)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 8)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(left)
	_section(left, "Stakes (blinds)")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	left.add_child(row)
	_stake_buttons.clear()
	for i in range(GameOptions.STAKES.size()):
		var st: Dictionary = GameOptions.STAKES[i]
		var idx2: int = i
		var b := _card(row, Vector2(0, 60), func(): _pick_stakes(idx2))
		b.text = "%s\n%d / %d" % [st["name"], int(st["sb"]), int(st["bb"])]
		b.add_theme_font_size_override("font_size", 16)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_stake_buttons.append(b)
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 6)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(right)
	_buyin_label = _label("", 24, GOLD)
	_buyin_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	right.add_child(_buyin_label)
	_buyin_slider = HSlider.new()
	_buyin_slider.custom_minimum_size = Vector2(0, 28)
	_buyin_slider.value_changed.connect(func(_v: float): _refresh_buyin_text())
	right.add_child(_buyin_slider)
	_buyin_range = _label("", 14, SOFT)
	right.add_child(_buyin_range)
	_buyin_summary = _label("", 1, SOFT)
	_buyin_summary.visible = false
	right.add_child(_buyin_summary)
	_buyin_msg = _label("", 15, RED)
	right.add_child(_buyin_msg)
	_find_btn = _button("Find a game", 60)
	_find_btn.add_theme_font_size_override("font_size", 24)
	_primary(_find_btn)
	_find_btn.custom_minimum_size.x = 280
	_find_btn.size_flags_vertical = Control.SIZE_SHRINK_END
	_find_btn.pressed.connect(_on_find)
	bottom.add_child(_find_btn)


func _pick_size(n: int) -> void:
	_choice_seats = n
	for k in _size_cards.keys():
		(_size_cards[k] as Button).button_pressed = k == n


# ====================================================================== API used by the driver

func _show(page_name: String) -> void:
	visible = true
	_page = page_name
	for key in _pages.keys():
		(_pages[key] as Control).visible = key == page_name
	# game select and story mode are full-screen pages; everything else sits in the panel
	var full: bool = page_name == "play" or page_name == "story"
	_center.visible = not full
	_play_root.visible = page_name == "play"
	_story_root.visible = page_name == "story"
	_watermark.visible = not full
	if page_name == "play":
		_enter_buyin()
	if page_name == "settings" and _settings != null:
		_settings.refresh()
	if page_name == "stats":
		stats_requested.emit()        # fresh numbers every time
		_fill_stats()


## A plain message ("Connecting ..."), optionally with a "Try again" button.
func show_status(text: String, can_retry: bool = false) -> void:
	_show("status")
	_status_label.text = text
	_retry.visible = can_retry


func show_login(player_name: String = "", message: String = "") -> void:
	_show("login")
	_set_busy(false)
	if player_name != "":
		_name_edit.text = player_name
	_pass_edit.text = ""
	_login_msg.text = message
	if _name_edit.text == "":
		_name_edit.grab_focus()
	else:
		_pass_edit.grab_focus()


## The server said no: show why and let the player try again.
func show_login_error(message: String) -> void:
	_set_busy(false)
	_login_msg.text = message


## Right after logging in.
func show_welcome(profile: Dictionary, is_new: bool) -> void:
	_pass_edit.text = ""   # do not keep the password in the box
	var who: String = str(profile.get("name", ""))
	_hello.text = ("Welcome, %s!" % who) if is_new else ("Welcome back, %s" % who)
	set_message("")
	_welcome_is_new = is_new
	update_profile(profile)
	# A player with no character yet picks one before anything else.
	if str(profile.get("look", {}).get("body", "")) == "":
		_creating = true
		_wardrobe.open("create", profile)
		_show("wardrobe")
	else:
		_show("welcome")


## Back from a table (or anywhere): the hub.
func show_lobby() -> void:
	set_message("")
	_show("lobby")


func update_profile(profile: Dictionary) -> void:
	_profile = profile
	_wardrobe.set_profile(profile)
	if _creating and str(profile.get("look", {}).get("body", "")) != "":
		_creating = false          # character saved: carry on to the welcome page
		_show("welcome")
	elif _page == "wardrobe" and not _creating:
		pass
	var chips_text: String = "%s chips" % commas(int(profile.get("chips", 0)))
	_welcome_chips.text = chips_text
	_lobby_chips.text = chips_text
	_lobby_name.text = str(profile.get("name", ""))
	_level.text = "Level %d" % int(profile.get("level", 1))
	var needed: int = maxi(1, int(profile.get("xp_needed", 1)))
	var into: int = int(profile.get("xp_into", 0))
	_xp_bar.max_value = needed
	_xp_bar.value = into
	_xp_text.text = "%d / %d XP" % [into, needed]
	_stats.text = "Hands played %s   ·   won %s" % [
		commas(int(profile.get("hands_played", 0))), commas(int(profile.get("hands_won", 0)))]
	var available: bool = bool(profile.get("daily_available", false))
	for b in _daily_buttons:
		(b as Button).visible = available
		(b as Button).text = "Claim daily reward  +%s" % commas(int(profile.get("daily_amount", 0)))
	for n in _daily_notes:
		(n as Label).visible = not available
		(n as Label).text = "Daily reward claimed (day %d in a row). Come back tomorrow." % int(profile.get("streak", 0))
	if _page == "play":
		_enter_buyin()
	if _page == "story" and visible:
		show_story(str(_story_last_msg[0]), bool(_story_last_msg[1]))   # the server's word on progress


## {"online": int, "playing": int, "tables": int} from the server.
func set_lobby_info(info: Dictionary) -> void:
	var online: int = int(info.get("online", 0))
	_online.text = "%d player%s online   ·   %d at tables" % [
		online, "" if online == 1 else "s", int(info.get("playing", 0))]


## A line of feedback. Good news goes green on the welcome/lobby pages; bad
## news goes red on whichever page the player is looking at.
func set_message(text: String, good: bool = true) -> void:
	for m in _messages:
		(m as Label).text = text
		(m as Label).visible = text != ""
		(m as Label).add_theme_color_override("font_color", GREEN if good else RED)
	if not good and _page == "wardrobe":
		_wardrobe.show_error(text)
	if not good and _page == "status":
		_show(_return_page)   # a refused request: back to where you were
	_buyin_msg.text = "" if good else text
	if _friends_msg != null:
		_friends_msg.text = "" if good else text


func close() -> void:
	visible = false


# ====================================================================== game choice

func _pick_map(venue: int) -> void:
	_choice_venue = venue
	for k in _map_cards.keys():
		(_map_cards[k] as Button).button_pressed = k == venue


func _chips() -> int:
	return int(_profile.get("chips", 0))


func _enter_buyin() -> void:
	var map_name: String = "Any map"
	if _choice_venue >= 0:
		map_name = str(Venues.VENUES[_choice_venue]["name"])
	_buyin_summary.text = "%d-max   ·   %s   ·   wallet %s" % [_choice_seats, map_name, commas(_chips())]
	_play_title.text = "Create a private table" if _private else "Choose your game"
	_play_wallet.text = "%s chips" % commas(_chips())
	_pick_size(_choice_seats)
	_pick_map(_choice_venue)
	_buyin_msg.text = ""
	# Stakes you cannot afford are greyed out; fall back to the best one you can.
	var affordable := -1
	for i in range(GameOptions.STAKES.size()):
		var can: bool = _chips() >= int(GameOptions.STAKES[i]["min_buy"])
		(_stake_buttons[i] as Button).disabled = not can
		if can and (affordable == -1 or i <= _choice_stakes):
			affordable = i
	if affordable == -1:
		for b in _stake_buttons:
			(b as Button).button_pressed = false
		_buyin_label.text = "Not enough chips"
		_buyin_range.text = "The smallest table needs %s chips. Claim your daily reward in the lobby." % commas(
				int(GameOptions.STAKES[0]["min_buy"]))
		_buyin_slider.editable = false
		_find_btn.disabled = true
		return
	_find_btn.disabled = false
	_find_btn.text = "Create private table" if _private else "Find a game"
	_buyin_slider.editable = true
	_pick_stakes(affordable)


func _pick_stakes(index: int) -> void:
	_choice_stakes = index
	for i in range(_stake_buttons.size()):
		(_stake_buttons[i] as Button).button_pressed = (i == index)
	var s: Dictionary = GameOptions.STAKES[index]
	var lo: int = int(s["min_buy"])
	var hi: int = maxi(lo, mini(int(s["max_buy"]), _chips()))
	_buyin_slider.min_value = lo
	_buyin_slider.max_value = hi
	_buyin_slider.step = maxi(1, int(s["bb"]))
	_buyin_slider.value = clampi(int(int(s["max_buy"]) / 2.0), lo, hi)
	_buyin_range.text = "Buy-in for this table: %s to %s" % [commas(lo), commas(int(s["max_buy"]))]
	_refresh_buyin_text()


func _refresh_buyin_text() -> void:
	_buyin_label.text = "Bring %s chips" % commas(int(_buyin_slider.value))


func _on_find() -> void:
	var amount: int = int(_buyin_slider.value)
	_return_page = "play"
	if _private:
		show_status("Opening your private table ...")
		private_create_requested.emit(_choice_seats, _choice_venue, _choice_stakes, amount)
	else:
		show_status("Finding a table ...")
		find_game_requested.emit(_choice_seats, _choice_venue, _choice_stakes, amount)


# ====================================================================== helpers

func _submit(register: bool) -> void:
	if _page != "login" or _login_btn.disabled:
		return
	var player_name: String = _name_edit.text.strip_edges()
	var password: String = _pass_edit.text
	if player_name == "" or password == "":
		_login_msg.text = "Type a name and a password"
		return
	_login_msg.text = ""
	_set_busy(true)
	if register:
		register_submitted.emit(player_name, password, _remember.button_pressed)
	else:
		login_submitted.emit(player_name, password, _remember.button_pressed)


func _set_busy(busy: bool) -> void:
	_login_btn.disabled = busy
	_register_btn.disabled = busy


## 12345 -> "12,345"
static func commas(n: int) -> String:
	var digits: String = str(absi(n))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.right(3) + out
		digits = digits.left(digits.length() - 3)
	out = digits + out
	return ("-" + out) if n < 0 else out


# ====================================================================== story mode

func _build_story(root: Control) -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 48)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 28)
	root.add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	margin.add_child(col)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	col.add_child(head)
	var logo := TextureRect.new()
	logo.texture = _watermark.texture
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size = Vector2(72, 72)
	head.add_child(logo)
	var titles := VBoxContainer.new()
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.alignment = BoxContainer.ALIGNMENT_CENTER
	head.add_child(titles)
	var t := _label("Story mode", 34)
	t.autowrap_mode = TextServer.AUTOWRAP_OFF
	titles.add_child(t)
	titles.add_child(_label("Heads-up against the house. Beat each opponent to unlock the next. Story chips are for the match only: your real chips are never at risk.", 15, SOFT))
	var back := _button("Back", 44)
	back.custom_minimum_size.x = 110
	back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	back.pressed.connect(func(): _show("lobby"))
	head.add_child(back)
	_story_msg = _label("", 18, GREEN, true)
	_story_msg.visible = false
	col.add_child(_story_msg)
	_story_row = HBoxContainer.new()
	_story_row.add_theme_constant_override("separation", 14)
	_story_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_story_row)


## Opens the Story page, optionally with a line about the match just played.
func show_story(message: String = "", good: bool = true) -> void:
	_show("story")
	_story_msg.visible = message != ""
	_story_msg.text = message
	_story_msg.add_theme_color_override("font_color", GREEN if good else RED)
	for c in _story_row.get_children():
		c.queue_free()
	_story_last_msg = [message, good]
	var done: int = Story.beaten(_profile)
	for i in range(Story.LEVELS.size()):
		_story_card(i, done)


func _story_card(i: int, done: int) -> void:
	var lv: Dictionary = Story.LEVELS[i]
	var open: bool = i <= done
	var beaten_it: bool = i < done
	var boss: bool = i == Story.LEVELS.size() - 1
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.08, 0.94)
	sb.set_corner_radius_all(14)
	sb.set_content_margin_all(12)
	sb.border_color = (Color(0.9, 0.2, 0.2) if boss else GOLD) if open and not beaten_it else (GREEN if beaten_it else Color(1, 1, 1, 0.08))
	sb.set_border_width_all(2 if open else 1)
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 8
	card.add_theme_stylebox_override("panel", sb)
	_story_row.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)
	var level_text: String = "LEVEL %d  ·  %s" % [i + 1, str(PokerBot.LEVEL_NAMES[int(lv["difficulty"])]).to_upper()]
	if boss:
		level_text = "FINAL BOSS  ·  PROFESSIONAL"
	var lt := _label(level_text, 13, Color(1.0, 0.45, 0.4) if boss else GOLD, true)
	lt.autowrap_mode = TextServer.AUTOWRAP_OFF
	v.add_child(lt)
	# portrait, darkened behind a lock until it is unlocked
	var pic_box := Control.new()
	pic_box.custom_minimum_size = Vector2(0, 170)
	pic_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pic_box.clip_contents = true
	v.add_child(pic_box)
	var pic := TextureRect.new()
	var path := "res://assets/branding/story_%d.jpg" % i
	pic.texture = load(path) if ResourceLoader.exists(path) else null
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pic.modulate = Color(1, 1, 1) if open else Color(0.12, 0.12, 0.14)
	pic_box.add_child(pic)
	if not open:
		var lock := _label("LOCKED", 26, Color(1, 1, 1, 0.75), true)
		lock.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		lock.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		pic_box.add_child(lock)
	var name_l := _label(str(lv["name"]) if open else "???", 22, Color(1, 1, 1), true)
	name_l.autowrap_mode = TextServer.AUTOWRAP_OFF
	v.add_child(name_l)
	v.add_child(_label(str(lv["title"]) if open else "", 15, SOFT, true))
	var venue_name: String = str(Venues.VENUES[int(lv["venue"])]["name"])
	v.add_child(_label(venue_name, 14, GOLD, true))
	var hint: String = "Beat %s to find out who is waiting here." % str(Story.LEVELS[i - 1]["name"]) if i == done + 1 \
			else "Somebody is waiting here. Keep winning."
	var blurb := _label(str(lv["blurb"]) if open else hint, 13, SOFT, true)
	blurb.custom_minimum_size = Vector2(0, 54)
	v.add_child(blurb)
	var prize := _label(("Reward claimed: " if beaten_it else "Reward: ") + Story.reward_text(i, not open), 13,
			SOFT if beaten_it else GOLD, true)
	prize.custom_minimum_size = Vector2(0, 36)
	v.add_child(prize)
	var rec: Array = Story.record(_profile, i)
	if rec[0] + rec[1] > 0:
		v.add_child(_label("Won %d  ·  Lost %d" % [rec[0], rec[1]], 13, GREEN if rec[0] > 0 else SOFT, true))
	var b := _button("Rematch" if beaten_it else ("Play" if open else "Locked"), 44)
	b.disabled = not open
	if open and not beaten_it:
		_primary(b)
	var lvl: int = i
	b.pressed.connect(func(): story_requested.emit(lvl))
	v.add_child(b)
