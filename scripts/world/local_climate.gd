extends RefCounted

## La temperatura de un sitio del planeta (°C), para el jugador (SurvivalNeeds), los colonos (SettlerWarmth)
## y los poblados (SettlementVillage): la del clima, la hora y el tiempo.

const MILD := 18.0
const NIGHT := -6.0
const DAY := 3.0


## La del clima en [local] (respecto al centro del planeta), sin la hora ni el tiempo: sale del mismo frío
## que pone la nieve (latitud, altura y estación). La cota de nieve cae en torno a 0 °C.
static func base(planet: Planet, local: Vector3) -> float:
	if planet == null or not planet.climate.enabled:
		return MILD
	var cold := planet.climate.snow_coldness(local)
	return MILD if cold < -50.0 else 30.0 - cold * 0.8


## Lo que pone la hora solar [h]: de noche hiela, de día templa.
static func by_hour(h: float) -> float:
	var light := smoothstep(5.0, 8.0, h) * (1.0 - smoothstep(17.5, 20.5, h))
	return lerpf(NIGHT, DAY, light)


## Lo que enfría lo que cae (x: lluvia, y: nieve, 0-1).
static func by_fall(fall: Vector2) -> float:
	return -4.0 * fall.x - 5.0 * fall.y
