extends Node

## Las casas (HouseDesign, House) y las piezas del tejado a cuatro aguas (ThatchRoofMesh):
## - cada pieza es un sólido cerrado, y la limatesa ocupa lo que el faldón;
## - el blueprint solo usa bloques y materiales que existen, el tejado sube hacia el centro de la casa
##   en cada pieza (también la cúspide de una casa cuadrada) y la puerta queda donde la pondría
##   WoodenDoor.fit;
## - levantada, la casa pone una hoguera de hogar en cada chimenea, los remates, humo por la chimenea
##   encendida, sabe qué queda dentro y se guarda.
##   godot --headless --path . res://tests/world/test_house.tscn

const DESIGNS := [
	{"length": 11, "width": 7, "floors": 1, "chimneys": 1},
	{"length": 7, "width": 7, "floors": 2, "chimneys": 1},
	{"length": 12, "width": 9, "floors": 2, "chimneys": 2},
	{"length": 25, "width": 11, "floors": 3, "chimneys": 4},
	{"length": 9, "width": 5, "floors": 6, "chimneys": 1},
]

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL: " + message)
	else:
		print("PASS: ", message)


func _run() -> void:
	_check_pieces()
	for design: Dictionary in DESIGNS:
		_check_blueprint(HouseDesign.normalize(design))
	_check_limits()
	_check_pad()
	_check_stair_slope()
	await _check_house()
	print("RESULT: %s (%d fallos)" % ["OK" if failures == 0 else "FAIL", failures])
	get_tree().quit(1 if failures > 0 else 0)


func _check_pieces() -> void:
	for id: int in ThatchRoofMesh.HIP_IDS:
		var edges := {}
		for t in ThatchRoofMesh.piece_triangles(id):
			for i in 3:
				edges["%s>%s" % [t[i].snapped(Vector3.ONE * 1e-4), t[(i + 1) % 3].snapped(Vector3.ONE * 1e-4)]] = true
		var open := 0
		for key: String in edges:
			var p := key.split(">")
			if not edges.has("%s>%s" % [p[1], p[0]]):
				open += 1
		check(open == 0, "la pieza %d es un sólido cerrado" % id)
		check(BlockDatabase.get_block(id) != null and ThatchRoofMesh.piece_volume(id) > 0.1,
			"la pieza %d está registrada y tiene volumen" % id)
	check(absf(ThatchRoofMesh.piece_volume(ThatchRoofMesh.HIP_ID) - ThatchRoofMesh.volume_factor(false)) < 0.01,
		"la limatesa ocupa lo que el faldón")


func _check_blueprint(d: Dictionary) -> void:
	var name := "%d × %d, %d pisos, %d chimeneas" % [d.length, d.width, d.floors, d.chimneys]
	var data := HouseDesign.blueprint(d)
	var blocks: Dictionary = data.grids[0].blocks
	var unknown := 0
	for info: Dictionary in blocks.values():
		if BlockDatabase.get_block(int(info.block_id)) == null or BlockDatabase.get_material_by_id(info.material_id) == null:
			unknown += 1
	check(unknown == 0, "%s: bloques y materiales que existen" % name)
	var own := true
	for info: Dictionary in blocks.values():
		own = own and info.material_id in [HouseDesign.WALL, HouseDesign.ROOF, HouseDesign.TIMBER]
	check(own, "%s: todo de sus materiales (piedra seca, bálago, madera curtida)" % name)
	var against := true
	for i in HouseDesign.chimney_columns(d).size():
		var at := HouseDesign.hearth(d, i)
		var back := Vector3i(floori(at.x), 1, 1)
		against = against and is_equal_approx(at.z, HouseDesign.CHIMNEY_Z + 0.5) and blocks.has(
			"%d,%d,%d" % [back.x, back.y, back.z]) and not blocks.has("%d,1,%d" % [back.x, HouseDesign.CHIMNEY_Z])
		var mouth := Vector3i((HouseDesign.chimney_mouth(d, i) / HouseDesign.CELL).floor()) + Vector3i.DOWN
		against = against and blocks.has("%d,%d,%d" % [mouth.x, mouth.y, mouth.z])
	check(against, "%s: los hogares, contra el muro de atrás, con su cañón entero" % name)
	var stairs := 0
	for key: String in blocks:
		if int(blocks[key].block_id) == BlockDatabase.BLOCK_SLOPE_ID:
			stairs += 1
	check(stairs == 3 * (int(d.floors) - 1), "%s: un tramo de escalera por piso" % name)
	# Subiendo, por encima de cada rampa y de la columna de al lado (lo que roza el cuerpo) hay dos filas
	# libres: no hay que agacharse.
	var bumps := 0
	for flight: Dictionary in HouseDesign.stair_flights(d):
		for j in 3:
			for x: int in [flight.x, flight.beside]:
				for up in [1, 2]:
					if blocks.has("%d,%d,%d" % [x, int(flight.row) + j + up, HouseDesign.STAIR_Z + j]):
						bumps += 1
	check(bumps == 0, "%s: en la escalera no se da con la cabeza" % name)
	var landings := true
	for flight: Dictionary in HouseDesign.stair_flights(d):
		var row := int(flight.row)
		var cell := "%d,%d,%d" % [int(flight.x), row, HouseDesign.STAIR_Z - 1]
		var floor_cell := "%d,%d,%d" % [int(flight.x), row - 1, HouseDesign.STAIR_Z - 1]
		landings = landings and not blocks.has(cell) and blocks.has(floor_cell) \
			and not blocks.has("%d,%d,%d" % [int(flight.x), row + 1, HouseDesign.STAIR_Z - 1])
	check(landings, "%s: cada tramo arranca un bloque dentro, con su rellano delante" % name)
	var holes := 0
	for window: Dictionary in HouseDesign.windows(d):
		if not blocks.has("%d,%d,%d" % [window.cell.x, window.cell.y, window.cell.z]):
			holes += 1
	check(holes == HouseDesign.windows(d).size() and holes > 0, "%s: cada ventana es un hueco" % name)
	check(HouseDesign.chimney_columns(d).size() == int(d.chimneys), "%s: tantos hogares como chimeneas" % name)
	var columns := HouseDesign.chimney_columns(d)
	var spaced := true
	for i in range(1, columns.size()):
		spaced = spaced and columns[i] - columns[i - 1] >= HouseDesign.CHIMNEY_GAP - 1
	check(spaced and (columns.is_empty() or (columns[0] >= HouseDesign.chimney_range(int(d.length), int(d.floors)).x
		and columns[-1] <= HouseDesign.chimney_range(int(d.length), int(d.floors)).y)),
		"%s: los hogares caben con sus jambas y no se pisan" % name)
	# El tejado: el punto más alto de cada pieza, a la altura de la cubierta en ese sitio.
	var bad := 0
	var center := Vector2(int(d.length) + 2, int(d.width) + 2) * 0.5
	for key: String in blocks:
		var info: Dictionary = blocks[key]
		var id := int(info.block_id)
		if not id in BlockDatabase.ROOF_IDS:
			continue
		var p := key.split(",")
		var cell := Vector3(int(p[0]), int(p[1]), int(p[2]))
		var r: Array = info.rotation_basis
		var rot := Basis(Vector3(r[0], r[1], r[2]), Vector3(r[3], r[4], r[5]), Vector3(r[6], r[7], r[8]))
		var tris: Array = ThatchRoofMesh.piece_triangles(id) if id in ThatchRoofMesh.HIP_IDS \
			else ThatchRoofMesh._solid(id == BlockDatabase.BLOCK_THATCH_RIDGE_ID)
		var hi := Vector3(0, -INF, 0)
		for t in tris:
			for v: Vector3 in t:
				var w: Vector3 = rot * (v - Vector3.ONE * 0.5) + Vector3.ONE * 0.5 + cell
				if w.y > hi.y + 1e-4 or (absf(w.y - hi.y) < 1e-4 \
						and Vector2(w.x, w.z).distance_to(center) < Vector2(hi.x, hi.z).distance_to(center)):
					hi = w
		var ring := minf(minf(hi.x, int(d.length) + 2 - hi.x), minf(hi.z, int(d.width) + 2 - hi.z))
		var expected := HouseDesign.height(d) + minf(ring, HouseDesign.ridge(d) + 0.5) + ThatchRoofMesh.THICKNESS
		if absf(hi.y - expected) > 0.06:
			bad += 1
	check(bad == 0, "%s: cada pieza del tejado sube hacia el centro" % name)
	# La puerta, como la encajaría el martillo.
	var planet := Node3D.new()
	add_child(planet)
	var bare := data.duplicate(true)
	bare.grids[0].props = []
	var grids := GridBlueprint.instantiate(bare, planet, Vector3.ZERO, Basis.IDENTITY, true)
	var grid: GridBase = grids[0]
	var prop: Dictionary = data.grids[0].props[0]
	var jamb := GridBase._array_to_vec3i(prop.cell)
	var aim := Vector3(jamb) + Vector3(1.0, 0.5, 0.5)
	var fit := WoodenDoor.fit(grid, jamb, Vector3i(1, 0, 0), aim, Vector3.FORWARD, Vector2i(int(prop.state.width), 2), true)
	check(not fit.is_empty() and fit.ok and (fit.transform as Transform3D).is_equal_approx(
		GridBase._array_to_transform(prop.local_transform)) and int(fit.hinge) == int(prop.state.hinge),
		"%s: la puerta queda donde la pondría el martillo" % name)
	check(GridBlueprint.place_prop(grid, prop), "%s: la puerta se pone" % name)
	check(prop.state.get("finish") == String(DoorMesh.WEATHERED), "%s: la hoja es de madera curtida" % name)
	for g: GridBase in grids:
		GridManager.remove_grid(g.grid_id)
	planet.queue_free()


## La rampa sin girar (la de la escalera) sube hacia +Z: sus puntos altos, en la mitad de +Z.
func _check_stair_slope() -> void:
	var mesh := BlockDatabase.get_block(BlockDatabase.BLOCK_SLOPE_ID).mesh
	var high := 0
	var wrong := 0
	for i in mesh.get_surface_count():
		for v: Vector3 in mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
			if v.y > mesh.get_aabb().end.y - 0.01:
				high += 1
				if v.z < mesh.get_aabb().get_center().z:
					wrong += 1
	check(high > 0 and wrong == 0, "la escalera sube hacia +Z, hacia la fachada")


func _check_pad() -> void:
	var graph := TerrainLeveling._pad_graph(Vector2(7.0, 5.0))
	check(graph != null and graph.compile().get("success", false), "el pincel de la explanada compila")
	var door := DoorMesh.make(Vector2i(1, 2), -1, DoorMesh.WEATHERED)
	var weathered := door != null and door.get_surface_count() > 0
	for i in door.get_surface_count():
		var material := door.surface_get_material(i)
		if material != null and material.resource_name == String(DoorMesh.PLANK):
			weathered = false
	check(weathered, "la hoja curtida no lleva las tablas de siempre")


func _check_limits() -> void:
	var d := HouseDesign.normalize({"length": 8, "width": 10, "floors": 9, "chimneys": 9})
	check(d.width == 7 and d.floors == 9 and d.chimneys == HouseDesign.max_chimneys(8, 9),
		"las medidas se ajustan: ancho impar y no mayor que el largo, pisos sin tope, chimeneas en el suyo")
	check(HouseDesign.door(d).width == 2, "con largo par la puerta es de dos y queda centrada")
	check(HouseDesign.normalize({"length": 9, "width": 5, "floors": 2}).width == HouseDesign.STAIR_WIDTH
		and HouseDesign.normalize({"length": 9, "width": 5, "floors": 1}).width == 5,
		"con escalera, el ancho deja sitio al rellano")


func _check_house() -> void:
	var d := HouseDesign.normalize({"length": 12, "width": 9, "floors": 2, "chimneys": 2})
	var planet := Node3D.new()
	add_child(planet)
	var placement := Transform3D(Basis(Vector3.UP, 0.4), Vector3(30.0, 2.0, -10.0))
	var grids := GridBlueprint.instantiate(HouseDesign.blueprint(d), planet, placement.origin, placement.basis, true)
	var grid: GridBase = grids[0]
	var house := House.create(planet, placement, d, grid.grid_id)
	check(House.anchors(grid.grid_id), "la grid de la casa cuenta como apoyada")
	await get_tree().create_timer(House.CHECK + 0.3).timeout
	var ok := house.built
	for i in 2:
		var fire := house.fire(i)
		ok = ok and fire != null and fire.hearth \
			and fire.global_position.distance_to(placement * HouseDesign.hearth(d, i)) < 0.01
	check(ok, "acabada, cada chimenea tiene su hoguera de hogar en su sitio")
	check(house._decor.mesh != null and house._decor.mesh.get_surface_count() == 3,
		"los remates: madera (tronco, marcos, escalón), piedra (lajas, coronas) y flecos de paja")
	check(House.containing(get_tree(), placement * Vector3(6.0, 5.5, 4.5)) == house
		and House.containing(get_tree(), placement * Vector3(-2.0, 1.5, 4.5)) == null, "sabe qué queda dentro")
	var fire := house.fire(0)
	fire.inventory.items[Campfire.FUEL_SLOT] = InventoryItem.new(ItemCatalog.get_item(&"wood_01"), 3)
	check(fire.ignite(), "el hogar se enciende con leña")
	await get_tree().create_timer(House.CHECK + 0.3).timeout
	check(house._smoke.size() == 2 and house._smoke[0].emitting and not house._smoke[1].emitting,
		"echa humo la chimenea encendida, y la otra no")
	var copy := (load(House.SCENE) as PackedScene).instantiate() as House
	planet.add_child(copy)
	copy.restore_save_data(JSON.parse_string(JSON.stringify(house.get_save_data())))
	check(copy.design == d and copy.grid_id == house.grid_id and copy.transform.is_equal_approx(house.transform),
		"se guarda y se carga")
	check(fire.get_save_data().get("hearth") == true, "la hoguera guarda que es de un hogar")
	copy.queue_free()
	house.queue_free()
	fire.queue_free()
	house.fire(1).queue_free()
	for g: GridBase in grids:
		GridManager.remove_grid(g.grid_id)
	planet.queue_free()
