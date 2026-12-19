extends Node3D

## godot --headless --path . res://tests/monsters/test_obsidian_terror.tscn
## El primer jefe y lo que guarda: los dos niveles de cuevas y sus bajadas (CaveLevels contra el grafo
## del terreno), el sello de obsidiana y el Terror Alado (clips, tamaño, persecución, ataques y la onda
## del golpe doble).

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


func _run() -> void:
	_caves()
	await _seal()
	await _boss()
	print("OBSIDIAN: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)


# --- Cuevas -------------------------------------------------------------------------------------------

var _gen: VoxelGeneratorGraph
var _ground
var _buf: VoxelBuffer


func _sdf(g, p: Vector3) -> float:
	g.generate_block(_buf, Vector3i(p.round()), 0)
	return _buf.get_voxel_f(0, 0, 0, VoxelBuffer.CHANNEL_SDF)


func _surface(dir: Vector3) -> float:
	var lo := 29000.0
	var hi := 31500.0
	for i in 22:
		var mid := (lo + hi) * 0.5
		if _sdf(_ground, dir * mid) > 0.0:
			hi = mid
		else:
			lo = mid
	return (lo + hi) * 0.5


func _caves() -> void:
	_gen = load("res://data/graph_functions/earth_terrain_v2.tres")
	_gen.set_sdf_clip_threshold(1e9)
	var compiled: Dictionary = _gen.compile()
	check(compiled.get("success", false), "el grafo del terreno compila con los dos niveles (%s)" % compiled.get("message", ""))
	_ground = WorldMapBaker._ground_only_generator(_gen.duplicate(false))
	_ground.set_sdf_clip_threshold(1e9)
	_buf = VoxelBuffer.new()
	_buf.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
	_buf.create(1, 1, 1)
	check(is_equal_approx(CaveLevels.descent_profile(0.0), 0.0) and is_equal_approx(CaveLevels.descent_profile(1.0), 1.0)
		and is_equal_approx(CaveLevels.descent_profile(0.42), CaveLevels.HALL_FRACTION),
		"perfil de la bajada: arriba, sala llana a %.0f %% y abajo" % (CaveLevels.HALL_FRACTION * 100.0))
	check(CaveLevels.hall_amount(0.42) > 0.99 and CaveLevels.hall_amount(CaveLevels.SEAL_U) < 0.01,
		"la sala acaba antes del sello")
	# Una bajada con galería que llega abajo, en la zona de prueba de la sonda.
	var start := Vector3.INF
	var t0 := Time.get_ticks_msec()
	for i in 100:
		for j in 200:
			var la := deg_to_rad(30.0 + i * 0.2)
			var lo := deg_to_rad(-20.0 + j * 0.2)
			var p := Vector3(cos(la) * cos(lo), sin(la), cos(la) * sin(lo)) * 30000.0
			var u := CaveLevels.descent_u(p)
			if u > 0.06 and u < 0.14 and CaveLevels.gallery_distance(p) < 10.0 \
					and not CaveLevels.trace_down(p, 0.95, 900.0).is_empty():
				start = p
				break
		if start.is_finite():
			break
	check(start.is_finite(), "hay una bajada que llega al nivel 2 en la zona de prueba (%d ms)" % (Time.get_ticks_msec() - t0))
	if not start.is_finite():
		return
	var seal := CaveLevels.trace_down(start, CaveLevels.SEAL_U)
	check(not seal.is_empty(), "se encuentra el sitio del sello siguiendo la galería (%.0f m)" % seal.get("walked", -1.0))
	if seal.is_empty():
		return
	var point: Vector3 = seal.point
	var f := CaveLevels.fields(point)
	var dir := point.normalized()
	var surface := _surface(dir)
	check(_sdf(_gen, dir * (surface - float(f.c1))) > 2.0, "en el eje de la galería, donde va el sello, hay aire")
	check(CaveLevels.gallery_distance(point) < 2.0, "el sello cae en el eje de la galería (%.1f m)" % CaveLevels.gallery_distance(point))
	# La sala, rampa arriba: a cuántos metros depende de lo empinada que sea la bajada (u no baja igual
	# de deprisa en todas), pero nunca lejos del sello.
	var hall_at := -1.0
	var hf := {}
	for s in range(10, 61, 5):
		var hall := CaveLevels.snap_to_axis((point - (seal.dir as Vector3) * float(s)).normalized() * point.length())
		hf = CaveLevels.fields(hall)
		if hf.hall > 0.5:
			hall_at = float(s)
			break
	check(hall_at > 0.0, "la sala está a menos de 60 m rampa arriba del sello (a %.0f m, u %.2f)" % [hall_at, hf.u])
	# Abajo: el fondo se funde con el nivel 2, sin roca entre las dos galerías.
	var deep := CaveLevels.trace_down(start, 0.95, 900.0)
	var dp: Vector3 = deep.point
	var df := CaveLevels.fields(dp)
	var ddir := dp.normalized()
	var dsurf := _surface(ddir)
	var solid := 0
	var d := float(df.c1)
	while d <= float(df.c2):
		if _sdf(_gen, ddir * (dsurf - d)) < 0.0:
			solid += 1
		d += 1.0
	check(solid == 0, "al fondo de la bajada la galería se abre al nivel 2 (%d m de roca entre %.0f y %.0f m)" % [solid, df.c1, df.c2])
	# Fuera de toda bajada, los dos niveles están separados por roca.
	var away := Vector3.INF
	for k in 400:
		var p := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized() * 30000.0
		if CaveLevels.descent_u(p) <= 0.0 and CaveLevels.fields(p).m <= 0.0:
			var a := CaveLevels.snap_to_axis(p)
			if CaveLevels.gallery_distance(a) < 1.0 and CaveLevels.descent_u(a) <= 0.0 and CaveLevels.fields(a).m <= 0.0:
				away = a
				break
	if away.is_finite():
		var af := CaveLevels.fields(away)
		var adir := away.normalized()
		var asurf := _surface(adir)
		var mid := (float(af.c1) + float(af.c2)) * 0.5
		check(_sdf(_gen, adir * (asurf - float(af.c1))) > 0.0 and _sdf(_gen, adir * (asurf - float(af.c2))) > 0.0
			and _sdf(_gen, adir * (asurf - mid)) < 0.0,
			"fuera de las bajadas: galería a %.0f m, roca a %.0f m y galería del nivel 2 a %.0f m" % [af.c1, mid, af.c2])


# --- Sello --------------------------------------------------------------------------------------------

func _seal() -> void:
	var seal := ObsidianSeal.new()
	add_child(seal)
	await get_tree().process_frame
	var rocks := seal.find_children("*", "ProceduralRock", true, false)
	check(rocks.size() > 10, "el sello tiene la losa y sus cristales (%d piezas)" % rocks.size())
	var shape := seal.find_children("*", "CollisionShape3D", false, false)
	check(not shape.is_empty() and not (shape[0] as CollisionShape3D).disabled, "el sello cierra el paso (colisión)")
	seal.shatter()
	check(seal.is_broken() and (shape[0] as CollisionShape3D).disabled, "al romperse deja de cerrar el paso")
	var shards := 0
	for c in get_children():
		if c is RigidBody3D:
			shards += 1
	check(shards == ObsidianSeal.SHARDS, "cae en %d pedazos" % shards)
	for c in get_children():
		if c is RigidBody3D:
			c.queue_free()


# --- El jefe ------------------------------------------------------------------------------------------

func _planet() -> Node3D:
	var planet_script := GDScript.new()
	planet_script.source_code = "extends Node3D\nvar planet = null\nvar gravity_strength := 9.8\n" \
		+ "var water_sphere = null\nvar world_map = null\n" \
		+ "func get_gravity_direction(_p: Vector3) -> Vector3:\n\treturn Vector3.DOWN\n"
	planet_script.reload()
	var planet := Node3D.new()
	planet.set_script(planet_script)
	add_child(planet)
	planet.global_position = Vector3(0, -100000, 0)
	return planet


func _boss() -> void:
	var planet := _planet()
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	shape.shape = box
	ground.add_child(shape)
	add_child(ground)
	ground.global_position = Vector3(0, -0.5, 0)

	var boss := (load(ObsidianTerror.SCENE_PATH) as PackedScene).instantiate() as ObsidianTerror
	add_child(boss)
	boss.planet = planet
	boss.global_position = Vector3(0, 0.05, 0)
	var player := boss._anim_player()
	check(player != null, "tiene AnimationPlayer")
	for clip in [&"idle", &"walk", &"run", &"claw_right", &"jump_slam", &"hurt", &"death"]:
		check(player.has_animation(clip), "tiene el clip %s" % clip)
	check(player.get_animation(&"death").length > ObsidianTerror.DEATH_TIME + 0.5,
		"la muerte es la del modelo, no la de reserva (%.2f s)" % player.get_animation(&"death").length)
	check(boss._combat.profile.stagger_anims.has(&"hurt")
		and absf(boss._combat.profile.stagger_time - player.get_animation(&"hurt").length) < 0.4,
		"el tambaleo hace el clip hurt y dura lo que él (%.2f s)" % boss._combat.profile.stagger_time)
	for clip in ObsidianTerror.LOOPS:
		check(player.get_animation(clip).loop_mode == Animation.LOOP_LINEAR, "%s en bucle" % clip)
	var skel := boss.get_skeleton()
	var head_y := (skel.global_transform * skel.get_bone_global_pose(skel.find_bone("head")).origin).y
	check(head_y > 3.0 and head_y < 4.5, "mide lo de un jefe: la cabeza a %.1f m" % head_y)
	check(boss.health_component.max_health >= 600.0, "vida de jefe (%.0f)" % boss.health_component.max_health)

	# Persigue y ataca.
	boss.perception.set_physics_process(false)
	var prey := Node3D.new()
	add_child(prey)
	prey.global_position = Vector3(0, 0, 16)
	boss.hunt(prey)
	var attacked: StringName = &""
	var closest := INF
	var t := 0.0
	while t < 14.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		closest = minf(closest, boss.global_position.distance_to(prey.global_position))
		if boss._combat.runner != null and boss._combat.runner.attack != null:
			attacked = boss._combat.runner.attack.id
			break
	check(attacked != &"", "va a por la presa y la ataca (en %.1f s con %s, a %.1f m)" % [t, attacked, closest])

	# La onda del golpe doble: una vez por salto.
	if boss._combat.runner.attack != null:
		boss._combat.runner.cancel()
	var slam: CreatureAttack = null
	for a in boss._combat.profile.attacks:
		if a.id == ObsidianTerror.SLAM_ID:
			slam = a
	check(slam != null, "tiene el golpe doble")
	if slam != null:
		var waves := 0
		boss._combat.runner.start(slam)
		var elapsed := 0.0
		var was_done := false
		while elapsed < 3.0 and boss._combat.runner.attack != null:
			await get_tree().physics_frame
			elapsed += get_physics_process_delta_time()
			if boss._slam_done and not was_done:
				waves += 1
			was_done = boss._slam_done
		check(waves == 1, "el golpe doble suelta una onda al tocar el suelo (%d)" % waves)
	boss.queue_free()
