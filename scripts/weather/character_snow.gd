class_name CharacterSnow
extends Node3D

## Nieve sobre las personas y los animales que acompañan, y el vaho de la respiración con frío.
##
## Nieve: cada personaje cercano (jugador, aldeanos, compañeros y animales que acompañan) lleva cuánta
## nieve se le ha posado (0..1). Sube mientras le nieva encima al aire libre (la rejilla de techos de
## WeatherOcclusionField, exposure_at) y se va despacio al escampar, deprisa bajo techo y muy deprisa
## junto al fuego (Campfire, Furnace: heat_at). Se dibuja con body_snow.gdshaderinc: una capa encima
## (body_snow_overlay.gdshader, material_overlay) en las mallas opacas, y en su propio color en el
## pelo y las pieles con tarjetas (human_hair, fur_*), que reciben el mismo parámetro por instancia.
##
## Vaho: con frío (el de la nieve del clima, con la estación) los humanos echan una bocanada cada pocos
## segundos, más a menudo corriendo: unas pocas partículas que salen de la boca hacia delante, crecen y
## se deshacen. Un emisor de un solo disparo por persona, que se recoloca en cada respiración.

const GROUPS: Array[StringName] = [&"player", &"villager", &"companion", &"animal_companion"]
const OVERLAY_SHADER := preload("res://shaders/character/body_snow_overlay.gdshader")
const PARTICLE_SHADER := preload("res://shaders/weather/weather_particle.gdshader")
const HEAD_BONE := &"mixamorig_Head"
## Cada cuánto (s) se recalcula la nieve de cada uno y se miran los grupos.
const TICK := 0.25
## Cada cuánto (s) se vuelven a buscar las mallas de un personaje (la ropa cambia).
const MESH_RESCAN := 3.0
## Hasta dónde (m, desde la cámara) se lleva la cuenta; más allá no se ve.
const REACH := 45.0
## Por encima de esta nieve se dibuja la capa (por debajo se quita: no pagar el pase de más).
const MIN_SHOWN := 0.004
## La boca respecto al hueso de la cabeza, en el espacio del cuerpo (m, +Z delante, +Y arriba).
const MOUTH_OFFSET := Vector3(0.0, 0.035, 0.12)

## Segundos de nevada fuerte al aire libre hasta quedar cubierto del todo.
@export var settle_time: float = 150.0
## Segundos que tarda en irse toda al aire libre sin nevar, bajo techo y junto a un fuego que calienta 1.
@export var melt_time_outdoors: float = 900.0
@export var melt_time_sheltered: float = 200.0
@export var melt_time_fire: float = 25.0
## Frío (grados por debajo de la cota de nieve) al que empieza a verse el vaho y al que se ve entero.
@export var breath_cold_start: float = 9.0
@export var breath_cold_full: float = 1.0
## Segundos entre respiraciones, quieto y a la carrera.
@export var breath_period_idle: float = 3.6
@export var breath_period_run: float = 1.5

var _weather: WeatherController
var _field: WeatherOcclusionField
var _planet: Planet
var _planet_center: Vector3
var _overlay: ShaderMaterial
var _breath_mesh: QuadMesh
var _breath_draw: ShaderMaterial
## Por id de instancia: {node, amount, meshes, overlaid, rescan, skeleton, head, next_breath, emitter}.
var _entries: Dictionary = {}
var _timer := 0.0
var _fires: Array[Node3D] = []


func setup(weather: WeatherController, field: WeatherOcclusionField, planet_center: Vector3) -> void:
	_weather = weather
	_field = field
	_planet_center = planet_center
	top_level = true
	_overlay = ShaderMaterial.new()
	_overlay.shader = OVERLAY_SHADER
	_breath_draw = ShaderMaterial.new()
	_breath_draw.shader = PARTICLE_SHADER
	_breath_draw.set_shader_parameter("albedo_tex", WeatherParticles._get_dot_texture())
	_breath_draw.set_shader_parameter("streak_mode", 0.0)
	_breath_draw.set_shader_parameter("occ_enabled", 0.0)
	_breath_draw.set_shader_parameter("soft_fade_distance", 0.2)
	_breath_draw.set_shader_parameter("near_fade", Vector2(0.5, 1.6))
	_breath_mesh = QuadMesh.new()
	_breath_mesh.size = Vector2(0.22, 0.22)
	_breath_mesh.material = _breath_draw


func set_planet(planet: Planet) -> void:
	_planet = planet


func set_planet_center(c: Vector3) -> void:
	_planet_center = c


## Luz del sol/luna sobre el vaho (la misma que la precipitación).
func set_sun_light(c: Color) -> void:
	if _breath_draw != null:
		_breath_draw.set_shader_parameter("sun_light", Vector3(c.r, c.g, c.b))


## Nieve que lleva [node] (0..1); 0 si no se le lleva la cuenta.
func amount_of(node: Node) -> float:
	var entry: Dictionary = _entries.get(node.get_instance_id(), {})
	return float(entry.get("amount", 0.0))


## Fija la nieve de todos los que se llevan (consola: snow body).
func set_all(amount: float) -> void:
	for id in _entries:
		_entries[id].amount = clampf(amount, 0.0, 1.0)
	_timer = 0.0


func _process(delta: float) -> void:
	if _weather == null or not is_instance_valid(_weather):
		return
	_timer -= delta
	if _timer <= 0.0:
		var _t0 := Time.get_ticks_usec()
		_tick(TICK - _timer)
		_timer = TICK
		DebugStats.report_cost(&"clima:nieve_personajes", Time.get_ticks_usec() - _t0)
	_breathe()


func _tick(dt: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var eye := cam.global_position
	var world_dt := dt * maxf(WorldTime.speed, 1.0)
	var snowfall := clampf(_weather.get_local_precipitation().y, 0.0, 1.0)
	_fires.clear()
	for group in [Campfire.GROUP, Furnace.GROUP]:
		for node in get_tree().get_nodes_in_group(group):
			if node is Node3D and node.get(&"lit"):
				_fires.append(node)
	var seen := {}
	for group in GROUPS:
		for node in get_tree().get_nodes_in_group(group):
			var body := node as Node3D
			if body == null or not body.is_inside_tree() or seen.has(body.get_instance_id()):
				continue
			if body.global_position.distance_squared_to(eye) > REACH * REACH:
				continue
			seen[body.get_instance_id()] = true
			_update_entry(body, world_dt, dt, snowfall)
	for id in _entries.keys():
		if not seen.has(id):
			_drop(id)


func _update_entry(body: Node3D, world_dt: float, dt: float, snowfall: float) -> void:
	var id := body.get_instance_id()
	var entry: Dictionary = _entries.get(id, {})
	if entry.is_empty():
		entry = {"node": body, "amount": 0.0, "meshes": [], "overlaid": false, "rescan": 0.0,
			"skeleton": null, "head": -1, "next_breath": randf() * breath_period_idle, "emitter": null,
			"cold": -100.0}
		_entries[id] = entry
	entry.rescan -= dt
	if entry.rescan <= 0.0:
		entry.rescan = MESH_RESCAN
		_collect_meshes(entry)

	var pos := body.global_position
	var up := pos - _planet_center
	up = up.normalized() if up.length_squared() > 0.0001 else Vector3.UP
	var exposure := _field.exposure_at(pos + up * 1.6, 0.3) if _field != null else 1.0
	var heat := 0.0
	for fire in _fires:
		if is_instance_valid(fire):
			heat = maxf(heat, float(fire.call(&"heat_at", pos)))
	var climate: ClimateField = _planet.climate if _planet != null else null
	entry.cold = climate.snow_coldness(pos - _planet_center) if climate != null and climate.enabled else -100.0

	var amount: float = entry.amount
	if snowfall > 0.01 and exposure > 0.5 and heat < 0.15:
		amount += world_dt * snowfall * exposure / maxf(settle_time, 0.01)
	elif amount > 0.0:
		var melt := melt_time_outdoors if exposure > 0.5 else melt_time_sheltered
		if heat > 0.05:
			melt = minf(melt, melt_time_fire / clampf(heat, 0.05, 1.0))
		# Tierra templada: lo que traía encima se funde enseguida.
		if climate != null and entry.cold < climate.snow_start - 12.0:
			melt = minf(melt, 120.0)
		amount -= world_dt / maxf(melt, 0.01)
	amount = clampf(amount, 0.0, 1.0)
	entry.amount = amount
	_show(entry, up, amount)


## Pone o quita la capa y empuja la nieve a todas las mallas del personaje.
func _show(entry: Dictionary, up: Vector3, amount: float) -> void:
	var shown := amount > MIN_SHOWN
	var value := Vector4(up.x, up.y, up.z, amount if shown else 0.0)
	for item: Array in entry.meshes:
		# Ropa quitada o personaje muerto: la malla puede estar ya liberada (no se puede ni convertir).
		if not is_instance_valid(item[0]):
			continue
		var mesh := item[0] as GeometryInstance3D
		if shown or entry.overlaid:
			mesh.set_instance_shader_parameter(&"body_snow", value)
		if not item[1]:
			continue
		if shown and mesh.material_overlay == null:
			mesh.material_overlay = _overlay
		elif not shown and mesh.material_overlay == _overlay:
			mesh.material_overlay = null
	entry.overlaid = shown


## Mallas del personaje: [malla, admite capa encima]. Las que tienen transparencia (pelo, pieles con
## tarjetas, ojos, cejas) no la admiten: llevan la nieve en su propio shader.
func _collect_meshes(entry: Dictionary) -> void:
	var body: Node3D = entry.node
	var meshes: Array = []
	for child in body.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		if mesh.mesh == null:
			continue
		meshes.append([mesh, _accepts_overlay(mesh)])
	# Las que ya no están (ropa quitada): sin capa nuestra.
	for item: Array in entry.meshes:
		if not is_instance_valid(item[0]):
			continue
		var old := item[0] as GeometryInstance3D
		if not meshes.any(func(m: Array) -> bool: return m[0] == old) \
				and old.material_overlay == _overlay:
			old.material_overlay = null
	entry.meshes = meshes
	if not is_instance_valid(entry.skeleton):
		entry.skeleton = null
		entry.head = -1
		for child in body.find_children("*", "Skeleton3D", true, false):
			var skeleton := child as Skeleton3D
			var head := skeleton.find_bone(HEAD_BONE)
			if head >= 0:
				entry.skeleton = skeleton
				entry.head = head
				break


static func _accepts_overlay(mesh: MeshInstance3D) -> bool:
	for s in mesh.get_surface_override_material_count():
		var mat := mesh.get_active_material(s)
		if mat == null:
			continue
		var base := mat as BaseMaterial3D
		if base != null and base.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			return false
		var shader_mat := mat as ShaderMaterial
		if shader_mat != null and shader_mat.shader != null:
			var shader := shader_mat.shader
			if shader.code.contains("ALPHA") or shader.code.contains("body_snow") \
					or shader.resource_path.contains("hair") or shader.resource_path.contains("fur"):
				return false
	return true


func _drop(id: int) -> void:
	var entry: Dictionary = _entries[id]
	for item: Array in entry.meshes:
		if is_instance_valid(item[0]):
			var mesh := item[0] as GeometryInstance3D
			if mesh.material_overlay == _overlay:
				mesh.material_overlay = null
			if entry.overlaid:
				mesh.set_instance_shader_parameter(&"body_snow", Vector4(0.0, 1.0, 0.0, 0.0))
	if is_instance_valid(entry.emitter):
		(entry.emitter as Node).queue_free()
	_entries.erase(id)


## Vaho: suelta la bocanada de quien le toque respirar.
func _breathe() -> void:
	if _planet == null or not _planet.climate.enabled:
		return
	var now := Time.get_ticks_msec() * 0.001
	var climate: ClimateField = _planet.climate
	for id in _entries:
		var entry: Dictionary = _entries[id]
		if now < entry.next_breath or entry.head < 0:
			continue
		if not is_instance_valid(entry.node) or not is_instance_valid(entry.skeleton):
			continue
		var body: Node3D = entry.node
		var cold_gap := climate.snow_start - float(entry.cold)
		var vapor := 1.0 - smoothstep(breath_cold_full, breath_cold_start, cold_gap)
		var speed := 0.0
		if body is CharacterBody3D:
			speed = (body as CharacterBody3D).velocity.length()
		var run := smoothstep(1.5, 5.5, speed)
		entry.next_breath = now + lerpf(breath_period_idle, breath_period_run, run) * randf_range(0.85, 1.15)
		if vapor <= 0.02 or _swimming(body):
			continue
		_puff(entry, vapor, run)


static func _swimming(body: Node3D) -> bool:
	var movement: Variant = body.get(&"movement")
	return movement != null and bool(movement.get(&"is_swimming"))


func _puff(entry: Dictionary, vapor: float, run: float) -> void:
	var skeleton: Skeleton3D = entry.skeleton
	var head: int = entry.head
	# Del espacio del cuerpo (el de reposo, +Z delante) al de la pose: la boca sigue a la cabeza.
	var rest := skeleton.get_bone_global_rest(head)
	var pose := skeleton.get_bone_global_pose(head)
	var to_pose := pose * rest.affine_inverse()
	var mouth := skeleton.global_transform * (to_pose * (rest.origin + MOUTH_OFFSET))
	var forward := (skeleton.global_transform.basis * (to_pose.basis * Vector3.BACK)).normalized()
	var up := (mouth - _planet_center).normalized()
	if not is_instance_valid(entry.emitter):
		entry.emitter = _make_emitter()
	var emitter: GPUParticles3D = entry.emitter
	var side := up.cross(forward)
	if side.length_squared() < 0.0001:
		side = up.cross(Vector3.RIGHT)
	var basis := Basis(side.normalized(), up, side.normalized().cross(up))
	if basis.z.dot(forward) < 0.0:
		basis = Basis(-basis.x, basis.y, -basis.z)
	emitter.global_transform = Transform3D(basis, mouth)
	var proc := emitter.process_material as ParticleProcessMaterial
	# El aliento caliente sube un poco; a la carrera sale con más fuerza.
	proc.gravity = up * 0.25
	proc.initial_velocity_min = lerpf(0.35, 0.7, run)
	proc.initial_velocity_max = lerpf(0.6, 1.1, run)
	emitter.amount_ratio = clampf(vapor, 0.2, 1.0)
	emitter.restart()
	emitter.emitting = true


func _make_emitter() -> GPUParticles3D:
	var emitter := GPUParticles3D.new()
	emitter.name = "Breath"
	emitter.local_coords = false
	emitter.one_shot = true
	emitter.amount = 7
	emitter.lifetime = 1.7
	emitter.explosiveness = 0.55
	emitter.emitting = false
	emitter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	emitter.visibility_aabb = AABB(Vector3(-2, -2, -2), Vector3(4, 4, 4))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.02
	pm.direction = Vector3(0.0, -0.25, 1.0)
	pm.spread = 16.0
	pm.damping_min = 0.4
	pm.damping_max = 0.8
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.35))
	grow.add_point(Vector2(1.0, 1.7))
	var grow_tex := CurveTexture.new()
	grow_tex.curve = grow
	pm.scale_min = 0.8
	pm.scale_max = 1.2
	pm.scale_curve = grow_tex
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.15, 1.0])
	grad.colors = PackedColorArray([Color(1, 1, 1, 0), Color(0.95, 0.97, 1.0, 0.3), Color(1, 1, 1, 0)])
	var ramp := GradientTexture1D.new()
	ramp.gradient = grad
	pm.color_ramp = ramp
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.6
	pm.turbulence_noise_scale = 2.0
	emitter.process_material = pm
	emitter.draw_pass_1 = _breath_mesh
	add_child(emitter)
	return emitter
