class_name PlayerFarming
extends Node

## El campo a mano (CropField): el jugador labra como el labrador (SettlerFarm).
## - La azada tiene dos modos: allanar (TerrainLeveling, como siempre) y arar. Con la azada en la mano,
##   B (cruceta arriba en el mando) cambia de uno a otro (toggle_mode). Arando, cada golpe
##   (PlayerCombat._harvest → till_ahead) labra la celda de 1 m que se mira: la allana un poco, la
##   suma al campo que toque o empieza otro con los surcos hacia donde se mira. No en roca, ni con un
##   árbol, una roca o algo plantado encima.
## - Sembrar: con semillas (SeedTrait) en la barra, el clic siembra la celda arada que se mira
##   (SurvivalActions.use_item → sow); manteniéndolo, va sembrando las que se miran al pasar.
## - Regar: con el odre en la barra, el clic sobre el campo riega la celda que se mira y las de
##   alrededor que lo necesiten, un trago por celda; fuera del campo, se bebe como siempre.
## - E sobre el campo (use_ahead): cosecha la celda madura que se mira o dice cómo va.
## HoePreview enseña la celda que se va a arar. Ver docs/farming.md.

enum Mode {LEVEL, TILL}

## Hasta dónde de los pies llega la mano (m): sembrar, regar y cosechar.
const REACH := 3.2
## Al arar: la fuerza del allanado (sobre la de la azada) y el radio de lo que estorba (m).
const TILL_LEVEL := 0.45
const CLEAR_RADIUS := 0.42
## Manteniendo el clic con semillas: cada cuánto siembra la siguiente (s).
const SOW_REPEAT := 0.25
## Regar: las celdas a este radio de la mirada (en celdas).
const WATER_SPREAD := 1

var mode := Mode.LEVEL
var _player: PlayerController
var _sow_left := 0.0


func setup(player: PlayerController) -> void:
	_player = player
	name = "PlayerFarming"


func _process(delta: float) -> void:
	_sow_left -= delta
	if _sow_left > 0.0 or not Input.is_action_pressed("attack_1") or not _player.can_perform_action():
		return
	if _player.inventory_ui.visible or _player.building_system.build_mode:
		return
	var data := _player.hotbar.get_selected_data()
	if data != null and data.get_trait(SeedTrait) != null:
		sow(data, true)


## Con la azada en la mano: si está arando.
func tilling() -> bool:
	return mode == Mode.TILL


## B con la azada: allanar ↔ arar.
func toggle_mode() -> void:
	mode = Mode.TILL if mode == Mode.LEVEL else Mode.LEVEL
	_notify(tr("HOE_MODE_TILL" if tilling() else "HOE_MODE_LEVEL"))


# --- Arar -----------------------------------------------------------------------------------------

## Dónde iría el golpe de arar: {"terrain", "point", "normal", "up", "center" (el centro de la celda en
## el suelo), "field" (CropField o null si empieza otro), "key", "along" (los surcos), "tilled" (ya
## estaba), "rock", "blocked" (algo encima)}, o {} si no mira a suelo al alcance.
func aim_cell() -> Dictionary:
	var aim := TerrainLeveling.aim(_player, _player.camera, false)
	if aim.is_empty():
		return {}
	var up: Vector3 = aim.up
	var forward := -_player.camera.global_basis.z
	var out := {"terrain": aim.terrain, "point": aim.point, "normal": aim.normal, "up": up, "rock": aim.rock,
		"field": null, "key": Vector2i.ZERO, "along": forward - up * forward.dot(up), "tilled": false,
		"center": aim.center, "blocked": false}
	var spot := CropField.for_tilling(get_tree(), aim.point)
	if not spot.is_empty():
		var field := spot[0] as CropField
		out.field = field
		out.key = spot[1]
		out.tilled = spot.size() > 2
		var middle := field.cell_center(out.key)
		var height := TerrainLeveling.ground_height(TerrainLeveling.voxel_tool(aim.terrain), middle, up)
		out.center = middle + up * height if not is_nan(height) else middle
	out.blocked = _cluttered(out.center, up)
	return out


## El golpe de azada arando (PlayerCombat._harvest), con la fuerza [strength] de la azada.
func till_ahead(strength: float) -> void:
	var aim := aim_cell()
	if aim.is_empty():
		return
	if aim.rock:
		_notify(tr("HOE_TOO_HARD"))
		_player.action_controller._dig_effects(aim.point, aim.normal, 1, 0.4)
		return
	if aim.blocked:
		_notify(tr("FARM_CELL_BLOCKED"))
		return
	var terrain := aim.terrain as VoxelLodTerrain
	var up: Vector3 = aim.up
	var center: Vector3 = aim.center
	if not TerrainLeveling.apply(terrain, center, up, TILL_LEVEL * strength):
		return
	TerrainLeveling.lift_onto_ground(terrain, _player, center, up)
	var field := aim.field as CropField
	var key: Vector2i = aim.key
	if field == null:
		field = CropField.create(_player.planet, center, up, aim.along)
		key = Vector2i.ZERO
	var was := field.cells.size()
	if not till_cell(field, key, terrain):
		return
	_player.action_controller._dig_effects(aim.point, aim.normal, 0, 0.6)
	if field.cells.size() > was:
		Progression.reward(_player, &"till")


## Ara [key] de [field] a la altura del suelo (los vóxeles de [terrain]) y vuelve a medir el de las
## vecinas, que el allanado también toca (CropField.settle_around). Lo usan el jugador y el labrador.
static func till_cell(field: CropField, key: Vector2i, terrain: VoxelLodTerrain) -> bool:
	var tool := TerrainLeveling.voxel_tool(terrain) if terrain != null else null
	var middle := field.cell_center(key)
	var up := field.up()
	var height := TerrainLeveling.ground_height(tool, middle, up) if tool != null else NAN
	var ground := middle + up * height if not is_nan(height) else middle
	if not field.till(key, (field.global_transform.affine_inverse() * ground).y):
		return false
	if tool != null:
		field.settle_around(key, tool)
	field._visual_dirty = true
	return true


## Si en la celda de centro [center] hay algo que no deja arar: un árbol, una roca, lo plantado o lo
## construido (todo lo que choca y no es el terreno).
func _cluttered(center: Vector3, up: Vector3) -> bool:
	return blocked_at(_player.get_world_3d().direct_space_state, center, up, [_player.get_rid()])


static func blocked_at(space: PhysicsDirectSpaceState3D, center: Vector3, up: Vector3, exclude: Array[RID]) -> bool:
	var shape := SphereShape3D.new()
	shape.radius = CLEAR_RADIUS
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = Transform3D(Basis.IDENTITY, center + up * (CLEAR_RADIUS + 0.15))
	query.collision_mask = PhysicsLayers.WORLD
	query.exclude = exclude
	for hit in space.intersect_shape(query, 8):
		var collider := hit.collider as Node
		if collider is VoxelLodTerrain or collider is VoxelTerrain or collider is CharacterBody3D:
			continue
		return true
	return false


# --- Sembrar, regar, cosechar ---------------------------------------------------------------------

## Siembra [data] (con SeedTrait) en la celda que se mira. [held]: manteniendo el clic (sin avisos si
## no hay dónde). true si era de esto (aunque no haya podido).
func sow(data: ItemData, held := false) -> bool:
	var seed_trait := data.get_trait(SeedTrait) as SeedTrait
	if seed_trait == null:
		return false
	_sow_left = SOW_REPEAT
	var spot := _aimed_cell()
	if spot.is_empty():
		if not held and data.get_trait(EdibleTrait) == null:
			_notify(tr("FARM_AIM_TILLED"))
		# Las habas también se comen: sin campo delante, se come.
		return not held and data.get_trait(EdibleTrait) == null
	var field := spot[0] as CropField
	var key: Vector2i = spot[1]
	if not field.empty(key):
		if not held:
			_describe(field, key)
		return true
	if _player.inventory.get_item_count(data) <= 0:
		if not held:
			_notify(tr("SURV_NONE_LEFT") % data.get_display_name().to_lower())
		return true
	if field.sow(key, seed_trait.crop):
		_player.inventory.remove_item(data, 1)
		AudioManager.play_ui(&"item_pickup")
		var up := field.up()
		DigDust.burst(self, field.cell_center(key) + up * 0.05, up, up, DigDust.color_of(&"dirt"), 0.2)
		if not held:
			_notify(tr("FARM_SOWN") % tr(String(Crops.of(seed_trait.crop).name)))
	return true


## Riega con los odres la celda que se mira y las de alrededor que lo necesiten. false si no se mira
## al campo (entonces se bebe).
func water_ahead() -> bool:
	var spot := _aimed_cell()
	if spot.is_empty():
		return false
	var field := spot[0] as CropField
	var key: Vector2i = spot[1]
	var needs := _player.needs
	if needs.water <= 0:
		_notify(tr("SURV_SKIN_EMPTY"))
		return true
	var watered := 0
	for dx in range(-WATER_SPREAD, WATER_SPREAD + 1):
		for dz in range(-WATER_SPREAD, WATER_SPREAD + 1):
			if needs.water <= 0:
				break
			if field.water(key + Vector2i(dx, dz)):
				needs.water -= 1
				watered += 1
	if watered == 0:
		_notify(tr("FARM_ALREADY_WET"))
	else:
		_notify(tr("FARM_WATERED") % [watered, needs.water, needs.water_capacity()])
		AudioManager.play_ui(&"item_pickup")
	return true


## E sobre el campo: cosecha lo maduro que se mira o dice cómo va. false si no se mira al campo.
func use_ahead() -> bool:
	var spot := _aimed_cell()
	if spot.is_empty():
		return false
	var field := spot[0] as CropField
	var key: Vector2i = spot[1]
	if not field.ripe(key):
		_describe(field, key)
		return true
	var crop: StringName = field.state(key)[0]
	var got := field.harvest(key)
	var parts: Array[String] = []
	for entry: Array in got:
		var data := ItemCatalog.get_item(entry[0])
		if data == null:
			continue
		var left := _player.inventory.add_item(data, int(entry[1]))
		if left > 0:
			var up := -_player.gravity_direction.normalized()
			DroppedItem.spawn_at(_player, data, left, field.cell_center(key) + up * 0.4, -up)
		parts.append("%d %s" % [int(entry[1]), data.get_display_name().to_lower()])
	AudioManager.play_ui(&"item_pickup")
	_notify(tr("FARM_HARVESTED") % [tr(String(Crops.of(crop).name)), ", ".join(parts)])
	Progression.reward(_player, &"harvest_crop")
	return true


## Cómo va la celda: sin sembrar, o el cultivo, lo crecido y por qué no avanza.
func _describe(field: CropField, key: Vector2i) -> void:
	_notify(describe_cell(field, key))


static func describe_cell(field: CropField, key: Vector2i) -> String:
	var state := field.state(key)
	var crop: StringName = state[0]
	if crop == &"":
		return TranslationServer.translate(&"FARM_CELL_EMPTY")
	var name := TranslationServer.translate(StringName(Crops.of(crop).name))
	if float(state[1]) >= 1.0:
		return TranslationServer.translate(&"FARM_CELL_RIPE") % name
	var text := TranslationServer.translate(&"FARM_CELL_GROWING") % [name, roundi(float(state[1]) * 100.0)]
	if field.thirsty(key):
		text += " · " + TranslationServer.translate(&"FARM_CELL_DRY")
	var factor := Crops.season_factor(crop, Seasons.chill(field._planet_local()))
	if factor <= 0.01:
		return text + " · " + TranslationServer.translate(&"FARM_CELL_COLD")
	# Lo que le falta al ritmo de ahora (estación y FarmingRules.growth_speed), en tiempo de juego, y si
	# el agua que tiene no le llega.
	var rate := factor * FarmingRules.current().growth_speed / maxf(float(Crops.of(crop).days), 0.01)
	var left := (1.0 - float(state[1])) / rate
	text += " · " + TranslationServer.translate(&"FARM_CELL_ETA") % _span(left)
	var water := float(field.cells[key].water)
	if water > 0.0 and water < left:
		text += " · " + TranslationServer.translate(&"FARM_CELL_WATER_LEFT") % _span(water)
	return text


## [days] días de juego para leer: en horas hasta dos días, luego en días.
static func _span(days: float) -> String:
	if days < 2.0:
		return TranslationServer.translate(&"FARM_HOURS") % maxi(roundi(days * 24.0), 1)
	return TranslationServer.translate(&"FARM_DAYS") % snappedf(days, 0.1)


## La celda de campo que se mira al alcance de la mano: [CropField, Vector2i] o [].
func _aimed_cell() -> Array:
	var camera := _player.camera
	if camera == null:
		return []
	var from := camera.global_position
	var feet := _player.global_position
	var to := from - camera.global_basis.z * (from.distance_to(feet) + REACH)
	var query := PhysicsRayQueryParameters3D.create(from, to, PhysicsLayers.WORLD)
	query.exclude = [_player.get_rid()]
	var hit := _player.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or (hit.position as Vector3).distance_to(feet) > REACH:
		return []
	return CropField.at(get_tree(), hit.position)


func _notify(text: String) -> void:
	_player.hotbar.notify(text)
