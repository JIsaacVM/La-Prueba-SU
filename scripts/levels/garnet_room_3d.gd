extends Node3D
## Cámara 3: Cuarto de Garnet (Bloque 4).
## Flujo lineal: entrada -> bloques sobre lava con fuego en ola -> rellano ->
## mazo dentado -> en Modo Fácil (rigged) el mazo se detiene justo encima de
## Steven -> puente oculto sobre la lava -> puerta doble de estrellas al fondo ->
## transición al Pasillo Final. Sin desvío lateral ni ruta superior.
## La revelación de las Gemas ocurre en el Pasillo Final, desde el balcón alto.
## Caer a la lava (o quedarse sin salud bajo el mazo) = reintento desde el checkpoint.
## Música: asignar el tema de la cámara en el nodo "Music" (AudioStreamPlayer).

enum Phase { INTRO, PLAYING, CLEARED, EXITING }
## Modo de dificultad de la cámara. En Fácil el mazo está amañado y el puente
## oculto sobre la lava existe; en Medio/Imposible hay que saltar los bloques.
enum Difficulty { EASY, MEDIUM, IMPOSSIBLE }

const ENTRY_LINES: Array[Dictionary] = [
	{"speaker": "Garnet", "text": "Esta es mi cámara, Steven. La última."},
	{"speaker": "Steven", "text": "¿L-lava? ...Está bien. ¡Puedo hacerlo!"},
]

const NOTICE_LINES: Array[Dictionary] = [
	{"speaker": "Steven", "text": "¿Eh...? ¿Se detuvo justo encima de mí?"},
	{"speaker": "Steven", "text": "...No me ha hecho daño. Todo está... arreglado."},
]

const EXIT_PLACEHOLDER_LINES: Array[Dictionary] = [
	{"speaker": "", "text": "(Punto de transición: aquí empieza la pasarela final hacia la puerta donde esperan las Gemas — Bloque 5.)"},
]

const CAUSE_LAVA: StringName = &"lava"
const CAUSE_CRUSH: StringName = &"crush"
const AUTO_NOTICE: StringName = &"notice"
const DOOR_SLIDE: float = 2.1
## Etapas del recorrido según la Z de Steven: [z máxima, texto, segundos visible].
const RUN_STAGES: Array[Array] = [
	[INF, "Cruza los bloques sobre la lava: salta las ranuras y esquiva el fuego.", 5.0],
	[-9.5, "Cruza bajo el mazo sin que te alcance.", 5.0],
	[-18.0, "Sigue hasta la puerta doble de estrellas.", 4.0],
]

## Modo de dificultad. En Fácil se activan el amaño del mazo y el puente oculto;
## en Medio/Imposible el recorrido es real y las trampas restan salud.
@export var difficulty: Difficulty = Difficulty.EASY
## Metros a la redonda del mazo para contar que Steven "vivió" un golpe de cerca.
@export var crusher_witness_distance: float = 8.0
## Bloque 5: asignar aquí la escena de la pasarela final.
@export_file("*.tscn") var next_room_path: String = ""
## Si es true, basta con cruzar la puerta doble y entrar al pasillo para salir (sin E).
@export var auto_exit_on_walk_in: bool = true

var _phase: Phase = Phase.INTRO
var _fail_cause: StringName = &""
var _run_stage: int = -1
var _auto_kind: StringName = &""
var _controls_locked_by_dialogue: bool = false
var _leaf_left_x: float = 0.0
var _leaf_right_x: float = 0.0
var _objective_tween: Tween
var _toast_tween: Tween
var _flame_time: float = 0.0
## El puente oculto se revela tras sobrevivir al mazo en Modo Fácil.
var _barrier_unlocked: bool = false
## Bloquea reintentos simultáneos: la lava no puede disparar "Intento 2" y "3" en el mismo salto.
var is_respawning: bool = false
## Puente invisible del Modo Fácil: material y tween de brillo.
var _barrier_material: StandardMaterial3D
var _barrier_tween: Tween

const BARRIER_GLOW_ALPHA: float = 0.18
const BARRIER_GLOW_EMISSION: float = 1.5

@onready var _steven: Steven3D = $Steven3D
@onready var _spawn_point: Marker3D = $SpawnPoint
@onready var _crusher: ToothedCrusher = $ToothedCrusher
@onready var _lava_zone: Area3D = $Lava/LavaZone
@onready var _checkpoints: Node3D = $Checkpoints
@onready var _end_trigger: Area3D = $Exit/EndTrigger
@onready var _end_respawn: Marker3D = $Exit/EndRespawn
@onready var _leaf_left: Node3D = $Exit/LeafLeft
@onready var _leaf_right: Node3D = $Exit/LeafRight
@onready var _door_blocker_shape: CollisionShape3D = $Exit/DoorBlocker/Shape
@onready var _exit_threshold: Area3D = $Exit/ExitThreshold
@onready var _flames: Node3D = $Decor/Flames
@onready var _lava_lights: Node3D = $Lava/Lights
@onready var _barrier: CSGBox3D = $Barrier
@onready var _easy_floor: CSGBox3D = $EasyFloor
@onready var _barrier_glow_zone: Area3D = $BarrierGlowZone
@onready var _dialogue: DialogueBox = $DialogueBox
@onready var _objective_panel: PanelContainer = $Hud/Objective
@onready var _objective_label: Label = $Hud/Objective/ObjectiveLabel
@onready var _health_bar: HealthBar = $Hud/HealthBar
@onready var _toast_label: Label = $Hud/ToastLabel


const LEVEL_MUSIC: AudioStream = preload("res://assets/audio/music/nivel_3.ogg")


func _ready() -> void:
	is_respawning = false
	GameManager.set_current_room(scene_file_path)
	AudioManager.play_music(LEVEL_MUSIC)
	var attempt: int = GameManager.increment_experience(&"garnet_attempts")
	_steven.place_at(GameManager.get_spawn_transform(_spawn_point.global_transform))
	_leaf_left_x = _leaf_left.position.x
	_leaf_right_x = _leaf_right.position.x
	_toast_label.visible = false
	_objective_panel.visible = false
	_apply_selected_difficulty()
	# El modo Fácil es el único con el mazo amañado y el puente oculto.
	# El resto de modos exige el recorrido real y las trampas restan salud.
	_crusher.rigged = is_easy_mode()
	_configure_barrier()
	_configure_hazards()
	_connect_signals()
	_update_health_label(_steven.health, _steven.max_health)

	# El puente oculto se enciende si Steven ya sobrevivió al mazo en esta partida.
	_barrier_unlocked = is_easy_mode() and GameManager.has_experience(&"garnet_crusher_stops_above")
	if _barrier_unlocked:
		call_deferred(&"_refresh_barrier_glow")

	if GameManager.has_experience(&"garnet_room_cleared"):
		_open_doors(false)
		_enable_exit()
		_set_phase(Phase.CLEARED)
	elif not GameManager.has_experience(&"garnet_entry_seen"):
		_set_phase(Phase.INTRO)
		_dialogue.start_dialogue.call_deferred(ENTRY_LINES)
	else:
		_set_phase(Phase.PLAYING)
		if attempt > 1:
			_show_toast("¡Otra vez! Intento %d" % attempt)


func _process(delta: float) -> void:
	# Llamas y luces de lava parpadeando. Aquí: sustituir por GPUParticles3D de fuego/brasas.
	_flame_time += delta
	var i: int = 0
	for flame: Node in _flames.get_children():
		var f: Node3D = flame as Node3D
		f.scale = Vector3(1.0, 1.0 + 0.25 * sin(_flame_time * 9.0 + float(i) * 1.7), 1.0)
		i += 1
	i = 0
	for light: Node in _lava_lights.get_children():
		(light as OmniLight3D).light_energy = 2.2 + 0.4 * sin(_flame_time * 3.0 + float(i) * 2.3)
		i += 1


func _physics_process(_delta: float) -> void:
	if _phase == Phase.PLAYING:
		_update_run_stage()


# --- Flujo -------------------------------------------------------------------

func _connect_signals() -> void:
	_steven.health_changed.connect(_update_health_label)
	_steven.respawn_requested.connect(_on_steven_respawn_requested)
	_dialogue.dialogue_started.connect(_on_dialogue_started)
	_dialogue.dialogue_finished.connect(_on_dialogue_finished)
	_crusher.stopped_above_player.connect(_on_crusher_stopped_above_player)
	_crusher.slammed.connect(_on_crusher_slammed)
	_crusher.crushed_player.connect(_on_crusher_crushed_player)
	_lava_zone.body_entered.connect(_on_lava_body_entered)
	_end_trigger.body_entered.connect(_on_end_body_entered)
	_exit_threshold.body_entered.connect(_on_exit_threshold_body_entered)
	_barrier_glow_zone.body_entered.connect(_on_barrier_glow_zone_body_entered)
	_barrier_glow_zone.body_exited.connect(_on_barrier_glow_zone_body_exited)
	for child: Node in _checkpoints.get_children():
		var checkpoint: Area3D = child as Area3D
		if checkpoint != null:
			checkpoint.body_entered.connect(_on_checkpoint_body_entered.bind(checkpoint))


func _set_phase(phase: Phase) -> void:
	_phase = phase
	_refresh_objective()


## En Fácil el mazo está amañado y el puente oculto es pisable.
func is_easy_mode() -> bool:
	return difficulty == Difficulty.EASY


## Toma la dificultad elegida en el menú principal y la traduce al enum de la sala.
func _apply_selected_difficulty() -> void:
	match GameManager.difficulty:
		GameManager.DIFFICULTY_EASY:
			difficulty = Difficulty.EASY
		GameManager.DIFFICULTY_IMPOSSIBLE:
			difficulty = Difficulty.IMPOSSIBLE
		_:
			difficulty = Difficulty.MEDIUM


# --- Puente oculto (Modo Fácil) ----------------------------------------------

func _configure_barrier() -> void:
	if _barrier.material is StandardMaterial3D:
		_barrier_material = (_barrier.material as StandardMaterial3D).duplicate()
		_barrier.material = _barrier_material
	var easy: bool = is_easy_mode()
	# En Fácil el puente existe pero es transparente; en Medio/Imposible no hay
	# piso de ayuda y Steven debe saltar los bloques sobre la lava.
	_barrier.use_collision = easy
	_barrier.visible = easy
	# Carril central invisible que tapa todas las ranuras y el lago de lava para
	# poder cruzar caminando en Fácil (a la misma altura que la cima de los bloques).
	if _easy_floor != null:
		_easy_floor.use_collision = easy
		_easy_floor.visible = false
	_barrier_glow_zone.monitoring = easy
	if _barrier_material != null:
		var color: Color = _barrier_material.albedo_color
		color.a = 0.0
		_barrier_material.albedo_color = color
		_barrier_material.emission_energy_multiplier = 0.0


## En Fácil las llamas solo marcan el bloqueo; en Media/Difícil quitan salud.
## El daño sale de GameManager (20 en Media, 35 en Difícil; 100 puntos de vida).
func _configure_hazards() -> void:
	var damage: int = GameManager.get_hazard_damage()
	for hazard: Node in $Hazards.get_children():
		var fire: GapFireTrap = hazard as GapFireTrap
		if fire != null:
			fire.harmless = is_easy_mode()
			fire.damage = damage
	_crusher.crush_instantly = false
	_crusher.damage = damage


## Brilla solo tras sobrevivir al mazo y mientras Steven pisa el puente o su borde.
func _refresh_barrier_glow() -> void:
	if not is_easy_mode() or not _barrier_unlocked:
		_set_barrier_glow(false)
		return
	for body: Node3D in _barrier_glow_zone.get_overlapping_bodies():
		if body is Steven3D:
			_set_barrier_glow(true)
			return
	_set_barrier_glow(false)


func _set_barrier_glow(on: bool) -> void:
	if _barrier_material == null:
		return
	if _barrier_tween != null:
		_barrier_tween.kill()
	var duration: float = 0.22 if on else 0.6
	_barrier_tween = create_tween().set_parallel()
	_barrier_tween.tween_property(
		_barrier_material, "albedo_color:a",
		BARRIER_GLOW_ALPHA if on else 0.0, duration
	)
	_barrier_tween.tween_property(
		_barrier_material, "emission_energy_multiplier",
		BARRIER_GLOW_EMISSION if on else 0.0, duration
	)


func _update_run_stage() -> void:
	var z: float = _steven.global_position.z
	var stage: int = _run_stage
	for i: int in RUN_STAGES.size():
		if z <= float(RUN_STAGES[i][0]):
			stage = maxi(stage, i)
	if stage != _run_stage:
		_run_stage = stage
		_set_objective(str(RUN_STAGES[stage][1]), float(RUN_STAGES[stage][2]))


func _fail(cause: StringName) -> void:
	if is_respawning or not _fail_cause.is_empty():
		return
	is_respawning = true
	_fail_cause = cause
	GameManager.increment_experience(&"garnet_lava_falls" if cause == CAUSE_LAVA else &"garnet_crusher_crushes")
	# Aquí: SFX de lava/golpe y animación de Steven antes del fundido.
	GameManager.handle_player_death(cause)


func _clear_room() -> void:
	_set_phase(Phase.CLEARED)
	GameManager.log_experience(&"garnet_room_cleared", true)
	GameManager.log_experience(&"garnet_lava_crossed", true)
	GameManager.log_experience(&"garnet_crusher_passed", true)
	GameManager.log_experience(&"garnet_clear_attempt", GameManager.get_experience(&"garnet_attempts", 1))
	GameManager.set_checkpoint(_end_respawn.global_transform)
	_open_doors(true)
	_enable_exit()
	_show_toast("La puerta doble se abre...")


func _enter_exit() -> void:
	_set_phase(Phase.EXITING)
	GameManager.log_experience(&"garnet_exit_reached", true)
	# Aquí: SFX de la puerta + animación de Steven entrando.
	if not next_room_path.is_empty() and ResourceLoader.exists(next_room_path):
		_steven.set_controls_enabled(false)
		GameManager.change_room(next_room_path)
		return
	_dialogue.start_dialogue(EXIT_PLACEHOLDER_LINES)


# --- Puerta doble ------------------------------------------------------------

func _open_doors(animate: bool) -> void:
	_door_blocker_shape.set_deferred(&"disabled", true)
	var left_x: float = _leaf_left_x - DOOR_SLIDE
	var right_x: float = _leaf_right_x + DOOR_SLIDE
	if not animate:
		_leaf_left.position.x = left_x
		_leaf_right.position.x = right_x
		return
	# Aquí: SFX de puertas de piedra + destello de las estrellas.
	var tween: Tween = create_tween().set_parallel()
	tween.tween_property(_leaf_left, "position:x", left_x, 1.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(_leaf_right, "position:x", right_x, 1.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)


func _enable_exit() -> void:
	_exit_threshold.set_deferred(&"monitoring", auto_exit_on_walk_in)
	# Si Steven ya está dentro cuando se activa, Godot no emite body_entered:
	# se comprueba tras un frame para no perder la salida automática.
	call_deferred("_refresh_exit_overlaps")


func _refresh_exit_overlaps() -> void:
	if not auto_exit_on_walk_in or _phase != Phase.CLEARED or _is_blocking_dialogue():
		return
	for body: Node3D in _exit_threshold.get_overlapping_bodies():
		if body is Steven3D:
			_enter_exit()
			return


# --- UI ----------------------------------------------------------------------

func _refresh_objective() -> void:
	match _phase:
		Phase.PLAYING:
			if _run_stage < 0:
				_update_run_stage()
		Phase.CLEARED:
			_set_objective("Acércate a la puerta doble de estrellas.")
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
	_toast_tween.tween_interval(1.6)
	_toast_tween.tween_property(_toast_label, "modulate:a", 0.0, 0.6)
	_toast_tween.tween_callback(_toast_label.hide)


# --- Señales -----------------------------------------------------------------

func _on_steven_respawn_requested() -> void:
	if is_respawning:
		return
	_fail(_fail_cause if not _fail_cause.is_empty() else CAUSE_CRUSH)


func _on_lava_body_entered(body: Node3D) -> void:
	var steven: Steven3D = body as Steven3D
	if steven == null or is_respawning or steven.is_respawn_pending():
		return
	_fail(CAUSE_LAVA)
	steven.request_respawn()


func _on_crusher_stopped_above_player() -> void:
	GameManager.increment_experience(&"garnet_crusher_stops_above")
	# Modo Fácil: el mazo amañado se detiene, el puente oculto se revela y la
	# puerta doble se abre de inmediato para que Steven cruce sin obstáculos.
	_barrier_unlocked = true
	call_deferred(&"_refresh_barrier_glow")
	if is_easy_mode() and _phase == Phase.PLAYING:
		_clear_room()
	if GameManager.has_experience(&"garnet_rigging_noticed"):
		return
	GameManager.log_experience(&"garnet_rigging_noticed", true)
	_show_toast("El mazo se ha detenido...")
	_set_objective("Cruza el puente y llega a la puerta doble de estrellas.", 6.0)
	# Comentario de Steven sin frenarle (solo si no hay otra conversación en curso).
	# La frase de "todo está arreglado" solo existe en Fácil: en Media/Imposible
	# el mazo no se detiene y no hay que romper la ficción del peligro real.
	if is_easy_mode() and not _dialogue.is_active():
		_start_auto_dialogue(NOTICE_LINES, AUTO_NOTICE)


func _on_crusher_slammed() -> void:
	if _steven.global_position.distance_to(_crusher.global_position) <= crusher_witness_distance:
		# Steven siente el golpe de cerca: para él el peligro es real.
		GameManager.increment_experience(&"garnet_crusher_slams_witnessed")


func _on_crusher_crushed_player() -> void:
	if is_respawning:
		return
	_fail_cause = CAUSE_CRUSH if _fail_cause.is_empty() else _fail_cause


func _on_barrier_glow_zone_body_entered(body: Node3D) -> void:
	if body is Steven3D:
		_refresh_barrier_glow()


func _on_barrier_glow_zone_body_exited(body: Node3D) -> void:
	if body is Steven3D:
		_refresh_barrier_glow()


func _on_checkpoint_body_entered(body: Node3D, checkpoint: Area3D) -> void:
	if not body is Steven3D or _phase != Phase.PLAYING:
		return
	if not GameManager.checkpoints_enabled():
		return
	var respawn: Marker3D = checkpoint.get_node(^"Respawn") as Marker3D
	if respawn == null:
		return
	var spawn: Transform3D = respawn.global_transform
	if GameManager.has_checkpoint() and GameManager.checkpoint_transform.origin.is_equal_approx(spawn.origin):
		return
	GameManager.set_checkpoint(spawn)
	# Aquí: SFX y brillo del checkpoint.
	_show_toast("Checkpoint")
	# El recorrido es lineal: tras cruzar el mazo, la puerta doble de estrellas
	# se abre sola. Ya no depende de la ruta superior eliminada.
	if checkpoint.name == &"AfterCrusher":
		_clear_room()


func _on_end_body_entered(body: Node3D) -> void:
	if body is Steven3D and _phase == Phase.PLAYING:
		_clear_room()


func _start_auto_dialogue(lines: Array[Dictionary], kind: StringName) -> void:
	_auto_kind = kind
	_dialogue.start_dialogue(lines, true)


func _is_blocking_dialogue() -> bool:
	return _dialogue.is_active() and not _dialogue.is_auto_advancing()


func _on_dialogue_started() -> void:
	# Las conversaciones automáticas (comentarios, avisos) no frenan a Steven.
	if _dialogue.is_auto_advancing():
		return
	_auto_kind = &""
	_controls_locked_by_dialogue = true
	_steven.set_controls_enabled(false)
	_set_objective("")


func _on_dialogue_finished() -> void:
	_auto_kind = &""
	if _controls_locked_by_dialogue:
		_controls_locked_by_dialogue = false
		_steven.set_controls_enabled(true)
	match _phase:
		Phase.INTRO:
			GameManager.log_experience(&"garnet_entry_seen", true)
			_set_phase(Phase.PLAYING)
		Phase.EXITING:
			_set_phase(Phase.CLEARED)
		_:
			_refresh_objective()


func _on_exit_threshold_body_entered(body: Node3D) -> void:
	if body is Steven3D and _phase == Phase.CLEARED and not _is_blocking_dialogue():
		_enter_exit()
