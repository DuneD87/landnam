extends Node
class_name ActionController

## Acciones del jugador con el mundo: excavar voxels con el golpe del pico (con drop de ore),
## allanar con el de la azada (TerrainLeveling), golpear criaturas y recoger items por raycast
## central o cono. Talar y picar rocas va con el golpe de la herramienta (PlayerCombat,
## TreeFelling, RockMining).

## Alcance del cuerpo a cuerpo contra criaturas, en metros: un oso es ancho y el rayo golpea su
## colisionador, no su centro.
const MELEE_RANGE := 3.5
const MELEE_DAMAGE_MIN := 50.0
const MELEE_DAMAGE_MAX := 100.0
## Segundos entre golpes.
const MELEE_COOLDOWN := 1.7
## La mella de un golpe de pico en el terreno: el radio (m) con la fuerza de un pico de piedra
## (DIG_POWER). Crece con la raíz cúbica de la fuerza: lo arrancado va con ella. Alcance desde el
## origen del golpe (m).
const DIG_RADIUS := 0.7
const DIG_POWER := 16.0
const DIG_RADIUS_RANGE := Vector2(0.45, 2.0)
const DIG_REACH := 5.0

## [point]: dónde se ha excavado (mundo).
signal voxel_mined(item_id: StringName, amount: int, point: Vector3)

@export var timer : Timer

var rand_num_gen: RandomNumberGenerator = RandomNumberGenerator.new()
var is_attacking = false
var attack_raycast: RayCast3D
var current_voxel: VoxelLodTerrain
var current_origin: Vector3
var current_direction: Vector3
## El último pozo cavado (dig_well), para decir cuánto lleva.
var last_well: Well
## La última calzada trabajada (dig_road) y su tramo, para decir cómo va.
var last_road: Road
var last_road_piece := -1

func _ready() -> void:
	timer = Timer.new()
	timer.connect("timeout", on_timeout)
	add_child(timer)
	attack_raycast = RayCast3D.new()
	add_child(attack_raycast)
	attack_raycast.enabled = false
	# Terreno y objetos, más la capa de NPCs vivos: sin ella el rayo atraviesa a los animales.
	attack_raycast.collision_mask = PhysicsLayers.WORLD | PhysicsLayers.BODIES

## Excava una esfera de [radius] donde el rayo de current_origin hacia current_direction da en el
## terreno, a menos de [distance], con un pico de nivel [tier] (ItemData.mining_power) que saca
## [yield_scale] veces lo de un golpe. Devuelve la mena que había (0 sin mena), o -1 si no llegaba.
## Una veta que pide más nivel (ore_settings: pick_tier) se desmenuza y da piedra.
func dig_hole(radius: float, distance: float, tier: int = 99, yield_scale: float = 1.0) -> int:
	var voxel_tool: VoxelTool = current_voxel.get_voxel_tool()
	var result = voxel_tool.raycast(current_origin, current_direction, distance)
	if not result:
		return -1
	# Entre el último voxel de aire y el primero lleno: la superficie, para que la mella entre
	# en el terreno lo que dice el radio.
	var center := (Vector3(result.position) + Vector3(result.previous_position)) * 0.5
	voxel_tool.channel = VoxelBuffer.CHANNEL_SDF
	voxel_tool.mode = VoxelTool.MODE_REMOVE
	voxel_tool.value = 0
	voxel_tool.do_sphere(center, radius)

	# Excavar no emite block_removed en ninguna grid, así que hay que avisar a mano de que
	# puede haber estructura recién descalzada justo encima del agujero.
	GridManager.mark_collapse_checks_near(current_voxel.global_transform * center, radius)

	# Leer el ore tras do_sphere: editar hace residente el bloque con los canales INDICES/WEIGHTS reales.
	var type_id := _read_best_ore_along_ray(voxel_tool, result.position, current_direction, 2)
	var drop := _get_ore_drop(type_id)
	if needs_better_pick(type_id, tier):
		drop = _get_ore_drop(0)

	var amount := float(rand_num_gen.randi_range(drop.min_count, drop.max_count)) * yield_scale
	voxel_mined.emit(drop.item_id, floori(amount) + (1 if rand_num_gen.randf() < amount - floorf(amount) else 0),
		current_voxel.global_transform * center)
	return type_id


## Un golpe de pico de fuerza [power] con [tool] en la boca de [well] (en current_voxel): baja todo el
## fondo (Well.dig) y da lo que saca un golpe, con la mena de lo que había debajo. Mismos resultados que
## dig_ahead.
func dig_well(well: Well, power: float, tool: ItemData = null) -> StringName:
	last_well = well
	var outcome := well.dig(power / DIG_POWER)
	if outcome.status == &"far":
		return &""
	var point: Vector3 = outcome.point
	var up := well.global_basis.y.normalized()
	if outcome.status == &"water":
		_dig_effects(point, up, 0, DIG_RADIUS_RANGE.x)
		return &"well_water"
	var voxel_tool: VoxelTool = current_voxel.get_voxel_tool()
	var below := current_voxel.to_local(point - up * 0.6)
	var down := (current_voxel.global_basis.inverse() * -up).normalized()
	var tier := tool.mining_power if tool != null else 99
	var type_id := _read_best_ore_along_ray(voxel_tool, Vector3i(below.round()), down, 2)
	var drop := _get_ore_drop(type_id)
	if needs_better_pick(type_id, tier):
		drop = _get_ore_drop(0)
	var amount := float(rand_num_gen.randi_range(drop.min_count, drop.max_count)) \
		* (tool.harvest_multiplier if tool != null else 1.0)
	voxel_mined.emit(drop.item_id, floori(amount) + (1 if rand_num_gen.randf() < amount - floorf(amount) else 0), point)
	_dig_effects(point, up, type_id, DIG_RADIUS)
	if outcome.status == &"found":
		return &"well_found"
	return &"too_hard" if needs_better_pick(type_id, tier) else &"well_dug"


## Un golpe de pico de fuerza [power] con [tool] en el tramo [k] de [road] (en current_voxel), dado en
## [point] de normal [normal]: acerca el tramo a su perfil (Road.work_hit). Lo que corta da lo que un
## golpe en el terreno (piedra o la mena de debajo; una veta que pide mejor pico, piedra), con la
## probabilidad de la parte de corte del tramo. Devuelve &"road_work", &"road_piece" (tramo
## terminado), &"road_finished" (calzada terminada), &"road_done" (ya estaba: lo repasa),
## &"road_blocked" (algo estorba encima) o &"" (el terreno no está cargado).
func dig_road(road: Road, k: int, power: float, tool: ItemData, point: Vector3, normal: Vector3) -> StringName:
	last_road = road
	last_road_piece = k
	var body := get_parent() as Node3D
	var outcome := road.work_hit(k, power / DIG_POWER, body)
	match outcome.status:
		&"far":
			return &""
		&"blocked":
			return &"road_blocked"
		&"done":
			_dig_effects(point, normal, 0, DIG_RADIUS_RANGE.x)
			return &"road_done"
	var type_id := 0
	if rand_num_gen.randf() < float(outcome.cut):
		var up: Vector3 = outcome.up
		var voxel_tool: VoxelTool = current_voxel.get_voxel_tool()
		var below := current_voxel.to_local(point - up * 0.6)
		var down := (current_voxel.global_basis.inverse() * -up).normalized()
		var tier := tool.mining_power if tool != null else 99
		type_id = _read_best_ore_along_ray(voxel_tool, Vector3i(below.round()), down, 2)
		var drop := _get_ore_drop(type_id)
		if needs_better_pick(type_id, tier):
			drop = _get_ore_drop(0)
		var amount := float(rand_num_gen.randi_range(drop.min_count, drop.max_count)) \
			* (tool.harvest_multiplier if tool != null else 1.0)
		voxel_mined.emit(drop.item_id, floori(amount) + (1 if rand_num_gen.randf() < amount - floorf(amount) else 0), point)
	elif body is PlanetaryBody:
		Progression.reward(body, &"dig")
	_dig_effects(point, normal, type_id, DIG_RADIUS)
	match outcome.status:
		&"road":
			return &"road_finished"
		&"piece":
			return &"road_piece"
	return &"road_work"


## Si la mena [type_id] pide un pico de más nivel que [tier].
func needs_better_pick(type_id: int, tier: int) -> bool:
	return int(_get_ore_drop(type_id).get("tier", 1)) > tier

## Pica el terreno que se mira desde [origin], en el impacto del golpe del pico (PlayerCombat),
## con la fuerza [power] del golpe y el pico [tool] (su nivel y lo que saca: ItemData.mining_power y
## harvest_multiplier). Devuelve &"dug", &"too_hard" si era una veta que pide mejor pico (da piedra),
## &"sealed" si es roca que no se puede picar mientras viva el guardián de las cuevas
## (CaveGuardian.dig_locked: lo hondo y lo de alrededor de sus sellos) o &"" si no había terreno al
## alcance. Mirando a la boca de un pozo (Well.aimed: aunque el rayo dé en el brocal o el fondo quede
## lejos) o desde dentro de su hueco, cava el pozo (dig_well, last_well): &"well_dug", &"well_found"
## (ha dado con el agua) y &"well_water" (ya la tenía), o &"too_hard". En un tramo de una calzada
## (Road.aimed), lo trabaja (dig_road, last_road): los &"road_*" de dig_road.
func dig_ahead(camera: Camera3D, origin: Vector3, power: float, tool: ItemData = null) -> StringName:
	if power > 0.0:
		var body := get_parent() as Node3D
		var feet := body.global_position if body != null else origin
		var well := Well.aimed(get_tree(), origin, -camera.global_transform.basis.z, DIG_REACH, feet)
		if well != null and well.voxel_terrain() != null:
			current_voxel = well.voxel_terrain()
			current_origin = origin
			current_direction = -camera.global_transform.basis.z
			return dig_well(well, power, tool)
	var result := perform_raycast(origin, camera.global_rotation)
	var terrain := result.target_node as VoxelLodTerrain
	if terrain == null or power <= 0.0:
		return &""
	var guardian := CaveGuardian.of(get_tree())
	if guardian != null and guardian.dig_locked(result.hit_pos):
		_dig_effects(result.hit_pos, result.hit_normal, 1, DIG_RADIUS_RANGE.x)
		return &"sealed"
	current_voxel = terrain
	current_origin = origin
	current_direction = -camera.global_transform.basis.z
	if (result.hit_pos as Vector3).distance_to(origin) <= DIG_REACH:
		var spot := Road.aimed(get_tree(), result.hit_pos)
		if not spot.is_empty():
			return dig_road(spot[0], spot[1], power, tool, result.hit_pos, result.hit_normal)
	var radius := clampf(DIG_RADIUS * pow(power / DIG_POWER, 1.0 / 3.0), DIG_RADIUS_RANGE.x, DIG_RADIUS_RANGE.y)
	var tier := tool.mining_power if tool != null else 99
	var type_id := dig_hole(radius, DIG_REACH, tier, tool.harvest_multiplier if tool != null else 1.0)
	if type_id < 0:
		return &""
	_dig_effects(result.hit_pos, result.hit_normal, type_id, radius)
	return &"too_hard" if needs_better_pick(type_id, tier) else &"dug"


## Allana con la azada el suelo que se mira (TerrainLeveling.aim), en el impacto del golpe
## (PlayerCombat): a la altura de lo de alrededor o, con [to_feet], a la de los pies, con la fuerza
## [strength] de la azada (ItemData.harvest_multiplier). Devuelve &"leveled", &"rock" (rebota en la
## roca: hace falta el pico) o &"" si no había suelo al alcance.
func level_ahead(camera: Camera3D, to_feet: bool, strength: float = 1.0) -> StringName:
	var body := get_parent() as PlanetaryBody
	if body == null:
		return &""
	var aim := TerrainLeveling.aim(body, camera, to_feet)
	if aim.is_empty():
		return &""
	current_voxel = aim.terrain
	if aim.rock:
		_dig_effects(aim.point, aim.normal, 1, DIG_RADIUS_RANGE.x)
		return &"rock"
	if not TerrainLeveling.apply(aim.terrain, aim.center, aim.up, strength):
		return &""
	TerrainLeveling.lift_onto_ground(aim.terrain, body, aim.center, aim.up)
	_dig_effects(aim.point, aim.normal, 0, DIG_RADIUS)
	return &"leveled"


## Lo que se ve y se oye al picar el terreno en [point], de normal [normal]: el golpe del pico y el
## suelo que se rompe, con terrones y polvo de su color. El suelo es el de las pisadas
## (SurfaceAudio); con mena, roca.
func _dig_effects(point: Vector3, normal: Vector3, type_id: int, radius: float) -> void:
	var body := get_parent() as PlanetaryBody
	var up := -body.gravity_direction.normalized() if body != null else Vector3.UP
	var family := &"rock"
	if type_id == 0:
		family = SurfaceAudio.resolve({"position": point, "normal": normal, "collider": current_voxel},
			body.planet if body != null else null, up)
	DigDust.burst(self, point + normal * 0.05, normal, up, DigDust.color_of(family), radius / DIG_RADIUS - 0.3)
	CombatFx.play(&"hit_world", point, {"pitch": randf_range(1.1, 1.3)})
	var impact := StringName("block_impact_%s" % family)
	if AudioManager.has_event(impact):
		AudioManager.play_3d(impact, point, {"volume_offset_db": -4.0, "pitch": randf_range(1.05, 1.25)})
	else:
		# Sin golpe propio (la tierra, la arena, la nieve): el de caer sobre ese suelo, más agudo.
		AudioManager.play_material(&"land", family, point, {"pitch": randf_range(1.1, 1.3)})

## Lanza una bala de cañón desde 'origin' hacia donde mira la cámara. ItemData.damage son los
## julios que descarga POR BLOQUE alcanzado; el tamaño del boquete lo pone el radio de la bala.
func fire_cannonball(camera: Camera3D, origin: Vector3, item: ItemData, planet_node: Node3D,
	blast_radius: float = Cannonball.DEFAULT_RADIUS) -> void:
	if camera == null:
		return

	var energy := Cannonball.DEFAULT_ENERGY_PER_BLOCK
	if item != null and item.damage > 0:
		energy = float(item.damage)

	var ball := Cannonball.new()
	get_tree().current_scene.add_child(ball)
	ball.setup(origin, -camera.global_transform.basis.z, energy, planet_node, blast_radius)


## Recorre 'steps' voxels hacia dentro del rayo y devuelve el type_id del ore dominante (mayor peso).
func _read_best_ore_along_ray(voxel_tool: VoxelTool, start: Vector3i, dir: Vector3, steps: int) -> int:
	var best_id := 0
	var best_w := 0.15
	for i in range(steps + 1):
		var p := start + Vector3i((dir * float(i)).round())
		voxel_tool.channel = VoxelBuffer.CHANNEL_INDICES
		var indices := VoxelTool.u16_indices_to_vec4i(voxel_tool.get_voxel(p))
		voxel_tool.channel = VoxelBuffer.CHANNEL_WEIGHTS
		var weights := VoxelTool.u16_weights_to_color(voxel_tool.get_voxel(p))
		var idx := [indices.x, indices.y, indices.z, indices.w]
		var w := [weights.r, weights.g, weights.b, weights.a]
		for s in 4:
			# Los pesos de escollos, profundidad y sendas no son menas.
			if idx[s] > 0 and idx[s] != SeaRocks.LEGACY_LAYER and idx[s] != UndergroundDepth.LAYER \
					and not TrailGenerator.is_trail_layer(idx[s]) \
					and w[s] > best_w:
				best_w = w[s]
				best_id = idx[s]
	return best_id

func _get_ore_drop(type_id: int) -> Dictionary:
	var fallback := {"item_id": &"stone_01", "min_count": 1, "max_count": 2}
	if type_id == 0:
		return fallback
	var drops: Dictionary = current_voxel.get_meta("ore_drops", {})
	return drops.get(type_id, fallback)
		
## Fin del golpe: uno por clic.
func on_timeout():
	is_attacking = false
	timer.stop()


func perform_raycast(origin: Vector3, rotation: Vector3) -> Dictionary:
	var ray_origin = origin
	
	attack_raycast.global_position = ray_origin
	attack_raycast.target_position = Vector3(0, 0, -1000)
	attack_raycast.global_rotation = rotation
	attack_raycast.enabled = true
	attack_raycast.force_raycast_update()
	
	var out_dictionary = {
		"has_hit": false,
		"target_node": null,
		"hit_pos": Vector3.ZERO,
		"hit_normal": Vector3.ZERO,
		"hit_distance": 0.0
	}
	
	if attack_raycast.is_colliding():
		var hit_point = attack_raycast.get_collision_point()
		var target_node = attack_raycast.get_collider() as Node3D
		var hit_distance = hit_point.distance_to(origin)
		out_dictionary["has_hit"] = true
		out_dictionary["target_node"] = target_node
		out_dictionary["hit_pos"] = hit_point
		out_dictionary["hit_normal"] = attack_raycast.get_collision_normal()
		out_dictionary["hit_distance"] = hit_distance

	return out_dictionary
	

func handle_pickup(camera: Camera3D, origin: Vector3) -> ItemData:
	var forward = -camera.global_transform.basis.z
	var up = camera.global_transform.basis.y
	var right = camera.global_transform.basis.x
	
	var raycast_result = perform_raycast(origin, camera.global_rotation)
	var target_node = raycast_result["target_node"]
	var hit_distance = raycast_result["hit_distance"]

	if target_node == null:
		target_node = cone_raycast(origin, forward, up, right, camera)
		if target_node:
			hit_distance = origin.distance_to(target_node.global_position)
	
	if target_node == null:
		return null
	
	var data: ItemData = null
	if target_node is ItemPhysics:
		data = target_node.item_data
		target_node.queue_free()
	return data


func cone_raycast(origin: Vector3, forward: Vector3, up: Vector3, right: Vector3, camera: Camera3D) -> Node:
	var cone_angle := deg_to_rad(40)
	var ray_length := 10.0
	var rings := 5
	var rays_per_ring := 20
	
	var space_state = camera.get_world_3d().direct_space_state
	var closest_node: Node = null
	var closest_dist := INF
	
	for ring in range(1, rings + 1):
		var ring_angle = cone_angle * (float(ring) / rings)
		
		for i in range(rays_per_ring):
			var rotation_angle = TAU * i / rays_per_ring
			
			var offset = (right * cos(rotation_angle) + up * sin(rotation_angle)) * sin(ring_angle)
			var direction = (forward * cos(ring_angle) + offset).normalized()
			
			var query = PhysicsRayQueryParameters3D.create(origin, origin + direction * ray_length)
			var result = space_state.intersect_ray(query)
			
			if result and result.collider is ItemPhysics:
				var dist = origin.distance_to(result.position)
				if dist < closest_dist:
					closest_dist = dist
					closest_node = result.collider
	
	return closest_node
	
func handle_attack(camera: Camera3D, origin: Vector3) -> Node3D:
	if is_attacking:
		return
	var raycast_result = perform_raycast(origin, camera.global_rotation)
	var target_node = raycast_result["target_node"]
	if target_node == null:
		return
	var hit_distance = raycast_result["hit_distance"]

	var creature := target_node as AmbientAnimal
	if creature != null and creature.active and hit_distance < MELEE_RANGE:
		creature.take_damage(rand_num_gen.randf_range(MELEE_DAMAGE_MIN, MELEE_DAMAGE_MAX), get_parent())
		is_attacking = true
		timer.start(MELEE_COOLDOWN)
		return target_node

	# El terreno solo lo excava el pico, con su golpe (PlayerCombat._harvest).
	is_attacking = true
	timer.start(MELEE_COOLDOWN)

	return target_node
