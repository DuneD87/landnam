class_name Workstation
extends PlacedStructure

## Estación de trabajo plantada en el suelo (el banco de trabajo de la Edad de piedra, la forja de la
## del bronce...). Quien esté cerca puede fabricar sus recetas (RecipeData.station = [item_id]), y E
## junto a ella abre la ventana de fabricar con ellas y nada más (InventoryUI.open_station). La
## planta SurvivalActions desde su objeto, que lleva CraftingStationTrait (era y alcance) y
## GroundPlaceableTrait. Se desmonta desde la ventana de fabricar y se guarda con la partida. Ver
## docs/items.md.

const GROUP := &"workstation"
## La hoguera encendida también es una estación (bebedizos, lo que se cuece): sus recetas llevan
## este id en RecipeData.station, se ven con «Recetas» en la hoguera y se hacen a su alcance
## (Campfire.REACH).
const CAMPFIRE := &"campfire"

## Id de su objeto: el que se planta, el que vuelve al desmontarla y el de sus recetas.
@export var item_id: StringName
## Lo que se ve (la misma escena que la vista previa al plantarla).
@export var visual: PackedScene
## Caja de colisión, apoyada en el suelo (m).
@export var collision_size := Vector3(1.2, 0.75, 0.5)


func _ready() -> void:
	_enroll(GROUP, item_id)
	if visual != null:
		add_child(visual.instantiate())
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = collision_size
	shape.shape = box
	shape.position.y = collision_size.y * 0.5
	body.add_child(shape)
	add_child(body)


func use(player: PlayerController) -> bool:
	return player.survival.open_workplace(self)


func display_name() -> String:
	return Recipes.station_name(item_id)


## Hasta dónde se pueden usar sus recetas (CraftingStationTrait.reach).
func reach() -> float:
	var data: ItemData = ItemCatalog.get_item(item_id)
	var station := data.get_trait(CraftingStationTrait) as CraftingStationTrait if data != null else null
	return station.reach if station != null else REACH


## La más cercana a [world_pos] a menos de [max_distance] (m), o null.
static func nearest(tree: SceneTree, world_pos: Vector3, max_distance: float = REACH) -> Workstation:
	return closest(tree, GROUP, world_pos, max_distance) as Workstation
