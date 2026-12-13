@tool
extends MeshInstance3D

## Bebedero: un dornajo bajo de tablas, calzado en dos traviesas y forrado de piel por dentro. A lo
## largo va X. La misma malla en el mundo y en la vista previa; el agua es aparte (WaterTrough).
const C := preload("res://scripts/items/prop_carpentry.gd")
static var _mesh: ArrayMesh

## Largo, ancho y alto por fuera (m), grueso de las tablas y altura del fondo por dentro.
const LENGTH := 1.3
const WIDTH := 0.56
const HEIGHT := 0.42
const PLANK := 0.05
const FLOOR := 0.12
## El forro: así de metido en la madera.
const LINING := 0.012


func _ready() -> void:
	mesh = make_mesh()


static func make_mesh() -> ArrayMesh:
	if _mesh != null:
		return _mesh
	var b := ProcMesh.Builder.new()
	var wood := b.st(WeaponMeshes.WOOD)
	var half := Vector2(LENGTH, WIDTH) * 0.5
	C.trough(b, half, FLOOR - PLANK, HEIGHT, PLANK)
	var hide := b.st(WeaponMeshes.LEATHER)
	var inside := inner()
	var y := (FLOOR + HEIGHT) * 0.5
	C.beam(hide, Vector3(-inside.x, FLOOR + LINING * 0.5, 0), Vector3(inside.x, FLOOR + LINING * 0.5, 0),
		LINING, inside.y * 2, Color.WHITE)
	for s: float in [-1, 1]:
		var x := s * (half.x - 0.13)
		C.beam(wood, Vector3(x, 0.04, -0.34), Vector3(x, 0.04, 0.34), 0.08, 0.137, C.WALNUT)
		var z := s * (inside.y + LINING * 0.5)
		C.beam(hide, Vector3(-inside.x, y, z), Vector3(inside.x, y, z), HEIGHT - FLOOR, LINING, Color.WHITE)
		x = s * (inside.x + LINING * 0.5)
		C.beam(hide, Vector3(x, y, -inside.y - LINING), Vector3(x, y, inside.y + LINING),
			HEIGHT - FLOOR, LINING, Color.WHITE)
		z = s * (half.y - PLANK * 0.5)
		C.beam(hide, Vector3(-half.x, HEIGHT, z), Vector3(half.x, HEIGHT, z), LINING * 2, PLANK + 0.036, Color.WHITE)
		for k in 27:
			var p := Vector3(-0.61 + k * 0.046, HEIGHT + LINING, z)
			C.rod(b.st(WeaponMeshes.CORD), p, p + Vector3(0.016, 0, 0), 0.0024, 0.0024)
	_mesh = b.commit(C.material, true)
	return _mesh


## El hueco de dentro: medio largo y medio ancho (m), y el alto del agua vacío y lleno.
static func inner() -> Vector2:
	return Vector2(LENGTH * 0.5 - PLANK - LINING, WIDTH * 0.5 - PLANK - LINING)


static func water_heights() -> Vector2:
	return Vector2(FLOOR + LINING + 0.01, HEIGHT - 0.05)
