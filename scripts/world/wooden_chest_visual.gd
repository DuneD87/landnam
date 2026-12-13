@tool
extends MeshInstance3D

## Arcón de 1,13 × 0,55 × 0,66 m. La tapa arqueada y las correas comparten el
## mismo perfil. Una malla para los poblados, el cofre del jugador, la previa y el icono.
const Carpentry := preload("res://scripts/items/prop_carpentry.gd")
const LIGHT := Color("f6ddbc")
const DARK := Color("ad8271")
const SLATS := 8
const HALF_DEPTH := 0.309
static var _mesh: ArrayMesh


func _ready() -> void:
	mesh = make_mesh()


static func _material(kind: StringName) -> StandardMaterial3D:
	match kind:
		WeaponMeshes.WOOD:
			return WeaponMeshes.hewn_wood()
		WeaponMeshes.LEATHER:
			return Carpentry.leather_material(Color("642e20"))
		WeaponMeshes.CORD:
			return Carpentry.rope_material()
	return WeaponMeshes.make_material(kind)


static func make_mesh() -> ArrayMesh:
	if _mesh != null:
		return _mesh
	var builder := ProcMesh.Builder.new()
	var wood := builder.st(WeaponMeshes.WOOD)
	var bone := builder.st(WeaponMeshes.BONE)
	var cord := builder.st(WeaponMeshes.CORD)
	var hide := builder.st(WeaponMeshes.LEATHER)
	hide.set_color(Color.WHITE)
	# Patines, paredes de tres tablas y largueros de la base.
	for side: float in [-1, 1]:
		var x := 0.365 * side
		Carpentry.beam(wood, Vector3(x, 0.034, -0.326), Vector3(x, 0.034, 0.326), 0.068, 0.115, DARK)
		for row in 3:
			var y := 0.135 + row * 0.107
			var tint := LIGHT.darkened(0.075 * row)
			Carpentry.beam(wood, Vector3(-0.51, y, side * 0.269), Vector3(0.51, y, side * 0.269), 0.105, 0.064, tint)
			Carpentry.beam(wood, Vector3(side * 0.486, y, -0.257), Vector3(side * 0.486, y, 0.257), 0.105, 0.046, tint)
		for z in [-0.27, 0.27]:
			Carpentry.beam(wood, Vector3(side * 0.487, 0.06, z), Vector3(side * 0.487, 0.405, z), 0.067, 0.067, DARK)
		Carpentry.handle(cord, bone, side, 0.509, 0.307)
		_strap(hide, cord, bone, x)
	for y in [0.085, 0.384]:
		Carpentry.beam(wood, Vector3(-0.525, y, 0), Vector3(0.525, y, 0), 0.047, 0.608, DARK)
	# Tapa de duelas. El relleno por debajo del arco cierra las dos testas.
	for i in SLATS:
		var a := _profile(i)
		var b := _profile(i + 1)
		var mid := (a + b) * 0.5
		var axis := b - a
		var center := Vector3(0, mid.y - 0.027, mid.z)
		Carpentry.beam(wood, center - Vector3.RIGHT * 0.536, center + Vector3.RIGHT * 0.536,
			0.054, axis.length() - 0.001, LIGHT.darkened(0.035 * (i % 3)), atan2(-axis.y, axis.z))
		var h := mid.y - 0.445
		var core := Vector3(0, 0.404 + h * 0.5, mid.z)
		Carpentry.beam(wood, core - Vector3.RIGHT * 0.516, core + Vector3.RIGHT * 0.516, h, axis.z, DARK)
	# Lengüeta y pasador de hueso en el frente.
	Carpentry.beam(hide, Vector3(0, 0.218, 0.312), Vector3(0, 0.47, 0.312), 0.115, 0.022, Color.WHITE)
	for y in [0.247, 0.437]:
		Carpentry.rod(bone, Vector3(0, y, 0.319), Vector3(0, y, 0.331), 0.012, 0.009)
	for x in [-0.042, 0.042]:
		Carpentry.rod(cord, Vector3(x, 0.304, 0.312), Vector3(x, 0.355, 0.334), 0.014, 0.012)
	Carpentry.rod(bone, Vector3(-0.093, 0.33, 0.333), Vector3(0.091, 0.341, 0.333), 0.018, 0.012)
	_mesh = builder.commit(_material, true)
	return _mesh


static func _profile(i: int) -> Vector3:
	var t := 2.0 * i / SLATS - 1.0
	return Vector3(0.0, 0.535 - 0.065 * t * t, t * HALF_DEPTH)


static func _strap(hide: SurfaceTool, cord: SurfaceTool, bone: SurfaceTool, x: float) -> void:
	var rings := []
	var path := PackedVector3Array([Vector3(x, 0.083, -0.305), Vector3(x, 0.408, -0.311)])
	for i in SLATS + 1:
		path.append(_profile(i) + Vector3(x, 0.004, 0))
	path.append(Vector3(x, 0.408, 0.311))
	path.append(Vector3(x, 0.083, 0.305))
	# Sección rectangular perpendicular a la curva, con la costura siguiendo el lado exterior.
	for i in path.size():
		var normal := (path[mini(i + 1, path.size() - 1)] - path[maxi(i - 1, 0)]).cross(Vector3.RIGHT).normalized()
		var a := Vector3.RIGHT * 0.038
		var b := normal * 0.009
		var p := path[i]
		rings.append(PackedVector3Array([p - a - b, p + a - b, p + a + b, p - a + b]))
		if i == 0:
			continue
		var prev: PackedVector3Array = rings[i - 1]
		for edge in [2, 3]:
			var start := prev[edge].lerp(prev[5 - edge], 0.14)
			var end: Vector3 = rings[i][edge].lerp(rings[i][5 - edge], 0.14)
			var count := maxi(1, roundi(start.distance_to(end) / 0.04))
			for j in count:
				ProcMesh.tube(cord, [start.lerp(end, (j + 0.14) / count), start.lerp(end, (j + 0.84) / count)],
					[Vector2.ONE * 0.002, Vector2.ONE * 0.002], 4, Vector3.RIGHT, false, true)
	ProcMesh.set_flat(hide, true)
	ProcMesh.loft(hide, rings)
	for side: float in [-1, 1]:
		for y in [0.128, 0.346, 0.437]:
			Carpentry.rod(bone, Vector3(x, y, side * 0.309), Vector3(x, y, side * 0.327), 0.011, 0.008)
