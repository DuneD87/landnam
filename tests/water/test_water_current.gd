extends Node

## Corriente por tipo de agua: entera en mar abierto, menguante hacia la costa, poca en los ríos y
## ninguna en lagos. Se mide con el material del agua de verdad.
##   godot --headless --path . res://tests/water/test_water_current.tscn

const SEA_RADIUS := 1000.0
const SIZE := Vector2i(64, 32)
const TIME := 10.0
const LAKE := Rect2i(40, 10, 10, 10)
const RIVER := Rect2i(10, 10, 6, 10)

var failures := 0
var checks := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL: " + message)
	else:
		print("PASS: " + message)


func _map() -> PlanetWorldMap:
	var data := WorldMapData.new()
	data.size = SIZE
	data.radius = SEA_RADIUS
	data.sea_level_radius = SEA_RADIUS
	data.has_water = true
	data.height_min = -100.0
	data.height_span = 200.0
	data.heights.resize(SIZE.x * SIZE.y)
	data.heights.fill(0.0)
	data.body_ids.resize(data.heights.size())
	data.body_ids.fill(0)
	data.bodies = [
		{"id": 0, "type": WorldMapData.WaterType.OCEAN, "area": 1000.0},
		{"id": 1, "type": WorldMapData.WaterType.LAKE, "area": 100.0},
		{"id": 2, "type": WorldMapData.WaterType.RIVER, "area": 60.0},
	]
	for y in SIZE.y:
		for x in SIZE.x:
			if LAKE.has_point(Vector2i(x, y)):
				data.body_ids[y * SIZE.x + x] = 1
			elif RIVER.has_point(Vector2i(x, y)):
				data.body_ids[y * SIZE.x + x] = 2
	data.shore_size = SIZE
	data.shore_offsets.resize(SIZE.x * SIZE.y * 4)
	data.shore_range = PlanetWorldMap.SHORE_RANGE
	var map := PlanetWorldMap.new()
	map.map = data
	map._build_storm_flags()
	return map


## Distancia firmada al litoral igual en todo el planeta, sin dirección: solo la lee la corriente.
func _set_coast(map: PlanetWorldMap, distance: float) -> void:
	for i in SIZE.x * SIZE.y:
		map.map.shore_offsets[i * 4 + 3] = distance


func _dir(texel: Vector2) -> Vector3:
	return WorldMapData.uv_to_dir(Vector2(texel.x / SIZE.x, texel.y / SIZE.y))


func _center(cell: Vector2i) -> Vector3:
	return _dir(Vector2(cell) + Vector2(0.5, 0.5))


## La corriente sola: la diferencia con la misma muestra sin arrastre deja fuera la órbita de la ola.
func _current(sampler: WaterHeightSampler, dir: Vector3) -> Vector3:
	var pos := dir * SEA_RADIUS
	var keep := WaterHeightSampler.drift_scale
	var with_drift := sampler.get_flow_at(pos, TIME, Vector3.ZERO)
	WaterHeightSampler.drift_scale = 0.0
	var without := sampler.get_flow_at(pos, TIME, Vector3.ZERO)
	WaterHeightSampler.drift_scale = keep
	return with_drift - without


func _expected(sampler: WaterHeightSampler, map: PlanetWorldMap, dir: Vector3, scale: float) -> float:
	var exposure := map.storm_exposure_local(dir * SEA_RADIUS)
	return lerpf(WaterHeightSampler.CURRENT_CALM, WaterHeightSampler.CURRENT_STORM, sampler.get_sea_state()) \
		* WaterHeightSampler.drift_scale \
		* lerpf(WaterHeightSampler.CURRENT_SHELTERED_FRAC, 1.0, exposure) * scale


func _near(value: float, target: float, message: String) -> void:
	check(absf(value - target) <= maxf(absf(target) * 0.01, 1e-4), "%s (%.4f, espera %.4f)" % [message, value, target])


func _run() -> void:
	var map := _map()
	var data := map.map
	var sea := _center(Vector2i(28, 16))
	var lake := _center(Vector2i(44, 14))
	var river := _center(Vector2i(12, 14))

	check(data.current_mix_at_dir(sea, map._current_kinds).is_equal_approx(Vector2(1, 0)), "El mar reparte todo a mar")
	check(data.current_mix_at_dir(lake, map._current_kinds).is_zero_approx(), "Un lago no reparte nada")
	check(data.current_mix_at_dir(river, map._current_kinds).is_equal_approx(Vector2(0, 1)), "Un río reparte todo a río")
	var mouth := data.current_mix_at_dir(_dir(Vector2(RIVER.position.x, 14.5)), map._current_kinds)
	check(mouth.is_equal_approx(Vector2(0.5, 0.5)), "En el borde mar-río se mezclan a medias (%s)" % mouth)
	var lake_edge := data.current_mix_at_dir(_dir(Vector2(LAKE.position.x, 14.5)), map._current_kinds)
	check(lake_edge.is_equal_approx(Vector2(0.5, 0)), "En el borde mar-lago la corriente se apaga a medias (%s)" % lake_edge)
	# Costa de mar en la fila 16: agua hasta x = 28, tierra desde 29. En el centro de la fila solo vota ella.
	for x in range(29, 32):
		data.body_ids[16 * SIZE.x + x] = -1
	var shore := data.current_mix_at_dir(_dir(Vector2(29.0, 16.5)), map._current_kinds)
	check(shore.is_equal_approx(Vector2(1, 0)), "Un téxel de tierra junto al mar no recorta la corriente (%s)" % shore)
	shore = data.current_mix_at_dir(_dir(Vector2(29.25, 16.5)), map._current_kinds)
	check(shore.is_equal_approx(Vector2(1, 0)), "Ni un cuarto de téxel tierra adentro (%s)" % shore)
	shore = data.current_mix_at_dir(_dir(Vector2(29.4, 16.5)), map._current_kinds)
	check(shore.is_equal_approx(Vector2(0.4, 0)), "Más adentro se apaga sin escalón (%s)" % shore)
	shore = data.current_mix_at_dir(_dir(Vector2(29.6, 16.5)), map._current_kinds)
	check(shore.is_zero_approx(), "Pasado el centro del téxel de tierra ya no hay mar (%s)" % shore)
	for x in range(26, 32):
		for y in range(14, 19):
			data.body_ids[y * SIZE.x + x] = -1
	check(data.current_mix_at_dir(sea, map._current_kinds).is_zero_approx(),
		"Agua más fina que un téxel, rodeada de tierra, no arrastra")
	data.body_ids.fill(0)
	for y in SIZE.y:
		for x in SIZE.x:
			if LAKE.has_point(Vector2i(x, y)):
				data.body_ids[y * SIZE.x + x] = 1
			elif RIVER.has_point(Vector2i(x, y)):
				data.body_ids[y * SIZE.x + x] = 2

	var material: ShaderMaterial = load("res://data/resources/WaterSphere_material.tres").duplicate()
	var sampler := WaterHeightSampler.new()
	sampler.setup(material, map, SEA_RADIUS)
	_set_coast(map, 1000.0)
	_check_spray(sampler, data, sea, lake)
	var open := _current(sampler, sea).length()
	check(open > 0.1, "Mar abierto arrastra (%.3f m/s)" % open)
	_near(open, _expected(sampler, map, sea, 1.0), "Mar abierto lejos de la costa: corriente entera")
	check(_current(sampler, lake).length() < 1e-4, "Un lago no tiene corriente")
	_near(_current(sampler, river).length(), _expected(sampler, map, river, WaterHeightSampler.CURRENT_RIVER_FRAC),
		"Un río conserva una fracción")
	# En la línea de costa la rompiente aún no ha tomado el relevo: sale la corriente de mar sola.
	_set_coast(map, 0.0)
	_near(_current(sampler, sea).length(), open * WaterHeightSampler.CURRENT_COAST_FRAC, "A pie de costa casi se apaga")
	check(_current(sampler, lake).length() < 1e-4, "El lago sigue quieto con la costa al lado")

	# La rampa, sin olas de orilla: el campo sintético no tiene dirección y la rompiente se comería la
	# corriente de mar. Es también el caso de un mar sin temporal, que no lee el campo para las olas.
	var flat: ShaderMaterial = material.duplicate()
	flat.set_shader_parameter("shore_waves_enabled", false)
	sampler.setup(flat, map, SEA_RADIUS)
	data.heights.fill(0.6)
	check(sampler.spray_displacement(sea * SEA_RADIUS, TIME).is_finite(),
		"Sin costera, la profundidad del mapa no descarta rociones")
	data.heights.fill(0.0)
	_set_coast(map, -40.0)
	_near(_current(sampler, sea).length(), open * WaterHeightSampler.CURRENT_COAST_FRAC,
		"Donde el mapa ya da tierra, lo mismo que en la orilla")
	_set_coast(map, WaterHeightSampler.CURRENT_COAST_RANGE * 0.5)
	_near(_current(sampler, sea).length(), open * lerpf(WaterHeightSampler.CURRENT_COAST_FRAC, 1.0, 0.5),
		"A media rampa, a medio camino")
	_set_coast(map, WaterHeightSampler.CURRENT_COAST_RANGE)
	_near(_current(sampler, sea).length(), open, "Al final de la rampa, entera")

	# Otro material: los parámetros se cachean por material y frame de física, que aquí no avanza.
	var calm_sea := open
	var storm: ShaderMaterial = material.duplicate()
	storm.set_shader_parameter("wave_amplitude", float(storm.get_shader_parameter("wave_calm_amplitude")) * 7.0)
	sampler.setup(storm, map, SEA_RADIUS)
	check(sampler.get_sea_state() > 0.99, "Temporal pleno")
	check(_current(sampler, sea).length() > calm_sea * 2.0, "El temporal sube la corriente del mar")
	check(_current(sampler, lake).length() < 1e-4, "Ni con temporal se mueve un lago")

	var bare := WaterHeightSampler.new()
	bare.setup(material, null, SEA_RADIUS)
	check(bare._current_scale(lake * SEA_RADIUS, NAN) == 1.0, "Sin mapa del planeta, todo es mar como antes")

	bare.free()
	sampler.free()
	map.free()
	_check_river_spray()
	print("%d/%d checks passed" % [checks - failures, checks])
	get_tree().quit(1 if failures > 0 else 0)


func _check_spray(sampler: WaterHeightSampler, data: WorldMapData, sea: Vector3, lake: Vector3) -> void:
	var rest := sea * SEA_RADIUS
	for h in [0.0, 0.51]:
		data.heights.fill(h)
		var displacement := sampler.rest_displacement(rest, TIME, 0.0)
		var crest := sampler.last_crest()
		var flow := sampler.last_flow
		check(sampler.spray_displacement(rest, TIME) == displacement and sampler.last_crest() == crest
			and sampler.last_flow == flow, "Misma ola en alta mar y junto a la costa (altura %.2f)" % h)
	data.heights.fill(0.6)
	check(not sampler.spray_displacement(rest, TIME).is_finite(), "Sin rociones bajo tierra firme")
	check(sampler.rest_displacement(rest, TIME, 0.0).is_finite(), "La consulta normal sigue disponible")
	check(sampler.spray_displacement(lake * SEA_RADIUS, TIME).is_finite(), "El filtro de costa respeta los lagos")
	data.heights.fill(0.0)
	var was_enabled := sampler.sea_ice_enabled
	sampler.sea_ice_enabled = true
	check(not sampler.spray_displacement(Vector3.UP * SEA_RADIUS, TIME).is_finite(), "Sin rociones sobre el hielo")
	sampler.sea_ice_enabled = was_enabled


## Salto con una celda partida en cuatro y un remanso por encima del alcance
## de los rociones del mar. Se cuentan emisiones sin necesitar renderizar.
func _check_river_spray() -> void:
	var size := Vector2i(512, 256)
	var bed := Image.create(size.x, size.y, false, Image.FORMAT_RF)
	var dist := Image.create(size.x, size.y, false, Image.FORMAT_R8)
	dist.fill(Color.WHITE)
	bed.fill(Color(160, 0, 0))
	var cells := PackedInt32Array()
	for y in range(126, 131):
		for x in range(254, 260):
			cells.append_array([y * size.x + x, 0])
			if y == 126:
				dist.set_pixel(x, y, Color(0.96, 0, 0))
			if x <= 256:
				bed.set_pixel(x, y, Color(176 if y == 129 else 180, 0, 0))
	var field := {"dist": dist, "bed": bed, "surface_cells": cells, "hydro_size": size,
		"seg": PackedFloat32Array([254, 128, 260, 128, 180, 160, 8, 8]),
		"channel_depth": 3.5, "bank_height": 2.8, "carve_range": 190.0, "bank_width": 12.0}
	_check_rapid(field.duplicate())
	var water := RiverWater.new()
	water.name = "RiverWater"
	water.build(field, SEA_RADIUS, SEA_RADIUS)
	var middle := RiverWater._direction(Vector2(256.5, 128.5) / Vector2(size))
	_check_fall_mesh(water, middle * (SEA_RADIUS + 169.0))
	var hit := water.spray_at(middle)
	var center_level := hit.point.length() - SEA_RADIUS if hit != null else 0.0
	check(center_level < 169.01 and center_level > 168.99 - RiverWater.FALL_THIN,
		"Las gotas salen de la lámina, que en el salto se afina sobre la roca")
	var foot := RiverWater._direction(Vector2(257.25, 128.5) / Vector2(size))
	hit = water.spray_at(foot)
	check(hit != null and hit.impact > 0.5 and hit.flow.dot(Vector3.FORWARD) > 0.95,
		"El pie del salto recoge el impacto y la dirección de la corriente")
	check(water.spray_at(RiverWater._direction(Vector2(258.5, 128.5) / Vector2(size))) == null,
		"El remanso queda sin salpicaduras")
	check(water.spray_at(RiverWater._direction(Vector2(256.5, 126.25) / Vector2(size))) == null,
		"El salto no emite sobre la parte seca de la orilla")

	var terrain := VoxelLodTerrain.new()
	var planet := Planet.new(terrain)
	planet.networks.rivers = field
	terrain.add_child(water)
	add_child(terrain)
	var ocean := OceanSystem.new()
	ocean.planet = planet
	ocean.radius = SEA_RADIUS
	ocean.mesh_manager = QuadTreeMeshManager.new()
	var mat := OceanSystem.SURFACE_MATERIAL.duplicate() as ShaderMaterial
	mat.set_shader_parameter("planet_center", Vector3.ZERO)
	mat.set_shader_parameter("waterline_point", foot * SEA_RADIUS)
	mat.set_shader_parameter("waterline_normal", foot)
	ocean.mesh_manager.default_material = mat
	ocean.camera = Camera3D.new()
	add_child(ocean.camera)
	var spray := OceanSpray.new()
	add_child(spray)
	spray.setup(ocean)
	seed(812)
	ocean.camera.look_at_from_position(foot * (SEA_RADIUS + 162.0), middle * (SEA_RADIUS + 169.0), foot)
	for i in 30:
		spray._step(1.0 / 60.0)
	check(spray._count_river > 0, "Se emiten gotas en una cascada de montaña")
	var close_eye := ocean.camera.position
	water._detail.update(close_eye)
	water._detail.finish(true)
	var at_foot := not water.nearby_impacts().is_empty()
	var clear := 1.0
	var solid := 0.0
	for hit_edge in water.nearby_impacts():
		at_foot = at_foot and absf(hit_edge.start.length() - SEA_RADIUS - 160.0) < 0.1 \
			and hit_edge.outward.dot(Vector3.FORWARD) > 0.95
		at_foot = at_foot and hit_edge.height > 15.9 and hit_edge.height < 20.1
		for end: float in [0.0, 1.0]:
			clear = minf(clear, hit_edge.opacity_at(end))
			solid = maxf(solid, hit_edge.opacity_at(end))
	check(at_foot, "Solo el pie del salto emite espuma y la lanza hacia el remanso")
	check(clear < 0.05 and solid > 0.95, "La espuma de impacto pierde opacidad junto a la ribera")
	# Al otro lado de la poza, fuera del alcance del muestreo aleatorio.
	ocean.camera.position = close_eye + Vector3.FORWARD * 44.0
	var continuous := true
	for i in 12:
		spray._count_river = 0
		spray._step(1.0 / 60.0)
		continuous = continuous and spray._count_river > 0
	check(continuous and spray._foam != null, "La espuma sigue rompiendo más allá del alcance de las gotas sueltas")
	ocean.camera.position = close_eye + Vector3.FORWARD * (OceanSpray.TALL_REACH + 20.0)
	spray._count_river = 0
	spray._step(0.05)
	check(spray._count_river == 0, "El impacto no emite desde lejos")
	ocean.camera.position = close_eye
	spray._count_river = 0
	OceanSpray.rivers_enabled = false
	spray._step(0.05)
	OceanSpray.rivers_enabled = true
	check(spray._count_river == 0 and spray._foam != null and not spray._foam.visible,
		"El interruptor del río detiene la emisión y oculta la espuma de impacto")
	ocean.underwater = Underwater.new()
	ocean.underwater.river_radius = SEA_RADIUS + 160.0
	ocean.camera.position -= foot * 2.5
	spray._step(0.05)
	check(spray._count_river == 0 and not spray._mist.visible and not spray._drops.visible \
		and spray._foam != null and not spray._foam.visible,
		"Al sumergirse en el río desaparecen la bruma y las gotas")
	ocean.underwater.river_radius = 0.0
	ocean.camera.position += foot * 60.0
	for i in 8:
		spray._step(0.05)
	check(spray._count_river == 0, "Desde lo alto no se generan partículas")
	spray.free()
	ocean.underwater.free()
	ocean.camera.free()
	ocean.mesh_manager.free()
	ocean.free()
	planet.free()
	terrain.free()


## Dos celdas inclinadas entre dos remansos, con el inferior en el estuario.
func _check_rapid(field: Dictionary) -> void:
	var size: Vector2i = field.hydro_size
	var bed := Image.create(size.x, size.y, false, Image.FORMAT_RF)
	bed.fill(Color(0.84, 0, 0))
	for y in range(125, 133):
		for x in range(253, 259):
			bed.set_pixel(x, y, Color(7.44 if x == 258 else 14.04, 0, 0))
	field.bed = bed
	var water := RiverWater.new()
	water.build(field, SEA_RADIUS, SEA_RADIUS)
	var eye := RiverWater._direction(Vector2(258, 129) / Vector2(size)) * (SEA_RADIUS + 10.0)
	water._detail.update(eye)
	water._detail.finish(true)
	var lip := false
	var foot := false
	var anchored := true
	for part: MeshInstance3D in water._detail._active:
		var data := part.mesh.surface_get_arrays(0)
		var axis: PackedFloat32Array = data[Mesh.ARRAY_CUSTOM0]
		var bend: PackedFloat32Array = data[Mesh.ARRAY_CUSTOM1]
		var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
		for i in bend.size():
			lip = lip or (uv[i].x == 257.0 and bend[i] < -0.5)
			foot = foot or (uv[i].x == 259.0 and bend[i] > 0.5)
			var normal := Vector3(axis[4 * i], axis[4 * i + 1], axis[4 * i + 2])
			if normal.is_zero_approx() and not is_zero_approx(bend[i]):
				anchored = false
	check(lip and foot, "El rápido redondea la entrada y la salida incluso cerca del mar")
	check(anchored, "La curvatura se anula en el borde de la malla fina")
	check(water.nearby_impacts().is_empty(), "El descenso suave no emite impactos de cascada")
	water.free()


func _check_fall_mesh(water: RiverWater, eye: Vector3) -> void:
	var detail := water._detail
	var original := {}
	for part: MeshInstance3D in water.get_children():
		original[part] = part.mesh
	var sizes := {}
	for part: MeshInstance3D in detail._sources:
		sizes[part] = detail._sources[part][0][Mesh.ARRAY_VERTEX].size()
	detail.update(eye)
	detail.finish(true)
	var added := 0
	var moving := false
	var valid := true
	for part: MeshInstance3D in detail._active:
		var mesh := part.mesh
		var extra: int = mesh.surface_get_array_index_len(0) - original[part].surface_get_array_index_len(0)
		added += extra
		# Las celdas del salto ya vienen partidas: reciben menos cortes para casar con las vecinas.
		var expected := 0
		for face: int in detail._active[part]:
			var steps: int = RiverWater.RiverDetail.STEPS / (RiverWater.FALL_PARTS if detail._sources[part][2].has(face) else 1)
			expected += 3 * (steps * steps - 1)
		valid = valid and extra == expected
		var data := mesh.surface_get_arrays(0)
		var custom: PackedFloat32Array = data[Mesh.ARRAY_CUSTOM0]
		for i in range(0, custom.size(), 4):
			moving = moving or custom[i + 3] > 0.5
			valid = valid and Vector3(custom[i], custom[i + 1], custom[i + 2]).length() <= 1.0001
	var seams := 0
	var pinned := 0
	var intact := true
	for part: MeshInstance3D in detail._active:
		var source: Array = detail._sources[part][0]
		intact = intact and source[Mesh.ARRAY_VERTEX].size() == sizes[part]
		var cells := {}
		for face: int in detail._sources[part][2]:
			var middle := Vector2.ZERO
			for k in 3:
				middle += source[Mesh.ARRAY_TEX_UV][source[Mesh.ARRAY_INDEX][face + k]] / 3.0
			cells[Vector2i(middle.floor())] = true
		var data := part.mesh.surface_get_arrays(0)
		var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
		var custom: PackedFloat32Array = data[Mesh.ARRAY_CUSTOM0]
		for i in range(sizes[part], uv.size()):
			# Solo la junta entre dos celdas del salto, sin las esquinas.
			var line := uv[i].round()
			var side := Vector2i(int(is_equal_approx(uv[i].x, line.x)), int(is_equal_approx(uv[i].y, line.y)))
			if side.x + side.y != 1:
				continue
			var cell := Vector2i((uv[i] + Vector2(side) * 0.5).floor())
			if cells.has(cell) and cells.has(cell - side):
				seams += 1
				pinned += int(Vector3(custom[4 * i], custom[4 * i + 1], custom[4 * i + 2]).is_zero_approx())
	check(seams > 0 and pinned == 0, "El agua ondula también en las juntas de las celdas del salto (%d de %d fijas)" % [pinned, seams])
	check(intact, "Subdividir no toca la malla de origen")
	check(added > 0 and valid, "Solo se subdividen las caras cercanas al salto")
	check(moving, "La pendiente de la cascada activa el desplazamiento de la superficie")
	detail.update(eye)
	check(detail._task == -1, "La cámara quieta reutiliza la malla de la cascada")
	detail.update(-eye)
	var restored := detail._active.is_empty() and water.nearby_impacts().is_empty()
	for part: MeshInstance3D in original:
		restored = restored and part.mesh == original[part]
	check(restored, "Al alejarse se recuperan las mallas originales del río")
	detail.update(eye)
	detail.finish()
	check(detail._task == -1 and detail._pending.is_empty(), "La descarga espera al trabajo de subdivisión")
