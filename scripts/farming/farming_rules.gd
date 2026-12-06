class_name FarmingRules
extends Resource

## Lo duro que es el campo (CropField): data/farming/farming_rules.tres. Por defecto nada se pierde: sin
## agua o fuera de temporada lo sembrado no avanza, pero tampoco se seca ni se hiela; las reglas
## duras se encienden aquí. Ver docs/farming.md.

const PATH := "res://data/farming/farming_rules.tres"

## Lo rápido que crece todo (1: los días de Crops.DATA).
@export var growth_speed := 1.0
## Lo que dura húmeda una celda regada (días de juego): mientras, crece.
@export var water_days := 1.25
## Lo que la riega la lluvia más fuerte por hora de juego (días de humedad); la nieve, la mitad.
## Solo cerca del jugador, como los bebederos: el tiempo es el de su sitio.
@export var rain_days_per_hour := 0.2
## Hasta cuánta humedad deja la lluvia (días).
@export var rain_cap_days := 1.5
## Duro: una helada (fuera de temporada, Crops.frozen) echa a perder lo que no está maduro.
@export var frost_spoils := false
## Duro: tantos días seguidos sin agua secan lo sembrado (si drought_kills).
@export var drought_kills := false
@export var drought_days := 3.0

static var _current: FarmingRules


static func current() -> FarmingRules:
	if _current == null:
		_current = load(PATH) as FarmingRules if ResourceLoader.exists(PATH) else null
		if _current == null:
			_current = FarmingRules.new()
	return _current
