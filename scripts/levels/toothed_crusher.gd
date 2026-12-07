class_name ToothedCrusher
extends Node3D
## Mazo/prensa con dientes que sube y baja en ciclos con tween:
## espera arriba -> caída rápida con aceleración (TRANS_QUAD / EASE_IN) ->
## pausa de 1 s abajo -> subida controlada (TRANS_SINE / EASE_IN_OUT).
## Modo "amañado" (`rigged`, el modo fácil de las cámaras): el mazo golpea el suelo
## cuando no hay nadie debajo, pero si Steven está en la zona se detiene JUSTO encima
## de su cabeza (`safety_clearance`) y se queda temblando sobre él. Si el mazo estaba
## abajo cuando Steven entra, se levanta hasta la altura segura y le deja pasar.
## Con `rigged = false` baja hasta el suelo y aplasta de verdad (reintento).
## El nodo raíz va a ras del suelo del camino, en el centro del mazo.
## Arte final: reemplazar Head/Mesh y los dientes por el modelo del mazo + animación,
## chispas (GPUParticles3D) al golpear y SFX de golpe/engranajes.

signal slammed
signal stopped_above_player
signal crushed_player

enum State { WAIT_TOP, DOWN, WAIT_BOTTOM, UP, HOLD_SAFE, LIFT_SAFE }

## Altura de las puntas de los dientes sobre el suelo cuando el mazo está arriba (recorrido).
@export var travel_height: float = 5.0
## Duración de la caída. La curva TRANS_QUAD/EASE_IN concentra la velocidad al final.
@export var down_duration: float = 0.42
## Duración de la subida con TRANS_SINE/EASE_IN_OUT.
@export var up_duration: float = 1.5
## Pausa arriba antes de golpear (segundos).
@export var pause_top: float = 1.2
## Pausa abajo tras golpear (segundos). El episodio marca 1.0 s.
@export var pause_bottom: float = 1.0
## Retraso antes del primer golpe.
@export var start_delay: float = 0.6
## Modo amañado / fácil: nunca baja sobre Steven.
@export var rigged: bool = true
## Altura de las puntas justo por encima de la cabeza de Steven en modo fácil.
@export var safety_clearance: float = 1.55
## Sin amaño: true = aplasta y manda a reintentar; false = quita `damage`.
@export var crush_instantly: bool = true
@export var damage: int = 20

var _state: State = State.WAIT_TOP
var _timer: float = 0.0
var _height: float = 0.0
var _player_under: Steven3D
var _held_this_cycle: bool = false
var _hit_cooldown: float = 0.0
var _move_tween: Tween

@onready var _head: AnimatableBody3D = $Head
@onready var _safety_zone: Area3D = $SafetyZone
@onready var _hurtbox: Area3D = $Head/Hurtbox
# SFX: asignar el golpe del mazo y el chirrido al detenerse en el inspector.
@onready var _slam_sfx: AudioStreamPlayer3D = $Head/SlamSfx
@onready var _stop_sfx: AudioStreamPlayer3D = $Head/StopSfx


func _ready() -> void:
	_height = travel_height
	_state = State.WAIT_TOP
	_timer = start_delay
	_apply_height()
	_head.reset_physics_interpolation()
	_safety_zone.body_entered.connect(_on_zone_body_entered)
	_safety_zone.body_exited.connect(_on_zone_body_exited)


func _physics_process(delta: float) -> void:
	_hit_cooldown = maxf(_hit_cooldown - delta, 0.0)
	var under: bool = _player_under != null and is_instance_valid(_player_under)

	# Modo fácil: el mecanismo está amañado. Si Steven entra en la zona, el mazo
	# deja de esperar (o interrumpe la subida) y cae hacia él; se detendrá a la
	# altura segura. Si ya estaba abajo, se levanta hasta esa altura y se queda.
	if rigged and under and _state != State.HOLD_SAFE and _state != State.LIFT_SAFE \
			and _state != State.DOWN:
		if _state == State.WAIT_TOP or _state == State.UP:
			_start_drop()
			return
		if _height < safety_clearance - 0.01:
			_start_lift_to_safety()
			return

	match _state:
		State.WAIT_TOP:
			_timer -= delta
			if _timer <= 0.0:
				_start_drop()
		State.DOWN:
			# El tween va hacia el suelo, pero se corta en seco si Steven está debajo.
			if rigged and under and _height <= safety_clearance:
				_enter_hold()
			elif not rigged:
				_check_crush()
		State.WAIT_BOTTOM:
			_timer -= delta
			if _timer <= 0.0:
				_start_rise()
		State.HOLD_SAFE:
			if not under or not rigged:
				_start_rise()
		State.LIFT_SAFE, State.UP:
			pass
	_apply_height()


## Altura actual de las puntas de los dientes sobre el suelo.
func get_tip_height() -> float:
	return _height


func get_state() -> State:
	return _state


func is_player_under() -> bool:
	return _player_under != null


# --- Movimiento con tween ----------------------------------------------------

func _start_drop() -> void:
	_state = State.DOWN
	_held_this_cycle = false
	_kill_move_tween()
	_move_tween = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_move_tween.tween_method(_set_height, _height, 0.0, down_duration) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_move_tween.tween_callback(_on_drop_finished)


func _on_drop_finished() -> void:
	if rigged and _is_under():
		_enter_hold()
		return
	_set_height(0.0)
	_state = State.WAIT_BOTTOM
	_timer = pause_bottom
	_play(_slam_sfx)
	slammed.emit()


func _start_rise() -> void:
	_state = State.UP
	_kill_move_tween()
	_move_tween = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_move_tween.tween_method(_set_height, _height, travel_height, up_duration) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_move_tween.tween_callback(_on_rise_finished)


func _on_rise_finished() -> void:
	_set_height(travel_height)
	_state = State.WAIT_TOP
	_timer = pause_top


func _start_lift_to_safety() -> void:
	_state = State.LIFT_SAFE
	_kill_move_tween()
	var distance: float = maxf(safety_clearance - _height, 0.05)
	var duration: float = clampf(distance / 4.0, 0.18, 0.5)
	_move_tween = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_move_tween.tween_method(_set_height, _height, safety_clearance, duration) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_move_tween.tween_callback(_enter_hold)


func _enter_hold() -> void:
	_kill_move_tween()
	_state = State.HOLD_SAFE
	_height = safety_clearance
	_apply_height()
	if not _held_this_cycle:
		_held_this_cycle = true
		# Aquí: chispas y chirrido metálico: el mazo "frena" justo encima de Steven.
		_play(_stop_sfx)
		stopped_above_player.emit()


func _set_height(value: float) -> void:
	_height = value
	_apply_height()


func _apply_height() -> void:
	var shake: float = 0.0
	if _state == State.HOLD_SAFE:
		shake = sin(Time.get_ticks_msec() * 0.06) * 0.015
	_head.position = Vector3(shake, _height, 0.0)


func _kill_move_tween() -> void:
	if _move_tween != null:
		_move_tween.kill()
		_move_tween = null


func _is_under() -> bool:
	return _player_under != null and is_instance_valid(_player_under)


# --- Daño --------------------------------------------------------------------

func _check_crush() -> void:
	if _hit_cooldown > 0.0:
		return
	for body: Node3D in _hurtbox.get_overlapping_bodies():
		var steven: Steven3D = body as Steven3D
		if steven == null:
			continue
		_hit_cooldown = 1.0
		var amount: int = steven.max_health if crush_instantly else damage
		if steven.take_damage(amount, steven.global_position + Vector3.UP * 3.0):
			crushed_player.emit()
		return


func _on_zone_body_entered(body: Node3D) -> void:
	if body is Steven3D:
		_player_under = body as Steven3D


func _on_zone_body_exited(body: Node3D) -> void:
	if body == _player_under:
		_player_under = null


func _play(player: AudioStreamPlayer3D) -> void:
	if player.stream != null:
		player.play()
