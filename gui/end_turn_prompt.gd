extends PanelContainer
# Asks whether to end the turn once no ship can attack. It doesn't stop play:
# any move the player makes instead answers it.

signal end_chosen

@onready var keep_moving: Button = $Row/KeepMoving


func _ready() -> void:
	($Row/EndTurn as Button).pressed.connect(
		func() -> void:
			close()
			end_chosen.emit()
	)
	keep_moving.pressed.connect(close)


func _input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


func ask() -> void:
	visible = true
	# The safe answer first
	keep_moving.grab_focus(true)


func close() -> void:
	if visible:
		visible = false
		get_viewport().gui_release_focus()
