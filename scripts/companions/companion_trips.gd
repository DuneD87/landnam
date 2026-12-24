class_name CompanionTrips
extends CompanionPart

## Los viajes de trabajo que cruzan una muralla: los pasos (portones y postigos) se calculan una vez por
## destino (WallRoute). Así el buscador local (GroundPath) solo tiene que llegar al siguiente, aunque el
## destino quede a más de 35 m.

const WallRoute := preload("res://scripts/world/wall_route.gd")
## Para entrar centrado en el postigo de un metro.
const WALL_WAYPOINT := 0.22

## El viaje completo se conserva aunque GroundPath tenga que rodear algo entre dos puntos (marco del
## terreno), y por cuál va.
var route := PackedVector3Array()
var next := 0
## Ya ha probado otro paso porque le cerraron el que llevaba.
var retried := false
var _dest := Vector3.INF


## Ya no va de viaje.
func forget() -> void:
	_dest = Vector3.INF
	route.clear()


## El siguiente paso de muralla (mundo) yendo a [dest] a por [target], o INF si ya solo queda ir a [dest].
func next_gate(dest: Vector3, moving: bool, target: Node3D, work_trip: bool) -> Vector3:
	var local := _terrain.to_local(dest)
	if not _dest.is_finite() or _dest.distance_to(local) > _c._steer_slack(dest, moving) \
			or _c._path_target != _c._steer_key(target, work_trip) or not _c._path_dest.is_finite():
		_dest = local
		retried = false
		next = 0
		route.clear()
		if _c.get_tree().has_group(Wall.GROUP):
			route = _find(local)
	elif _c._path_failed and not retried and next < route.size():
		_try_another(local)
	while next < route.size():
		var gate := _terrain.to_global(route[next])
		if _c.flat_to(gate) > WALL_WAYPOINT:
			return gate
		next += 1
		_c._path_dest = Vector3.INF
	return Vector3.INF


func _find(local: Vector3) -> PackedVector3Array:
	return WallRoute.new().find(_terrain, _terrain.to_local(_c.global_position), local)


## Si cerraron el paso durante el viaje, prueba otro una sola vez. No reiniciar el plazo en cada búsqueda
## local si sigue atrapado en el mismo sitio.
func _try_another(local: Vector3) -> void:
	retried = true
	var alternate := _find(local)
	if alternate.is_empty() or alternate == route.slice(next):
		return
	route = alternate
	next = 0
	_c._path_dest = Vector3.INF
	_c.work._approach_for = null


## Lo que le queda hasta [dest] (m): por el camino, si va por uno; si no, en línea recta.
func remaining(dest: Vector3) -> float:
	var up := _c.up_direction
	var total := 0.0
	var last := _c.global_position
	for point in _c._path.slice(_c._path_index) + route.slice(next):
		var at := _c.to_world(point)
		total += (at - last).slide(up).length()
		last = at
	return total + (dest - last).slide(up).length()
