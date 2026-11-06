extends GutTest
# Lay Mine from the README: what sets a mine off, and what it does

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
