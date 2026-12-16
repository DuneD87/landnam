extends Node

## Sonda con ventana para cave_test_02. La cámara queda fija mientras se adelanta o retrasa
## un relevo hasta los extremos de su propio tramo. Así se ven los árboles que solo existen
## en un lado. Ejecutar con timeout y guardar build/tree_bands/ entre variantes del motor.
const MAIN := "uid://8hm5q6k01tb8"
const OUT := "res://build/tree_bands/"
const CLOCK := "/sys/class/drm/card1/device/hwmon/hwmon6/freq1_input"
## Poses del vuelo relativas al origen flotante de la partida. Posición, frente y vertical.
const VIEWS := {
	"ladera": [Vector3(110.0204, 16.06693, 77.74586), Vector3(0.335845, -0.275075, 0.900856),
		Vector3(0.896812, 0.3858, -0.216534)],
	"bosque": [Vector3(55.29883, 65.93164, 57.34765), Vector3(-0.001817, 0.226728, 0.973957),
		Vector3(0.743238, 0.651909, -0.150372)],
	"alto": [Vector3(101.2246, 98.66699, 15.88281), Vector3(-0.001812, 0.226732, 0.973956),
		Vector3(0.743238, 0.651907, -0.150378)]
}
## Punto de partida sobre la cresta en coordenadas del origen flotante de cave_test_02.
const RIDGE := Vector3(-30.65025, -21.84301, 27.68733)
const COURSE := Vector3(0.697608, -0.076253, 0.71241)

var _runner := false
var _camera: Camera3D
var _detail: TreeDetailRenderer
var _materials := {2: [], 4: [], 5: [], 6: []}


func _ready() -> void:
	if not _runner:
		var runner := Node.new()
		runner.set_script(get_script())
		runner.set("_runner", true)
		get_tree().root.add_child.call_deferred(runner)
		get_tree().change_scene_to_file.call_deferred(MAIN)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().create_timer(5.0).timeout
	if not GameManager.load_game("cave_test_02"):
		push_error("Falta cave_test_02")
		get_tree().quit(1)
		return
	var start := Time.get_ticks_msec()
	while GameManager.current_state != GameManager.State.PLAYING:
		if Time.get_ticks_msec() - start > 60000:
			get_tree().quit(1)
			return
		await get_tree().create_timer(0.5).timeout
	await get_tree().create_timer(20.0).timeout
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var inst: VoxelInstancer = get_tree().root.find_children("*", "VoxelInstancer", true, false)[0]
	_detail = get_tree().root.find_children("TreeDetailRenderer", "", true, false)[0]
	_camera = get_viewport().get_camera_3d()
	GameManager.player.free_flight_enabled = true
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	await _frames(5)
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	get_viewport().content_scale_size = Vector2i.ZERO
	GameManager.player.global_position = VIEWS.ladera[0]
	GameManager.player.velocity = Vector3.ZERO
	GameManager.player.free_flight_controller.orientation = Quaternion(Basis.looking_at(VIEWS.ladera[1], VIEWS.ladera[2]))
	await _frames(100)
	# El terreno puede seguir en cola al terminar el temporizador de carga. Medir solo
	# con el bosque de esta partida ya presente en las tres bandas.
	var deadline := Time.get_ticks_msec() + 90000
	while not _forest_ready(inst):
		if Time.get_ticks_msec() > deadline:
			push_error("No se cargaron las tres bandas del bosque de cave_test_02")
			get_tree().quit(1)
			return
		await get_tree().create_timer(1.0).timeout
	var camera_mount := _camera.transform
	get_tree().paused = true
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	for layer in get_tree().root.find_children("*", "CanvasLayer", true, false):
		layer.visible = false
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	for label in VIEWS:
		var pose: Array = VIEWS[label]
		_camera.global_transform = Transform3D(Basis.looking_at(pose[1], pose[2]), pose[0])
		_detail.refresh(_camera.global_position)
		if label == "ladera":
			_collect(inst)
			if _materials[6].is_empty():
				push_error("La sonda necesita el motor con rejilla y las dos bandas lejanas")
				get_tree().quit(1)
				return
		print("VIEW ", label, " ", _camera.global_transform, " scale ", get_viewport().scaling_3d_scale)
		await _frames(15)
		await _shot(label)
		for lod in [2, 4, 5]:
			await _compare(label, lod, 4 if lod == 2 else lod + 1)
		if FileAccess.file_exists(CLOCK):
			for repeat in 3:
				await _measure(label)
	var args := OS.get_cmdline_user_args()
	if "--rings" in args:
		await _rings()
	if "--flight" in args:
		await _flight()
	var hidden := 0
	if "--ridge" in args or "--live" in args:
		_camera.transform = camera_mount
		_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
		get_tree().paused = false
		if "--ridge" in args:
			hidden = await _ridge(inst, false)
		if "--live" in args:
			await _ridge(inst, true)
	get_tree().quit(1 if hidden > 0 else 0)


func _forest_ready(inst: VoxelInstancer) -> bool:
	var ready_bands := {}
	var lattice := ClassDB.class_get_integer_constant("VoxelInstanceGenerator", "EMIT_FROM_SURFACE_LATTICE")
	for id in inst.library.get_all_item_ids():
		var item = inst.library.get_item(id)
		if item.generator == null or item.generator.emit_mode != lattice or ready_bands.has(item.lod_index):
			continue
		if not inst.get_instance_transforms_in_sphere(id, _camera.global_position, 700.0).is_empty():
			ready_bands[item.lod_index] = true
	return ready_bands.has_all([4, 5, 6])


func _collect(inst: VoxelInstancer) -> void:
	var file := FileAccess.open(OUT + "trees.csv", FileAccess.WRITE)
	var lattice := ClassDB.class_get_integer_constant("VoxelInstanceGenerator", "EMIT_FROM_SURFACE_LATTICE")
	for id in inst.library.get_all_item_ids():
		var item = inst.library.get_item(id)
		if item.generator == null or item.generator.emit_mode != lattice:
			continue
		var material: ShaderMaterial = item.get_mesh(0).surface_get_material(0)
		_materials[item.lod_index].append(material)
		if item.lod_index == 4:
			var mesh: Mesh = _detail.lod_meshes(id)[2]
			for s in mesh.get_surface_count():
				_materials[2].append(mesh.surface_get_material(s))
		var center: Vector3 = material.get_shader_parameter("center")
		for t in inst.get_instance_transforms_in_sphere(id, _camera.global_position, 700.0):
			var p: Vector3 = t.origin
			var r := p - inst.global_position
			var xy := _camera.unproject_position(t * center)
			if _camera.is_position_behind(t * center):
				xy.x = -1
			file.store_csv_line(PackedStringArray([id, item.lod_index, item.generator.lattice_seed,
				p.distance_to(_camera.global_position), xy.x, xy.y, r.x, r.y, r.z, r.length() - 30000.0]))
	file.close()


func _compare(label: String, near_lod: int, far_lod: int) -> void:
	var material: ShaderMaterial = _materials[near_lod][0]
	var a: float = material.get_shader_parameter("fade_out_start")
	var b: float = material.get_shader_parameter("fade_out_end")
	for t in [a, b]:
		_set_fade(near_lod, far_lod, t - 0.01, t)
		await _shot("%s_%d_%s" % [label, near_lod, "far" if t == a else "near"])
	_set_fade(near_lod, far_lod, a, b)


func _set_fade(near_lod: int, far_lod: int, a: float, b: float) -> void:
	for material in _materials[near_lod]:
		material.set_shader_parameter("fade_out_start", a)
		material.set_shader_parameter("fade_out_end", b)
	for material in _materials[far_lod]:
		material.set_shader_parameter("fade_in_start", a)
		material.set_shader_parameter("fade_in_end", b)


func _measure(label: String) -> void:
	var rid := get_viewport().get_viewport_rid()
	await _frames(35)
	var samples: Array[float] = []
	for i in 200:
		await RenderingServer.frame_post_draw
		var clock := FileAccess.open(CLOCK, FileAccess.READ)
		if clock == null:
			return
		var mhz := float(clock.get_line()) / 1.0e6
		samples.append(RenderingServer.viewport_get_measured_render_time_gpu(rid) * mhz / 1000.0)
	samples.sort()
	print("BENCH %s %.3f Mc" % [label, samples[100]])


## Mismo encuadre y misma duración de fundido. Desplazar solo el relevo LOD2 →
## impostor un metro por captura, primero sin dispersión y luego con la del juego.
func _rings() -> void:
	_camera.global_transform = Transform3D(Basis.looking_at(VIEWS.ladera[1], VIEWS.ladera[2]), VIEWS.ladera[0])
	_detail.refresh(_camera.global_position)
	var mat: ShaderMaterial = _materials[2][0]
	var a: float = mat.get_shader_parameter("fade_out_start")
	var b: float = mat.get_shader_parameter("fade_out_end")
	var spread: float = mat.get_shader_parameter("fade_out_spread")
	for offset in [0.0, spread]:
		for m in _materials[2]:
			m.set_shader_parameter("fade_out_spread", offset)
		for m in _materials[4]:
			m.set_shader_parameter("fade_in_spread", offset)
		for k in range(-10, 11):
			_set_fade(2, 4, a + k, b + k)
			await _shot("phase_%d_%02d" % [offset, k + 10])
	_set_fade(2, 4, a, b)


func _flight() -> void:
	# Paso fijo de 0,75 m (45 m/s a 60 Hz), sin que el coste de descargar la imagen altere la ruta.
	_camera.global_basis = Basis.looking_at(VIEWS.ladera[1], VIEWS.ladera[2])
	for i in 121:
		_camera.global_position = VIEWS.ladera[0] + COURSE * (0.75 * (i - 60))
		_detail.refresh(_camera.global_position)
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image().get_region(Rect2i(640, 0, 1280, 380))
		image.save_jpg(OUT + "flight_%03d.jpg" % i, 0.97)


## --live recorre la cresta a 45 m/s sin capturas. --ridge da pasos de 1 m con el
## juego en marcha y guarda todos los fotogramas, aunque leer la GPU frene el vuelo.
func _ridge(inst: VoxelInstancer, live: bool) -> int:
	var player = GameManager.player
	var terrain := inst.get_parent() as VoxelLodTerrain
	var up := (RIDGE - terrain.global_position).normalized()
	var forward := COURSE.rotated(up, deg_to_rad(-40.0))
	var axis := forward.cross(up).normalized()
	var radius := 30231.0
	var hidden := 0
	var start := 0
	var step := -120
	while true:
		await get_tree().process_frame
		if step == 0:
			start = Time.get_ticks_usec()
		var d := maxf(0.0, float(step))
		if live and step >= 0:
			d = (Time.get_ticks_usec() - start) * 0.000045
		var angle := -d / radius
		var radial := up.rotated(axis, angle)
		player.global_position = terrain.global_position + radial * radius
		player.velocity = Vector3.ZERO
		var basis := Basis.looking_at(forward.rotated(axis, angle), radial)
		player.free_flight_controller.orientation = Quaternion(basis.rotated(axis, deg_to_rad(-23.0)))
		await RenderingServer.frame_post_draw
		if step >= 0 and not live:
			if step % 90 == 0:
				hidden += _check_blocks(inst, terrain, step)
			var image := get_viewport().get_texture().get_image()
			image.shrink_x2()
			image.save_jpg(OUT + "ridge_%04d.jpg" % step, 0.96)
		if d >= 780.0:
			break
		step += 1
	if live:
		print("RIDGE 45 m/s frames=", step + 1)
	else:
		print("RIDGE 1 m/frame frames=", step + 1, " hidden=", hidden)
	return hidden


## El índice de malla 4 oculta los cuatro slots del item, aunque la consulta de
## transformaciones en esfera siga devolviendo los árboles. Medir alrededor de la
## cámara, también a su espalda. debug_get_block_infos espera coordenadas locales.
func _check_blocks(inst: VoxelInstancer, terrain: VoxelLodTerrain, step: int) -> int:
	var eye := inst.to_local(_camera.global_position)
	var hidden := 0
	var checked := 0
	var lattice := ClassDB.class_get_integer_constant("VoxelInstanceGenerator", "EMIT_FROM_SURFACE_LATTICE")
	for id in inst.library.get_all_item_ids():
		var item = inst.library.get_item(id)
		if item.generator == null or item.generator.emit_mode != lattice:
			continue
		var size: int = terrain.mesh_block_size << item.lod_index
		var mat: ShaderMaterial = item.get_mesh(0).surface_get_material(0)
		var reach: float = mat.get_shader_parameter("fade_out_end")
		reach += float(mat.get_shader_parameter("fade_out_spread"))
		var inner: float = mat.get_shader_parameter("fade_in_start")
		inner -= float(mat.get_shader_parameter("fade_in_spread"))
		var cells := ceili(reach / size)
		for x in range(-cells, cells + 1):
			for y in range(-cells, cells + 1):
				for z in range(-cells, cells + 1):
					var pos := eye + Vector3(x, y, z) * size
					var box := AABB((pos / size).floor() * size, Vector3.ONE * size)
					if not box.grow(reach).has_point(eye):
						continue
					var info := inst.debug_get_block_infos(pos, id)
					if not info.get("allocated", false) or info.instances.is_empty():
						continue
					checked += 1
					if info.mesh_lod != 4:
						continue
					for t in info.instances:
						var distance := eye.distance_to(t.origin + info.aabb.position)
						if distance > inner and distance < reach:
							hidden += 1
	print("BLOCK ", step, " ", _camera.global_position, " checked=", checked, " hidden=", hidden)
	if checked == 0:
		push_error("La sonda no encontró bloques. Se necesita el editor con el módulo voxel.")
		return 1
	return hidden


func _frames(count: int) -> void:
	for i in count:
		await RenderingServer.frame_post_draw


func _shot(label: String) -> void:
	await _frames(3)
	get_viewport().get_texture().get_image().save_png(OUT + label + ".png")
