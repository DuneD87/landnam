@tool
extends MeshInstance3D

## Bancada de tres tablas sobre dos patas reforzadas, con un travesaño abajo y las juntas
## atadas con tendón. Quien se sienta mira a -Z. La misma malla en el mundo, la vista previa y el icono.
const C := preload("res://scripts/items/prop_carpentry.gd")
static var _mesh: ArrayMesh

## Alto del asiento (m, sobre la cubierta), medio ancho y medio fondo del tablón.
const SEAT_HEIGHT := 0.48
const HALF_WIDTH := 0.55
const HALF_DEPTH := 0.17
const PLANK := 0.05
## Las tablas de las patas, a esta distancia del centro.
const LEG_X := 0.4


func _ready() -> void:
	mesh = make_mesh()


static func make_mesh() -> ArrayMesh:
	if _mesh != null:
		return _mesh
	var b := ProcMesh.Builder.new()
	var wood := b.st(WeaponMeshes.WOOD)
	var rope := b.st(WeaponMeshes.CORD)
	var hide := b.st(WeaponMeshes.LEATHER)
	var y := SEAT_HEIGHT - PLANK * 0.5
	for i in range(-1, 2):
		var z := i * HALF_DEPTH * 0.667
		C.beam(wood, Vector3(-HALF_WIDTH, y, z), Vector3(HALF_WIDTH, y, z),
			PLANK, 0.112, C.OAK.darkened(0.074 * (i + 1)))
	for side: float in [-1, 1]:
		var x := side * LEG_X
		C.beam(wood, Vector3(x, 0.03, -0.19), Vector3(x, 0.03, 0.19), 0.06, 0.117, C.WALNUT)
		C.beam(wood, Vector3(x, y - 0.05, -0.174), Vector3(x, y - 0.05, 0.174), 0.05, 0.101, C.WALNUT)
		for s: float in [-1, 1]:
			C.beam(wood, Vector3(x + side * 0.025, 0.042, s * 0.102), Vector3(x, y - 0.05, s * 0.076),
				0.072, 0.13, C.OAK)
			var dx := x + s * 0.014
			C.cord(rope, [Vector3(dx, 0.402, -0.155), Vector3(dx, 0.43, -0.18), Vector3(dx, 0.478, -0.177),
				Vector3(dx, 0.485, -0.16), Vector3(dx, 0.485, 0.16), Vector3(dx, 0.478, 0.177),
				Vector3(dx, 0.43, 0.18), Vector3(dx, 0.402, 0.155)], 0.008, Vector3.RIGHT)
		C.beam(wood, Vector3(x, 0.155, 0), Vector3(side * 0.218, 0.422, 0), 0.066, 0.073, C.WALNUT)
		C.rod(b.st(WeaponMeshes.BRONZE), Vector3(x, 0.14, 0.012), Vector3(side * 0.49, 0.14, 0.012), 0.027, 0.021)
	C.beam(wood, Vector3(-0.478, 0.14, 0.012), Vector3(0.478, 0.14, 0.012), 0.078, 0.084, C.OAK)
	C.beam(hide, Vector3(-0.281, SEAT_HEIGHT, 0), Vector3(0.281, SEAT_HEIGHT, 0), 0.018, 0.316, Color.WHITE)
	for s: float in [-1, 1]:
		for i in 12:
			var p := Vector3(s * 0.264, 0.489, -0.138 + i * 0.024)
			C.rod(rope, p, p + Vector3.BACK * 0.013, 0.0018, 0.0018)
	_mesh = b.commit(C.material, true)
	return _mesh
