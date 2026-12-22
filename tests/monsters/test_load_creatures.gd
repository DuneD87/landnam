extends Node3D

## godot --headless --path . res://tests/monsters/test_load_creatures.tscn
## Al cargar una partida en juego no queda ninguna criatura de la sesión anterior: el terreno se cambia y
## caerían a través del planeta. Con el GameManager real, monstruos sueltos y un spawner de fauna.

class SaveProbe extends CharacterBody3D:
	var entity_id := "load_creatures_player"
	var save_category := "player"

	func _ready() -> void:
		add_to_group(GameManager.SAVEABLE_GROUP)

	func get_save_data() -> Dictionary:
		return {}

	func restore_save_data(_data: Dictionary) -> void:
		pass


## Hace de planeta en el grupo de guardado y pasa el aviso al PlanetLoader de la prueba.
class PlanetProbe extends Node:
	var entity_id := "load_creatures_planet"
	var save_category := "planet"
	var loader: Node

	func get_save_data() -> Dictionary:
		return {}

	func prepare_restore() -> void:
		loader.prepare_restore()

	func restore_save_data(_data: Dictionary) -> void:
		pass


var checks := 0
var failures := 0
var _slot := "test_load_creatures_%d" % Time.get_ticks_usec()


func check(ok: bool, message: String) -> void:
	checks += 1
	if ok:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)


func _ready() -> void:
	_run.call_deferred()


func _spawn(path: String, host: Node) -> NPCController:
	var creature := (load(path) as PackedScene).instantiate() as NPCController
	host.add_child(creature)
	return creature


func _run() -> void:
	GameManager.current_state = GameManager.State.PLAYING
	var marker := Marker3D.new()
	marker.name = "SpawnPoint"
	add_child(marker)
	var player := SaveProbe.new()
	add_child(player)
	GameManager.register_player(player)

	# El PlanetLoader va fuera del árbol: solo se prueba su limpieza, sin montar el planeta.
	var loader: Node = load("res://scripts/planet/planet_loader.gd").new()
	var terrain := VoxelLodTerrain.new()
	add_child(terrain)
	loader.voxel_terrain = terrain
	var probe := PlanetProbe.new()
	probe.loader = loader
	add_child(probe)
	probe.add_to_group(GameManager.SAVEABLE_GROUP)

	var spawner := AmbientFaunaSpawner.new()
	spawner.profile = (load("res://data/fauna/bear.tres") as GroundFaunaProfile).duplicate()
	spawner.profile.animal_scene = load("res://scenes/animals/Bear.tscn")
	terrain.add_child(spawner)
	spawner.set_physics_process(false)
	var rng := RandomNumberGenerator.new()
	var pooled: Array[AmbientAnimal] = []
	for i in 3:
		var bear := spawner._get_available_animal()
		bear.profile = spawner.profile
		bear.activate(Vector3(i * 6.0, 1, 0), null, rng)
		pooled.append(bear)
	(pooled[1] as NPCController).is_dead = true
	pooled[2].set_dormant(true)
	spawner._dormant.append(pooled[2])

	check(await GameManager.save_game(_slot), "se guarda la partida")

	var goblin := _spawn("res://scenes/monsters/Goblin.tscn", self)
	var ogre := _spawn("res://scenes/monsters/Ogre.tscn", self)
	var beast := _spawn("res://scenes/animals/Bear.tscn", self)
	var kept := (load("res://scenes/animals/Bear.tscn") as PackedScene).instantiate() as NPCController
	kept.persistent = true
	add_child(kept)
	loader.goblin_director = WraithDirector.new()
	loader.goblin_director._group.append(goblin)
	loader.goblin_director._cooldown = 100.0
	loader.mouth_goblins = CaveMouthGoblins.new()
	loader.mouth_goblins._groups.append({"mouth": {}, "goblins": [ogre] as Array[Wraith]})
	var quests := QuestDirector.new()
	quests._beasts["alguien"] = beast
	quests._packs["alguien"] = [beast] as Array[NPCController]
	check(not pooled[0].is_in_group(GameManager.RESET_ON_LOAD_GROUP), "la del pool no se libera: la recoge su spawner")
	check(kept.is_in_group(GameManager.SAVEABLE_GROUP) and not kept.is_in_group(GameManager.RESET_ON_LOAD_GROUP),
		"la persistente se guarda, no se quita")

	check(GameManager.load_game(_slot), "se carga en juego")
	check(not goblin.is_inside_tree() and not ogre.is_inside_tree() and not beast.is_inside_tree(),
		"los monstruos sueltos se quitan en el mismo fotograma")
	check(kept.is_inside_tree(), "la persistente sigue")
	check(pooled.all(func(a: AmbientAnimal) -> bool:
			return not a.in_play() and not a.dormant and not a.visible and not a.can_process()),
		"la fauna del pool (viva, muerta y dormida) queda recogida y parada")
	check(spawner._pool.size() == 3 and spawner._dormant.is_empty(), "el pool conserva sus nodos")
	check(loader.goblin_director._group.is_empty() and loader.goblin_director._cooldown == 0.0 \
		and loader.mouth_goblins._groups.is_empty(), "los directores olvidan a sus grupos")
	quests.reset()
	check(quests._beasts.is_empty() and quests._packs.is_empty(), "los encargos olvidan a sus fieras")

	await get_tree().process_frame
	await get_tree().process_frame
	check(not is_instance_valid(goblin) and not is_instance_valid(ogre) and not is_instance_valid(beast),
		"y se liberan")
	var again := spawner._get_available_animal()
	again.activate(Vector3(0, 1, 0), null, rng)
	check(pooled.has(again) and again.in_play() and again.visible, "el pool vuelve a sacarlas después")

	GameManager.delete_save(_slot)
	GameManager.player = null
	loader.goblin_director.free()
	loader.mouth_goblins.free()
	loader.free()
	quests.free()
	print("LOAD CREATURES: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
