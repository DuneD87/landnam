extends Node

## Las mascotas (AnimalCompanion, con el perfil de Nuca) sin el planeta: sobre un suelo llano de física y
## con un jugador de pega. Comprueba que sigue al jugador (y con qué clips), que espera y va a un sitio,
## que se niega a atacar a un lobo, que muerde a un ciervo y lo guarda muerto hasta que llega el
## jugador, que trae a los pies del jugador una presa pequeña que mata, que cae malherido sin morir y se
## levanta, y que AnimalCompanions la guarda y la vuelve a sacar donde estaba.
##   godot --headless --path . --audio-driver Dummy res://tests/companions/test_animal_companion.tscn [-- --only=follow,hunt]
##       [--profile=res://data/companions/tuna.tres]  (otra mascota; las comprobaciones de caza son las de Nuca)

const RADIUS := 10000.0
const SPEEDUP := 6.0
const PROFILE := "res://data/companions/nuca.tres"


## El jugador de pega: un cuerpo que anda a [walk] (mundo) y sabe su velocidad real.
class FakePlayer extends CharacterBody3D:
	var walk := Vector3.ZERO
	var hotbar: Node = null
	var planet: Node = null

	func _physics_process(_delta: float) -> void:
		# Un poco hacia abajo: pisa el suelo (AnimalCompanions espera a eso para sacar a la mascota).
		velocity = walk + Vector3.DOWN * 0.5
		move_and_slide()


## Una fauna pequeña quieta: al morir deja su cadáver (FaunaCorpse) y vuelve al «pool», como
## AmbientAnimal.die, sin hábitat ni efectos.
class FakeRabbit extends AmbientSmallGroundAnimal:
	func _physics_process(_delta: float) -> void:
		pass

	func die(_point: Vector3) -> void:
		if not active:
			return
		corpse = FaunaCorpse.spawn(get_parent(), get_node("Model") as Node3D, Vector3.ZERO, Vector3(0.0, -9.8, 0.0),
			PhysicsLayers.WORLD)
		deactivate()


var failures := 0
var _terrain: Node3D
var _host: Node3D
var _player: FakePlayer
var _keeper: AnimalCompanions


func _ready() -> void:
	_run.call_deferred()


func _want(section: String) -> bool:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			return section in arg.trim_prefix("--only=").split(",")
	return true


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL: " + message)
	else:
		print("PASS: ", message)


func _run() -> void:
	Engine.time_scale = SPEEDUP
	Engine.max_physics_steps_per_frame = 32
	GameManager.current_state = GameManager.State.PLAYING
	_build_world()
	await _wait(1.5)
	check(_keeper.pets().size() == 1, "sale sola junto al jugador al pisar este suelo")
	var pet := _pet()
	if pet == null:
		_finish()
		return
	check(pet.global_position.distance_to(_player.global_position) < 4.0, "aparece cerca del jugador")
	check(pet._anim_player.has_animation(pet.profile.clip_walk) and pet._anim_player.has_animation(pet.profile.clip_run),
		"lleva los clips del perro (%s, %s)" % [pet.profile.clip_walk, pet.profile.clip_run])
	if _want("follow"):
		await _check_follow(pet)
	if _want("wait"):
		await _check_wait(pet)
	if _want("refuse"):
		await _check_refuse(pet)
	if _want("hunt"):
		await _check_hunt(pet)
	if _want("fetch"):
		await _check_fetch(pet)
	if _want("down"):
		await _check_down(pet)
	if _want("save"):
		await _check_save()
	_finish()


func _finish() -> void:
	print("RESULT: %s (%d fallos)" % ["OK" if failures == 0 else "FALLA", failures])
	Engine.time_scale = 1.0
	get_tree().quit(1 if failures > 0 else 0)


func _build_world() -> void:
	_host = Node3D.new()
	_host.name = "Host"
	add_child(_host)
	# El «terreno» solo da el centro del planeta: muy abajo, así que arriba es +Y.
	_terrain = Node3D.new()
	_terrain.name = "Terrain"
	_host.add_child(_terrain)
	_terrain.global_position = Vector3(0.0, -RADIUS, 0.0)
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = PhysicsLayers.WORLD
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(600.0, 1.0, 600.0)
	shape.shape = box
	floor_body.add_child(shape)
	_host.add_child(floor_body)
	floor_body.global_position = Vector3(0.0, -0.5, 0.0)
	_player = FakePlayer.new()
	_player.name = "FakePlayer"
	_player.collision_layer = 0
	_player.collision_mask = PhysicsLayers.WORLD
	var capsule := CollisionShape3D.new()
	capsule.shape = CapsuleShape3D.new()
	capsule.position = Vector3(0.0, 1.0, 0.0)
	_player.add_child(capsule)
	_host.add_child(_player)
	_player.global_position = Vector3(0.0, 0.05, 0.0)
	_keeper = AnimalCompanions.new()
	_keeper.name = "Pets"
	_keeper.entity_id = "test_pets"
	add_child(_keeper)
	_keeper.setup(_host, _terrain, _player, [_profile_path()])


## PROFILE, u otra con --profile=.
func _profile_path() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--profile="):
			return arg.trim_prefix("--profile=")
	return PROFILE


func _pet() -> AnimalCompanion:
	var list := _keeper.pets()
	return list[0] if not list.is_empty() else null


func _wait(seconds: float) -> void:
	var frames := ceili(seconds * Engine.physics_ticks_per_second / Engine.time_scale)
	for i in frames:
		await get_tree().physics_frame


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## Sigue al jugador que se va corriendo y se para cerca de él; anda y galopa por el camino.
func _check_follow(pet: AnimalCompanion) -> void:
	print("SECTION follow")
	pet.order_follow()
	_player.walk = Vector3(4.0, 0.0, 0.0)
	var clips := {}
	for i in 40:
		await _wait(0.1)
		clips[pet._anim] = true
	_player.walk = Vector3.ZERO
	await _wait(3.0)
	var gap := _flat(pet.global_position, _player.global_position)
	check(gap < pet.profile.follow_start + 0.6, "sigue al jugador que corre y se para a su lado (%.1f m)" % gap)
	check(clips.has(pet.profile.clip_run), "corre al galope detrás del jugador (clips: %s)" % [clips.keys()])
	check(pet.global_position.y > -0.2 and pet.global_position.y < 0.6, "va por el suelo (y=%.2f)" % pet.global_position.y)
	await _wait(pet.profile.sit_after + 1.0)
	check(pet._anim == pet.profile.clip_sit, "quieto un rato se sienta (%s)" % pet._anim)


## Espera donde se le dice aunque el jugador se vaya, va a un sitio y vuelve al seguir.
func _check_wait(pet: AnimalCompanion) -> void:
	print("SECTION wait")
	pet.order_wait()
	var at := pet.global_position
	_player.walk = Vector3(0.0, 0.0, 4.0)
	await _wait(3.0)
	_player.walk = Vector3.ZERO
	check(_flat(pet.global_position, at) < 1.5, "esperando no se mueve aunque el jugador se vaya")
	var spot := at + Vector3(-6.0, 0.0, 3.0)
	pet.order_goto(spot)
	await _wait(6.0)
	check(_flat(pet.global_position, spot) < 1.2, "va al sitio que se le manda (%.1f m)" % _flat(pet.global_position, spot))
	check(pet.mode == AnimalCompanion.Mode.WAIT and not pet.is_going(), "y espera allí")
	pet.order_follow()
	await _wait(8.0)
	check(_flat(pet.global_position, _player.global_position) < pet.profile.follow_start + 0.6,
		"a la orden de seguir vuelve con el jugador (%.1f m)" % _flat(pet.global_position, _player.global_position))


func _creature(path: String, at: Vector3) -> NPCController:
	var creature := (load(path) as PackedScene).instantiate() as NPCController
	_host.add_child(creature)
	creature.set_physics_process(false)
	creature.perception.set_physics_process(false)
	creature.global_position = at
	return creature


## A un lobo no va: se niega y sigue con el jugador.
func _check_refuse(pet: AnimalCompanion) -> void:
	print("SECTION refuse")
	var wolf := _creature("res://scenes/animals/Wolf.tscn", _player.global_position + Vector3(8.0, 0.0, 0.0))
	await _wait(0.2)
	var answer := _keeper.order_attack(wolf, [pet])
	check((answer.refused as Array).has(pet) and (answer.going as Array).is_empty(), "no se atreve con un lobo")
	check(_said(pet) == &"combat_dog_growl", "y le gruñe (%s)" % _said(pet))
	await _wait(1.0)
	check(not pet.is_hunting(), "y no va a por él")
	var bear := _creature("res://scenes/animals/Bear.tscn", _player.global_position + Vector3(-8.0, 0.0, 0.0))
	check(pet.order_attack(bear) == AnimalCompanion.Answer.REFUSES, "ni con un oso")
	wolf.queue_free()
	bear.queue_free()
	await _wait(0.2)


## A un ciervo sí: corre hasta él y lo muerde; muerto, se queda guardándolo hasta que llega el jugador.
func _check_hunt(pet: AnimalCompanion) -> void:
	print("SECTION hunt")
	var deer := _creature("res://scenes/animals/Deer.tscn", _player.global_position + Vector3(10.0, 0.0, 4.0))
	# Sin spawner no hay perfil: el cadáver se iría en el acto (en el juego dura corpse_duration).
	deer.corpse_duration = 90.0
	await _wait(0.2)
	var start_health := deer.health_component.health
	check(pet.order_attack(deer) == AnimalCompanion.Answer.GOES, "a un ciervo sí va")
	check(_said(pet) == &"combat_dog_bark", "ladrando (%s)" % _said(pet))
	var bites := 0
	var last := start_health
	for i in 60:
		await _wait(0.1)
		if deer.health_component.health < last:
			bites += 1
			last = deer.health_component.health
	check(bites > 0, "lo alcanza y lo muerde (%d mordiscos, vida %.0f -> %.0f)" % [bites, start_health, last])
	# Que caiga del todo.
	deer.health_component.receive_hit(DamageInfo.create(deer.health_component.health + 1.0, pet,
		deer.global_position, Vector3.FORWARD))
	await _wait(1.5)
	check(pet.is_guarding(), "muerto, se queda guardándolo")
	await _wait(2.0)
	check(_flat(pet.global_position, deer.global_position) < 2.5, "junto al cuerpo")
	_player.global_position = deer.global_position + Vector3(-3.0, 0.05, 0.0)
	_player.reset_physics_interpolation()
	await _wait(0.5)
	check(not pet.is_guarding(), "al llegar el jugador deja de guardarlo")
	deer.queue_free()
	await _wait(0.2)


## Mata una presa pequeña y la trae en la boca a los pies del jugador.
func _check_fetch(pet: AnimalCompanion) -> void:
	print("SECTION fetch")
	var rabbit := FakeRabbit.new()
	rabbit.name = "FakeRabbit"
	var model := SimpleSmallAnimalModel.new()
	model.name = "Model"
	rabbit.add_child(model)
	var shape := CollisionShape3D.new()
	shape.name = "CollisionShape3D"
	var sphere := SphereShape3D.new()
	sphere.radius = 0.12
	shape.shape = sphere
	rabbit.add_child(shape)
	rabbit.collision_layer = 0
	rabbit.collision_mask = 0
	_host.add_child(rabbit)
	rabbit.global_position = _player.global_position + Vector3(-12.0, 0.1, -6.0)
	rabbit.active = true
	rabbit.add_to_group(AmbientAnimal.GROUP)
	check(pet.order_attack(rabbit) == AnimalCompanion.Answer.GOES, "a un conejo va")
	var picked := false
	for i in 120:
		await _wait(0.1)
		if pet.carried() != null:
			picked = true
		if picked and pet.carried() == null:
			break
	var corpse := rabbit.corpse
	check(corpse != null and is_instance_valid(corpse), "lo mata y deja el cadáver")
	check(picked, "lo coge en la boca")
	if corpse != null and is_instance_valid(corpse):
		check(corpse.carried_by == null and _flat(corpse.global_position, _player.global_position) < 2.6,
			"y lo deja a los pies del jugador (%.1f m)" % _flat(corpse.global_position, _player.global_position))
		check(not corpse.freeze, "suelto vuelve a caer (no se queda congelado)")
		corpse.queue_free()
	rabbit.queue_free()
	await _wait(pet.profile.sit_after)


## Sin vida cae malherido (no muere) y se levanta al rato con parte de la vida.
func _check_down(pet: AnimalCompanion) -> void:
	print("SECTION down")
	pet.take_damage(pet.profile.max_health * 3.0)
	check(pet.is_down() and is_instance_valid(pet), "sin vida cae malherido y sigue ahí")
	check(pet.order_attack(null) == AnimalCompanion.Answer.CANNOT, "malherido no acepta órdenes de ataque")
	check(_said(pet) == &"combat_dog_yelp", "cae con un gañido (%s)" % _said(pet))
	await _wait(4.0)
	check(_said(pet) == &"combat_dog_whine", "y en el suelo gime (%s)" % _said(pet))
	# Más lo que tarda en levantarse (clip_rise, ~2 s).
	await _wait(pet.profile.down_time - 1.0)
	check(not pet.is_down(), "se levanta pasado el rato")
	check(pet.health > 0.0 and pet.health <= pet.profile.max_health * pet.profile.rise_health + 5.0,
		"con parte de la vida (%.0f)" % pet.health)


## El evento de lo último que ha dicho (su voz, AnimalCompanion._say), o &"".
func _said(pet: AnimalCompanion) -> StringName:
	var voice: AudioStreamPlayer3D = pet._voice
	return voice.get_meta(&"event_id", &"") if is_instance_valid(voice) else &""


## Se guarda (dónde está, esperando, su vida) y sale donde estaba al cargar.
func _check_save() -> void:
	print("SECTION save")
	var pet := _pet()
	pet.order_wait()
	pet.health = 33.0
	var at := pet.global_position
	var data := _keeper.get_save_data()
	_keeper.restore_save_data(JSON.parse_string(JSON.stringify(data)))
	await _wait(0.3)
	var again := _pet()
	check(again != null and again != pet, "al cargar sale de nuevo")
	if again == null:
		return
	check(_flat(again.global_position, at) < 0.3, "donde estaba")
	check(again.mode == AnimalCompanion.Mode.WAIT and absf(again.health - 33.0) < 1.0, "esperando y con su vida")
	_keeper.restore_save_data({})
	await _wait(0.3)
	check(_pet() != null and _flat(_pet().global_position, _player.global_position) < 4.0,
		"una partida sin mascotas (de antes) la saca junto al jugador")
