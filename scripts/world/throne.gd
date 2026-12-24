class_name Throne
extends PlacedStructure

## Trono del jefe: E lo usa (ThroneView): el jugador se sienta y, desde la vista de la base, manda a
## los colonos (SettlerWork) cuyas bases están a menos de MANAGE_RADIUS m.
## Ver docs/villagers.md.
const GROUP := &"throne"
const ITEM_ID := &"throne"
## Los colonos que se mandan desde aquí: los que tienen su base a menos de esto (m).
const MANAGE_RADIUS := 90.0
## Dónde quedan las caderas de quien se sienta (local: a la altura del asiento, algo detrás del centro).
const SEAT := Vector3(0.0, ThroneVisualScript.SEAT_HEIGHT + 0.08, -0.06)
## Delante del trono, donde se levanta (local).
const STAND := Vector3(0.0, 0.05, 0.85)
const ThroneVisualScript = preload("res://scripts/world/throne_visual.gd")


func _ready() -> void:
	_enroll(GROUP, "throne")


func use(player: PlayerController) -> bool:
	return player.throne_view.try_sit(self)


## El trono más cercano a [position] a menos de [reach] m (sin dar: al alcance de la mano), o null.
static func nearest(tree: SceneTree, position: Vector3, reach := REACH) -> Throne:
	return closest(tree, GROUP, position, reach) as Throne
