class_name HouseDesign
extends RefCounted

## Las medidas de una casa (B → Casas, HouseBuildPanel) y el blueprint que sale de ellas: una casa de la
## edad del hierro, de muros de piedra seca y tejado de paja a cuatro aguas, como las de las islas del
## norte. Se elige:
## - el largo (X, a lo largo de la cumbrera) y el ancho (Z) por fuera de los muros, en m;
## - los pisos (cada uno de STOREY m, con su forjado de tablas y su tramo de escalera);
## - las chimeneas: un hogar en la planta baja pegado al muro de atrás (-Z), con su campana y su cañón de
##   piedra que sube por todos los pisos, arrimado al muro, y sale por el faldón de atrás (una sola, en el
##   centro, frente a la puerta; varias, repartidas a lo largo). En cada hogar arde una hoguera de verdad
##   (House la pone al acabar la obra).
##
## Tiene sus propios materiales, los de la casa de la edad del hierro: piedra seca (muros, suelo y
## chimeneas), bálago (el tejado) y madera curtida (forjados, escalera y la hoja de la puerta). Los
## marcos de la puerta y las ventanas, el escalón, el tronco de la cumbrera, las lajas de las
## limatesas, las coronas de las chimeneas y los flecos del alero no son bloques: los pone House.
##
## Va en celdas de 1 m (CELL) sea cual sea la del martillo: las piezas del tejado y los pisos están
## hechos a esa medida. El ancho es impar para que la cumbrera caiga en una fila de celdas.
##
## En celdas del blueprint (todo desde 0): los muros van de 1 a length en X y de 1 a width en Z, y los
## aleros, una celda más por cada lado (0 y length + 1, width + 1). La fila 0 es el suelo de piedra. El
## piso i tiene el aire en las filas 1 + 3i a 3 + 3i, y el forjado del de encima es una losa de tablas
## en la mitad de arriba de la fila 3 + 3i (2,5 m de techo libre). Los muros llegan a la fila
## height() = 3 · pisos, y el tejado arranca ahí: el anillo k (de 0 a ridge() - 1) va en la fila
## height() + k, con faldones en los lados, esquinas de limatesa en las cuatro esquinas y la cumbrera en
## la fila height() + ridge(), con sus remates de cuatro aguas en los extremos.
##
## La puerta, una hoja de madera curtida (wooden_door) de 1 × 2 (2 × 2 si el largo es par, para que
## quede en el centro), en el centro del muro de +Z; ventanas sin cristal en los cuatro muros de cada
## piso (windows()); la escalera (stair_flights()), de rampas de madera contra un testero, subiendo hacia
## +Z, con un hueco de 2 × 2 en el forjado de encima para no darse en la cabeza. Ver docs/houses.md.

const CELL := 1.0
const WALL := "drystone"
const FLOOR := "drystone"
const ROOF := "straw"
const UPPER_FLOOR := "weathered"
const STAIRS := "weathered"
const TIMBER := "weathered"
## Filas de cada piso (con la losa del forjado en la mitad de arriba de la última).
const STOREY := 3
## Lo que se puede elegir (m por fuera de los muros) y lo que sale al abrir el menú.
const LENGTH := Vector2i(7, 25)
const WIDTH := Vector2i(5, 11)
## Pisos: sin tope (lo de y es solo hasta dónde llegan las flechas del menú, que deja escribir más).
const FLOORS := Vector2i(1, 99)
const MAX_CHIMNEYS := 4
const DEFAULT := {"length": 11, "width": 7, "floors": 1, "chimneys": 1}
## Celdas entre chimeneas (de hogar a hogar): cada hogar ocupa tres, con sus jambas.
const CHIMNEY_GAP := 4
## La fila Z de los hogares y sus cañones: la de dentro, pegada al muro de atrás (z = 1).
const CHIMNEY_Z := 2
## Fila Z donde arranca cada tramo de escalera (sube hacia +Z, tres rampas): una dentro del muro de atrás,
## con la celda de z = 2 de rellano para llegar a su pie de frente.
const STAIR_Z := 3
## El ancho más estrecho con escalera (dos pisos o más): rellano y tres rampas, cuatro celdas por dentro.
const STAIR_WIDTH := 7
## La puerta: alto en celdas, y por dónde se apunta para encajarla (como WoodenDoor.fit la dejaría).
const DOOR_HEIGHT := 2

const _CUBE := BlockDatabase.BLOCK_CUBE_ID
const _SLAB := BlockDatabase.BLOCK_SLAB_ID


## [config] con las medidas dentro de los límites: {"length", "width", "floors", "chimneys"}.
static func normalize(config: Dictionary) -> Dictionary:
	var length := clampi(int(config.get("length", DEFAULT.length)), LENGTH.x, LENGTH.y)
	var floors := maxi(int(config.get("floors", DEFAULT.floors)), FLOORS.x)
	var narrowest := min_width(floors)
	var width := clampi(int(config.get("width", DEFAULT.width)), narrowest, mini(WIDTH.y, length))
	if width % 2 == 0:
		width -= 1
	width = maxi(width, narrowest)
	return {
		"length": length,
		"width": width,
		"floors": floors,
		"chimneys": clampi(int(config.get("chimneys", DEFAULT.chimneys)), 0, max_chimneys(length, floors)),
	}


## El ancho más estrecho con [floors] pisos: con escalera, STAIR_WIDTH.
static func min_width(floors: int) -> int:
	return WIDTH.x if floors <= 1 else STAIR_WIDTH


## De qué columna X a cuál pueden ir los hogares en una casa de [length] y [floors] pisos: lejos de la
## escalera de -X (x = 2 y su hueco en x = 3: la campana de la planta baja, de tres celdas, no lo tapa) y,
## con tres pisos o más, del cañón a la de +X (length - 2 y length - 1). Sin escalera, de 3 a length - 2.
static func chimney_range(length: int, floors: int) -> Vector2i:
	var lo := 3 if floors <= 1 else 5
	var hi := length - 2 if floors < 3 else length - 3
	return Vector2i(lo, hi)


## Las chimeneas que caben: a lo menos CHIMNEY_GAP celdas una de otra en chimney_range().
static func max_chimneys(length: int, floors: int = 1) -> int:
	var span := chimney_range(length, floors)
	if span.y < span.x:
		return 0
	return mini(MAX_CHIMNEYS, (span.y - span.x) / CHIMNEY_GAP + 1)


## Los tramos de escalera, uno por piso salvo el de arriba: {"x": su columna, contra un testero, "beside":
## la columna de al lado, que también se abre en el forjado, "row": la fila de su primera rampa}. Suben
## hacia +Z desde z = STAIR_Z. Van alternando de testero (el de -X, el de +X…): así el de encima nunca
## queda sobre la cabeza de quien sube por el de abajo.
static func stair_flights(design: Dictionary) -> Array[Dictionary]:
	var d := normalize(design)
	var length := int(d.length)
	var out: Array[Dictionary] = []
	for i in int(d.floors) - 1:
		var left := i % 2 == 0
		out.append({"x": 2 if left else length - 1, "beside": 3 if left else length - 2, "row": 1 + STOREY * i})
	return out


## La fila más alta de los muros.
static func height(d: Dictionary) -> int:
	return STOREY * int(d.floors)


## El anillo de la cumbrera: está en la fila height() + ridge() y en z = ridge().
static func ridge(d: Dictionary) -> int:
	return (int(d.width) + 1) / 2


## La fila de arriba del cañón de cada chimenea: sale por el faldón de atrás (el anillo 2, en la fila
## height() + 2) y sube una fila más.
static func chimney_top(d: Dictionary) -> int:
	return height(d) + 3


## Las columnas X de los hogares (chimney_range()), contra el muro de atrás: una sola, en el centro,
## frente a la puerta (o lo más cerca que deje la escalera); varias, a lo menos CHIMNEY_GAP una de otra y,
## si sobra sitio, apartadas de los testeros.
static func chimney_columns(d: Dictionary) -> Array[int]:
	var out: Array[int] = []
	var count := int(d.chimneys)
	var range_x := chimney_range(int(d.length), int(d.floors))
	var span := float(range_x.y - range_x.x)
	if count == 1:
		out.append(clampi((int(d.length) + 1) / 2, range_x.x, range_x.y))
	elif count > 1:
		var spare := span - (count - 1) * CHIMNEY_GAP
		var margin := minf(spare * 0.5, span / (2.0 * count))
		for i in count:
			out.append(range_x.x + roundi(lerpf(margin, span - margin, float(i) / (count - 1))))
	return out


## Dónde arde el hogar de la chimenea [i] (m del blueprint): en el suelo, en el centro de su celda.
static func hearth(d: Dictionary, i: int) -> Vector3:
	return Vector3(chimney_columns(d)[i] + 0.5, 1.0, CHIMNEY_Z + 0.5) * CELL


## La boca del cañón de la chimenea [i] (m del blueprint): el centro de lo alto de su última piedra.
static func chimney_mouth(d: Dictionary, i: int) -> Vector3:
	return Vector3(chimney_columns(d)[i] + 0.5, chimney_top(d) + 1, CHIMNEY_Z + 0.5) * CELL


## Lo de dentro de los muros, del suelo a la cumbrera (m del blueprint).
static func interior(d: Dictionary) -> AABB:
	var top := height(d) + ridge(d) + 1
	return AABB(Vector3(1, 0, 1) * CELL, Vector3(int(d.length), top, int(d.width)) * CELL)


## La puerta: {"x": su primera columna, "width": 1 o 2}.
static func door(d: Dictionary) -> Dictionary:
	var w := 1 if int(d.length) % 2 == 1 else 2
	return {"x": (int(d.length) + 2 - w) / 2, "width": w}


## La línea alta de la cumbrera (m del blueprint), de punta a punta de los remates.
static func ridge_line(d: Dictionary) -> Array[Vector3]:
	var r := ridge(d)
	var y := height(d) + r + 0.5 + ThatchRoofMesh.THICKNESS
	return [Vector3(r + 0.5, y, r + 0.5) * CELL, Vector3(int(d.length) + 1 - r + 0.5, y, r + 0.5) * CELL]


## Las cuatro limatesas (m del blueprint): [desde la esquina del alero, hasta la punta de la cumbrera].
static func hip_lines(d: Dictionary) -> Array:
	var h := height(d) + ThatchRoofMesh.THICKNESS
	var top := ridge_line(d)
	var x1 := float(int(d.length) + 2)
	var z1 := float(int(d.width) + 2)
	return [
		[Vector3(0, h, 0) * CELL, top[0]], [Vector3(0, h, z1) * CELL, top[0]],
		[Vector3(x1, h, 0) * CELL, top[1]], [Vector3(x1, h, z1) * CELL, top[1]],
	]


## Lo que mide por fuera, aleros y chimeneas incluidos (m).
static func outer_size(d: Dictionary) -> Vector3:
	var top := height(d) + ridge(d) + 1
	if int(d.chimneys) > 0:
		top = maxi(top, chimney_top(d) + 1)
	return Vector3(int(d.length) + 2, top, int(d.width) + 2) * CELL


## El blueprint de la casa [design]: una grid de celdas de CELL m con la esquina en el origen, y la hoja
## de la puerta como colocable.
static func blueprint(design: Dictionary) -> Dictionary:
	var d := normalize(design)
	var b := {}
	var length := int(d.length)
	var width := int(d.width)
	var top := height(d)
	var r := ridge(d)

	# El suelo y los muros.
	for x in range(1, length + 1):
		for z in range(1, width + 1):
			_put(b, Vector3i(x, 0, z), _CUBE, FLOOR)
			if x == 1 or x == length or z == 1 or z == width:
				for y in range(1, top + 1):
					_put(b, Vector3i(x, y, z), _CUBE, WALL)

	# Los forjados (losa en la mitad de arriba de la última fila de cada piso) y la escalera: un tramo
	# de tres rampas por piso (stair_flights), subiendo hacia +Z (la rampa sin girar), con un hueco de
	# 2 × 2 en el forjado de encima, sobre las dos primeras rampas y la columna de al lado: con uno de
	# una celda se daba con la cabeza. Arriba se sale de lado, por la tercera.
	var upper_half := Basis(Vector3.RIGHT, PI)
	for i in int(d.floors) - 1:
		var y := STOREY * (i + 1)
		for x in range(2, length):
			for z in range(2, width):
				_put(b, Vector3i(x, y, z), _SLAB, UPPER_FLOOR, upper_half)
	for flight in stair_flights(d):
		var sx: int = flight.x
		var row: int = flight.row
		for j in 3:
			_put(b, Vector3i(sx, row + j, STAIR_Z + j), BlockDatabase.BLOCK_SLOPE_ID, STAIRS)
		for x: int in [sx, flight.beside]:
			for j in 2:
				b.erase(_key(Vector3i(x, row + 2, STAIR_Z + j)))

	_roof(b, length, width, top, r)

	# La puerta.
	var door_info := door(d)
	var dx: int = door_info.x
	var dw: int = door_info.width
	for x in range(dx, dx + dw):
		for y in range(1, DOOR_HEIGHT + 1):
			b.erase(_key(Vector3i(x, y, width)))

	# Las ventanas.
	for window in windows(d):
		b.erase(_key(window.cell))

	# Las chimeneas, pegadas al muro de atrás: el hogar entre dos jambas, la campana encima y el cañón
	# hasta salir por el faldón.
	var cz := CHIMNEY_Z
	for cx in chimney_columns(d):
		for y in range(1, 3):
			_put(b, Vector3i(cx - 1, y, cz), _CUBE, WALL)
			_put(b, Vector3i(cx + 1, y, cz), _CUBE, WALL)
			b.erase(_key(Vector3i(cx, y, cz)))
		for x in range(cx - 1, cx + 2):
			_put(b, Vector3i(x, 3, cz), _CUBE, WALL)
		for y in range(3, chimney_top(d) + 1):
			_put(b, Vector3i(cx, y, cz), _CUBE, WALL)

	var props := [_door_prop(width, dx, dw)]
	return {
		"version": GridBlueprint.FORMAT_VERSION,
		"dynamic": false,
		"bounds_min": [0.0, 0.0, 0.0],
		"bounds_max": _bounds_max(b),
		"block_count": b.size(),
		"prop_count": props.size(),
		"grids": [{"cell_size": CELL, "blocks": b, "props": props, "materials": {}}],
	}


## Las ventanas, huecos de una celda en la fila del medio de cada piso: a los lados de la puerta cada tres
## celdas, en el muro de atrás (no detrás de las chimeneas), encima de la puerta en los pisos de arriba y
## en el centro de los testeros. Cada una: {"cell": la celda del hueco, "n": hacia
## fuera}.
static func windows(design: Dictionary) -> Array[Dictionary]:
	var d := normalize(design)
	var length := int(d.length)
	var width := int(d.width)
	var r := ridge(d)
	var door_info := door(d)
	var dx: int = door_info.x
	var dw: int = door_info.width
	var columns: Array[int] = []
	var x_left := dx - 2
	while x_left >= 2:
		columns.append(x_left)
		x_left -= 3
	var x_right := dx + dw + 1
	while x_right <= length - 1:
		columns.append(x_right)
		x_right += 3
	# En el muro de atrás, no detrás de una chimenea.
	var behind := {}
	for cx in chimney_columns(d):
		for x in range(cx - 1, cx + 2):
			behind[x] = true
	var out: Array[Dictionary] = []
	for i in int(d.floors):
		var y := 2 + STOREY * i
		for x in columns:
			out.append({"cell": Vector3i(x, y, width), "n": Vector3i(0, 0, 1)})
			if not behind.has(x):
				out.append({"cell": Vector3i(x, y, 1), "n": Vector3i(0, 0, -1)})
		for x in range(dx, dx + dw):
			if not behind.has(x):
				out.append({"cell": Vector3i(x, y, 1), "n": Vector3i(0, 0, -1)})
			if i > 0:
				out.append({"cell": Vector3i(x, y, width), "n": Vector3i(0, 0, 1)})
		out.append({"cell": Vector3i(1, y, r), "n": Vector3i(-1, 0, 0)})
		out.append({"cell": Vector3i(length, y, r), "n": Vector3i(1, 0, 0)})
	return out


## Lo que cuesta levantarla (id de objeto → cantidad).
static func cost(design: Dictionary) -> Dictionary:
	return BuildCost.of_blueprint(blueprint(design))


## El tejado a cuatro aguas sobre muros de [length] × [width] que llegan a la fila [top]: un anillo de
## piezas por fila hasta la cumbrera.
static func _roof(b: Dictionary, length: int, width: int, top: int, r: int) -> void:
	var slope := BlockDatabase.BLOCK_THATCH_SLOPE_ID
	var hip := BlockDatabase.BLOCK_THATCH_HIP_ID
	for k in r:
		var y := top + k
		var x0 := k
		var x1 := length + 1 - k
		var z0 := k
		var z1 := width + 1 - k
		# Las esquinas: la pieza sube hacia +X +Z; girada, hacia dentro desde cada esquina.
		_put(b, Vector3i(x0, y, z0), hip, ROOF)
		_put(b, Vector3i(x1, y, z0), hip, ROOF, Basis(Vector3.UP, -PI * 0.5))
		_put(b, Vector3i(x0, y, z1), hip, ROOF, Basis(Vector3.UP, PI * 0.5))
		_put(b, Vector3i(x1, y, z1), hip, ROOF, Basis(Vector3.UP, PI))
		# Los faldones de los lados largos (suben hacia la cumbrera en Z) y los de los testeros (en X).
		for x in range(x0 + 1, x1):
			_put(b, Vector3i(x, y, z0), slope, ROOF)
			_put(b, Vector3i(x, y, z1), slope, ROOF, Basis(Vector3.UP, PI))
		for z in range(z0 + 1, z1):
			_put(b, Vector3i(x0, y, z), slope, ROOF, Basis(Vector3.UP, PI * 0.5))
			_put(b, Vector3i(x1, y, z), slope, ROOF, Basis(Vector3.UP, -PI * 0.5))
	# La cumbrera, a lo largo de X, con los remates de cuatro aguas en sus puntas.
	var first := r
	var last := length + 1 - r
	for x in range(first, last + 1):
		var cell := Vector3i(x, top + r, r)
		if x == first and x == last:
			_put(b, cell, BlockDatabase.BLOCK_THATCH_APEX_ID, ROOF)
		elif x == first:
			_put(b, cell, BlockDatabase.BLOCK_THATCH_RIDGE_END_ID, ROOF)
		elif x == last:
			_put(b, cell, BlockDatabase.BLOCK_THATCH_RIDGE_END_ID, ROOF, Basis(Vector3.UP, PI))
		else:
			_put(b, cell, BlockDatabase.BLOCK_THATCH_RIDGE_ID, ROOF)


## La hoja de la puerta en el hueco de [dw] celdas que empieza en la columna [dx] del muro de +Z (fila
## [width]), como la encajaría WoodenDoor.fit apuntando a la jamba de la izquierda desde fuera: a ras
## de la cara de fuera del muro, con las bisagras en esa jamba.
static func _door_prop(width: int, dx: int, dw: int) -> Dictionary:
	var flush := (1.0 - DoorMesh.THICKNESS) * 0.5
	var origin := Vector3(dx + 0.5 + (dw - 1) * 0.5, 1.0, width + 0.5 + flush) * CELL
	return {
		"cell": [dx - 1, DOOR_HEIGHT, width],
		"face": [1, 0, 0],
		"item_id": String(DoorDesign.DOOR),
		"local_transform": GridBase._transform_to_array(Transform3D(Basis.IDENTITY, origin)),
		"state": {"cell": CELL, "width": dw, "height": DOOR_HEIGHT, "hinge": -1, "finish": String(DoorMesh.WEATHERED)},
	}


## Pone un bloque en [b] (las claves y el formato de GridBlueprint), con el giro redondeado; [mirror]:
## el eje local que se refleja (-1 ninguno).
static func _put(b: Dictionary, c: Vector3i, id: int, material: String, rot := Basis.IDENTITY, mirror := -1) -> void:
	var basis := []
	for axis in [rot.x, rot.y, rot.z]:
		for i in 3:
			basis.append(snappedf(axis[i], 0.000001))
	var info := {"block_id": id, "material_id": material, "rotation_basis": basis, "mirrored": mirror >= 0,
		"mirror_axis": mirror}
	b[_key(c)] = info


static func _key(c: Vector3i) -> String:
	return "%d,%d,%d" % [c.x, c.y, c.z]


static func _bounds_max(b: Dictionary) -> Array:
	var hi := Vector3i.ZERO
	for key: String in b:
		var p := key.split(",")
		hi = hi.max(Vector3i(int(p[0]), int(p[1]), int(p[2])))
	return [(hi.x + 1) * CELL, (hi.y + 1) * CELL, (hi.z + 1) * CELL]
