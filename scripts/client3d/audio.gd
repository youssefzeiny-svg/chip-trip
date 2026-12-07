extends Node
## All the game's sound, for the 3D client (online and demo; the server makes
## no sound).
##
## - Music: a playlist per venue, tracks crossfade into each other and the
##   list repeats. Quieter music while you are in the menus.
## - Ambience: looping background beds per venue (crowd, sea, traffic ...),
##   plus random one-off accents (chips clacking at other tables).
## - Effects: cards, chips, turn alert, button clicks.
## - Three volume sliders (music, ambience, effects), saved between sessions.
##
## Use it from anywhere with the static helpers:
##   Audio.sfx("deal")          Audio.set_venue(2)          Audio.set_menu(true)
## Files live in res://assets/audio/ (see assets/LICENSES.txt for sources).

## A volume or mute change (the online game saves these with the account).
signal settings_changed

const DIR := "res://assets/audio/"
const SETTINGS := "user://settings.cfg"
const CROSSFADE := 3.0

## Venue index (same order as venues.gd) -> music files and ambience beds.
## Ambience entries: [file, volume in dB].
const VENUES := [
	{   # The Vault: classy lounge jazz; no crowd recording, just chips at other tables
		"music": ["vault_1", "vault_2", "vault_3"],
		"ambience": [],
		"accents": ["chips-handle", "chips-collide", "chips-stack", "card-slide"],
	},
	{   # Skyline Terrace: deep / minimal house, city hum and a bar
		"music": ["skyline_1", "skyline_2"],
		"ambience": [["rooftop", -6.0], ["bar", -13.0]],
		"accents": [],
	},
	{   # Neon Alley: dark, grungy, metallic
		"music": ["alley_1", "alley_2", "alley_3"],
		"ambience": [["street", -5.0]],
		"accents": [],
	},
	{   # Sunset Cove: afro house, restaurant chatter, sea and gulls
		"music": ["marina_1", "marina_2"],
		"ambience": [["restaurant", -11.0], ["sea", -7.0], ["harbour", -14.0]],
		"accents": [],
	},
]
const MENU_MUSIC := ["skyline_2", "marina_1"]

## Effect name -> file stems (one is picked at random each time).
const SFX := {
	"deal": ["card-slide-1", "card-slide-2", "card-slide-3", "card-slide-4", "card-slide-5", "card-slide-6"],
	"flip": ["card-place-1", "card-place-2", "card-place-3", "card-place-4"],
	"muck": ["card-shove-1", "card-shove-2", "card-shove-3", "card-shove-4"],
	"shuffle": ["card-shuffle"],
	"bet": ["chips-handle-1", "chips-handle-2", "chips-handle-3", "chip-lay-1", "chip-lay-2", "chip-lay-3"],
	"pot": ["chips-stack-1", "chips-stack-2", "chips-stack-3", "chips-stack-4"],
	"win": ["chips-collide-1", "chips-collide-2", "chips-collide-3", "chips-collide-4"],
	"allin": ["chips-stack-5", "chips-stack-6"],
	"check": ["ui_click3", "ui_click4"],
	"turn": ["ui_switch2"],
	"click": ["ui_click1", "ui_click2"],
	"hover": ["ui_rollover2"],
}
const SFX_DB := {"deal": -6.0, "flip": -4.0, "muck": -6.0, "shuffle": -4.0, "bet": -2.0, "pot": -3.0,
	"win": 0.0, "allin": 0.0, "check": -8.0, "turn": -4.0, "click": -10.0, "hover": -20.0}

static var instance = null

var music_volume := 0.7
var ambience_volume := 0.8
var sfx_volume := 0.9
var muted := false              # "Mute all sound" in Settings (saved)

var _venue := -1
var _menu := true
var _playlist: Array = []
var _track := 0
var _music: Array = []          # two players, crossfaded
var _current := 0
var _fade := 0.0                # seconds left in a crossfade
var _ambience: Array = []       # players for the beds
var _sfx_pool: Array = []
var _sfx_next := 0
var _accents: Array = []
var _accent_timer := 3.0
var _cache: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _bus_target: Dictionary = {}   # bus name -> wanted level (0..1)
var _bus_level: Dictionary = {}    # bus name -> level now; eases toward the target


static func sfx(effect: String, volume_db: float = 0.0) -> void:
	if instance != null:
		instance.play(effect, volume_db)


static func set_venue(index: int) -> void:
	if instance != null:
		instance.venue(index)


static func set_menu(on: bool) -> void:
	if instance != null:
		instance.menu(on)


func _init() -> void:
	name = "Audio"
	instance = self
	_rng.randomize()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_make_bus("Music")
	_make_bus("Ambience")
	_make_bus("SFX")
	# a limiter on the main output: music + crowd + chips together never crackle
	if AudioServer.get_bus_effect_count(0) == 0:
		var lim := AudioEffectHardLimiter.new()
		lim.ceiling_db = -1.0
		lim.pre_gain_db = -2.0
		AudioServer.add_bus_effect(0, lim)
	for i in range(2):
		var p := AudioStreamPlayer.new()
		p.bus = "Music"
		p.volume_db = -80.0
		add_child(p)
		_music.append(p)
	for i in range(14):
		var s := AudioStreamPlayer.new()
		s.bus = "SFX"
		add_child(s)
		_sfx_pool.append(s)
	_load_settings()
	# every button in the game clicks
	get_tree().node_added.connect(_on_node_added)
	_hook_buttons(get_tree().root)
	_start_playlist(MENU_MUSIC)


func _exit_tree() -> void:
	if instance == self:
		instance = null


func _make_bus(bus_name: String) -> void:
	if AudioServer.get_bus_index(bus_name) >= 0:
		return
	AudioServer.add_bus()
	var idx: int = AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_send(idx, "Master")


# ====================================================================== volumes

func set_volumes(music: float, ambience: float, effects: float) -> void:
	music_volume = clampf(music, 0.0, 1.0)
	ambience_volume = clampf(ambience, 0.0, 1.0)
	sfx_volume = clampf(effects, 0.0, 1.0)
	_apply_volumes()
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("audio", "music", music_volume)
	cfg.set_value("audio", "ambience", ambience_volume)
	cfg.set_value("audio", "effects", sfx_volume)
	cfg.save(SETTINGS)
	settings_changed.emit()


func set_muted(on: bool) -> void:
	muted = on
	_apply_volumes()
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("audio", "muted", muted)
	cfg.save(SETTINGS)
	settings_changed.emit()


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) == OK:
		music_volume = float(cfg.get_value("audio", "music", music_volume))
		ambience_volume = float(cfg.get_value("audio", "ambience", ambience_volume))
		sfx_volume = float(cfg.get_value("audio", "effects", sfx_volume))
		muted = bool(cfg.get_value("audio", "muted", false))
	_apply_volumes()


## `instant` for the sliders and mute; going between the menus and a table
## eases the music and crowd in instead of jumping up all at once.
func _apply_volumes(instant: bool = true) -> void:
	var menu_cut: float = 0.55 if _menu else 1.0
	var on: float = 0.0 if muted else 1.0
	_bus_target["Music"] = music_volume * menu_cut * on
	_bus_target["Ambience"] = ambience_volume * (0.0 if _menu else 1.0) * on
	_bus_target["SFX"] = sfx_volume * on
	for b in _bus_target.keys():
		if instant or not _bus_level.has(b) or muted:
			_bus_level[b] = _bus_target[b]
			_bus_volume(b, _bus_level[b])


func _ease_buses(delta: float) -> void:
	for b in _bus_target.keys():
		var cur: float = float(_bus_level.get(b, 0.0))
		var want: float = float(_bus_target[b])
		if is_equal_approx(cur, want):
			continue
		# fades up over about 2.5 s, down a little faster
		cur = move_toward(cur, want, delta * (0.35 if want > cur else 0.8))
		_bus_level[b] = cur
		_bus_volume(b, cur)


func _bus_volume(bus_name: String, linear: float) -> void:
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	AudioServer.set_bus_mute(idx, linear <= 0.001)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(linear, 0.0001)))


# ====================================================================== loading

func _stream(path: String, looped: bool) -> AudioStream:
	var key: String = path + ("|loop" if looped else "")
	if _cache.has(key):
		return _cache[key]
	var s: AudioStream = null
	if ResourceLoader.exists(path):
		s = load(path)
		if looped and s != null:
			s = s.duplicate()
			if "loop" in s:
				s.loop = true
	_cache[key] = s
	return s


# ====================================================================== music & ambience

func venue(index: int) -> void:
	if index == _venue or index < 0 or index >= VENUES.size():
		return
	_venue = index
	if not _menu:
		_start_venue_sound()


func menu(on: bool) -> void:
	if on == _menu:
		return
	_menu = on
	_apply_volumes(false)
	if on:
		_start_playlist(MENU_MUSIC)
	elif _venue >= 0:
		_start_venue_sound()


func _start_venue_sound() -> void:
	var v: Dictionary = VENUES[_venue]
	_start_playlist(v["music"])
	for p in _ambience:
		p.queue_free()
	_ambience.clear()
	for bed in v["ambience"]:
		var s: AudioStream = _stream(DIR + "ambience/%s.mp3" % bed[0], true)
		if s == null:
			continue
		var p := AudioStreamPlayer.new()
		p.bus = "Ambience"
		p.stream = s
		p.volume_db = float(bed[1])
		add_child(p)
		p.play(_rng.randf() * maxf(0.0, s.get_length() - 1.0))
		_ambience.append(p)
	_accents = v["accents"]


func _start_playlist(files: Array) -> void:
	_playlist = files.duplicate()
	_playlist.shuffle()
	_track = 0
	_crossfade_to(_playlist[0])


func _crossfade_to(stem: String) -> void:
	var s: AudioStream = _stream(DIR + "music/%s.mp3" % stem, false)
	if s == null:
		return
	_current = 1 - _current
	var p: AudioStreamPlayer = _music[_current]
	p.stream = s
	p.volume_db = -40.0
	p.play()
	_fade = CROSSFADE


func _process(delta: float) -> void:
	_ease_buses(delta)
	# crossfade: new track up, old track down
	if _fade > 0.0:
		_fade = maxf(0.0, _fade - delta)
		var t: float = 1.0 - _fade / CROSSFADE
		(_music[_current] as AudioStreamPlayer).volume_db = linear_to_db(maxf(t, 0.0001))
		var old: AudioStreamPlayer = _music[1 - _current]
		old.volume_db = linear_to_db(maxf(1.0 - t, 0.0001))
		if _fade <= 0.0:
			old.stop()
	# next track a few seconds before this one ends
	var cur: AudioStreamPlayer = _music[_current]
	if cur.playing and cur.stream != null and _fade <= 0.0:
		if cur.get_playback_position() > cur.stream.get_length() - CROSSFADE - 0.2 and not _playlist.is_empty():
			_track = (_track + 1) % _playlist.size()
			_crossfade_to(_playlist[_track])
	# background accents: chips clacking at the other tables, cards being dealt
	if not _menu and not _accents.is_empty():
		_accent_timer -= delta
		if _accent_timer <= 0.0:
			_accent_timer = _rng.randf_range(1.5, 5.0)
			var stem: String = _accents[_rng.randi() % _accents.size()]
			var options: Array = []
			for k in range(1, 7):
				options.append("%s-%d" % [stem, k])
			_play_file(options, -20.0 + _rng.randf_range(-4.0, 2.0), "Ambience")


# ====================================================================== effects

func play(effect: String, volume_db: float = 0.0) -> void:
	if not SFX.has(effect):
		return
	_play_file(SFX[effect], float(SFX_DB.get(effect, 0.0)) + volume_db, "SFX")


func _play_file(options: Array, volume_db: float, bus: String) -> void:
	var stem: String = options[_rng.randi() % options.size()]
	var s: AudioStream = _stream(DIR + "sfx/%s.ogg" % stem, false)
	if s == null:
		return
	var p: AudioStreamPlayer = _sfx_pool[_sfx_next]
	_sfx_next = (_sfx_next + 1) % _sfx_pool.size()
	p.bus = bus
	p.stream = s
	p.volume_db = volume_db
	p.pitch_scale = _rng.randf_range(0.94, 1.06)
	p.play()


## M mutes / unmutes this window only (not saved: every new window starts with
## sound). Typing in a text box does not trigger it.
func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_M:
		var muted: bool = not AudioServer.is_bus_mute(0)
		AudioServer.set_bus_mute(0, muted)
		var tree := get_tree()
		var view: Node = tree.root.find_child("TableView", true, false)
		if view != null and view.has_method("show_message"):
			view.show_message("Sound off (press M to turn it back on)" if muted else "")


func _on_node_added(n: Node) -> void:
	if n is BaseButton:
		_hook(n as BaseButton)


func _hook_buttons(n: Node) -> void:
	for c in n.get_children():
		if c is BaseButton:
			_hook(c as BaseButton)
		_hook_buttons(c)


func _hook(b: BaseButton) -> void:
	if not b.pressed.is_connected(_on_button):
		b.pressed.connect(_on_button)


func _on_button() -> void:
	play("click")
