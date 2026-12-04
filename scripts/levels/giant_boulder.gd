class_name GiantBoulder
extends AnimatableBody3D
## Bola gigante que rueda persiguiendo a Steven a lo largo de un Path3D.
## Diseño estable y predecible:
## - Avanza por la curva con velocidad controlada (no por física), así nunca se atasca.
## - Cada frame se apoya en el suelo con un rayo: no flota en rampas ni se hunde.
## - Si el suelo desaparece (vacío), cae con gravedad y al salir de escena termina.
## - Es un AnimatableBody3D en la capa "hazards": la cámara de Steven choca con ella
##   (no se mete dentro), pero no empuja físicamente a nadie. El daño lo detecta "Hurtbox".
## Arte final: reemplazar "Visual" por la roca rosa-morada (.glb) y añadir polvo (GPUParticles3D).

signal started_rolling
signal hit_player(damaged: bool)
signal finished

## Distancia de frenada suave en Modo Fácil antes de alcanzar el hueco seguro.
const SAFE_BRAKE_DISTANCE: float = 5.0

## Camino que sigue la bola (los puntos van a ras del suelo).
@export var path: Path3D
## Suaviza automáticamente las esquinas del camino (curvas de Catmull-Rom).
@export var smooth_path: bool = true
## Velocidad al empezar a rodar (m/s); acelera hasta `speed`.
@export var start_speed: float = 3.5
## Velocidad de crucero (m/s). Una vez alcanzada, la bola NUNCA baja de ella.
@export var speed: float = 5.0
## Velocidad de persecución cuando Steven le saca mucha ventaja.
@export var max_speed: float = 6.5
## Aceleración (m/s²) para subir de velocidad.
@export var acceleration: float = 1.8
## Segundos de espera (temblando) antes de empezar a rodar.
@export var start_delay: float = 1.4
## Radio de la bola (ajusta malla y colisiones).
@export var radius: float = 1.6
## Si Steven va más adelante que esto (en metros de camino), la bola acelera a max_speed.
@export var catch_up_distance: float = 8.0
## Fotogramas seguidos sin suelo antes de empezar a caer (evita caídas por costuras).
@export var ground_miss_frames: int = 4
## true: un golpe sin burbuja aplasta a Steven (reintento). false: quita `damage`.
@export var crush_instantly: bool = true
@export var damage: int = 5
## Modo Fácil: la bola persigue pero nunca golpea y frena justo detrás de Steven.
@export var harmless: bool = false
## Distancia (en metros de camino) que la bola mantiene por detrás en modo seguro.
@export var safe_gap: float = 2.8
## Último avance permitido en modo seguro (-1 = sin límite), para no caer al vacío.
@export var safe_max_offset: float = -1.0
## Empuje hacia delante cuando la burbuja bloquea el golpe.
@export var bounce_speed: float = 9.0
@export var bounce_up: float = 5.0
## Gravedad al caer al vacío.
@export var fall_gravity: float = 25.0
## Por debajo de esta Y la bola se da por perdida en el vacío.
@export var despawn_y: float = -25.0

var target: Steven3D
var current_speed: float = 0.0

var _offset: float = 0.0
var _rolling: bool = false
var _armed: bool = false
var _falling: bool = false
var _done: bool = false
var _delay_left: float = 0.0
var _hit_cooldown: float = 0.0
var _fall_velocity: Vector3 = Vector3.ZERO
var _wobble_time: float = 0.0
var _ray_query: PhysicsRayQueryParameters3D
var _ground_misses: int = 0
var _reached_cruise: bool = false

@onready var _visual: Node3D = $Visual
@onready var _mesh: MeshInstance3D = $Visual/Mesh
@onready var _body_shape: CollisionShape3D = $BodyShape
@onready var _hurtbox: Area3D = $Hurtbox
@onready var _hurtbox_shape: CollisionShape3D = $Hurtbox/Shape
# SFX: asignar el retumbe de la roca (en bucle) en el inspector.
@onready var _rumble_sfx: AudioStreamPlayer3D = $RumbleSfx


func _ready() -> void:
	sync_to_physics = false
	var sphere_mesh: SphereMesh = _mesh.mesh as SphereMesh
	if sphere_mesh != null:
		sphere_mesh.radius = radius
		sphere_mesh.height = radius * 2.0
	var body_sphere: SphereShape3D = _body_shape.shape as SphereShape3D
	if body_sphere != null:
		body_sphere.radius = radius
	var hurt_sphere: SphereShape3D = _hurtbox_shape.shape as SphereShape3D
	if hurt_sphere != null:
		hurt_sphere.radius = radius * 0.95
	_ray_query = PhysicsRayQueryParameters3D.new()
	_ray_query.collision_mask = 1 # solo "world"
	if smooth_path and path != null and path.curve != null:
		_smooth_curve(path.curve)
	_place_on_path(true)


func _physics_process(delta: float) -> void:
	if _done or path == null or path.curve == null:
		return
	_hit_cooldown = maxf(_hit_cooldown - delta, 0.0)
	if _armed and not _rolling:
		_delay_left -= delta
		_wobble_time += delta
		# Balanceo suave antes de rodar. Aquí: sacudida de cámara + SFX de retumbe.
		_visual.rotation = Vector3(0.0, 0.0, sin(_wobble_time * 18.0) * 0.06)
		if _delay_left <= 0.0:
			_start_rolling()
		return
	if not _rolling:
		return
	var previous: Vector3 = global_position
	if _falling:
		_fall_velocity.y -= fall_gravity * delta
		global_position += _fall_velocity * delta
		if global_position.y < despawn_y:
			_finish()
			return
	else:
		_update_speed(delta)
		_offset += current_speed * delta
		if harmless and safe_max_offset >= 0.0:
			_offset = minf(_offset, safe_max_offset)
		_place_on_path(false)
	_spin_visual(global_position - previous)
	_check_hits()


# --- API pública -------------------------------------------------------------

## Coloca la bola `lead_distance` metros por detrás de una posición del mundo
## (sirve para reaparecer en un checkpoint con la bola detrás de Steven).
func reset_behind(world_position: Vector3, lead_distance: float) -> void:
	if path == null or path.curve == null:
		return
	var closest: float = path.curve.get_closest_offset(path.to_local(world_position))
	_offset = maxf(closest - lead_distance, 0.0)
	_place_on_path(true)
	reset_physics_interpolation()


## Arranca la cuenta atrás (start_delay) y luego empieza a rodar.
func arm() -> void:
	if _armed or _done:
		return
	_armed = true
	_delay_left = start_delay
	if _delay_left <= 0.0:
		_start_rolling()


## Modo Fácil: desactiva todo el daño y la deja persiguiendo sin tocar a Steven.
func set_harmless(enabled: bool) -> void:
	harmless = enabled
	if enabled:
		crush_instantly = false
		damage = 0
		_hurtbox.set_deferred(&"monitoring", false)


## Detiene la bola en su sitio (p. ej. al reintentar o terminar la sala).
func stop() -> void:
	_rolling = false
	_armed = false
	current_speed = 0.0
	_hurtbox.set_deferred(&"monitoring", false)
	if _rumble_sfx.playing:
		_rumble_sfx.stop()


func is_rolling() -> bool:
	return _rolling


func is_falling() -> bool:
	return _falling


func get_path_offset() -> float:
	return _offset


# --- Interno -----------------------------------------------------------------

func _start_rolling() -> void:
	_rolling = true
	current_speed = start_speed
	_reached_cruise = false
	_visual.rotation = Vector3.ZERO
	if _rumble_sfx.stream != null:
		_rumble_sfx.play()
	started_rolling.emit()


func _update_speed(delta: float) -> void:
	var desired: float = speed
	var target_offset: float = -INF
	if target != null and is_instance_valid(target) and not target.is_respawn_pending():
		target_offset = path.curve.get_closest_offset(path.to_local(target.global_position))
		if target_offset - _offset > catch_up_distance:
			desired = max_speed
	if harmless:
		# Modo Fácil: acelera para alcanzar a Steven, frena a un hueco prudente
		# detrás de él y se detiene antes de que el camino se desvíe al vacío.
		if safe_max_offset >= 0.0 and _offset >= safe_max_offset - 0.05:
			desired = 0.0
		elif target_offset > -INF:
			var gap: float = target_offset - _offset
			if gap <= safe_gap:
				desired = 0.0
			elif gap < safe_gap + SAFE_BRAKE_DISTANCE:
				desired = max_speed * (gap - safe_gap) / SAFE_BRAKE_DISTANCE
			else:
				desired = max_speed
		if desired <= 0.0:
			current_speed = move_toward(current_speed, 0.0, acceleration * 3.0 * delta)
			return
		current_speed = move_toward(current_speed, desired, acceleration * 2.0 * delta)
		return
	if current_speed < desired:
		current_speed = move_toward(current_speed, desired, acceleration * delta)
	else:
		# Tras una persecución vuelve con suavidad al ritmo de crucero.
		current_speed = move_toward(current_speed, desired, acceleration * 0.5 * delta)
	if current_speed >= speed:
		_reached_cruise = true
	if _reached_cruise:
		# Ritmo constante: una vez en marcha nunca pierde impulso.
		current_speed = maxf(current_speed, speed)


## Pone la bola sobre el camino apoyándola en el suelo con un rayo.
## Si no hay suelo (vacío) y está rodando, empieza a caer con su inercia actual.
func _place_on_path(force_snap: bool) -> void:
	var curve: Curve3D = path.curve
	var length: float = curve.get_baked_length()
	var at_end: bool = _offset >= length
	_offset = minf(_offset, length)
	var point: Vector3 = path.to_global(curve.sample_baked(_offset, true))
	var ground: Dictionary = _raycast_ground(point)
	if ground.is_empty() or at_end:
		if force_snap or not _rolling:
			global_position = point + Vector3.UP * radius
			return
		_ground_misses += 1
		if _ground_misses >= ground_miss_frames or at_end:
			_start_falling()
		else:
			# Hueco momentáneo (costura): sigue a la misma altura sin caer.
			global_position = Vector3(point.x, global_position.y, point.z)
		return
	_ground_misses = 0
	var normal: Vector3 = ground["normal"]
	# En una pendiente, el centro de la esfera está más alto que radio (radio / cos θ).
	var lift: float = radius / maxf(normal.y, 0.5)
	global_position = Vector3(point.x, (ground["position"] as Vector3).y + lift, point.z)


func _raycast_ground(point: Vector3) -> Dictionary:
	_ray_query.from = point + Vector3.UP * (radius + 2.0)
	_ray_query.to = point + Vector3.DOWN * 3.0
	return get_world_3d().direct_space_state.intersect_ray(_ray_query)


func _start_falling() -> void:
	_falling = true
	var forward: Vector3 = _path_direction()
	_fall_velocity = forward * current_speed
	# Aquí: SFX de la roca cayendo al vacío.


func _path_direction() -> Vector3:
	var curve: Curve3D = path.curve
	var length: float = curve.get_baked_length()
	var a: Vector3 = path.to_global(curve.sample_baked(maxf(_offset - 0.5, 0.0), true))
	var b: Vector3 = path.to_global(curve.sample_baked(minf(_offset + 0.5, length), true))
	var dir: Vector3 = b - a
	dir.y = 0.0
	return dir.normalized() if dir.length_squared() > 0.0001 else Vector3.RIGHT


func _spin_visual(motion: Vector3) -> void:
	var flat: Vector3 = Vector3(motion.x, 0.0, motion.z)
	var distance: float = flat.length()
	if distance <= 0.0001:
		return
	# Rueda sobre el eje perpendicular al avance: eje = arriba × dirección.
	var axis: Vector3 = Vector3.UP.cross(flat / distance)
	_visual.basis = (Basis(axis, distance / radius) * _visual.basis).orthonormalized()


func _check_hits() -> void:
	if harmless or _hit_cooldown > 0.0:
		return
	for body: Node3D in _hurtbox.get_overlapping_bodies():
		var steven: Steven3D = body as Steven3D
		if steven == null:
			continue
		_hit_cooldown = 0.5
		var amount: int = steven.max_health if crush_instantly else damage
		var damaged: bool = steven.take_damage(amount, global_position)
		if not damaged:
			# Burbuja: la bola lanza a Steven hacia delante. Aquí: SFX de rebote.
			steven.apply_knockback(_path_direction() * bounce_speed + Vector3.UP * bounce_up)
		hit_player.emit(damaged)
		return


func _finish() -> void:
	_done = true
	stop()
	hide()
	finished.emit()


## Convierte los puntos del camino en una curva suave (tangentes de Catmull-Rom).
static func _smooth_curve(curve: Curve3D) -> void:
	var count: int = curve.point_count
	for i: int in range(1, count - 1):
		var tangent: Vector3 = (curve.get_point_position(i + 1) - curve.get_point_position(i - 1)) * 0.2
		curve.set_point_in(i, -tangent)
		curve.set_point_out(i, tangent)
