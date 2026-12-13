@tool
extends RefCounted

## Carpintería de las dos estaciones. Solo se ejecuta al hornear. El tablero está a 76 cm
## del suelo, con el frente en +Z. Los útiles sueltos los añade la escena de cada estación.

const Carpentry := preload("res://scripts/items/prop_carpentry.gd")
const TIMBER := &"timber"
const OAK := Color("ffedd8")
const HEARTWOOD := Color("ddc6b8")
const CHARRED := Color("ae9892")


static func _material(kind: StringName) -> StandardMaterial3D:
	if kind == TIMBER:
		return WeaponMeshes.hewn_wood()
	if kind == SurvivalMeshes.COAL:
		return SurvivalMeshes.make_material(kind)
	var mat := WeaponMeshes.make_material(kind)
	if kind == WeaponMeshes.CORD:
		mat.albedo_texture = ProcMesh.noise_texture(Color("a8764a"), Color("ffe6b5"), 8.0, 87)
		mat.albedo_color = Color("c49f78")
	elif kind == WeaponMeshes.LEATHER:
		mat = load("res://models/equipable/stone_age/fur/leather.tres").duplicate()
		mat.albedo_color = Color("b26342")
		mat.vertex_color_is_srgb = true
		mat.uv1_scale = Vector3.ONE
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


## Vueltas cerradas sobre una sección cuadrada con las esquinas redondeadas.
static func _lash(st: SurfaceTool, center: Vector3, half: float, turns: int) -> void:
	for i in turns:
		var path := PackedVector3Array()
		var radii := PackedVector2Array()
		for j in 17:
			var angle := TAU * j / 16.0
			var x := cos(angle)
			var z := sin(angle)
			var r := half / pow(pow(x, 6.0) + pow(z, 6.0), 1.0 / 6.0)
			path.append(center + Vector3(x * r, i * 0.013 + 0.004 * sin(angle + i), z * r))
			radii.append(Vector2.ONE * 0.007)
		ProcMesh.tube(st, path, radii, 5, Vector3.UP, false, true)


static func bench(forge: bool) -> ArrayMesh:
	var builder := ProcMesh.Builder.new()
	var wood := builder.st(TIMBER)
	var length := 1.44 if forge else 1.22
	var span := length * 0.5 - 0.158
	var leg := 0.122 if forge else 0.101
	var dark := CHARRED if forge else HEARTWOOD
	var light := HEARTWOOD if forge else OAK
	# Tres tablones desiguales sobre dos caballetes.
	for i in 3:
		var z := (i - 1) * 0.163
		var left: float = length * -0.5 + [0.0, 0.014, -0.006][i]
		var right: float = length * 0.5 - [0.012, -0.005, 0.0][i]
		Carpentry.beam(wood, Vector3(left, 0.71, z), Vector3(right, 0.71, z), 0.1, 0.16, light.darkened(i * 0.045))
	for side: float in [-1.0, 1.0]:
		var x := side * span
		Carpentry.beam(wood, Vector3(x, 0.622, -0.24), Vector3(x, 0.622, 0.24), 0.084, leg + 0.024, dark)
		Carpentry.beam(wood, Vector3(x, 0.195, -0.227), Vector3(x, 0.195, 0.227), 0.068, leg * 0.7, light)
		for s: float in [-1.0, 1.0]:
			var top := Vector3(x, 0.602, s * 0.144)
			var foot := Vector3(x + side * (0.012 if forge else 0.049), 0, s * 0.183)
			Carpentry.beam(wood, foot, top, leg, leg, dark)
			Carpentry.beam(wood, Vector3(x, 0.621, s * 0.228), Vector3(x, 0.621, s * 0.252), 0.034, 0.034, light)
			if not forge:
				_lash(builder.st(WeaponMeshes.CORD), foot.lerp(top, 0.88), leg * 0.51, 4)
		Carpentry.beam(wood, Vector3(x, 0.333, -0.13), Vector3(x - side * 0.32, 0.614, -0.13), 0.066, 0.066, light)
		if forge:
			_bronze_straps(builder, x)
	# Faldón trasero y balda baja entre las patas.
	Carpentry.beam(wood, Vector3(-span, 0.6, -0.136), Vector3(span, 0.6, -0.136), 0.13, 0.075, dark)
	for z in [-0.054, 0.054]:
		Carpentry.beam(wood, Vector3(-span - 0.084, 0.248, z), Vector3(span + 0.084, 0.248, z), 0.042, 0.104, light)
	if forge:
		_forge_shelf(builder)
	else:
		_hide(builder)
		_handles(builder)
		_knapping(builder)
	return builder.commit(_material, true)


## Flejes de bronce remachados sobre los extremos del tablero.
static func _bronze_straps(builder: ProcMesh.Builder, x: float) -> void:
	var metal := builder.st(WeaponMeshes.BRONZE)
	for z: float in [-1.0, 1.0]:
		Carpentry.beam(metal, Vector3(x, 0.652, z * 0.242), Vector3(x, 0.756, z * 0.242), 0.084, 0.013, Color.WHITE)
		for y in [0.675, 0.732]:
			Carpentry.rod(metal, Vector3(x, y, z * 0.247), Vector3(x, y, z * 0.257), 0.012, 0.008)
		var center := Vector3(x, 0.535, z * 0.148)
		Carpentry.beam(metal, center - Vector3.UP * 0.024, center + Vector3.UP * 0.024, 0.134, 0.134, Color.WHITE)


static func _forge_shelf(builder: ProcMesh.Builder) -> void:
	var stone := builder.st(WeaponMeshes.STONE)
	# Moldes de repuesto y un montón de carbón.
	for i in 3:
		var p := Vector3(-0.25 + 0.02 * sin(i * 4.0), 0.293 + i * 0.048, 0)
		Carpentry.beam(stone, p - Vector3.RIGHT * 0.235, p + Vector3.RIGHT * 0.235, 0.048, 0.17, Color.WHITE)
	var coal := builder.st(SurvivalMeshes.COAL)
	for i in 9:
		var p := Vector3(0.12 + (i % 3) * 0.131, 0.306, 0.051 if i < 3 else -0.045)
		if i >= 6:
			p += Vector3(0.015, 0.066, 0.041)
		WeaponMeshes.lump(coal, p, 0.078, 172 + i, 0.68)


## Piel de trabajo doblada sobre el canto. El borde festoneado sigue los pliegues.
static func _hide(builder: ProcMesh.Builder) -> void:
	var hide := builder.st(WeaponMeshes.LEATHER)
	var cord := builder.st(WeaponMeshes.CORD)
	var strips := []
	var distances := [0.0, 0.43, 0.45, 0.48, 0.55, 0.72]
	for i in 25:
		var x := -0.495 + i * 0.018
		var fold := 0.009 * sin(i * 1.4) + 0.004 * cos(i * 2.4)
		var hem := 0.502 + sin(i * 0.75) * 0.021 + cos(i * 1.7) * 0.013 + 0.075 * pow((i - 12) / 12.0, 2)
		strips.append([Vector3(x, 0.763, -0.202 + fold), Vector3(x, 0.764, 0.226),
			Vector3(x, 0.755, 0.244), Vector3(x, 0.732, 0.251), Vector3(x, 0.658, 0.258 + fold),
			Vector3(x, hem, 0.276 + fold * 1.7)])
		if i == 0:
			continue
		var prev: Array = strips[i - 1]
		var row: Array = strips[i]
		for j in 5:
			var base := ProcMesh.vertex_count(hide)
			for strip in [prev, row]:
				for step in [j, j + 1]:
					var point: Vector3 = strip[step]
					hide.set_color(Color("bb8771") if step == 5 else Color.WHITE)
					ProcMesh.emit(hide, Vector2(point.x, distances[step]) * 1.4, point)
			for idx in [0, 1, 3, 0, 3, 2]:
				hide.add_index(base + idx)
		var a: Vector3 = prev[5].lerp(prev[4], 0.13)
		var b: Vector3 = row[5].lerp(row[4], 0.13)
		Carpentry.rod(cord, a, a.lerp(b, 0.73), 0.0025, 0.0025)


static func _handles(builder: ProcMesh.Builder) -> void:
	var wood := builder.st(TIMBER)
	# Mangos de repuesto, apilados en dos capas y atados con fibra.
	for i in 7:
		var p := Vector3(0, 0.296 if i < 4 else 0.34, (i % 4) * 0.051 - (0.076 if i < 4 else 0.05))
		Carpentry.beam(wood, p - Vector3.RIGHT * (0.35 + sin(i) * 0.051),
			p + Vector3.RIGHT * (0.36 + cos(i) * 0.049), 0.046, 0.047, OAK.darkened(0.04 * i))
	var cord := builder.st(WeaponMeshes.CORD)
	for x in [-0.226, 0.218]:
		for i in 3:
			var path := PackedVector3Array()
			var radii := PackedVector2Array()
			for j in 21:
				var a := j * TAU / 20
				path.append(Vector3(x + i * 0.012, 0.315 + 0.054 * sin(a), 0.104 * cos(a)))
				radii.append(Vector2.ONE * 0.006)
			ProcMesh.tube(cord, path, radii, 5, Vector3.RIGHT, false, true)


## Útiles de talla. La losa tiene la cara superior plana para apoyar la lasca.
static func _knapping(builder: ProcMesh.Builder) -> void:
	var stone := builder.st(WeaponMeshes.STONE)
	ProcMesh.set_flat(stone, true)
	var rings := []
	for layer in [Vector2(0.762, 0.88), Vector2(0.786, 1.0), Vector2(0.844, 0.97), Vector2(0.863, 0.83)]:
		var ring := PackedVector3Array()
		for j in 13:
			var a := TAU * j / 13
			var r: float = layer.y * (1.0 + 0.085 * sin(j * 7.7 + layer.y * 6.0))
			ring.append(Vector3(-0.287 + 0.168 * r * cos(a), layer.x, -0.116 * r * sin(a)))
		rings.append(ring)
	ProcMesh.loft(stone, rings)
	# Mazo corto a la derecha, junto al cuenco.
	var wood := builder.st(TIMBER)
	Carpentry.beam(wood, Vector3(0.16, 0.805, 0.113), Vector3(0.546, 0.778, 0.182), 0.035, 0.033, HEARTWOOD)
	Carpentry.beam(wood, Vector3(0.174, 0.805, 0.041), Vector3(0.146, 0.805, 0.197), 0.092, 0.091, OAK)
	# Dos montantes cortos y la traviesa donde se cuelga la madeja.
	for x in [-0.501, 0.053]:
		Carpentry.beam(wood, Vector3(x, 0.73, -0.206), Vector3(x, 1.066, -0.206), 0.049, 0.05, HEARTWOOD)
		_lash(builder.st(WeaponMeshes.CORD), Vector3(x, 1.01, -0.206), 0.026, 3)
	Carpentry.beam(wood, Vector3(-0.565, 0.979, -0.201), Vector3(0.117, 0.979, -0.201), 0.063, 0.045, OAK)
	var bone := builder.st(WeaponMeshes.BONE)
	for i in 3:
		var x := -0.29 + i * 0.064
		var p := Vector3(x, 0.98, -0.16)
		Carpentry.rod(bone, p - Vector3.UP * (0.117 - 0.014 * i), p, 0.004, 0.014)
		Carpentry.beam(wood, p, p + Vector3.UP * (0.1 + 0.02 * sin(4.0 * i)), 0.032, 0.032, OAK)
	Carpentry.beam(wood, Vector3(-0.325, 0.968, -0.143), Vector3(-0.125, 0.968, -0.143), 0.026, 0.02, HEARTWOOD)
	for x in [-0.319, -0.131, -0.413]:
		Carpentry.rod(bone, Vector3(x, 0.973, -0.19), Vector3(x, 0.973, -0.102), 0.008, 0.011)
	for i in 5:
		var points := PackedVector3Array()
		var radii := PackedVector2Array()
		for j in 25:
			var a := TAU * j / 24
			points.append(Vector3(-0.413 + 0.05 * cos(a), 0.906 + 0.08 * sin(a), -0.161 + i * 0.011))
			radii.append(Vector2.ONE * 0.006)
		ProcMesh.tube(builder.st(WeaponMeshes.CORD), points, radii, 6, Vector3.BACK, false, true)
