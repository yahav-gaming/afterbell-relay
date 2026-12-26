class_name MpRelayServer
extends Node
## The meeting point of the multiplayer mode on the internet (decision 071).
##
## Two computers in two homes cannot reach each other directly: each home's router blocks
## calls from outside. So both call OUT to this small program, which runs on a computer on the
## internet, and it passes their messages on. It knows nothing about the game: it only keeps
## rooms, each with a short code, and forwards what one player sends to the others.
##
## It is not part of the game the players install. It runs by itself on a server
## (tools/relay/ has what is needed to put it there), and the tests run it inside the test.
## It uses nothing else from the project, so this one file is all the server needs.
##
## The talk, over a WebSocket:
##   text  {"op":"host","v":1,"max":5}          -> {"op":"hosted","code":"K7QD2"}
##   text  {"op":"join","v":1,"code":"K7QD2"}   -> {"op":"joined","id":3,"peers":[1,2]}
##                                              or {"op":"error","why":"no_room"|"full"|"version"}
##   to the others in the room: {"op":"peer_in","id":3} / {"op":"peer_out","id":3}
##   the one who opened the room leaves: {"op":"closed"} to everybody, and the room is gone
##   bytes [to: 4][mode: 1][channel: 1][...]    -> to the others as [from: 4][mode][channel][...]
##         to = 0: everybody else; to > 0: that player; to < 0: everybody but that player

const LETTERS := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"    # no I, O, 0, 1: they look alike
const CODE_LENGTH := 5
const MAX_ROOMS := 300
const MAX_ROOM_SIZE := 8
const MAX_PACKET := 65536
const HELLO_SECONDS := 6.0        # a caller who says nothing is dropped
const QUIET_SECONDS := 90.0       # ...and so is a player whose line went dead

var rooms := {}                   # code -> {"v": version, "max": n, "next": id, "peers": {id: caller}}
var _server := TCPServer.new()
var _callers: Array = []          # {"tcp", "ws", "room", "id", "age", "quiet"}
var _rng := RandomNumberGenerator.new()


func start(port: int) -> Error:
	_rng.randomize()
	return _server.listen(port)


func stop() -> void:
	for c in _callers:
		(c["ws"] as WebSocketPeer).close()
	_callers.clear()
	rooms.clear()
	_server.stop()


func _exit_tree() -> void:
	stop()


func _process(delta: float) -> void:
	while _server.is_connection_available():
		var tcp := _server.take_connection()
		tcp.set_no_delay(true)
		var ws := WebSocketPeer.new()
		ws.inbound_buffer_size = MAX_PACKET * 4
		ws.outbound_buffer_size = MAX_PACKET * 4
		if ws.accept_stream(tcp) == OK:
			_callers.append({"tcp": tcp, "ws": ws, "room": "", "id": 0, "age": 0.0, "quiet": 0.0})
	for c in _callers.duplicate():
		var ws: WebSocketPeer = c["ws"]
		ws.poll()
		c["age"] += delta
		c["quiet"] += delta
		var state := ws.get_ready_state()
		if state == WebSocketPeer.STATE_OPEN:
			while ws.get_available_packet_count() > 0:
				var packet := ws.get_packet()
				c["quiet"] = 0.0
				if ws.was_string_packet():
					_word(c, packet.get_string_from_utf8())
				elif c["room"] != "" and not c.has("bye"):
					_forward(c, packet)
			if c.has("bye"):
				if c["age"] > 1.0:
					ws.close()
			elif (c["room"] == "" and c["age"] > HELLO_SECONDS) or c["quiet"] > QUIET_SECONDS:
				ws.close()
		elif state == WebSocketPeer.STATE_CLOSED:
			_gone(c)
		elif state == WebSocketPeer.STATE_CONNECTING and c["age"] > HELLO_SECONDS:
			_gone(c)             # not a game calling (a web page, a health check)


func _say(c: Dictionary, what: Dictionary) -> void:
	var ws: WebSocketPeer = c["ws"]
	if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		ws.send_text(JSON.stringify(what))


## "The room was closed", and the line is cut a moment later. Not at once: a word that
## arrives together with the end of the line is lost, and the player would think the
## internet was cut.
func _bye(c: Dictionary) -> void:
	_say(c, {"op": "closed"})
	c["bye"] = true
	c["age"] = 0.0


func _word(c: Dictionary, text: String) -> void:
	var said: Variant = JSON.parse_string(text)
	if not (said is Dictionary):
		return
	var op := str(said.get("op", ""))
	if op == "ping" or c.has("bye"):
		return
	if op == "kick" and c["id"] == 1 and rooms.has(c["room"]):
		var out: Variant = rooms[c["room"]]["peers"].get(int(said.get("id", 0)))
		if out != null and not is_same(out, c):
			_bye(out)
		return
	if c["room"] != "":
		return
	if op == "host":
		if rooms.size() >= MAX_ROOMS:
			_say(c, {"op": "error", "why": "full"})
			return
		var code := _new_code()
		rooms[code] = {"v": int(said.get("v", 0)), "max": clampi(int(said.get("max", 5)), 2, MAX_ROOM_SIZE), "next": 2, "peers": {1: c}}
		c["room"] = code
		c["id"] = 1
		_say(c, {"op": "hosted", "code": code})
	elif op == "join":
		var code := str(said.get("code", "")).strip_edges().to_upper()
		if not rooms.has(code):
			_say(c, {"op": "error", "why": "no_room"})
			return
		var room: Dictionary = rooms[code]
		if int(said.get("v", 0)) != int(room["v"]):
			_say(c, {"op": "error", "why": "version"})
			return
		if room["peers"].size() >= int(room["max"]):
			_say(c, {"op": "error", "why": "full"})
			return
		var id: int = room["next"]
		room["next"] = id + 1
		var already: Array = room["peers"].keys()
		for other in room["peers"].values():
			_say(other, {"op": "peer_in", "id": id})
		room["peers"][id] = c
		c["room"] = code
		c["id"] = id
		_say(c, {"op": "joined", "id": id, "peers": already})


func _new_code() -> String:
	while true:
		var code := ""
		for i in CODE_LENGTH:
			code += LETTERS[_rng.randi() % LETTERS.length()]
		if not rooms.has(code):
			return code
	return ""


func _forward(c: Dictionary, packet: PackedByteArray) -> void:
	if packet.size() < 6 or packet.size() > MAX_PACKET or not rooms.has(c["room"]):
		return
	var to := packet.decode_s32(0)
	packet.encode_s32(0, c["id"])
	var peers: Dictionary = rooms[c["room"]]["peers"]
	if to > 0:
		var one: Variant = peers.get(to)
		if one != null and not is_same(one, c):
			_send(one, packet)
		return
	for id in peers:
		if id != c["id"] and id != -to:
			_send(peers[id], packet)


func _send(c: Dictionary, packet: PackedByteArray) -> void:
	var ws: WebSocketPeer = c["ws"]
	if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		ws.send(packet, WebSocketPeer.WRITE_MODE_BINARY)


func _gone(c: Dictionary) -> void:
	_callers.erase(c)
	var code: String = c["room"]
	if code == "" or not rooms.has(code):
		return
	var peers: Dictionary = rooms[code]["peers"]
	peers.erase(c["id"])
	if c["id"] == 1:
		for other in peers.values():
			other["room"] = ""
			_bye(other)
		rooms.erase(code)
	else:
		for other in peers.values():
			_say(other, {"op": "peer_out", "id": c["id"]})
