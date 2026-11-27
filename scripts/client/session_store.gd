extends RefCounted
## "Remember me" on this computer: the last account name and the login token
## the server handed out. The password itself is never written anywhere.
##
## `profile` lets two clients on one computer keep separate logins
## (--profile=alice, --profile=bob), which is how you test with two windows.

var player_name := ""
var token := ""

var _path := "user://session_default.cfg"


func _init(profile: String = "default") -> void:
	var clean: String = profile.validate_filename()
	if clean == "":
		clean = "default"
	_path = "user://session_%s.cfg" % clean
	var cfg := ConfigFile.new()
	if cfg.load(_path) == OK:
		player_name = str(cfg.get_value("session", "name", ""))
		token = str(cfg.get_value("session", "token", ""))


func remember(p_name: String, p_token: String) -> void:
	player_name = p_name
	token = p_token
	_write()


## Keep the name (to pre-fill the login box) but forget the token.
func forget_token() -> void:
	token = ""
	_write()


func _write() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("session", "name", player_name)
	cfg.set_value("session", "token", token)
	cfg.save(_path)
