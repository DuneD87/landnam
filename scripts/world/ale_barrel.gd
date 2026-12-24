extends PlacedStructure

## Barril de cerveza: con cebada y agua fermenta solo BREW_HOURS horas de juego (también mientras el jugador
## duerme) y da jarras. En una base la cebada y el agua las ponen los colonos de lo que sobra (BaseFires);
## el jugador, con E (use). Los colonos se sirven una jarra al atardecer (SettlerLeisure) y el jugador, una
## cuando quiera. Lo que tiene se guarda con él. Ver docs/villagers.md (Las veladas).

const GROUP := &"ale_barrel"
const ITEM_ID := &"ale_barrel"
const ALE := &"ale"
const BARLEY := &"barley"
## Jarras que caben, y las que salen de cada medida de cebada y agua.
const CAPACITY := 24
const PER_BARLEY := 2
const BARLEY_PER_SIP := 2
const BREW_HOURS := 12.0

var mugs := 0
## Las jarras que están fermentando y las horas que les quedan.
var brewing := 0
var hours_left := 0.0


func _ready() -> void:
	_enroll(GROUP, "ale_barrel")


func _process(delta: float) -> void:
	if brewing <= 0:
		return
	hours_left -= WorldTime.hours_elapsed(delta)
	if hours_left <= 0.0:
		mugs = mini(mugs + brewing, CAPACITY)
		brewing = 0
		hours_left = 0.0


## La cebada que admite ahora: ninguna mientras fermenta o le queda cerveza.
func wants_barley() -> int:
	return CAPACITY / PER_BARLEY if brewing <= 0 and mugs <= 0 else 0


## El agua (tragos) que hace falta para [barley] medidas.
static func water_for(barley: int) -> int:
	return ceili(float(barley) / BARLEY_PER_SIP)


## Pone a fermentar [barley] medidas (el agua, ya descontada: water_for).
func brew(barley: int) -> void:
	var amount := mini(barley, wants_barley())
	if amount > 0:
		brewing = amount * PER_BARLEY
		hours_left = BREW_HOURS


## Saca una jarra. Falso si no hay.
func take() -> bool:
	if mugs <= 0:
		return false
	mugs -= 1
	return true


## Lo usa el jugador: se lleva una jarra o, vacío, le echa la cebada del morral y el agua de sus odres.
func use(player: PlayerController) -> bool:
	var data := ItemCatalog.get_item(ALE)
	if mugs > 0:
		if player.inventory.add_item(data, 1) == 0:
			mugs -= 1
			AudioManager.play_ui(&"item_pickup")
			player.survival.notify(tr("ALE_TAKEN") % mugs)
		else:
			player.survival.notify(tr("ALE_NO_ROOM"))
		return true
	if brewing > 0:
		player.survival.notify(tr("ALE_BREWING") % [brewing, ceili(hours_left)])
		return true
	var barley := ItemCatalog.get_item(BARLEY)
	var amount := mini(player.inventory.get_item_count(barley), wants_barley())
	amount = mini(amount, player.needs.water * BARLEY_PER_SIP)
	if amount <= 0:
		player.survival.notify(tr("ALE_NEEDS"))
		return true
	player.inventory.remove_item(barley, amount)
	player.needs.water -= water_for(amount)
	brew(amount)
	AudioManager.play_ui(&"item_pickup")
	player.survival.notify(tr("ALE_BREWING") % [brewing, ceili(hours_left)])
	return true


func get_save_data() -> Dictionary:
	var data := super.get_save_data()
	data["mugs"] = mugs
	data["brewing"] = brewing
	data["hours"] = hours_left
	return data


func restore_save_data(data: Dictionary) -> void:
	super.restore_save_data(data)
	mugs = clampi(int(data.get("mugs", 0)), 0, CAPACITY)
	brewing = clampi(int(data.get("brewing", 0)), 0, CAPACITY)
	hours_left = maxf(float(data.get("hours", 0.0)), 0.0)
