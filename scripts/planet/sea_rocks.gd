@tool
class_name SeaRocks extends Node3D

## Un item de escena por hilera. El instancer coloca la raíz en el lecho y se ocupa
## de cargarla y retirarla. La malla y la colisión se comparten entre todas las
## instancias de una variante. Su cota cero es el mar, incluso en los LOD gruesos.

## Los bloques guardados con los escollos experimentales pueden conservar este
## peso. Se ignora al buscar menas, aunque el generador ya no lo escribe.
const LEGACY_LAYER := 12
## El módulo siembra cada bloque con el id. Debe ser independiente del número
## de bandas de hierba y árboles que permitan las opciones gráficas.
## La cola asíncrona de Voxel Tools devuelve el id en un uint8.
const FIRST_ID := 250

## Perfiles de izquierda a derecha. Cada valor es la altura en metros de un
## macizo, un cero abre un canal. Las puntas bajas quedan a merced del oleaje.
const PROFILES := [
	[0.8, 2.2, 0, 5.8, 7.3, 5.2, 0, 9.5, 12.4, 10.1, 0, 5.6, 3.3, 0, 1.1],
	[1.2, 3.7, 0, 9.4, 13.8, 7.1, 0, 3.1, 0.7],
	[0.6, 0, 2.4, 4.7, 3.8, 0, 1.5, 0, 6.4, 5.8, 2.1, 0.8],
]

@export_storage var profile: int
@export_storage var sea_radius: float
@export_storage var sea_height: float
@export_storage var relief: Image
@export_storage var clearance: float
@export_storage var shore_depth: float
@export_storage var mesh: ArrayMesh
@export_storage var shape: ConcavePolygonShape3D


static func library_item(variant: int, cfg: Dictionary, radius: float, water_level: float,
		heightmap: Image, material: ShaderMaterial, band: int) -> VoxelInstanceLibrarySceneItem:
	var root := SeaRocks.new()
	root.name = "SeaRocks%d" % variant
	root.profile = variant
	root.sea_height = -water_level
	root.sea_radius = radius - water_level
	root.relief = heightmap
	root.clearance = float(cfg.get("shore_clearance", 50.0))
	root.shore_depth = float(cfg.get("shore_depth", 3.0))
	var depth_max := float(cfg.get("depth_max", 45.0))
	var min_scale := maxf(float(cfg.get("min_scale", 0.72)), 0.1)
	root.mesh = _ridge(variant, int(cfg.get("seed", 1717)), (depth_max + 24.0) / min_scale)
	root.mesh.surface_set_material(0, material)
	root.shape = root.mesh.create_trimesh_shape()
	var packed := PackedScene.new()
	var result := packed.pack(root)
	root.free()
	if result != OK:
		push_error("No se pudo empaquetar el escollo %d" % variant)
		return null

	var generator := VoxelInstanceGenerator.new()
	generator.emit_mode = VoxelInstanceGenerator.EMIT_FROM_VERTICES
	# Aproximadamente un vértice por celda de superficie. Cada generador
	# cubre solo las zonas en que su perfil está permitido (ver _ready).
	var spacing := maxf(float(cfg.get("rock_spacing", 480.0)), 1.0)
	generator.density = minf(1.0, pow(float(1 << band) / spacing, 2.0))
	generator.min_height = radius - water_level - depth_max
	generator.max_height = radius - water_level - float(cfg.get("depth_min", 5.0))
	generator.vertical_alignment = 1.0
	generator.max_slope_degrees = 32.0
	generator.min_scale = min_scale
	generator.max_scale = maxf(min_scale, float(cfg.get("max_scale", 1.18)))
	generator.random_rotation = true
	var entry := VoxelInstanceLibrarySceneItem.new()
	entry.name = "reef_%d" % variant
	entry.generator = generator
	entry.lod_index = band
	entry.persistent = false
	entry.scene = packed
	return entry


## Dos generadores pueden elegir el mismo vértice. Repartir el espacio
## en celdas de 64 m da un solo perfil por celda independientemente del
## orden de carga y sin consultar las demás instancias.
static func profile_at(anchor: Vector3) -> int:
	return posmod(hash(Vector3i((anchor / 64.0).floor())), PROFILES.size())


func _ready() -> void:
	if profile_at(position) != profile:
		return
	var up := position.normalized()
	var scale_y := basis.y.length()
	var reach := mesh.get_aabb().size.x * 0.55 * scale_y + clearance
	if not _offshore(up, reach):
		return
	# La raíz permanece en su bloque. Solo se eleva el cuerpo hijo, con la
	# misma transformación para física y dibujo incluso tras mover el origen.
	var body := StaticBody3D.new()
	body.name = "Reef"
	body.position.y = (sea_radius - position.length()) / scale_y
	body.collision_layer = PhysicsLayers.WORLD
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	body.add_child(visual)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	add_child(body)


## La profundidad del generador también puede corresponder al suelo de una cueva.
## Comprobar la superficie sin tallar y dos anillos de agua despejada alrededor.
func _offshore(up: Vector3, reach: float) -> bool:
	var limit := sea_height - shore_depth
	if _height(up) > limit:
		return false
	var side := up.cross(Vector3.UP if absf(up.y) < 0.95 else Vector3.RIGHT).normalized()
	var fwd := side.cross(up)
	for ring: float in [0.5, 1.0]:
		for k in 12:
			var a := TAU * k / 12.0
			var p := up * sea_radius + (side * cos(a) + fwd * sin(a)) * reach * ring
			if _height(p.normalized()) > limit:
				return false
	return true


func _height(dir: Vector3) -> float:
	var u := fposmod(0.5 - atan2(dir.z, dir.x) / TAU, 1.0)
	var v := RiverField.node_v(dir.y)
	return (2.0 * RiverField.sample(relief, Vector2(u, v)) - 1.0) * PlanetRelief.H_RANGE


static func _ridge(variant: int, seed_value: int, depth: float) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + variant * 193
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var x := 0.0
	var blocks: Array[Vector3] = []
	for h: float in PROFILES[variant]:
		if h == 0.0:
			x += rng.randf_range(4.5, 9.0)
			continue
		var width := (2.1 + h * 0.67) * rng.randf_range(0.84, 1.2)
		blocks.append(Vector3(x + width * 0.5, h, width))
		x += width * 0.86
	var lean := rng.randf_range(0.24, 0.43)
	for block in blocks:
		var h := block.y
		var center := Vector3(block.x - x * 0.5, 0, sin(block.x * 0.11) * 2.1 + rng.randf_range(-1.3, 1.3))
		var span := (2.1 + h * 0.66) * rng.randf_range(0.76, 1.12)
		# Lajas contiguas inclinadas en una misma dirección, con fracturas
		# verticales y contrafuertes más bajos a ambos lados de la divisoria.
		var slices := 3 if h > 4.0 else 2
		var step := block.z / slices
		for i in slices:
			var shift := (i - (slices - 1) * 0.5) * step
			var at := center + Vector3(shift, 0, rng.randf_range(-0.2, 0.2) * span)
			_slab(st, rng, at, step * 0.73, span, h * rng.randf_range(0.74, 1.09), lean, depth)
		if h > 3.0:
			for side in [-1, 1]:
				var at := center + Vector3(rng.randf_range(-0.3, 0.3) * block.z, 0, side * span * 0.91)
				_slab(st, rng, at, block.z * 0.35, span * 0.54, h * rng.randf_range(0.18, 0.59), lean, depth)
	st.generate_normals()
	st.index()
	var importer := ImporterMesh.new()
	importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays())
	importer.generate_lods(25.0, 60.0, [])
	return importer.get_mesh()


## La cintura algo socavada, la pared y el bisel de la cresta tienen contornos
## distintos. Una sola malla cerrada por laja, incluida su raíz submarina.
static func _slab(st: SurfaceTool, rng: RandomNumberGenerator, center: Vector3, rx: float,
		rz: float, h: float, lean: float, depth: float) -> void:
	const SIDES := 12
	var yaw := rng.randf_range(-0.26, 0.26)
	var slope := rng.randf_range(-0.19, 0.19)
	var phase := rng.randf_range(-0.14, 0.14)
	var contour := PackedVector3Array()
	for i in SIDES:
		var a := TAU * i / SIDES + phase + rng.randf_range(-0.11, 0.11)
		var d := Vector3(cos(a), 0.0, sin(a))
		d /= pow(pow(absf(d.x), 3.5) + pow(absf(d.z), 3.5), 1.0 / 3.5)
		contour.append(d * rng.randf_range(0.83, 1.08))
	var prev := PackedVector3Array()
	var shade := rng.randf_range(0.74, 1.0)
	for layer: Vector2 in [Vector2(-depth, 1.84), Vector2(-2.2, 1.46), Vector2(0, 1.0),
			Vector2(h * 0.48, 0.93), Vector2(h * 0.83, 0.78), Vector2(h, 0.49)]:
		var ring := PackedVector3Array()
		var t := maxf(layer.x / h, 0.0)
		for d in contour:
			var f := layer.y * rng.randf_range(0.9, 1.1)
			var p := Vector3(rx * d.x * f, 0, rz * d.z * f).rotated(Vector3.UP, yaw)
			p.x += t * h * lean
			p.y = layer.x * (1.0 + t * (slope * d.z - 0.09 * d.x + rng.randf_range(-0.06, 0.06)))
			ring.append(center + p)
		for i in SIDES:
			var j := (i + 1) % SIDES
			st.set_color(Color(shade, 1.0, 0.0))
			if prev.is_empty():
				_tri(st, center + Vector3.DOWN * depth, ring[j], ring[i])
			else:
				_tri(st, prev[i], prev[j], ring[i])
				_tri(st, ring[i], prev[j], ring[j])
		prev = ring
	for i in SIDES:
		_tri(st, center + Vector3(h * lean, h * 1.04, 0), prev[i], prev[(i + 1) % SIDES])


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)
