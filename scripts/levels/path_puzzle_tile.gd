class_name PathPuzzleTile
extends Node3D
## Baldosa individual del camino secuencial de la Cámara de Perla.
##
## Cada instancia posee su propio MeshInstance3D, su propio StandardMaterial3D
## (creado con new() en _ready, nunca compartido) y su propio Area3D de detección.
## La sala ilumina solo la baldosa siguiente del camino; el resto queda apagada.
## Cuando Steven entra en el Area3D se emite `stepped` para que la sala valide
## el orden, reenvíe la pista a la baldosa adyacente o reinicie el recorrido.

signal stepped(tile: PathPuzzleTile)

enum TileState { IDLE, HINT, DONE, WRONG }

@export_group("Cuadrícula")
## Fila y columna dentro de la matriz de baldosas (solo para validar adyacencia).
@export var grid_row: int = 0
@export var grid_col: int = 0
## Orden dentro del camino. -1 = baldosa decorativa que no forma parte del camino.
@export var path_index: int = -1
## Nota que suena al iluminarse (índice en ToneFactory.NOTE_FREQUENCIES).
@export var note_index: int = 0

@export_group("Apariencia")
@export var idle_color: Color = Color(0.16, 0.28, 0.36, 1)
@export var hint_color: Color = Color(0.28, 0.95, 1.0, 1)
@export var done_color: Color = Color(0.18, 0.62, 0.54, 1)
@export var wrong_color: Color = Color(1.0, 0.3, 0.36, 1)
@export var idle_energy: float = 0.08
@export var hint_energy: float = 3.2
@export var done_energy: float = 0.7
@export var wrong_energy: float = 2.2

@export_group("Audio")
## Audio final opcional; si está vacío se genera un "ping" procedural.
@export var stream: AudioStream

## La sala activa/desactiva la detección según su fase (intro, camino, escalera...).
var input_enabled: bool = false

var _material: StandardMaterial3D
var _state: TileState = TileState.IDLE
var _pulse_tween: Tween
var _flash_tween: Tween
var _step_tween: Tween

@onready var _surface: MeshInstance3D = $Surface
@onready var _area: Area3D = $Area
@onready var _glow: OmniLight3D = $Glow
@onready var _player: AudioStreamPlayer = $Player


func _ready() -> void:
	# Material exclusivo de ESTA baldosa: jamás un SubResource compartido.
	_material = StandardMaterial3D.new()
	_material.albedo_color = idle_color
	_material.metallic = 0.12
	_material.roughness = 0.42
	_material.emission_enabled = true
	_material.emission = idle_color
	_material.emission_energy_multiplier = idle_energy
	_surface.set_surface_override_material(0, _material)

	if stream == null:
		var frequencies: Array[float] = ToneFactory.NOTE_FREQUENCIES
		stream = ToneFactory.make_ping(
			frequencies[clampi(note_index, 0, frequencies.size() - 1)]
		)
	_player.stream = stream
	_glow.light_color = hint_color
	_area.body_entered.connect(_on_body_entered)
	_apply_state(false)


func set_input_enabled(enabled: bool) -> void:
	input_enabled = enabled


## Ilumina y suena esta baldosa como pista del paso actual.
func hint() -> void:
	_set_state(TileState.HINT, true)
	play_note()


## La baldosa ya fue pisada correctamente: se queda encendida pero firme.
func mark_done() -> void:
	_set_state(TileState.DONE, false)
	_flash_to(hint_energy, 2.0, 0.3)


## Aviso visual de pisada fuera de secuencia. La sala reinicia el camino en seguida.
func flash_wrong() -> void:
	_set_state(TileState.WRONG, false)
	_flash_to(wrong_energy, 1.5, 0.35)


## Modo Fácil: cualquier baldosa responde con luz y sonido aunque no sea del camino.
func flash_step(hold: float = 0.55) -> void:
	if _step_tween != null:
		_step_tween.kill()
		_step_tween = null
	hint()
	_step_tween = create_tween()
	_step_tween.tween_interval(maxf(hold, 0.1))
	_step_tween.tween_callback(reset_tile)


func reset_tile() -> void:
	_set_state(TileState.IDLE, false)


func play_note() -> void:
	if _player.stream != null and not _player.playing:
		_player.play()


func get_state() -> TileState:
	return _state


func _set_state(state: TileState, animate: bool) -> void:
	_state = state
	if _pulse_tween != null:
		_pulse_tween.kill()
		_pulse_tween = null
	if _flash_tween != null and (state == TileState.IDLE or state == TileState.HINT):
		_flash_tween.kill()
		_flash_tween = null
	_apply_state(animate)


func _apply_state(animate: bool) -> void:
	match _state:
		TileState.HINT:
			_material.albedo_color = hint_color
			_material.emission = hint_color
			_material.emission_energy_multiplier = hint_energy * 0.35
			_glow.light_color = hint_color
			_glow.light_energy = 0.5
			if animate:
				_start_pulse()
		TileState.DONE:
			_material.albedo_color = done_color
			_material.emission = done_color
			_material.emission_energy_multiplier = done_energy
			_glow.light_color = done_color
			_glow.light_energy = 0.25
		TileState.WRONG:
			_material.albedo_color = wrong_color
			_material.emission = wrong_color
			_material.emission_energy_multiplier = wrong_energy
			_glow.light_color = wrong_color
			_glow.light_energy = 1.5
		_:
			_material.albedo_color = idle_color
			_material.emission = idle_color
			_material.emission_energy_multiplier = idle_energy
			_glow.light_energy = 0.0


func _start_pulse() -> void:
	_pulse_tween = create_tween().set_parallel().set_loops()
	_pulse_tween.tween_property(_material, "emission_energy_multiplier", hint_energy, 0.45) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_pulse_tween.tween_property(_glow, "light_energy", 1.8, 0.45) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_pulse_tween.tween_property(_material, "emission_energy_multiplier", hint_energy * 0.35, 0.45) \
		.set_delay(0.45).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_pulse_tween.tween_property(_glow, "light_energy", 0.5, 0.45) \
		.set_delay(0.45).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _flash_to(peak_energy: float, peak_light: float, duration: float) -> void:
	if _flash_tween != null:
		_flash_tween.kill()
	_material.emission_energy_multiplier = peak_energy
	_glow.light_energy = peak_light
	var target_energy: float = done_energy if _state == TileState.DONE else idle_energy
	var target_light: float = 0.25 if _state == TileState.DONE else 0.0
	_flash_tween = create_tween().set_parallel()
	_flash_tween.tween_property(_material, "emission_energy_multiplier", target_energy, duration)
	_flash_tween.tween_property(_glow, "light_energy", target_light, duration)


func _on_body_entered(body: Node3D) -> void:
	if input_enabled and body is Steven3D:
		stepped.emit(self)
