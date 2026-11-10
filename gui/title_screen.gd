extends Control

const HOW_TO_PLAY_SCENE := preload("res://gui/how_to_play.tscn")
const SETTINGS_SCENE := preload("res://gui/settings.tscn")
const LOAD_SCENE := preload("res://gui/load_game.tscn")
const LOBBY_SCENE := preload("res://gui/lan_lobby.tscn")


func _ready() -> void:
	# The game shifts the view to centre its board; we fill the screen instead
	get_viewport().canvas_transform = Transform2D.IDENTITY
	# Once per run, as the game starts
	if Settings.config == null:
		Settings.load_settings()
		# The window's close button quits cleanly too
		get_tree().auto_accept_quit = false
		get_tree().root.close_requested.connect(Sfx.quit.bind(get_tree()))
	# Carries on with the latest unfinished save, autosave included; finished
	# games can still be loaded
	$TextureRect/PanelContainer/Buttons/Continue.visible = SaveGame.latest() != ""
	$TextureRect/PanelContainer/Buttons/Load.disabled = not SaveGame.any()
	# Browsers can't open the connections LAN play needs
	$TextureRect/PanelContainer/Buttons/LAN.visible = not OS.has_feature("web")
	Focus.first($TextureRect/PanelContainer/Buttons)


func _on_single_player_pressed() -> void:
	_start(Root.Mode.VS_AI)


func _on_Hotseat_pressed() -> void:
	_start(Root.Mode.HOT_SEAT)


func _on_lan_pressed() -> void:
	var lobby := LOBBY_SCENE.instantiate()
	lobby.linked.connect(
		func(link: Link, hosting: bool) -> void:
			Root.link = link
			Root.hosting = hosting
			_start(Root.Mode.LAN)
	)
	_show_overlay(lobby)


func _start(mode: Root.Mode) -> void:
	Root.mode = mode
	Root.title_music_at = $Music.get_playback_position()
	get_tree().change_scene_to_file("res://game/root.tscn")


func _on_continue_pressed() -> void:
	_load(SaveGame.latest())


func _on_load_pressed() -> void:
	var dialog := LOAD_SCENE.instantiate()
	dialog.slot_chosen.connect(_load)
	_show_overlay(dialog)


func _load(slot: String) -> void:
	Root.loaded = SaveGame.read(slot)
	if Root.loaded.is_empty():
		return
	Root.title_music_at = $Music.get_playback_position()
	get_tree().change_scene_to_file("res://game/root.tscn")


func _on_how_to_play_pressed() -> void:
	_show_overlay(HOW_TO_PLAY_SCENE.instantiate())


func _on_settings_pressed() -> void:
	_show_overlay(SETTINGS_SCENE.instantiate())


# Over the menu, which takes the focus back when it closes
func _show_overlay(overlay: Node) -> void:
	overlay.tree_exited.connect(
		func() -> void:
			if is_inside_tree():
				Focus.first($TextureRect/PanelContainer/Buttons)
	)
	$TextureRect.add_child(overlay)


func _on_Exit_pressed() -> void:
	Sfx.quit(get_tree())
