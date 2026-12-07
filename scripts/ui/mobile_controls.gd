class_name MobileControls
extends CanvasLayer
## Capa táctil para Android: joystick analógico a la izquierda, arrastre de cámara
## en la mitad derecha, botón grande de salto y botón de pausa.
##
## - Se activa en dispositivos móviles (OS.has_feature("mobile"), Android/iOS) o
##   forzando `force_mobile_ui` desde el Inspector (útil para probar en escritorio).
## - Usa multi-touch por `index`: el dedo del joystick nunca mueve la cámara.
## - En móvil el cursor permanece siempre visible y nunca se captura.
## Todo el HUD se construye por código para que los anclajes se adapten a
## cualquier resolución (16:9, 20:9, tablet...).

@export var force_mobile_ui: bool = false
## Multiplicador extra para el arrastre de cámara táctil.
@export var touch_look_scale: float = 1.0

var _active: bool = false
var _player: Node = null
var _joystick_index: int = -1
var _joystick_origin: Vector2 = Vector2.ZERO
var _move_vector: Vector2 = Vector2.ZERO
var _look_index: int = -1
var _joystick_visual: JoystickVisual
var _jump_button: Button
var _interact_button: Button
var _pause_button: Button


class JoystickVisual extends Control:
	var knob_offset: Vector2 = Vector2.ZERO
	var active: bool = false

	func _draw() -> void:
		var center: Vector2 = size * 0.5
		var radius: float = minf(size.x, size.y) * 0.5
		if radius <= 0.0:
			return
		draw_circle(center, radius, Color(0.08, 0.04, 0.12, 0.38))
		draw_arc(
			center,
			radius * 0.92,
			0.0,
			TAU,
			48,
			Color(1.0, 0.72, 0.9, 0.55),
			3.0,
			true
		)
		var knob_color: Color = Color(1.0, 0.72, 0.9, 0.78 if active else 0.5)
		draw_circle(center + knob_offset, radius * 0.36, knob_color)


func _ready() -> void:
	_active = _should_enable()
	if not _active:
		visible = false
		set_process(false)
		set_process_input(false)
		return
	_player = get_parent()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _player != null and _player.has_method("set_mouse_hint_enabled"):
		_player.call("set_mouse_hint_enabled", false)
	_build_ui()
	get_viewport().size_changed.connect(_layout)
	_layout()


func _process(_delta: float) -> void:
	# En móvil el cursor jamás se captura, aunque otra parte del juego lo intente.
	if _active and Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## true si los controles táctiles están visibles y procesando.
func is_active() -> bool:
	return _active


func _should_enable() -> bool:
	return (
		force_mobile_ui
		or OS.has_feature("mobile")
		or OS.get_name() == "Android"
		or OS.get_name() == "iOS"
	)


# --- Construcción del HUD -----------------------------------------------------

func _build_ui() -> void:
	_joystick_visual = JoystickVisual.new()
	_joystick_visual.name = &"Joystick"
	_joystick_visual.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_joystick_visual)

	_jump_button = _create_round_button("SALTO", Color(0.92, 0.28, 0.52, 0.72))
	_jump_button.name = &"JumpButton"
	_jump_button.button_down.connect(_on_jump_down)
	_jump_button.button_up.connect(_on_jump_up)
	add_child(_jump_button)

	_interact_button = _create_round_button("E", Color(0.82, 0.62, 0.18, 0.72))
	_interact_button.name = &"InteractButton"
	_interact_button.pressed.connect(_on_interact_pressed)
	add_child(_interact_button)

	_pause_button = _create_round_button("II", Color(0.3, 0.2, 0.42, 0.78))
	_pause_button.name = &"PauseButton"
	_pause_button.pressed.connect(_on_pause_pressed)
	add_child(_pause_button)


func _create_round_button(text: String, color: Color) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.add_theme_font_size_override(&"font_size", 22)

	var normal: StyleBoxFlat = StyleBoxFlat.new()
	normal.bg_color = color
	normal.border_width_left = 3
	normal.border_width_top = 3
	normal.border_width_right = 3
	normal.border_width_bottom = 3
	normal.border_color = Color(1.0, 0.86, 0.95, 0.85)
	normal.corner_radius_top_left = 256
	normal.corner_radius_top_right = 256
	normal.corner_radius_bottom_right = 256
	normal.corner_radius_bottom_left = 256

	var hover: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	hover.bg_color = color.lightened(0.14)
	var pressed: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	pressed.bg_color = color.darkened(0.18)

	button.add_theme_stylebox_override(&"normal", normal)
	button.add_theme_stylebox_override(&"hover", hover)
	button.add_theme_stylebox_override(&"pressed", pressed)
	button.add_theme_stylebox_override(&"focus", StyleBoxEmpty.new())
	return button


func _layout() -> void:
	if _joystick_visual == null:
		return
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	var scale: float = clampf(viewport_size.y / 720.0, 0.8, 1.6)
	var margin: float = 24.0 * scale
	var stick: float = 240.0 * scale
	var jump: float = 132.0 * scale
	var interact: float = 96.0 * scale
	var pause: float = 56.0 * scale

	_joystick_visual.anchor_left = 0.0
	_joystick_visual.anchor_top = 1.0
	_joystick_visual.anchor_right = 0.0
	_joystick_visual.anchor_bottom = 1.0
	_joystick_visual.offset_left = margin
	_joystick_visual.offset_top = -margin - stick
	_joystick_visual.offset_right = margin + stick
	_joystick_visual.offset_bottom = -margin
	_joystick_visual.queue_redraw()

	_jump_button.anchor_left = 1.0
	_jump_button.anchor_top = 1.0
	_jump_button.anchor_right = 1.0
	_jump_button.anchor_bottom = 1.0
	_jump_button.offset_left = -margin - jump
	_jump_button.offset_top = -margin - jump
	_jump_button.offset_right = -margin
	_jump_button.offset_bottom = -margin
	_jump_button.add_theme_font_size_override(&"font_size", int(22.0 * scale))

	_interact_button.anchor_left = 1.0
	_interact_button.anchor_top = 1.0
	_interact_button.anchor_right = 1.0
	_interact_button.anchor_bottom = 1.0
	_interact_button.offset_left = -margin - interact
	_interact_button.offset_top = -margin - jump - 16.0 * scale - interact
	_interact_button.offset_right = -margin
	_interact_button.offset_bottom = -margin - jump - 16.0 * scale
	_interact_button.add_theme_font_size_override(&"font_size", int(26.0 * scale))

	# A la izquierda del botón global "?" (arriba a la derecha).
	_pause_button.anchor_left = 1.0
	_pause_button.anchor_top = 0.0
	_pause_button.anchor_right = 1.0
	_pause_button.anchor_bottom = 0.0
	_pause_button.offset_right = -margin - 72.0 * scale
	_pause_button.offset_left = _pause_button.offset_right - pause
	_pause_button.offset_top = margin
	_pause_button.offset_bottom = margin + pause
	_pause_button.add_theme_font_size_override(&"font_size", int(18.0 * scale))


# --- Entrada táctil -----------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not _active:
		return
	if event is InputEventScreenTouch:
		var touch: InputEventScreenTouch = event as InputEventScreenTouch
		if touch.pressed:
			if _joystick_index == -1 and _is_in_joystick_zone(touch.position):
				_joystick_index = touch.index
				_joystick_origin = _joystick_center()
				_update_joystick(touch.position)
			elif _look_index == -1 and _is_in_look_zone(touch.position):
				_look_index = touch.index
		else:
			if touch.index == _joystick_index:
				_release_joystick()
			if touch.index == _look_index:
				_look_index = -1
	elif event is InputEventScreenDrag:
		var drag: InputEventScreenDrag = event as InputEventScreenDrag
		if drag.index == _joystick_index:
			_update_joystick(drag.position)
		elif drag.index == _look_index and _player != null and _player.has_method("add_look_input"):
			_player.call("add_look_input", drag.screen_relative * touch_look_scale)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_release_joystick()
		_look_index = -1


func _is_in_joystick_zone(position: Vector2) -> bool:
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	return position.x < viewport_size.x * 0.5 and position.y > viewport_size.y * 0.35


## Mitad derecha, fuera de los botones: solo ese dedo gira la cámara.
func _is_in_look_zone(position: Vector2) -> bool:
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	if position.x < viewport_size.x * 0.5 or position.y < viewport_size.y * 0.1:
		return false
	var buttons: Array[Button] = [_jump_button, _interact_button, _pause_button]
	for button: Button in buttons:
		if button != null and button.get_global_rect().has_point(position):
			return false
	return true


func _joystick_center() -> Vector2:
	return _joystick_visual.global_position + _joystick_visual.size * 0.5


func _update_joystick(position: Vector2) -> void:
	var radius: float = maxf(_joystick_visual.size.x * 0.5, 1.0)
	var offset: Vector2 = (position - _joystick_origin).limit_length(radius)
	_joystick_visual.knob_offset = offset
	_joystick_visual.active = true
	_joystick_visual.queue_redraw()
	_move_vector = offset / radius
	if _player != null and _player.has_method("set_virtual_move_input"):
		_player.call("set_virtual_move_input", _move_vector)


func _release_joystick() -> void:
	if _joystick_index == -1 and _move_vector == Vector2.ZERO:
		return
	_joystick_index = -1
	_move_vector = Vector2.ZERO
	_joystick_visual.knob_offset = Vector2.ZERO
	_joystick_visual.active = false
	_joystick_visual.queue_redraw()
	if _player != null and _player.has_method("set_virtual_move_input"):
		_player.call("set_virtual_move_input", Vector2.ZERO)


# --- Botones ------------------------------------------------------------------

func _on_jump_down() -> void:
	if _player != null and _player.has_method("press_jump"):
		_player.call("press_jump")


func _on_jump_up() -> void:
	if _player != null and _player.has_method("release_jump"):
		_player.call("release_jump")


## Envía la acción "interact" (puertas, avisos, pistas) como si se pulsara E.
func _on_interact_pressed() -> void:
	var press: InputEventAction = InputEventAction.new()
	press.action = &"interact"
	press.pressed = true
	Input.parse_input_event(press)
	await get_tree().process_frame
	var release: InputEventAction = InputEventAction.new()
	release.action = &"interact"
	release.pressed = false
	Input.parse_input_event(release)


func _on_pause_pressed() -> void:
	var settings: Node = get_node_or_null(^"/root/SettingsMenu")
	if settings != null and settings.has_method("open_menu"):
		settings.call("open_menu")
