extends Node

## Las casas (HouseDesign, House), de todas sus formas, y las piezas del tejado (ThatchRoofMesh):
## - cada pieza es un sólido cerrado, y la limatesa ocupa lo que el faldón (también la que sale de su
##   máscara);
## - el blueprint solo usa bloques y materiales que existen, cada pieza del tejado está a la altura de la
##   cubierta (la distancia al alero) con su giro y su reflejo, la escalera no da en la cabeza, los
##   rincones de lo redondo llevan la rampa hacia dentro, y la puerta queda donde la pondría
##   WoodenDoor.fit; las almenas y la sala de la campana, abiertas donde toca;
## - levantada, la casa pone una hoguera de hogar en cada chimenea (o en el centro de la redonda), los
##   remates, humo por la chimenea encendida, sabe qué queda dentro y se guarda; el campanario cuelga su
##   campana, que suena.
##   godot --headless --path . res://tests/world/test_house.tscn

const DESIGNS := [
	{"length": 11, "width": 7, "floors": 1, "chimneys": 1},
	{"length": 7, "width": 7, "floors": 2, "chimneys": 1},
	{"length": 12, "width": 9, "floors": 2, "chimneys": 2},
	{"length": 25, "width": 11, "floors": 3, "chimneys": 4},
	{"length": 9, "width": 5, "floors": 6, "chimneys": 1},
	{"shape": "ell", "length": 11, "width": 7, "wing": 4, "floors": 1, "chimneys": 1},
	{"shape": "ell", "length": 15, "width": 9, "wing": 6, "floors": 2, "chimneys": 2},
	{"shape": "round", "diameter": 7, "floors": 1},
	{"shape": "round", "diameter": 9, "floors": 1},
	{"shape": "round", "diameter": 11, "floors": 3},
	{"shape": "round", "diameter": 9, "floors": 2, "top": "battlements"},
	{"shape": "round", "diameter": 17, "floors": 1},
	{"shape": "tower", "width": 5, "floors": 1},
	{"shape": "tower", "width": 7, "floors": 3},
	{"shape": "tower", "width": 9, "floors": 2, "top": "battlements"},
	{"shape": "bell", "width": 7, "floors": 3},
	{"shape": "bell", "width": 9, "floors": 5},
	{"shape": "bell", "width": 11, "floors": 4},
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
	_check_edge_support()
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
	var volume := 0.0
	for t in ThatchRoofMesh.mask_triangles(ThatchRoofMesh.PIECE_MASKS[ThatchRoofMesh.HIP_ID]):
		volume += t[0].dot(t[1].cross(t[2]))
	check(absf(absf(volume) / 6.0 - ThatchRoofMesh.volume_factor(false)) < 0.01,
		"la limatesa hecha de su máscara ocupa lo que el faldón")


func _check_blueprint(d: Dictionary) -> void:
	var size := HouseDesign.span(d)
	var name := "%s %d × %d, %d pisos, %d hogares, %s" % [d.shape, size.x, size.y, d.floors,
		HouseDesign.hearth_count(d), d.top]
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
		if int(blocks[key].block_id) == BlockDatabase.BLOCK_SLOPE_ID and blocks[key].material_id == HouseDesign.STAIRS:
			stairs += 1
	var flights := int(d.floors) - 1 + (1 if d.shape == "bell" or HouseDesign.battlements(d) else 0)
	check(stairs == 3 * flights and HouseDesign.stair_flights(d).size() == flights,
		"%s: un tramo de escalera por piso (y a la campana o a la azotea)" % name)
	# Subiendo, por encima de cada rampa y de la columna de al lado (lo que roza el cuerpo) hay dos filas
	# libres: no hay que agacharse.
	var bumps := 0
	for flight: Dictionary in HouseDesign.stair_flights(d):
		for j in 3:
			for x: int in [flight.x, flight.beside]:
				for up in [1, 2]:
					if blocks.has("%d,%d,%d" % [x, int(flight.row) + j + up, int(flight.z) + j]):
						bumps += 1
	check(bumps == 0, "%s: en la escalera no se da con la cabeza" % name)
	var landings := true
	for flight: Dictionary in HouseDesign.stair_flights(d):
		var row := int(flight.row)
		var z := int(flight.z) - 1
		var cell := "%d,%d,%d" % [int(flight.x), row, z]
		var floor_cell := "%d,%d,%d" % [int(flight.x), row - 1, z]
		var exit := "%d,%d,%d" % [int(flight.x), row + 3, int(flight.z) + 3]
		landings = landings and not blocks.has(cell) and blocks.has(floor_cell) \
			and not blocks.has("%d,%d,%d" % [int(flight.x), row + 1, z]) and not blocks.has(exit)
	check(landings, "%s: cada tramo arranca un bloque dentro, con su rellano delante" % name)
	var holes := 0
	for window: Dictionary in HouseDesign.windows(d):
		if not blocks.has("%d,%d,%d" % [window.cell.x, window.cell.y, window.cell.z]):
			holes += 1
	check(holes == HouseDesign.windows(d).size() and holes > 0, "%s: cada ventana es un hueco" % name)
	if HouseDesign.has_stacks(d):
		check(HouseDesign.chimney_columns(d).size() == int(d.chimneys), "%s: tantos hogares como chimeneas" % name)
	var columns := HouseDesign.chimney_columns(d)
	var spaced := true
	for i in range(1, columns.size()):
		spaced = spaced and columns[i] - columns[i - 1] >= HouseDesign.CHIMNEY_GAP - 1
	check(spaced and (columns.is_empty() or (columns[0] >= HouseDesign.chimney_range(int(d.length), int(d.floors)).x
		and columns[-1] <= HouseDesign.chimney_range(int(d.length), int(d.floors)).y)),
		"%s: los hogares caben con sus jambas y no se pisan" % name)
	# El tejado: el punto más alto de cada pieza, a la altura de la cubierta en ese sitio (la distancia, la
	# mayor de las dos, a lo de fuera de los aleros).
	var bad := 0
	var roofs := 0
	var missing := 0
	var placed := 0
	for roof: Dictionary in HouseDesign.roofs(d):
		var levels: Dictionary = roof.levels
		for c: Vector2i in roof.cells:
			var key := "%d,%d,%d" % [c.x, int(roof.top) + int(levels[c]), c.y]
			# Cada celda del tejado tiene su pieza (o el cañón de una chimenea que la atraviesa).
			if not blocks.has(key):
				missing += 1
				continue
			var info: Dictionary = blocks[key]
			var id := int(info.block_id)
			if not id in BlockDatabase.ROOF_IDS:
				continue
			placed += 1
			var cell := Vector3(c.x, int(roof.top) + int(levels[c]), c.y)
			if _roof_top_off(info, cell, levels, int(roof.top)):
				bad += 1
	for info: Dictionary in blocks.values():
		if int(info.block_id) in BlockDatabase.ROOF_IDS:
			roofs += 1
	check(bad == 0 and (roofs > 0) == HouseDesign.thatched(d) and missing == 0 and placed == roofs,
		"%s: cada pieza del tejado sube hacia el centro" % name)
	_check_shape(d, name, blocks)
	_check_door(d, name, data)
	_check_support(name, blocks)


## La casa entera se sostiene (GridSplitAnalyzer, con lo que apoya una casa: PlanetGrid.standing_columns),
## también sin un bloque de muro: el tejado escalonado se apoya por las aristas de sus piezas.
func _check_support(name: String, blocks: Dictionary) -> void:
	var cells: Dictionary = {}
	for key: String in blocks:
		var p := key.split(",")
		cells[Vector3i(int(p[0]), int(p[1]), int(p[2]))] = blocks[key]
	var falling := _falling(cells)
	# Quitando un bloque de muro a media altura (como el martillo) sigue en pie.
	var wall := Vector3i.ZERO
	for c: Vector3i in cells:
		if c.y == 2 and int(cells[c].block_id) == BlockDatabase.BLOCK_CUBE_ID and (wall == Vector3i.ZERO or c < wall):
			wall = c
	var holed := cells.duplicate()
	holed.erase(wall)
	check(falling == 0 and _falling(holed) == 0, "%s: el tejado se sostiene (también quitando un bloque)" % name)


func _falling(cells: Dictionary) -> int:
	var grid := GridBase.new()
	for c: Vector3i in cells:
		grid._blocks[c] = {"block_id": int(cells[c].block_id)}
	var data := GridSplitAnalyzer.support_data(grid)
	var anchors := PlanetGrid.standing_columns(cells, Vector3i.DOWN)
	var count := 0
	for piece: Dictionary in GridSplitAnalyzer.analyze_support([data], [anchors], GridManager.COLLAPSE_MIN_SPAN,
			GridManager.COLLAPSE_SPAN_PER_ANCHOR, true):
		count += int(piece.count)
	return count


## Fuera de las casas: un cubo que solo toca a otro por una arista no se sostiene; una rampa, sí.
func _check_edge_support() -> void:
	var anchors := {Vector3i(0, 0, 0): true}
	var results := []
	for id: int in [BlockDatabase.BLOCK_CUBE_ID, BlockDatabase.BLOCK_SLOPE_ID]:
		var data := {"cells": [Vector3i(0, 0, 0), Vector3i(1, 1, 0)], "cell_size": 1.0,
			"leaning": [Vector3i(1, 1, 0)] if id != BlockDatabase.BLOCK_CUBE_ID else []}
		results.append(GridSplitAnalyzer.analyze_support([data], [anchors], 3, 2.5, true).size())
	check(results == [1, 0], "solo las piezas inclinadas se apoyan por la arista")


## Si el punto más alto de la pieza [info] en [cell] no está a la altura de la cubierta del tejado
## [levels] sobre muros hasta la fila [top].
func _roof_top_off(info: Dictionary, cell: Vector3, levels: Dictionary, top: int) -> bool:
	var id := int(info.block_id)
	var r: Array = info.rotation_basis
	var rot := Basis(Vector3(r[0], r[1], r[2]), Vector3(r[3], r[4], r[5]), Vector3(r[6], r[7], r[8]))
	if info.mirrored:
		var flip := Vector3.ONE
		flip[int(info.mirror_axis)] = -1.0
		rot = rot * Basis.from_scale(flip)
	var tris: Array = ThatchRoofMesh.piece_triangles(id) if id in ThatchRoofMesh.HIP_IDS \
		else ThatchRoofMesh._solid(id == BlockDatabase.BLOCK_THATCH_RIDGE_ID)
	var hi := Vector3(0, -INF, 0)
	for t in tris:
		for v: Vector3 in t:
			var w: Vector3 = rot * (v - Vector3.ONE * 0.5) + Vector3.ONE * 0.5 + cell
			if w.y > hi.y + 1e-4:
				hi = w
	var expected := top + _eave_distance(levels, Vector2(hi.x, hi.z)) + ThatchRoofMesh.THICKNESS
	return absf(hi.y - expected) > 0.06


## La puerta, como la encajaría el martillo.
func _check_door(d: Dictionary, name: String, data: Dictionary) -> void:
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


## La distancia (la mayor de las dos) de [p] a lo de fuera del tejado [levels].
func _eave_distance(levels: Dictionary, p: Vector2) -> float:
	var best := INF
	for c: Vector2i in levels:
		for n: Vector2i in ThatchRoofMesh.NEIGHBORS:
			var o := c + n
			if levels.has(o):
				continue
			var dx := maxf(maxf(o.x - p.x, p.x - (o.x + 1)), 0.0)
			var dz := maxf(maxf(o.y - p.y, p.y - (o.y + 1)), 0.0)
			best = minf(best, maxf(dx, dz))
	return best


func _peak(levels: Dictionary) -> int:
	var top := 0
	for k: int in levels.values():
		top = maxi(top, k)
	return top


## Lo de cada forma: los rincones de lo redondo, las almenas, la iglesia y su campana, el hogar del centro.
func _check_shape(d: Dictionary, name: String, blocks: Dictionary) -> void:
	var top := HouseDesign.height(d)
	if d.shape == "round":
		# Cada rincón lleva, del suelo al alero, una rampa de pie con lo lleno hacia la planta.
		var slope := BlockDatabase.get_block(BlockDatabase.BLOCK_SLOPE_ID).mesh
		var notches := HouseDesign.notches(d)
		var good := notches.size() > 0
		for o: Vector2i in notches:
			var k: Vector2i = notches[o]
			var info: Dictionary = blocks.get("%d,%d,%d" % [o.x, 1, o.y], {})
			if info.is_empty() or int(info.block_id) != BlockDatabase.BLOCK_SLOPE_ID or info.material_id != HouseDesign.WALL:
				good = false
				continue
			var r: Array = info.rotation_basis
			var rot := Basis(Vector3(r[0], r[1], r[2]), Vector3(r[3], r[4], r[5]), Vector3(r[6], r[7], r[8]))
			var tall := 0.0
			var middle := slope.get_aabb().get_center()
			for i in slope.get_surface_count():
				for v: Vector3 in slope.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
					var w := rot * (v - middle)
					tall = maxf(tall, w.y)
					if w.x * k.x + w.z * k.y < -0.01:
						good = false
			good = good and tall > 0.45
		check(good, "%s: los rincones del círculo llevan la rampa de pie hacia dentro" % name)
	if HouseDesign.battlements(d):
		var merlons := 0
		var parapet := true
		for c: Vector2i in HouseDesign.walls(d):
			parapet = parapet and blocks.has("%d,%d,%d" % [c.x, top + 1, c.y])
			if blocks.has("%d,%d,%d" % [c.x, top + 2, c.y]):
				merlons += 1
		check(parapet and merlons > 0 and merlons < HouseDesign.walls(d).size(),
			"%s: parapeto entero y almenas a saltos" % name)
		var last: Dictionary = HouseDesign.stair_flights(d)[-1]
		check(not blocks.has("%d,%d,%d" % [int(last.x), top, int(last.z)]) and HouseDesign.ridge(d) == 0,
			"%s: sin tejado, con la azotea abierta sobre la escalera" % name)
	if d.shape == "bell":
		var floor_row := HouseDesign.belfry_floor(d)
		var open := 0
		for wall: Vector2i in HouseDesign.walls(d):
			if HouseDesign.belfry_opening(d, wall):
				if not blocks.has("%d,%d,%d" % [wall.x, floor_row + 2, wall.y]) \
						and int(blocks.get("%d,%d,%d" % [wall.x, floor_row + 1, wall.y], {}).get("block_id", -1)) == BlockDatabase.BLOCK_SLAB_ID:
					open += 1
		check(open >= 8, "%s: la sala de la campana, abierta en vanos con antepecho" % name)
		var pivot := Vector3i(HouseDesign.bell_pivot(d).floor())
		var center := HouseDesign.tower_center(d)
		var clear := not blocks.has("%d,%d,%d" % [pivot.x, pivot.y, pivot.z]) \
			and not blocks.has("%d,%d,%d" % [pivot.x, pivot.y - 1, pivot.z]) and pivot.x == center.x and pivot.z == center.y
		for y in range(1, floor_row + 1):
			var info: Dictionary = blocks.get("%d,%d,%d" % [center.x, y, center.y], {})
			clear = clear and (info.is_empty() or int(info.block_id) == BlockDatabase.BLOCK_SLAB_ID)
		check(clear, "%s: la campana cuelga en el aire y su soga baja libre por el centro de la torre" % name)
		# La iglesia: la nave de un piso con la puerta, la torre al fondo, el arco abierto entre las dos, el
		# altar en la planta baja de la torre y la torre (sus vanos) por encima de la cumbrera de la nave.
		var nave := HouseDesign.nave_rect(d)
		var tower := HouseDesign.tower_rect(d)
		var arch := HouseDesign.arch_cells(d)
		var open_arch := arch.size() == HouseDesign.ARCH.x * HouseDesign.ARCH.y
		for cell: Vector3i in arch:
			open_arch = open_arch and not blocks.has("%d,%d,%d" % [cell.x, cell.y, cell.z]) \
				and blocks.has("%d,%d,%d" % [cell.x, HouseDesign.ARCH.y + 1, cell.z])
		var door: Dictionary = HouseDesign.door(d)
		check(open_arch and tower.end.y - 1 == nave.position.y and int(door.z) == nave.end.y - 1
			and int(door.x) == center.x and not tower.has_point(Vector2i(int(door.x), int(door.z))),
			"%s: se entra por la nave y un arco la abre a la torre del fondo" % name)
		var nave_roof: Dictionary = HouseDesign.roofs(d)[0]
		var nave_top := int(nave_roof.top) + _peak(nave_roof.levels)
		var low := blocks.has("1,%d,%d" % [HouseDesign.STOREY, nave.position.y + 1]) \
			and HouseDesign.wall_top(d, Vector2i(1, nave.position.y + 1)) == HouseDesign.STOREY
		var altar := blocks.has("%d,1,%d" % [center.x, tower.position.y + 1])
		var no_roof_in_tower := true
		for cell: Vector2i in nave_roof.cells:
			no_roof_in_tower = no_roof_in_tower and not tower.has_point(cell)
		check(low and altar and no_roof_in_tower and floor_row + 1 > nave_top
			and blocks.has("%d,%d,%d" % [center.x, nave_top + 1, tower.end.y - 1]),
			"%s: nave de una planta con su altar, y la torre por encima de su tejado" % name)
		# Los bancos: en la nave, a los lados del pasillo (frente a la puerta y al arco), lejos de la
		# puerta, sin bloques donde van y mirando al altar.
		var inside := HouseDesign.inside_cells(d)
		var seats := HouseDesign.pew_seats(d)
		var pews_ok := seats.size() >= 2 * (int(d.width) - 1) and HouseDesign.pew_boxes(d).size() == HouseDesign.pew_rows(d).size()
		for at: Transform3D in seats:
			var cell := Vector2i(floori(at.origin.x), floori(at.origin.z))
			pews_ok = pews_ok and inside.has(cell) and nave.has_point(cell) and cell.x != center.x \
				and cell.y <= int(door.z) - 1 - HouseDesign.PEW_DOOR_GAP and cell.y > nave.position.y + HouseDesign.PEW_FRONT_GAP \
				and not blocks.has("%d,1,%d" % [cell.x, cell.y]) and not blocks.has("%d,2,%d" % [cell.x, cell.y]) \
				and at.basis.is_equal_approx(Basis.IDENTITY)
		check(pews_ok and seats[0].origin.z < seats[-1].origin.z,
			"%s: bancos en la nave a los lados del pasillo, de delante atrás" % name)
		# Para entrar desde cualquier lado: rodeándola por las esquinas, sin cruzarla, hasta la puerta.
		var size := HouseDesign.span(d)
		var walls := Rect2(Vector2.ONE, Vector2(size))
		var front := HouseDesign.door_front(d)
		var routed := true
		for from: Vector2 in [Vector2(size.x * 0.5, -6.0), Vector2(-3.0, size.y * 0.5), Vector2(size.x + 5.0, 2.0),
				Vector2(size.x * 0.5 + 1.0, size.y + 8.0), Vector2(0.2, 3.0)]:
			var route := HouseDesign.door_route(d, from)
			var last := from
			for p: Vector2 in route:
				routed = routed and not HouseDesign._crosses(last, p, walls)
				last = p
			routed = routed and route.size() <= 3 and last.is_equal_approx(Vector2(front.x, front.z))
		check(routed and front.z > size.y + 1, "%s: se llega a la puerta rodeándola, desde cualquier lado" % name)
		# De delante de la puerta a justo dentro: derecho por el centro del hueco (sin bloque), y dentro.
		var door_in := HouseDesign.door_inside(d)
		var entry := HouseDesign.door(d)
		var gap := Vector3i(int(entry.x), 1, int(entry.z))
		check(HouseDesign.holds(d, door_in) and not HouseDesign.holds(d, front)
			and is_equal_approx(door_in.x, front.x) and absf(door_in.x - (gap.x + 0.5)) < 0.01
			and not blocks.has("%d,%d,%d" % [gap.x, gap.y, gap.z]) and not blocks.has("%d,%d,%d" % [gap.x, 2, gap.z]),
			"%s: de delante de la puerta se entra derecho por el hueco" % name)
	if d.shape == "round" and HouseDesign.hearth_count(d) == 1:
		var at := Vector3i(HouseDesign.hearth(d, 0).floor())
		var mouth := Vector3i((HouseDesign.chimney_mouth(d, 0) / HouseDesign.CELL).floor()) + Vector3i.DOWN
		check(not blocks.has("%d,%d,%d" % [at.x, 1, at.z]) and blocks.has("%d,%d,%d" % [at.x, 0, at.z])
			and blocks.has("%d,%d,%d" % [mouth.x, mouth.y, mouth.z]),
			"%s: el hogar en el centro, sobre el suelo, y el humo por la punta" % name)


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
	check(HouseDesign.normalize({"shape": "round", "diameter": 7, "floors": 2}).diameter == HouseDesign.ROUND_STAIRS
		and HouseDesign.normalize({"shape": "round", "diameter": 8, "floors": 1}).diameter % 2 == 1
		and HouseDesign.normalize({"shape": "tower", "width": 5, "floors": 1, "top": "battlements"}).width == 7
		and HouseDesign.normalize({"shape": "bell", "width": 5}).width == 7
		and HouseDesign.normalize({"shape": "bell", "width": 7, "floors": 1}).floors == 3
		and HouseDesign.normalize({"shape": "bell", "width": 11, "floors": 3}).floors == 4
		and HouseDesign.normalize({"shape": "ell", "length": 9, "width": 9}).length == 13
		and HouseDesign.normalize({"shape": "nada"}).shape == "long",
		"cada forma ajusta sus medidas (escalera, impares, fachada de la L)")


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
	await _check_bell_and_round()


## El campanario levantado cuelga su campana (con la soga hasta la planta baja) y suena; la casa redonda
## pone su hoguera en el centro.
func _check_bell_and_round() -> void:
	var planet := Node3D.new()
	add_child(planet)
	var made: Array = []
	for d: Dictionary in [HouseDesign.normalize({"shape": "bell", "width": 7, "floors": 3}),
			HouseDesign.normalize({"shape": "round", "diameter": 9, "floors": 1})]:
		var placement := Transform3D(Basis.IDENTITY, Vector3(made.size() * 40.0, 0.0, 0.0))
		var grids := GridBlueprint.instantiate(HouseDesign.blueprint(d), planet, placement.origin, placement.basis, true)
		made.append([House.create(planet, placement, d, grids[0].grid_id), grids, d])
	await get_tree().create_timer(House.CHECK + 0.3).timeout
	var tower: House = made[0][0]
	var bell := tower.bell()
	check(bell != null and bell.is_in_group(TowerBell.GROUP), "el campanario acabado cuelga su campana")
	if bell != null:
		var box := UseTarget._local_box(bell)
		var low := (tower.global_transform.affine_inverse() * (bell.global_transform * box.position)).y
		check(low < 1.0 + HouseDesign.ROPE_LOW + 0.2 and box.size.y > 3.0,
			"la soga baja hasta la planta baja (E la tañe desde abajo)")
		check(bell.ring(null) and bell.is_ringing(), "la campana suena al tañerla")
		await get_tree().create_timer(0.5).timeout
		check(absf(bell._swing.rotation.x) > 0.01, "y se balancea")
	var seats := tower.church_seats()
	check(seats.size() == HouseDesign.pew_seats(made[0][2]).size() and not seats[0].is_in_group(RowingBench.GROUP)
		and not seats[0].is_in_group(GameManager.SAVEABLE_GROUP)
		and tower._pews.collision_layer == PhysicsLayers.FURNITURE and tower._pews.get_child_count() == HouseDesign.pew_rows(made[0][2]).size(),
		"la iglesia acabada pone sus bancos: asientos (ni de «A los bancos» ni guardados) y choque solo con el jugador")
	check(tower._decor.mesh != null and tower._decor.mesh.get_surface_count() == 3,
		"la iglesia: madera (tronco de la nave, cruz, viga, marcos), piedra (lajas) y flecos")
	var nave := HouseDesign.nave_rect(made[0][2])
	check(House.containing(get_tree(), tower.global_transform * Vector3(3.5, 1.5, nave.position.y + 2.5)) == tower
		and House.containing(get_tree(), tower.global_transform * Vector3(3.5, 12.5, nave.position.y + 2.5)) == null,
		"lo de dentro de la nave llega a su tejado, no a lo alto de la torre")
	var round: House = made[1][0]
	var fire := round.fire(0)
	check(fire != null and fire.hearth and fire.global_position.distance_to(
		round.global_transform * HouseDesign.hearth(made[1][2], 0)) < 0.01, "la casa redonda tiene su hogar en el centro")
	check(round._decor.mesh != null and round._decor.mesh.get_surface_count() == 2,
		"la casa redonda: madera (pináculo, marcos) y flecos")
	check(House.containing(get_tree(), round.global_transform * Vector3(5.5, 1.5, 5.5)) == round
		and House.containing(get_tree(), round.global_transform * Vector3(1.2, 1.5, 1.2)) == null,
		"lo de dentro de la redonda es su círculo, no su caja")
	for entry: Array in made:
		var house: House = entry[0]
		for i in HouseDesign.hearth_count(entry[2]):
			if house.fire(i) != null:
				house.fire(i).queue_free()
		house.queue_free()
		for g: GridBase in entry[1]:
			GridManager.remove_grid(g.grid_id)
	planet.queue_free()
