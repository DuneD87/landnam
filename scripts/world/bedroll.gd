class_name Bedroll
extends PlacedStructure

## Lecho de fibras y pieles: E abre el descanso.
const GROUP := &"bedroll"
const ITEM_ID := &"bedroll"


func _ready() -> void:
	_enroll(GROUP, "bedroll")


func use(player: PlayerController) -> bool:
	player.survival.open_bedroll(self)
	return true


static func nearest(tree: SceneTree, position: Vector3) -> Bedroll:
	return closest(tree, GROUP, position, REACH) as Bedroll


static func find_by_id(tree: SceneTree, id: String) -> Bedroll:
	return with_id(tree, GROUP, id) as Bedroll


func respawn_transform() -> Transform3D:
	var frame := global_transform.orthonormalized()
	# Los pies por encima de la colisión del lecho, también en superficies planetarias inclinadas.
	frame.origin += frame.basis.y * 0.25
	return frame
