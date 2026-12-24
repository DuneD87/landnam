class_name WaterTrough
extends PlacedStructure

## Lo que guarda agua en la base, en tragos, como los odres (SurvivalNeeds.water), hasta CAPACITY. Son dos
## objetos (item_id): el barril de agua (BARREL), del que beben los colonos (SettlerMeals) y no los animales,
## y el bebedero (ITEM_ID), el de los animales (FarmAnimal), del que los colonos solo beben si no hay agua en
## ningún barril. Lo llenan el jugador (E: vierte lo que llevan sus odres y,
## si no lleva nada, bebe de él: SurvivalActions.use_trough), el aguador (SettlerWater) y la lluvia
## (la nieve, a la mitad), pero solo cerca del jugador: el tiempo es el del sitio del jugador
## (WeatherController.get_local_precipitation), como el de los poblados. Al barril de dentro de una casa no
## le llueve. Lo que tiene se guarda con
## él. Ver docs/villagers.md.

signal level_changed

const GROUP := &"water_trough"
const ITEM_ID := &"water_trough"
const BARREL := &"water_barrel"
const CAPACITY := 60
## Lo que le echa la lluvia más fuerte (tragos por hora de juego); la nieve, la mitad. Solo a menos de
## RAIN_REACH m de la cámara; se mira cada RAIN_CHECK s. Con el día de una hora real (150 s la hora de
## juego), la lluvia fuerte lo llena de vacío en unos 40 s: llueve y se ve subir el agua.
const RAIN_SIPS_PER_HOUR := 240.0
const SNOW_SHARE := 0.5
const RAIN_REACH := 200.0
const RAIN_CHECK := 1.0
const VisualScript = preload("res://scripts/world/water_trough_visual.gd")
const FurnitureVisual := preload("res://scripts/world/furniture_visual.gd")

## Qué es: ITEM_ID o BARREL. Lo lee PlacedRemover para devolverlo.
@export var item_id: StringName = ITEM_ID

var water := 0:
	set(value):
		var clamped := clampi(value, 0, CAPACITY)
		if clamped == water:
			return
		water = clamped
		_update_surface()
		level_changed.emit()
var _surface: MeshInstance3D
var _rain := 0.0
var _rain_left := RAIN_CHECK


func _ready() -> void:
	_enroll(GROUP, String(item_id))
	_make_surface()
	_update_surface()


func use(player: PlayerController) -> bool:
	player.survival.use_trough(self)
	return true


func _process(delta: float) -> void:
	_rain_left -= delta
	if _rain_left > 0.0:
		return
	var span := RAIN_CHECK - _rain_left
	_rain_left = RAIN_CHECK
	if water >= CAPACITY:
		_rain = 0.0
		return
	var falling := _precipitation()
	if falling <= 0.0:
		return
	_rain += falling * RAIN_SIPS_PER_HOUR * WorldTime.hours_elapsed(span)
	if _rain >= 1.0:
		var sips := floori(_rain)
		_rain -= sips
		water += sips


## Si es el barril de la gente (los animales no beben de él).
func is_barrel() -> bool:
	return item_id == BARREL


## Lo que cabe aún (tragos).
func room() -> int:
	return CAPACITY - water


## Echa hasta [amount] tragos; devuelve los que caben.
func pour(amount: int) -> int:
	var added := mini(maxi(amount, 0), room())
	water += added
	return added


## Saca hasta [amount] tragos; devuelve los que había.
func take(amount: int) -> int:
	var taken := mini(maxi(amount, 0), water)
	water -= taken
	return taken


## Cuánto llueve (0-1) encima, si está cerca del jugador; la nieve cuenta SNOW_SHARE.
func _precipitation() -> float:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null or camera.global_position.distance_to(global_position) > RAIN_REACH:
		return 0.0
	var weather := get_tree().get_first_node_in_group("weather") as WeatherController
	if weather == null or (is_barrel() and House.containing(get_tree(), global_position + global_basis.y * 0.3) != null):
		return 0.0
	var local := weather.get_local_precipitation()
	return clampf(local.x + local.y * SNOW_SHARE, 0.0, 1.0)


static func nearest(tree: SceneTree, position: Vector3, reach := REACH) -> WaterTrough:
	return closest(tree, GROUP, position, reach) as WaterTrough


## Los barriles y los bebederos a menos de [reach] m de [at] (mundo), del más cercano a [from] al más lejano.
static func around(tree: SceneTree, at: Vector3, reach: float, from: Vector3) -> Array[WaterTrough]:
	var out: Array[WaterTrough] = []
	out.assign(within(tree, GROUP, at, reach, from))
	return out


## Lo mismo para los colonos: antes los barriles que los bebederos.
static func for_people(tree: SceneTree, at: Vector3, reach: float, from: Vector3) -> Array[WaterTrough]:
	var all := around(tree, at, reach, from)
	var out := all.filter(func(t: WaterTrough) -> bool: return t.is_barrel())
	out.append_array(all.filter(func(t: WaterTrough) -> bool: return not t.is_barrel()))
	return out


## Lo mismo para los animales: solo los bebederos.
static func for_animals(tree: SceneTree, at: Vector3, reach: float, from: Vector3) -> Array[WaterTrough]:
	return around(tree, at, reach, from).filter(func(t: WaterTrough) -> bool: return not t.is_barrel())


# --- El agua que se ve ----------------------------------------------------------------------------

func _make_surface() -> void:
	_surface = MeshInstance3D.new()
	_surface.name = "Water"
	var sheet: PrimitiveMesh
	if is_barrel():
		var disc := CylinderMesh.new()
		disc.top_radius = FurnitureVisual.CASK_INNER
		disc.bottom_radius = FurnitureVisual.CASK_INNER
		disc.height = 0.004
		disc.radial_segments = 24
		disc.rings = 0
		sheet = disc
	else:
		var plane := PlaneMesh.new()
		plane.size = VisualScript.inner() * 2.0
		sheet = plane
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.16, 0.27, 0.3, 0.82)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.roughness = 0.06
	material.metallic_specular = 0.6
	sheet.material = material
	_surface.mesh = sheet
	_surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_surface)


func _update_surface() -> void:
	if _surface == null:
		return
	_surface.visible = water > 0
	var heights := FurnitureVisual.CASK_WATER if is_barrel() else VisualScript.water_heights()
	_surface.position.y = lerpf(heights.x, heights.y, float(water) / CAPACITY)


# --- Guardado -------------------------------------------------------------------------------------

func get_save_data() -> Dictionary:
	var data := super()
	data["water"] = water
	return data


func restore_save_data(data: Dictionary) -> void:
	super(data)
	water = int(data.get("water", 0))
