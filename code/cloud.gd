extends Node3D

@export var cloud_shader: Shader
@export var cloud_count := 30
@export var area := 600.0
@export var height := 150.0
@export var wind := Vector3(4.0, 0.0, 1.0)

var clouds: Array[Node3D] = []

func _ready():
	var mat := ShaderMaterial.new()
	mat.shader = cloud_shader

	var rng := RandomNumberGenerator.new()
	rng.randomize()

	for i in cloud_count:
		var cloud := Node3D.new()
		add_child(cloud)
		cloud.position = Vector3(
			rng.randf_range(-area, area),
			height + rng.randf_range(-20.0, 20.0),
			rng.randf_range(-area, area))

		for j in rng.randi_range(5, 9):
			var r := rng.randf_range(12.0, 25.0)
			var sphere := SphereMesh.new()
			sphere.radius = r
			sphere.height = r * 1.6
			sphere.radial_segments = 32
			sphere.rings = 16

			var puff := MeshInstance3D.new()
			puff.mesh = sphere
			puff.material_override = mat
			puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			puff.position = Vector3(
				rng.randf_range(-30.0, 30.0),
				rng.randf_range(-4.0, 8.0),
				rng.randf_range(-15.0, 15.0))
			cloud.add_child(puff)

		clouds.append(cloud)

func _process(delta):
	for c in clouds:
		c.position += wind * delta
		if c.position.x > area:
			c.position.x = -area
		if c.position.z > area:
			c.position.z = -area
