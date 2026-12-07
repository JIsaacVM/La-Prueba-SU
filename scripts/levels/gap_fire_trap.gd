class_name GapFireTrap
extends Node3D
## Columna de fuego vertical que ocupa una ranura entre dos bloques de lava.
## Se enciende y apaga en ciclos desfasados (`cycle_offset`) para crear una ola:
## el jugador puede esperar en un bloque y cruzar cuando la ranura se apaga.
## Mientras está encendida, la caja de peligro quema al jugador una vez por ráfaga.

## Retraso dentro del ciclo (segundos). Encadena varias trampas para hacer la ola:
## la trampa se enciende al cumplirse este tiempo desde el inicio de cada ciclo.
@export var cycle_offset: float = 0.0
## Segundos que la columna permanece encendida.
@export var on_time: float = 1.1
## Segundos que permanece apagada.
@export var off_time: float = 1.9
## Daño por contacto con la llama (GameManager usa 20 en Media y 35 en Difícil).
@export var damage: int = 20
## Permite apagar todas las trampas desde el inspector (pruebas o sala limpia).
@export var enabled: bool = true
## Modo Fácil: la llama solo destella/suena al tocar a Steven, sin daño ni reinicio.
@export var harmless: bool = false

var _time: float = 0.0
var _active: bool = false
var _damaged_this_burst: bool = false

@onready var _visual: Node3D = $Visual
@onready var _light: OmniLight3D = $Light
@onready var _hazard: Area3D = $Hazard
@onready var _shape: CollisionShape3D = $Hazard/Shape


func _ready() -> void:
	_time = 0.0
	_hazard.body_entered.connect(_on_hazard_body_entered)
	_apply_state(false, true)


func _process(delta: float) -> void:
	if not enabled:
		if _active:
			_apply_state(false, false)
		return
	_time += delta
	var cycle: float = maxf(on_time + off_time, 0.01)
	var active: bool = fposmod(_time - float(cycle_offset), cycle) < on_time
	if active != _active:
		_apply_state(active, false)
	if _active:
		var flicker: float = 1.0 + 0.08 * sin(Time.get_ticks_msec() * 0.018 + float(cycle_offset) * 6.0)
		_visual.scale = Vector3(1.0, flicker, 1.0)
		_light.light_energy = 2.4 * flicker


func _apply_state(active: bool, instant: bool) -> void:
	_active = active
	_visual.visible = active
	_light.visible = active
	_light.light_energy = 2.4 if active else 0.0
	_shape.set_deferred(&"disabled", not active)
	_damaged_this_burst = false
	if active and not instant:
		call_deferred(&"_check_overlaps")


func _check_overlaps() -> void:
	if not _active:
		return
	for body: Node3D in _hazard.get_overlapping_bodies():
		_on_hazard_body_entered(body)


func _on_hazard_body_entered(body: Node3D) -> void:
	if not _active or _damaged_this_burst:
		return
	var steven: Steven3D = body as Steven3D
	if steven == null:
		return
	_damaged_this_burst = true
	if harmless:
		steven.block_hazard(global_position + Vector3.UP * 1.2)
		return
	steven.take_damage(damage, global_position + Vector3.UP * 1.2)
