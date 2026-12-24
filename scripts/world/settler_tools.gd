class_name SettlerTools extends RefCounted

## Las herramientas de los oficios de los colonos: qué pide cada oficio (KINDS, kinds_for), si algo del
## morral vale (fits), el cofre de herramientas de la base (los Storage marcados con TOOL_CHEST en
## «Para colonos»; sin ninguno, cualquier cofre de la base que acepte de todo) y los pedidos: lo que un
## colono no tiene ni encuentra se apunta aquí (request) para que lo haga el herrero (SettlerSmith) o,
## sin herrero, para pedírselo al jugador (SettlerDuties). El arma vale también un arco con flechas. El
## cazador coge además del cofre un cuchillo de despellejar y un arco, si los hay (extras_for, wants_bow,
## find_bow), y con arco y sin flechas las pide (lacks_arrows). Ver docs/villagers.md (La jornada).

## La marca del cofre de herramientas (Storage.jobs).
const TOOL_CHEST := &"tools"
## Las flechas: se piden como una herramienta, pero no lo son (is_tool): nadie las deja en el cofre.
const ARROW_KIND := &"arrows"
## Cada clase de herramienta: lo que se hace para ella (el herrero, con su receta), su nombre y cuántas
## veces hace la receta de una sentada (batch; sin él, una).
const KINDS := {
	&"axe": {"item": &"stone_axe_01", "name": "SETTLER_TOOL_AXE"},
	&"pick": {"item": &"stone_pickaxe_01", "name": "SETTLER_TOOL_PICK"},
	&"hammer": {"item": &"stone_hammer_01", "name": "SETTLER_TOOL_HAMMER"},
	&"hoe": {"item": &"stone_hoe_01", "name": "SETTLER_TOOL_HOE"},
	&"rod": {"item": &"fishing_rod", "name": "SETTLER_TOOL_ROD"},
	&"skin": {"item": &"waterskin", "name": "SETTLER_TOOL_SKIN"},
	&"weapon": {"item": &"flint_spear", "name": "SETTLER_TOOL_WEAPON"},
	&"knife": {"item": &"flint_knife", "name": "SETTLER_TOOL_KNIFE"},
	ARROW_KIND: {"item": &"arrow", "name": "SETTLER_TOOL_ARROWS", "batch": 5},
}

## Las flechas que coge el cazador del cofre de herramientas con el arco (o hasta tener tantas).
const ARROWS := 30
## Lo que pesa para el cazador que un arma lo sea de verdad y no una herramienta (swap).
const PROPER_WEAPON := 1000.0

## Los pedidos: instance_id del colono -> {"who": Companion, "kind"}.
static var _requests := {}


## Lo que necesita el oficio [job] para trabajar.
static func kinds_for(job: SettlerWork.Job) -> Array[StringName]:
	match job:
		SettlerWork.Job.FELL:
			return [&"axe"]
		SettlerWork.Job.MINE, SettlerWork.Job.DIG:
			return [&"pick"]
		SettlerWork.Job.CLEAR:
			return [&"axe", &"pick"]
		SettlerWork.Job.BUILD:
			return [&"hammer"]
		SettlerWork.Job.HUNT, SettlerWork.Job.GUARD:
			return [&"weapon"]
		SettlerWork.Job.FISH:
			return [&"rod"]
		SettlerWork.Job.WATER:
			return [&"skin"]
		SettlerWork.Job.FARM:
			return [&"hoe"]
	return []


## Lo que se queda en el morral con el oficio [job] aunque no le haga falta para empezar (el labrador
## riega con odres).
static func keeps_for(job: SettlerWork.Job) -> Array[StringName]:
	var out := kinds_for(job)
	out.append_array(extras_for(job))
	# El constructor abre con pico el terreno de las obras de muralla (SettlerBuild).
	if job == SettlerWork.Job.BUILD:
		out.append(&"pick")
	return out


## Lo que coge del cofre de herramientas si lo hay, sin pedirlo ni pararse por ello: el odre con el que
## riega el labrador y el cuchillo con el que despelleja el cazador.
static func extras_for(job: SettlerWork.Job) -> Array[StringName]:
	if job == SettlerWork.Job.FARM:
		return [&"skin"]
	if job == SettlerWork.Job.HUNT:
		return [&"knife"]
	return []


## Si [data] vale como herramienta de clase [kind].
static func fits(kind: StringName, data: ItemData) -> bool:
	if data == null:
		return false
	match kind:
		&"axe":
			return TreeFelling.fells(data)
		&"pick":
			return RockMining.mines(data)
		&"hammer":
			return data.tool_type == ItemData.ToolType.HAMMER
		&"hoe":
			return TerrainLeveling.levels(data)
		&"rod":
			return data.get_trait(FishingRodTrait) != null
		&"skin":
			return data.get_trait(WaterContainerTrait) != null
		&"weapon":
			return CompanionHands.strikes_with(data)
		&"knife":
			return data.get_trait(SkinningTrait) != null
		ARROW_KIND:
			return data.id == KINDS[ARROW_KIND].item
	return false


## Si [data] es herramienta de alguna clase.
static func is_tool(data: ItemData) -> bool:
	for kind: StringName in KINDS:
		if kind != ARROW_KIND and fits(kind, data):
			return true
	return false


static func has(c: Companion, kind: StringName) -> bool:
	# Para pelear vale también un arco con flechas.
	if kind == &"weapon" and c.bow.can_shoot():
		return true
	if kind == ARROW_KIND:
		return c.bow.can_shoot()
	for item in c.pack.get_all_items():
		if item != null and fits(kind, item.data):
			return true
	return false


## Lo que le falta a [c] para el oficio [job].
static func missing(c: Companion, job: SettlerWork.Job) -> Array[StringName]:
	var out: Array[StringName] = []
	for kind in kinds_for(job):
		if not has(c, kind):
			out.append(kind)
	# El constructor con una obra de muralla que espera su terreno: también un pico, para abrirlo.
	if job == SettlerWork.Job.BUILD and c.work.task is SettlerBuild and (c.work.task as SettlerBuild).wants_pick \
			and not has(c, &"pick"):
		out.append(&"pick")
	return out


## Si [c] puede trabajar en [job] con lo que lleva: lo tiene todo o, para limpiar una zona, al menos una de
## las dos herramientas (con el hacha hace los árboles y con el pico, las rocas).
static func ready(c: Companion, job: SettlerWork.Job) -> bool:
	var lacking := missing(c, job).size()
	return lacking == 0 or (job == SettlerWork.Job.CLEAR and lacking < kinds_for(job).size())


## Lo que [c] iría a buscar al cofre para [job]: lo que le falta y, después, los extras que no lleva.
static func wished(c: Companion, job: SettlerWork.Job) -> Array[StringName]:
	var out := missing(c, job)
	for kind in extras_for(job):
		if not has(c, kind) and not out.has(kind):
			out.append(kind)
	return out


## El nombre (traducido con [node]) de la clase [kind].
static func name_of(kind: StringName, node: Node) -> String:
	return node.tr(String(KINDS.get(kind, {}).get("name", "SETTLER_TOOL_WEAPON")))


## Los cofres de herramientas a menos de [reach] m de [home] (mundo): los marcados con TOOL_CHEST y, si
## no hay ninguno, los que aceptan de todo (no los barriles de comida), del más cercano a [from].
static func chests(tree: SceneTree, home: Vector3, reach: float, from: Vector3) -> Array[Storage]:
	var marked: Array[Storage] = []
	var open: Array[Storage] = []
	for node in tree.get_nodes_in_group(Storage.GROUP):
		var chest := node as Storage
		if chest == null or not chest.is_inside_tree() or chest.is_queued_for_deletion() or chest.feeder \
				or chest.inventory == null or chest.global_position.distance_to(home) > reach:
			continue
		if chest.jobs.has(TOOL_CHEST):
			marked.append(chest)
		elif chest.jobs.is_empty():
			open.append(chest)
	var out := marked if not marked.is_empty() else open
	out.sort_custom(func(a: Storage, b: Storage) -> bool:
		return a.global_position.distance_to(from) < b.global_position.distance_to(from))
	return out


## El cofre de [from] con una herramienta de clase [kind], o null.
static func find(from: Array[Storage], kind: StringName) -> Storage:
	for chest in from:
		for item in chest.inventory.get_all_items():
			if item != null and fits(kind, item.data):
				return chest
	return null


## El cofre de [from] con alguna de las herramientas de [kinds] (antes, las primeras), o null.
static func find_any(from: Array[Storage], kinds: Array[StringName]) -> Storage:
	for kind in kinds:
		var chest := find(from, kind)
		if chest != null:
			return chest
	return null


## Si a [c], cazador con arco, le faltan las flechas.
static func lacks_arrows(c: Companion, job: SettlerWork.Job) -> bool:
	return wants_bow(c, job) and c.gear.bow != null


## Si [c], con el oficio [job], iría a por un arco o flechas al cofre: el cazador que no puede disparar.
static func wants_bow(c: Companion, job: SettlerWork.Job) -> bool:
	return job == SettlerWork.Job.HUNT and not c.bow.can_shoot()


## El cofre de [from] con lo que le falta a [c] para disparar: con arco, el que tenga flechas suyas; sin él,
## uno con arco (antes, el que tenga también las flechas), o null.
static func find_bow(from: Array[Storage], c: Companion) -> Storage:
	var only_bow: Storage
	for chest in from:
		var bow := c.gear.bow if c.gear.bow != null else _best_bow(chest.inventory)
		if bow == null or bow.ammo_id == &"":
			continue
		var ammo := ItemCatalog.get_item(bow.ammo_id)
		if ammo != null and (chest.inventory.get_item_count(ammo) > 0 or c.pack.get_item_count(ammo) > 0):
			return chest
		if only_bow == null and c.gear.bow == null:
			only_bow = chest
	return only_bow


static func _best_bow(bag: Inventory) -> ItemData:
	var best: ItemData
	for item in bag.get_all_items():
		if item != null and item.data.weapon_type == ItemData.WeaponType.BOW \
				and item.data.category == ItemData.Category.WEAPON and item.data.ammo_id != &"" \
				and (best == null or item.data.damage > best.damage):
			best = item.data
	return best


## De [chest] al morral de [c], un arco si no lleva y flechas para el suyo hasta ARROWS. Lo que coge.
static func take_bow(c: Companion, chest: Storage) -> int:
	var taken := 0
	var bow := c.gear.bow
	if bow == null:
		bow = _best_bow(chest.inventory)
		if bow == null or SettlerTask.move(chest.inventory, c.pack, bow, 1) <= 0:
			return 0
		taken += 1
	var ammo := ItemCatalog.get_item(bow.ammo_id) if bow.ammo_id != &"" else null
	if ammo != null:
		var want := ARROWS - c.pack.get_item_count(ammo)
		if want > 0:
			taken += SettlerTask.move(chest.inventory, c.pack, ammo, mini(want, chest.inventory.get_item_count(ammo)))
	return taken


## De [chest] al morral de [c], la mejor herramienta de cada clase de [kinds] que le falte (con [bow], también
## un arco con flechas: take_bow); y del morral al cofre, las herramientas que no valen para ninguna clase
## de [keep]. El cazador prefiere un arma de verdad a una herramienta, y con ella deja el pico o el hacha.
## Lo que coge, cuántas.
static func swap(c: Companion, chest: Storage, kinds: Array[StringName], keep: Array[StringName], bow := false) -> int:
	var taken := 0
	# Primero deja lo que sobra: así hay sitio en el morral.
	for item in c.pack.get_all_items():
		if item == null or not is_tool(item.data):
			continue
		var kept := false
		for kind in keep:
			kept = kept or fits(kind, item.data)
		if not kept:
			SettlerTask.move(c.pack, chest.inventory, item.data, item.quantity)
	for kind in kinds:
		if has(c, kind):
			continue
		var best: ItemData
		var best_score := -INF
		for item in chest.inventory.get_all_items():
			if item == null or not fits(kind, item.data):
				continue
			var score := float(item.data.damage) + item.data.harvest_multiplier
			if kind == &"weapon" and c.work.job == SettlerWork.Job.HUNT and item.data.category == ItemData.Category.WEAPON:
				score += PROPER_WEAPON
			if score > best_score:
				best = item.data
				best_score = score
		if best != null and SettlerTask.move(chest.inventory, c.pack, best, 1) > 0:
			taken += 1
	if bow and not c.bow.can_shoot():
		taken += take_bow(c, chest)
	_drop_makeshift(c, chest, keep)
	if taken > 0:
		c.hands.refresh()
	return taken


## El cazador con un arma de verdad en el morral deja en [chest] las herramientas que solo le valían de arma
## (no son de ninguna otra clase de [keep]).
static func _drop_makeshift(c: Companion, chest: Storage, keep: Array[StringName]) -> void:
	if c.work.job != SettlerWork.Job.HUNT:
		return
	var items := c.pack.get_all_items()
	if not items.any(func(item: Variant) -> bool:
			return item != null and item.data.category == ItemData.Category.WEAPON and fits(&"weapon", item.data)):
		return
	for item in items:
		if item == null or item.data.category != ItemData.Category.TOOL or not is_tool(item.data):
			continue
		var data: ItemData = item.data
		if not keep.any(func(kind: StringName) -> bool: return kind != &"weapon" and fits(kind, data)):
			SettlerTask.move(c.pack, chest.inventory, data, item.quantity)


# --- Pedidos --------------------------------------------------------------------------------------

## [c] pide una herramienta de clase [kind] (una a la vez: la última que pide).
static func request(c: Companion, kind: StringName) -> void:
	_requests[c.get_instance_id()] = {"who": c, "kind": kind}


## Ya no pide nada.
static func clear(c: Companion) -> void:
	_requests.erase(c.get_instance_id())


## Lo que pide [c], o &"".
static func asked_by(c: Companion) -> StringName:
	var entry: Dictionary = _requests.get(c.get_instance_id(), {})
	return entry.get("kind", &"")


## Los pedidos de los colonos con su base a menos de [reach] m de [home] (mundo): [{"who", "kind"}], el
## más antiguo antes. Quita los de los que ya no están.
static func pending(home: Vector3, reach: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in _requests.keys():
		var entry: Dictionary = _requests[id]
		if not is_instance_valid(entry.who):
			_requests.erase(id)
			continue
		var c := entry.who as Companion
		if c.dead or c.mode != Companion.Mode.SETTLE or not c.base.is_finite():
			_requests.erase(id)
			continue
		if (c._terrain.global_transform * c.base).distance_to(home) <= reach:
			out.append(entry)
	return out


## Si hay un colono herrero (con el herrero en su jornada) con la base a menos de [reach] m de [home].
static func smith_near(tree: SceneTree, home: Vector3, reach: float) -> bool:
	var companions := tree.get_first_node_in_group(SettlementCompanions.GROUP) as SettlementCompanions
	if companions == null:
		return false
	for c in companions.get_companions():
		if c.mode != Companion.Mode.SETTLE or not c.base.is_finite():
			continue
		if (c._terrain.global_transform * c.base).distance_to(home) > reach:
			continue
		if c.work.duties.has_job(SettlerWork.Job.SMITH):
			return true
	return false


## La receta de lo que se hace para la clase [kind], o null.
static func recipe_for(kind: StringName) -> RecipeData:
	var item: StringName = KINDS.get(kind, {}).get("item", &"")
	for recipe in Recipes.all():
		if recipe.result == item:
			return recipe
	return null
