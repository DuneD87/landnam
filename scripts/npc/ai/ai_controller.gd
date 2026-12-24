extends Node
class_name AIController

## Máquina de estados finita (FSM) para NPCs. Los estados (AIState) se añaden como nodos hijo y se
## auto-registran por su nombre; cada frame update() avanza el estado activo y gestiona transiciones.
## Expone helpers para los estados: proyección sobre la gravedad, distancias al target y evitar agua.

## Velocidad con la que el cuerpo aún gira hacia desired_direction casi sin desplazarse.
const TURN_ONLY_SPEED := 0.01

## Las criaturas ignoran al jugador (consola notarget, para pruebas): ni lo detectan ni lo toman de
## objetivo. A sus compañeros y a los aldeanos sí.
static var ignore_player := false

var npc: CharacterBody3D
var movement: Movement
var gravity_direction: Vector3 = Vector3.DOWN
var desired_direction: Vector3 = Vector3.ZERO
## Hacia dónde quiere mirar el cuerpo cuando no es hacia donde anda (seguir al objetivo durante un
## golpe, encararlo mientras se mueve de lado). ZERO = hacia donde anda. Se limpia en cada update().
var desired_facing: Vector3 = Vector3.ZERO
## Giro máximo hacia desired_facing, en grados/s. 0 = el giro normal del cuerpo.
var turn_rate: float = 0.0
## A quién va (o de quién huye). Ponerlo cuenta como verlo: sabe dónde está en ese momento.
## Si lo liberan (un compañero que se pierde, unos restos), se lee null: un `as`/`is` sobre un objeto
## liberado peta, y se lee desde fuera (NPCController, CompanionFight.hostile, SettlementVillage) en
## cualquier momento del frame.
## Con ignore_player, el jugador no se puede poner de objetivo (se queda en null): ni al verlo, ni al
## recibir sus golpes, ni por el aviso de la manada.
var target: Node3D = null:
	get:
		return target if is_instance_valid(target) else null
	set(value):
		if ignore_player and is_instance_valid(value) and value.is_in_group(&"player"):
			value = null
		target = value
		target_seen = true
		unseen_time = 0.0
var is_attacking: bool = false
## Velocidad del objetivo (m/s), medida de una actualización de IA a la siguiente.
var target_velocity: Vector3 = Vector3.ZERO
## Si ahora mismo percibe al objetivo. Perception lo apaga cuando lo pierde pero aún lo recuerda
## (memory_time): entonces sabe dónde y a qué velocidad iba al verlo por última vez
## (last_seen_position, last_seen_velocity), no dónde está.
var target_seen: bool = true
## Segundos desde que dejó de percibirlo.
var unseen_time: float = 0.0
var last_seen_velocity: Vector3 = Vector3.ZERO
## Dónde lo vio por última vez, en el marco del planeta si lo hay (sobrevive al rebase del origen).
var _last_seen_local: Vector3 = Vector3.INF

var _tracked: Node3D = null
var _tracked_pos: Vector3 = Vector3.ZERO

var _states: Dictionary = {}
var _current_state: AIState = null
var _current_state_name: StringName = &""


func _ready() -> void:
	for child in get_children():
		if child is AIState:
			child.controller = self
			_states[StringName(child.name)] = child


## Añade un estado ya en marcha (los que se montan la primera vez que hacen falta: FeedState).
func add_state(state: AIState) -> void:
	add_child(state)
	state.controller = self
	_states[StringName(state.name)] = state


## Arranca la FSM con el estado inicial (tras asignar npc y movement).
func start(initial_state: StringName) -> void:
	if not _states.has(initial_state):
		push_error("AIController: estado inicial '%s' no encontrado. ¿Está añadido como nodo hijo?" % initial_state)
		return
	_current_state_name = initial_state
	_current_state = _states[initial_state]
	_current_state.enter()


## Avanza el estado activo y gestiona transiciones. Llamar desde NPCController._physics_process.
func update(delta: float) -> void:
	if not _current_state:
		return

	desired_direction = Vector3.ZERO
	desired_facing = Vector3.ZERO
	turn_rate = 0.0
	_track_target(delta)

	var next := _current_state.update(delta)
	if next != &"":
		transition_to(next)


## Fuerza una transición inmediata al estado indicado.
func transition_to(state_name: StringName) -> void:
	if state_name == _current_state_name:
		return
	if not _states.has(state_name):
		push_warning("AIController: intento de transición a estado desconocido '%s'" % state_name)
		return

	if _current_state:
		_current_state.exit()

	_current_state_name = state_name
	_current_state = _states[state_name]
	_current_state.enter()


## Combate activo, si lo hay, para las reacciones y el HUD.
func combat_state() -> CreatureCombatState:
	return _current_state as CreatureCombatState


func get_current_state() -> StringName:
	return _current_state_name


## Proyecta dir sobre el plano perpendicular a gravity_direction.
func project_on_gravity_plane(dir: Vector3) -> Vector3:
	var n := gravity_direction.normalized()
	var projected := dir - n * dir.dot(n)
	if projected.length() < 0.001:
		return Vector3.ZERO
	return projected.normalized()


## Devuelve true si hay target asignado y está dentro de radius metros.
func is_target_within(radius: float) -> bool:
	if not target or not is_instance_valid(target):
		return false
	return npc.global_position.distance_to(target.global_position) <= radius


## Devuelve la distancia al target, o INF si no hay target.
func distance_to_target() -> float:
	if not target or not is_instance_valid(target):
		return INF
	return npc.global_position.distance_to(target.global_position)


## Dónde estará el objetivo dentro de [seconds] si sigue como va, sin pasar de [max_offset] metros
## de donde está.
func predicted_target_position(seconds: float, max_offset: float = 4.0) -> Vector3:
	if not target or not is_instance_valid(target):
		return npc.global_position
	return target.global_position + (target_velocity * seconds).limit_length(max_offset)


## Dónde vio al objetivo por última vez (donde está, si lo ve ahora).
func last_seen_position() -> Vector3:
	if target_seen and target != null and is_instance_valid(target):
		return target.global_position
	if _last_seen_local == Vector3.INF:
		return npc.global_position
	var frame := _frame()
	return frame.to_global(_last_seen_local) if frame != null else _last_seen_local


## Dónde buscarlo si no lo ve: donde lo vio por última vez, seguido en la dirección en que iba lo
## que lleva sin verlo (como mucho [max_lead] segundos y [max_offset] metros).
func search_position(max_lead: float, max_offset: float = 12.0) -> Vector3:
	var lead := minf(unseen_time, max_lead) if not target_seen else 0.0
	return last_seen_position() + (last_seen_velocity * lead).limit_length(max_offset)


## Nodo en cuyo marco se guarda lo recordado: el planeta del NPC (se mueve con el rebase).
func _frame() -> Node3D:
	var npc_controller := npc as NPCController
	return npc_controller.planet as Node3D if npc_controller != null else null


func _track_target(delta: float) -> void:
	if not target or not is_instance_valid(target):
		_tracked = null
		target_velocity = Vector3.ZERO
		return
	if not target_seen:
		# Sin verlo no sabe por dónde va: se queda con lo último que vio; al volver a verlo, la
		# velocidad se mide de nuevo.
		unseen_time += delta
		_tracked = null
		return
	var pos := target.global_position
	if target != _tracked or delta <= 0.0:
		target_velocity = Vector3.ZERO
	else:
		# Suavizado: un tirón de un fotograma (rebase del origen, un golpe) no es una carrera.
		var measured := (pos - _tracked_pos) / delta
		if measured.length() < 40.0:
			target_velocity = target_velocity.lerp(measured, clampf(delta * 8.0, 0.0, 1.0))
	_tracked = target
	_tracked_pos = pos
	var frame := _frame()
	_last_seen_local = frame.to_local(pos) if frame != null else pos
	last_seen_velocity = target_velocity


## Devuelve true si pos está sumergida en el agua del planeta del NPC.
func is_in_water(pos: Vector3) -> bool:
	var p := _get_planet()
	if not p or not p.has_water:
		return false
	var local := pos - p.global_position
	# Los ríos, a su altura, que suele ser de muchos metros sobre el mar (0 si no pasa ninguno por ahí).
	if local.length() <= RiverField.surface_at(p.get_river_network(), local):
		return true
	# En una cueva bajo tierra firme el mar no llega (Planet.is_sea_blocked).
	return local.length() <= (p.radius - p.water_radius) and not p.is_sea_blocked(pos)


## Margen de elevación sobre el nivel del agua por debajo del cual se activan los raycasts de agua.
@export var water_check_margin: float = 20.0
## Y a qué distancia del cauce de un río (m): lo más lejos que mira steer_clear_of_water, con margen.
const RIVER_NEAR := 40.0
## Nada (los esbirros de Cthulhu): el agua no es un sitio que esquivar.
@export var amphibious: bool = false

var _planet_has_water: bool = false
var _planet_water_checked: bool = false

## Devuelve la instancia Planet del NPC, o null.
func _get_planet() -> Planet:
	if not npc is NPCController:
		return null
	var loader = (npc as NPCController).planet
	if not loader:
		return null
	return loader.planet

## Devuelve true si el NPC está cerca del nivel del mar o de un río (chequeo geométrico, sin raycast).
func _near_water_zone() -> bool:
	var p := _get_planet()
	if not _planet_water_checked:
		_planet_has_water = p != null and p.has_water
		_planet_water_checked = true
	if not _planet_has_water or not p:
		return false
	var local := npc.global_position - p.global_position
	var water_surface := p.radius - p.water_radius
	return local.length() <= water_surface + water_check_margin \
		or RiverField.distance_at(p.get_river_network(), local.normalized()) <= RIVER_NEAR


## Raycast vertical desde surface_pos para comprobar si estaría sumergido (tras _near_water_zone()).
func _probe_in_water(surface_pos: Vector3) -> bool:
	var p := _get_planet()
	if not p:
		return false
	# Sin río en esa vertical y muy por encima del mar, no hay agua que buscar con el rayo.
	var local := surface_pos - p.global_position
	if RiverField.surface_at(p.get_river_network(), local) <= 0.0 \
			and (local.length() > p.radius - p.water_radius + water_check_margin or p.is_sea_blocked(surface_pos)):
		return false
	var up := -gravity_direction.normalized()
	var space_state := npc.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(
		surface_pos + up * 50.0,
		surface_pos - up * 100.0
	)
	query.exclude = [npc.get_rid()]
	var hit := space_state.intersect_ray(query)
	if hit.is_empty():
		return false
	return is_in_water(hit.position)


## Escanea 8 direcciones con radios crecientes para hallar la tierra más cercana; ZERO si no hay salida.
func _find_water_exit(origin: Vector3, base_lookahead: float) -> Vector3:
	var up  := -gravity_direction.normalized()
	var ref := Vector3.FORWARD if abs(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT
	var right := up.cross(ref).normalized()
	var fwd   := right.cross(up).normalized()
	for dist in [base_lookahead * 0.5, base_lookahead, base_lookahead * 3.0, base_lookahead * 7.0]:
		for i in range(8):
			var angle := i * PI * 0.25
			var d := (right * cos(angle) + fwd * sin(angle)).normalized()
			if not _probe_in_water(origin + d * dist):
				return project_on_gravity_plane(d)
	return Vector3.ZERO


## Redirige dir para evitar el agua; si el NPC ya está en agua, busca la salida más cercana.
func steer_clear_of_water(dir: Vector3, lookahead: float = 4.0) -> Vector3:
	if amphibious or dir == Vector3.ZERO or not _near_water_zone():
		return dir
	var origin := npc.global_position
	if is_in_water(origin):
		var exit := _find_water_exit(origin, lookahead)
		return exit if exit != Vector3.ZERO else dir
	if not _probe_in_water(origin + dir * lookahead):
		return dir
	var far  := lookahead * 5.0
	var up   := -gravity_direction.normalized()
	var perp := dir.cross(up).normalized()
	for i in range(1, 5):
		var a     := i * PI * 0.25
		var dir_l := (dir * cos(a) - perp * sin(a)).normalized()
		var dir_r := (dir * cos(a) + perp * sin(a)).normalized()
		if not _probe_in_water(origin + dir_l * far):
			return project_on_gravity_plane(dir_l)
		if not _probe_in_water(origin + dir_r * far):
			return project_on_gravity_plane(dir_r)
	return dir
