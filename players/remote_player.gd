class_name RemotePlayer
extends HiddenPlayer
# The player at the other end of a LAN game. What they do arrives over the
# link and plays out here, as the AI's turn does. The host has the last word:
# it checks each of the guest's moves and rolls the dice for every move, and
# both games play each move from that seed. Our own player's moves go out
# through relay() and tell(), and setup through share_islands(), send_fleet()
# and send_placements(). Each move carries a checksum of the game as its
# sender had it, to catch the two drifting apart.

# Word from them again after a few seconds' silence (`link.is_quiet`)
signal back_in_touch
# They're gone: left the game, or silent for a minute
signal gone(left: bool)
# The two games no longer agree, so this one can't go on
signal out_of_step(why: String)
# They'd like another game
signal rematch_wanted

var link: Link
# Whether this game is the host's
var hosting := false
# The link goes on to the next game, a rematch
var keep_link := false
# Where each of our ships goes, as sent from the other end
var _placements: Array = []
# The game as it was when we last sent our checksum of it, to log if they
# find it doesn't match theirs
var _sent: Array = []


func _init(num: int, with: Link, host: bool) -> void:
	super(num)
	link = with
	hosting = host


func _ready() -> void:
	link.heard.connect(back_in_touch.emit)
	link.dropped.connect(gone.emit)
	link.received.connect(
		func() -> void:
			var last: Dictionary = link.inbox.back()
			if last.get("type") == "rematch":
				link.inbox.pop_back()
				rematch_wanted.emit()
			elif last.get("type") == "stop":
				print("LAN game stopped by them: ", last.get("why"))
				_log_state("as we last sent it", _sent)
				if hash(_sent) != checksum():
					_log_state("now", state())
				out_of_step.emit(str(last.get("why")))
	)
	# Every frame, even under the Esc menu (which pauses the tree), or the
	# connection would time out
	get_tree().process_frame.connect(link.poll)


func _exit_tree() -> void:
	super()
	get_tree().process_frame.disconnect(link.poll)
	if not keep_link:
		link.close()


# The host's islands, which the guest's board takes
func share_islands() -> void:
	# Nothing goes out before the hello, which checks we're the same build
	if not link.linked:
		await link.connected
	if hosting:
		link.send({"type": "islands", "islands": grid.get_islands()})
	else:
		var islands: Array[Vector2i] = []
		islands.assign((await _take(["islands"])).islands)
		grid.set_islands(islands)


# Our player's navy and ships
func send_fleet(counts: Dictionary) -> void:
	link.send({"type": "fleet", "navy": opponent.navy, "counts": counts})


# Theirs. A navy both chose at once is the host's, so the host waits for the
# guest to choose again.
func get_ship_selection() -> Dictionary:
	var fleet := await _take(["fleet"])
	while hosting and fleet.navy == opponent.navy:
		fleet = await _take(["fleet"])
	navy = fleet.navy
	return fleet.counts


# Where our player put each ship, and what it's called
func send_placements() -> void:
	var spots := opponent.ships.map(
		func(ship: Ship) -> Array: return [ship.hex, ship.direction, ship.title]
	)
	link.send({"type": "placed", "ships": spots})


func place_ships(counts: Dictionary) -> void:
	_placements = (await _take(["placed"])).ships
	await super(counts)


func _place(ship: Ship) -> void:
	var spot: Array = _placements.pop_front()
	ship.title = spot[2]
	if not ship.can_place(spot[0], spot[1]):
		_stop("They placed a ship where it can't go")
	ship.set_grid_position(spot[0], spot[1])
	ship.visible = false


# Our player makes a move: by way of the host, which checks it and rolls the
# dice for it
func relay(ship: Ship, action: String, target: Vector2i) -> void:
	var move := {
		"type": "move",
		"ship": opponent.ships.find(ship),
		"action": action,
		"target": target,
		"sum": _sign(),
	}
	if hosting:
		move.seed = randi()
		link.send(move)
	else:
		move.type = "ask"
		link.send(move)
		move = await _take(["move"])
	grid.dice.reseed(move.seed)
	await opponent.perform(ship, action, target)


# Our player ends their turn ("end"), or gives up ("concede")
func tell(type: String) -> void:
	link.send({"type": type, "sum": _sign()})


func get_move() -> void:
	# Deferred: Root only starts waiting for made_move once this returns
	_play.call_deferred()


func _play() -> void:
	var move := await _take(["ask" if hosting else "move", "end", "concede"])
	if move.sum != checksum():
		_stop("The games no longer match")
	match move.type:
		"end":
			end_turn()
		"concede":
			# Emits made_move itself
			concede()
			return
		_:
			var ship: Ship = ships[move.ship] if move.ship in range(ships.size()) else null
			if hosting:
				if not can_perform(ship, move.action, move.target):
					_stop("They asked for a move they can't make")
					return
				move.type = "move"
				move.seed = randi()
				link.send(move)
			grid.dice.reseed(move.seed)
			await perform(ship, move.action, move.target)
	made_move.emit()


# Our player would like another game
func ask_rematch() -> void:
	link.send({"type": "rematch"})


# The next message, which should be one of `types`, once it's arrived
func _take(types: Array[String]) -> Dictionary:
	while link.inbox.is_empty():
		await link.received
	var message: Dictionary = link.inbox.pop_front()
	if not message.get("type") in types:
		_stop("Expected %s from them, not %s" % [types, message.get("type")])
	return message


# The game as both sides should have it: fleets, the board's history and mines
func checksum() -> int:
	return hash(state())


# What checksum() is of: each ship's state (both fleets, the host's first),
# then each tile's history and whether it's mined
func state() -> Array:
	var state := []
	var both: Array[Player] = [self, opponent]
	if player_num == 1:
		both.reverse()
	for player in both:
		for ship in player.ships:
			var ship_state := SaveGame.ship_state(ship)
			# How it's shown, which differs from one screen to the other
			ship_state.erase("shown")
			ship_state.erase("turrets")
			state.append(ship_state)
	for x in Grid.COLUMNS:
		for y in Grid.ROWS:
			var tile := grid.tile(Vector2i(x, y))
			state.append([tile.history, tile.is_mined])
	return state


# Our checksum for a message, keeping the state it's of
func _sign() -> int:
	_sent = state()
	return hash(_sent)


# The games no longer agree: tells the other end, which stops too. Both log
# the game as they had it, to tell what drifted apart.
func _stop(why: String) -> void:
	print("LAN game stopped: ", why)
	_log_state("now", state())
	link.send({"type": "stop", "why": why})
	out_of_step.emit(why)


# The game a line at a time (ships, then tiles by column), so the two ends'
# logs can be diffed
static func _log_state(label: String, game: Array) -> void:
	print("LAN game state, ", label, ":")
	for i in game.size():
		print("  %d %s" % [i, game[i]])
