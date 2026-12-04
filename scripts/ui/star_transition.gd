class_name StarTransition
extends CanvasLayer
## Transición reutilizable de "estrella negra": la estrella se cierra sobre la pantalla
## hasta cubrirla de negro (cover) y luego se abre para revelar la nueva sala (reveal).
## Uso: await transition.cover(); ...cambiar escena...; await transition.reveal()
## Aquí: añadir SFX de "whoosh" al cerrar/abrir.

const OPEN_RADIUS: float = 3.6

@export var cover_time: float = 0.85
@export var reveal_time: float = 0.85
## Vueltas (en radianes) que gira la estrella durante cada mitad de la transición.
@export var spin: float = 1.2

var _material: ShaderMaterial

@onready var _rect: ColorRect = $Rect


func _ready() -> void:
	_material = _rect.material as ShaderMaterial
	_set_radius(OPEN_RADIUS)
	_rect.visible = false
	get_viewport().size_changed.connect(_update_aspect)
	_update_aspect()


## Cierra la estrella hasta cubrir la pantalla.
func cover(duration: float = -1.0) -> void:
	var time: float = cover_time if duration < 0.0 else duration
	_rect.visible = true
	_set_radius(OPEN_RADIUS)
	_material.set_shader_parameter(&"rotation", 0.0)
	var tween: Tween = create_tween().set_parallel()
	tween.tween_method(_set_radius, OPEN_RADIUS, 0.0, time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_method(_set_rotation, 0.0, spin, time)
	await tween.finished


## Abre la estrella desde el centro hasta revelar toda la pantalla.
func reveal(duration: float = -1.0) -> void:
	var time: float = reveal_time if duration < 0.0 else duration
	var tween: Tween = create_tween().set_parallel()
	tween.tween_method(_set_radius, 0.0, OPEN_RADIUS, time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tween.tween_method(_set_rotation, spin, spin * 2.0, time)
	await tween.finished
	_rect.visible = false


func is_covering() -> bool:
	return _rect.visible


func _set_radius(value: float) -> void:
	_material.set_shader_parameter(&"radius", value)


func _set_rotation(value: float) -> void:
	_material.set_shader_parameter(&"rotation", value)


func _update_aspect() -> void:
	var size: Vector2 = get_viewport().get_visible_rect().size
	if size.y > 0.0:
		_material.set_shader_parameter(&"aspect", size.x / size.y)
