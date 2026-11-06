extends GutTest
# Once no ship can attack, the player's asked whether to end the turn

const ROOT_SCENE := preload("res://game/root.tscn")
const GameDriver := preload("res://test/game_driver.gd")

var game: Root
var driver: GameDriver
var prompt: Node


func before_each() -> void:
	get_node("/root/GutRunner/GutLayer").visible = false
	game = add_child_autofree(ROOT_SCENE.instantiate())
	driver = GameDriver.new(game)
	driver.prepare_board()
	await driver.start_game()
	prompt = game.get_node("EndTurnPrompt")


func after_each() -> void:
	get_node("/root/GutRunner/GutLayer").visible = true


# Every attack spent, with one ship still able to move
func spend_attacks() -> Ship:
	var mover: Ship = game.players[0].ships[0]
	for ship: Ship in game.players[0].ships:
		ship.fire_remaining = 0
		ship.special.cooldown_current = 9
		ship.secondary.cooldown_current = 9
		if ship != mover:
			ship.ap = 0
	return mover


func test_not_asked_while_a_ship_can_attack() -> void:
	game.players[0].get_move()
	assert_false(prompt.visible)


func test_asked_when_only_moves_remain() -> void:
	spend_attacks()
	game.players[0].get_move()
	assert_true(prompt.visible)
	assert_ne(game.gui.find_child("EndTurn").modulate, Color.WHITE, "End Turn lights up")


func test_keep_moving_closes_it_for_the_turn() -> void:
	spend_attacks()
	game.players[0].get_move()
	driver.press(prompt.get_node("Row/KeepMoving"))
	assert_false(prompt.visible)
	game.players[0].get_move()
	assert_false(prompt.visible, "asked only once a turn")


func test_end_turn_ends_it() -> void:
	spend_attacks()
	game.players[0].get_move()
	watch_signals(game.players[0])
	driver.press(prompt.get_node("Row/EndTurn"))
	await wait_process_frames(1)
	assert_signal_emitted(game.players[0], "made_move")
	assert_eq(game.gui.find_child("EndTurn").modulate, Color.WHITE, "and the light goes out")
