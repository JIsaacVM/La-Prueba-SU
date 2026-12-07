class_name HexButton
extends BaseButton
## Botón hexagonal/biselado translúcido para el selector de dificultad.
## Dibuja su propio marco con una cruz de gemas: relleno de vidrio morado,
## borde rosa neón, brillo al pasar el cursor o al enfocar y texto centrado.

@export var label_text: String = "Fácil":
	set(value):
		label_text = value
		queue_redraw()
@export var font_size: int = 24
@export var fill_color: Color = Color(0.28, 0.16, 0.36, 0.62)
@export var fill_hover_color: Color = Color(0.55, 0.22, 0.58, 0.82)
@export var fill_pressed_color: Color = Color(0.42, 0.12, 0.5, 0.92)
@export var border_color: Color = Color(1.0, 0.55, 0.92, 0.9)
@export var border_hover_color: Color = Color(1.0, 0.88, 0.98, 1.0)
@export var text_color: Color = Color(1.0, 0.97, 1.0, 1.0)
@export var text_outline_color: Color = Color(0.23, 0.14, 0.29, 1.0)

var _hovered: bool = false
var _pressed: bool = false


func _ready() -> void:
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	focus_mode = Control.FOCUS_ALL
	if custom_minimum_size == Vector2.ZERO:
		custom_minimum_size = Vector2(240.0, 62.0)
	mouse_entered.connect(_on_hover_changed.bind(true))
	mouse_exited.connect(_on_hover_changed.bind(false))
	button_down.connect(_on_button_down)
	button_up.connect(_on_button_up)
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)
	resized.connect(queue_redraw)


func _draw() -> void:
	var area: Vector2 = size
	if area.x <= 0.0 or area.y <= 0.0:
		return

	var active: bool = _hovered or has_focus()
	var fill: Color = fill_pressed_color if _pressed else (
		fill_hover_color if active else fill_color
	)
	var border: Color = border_hover_color if active else border_color

	# Halo exterior suave.
	if active:
		draw_colored_polygon(
			_hex_points(-5.0),
			Color(border.r, border.g, border.b, 0.18)
		)

	draw_colored_polygon(_hex_points(2.0), fill)

	var outline: PackedVector2Array = _hex_points(2.0)
	outline.append(outline[0])
	draw_polyline(outline, border, 2.4, true)

	# Brillo superior tipo bisel de vidrio.
	var geometry: PackedVector2Array = _hex_points(2.0)
	var cut: float = minf(area.x * 0.14, area.y * 0.5)
	var highlight_start := geometry[0] + Vector2(cut * 0.25, 2.0)
	var highlight_end := geometry[1] - Vector2(cut * 0.25, -2.0)
	draw_line(
		highlight_start,
		highlight_end,
		Color(1.0, 1.0, 1.0, 0.24 if not _pressed else 0.10),
		1.4,
		true
	)

	var font: Font = get_theme_font(&"font")
	if font == null:
		font = ThemeDB.fallback_font
	if font == null:
		return
	var font_px: int = font_size
	if font_px <= 0:
		font_px = get_theme_default_font_size()
	var text_size: Vector2 = font.get_string_size(
		label_text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1.0,
		font_px
	)
	var text_pos := Vector2(
		(area.x - text_size.x) * 0.5,
		(area.y - text_size.y) * 0.5 + font.get_ascent(font_px)
	)
	draw_string_outline(
		font,
		text_pos,
		label_text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1.0,
		font_px,
		4,
		text_outline_color
	)
	draw_string(
		font,
		text_pos,
		label_text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1.0,
		font_px,
		text_color
	)


func _hex_points(inset: float) -> PackedVector2Array:
	var area: Vector2 = size
	var cut: float = minf(area.x * 0.14, area.y * 0.5)
	var left: float = inset
	var right: float = area.x - inset
	var top: float = inset
	var bottom: float = area.y - inset
	var middle: float = (top + bottom) * 0.5
	return PackedVector2Array([
		Vector2(left + cut, top),
		Vector2(right - cut, top),
		Vector2(right, middle),
		Vector2(right - cut, bottom),
		Vector2(left + cut, bottom),
		Vector2(left, middle),
	])


func _on_hover_changed(hovered: bool) -> void:
	_hovered = hovered
	queue_redraw()


func _on_button_down() -> void:
	_pressed = true
	queue_redraw()


func _on_button_up() -> void:
	_pressed = false
	queue_redraw()
