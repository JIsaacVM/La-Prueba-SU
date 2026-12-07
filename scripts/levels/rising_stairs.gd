class_name RisingStairs
extends Node3D
## Escalera a lo ancho de toda la sala (x=-5..5) que empieza oculta y se eleva al completar el camino.
## Cada escalón es un AnimatableBody3D con colisión; `deploy()` los eleva en cascada
## desde debajo del nivel del suelo. Las colisiones permanecen desactivadas hasta que
## cada escalón llega a su altura definitiva: así la sala está vacía al empezar.
## Arte final: reemplazar los bloques por el modelo definitivo de la escalera.

signal finished

## Desplazamiento vertical total entre el primer y el último escalón.
@export var rise_height: float = 3.6
## Retraso entre escalones al desplegarse.
@export var step_delay: float = 0.07
## Duración del movimiento de cada escalón.
@export var step_duration: float = 0.45
## Altura final de la plataforma superior respecto al suelo.
@export var platform_height: float = 3.85
## Profundidad a la que se hunden los escalones antes de resolver el puzle.
## Con 5 m, incluso el escalón más alto queda por debajo de la superficie del suelo.
@export var hidden_depth: float = 5.0
## Rampa de colisión invisible sobre los peldaños. CharacterBody3D no sube
## escalones verticales, así que esta rampa es la que permite caminar hasta arriba.
## Los peldaños quedan solo como decoración (sus colisiones se desactivan).
@export var use_ramp_collision: bool = true
@export var ramp_width: float = 10.0
@export var ramp_thickness: float = 0.3

var _deployed: bool = false
var _step_shapes: Array[CollisionShape3D] = []
var _ramp_final_pos: Vector3 = Vector3.ZERO
var _ramp_configured: bool = false

@onready var _steps_root: Node3D = $Steps
@onready var _platform: Node3D = $TopPlatform
@onready var _platform_shape: CollisionShape3D = $TopPlatform/Shape
@onready var _ramp: StaticBody3D = $Ramp
@onready var _ramp_shape: CollisionShape3D = $Ramp/Shape


func _ready() -> void:
	_cache_shapes()
	_configure_ramp()
	_reset(true)


## Coloca la escalera en su estado inicial: invisible, hundida y sin colisiones.
func reset(instant: bool = false) -> void:
	_reset(instant)


func _cache_shapes() -> void:
	_step_shapes.clear()
	for step: Node in _steps_root.get_children():
		var shape: CollisionShape3D = step.get_node_or_null("Shape") as CollisionShape3D
		_step_shapes.append(shape)


## Construye una rampa suave que va del suelo, justo delante del primer peldaño,
## hasta la tapa de la plataforma superior. Es la única colisión de la escalera:
## los peldaños visibles no bloquean a Steven.
func _configure_ramp() -> void:
	if _ramp == null or _ramp_shape == null:
		return
	_ramp.visible = false
	_ramp_shape.disabled = true
	if not use_ramp_collision:
		return
	var steps: Array[Node] = _steps_root.get_children()
	if steps.is_empty():
		return
	var first: Node3D = steps[0] as Node3D
	if first == null:
		return
	var step_half_depth: float = 0.5
	if not _step_shapes.is_empty() and _step_shapes[0] != null:
		var step_box: BoxShape3D = _step_shapes[0].shape as BoxShape3D
		if step_box != null:
			step_half_depth = step_box.size.z * 0.5
	var platform_half_depth: float = 0.8
	var platform_half_height: float = 0.2
	if _platform_shape.shape is BoxShape3D:
		var platform_box: BoxShape3D = _platform_shape.shape as BoxShape3D
		platform_half_depth = platform_box.size.z * 0.5
		platform_half_height = platform_box.size.y * 0.5
	var start := Vector3(0.0, 0.05, first.position.z + step_half_depth + 0.2)
	var end := Vector3(
		0.0,
		platform_height + platform_half_height,
		_platform.position.z + platform_half_depth
	)
	var run: float = start.z - end.z
	var rise: float = end.y - start.y
	if run <= 0.01:
		return
	var angle: float = atan2(rise, run)
	var length: float = sqrt(run * run + rise * rise)
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(ramp_width, ramp_thickness, length)
	_ramp_shape.shape = box
	# La rampa sube hacia -Z: su extremo +Z (el de delante) queda bajo y el -Z alto.
	# La normal de la cara superior apunta hacia arriba y hacia +Z.
	var normal := Vector3(0.0, cos(angle), sin(angle))
	_ramp_final_pos = (start + end) * 0.5 - normal * (ramp_thickness * 0.5)
	_ramp.position = _ramp_final_pos
	_ramp.rotation = Vector3(angle, 0.0, 0.0)
	_ramp_configured = true


func _reset(instant: bool) -> void:
	_deployed = false
	visible = false
	var steps: Array[Node] = _steps_root.get_children()
	for i: int in steps.size():
		var step: Node3D = steps[i] as Node3D
		if step == null:
			continue
		step.position.y = _step_y(i, steps.size()) - hidden_depth
		if instant:
			step.reset_physics_interpolation()
		if i < _step_shapes.size() and _step_shapes[i] != null:
			_step_shapes[i].set_deferred(&"disabled", true)
	_platform.position.y = platform_height - hidden_depth
	if instant:
		_platform.reset_physics_interpolation()
	_platform_shape.set_deferred(&"disabled", true)
	# Mueve la rampa bajo el suelo con su colisión ya activa: evita el caso en que
	# la colisión se habilita cuando Steven ya está solapándola (al recargar la sala).
	if _ramp_configured and _ramp != null:
		_ramp.position = _ramp_final_pos - Vector3(0.0, hidden_depth, 0.0)
		_ramp_shape.set_deferred(&"disabled", false)
	elif _ramp_shape != null:
		_ramp_shape.set_deferred(&"disabled", true)
	if instant:
		_step_shapes.clear()
		_cache_shapes()


## Hace visible la escalera y la eleva desde abajo en cascada.
func deploy(instant: bool = false) -> void:
	if _deployed:
		finished.emit()
		return
	_deployed = true
	visible = true
	var steps: Array[Node] = _steps_root.get_children()
	for i: int in steps.size():
		var step: Node3D = steps[i] as Node3D
		if step == null:
			continue
		var target_y: float = _step_y(i, steps.size())
		if instant:
			step.position.y = target_y
			step.reset_physics_interpolation()
			_enable_step(i)
			continue
		var tween: Tween = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
		tween.tween_interval(float(i) * step_delay)
		tween.tween_property(step, "position:y", target_y, step_duration) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tween.tween_callback(_enable_step.bind(i))
	if instant:
		_platform.position.y = platform_height
		_platform.reset_physics_interpolation()
		_enable_platform()
		finished.emit()
		return
	var platform_tween: Tween = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	platform_tween.tween_interval(float(steps.size()) * step_delay * 0.6)
	platform_tween.tween_property(_platform, "position:y", platform_height, step_duration + 0.15) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	platform_tween.tween_callback(_enable_platform)
	platform_tween.tween_callback(finished.emit)


func is_deployed() -> bool:
	return _deployed


func _enable_step(index: int) -> void:
	if use_ramp_collision and _ramp_shape != null:
		return
	if index < 0 or index >= _step_shapes.size() or _step_shapes[index] == null:
		return
	_step_shapes[index].set_deferred(&"disabled", false)
	var body: Node3D = _step_shapes[index].get_parent() as Node3D
	if body != null:
		body.reset_physics_interpolation()


func _enable_platform() -> void:
	# Estas funciones se llaman desde callbacks de tweens de física; cambiar
	# `disabled` de una CollisionShape3D en ese momento lanza
	# "Can't change this state while flushing queries". Se difiere al final del frame.
	_platform_shape.set_deferred(&"disabled", false)
	_platform.reset_physics_interpolation()
	if use_ramp_collision and _ramp_shape != null and _ramp_configured and _ramp != null:
		_ramp.position = _ramp_final_pos
		_ramp.reset_physics_interpolation()
		_ramp_shape.set_deferred(&"disabled", false)


func _step_y(index: int, count: int) -> float:
	if count <= 1:
		return 0.22
	return 0.22 + rise_height * float(index) / float(count - 1)
