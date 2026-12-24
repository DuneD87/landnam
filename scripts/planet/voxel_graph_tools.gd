@tool
class_name VoxelGraphTools
extends RefCounted

## Lo que se repite al preparar un grafo de vóxeles (VoxelGraphFunction): recorrer sus subfunciones,
## encontrar un nodo por su nombre en cualquiera de ellas y ajustarlo.


## La función principal de [target] (un generador o una función) y todas sus subfunciones.
static func functions(target) -> Array:
	var root: VoxelGraphFunction = target.get_main_function() if target is VoxelGeneratorGraph else target
	var out: Array = [root]
	gather(root, out)
	return out


## Recorre la función principal y todas las sub-funciones (nodos Function) recursivamente.
static func gather(fn: VoxelGraphFunction, acc: Array) -> void:
	for node_id in fn.get_node_ids():
		if fn.get_node_type_id(node_id) != VoxelGraphFunction.NODE_FUNCTION:
			continue
		var sub = fn.get_node_param(node_id, 0)
		if sub is VoxelGraphFunction and not acc.has(sub):
			acc.append(sub)
			gather(sub, acc)


## Devuelve la (sub)función que contiene un nodo con ese nombre, o null.
static func owner(functions: Array, node_name: String) -> VoxelGraphFunction:
	for fn in functions:
		if fn.find_node_by_name(node_name) > 0:
			return fn
	return null


## Localiza un nodo por nombre en cualquier (sub)función y le fija ese ajuste, sea un input por
## defecto o un param del nodo. Devuelve false si el nodo no está en ninguna.
static func set_value(functions: Array, node_name: String, setting: String, value) -> bool:
	var fn := owner(functions, node_name)
	if fn == null:
		push_warning("Planet: no se encontró el nodo '%s' del grafo." % node_name)
		return false
	var node_id := fn.find_node_by_name(node_name)
	push_param(fn, node_id, fn.get_node_type_id(node_id), setting, value)
	return true


## Localiza un Smoothstep por nombre en cualquier (sub)función y le fija edge0/edge1.
static func set_smoothstep(functions: Array, node_name: String, edge0: float, edge1: float) -> void:
	var fn := owner(functions, node_name)
	if fn == null:
		push_warning("Planet: no se encontró el Smoothstep '%s'." % node_name)
		return
	var node_id := fn.find_node_by_name(node_name)
	var tid := fn.get_node_type_id(node_id)
	push_param(fn, node_id, tid, "edge0", edge0)
	push_param(fn, node_id, tid, "edge1", edge1)


## Parchea el 'radius' del SdfSphere donde esté; devuelve true si parcheó algo.
static func apply_radius(fn: VoxelGraphFunction, radius_value: float) -> bool:
	var patched := false
	for node_id in fn.get_node_ids():
		if fn.get_node_type_id(node_id) == VoxelGraphFunction.NODE_SDF_SPHERE:
			fn.set_node_default_input_by_name(node_id, "radius", radius_value)
			patched = true
	return patched


static func push_param(fn: VoxelGraphFunction, node_id: int, type_id: int, setting: String, value) -> void:
	var info = fn.get_node_type_info(type_id)
	var in_idx := input_index(info, setting)
	if in_idx >= 0:
		if fn.has_method("set_node_default_input"):
			fn.set_node_default_input(node_id, in_idx, value)
		else:
			push_warning("Planet: '%s' es input (idx %d) pero set_node_default_input no existe; ponlo a mano en el editor." % [setting, in_idx])
	else:
		fn.set_node_param_by_name(node_id, setting, value)


static func input_index(info, setting: String) -> int:
	if info is Dictionary and info.has("inputs"):
		var i := 0
		for desc in info["inputs"]:
			if _desc_name(desc) == setting:
				return i
			i += 1
	return -1


static func _desc_name(desc) -> String:
	if desc is Dictionary:
		if desc.has("name") and desc["name"] is String:
			return desc["name"]
		for k in desc:
			if desc[k] is String:
				return desc[k]
	return ""


## Nodo conectado a `a` por su primera entrada; `b` (segunda entrada) es un id de nodo si es int,
## una constante si es float y nada en los nodos de una entrada (Sin, Floor).
static func op(graph: VoxelGraphFunction, type: int, a: int, b = null, a_port: int = 0) -> int:
	var node := graph.create_node(type, Vector2())
	graph.add_connection(a, a_port, node, 0)
	if b is int:
		graph.add_connection(b, 0, node, 1)
	elif b != null:
		graph.set_node_default_input(node, 1, float(b))
	return node


static func compile(graph_generator: VoxelGeneratorGraph) -> void:
	var compile_result = graph_generator.compile()
	if compile_result is Dictionary and not compile_result.get("success", true):
		push_error("Planet: VoxelGraph compile falló: %s (nodo %s)" % [
			compile_result.get("message", ""), compile_result.get("node_id", -1)])
