extends RefCounted

## Lo que se conocen los colonos: cada uno guarda, por colono (su id), de 0 a 100. Sube charlando y
## compartiendo fuego, más en las veladas, y no baja. De amigos (FRIEND) en adelante se buscan para charlar
## y para sentarse, y si uno muere el otro lo echa de menos (hasta que vuelva: SettlementCompanions). Se guarda con el colono (SettlementCompanions). Ver
## docs/villagers.md (Las relaciones).

const MATE := 20.0
const FRIEND := 50.0
const CLOSE := 85.0
const MOST := 100.0
## Lo que sube una charla entera, un minuto al mismo fuego y uno de velada.
const CHAT := 4.0
const FIRE_MINUTE := 1.0
const EVENING_MINUTE := 3.0
## Lo que dura el luto (horas de juego).
const GRIEF_HOURS := 24.0

## id -> lo que se conocen.
var known := {}
## A quién llora y cuánto le queda (horas).
var mourned := ""
var grief := 0.0


func value(other: Companion) -> float:
	return float(known.get(id_of(other), 0.0))


func is_friend(other: Companion) -> bool:
	return value(other) >= FRIEND


## Pasan un rato juntos [a] y [b]: les sube a los dos.
static func share(a: Companion, b: Companion, amount: float) -> void:
	for pair: Array in [[a, b], [b, a]]:
		var bonds: RefCounted = (pair[0] as Companion).bonds
		var id := id_of(pair[1])
		if id != "":
			bonds.known[id] = minf(float(bonds.known.get(id, 0.0)) + amount, MOST)


## Cómo se llama lo que se conocen con [amount] (clave de traducción), o "" si apenas.
static func level(amount: float) -> String:
	if amount >= CLOSE:
		return "BOND_CLOSE"
	if amount >= FRIEND:
		return "BOND_FRIEND"
	return "BOND_MATE" if amount >= MATE else ""


## Los que mejor conoce de [others], del que más al que menos: [[Companion, cuánto]], desde MATE.
func best_of(others: Array[Companion]) -> Array:
	var out: Array = []
	for c in others:
		if is_instance_valid(c) and value(c) >= MATE:
			out.append([c, value(c)])
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[1] > b[1])
	return out


## Ha muerto [name]: si eran amigos, está de luto. Cierto si lo está.
func mourn(other: Companion) -> bool:
	if not is_friend(other):
		return false
	mourned = String(other.resident.get("name", ""))
	grief = GRIEF_HOURS
	return true


func tick(delta: float) -> void:
	if grief > 0.0:
		grief = maxf(grief - WorldTime.hours_elapsed(delta), 0.0)


func save_data() -> Dictionary:
	var out := {}
	if not known.is_empty():
		out.known = known.duplicate()
	if grief > 0.0:
		out.mourned = mourned
		out.grief = grief
	return out


func restore(data: Dictionary) -> void:
	known = {}
	var raw: Dictionary = data.get("known", {})
	for id in raw:
		known[String(id)] = clampf(float(raw[id]), 0.0, MOST)
	mourned = String(data.get("mourned", ""))
	grief = float(data.get("grief", 0.0))


static func id_of(c: Companion) -> String:
	return String(c.resident.get("id", ""))
