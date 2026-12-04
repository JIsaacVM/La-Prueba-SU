class_name SwingingAxe
extends Node3D
## Cuchilla pendular colgada del techo. El nodo raíz es el pivote y permanece arriba;
## el brazo y la hoja cuelgan en Y negativo. La oscilación es una onda senoidal pura:
## rotation.z = max_angle * sin(time * speed). Nunca hay giros completos de 360°.
## Para cambiar el plano de barrido, rota el nodo raíz en Y.
## Puede empezar escondida arriba y bajar con `appear()`.
## El vaivén AVANZA SIEMPRE en `_physics_process()`: aunque Steven llegue a la cima,
## abra la puerta o se dispare el diálogo de victoria, el péndulo no se detiene.
## `_active` solo controla el daño (hurtbox), nunca el movimiento.
## Arte final: reemplazar Arm/Rod y Arm/Blade por el modelo del hacha + SFX de "swish".

signal hit_player(damaged: bool)
signal appeared

## Ángulo máximo de oscilación permitido (evita vueltas completas por valores erróneos).
const MAX_SWING_DEGREES: float = 85.0

## Segundos que tarda un vaivén completo (ida y vuelta). Menor = más rápida.
@export var period: float = 2.2
## Ángulo máximo de la oscilación, en grados (recorrido).
@export_range(5.0, 89.0) var amplitude_degrees: float = 60.0
## Longitud del brazo (del punto de giro al centro de la hoja).
@export var arm_length: float = 5.0
## Desfase inicial (0-1 de un vaivén), útil si hay varias cuchillas.
@export_range(0.0, 1.0) var phase: float = 0.0
## Daño por golpe (si `instant_retry` es false).
@export var damage: int = 5
## true: un golpe sin burbuja manda a reintentar desde el checkpoint.
@export var instant_retry: bool = false
## Empuje lateral al golpear (en la dirección del barrido).
@export var knockback_speed: float = 7.0
@export var knockback_up: float = 4.0
## Si es false, queda escondida hasta que se llame a appear().
@export var start_active: bool = false
## Altura a la que espera escondida antes de bajar.
@export var hidden_height: float = 7.0
@export var appear_time: float = 1.4

var _time: float = 0.0
var _speed: float = 0.0
var _active: bool = false
var _hit_cooldown: float = 0.0
var _base_position: Vector3

@onready var _arm: Node3D = $Arm
@onready var _rod: MeshInstance3D = $Arm/Rod
@onready var _blade: Node3D = $Arm/Blade
@onready var _hurtbox: Area3D = $Arm/Blade/Hurtbox
# SFX: asignar el "swish" del hacha en el inspector (se reproduce en cada pasada).
@onready var _swish_sfx: AudioStreamPlayer3D = $Arm/Blade/SwishSfx


func _ready() -> void:
	_base_position = position
	_speed = TAU / maxf(period, 0.1)
	var rod_mesh: CylinderMesh = _rod.mesh as CylinderMesh
	if rod_mesh != null:
		rod_mesh.height = arm_length
	_arm.position = Vector3.ZERO
	_rod.position = Vector3(0.0, -arm_length * 0.5, 0.0)
	_blade.position = Vector3(0.0, -arm_length, 0.0)
	_time = phase * period
	if start_active:
		_active = true
		visible = true
	else:
		position = _base_position + Vector3.UP * hidden_height
		visible = false
		_hurtbox.monitoring = false
	_apply_angle()


func _physics_process(delta: float) -> void:
	# Sin condición de parada: el ángulo se actualiza en cada frame físico, siempre.
	var previous_angle: float = _arm.rotation.z
	_time += delta
	_apply_angle()
	# El "swish" solo suena cuando la hacha es visible; el movimiento no depende de esto.
	if visible and _swish_sfx.stream != null and signf(previous_angle) != signf(_arm.rotation.z):
		_swish_sfx.play()
	_hit_cooldown = maxf(_hit_cooldown - delta, 0.0)
	# El daño sí depende de que el puzle haya activado la hacha.
	if _active and _hit_cooldown <= 0.0:
		_check_hits()


## Baja desde el techo y activa el daño. La oscilación ya venía avanzando aunque estuviera oculta.
func appear(instant: bool = false) -> void:
	visible = true
	if instant:
		position = _base_position
		_activate()
		return
	# Aquí: SFX metálico y polvo al bajar.
	var tween: Tween = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	tween.tween_property(self, "position", _base_position, appear_time) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_callback(_activate)


## Compatibilidad: "stop" ya NO detiene el péndulo, solo desactiva el daño.
## El ángulo sigue actualizándose en _physics_process() para siempre.
func stop() -> void:
	set_damage_enabled(false)


## Activa/desactiva únicamente la hurtbox. Nunca pausa la oscilación.
func set_damage_enabled(enabled: bool) -> void:
	_active = enabled
	_hurtbox.set_deferred(&"monitoring", enabled)


func is_active() -> bool:
	return _active


## Ángulo actual en grados (0 = hoja abajo, en el centro).
func get_angle_degrees() -> float:
	return rad_to_deg(_arm.rotation.z)


func _activate() -> void:
	set_damage_enabled(true)
	appeared.emit()


func _apply_angle() -> void:
	# Onda senoidal acotada: va de -amplitude a +amplitude, nunca da una vuelta.
	var max_angle: float = deg_to_rad(clampf(amplitude_degrees, 0.0, MAX_SWING_DEGREES))
	_arm.rotation.z = clampf(max_angle * sin(_time * _speed), -max_angle, max_angle)


func _swing_direction() -> Vector3:
	# Dirección en la que se mueve la hoja ahora mismo (eje X local del pivote).
	var angular_velocity: float = cos(_time * _speed)
	var local_dir: Vector3 = Vector3(1.0 if angular_velocity >= 0.0 else -1.0, 0.0, 0.0)
	return (global_basis * local_dir).normalized()


func _check_hits() -> void:
	for body: Node3D in _hurtbox.get_overlapping_bodies():
		var steven: Steven3D = body as Steven3D
		if steven == null:
			continue
		_hit_cooldown = 0.7
		var amount: int = steven.max_health if instant_retry else damage
		var damaged: bool = steven.take_damage(amount, _blade.global_position)
		# Golpeado o protegido por la burbuja, la hoja lo aparta en la dirección del barrido.
		steven.apply_knockback(_swing_direction() * knockback_speed + Vector3.UP * knockback_up)
		hit_player.emit(damaged)
		return
