extends CanvasLayer
## Pop-up global que explica los coleccionables (donas y gemas).
##
## - Aparece automáticamente al empezar una partida en Media/Imposible.
## - También se puede abrir en cualquier momento con el botón "?" de la esquina.
## - Se cierra con el botón "Entendido" o tocando/haciendo clic en la pantalla.
## Se registra como autoload "CollectibleHelp" y funciona por encima de cualquier sala.

const HELP_SEEN_KEY: StringName = &"collectible_help_seen"

@onready var _root: Control = $Root
@onready var _help_button: Button = $HelpButton
@onready var _accept_button: Button = $Root/Panel/VBox/AcceptButton

var _open: bool = false
var _paused_before: bool = false


func _ready() -> void:
	# Debe responder aunque el árbol esté en pausa (menú abierto, game over...).
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root.visible = false
	_help_button.pressed.connect(open_help)
	_accept_button.pressed.connect(close_help)
	_root.gui_input.connect(_on_root_gui_input)
	GameManager.trial_started_changed.connect(_on_trial_started_changed)
	GameManager.room_changed.connect(_update_help_button)
	_update_help_button(GameManager.current_room_path)
	if (
		GameManager.trial_started
		and GameManager.health_enabled()
		and not GameManager.has_experience(HELP_SEEN_KEY)
	):
		call_deferred("open_help")


func _on_trial_started_changed(started: bool) -> void:
	if (
		started
		and GameManager.health_enabled()
		and not GameManager.has_experience(HELP_SEEN_KEY)
	):
		call_deferred("open_help")


func open_help() -> void:
	if _open:
		return
	_open = true
	_paused_before = get_tree().paused
	get_tree().paused = true
	_root.visible = true
	_help_button.visible = false
	_accept_button.call_deferred("grab_focus")


func close_help() -> void:
	if not _open:
		return
	_open = false
	_root.visible = false
	if not GameManager.has_experience(HELP_SEEN_KEY):
		GameManager.log_experience(HELP_SEEN_KEY, true)
	get_tree().paused = _paused_before
	_update_help_button(GameManager.current_room_path)


func is_open() -> bool:
	return _open


func _update_help_button(room_path: String) -> void:
	if _open:
		return
	_help_button.visible = room_path != GameManager.MAIN_MENU_SCENE


func _on_root_gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if (event as InputEventScreenTouch).pressed:
			close_help()
	elif event is InputEventMouseButton:
		var mouse_click: InputEventMouseButton = event as InputEventMouseButton
		if mouse_click.pressed and mouse_click.button_index == MOUSE_BUTTON_LEFT:
			close_help()
