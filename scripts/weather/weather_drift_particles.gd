class_name WeatherDriftParticles
extends GPUParticles3D

## Nieve levantada por el viento: jirones alargados que corren a ras de suelo en la dirección del viento
## (el shader los orienta con wind_dir: sin turbulencia, que los giraba cada uno a un lado),
## donde el suelo está nevado y sopla fuerte (WeatherController._update_snow: la intensidad sale del
## viento físico y de la nieve bajo el jugador). Nacen en una caja plana alrededor del jugador, corrida a
## barlovento, y viajan con el viento; drift_particle.gdshader los posa sobre el suelo del campo de
## WeatherOcclusionField (canal G, como las salpicaduras) a una altura propia de cada uno, casi todos
## pegados al suelo y unos pocos hasta metro y medio. Bajo techo y sobre el agua el campo no da suelo y
## no se ven. Simula en mundo y sigue al jugador en radial. [[weather_splash_particles]]

const DRAW_SHADER := preload("res://shaders/weather/drift_particle.gdshader")
# Salto (m) del emisor a partir del cual se considera teletransporte, no seguimiento.
const TELEPORT_DISTANCE := 4.0
# Cambio del viento (m/s) a partir del cual se rehace la velocidad del proceso (lo recompila la GPU).
const WIND_STEP := 0.5

static var _wisp_texture: ImageTexture

## Semilado de la caja de emisión (m), alrededor del jugador.
@export var box_radius: float = 12.0
@export var max_amount: int = 1300
@export var drift_lifetime: float = 1.6
## Fracción de la velocidad del viento a la que corre la nieve (el aire va más deprisa que ella).
@export var wind_follow: float = 0.75
## Sin viento no hay jirones: por debajo de esto (m/s) se usa este mínimo para orientar la caja.
@export var min_speed: float = 2.0
@export var color: Color = Color(0.95, 0.97, 1.0, 0.2)

var _player: Node3D
var _planet_center: Vector3
var _proc: ParticleProcessMaterial
var _draw_mat: ShaderMaterial
var _wind := Vector3.ZERO
var _wind_local := Vector3(INF, 0.0, 0.0)
var _basis := Basis.IDENTITY
var _last_placed: Vector3 = Vector3.INF


func setup(player: Node3D, planet_center: Vector3) -> void:
	_player = player
	_planet_center = planet_center
	local_coords = false
	fixed_fps = 0
	# Sin esto constan como objetos que proyectan sombra con material animado, aunque no llueva: toda luz
	# con sombra que alcance su caja (la zona del jugador) repinta su mapa en cada fotograma.
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	amount = maxi(roundi(max_amount * WeatherParticles.amount_scale), 1)
	lifetime = maxf(drift_lifetime, 0.05)
	preprocess = 0.0
	_proc = _build_process_material()
	process_material = _proc
	draw_pass_1 = _build_mesh()
	var reach := box_radius + 40.0
	visibility_aabb = AABB(Vector3.ONE * -reach, Vector3.ONE * reach * 2.0)
	set_intensity(0.0)


## Intensidad 0..1: escala el nº de jirones y enciende/apaga la emisión.
func set_intensity(value: float) -> void:
	var v := clampf(value, 0.0, 1.0)
	amount_ratio = v
	var should_emit := v > 0.01
	if should_emit != emitting:
		emitting = should_emit
		if should_emit:
			_follow_player()
			_apply_wind()


## Recalcula el nº de partículas tras cambiar WeatherParticles.amount_scale (reinicia el emisor).
func refresh_amount() -> void:
	amount = maxi(roundi(max_amount * WeatherParticles.amount_scale), 1)


## Viento en mundo (m/s).
func set_wind(world_velocity: Vector3) -> void:
	_wind = world_velocity
	if emitting:
		_apply_wind()


## Semilado (m) de la región alrededor del jugador donde hace falta suelo en el campo: la caja más lo
## que viaja un jirón en su vida.
func ground_radius() -> float:
	return box_radius + _wind_local.length() * drift_lifetime * 0.5 if is_finite(_wind_local.x) else box_radius


func _process(_delta: float) -> void:
	if emitting:
		_follow_player()


func set_sun_light(c: Color) -> void:
	if _draw_mat != null:
		_draw_mat.set_shader_parameter("sun_light", Vector3(c.r, c.g, c.b))


func set_flash(value: float) -> void:
	if _draw_mat != null:
		_draw_mat.set_shader_parameter("lightning_flash", value)


## Empuja el campo radial (el mismo que las salpicaduras). Con enabled=false el shader oculta todo.
func set_field(field_center: Vector3, field_x: Vector3, field_z: Vector3, field_up: Vector3,
		field_half_size: float, field_span: float, field_below: float,
		field_tex: Texture2D, enabled: bool) -> void:
	if _draw_mat == null:
		return
	_draw_mat.set_shader_parameter("field_enabled", 1.0 if enabled else 0.0)
	if not enabled:
		return
	_draw_mat.set_shader_parameter("field_tex", field_tex)
	_draw_mat.set_shader_parameter("field_center", field_center)
	_draw_mat.set_shader_parameter("field_x", field_x)
	_draw_mat.set_shader_parameter("field_z", field_z)
	_draw_mat.set_shader_parameter("field_up", field_up)
	_draw_mat.set_shader_parameter("field_half_size", field_half_size)
	_draw_mat.set_shader_parameter("field_span", field_span)
	_draw_mat.set_shader_parameter("field_below", field_below)


func respawn() -> void:
	_follow_player()
	var was := emitting
	restart()
	emitting = was


func shift_origin(new_center: Vector3) -> void:
	_planet_center = new_center
	_follow_player()
	var was := emitting
	restart()
	emitting = was


# Viento en los ejes del emisor (tangente a la vertical del jugador), seguido a wind_follow.
func _wind_drift_local() -> Vector3:
	var w := _wind * wind_follow
	return Vector3(w.dot(_basis.x), 0.0, w.dot(_basis.z))


func _apply_wind() -> void:
	if _proc == null:
		return
	var drift := _wind_drift_local()
	if is_finite(_wind_local.x) and drift.distance_to(_wind_local) < WIND_STEP:
		return
	_wind_local = drift
	var speed := maxf(drift.length(), min_speed)
	var dir := drift.normalized() if drift.length() > 0.01 else Vector3.RIGHT
	_proc.direction = dir
	_proc.initial_velocity_min = speed * 0.8
	_proc.initial_velocity_max = speed * 1.2
	if _draw_mat != null:
		_draw_mat.set_shader_parameter("wind_speed", speed)
		_draw_mat.set_shader_parameter("wind_dir", _basis * dir)


func _build_process_material() -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(box_radius, 0.0, box_radius)
	pm.direction = Vector3.RIGHT
	pm.spread = 6.0
	pm.flatness = 1.0
	pm.initial_velocity_min = min_speed
	pm.initial_velocity_max = min_speed
	pm.gravity = Vector3.ZERO
	pm.color = color
	pm.particle_flag_align_y = true
	# Sin turbulencia: se aplica cada fotograma y en medio segundo cambiaba la velocidad por la del
	# ruido (3D), y cada jirón corría hacia un lado. El culebreo lo pone el shader.
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.25, 0.7, 1.0])
	grad.colors = PackedColorArray([Color(1, 1, 1, 0), Color.WHITE, Color.WHITE, Color(1, 1, 1, 0)])
	var ramp := GradientTexture1D.new()
	ramp.gradient = grad
	pm.color_ramp = ramp
	pm.scale_min = 0.7
	pm.scale_max = 1.3
	return pm


func _build_mesh() -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var mat := ShaderMaterial.new()
	mat.shader = DRAW_SHADER
	mat.set_shader_parameter("wisp_tex", _get_wisp_texture())
	mat.set_shader_parameter("field_enabled", 0.0)
	quad.material = mat
	_draw_mat = mat
	return quad


## Recoloca la caja sobre el jugador, orientada a su vertical y corrida a barlovento la mitad de lo
## que viaja un jirón en su vida.
func _follow_player() -> void:
	if _player == null or not is_instance_valid(_player):
		return
	var pos := _player.global_position
	var jumped := pos.distance_squared_to(_last_placed) > TELEPORT_DISTANCE * TELEPORT_DISTANCE
	_last_placed = pos
	var up := pos - _planet_center
	up = up.normalized() if up.length_squared() > 0.0001 else Vector3.UP
	var ref := Vector3.FORWARD
	if absf(up.dot(ref)) > 0.99:
		ref = Vector3.RIGHT
	var x_axis := ref.cross(up).normalized()
	var z_axis := x_axis.cross(up).normalized()
	_basis = Basis(x_axis, up, z_axis)
	var drift := _wind_local if is_finite(_wind_local.x) else Vector3.ZERO
	global_transform = Transform3D(_basis, pos + _basis * drift * (-0.5 * drift_lifetime))
	if _draw_mat != null and drift.length_squared() > 0.0001:
		_draw_mat.set_shader_parameter("wind_dir", _basis * drift.normalized())
	if jumped:
		reset_physics_interpolation()


## Jirón (alfa): largo en x, fino en y, con hebras blandas sobre un cuerpo de bruma, afinado en las puntas.
static func _get_wisp_texture() -> ImageTexture:
	if _wisp_texture != null:
		return _wisp_texture
	var w := 128
	var h := 32
	var rng := RandomNumberGenerator.new()
	rng.seed = 6113
	# Hebras: perfiles a lo largo con su altura, grosor y fuerza.
	var strands := []
	for i in 7:
		strands.append({"y": rng.randf_range(-0.5, 0.5), "width": rng.randf_range(0.14, 0.34),
			"strength": rng.randf_range(0.35, 1.0), "phase": rng.randf() * TAU, "wave": rng.randf_range(1.0, 3.0)})
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		var v := (float(y) + 0.5) / float(h) * 2.0 - 1.0
		for x in w:
			var u := (float(x) + 0.5) / float(w)
			var ends := smoothstep(0.0, 0.3, u) * (1.0 - smoothstep(0.55, 1.0, u))
			var a := 0.0
			for s: Dictionary in strands:
				var cy: float = s.y + sin(u * TAU * s.wave + s.phase) * 0.08
				var d: float = (v - cy) / s.width
				a = maxf(a, s.strength * exp(-d * d))
			var body := exp(-v * v * 2.0) * 0.5
			var edge := 1.0 - smoothstep(0.6, 1.0, absf(v))
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(maxf(a * 0.7, body) * ends * edge, 0.0, 1.0)))
	img.generate_mipmaps()
	_wisp_texture = ImageTexture.create_from_image(img)
	return _wisp_texture
