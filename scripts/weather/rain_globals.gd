class_name RainGlobals
extends RefCounted

## Globales de shader de la lluvia (shaders/lib/rain.gdshaderinc): lo que llueve, lo mojado que está el
## suelo y la rejilla de techos de WeatherOcclusionField. Los empuja WeatherFX; aquí solo se registran
## y se escriben, evitando reescribir lo que no ha cambiado.

const INTENSITY := &"rain_intensity"
const WETNESS := &"rain_wetness"
const OCCLUSION := &"rain_occlusion"
const OCC_CENTER := &"rain_occ_center"
const OCC_X := &"rain_occ_x"
const OCC_Z := &"rain_occ_z"
const OCC_UP := &"rain_occ_up"

static var _intensity := -1.0
static var _wetness := -1.0
static var _occlusion_texture: Texture2D


## Las variables globales, por si project.godot no las trae (el editor puede haberlo reescrito): sin
## ellas no compilan el terreno, el agua ni las rocas. Antes de cargar el planeta.
static func register() -> void:
	for entry in [[INTENSITY, RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0],
			[WETNESS, RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0],
			[OCCLUSION, RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, null],
			[OCC_CENTER, RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO],
			[OCC_X, RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO],
			[OCC_Z, RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO],
			[OCC_UP, RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO]]:
		if not ProjectSettings.has_setting("shader_globals/" + String(entry[0])):
			RenderingServer.global_shader_parameter_add(entry[0], entry[1], entry[2])


## Lluvia que cae ahora y humedad del suelo (0..1). Solo escribe si cambian lo bastante para verse.
static func set_rain(intensity: float, wetness: float) -> void:
	if absf(intensity - _intensity) > 0.002 or (intensity == 0.0) != (_intensity == 0.0):
		_intensity = intensity
		RenderingServer.global_shader_parameter_set(INTENSITY, intensity)
	if absf(wetness - _wetness) > 0.002 or (wetness == 0.0) != (_wetness == 0.0):
		_wetness = wetness
		RenderingServer.global_shader_parameter_set(WETNESS, wetness)


## Publica la rejilla de techos recién barrida (ver WeatherOcclusionField).
static func set_occlusion(tex: Texture2D, center: Vector3, half_size: float, x_axis: Vector3,
		z_axis: Vector3, up: Vector3, span: float, below: float) -> void:
	# El barrido actualiza los píxeles de la misma ImageTexture. Volver a asignarla
	# obliga a Godot a actualizar todos los materiales que leen rain_occlusion.
	if tex != _occlusion_texture:
		RenderingServer.global_shader_parameter_set(OCCLUSION, tex)
		_occlusion_texture = tex
	RenderingServer.global_shader_parameter_set(OCC_CENTER, Vector4(center.x, center.y, center.z, half_size))
	RenderingServer.global_shader_parameter_set(OCC_X, Vector4(x_axis.x, x_axis.y, x_axis.z, span))
	RenderingServer.global_shader_parameter_set(OCC_Z, Vector4(z_axis.x, z_axis.y, z_axis.z, below))
	RenderingServer.global_shader_parameter_set(OCC_UP, Vector4(up.x, up.y, up.z, 0.0))


## Sin rejilla válida (rebase del origen flotante, nada barrido aún): todo cuenta al aire libre.
static func clear_occlusion() -> void:
	RenderingServer.global_shader_parameter_set(OCC_CENTER, Vector4.ZERO)
