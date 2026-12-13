class_name ForgeVisual
extends Node3D

## Lo que se ve de la forja del broncista (la estación de armas y armaduras de la Edad del bronce):
## - un banco de madera largo con flejes de bronce (WorkshopMeshes);
## - encima, dos moldes de piedra, uno abierto con una espada recién colada, lingotes de bronce, un
##   crisol de barro con un poso de metal y, colgado delante, el martillo de piedra;
## - al lado, un tocón con una piedra de yunque y unas tenazas de madera verde apoyadas.
## Las piezas de Poly Haven (CC0) son las del banco de trabajo; la espada, los lingotes y el martillo,
## las mallas horneadas de sus objetos (si no están, no salen); lo demás sale de ProcMesh. El origen
## es el suelo, en el centro del banco, y el lado de trabajo mira a +Z. Lo usan Workstation y la vista
## previa al plantarla (SurvivalActions). Ver docs/items.md.

const STONE := preload("res://models/props/workbench/stone_01/stone_01_1k.gltf")
const SWORD := "res://data/items/meshes/weapons/bronze_sword.res"
const HAMMER := "res://data/items/meshes/weapons/stone_hammer_01.res"
const INGOT := "res://data/items/meshes/survival/bronze_ingot.res"
const TOP := 0.76
## Lo que ocupa el banco, para la colisión (Workstation.collision_size).
const SIZE := Vector3(1.46, 0.76, 0.5)
## El tocón del yunque: dónde, su radio y su alto.
const STUMP := Vector3(1.0, 0.0, 0.08)
const STUMP_RADIUS := 0.2
const STUMP_HEIGHT := 0.48

## Los moldes, el crisol, el tocón y las tenazas: se hace una vez y la comparten todas.
static var _props: ArrayMesh
static var _meshes := {}


## Conservar también las mallas horneadas. Si se suelta la última fragua,
## volver a cargar sus recursos regenera todas sus texturas de ruido.
static func warm_up() -> void:
	if _props != null:
		return
	_props = _build_props()
	ProcMesh.warm_textures(_props)
	for path in [SWORD, HAMMER, INGOT]:
		if ResourceLoader.exists(path):
			_meshes[path] = load(path)
			ProcMesh.warm_textures(_meshes[path])


func _ready() -> void:
	warm_up()
	var props := MeshInstance3D.new()
	props.mesh = _props
	add_child(props)
	# El yunque, en el tocón.
	var anvil := _mesh(STONE)
	if anvil != null:
		_add(anvil, Basis(Vector3.UP, 0.4).scaled(Vector3(1.7, 1.2, 1.7)), STUMP + Vector3.UP * STUMP_HEIGHT)
	# La pieza colada descansa en el molde y el martillo cuelga de dos espigas.
	var flat := Basis(Vector3.BACK, -PI * 0.5)
	_place(SWORD, flat, Vector3(-0.58, TOP + 0.056, 0.06))
	_place(HAMMER, Basis(Vector3.UP, PI * 0.5), Vector3(0.34, 0.183, 0.298))
	for ingot in [[Vector3(0.36, TOP, -0.1), 0.1], [Vector3(0.36, TOP, -0.16), -0.05],
			[Vector3(0.37, TOP + 0.025, -0.13), 1.5], [Vector3(STUMP.x + 0.06, STUMP_HEIGHT + 0.0, STUMP.z - 0.12), 0.6]]:
		_place(INGOT, Basis(Vector3.UP, ingot[1]), ingot[0])


## Los moldes de piedra (uno abierto, con la huella de la hoja; el otro, la tapa), el crisol de
## barro con su poso de bronce, el tocón y las tenazas.
static func _build_props() -> ArrayMesh:
	var b := ProcMesh.Builder.new()
	var stone := b.st(WeaponMeshes.STONE)
	WeaponMeshes.slab(stone, Vector3(-0.2, TOP + 0.025, 0.06), Vector3(0.92, 0.05, 0.17))
	WeaponMeshes.slab(stone, Vector3(-0.22, TOP + 0.02, -0.15), Vector3(0.9, 0.04, 0.15), Basis(Vector3.UP, 0.03))
	# El crisol: un cuenco de barro de paredes gruesas, tiznado, con el metal que se quedó en el fondo.
	var clay := b.st(FurnaceVisual.SOOT)
	ProcMesh.lathe(clay, [Vector2(0.0, TOP), Vector2(0.05, TOP + 0.002), Vector2(0.07, TOP + 0.03),
		Vector2(0.072, TOP + 0.08), Vector2(0.06, TOP + 0.085), Vector2(0.055, TOP + 0.04),
		Vector2(0.0, TOP + 0.035)], 14, Vector3(0.52, 0.0, 0.1))
	ProcMesh.lathe(b.st(WeaponMeshes.BRONZE), [Vector2(0.0, TOP + 0.042), Vector2(0.054, TOP + 0.042)], 14,
		Vector3(0.52, 0.0, 0.1))
	# El tocón: corteza alrededor y la madera del corte arriba.
	var bark := b.st(WeaponMeshes.BARK)
	ProcMesh.lathe(bark, [Vector2(STUMP_RADIUS * 1.2, -0.04), Vector2(STUMP_RADIUS * 1.08, 0.06),
		Vector2(STUMP_RADIUS, 0.2), Vector2(STUMP_RADIUS * 0.98, STUMP_HEIGHT - 0.01)], 16, STUMP, 1.0, 1.0)
	ProcMesh.lathe(b.st(WeaponMeshes.WOOD), [Vector2(STUMP_RADIUS * 0.98, STUMP_HEIGHT - 0.01),
		Vector2(STUMP_RADIUS * 0.9, STUMP_HEIGHT), Vector2(0.0, STUMP_HEIGHT + 0.004)], 16, STUMP)
	for y in [0.115, 0.411]:
		var radius := 0.213 if y < 0.2 else 0.202
		ProcMesh.lathe(b.st(WeaponMeshes.BRONZE), [Vector2(radius - 0.007, y - 0.017),
			Vector2(radius, y - 0.013), Vector2(radius, y + 0.013), Vector2(radius - 0.007, y + 0.017)], 16, STUMP)
	var wood := b.st(WeaponMeshes.WOOD)
	# Dos espigas en el frontal sostienen el martillo por la cabeza.
	for x in [0.289, 0.391]:
		ProcMesh.tube(wood, [Vector3(x, 0.666, 0.19), Vector3(x, 0.666, 0.342)],
			[Vector2.ONE * 0.015, Vector2.ONE * 0.013], 8)
	# Las tenazas descansan contra el tocón.
	var foot := STUMP + Vector3(0.05, 0.0, STUMP_RADIUS + 0.28)
	var lean := STUMP + Vector3(0.02, STUMP_HEIGHT - 0.04, STUMP_RADIUS + 0.02)
	for side in [-1.0, 1.0]:
		var spread := Vector3(side * 0.025, 0.0, 0.0)
		ProcMesh.tube(wood, PackedVector3Array([foot - spread * 1.6, (foot + lean) * 0.5, lean + spread * 1.8, lean + spread * 0.85 + Vector3.UP * 0.06]),
			PackedVector2Array([Vector2(0.011, 0.011), Vector2(0.012, 0.012), Vector2(0.017, 0.011), Vector2(0.009, 0.009)]), 8)
	var joint := (foot + lean) * 0.5
	ProcMesh.tube(b.st(WeaponMeshes.BRONZE), [joint - Vector3.BACK * 0.025, joint + Vector3.BACK * 0.025],
		[Vector2.ONE * 0.019, Vector2.ONE * 0.019], 10)
	return b.commit(_material)


static func _material(kind: StringName) -> StandardMaterial3D:
	if kind != WeaponMeshes.BARK:
		return FurnaceVisual.make_material(kind)
	var bark := StandardMaterial3D.new()
	bark.albedo_texture = load("res://textures/planet/vegetation/tree/trunk/bark_pine_albedo.jpg")
	bark.normal_enabled = true
	bark.normal_texture = load("res://textures/planet/vegetation/tree/trunk/bark_pine_normal.jpg")
	bark.roughness = 0.9
	bark.cull_mode = BaseMaterial3D.CULL_DISABLED
	return bark


## Pone la malla horneada de [path] con su origen en [at], si está.
func _place(path: String, basis: Basis, at: Vector3) -> void:
	if not _meshes.has(path):
		return
	var mi := MeshInstance3D.new()
	mi.mesh = _meshes[path]
	mi.transform = Transform3D(basis, at)
	add_child(mi)


## La primera malla de [scene].
func _mesh(scene: PackedScene) -> Mesh:
	var source: Node = scene.instantiate()
	var found: Mesh = null
	for child in source.find_children("*", "MeshInstance3D", true, false):
		found = (child as MeshInstance3D).mesh
		break
	source.free()
	return found


## [mesh] con el centro de su base en [at].
func _add(mesh: Mesh, basis: Basis, at: Vector3) -> void:
	var box := mesh.get_aabb()
	var base := Vector3(box.get_center().x, box.position.y, box.get_center().z)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.transform = Transform3D(basis, at - basis * base)
	add_child(mi)
