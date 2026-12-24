@tool
class_name GrassWind
extends RefCounted

## El viento de la hierba de un planeta: cuánto ha viajado el campo de ráfagas, el reloj del resto de la
## vegetación y la estela que deja el jugador al andar. Llega a los shaders como globals.

const GrassGeometryLods = preload("res://scripts/planet/grass_geometry_lods.gd")

## Periodo del campo mayor (8 m por celda). El campo fino se repite cuatro veces.
const PERIOD := 8.0 * GrassGeometryLods.FIELD_SIZE
## Vuelta del reloj, como el rollover de TIME: el salto de fase es el mismo una vez por hora.
const CLOCK_WRAP := 3600.0

## Lo que ha viajado el campo de ráfagas (m).
var offset := Vector3.ZERO
## Punta de la estela del jugador, relativa al planeta; INF sin ella.
var trail_end := Vector3.INF

var _planet: Planet
## Reloj del viento de la hierba (ver advance) y el instante de su último avance.
var _clock := 0.0
var _clock_usec := 0
var _last_gain := -1.0


func _init(planet: Planet) -> void:
	_planet = planet


## Un envío global por fotograma. El sotobosque y los cultivos conservan wind_clock.
func advance() -> void:
	# La Luna también se actualiza cada fotograma. No debe pisar el viento de la Tierra.
	if not _planet.vegetation.has_grass():
		return
	var now := Time.get_ticks_usec()
	if _clock_usec > 0:
		var dt := minf(float(now - _clock_usec) / 1000000.0, 0.25)
		_clock = fmod(_clock + dt * _planet.weather_wind_multiplier, CLOCK_WRAP)
		var camera := _planet.voxel_terrain.get_viewport().get_camera_3d() if _planet.voxel_terrain.is_inside_tree() else null
		if camera != null:
			move(dt, camera.global_position - _planet.planet_position)
	_clock_usec = now
	RenderingServer.global_shader_parameter_set(&"grass_wind_offset", offset)
	RenderingServer.global_shader_parameter_set(&"wind_clock", _clock)
	if _planet.weather_wind_multiplier != _last_gain:
		RenderingServer.global_shader_parameter_set(&"wind_gain", _planet.weather_wind_multiplier)
		_last_gain = _planet.weather_wind_multiplier


## El campo viaja algo más despacio que el aire. Acumular distancias permite
## cambiar de rumbo sin girar de golpe las ráfagas que ya cruzan la pradera.
func move(dt: float, up: Vector3) -> void:
	var velocity := WindField.velocity(_planet.wind_direction, _planet.wind_speed_mps,
		_planet.weather_wind_speed_multiplier, up)
	# El frente de flexión se aproxima a 7 m/s incluso en un temporal.
	var speed_factor := 0.55 / sqrt(1.0 + velocity.length_squared() / 162.0)
	offset = (offset + velocity * (speed_factor * dt)).posmod(PERIOD)


## Segmento desde los pies hasta su posición filtrada, relativo al planeta.
## Al detenerse el jugador la estela se recoge sola. No se guardan pisadas.
func update_contact(dt: float, foot: Vector3) -> void:
	if not _planet.vegetation.has_grass():
		return
	if not foot.is_finite():
		trail_end = Vector3.INF
		RenderingServer.global_shader_parameter_set(&"grass_trail", Vector4.ZERO)
		return
	if trail_end.distance_squared_to(foot) > 25.0:
		trail_end = foot
	var trail := ((trail_end - foot) * exp(-3.2 * dt)).limit_length(2.2)
	trail_end = foot + trail
	RenderingServer.global_shader_parameter_set(&"grass_foot", foot)
	RenderingServer.global_shader_parameter_set(&"grass_trail",
		Vector4(trail.x, trail.y, trail.z, 1.0 / maxf(trail.length_squared(), 0.01)))
