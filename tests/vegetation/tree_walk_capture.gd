extends "res://tests/lighting/lighting_capture.gd"

## Paseo por el bosque del juego real con el juego en PLAYING (el origen flotante rebasa el
## mundo como en una partida). Guarda fotogramas a intervalos fijos en build/tree_walk/:
## los relevos de LOD, los impostores y lo que aparece o desaparece se ven comparando
## fotogramas seguidos.
##   godot --path . res://tests/vegetation/tree_walk_capture.tscn -- --tag=x [--runs=walk,fly]
## --flybench mide el vuelo sin capturas (ver _fly_bench): --speeds=0,20,80 --pingpong=250
## (ida y vuelta sobre el bosque) --weather=clear --day=8.5 para repetir el clima y la estación.
## --holes (árboles sin dibujar) --profile (fases de DebugStats)
## --items (instancias por item) --set=graphics/clave:valor --drop-lods=0,1 [--keep=id].

const WALK_DIR := Vector3(0.635139, 0.469472, -0.613347)
const OUT := "res://build/tree_walk"
## nombre: [velocidad m/s, duración s, altura sobre el suelo m, cabeceo grados, rumbo grados]
const RUNS := {
	"walk": [6.0, 24.0, 1.7, -2.0, 0.0],
	"run_side": [9.0, 16.0, 1.7, 0.0, 90.0],
	"fly": [22.0, 18.0, 30.0, -14.0, 180.0],
	"walk_in": [6.0, 24.0, 1.7, -2.0, 180.0],
}
const CAPTURE_EVERY := 0.5

var _rebases := 0
## Seguimiento de cuerpos de árbol: posiciones que salen y entran en cada fotograma.
var _exited_positions: Array[Vector3] = []
var _frame_events := {"exit": 0, "enter": 0, "same": 0, "moved": 0}
var _events_log: Array[String] = []
var _last_body_pos := {}
var _frame_cost_max := 0.0


## --set=graphics/grass_distance:0 fuerza un ajuste gráfico antes de que cargue el planeta.
func _init() -> void:
	SettingsManager._ensure_loaded()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--set="):
			var kv := arg.substr(6).split(":")
			SettingsManager._values[kv[0]] = str_to_var(kv[1])


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	var only: PackedStringArray = []
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--runs="):
			only = arg.substr(7).split(",")
	var view := {"dir": WALK_DIR, "yaw": 0.0, "pitch": -2.0}
	_set_sun_elevation(view, TIMES["afternoon"], false)
	await _place(view)
	if not _weather.is_empty():
		await _force_weather()
	await _wait_streaming(90.0)
	var origin: Node = _main.get_node_or_null("FloatingOrigin")
	if origin != null:
		origin.debug_log = true
	GameManager._change_state(GameManager.State.PLAYING)
	var instancer: Node = (_earth.get("planet") as Planet).voxel_instancer
	instancer.child_exiting_tree.connect(_on_body_exit)
	instancer.child_entered_tree.connect(func(n): _on_body_enter.call_deferred(n))
	await _settle(1.0)
	if "--ground" in OS.get_cmdline_user_args():
		await _ground_error()
		return
	if "--tone" in OS.get_cmdline_user_args():
		await _tone_compare()
		return
	if "--look" in OS.get_cmdline_user_args():
		await _look_around()
		return
	if "--flybench" in OS.get_cmdline_user_args():
		await _fly_bench()
		return
	for run_name in RUNS:
		if not only.is_empty() and run_name not in only:
			continue
		await _walk(run_name, RUNS[run_name])


func _walk(run_name: String, cfg: Array) -> void:
	var speed: float = cfg[0]
	var duration: float = cfg[1]
	var height: float = cfg[2]
	var pitch := deg_to_rad(cfg[3])
	var yaw := deg_to_rad(cfg[4])
	var start_up := WALK_DIR.normalized()
	var frame := _local_frame(start_up)
	var heading := (-frame.z * cos(yaw) + frame.x * sin(yaw)).normalized()
	var axis := start_up.cross(heading).normalized()
	var radius: float = _earth.get("radius") if _earth.get("radius") != null else 30000.0
	var travelled := 0.0
	var elapsed := 0.0
	var next_capture := 0.0
	var index := 0
	# Primer punto quieto para que el streaming alcance la posición.
	_move_camera(start_up, axis, 0.0, height, pitch, radius)
	await _settle(2.0)
	while elapsed < duration:
		var dt := get_process_delta_time()
		elapsed += dt
		travelled += speed * dt
		_move_camera(start_up, axis, travelled, height, pitch, radius)
		if elapsed >= next_capture:
			next_capture += CAPTURE_EVERY
			await RenderingServer.frame_post_draw
			var path := "%s/%s_%s_%03d.png" % [OUT, _tag, run_name, index]
			get_viewport().get_texture().get_image().save_png(path)
			print("DIAG %s %03d %s" % [run_name, index, _diagnose()])
			index += 1
		else:
			await get_tree().process_frame
		_frame_cost_max = maxf(_frame_cost_max, _detail_frame_cost())
		if _frame_events.exit + _frame_events.enter > 0:
			print("EVENTS %s t=%.2f exit=%d enter=%d same_pos=%d new_pos=%d" % [run_name, elapsed,
				_frame_events.exit, _frame_events.enter, _frame_events.same, _frame_events.moved])
		_frame_events = {"exit": 0, "enter": 0, "same": 0, "moved": 0}
		_exited_positions.clear()
	print("WALK %s frames=%d travelled=%.0f m worst_detail_frame_ms=%.2f" % [run_name, index, travelled, _frame_cost_max])
	_frame_cost_max = 0.0


func _move_camera(start_up: Vector3, axis: Vector3, travelled: float, height: float, pitch: float,
		radius: float) -> void:
	var center := _earth_center()
	var up := start_up.rotated(axis, travelled / radius).normalized()
	var ground := _ground_only_radius(center, up, radius)
	if _earth.world_map != null and _earth.world_map.is_ready():
		ground = maxf(ground, (_earth.world_map.map as WorldMapData).sea_level_radius)
	var pos := center + up * (ground + height)
	var forward := axis.cross(up).normalized()
	forward = (forward * cos(pitch) + up * sin(pitch)).normalized()
	_camera.global_transform = Transform3D(Basis.looking_at(forward, up), pos)
	_player.global_position = pos + up * 0.5
	_player.velocity = Vector3.ZERO


## Como _ground_radius pero solo contra el terreno: ni troncos (cuerpos del instancer) ni el
## jugador, que se coloca bajo la cámara y la iba subiendo en cada paso.
func _ground_only_radius(center: Vector3, up: Vector3, radius: float) -> float:
	var space := _camera.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(center + up * (radius * 1.15), center + up * (radius * 0.95))
	var exclude: Array[RID] = [(_player as CollisionObject3D).get_rid()]
	for attempt in 8:
		query.exclude = exclude
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return radius
		if hit.collider is VoxelInstancerRigidBody or hit.collider is CharacterBody3D:
			exclude.append(hit.rid)
			continue
		return (hit.position - center).length()
	return radius


## Compara los árboles del instancer (sus cuerpos) con la geometría que dibuja el detalle:
## faltan = árbol a menos de 88 m sin geometría; fantasmas = geometría sin cuerpo en su sitio o
## con otra escala. También el total de instancias del instancer.
func _diagnose() -> String:
	var planet: Planet = _earth.get("planet")
	var detail: TreeDetailRenderer = planet.vegetation.tree_detail_renderer
	var eye := _camera.global_position
	var drawn: Array[Transform3D] = []
	for child in detail.get_children():
		var mmi := child as MultiMeshInstance3D
		if mmi == null or not mmi.visible:
			continue
		for i in mmi.multimesh.instance_count:
			drawn.append(mmi.global_transform * mmi.multimesh.get_instance_transform(i))
	var bodies: Array[Transform3D] = []
	for child in planet.voxel_instancer.get_children():
		var body := child as VoxelInstancerRigidBody
		if body != null and detail.lod_meshes(body.get_library_item_id()).size() == 3:
			bodies.append(body.global_transform)
	var missing := 0
	var near_bodies := 0
	for xf in bodies:
		if xf.origin.distance_to(eye) > 88.0:
			continue
		near_bodies += 1
		var found := false
		for d in drawn:
			if d.origin.distance_to(xf.origin) < 0.05:
				found = true
				break
		if not found:
			missing += 1
	var ghosts := 0
	var wrong_scale := 0
	for d in drawn:
		var match_xf = null
		for xf in bodies:
			if d.origin.distance_to(xf.origin) < 0.05:
				match_xf = xf
				break
		if match_xf == null:
			ghosts += 1
			if ghosts <= 3:
				var best := INF
				var best_v := Vector3.ZERO
				for xf in bodies:
					var dd := d.origin.distance_to(xf.origin)
					if dd < best:
						best = dd
						best_v = xf.origin - d.origin
				print("   ghost at %.1f m from eye: nearest body %.3f m away, offset %s, drawn scale %.2f" % [
					d.origin.distance_to(eye), best, best_v, d.basis.get_scale().y])
		elif absf(d.basis.get_scale().y - (match_xf as Transform3D).basis.get_scale().y) > 0.01:
			wrong_scale += 1
	var total := 0
	var counts: Dictionary = planet.voxel_instancer.debug_get_instance_counts()
	for id in counts:
		total += int(counts[id])
	# Cuerpos que se han movido desde la captura anterior.
	var moved := 0
	var moved_sample := ""
	var now := {}
	for child in planet.voxel_instancer.get_children():
		var body := child as VoxelInstancerRigidBody
		if body == null:
			continue
		var id := body.get_instance_id()
		now[id] = body.global_position
		if _last_body_pos.has(id) and (_last_body_pos[id] as Vector3).distance_to(body.global_position) > 0.01:
			moved += 1
			if moved_sample == "":
				moved_sample = " sample_move=%.3f m freeze=%s mode=%s" % [
					(_last_body_pos[id] as Vector3).distance_to(body.global_position),
					str(body.get("freeze")), str(body.get("freeze_mode"))]
	_last_body_pos = now
	var reach: float = detail._lod_ranges[-1]
	var tb := Time.get_ticks_usec()
	var all: Array = detail._index.collect(eye, reach, detail._lod_ranges)
	var bench_ms := (Time.get_ticks_usec() - tb) / 1000.0
	var in_reach := 0
	for r in all:
		in_reach += (r[2] as PackedFloat32Array).size() / 12
	var tb2 := Time.get_ticks_usec()
	var none: Array = detail._index.collect(eye, 1.0, detail._lod_ranges)
	var empty_ms := (Time.get_ticks_usec() - tb2) / 1000.0
	return ("bench_collect_ms=%.2f (reach 1 m: %.2f) instances_in_reach=%d slots=%d " % [bench_ms, empty_ms, in_reach, all.size()]) + ("sweep_ms=%.2f collect_ms=%.2f cells=%d moved=%d%s " % [detail.last_sweep_usec / 1000.0,
		detail.last_collect_usec / 1000.0, detail.last_changed_cells, moved, moved_sample]) + "near_bodies=%d missing=%d drawn=%d ghosts=%d wrong_scale=%d bodies=%d instances=%d" % [
		near_bodies, missing, drawn.size(), ghosts, wrong_scale, bodies.size(), total]


func _on_body_exit(node: Node) -> void:
	if node is VoxelInstancerRigidBody:
		_frame_events.exit += 1
		_exited_positions.append((node as Node3D).global_position)


func _on_body_enter(node: Node) -> void:
	if not (node is VoxelInstancerRigidBody) or not is_instance_valid(node):
		return
	_frame_events.enter += 1
	var p := (node as Node3D).global_position
	for q in _exited_positions:
		if q.distance_to(p) < 0.05:
			_frame_events.same += 1
			return
	_frame_events.moved += 1


## Cuatro rumbos quietos a ras de suelo en el punto de partida, y un informe de las setas de
## cueva cercanas: cuántas hay y cuántas tienen terreno encima (en una cueva).
func _look_around() -> void:
	var start_up := WALK_DIR.normalized()
	await _settle(0.5)
	var frame := _local_frame(start_up)
	var radius: float = 30000.0
	# Avanza hasta un claro: ningún tronco a menos de 6 m.
	var planet_node: Planet = _earth.get("planet")
	var walk_axis := start_up.cross(-frame.z).normalized()
	var offset := 0.0
	for step in 80:
		_move_camera(start_up, walk_axis, offset, 1.7, 0.0, radius)
		await get_tree().physics_frame
		var clear := true
		for child in planet_node.voxel_instancer.get_children():
			if child is VoxelInstancerRigidBody and (child as Node3D).global_position.distance_to(_camera.global_position) < 6.0:
				clear = false
				break
		if clear:
			break
		offset += 3.0
	start_up = start_up.rotated(walk_axis, offset / radius).normalized()
	frame = _local_frame(start_up)
	print("LOOK clearing after %.0f m" % offset)
	for yaw_deg in [0.0, 90.0, 180.0, 270.0]:
		var yaw := deg_to_rad(yaw_deg)
		var heading := (-frame.z * cos(yaw) + frame.x * sin(yaw)).normalized()
		_move_camera(start_up, start_up.cross(heading).normalized(), 0.0, 1.7, deg_to_rad(-2.0), radius)
		await _settle(1.5)
		var path := "%s/%s_look_%03d.png" % [OUT, _tag, int(yaw_deg)]
		get_viewport().get_texture().get_image().save_png(path)
		print("CAPTURE ", path)
	var planet: Planet = _earth.get("planet")
	var eye := _camera.global_position
	var center := _earth_center()
	var space := _camera.get_world_3d().direct_space_state
	var total := 0
	var buried := 0
	var surface := 0
	for child in planet.voxel_instancer.get_children():
		if not (child is Node3D) or child is VoxelInstancerRigidBody:
			continue
		var n := child as Node3D
		if not str(n.scene_file_path).contains("mushroom"):
			continue
		if n.global_position.distance_to(eye) > 150.0:
			continue
		total += 1
		var up := (n.global_position - center).normalized()
		var q := PhysicsRayQueryParameters3D.create(n.global_position + up * 0.3, n.global_position + up * 200.0)
		var hit := space.intersect_ray(q)
		if hit.is_empty() or hit.collider is VoxelInstancerRigidBody or hit.collider is CharacterBody3D:
			surface += 1
			if surface <= 5:
				print("  surface mushroom at %.1f m, height over eye %.1f m" % [
					n.global_position.distance_to(eye), (n.global_position - eye).dot(up)])
		else:
			buried += 1
	print("MUSHROOMS near=%d buried=%d open_sky=%d" % [total, buried, surface])


## Distancia vertical entre la base de cada árbol cercano (su cuerpo) y el terreno real (la
## colisión del terreno, que es la de LOD 0): positiva = el árbol flota.
func _ground_error() -> void:
	# Tras el rebase la cámara (fuera del grupo del origen flotante) se ha quedado atrás.
	var start_up := WALK_DIR.normalized()
	_move_camera(start_up, start_up.cross(-_local_frame(start_up).z).normalized(), 0.0, 1.7, 0.0, 30000.0)
	await _settle(3.0)
	var planet: Planet = _earth.get("planet")
	var eye := _camera.global_position
	var center := _earth_center()
	var space := _camera.get_world_3d().direct_space_state
	var errors: Array[float] = []
	var no_hit := 0
	for child in planet.voxel_instancer.get_children():
		var body := child as VoxelInstancerRigidBody
		if body == null or planet.vegetation.tree_detail_renderer.lod_meshes(body.get_library_item_id()).size() != 3:
			continue
		var base := body.global_position
		if base.distance_to(eye) > 80.0:
			continue
		var up := (base - center).normalized()
		var q := PhysicsRayQueryParameters3D.create(base + up * 150.0, base - up * 150.0)
		var exclude: Array[RID] = []
		var hit := {}
		for attempt in 8:
			q.exclude = exclude
			hit = space.intersect_ray(q)
			if hit.is_empty() or not (hit.collider is VoxelInstancerRigidBody or hit.collider is CharacterBody3D):
				break
			exclude.append(hit.rid)
		if hit.is_empty():
			no_hit += 1
			continue
		errors.append((base - hit.position).dot(up))
	errors.sort()
	var n := errors.size()
	if n == 0:
		print("GROUND no samples, no_hit=%d" % no_hit)
		return
	var floating := 0
	var sunk := 0
	for e in errors:
		if e > 0.3:
			floating += 1
		elif e < -1.5:
			sunk += 1
	print("GROUND trees=%d median=%.2f p5=%.2f p95=%.2f max=%.2f min=%.2f floating(>0.3m)=%d sunk(<-1.5m)=%d" % [
		n, errors[n / 2], errors[n * 5 / 100], errors[n * 95 / 100], errors[-1], errors[0], floating, sunk])


## Misma vista elevada con la geometría cercana y con impostores también de cerca: el color
## medio de las copas en ambas dice cuánto se separa el tono del impostor.
func _tone_compare() -> void:
	var start_up := WALK_DIR.normalized()
	var frame := _local_frame(start_up)
	var axis := start_up.cross(frame.z).normalized()
	_move_camera(start_up, axis, 0.0, 30.0, deg_to_rad(-35.0), 30000.0)
	await _settle(3.0)
	var planet: Planet = _earth.get("planet")
	var impostors: Array[ShaderMaterial] = []
	for entry in planet.materials.vegetation:
		var m: ShaderMaterial = entry.shader
		if m.shader != null and m.shader.resource_path.ends_with("tree_octa_impostor.gdshader"):
			impostors.append(m)
	for pass_name in ["detail", "impostor"]:
		var only_impostor: bool = pass_name == "impostor"
		planet.vegetation.tree_detail_renderer.visible = not only_impostor
		for m in impostors:
			m.set_shader_parameter("fade_in_start", 0.0 if only_impostor else TreeDetailRenderer.LOD_FADES[2].x)
			m.set_shader_parameter("fade_in_end", 0.0 if only_impostor else TreeDetailRenderer.LOD_FADES[2].y)
		await _settle(1.0)
		for sun in ["noon", "golden", "albedo", "normals"]:
			var modes := {"albedo": Viewport.DEBUG_DRAW_UNSHADED, "normals": Viewport.DEBUG_DRAW_NORMAL_BUFFER}
			get_viewport().debug_draw = modes.get(sun, Viewport.DEBUG_DRAW_DISABLED)
			_set_sun_elevation({"dir": WALK_DIR}, TIMES["golden" if sun == "golden" else "noon"], false)
			await _settle(1.0)
			var path := "%s/%s_tone_%s_%s.png" % [OUT, _tag, pass_name, sun]
			get_viewport().get_texture().get_image().save_png(path)
			print("CAPTURE ", path)


## Coste del _process del detalle en este fotograma (lo mide DebugStats si está, si no el
## propio renderizador a través de last_frame_usec).
func _detail_frame_cost() -> float:
	var planet: Planet = _earth.get("planet")
	return planet.vegetation.tree_detail_renderer.last_frame_usec / 1000.0


## Vuelo sin capturas a varias velocidades: fps, coste por sistema y cuerpos de árbol cerca de
## la cámara (la geometría cercana solo existe donde el instancer ya ha creado el cuerpo).
##   godot --path . res://tests/vegetation/tree_walk_capture.tscn -- --flybench [--speeds=0,20,60]
func _fly_bench() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var speeds: Array[float] = [0.0, 20.0, 60.0]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--speeds="):
			speeds.clear()
			for s in arg.substr(9).split(","):
				speeds.append(float(s))
	var planet: Planet = _earth.get("planet")
	var detail := planet.vegetation.tree_detail_renderer
	# --drop-lods=0,1 quita de la librería los items de esas bandas (--keep=id los conserva);
	# --drop-lods=trees, los árboles con colisión (banda 4).
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--drop-lods="):
			var what := arg.substr(12).split(",")
			var keep := PackedStringArray()
			for a in OS.get_cmdline_user_args():
				if a.begins_with("--keep="):
					keep = a.substr(7).split(",")
			var lib := planet.voxel_instancer.library
			for id in planet.voxel_instancer.debug_get_instance_counts().keys():
				var item := lib.get_item(id) as VoxelInstanceLibraryMultiMeshItem
				if item == null or str(id) in keep:
					continue
				var is_tree: bool = item.collision_distance > 0.0
				if ("trees" in what and is_tree) or (str(item.lod_index) in what and not is_tree):
					lib.remove_item(id)
	var start_up := WALK_DIR.normalized()
	var frame := _local_frame(start_up)
	var heading := (frame.z).normalized()
	var axis := start_up.cross(heading).normalized()
	var radius: float = 30000.0
	var travelled := 0.0
	# --pingpong=250: ida y vuelta sobre los primeros 250 m (el bosque) en vez de en línea recta.
	var pingpong := 0.0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--pingpong="):
			pingpong = float(arg.substr(11))
	var holes_check := "--holes" in OS.get_cmdline_user_args()
	var created := [0]
	var on_enter := func(n: Node) -> void:
		if n is VoxelInstancerRigidBody:
			created[0] += 1
	planet.voxel_instancer.child_entered_tree.connect(on_enter)
	var rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	_move_camera(start_up, axis, 0.0, 30.0, deg_to_rad(-14.0), radius)
	await _settle(4.0)
	print("FLYBENCH_CONFIG size=%s scale=%.2f upscaler=%d msaa=%d weather=%s day=%.2f" % [
		get_window().size, get_viewport().scaling_3d_scale, get_viewport().scaling_3d_mode,
		get_viewport().msaa_3d, _earth.weather_controller.get_current_weather_name() if _earth.weather_controller else "off",
		_sun_ctrl.day_of_year])
	for speed in speeds:
		var duration := 12.0
		var elapsed := 0.0
		var frames: Array[float] = []
		var gpu: Array[float] = []
		var proc: Array[float] = []
		var phys: Array[float] = []
		var detail_ms: Array[float] = []
		var near_samples: Array[int] = []
		var draws: Array[float] = []
		var holes: Array[int] = []
		created[0] = 0
		var next_sample := 0.0
		var profile: bool = "--profile" in OS.get_cmdline_user_args()
		var move_dt := 0.0
		var last_draw := Time.get_ticks_usec()
		while elapsed < duration:
			var dt := get_process_delta_time()
			elapsed += dt
			# El fotograma que sigue a una comprobación de huecos es largo por la propia
			# comprobación: la cámara avanza como en el anterior para no falsear el resultado.
			move_dt = dt if not holes_check or move_dt == 0.0 or dt < move_dt * 2.0 else move_dt
			travelled += speed * move_dt
			var along := pingpong_f(travelled, pingpong) if pingpong > 0.0 else travelled
			_move_camera(start_up, axis, along, 30.0, deg_to_rad(-14.0), radius)
			await RenderingServer.frame_post_draw
			# El delta de simulación se ajusta al paso de física y puede recortar los picos.
			var now := Time.get_ticks_usec()
			var frame_ms := (now - last_draw) / 1000.0
			last_draw = now
			if elapsed < 1.0:
				created[0] = 0
				continue
			if profile and not DebugStats.profiling:
				DebugStats.profiling = true
			frames.append(frame_ms)
			gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
			proc.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
			phys.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
			draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
			detail_ms.append(detail.last_frame_usec / 1000.0)
			if elapsed >= next_sample:
				next_sample = elapsed + 0.5
				var eye := _camera.global_position
				var n := 0
				for child in planet.voxel_instancer.get_children():
					var body := child as VoxelInstancerRigidBody
					if body != null and body.global_position.distance_to(eye) < 140.0:
						n += 1
				near_samples.append(n)
				if holes_check:
					holes.append(_tree_holes(planet, eye))
		if "--items" in OS.get_cmdline_user_args():
			var counts: Dictionary = planet.voxel_instancer.debug_get_instance_counts()
			var lib := planet.voxel_instancer.library
			var lines := PackedStringArray()
			for id in counts:
				var item := lib.get_item(id) as VoxelInstanceLibraryMultiMeshItem
				var mesh_name := ""
				if item != null and item.get_mesh(0) != null:
					mesh_name = str(item.get_mesh(0).resource_name)
				var gen_info := ""
				if item != null and item.generator != null:
					var g := item.generator
					gen_info = " emit=%d dens=%.3f noise=%s snap=%s hide=%s" % [g.emit_mode, g.density,
						str(g.noise_graph != null or g.noise != null), str(g.snap_to_generator_sdf_enabled),
						str(item.hide_beyond_max_lod)]
				lines.append("%s(lod%d %s col=%.0f%s)=%d" % [id, item.lod_index if item else -1, mesh_name,
					item.collision_distance if item else -1.0, gen_info, counts[id]])
			print("ITEMS blocks=%s\n  %s" % [str(planet.voxel_instancer.debug_get_block_count()), "\n  ".join(lines)])
		if profile:
			DebugStats.profiling = false
			await get_tree().process_frame
			await get_tree().process_frame
		near_samples.sort()
		if holes_check:
			holes.sort()
			var total := 0
			for h in holes:
				total += h
			print("HOLES speed=%.0f samples=%d with_holes=%d total=%d max=%d" % [speed, holes.size(),
				holes.filter(func(h: int) -> bool: return h > 0).size(), total, holes[-1] if holes.size() else 0])
		var seconds := float(frames.reduce(func(a, b): return a + b, 0.0)) / 1000.0
		print("FLYBENCH speed=%.0f fps_med=%.0f fps_avg=%.1f frame_ms[med=%.1f p95=%.1f p99=%.1f max=%.1f] gpu_ms=%.1f process_ms[med=%.1f p95=%.1f] physics_ms[med=%.1f p95=%.1f] detail_ms[p95=%.2f] draws=%.0f bodies_created/s=%.0f bodies<140m[min=%d med=%d max=%d]" % [
			speed, 1000.0 / _pct(frames, 0.5), frames.size() / seconds, _pct(frames, 0.5),
			_pct(frames, 0.95), _pct(frames, 0.99), frames.max(), _pct(gpu, 0.5),
			_pct(proc, 0.5), _pct(proc, 0.95), _pct(phys, 0.5), _pct(phys, 0.95), _pct(detail_ms, 0.95),
			_pct(draws, 0.5), created[0] / seconds,
			near_samples[0], near_samples[near_samples.size() / 2], near_samples[-1]])


func pingpong_f(value: float, length: float) -> float:
	return length - absf(fmod(value, 2.0 * length) - length)


## Árboles sin geometría visible antes de entrar su impostor. Reproducir
## tree_lod_phase de tree_wind.gdshaderinc con la base del cuerpo.
func _tree_holes(planet: Planet, eye: Vector3) -> int:
	var detail := planet.vegetation.tree_detail_renderer
	var fades: Array = TreeDetailRenderer.LOD_FADES
	var spread: Array = TreeDetailRenderer.LOD_SPREAD
	var lods_at := {}
	for cells in detail._items.values():
		for slot in cells.cells:
			var mmi: MultiMeshInstance3D = cells.cells[slot]
			if not mmi.visible:
				continue
			var buffer := mmi.multimesh.buffer
			var xf := mmi.global_transform
			for i in range(0, buffer.size(), 12):
				var key := Vector3i(((xf * Vector3(buffer[i + 3], buffer[i + 7], buffer[i + 11])) * 10.0).round())
				lods_at[key] = int(lods_at.get(key, 0)) | (1 << (slot as Vector4i).w)
	var count := 0
	for child in planet.voxel_instancer.get_children():
		var body := child as VoxelInstancerRigidBody
		if body == null or detail.lod_meshes(body.get_library_item_id()).size() != 3:
			continue
		var d := body.global_position.distance_to(eye)
		var basis := body.global_basis
		var x := basis.x.dot(Vector3(17.23, 31.71, 11.39)) + basis.z.dot(Vector3(7.23, 5.67, 23.41))
		var phase := 4.0 * absf(x - floorf(x) - 0.5) - 1.0
		if d >= fades[2].x + phase * spread[2]:
			continue
		var mask := int(lods_at.get(Vector3i((body.global_position * 10.0).round()), 0))
		var shown := false
		for lod in 3:
			var start: float = 0.0 if lod == 0 else fades[lod - 1].x + phase * spread[lod - 1]
			if mask & (1 << lod) and d > start and d < fades[lod].y + phase * spread[lod]:
				shown = true
		if not shown:
			count += 1
	return count


func _pct(values: Array[float], q: float) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[mini(int(sorted.size() * q), sorted.size() - 1)]
