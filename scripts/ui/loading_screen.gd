class_name LoadingScreen
extends CanvasLayer
## Pantalla de carga con la identidad cristalina del menú.
##
## GameManager la instancia durante los cambios de sala. Muestra el título del
## nivel, un consejo y el progreso real de `ResourceLoader.load_threaded_request()`
## sin congelar la pantalla. Al terminar cambia la escena y se desvanece.

const MIN_SHOW_TIME: float = 1.15
const FADE_IN_TIME: float = 0.25
const FADE_OUT_TIME: float = 0.28
const DIFFICULTY_LABELS: Array[String] = ["Fácil", "Media", "Difícil"]

var _target_path: String = ""

@onready var _root: Control = $Root
@onready var _brand: Label = $Root/Center/Panel/PanelBox/Brand
@onready var _title: Label = $Root/Center/Panel/PanelBox/Title
@onready var _message: Label = $Root/Center/Panel/PanelBox/Message
@onready var _progress_bar: ProgressBar = $Root/Center/Panel/PanelBox/Progress
@onready var _status: Label = $Root/Center/Panel/PanelBox/Status
@onready var _difficulty_chip: Label = $Root/Center/Panel/PanelBox/DifficultyChip
@onready var _tip: Label = $Root/Center/Panel/PanelBox/Tip
@onready var _donut_row: HBoxContainer = $Root/Center/Panel/PanelBox/DonutRow
@onready var _gem_row: HBoxContainer = $Root/Center/Panel/PanelBox/GemRow


func _ready() -> void:
	_root.modulate.a = 0.0
	_donut_row.visible = false
	_gem_row.visible = false
	_progress_bar.value = 0.0


## Carga la sala en un hilo aparte, actualiza la barra y cambia la escena.
## GameManager espera a que este método termine para abrir la transición.
func load_room(room_path: String) -> void:
	_target_path = room_path
	_configure(room_path)

	var fade_in: Tween = create_tween()
	fade_in.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	fade_in.tween_property(_root, "modulate:a", 1.0, FADE_IN_TIME)
	await fade_in.finished

	var started_at: int = Time.get_ticks_msec()
	var error: Error = ResourceLoader.load_threaded_request(_target_path)
	if error != OK:
		await _abort_to_menu("No se pudo iniciar la carga de la sala.")
		return

	var progress: Array = []
	var status: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(
		_target_path,
		progress
	)
	while status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		if not progress.is_empty():
			_set_progress(float(progress[0]))
		await get_tree().process_frame
		status = ResourceLoader.load_threaded_get_status(_target_path, progress)

	_set_progress(1.0)
	await _wait_minimum_time(started_at)

	if status != ResourceLoader.THREAD_LOAD_LOADED:
		await _abort_to_menu("No se pudo cargar la sala.")
		return

	var packed: PackedScene = ResourceLoader.load_threaded_get(_target_path) as PackedScene
	if packed == null:
		await _abort_to_menu("La sala cargada no es válida.")
		return

	_status.text = "¡Listo!"
	_message.text = "Abriendo la siguiente prueba..."
	get_tree().change_scene_to_packed(packed)
	await _wait_scene_swap()
	await _fade_out_and_free()


func _configure(room_path: String) -> void:
	var difficulty_index: int = clampi(
		GameManager.difficulty,
		0,
		DIFFICULTY_LABELS.size() - 1
	)
	var advanced: bool = difficulty_index != GameManager.DIFFICULTY_EASY

	_brand.text = "LA PRUEBA 3D  ·  STEVEN UNIVERSE"
	_title.text = _room_title(room_path)
	_message.text = "Preparando la siguiente prueba..."
	_difficulty_chip.text = "DIFICULTAD: %s" % DIFFICULTY_LABELS[difficulty_index].to_upper()
	_tip.text = _room_tip(room_path)
	_donut_row.visible = advanced
	_gem_row.visible = advanced


func _room_title(room_path: String) -> String:
	match room_path.get_file():
		"temple_intro_3d.tscn":
			return "El Templo"
		"amethyst_room_3d.tscn":
			return "La Sala de Amatista"
		"pearl_room_3d.tscn":
			return "La Sala de Perla"
		"garnet_room_3d.tscn":
			return "La Sala de Garnet"
		"final_stage_3d.tscn":
			return "La Pasarela Final"
		_:
			return "La Siguiente Prueba"


func _room_tip(room_path: String) -> String:
	match room_path.get_file():
		"temple_intro_3d.tscn":
			return "Sigue las voces de las Gemas y explora el Templo."
		"amethyst_room_3d.tscn":
			return "Los saltos de Amatista ponen a prueba tu paciencia."
		"pearl_room_3d.tscn":
			return "Observa bien: Perla esconde la salida entre las plataformas."
		"garnet_room_3d.tscn":
			return "Mantén la calma: Garnet no avisa dos veces."
		"final_stage_3d.tscn":
			return "El último tramo: no mires abajo y sigue avanzando."
		_:
			return "Respira, observa y avanza con cuidado."


func _set_progress(value: float) -> void:
	var clamped: float = clampf(value, 0.0, 1.0)
	_progress_bar.value = clamped * 100.0
	_status.text = "Cargando la sala...  %d %%" % int(round(clamped * 100.0))


func _wait_minimum_time(started_at: int) -> void:
	var minimum_msec: int = int(MIN_SHOW_TIME * 1000.0)
	while Time.get_ticks_msec() - started_at < minimum_msec:
		await get_tree().process_frame


func _abort_to_menu(reason: String) -> void:
	_status.text = reason
	_message.text = "Volviendo al menú principal..."
	push_error("LoadingScreen: %s" % reason)
	await get_tree().create_timer(1.6).timeout
	get_tree().change_scene_to_file(GameManager.MAIN_MENU_SCENE)
	await _wait_scene_swap()
	await _fade_out_and_free()


func _wait_scene_swap() -> void:
	await get_tree().process_frame
	await get_tree().process_frame


func _fade_out_and_free() -> void:
	var fade_out: Tween = create_tween()
	fade_out.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	fade_out.tween_property(_root, "modulate:a", 0.0, FADE_OUT_TIME)
	await fade_out.finished
	queue_free()
