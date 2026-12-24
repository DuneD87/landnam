class_name FireStation
extends PlacedStructure

## Un fuego plantado con huecos: la hoguera (Campfire) y el horno (Furnace). Aquí va lo común: el hueco
## de combustible y cómo se gasta de una unidad en una unidad, encender y apagar, la llama, la luz y el
## sonido, el calor y la luz que da a quien está cerca (SurvivalNeeds) y lo que se guarda. Cada clase
## pone en _init sus huecos y su calor, monta lo que se ve en _ready y hace en _burn lo suyo con el
## tiempo que pasa (asar, fundir).

signal changed

const FUEL_SLOT := 0
const FLAME_MATERIAL := preload("res://data/resources/torch_flame_material.tres")
const FIRE_SCRIPT := preload("res://scripts/effects/volumetric_fire.gd")
const AUDIO_SCRIPT := preload("res://scripts/audio/entity_audio.gd")

var inventory := Inventory.new()
var lit := false
## Segundos que le quedan al combustible que arde ahora, y los que daba entero (para la barra).
var fuel_left := 0.0
var fuel_total := 0.0

## Calor a pie de fuego (°C que se suman a lo que se siente) y hasta dónde llegan él y la luz (m).
var _heat := 0.0
var _heat_radius := 1.0
var _light_radius := 1.0
## Lo que se ve; tiene set_lit(bool).
var _visual: Node3D
var _flame: MeshInstance3D
var _light: OmniLight3D
var _audio: Node
var _ui_tick := 0.0


func _process(delta: float) -> void:
	if not lit:
		return
	_burn(WorldTime.scaled_delta(delta))
	_ui_tick -= delta
	if _ui_tick <= 0.0:
		_ui_tick = 0.2
		_point_flame()
		changed.emit()


func use(player: PlayerController) -> bool:
	return player.survival.open_workplace(self)


func removal_problem() -> String:
	return tr("REMOVE_PLACED_PUT_OUT") if lit or not is_empty() else ""


## Pasan [_seconds] segundos (de juego) con el fuego encendido.
func _burn(_seconds: float) -> void:
	pass


## Si [data] va en el hueco [slot].
func accepts(slot: int, data: ItemData) -> bool:
	return inventory.accepts(slot, data)


## Enciende si tiene con qué arder.
func ignite() -> bool:
	if lit:
		return true
	if fuel_left <= 0.0 and not _take_fuel():
		return false
	lit = true
	_apply_lit()
	changed.emit()
	return true


func extinguish() -> void:
	lit = false
	_apply_lit()
	changed.emit()


## Hay algo que pueda arder (lo que arde ahora o en el hueco).
func has_fuel() -> bool:
	return fuel_left > 0.0 or inventory.items[FUEL_SLOT] != null


## Segundos de fuego que quedan con todo el combustible del hueco.
func burn_seconds_left() -> float:
	var total := maxf(fuel_left, 0.0)
	var stock := inventory.items[FUEL_SLOT]
	var fuel := stock.data.get_trait(FuelTrait) as FuelTrait if stock != null else null
	if fuel != null:
		total += fuel.burn_time * stock.quantity
	return total


func is_empty() -> bool:
	for item in inventory.items:
		if item != null:
			return false
	return true


## Calor (°C) que da en [world_pos]: lleno a pie de fuego y nada más allá de su alcance.
func heat_at(world_pos: Vector3) -> float:
	if not lit:
		return 0.0
	var t := 1.0 - global_position.distance_to(world_pos) / _heat_radius
	return _heat * pow(clampf(t, 0.0, 1.0), 1.5)


## Luz (0-1) en [world_pos], para la cordura.
func light_at(world_pos: Vector3) -> float:
	if not lit:
		return 0.0
	return clampf(1.0 - global_position.distance_to(world_pos) / _light_radius, 0.0, 1.0)


## Pasa una pieza del hueco a arder. false si no hay ninguna que arda.
func _take_fuel() -> bool:
	var stock := inventory.items[FUEL_SLOT]
	var fuel := stock.data.get_trait(FuelTrait) as FuelTrait if stock != null else null
	if fuel == null:
		return false
	stock.remove(1)
	if stock.is_empty():
		inventory.items[FUEL_SLOT] = null
	fuel_total = fuel.burn_time
	fuel_left += fuel.burn_time
	_fuel_taken(fuel)
	inventory.inventory_changed.emit()
	return true


## Acaba de empezar a arder una pieza de [_fuel].
func _fuel_taken(_fuel: FuelTrait) -> void:
	pass


# --- Lo que se ve y se oye ------------------------------------------------------------------------

func _add_collision(radius: float, height: float, center_y: float) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = radius
	cylinder.height = height
	shape.shape = cylinder
	shape.position.y = center_y
	body.add_child(shape)
	add_child(body)


## La luz va antes que la llama y con este nombre: VolumetricFire la busca al arrancar para hacerla
## parpadear.
func _add_light(color: Color, energy: float, light_range: float, at: Vector3) -> void:
	_light = OmniLight3D.new()
	_light.name = "OmniLight3D"
	_light.light_color = color
	_light.light_energy = energy
	_light.omni_range = light_range
	_light.shadow_enabled = true
	_light.distance_fade_enabled = true
	_light.distance_fade_shadow = 20.0
	_light.position = at
	add_child(_light)


## La llama, de [height] × [width], a [base_y] m del suelo.
func _add_flame(height: float, width: float, base_y: float) -> void:
	_flame = MeshInstance3D.new()
	var quad := QuadMesh.new()
	var material := FLAME_MATERIAL.duplicate() as ShaderMaterial
	material.set_shader_parameter(&"fire_height", height)
	material.set_shader_parameter(&"fire_width", width)
	quad.material = material
	_flame.mesh = quad
	_flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flame.extra_cull_margin = 2.0
	_flame.position.y = base_y
	_flame.set_script(FIRE_SCRIPT)
	add_child(_flame)


## El crepitar, que sale de [source].
func _add_audio(source: Node3D) -> void:
	_audio = Node.new()
	_audio.set_script(AUDIO_SCRIPT)
	_audio.set(&"loop_event", &"fire_loop")
	_audio.set(&"loop_autostart", false)
	source.add_child(_audio)


func _apply_lit() -> void:
	if _flame == null:
		return
	_point_flame()
	_visual.call(&"set_lit", lit)
	_flame.visible = lit
	_light.visible = lit
	if _audio != null and _audio.has_method(&"set_loop_active"):
		_audio.call(&"set_loop_active", lit)


## La llama sube por la vertical del planeta (lo plantado se inclina con la pendiente, el fuego no).
## VolumetricFire solo la pone si la lleva un cuerpo (una antorcha en la mano), y esta no la lleva
## nadie. Cuelga del planeta, cuyo origen es su centro.
func _point_flame() -> void:
	if _flame == null or not is_inside_tree():
		return
	var planet := get_parent() as Node3D
	var up := global_position - planet.global_position if planet != null else global_basis.y
	_flame.set_instance_shader_parameter(&"up_axis", up.normalized() if up.length_squared() > 1e-6 else global_basis.y)


# --- Guardado -------------------------------------------------------------------------------------

func get_save_data() -> Dictionary:
	var items := []
	for item in inventory.items:
		items.append([String(item.data.id), item.quantity] if item != null else null)
	var data := super()
	data.merge({"lit": lit, "fuel_left": fuel_left, "fuel_total": fuel_total, "items": items})
	return data


## Al acabar avisa de los cambios: quien lo amplíe recupera antes lo suyo.
func restore_save_data(data: Dictionary) -> void:
	super(data)
	var items: Array = data.get("items", [])
	for i in mini(items.size(), inventory.items.size()):
		var entry = items[i]
		var item_data: ItemData = ItemCatalog.get_item(StringName(entry[0])) if entry is Array else null
		inventory.items[i] = InventoryItem.new(item_data, int(entry[1])) if item_data != null else null
	fuel_left = float(data.get("fuel_left", 0.0))
	fuel_total = float(data.get("fuel_total", 0.0))
	lit = bool(data.get("lit", false))
	_apply_lit()
	inventory.inventory_changed.emit()
