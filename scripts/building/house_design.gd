class_name HouseDesign
extends RefCounted

## Las medidas de una casa (B → Casas, HouseBuildPanel) y el blueprint que sale de ellas: casas y torres
## de la edad del hierro, de muros de piedra seca y tejado de paja, como las de las islas del norte. Hay
## varias formas ("shape"), cada una con sus medidas (fields):
## - "long", la casa larga: largo (X, a lo largo de la cumbrera) y ancho (Z), pisos y chimeneas;
## - "ell", la casa en L: la casa larga con un ala de su mismo ancho que sale hacia delante (+Z) desde el
##   testero de +X ("wing", lo que sale); el tejado hace limahoya en el rincón;
## - "round", redonda: un círculo de "diameter" m, escalonado en bloques con rampas giradas
##   (de pie, como medio bloque en diagonal) en cada rincón del escalón para redondearlo. De un piso es
##   la casa redonda, con el hogar en el centro y el humo saliendo por la punta del tejado; de más, una
##   torre;
## - "tower", la torre cuadrada, de "width" m de lado;
## - "bell", la iglesia del campanario: una nave de una planta, larga en Z con su tejado a cuatro aguas y
##   la puerta en su fachada (+Z), y al fondo (-Z), centrada, la torre del campanario: cuadrada, de
##   "width" m de lado y los pisos que se quieran, con la sala de la campana arriba, abierta en vanos por
##   los cuatro lados, y su propio tejado en punta. Un arco abre la nave a la planta baja de la torre,
##   donde está el altar de piedra (la torre sobre el presbiterio). La nave sale de la torre (NAVE_SPARE,
##   NAVE_LONGER): lo que se elige es la torre. La campana (TowerBell, la pone House) se toca con E,
##   también desde la planta baja por su soga, y llama a los colonos a la base.
## Las torres ("round" y "tower") acaban en tejado de paja o en almenas ("top"): una azotea de tablas con
## su parapeto, a la que sube un tramo más de escalera.
##
## Tienen sus propios materiales, los de la casa de la edad del hierro: piedra seca (muros, suelo,
## chimeneas y almenas), bálago (el tejado) y madera curtida (forjados, escalera y la hoja de la puerta).
## Los marcos de la puerta y las ventanas, el escalón, el tronco de la cumbrera, las lajas de las
## limatesas, las coronas de las chimeneas, el pináculo de la punta, la viga de la campana y los flecos
## del alero no son bloques: los pone House.
##
## Va en celdas de 1 m (CELL) sea cual sea la del martillo: las piezas del tejado y los pisos están
## hechos a esa medida. Los anchos (y el diámetro) son impares para que la cumbrera y la puerta caigan en
## una fila de celdas.
##
## En celdas del blueprint (todo desde 0): la planta (footprint) va de 1 a lo que mida en X y en Z, y los
## aleros, una celda más por cada lado. La fila 0 es el suelo de piedra. El piso i tiene el aire en las
## filas 1 + 3i a 3 + 3i, y el forjado del de encima es una losa de tablas en la mitad de arriba de la
## fila 3 + 3i (2,5 m de techo libre). Los muros llegan a la fila height() y el tejado arranca ahí: es una
## capa de paja sobre la distancia (la mayor de las de los dos ejes) a lo de fuera de la planta crecida
## un bloque (los aleros), así que cada celda del tejado está en la fila height() + su anillo y lleva la
## pieza que le toca según qué vecinas quedan más bajas (faldón, limatesa, limahoya, cumbrera...: ver
## ThatchRoofMesh.PIECE_MASKS).
##
## La puerta, una hoja de madera curtida (wooden_door) de 1 × 2 (2 × 2 si cae en un tramo par, para que
## quede en el centro), en el muro de +Z; ventanas sin cristal en la fila del medio de cada piso
## (windows()); la escalera (stair_flights()), de rampas de madera contra un muro, subiendo hacia +Z, con
## un hueco de 2 × 2 en el forjado de encima para no darse en la cabeza. Ver docs/houses.md.

const CELL := 1.0
const WALL := "drystone"
const FLOOR := "drystone"
const ROOF := "straw"
const UPPER_FLOOR := "weathered"
const STAIRS := "weathered"
const TIMBER := "weathered"
## Filas de cada piso (con la losa del forjado en la mitad de arriba de la última).
const STOREY := 3
## Las formas, en el orden del menú, y cómo acaban arriba las torres.
const SHAPES: Array[String] = ["long", "ell", "round", "tower", "bell"]
const TOPS: Array[String] = ["thatch", "battlements"]
## Lo que se puede elegir (m por fuera de los muros) y lo que sale al abrir el menú.
const LENGTH := Vector2i(7, 25)
const WIDTH := Vector2i(5, 11)
const WING := Vector2i(3, 15)
const DIAMETER := Vector2i(7, 17)
## Pisos: sin tope (lo de y es solo hasta dónde llegan las flechas del menú, que deja escribir más).
const FLOORS := Vector2i(1, 99)
const MAX_CHIMNEYS := 4
const DEFAULT := {"shape": "long", "length": 11, "width": 7, "wing": 4, "diameter": 9, "floors": 1,
	"chimneys": 1, "top": "thatch"}
## Los pisos con los que sale cada forma al elegirla en el menú.
const SHAPE_FLOORS := {"long": 1, "ell": 1, "round": 1, "tower": 3, "bell": 3}
## La nave de la iglesia: lo que es más ancha que la torre y lo que es más larga que ancha (m).
const NAVE_SPARE := 2
const NAVE_LONGER := 4
## El arco de la nave a la torre: ancho y alto (celdas).
const ARCH := Vector2i(3, 2)
## Los bancos de la nave (m): alto del asiento (a la medida de la pose sentada, ChurchSeat.HIPS: las
## nalgas sobre la tabla; los de piernas largas, con los pies en el suelo, y los de cortas, casi), del
## respaldo, fondo del asiento y grueso de las tablas; dónde va el asiento en su fila de celdas (el
## centro, desde el lado de -Z: delante queda sitio para las piernas).
const PEW_SEAT := 0.49
const PEW_BACK := 1.0
const PEW_DEPTH := 0.42
const PEW_BOARD := 0.05
const PEW_Z := 0.45
## Filas libres de bancos delante del arco y detrás de la puerta.
const PEW_FRONT_GAP := 1
const PEW_DOOR_GAP := 2
## Celdas entre chimeneas (de hogar a hogar): cada hogar ocupa tres, con sus jambas.
const CHIMNEY_GAP := 4
## La fila Z de los hogares y sus cañones: la de dentro, pegada al muro de atrás (z = 1).
const CHIMNEY_Z := 2
## Fila Z donde arranca cada tramo de escalera de las casas larga y en L (sube hacia +Z, tres rampas):
## una dentro del muro de atrás, con la celda de z = 2 de rellano para llegar a su pie de frente.
const STAIR_Z := 3
## El ancho más estrecho con escalera: rellano y tres rampas, cuatro celdas por dentro.
const STAIR_WIDTH := 7
## El diámetro más pequeño de una redonda con escalera (cabe un tramo a cada lado).
const ROUND_STAIRS := 9
## Lo que queda de fachada de la casa en L como poco (m del largo que no tapa el ala).
const ELL_FRONT := 4
## La puerta: alto en celdas.
const DOOR_HEIGHT := 2
## Las filas de la sala de la campana (sobre el último piso): dos de vanos y una de dintel.
const BELFRY := 3
## La soga de la campana acaba a esto (m) sobre el suelo de la planta baja.
const ROPE_LOW := 1.1
## Donde se juntan los colonos al tocar la campana: m delante de la puerta.
const MUSTER_AHEAD := 4.0
## Para entrar: el punto delante de la puerta (m fuera del muro) y lo que se aparta de los muros quien
## rodea la casa hasta él (door_route).
const ENTRY_AHEAD := 1.5
const ROUTE_MARGIN := 1.3
## Lo que se entra (m) desde la cara de dentro del muro de la puerta: door_inside.
const DOOR_IN := 0.6

const _CUBE := BlockDatabase.BLOCK_CUBE_ID
const _SLAB := BlockDatabase.BLOCK_SLAB_ID
const _SLOPE := BlockDatabase.BLOCK_SLOPE_ID
const _UPPER_HALF := Basis(Vector3.RIGHT, PI)

## Lo que ya se ha calculado de cada medida (str(normalize(d)) → {"fp", "walls", "levels"...}).
static var _memo := {}
## Las piezas del tejado por los vecinos más bajos: máscara → [id, giro, eje reflejado o -1].
static var _pieces := {}
## Guarda _memo y _pieces: los poblados sacan casas en hilos (SettlementLayout, SettlementWalls).
static var _lock := Mutex.new()


# --- Medidas ---------------------------------------------------------------------------------------

## [config] con las medidas dentro de los límites: "shape", "top" y todas las de cualquier forma
## (las que la forma no usa quedan como vengan, dentro de sus límites).
static func normalize(config: Dictionary) -> Dictionary:
	var shape := str(config.get("shape", DEFAULT.shape))
	if shape not in SHAPES:
		shape = DEFAULT.shape
	var top := str(config.get("top", DEFAULT.top))
	if top not in TOPS:
		top = DEFAULT.top
	var d := {"shape": shape, "top": top}
	# Los huecos de más (una torre de muralla, WallDesign: las puertas al adarve), si los lleva.
	var extra: Array = config.get("openings", [])
	if not extra.is_empty():
		var cells: Array = []
		for cell: Variant in extra:
			if cell is Array and (cell as Array).size() == 3:
				cells.append([int(cell[0]), int(cell[1]), int(cell[2])])
			elif cell is Vector3i:
				cells.append([cell.x, cell.y, cell.z])
		d["openings"] = cells
	for axis: String in ["floors", "length", "width", "wing", "diameter", "chimneys"]:
		d[axis] = int(config.get(axis, DEFAULT[axis]))
	# En el orden en que dependen unas de otras: el ancho de la casa larga no pasa del largo; el largo de
	# la L, del ancho más su fachada.
	# Los pisos de la iglesia, del alto de su nave (que sale de la torre).
	var order := ["floors", "length", "width", "wing", "diameter", "chimneys"]
	if shape == "ell":
		order = ["floors", "width", "length", "wing", "diameter", "chimneys"]
	elif shape == "bell":
		order = ["width", "floors", "length", "wing", "diameter", "chimneys"]
	for axis: String in order:
		var bounds := limit(d, axis)
		var value := clampi(int(d[axis]), bounds.x, maxi(bounds.x, bounds.y))
		if axis in ["width", "diameter"] and value % 2 == 0:
			value = value - 1 if value - 1 >= bounds.x else value + 1
		d[axis] = value
	return d


## Las medidas que se eligen en el menú para la forma [shape], en su orden.
static func fields(shape: String) -> Array[String]:
	match shape:
		"ell":
			return ["length", "width", "wing", "floors", "chimneys"]
		"round":
			return ["diameter", "floors", "top"]
		"tower":
			return ["width", "floors", "top"]
		"bell":
			return ["width", "floors"]
	return ["length", "width", "floors", "chimneys"]


## Entre qué valores puede ir la medida [axis] con las demás de [d].
static func limit(d: Dictionary, axis: String) -> Vector2i:
	var shape := str(d.get("shape", "long"))
	var floors := int(d.get("floors", 1))
	match axis:
		"floors":
			if shape == "bell":
				return Vector2i(church_floors(int(d.get("width", WIDTH.x))), FLOORS.y)
			return FLOORS
		"length":
			if shape == "ell":
				return Vector2i(maxi(LENGTH.x, int(d.width) + ELL_FRONT), LENGTH.y)
			return LENGTH
		"width":
			match shape:
				"long":
					return Vector2i(min_width(floors), mini(WIDTH.y, int(d.length)))
				"ell":
					return Vector2i(min_width(floors), WIDTH.y)
				"tower":
					return Vector2i(STAIR_WIDTH if _flight_count(d) > 0 else WIDTH.x, WIDTH.y)
				"bell":
					return Vector2i(STAIR_WIDTH, WIDTH.y)
			return WIDTH
		"wing":
			return WING
		"diameter":
			return Vector2i(ROUND_STAIRS if _flight_count(d) > 0 else DIAMETER.x, DIAMETER.y)
		"chimneys":
			if shape in ["long", "ell"]:
				return Vector2i(0, max_chimneys(int(d.length), floors))
			return Vector2i.ZERO
	return Vector2i.ZERO


## Los pisos de la torre de la iglesia de [width] m de lado como poco: que la sala de la campana quede
## por encima de la cumbrera de la nave (sus vanos, sobre la paja).
static func church_floors(width: int) -> int:
	var ridge_row := STOREY + (width + NAVE_SPARE + 1) / 2
	return (ridge_row - 1) / STOREY + 1


## El ancho más estrecho de la casa larga o en L con [floors] pisos: con escalera, STAIR_WIDTH.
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


## Si acaba en almenas (una torre con "top" = "battlements").
static func battlements(d: Dictionary) -> bool:
	return str(d.get("top", "thatch")) == "battlements" and str(d.get("shape", "long")) in ["round", "tower"]


## Si lleva tejado de paja.
static func thatched(d: Dictionary) -> bool:
	return not battlements(d)


## Si sus hogares son chimeneas contra el muro de atrás (casa larga y en L).
static func has_stacks(d: Dictionary) -> bool:
	return str(d.get("shape", "long")) in ["long", "ell"]


## La caja de la planta (m del blueprint, desde 1): lo que mide en X y en Z.
static func span(d: Dictionary) -> Vector2i:
	match str(d.shape):
		"ell":
			return Vector2i(int(d.length), int(d.width) + int(d.wing))
		"round":
			return Vector2i(int(d.diameter), int(d.diameter))
		"tower":
			return Vector2i(int(d.width), int(d.width))
		"bell":
			var nave := nave_rect(d)
			return Vector2i(nave.size.x, nave.size.y + int(d.width) - 1)
	return Vector2i(int(d.length), int(d.width))


## La nave de la iglesia (celdas de la planta): NAVE_SPARE m más ancha que la torre y NAVE_LONGER más
## larga que ancha, delante de la torre: su muro de atrás es el de delante de la torre (lo comparten), y
## el de delante, la fachada con la puerta.
static func nave_rect(d: Dictionary) -> Rect2i:
	var w := int(d.width) + NAVE_SPARE
	return Rect2i(1, int(d.width), w, w + NAVE_LONGER)


## La torre (celdas de la planta): en la iglesia, al fondo de la nave (-Z) y centrada; en las demás, toda
## la planta.
static func tower_rect(design: Dictionary) -> Rect2i:
	var d := normalize(design)
	if str(d.shape) != "bell":
		return Rect2i(Vector2i.ONE, span(d))
	var w := int(d.width)
	return Rect2i(1 + NAVE_SPARE / 2, 1, w, w)


## La fila más alta de los muros: la del alero (en la iglesia, la de la torre: el dintel de la sala de la
## campana).
static func height(d: Dictionary) -> int:
	return STOREY * int(d.floors) + (BELFRY if str(d.shape) == "bell" else 0)


## La fila más alta del muro [c]: en la iglesia, los de la nave llegan a la de un piso.
static func wall_top(design: Dictionary, c: Vector2i) -> int:
	var d := normalize(design)
	if str(d.shape) == "bell" and not tower_rect(d).has_point(c):
		return STOREY
	return height(d)


## El anillo más alto del tejado de arriba (en la casa larga, el de la cumbrera: está en la fila height()
## + ridge() y en z = ridge(); en la iglesia, la punta de la torre). 0 con almenas.
static func ridge(d: Dictionary) -> int:
	if not thatched(d):
		return 0
	return _peak(roof_levels(d))


static func _peak(levels: Dictionary) -> int:
	var top := 0
	for k: int in levels.values():
		top = maxi(top, k)
	return top


## La fila de arriba del cañón de cada chimenea: sale por el faldón de atrás (el anillo 2, en la fila
## height() + 2) y sube una fila más.
static func chimney_top(d: Dictionary) -> int:
	return height(d) + 3


# --- La planta -------------------------------------------------------------------------------------

## Las celdas (x, z) de la planta: Dictionary Vector2i → true.
static func footprint(design: Dictionary) -> Dictionary:
	return _cached(design).fp


## Las celdas de los muros: las de la planta que tocan lo de fuera (en lo redondo, solo por los lados; en
## lo demás, también por las esquinas, que el rincón de la L quede cerrado).
static func walls(design: Dictionary) -> Dictionary:
	return _cached(design).walls


## Las celdas de dentro: la planta sin los muros.
static func inside_cells(design: Dictionary) -> Dictionary:
	return _cached(design).inside


## Las celdas de dentro con pisos encima (forjados y escalera): todas, o en la iglesia, las de la torre.
static func deck_cells(design: Dictionary) -> Dictionary:
	return _cached(design).deck


## Los rincones de los escalones de lo redondo, fuera de la planta: celda → hacia dónde queda la planta
## (Vector2i(±1, ±1)). Llevan una rampa de pie en diagonal que redondea el muro.
static func notches(design: Dictionary) -> Dictionary:
	return _cached(design).notches


## El anillo de cada celda del tejado de arriba (Vector2i → int): la planta crecida un bloque (los aleros)
## y, por dentro, cuántos bloques hay hasta lo de fuera (la mayor de las dos distancias). Vacío con
## almenas. En la iglesia, el de la torre (el de la nave, en roofs()).
static func roof_levels(design: Dictionary) -> Dictionary:
	var all := roofs(design)
	return all.back().levels if not all.is_empty() else {}


## Los tejados, de abajo arriba: {"levels": el anillo de cada celda (como roof_levels), "top": la fila de
## los muros sobre los que arranca, "cells": las celdas que lleva (las de "levels" que no tapa otra cosa),
## "rect": la planta si es a cuatro aguas sobre un rectángulo (lleva lajas por las limatesas; si no,
## vacío), "crest": si lleva tronco por la cumbrera}. Uno solo, o en la iglesia el de la nave (sin lo que
## cae dentro de la torre: la paja corre hasta su muro) y el de la torre. Vacío con almenas.
static func roofs(design: Dictionary) -> Array:
	return _cached(design).roofs


static func _cached(design: Dictionary) -> Dictionary:
	var d := normalize(design)
	var key := str(d)
	_lock.lock()
	var known: Dictionary = _memo.get(key, {})
	_lock.unlock()
	if not known.is_empty():
		return known
	var fp := {}
	var size := span(d)
	match str(d.shape):
		"ell":
			_rect(fp, Vector2i(1, 1), Vector2i(int(d.length), int(d.width)))
			_rect(fp, Vector2i(int(d.length) - int(d.width) + 1, int(d.width) + 1), Vector2i(int(d.width), int(d.wing)))
		"round":
			var r := size.x * 0.5
			for x in size.x:
				for z in size.x:
					if pow(x + 0.5 - r, 2) + pow(z + 0.5 - r, 2) <= r * r + 0.3:
						fp[Vector2i(x + 1, z + 1)] = true
		"bell":
			for part in [nave_rect(d), tower_rect(d)]:
				_rect(fp, part.position, part.size)
		_:
			_rect(fp, Vector2i(1, 1), size)
	var round := str(d.shape) == "round"
	var wall_cells := {}
	var inside := {}
	for c: Vector2i in fp:
		var edge := false
		if str(d.shape) == "bell":
			# El contorno de cada parte: el muro de delante de la torre (el de atrás de la nave) también.
			for part in [nave_rect(d), tower_rect(d)]:
				if part.has_point(c) and (c.x == part.position.x or c.x == part.end.x - 1
						or c.y == part.position.y or c.y == part.end.y - 1):
					edge = true
		else:
			for n: Vector2i in ThatchRoofMesh.NEIGHBORS:
				if (not round or n.x == 0 or n.y == 0) and not fp.has(c + n):
					edge = true
		if edge:
			wall_cells[c] = true
		else:
			inside[c] = true
	var deck := inside
	if str(d.shape) == "bell":
		deck = {}
		var tower := tower_rect(d)
		for c: Vector2i in inside:
			if tower.has_point(c):
				deck[c] = true
	var notch := {}
	if round:
		for x in range(0, size.x + 2):
			for z in range(0, size.y + 2):
				var o := Vector2i(x, z)
				if fp.has(o):
					continue
				for k: Vector2i in [Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
					if fp.has(o + Vector2i(k.x, 0)) and fp.has(o + Vector2i(0, k.y)) \
							and not fp.has(o - Vector2i(k.x, 0)) and not fp.has(o - Vector2i(0, k.y)):
						notch[o] = k
	var roof_list := []
	if thatched(d):
		var shape := str(d.shape)
		if shape == "bell":
			var nave := nave_rect(d)
			var tower := tower_rect(d)
			var nave_fp := {}
			_rect(nave_fp, nave.position, nave.size)
			var nave_levels := _levels(nave_fp)
			var cells := {}
			for c: Vector2i in nave_levels:
				if not tower.has_point(c):
					cells[c] = true
			var tower_fp := {}
			_rect(tower_fp, tower.position, tower.size)
			var tower_levels := _levels(tower_fp)
			roof_list = [
				{"levels": nave_levels, "top": STOREY, "cells": cells, "rect": nave, "crest": true},
				{"levels": tower_levels, "top": height(d), "cells": tower_levels, "rect": tower, "crest": false},
			]
		else:
			var levels := _levels(fp)
			roof_list = [{"levels": levels, "top": height(d), "cells": levels,
				"rect": Rect2i(Vector2i.ONE, size) if shape in ["long", "tower"] else Rect2i(),
				"crest": shape in ["long", "ell"]}]
	var out := {"fp": fp, "walls": wall_cells, "inside": inside, "deck": deck, "notches": notch, "roofs": roof_list}
	_lock.lock()
	if _memo.size() > 64:
		_memo.clear()
	_memo[key] = out
	_lock.unlock()
	return out


## Los anillos del tejado sobre la planta [fp]: crecida un bloque por cada lado (los aleros) y, por
## dentro, cuántos bloques hay hasta lo de fuera (la mayor de las dos distancias).
static func _levels(fp: Dictionary) -> Dictionary:
	var levels := {}
	var cur := {}
	for c: Vector2i in fp:
		for n: Vector2i in ThatchRoofMesh.NEIGHBORS + [Vector2i.ZERO]:
			cur[c + n] = true
	var k := 0
	while not cur.is_empty():
		var next := {}
		for c: Vector2i in cur:
			var core := true
			for n: Vector2i in ThatchRoofMesh.NEIGHBORS:
				if not cur.has(c + n):
					core = false
					break
			if core:
				next[c] = true
			else:
				levels[c] = k
		cur = next
		k += 1
	return levels


static func _rect(fp: Dictionary, from: Vector2i, size: Vector2i) -> void:
	for x in range(from.x, from.x + size.x):
		for z in range(from.y, from.y + size.y):
			fp[Vector2i(x, z)] = true


# --- Lo de dentro ----------------------------------------------------------------------------------

## Cuántos tramos de escalera lleva: uno por piso salvo el de arriba, y uno más a la sala de la campana o
## a la azotea de las almenas.
static func _flight_count(d: Dictionary) -> int:
	var extra := 1 if str(d.get("shape", "long")) == "bell" or battlements(d) else 0
	return int(d.get("floors", 1)) - 1 + extra


## Los tramos de escalera: {"x": su columna, contra un muro, "beside": la columna de al lado, que también se
## abre en el forjado, "z": la fila de su primera rampa, "row": la de abajo}. Suben hacia +Z desde "z",
## con la celda de z - 1 de rellano, y se sale por delante de la tercera rampa o de lado. Van alternando
## de lado (el de -X, el de +X…): así el de encima nunca queda sobre la cabeza de quien sube por el de
## abajo. En las casas larga y en L, contra los testeros desde z = STAIR_Z; en las torres (también la de
## la iglesia), en la primera columna de cada lado donde caben.
static func stair_flights(design: Dictionary) -> Array[Dictionary]:
	var d := normalize(design)
	var out: Array[Dictionary] = []
	var count := _flight_count(d)
	if count <= 0:
		return out
	var sides: Array[Dictionary] = []
	if has_stacks(d):
		var length := int(d.length)
		sides = [{"x": 2, "beside": 3, "z": STAIR_Z}, {"x": length - 1, "beside": length - 2, "z": STAIR_Z}]
	else:
		var inside := deck_cells(d)
		var tower := tower_rect(d)
		var left := {}
		var right := {}
		for x in range(tower.position.x, tower.end.x):
			left = _flight_at(inside, x, x + 1)
			if not left.is_empty():
				break
		for x in range(tower.end.x - 1, tower.position.x - 1, -1):
			right = _flight_at(inside, x, x - 1)
			if not right.is_empty():
				break
		if left.is_empty():
			return out
		sides = [left, right if not right.is_empty() and int(right.beside) > int(left.beside) else left]
	for i in count:
		var flight: Dictionary = sides[i % 2].duplicate()
		flight.row = 1 + STOREY * i
		out.append(flight)
	return out


## Un tramo en la columna [x] con el hueco también en [beside], si cabe: rellano, tres rampas y la salida
## dentro, en la primera fila que se pueda.
static func _flight_at(inside: Dictionary, x: int, beside: int) -> Dictionary:
	for z in range(1, 128):
		var fits := true
		for j in range(-1, 4):
			if not inside.has(Vector2i(x, z + j)):
				fits = false
				break
		if fits and inside.has(Vector2i(beside, z)) and inside.has(Vector2i(beside, z + 1)):
			return {"x": x, "beside": beside, "z": z}
	return {}


## Las columnas X de los hogares de las chimeneas (chimney_range()), contra el muro de atrás: una sola, en
## el centro, frente a la puerta (o lo más cerca que deje la escalera); varias, a lo menos CHIMNEY_GAP una
## de otra y, si sobra sitio, apartadas de los testeros. Solo en las casas larga y en L.
static func chimney_columns(design: Dictionary) -> Array[int]:
	var d := normalize(design)
	var out: Array[int] = []
	if not has_stacks(d):
		return out
	var count := int(d.chimneys)
	var range_x := chimney_range(int(d.length), int(d.floors))
	var span_x := float(range_x.y - range_x.x)
	if count == 1:
		out.append(clampi((int(d.length) + 1) / 2, range_x.x, range_x.y))
	elif count > 1:
		var spare := span_x - (count - 1) * CHIMNEY_GAP
		var margin := minf(spare * 0.5, span_x / (2.0 * count))
		for i in count:
			out.append(range_x.x + roundi(lerpf(margin, span_x - margin, float(i) / (count - 1))))
	return out


## Cuántos hogares tiene: uno por chimenea (casas larga y en L) o, en la casa redonda de un piso con
## tejado, uno en el centro.
static func hearth_count(design: Dictionary) -> int:
	var d := normalize(design)
	if has_stacks(d):
		return chimney_columns(d).size()
	return 1 if str(d.shape) == "round" and int(d.floors) == 1 and thatched(d) else 0


## Dónde arde el hogar [i] (m del blueprint): en el suelo, en el centro de su celda.
static func hearth(design: Dictionary, i: int) -> Vector3:
	var d := normalize(design)
	if not has_stacks(d):
		var c := (int(d.diameter) + 1) / 2
		return Vector3(c + 0.5, 1.0, c + 0.5) * CELL
	return Vector3(chimney_columns(d)[i] + 0.5, 1.0, CHIMNEY_Z + 0.5) * CELL


## Por dónde sale el humo del hogar [i] (m del blueprint): lo alto de su cañón o, en la casa redonda, la
## punta del tejado. La celda de debajo tiene que seguir en pie para que salga.
static func chimney_mouth(design: Dictionary, i: int) -> Vector3:
	var d := normalize(design)
	if not has_stacks(d):
		var c := (int(d.diameter) + 1) / 2
		return Vector3(c + 0.5, height(d) + ridge(d) + 1, c + 0.5) * CELL
	return Vector3(chimney_columns(d)[i] + 0.5, chimney_top(d) + 1, CHIMNEY_Z + 0.5) * CELL


## Lo de dentro de los muros, del suelo a la punta del tejado o a la azotea (m del blueprint): la caja.
static func interior(design: Dictionary) -> AABB:
	var d := normalize(design)
	var size := span(d)
	var top := height(d) + (ridge(d) + 1 if thatched(d) else 2)
	return AABB(Vector3(1, 0, 1) * CELL, Vector3(size.x, top, size.y) * CELL)


## Si [local] (m del blueprint) cae dentro de la casa: sobre su planta, del suelo arriba.
static func holds(design: Dictionary, local: Vector3) -> bool:
	if not interior(design).has_point(local):
		return false
	var c := Vector2i(floori(local.x / CELL), floori(local.z / CELL))
	if not footprint(design).has(c):
		return false
	# La nave de la iglesia, hasta su cumbrera.
	var all := roofs(design)
	if all.size() > 1 and not tower_rect(design).has_point(c):
		return local.y < (int(all[0].top) + _peak(all[0].levels) + 1) * CELL
	return true


## La puerta, en el muro de +Z (en la iglesia, la fachada de la nave): {"x": su primera columna,
## "width": 1 o 2, "z": la fila del muro}.
static func door(design: Dictionary) -> Dictionary:
	var d := normalize(design)
	match str(d.shape):
		"ell":
			# En el centro de la fachada que deja libre el ala (de x = 2 a length - width).
			var free := int(d.length) - int(d.width) - 1
			var w := 1 if free % 2 == 1 else 2
			return {"x": 2 + (free - w) / 2, "width": w, "z": int(d.width)}
		"round", "tower", "bell":
			var size := span(d)
			return {"x": (size.x + 1) / 2, "width": 1, "z": size.y}
	var dw := 1 if int(d.length) % 2 == 1 else 2
	return {"x": (int(d.length) + 2 - dw) / 2, "width": dw, "z": int(d.width)}


## La línea alta de la cumbrera de un tejado a cuatro aguas sobre la planta [rect] con los muros hasta
## la fila [top] (m del blueprint), de punta a punta de los remates (la misma si acaba en punta).
static func ridge_line(rect: Rect2i, top: int) -> Array[Vector3]:
	var r := (mini(rect.size.x, rect.size.y) + 1) / 2
	var y := top + r + 0.5 + ThatchRoofMesh.THICKNESS
	var a := Vector2(rect.position) - Vector2.ONE + Vector2.ONE * (r + 0.5)
	var b := Vector2(rect.end) + Vector2.ONE * (1.0 - r - 0.5)
	if rect.size.x >= rect.size.y:
		b.y = a.y
	else:
		b.x = a.x
	return [Vector3(a.x, y, a.y) * CELL, Vector3(b.x, y, b.y) * CELL]


## Las cuatro limatesas de ese tejado (m del blueprint): [desde la esquina del alero, hasta la punta de la
## cumbrera que le cae más cerca].
static func hip_lines(rect: Rect2i, top: int) -> Array:
	var h := top + ThatchRoofMesh.THICKNESS
	var ends := ridge_line(rect, top)
	var lo := Vector2(rect.position) - Vector2.ONE
	var hi := Vector2(rect.end) + Vector2.ONE
	var out := []
	for corner: Vector2 in [lo, Vector2(lo.x, hi.y), Vector2(hi.x, lo.y), hi]:
		var at := Vector3(corner.x, h, corner.y) * CELL
		var near := ends[0] if Vector2(ends[0].x, ends[0].z).distance_to(corner * CELL) \
			<= Vector2(ends[1].x, ends[1].z).distance_to(corner * CELL) else ends[1]
		out.append([at, near])
	return out


## Lo que mide por fuera, aleros y chimeneas incluidos (m).
static func outer_size(design: Dictionary) -> Vector3:
	var d := normalize(design)
	var size := span(d)
	var top := height(d) + ridge(d) + 1 if thatched(d) else height(d) + 3
	if hearth_count(d) > 0 and has_stacks(d):
		top = maxi(top, chimney_top(d) + 1)
	return Vector3(size.x + 2, top, size.y + 2) * CELL


# --- El campanario ---------------------------------------------------------------------------------

## Donde cuelga la campana (m del blueprint): bajo la viga que cruza la sala por el centro de la torre, a
## media altura de la fila del dintel (beam_height).
static func bell_pivot(design: Dictionary) -> Vector3:
	var d := normalize(design)
	var c := tower_center(d)
	return Vector3(c.x + 0.5, beam_height(d) - 0.22, c.y + 0.5) * CELL


## La celda del centro de la torre.
static func tower_center(design: Dictionary) -> Vector2i:
	var tower := tower_rect(design)
	return tower.position + (tower.size - Vector2i.ONE) / 2


## El alto del eje de la viga de la campana (m del blueprint).
static func beam_height(design: Dictionary) -> float:
	return (height(normalize(design)) + 0.5) * CELL


## La fila del suelo de la sala de la campana (su losa, en la mitad de arriba).
static func belfry_floor(design: Dictionary) -> int:
	return STOREY * int(normalize(design).floors)


## Si la celda de muro [c] de la sala de la campana es un vano (abierta en las dos filas de abajo): lejos
## de las esquinas y, con 9 m o más de lado, sin el machón del centro. Fuera de la torre, no.
static func belfry_opening(design: Dictionary, c: Vector2i) -> bool:
	var w := int(normalize(design).width)
	var tower := tower_rect(design)
	if not tower.has_point(c):
		return false
	var at := c - tower.position + Vector2i.ONE
	var along := at.x if at.y == 1 or at.y == w else at.y
	if along < 3 or along > w - 2:
		return false
	return w < 9 or along != (w + 1) / 2


## Donde se juntan los colonos al tocar la campana (m del blueprint): delante de la puerta, en la
## explanada.
static func muster_spot(design: Dictionary) -> Vector3:
	var info := door(design)
	return Vector3(int(info.x) + int(info.width) * 0.5, 1.0, int(info.z) + 1 + MUSTER_AHEAD) * CELL


# --- El blueprint ----------------------------------------------------------------------------------

## El blueprint de la casa [design]: una grid de celdas de CELL m con la esquina en el origen, y la hoja
## de la puerta como colocable.
static func blueprint(design: Dictionary) -> Dictionary:
	var d := normalize(design)
	var b := {}
	var shape := str(d.shape)
	var top := height(d)
	var fp := footprint(d)
	var wall_cells := walls(d)
	var inside := inside_cells(d)
	var crenel := battlements(d)

	# El suelo y los muros (con las almenas, el parapeto encima: una fila entera y otra a saltos).
	for c: Vector2i in fp:
		_put(b, Vector3i(c.x, 0, c.y), _CUBE, FLOOR)
		if wall_cells.has(c):
			for y in range(1, wall_top(d, c) + 1):
				_put(b, Vector3i(c.x, y, c.y), _CUBE, WALL)
			if crenel:
				_put(b, Vector3i(c.x, top + 1, c.y), _CUBE, WALL)
				if _merlon(fp, c):
					_put(b, Vector3i(c.x, top + 2, c.y), _CUBE, WALL)
	# Los rincones de lo redondo: una rampa de pie, como medio bloque en diagonal, del suelo al alero (o
	# al parapeto). La rampa sin girar sube hacia +Z; girada 90° sobre Z queda de pie, con lo lleno hacia
	# +X +Z, y luego se gira hacia su planta.
	var notch_top := top + 1 if crenel else top - 1
	var corners := notches(d)
	for o: Vector2i in corners:
		var rot := notch_basis(corners[o])
		for y in range(0, notch_top + 1):
			_put(b, Vector3i(o.x, y, o.y), _SLOPE, WALL, rot)

	# Los forjados (losa en la mitad de arriba de la última fila de cada piso; también el suelo de la sala
	# de la campana y la azotea de las almenas) y la escalera: un tramo de tres rampas por piso
	# (stair_flights), subiendo hacia +Z (la rampa sin girar), con un hueco de 2 × 2 en el forjado de
	# encima, sobre las dos primeras rampas y la columna de al lado: con uno de una celda se daba con la
	# cabeza. Arriba se sale de frente o de lado, por la tercera.
	var decks := int(d.floors) - 1 + (1 if shape == "bell" or crenel else 0)
	for i in decks:
		var y := STOREY * (i + 1)
		for c: Vector2i in deck_cells(d):
			_put(b, Vector3i(c.x, y, c.y), _SLAB, UPPER_FLOOR, _UPPER_HALF)
	for flight in stair_flights(d):
		var sx: int = flight.x
		var sz: int = flight.z
		var row: int = flight.row
		for j in 3:
			_put(b, Vector3i(sx, row + j, sz + j), _SLOPE, STAIRS)
		for x: int in [sx, flight.beside]:
			for j in 2:
				b.erase(_key(Vector3i(x, row + 2, sz + j)))

	# La iglesia: la sala de la campana, con vanos de dos filas en los cuatro muros y un antepecho de media
	# losa; el arco de la nave a la torre y el altar en la planta baja de la torre, contra su muro de atrás,
	# a la vista desde la puerta.
	if shape == "bell":
		var floor_row := belfry_floor(d)
		for c: Vector2i in wall_cells:
			if belfry_opening(d, c):
				b.erase(_key(Vector3i(c.x, floor_row + 2, c.y)))
				_put(b, Vector3i(c.x, floor_row + 1, c.y), _SLAB, WALL)
		for c in arch_cells(d):
			b.erase(_key(c))
		var center := tower_center(d)
		_put(b, Vector3i(center.x, 1, tower_rect(d).position.y + 1), _CUBE, WALL)

	if thatched(d):
		_thatch_roof(b, d)

	# La puerta.
	var door_info := door(d)
	var dx: int = door_info.x
	var dw: int = door_info.width
	var dz: int = door_info.z
	for x in range(dx, dx + dw):
		for y in range(1, DOOR_HEIGHT + 1):
			b.erase(_key(Vector3i(x, y, dz)))

	# Las ventanas.
	for window in windows(d):
		b.erase(_key(window.cell))

	# Los huecos de más (las puertas de una torre de muralla al adarve).
	for cell: Vector3i in openings(d):
		b.erase(_key(cell))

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

	var props := [_door_prop(dz, dx, dw)]
	return {
		"version": GridBlueprint.FORMAT_VERSION,
		"dynamic": false,
		"bounds_min": [0.0, 0.0, 0.0],
		"bounds_max": _bounds_max(b),
		"block_count": b.size(),
		"prop_count": props.size(),
		"grids": [{"cell_size": CELL, "blocks": b, "props": props, "materials": {}}],
	}


## Los huecos del arco de la nave a la torre de la iglesia (celdas del blueprint): ARCH en el centro del
## muro que comparten. Vacío en las demás formas.
static func arch_cells(design: Dictionary) -> Array[Vector3i]:
	var d := normalize(design)
	var out: Array[Vector3i] = []
	if str(d.shape) != "bell":
		return out
	var center := tower_center(d)
	var z := tower_rect(d).end.y - 1
	for x in range(center.x - (ARCH.x - 1) / 2, center.x + ARCH.x / 2 + 1):
		for y in range(1, ARCH.y + 1):
			out.append(Vector3i(x, y, z))
	return out


## Las filas de bancos de la nave de la iglesia, a los dos lados de un pasillo de una celda en el centro
## (frente a la puerta y al arco): {"z": su fila de celdas, "x0", "x1": la primera y la última columna
## del banco}. De la fila de delante (junto al arco) a la de atrás. Vacío en las demás formas.
static func pew_rows(design: Dictionary) -> Array[Dictionary]:
	var d := normalize(design)
	var out: Array[Dictionary] = []
	if str(d.shape) != "bell":
		return out
	var nave := nave_rect(d)
	var aisle := tower_center(d).x
	for z in range(nave.position.y + 1 + PEW_FRONT_GAP, nave.end.y - 1 - PEW_DOOR_GAP):
		out.append({"z": z, "x0": nave.position.x + 1, "x1": aisle - 1})
		out.append({"z": z, "x0": aisle + 1, "x1": nave.end.x - 2})
	return out


## Los asientos de los bancos (m del blueprint): uno por celda, en el suelo bajo el asiento y mirando a
## -Z (al altar), como una bancada (RowingBench). Primero los de delante y, en cada fila, los del pasillo.
static func pew_seats(design: Dictionary) -> Array[Transform3D]:
	var d := normalize(design)
	var aisle := tower_center(d).x
	var cells: Array[Vector2i] = []
	for row in pew_rows(d):
		for x in range(int(row.x0), int(row.x1) + 1):
			cells.append(Vector2i(x, int(row.z)))
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		if a.y != b.y:
			return a.y < b.y
		return absi(a.x - aisle) < absi(b.x - aisle) or (absi(a.x - aisle) == absi(b.x - aisle) and a.x < b.x))
	var out: Array[Transform3D] = []
	for c in cells:
		out.append(Transform3D(Basis.IDENTITY, Vector3(c.x + 0.5, 1.0, c.y + PEW_Z) * CELL))
	return out


## El punto delante de la puerta, fuera (m del blueprint, en el suelo): por donde se entra.
static func door_front(design: Dictionary) -> Vector3:
	var info := door(design)
	return Vector3(int(info.x) + int(info.width) * 0.5, 1.0, int(info.z) + 1 + ENTRY_AHEAD) * CELL


## El punto justo dentro de la puerta (m del blueprint, en el suelo): se cruza el hueco de door_front a
## este, derecho y por el centro (la puerta de la iglesia es de una celda: de lado se da en la jamba).
static func door_inside(design: Dictionary) -> Vector3:
	var info := door(design)
	return Vector3(int(info.x) + int(info.width) * 0.5, 1.0, int(info.z) - DOOR_IN) * CELL


## Cómo llegar desde [from] (x, z en m del blueprint, fuera de la casa) hasta delante de la puerta sin
## cruzar la casa: los puntos (x, z) por los que pasar, rodeándola por una o dos esquinas a
## ROUTE_MARGIN m de los muros, y el último, door_front. Quien busca el camino (GroundPath) a la puerta
## desde detrás de la casa se queda sin casillas antes de dar la vuelta y empuja la pared.
static func door_route(design: Dictionary, from: Vector2) -> Array[Vector2]:
	var d := normalize(design)
	var size := span(d)
	var walls := Rect2(Vector2.ONE * CELL, Vector2(size) * CELL)
	var front := door_front(d)
	var goal := Vector2(front.x, front.z)
	if not _crosses(from, goal, walls):
		return [goal]
	var around := walls.grow(ROUTE_MARGIN)
	var corners: Array[Vector2] = [around.position, Vector2(around.end.x, around.position.y), around.end,
		Vector2(around.position.x, around.end.y)]
	var best: Array[Vector2] = [goal]
	var best_cost := INF
	for a in corners:
		if _crosses(from, a, walls):
			continue
		if not _crosses(a, goal, walls):
			var cost := from.distance_to(a) + a.distance_to(goal)
			if cost < best_cost:
				best_cost = cost
				best = [a, goal]
			continue
		for b in corners:
			if b == a or _crosses(a, b, walls) or _crosses(b, goal, walls):
				continue
			var cost := from.distance_to(a) + a.distance_to(b) + b.distance_to(goal)
			if cost < best_cost:
				best_cost = cost
				best = [a, b, goal]
	return best


## Si el tramo de [a] a [b] pasa por dentro de [rect].
static func _crosses(a: Vector2, b: Vector2, rect: Rect2) -> bool:
	if rect.has_point(a) or rect.has_point(b):
		return true
	var c: Array[Vector2] = [rect.position, Vector2(rect.end.x, rect.position.y), rect.end,
		Vector2(rect.position.x, rect.end.y)]
	for i in 4:
		if Geometry2D.segment_intersects_segment(a, b, c[i], c[(i + 1) % 4]) != null:
			return true
	return false


## El punto del pasillo de la fila del asiento [seat] (pew_seats), en el suelo.
static func pew_aisle(design: Dictionary, seat: Transform3D) -> Vector3:
	return Vector3(tower_center(design).x + 0.5, 1.0, seat.origin.z / CELL) * CELL


## La caja de cada banco (m del blueprint), de una tabla de punta a la otra, del suelo a lo alto del
## respaldo: lo que choca con el jugador.
static func pew_boxes(design: Dictionary) -> Array[AABB]:
	var out: Array[AABB] = []
	for row in pew_rows(design):
		var z := int(row.z) + PEW_Z - PEW_DEPTH * 0.5
		var x := int(row.x0) + PEW_BOARD
		out.append(AABB(Vector3(x, 1.0, z) * CELL,
			Vector3(int(row.x1) + 1 - PEW_BOARD - x, PEW_BACK, PEW_DEPTH + PEW_BOARD * 2.0) * CELL))
	return out


## El giro de la rampa de pie de un rincón cuya planta queda hacia [toward] (Vector2i(±1, ±1)): girada
## 90° sobre Z, lo lleno queda hacia +X +Z; luego se gira sobre Y hacia [toward].
static func notch_basis(toward: Vector2i) -> Basis:
	var turn := {Vector2i(1, 1): 0.0, Vector2i(1, -1): PI * 0.5, Vector2i(-1, -1): PI, Vector2i(-1, 1): -PI * 0.5}
	return Basis(Vector3.UP, turn[toward]) * Basis(Vector3.BACK, PI * 0.5)


## Si el muro [c] lleva almena (los huecos, a saltos): en los muros que miran a ±Z, las columnas impares;
## en los de ±X, las filas impares (así caen almenas en las esquinas de lo cuadrado).
static func _merlon(fp: Dictionary, c: Vector2i) -> bool:
	var faces_z := not fp.has(c + Vector2i(0, 1)) or not fp.has(c + Vector2i(0, -1))
	var faces_x := not fp.has(c + Vector2i(1, 0)) or not fp.has(c + Vector2i(-1, 0))
	if faces_x and not faces_z:
		return c.y % 2 == 1
	return c.x % 2 == 1


## Las ventanas, huecos de una celda en la fila del medio de cada piso. Cada una: {"cell": la celda del
## hueco, "n": hacia fuera}. En la casa larga: a los lados de la puerta cada tres celdas, en el muro de
## atrás (no detrás de las chimeneas), encima de la puerta en los pisos de arriba y en el centro de los
## testeros. En las demás, en los tramos rectos de muro cada tres celdas contando desde el centro, sin
## tocar la puerta ni detrás de una chimenea (en la sala de la campana no: ya está abierta). En la
## iglesia, la torre en cada piso y la nave en el suyo, cada una contando desde su centro.
static func windows(design: Dictionary) -> Array[Dictionary]:
	var d := normalize(design)
	var gaps := openings(d)
	if gaps.is_empty():
		return _windows(d)
	# Donde hay un hueco de más (una puerta al adarve) no va ventana: su marco la estrecharía.
	var out: Array[Dictionary] = []
	for window in _windows(d):
		if not gaps.has(window.cell):
			out.append(window)
	return out


## Los huecos de más de [design] ("openings": las puertas de una torre de muralla al adarve), en celdas
## del blueprint.
static func openings(design: Dictionary) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	for cell: Array in design.get("openings", []):
		out.append(Vector3i(int(cell[0]), int(cell[1]), int(cell[2])))
	return out


static func _windows(d: Dictionary) -> Array[Dictionary]:
	if str(d.shape) == "long":
		return _long_windows(d)
	var out: Array[Dictionary] = []
	var fp := footprint(d)
	var inside := inside_cells(d)
	var size := span(d)
	var church := str(d.shape) == "bell"
	var tower := tower_rect(d)
	var door_info := door(d)
	var behind := {}
	for cx in chimney_columns(d):
		for x in range(cx - 1, cx + 2):
			behind[x] = true
	var cells: Array[Vector2i] = []
	cells.assign(walls(d).keys())
	cells.sort()
	for i in int(d.floors):
		var y := 2 + STOREY * i
		for c in cells:
			var part := Rect2i(Vector2i.ONE, size)
			if church:
				part = tower if tower.has_point(c) else nave_rect(d)
				if i > 0 and not tower.has_point(c):
					continue
			var center := part.position + (part.size - Vector2i.ONE) / 2
			var outward := Vector2i.ZERO
			var open_sides := 0
			for n: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if not fp.has(c + n):
					outward = n
					open_sides += 1
			if open_sides != 1 or not inside.has(c - outward):
				continue
			var along := c.x if outward.x == 0 else c.y
			var mid := center.x if outward.x == 0 else center.y
			if posmod(along - mid, 3) != 0:
				continue
			if i == 0 and c.y == int(door_info.z) and outward.y == 1 \
					and c.x >= int(door_info.x) - 1 and c.x <= int(door_info.x) + int(door_info.width):
				continue
			if c.y == 1 and outward.y == -1 and behind.has(c.x):
				continue
			out.append({"cell": Vector3i(c.x, y, c.y), "n": Vector3i(outward.x, 0, outward.y)})
	return out


static func _long_windows(d: Dictionary) -> Array[Dictionary]:
	var length := int(d.length)
	var width := int(d.width)
	var r := (width + 1) / 2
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


# --- El tejado -------------------------------------------------------------------------------------

## Los tejados de paja (roofs()): cada celda en la fila de lo alto de sus muros + su anillo, con la pieza
## (y el giro) que casa con qué vecinas quedan más bajas.
static func _thatch_roof(b: Dictionary, d: Dictionary) -> void:
	for roof: Dictionary in roofs(d):
		var levels: Dictionary = roof.levels
		for c: Vector2i in roof.cells:
			var piece := roof_piece(levels, c)
			_put(b, Vector3i(c.x, int(roof.top) + int(levels[c]), c.y), piece[0], ROOF, piece[1], piece[2])


## La pieza del tejado de la celda [c] de [levels]: [id, giro, eje reflejado o -1].
static func roof_piece(levels: Dictionary, c: Vector2i) -> Array:
	var k := int(levels[c])
	var mask := 0
	for i in 8:
		if int(levels.get(c + ThatchRoofMesh.NEIGHBORS[i], -1)) < k:
			mask |= 1 << i
	# Una diagonal más baja no cuenta si ya lo es uno de los dos lados que la tocan.
	for i in [1, 3, 5, 7]:
		if mask & (1 << (i - 1)) or mask & (1 << ((i + 1) % 8)):
			mask &= ~(1 << i)
	_lock.lock()
	if _pieces.is_empty():
		_fill_pieces()
	_lock.unlock()
	if not _pieces.has(mask):
		push_warning("[HouseDesign] Sin pieza de tejado para la máscara %d" % mask)
		return [BlockDatabase.BLOCK_THATCH_SLOPE_ID, Basis.IDENTITY, -1]
	return _pieces[mask]


## Cada pieza en sus cuatro giros, y reflejada: qué vecinos más bajos cubre cada combinación. El primero
## que la cubre se queda (sin reflejar y con el menor giro antes).
static func _fill_pieces() -> void:
	for id: int in ThatchRoofMesh.PIECE_MASKS:
		var mask: int = ThatchRoofMesh.PIECE_MASKS[id]
		for mirror: int in [-1, 0]:
			for k in 4:
				var rot := Basis(Vector3.UP, PI * 0.5 * k)
				var turned := 0
				for i in 8:
					if mask & (1 << i) == 0:
						continue
					var n := ThatchRoofMesh.NEIGHBORS[i]
					var v := Vector3(-n.x if mirror == 0 else n.x, 0, n.y)
					var w := rot * v
					turned |= 1 << ThatchRoofMesh.NEIGHBORS.find(Vector2i(roundi(w.x), roundi(w.z)))
				if not _pieces.has(turned):
					_pieces[turned] = [id, rot, mirror]


## La hoja de la puerta en el hueco de [dw] celdas que empieza en la columna [dx] del muro de +Z (fila
## [z]), como la encajaría WoodenDoor.fit apuntando a la jamba de la izquierda desde fuera: a ras de la
## cara de fuera del muro, con las bisagras en esa jamba.
static func _door_prop(z: int, dx: int, dw: int) -> Dictionary:
	var flush := (1.0 - DoorMesh.THICKNESS) * 0.5
	var origin := Vector3(dx + 0.5 + (dw - 1) * 0.5, 1.0, z + 0.5 + flush) * CELL
	return {
		"cell": [dx - 1, DOOR_HEIGHT, z],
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
			# + 0.0: sin ceros negativos.
			basis.append(snappedf(axis[i], 0.000001) + 0.0)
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
