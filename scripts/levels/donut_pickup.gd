class_name DonutPickup
extends Area3D
## Dona coleccionable: flota, gira y cura +25 de salud (sin pasar de 100).
## Solo está activa en Media/Imposible. En Fácil se oculta y se desactiva.
## La recogida se guarda en GameManager para que no reaparezca al recargar la sala.
## Arte final: sustituir el toro procedural por el modelo de dona definitivo.

signal collected

@export var heal_amount: int = 25
@export var spin_speed: float = 1.8
@export var bob_height: float = 0.16
@export var bob_speed: float = 2.1
## Identificador estable. Si queda vacío se usa la ruta del nodo en la escena.
@export var pickup_id: String = ""

var _time: float = 0.0
var _base_y: float = 0.0
var _taken: bool = false

@onready var _visual: Node3D = $Visual
@onready var _audio: AudioStreamPlayer3D = $Audio


func _ready() -> void:
	if _is_inactive():
		queue_free()
		return
	_base_y = _visual.position.y
	body_entered.connect(_on_body_entered)
	_audio.stream = ToneFactory.make_ping(880.0, 0.55, 0.42)


func _process(delta: float) -> void:
	if _taken:
		return
	_time += delta
	_visual.rotation.y += spin_speed * delta
	_visual.position.y = _base_y + sin(_time * bob_speed) * bob_height


func _is_inactive() -> bool:
	if GameManager.is_easy_mode():
		return true
	return GameManager.has_experience(_experience_key())


func _experience_key() -> StringName:
	var id: String = pickup_id if not pickup_id.is_empty() else String(get_path())
	return StringName("pickup_donut_" + id)


func _on_body_entered(body: Node3D) -> void:
	if _taken or not body is Steven3D:
		return
	var steven: Steven3D = body as Steven3D
	_taken = true
	set_deferred(&"monitoring", false)
	steven.heal(heal_amount)
	GameManager.log_experience(_experience_key(), true)
	collected.emit()
	_stop_and_fade()


## Oculta el modelo y deja sonar la recogida antes de liberar el nodo.
func _stop_and_fade() -> void:
	_visual.visible = false
	_audio.play()
	var tween: Tween = create_tween()
	tween.tween_interval(0.7)
	tween.tween_callback(queue_free)
