class_name TurnReplay
extends CanvasLayer
# Records a player's attacks during their turn and replays them for the
# opponent before the opponent's next turn, so hot-seat players see incoming
# fire as they would against an AI or network player. Attacks are replayed by
# stand-in "ghost" ships that run the real animations, while the recorded
# damage is shown as each attack lands instead of being resolved again.

signal finished
# A ship sunk last turn has just been shown going down
signal sinking_shown
# An attack is being replayed: `ship` is its stand-in
signal incoming(ship: Ship, kind: String)

# Waits this long at most for the last explosions and sinkings to finish
const SETTLE_TIMEOUT := 6.0
const BLAST_SCENE := preload("res://ships/projectiles/projectile.tscn")

var actions: Array[Action] = []
var recording: Action
var next_action := 0
var playing := false
var fast := false
var base_time_scale := 1.0
# Ghost ships and everything they add to Root while playing
var ghosts: Array[Ship] = []
var spawned: Array[Node] = []
# Set by Root: the board, and where attacks add their effects
var grid: Grid
var effects: Node2D
# Hidden over the attacker's side, so the replay gives away the angle of fire
# but not where the attacker's ships are
var masked: Array[Node2D] = []
var masking := false
# An AI whose turn is playing out live, masked as its replay would be
var watching: Player

@onready var speed: Button = $Bar/Row/Speed


# One attack and what it did to the defending fleet
class Action:
	extends RefCounted
	var player: Player
	var scene: String
	var position: Vector2
	var rotation: float
	var turrets := {}
	var props := {}
	var kind: String
	var target: Vector2i
	# Defender state just before the hit was resolved
	var hits_before := {}
	var hp_before := {}
	var history_before := {}
	# What the hit changed: [ship, index of the hex] for each newly damaged hex
	var damage: Array[Array] = []
	var hit_ships: Array[Ship] = []
	var hp_changes: Array[Array] = []
	var sunk: Array[Ship] = []
	var sounds: Array[Array] = []
	# Copies of the attacker's ship that the attack gave away (battery fire),
	# shown from the start of its replay
	var revealed_before := 0
	var revealed: Array[Ship] = []

	# The smoke the damage added, by the hexes it burns on rather than the
	# nodes, which a ship may have rebuilt since
	func smoke() -> Array[CPUParticles2D]:
		var nodes: Array[CPUParticles2D] = []
		for hit in damage:
			var ship: Ship = hit[0]
			if is_instance_valid(ship) and ship.smoke_nodes.has(hit[1]):
				nodes.append(ship.smoke_nodes[hit[1]])
		return nodes


func _exit_tree() -> void:
	if playing:
		Engine.time_scale = base_time_scale


func has_actions() -> bool:
	return not actions.is_empty()


# Call before the attack's animation, while the ship is still where it fired from
func begin(ship: Ship, kind: String, target: Vector2i) -> void:
	recording = null
	# Only attacks on the opponent's side (not UNREP)
	if grid.side_of(target) != 1 - ship.player.player_num:
		return
	recording = Action.new()
	recording.player = ship.player
	recording.scene = ship.scene_file_path
	recording.position = ship.global_position
	recording.rotation = ship.global_rotation
	recording.kind = kind
	recording.target = target
	recording.revealed_before = ship.player.opponent.temp_revealed_ships.size()
	for child in ship.get_children():
		if child.name.begins_with("Turret"):
			recording.turrets[child.name] = (child as Node2D).rotation
	# Which turret or silo fires next, and whether (and by which cruiser) it's
	# shot down
	for prop in ["next_turret", "fore_silo", "intercepted", "ciws_at"]:
		if prop in ship:
			recording.props[prop] = ship.get(prop)


# Call when the attacker moves onto one of the defender's mines
func mine_blast(hex: Vector2i, player: Player) -> void:
	var action := Action.new()
	action.player = player
	action.kind = "mine"
	action.target = hex
	actions.append(action)


# Call after the animation, just before the defender resolves the attack
func land() -> void:
	if recording == null:
		return
	var defender := recording.player.opponent
	for ship in defender.ships:
		recording.hits_before[ship] = ship.hit_hexes.duplicate()
		if ship is CoastalBattery:
			recording.hp_before[ship] = (ship as CoastalBattery).hp
	for hex in _side_hexes(defender):
		recording.history_before[hex] = grid.tile(hex).history.size()


# Call once the defender has resolved the attack
func end() -> void:
	if recording == null:
		return
	var action := recording
	recording = null
	var defender := action.player.opponent
	for ship: Ship in action.hits_before:
		var before: Array[bool] = action.hits_before[ship]
		for index in before.size():
			if ship.hit_hexes[index] and not before[index]:
				action.damage.append([ship, index])
		if ship.hit_hexes != before:
			action.hit_ships.append(ship)
		if ship.sunk:
			action.sunk.append(ship)
			ship.held = true
	for battery: CoastalBattery in action.hp_before:
		if battery.hp != action.hp_before[battery]:
			action.hp_changes.append([battery, action.hp_before[battery], battery.hp])
			action.hit_ships.append(battery)
	# Sounds for outcomes that leave no mark on the board
	for hex in _side_hexes(defender):
		var history := grid.tile(hex).history
		for event: Array in history.slice(action.history_before[hex]):
			if event[1] == "Miss (Blocked by Armor)":
				action.sounds.append([defender.get_ship_at_hex(hex), Battleship.ARMOR_SOUND])
	action.revealed = defender.temp_revealed_ships.slice(action.revealed_before)
	actions.append(action)
	# Watched live, what gave itself away shows now, as it would in a replay
	if watching != null:
		for copy in action.revealed:
			defender.show_revealed(copy)


# Plays the recorded attacks; returns when done or skipped
func play() -> void:
	if actions.is_empty():
		return
	playing = true
	next_action = 0
	base_time_scale = Engine.time_scale
	_set_fast(fast)
	$Bar/Row/Label.text = "Replay: " + actions[0].player.navy_name() + "'s turn"
	visible = true
	_rewind()
	effects.child_entered_tree.connect(_on_spawned)
	# Deferred so we're already waiting if every attack finishes instantly
	_run.call_deferred()
	await finished


# `player`'s ships sunk last turn that the replay hasn't shown sinking yet
func held_ships(player: Player) -> Array[Ship]:
	var held: Array[Ship] = []
	for action in actions:
		for ship in action.sunk:
			if is_instance_valid(ship) and ship.held and ship.player == player:
				held.append(ship)
	return held


# The recorded attacks as plain data for a save. Ships are saved by where they
# are in `fleets` (each player's, by player number) and revealed copies by
# where they are in `copies`, which restore() is given again.
func save(fleets: Array[Array], copies: Array[Array]) -> Array[Dictionary]:
	var saved: Array[Dictionary] = []
	for action in actions:
		var fleet: Array = fleets[action.player.opponent.player_num]
		var data := {
			"player": action.player.player_num,
			"scene": action.scene,
			"position": action.position,
			"rotation": action.rotation,
			"turrets": action.turrets,
			"props": action.props,
			"kind": action.kind,
			"target": action.target,
			"damage": [],
			"hit_ships": [],
			"hp_changes": [],
			"sunk": [],
			"sounds": [],
			"revealed": [],
		}
		for hit in action.damage:
			data.damage.append([fleet.find(hit[0]), hit[1]])
		for ship in action.hit_ships:
			data.hit_ships.append(fleet.find(ship))
		for ship in action.sunk:
			data.sunk.append(fleet.find(ship))
		for change in action.hp_changes:
			data.hp_changes.append([fleet.find(change[0]), change[1], change[2]])
		for sound in action.sounds:
			data.sounds.append([fleet.find(sound[0]), (sound[1] as Resource).resource_path])
		for copy in action.revealed:
			# Not if it went down with its ship
			if is_instance_valid(copy):
				data.revealed.append(copies[action.player.opponent.player_num].find(copy))
		saved.append(data)
	return saved


# Puts back the attacks save() made `saved` from
func restore(saved: Array, players: Array[Player], fleets: Array[Array]) -> void:
	for data: Dictionary in saved:
		var action := Action.new()
		action.player = players[data.player]
		var fleet: Array = fleets[action.player.opponent.player_num]
		action.scene = data.scene
		action.position = data.position
		action.rotation = data.rotation
		action.turrets = data.turrets
		action.props = data.props
		action.kind = data.kind
		action.target = data.target
		for hit: Array in data.damage:
			action.damage.append([fleet[hit[0]], hit[1]])
		for index: int in data.hit_ships:
			action.hit_ships.append(fleet[index])
		for change: Array in data.hp_changes:
			action.hp_changes.append([fleet[change[0]], change[1], change[2]])
		for index: int in data.sunk:
			action.sunk.append(fleet[index])
		for sound: Array in data.sounds:
			action.sounds.append([fleet[sound[0]], load(sound[1])])
		for index: int in data.revealed:
			action.revealed.append(action.player.opponent.temp_revealed_ships[index])
		actions.append(action)


# Masks `attacker`'s turn as it happens, as if it were being replayed: its
# shots only show once over the opponent's side, and so do its aircraft
func watch(attacker: Player) -> void:
	watching = attacker
	masking = true
	effects.child_entered_tree.connect(_on_spawned)


func stop_watching() -> void:
	effects.child_entered_tree.disconnect(_on_spawned)
	# Parked aircraft show with their ship again when it's revealed
	for ship in watching.ships:
		for child in ship.get_children():
			if child is SH60 or child is F35:
				child.visible = true
	watching = null
	spawned.clear()
	masked.clear()


# Forgets the recorded turn, freeing ships kept only to be shown sinking
func clear() -> void:
	for action in actions:
		for ship in action.sunk:
			if is_instance_valid(ship) and ship.held:
				ship.queue_free()
	actions.clear()


func _run() -> void:
	for action in actions:
		if action.kind == "mine":
			masking = false
			await _blast(action.target)
		else:
			var ghost := _make_ghost(action)
			for ship in action.revealed:
				if is_instance_valid(ship):
					action.player.opponent.show_revealed(ship)
					# The battery is seen turning to fire
					if ship is CoastalBattery and action.kind == "fire":
						var battery := ship as CoastalBattery
						battery.turret.rotation = action.turrets["Turret"]
						battery.aim_turret(battery.turret, grid.get_hex_center(action.target), 1.0)
			# No hiding where shots come from once the ship has given itself away
			masking = action.revealed.is_empty()
			incoming.emit(ghost, action.kind)
			match action.kind:
				"fire":
					await ghost.fire(action.target)
				"special":
					await ghost.use_special(action.target)
				"secondary":
					await ghost.use_secondary(action.target)
		if not playing:
			return
		_apply(action, true)
	# Let the last explosions, sinkings and aircraft finish; their sounds play
	# on into the turn
	var waited := 0.0
	while playing and _busy() and waited < SETTLE_TIMEOUT:
		waited += get_process_delta_time()
		await get_tree().process_frame
	# Anything still showing after the timeout is stuck, so clear it as a skip would
	if playing:
		_finish(_busy())


func _process(_delta: float) -> void:
	if not playing and watching == null:
		return
	var defender := _attacker().opponent.player_num
	for node in masked:
		if is_instance_valid(node):
			# Torpedoes move along their own path rather than moving themselves
			var at := (
				(node as Torpedo).path_follow.global_position
				if node is Torpedo
				else node.global_position
			)
			# Shown over no-man's-land too, where missiles are shot down
			node.visible = not _over(1 - defender, at)
	for ship in ghosts if playing else watching.ships:
		if ship is CoastalBattery:
			continue
		for child in ship.get_children():
			if child is SH60 or child is F35:
				child.visible = _over(defender, child.path_follow.global_position)


# Whose attacks are being shown
func _attacker() -> Player:
	return watching if watching != null else actions[0].player


func _over(player: int, at: Vector2) -> bool:
	return grid.side_of(grid.get_hex_from_coords(at)) == player


# The defender's mine going off under one of the attacker's ships
func _blast(hex: Vector2i) -> void:
	var blast: Projectile = BLAST_SCENE.instantiate()
	blast.grid = grid
	effects.add_child(blast)
	blast.dest_hex = hex
	blast.texture = null
	Sfx.play(blast, SH60.DROP_SOUND)
	await blast.boom(grid.get_hex_center(hex), false)
	blast.queue_free()


func _make_ghost(action: Action) -> Ship:
	var ghost: Ship = load(action.scene).instantiate()
	ghost.ghost = true
	action.player.adopt(ghost)
	ghost.global_position = action.position
	ghost.global_rotation = action.rotation
	for turret: String in action.turrets:
		(ghost.get_node(turret) as Node2D).rotation = action.turrets[turret]
	for prop: String in action.props:
		ghost.set(prop, action.props[prop])
	# Only its aircraft are seen; shots show where it fired from anyway
	ghost.self_modulate = Color.TRANSPARENT
	for child in ghost.get_children():
		if child is CanvasItem and not (child is SH60 or child is F35):
			child.visible = false
	ghosts.append(ghost)
	return ghost


# Puts the defender's fleet back as it was before the turn
func _rewind() -> void:
	var defender := actions[0].player.opponent
	for ship in defender.ships:
		ship.visible = true
		# Undo the opponent's reveals, which are faded
		ship.modulate = Color.WHITE
	# Backwards, so each battery ends up at its earliest HP
	for i in range(actions.size() - 1, -1, -1):
		var action := actions[i]
		for smoke in action.smoke():
			smoke.visible = false
		for change in action.hp_changes:
			if is_instance_valid(change[0]):
				change[0].hp_bar.value = change[1]
		for ship in action.sunk:
			if is_instance_valid(ship):
				ship.visible = true
				ship.modulate = Color.WHITE


# Shows what an attack did; with `animate` false, just the end result
func _apply(action: Action, animate: bool) -> void:
	next_action += 1
	for smoke in action.smoke():
		smoke.visible = true
	for change in action.hp_changes:
		if is_instance_valid(change[0]):
			change[0].hp_bar.value = change[2]
	for ship in action.sunk:
		if not is_instance_valid(ship):
			continue
		if animate:
			_sink(ship)
		else:
			ship.queue_free()
	if not animate:
		return
	for ship in action.hit_ships:
		if is_instance_valid(ship) and not action.sunk.has(ship):
			Sfx.play(ship, ship.hit_sound)
	for sound in action.sounds:
		if is_instance_valid(sound[0]):
			Sfx.play(sound[0], sound[1])


# Frees the ship once its sound has finished too, which may be after the replay
func _sink(ship: Ship) -> void:
	ship.held = false
	sinking_shown.emit()
	await ship.sink_effect()
	ship.queue_free()


func _busy() -> bool:
	# Ships still fading out
	for action in actions.slice(0, next_action):
		for ship in action.sunk:
			if is_instance_valid(ship) and ship.visible:
				return true
	for node in spawned:
		if is_instance_valid(node) and not node.is_queued_for_deletion() and _showing(node):
			return true
	for ghost in ghosts:
		for child in ghost.get_children():
			if (child is SH60 or child is F35) and child.flying:
				return true
	return false


# False once all that's left of it is sound
func _showing(node: Node) -> bool:
	return not (node is AudioStreamPlayer2D or (node is Projectile and node.fading))


func _finish(skipped: bool) -> void:
	playing = false
	Engine.time_scale = base_time_scale
	effects.child_entered_tree.disconnect(_on_spawned)
	# If skipped, drop whatever is still in flight and jump to the end result.
	# Otherwise only sounds are left, and they free themselves when done.
	if skipped:
		for node in spawned:
			if is_instance_valid(node):
				node.queue_free()
	spawned.clear()
	masked.clear()
	for ghost in ghosts:
		if skipped:
			ghost.queue_free()
		else:
			_free_when_quiet(ghost)
	ghosts.clear()
	while next_action < actions.size():
		_apply(actions[next_action], false)
	for action in actions:
		for ship in action.sunk:
			if is_instance_valid(ship):
				ship.visible = false
	visible = false
	finished.emit()


func _free_when_quiet(ghost: Ship) -> void:
	var left := 0.0
	for child in ghost.get_children():
		if child is AudioStreamPlayer2D and child.playing:
			var sound := child as AudioStreamPlayer2D
			left = maxf(left, sound.stream.get_length() - sound.get_playback_position())
	get_tree().create_timer(left, false).timeout.connect(ghost.queue_free)


func _set_fast(value: bool) -> void:
	fast = value
	Engine.time_scale = base_time_scale * (2.0 if fast else 1.0)
	speed.text = "Speed: 2x" if fast else "Speed: 1x"


func _side_hexes(player: Player) -> Array[Vector2i]:
	var hexes: Array[Vector2i] = []
	for x: int in grid.columns_of(player.player_num):
		for y in Grid.ROWS:
			hexes.append(Vector2i(x, y))
	return hexes


func _on_spawned(node: Node) -> void:
	spawned.append(node)
	if node is Missile:
		(node as Missile).engaged.connect(_on_ciws_engaged.bind(node))
	if masking and node is Node2D:
		# Hidden until _process has checked where it is, or for good
		node.visible = false
		if not node.is_in_group(BattleshipProjectile.FLASH_GROUP):
			masked.append(node)


# The defender's cruiser shooting `missile` down is seen doing it
func _on_ciws_engaged(missile: Missile) -> void:
	for ship in _attacker().opponent.ships:
		if ship is Cruiser and ship.global_position.is_equal_approx(missile.ciws_at):
			(ship as Cruiser).track(missile)


func _on_speed_pressed() -> void:
	_set_fast(not fast)


func _on_skip_pressed() -> void:
	if playing:
		_finish(true)
