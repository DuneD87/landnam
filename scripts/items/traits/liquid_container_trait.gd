class_name LiquidContainerTrait
extends ItemTrait

## Un recipiente (el cubo de ordeñar): lleva un líquido (Liquids) hasta lleno, en una parte de 0 a 1
## que es de ese objeto (InventoryItem.state: {"liquid", "fill"}); no se mezclan dos líquidos. Se llena
## ordeñando (FarmAnimal.milk) y se bebe a tragos desde la barra. Ver docs/livestock.md.

## Lo que acepta (vacío: cualquiera de Liquids).
@export var liquids: Array[StringName] = []


func describe() -> Array:
	var names: PackedStringArray = []
	for liquid in (liquids if not liquids.is_empty() else Liquids.DATA.keys()):
		names.append(Liquids.name_of(liquid))
	return [["TRAIT_CARRIES", ", ".join(names)]]


func accepts(liquid: StringName) -> bool:
	return Liquids.has(liquid) and (liquids.is_empty() or liquids.has(liquid))


## Lo lleno que está [item] (0..1).
static func fill_of(item: InventoryItem) -> float:
	return clampf(float(item.state.get("fill", 0.0)), 0.0, 1.0) if item != null else 0.0


## Lo que lleva [item] (&"" si está vacío).
static func liquid_of(item: InventoryItem) -> StringName:
	return StringName(item.state.get("liquid", "")) if fill_of(item) > 0.0 else &""


## Echa en [item] hasta [amount] (0..1) de [liquid]: lo que ha cabido. Nada si lleva otro líquido.
static func pour(item: InventoryItem, liquid: StringName, amount: float) -> float:
	var container := item.data.get_trait(LiquidContainerTrait) as LiquidContainerTrait if item != null else null
	if container == null or not container.accepts(liquid) or amount <= 0.0:
		return 0.0
	var have := liquid_of(item)
	if have != &"" and have != liquid:
		return 0.0
	var fill := fill_of(item)
	var added := minf(amount, 1.0 - fill)
	if added <= 0.0:
		return 0.0
	item.state = {"liquid": String(liquid), "fill": snappedf(fill + added, 0.001)}
	return added


## Saca de [item] hasta [amount]: lo que ha salido. Vacío, deja de llevar nada.
static func take(item: InventoryItem, amount: float) -> float:
	var fill := fill_of(item)
	var taken := minf(amount, fill)
	if taken <= 0.0:
		return 0.0
	var left := snappedf(fill - taken, 0.001)
	if left <= 0.0:
		item.state = {}
	else:
		item.state = {"liquid": item.state.get("liquid", ""), "fill": left}
	return taken


## El texto de lo que lleva (para la ficha y el hueco): «Leche · 60 %» o «Vacío».
static func contents_text(item: InventoryItem) -> String:
	var liquid := liquid_of(item)
	if liquid == &"":
		return TranslationServer.translate(&"LIQUID_EMPTY")
	return "%s · %d %%" % [Liquids.name_of(liquid), roundi(fill_of(item) * 100.0)]
