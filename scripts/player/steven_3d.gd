class_name Steven3D
extends CharacterBody3D
## Controlador 3D de Steven: movimiento relativo a la cámara (W = hacia donde miras)
## y salto con corte variable.
## Cámara SIEMPRE en primera persona: el ratón gira la vista desde los ojos de Steven.
## Movimiento tipo Mario 64: más inercia, salto alto, squash & stretch y salto doble/triple
## con flip/backflip al encadenar aterrizajes (grupo "Salto Mario 64" en el Inspector).
## Ratón: se captura al empezar o con clic; ESC abre el menú de configuración (autoload
## SettingsMenu), que pausa el juego y suelta el ratón. También se libera al perder el foco.
## Modelo 3D: "Pivot/VisualRoot" instancia steven.glb si existe; si no, mantiene el
## respaldo procedural low-poly en "Pivot/VisualRoot/MotionPivot/Model" (cabeza grande,
## pelo marrón, camiseta roja con estrella, shorts azules, estilo Mario 64).
## Las animaciones Idle/Run/Walk/Jump/Fall se detectan sin distinguir
## mayúsculas y se mezclan durante 0.15 s. El modelo mira hacia -Z.

signal health_changed(current: int, maximum: int)
signal ability_used(ability: StringName, active: bool)
signal respawn_requested

const ABILITY_JUMP: StringName = &"jump"
const CONTROL_GRACE_TIME: float = 0.15
const DEFAULT_PITCH_DEGREES: float = -15.0
const STEVEN_MODEL_PATH: String = "res://assets/models/characters/steven.glb"
const MODEL_BLEND_TIME: float = 0.15
const GENERATED_MODEL_NAME: StringName = &"LoadedModel"

@export_group("Movimiento")
@export var move_speed: float = 6.0
@export var ground_acceleration: float = 55.0
@export var air_acceleration: float = 28.0
@export var ground_friction: float = 65.0
## En el aire sin pulsar nada se conserva casi todo el impulso (0 = se conserva entero).
@export_range(0.0, 1.0) var air_drag_factor: float = 0.18
@export var turn_speed: float = 20.0

@export_group("Salto")
@export var jump_velocity: float = 7.5
@export var gravity_multiplier: float = 1.7
@export_range(0.0, 1.0) var jump_cut_multiplier: float = 0.35
@export var max_fall_speed: float = 22.0
@export var coyote_time: float = 0.12
@export var jump_buffer_time: float = 0.15

@export_group("Salto Mario 64")
## Salto doble (flip) y triple (backflip) encadenados al aterrizar.
@export var enable_combo_jumps: bool = true
## Multiplicador de altura para el 2º salto; el 3º lo aplica dos veces.
@export_range(1.0, 2.0, 0.05) var combo_jump_boost: float = 1.25
## Ventana tras aterrizar para encadenar el siguiente salto.
@export_range(0.0, 1.0, 0.05) var combo_window: float = 0.4

@export_group("Salud")
## 100 puntos: cada trampa resta entre 5 (Media) y 10 (Imposible).
@export var max_health: int = 100
@export var invulnerability_time: float = 1.0
@export var knockback_horizontal: float = 5.0
@export var knockback_vertical: float = 4.0
## Si Steven cae por debajo de esta Y, se pide reaparecer.
@export var fall_limit_y: float = -15.0

@export_group("Modelo 3D")
## Ruta del .glb de Steven. Si no existe, se usa el respaldo procedural.
@export_file("*.glb", "*.gltf") var steven_model_path: String = STEVEN_MODEL_PATH
## Inclinación máxima hacia delante al correr (grados).
@export_range(0.0, 20.0, 0.5, "degrees") var visual_lean_degrees: float = 6.0

@export_group("Cámara")
@export var mouse_sensitivity: float = 0.0025
@export var invert_y: bool = false
@export var capture_mouse_on_start: bool = true
## Altura de los ojos de Steven: única posición posible de la cámara.
@export var first_person_height: float = 1.5
@export_range(-89.0, 0.0) var min_pitch_degrees: float = -65.0
@export_range(0.0, 89.0) var max_pitch_degrees: float = 25.0

var health: int = 0
var facing_direction: Vector3 = Vector3.FORWARD
## Movimiento analógico que inyecta el joystick táctil (x = lateral, y = adelante/atrás).
var virtual_move_input: Vector2 = Vector2.ZERO

var _gravity: float = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
var _controls_enabled: bool = true
var _coyote_timer: float = 0.0
var _jump_buffer_timer: float = 0.0
var _invulnerable_timer: float = 0.0
var _control_grace_timer: float = 0.0
var _respawn_pending: bool = false
var _yaw: float = 0.0
var _pitch: float = deg_to_rad(DEFAULT_PITCH_DEGREES)
var _was_on_floor: bool = false
var _jump_chain: int = 0
var _combo_timer: float = 0.0
var _flip_remaining: float = 0.0
var _flip_duration: float = 0.45
var _flip_total_angle: float = 0.0
## El jugador soltó el ratón con Esc: no recapturarlo solo al reaparecer o cambiar de sala.
static var _user_released_mouse: bool = false

var _steven_model_instance: Node3D
var _animation_player: AnimationPlayer
var _animation_by_state: Dictionary = {}
var _current_animation: StringName = &""
var _previous_facing_yaw: float = 0.0

@onready var _pivot: Node3D = $Pivot
@onready var _model: Node3D = $Pivot/VisualRoot
@onready var _motion_pivot: Node3D = $Pivot/VisualRoot/MotionPivot
@onready var _fallback_model: Node3D = $Pivot/VisualRoot/MotionPivot/Model
@onready var _camera_rig: Node3D = $CameraRig
@onready var _spring_arm: SpringArm3D = $CameraRig/SpringArm3D
@onready var _camera: Camera3D = $CameraRig/Camera3D
@onready var _mouse_hint: Control = $MouseHint/Hint

## La pista de controles se puede desactivar (por ejemplo, en la pantalla de victoria).
var _mouse_hint_enabled: bool = true
# Sonidos: asignar los AudioStream en el inspector (salto, daño).
@onready var _jump_sfx: AudioStreamPlayer3D = $Sfx/Jump
@onready var _hurt_sfx: AudioStreamPlayer3D = $Sfx/Hurt


func _ready() -> void:
	health = max_health
	_setup_model()
	# El rig y la cámara se mueven en _process siguiendo la posición interpolada de Steven.
	_camera_rig.top_level = true
	_camera_rig.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_camera.top_level = true
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_spring_arm.add_excluded_object(get_rid())
	# Primera persona fija: la cámara vive en los ojos, sin brazo ni distancia.
	_spring_arm.spring_length = 0.0
	_spring_arm.position = Vector3.ZERO
	var settings: Node = get_node_or_null("/root/SettingsMenu")
	if settings != null and settings.has_method("apply_to_player"):
		settings.call("apply_to_player", self)
	face_direction(facing_direction, true)
	_yaw = _yaw_from_direction(facing_direction)
	_apply_camera_rotation()
	snap_camera()
	if _is_touch_ui():
		# En móvil el cursor debe seguir visible y nunca se captura.
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_mouse_hint_enabled = false
	elif capture_mouse_on_start and not _user_released_mouse:
		set_mouse_captured(true)
	health_changed.emit(health, max_health)


func _unhandled_input(event: InputEvent) -> void:
	# ESC lo gestiona SettingsMenu (abre/cierra el menú); aquí solo se mueve la cámara.
	# Con el menú abierto el árbol está pausado: ignorar clics evita que se recapture
	# el ratón mientras la configuración sigue visible.
	if get_tree().paused or _is_touch_ui():
		return
	var motion: InputEventMouseMotion = event as InputEventMouseMotion
	if motion != null and is_mouse_captured():
		# screen_relative: misma sensibilidad sin importar el tamaño/escala de la ventana.
		_yaw -= motion.screen_relative.x * mouse_sensitivity
		var pitch_delta: float = motion.screen_relative.y * mouse_sensitivity
		_pitch += pitch_delta if invert_y else -pitch_delta
		_apply_camera_rotation()
		return
	var click: InputEventMouseButton = event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT and not is_mouse_captured():
		_user_released_mouse = false
		set_mouse_captured(true)
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	# Al perder el foco (Alt+Tab, editor) se libera el ratón para no "atrapar" al usuario.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		set_mouse_captured(false)


func _process(_delta: float) -> void:
	_update_camera()
	var touch_ui: bool = _is_touch_ui()
	if touch_ui and Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_mouse_hint.visible = _mouse_hint_enabled and not is_mouse_captured() and not touch_ui


func _physics_process(delta: float) -> void:
	_tick_timers(delta)
	var on_floor: bool = is_on_floor()
	if on_floor:
		_coyote_timer = coyote_time

	var move_dir: Vector3 = Vector3.ZERO
	if _controls_enabled:
		var move_input: Vector2 = Input.get_vector(
			&"move_left", &"move_right", &"move_forward", &"move_back"
		)
		# Si no hay teclado/mando, se usa el joystick táctil.
		if move_input.length_squared() < 0.0001:
			move_input = virtual_move_input
		move_dir = _camera_relative(move_input)
		_handle_jump_input()

	_apply_gravity(delta, on_floor)
	_apply_horizontal(move_dir, delta, on_floor)
	move_and_slide()
	var grounded: bool = is_on_floor()
	_update_facing(move_dir, delta)
	_update_animation(grounded)
	_update_visual_pose(delta, grounded)
	_update_model_visibility()
	if global_position.y < fall_limit_y:
		request_respawn()


# --- API pública -------------------------------------------------------------

## Bloquea o desbloquea el control (diálogos, cinemáticas, transiciones).
func set_controls_enabled(enabled: bool) -> void:
	_controls_enabled = enabled
	_jump_buffer_timer = 0.0
	if enabled:
		# Evita que la tecla que cerró el diálogo dispare un salto en el mismo frame.
		_control_grace_timer = CONTROL_GRACE_TIME
	else:
		virtual_move_input = Vector2.ZERO


func are_controls_enabled() -> bool:
	return _controls_enabled


## true cuando el HUD táctil está activo (móvil real o simulado).
func is_touch_ui() -> bool:
	return _is_touch_ui()


func _is_touch_ui() -> bool:
	var controls: Node = get_node_or_null(^"MobileControls")
	return controls != null and controls.has_method("is_active") and bool(controls.call("is_active"))


## Movimiento del joystick virtual (x lateral, y adelante/atrás en pantalla).
func set_virtual_move_input(value: Vector2) -> void:
	virtual_move_input = value.limit_length(1.0)


## Giro de cámara por arrastre táctil, con la misma sensibilidad que el ratón.
func add_look_input(relative: Vector2) -> void:
	if not _controls_enabled:
		return
	_yaw -= relative.x * mouse_sensitivity
	var pitch_delta: float = relative.y * mouse_sensitivity
	_pitch += pitch_delta if invert_y else -pitch_delta
	_apply_camera_rotation()


## Salto del botón táctil: usa el mismo buffer que la tecla.
func press_jump() -> void:
	if not _controls_enabled or _control_grace_timer > 0.0:
		return
	_jump_buffer_timer = jump_buffer_time


## Al soltar el botón táctil se aplica el mismo corte de salto variable.
func release_jump() -> void:
	if _controls_enabled and velocity.y > 0.0:
		velocity.y *= jump_cut_multiplier


func set_mouse_captured(captured: bool) -> void:
	if _is_touch_ui():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE


func is_mouse_captured() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


## Lo llama SettingsMenu al abrir el menú: suelta el ratón sin recapturarlo solo.
func release_mouse() -> void:
	_user_released_mouse = true
	set_mouse_captured(false)
	if is_node_ready() and _mouse_hint != null:
		_mouse_hint.visible = true


## Lo llama SettingsMenu al cerrar: recupera el ratón aunque viniera de una transición.
func request_mouse_capture() -> void:
	_user_released_mouse = false
	if _is_touch_ui():
		return
	set_mouse_captured(true)
	if is_node_ready() and _mouse_hint != null:
		_mouse_hint.visible = false


## Activa o desactiva la pista de controles de la esquina inferior derecha.
func set_mouse_hint_enabled(enabled: bool) -> void:
	_mouse_hint_enabled = enabled
	if is_node_ready() and _mouse_hint != null:
		_mouse_hint.visible = enabled and not is_mouse_captured() and not _is_touch_ui()


## Aplica los ajustes guardados por SettingsMenu. La cámara es siempre en primera persona.
func apply_settings(_first_person: bool, sensitivity: float, invert_y_value: bool) -> void:
	mouse_sensitivity = sensitivity
	invert_y = invert_y_value


## Coloca a Steven en un transform de reaparición; él y la cámara miran hacia su -Z.
func place_at(spawn: Transform3D) -> void:
	global_position = spawn.origin
	velocity = Vector3.ZERO
	var forward: Vector3 = -spawn.basis.z
	forward.y = 0.0
	if forward.length_squared() > 0.01:
		face_direction(forward, true)
		_yaw = _yaw_from_direction(forward)
		_pitch = deg_to_rad(DEFAULT_PITCH_DEGREES)
		_apply_camera_rotation()
	reset_physics_interpolation()
	snap_camera()


## Aplica daño desde una posición. Devuelve true si el daño se aplicó.
func take_damage(amount: int, source_position: Vector3) -> bool:
	# Modo Fácil: Steven es invulnerable. El peligro solo produce destello/sonido.
	var game_manager: Node = get_node_or_null("/root/GameManager")
	if game_manager != null and int(game_manager.get(&"difficulty")) == 0:
		block_hazard(source_position)
		return false
	if _respawn_pending or _invulnerable_timer > 0.0:
		return false
	var to_source: Vector3 = source_position - global_position
	to_source.y = 0.0
	health = maxi(health - amount, 0)
	health_changed.emit(health, max_health)
	_play_sfx(_hurt_sfx)
	if health == 0:
		request_respawn()
		return true
	_invulnerable_timer = invulnerability_time
	var push: Vector3 = -to_source.normalized() if to_source.length_squared() > 0.0001 else -facing_direction
	velocity = push * knockback_horizontal + Vector3.UP * knockback_vertical
	return true


## Empuje externo sin daño adicional (hachas, rebotes de trampas).
func apply_knockback(impulse: Vector3) -> void:
	if _respawn_pending:
		return
	velocity = impulse


func heal(amount: int) -> void:
	health = mini(health + amount, max_health)
	health_changed.emit(health, max_health)


## Pide a la sala que reinicie (normalmente GameManager.reload_current_room()).
func request_respawn() -> void:
	if _respawn_pending:
		return
	_respawn_pending = true
	_controls_enabled = false
	respawn_requested.emit()


func is_respawn_pending() -> bool:
	return _respawn_pending


## Gira el modelo hacia una dirección del plano XZ (el modelo mira hacia -Z).
func face_direction(direction: Vector3, instant: bool = false, delta: float = 0.0) -> void:
	var flat: Vector3 = Vector3(direction.x, 0.0, direction.z)
	if flat.length_squared() < 0.0001:
		return
	facing_direction = flat.normalized()
	var target_yaw: float = _yaw_from_direction(facing_direction)
	if instant:
		_pivot.rotation.y = target_yaw
	else:
		_pivot.rotation.y = lerp_angle(_pivot.rotation.y, target_yaw, 1.0 - exp(-turn_speed * delta))


## Dirección horizontal hacia la que mira la cámara.
func get_camera_forward() -> Vector3:
	return Vector3(-sin(_yaw), 0.0, -cos(_yaw))


## Pone la cámara directamente en su sitio (al aparecer o reaparecer).
func snap_camera() -> void:
	if not is_node_ready():
		return
	_camera_rig.global_position = _camera_target(global_position)
	_place_camera()


func get_camera() -> Camera3D:
	return _camera


## En primera persona la cámara está siempre en los ojos: distancia cero.
func get_camera_distance() -> float:
	return 0.0


# --- Cámara ------------------------------------------------------------------

func _apply_camera_rotation() -> void:
	_pitch = clampf(_pitch, deg_to_rad(min_pitch_degrees), deg_to_rad(max_pitch_degrees))
	if not is_node_ready():
		return
	_camera_rig.rotation = Vector3(0.0, _yaw, 0.0)
	_spring_arm.rotation = Vector3(_pitch, 0.0, 0.0)


func _camera_target(feet: Vector3) -> Vector3:
	return feet + Vector3.UP * first_person_height


func _update_camera() -> void:
	# La cámara sigue la posición interpolada de Steven, siempre a la altura de los ojos.
	var feet: Vector3 = get_global_transform_interpolated().origin
	_camera_rig.global_position = _camera_target(feet)
	_place_camera()


func _place_camera() -> void:
	# Sin brazo ni distancia: la cámara ocupa el origen del rig (los ojos).
	var arm: Transform3D = _spring_arm.global_transform
	_camera.global_transform = Transform3D(arm.basis, arm.origin)


static func _yaw_from_direction(direction: Vector3) -> float:
	return atan2(-direction.x, -direction.z)


# --- Movimiento --------------------------------------------------------------

func _camera_relative(input: Vector2) -> Vector3:
	var forward: Vector3 = get_camera_forward()
	var right: Vector3 = Vector3(-forward.z, 0.0, forward.x)
	return (right * input.x - forward * input.y).limit_length(1.0)


func _update_facing(_move_dir: Vector3, delta: float) -> void:
	# Primera persona: Steven mira siempre hacia donde mira la cámara.
	face_direction(get_camera_forward(), true, delta)


func _update_model_visibility() -> void:
	# En primera persona el modelo nunca debe tapar la vista.
	_model.visible = false


func _tick_timers(delta: float) -> void:
	_coyote_timer = maxf(_coyote_timer - delta, 0.0)
	_jump_buffer_timer = maxf(_jump_buffer_timer - delta, 0.0)
	_invulnerable_timer = maxf(_invulnerable_timer - delta, 0.0)
	_control_grace_timer = maxf(_control_grace_timer - delta, 0.0)
	# Ventana del salto combinado: se abre al aterrizar y se agota en el suelo.
	var grounded: bool = is_on_floor()
	if grounded and not _was_on_floor:
		_combo_timer = combo_window
	elif grounded:
		_combo_timer = maxf(_combo_timer - delta, 0.0)
		if _combo_timer <= 0.0:
			_jump_chain = 0
	_was_on_floor = grounded


func _handle_jump_input() -> void:
	if _control_grace_timer > 0.0:
		return
	if Input.is_action_just_pressed(&"jump"):
		_jump_buffer_timer = jump_buffer_time
	if _jump_buffer_timer > 0.0 and _coyote_timer > 0.0:
		var boost: float = 1.0
		if enable_combo_jumps:
			if _combo_timer <= 0.0 or _jump_chain >= 3:
				_jump_chain = 0
			_jump_chain += 1
			if _jump_chain == 2:
				boost = combo_jump_boost
				_trigger_flip(360.0, 0.42)
			elif _jump_chain >= 3:
				boost = combo_jump_boost * combo_jump_boost
				_trigger_flip(-360.0, 0.5)
		velocity.y = jump_velocity * boost
		_jump_buffer_timer = 0.0
		_coyote_timer = 0.0
		_combo_timer = 0.0
		_play_sfx(_jump_sfx)
		ability_used.emit(ABILITY_JUMP, true)
	# Salto variable: al soltar mientras sube, se corta la velocidad vertical.
	if Input.is_action_just_released(&"jump") and velocity.y > 0.0:
		velocity.y *= jump_cut_multiplier


func _apply_gravity(delta: float, on_floor: bool) -> void:
	if not on_floor:
		velocity.y -= _gravity * gravity_multiplier * delta
	velocity.y = maxf(velocity.y, -max_fall_speed)


func _apply_horizontal(move_dir: Vector3, delta: float, on_floor: bool) -> void:
	var speed: float = move_speed
	var has_input: bool = move_dir.length_squared() > 0.0001
	var accel: float
	if on_floor:
		accel = ground_acceleration if has_input else ground_friction
	else:
		accel = air_acceleration if has_input else air_acceleration * air_drag_factor
	var horizontal: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	horizontal = horizontal.move_toward(move_dir * speed, accel * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z


# --- Modelo 3D y animaciones -------------------------------------------------

func _setup_model() -> void:
	_fallback_model.visible = true
	var loaded: Node3D = CharacterModelUtils.instantiate_model(steven_model_path)
	if loaded == null:
		return
	loaded.name = GENERATED_MODEL_NAME
	_motion_pivot.add_child(loaded)
	_steven_model_instance = loaded
	_fallback_model.visible = false

	_animation_player = CharacterModelUtils.find_animation_player(loaded)
	if _animation_player == null:
		return
	_animation_by_state = {
		&"idle": CharacterModelUtils.resolve_animation(
			_animation_player, ["Idle", "Idlestand", "Stand", "idle"]
		),
		&"run": CharacterModelUtils.resolve_animation(
			_animation_player, ["Run", "Running", "Walk", "Walking", "run", "walk"]
		),
		&"jump": CharacterModelUtils.resolve_animation(
			_animation_player, ["Jump", "Jumping", "jump"]
		),
		&"fall": CharacterModelUtils.resolve_animation(
			_animation_player, ["Fall", "Falling", "fall"]
		),
	}
	for state_variant: Variant in _animation_by_state.keys():
		var state: StringName = StringName(state_variant)
		if StringName(_animation_by_state[state]) == &"":
			_animation_by_state.erase(state)
	_play_animation(&"idle")


func _play_animation(state: StringName) -> void:
	if _animation_player == null or not _animation_by_state.has(state):
		return
	var target: StringName = StringName(_animation_by_state[state])
	if target == _current_animation:
		return
	_current_animation = target
	CharacterModelUtils.play_blended(_animation_player, target, MODEL_BLEND_TIME)


func _update_animation(on_floor: bool) -> void:
	if _animation_player == null:
		return
	var horizontal_speed: float = Vector2(velocity.x, velocity.z).length()
	var state: StringName = &"idle"
	if not on_floor:
		state = &"jump" if velocity.y > 0.0 else &"fall"
	elif horizontal_speed > 0.6:
		state = &"run"
	_play_animation(state)


## Inclinación, squash & stretch y flips. Solo afecta a MotionPivot: nunca a colisiones
## ni a la escala/rotación que el usuario ajuste en VisualRoot desde el Inspector.
func _update_visual_pose(delta: float, on_floor: bool) -> void:
	var horizontal_speed: float = Vector2(velocity.x, velocity.z).length()
	var speed_ratio: float = clampf(horizontal_speed / maxf(move_speed, 0.01), 0.0, 1.0)
	var target_pitch: float = -deg_to_rad(visual_lean_degrees) * speed_ratio
	if not on_floor:
		target_pitch += clampf(
			velocity.y / maxf(jump_velocity, 0.01), -1.0, 1.0
		) * deg_to_rad(4.0)

	var yaw_delta: float = angle_difference(_pivot.rotation.y, _previous_facing_yaw)
	_previous_facing_yaw = _pivot.rotation.y
	var target_roll: float = 0.0
	if delta > 0.0:
		target_roll = clampf(-yaw_delta / delta * 0.018, -0.14, 0.14)

	var weight: float = 1.0 - exp(-12.0 * delta)
	var flip_offset: float = 0.0
	if _flip_remaining > 0.0:
		_flip_remaining = maxf(_flip_remaining - delta, 0.0)
		var progress: float = 1.0 - (_flip_remaining / maxf(_flip_duration, 0.001))
		flip_offset = _flip_total_angle * progress

	_motion_pivot.rotation.x = lerpf(_motion_pivot.rotation.x, target_pitch, weight) + flip_offset
	_motion_pivot.rotation.z = lerpf(_motion_pivot.rotation.z, target_roll, weight)

	var target_y: float = 0.0
	if on_floor:
		target_y = sin(float(Time.get_ticks_msec()) * 0.014) * 0.025 * speed_ratio
	_motion_pivot.position.y = lerpf(_motion_pivot.position.y, target_y, weight)

	# Estiramiento al subir, compresión al caer y al aterrizar (estilo Mario 64).
	var stretch: float = 1.0
	if not on_floor:
		stretch = 1.0 + clampf(velocity.y / maxf(jump_velocity, 0.01), -1.0, 1.0) * 0.14
	var squash: float = lerpf(_motion_pivot.scale.y, stretch, weight)
	var lateral: float = 1.0 / sqrt(maxf(squash, 0.2))
	_motion_pivot.scale = Vector3(lateral, squash, lateral)


## Prepara un giro visual (en grados). TAU = flip completo; -TAU = backflip.
func _trigger_flip(degrees: float, duration: float) -> void:
	_flip_total_angle = deg_to_rad(degrees)
	_flip_duration = maxf(duration, 0.05)
	_flip_remaining = _flip_duration


# --- Habilidades -------------------------------------------------------------

## Bloqueo de guion (Modo Fácil): el peligro toca a Steven y solo produce
## destello/sonido, sin quitar salud ni reiniciar la sala.
func block_hazard(source_position: Vector3) -> void:
	if _respawn_pending:
		return
	_play_sfx(_hurt_sfx)
	_spawn_block_flash(source_position)


func _spawn_block_flash(source_position: Vector3) -> void:
	var flash: OmniLight3D = OmniLight3D.new()
	flash.light_color = Color(1, 0.72, 0.86, 1)
	flash.light_energy = 3.0
	flash.omni_range = 3.2
	flash.position = Vector3(0, 0.75, -0.35)
	if source_position != Vector3.ZERO:
		var local: Vector3 = to_local(source_position)
		flash.position = Vector3(local.x * 0.25, 0.9, local.z * 0.25)
	_pivot.add_child(flash)
	var tween: Tween = create_tween()
	tween.tween_property(flash, "light_energy", 0.0, 0.3)
	tween.tween_callback(flash.queue_free)


func _play_sfx(player: AudioStreamPlayer3D) -> void:
	if player.stream != null:
		player.play()
