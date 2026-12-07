extends Node3D
## Sala del Templo en 3D (Bloque 1, versión ágil).
## Flujo: charla corta (incluye la advertencia de Garnet) -> la puerta del Templo, detrás
## de las Gemas, se ilumina y se abre -> Steven entra (E) -> transición de estrella negra
## hacia la Cámara 1 (Amatista).
## Música: asignar el tema del Templo en el nodo "Music" (AudioStreamPlayer).

enum Phase { INTRO, DOOR_OPEN, EXITING }

const STAR_INACTIVE_COLOR: Color = Color(0.45, 0.36, 0.5)
const STAR_ACTIVE_COLOR: Color = Color(1.0, 0.6, 0.85)
const STAR_ACTIVE_ENERGY: float = 4.0
const PORTAL_ACTIVE_ENERGY: float = 3.0
const GEM_LIGHT_ENERGY: float = 3.5
const DOOR_LIGHT_ENERGY: float = 4.0
const DOOR_SLIDE: float = 1.7

const INTRO_LINES: Array[Dictionary] = [
	{"speaker": "Steven", "text": "Ganarles en Calamidades culinarias no cuenta. ¡Quiero una prueba de verdad!"},
	{"speaker": "Perla", "text": "Entonces alteraremos el Templo: tres cámaras, una de cada una de nosotras."},
	{"speaker": "Amatista", "text": "Y al final, una puerta. Ahí te esperamos."},
	{"speaker": "Garnet", "text": "Esto no será fácil. Ten mucho cuidado.", "event": &"activate_door"},
	{"speaker": "Las Gemas", "text": "¡Buena suerte, Steven!"},
]

const GEM_REMINDER_LINES: Array[Dictionary] = [
	{"speaker": "Garnet", "text": "La puerta está abierta. Te esperamos al final."},
]

const EXIT_PLACEHOLDER_LINES: Array[Dictionary] = [
	{"speaker": "", "text": "(Punto de transición: no hay escena asignada en next_room_path.)"},
]

## Escena de la Cámara 1 (Amatista). Si queda vacío, se muestra un aviso.
@export_file("*.tscn") var next_room_path: String = ""

var _phase: Phase = Phase.INTRO
var _player_in_talk_area: bool = false
var _player_in_door_area: bool = false
var _star_base_scale: Vector3 = Vector3.ONE
var _door_tween: Tween
var _pulse_tween: Tween
var _star_material: StandardMaterial3D
var _portal_material: StandardMaterial3D
var _left_closed_x: float = 0.0
var _right_closed_x: float = 0.0

@onready var _steven: Steven3D = $Steven3D
@onready var _spawn_point: Marker3D = $SpawnPoint
@onready var _dialogue: DialogueBox = $DialogueBox
@onready var _talk_area: Area3D = $Gems/TalkArea
@onready var _talk_prompt: Label3D = $Gems/TalkPrompt
@onready var _exit_door: Area3D = $TempleDoor/ExitDoor
@onready var _door_prompt: Label3D = $TempleDoor/DoorPrompt
@onready var _door_star: CSGPolygon3D = $TempleDoor/Star
@onready var _door_portal: MeshInstance3D = $TempleDoor/Portal
@onready var _door_left: Node3D = $TempleDoor/LeafLeft
@onready var _door_right: Node3D = $TempleDoor/LeafRight
@onready var _door_light: OmniLight3D = $TempleDoor/DoorLight
@onready var _gem_lights: Node3D = $TempleDoor/GemLights
@onready var _objective_label: Label = $Hud/Objective/ObjectiveLabel
@onready var _objective_panel: PanelContainer = $Hud/Objective
@onready var _health_bar: HealthBar = $Hud/HealthBar
@onready var _controls_hint: Label = $Hud/ControlsHint


func _ready() -> void:
	GameManager.set_current_room(scene_file_path)
	_steven.place_at(GameManager.get_spawn_transform(_spawn_point.global_transform))
	_star_base_scale = _door_star.scale
	_left_closed_x = _door_left.position.x
	_right_closed_x = _door_right.position.x
	# Copias propias de los materiales para animarlos sin tocar el recurso original.
	_star_material = (_door_star.material as StandardMaterial3D).duplicate()
	_door_star.material = _star_material
	_portal_material = (_door_portal.get_surface_override_material(0) as StandardMaterial3D).duplicate()
	_door_portal.set_surface_override_material(0, _portal_material)
	_connect_signals()
	_update_health_label(_steven.health, _steven.max_health)
	if GameManager.is_mobile_device():
		_controls_hint.text = "Joystick: moverte  ·  Arrastra: cámara  ·  SALTO: saltar  ·  E: interactuar  ·  II: pausa"
		_talk_prompt.text = "Toca E: Hablar"
		_door_prompt.text = "Toca E: Entrar"
	_set_door_active(false, false)

	# Al reiniciar la sala no se repite la charla.
	if GameManager.has_experience(&"temple_intro_seen"):
		_set_door_active(true, false)
		_set_phase(Phase.DOOR_OPEN)
	else:
		_set_phase(Phase.INTRO)
		_dialogue.start_dialogue.call_deferred(INTRO_LINES)


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"interact") or _dialogue.is_active():
		return
	if _player_in_door_area and _phase == Phase.DOOR_OPEN:
		get_viewport().set_input_as_handled()
		_enter_door()
	elif _player_in_talk_area and _phase == Phase.DOOR_OPEN:
		get_viewport().set_input_as_handled()
		_dialogue.start_dialogue(GEM_REMINDER_LINES)


# --- Flujo -------------------------------------------------------------------

func _connect_signals() -> void:
	_steven.health_changed.connect(_update_health_label)
	_steven.respawn_requested.connect(GameManager.handle_player_death)
	_dialogue.dialogue_started.connect(_on_dialogue_started)
	_dialogue.dialogue_finished.connect(_on_dialogue_finished)
	_dialogue.dialogue_event.connect(_on_dialogue_event)
	_talk_area.body_entered.connect(_on_talk_area_body_changed.bind(true))
	_talk_area.body_exited.connect(_on_talk_area_body_changed.bind(false))
	_exit_door.body_entered.connect(_on_exit_door_body_changed.bind(true))
	_exit_door.body_exited.connect(_on_exit_door_body_changed.bind(false))


func _set_phase(phase: Phase) -> void:
	_phase = phase
	_refresh_objective()
	_refresh_prompts()


func _enter_door() -> void:
	_set_phase(Phase.EXITING)
	GameManager.start_trial()
	GameManager.log_experience(&"entered_labyrinth", true)
	# Aquí: SFX de la puerta + animación de Steven entrando.
	if not next_room_path.is_empty() and ResourceLoader.exists(next_room_path):
		_steven.set_controls_enabled(false)
		GameManager.change_room(next_room_path)
		return
	_dialogue.start_dialogue(EXIT_PLACEHOLDER_LINES)


# --- Puerta del Templo -------------------------------------------------------

func _set_door_active(active: bool, animate: bool) -> void:
	_exit_door.set_deferred(&"monitoring", active)
	if _door_tween != null:
		_door_tween.kill()
	if _pulse_tween != null:
		_pulse_tween.kill()
	_door_star.scale = _star_base_scale
	var left_x: float = _left_closed_x - DOOR_SLIDE if active else _left_closed_x
	var right_x: float = _right_closed_x + DOOR_SLIDE if active else _right_closed_x
	var star_color: Color = STAR_ACTIVE_COLOR if active else STAR_INACTIVE_COLOR
	var star_energy: float = STAR_ACTIVE_ENERGY if active else 0.0
	var portal_energy: float = PORTAL_ACTIVE_ENERGY if active else 0.0
	var light_energy: float = DOOR_LIGHT_ENERGY if active else 0.0
	var gem_energy: float = GEM_LIGHT_ENERGY if active else 0.0
	if not animate:
		_door_left.position.x = left_x
		_door_right.position.x = right_x
		_star_material.albedo_color = star_color
		_star_material.emission_energy_multiplier = star_energy
		_portal_material.emission_energy_multiplier = portal_energy
		_door_light.light_energy = light_energy
		for child: Node in _gem_lights.get_children():
			(child as OmniLight3D).light_energy = gem_energy
		if active:
			_start_door_pulse()
		return
	# Aquí: GPUParticles3D de destellos y SFX de la puerta del Templo abriéndose.
	_door_tween = create_tween().set_parallel()
	_door_tween.tween_property(_star_material, "albedo_color", star_color, 0.8)
	_door_tween.tween_property(_star_material, "emission_energy_multiplier", star_energy, 0.8)
	_door_tween.tween_property(_door_light, "light_energy", light_energy, 1.0)
	for child: Node in _gem_lights.get_children():
		_door_tween.tween_property(child, "light_energy", gem_energy, 0.6)
	_door_tween.tween_property(_portal_material, "emission_energy_multiplier", portal_energy, 1.2).set_delay(0.5)
	_door_tween.tween_property(_door_left, "position:x", left_x, 1.4).set_delay(0.5) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	_door_tween.tween_property(_door_right, "position:x", right_x, 1.4).set_delay(0.5) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	_door_tween.chain().tween_callback(_start_door_pulse)


func _start_door_pulse() -> void:
	_pulse_tween = create_tween().set_loops()
	_pulse_tween.tween_property(_door_star, "scale", _star_base_scale * 1.08, 0.7).set_trans(Tween.TRANS_SINE)
	_pulse_tween.tween_property(_door_star, "scale", _star_base_scale, 0.7).set_trans(Tween.TRANS_SINE)


# --- UI ----------------------------------------------------------------------

func _refresh_objective() -> void:
	match _phase:
		Phase.DOOR_OPEN:
			if GameManager.is_mobile_device():
				_objective_label.text = "Entra por la puerta del Templo, detrás de las Gemas (botón E)."
			else:
				_objective_label.text = "Entra por la puerta del Templo, detrás de las Gemas (E)."
		_:
			_objective_label.text = ""
	_objective_panel.visible = not _objective_label.text.is_empty()


func _refresh_prompts() -> void:
	var talking: bool = _dialogue.is_active()
	_talk_prompt.visible = _player_in_talk_area and _phase == Phase.DOOR_OPEN and not talking
	_door_prompt.visible = _player_in_door_area and _phase == Phase.DOOR_OPEN and not talking


func _update_health_label(current: int, maximum: int) -> void:
	_health_bar.set_health(current, maximum)


# --- Señales -----------------------------------------------------------------

func _on_dialogue_started() -> void:
	_steven.set_controls_enabled(false)
	_refresh_prompts()


func _on_dialogue_finished() -> void:
	_steven.set_controls_enabled(true)
	match _phase:
		Phase.INTRO:
			GameManager.log_experience(&"temple_intro_seen", true)
			GameManager.log_experience(&"garnet_warning_heard", true)
			_set_phase(Phase.DOOR_OPEN)
		Phase.EXITING:
			_set_phase(Phase.DOOR_OPEN)
		_:
			_refresh_prompts()


func _on_dialogue_event(event_name: StringName) -> void:
	if event_name == &"activate_door":
		_set_door_active(true, true)


func _on_talk_area_body_changed(body: Node3D, inside: bool) -> void:
	if body is Steven3D:
		_player_in_talk_area = inside
		_refresh_prompts()


func _on_exit_door_body_changed(body: Node3D, inside: bool) -> void:
	if body is Steven3D:
		_player_in_door_area = inside
		_refresh_prompts()
