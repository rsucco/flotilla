extends PanelContainer

# Emitted with {node name: count} when the player confirms; `navy` is set by then
signal confirmed(counts: Dictionary)

const POINTS_BUDGET := 25
const MAX_PER_TYPE := 5
const MAX_BATTERIES := 3

# Keyed by node name under SelectionGrid
const POINT_VALUES := {
	"CoastalBattery": 2,
	"Corvette": 2,
	"Destroyer": 3,
	"Cruiser": 3,
	"Submarine": 3,
	"SupplyTender": 3,
	"Battleship": 4,
	"Carrier": 5,
}

var selected_count := {}
var island_tiles := 0
var used_points := 0
var pending: Callable
# Each ship type's details, read from the ship itself
var details := {}
# The navy chosen (a Navies key), and the opponent's, which we can't have (set
# before adding us)
var navy := ""
var taken := ""

@onready var grid: GridContainer = $VBoxContainer/Body/SelectionGrid


func _ready() -> void:
	# Our parent (the player) isn't a Control, so anchors can't centre us. On
	# the screen's middle, less the shift Root gives the canvas.
	resized.connect(
		func() -> void:
			var view := get_viewport().canvas_transform.affine_inverse() * get_viewport_rect()
			position = view.get_center() - size / 2
	)
	for ship_type: String in POINT_VALUES:
		selected_count[ship_type] = 0
		label(ship_type).text += " (" + str(POINT_VALUES[ship_type]) + " Points)"
		details[ship_type] = _describe(ship_type)
		# Tapping too, since touch screens have no hover
		var card: Control = grid.get_node(ship_type)
		card.mouse_entered.connect(_show_details.bind(ship_type))
		card.gui_input.connect(
			func(event: InputEvent) -> void:
				if event is InputEventMouseButton and event.pressed:
					_show_details(ship_type)
		)
	# Each slider's limit, rather than whatever the scene was saved with
	_on_CountSlider_value_changed(0.0)
	var flags := ButtonGroup.new()
	for key: String in Navies.ALL:
		var flag := Button.new()
		flag.name = key
		flag.icon = Navies.ensign(key)
		flag.tooltip_text = Navies.ALL[key].name
		flag.toggle_mode = true
		flag.button_group = flags
		flag.disabled = key == taken
		_style_flag(flag)
		flag.toggled.connect(
			func(on: bool) -> void:
				if on:
					navy = key
					_name_navy(key)
		)
		# The name follows the mouse or the controller's focus, then goes back
		# to the navy chosen
		flag.mouse_entered.connect(_name_navy.bind(key))
		flag.focus_entered.connect(_name_navy.bind(key))
		flag.mouse_exited.connect(func() -> void: _name_navy(navy))
		flag.focus_exited.connect(func() -> void: _name_navy(navy))
		$VBoxContainer/Navies.add_child(flag)
	# Start on any navy that's free
	var free := Navies.ALL.keys().filter(func(key: String) -> bool: return key != taken)
	var flag: Button = $VBoxContainer/Navies.get_node(free.pick_random())
	flag.button_pressed = true
	flag.grab_focus(true)


func _name_navy(key: String) -> void:
	var text: String = Navies.ALL[key].name if key != "" else ""
	$VBoxContainer/NavyName.text = text + (" (taken)" if key == taken else "")


# The chosen flag sits on a lit plate, at full colour; the others are dimmed
# until the mouse or the focus is on them, which ring them as any button
func _style_flag(flag: Button) -> void:
	var chosen := StyleBoxFlat.new()
	chosen.bg_color = Color(0.122, 0.714, 0.788, 0.45)
	chosen.border_color = Color(0.749, 0.965, 0.984)
	chosen.set_border_width_all(3)
	chosen.set_content_margin_all(5)
	for state in ["pressed", "hover_pressed"]:
		flag.add_theme_stylebox_override(state, chosen)
	flag.add_theme_color_override("icon_normal_color", Color(0.55, 0.55, 0.55))
	for state in ["hover", "focus", "pressed", "hover_pressed"]:
		flag.add_theme_color_override("icon_%s_color" % state, Color.WHITE)


# The ship's size, weapon, abilities, passive and drawback
func _describe(ship_type: String) -> String:
	var ship: Ship = load("res://ships/" + ship_type.to_snake_case() + ".tscn").instantiate()
	# The ships fill in their details on _ready
	ship.visible = false
	add_child(ship)
	var size := ship.hit_hexes.size()
	var lines: Array[String] = [
		str(
			ship.ship_name,
			": ",
			size,
			" hex" if size == 1 else " hexes",
			", ",
			ship.default_ap,
			" AP"
		),
		"Weapon: " + ship.weapon,
	]
	for kind: String in ["Special", "Secondary"]:
		var ability := ship.special if kind == "Special" else ship.secondary
		if ability.name != "None":
			lines.append(
				(
					str(
						kind,
						": ",
						ability.name,
						" (",
						ability.cooldown_interval,
						"-turn cooldown) - "
					)
					+ ability.desc
				)
			)
	for extra: Array in [["Passive", ship.passive], ["Drawback", ship.drawback]]:
		if extra[1].name != "None":
			lines.append(str(extra[0], ": ", extra[1].name, " - ", extra[1].desc))
	remove_child(ship)
	ship.free()
	return "\n".join(lines)


func _show_details(ship_type: String) -> void:
	$VBoxContainer/Body/Info.text = details[ship_type]


func slider(ship_type: String) -> HSlider:
	return grid.get_node(ship_type + "/CountSlider")


func label(ship_type: String) -> Label:
	return grid.get_node(ship_type + "/Label")


func _on_CountSlider_value_changed(_value: float) -> void:
	used_points = 0
	for ship_type: String in POINT_VALUES:
		selected_count[ship_type] = int(slider(ship_type).value)
		var cost: int = selected_count[ship_type] * POINT_VALUES[ship_type]
		grid.get_node(ship_type + "/CountLabel").text = (
			str(selected_count[ship_type]) + " (" + str(cost) + " Points)"
		)
		used_points += cost
	# Don't let any slider exceed the remaining points
	for ship_type: String in POINT_VALUES:
		var already_spent: int = selected_count[ship_type] * POINT_VALUES[ship_type]
		@warning_ignore("integer_division")
		var max_count: int = (POINTS_BUDGET - used_points + already_spent) / POINT_VALUES[ship_type]
		if ship_type == "CoastalBattery":
			max_count = mini(max_count, mini(island_tiles, MAX_BATTERIES))
		max_count = mini(max_count, MAX_PER_TYPE)
		# Godot draws a slider with no range as full, so it keeps one and locks
		slider(ship_type).max_value = maxi(max_count, 1)
		slider(ship_type).editable = max_count > 0
		slider(ship_type).tick_count = max_count + 1
	$VBoxContainer/Body/SelectionGrid/Points/PointsUsed.text = (
		str(used_points) + "/" + str(POINTS_BUDGET)
	)
	$VBoxContainer/Buttons/OK.disabled = used_points == 0


func _on_Reset_pressed() -> void:
	for ship_type: String in POINT_VALUES:
		selected_count[ship_type] = 0
		slider(ship_type).value = 0
		label(ship_type).text = (
			ship_type.capitalize() + " (" + str(POINT_VALUES[ship_type]) + " Points)"
		)
	$VBoxContainer/Body/SelectionGrid/Points/PointsUsed.text = "0/" + str(POINTS_BUDGET)


func _on_OK_pressed() -> void:
	if can_add_ship():
		ask("You have " + str(POINTS_BUDGET - used_points) + " points left. Start anyway?", _start)
	else:
		_start()


func _on_Title_pressed() -> void:
	ask(
		"Return to the title screen?",
		get_tree().change_scene_to_file.bind("res://gui/title_screen.tscn")
	)


# Whether any leftover points could still buy a ship
func can_add_ship() -> bool:
	for ship_type: String in POINT_VALUES:
		if slider(ship_type).editable and slider(ship_type).value < slider(ship_type).max_value:
			return true
	return false


# Swaps the buttons for a yes/no question; Yes runs `action`
func ask(question: String, action: Callable) -> void:
	pending = action
	$VBoxContainer/Buttons.visible = false
	$VBoxContainer/Confirm/Label.text = question
	$VBoxContainer/Confirm.visible = true
	# The safe answer first
	$VBoxContainer/Confirm/No.grab_focus(true)


func _start() -> void:
	confirmed.emit(selected_count)
	queue_free()


func _on_Yes_pressed() -> void:
	pending.call()


func _on_No_pressed() -> void:
	$VBoxContainer/Confirm.visible = false
	$VBoxContainer/Buttons.visible = true
	$VBoxContainer/Buttons/OK.grab_focus(true)


func set_island_tiles(count: int) -> void:
	island_tiles = count
	_on_CountSlider_value_changed(0.0)


func _on_Classic_pressed() -> void:
	# Reset to 0 before setting to 1, otherwise the value_changed signal gets confused
	for ship_type: String in POINT_VALUES:
		slider(ship_type).value = 0
	for ship_type: String in POINT_VALUES:
		if slider(ship_type).editable:
			slider(ship_type).value = 1
