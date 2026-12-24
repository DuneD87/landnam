class_name PlayerWater
extends RefCounted

## El agua del jugador: el mar con sus olas, los ríos, los pozos y el hielo. Dice si nada, lo hace flotar y lo
## arrastra con la corriente. Lleva el reloj de las olas, que comparten la física y el dibujo.

## El reloj de las olas (s).
var time: float = 0.0
var sampler: WaterHeightSampler
## Suelo de la banquisa; se crea la primera vez que el jugador llega al mar helado.
var _sea_ice_floor: SeaIceFloor
## Lo que se inclina el cuerpo nadando hacia arriba o hacia abajo (rad).
var pitch: float = 0.0
## La lámina en la que está: una esfera con el centro del planeta y este radio.
var surface_radius: float = 0.0
var surface_center: Vector3 = Vector3.ZERO
## Corriente del agua en la posición del jugador, muestreada en update_swimming.
var flow: Vector3 = Vector3.ZERO
## Está en el hueco de un pozo con agua: nadando en él también se trepa por sus paredes (ClimbController).
var in_well: bool = false
## Si los pies estaban dentro del agua en la ultima comprobacion. El chapoteo va en el CRUCE de
## la lamina, no en el estado de nado, que empieza metro y medio mas abajo.
var _feet_in_water: bool = false
var _player: PlayerController


func _init(player: PlayerController) -> void:
	_player = player


## Lleva al nadador a la superficie y lo sube y baja con ella.
func apply_buoyancy(delta: float) -> void:
	var to_center := _player.global_position - surface_center
	var distance := to_center.length()
	var radial_dir := to_center.normalized()
	var surface_offset := distance - (surface_radius - _player.swimming_offset)
	var target_offset := -1.0
	var error := surface_offset - target_offset
	var buoyancy_strength := 1.0
	var damping := 400.0
	var radial_velocity := _player.velocity.dot(radial_dir)
	var correction := (-error * buoyancy_strength - radial_velocity * damping) * delta

	_player.velocity += radial_dir * correction


## Lee las olas del mar de [planet], si tiene.
func follow_planet(planet: Node3D) -> void:
	if planet != null and planet.planet.has_water:
		sampler.setup(planet.water_sphere.quadtree_material, planet.world_map)


## Monta al nadador sobre el agua: la componente tangencial de la corriente se suma a la velocidad
## como una cinta transportadora. La radial se queda fuera porque de esa ya se ocupa
## apply_buoyancy, que clava al jugador en la superficie y lo sube y baja con ella.
func apply_flow() -> void:
	if flow.is_zero_approx():
		return
	var radial_dir := (_player.global_position - surface_center).normalized()
	_player.velocity += flow - radial_dir * flow.dot(radial_dir)


## El reloj de la ola avanza por FOTOGRAMA, no por tick de física. La interpolación de
## física del proyecto suaviza transforms, no uniforms: con la física a 60 Hz y el render
## sin tope, la fase de la ola —y todo lo que la sigue, incluidos los haces de luz— se
## movía a saltos de 60 Hz mientras el resto iba fluido. La física lee esta misma variable,
## así que el muestreo CPU del oleaje y lo que se dibuja siguen sobre un único reloj.
func advance_time(delta: float) -> void:
	if !_player.planet || !_player.planet.planet.has_water || not _player.is_inside_tree():
		return
	time += delta
	var sphere: Variant = _player.planet.water_sphere
	if sphere == null or sphere.mesh_manager == null:
		return
	var mat := sphere.mesh_manager.default_material as ShaderMaterial
	if mat != null:
		mat.set_shader_parameter("water_time", time)


## Dónde está la lámina, si el cuerpo nada en ella y si los oídos están debajo.
func update_swimming() -> void:
	in_well = false
	if _player.planet and _player.is_inside_tree():
		# En el hueco de un pozo con agua se nada en su lámina, que está por encima del mar.
		var well_surface := Well.swim_surface(_player.get_tree(), _player.global_position, _player.planet.global_position)
		if well_surface > 0.0:
			_swim_in_well(well_surface)
			return
	if !_player.planet || !_player.planet.planet.has_water || not _player.is_inside_tree():
		AudioManager.set_underwater(false)
		return

	var to_center := _player.global_position - _player.planet.global_position
	var distance_from_center := to_center.length()
	# El mapa del planeta se hornea en un hilo y puede llegar mucho después de que se monte este
	# sampler. setup() lo captura una sola vez, y sin él get_height_at ignora la máscara de temporal
	# y TODA la familia de olas de orilla: la CPU calcularía oleaje de mar abierto a plena amplitud
	# hasta la playa, en otra fase que la rompiente dibujada. Reasignarlo aquí cuesta nada y es lo
	# mismo que hace OceanSystem con su sampler de la línea de flotación por este motivo exacto.
	sampler.world_map = _player.planet.world_map
	var base_water_radius: float = _player.planet.planet.radius - _player.planet.planet.water_radius
	# Con el cuerpo y la cámara por encima de la ola más alta posible no se resuelve la ola: ni se
	# nada, ni se mojan los pies ni se oye bajo el agua, y no hay corriente que arrastre.
	var ears := _player.camera.global_position if _player.camera else _player.global_position
	var rivers: Dictionary = _player.planet.planet.get_river_network()
	var river := RiverField.surface_at(rivers, to_center)
	var camera_river := RiverField.surface_at(rivers, ears - _player.planet.global_position)
	var reach := base_water_radius + sampler.max_wave_height()
	var wave_height := 0.0
	flow = Vector3.ZERO
	# En una cueva bajo tierra firme el mar no llega (Planet.is_sea_blocked): ni nado ni oído.
	var body_dry := false
	var ears_dry := false
	if distance_from_center <= reach or ears.distance_to(_player.planet.global_position) <= reach:
		body_dry = _player.planet.planet.is_sea_blocked(_player.global_position)
		ears_dry = _player.planet.planet.is_sea_blocked(ears)
		wave_height = sampler.get_height_at(_player.global_position, time, _player.planet.global_pos)
		# La corriente sale del mismo muestreo, sin coste extra.
		if not body_dry:
			flow = sampler.last_flow

	var water_surface_radius := base_water_radius + wave_height
	if river > water_surface_radius:
		water_surface_radius = river
		body_dry = false
		flow = Vector3.ZERO
	surface_radius = water_surface_radius
	# Banquisa: el hielo del mar apaga el oleaje y SeaIceFloor pone suelo bajo los pies.
	var on_ice := _follow_sea_ice(base_water_radius) and river <= 0.0
	# Para la muestra del frame siguiente: la profundidad no se sabe hasta tener la superficie.
	sampler.flow_depth = maxf(surface_radius - distance_from_center, 0.0)
	var mat = _player.planet.water_sphere.mesh_manager.default_material as ShaderMaterial
	mat.set_shader_parameter("water_time", time)
	surface_center = _player.planet.global_position
	# En un compartimento seco de un barco el agua no existe: sin nado bajo la superficie.
	_player.movement.is_swimming = distance_from_center <= (surface_radius - _player.swimming_offset) \
		and not GridManager.is_point_in_dry_interior(_player.global_position) and not on_ice and not body_dry

	# Chapoteo al cruzar la lámina con los pies. El origen del cuerpo está en los pies, así que la
	# comparación es directa; el nado no sirve de disparador porque arranca mucho más abajo.
	_wet_feet(distance_from_center <= surface_radius and not on_ice and not body_dry,
		to_center / maxf(distance_from_center, 0.001))

	# En un salto de agua los oídos pueden estar en otro nivel que los pies.
	var camera_surface := maxf(camera_river, base_water_radius + wave_height)
	AudioManager.set_underwater(not on_ice and (not ears_dry or camera_river > 0.0) \
		and ears.distance_to(surface_center) <= camera_surface)


## Avisa al cruzar los pies la lámina, para el chapoteo (Movement.water_crossed).
func _wet_feet(wet: bool, up: Vector3) -> void:
	if wet == _feet_in_water:
		return
	_feet_in_water = wet
	_player.movement.water_crossed.emit(absf(_player.movement.velocity.dot(up)), wet)


## Nada en el agua de un pozo (Well.swim_surface): la misma superficie esférica que el mar, con el
## radio de su lámina (que es horizontal: perpendicular a la radial), sin olas ni corriente. Flotar,
## bucear, ahogarse, mojarse y el chapoteo van como en el mar.
func _swim_in_well(well_radius: float) -> void:
	in_well = true
	var center := _player.planet.global_position
	var distance := _player.global_position.distance_to(center)
	flow = Vector3.ZERO
	surface_radius = well_radius
	surface_center = center
	sampler.flow_depth = maxf(well_radius - distance, 0.0)
	_player.movement.is_swimming = distance <= well_radius - _player.swimming_offset
	_wet_feet(distance <= well_radius, (_player.global_position - center) / maxf(distance, 0.001))
	var ears := _player.camera.global_position if _player.camera else _player.global_position
	AudioManager.set_underwater(ears.distance_to(center) <= well_radius \
		and Well.swim_surface(_player.get_tree(), ears, center) > 0.0)


## Coloca el suelo de la banquisa bajo el jugador si el mar está helado donde pisa. Devuelve true
## si camina sobre el hielo: sobre un témpano (SeaIceFloes) o sobre la banquisa cerrada. Témpanos y
## suelo van en su propia capa, que solo el jugador añade a su máscara.
func _follow_sea_ice(sea_radius: float) -> bool:
	var floes: SeaIceFloes = _player.planet.sea_ice_floes
	var on_floe := false
	if floes != null:
		_player.collision_mask |= PhysicsLayers.SEA_ICE_FLOOR
		on_floe = not floes.floe_under(_player.global_position).is_empty()
	var min_ice := SeaIceFloor.PACK_ICE if floes != null else SeaIceFloor.MIN_ICE
	if sampler.last_ice < min_ice and _sea_ice_floor == null:
		return on_floe
	if _sea_ice_floor == null:
		_sea_ice_floor = SeaIceFloor.new()
		_player.get_parent().add_child(_sea_ice_floor)
		_player.collision_mask |= PhysicsLayers.SEA_ICE_FLOOR
	var on_pack := _sea_ice_floor.follow(_player.global_position, _player.planet.global_position, sea_radius,
		sampler.last_ice, min_ice)
	return on_pack or on_floe


## Nadando junto a un témpano, saltar lo sube encima (el canto asoma medio metro sobre el agua y a
## nado no se puede saltar). Devuelve true si ha subido.
func try_haul_out() -> bool:
	var floes: SeaIceFloes = _player.planet.sea_ice_floes
	if floes == null:
		return false
	var point := floes.haul_out_point(_player.global_position)
	if not point.is_finite():
		return false
	_player.global_position = point
	_player.velocity = Vector3.ZERO
	_player.movement.velocity = Vector3.ZERO
	_player.reset_physics_interpolation()
	return true


## El cuerpo derecho otra vez: al salir del agua, al reaparecer o al cargar.
func reset_pitch() -> void:
	pitch = 0.0
	_player.player_model.rotation = Vector3.ZERO


## Nadando, el cuerpo se inclina hacia donde mira la cámara.
func apply_pitch(input_dir: Vector3, delta: float) -> void:
	var vertical_component = 0.0
	if input_dir.length() > 0.1:
		var camera_forward = -_player.camera.global_transform.basis.z
		var camera_pitch = asin(clamp(camera_forward.dot(_player.gravity_direction), -1.0, 1.0))
		vertical_component = camera_pitch * 0.5

	var target_pitch = 0.0
	if abs(vertical_component) > 0.1:
		var most := deg_to_rad(_player.swimming_pitch_angle)
		target_pitch = clamp(vertical_component * most, -most, most)

	pitch = lerp(pitch, target_pitch, delta * _player.swimming_rotation_speed)
	_player.player_model.rotation = Vector3(pitch, 0, 0)
