@tool
class_name GlowCrystal
extends StaticBody3D

## Cúmulo de cristales luminosos de las cuevas: un manojo de prismas hexagonales con punta que
## nacen de la roca y alumbran la galería alrededor con una OmniLight sin sombra. Los planta el
## instancer del planeta como escena (generadores glow_crystal_*_generator, ver docs/caves.md,
## «Cristales luminosos»), en suelo, paredes y techos, en manchas: entre mancha y mancha la
## galería queda negra.
##
## La forma sale de una de VARIANTS variantes, elegida por la posición en el mundo, así que cada
## cúmulo es siempre el mismo. Las mallas y las formas de colisión se hacen una vez y las comparten
## todas las escenas, sea cual sea el color: el color va en el material y en la luz.
##
## La malla lleva en COLOR.r la altura a lo largo de cada prisma (0 en la base, 1 en la punta) y en
## COLOR.g el brillo propio de cada prisma; shaders/caves/glow_crystal.gdshader los usa.
##
## El instancer escala la escena entera (min_scale-max_scale). El sombreado de la luz no escala su
## alcance con el nodo y los clústeres de luces sí, así que la luz se deja a escala 1 y el alcance
## se multiplica a mano por la escala del cúmulo.

const VARIANTS := 6

## Mallas y formas de colisión por variante. Fuera del editor se hacen una vez.
static var _meshes: Dictionary = {}
static var _shapes: Dictionary = {}

## Material de los cristales (shaders/caves/glow_crystal.gdshader con el color de la gema).
@export var material: Material:
	set(v):
		material = v
		_refresh()
## Color de la luz que echa a la galería.
@export var light_color := Color(0.45, 0.8, 1.0):
	set(v):
		light_color = v
		_refresh()
@export_range(0.0, 8.0, 0.01) var light_energy := 1.7:
	set(v):
		light_energy = v
		_refresh()
## Alcance de la luz en metros, para un cúmulo de escala 1.
@export_range(1.0, 30.0, 0.1) var light_range := 13.0:
	set(v):
		light_range = v
		_refresh()
## Altura de la luz sobre la base del cúmulo (a lo largo de la normal de la roca), en metros a
## escala 1: en el aire, por delante de las puntas.
@export_range(0.0, 3.0, 0.01) var light_height := 1.0:
	set(v):
		light_height = v
		_refresh()
## Fracción de cúmulos que alumbran poco (brillo ×0,35): da ritmo a la galería.
@export_range(0.0, 1.0, 0.01) var dim_fraction := 0.2
## Variante fija en el editor (−1: por la posición, como en el juego).
@export_range(-1, 5) var preview_variant := -1:
	set(v):
		preview_variant = v
		_refresh()

## De lejos la luz se apaga (la malla sigue brillando): así solo cuentan las de cerca.
const LIGHT_FADE_BEGIN := 42.0
const LIGHT_FADE_LENGTH := 14.0


func _ready() -> void:
	_refresh()


func _refresh() -> void:
	if not is_inside_tree():
		return
	var variant := preview_variant if preview_variant >= 0 else variant_at(global_position)
	var crystals := get_node_or_null(^"Crystals") as MeshInstance3D
	if crystals != null:
		crystals.mesh = get_mesh(variant)
		crystals.material_override = material
	var shape := get_node_or_null(^"Shape") as CollisionShape3D
	if shape != null:
		shape.shape = get_shape(variant)
	var light := get_node_or_null(^"Glow") as OmniLight3D
	if light == null:
		return
	# La escala que pone el instancer es uniforme: la luz se queda a escala 1 y el alcance crece
	# con el cúmulo.
	var s := global_basis.get_scale().x
	if s <= 0.0:
		s = 1.0
	light.position = Vector3(0.0, light_height, 0.0)
	light.scale = Vector3.ONE / s
	light.omni_range = light_range * s
	var energy := light_energy
	if not Engine.is_editor_hint() and _hash01(global_position, 7.31) < dim_fraction:
		energy *= 0.35
	light.light_energy = energy * lerpf(0.85, 1.15, _hash01(global_position, 3.17))
	light.light_color = light_color
	light.shadow_enabled = false
	light.light_specular = 0.25
	light.distance_fade_enabled = true
	light.distance_fade_begin = LIGHT_FADE_BEGIN
	light.distance_fade_length = LIGHT_FADE_LENGTH


## Variante de forma para un cúmulo en `pos`: estable, la misma cada vez que se carga.
static func variant_at(pos: Vector3) -> int:
	return int(_hash01(pos, 1.0) * VARIANTS) % VARIANTS


static func _hash01(pos: Vector3, salt: float) -> float:
	var p := pos.snapped(Vector3.ONE * 0.25)
	var h := sin(p.dot(Vector3(12.9898, 78.233, 37.719)) * salt + salt * 19.19) * 43758.5453
	return h - floorf(h)


static func get_mesh(variant: int) -> ArrayMesh:
	variant = clampi(variant, 0, VARIANTS - 1)
	if not _meshes.has(variant):
		_build(variant)
	return _meshes[variant]


static func get_shape(variant: int) -> Shape3D:
	variant = clampi(variant, 0, VARIANTS - 1)
	if not _shapes.has(variant):
		_build(variant)
	return _shapes[variant]


## Base de los prismas bajo la roca: el instancer planta la escena por su origen, sobre la
## superficie, y en las paredes inclinadas un prisma de fuera quedaría colgando.
const BASE_DEPTH := 0.3


static func _build(variant: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7919 * (variant + 1) + 13
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hull := PackedVector3Array()

	# El prisma mayor en el centro, los demás alrededor, más cortos y más abiertos cuanto más
	# lejos del centro; y unas puntas pequeñas sueltas por fuera.
	var big := rng.randi_range(5, 8)
	var small := rng.randi_range(3, 6)
	var spread := 0.55
	for i in big + small:
		var outer := i >= big
		var dist := 0.0 if i == 0 else rng.randf_range(0.1, spread)
		if outer:
			dist = rng.randf_range(0.45, 0.85)
		var ang := rng.randf() * TAU
		var radial := Vector3(cos(ang), 0.0, sin(ang))
		var k := dist / spread
		var tilt := deg_to_rad(rng.randf_range(3.0, 14.0) + k * 32.0)
		# Un poco de giro lateral para que no salgan todos en abanico perfecto.
		var side := radial.cross(Vector3.UP).normalized() * rng.randf_range(-0.25, 0.25)
		var dir := (Vector3.UP * cos(tilt) + (radial + side).normalized() * sin(tilt)).normalized()
		var length := lerpf(1.85, 0.6, clampf(k, 0.0, 1.0)) * rng.randf_range(0.75, 1.15)
		if outer:
			length = rng.randf_range(0.25, 0.5)
		var r := length * rng.randf_range(0.085, 0.12)
		var base := radial * dist + Vector3(0.0, -BASE_DEPTH, 0.0)
		var bright := rng.randf_range(0.55, 1.0)
		_add_prism(st, hull, base, dir, length + BASE_DEPTH, r, rng.randf() * TAU,
			rng.randf_range(1.4, 2.2), bright)

	var mesh := st.commit()
	_meshes[variant] = mesh
	var shape := ConvexPolygonShape3D.new()
	shape.points = hull
	_shapes[variant] = shape


## Prisma hexagonal de `base` a `base + dir·length` con punta de pirámide (alto `tip`·r). Caras
## planas (normal por cara), sin tapa abajo: la base queda dentro de la roca.
static func _add_prism(st: SurfaceTool, hull: PackedVector3Array, base: Vector3, dir: Vector3,
		length: float, r: float, twist: float, tip: float, bright: float) -> void:
	var u := dir.cross(Vector3.FORWARD if absf(dir.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT)
	u = u.normalized()
	var v := dir.cross(u).normalized()
	var top := base + dir * length
	var apex := top + dir * (r * tip)
	# Altura en COLOR.r: 0 en la base (enterrada), 1 en la punta.
	var h_base := 0.0
	var h_top := length / (length + r * tip)
	var ring_lo := PackedVector3Array()
	var ring_hi := PackedVector3Array()
	for j in 6:
		var a := twist + TAU * j / 6.0
		var off := (u * cos(a) + v * sin(a)) * r
		ring_lo.append(base + off)
		# Las caras se estrechan un poco hacia arriba, como el cuarzo.
		ring_hi.append(top + off * 0.92)
	for j in 6:
		var j2 := (j + 1) % 6
		_tri(st, ring_lo[j], ring_hi[j], ring_hi[j2], [h_base, h_top, h_top], bright)
		_tri(st, ring_lo[j], ring_hi[j2], ring_lo[j2], [h_base, h_top, h_base], bright)
		_tri(st, ring_hi[j], apex, ring_hi[j2], [h_top, 1.0, h_top], bright)
	hull.append_array(ring_hi)
	hull.append(apex)
	hull.append_array(ring_lo)


## Triángulo con su normal de cara, orientada hacia fuera (el orden de Godot es horario).
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, h: Array, bright: float) -> void:
	var n := (c - a).cross(b - a).normalized()
	var pts := [a, b, c]
	for k in 3:
		st.set_normal(n)
		st.set_color(Color(h[k], bright, 0.0, 1.0))
		st.add_vertex(pts[k])
