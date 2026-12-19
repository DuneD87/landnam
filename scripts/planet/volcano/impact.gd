extends Node3D

## Huella efímera sobre la ladera. Todas las caídas comparten malla y material.
const Slag = preload("res://scripts/planet/volcano/slag.gd")
const PARTICLES = preload("res://shaders/volcano/impact.gdshader")
const LIFETIME := 20.0
const COUNT := 96

static var _batch: MultiMesh
static var _ash: ImageTexture
var _mark := Decal.new()
var _slag := Slag.new()
var _cloud := MultiMeshInstance3D.new()
var age := 0.0


## Una huella común a todas las rocas. Los chorros de material expulsado
## prolongan el borde carbonizado en direcciones distintas. Sin emisión.
static func ash_texture() -> ImageTexture:
	if _ash != null:
		return _ash
	const RES := 256
	const SECTORS := 512
	var rays := PackedFloat32Array()
	rays.resize(SECTORS)
	var rng := RandomNumberGenerator.new()
	rng.seed = 713
	for i in 94:
		var center := rng.randi_range(0, SECTORS - 1)
		var width := rng.randi_range(2, 14)
		var reach := rng.randf_range(0.06, 0.58)
		for j in range(-width, width + 1):
			var k := posmod(center + j, SECTORS)
			rays[k] = maxf(rays[k], reach * (1.0 - float(absi(j)) / width))
	var image := Image.create(RES, RES, false, Image.FORMAT_RGBA8)
	for y in RES:
		for x in RES:
			var p := Vector2(x, y) * (2.0 / RES) - Vector2.ONE
			var a := p.angle()
			var jet := rays[posmod(roundi(a * SECTORS / TAU), SECTORS)]
			var r := p.length() * (1.0 + 0.08 * sin(a * 5.0) + 0.04 * cos(a * 11.0))
			var core := 1.0 - smoothstep(0.15, 0.34 + jet * 0.19, r)
			var dust := 1.0 - smoothstep(0.29, 0.41 + jet, r)
			var rim := smoothstep(0.19, 0.31, r) * (1.0 - smoothstep(0.31, 0.42, r))
			var shade := 0.055 + (0.13 + 0.32 * rim) * (1.0 - core) * (1.0 - jet)
			var opacity := maxf(core, 0.86 * dust) * (1.0 - smoothstep(0.8, 1.0, p.length()))
			image.set_pixel(x, y, Color(shade, shade * 0.94, shade * 0.90, opacity))
	image.generate_mipmaps()
	_ash = ImageTexture.create_from_image(image)
	return _ash


func _init() -> void:
	_mark.texture_albedo = ash_texture()
	_mark.normal_fade = 0.35
	_mark.upper_fade = 0.35
	_mark.lower_fade = 0.3
	_mark.size = Vector3(16.0, 5.2, 14.0)
	add_child(_mark)
	add_child(_slag)
	if _batch == null:
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE * 2.0
		var material := ShaderMaterial.new()
		material.shader = PARTICLES
		quad.material = material
		_batch = MultiMesh.new()
		_batch.transform_format = MultiMesh.TRANSFORM_3D
		_batch.mesh = quad
		_batch.instance_count = COUNT
		for i in COUNT:
			_batch.set_instance_transform(i, Transform3D.IDENTITY)
		_batch.custom_aabb = AABB(Vector3(-42, -24, -42), Vector3(84, 60, 84))
	_cloud.multimesh = _batch
	_cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_cloud)
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func ignite(point: Vector3, radius: float, velocity: Vector3, normal: Vector3, ground: Callable) -> void:
	# El eje X local sigue la proyección de la trayectoria sobre la ladera.
	var slope := Basis(Quaternion(Vector3.UP, normal))
	var incoming := slope.inverse() * velocity.normalized()
	var angle := atan2(-incoming.z, incoming.x) if absf(incoming.x) + absf(incoming.z) > 0.001 else point.x
	var basis := slope * Basis(Vector3.UP, angle)
	transform = Transform3D(basis.scaled(Vector3.ONE * radius * 0.4), point)
	_slag.scatter(hash(point), get_world_3d().direct_space_state, ground, Vector2(incoming.x, incoming.z).length())
	age = 0.0
	show()
	advance(0.0)


func advance(delta: float) -> void:
	age += delta
	if age >= LIFETIME:
		hide()
		return
	_mark.modulate.a = 1.0 - smoothstep(12.0, LIFETIME, age)
	_slag.set_instance_shader_parameter("age", age)
	_cloud.visible = age < 15.0
	if _cloud.visible:
		_cloud.set_instance_shader_parameter("age", age)
