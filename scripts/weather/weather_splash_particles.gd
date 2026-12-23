class_name WeatherSplashParticles
extends GPUParticles3D

## Capa de salpicaduras de lluvia: emite un disco fino de partículas sobre el jugador y los shaders
## las posan sobre el terreno (canal G del campo de WeatherOcclusionField). Cada una se dibuja en dos
## pasadas: un anillo plano que crece y se desvanece (splash_particle.gdshader) y una corona que salta
## con unas gotitas (splash_crown.gdshader). Los puntos de emisión se aprietan hacia el centro: cerca
## de la cámara se ven más. Sobre el agua el campo no da suelo y no salen (allí pinta las ondas el
## shader del agua). Simula en mundo (local_coords=false) y sigue al jugador en radial. [[weather_particles]]

const DRAW_SHADER := preload("res://shaders/weather/splash_particle.gdshader")
const CROWN_SHADER := preload("res://shaders/weather/splash_crown.gdshader")
# Puntos de emisión precalculados (se elige uno al azar por partícula).
const EMISSION_POINTS := 2048
# Salto (m) del disco de emisión a partir del cual se considera teletransporte, no seguimiento.
const TELEPORT_DISTANCE := 4.0

static var _shared_ring_texture: ImageTexture

## Mitad-extensión tangencial del disco de emisión (m). Debe caber dentro del half_size del campo.
@export var disc_radius: float = 10.0
@export var max_amount: int = 750
## Reparto de los impactos en el disco: radio = disc_radius · u^esto. 0,5 = uniforme en área; más
## alto los aprieta hacia el centro.
@export var center_bias: float = 0.8
@export var splash_lifetime: float = 0.45
## Tamaño base del quad del anillo (m); scale_min/max + la curva de crecimiento lo modulan.
@export var ring_size: float = 0.34
@export var color: Color = Color(0.85, 0.9, 1.0, 0.4)

var _player: Node3D
var _planet_center: Vector3
var _draw_mat: ShaderMaterial
var _crown_mat: ShaderMaterial
# Punto donde nacen los splashes bajo techo (cielo abierto más cercano); si no es válido, el jugador.
var _anchor: Vector3
var _anchor_valid: bool = false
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
	lifetime = maxf(splash_lifetime, 0.05)
	preprocess = 0.0
	process_material = _build_process_material()
	draw_passes = 2
	draw_pass_1 = _build_mesh()
	draw_pass_2 = _build_crown_mesh()
	visibility_aabb = AABB(Vector3.ONE * -disc_radius * 2.0, Vector3.ONE * disc_radius * 4.0)
	set_intensity(0.0)
	_follow_player()


## Intensidad 0..1 (la liga WeatherFX a la lluvia): escala el nº de splashes y enciende/apaga.
func set_intensity(value: float) -> void:
	var v := clampf(value, 0.0, 1.0)
	amount_ratio = v
	var should_emit := v > 0.001
	if should_emit != emitting:
		emitting = should_emit
		if should_emit:
			_follow_player()


## Recalcula el nº de partículas tras cambiar WeatherParticles.amount_scale (reinicia el emisor).
func refresh_amount() -> void:
	amount = maxi(roundi(max_amount * WeatherParticles.amount_scale), 1)


## WeatherFX empuja aquí dónde deben nacer los splashes: al aire libre (valid=false) sobre el
## jugador; bajo techo, sobre el cielo abierto más cercano de la rejilla si lo hay.
func set_emit_anchor(pos: Vector3, valid: bool) -> void:
	_anchor = pos
	_anchor_valid = valid


func _process(_delta: float) -> void:
	if emitting:
		_follow_player()


## Empuja al shader la luz solar (color día/noche), que multiplica el albedo del anillo.
func set_sun_light(c: Color) -> void:
	if _draw_mat == null:
		return
	_draw_mat.set_shader_parameter("sun_light", Vector3(c.r, c.g, c.b))
	_crown_mat.set_shader_parameter("sun_light", Vector3(c.r, c.g, c.b))


## Destello del rayo (0..~1).
func set_flash(value: float) -> void:
	if _draw_mat == null:
		return
	_draw_mat.set_shader_parameter("lightning_flash", value)
	_crown_mat.set_shader_parameter("lightning_flash", value)


## Empuja el campo radial (mismo que la lluvia). Con enabled=false el shader oculta todo.
func set_field(field_center: Vector3, field_x: Vector3, field_z: Vector3, field_up: Vector3,
		field_half_size: float, field_span: float, field_below: float,
		field_tex: Texture2D, enabled: bool) -> void:
	for mat: ShaderMaterial in [_draw_mat, _crown_mat]:
		if mat == null:
			continue
		mat.set_shader_parameter("field_enabled", 1.0 if enabled else 0.0)
		if not enabled:
			continue
		mat.set_shader_parameter("field_tex", field_tex)
		mat.set_shader_parameter("field_center", field_center)
		mat.set_shader_parameter("field_x", field_x)
		mat.set_shader_parameter("field_z", field_z)
		mat.set_shader_parameter("field_up", field_up)
		mat.set_shader_parameter("field_half_size", field_half_size)
		mat.set_shader_parameter("field_span", field_span)
		mat.set_shader_parameter("field_below", field_below)


## Rehace los splashes conservando el estado de emisión (tras estar ocultos, ver WeatherFX).
func respawn() -> void:
	_follow_player()
	var was := emitting
	restart()
	emitting = was


## Reinicia los splashes tras un rebase de origen flotante (viven en mundo y quedarían desplazados).
func shift_origin(new_center: Vector3) -> void:
	_planet_center = new_center
	_anchor_valid = false   # el ancla vieja está en el marco anterior; la rejilla republica una nueva
	_follow_player()
	var was := emitting
	restart()
	emitting = was


func _build_process_material() -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINTS
	pm.emission_point_texture = _build_emission_points()
	pm.emission_point_count = EMISSION_POINTS
	pm.direction = Vector3(0.0, -1.0, 0.0)
	pm.spread = 0.0
	pm.initial_velocity_min = 0.0
	pm.initial_velocity_max = 0.0
	pm.gravity = Vector3.ZERO
	pm.color = color

	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.25))
	grow.add_point(Vector2(1.0, 1.0))
	var grow_tex := CurveTexture.new()
	grow_tex.curve = grow
	pm.set_param_min(ParticleProcessMaterial.PARAM_SCALE, ring_size * 0.9)
	pm.set_param_max(ParticleProcessMaterial.PARAM_SCALE, ring_size * 1.3)
	pm.set_param_texture(ParticleProcessMaterial.PARAM_SCALE, grow_tex)

	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.2, 1.0])
	grad.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 0.0), Color(1.0, 1.0, 1.0, 1.0), Color(1.0, 1.0, 1.0, 0.0)])
	var ramp := GradientTexture1D.new()
	ramp.gradient = grad
	pm.color_ramp = ramp
	return pm


func _build_mesh() -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = _build_draw_material()
	return quad


func _build_crown_mesh() -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var mat := ShaderMaterial.new()
	mat.shader = CROWN_SHADER
	mat.set_shader_parameter("field_enabled", 0.0)
	quad.material = mat
	_crown_mat = mat
	return quad


## Puntos del disco en los ejes del emisor (y = 0: el shader los posa en el suelo), apretados hacia
## el centro según center_bias. Semilla fija: el reparto es el mismo en cada partida.
func _build_emission_points() -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7151
	var img := Image.create_empty(EMISSION_POINTS, 1, false, Image.FORMAT_RGBF)
	for i in EMISSION_POINTS:
		var r := disc_radius * pow(rng.randf(), center_bias)
		var a := rng.randf() * TAU
		img.set_pixel(i, 0, Color(cos(a) * r, rng.randf_range(-0.5, 0.5), sin(a) * r))
	return ImageTexture.create_from_image(img)


func _build_draw_material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = DRAW_SHADER
	mat.set_shader_parameter("albedo_tex", _get_ring_texture())
	mat.set_shader_parameter("field_enabled", 0.0)
	_draw_mat = mat
	return mat


## Recoloca el disco sobre el ancla (o el jugador); al saltar corta la interpolación para que los
## anillos no nazcan repartidos por el camino durante un frame.
func _follow_player() -> void:
	if _player == null or not is_instance_valid(_player):
		return
	var pos := _anchor if _anchor_valid else _player.global_position
	var jumped := pos.distance_squared_to(_last_placed) > TELEPORT_DISTANCE * TELEPORT_DISTANCE
	_last_placed = pos
	var up := pos - _planet_center
	up = up.normalized() if up.length_squared() > 0.0001 else Vector3.UP
	var ref := Vector3.FORWARD
	if absf(up.dot(ref)) > 0.99:
		ref = Vector3.RIGHT
	var x_axis := ref.cross(up).normalized()
	var z_axis := x_axis.cross(up).normalized()
	global_transform = Transform3D(Basis(x_axis, up, z_axis), pos)
	if jumped:
		reset_physics_interpolation()


static func _get_ring_texture() -> ImageTexture:
	if _shared_ring_texture != null:
		return _shared_ring_texture
	var size := 64
	var img := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var center := Vector2(size - 1, size - 1) * 0.5
	var radius := float(size) * 0.5
	for y in size:
		for x in size:
			var d := Vector2(x, y).distance_to(center) / radius
			var a := clampf(1.0 - absf(d - 0.8) / 0.2, 0.0, 1.0)
			a *= clampf((1.0 - d) * 4.0, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a * a))
	_shared_ring_texture = ImageTexture.create_from_image(img)
	return _shared_ring_texture
