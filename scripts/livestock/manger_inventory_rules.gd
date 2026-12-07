class_name MangerInventoryRules
extends InventoryRules

## El pesebre (Storage del objeto FarmAnimal.MANGER): solo lo que comen los animales de la mano
## (LivestockActions.FEED: la cebada y las habas).
func accepts(_slot: int, data: ItemData) -> bool:
	return data != null and LivestockActions.FEED.has(data.id)
