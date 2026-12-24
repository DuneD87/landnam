class_name PlacedStructure
extends Node3D

## Lo que se planta en el suelo o en la cubierta de un barco desde su objeto (GroundPlaceableTrait):
## lecho, trono, bancada, cofre, bebedero, estación de trabajo y los fuegos (FireStation). Aquí va lo
## común: los grupos, el id con el que se guarda, su sitio y el barco del que cuelga, buscar el más
## cercano y quitarlo. Cada clase llama a _enroll en su _ready con su grupo; si se usa con la E, tiene
## use (UseTarget); si a veces no se puede quitar, removal_problem; y si guarda algo más, amplía
## get_save_data y restore_save_data. Ver docs/items.md.

## Desde dónde se usa con E (m, desde los pies).
const REACH := 2.6

var entity_id := ""
var save_category := "planet"
var discard_on_load := true
## El barco del que colgaba al guardar (GroundPlaceableTrait.restore_ship).
var _ship_id := ""
## El grupo de los de su clase (_enroll).
var _group := &""


## Lo mete en su grupo [group], en el de lo plantado, en el de lo que se guarda y, si tiene use, en el de lo
## que se usa con la E, y le da un id que empieza por [id_prefix] si no lo trae de la partida.
func _enroll(group: StringName, id_prefix: String) -> void:
	_group = group
	add_to_group(group)
	add_to_group(GroundPlaceableTrait.PLACED_GROUP)
	if has_method(&"use"):
		add_to_group(UseTarget.GROUP)
	add_to_group(GameManager.SAVEABLE_GROUP)
	if entity_id == "":
		entity_id = "%s_%d_%d" % [id_prefix, Time.get_unix_time_from_system(), randi()]


## Lo quita del mundo. Sale de los grupos ya: se libera al acabar el cuadro y antes se volvería a contar,
## guardar o recoger.
func retire() -> void:
	for group in [_group, GroundPlaceableTrait.PLACED_GROUP, GameManager.SAVEABLE_GROUP, UseTarget.GROUP]:
		if is_in_group(group):
			remove_from_group(group)
	queue_free()


## Por qué no se puede quitar ahora con el martillo (PlacedRemover), o "" si se puede.
func removal_problem() -> String:
	return ""


## Lo más cercano a [position] (mundo) de [group], a menos de [reach] m, o null. Cada clase lo ofrece
## con su tipo en nearest().
static func closest(tree: SceneTree, group: StringName, position: Vector3, reach: float) -> PlacedStructure:
	var best: PlacedStructure = null
	var distance := reach
	for node in tree.get_nodes_in_group(group):
		var placed := node as PlacedStructure
		if placed == null or not placed.is_inside_tree() or placed.is_queued_for_deletion():
			continue
		var d := placed.global_position.distance_to(position)
		if d <= distance:
			best = placed
			distance = d
	return best


## Lo de [group] a menos de [reach] m de [at] (mundo), del más cercano a [from] al más lejano.
static func within(tree: SceneTree, group: StringName, at: Vector3, reach: float, from: Vector3) -> Array[PlacedStructure]:
	var out: Array[PlacedStructure] = []
	for node in tree.get_nodes_in_group(group):
		var placed := node as PlacedStructure
		if placed != null and placed.is_inside_tree() and not placed.is_queued_for_deletion() \
				and placed.global_position.distance_to(at) <= reach:
			out.append(placed)
	out.sort_custom(func(a: PlacedStructure, b: PlacedStructure) -> bool:
		return a.global_position.distance_to(from) < b.global_position.distance_to(from))
	return out


## El de [group] con ese id, o null.
static func with_id(tree: SceneTree, group: StringName, id: String) -> PlacedStructure:
	for node in tree.get_nodes_in_group(group):
		var placed := node as PlacedStructure
		if placed != null and placed.entity_id == id and not placed.is_queued_for_deletion():
			return placed
	return null


func get_save_data() -> Dictionary:
	var data := SavedTransform.of(self)
	data["ship"] = GroundPlaceableTrait.ship_id(self)
	return data


func restore_save_data(data: Dictionary) -> void:
	_ship_id = String(data.get("ship", ""))
	SavedTransform.restore(self, data)


func post_restore() -> void:
	GroundPlaceableTrait.restore_ship(self, _ship_id)
