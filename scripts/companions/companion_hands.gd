class_name CompanionHands
extends CompanionPart

## Lo que el compañero lleva en las manos y a la vista: con qué pelea y trabaja (lo mejor de su morral), y
## cuándo se le ven el arma, el escudo y el arco.

## Lo que cuenta la protección de su ropa (no la lleva por partes, como el jugador: se suma toda).
const ARMOR_SHARE := 0.4
## El arma se ve mientras pelea y hasta ARMED_TIME s después.
const ARMED_TIME := 5.0

## Con lo que pelea (null: los puños), lo que tiene en la mano y lo que le queda a la vista.
var weapon: ItemData
var tool: Node3D
var armed_left := 0.0


## Le cambia el morral: el arma, y se pone lo que lleve de ropa, armadura, escudo y arco (CompanionGear).
func on_pack_changed() -> void:
	# Muerto, su morral se vacía en el saco (CompanionDeath.die): lo que lleva puesto se queda en el cuerpo.
	if _c.dead:
		return
	refresh()
	if _c.gear.refresh(_c.pack):
		apply_armor()
	if _c.gear.shield == null:
		_c.defense.lower()
	if _c.gear.bow == null or _c.gear.ammo_left(_c.pack) <= 0:
		_c.bow.put_away()
	show_gear()


## Lo que le protege lo que lleva puesto (sumado, en ARMOR_SHARE: no la lleva por partes como el jugador).
func apply_armor() -> void:
	var armor := _c.gear.armor() * ARMOR_SHARE
	_c.health.armor_slash = armor.x
	_c.health.armor_blunt = armor.y
	_c.health.armor_pierce = armor.z


## El escudo y el arco, a la vista cuando toca: el escudo salvo durmiendo, sentado, nadando, con el arco
## fuera o con un arma a dos manos; el arco, solo fuera.
func show_gear() -> void:
	var resting := _c.life.chore == CompanionLife.Chore.SLEEP or _c.seating.seated or _c.dead
	var two_hands := weapon != null and weapon.two_handed and armed_left > 0.0
	_c.gear.show(_c.gear.shield != null and not resting and not _c._swimming and not _c.bow.out and not two_hands,
		_c.bow.out and not resting)


## Con qué pelea: lo mejor que lleve para golpear o, si no, la herramienta de su oficio (o nada: los
## puños). Lo pone en la mano.
func refresh() -> void:
	var best := job_tool()
	var best_damage := float(best.damage) if best != null else 0.0
	for item in _c.pack.get_all_items():
		if item != null and strikes_with(item.data) and float(item.data.damage) > best_damage:
			best = item.data
			best_damage = float(item.data.damage)
	if best == weapon and (best == null or tool != null):
		return
	weapon = best
	tool = Villager.hold(_c.model, best.scene_path if best != null else "")
	if tool != null:
		tool.visible = armed_left > 0.0 and not _c.bow.out


## Saca el arma: a la vista ARMED_TIME s más.
func show() -> void:
	armed_left = ARMED_TIME
	if tool != null:
		tool.visible = not _c.bow.out


## Sin pelea, guarda el arma al rato.
func update(delta: float) -> void:
	if armed_left <= 0.0 or _c.fight.target != null:
		return
	armed_left -= delta
	if armed_left <= 0.0:
		_c.bow.out = false
		stow()


## Si tiene con qué pelear: un arma de mano (o la herramienta de su oficio) o un arco con flechas.
func armed() -> bool:
	return weapon != null or _c.bow.can_shoot()


## Pone [data] en la mano, a la vista.
func hold(data: ItemData) -> void:
	_c.bow.out = false
	if data != weapon or tool == null:
		weapon = data
		tool = Villager.hold(_c.model, data.scene_path)
	armed_left = ARMED_TIME
	if tool != null:
		tool.visible = true


## La herramienta de su oficio (SettlementPopulation: "job"), o null.
func job_tool() -> ItemData:
	var job: Dictionary = _c.resident.get("job", {})
	return ItemCatalog.get_item(StringName(job.tool)) if job.has("tool") else null


## Si [data] sirve para golpear con la derecha: un arma o una herramienta con daño que no se dispara.
static func strikes_with(data: ItemData) -> bool:
	if data == null or data.damage <= 0 or data.is_left_handed() or data.ammo_id != &"":
		return false
	if data.category == ItemData.Category.WEAPON:
		return data.weapon_type != ItemData.WeaponType.CANNON
	return data.category == ItemData.Category.TOOL and data.tool_type != ItemData.ToolType.TORCH \
		and data.tool_type != ItemData.ToolType.FISHING_ROD


## Guarda lo que lleve en la mano.
func stow() -> void:
	armed_left = 0.0
	if tool != null:
		tool.visible = false


## Guarda todo lo que tenga fuera: el escudo, el arco y lo de la mano.
func put_down() -> void:
	_c.defense.lower()
	_c.bow.put_away()
	stow()
