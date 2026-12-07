extends Node
## ALL RPCs live in this one script, on a node at /root/Main/Net, so the path
## and function list are identical on the server and on every client.
##
## Client -> server calls are "any_peer" and are ALWAYS re-validated by the server.
## Server -> client calls are "authority" (only the server, peer 1, may send them).
##
## A client (debug UI today, a 3D scene later) listens to the signals below and
## sends requests with e.g.  net.rpc_find_game.rpc_id(1, 6, -1, 1, 500)
##
## Order of play: log in (rpc_login / rpc_register / rpc_login_token) -> the
## server answers auth_ok + lobby -> rpc_find_game -> table states.

# ---- signals a client UI connects to
signal lobby_received(info)                # {"online": int, "playing": int, "tables": int}
signal joined(room_id, seat)
signal left(bankroll)
signal table_state_received(state)
signal hand_result_received(result)
signal error_received(message)
signal auth_ok(profile, token, is_new)     # token is "" unless "remember me" was asked for
signal auth_failed(message)
signal profile_received(profile)           # fresh account numbers (chips, level, XP ...)
signal daily_claimed(amount, streak)
signal level_up(level)
signal chat_received(seat, player_name, text)
signal stats_received(stats)                # your stats, recent hands, leaderboards
signal emote_received(seat, index)
signal gesture_received(seat, index, target)
signal cards_shown(seat, cards)            # after a hand: {0: card, 1: card} someone turned over

## Set by main.gd on the server only.
var server = null


# =============================================================== client -> server

## Create an account and log in. `remember` asks for a "remember me" token.
@rpc("any_peer", "call_remote", "reliable")
func rpc_register(player_name: String, password: String, remember: bool) -> void:
	if not multiplayer.is_server():
		return
	server.on_register(multiplayer.get_remote_sender_id(), player_name, password, remember)


@rpc("any_peer", "call_remote", "reliable")
func rpc_login(player_name: String, password: String, remember: bool) -> void:
	if not multiplayer.is_server():
		return
	server.on_login(multiplayer.get_remote_sender_id(), player_name, password, remember)


## Log in with the token a previous "remember me" login returned.
@rpc("any_peer", "call_remote", "reliable")
func rpc_login_token(player_name: String, token: String) -> void:
	if not multiplayer.is_server():
		return
	server.on_login_token(multiplayer.get_remote_sender_id(), player_name, token)


## token: the saved "remember me" token to forget ("" if there is none).
@rpc("any_peer", "call_remote", "reliable")
func rpc_logout(token: String) -> void:
	if not multiplayer.is_server():
		return
	server.on_logout(multiplayer.get_remote_sender_id(), token)


## Body, skin, hair (see shared/wardrobe.gd for the dictionary).
@rpc("any_peer", "call_remote", "reliable")
func rpc_set_look(look: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	server.on_set_look(multiplayer.get_remote_sender_id(), look)


## Buy a wardrobe item with chips and put it on, in this colour.
@rpc("any_peer", "call_remote", "reliable")
func rpc_buy_item(id: String, color: int) -> void:
	if not multiplayer.is_server():
		return
	server.on_buy_item(multiplayer.get_remote_sender_id(), id, color)


## After a hand, turn over your hidden cards: which = 1 (first), 2 (second) or 3 (both).
@rpc("any_peer", "call_remote", "reliable")
func rpc_show_cards(which: int) -> void:
	if not multiplayer.is_server():
		return
	server.on_show_cards(multiplayer.get_remote_sender_id(), which)


## You sat down for a story-mode match: level 0..3.
@rpc("any_peer", "call_remote", "reliable")
func rpc_story_start(level: int) -> void:
	if not multiplayer.is_server():
		return
	server.on_story_start(multiplayer.get_remote_sender_id(), level)


## A story-mode match you just finished: level 0..3, and whether you won.
@rpc("any_peer", "call_remote", "reliable")
func rpc_story_result(level: int, won: bool) -> void:
	if not multiplayer.is_server():
		return
	server.on_story_result(multiplayer.get_remote_sender_id(), level, won)


## Your volume and graphics settings, kept with your account.
@rpc("any_peer", "call_remote", "reliable")
func rpc_save_settings(settings: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	server.on_save_settings(multiplayer.get_remote_sender_id(), settings)


## Wear an owned item (id "" = take that slot off).
@rpc("any_peer", "call_remote", "reliable")
func rpc_equip(slot: String, id: String, color: int) -> void:
	if not multiplayer.is_server():
		return
	server.on_equip(multiplayer.get_remote_sender_id(), slot, id, color)


@rpc("any_peer", "call_remote", "reliable")
func rpc_request_stats() -> void:
	if not multiplayer.is_server():
		return
	server.on_request_stats(multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "reliable")
func rpc_claim_daily() -> void:
	if not multiplayer.is_server():
		return
	server.on_claim_daily(multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "reliable")
func rpc_request_lobby() -> void:
	if not multiplayer.is_server():
		return
	server.on_request_lobby(multiplayer.get_remote_sender_id())


## Matchmaking: "seat me at a table like this". The server finds one with a
## free seat or opens a new one. seats: 6 or 9. venue: 0..3, or -1 for any.
## stakes: index into GameOptions.STAKES.
@rpc("any_peer", "call_remote", "reliable")
func rpc_find_game(seats: int, venue: int, stakes: int, buy_in: int) -> void:
	if not multiplayer.is_server():
		return
	server.on_find_game(multiplayer.get_remote_sender_id(), seats, venue, stakes, buy_in)


@rpc("any_peer", "call_remote", "reliable")
func rpc_leave() -> void:
	if not multiplayer.is_server():
		return
	server.on_leave(multiplayer.get_remote_sender_id())


## action: "fold" | "check" | "call" | "raise" | "allin".  amount = raise-to total.
@rpc("any_peer", "call_remote", "reliable")
func rpc_action(action: String, amount: int) -> void:
	if not multiplayer.is_server():
		return
	server.on_action(multiplayer.get_remote_sender_id(), action, amount)


@rpc("any_peer", "call_remote", "reliable")
func rpc_rebuy(amount: int) -> void:
	if not multiplayer.is_server():
		return
	server.on_rebuy(multiplayer.get_remote_sender_id(), amount)


## Open a private table (only people with its code can join) and sit at it.
@rpc("any_peer", "call_remote", "reliable")
func rpc_create_private(seats: int, venue: int, stakes: int, buy_in: int) -> void:
	if not multiplayer.is_server():
		return
	server.on_create_private(multiplayer.get_remote_sender_id(), seats, venue, stakes, buy_in)


## Join a friend's private table by its code (buy_in 0 = half the table maximum).
@rpc("any_peer", "call_remote", "reliable")
func rpc_join_code(code: String, buy_in: int) -> void:
	if not multiplayer.is_server():
		return
	server.on_join_code(multiplayer.get_remote_sender_id(), code, buy_in)


@rpc("any_peer", "call_remote", "reliable")
func rpc_chat(text: String) -> void:
	if not multiplayer.is_server():
		return
	server.on_chat(multiplayer.get_remote_sender_id(), text)


## index into GameOptions.EMOTES
@rpc("any_peer", "call_remote", "reliable")
func rpc_emote(index: int) -> void:
	if not multiplayer.is_server():
		return
	server.on_emote(multiplayer.get_remote_sender_id(), index)


## index into GameOptions.GESTURES; target = the seat stared at (-1 for none)
@rpc("any_peer", "call_remote", "reliable")
func rpc_gesture(index: int, target: int) -> void:
	if not multiplayer.is_server():
		return
	server.on_gesture(multiplayer.get_remote_sender_id(), index, target)


## Skip the coming hands but keep the seat (rpc_sit_in comes back).
@rpc("any_peer", "call_remote", "reliable")
func rpc_sit_out() -> void:
	if not multiplayer.is_server():
		return
	server.on_sit_out(multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "reliable")
func rpc_sit_in() -> void:
	if not multiplayer.is_server():
		return
	server.on_sit_in(multiplayer.get_remote_sender_id())


# =============================================================== server -> client

@rpc("authority", "call_remote", "reliable")
func rpc_lobby(info: Dictionary) -> void:
	lobby_received.emit(info)


@rpc("authority", "call_remote", "reliable")
func rpc_joined(room_id: int, seat: int) -> void:
	joined.emit(room_id, seat)


@rpc("authority", "call_remote", "reliable")
func rpc_left(bankroll: int) -> void:
	left.emit(bankroll)


@rpc("authority", "call_remote", "reliable")
func rpc_auth_ok(profile: Dictionary, token: String, is_new: bool) -> void:
	auth_ok.emit(profile, token, is_new)


@rpc("authority", "call_remote", "reliable")
func rpc_auth_failed(message: String) -> void:
	auth_failed.emit(message)


@rpc("authority", "call_remote", "reliable")
func rpc_profile(profile: Dictionary) -> void:
	profile_received.emit(profile)


@rpc("authority", "call_remote", "reliable")
func rpc_daily_claimed(amount: int, streak: int) -> void:
	daily_claimed.emit(amount, streak)


@rpc("authority", "call_remote", "reliable")
func rpc_level_up(level: int) -> void:
	level_up.emit(level)


## Personalised snapshot of the table: public info + "you", "hole", "legal".
@rpc("authority", "call_remote", "reliable")
func rpc_table_state(state: Dictionary) -> void:
	table_state_received.emit(state)


@rpc("authority", "call_remote", "reliable")
func rpc_hand_result(result: Dictionary) -> void:
	hand_result_received.emit(result)


@rpc("authority", "call_remote", "reliable")
func rpc_chat_msg(seat: int, player_name: String, text: String) -> void:
	chat_received.emit(seat, player_name, text)


@rpc("authority", "call_remote", "reliable")
func rpc_emote_msg(seat: int, index: int) -> void:
	emote_received.emit(seat, index)


@rpc("authority", "call_remote", "reliable")
func rpc_gesture_msg(seat: int, index: int, target: int) -> void:
	gesture_received.emit(seat, index, target)


@rpc("authority", "call_remote", "reliable")
func rpc_cards_shown(seat: int, cards: Dictionary) -> void:
	cards_shown.emit(seat, cards)


@rpc("authority", "call_remote", "reliable")
func rpc_stats(stats: Dictionary) -> void:
	stats_received.emit(stats)


@rpc("authority", "call_remote", "reliable")
func rpc_error(message: String) -> void:
	error_received.emit(message)
