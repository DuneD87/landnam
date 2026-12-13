class_name DoorMesh
extends RefCounted

## La malla de una puerta o una trampilla de madera (WoodenDoor), de celdas de 1 m: tablas de arriba
## abajo, con travesaños y riostras por detrás, tiras de cuero crudo de bisagra y un asidero en cada
## cara. Origen en el centro del canto de abajo de la hoja, en medio de su grueso, +Y a lo largo de
## ella, +Z hacia delante (los travesaños van detrás) y las bisagras en el canto de +X o de -X. La comparten la hoja puesta,
## el fantasma del martillo y los iconos (tools/items/bake_doors.gd).

## Grueso de las tablas y de los travesaños (en celdas).
const THICKNESS := 0.05
const LEDGE := 0.03
## Holgura con el hueco, a los lados y arriba, y abajo en una puerta (en celdas).
const GAP := 0.006
const FLOOR_GAP := 0.012
## Tablas a lo ancho de una celda.
const PLANKS := 5
## La foto de las tablas: la del casco de los barcos, con 12 tablas por fila y que mide esto a lo
## largo de la veta (en celdas).
const PHOTO_ROWS := 12
const PHOTO_LENGTH := 2.4
const PLANK := &"door_planks"
## La madera curtida, gris de intemperie, de la puerta de la casa (HouseDesign: el estado "finish").
const WEATHERED := &"weathered"

const Carpentry := preload("res://scripts/items/prop_carpentry.gd")

static var _meshes := {}
static var _materials := {}


## La hoja de [cells] celdas de 1 m con las bisagras en el canto de +X ([side] = 1) o de -X. Con
## [finish] WEATHERED, de madera curtida (las tablas y los travesaños).
static func make(cells: Vector2i, side: int = 1, finish: StringName = &"") -> ArrayMesh:
	var key := [cells, side, finish]
	if _meshes.has(key):
		return _meshes[key]
	var builder := ProcMesh.Builder.new()
	var planks := builder.st(PLANK)
	var strap := builder.st(WeaponMeshes.RAWHIDE)
	var fittings := builder.st(WeaponMeshes.WOOD)
	ProcMesh.set_flat(planks, true)
	ProcMesh.set_flat(strap, true)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7411 + cells.y * 31 + cells.x
	var width := cells.x - GAP * 2.0
	var bottom := FLOOR_GAP if cells.y > 1 else GAP
	var length := cells.y - GAP - bottom
	var count := PLANKS * cells.x
	var plank := width / count
	# Las tablas, a lo largo, cada una con su fila de la foto.
	for i in count:
		_board(planks, Vector3(-width * 0.5 + plank * (i + 0.5), bottom + length * 0.5, 0.0),
			Vector3(length, plank - 0.003, THICKNESS), Basis(Vector3.UP, Vector3.LEFT, Vector3.BACK),
			rng.randi_range(0, PHOTO_ROWS - 1), rng.randf())
	# Los travesaños, detrás, uno cada metro y pico, y entre cada dos una riostra que sube desde las
	# bisagras.
	var ledges := maxi(2, roundi(length / 1.3) + 1)
	var heights := PackedFloat32Array()
	for k in ledges:
		heights.append(bottom + 0.2 + (length - 0.4) * k / (ledges - 1))
	var back := -THICKNESS * 0.5
	for y in heights:
		_board(planks, Vector3(0.0, y, back - LEDGE * 0.5), Vector3(width - 0.1, 0.13, LEDGE), Basis.IDENTITY,
			rng.randi_range(0, PHOTO_ROWS - 1), rng.randf())
	var reach := width * 0.5 - 0.12
	for k in ledges - 1:
		var from := Vector3(side * reach, heights[k], 0.0)
		var to := Vector3(-side * reach, heights[k + 1], 0.0)
		var grain := (to - from).normalized()
		_board(planks, (from + to) * 0.5 + Vector3(0.0, 0.0, back - 0.012),
			Vector3(from.distance_to(to), 0.1, 0.024), Basis(grain, Vector3.BACK.cross(grain), Vector3.BACK),
			rng.randi_range(0, PHOTO_ROWS - 1), rng.randf())
	# Dos travesaños exteriores protegen las testas de las tablas.
	for y in [heights[0], heights[-1]]:
		_board(planks, Vector3(0, y, 0.037), Vector3(width - 0.026, 0.145, 0.026),
			Basis.IDENTITY, rng.randi_range(0, PHOTO_ROWS - 1), rng.randf(), Color("ad9384"))
		for i in count:
			var x := -width * 0.5 + plank * (i + 0.5)
			if side * x < width * 0.5 - 0.33:
				_peg(fittings, Vector3(x, y, 0.05), 1.0, 0.017)
	for y in heights:
		var outer := y == heights[0] or y == heights[-1]
		_hinge(strap, fittings, side, width, y, 0.05 if outer else -back)
		for i in count:
			var x := -width * 0.5 + plank * (i + 0.5)
			if side * x < width * 0.5 - 0.16:
				_peg(fittings, Vector3(x, y, back - LEDGE), -1.0, 0.017)
	# Roseta en el paño alto, entre dos travesaños.
	var mid := (heights[-2] + heights[-1]) * 0.5
	_rosette(strap, fittings, Vector3(0, mid, -back), minf(1.0, (length - 0.4) * 0.65))
	var grip := Vector3(-side * (width * 0.5 - 0.13), minf(1.0, bottom + length * 0.5), 0)
	for out: float in [1, -1]:
		_pull(strap, fittings, grip, out)
	var mesh := builder.commit(_material if finish != WEATHERED else _weathered_material)
	_meshes[key] = mesh
	return mesh


static func _peg(st: SurfaceTool, at: Vector3, out: float, r: float) -> void:
	var axis := Vector3.BACK * out
	st.set_color(Color("cb9657"))
	ProcMesh.tube(st, [at - axis * 0.004, at + axis * 0.005, at + axis * 0.011],
		[Vector2.ONE * r, Vector2.ONE * r, Vector2.ONE * r * 0.64], 7)


static func _hinge(hide: SurfaceTool, pins: SurfaceTool, side: int, width: float, y: float, z: float) -> void:
	var edge := Vector3(side * width * 0.5, y, 0)
	var inward := Vector3.LEFT * side
	var reach := 0.23 + width * 0.08
	var start := edge + Vector3.BACK * z
	# La correa envuelve el canto y se estrecha en punta sobre la cara exterior.
	ProcMesh.box(hide, edge + inward * 0.008, Vector3(0.026, 0.116, 0.123))
	ProcMesh.box(hide, edge + inward * 0.078 + Vector3.FORWARD * 0.055, Vector3(0.152, 0.102, 0.018))
	var rings := []
	for p: Vector2 in [Vector2(0, 0.054), Vector2(reach - 0.07, 0.04), Vector2(reach, 0.004)]:
		var center := start + inward * p.x + Vector3.BACK * 0.005
		var h := Vector3.UP * p.y
		var d := Vector3.BACK * side * 0.009
		rings.append(PackedVector3Array([center - h - d, center + h - d, center + h + d, center - h + d]))
	ProcMesh.loft(hide, rings)
	_peg(pins, edge + inward * 0.105 + Vector3.FORWARD * 0.064, -1, 0.019)
	for offset: float in [0.062, reach - 0.078]:
		_peg(pins, start + inward * offset + Vector3.BACK * 0.014, 1, 0.018)


static func _pull(hide: SurfaceTool, wood: SurfaceTool, grip: Vector3, out: float) -> void:
	var normal := Vector3.BACK * out
	var pin := grip + Vector3.UP * 0.062
	ProcMesh.tube(hide, [pin + normal * 0.021, pin + normal * 0.046],
		[Vector2(0.076, 0.114), Vector2(0.063, 0.098)], 8)
	wood.set_color(Color("a56a3e"))
	ProcMesh.tube(wood, [pin + normal * 0.04, pin + normal * 0.08], [Vector2.ONE * 0.033, Vector2.ONE * 0.031], 9)
	_peg(wood, pin + normal * 0.08, out, 0.019)
	var path := PackedVector3Array()
	var radii := PackedVector2Array()
	for i in 17:
		var a := TAU * i / 16.0
		path.append(grip + normal * 0.073 + Vector3(sin(a) * 0.069, cos(a) * 0.085 - 0.002, 0))
		radii.append(Vector2.ONE * (0.014 - 0.004 * cos(a)))
	wood.set_color(Color("daa45e"))
	ProcMesh.tube(wood, path, radii, 7, normal, false)


static func _rosette(hide: SurfaceTool, wood: SurfaceTool, center: Vector3, scale: float) -> void:
	for i in 4:
		var a := TAU * i / 4.0
		var axis := Vector3(cos(a), sin(a), 0) * Vector3(0.21, 0.32, 0) * scale
		var cross_axis := Vector3.BACK.cross(axis).normalized() * 0.056 * scale
		var tip := center + axis
		var mid := center + axis * 0.36
		for sign_r: float in [-1, 1]:
			var p := mid + cross_axis * sign_r
			var path := PackedVector3Array([center, p, tip])
			ProcMesh.tube(hide, path, [Vector2.ONE * 0.018, Vector2.ONE * 0.022, Vector2.ONE * 0.004], 4, Vector3.BACK)
			wood.set_color(Color("d3a469"))
			for j in path.size():
				path[j].z += 0.004 if j == 2 else 0.015
			ProcMesh.tube(wood, path, [Vector2.ONE * 0.007, Vector2.ONE * 0.011, Vector2.ONE * 0.002], 5, Vector3.BACK)
	_peg(wood, center + Vector3.BACK * 0.018, 1, 0.034 * scale)


## Tabla de sección octogonal, con la veta en frame.x y el grueso en frame.z.
static func _board(st: SurfaceTool, center: Vector3, size: Vector3, frame: Basis, row: int, shift: float,
		tint := Color.WHITE) -> void:
	var h := size * 0.5
	var corners := Carpentry.section(h.y, h.z, minf(0.007, h.z * 0.45))
	var ends := [PackedVector3Array(), PackedVector3Array()]
	for j in corners.size():
		var base := ProcMesh.vertex_count(st)
		st.set_color(tint.darkened(0.15) if j % 2 == 0 else tint)
		for end in 2:
			var along := -h.x if end == 0 else h.x
			for i in [j, (j + 1) % corners.size()]:
				var c := corners[i]
				var p := center + frame * Vector3(along, c.x, c.y)
				if i == j:
					ends[end].append(p)
				var across := 0.5 + 0.46 * (c.y / h.z if j == 3 or j == 7 else c.x / h.y)
				ProcMesh.emit(st, Vector2(along / PHOTO_LENGTH + shift, (row + across) / PHOTO_ROWS), p)
		for i in [0, 2, 3, 0, 3, 1]:
			st.add_index(base + i)
	ProcMesh.fan(st, ends[0], false)
	ProcMesh.fan(st, ends[1], true)


static func _weathered_material(kind: StringName) -> Material:
	if kind != PLANK:
		return _material(kind)
	if not _materials.has(WEATHERED):
		var mat := ORMMaterial3D.new()
		mat.resource_name = String(WEATHERED)
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		mat.albedo_texture = preload("res://textures/build_materials/weathered_photo/weathered_photo_albedo.png")
		mat.orm_texture = preload("res://textures/build_materials/weathered_photo/weathered_photo_orm.png")
		mat.normal_enabled = true
		mat.normal_texture = preload("res://textures/build_materials/weathered_photo/weathered_photo_normal.png")
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		_materials[WEATHERED] = mat
	return _materials[WEATHERED]


static func _material(kind: StringName) -> Material:
	if not _materials.has(kind):
		if kind == PLANK:
			var mat := ORMMaterial3D.new()
			mat.resource_name = String(PLANK)
			mat.vertex_color_use_as_albedo = true
			mat.vertex_color_is_srgb = true
			mat.albedo_texture = preload("res://textures/build_materials/ship_planks/ship_planks_albedo.png")
			# Curtida, más apagada que la foto, como el casco de los barcos.
			mat.albedo_color = Color(0.82, 0.76, 0.70)
			mat.orm_texture = preload("res://textures/build_materials/ship_planks/ship_planks_orm.png")
			mat.normal_enabled = true
			mat.normal_texture = preload("res://textures/build_materials/ship_planks/ship_planks_normal.png")
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			_materials[kind] = mat
		elif kind == WeaponMeshes.RAWHIDE:
			_materials[kind] = Carpentry.leather_material(Color("48261b"))
		else:
			var mat := StandardMaterial3D.new()
			mat.vertex_color_use_as_albedo = true
			mat.vertex_color_is_srgb = true
			mat.roughness = 0.6
			_materials[kind] = mat
	return _materials[kind]
