class_name Crops
extends RefCounted

## Lo que se siembra en los campos (CropField): cebada, habas, nabos y lino. Cada uno con lo que se
## siembra (seed: un objeto con SeedTrait), los días de juego que tarda en granar con agua y en su
## temporada (days), hasta qué frío de la estación crece (max_chill, Seasons.chill: 0 pleno verano ..
## 1 pleno invierno; el nabo aguanta más), lo que da cada celda al cosecharla (yield: [id, mín, máx]),
## cuántas matas se ven por celda (plants: a lo largo del surco × surcos) y sus mallas del sotobosque
## (UnderstoryGeometry: tierna y madura). La cebada y las habas se siembran con su propio grano: lo que
## se siembra no se come. Ver docs/farming.md.
##
## El índice en LIST es también el «turno» del oficio de labrar (SettlerWork.shift): cada orden del trono
## siembra un cultivo.

const BARLEY := &"barley"
const BEAN := &"bean"
const TURNIP := &"turnip"
const FLAX := &"flax"
const LIST: Array[StringName] = [BARLEY, BEAN, TURNIP, FLAX]

const DATA := {
	BARLEY: {"seed": &"barley", "days": 4.0, "max_chill": 0.6, "yield": [[&"barley", 4, 6]],
		"plants": Vector2i(3, 2), "young": "barley_young", "young_from": 0.22, "ripe": "barley_ripe", "name": "CROP_BARLEY"},
	BEAN: {"seed": &"broad_bean", "days": 3.0, "max_chill": 0.55, "yield": [[&"broad_bean", 3, 5]],
		"plants": Vector2i(2, 2), "young": "bean_young", "young_from": 0.25, "ripe": "bean_ripe", "name": "CROP_BEAN"},
	TURNIP: {"seed": &"turnip_seed", "days": 3.0, "max_chill": 0.8,
		"yield": [[&"turnip", 3, 4], [&"turnip_seed", 1, 2]],
		"plants": Vector2i(2, 2), "young": "turnip_young", "young_from": 0.5, "ripe": "turnip_ripe", "name": "CROP_TURNIP"},
	FLAX: {"seed": &"flax_seed", "days": 4.0, "max_chill": 0.6,
		"yield": [[&"plant_fiber", 3, 5], [&"flax_seed", 1, 2]],
		"plants": Vector2i(3, 2), "young": "flax_young", "young_from": 0.22, "ripe": "flax_ripe", "name": "CROP_FLAX"},
}
## La malla de lo recién brotado, la misma para todos.
const SPROUT := "crop_sprout"
## Cómo se ve por lo crecido (0..1), creciendo sin saltos:
## - de 0 a SPROUT_AT, el brote (un tallito al sembrar, para que se vea dónde), de SOWN_SCALE a
##   SPROUT_TOP;
## - de SPROUT_AT a 1, la mata tierna, de "young_from" de su DATA (lo que mide el brote crecido) a 1;
## - en 1, la madura.
const SOWN_SCALE := 0.55
const SPROUT_TOP := 1.4
const SPROUT_AT := 0.15
## Lo que se va frenando antes de max_chill (de frío).
const CHILL_FADE := 0.15


static func has(crop: StringName) -> bool:
	return DATA.has(crop)


static func of(crop: StringName) -> Dictionary:
	return DATA.get(crop, {})


## El cultivo del turno [index] del oficio de labrar (&"" si no hay).
static func at(index: int) -> StringName:
	return LIST[index] if index >= 0 and index < LIST.size() else &""


static func index_of(crop: StringName) -> int:
	return LIST.find(crop)


## Lo que se siembra para [crop].
static func seed_of(crop: StringName) -> StringName:
	return StringName(of(crop).get("seed", &""))


## El cultivo que da la semilla [item_id] (&"" si no es semilla de nada).
static func crop_of_seed(item_id: StringName) -> StringName:
	for crop: StringName in LIST:
		if DATA[crop].seed == item_id:
			return crop
	return &""


## Lo que avanza [crop] con el frío de la estación [chill] (0..1): 1 en su temporada, 0 fuera.
static func season_factor(crop: StringName, chill: float) -> float:
	var limit := float(of(crop).get("max_chill", 0.6))
	return 1.0 - smoothstep(limit - CHILL_FADE, limit, chill)


## Si con ese frío está fuera de su temporada (para las heladas: FarmingRules.frost_spoils).
static func frozen(crop: StringName, chill: float) -> bool:
	return chill > float(of(crop).get("max_chill", 0.6)) + 0.1


## La malla del sotobosque que se ve con lo crecido [growth], y su escala; "" si no es un cultivo.
static func look(crop: StringName, growth: float) -> Array:
	var data := of(crop)
	if data.is_empty():
		return ["", 0.0]
	if growth < SPROUT_AT:
		return [SPROUT, lerpf(SOWN_SCALE, SPROUT_TOP, growth / SPROUT_AT)]
	if growth < 1.0:
		var t := (growth - SPROUT_AT) / (1.0 - SPROUT_AT)
		return [data.young, lerpf(float(data.get("young_from", 0.3)), 1.0, t)]
	return [data.ripe, 1.0]


## Lo que da cosechar una celda de [crop], sorteado con [rng]: [[id, cantidad]].
static func roll_yield(crop: StringName, rng: RandomNumberGenerator) -> Array:
	var out: Array = []
	for entry: Array in of(crop).get("yield", []):
		var count := rng.randi_range(int(entry[1]), int(entry[2]))
		if count > 0:
			out.append([StringName(entry[0]), count])
	return out
