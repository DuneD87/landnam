class_name AnimalCompanions
extends Node

## Las mascotas del jugador (AnimalCompanion): las de STARTING van con él desde el principio de la partida
## y para siempre. Aparecen a su lado en cuanto pisa suelo (también en una partida guardada antes de que
## existieran) y se guardan con la partida (categoría "npc"): dónde están (marco del terreno), hacia dónde
## miran, si siguen o esperan (y dónde), su vida y si están malheridas. Las órdenes de la rueda del grupo
## (GroupCommand) les llegan por aquí, con las de los compañeros. Ver docs/animal_companions.md.

## Las que trae la partida.
const STARTING: Array[String] = ["res://data/companions/nuca.tres", "res://data/companions/tuna.tres"]
## Para que GroupCommand las encuentre.
const GROUP := &"animal_companions"

var entity_id := ""
var save_category := "npc"

var _host: Node3D
var _terrain: Node3D
var _player: Node3D
var _profiles: Array[AnimalCompanionProfile] = []
var _pets: Array[AnimalCompanion] = []
## Lo de la partida cargada que aún no ha salido (id -> entrada): sale cuando el jugador pisa suelo.
var _saved := {}


## [host]: de quien cuelgan (el planeta, por el origen flotante); [terrain]: su vertical y el marco en
## que se guardan; [player]: a quien siguen; [starting]: los perfiles que trae (las pruebas sacan una sola).
func setup(host: Node3D, terrain: Node3D, player: Node3D, starting: Array[String] = STARTING) -> void:
	_host = host
	_terrain = terrain
	_player = player
	for path in starting:
		var p := load(path) as AnimalCompanionProfile
		if p != null:
			_profiles.append(p)
	add_to_group(GameManager.SAVEABLE_GROUP)
	add_to_group(GROUP)


## Las de ahora.
func pets() -> Array[AnimalCompanion]:
	var out: Array[AnimalCompanion] = []
	for pet in _pets:
		if is_instance_valid(pet) and pet.is_inside_tree():
			out.append(pet)
	return out


func _physics_process(_delta: float) -> void:
	if _player == null or not is_instance_valid(_player) or GameManager.current_state != GameManager.State.PLAYING:
		return
	var body := _player as CharacterBody3D
	if body != null and not body.is_on_floor():
		return
	for p in _profiles:
		if _find(p.id) == null:
			_spawn(p, _saved.get(String(p.id), {}))


func _find(id: StringName) -> AnimalCompanion:
	for pet in _pets:
		if is_instance_valid(pet) and pet.profile.id == id:
			return pet
	return null


## Saca a [p]: donde se guardó ([entry] "at"/"facing") o, sin eso, junto al jugador.
func _spawn(p: AnimalCompanionProfile, entry: Dictionary) -> AnimalCompanion:
	var pet := AnimalCompanion.new()
	pet.setup(p, _terrain, _player)
	pet.gravity = float(_host.get("gravity_strength")) if _host.get("gravity_strength") != null else 9.8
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
			forward = (Vector3.FORWARD - up * up.z).normalized()
		at = _terrain.global_transform * Transform3D(Basis(up.cross(forward), up, forward), local)
	pet.transform = _host.global_transform.affine_inverse() * at
	_host.add_child(pet)
	_pets.append(pet)
	pet.tree_exiting.connect(func() -> void: _pets.erase(pet))
	if not entry.is_empty():
		pet.restore(entry)
	if not placed:
		pet.appear_near_player()
	pet.reset_physics_interpolation()
	_saved.erase(String(p.id))
	return pet


func get_save_data() -> Dictionary:
	var out: Array = []
	var to_local := _terrain.global_transform.affine_inverse()
	for pet in pets():
		var at := to_local * pet.global_position
		var facing := to_local.basis * pet.facing()
		var entry := pet.save_data()
		entry.id = String(pet.profile.id)
		entry.at = [at.x, at.y, at.z]
		entry.facing = [facing.x, facing.y, facing.z]
		out.append(entry)
	# Las que aún no habían salido, como venían.
	for id: String in _saved:
		if _find(StringName(id)) == null:
			out.append(_saved[id])
	return {"pets": out}


## Antes de cargar: las de ahora se van; salen las de la partida (o, si no trae, de nuevas junto al jugador).
func prepare_restore() -> void:
	for pet in pets():
		_pets.erase(pet)
		if pet.get_parent() != null:
			pet.get_parent().remove_child(pet)
		pet.queue_free()
	_saved.clear()


func restore_save_data(data: Dictionary) -> void:
	prepare_restore()
	for entry: Dictionary in data.get("pets", []):
		_saved[str(entry.get("id", ""))] = entry


# --- Órdenes (GroupCommand) -----------------------------------------------------------------------

func _to(who: Array[AnimalCompanion]) -> Array[AnimalCompanion]:
	return pets() if who.is_empty() else who


## Cuántas echan a andar detrás del jugador.
func order_follow(who: Array[AnimalCompanion] = []) -> int:
	var count := 0
	for pet in _to(who):
		if pet.is_down():
			continue
		if pet.mode != AnimalCompanion.Mode.FOLLOW or pet.is_going() or pet.is_guarding():
			count += 1
		pet.order_follow()
	return count


func order_wait(who: Array[AnimalCompanion] = []) -> int:
	var count := 0
	for pet in _to(who):
		if not pet.is_down():
			pet.order_wait()
			count += 1
	return count


## A [spots] (uno por mascota, mundo).
func order_goto(spots: Array[Vector3], who: Array[AnimalCompanion] = []) -> int:
	var count := 0
	var list := _to(who)
	for k in list.size():
		if list[k].is_down() or k >= spots.size():
			continue
		list[k].order_goto(spots[k])
		count += 1
	return count


## A por [creature]: {"going": las que van, "refused": las que no se atreven}.
func order_attack(creature: Node3D, who: Array[AnimalCompanion] = []) -> Dictionary:
	var going: Array[AnimalCompanion] = []
	var refused: Array[AnimalCompanion] = []
	for pet in _to(who):
		match pet.order_attack(creature):
			AnimalCompanion.Answer.GOES:
				going.append(pet)
			AnimalCompanion.Answer.REFUSES:
				refused.append(pet)
	return {"going": going, "refused": refused}


func order_retreat(who: Array[AnimalCompanion] = []) -> int:
	var count := 0
	for pet in _to(who):
		pet.order_retreat()
		count += 1
	return count
