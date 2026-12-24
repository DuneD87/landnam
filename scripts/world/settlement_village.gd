class_name SettlementVillage extends RefCounted

## Un poblado con gente (SettlementVillagers): su plaza con su hoguera y, de cada casa con lechos o
## sitios de trabajo, la puerta, los lechos y los sitios, todo en el marco del terreno (el del plano);
## quién anda por él, dónde está el jugador y si ataca una fiera. Es lo que los aldeanos (Villager)
## consultan: van de un sitio a la puerta por dentro, a la puerta por fuera y a la plaza, por el plano de
## paso del poblado (nav, SettlementNav).
##
## Lleva también lo que el jugador les hace (SettlementRelations.offend): pegar a uno de los suyos (struck) o
## robarles con alguien mirando (robbed, witness). Con el poblado hostil y el jugador cerca, cunde la alarma
## como con una fiera: la guardia va a por él (target) y los demás se esconden.

const Furniture := preload("res://scripts/world/furniture.gd")
const LocalClimate := preload("res://scripts/world/local_climate.gd")

## Lo que se aparta de la puerta (m), por dentro y por fuera, el sitio desde el que se cruza.
const INSIDE := 1.0
const OUTSIDE := 1.6
## Al lecho se llega por los pies (m más allá de su centro).
const BED_FOOT := 1.3
## La plaza que se pisa, respecto a su radio; y el corro de la tarde, en m del centro.
const PLAZA_USE := 0.75
const RINGS: Array[float] = [2.0, 3.6, 4.6]
## Lo que se separan en él (m).
const RING_GAP := 1.0
## Los paseos no llegan a menos de esto del centro (la hoguera).
const PLAZA_HOLE := 2.0
## Los sitios que se prueban hasta dar con uno libre.
const SPOT_TRIES := 12
## Las fieras que asustan cuando atacan (están en pelea, CreatureCombatState, contra el jugador, su
## compañero u otra bestia) a menos de esto (m) más allá de lo más lejano del poblado: una que solo ronda
## no asusta. Y el rato (s) sin ver ninguna atacando que tarda en volver la calma.
const THREATS: Array[StringName] = [&"Wolf", &"Bear", &"PolarBear", &"Boar", &"Lion", &"Lioness", &"Puma",
	&"Lynx", &"Hyena", &"Alligator"]
const DANGER_REACH := 25.0
const CALM_TIME := 15.0
const DANGER_INTERVAL := 1.0
## La hora del sitio se vuelve a mirar cada tanto (s).
const HOUR_INTERVAL := 2.0
## El tiempo (WeatherController.get_local_precipitation: el del jugador, que está cerca) se mira cada
## tanto (s). Con lluvia desde RAIN corren a casa y la hoguera se apaga; con nieve desde SNOW nadie se
## sienta fuera y la hoguera se enciende también de día. Se acaba cuando baja de la mitad.
const WEATHER_INTERVAL := 2.0
const RAIN := 0.3
const SNOW := 0.4
## Por debajo de CHILLY °C hace frío (chilly) hasta que suba CHILLY_MARGIN: los hogares y la hoguera arden
## también de día y la gente se arrima a ellos.
const CHILLY := 0.0
const CHILLY_MARGIN := 2.0
## Pegar a un vecino (a un guardia, más): lo que sube el rencor y baja la confianza; un golpe por vecino cada
## STRIKE_COOLDOWN s cuenta (un combo no es tres delitos).
const HIT_GRUDGE := 15.0
const HIT_GUARD_GRUDGE := 30.0
const HIT_TRUST := 6.0
const STRIKE_COOLDOWN := 1.5
## Robar con testigos: el rencor es THEFT_GRUDGE más THEFT_RATE por unidad de valor (ItemValue), hasta
## THEFT_MAX; la confianza baja la mitad.
const THEFT_GRUDGE := 6.0
const THEFT_RATE := 0.6
const THEFT_MAX := 40.0
## De los que no viven juntos, uno de cada tantos pares son amigos.
const FRIEND_OF := 7
## Quién ve robar: despierto, a menos de esto (m) y sin nada en medio.
const WITNESS_REACH := 12.0
const EYE_HEIGHT := 1.6

var index := -1
## Su nombre (SettlementPopulation.village_name).
var name := ""
var plan: Dictionary
## Por dónde se anda (SettlementManager.nav_of), o null: entonces se va en línea recta.
var nav: SettlementNav
## La confianza del jugador en cada poblado, el trueque y los encargos (los de SettlementManager).
var relations: SettlementRelations
var trade: SettlementTrade
## Los muertos de todos los poblados (SettlementManager.deaths), o null.
var deaths: SettlementDeaths
var quests: SettlementQuests
## El poblado más cercano: {"name", "toward": hacia él (tangente, unitario, marco del terreno),
## "distance": m}; vacío si no hay otro.
var neighbour := {}
## La plaza, en el suelo, y su radio.
var center := Vector3.ZERO
var plaza_radius := 8.0
var terrain: Node3D
var villagers: Array[Villager] = []
## Casa con lechos o sitios de trabajo (índice en el plano) -> {"door": el umbral, "out": hacia fuera
## (unitario), "inside", "outside", "beds": Array[Transform3D] (cabecera hacia -Z), "work": sus sitios
## (SettlementLayout._workplace)}.
var homes := {}
var player: Node3D
var fire: SettlementFire
## Ataca una fiera (THREATS): todo el mundo a casa, menos la guardia y quien tiene herramienta y la tiene
## cerca (Villager._should_fight).
var danger := false
## La fiera de la última vez que se miró (la más cercana a la plaza, para la consola), o null; y su especie.
var threat: NPCController
## Todas las que atacan ahora cerca (THREATS, _threats_near): cada vecino va a por la suya (beast_for).
var threats: Array[NPCController] = []
var threat_kind := &""
## Si el poblado va a por el jugador (SettlementRelations.hostile, con él cerca y vivo).
var hostile := false
## Vecino ("id") -> msec del último golpe del jugador que contó.
var _struck := {}
var _danger_age := INF
## Las marcas de quién pide algo: cada cuánto se miran, y a quién ya ha llamado (id -> periodo).
const MARKS_INTERVAL := 2.0
const CALL_REACH := 10.0
var _marks_age := 0.0
var _called := {}
var _calm := 0.0
## Llueve (RAIN) o nieva (SNOW) en el poblado; si las dos, cuenta la lluvia.
var raining := false
var snowing := false
var chilly := false
## Los asientos (Furniture.seats_of) de los muebles de sus casas y de los bancos de la plaza, en el marco del
## terreno: {"pose" (se mira a -Z), "stand": por dónde se llega, "house" (-1: la plaza), "table": si es a la
## mesa, "who": quién lo tiene, o null}.
var seats: Array[Dictionary] = []
## Los bancos de la plaza que aún buscan suelo: [nodo, pose].
var _benches: Array = []
var _weather_age := INF
## Casa -> WoodenDoor de su puerta, o null (lo da SettlementManager: la casa puede no estar levantada).
var door_of: Callable
## Una hora fija en vez de la del sol (las pruebas). NAN: la del sol.
var hour_override := NAN
var _door_users := {}
var _hour := 12.0
var _hour_age := INF


## [plan]: el del poblado [v]; [prefabs]: SettlementPrefab por id.
func _init(v: int, village_plan: Dictionary, prefabs: Dictionary, terrain_node: Node3D) -> void:
	index = v
	plan = village_plan
	terrain = terrain_node
	center = (plan.center as Vector3) * float(plan.ground)
	var template: SettlementTemplate = SettlementField.template(StringName(plan.template))
	if template != null:
		plaza_radius = template.plaza_radius
	var buildings: Array = plan.buildings
	for b in buildings.size():
		var info: Dictionary = buildings[b]
		var prefab: SettlementPrefab = prefabs.get(info.prefab)
		var work: Array = info.get("work", [])
		if prefab == null or (prefab.beds.is_empty() and work.is_empty()):
			continue
		var pose := Transform3D(info.basis, info.origin)
		var door: Vector3 = info.door
		var out := (pose.basis * Vector3(prefab.door)).normalized()
		var beds: Array[Transform3D] = []
		for bed in prefab.beds:
			beds.append(pose * bed)
		homes[b] = {"door": door, "out": out, "inside": door - out * INSIDE, "outside": door + out * OUTSIDE,
			"beds": beds, "work": work, "hearths": _hearths(prefab, pose)}
		for prop: Dictionary in info.get("props", []):
			_add_seats(StringName(prop.kind), prop.pose, b)


## Los hogares de una construcción de [prefab] en [pose].
static func _hearths(prefab: SettlementPrefab, pose: Transform3D) -> Array[Vector3]:
	var out: Array[Vector3] = []
	if not prefab.design.is_empty() and prefab.kind != &"smithy":
		for i in HouseDesign.hearth_count(prefab.design):
			out.append(pose * HouseDesign.hearth(prefab.design, i))
	return out


func _add_seats(kind: StringName, pose: Transform3D, house: int) -> void:
	for place: Array in Furniture.seats_of(kind):
		var at: Transform3D = pose * (place[0] as Transform3D)
		seats.append({"pose": at, "stand": at * (place[1] as Vector3), "house": house,
			"table": kind == &"long_table", "who": null})


## Pone los bancos de la plaza bajo [host], ocultos hasta que cada uno da con el suelo (_plant_benches).
func add_benches(host: Node3D) -> void:
	for pose in Furniture.plaza_benches(center):
		var node := SettlementDecor.prop({"kind": &"long_bench", "pose": pose},
			host.global_transform.affine_inverse() * frame())
		node.name = "PlazaBench"
		node.visible = false
		node.process_mode = Node.PROCESS_MODE_DISABLED
		host.add_child(node)
		_benches.append([node, pose, false])


func _plant_benches() -> void:
	for bench: Array in _benches:
		var node := bench[0] as Node3D
		if bench[2] or not is_instance_valid(node) or not node.is_inside_tree():
			continue
		var pose: Transform3D = bench[1]
		var up := pose.origin.normalized()
		var query := PhysicsRayQueryParameters3D.create(frame() * (pose.origin + up * 4.0),
			frame() * (pose.origin - up * 6.0), PhysicsLayers.WORLD)
		var hit := node.get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			continue
		pose.origin = frame().affine_inverse() * (hit.position as Vector3)
		node.global_transform = frame() * pose
		node.process_mode = Node.PROCESS_MODE_INHERIT
		node.visible = true
		bench[2] = true
		_add_seats(&"long_bench", pose, -1)


## Se va el poblado: fuera los bancos de la plaza.
func drop_benches() -> void:
	for bench: Array in _benches:
		if is_instance_valid(bench[0]):
			(bench[0] as Node).queue_free()
	_benches.clear()


## Si hace frío para estar lejos de un fuego: arden los hogares también de día (House.village_cold).
func cold() -> bool:
	return chilly or snowing or raining


## El hogar de la casa [b] más cercano a [at], o INF si no tiene.
func hearth_near(b: int, at: Vector3) -> Vector3:
	var best := Vector3.INF
	for h: Vector3 in homes.get(b, {}).get("hearths", []):
		if not best.is_finite() or h.distance_to(at) < best.distance_to(at):
			best = h
	return best


## La lumbre encendida de la casa [b] (House.village_fire), o null si no está levantada o apagada.
func hearth_fire(b: int) -> Node3D:
	var at := hearth_near(b, homes[b].inside)
	if not at.is_finite() or terrain == null:
		return null
	var house := House.containing(terrain.get_tree(), frame() * (at + at.normalized() * 0.5))
	return house.village_fire(frame() * at) if house != null else null


## Un asiento libre de la casa [b] (-1: de la plaza), el más cercano a [at]; con [table], mejor a la mesa.
## {} si no queda.
func free_seat(b: int, at: Vector3, table := false) -> Dictionary:
	var best := {}
	var best_d := INF
	for seat in seats:
		if int(seat.house) != b or is_instance_valid(seat.who):
			continue
		var d := (seat.pose as Transform3D).origin.distance_to(at) if at.is_finite() else 0.0
		if table and not seat.table:
			d += 100.0
		if d < best_d:
			best = seat
			best_d = d
	return best


## Un sitio en el suelo de la casa [b] alrededor de su hogar [at], sin nadie sentado; si no hay, a los pies del
## primer lecho.
func hearth_spot(b: int, at: Vector3, rng: RandomNumberGenerator) -> Vector3:
	var home: Dictionary = homes[b]
	var up := at.normalized()
	var inward := ((home.inside as Vector3) - at).slide(up).normalized()
	for attempt in SPOT_TRIES:
		var spot := at + inward.rotated(up, rng.randf_range(-1.3, 1.3)) * rng.randf_range(1.2, 2.1)
		if nav != null and nav.kind_at(spot) != SettlementNav.Ground.FLOOR:
			continue
		var free := true
		for v in villagers:
			free = free and (not is_instance_valid(v) or v.local_position().distance_to(spot) > 0.8)
		for seat in seats:
			free = free and (int(seat.house) != b or (seat.pose as Transform3D).origin.distance_to(spot) > 0.6)
		if free:
			return spot
	return bed_foot(b, 0) if not (home.beds as Array).is_empty() else home.inside


## Si [a] y [b] (residentes) son amigos: los de la misma casa y, de los demás, uno de cada tantos, siempre
## los mismos.
static func friends(a: Dictionary, b: Dictionary) -> bool:
	if a.get("home", -1) == b.get("home", -2):
		return true
	var ids := [String(a.get("id", "")), String(b.get("id", ""))]
	ids.sort()
	return posmod(hash(ids), FRIEND_OF) == 0


## Un amigo de [who] que ande ahora por el poblado, o null.
func friend_of(who: Villager, rng: RandomNumberGenerator) -> Villager:
	var out: Array[Villager] = []
	for other in villagers:
		if other != who and is_instance_valid(other) and friends(who.resident, other.resident):
			out.append(other)
	return out[rng.randi() % out.size()] if not out.is_empty() else null


func frame() -> Transform3D:
	return terrain.global_transform


## Hora solar del poblado (0..24). Sin sol, mediodía.
func hour(delta := 0.0) -> float:
	if not is_nan(hour_override):
		return hour_override
	_hour_age += delta
	if _hour_age >= HOUR_INTERVAL:
		_hour_age = 0.0
		var h := Seasons.solar_hour(center)
		_hour = 12.0 if is_nan(h) else h
	return _hour


## Lo de cada fotograma (SettlementVillagers): la hoguera según la hora y el tiempo, cada tanto el
## tiempo (si cambia, avisa a todos: Villager.weather_turned) y si ataca una fiera; si empieza, avisa
## a todos (Villager.alarm).
func update(delta: float) -> void:
	var h := hour(delta)
	_marks_age += delta
	if _marks_age >= MARKS_INTERVAL:
		_marks_age = 0.0
		_update_marks()
	_weather_age += delta
	if _weather_age >= WEATHER_INTERVAL:
		_weather_age = 0.0
		_read_weather()
		_plant_benches()
	if fire != null and is_instance_valid(fire):
		fire.set_lit((SettlementFire.lit_at(h) or snowing or chilly) and not raining)
	_danger_age += delta
	if _danger_age < DANGER_INTERVAL:
		return
	_calm += _danger_age
	_danger_age = 0.0
	threats = _threats_near()
	threat = _nearest(threats, center)
	hostile = _hostile_now()
	if threat != null:
		threat_kind = threat.npc_type
	if threat != null or hostile:
		_calm = 0.0
		if not danger:
			danger = true
			for v in villagers:
				if is_instance_valid(v):
					v.alarm()
		else:
			# Quien no peleaba se suma: la guardia, si ya tiene a quién ir (otra fiera, tras acabar con la suya);
			# quien tiene herramienta, si una fiera se le acerca o va a por uno de los suyos.
			for v in villagers:
				if is_instance_valid(v):
					v.rally()
	elif danger and _calm >= CALM_TIME:
		danger = false


## Si el poblado va a por el jugador ahora: hostil con él y el jugador vivo y cerca (lo de las fieras).
func _hostile_now() -> bool:
	if relations == null or not relations.hostile(index):
		return false
	var at := player_local()
	if not at.is_finite():
		return false
	var combat: Variant = player.get("combat")
	if combat != null and combat.has_method(&"is_dead") and combat.is_dead():
		return false
	return at.distance_to(center) < float(plan.get("extent", plaza_radius)) + DANGER_REACH


## A quién va un guardia en [at] (marco del terreno): la fiera que ataca más cercana o, con el poblado
## hostil, el jugador. null si a nadie.
func target(at := center) -> Node3D:
	var beast := _nearest(threats, at)
	if beast != null:
		return beast
	if hostile and _hostile_now():
		return player
	return null


## La fiera que ataca el poblado a la que planta cara un vecino en [at] (marco del terreno): la más cercana
## de las que tiene a menos de [reach] m o, si no, de las que van a por uno de los de aquí (Villager._foe).
## null si ninguna.
func beast_for(at: Vector3, reach: float) -> NPCController:
	var near := _nearest(threats, at, reach)
	if near != null:
		return near
	var hunting: Array[NPCController] = []
	for creature in threats:
		var ai := creature.ai_controller if Villager._alive(creature) else null
		var prey: Villager = ai.target as Villager if ai != null and is_instance_valid(ai.target) else null
		if prey != null and prey.village == self:
			hunting.append(creature)
	return _nearest(hunting, at)


## De [creatures], la viva más cercana a [at] (marco del terreno) a menos de [reach] m, o null.
func _nearest(creatures: Array[NPCController], at: Vector3, reach := INF) -> NPCController:
	var to_local := frame().affine_inverse()
	var best: NPCController
	var best_d := reach
	for creature in creatures:
		if not Villager._alive(creature):
			continue
		var d := (to_local * creature.global_position).distance_to(at)
		if d < best_d:
			best = creature
			best_d = d
	return best


## Ha muerto [who] (Villager._die): no vuelve a salir hasta dentro de SettlementDeaths.RESPAWN_TIME s.
func died(who: Villager) -> void:
	if deaths != null:
		deaths.add(String(who.resident.get("id", "")))


## Si el poblado no quiere saber nada del jugador (SettlementRelations.closed).
func closed() -> bool:
	return relations != null and relations.closed(index)


## El jugador ha pegado a [who]: se lo apunta el poblado (una vez cada STRIKE_COOLDOWN s por vecino), y si
## con eso pasa a hostil, cunde la alarma ya.
func struck(who: Villager) -> void:
	if relations == null:
		return
	var id := String(who.resident.get("id", ""))
	var now := Time.get_ticks_msec()
	if now - int(_struck.get(id, -100000)) < int(STRIKE_COOLDOWN * 1000.0):
		return
	_struck[id] = now
	relations.offend(index, HIT_GUARD_GRUDGE if who.is_guard() else HIT_GRUDGE, HIT_TRUST)
	_say(who, &"STRUCK")
	_danger_age = DANGER_INTERVAL


## El jugador se ha llevado algo que vale [value] (ItemValue) de una casa, en [at] (mundo): si lo ve alguien
## (witness), el poblado se lo apunta y el testigo da la voz. El testigo, o null.
func robbed(value: float, at: Vector3) -> Villager:
	var who := witness(at)
	if who == null or relations == null:
		return null
	var grudge := minf(THEFT_GRUDGE + value * THEFT_RATE, THEFT_MAX)
	relations.offend(index, grudge, grudge * 0.5)
	_say(who, &"THIEF")
	_danger_age = DANGER_INTERVAL
	return who


## Quién ve al jugador en [at] (mundo): el vecino despierto más cercano a menos de WITNESS_REACH m con la
## vista libre (un rayo de cabeza a cabeza contra el mundo y las casas). null si nadie.
func witness(at: Vector3) -> Villager:
	var best: Villager = null
	var best_d := WITNESS_REACH
	for v in villagers:
		if not is_instance_valid(v) or not v.is_inside_tree() or v.act == Villager.Act.SLEEP:
			continue
		var d := v.global_position.distance_to(at)
		if d >= best_d:
			continue
		var up := v.global_basis.y.normalized()
		var query := PhysicsRayQueryParameters3D.create(v.global_position + up * EYE_HEIGHT, at + up * EYE_HEIGHT,
			PhysicsLayers.WORLD)
		if not v.get_world_3d().direct_space_state.intersect_ray(query).is_empty():
			continue
		best = v
		best_d = d
	return best


## [who] dice una frase del montón [pool] (VillagerTalk) en el aviso del jugador.
func _say(who: Villager, pool: StringName) -> void:
	var hotbar: Node = player.get("hotbar") if player != null and is_instance_valid(player) else null
	if hotbar != null:
		var said := VillagerTalk.pick(pool, who._rng)
		hotbar.notify(TranslationServer.translate("VQUEST_SAYS") % [who.resident.get("name", ""), said.text])


## Quién tiene algo que pedir al jugador (un encargo por sortear o sin aceptar: «!») y a quién hay que
## cobrarle uno ya cumplido («?»): lo lleva encima (Villager.set_mark). Quien pide algo, al pasar el jugador
## a menos de CALL_REACH m, lo llama una vez por periodo (Villager.call_player).
func _update_marks() -> void:
	if quests == null:
		return
	var prey := prey_near(SettlementQuests.SCOUT_REACH)
	var at := player_local()
	var inventory := player.get("inventory") as Inventory if player != null and is_instance_valid(player) else null
	for v in villagers:
		if not is_instance_valid(v):
			continue
		var id := String(v.resident.get("id", ""))
		var open := quests.open_of(id)
		var mark := &""
		if not open.is_empty():
			if quests.is_ready(open, inventory) and String(open.kind) != "escort":
				mark = &"ready"
		elif not quests.errand_for(id).is_empty():
			mark = &"ready"
		elif not danger and not closed() and not quests.offer(v.resident, index, name, prey).is_empty():
			mark = &"offer"
		v.set_mark(mark)
		if mark == &"offer" and at.is_finite() and not _called.has(id) \
				and v.local_position().distance_to(at) < CALL_REACH and v.call_player():
			_called[id] = quests.period()
			var said := VillagerTalk.pick(&"CALL", v._rng)
			var hotbar: Node = player.get("hotbar") if player != null and is_instance_valid(player) else null
			if hotbar != null:
				hotbar.notify(TranslationServer.translate("VQUEST_SAYS") % [v.resident.get("name", ""), said.text])
	# Se vuelve a llamar en el periodo siguiente.
	var now := quests.period()
	for id: String in _called.keys():
		if int(_called[id]) != now:
			_called.erase(id)


func _read_weather() -> void:
	var weather := terrain.get_tree().get_first_node_in_group("weather") as WeatherController
	var fall := weather.get_local_precipitation() if weather != null else Vector2.ZERO
	var host: Variant = player.get("planet") if player != null and is_instance_valid(player) else null
	if host != null:
		var degrees := LocalClimate.base(host.get("planet") as Planet, center) + LocalClimate.by_hour(hour()) \
			+ LocalClimate.by_fall(fall)
		chilly = degrees < (CHILLY + CHILLY_MARGIN if chilly else CHILLY)
	var rain := fall.x >= (RAIN * 0.5 if raining else RAIN)
	var snow := not rain and fall.y >= (SNOW * 0.5 if snowing else SNOW)
	if rain == raining and snow == snowing:
		return
	raining = rain
	snowing = snow
	for v in villagers:
		if is_instance_valid(v):
			v.weather_turned()


## Las fieras (THREATS) vivas y despiertas que pelean con alguien (_attacking) a menos de DANGER_REACH m de lo
## más lejano del poblado.
func _threats_near() -> Array[NPCController]:
	var out: Array[NPCController] = []
	var reach := float(plan.get("extent", plaza_radius)) + DANGER_REACH
	var to_local := frame().affine_inverse()
	for node in terrain.get_tree().get_nodes_in_group(AmbientAnimal.GROUP):
		var creature := node as NPCController
		if creature == null or not creature.active or creature.dormant or creature.is_dead \
				or creature.npc_type not in THREATS or not _attacking(creature):
			continue
		if (to_local * creature.global_position).distance_to(center) < reach:
			out.append(creature)
	return out


## Si [creature] está peleando con alguien o comiéndose a alguien (no solo rondando o avisando de lejos).
static func _attacking(creature: NPCController) -> bool:
	if creature.is_feeding():
		return true
	var ai := creature.ai_controller
	if ai == null or ai.target == null or not is_instance_valid(ai.target):
		return false
	return ai.get_node_or_null(NodePath(ai.get_current_state())) is CreatureCombatState


## Las especies de fieras (THREATS) que rondan a menos de [reach] m de la plaza, despiertas o dormidas: lo
## que pueden pedir cazar los encargos (SettlementQuests).
func prey_near(reach: float) -> Array[StringName]:
	var out: Array[StringName] = []
	var to_local := frame().affine_inverse()
	for node in terrain.get_tree().get_nodes_in_group(AmbientAnimal.GROUP):
		var creature := node as NPCController
		if creature == null or not creature.active or creature.is_dead or creature.npc_type not in THREATS \
				or creature.npc_type in out:
			continue
		if (to_local * creature.global_position).distance_to(center) < reach:
			out.append(creature.npc_type)
	return out


## El jugador en el marco del terreno, o un vector no finito si no hay.
func player_local() -> Vector3:
	if player == null or not is_instance_valid(player):
		return Vector3.INF
	return frame().affine_inverse() * player.global_position


## El sitio de trabajo de un puesto (SettlementPopulation: "job").
func workplace(job: Dictionary) -> Dictionary:
	if int(job.building) < 0:
		return (plan.get("wall", {}) as Dictionary).get("posts", [])[job.work]
	return homes.get(job.building, {}).get("work", [])[job.work]


## La ronda de los guardias por dentro de la cerca (SettlementLayout._guard_posts), o vacía.
func patrol() -> PackedVector3Array:
	return (plan.get("wall", {}) as Dictionary).get("patrol", PackedVector3Array())


## Un sitio delante de la casa [b], a un par de pasos de la puerta.
func front_spot(b: int, rng: RandomNumberGenerator) -> Vector3:
	var home: Dictionary = homes[b]
	var out: Vector3 = home.out
	var outside: Vector3 = home.outside
	var side := out.cross(outside.normalized())
	var spot := (outside + out * rng.randf_range(0.6, 1.6) + side * rng.randf_range(-1.5, 1.5)).normalized() \
		* outside.length()
	var free := nav.open_near(spot) if nav != null else spot
	return free if free.is_finite() else spot


## Un sitio al azar de la plaza, a la altura de su centro (el aldeano baja o sube al suelo andando),
## apartado de la hoguera y de los puestos.
func plaza_spot(rng: RandomNumberGenerator) -> Vector3:
	return _free_spot(func() -> Vector3:
		var r := lerpf(PLAZA_HOLE, plaza_radius * PLAZA_USE, sqrt(rng.randf()))
		return _around(rng.randf() * TAU, r))


## Un sitio del corro de la tarde alrededor del centro de la plaza, en el que no haya nadie ni vaya nadie
## ([who] aparte), ni un banco: el corro más cercano a la hoguera (RINGS) en que lo haya. INF si está lleno.
func ring_spot(rng: RandomNumberGenerator, who: Villager = null) -> Vector3:
	var taken: Array[Vector3] = []
	for v in villagers:
		if is_instance_valid(v) and v != who:
			taken.append(v.rest.spot if v.rest.spot.is_finite() else v.local_position())
	for seat in seats:
		if int(seat.house) == -1:
			taken.append((seat.pose as Transform3D).origin)
	for r: float in RINGS:
		var places := int(TAU * r / RING_GAP)
		var first := rng.randi() % places
		for k in places:
			var spot := _around(TAU * float(first + k) / places, r)
			if (nav == null or nav.is_open(spot)) \
					and not taken.any(func(p: Vector3) -> bool: return p.distance_to(spot) < RING_GAP * 0.9):
				return spot
	return Vector3.INF


## El primero de los sitios que da [draw] en el que se puede estar (nav).
func _free_spot(draw: Callable) -> Vector3:
	var spot: Vector3 = draw.call()
	if nav == null:
		return spot
	for attempt in SPOT_TRIES:
		if nav.is_open(spot):
			break
		spot = draw.call()
	return spot


func _around(angle: float, r: float) -> Vector3:
	var up := center.normalized()
	var east := up.cross(Vector3.UP if absf(up.y) < 0.99 else Vector3.RIGHT).normalized()
	var north := east.cross(up)
	return (center + (east * cos(angle) + north * sin(angle)) * r).normalized() * center.length()


## El lecho [bed] de la casa [b]: su pose, o la identidad si ya no está.
func bed(b: int, k: int) -> Transform3D:
	var beds: Array = homes.get(b, {}).get("beds", [])
	return beds[k] if k < beds.size() else Transform3D.IDENTITY


## Por dónde se llega al lecho y de dónde se levanta: a sus pies, en la casa.
func bed_foot(b: int, k: int) -> Vector3:
	var pose := bed(b, k)
	return pose.origin + pose.basis.z * BED_FOOT


## [who] va a cruzar la puerta de la casa [b] desde [from] (m, marco del terreno): la abre si está cerrada.
func open_door(b: int, who: Villager, from: Vector3) -> void:
	var users: Dictionary = _door_users.get_or_add(b, {})
	users[who] = true
	var leaf := _leaf(b)
	if leaf != null and leaf.open_side == 0:
		leaf.toggle(frame() * from)


## [who] ya la ha cruzado: la cierra si nadie más la está cruzando.
func release_door(b: int, who: Villager) -> void:
	var users: Dictionary = _door_users.get(b, {})
	users.erase(who)
	var leaf := _leaf(b)
	if users.is_empty() and leaf != null and leaf.open_side != 0:
		leaf.toggle(frame() * (homes[b].door as Vector3))


func _leaf(b: int) -> WoodenDoor:
	if not door_of.is_valid():
		return null
	var leaf: WoodenDoor = door_of.call(b)
	return leaf if is_instance_valid(leaf) else null


## Alguien con quien charlar: de pie en la plaza, sin pareja, a menos de [reach] m de [who]; mejor un amigo.
func partner_for(who: Villager, reach := 25.0) -> Villager:
	var best: Villager
	var best_distance := reach
	for other in villagers:
		if other == who or not is_instance_valid(other) or not other.free_to_talk():
			continue
		var d := other.local_position().distance_to(who.local_position())
		if d < reach and friends(who.resident, other.resident):
			d *= 0.35
		if d < best_distance:
			best = other
			best_distance = d
	return best
