class_name Root
extends Node2D

# Who's playing: online play will join these
# SIMULATION: the AI against itself, for the balance simulator (test/sim)
enum Mode { HOT_SEAT, VS_AI, LAN, SIMULATION }

const ROW_LABELS := ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M", "N", "O"]
const FONT_SIZE := 11
const FONT := preload("res://gui/opensans.ttf")
const MINE_TEXTURE := preload("res://ships/sprites/projectiles/mine.png")
const HITMISS_TEXTURE := preload("res://gui/sprites/hitmiss.png")
const TURN_SWAP_SCENE := preload("res://gui/local_turn_swap.tscn")
const VICTORY_SCENE := preload("res://gui/victory.tscn")
const MUSIC_FADE := 2.0
# How long an "Incoming fire" toast stays, then fades
const TOAST_TIME := 1.5
const TOAST_FADE := 0.5
const INCOMING_ABILITIES: Array[String] = ["Salvo", "Nuclear Strike", "ASW Strike", "EW Strike"]
# The screen everything is laid out for, the Steam Deck's. Other shapes of
# screen widen (or heighten) the view rather than letterboxing it, and get more
# sea around the layout, which stays in the middle (`_centre()`).
const LAYOUT := Vector2(1280, 800)
const SEA_SHADER := preload("res://game/sea.gdshader")
const SEA := Color(0.04, 0.3, 0.52)
const CHANNEL := Color(0.02, 0.19, 0.35)
# How far the shallows reach out from an island's coast (px)
const SHALLOWS := 15.0
# Player 2 starts with cooldowns this long or longer a turn shorter
const HEAD_START_COOLDOWN := 3

# Set by the title screen before loading us
static var mode := Mode.HOT_SEAT
# "Replay This Game" keeps the board and both fleets across a scene reload
static var replay := {}
# Where the title screen's music was, so it carries on through setup
static var title_music_at := 0.0
# A saved game to carry on with, set by the title screen before loading us
static var loaded := {}
# The two players of a simulation (AIs with personas, or ones played from
# outside), made by the simulator (test/sim) before loading us
static var seats: Array[Player] = []
# A LAN game's connection to the other game, and whether we're its host (who
# sits as Player 1), set by the lobby before loading us
static var link: Link
static var hosting := false

var grid: Grid
var players: Array[Player] = []
# Two players taking turns at one screen, rather than one against the AI or
# across the network
var hot_seat := true
# Our seat, unless in hot-seat: the AI's opponent, or our side of a LAN game
var seat := 0
var player_up := 0
# Projectiles and other effects, drawn above the ships
var effects: Node2D
# Above the ships and effects: the hovered hex's coordinate, which they may cover
var hover_label: Node2D
# Where the last mouse event was, from the mouse or the HexCursor standing in
# for it
var pointer := Vector2.ZERO
var cursor: HexCursor
var current_turn := 0
var swapping := false
# The ship selection dialog is up
var choosing := false
# Ended early, in a LAN game: the other player left or the games fell out of
# step. Whatever was waiting on them stops there.
var over := false
# The end-of-game screen, once it's up
var end_screen: Node
# Who wants a rematch in a LAN game, and what starts it (a function so the tests,
# which play both games in one scene tree, can stand in for reloading it)
var rematch_asked := false
var rematch_wanted := false
var restart := func() -> void: get_tree().reload_current_scene()
# The board and fleets this game started with, once both players have chosen
var setup := {}
# Tells this game's saves from others', to mark them finished when it ends.
# A replay is a new game.
var game_id := 0
# Testing cheats (debug builds): V shows both fleets, C readies every ability
# of the player whose turn it is
var reveal_all := false
# No-man's-land's left and right edges (x), for the current past the board
var channel := Vector2.ZERO
# The banner as it was before we lost touch, to put back
var _banner_before := ""
var _toast_fade: Tween
# How far the water's light has moved on (seconds, paused with the game), and
# on which Ambient beat it last did
var _sea_phase := 0.0
# The islands the coast was last worked out for, and its strips
var _coast_islands: Array[Vector2i] = []
var _coast_strips: Array[Array] = []
var _sea_beat := 0

@onready var gui: GUI = $GUI
@onready var pause_menu: PauseMenu = $PauseMenu
@onready var turn_replay: TurnReplay = $TurnReplay


func _ready() -> void:
	effects = Node2D.new()
	effects.name = "Effects"
	# A saved game brings its own
	if not loaded.is_empty():
		mode = loaded.mode
	hot_seat = mode == Mode.HOT_SEAT
	match mode:
		Mode.HOT_SEAT:
			players = [LocalPlayer.new(0), LocalPlayer.new(1)]
		Mode.VS_AI:
			players = [LocalPlayer.new(0), AIPlayer.new(1)]
		Mode.SIMULATION:
			players.assign(seats)
		Mode.LAN:
			seat = 0 if hosting else 1
			var theirs := RemotePlayer.new(1 - seat, link, hosting)
			players.assign(
				[LocalPlayer.new(0), theirs] if hosting else [theirs, LocalPlayer.new(1)]
			)
			link = null
			theirs.back_in_touch.connect(_on_back_in_touch)
			theirs.gone.connect(_on_gone)
			theirs.out_of_step.connect(_on_out_of_step)
			theirs.rematch_wanted.connect(_on_rematch_wanted)
	players[0].opponent = players[1]
	players[1].opponent = players[0]
	for player in players:
		player.effects = effects
		add_child(player)
		if player is LocalPlayer:
			var local := player as LocalPlayer
			local.hot_seat = hot_seat
			local.tile_history = $TileHistory
			local.ship_shown.connect(gui.update_ship_info)
			local.buttons_changed.connect(gui.set_buttons)
			local.end_turn_holding.connect(gui.show_end_turn_hold)
			local.attacks_spent.connect($EndTurnPrompt.ask)
			local.attacks_spent.connect(gui.highlight_end_turn.bind(true))
		player.fleet_changed.connect(_update_fleets)
		player.attack_started.connect(turn_replay.begin)
		player.attack_started.connect(_on_attack_started.bind(player))
		player.attack_landed.connect(turn_replay.land)
		player.attack_resolved.connect(turn_replay.end)
		player.mine_blast.connect(turn_replay.mine_blast.bind(player))
	turn_replay.sinking_shown.connect(_update_fleets)
	turn_replay.incoming.connect(_show_incoming)
	gui.action_pressed.connect(_on_gui_action_pressed)
	$EndTurnPrompt.end_chosen.connect(_on_gui_action_pressed.bind("EndTurn"))
	add_child(effects)
	turn_replay.effects = effects
	hover_label = Node2D.new()
	add_child(hover_label)
	hover_label.draw.connect(_draw_hover_label)
	_centre()
	get_viewport().size_changed.connect(_centre)
	pointer = get_viewport().canvas_transform.affine_inverse() * get_viewport().get_mouse_position()
	material = ShaderMaterial.new()
	(material as ShaderMaterial).shader = SEA_SHADER
	cursor = HexCursor.new()
	add_child(cursor)
	$TitleMusic.play(title_music_at)
	# New Game and replays start it from the top
	title_music_at = 0.0
	play_game()


func _input(event: InputEvent) -> void:
	# Stick motion never changes the board itself (HexCursor turns the left
	# stick into mouse motion), and a Steam Deck's controls send hundreds of
	# these a second even untouched: redrawing for each kept it drawing ~11 W
	if event is InputEventJoypadMotion:
		return
	if event is InputEventMouse:
		pointer = (
			get_viewport().canvas_transform.affine_inverse() * (event as InputEventMouse).position
		)
	queue_redraw()
	hover_label.queue_redraw()


# Shifts everything on the default canvas (the board, the HUD, dialogs) so
# LAYOUT sits in the middle of the view. Input events don't get this shift, so
# whatever reads a mouse position from one takes it back off.
func _centre() -> void:
	var offset := ((get_viewport_rect().size - LAYOUT) / 2).floor()
	get_viewport().canvas_transform = Transform2D(0.0, offset)
	queue_redraw()


# What the tag over `hex` says, if it's shown at all
func hover_text(hex: Vector2i) -> String:
	if hex == Grid.OFF_GRID or swapping or choosing:
		return ""
	return ROW_LABELS[hex.y] + str(hex.x)


# The coordinate on a dark tag, readable over markers and ships
func _draw_hover_label() -> void:
	var hex := grid.get_hex_from_coords(pointer)
	var text := hover_text(hex)
	if text.is_empty():
		return
	var text_size := FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE)
	var center := grid.get_hex_center(hex)
	var tag := Rect2(center - text_size / 2, text_size).grow_individual(3, 0, 3, 0)
	hover_label.draw_rect(tag, Color(0.0, 0.0, 0.0, 0.7))
	var baseline := Vector2(tag.position.x + 3, tag.position.y + FONT.get_ascent(FONT_SIZE))
	hover_label.draw_string(
		FONT, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, Color.WHITE
	)


func _unhandled_input(event: InputEvent) -> void:
	if not OS.is_debug_build() or not event is InputEventKey:
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	var up := players[player_up]
	# Not in a LAN game: only this game's cooldowns would change, and the two
	# would no longer match
	if key.physical_keycode == KEY_C and up is LocalPlayer and up.active and mode != Mode.LAN:
		(up as LocalPlayer).ready_abilities()
	elif key.physical_keycode == KEY_V:
		reveal_all = not reveal_all
		if not reveal_all:
			for player in players:
				for ship in player.ships:
					# Ships revealed by an ability are drawn translucent
					ship.visible = player.active or ship.modulate.a < 1.0


func _process(_delta: float) -> void:
	# The water's light moves on in steps, on the Ambient beat
	if Ambient.beat() != _sea_beat:
		_sea_phase += Ambient.since(_sea_beat)
		_sea_beat = Ambient.beat()
		# A global, so every shader showing the sea keeps to the same swell
		RenderingServer.global_shader_parameter_set("sea_phase", _sea_phase)
	# Counting down to giving up on them
	if mode == Mode.LAN and players[1 - seat].link.is_quiet and not over:
		var link: Link = players[1 - seat].link
		var left := ceili(link.give_up_after - link.silence())
		$Banner/Label.text = (
			"Lost touch with %s. Waiting for them… %d:%02d"
			% [players[1 - seat].navy_name(), left / 60, left % 60]
		)
		$Banner.visible = true
	# Ships hide and show themselves all turn, so keep overriding them
	if reveal_all:
		for player in players:
			for ship in player.ships:
				ship.visible = true


func play_game() -> void:
	grid = Grid.new()
	grid.logged.connect(queue_redraw)
	for player in players:
		player.grid = grid
	# Where the current runs on past the board
	var points := grid.get_hex_points(Vector2i(Grid.NO_MANS_LAND, 0))
	var xs: Array = Array(points).map(func(point: Vector2) -> float: return point.x)
	channel = Vector2(xs.min(), xs.max())
	$TileHistory.grid = grid
	cursor.grid = grid
	turn_replay.grid = grid
	player_up = 0
	var resume := loaded
	loaded = {}
	if resume.is_empty():
		await _set_up()
		if over:
			return
		_give_head_start()
	else:
		_restore(resume)
	# A LAN game's replay would need the other player too
	pause_menu.can_replay = mode != Mode.LAN
	_update_fleets()
	_start_battle_music()
	# A resumed game starts at the swap screen of the turn it was saved in
	var resuming := not resume.is_empty()
	# Play until one player has nothing left to fight with
	while players[0].can_fight() and players[1].can_fight():
		# Saved mid-turn: the replay holds this player's own attacks so far, to
		# be shown with the rest of the turn at its end
		var carrying_on: bool = resuming and resume.phase == "turn"
		# Increment the turn counter at the start of player 1's turn
		if player_up == 0 and not resuming:
			current_turn += 1
			grid.turn = current_turn
		# Wait for the hotseat players to swap seats, except on player 1's first turn
		if hot_seat and (resuming or current_turn != 1 or player_up == 1):
			swapping = true
			# From the next player's side from here on
			_update_fleets()
			if not resuming:
				SaveGame.write(SaveGame.AUTOSAVE, save_state("swap"))
			var player := players[player_up]
			var swapper := TURN_SWAP_SCENE.instantiate()
			add_child(swapper)
			# Who's up, which a loaded game otherwise leaves unsaid
			swapper.set_heading("Pass to " + player.navy_name(), player.ensign())
			var replayable: bool = turn_replay.has_actions() and not carrying_on
			swapper.offer_replay(replayable, player.watch_replay)
			var watch: bool = await swapper.swap_done
			# The board was last drawn from the other player's side
			queue_redraw()
			if replayable:
				# Remember the choice for this player's next swap
				player.watch_replay = watch
				if watch:
					await turn_replay.play()
			swapping = false
		if not carrying_on:
			turn_replay.clear()
		# Against the AI, at the start of each of the player's turns (hot-seat
		# saves at the hand-off, and LAN games aren't saved)
		if mode == Mode.VS_AI and not resuming and players[player_up] is LocalPlayer:
			SaveGame.write(SaveGame.AUTOSAVE, save_state("swap"))
		gui.update_turn(current_turn)
		_update_fleets()
		# The AI's turn, or the other LAN player's, plays out live
		if players[player_up] is HiddenPlayer:
			turn_replay.watch(players[player_up])
		if players[player_up] is RemotePlayer:
			_banner(players[player_up].navy_name() + "'s turn")
		if carrying_on:
			# Carry on with the AP and fire actions it was saved with
			players[player_up].resume_turn()
		else:
			# A fleet down to its last few ships gives them away to this player
			players[1 - player_up].give_away()
			# Reset AP counts, decrement ability timers, etc.
			players[player_up].new_turn()
		resuming = false
		# The player emits made_move once a move has been made. This makes it
		# easy to wait for GUI input for local players, or network input if I
		# ever get around to adding network play.
		while players[player_up].has_moves():
			players[player_up].get_move()
			await players[player_up].made_move
			$EndTurnPrompt.close()
			if over:
				return
			# For hits and repairs, which don't change the fleet
			_update_fleets()
		players[player_up].finish_turn()
		gui.highlight_end_turn(false)
		_banner("")
		if turn_replay.watching != null:
			turn_replay.stop_watching()
		if players[player_up].conceded:
			break
		# Go to the next player if they can still fight
		if players[1 - player_up].can_fight():
			player_up = 1 - player_up

	over = true
	# Nothing left to carry on with, though its saves can still be loaded
	SaveGame.mark_finished(game_id)
	var winner := 0 if players[0].can_fight() else 1
	if players[player_up].conceded:
		winner = 1 - player_up
	var victory := _victory(winner)
	if players[player_up].conceded:
		victory.update_winner(winner + 1, player_up + 1)
	else:
		victory.update_winner(winner + 1)
	victory.show_stats(players, current_turn)


# The end-of-game screen, and its music: victory for whoever's at the screen
# when `winner` (a seat, or -1 if no one) is them, and in hot-seat, where
# someone at the screen always won
func _victory(winner: int) -> Node:
	# The title music, if a LAN game ended during setup
	var playing: AudioStreamPlayer = $Music if $Music.playing else $TitleMusic
	if winner == -1:
		_crossfade(playing, null)
	elif hot_seat or winner == seat:
		_crossfade(playing, $VictoryMusic)
	else:
		_crossfade(playing, $DefeatMusic)
	var victory := VICTORY_SCENE.instantiate()
	victory.names.assign(players.map(func(p: Player) -> String: return p.navy_name()))
	if not hot_seat:
		victory.names[seat] = "You"
	if mode == Mode.LAN:
		var link_now: Link = players[1 - seat].link
		victory.online = true
		victory.rematch = link_now.linked and not link_now.closed
		victory.rematch_asked.connect(_on_rematch_asked)
	add_child(victory)
	end_screen = victory
	if rematch_wanted and victory.rematch:
		victory.invited_by(players[1 - seat].navy_name())
	return victory


func _on_rematch_asked() -> void:
	rematch_asked = true
	var theirs: RemotePlayer = players[1 - seat]
	theirs.ask_rematch()
	if rematch_wanted:
		_start_rematch()
	else:
		end_screen.wait_for(theirs.navy_name())


func _on_rematch_wanted() -> void:
	rematch_wanted = true
	if rematch_asked:
		_start_rematch()
	# Else it waits for our end-of-game screen, if that isn't up yet
	elif end_screen != null:
		end_screen.invited_by(players[1 - seat].navy_name())


func _start_rematch() -> void:
	var theirs: RemotePlayer = players[1 - seat]
	theirs.keep_link = true
	link = theirs.link
	restart.call()


# Heard from them again after a blip (_process() counted it down meanwhile)
func _on_back_in_touch() -> void:
	_banner(_banner_before)


# They left, or never came back: as good as conceding
func _on_gone(left: bool) -> void:
	# Too late to concede, but a rematch is off
	if end_screen != null:
		end_screen.no_rematch(players[1 - seat].navy_name())
	elif _end_early():
		var victory := _victory(seat)
		var how := "left the game" if left else "dropped out"
		victory.update_winner(seat + 1, 2 - seat, how)
		victory.show_stats(players, current_turn)


func _on_out_of_step(why: String) -> void:
	if _end_early():
		players[1 - seat].link.close()
		var victory := _victory(-1)
		victory.say("The two games stopped matching, so this one can't go on. (%s)" % why)
		victory.show_stats(players, current_turn)


# Stops the game where it is; false if it already had
func _end_early() -> bool:
	if over:
		return false
	over = true
	_banner("")
	$EndTurnPrompt.close()
	pause_menu.close()
	if players[seat].active:
		players[seat].finish_turn()
	if turn_replay.watching != null:
		turn_replay.stop_watching()
	return true


# Ship selection and placement for both players
func _set_up() -> void:
	if mode == Mode.LAN:
		await _set_up_lan()
		return
	var selections: Array = []
	var navies: Array = []
	if not replay.is_empty():
		grid.set_islands(replay.islands)
		selections = replay.selections
		navies = replay.navies
		replay = {}
	for player in players:
		# Hand over before Player 2 sees anything of their setup
		if player.player_num == 1 and hot_seat:
			var swapper := TURN_SWAP_SCENE.instantiate()
			add_child(swapper)
			swapper.set_heading("Pass to Player 2")
			swapper.offer_replay(false, false)
			await swapper.swap_done
		if selections.size() <= player.player_num:
			choosing = true
			selections.append(await player.get_ship_selection())
			navies.append(player.navy)
			choosing = false
		player.navy = navies[player.player_num]
		await player.place_ships(selections[player.player_num])
	setup = {"islands": grid.get_islands(), "selections": selections, "navies": navies}
	# Random, and unaffected by seed()
	game_id = ResourceUID.create_id()


# Making up for moving second: Player 2's long cooldowns start a turn shorter
func _give_head_start() -> void:
	for ship: Ship in players[1].ships:
		for ability: SpecialAbility in [ship.special, ship.secondary]:
			if ability.cooldown_interval >= HEAD_START_COOLDOWN:
				ability.cooldown_current -= 1


# Both players choose and place their fleets at once, each on their own
# machine, on the host's islands
func _set_up_lan() -> void:
	var ours: LocalPlayer = players[seat]
	var theirs: RemotePlayer = players[1 - seat]
	_banner("Waiting for the " + ("guest" if hosting else "host") + "…")
	await theirs.share_islands()
	_banner("")
	var selections := [{}, {}]
	choosing = true
	selections[seat] = await ours.get_ship_selection()
	theirs.send_fleet(selections[seat])
	_banner("Waiting for the other player to choose their fleet…")
	selections[1 - seat] = await theirs.get_ship_selection()
	_banner("")
	# Chosen at once: the host keeps the navy, and the guest chooses again
	while ours.navy == theirs.navy:
		selections[seat] = await ours.get_ship_selection()
		theirs.send_fleet(selections[seat])
	choosing = false
	await ours.place_ships(selections[seat])
	theirs.send_placements()
	_banner("Waiting for " + theirs.navy_name() + " to place their ships…")
	await theirs.place_ships(selections[1 - seat])
	_banner("")
	setup = {
		"islands": grid.get_islands(),
		"selections": selections,
		"navies": [players[0].navy, players[1].navy]
	}
	game_id = ResourceUID.create_id()


# The other player's turn playing out live
func _on_attack_started(ship: Ship, kind: String, _target: Vector2i, player: Player) -> void:
	if turn_replay.watching == player:
		_show_incoming(ship, kind)


# Says what's on its way, for attacks rather than scouting and supply
func _show_incoming(ship: Ship, kind: String) -> void:
	var attack := ship.weapon
	if kind != "fire":
		attack = (ship.special if kind == "special" else ship.secondary).name
		if not attack in INCOMING_ABILITIES:
			return
	$Toast/Label.text = "Incoming fire: " + attack
	$Toast.visible = true
	$Toast.modulate.a = 1.0
	if _toast_fade != null:
		_toast_fade.kill()
	_toast_fade = create_tween()
	_toast_fade.tween_interval(TOAST_TIME)
	_toast_fade.tween_property($Toast, "modulate:a", 0.0, TOAST_FADE)
	_toast_fade.tween_callback($Toast.hide)


# What a LAN game is waiting on, if anything, over the top of the board
func _banner(text: String) -> void:
	_banner_before = text
	$Banner/Label.text = text
	$Banner.visible = not text.is_empty()


# Everything needed to carry on with this game: at the swap screen before
# `player_up`'s turn (phase "swap"), or part-way through it ("turn")
func save_state(phase: String) -> Dictionary:
	var tiles: Array[Dictionary] = []
	for x in Grid.COLUMNS:
		for y in Grid.ROWS:
			var tile := grid.tile(Vector2i(x, y))
			if not tile.history.is_empty() or tile.is_mined:
				tiles.append(
					{
						"hex": Vector2i(x, y),
						"history": tile.history.duplicate(true),
						"mined": tile.is_mined
					}
				)
	var saved: Array[Dictionary] = []
	# What the replay refers to: each player's ships, afloat then held for the
	# replay to sink, and the copies of the opponent's ships they've seen
	var fleets: Array[Array] = []
	var copies: Array[Array] = []
	for player in players:
		var held := turn_replay.held_ships(player)
		var revealed := player.temp_revealed_ships.filter(
			func(copy: Ship) -> bool: return is_instance_valid(copy)
		)
		fleets.append(player.ships + held)
		copies.append(revealed)
		(
			saved
			. append(
				{
					"attacks": player.attacks,
					"hits": player.hits,
					"fleet_size": player.fleet_size,
					"watch_replay": player.watch_replay,
					"ships": player.ships.map(SaveGame.ship_state),
					"held": held.map(SaveGame.ship_state),
					"revealed": revealed.map(SaveGame.revealed_state),
				}
			)
		)
	return {
		"phase": phase,
		"mode": mode,
		"game": game_id,
		"turn": current_turn,
		"player_up": player_up,
		"setup": setup,
		"tiles": tiles,
		"players": saved,
		"replay": turn_replay.save(fleets, copies),
	}


# Puts the board and fleets back as `data` (from save_state()) had them
func _restore(data: Dictionary) -> void:
	setup = data.setup
	game_id = data.game
	var islands: Array[Vector2i] = []
	islands.assign(setup.islands)
	grid.set_islands(islands)
	for player in players:
		player.navy = setup.navies[player.player_num]
	for saved: Dictionary in data.tiles:
		var tile := grid.tile(saved.hex)
		tile.history.assign(saved.history)
		tile.is_mined = saved.mined
	current_turn = data.turn
	grid.turn = current_turn
	player_up = data.player_up
	# As it reads at this swap in a game played through: the turn last played,
	# which at Player 1's hand-off is the one before
	gui.update_turn(current_turn - 1 if data.phase == "swap" and player_up == 0 else current_turn)
	var fleets: Array[Array] = []
	for player in players:
		var saved: Dictionary = data.players[player.player_num]
		player.attacks = saved.attacks
		player.hits = saved.hits
		player.fleet_size = saved.fleet_size
		player.watch_replay = saved.watch_replay
		for state: Dictionary in saved.ships:
			var ship := SaveGame.restore_ship(state, player)
			# Saved mid-turn, the opponent's ships we'd revealed stay revealed
			var revealed: bool = (
				data.phase == "turn" and player.player_num != player_up and state.shown
			)
			ship.visible = revealed
			if revealed:
				ship.modulate = Color(1.0, 1.0, 1.0, 0.8)
			player.ships.append(ship)
		var fleet: Array[Ship] = player.ships.duplicate()
		for state: Dictionary in saved.held:
			var ship := SaveGame.restore_ship(state, player)
			ship.sunk = true
			ship.held = true
			ship.visible = false
			fleet.append(ship)
		fleets.append(fleet)
		for state: Dictionary in saved.revealed:
			player.temp_revealed_ships.append(SaveGame.restore_revealed(state))
	turn_replay.restore(data.replay, players, fleets)


# From the title music to the battle music as the first turn starts
func _start_battle_music() -> void:
	_crossfade($TitleMusic, $Music)


# Fades `from` out and `to` (if any) in from the start
func _crossfade(from: AudioStreamPlayer, to: AudioStreamPlayer) -> void:
	var fade := create_tween().set_parallel()
	if to != null:
		var volume := to.volume_db
		to.volume_db = -60.0
		to.play()
		fade.tween_property(to, "volume_db", volume, MUSIC_FADE)
	fade.tween_property(from, "volume_db", -60.0, MUSIC_FADE)
	fade.chain().tween_callback(from.stop)


func _update_fleets() -> void:
	# Ships sunk last turn still count until the replay shows them sinking
	var seat := viewer()
	var ours: Array[Ship] = players[seat].ships.duplicate()
	ours.append_array(turn_replay.held_ships(players[seat]))
	# Our damage is part of what the replay shows
	gui.update_fleets(ours, players[1 - seat].ships, not swapping)
	gui.set_flags(players[seat].ensign(), players[1 - seat].ensign())


# Whose side of the game the screen shows: whoever's turn it is in hot-seat,
# otherwise always the local player's
func viewer() -> int:
	return player_up if hot_seat else seat


# Only mid-turn, when it's clear who's at the screen (not during setup, swaps
# or replays), and not with a shot in the air, which would land after the end
func _on_pause_menu_opened() -> void:
	var player := players[player_up]
	var mid_turn := player is LocalPlayer and player.active and not player.animation_playing
	pause_menu.can_concede = mid_turn
	pause_menu.can_save = mid_turn and mode != Mode.LAN


func _on_gui_action_pressed(action: String) -> void:
	var player := players[player_up]
	if player is LocalPlayer:
		(player as LocalPlayer).press(action)


func _on_pause_menu_save_requested(slot: String) -> void:
	SaveGame.write(slot, save_state("turn"))


func _on_pause_menu_concede_requested() -> void:
	pause_menu.close()
	players[player_up].concede()


func _on_pause_menu_replay_requested() -> void:
	replay = setup
	get_tree().reload_current_scene()


func get_ship_at_hex(hex: Vector2i) -> Ship:
	for player in players:
		var ship := player.get_ship_at_hex(hex)
		if ship != null:
			return ship
	return null


func _draw() -> void:
	var mouse_hex := grid.get_hex_from_coords(pointer)
	var hover_hexes := players[viewer()].get_hover_hexes(mouse_hex)
	var selected_hexes: Array[Vector2i] = []
	var selected_center := Grid.OFF_GRID
	var selected := players[viewer()].selected_ship
	if selected != null:
		selected_hexes = selected.get_occupied_hexes()
		selected_center = selected_hexes[selected.len_aft]
	var row_step := grid.hex_size / sqrt(3)
	# Open sea all around the board, so the waves run on past its edge, and
	# the current with them. A UV of (1, 0) is how the sea shader knows the
	# current; draw_rect() would give it UVs of its own.
	var view := get_viewport().canvas_transform.affine_inverse() * get_viewport_rect()
	var still := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	var flowing := PackedVector2Array([Vector2.RIGHT, Vector2.RIGHT, Vector2.RIGHT, Vector2.RIGHT])
	draw_colored_polygon(_corners(view), SEA, still)
	var current := Rect2(channel.x, view.position.y, channel.y - channel.x, view.size.y)
	draw_colored_polygon(_corners(current), CHANNEL, flowing)
	for x in Grid.COLUMNS:
		for y in Grid.ROWS:
			var hex := Vector2i(x, y)
			var tile := grid.tile(hex)
			var points := grid.get_hex_points(hex)
			var uvs := PackedVector2Array()
			uvs.resize(points.size())
			uvs.fill(Vector2.RIGHT if tile.no_mans_land else Vector2.ZERO)
			draw_polygon(
				points,
				PackedColorArray(
					[hex_color(hex, tile, hover_hexes, selected_hexes, selected_center)]
				),
				uvs
			)
	# The shallows, over the water's fill but under the grid: in the colour of
	# the hex beneath, and with a UV of (0.5, how far out) for the sea shader,
	# or (0.4, how far out) where the coast faces no-man's-land's deep water
	for strip in _coast():
		var under: Vector2i = strip[1]
		var color := SEA
		var kind := 0.5
		if under != Grid.OFF_GRID:
			color = hex_color(under, grid.tile(under), hover_hexes, selected_hexes, selected_center)
			if grid.tile(under).no_mans_land:
				kind = 0.4
		var uvs := PackedVector2Array(
			[Vector2(kind, 0), Vector2(kind, 0), Vector2(kind, 1), Vector2(kind, 1)]
		)
		draw_colored_polygon(strip[0], color, uvs)

	for x in Grid.COLUMNS:
		# Column labels, highlighted under the mouse
		# Centered across the hex's width, so wider numbers don't drift right
		var label_pos := grid.get_hex_center(Vector2i(x, 0)) - Vector2(grid.hex_size / 2, row_step)
		if x % 2 != 0:
			label_pos.y -= row_step * 0.75
		var label_color := Color.RED if mouse_hex.x == x and current_turn != 0 else Color.WHITE
		draw_string(
			FONT,
			label_pos,
			str(x),
			HORIZONTAL_ALIGNMENT_CENTER,
			grid.hex_size,
			FONT_SIZE,
			label_color
		)

		for y in Grid.ROWS:
			var hex := Vector2i(x, y)
			var tile := grid.tile(hex)
			# Row labels on both sides
			if x == 0:
				var left := (
					grid.get_hex_center(Vector2i(0, y))
					- Vector2(grid.hex_size * 0.75, -row_step / 2)
				)
				var right := (
					grid.get_hex_center(Vector2i(Grid.COLUMNS - 1, y))
					+ Vector2(grid.hex_size * 0.6, row_step / 2)
				)
				var row_color := (
					Color(0.7, 0.0, 0.0) if mouse_hex.y == y and current_turn != 0 else Color.WHITE
				)
				draw_string(
					FONT, left, ROW_LABELS[y], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, row_color
				)
				draw_string(
					FONT, right, ROW_LABELS[y], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, row_color
				)

			# Border, faint over the water so the waves run on across it
			var points := grid.get_hex_points(hex)
			points.append(points[0])
			draw_polyline(points, Color(0.0, 0.08, 0.16, 0.45))

			draw_string(
				FONT,
				grid.get_hex_center(hex) + Vector2(-grid.hex_size / 2, grid.hex_size / 12),
				ROW_LABELS[y] + str(x),
				HORIZONTAL_ALIGNMENT_CENTER,
				grid.hex_size,
				FONT_SIZE,
				Color.BLACK if tile.island else Color(0.85, 0.92, 1.0, 0.55)
			)

			# Hit/miss markers on the opponent's grid, fading out over turns. Over
			# the label, which a miss's ring goes around.
			if grid.side_of(hex) == 1 - viewer():
				draw_markers(hex, tile)


# A strip of the water beside each island edge that faces it, reaching out
# SHALLOWS px, with the hex it lies in (OFF_GRID past the board). Worked out
# again only when the islands change.
func _coast() -> Array[Array]:
	var islands := grid.get_islands()
	if islands == _coast_islands:
		return _coast_strips
	_coast_islands = islands
	_coast_strips.clear()
	var reach := 1.0 + SHALLOWS / (grid.hex_size / 4 * sqrt(3))
	var centers := islands.map(grid.get_hex_center)
	for island in islands:
		var center := grid.get_hex_center(island)
		var corners := grid.get_hex_points(island)
		for i in 6:
			var a := corners[i]
			var b := corners[(i + 1) % 6]
			# The next hex's center, across this edge
			var beyond := center + ((a + b) / 2 - center) * 2
			if centers.any(func(c: Vector2) -> bool: return c.distance_to(beyond) < 1.0):
				continue
			var strip := PackedVector2Array(
				[a, b, center + (b - center) * reach, center + (a - center) * reach]
			)
			_coast_strips.append([strip, grid.get_hex_from_coords(beyond)])
	return _coast_strips


func _corners(rect: Rect2) -> PackedVector2Array:
	return PackedVector2Array(
		[
			rect.position,
			Vector2(rect.end.x, rect.position.y),
			rect.end,
			Vector2(rect.position.x, rect.end.y)
		]
	)


func hex_color(
	hex: Vector2i,
	tile: Tile,
	hover_hexes: Array[Vector2i],
	selected_hexes: Array[Vector2i],
	selected_center: Vector2i
) -> Color:
	if hover_hexes.has(hex) and current_turn != 0:
		# Darker on the opponent's grid
		if grid.side_of(hex) == viewer():
			return Color(0.8, 0.5, 0.25) if tile.island else Color(0.0, 0.3, 0.9)
		return Color(0.47, 0.27, 0.14) if tile.island else Color(0.0, 0.13, 0.3)
	if hex == selected_center and not swapping:
		return Color(0.7, 0.42, 0.2) if tile.island else Color(0.0, 0.3, 0.9)
	if selected_hexes.has(hex) and not swapping:
		return Color(0.0, 0.4, 0.9)
	if tile.island:
		return Color(1.0, 0.67, 0.5)
	return CHANNEL if tile.no_mans_land else SEA


func draw_markers(hex: Vector2i, tile: Tile) -> void:
	var center := grid.get_hex_center(hex)
	var last_event := tile.get_last_event()
	if not last_event.is_empty():
		var alpha := maxf(1.0 - (current_turn - last_event[0]) / 10.0, 0.0)
		var event: String = last_event[1]
		# Shapes as well as colours, for colour-blind players: an outlined red dot
		# with a cross for a hit, a ring around the label for a miss, an outlined
		# black dot when sunk, an amber diamond for a contact
		if event == "Hit":
			draw_circle(center, 11, Color(0.0, 0.0, 0.0, alpha))
			draw_circle(center, 10, Color(1.0, 0.0, 0.0, alpha))
			var cross := Color(1.0, 1.0, 1.0, alpha)
			draw_line(center + Vector2(-5, -5), center + Vector2(5, 5), cross, 2.5, true)
			draw_line(center + Vector2(-5, 5), center + Vector2(5, -5), cross, 2.5, true)
		elif event in ["Miss", "Miss (ASW Strike)", "Miss (Nuclear Strike)", "Miss (Salvo)"]:
			draw_circle(center, 14, Color(1.0, 1.0, 1.0, alpha), false, 3.0, true)
		elif event == "Sunk":
			draw_circle(center, 12, Color(1.0, 1.0, 1.0, alpha))
			draw_circle(center, 10, Color(0.0, 0.0, 0.0, alpha))
		elif event == "Contact":
			var corners := PackedVector2Array()
			for corner: Vector2 in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
				corners.append(center + corner * 13)
			corners.append(corners[0])
			draw_polyline(corners, Color(1.0, 0.75, 0.2, alpha), 2.5)
		elif event.begins_with("Miss ("):
			# Mixed marker when a potential hit was blocked by an ability
			draw_texture(
				HITMISS_TEXTURE,
				center - HITMISS_TEXTURE.get_size() / 2,
				Color(1.0, 1.0, 1.0, alpha)
			)
	if tile.is_mined:
		draw_texture(MINE_TEXTURE, center - MINE_TEXTURE.get_size() / 2, Color(0.0, 0.0, 0.0, 0.5))
