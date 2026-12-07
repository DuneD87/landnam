class_name Liquids
extends RefCounted

## Lo que puede llevar un recipiente (LiquidContainerTrait), por id: su nombre y lo que da cada trago
## (SIP del recipiente lleno) a las necesidades, como un EdibleTrait. Ver docs/livestock.md.

const MILK := &"milk"

const DATA := {
	MILK: {"name": "LIQUID_MILK", "hunger": 0.05, "thirst": 0.08, "sanity": 0.01, "health": 1.0},
}
## Lo que se bebe de un trago (parte del recipiente lleno).
const SIP := 0.1

static var _sips := {}


static func has(liquid: StringName) -> bool:
	return DATA.has(liquid)


## El nombre traducido de [liquid].
static func name_of(liquid: StringName) -> String:
	return TranslationServer.translate(StringName(DATA[liquid].name)) if DATA.has(liquid) else ""


## Lo que da un trago de [liquid], para SurvivalNeeds.eat.
static func sip_of(liquid: StringName) -> EdibleTrait:
	if not DATA.has(liquid):
		return null
	if not _sips.has(liquid):
		var entry: Dictionary = DATA[liquid]
		var sip := EdibleTrait.new()
		sip.hunger = float(entry.get("hunger", 0.0))
		sip.thirst = float(entry.get("thirst", 0.0))
		sip.sanity = float(entry.get("sanity", 0.0))
		sip.health = float(entry.get("health", 0.0))
		_sips[liquid] = sip
	return _sips[liquid]
