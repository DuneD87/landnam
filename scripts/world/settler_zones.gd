class_name SettlerZones extends RefCounted

## Las zonas de trabajo de la base como objetos (se marcan desde el trono, ThroneView): un oficio
## (SettlerWork.Job, y su turno si es la guardia), un rectángulo (WorkArea), un nombre y un cupo, cuántos
## la tienen en su jornada (SettlerDuties); en el mundo se ven sus mojones (ZoneMarkers). No
## hace falta mandar a nadie: cada TICK s, los colonos sin nada en su jornada cuya base está a menos de
## REACH m la van llenando hasta el cupo, el más cercano antes; si sobra alguno (se ha bajado el cupo), el
## más lejano la quita de su jornada. Quien recibe otra orden en el trono que no la añade sale de ella,
## y otro sin jornada ocupa su sitio. Quitar una zona la quita de la jornada de los suyos. Una zona de limpiar se quita sola cuando la dejan limpia. Las guarda
## SettlementCompanions con la partida. Ver docs/villagers.md (El trono).

const TICK := 3.0
const REACH := 200.0
const MAX_ZONES := 24
const MAX_QUOTA := 20

## Las zonas: {"id", "job" (SettlerWork.Job), "shift", "at" (marco del terreno), "radius", "quota",
## "half" (la mitad de cada lado, m; en cero, un círculo de "radius", como las de partidas viejas),
## "axis" (el eje de los lados largos, marco del terreno) y "name" (el que le pone el jugador; vacío, el
## del oficio)}. En un rectángulo, "radius" es el del círculo que lo contiene. Ver WorkArea.
var list: Array[Dictionary] = []
var _next := 1
var _tick := 0.0


## Una zona nueva de [job] ([shift]: el turno del guardia) en [at] (marco del terreno), un rectángulo
## con la mitad de cada lado [half] y su eje largo [axis] (marco del terreno) o, con [half] en cero, un
## círculo de [radius] m; con [quota] puestos. La zona, o {} si ya hay MAX_ZONES.
func add(job: SettlerWork.Job, shift: int, at: Vector3, radius: float, quota: int, half := Vector2.ZERO,
		axis := Vector3.ZERO) -> Dictionary:
	if list.size() >= MAX_ZONES:
		return {}
	var zone := {"id": _next, "job": int(job), "shift": shift, "at": at,
		"radius": half.length() if half != Vector2.ZERO else radius, "quota": clampi(quota, 1, MAX_QUOTA),
		"half": half, "axis": axis, "name": ""}
	_next += 1
	list.append(zone)
	_tick = 0.0
	return zone


func find(id: int) -> Dictionary:
	for zone in list:
		if int(zone.id) == id:
			return zone
	return {}


## Quita la zona [id]: los que trabajaban en ella lo dejan (de [settlers]).
func remove(id: int, settlers: Array[Companion]) -> void:
	for c in members(id, settlers):
		c.work.duties.remove_zone(id)
	for i in list.size():
		if int(list[i].id) == id:
			list.remove_at(i)
			return


## Le pone [name] a la zona [id] (vacío: vuelve a llamarse como su oficio).
func rename(id: int, name: String) -> void:
	var zone := find(id)
	if not zone.is_empty():
		zone.name = name.strip_edges().left(40)


## El nombre de [zone] para enseñar (traducido con [node]): el suyo o el de su oficio.
static func title(zone: Dictionary, node: Node) -> String:
	var own := String(zone.get("name", ""))
	return own if not own.is_empty() else node.tr(SettlerOrders.name_of(int(zone.job) as SettlerWork.Job, int(zone.shift)))


func set_quota(id: int, quota: int) -> void:
	var zone := find(id)
	if not zone.is_empty():
		zone.quota = clampi(quota, 1, MAX_QUOTA)
		_tick = 0.0


## Los de [settlers] que trabajan en la zona [id].
func members(id: int, settlers: Array[Companion]) -> Array[Companion]:
	var out: Array[Companion] = []
	var zone := find(id)
	for c in settlers:
		if is_instance_valid(c) and not c.dead and not zone.is_empty() and c.work.duties.has_zone(id):
			out.append(c)
	return out


## Añade la zona [id] a la jornada de [c] (con [only], la jornada es solo ella).
func join(id: int, c: Companion, only := false) -> void:
	var zone := find(id)
	if zone.is_empty():
		return
	var duty := SettlerDuties.of_zone(zone)
	if only:
		c.work.duties.set_only(duty)
	else:
		c.work.duties.add(duty)


## Cada TICK s: llena o vacía cada zona hasta su cupo con los colonos de [settlers].
func tick(delta: float, settlers: Array[Companion]) -> void:
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = TICK
	var live: Array[Companion] = []
	for c in settlers:
		if is_instance_valid(c) and not c.dead and c.mode == Companion.Mode.SETTLE:
			live.append(c)
	# Las tareas de zonas que ya no existen se quitan de las jornadas.
	for c in live:
		for duty in c.work.duties.list.duplicate():
			if int(duty.zone_id) >= 0 and find(int(duty.zone_id)).is_empty():
				c.work.duties.remove_zone(int(duty.zone_id))
	for zone in list.duplicate():
		var id := int(zone.id)
		var inside := members(id, live)
		var center: Vector3 = zone.at
		# Limpia del todo: se quita.
		var on := inside.filter(func(c: Companion) -> bool: return c.work.zone_id == id)
		if int(zone.job) == SettlerWork.Job.CLEAR and not on.is_empty():
			var done := true
			for c in on:
				done = done and c.work.status == SettlerWork.Status.DONE
			if done:
				remove(id, live)
				continue
		inside.sort_custom(func(a: Companion, b: Companion) -> bool:
			return a.base.distance_to(center) < b.base.distance_to(center))
		while inside.size() > int(zone.quota):
			var out: Companion = inside.pop_back()
			out.work.duties.remove_zone(id)
		var want := int(zone.quota) - inside.size()
		if want <= 0:
			continue
		var idle: Array[Companion] = []
		for c in live:
			if c.work.duties.list.is_empty() and not c.work.active() and c.base.is_finite() \
					and c.base.distance_to(center) <= REACH:
				idle.append(c)
		idle.sort_custom(func(a: Companion, b: Companion) -> bool:
			return a.base.distance_to(center) < b.base.distance_to(center))
		for i in mini(want, idle.size()):
			join(id, idle[i])


func save_data() -> Array:
	var out: Array = []
	for zone in list:
		var at: Vector3 = zone.at
		var entry := {"id": zone.id, "job": zone.job, "shift": zone.shift, "at": [at.x, at.y, at.z],
			"radius": zone.radius, "quota": zone.quota}
		var half: Vector2 = zone.get("half", Vector2.ZERO)
		if half != Vector2.ZERO:
			var axis: Vector3 = zone.get("axis", Vector3.ZERO)
			entry.half = [half.x, half.y]
			entry.axis = [axis.x, axis.y, axis.z]
		if not String(zone.get("name", "")).is_empty():
			entry.name = zone.name
		out.append(entry)
	return out


func restore(data: Array) -> void:
	list.clear()
	_next = 1
	for raw in data:
		if not raw is Dictionary:
			continue
		var entry: Dictionary = raw
		var at: Array = entry.get("at", [])
		if at.size() != 3:
			continue
		var id := int(entry.get("id", 0))
		var half: Array = entry.get("half", [])
		var axis: Array = entry.get("axis", [])
		list.append({"id": id, "job": int(entry.get("job", 0)), "shift": int(entry.get("shift", 0)),
			"at": Vector3(at[0], at[1], at[2]), "radius": float(entry.get("radius", SettlerWork.WORK_RADIUS)),
			"quota": clampi(int(entry.get("quota", 1)), 1, MAX_QUOTA),
			"half": Vector2(half[0], half[1]) if half.size() == 2 else Vector2.ZERO,
			"axis": Vector3(axis[0], axis[1], axis[2]) if axis.size() == 3 else Vector3.ZERO,
			"name": String(entry.get("name", ""))})
		_next = maxi(_next, id + 1)
