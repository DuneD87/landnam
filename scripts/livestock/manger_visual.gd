@tool
extends MeshInstance3D

## El pesebre del ganado: un cajón bajo de tablas sobre cuatro tacos y, encima, el enrejado de varas en V
## donde se echa el grano o la paja. A lo largo va X; de frente, Z. La misma malla en el mundo, en la
## vista previa y en el icono.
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
	var builder := ProcMesh.Builder.new()
	var wood := builder.st(WeaponMeshes.WOOD)
	var bark := builder.st(WeaponMeshes.BARK)
	var half := Vector2(LENGTH, WIDTH) * 0.5
	var floor_y := 0.1
	# Los tacos y el fondo.
	for x in [-half.x + 0.12, half.x - 0.12]:
		for z in [-half.y + 0.1, half.y - 0.1]:
			ProcMesh.box(wood, Vector3(x, floor_y * 0.5, z), Vector3(0.1, floor_y, 0.1))
	ProcMesh.box(wood, Vector3(0.0, floor_y + PLANK * 0.5, 0.0), Vector3(LENGTH, PLANK, WIDTH))
	# Los costados, de dos tablas cada uno, y las testas.
	var boards := 2
	for side in [-1.0, 1.0]:
		for k in boards:
			var y0: float = floor_y + PLANK + (BOX - PLANK) * k / boards
			var h: float = (BOX - PLANK) / boards - 0.006
			ProcMesh.box(wood, Vector3(0.0, y0 + h * 0.5, side * (half.y - PLANK * 0.5)), Vector3(LENGTH, h, PLANK))
	for end in [-1.0, 1.0]:
		ProcMesh.box(wood, Vector3(end * (half.x - PLANK * 0.5), floor_y + PLANK + (BOX - PLANK) * 0.5, 0.0),
			Vector3(PLANK, BOX - PLANK, WIDTH - PLANK * 2.0))
	# El enrejado: dos largueros de rama por arriba, abiertos hacia fuera, y las varas que bajan al cajón.
	var top := floor_y + BOX + RACK
	for side in [-1.0, 1.0]:
		var z_top: float = side * (half.y + RACK_OUT)
		ProcMesh.tube(bark, PackedVector3Array([Vector3(-half.x, top, z_top), Vector3(half.x, top, z_top)]),
			PackedVector2Array([Vector2.ONE * 0.03, Vector2.ONE * 0.028]), 6, Vector3.UP)
		for k in SLATS:
			var x := lerpf(-half.x + 0.08, half.x - 0.08, float(k) / (SLATS - 1))
			ProcMesh.tube(bark, PackedVector3Array([Vector3(x, floor_y + BOX - 0.02, side * (half.y - PLANK * 1.5)),
				Vector3(x, top, z_top)]), PackedVector2Array([Vector2.ONE * 0.016, Vector2.ONE * 0.014]), 5)
	# Los postes de las testas que sostienen los largueros.
	for end in [-1.0, 1.0]:
		for side in [-1.0, 1.0]:
			ProcMesh.tube(bark, PackedVector3Array([Vector3(end * (half.x - 0.02), floor_y, side * (half.y - 0.03)),
				Vector3(end * (half.x - 0.02), top + 0.04, side * (half.y + RACK_OUT))]),
				PackedVector2Array([Vector2.ONE * 0.03, Vector2.ONE * 0.026]), 6)
	_mesh = builder.commit(SurvivalMeshes.make_material)
	return _mesh
