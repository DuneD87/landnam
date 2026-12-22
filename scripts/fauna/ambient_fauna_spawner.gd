class_name AmbientFaunaSpawner extends Node3D

## Bounded, reusable population around an observer. No water/flight/ground logic here.
## Parent this under the planet so origin rebases move the entire pool exactly once.
var profile: AmbientFaunaProfile
var habitat: AmbientFaunaHabitat
var observer: Node3D
var _pool: Array[AmbientAnimal] = []
## Las del pool que están dormidas (AmbientAnimal.dormant): se miran en cada tick para despertarlas
## en cuanto asoman en cámara o se acerca el observador.
var _dormant: Array[AmbientAnimal] = []
var _rng := RandomNumberGenerator.new()
var _elapsed: float = 0.0
## Espera añadida (s) mientras la especie no encuentra dónde salir y no tiene a nadie en juego: las
## de costa y mar, tierra adentro, muestreaban en cada pasada sin colocar nada. Se dobla en cada
## pasada vacía hasta IDLE_WAIT_MAX y vuelve a cero en cuanto el muestreo da un punto o el
## observador se aleja de donde empezó a esperar.
var _idle_wait: float = 0.0
var _idle_from := Vector3.ZERO
const IDLE_WAIT_MAX := 4.0
## Hasta dónde (m) sigue en juego una criatura con rastro fresco (AmbientAnimal.tracked) aunque
## pase de recycle_distance: lo que da tiempo a seguir a una presa herida.
const TRACKED_RANGE := 600.0

## Presupuesto COMPARTIDO por todas las especies y por todos los ticks de recuperación de
## un frame. Una consulta/alta individual no se puede interrumpir; se deja de iniciar trabajo
## nuevo al agotarlo. Evita sumar los 6–8 intentos de cada especie en una misma tanda.
const FRAME_BUDGET_USEC := 2000
static var _budget_frame: int = -1
static var _budget_spent_usec: int = 0

## Grupo de todos los spawners en juego, para los informes de la consola.
const GROUP := &"fauna_spawner"

## Fotograma en que le toca precalentar al siguiente spawner (ver _prewarm): una especie por fotograma.
static var _prewarm_next_frame: int = 0

## Fracción de la población de cada perfil que se mantiene, según las opciones gráficas
## (SettingsManager). Al bajarla, el siguiente barrido libera los nodos sobrantes.
static var population_scale: float = 1.0
## 0..1: silencio antes de un monstruo (CthulhuDirector). Quita esa parte de la actividad: los que
## sobran se van como al anochecer (las aves echan a volar, los peces se alejan) y no salen otros.
static var hush: float = 0.0


func setup(settings: AmbientFaunaProfile, environment: AmbientFaunaHabitat,
		player: Node3D) -> void:
	profile = settings
	habitat = environment
	observer = player
	_rng.randomize()
	# Las especies se crean juntas al cargar el planeta; no deben vencer todas a la vez.
	_elapsed = -float(get_instance_id() % 17) / 17.0 * maxf(profile.update_interval, 0.05)
	add_to_group(GROUP)
	_prewarm.call_deferred()


## Crea por adelantado, al cargar el planeta, la primera criatura del pool de la especie. Con ventana,
## la primera instancia de cada especie en la partida costaba hasta 75 ms (la primera tortuga: 73 ms
## medidos, frente a 0,1 ms sin ventana) y caía en mitad del juego. Una especie por fotograma, para no
## sumarlas todas en uno. Diferido: los spawners terrestres reciben animal_scene después de setup.
func _prewarm() -> void:
	var frame := maxi(Engine.get_process_frames() + 1, _prewarm_next_frame)
	_prewarm_next_frame = frame + 1
	while is_inside_tree() and Engine.get_process_frames() < frame:
		await get_tree().process_frame
	if not is_inside_tree() or profile == null or profile.animal_scene == null:
		return
	if not _pool.is_empty() or target_population() <= 0:
		return
	var start := Time.get_ticks_usec()
	_get_available_animal()
	DebugStats.report_cost(&"fauna:precalentado", Time.get_ticks_usec() - start)


func _physics_process(delta: float) -> void:
	if profile == null or habitat == null or not is_instance_valid(observer):
		return
	if GameManager.current_state != GameManager.State.PLAYING:
		for animal in _pool:
			if animal.active:
				animal.deactivate()
		return
	_wake_dormant()
	_elapsed += delta
	if _idle_wait > 0.0 and observer.global_position.distance_to(_idle_from) > profile.spawn_radius * 0.25:
		_idle_wait = 0.0
	if _elapsed < maxf(profile.update_interval, 0.05) + _idle_wait:
		return
	var frame := Engine.get_process_frames()
	if frame != _budget_frame:
		_budget_frame = frame
		_budget_spent_usec = 0
	if _budget_spent_usec >= FRAME_BUDGET_USEC:
		return # Sigue vencido y reintenta en el siguiente frame.
	_elapsed = 0.0
	var start := Time.get_ticks_usec()
	update_population(start + FRAME_BUDGET_USEC - _budget_spent_usec)
	var elapsed := Time.get_ticks_usec() - start
	_budget_spent_usec += elapsed
	DebugStats.report_cost(&"fauna:spawner", elapsed)


## Al cargar una partida: todas al pool, también los cadáveres. Las de antes no son de esa partida y se
## quedarían sin suelo al cambiar el terreno. Salen otras cuando lo haya.
func reset() -> void:
	for animal in _pool:
		if animal.in_play():
			animal.deactivate()
	_dormant.clear()
	_idle_wait = 0.0


## Población del perfil con la escala de las opciones; una especie presente no baja de uno.
func target_population() -> int:
	if profile.population <= 0:
		return 0
	return maxi(1, roundi(profile.population * population_scale))


## Parte de la población activa ahora donde está el observador (noche, estación), 0..1. El
## spawner cuelga del terreno del planeta, cuyo origen es el centro del planeta.
func activity() -> float:
	var planet := get_parent() as Node3D
	if planet == null or not is_instance_valid(observer):
		return 1.0 - hush
	return profile.activity_at(observer.global_position - planet.global_position) * (1.0 - hush)


func update_population(deadline_usec: int = 0) -> void:
	if profile.animal_scene == null:
		return
	# Reducing the configured population also releases the surplus pool nodes.
	var population := target_population()
	while _pool.size() > population:
		var surplus: AmbientAnimal = _pool.pop_back()
		_dormant.erase(surplus)
		surplus.queue_free()
	# Los que están en juego con la actividad de ahora; el pool se queda entero para cuando vuelva.
	var active_target := mini(population, roundi(population * activity()))
	var count := 0
	var recycle := maxf(profile.recycle_distance, profile.spawn_radius + 5.0)
	for animal in _pool:
		if not animal.in_play():
			continue
		var distance := observer.global_position.distance_to(animal.global_position)
		if distance > recycle and (distance > recycle * 1.5 or not _in_view(animal.global_position)) \
				and not (distance < TRACKED_RANGE and animal.tracked()):
			animal.deactivate()
		else:
			if animal.update_dormancy(distance):
				if not _dormant.has(animal):
					_dormant.append(animal)
			else:
				animal.set_detail(distance)
			count += 1
	count = _retire_surplus(count, active_target)
	var activated := 0
	var sampled := 0
	var found := false
	for _attempt in profile.attempts_per_update:
		if count >= active_target or activated >= profile.activations_per_update:
			break
		if deadline_usec > 0 and Time.get_ticks_usec() >= deadline_usec:
			break
		var sample_start := Time.get_ticks_usec()
		var candidate: Variant = habitat.sample_spawn(observer.global_position, profile, _rng)
		var sample_cost := Time.get_ticks_usec() - sample_start
		sampled += 1
		DebugStats.report_cost(&"fauna:spawner/muestreo", sample_cost)
		if DebugStats.profiling:
			DebugStats.report_cost(StringName("fauna:muestreo/" + name), sample_cost)
		if not candidate is Vector3:
			continue
		found = true
		var point: Vector3 = candidate
		# Habitats can project onto terrain or water after sampling. Enforce both
		# bounds on the final position as well, before expensive collision checks.
		var spawn_distance := point.distance_to(observer.global_position)
		if spawn_distance < maxf(0.0, profile.spawn_min_distance) or spawn_distance > profile.spawn_radius:
			continue
		if (not profile.spawn_in_view and _in_view(point)) or _crowded(point):
			continue
		var check_start := Time.get_ticks_usec()
		var valid := habitat.is_spawn_valid(point, profile.clearance)
		DebugStats.report_cost(&"fauna:spawner/validacion", Time.get_ticks_usec() - check_start)
		if not valid:
			continue
		var activation_start := Time.get_ticks_usec()
		var animal := _get_available_animal()
		var instance_end := Time.get_ticks_usec()
		DebugStats.report_cost(&"fauna:spawner/instancia", instance_end - activation_start)
		if animal == null:
			break
		animal.profile = profile
		animal.activate(point, habitat, _rng)
		DebugStats.report_cost(StringName("fauna:activar/" + name), Time.get_ticks_usec() - instance_end)
		DebugStats.report_cost(&"fauna:spawner/alta", Time.get_ticks_usec() - activation_start)
		count += 1
		activated += 1
		count += _spawn_group(animal, point, active_target - count)
	if count == 0 and sampled > 0 and not found:
		if _idle_wait <= 0.0:
			_idle_from = observer.global_position
		_idle_wait = clampf(_idle_wait * 2.0, maxf(profile.update_interval, 0.05), IDLE_WAIT_MAX)
	else:
		_idle_wait = 0.0


## Con menos actividad (anochece, llega el invierno) sobran ejemplares. Los que no se ven y no
## están encima del observador (spawn_min_distance: un oso que pelea a su espalda no se esfuma) se
## retiran ya. Si aún sobran, tantos como sobren de los que están a la vista se van por su cuenta
## (retire: las aves echan a volar y se pierden de vista) y se retiran en cuanto dejan de verse.
## Ninguno desaparece delante de la cámara.
func _retire_surplus(count: int, active_target: int) -> int:
	if count <= active_target:
		return count
	var near := maxf(0.0, profile.spawn_min_distance)
	var leaving := 0
	for animal in _pool:
		if count - leaving <= active_target:
			break
		if not animal.active or not animal.in_play() or animal.tracked():
			continue
		var where := animal.global_position
		if not _in_view(where) and where.distance_to(observer.global_position) > near:
			animal.deactivate()
			count -= 1
		elif animal.retiring:
			leaving += 1
	for animal in _pool:
		if count - leaving <= active_target:
			break
		if animal.active and animal.in_play() and not animal.retiring and not animal.tracked() \
				and _in_view(animal.global_position):
			animal.retire()
			leaving += 1
	return count


## Los compañeros de [leader] si la especie sale en grupo (group_size): cerca de él, y se unen a
## él (join_group: su misma casa, para que deambulen juntos). Como mucho [room]. Devuelve cuántos
## han salido.
func _spawn_group(leader: AmbientAnimal, point: Vector3, room: int) -> int:
	var extra := mini(_rng.randi_range(profile.group_size.x, profile.group_size.y) - 1, room)
	var placed := 0
	for i in extra:
		for _try in 4:
			var near: Variant = habitat.sample_near(point, profile.group_spread, profile, _rng)
			if not near is Vector3 or (not profile.spawn_in_view and _in_view(near)) \
					or not habitat.is_spawn_valid(near, profile.clearance):
				continue
			var member := _get_available_animal()
			if member == null:
				return placed
			member.profile = profile
			member.activate(near, habitat, _rng)
			member.join_group(leader)
			placed += 1
			break
	return placed


func _crowded(point: Vector3) -> bool:
	if profile.min_spacing <= 0.0:
		return false
	for animal in _pool:
		if animal.in_play() and animal.global_position.distance_squared_to(point) < profile.min_spacing ** 2:
			return true
	return false


func _get_available_animal() -> AmbientAnimal:
	for animal in _pool:
		if not animal.in_play():
			return animal
	var node := profile.animal_scene.instantiate()
	var animal := node as AmbientAnimal
	if animal == null:
		push_error("Ambient fauna scenes must extend AmbientAnimal")
		node.free()
		return null
	add_child(animal)
	animal.deactivate()
	_pool.append(animal)
	return animal


func _wake_dormant() -> void:
	for i in range(_dormant.size() - 1, -1, -1):
		var animal := _dormant[i]
		if not animal.dormant:
			_dormant.remove_at(i)
			continue
		var distance := observer.global_position.distance_to(animal.global_position)
		if not animal.update_dormancy(distance):
			_dormant.remove_at(i)
			animal.set_detail(distance)


func _in_view(point: Vector3) -> bool:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return false
	# Include a margin so a tail cannot visibly pop in at the edge of the screen.
	var margin := profile.view_margin if profile.view_margin >= 0.0 else profile.clearance
	for plane in camera.get_frustum():
		if plane.distance_to(point) > margin:
			return false
	return true
