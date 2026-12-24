extends RefCounted

## El frío de un colono (Companion viviendo en la base). Cada CHECK s mira lo que siente: el clima, la hora
## y el tiempo del sitio (LocalClimate), lo calado que va, lo que abriga lo que lleva puesto (InsulationTrait), si está en una
## casa y el fuego que tiene cerca; y su calor (warmth: 1 templado, 0 helado) va hacia ahí. Con frío (cold)
## busca un fuego encendido (SettlerLeisure) y, si lo hay, deja la faena hasta entrar en calor; sin él sigue,
## a medio ritmo (pace) y sin recuperar vida. No muere de frío. Si en la base no queda leña, se avisa. Ver
## docs/villagers.md (El frío).

const Climate := preload("res://scripts/world/local_climate.gd")
const CHECK := 2.0
## Por debajo de COMFORT °C empieza a perder calor; a FREEZING, del todo (como el jugador, SurvivalNeeds).
const COMFORT := 10.0
const FREEZING := -12.0
## Mojado del todo: lo que enfría (°C) y la parte de la ropa que deja de abrigar. Lo que tarda en calarse
## bajo la lluvia fuerte y en secarse (s; al fuego, cuatro veces antes).
const WET_CHILL := 8.0
const WET_CLOTHES := 0.6
const SOAK_TIME := 90.0
const DRY_TIME := 240.0
## Una casa: hacia qué temperatura tira y cuánto.
const HOUSE := 12.0
const HOUSE_PULL := 0.55
## Un fuego en la misma casa caldea todo lo de dentro (parte de su calor).
const HOUSE_FIRE := 0.6
## Lo que tarda en enfriarse y en calentarse (s).
const COOL_TIME := 220.0
const WARM_TIME := 45.0
## Por debajo de COLD tiene frío; deja de tenerlo por encima de WARM.
const COLD := 0.4
const WARM := 0.85
const PACE := 0.6
const NOTIFY_EVERY := 420.0

static var _last_notice := -INF

var warmth := 1.0
var cold := false
## Lo que siente ahora (°C) y lo calado que va (0-1).
var felt := 18.0
var wet := 0.0

var _c: Companion
var _left := 0.0


func _init(companion: Companion) -> void:
	_c = companion
	_left = randf() * CHECK


func pace() -> float:
	return PACE if cold else 1.0


## Un paso, cerca del jugador ([near]) o lejos: de lejos no pasa frío (ni él ni su fuego se ven).
func tick(delta: float, near: bool) -> void:
	_left -= delta
	if _left > 0.0:
		return
	var span := CHECK - _left
	_left = CHECK
	if not near:
		warmth = 1.0
		wet = 0.0
		cold = false
		return
	felt = _felt(span)
	var want := clampf(inverse_lerp(FREEZING, COMFORT, felt), 0.0, 1.0)
	warmth = lerpf(warmth, want, 1.0 - exp(-span / (WARM_TIME if want > warmth else COOL_TIME)))
	var was := cold
	# Con frío ya, hasta entrar en calor de verdad (o hasta donde da de sí el sitio).
	cold = warmth < (maxf(COLD, minf(WARM, want - 0.05)) if cold else COLD)
	if cold and not was:
		_notice()


func _felt(span: float) -> float:
	var at := _c.global_position
	var house := House.containing(_c.get_tree(), at + _c.up_direction * 0.3)
	var out := outside()
	if house != null:
		out = lerpf(out, HOUSE, HOUSE_PULL)
	var heat := 0.0
	for node in _c.get_tree().get_nodes_in_group(Campfire.GROUP):
		var fire := node as Campfire
		if fire == null or not fire.lit or not fire.is_inside_tree() or fire.global_position.distance_to(at) > 25.0:
			continue
		var here := fire.heat_at(at)
		if house != null and house.contains(fire.global_position + _c.up_direction * 0.3):
			here = maxf(here, fire.heat_at(fire.global_position) * HOUSE_FIRE)
		heat = maxf(heat, here)
	var fall := _fall() if house == null else Vector2.ZERO
	if fall.x + fall.y > 0.02:
		wet = minf(wet + (fall.x + fall.y * 0.4) * span / SOAK_TIME, 1.0)
	else:
		wet = maxf(wet - span / DRY_TIME * (4.0 if heat > 2.0 else 1.0), 0.0)
	return out + insulation() * (1.0 - WET_CLOTHES * wet) - WET_CHILL * wet + heat


func _fall() -> Vector2:
	var weather := _c.get_tree().get_first_node_in_group("weather") as WeatherController
	return weather.get_local_precipitation() if weather != null else Vector2.ZERO


## La del aire libre donde está (°C).
func outside() -> float:
	var host: Node = _c._player.get("planet") if _c._player != null and is_instance_valid(_c._player) else null
	var planet := host.get("planet") as Planet if host != null else null
	return Climate.base(planet, _c.global_position - _c._terrain.global_position) + Climate.by_hour(_c.solar_hour()) \
		+ Climate.by_fall(_fall())


## Lo que abriga lo que lleva puesto (°C).
func insulation() -> float:
	var total := 0.0
	if _c.gear != null:
		for data: ItemData in _c.gear.worn().values():
			var trait_ := data.get_trait(InsulationTrait) as InsulationTrait
			if trait_ != null:
				total += trait_.warmth
	return total


## Con frío y sin fuego encendido en la base: se dice, una vez de tanto en tanto entre todos.
func _notice() -> void:
	if _c.life.fire() != null:
		return
	var now := SettlerWork._now()
	if now - _last_notice >= NOTIFY_EVERY:
		_last_notice = now
		_c.notify(_c.tr("SETTLER_COLD_NOTICE") % String(_c.resident.get("name", "")))
