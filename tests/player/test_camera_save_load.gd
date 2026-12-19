extends Node3D

## godot --headless --path . res://tests/player/test_camera_save_load.tscn
class GroundedPlayer extends PlayerController:
	func is_ground_ready() -> bool:
		return true


var failures := 0
var player: PlayerController


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL: " + message)


func _run() -> void:
	player = load("res://scenes/player/third_person_player.tscn").instantiate()
	player.set_script(GroundedPlayer)
	player.process_mode = Node.PROCESS_MODE_DISABLED
	player.main_menu = $Menu
	add_child(player)
	player.free_flight_enabled = false
	var up := Vector3(-0.008, -0.075, -0.997).normalized()
	_check_view(up, false, 4.8)
	_check_view(Vector3.RIGHT, true, 0.8)
	_check_view(Vector3.RIGHT, false, 0.8)
	_check_view(up, false, 4.8, true)

	player.free_flight_enabled = true
	player.camera_controller._set_first_person(true)
	player.camera.global_basis = Basis.from_euler(Vector3(0.5, 1.0, -0.8))
	var before := player.camera.global_transform
	var save: Dictionary = JSON.parse_string(JSON.stringify(player.get_save_data()))
	player.camera.global_transform = Transform3D.IDENTITY
	player.free_flight_controller.delta_pitch = 0.7
	player.restore_save_data(save)
	player.post_restore()
	player.free_flight_controller.update_free_flight(0.016, player.camera)
	check(player.free_flight_enabled and player.camera.global_transform.is_equal_approx(before),
		"el vuelo conserva la vista, incluido el alabeo")
	var offset := Vector3(150.0, 0.0, -290.0)
	player.global_position -= offset
	player.shift_origin(offset)
	check(player.camera.global_position.is_equal_approx(before.origin - offset),
		"la cámara suelta se desplaza junto al jugador al cambiar el origen")

	await get_tree().create_timer(0.5).timeout
	GameManager.player = null
	player.queue_free()
	await get_tree().process_frame
	print("CAMERA SAVE/LOAD: %d failures" % failures)
	get_tree().quit(1 if failures else 0)


func _check_view(up: Vector3, fp: bool, distance: float, legacy := false) -> void:
	var ctrl := player.camera_controller
	player.up_direction = up
	player.gravity_direction = -up
	ctrl.set_view_frame(up, Vector3(0.4, 0.9, 0.1))
	ctrl.pitch = -0.317
	ctrl.camera_distance = distance
	ctrl.target_distance = 12.0
	if fp != ctrl.first_person:
		ctrl._set_first_person(fp)
	ctrl.update_camera_transform()
	var before := player.camera.global_transform
	var save: Dictionary = JSON.parse_string(JSON.stringify(player.get_save_data()))
	if legacy:
		save.camera = {"yaw": ctrl.camera_pivot.rotation.y,
			"pitch": ctrl.pitch_pivot.rotation.x, "distance": distance}

	ctrl.set_view_frame(Vector3.UP, Vector3.BACK)
	ctrl.pitch = 0.65
	ctrl.camera_distance = 7.0
	ctrl._set_first_person(not fp)
	ctrl.update_camera_transform()
	ctrl.delta_yaw = 0.32
	ctrl.delta_pitch = -0.1
	ctrl.aim_target = 1.0
	player.restore_save_data(save)
	player.post_restore()
	check(player.camera.global_transform.is_equal_approx(before), "mismo encuadre al cargar %s" % save.camera)
	for i in 30:
		ctrl.update_camera_rotation()
	check(ctrl.first_person == fp and is_equal_approx(ctrl.camera_distance, distance),
		"mantiene el modo y el zoom tras cargar %s" % save.camera)
	check(player.camera.global_transform.is_equal_approx(before), "sin deriva tras cargar %s" % save.camera)
