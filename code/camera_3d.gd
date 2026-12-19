
extends Camera3D

@export var follow_speed := 4.0
@export var look_speed := 5.0
@export var camera_distance := 7.0
@export var camera_height := 2.0
@export var look_height := 0.5

@onready var fish: Node3D = get_parent().get_parent()


func _ready():
	top_level = true


func _physics_process(delta):

	var fish_position = fish.global_position

	# Get a stable position behind the fish
	var behind = fish.global_basis.z.normalized()

	var target_position = fish_position
	target_position += behind * camera_distance
	target_position += Vector3.UP * camera_height

	# Smooth camera movement
	global_position = global_position.lerp(
		target_position,
		1.0 - exp(-follow_speed * delta)
	)

	# Smooth camera rotation
	var look_target = fish_position + Vector3.UP * look_height

	var target_transform = global_transform.looking_at(
		look_target,
		Vector3.UP
	)

	global_transform = global_transform.interpolate_with(
		target_transform,
		1.0 - exp(-look_speed * delta)
	)
