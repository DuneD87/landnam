class_name BuildingCommands
extends ConsoleCommandGroup

## Construcciones y barcos: gratis, ya hechos, dañarlos y por qué se sostienen, se retiran o se ven así.

## Alcance (m) del rayo de puntería de damage y anchors.
const AIM_REACH := 40.0
var _grid_inspector: GridInspector


func _register() -> void:
	_add("freebuild", "freebuild [on|off]", "CON_HELP_FREEBUILD", _cmd_freebuild)
	_add("boat", "boat [blueprint] [distance]", "CON_HELP_BOAT",
		_cmd_boat, 0, func() -> PackedStringArray: return PackedStringArray(GridBlueprint.list_names()))
	_add("grids", "grids", "CON_HELP_GRIDS", _cmd_grids)
	_add("gridshapes", "gridshapes [on|off]", "CON_HELP_GRIDSHAPES", _cmd_gridshapes)
	_add("damage", "damage [joules]", "CON_HELP_DAMAGE", _cmd_damage)
	_add("anchors", "anchors [distance]", "CON_HELP_ANCHORS", _cmd_anchors)
	_add("derelicts", "derelicts", "CON_HELP_DERELICTS", _cmd_derelicts)
	_add("relief", "relief [debug|probe|gain <x>|cos <x>]", "CON_HELP_RELIEF",
		_cmd_relief, 0, _words(["debug", "probe", "gain", "cos"]))


## Construir gratis: bloques, colocables y blueprints no gastan nada (ni devuelven al quitarlos).
func _cmd_freebuild(args: PackedStringArray) -> String:
	BuildingSystem.free_build = _switch(args, BuildingSystem.free_build)
	return paint(COLOR_OK, tr("CON_FREEBUILD") % _on_off(BuildingSystem.free_build))


## Un barco guardado (blueprint) ya hecho y gratis, flotando delante: su popa a [distance] m (8 por
## defecto) por donde mira la cámara y la proa hacia allí, como al colocarlo. Sin nombre, la lista.
func _cmd_boat(args: PackedStringArray) -> String:
	var names := GridBlueprint.list_names()
	if args.is_empty():
		return paint(COLOR_INFO, tr("CON_BOAT_LIST") % ", ".join(names))
	var player := _get_planet_player()
	if player == null:
		return paint(COLOR_ERR, tr("CON_NO_PLAYER_PLANET"))
	var bp_name := args[0]
	if not GridBlueprint.exists(bp_name):
		return paint(COLOR_ERR, tr("CON_BOAT_UNKNOWN") % [bp_name, ", ".join(names)])
	var data := GridBlueprint.load_from_disk(bp_name)
	if data.is_empty():
		return paint(COLOR_ERR, tr("GRID_CANT_READ") % bp_name)
	var planet := player.planet
	if not planet.planet.has_water:
		return paint(COLOR_ERR, tr("CON_BOAT_NO_WATER"))
	# Siempre suelto (un barco), aunque se guardara fijo.
	data = data.duplicate()
	data["dynamic"] = true
	var size := GridBlueprint.get_size(data)
	var gap := clampf(args[1].to_float(), 0.0, 300.0) if args.size() >= 2 and args[1].is_valid_float() else 8.0
	var up := -player.gravity_direction.normalized()
	var forward := _facing(player, up)
	var center: Vector3 = planet.global_position
	var sea: float = planet.planet.radius - planet.planet.water_radius
	var guess := player.global_position + forward * (gap + size.z * 0.5)
	var surface := center + (guess - center).normalized() * sea
	up = (surface - center).normalized()
	forward = (forward - up * forward.dot(up)).normalized()
	var right := up.cross(forward).normalized()
	# Que quepa la quilla: nada (terreno, otro barco) por encima de lo que cala a lo sumo (media altura).
	var query := PhysicsRayQueryParameters3D.create(surface + up * 3.0, surface - up * maxf(size.y * 0.5, 1.0))
	query.collision_mask = PhysicsLayers.WORLD
	if not player.get_world_3d().direct_space_state.intersect_ray(query).is_empty():
		return paint(COLOR_ERR, tr("CON_BOAT_NO_WATER"))
	# Un poco por encima del agua: cae y se asienta a su calado.
	var origin := surface + up * 0.3 - right * (size.x * 0.5) - forward * (size.z * 0.5)
	var grids := GridBlueprint.instantiate(data, planet, origin, Basis(right, up, forward), false, bp_name)
	if grids.is_empty():
		return paint(COLOR_ERR, tr("GRID_CANT_READ") % bp_name)
	var blocks := 0
	for grid: GridBase in grids:
		blocks += grid.get_block_count()
	return paint(COLOR_OK, tr("CON_BOAT_SPAWNED") % [bp_name, blocks])


## Abre (o cierra) el visor de grids. Cierra la consola: el visor suelta el ratón y bloquea al
## jugador por su cuenta, y lo devuelve como estaba al cerrarse.
func _cmd_grids(_args: PackedStringArray) -> String:
	if is_instance_valid(_grid_inspector):
		_grid_inspector.close()
		return ""
	if GameManager.current_state != GameManager.State.PLAYING:
		return paint(COLOR_ERR, tr("CON_GRIDS_NEEDS_GAME"))
	console.close()
	_grid_inspector = GridInspector.new()
	get_tree().root.add_child(_grid_inspector)
	return ""


## A/B de GridBase.batch_shapes: con off, cada forma que entra o sale de un cuerpo de grid rehace su
## compuesto en Jolt, como antes. Lo notan una carga de partida y los impactos (damage dice cuánto tardó).
func _cmd_gridshapes(args: PackedStringArray) -> String:
	if not args.is_empty():
		GridBase.batch_shapes = _is_on(args[0])
	return paint(COLOR_OK if GridBase.batch_shapes else COLOR_MUTED, tr("CON_GRIDSHAPES") % [
		_on_off(GridBase.batch_shapes)])


## Daño controlado sobre el bloque apuntado. Existe porque la ventana en la que un impacto MELLA
## sin romper es estrecha y no se acierta embistiendo: aquí la energía se elige a mano y se puede
## repetir el mismo golpe hasta ver los escalones de daño.
func _cmd_damage(args: PackedStringArray) -> String:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return paint(COLOR_ERR, tr("CON_NO_CAMERA"))

	var hit := _aimed_hit(camera, AIM_REACH)
	if hit.is_empty():
		return paint(COLOR_ERR, tr("CON_AIM_NOTHING") % AIM_REACH)

	var collider = hit["collider"]
	if not (collider is Node) or not (collider as Node).has_meta("grid_id"):
		return paint(COLOR_ERR, tr("CON_NOT_A_GRID") % str(collider))

	var grid: GridBase = GridManager.get_grid_for_block(collider as Node3D)
	if grid == null:
		return paint(COLOR_ERR, tr("CON_GRID_UNREGISTERED") % (collider as Node).get_meta("grid_id"))

	# El punto de impacto cae JUSTO en la cara del bloque: hay que entrar un poco o world_to_cell
	# devuelve la celda vecina, que suele estar vacía.
	var point: Vector3 = hit["position"] - camera.global_basis.z * (grid.cell_size * 0.25)
	var cell := grid.world_to_cell(point)
	if not grid.has_block(cell):
		return paint(COLOR_ERR, tr("CON_NO_BLOCK") % [str(cell), grid.grid_id])

	if args.is_empty():
		return _damage_report(grid, cell)

	if not args[0].is_valid_float():
		return _usage("damage [joules]")

	var energy := maxf(args[0].to_float(), 0.0)
	var t0 := Time.get_ticks_usec()
	grid.begin_batch_edit()
	var result: Dictionary = grid.damage_sphere(point, energy)
	grid.end_batch_edit()
	var ms := (Time.get_ticks_usec() - t0) / 1000.0

	var destroyed: int = (result["destroyed"] as Array).size()
	var out := paint(COLOR_OK, tr("CON_DAMAGE_DONE") % [energy, grid.grid_id, str(cell), destroyed,
		int(result.get("damaged", 0)), result["spent"]]) + paint(COLOR_MUTED, "  %.1f ms" % ms)
	if grid.has_block(cell):
		out += "\n" + _damage_report(grid, cell)
	return out


## Lo que hay en el centro de la pantalla a menos de [reach] metros (terreno o construcción), o vacío.
func _aimed_hit(camera: Camera3D, reach: float) -> Dictionary:
	var from := camera.global_position
	var query := PhysicsRayQueryParameters3D.create(from, from - camera.global_basis.z * reach)
	query.collision_mask = 3
	return camera.get_world_3d().direct_space_state.intersect_ray(query)


## Vida del bloque de una celda, con el escalón visual que le corresponde.
func _damage_report(grid: GridBase, cell: Vector3i) -> String:
	var info := grid.get_block(cell)
	var block_id: int = info["block_id"]
	var hp: float = info.get("hp", 1.0)
	var full := grid.impact_cost(block_id)
	return paint(COLOR_INFO, tr("CON_DAMAGE_REPORT") % [grid.grid_id, str(cell), block_id, hp * 100.0, hp * full, full,
		ChunkMeshBuilder.damage_step(hp), ChunkMeshBuilder.DAMAGE_STEPS])


## Estado de cimentación de la estructura apuntada. Existe porque "se derrumba de más" tiene causas
## opuestas que a ojo son idénticas: o el sondeo no encuentra los apoyos que sí existen, o los
## encuentra pero el alcance del voladizo se queda corto. Y de paso mide lo que cuesta sondear, que
## es lo que se nota como pico en el hilo de física.
func _cmd_anchors(args: PackedStringArray) -> String:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return paint(COLOR_ERR, tr("CON_NO_CAMERA"))

	var reach := AIM_REACH
	if not args.is_empty() and args[0].is_valid_float():
		reach = maxf(args[0].to_float(), 1.0)

	var hit := _aimed_hit(camera, reach)
	if hit.is_empty():
		return paint(COLOR_ERR, tr("CON_AIM_NOTHING") % reach + " " + tr("CON_ANCHORS_TRY_DISTANCE"))

	# Decir QUÉ se golpeó, no solo que no servía: apuntando a un casco enterrado lo normal es
	# llevarse el terreno por delante, y "eso no es una grid" a secas no lo distingue de un árbol.
	var collider = hit["collider"]
	var what := "null"
	if collider is Node:
		what = "%s '%s'" % [(collider as Node).get_class(), (collider as Node).name]
	var dist: float = camera.global_position.distance_to(hit["position"])

	if not (collider is Node) or not (collider as Node).has_meta("grid_id"):
		return paint(COLOR_ERR, tr("CON_ANCHORS_HIT_NOT_GRID") % [dist, what])

	var aimed := GridManager.get_grid_for_block(collider as Node3D)
	if aimed == null:
		return paint(COLOR_ERR, tr("CON_ANCHORS_UNREGISTERED") % [what, (collider as Node).get_meta("grid_id")])
	if not (aimed is PlanetGrid):
		return paint(COLOR_ERR, tr("CON_ANCHORS_DYNAMIC") % aimed.grid_id)

	var group: Array = []
	for grid: GridBase in GridManager.get_grid_group(aimed.grid_id):
		if grid is PlanetGrid:
			group.append(grid)

	var grids_data: Array = []
	var anchors: Array = []
	var blocks := 0
	var anchored := 0
	var probe_usec := 0
	var probe_ok := true
	for grid: PlanetGrid in group:
		grids_data.append(GridSplitAnalyzer.support_data(grid))
		var t0 := Time.get_ticks_usec()
		var probe: Dictionary = grid.compute_anchor_cells()
		probe_usec += Time.get_ticks_usec() - t0
		probe_ok = probe_ok and probe["ok"]
		var found: Dictionary = probe["cells"]
		anchors.append(found)
		blocks += grid.get_block_count()
		anchored += found.size()

	var falling := GridSplitAnalyzer.analyze_support(grids_data, anchors,
		GridManager.COLLAPSE_MIN_SPAN, GridManager.COLLAPSE_SPAN_PER_ANCHOR, probe_ok)
	var would_fall := 0
	for piece: Dictionary in falling:
		would_fall += int(piece["count"])

	var color := COLOR_OK if anchored > 0 and would_fall == 0 else COLOR_ERR
	var lines := PackedStringArray([
		tr("CON_ANCHORS_TITLE") % [aimed.grid_id, group.size(), blocks],
		"  " + tr("CON_ANCHORS_ANCHORED") % [anchored, probe_usec / 1000.0]
			+ ("" if probe_ok else " · " + tr("CON_ANCHORS_NO_TERRAIN_QUERY")),
		"  " + tr("CON_ANCHORS_WOULD_FALL") % [would_fall, GridManager.COLLAPSE_SPAN_PER_ANCHOR,
			GridManager.COLLAPSE_MIN_SPAN, PlanetGrid.ANCHOR_PROBE],
	])
	var out := paint(color, "\n".join(lines))
	if anchored == 0 and probe_ok and not group.is_empty():
		out += "\n" + paint(COLOR_MUTED, tr("CON_ANCHORS_SAMPLE") + "\n" + (group[0] as PlanetGrid).debug_anchor_sample())
	return out


## Por qué NO se está retirando cada resto. Las cinco condiciones se evalúan juntas dentro de
## _update_derelict y desde fuera son indistinguibles entre sí: aquí van una a una.
func _cmd_derelicts(_args: PackedStringArray) -> String:
	var bodies := get_tree().get_nodes_in_group("dynamic_grid_body")
	if bodies.is_empty():
		return paint(COLOR_MUTED, tr("CON_NO_DYNAMIC"))

	var out := paint(COLOR_INFO, tr("CON_DERELICTS_TITLE") % [DynamicGridBody.DERELICT_MAX_BLOCKS,
		DynamicGridBody.DERELICT_SPEED, DynamicGridBody.DERELICT_DISTANCE, DynamicGridBody.DERELICT_SETTLE_TIME]) + "\n"

	for node in bodies:
		var body := node as DynamicGridBody
		var st: Dictionary = body.get_derelict_state()
		var gates := [
			_gate(tr("CON_GATE_SPLIT"), st["from_split"]),
			_gate(tr("CON_GATE_NO_PILOT"), not st["controlled"]),
			_gate(tr("CON_GATE_SIZE") % st["blocks"], int(st["blocks"]) <= DynamicGridBody.DERELICT_MAX_BLOCKS),
			_gate(tr("CON_GATE_STILL") % [st["speed"], st["spin"]],
				st["speed"] < DynamicGridBody.DERELICT_SPEED and st["spin"] < DynamicGridBody.DERELICT_SPEED),
			_gate(tr("CON_GATE_FAR") % st["distance"], st["distance"] > DynamicGridBody.DERELICT_DISTANCE),
		]
		out += "  %s · %s · t %.1f\n" % [body.name, " ".join(gates), st["timer"]]
	return out


## Una condición, verde si pasa y roja si es la que bloquea.
func _gate(label: String, ok: bool) -> String:
	return "[color=%s]%s[/color]" % [COLOR_OK if ok else COLOR_ERR, label]


## Relieve con recorte de silueta de las construcciones (block_relief.gdshader). Sin argumento cuenta las
## superficies de las mallas de chunk: con el shader de relieve, con un ORMMaterial3D con heightmap que
## no pasó a él, y el resto. "debug" alterna el modo que pinta en rojo donde el rayo puede salir de la
## cara y en verde lo que se recorta.
func _cmd_relief(args: PackedStringArray) -> String:
	if not args.is_empty() and args[0].to_lower() == "probe":
		return _relief_probe()
	if args.size() >= 1 and args[0].to_lower() in ["gain", "cos"]:
		if args.size() >= 2 and args[1].is_valid_float():
			var value := args[1].to_float()
			if args[0].to_lower() == "gain":
				ChunkMeshBuilder.tune_relief(value, -1.0)
			else:
				ChunkMeshBuilder.tune_relief(-1.0, value)
		return paint(COLOR_OK, "relief gain %.2f (tope %.0f cm), cos %.2f (rayo hasta %.1f veces la hondura)" % [
			ChunkMeshBuilder.relief_gain, ChunkMeshBuilder.RELIEF_MAX_DEPTH * 100.0, ChunkMeshBuilder.relief_min_cos,
			1.0 / ChunkMeshBuilder.relief_min_cos])
	if not args.is_empty() and args[0].to_lower() == "debug":
		var on := ChunkMeshBuilder.toggle_relief_debug()
		return paint(COLOR_OK, "relief debug %s (%d materiales)" % ["on" if on else "off",
			ChunkMeshBuilder.relief_material_count()])
	var relief := 0
	var plain := 0
	var other := 0
	for grid: GridBase in GridManager._grids.values():
		if not is_instance_valid(grid):
			continue
		for instance: MeshInstance3D in grid._chunk_meshes.values():
			if not is_instance_valid(instance) or instance.mesh == null:
				continue
			for s in instance.mesh.get_surface_count():
				var mat := instance.mesh.surface_get_material(s)
				if mat is ShaderMaterial and (mat as ShaderMaterial).shader == ChunkMeshBuilder.RELIEF_SHADER:
					relief += 1
				elif mat is BaseMaterial3D and (mat as BaseMaterial3D).heightmap_enabled:
					plain += 1
				else:
					other += 1
	return paint(COLOR_INFO, "relief: %d superficies con recorte, %d con heightmap sin recorte, %d otras (recorte %s)" % [
		relief, plain, other, "on" if ChunkMeshBuilder.relief_silhouette else "off"])


## relief probe: la cara de construcción del centro de la pantalla y, por arista, por qué recorta o no.
func _relief_probe() -> String:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return paint(COLOR_ERR, "relief probe: sin cámara")
	var from := camera.global_position
	var to := from - camera.global_basis.z * 60.0
	var space := camera.get_world_3d().direct_space_state
	var exclude: Array[RID] = []
	var player := _get_player()
	if player is CollisionObject3D:
		exclude.append((player as CollisionObject3D).get_rid())
	for i in 8:
		var query := PhysicsRayQueryParameters3D.create(from, to)
		query.exclude = exclude
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return paint(COLOR_MUTED, "relief probe: no apuntas a ninguna construcción")
		var node := hit.collider as Node
		var grid_id := ""
		while node != null and grid_id == "":
			grid_id = str(node.get_meta("grid_id", ""))
			node = node.get_parent()
		var grid := GridManager.get_grid(grid_id) if grid_id != "" else null
		if grid != null:
			var report := ChunkMeshBuilder.relief_probe_report(grid, hit.position, hit.normal)
			print("[relief probe] ", report)
			return paint(COLOR_INFO, report)
		exclude.append(hit.rid)
	return paint(COLOR_MUTED, "relief probe: no apuntas a ninguna construcción")
