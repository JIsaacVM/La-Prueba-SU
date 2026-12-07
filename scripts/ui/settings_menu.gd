extends CanvasLayer
## Menú de configuración global (ESC o Start de mando).
## Se registra como autoload "SettingsMenu" para que funcione en cualquier sala.
## Pausa el juego, suelta el ratón y guarda los ajustes en user://.
## Ajustes: sensibilidad, invertir Y y volumen. La cámara es siempre en primera persona.

const CONFIG_PATH: String = "user://la_prueba_su_settings.cfg"
const CONFIG_SECTION: String = "settings"
const MIN_SENSITIVITY: float = 0.0005
const MAX_SENSITIVITY: float = 0.0060

var _settings: Dictionary = {
	"mouse_sensitivity": 0.0025,
	"invert_y": false,
	"volume": 1.0,
}
var _config: ConfigFile = ConfigFile.new()
var _open: bool = false
var _restore_mouse_on_close: bool = false

@onready var _root: Control = $Root
@onready var _invert_y_check: CheckButton = $Root/Panel/VBox/InvertY
@onready var _sensitivity_slider: HSlider = $Root/Panel/VBox/Sensitivity
@onready var _sensitivity_value: Label = $Root/Panel/VBox/SensitivityValue
@onready var _volume_slider: HSlider = $Root/Panel/VBox/Volume
@onready var _volume_value: Label = $Root/Panel/VBox/VolumeValue
@onready var _hint: Label = $Root/Panel/VBox/Hint
@onready var _close_button: Button = $Root/Panel/VBox/CloseButton
@onready var _restart_button: Button = $Root/Panel/VBox/RestartButton
@onready var _menu_button: Button = $Root/Panel/VBox/MenuButton


func _ready() -> void:
	# Sigue recibiendo ESC aunque el árbol esté pausado.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_settings()
	_sync_controls()
	_connect_controls()
	_apply_all()
	_root.visible = false
	if _is_touch_device():
		# En móvil no hay ratón: ocultamos sensibilidad/invertir y cambiamos la pista.
		_invert_y_check.visible = false
		_sensitivity_slider.visible = false
		_sensitivity_value.visible = false
		_hint.text = "Toca 'Reanudar' para continuar."


func _input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"pause"):
		return
	# Durante una carga de sala la pausa quedaría oculta bajo la Pantalla de Carga.
	if GameManager.is_changing_room():
		return
	if _open:
		close_menu()
	else:
		open_menu()
	get_viewport().set_input_as_handled()


# --- API pública -------------------------------------------------------------

## Aplica los ajustes guardados a un jugador que acaba de entrar en la escena.
func apply_to_player(player: Node) -> void:
	if player == null or not player.has_method("apply_settings"):
		return
	# La cámara siempre es en primera persona; el primer argumento se conserva por API.
	player.call(
		"apply_settings",
		true,
		float(_settings["mouse_sensitivity"]),
		bool(_settings["invert_y"])
	)


func open_menu() -> void:
	if _open or GameManager.is_changing_room():
		return
	_open = true
	_restore_mouse_on_close = _is_mouse_captured()
	# Usar la API del jugador marca la liberación como intencionada: así ningún
	# clic del menú puede volver a capturar el ratón mientras está abierto.
	for player: Node in get_tree().get_nodes_in_group(&"player"):
		if player.has_method("release_mouse"):
			player.call("release_mouse")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_root.visible = true
	get_tree().paused = true
	if _is_touch_device():
		_close_button.call_deferred("grab_focus")
	else:
		_sensitivity_slider.call_deferred("grab_focus")


func close_menu() -> void:
	if not _open:
		return
	_open = false
	_root.visible = false
	get_tree().paused = false
	if _restore_mouse_on_close:
		_capture_mouse()
	_restore_mouse_on_close = false


## true mientras el menú está visible (el árbol suele estar pausado).
func is_open() -> bool:
	return _open


# --- Ajustes -----------------------------------------------------------------

func _load_settings() -> void:
	if _config.load(CONFIG_PATH) != OK:
		return
	_settings["mouse_sensitivity"] = clampf(
		float(_config.get_value(CONFIG_SECTION, "mouse_sensitivity", _settings["mouse_sensitivity"])),
		MIN_SENSITIVITY,
		MAX_SENSITIVITY
	)
	_settings["invert_y"] = bool(
		_config.get_value(CONFIG_SECTION, "invert_y", _settings["invert_y"])
	)
	_settings["volume"] = clampf(
		float(_config.get_value(CONFIG_SECTION, "volume", _settings["volume"])), 0.0, 1.0
	)


func _save_settings() -> void:
	for key: Variant in _settings.keys():
		_config.set_value(CONFIG_SECTION, str(key), _settings[key])
	var err: Error = _config.save(CONFIG_PATH)
	if err != OK:
		push_warning("No se pudo guardar la configuración: %s" % error_string(err))


func _connect_controls() -> void:
	_invert_y_check.toggled.connect(_on_invert_y_toggled)
	_sensitivity_slider.value_changed.connect(_on_sensitivity_changed)
	_volume_slider.value_changed.connect(_on_volume_changed)
	_close_button.pressed.connect(close_menu)
	_restart_button.pressed.connect(_on_restart_pressed)
	_menu_button.pressed.connect(_on_menu_pressed)


## Salir de la partida sin dejar el árbol en pausa ni el estado de la prueba vivo.
func _on_menu_pressed() -> void:
	_open = false
	_root.visible = false
	_restore_mouse_on_close = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	GameManager.reset_run()
	get_tree().change_scene_to_file(GameManager.MAIN_MENU_SCENE)


## Reintentar la sala actual desde el último checkpoint sin volver al menú.
func _on_restart_pressed() -> void:
	_open = false
	_root.visible = false
	_restore_mouse_on_close = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	GameManager.reload_current_room()


func _sync_controls() -> void:
	_invert_y_check.set_pressed_no_signal(bool(_settings["invert_y"]))
	_sensitivity_slider.set_value_no_signal(float(_settings["mouse_sensitivity"]))
	_volume_slider.set_value_no_signal(float(_settings["volume"]))
	_refresh_labels()


func _refresh_labels() -> void:
	_sensitivity_value.text = "Sensibilidad: %.4f" % float(_settings["mouse_sensitivity"])
	_volume_value.text = "Volumen: %d %%" % int(round(float(_settings["volume"]) * 100.0))


func _on_invert_y_toggled(pressed: bool) -> void:
	_settings["invert_y"] = pressed
	_apply_all()
	_save_settings()


func _on_sensitivity_changed(value: float) -> void:
	_settings["mouse_sensitivity"] = clampf(value, MIN_SENSITIVITY, MAX_SENSITIVITY)
	_refresh_labels()
	_apply_all()
	_save_settings()


func _on_volume_changed(value: float) -> void:
	_settings["volume"] = clampf(value, 0.0, 1.0)
	_refresh_labels()
	_apply_all()
	_save_settings()


func _apply_all() -> void:
	var players: Array[Node] = get_tree().get_nodes_in_group(&"player")
	for player: Node in players:
		apply_to_player(player)
	_apply_volume()


func _apply_volume() -> void:
	var amount: float = clampf(float(_settings["volume"]), 0.0, 1.0)
	AudioServer.set_bus_mute(0, amount <= 0.0)
	AudioServer.set_bus_volume_db(0, -80.0 if amount <= 0.0 else linear_to_db(amount))


# --- Ratón -------------------------------------------------------------------

func _first_player() -> Node:
	var players: Array[Node] = get_tree().get_nodes_in_group(&"player")
	return players[0] if not players.is_empty() else null


func _is_mouse_captured() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


func _is_touch_device() -> bool:
	return OS.has_feature("mobile") or OS.get_name() == "Android" or OS.get_name() == "iOS"


func _capture_mouse() -> void:
	# En Android el cursor debe seguir visible y nunca capturarse.
	if _is_touch_device():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	var player: Node = _first_player()
	if player != null and player.has_method("request_mouse_capture"):
		player.call("request_mouse_capture")
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
