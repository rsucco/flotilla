extends GutTest
# Lay Mine from the README: what sets a mine off and what it does, and the
# helicopter that drops it

const ROOT_SCENE := preload("res://game/root.tscn")

var game: Root
var p0: LocalPlayer
var p1: LocalPlayer


func before_each() -> void:
	game = add_child_autofree(ROOT_SCENE.instantiate())
	p0 = game.players[0]
	p1 = game.players[1]
	for column: Array in game.grid.tiles:
		for tile: Tile in column:
			tile.island = false


func spawn(player: Player, type: String, hex: Vector2i, dir: int = 0) -> Ship:
	var ship: Ship = load("res://ships/" + type + ".tscn").instantiate()
	player.adopt(ship)
	ship.set_grid_position(hex, dir)
	player.ships.append(ship)
	return ship


func remove(ship: Ship) -> void:
	ship.player.ships.erase(ship)
	ship.queue_free()


func test_a_mine_always_finds_an_undamaged_hex() -> void:
	game.grid.dice.reseed(1)
	for i in 20:
		var ship: Ship = spawn(p1, "destroyer", Vector2i(22, 7))
		ship.hit_hexes = [true, false, true]
		game.grid.tile(ship.hex).is_mined = true
		ship.check_for_mine()
		assert_true(ship.sunk, "the last whole hex took it")
		remove(ship)


func test_a_fleet_that_has_lost_makes_no_more_moves() -> void:
	spawn(p0, "cruiser", Vector2i(5, 7))
	spawn(p1, "supply_tender", Vector2i(22, 7))
	assert_false(p1.has_moves())


func test_a_ship_starting_its_turn_on_a_mine_is_safe_until_it_moves() -> void:
	var ship: Ship = spawn(p1, "destroyer", Vector2i(22, 7))
	var tile: Tile = game.grid.tile(ship.hex)
	tile.is_mined = true
	p1.new_turn()
	assert_false(ship.hit_hexes.has(true))
	assert_true(tile.is_mined)


func test_a_long_frame_cant_carry_the_helicopter_past_its_drop() -> void:
	var destroyer: Destroyer = spawn(p0, "destroyer", Vector2i(5, 7))
	watch_signals(destroyer.sh60)
	destroyer.sh60.mine(Vector2i(25, 7))
	# Spun up, then one frame that goes most of the way there and past it
	destroyer.sh60.rotor_speed = SH60.FLYING_ROTOR_SPEED
	var to_target: float = destroyer.sh60.path.curve.get_baked_length() / 2.0
	destroyer.sh60._process((to_target + 100) / SH60.SPEED)
	assert_signal_emitted(destroyer.sh60, "done")


func test_a_cloaked_destroyer_circles_instead_of_showing_where_its_mine_goes() -> void:
	var destroyer: Destroyer = spawn(p0, "destroyer", Vector2i(5, 7))
	destroyer.cloaked = true
	destroyer.use_secondary(Vector2i(28, 2))
	assert_true(destroyer.sh60.patrolling, "circling")
	var mine_at := destroyer.sh60.to_local(game.grid.get_hex_center(Vector2i(28, 2)))
	var path: Curve2D = destroyer.sh60.path.curve
	for i in path.point_count:
		assert_gt(path.get_point_position(i).distance_to(mine_at), 100.0, "stays away")


func test_a_long_frame_cant_strand_a_depth_charge_past_its_target() -> void:
	var destroyer: Destroyer = spawn(p0, "destroyer", Vector2i(5, 7))
	watch_signals(destroyer.sh60)
	destroyer.sh60.bomb(Vector2i(25, 7))
	destroyer.sh60.rotor_speed = SH60.FLYING_ROTOR_SPEED
	var to_target: float = destroyer.sh60.path.curve.get_baked_length() / 2.0
	destroyer.sh60._process((to_target + 100) / SH60.SPEED)
	await wait_process_frames(2)
	assert_signal_emitted(destroyer.sh60, "done")
