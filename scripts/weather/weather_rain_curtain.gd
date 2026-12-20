class_name WeatherRainCurtain
extends Node3D

## Lluvia lejana: dos cilindros abiertos alrededor de la cámara (a ~28 y ~65 m) con rayas que caen
## (rain_curtain.gdshader). Las partículas solo llenan unos 20 m alrededor del jugador; esto pone las
## cortinas de lluvia de más allá. Sigue a la cámara cada frame orientado a la vertical del planeta; la
## intensidad se suaviza para que no salte. WeatherFX lo alimenta como al resto de la lluvia.
##
## Con setup(..., true) es la nevada lejana (snow_curtain.gdshader): tres cilindros (18, 34 y 62 m) con
## motas que bajan a la velocidad de los copos y que el viento arrastra casi en horizontal, más un velo
## blanco que se espesa con la nevada fuerte.

const SHADER := preload("res://shaders/weather/rain_curtain.gdshader")
const SNOW_SHADER := preload("res://shaders/weather/snow_curtain.gdshader")
# Capas: radio (m), tesela (m), opacidad.
const LAYERS := [
	{"radius": 28.0, "tile": Vector2(3.0, 7.0), "opacity": 0.13},
	{"radius": 65.0, "tile": Vector2(6.0, 14.0), "opacity": 0.16},
]
# Nieve: solo un velo (haze) que crece con la distancia y se espesa en rachas; el grano fino lo emborronaba
# el TAA (ver snow_curtain.gdshader). Los copos que se ven son las partículas.
const SNOW_LAYERS := [
	{"radius": 18.0, "tile": Vector2(3.0, 3.0), "haze": 0.07},
	{"radius": 34.0, "tile": Vector2(5.0, 5.0), "haze": 0.11},
	{"radius": 62.0, "tile": Vector2(8.0, 8.0), "haze": 0.17},
]
const HEIGHT := 90.0
# Rapidez (1/s) con que la intensidad mostrada sigue a la pedida.
const FADE_RATE := 1.5
# Envoltura (m) del arrastre del aire de la nieve: múltiplo de las celdas del ruido (snow_curtain.gdshader).
const DRIFT_WRAP := 4096.0

static var _streak_texture: ImageTexture

var fall_speed: float = 24.0
## Fracción del viento que inclina las rayas y su tope (m/s), como en el preset de la lluvia.
var wind_influence: float = 0.5
var wind_max: float = 12.0

var _planet_center: Vector3
var _mats: Array[ShaderMaterial] = []
var _target := 0.0
var _shown := 0.0
var _sheltered := false
var _snow := false
var _wind := Vector3.ZERO
var _drift := Vector3.ZERO


func setup(planet_center: Vector3, snow := false) -> void:
	_planet_center = planet_center
	_snow = snow
	top_level = true
	if snow:
		fall_speed = 1.2
		wind_influence = 0.85
		wind_max = 16.0
	for layer: Dictionary in (SNOW_LAYERS if snow else LAYERS):
		var mesh := CylinderMesh.new()
		mesh.top_radius = layer.radius
		mesh.bottom_radius = layer.radius
		mesh.height = HEIGHT
		mesh.radial_segments = 48
		mesh.rings = 4
		mesh.cap_top = false
		mesh.cap_bottom = false
		var mat := ShaderMaterial.new()
		mat.shader = SNOW_SHADER if snow else SHADER
		if snow:
			mat.set_shader_parameter("haze", layer.haze)
		else:
			mat.set_shader_parameter("streak_tex", _get_streak_texture())
		mat.set_shader_parameter("tile", layer.tile)
		mat.set_shader_parameter("tiles_around", maxf(roundf(TAU * float(layer.radius) / (layer.tile as Vector2).x), 1.0))
		if not snow:
			mat.set_shader_parameter("opacity", layer.opacity)
		mat.set_shader_parameter("fall_speed", fall_speed)
		mat.set_shader_parameter("intensity", 0.0)
		mesh.material = mat
		var mi := MeshInstance3D.new()
		mi.name = "Curtain%d" % _mats.size()
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Rodea a la cámara: que nunca lo descarte el frustum.
		mi.extra_cull_margin = 16384.0
		add_child(mi)
		_mats.append(mat)
	visible = false


## Intensidad pedida (0..1, el rate de la lluvia).
func set_intensity(value: float) -> void:
	_target = clampf(value, 0.0, 1.0)


## Bajo techo sin ningún claro en la rejilla (dentro de la cueva): la capa se apaga entera.
func set_sheltered(value: bool) -> void:
	_sheltered = value


func set_wind(world_velocity: Vector3) -> void:
	var w := (world_velocity * wind_influence).limit_length(wind_max)
	_wind = w
	for mat in _mats:
		mat.set_shader_parameter("wind", w)


func set_sun_light(c: Color) -> void:
	for mat in _mats:
		mat.set_shader_parameter("sun_light", Vector3(c.r, c.g, c.b))


func set_flash(value: float) -> void:
	for mat in _mats:
		mat.set_shader_parameter("lightning_flash", value)


func shift_origin(new_center: Vector3) -> void:
	_planet_center = new_center


func _process(delta: float) -> void:
	var goal := 0.0 if _sheltered else _target
	_shown = lerpf(_shown, goal, 1.0 - exp(-delta * FADE_RATE))
	if absf(_shown - goal) < 0.002:
		_shown = goal
	var on := _shown > 0.002
	if on != visible:
		visible = on
	if not on:
		return
	for mat in _mats:
		mat.set_shader_parameter("intensity", _shown)
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var pos := cam.global_position
	var up := pos - _planet_center
	up = up.normalized() if up.length_squared() > 0.0001 else Vector3.UP
	if _snow:
		# El aire de la nevada: viento y caída. Envuelto para no perder precisión (el ruido se repite igual).
		_drift += (_wind - up * fall_speed) * delta
		_drift = Vector3(fposmod(_drift.x, DRIFT_WRAP), fposmod(_drift.y, DRIFT_WRAP), fposmod(_drift.z, DRIFT_WRAP))
		for mat in _mats:
			mat.set_shader_parameter("drift_offset", _drift)
			mat.set_shader_parameter("planet_center", _planet_center)
	var ref := Vector3.FORWARD
	if absf(up.dot(ref)) > 0.99:
		ref = Vector3.RIGHT
	var x_axis := ref.cross(up).normalized()
	var z_axis := x_axis.cross(up).normalized()
	global_transform = Transform3D(Basis(x_axis, up, z_axis), pos)


## Tesela de rayas (alfa) que se repite en las dos direcciones: rayas de 1-2 píxeles de ancho con la
## cabeza más viva y la cola que se afina, en largos y opacidades variados. Semilla fija.
static func _get_streak_texture() -> ImageTexture:
	if _streak_texture != null:
		return _streak_texture
	var w := 64
	var h := 256
	var alpha := PackedFloat32Array()
	alpha.resize(w * h)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2417
	for i in 80:
		var x := rng.randi_range(0, w - 1)
		var y0 := rng.randi_range(0, h - 1)
		var length := rng.randi_range(18, 70)
		var strength := rng.randf_range(0.25, 0.9)
		var wide := rng.randf() < 0.3
		for k in length:
			var t := float(k) / float(length)
			# k = 0 es la cabeza, la punta de abajo: en el shader v crece hacia arriba, así que la cola
			# va hacia filas mayores.
			var a := strength * pow(1.0 - t, 1.4) * smoothstep(0.0, 0.08, t + 0.02)
			var y := posmod(y0 + k, h)
			var idx := y * w + x
			alpha[idx] = maxf(alpha[idx], a)
			var side := a * (0.35 if wide else 0.12)
			var xl := posmod(x - 1, w)
			var xr := posmod(x + 1, w)
			alpha[y * w + xl] = maxf(alpha[y * w + xl], side)
			alpha[y * w + xr] = maxf(alpha[y * w + xr], side)
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha[y * w + x]))
	img.generate_mipmaps()
	_streak_texture = ImageTexture.create_from_image(img)
	return _streak_texture
