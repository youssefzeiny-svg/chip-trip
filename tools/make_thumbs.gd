extends SceneTree
## Renders a picture of each venue for the game-select screen:
##   assets/branding/venue_0.jpg ... venue_3.jpg   (640 x 360)
##   godot --path . --resolution 1280x720 --script res://tools/make_thumbs.gd
const TableView = preload("res://scripts/client3d/table_view.gd")
var view
var frame := 0
var v := 0

func _initialize() -> void:
	view = TableView.new()
	root.add_child(view)

func _process(_d: float) -> bool:
	frame += 1
	if frame == 3:
		view.set_quality(2)
		for c in view.find_children("*", "CanvasLayer", true, false):
			(c as CanvasLayer).visible = false
		_go()
	if frame > 3 and frame % 120 == 0:
		var img: Image = root.get_texture().get_image()
		img.resize(640, int(640.0 * img.get_height() / img.get_width()), Image.INTERPOLATE_LANCZOS)
		img.save_jpg("res://assets/branding/venue_%d.jpg" % v, 0.88)
		print("saved venue ", v)
		v += 1
		if v >= 4:
			quit()
		else:
			_go()
	return false

func _go() -> void:
	view.set_venue(v)
	view._rig.set_process(false)
	var cam: Camera3D = view._rig.camera
	var eyes := [Vector3(2.5, 2.4, 6.2), Vector3(1.5, 2.2, 6.4), Vector3(0.0, 2.2, 6.6), Vector3(0.5, 2.3, 4.6)]
	var looks := [Vector3(-1.0, 1.0, -6.0), Vector3(-1.0, 1.0, -8.0), Vector3(0.0, 2.6, -12.0), Vector3(0.0, 0.2, -10.0)]
	cam.look_at_from_position(eyes[v], looks[v], Vector3.UP)
