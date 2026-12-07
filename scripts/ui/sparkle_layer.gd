class_name SparkleLayer
extends Control
## Capa decorativa de destellos suaves para el menú y la pantalla de carga.
## Dibuja estrellas de cuatro puntas blancas/rosas que flotan y parpadean
## lentamente. No necesita texturas externas y se adapta a cualquier resolución.

@export_range(0, 200, 1) var star_count: int = 54
@export var min_size: float = 2.2
@export var max_size: float = 7.5
## Velocidad de deriva vertical (en fracciones de pantalla por segundo).
@export var drift_speed: float = 0.007
## Multiplicador de la velocidad de parpadeo.
@export var twinkle_speed: float = 1.5
@export var base_color: Color = Color(1.0, 1.0, 1.0, 1.0)
@export var accent_color: Color = Color(1.0, 0.64, 0.9, 1.0)

var _time: float = 0.0
var _stars: Array[Dictionary] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)
	_build_stars()


func _process(delta: float) -> void:
	_time += delta
	for star: Dictionary in _stars:
		var point: Vector2 = star["pos"]
		point.y -= drift_speed * float(star["drift"]) * delta
		if point.y < -0.04:
			point.y = 1.04
			point.x = fmod(point.x + 0.37, 1.0)
		star["pos"] = point
	queue_redraw()


func _draw() -> void:
	var area: Vector2 = size
	if area.x <= 0.0 or area.y <= 0.0:
		return

	for star: Dictionary in _stars:
		var point: Vector2 = star["pos"]
		var center := Vector2(point.x * area.x, point.y * area.y)
		var radius: float = float(star["size"])
		var twinkle: float = pow(
			0.5 + 0.5 * sin(_time * float(star["speed"]) * twinkle_speed + float(star["phase"])),
			2.2
		)
		var color: Color = accent_color if bool(star["accent"]) else base_color
		var alpha: float = 0.16 + 0.74 * twinkle

		# Halo suave.
		draw_circle(center, radius * 2.0, Color(color.r, color.g, color.b, alpha * 0.10))

		# Cruz vertical y horizontal: una estrella de cuatro puntas.
		var thin: float = radius * 0.34
		draw_colored_polygon(
			PackedVector2Array([
				center + Vector2(0.0, -radius),
				center + Vector2(thin, 0.0),
				center + Vector2(0.0, radius),
				center + Vector2(-thin, 0.0),
			]),
			Color(color.r, color.g, color.b, alpha)
		)
		draw_colored_polygon(
			PackedVector2Array([
				center + Vector2(-radius, 0.0),
				center + Vector2(0.0, -thin),
				center + Vector2(radius, 0.0),
				center + Vector2(0.0, thin),
			]),
			Color(color.r, color.g, color.b, alpha * 0.82)
		)
		draw_circle(center, radius * 0.20, Color(1.0, 1.0, 1.0, alpha))


func _build_stars() -> void:
	_stars.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5EED5EED
	var total: int = maxi(star_count, 0)
	for index: int in total:
		_stars.append({
			"pos": Vector2(rng.randf(), rng.randf()),
			"size": rng.randf_range(min_size, max_size),
			"phase": rng.randf_range(0.0, TAU),
			"speed": rng.randf_range(0.55, 1.5),
			"drift": rng.randf_range(0.35, 1.0),
			"accent": rng.randf() < 0.42,
		})
