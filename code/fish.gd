
extends Node3D

@export_group("Movement")
@export var swim_speed: float = 4.0
@export var fast_speed: float = 7.0
@export var turn_speed: float = 2.5
@export var vertical_speed: float = 3.0

@export_group("Jump")
@export var jump_height: float = 3.0
@export var jump_duration: float = 1.2

var is_jumping: bool = false
var jump_progress: float = 0.0
var jump_start_y: float = 0.0


func _process(delta: float) -> void:

	handle_movement(delta)

	if is_jumping:
		handle_jump(delta)


func handle_movement(delta: float) -> void:

	if is_jumping:
		return

	# LEFT AND RIGHT TURNING
	var turn_input: float = 0.0

	if Input.is_key_pressed(KEY_A):
		turn_input += 1.0

	if Input.is_key_pressed(KEY_D):
		turn_input -= 1.0

	rotation.y += turn_input * turn_speed * delta

	# FORWARD AND BACKWARD
	var movement_input: float = 0.0

	if Input.is_key_pressed(KEY_W):
		movement_input += 1.0

	if Input.is_key_pressed(KEY_S):
		movement_input -= 1.0

	# SPEED BOOST
	var current_speed: float = swim_speed

	if Input.is_key_pressed(KEY_SHIFT):
		current_speed = fast_speed

	# MOVE FISH
	var forward: Vector3 = -global_transform.basis.z

	global_position += (
		forward * movement_input * current_speed * delta
	)

	# SWIM UP
	if Input.is_key_pressed(KEY_E):
		global_position.y += vertical_speed * delta

	# SWIM DOWN
	if Input.is_key_pressed(KEY_Q):
		global_position.y -= vertical_speed * delta

	# JUMP
	if Input.is_action_just_pressed("ui_accept"):
		start_jump()


func start_jump() -> void:

	is_jumping = true
	jump_progress = 0.0

	jump_start_y = global_position.y


func handle_jump(delta: float) -> void:

	jump_progress += delta

	var t: float = clamp(
		jump_progress / jump_duration,
		0.0,
		1.0
	)

	# JUMP ARC
	var height: float = sin(t * PI) * jump_height

	global_position.y = jump_start_y + height

	# FINISH JUMP
	if t >= 1.0:

		is_jumping = false

		global_position.y = jump_start_y
