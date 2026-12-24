extends Node

## Genera los prefabs de los poblados: el blueprint de cada construcción (data/settlements/prefabs/<id>.json,
## en el formato de GridBlueprint) y su ficha (<id>.tres, SettlementPrefab), y las plantillas de
## data/settlements/templates/ que falten (con --templates las rehace todas). Un blueprint hecho con el
## martillo sustituye a uno de estos copiando su JSON encima (y ajustando la puerta en la ficha).
##   godot --headless --path . res://tools/build_settlement_prefabs.tscn [-- --templates]
##
## Todo es de piedra seca y bálago: las casas de B → Casas (HouseDesign), en sus cinco formas y con
## medidas fijas (CATALOG), con su hoja de puerta, sus ventanucos y sus chimeneas. La ficha lleva sus
## medidas (SettlementPrefab.design): el poblado les pone su nodo House (los remates, los hogares con su
## humo, la campana y los bancos de la iglesia). Los lechos se reparten solos por la planta (_beds), lejos
## de la puerta, de los hogares y de la escalera, y arrimados a los muros. La tienda abre un mostrador en
## su fachada, la herrería se abre por delante y los puestos del mercadillo son un mostrador de piedra
## bajo un tejadillo de paja.
##
## Es una escena y no un script de -s porque HouseDesign usa los autoloads (BlockDatabase).

const DB := preload("res://scripts/autoload/block_database.gd")
const PREFAB_DIR := "res://data/settlements/prefabs/"
const TEMPLATE_DIR := "res://data/settlements/templates/"

## Las casas: id → {"kind", "design" (HouseDesign), "beds": cuántos lechos como mucho, "work"}. "work":
## lo de fuera (&"woodpile" detrás, &"garden" detrás, &"pen_*" un cercado al lado con su ganado).
const CATALOG := {
	"choza": {"kind": &"house", "design": {"shape": "round", "diameter": 7}, "beds": 2, "work": [&"woodpile"]},
	"casa_redonda": {"kind": &"house", "design": {"shape": "round", "diameter": 9}, "beds": 3,
		"work": [&"garden", &"pen_goats"]},
	"casa_corta": {"kind": &"house", "design": {"shape": "long", "length": 9, "width": 5, "chimneys": 1},
		"beds": 2, "work": [&"woodpile"]},
	"casa": {"kind": &"house", "design": {"shape": "long", "length": 11, "width": 7, "chimneys": 1}, "beds": 3,
		"work": [&"garden"]},
	"casa_alta": {"kind": &"house", "design": {"shape": "long", "length": 11, "width": 7, "floors": 2,
		"chimneys": 1}, "beds": 4, "work": [&"woodpile"]},
	"casa_ele": {"kind": &"house", "design": {"shape": "ell", "length": 13, "width": 7, "wing": 5,
		"chimneys": 1}, "beds": 4, "work": [&"garden"]},
	"casa_torre": {"kind": &"house", "design": {"shape": "tower", "width": 7, "floors": 3, "top": "thatch"},
		"beds": 3, "work": []},
	"casa_larga": {"kind": &"longhouse", "design": {"shape": "long", "length": 17, "width": 7, "chimneys": 3},
		"beds": 6, "work": [&"woodpile", &"pen_horses"]},
	"granero": {"kind": &"storage", "design": {"shape": "long", "length": 11, "width": 7, "chimneys": 0},
		"beds": 0, "work": [&"pen_cows"]},
	"iglesia": {"kind": &"church", "design": {"shape": "bell", "width": 7}, "beds": 0, "work": []},
	"iglesia_grande": {"kind": &"church", "design": {"shape": "bell", "width": 9}, "beds": 0, "work": []},
	"torre_homenaje": {"kind": &"keep", "design": {"shape": "tower", "width": 9, "floors": 4,
		"top": "battlements"}, "beds": 4, "work": []},
	"salon": {"kind": &"hall", "design": {"shape": "long", "length": 15, "width": 9, "floors": 2, "chimneys": 2},
		"beds": 6, "work": []},
	"tienda": {"kind": &"shop", "design": {"shape": "long", "length": 11, "width": 7, "chimneys": 1}, "beds": 2,
		"work": []},
	"herreria": {"kind": &"smithy", "design": {"shape": "long", "length": 9, "width": 7, "chimneys": 1},
		"beds": 0, "work": []},
}
const STALLS := ["puesto_comida", "puesto_pieles", "puesto_cacharros"]

## Las plantillas: lo que no se dice es lo de SettlementTemplate por defecto.
const TEMPLATES := [
	{"id": "granja", "name": "SETTLEMENT_FARM", "weight": 0.32, "center": "casa",
		"buildings": ["granero", "choza", "casa_corta", "casa_redonda"], "count": [1, 3], "plaza": 8.0,
		"ring": 10.0, "wall": &"fence", "fields": [2, 3]},
	{"id": "aldea", "name": "SETTLEMENT_HAMLET", "weight": 0.3, "center": "casa_larga",
		"buildings": ["choza", "casa_corta", "casa", "casa_redonda", "casa_ele", "granero", "herreria",
			"puesto_comida"], "count": [5, 8], "plaza": 11.0, "ring": 20.0, "wall": &"palisade", "fields": [3, 5]},
	# La villa: calles con casas a los dos lados, el mercado en la plaza, la iglesia al fondo y la muralla de
	# piedra con un portón en cada calle. Solo cabe en sitios llanos.
	{"id": "villa", "name": "SETTLEMENT_TOWN", "weight": 0.24, "center": "iglesia", "layout": &"streets",
		"buildings": ["casa", "casa", "casa_corta", "casa_corta", "casa_alta", "casa_alta", "casa_ele",
			"casa_torre", "casa_torre", "choza", "herreria"], "count": [16, 28],
		"plaza_buildings": ["tienda", "puesto_comida", "puesto_pieles", "puesto_cacharros", "puesto_comida",
			"puesto_pieles", "herreria"], "plaza_count": [6, 9], "plaza": 16.0, "streets": 4,
		"street_length": 68.0, "street_width": 5.0, "wall": &"stone", "wall_lots": 10, "fields": [5, 7]},
	# La villa con castillo: como la villa, más grande, con un recinto amurallado al fondo con la torre del
	# homenaje y el salón; la iglesia, a un lado de la plaza.
	{"id": "castillo", "name": "SETTLEMENT_CASTLE", "weight": 0.14, "center": "iglesia_grande",
		"layout": &"streets",
		"buildings": ["casa", "casa", "casa_corta", "casa_corta", "casa_alta", "casa_alta", "casa_ele",
			"casa_torre", "casa_torre", "choza", "herreria"], "count": [18, 30],
		"plaza_buildings": ["tienda", "tienda", "puesto_comida", "puesto_pieles", "puesto_cacharros",
			"puesto_comida", "puesto_pieles", "puesto_cacharros", "herreria"], "plaza_count": [7, 10],
		"plaza": 18.0, "streets": 4, "street_length": 72.0, "street_width": 5.0, "wall": &"stone",
		"wall_lots": 12, "castle": ["torre_homenaje", "salon"], "fields": [6, 8]},
]

const CUBE := DB.BLOCK_CUBE_ID
const SLAB := DB.BLOCK_SLAB_ID
const POST := DB.BLOCK_POST_ID
## Por debajo de esto (m) de la puerta por dentro, de un hogar o de la escalera no va ningún lecho.
const BED_DOOR_CLEAR := 2.2
const BED_HEARTH_CLEAR := 1.8


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(PREFAB_DIR)
	DirAccess.make_dir_recursive_absolute(TEMPLATE_DIR)
	var prefabs := {}
	var ids: Array[String] = []
	for id: String in CATALOG:
		ids.append(id)
	ids.append_array(STALLS)
	for id in ids:
		var built: Dictionary = _house(id, CATALOG[id]) if CATALOG.has(id) else call("_" + id)
		var data: Dictionary = built.data
		var path: String = PREFAB_DIR + id + ".json"
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(JSON.stringify(data))
		file.close()
		var prefab := SettlementPrefab.new()
		prefab.id = StringName(id)
		prefab.kind = built.kind
		prefab.blueprint_path = path
		prefab.door = built.get("door", Vector3i(0, 0, 1))
		prefab.door_cell = built.door_cell
		prefab.foundation_material = HouseDesign.FLOOR
		prefab.design = built.get("design", {})
		prefab.beds = built.get("beds", [] as Array[Transform3D])
		var work: Array[SettlementWorkplace] = []
		work.assign(built.get("workplaces", []))
		prefab.workplaces = work
		var props: Array[SettlementProp] = []
		props.assign(built.get("props", []))
		prefab.props = props
		_save(prefab, PREFAB_DIR + id + ".tres")
		prefabs[id] = load(PREFAB_DIR + id + ".tres")
		print("%s: %d bloques, %d lechos, %s" % [id, int(data.block_count), prefab.beds.size(), str(data.bounds_max)])
	# Los prefabs de antes que ya no se generan.
	for f in DirAccess.get_files_at(PREFAB_DIR):
		var id := f.get_basename()
		if not id in ids and (f.ends_with(".json") or f.ends_with(".tres")):
			DirAccess.remove_absolute(PREFAB_DIR + f)
	var redo := "--templates" in OS.get_cmdline_user_args()
	var template_ids: Array[String] = []
	for t: Dictionary in TEMPLATES:
		template_ids.append(t.id)
		var path: String = TEMPLATE_DIR + t.id + ".tres"
		if FileAccess.file_exists(path) and not redo:
			continue
		var template := SettlementTemplate.new()
		template.id = StringName(t.id)
		template.display_name = t.name
		template.weight = t.weight
		template.center = prefabs[t.center]
		template.buildings = _list(prefabs, t.buildings)
		template.count_min = t.count[0]
		template.count_max = t.count[1]
		template.plaza_radius = t.plaza
		template.ring_depth = t.get("ring", 16.0)
		template.wall = t.get("wall", &"")
		template.layout = t.get("layout", &"ring")
		template.plaza_buildings = _list(prefabs, t.get("plaza_buildings", []))
		template.plaza_count_min = t.get("plaza_count", [0, 0])[0]
		template.plaza_count_max = t.get("plaza_count", [0, 0])[1]
		template.streets = t.get("streets", 4)
		template.street_length = t.get("street_length", 50.0)
		template.street_width = t.get("street_width", 5.0)
		template.wall_lots = t.get("wall_lots", 0)
		template.castle = _list(prefabs, t.get("castle", []))
		var fields: Array = t.get("fields", [0, 0])
		template.fields = Vector2i(fields[0], fields[1])
		_save(template, path)
	# Las plantillas de antes que ya no salen.
	if redo:
		for f in DirAccess.get_files_at(TEMPLATE_DIR):
			if f.ends_with(".tres") and not f.get_basename() in template_ids:
				DirAccess.remove_absolute(TEMPLATE_DIR + f)
	get_tree().quit()


static func _list(prefabs: Dictionary, ids: Array) -> Array[SettlementPrefab]:
	var out: Array[SettlementPrefab] = []
	for id: String in ids:
		out.append(prefabs[id])
	return out


# --- Las casas -----------------------------------------------------------------------------------

## La casa [id] del catálogo [entry]: su blueprint de HouseDesign, la puerta, los lechos y lo de fuera, y
## lo propio de la tienda y de la herrería.
func _house(id: String, entry: Dictionary) -> Dictionary:
	var d := HouseDesign.normalize(entry.design)
	var data := HouseDesign.blueprint(d)
	var blocks: Dictionary = data.grids[0].blocks
	var door := HouseDesign.door(d)
	var size := HouseDesign.span(d)
	var out := {"kind": entry.kind, "design": d, "data": data, "door_cell": Vector2i(int(door.x), int(door.z))}
	var props: Array = []
	var work: Array = []
	var taken := {}
	match id:
		"tienda":
			_shop(d, blocks, props, work, taken)
		"herreria":
			_smithy(d, data, props, work, taken)
	out.beds = _beds(d, blocks, int(entry.beds), taken)
	for bed: Transform3D in out.beds:
		if bed.origin.y < HouseDesign.STOREY:
			var axis := bed.basis.z.abs()
			for k: float in [-0.5, 0.5]:
				var p: Vector3 = Vector3(bed.origin.x, 0.0, bed.origin.z) + axis * k
				taken[Vector2i(floori(p.x), floori(p.z))] = true
	# Lo de fuera: detrás (más allá del alero de -Z) y, el cercado, junto al testero de -X.
	var mid_x := size.x * 0.5 + 1.0
	for w: StringName in entry.work:
		match w:
			&"woodpile":
				work.append(_woodpile(Vector3(mid_x, 0.0, -1.7), PI))
			&"garden":
				work.append(_garden(Vector3(mid_x, 0.0, -2.2), 0.0, Vector2(minf(size.x - 1.0, 7.0), 3.0), 2))
			&"pen_goats":
				props.append(_pen(Vector3(-4.0, 0.0, size.y * 0.5 + 1.0), 0.0, Vector2(6.0, 6.0), [&"goat", &"goat"]))
			&"pen_horses":
				props.append(_pen(Vector3(-5.0, 0.0, size.y * 0.5 + 1.0), 0.0, Vector2(8.0, 7.0),
					[&"horse", &"horse", &"donkey"]))
			&"pen_cows":
				props.append(_pen(Vector3(-5.0, 0.0, size.y * 0.5 + 1.0), 0.0, Vector2(8.0, 7.0),
					[&"cow", &"cow", &"calf"]))
	# El ajuar de dentro, en lo que queda libre de la planta baja, y un barril junto a la puerta.
	var stash: Array[StringName] = []
	match StringName(entry.kind):
		&"storage":
			stash = [&"sack", &"sack", &"sack", &"crate", &"crate", &"barrel"]
		&"house", &"longhouse", &"keep", &"hall":
			stash = [&"chest", &"barrel", &"sack"]
	var free := _free_cells(d, blocks, 0, taken)
	if StringName(entry.kind) in [&"storage", &"hall"]:
		# El banco del artesano, contra un muro, con su sitio delante libre.
		var cell := _wall_cell(free, d)
		if cell != Vector2i(-1, -1):
			var yaw := _face_in(cell, d)
			work.append(_bench(Vector3(cell.x + 0.5, 1.0, cell.y + 0.5), yaw))
			var ahead := cell + Vector2i(roundi(sin(yaw)), roundi(cos(yaw)))
			for q in [cell, ahead]:
				free.erase(q)
				taken[q] = true
	for kind in stash:
		var cell := _wall_cell(free, d)
		if cell == Vector2i(-1, -1):
			break
		taken[cell] = true
		free.erase(cell)
		props.append(_prop(kind, Vector3(cell.x + 0.5, 1.0, cell.y + 0.5), _face_in(cell, d)))
	if StringName(entry.kind) in [&"house", &"longhouse", &"shop"]:
		props.append(_prop(&"barrel", Vector3(int(door.x) + int(door.width) + 1.4, 0.0, size.y + 1.7), 0.0, true))
	# Los muebles, siempre los últimos: lo que se guarda de los arcones va por su orden (SettlementStash.key).
	if StringName(entry.kind) in [&"house", &"longhouse", &"shop", &"keep", &"hall"]:
		_furnish(d, blocks, taken, StringName(entry.kind) in [&"longhouse", &"keep", &"hall"], props)
	out.props = props
	out.workplaces = work
	return out


## La tienda: en la fachada, a un lado de la puerta, un mostrador de tres celdas (la fila de arriba del
## muro abierta, la de abajo de mostrador) con la mercancía encima y el tendero detrás; el letrero en el
## testero de +X.
func _shop(d: Dictionary, blocks: Dictionary, props: Array, work: Array, taken: Dictionary) -> void:
	var door := HouseDesign.door(d)
	var z := int(door.z)
	var x0 := int(door.x) + int(door.width) + 1
	for x in range(x0, x0 + 3):
		blocks.erase(HouseDesign._key(Vector3i(x, 2, z)))
		HouseDesign._put(blocks, Vector3i(x, 1, z), CUBE, HouseDesign.WALL)
		taken[Vector2i(x, z - 1)] = true
		taken[Vector2i(x, z - 2)] = true
	var goods := [&"waterskin", &"torch_01", &"bedroll", &"fishing_rod"]
	for i in goods.size():
		var shown := _prop(&"goods", Vector3(x0 + 0.3 + i * 0.75, 2.0, z + 0.5), 0.3 * i, false, goods[i])
		shown.scale = 1.4
		props.append(shown)
	var stand := Vector3(x0 + 1.5, 1.0, z - 0.8)
	work.append(_seller(&"shop", stand, stand + Vector3(0.0, 0.0, 2.0)))
	var size := HouseDesign.span(d)
	props.append(_prop(&"sign", Vector3(size.x + 1.0, 3.3, size.y * 0.5 + 1.0), PI * 0.5, false, &"waterskin"))


## La herrería: abierta por delante (el muro de la fachada, sin la hoja de la puerta, se queda en las
## esquinas), la fragua en el hogar de la chimenea, el yunque delante y el herrero entre los dos.
func _smithy(d: Dictionary, data: Dictionary, props: Array, work: Array, taken: Dictionary) -> void:
	var blocks: Dictionary = data.grids[0].blocks
	var size := HouseDesign.span(d)
	var z := size.y
	for x in range(2, size.x):
		for y in range(1, 3):
			blocks.erase(HouseDesign._key(Vector3i(x, y, z)))
	data.grids[0].props = []
	data.prop_count = 0
	data.block_count = blocks.size()
	var hearth := HouseDesign.hearth(d, 0)
	props.append(_prop(&"forge", Vector3(hearth.x, 1.0, hearth.z - 0.1), 0.0))
	props.append(_prop(&"anvil", Vector3(hearth.x, 1.0, hearth.z + 1.9), 0.0))
	props.append(_prop(&"barrel", Vector3(hearth.x + 2.0, 1.0, hearth.z + 2.4), 0.0))
	props.append(_prop(&"crate", Vector3(2.5, 1.0, 2.6), 0.2))
	props.append(_prop(&"goods", Vector3(2.5, 1.55, 2.6), 0.6, false, &"bronze_ingot"))
	props.append(_prop(&"sign", Vector3(size.x + 1.0, 3.3, size.y * 0.5 + 1.0), PI * 0.5, false, &"bronze_axe"))
	work.append(_smith(Vector3(hearth.x, 1.0, hearth.z + 2.9), Vector3(hearth.x, 1.0, hearth.z + 1.9)))
	for dx in range(-1, 2):
		for dz in range(0, 4):
			taken[Vector2i(int(hearth.x) + dx, int(hearth.z) + dz)] = true


## Un banco de cara a cada hogar, donde quepa; y en las casas grandes ([feast]), además, una mesa con sus
## bancos donde haya un hueco de dos por dos y el barril de la cerveza contra un muro.
func _furnish(d: Dictionary, blocks: Dictionary, taken: Dictionary, feast: bool, props: Array) -> void:
	var inside := HouseDesign.inside_cells(d)
	var door := HouseDesign.door(d)
	var way := Vector2(int(door.x) + int(door.width) * 0.5, int(door.z) - 0.5)
	for i in HouseDesign.hearth_count(d):
		var h := HouseDesign.hearth(d, i)
		# El hogar de chimenea da a +Z; al del centro de la casa redonda se le sienta por cualquier lado.
		for turn in [0, 2, 1, 3] if not HouseDesign.has_stacks(d) else [0]:
			var yaw: float = turn * PI * 0.5
			var pose := Transform3D(Basis(Vector3.UP, yaw), Vector3(h.x, 1.0, h.z) + Basis(Vector3.UP, yaw) * Vector3(0, 0, 1.75))
			var cells := {}
			for x: float in [-0.8, 0.0, 0.8]:
				var p := pose * Vector3(x, 0, 0)
				cells[Vector2i(floori(p.x), floori(p.z))] = true
			var fits := Vector2(pose.origin.x, pose.origin.z).distance_to(way) > 1.3
			for c: Vector2i in cells:
				fits = fits and inside.has(c) and not taken.has(c) \
					and not blocks.has(HouseDesign._key(Vector3i(c.x, 1, c.y)))
			if fits:
				taken.merge(cells)
				props.append(_prop(&"long_bench", pose.origin, yaw))
				break
	if not feast:
		return
	var free := _free_cells(d, blocks, 0, taken)
	var keys := free.keys()
	keys.sort()
	var middle := HouseDesign.span(d) * 0.5
	var best := Vector2i(-1, -1)
	for c: Vector2i in keys:
		var fits := true
		for q: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
			fits = fits and free.has(c + q)
		if fits and (best.x < 0 or (Vector2(c) + Vector2.ONE).distance_to(middle) < (Vector2(best) + Vector2.ONE).distance_to(middle)):
			best = c
	if best.x >= 0:
		props.append(_prop(&"long_table", Vector3(best.x + 1.0, 1.0, best.y + 1.0), 0.0))
		for q: Vector2i in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
			free.erase(best + q)
	var cell := _wall_cell(free, d)
	if cell != Vector2i(-1, -1):
		props.append(_prop(&"ale_barrel", Vector3(cell.x + 0.5, 1.0, cell.y + 0.5), _face_in(cell, d)))


## Hasta [count] lechos en la casa [d] (de bloques [blocks]): en las celdas libres de cada piso, de dos en
## dos (lo largo del lecho), arrimados a un muro y con una celda libre entre uno y otro; los de abajo antes.
## Sin las de [taken].
static func _beds(d: Dictionary, blocks: Dictionary, count: int, taken: Dictionary) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for level in int(d.floors):
		if out.size() >= count:
			break
		var free := _free_cells(d, blocks, level, taken if level == 0 else {})
		var keys := free.keys()
		keys.sort()
		for c: Vector2i in keys:
			if out.size() >= count:
				break
			for along_x: bool in [false, true]:
				var other := c + (Vector2i(1, 0) if along_x else Vector2i(0, 1))
				if not free.has(c) or not free.has(other):
					continue
				var side := Vector2i(0, 1) if along_x else Vector2i(1, 0)
				var walls_beside := _walled(c - side, d) and _walled(other - side, d) \
					or _walled(c + side, d) and _walled(other + side, d)
				var head := c - (Vector2i(1, 0) if along_x else Vector2i(0, 1))
				if not walls_beside and not _walled(head, d):
					continue
				var center := (Vector2(c) + Vector2(other)) * 0.5 + Vector2(0.5, 0.5)
				# La cabecera (-Z del lecho) hacia el muro de [head] si lo hay; si no, a -Z o -X.
				var yaw := PI * 0.5 if along_x else 0.0
				out.append(Transform3D(Basis(Vector3.UP, yaw), Vector3(center.x, 1.0 + HouseDesign.STOREY * level,
					center.y)))
				for q in [c, other]:
					for k in [Vector2i.ZERO, side, -side]:
						free.erase(q + k)
				break
	return out


## Las celdas de la planta del piso [level] donde cabe algo: con suelo debajo, dos filas de aire encima, y
## lejos de la puerta, de los hogares y de la escalera (y sin las de [taken]).
static func _free_cells(d: Dictionary, blocks: Dictionary, level: int, taken: Dictionary) -> Dictionary:
	var row := HouseDesign.STOREY * level
	var door := HouseDesign.door(d)
	var inside_door := Vector2(int(door.x) + int(door.width) * 0.5, int(door.z) - 0.5)
	var hearths: Array[Vector2] = []
	for i in HouseDesign.hearth_count(d):
		var h := HouseDesign.hearth(d, i)
		hearths.append(Vector2(h.x, h.z))
	var stairs := {}
	for flight in HouseDesign.stair_flights(d):
		for j in range(-1, 4):
			for x: int in [flight.x, flight.beside]:
				stairs[Vector2i(x, int(flight.z) + j)] = true
	var out := {}
	for c: Vector2i in HouseDesign.inside_cells(d):
		if taken.has(c) or stairs.has(c):
			continue
		if not blocks.has(HouseDesign._key(Vector3i(c.x, row, c.y))):
			continue
		if blocks.has(HouseDesign._key(Vector3i(c.x, row + 1, c.y))) \
				or blocks.has(HouseDesign._key(Vector3i(c.x, row + 2, c.y))):
			continue
		var center := Vector2(c) + Vector2(0.5, 0.5)
		if level == 0 and center.distance_to(inside_door) < BED_DOOR_CLEAR:
			continue
		var near := false
		for h in hearths:
			near = near or level == 0 and center.distance_to(h) < BED_HEARTH_CLEAR
		if not near:
			out[c] = true
	return out


## Si la celda [c] es muro (o fuera) de la casa [d].
static func _walled(c: Vector2i, d: Dictionary) -> bool:
	return not HouseDesign.inside_cells(d).has(c)


## Una celda libre de [free] arrimada a un muro, la primera por orden; (-1, -1) si no queda.
static func _wall_cell(free: Dictionary, d: Dictionary) -> Vector2i:
	var keys := free.keys()
	keys.sort()
	for c: Vector2i in keys:
		for k in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if _walled(c + k, d):
				return c
	return Vector2i(-1, -1)


## El giro de un adorno en la celda [c] para que dé la espalda al muro más cercano.
static func _face_in(c: Vector2i, d: Dictionary) -> float:
	for k: Vector2i in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
		if _walled(c + k, d):
			return atan2(-float(k.x), -float(k.y))
	return 0.0


# --- Los puestos ---------------------------------------------------------------------------------

func _puesto_comida() -> Dictionary:
	return _stall(&"stall_food", [&"raw_fish", &"cooked_fish", &"cooked_meat", &"raw_fish", &"raw_meat"],
		[_prop(&"barrel", Vector3(0.45, 1.0, 0.45), 0.0), _prop(&"fish_rack", Vector3(1.5, 0.0, -1.6), 0.0, true)])


func _puesto_pieles() -> Dictionary:
	return _stall(&"stall_hides", [&"fur_mittens", &"antler", &"fur_moccasins", &"sinew", &"fur_hood"],
		[_prop(&"hide_rack", Vector3(1.5, 1.0, 0.12), 0.0), _prop(&"sack", Vector3(2.6, 1.0, 0.45), 0.4)])


func _puesto_cacharros() -> Dictionary:
	return _stall(&"stall_wares", [&"waterskin", &"flint_knife", &"torch_01", &"bone", &"fishing_hook"],
		[_prop(&"crate", Vector3(0.5, 1.0, 0.45), 0.2), _prop(&"crate", Vector3(0.5, 1.55, 0.45), 0.6),
			_prop(&"sack", Vector3(2.5, 1.0, 0.5), 0.0)])


## Puesto de mercadillo de 3 × 3: suelo de piedra seca, un mostrador de dos losas de piedra en la fila del
## medio con la mercancía [goods] y el paso entre ellas, cuatro postes de madera curtida en las esquinas y
## un tejadillo de paja a cuatro aguas (las piezas de HouseDesign). [props]: lo de detrás, en metros desde
## la esquina del suelo. El que vende ([kind]) atiende detrás del mostrador. El suelo va de x = 1 a 3 y
## de z = 1 a 3; el tejado, de 0 a 4.
func _stall(kind: StringName, goods: Array, props: Array) -> Dictionary:
	var b := {}
	for x in range(1, 4):
		for z in range(1, 4):
			HouseDesign._put(b, Vector3i(x, 0, z), CUBE, HouseDesign.FLOOR)
	for x in [1, 3]:
		HouseDesign._put(b, Vector3i(x, 1, 2), SLAB, HouseDesign.WALL)
	for corner: Vector2i in [Vector2i(1, 1), Vector2i(3, 1), Vector2i(1, 3), Vector2i(3, 3)]:
		for y in [1, 2]:
			HouseDesign._put(b, Vector3i(corner.x, y, corner.y), POST, HouseDesign.TIMBER)
	var levels := {}
	for x in range(0, 5):
		for z in range(0, 5):
			levels[Vector2i(x, z)] = mini(mini(x, 4 - x), mini(z, 4 - z))
	for c: Vector2i in levels:
		var piece := HouseDesign.roof_piece(levels, c)
		HouseDesign._put(b, Vector3i(c.x, 3 + int(levels[c]), c.y), piece[0], HouseDesign.ROOF, piece[1], piece[2])
	var all: Array = []
	for prop: SettlementProp in props:
		prop.pose.origin += Vector3(1.0, 0.0, 1.0)
		all.append(prop)
	for i in goods.size():
		var x := (1.2 + i * 0.3) if i < 3 else (3.3 + (i - 3) * 0.4)
		var shown := _prop(&"goods", Vector3(x, 1.5, 2.45 + (i % 2) * 0.2), 0.6 * i, false, goods[i])
		shown.scale = 1.5
		all.append(shown)
	var data := {"version": GridBlueprint.FORMAT_VERSION, "dynamic": false, "bounds_min": [0.0, 0.0, 0.0],
		"bounds_max": HouseDesign._bounds_max(b), "block_count": b.size(), "prop_count": 0,
		"grids": [{"cell_size": 1.0, "blocks": b, "props": [], "materials": {}}]}
	return {"data": data, "kind": &"stall", "door_cell": Vector2i(2, 3),
		"workplaces": [_seller(kind, Vector3(2.5, 1.0, 1.65), Vector3(2.5, 1.0, 4.5))], "props": all}


# --- Piezas --------------------------------------------------------------------------------------

## Un adorno (SettlementProp) de [kind] en [at] (m de la grid; con [grounded], en el terreno de fuera),
## girado [yaw]; [item]: la mercancía o la seña del letrero.
static func _prop(kind: StringName, at: Vector3, yaw: float, grounded := false, item := &"") -> SettlementProp:
	var p := SettlementProp.new()
	p.kind = kind
	p.pose = Transform3D(Basis(Vector3.UP, yaw), at)
	p.grounded = grounded
	p.item = item
	return p


## Un cercado de varas (SettlementProp &"pen") de [size] centrado en [at] (a ras de suelo, m de la grid)
## y girado [yaw], con [animals] dentro.
static func _pen(at: Vector3, yaw: float, size: Vector2, animals: Array[StringName]) -> SettlementProp:
	var p := _prop(&"pen", at, yaw, true)
	p.size = size
	p.animals = animals
	return p


## Leñera (SettlementDecor.woodpile): la pila de troncos a lo largo de X de su pose, detrás (-Z), el
## tajo delante y el leñador más allá, mirándolo. [at]: su centro a ras de suelo (m de la grid);
## [yaw]: el giro que lleva su -Z (la pila) hacia la pared.
static func _woodpile(at: Vector3, yaw: float) -> SettlementWorkplace:
	var w := SettlementWorkplace.new()
	w.kind = &"woodpile"
	w.pose = Transform3D(Basis(Vector3.UP, yaw), at)
	w.size = Vector2(2.6, 3.2)
	w.stands = PackedVector3Array([Vector3(0.0, 0.0, 1.25)])
	w.looks = PackedVector3Array([Vector3(0.0, 0.0, 0.45)])
	return w


## Huerto de [size] (m) centrado en [at] (a ras de suelo) y girado [yaw], con surcos a lo largo de X y
## [workers] granjeros entre ellos, mirando a lo largo del surco.
static func _garden(at: Vector3, yaw: float, size: Vector2, workers: int) -> SettlementWorkplace:
	var w := SettlementWorkplace.new()
	w.kind = &"garden"
	w.pose = Transform3D(Basis(Vector3.UP, yaw), at)
	w.size = size
	for i in workers:
		var x := lerpf(-size.x * 0.5 + 1.0, size.x * 0.5 - 1.0, (i + 0.5) / workers)
		var z := 0.5 if i % 2 == 0 else -0.5
		w.stands.append(Vector3(x, 0.0, z))
		w.looks.append(Vector3(x + 1.0, 0.0, z))
	return w


## Banco de trabajo (el de la edad de piedra, con el lado de trabajo a +Z) en el suelo de la casa: su
## centro en [at] (m de la grid, en lo alto del suelo), girado [yaw]; el artesano delante.
static func _bench(at: Vector3, yaw: float) -> SettlementWorkplace:
	var w := SettlementWorkplace.new()
	w.kind = &"bench"
	w.pose = Transform3D(Basis(Vector3.UP, yaw), at)
	w.indoor = true
	w.size = Vector2(1.3, 0.6)
	w.stands = PackedVector3Array([Vector3(0.0, 0.0, 0.75)])
	w.looks = PackedVector3Array([Vector3(0.0, 0.0, 0.0)])
	return w


## El que vende ([kind]: tienda o puesto) de pie en [stand] mirando a [look] (m de la grid, en lo alto
## del suelo), sin nada que se vea: el mostrador y la mercancía son de la casa.
static func _seller(kind: StringName, stand: Vector3, look: Vector3) -> SettlementWorkplace:
	var w := SettlementWorkplace.new()
	w.kind = kind
	w.pose = Transform3D(Basis.IDENTITY, stand)
	w.indoor = true
	w.size = Vector2(1.0, 1.0)
	w.stands = PackedVector3Array([Vector3.ZERO])
	w.looks = PackedVector3Array([look - stand])
	return w


## El herrero de pie en [stand] golpeando en el yunque de [anvil] (m de la grid, en lo alto del suelo).
static func _smith(stand: Vector3, anvil: Vector3) -> SettlementWorkplace:
	return _seller(&"forge", stand, anvil)


func _save(res: Resource, path: String) -> void:
	var err := ResourceSaver.save(res, path)
	if err != OK:
		push_error("no se pudo guardar %s: %s" % [path, error_string(err)])
