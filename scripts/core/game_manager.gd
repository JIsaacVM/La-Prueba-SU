extends Node
## Autoload global (GameManager).
## Lleva la sala actual, el checkpoint activo, el reinicio rápido de sala,
## si la prueba ya empezó y un registro de lo que Steven vivió en el recorrido
## (para que los diálogos posteriores puedan reaccionar a ello).

signal room_changed(room_path: String)
signal checkpoint_changed(room_path: String, checkpoint: Transform3D)
signal trial_started_changed(started: bool)
signal experience_logged(key: StringName, value: Variant)
signal lives_changed(current: int, maximum: int)
signal game_over_triggered

const ROOM_TEMPLE_INTRO: String = "res://scenes/levels/temple_intro_3d.tscn"
const ROOM_AMETHYST: String = "res://scenes/levels/amethyst_room_3d.tscn"
const ROOM_PEARL: String = "res://scenes/levels/pearl_room_3d.tscn"
const ROOM_GARNET: String = "res://scenes/levels/garnet_room_3d.tscn"
const MAIN_MENU_SCENE: String = "res://scenes/ui/main_menu.tscn"
# Bloque 5: agregar aquí la ruta de la pasarela final.
const RELOAD_FADE_TIME: float = 0.18
const STAR_TRANSITION_SCENE: PackedScene = preload("res://scenes/ui/star_transition.tscn")
const LOADING_SCENE: PackedScene = preload("res://scenes/ui/loading_screen.tscn")
const GAME_OVER_SCENE: PackedScene = preload("res://scenes/ui/game_over_overlay.tscn")

const DIFFICULTY_EASY: int = 0
const DIFFICULTY_MEDIUM: int = 1
const DIFFICULTY_IMPOSSIBLE: int = 2

## Vidas iniciales por dificultad. En Fácil Steven es invulnerable y no hay contador.
const MEDIUM_STARTING_LIVES: int = 3
const IMPOSSIBLE_STARTING_LIVES: int = 2

## Daño de cada golpe de trampa (fuego, hachas, mazos) según la dificultad.
## Steven tiene 100 de salud: en Media aguanta 5 golpes; en Difícil, 3.
const MEDIUM_HAZARD_DAMAGE: int = 20
const IMPOSSIBLE_HAZARD_DAMAGE: int = 35

var current_room_path: String = ""
## Dificultad elegida en el menú principal (0 = Fácil, 1 = Media, 2 = Difícil).
## Internamente el nivel 2 conserva el nombre histórico "Imposible" (DIFFICULTY_IMPOSSIBLE).
var difficulty: int = DIFFICULTY_EASY
## Vidas restantes de la partida. Se conservan entre salas; en Fácil vale 0.
var lives: int = 0
var max_lives: int = 0
var trial_started: bool = false
var checkpoint_room_path: String = ""
## Posición + orientación de reaparición (el -Z de la base indica hacia dónde mira Steven).
var checkpoint_transform: Transform3D = Transform3D.IDENTITY
## Registro de experiencias: clave -> valor (bool, int, String...).
## Ej.: &"temple_intro_seen", &"garnet_warning_heard", &"room_restarts".
var experience_log: Dictionary[StringName, Variant] = {}

var _is_changing_room: bool = false
var _death_handling: bool = false
var _game_over: bool = false
var _fade_rect: ColorRect
var _star_transition: StarTransition
var _game_over_overlay: GameOverOverlay


func _ready() -> void:
	_build_fade_layer()
	_build_game_over_overlay()
	_configure_lives_for_difficulty()
	# La escena principal aún no existe cuando se inicializan los autoloads.
	_sync_current_room.call_deferred()


## Transiciones: estrella negra para cambiar de sala y fundido negro corto para reintentar.
func _build_fade_layer() -> void:
	_star_transition = STAR_TRANSITION_SCENE.instantiate() as StarTransition
	add_child(_star_transition)
	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	_fade_rect = ColorRect.new()
	_fade_rect.color = Color.BLACK
	_fade_rect.modulate.a = 0.0
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_fade_rect)


func _build_game_over_overlay() -> void:
	_game_over_overlay = GAME_OVER_SCENE.instantiate() as GameOverOverlay
	add_child(_game_over_overlay)
	_game_over_overlay.retry_requested.connect(_on_game_over_retry)
	_game_over_overlay.menu_requested.connect(_on_game_over_menu)


func is_changing_room() -> bool:
	return _is_changing_room


func _sync_current_room() -> void:
	var scene: Node = get_tree().current_scene
	if scene != null and current_room_path.is_empty():
		current_room_path = scene.scene_file_path


# --- Salas -------------------------------------------------------------------

## Cada sala lo llama en su _ready() para registrarse.
func set_current_room(room_path: String) -> void:
	if room_path == current_room_path:
		return
	current_room_path = room_path
	room_changed.emit(room_path)


func change_room(room_path: String, keep_checkpoint: bool = false) -> void:
	if _is_changing_room:
		return
	if not ResourceLoader.exists(room_path):
		push_error("GameManager: no existe la sala '%s'." % room_path)
		return
	_is_changing_room = true
	if not keep_checkpoint:
		clear_checkpoint()
	set_current_room(room_path)
	# Aquí: cambio de música entre salas.
	_run_star_transition(room_path)


## Reinicio rápido: recarga la sala actual conservando el checkpoint.
func reload_current_room() -> void:
	if _is_changing_room:
		return
	_is_changing_room = true
	increment_experience(&"room_restarts")
	_run_fade_reload()


## Estrella negra se cierra -> pantalla de carga -> nueva sala -> estrella se abre.
## La sala se carga en un hilo aparte para que la Pantalla de Carga siga animada.
func _run_star_transition(room_path: String) -> void:
	await _star_transition.cover(0.45)
	var loading: LoadingScreen = LOADING_SCENE.instantiate() as LoadingScreen
	if loading == null:
		var err: Error = get_tree().change_scene_to_file(room_path)
		if err != OK:
			push_error("GameManager: error %d al cambiar a '%s'." % [err, room_path])
		await _wait_scene_swap()
		_is_changing_room = false
		_death_handling = false
		await _star_transition.reveal(0.45)
		return
	add_child(loading)
	await loading.load_room(room_path)
	_is_changing_room = false
	_death_handling = false
	await _star_transition.reveal(0.45)


## Fundido negro rápido para el reintento (no interrumpe el ritmo del juego).
func _run_fade_reload() -> void:
	var fade_out: Tween = create_tween()
	fade_out.tween_property(_fade_rect, "modulate:a", 1.0, RELOAD_FADE_TIME)
	await fade_out.finished
	var err: Error = get_tree().reload_current_scene()
	if err != OK:
		push_error("GameManager: error %d al recargar la sala." % err)
	await _wait_scene_swap()
	_is_changing_room = false
	_death_handling = false
	var fade_in: Tween = create_tween()
	fade_in.tween_property(_fade_rect, "modulate:a", 0.0, RELOAD_FADE_TIME)


func _wait_scene_swap() -> void:
	# El cambio de escena se aplica al final del frame.
	await get_tree().process_frame
	await get_tree().process_frame


# --- Checkpoints -------------------------------------------------------------

func set_checkpoint(checkpoint: Transform3D) -> void:
	if not checkpoints_enabled():
		return
	checkpoint_room_path = current_room_path
	checkpoint_transform = checkpoint
	checkpoint_changed.emit(checkpoint_room_path, checkpoint_transform)


## Atajo: checkpoint solo con posición (orientación por defecto).
func set_checkpoint_position(world_position: Vector3) -> void:
	set_checkpoint(Transform3D(Basis.IDENTITY, world_position))


func clear_checkpoint() -> void:
	checkpoint_room_path = ""
	checkpoint_transform = Transform3D.IDENTITY


func has_checkpoint() -> bool:
	if not checkpoints_enabled():
		return false
	return not current_room_path.is_empty() and checkpoint_room_path == current_room_path


## En Fácil/Media se reaparece en el último checkpoint; en Imposible, en el inicio.
func checkpoints_enabled() -> bool:
	return difficulty != DIFFICULTY_IMPOSSIBLE


## Devuelve el checkpoint de la sala actual o, si no hay, el transform por defecto.
func get_spawn_transform(default_transform: Transform3D) -> Transform3D:
	return checkpoint_transform if has_checkpoint() else default_transform


# --- Estado de la prueba -----------------------------------------------------

## Guarda la dificultad elegida en el menú. Valores fuera de rango se ajustan.
func set_difficulty(value: int) -> void:
	difficulty = clampi(value, DIFFICULTY_EASY, DIFFICULTY_IMPOSSIBLE)
	if not trial_started:
		_configure_lives_for_difficulty()


func get_difficulty_name() -> String:
	match difficulty:
		DIFFICULTY_EASY:
			return "Fácil"
		DIFFICULTY_IMPOSSIBLE:
			return "Difícil"
		_:
			return "Media"


func is_easy_mode() -> bool:
	return difficulty == DIFFICULTY_EASY


## Daño base de una trampa en la dificultad actual. En Fácil es 0: los peligros
## solo destellan y Steven nunca pierde salud.
func get_hazard_damage() -> int:
	match difficulty:
		DIFFICULTY_MEDIUM:
			return MEDIUM_HAZARD_DAMAGE
		DIFFICULTY_IMPOSSIBLE:
			return IMPOSSIBLE_HAZARD_DAMAGE
		_:
			return 0


## true en Android/iOS (o cualquier build con la feature "mobile").
func is_mobile_device() -> bool:
	return OS.has_feature("mobile") or OS.get_name() == "Android" or OS.get_name() == "iOS"


## En Fácil no se muestra salud ni contador de vidas (Steven es invulnerable).
func health_enabled() -> bool:
	return difficulty != DIFFICULTY_EASY


func _initial_lives_for_difficulty() -> int:
	match difficulty:
		DIFFICULTY_MEDIUM:
			return MEDIUM_STARTING_LIVES
		DIFFICULTY_IMPOSSIBLE:
			return IMPOSSIBLE_STARTING_LIVES
		_:
			return 0


func _configure_lives_for_difficulty() -> void:
	max_lives = _initial_lives_for_difficulty()
	lives = max_lives
	lives_changed.emit(lives, max_lives)


## Suma vidas extra (Gemas). En Fácil no hay contador de vidas.
func add_life(amount: int = 1) -> void:
	if not health_enabled() or amount <= 0:
		return
	lives += amount
	max_lives = maxi(max_lives, lives)
	lives_changed.emit(lives, max_lives)


## Punto único de muerte para todas las salas.
## Fácil: reintento sin perder nada.
## Media: -1 vida y reaparición en el último checkpoint.
## Imposible: -1 vida y reinicio desde el principio del nivel (Amatista).
func handle_player_death(cause: StringName = &"") -> void:
	if _game_over or _death_handling:
		return
	increment_experience(&"deaths")
	if not cause.is_empty():
		log_experience(&"last_death_cause", cause)
	_death_handling = true

	if difficulty == DIFFICULTY_EASY:
		reload_current_room()
		return

	lives = maxi(lives - 1, 0)
	lives_changed.emit(lives, max_lives)
	if lives <= 0:
		trigger_game_over()
		return

	if difficulty == DIFFICULTY_IMPOSSIBLE:
		_restart_level_from_start()
	else:
		reload_current_room()


func _restart_level_from_start() -> void:
	# Reinicio absoluto del nivel: se borran el progreso, los coleccionables y los
	# checkpoints, pero se conservan la dificultad y las vidas restantes.
	experience_log.clear()
	trial_started = true
	clear_checkpoint()
	current_room_path = ""
	change_room(ROOM_AMETHYST)


func trigger_game_over() -> void:
	if _game_over:
		return
	_game_over = true
	_death_handling = false
	lives = 0
	lives_changed.emit(lives, max_lives)
	game_over_triggered.emit()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _game_over_overlay != null:
		_game_over_overlay.show_screen(get_difficulty_name())
	get_tree().paused = true


func is_game_over() -> bool:
	return _game_over


func _on_game_over_retry() -> void:
	get_tree().paused = false
	_game_over = false
	if _game_over_overlay != null:
		_game_over_overlay.hide_screen()
	reset_run()
	change_room(ROOM_AMETHYST)


func _on_game_over_menu() -> void:
	get_tree().paused = false
	_game_over = false
	if _game_over_overlay != null:
		_game_over_overlay.hide_screen()
	reset_run()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file(MAIN_MENU_SCENE)


func start_trial() -> void:
	if trial_started:
		return
	trial_started = true
	log_experience(&"trial_started_at_msec", Time.get_ticks_msec())
	trial_started_changed.emit(true)


## Reinicia todo el recorrido (para "Nueva partida" o volver al menú).
func reset_run() -> void:
	trial_started = false
	experience_log.clear()
	clear_checkpoint()
	_game_over = false
	_death_handling = false
	_configure_lives_for_difficulty()
	trial_started_changed.emit(false)


# --- Registro de experiencias ------------------------------------------------

func log_experience(key: StringName, value: Variant = true) -> void:
	experience_log[key] = value
	experience_logged.emit(key, value)


func increment_experience(key: StringName, amount: int = 1) -> int:
	var total: int = int(experience_log.get(key, 0)) + amount
	log_experience(key, total)
	return total


func has_experience(key: StringName) -> bool:
	return experience_log.has(key)


func get_experience(key: StringName, default_value: Variant = null) -> Variant:
	return experience_log.get(key, default_value)
