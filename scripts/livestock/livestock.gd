class_name Livestock
extends Node

## El ganado del jugador (FarmAnimal): lo saca, lo guarda con la partida (categoría "npc") y lo quita.
## Un animal comprado llega como un objeto con LivestockTrait (la cabra, la vaca, el ternero del
## granjero, SettlementTrade): en cuanto entra en el inventario del jugador sale el animal a su lado,
## siguiéndolo, y el objeto se va. Cuelga de SettlementManager, como las mascotas (AnimalCompanions).
## Ver docs/livestock.md.

const GROUP := &"livestock"

var entity_id := ""
var save_category := "npc"

var _host: Node3D
var _terrain: Node3D
var _player: Node3D
var _animals: Array[FarmAnimal] = []
## Lo de la partida cargada que aún no ha salido: sale cuando el jugador pisa suelo.
var _saved: Array = []
var _hooked: Inventory


## El de la partida, o null.
static func keeper(tree: SceneTree) -> Livestock:
	return tree.get_first_node_in_group(GROUP) as Livestock if tree != null else null


## [host]: de quien cuelgan (el planeta, por el origen flotante); [terrain]: su vertical y el marco en
## que se guardan; [player]: a quien siguen.
func setup(host: Node3D, terrain: Node3D, player: Node3D) -> void:
	_host = host
	_terrain = terrain
	_player = player
	add_to_group(GameManager.SAVEABLE_GROUP)
	add_to_group(GROUP)


## Los de ahora.
func animals() -> Array[FarmAnimal]:
	var out: Array[FarmAnimal] = []
	for animal in _animals:
		if is_instance_valid(animal) and animal.is_inside_tree() and not animal.is_queued_for_deletion():
			out.append(animal)
	return out


func _physics_process(_delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		return
	_hook()
	if _saved.is_empty() or GameManager.current_state != GameManager.State.PLAYING:
		return
	var body := _player as CharacterBody3D
	if body != null and not body.is_on_floor():
		return
	var entries := _saved.duplicate()
	_saved.clear()
	for entry: Dictionary in entries:
		spawn(StringName(entry.get("species", "goat")), entry)


## Lo que entra en el inventario del jugador con LivestockTrait sale como animal.
func _hook() -> void:
	var inventory := _player.get("inventory") as Inventory
	if inventory == null or inventory == _hooked:
		return
	if _hooked != null and is_instance_valid(_hooked) and _hooked.item_added.is_connected(_on_item_added):
		_hooked.item_added.disconnect(_on_item_added)
	_hooked = inventory
	inventory.item_added.connect(_on_item_added)


func _on_item_added(data: ItemData, quantity: int) -> void:
	var kind_of := data.get_trait(LivestockTrait) as LivestockTrait if data != null else null
	if kind_of == null:
		return
	# Sale del inventario después de esta señal (quien lo metía aún está en ello).
	_release.call_deferred(data, quantity)


func _release(data: ItemData, quantity: int) -> void:
	var removed := _hooked.remove_item(data, quantity) if _hooked != null else 0
	receive(data, removed)


## Saca [count] animales de [data] (un objeto con LivestockTrait) junto al jugador, siguiéndolo. Cuántos.
func receive(data: ItemData, count: int) -> int:
	var kind_of := data.get_trait(LivestockTrait) as LivestockTrait if data != null else null
	if kind_of == null:
		return 0
	var made := 0
	for i in count:
		if spawn(kind_of.species) != null:
			made += 1
	return made


## Saca un animal de [kind]: donde se guardó ([entry] "at"/"facing") o, sin eso, junto al jugador.
func spawn(kind: StringName, entry := {}) -> FarmAnimal:
	if not FarmAnimal.SPECIES.has(kind) or _host == null:
		return null
	var animal := FarmAnimal.new()
	animal.setup(kind, _terrain, _player)
	animal.gravity = float(_host.get("gravity_strength")) if _host.get("gravity_strength") != null else 9.8
	var raw: Array = entry.get("at", [])
	var placed := raw.size() == 3
	var at := _player.global_transform
	if placed:
		var local := Vector3(raw[0], raw[1], raw[2])
		var up := local.normalized()
		var facing_raw: Array = entry.get("facing", [])
		var forward := Vector3(facing_raw[0], facing_raw[1], facing_raw[2]) if facing_raw.size() == 3 else Vector3.FORWARD
		forward = (forward - up * forward.dot(up)).normalized()
		if not forward.is_finite() or forward.is_zero_approx():
			forward = up.cross(Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.FORWARD).normalized()
		at = _terrain.global_transform * Transform3D(Basis(up.cross(forward), up, forward), local)
	animal.transform = _host.global_transform.affine_inverse() * at
	_host.add_child(animal)
	_animals.append(animal)
	animal.tree_exiting.connect(func() -> void: _animals.erase(animal))
	if not entry.is_empty():
		animal.restore(entry)
	if not placed:
		animal.appear_near_player()
	animal.reset_physics_interpolation()
	return animal


# --- Cría (FarmAnimal._try_mate, _give_birth) -------------------------------------------------------

## Un macho contento con el que [female] puede criar: a menos de FarmAnimal.MATE_REACH m o en su mismo
## cercado. null si no hay.
func find_mate(female: FarmAnimal) -> FarmAnimal:
	var pen := Fence.pen_at(female.get_tree(), female.global_position)
	for animal in animals():
		if not animal.mates_with(female) or not animal.is_content():
			continue
		if animal.global_position.distance_to(female.global_position) < FarmAnimal.MATE_REACH:
			return animal
		if pen != null and pen.contains(animal.global_position):
			return animal
	return null


## El sitio (m²) que queda donde está [female] para una cría más: en su cercado, lo que mide menos lo
## que ocupan los de dentro; fuera, FarmAnimal.FREE_ROOM menos los de a menos de HERD_REACH m. Las crías
## que aún no han nacido (las hembras preñadas) cuentan ya. 0 con FarmAnimal.MAX_ANIMALS.
func room_left(female: FarmAnimal) -> float:
	var all := animals()
	var expected := 0
	for animal in all:
		if animal.pregnant >= 0.0:
			expected += 1
	if all.size() + expected >= FarmAnimal.MAX_ANIMALS:
		return 0.0
	var pen := Fence.pen_at(female.get_tree(), female.global_position)
	var room := pen.area() if pen != null else FarmAnimal.FREE_ROOM
	for animal in all:
		var here := pen.contains(animal.global_position) if pen != null \
			else animal.global_position.distance_to(female.global_position) < FarmAnimal.HERD_REACH
		if not here:
			continue
		room -= animal.room()
		if animal.pregnant >= 0.0:
			room -= float(FarmAnimal.SPECIES[StringName(animal._info.young)].room)
	return maxf(room, 0.0)


## La cría de [mother]: sale a su lado, hará lo mismo que ella (seguir al jugador o esperar en su sitio)
## y de mayor será hembra o macho al azar (FarmAnimal.SPECIES "adults").
func born(mother: FarmAnimal) -> FarmAnimal:
	var kind := StringName(mother._info.young)
	var to_local := _terrain.global_transform.affine_inverse()
	var at := to_local * mother.global_position
	var facing := to_local.basis * mother.facing()
	var adults: Array = FarmAnimal.SPECIES[kind].get("adults", [])
	var entry := {"species": String(kind), "mode": int(mother.mode), "at": [at.x, at.y, at.z],
		"facing": [facing.x, facing.y, facing.z],
		"adult": String(adults.pick_random()) if not adults.is_empty() else ""}
	if mother.mode == FarmAnimal.Mode.WAIT and mother.wait_spot.is_finite():
		entry.wait_spot = [mother.wait_spot.x, mother.wait_spot.y, mother.wait_spot.z]
	var young := spawn(kind, entry)
	if young != null:
		young.place_beside(mother)
	return young


## Quita a [animal] (sacrificado, muerto).
func remove(animal: FarmAnimal) -> void:
	_animals.erase(animal)
	if is_instance_valid(animal):
		if animal.get_parent() != null:
			animal.get_parent().remove_child(animal)
		animal.queue_free()


## Muere de hambre o de sed (FarmingRules.starve_kills): queda la fauna muerta, como al sacrificarlo.
func starve(animal: FarmAnimal) -> void:
	var survival = _player.get("survival") if _player != null else null
	if survival != null:
		survival.notify(tr("LIVESTOCK_STARVED") % FarmAnimal._capital(animal.display_name()))
	LivestockActions.kill(_player, animal)


func get_save_data() -> Dictionary:
	var out: Array = []
	var to_local := _terrain.global_transform.affine_inverse()
	for animal in animals():
		var at := to_local * animal.global_position
		var facing := to_local.basis * animal.facing()
		var entry := animal.save_data()
		entry.at = [at.x, at.y, at.z]
		entry.facing = [facing.x, facing.y, facing.z]
		out.append(entry)
	# Los que aún no habían salido, como venían.
	out.append_array(_saved)
	return {"animals": out}


## Antes de cargar: los de ahora se van.
func prepare_restore() -> void:
	for animal in animals():
		remove(animal)
	_animals.clear()
	_saved.clear()


func restore_save_data(data: Dictionary) -> void:
	prepare_restore()
	for entry in data.get("animals", []):
		if entry is Dictionary:
			_saved.append(entry)
