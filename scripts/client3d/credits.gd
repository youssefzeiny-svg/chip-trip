extends RefCounted
## Everyone whose work is in Chip Trip, shown on the menu's Credits page.
## Keep this in step with assets/LICENSES.txt when assets are added or removed.
## Each section: [heading, licence line, [[what, who], ...]].

const SECTIONS := [
	["Casino music", "Creative Commons: By Attribution 4.0 License  (creativecommons.org/licenses/by/4.0)", [
		["\"Backbay Lounge\"", "Kevin MacLeod (incompetech.com)"],
		["\"Smooth Lovin\"", "Kevin MacLeod (incompetech.com)"],
		["\"Lobby Time\"", "Kevin MacLeod (incompetech.com)"],
	]],
	["Music", "Pixabay Content License  (pixabay.com)", [
		["\"Afro House\"", "ArtIssizm"],
		["\"Chilling is believing (afropop instrumental)\"", "JoshuaHudesMusic"],
		["\"Modern Deep House\"", "ArtIssizm"],
		["\"Classic Deep House\"", "-SunSet-"],
		["\"Industrial Metal\"", "331music"],
		["\"Grunge Music\"", "331music"],
		["\"190501 - Dark / Industrial / Ambient\"", "WELC0MEИ0"],
	]],
	["Ambient sound", "Pixabay Content License  (pixabay.com)", [
		["Busy restaurant, sea and seagulls, harbour, rooftop night, busy bar, city side street",
				"freesound community, jadeallencook, DOBCommunications, JonathanSlatterMusic"],
	]],
	["Sound effects", "CC0  (kenney.nl)", [
		["Casino Audio, UI Audio", "Kenney"],
	]],
	["Paintings", "The Metropolitan Museum of Art, Open Access (public domain)", [
		["The Card Players", "Paul Cézanne"],
		["The Fortune-Teller", "Georges de La Tour"],
		["The Musicians", "Caravaggio"],
		["Study of a Young Woman", "Johannes Vermeer"],
		["The Boulevard Montmartre on a Winter Morning", "Camille Pissarro"],
		["Wheat Field with Cypresses", "Vincent van Gogh"],
		["Circus Sideshow", "Georges Seurat"],
		["The Dance Class", "Edgar Degas"],
		["Palm Tree, Nassau / Sloop, Nassau / The Gulf Stream", "Winslow Homer"],
		["Divan Japonais / Moulin Rouge: La Goulue / Jane Avril / Ambassadeurs: Aristide Bruant", "Henri de Toulouse-Lautrec"],
	]],
	["Furniture and props", "CC0  (polyhaven.com)", [
		["Arm Chair 01, Sofa 01, Sofa 02, Chandelier 01, Chandelier 03", "Kirill Sannikov"],
		["Ottoman 01", "Caspian Fortune"],
		["Bar Chair Round 01", "Dairon Sanchez"],
		["Barrel Stove", "MP"],
		["Brass Vase 01, Marble Bust 01, Potted Plant 01, Potted Plant 02", "Rico Cilliers"],
		["Fancy Picture Frame 01 and 02", "Rob Tuytel, Rico Cilliers"],
		["Wine Bottles 01", "Rico Cilliers, Jurita Burger"],
		["Caged Hanging Light, Gallinera Chair, Gallinera Table, Industrial Wall Sconce, Round Wooden Table 01", "Ulan Cabanilla"],
		["Dining Chair 02, Hanging Picture Frame 01, Modern Ceiling Lamp 01, Ornate Mirror 01, Planter Box 01, Potted Plant 04, Utility Box 01, Wooden Barrels 01, Wooden Crate 01, Wooden Lantern 01", "James Ray Cock"],
		["Vintage Grandfather Clock 01", "Yann Kervran, James Ray Cock"],
		["Exterior Aircon Unit", "Monsta3D"],
		["Fire Hydrant", "Gonçalo Felício"],
		["Industrial Wall Lamp, Mid Century Lounge Chair", "Kuutti Siitonen"],
		["Lifebuoy", "Hank Kaamura"],
		["Metal Trash Can", "GurJas Studios"],
		["Modern Coffee Table 01", "Amin"],
		["Plastic Crate 01", "PierreB3D"],
		["Security Light", "Maximilian Schuster"],
		["Street Lamp 01", "Josh Dean"],
	]],
	["Textures", "CC0  (polyhaven.com)", [
		["Asphalt 02, Brown Planks 05, Concrete Floor 02, Fabric Pattern 07, Grey Plaster, Leather Red 02, Marble 01", "Rob Tuytel"],
		["Black Walnut Veneer 01", "Jenelle van Heerden"],
		["Cobblestone Pavement", "Charlotte Baglioni"],
		["Dark Wooden Planks, Painted Brick", "Amal Kumar"],
		["Dirty Carpet", "Rohit Seervi"],
	]],
	["Skies and lighting (HDRIs)", "CC0  (polyhaven.com)", [
		["Rooftop Night, Shanghai Bund", "Greg Zaal"],
		["Small Harbour Sunset, Warm Restaurant Night", "Greg Zaal, Jarod Guest"],
	]],
	["Characters and animations", "CC0  (quaternius.com)", [
		["Universal Base Characters, Universal Animation Library", "Quaternius"],
	]],
	["Motion-captured animations", "Mixamo  (mixamo.com), free for use in games", [
		["Sitting, standing and celebration animations", "Adobe Mixamo"],
	]],
	["Engine", "MIT License  (godotengine.org/license)", [
		["Godot Engine", "Juan Linietsky, Ariel Manzur and contributors"],
	]],
]


## The whole page as BBCode for a RichTextLabel.
static func bbcode(gold: Color, soft: Color) -> String:
	var g := gold.to_html(false)
	var s := soft.to_html(false)
	var out := "[center][font_size=15][color=#%s]Chip Trip is made with the work of these artists. Thank you![/color][/font_size][/center]\n" % s
	for sec in SECTIONS:
		out += "\n[font_size=19][color=#%s]%s[/color][/font_size]\n" % [g, sec[0]]
		out += "[font_size=12][color=#%s]%s[/color][/font_size]\n" % [s, sec[1]]
		for row in sec[2]:
			out += "[font_size=15]%s  [color=#%s]by %s[/color][/font_size]\n" % [row[0], s, row[1]]
	out += "\n[font_size=12][color=#%s]%s[/color][/font_size]\n" % [s, Engine.get_license_text().strip_edges()]
	return out
