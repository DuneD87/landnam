extends Node3D

## godot --headless --path . res://tests/monsters/test_wraith_spawn.tscn
## Dónde salen los espectros (WraithDirector.find_spot) en una cueva de cajas: un túnel de 3 m de ancho
## con un recodo a 90°, el jugador mirando por él y sin sitio a su espalda (a 10 m acaba). Tienen que
## salir doblando el recodo: con suelo, a la distancia que toca y sin que la cámara los vea.

var checks := 0
var failures := 0


func check(ok: bool, message: String) -> void:
	checks += 1
	if ok:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)


func _ready() -> void:
	_run.call_deferred()


func _box(center: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = PhysicsLayers.WORLD
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	add_child(body)
	body.global_position = center


func _run() -> void:
	# Tramo 1, a lo largo de Z (z -10..20, x -1,5..1,5); tramo 2, a lo largo de X (x 1,5..30, z 17..20).
	_box(Vector3(0, -0.5, 5), Vector3(3, 1, 30))
	_box(Vector3(0, 3.1, 5), Vector3(3, 1, 30))
	_box(Vector3(-2, 1.3, 5), Vector3(1, 3.6, 31))
	_box(Vector3(2, 1.3, 3.5), Vector3(1, 3.6, 27))
	_box(Vector3(0, 1.3, -10.5), Vector3(5, 3.6, 1))
	_box(Vector3(14, 1.3, 20.5), Vector3(34, 3.6, 1))
	_box(Vector3(16, -0.5, 18.5), Vector3(29, 1, 3))
	_box(Vector3(16, 3.1, 18.5), Vector3(29, 1, 3))
	_box(Vector3(16.5, 1.3, 16.5), Vector3(29, 3.6, 1))
	_box(Vector3(31, 1.3, 18.5), Vector3(1, 3.6, 5))
	var camera := Camera3D.new()
	add_child(camera)
	camera.global_position = Vector3(0, 1.7, -2.5)
	camera.look_at(Vector3(0, 1.4, 10), Vector3.UP)
	var source := GDScript.new()
	source.source_code = "extends WraithDirector\nfunc _depth(_p: Vector3) -> float:\n\treturn 30.0\n"
	source.reload()
	var director := Node.new()
	director.set_script(source)
	add_child(director)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var found := 0
	var good := 0
	var tries := 30
	for i in tries:
		var spot: Vector3 = director.find_spot(Vector3.ZERO, Vector3.UP, camera)
		if not spot.is_finite():
			continue
		found += 1
		var distance := spot.length()
		var on_floor := absf(spot.y) < 0.05
		var round_corner := spot.x > 1.5 and spot.z > 16.9
		var hidden: bool = not director._in_view(camera, spot + Vector3.UP * 1.2)
		if on_floor and round_corner and hidden and distance >= WraithDirector.SPAWN_DISTANCE.x \
				and distance <= WraithDirector.SPAWN_DISTANCE.y:
			good += 1
		else:
			print("  sitio raro: %s (a %.1f m, suelo %s, tras el recodo %s, oculto %s)" % [spot, distance, on_floor, round_corner, hidden])
	check(found >= tries * 0.8, "encuentra sitio casi siempre (%d de %d)" % [found, tries])
	check(good == found, "todos tras el recodo, en el suelo, a su distancia y sin verse (%d de %d)" % [good, found])
	print("WRAITH SPAWN: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
