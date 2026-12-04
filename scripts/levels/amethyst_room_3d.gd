extends Node3D
## Cámara 1: Cuarto de Amatista (Bloque 2).
## Flujo: entrada -> la bola gigante persigue a Steven rampa abajo -> el pasillo se estrecha
## junto al vacío -> balcón final: se abre la puerta con globos/estrellas y, al acercarse,
## Steven pasa solo a la Cámara 2 (sin pulsar E). Caer al vacío o ser aplastado = reintento
## rápido desde el último checkpoint.
## Música: asignar el tema de la cámara en el nodo "Music" (AudioStreamPlayer).

enum Phase { INTRO, RUNNING, CLEARED, EXITING }

const ENTRY_LINES: Array[Dictionary] = [
	{"speaker": "Amatista", "text": "¡Bienvenido a mi cámara, Steven! Espero que hayas calentado esas piernas..."},
	{"speaker": "Steven", "text": "¿Eh? ¿Qué es ese ruido...?"},
]

const CLEAR_LINES: Array[Dictionary] = [
	{"speaker": "", "text": "(La puerta del balcón se abre entre globos y estrellas amarillas.)"},
	{"speaker": "Steven", "text": "¡Uf! ¡Superé la cámara de Amatista!"},
]

const EXIT_PLACEHOLDER_LINES: Array[Dictionary] = [
	{"speaker": "", "text": "(Punto de transición: aquí empieza la Cámara 2 de Perla, que se construye en el Bloque 3.)"},
]

const DOOR_OPEN_HEIGHT: float = 4.2
const CAUSE_FALL: StringName = &"fall"
const CAUSE_CRUSH: StringName = &"crush"
## Etapas del recorrido: [x mínima de Steven, texto del objetivo, segundos visible].
const RUN_STAGES: Array[Array] = [
	[-INF, "¡Corre rampa abajo! La bola viene detrás.", 4.0],
	[28.0, "Cuidado: el pasillo se estrecha junto al vacío. Pégate a la pared.", 4.0],
	[52.0, "¡Ya casi! Llega al balcón.", 3.0],
]

## Metros por detrás de Steven donde reaparece la bola al reintentar.
@export var boulder_respawn_lead: float = 7.0
## Escena de la Cámara 2 (Perla). Si queda vacío, se muestra un aviso de transición.
@export_file("*.tscn") var next_room_path: String = ""
## Si es true, basta con cruzar la puerta para salir (sin pulsar E).
@export var auto_exit_on_walk_in: bool = true

var _phase: Phase = Phase.INTRO
var _fail_cause: StringName = &""
var _door_closed_y: float = 0.0
var _run_stage: int = -1
## Dificultad leída de GameManager en _ready(); en Fácil la bola es inofensiva.
var _easy_mode: bool = false
var _objective_tween: Tween
var _toast_tween: Tween

@onready var _steven: Steven3D = $Steven3D
@onready var _spawn_point: Marker3D = $SpawnPoint
@onready var _boulder: GiantBoulder = $GiantBoulder
@onready var _boulder_path: Path3D = $BoulderPath
@onready var _easy_gap_bridge: CSGBox3D = $EasyGapBridge
@onready var _easy_void_bridge: CSGBox3D = $EasyVoidBridge
@onready var _void_zone: Area3D = $VoidZone
@onready var _checkpoints: Node3D = $Checkpoints
@onready var _balcony_trigger: Area3D = $Balcony/BalconyTrigger
@onready var _balcony_respawn: Marker3D = $Balcony/BalconyRespawn
@onready var _door_panel: Node3D = $Balcony/DoorPanel
@onready var _exit_threshold: Area3D = $Balcony/ExitThreshold
@onready var _door_blocker_shape: CollisionShape3D = $Balcony/DoorBlocker/Shape
@onready var _celebration: Node3D = $Balcony/Celebration
@onready var _dialogue: DialogueBox = $DialogueBox
@onready var _objective_panel: PanelContainer = $Hud/Objective
@onready var _objective_label: Label = $Hud/Objective/ObjectiveLabel
@onready var _health_bar: HealthBar = $Hud/HealthBar
@onready var _toast_label: Label = $Hud/ToastLabel


func _ready() -> void:
	GameManager.set_current_room(scene_file_path)
	var attempt: int = GameManager.increment_experience(&"amethyst_attempts")
	_steven.place_at(GameManager.get_spawn_transform(_spawn_point.global_transform))
	_apply_difficulty()
	_boulder.target = _steven
	_boulder.reset_behind(_steven.global_position, boulder_respawn_lead)
	_door_closed_y = _door_panel.position.y
	_celebration.visible = false
	_toast_label.visible = false
	_connect_signals()
	_update_health_label(_steven.health, _steven.max_health)

	if GameManager.has_experience(&"amethyst_room_cleared"):
		# Reintento después de superar la sala: todo queda abierto.
		_boulder.stop()
		_boulder.hide()
		_open_door(false)
		_enable_exit()
		_set_phase(Phase.CLEARED)
	elif not GameManager.has_experience(&"amethyst_entry_seen"):
		_set_phase(Phase.INTRO)
		_dialogue.start_dialogue.call_deferred(ENTRY_LINES)
	else:
		_start_run()
		if attempt > 1:
			_show_toast("¡Otra vez! Intento %d" % attempt)


func _physics_process(_delta: float) -> void:
	if _phase == Phase.RUNNING:
		_update_run_stage()


func is_easy_mode() -> bool:
	return _easy_mode


## Aplica la dificultad elegida en el menú. En Fácil la bola persigue sin dañar
## y aparecen dos pisos invisibles sobre el hueco y el vacío de las rocas.
func _apply_difficulty() -> void:
	_easy_mode = GameManager.difficulty == GameManager.DIFFICULTY_EASY
	if _easy_gap_bridge != null:
		_easy_gap_bridge.use_collision = _easy_mode
	if _easy_void_bridge != null:
		_easy_void_bridge.use_collision = _easy_mode
	_boulder.set_harmless(_easy_mode)
	if _easy_mode and _boulder_path != null and _boulder_path.curve != null:
		# La bola no debe perseguir el tramo final del camino, que se desvía al vacío.
		_boulder.safe_max_offset = _boulder_path.curve.get_closest_offset(
			_boulder_path.to_local(Vector3(53.0, 0.0, 5.2497444))
		)


# --- Flujo -------------------------------------------------------------------

func _connect_signals() -> void:
	_steven.health_changed.connect(_update_health_label)
	_steven.respawn_requested.connect(_on_steven_respawn_requested)
	_boulder.started_rolling.connect(_on_boulder_started_rolling)
	_dialogue.dialogue_started.connect(_on_dialogue_started)
	_dialogue.dialogue_finished.connect(_on_dialogue_finished)
	_void_zone.body_entered.connect(_on_void_body_entered)
	_balcony_trigger.body_entered.connect(_on_balcony_body_entered)
	_exit_threshold.body_entered.connect(_on_exit_threshold_body_entered)
	for child: Node in _checkpoints.get_children():
		var checkpoint: Area3D = child as Area3D
		if checkpoint != null:
			checkpoint.body_entered.connect(_on_checkpoint_body_entered.bind(checkpoint))


func _set_phase(phase: Phase) -> void:
	_phase = phase
	_refresh_objective()


func _start_run() -> void:
	_run_stage = -1
	_set_phase(Phase.RUNNING)
	_boulder.arm()


## Cambia el objetivo según el tramo en el que va Steven (solo hacia delante).
func _update_run_stage() -> void:
	var x: float = _steven.global_position.x
	var stage: int = _run_stage
	for i: int in RUN_STAGES.size():
		if x >= float(RUN_STAGES[i][0]):
			stage = maxi(stage, i)
	if stage != _run_stage:
		_run_stage = stage
		_set_objective(str(RUN_STAGES[stage][1]), float(RUN_STAGES[stage][2]))


func _fail(cause: StringName) -> void:
	if not _fail_cause.is_empty():
		return
	_fail_cause = cause
	_boulder.stop()
	GameManager.increment_experience(&"amethyst_falls" if cause == CAUSE_FALL else &"amethyst_crushes")
	# Aquí: SFX de caída/golpe y animación de Steven antes del fundido.
	GameManager.handle_player_death(cause)


func _clear_room() -> void:
	_set_phase(Phase.CLEARED)
	GameManager.log_experience(&"amethyst_room_cleared", true)
	GameManager.log_experience(&"amethyst_clear_attempt", GameManager.get_experience(&"amethyst_attempts", 1))
	GameManager.set_checkpoint(_balcony_respawn.global_transform)
	# La persecución termina al llegar al balcón: la bola no debe alcanzar a Steven
	# durante el diálogo de celebración ni en el umbral de la puerta.
	_boulder.stop()
	_open_door(true)
	_play_celebration()
	_show_toast("¡Cámara de Amatista superada!")
	_dialogue.start_dialogue(CLEAR_LINES)


func _enter_exit() -> void:
	_set_phase(Phase.EXITING)
	_set_objective("")
	GameManager.log_experience(&"amethyst_exit_reached", true)
	# Aquí: SFX de la puerta + animación de Steven entrando.
	if not next_room_path.is_empty() and ResourceLoader.exists(next_room_path):
		_steven.set_controls_enabled(false)
		GameManager.change_room(next_room_path)
		return
	_dialogue.start_dialogue(EXIT_PLACEHOLDER_LINES)


# --- Puerta y celebración ----------------------------------------------------

func _open_door(animate: bool) -> void:
	var open_y: float = _door_closed_y + DOOR_OPEN_HEIGHT
	# El hueco queda libre en cuanto empieza a abrirse (la hoja sube por encima de Steven).
	_door_blocker_shape.set_deferred(&"disabled", true)
	if not animate:
		_door_panel.position.y = open_y
		return
	# Aquí: SFX de puerta de piedra abriéndose.
	var tween: Tween = create_tween()
	tween.tween_property(_door_panel, "position:y", open_y, 1.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


## Placeholder de globos y estrellas amarillas: suben y luego flotan.
## Aquí: reemplazar/acompañar con GPUParticles3D de confeti y SFX de fanfarria.
func _play_celebration() -> void:
	_celebration.visible = true
	for child: Node in _celebration.get_children():
		var item: Node3D = child as Node3D
		if item == null:
			continue
		var base: Vector3 = item.position
		var rise: float = randf_range(2.5, 4.5)
		var rise_time: float = randf_range(2.0, 3.2)
		var tween: Tween = create_tween()
		tween.tween_property(item, "position:y", base.y + rise, rise_time) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tween.tween_callback(_bob_item.bind(item, base.y + rise))


func _bob_item(item: Node3D, center_y: float) -> void:
	var tween: Tween = create_tween().set_loops()
	tween.tween_property(item, "position:y", center_y + 0.25, 1.1).set_trans(Tween.TRANS_SINE)
	tween.tween_property(item, "position:y", center_y - 0.25, 1.1).set_trans(Tween.TRANS_SINE)


# --- UI ----------------------------------------------------------------------

## Objetivo según la fase. Durante la carrera lo controla `_update_run_stage()`.
func _refresh_objective() -> void:
	if _dialogue.is_active():
		_set_objective("")
		return
	match _phase:
		Phase.RUNNING:
			if _run_stage >= 0:
				return
			_update_run_stage()
		Phase.CLEARED:
			_set_objective("Acércate a la puerta del balcón.")
		_:
			_set_objective("")


## Muestra un objetivo; con `hold` > 0 se desvanece solo tras esos segundos.
## Texto vacío = ocultar. Siempre cancela el desvanecimiento anterior.
func _set_objective(text: String, hold: float = 0.0) -> void:
	if _objective_tween != null:
		_objective_tween.kill()
		_objective_tween = null
	_objective_label.text = text
	_objective_panel.visible = not text.is_empty()
	_objective_panel.modulate.a = 1.0
	# Un PanelContainer no se encoge solo: se recalcula su tamaño con cada texto nuevo.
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
	# Cancela el aviso anterior para que su desvanecimiento no oculte el nuevo.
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

func _on_steven_respawn_requested() -> void:
	# Si el vacío no registró la causa antes, fue la bola (o el límite de caída de Steven).
	_fail(CAUSE_CRUSH if _steven.global_position.y > -2.0 else CAUSE_FALL)


func _on_boulder_started_rolling() -> void:
	# Aquí: sacudida de cámara y SFX/música de persecución.
	_show_toast("¡¡LA BOLA!!")


func _on_dialogue_started() -> void:
	_steven.set_controls_enabled(false)
	_set_objective("")


func _on_dialogue_finished() -> void:
	_steven.set_controls_enabled(true)
	match _phase:
		Phase.INTRO:
			GameManager.log_experience(&"amethyst_entry_seen", true)
			_start_run()
		Phase.CLEARED:
			_enable_exit()
			_refresh_objective()
		Phase.EXITING:
			_set_phase(Phase.CLEARED)


func _on_void_body_entered(body: Node3D) -> void:
	var steven: Steven3D = body as Steven3D
	if steven == null:
		return
	_fail(CAUSE_FALL)
	steven.request_respawn()


func _on_checkpoint_body_entered(body: Node3D, checkpoint: Area3D) -> void:
	if not body is Steven3D or _phase != Phase.RUNNING:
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
	# Aquí: SFX y brillo del cristal del checkpoint.
	_show_toast("Checkpoint")


func _on_balcony_body_entered(body: Node3D) -> void:
	if body is Steven3D and _phase == Phase.RUNNING:
		_clear_room()


## Activa el umbral automático del pasillo de salida.
func _enable_exit() -> void:
	_exit_threshold.set_deferred(&"monitoring", auto_exit_on_walk_in)
	# Si Steven ya está dentro cuando se activa, Godot no emite body_entered:
	# se comprueba tras un frame para que la salida no se pierda.
	call_deferred("_refresh_exit_overlaps")


func _refresh_exit_overlaps() -> void:
	if not auto_exit_on_walk_in or _phase != Phase.CLEARED or _dialogue.is_active():
		return
	for body: Node3D in _exit_threshold.get_overlapping_bodies():
		if body is Steven3D:
			_enter_exit()
			return


func _on_exit_threshold_body_entered(body: Node3D) -> void:
	if body is Steven3D and _phase == Phase.CLEARED and not _dialogue.is_active():
		_enter_exit()
