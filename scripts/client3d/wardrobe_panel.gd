extends HBoxContainer
## The character and wardrobe screen: a 3D preview on the left, choices on the
## right. Two modes:
##   "create"   - first login: pick guy or girl, colour, hair. One "Continue" button.
##   "wardrobe" - the same body choices plus the clothes shop, with tabs.
##
## It decides nothing: trying something on only changes the preview. Buying,
## wearing and saving the body are requests (signals); the server answers with
## a fresh profile, which arrives through set_profile().

signal look_chosen(look: Dictionary)
signal buy_requested(id: String, color: int)
signal equip_requested(slot: String, id: String, color: int)
signal closed

const Wardrobe = preload("res://scripts/shared/wardrobe.gd")
const AvatarPreview = preload("res://scripts/client3d/avatar_preview.gd")

const GOLD := Color(1.0, 0.84, 0.35)
const SOFT := Color(0.75, 0.8, 0.9)
const RED := Color(1.0, 0.45, 0.4)
const CAMERA_FOR := {"top": "body", "bottom": "body", "shoes": "feet", "glasses": "head", "hat": "head", "neck": "chest", "ring": "hand",
	"drink": "prop", "table": "prop"}

var mode := "wardrobe"

var _preview
var _profile: Dictionary = {}
var _look: Dictionary = Wardrobe.default_look()      # the body being edited (not saved until confirmed)
var _tab := "body"
var _picked := ""                                     # item being looked at in the current slot
var _picked_color := -1

var _title: Label
var _chips: Label
var _tabs: HFlowContainer
var _tab_buttons: Dictionary = {}
var _body_page: VBoxContainer
var _shop_page: VBoxContainer
var _item_list: VBoxContainer
var _swatches: HFlowContainer
var _detail: Label
var _action: Button
var _take_off: Button
var _message: Label
var _confirm: Button
var _back: Button
var _body_buttons: Dictionary = {}
var _skin_buttons: Array = []
var _hair_label: Label
var _hair_swatches: HFlowContainer
var _beard: Button


func _ready() -> void:
	add_theme_constant_override("separation", 24)
	_preview = AvatarPreview.new()
	add_child(_preview)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	col.custom_minimum_size = Vector2(470, 470)
	add_child(col)

	var head := HBoxContainer.new()
	col.add_child(head)
	_title = _label("", 22)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	_chips = _label("", 20, GOLD)
	head.add_child(_chips)

	_tabs = HFlowContainer.new()        # two rows: there are more tabs than fit in one
	_tabs.add_theme_constant_override("h_separation", 4)
	_tabs.add_theme_constant_override("v_separation", 4)
	col.add_child(_tabs)
	_add_tab("body", "Body")
	for slot in Wardrobe.SLOTS:
		_add_tab(slot, str(Wardrobe.SLOT_NAMES[slot]))

	_build_body_page(col)
	_build_shop_page(col)

	_message = _label("", 15, RED)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_message)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)

	_confirm = _button("Continue", 52)
	_confirm.add_theme_font_size_override("font_size", 20)
	_primary(_confirm)
	_confirm.pressed.connect(func(): look_chosen.emit(_look.duplicate()))
	col.add_child(_confirm)
	_back = _button("Back to the lobby", 40)
	_back.pressed.connect(func(): closed.emit())
	col.add_child(_back)
	_refresh()


# ====================================================================== builders

func _label(text: String, size_px: int, color: Color = Color(1, 1, 1)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	return l


func _button(text: String, height: int = 40) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, height)
	b.add_theme_font_size_override("font_size", 16)
	return b


func _primary(b: Button) -> void:
	for state in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = GOLD if state == "normal" else (GOLD.lightened(0.15) if state == "hover" else GOLD.darkened(0.15))
		sb.set_corner_radius_all(8)
		b.add_theme_stylebox_override(state, sb)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, Color(0.08, 0.07, 0.03))


## A round colour button.
func _swatch(color: Color, selected: bool, on_press: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(30, 30)
	for state in ["normal", "hover", "pressed", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = color
		sb.set_corner_radius_all(15)
		sb.border_color = Color(1, 1, 1) if selected else Color(0, 0, 0, 0.5)
		sb.set_border_width_all(3 if selected else 1)
		b.add_theme_stylebox_override(state, sb)
	b.pressed.connect(on_press)
	return b


func _add_tab(id: String, text: String) -> void:
	var b := _button(text, 36)
	b.toggle_mode = true
	b.add_theme_font_size_override("font_size", 14)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(func(): _open_tab(id))
	_tabs.add_child(b)
	_tab_buttons[id] = b


func _build_body_page(col: VBoxContainer) -> void:
	_body_page = VBoxContainer.new()
	_body_page.add_theme_constant_override("separation", 10)
	col.add_child(_body_page)

	var who := HBoxContainer.new()
	who.add_theme_constant_override("separation", 10)
	_body_page.add_child(who)
	for body in Wardrobe.BODIES:
		var id: String = body
		var b := _button(str(Wardrobe.BODY_NAMES[id]), 64)
		b.toggle_mode = true
		b.add_theme_font_size_override("font_size", 22)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func():
			_look["body"] = id
			_look["hair"] = 0
			_look["beard"] = 0
			_refresh())
		who.add_child(b)
		_body_buttons[id] = b

	_body_page.add_child(_label("Color", 15, SOFT))
	var skins := HBoxContainer.new()
	skins.add_theme_constant_override("separation", 8)
	_body_page.add_child(skins)
	for i in range(Wardrobe.SKIN_NAMES.size()):
		var idx: int = i
		var b := _button(str(Wardrobe.SKIN_NAMES[i]), 38)
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func():
			_look["skin"] = idx
			_refresh())
		skins.add_child(b)
		_skin_buttons.append(b)

	_body_page.add_child(_label("Hair", 15, SOFT))
	var hair := HBoxContainer.new()
	hair.add_theme_constant_override("separation", 8)
	_body_page.add_child(hair)
	var prev := _button("<", 38)
	prev.custom_minimum_size.x = 48
	prev.pressed.connect(func(): _step_hair(-1))
	hair.add_child(prev)
	_hair_label = _label("", 17)
	_hair_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hair_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hair.add_child(_hair_label)
	var next := _button(">", 38)
	next.custom_minimum_size.x = 48
	next.pressed.connect(func(): _step_hair(1))
	hair.add_child(next)
	_beard = _button("Beard", 38)
	_beard.toggle_mode = true
	_beard.custom_minimum_size.x = 90
	_beard.pressed.connect(func():
		_look["beard"] = 1 if _beard.button_pressed else 0
		_refresh())
	hair.add_child(_beard)

	_hair_swatches = HFlowContainer.new()
	_hair_swatches.add_theme_constant_override("h_separation", 8)
	_body_page.add_child(_hair_swatches)


func _build_shop_page(col: VBoxContainer) -> void:
	_shop_page = VBoxContainer.new()
	_shop_page.add_theme_constant_override("separation", 8)
	col.add_child(_shop_page)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 280)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_shop_page.add_child(scroll)
	_item_list = VBoxContainer.new()
	_item_list.add_theme_constant_override("separation", 6)
	_item_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_item_list)
	_swatches = HFlowContainer.new()
	_swatches.add_theme_constant_override("h_separation", 8)
	_swatches.add_theme_constant_override("v_separation", 8)
	_shop_page.add_child(_swatches)
	_detail = _label("", 15, SOFT)
	_shop_page.add_child(_detail)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_shop_page.add_child(row)
	_action = _button("", 48)
	_action.add_theme_font_size_override("font_size", 18)
	_action.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_primary(_action)
	_action.pressed.connect(_on_action)
	row.add_child(_action)
	_take_off = _button("Take off", 48)
	_take_off.custom_minimum_size.x = 120
	_take_off.pressed.connect(func():
		_message.text = ""
		equip_requested.emit(_tab, "", 0))
	row.add_child(_take_off)


# ====================================================================== API

## Open the screen. "create" for a first-time player, "wardrobe" from the lobby.
func open(p_mode: String, profile: Dictionary) -> void:
	mode = p_mode
	_profile = profile
	_look = Wardrobe.clean_look(profile.get("look", {}))
	if _look["body"] == "":
		_look["body"] = "m"
	_message.text = ""
	_open_tab("body")


## Fresh numbers from the server (after buying, wearing, or anything else).
func set_profile(profile: Dictionary) -> void:
	_profile = profile
	if is_node_ready():
		_refresh()


func show_error(text: String) -> void:
	_message.text = text


# ====================================================================== logic

func _owned() -> Array:
	return _profile.get("unlocked", [])


func _worn() -> Dictionary:
	return _profile.get("equipped", {})


func _open_tab(id: String) -> void:
	_tab = id
	_picked = ""
	_picked_color = -1
	_message.text = ""
	if id != "body" and _worn().has(id):
		_picked = str(_worn()[id]["id"])
		_picked_color = int(_worn()[id]["color"])
	_preview.frame(str(CAMERA_FOR.get(id, "body")))
	_refresh()


func _step_hair(by: int) -> void:
	var count: int = Wardrobe.HAIR[_look["body"]].size()
	_look["hair"] = posmod(int(_look["hair"]) + by, count)
	_refresh()


## What the preview should wear: the real outfit, with the picked item tried on.
func _preview_outfit() -> Dictionary:
	var outfit: Dictionary = _worn().duplicate(true)
	if _tab != "body" and _picked != "":
		outfit[_tab] = {"id": _picked, "color": _picked_color}
	return outfit


func _refresh() -> void:
	if _title == null:
		return
	if not Wardrobe.BODIES.has(str(_look["body"])):
		_look["body"] = "m"     # nothing chosen yet: start the preview on the guy
	var creating: bool = mode == "create"
	_title.text = "Choose your character" if creating else "Wardrobe"
	_chips.text = "" if creating else "%s chips" % _commas(int(_profile.get("chips", 0)))
	_tabs.visible = not creating
	_back.visible = not creating
	_body_page.visible = _tab == "body"
	_shop_page.visible = _tab != "body"
	_confirm.visible = _tab == "body"
	_confirm.text = "Continue" if creating else "Save"
	for id in _tab_buttons.keys():
		(_tab_buttons[id] as Button).button_pressed = id == _tab

	# body page
	for id in _body_buttons.keys():
		(_body_buttons[id] as Button).button_pressed = id == _look["body"]
	for i in range(_skin_buttons.size()):
		(_skin_buttons[i] as Button).button_pressed = i == int(_look["skin"])
	var styles: Array = Wardrobe.HAIR[_look["body"]]
	_hair_label.text = str(styles[clampi(int(_look["hair"]), 0, styles.size() - 1)]["name"])
	_beard.visible = _look["body"] == "m"
	_beard.button_pressed = int(_look["beard"]) == 1
	for c in _hair_swatches.get_children():
		c.queue_free()
	for i in range(Wardrobe.HAIR_COLORS.size()):
		var idx: int = i
		var pick_hair := func():
			_look["hair_color"] = idx
			_refresh()
		_hair_swatches.add_child(_swatch(Wardrobe.HAIR_COLORS[i], i == int(_look["hair_color"]), pick_hair))

	if _tab != "body":
		_refresh_shop()
	_preview.show_look(_look, _preview_outfit())


func _refresh_shop() -> void:
	var level: int = int(_profile.get("level", 1))
	var chips: int = int(_profile.get("chips", 0))
	var worn_id: String = str(_worn()[_tab]["id"]) if _worn().has(_tab) else ""
	for c in _item_list.get_children():
		c.queue_free()
	for it in Wardrobe.items_in(_tab):
		var id: String = it["id"]
		var state: String = "%s chips" % _commas(int(it["price"]))
		if _owned().has(id):
			state = (_words()["on"] if id == worn_id else "Owned")
		elif it.has("exclusive"):
			state = "Story reward"
		elif level < int(it["level"]):
			state = "Level %d" % int(it["level"])
		var b := _button("", 44)
		b.toggle_mode = true
		b.button_pressed = id == _picked
		b.pressed.connect(func(): _pick(id))
		_item_list.add_child(b)
		# name left, rarity middle, price or state right
		var row := HBoxContainer.new()
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 12)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(row)
		var name_l := _label(str(it["name"]), 17)
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_l)
		var rarity: int = int(it["rarity"])
		var rare_l := _label(str(Wardrobe.RARITY_NAMES[rarity]), 14, Wardrobe.RARITY_COLORS[rarity])
		rare_l.custom_minimum_size.x = 96
		row.add_child(rare_l)
		var state_l := _label(state, 15, GOLD if state.ends_with("chips") else SOFT)
		state_l.custom_minimum_size.x = 104
		state_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(state_l)

	for c in _swatches.get_children():
		c.queue_free()
	var it: Dictionary = Wardrobe.item(_picked)
	_take_off.visible = worn_id != ""
	_take_off.text = _words()["off"]
	if it.is_empty():
		_detail.text = "Pick something to try it on."
		_action.visible = false
		return
	if bool(it.get("colors", false)):
		var current: int = Wardrobe.color_index(it, _picked_color)
		for i in range(Wardrobe.PALETTE.size()):
			var idx: int = i
			var pick_color := func():
				_picked_color = idx
				_refresh()
			_swatches.add_child(_swatch(Wardrobe.PALETTE[i], i == current, pick_color))
	_action.visible = true
	_action.disabled = false
	var owned: bool = _owned().has(_picked)
	if owned:
		var same: bool = _picked == worn_id and Wardrobe.color_index(it, _picked_color) == int(_worn()[_tab]["color"])
		_action.text = _words()["on"] if same else _words()["use"]
		_action.disabled = same
		_detail.text = ("Story mode reward. " if it.has("exclusive") else "You own this.") + ("  Pick any colour." if bool(it.get("colors", false)) else "")
	elif it.has("exclusive"):
		_action.text = "Not for sale"
		_action.disabled = true
		_detail.text = "Exclusive. %s to earn it." % str(it["exclusive"])
	elif level < int(it["level"]):
		_action.text = "Unlocks at level %d" % int(it["level"])
		_action.disabled = true
		_detail.text = "You are level %d. Play hands to level up." % level
	elif chips < int(it["price"]):
		_action.text = "Not enough chips"
		_action.disabled = true
		_detail.text = "It costs %s and you have %s." % [_commas(int(it["price"])), _commas(chips)]
	else:
		_action.text = "Buy for %s chips" % _commas(int(it["price"]))
		_detail.text = _words()["buy"] + ("  You can change its colour later for free." if bool(it.get("colors", false)) else "")


## Clothes are worn; drinks and table items sit on the table in front of you.
func _words() -> Dictionary:
	if Wardrobe.TABLE_SLOTS.has(_tab):
		return {"on": "On your table", "use": "Put on the table", "off": "Remove",
			"buy": "Buying puts it on the table in front of you."}
	return {"on": "Wearing", "use": "Wear", "off": "Take off", "buy": "Buying puts it straight on."}


func _pick(id: String) -> void:
	_message.text = ""
	if id != _picked:
		_picked = id
		_picked_color = -1
		if _worn().has(_tab) and str(_worn()[_tab]["id"]) == id:
			_picked_color = int(_worn()[_tab]["color"])
	_refresh()


func _on_action() -> void:
	var it: Dictionary = Wardrobe.item(_picked)
	if it.is_empty():
		return
	_message.text = ""
	var color: int = Wardrobe.color_index(it, _picked_color)
	if _owned().has(_picked):
		equip_requested.emit(_tab, _picked, color)
	else:
		buy_requested.emit(_picked, color)


static func _commas(n: int) -> String:
	var digits: String = str(absi(n))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.right(3) + out
		digits = digits.left(digits.length() - 3)
	out = digits + out
	return ("-" + out) if n < 0 else out
