class_name ToneFactory
extends RefCounted
## Genera sonidos procedurales (AudioStreamWAV) para prototipos, sin archivos de audio.
## Aquí: cuando existan audios finales, asignarlos en el inspector (las baldosas y el panel
## usan estos tonos solo si no tienen un AudioStream propio).

const MIX_RATE: int = 22050

## Notas de la melodía de Perla (Do5, Mi5, Sol5, Do6).
const NOTE_FREQUENCIES: Array[float] = [523.25, 659.25, 783.99, 1046.5]


## Tono tipo campanita ("ping"): seno con un armónico y caída exponencial.
static func make_ping(frequency: float, duration: float = 0.7, volume: float = 0.45) -> AudioStreamWAV:
	var frames: int = int(MIX_RATE * duration)
	var data: PackedByteArray = PackedByteArray()
	data.resize(frames * 2)
	for i: int in frames:
		var t: float = float(i) / MIX_RATE
		var envelope: float = exp(-t * 5.5) * minf(1.0, t * 300.0)
		var sample: float = sin(TAU * frequency * t) * 0.75 + sin(TAU * frequency * 2.0 * t) * 0.25
		data.encode_s16(i * 2, int(clampf(sample * envelope * volume, -1.0, 1.0) * 32767.0))
	return _to_wav(data)


## Zumbido grave para indicar un error.
static func make_buzz(duration: float = 0.45, volume: float = 0.35) -> AudioStreamWAV:
	var frames: int = int(MIX_RATE * duration)
	var data: PackedByteArray = PackedByteArray()
	data.resize(frames * 2)
	for i: int in frames:
		var t: float = float(i) / MIX_RATE
		var envelope: float = 1.0 - t / duration
		var square: float = 1.0 if fmod(t * 140.0, 1.0) < 0.5 else -1.0
		data.encode_s16(i * 2, int(clampf(square * envelope * volume, -1.0, 1.0) * 32767.0))
	return _to_wav(data)


static func _to_wav(data: PackedByteArray) -> AudioStreamWAV:
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = data
	return wav
