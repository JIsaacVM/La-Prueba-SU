class_name DialogueBox
extends CanvasLayer
## Cuadro de diálogo paso a paso con efecto máquina de escribir.
## Avanza con "interact", "ui_accept" (Enter/Espacio) o clic izquierdo.
## Cada línea es un Dictionary: {"speaker": String, "text": String, "event": StringName (opcional)}.
## Si una línea trae "event", se emite dialogue_event al mostrarla.
## Modo automático (`start_dialogue(lines, true)`): las líneas avanzan solas y NO captura
## teclas, para comentarios o voces de fondo que no deben frenar al jugador.

signal dialogue_started
signal line_shown(index: int, speaker: String)
signal dialogue_event(event_name: StringName)
signal dialogue_finished

## Claves normalizadas (minúsculas, sin acentos) para que el color coincida
## siempre con el mismo hablante, escriba el diálogo "Amatista" o "AMATISTA".
const SPEAKER_COLORS: Dictionary = {
	"steven": Color(0.93, 0.3, 0.4),
	"garnet": Color(0.72, 0.16, 0.38),
	"amatista": Color(0.58, 0.4, 0.88),
	"perla": Color(0.35, 0.72, 0.8),
	"las gemas": Color(0.95, 0.5, 0.75),
}
const DEFAULT_SPEAKER_COLOR: Color = Color(0.5, 0.42, 0.6)
const NARRATION_COLOR: Color = Color(0.85, 0.8, 1.0)
const SPEECH_COLOR: Color = Color(1.0, 0.97, 0.95)

## Tono base del "voice blip" por personaje (el pitch varía un poco en cada sílaba).
const SPEAKER_PITCHES: Dictionary = {
	"steven": 1.12,
	"garnet": 0.74,
	"amatista": 0.94,
	"perla": 1.2,
	"las gemas": 1.0,
}
const DEFAULT_BLIP_PITCH: float = 0.9
const BLIP_MIN_INTERVAL: float = 0.038
const BLIP_VOLUME_DB: float = -9.0

## Retratos: colocar las imágenes exactamente en estas rutas (PNG con transparencia recomendado):
##   res://assets/portraits/steven.png
##   res://assets/portraits/garnet.png
##   res://assets/portraits/amatista.png
##   res://assets/portraits/perla.png
## El nombre del hablante se normaliza (minúsculas, sin acentos), así que sirven
## "Amatista", "amatista" o "AMATISTA". Si el archivo no existe se muestra el
## recuadro "Retrato" y NO se intenta cargarlo (evita errores de ResourceLoader).
const PORTRAIT_DIR: String = "res://assets/portraits/"
const PORTRAIT_FILES: Dictionary = {
	"steven": "steven.png",
	"garnet": "garnet.png",
	"amatista": "amatista.png",
	"perla": "perla.png",
	# Alias en inglés por si algún diálogo usa otros nombres.
	"amethyst": "amatista.png",
	"pearl": "perla.png",
}
const ACCENTED_CHARS: String = "áàäâéèëêíìïîóòöôúùüûñç"
const PLAIN_CHARS: String = "aaaaeeeeiiiioooouuuunc"

## Velocidad muy rápida: las líneas se escriben casi al instante.
@export var characters_per_second: float = 240.0
## Modo automático: pausa breve al terminar cada línea (más por letra).
@export var auto_hold_base: float = 0.4
@export var auto_hold_per_char: float = 0.007

var _lines: Array[Dictionary] = []
var _index: int = -1
var _active: bool = false
var _auto_advance: bool = false
var _auto_tween: Tween
## Máquina de escribir manual: permite emitir el blip al ritmo de los caracteres.
var _typing: bool = false
var _visible_chars: float = 0.0
var _text_length: int = 0
var _shown_chars: int = 0
var _blip_cooldown: float = 0.0
var _blip_pitch: float = DEFAULT_BLIP_PITCH
var _voice_player: AudioStreamPlayer
var _voice_stream: AudioStreamWAV
## Cache de retratos ya cargados (clave normalizada -> Texture2D).
var _portrait_cache: Dictionary = {}
## Evita que el clic emulado por un toque avance el diálogo dos veces.
var _last_touch_msec: int = -1000

@onready var _root: Control = $Root
var _name_style: StyleBoxFlat

@onready var _name_tag: PanelContainer = $Root/NameTag
@onready var _speaker_label: Label = $Root/NameTag/SpeakerLabel
@onready var _text_label: Label = $Root/Panel/VBox/TextLabel
@onready var _continue_hint: Label = $Root/Panel/VBox/ContinueHint
@onready var _portrait_frame: Panel = $Root/PortraitFrame
@onready var _portrait: TextureRect = $Root/PortraitFrame/Portrait
@onready var _portrait_placeholder: Label = $Root/PortraitFrame/PortraitPlaceholder


func _ready() -> void:
	_root.visible = false
	# En móvil no tiene sentido pedir E/Enter/Clic.
	if _is_touch_device():
		_continue_hint.text = "Toca para continuar  >"
	# Copia propia del estilo de la etiqueta para cambiar su color según quién habla.
	_name_style = (_name_tag.get_theme_stylebox(&"panel") as StyleBoxFlat).duplicate()
	_name_tag.add_theme_stylebox_override(&"panel", _name_style)
	_setup_voice_blip()


func _is_touch_device() -> bool:
	return OS.has_feature("mobile") or OS.get_name() == "Android" or OS.get_name() == "iOS"


func _process(delta: float) -> void:
	if not _typing:
		return
	_blip_cooldown = maxf(_blip_cooldown - delta, 0.0)
	_visible_chars += characters_per_second * delta
	var current_chars: int = int(_visible_chars)
	if current_chars > _shown_chars:
		_shown_chars = current_chars
		_try_play_blip()
	if _visible_chars >= float(_text_length):
		_typing = false
		_text_label.visible_ratio = 1.0
		_on_typing_finished()
	else:
		_text_label.visible_ratio = _visible_chars / float(_text_length)


func _input(event: InputEvent) -> void:
	if not _active or _auto_advance:
		return
	var advance_requested: bool = false
	if event is InputEventScreenTouch:
		# Tocar cualquier punto del panel (o de la pantalla) avanza/cierra.
		if (event as InputEventScreenTouch).pressed:
			_last_touch_msec = Time.get_ticks_msec()
			advance_requested = true
	elif event is InputEventMouseButton:
		var mouse_click: InputEventMouseButton = event as InputEventMouseButton
		# El toque emula un clic: ignorarlo para no avanzar dos líneas de golpe.
		if Time.get_ticks_msec() - _last_touch_msec < 250:
			return
		advance_requested = mouse_click.pressed and mouse_click.button_index == MOUSE_BUTTON_LEFT
	else:
		advance_requested = event.is_action_pressed(&"interact") \
			or event.is_action_pressed(&"ui_accept")
	if not advance_requested:
		return
	# Consumimos la tecla para que no la reciba la sala (evita re-abrir el diálogo).
	get_viewport().set_input_as_handled()
	if _is_typing():
		_finish_typing()
	else:
		_show_next_line()


func start_dialogue(lines: Array[Dictionary], auto_advance: bool = false) -> void:
	if lines.is_empty():
		return
	_kill_auto_tween()
	_auto_advance = auto_advance
	_lines = lines.duplicate()
	_index = -1
	_active = true
	_root.visible = true
	dialogue_started.emit()
	_show_next_line()


func is_active() -> bool:
	return _active


## true si el diálogo actual avanza solo (no bloquea al jugador).
func is_auto_advancing() -> bool:
	return _active and _auto_advance


## Normaliza "Amatista", "AMATISTA" o "amatista" a una misma clave.
func _normalize_speaker(speaker: String) -> String:
	var normalized: String = speaker.strip_edges().to_lower()
	for i: int in ACCENTED_CHARS.length():
		normalized = normalized.replace(ACCENTED_CHARS[i], PLAIN_CHARS[i])
	return normalized


## Muestra el retrato del hablante o el marcador si la imagen aún no existe.
func _update_portrait(speaker: String) -> void:
	var key: String = _normalize_speaker(speaker)
	if speaker.is_empty():
		# Narración: no hay hablante ni retrato.
		_portrait_frame.visible = false
		return
	# Mantener el marco visible también para "Las Gemas" evita el parpadeo entre
	# líneas consecutivas cuando no hay un PNG de grupo.
	_portrait_frame.visible = true
	var texture: Texture2D = null
	if PORTRAIT_FILES.has(key):
		var path: String = PORTRAIT_DIR + str(PORTRAIT_FILES[key])
		texture = _portrait_cache.get(key) as Texture2D
		if texture == null and ResourceLoader.exists(path):
			texture = load(path) as Texture2D
			_portrait_cache[key] = texture
	_portrait.texture = texture
	_portrait.visible = texture != null
	_portrait_placeholder.text = "Gemas" if key == "las gemas" else "Retrato"
	_portrait_placeholder.visible = texture == null


func _show_next_line() -> void:
	_index += 1
	if _index >= _lines.size():
		_end_dialogue()
		return
	var line: Dictionary = _lines[_index]
	var speaker: String = str(line.get("speaker", ""))
	var text: String = str(line.get("text", ""))

	_name_tag.visible = not speaker.is_empty()
	_speaker_label.text = speaker
	_name_style.bg_color = SPEAKER_COLORS.get(_normalize_speaker(speaker), DEFAULT_SPEAKER_COLOR)
	_name_tag.reset_size()
	_update_portrait(speaker)
	# Las líneas sin hablante son narración.
	_text_label.add_theme_color_override(&"font_color", NARRATION_COLOR if speaker.is_empty() else SPEECH_COLOR)
	_text_label.text = text
	_text_label.visible_ratio = 0.0
	_continue_hint.visible = false

	_text_length = maxi(text.length(), 1)
	_visible_chars = 0.0
	_shown_chars = 0
	_blip_cooldown = 0.0
	_blip_pitch = float(
		SPEAKER_PITCHES.get(_normalize_speaker(speaker), DEFAULT_BLIP_PITCH)
	)
	_typing = true

	line_shown.emit(_index, speaker)
	if line.has("event"):
		dialogue_event.emit(StringName(str(line["event"])))


func _is_typing() -> bool:
	return _typing


func _finish_typing() -> void:
	_typing = false
	_visible_chars = float(_text_length)
	_shown_chars = _text_length
	_text_label.visible_ratio = 1.0
	_on_typing_finished()


# --- Voces de texto -----------------------------------------------------------

func _setup_voice_blip() -> void:
	_voice_stream = _build_voice_stream()
	_voice_player = AudioStreamPlayer.new()
	_voice_player.name = &"VoiceBlip"
	_voice_player.stream = _voice_stream
	_voice_player.volume_db = BLIP_VOLUME_DB
	add_child(_voice_player)


## Blip corto tipo RPG: un tono con armónico y caída rápida.
func _build_voice_stream() -> AudioStreamWAV:
	var sample_rate: int = 22050
	var duration: float = 0.055
	var count: int = int(float(sample_rate) * duration)
	var data: PackedByteArray = PackedByteArray()
	data.resize(count * 2)
	for i in count:
		var t: float = float(i) / float(sample_rate)
		var envelope: float = exp(-t * 55.0)
		var wave: float = sin(TAU * 540.0 * t) + 0.3 * sin(TAU * 1080.0 * t)
		var sample: float = clampf(wave * envelope * 0.32, -1.0, 1.0)
		data.encode_s16(i * 2, int(sample * 32767.0))
	var stream: AudioStreamWAV = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = sample_rate
	stream.stereo = false
	stream.data = data
	return stream


func _try_play_blip() -> void:
	if _blip_cooldown > 0.0:
		return
	var char_index: int = clampi(_shown_chars - 1, 0, _text_length - 1)
	var character: String = _text_label.text.substr(char_index, 1)
	# Los espacios no vocalizan.
	if character.strip_edges().is_empty():
		return
	_blip_cooldown = BLIP_MIN_INTERVAL
	if _voice_player == null:
		return
	_voice_player.pitch_scale = _blip_pitch * randf_range(0.93, 1.07)
	_voice_player.play()


func _on_typing_finished() -> void:
	_continue_hint.visible = not _auto_advance
	if _auto_advance:
		_kill_auto_tween()
		var hold: float = auto_hold_base + auto_hold_per_char * float(_text_label.text.length())
		_auto_tween = create_tween()
		_auto_tween.tween_interval(hold)
		_auto_tween.tween_callback(_show_next_line)


func _kill_auto_tween() -> void:
	if _auto_tween != null:
		_auto_tween.kill()
		_auto_tween = null


func _end_dialogue() -> void:
	_typing = false
	_kill_auto_tween()
	_active = false
	_auto_advance = false
	_portrait_frame.visible = false
	_root.visible = false
	_lines.clear()
	dialogue_finished.emit()
