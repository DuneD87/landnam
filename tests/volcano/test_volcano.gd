extends Node3D
## godot --headless --path . res://tests/volcano/test_volcano.tscn
const Puddles = preload("res://scripts/planet/volcano/lava_puddles.gd")
const Field = preload("res://scripts/planet/volcano/lava_field.gd")
const Volcano = preload("res://scripts/planet/volcano/volcano.gd")
const FOCUS := Vector4(0, 30000, 0, 3200)
const SIZE := FOCUS.w * PlanetRelief.CONE_FRACTION
var failures := 0

class TestPlanet extends Planet:
	var sdf := 0.0
	var slope_normal := Vector3.ZERO
	func get_ground_sdf(pos: Vector3) -> float:
		return sdf + slope_normal.dot(pos - Vector3(0, 0, 440))


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_channels()
	var terrain := VoxelLodTerrain.new()
	var planet := TestPlanet.new(terrain)
	planet.radius = 30000.0
	planet.shader_material = ShaderMaterial.new()
	planet._setup_volcanoes()
	check(not terrain.has_node("Volcanoes"), "Planeta sin calderas")
	planet.climate.volcanic.append(FOCUS)
	planet.climate.vents.append(400.0)
	planet._setup_volcanoes()
	planet._setup_volcanoes()
	var v: Volcano = terrain.get_node("Volcanoes/Volcano1")
	check(terrain.get_node("Volcanoes").get_child_count() == 1, "Sin duplicar al recargar")
	v.set_physics_process(false)
	var group := v.get_parent()
	terrain.remove_child(group)
	add_child(group)
	v.position = Vector3.ZERO
	v._init_eruption()
	_test_impacts(v)
	await _test_slope(v, planet)
	var player := await _make_player()
	_test_puddles(v, player)
	var hp := player.health_component
	GameManager.player = player
	GameManager.current_state = GameManager.State.PLAYING

	# El origen del cuerpo está en los pies.
	player.position = Vector3.DOWN * 0.5
	v._physics_process(0.01)
	check(hp.health == 84, "Contacto con el lago")
	v._physics_process(0.2)
	check(hp.health == 84, "Sin daño por fotograma")
	v._physics_process(0.31)
	check(hp.health == 68, "Daño periódico")
	planet.sdf = -9.0
	check(not v._touches_lava(player), "Galería bajo la caldera")
	planet.sdf = 0.0
	player.position = Vector3.UP * 5.0
	check(not v._touches_lava(player), "Sobre el lago")
	player.position = Vector3(v._pool_radius * 0.95, -2.0, 0)
	check(not v._touches_lava(player), "Sin quemaduras sobre el labio hundido")
	player.position.y = -20.0
	check(v._touches_lava(player), "Contacto en el labio")
	var c := Field.channel(FOCUS, 1, 0.3)
	var d := SIZE * 0.3 * v._lake_level / planet.radius
	player.position = Vector3(c.x * d, 0, c.y * d)
	check(v._touches_lava(player), "Cauce bajo los pies")
	planet.sdf = 4.0
	check(not v._touches_lava(player), "Plataforma sobre la colada")
	planet.sdf = 0.0
	player.free_flight_enabled = true
	v._physics_process(0.6)
	check(hp.health == 68, "Protección en vuelo libre")
	player.free_flight_enabled = false

	# La roca atraviesa al jugador en un solo paso. Ni el destello ni la
	# cola pueden repetir el impacto o dañar a quien pasa al lado.
	player.position = Vector3.ZERO
	v._bombs.clear()
	var b := Volcano.Bomb.new()
	b.velocity = Vector3.RIGHT * 80.0
	b.spin = Vector3.UP
	b.start = Vector3(-4, 1, 0)
	b.radius = 1.5
	v._bombs.append(b)
	check(not v._hits_player(player, Vector3(-4,1,3), Vector3(4,1,3), 1.5), "Fallo lateral")
	v._step(0.1, player)
	check(hp.health == 23 and v._rocks.visible_instance_count == 0, "Impacto directo")
	v._step(0.1, player)
	check(hp.health == 23 and v._embers.visible_instance_count > 0, "Un golpe por roca")
	v._step(0.8, player)
	check(v._bombs.is_empty(), "Retirada tras el destello")

	# El mismo suelo de la prueba sirve de cubierta sobre la cápsula.
	player.position = Vector3.DOWN * 3.0
	var falling := Volcano.Bomb.new()
	falling.start = Vector3.UP
	falling.velocity = Vector3.DOWN * 60.0
	falling.spin = Vector3.UP
	falling.radius = 1.5
	v._bombs.append(falling)
	v._step(0.06, player)
	check(hp.health == 23 and falling.impact_time > 0, "La roca se detiene en el techo")
	v._step(0.8, player)
	v._rng.seed = 123
	player.position = Vector3.RIGHT * 600
	v._physics_process(0.1)
	for i in 10:
		v._burst(false)
	check(v._bombs.size() == Volcano.MAX_BOMBS, "Límite de rocas")
	var headings := {}
	for bomb in v._bombs:
		var vel: Vector3 = bomb.velocity
		headings[Vector2(vel.x, vel.z).angle()] = true
		check(bomb.at(vel.y / v._gravity, v._gravity).y > 80, "Altura balística")
	check(headings.size() == Volcano.MAX_BOMBS, "Direcciones diferentes")
	v._scorch(Vector3(0, 0, 440), 3.0)
	player.position = Vector3.RIGHT * 5000
	v._physics_process(0.1)
	check(v._bombs.is_empty() and v._embers.visible_instance_count == 0, "Pausa a distancia")
	for impact in v._impacts:
		check(not impact.visible, "Sin ceniza activa al alejarse")
	GameManager.player = null
	GameManager.current_state = GameManager.State.MENU
	v.get_parent().free()
	terrain.free()
	planet.free()
	print("VOLCANO: %d failures" % failures)
	get_tree().quit(1 if failures else 0)


func _test_puddles(v: Volcano, player: PlayerController) -> void:
	var gen := VoxelGeneratorGraph.new()
	var f := gen.get_main_function()
	var sphere := f.create_node(VoxelGraphFunction.NODE_SDF_SPHERE, Vector2.ZERO)
	f.set_node_default_input_by_name(sphere, "radius", 30320.0)
	var inputs := [VoxelGraphFunction.NODE_INPUT_X, VoxelGraphFunction.NODE_INPUT_Y, VoxelGraphFunction.NODE_INPUT_Z]
	for i in inputs.size():
		f.add_connection(f.create_node(inputs[i], Vector2.ZERO), 0, sphere, i)
	var output := f.create_node(VoxelGraphFunction.NODE_OUTPUT_SDF, Vector2.ZERO)
	f.add_connection(sphere, 0, output, 0)
	gen.compile()
	var origin := Transform3D(Field.frame(Vector3.UP), Vector3.UP * v._lake_level)
	var other := Puddles.new()
	var ponds := v._puddles
	ponds.build(gen, origin, FOCUS, 400.0)
	other.build(gen, origin, FOCUS, 400.0)
	check(not ponds.pools.is_empty() and ponds.pools.size() == other.pools.size(), "Charcos reproducibles")
	for i in ponds.pools.size():
		var pond := ponds.pools[i]
		var point := pond.frame.origin
		var axis := (origin * point).normalized()
		check(pond.frame == other.pools[i].frame and pond.shore == other.pools[i].shore, "Mismo lugar y contorno al volver")
		check(axis.dot(origin.basis * pond.frame.basis.y) > 0.99999, "El charco queda horizontal")
		check(ponds.contains(point) and not ponds.contains(point + pond.frame.basis.y * 0.4), "Contacto solo bajo la superficie")
		var shore := pond.shore[0]
		var edge := pond.frame.basis * Vector3(shore.x, 0, shore.y)
		var at_edge := point + pond.frame.basis.y * pond.heights[0]
		check(ponds.contains(at_edge + edge * 0.95) and not ponds.contains(at_edge + edge * 1.05), "Borde del polígono")
		# Punto interior del triángulo entre el núcleo y la orilla.
		var next := pond.shore[1]
		var side := pond.frame.basis * Vector3(next.x, 0, next.y)
		var sample := point + (edge * Puddles.CORE + edge + side * Puddles.CORE) / 3.0
		sample += pond.frame.basis.y * pond.heights[0] / 3.0
		check(ponds.contains(sample) and not ponds.contains(sample + axis * 0.15), "Cota de la lava")
		check(not Field.burns(FOCUS, Vector2(axis.x, axis.z) * 30000.0, SIZE), "Fuera del cauce")
	other.free()
	if not ponds.pools.is_empty():
		var pond := ponds.pools[0]
		player.position = pond.frame.origin - pond.frame.basis.y * 0.2
		check(v._touches_lava(player), "El charco quema al pisarlo")
		var previous := v._next_impact
		v._scorch(player.position, 2.0)
		check(previous == v._next_impact, "No depositar ceniza dentro del charco")
		player.position += pond.frame.basis.y * 2.0
		check(not v._touches_lava(player), "Sin quemar al saltar por encima")
		player.position = Vector3.ZERO


func _test_impacts(v: Volcano) -> void:
	v._scorch(Vector3.DOWN, 2.0)
	var c := Field.channel(FOCUS, 0, 0.3)
	var d := SIZE * 0.3 * v._lake_level / v._planet.radius
	v._scorch(Vector3(c.x * d, 0, c.y * d), 2.0)
	check(v._impacts.is_empty(), "El lago y las coladas quedan limpios")

	var b := Volcano.Bomb.new()
	b.start = Vector3(0, 2, 440)
	b.velocity = Vector3.DOWN * 2.0
	b.spin = Vector3.UP
	b.radius = 1.5
	v._bombs.append(b)
	v._step(0.3, null)
	check(v._impacts.size() == 1, "Marca al caer en roca firme")
	var first := v._impacts[0]
	check(first.visible and first._cloud.visible, "Nube de ceniza al golpear")
	check(first._slag.multimesh.visible_instance_count > 0, "Restos de basalto en el punto de impacto")
	v._step(1.0, null)
	check(v._impacts.size() == 1 and first._slag.get_instance_shader_parameter("age") > 0.0, "Enfriamiento tras el golpe")
	v._step(15.0, null)
	check(first.visible and not first._cloud.visible, "La ceniza queda tras apagarse las chispas")
	v._step(5.0, null)
	check(not first.visible, "Retirada de la huella")
	for i in Volcano.MAX_IMPACTS:
		v._scorch(Vector3(i, 0, 440), 3.0)
	check(v._impacts.size() == Volcano.MAX_IMPACTS, "Límite de huellas")
	check(first.visible and first._cloud.visible and first.age == 0.0, "Reutilización")
	check(first._cloud.multimesh == v._impacts[1]._cloud.multimesh, "Partículas compartidas")


## Una ladera sin colisionador reproduce el caso de la cámara lejana.
## La marca y el centro de cada fragmento deben seguir el plano inclinado.
func _test_slope(v: Volcano, planet: TestPlanet) -> void:
	var normal := Vector3(0.75, 0.65, 0.21).normalized()
	planet.slope_normal = normal
	var b := Volcano.Bomb.new()
	b.radius = 2.0
	b.velocity = Vector3(2,-3,8)
	var center := Vector3(0, 0, 440)
	b.position = center + normal * b.radius
	var index := v._next_impact
	v._ground_impact(b)
	var impact := v._impacts[index]
	check(impact.position.distance_to(center) < 0.001, "Contacto con la ladera")
	check(impact.basis.y.normalized().dot(normal) > 0.999, "Huella tangente a la ladera")
	check(impact.basis.x.normalized().dot(b.velocity.slide(normal).normalized()) > 0.999, "Dirección de las esquirlas")
	check(impact._mark.texture_emission == null, "La ceniza del suelo no emite luz")
	var batch := impact._slag.multimesh
	check(batch.visible_instance_count == batch.instance_count, "Fragmentos del impacto")
	for j in batch.visible_instance_count:
		var point := impact._slag.to_global(batch.get_instance_transform(j).origin)
		check(absf(planet.get_ground_sdf(point)) < 0.003, "Cada piedra se apoya en la pendiente")
	planet.slope_normal = Vector3.ZERO

	# Con la colisión disponible, el plano físico debe prevalecer sobre el
	# generador, por ejemplo si el jugador ha excavado en la ladera.
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40, 1, 40)
	shape.shape = box
	body.add_child(shape)
	body.transform = Transform3D(Basis(Quaternion(Vector3.UP, normal)), center - normal * 0.5)
	add_child(body)
	await get_tree().physics_frame
	index = v._next_impact
	v._ground_impact(b)
	impact = v._impacts[index]
	check(impact.basis.y.normalized().dot(normal) > 0.999, "Normal del colisionador en la pendiente")
	batch = impact._slag.multimesh
	check(batch.visible_instance_count == batch.instance_count, "Sin perder piedras sobre el colisionador")
	for j in batch.visible_instance_count:
		var point := impact._slag.to_global(batch.get_instance_transform(j).origin)
		check(absf(normal.dot(point - center)) < 0.01, "Piedra colocada sobre la superficie física")
	body.queue_free()


func _make_player() -> PlayerController:
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	floor_shape.shape = BoxShape3D.new()
	floor_body.add_child(floor_shape)
	floor_body.position.y = -0.5
	add_child(floor_body)
	var body := CharacterBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = CapsuleShape3D.new()
	shape.position.y = 1.0
	body.add_child(shape)
	add_child(body)
	await get_tree().physics_frame
	body.velocity = Vector3.DOWN
	body.move_and_slide()
	check(body.is_on_floor(), "Jugador de prueba en suelo firme")
	body.set_script(PlayerController)
	var player := body as PlayerController
	player.process_mode = Node.PROCESS_MODE_DISABLED
	player.collision_shape = shape
	player.health_component = HealthComponent.new()
	player.add_child(player.health_component)
	return player


func _test_channels() -> void:
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/planet/planet_earth.json"))
	var climate := ClimateField.new(cfg.climate_settings, cfg.terrain_settings.radius)
	for focus in climate.volcanic:
		var size := focus.w * PlanetRelief.CONE_FRACTION
		for arm in Field.ARMS:
			var prev := INF
			for i in range(14, 51):
				var u := i * 0.01
				var c := Field.channel(focus, arm, u)
				var p := Vector2(c.x, c.y) * size * u
				var h := Field.carve(focus, 400, p, u, 500)
				check(h < prev, "Descenso hacia la falda")
				prev = h
				if c.w > 0.5:
					check(Field.burns(focus, p, size), "Centro del cauce caliente")
				check(not Field.burns(focus, p + Vector2(c.y,-c.x) * 55, size), "Orilla segura")
			var cold := Field.channel(focus, arm, 0.78)
			check(not Field.burns(focus, Vector2(cold.x, cold.y) * size * 0.78, size), "Extremo frío")
