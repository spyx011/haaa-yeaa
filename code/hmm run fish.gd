
class_name FishTerrainSwimmer
extends Node3D

signal state_changed(new_state: String)
signal splashed(world_position: Vector3, strength: float, entering_water: bool)
signal jumped(from_water: bool)
signal landed(impact_speed: float)
signal stamina_changed(current: float, maximum: float)

enum State { SWIM, AIR, LAND }

const INPUT_MAP := {
	"fish_forward": [KEY_W, KEY_UP],
	"fish_back": [KEY_S, KEY_DOWN],
	"fish_left": [KEY_A, KEY_LEFT],
	"fish_right": [KEY_D, KEY_RIGHT],
	"fish_jump": [KEY_SPACE],
	"fish_down": [KEY_C, KEY_CTRL],
	"fish_dash": [KEY_SHIFT],
}

@export_group("World")
@export var water_node: Node3D
@export var water_level := 0.0
@export var terrain: Node
@export var model_yaw_offset := 0.0
@export var body_radius := 0.3
@export var max_step := 0.7
@export var shallow_depth := 0.15
@export var fallback_ground_y := 0.0

@export_group("Swimming")
@export var swim_speed := 6.0
@export var acceleration := 9.0
@export var drag := 4.0
@export var vertical_speed := 4.0
@export var turn_speed := 10.0
@export_range(0.0, 1.0, 0.05) var fish_above_water_fraction := 0.6
@export var dash_speed := 18.0
@export var dash_duration := 0.3
@export var dash_cooldown := 0.8
@export var dash_cost := 30.0
@export var max_stamina := 100.0
@export var stamina_regen_water := 25.0
@export var stamina_regen_land := 8.0

@export_group("Jumping")
@export var jump_height := 2.2
@export var jump_apex_time := 0.45
@export var fall_gravity_multiplier := 1.5
@export var apex_hang_multiplier := 0.6
@export var apex_threshold := 1.5
@export var jump_cut := 0.5
@export var coyote_time := 0.12
@export var jump_buffer_time := 0.12
@export var extra_air_jumps := 1
@export var air_jump_height := 1.4
@export var breach_height := 3.2
@export var breach_forward_boost := 1.5
@export var breach_speed := 3.0
@export var breach_spin := true

@export_group("Land")
@export var hop_speed := 4.0
@export var hop_height := 0.7
@export var hop_interval := 0.3
@export var jump_forward_speed := 5.0
@export var lunge_speed := 11.0
@export var lunge_height := 0.9
@export var land_friction := 14.0
@export var air_control := 4.0
@export var snap_distance := 0.35

@export_group("Camera")
@export var camera_distance := 4.5
@export var camera_height := 0.4
@export var mouse_sensitivity := 0.003
@export var base_fov := 75.0
@export var dash_fov := 92.0
@export var camera_near := 0.25
@export var camera_stays_above_water := false
@export var camera_water_clearance := 3.0
@export var camera_ground_clearance := 0.6
@export var underwater_overlay: CanvasItem

var state: State = State.AIR
var velocity := Vector3.ZERO
var stamina := 100.0
var yaw := 0.0
var pitch := -0.2

var heading := Quaternion.IDENTITY
var roll := 0.0
var base_scale := Vector3.ONE
var land_side := 1.0
var wag_time := 0.0

var dash_timer := 0.0
var dash_cd := 0.0
var dash_dir := Vector3.ZERO
var hop_timer := 0.0

var _gravity := 20.0
var _buffer := 0.0
var _coyote := 0.0
var _air_jumps_left := 0
var _jump_cuttable := false
var _air_time := 0.0
var _spin_active := false
var _spin := 0.0
var _stretch := 0.0
var _stretch_vel := 0.0
var _grounded := false
var _impact := 0.0
var _last_ground := 0.0
var _slow_timer := 0.0
var _stamina_timer := 0.0

var water_bounds := AABB()
var has_bounds := false
var terrain_node: Node = null
var terrain_data: Object = null

var camera: Camera3D
var _cam_focus := Vector3.ZERO
var _cam_pos := Vector3.ZERO
var tail: Node3D
var fin_l: Node3D
var fin_r: Node3D


func _ready() -> void:
	_setup_inputs()
	stamina = max_stamina
	_gravity = 2.0 * jump_height / (jump_apex_time * jump_apex_time)
	_last_ground = fallback_ground_y
	base_scale = global_transform.basis.get_scale()

	tail = find_child("BackFin", true, false) as Node3D
	fin_l = find_child("Fin_l", true, false) as Node3D
	fin_r = find_child("Fin_r", true, false) as Node3D

	heading = Quaternion(global_transform.basis.orthonormalized() * Basis(Vector3.UP, -deg_to_rad(model_yaw_offset)))

	_refresh_terrain()
	_update_water_bounds()
	_build_camera()

	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	var p := global_position

	if has_bounds and not _water_xz_contains(p):
		var c := water_bounds.get_center()
		p = Vector3(c.x, _surface_y() - 1.0, c.z)

	p.y = maxf(p.y, _ground(p) + body_radius)
	global_position = p
	state = State.SWIM if _in_water_at(p) else State.AIR


func _setup_inputs() -> void:
	for action in INPUT_MAP:
		if InputMap.has_action(action):
			continue

		InputMap.add_action(action)

		for key in INPUT_MAP[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key as Key
			InputMap.action_add_event(action, ev)


func _build_camera() -> void:
	camera = Camera3D.new()
	camera.top_level = true
	camera.fov = base_fov
	camera.near = camera_near
	add_child(camera)

	_cam_focus = global_position + Vector3.UP * camera_height
	var rot := Basis.from_euler(Vector3(pitch, yaw, 0.0))
	_cam_pos = _cam_focus + rot.z * camera_distance

	camera.global_position = _cam_pos
	camera.look_at(_cam_focus, Vector3.UP)
	camera.make_current()

	_link_terrain_camera()


func _refresh_terrain() -> void:
	if terrain_node == null:
		terrain_node = terrain

		if terrain_node == null:
			var found := get_tree().root.find_children("*", "Terrain3D", true, false)

			if found.size() > 0:
				terrain_node = found[0]

	if terrain_node != null and terrain_data == null:
		var d = terrain_node.get("data")

		if d == null:
			d = terrain_node.get("storage")

		terrain_data = d

	if terrain_node == null:
		push_warning("FishTerrainSwimmer: no Terrain3D found, using flat ground.")


func _link_terrain_camera() -> void:
	if terrain_node != null and terrain_node.has_method("set_camera") and camera != null:
		terrain_node.call("set_camera", camera)


func _ground(p: Vector3) -> float:
	if terrain_data == null:
		return fallback_ground_y

	var h: float = terrain_data.get_height(p)

	if is_nan(h):
		return _last_ground

	_last_ground = h
	return h


func _update_water_bounds() -> void:
	has_bounds = false

	if water_node == null:
		return

	var nodes: Array = water_node.find_children("*", "VisualInstance3D", true, false)

	if water_node is VisualInstance3D:
		nodes.append(water_node)

	var first := true

	for n in nodes:
		var vi := n as VisualInstance3D

		if vi == self or is_ancestor_of(vi) or vi.is_ancestor_of(self):
			continue

		var box: AABB = vi.global_transform * vi.get_aabb()

		if first:
			water_bounds = box
			first = false
		else:
			water_bounds = water_bounds.merge(box)

	has_bounds = not first


func _surface_y() -> float:
	return water_bounds.end.y if has_bounds else water_level


func _water_xz_contains(p: Vector3) -> bool:
	if not has_bounds:
		return true

	return (
		p.x >= water_bounds.position.x
		and p.x <= water_bounds.end.x
		and p.z >= water_bounds.position.z
		and p.z <= water_bounds.end.z
	)


func _in_water_at(p: Vector3) -> bool:
	var s := _surface_y()

	return (
		_water_xz_contains(p)
		and _ground(p) < s - shallow_depth
		and p.y < s + body_radius * 0.5
	)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= event.relative.x * mouse_sensitivity
		pitch = clampf(pitch - event.relative.y * mouse_sensitivity, -1.3, 1.3)

	elif event.is_action_pressed("ui_cancel"):
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _flat_wish() -> Vector3:
	var input := Input.get_vector("fish_left", "fish_right", "fish_forward", "fish_back")
	return Basis(Vector3.UP, yaw) * Vector3(input.x, 0.0, input.y)


func _facing() -> Vector3:
	var f := -Basis(heading).z
	f.y = 0.0
	return f.normalized() if f.length() > 0.01 else Vector3.FORWARD


func _physics_process(delta: float) -> void:
	_slow_timer -= delta

	if _slow_timer <= 0.0:
		_slow_timer = 0.5
		_update_water_bounds()
		_refresh_terrain()
		_link_terrain_camera()

	if Input.is_action_just_pressed("fish_jump"):
		_buffer = jump_buffer_time
	else:
		_buffer = maxf(_buffer - delta, 0.0)

	dash_timer = maxf(dash_timer - delta, 0.0)
	dash_cd = maxf(dash_cd - delta, 0.0)
	hop_timer = maxf(hop_timer - delta, 0.0)

	match state:
		State.SWIM:
			_process_swim(delta)
		State.AIR:
			_process_air(delta)
		State.LAND:
			_process_land(delta)

	var regen := stamina_regen_water if state == State.SWIM else stamina_regen_land
	stamina = minf(stamina + regen * delta, max_stamina)

	_stamina_timer -= delta

	if _stamina_timer <= 0.0:
		_stamina_timer = 0.05
		stamina_changed.emit(stamina, max_stamina)

	_update_visual(delta)
	_update_camera(delta)


func _set_state(new_state: State) -> void:
	if new_state == state:
		return

	state = new_state
	state_changed.emit(State.keys()[new_state])


func get_state_name() -> String:
	return State.keys()[state]


func _move_with_terrain(delta: float) -> void:
	var vy0 := velocity.y
	var p := global_position
	var mv := velocity * delta

	var nx := Vector3(p.x + mv.x, p.y, p.z)

	if _ground(nx) + body_radius - p.y <= max_step:
		p.x = nx.x
	else:
		velocity.x = 0.0

	var nz := Vector3(p.x, p.y, p.z + mv.z)

	if _ground(nz) + body_radius - p.y <= max_step:
		p.z = nz.z
	else:
		velocity.z = 0.0

	p.y += mv.y

	var gh := _ground(p) + body_radius

	_grounded = false
	_impact = 0.0

	if p.y <= gh:
		p.y = gh
		_grounded = true
		_impact = maxf(-vy0, 0.0)

		if velocity.y < 0.0:
			velocity.y = 0.0

	elif state == State.LAND and velocity.y <= 0.0 and p.y - gh <= snap_distance:
		p.y = gh
		_grounded = true

	global_position = p


func _process_swim(delta: float) -> void:
	var input := Input.get_vector("fish_left", "fish_right", "fish_forward", "fish_back")
	var vert := Input.get_action_strength("fish_jump") - Input.get_action_strength("fish_down")

	var cb := camera.global_transform.basis
	var wish := cb.x * input.x + cb.z * input.y

	var target := wish * swim_speed + Vector3.UP * vert * vertical_speed

	if target.length() > swim_speed * 1.2:
		target = target.normalized() * swim_speed * 1.2

	if Input.is_action_just_pressed("fish_dash") and dash_timer <= 0.0 and dash_cd <= 0.0 and stamina >= dash_cost:
		stamina -= dash_cost
		dash_timer = dash_duration
		dash_cd = dash_cooldown
		dash_dir = wish.normalized() if wish.length() > 0.1 else -Basis(heading).z
		_splash(global_position, 3.0, false)

	if dash_timer > 0.0:
		velocity = dash_dir * dash_speed
	elif target.length() > 0.01:
		velocity = velocity.move_toward(target, acceleration * delta)
	else:
		velocity = velocity.move_toward(Vector3.ZERO, drag * delta)

	var s := _surface_y()

	var float_line := maxf(
		s + body_radius * (2.0 * fish_above_water_fraction - 1.0),
		_ground(global_position) + body_radius
	)

	var diving := Input.is_action_pressed("fish_down")
	var near_surface := global_position.y >= float_line - 0.15

	if near_surface and not diving:
		if _buffer > 0.0 or velocity.y >= breach_speed:
			_breach(s)
			return

		velocity.y = minf(velocity.y, 0.0)

	if not diving and vert <= 0.0 and global_position.y < float_line:
		velocity.y = maxf(
			velocity.y,
			minf((float_line - global_position.y) * 4.0, vertical_speed)
		)

	_move_with_terrain(delta)

	var p := global_position

	var fl := maxf(
		s + body_radius * (2.0 * fish_above_water_fraction - 1.0),
		_ground(p) + body_radius
	)

	if not diving and p.y > fl and velocity.y >= 0.0:
		p.y = fl
		global_position = p

	if not _in_water_at(global_position):
		_set_state(State.AIR)


func _breach(surface: float) -> void:
	_buffer = 0.0
	velocity.y = sqrt(2.0 * _gravity * breach_height)

	var f := _facing()
	velocity.x += f.x * breach_forward_boost
	velocity.z += f.z * breach_forward_boost

	_air_jumps_left = extra_air_jumps
	_jump_cuttable = false
	_air_time = 0.0
	_spin_active = breach_spin

	_stretch = 0.3
	_stretch_vel = 0.0

	_splash(Vector3(global_position.x, surface, global_position.z), velocity.y, false)
	jumped.emit(true)
	_set_state(State.AIR)


func _enter_water() -> void:
	var speed := absf(velocity.y)

	if speed > 1.0:
		_splash(Vector3(global_position.x, _surface_y(), global_position.z), speed, true)
		_stretch = -0.2

	velocity *= 0.55
	_spin_active = false
	_air_jumps_left = extra_air_jumps
	_set_state(State.SWIM)


func _process_air(delta: float) -> void:
	if _in_water_at(global_position) and global_position.y < _surface_y() and velocity.y <= 0.0:
		_enter_water()
		return

	_air_time += delta
	_coyote = maxf(_coyote - delta, 0.0)

	var g := _gravity

	if velocity.y < 0.0:
		g *= fall_gravity_multiplier
	elif absf(velocity.y) < apex_threshold:
		g *= apex_hang_multiplier

	velocity.y -= g * delta

	if _jump_cuttable and velocity.y > 0.0 and not Input.is_action_pressed("fish_jump"):
		velocity.y *= jump_cut
		_jump_cuttable = false

	if _buffer > 0.0:
		if _coyote > 0.0:
			_do_land_jump()
		elif _air_jumps_left > 0:
			_air_jumps_left -= 1
			_buffer = 0.0
			velocity.y = sqrt(2.0 * _gravity * air_jump_height)
			_jump_cuttable = false
			_stretch = 0.25
			jumped.emit(false)

	var flat := Vector3(velocity.x, 0.0, velocity.z).move_toward(
		_flat_wish() * swim_speed,
		air_control * delta
	)

	velocity.x = flat.x
	velocity.z = flat.z

	var vy0 := velocity.y
	_move_with_terrain(delta)

	if _grounded and vy0 <= 0.01:
		if _in_water_at(global_position):
			_enter_water()
			return

		landed.emit(_impact)
		_stretch = -clampf(_impact * 0.03, 0.08, 0.4)
		_stretch_vel = 0.0
		_air_jumps_left = extra_air_jumps
		_spin_active = false

		if _impact > 12.0:
			velocity.y = _impact * 0.2
			return

		land_side = 1.0 if randf() > 0.5 else -1.0
		hop_timer = 0.12
		_set_state(State.LAND)


func _process_land(delta: float) -> void:
	if _in_water_at(global_position):
		_enter_water()
		return

	_coyote = coyote_time
	var wish := _flat_wish()

	velocity.x = move_toward(velocity.x, 0.0, land_friction * delta)
	velocity.z = move_toward(velocity.z, 0.0, land_friction * delta)
	velocity.y -= _gravity * delta

	var dir := wish.normalized() if wish.length() > 0.1 else _facing()

	if _buffer > 0.0:
		_do_land_jump(dir)
	elif Input.is_action_just_pressed("fish_dash") and stamina >= dash_cost * 0.5:
		stamina -= dash_cost * 0.5
		velocity = dir * lunge_speed
		velocity.y = sqrt(2.0 * _gravity * lunge_height)
		hop_timer = hop_interval
		_begin_air(false)
	elif wish.length() > 0.1 and hop_timer <= 0.0:
		velocity = dir * hop_speed
		velocity.y = sqrt(2.0 * _gravity * hop_height)
		hop_timer = hop_interval
		_begin_air(false)

	_move_with_terrain(delta)

	if state == State.LAND and not _grounded:
		_set_state(State.AIR)


func _do_land_jump(dir := Vector3.ZERO) -> void:
	if dir == Vector3.ZERO:
		var w := _flat_wish()
		dir = w.normalized() if w.length() > 0.1 else _facing()

	_buffer = 0.0
	_coyote = 0.0
	velocity = dir * jump_forward_speed
	velocity.y = sqrt(2.0 * _gravity * jump_height)

	_jump_cuttable = true
	_stretch = 0.3
	_stretch_vel = 0.0

	jumped.emit(false)
	_begin_air(true)


func _begin_air(cuttable: bool) -> void:
	_air_time = 0.0
	_jump_cuttable = cuttable
	_air_jumps_left = extra_air_jumps
	_spin_active = false
	_set_state(State.AIR)


func _splash(pos: Vector3, strength: float, entering: bool) -> void:
	splashed.emit(pos, strength, entering)


# --------------------------------------------------
# VISUAL ANIMATIONS
# --------------------------------------------------

func _update_visual(delta: float) -> void:
	var speed := velocity.length()
	var hspeed := Vector2(velocity.x, velocity.z).length()
	var face := Vector3.ZERO

	match state:
		State.SWIM:
			if speed > 0.4:
				face = velocity.normalized()

		State.AIR:
			if speed > 1.0:
				face = velocity.normalized()

		State.LAND:
			if hspeed > 0.3:
				face = Vector3(velocity.x, 0.0, velocity.z).normalized()
			else:
				var w := _flat_wish()
				if w.length() > 0.1:
					face = w.normalized()

	if face != Vector3.ZERO:
		var up := Vector3.UP if absf(face.y) < 0.97 else Vector3.RIGHT
		var target := Quaternion(Basis.looking_at(face, up))
		heading = heading.slerp(target, 1.0 - exp(-turn_speed * delta))

	var roll_target := 0.0

	match state:
		State.SWIM:
			roll_target = -Input.get_axis("fish_left", "fish_right") * 0.5
		State.LAND:
			roll_target = land_side * 1.45 + sin(wag_time * 0.8) * 0.12

	roll = lerp_angle(roll, roll_target, 1.0 - exp(-8.0 * delta))

	if state == State.AIR and _spin_active:
		_spin = minf(_spin + delta * TAU / (jump_apex_time * 2.4), TAU)
	elif state != State.AIR:
		_spin = lerp_angle(_spin, 0.0, 1.0 - exp(-10.0 * delta))

	_stretch_vel += (-_stretch * 180.0 - _stretch_vel * 14.0) * delta
	_stretch = clampf(_stretch + _stretch_vel * delta, -0.5, 0.6)

	var k := 1.0 / sqrt(1.0 + _stretch)
	var squash := Vector3(k, k, 1.0 + _stretch)

	var b := Basis(heading) * Basis(Vector3(0, 0, 1), roll + _spin) \
		* Basis.from_scale(squash) \
		* Basis(Vector3.UP, deg_to_rad(model_yaw_offset)) \
		* Basis.from_scale(base_scale)

	global_transform = Transform3D(b, global_position)

	var ratio := clampf(speed / swim_speed, 0.0, 1.5)
	var rate := 4.0 + ratio * 10.0

	if state == State.LAND:
		rate = 16.0
	elif dash_timer > 0.0:
		rate = 30.0

	wag_time += delta * rate

	var amp := 0.15 + 0.35 * ratio

	if state == State.LAND:
		amp = 0.5

	if tail:
		tail.rotation.y = sin(wag_time) * amp

	if fin_l:
		fin_l.rotation.z = sin(wag_time * 0.7) * 0.35

	if fin_r:
		fin_r.rotation.z = -sin(wag_time * 0.7) * 0.35


# --------------------------------------------------
# THIRD-PERSON CAMERA
# --------------------------------------------------

func _update_camera(delta: float) -> void:
	var focus_goal := global_position + Vector3.UP * camera_height

	_cam_focus = _cam_focus.lerp(
		focus_goal,
		1.0 - exp(-14.0 * delta)
	)

	var rot := Basis.from_euler(Vector3(pitch, yaw, 0.0))
	var desired := _cam_focus + rot.z * camera_distance

	# Camera can move underwater.
	# Water never forces it above the surface.
	desired.y = maxf(
		desired.y,
		_ground(desired) + camera_ground_clearance
	)

	_cam_pos = _cam_pos.lerp(
		desired,
		1.0 - exp(-12.0 * delta)
	)

	camera.global_position = _cam_pos
	camera.look_at(_cam_focus, Vector3.UP)

	var target_fov := base_fov

	if dash_timer > 0.0:
		target_fov = dash_fov

	camera.fov = lerpf(
		camera.fov,
		target_fov,
		1.0 - exp(-8.0 * delta)
	)

	if underwater_overlay != null:
		var cp := camera.global_position

		underwater_overlay.visible = (
			_water_xz_contains(cp)
			and cp.y < _surface_y()
			and cp.y > _ground(cp)
		)
