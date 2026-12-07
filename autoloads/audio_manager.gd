extends Node
## Autoload de audio: reproduce música de fondo por escena con transición suave.
## Usa un único AudioStreamPlayer para evitar solapamientos entre niveles.
## La música empieza a volumen completo (sin fundido de entrada) para que suene
## desde el primer instante; solo se hace fundido al cambiar de pista o al parar.

const MUSIC_BUS: StringName = &"Music"

var _player: AudioStreamPlayer
var _fade_tween: Tween


func _ready() -> void:
	# El autoload y su reproductor siguen activos aunque el árbol esté pausado.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_player = AudioStreamPlayer.new()
	_player.name = &"MusicPlayer"
	_player.bus = _resolve_music_bus()
	_player.process_mode = Node.PROCESS_MODE_ALWAYS
	_player.volume_db = 0.0
	add_child(_player)
	_player.finished.connect(_on_music_finished)


func _exit_tree() -> void:
	# Libera la reproducción antes de cerrar para no dejar recursos de audio vivos.
	_kill_tween()
	if _player != null:
		_player.stop()
		_player.stream = null


## Reproduce una pista de música. Si ya suena la misma, no la reinicia.
func play_music(stream: AudioStream, fade_duration: float = 0.5) -> void:
	if stream == null:
		push_warning("AudioManager.play_music recibió un stream nulo.")
		return
	if _player == null:
		return

	_ensure_loop(stream)
	if _player.stream == stream and _player.playing:
		return

	_kill_tween()

	if _player.playing and fade_duration > 0.0:
		# Fundido cruzado: baja la pista actual, cambia y sube la nueva.
		var half: float = fade_duration * 0.5
		_fade_tween = _make_tween()
		_fade_tween.tween_property(_player, "volume_db", -40.0, half) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		_fade_tween.tween_callback(_start_stream.bind(stream, -40.0))
		_fade_tween.tween_property(_player, "volume_db", 0.0, half) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		return

	# Primera reproducción o cambio inmediato: volumen completo desde el inicio.
	_start_stream(stream, 0.0)


func stop_music(fade_duration: float = 0.5) -> void:
	_kill_tween()
	if _player == null or not _player.playing:
		return
	if fade_duration <= 0.0:
		_player.stop()
		_player.volume_db = 0.0
		return
	_fade_tween = _make_tween()
	_fade_tween.tween_property(_player, "volume_db", -40.0, fade_duration) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_fade_tween.tween_callback(func() -> void:
		_player.stop()
		_player.volume_db = 0.0
	)


func _start_stream(stream: AudioStream, start_volume_db: float) -> void:
	_ensure_loop(stream)
	_player.stream = stream
	_player.volume_db = start_volume_db
	_player.play()
	print("[AudioManager] Reproduciendo: %s (bus: %s)" % [
		stream.resource_path,
		String(_player.bus),
	])


func _on_music_finished() -> void:
	# Respaldo por si el recurso importado no trae loop activo.
	if _player != null and _player.stream != null:
		_player.play()


func _make_tween() -> Tween:
	var tween: Tween = create_tween()
	# Los fundidos siguen avanzando aunque el juego esté pausado.
	tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	return tween


func _kill_tween() -> void:
	if _fade_tween != null:
		_fade_tween.kill()
		_fade_tween = null


## Garantiza bucle en los formatos de audio más comunes de Godot.
func _ensure_loop(stream: AudioStream) -> void:
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamWAV:
		(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true


func _resolve_music_bus() -> StringName:
	var bus_index: int = AudioServer.get_bus_index(MUSIC_BUS)
	if bus_index >= 0:
		return MUSIC_BUS
	return &"Master"
