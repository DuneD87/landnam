class_name SettlementPrefab extends Resource

## Una construcción de los poblados: un blueprint (el JSON de GridBlueprint.capture, guardado con el
## martillo o generado por tools/build_settlement_prefabs.tscn) y lo que el trazado del poblado necesita
## saber de él. La huella y el suelo salen del propio blueprint: su grid principal (la primera, la de
## más bloques) es la que se sube al terreno con un zócalo (SettlementLayout).

## Nombre corto y único: identifica la construcción en el plan y en sus grids (source_blueprint).
@export var id: StringName
## Para qué sirve ("house", "longhouse", "storage", "church", "shop", "smithy", "stall").
@export var kind: StringName = &"house"
## El blueprint.
@export_file("*.json") var blueprint_path: String
## Lado de la puerta en las celdas de la grid principal (±X o ±Z): el poblado lo gira hacia la plaza y
## le pone delante la rampa que haga falta.
@export var door: Vector3i = Vector3i(0, 0, 1)
## Celda (x, z) de la grid principal por la que se entra: la rampa sale de la de delante.
@export var door_cell: Vector2i = Vector2i.ZERO
## Material del zócalo y de la rampa.
@export var foundation_material: String = "stone"
## Los lechos de los vecinos (SettlementPopulation: uno por vecino): la pose de cada uno en la grid
## principal (m), en lo alto del suelo, con la cabecera hacia -Z. El poblado los pone (Bedroll sin
## guardar) y los aldeanos duermen en ellos (Villager).
@export var beds: Array[Transform3D] = []
## Sus sitios de trabajo (la leñera, el huerto, el banco, el puesto): ver SettlementWorkplace.
@export var workplaces: Array[SettlementWorkplace] = []
## Su decorado (barriles, mercancía, letrero...): ver SettlementProp.
@export var props: Array[SettlementProp] = []

## Las medidas de la casa (HouseDesign) si es una de ellas: el poblado le pone su nodo House (los remates,
## los hogares con su humo, la campana y los bancos) y no la centra en su grid (SettlementManager).
@export var design: Dictionary = {}

static var _cache := {}
## El blueprint de un prefab hecho en memoria (las obras de la muralla de piedra: SettlementRampart.prefab):
## si lo hay, load_data lo da en vez de leer blueprint_path.
var built_data := {}


## El blueprint leído (se lee una vez por ruta). {} si no se puede.
func load_data() -> Dictionary:
	if not built_data.is_empty():
		return built_data
	if _cache.has(blueprint_path):
		return _cache[blueprint_path]
	var data := {}
	var file := FileAccess.open(blueprint_path, FileAccess.READ)
	if file != null:
		var parsed: Variant = JSON.parse_string(file.get_as_text())
		if parsed is Dictionary and not (parsed.get("grids", []) as Array).is_empty():
			data = parsed
	if data.is_empty():
		push_warning("[settlements] no se puede leer el blueprint %s" % blueprint_path)
	_cache[blueprint_path] = data
	return data


## El zócalo y la rampa del plano ("extra": x, y, z, bloque, cuartos de vuelta) en [blocks].
static func add_foundation(blocks: Dictionary, extra: PackedInt32Array, material: String) -> void:
	for i in range(0, extra.size(), 5):
		blocks[Vector3i(extra[i], extra[i + 1], extra[i + 2])] = {"block_id": extra[i + 3],
			"material_id": material, "rotation_basis": Basis(Vector3.UP, extra[i + 4] * PI * 0.5),
			"mirrored": false, "mirror_axis": -1}


## Lo que el trazado mide del blueprint: {"cell": lado de celda de la grid principal, "floor": sus
## celdas más bajas (Vector2i x, z), "floor_y": su altura en celdas, "min"/"max": la caja de todo el
## blueprint en metros (aleros y frontones incluidos) y de lo que ocupan sus sitios de trabajo y su
## decorado de fuera, "body_min"/"body_max": la del blueprint solo}. {} si no hay blueprint.
func measure() -> Dictionary:
	var data := load_data()
	if data.is_empty():
		return {}
	var main: Dictionary = (data.grids as Array)[0]
	var cells := GridBlueprint.blocks_dict(main)
	var floor_y := 1 << 30
	for c: Vector3i in cells:
		floor_y = mini(floor_y, c.y)
	var floor_cells: Array[Vector2i] = []
	for c: Vector3i in cells:
		if c.y == floor_y:
			floor_cells.append(Vector2i(c.x, c.z))
	var lo := GridBase._array_to_vec3(data.get("bounds_min", [0, 0, 0]))
	var hi := GridBase._array_to_vec3(data.get("bounds_max", [0, 0, 0]))
	var body_lo := lo
	var body_hi := hi
	for work in workplaces:
		if work != null and not work.indoor:
			for corner in work.corners():
				lo = Vector3(minf(lo.x, corner.x), lo.y, minf(lo.z, corner.z))
				hi = Vector3(maxf(hi.x, corner.x), hi.y, maxf(hi.z, corner.z))
	for prop in props:
		if prop != null and prop.grounded:
			var half := prop.size * 0.5 if prop.size != Vector2.ZERO else Vector2(0.5, 0.5)
			for q: Vector2 in [Vector2(-half.x, -half.y), Vector2(half.x, -half.y), Vector2(half.x, half.y),
					Vector2(-half.x, half.y)]:
				var at := prop.pose * Vector3(q.x, 0.0, q.y)
				lo = Vector3(minf(lo.x, at.x), lo.y, minf(lo.z, at.z))
				hi = Vector3(maxf(hi.x, at.x), hi.y, maxf(hi.z, at.z))
	return {"cell": float(main.get("cell_size", 1.0)), "floor": floor_cells, "floor_y": floor_y,
		"min": lo, "max": hi, "body_min": body_lo, "body_max": body_hi}
