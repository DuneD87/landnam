@tool
extends MeshInstance3D

## Trono de madera tallada con asiento de tablas y respaldo alto entre
## dos postes rematados con astas, y pieles en el asiento y el respaldo. El frente mira a +Z (hacia
## donde mira quien se sienta). La misma malla se usa en el mundo, en la vista previa y en el icono.
const C := preload("res://scripts/items/prop_carpentry.gd")
static var _mesh: ArrayMesh

## Alto del asiento (m, sobre el suelo), y dónde se sienta (las caderas: Throne.SEAT).
const SEAT_HEIGHT := 0.5
const HALF_WIDTH := 0.36
const FRONT := 0.24
const BACK := -0.3
const ARM_HEIGHT := 0.76
const POST_HEIGHT := 1.7


func _ready() -> void:
	mesh = make_mesh()


static func make_mesh() -> ArrayMesh:
	if _mesh != null:
		return _mesh
	var b := ProcMesh.Builder.new()
	var wood := b.st(WeaponMeshes.WOOD)
	var gold := b.st(WeaponMeshes.BRONZE)
	var bone := b.st(WeaponMeshes.BONE)
	var fur := b.st(C.FUR)
	var leather := b.st(WeaponMeshes.LEATHER)
	for s: float in [-1, 1]:
		var x := HALF_WIDTH * s
		for z: float in [FRONT, BACK]:
			var height := POST_HEIGHT if z == BACK else ARM_HEIGHT
			C.beam(wood, Vector3(x, 0, z), Vector3(x, height, z), 0.122, 0.132, C.WALNUT)
			for y: float in [0.07, 0.41, height - 0.048]:
				C.beam(gold, Vector3(x, y - 0.022, z), Vector3(x, y + 0.022, z), 0.143, 0.153, Color.WHITE)
			C.rod(gold, Vector3(x, 0.41, z + 0.074), Vector3(x, 0.41, z + 0.088), 0.017, 0.012)
		C.beam(wood, Vector3(x, 0.19, BACK), Vector3(x, 0.19, FRONT), 0.083, 0.074, C.OAK)
		C.beam(wood, Vector3(x, ARM_HEIGHT, BACK), Vector3(x, ARM_HEIGHT, FRONT + 0.105), 0.101, 0.141, C.OAK)
		C.beam(leather, Vector3(x, ARM_HEIGHT + 0.023, -0.21), Vector3(x, ARM_HEIGHT + 0.023, 0.168),
			0.087, 0.149, Color.WHITE)
		C.rod(gold, Vector3(x, ARM_HEIGHT, 0.33), Vector3(x, ARM_HEIGHT, 0.365), 0.045, 0.034)
		C.rod(bone, Vector3(x, ARM_HEIGHT, 0.361), Vector3(x, ARM_HEIGHT, 0.38), 0.019, 0.012)
		# Talla de rombos en los montantes.
		for i in 4:
			var p := Vector3(x, 0.93 + i * 0.187, BACK + 0.066)
			for t: float in [-1, 1]:
				C.cord(gold, [p - Vector3.UP * 0.088, p + Vector3.RIGHT * t * 0.043, p + Vector3.UP * 0.088],
					0.009, Vector3.BACK)
			C.rod(bone, p, p + Vector3.BACK * 0.014, 0.015, 0.011)
		var root := Vector3(x, POST_HEIGHT - 0.046, BACK)
		_antler(bone, root, s)
		C.rod(gold, root, root + Vector3.UP * 0.077, 0.073, 0.058)
	# Respaldo escalonado y corona con un sol de ocho puntas.
	for i in range(-3, 4):
		var x := i * 0.091
		C.beam(wood, Vector3(x, 0.44, BACK), Vector3(x, 1.886 - absi(i) * 0.078, BACK),
			0.09, 0.083, C.OAK.darkened(0.065 * absi(i)))
	for y in [0.43, 0.92, 1.48]:
		C.beam(wood, Vector3(-HALF_WIDTH, y, BACK - 0.054), Vector3(HALF_WIDTH, y, BACK - 0.054),
			0.095, 0.066, C.WALNUT)
	for s: float in [-1, 1]:
		C.beam(wood, Vector3(s * 0.387, 1.59, BACK + 0.061), Vector3(0, 1.89, BACK + 0.061),
			0.082, 0.076, C.WALNUT)
	var hub := Vector3(0, 1.545, BACK + 0.054)
	C.rod(leather, hub - Vector3.BACK * 0.02, hub + Vector3.BACK * 0.021, 0.168, 0.163)
	for j in 8:
		var a := TAU * j / 8.0
		var axis := Vector3(cos(a), sin(a), 0)
		var p := hub + Vector3.BACK * 0.025
		C.rod(gold, p + axis * 0.045, p + axis * 0.15, 0.028, 0.004)
	C.rod(gold, hub, hub + Vector3.BACK * 0.057, 0.078, 0.05)
	C.rod(bone, hub + Vector3.BACK * 0.055, hub + Vector3.BACK * 0.071, 0.032, 0.022)
	for k in 5:
		var z := BACK + 0.077 + k * 0.116
		C.beam(wood, Vector3(-0.38, SEAT_HEIGHT - 0.037, z), Vector3(0.38, SEAT_HEIGHT - 0.037, z),
			0.075, 0.115, C.OAK)
	C.rug(fur, Vector3(0, SEAT_HEIGHT + 0.029, 0.038), Vector2(0.31, 0.286), 0.142, Color("f6dcaf"))
	# Piel del respaldo sujeta por dos botones.
	for j in 17:
		for i in 13:
			var u := (i - 6) / 6.0
			var t := j / 16.0
			var p := Vector3(u * (0.279 + 0.018 * sin(j * 2 + u)), 0.49 + 0.835 * t + 0.019 * cos(i * 3),
				BACK + 0.092 - u * u * 0.036 + 0.01 * sin(13 * u + 2 * t))
			fur.set_color(Color("794332").lerp(Color("f3d09a"), absf(u)))
			var n := ProcMesh.vertex_count(fur)
			ProcMesh.emit(fur, Vector2(u * 0.5 + 0.5, 1 - t), p)
			if i > 0 and j > 0:
				for offset in [-14, -13, 0, -14, 0, -1]:
					fur.add_index(n + offset)
	for s: float in [-1, 1]:
		var pin := Vector3(s * 0.227, 1.267, BACK)
		C.rod(gold, pin, pin + Vector3.BACK * 0.104, 0.033, 0.021)
	_mesh = b.commit(C.material, true)
	return _mesh


static func _antler(st: SurfaceTool, root: Vector3, s: float) -> void:
	var path := PackedVector3Array([root, root + Vector3(s * 0.028, 0.139, 0), root + Vector3(s * 0.129, 0.208, 0.02),
		root + Vector3(s * 0.253, 0.252, 0.06), root + Vector3(s * 0.358, 0.341, 0.076),
		root + Vector3(s * 0.407, 0.466, 0.04)])
	ProcMesh.tube(st, path, [Vector2.ONE * 0.047, Vector2.ONE * 0.038, Vector2.ONE * 0.032, Vector2.ONE * 0.024,
		Vector2.ONE * 0.016, Vector2.ONE * 0.003], 9, Vector3.BACK, true, true)
	for i in range(1, 5):
		var mid := path[i] + Vector3(-s * 0.023, 0.073, 0.04)
		var tip := mid + Vector3(s * 0.015, 0.144 - i * 0.018, 0.003)
		ProcMesh.tube(st, [path[i], mid, tip], [Vector2.ONE * 0.022, Vector2.ONE * 0.014, Vector2.ONE * 0.002],
			7, Vector3.BACK, true, true)
