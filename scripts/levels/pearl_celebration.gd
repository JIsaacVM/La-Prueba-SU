class_name PearlCelebration
extends Node3D
## Globos amarillos con estrella y serpentinas que aparecen al abrirse la puerta.
## Se mantienen muy por encima del jugador para no estorbar la salida.
## Arte final: sustituir las esferas/prismas por modelos 3D de globos con estrella
## y cambiar las líneas por serpentinas con textura/física.

@export var balloon_count: int = 7
@export var balloon_color: Color = Color(1.0, 0.86, 0.18)
@export var star_color: Color = Color(1.0, 0.97, 0.65)
@export var streamer_color: Color = Color(0.3, 0.85, 1.0)

var _spawned: bool = false

@onready var _balloons: Node3D = $Balloons


func _ready() -> void:
	# Los globos se crean solo al abrirse la puerta; antes no hay nada que mostrar.
	pass


## Crea los globos una sola vez y los muestra con una aparición escalonada.
func reveal() -> void:
	if not _spawned:
		_build()
	_spawned = true
	var index: int = 0
	for child: Node in _balloons.get_children():
		var node: Node3D = child as Node3D
		if node == null:
			continue
		node.scale = Vector3.ZERO
		var tween: Tween = create_tween()
		tween.tween_interval(index * 0.07)
		tween.tween_property(node, "scale", Vector3.ONE, 0.45) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		index += 1


func _build() -> void:
	for child: Node in _balloons.get_children():
		child.queue_free()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261122
	for i: int in balloon_count:
		var root: Node3D = Node3D.new()
		root.name = "Balloon%d" % (i + 1)
		var angle: float = TAU * float(i) / float(maxi(1, balloon_count))
		var radius: float = 1.1 + rng.randf() * 0.8
		root.position = Vector3(cos(angle) * radius, 3.0 + rng.randf() * 1.2, sin(angle) * radius * 0.5)
		_balloons.add_child(root)

		var sphere: MeshInstance3D = MeshInstance3D.new()
		sphere.name = "Body"
		var mesh: SphereMesh = SphereMesh.new()
		mesh.radius = 0.32
		mesh.height = 0.46
		var material: StandardMaterial3D = StandardMaterial3D.new()
		material.albedo_color = balloon_color
		material.metallic = 0.05
		material.roughness = 0.35
		mesh.material = material
		sphere.mesh = mesh
		root.add_child(sphere)

		var star: MeshInstance3D = MeshInstance3D.new()
		star.name = "Star"
		var prism: PrismMesh = PrismMesh.new()
		prism.size = Vector3(0.17, 0.05, 0.17)
		var star_material: StandardMaterial3D = StandardMaterial3D.new()
		star_material.albedo_color = star_color
		star_material.emission = star_color
		star_material.emission_energy_multiplier = 0.6
		prism.material = star_material
		star.mesh = prism
		star.position = Vector3(0.0, 0.02, -0.22)
		star.rotation_degrees = Vector3(90, 0, 45)
		root.add_child(star)

		var streamer: MeshInstance3D = MeshInstance3D.new()
		streamer.name = "Streamer"
		var cylinder: CylinderMesh = CylinderMesh.new()
		cylinder.top_radius = 0.012
		cylinder.bottom_radius = 0.012
		cylinder.height = 0.85
		var streamer_material: StandardMaterial3D = StandardMaterial3D.new()
		streamer_material.albedo_color = streamer_color
		streamer_material.emission = streamer_color
		streamer_material.emission_energy_multiplier = 0.35
		cylinder.material = streamer_material
		streamer.mesh = cylinder
		streamer.position = Vector3(0, -0.65, 0)
		streamer.rotation_degrees = Vector3(rng.randf_range(-14.0, 14.0), 0, rng.randf_range(-14.0, 14.0))
		root.add_child(streamer)
