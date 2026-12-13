@tool
extends MeshInstance3D

## Jergón de fibras sobre tablas, con piel, manta de listas y una cabecera enrollada.
## La misma malla se usa en el mundo, en la vista previa y en el icono.
const C := preload("res://scripts/items/prop_carpentry.gd")
static var _mesh: ArrayMesh


func _ready() -> void:
	mesh = make_mesh()


static func make_mesh() -> ArrayMesh:
	if _mesh != null:
		return _mesh
	var b := ProcMesh.Builder.new()
	var wood := b.st(WeaponMeshes.WOOD)
	var rope := b.st(WeaponMeshes.CORD)
	var hide := b.st(WeaponMeshes.LEATHER)
	var cloth := b.st(C.CLOTH)
	for s: float in [-1, 1]:
		var x := s * 0.377
		C.beam(wood, Vector3(x, 0.041, -1.02), Vector3(x, 0.041, 1.02), 0.082, 0.073, C.WALNUT)
		for t: float in [-1, 1]:
			C.loop(rope, Vector3(x, 0.064, t * 0.943), Vector3.UP * 0.053, Vector3.RIGHT * 0.055, 0.01)
	# Jergón acolchado con costura perimetral bajo la piel.
	for j in 17:
		var z := -0.924 + j * 0.1155
		var r := 0.413 + 0.009 * sin(2 * j)
		C.beam(wood, Vector3(-r, 0.074, z), Vector3(r, 0.074, z), 0.038, 0.109, C.OAK)
		cloth.set_color(Color("d7b584"))
		ProcMesh.tube(cloth, [Vector3(-r, 0.105, z), Vector3(0, 0.12, z), Vector3(r, 0.105, z)],
			[Vector2(0.038, 0.06), Vector2(0.036, 0.066), Vector2(0.038, 0.06)], 8, Vector3.UP, true, true)
	C.rug(b.st(C.FUR), Vector3(0, 0.182, 0.023), Vector2(0.445, 0.97), 0.107, Color("f6ce9e"))
	# Manta de listas doblada a los pies.
	ProcMesh.tube(cloth, [Vector3(-0.434, 0.136, 0.62), Vector3(-0.354, 0.193, 0.62),
		Vector3(0, 0.212, 0.62), Vector3(0.354, 0.193, 0.62), Vector3(0.434, 0.136, 0.62)],
		[Vector2(0.042, 0.145), Vector2(0.044, 0.161), Vector2(0.043, 0.166), Vector2(0.044, 0.161),
		Vector2(0.042, 0.145)], 12, Vector3.UP, true, true)
	for x in [-0.28, 0.28]:
		C.loop(rope, Vector3(x, 0.253, -0.784), Vector3.UP * 0.111, Vector3.BACK * 0.137, 0.011)
	ProcMesh.tube(hide, [Vector3(-0.38, 0.258, -0.784), Vector3(0, 0.25, -0.784), Vector3(0.38, 0.258, -0.784)],
		[Vector2(0.105, 0.13), Vector2(0.116, 0.141), Vector2(0.105, 0.13)], 16, Vector3.UP, true, true)
	for s: float in [-1, 1]:
		var path := PackedVector3Array()
		for i in 39:
			var a := TAU * i / 19.0
			var r := 0.014 + i * 0.0023
			path.append(Vector3(s * 0.381, 0.258 + r * cos(a), -0.784 + r * 1.21 * sin(a)))
		C.cord(rope, path, 0.006, Vector3.RIGHT)
	_mesh = b.commit(C.material, true)
	return _mesh
