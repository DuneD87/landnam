class_name TowerBell
extends Node3D

## La campana de la torre de la iglesia (HouseDesign, forma "bell"): de bronce, cuelga de la viga de la sala de
## arriba, y su soga baja por el centro de la torre, atravesando los forjados, hasta la planta baja. E
## (UseTarget) en la campana o en la soga la tañe: se balancea y da TOLLS toques que se oyen desde lejos
## (el sonido "bell_toll"). Al tañerla, los colonos que viven a menos de CALL_REACH m dejan lo que hacen
## (también los que duermen) y acuden a la iglesia (CompanionChurch.call_to): entran y se sientan en los bancos
## de la nave, de delante atrás, un rato antes de volver a lo suyo; los que no caben esperan delante de la
## puerta. Mientras suena no se vuelve a tañer.
##
## La pone y la quita su House (no se guarda: sale con la casa acabada). Su marco: el del eje de la viga,
## en el marco de la casa (X a lo largo de la viga, Y arriba).

const GROUP := &"tower_bell"
const SOUND := &"bell_toll"
## Los colonos con la base a menos de esto (m) de la campana acuden.
const CALL_REACH := 400.0
## Lo que se balancea (rad), cada cuánto da un toque (s, de un extremo al otro) y cuántos da.
const SWING := 0.6
const TOLL_EVERY := 1.5
const TOLLS := 3
## Lo que tarda en quedarse quieta tras el último toque (s, a 1/e).
const SETTLE := 1.2
## La campana (m): radio de la boca, alto del cuerpo, grueso del yugo; la soga.
const MOUTH := 0.42
const TALL := 0.92
const YOKE := Vector3(0.9, 0.18, 0.22)
const ROPE_RADIUS := 0.022
const BRONZE := Color(0.5, 0.35, 0.19)
const ROPE := Color(0.55, 0.47, 0.33)

## La House de la iglesia.
var house: Node3D
var _swing: Node3D
var _t := 0.0
var _amp := 0.0
var _tolls_left := 0
var _next_toll := 0.0


## La campana de [owner_house], con la soga hasta [rope_drop] m por debajo del eje.
func setup(owner_house: Node3D, rope_drop: float) -> void:
	house = owner_house
	name = "Bell"
	add_to_group(GROUP)
	add_to_group(UseTarget.GROUP)
	_swing = Node3D.new()
	_swing.name = "Swing"
	add_child(_swing)
	var bell := MeshInstance3D.new()
	bell.name = "Body"
	bell.mesh = _bell_mesh()
	_swing.add_child(bell)
	var rope := MeshInstance3D.new()
	rope.name = "Rope"
	rope.mesh = _rope_mesh(rope_drop)
	rope.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(rope)
	set_process(false)


## Si está sonando.
func is_ringing() -> bool:
	return _tolls_left > 0


func use(player: PlayerController) -> bool:
	return ring(player)


## La tañe [player]: se balancea, suena y llama a los colonos. Siempre true (sonando, no hace nada más).
func ring(player: Node3D) -> bool:
	if is_ringing():
		return true
	_tolls_left = TOLLS
	_t = 0.0
	# El primer toque, en el primer extremo del vaivén.
	_next_toll = TOLL_EVERY * 0.5
	set_process(true)
	var count := call_settlers()
	var hotbar: Node = player.get("hotbar") if player != null else null
	if hotbar != null:
		hotbar.notify(tr("BELL_CALLED") % count if count > 0 else tr("BELL_NOBODY"))
	return true


## Llama a los colonos que viven cerca: los más cercanos, a los sitios libres de los bancos (cada uno al
## primero que quede, de delante atrás); los demás, delante de la puerta de la iglesia, en corro
## (SettlementCompanions.goto_spots), cada hueco al que lo tenga más cerca. Cuántos acuden.
func call_settlers() -> int:
	var party := get_tree().get_first_node_in_group(SettlementCompanions.GROUP) as SettlementCompanions
	if party == null or house == null:
		return 0
	var called: Array[Companion] = []
	var skipped: Array[String] = []
	for c in party.get_companions():
		var who := String(c.resident.get("name", ""))
		if c.mode != Companion.Mode.SETTLE:
			skipped.append("%s (no vive en la base)" % who)
			continue
		var home := c.base_position()
		if home.is_finite() and home.distance_to(global_position) <= CALL_REACH:
			called.append(c)
		else:
			skipped.append("%s (su base queda lejos)" % who)
	print("[TowerBell] Tañe: %d colonos llamados; no: %s" % [called.size(), ", ".join(skipped)])
	if called.is_empty():
		return 0
	var design: Dictionary = house.get("design")
	var spot := house.global_transform * HouseDesign.muster_spot(design)
	var up := house.global_basis.y.normalized()
	var count := 0
	# Los bancos: libres, o de alguno de los llamados (que se levanta para ir al que le toque).
	var seats: Array[ChurchSeat] = []
	if house.has_method("church_seats"):
		for seat: ChurchSeat in house.call("church_seats"):
			if not is_instance_valid(seat.occupant) or seat.occupant in called:
				seats.append(seat)
	if not seats.is_empty():
		called.sort_custom(func(a: Companion, b: Companion) -> bool:
			return a.global_position.distance_squared_to(spot) < b.global_position.distance_squared_to(spot))
		# Se sueltan primero los sitios de los llamados: así cualquiera puede ir a cualquiera.
		for c in called:
			c.church.release()
		var seated := 0
		while seated < seats.size() and not called.is_empty():
			var c: Companion = called.pop_front()
			var ok := c.church.call_to(spot, global_position, seats[seated])
			if ok:
				count += 1
			print("[TowerBell] %s → banco %d (%s, a %.0f m)" % [String(c.resident.get("name", "")), seated,
				"acude" if ok else "no puede", c.global_position.distance_to(seats[seated].global_position)])
			seated += 1
		if called.is_empty():
			return count
	for at in SettlementCompanions.goto_spots(spot, up, called.size()):
		var best := 0
		for k in called.size():
			if called[k].global_position.distance_squared_to(at) < called[best].global_position.distance_squared_to(at):
				best = k
		if called[best].church.call_to(at, global_position):
			count += 1
		called.remove_at(best)
	return count


func _process(delta: float) -> void:
	_t += delta
	if _tolls_left > 0:
		_amp = move_toward(_amp, SWING, delta * SWING * 2.0)
		_next_toll -= delta
		if _next_toll <= 0.0:
			_next_toll += TOLL_EVERY
			_tolls_left -= 1
			AudioManager.play_3d(SOUND, global_position + global_basis.y * -TALL * 0.6)
	else:
		_amp *= exp(-delta / SETTLE)
		if _amp < 0.005:
			_amp = 0.0
			set_process(false)
	_swing.rotation.x = _amp * sin(PI * _t / TOLL_EVERY)


# --- La malla ---------------------------------------------------------------------------------------

## El perfil de la campana (radio, alto bajo el eje), de la boca al hombro: la forma de copa de siempre,
## con el labio grueso abajo.
static func _profile() -> PackedVector2Array:
	var top := -0.12
	return PackedVector2Array([
		Vector2(MOUTH * 0.86, top - TALL), Vector2(MOUTH, top - TALL + 0.03), Vector2(MOUTH * 0.97, top - TALL + 0.1),
		Vector2(MOUTH * 0.8, top - TALL * 0.72), Vector2(MOUTH * 0.66, top - TALL * 0.45),
		Vector2(MOUTH * 0.6, top - TALL * 0.18), Vector2(MOUTH * 0.5, top - 0.02), Vector2(0.0, top),
	])


static func _bell_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var profile := _profile()
	var sides := 24
	# Por fuera, de la boca a la corona; por dentro, la boca hueca un poco hacia arriba.
	_lathe(st, profile, sides, false)
	var inner := PackedVector2Array([profile[0]])
	for i in range(1, profile.size()):
		var p := profile[i]
		if p.y < -0.12 - TALL * 0.6:
			inner.append(Vector2(p.x * 0.8, p.y))
	inner.append(Vector2(0.0, -0.12 - TALL * 0.55))
	_lathe(st, inner, sides, true)
	# El badajo: una pera colgando por dentro.
	var clapper := PackedVector2Array([Vector2(0.0, -0.12 - TALL * 0.95), Vector2(0.07, -0.12 - TALL * 0.88),
		Vector2(0.05, -0.12 - TALL * 0.75), Vector2(0.02, -0.12 - TALL * 0.5), Vector2(0.0, -0.12 - TALL * 0.5)])
	_lathe(st, clapper, 10, false)
	st.generate_normals()
	var mesh := st.commit()
	var bronze := StandardMaterial3D.new()
	bronze.albedo_color = BRONZE
	bronze.metallic = 0.85
	bronze.roughness = 0.42
	mesh.surface_set_material(0, bronze)
	# El yugo de madera curtida encima, sobre el eje.
	var wood := SurfaceTool.new()
	wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	_box(wood, Vector3(0.0, -0.04, 0.0), YOKE)
	_box(wood, Vector3(0.0, -0.13, 0.0), Vector3(0.22, 0.1, 0.18))
	wood.generate_normals()
	wood.commit(mesh)
	var material := BlockDatabase.get_material_by_id(HouseDesign.TIMBER)
	if material != null:
		mesh.surface_set_material(1, material.surface_material)
	return mesh


## Gira [profile] (radio, alto) alrededor de Y en [sides] lados; [inward]: las caras hacia el eje.
static func _lathe(st: SurfaceTool, profile: PackedVector2Array, sides: int, inward: bool) -> void:
	for i in profile.size() - 1:
		var a := profile[i]
		var b := profile[i + 1]
		for s in sides:
			var t0 := TAU * s / sides
			var t1 := TAU * (s + 1) / sides
			var p00 := Vector3(cos(t0) * a.x, a.y, sin(t0) * a.x)
			var p01 := Vector3(cos(t1) * a.x, a.y, sin(t1) * a.x)
			var p10 := Vector3(cos(t0) * b.x, b.y, sin(t0) * b.x)
			var p11 := Vector3(cos(t1) * b.x, b.y, sin(t1) * b.x)
			# El frente de Godot es horario visto desde fuera.
			var quad := [p00, p11, p10, p00, p01, p11] if not inward else [p00, p10, p11, p00, p11, p01]
			for p: Vector3 in quad:
				st.set_uv(Vector2(float(s) / sides, p.y))
				st.add_vertex(p)


static func _box(st: SurfaceTool, center: Vector3, size: Vector3) -> void:
	var h := size * 0.5
	for axis in 3:
		for sign: float in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[axis] = sign
			var u := Vector3.ZERO
			u[(axis + 1) % 3] = 1.0
			var v := n.cross(u)
			var corners: Array[Vector3] = []
			for q: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				corners.append(center + n * h + u * h * q.x + v * h * q.y)
			for idx: int in [0, 2, 1, 0, 3, 2]:
				var p := corners[idx]
				st.set_uv(Vector2(p.dot(u), p.dot(v)))
				st.add_vertex(p)


## La soga: un cordón de [drop] m desde el yugo, por un lado del eje (donde la ataría la rueda).
static func _rope_mesh(drop: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 6
	# Por fuera de la boca, que no la cruce al balancearse.
	var x := MOUTH + 0.06
	for s in sides:
		var t0 := TAU * s / sides
		var t1 := TAU * (s + 1) / sides
		var a0 := Vector3(x + cos(t0) * ROPE_RADIUS, 0.0, sin(t0) * ROPE_RADIUS)
		var a1 := Vector3(x + cos(t1) * ROPE_RADIUS, 0.0, sin(t1) * ROPE_RADIUS)
		var b0 := a0 + Vector3.DOWN * drop
		var b1 := a1 + Vector3.DOWN * drop
		for p: Vector3 in [a0, b1, a1, a0, b0, b1]:
			st.set_uv(Vector2(float(s) / sides, p.y * 4.0))
			st.add_vertex(p)
	# El nudo de abajo, para agarrarla.
	_box(st, Vector3(x, -drop + 0.06, 0.0), Vector3(0.09, 0.12, 0.09))
	st.generate_normals()
	var mesh := st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = ROPE
	mat.roughness = 1.0
	mesh.surface_set_material(0, mat)
	return mesh
