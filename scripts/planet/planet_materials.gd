@tool
class_name PlanetMaterials
extends RefCounted

## Los materiales que siguen al planeta: el centro, el viento y, en los shaders antiguos, el sol. Los de la
## vegetación (add_vegetation), que se vacían en cada carga, y los de fuera (register).

const MATERIAL_SWEEP_FRAMES := 60

## De la vegetación: {"shader": material, "wind_speed": velocidad visual}.
var vegetation: Array[Dictionary] = []
## Los de fuera de la vegetación (ver register). En una lista aparte porque PlanetVegetation.load_all vacía la
## otra en cada carga del planeta y estos tienen que sobrevivir a ella (el jugador se registra una sola vez).
var external: Array[ShaderMaterial] = []

var _planet: Planet
var _initialized := false
var _last_sun := Vector3.ZERO
var _last_position := Vector3.ZERO
var _last_wind := Vector3.ZERO
var _last_external_count := -1
var _last_vegetation_count := -1
## Materiales de la vegetación cuyo shader declara light_direction (ver update).
var _sun_materials: Array[ShaderMaterial] = []
var _frames_to_sweep := 0
## Shader -> si declara light_direction.
var _sun_parameter_shaders: Dictionary = {}


func _init(planet: Planet) -> void:
	_planet = planet


## Da de alta un material de la vegetación con lo que lo mueve el viento.
func add_vegetation(material: ShaderMaterial, wind_speed: float) -> void:
	vegetation.append({"shader": material, "wind_speed": wind_speed})


## Da de alta un material con iluminación planetaria que no viene de la vegetación
## (equipo del jugador, props colocados). Recibe el centro del planeta y, en los shaders
## antiguos que la necesitan, la dirección del sol.
func register(mat: ShaderMaterial) -> void:
	if mat != null and not external.has(mat):
		external.append(mat)
		if _uses_sun(mat.shader):
			mat.set_shader_parameter("light_direction", _planet.sun_dir)
		mat.set_shader_parameter("planet_position", _planet.planet_position)


func unregister(mat: ShaderMaterial) -> void:
	external.erase(mat)


## Cada fotograma: les pasa lo que haya cambiado.
func update() -> void:
	var sun_changed := not _initialized or _planet.sun_dir != _last_sun
	var position_changed := not _initialized or _planet.planet_position != _last_position
	var wind_changed := not _initialized or _planet.wind_direction != _last_wind
	# El sol se mueve en cada frame, y solo lo leen los shaders antiguos (_sun_materials). La lista
	# entera se recorre si cambia algo más o la propia lista, y cada MATERIAL_SWEEP_FRAMES por los
	# materiales sustituidos dentro de su entrada (desde el inspector).
	_frames_to_sweep -= 1
	var sweep := not _initialized or position_changed or wind_changed \
		or vegetation.size() != _last_vegetation_count or _frames_to_sweep <= 0
	if sweep:
		_frames_to_sweep = MATERIAL_SWEEP_FRAMES
		_sun_materials.clear()
		for mat_struct in vegetation:
			var mat = mat_struct.shader as ShaderMaterial
			# Los materiales que se añaden o reemplazan reciben todo en su primer barrido.
			var fresh: bool = mat_struct.get("_updated_material") != mat or mat_struct.get("_updated_shader") != mat.shader
			var uses_sun := _uses_sun(mat.shader)
			if uses_sun:
				_sun_materials.append(mat)
			if (fresh or sun_changed) and uses_sun:
				mat.set_shader_parameter("light_direction", _planet.sun_dir)
			if fresh or position_changed:
				mat.set_shader_parameter("planet_position", _planet.planet_position)
			if fresh or wind_changed:
				mat.set_shader_parameter("wind_direction", _planet.wind_direction)
			var speed: float = mat_struct.wind_speed
			if fresh or speed != mat_struct.get("_updated_wind_speed"):
				mat.set_shader_parameter("wind_speed", speed)
				mat_struct["_updated_wind_speed"] = speed
			if fresh:
				mat_struct["_updated_material"] = mat
				mat_struct["_updated_shader"] = mat.shader
	elif sun_changed:
		for mat in _sun_materials:
			mat.set_shader_parameter("light_direction", _planet.sun_dir)
	_last_vegetation_count = vegetation.size()
	var external_changed := external.size() != _last_external_count
	if sun_changed or position_changed or external_changed:
		for mat in external:
			if (sun_changed or external_changed) and _uses_sun(mat.shader):
				mat.set_shader_parameter("light_direction", _planet.sun_dir)
			if position_changed or external_changed:
				mat.set_shader_parameter("planet_position", _planet.planet_position)
	_last_sun = _planet.sun_dir
	_last_position = _planet.planet_position
	_last_wind = _planet.wind_direction
	_last_external_count = external.size()
	_initialized = true


## Los shaders modernos usan LIGHT; los antiguos que declaran el uniform conservan
## su actualización. Consultar una vez por shader evita invalidar materiales que no lo usan.
func _uses_sun(shader: Shader) -> bool:
	if not _sun_parameter_shaders.has(shader):
		var uses_sun := false
		if shader != null:
			for uniform in shader.get_shader_uniform_list():
				if uniform.name == "light_direction":
					uses_sun = true
					break
			var on_changed := _on_shader_changed.bind(shader)
			if not shader.changed.is_connected(on_changed):
				shader.changed.connect(on_changed)
		_sun_parameter_shaders[shader] = uses_sun
	return _sun_parameter_shaders[shader]


func _on_shader_changed(shader: Shader) -> void:
	_sun_parameter_shaders.erase(shader)
	_initialized = false
