@tool
extends RefCounted

## Piezas comunes de bancos, cajas y fuelles. Usar con Builder.commit(material, true).
## La madera se mapea al atlas de WeaponMeshes.hewn_wood().

static func section(a: float, b: float, bevel: float) -> Array[Vector2]:
	return [Vector2(-a, -b + bevel), Vector2(-a + bevel, -b), Vector2(a - bevel, -b),
		Vector2(a, -b + bevel), Vector2(a, b - bevel), Vector2(a - bevel, b),
		Vector2(-a + bevel, b), Vector2(-a, b - bevel)]


## Viga con aristas matadas, testas biseladas y veta paralela al eje largo.
## El primer eje de la sección es vertical salvo en patas y riostras.
static func beam(st: SurfaceTool, start: Vector3, end: Vector3, h: float, w: float, tint: Color,
		roll := 0.0) -> void:
	var axis := start.direction_to(end)
	var reference := Vector3.RIGHT if absf(axis.y) > 0.8 else Vector3.UP
	var across := axis.cross(reference).normalized().rotated(axis, roll)
	var up := across.cross(axis)
	var length := start.distance_to(end)
	var bevel := minf(h, w) * 0.14
	# Franjas de veta limpia en el atlas de Wooden Stool 02, sin los agujeros de las patas.
	var band := int(absf(start.z * 37 + start.x * 31 + start.y * 24)) % 3
	var origin: Vector2 = [Vector2(0.315, 0.26), Vector2(0.079, 0.568), Vector2(0.08, 0.446)][band]
	var extent := Vector2(0.33, 0.096) if band == 0 else Vector2(0.53, 0.049)
	var a := h * 0.5
	var b := w * 0.5
	var corners := section(a, b, bevel)
	var rings := []
	ProcMesh.set_flat(st, true)
	for d: float in [0.0, bevel, length - bevel, length]:
		var ring := PackedVector3Array()
		var inset := bevel * 0.55 if d == 0.0 or d == length else 0.0
		for c: Vector2 in corners:
			ring.append(start + axis * d + up * (c.x - signf(c.x) * inset) + across * (c.y - signf(c.y) * inset))
		rings.append(ring)
	for i in 3:
		for j in 8:
			var k := (j + 1) % 8
			var edge := i != 1 or j % 2 == 0
			st.set_color(tint.lightened(0.23) if edge else tint)
			var base := ProcMesh.vertex_count(st)
			for r in [i, i + 1]:
				for side in [j, k]:
					var p: Vector3 = rings[r][side]
					var uv := Vector2((p - start).dot(axis) / length, float(side == k)) * extent
					ProcMesh.emit(st, origin + uv, p)
			for idx in [0, 1, 3, 0, 3, 2]:
				st.add_index(base + idx)
	st.set_color(tint.darkened(0.16))
	for r in [0, 3]:
		var base := ProcMesh.vertex_count(st)
		var center := start if r == 0 else end
		for point: Vector3 in rings[r]:
			var delta := point - center
			ProcMesh.emit(st, Vector2(0.074, 0.579) + Vector2(delta.dot(up), delta.dot(across)) * 0.35, point)
		for j in range(1, 7):
			ProcMesh._tri(st, base, base + j, base + j + 1, r == 0)


static func rod(st: SurfaceTool, start: Vector3, end: Vector3, radius: float, tip: float) -> void:
	var hint := Vector3.UP if absf(start.direction_to(end).y) < 0.9 else Vector3.RIGHT
	ProcMesh.tube(st, [start, end], [Vector2.ONE * radius, Vector2.ONE * tip], 9, hint, true, true)


## Asa de soga en el costado, sujeta por dos tacos. La cara exterior queda en ±X.
static func handle(rope: SurfaceTool, pegs: SurfaceTool, side: float, x: float, y: float) -> void:
	var points := PackedVector3Array()
	var radii := PackedVector2Array()
	for sign_z: float in [-1, 1]:
		var anchor := Vector3(side * x, y, sign_z * 0.099)
		rod(pegs, anchor - Vector3.RIGHT * side * 0.012, anchor + Vector3.RIGHT * side * 0.017, 0.028, 0.021)
	for i in 13:
		var a := PI * i / 12.0
		points.append(Vector3(side * (x + 0.013 + 0.027 * sin(a)), y - 0.083 * sin(a), -0.099 * cos(a)))
		radii.append(Vector2.ONE * 0.013)
	ProcMesh.tube(rope, points, radii, 7, Vector3.RIGHT, true, true)


static func rope_material() -> StandardMaterial3D:
	var mat := WeaponMeshes.make_material(WeaponMeshes.CORD)
	mat.albedo_texture = ProcMesh.noise_texture(Color("946137"), Color("ffe6be"), 7.0, 84)
	mat.albedo_color = Color("dbbb91")
	return mat


static func leather_material(tint: Color) -> StandardMaterial3D:
	var mat: StandardMaterial3D = load("res://models/equipable/stone_age/fur/leather.tres").duplicate()
	mat.albedo_color = tint
	mat.vertex_color_is_srgb = true
	mat.uv1_scale = Vector3.ONE
	return mat


## Piezas torneadas y tejidos. Las piezas de sección rectangular usan el atlas de las vigas.
const TURNED := &"turned_wood"
const FUR := &"pelt"
const CLOTH := &"woven"
const OAK := Color("f0cea4")
const WALNUT := Color("ae8471")


static func material(kind: StringName) -> StandardMaterial3D:
	match kind:
		WeaponMeshes.WOOD:
			return WeaponMeshes.hewn_wood()
		WeaponMeshes.CORD:
			return rope_material()
		WeaponMeshes.LEATHER:
			return leather_material(Color("884632"))
		TURNED:
			var wood := WeaponMeshes.hewn_wood()
			wood.uv1_scale = Vector3(0.52, 0.049, 1)
			wood.uv1_offset = Vector3(0.08, 0.446, 0)
			wood.albedo_color = Color("d7b089")
			return wood
		FUR, CLOTH:
			var mat := StandardMaterial3D.new()
			mat.vertex_color_use_as_albedo = true
			mat.vertex_color_is_srgb = true
			mat.normal_enabled = true
			mat.roughness = 0.96
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			if kind == FUR:
				mat.albedo_texture = preload("res://models/equipable/stone_age/fur/fur_pelt_albedo.png")
				mat.normal_texture = preload("res://models/equipable/stone_age/fur/fur_pelt_normal.png")
			else:
				mat.albedo_texture = preload("res://textures/build_materials/cloth/cloth_albedo.png")
				mat.normal_texture = preload("res://textures/build_materials/cloth/cloth_normal.png")
			return mat
	return WeaponMeshes.make_material(kind)


static func cord(st: SurfaceTool, path: PackedVector3Array, radius: float, normal: Vector3,
		segments := 6, caps := true) -> void:
	var radii := PackedVector2Array()
	radii.resize(path.size())
	radii.fill(Vector2.ONE * radius)
	ProcMesh.tube(st, path, radii, segments, normal, caps, true)


static func loop(st: SurfaceTool, center: Vector3, u: Vector3, v: Vector3, r: float, steps := 12) -> void:
	var path := PackedVector3Array()
	for i in steps + 1:
		var a := TAU * i / steps
		path.append(center + u * cos(a) + v * sin(a))
	cord(st, path, r, u.cross(v).normalized(), 5, false)


## Un par de vueltas alrededor de un poste vertical y su travesaño.
static func lash(st: SurfaceTool, at: Vector3, radius := 0.053) -> void:
	for s: float in [-1, 1]:
		var diagonal := Vector3(1, s, 0).normalized()
		loop(st, at, diagonal * radius * 1.53, Vector3.BACK * radius, radius * 0.15)


## Duelas individuales de perfil variable. Cada una tiene cara interior, cantos y testas.
## El ancho se mide sobre el círculo para que las juntas sigan el abombamiento.
static func staves(wood: SurfaceTool, profile: Array[Vector2], count: int, thickness: float) -> void:
	ProcMesh.set_flat(wood, true)
	for k in count:
		var a := TAU * k / count
		var forward := Vector3(sin(a), 0, cos(a))
		var right := Vector3.UP.cross(forward)
		var prev := PackedVector3Array()
		var tint := OAK.darkened((k * 7 % 11) * 0.018)
		for p in profile:
			var ring := PackedVector3Array()
			for corner in [Vector2(-1, 0), Vector2(1, 0), Vector2(1, 1), Vector2(-1, 1)]:
				var r: float = p.x - thickness * corner.y
				ring.append(forward * (r * cos(PI / count)) + Vector3.UP * p.y
					+ right * (corner.x * r * sin(PI / count) * 0.976))
			if not prev.is_empty():
				for j in 4:
					var base := ProcMesh.vertex_count(wood)
					wood.set_color(tint if j == 0 else tint.darkened(0.22))
					for pair in [prev, ring]:
						for l in 2:
							var v: Vector3 = pair[(j + l) % 4]
							ProcMesh.emit(wood, Vector2(0.081 + 0.52 * v.y / profile[-1].y, 0.446 + 0.049 * l), v)
					for idx in [0, 1, 3, 0, 3, 2]:
						wood.add_index(base + idx)
			else:
				wood.set_color(WALNUT)
				ProcMesh.fan(wood, ring, true)
			prev = ring
		wood.set_color(OAK)
		ProcMesh.fan(wood, prev, false)


## Paredes de una artesa. Los montantes exteriores sujetan las tablas con clavijas.
static func trough(b: ProcMesh.Builder, half: Vector2, floor_y: float, top: float, plank: float) -> void:
	var wood := b.st(WeaponMeshes.WOOD)
	var pins := b.st(WeaponMeshes.DARK_WOOD)
	var step := (top - floor_y) / 3.0
	for i in 3:
		var y := floor_y + step * (i + 0.5)
		var tint := OAK.darkened((2 - i) * 0.1)
		for s: float in [-1, 1]:
			var x := s * (half.x - plank * 0.5)
			var z := s * (half.y - plank * 0.5)
			beam(wood, Vector3(-half.x, y, z), Vector3(half.x, y, z), step - 0.002, plank, tint)
			beam(wood, Vector3(x, y, -half.y + plank), Vector3(x, y, half.y - plank), step - 0.002, plank, tint)
			for t: float in [-1, 1]:
				var p := Vector3((half.x - 0.102) * t, y, s * half.y)
				rod(pins, p, p + Vector3.BACK * s * 0.045, 0.014, 0.01)
				if i == 0:
					p.z += s * 0.015
					beam(wood, Vector3(p.x, floor_y - 0.012, p.z), Vector3(p.x, top, p.z), 0.072, 0.042, WALNUT)
	for i in 4:
		var z := (i - 1.5) * (half.y - plank) * 0.5
		var y := floor_y + plank * 0.5
		beam(wood, Vector3(-half.x + plank, y, z), Vector3(half.x - plank, y, z), plank, (half.y - plank) * 0.5, WALNUT)


## Piel sobre una superficie horizontal, con pliegues y un faldón que cae por el lado de +Z.
static func rug(st: SurfaceTool, origin: Vector3, half: Vector2, drop: float, color: Color) -> void:
	const N := 16
	for j in N + 3:
		var t := minf(1, j / float(N))
		for i in N + 1:
			var u := 2.0 * i / N - 1.0
			var wave := sin(13 * u + 2.0 * t) + 0.55 * sin(29 * u - 5 * t)
			var x := half.x * u * (1.0 + 0.043 * sin(t * 19 + u * 4) + 0.024 * sin(j * 3.0))
			var z := half.y * (2 * t - 1) + wave * 0.012
			var h := 0.014 * wave * sin(PI * t) - 0.033 * u ** 6
			if j > N:
				h -= drop * (j - N) * (0.46 + 0.08 * wave)
				z += 0.014 * (j - N)
			st.set_color(color.darkened(0.32 * (1.0 - absf(u)) + 0.05 * wave))
			var k := ProcMesh.vertex_count(st)
			ProcMesh.emit(st, Vector2(i / float(N), j / float(N + 2)), origin + Vector3(x, h, z))
			if i > 0 and j > 0:
				for offset in [-N-2, -1, 0, -N-2, 0, -N-1]:
					st.add_index(k + offset)
