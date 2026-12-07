extends RefCounted
## What a player can look like: body, skin, hair, and the clothes shop.
## Shared by the server (prices, level locks, what is allowed) and the client
## (what to draw, what to list in the shop). Add an item here and it appears
## in the shop and can be bought, saved and worn; no other file needs to know.
##
## A player's saved look:
##   look     = {"body": "m" | "f" | "" (not chosen yet), "skin": 0..1, "hair": int,
##               "hair_color": int, "beard": 0 | 1}
##   unlocked = [item ids the player owns]
##   equipped = {slot: {"id": item id, "color": index into PALETTE}}
## Nothing equipped in a slot = bare. Everyone starts in their underwear.

const BODIES := ["m", "f"]
const BODY_NAMES := {"m": "Guy", "f": "Girl"}
const SKIN_NAMES := ["Black", "White"]   # underwear colour (the two body textures differ only there)

## Hairstyles per body. "" = bald. Files live in res://assets/characters/hair/.
const HAIR := {
	"m": [
		{"name": "Buzzed", "file": "Hair_Buzzed"},
		{"name": "Parted", "file": "Hair_SimpleParted"},
		{"name": "Long", "file": "Hair_Long"},
		{"name": "Bald", "file": ""},
	],
	"f": [
		{"name": "Long", "file": "Hair_Long"},
		{"name": "Buns", "file": "Hair_Buns"},
		{"name": "Parted", "file": "Hair_SimpleParted"},
		{"name": "Buzzed", "file": "Hair_BuzzedFemale"},
		{"name": "Bald", "file": ""},
	],
}

## Hair (and eyebrow, beard) colours. Saved as an index: only add to the end.
const HAIR_COLORS := [
	Color(0.10, 0.08, 0.07), Color(0.28, 0.17, 0.10), Color(0.50, 0.32, 0.18), Color(0.85, 0.68, 0.38),
	Color(0.62, 0.22, 0.12), Color(0.70, 0.70, 0.72), Color(0.95, 0.95, 0.95), Color(0.90, 0.35, 0.60),
	Color(0.25, 0.45, 0.85),
]
const HAIR_COLOR_NAMES := ["Black", "Dark brown", "Brown", "Blonde", "Red", "Grey", "White", "Pink", "Blue"]

const SLOTS := ["top", "bottom", "shoes", "glasses", "hat", "neck", "ring", "drink", "table"]
const SLOT_NAMES := {"top": "Tops", "bottom": "Bottoms", "shoes": "Shoes", "glasses": "Glasses", "hat": "Hats",
	"neck": "Chains", "ring": "Rings", "drink": "Drinks", "table": "Table"}
## Slots that are not worn: they sit on the table in front of the player
## (drawn by table_props.gd, not avatar.gd).
const TABLE_SLOTS := ["drink", "table"]

const RARITY_NAMES := ["Common", "Rare", "Epic", "Legendary"]
const RARITY_COLORS := [Color(0.80, 0.84, 0.90), Color(0.35, 0.65, 1.0), Color(0.75, 0.45, 1.0), Color(1.0, 0.78, 0.25)]

## Colours a colourable item can be bought in. Saved as an index, so keep the
## order and only ever add to the end.
const PALETTE := [
	Color(0.93, 0.93, 0.90), Color(0.09, 0.09, 0.11), Color(0.45, 0.47, 0.50), Color(0.78, 0.13, 0.16),
	Color(0.95, 0.48, 0.12), Color(0.96, 0.80, 0.20), Color(0.16, 0.58, 0.30), Color(0.10, 0.60, 0.62),
	Color(0.16, 0.42, 0.85), Color(0.10, 0.16, 0.38), Color(0.48, 0.24, 0.72), Color(0.95, 0.50, 0.70),
	Color(0.42, 0.27, 0.16), Color(0.80, 0.70, 0.52),
]
const PALETTE_NAMES := ["White", "Black", "Grey", "Red", "Orange", "Yellow", "Green", "Teal",
	"Blue", "Navy", "Purple", "Pink", "Brown", "Tan"]

## The shop. price in chips, level = lowest level that may buy it,
## rarity 0..3, colors = true if the buyer picks a colour (else "color" is fixed).
## The remaining keys tell avatar.gd how to draw it.
## "exclusive" items cannot be bought: they are Story mode rewards (story.gd),
## and the text says how to earn one.
const ITEMS := [
	# --- tops
	{"id": "tee", "name": "Plain Tee", "slot": "top", "price": 300, "level": 1, "rarity": 0, "colors": true, "color": 0, "sleeve": "short"},
	{"id": "tank", "name": "Tank Top", "slot": "top", "price": 250, "level": 1, "rarity": 0, "colors": true, "color": 1, "sleeve": "none"},
	{"id": "longsleeve", "name": "Long Sleeve", "slot": "top", "price": 600, "level": 2, "rarity": 0, "colors": true, "color": 9, "sleeve": "long"},
	# --- bottoms
	{"id": "pants", "name": "Pants", "slot": "bottom", "price": 400, "level": 1, "rarity": 0, "colors": true, "color": 13, "leg": "long"},
	{"id": "jeans", "name": "Jeans", "slot": "bottom", "price": 500, "level": 1, "rarity": 0, "colors": false, "color": 8, "leg": "long", "denim": true},
	{"id": "black_jeans", "name": "Black Jeans", "slot": "bottom", "price": 900, "level": 3, "rarity": 1, "colors": false, "color": 1, "leg": "long", "denim": true},
	{"id": "shorts", "name": "Shorts", "slot": "bottom", "price": 300, "level": 1, "rarity": 0, "colors": true, "color": 2, "leg": "short"},
	# --- shoes
	{"id": "sneakers", "name": "Sneakers", "slot": "shoes", "price": 350, "level": 1, "rarity": 0, "colors": true, "color": 0},
	{"id": "dress_shoes", "name": "Dress Shoes", "slot": "shoes", "price": 1200, "level": 3, "rarity": 1, "colors": false, "color": 1, "shiny": true},
	# --- glasses
	{"id": "glasses", "name": "Glasses", "slot": "glasses", "price": 400, "level": 1, "rarity": 0, "colors": false, "color": 1, "lens": "clear"},
	{"id": "shades", "name": "Sunglasses", "slot": "glasses", "price": 900, "level": 2, "rarity": 1, "colors": false, "color": 1, "lens": "dark"},
	{"id": "aviators", "name": "Gold Aviators", "slot": "glasses", "price": 3000, "level": 5, "rarity": 2, "colors": false, "color": 5, "lens": "dark", "metal": true},
	# --- hats
	{"id": "cap", "name": "Baseball Cap", "slot": "hat", "price": 450, "level": 1, "rarity": 0, "colors": true, "color": 3, "shape": "cap"},
	{"id": "backcap", "name": "Backwards Cap", "slot": "hat", "price": 500, "level": 1, "rarity": 0, "colors": true, "color": 8, "shape": "backcap"},
	{"id": "beanie", "name": "Beanie", "slot": "hat", "price": 400, "level": 1, "rarity": 0, "colors": true, "color": 2, "shape": "beanie"},
	{"id": "bucket", "name": "Bucket Hat", "slot": "hat", "price": 700, "level": 2, "rarity": 0, "colors": true, "color": 13, "shape": "bucket"},
	{"id": "visor", "name": "Dealer Visor", "slot": "hat", "price": 800, "level": 2, "rarity": 0, "colors": false, "color": 6, "shape": "visor"},
	{"id": "beret", "name": "Beret", "slot": "hat", "price": 900, "level": 2, "rarity": 1, "colors": true, "color": 3, "shape": "beret"},
	{"id": "fedora", "name": "Fedora", "slot": "hat", "price": 1800, "level": 4, "rarity": 1, "colors": false, "color": 1, "shape": "fedora"},
	{"id": "bowler", "name": "Bowler Hat", "slot": "hat", "price": 2200, "level": 4, "rarity": 1, "colors": false, "color": 1, "shape": "bowler"},
	{"id": "cowboy", "name": "Cowboy Hat", "slot": "hat", "price": 3500, "level": 6, "rarity": 2, "colors": false, "color": 12, "shape": "cowboy"},
	{"id": "tophat", "name": "Top Hat", "slot": "hat", "price": 4000, "level": 6, "rarity": 2, "colors": false, "color": 1, "shape": "tophat"},
	{"id": "white_cowboy", "name": "White Stetson", "slot": "hat", "price": 6000, "level": 8, "rarity": 2, "colors": false, "color": 0, "shape": "cowboy"},
	{"id": "crown", "name": "Gold Crown", "slot": "hat", "price": 30000, "level": 12, "rarity": 3, "colors": false, "color": 5, "shape": "crown"},
	# --- chains
	{"id": "dre_chain", "name": "Big Dre's Chain", "slot": "neck", "price": 0, "level": 1, "rarity": 3, "colors": false,
		"exclusive": "Beat Big Dre in Story mode"},
	# --- rings
	{"id": "silver_ring", "name": "Silver Ring", "slot": "ring", "price": 1000, "level": 2, "rarity": 1, "colors": false, "metal_color": Color(0.82, 0.84, 0.88)},
	{"id": "gold_ring", "name": "Gold Ring", "slot": "ring", "price": 5000, "level": 5, "rarity": 2, "colors": false, "metal_color": Color(1.0, 0.78, 0.25)},
	{"id": "diamond_ring", "name": "Diamond Ring", "slot": "ring", "price": 20000, "level": 10, "rarity": 3, "colors": false, "metal_color": Color(0.85, 0.95, 1.0), "gem": true},
	# --- drinks (on the table in front of you; "prop" is the shape table_props.gd draws)
	{"id": "coffee", "name": "Coffee", "slot": "drink", "price": 200, "level": 1, "rarity": 0, "colors": false, "prop": "coffee"},
	{"id": "beer", "name": "Beer", "slot": "drink", "price": 300, "level": 1, "rarity": 0, "colors": false, "prop": "beer"},
	{"id": "whiskey", "name": "Whiskey on the Rocks", "slot": "drink", "price": 900, "level": 2, "rarity": 1, "colors": false, "prop": "whiskey"},
	{"id": "martini", "name": "Martini", "slot": "drink", "price": 1500, "level": 3, "rarity": 1, "colors": false, "prop": "martini"},
	{"id": "champagne", "name": "Champagne", "slot": "drink", "price": 4000, "level": 5, "rarity": 2, "colors": false, "prop": "champagne"},
	{"id": "boss_vodka", "name": "Viktor's Vodka", "slot": "drink", "price": 0, "level": 1, "rarity": 3, "colors": false, "prop": "vodka",
		"exclusive": "Beat Viktor Morozov in Story mode"},
	# --- table items
	{"id": "dice", "name": "Lucky Dice", "slot": "table", "price": 600, "level": 1, "rarity": 0, "colors": false, "prop": "dice"},
	{"id": "cigar", "name": "Cigar & Ashtray", "slot": "table", "price": 1200, "level": 2, "rarity": 1, "colors": false, "prop": "cigar"},
	{"id": "lighter", "name": "Gold Lighter", "slot": "table", "price": 2500, "level": 4, "rarity": 1, "colors": false, "prop": "lighter"},
	{"id": "revolver", "name": "Revolver", "slot": "table", "price": 5000, "level": 6, "rarity": 2, "colors": false, "prop": "revolver"},
	{"id": "cash", "name": "Stack of Cash", "slot": "table", "price": 8000, "level": 7, "rarity": 2, "colors": false, "prop": "cash"},
	{"id": "gold_bar", "name": "Gold Bar", "slot": "table", "price": 25000, "level": 10, "rarity": 3, "colors": false, "prop": "gold_bar"},
	{"id": "boss_keys", "name": "The Boss's Car Keys", "slot": "table", "price": 0, "level": 1, "rarity": 3, "colors": false, "prop": "car_keys",
		"exclusive": "Beat Viktor Morozov in Story mode"},
]


## The item with this id, or {} if there is none.
static func item(id: String) -> Dictionary:
	for it in ITEMS:
		if it["id"] == id:
			return it
	return {}


static func items_in(slot: String) -> Array:
	var out: Array = []
	for it in ITEMS:
		if it["slot"] == slot:
			out.append(it)
	return out


static func default_look() -> Dictionary:
	return {"body": "", "skin": 0, "hair": 0, "hair_color": 1, "beard": 0}


## Whatever arrives (from a save file or from a client), return a look that is
## safe to store and draw. Unknown values fall back to defaults.
static func clean_look(raw: Variant) -> Dictionary:
	var out: Dictionary = default_look()
	if typeof(raw) != TYPE_DICTIONARY:
		return out
	var body: String = str(raw.get("body", ""))
	if not BODIES.has(body):
		return out
	out["body"] = body
	out["skin"] = clampi(int(raw.get("skin", 0)), 0, SKIN_NAMES.size() - 1)
	var styles: Array = HAIR[body]
	out["hair"] = clampi(int(raw.get("hair", 0)), 0, styles.size() - 1)
	out["hair_color"] = clampi(int(raw.get("hair_color", 1)), 0, HAIR_COLORS.size() - 1)
	out["beard"] = 1 if (body == "m" and int(raw.get("beard", 0)) == 1) else 0
	return out


## Same idea for the equipped set: drop unknown slots and items, and items
## sitting in the wrong slot. `owned` (if given) also drops what is not owned.
static func clean_equipped(raw: Variant, owned: Variant = null) -> Dictionary:
	var out: Dictionary = {}
	if typeof(raw) != TYPE_DICTIONARY:
		return out
	for slot in SLOTS:
		var e: Variant = raw.get(slot, null)
		if typeof(e) != TYPE_DICTIONARY:
			continue
		var id: String = str(e.get("id", ""))
		var it: Dictionary = item(id)
		if it.is_empty() or it["slot"] != slot:
			continue
		if typeof(owned) == TYPE_ARRAY and not owned.has(id):
			continue
		out[slot] = {"id": id, "color": color_index(it, int(e.get("color", -1)))}
	return out


## The palette index this item will really be drawn in.
static func color_index(it: Dictionary, wanted: int) -> int:
	if bool(it.get("colors", false)) and wanted >= 0 and wanted < PALETTE.size():
		return wanted
	return int(it.get("color", 0))
