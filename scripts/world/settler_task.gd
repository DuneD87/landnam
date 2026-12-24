class_name SettlerTask extends RefCounted

## Un oficio de colono que no es talar ni picar (SettlerWork lleva esos): construir (SettlerBuild),
## hacer guardia (SettlerGuard), cazar (SettlerHunt), pescar (SettlerFish) o cocinar (SettlerCook).
## SettlerWork lo crea al mandar el trabajo y le pasa cada paso: cerca del jugador, step (de verdad,
## andando y golpeando); lejos, away (sin moverse, a su ritmo). Aquí va lo común: andar hasta un
## sitio, los cofres de la base y lo que hay en ellos, y las herramientas del morral. Ver
## docs/villagers.md.

enum Walk {GOING, THERE, GAVE_UP}

var w: SettlerWork
var c: Companion
## Hacia dónde anda tras walk() (mundo, unitario).
var heading := Vector3.ZERO


func _init(work: SettlerWork) -> void:
	w = work
	c = work._c


## Al mandarle el trabajo y al dejarlo.
func start() -> void:
	pass


func stop() -> void:
	pass


## Si puede dejarlo ahora por otra tarea de su jornada (SettlerDuties) sin perder nada a medias.
func can_switch() -> bool:
	return true


## Ha dejado de darle pasos (duerme, pelea, charla, se ha alejado el jugador): suelta lo que tenga a la
## vista (la caña lanzada).
func paused() -> void:
	pass


## Un paso cerca del jugador: [hacia dónde, a qué velocidad].
func step(_delta: float) -> Array:
	return still()


## Un paso lejos del jugador (sin moverse), a la hora [hour] de la base.
func away(_delta: float, _hour: float) -> void:
	w.status = SettlerWork.Status.AWAY


## Si le toca trabajar a la hora [hour], y si a esa hora duerme.
func on_duty(hour: float) -> bool:
	return Villager._work_hour(hour)


func sleeps(hour: float) -> bool:
	return Villager._is_night(hour)


## Cómo va, para la charla y el trono (ya traducido).
func describe() -> String:
	return ""


## Lo que guarda además del trabajo y la zona, y cómo lo recupera.
func save_data() -> Dictionary:
	return {}


func restore(_data: Dictionary) -> void:
	pass


func still() -> Array:
	return [Vector3.ZERO, 0.0]


# --- Dónde ----------------------------------------------------------------------------------------

## El centro de su zona (mundo): la marcada o su base.
func center() -> Vector3:
	return c._terrain.global_transform * (w.zone if w.zone.is_finite() else c.base)


## Lo que le falta en el plano hasta [dest] (m).
func flat_to(dest: Vector3) -> float:
	return (dest - c.global_position).slide(c.up_direction).length()


## Anda hacia [dest] (mundo) hasta quedar a [reach] m en el plano; deja en heading hacia dónde. [key]
## dice a qué va: si en SettlerWork.GIVE_UP s no se acerca, lo da por imposible.
func walk(dest: Vector3, reach: float, delta: float, key: Object) -> Walk:
	# Para un punto de trabajo (obra, campo, orilla...) basta llegar al sitio. Para usar
	# algo hace falta alcanzarlo también desde la última casilla del camino.
	var target: Node3D
	if key is Storage or key is WaterTrough or key is Campfire or key is Workstation or key is NPCController:
		target = key as Node3D
	if flat_to(dest) <= reach and (target == null or GroundPath.accessible(c, c.global_position, dest, c.up_direction, target)):
		w._approach_for = null
		return Walk.THERE
	heading = c.steer(dest, reach * 0.8, delta, false, target, true)
	if not w._approaching(key, c.trips.remaining(dest), delta):
		w._approach_for = null
		if target != null:
			w.skip_access(target)
		else:
			c._path_dest = Vector3.INF
		return Walk.GAVE_UP
	return Walk.GOING


# --- Cofres ---------------------------------------------------------------------------------------

## Los cofres de la base (en campo, los de cerca de la zona: SettlerWork.home) que aceptan el oficio
## [id] (&"": todos, también los barriles de comida), del más cercano a él al más lejano; con [marked_first], antes los marcados con ese
## oficio.
func chests(id: StringName = &"", marked_first := false) -> Array[Storage]:
	var out: Array[Storage] = []
	var home := w.home()
	if not home.is_finite():
		return out
	var reach := w.chest_reach()
	for node in c.get_tree().get_nodes_in_group(Storage.GROUP):
		var chest := node as Storage
		if chest == null or not chest.is_inside_tree() or chest.is_queued_for_deletion() \
				or chest.global_position.distance_to(home) > reach or not w.can_visit(chest):
			continue
		if id == &"" or chest.accepts_job(id):
			out.append(chest)
	var here := c.global_position
	out.sort_custom(func(a: Storage, b: Storage) -> bool:
		var da := a.global_position.distance_to(here) + (0.0 if not marked_first or a.jobs.has(id) else 1000.0)
		var db := b.global_position.distance_to(here) + (0.0 if not marked_first or b.jobs.has(id) else 1000.0)
		return da < db)
	return out


## Los barriles de comida de la base (Storage.feeder; en campo, los de cerca de la zona), del más cercano a él.
func feeders() -> Array[Storage]:
	var home := w.home()
	if not home.is_finite():
		return []
	return Storage.feeders(c.get_tree(), home, w.chest_reach(), c.global_position).filter(w.can_visit)


## Dónde dejar [data] que trae a la base: sin cocinero (has_cook), lo que se come va al barril de comida con
## sitio más cercano, porque de los cofres no come nadie; con cocinero, al cofre, que él lo asa y lo
## pone en el barril de comida. null: al cofre como siempre (también en campo y con los barriles de comida llenos).
func food_drop(data: ItemData) -> Storage:
	if w.field or data == null or not _edible(data) or has_cook():
		return null
	return chest_with_room(feeders(), data)


## Si en la base hay un colono cocinero (otro o él mismo).
func has_cook() -> bool:
	var home := w.home()
	if not home.is_finite():
		return false
	for node in c.get_tree().get_nodes_in_group(Companion.GROUP):
		var other := node as Companion
		if other == null or other.dead or other.mode != Companion.Mode.SETTLE or other.work.job != SettlerWork.Job.COOK:
			continue
		var there := other.work.home()
		if there.is_finite() and there.distance_to(home) <= w.chest_reach():
			return true
	return false


static func _edible(data: ItemData) -> bool:
	var edible := data.get_trait(EdibleTrait) as EdibleTrait
	return edible != null and edible.hunger > 0.0


## Cuánto hay de [data] entre [from].
static func stock(from: Array[Storage], data: ItemData) -> int:
	var count := 0
	for chest in from:
		count += chest.inventory.get_item_count(data)
	return count


## El primero de [from] con sitio para [data], o null.
static func chest_with_room(from: Array[Storage], data: ItemData) -> Storage:
	for chest in from:
		if SettlerWork._room(chest.inventory, data):
			return chest
	return null


## Pasa hasta [amount] de [data] de [from] a [to]. Devuelve lo que ha pasado (lo que no cabe se queda).
static func move(from: Inventory, to: Inventory, data: ItemData, amount: int) -> int:
	var taken := from.remove_item(data, mini(amount, from.get_item_count(data)))
	if taken <= 0:
		return 0
	var left := to.add_item(data, taken)
	if left > 0:
		from.add_item(data, left)
	return taken - left


## Lo que lleva de [data] en el morral.
func carried(data: ItemData) -> int:
	return c.pack.get_item_count(data)


## Lo mejor del morral según [score] (de ItemData a puntos; 0 o menos no vale), o null.
func best_in_pack(score: Callable) -> ItemData:
	var best: ItemData
	var best_score := 0.0
	for item in c.pack.get_all_items():
		if item == null:
			continue
		var points := float(score.call(item.data))
		if points > best_score:
			best = item.data
			best_score = points
	return best


## El nombre del colono, para los avisos.
func who() -> String:
	return String(c.resident.get("name", ""))

# --- La orilla ------------------------------------------------------------------------------------

## La orilla (find_shore): anillos cada RING_STEP m con ANGLES tanteos; del agua hacia tierra, pasos de
## SHORE_STEP m (hasta SHORE_STEPS), desde las SHORE_TRIES aguas más cercanas. El agua tiene que cubrir
## WATER_DEPTH m.
const RING_STEP := 3.0
const ANGLES := 16
const SHORE_STEP := 0.75
const SHORE_STEPS := 16
const SHORE_TRIES := 8
const WATER_DEPTH := 0.6


## La orilla de su zona más cercana a él: el agua más cercana (con [fresh], solo la dulce: ríos, lagos y
## charcas, WaterAccess.kind_at) y, de ella hacia el centro de la zona, el primer sitio seco; si por ahí
## no lo hay (una zona marcada encima del río), hacia el otro lado. Los ríos, a su altura, que suele ser
## de muchos metros sobre el mar (_water_radius). Devuelve [dónde ponerse, el agua a la que mira] (marco
## del terreno, a la altura del agua) o [] si no hay (o el terreno aún no está cargado).
func find_shore(fresh := false) -> Array:
	var terrain := c._terrain as VoxelLodTerrain
	if terrain == null or _sea_radius() <= 0.0:
		return []
	var origin := terrain.global_position
	var middle := center()
	var shape := w.area()
	var up := shape.up
	var side := shape.x
	# Por lo que falta en el plano: el río puede quedar muy por debajo del centro de la zona.
	var found: Array[Vector3] = []
	var r := RING_STEP
	while r <= w.zone_radius:
		for k in ANGLES:
			var point := middle + side.rotated(up, TAU * k / ANGLES) * r
			if shape.has(point) and _wet(point) and (not fresh or _fresh(point)):
				found.append(point)
		r += RING_STEP
	found.sort_custom(func(a: Vector3, b: Vector3) -> bool: return flat_to(a) < flat_to(b))
	var to_local := terrain.global_transform.affine_inverse()
	for best: Vector3 in found.slice(0, SHORE_TRIES):
		var inland := (middle - best).slide(up).normalized()
		var level := _water_radius(best)
		for way: Vector3 in [inland, -inland]:
			for i in range(1, SHORE_STEPS + 1):
				var point := best + way * SHORE_STEP * i
				if _wet(point):
					continue
				# Un paso más adentro: los pies, en seco.
				var spot := point + way * SHORE_STEP
				return [to_local * (origin + (spot - origin).normalized() * level),
					to_local * (origin + (best - origin).normalized() * level)]
	return []


## Va a su zona: el terreno (las orillas) y los animales solo están alrededor del jugador, no de él, así
## que con la zona lejos de la cámara (SettlerWork._zone_loaded) no ve en ella lo que busca, y desde la
## base se quedaba parado para siempre. Anda hasta la mitad de su radio del centro: lejos del jugador
## sigue en abstracto y, cerca, la ve al llegar. [hacia dónde, a qué velocidad], o [] si ya está (o
## no avanza).
func toward_zone(delta: float) -> Array:
	var target := center()
	var reach := w.area().inner() * 0.5
	if flat_to(target) <= reach:
		return []
	if walk(target, reach, delta, w) != Walk.GOING:
		return []
	return [heading, SettlerWork.WALK_SPEED]


## Si el mapa del mundo dice que en su zona hay agua (sin el terreno cargado, que lejos del jugador no
## lo está): un río, el mar con WATER_DEPTH m o, con [fresh], un lago en vez del mar. Para seguir lejos
## sin haber visto la orilla. El mapa tiene celdas de ~90 m: vale para la zona, no para la orilla.
func map_water(fresh := false) -> bool:
	var core := _planet()
	var map := _world_map()
	if core == null or map == null or not map.has_water:
		return false
	var origin := c._terrain.global_position
	var shape := w.area()
	var rivers := core.get_river_network()
	# Por una rejilla de 5 × 5 puntos de la zona (en el círculo, los que caen dentro).
	for i in 25:
		var point := shape.at((i % 5) * 0.5 - 1.0, floori(i / 5.0) * 0.5 - 1.0)
		if not shape.has(point):
			continue
		var dir := (point - origin).normalized()
		if not RiverField.nearby_channel_at(rivers, dir, WaterAccess.RIVER_REACH).is_empty():
			return true
		if not fresh:
			if map.depth_at_dir(dir) >= WATER_DEPTH:
				return true
			continue
		var body := map.water_body_at_dir(dir)
		if not body.is_empty() and int(body.type) >= WorldMapData.WaterType.LAKE:
			return true
	return false


## Si en la vertical de [point] hay agua que cubra [depth] m (los vóxeles sin cargar no cuentan).
func _wet(point: Vector3, depth := WATER_DEPTH) -> bool:
	var terrain := c._terrain as VoxelLodTerrain
	var core := _planet()
	if terrain == null or core == null or not core.has_water:
		return false
	var tool := terrain.get_voxel_tool() as VoxelToolLodTerrain
	tool.channel = VoxelBuffer.CHANNEL_SDF
	var origin := terrain.global_position
	var dir := (point - origin).normalized()
	var river := _river_radius(point)
	var level := river if river > 0.0 else _sea_radius()
	if not WaterAccess._has_water(terrain, tool, origin + dir * level) \
			or not WaterAccess._has_water(terrain, tool, origin + dir * (level - depth)):
		return false
	# Una cueva al nivel del mar bajo tierra firme está seca.
	return river > 0.0 or not core.is_sea_blocked(origin + dir * level)


## Si el agua de la vertical de [point] es dulce.
func _fresh(point: Vector3) -> bool:
	if _river_radius(point) > 0.0:
		return true
	var core := _planet()
	if core == null:
		return false
	var origin := c._terrain.global_position
	var sea := _sea_radius()
	return WaterAccess.kind_at(origin + (point - origin).normalized() * sea, c._terrain as VoxelLodTerrain,
		_world_map(), core.get_river_network(), sea) == &"fresh"


## A qué distancia del centro del planeta está el agua en la vertical de [point]: la del río que pase
## por ahí o la del mar (también los lagos).
func _water_radius(point: Vector3) -> float:
	var river := _river_radius(point)
	return river if river > 0.0 else _sea_radius()


## La del río que pasa por la vertical de [point], o 0 si no pasa ninguno por encima del mar.
func _river_radius(point: Vector3) -> float:
	var core := _planet()
	if core == null:
		return 0.0
	# RiverField.surface_at no da el río a quien esté muy por debajo (en una cueva): se pregunta desde
	# arriba, que la altura de [point] es la del centro de la zona, no la del suelo.
	var dir := (point - c._terrain.global_position).normalized()
	return RiverField.surface_at(core.get_river_network(), dir * core.radius * 2.0)


## El radio del mar del planeta, o 0 si no tiene agua.
func _sea_radius() -> float:
	var core := _planet()
	return core.radius - core.water_radius if core != null and core.has_water else 0.0


func _planet() -> Planet:
	var host := _planet_host()
	return host.get("planet") as Planet if host != null else null


## El mapa del mundo, o null si aún no está.
func _world_map() -> WorldMapData:
	var host := _planet_host()
	var holder := host.get("world_map") as PlanetWorldMap if host != null else null
	return holder.map if holder != null and holder.is_ready() else null


func _planet_host() -> Node:
	var host: Variant = c._player.get("planet") if c._player != null and is_instance_valid(c._player) else null
	return host as Node if host is Node else null
