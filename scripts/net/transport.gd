extends RefCounted
## The one place that decides HOW client and server are connected.
##
## We use WebSockets, not ENet/UDP, because a game running in a web browser can
## only speak WebSockets. The desktop build uses the same thing, so there is one
## kind of server for everybody. Everything above this file (net.gd, the RPCs)
## neither knows nor cares.
##
## Encryption: a "wss://" address is encrypted, "ws://" is not. On a real host
## the usual setup is a web server (Caddy, nginx, a cloud load balancer) that
## owns the certificate and forwards wss:// traffic to this server's plain port.

const DEFAULT_PORT := 7777


static func make_server(port: int) -> MultiplayerPeer:
	var peer := WebSocketMultiplayerPeer.new()
	var err: int = peer.create_server(port)
	if err != OK:
		push_error("Could not start server on port %d (error code %d)" % [port, err])
		return null
	return peer


## `address` is a host name / IP ("127.0.0.1"), or a full address
## ("wss://play.example.com/ws"), in which case `port` is ignored.
static func make_client(address: String, port: int) -> MultiplayerPeer:
	var peer := WebSocketMultiplayerPeer.new()
	var err: int = peer.create_client(url_for(address, port))
	if err != OK:
		push_error("Could not start connection to %s (error code %d)" % [url_for(address, port), err])
		return null
	return peer


static func url_for(address: String, port: int) -> String:
	if address.begins_with("ws://") or address.begins_with("wss://"):
		return address
	return "ws://%s:%d" % [address, port]


## In a browser there are no command-line flags, so the game works out the
## server from the page it was loaded from:
##   https://play.example.com/...  ->  wss://play.example.com/ws   (encrypted)
##   http://localhost:8060/...     ->  ws://localhost:7777         (local testing)
## Returns "" when not running in a browser.
static func web_default_address() -> String:
	if not OS.has_feature("web"):
		return ""
	var secure: bool = str(JavaScriptBridge.eval("window.location.protocol")) == "https:"
	if secure:
		return "wss://%s/ws" % str(JavaScriptBridge.eval("window.location.host"))
	return "ws://%s:%d" % [str(JavaScriptBridge.eval("window.location.hostname")), DEFAULT_PORT]
