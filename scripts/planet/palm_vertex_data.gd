class_name PalmVertexData
extends RefCounted

## Datos por vértice de las palmeras (Tree3D, shape = SHAPE_PALM) para los shaders de los árboles
## Branching (tree_bark, tree_foliage y tree_wind), que los leen del COLOR y del UV2:
##
##   COLOR.r  oclusión: base de cada fronda y bajo el penacho oscuras, puntas claras
##   COLOR.g  fase de viento de la fronda
##   COLOR.b  peso de rama: 0 en el tronco y en la base de la fronda, 1 en la punta
##   COLOR.a  1 en el tronco; aleatorio por fronda en [0, 0,9) en las hojas
##   UV2.x    (altura / altura del árbol)²
##   UV2.y    tronco 0; fronda: posición a lo largo (aleteo)
##
## El generador de palmera no hornea nada de esto (solo posición, normal y UV), así que con
## esos shaders las frondas no tendrían viento ni oclusión. Con ellos la palmera usa el mismo
## camino que el resto: detalle por árbol con relevos tramados, impostor octaédrico y bandas
## lejanas. Postproceso de Tree3D.bake_lods(), como TreeCrownShading en los Branching.
##
## El tronco de la palmera sale con los triángulos al revés que la corteza Branching (su material
## viejo llevaba cull_mode = front); tree_bark recorta las caras traseras y se invierten.

const SURFACE_FOLIAGE := "tree_foliage.gdshader"
const SURFACE_BARK := "tree_bark.gdshader"
## Oclusión del pie del tronco y altura (m de malla) a la que desaparece.
const TRUNK_BASE_AO := 0.62
const TRUNK_BASE_HEIGHT := 1.2
## Oclusión del tronco bajo el penacho y altura (m) por debajo del ápice en que empieza.
const TRUNK_CROWN_AO := 0.68
const TRUNK_CROWN_DEPTH := 1.5
## Oclusión de la base de cada fronda (dentro del penacho) y fracción del largo en que se aclara.
const FROND_BASE_AO := 0.5
const FROND_CLEAR := 0.65
## Las frondas viejas cuelgan bajo el ápice, a la sombra de las de encima.
const FROND_HANGING_AO := 0.8


## Calidad de cada LOD (Tree3D.bake_mesh). La de Tree3D.bake_lods() deja el LOD2 en 0,35: con las
## 10-15 frondas de una palmera quedaban 4-5, y como el impostor se hornea del LOD2, de lejos la
## copa eran cuatro palas. Con 0,45 quedan 5-7 (~200 triángulos, frente a los 1.400 del LOD2 del
## pino) y sigue siendo el nivel 2 del generador (sin pliegue, lod_twig_scale_2).
const LOD_QUALITY := [1.0, 0.6, 0.45, 0.15]


## LODs de la palmera con sus datos por vértice.
static func bake_lods(tree: Tree3D) -> Array:
	var lods: Array = []
	for quality in LOD_QUALITY:
		lods.append(tree.bake_mesh(quality))
	return apply(lods)


## Mallas de bake_lods() con los datos. La altura y el ápice salen del LOD0 para todos los LODs:
## los relevos no cambian la luz ni el viento.
static func apply(lods: Array) -> Array:
	if lods.is_empty() or not (lods[0] is ArrayMesh):
		return lods
	var top: float = lods[0].get_aabb().end.y
	var trunk_index := _surface_index(lods[0], SURFACE_BARK)
	if trunk_index < 0 or top <= 0.0:
		return lods
	var apex := -INF
	for v in lods[0].surface_get_arrays(trunk_index)[Mesh.ARRAY_VERTEX]:
		apex = maxf(apex, v.y)
	var result: Array = []
	for mesh in lods:
		result.append(_shade_mesh(mesh, top, apex) if mesh is ArrayMesh else mesh)
	return result


static func _surface_index(mesh: Mesh, shader_file: String) -> int:
	for s in mesh.get_surface_count():
		var material = mesh.surface_get_material(s)
		if material is ShaderMaterial and material.shader != null \
				and material.shader.resource_path.ends_with(shader_file):
			return s
	return -1


static func _shade_mesh(mesh: ArrayMesh, top: float, apex: float) -> ArrayMesh:
	var out := ArrayMesh.new()
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var material := mesh.surface_get_material(s)
		var shader_path: String = material.shader.resource_path if material is ShaderMaterial and material.shader != null else ""
		if shader_path.ends_with(SURFACE_BARK):
			_shade_trunk(arrays, top, apex)
		elif shader_path.ends_with(SURFACE_FOLIAGE):
			_shade_fronds(arrays, top, apex)
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(out.get_surface_count() - 1, material)
	return out


static func _shade_trunk(arrays: Array, top: float, apex: float) -> void:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors := PackedColorArray()
	var uv2 := PackedVector2Array()
	colors.resize(verts.size())
	uv2.resize(verts.size())
	for k in verts.size():
		var y := verts[k].y
		var ao := lerpf(TRUNK_BASE_AO, 1.0, smoothstep(0.0, TRUNK_BASE_HEIGHT, y))
		ao *= lerpf(1.0, TRUNK_CROWN_AO, smoothstep(apex - TRUNK_CROWN_DEPTH, apex, y))
		colors[k] = Color(ao, 0.0, 0.0, 1.0)
		var h := clampf(y / top, 0.0, 1.0)
		uv2[k] = Vector2(h * h, 0.0)
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for t in range(0, indices.size() - 2, 3):
		var swap := indices[t + 1]
		indices[t + 1] = indices[t + 2]
		indices[t + 2] = swap
	arrays[Mesh.ARRAY_INDEX] = indices


static func _shade_fronds(arrays: Array, top: float, apex: float) -> void:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var frond := _components(verts, indices)
	# Por fronda: dirección de la base a la punta y largo (para la caída bajo el ápice). La fase
	# sale del rumbo y no del orden: las frondas de un LOD y del siguiente que apuntan al mismo
	# sitio se mueven igual en el relevo.
	var base_pos: Dictionary = {}
	var tip_pos: Dictionary = {}
	var base_t: Dictionary = {}
	var tip_t: Dictionary = {}
	for k in verts.size():
		var f: int = frond[k]
		var t := uvs[k].y
		if not base_t.has(f) or t < base_t[f]:
			base_t[f] = t
			base_pos[f] = verts[k]
		if not tip_t.has(f) or t > tip_t[f]:
			tip_t[f] = t
			tip_pos[f] = verts[k]
	var phase: Dictionary = {}
	var card: Dictionary = {}
	var length: Dictionary = {}
	for f in base_pos:
		var reach: Vector3 = tip_pos[f] - base_pos[f]
		var heading := fposmod(atan2(reach.z, reach.x) / TAU, 1.0)
		phase[f] = fposmod(heading * 7.0 + 0.13, 1.0)
		card[f] = fposmod(heading * 13.0 + 0.37, 1.0) * 0.9
		length[f] = maxf(reach.length(), 0.01)

	var colors := PackedColorArray()
	var uv2 := PackedVector2Array()
	colors.resize(verts.size())
	uv2.resize(verts.size())
	for k in verts.size():
		var f: int = frond[k]
		var t := clampf(uvs[k].y, 0.0, 1.0)
		var ao := lerpf(FROND_BASE_AO, 1.0, smoothstep(0.0, FROND_CLEAR, t))
		var hanging := clampf((apex - verts[k].y) / (0.5 * float(length[f])), 0.0, 1.0)
		ao *= lerpf(1.0, FROND_HANGING_AO, hanging)
		colors[k] = Color(ao, phase[f], pow(t, 1.5), card[f])
		var h := clampf(verts[k].y / top, 0.0, 1.0)
		uv2[k] = Vector2(h * h, t)
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV2] = uv2


## Fronda de cada vértice: componentes conexas de los triángulos (unión-búsqueda). La fronda
## plegada duplica el vértice del raquis (seguido en el buffer) para que cada mitad lleve su
## normal, y sus dos mitades no comparten triángulos: también se unen. Solo los seguidos: las
## bases de frondas distintas pueden coincidir en el ápice.
static func _components(verts: PackedVector3Array, indices: PackedInt32Array) -> PackedInt32Array:
	var count := verts.size()
	var parent := PackedInt32Array()
	parent.resize(count)
	for k in count:
		parent[k] = k
	for k in count - 1:
		if verts[k].is_equal_approx(verts[k + 1]):
			_union(parent, k, k + 1)
	for t in range(0, indices.size() - 2, 3):
		_union(parent, indices[t], indices[t + 1])
		_union(parent, indices[t], indices[t + 2])
	for k in count:
		parent[k] = _find(parent, k)
	return parent


static func _union(parent: PackedInt32Array, a: int, b: int) -> void:
	var ra := _find(parent, a)
	var rb := _find(parent, b)
	if ra != rb:
		parent[rb] = ra


static func _find(parent: PackedInt32Array, k: int) -> int:
	while parent[k] != k:
		parent[k] = parent[parent[k]]
		k = parent[k]
	return k
