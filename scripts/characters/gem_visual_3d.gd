@tool
class_name GemVisual3D
extends Node3D
## Visual de una Gema: carga su .glb si existe y mantiene el prototipo como respaldo.
## Estructura esperada: VisualRoot -> ModelPivot (modelo cargado) + Fallback (mallas prototipo).

const MODEL_PIVOT_PATH: NodePath = ^"ModelPivot"
const FALLBACK_PATH: NodePath = ^"Fallback"
const GENERATED_MODEL_NAME: StringName = &"LoadedModel"

@export_file("*.glb", "*.gltf") var model_path: String = "": set = set_model_path
@export var model_scale: Vector3 = Vector3.ONE: set = set_model_scale
@export_range(-180.0, 180.0, 1.0) var model_rotation_y_degrees: float = 0.0: set = set_model_rotation_y

var _model_instance: Node3D
var _animation_player: AnimationPlayer


func _ready() -> void:
	_apply_transform()
	_reload_model()


func set_model_path(value: String) -> void:
	model_path = value
	if is_inside_tree():
		_reload_model()


func set_model_scale(value: Vector3) -> void:
	model_scale = value
	_apply_transform()


func set_model_rotation_y(value: float) -> void:
	model_rotation_y_degrees = value
	_apply_transform()


func _apply_transform() -> void:
	var pivot: Node3D = get_node_or_null(MODEL_PIVOT_PATH) as Node3D
	if pivot == null:
		return
	pivot.scale = model_scale
	pivot.rotation = Vector3(0.0, deg_to_rad(model_rotation_y_degrees), 0.0)


func _reload_model() -> void:
	var pivot: Node3D = get_node_or_null(MODEL_PIVOT_PATH) as Node3D
	if pivot == null:
		return
	var previous: Node = pivot.get_node_or_null(NodePath(GENERATED_MODEL_NAME))
	if previous != null:
		previous.queue_free()
	_model_instance = null
	_animation_player = null

	var fallback: Node3D = get_node_or_null(FALLBACK_PATH) as Node3D
	var loaded: Node3D = CharacterModelUtils.instantiate_model(model_path)
	if loaded == null:
		if fallback != null:
			fallback.visible = true
		return

	loaded.name = GENERATED_MODEL_NAME
	pivot.add_child(loaded)
	_model_instance = loaded
	if fallback != null:
		fallback.visible = false

	_animation_player = CharacterModelUtils.find_animation_player(loaded)
	if _animation_player == null:
		return
	var idle_aliases: Array[String] = ["Idle", "Idlestand", "Stand", "idle"]
	var idle: StringName = CharacterModelUtils.resolve_animation(_animation_player, idle_aliases)
	if idle == &"":
		var animations: PackedStringArray = _animation_player.get_animation_list()
		if not animations.is_empty():
			idle = StringName(animations[0])
	CharacterModelUtils.play_looping(_animation_player, idle, CharacterModelUtils.DEFAULT_BLEND)
