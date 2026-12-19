extends MeshInstance3D

## Charcos permanentes en rellanos de la ladera. La malla y la prueba de
## contacto usan el mismo contorno, en el plano horizontal de cada charco.
const Field = preload("res://scripts/planet/volcano/lava_field.gd")
const SURFACE = preload("res://shaders/volcano/lava_puddle.gdshader")
const SIDES := 28
const LIMIT := 240
const CORE := 0.32
const CELL := 24.0

class Puddle:
	var frame: Transform3D
	var shore: PackedVector2Array
	var radius: float
	var heights := PackedFloat32Array()

	func contains(p: Vector3) -> bool:
		var local := (p - frame.origin) * frame.basis
		if local.y > 0.06 or local.y < -2.0:
			return false
		var point := Vector2(local.x, local.z)
		# Coordenadas baricéntricas sobre el mismo abanico que se dibuja.
		for i in SIDES:
			var j := (i + 1) % SIDES
			var det := shore[i].cross(shore[j])
			var a := point.cross(shore[j]) / det
			var b := shore[i].cross(point) / det
			if a < -0.00001 or b < -0.00001:
				continue
			if a + b > 1.0:
				return false
			# La parte central es plana. En la pendiente, cada triángulo
			# interpola entre el núcleo y las dos cotas de la orilla.
			var outer := maxf(0.0, (a + b - CORE) / (1.0 - CORE))
			var first := minf(a, outer)
			var level := first * heights[i] + (outer - first) * heights[j]
			return local.y <= level + 0.06 and local.y > level - 1.35
		return false


var pools: Array[Puddle] = []
var _cells := {}


func _cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.z / CELL))


func contains(p: Vector3) -> bool:
	var key := _cell(p)
	if not _cells.has(key):
		return false
	for pool: Puddle in _cells[key]:
		if pool.contains(p):
			return true
	return false


func _register(pool: Puddle) -> void:
	pools.append(pool)
	var key := _cell(pool.frame.origin)
	for x in range(-1, 2):
		for z in range(-1, 2):
			var k := key + Vector2i(x, z)
			if not _cells.has(k):
				_cells[k] = []
			_cells[k].append(pool)


func _clear(p: Vector3, r: float) -> bool:
	for pool: Puddle in _cells.get(_cell(p), []):
		var gap := pool.radius + r + 4.0
		if pool.frame.origin.distance_squared_to(p) < gap * gap:
			return false
	return true


func build(generator: VoxelGeneratorGraph, volcano: Transform3D, focus: Vector4, rim: float) -> void:
	if generator == null:
		return
	var radius := Vector3(focus.x, focus.y, focus.z).length()
	var probe := SettlementField.GroundProbe.new(generator, radius, radius + rim * 1.5)
	var inverse := volcano.affine_inverse()
	var size := focus.w * PlanetRelief.CONE_FRACTION
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(focus)
	var buf := VoxelBuffer.new()
	buf.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
	buf.create(1, 1, 1)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 2200:
		if pools.size() >= LIMIT:
			break
		# Mayor densidad cerca de la boca, fuera del lago y sus desagües.
		var u := rng.randf_range(0.148, 0.405)
		var heading := Vector2.from_angle(rng.randf() * TAU)
		var point := heading * (size * u)
		var arm := floori(fposmod(point.angle(), TAU) / Field.SECTOR) % Field.ARMS
		var c := Field.channel(focus, arm, u)
		if absf(point.x * c.y - point.y * c.x) < c.z + 15.0:
			continue
		var axis := volcano.basis * Vector3(point.x, sqrt(radius * radius - point.length_squared()), point.y) / radius
		var h := RiverLevels._surface(generator, buf, axis, radius, rim * (1.0 - u)).x
		if not is_finite(h) or h < rim * 0.32:
			continue
		var center := axis * (radius + h)
		var r := rng.randf_range(2.3, 6.4)
		if not _clear(inverse * center, r):
			continue
		var basis := Field.frame(axis) * Basis(Vector3.UP, rng.randf() * TAU)
		var shore := _outline(rng, r)
		if not _shelf(generator, buf, center, basis, shore):
			if r < 3.6:
				continue
			r *= 0.68
			for j in shore.size():
				shore[j] *= 0.68
			if not _shelf(generator, buf, center, basis, shore):
				continue
		var pool := Puddle.new()
		pool.frame = inverse * Transform3D(basis, center + axis * 0.18)
		pool.shore = shore
		pool.radius = r
		for p in shore:
			# Muestreo trilineal del terreno para no levantar paredes en el
			# lado bajo. Por el lado alto la roca puede invadir el charco.
			var gap := probe._sdf(center + basis.x * p.x + basis.z * p.y)
			pool.heights.append(-clampf(gap + 0.07, 0.0, 1.35))
		_register(pool)
		_append_mesh(st, pool, rng, (pools.size() - 1) * (1 + SIDES * 3))
	if pools.is_empty():
		return
	mesh = st.commit()
	var material := ShaderMaterial.new()
	material.shader = SURFACE
	material_override = material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Descartar paredes y salientes. La roca puede asomar por la orilla alta,
## pero la baja debe estar lo bastante cerca para sostener el labio.
static func _shelf(generator: VoxelGeneratorGraph, buf: VoxelBuffer, center: Vector3,
		basis: Basis, shore: PackedVector2Array) -> bool:
	for i in range(0, SIDES, 2):
		var point := center + basis.x * shore[i].x + basis.z * shore[i].y
		var cell := Vector3i(point.round())
		generator.generate_block(buf, cell, 0)
		var gap := buf.get_voxel_f(0, 0, 0, VoxelBuffer.CHANNEL_SDF) - (Vector3(cell) - point).dot(basis.y)
		if gap > 1.00 or gap < -2.60:
			return false
	return true


static func _outline(rng: RandomNumberGenerator, r: float) -> PackedVector2Array:
	var shore := PackedVector2Array()
	var width := rng.randf_range(0.53, 0.96)
	var phase := rng.randf() * TAU
	for i in SIDES:
		var a := TAU * i / SIDES
		var reach := 1.0 + 0.17 * sin(3.0 * a + phase) + 0.13 * cos(5.0 * a - phase)
		reach += 0.065 * sin(8.0 * a + phase) + rng.randf_range(-0.05, 0.05)
		shore.append(Vector2(cos(a), sin(a) * width) * r * reach)
	return shore


## Núcleo plano y borde delgado de lava solidificada que se entierra en
## la ladera. La temperatura y el oleaje se atenúan en la orilla.
static func _append_mesh(st: SurfaceTool, pool: Puddle, rng: RandomNumberGenerator, start: int) -> void:
	var phase := rng.randf() * TAU
	st.set_normal(pool.frame.basis.y)
	st.set_uv(Vector2.ZERO)
	st.set_uv2(Vector2(0, phase))
	st.add_vertex(pool.frame.origin)
	for i in SIDES:
		var p := pool.shore[i]
		var height := pool.heights[i]
		var width := rng.randf_range(0.25, 0.58)
		var depth := rng.randf_range(0.40, 0.62)
		for j in 3:
			var q := p
			var h := height
			var fraction := 1.0
			if j == 0:
				fraction = CORE
				q *= CORE
				h = 0.0
			elif j == 2:
				q += p.normalized() * width
				h -= depth
				fraction = 1.2
			st.set_uv(q)
			st.set_uv2(Vector2(fraction, phase))
			st.add_vertex(pool.frame * Vector3(q.x, h, q.y))
	for i in SIDES:
		var a := start + 1 + i * 3
		var b := start + 1 + ((i + 1) % SIDES) * 3
		st.add_index(start)
		st.add_index(a)
		st.add_index(b)
		for j in 2:
			st.add_index(a + j)
			st.add_index(a + j + 1)
			st.add_index(b + j)
			st.add_index(b + j)
			st.add_index(a + j + 1)
			st.add_index(b + j + 1)
