extends Control
## Menú principal del juego.
##
## Presenta la identidad visual cristalina de Steven Universe: fondo pastel con
## destellos, título neón rosa, panel de vidrio y selector de dificultad
## hexagonal. La dificultad elegida se guarda en GameManager y la usa la prueba.
## La barra inferior cambia automáticamente entre controles de PC y de Android.

const MENU_MUSIC: AudioStream = preload("res://assets/audio/music/menu.ogg")
## Imagen opcional. Si existe, sustituye al degradado pastel del placeholder.
const BACKGROUND_PATH: String = "res://assets/ui/menu_bg.png"

const DIFFICULTY_NAMES: Array[String] = ["Fácil", "Media", "Difícil"]
const DIFFICULTY_HINTS: Array[String] = [
	"Sin daño ni contador de vidas: ideal para explorar.",
	"3 vidas y checkpoints entre salas.",
	"2 vidas y reinicio desde el inicio del nivel.",
]
const DIFFICULTY_COLORS: Array[Color] = [
	Color(0.73, 1.0, 0.9, 1.0),
	Color(1.0, 0.84, 0.95, 1.0),
	Color(0.9, 0.73, 1.0, 1.0),
]

## Textura de fondo opcional. Se puede asignar desde el Inspector. Si queda
## vacía, se usa `res://assets/ui/menu_bg.png` cuando exista o el degradado
## pastel del placeholder.
@export var background_texture: Texture2D

var _difficulty_values: Array[int] = [
	GameManager.DIFFICULTY_EASY,
	GameManager.DIFFICULTY_MEDIUM,
	GameManager.DIFFICULTY_IMPOSSIBLE,
]
var _difficulty_index: int = 0
var _play_tween: Tween
var _pulse_tween: Tween

@onready var _background: TextureRect = $Background
@onready var _pc_controls: HBoxContainer = $BottomBar/BarBox/PCControls
@onready var _mobile_hint: Label = $BottomBar/BarBox/MobileHint
@onready var _left_button: Button = $SidePanel/PanelBox/Selector/LeftButton
@onready var _right_button: Button = $SidePanel/PanelBox/Selector/RightButton
@onready var _difficulty_button: HexButton = $SidePanel/PanelBox/Selector/DifficultyButton
@onready var _play_button: Button = $SidePanel/PanelBox/PlayButton
@onready var _mode_hint: Label = $SidePanel/PanelBox/ModeHint


func _ready() -> void:
	# El menú se maneja con el ratón: nunca debe quedar capturado.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	GameManager.set_current_room(scene_file_path)
	AudioManager.play_music(MENU_MUSIC)

	_apply_background()
	_setup_controls_for_device()
	_difficulty_index = clampi(
		GameManager.difficulty,
		0,
		_difficulty_values.size() - 1
	)
	_refresh_difficulty(false)

	_left_button.pressed.connect(_cycle_difficulty.bind(-1))
	_right_button.pressed.connect(_cycle_difficulty.bind(1))
	_difficulty_button.pressed.connect(_cycle_difficulty.bind(1))
	_play_button.pressed.connect(_on_play_pressed)
	_play_button.mouse_entered.connect(_on_play_hover.bind(true))
	_play_button.mouse_exited.connect(_on_play_hover.bind(false))
	_play_button.button_down.connect(_on_play_button_down)
	_play_button.button_up.connect(_on_play_button_up)
	_play_button.resized.connect(_update_play_pivot)
	_update_play_pivot.call_deferred()
	_start_background_breathe()

	_play_button.call_deferred("grab_focus")


## Usa la textura exportada o, si no hay, la imagen opcional de assets/ui.
func _apply_background() -> void:
	if background_texture == null and ResourceLoader.exists(BACKGROUND_PATH):
		background_texture = load(BACKGROUND_PATH) as Texture2D
	if background_texture != null:
		_background.texture = background_texture


func _setup_controls_for_device() -> void:
	var mobile: bool = GameManager.is_mobile_device()
	_pc_controls.visible = not mobile
	_mobile_hint.visible = mobile


func _cycle_difficulty(step: int) -> void:
	var total: int = _difficulty_values.size()
	if total <= 0:
		return
	_difficulty_index = wrapi(_difficulty_index + step, 0, total)
	_refresh_difficulty(true)


func _refresh_difficulty(animate: bool) -> void:
	_difficulty_button.label_text = DIFFICULTY_NAMES[_difficulty_index]
	_mode_hint.text = DIFFICULTY_HINTS[_difficulty_index]
	_mode_hint.add_theme_color_override(
		&"font_color",
		DIFFICULTY_COLORS[_difficulty_index]
	)
	GameManager.set_difficulty(_difficulty_values[_difficulty_index])
	if animate:
		_pulse_difficulty_button()


## Pequeño rebote del marco hexagonal al cambiar de dificultad.
func _pulse_difficulty_button() -> void:
	if _pulse_tween != null and _pulse_tween.is_valid():
		_pulse_tween.kill()
	_difficulty_button.pivot_offset = _difficulty_button.size * 0.5
	_pulse_tween = create_tween()
	_pulse_tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_pulse_tween.tween_property(
		_difficulty_button,
		"scale",
		Vector2.ONE * 1.06,
		0.09
	)
	_pulse_tween.tween_property(
		_difficulty_button,
		"scale",
		Vector2.ONE,
		0.13
	)


# --- Botón JUGAR -------------------------------------------------------------

func _on_play_hover(hovering: bool) -> void:
	_set_play_scale(1.05 if hovering else 1.0, 0.12)


func _on_play_button_down() -> void:
	_set_play_scale(0.97, 0.07)


func _on_play_button_up() -> void:
	var target: float = 1.05 if _is_pointer_over(_play_button) else 1.0
	_set_play_scale(target, 0.12)


func _set_play_scale(target: float, duration: float) -> void:
	if _play_tween != null and _play_tween.is_valid():
		_play_tween.kill()
	_update_play_pivot()
	_play_tween = create_tween()
	_play_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_play_tween.tween_property(_play_button, "scale", Vector2.ONE * target, duration)


func _update_play_pivot() -> void:
	_play_button.pivot_offset = _play_button.size * 0.5


func _is_pointer_over(control: Control) -> bool:
	return control.get_global_rect().has_point(control.get_global_mouse_position())


func _on_play_pressed() -> void:
	_set_play_scale(1.05, 0.08)
	GameManager.set_difficulty(_difficulty_values[_difficulty_index])
	GameManager.reset_run()
	GameManager.change_room(GameManager.ROOM_TEMPLE_INTRO)


# --- Ambiente ----------------------------------------------------------------

## Respiración muy lenta del fondo para que la pantalla se sienta viva.
func _start_background_breathe() -> void:
	_background.pivot_offset = _background.size * 0.5
	_background.resized.connect(_on_background_resized)
	_background.scale = Vector2(1.02, 1.02)
	var tween: Tween = create_tween().set_loops()
	tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(
		_background,
		"scale",
		Vector2(1.06, 1.06),
		13.0
	)
	tween.tween_property(
		_background,
		"scale",
		Vector2(1.02, 1.02),
		13.0
	)


func _on_background_resized() -> void:
	_background.pivot_offset = _background.size * 0.5
