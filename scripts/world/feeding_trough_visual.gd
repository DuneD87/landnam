@tool
extends MeshInstance3D

## Comedero: un pesebre de tablones en V sobre cuatro patas, con los cabeceros cerrados y las juntas
## atadas con tendón. A lo largo va X; de frente, Z. La misma malla en el mundo y en la vista previa.
const C := preload("res://scripts/items/prop_carpentry.gd")
static var _mesh: ArrayMesh

## Largo (m), y alto y medio ancho del fondo y de la boca de la V.
const LENGTH := 1.2
const BOTTOM := 0.42
const TOP := 0.78
const HALF_BOTTOM := 0.06
const HALF_TOP := 0.3
const PLANK := 0.04
## Las patas, a esta distancia del centro a lo largo.
const LEG_X := 0.5


func _ready() -> void:
	mesh = make_mesh()


static func make_mesh() -> ArrayMesh:
	if _mesh != null:
		return _mesh
	var b := ProcMesh.Builder.new()
	var wood := b.st(WeaponMeshes.WOOD)
	var rope := b.st(WeaponMeshes.CORD)
	var half := LENGTH * 0.5
	C.beam(wood, Vector3(-half, BOTTOM - 0.018, 0), Vector3(half, BOTTOM - 0.018, 0),
		PLANK, HALF_BOTTOM * 2 + PLANK, C.WALNUT)
	for s: float in [-1, 1]:
		var a := Vector3(0, BOTTOM, s * HALF_BOTTOM)
		var top := Vector3(0, TOP, s * HALF_TOP)
		var run := top - a
		for i in 4:
			var mid := a.lerp(top, (i + 0.5) / 4.0)
			C.beam(wood, mid - Vector3.RIGHT * half, mid + Vector3.RIGHT * half,
				run.length() / 4 - 0.002, PLANK, C.OAK.darkened(i * 0.052), atan2(run.z, run.y))
			var x := s * (half - PLANK * 0.5)
			var z := absf(mid.z)
			C.beam(wood, Vector3(x, mid.y, -z), Vector3(x, mid.y, z), run.y / 4 - 0.002, PLANK, C.WALNUT)
		var edge := top + Vector3.BACK * s * 0.005
		C.beam(wood, edge - Vector3.RIGHT * half, edge + Vector3.RIGHT * half, 0.042, 0.071, C.WALNUT)
		for t: float in [-1, 1]:
			var x := s * LEG_X + t * 0.032
			C.beam(wood, Vector3(x, 0.018, t * 0.277), Vector3(x, TOP, -t * 0.34), 0.067, 0.064, C.OAK)
			var p := Vector3(x, TOP - 0.055, -t * 0.296)
			C.rod(b.st(WeaponMeshes.DARK_WOOD), p, p - Vector3.BACK * t * 0.047, 0.014, 0.012)
		C.lash(rope, Vector3(s * LEG_X, 0.36, 0), 0.082)
	C.beam(wood, Vector3(-0.585, 0.324, 0), Vector3(0.585, 0.324, 0), 0.065, 0.083, C.WALNUT)
	_mesh = b.commit(C.material, true)
	return _mesh
