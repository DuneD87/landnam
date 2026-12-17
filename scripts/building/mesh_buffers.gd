class_name MeshBuffers
extends RefCounted

## Malla en construcción escrita directamente en arrays empaquetados, para el mallador de chunks
## (ChunkMeshBuilder). Sustituye a SurfaceTool en el camino caliente:
## - cada quad son 4 vértices y 6 índices, no 6 vértices;
## - la tangente sale de las UV planares, que se proyectan sobre dos ejes conocidos de la cara: es el
##   eje U, sin pasar por generate_tangents (mikktspace), que se llevaba casi el 40 % del mallado;
## - un vértice son unos pocos append, no tres llamadas a SurfaceTool que copian su estructura entera.
## Los emisores aceptan las dos cosas (iconos, fantasmas y el poblado lejano siguen con SurfaceTool):
## preguntan `st is MeshBuffers` y, si no, emiten como antes.

## Signo de la bitangente frente a la convención de Godot. Comprobado contra generate_tangents con
## build/ab/mesh_equiv_probe.tscn: la bitangente que el shader reconstruye, cross(N, T) · w, apunta
## donde crece la V de la textura (con la V de la imagen hacia abajo).
const BINORMAL_SIGN := -1.0

var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var tangents := PackedFloat32Array()
var uvs := PackedVector2Array()
var colors := PackedColorArray()
var uv2s := PackedVector2Array()
var customs := PackedFloat32Array()
var indices := PackedInt32Array()

## Atributos que se arrastran a los vértices siguientes, como en SurfaceTool.
var color := Color.WHITE
var uv2 := Vector2.ZERO
var custom := Color(0, 0, 0, 0)
## Solo la tablazón naval lleva UV2 y CUSTOM0 (naval_planks.gdshader).
var use_uv2 := false
var use_custom := false


func is_empty() -> bool:
	return indices.is_empty()


## Cuatro esquinas en el orden de la cara y los dos triángulos (0, i1, i2) y (0, i2, i3) como índices
## relativos: el llamante decide el sentido de giro. [u] y [v] son los ejes de proyección de la UV
## (uv = (p · u, p · v)), perpendiculares a [n].
func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, u: Vector3, v: Vector3,
		flip_order: bool) -> void:
	var base := vertices.size()
	var w := BINORMAL_SIGN if n.cross(u).dot(v) >= 0.0 else -BINORMAL_SIGN
	# Todo en línea: en GDScript una llamada a función cuesta más que los append que haría, y armar
	# un Packed*Array desde un literal, más todavía.
	vertices.append(a)
	normals.append(n)
	tangents.append(u.x)
	tangents.append(u.y)
	tangents.append(u.z)
	tangents.append(w)
	uvs.append(Vector2(a.dot(u), a.dot(v)))
	colors.append(color)
	vertices.append(b)
	normals.append(n)
	tangents.append(u.x)
	tangents.append(u.y)
	tangents.append(u.z)
	tangents.append(w)
	uvs.append(Vector2(b.dot(u), b.dot(v)))
	colors.append(color)
	vertices.append(c)
	normals.append(n)
	tangents.append(u.x)
	tangents.append(u.y)
	tangents.append(u.z)
	tangents.append(w)
	uvs.append(Vector2(c.dot(u), c.dot(v)))
	colors.append(color)
	vertices.append(d)
	normals.append(n)
	tangents.append(u.x)
	tangents.append(u.y)
	tangents.append(u.z)
	tangents.append(w)
	uvs.append(Vector2(d.dot(u), d.dot(v)))
	colors.append(color)
	if use_uv2 or use_custom:
		_extras(4)
	if flip_order:
		indices.append(base)
		indices.append(base + 1)
		indices.append(base + 2)
		indices.append(base)
		indices.append(base + 2)
		indices.append(base + 3)
	else:
		indices.append(base)
		indices.append(base + 2)
		indices.append(base + 1)
		indices.append(base)
		indices.append(base + 3)
		indices.append(base + 2)


## Un triángulo con los vértices ya en el orden en que se dibujan.
func triangle(a: Vector3, b: Vector3, c: Vector3, n: Vector3, u: Vector3, v: Vector3) -> void:
	var base := vertices.size()
	var w := BINORMAL_SIGN if n.cross(u).dot(v) >= 0.0 else -BINORMAL_SIGN
	vertices.append(a)
	normals.append(n)
	tangents.append(u.x)
	tangents.append(u.y)
	tangents.append(u.z)
	tangents.append(w)
	uvs.append(Vector2(a.dot(u), a.dot(v)))
	colors.append(color)
	vertices.append(b)
	normals.append(n)
	tangents.append(u.x)
	tangents.append(u.y)
	tangents.append(u.z)
	tangents.append(w)
	uvs.append(Vector2(b.dot(u), b.dot(v)))
	colors.append(color)
	vertices.append(c)
	normals.append(n)
	tangents.append(u.x)
	tangents.append(u.y)
	tangents.append(u.z)
	tangents.append(w)
	uvs.append(Vector2(c.dot(u), c.dot(v)))
	colors.append(color)
	if use_uv2 or use_custom:
		_extras(3)
	indices.append(base)
	indices.append(base + 1)
	indices.append(base + 2)


func _extras(count: int) -> void:
	for i in count:
		if use_uv2:
			uv2s.append(uv2)
		if use_custom:
			customs.append(custom.r)
			customs.append(custom.g)
			customs.append(custom.b)
			customs.append(custom.a)


## Formato extra para add_surface_from_arrays.
func format_flags() -> int:
	return (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) if use_custom else 0


func to_arrays() -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	if use_uv2:
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	if use_custom:
		arrays[Mesh.ARRAY_CUSTOM0] = customs
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays


## Añade la superficie a [mesh] (en el hilo principal: toca el servidor de render).
func commit(mesh: ArrayMesh) -> void:
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, to_arrays(), [], {}, format_flags())


## Los arrays de una superficie indexada como si no lo fuera (tres vértices por triángulo): para quien
## recorre los triángulos de una malla de chunk (pruebas, herramientas).
static func deindexed(arrays: Array) -> Array:
	var indices: Variant = arrays[Mesh.ARRAY_INDEX]
	if indices == null or (indices as PackedInt32Array).is_empty():
		return arrays
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	for slot in Mesh.ARRAY_MAX:
		var source: Variant = arrays[slot]
		if source == null or slot == Mesh.ARRAY_INDEX:
			continue
		var width := 1
		if slot == Mesh.ARRAY_TANGENT or slot == Mesh.ARRAY_CUSTOM0:
			width = 4
		var expanded: Variant = source.duplicate()
		expanded.resize(indices.size() * width)
		for i in indices.size():
			for k in width:
				expanded[i * width + k] = source[indices[i] * width + k]
		out[slot] = expanded
	return out
