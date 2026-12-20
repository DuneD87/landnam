class_name SnowSurfaces
extends Node

## Nieve sobre lo construido: pone la capa de snow_overlay.gdshader (material_overlay) en las mallas
## del grupo GROUP (los chunks de los bloques, GridBase) mientras el frío deje nieve cerca del jugador,
## y la quita en cuanto deja de poder haberla, para no pintar dos veces los edificios en tierra
## templada. Qué parte de cada edificio se nieva lo decide el shader con el campo de frío (el mismo que
## nieva el terreno, con la estación y la nieve reciente) y la rejilla de techos (bajo techo no): aquí
## solo se enciende y se apaga. WeatherFX lo crea y le dice cuándo puede haber nieve.

const GROUP := &"snow_surface"
const SHADER := preload("res://shaders/building/snow_overlay.gdshader")
## Cada cuánto (s) se repasa el grupo para cubrir las mallas nuevas.
const SCAN_INTERVAL := 1.0

var _material: ShaderMaterial
var _active := false
var _timer := 0.0


func setup(planet_center: Vector3) -> void:
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	set_planet_center(planet_center)


func set_planet_center(c: Vector3) -> void:
	if _material != null:
		_material.set_shader_parameter("planet_center", c)


func is_active() -> bool:
	return _active


## true mientras pueda haber nieve cerca del jugador. Al apagarse quita la capa de todas.
func set_active(value: bool) -> void:
	if value == _active:
		return
	_active = value
	_timer = 0.0
	if not value:
		_apply(null)


func _process(delta: float) -> void:
	if not _active:
		return
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = SCAN_INTERVAL
	_apply(_material)


func _apply(material: ShaderMaterial) -> void:
	for node in get_tree().get_nodes_in_group(GROUP):
		var mesh := node as GeometryInstance3D
		if mesh == null:
			continue
		# Solo la nuestra: no pisar otra capa que alguien haya puesto (resaltados, daño).
		if material != null and mesh.material_overlay == null:
			mesh.material_overlay = material
		elif material == null and mesh.material_overlay == _material:
			mesh.material_overlay = null
