extends Node3D
## Pasillo de Victoria (reconstruido desde cero).
## Secuencia: entrada a oscuras con el murmullo de Garnet y Perla (con el control
## bloqueado solo durante esas voces), encendido automático de los tres pares de
## reflectores rosas al terminar, revelación de la plataforma con fuegos
## artificiales de estrellas y conversación final automática sin bloqueo.

enum Phase { DARK, LIT, ENDED }

## Murmullo inicial (0:47 - 0:48 del episodio). Se muestra una sola vez y avanza solo.
const MURMUR_LINES: Array[Dictionary] = [
	{
		"speaker": "Garnet",
		"text": "Steven no es simplemente un gem, nunca había existido algo o alguien como Steven...",
	},
	{
		"speaker": "Perla",
		"text": "No sabemos lo que necesita.",
	},
]

const PAIR_INTERVAL: float = 0.35
const PAIR_FADE: float = 0.3
const PAIR_LIGHT_ENERGY: float = 5.0
const STAGE_LIGHT_REVEAL: float = 3.4
const PLATFORM_LIGHT_REVEAL: float = 5.5
const SUN_REVEAL_ENERGY: float = 0.55
const AMBIENT_REVEAL_ENERGY: float = 0.45
const MURMUR_DELAY: float = 0.4
const FINAL_DIALOGUE_DELAY: float = 0.6
const FALL_LIMIT: float = -12.0

var _phase: Phase = Phase.DARK
var _pairs: Array[Node3D] = []
var _initial_dialogue_done: bool = false
var _sequence_started: bool = false
var _revealed: bool = false
var _final_dialogue_started: bool = false
var _ending_shown: bool = false
var _murmurs_shown: bool = false
var _fall_reload_started: bool = false
var _switch_player: AudioStreamPlayer3D
var _switch_stream: AudioStreamWAV

@onready var _steven: Steven3D = $Steven3D
@onready var _spawn_point: Marker3D = $SpawnPoint
@onready var _world_env: WorldEnvironment = $WorldEnvironment
@onready var _sun: DirectionalLight3D = $Sun
@onready var _walkway_spotlights: Node3D = $Walkway/Spotlights
@onready var _platform_zone: Area3D = $PlatformZone
@onready var _stage_light: OmniLight3D = $Stage/StageLight
@onready var _platform_light: SpotLight3D = $Stage/PlatformLight
@onready var _gems: Node3D = $Stage/Gems
@onready var _arch: Node3D = $Stage/Arch
@onready var _sign: Label3D = $Stage/Sign
@onready var _fireworks: Node3D = $Stage/Fireworks
@onready var _dialogue: DialogueBox = $DialogueBox
@onready var _objective_panel: PanelContainer = $Hud/Objective
@onready var _objective_label: Label = $Hud/Objective/ObjectiveLabel
@onready var _health_bar: HealthBar = $Hud/HealthBar
@onready var _ending_panel: PanelContainer = $Hud/EndingPanel
@onready var _menu_button: Button = $Hud/EndingPanel/VBox/MenuButton


const FINAL_MUSIC: AudioStream = preload("res://assets/audio/music/final.ogg")


func _ready() -> void:
	GameManager.set_current_room(scene_file_path)
	AudioManager.play_music(FINAL_MUSIC)
	GameManager.log_experience(&"final_stage_reached", true)
	_steven.place_at(GameManager.get_spawn_transform(_spawn_point.global_transform))
	# Movimiento bloqueado solo durante el murmullo inicial; se libera al terminar.
	_steven.set_controls_enabled(false)

	_collect_pairs()
	_apply_initial_darkness()
	_setup_switch_sound()
	_connect_signals()

	_update_health_bar(_steven.health, _steven.max_health)
	_objective_panel.visible = true
	_objective_label.text = "Avanza por la pasarela hacia la plataforma."
	_ending_panel.visible = false

	_start_initial_murmurs()


func _process(_delta: float) -> void:
	if _fall_reload_started:
		return
	# Sin barandillas: si Steven cae al abismo, se reinicia la sala con suavidad.
	if _steven.global_position.y < FALL_LIMIT:
		_fall_reload_started = true
		GameManager.handle_player_death(&"fall")


# --- Señales ------------------------------------------------------------------

func _connect_signals() -> void:
	_platform_zone.body_entered.connect(_on_platform_zone_body_entered)
	_dialogue.dialogue_finished.connect(_on_dialogue_finished)
	_steven.health_changed.connect(_update_health_bar)
	_steven.respawn_requested.connect(_on_respawn_requested)
	_menu_button.pressed.connect(_on_menu_pressed)


func _on_platform_zone_body_entered(body: Node3D) -> void:
	if body is Steven3D and _revealed and not _final_dialogue_started:
		_start_final_dialogue()


func _on_dialogue_finished() -> void:
	# 1) Termina el murmullo: se libera a Steven y las luces se encienden solas.
	if not _initial_dialogue_done:
		_finish_initial_dialogue()
		return
	# 2) Termina la felicitación final: se muestra la pantalla de victoria.
	if _final_dialogue_started and not _ending_shown:
		_show_ending()


func _finish_initial_dialogue() -> void:
	if _initial_dialogue_done:
		return
	_initial_dialogue_done = true
	GameManager.log_experience(&"final_opening_heard", true)
	_steven.set_controls_enabled(true)
	_begin_light_sequence()


func _on_respawn_requested() -> void:
	GameManager.handle_player_death(&"fall")


# --- Oscuridad inicial y murmullos -------------------------------------------

func _apply_initial_darkness() -> void:
	_sun.light_energy = 0.0
	_stage_light.light_energy = 0.0
	_platform_light.light_energy = 0.0
	var environment: Environment = _world_env.environment
	if environment != null:
		environment.background_mode = Environment.BG_COLOR
		environment.background_color = Color(0, 0, 0, 1)
		environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		environment.ambient_light_color = Color(1, 0.82, 0.93, 1)
		environment.ambient_light_energy = 0.0
	# La decoración espera apagada a que termine la cadena de reflectores.
	_gems.visible = false
	_arch.visible = false
	_sign.visible = false
	_fireworks.visible = false
	for pair: Node3D in _pairs:
		_set_pair_energy(pair, false)


func _start_initial_murmurs() -> void:
	await get_tree().create_timer(MURMUR_DELAY).timeout
	if not is_inside_tree() or _murmurs_shown:
		return
	_murmurs_shown = true
	# Automático (avanza solo) y rápido; el movimiento sigue bloqueado hasta el final.
	_dialogue.start_dialogue(MURMUR_LINES, true)


# --- Reflectores --------------------------------------------------------------

func _collect_pairs() -> void:
	_pairs.clear()
	for child: Node in _walkway_spotlights.get_children():
		var pair: Node3D = child as Node3D
		if pair != null:
			_pairs.append(pair)


func _set_pair_energy(pair: Node3D, enabled: bool) -> void:
	for node: Node in pair.get_children():
		if node is SpotLight3D:
			(node as SpotLight3D).light_energy = PAIR_LIGHT_ENERGY if enabled else 0.0
		elif node is MeshInstance3D:
			(node as MeshInstance3D).visible = enabled
			(node as MeshInstance3D).transparency = 0.0 if enabled else 1.0


## Enciende el Par 1, el Par 2 y el Par 3 en cadena. El Par 3 llega junto con
## la iluminación general de la plataforma y los fuegos artificiales.
func _begin_light_sequence() -> void:
	if _sequence_started:
		return
	_sequence_started = true
	_phase = Phase.DARK
	GameManager.log_experience(&"final_spotlights_started", true)
	_objective_label.text = "Sigue la luz hasta la plataforma."

	for index in _pairs.size():
		if index > 0:
			await get_tree().create_timer(PAIR_INTERVAL).timeout
			if not is_inside_tree():
				return
		_light_pair(index)

	await get_tree().create_timer(PAIR_FADE).timeout
	if not is_inside_tree():
		return
	_reveal_platform()


func _light_pair(index: int) -> void:
	if index < 0 or index >= _pairs.size():
		return
	var pair: Node3D = _pairs[index]
	_play_switch_sound(pair.global_position)
	for node: Node in pair.get_children():
		if node is SpotLight3D:
			var spot: SpotLight3D = node as SpotLight3D
			var light_tween: Tween = create_tween()
			light_tween.tween_property(spot, "light_energy", PAIR_LIGHT_ENERGY, PAIR_FADE)
		elif node is MeshInstance3D:
			var beam: MeshInstance3D = node as MeshInstance3D
			beam.visible = true
			beam.transparency = 1.0
			var beam_tween: Tween = create_tween()
			beam_tween.tween_property(beam, "transparency", 0.0, PAIR_FADE)


func _reveal_platform() -> void:
	if _revealed:
		return
	_revealed = true
	_phase = Phase.LIT
	GameManager.log_experience(&"final_platform_revealed", true)
	_gems.visible = true
	_arch.visible = true
	_sign.visible = true
	_fireworks.visible = true
	_launch_fireworks()

	var tween: Tween = create_tween().set_parallel()
	var environment: Environment = _world_env.environment
	if environment != null:
		tween.tween_property(
			environment, "ambient_light_energy", AMBIENT_REVEAL_ENERGY, 0.9
		)
	tween.tween_property(_sun, "light_energy", SUN_REVEAL_ENERGY, 0.9)
	tween.tween_property(_stage_light, "light_energy", STAGE_LIGHT_REVEAL, 0.8)
	tween.tween_property(_platform_light, "light_energy", PLATFORM_LIGHT_REVEAL, 0.8)
	_objective_panel.visible = false

	await get_tree().create_timer(FINAL_DIALOGUE_DELAY).timeout
	if not is_inside_tree():
		return
	_start_final_dialogue()


func _launch_fireworks() -> void:
	for node: Node in _fireworks.get_children():
		var sparks: CPUParticles3D = node as CPUParticles3D
		if sparks != null:
			sparks.emitting = true
			sparks.restart()
	# Segunda salva breve para que la celebración no parezca un solo fogonazo.
	await get_tree().create_timer(0.8).timeout
	if not is_inside_tree():
		return
	for node: Node in _fireworks.get_children():
		var sparks: CPUParticles3D = node as CPUParticles3D
		if sparks != null:
			sparks.restart()


# --- Conversación final -------------------------------------------------------

func _start_final_dialogue() -> void:
	if _final_dialogue_started:
		return
	# No interrumpir el murmullo: la revelación lo espera.
	if _dialogue.is_active():
		return
	_final_dialogue_started = true
	GameManager.log_experience(&"final_celebration_started", true)
	# Automático: Steven puede seguir moviéndose mientras las Gemas hablan.
	_dialogue.start_dialogue(_build_final_lines(), true)


func _build_final_lines() -> Array[Dictionary]:
	# En Fácil la prueba estaba amañada: las Gemas lo celebran como ensayo, sin
	# fingir que Steven superó el peligro real. En Media/Imposible la felicitación
	# es la de una prueba de verdad superada.
	if GameManager.is_easy_mode():
		return [
			{"speaker": "Garnet", "text": "¡Bien hecho, Steven! La prueba de práctica salió perfecta."},
			{"speaker": "Perla", "text": "Las trampas estaban amañadas para que aprendieras el recorrido."},
			{"speaker": "Amatista", "text": "¡Pero lo hiciste genial! La próxima ya será de verdad."},
			{"speaker": "Steven", "text": "¡Entendido! La próxima quiero las trampas encendidas."},
			{"speaker": "Garnet", "text": "Entonces prepárate. La prueba real no perdona dos veces."},
			{"speaker": "Las Gemas", "text": "¡Estamos orgullosas de ti, Steven!"},
		]
	return [
		{"speaker": "Garnet", "text": "¡Felicitaciones! Bien hecho, Steven."},
		{"speaker": "Perla", "text": "Nos sorprendiste a todas. De verdad lo lograste."},
		{"speaker": "Amatista", "text": "¡Sí! Cuéntanos cómo fue. ¡Queremos saberlo todo!"},
		{"speaker": "Steven", "text": "¡La bola de Amatista! Corrí, salté... y cuando parecía que me alcanzaba, encontré otra salida."},
		{"speaker": "Steven", "text": "El puzzle de ping-pong de Perla me puso a prueba... ¡pero le encontré el ritmo a los rebotes!"},
		{"speaker": "Steven", "text": "Y la lava de Garnet... ¡uf! Crucé saltando de plataforma en plataforma, sin mirar abajo."},
		{"speaker": "Garnet", "text": "Lo que hiciste hoy no lo logra cualquiera. Esa fue una prueba real."},
		{"speaker": "Perla", "text": "No sabíamos lo que necesitabas... pero lo descubriste tú mismo."},
		{"speaker": "Las Gemas", "text": "¡Lo hiciste! ¡Estamos orgullosas de ti, Steven!"},
		{"speaker": "Steven", "text": "Gracias. Lo hice por ustedes... y por mí. ¡Esto es real!"},
	]


func _show_ending() -> void:
	if _ending_shown:
		return
	_ending_shown = true
	_phase = Phase.ENDED
	GameManager.log_experience(&"final_stage_completed", true)
	# El panel tiene un botón: el ratón debe quedar visible para poder pulsarlo.
	_steven.release_mouse()
	# Sin pistas ni objetivos encima de la pantalla de victoria.
	_steven.set_mouse_hint_enabled(false)
	_objective_panel.visible = false
	_ending_panel.visible = true
	_menu_button.grab_focus()


func _on_menu_pressed() -> void:
	GameManager.reset_run()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file(GameManager.MAIN_MENU_SCENE)


# --- Sonido de interruptor ----------------------------------------------------

func _setup_switch_sound() -> void:
	_switch_stream = _build_switch_stream()
	_switch_player = AudioStreamPlayer3D.new()
	_switch_player.name = &"SwitchSfx"
	_switch_player.unit_size = 10.0
	_switch_player.max_distance = 60.0
	add_child(_switch_player)


func _play_switch_sound(at_position: Vector3) -> void:
	if _switch_player == null or _switch_stream == null:
		return
	_switch_player.global_position = at_position + Vector3.UP * 2.0
	_switch_player.stream = _switch_stream
	_switch_player.play()


## "Clic" de foco generado por código: el proyecto aún no tiene streams asignados.
func _build_switch_stream() -> AudioStreamWAV:
	var sample_rate: int = 22050
	var duration: float = 0.18
	var count: int = int(float(sample_rate) * duration)
	var data: PackedByteArray = PackedByteArray()
	data.resize(count * 2)
	for i in count:
		var t: float = float(i) / float(sample_rate)
		var click: float = sin(TAU * 1760.0 * t) * exp(-t * 26.0)
		var body: float = sin(TAU * 340.0 * t) * exp(-t * 17.0) * 0.45
		var noise: float = (randf() * 2.0 - 1.0) * exp(-t * 72.0) * 0.25
		var sample: float = clampf(click * 0.55 + body + noise, -1.0, 1.0)
		data.encode_s16(i * 2, int(sample * 32767.0))
	var stream: AudioStreamWAV = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = sample_rate
	stream.stereo = false
	stream.data = data
	return stream


# --- UI -----------------------------------------------------------------------

func _update_health_bar(current: int, maximum: int) -> void:
	_health_bar.set_health(current, maximum)
