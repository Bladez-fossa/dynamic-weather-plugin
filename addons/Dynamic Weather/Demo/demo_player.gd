extends CharacterBody3D
## The player of the demo scene. Your own game doesn't need it.
##
## WASD to walk, Shift to run, Space to jump. The keys are read directly, so nothing has to
## be set up in the Input Map. The camera has its own script: demo_camera.gd.

## Metres per second.
@export_range(1.0, 100.0) var walk_speed : float = 5.0
## How much faster running is.
@export_range(1.0, 4.0) var sprint_factor : float = 1.6
@export var jump_velocity : float = 4.5
## How quickly the player reaches its speed, and stops again.
@export var acceleration : float = 11.0
@export var braking : float = 8.0
## How well it steers in the air.
@export var air_control : float = 3.0
## Falling faster than rising makes a jump feel less like floating.
@export_range(1.0, 3.0) var fall_gravity : float = 1.7

const COYOTE_TIME := 0.12       # you can still jump this long after walking off an edge
const JUMP_MEMORY := 0.12       # and press Space this long before landing

## The player hits the ground, with the speed of the fall in metres per second.
signal landed(fall_speed: float)

@onready var body : Node3D = $Body
@onready var camera : Node3D = $CameraRig

var _start : Vector3
var _since_ground : float = 0.0
var _since_jump_key : float = 1.0
var _jump_held : bool = false
var _fall_speed : float = 0.0


func _ready() -> void:
	add_to_group(&"weather_demo_player")
	_start = global_position


# Moves once for every picture instead of 60 times a second. That way it glides at any frame
# rate, and the camera never has to guess where it is.
func _process(delta: float) -> void:
	delta = minf(delta, 0.05)
	var grounded := is_on_floor()

	if grounded:
		_since_ground = 0.0
	else:
		_since_ground += delta
		velocity += get_gravity() * delta * (fall_gravity if velocity.y < 0.0 else 1.0)
		_fall_speed = -velocity.y

	# Jump
	var jump_key := Input.is_physical_key_pressed(KEY_SPACE)
	_since_jump_key = 0.0 if jump_key and not _jump_held else _since_jump_key + delta
	_jump_held = jump_key
	if _since_jump_key < JUMP_MEMORY and _since_ground < COYOTE_TIME:
		velocity.y = jump_velocity
		_since_jump_key = 1.0
		_since_ground = 1.0

	# Walk towards where the camera looks
	var wanted := get_move_direction() * walk_speed * (sprint_factor if is_sprinting() else 1.0)
	var grip := air_control if not grounded else (acceleration if wanted != Vector3.ZERO else braking)
	var share := 1.0 - exp(-grip * delta)
	velocity.x = lerpf(velocity.x, wanted.x, share)
	velocity.z = lerpf(velocity.z, wanted.z, share)

	move_and_slide()
	if is_on_floor() and not grounded:
		landed.emit(maxf(_fall_speed, 0.0))

	# Walked off the edge of the world
	if global_position.y < _start.y - 50.0:
		global_position = _start
		velocity = Vector3.ZERO

	# Turn towards where it walks. In first person the camera is the head.
	var way := Vector2(velocity.x, velocity.z)
	if way.length() > 0.3:
		body.global_rotation.y = lerp_angle(body.global_rotation.y, atan2(-way.x, -way.y), 1.0 - exp(-12.0 * delta))


func is_sprinting() -> bool:
	return Input.is_physical_key_pressed(KEY_SHIFT) and get_move_direction() != Vector3.ZERO


func get_move_direction() -> Vector3:
	var input := Vector2(
			float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
			float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
	return (Basis(Vector3.UP, camera.get_yaw()) * Vector3(input.x, 0.0, input.y)).normalized()
