class_name FurnaceVisual
extends Node3D

## Horno de fundición. El origen está en el suelo, la boca mira a +Z y los fuelles quedan
## a la derecha (+X). Furnace y la vista previa al colocarlo comparten la misma geometría.

## Para la colisión (Furnace) y la llama de la chimenea.
const RADIUS := 0.5
const HEIGHT := 1.2
## El centro de la boca, por fuera.
const MOUTH := Vector3(0.0, 0.16, 0.6)
## Brillo de las brasas encendido.
const EMBER_ENERGY := 1.65

const Carpentry := preload("res://scripts/items/prop_carpentry.gd")
const STONE := &"masonry"
const TIMBER := &"bellows_wood"
const LEATHER := &"bellows_hide"
const CORD := &"bellows_cord"
const CLAY := &"clay"
const SOOT := &"soot"
const EMBER := &"ember"

## La cuba, la boca, la tobera y los fuelles: se hace una vez y la comparten todos.
static var _shell: ArrayMesh
static var _embers: ArrayMesh

var _glow: StandardMaterial3D


func _ready() -> void:
	var shell := MeshInstance3D.new()
	shell.mesh = shell_mesh()
	add_child(shell)
	# Las brasas, con su material propio: se encienden y se apagan con cada horno.
	_glow = make_material(EMBER)
	var embers := MeshInstance3D.new()
	embers.mesh = _embers
	embers.material_override = _glow
	embers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(embers)
	set_lit(false)


## Brasas encendidas o apagadas.
func set_lit(lit: bool) -> void:
	if _glow != null:
		_glow.emission_energy_multiplier = EMBER_ENERGY if lit else 0.0
		_glow.albedo_color = Color(0.35, 0.12, 0.04) if lit else Color(0.05, 0.045, 0.04)


## La forja también usa el hollín y los materiales de SurvivalMeshes.
static func make_material(kind: StringName) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.resource_name = String(kind)
	match kind:
		TIMBER:
			return WeaponMeshes.hewn_wood()
		LEATHER:
			return Carpentry.leather_material(Color("83432e"))
		CORD:
			return Carpentry.rope_material()
		CLAY, STONE:
			mat.vertex_color_use_as_albedo = true
			mat.vertex_color_is_srgb = true
			mat.normal_enabled = true
			mat.roughness = 0.96
			if kind == CLAY:
				mat.albedo_texture = preload("res://textures/build_materials/plaster/plaster_albedo.png")
				mat.normal_texture = preload("res://textures/build_materials/plaster/plaster_normal.png")
			else:
				mat.uv1_triplanar = true
				mat.uv1_scale = Vector3.ONE * 2.2
				mat.albedo_texture = preload("res://textures/terrain/bumpy-worn-ground-bl/bumpy_worn_ground_albedo.png")
				mat.normal_texture = preload("res://textures/terrain/bumpy-worn-ground-bl/bumpy_worn_ground_normal-ogl.png")
		SOOT:
			mat.albedo_texture = ProcMesh.noise_texture(Color(0.08, 0.07, 0.06), Color(0.34, 0.25, 0.18), 2.5, 67)
			mat.roughness = 0.97
		EMBER:
			mat.albedo_color = Color(0.05, 0.045, 0.04)
			mat.emission_enabled = true
			mat.emission = Color(1.0, 0.26, 0.035)
			mat.emission_texture = ProcMesh.noise_texture(Color(0.25, 0.05, 0.0), Color(1.0, 0.8, 0.45), 9.0, 71)
			mat.roughness = 1.0
		_:
			mat = SurvivalMeshes.make_material(kind)
			if kind == SurvivalMeshes.COAL:
				mat.roughness = 0.87
				mat.metallic_specular = 0.2
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


## La cuba, la boca, la tobera y los fuelles, con las piedras y sin las brasas (el icono:
## SurvivalMeshes.smelting_furnace).
static func shell_mesh() -> ArrayMesh:
	if _shell == null:
		_build()
	return _shell


static func _build() -> void:
	var b := ProcMesh.Builder.new()
	_shaft(b.st(CLAY))
	_masonry(b.st(STONE))
	_tuyere(b)
	var embers := ProcMesh.Builder.new()
	_firebox(b.st(SurvivalMeshes.COAL), embers.st(EMBER))
	_shell = b.commit(make_material, true)
	_embers = embers.commit(make_material, true)


## Perfil continuo con dos cordones de arcilla, labio vuelto y garganta ennegrecida.
## Se reservan los cuatro sectores delanteros de la base para la boca.
static func _shaft(st: SurfaceTool) -> void:
	var profile := [
		Vector2(0.50, -0.035), Vector2(0.51, 0.15), Vector2(0.50, 0.31), Vector2(0.47, 0.47),
		Vector2(0.454, 0.527), Vector2(0.467, 0.544), Vector2(0.46, 0.565), Vector2(0.44, 0.575),
		Vector2(0.405, 0.69), Vector2(0.418, 0.70), Vector2(0.411, 0.721), Vector2(0.392, 0.73),
		Vector2(0.346, 0.855), Vector2(0.296, 1.02), Vector2(0.284, 1.102),
		Vector2(0.302, 1.122), Vector2(0.305, 1.176), Vector2(0.29, HEIGHT),
		Vector2(0.218, HEIGHT), Vector2(0.199, 1.175), Vector2(0.17, 0.942)]
	var colors := ["663d2c", "be784c", "d48a56", "d69262", "8d4935", "f7bc81", "e59c65", "99523a",
		"ab5c40", "f6b67a", "df945e", "99543d", "b16a48", "694536", "382824", "594037", "513b33",
		"705344", "382923", "211c1a", "160f0c"]
	const SECTORS := 32
	const FRONT := SECTORS / 2
	for i in profile.size():
		var p: Vector2 = profile[i]
		var base := ProcMesh.vertex_count(st)
		for j in SECTORS + 1:
			var a := TAU * j / SECTORS - PI
			var r := p.x + 0.006 * sin(5 * a + p.y) + 0.004 * cos(9 * a - p.y)
			var y := p.y + sin(3 * a + 1.2) * 0.006
			var smoke := maxf(0, cos(a)) ** 22 * maxf(0, 1 - absf(y - 0.41) * 5)
			st.set_color(Color(colors[i]).darkened(smoke * 0.58))
			ProcMesh.emit(st, Vector2(2.0 * j / SECTORS + 0.12, y * 1.55), Vector3(sin(a) * r, y, cos(a) * r))
			if i == 0 or j == 0 or (i <= 2 and (j > FRONT - 2 and j <= FRONT + 2)):
				continue
			var hi := base + j
			var lo := hi - SECTORS - 1
			for index in [lo - 1, lo, hi, lo - 1, hi, hi - 1]:
				st.add_index(index)
	# Espiga clara entre los cordones de barro.
	st.set_color(Color("ffce91"))
	for j in SECTORS:
		var path := PackedVector3Array()
		for k in 3:
			var a := TAU * (j + k * 0.5) / SECTORS
			var r := (0.414 if k == 1 else 0.431) + 0.006 * sin(5 * a + 0.63) + 0.004 * cos(9 * a - 0.63)
			path.append(Vector3(sin(a) * r, 0.66 if k == 1 else 0.6, cos(a) * r))
		ProcMesh.tube(st, path, [Vector2.ONE * 0.006, Vector2.ONE * 0.013, Vector2.ONE * 0.006],
			4, Vector3(path[1].x, 0, path[1].z).normalized(), true, true)


## Dovelas y bloques de base. La cara vista se retranquea en el bisel y las juntas se oscurecen.
static func _block(st: SurfaceTool, face: PackedVector3Array, depth: Vector3, color: Color) -> void:
	var center := (face[0] + face[1] + face[2] + face[3]) * 0.25
	var rings := []
	for d: float in [1.0, 0.14, 0.0]:
		var ring := PackedVector3Array()
		for p in face:
			ring.append(p.lerp(center, 0.18 if d == 0 else 0.0) + depth * d)
		rings.append(ring)
	st.set_color(color.darkened(0.24))
	ProcMesh.loft(st, [rings[0], rings[1]], true, false)
	st.set_color(color)
	ProcMesh.loft(st, [rings[1], rings[2]], false, true)


static func _masonry(st: SurfaceTool) -> void:
	ProcMesh.set_flat(st, true)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7354
	for i in 16:
		var face := PackedVector3Array()
		var height := rng.randf_range(0.135, 0.19)
		var radius := rng.randf_range(0.59, 0.638)
		for j: int in [0, 0, 1, 1]:
			var a := 0.46 + (TAU - 0.92) * (i + j) / 16.0
			var r := radius if face.size() == 1 or face.size() == 2 else 0.445
			face.append(Vector3(sin(a) * r, height + rng.randf_range(-0.018, 0.018), cos(a) * r))
		_block(st, face, Vector3.DOWN * (height + 0.045), Color("c7baa9").darkened(rng.randf() * 0.34))
	var spring := Vector3(0, MOUTH.y, MOUTH.z)
	for i in 9:
		var face := PackedVector3Array()
		var outer := 0.304 if i == 4 else rng.randf_range(0.258, 0.284)
		var offset := Vector3.BACK * (0.038 if i == 4 else rng.randf_range(0.0, 0.023))
		for j: int in [0, 0, 1, 1]:
			var a := PI * (i + j) / 9.0
			var r := outer if face.size() == 1 or face.size() == 2 else 0.148
			face.append(spring + offset + Vector3(cos(a), sin(a), 0) * r)
		_block(st, face, Vector3.FORWARD * 0.33, Color("f3d9b4").darkened(rng.randf() * 0.26))
	for side: float in [-1, 1]:
		var bottom := spring + Vector3(side * 0.21, -0.18, 0.02)
		var dx := Vector3.RIGHT * 0.064
		var dy := Vector3.UP * 0.18
		_block(st, [bottom - dx, bottom + dx, bottom + dx + dy, bottom - dx + dy],
			Vector3.FORWARD * 0.34, Color("d3c3b0"))


## Receso oscuro y lecho de brasas. Solo las brasas cambian de material al encender el horno.
static func _firebox(coal: SurfaceTool, glow: SurfaceTool) -> void:
	ProcMesh.fan(coal, [Vector3(-0.22, -0.03, 0.31), Vector3(0.22, -0.03, 0.31),
		Vector3(0.22, 0.34, 0.31), Vector3(-0.22, 0.34, 0.31)], false)
	ProcMesh.lathe(glow, [Vector2(0.18, 0.95), Vector2(0.0, 0.93)], 16)
	for row in 3:
		for i in 4:
			var at := Vector3((i - 1.5) * 0.075, 0.071 - row * 0.027, 0.357 + row * 0.104)
			WeaponMeshes.lump(glow, at, 0.062, 72 + row * 4 + i, 0.86, 0.26)
			if (row + i) % 2 == 0:
				WeaponMeshes.lump(coal, at + Vector3(0.019, 0.031, 0.044), 0.041, 63 + i, 0.71, 0.32)
	for k in 6:
		var a := k * 2.1
		WeaponMeshes.lump(coal, Vector3(-0.37 + cos(a) * 0.09, 0.025, 0.615 + sin(a) * 0.08),
			0.05, 131 + k, 0.65, 0.3)


## Dos fuelles de cuero plegado entre tablas, unidos a una sola tobera por sendas cañas.
static func _tuyere(b: ProcMesh.Builder) -> void:
	var clay := b.st(CLAY)
	var hide := b.st(LEATHER)
	var wood := b.st(TIMBER)
	var cord := b.st(CORD)
	var nozzle := Vector3(0.747, 0.145, 0.075)
	clay.set_color(Color("b76a43"))
	Carpentry.rod(clay, Vector3(0.435, 0.26, 0.075), nozzle, 0.089, 0.052)
	for i in 3:
		var step := Vector3(-0.02, 0.007, 0)
		Carpentry.rod(cord, nozzle + step * i, nozzle + step * (i + 1), 0.061 + 0.002 * i, 0.06 + 0.002 * i)
	for side: float in [-1, 1]:
		var origin := Vector3(0.842, 0, nozzle.z + side * 0.195)
		wood.set_color(Color("e5c692"))
		Carpentry.rod(wood, nozzle + Vector3.LEFT * 0.03, origin + Vector3(0.111, 0.087, 0), 0.023, 0.029)
		var rings := []
		for i in 7:
			var ring := PackedVector3Array()
			var level := i / 6.0
			var pleat := 1.0 if i % 2 == 1 else 0.82
			for j in 16:
				var a := -TAU * j / 16.0
				var t := 0.5 + 0.5 * cos(a) * pleat
				var z := 0.161 * sin(a) * pleat * (0.66 + 0.57 * t)
				ring.append(origin + Vector3(t * 0.466, 0.033 + level * (0.097 + t * 0.128), z))
			rings.append(ring)
		ProcMesh.loft(hide, rings)
		for top: float in [0, 1]:
			var start := origin + Vector3(0.014, 0.021 + top * 0.126, 0)
			var end := origin + Vector3(0.47, 0.021 + top * 0.251, 0)
			Carpentry.beam(wood, start, end, 0.042, 0.139, Color("e3bb88"))
			for j in 2:
				var center := start.lerp(end, 0.48 + 0.27 * j)
				Carpentry.beam(wood, center + Vector3.FORWARD * 0.121, center + Vector3.BACK * 0.121,
					0.036, 0.078, Color("cb976c"))
		var handle := origin + Vector3(0.38, 0.229, 0)
		var tip := handle + Vector3(0.092, 0.314, -side * 0.022)
		Carpentry.beam(wood, handle, tip, 0.041, 0.044, Color("f0c187"))
		Carpentry.rod(wood, tip + Vector3.FORWARD * 0.093, tip + Vector3.BACK * 0.093, 0.025, 0.025)
		for i in 4:
			Carpentry.rod(cord, handle.lerp(tip, 0.16 + 0.04 * i), handle.lerp(tip, 0.20 + 0.04 * i), 0.031, 0.03)
