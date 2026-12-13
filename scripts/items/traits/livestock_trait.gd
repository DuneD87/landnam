class_name LivestockTrait
extends ItemTrait

## Un animal de granja comprado (la cabra, la vaca, el ternero, el toro, el macho cabrío, la yegua, el semental,
## el potro): no se queda en el inventario; al entrar
## en el del jugador sale el animal (FarmAnimal) a su lado y lo sigue (Livestock). [species] es la
## entrada de FarmAnimal.SPECIES. Ver docs/livestock.md.

@export var species: StringName = &""


func describe() -> Array:
	var info: Dictionary = FarmAnimal.SPECIES.get(species, {})
	if info.is_empty():
		return []
	var out := []
	if float(info.milk) > 0.0:
		out.append(["TRAIT_MILK", tr("TRAIT_MILK_PER_DAY") % number(float(info.milk) * 100.0)])
	if info.has("mate"):
		out.append(["TRAIT_BREEDS_WITH", tr("LIVESTOCK_THE_" + String(info.mate).to_upper())])
	if info.has("grows_into"):
		out.append(["TRAIT_GROWS_UP", tr("TRAIT_DAYS") % number(float(info.grow_days))])
	if info.get("mount", false):
		out.append(["TRAIT_MOUNT", tr("TRAIT_MOUNT_SADDLE")])
	return out
