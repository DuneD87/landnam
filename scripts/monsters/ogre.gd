class_name Ogre
extends Wraith

## El ogro de las cuevas (Pale Cave Ogre de Meshy): pálido, barrigón y dos veces y media más alto que un
## hombre (~4,4 m; hasta 2026-12-19 medía ~7 m y no cabía por todas las galerías). Sale con los trasgos, uno con algunos de sus grupos (WraithDirector y CaveMouthGoblins,
## OGRE_CHANCE): dentro del primer nivel de las cuevas y fuera, junto a las bocas. Va a pie (no trepa:
## climbs), no tiene la mirada ni ojos que brillen y el fuego no lo aparta; trasgos y ogro son aliados
## (allies): no se hieren con los barridos del otro.
##
## Lleva un arma de dos manos de las del juego (WEAPONS: hacha, martillo, maza, espadón o labrys), una al
## azar, a su escala: cuelga del esqueleto, que va escalado con el modelo, y se coloca cada fotograma en
## el puño derecho (_place_weapon, al actualizarse el esqueleto). El marco de agarre sale de los huesos de
## la mano en reposo (_grip_frame): el mango pasa por el puño del meñique al índice (+Y del arma, hacia la
## cabeza) y el filo mira a los nudillos (+Z). Los golpes los da el arma: sus ataques hieren con
## WEAPON_HEAD y WEAPON_MID (hit_point, puntos sobre el arma) y con el daño del arma (hit_kind: corte o
## golpe).
##
## Clips (models/monsters/ogre/ogre.glb, tools/monsters/blender/export_cave_mixamo.py): idle (de pie con
## las manos juntas, respirando), walk, run, smash (de arriba abajo, al suelo), hammer (martillazo por
## encima de la cabeza), spin (barrido girando), charge (embestida con la cabeza baja), hurt y death.

const OGRE_GROUP := &"ogre"
const OGRE_SCENE := "res://scenes/monsters/Ogre.tscn"
## Las armas que puede llevar (ItemData de dos manos).
const WEAPONS: Array[String] = [
	"res://data/items/Weapons/great_axe.tres",
	"res://data/items/Weapons/war_hammer.tres",
	"res://data/items/Weapons/stone_maul.tres",
	"res://data/items/Weapons/greatsword.tres",
	"res://data/items/Weapons/crescent_labrys.tres",
]
## Nombres de los puntos del arma que hieren (CreatureHit.bones), y dónde caen a lo largo de ella
## (fracción de su largo desde el agarre).
const WEAPON_HEAD := &"weapon_head"
const WEAPON_MID := &"weapon_mid"
const HEAD_AT := 0.85
const MID_AT := 0.5

## El hueso del puño que agarra el arma y los de la mano de los que sale el marco de agarre.
@export var weapon_bone := &"RightHand"
@export var grip_bones := PackedStringArray(["RightHandIndex1", "RightHandMiddle1", "RightHandPinky1",
	"RightHandThumb1"])

## Probabilidad de que un grupo de trasgos salga con un ogro (WraithDirector, CaveMouthGoblins).
const GROUP_CHANCE := 0.35
## Lo que necesita libre para salir: alto sobre el suelo y radio a su alrededor (m).
const ROOM_HEIGHT := 4.8
const ROOM_RADIUS := 0.9

## El arma que lleva (null si ninguna).
var weapon: ItemData
var _weapon_node: Node3D
var _weapon_skel: Skeleton3D
var _weapon_hand := -1
## El agarre en el marco del hueso de la mano, y el largo del arma desde él (m, a escala 1).
var _grip := Transform3D.IDENTITY
var _weapon_length := 1.0


func _ready() -> void:
	super._ready()
	add_to_group(OGRE_GROUP)
	if weapon == null:
		equip(load(WEAPONS[randi() % WEAPONS.size()]) as ItemData)


## Le pone [item] en las manos (quita la que llevara). null: sin arma.
func equip(item: ItemData) -> void:
	if _weapon_node != null:
		_weapon_node.queue_free()
		_weapon_node = null
	weapon = item
	_weapon_skel = get_skeleton()
	if item == null or item.scene_path == "" or _weapon_skel == null:
		return
	_weapon_hand = _weapon_skel.find_bone(weapon_bone)
	if _weapon_hand < 0:
		return
	_grip = _grip_frame(_weapon_skel)
	var scene := load(item.scene_path) as PackedScene
	if scene == null:
		return
	var model := scene.instantiate() as Node3D
	_weapon_node = Node3D.new()
	_weapon_node.name = "Weapon"
	_weapon_node.add_child(model)
	_weapon_skel.add_child(_weapon_node)
	_weapon_length = _length_of(model)
	if not _weapon_skel.skeleton_updated.is_connected(_place_weapon):
		_weapon_skel.skeleton_updated.connect(_place_weapon)
	_place_weapon()


## Si en [ground] cabe un ogro de pie: libre ROOM_HEIGHT m hacia [up] y ROOM_RADIUS m alrededor a
## media altura y abajo, sin roca en medio (capa WORLD).
static func has_room(space: PhysicsDirectSpaceState3D, ground: Vector3, up: Vector3, exclude: Array[RID] = []) -> bool:
	var probe := func(from: Vector3, to: Vector3) -> bool:
		var query := PhysicsRayQueryParameters3D.create(from, to, PhysicsLayers.WORLD)
		query.exclude = exclude
		return space.intersect_ray(query).is_empty()
	if not probe.call(ground + up * 0.3, ground + up * ROOM_HEIGHT):
		return false
	var side := up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	for height: float in [1.2, ROOM_HEIGHT * 0.55]:
		var center := ground + up * height
		for k in 6:
			if not probe.call(center, center + side.rotated(up, TAU * k / 6.0) * ROOM_RADIUS):
				return false
	return true


## Un punto del arma que hiere (CreatureAttackRunner, para los nombres de CreatureHit.bones que no son
## huesos), en mundo; INF si no es suyo o no lleva arma.
func hit_point(point: StringName) -> Vector3:
	if _weapon_node == null:
		return Vector3.INF
	match point:
		WEAPON_HEAD:
			return _weapon_node.global_transform * Vector3(0.0, _weapon_length * HEAD_AT, 0.0)
		WEAPON_MID:
			return _weapon_node.global_transform * Vector3(0.0, _weapon_length * MID_AT, 0.0)
	return Vector3.INF


## Cómo hiere [hit]: como el arma si golpea con ella; si no, como diga el ataque.
func hit_kind(hit: CreatureHit) -> ItemData.DamageKind:
	if weapon != null and (WEAPON_HEAD in hit.bones or WEAPON_MID in hit.bones):
		return weapon.damage_kind
	return hit.kind


## El arma al puño, con la pose del esqueleto ya puesta; a la escala del modelo (el esqueleto puede ir
## en otras unidades que el modelo).
func _place_weapon() -> void:
	# El aviso del esqueleto llega en diferido: puede pillarlo ya fuera del árbol (al cargar una partida).
	if _weapon_node == null or _weapon_skel == null or _weapon_hand < 0 or not is_inside_tree():
		return
	var hand := _weapon_skel.get_bone_global_pose(_weapon_hand)
	var grip := hand * _grip
	var skel_scale := _weapon_skel.global_basis.get_scale().x
	var k := npc_model.global_basis.get_scale().x / skel_scale if skel_scale > 1e-6 else 1.0
	_weapon_node.transform = Transform3D(grip.basis.orthonormalized() * Basis.from_scale(Vector3.ONE * k),
		grip.origin)


## El marco de agarre en el del hueso de la mano, sacado de los nudillos en reposo (sus posiciones bajo la
## mano no cambian con la pose): +Y del meñique al índice, +Z hacia los nudillos, el origen dentro del puño
## (delante de los nudillos del medio, hacia la palma).
func _grip_frame(skel: Skeleton3D) -> Transform3D:
	var inv := skel.get_bone_global_rest(_weapon_hand).affine_inverse()
	var at := {}
	for bone in grip_bones:
		var idx := skel.find_bone(bone)
		if idx < 0:
			return Transform3D.IDENTITY
		at[bone] = inv * skel.get_bone_global_rest(idx).origin
	var index: Vector3 = at[grip_bones[0]]
	var middle: Vector3 = at[grip_bones[1]]
	var pinky: Vector3 = at[grip_bones[2]]
	var thumb: Vector3 = at[grip_bones[3]]
	var length := middle.length()
	var y := (index - pinky).normalized()
	var z := (middle - y * middle.dot(y)).normalized()
	var x := y.cross(z)
	# La palma, hacia donde queda el pulgar fuera del plano de los nudillos.
	var palm := x if thumb.dot(x) > 0.0 else -x
	return Transform3D(Basis(x, y, z), middle + palm * length * 0.3 - z * length * 0.05)


## Lo que se alarga [node] por +Y desde su origen (el agarre), en su marco: el punto más alejado de sus
## mallas.
static func _length_of(node: Node3D) -> float:
	var top := 0.0
	for mesh_node in node.find_children("*", "MeshInstance3D", true, false):
		var mi := mesh_node as MeshInstance3D
		var xf := node.global_transform.affine_inverse() * mi.global_transform if mi.is_inside_tree() \
			else _relative(node, mi)
		var box := xf * mi.get_aabb()
		top = maxf(top, box.end.y)
	if node is MeshInstance3D:
		top = maxf(top, ((node as MeshInstance3D).transform * (node as MeshInstance3D).get_aabb()).end.y)
	return maxf(top, 0.3)


static func _relative(root: Node3D, node: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != root:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf
