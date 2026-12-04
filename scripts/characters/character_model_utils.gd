class_name CharacterModelUtils
extends RefCounted
## Utilidades compartidas para cargar modelos glb/gltf y resolver sus animaciones.
## La comparación de nombres de animación no distingue mayúsculas/minúsculas.

const DEFAULT_BLEND: float = 0.15


## Devuelve una instancia Node3D del modelo, o null si no existe / no se puede cargar.
static func instantiate_model(path: String) -> Node3D:
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	var packed: PackedScene = ResourceLoader.load(
		path, "PackedScene", ResourceLoader.CACHE_MODE_REUSE
	) as PackedScene
	if packed == null:
		push_warning("No se pudo cargar el modelo 3D: %s" % path)
		return null
	var instance: Node = packed.instantiate()
	var model: Node3D = instance as Node3D
	if model == null:
		push_warning("El recurso no es un Node3D: %s" % path)
		return null
	return model


## Busca recursivamente el AnimationPlayer del modelo (puede estar anidado).
static func find_animation_player(root: Node) -> AnimationPlayer:
	if root == null:
		return null
	if root is AnimationPlayer:
		return root as AnimationPlayer
	for child: Node in root.get_children():
		var found: AnimationPlayer = find_animation_player(child)
		if found != null:
			return found
	return null


## Devuelve el nombre real de la primera animación cuyo nombre (en minúsculas)
## coincide con alguno de los alias. StringName vacío si no hay coincidencia.
static func resolve_animation(player: AnimationPlayer, aliases: Array[String]) -> StringName:
	if player == null:
		return &""
	var by_lowercase: Dictionary = {}
	for anim_name: String in player.get_animation_list():
		by_lowercase[anim_name.to_lower()] = anim_name
	for alias: String in aliases:
		var key: String = alias.to_lower()
		if by_lowercase.has(key):
			return StringName(by_lowercase[key])
	return &""


## Transición suave estándar (0.15 s por defecto).
static func play_blended(
	player: AnimationPlayer, animation: StringName, blend: float = DEFAULT_BLEND
) -> void:
	if player == null or animation == &"" or not player.has_animation(animation):
		return
	player.play(animation, blend)


## Como play_blended, pero garantizando que la animación se repita en bucle.
static func play_looping(
	player: AnimationPlayer, animation: StringName, blend: float = DEFAULT_BLEND
) -> void:
	if player == null or animation == &"" or not player.has_animation(animation):
		return
	var anim: Animation = player.get_animation(animation)
	if anim != null:
		anim.loop_mode = Animation.LOOP_LINEAR
	player.play(animation, blend)
