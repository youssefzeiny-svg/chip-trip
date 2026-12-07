extends SceneTree
## Renders a head-and-shoulders portrait of each story-mode opponent for the
## Story screen:  assets/branding/story_0.jpg ... story_3.jpg  (400 x 400)
##   godot --path . --resolution 800x800 --script res://tools/make_story_portraits.gd
## Run it again after changing a character's look in scripts/shared/story.gd.
const Avatar = preload("res://scripts/client3d/avatar.gd")
const Story = preload("res://scripts/shared/story.gd")
## a backdrop colour per opponent, matching their venue's mood
const BACKS := [Color(0.85, 0.55, 0.35), Color(0.25, 0.12, 0.35), Color(0.10, 0.16, 0.30), Color(0.30, 0.06, 0.06)]

var frame := 0
var who := 0
var av
var env: Environment


func _initialize() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1, 1, 1)
	env.ambient_light_energy = 0.45
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	root.add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-25, 35, 0)
	key.light_energy = 1.3
	root.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-10, 160, 0)
	rim.light_energy = 0.8
	rim.light_color = Color(1.0, 0.85, 0.7)
	root.add_child(rim)
	var cam := Camera3D.new()
	cam.fov = 30
	root.add_child(cam)
	cam.look_at_from_position(Vector3(0.12, 1.62, 1.25), Vector3(0, 1.52, 0), Vector3.UP)
	_show(0)


func _show(i: int) -> void:
	if av != null:
		av.queue_free()
	var lv: Dictionary = Story.LEVELS[i]
	env.background_color = BACKS[i]
	av = Avatar.new()
	av.pose = "stand"
	root.add_child(av)
	av.set_look(lv["look"], lv["equipped"])


func _process(_d: float) -> bool:
	frame += 1
	if frame % 40 == 0:
		var img: Image = root.get_texture().get_image()
		img.resize(400, 400, Image.INTERPOLATE_LANCZOS)
		img.save_jpg("res://assets/branding/story_%d.jpg" % who, 0.9)
		print("saved story_%d" % who)
		who += 1
		if who >= Story.LEVELS.size():
			quit()
		else:
			_show(who)
	return false
