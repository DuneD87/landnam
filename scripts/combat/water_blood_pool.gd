class_name WaterBloodPool
extends MeshInstance3D

## Charco de sangre en la superficie del mar donde algo se ha ido al fondo (el compañero que se lleva un
## esbirro, Companion.drag_under): se abre en GROW s hasta MAX_RADIUS m, se queda y se va apagando en
## los FADE s últimos de LIFETIME. Sigue la altura y la inclinación de las olas en su centro (una muestra
## cada SAMPLE_EVERY s; entre medias, lo que traía). Sin gore (SettingsManager.GORE_OFF), nada.

const START_RADIUS := 0.6
const MAX_RADIUS := 4.2
const GROW := 7.0
const LIFETIME := 50.0
const FADE := 15.0
## Por encima del agua (m): lo justo para no parpadear con ella.
const LIFT := 0.06
const SAMPLE_EVERY := 0.1
## Sin olas de menos de esto (m): un disco de 8 m no puede seguirlas.
const WAVE_MIN_LENGTH := 5.0
const SHADER := preload("res://shaders/combat/water_blood_pool.gdshader")

var _planet: Node3D
## Punto del mar en reposo bajo el charco, desde el centro del planeta (como lo mide el esbirro).
var _rest := Vector3.ZERO
var _sampler: WaterHeightSampler
var _age := 0.0
var _sample_left := 0.0
var _surface := Vector3.ZERO
var _normal := Vector3.UP
var _material: ShaderMaterial


## Abre uno en [at] (cerca de la superficie de [planet]).
static func spawn(planet: Node3D, at: Vector3) -> WaterBloodPool:
	if planet == null or not is_instance_valid(planet) or not planet.is_inside_tree():
		return null
	if SettingsManager.gore_level() == SettingsManager.GORE_OFF:
		return null
	var host := planet.get_tree().current_scene
	if host == null:
		return null
	var pool := WaterBloodPool.new()
	pool._planet = planet
	var sea: float = planet.planet.radius - planet.planet.water_radius
	pool._rest = (at - planet.global_position).normalized() * sea
	host.add_child(pool)
	return pool


func _ready() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.0, 2.0)
	mesh = plane
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_material.set_shader_parameter(&"seed", randf() * 100.0)
	material_override = _material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var water := _planet.get(&"water_sphere") as Object
	var material := water.get(&"quadtree_material") as ShaderMaterial if water != null else null
	if material != null:
		_sampler = WaterHeightSampler.new()
		add_child(_sampler)
		_sampler.setup(material, _planet.get(&"world_map"))
	_sample()
	_place()


func _process(delta: float) -> void:
	if not is_instance_valid(_planet):
		queue_free()
		return
	_age += delta
	if _age >= LIFETIME:
		queue_free()
		return
	_sample_left -= delta
	if _sample_left <= 0.0:
		_sample()
	_place()
	_material.set_shader_parameter(&"age", _age)
	_material.set_shader_parameter(&"opacity", clampf((LIFETIME - _age) / FADE, 0.0, 1.0))


func _sample() -> void:
	_sample_left = SAMPLE_EVERY
	var center: Vector3 = _planet.global_position
	_normal = _rest.normalized()
	_surface = center + _rest
	if _sampler == null or _sampler._material == null:
		return
	var time := WaterHeightSampler.get_water_time(_sampler._material)
	_surface = center + _rest + _sampler.rest_displacement(_rest, time, WAVE_MIN_LENGTH)
	var wave_normal := _sampler.last_normal()
	if wave_normal.length_squared() > 0.5:
		_normal = wave_normal.normalized()


func _place() -> void:
	var grow := 1.0 - pow(1.0 - clampf(_age / GROW, 0.0, 1.0), 2.0)
	var radius := lerpf(START_RADIUS, MAX_RADIUS, grow)
	var up := _normal
	var side := up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	var basis := Basis(side, up, side.cross(up)).scaled(Vector3.ONE * radius)
	global_transform = Transform3D(basis, _surface + up * LIFT)
