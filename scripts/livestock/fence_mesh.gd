class_name FenceMesh
extends RefCounted

## La geometría de la cerca (Fence), la misma para la cerca puesta y para el fantasma del martillo
## (PlayerFencing): postes de tronco con corteza, varas atadas entre ellos y el portillo, un bastidor de
## tablas con su tranca en aspa. Las medidas y lo que cuesta cada parte también están aquí.
## Ver docs/livestock.md.

## El poste: lo que asoma del suelo, lo que se hunde y su radio abajo y arriba (m).
const POST_HEIGHT := 1.3
const POST_SINK := 0.3
const POST_RADIUS := Vector2(0.075, 0.06)
## Las varas: a qué alturas sobre el suelo, su radio y lo que cuelgan en medio de un tramo (m).
const RAILS: Array[float] = [0.35, 0.75, 1.15]
const RAIL_RADIUS := 0.035
const RAIL_SAG := 0.03
## Entre poste y poste (m): ni más cerca ni más lejos.
const MIN_SPAN := 1.0
const MAX_SPAN := 3.0
## La colisión de un tramo: desde COLLIDE_LOW por debajo del suelo hasta COLLIDE_HIGH por encima, de
## COLLIDE_THICK de grueso.
const COLLIDE_LOW := 0.4
const COLLIDE_HIGH := 1.3
const COLLIDE_THICK := 0.16
## El portillo: lo que queda libre junto a cada poste (m) y el grosor de sus tablas.
const GATE_GAP := 0.06
const GATE_PLANK := Vector2(0.11, 0.035)
## Lo que cuesta: un poste, las varas de un tramo y el portillo (que devuelve las varas del tramo).
const POST_COST := {&"wood_01": 1}
const RAIL_COST := {&"branch_01": 3, &"plant_fiber": 1}
const GATE_COST := {&"wood_01": 3, &"raw_hide": 1}


## Un poste con los pies en [foot] y la vertical [up] (en el marco de [builder]).
static func post(builder: ProcMesh.Builder, foot: Vector3, up: Vector3, seed_value := 0) -> void:
	var bark := builder.st(WeaponMeshes.BARK)
	var lean := _lean(up, seed_value)
	var points := PackedVector3Array([foot - up * POST_SINK, foot + lean * POST_HEIGHT * 0.5,
		foot + lean * POST_HEIGHT])
	ProcMesh.tube(bark, points, PackedVector2Array([Vector2.ONE * POST_RADIUS.x,
		Vector2.ONE * lerpf(POST_RADIUS.x, POST_RADIUS.y, 0.5), Vector2.ONE * POST_RADIUS.y]), 7,
		_side(up))
	# La testa, cortada a hacha: madera clara.
	var top := foot + lean * POST_HEIGHT
	ProcMesh.tube(builder.st(WeaponMeshes.WOOD), PackedVector3Array([top - lean * 0.01, top + lean * 0.012]),
		PackedVector2Array([Vector2.ONE * POST_RADIUS.y * 0.92, Vector2.ONE * POST_RADIUS.y * 0.6]), 7,
		_side(up))


## Las varas de un tramo, del poste con los pies en [a] (vertical [up_a]) al de [b], con las ataduras.
static func rails(builder: ProcMesh.Builder, a: Vector3, up_a: Vector3, b: Vector3, up_b: Vector3) -> void:
	var bark := builder.st(WeaponMeshes.BARK)
	var ties := builder.st(SurvivalMeshes.PLANT_FIBER)
	var along := (b - a)
	if along.length() < 0.05:
		return
	var dir := along.normalized()
	for k in RAILS.size():
		var height := RAILS[k]
		var start := a + up_a * height + dir * POST_RADIUS.x * 0.5
		var end := b + up_b * height - dir * POST_RADIUS.x * 0.5
		var points := PackedVector3Array()
		var radii := PackedVector2Array()
		for i in 5:
			var t := i / 4.0
			var sag := RAIL_SAG * 4.0 * t * (1.0 - t)
			points.append(start.lerp(end, t) - up_a.lerp(up_b, t) * sag)
			radii.append(Vector2.ONE * RAIL_RADIUS * (1.0 - 0.15 * t))
		ProcMesh.tube(bark, points, radii, 6, up_a)
		# Una atadura de fibra en cada punta.
		for end_point in [a + up_a * height, b + up_b * height]:
			ProcMesh.tube(ties, PackedVector3Array([end_point - up_a * 0.04, end_point + up_a * 0.04]),
				PackedVector2Array([Vector2.ONE * (POST_RADIUS.x + 0.012), Vector2.ONE * (POST_RADIUS.x + 0.012)]),
				8, _side(up_a), false)


## La hoja del portillo, en su propio marco: las bisagras en el origen, a lo largo de +X hasta [length],
## de pie en +Y.
static func gate_leaf(builder: ProcMesh.Builder, length: float) -> void:
	var wood := builder.st(WeaponMeshes.WOOD)
	var width := maxf(length - GATE_GAP * 2.0, 0.3)
	var x0 := GATE_GAP
	var x1 := GATE_GAP + width
	var low := RAILS[0] - 0.08
	var high := RAILS[RAILS.size() - 1] + 0.06
	# Las tablas, a la altura de las varas.
	for height in RAILS:
		ProcMesh.box(wood, Vector3((x0 + x1) * 0.5, height, 0.0), Vector3(width, GATE_PLANK.x, GATE_PLANK.y))
	# Los largueros de las puntas, por detrás.
	for x in [x0 + GATE_PLANK.x * 0.5, x1 - GATE_PLANK.x * 0.5]:
		ProcMesh.box(wood, Vector3(x, (low + high) * 0.5, -GATE_PLANK.y),
			Vector3(GATE_PLANK.x, high - low, GATE_PLANK.y))
	# La tranca en diagonal, de la bisagra de abajo a la punta de arriba.
	var from := Vector3(x0 + GATE_PLANK.x, low + 0.06, -GATE_PLANK.y)
	var to := Vector3(x1 - GATE_PLANK.x, high - 0.06, -GATE_PLANK.y)
	var run := to - from
	ProcMesh.box(wood, (from + to) * 0.5, Vector3(run.length(), GATE_PLANK.x * 0.8, GATE_PLANK.y),
		Basis(Vector3.BACK, atan2(run.y, run.x)))
	# Las bisagras de cuero, en el poste.
	var hide := builder.st(SurvivalMeshes.HIDE)
	for height in [RAILS[0], RAILS[RAILS.size() - 1]]:
		ProcMesh.box(hide, Vector3(x0 * 0.5 + 0.02, height, 0.0), Vector3(0.1, 0.07, GATE_PLANK.y + 0.02))


## Lo que mide la hoja del portillo entre los postes [a] y [b].
static func gate_length(a: Vector3, b: Vector3) -> float:
	return maxf(a.distance_to(b) - POST_RADIUS.x * 2.0, 0.3)


## La malla de lo que se construye ([builder]) con los materiales de los objetos. Los materiales se
## hacen una vez y se comparten (_material): cada uno genera sus texturas de ruido, y el fantasma del
## martillo se rehace al mover la mirada; haciéndolos cada vez, el juego bajaba a 30 fps.
static func commit(builder: ProcMesh.Builder) -> ArrayMesh:
	return builder.commit(_material)


static var _materials := {}


static func _material(kind: StringName) -> Material:
	if not _materials.has(kind):
		_materials[kind] = SurvivalMeshes.make_material(kind)
	return _materials[kind]


## Suma [b] a [a] (id → cuántos).
static func add_cost(a: Dictionary, b: Dictionary, times := 1) -> Dictionary:
	var out := a.duplicate()
	for id: StringName in b:
		out[id] = int(out.get(id, 0)) + int(b[id]) * times
	return out


## Un poco torcido, siempre igual para el mismo poste.
static func _lean(up: Vector3, seed_value: int) -> Vector3:
	if seed_value == 0:
		return up
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var side := _side(up).rotated(up, rng.randf() * TAU)
	return (up + side * rng.randf_range(0.0, 0.035)).normalized()


static func _side(up: Vector3) -> Vector3:
	var side := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT)
	return side.normalized()
