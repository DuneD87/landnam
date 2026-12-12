class_name ChunkMeshBuilder
extends RefCounted

## Construye la mesh combinada de una grid de bloques con SurfaceTool, agrupando por material y
## emitiendo la geometría de cada tipo de bloque, incluidos paneles y tejados de paja.

enum Face { FRONT, BACK, RIGHT, LEFT, TOP, BOTTOM }

const FACE_DIRS: Array[Vector3i] = [
	Vector3i( 0,  0,  1),
	Vector3i( 0,  0, -1),
	Vector3i( 1,  0,  0),
	Vector3i(-1,  0,  0),
	Vector3i( 0,  1,  0),
	Vector3i( 0, -1,  0),
]
const SOLID_BLOCK_IDS: Array[int] = [0, 10]

## Escalones de daño visibles. La malla solo se reconstruye cuando un bloque cambia de escalón, así
## que el tinte tiene que ser función del ESCALÓN y no de la vida continua: si no, el color que se
## ve y el que corresponde se desincronizan entre reconstrucciones.
const DAMAGE_STEPS := 4
## Color al que tiende un bloque a punto de romperse. Va por el canal de color de vértice, que los
## materiales de bloque consumen con vertex_color_use_as_albedo.
const DAMAGE_TINT := Color(0.30, 0.26, 0.24)

## Ids de material que dejan ver lo que hay detrás. Los publica BlockDatabase al arrancar: la
## opacidad de un ShaderMaterial (el cristal) no se puede leer del recurso y el culling depende
## de ella. Un id que no esté aquí se juzga por su BaseMaterial3D, y si tampoco, es opaco.
static var translucent_material_ids: Dictionary = {}


## Escalón de daño de una vida normalizada. Intacto = DAMAGE_STEPS.
static func damage_step(hp: float) -> int:
	return clampi(int(ceil(clampf(hp, 0.0, 1.0) * DAMAGE_STEPS)), 0, DAMAGE_STEPS)


## Tinte de vértice de una vida normalizada, cuantizado al escalón.
static func damage_tint(hp: float) -> Color:
	var step := damage_step(hp)
	if step >= DAMAGE_STEPS:
		return Color.WHITE
	return Color.WHITE.lerp(DAMAGE_TINT, 1.0 - float(step) / float(DAMAGE_STEPS))


## Construye la ArrayMesh de los bloques (todos, o solo las celdas de `subset` si se pasa),
## con una surface por material. La oclusión de caras consulta siempre el diccionario completo, y
## depende del material: un vecino traslúcido no tapa la cara de al lado.
static func build_mesh(blocks: Dictionary, cell_size: float, _grid_transform: Transform3D, materials: Dictionary = {}, subset: Dictionary = {}) -> ArrayMesh:
	if blocks.is_empty():
		return null
	return commit_surfaces(prepare_surfaces(blocks, cell_size, _opaque_materials(materials), subset), materials)


## Solo geometría local. Cada tarea tiene sus propios SurfaceTool y recibe la opacidad ya
## resuelta para no consultar los materiales ni tocar el servidor de render desde el hilo.
static func prepare_surfaces(blocks: Dictionary, cell_size: float, opaque: Dictionary, subset: Dictionary) -> Dictionary:
	var source: Dictionary = subset if not subset.is_empty() else blocks
	var groups: Dictionary = {}
	for grid_pos: Vector3i in source:
		var mat_id: String = blocks[grid_pos].get("material_id", "")
		var infill: bool = blocks[grid_pos].get("naval_shape", {}).get("infill", false)
		if mat_id == "wood" and not infill and int(blocks[grid_pos]["block_id"]) in [NavalHullMesh.PARTIAL_ID, NavalHullMesh.FULL_ID]:
			mat_id += "|naval"
		if not groups.has(mat_id):
			groups[mat_id] = []
		groups[mat_id].append(grid_pos)

	var surfaces := {}

	for group_id: String in groups:
		var mat_id := group_id.trim_suffix("|naval")
		var naval := group_id.ends_with("|naval")
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var emitted := false
		var inside_memo := {}
		if naval:
			st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)

		for grid_pos: Vector3i in groups[group_id]:
			var info: Dictionary = blocks[grid_pos]
			var block_id: int = info["block_id"]

			var offset := Vector3(grid_pos) * cell_size
			var rot: Basis = info.get("rotation_basis", Basis.IDENTITY)

			# SurfaceTool arrastra el último atributo puesto a todos los vértices siguientes, así
			# que basta fijar el tinte una vez por bloque, antes de emitir su geometría.
			st.set_color(damage_tint(info.get("hp", 1.0)))
			# La tablazón naval corre a lo largo de la eslora de su pieza (+Z a proa antes de girarla),
			# también en los cubos macizos, que no giran su geometría pero guardan el giro de la pieza.
			# El sentido no cuenta: una proa girada 180° tiene que seguir las tablas del tramo de al lado.
			# CUSTOM0 dice qué caras dan a la bodega y dónde está la regala, que llevan otro acabado.
			if naval:
				var keel := rot * Vector3.BACK
				if keel.x < -0.01 or (absf(keel.x) <= 0.01 and keel.z < 0.0):
					keel = -keel
				st.set_uv2(Vector2(keel.x, keel.z))
				st.set_custom(0, NavalHullMesh.surface_custom(blocks, grid_pos, cell_size, inside_memo))

			if _is_solid(block_id):
				# Un cubo macizo ocupa siempre su celda. Girar sus esquinas alrededor
				# del origen desplazaba la malla, pero no sus colisiones ni los vecinos
				# que ocultan caras: aparecían agujeros junto a los rellenos navales.
				emitted = _emit_cube(st, grid_pos, offset, cell_size, blocks, false, mat_id, opaque) or emitted
			else:
				var actual_rot := rot
				var actual_flip := false
				if info.get("mirrored", false):
					var m_axis: int = info.get("mirror_axis", 0)
					var ms := Vector3.ONE
					ms[m_axis] = -1.0
					actual_rot = rot * Basis.from_scale(ms)
					actual_flip = true
				var hidden := _hidden_local_faces(blocks, grid_pos, actual_rot, mat_id, opaque)
				if block_id == NavalHullMesh.PARTIAL_ID:
					NavalHullMesh.emit(st, info.get("naval_shape", {}), offset, actual_rot, cell_size, actual_flip)
					emitted = true
				else:
					emitted = _emit_from_block_type(st, block_id, offset, actual_rot, cell_size, actual_flip, hidden, mat_id) or emitted

		# Un grupo puede quedarse sin una sola cara: bloques enterrados del todo, o una ventana
		# empotrada en un muro macizo. generate_tangents() sobre una superficie vacía es un error.
		if not emitted:
			continue

		st.generate_tangents()
		surfaces[group_id] = st
	return surfaces


## En el hilo principal, una vez terminada la preparación de todas las caras.
static func commit_surfaces(surfaces: Dictionary, materials: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for group_id: String in surfaces:
		var mat_id := group_id.trim_suffix("|naval")
		var st: SurfaceTool = surfaces[group_id]
		var surface_idx := mesh.get_surface_count()
		st.commit(mesh)

		if group_id.ends_with("|naval"):
			mesh.surface_set_material(surface_idx, NavalHullMesh.WOOD)
		elif materials.has(mat_id) and materials[mat_id] != null:
			mesh.surface_set_material(surface_idx, materials[mat_id])

	return mesh


## Caras de la celda tapadas por el vecino, en el marco LOCAL del bloque (la rotación se aplica a
## la dirección antes de buscar al vecino). Rampas y esquinas apoyan varias caras sobre caras
## completas de su celda, y esas se quitan igual que las de un cubo.
static func _hidden_local_faces(blocks: Dictionary, grid_pos: Vector3i, rot: Basis, mat_id: String,
		opaque: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for face_dir: Vector3i in FACE_DIRS:
		var world_dir := (rot * Vector3(face_dir)).round()
		out[face_dir] = _neighbor_occludes(blocks, grid_pos + Vector3i(world_dir), mat_id, opaque)
	return out


## Devuelve si el bloque ha llegado a emitir alguna cara.
static func _emit_from_block_type(st: SurfaceTool, block_id: int, offset: Vector3, rot: Basis, size: float, flip: bool, hidden: Dictionary, mat_id: String = "") -> bool:
	match block_id:
		1:  _emit_slope(st, offset, rot, size, flip, hidden)
		2:  _emit_corner(st, offset, rot, size, flip, hidden)
		3:  _emit_inv_corner(st, offset, rot, size, flip, hidden)
		4:
			var inset := BlockMeshGenerator.PANE_INSET
			if mat_id in BlockMeshGenerator.FLUSH_PANE_MATERIALS and not hidden.get(Vector3i(0, 0, -1), false):
				inset = 0.0
			return _emit_pane(st, offset, rot, size, flip, hidden, inset)
		5:  _emit_pane_slope(st, offset, rot, size, flip)
		6:  ThatchRoofMesh.emit(st, false, offset, rot, size, flip)
		7:  ThatchRoofMesh.emit(st, true, offset, rot, size, flip)
		16, 17, 18, 19, 20, 21, 22: ThatchRoofMesh.emit_piece(st, block_id, offset, rot, size, flip)
		8:
			var inset := BlockMeshGenerator.PANE_INSET if hidden.get(Vector3i(0, 0, -1), false) else 0.0
			_emit_pane_triangle(st, offset, rot, size, flip, inset)
		11: return _emit_box(st, offset, rot, size, flip, BlockMeshGenerator.POST_BOX, hidden)
		12: return _emit_box(st, offset, rot, size, flip, BlockMeshGenerator.BEAM_BOX, hidden)
		13: return _emit_brace(st, offset, rot, size, flip, hidden)
		14: return _emit_box(st, offset, rot, size, flip, BlockMeshGenerator.SLAB_BOX, hidden)
		15:
			_emit_box(st, offset, rot, size, flip, BlockMeshGenerator.BEAM_L_BOXES[0], hidden)
			_emit_box(st, offset, rot, size, flip, BlockMeshGenerator.BEAM_L_BOXES[1], hidden)
		_:
			push_warning("[ChunkMeshBuilder] Block ID %d no reconocido" % block_id)
			_emit_cube_no_cull(st, offset, rot, size, flip)
	# Rampas y esquinas siempre conservan su cara diagonal, que ningún vecino puede tapar.
	return true

static func _emit_inv_corner(st: SurfaceTool, offset: Vector3, rot: Basis, size: float, flip: bool, hidden: Dictionary = {}) -> void:
	var h := size
	var c := Vector3(h * 0.5, h * 0.5, h * 0.5)

	var v0 := rot * (Vector3(0, 0, h) - c) + c + offset
	var v1 := rot * (Vector3(h, 0, h) - c) + c + offset
	var v2 := rot * (Vector3(h, 0, 0) - c) + c + offset
	var v3 := rot * (Vector3(0, 0, 0) - c) + c + offset
	var v5 := rot * (Vector3(h, h, h) - c) + c + offset
	var v6 := rot * (Vector3(h, h, 0) - c) + c + offset
	var v7 := rot * (Vector3(0, h, 0) - c) + c + offset

	if not hidden.get(Vector3i(0, -1, 0), false):
		_add_quad(st, v3, v2, v1, v0, flip)
	if not hidden.get(Vector3i(0, 0, -1), false):
		_add_quad(st, v2, v3, v7, v6, flip)
	if not hidden.get(Vector3i(1, 0, 0), false):
		_add_quad(st, v1, v2, v6, v5, flip)

	if not hidden.get(Vector3i(0, 1, 0), false):
		_add_triangle(st, v5, v6, v7, flip)
	if not hidden.get(Vector3i(-1, 0, 0), false):
		_add_triangle(st, v3, v0, v7, flip)
	if not hidden.get(Vector3i(0, 0, 1), false):
		_add_triangle(st, v0, v1, v5, flip)

	_add_triangle(st, v0, v5, v7, flip)  # la cara diagonal, nunca tapada

static func _emit_cube(
	st: SurfaceTool,
	grid_pos: Vector3i,
	offset: Vector3,
	size: float,
	blocks: Dictionary,
	flip: bool,
	mat_id: String,
	opaque: Dictionary
) -> bool:
	var h := size

	var v0 := Vector3(0, 0, h) + offset
	var v1 := Vector3(h, 0, h) + offset
	var v2 := Vector3(h, 0, 0) + offset
	var v3 := offset
	var v4 := Vector3(0, h, h) + offset
	var v5 := Vector3(h, h, h) + offset
	var v6 := Vector3(h, h, 0) + offset
	var v7 := Vector3(0, h, 0) + offset

	var emitted := false
	if not _is_face_occluded(blocks, grid_pos, Face.FRONT, mat_id, opaque):
		_add_quad(st, v0, v1, v5, v4, flip)
		emitted = true
	if not _is_face_occluded(blocks, grid_pos, Face.BACK, mat_id, opaque):
		_add_quad(st, v2, v3, v7, v6, flip)
		emitted = true
	if not _is_face_occluded(blocks, grid_pos, Face.RIGHT, mat_id, opaque):
		_add_quad(st, v1, v2, v6, v5, flip)
		emitted = true
	if not _is_face_occluded(blocks, grid_pos, Face.LEFT, mat_id, opaque):
		_add_quad(st, v3, v0, v4, v7, flip)
		emitted = true
	if not _is_face_occluded(blocks, grid_pos, Face.TOP, mat_id, opaque):
		_add_quad(st, v4, v5, v6, v7, flip)
		emitted = true
	if not _is_face_occluded(blocks, grid_pos, Face.BOTTOM, mat_id, opaque):
		_add_quad(st, v3, v2, v1, v0, flip)
		emitted = true
	return emitted



## Caja [box] (dos esquinas en fracciones de celda, BlockMeshGenerator) girada [rot] en el centro de la
## celda. Las caras que caen en el borde de la celda se quitan si su vecino las tapa, como las del cubo.
static func _emit_box(st: SurfaceTool, offset: Vector3, rot: Basis, size: float, flip: bool,
		box: Array, hidden: Dictionary = {}) -> bool:
	var lo: Vector3 = box[0]
	var hi: Vector3 = box[1]
	var c := Vector3.ONE * size * 0.5
	var at := func(x: float, y: float, z: float) -> Vector3:
		return rot * (Vector3(x, y, z) * size - c) + c + offset
	# Cada cara con su dirección (local) y si toca el borde de la celda; (b - a) × (d - a) hacia fuera.
	var faces := [
		[Vector3i(0, 0, 1), hi.z >= 1.0, [Vector3(lo.x, lo.y, hi.z), Vector3(hi.x, lo.y, hi.z), Vector3(hi.x, hi.y, hi.z), Vector3(lo.x, hi.y, hi.z)]],
		[Vector3i(0, 0, -1), lo.z <= 0.0, [Vector3(hi.x, lo.y, lo.z), Vector3(lo.x, lo.y, lo.z), Vector3(lo.x, hi.y, lo.z), Vector3(hi.x, hi.y, lo.z)]],
		[Vector3i(1, 0, 0), hi.x >= 1.0, [Vector3(hi.x, lo.y, hi.z), Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(hi.x, hi.y, hi.z)]],
		[Vector3i(-1, 0, 0), lo.x <= 0.0, [Vector3(lo.x, lo.y, lo.z), Vector3(lo.x, lo.y, hi.z), Vector3(lo.x, hi.y, hi.z), Vector3(lo.x, hi.y, lo.z)]],
		[Vector3i(0, 1, 0), hi.y >= 1.0, [Vector3(lo.x, hi.y, hi.z), Vector3(hi.x, hi.y, hi.z), Vector3(hi.x, hi.y, lo.z), Vector3(lo.x, hi.y, lo.z)]],
		[Vector3i(0, -1, 0), lo.y <= 0.0, [Vector3(lo.x, lo.y, lo.z), Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, lo.y, hi.z), Vector3(lo.x, lo.y, hi.z)]],
	]
	var emitted := false
	for face: Array in faces:
		if face[1] and hidden.get(face[0], false):
			continue
		var q: Array = face[2]
		_add_quad(st, at.call(q[0].x, q[0].y, q[0].z), at.call(q[1].x, q[1].y, q[1].z),
			at.call(q[2].x, q[2].y, q[2].z), at.call(q[3].x, q[3].y, q[3].z), flip)
		emitted = true
	return emitted


## Riostra (BlockMeshGenerator.brace_points): prisma de base romboidal pegado a la cara -Z.
static func _emit_brace(st: SurfaceTool, offset: Vector3, rot: Basis, size: float, flip: bool,
		hidden: Dictionary = {}) -> bool:
	var c := Vector3.ONE * size * 0.5
	var p := BlockMeshGenerator.brace_points()
	for i in p.size():
		p[i] = rot * (p[i] * size - c) + c + offset
	# 0-3 la cara de atrás (z = 0), 4-7 la de delante, en sentido antihorario visto desde +Z.
	_add_quad(st, p[4], p[5], p[6], p[7], flip)
	if not hidden.get(Vector3i(0, 0, -1), false):
		_add_quad(st, p[0], p[3], p[2], p[1], flip)
	for i in 4:
		var j := (i + 1) % 4
		if i == 0 and hidden.get(Vector3i(0, -1, 0), false):
			continue
		if i == 2 and hidden.get(Vector3i(0, 1, 0), false):
			continue
		_add_quad(st, p[i], p[j], p[j + 4], p[i + 4], flip)
	return true

## Lámina pegada a la cara -Z local de la celda. Va al borde y no al centro para que sus aristas
## coincidan con las del panel inclinado, que por ser un plano a 45° solo puede ir de esquina a
## esquina. Las dos caras se emiten con giro opuesto en vez de quitar el culling en el material,
## que la forma la comparten materiales opacos. Cada lado se quita si su vecino lo tapa.
static func _emit_pane(st: SurfaceTool, offset: Vector3, rot: Basis, size: float, flip: bool, hidden: Dictionary = {}, inset: float = BlockMeshGenerator.PANE_INSET) -> bool:
	var h := size
	var c := Vector3(h * 0.5, h * 0.5, h * 0.5)
	var z := size * inset

	var p0 := rot * (Vector3(0, 0, z) - c) + c + offset
	var p1 := rot * (Vector3(h, 0, z) - c) + c + offset
	var p2 := rot * (Vector3(h, h, z) - c) + c + offset
	var p3 := rot * (Vector3(0, h, z) - c) + c + offset

	var emitted := false
	if not hidden.get(Vector3i(0, 0, 1), false):
		_add_quad(st, p0, p1, p2, p3, flip)
		emitted = true
	if not hidden.get(Vector3i(0, 0, -1), false):
		_add_quad(st, p3, p2, p1, p0, flip)
		emitted = true
	return emitted


## Lámina en el plano de la cara inclinada de la rampa, para cerrar techos y proas. Sus dos caras
## no se cullean nunca: la diagonal solo toca la celda por dos aristas y nadie puede taparla.
static func _emit_pane_slope(st: SurfaceTool, offset: Vector3, rot: Basis, size: float, flip: bool) -> void:
	var h := size
	var c := Vector3(h * 0.5, h * 0.5, h * 0.5)

	var q0 := rot * (Vector3(0, h, h) - c) + c + offset
	var q1 := rot * (Vector3(h, h, h) - c) + c + offset
	var q2 := rot * (Vector3(h, 0, 0) - c) + c + offset
	var q3 := rot * (Vector3(0, 0, 0) - c) + c + offset

	_add_quad(st, q0, q1, q2, q3, flip)
	_add_quad(st, q3, q2, q1, q0, flip)


## Panel con grosor en vez de una cuña que ocupe todo el fondo de la celda. Las UV de cada
## cara se proyectan en metros como en los muros, de modo que los troncos siguen horizontales.
static func _emit_pane_triangle(st: SurfaceTool, offset: Vector3, rot: Basis, size: float, flip: bool, inset: float = 0.0) -> void:
	var points := BlockMeshGenerator.pane_triangle_vertices(size)
	var center := Vector3.ONE * size * 0.5
	for i in points.size():
		# Contra un macizo se separa la cara, como el panel de ventana. En un frontón abierto
		# no hay vecino detrás: permanece al ras de la pared y de los paneles de al lado.
		points[i] = rot * (points[i] - Vector3.UP * size * 0.5 + Vector3.BACK * size * inset) + center + offset
	_add_triangle(st, points[0], points[2], points[1], flip)
	_add_triangle(st, points[3], points[4], points[5], flip)
	_add_quad(st, points[0], points[1], points[4], points[3], flip)
	_add_quad(st, points[1], points[2], points[5], points[4], flip)
	_add_quad(st, points[2], points[0], points[3], points[5], flip)


static func _emit_slope(st: SurfaceTool, offset: Vector3, rot: Basis, size: float, flip: bool, hidden: Dictionary = {}) -> void:
	var h := size
	var c := Vector3(h * 0.5, h * 0.5, h * 0.5)

	var v0 := rot * (Vector3(0, 0, h) - c) + c + offset
	var v1 := rot * (Vector3(h, 0, h) - c) + c + offset
	var v2 := rot * (Vector3(h, 0, 0) - c) + c + offset
	var v3 := rot * (Vector3(0, 0, 0) - c) + c + offset
	var v4 := rot * (Vector3(0, h, h) - c) + c + offset
	var v5 := rot * (Vector3(h, h, h) - c) + c + offset

	if not hidden.get(Vector3i(0, -1, 0), false):
		_add_quad(st, v3, v2, v1, v0, flip)
	if not hidden.get(Vector3i(0, 0, 1), false):
		_add_quad(st, v0, v1, v5, v4, flip)
	_add_quad(st, v4, v5, v2, v3, flip)  # la cara inclinada no la tapa ningún vecino
	if not hidden.get(Vector3i(-1, 0, 0), false):
		_add_triangle(st, v3, v0, v4, flip)
	if not hidden.get(Vector3i(1, 0, 0), false):
		_add_triangle(st, v1, v2, v5, flip)


static func _emit_corner(st: SurfaceTool, offset: Vector3, rot: Basis, size: float, flip: bool, hidden: Dictionary = {}) -> void:
	var h := size
	var c := Vector3(h * 0.5, h * 0.5, h * 0.5)

	var v0 := rot * (Vector3(0, 0, h) - c) + c + offset
	var v1 := rot * (Vector3(h, 0, h) - c) + c + offset
	var v2 := rot * (Vector3(h, 0, 0) - c) + c + offset
	var v3 := rot * (Vector3(0, 0, 0) - c) + c + offset
	var v4 := rot * (Vector3(0, h, h) - c) + c + offset

	if not hidden.get(Vector3i(0, -1, 0), false):
		_add_quad(st, v3, v2, v1, v0, flip)
	if not hidden.get(Vector3i(0, 0, 1), false):
		_add_triangle(st, v0, v1, v4, flip)
	if not hidden.get(Vector3i(-1, 0, 0), false):
		_add_triangle(st, v3, v0, v4, flip)
	# Las dos caras diagonales no caen sobre ninguna cara de la celda.
	_add_triangle(st, v4, v1, v2, flip)
	_add_triangle(st, v4, v2, v3, flip)


static func _emit_cube_no_cull(st: SurfaceTool, offset: Vector3, rot: Basis, size: float, flip: bool) -> void:
	var h := size
	var v0 := rot * Vector3(0, 0, h) + offset
	var v1 := rot * Vector3(h, 0, h) + offset
	var v2 := rot * Vector3(h, 0, 0) + offset
	var v3 := rot * Vector3(0, 0, 0) + offset
	var v4 := rot * Vector3(0, h, h) + offset
	var v5 := rot * Vector3(h, h, h) + offset
	var v6 := rot * Vector3(h, h, 0) + offset
	var v7 := rot * Vector3(0, h, 0) + offset
	_add_quad(st, v0, v1, v5, v4, flip)
	_add_quad(st, v2, v3, v7, v6, flip)
	_add_quad(st, v1, v2, v6, v5, flip)
	_add_quad(st, v3, v0, v4, v7, flip)
	_add_quad(st, v4, v5, v6, v7, flip)
	_add_quad(st, v3, v2, v1, v0, flip)


## Eje U con el que se proyecta la textura sobre una cara: siempre horizontal, para que troncos e
## hiladas de piedra queden tumbados en paredes y rampas. Una cara horizontal no tiene horizontal
## preferida y usa X. V es U × normal, que en las caras verticales apunta hacia abajo, como la V
## de la imagen.
static func uv_tangent(normal: Vector3) -> Vector3:
	var u := Vector3.UP.cross(normal)
	if u.length_squared() < 1e-6:
		return Vector3.RIGHT
	return u.normalized()


## UV de un vértice: su posición en la grid proyectada sobre el plano de su cara, en metros. La
## textura sigue de un bloque al de al lado sin costura, no se deforma en los triángulos de rampas y
## esquinas y conserva el tamaño con cualquier tamaño de celda; el material pone cuántos metros
## cubre una repetición (uv1_scale).
static func planar_uv(p: Vector3, u: Vector3, normal: Vector3) -> Vector2:
	return Vector2(p.dot(u), p.dot(u.cross(normal)))


static func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, flip: bool = false) -> void:
	if flip:
		var normal := (d - a).cross(b - a).normalized()
		var u := uv_tangent(normal)
		st.set_normal(normal)
		st.set_uv(planar_uv(a, u, normal)); st.add_vertex(a)
		st.set_uv(planar_uv(b, u, normal)); st.add_vertex(b)
		st.set_uv(planar_uv(c, u, normal)); st.add_vertex(c)

		st.set_normal(normal)
		st.set_uv(planar_uv(a, u, normal)); st.add_vertex(a)
		st.set_uv(planar_uv(c, u, normal)); st.add_vertex(c)
		st.set_uv(planar_uv(d, u, normal)); st.add_vertex(d)
	else:
		var normal := (b - a).cross(d - a).normalized()
		var u := uv_tangent(normal)
		st.set_normal(normal)
		st.set_uv(planar_uv(a, u, normal)); st.add_vertex(a)
		st.set_uv(planar_uv(c, u, normal)); st.add_vertex(c)
		st.set_uv(planar_uv(b, u, normal)); st.add_vertex(b)

		st.set_normal(normal)
		st.set_uv(planar_uv(a, u, normal)); st.add_vertex(a)
		st.set_uv(planar_uv(d, u, normal)); st.add_vertex(d)
		st.set_uv(planar_uv(c, u, normal)); st.add_vertex(c)


static func _add_triangle(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, flip: bool = false) -> void:
	if flip:
		var normal := (c - a).cross(b - a).normalized()
		var u := uv_tangent(normal)
		st.set_normal(normal)
		st.set_uv(planar_uv(a, u, normal)); st.add_vertex(a)
		st.set_uv(planar_uv(b, u, normal)); st.add_vertex(b)
		st.set_uv(planar_uv(c, u, normal)); st.add_vertex(c)
	else:
		var normal := (b - a).cross(c - a).normalized()
		var u := uv_tangent(normal)
		st.set_normal(normal)
		st.set_uv(planar_uv(a, u, normal)); st.add_vertex(a)
		st.set_uv(planar_uv(c, u, normal)); st.add_vertex(c)
		st.set_uv(planar_uv(b, u, normal)); st.add_vertex(b)


## Materiales que tapan lo que tienen detrás. Un material sin entrada, o que no sea BaseMaterial3D,
## se da por opaco: es como se comportaba la oclusión antes de que hubiera materiales traslúcidos.
static func _opaque_materials(materials: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for mat_id: String in materials:
		var base := materials[mat_id] as BaseMaterial3D
		out[mat_id] = base == null or base.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED
	# Los declarados traslúcidos mandan sobre lo que diga el recurso, y entran aunque la grid no
	# tenga su material cargado: si no, un cristal sin entrada volvería a contar como opaco.
	for mat_id: String in translucent_material_ids:
		out[mat_id] = false
	return out


## Si la cara de un cubo se puede quitar por tenerla tapada el vecino. Un vecino traslúcido solo
## tapa la cara si es de su mismo material: así el cristal contra cristal no apila dos capas de
## alpha en la cara interior común, pero la piedra pegada al cristal conserva su cara y no se ve
## un agujero al mirar a través.
static func _is_face_occluded(blocks: Dictionary, grid_pos: Vector3i, face: Face, mat_id: String, opaque: Dictionary) -> bool:
	return _neighbor_occludes(blocks, grid_pos + FACE_DIRS[face], mat_id, opaque)


static func _neighbor_occludes(blocks: Dictionary, neighbor_pos: Vector3i, mat_id: String,
		opaque: Dictionary) -> bool:
	if not blocks.has(neighbor_pos):
		return false
	var neighbor: Dictionary = blocks[neighbor_pos]
	if not _is_solid(neighbor["block_id"]):
		return false
	var neighbor_mat: String = neighbor.get("material_id", "")
	if opaque.get(neighbor_mat, true):
		return true
	return neighbor_mat == mat_id


static func _is_solid(block_id: int) -> bool:
	return block_id in SOLID_BLOCK_IDS
