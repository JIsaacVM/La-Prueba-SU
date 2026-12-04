class_name GameOverOverlay
extends CanvasLayer
## Pantalla de Game Over global. Vive dentro del autoload GameManager, así que
## se muestra por encima de cualquier sala sin depender de la escena actual.
## Sigue procesando con el árbol en pausa para que los botones respondan.

signal retry_requested
signal menu_requested

@onready var _root: Control = $Root
@onready var _difficulty_label: Label = $Root/Center/Panel/Margin/VBox/DifficultyLabel
@onready var _retry_button: Button = $Root/Center/Panel/Margin/VBox/RetryButton
@onready var _menu_button: Button = $Root/Center/Panel/Margin/VBox/MenuButton


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root.visible = false
	_retry_button.pressed.connect(_on_retry_pressed)
	_menu_button.pressed.connect(_on_menu_pressed)


func show_screen(difficulty_name: String) -> void:
	_root.visible = true
	_difficulty_label.text = "Dificultad: %s" % difficulty_name
	_retry_button.call_deferred("grab_focus")


func hide_screen() -> void:
	_root.visible = false


func is_showing() -> bool:
	return _root.visible


func _on_retry_pressed() -> void:
	retry_requested.emit()


func _on_menu_pressed() -> void:
	menu_requested.emit()
