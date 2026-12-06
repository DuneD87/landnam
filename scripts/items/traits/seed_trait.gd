class_name SeedTrait
extends ItemTrait

## Se siembra en la tierra arada (CropField): seleccionado en la barra, el clic siembra la celda que se
## mira (PlayerFarming.sow). [crop] es la entrada de Crops.DATA.

@export var crop: StringName = &""


func describe() -> Array:
	var data := Crops.of(crop)
	if data.is_empty():
		return []
	return [["TRAIT_SOWS", tr(String(data.name))], ["TRAIT_GROWS_IN", tr("TRAIT_DAYS") % number(float(data.days))]]
