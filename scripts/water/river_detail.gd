extends RefCounted

## La malla de cada región conserva sus triángulos lejanos. Solo cerca de un
## salto se sustituyen algunas caras por una retícula baricéntrica. El hilo de
## trabajo lee arrays inmutables y devuelve datos, nunca toca el árbol.
const TILE := 96.0
const STEPS := 18
const FORMAT := (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) \
	| (Mesh.ARRAY_CUSTOM_R_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)

# Alfa de la malla a 0,48 anchos de ribera del fondo plano. La línea
# necesita al menos un extremo claramente sumergido para generar espuma.
const IMPACT_EDGE := 0.88
const IMPACT_WET := 0.92

## Arista donde el agua que cae choca con una superficie más llana.
class Impact:
	var start: Vector3
	var end: Vector3
	var outward: Vector3
	var strength: float
	var bank: Vector2

	func opacity_at(fraction: float) -> float:
		return smoothstep(IMPACT_EDGE, 0.94, lerpf(bank.x, bank.y, fraction))

var impacts: Array[Impact] = []
var _pending_impacts: Array[Impact] = []
var _tiles := {}
var _sources := {}
var _original := {}
var _active := {}
var _last_tile := Vector3i.MAX
var _task := -1
var _pending := {}


func register(part: MeshInstance3D, arrays: Array, faces: PackedInt32Array) -> void:
	if faces.is_empty():
		return
	_sources[part] = [arrays, part.position]
	_original[part] = part.mesh
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for i in faces:
		var center := (vertices[indices[i]] + vertices[indices[i + 1]] + vertices[indices[i + 2]]) / 3.0
		var tile := Vector3i(((part.position + center) / TILE).floor())
		if not _tiles.has(tile):
			_tiles[tile] = {}
		var group: Dictionary = _tiles[tile]
		if not group.has(part):
			group[part] = PackedInt32Array()
		group[part].append(i)


func finish(apply_meshes := false) -> void:
	if _task != -1:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

	if apply_meshes:
		impacts = _pending_impacts
		for part: MeshInstance3D in _pending:
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _pending[part], [], {}, FORMAT)
			part.mesh = mesh
			part.set_instance_shader_parameter(&"river_detail", true)
	else:
		_last_tile = Vector3i.MAX
		for part: MeshInstance3D in _active:
			_restore(part)
		_active.clear()
		impacts = []
	_pending_impacts = []
	_pending.clear()


func _restore(part: MeshInstance3D) -> void:
	part.mesh = _original[part]
	part.set_instance_shader_parameter(&"river_detail", false)


func update(eye: Vector3) -> void:
	if _task != -1:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		finish(true)
	var tile := Vector3i((eye / TILE).floor())
	if tile == _last_tile or _tiles.is_empty():
		return
	_last_tile = tile
	# Dos anillos dejan tiempo para preparar el detalle antes de que la
	# deformación gane amplitud. Al salir se recupera la malla original.
	var nearby := {}
	for z in range(-2, 3):
		for y in range(-2, 3):
			for x in range(-2, 3):
				var key := tile + Vector3i(x, y, z)
				if not _tiles.has(key):
					continue
				for part in _tiles[key]:
					if not nearby.has(part):
						nearby[part] = PackedInt32Array()
					nearby[part].append_array(_tiles[key][part])
	for part: MeshInstance3D in _active:
		if not nearby.has(part):
			_restore(part)
	for part in nearby:
		if not _active.has(part) or _active[part] != nearby[part]:
			_pending[part] = nearby[part]
	if nearby.size() == _active.size() and _pending.is_empty():
		return
	_active = nearby
	if nearby.is_empty():
		impacts = []
	else:
		_task = WorkerThreadPool.add_task(_refine, false, "Cascadas")


func _refine() -> void:
	# La clave UV identifica también las aristas que cruzan dos sectores.
	var edges := {}
	for part in _active:
		_find_impacts(_sources[part][0], _active[part], _sources[part][1], edges)
	for part in _pending:
		_pending[part] = _subdivide(_sources[part][0], _pending[part], _sources[part][1])


func _find_impacts(source: Array, faces: PackedInt32Array, origin: Vector3, edges: Dictionary) -> void:
	var v: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = source[Mesh.ARRAY_TEX_UV]
	var colors: PackedColorArray = source[Mesh.ARRAY_COLOR]
	var ix: PackedInt32Array = source[Mesh.ARRAY_INDEX]
	for i in faces:
		var a := v[ix[i]]
		var normal := (v[ix[i + 2]] - a).cross(v[ix[i + 1]] - a).normalized()
		var up := (origin + a).normalized()
		if normal.dot(up) < 0.0:
			normal = -normal
		for k in 3:
			var u := ix[i + k]
			var w := ix[i + (k + 1) % 3]
			var key := Vector4(uv[u].x, uv[u].y, uv[w].x, uv[w].y)
			var reverse := Vector4(key.z, key.w, key.x, key.y)
			if not edges.has(reverse):
				edges[key] = normal
				continue
			var other: Vector3 = edges[reverse]
			edges.erase(reverse)
			var slope_a := normal.dot(up)
			var slope_b := other.dot(up)
			var steep := minf(slope_a, slope_b)
			if steep > 0.85 or maxf(slope_a, slope_b) < 0.90:
				continue
			# Solo un pliegue cóncavo (pie del salto), nunca el labio superior.
			var across := up.cross(v[w] - v[u]).normalized()
			if across.dot(v[ix[i + (k + 2) % 3]] - v[u]) < 0.0:
				across = -across
			if (other - normal).dot(across) < 0.34:
				continue
			# Recortar la línea dentro de la ribera y por encima de la desembocadura.
			var left := colors[u]
			var right := colors[w]
			if minf(left.b, right.b) < 1.0 or maxf(left.a, right.a) < IMPACT_WET:
				continue
			var hit := Impact.new()
			hit.start = origin + v[u]
			hit.end = origin + v[w]
			if left.a < IMPACT_EDGE:
				hit.start = hit.start.lerp(hit.end, inverse_lerp(left.a, right.a, IMPACT_EDGE))
			elif right.a < IMPACT_EDGE:
				hit.end = hit.end.lerp(hit.start, inverse_lerp(right.a, left.a, IMPACT_EDGE))
			hit.bank = Vector2(maxf(left.a, IMPACT_EDGE), maxf(right.a, IMPACT_EDGE))
			hit.outward = across if slope_a > slope_b else -across
			hit.strength = 1.0 - smoothstep(0.38, 0.9, steep)
			_pending_impacts.append(hit)


static func _subdivide(source: Array, faces: PackedInt32Array, origin: Vector3) -> Array:
	var v: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = source[Mesh.ARRAY_NORMAL]
	var col: PackedColorArray = source[Mesh.ARRAY_COLOR]
	var uv: PackedVector2Array = source[Mesh.ARRAY_TEX_UV]
	var grade := PackedFloat32Array()
	grade.resize(v.size())
	var bend := PackedFloat32Array()
	bend.resize(v.size())
	var count := PackedInt32Array()
	count.resize(v.size())
	var border := {}
	var flow: PackedVector2Array = source[Mesh.ARRAY_TEX_UV2]
	var indices: PackedInt32Array = source[Mesh.ARRAY_INDEX]
	var result := PackedInt32Array()
	var offsets := faces.duplicate()
	offsets.sort()
	var start := 0
	# La pendiente real también tiene componente transversal en las curvas.
	var normals := PackedVector3Array()
	normals.resize(v.size())
	for i in offsets:
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		var face := (v[c] - v[a]).cross(v[b] - v[a]).normalized()
		var up := (origin + v[a]).normalized()
		if face.dot(up) < 0.0:
			face = -face
		var power := 1.0 - smoothstep(0.48, 0.93, face.dot(up))
		for k in 3:
			var u := indices[i + k]
			var other := indices[i + (k + 1) % 3]
			var edge := Vector2i(mini(u, other), maxi(u, other))
			if not border.erase(edge):
				border[edge] = true
			# Desnivel medio respecto al anillo de vecinos. Cambia de
			# signo entre la cornisa y el pie.
			bend[u] += up.dot(v[other] - v[u])
			count[u] += 1
			normals[u] += face
			grade[u] = maxf(grade[u], power)
		result.append_array(indices.slice(start, i))
		start = i + 3
	result.append_array(indices.slice(start))
	# El borde que toca la malla gruesa o el siguiente bloque nunca se mueve.
	for edge: Vector2i in border:
		normals[edge.x] = Vector3.ZERO
		normals[edge.y] = Vector3.ZERO
		grade[edge.x] = 0.0
		grade[edge.y] = 0.0
	for i in normals.size():
		normals[i] = normals[i].normalized()
		if count[i] > 0 and not normals[i].is_zero_approx():
			bend[i] = clampf(bend[i] * 0.45 / count[i], -1.0, 1.0)
		else:
			bend[i] = 0.0
	# CUSTOM0 guarda la normal de la caída y su intensidad, CUSTOM1 la
	# corrección de altura. En la malla original ambos quedan a cero.
	var custom := PackedFloat32Array()
	custom.resize(v.size() * 4)
	var curvature := PackedFloat32Array()
	curvature.resize(v.size())
	# Mismo número de cortes en todas las aristas compartidas, también en
	# la diagonal y en las celdas que tienen un quinto vértice.
	for i in offsets:
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		for row in STEPS + 1:
			var width := STEPS + 1 - row
			var y := float(row) / STEPS
			for column in width:
				var x := float(column) / STEPS
				# Pesos idénticos aunque la cara vecina recorra la arista al revés.
				var w := float(STEPS - column - row) / STEPS
				var j := v.size()
				v.append(v[a] * w + v[b] * x + v[c] * y)
				n.append((n[a] * w + n[b] * x + n[c] * y).normalized())
				var axis := normals[a] * w + normals[b] * x + normals[c] * y
				curvature.append(bend[a] * w + bend[b] * x + bend[c] * y)
				custom.append(axis.x)
				custom.append(axis.y)
				custom.append(axis.z)
				custom.append(grade[a] * w + grade[b] * x + grade[c] * y)
				col.append(col[a] * w + col[b] * x + col[c] * y)
				uv.append(uv[a] * w + uv[b] * x + uv[c] * y)
				flow.append(flow[a] * w + flow[b] * x + flow[c] * y)
				if column < width - 1:
					result.append_array([j, j + 1, j + width])
				if column < width - 2:
					result.append_array([j + 1, j + width + 1, j + width])
	var arrays := source.duplicate()
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_COLOR] = col
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = flow
	arrays[Mesh.ARRAY_INDEX] = result
	arrays[Mesh.ARRAY_CUSTOM0] = custom
	arrays[Mesh.ARRAY_CUSTOM1] = curvature
	return arrays
