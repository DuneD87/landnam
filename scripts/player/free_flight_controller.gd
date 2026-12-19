extends Node
class_name FreeFlightController

@export var roll_speed: float = 2.0
@export var free_flight_speed: float = 20.0
@export var velocity: Vector3
@export var speed_increase: float = 10.0
@export var enabled = false

var orientation: Quaternion = Quaternion.IDENTITY
var delta_yaw: float = 0.0
var delta_pitch: float = 0.0
var delta_roll: float = 0.0


## En vuelo la cámara gira libremente, incluido el alabeo. Su posición se guarda
## respecto al jugador para que siga valiendo tras un cambio de origen.
func save_view(camera: Camera3D) -> Dictionary:
	var offset: Vector3 = camera.global_position - get_parent().global_position
	var q := camera.global_basis.get_rotation_quaternion()
	return {"offset": [offset.x, offset.y, offset.z], "orientation": [q.x, q.y, q.z, q.w]}


func restore_view(data: Dictionary, camera: Camera3D) -> void:
	var q: Array = data.orientation
	var offset: Array = data.offset
	orientation = Quaternion(q[0], q[1], q[2], q[3]).normalized()
	delta_yaw = 0.0
	delta_pitch = 0.0
	camera.global_position = get_parent().global_position + Vector3(offset[0], offset[1], offset[2])
	camera.global_basis = Basis(orientation)
	camera.reset_physics_interpolation()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton && enabled:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			free_flight_speed += speed_increase
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			free_flight_speed -= speed_increase

func update_free_flight(delta: float, camera: Camera3D, ) -> void:
	if delta_pitch != 0.0:
		var pitch_quat = Quaternion(Vector3(-1, 0, 0), delta_pitch)
		orientation = orientation * pitch_quat
	if delta_yaw != 0.0:
		var local_y_axis = camera.global_transform.basis.y.normalized()
		var yaw_quat = Quaternion(local_y_axis, delta_yaw)
		orientation = yaw_quat * orientation

	var roll_input = 0.0
	if Input.is_key_pressed(KEY_Q):
		roll_input += 1.0
	if Input.is_key_pressed(KEY_E):
		roll_input -= 1.0
	delta_roll = roll_input * roll_speed * delta
	
	if delta_roll != 0.0:
		var roll_quat = Quaternion(Vector3(0, 0, 1), delta_roll)
		orientation = orientation * roll_quat

	orientation = orientation.normalized()
	camera.global_transform.basis = Basis(orientation)

	delta_yaw = 0.0
	delta_pitch = 0.0
	delta_roll = 0.0

	var input_dir = Vector3.ZERO
	if Input.is_key_pressed(KEY_SPACE):
		input_dir.y += 1.0
	if Input.is_key_pressed(KEY_CTRL):
		input_dir.y -= 1.0
	if Input.is_key_pressed(KEY_W):
		input_dir.z -= 1.0
	if Input.is_key_pressed(KEY_S):
		input_dir.z += 1.0
	if Input.is_key_pressed(KEY_A):
		input_dir.x -= 1.0
	if Input.is_key_pressed(KEY_D):
		input_dir.x += 1.0

	if input_dir != Vector3.ZERO:
		input_dir = input_dir.normalized()
		var direction = camera.global_transform.basis * input_dir
		velocity = direction * free_flight_speed
	else:
		velocity = Vector3.ZERO
