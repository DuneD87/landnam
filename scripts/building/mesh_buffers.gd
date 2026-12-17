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
var bends := PackedByteArray()
var indices := PackedInt32Array()

## Atributos que se arrastran a los vértices siguientes, como en SurfaceTool.
var color := Color.WHITE
var uv2 := Vector2.ZERO
var custom := Color(0, 0, 0, 0)
## La tablazón naval lleva UV2 y CUSTOM0 (naval_planks.gdshader); los materiales con relieve, CUSTOM0
## con los bordes de cada cara (use_edges, block_relief.gdshader).
var use_uv2 := false
var use_custom := false

## Recorte de silueta del relieve: cada cara lleva en CUSTOM0 sus límites en el espacio de la UV
## planar (u_min, u_max, v_min, v_max, en metros) y el shader descarta el píxel cuyo rayo de parallax
## sale de la cara por uno de ellos antes de tocar el relieve. Así una arista que da al aire se ve
## mordida como la textura (juntas, piedras que asoman) y no como un corte recto. Solo cuentan los
## lados de la cara alineados con u o v; los demás, y las aristas donde pasado el borde sigue habiendo
## macizo justo bajo la cara (el muro sigue, o un vecino tapa el hueco), se dejan abiertos con EDGE_OPEN.
## CUSTOM1 (RGBA8, mismo orden) lleva por lado cuánto se dobla la superficie en esa arista, como
## cot(ángulo) / BEND_RANGE: 0 en una esquina de 90° o más cerrada; en una de 135° (cubo junto a la cara
## diagonal de una rampa, los ingletes de las murallas) el shader solo recorta cuando la otra cara da la
## espalda a la cámara, que es cuando esa arista es silueta. Si no, abriría una rendija de cielo.
const EDGE_OPEN := 1.0e4
const EDGE_NONE := Color(-EDGE_OPEN, EDGE_OPEN, -EDGE_OPEN, EDGE_OPEN)
## Lo que se aparta la sonda de la arista, hacia fuera de la cara, en celdas; y lo que baja bajo ella,
## en fracción de eso: con 1/4, una superficie que se dobla menos de ~14° sigue contando como la misma.
const EDGE_PROBE := 0.02
const EDGE_SINK := 0.25
const BEND_RANGE := 4.0
## Direcciones (cos, sin) en que se busca el macizo pasada una arista abierta, de la de dentro de la cara
## (casi -n) a la de fuera (casi t), y la cot del ángulo de cada una. La primera libre acota el doblez.
const BEND_SAMPLES: Array[Vector2] = [Vector2(0.0872, 0.9962), Vector2(0.3420, 0.9397), Vector2(0.5, 0.8660),
	Vector2(0.6428, 0.7660), Vector2(0.7431, 0.6691), Vector2(0.8192, 0.5736), Vector2(0.8829, 0.4695),
	Vector2(0.9397, 0.3420)]
const BEND_COTS: Array[float] = [0.0, 0.3640, 0.5774, 0.8391, 1.1106, 1.4281, 1.8807, 2.7475]
## Cajas que sabe medir _solid_at, además de rampas y esquinas (1, 2, 3). El resto cuenta como celda
## llena, o vacía si es la propia. La losa (14) va como llena a propósito: medirla costaba ~30 ms de
## mallado en una muralla (el adarve son cientos de losas) y solo ganaba la esquina cubo-losa.
const BOX_SHAPES := {11: [BlockMeshGenerator.POST_BOX], 12: [BlockMeshGenerator.BEAM_BOX],
	15: BlockMeshGenerator.BEAM_L_BOXES}
var use_edges := false
## Para mirar qué hay al otro lado de cada arista: los bloques de la grid entera, la celda del bloque
## que se está emitiendo y si sus aristas pueden recortarse (formas convexas, de una pieza).
var edge_blocks: Dictionary = {}
var edge_cell_size := 1.0
var edge_cell := Vector3i.ZERO
var clip_edges := false
## El doblez de cada lado de la cara en curso (ver CUSTOM1), lo deja _edge_bounds_*.
var edge_bend := Color(0, 0, 0, 0)
## Celda → su forma para _solid_at (_shape_of).
var _shape_memo: Dictionary = {}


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
	if use_edges:
		if clip_edges:
			custom = _edge_bounds_quad(a, b, c, d, n, u, v)
		else:
			custom = EDGE_NONE
			edge_bend = Color(0, 0, 0, 0)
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
	if use_edges:
		if clip_edges:
			custom = _edge_bounds_tri(a, b, c, n, u, v)
		else:
			custom = EDGE_NONE
			edge_bend = Color(0, 0, 0, 0)
	if use_uv2 or use_custom:
		_extras(3)
	indices.append(base)
	indices.append(base + 1)
	indices.append(base + 2)


## Límites de recorte de una cara (ver use_edges), con sus vértices en el orden del contorno. Cada lado
## de la cara que cae en u_min, u_max, v_min o v_max se mira con _edge_bend.
## Desenrollado, y con los casos comunes en línea (celda vacía con esquina de 90°, o un cubo que la
## cierra): es el camino caliente del mallado y cada llamada en GDScript cuesta más que la cuenta que
## hace. Solo las aristas junto a rampas, esquinas, postes o vigas llaman a _edge_bend. Generado igual para quads y
## triángulos.
func _edge_bounds_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, u: Vector3, v: Vector3) -> Color:
	var au := a.dot(u)
	var av := a.dot(v)
	var bu := b.dot(u)
	var bv := b.dot(v)
	var cu := c.dot(u)
	var cv := c.dot(v)
	var du := d.dot(u)
	var dv := d.dot(v)
	var lo_u := minf(minf(minf(au, bu), cu), du)
	var hi_u := maxf(maxf(maxf(au, bu), cu), du)
	var lo_v := minf(minf(minf(av, bv), cv), dv)
	var hi_v := maxf(maxf(maxf(av, bv), cv), dv)
	var tol := 1e-4 * edge_cell_size
	var probe := EDGE_PROBE * edge_cell_size
	var inv := 1.0 / edge_cell_size
	var sink := n * EDGE_SINK
	var c85 := BEND_SAMPLES[0].x
	var s85 := BEND_SAMPLES[0].y
	var mid: Vector3
	var cell: Vector3i
	var bid: int
	var k: float
	var out := EDGE_NONE
	edge_bend = Color(0, 0, 0, 0)
	if absf(au - lo_u) < tol and absf(bu - lo_u) < tol:
		mid = (a + b) * 0.5
		cell = Vector3i(((mid + (-u - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, -u, n)
		elif edge_blocks.has(Vector3i(((mid + (-u * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, -u, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.r = lo_u
			edge_bend.r = k
	elif absf(au - hi_u) < tol and absf(bu - hi_u) < tol:
		mid = (a + b) * 0.5
		cell = Vector3i(((mid + (u - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, u, n)
		elif edge_blocks.has(Vector3i(((mid + (u * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, u, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.g = hi_u
			edge_bend.g = k
	elif absf(av - lo_v) < tol and absf(bv - lo_v) < tol:
		mid = (a + b) * 0.5
		cell = Vector3i(((mid + (-v - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, -v, n)
		elif edge_blocks.has(Vector3i(((mid + (-v * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, -v, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.b = lo_v
			edge_bend.b = k
	elif absf(av - hi_v) < tol and absf(bv - hi_v) < tol:
		mid = (a + b) * 0.5
		cell = Vector3i(((mid + (v - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, v, n)
		elif edge_blocks.has(Vector3i(((mid + (v * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, v, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.a = hi_v
			edge_bend.a = k
	if absf(bu - lo_u) < tol and absf(cu - lo_u) < tol:
		mid = (b + c) * 0.5
		cell = Vector3i(((mid + (-u - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, -u, n)
		elif edge_blocks.has(Vector3i(((mid + (-u * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, -u, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.r = lo_u
			edge_bend.r = k
	elif absf(bu - hi_u) < tol and absf(cu - hi_u) < tol:
		mid = (b + c) * 0.5
		cell = Vector3i(((mid + (u - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, u, n)
		elif edge_blocks.has(Vector3i(((mid + (u * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, u, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.g = hi_u
			edge_bend.g = k
	elif absf(bv - lo_v) < tol and absf(cv - lo_v) < tol:
		mid = (b + c) * 0.5
		cell = Vector3i(((mid + (-v - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, -v, n)
		elif edge_blocks.has(Vector3i(((mid + (-v * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, -v, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.b = lo_v
			edge_bend.b = k
	elif absf(bv - hi_v) < tol and absf(cv - hi_v) < tol:
		mid = (b + c) * 0.5
		cell = Vector3i(((mid + (v - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, v, n)
		elif edge_blocks.has(Vector3i(((mid + (v * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, v, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.a = hi_v
			edge_bend.a = k
	if absf(cu - lo_u) < tol and absf(du - lo_u) < tol:
		mid = (c + d) * 0.5
		cell = Vector3i(((mid + (-u - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, -u, n)
		elif edge_blocks.has(Vector3i(((mid + (-u * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, -u, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.r = lo_u
			edge_bend.r = k
	elif absf(cu - hi_u) < tol and absf(du - hi_u) < tol:
		mid = (c + d) * 0.5
		cell = Vector3i(((mid + (u - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, u, n)
		elif edge_blocks.has(Vector3i(((mid + (u * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, u, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.g = hi_u
			edge_bend.g = k
	elif absf(cv - lo_v) < tol and absf(dv - lo_v) < tol:
		mid = (c + d) * 0.5
		cell = Vector3i(((mid + (-v - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, -v, n)
		elif edge_blocks.has(Vector3i(((mid + (-v * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, -v, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.b = lo_v
			edge_bend.b = k
	elif absf(cv - hi_v) < tol and absf(dv - hi_v) < tol:
		mid = (c + d) * 0.5
		cell = Vector3i(((mid + (v - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, v, n)
		elif edge_blocks.has(Vector3i(((mid + (v * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, v, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.a = hi_v
			edge_bend.a = k
	if absf(du - lo_u) < tol and absf(au - lo_u) < tol:
		mid = (d + a) * 0.5
		cell = Vector3i(((mid + (-u - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, -u, n)
		elif edge_blocks.has(Vector3i(((mid + (-u * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, -u, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.r = lo_u
			edge_bend.r = k
	elif absf(du - hi_u) < tol and absf(au - hi_u) < tol:
		mid = (d + a) * 0.5
		cell = Vector3i(((mid + (u - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, u, n)
		elif edge_blocks.has(Vector3i(((mid + (u * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, u, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.g = hi_u
			edge_bend.g = k
	elif absf(dv - lo_v) < tol and absf(av - lo_v) < tol:
		mid = (d + a) * 0.5
		cell = Vector3i(((mid + (-v - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, -v, n)
		elif edge_blocks.has(Vector3i(((mid + (-v * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, -v, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.b = lo_v
			edge_bend.b = k
	elif absf(dv - hi_v) < tol and absf(av - hi_v) < tol:
		mid = (d + a) * 0.5
		cell = Vector3i(((mid + (v - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, v, n)
		elif edge_blocks.has(Vector3i(((mid + (v * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, v, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.a = hi_v
			edge_bend.a = k
	return out


func _edge_bounds_tri(a: Vector3, b: Vector3, c: Vector3, n: Vector3, u: Vector3, v: Vector3) -> Color:
	var au := a.dot(u)
	var av := a.dot(v)
	var bu := b.dot(u)
	var bv := b.dot(v)
	var cu := c.dot(u)
	var cv := c.dot(v)
	var lo_u := minf(minf(au, bu), cu)
	var hi_u := maxf(maxf(au, bu), cu)
	var lo_v := minf(minf(av, bv), cv)
	var hi_v := maxf(maxf(av, bv), cv)
	var tol := 1e-4 * edge_cell_size
	var probe := EDGE_PROBE * edge_cell_size
	var inv := 1.0 / edge_cell_size
	var sink := n * EDGE_SINK
	var c85 := BEND_SAMPLES[0].x
	var s85 := BEND_SAMPLES[0].y
	var mid: Vector3
	var cell: Vector3i
	var bid: int
	var k: float
	var out := EDGE_NONE
	edge_bend = Color(0, 0, 0, 0)
	if absf(au - lo_u) < tol and absf(bu - lo_u) < tol:
		mid = (a + b) * 0.5
		cell = Vector3i(((mid + (-u - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, -u, n)
		elif edge_blocks.has(Vector3i(((mid + (-u * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, -u, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.r = lo_u
			edge_bend.r = k
	elif absf(au - hi_u) < tol and absf(bu - hi_u) < tol:
		mid = (a + b) * 0.5
		cell = Vector3i(((mid + (u - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, u, n)
		elif edge_blocks.has(Vector3i(((mid + (u * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, u, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.g = hi_u
			edge_bend.g = k
	elif absf(av - lo_v) < tol and absf(bv - lo_v) < tol:
		mid = (a + b) * 0.5
		cell = Vector3i(((mid + (-v - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, -v, n)
		elif edge_blocks.has(Vector3i(((mid + (-v * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, -v, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.b = lo_v
			edge_bend.b = k
	elif absf(av - hi_v) < tol and absf(bv - hi_v) < tol:
		mid = (a + b) * 0.5
		cell = Vector3i(((mid + (v - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, v, n)
		elif edge_blocks.has(Vector3i(((mid + (v * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, v, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.a = hi_v
			edge_bend.a = k
	if absf(bu - lo_u) < tol and absf(cu - lo_u) < tol:
		mid = (b + c) * 0.5
		cell = Vector3i(((mid + (-u - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, -u, n)
		elif edge_blocks.has(Vector3i(((mid + (-u * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, -u, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.r = lo_u
			edge_bend.r = k
	elif absf(bu - hi_u) < tol and absf(cu - hi_u) < tol:
		mid = (b + c) * 0.5
		cell = Vector3i(((mid + (u - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, u, n)
		elif edge_blocks.has(Vector3i(((mid + (u * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, u, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.g = hi_u
			edge_bend.g = k
	elif absf(bv - lo_v) < tol and absf(cv - lo_v) < tol:
		mid = (b + c) * 0.5
		cell = Vector3i(((mid + (-v - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, -v, n)
		elif edge_blocks.has(Vector3i(((mid + (-v * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, -v, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.b = lo_v
			edge_bend.b = k
	elif absf(bv - hi_v) < tol and absf(cv - hi_v) < tol:
		mid = (b + c) * 0.5
		cell = Vector3i(((mid + (v - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, v, n)
		elif edge_blocks.has(Vector3i(((mid + (v * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, v, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.a = hi_v
			edge_bend.a = k
	if absf(cu - lo_u) < tol and absf(au - lo_u) < tol:
		mid = (c + a) * 0.5
		cell = Vector3i(((mid + (-u - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, -u, n)
		elif edge_blocks.has(Vector3i(((mid + (-u * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, -u, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.r = lo_u
			edge_bend.r = k
	elif absf(cu - hi_u) < tol and absf(au - hi_u) < tol:
		mid = (c + a) * 0.5
		cell = Vector3i(((mid + (u - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, u, n)
		elif edge_blocks.has(Vector3i(((mid + (u * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, u, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.g = hi_u
			edge_bend.g = k
	elif absf(cv - lo_v) < tol and absf(av - lo_v) < tol:
		mid = (c + a) * 0.5
		cell = Vector3i(((mid + (-v - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, -v, n)
		elif edge_blocks.has(Vector3i(((mid + (-v * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, -v, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.b = lo_v
			edge_bend.b = k
	elif absf(cv - hi_v) < tol and absf(av - hi_v) < tol:
		mid = (c + a) * 0.5
		cell = Vector3i(((mid + (v - sink) * probe) * inv).floor())
		if edge_blocks.has(cell):
			bid = edge_blocks[cell].block_id
			k = -1.0 if bid == 0 or bid == 10 or bid == 14 else _edge_bend(mid, v, n)
		elif edge_blocks.has(Vector3i(((mid + (v * c85 - n * s85) * probe) * inv).floor())):
			k = _edge_bend(mid, v, n)
		else:
			k = 0.0
		if k >= 0.0:
			out.a = hi_v
			edge_bend.a = k
	return out


## Si la arista de punto medio [mid] (lado [t] de la cara de normal [n]) da al aire: -1 si pasado el
## borde, un poco bajo la cara, hay macizo (el muro sigue, o una esquina cóncava); si no, el doblez de la
## superficie ahí como cot(ángulo) / BEND_RANGE (0 en una esquina de 90°).
func _edge_bend(mid: Vector3, t: Vector3, n: Vector3) -> float:
	var probe := EDGE_PROBE * edge_cell_size
	if _solid_at(mid + (t - n * EDGE_SINK) * probe):
		return -1.0
	# Casi siempre es una esquina de 90°: la primera muestra ya está libre. Si no, el macizo empieza en
	# algún ángulo de la lista (hacia la cara, todo libre; hacia dentro, todo macizo): por bisección.
	var s: Vector2 = BEND_SAMPLES[0]
	if not _solid_at(mid + (t * s.x - n * s.y) * probe):
		return 0.0
	var solid := 0
	var free := BEND_SAMPLES.size()
	while free - solid > 1:
		var i := (solid + free) >> 1
		s = BEND_SAMPLES[i]
		if _solid_at(mid + (t * s.x - n * s.y) * probe):
			solid = i
		else:
			free = i
	return minf(BEND_COTS[free] / BEND_RANGE, 1.0) if free < BEND_COTS.size() else 1.0


## Si el punto [p] (espacio de la grid, metros) cae dentro de algún bloque. Cubos, rampas, esquinas y
## cajas con su forma; lo demás como celda llena, salvo el propio bloque, que entonces cuenta como aire
## (pasada su arista se sale de él: las formas que recortan son convexas).
func _solid_at(p: Vector3) -> bool:
	var f := p / edge_cell_size
	var cell := Vector3i(f.floor())
	var shape: Variant = _shape_memo.get(cell)
	if shape == null:
		shape = _shape_of(cell)
		_shape_memo[cell] = shape
	if shape is bool:
		return shape
	if shape is int:
		# Forma que no sabe medir: llena, salvo la del propio bloque (ver arriba).
		return cell != edge_cell
	var entry: Array = shape
	var q: Vector3 = (entry[1] as Basis) * (f - Vector3(cell) - Vector3(0.5, 0.5, 0.5)) + Vector3(0.5, 0.5, 0.5)
	match int(entry[0]):
		1:
			return q.y <= q.z
		2:
			return q.x + q.y <= 1.0 and q.y <= q.z
		3:
			return q.y + q.z - q.x <= 1.0
	for box: Array in BOX_SHAPES[int(entry[0])]:
		var lo: Vector3 = box[0]
		var hi: Vector3 = box[1]
		if q.x >= lo.x and q.y >= lo.y and q.z >= lo.z and q.x <= hi.x and q.y <= hi.y and q.z <= hi.z:
			return true
	return false


## Lo que _solid_at necesita de la celda [cell]: true/false si es llena o vacía del todo, el block_id
## si es una forma que no sabe medir, o [block_id, del espacio de la grid al del bloque sin girar (con
## su espejo)].
func _shape_of(cell: Vector3i) -> Variant:
	if not edge_blocks.has(cell):
		return false
	var info: Dictionary = edge_blocks[cell]
	var id: int = info.block_id
	if id == 0 or id == 10:
		return true
	if id != 1 and id != 2 and id != 3 and not BOX_SHAPES.has(id):
		return id
	var to_local := (info.get("rotation_basis", Basis.IDENTITY) as Basis).transposed()
	if info.get("mirrored", false):
		var ms := Vector3.ONE
		ms[int(info.get("mirror_axis", 0))] = -1.0
		to_local = Basis.from_scale(ms) * to_local
	return [id, to_local]


func _extras(count: int) -> void:
	for i in count:
		if use_uv2:
			uv2s.append(uv2)
		if use_custom:
			customs.append(custom.r)
			customs.append(custom.g)
			customs.append(custom.b)
			customs.append(custom.a)
		if use_edges:
			bends.append(edge_bend.r8)
			bends.append(edge_bend.g8)
			bends.append(edge_bend.b8)
			bends.append(edge_bend.a8)


## Formato extra para add_surface_from_arrays.
func format_flags() -> int:
	var flags := (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) if use_custom else 0
	if use_edges:
		flags |= Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT
	return flags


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
	if use_edges:
		arrays[Mesh.ARRAY_CUSTOM1] = bends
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
		if slot == Mesh.ARRAY_TANGENT or slot == Mesh.ARRAY_CUSTOM0 or slot == Mesh.ARRAY_CUSTOM1:
			width = 4
		var expanded: Variant = source.duplicate()
		expanded.resize(indices.size() * width)
		for i in indices.size():
			for k in width:
				expanded[i * width + k] = source[indices[i] * width + k]
		out[slot] = expanded
	return out
