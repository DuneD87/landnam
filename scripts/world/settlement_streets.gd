class_name SettlementStreets extends RefCounted

## Las calles y la plaza de las villas (SettlementLayout._plan_streets), pintadas por el propio terreno
## con el material de las sendas: el mismo borde, la misma mezcla por altura, mojadas con la lluvia y
## tapadas por la nieve, y sin hierba encima. No hay malla: se pasan a los sombreadores como tramos
## (shaders/lib/settlement_streets.gdshaderinc) en una textura global, en coordenadas canónicas (mundo
## + desplazamiento del origen flotante), y planet_biomes.gdshader y grass_wind.gdshader miran la
## distancia a ellos. SettlementManager pone las de una villa con su cerca (show) y las quita con ella
## (hide). Las calzadas del jugador (Road) van en la misma textura, detrás de las de las villas
## (set_roads), con lo hecho de cada tramo: el terreno pinta un tramo a medias, a medias.
##
## Cada calle del plano es su eje leído en el suelo cada 2,5 m; aquí se queda con los puntos que la
## apartan más de SIMPLIFY de la recta (sube y baja con el suelo), para no gastar MAX tramos.

## Tramos como mucho entre todas las villas y calzadas cercanas.
const MAX := 192
const SIMPLIFY := 0.25
## La rejilla que reparte los tramos: los sombreadores miran, por píxel, solo los de su celda en vez de
## todos (con una muralla son decenas, y recorrerlos enteros en cada píxel del terreno y cada vértice de
## la hierba costaba unos 2 ms de GPU). Es plana: se quita el eje en que menos se extienden los tramos y
## cada celda es una columna a lo largo de él. GRID celdas por lado como mucho, de CELL_MIN m o más; un
## tramo entra en las celdas que tiene a menos de su medio ancho + REACH, que es hasta donde el terreno
## funde su borde (de lejos, con la huella del píxel). Las mismas constantes en
## settlement_streets.gdshaderinc.
const GRID := 64
const CELL_MIN := 6.0
const REACH := 8.0
## La lista de tramos por celda: LIST_WIDTH × LIST_ROWS entradas como mucho (un tramo sale una vez por
## cada celda que toca).
const LIST_WIDTH := 256
const LIST_ROWS := 32

## Los tramos de cada villa: v -> [[a, b, medio ancho]] (canónicos).
static var _shown := {}
## Los de las calzadas cercanas (Road._paint): [[a, b, medio ancho, hecho (0-1)]], de la más cercana a la
## más lejana.
static var _roads: Array = []
static var _texture: ImageTexture
static var _cells_texture: ImageTexture
static var _origin: FloatingOrigin


## Las variables globales del shader, por si project.godot no las trae (el editor puede haberlo
## reescrito): sin ellas no compilan el terreno ni la hierba. Antes de cargar el planeta.
static func register_globals() -> void:
	for entry in [[&"settlement_streets", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, null],
			[&"settlement_street_cells", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, null],
			[&"settlement_street_grid", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO],
			[&"settlement_street_count", RenderingServer.GLOBAL_VAR_TYPE_INT, 0],
			[&"settlement_street_bounds", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO]]:
		if not ProjectSettings.has_setting("shader_globals/" + String(entry[0])):
			RenderingServer.global_shader_parameter_add(entry[0], entry[1], entry[2])


## Pinta las calles y la plaza de la villa [v] (su plano [plan]); [frame]: el global_transform del
## terreno (el plano va en su marco).
static func show(v: int, plan: Dictionary, frame: Transform3D) -> void:
	var to := Transform3D(frame.basis, frame.origin + _offset())
	_shown[v] = segments(plan, to)
	_upload()


static func hide(v: int) -> void:
	if _shown.erase(v):
		_upload()


static func clear() -> void:
	_shown.clear()
	_roads = []
	if _texture != null:
		_upload()


## Los tramos de las calzadas del jugador (Road): [[a, b, medio ancho, hecho]] (canónicos).
static func set_roads(segments: Array) -> void:
	# Road._paint las pasa cada medio segundo: sin cambios no hay nada que subir.
	if segments == _roads:
		return
	_roads = segments
	_upload()


## Solo las calzadas terminadas en el radio de búsqueda de GroundPath (coordenadas canónicas).
static func finished_roads_near(p: Vector3, radius: float) -> Array:
	var result: Array = []
	for seg: Array in _roads:
		if float(seg[3]) >= 1.0 and _edge(p, seg) <= radius:
			result.append(seg)
	return result


## Metros de [p] (canónica) al borde de la calle o la calzada terminada más cercana: negativo dentro,
## INF lejos de todas. Lo mismo que settlement_street_edge del shader, sin el ruido del borde.
static func edge_at(p: Vector3) -> float:
	var best := INF
	for v: int in _shown:
		for seg: Array in _shown[v]:
			best = minf(best, _edge(p, seg))
	for seg: Array in _roads:
		if float(seg[3]) >= 1.0:
			best = minf(best, _edge(p, seg))
	return best


static func _edge(p: Vector3, seg: Array) -> float:
	return Geometry3D.get_closest_point_to_segment(p, seg[0], seg[1]).distance_to(p) - float(seg[2])


## Los tramos de [plan] en [frame]: [[a, b, medio ancho]], la plaza como un tramo de un punto.
static func segments(plan: Dictionary, frame: Transform3D) -> Array:
	var out: Array = []
	for street: Dictionary in plan.get("streets", []):
		var line := _simplify(street.points, SIMPLIFY)
		var half := float(street.width) * 0.5
		for i in line.size() - 1:
			out.append([frame * line[i], frame * line[i + 1], half])
	var plaza: Dictionary = plan.get("plaza", {})
	if not plaza.is_empty():
		var at := frame * (plaza.center as Vector3)
		out.append([at, at, float(plaza.radius)])
	return out


## [points] sin los que, quitados, no la apartan más de [tolerance] (Douglas-Peucker).
static func _simplify(points: PackedVector3Array, tolerance: float) -> PackedVector3Array:
	if points.size() < 3:
		return points
	var a := points[0]
	var b := points[points.size() - 1]
	var worst := -1
	var far := tolerance
	for i in range(1, points.size() - 1):
		var d := Geometry3D.get_closest_point_to_segment(points[i], a, b).distance_to(points[i])
		if d > far:
			far = d
			worst = i
	if worst < 0:
		return PackedVector3Array([a, b])
	var head := _simplify(points.slice(0, worst + 1), tolerance)
	head.append_array(_simplify(points.slice(worst), tolerance).slice(1))
	return head


## Desplazamiento del origen flotante (global canónico = global actual + esto).
static func _offset() -> Vector3:
	if _origin == null or not is_instance_valid(_origin):
		var tree := Engine.get_main_loop() as SceneTree
		_origin = tree.get_first_node_in_group(&"floating_origin_manager") as FloatingOrigin if tree != null else null
	return _origin.total_offset if _origin != null else Vector3.ZERO


static func _upload() -> void:
	var all: Array = []
	for v: int in _shown:
		all.append_array(_shown[v])
	all.append_array(_roads)
	if all.size() > MAX:
		push_warning("[settlements] más de %d tramos de calle y calzada cerca: sobran." % MAX)
		all.resize(MAX)
	var count := all.size()
	var low := Vector3.INF
	var high := -Vector3.INF
	for seg: Array in all:
		var a: Vector3 = seg[0]
		var b: Vector3 = seg[1]
		var half: float = seg[2]
		low = low.min(a.min(b) - Vector3.ONE * half)
		high = high.max(a.max(b) + Vector3.ONE * half)

	# La rejilla: sus dos ejes, su esquina y su celda.
	var size := high - low if count > 0 else Vector3.ZERO
	var drop := size.min_axis_index()
	var ax := (drop + 1) % 3
	var ay := (drop + 2) % 3
	var origin := (Vector2(low[ax], low[ay]) if count > 0 else Vector2.ZERO) - Vector2.ONE * REACH
	var cell := maxf(CELL_MIN, (maxf(size[ax], size[ay]) + REACH * 2.0) / GRID)
	# Celda (y * GRID + x) -> los tramos que le tocan, en su orden (el más cercano de dos iguales es el
	# primero, como al recorrerlos todos).
	var lists := {}
	for i in count:
		var seg: Array = all[i]
		var a := Vector2((seg[0] as Vector3)[ax], (seg[0] as Vector3)[ay]) - origin
		var b := Vector2((seg[1] as Vector3)[ax], (seg[1] as Vector3)[ay]) - origin
		var reach := float(seg[2]) + REACH
		var from := ((a.min(b) - Vector2.ONE * reach) / cell).floor()
		var to := ((a.max(b) + Vector2.ONE * reach) / cell).floor()
		# Del centro de la celda a su esquina: lo que le falta al centro para hablar por toda ella.
		var far := reach + cell * 0.7072
		for cy in range(maxi(int(from.y), 0), mini(int(to.y), GRID - 1) + 1):
			for cx in range(maxi(int(from.x), 0), mini(int(to.x), GRID - 1) + 1):
				var center := (Vector2(cx, cy) + Vector2(0.5, 0.5)) * cell
				if Geometry2D.get_closest_point_to_segment(center, a, b).distance_to(center) > far:
					continue
				var key := cy * GRID + cx
				if not lists.has(key):
					lists[key] = []
				(lists[key] as Array).append(i)

	# Fila par, el principio de cada tramo (xyz) y su medio ancho (w); la impar de debajo, su final (xyz)
	# y lo hecho de él (w; las calles de las villas, enteras).
	var cells := PackedFloat32Array()
	cells.resize(GRID * GRID * 2)
	var list := PackedFloat32Array()
	list.resize(LIST_WIDTH * LIST_ROWS * 2 * 4)
	var used := 0
	for key: int in lists:
		var ids: Array = lists[key]
		if used + ids.size() > LIST_WIDTH * LIST_ROWS:
			push_warning("[settlements] la lista de tramos por celda no da más: sobran calles y calzadas.")
			break
		cells[key * 2] = used
		cells[key * 2 + 1] = ids.size()
		for i: int in ids:
			var seg: Array = all[i]
			var a: Vector3 = seg[0]
			var b: Vector3 = seg[1]
			@warning_ignore("integer_division")
			var at := ((used / LIST_WIDTH) * 2 * LIST_WIDTH + used % LIST_WIDTH) * 4
			list[at] = a.x
			list[at + 1] = a.y
			list[at + 2] = a.z
			list[at + 3] = float(seg[2])
			at += LIST_WIDTH * 4
			list[at] = b.x
			list[at + 1] = b.y
			list[at + 2] = b.z
			list[at + 3] = float(seg[3]) if seg.size() > 3 else 1.0
			used += 1

	var list_image := Image.create_from_data(LIST_WIDTH, LIST_ROWS * 2, false, Image.FORMAT_RGBAF, list.to_byte_array())
	var cells_image := Image.create_from_data(GRID, GRID, false, Image.FORMAT_RGF, cells.to_byte_array())
	if _texture == null:
		_texture = ImageTexture.create_from_image(list_image)
		_cells_texture = ImageTexture.create_from_image(cells_image)
		RenderingServer.global_shader_parameter_set(&"settlement_streets", _texture)
		RenderingServer.global_shader_parameter_set(&"settlement_street_cells", _cells_texture)
	else:
		_texture.update(list_image)
		_cells_texture.update(cells_image)
	RenderingServer.global_shader_parameter_set(&"settlement_street_grid", Vector4(origin.x, origin.y, 1.0 / cell, drop))
	RenderingServer.global_shader_parameter_set(&"settlement_street_count", count)
	var bounds := Vector4.ZERO
	if count > 0:
		# Algo más: el borde de la senda se ensancha con ruido.
		var mid := (low + high) * 0.5
		bounds = Vector4(mid.x, mid.y, mid.z, (high - low).length() * 0.5 + 2.0)
	RenderingServer.global_shader_parameter_set(&"settlement_street_bounds", bounds)
