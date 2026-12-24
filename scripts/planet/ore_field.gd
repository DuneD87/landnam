@tool
class_name OreField
extends RefCounted

## Las menas del terreno: sus parámetros en el grafo de vóxeles y lo que suelta cada una al picarla.


## Empuja los parámetros de ore del JSON a los nodos nombrados del VoxelGraph (earth_ore_field.tres lo
## genera tools/terrain/build_ore_field.py desde el mismo JSON; ver docs/terrain_materials.md#menas).
## Las vetas de un "spot_group" comparten manchas y profundidad (las pone la primera del grupo) y se
## reparten las alturas en franjas seguidas.
static func apply(functions: Array, ores: Array, radius: float) -> void:
	var groups := {}
	for ore in ores:
		if ore.has("spot_group"):
			var key := String(ore.spot_group)
			if not groups.has(key):
				groups[key] = []
			groups[key].append(ore)
			continue
		var type_id := int(ore.get("type_id", 1))
		_push_ore_spots(functions, "ore_spots_%d" % type_id, ore)
		if ore.has("depth_min"):
			_apply_cave_ore_band(functions, type_id, ore, radius)
			continue
		_push_ore_depth(functions, "ore_depth_%d" % type_id, ore)
		if ore.has("min_height") or ore.has("max_height"):
			var soft: float = maxf(float(ore.get("height_softness", 20.0)), 0.001)
			var low: float = radius + float(ore.get("min_height", -1.0e6))
			var high: float = radius + float(ore.get("max_height", 1.0e6))
			VoxelGraphTools.set_smoothstep(functions, "ore_alt_lo_%d" % type_id, low - soft, low)
			VoxelGraphTools.set_smoothstep(functions, "ore_alt_hi_%d" % type_id, high + soft, high)
	for key: String in groups:
		var members: Array = groups[key]
		var first: Dictionary = members[0]
		_push_ore_spots(functions, "ore_spots_%s" % key, first)
		_push_ore_depth(functions, "ore_depth_%s" % key, first)
		var ordered := members.duplicate()
		ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a.get("min_height", 0.0)) < float(b.get("min_height", 0.0)))
		var edges: Array[float] = []
		for ore: Dictionary in ordered:
			edges.append(float(ore.get("min_height", 0.0)))
		edges.append(float(ordered.back().get("max_height", 4000.0)))
		var soft: float = maxf(float(first.get("height_softness", 12.0)), 0.001)
		for k in edges.size():
			VoxelGraphTools.set_smoothstep(functions, "ore_step_%s_%d" % [key, k], radius + edges[k] - soft * 0.5,
				radius + edges[k] + soft * 0.5)


static func _push_ore_spots(functions: Array, spots_name: String, ore: Dictionary) -> void:
	var spots_fn := VoxelGraphTools.owner(functions, spots_name)
	if spots_fn == null:
		push_warning("Planet: no se encontró el nodo Spots3D '%s' en ninguna función." % spots_name)
		return
	var spots := spots_fn.find_node_by_name(spots_name)
	var type := VoxelGraphFunction.NODE_SPOTS_3D
	VoxelGraphTools.push_param(spots_fn, spots, type, "seed", int(ore.get("noise_seed", 0)))
	VoxelGraphTools.push_param(spots_fn, spots, type, "cell_size", float(ore.get("cell_size", 40.0)))
	VoxelGraphTools.push_param(spots_fn, spots, type, "spot_radius", float(ore.get("spot_radius", 12.0)))
	VoxelGraphTools.push_param(spots_fn, spots, type, "jitter", float(ore.get("jitter", 0.9)))


## La profundidad bajo la superficie hasta la que llega la veta (el Divide del gate).
static func _push_ore_depth(functions: Array, depth_name: String, ore: Dictionary) -> void:
	var depth_fn := VoxelGraphTools.owner(functions, depth_name)
	if depth_fn == null:
		push_warning("Planet: no se encontró el nodo Divide '%s' del gate de profundidad." % depth_name)
		return
	var depth_node := depth_fn.find_node_by_name(depth_name)
	var depth: float = maxf(float(ore.get("surface_depth", 10.0)), 0.001)
	VoxelGraphTools.push_param(depth_fn, depth_node, VoxelGraphFunction.NODE_DIVIDE, "b", depth)


## Empuja los params de un ore de cueva: banda de profundidad radial + gate de proximidad a la cueva.
static func _apply_cave_ore_band(functions: Array, type_id: int, ore: Dictionary, radius: float) -> void:
	var depth_min: float = maxf(float(ore.get("depth_min", 10.0)), 0.0)
	var depth_max: float = maxf(float(ore.get("depth_max", 60.0)), depth_min + 0.001)
	var soft: float = maxf(float(ore.get("band_softness", 10.0)), 0.001)
	var alt_high: float = radius - depth_min
	var alt_low: float = radius - depth_max

	VoxelGraphTools.set_smoothstep(functions, "ore_band_lo_%d" % type_id, alt_low, alt_low + soft)
	VoxelGraphTools.set_smoothstep(functions, "ore_band_hi_%d" % type_id, alt_high + soft, alt_high)

	var shell: float = maxf(float(ore.get("cave_shell", 12.0)), 0.001)
	VoxelGraphTools.set_smoothstep(functions, "cave_gate_%d" % type_id, -shell, 0.0)


## Lo que suelta cada mena (type_id -> objeto, cantidades y nivel de pico); el terreno lo lleva en su meta
## "ore_drops".
static func drop_table(ores: Array) -> Dictionary:
	var table := {}
	for ore in ores:
		var tid := int(ore.get("type_id", 0))
		if tid <= 0:
			continue
		table[tid] = {
			"item_id": StringName(ore.get("drop_item", "stone_01")),
			"min_count": int(ore.get("drop_count_min", 1)),
			"max_count": int(ore.get("drop_count_max", 1)),
			# Nivel de pico que pide (ItemData.mining_power): con menos, la veta solo da piedra.
			"tier": int(ore.get("pick_tier", 1)),
		}
	return table
