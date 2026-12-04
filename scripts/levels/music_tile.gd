class_name MusicTile
extends Node3D
## Baldosa musical: al pisarla emite su nota y se ilumina.
## Arte final: reemplazar las mallas por el modelo de la baldosa + partículas de notas.

signal stepped(tile: MusicTile)

## Índice de la nota (0-3) dentro de ToneFactory.NOTE_FREQUENCIES.
@export var note_index: int = 0
@export var color: Color = Color(0.4, 0.95, 1.0)
## Audio final opcional; si queda vacío se genera un "ping" procedural.
@export var stream: AudioStream
@export var idle_energy: float = 0.35
@export var flash_energy: float = 4.0

var input_enabled: bool = false

var _material: StandardMaterial3D
var _flash_tween: Tween

@onready var _light_mesh: MeshInstance3D = $Light
@onready var _omni: OmniLight3D = $Glow
@onready var _area: Area3D = $Area
@onready var _player: AudioStreamPlayer = $Player


func _ready() -> void:
	_material = (_light_mesh.get_surface_override_material(0) as StandardMaterial3D).duplicate()
	_material.albedo_color = color
	_material.emission = color
	_material.emission_energy_multiplier = idle_energy
	_light_mesh.set_surface_override_material(0, _material)
	_omni.light_color = color
	_omni.light_energy = 0.0
	if stream == null:
		var freqs: Array[float] = ToneFactory.NOTE_FREQUENCIES
		stream = ToneFactory.make_ping(freqs[clampi(note_index, 0, freqs.size() - 1)])
	_player.stream = stream
	_area.body_entered.connect(_on_body_entered)


## Suena la nota y destella (lo usan tanto el panel al enseñar la melodía como el jugador).
func play_note(flash_time: float = 0.4) -> void:
	_player.play()
	if _flash_tween != null:
		_flash_tween.kill()
	_material.emission_energy_multiplier = flash_energy
	_omni.light_energy = 2.5
	_flash_tween = create_tween().set_parallel()
	_flash_tween.tween_property(_material, "emission_energy_multiplier", idle_energy, flash_time)
	_flash_tween.tween_property(_omni, "light_energy", 0.0, flash_time)


## Atenúa la baldosa cuando no se puede pisar (mientras el panel enseña la melodía).
func set_dimmed(dimmed: bool) -> void:
	if _flash_tween == null or not _flash_tween.is_running():
		_material.emission_energy_multiplier = idle_energy * (0.4 if dimmed else 1.0)


func _on_body_entered(body: Node3D) -> void:
	if body is Steven3D and input_enabled:
		stepped.emit(self)
