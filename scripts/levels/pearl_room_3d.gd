extends Node3D
## Cámara 2: Cuarto de Perla (Bloque 3), reconstruida.
##
## Arquitectura nueva (sin parches): suelo continuo y plano de entrada a pared del fondo,
## sin foso ni barrotes. La zona inferior es una cuadrícula de baldosas individuales.
## Al entrar se reproduce en bucle una demostración visual y sonora del camino completo;
## en cuanto Steven pisa la baldosa #1 el bucle se cancela y él lleva el ritmo. Si se
## pisa fuera de secuencia, el camino vuelve a la primera y la demo puede reactivarse.
## Al completar el
## camino, una escalera que estaba oculta bajo el piso emerge en cascada con colisión,
## custodiada por hachas pendulares en todo su recorrido. La puerta está a 1,3 m del
## último escalón, sin pasillo largo.

enum Phase { INTRO, PATH, STAIRS, CLEARED, EXITING }

const ENTRY_LINES: Array[Dictionary] = [
	{"speaker": "Perla", "text": "Bienvenido a mi cámara, Steven. Sigue las baldosas que se enciendan, una por una."},
	{"speaker": "Steven", "text": "¡Un ping! Vale, ¡allá voy!"},
]

const AXE_LINES: Array[Dictionary] = [
	{"speaker": "", "text": "(El suelo se abre en escalones y unas hachas empiezan a oscilar.)"},
	{"speaker": "Steven", "text": "Ah... no es fácil."},
]

const CLEAR_LINES: Array[Dictionary] = [
	{"speaker": "", "text": "(La puerta se abre entre globos amarillos y serpentinas.)"},
	{"speaker": "Steven", "text": "¡Lo logré! ¡Superé la cámara de Perla!"},
]

const EXIT_PLACEHOLDER_LINES: Array[Dictionary] = [
	{"speaker": "", "text": "(Punto de transición: aquí empieza la Cámara 3 de Garnet.)"},
]

## La puerta gira hacia la sala (ángulo negativo en Y) para dejar ver el fondo negro.
const DOOR_OPEN_ANGLE_DEGREES: float = -105.0
## Tiempo de la explosión de globos/serpentinas antes de cambiar de sala.
const BURST_EXIT_DELAY: float = 0.65

@export_group("Camino de baldosas")
## Cada cuántos segundos se repite la pista de la baldosa actual hasta pisarla.
@export var hint_interval: float = 1.8

@export_group("Demostración automática")
## Al entrar, ilumina y suena el camino completo en bucle hasta que Steven pise la #1.
@export var demo_enabled: bool = true
## Segundos que permanece iluminada cada baldosa durante la demostración.
@export_range(0.1, 2.0, 0.05) var demo_step_duration: float = 0.55
## Pausa entre repeticiones del bucle de demostración.
@export_range(0.0, 5.0, 0.1) var demo_loop_pause: float = 1.5

@export_group("Escalera y hachas")
## Retraso tras completar el camino antes de desplegar la escalera.
@export var stairs_delay: float = 0.35

@export_group("Salida")
## Escena de la Cámara 3 (Garnet). Si no existe se muestra un aviso de transición.
@export_file("*.tscn") var next_room_path: String = "res://scenes/levels/garnet_room_3d.tscn"
## Cruzar la puerta andando sale de la sala automáticamente (sin pulsar E).
@export var auto_exit_on_walk_in: bool = true

## Audio opcional de aviso; si queda vacío se genera un zumbido procedural.
@export var error_stream: AudioStream

var _phase: Phase = Phase.INTRO
var _tiles: Array[PathPuzzleTile] = []
var _path_tiles: Array[PathPuzzleTile] = []
var _path_index: int = 0
## Dificultad leída de GameManager en _ready(): en Fácil basta la última fila.
var _easy_mode: bool = false
## Fila más alejada de la entrada; en Modo Fácil cualquier baldosa suya resuelve el puzle.
var _last_row: int = 0
var _resetting: bool = false
## true mientras corre el bucle de demostración; se pone a false al pisar la baldosa #1.
var is_demo_playing: bool = false
## Se incrementa al cancelar la demo: la corrutina anterior comprueba este token y sale.
var _demo_token: int = 0
var _door_tween: Tween
var _objective_tween: Tween
var _toast_tween: Tween
var _reset_tween: Tween

@onready var _steven: Steven3D = $Steven3D
@onready var _spawn_point: Marker3D = $SpawnPoint
@onready var _stairs_respawn: Marker3D = $StairsRespawn
@onready var _top_respawn: Marker3D = $Exit/TopRespawn
@onready var _tiles_root: Node3D = $PathTiles
@onready var _error_player: AudioStreamPlayer = $Puzzle/ErrorPlayer
@onready var _hint_timer: Timer = $Puzzle/HintTimer
@onready var _stairs: RisingStairs = $RisingStairs
@onready var _axes: Array[SwingingAxe] = [
	$Hazards/Axe1, $Hazards/Axe2, $Hazards/Axe3, $Hazards/Axe4
]
@onready var _door_hinge: Node3D = $Exit/DoorHinge
@onready var _door_panel: Node3D = $Exit/DoorHinge/DoorPanel
@onready var _door_blocker_shape: CollisionShape3D = $Exit/DoorBlocker/Shape
@onready var _star_burst: GPUParticles3D = $Exit/StarBurst
@onready var _confetti_bursts: Array[GPUParticles3D] = [
	$Exit/ConfettiA, $Exit/ConfettiB, $Exit/ConfettiC
]
@onready var _door_indicator: MeshInstance3D = $Exit/IndicatorGlow
@onready var _exit_threshold: Area3D = $Exit/ExitThreshold
@onready var _celebration: PearlCelebration = $Exit/Celebration
@onready var _dialogue: DialogueBox = $DialogueBox
@onready var _objective_panel: PanelContainer = $Hud/Objective
@onready var _objective_label: Label = $Hud/Objective/ObjectiveLabel
@onready var _health_bar: HealthBar = $Hud/HealthBar
@onready var _toast_label: Label = $Hud/ToastLabel


const LEVEL_MUSIC: AudioStream = preload("res://assets/audio/music/nivel_2.ogg")


func _ready() -> void:
	GameManager.set_current_room(scene_file_path)
	AudioManager.play_music(LEVEL_MUSIC)
	var attempt: int = GameManager.increment_experience(&"pearl_attempts")
	_easy_mode = GameManager.difficulty == GameManager.DIFFICULTY_EASY
	_apply_axe_difficulty()
	_steven.place_at(GameManager.get_spawn_transform(_spawn_point.global_transform))
	_door_hinge.rotation.y = 0.0
	_configure_bursts()
	if error_stream == null:
		error_stream = ToneFactory.make_buzz()
	_error_player.stream = error_stream
	_toast_label.visible = false
	_objective_panel.visible = false
	_stairs.reset(true)
	_cache_tiles()
	_connect_signals()
	_update_health_label(_steven.health, _steven.max_health)

	if GameManager.has_experience(&"pearl_room_cleared"):
		_restore_cleared()
	elif GameManager.has_experience(&"pearl_puzzle_solved"):
		_restore_stairs()
		_set_phase(Phase.STAIRS)
		if attempt > 1:
			_show_toast("¡Otra vez! Intento %d" % attempt)
	elif not GameManager.has_experience(&"pearl_entry_seen"):
		_set_phase(Phase.INTRO)
		_dialogue.start_dialogue.call_deferred(ENTRY_LINES)
	else:
		_start_path()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"interact") or _dialogue.is_active():
		return
	if _phase == Phase.PATH and not _resetting and not is_demo_playing:
		# E repite la pista de la baldosa actual por si el jugador la perdió.
		# Durante la demo se ignora: el bucle ya está mostrando todo el camino.
		get_viewport().set_input_as_handled()
		_hint_current_tile()


func _connect_signals() -> void:
	_steven.health_changed.connect(_update_health_label)
	_steven.respawn_requested.connect(_on_steven_respawn_requested)
	_dialogue.dialogue_started.connect(_on_dialogue_started)
	_dialogue.dialogue_finished.connect(_on_dialogue_finished)
	for tile: PathPuzzleTile in _tiles:
		tile.stepped.connect(_on_tile_stepped)
	_hint_timer.timeout.connect(_on_hint_timeout)
	_stairs.finished.connect(_on_stairs_raised)
	for axe: SwingingAxe in _axes:
		axe.hit_player.connect(_on_axe_hit_player)
	$Exit/TopTrigger.body_entered.connect(_on_top_body_entered)
	_exit_threshold.body_entered.connect(_on_exit_threshold_body_entered)


# --- Cuadrícula y camino ------------------------------------------------------

func _cache_tiles() -> void:
	_tiles.clear()
	_path_tiles.clear()
	_last_row = 0
	for child: Node in _tiles_root.get_children():
		var tile: PathPuzzleTile = child as PathPuzzleTile
		if tile == null:
			continue
		tile.set_input_enabled(false)
		_tiles.append(tile)
		_last_row = maxi(_last_row, tile.grid_row)
		if tile.path_index >= 0:
			_path_tiles.append(tile)
	_path_tiles.sort_custom(func(a, b): return a.path_index < b.path_index)
	_validate_path()


func _validate_path() -> void:
	if _path_tiles.is_empty():
		push_error("PearlRoom3D: no hay baldosas con path_index >= 0.")
		return
	var seen: Dictionary = {}
	for i: int in _path_tiles.size():
		var tile: PathPuzzleTile = _path_tiles[i]
		if tile.path_index != i or seen.has(tile.path_index):
			push_warning("PearlRoom3D: path_index duplicado o no consecutivo en %s." % tile.name)
		seen[tile.path_index] = true
		if i > 0:
			var previous: PathPuzzleTile = _path_tiles[i - 1]
			var distance: int = absi(previous.grid_row - tile.grid_row) \
				+ absi(previous.grid_col - tile.grid_col)
			if distance != 1:
				push_warning(
					"PearlRoom3D: %s -> %s no son adyacentes." % [previous.name, tile.name]
				)


func is_easy_mode() -> bool:
	return _easy_mode


func _start_path() -> void:
	if _path_tiles.is_empty():
		return
	_path_index = 0
	_resetting = false
	# Clave conservada para el balance final de final_stage_3d.gd.
	GameManager.increment_experience(&"pearl_pings_heard", maxi(1, _path_tiles.size()))
	_set_phase(Phase.PATH)
	_reset_path(false, false)
	if demo_enabled:
		_start_demo_loop()
	else:
		_start_player_hints()


## Vuelve a apagar todas las baldosas y deja sus Areas listas para detectar a Steven.
func _reset_path(play_error: bool, hint_after: bool = true) -> void:
	if _reset_tween != null:
		_reset_tween.kill()
		_reset_tween = null
	_resetting = false
	_path_index = 0
	for tile: PathPuzzleTile in _tiles:
		tile.reset_tile()
		tile.set_input_enabled(true)
	if play_error:
		_error_player.play()
	if hint_after:
		_hint_current_tile()


## Demostración en bucle: ilumina y suena cada baldosa del camino, pausa y repite.
func _start_demo_loop() -> void:
	if _path_tiles.is_empty():
		return
	_hint_timer.stop()
	# Invalida cualquier corrutina de demo anterior y toma posesión del bucle.
	_demo_token += 1
	var token: int = _demo_token
	is_demo_playing = true
	while is_demo_playing and token == _demo_token:
		for tile: PathPuzzleTile in _path_tiles:
			if not is_demo_playing or token != _demo_token:
				return
			tile.hint()
			await get_tree().create_timer(maxf(demo_step_duration, 0.1)).timeout
			if not is_demo_playing or token != _demo_token:
				return
			tile.reset_tile()
		if not is_demo_playing or token != _demo_token:
			return
		await get_tree().create_timer(maxf(demo_loop_pause, 0.0)).timeout


## Cancela la corrutina de demostración. Si reset_tiles=false conserva las baldosas hechas.
func _cancel_demo_loop(reset_tiles: bool = true) -> void:
	_demo_token += 1
	is_demo_playing = false
	if reset_tiles:
		for tile: PathPuzzleTile in _tiles:
			tile.reset_tile()


## Apaga el bucle en el instante en que Steven pisa la primera baldosa.
func _take_control_from_demo() -> void:
	_cancel_demo_loop(true)
	_start_player_hints()


func _start_player_hints() -> void:
	_hint_timer.wait_time = maxf(hint_interval, 0.2)
	_hint_timer.start()
	_hint_current_tile()


## Tras una pisada fuera de orden vuelve al inicio y reactiva la demo si está habilitada.
func _restart_after_mistake() -> void:
	_reset_path(false, false)
	if demo_enabled:
		_start_demo_loop()
	else:
		_start_player_hints()


func _hint_current_tile() -> void:
	if _path_index >= 0 and _path_index < _path_tiles.size():
		_path_tiles[_path_index].hint()


func _on_hint_timeout() -> void:
	if _phase == Phase.PATH and not _dialogue.is_active() and not _resetting and not is_demo_playing:
		_hint_current_tile()


func _on_tile_stepped(tile: PathPuzzleTile) -> void:
	if _phase != Phase.PATH or _dialogue.is_active() or _resetting:
		return
	# Modo Fácil: cualquier baldosa responde con luz y sonido, aunque no sea del
	# camino. Si además es de la última fila, el puzle se completa al instante.
	if _easy_mode:
		if is_demo_playing:
			_cancel_demo_loop(true)
		if tile.grid_row >= _last_row:
			_complete_easy_puzzle(tile)
		else:
			tile.flash_step()
		return
	if is_demo_playing:
		# Solo pisar la #1 entrega el control al jugador y corta el bucle por completo.
		# Las demás pisadas durante la demo se ignoran: todavía no es el turno del jugador.
		if tile == _path_tiles[0]:
			_take_control_from_demo()
		else:
			return
	var step: int = tile.path_index
	if step < 0 or step != _path_index:
		_register_mistake(tile)
		return

	tile.mark_done()
	GameManager.increment_experience(&"pearl_path_steps")
	_path_index += 1
	if _path_index >= _path_tiles.size():
		_on_puzzle_solved()
	else:
		_hint_current_tile()
		_refresh_objective()


## Penalización ligera: se registra en GameManager y el camino vuelve al inicio.
func _register_mistake(tile: PathPuzzleTile) -> void:
	_resetting = true
	GameManager.increment_experience(&"pearl_path_mistakes")
	_show_toast("¡Baldosa fuera de orden! Vuelta a la primera.")
	_error_player.play()
	tile.flash_wrong()
	if is_demo_playing:
		_cancel_demo_loop(false)
	if _reset_tween != null:
		_reset_tween.kill()
	_reset_tween = create_tween()
	_reset_tween.tween_interval(0.35)
	_reset_tween.tween_callback(_restart_after_mistake)


## Modo Fácil: pisa cualquier baldosa de la última fila y el camino se da por
## completado, con la escalera entera emergiendo de inmediato.
func _complete_easy_puzzle(tile: PathPuzzleTile) -> void:
	_cancel_demo_loop(false)
	_hint_timer.stop()
	tile.play_note()
	tile.mark_done()
	for path_tile: PathPuzzleTile in _path_tiles:
		if path_tile != tile:
			path_tile.mark_done()
	_path_index = _path_tiles.size()
	_on_puzzle_solved(true)


func _on_puzzle_solved(instant: bool = false) -> void:
	GameManager.log_experience(&"pearl_puzzle_solved", true)
	GameManager.set_checkpoint(_stairs_respawn.global_transform)
	_cancel_demo_loop(false)
	_hint_timer.stop()
	for tile: PathPuzzleTile in _tiles:
		tile.set_input_enabled(false)
	_set_phase(Phase.STAIRS)
	if instant:
		_stairs.deploy(true)
	else:
		var tween: Tween = create_tween()
		tween.tween_interval(stairs_delay)
		tween.tween_callback(_stairs.deploy.bind(false))
	_show_toast("¡Camino completado!")
	_dialogue.start_dialogue(AXE_LINES)


# --- Escalera y hachas --------------------------------------------------------

func _on_stairs_raised() -> void:
	GameManager.log_experience(&"pearl_stairs_raised", true)
	for axe: SwingingAxe in _axes:
		axe.appear(true)
	_apply_axe_difficulty()


func _restore_stairs() -> void:
	_cancel_demo_loop(false)
	_hint_timer.stop()
	for tile: PathPuzzleTile in _path_tiles:
		tile.mark_done()
	_stairs.reset(true)
	_stairs.deploy(true)
	for axe: SwingingAxe in _axes:
		axe.appear(true)
	_apply_axe_difficulty()
	GameManager.set_checkpoint(_stairs_respawn.global_transform)


## Ajusta el daño de las hachas a la dificultad. En Modo Fácil siguen oscilando,
## pero su área de daño y empuje queda desactivada; en Media/Difícil golpean
## con el daño base de GameManager (20/35).
func _apply_axe_difficulty() -> void:
	var damage: int = GameManager.get_hazard_damage()
	for axe: SwingingAxe in _axes:
		axe.damage = damage
		if _easy_mode:
			axe.set_damage_enabled(false)


func _on_steven_respawn_requested() -> void:
	GameManager.increment_experience(&"pearl_axe_defeats")
	GameManager.handle_player_death(&"axe")


func _on_axe_hit_player(damaged: bool) -> void:
	GameManager.increment_experience(&"pearl_axe_hits" if damaged else &"pearl_axe_blocked")
	if damaged and _steven.health > 0:
		_show_toast("¡Cuidado con la hacha!")


# --- Salida ------------------------------------------------------------------

func _clear_room() -> void:
	if _phase != Phase.STAIRS:
		return
	_set_phase(Phase.CLEARED)
	GameManager.log_experience(&"pearl_room_cleared", true)
	GameManager.log_experience(&"pearl_clear_attempt", GameManager.get_experience(&"pearl_attempts", 1))
	GameManager.set_checkpoint(_top_respawn.global_transform)
	# Las hachas SIGUEN oscilando: solo se desactiva su daño para no arruinar la victoria.
	for axe: SwingingAxe in _axes:
		axe.set_damage_enabled(false)
	_open_door(true)
	_celebration.reveal()
	_show_toast("¡Cámara de Perla superada!")
	_dialogue.start_dialogue(CLEAR_LINES)


func _enter_exit() -> void:
	if _phase == Phase.EXITING:
		return
	_set_phase(Phase.EXITING)
	GameManager.log_experience(&"pearl_exit_reached", true)
	# La última ráfaga de globos y confeti se ve antes del fundido a Garnet.
	_launch_burst()
	# Aquí: SFX de la puerta + animación de Steven entrando.
	if not next_room_path.is_empty() and ResourceLoader.exists(next_room_path):
		_steven.set_controls_enabled(false)
		await get_tree().create_timer(BURST_EXIT_DELAY).timeout
		GameManager.change_room(next_room_path)
		return
	_dialogue.start_dialogue(EXIT_PLACEHOLDER_LINES)


func _restore_cleared() -> void:
	_restore_stairs()
	_open_door(false)
	_enable_exit()
	_celebration.reveal()
	GameManager.set_checkpoint(_top_respawn.global_transform)
	_set_phase(Phase.CLEARED)


## Gira el portón sobre su bisagra hasta dejar a la vista el fondo negro (GoalPortal).
func _open_door(animate: bool) -> void:
	_door_blocker_shape.set_deferred(&"disabled", true)
	var material: StandardMaterial3D = _door_indicator.get_surface_override_material(0) as StandardMaterial3D
	if material != null:
		material.emission = Color(0.35, 1.0, 0.65)
		material.emission_energy_multiplier = 3.0
	var open_angle: float = deg_to_rad(DOOR_OPEN_ANGLE_DEGREES)
	if not animate:
		_door_hinge.rotation.y = open_angle
		return
	# Aquí: SFX de puerta abriéndose y luz del indicador encendida.
	if _door_tween != null:
		_door_tween.kill()
	_door_tween = create_tween()
	_door_tween.tween_property(_door_hinge, "rotation:y", open_angle, 1.1) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_launch_burst()


# --- Explosión final ---------------------------------------------------------

## Configura los GPUParticles3D: estrellas amarillas + confeti de tres colores.
## Todas las partículas salen de la puerta hacia +Z (el interior de la sala).
func _configure_bursts() -> void:
	_configure_particle_system(_star_burst, Color(1.0, 0.86, 0.18), Vector2(0.36, 0.36), true)
	var colors: Array[Color] = [
		Color(1.0, 0.88, 0.2),
		Color(0.3, 0.9, 1.0),
		Color(1.0, 0.45, 0.72),
	]
	for i: int in _confetti_bursts.size():
		_configure_particle_system(_confetti_bursts[i], colors[i], Vector2(0.14, 0.24), false)


func _configure_particle_system(
	particles: GPUParticles3D, color: Color, size: Vector2, is_star: bool
) -> void:
	if particles == null:
		return
	var process: ParticleProcessMaterial = ParticleProcessMaterial.new()
	process.direction = Vector3(0.0, 0.35, 1.0)
	process.spread = 28.0
	process.initial_velocity_min = 3.5
	process.initial_velocity_max = 6.5
	process.gravity = Vector3(0.0, -0.6, 0.0)
	process.linear_accel_min = -0.4
	process.linear_accel_max = 0.8
	process.angular_velocity_min = -180.0
	process.angular_velocity_max = 180.0
	process.scale_min = 0.7
	process.scale_max = 1.3
	particles.process_material = process

	var quad: QuadMesh = QuadMesh.new()
	quad.size = size
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 1.6 if is_star else 0.9
	if is_star:
		# Textura de estrella generada por código: no hace falta importar un asset.
		material.albedo_texture = _make_star_texture()
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	quad.material = material
	particles.draw_pass_1 = quad
	particles.one_shot = true
	particles.emitting = false


func _make_star_texture() -> ImageTexture:
	var side: int = 64
	var image: Image = Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	var star := PackedVector2Array()
	for i: int in 10:
		var angle: float = -PI * 0.5 + float(i) * PI / 5.0
		var radius: float = 0.92 if i % 2 == 0 else 0.4
		star.append(Vector2(cos(angle), sin(angle)) * radius)
	for y: int in side:
		for x: int in side:
			var point := Vector2(
				(float(x) + 0.5) / float(side) * 2.0 - 1.0,
				(float(y) + 0.5) / float(side) * 2.0 - 1.0
			)
			if Geometry2D.is_point_in_polygon(point, star):
				image.set_pixel(x, y, Color(1.0, 0.95, 0.55, 1.0))
	return ImageTexture.create_from_image(image)


func _launch_burst() -> void:
	_star_burst.restart()
	_star_burst.emitting = true
	for particles: GPUParticles3D in _confetti_bursts:
		particles.restart()
		particles.emitting = true


func _enable_exit() -> void:
	_exit_threshold.set_deferred(&"monitoring", auto_exit_on_walk_in)
	# Si Steven ya está dentro cuando se activa, Godot no emite body_entered:
	# se comprueba tras un frame para no perder la salida automática.
	call_deferred("_refresh_exit_overlaps")


func _refresh_exit_overlaps() -> void:
	if not auto_exit_on_walk_in or _phase != Phase.CLEARED or _dialogue.is_active():
		return
	for body: Node3D in _exit_threshold.get_overlapping_bodies():
		if body is Steven3D:
			_enter_exit()
			return


# --- UI ----------------------------------------------------------------------

func _set_phase(phase: Phase) -> void:
	_phase = phase
	_refresh_objective()


func _refresh_objective() -> void:
	if _dialogue.is_active():
		_set_objective("")
		return
	match _phase:
		Phase.PATH:
			var repeat_hint: String = "botón E" if GameManager.is_mobile_device() else "E"
			_set_objective(
				"Sigue las baldosas iluminadas: %d / %d  ·  %s para repetir."
				% [mini(_path_index + 1, _path_tiles.size()), _path_tiles.size(), repeat_hint]
			)
		Phase.STAIRS:
			_set_objective("Sube la escalera esquivando las hachas.", 5.0)
		Phase.CLEARED:
			_set_objective("Acércate a la puerta de arriba.")
		_:
			_set_objective("")


func _set_objective(text: String, hold: float = 0.0) -> void:
	if _objective_tween != null:
		_objective_tween.kill()
		_objective_tween = null
	_objective_label.text = text
	_objective_panel.visible = not text.is_empty()
	_objective_panel.modulate.a = 1.0
	_objective_panel.reset_size()
	if text.is_empty() or hold <= 0.0:
		return
	_objective_tween = create_tween()
	_objective_tween.tween_interval(hold)
	_objective_tween.tween_property(_objective_panel, "modulate:a", 0.0, 0.5)
	_objective_tween.tween_callback(_objective_panel.hide)


func get_objective_text() -> String:
	return _objective_label.text if _objective_panel.visible else ""


func _update_health_label(current: int, maximum: int) -> void:
	_health_bar.set_health(current, maximum)


func _show_toast(text: String) -> void:
	if _toast_tween != null:
		_toast_tween.kill()
	_toast_label.text = text
	_toast_label.visible = true
	_toast_label.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.tween_interval(1.4)
	_toast_tween.tween_property(_toast_label, "modulate:a", 0.0, 0.6)
	_toast_tween.tween_callback(_toast_label.hide)


# --- Señales -----------------------------------------------------------------

func _on_dialogue_started() -> void:
	_steven.set_controls_enabled(false)
	_set_objective("")


func _on_dialogue_finished() -> void:
	_steven.set_controls_enabled(true)
	match _phase:
		Phase.INTRO:
			GameManager.log_experience(&"pearl_entry_seen", true)
			_start_path()
		Phase.CLEARED:
			_enable_exit()
			_refresh_objective()
		Phase.EXITING:
			_set_phase(Phase.CLEARED)
		_:
			_refresh_objective()


func _on_top_body_entered(body: Node3D) -> void:
	if body is Steven3D:
		_clear_room()


func _on_exit_threshold_body_entered(body: Node3D) -> void:
	if body is Steven3D and _phase == Phase.CLEARED and not _dialogue.is_active():
		_enter_exit()
