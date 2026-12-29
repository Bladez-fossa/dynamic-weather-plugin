extends CharacterBody3D
## A simple player to walk around the demo scene with.
##
## WASD to walk, Shift to go twice as fast, Space to jump, mouse wheel to change the
## speed, V for first person, Esc to free the mouse.

## Metres per second. 5 is a normal walk. Hold Shift to go twice as fast.
@export_range(1.0, 100.0) var MOVE_SPEED: float = 5.0
## How high a jump goes, in metres.
@export_range(0.0, 5.0) var JUMP_HEIGHT: float = 1.1
@export var ACCELERATION: float = 10.0
@export var AIR_CONTROL: float = 0.3

@export var first_person: bool = false:
	set(p_value):
		first_person = p_value
		if not is_node_ready():
			await ready
		create_tween().tween_property($CameraManager/Arm, "spring_length", 0.0 if first_person else 6.0, 0.33)
		$Body.visible = not first_person

const GRAVITY := 20.0

var _start: Vector3


func _ready() -> void:
	add_to_group(&"weather_demo_player")
	_start = global_position
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _physics_process(p_delta: float) -> void:
	var speed: float = MOVE_SPEED * (2.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0)
	var target: Vector3 = get_camera_relative_input() * speed
	target.y = velocity.y
	velocity = velocity.lerp(target, minf(ACCELERATION * (1.0 if is_on_floor() else AIR_CONTROL) * p_delta, 1.0))

	if is_on_floor() and Input.is_key_pressed(KEY_SPACE):
		velocity.y = sqrt(2.0 * GRAVITY * JUMP_HEIGHT)
	velocity.y -= GRAVITY * p_delta
	move_and_slide()

	# Walked off the edge of the world
	if global_position.y < _start.y - 50.0:
		global_position = _start
		velocity = Vector3.ZERO


## Which way to walk, seen from the camera but always along the ground.
func get_camera_relative_input() -> Vector3:
	var view: Basis = %Camera3D.global_basis
	var right := Vector3(view.x.x, 0.0, view.x.z).normalized()
	var forward := Vector3.UP.cross(right)
	var direction := Vector3.ZERO
	if Input.is_key_pressed(KEY_A):
		direction -= right
	if Input.is_key_pressed(KEY_D):
		direction += right
	if Input.is_key_pressed(KEY_W):
		direction += forward
	if Input.is_key_pressed(KEY_S):
		direction -= forward
	return direction.normalized()


func _input(p_event: InputEvent) -> void:
	if p_event is InputEventMouseButton and p_event.pressed and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if p_event.button_index == MOUSE_BUTTON_WHEEL_UP:
			MOVE_SPEED = clampf(MOVE_SPEED * 1.2, 1.0, 100.0)
		elif p_event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			MOVE_SPEED = clampf(MOVE_SPEED / 1.2, 1.0, 100.0)
	elif p_event is InputEventKey and p_event.pressed and not p_event.echo:
		if p_event.keycode == KEY_V:
			first_person = not first_person
		elif p_event.keycode == KEY_ESCAPE:
			var captured: bool = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if captured else Input.MOUSE_MODE_CAPTURED
