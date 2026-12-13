@tool
extends RefCounted

## Menaje y alimentos. Se hornean una vez, con escala en metros.
const C := preload("res://scripts/items/prop_carpentry.gd")
const FOOD := &"ingredients"
const CHAR := Color("542616")
const CRUST := Color("ce7833")
const GOLD := Color("efbd6a")


static func _material(kind: StringName) -> StandardMaterial3D:
	if kind != FOOD:
		return C.material(kind)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.albedo_texture = ProcMesh.noise_texture(Color("ab896e"), Color("fff7ec"), 5.0, 904)
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3.ONE * 12.0
	mat.roughness = 0.69
	return mat


static func bucket() -> ArrayMesh:
	var b := ProcMesh.Builder.new()
	var wood := b.st(WeaponMeshes.WOOD)
	var rope := b.st(WeaponMeshes.CORD)
	var hide := b.st(WeaponMeshes.LEATHER)
	C.staves(wood, [Vector2(0.089, 0), Vector2(0.092, 0.025), Vector2(0.109, 0.221)], 14, 0.011)
	for i in range(-3, 4):
		var z := i * 0.023
		var dx := sqrt(0.084 ** 2 - z * z)
		C.beam(wood, Vector3(-dx, 0.012, z), Vector3(dx, 0.012, z), 0.015, 0.0229, C.OAK)
	for y: float in [0.036, 0.182]:
		var radius: float = 0.093 + y * 0.086
		C.loop(hide, Vector3.UP * y, Vector3.RIGHT * radius, Vector3.BACK * radius, 0.007, 28)
		C.loop(hide, Vector3.UP * (y + 0.009), Vector3.RIGHT * radius, Vector3.BACK * radius, 0.007, 28)
		for j in 14:
			var a := TAU * j / 14
			var axis := Vector3(sin(a), 0, cos(a))
			var at := Vector3.UP * (y + 0.0045) + axis * radius
			C.rod(b.st(WeaponMeshes.BRONZE), at, at + axis * 0.008, 0.004, 0.003)
	var path := PackedVector3Array()
	for i in 21:
		var a := PI * i / 20
		path.append(Vector3(cos(a) * 0.115, 0.201 + sin(a) * 0.108, 0))
	C.cord(rope, path, 0.007, Vector3.BACK)
	for s: float in [-1, 1]:
		var pin := Vector3(s * 0.091, 0.202, 0)
		C.rod(b.st(C.TURNED), pin, pin + Vector3.RIGHT * s * 0.036, 0.011, 0.014)
		C.loop(rope, pin + Vector3.RIGHT * s * 0.027, Vector3.UP * 0.014, Vector3.BACK * 0.014, 0.006)
	C.rod(b.st(C.TURNED), Vector3(-0.041, 0.306, 0), Vector3(0.041, 0.306, 0), 0.013, 0.013)
	return b.commit(C.material, true)


static func waterskin() -> ArrayMesh:
	var b := ProcMesh.Builder.new()
	var hide := b.st(WeaponMeshes.LEATHER)
	var rope := b.st(WeaponMeshes.CORD)
	var wood := b.st(C.TURNED)
	# Dos piezas de cuero unidas a lo largo del canto, con una costura vista.
	var profile := [Vector2(0.027, 0.004), Vector2(0.064, 0.013), Vector2(0.088, 0.046),
		Vector2(0.093, 0.095), Vector2(0.076, 0.143), Vector2(0.046, 0.182),
		Vector2(0.025, 0.202), Vector2(0.022, 0.236)]
	var rings := []
	for p: Vector2 in profile:
		var ring := PackedVector3Array()
		for j in 24:
			var a := TAU * j / 24
			ring.append(Vector3(sin(a) * p.x, p.y, cos(a) * p.x * (0.65 if p.y < 0.2 else 1.0)))
		rings.append(ring)
	ProcMesh.loft(hide, rings)
	for side: float in [-1, 1]:
		var seam := PackedVector3Array()
		for p: Vector2 in profile:
			seam.append(Vector3(side * p.x, p.y, 0))
		C.cord(hide, seam, 0.006, Vector3.BACK)
		for i in 6:
			for j in 3:
				var p := seam[i].lerp(seam[i + 1], (j + 0.5) / 3)
				C.rod(rope, p + Vector3(0, -0.003, 0.005), p + Vector3(-side * 0.004, 0.002, 0.013), 0.0016, 0.0016)
		var pin := Vector3(side * 0.07, 0.137, 0)
		C.rod(b.st(WeaponMeshes.BRONZE), pin - Vector3.BACK * 0.024, pin + Vector3.BACK * 0.033, 0.011, 0.008)
	var strap := PackedVector3Array()
	for i in 25:
		var a := PI * i / 24
		strap.append(Vector3(cos(a) * (0.07 + 0.065 * sin(a)), 0.138 + sin(a) * 0.176, -0.013))
	C.cord(hide, strap, 0.008, Vector3.BACK)
	for i in 4:
		C.loop(rope, Vector3.UP * (0.205 + 0.007 * i), Vector3.RIGHT * 0.025, Vector3.BACK * 0.025, 0.004)
	ProcMesh.lathe(wood, [Vector2(0.015, 0.23), Vector2(0.018, 0.25), Vector2(0.023, 0.255),
		Vector2(0.022, 0.265), Vector2(0.016, 0.268)], 12)
	C.cord(rope, [Vector3(0.015, 0.25, 0), Vector3(0.046, 0.246, 0),
		Vector3(0.058, 0.201, 0.008), Vector3(0.04, 0.182, 0.014), Vector3(0.02, 0.21, 0.012)], 0.0027, Vector3.BACK)
	return b.commit(C.material, true)


## Trozo de alimento de sección oval con pequeñas irregularidades, orientable en los tres ejes.
static func _piece(st: SurfaceTool, at: Vector3, size: Vector3, color: Color, rot := Basis.IDENTITY,
		steps := 9, roughness := 0.07) -> void:
	var rings := []
	for i in 6:
		var lat := lerpf(-1.37, 1.37, i / 5.0)
		var ring := PackedVector3Array()
		for j in steps:
			var a := TAU * j / steps
			var r := cos(lat) * (1 + roughness * sin(a * 3 + i * 0.6))
			var p := Vector3(r * sin(a), sin(lat), r * cos(a))
			ring.append(at + rot * (size * p))
		rings.append(ring)
	st.set_color(color)
	ProcMesh.loft(st, rings)


static func meat(cooked: bool) -> ArrayMesh:
	var b := ProcMesh.Builder.new()
	var st := b.st(FOOD)
	var bone := Color("fff2cb")
	st.set_color(bone)
	C.rod(st, Vector3(0, -0.087, 0), Vector3(0.007, 0.045, 0), 0.009, 0.017)
	for s: float in [-1, 1]:
		_piece(st, Vector3(s * 0.009, -0.084, 0), Vector3(0.014, 0.018, 0.014), bone)
	var color := Color("a44417") if cooked else Color("de4252")
	var tilt := Basis(Vector3.BACK, -0.18)
	# Los cortes comparten vértices con la carne y se estrechan hacia los extremos.
	var rows := [-1.52, -1.26, -0.94, -0.72, -0.51, -0.45, -0.392, -0.34, -0.25, -0.12, -0.056,
		0.0, 0.052, 0.12, 0.24, 0.34, 0.393, 0.45, 0.51, 0.74, 0.94, 1.26, 1.52]
	const N := 24
	for i in rows.size():
		for j in N:
			var a := TAU * j / N
			var lat: float = rows[i] + (0.13 * cos(a) + 0.027 * sin(7 * a)) * cos(rows[i])
			var mark := smoothstep(0.48, 0.98, absf(sin(a))) if i in [6, 11, 16] else 0.0
			var r := cos(lat) * (1 + 0.105 * sin(a * 3 + lat) - mark * 0.107)
			var p := Vector3(0.065 * r * sin(a), 0.094 * sin(lat), 0.053 * r * cos(a))
			p = Vector3(0.014, 0.083, 0) + tilt * p
			var idx := ProcMesh.vertex_count(st)
			st.set_color(color.lerp(CHAR if cooked else Color("ffc5a2"), mark).darkened(0.095 * sin(a * 4 + lat)))
			ProcMesh.emit(st, Vector2(float(j) / N, lat), p)
			_join_ring(st, i, j, idx, N)
		if i == 0 or i == rows.size() - 1:
			var start := ProcMesh.vertex_count(st) - N
			for k in range(1, N - 1):
				ProcMesh._tri(st, start, start + k, start + k + 1, i == 0)
	return b.commit(_material, true)


static func beans() -> ArrayMesh:
	var b := ProcMesh.Builder.new()
	var st := b.st(FOOD)
	for i in 9:
		var a := TAU * i / 6
		var r := 0.022 if i < 6 else 0.009
		var at := Vector3(sin(a) * r, 0.004 if i < 6 else 0.012, cos(a) * r)
		var rot := Basis(Vector3.UP, a + 0.46)
		_piece(st, at, Vector3(0.012, 0.005, 0.0075), CRUST.darkened(i % 4 * 0.1), rot)
		_piece(st, at + rot * Vector3(0, 0.0036, 0.0035), Vector3(0.005, 0.0016, 0.0012), GOLD, rot, 6)
	return b.commit(_material, true)


static func roast_turnip() -> ArrayMesh:
	var b := ProcMesh.Builder.new()
	var st := b.st(FOOD)
	_piece(st, Vector3.ZERO, Vector3(0.038, 0.034, 0.038), Color("bd6431"), Basis.IDENTITY, 16, 0.11)
	_piece(st, Vector3(0, 0.028, 0), Vector3(0.022, 0.005, 0.021), GOLD)
	st.set_color(CHAR)
	ProcMesh.tube(st, [Vector3(0, -0.024, 0), Vector3(0.002, -0.045, 0), Vector3(-0.006, -0.062, 0)],
		[Vector2.ONE * 0.016, Vector2.ONE * 0.004, Vector2.ONE * 0.001], 9, Vector3.RIGHT, true, true)
	for i in 6:
		var a := TAU * i / 6
		var out := Vector3(sin(a), 0, cos(a))
		C.rod(st, out * 0.006 + Vector3.UP * 0.03, out * 0.011 + Vector3.UP * 0.037, 0.0037, 0.001)
	return b.commit(_material, true)


static func flatbread() -> ArrayMesh:
	var b := ProcMesh.Builder.new()
	var st := b.st(FOOD)
	# La masa se tuesta más donde se hincha. Un único disco irregular, sin piezas superpuestas.
	const N := 36
	for i in 19:
		var lat := lerpf(-1.48, 1.48, i / 18.0)
		var r := cos(lat)
		for j in N:
			var a := TAU * j / N
			var grain := sin(35 * r * cos(a)) * sin(22 * r * sin(a)) + 0.38 * cos(15 * a)
			var toast := smoothstep(0.04, 1.38, grain)
			var edge := r * (1 + 0.045 * sin(3 * a) + 0.025 * cos(8 * a))
			var y := 0.011 + 0.01 * sin(lat) + 0.0025 * toast
			var p := Vector3(0.061 * edge * sin(a), y, 0.057 * edge * cos(a))
			st.set_color(GOLD.lerp(Color("964416"), toast * 0.86 + r * 0.131))
			var idx := ProcMesh.vertex_count(st)
			ProcMesh.emit(st, Vector2(p.x, p.z), p)
			_join_ring(st, i, j, idx, N)
		if i == 0 or i == 18:
			var start := ProcMesh.vertex_count(st) - N
			for k in range(1, N - 1):
				ProcMesh._tri(st, start, start + k, start + k + 1, i == 0)
	return b.commit(_material, true)


static func bowl(stew: bool) -> ArrayMesh:
	var b := ProcMesh.Builder.new()
	var st := b.st(FOOD)
	var wood := b.st(C.TURNED)
	ProcMesh.lathe(wood, [Vector2(0, 0), Vector2(0.031, 0), Vector2(0.035, 0.005), Vector2(0.034, 0.008),
		Vector2(0.052, 0.018), Vector2(0.064, 0.042), Vector2(0.067, 0.046), Vector2(0.066, 0.05),
		Vector2(0.061, 0.05), Vector2(0.054, 0.03), Vector2(0.03, 0.013), Vector2(0, 0.011)], 24)
	st.set_color(Color("994620") if stew else Color("f5d399"))
	ProcMesh.lathe(st, [Vector2(0.055, 0.031), Vector2(0.058, 0.039), Vector2(0.04, 0.041), Vector2(0, 0.041)], 24)
	for i in (15 if stew else 38):
		var a := i * 2.4
		var r := sqrt((i + 0.1) / (16 if stew else 40)) * 0.048
		var at := Vector3(sin(a) * r, 0.041, cos(a) * r)
		var color: Color = [Color("ad4925"), Color("fac15c"), Color("a6ab4e"), Color("ffe6ae")][i % 4]
		var size := Vector3(0.009, 0.007, 0.006) if stew else Vector3(0.0048, 0.0024, 0.0025)
		_piece(st, at, size, color if stew else GOLD.lightened((i % 5) * 0.14), Basis(Vector3.UP, a), 6, 0.16)
	# Cuchara tallada, el mango descansa sobre el labio.
	var handle := Vector3(0.108, 0.067, -0.031)
	var start := Vector3(0.031, 0.043, -0.009)
	C.rod(wood, start, handle, 0.0027, 0.0046)
	_piece(st, start - Vector3.RIGHT * 0.007, Vector3(0.016, 0.004, 0.009), Color("994c22"), Basis(Vector3.UP, 0.27))
	return b.commit(_material, true)


static func _join_ring(st: SurfaceTool, row: int, j: int, idx: int, count: int) -> void:
	if row > 0:
		var next := idx + 1 if j < count - 1 else idx - count + 1
		for k in [idx - count, next - count, next, idx - count, next, idx]:
			st.add_index(k)
