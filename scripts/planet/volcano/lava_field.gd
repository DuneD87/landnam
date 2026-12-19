extends RefCounted

## Perfil común a la talla del cono y al shader. Un sector por desagüe.
## u es distancia a la boca en radios de cono. Alturas sobre el radio planetario.
const ARMS := 4
const SAMPLES := 513
const POOL_LEVEL := 0.79
const POOL_RADIUS := 0.16
const SECTOR := TAU / ARMS


static func frame(axis: Vector3) -> Basis:
	var east := Vector3.UP.cross(axis).normalized()
	if east.is_zero_approx():
		east = Vector3.RIGHT
	return Basis(east, axis, east.cross(axis))


static func _seed(focus: Vector4, arm: int) -> float:
	return focus.x * 0.001 + focus.z * 0.002 + 2.37 * arm


static func _finish(seed: float) -> float:
	return 0.64 + 0.105 * sin(seed * 3.2)


## RG = dirección del centro del cauce, B = semiancho en metros, A = calor.
static func channel(focus: Vector4, arm: int, u: float) -> Vector4:
	var seed := _seed(focus, arm)
	var finish := _finish(seed)
	var theta := (arm + 0.5) * SECTOR + 0.27 * sin(seed)
	theta += 0.108 * sin(13.0 * u + seed) + 0.044 * sin(32.0 * u - 3.0 * seed)
	theta += 0.013 * sin(58.0 * u + 2.0 * seed)
	var width := 10.0 + 2.0 * sin(seed + 47.0 * u) + 1.4 * cos(95.0 * u - seed)
	width *= 1.0 + 0.45 * (1.0 - smoothstep(0.14, 0.26, u))
	var heat := 1.0 - smoothstep(finish - 0.115, finish, u)
	return Vector4(cos(theta), sin(theta), width * sqrt(heat), heat)


static func carve(focus: Vector4, rim: float, point: Vector2, u: float, ground: float) -> float:
	if u < 0.09 or u > 0.8:
		return ground
	var arm := floori(fposmod(point.angle(), TAU) / SECTOR) % ARMS
	var c := channel(focus, arm, u)
	var across := absf(point.x * c.y - point.y * c.x)
	# La rejilla de relieve mide unos 23 × 29 m. Graduar también los
	# texeles contiguos para que la interpolación no cierre el aliviadero.
	var blend := 1.0 - smoothstep(32.0, 100.0, across)
	# Prolongar el lecho más allá de la lengua fría para que la ladera
	# original no vuelva a subir por debajo de la lava visible.
	var end := _finish(_seed(focus, arm))
	blend *= smoothstep(0.09, 0.13, u) * (1.0 - smoothstep(end, end + 0.055, u))
	var grade := rim * (POOL_LEVEL - absf(u - 0.135) * 0.97)
	var bed := grade + 0.0018 * across * across
	return lerpf(ground, bed, blend)


## Tabla de curvas, no un mapa de superficie. Una lectura por fragmento
## dentro del cono. Los puntos intermedios se interpolan en la GPU.
static func texture(centres: PackedVector4Array) -> ImageTexture:
	var image := Image.create(SAMPLES, centres.size() * ARMS, false, Image.FORMAT_RGBAF)
	for i in centres.size():
		for arm in ARMS:
			for k in SAMPLES:
				var c := channel(centres[i], arm, float(k) / (SAMPLES - 1))
				image.set_pixel(k, i * ARMS + arm, Color(c.x, c.y, c.z, c.w))
	return ImageTexture.create_from_image(image)


## Núcleo incandescente del cauce. Mismo muestreo lineal, borde irregular y
## umbral de enfriamiento que lava_channels.gdshaderinc. No quema la costra.
static func burns(focus: Vector4, point: Vector2, size: float) -> bool:
	var u := point.length() / size
	if u < 0.09 or u > 0.8:
		return false
	var arm := floori(fposmod(point.angle(), TAU) / SECTOR) % ARMS
	var sample := u * (SAMPLES - 1)
	var a := floorf(sample) / (SAMPLES - 1)
	var b := a + 1.0 / (SAMPLES - 1)
	var c := channel(focus, arm, a).lerp(channel(focus, arm, b), sample - floorf(sample))
	var edge := absf(point.x * c.y - point.y * c.x) - c.z
	edge += 1.5 * sin(point.x * 0.32 + point.y * 0.19) + 0.72 * sin(point.y * 0.83 - point.x)
	return c.w >= 0.35 and edge <= -1.0
