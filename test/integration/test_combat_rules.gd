extends GutTest
# Ship rules from the README, exercised against the real game scene

const ROOT_SCENE := preload("res://game/root.tscn")
const Timed := preload("res://test/timed.gd")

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


func spawn_battery(player: Player, hex: Vector2i) -> CoastalBattery:
	game.grid.tile(hex).island = true
	return spawn(player, "coastal_battery", hex)


# Immobilization: only when more than 50% damaged


func test_three_hex_ship_mobile_after_one_hit() -> void:
	var ship := spawn(p0, "destroyer", Vector2i(5, 5))
	ship.hit_hexes = [true, false, false]
	assert_false(ship.is_immobilized())


func test_three_hex_ship_immobilized_after_two_hits() -> void:
	var ship := spawn(p0, "destroyer", Vector2i(5, 5))
	ship.hit_hexes = [true, true, false]
	assert_true(ship.is_immobilized())


func test_battleship_immobilized_only_after_three_hits() -> void:
	var ship := spawn(p0, "battleship", Vector2i(5, 5))
	ship.hit_hexes = [true, true, false, false]
	assert_false(ship.is_immobilized())
	ship.hit_hexes = [true, true, true, false]
	assert_true(ship.is_immobilized())


# Corvette: Fragile


func test_corvette_no_effect_hit_never_sinks() -> void:
	for i in 50:
		var ship := spawn(p1, "corvette", Vector2i(20, 5))
		ship.hit_hexes = [true, false]
		ship.hit(ship.get_occupied_hexes()[0], ship)
		assert_false(ship.sunk, "hit on an already-damaged hex")
		remove(ship)


func test_corvette_sinks_once_when_both_hexes_hit() -> void:
	var ship := spawn(p1, "corvette", Vector2i(20, 5))
	var hexes := ship.get_occupied_hexes()
	ship.hit_hexes = [true, false]
	ship.hit(hexes[1], ship)
	var sunk_events := game.grid.tile(hexes[1]).history.filter(
		func(e: Array) -> bool: return e[1].begins_with("Sunk")
	)
	assert_true(ship.sunk)
	assert_eq(sunk_events.size(), 1)


func test_strikes_log_a_ship_they_sink_as_sunk_on_every_hex() -> void:
	for attacker: String in ["submarine", "battleship"]:
		var from := spawn(p0, attacker, Vector2i(5, 7))
		for i in 10:
			var corvette := spawn(p1, "corvette", Vector2i(20, 5))
			var hexes := corvette.get_occupied_hexes()
			# Off the corvette, next to both its hexes
			var center := Vector2i(21, 5)
			assert_true(game.grid.get_all_hex_neighbors(center).has(hexes[0]))
			assert_true(game.grid.get_all_hex_neighbors(center).has(hexes[1]))
			p1.receive_special(center, from)
			for h in hexes:
				var last: String = game.grid.tile(h).history[-1][1]
				assert_true(last.begins_with("Sunk"), "%s: %s at %s" % [from.special.name, last, h])
				game.grid.tile(h).history.clear()
			if not corvette.sunk:
				remove(corvette)
		remove(from)


# README: tenders don't count toward the last two, or give themselves away
func test_tenders_neither_count_nor_give_themselves_away() -> void:
	var destroyer := spawn(p1, "destroyer", Vector2i(17, 2))
	var tender := spawn(p1, "supply_tender", Vector2i(28, 12))
	var other := spawn(p1, "supply_tender", Vector2i(28, 8))
	p1.give_away()
	var contacts := _logged("Contact")
	assert_true(destroyer.get_occupied_hexes().any(func(h: Vector2i) -> bool: return h in contacts))
	for ship: Ship in [tender, other]:
		for h in ship.get_occupied_hexes():
			assert_false(h in contacts, "no contact on a tender")


# Battleship: Salvo


# README: Salvo damages what it hits, and nothing more
func test_salvo_on_damaged_battery_is_normal_hit() -> void:
	var battery := spawn_battery(p1, Vector2i(22, 7))
	battery.hp = 4
	p1.receive_special(Vector2i(22, 7), spawn(p0, "battleship", Vector2i(5, 7)))
	assert_false(battery.sunk)
	assert_eq(battery.hp, 3)


func test_destroyed_battery_logged_as_destroyed() -> void:
	var battery := spawn_battery(p1, Vector2i(22, 7))
	battery.hp = 1
	battery.hit(battery.hex, battery)
	var tile := game.grid.tile(battery.hex)
	assert_eq(tile.history[-1][1], "Destroyed, Coastal Battery I")
	assert_eq(tile.get_last_event()[1], "Sunk", "marked like a sinking")


func test_salvo_on_undamaged_battery_is_normal_hit() -> void:
	var battery := spawn_battery(p1, Vector2i(22, 7))
	p1.receive_special(Vector2i(22, 7), spawn(p0, "battleship", Vector2i(5, 7)))
	assert_false(battery.sunk)
	assert_eq(battery.hp, CoastalBattery.MAX_HP - 1)


func test_salvo_miss_splashes_every_shell() -> void:
	var splashes: Array[CPUParticles2D] = []
	game.effects.child_entered_tree.connect(
		func(node: Node) -> void:
			if node is CPUParticles2D and node.emission_shape == CPUParticles2D.EMISSION_SHAPE_RING:
				splashes.append(node)
	)
	var battleship := spawn(p0, "battleship", Vector2i(5, 7))
	battleship.ap = 2
	# Resolved right after the animation, as LocalPlayer does
	await Timed.finish(battleship.use_special.bind(Vector2i(22, 7)))
	p1.receive_special(Vector2i(22, 7), battleship)
	await wait_seconds(0.5)
	# Four turrets, two barrels each
	assert_eq(splashes.size(), 8)


# Cruiser: EW Strike (Missile Defense is in test_ciws.gd)


func test_ew_strike_jams_carrier_for_one_turn() -> void:
	var carrier := spawn(p1, "carrier", Vector2i(22, 7))
	p1.receive_special(Vector2i(22, 7), spawn(p0, "cruiser", Vector2i(5, 7)))
	p1.new_turn()
	assert_eq(carrier.fire_remaining, 0, "jammed this turn")
	p1.finish_turn()
	p1.new_turn()
	assert_eq(carrier.fire_remaining, 2, "recovered next turn")


func test_ew_strike_out_of_range_not_jammed() -> void:
	var destroyer := spawn(p1, "destroyer", Vector2i(25, 3))
	p1.receive_special(Vector2i(22, 7), spawn(p0, "cruiser", Vector2i(5, 7)))
	p1.new_turn()
	assert_eq(destroyer.fire_remaining, 1)


# Submarine: Sonar Pulse


func test_sonar_pulse_reveals_ship_on_center_hex() -> void:
	var target := spawn(p1, "destroyer", Vector2i(22, 7))
	target.visible = false
	p1.receive_special(Vector2i(22, 7), spawn(p0, "submarine", Vector2i(5, 7)), true)
	assert_true(target.visible)
	p1.finish_turn()
	# Its revealed copy is freed at the end of the frame
	await wait_process_frames(1)


# README: Sonar Pulse gives away the submarine's rough position, a patch of
# nineteen hexes that includes one of its own, but not the submarine itself
func test_sonar_pulse_gives_away_a_patch_around_the_submarine() -> void:
	game.grid.dice.reseed(1)
	var sub := spawn(p0, "submarine", Vector2i(6, 7))
	p1.receive_special(Vector2i(22, 7), sub, true)
	var patch := _logged("Submarine used Sonar Pulse")
	assert_eq(patch.size(), 19)
	assert_true(sub.get_occupied_hexes().any(func(h: Vector2i) -> bool: return h in patch))
	assert_true(p1.temp_revealed_ships.is_empty(), "no copy of it shown")


# README: a fleet down to its last two armed ships gives each away at the start
# of each of its opponent's turns, on a patch of nineteen hexes
func test_the_last_two_ships_give_themselves_away() -> void:
	game.grid.dice.reseed(1)
	var destroyer := spawn(p1, "destroyer", Vector2i(22, 7))
	var sub := spawn(p1, "submarine", Vector2i(26, 3))
	var corvette := spawn(p1, "corvette", Vector2i(20, 12))
	p1.give_away()
	assert_true(_logged("Contact").is_empty(), "three ships can still hide")
	remove(corvette)
	p1.give_away()
	var contacts := _logged("Contact")
	for ship: Ship in [destroyer, sub]:
		assert_true(ship.get_occupied_hexes().any(func(h: Vector2i) -> bool: return h in contacts))
	# The two patches, which may overlap
	assert_between(contacts.size(), 19, 38)
	game.grid.dice.reseed(1)
	var first := contacts.duplicate()
	_clear_history()
	p1.give_away()
	assert_eq(_logged("Contact"), first, "rolled on the dice, as a rule")


func _logged(event: String) -> Array[Vector2i]:
	var hexes: Array[Vector2i] = []
	for x in Grid.COLUMNS:
		for y in Grid.ROWS:
			for entry: Array in game.grid.tile(Vector2i(x, y)).history:
				if entry[1] == event and not hexes.has(Vector2i(x, y)):
					hexes.append(Vector2i(x, y))
	return hexes


func _clear_history() -> void:
	for column: Array in game.grid.tiles:
		for tile: Tile in column:
			tile.history.clear()


# Coastal Battery: Stationary drawback


func test_battery_reveals_itself_when_firing() -> void:
	var battery := spawn_battery(p0, Vector2i(5, 7))
	battery.ap = 2
	battery.fire_remaining = 1
	battery.fire(Vector2i(22, 7))
	assert_eq(p1.temp_revealed_ships.size(), 1)
	assert_eq(game.grid.tile(Vector2i(5, 7)).history[-1][1], "Coastal Battery I revealed by firing")
	p1.finish_turn()
	# Its revealed copy is freed at the end of the frame
	await wait_process_frames(1)


func test_battery_hp_bar_reads_level_and_its_copy_shows_damage() -> void:
	var battery := spawn_battery(p0, Vector2i(5, 7))
	battery.set_grid_position(Vector2i(5, 7), 120)
	assert_almost_eq(battery.hp_bar.get_global_transform().get_rotation(), 0.0, 0.001, "level")
	var under := battery.global_position + Vector2(0, 19.5)
	assert_almost_eq(battery.hp_bar.get_global_rect().get_center(), under, Vector2.ONE, "below")
	battery.ap = 2
	battery.fire_remaining = 1
	battery.fire(Vector2i(22, 7))
	var copy: Ship = p1.temp_revealed_ships[0]
	battery.hit(battery.hex, null)
	assert_eq(
		(copy.get_node("HPBar") as ProgressBar).value,
		CoastalBattery.MAX_HP - 1.0,
		"the copy shows the hit"
	)
	var saved := SaveGame.restore_revealed(SaveGame.revealed_state(copy))
	assert_eq(
		(saved.get_node("HPBar") as ProgressBar).value,
		CoastalBattery.MAX_HP - 1.0,
		"and keeps it when saved"
	)
	saved.free()
	p1.finish_turn()
	await wait_process_frames(1)


func test_battery_sinks_cleanly() -> void:
	# Its sink sound ends before the fade does, freeing the sound player first
	var battery := spawn_battery(p0, Vector2i(5, 7))
	battery.held = true
	await Timed.finish(battery.sink_effect)
	assert_false(battery.visible)


# Destroyer: Lay Mine


func test_mines_hit_a_random_hex() -> void:
	seed(1)
	game.grid.dice.reseed(1)
	var hit_indexes := {}
	for i in 60:
		var ship := spawn(p1, "battleship", Vector2i(22, 7))
		game.grid.tile(ship.hex).is_mined = true
		ship.check_for_mine()
		hit_indexes[ship.hit_hexes.find(true)] = true
		remove(ship)
	# -1 means the armor blocked it; any of the 4 hexes can take the hit
	hit_indexes.erase(-1)
	assert_eq(hit_indexes.size(), 4)


# Supply Tender: UNREP


func ready_tender() -> SupplyTender:
	var tender: SupplyTender = spawn(p0, "supply_tender", Vector2i(5, 7))
	tender.ap = 4
	tender.special.cooldown_current = 0
	return tender


func click(player: LocalPlayer, hex: Vector2i) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = game.get_viewport().canvas_transform * game.grid.get_hex_center(hex)
	player._unhandled_input(event)


func test_unrep_unavailable_with_nothing_in_reach() -> void:
	var tender := ready_tender()
	spawn(p0, "destroyer", Vector2i(10, 7))
	assert_false(tender.can_special())


func test_unrep_heals_only_the_clicked_ship() -> void:
	var tender := ready_tender()
	tender.hit_hexes = [true, false, false]
	var target := spawn(p0, "destroyer", Vector2i(6, 7))
	target.hit_hexes = [true, true, false]
	var other := spawn(p0, "destroyer", Vector2i(4, 7))
	other.hit_hexes = [true, false, false]
	p0.active = true
	p0.selected_ship = tender
	p0._aim_special()
	click(p0, tender.hex)
	assert_true(tender.can_special(), "clicking the tender itself does nothing")
	click(p0, target.hex)
	assert_false(target.hit_hexes.has(true), "clicked ship fully healed")
	assert_true(other.hit_hexes.has(true), "other adjacent ship untouched")
	assert_true(tender.hit_hexes.has(true), "tender doesn't heal itself")


func test_unrep_restores_battery_hp() -> void:
	var tender := ready_tender()
	var battery := spawn_battery(p0, Vector2i(6, 7))
	battery.hp = 2
	tender.use_special(battery.hex)
	assert_eq(battery.hp, CoastalBattery.MAX_HP)


# README: a fleet with no armed ships left (only supply tenders) has lost
func test_a_fleet_of_only_tenders_has_lost() -> void:
	var destroyer := spawn(p0, "destroyer", Vector2i(5, 7))
	var tender := spawn(p1, "supply_tender", Vector2i(22, 7))
	destroyer.ap = 4
	assert_false(p1.can_fight(), "a tender has no weapon")
	assert_true(p0.can_fight())
	assert_false(p0.has_moves(), "nothing left to fight")
	spawn(p1, "corvette", Vector2i(25, 3))
	assert_true(p1.can_fight(), "a corvette can")
	assert_true(p0.has_moves())
	remove(tender)
