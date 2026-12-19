extends Node3D

## Volcán en el marco tangente a la caldera. Todos los efectos comparten
## el origen flotante del terreno, incluidos los puntos antiguos de la estela.
const Puddles = preload("res://scripts/planet/volcano/lava_puddles.gd")
const Impact = preload("res://scripts/planet/volcano/impact.gd")
const MAX_IMPACTS := 16
const LavaField = preload("res://scripts/planet/volcano/lava_field.gd")
const POOL = preload("res://shaders/volcano/lava_pool.gdshader")
const BOMB = preload("res://shaders/volcano/bomb.gdshader")
const EMBERS = preload("res://shaders/volcano/embers.gdshader")
const MAX_BOMBS := 24
const TRAIL := 24
const RANGE := 3600.0
const IMPACT_SECONDS := 0.65
const LAVA_TICK := 0.5
const LAVA_DAMAGE := 16.0
const IMPACT_DAMAGE := 45.0

class Bomb:
	var start: Vector3
	var velocity: Vector3
	var spin: Vector3
	var radius: float
	var age := 0.0
	var check_time := 0.0
	var impact_time := -1.0
	var position: Vector3
	var contact_normal := Vector3.UP

	func at(t: float, gravity: float) -> Vector3:
		return start + velocity * t + Vector3.DOWN * (0.5 * gravity * t * t)


var _planet: Planet
var _focus: Vector4
var _size: float
var _pool_radius: float
var _puddles := Puddles.new()
var _burn_cooldown := 0.0
var _lake_level: float
var _gravity := 9.8
var _rng := RandomNumberGenerator.new()
var _bombs: Array[Bomb] = []
var _impacts: Array[Impact] = []
var _next_impact := 0
var _rocks: MultiMesh
var _embers: MultiMesh
var _next_burst := 0.0
var _active := false


func build(planet: Planet, focus: Vector4, rim: float) -> void:
	Impact.ash_texture()
	_planet = planet
	var axis := Vector3(focus.x, focus.y, focus.z).normalized()
	_lake_level = planet.radius + LavaField.POOL_LEVEL * rim
	_focus = focus
	_size = focus.w * PlanetRelief.CONE_FRACTION
	_pool_radius = _size * LavaField.POOL_RADIUS
	transform = Transform3D(LavaField.frame(axis), axis * _lake_level)
	var loader := planet.voxel_terrain.get_parent()
	if loader != null and "gravity_strength" in loader:
		_gravity = loader.gravity_strength
	var pool := MeshInstance3D.new()
	pool.name = "Caldera"
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * (2.0 * _pool_radius)
	plane.subdivide_width = 96
	plane.subdivide_depth = 96
	var material := ShaderMaterial.new()
	material.shader = POOL
	material.set_shader_parameter("planet_radius", _lake_level)
	material.set_shader_parameter("pool_radius", _pool_radius)
	plane.material = material
	pool.mesh = plane
	pool.extra_cull_margin = 25.0
	pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(pool)
	_puddles.name = "Charcos"
	_puddles.build(planet._ground_generator, transform, focus, rim)
	add_child(_puddles)


func _batch(label: String, mesh: Mesh, shader: Shader, count: int) -> MultiMesh:
	var batch := MultiMeshInstance3D.new()
	batch.name = label
	# Cada baja compacta el lote. Nunca interpolar entre dos rocas distintas.
	batch.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = shader
	batch.material_override = material
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = shader == EMBERS
	mm.mesh = mesh
	mm.instance_count = count
	mm.visible_instance_count = 0
	batch.multimesh = mm
	add_child(batch)
	return mm


func _init_eruption() -> void:
	var rock := SphereMesh.new()
	rock.radius = 1.0
	rock.height = 2.0
	rock.radial_segments = 12
	rock.rings = 7
	_rocks = _batch("Bombas", rock, BOMB, MAX_BOMBS)
	var spark := QuadMesh.new()
	spark.size = Vector2.ONE * 2.0
	_embers = _batch("Ascuas", spark, EMBERS, MAX_BOMBS * TRAIL)


func _burst(initial: bool) -> void:
	var vent := Vector3.RIGHT.rotated(Vector3.UP, _rng.randf() * TAU) * _pool_radius * _rng.randf_range(0.03, 0.38)
	for i in mini(_rng.randi_range(5, 9), MAX_BOMBS - _bombs.size()):
		var b := Bomb.new()
		b.start = vent + Vector3.DOWN * 5.0
		var heading := Vector3.RIGHT.rotated(Vector3.UP, _rng.randf() * TAU)
		b.velocity = Vector3.UP * _rng.randf_range(44, 87) + heading * _rng.randf_range(12, 65)
		b.radius = _rng.randf_range(1.5, 4.2)
		b.spin = (heading + Vector3.UP * _rng.randf()).normalized()
		b.age = _rng.randf_range(0.5, 4.0) if initial else -_rng.randf_range(0, 0.65)
		_bombs.append(b)
	_next_burst = _rng.randf_range(3.2, 6.1)


func _physics_process(delta: float) -> void:
	var player := GameManager.player as PlayerController
	if not is_instance_valid(player) or GameManager.current_state != GameManager.State.PLAYING \
			or not player.visible or player.free_flight_enabled or player._awaiting_ground \
			or player.health_component == null or player.health_component.is_dead \
			or player.global_position.distance_squared_to(global_position) > RANGE * RANGE:
		player = null
	var camera := get_viewport().get_camera_3d()
	if player == null and (camera == null or camera.global_position.distance_squared_to(global_position) > RANGE * RANGE):
		if _active:
			_bombs.clear()
			for impact in _impacts:
				impact.hide()
			_next_impact = 0
			_rocks.visible_instance_count = 0
			_embers.visible_instance_count = 0
			_active = false
		return
	if not _active:
		if _rocks == null:
			_init_eruption()
		_burst(true)
		_active = true
	_next_burst -= delta
	if _next_burst <= 0.0:
		_burst(false)
	_burn_cooldown = maxf(0.0, _burn_cooldown - delta)
	if player != null and _burn_cooldown <= 0.0 and _touches_lava(player):
		player.health_component.take_damage(LAVA_DAMAGE)
		_burn_cooldown = LAVA_TICK
	_step(delta, player)


## Superficie media de lava_pool.gdshader, sin las olas decorativas.
func _pool_surface(distance: float) -> float:
	if distance > _pool_radius:
		return -INF
	return -distance * distance / (2.0 * _lake_level) - 20.0 * smoothstep(0.85, 1.0, distance / _pool_radius)


func _touches_lava(player: PlayerController) -> bool:
	var feet := player.global_position
	var p := to_local(feet)
	var horizontal := Vector2(p.x, p.z)
	if horizontal.length_squared() > _size * _size:
		return false
	var radial := Vector3(p.x, p.y + _lake_level, p.z).length()
	var offset := horizontal * (_planet.radius / radial)
	var in_pool := p.y <= _pool_surface(horizontal.length()) or _puddles.contains(p)
	var on_stream := player.is_on_floor() and LavaField.burns(_focus, offset, _size)
	if not in_pool and not on_stream:
		return false
	# Evitar calor en galerías bajo el cauce y sobre puentes o plataformas.
	var ground := _planet.get_ground_sdf(feet)
	return ground >= -1.5 and (in_pool or ground <= 1.5)


func _step(delta: float, player: PlayerController) -> void:
	for impact in _impacts:
		if impact.visible:
			impact.advance(delta)
	var visible_rocks := 0
	var particles := 0
	for i in range(_bombs.size() - 1, -1, -1):
		var b := _bombs[i]
		b.age += delta
		if b.age < 0:
			continue
		if b.age > 28.0 or (b.impact_time >= 0 and b.age - b.impact_time > IMPACT_SECONDS):
			_bombs.remove_at(i)
			continue
		if b.impact_time < 0:
			b.position = b.at(b.age, _gravity)
			var prev := b.at(maxf(0.0, b.age - delta), _gravity)
			if player != null and _blocked_near_player(b, prev, player):
				b.impact_time = b.age
				_scorch(b.position, b.radius, b.contact_normal, b.velocity - Vector3.UP * (_gravity * b.age))
			elif player != null and _hits_player(player, prev, b.position, b.radius):
				b.impact_time = b.age
				player.health_component.take_damage(IMPACT_DAMAGE)
			elif _landed(b):
				b.impact_time = b.age
				if b.position.y - b.radius > _pool_surface(Vector2(b.position.x, b.position.z).length()):
					_ground_impact(b)
			else:
				var basis := Basis(b.spin, b.age * 2.4).scaled(Vector3.ONE * b.radius)
				_rocks.set_instance_transform(visible_rocks, Transform3D(basis, b.position))
				visible_rocks += 1
		particles = _trail(b, particles)
	_rocks.visible_instance_count = visible_rocks
	_embers.visible_instance_count = particles


## Medir la pendiente en el punto de contacto. Si el tramo de terreno
## aún no tiene colisionador, usar el gradiente de su relieve generado.
func _ground_impact(b: Bomb) -> void:
	var p := b.position
	var velocity := b.velocity - Vector3.UP * (_gravity * b.age)
	var ray := PhysicsRayQueryParameters3D.create(to_global(p + Vector3.UP * 2.0),
		to_global(p - Vector3.UP * (3.0 * b.radius + 3.0)), PhysicsLayers.WORLD)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if not hit.is_empty():
		_scorch(to_local(hit.position), b.radius, global_basis.inverse() * hit.normal, velocity)
		return
	var grad := Vector3.ZERO
	for axis in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		grad += axis * (_planet.get_ground_sdf(to_global(p + axis * 2.0))
			- _planet.get_ground_sdf(to_global(p - axis * 2.0)))
	var normal := grad.normalized() if grad.is_finite() and grad.length_squared() > 0.001 else Vector3.UP
	var depth := _planet.get_ground_sdf(to_global(p))
	if is_finite(depth):
		_scorch(p - normal * depth, b.radius, normal, velocity)


## Las brasas quedan en la roca. El lago y las coladas conservan su propio material.
func _scorch(point: Vector3, radius: float, normal := Vector3.UP, velocity := Vector3.ZERO) -> void:
	if normal.y < 0.2:
		return
	var horizontal := Vector2(point.x, point.z)
	if point.y <= _pool_surface(horizontal.length()) + 0.1 or _puddles.contains(point):
		return
	var radial := Vector3(point.x, point.y + _lake_level, point.z).length()
	if LavaField.burns(_focus, horizontal * (_planet.radius / radial), _size):
		return
	# Todas las huellas duran lo mismo. La siguiente ranura contiene la
	# más antigua incluso cuando caen varias rocas en un mismo paso.
	if _next_impact == _impacts.size():
		var impact := Impact.new()
		add_child(impact)
		_impacts.append(impact)
	_impacts[_next_impact].ignite(point, radius, velocity, normal.normalized(), _planet.get_ground_sdf)
	_next_impact = (_next_impact + 1) % MAX_IMPACTS


## Cerca del jugador ya hay colisión del mundo. Respetar también techos
## y terreno modificado, incluso si el suelo generado está más abajo.
func _blocked_near_player(b: Bomb, prev: Vector3, player: PlayerController) -> bool:
	var target := to_global(b.position)
	if target.distance_squared_to(player.global_position) > 100.0 * 100.0:
		return false
	var query := PhysicsRayQueryParameters3D.create(to_global(prev), target, PhysicsLayers.WORLD, [player.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return false
	b.position = to_local(hit.position)
	b.contact_normal = global_basis.inverse() * hit.normal
	return true


## Barrido de la esfera de impacto contra la cápsula. También cubre un
## cruce entero entre pasos de física. La estela no produce daño.
func _hits_player(player: PlayerController, from: Vector3, to: Vector3, radius: float) -> bool:
	var shape := player.collision_shape
	if shape == null or shape.disabled:
		return false
	var capsule := shape.shape as CapsuleShape3D
	if capsule == null:
		return false
	var center := to_local(shape.global_position)
	if center.distance_squared_to(to) > pow(radius + capsule.height + from.distance_to(to), 2):
		return false
	var axis := global_basis.inverse() * shape.global_basis.y * (0.5 * capsule.height - capsule.radius)
	var pair := Geometry3D.get_closest_points_between_segments(from, to, center - axis, center + axis)
	return pair[0].distance_squared_to(pair[1]) <= pow(radius + capsule.radius, 2)


func _landed(b: Bomb) -> bool:
	var p := b.position
	if b.age * _gravity > b.velocity.y and p.y - b.radius <= _pool_surface(Vector2(p.x, p.z).length()):
		return true
	# El colisionador de vóxeles puede estar descargado. Consulta espaciada
	# del suelo generado incluso al observar la erupción desde lejos.
	if b.age < b.check_time or b.age < 0.25:
		return false
	var clearance := _planet.get_ground_sdf(to_global(p)) - b.radius
	# Afinar el instante del choque al aproximarse a la ladera.
	b.check_time = b.age + clampf(clearance / 170.0, 0.0, 0.16)
	return clearance <= 0.0


func _trail(b: Bomb, first: int) -> int:
	for j in TRAIL:
		var t := float(j) / TRAIL
		var fade := 1.0 - t
		var size := b.radius * (0.46 + 1.06 * fade)
		var point: Vector3
		if b.impact_time >= 0:
			var dt := b.age - b.impact_time
			fade = 1.0 - dt / IMPACT_SECONDS
			var dir := Vector3.RIGHT.rotated(Vector3.UP, j * 2.4)
			point = b.position + (dir * (6.0 + 16.0 * t) + Vector3.UP * (9.0 + 7.0 * sin(j))) * dt
			size *= fade
		else:
			var lag := minf(b.age, t * (0.32 + 0.107 * b.radius))
			point = b.at(b.age - lag, _gravity)
			point += Vector3(sin(j * 3.4), cos(j * 1.7), sin(j * 7.8)) * (lag * b.radius * 0.62)
		var basis := Basis.IDENTITY.scaled(Vector3.ONE * size)
		_embers.set_instance_transform(first + j, Transform3D(basis, point))
		_embers.set_instance_color(first + j, Color(1.0, 0.12 + 0.76 * fade * fade, 0.35, 0.36 * fade))
	return first + TRAIL
