class_name TreeCrownShading
extends RefCounted

## Normales y oclusión por matas para los árboles Branching (Tree3D, shape = 3).
##
## El generador mezcla la normal de cada tarjeta con la de un solo elipsoide que envuelve la copa
## (branch_crown_normal) y hornea una oclusión radial (branch_crown_ao). La luz trataba la copa
## como una bola: los pisos de la picea o las matas del olivo no tenían cara al sol ni panza en
## sombra. Aquí, sobre las mallas ya generadas y sin coste en el juego:
##
## - Matas: k-medias de los centros de las tarjetas del LOD0, en un espacio con la vertical
##   estirada (`flatten`) para que en las coníferas salgan pisos. La normal de la tarjeta se
##   mezcla con la del campo de metabolas de esas matas (la superficie suave que las envuelve).
## - Oclusión: la densidad de hoja del LOD0 en una rejilla 3D, barrida desde 13 direcciones del
##   cielo. Cada vértice ve el cielo a través de las tarjetas que tiene encima y a los lados: la
##   panza de cada piso y el interior quedan oscuros y la cima de cada mata clara. Toma la
##   distribución de la oclusión original (misma media: el tono del árbol y su relevo al
##   impostor no cambian), algo ensanchada, y la reparte según esa visibilidad.
##
## Las matas y la rejilla salen del LOD0 y se aplican igual a todos los LODs: los relevos no
## cambian la luz. El impostor hereda todo al hornear sus atlas desde el LOD0.
## Generador sin código fuente (solo el .so): por eso va como postproceso de bake_lods().

const SURFACE_FOLIAGE := "tree_foliage.gdshader"
const SURFACE_BARK := "tree_bark.gdshader"
## Celdas de la rejilla de densidad a lo largo del eje mayor de la copa.
const GRID_RES := 16
## Semilla fija: el juego y el horneado del impostor deben dar las mismas matas.
const KMEANS_SEED := 7919
const KMEANS_ITERATIONS := 12

## lobes: número de matas. flatten: estiramiento vertical al agrupar (pisos). normal: peso de la
## normal de las matas sobre la que trae la malla. ao: peso de la oclusión nueva sobre la del
## generador. ao_depth: transmitancia de la profundidad óptica mediana (e^-ao_depth). ao_contrast:
## ensanchamiento del rango de la oclusión alrededor de su media. ao_floor: mínimo. wood_ao:
## peso de la oclusión de la rejilla sobre las ramas (no el tronco bajo la copa).
const DEFAULTS := {"lobes": 12, "flatten": 1.0, "normal": 0.6, "ao": 0.85, "ao_depth": 1.0, "ao_floor": 0.3,
	"ao_contrast": 1.5,
	"wood_ao": 0.6}
const SPECIES := {
	"spruce": {"lobes": 22, "flatten": 1.9},
	"pine": {"lobes": 14, "flatten": 1.5},
	"birch": {"lobes": 14, "flatten": 1.2},
	"olive": {"lobes": 10},
	"apple": {"lobes": 10},
	"almond": {"lobes": 10},
	# Jungla: copas grandes. La ceiba es una sombrilla plana (matas a lo ancho, no por pisos).
	"kapok": {"lobes": 18, "flatten": 0.7},
	"mahogany": {"lobes": 16},
	"cecropia": {"lobes": 8},
}

const _SKY_DIRS_ELEVATION := [90.0, 60.0, 30.0]
const _SKY_DIRS_COUNT := [1, 6, 6]


## Parámetros de una escena de árbol ("spruce_02" → los de la picea).
static func params_for(scene_name: String) -> Dictionary:
	var params := DEFAULTS.duplicate()
	params.merge(SPECIES.get(scene_name.get_slice("_", 0), {}), true)
	return params


## bake_lods() de Tree3D con el sombreado por matas en los Branching y los datos por vértice de las
## palmeras (PalmVertexData). `scene_name`: nombre de la escena del árbol (para los parámetros de
## la especie).
static func bake_lods(tree: Tree3D, scene_name: String) -> Array:
	if tree.shape == Tree3D.SHAPE_PALM:
		return PalmVertexData.bake_lods(tree)
	var lods: Array = tree.bake_lods()
	if tree.shape != Tree3D.SHAPE_BRANCHING:
		return lods
	return _bake_morph(apply(lods, params_for(scene_name)))


## LODs que llevan los datos del relevo: el LOD2 pasa al impostor y solo hereda la fase del aleteo.
const MORPH_LODS := 3
## La base de una tarjeta se hunde en la rama esta fracción de su largo; el ancla no depende del LOD.
const CARD_SINK := 0.041

## Añade a la hoja de LOD0-LOD2 lo que cada vértice necesita para convertirse en el LOD siguiente
## (canales en tree_foliage_body.gdshaderinc). El generador deja en cada LOD un subconjunto de las
## tarjetas del anterior, más grandes, con el mismo ancla y el mismo aleatorio (COLOR.a). Si alguna no
## encuentra la suya, la especie se queda con el tramado.
static func _bake_morph(lods: Array) -> Array:
	var surfaces: Array = []
	var cards: Array = []
	for lod in MORPH_LODS:
		if lod >= lods.size() or not (lods[lod] is ArrayMesh):
			return lods
		var index := _surface_index(lods[lod], SURFACE_FOLIAGE)
		if index < 0:
			return lods
		surfaces.append(index)
		cards.append(_Cards.new(lods[lod].surface_get_arrays(index)))
	var kept: Array = []
	for lod in MORPH_LODS - 1:
		var matches: PackedInt32Array = cards[lod].match_next(cards[lod + 1])
		if matches.is_empty():
			push_warning("[árboles] %s: el LOD%d no es un subconjunto del LOD%d" % [lods[0].resource_name, lod + 1, lod])
			return lods
		kept.append(matches)
	var flutter := PackedByteArray()
	var rng := RandomNumberGenerator.new()
	rng.seed = KMEANS_SEED
	for k in cards[0].verts.size():
		flutter.append(rng.randi_range(0, 127))
	var result := lods.duplicate()
	for lod in MORPH_LODS:
		var last := lod == MORPH_LODS - 1
		result[lod] = _with_morph(lods[lod], surfaces[lod], cards[lod], null if last else cards[lod + 1],
			PackedInt32Array() if last else kept[lod], flutter)
		if last:
			break
		# La malla crece hasta el LOD siguiente: el recorte por cámara debe contarlo.
		result[lod].custom_aabb = lods[lod].get_aabb().merge(lods[lod + 1].get_aabb())
		var inherited := PackedByteArray()
		inherited.resize(cards[lod + 1].verts.size())
		for card in kept[lod].size():
			if kept[lod][card] >= 0:
				for i in 4:
					inherited[kept[lod][card] * 4 + i] = flutter[card * 4 + i]
		flutter = inherited
	var material: ShaderMaterial = lods[0].surface_get_material(surfaces[0])
	material.set_shader_parameter("lod_morph", true)
	return result


static func _with_morph(mesh: ArrayMesh, foliage: int, cards: _Cards, next: _Cards, kept: PackedInt32Array,
		flutter: PackedByteArray) -> ArrayMesh:
	var n := cards.verts.size()
	var offsets := PackedFloat32Array()
	offsets.resize(n * 4)
	var normals := PackedByteArray()
	normals.resize(n * 4)
	var data := PackedByteArray()
	data.resize(n * 4)
	var order := RandomNumberGenerator.new()
	order.seed = KMEANS_SEED
	for card in n / 4:
		var target := kept[card] if next != null else -1
		var turn := order.randf()
		for i in 4:
			var k := card * 4 + i
			var to := target * 4 + i
			var stays := target >= 0
			var offset := Vector3.ZERO
			if next != null:
				offset = (next.verts[to] if stays else cards.anchors[card]) - cards.verts[k]
			offsets[k * 4] = offset.x
			offsets[k * 4 + 1] = offset.y
			offsets[k * 4 + 2] = offset.z
			offsets[k * 4 + 3] = -1.0 if stays or next == null else turn
			var source: _Cards = next if stays else cards
			var from := to if stays else k
			for axis in 3:
				normals.encode_s8(k * 4 + axis, roundi(source.normals[from][axis] * 127.0))
			normals[k * 4 + 3] = flutter[k]
			data[k * 4] = source.colors[from].r8
			data[k * 4 + 1] = source.colors[from].b8
			data[k * 4 + 2] = roundi(clampf(source.uv2[from].x, 0.0, 1.0) * 255.0)
			data[k * 4 + 3] = roundi(clampf(source.uv2[from].y, 0.0, 1.0) * 255.0)
	var out := ArrayMesh.new()
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var flags := mesh.surface_get_format(s) & Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES
		if s == foliage:
			arrays[Mesh.ARRAY_CUSTOM0] = offsets
			arrays[Mesh.ARRAY_CUSTOM1] = normals
			arrays[Mesh.ARRAY_CUSTOM2] = data
			flags |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
			flags |= Mesh.ARRAY_CUSTOM_RGBA8_SNORM << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT
			flags |= Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT
		out.add_surface_from_arrays(mesh.surface_get_primitive_type(s), arrays, [], {}, flags)
		out.surface_set_material(s, mesh.surface_get_material(s))
		out.surface_set_name(s, mesh.surface_get_name(s))
	out.custom_aabb = mesh.custom_aabb
	out.resource_name = mesh.resource_name
	return out


## Tarjetas de la hoja de un LOD: cuatro vértices cada una, los dos de la rama con UV2.y = 0.
class _Cards:
	var verts: PackedVector3Array
	var normals: PackedVector3Array
	var colors: PackedColorArray
	var uv2: PackedVector2Array
	var anchors := PackedVector3Array()
	var lengths := PackedFloat32Array()

	func _init(arrays: Array) -> void:
		verts = arrays[Mesh.ARRAY_VERTEX]
		normals = arrays[Mesh.ARRAY_NORMAL]
		colors = arrays[Mesh.ARRAY_COLOR]
		uv2 = arrays[Mesh.ARRAY_TEX_UV2]
		for k in range(0, verts.size(), 4):
			var base := Vector3.ZERO
			var tip := Vector3.ZERO
			for i in 4:
				if uv2[k + i].y < 0.5:
					base += verts[k + i] * 0.5
				else:
					tip += verts[k + i] * 0.5
			anchors.append(base + (tip - base) * CARD_SINK)
			lengths.append(base.distance_to(tip))

	## Por tarjeta, la suya en [next] o -1 si desaparece. Vacío si alguna de [next] no tiene pareja.
	func match_next(next: _Cards) -> PackedInt32Array:
		var result := PackedInt32Array()
		result.resize(anchors.size())
		result.fill(-1)
		var by_random := {}
		for card in anchors.size():
			by_random.get_or_add(colors[card * 4].a8, []).append(card)
		for card in next.anchors.size():
			var best := -1
			# Cada LOD gira la tarjeta sobre su eje según su propio "fuera" (casi siempre menos de 20°). Las
			# cruzadas comparten ancla y aleatorio: decide el giro más corto.
			var best_error := INF
			for candidate: int in by_random.get(next.colors[card * 4].a8, []):
				if result[candidate] >= 0 or anchors[candidate].distance_to(next.anchors[card]) > 0.02 * next.lengths[card]:
					continue
				var error := 0.0
				for i in 4:
					error = maxf(error, ((verts[candidate * 4 + i] - anchors[candidate]) / lengths[candidate]).distance_to(
						(next.verts[card * 4 + i] - next.anchors[card]) / next.lengths[card]))
				if error < best_error:
					best_error = error
					best = candidate
			if best < 0:
				return PackedInt32Array()
			result[best] = card
		return result


static func apply(lods: Array, params: Dictionary) -> Array:
	if lods.is_empty() or lods[0] == null:
		return lods
	var foliage_index := _surface_index(lods[0], SURFACE_FOLIAGE)
	if foliage_index < 0:
		return lods
	var source: Array = lods[0].surface_get_arrays(foliage_index)
	var verts: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
	if verts.size() < 8 or verts.size() % 4 != 0:
		return lods
	var crown := _Crown.new()
	crown.build(verts, params)

	# Tabla de la oclusión de las ramas: la distribución de las tarjetas del LOD0 (ver
	# _ranked_ao). Las tarjetas de cada LOD usan la suya.
	var colors: PackedColorArray = source[Mesh.ARRAY_COLOR]
	var old_ao := PackedFloat32Array()
	var new_visibility := PackedFloat32Array()
	for k in verts.size():
		old_ao.append(colors[k].r)
		new_visibility.append(crown.visibility(verts[k]))
	crown.set_ao_distribution(old_ao, new_visibility, float(params.ao_contrast))

	var result: Array = []
	for mesh in lods:
		result.append(_shade_mesh(mesh, crown, params) if mesh is ArrayMesh else mesh)
	return result


static func _surface_index(mesh: Mesh, shader_file: String) -> int:
	for s in mesh.get_surface_count():
		var material = mesh.surface_get_material(s)
		if material is ShaderMaterial and material.shader != null \
				and material.shader.resource_path.ends_with(shader_file):
			return s
	return -1


## Oclusión nueva de las tarjetas de un LOD: la distribución de su oclusión original (misma
## media y mismo rango, ensanchado por `contrast` alrededor de la media) repartida por orden de
## visibilidad del cielo. Por LOD: las tarjetas del LOD2, más grandes y hacia fuera, ven más
## cielo; con una sola tabla el LOD2 salía más claro (mediana 0,84 → 0,92 en el manzano) y se
## veía el relevo.
static func _ranked_ao(verts: PackedVector3Array, colors: PackedColorArray, crown: _Crown, contrast: float,
		ao_floor: float) -> PackedFloat32Array:
	var n := verts.size()
	var old_ao := PackedFloat32Array()
	var order: Array[Vector2] = []
	var mean := 0.0
	for k in n:
		old_ao.append(colors[k].r)
		mean += colors[k].r
		order.append(Vector2(crown.visibility(verts[k]), k))
	mean /= maxf(n, 1)
	old_ao.sort()
	order.sort()
	var result := PackedFloat32Array()
	result.resize(n)
	for i in n:
		result[int(order[i].y)] = clampf(mean + (old_ao[i] - mean) * contrast, ao_floor, 1.0)
	return result


static func _shade_mesh(mesh: ArrayMesh, crown: _Crown, params: Dictionary) -> ArrayMesh:
	var out := ArrayMesh.new()
	var normal_weight: float = params.normal
	var ao_weight: float = params.ao
	var wood_weight: float = params.wood_ao
	for s in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(s)
		var material := mesh.surface_get_material(s)
		var shader_path := ""
		if material is ShaderMaterial and material.shader != null:
			shader_path = material.shader.resource_path
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		if shader_path.ends_with(SURFACE_FOLIAGE) and colors.size() == verts.size():
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var ranked := _ranked_ao(verts, colors, crown, float(params.ao_contrast), float(params.ao_floor))
			for k in verts.size():
				var lobe := crown.lobe_gradient(verts[k])
				var strength := clampf(lobe.length() / 0.3, 0.0, 1.0) * normal_weight
				if strength > 0.0:
					normals[k] = normals[k].lerp(lobe.normalized(), strength).normalized()
				var c := colors[k]
				c.r = lerpf(c.r, ranked[k], ao_weight)
				colors[k] = c
			arrays[Mesh.ARRAY_NORMAL] = normals
			arrays[Mesh.ARRAY_COLOR] = colors
		elif shader_path.ends_with(SURFACE_BARK) and colors.size() == verts.size() and wood_weight > 0.0:
			# Solo las ramas (UV2.y = nivel / 2 > 0): el tronco conserva la oclusión de su base,
			# y su sombra bajo la copa ya la da el sol (y bark_shade en el impostor).
			var uv2: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
			for k in verts.size():
				if uv2.size() == verts.size() and uv2[k].y <= 0.0:
					continue
				var c := colors[k]
				c.r = minf(c.r, lerpf(c.r, crown.ao(verts[k]), wood_weight))
				colors[k] = c
			arrays[Mesh.ARRAY_COLOR] = colors
		var flags := mesh.surface_get_format(s) & ~Mesh.ARRAY_FORMAT_VERTEX & Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES
		out.add_surface_from_arrays(mesh.surface_get_primitive_type(s), arrays, [], {}, flags)
		out.surface_set_material(s, material)
		out.surface_set_name(s, mesh.surface_get_name(s))
	out.custom_aabb = mesh.custom_aabb
	out.resource_name = mesh.resource_name
	return out


## Matas y rejilla de oclusión de una copa (espacio de la malla, +Y arriba).
class _Crown:
	var flatten := 1.0
	var centers: PackedVector3Array = []
	var inv_radius_sq: PackedFloat32Array = []
	var inv_radius: PackedFloat32Array = []
	# Rejilla de visibilidad del cielo.
	var origin := Vector3.ZERO
	var cell := 1.0
	var nx := 1
	var ny := 1
	var nz := 1
	var sky: PackedFloat32Array = []
	var ao_floor := 0.3

	func build(verts: PackedVector3Array, params: Dictionary) -> void:
		flatten = params.flatten
		ao_floor = params.ao_floor
		var card_count := verts.size() / 4
		var card_centers := PackedVector3Array()
		var card_areas := PackedFloat32Array()
		card_centers.resize(card_count)
		card_areas.resize(card_count)
		for i in card_count:
			var v0 := verts[i * 4]
			var v1 := verts[i * 4 + 1]
			var v2 := verts[i * 4 + 2]
			var v3 := verts[i * 4 + 3]
			card_centers[i] = (v0 + v1 + v2 + v3) * 0.25
			card_areas[i] = (v1 - v0).cross(v2 - v0).length()
		_cluster(card_centers, card_areas, int(params.lobes))
		_build_grid(verts, card_areas, float(params.ao_depth))

	# --- Matas -----------------------------------------------------------------------------

	func _scaled(p: Vector3) -> Vector3:
		return Vector3(p.x, p.y * flatten, p.z)

	func _cluster(points: PackedVector3Array, weights: PackedFloat32Array, lobe_count: int) -> void:
		var n := points.size()
		lobe_count = clampi(lobe_count, 1, maxi(n / 4, 1))
		var scaled := PackedVector3Array()
		scaled.resize(n)
		for i in n:
			scaled[i] = _scaled(points[i])
		# k-means++ determinista.
		var rng := RandomNumberGenerator.new()
		rng.seed = KMEANS_SEED
		centers = PackedVector3Array([scaled[rng.randi_range(0, n - 1)]])
		var nearest := PackedFloat32Array()
		nearest.resize(n)
		nearest.fill(INF)
		while centers.size() < lobe_count:
			var last := centers[centers.size() - 1]
			var total := 0.0
			for i in n:
				nearest[i] = minf(nearest[i], scaled[i].distance_squared_to(last))
				total += nearest[i] * weights[i]
			var pick := rng.randf() * total
			var chosen := n - 1
			for i in n:
				pick -= nearest[i] * weights[i]
				if pick <= 0.0:
					chosen = i
					break
			centers.append(scaled[chosen])
		var assignment := PackedInt32Array()
		assignment.resize(n)
		for _iteration in KMEANS_ITERATIONS:
			var sums := PackedVector3Array()
			var mass := PackedFloat32Array()
			sums.resize(lobe_count)
			mass.resize(lobe_count)
			for i in n:
				var best := 0
				var best_d := INF
				for j in lobe_count:
					var d := scaled[i].distance_squared_to(centers[j])
					if d < best_d:
						best_d = d
						best = j
				assignment[i] = best
				sums[best] += scaled[i] * weights[i]
				mass[best] += weights[i]
			for j in lobe_count:
				if mass[j] > 0.0:
					centers[j] = sums[j] / mass[j]
		# Radio de cada mata: la distancia cuadrática media de sus tarjetas, algo ampliada para
		# que los campos vecinos se solapen y la superficie no se pliegue entre matas.
		var spread := PackedFloat32Array()
		var mass := PackedFloat32Array()
		spread.resize(lobe_count)
		mass.resize(lobe_count)
		for i in n:
			var j := assignment[i]
			spread[j] += scaled[i].distance_squared_to(centers[j]) * weights[i]
			mass[j] += weights[i]
		inv_radius_sq.resize(lobe_count)
		inv_radius.resize(lobe_count)
		for j in lobe_count:
			var r := maxf(sqrt(spread[j] / maxf(mass[j], 0.000001)) * 1.25, 0.25)
			inv_radius_sq[j] = 1.0 / (r * r)
			inv_radius[j] = 1.0 / r

	## Gradiente (hacia fuera) del campo de metabolas en espacio real. Longitud ~0,6 sobre la
	## superficie de una mata, menor en su centro.
	func lobe_gradient(p: Vector3) -> Vector3:
		var q := _scaled(p)
		var g := Vector3.ZERO
		for j in centers.size():
			var delta := q - centers[j]
			var d2 := delta.length_squared() * inv_radius_sq[j]
			if d2 > 9.0:
				continue
			g += delta * (exp(-0.5 * d2) * inv_radius[j])
		return Vector3(g.x, g.y * flatten, g.z)

	# --- Oclusión ----------------------------------------------------------------------------

	func _index(x: int, y: int, z: int) -> int:
		return x + nx * (z + nz * y)

	func _build_grid(verts: PackedVector3Array, card_areas: PackedFloat32Array, ao_depth: float) -> void:
		var box := AABB(verts[0], Vector3.ZERO)
		for v in verts:
			box = box.expand(v)
		cell = maxf(maxf(box.size.x, box.size.y), box.size.z) / float(GRID_RES)
		origin = box.position - Vector3.ONE * cell
		nx = int(ceil(box.size.x / cell)) + 3
		ny = int(ceil(box.size.y / cell)) + 3
		nz = int(ceil(box.size.z / cell)) + 3
		var count := nx * ny * nz
		# Densidad de área de hoja (m² por m³) repartida por los cuatro vértices de cada tarjeta.
		var density := PackedFloat32Array()
		density.resize(count)
		var inv_volume := 1.0 / (cell * cell * cell)
		for k in verts.size():
			_splat(density, verts[k], card_areas[k / 4] * 0.25 * inv_volume)

		# Profundidad óptica hasta el cielo desde el centro de cada celda, por dirección:
		# barrido por capas de arriba abajo, cada celda suma la de la capa superior desplazada.
		var directions: Array[Vector3] = []
		var dir_weights: PackedFloat32Array = []
		for ring in _SKY_DIRS_ELEVATION.size():
			var elevation := deg_to_rad(_SKY_DIRS_ELEVATION[ring])
			var steps: int = _SKY_DIRS_COUNT[ring]
			for a in steps:
				var azimuth := TAU * (float(a) + 0.5 * ring) / float(steps)
				directions.append(Vector3(cos(elevation) * cos(azimuth), sin(elevation), cos(elevation) * sin(azimuth)))
				# Peso por ángulo sólido del anillo y coseno con la vertical (cielo difuso).
				dir_weights.append(sin(elevation) * (1.0 if steps == 1 else 2.2 / float(steps)))
		var depths: Array[PackedFloat32Array] = []
		for d in directions:
			depths.append(_sweep(density, d))

		# Profundidad óptica media (hacia arriba) de las celdas con hoja: fija la escala.
		var occupied: PackedFloat32Array = []
		for i in count:
			if density[i] > 0.0:
				occupied.append(depths[0][i])
		occupied.sort()
		var median := occupied[occupied.size() / 2] if not occupied.is_empty() else 1.0
		var kappa := ao_depth / maxf(median, 0.0001)
		var weight_sum := 0.0
		for w in dir_weights:
			weight_sum += w
		sky.resize(count)
		for i in count:
			var v := 0.0
			for d in directions.size():
				v += dir_weights[d] * exp(-kappa * depths[d][i])
			sky[i] = v / weight_sum

	func _splat(grid: PackedFloat32Array, p: Vector3, amount: float) -> void:
		var g := (p - origin) / cell - Vector3(0.5, 0.5, 0.5)
		var x0 := clampi(int(floor(g.x)), 0, nx - 2)
		var y0 := clampi(int(floor(g.y)), 0, ny - 2)
		var z0 := clampi(int(floor(g.z)), 0, nz - 2)
		var f := (g - Vector3(x0, y0, z0)).clamp(Vector3.ZERO, Vector3.ONE)
		for corner in 8:
			var dx := corner & 1
			var dy := (corner >> 1) & 1
			var dz := (corner >> 2) & 1
			var w := (f.x if dx else 1.0 - f.x) * (f.y if dy else 1.0 - f.y) * (f.z if dz else 1.0 - f.z)
			grid[_index(x0 + dx, y0 + dy, z0 + dz)] += amount * w

	## Profundidad óptica desde cada celda hasta el cielo en la dirección `d`, sin contar la propia
	## celda: con ella las zonas densas (la punta de la picea) se tapaban a sí mismas y salían más
	## oscuras que el interior. Barrido por capas de arriba abajo: cada celda suma la de la capa
	## superior desplazada (sx, sz). El desplazamiento es el mismo en toda la capa, así que los
	## pesos de la interpolación bilineal también.
	func _sweep(density: PackedFloat32Array, d: Vector3) -> PackedFloat32Array:
		var count := density.size()
		var through := PackedFloat32Array()
		through.resize(count)
		var path := cell / d.y
		var sx := d.x / d.y
		var sz := d.z / d.y
		var ox := int(floor(sx))
		var oz := int(floor(sz))
		var fx := sx - float(ox)
		var fz := sz - float(oz)
		var w00 := (1.0 - fx) * (1.0 - fz)
		var w10 := fx * (1.0 - fz)
		var w01 := (1.0 - fx) * fz
		var w11 := fx * fz
		var layer := nx * nz
		for y in range(ny - 1, -1, -1):
			var base := y * layer
			var up := base + layer
			for z in nz:
				var z0 := z + oz
				for x in nx:
					var i := base + z * nx + x
					var own := density[i] * path
					if y + 1 >= ny:
						through[i] = own
						continue
					var x0 := x + ox
					var above := 0.0
					if z0 >= 0 and z0 < nz:
						if x0 >= 0 and x0 < nx:
							above += through[up + z0 * nx + x0] * w00
						if x0 + 1 >= 0 and x0 + 1 < nx:
							above += through[up + z0 * nx + x0 + 1] * w10
					if z0 + 1 >= 0 and z0 + 1 < nz:
						if x0 >= 0 and x0 < nx:
							above += through[up + (z0 + 1) * nx + x0] * w01
						if x0 + 1 >= 0 and x0 + 1 < nx:
							above += through[up + (z0 + 1) * nx + x0 + 1] * w11
					through[i] = own + above
		for i in count:
			through[i] -= density[i] * path
		return through

	## Visibilidad del cielo en [0, 1] (interpolada en la rejilla).
	func visibility(p: Vector3) -> float:
		var g := (p - origin) / cell - Vector3(0.5, 0.5, 0.5)
		var x0 := clampi(int(floor(g.x)), 0, nx - 2)
		var y0 := clampi(int(floor(g.y)), 0, ny - 2)
		var z0 := clampi(int(floor(g.z)), 0, nz - 2)
		var f := (g - Vector3(x0, y0, z0)).clamp(Vector3.ZERO, Vector3.ONE)
		var v := 0.0
		for corner in 8:
			var dx := corner & 1
			var dy := (corner >> 1) & 1
			var dz := (corner >> 2) & 1
			var w := (f.x if dx else 1.0 - f.x) * (f.y if dy else 1.0 - f.y) * (f.z if dz else 1.0 - f.z)
			v += sky[_index(x0 + dx, y0 + dy, z0 + dz)] * w
		return v

	## Visibilidades ordenadas del LOD0 y oclusión de destino para cada cuantil.
	func set_ao_distribution(old_ao: PackedFloat32Array, new_visibility: PackedFloat32Array, contrast: float) -> void:
		old_ao.sort()
		new_visibility.sort()
		var mean := 0.0
		for value in old_ao:
			mean += value
		mean /= maxf(old_ao.size(), 1)
		_sorted_visibility = new_visibility
		_target_ao = PackedFloat32Array()
		for value in old_ao:
			_target_ao.append(clampf(mean + (value - mean) * contrast, ao_floor, 1.0))

	var _sorted_visibility := PackedFloat32Array()
	var _target_ao := PackedFloat32Array()

	func ao(p: Vector3) -> float:
		var n := _sorted_visibility.size()
		if n == 0:
			return 1.0
		var v := visibility(p)
		var i := _sorted_visibility.bsearch(v)
		if i <= 0:
			return _target_ao[0]
		if i >= n:
			return _target_ao[n - 1]
		var a := _sorted_visibility[i - 1]
		var b := _sorted_visibility[i]
		var t := 0.0 if b <= a else (v - a) / (b - a)
		return lerpf(_target_ao[i - 1], _target_ao[i], t)
