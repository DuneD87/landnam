@tool
extends MeshInstance3D

## Las mallas de los muebles (Furniture): el banco largo, la mesa de caballetes con sus dos bancos, el
## barril de cerveza, y lo que va en la mano en las veladas: la jarra y la lira. La misma malla en el mundo,
## en la vista previa, en los poblados (SettlementDecor) y en el icono.
const C := preload("res://scripts/items/prop_carpentry.gd")
const Village := preload("res://scripts/world/village_meshes.gd")

## El banco: medio largo, medio fondo y alto del asiento (m).
const BENCH := Vector3(0.85, 0.46, 0.17)
## La mesa: medio largo, alto y medio fondo del tablero; y a cuánto de su centro va cada banco.
const TABLE := Vector3(0.9, 0.76, 0.34)
const TABLE_BENCH_Z := 0.72
const BARREL := Vector2(0.3, 0.8)

@export var kind: StringName = &"long_bench"

static var _meshes := {}


func _ready() -> void:
	mesh = make_mesh(kind)


static func make_mesh(what: StringName) -> ArrayMesh:
	if _meshes.has(what):
		return _meshes[what]
	var b := ProcMesh.Builder.new()
	match what:
		&"long_table":
			_table(b)
			_bench(b, TABLE_BENCH_Z)
			_bench(b, -TABLE_BENCH_Z)
		&"ale_barrel":
			_barrel(b)
		&"ale":
			_mug(b)
		&"lyre":
			_lyre(b)
		_:
			_bench(b, 0.0)
	_meshes[what] = b.commit(_material, true)
	return _meshes[what]


static func _material(what: StringName) -> Material:
	return SurvivalMeshes.make_material(what) if what in [SurvivalMeshes.ANTLER, SurvivalMeshes.SINEW] else C.material(what)


## Dos tablas a lo largo sobre dos patas con zapata, unidas por un travesaño.
static func _bench(b: ProcMesh.Builder, z: float) -> void:
	var wood := b.st(WeaponMeshes.WOOD)
	var rope := b.st(WeaponMeshes.CORD)
	var y := BENCH.y - 0.028
	for s: float in [-1, 1]:
		C.beam(wood, Vector3(-BENCH.x, y, z + s * 0.085), Vector3(BENCH.x, y, z + s * 0.085), 0.056, 0.164,
			C.OAK.darkened(0.05 if s > 0.0 else 0.0))
	for side: float in [-1, 1]:
		var x := side * (BENCH.x - 0.2)
		C.beam(wood, Vector3(x, 0.03, z - 0.17), Vector3(x, 0.03, z + 0.17), 0.06, 0.09, C.WALNUT)
		C.beam(wood, Vector3(x, y - 0.052, z - 0.15), Vector3(x, y - 0.052, z + 0.15), 0.05, 0.09, C.WALNUT)
		for s: float in [-1, 1]:
			C.beam(wood, Vector3(x, 0.05, z + s * 0.1), Vector3(x, y - 0.05, z + s * 0.07), 0.07, 0.07, C.OAK)
		C.loop(rope, Vector3(x, 0.2, z), Vector3(0.05, 0, 0), Vector3(0, 0.05, 0), 0.008)
	C.beam(wood, Vector3(-BENCH.x + 0.12, 0.2, z), Vector3(BENCH.x - 0.12, 0.2, z), 0.06, 0.05, C.WALNUT)


static func _table(b: ProcMesh.Builder) -> void:
	var wood := b.st(WeaponMeshes.WOOD)
	var y := TABLE.y - 0.025
	for i in 4:
		var z := (i - 1.5) * 0.172
		C.beam(wood, Vector3(-TABLE.x, y, z), Vector3(TABLE.x, y, z), 0.05, 0.168, C.OAK.darkened(0.045 * (i % 3)))
	for side: float in [-1, 1]:
		var x := side * (TABLE.x - 0.22)
		C.beam(wood, Vector3(x, y - 0.055, -0.3), Vector3(x, y - 0.055, 0.3), 0.06, 0.08, C.WALNUT)
		# El caballete: dos patas en aspa abierta y su riostra.
		for s: float in [-1, 1]:
			C.beam(wood, Vector3(x, 0.02, s * 0.27), Vector3(x, y - 0.08, s * 0.12), 0.075, 0.075, C.OAK)
		C.beam(wood, Vector3(x, 0.26, -0.24), Vector3(x, 0.26, 0.24), 0.055, 0.05, C.WALNUT)
	C.beam(wood, Vector3(-TABLE.x + 0.14, 0.31, 0), Vector3(TABLE.x - 0.14, 0.31, 0), 0.075, 0.05, C.OAK)


## El barril de pie, con su espita y una jarra encima.
static func _barrel(b: ProcMesh.Builder) -> void:
	Village.barrel(b, BARREL)
	var turned := b.st(C.TURNED)
	C.rod(turned, Vector3(0, 0.2, 0.26), Vector3(0, 0.185, 0.4), 0.022, 0.017)
	C.rod(turned, Vector3(0, 0.17, 0.365), Vector3(0, 0.26, 0.365), 0.011, 0.014)
	_mug(b, Vector3(-0.09, BARREL.y + 0.042, -0.04))


## Una jarra de duelas con su asa y la espuma. En el puño: su centro en el origen, la boca hacia +Y.
static func _mug(b: ProcMesh.Builder, at := Vector3.ZERO) -> void:
	var turned := b.st(C.TURNED)
	ProcMesh.tube(turned, PackedVector3Array([at + Vector3(0, -0.055, 0), at + Vector3(0, -0.03, 0),
		at + Vector3(0, 0.05, 0)]), PackedVector2Array([Vector2.ONE * 0.04, Vector2.ONE * 0.038, Vector2.ONE * 0.036]),
		14, Vector3.RIGHT, true, true)
	for y: float in [-0.035, 0.03]:
		C.loop(b.st(WeaponMeshes.CORD), at + Vector3(0, y, 0), Vector3(0.04, 0, 0), Vector3(0, 0, 0.04), 0.004)
	var grip := PackedVector3Array()
	for i in 9:
		var a := PI * i / 8.0
		grip.append(at + Vector3(0.036 + 0.03 * sin(a), 0.032 * cos(a), 0))
	C.cord(turned, grip, 0.0065, Vector3.BACK)
	var foam := b.st(SurvivalMeshes.SINEW)
	ProcMesh.tube(foam, PackedVector3Array([at + Vector3(0, 0.046, 0), at + Vector3(0, 0.058, 0),
		at + Vector3(0, 0.063, 0)]), PackedVector2Array([Vector2.ONE * 0.033, Vector2.ONE * 0.031, Vector2.ONE * 0.015]),
		12, Vector3.RIGHT, true, true)


## La lira: caja de madera, dos brazos de asta, el yugo y seis cuerdas de tendón. Las cuerdas a lo largo de
## +Y y la cara con la que suena hacia +Z; el origen, en el centro de la caja.
static func _lyre(b: ProcMesh.Builder) -> void:
	var wood := b.st(WeaponMeshes.WOOD)
	var turned := b.st(C.TURNED)
	for i in 4:
		var x := (i - 1.5) * 0.052
		var half := 0.095 - 0.018 * absf(i - 1.5)
		C.beam(wood, Vector3(x, -half, 0), Vector3(x, half, 0), 0.05, 0.046, C.OAK.darkened(0.04 * (i % 2)))
	C.beam(wood, Vector3(-0.085, -0.045, 0.028), Vector3(0.085, -0.045, 0.028), 0.014, 0.014, C.WALNUT)
	var horn := b.st(SurvivalMeshes.ANTLER)
	for s: float in [-1, 1]:
		var arm := PackedVector3Array()
		var radii := PackedVector2Array()
		for i in 9:
			var t := i / 8.0
			arm.append(Vector3(s * (0.085 + 0.045 * sin(t * PI)), 0.06 + 0.29 * t, 0))
			radii.append(Vector2.ONE * lerpf(0.014, 0.009, t))
		ProcMesh.tube(horn, arm, radii, 8, Vector3.BACK, true, true)
	C.rod(turned, Vector3(-0.125, 0.335, 0), Vector3(0.125, 0.335, 0), 0.011, 0.011)
	var strings := b.st(SurvivalMeshes.SINEW)
	for i in 6:
		var x := (i - 2.5) * 0.02
		C.rod(strings, Vector3(x, -0.05, 0.035), Vector3(x * 1.3, 0.337, 0.012), 0.0014, 0.0014)
