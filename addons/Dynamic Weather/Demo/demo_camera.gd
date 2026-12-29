extends Node3D
## A third-person camera with some weight to it, for the demo scene.
##
##   CameraRig      follows the player, a little behind
##     HeightPivot  sits at shoulder height and turns left and right
##       SidePivot  sits beside the shoulder and tips up and down
##         Camera3D backs away from it, but never through a wall
##
## Mouse to look, wheel to zoom, Q for the other shoulder, V for first person, Esc to
## free the mouse.

@export_group("Position")
## Height of the first pivot above the feet, in metres.
@export var height : float = 1.55
## How far the second pivot is to the side.
@export var side : float = 0.55
## How far the camera is behind it.
@export_range(1.5, 10.0) var distance : float = 3.6

@export_group("Look")
@export_range(0.0005, 0.01) var sensitivity : float = 0.0022
## Lower = heavier, higher = more direct.
@export_range(5.0, 60.0) var look_response : float = 28.0
@export_range(-89.0, 0.0) var lowest_angle : float = -70.0
@export_range(0.0, 89.0) var highest_angle : float = 80.0

@export_group("Feel")
## How closely it follows. Up and down is softer, so jumps and steps don't shake the view.
@export var follow_speed : float = 15.0
@export var follow_speed_up : float = 9.0
@export_range(40.0, 110.0) var field_of_view : float = 70.0
## How much wider the view gets when running.
@export_range(0.0, 30.0) var sprint_widen : float = 9.0
## Leaning, landing and breathing. 0 turns them off, for people who get motion sick.
@export_range(0.0, 2.0) var effects : float = 1.0

const MAX_LAG := 0.9          # never further behind the player than this, in metres
const BALL := 0.22            # the room the camera needs around itself
const SINK_LIMIT := 0.12      # about 7 degrees
const CLOSEST := 1.5
const FURTHEST := 8.0

@onready var _height_pivot : Node3D = $HeightPivot
@onready var _side_pivot : Node3D = $HeightPivot/SidePivot
@onready var _camera : Camera3D = $HeightPivot/SidePivot/Camera3D
@onready var _player : CharacterBody3D = get_parent()

var _look : Vector2           # where the mouse wants to look: x = up and down, y = around
var _shown_look : Vector2     # where the camera looks now
var _shoulder : float = 1.0   # 1 = right, -1 = left
var _first_person : bool = false
var _away : float = 3.6       # how far the camera is from the pivot now
var _beside : float = 0.55
var _lean : float = 0.0
var _dip : float = 0.0        # sinks when landing, and springs back
var _dip_speed : float = 0.0
var _time : float = 0.0
var _shape := SphereShape3D.new()


func _ready() -> void:
	top_level = true           # it follows by itself, so it can lag behind
	process_priority = 1       # after the player has moved
	_shape.radius = BALL
	_away = distance
	_look = Vector2(deg_to_rad(4.0), _player.global_rotation.y)
	_shown_look = _look
	global_position = _player.global_position
	global_rotation = Vector3.ZERO
	_player.landed.connect(_on_landed)
	_camera.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Which way the camera is facing, for walking.
func get_yaw() -> float:
	return _look.y


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_V:
				_first_person = not _first_person
			KEY_Q:
				_shoulder = -_shoulder
			KEY_ESCAPE:
				var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if captured else Input.MOUSE_MODE_CAPTURED
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventMouseMotion:
		_look.y = _look.y - event.screen_relative.x * sensitivity
		_look.x = clampf(_look.x - event.screen_relative.y * sensitivity, deg_to_rad(lowest_angle), deg_to_rad(highest_angle))
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance = maxf(distance / 1.12, CLOSEST)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance = minf(distance * 1.12, FURTHEST)


func _process(delta: float) -> void:
	_time += delta
	var target : Vector3 = _player.global_position
	_follow(target, delta)

	_shown_look = _shown_look.lerp(_look, _ease(look_response, delta))
	_height_pivot.rotation.y = _shown_look.y
	# Looking up at the sky would push the camera into the ground, with the player in front of
	# the clouds. So it hardly sinks any lower from here, and tips itself back instead.
	var tip := _shown_look.x
	if tip > SINK_LIMIT and not _first_person:
		tip = SINK_LIMIT + (tip - SINK_LIMIT) * 0.12
	_side_pivot.rotation.x = tip

	# Landing: a soft spring pulls it back up
	_dip_speed += (-_dip * 170.0 - _dip_speed * 19.0) * minf(delta, 0.03)
	_dip += _dip_speed * minf(delta, 0.03)
	_height_pivot.position.y = height + (0.10 if _first_person else 0.0) + _dip * effects

	# Beside the shoulder and behind it, as far as there is room. It gives way to a wall at
	# once, and takes its time to come back.
	var free_beside := side * _find_room(_height_pivot.global_position, _height_pivot.global_basis.x * side * _shoulder)
	var beside := 0.0 if _first_person else free_beside
	_beside = lerpf(_beside, beside * _shoulder, _ease(8.0, delta))
	if signf(_beside) == _shoulder:
		_beside = clampf(_beside, -free_beside, free_beside)
	_side_pivot.position.x = _beside
	var free_away := distance * _find_room(_side_pivot.global_position, _side_pivot.global_basis.z * distance)
	var away := 0.0 if _first_person else free_away
	_away = lerpf(_away, away, _ease(22.0 if away < _away else 5.0, delta))
	if not _first_person:
		_away = minf(_away, free_away)
	_camera.position.z = _away
	# Don't look at the inside of the player's head
	_player.body.visible = _away > 0.75

	_add_feel(delta)


func _follow(target: Vector3, delta: float) -> void:
	if _first_person or global_position.distance_to(target) > 20.0:
		global_position = target     # the head doesn't lag, and nobody wants to watch a teleport
		return
	var flat := Vector3(target.x, global_position.y, target.z)
	global_position = global_position.lerp(flat, _ease(follow_speed, delta))
	global_position.y = lerpf(global_position.y, target.y, _ease(follow_speed_up, delta))
	var behind := global_position - target
	if behind.length() > MAX_LAG:
		global_position = target + behind.normalized() * MAX_LAG


func _add_feel(delta: float) -> void:
	var speed := Vector2(_player.velocity.x, _player.velocity.z).length()
	# 0 = walking or slower, 1 = running
	var running := clampf((speed / _player.walk_speed - 1.0) / maxf(_player.sprint_factor - 1.0, 0.01), 0.0, 1.0)
	_camera.fov = lerpf(_camera.fov, field_of_view + sprint_widen * running * minf(effects, 1.0), _ease(5.0, delta))

	# Lean a little into sideways steps
	var sideways := clampf(_player.velocity.dot(_height_pivot.global_basis.x) / maxf(_player.walk_speed, 1.0), -1.5, 1.5)
	_lean = lerpf(_lean, -sideways * deg_to_rad(0.9), _ease(5.0, delta))

	# Breathing when standing still, steps when walking. You feel it more than you see it.
	var walking := clampf(speed / 5.0, 0.0, 1.5) if _player.is_on_floor() else 0.0
	var step := _time * lerpf(8.5, 11.5, running)
	var sway := Vector2(sin(_time * 0.9) * 0.0012, sin(_time * 1.3 + 1.0) * 0.0016)
	sway += Vector2(sin(step * 0.5) * 0.0011, sin(step) * 0.0014) * walking
	_camera.rotation = Vector3(sway.y, sway.x, _lean) * effects
	_camera.rotation.x += _shown_look.x - _side_pivot.rotation.x


func _on_landed(fall_speed: float) -> void:
	_dip_speed -= clampf((fall_speed - 2.0) * 0.36, 0.0, 3.4)


# How much of this way a ball can go before it hits something, from 0 to 1
func _find_room(from: Vector3, way: Vector3) -> float:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _shape
	query.transform = Transform3D(Basis.IDENTITY, from)
	query.motion = way
	query.exclude = [_player.get_rid()]
	return get_world_3d().direct_space_state.cast_motion(query)[0]


# Moves the same distance each second, whatever the frame rate
func _ease(speed: float, delta: float) -> float:
	return 1.0 - exp(-speed * delta)
