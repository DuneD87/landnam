@tool
extends MeshInstance3D

## El pesebre del ganado: un cajón bajo de tablas sobre cuatro tacos y, encima, el enrejado de varas en V
## donde se echa el grano o la paja. A lo largo va X; de frente, Z. La misma malla en el mundo, en la
## vista previa y en el icono.
const C := preload("res://scripts/items/prop_carpentry.gd")
static var _mesh: ArrayMesh

## Largo, ancho y alto del cajón (m), grosor de sus tablas, y alto y vuelo del enrejado.
const LENGTH := 1.5
const WIDTH := 0.62
const BOX := 0.42
const PLANK := 0.04
const RACK := 0.5
const RACK_OUT := 0.14
const SLATS := 9


func _ready() -> void:
	mesh = make_mesh()


static func make_mesh() -> ArrayMesh:
	if _mesh != null:
		return _mesh
	var b := ProcMesh.Builder.new()
	var wood := b.st(WeaponMeshes.WOOD)
	var half := Vector2(LENGTH, WIDTH) * 0.5
	var rope := b.st(WeaponMeshes.CORD)
	var lip := 0.1 + BOX
	var top := lip + RACK
	C.trough(b, half, 0.1, lip, PLANK)
	for s: float in [-1, 1]:
		var z := s * (half.y + RACK_OUT)
		C.beam(wood, Vector3(-half.x, top, z), Vector3(half.x, top, z), 0.068, 0.069, C.OAK)
		for k in SLATS:
			var x := lerpf(-half.x + 0.083, half.x - 0.083, float(k) / (SLATS - 1))
			var base := Vector3(x, lip - 0.062, s * (half.y - 0.024))
			var end := Vector3(x, top + 0.05, z)
			if k == 0 or k == SLATS - 1:
				C.beam(wood, Vector3(x, 0, s * 0.246), Vector3(x, 0.102, s * 0.246), 0.136, 0.123, C.WALNUT)
				C.beam(wood, base, end, 0.063, 0.073, C.WALNUT)
				C.lash(rope, Vector3(x, top, z), 0.059)
			else:
				C.rod(b.st(C.TURNED), base, end, 0.021, 0.016)
				C.loop(rope, Vector3(x, top, z), Vector3.UP * 0.045, Vector3.BACK * 0.045, 0.008)
		var x := s * (half.x - 0.082)
		C.beam(wood, Vector3(x, top, -half.y - RACK_OUT), Vector3(x, top, half.y + RACK_OUT), 0.049, 0.057, C.WALNUT)
	_mesh = b.commit(C.material, true)
	return _mesh
