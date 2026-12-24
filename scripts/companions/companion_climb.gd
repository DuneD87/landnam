class_name CompanionClimb
extends CompanionPart

## Trepar detrás del jugador (ClimbRoutes): busca ruta cada ROUTE_SCAN s; llega a su pie a menos de
## ROUTE_FOOT m (si en ROUTE_GIVE_UP s no llega, la deja) y espera allí su turno. Trepa por los puntos de
## la ruta a SPEED m/s, sin colisión, con climb_up o climb_down al ritmo que casa sus manos con
## la pared (ClimbController.UP_CLIP_SPEED), y corona con climb_top (a TOP_SPEED) hasta donde acabó de pie
## el jugador. climb_top acaba de pie en su origen y empieza colgado: su cadera, medida en el esqueleto,
## por TOP_HIPS (instante, cadera en su marco); el cuerpo corona desde donde su cadera casa con la suya
## (HIPS m sobre los pies, trepando) y llega de pie a TOP_SETTLE s.
const ROUTE_SCAN := 0.5
const ROUTE_FOOT := 0.9
const ROUTE_GIVE_UP := 30.0
const SPEED := 0.9
const HIPS := 1.1
const TOP_SPEED := 1.0
const TOP_SETTLE := 3.2
const TOP_HIPS: Array[Vector4] = [Vector4(0.0, 0.10, -0.68, -1.46), Vector4(0.8, -0.11, -0.26, -1.42),
	Vector4(1.6, 0.01, 0.36, -1.30), Vector4(2.4, -0.07, 0.98, -0.79), Vector4(3.2, -0.01, 1.0, -0.04),
	Vector4(4.0, 0.0, 0.99, 0.0)]
const ANIM_UP := &"combat/climb_up"
const ANIM_DOWN := &"combat/climb_down"
const ANIM_TOP := &"combat/climb_top"

## La ruta por la que va a subir (ClimbRoutes) o {}; lo que le queda para llegar a su pie y para volver
## a buscar.
var route := {}
var _route_left := 0.0
var _route_scan := 0.0
## Trepando (sin colisión): por qué punto de la ruta va; coronando, el instante de climb_top, el marco
## del clip al empezar (mundo) y dónde acaba de pie.
var active := false
var _next := 0
var topping := false
var _top_t := 0.0
var _top_t0 := 0.0
var _top_from := Vector3.ZERO
var _top_basis := Basis.IDENTITY
var _top_stand := Vector3.ZERO


## Un paso hacia el pie de la ruta por la que ha trepado el jugador, y allí espera su turno y empieza a
## trepar: [hacia dónde, a qué velocidad], o [] si no hay ruta (sigue al jugador como siempre).
func approach(party: SettlementCompanions, delta: float) -> Array:
	if _c.fight.target != null or _c._swimming:
		return []
	if route.is_empty():
		_route_scan -= delta
		if _route_scan > 0.0:
			return []
		_route_scan = ROUTE_SCAN
		route = party.routes.find_for(_c, _terrain, _player)
		if route.is_empty():
			return []
		_route_left = ROUTE_GIVE_UP
	if not party.routes.has(route):
		route = {}
		return []
	var points: PackedVector3Array = route.points
	var foot := _c.to_world(points[0])
	var to := (foot - _c.global_position).slide(_c.up_direction)
	if to.length() > ROUTE_FOOT:
		_route_left -= delta
		if _route_left <= 0.0:
			# No llega a su pie: la deja un rato.
			route = {}
			_route_scan = ROUTE_GIVE_UP
			return []
		var heading := _c.steer(foot, ROUTE_FOOT * 0.7, delta)
		return [heading if heading != Vector3.ZERO else _c._tangent(to), Companion.approach_speed(to.length())]
	# Al pie: de cara a la pared, espera a que el jugador corone y a que suba el de delante.
	_c._face(-(_terrain.global_transform.basis * (route.normals as PackedVector3Array)[0]), delta)
	var now := party.routes.clock
	if route.done and now >= float(route.next):
		route.next = now + ClimbRoutes.GAP
		_start()
	return STILL


## Se agarra: sin colisión ni nada en las manos, sube por la ruta.
func _start() -> void:
	active = true
	topping = false
	_next = 0
	_c.shape.disabled = true
	_c.velocity = Vector3.ZERO
	_c.fight.stand_down()
	_c.chatting = false
	_c.hands.put_down()
	_c.fight.cut_swing()
	_c.wounds.flinch_left = 0.0
	_c.anim = &""


## Un paso trepando: hacia el siguiente punto de la ruta y, al acabarlos, a coronar.
func step(up: Vector3, delta: float) -> void:
	if not route.has("points"):
		end(false)
		return
	if topping:
		_top_step(delta)
		return
	var points: PackedVector3Array = route.points
	var normals: PackedVector3Array = route.normals
	if _next >= points.size():
		_begin_top(up)
		return
	var target := _c.to_world(points[_next])
	var to := target - _c.global_position
	var stride := SPEED * delta
	if to.length() <= stride:
		_c.global_position = target
		_next += 1
	else:
		_c.global_position += to.normalized() * stride
	var normal := _terrain.global_transform.basis * normals[mini(_next, normals.size() - 1)]
	var facing := _c._tangent(-normal)
	if facing != Vector3.ZERO:
		_c._forward = facing
	_c._pose(up)
	var down := to.dot(up) < -0.3 * to.length()
	_c.play(ANIM_DOWN if down else ANIM_UP, 0.25)
	_c.anim_player.speed_scale = SPEED / (ClimbController.DOWN_CLIP_SPEED if down else ClimbController.UP_CLIP_SPEED)


## Empieza a coronar: el clip desde el instante en que su cadera queda tan por debajo del borde como la
## suya (una pared baja empieza más tarde), con su marco corrido para que las caderas casen.
func _begin_top(up: Vector3) -> void:
	var stand: Vector3 = _c.to_world(route.stand as Vector3)
	var f := _c._tangent(_terrain.global_transform.basis * (route.facing as Vector3))
	if f == Vector3.ZERO:
		f = _c._forward
	var stand_up_dir := _c.up_at(stand)
	_top_basis = Basis(stand_up_dir.cross(f).normalized(), stand_up_dir, f)
	_top_stand = stand
	var rise := (stand - _c.global_position).dot(up)
	# La cadera del clip a la altura (en su marco) a la que está la suya: HIPS sobre los pies.
	var want := HIPS - rise
	_top_t0 = 0.0
	for i in range(TOP_HIPS.size() - 1):
		var a := TOP_HIPS[i]
		var b := TOP_HIPS[i + 1]
		if want <= a.z:
			break
		if want <= b.z:
			_top_t0 = lerpf(a.x, b.x, (want - a.z) / maxf(b.z - a.z, 0.001))
			break
		_top_t0 = b.x
	_top_t0 = minf(_top_t0, TOP_SETTLE * 0.75)
	_top_t = _top_t0
	_top_from = _c.global_position + up * HIPS - _top_basis * _top_hips(_top_t0)
	topping = true
	_c._forward = f
	# El cuerpo salta al marco del clip (la cadera se queda donde estaba): sin interpolar ese salto.
	_c.global_position = _top_from
	_c.global_basis = _top_basis
	_c.reset_physics_interpolation()
	_c.play(ANIM_TOP, 0.2, true)
	_c.anim_player.seek(_top_t0, true)
	_c.anim_player.speed_scale = TOP_SPEED


## Coronando: su marco va de donde empezó a donde acaba de pie, y al acabar el clip queda allí.
func _top_step(delta: float) -> void:
	_top_t += delta * TOP_SPEED
	var k := smoothstep(_top_t0, _top_t0 + (TOP_SETTLE - _top_t0) * 0.8, _top_t)
	_c.global_position = _top_from.lerp(_top_stand, k)
	_c.global_basis = _top_basis
	_c._forward = _top_basis.z
	if _top_t >= TOP_SETTLE:
		end(true)


## La cadera de climb_top en su marco en el instante [t] (TOP_HIPS).
func _top_hips(t: float) -> Vector3:
	for i in range(TOP_HIPS.size() - 1):
		var a := TOP_HIPS[i]
		var b := TOP_HIPS[i + 1]
		if t <= b.x:
			var k := clampf((t - a.x) / maxf(b.x - a.x, 0.001), 0.0, 1.0)
			return Vector3(a.y, a.z, a.w).lerp(Vector3(b.y, b.z, b.w), k)
	var last := TOP_HIPS[TOP_HIPS.size() - 1]
	return Vector3(last.y, last.z, last.w)


## Deja de trepar: de pie donde acabó el jugador ([arrived]) o, si no (malherido, muerto), donde esté,
## y vuelve a chocar (cae si está en el aire).
func end(arrived: bool) -> void:
	if not active:
		route = {}
		return
	active = false
	topping = false
	_c.shape.disabled = _c.life.is_asleep() or _c.seating.seated
	if arrived:
		_c.global_position = _top_stand + _c.up_at(_top_stand) * 0.05
	_c.velocity = Vector3.ZERO
	route = {}
	_route_scan = ROUTE_SCAN
	_c._path_dest = Vector3.INF
	_c._stuck = 0.0
	_c._ground = true
	_c.anim = &""
	_c.play(Villager.ANIM_IDLE, 0.3)


## Olvida la ruta a la que iba (salvo que ya trepe: eso lo acaba).
func forget() -> void:
	if not active:
		route = {}
