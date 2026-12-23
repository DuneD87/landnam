extends Node3D

## godot --headless --path . res://tests/monsters/test_minion_boarding.tscn
## El esbirro con su presa en la cubierta de un barco: llega al casco, trepa, remonta la borda y queda
## de pie a bordo. Desde tierra (de pie junto al casco) y desde el agua (nadando hacia él, con un mar
## plano: un material sin olas).

class SeaData extends RefCounted:
	var has_water := false
	var radius := 100000.0
	var water_radius := 0.0

	func is_sea_blocked(_point: Vector3) -> bool:
		return false

class FlatSea extends RefCounted:
	var quadtree_material: ShaderMaterial
	var mesh_manager: QuadTreeMeshManager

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


func _planet() -> Node3D:
	var planet_script := GDScript.new()
	planet_script.source_code = "extends Node3D\nvar planet = null\nvar gravity_strength := 9.8\n" \
		+ "var water_sphere = null\nvar world_map = null\nvar global_pos := Vector3(0, -100000, 0)\n" \
		+ "func get_gravity_direction(_p: Vector3) -> Vector3:\n\treturn Vector3.DOWN\n"
	planet_script.reload()
	var planet := Node3D.new()
	planet.set_script(planet_script)
	planet.set(&"planet", SeaData.new())
	var sea := FlatSea.new()
	sea.quadtree_material = ShaderMaterial.new()
	var shader := Shader.new()
	# Mar en calma: las olas sin altura.
	shader.code = "shader_type spatial; uniform float water_time = 0.0; uniform float wave_speed = 1.0;" \
		+ " uniform float wave_amplitude = 0.0; uniform float wave_steepness = 0.0;" \
		+ " uniform float wave_base_length = 40.0;"
	sea.quadtree_material.shader = shader
	for param in ["water_time", "wave_speed", "wave_amplitude", "wave_steepness", "wave_base_length"]:
		sea.quadtree_material.set_shader_parameter(param, 1.0 if param == "wave_speed" else (40.0 if param == "wave_base_length" else 0.0))
	sea.mesh_manager = QuadTreeMeshManager.new()
	sea.mesh_manager.default_material = sea.quadtree_material
	planet.set(&"water_sphere", sea)
	add_child(planet)
	planet.global_position = Vector3(0, -100000, 0)
	return planet


## Casco macizo de [size] bloques con la esquina en [origin], quieto (congelado).
func _hull(planet: Node3D, origin: Vector3, size: Vector3i) -> DynamicGridBody:
	var grid := GridManager.create_grid_exact(planet, origin, Basis.IDENTITY, 1.0)
	grid.begin_bulk_edit()
	for x in size.x:
		for y in size.y:
			for z in size.z:
				var cell := Vector3i(x, y, z)
				grid.place_block(cell, BlockDatabase.get_block(0).for_material("wood"), Basis.IDENTITY,
					Transform3D(Basis.IDENTITY, grid.grid_to_world(cell)), "wood")
	grid.end_bulk_edit()
	var dynamic: DynamicPlanetGrid = GridManager.convert_to_dynamic(grid.grid_id)[0]
	var body := dynamic._body
	body.set_physics_process(false)
	body.freeze = true
	return body


func _ground(top: float) -> StaticBody3D:
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	shape.shape = box
	ground.add_child(shape)
	add_child(ground)
	ground.global_position = Vector3(0, top - 0.5, 0)
	return ground


func _run() -> void:
	var planet := _planet()
	var land := _ground(0.0)
	await _scenario(planet, Vector3(0, 0, 0), 3.0, Vector3(-3.0, 0.05, 0.0), "desde tierra")
	GridManager.clear_all()
	land.free()
	# Mar: la superficie en y = 0, fondo a 6 m, el casco calando 1,5 m.
	(planet.get(&"planet") as SeaData).has_water = true
	_ground(-6.0)
	await _scenario(planet, Vector3(40, -1.5, 0), 1.5, Vector3(28.0, -0.6, 0.0), "desde el agua")
	GridManager.clear_all()
	GridManager.clear_all()
	# Asomada a la borda: a su alcance en plano (el zarpazo llega a 1,7 m), tiene que trepar igual.
	await _scenario(planet, Vector3(40, -1.5, 0), 1.5, Vector3(28.0, -0.6, 0.0), "con la presa en la borda", "",
		Vector3(-2.0, 0, 0))
	await _check_blood_pool(planet)
	if GridBlueprint.exists("barco_01"):
		await _scenario(planet, Vector3(80, -1.5, 0), NAN, Vector3(66.0, -0.6, 12.0), "barco_01", "barco_01")
	print("BOARDING: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)


## El charco de sangre (el del compañero que se lleva un esbirro) se abre en la superficie y crece.
func _check_blood_pool(planet: Node3D) -> void:
	var pool := WaterBloodPool.spawn(planet, Vector3(10, -0.8, 10))
	if SettingsManager.gore_level() == SettingsManager.GORE_OFF:
		check(pool == null, "sin gore no hay charco")
		return
	await get_tree().process_frame
	var first := pool.global_basis.get_scale().x
	for i in 30:
		await get_tree().process_frame
	check(absf(pool.global_position.y - WaterBloodPool.LIFT) < 0.05, "el charco queda en la superficie (y %.2f)" % pool.global_position.y)
	check(pool.global_basis.get_scale().x > first, "y crece (%.2f → %.2f m)" % [first, pool.global_basis.get_scale().x])
	pool.queue_free()


func _scenario(planet: Node3D, hull_at: Vector3, deck_y: float, start: Vector3, label: String,
		blueprint := "", prey_offset := Vector3.ZERO) -> void:
	var body: DynamicGridBody
	if blueprint != "":
		var grids := GridBlueprint.instantiate(GridBlueprint.load_from_disk(blueprint), planet, hull_at, Basis.IDENTITY)
		body = (grids[0] as DynamicPlanetGrid)._body
		body.set_physics_process(false)
		body.freeze = true
	else:
		body = _hull(planet, hull_at, Vector3i(5, 3, 8))
	await get_tree().physics_frame
	await get_tree().physics_frame
	var bounds := body.get_hull_bounds()
	var prey := Node3D.new()
	add_child(prey)
	prey.global_position = body.global_transform * (bounds["pos"] as Vector3) + prey_offset
	if is_nan(deck_y):
		var q := PhysicsRayQueryParameters3D.create(prey.global_position + Vector3.UP * 20.0, prey.global_position - Vector3.UP * 20.0)
		deck_y = (get_world_3d().direct_space_state.intersect_ray(q).position as Vector3).y
		print("casco ", bounds, " cubierta en y ", deck_y)
	prey.global_position.y = deck_y
	var minion := (load(Minion.SCENE_PATH) as PackedScene).instantiate() as Minion
	add_child(minion)
	minion.planet = planet
	minion.perception.set_physics_process(false)
	minion.global_position = start + Vector3(0, 0, prey.global_position.z)
	minion.hunt(prey)
	var climbed := false
	var boarded := false
	var t := 0.0
	var last_state := -1
	while t < 20.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		if minion._climb != last_state:
			last_state = minion._climb
			print("%.2f s: modo %d en %s" % [t, minion._climb, minion.global_position])
		climbed = climbed or minion._climb == Minion.Climb.CLIMB
		if minion._deck != null and minion._climb == Minion.Climb.NONE:
			boarded = true
			break
		if int(t * 60.0) % 60 == 0:
			print("  %.1f s: pos %s nada %s estado %s boat %s approach %s ataca %s" % [t, minion.global_position,
				minion.movement.is_swimming, minion.ai_controller.get_current_state(), minion._target_boat,
				minion._approach, minion.ai_controller.is_attacking])
	check(climbed, "%s: se agarra al casco" % label)
	check(boarded, "%s: remonta la borda y queda a bordo (en %.1f s, a %s)" % [label, t, minion.global_position])
	check(minion.global_position.y > deck_y - 0.2, "%s: de pie en cubierta (y %.2f)" % [label, minion.global_position.y])
	minion.queue_free()
	prey.queue_free()
