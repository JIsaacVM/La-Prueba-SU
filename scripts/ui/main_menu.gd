extends Control
## Menú principal del juego.
## Permite elegir la dificultad (Fácil, Media o Imposible), que se guarda en
## GameManager y la usa la Cámara de Garnet, y arranca la prueba en el Templo.

@onready var _difficulty: OptionButton = $Center/Panel/VBox/Difficulty
@onready var _play_button: Button = $Center/Panel/VBox/PlayButton


func _ready() -> void:
	# El menú se maneja con el ratón: nunca debe quedar capturado.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	GameManager.set_current_room(scene_file_path)
	_fill_difficulties()
	_difficulty.item_selected.connect(_on_difficulty_selected)
	_play_button.pressed.connect(_on_play_pressed)
	_play_button.call_deferred("grab_focus")


func _fill_difficulties() -> void:
	_difficulty.clear()
	_difficulty.add_item("Fácil", GameManager.DIFFICULTY_EASY)
	_difficulty.add_item("Media", GameManager.DIFFICULTY_MEDIUM)
	_difficulty.add_item("Imposible", GameManager.DIFFICULTY_IMPOSSIBLE)
	for index: int in _difficulty.item_count:
		if _difficulty.get_item_id(index) == GameManager.difficulty:
			_difficulty.select(index)
			return
	_difficulty.select(0)


func _on_difficulty_selected(index: int) -> void:
	GameManager.set_difficulty(_difficulty.get_item_id(index))


func _on_play_pressed() -> void:
	GameManager.set_difficulty(_difficulty.get_selected_id())
	GameManager.reset_run()
	GameManager.change_room(GameManager.ROOM_TEMPLE_INTRO)
