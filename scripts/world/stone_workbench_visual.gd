class_name StoneWorkbenchVisual
extends Node3D

## El banco, la piel y los útiles de talla se hornean juntos (WorkshopMeshes). Se añaden
## las piezas de Poly Haven (CC0) Stone 01, Namaqualand Stones 01 y Wooden Bowl 02.
## El origen es el suelo, en el centro, y el lado de trabajo mira a +Z. Lo usan Workstation y la
## vista previa al plantarlo (SurvivalActions). Ver docs/items.md.

## Piedra clara al pie del banco.
const STONE := preload("res://models/props/workbench/stone_01/stone_01_1k.gltf")
## Cinco piedras sueltas: el percutor y las lascas.
const PEBBLES := preload("res://models/props/workbench/namaqualand_stones_01/namaqualand_stones_01_1k.gltf")
const BOWL := preload("res://models/props/workbench/wooden_bowl_02/wooden_bowl_02_1k.gltf")
## Altura del tablero (m, ya escalado).
const TOP := 0.76
## Lo que ocupa, para la colisión (Workstation.collision_size).
const SIZE := Vector3(1.24, 0.76, 0.5)

## Lo que va encima y al pie: [modelo, malla (lo que acaba su nombre; "" = la única), dónde va el
## centro de su base, giro sobre la vertical (grados), escala].
var PIECES := [
	[PEBBLES, "_d", Vector3(-0.28, TOP + 0.101, 0.0), 20.0, 0.86],
	[PEBBLES, "_e", Vector3(0.0, TOP - 0.004, 0.12), 35.0, 0.85],
	[PEBBLES, "_a", Vector3(-0.08, TOP + 0.001, -0.115), -40.0, 0.7],
	[PEBBLES, "_c", Vector3(0.12, TOP - 0.003, -0.12), 70.0, 0.6],
	[BOWL, "", Vector3(0.417, TOP - 0.002, -0.065), 0.0, 1.25],
	[PEBBLES, "_b", Vector3(-0.76, -0.02, 0.16), 15.0, 1.0],
	[STONE, "", Vector3(-0.55, -0.02, 0.4), 120.0, 1.3],
]


func _ready() -> void:
	for piece in PIECES:
		var mesh := _mesh(piece[0], piece[1])
		if mesh != null:
			var basis := Basis(Vector3.UP, deg_to_rad(piece[3])).scaled(Vector3.ONE * float(piece[4]))
			_add(mesh, basis, piece[2])


## La malla de [scene] cuyo nombre acaba en [suffix] (o la primera).
func _mesh(scene: PackedScene, suffix: String) -> Mesh:
	var source: Node = scene.instantiate()
	var found: Mesh = null
	for child in source.find_children("*", "MeshInstance3D", true, false):
		if suffix == "" or String(child.name).ends_with(suffix):
			found = (child as MeshInstance3D).mesh
			break
	source.free()
	return found


## [mesh] con el centro de su base en [at] (las piezas de un mismo modelo no están en su origen).
func _add(mesh: Mesh, basis: Basis, at: Vector3) -> void:
	var box := mesh.get_aabb()
	var base := Vector3(box.get_center().x, box.position.y, box.get_center().z)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.transform = Transform3D(basis, at - basis * base)
	add_child(mi)
