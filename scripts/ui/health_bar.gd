class_name HealthBar
extends Control
## Barra de vida reutilizable del HUD (100 puntos por defecto).
## Las salas la actualizan con `set_health(current, maximum)` al recibir
## la señal `health_changed` de Steven.
## También muestra el contador de vidas y se oculta por completo en Modo Fácil.

@onready var _bar: ProgressBar = $Bar
@onready var _value: Label = $Value
@onready var _lives: Label = $Lives

var _game_manager: Node


func _ready() -> void:
	_bar.max_value = 100.0
	_bar.value = 100.0
	_refresh_color(100.0)
	_game_manager = get_node_or_null("/root/GameManager")
	if _game_manager != null:
		if not _game_manager.lives_changed.is_connected(set_lives):
			_game_manager.lives_changed.connect(set_lives)
		_configure_visibility()
		set_lives(int(_game_manager.lives), int(_game_manager.max_lives))


## En Fácil Steven es invulnerable: se ocultan la barra y el contador de vidas.
func _configure_visibility() -> void:
	var easy: bool = _game_manager != null and int(_game_manager.difficulty) == 0
	visible = not easy


## Actualiza la barra y el número. `maximum` suele ser 100.
func set_health(current: int, maximum: int) -> void:
	var maximum_value: float = maxf(float(maximum), 1.0)
	var current_value: float = clampf(float(current), 0.0, maximum_value)
	_bar.max_value = maximum_value
	_bar.value = current_value
	_value.text = "%d" % current
	if is_node_ready():
		_refresh_color(current_value / maximum_value)


## Actualiza el contador "★ Vidas: X".
func set_lives(current: int, _maximum: int) -> void:
	if not is_node_ready():
		return
	_lives.text = "★ Vidas: %d" % maxi(current, 0)


## Cambia el color del relleno según la vida restante.
func _refresh_color(ratio: float) -> void:
	if not is_node_ready():
		return
	var fill: StyleBoxFlat = _bar.get_theme_stylebox(&"fill") as StyleBoxFlat
	if fill == null:
		return
	if ratio > 0.55:
		fill.bg_color = Color(1, 0.32, 0.55, 1)
	elif ratio > 0.25:
		fill.bg_color = Color(1, 0.55, 0.22, 1)
	else:
		fill.bg_color = Color(0.95, 0.18, 0.18, 1)
