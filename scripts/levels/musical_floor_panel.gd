class_name MusicalFloorPanel
extends Node3D
## Cuadro luminoso del suelo de la cámara de Perla.
## Muestra/enuncia las notas y detecta que Steven lo pisa. Un solo Area3D: avanzar
## no exige pisar cuatro baldosas, así el paso es ágil y no se reinicia al moverse.
## Arte final: sustituir Rim/Screen/Markers por el modelo del panel y partículas de notas.

signal stepped

## Colores de las cuatro notas (Do, Mi, Sol, Do agudo).
@export var note_colors: Array[Color] = [
	Color(0.25, 0.95, 1.0),
	Color(0.35, 0.6, 1.0),
	Color(1.0, 0.88, 0.35),
	Color(0.95, 0.55, 0.95),
]
## Sonidos finales opcionales. Si falta alguno se genera un "ping" procedural.
@export var streams: Array[AudioStream] = []
## Ajuste global de tono para los pings (1.0 = frecuencias de ToneFactory).
@export var pitch_scale: float = 1.0
@export var panel_color: Color = Color(0.16, 0.78, 0.9)
@export var idle_energy: float = 0.5
@export var flash_energy: float = 3.6
@export var marker_idle_energy: float = 0.8
## Aunque esté activo, se ignoran pisadas hasta que Steven sale y vuelve a entrar.
@export var input_enabled: bool = false

var _material: StandardMaterial3D
var _marker_materials: Array[StandardMaterial3D] = []
var _streams: Array[AudioStream] = []
var _body_inside: bool = false
var _flash_tween: Tween

@onready var _rim: MeshInstance3D = $Rim
@onready var _screen: MeshInstance3D = $Screen
@onready var _light: OmniLight3D = $Light
@onready var _area: Area3D = $Area
@onready var _player: AudioStreamPlayer = $Player
@onready var _prompt: Label3D = $Prompt
@onready var _markers: Array[MeshInstance3D] = [$Marker1, $Marker2, $Marker3, $Marker4]


func _ready() -> void:
	_material = (_screen.get_surface_override_material(0) as StandardMaterial3D).duplicate()
	_material.albedo_color = panel_color
	_material.emission = panel_color
	_screen.set_surface_override_material(0, _material)
	for marker: MeshInstance3D in _markers:
		var source: StandardMaterial3D = marker.get_surface_override_material(0) as StandardMaterial3D
		var material: StandardMaterial3D = source.duplicate() if source != null else StandardMaterial3D.new()
		marker.set_surface_override_material(0, material)
		_marker_materials.append(material)
	_build_streams()
	_player.pitch_scale = pitch_scale
	_light.light_color = panel_color
	_area.body_entered.connect(_on_body_entered)
	_area.body_exited.connect(_on_body_exited)
	set_enabled(input_enabled)
	show_prompt(0, 0)


## Aparece desde el suelo con una pequeña escala (no bloquea el juego).
func reveal(instant: bool = false) -> void:
	visible = true
	if instant:
		scale = Vector3.ONE
		return
	scale = Vector3(1.0, 0.05, 1.0)
	var tween: Tween = create_tween()
	tween.tween_property(self, "scale", Vector3.ONE, 0.35) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func hide_panel() -> void:
	visible = false
	scale = Vector3.ONE


## Suena y destella la nota indicada. La usan tanto la demostración inicial como el jugador.
func play_note(note_index: int, flash_time: float = 0.45) -> void:
	if _streams.is_empty():
		return
	var index: int = clampi(note_index, 0, _streams.size() - 1)
	_player.stream = _streams[index]
	_player.play()
	var color: Color = note_colors[clampi(index, 0, note_colors.size() - 1)]
	_material.albedo_color = color.lerp(panel_color, 0.55)
	_material.emission = color
	_material.emission_energy_multiplier = flash_energy
	_light.light_color = color
	_light.light_energy = 2.8
	for i: int in _marker_materials.size():
		_marker_materials[i].emission_energy_multiplier = 3.0 if i == index else marker_idle_energy * 0.4
	if _flash_tween != null:
		_flash_tween.kill()
	_flash_tween = create_tween().set_parallel()
	_flash_tween.tween_property(_material, "emission_energy_multiplier", idle_energy, flash_time)
	_flash_tween.tween_property(_material, "albedo_color", panel_color, flash_time)
	_flash_tween.tween_property(_light, "light_energy", 0.0, flash_time)
	for i: int in _marker_materials.size():
		_flash_tween.tween_property(
			_marker_materials[i], "emission_energy_multiplier", marker_idle_energy, flash_time
		)


func set_enabled(enabled: bool) -> void:
	input_enabled = enabled
	_body_inside = is_player_inside()
	_prompt.visible = enabled
	if _flash_tween != null:
		_flash_tween.kill()
	_material.albedo_color = panel_color
	_material.emission = panel_color
	_material.emission_energy_multiplier = idle_energy if enabled else idle_energy * 0.25
	_light.light_energy = 0.0
	for material: StandardMaterial3D in _marker_materials:
		material.emission_energy_multiplier = marker_idle_energy if enabled else marker_idle_energy * 0.2


func show_prompt(index: int, total: int) -> void:
	var touch: bool = GameManager.is_mobile_device()
	if total <= 0:
		_prompt.text = "Toca E: oír la melodía" if touch else "E: oír la melodía"
		return
	if touch:
		_prompt.text = "Pisa el cuadro  %d / %d   ·   Toca E: repetir" % [index + 1, total]
	else:
		_prompt.text = "Pisa el cuadro  %d / %d   ·   E: repetir" % [index + 1, total]


func is_player_inside() -> bool:
	for body: Node3D in _area.get_overlapping_bodies():
		if body is Steven3D:
			return true
	return false


func _build_streams() -> void:
	var frequencies: Array[float] = ToneFactory.NOTE_FREQUENCIES
	for i: int in frequencies.size():
		var stream: AudioStream = streams[i] if i < streams.size() else null
		if stream == null:
			stream = ToneFactory.make_ping(frequencies[i])
		_streams.append(stream)


func _on_body_entered(body: Node3D) -> void:
	if body is Steven3D and input_enabled and not _body_inside:
		_body_inside = true
		stepped.emit()


func _on_body_exited(body: Node3D) -> void:
	if body is Steven3D:
		_body_inside = false
