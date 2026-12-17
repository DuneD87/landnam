extends Node3D

## godot --headless --path . res://tests/building/test_block_relief.tscn
## Recorte de silueta del relieve (block_relief.gdshader): límites de cara en CUSTOM0, qué aristas
## recortan y qué materiales pasan al shader de relieve.
var failures := 0

const ASHLAR := preload("res://data/building/ashlar.tres")
const CLOTH := preload("res://data/building/cloth.tres")
const OPEN := MeshBuffers.EDGE_OPEN


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if ok:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)


func _run() -> void:
	_check_shader()
	_check_material_swap()
	_check_single_cube()
	_check_wall_row()
	_check_concave_and_overhang()
	_check_bounds_contain_faces()
	_check_unclipped_shapes()
	_check_silhouette_direction()
	_check_miter()
	_check_slab_step()
	print("RESULT: ", "OK" if failures == 0 else "%d FAILED" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _check_shader() -> void:
	var names: Array = []
	for u: Dictionary in ChunkMeshBuilder.RELIEF_SHADER.get_shader_uniform_list():
		names.append(u["name"])
	check("heightmap_scale" in names and "uv1_scale" in names and "texture_orm" in names,
		"block_relief.gdshader compila y expone sus uniformes (%d)" % names.size())


func _check_material_swap() -> void:
	var blocks := {Vector3i.ZERO: _block(0, "ashlar"), Vector3i(3, 0, 0): _block(0, "cloth")}
	var mesh := ChunkMeshBuilder.build_mesh(blocks, 1.0, Transform3D.IDENTITY,
		{"ashlar": ASHLAR, "cloth": CLOTH})
	var by_name := {}
	for s in mesh.get_surface_count():
		var mat := mesh.surface_get_material(s)
		var has_custom := (mesh.surface_get_format(s) & Mesh.ARRAY_FORMAT_CUSTOM0) != 0
		by_name[mat.resource_name] = [mat, has_custom]
	var relief: Array = by_name.get("Ashlar (relieve)", [null, false])
	check(relief[0] is ShaderMaterial and relief[1], "la sillería pasa al shader de relieve con CUSTOM0")
	var cloth: Array = by_name.get("Cloth", [null, true])
	check(cloth[0] == CLOTH and not cloth[1], "la lona (sin heightmap) conserva su material y no lleva CUSTOM0")
	check(ChunkMeshBuilder.relief_material(ASHLAR) == relief[0], "el material de relieve se cachea por material de origen")


## Un cubo suelto: todas sus aristas dan al aire.
func _check_single_cube() -> void:
	var faces := _faces({Vector3i.ZERO: _block(0, "ashlar")})
	var closed := 0
	for f: Dictionary in faces:
		closed += _closed_sides(f)
	check(faces.size() == 6 and closed == 24, "un cubo suelto recorta las 4 aristas de sus 6 caras (%d/24)" % closed)


## Tres cubos en fila (X): las aristas entre bloques no recortan; las de los extremos, sí.
func _check_wall_row() -> void:
	var blocks := {}
	for x in 3:
		blocks[Vector3i(x, 0, 0)] = _block(0, "ashlar")
	var top_closed := []
	for f: Dictionary in _faces(blocks):
		if _facing(f, Vector3.UP):
			top_closed.append(_closed_sides(f))
	top_closed.sort()
	check(top_closed == [2, 3, 3], "en un muro de tres, la cara de arriba del centro recorta 2 aristas y las de los extremos 3 (%s)" % [top_closed])


## Suelo con un muro encima de su extremo: la arista de la esquina cóncava no recorta; el voladizo sí.
func _check_concave_and_overhang() -> void:
	var blocks := {
		Vector3i(0, 0, 0): _block(0, "ashlar"),
		Vector3i(1, 0, 0): _block(0, "ashlar"),
		Vector3i(1, 1, 0): _block(0, "ashlar"),
	}
	var wall_face: Dictionary = {}
	var floor_top: Dictionary = {}
	for f: Dictionary in _faces(blocks):
		if _facing(f, Vector3.LEFT) and f["center"].y > 1.0:
			wall_face = f
		if _facing(f, Vector3.UP) and f["center"].x < 1.0:
			floor_top = f
	# La cara -X del muro: su arista de abajo (y = 1) apoya en el suelo de (1, 0, 0).
	check(not wall_face.is_empty() and not _side_closed_at(wall_face, Vector3(1, 1, 0.5)),
		"la arista cóncava muro-suelo no recorta")
	check(not floor_top.is_empty() and not _side_closed_at(floor_top, Vector3(1, 1, 0.5)),
		"la cara de arriba del suelo no recorta contra el pie del muro")
	check(not floor_top.is_empty() and _side_closed_at(floor_top, Vector3(0, 1, 0.5)),
		"la arista libre del suelo sí recorta")
	var hang := {Vector3i(0, 0, 0): _block(0, "ashlar"), Vector3i(1, 1, 0): _block(0, "ashlar")}
	for f: Dictionary in _faces(hang):
		if _facing(f, Vector3.LEFT) and f["center"].y > 1.0:
			check(_side_closed_at(f, Vector3(1, 1, 0.5)), "un voladizo (nada debajo) recorta su arista de abajo")


## En todas las formas y giros, cada vértice cae dentro de los límites de su cara: si no, la cara
## entera se descartaría.
func _check_bounds_contain_faces() -> void:
	var bad := 0
	var total := 0
	for id: int in [0, 1, 2, 3, 4, 5, 8, 11, 12, 13, 14, 15]:
		for rx in 4:
			for ry in 4:
				var rot := Basis(Vector3.RIGHT, rx * PI * 0.5) * Basis(Vector3.UP, ry * PI * 0.5)
				var info := _block(id, "ashlar")
				info["rotation_basis"] = rot
				var arrays := _arrays({Vector3i.ZERO: info, Vector3i(1, 0, 0): _block(0, "ashlar")})
				var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
				var custom: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM0]
				for i in uv.size():
					total += 1
					var lo := Vector2(custom[i * 4], custom[i * 4 + 2])
					var hi := Vector2(custom[i * 4 + 1], custom[i * 4 + 3])
					if uv[i].x < lo.x - 1e-4 or uv[i].x > hi.x + 1e-4 or uv[i].y < lo.y - 1e-4 or uv[i].y > hi.y + 1e-4:
						bad += 1
	check(bad == 0 and total > 0, "todos los vértices caen dentro de los límites de su cara (%d malos de %d)" % [bad, total])


## La L de viga (dos cajas solapadas) y la paja no recortan.
func _check_unclipped_shapes() -> void:
	for id: int in [15, 6]:
		var closed := 0
		for f: Dictionary in _faces({Vector3i.ZERO: _block(id, "ashlar")}):
			closed += _closed_sides(f)
		check(closed == 0, "la forma %d no recorta ninguna arista" % id)


## Emula la prueba del shader en la cara +Z de un cubo, junto a su arista de arriba: mirando desde
## abajo (la cara de arriba de espaldas) el rayo puede salir por ella; desde arriba, no.
func _check_silhouette_direction() -> void:
	var front: Dictionary = {}
	for f: Dictionary in _faces({Vector3i.ZERO: _block(0, "ashlar")}):
		if _facing(f, Vector3.BACK):
			front = f
	var p := Vector3(0.5, 0.995, 1.0)
	var below := _may_clip(front, p, Vector3(0.5, 0.2, 3.0))
	var above := _may_clip(front, p, Vector3(0.5, 2.5, 3.0))
	check(below and not above, "junto a la arista de arriba solo recorta mirando desde abajo (abajo %s, arriba %s)" % [below, above])


## Lo que hace el shader antes de recortar: el desplazamiento máximo del rayo de parallax en la UV
## planar (T = u, -BINORMAL = v en MeshBuffers) ¿sale de la cara?
func _may_clip(face: Dictionary, p: Vector3, camera: Vector3, use_bend := true) -> bool:
	var eye := (camera - p).normalized()
	var u: Vector3 = face["u"]
	var v: Vector3 = face["v"]
	var n: Vector3 = face["normal"]
	var view := Vector3(eye.dot(u), eye.dot(v), eye.dot(n)).normalized()
	var depth := ChunkMeshBuilder.relief_depth_scale(ASHLAR) * 0.01 / maxf(view.z, ChunkMeshBuilder.relief_min_cos)
	var reach := Vector2(p.dot(u), p.dot(v)) - Vector2(view.x, view.y) * depth / ASHLAR.uv1_scale.x
	var b: Color = face["bounds"]
	if use_bend:
		# silhouette_bounds del shader: un lado solo cuenta si la cara de al lado da la espalda al ojo.
		var lim: Color = face["bend"] * view.z
		b.r = b.r if view.x > lim.r else -OPEN
		b.g = b.g if view.x < -lim.g else OPEN
		b.b = b.b if view.y > lim.b else -OPEN
		b.a = b.a if view.y < -lim.a else OPEN
	return reach.x < b.r or reach.x > b.g or reach.y < b.b or reach.y > b.a


## Inglete de 135°: un cubo y, a su lado, una rampa girada con la cara diagonal en vertical (como los
## remates de las murallas). Pasada la arista del cubo la superficie cae 45°: recorta, con su doblez. De
## frente (las dos caras a la vista) no debe recortar; de lado (la diagonal de espaldas), sí. Y la
## escalera de rampas sigue el mismo plano: entre una y la siguiente no recorta.
func _check_miter() -> void:
	var diag := Vector3(1, 0, -1).normalized()
	var rot := Basis.IDENTITY
	var found := false
	for i in 64:
		var r := Basis(Vector3.RIGHT, (i % 4) * PI * 0.5) * Basis(Vector3.UP, (i / 4 % 4) * PI * 0.5) \
			* Basis(Vector3.BACK, (i / 16) * PI * 0.5)
		var w := _block(1, "ashlar")
		w["rotation_basis"] = r
		for f: Dictionary in _faces({Vector3i(1, 0, 0): w}):
			if _facing(f, diag) and (f["center"] as Vector3).x - (f["center"] as Vector3).z > 0.9:
				rot = r
				found = true
		if found:
			break
	check(found, "hay un giro de la rampa con la cara diagonal en vertical, de (1, 0) a (2, 1)")
	if not found:
		return
	var wedge := _block(1, "ashlar")
	wedge["rotation_basis"] = rot
	var blocks := {Vector3i(0, 0, 0): _block(0, "ashlar"), Vector3i(1, 0, 0): wedge}
	var cube_front: Dictionary = {}
	var wedge_diag: Dictionary = {}
	for f: Dictionary in _faces(blocks):
		if _facing(f, Vector3.FORWARD) and (f["center"] as Vector3).x < 1.0:
			cube_front = f
		if _facing(f, diag):
			wedge_diag = f
	var corner := Vector3(1, 0.5, 0)
	check(not cube_front.is_empty() and _side_closed_at(cube_front, corner)
		and _bend_at(cube_front, corner) > 0.8 and _bend_at(cube_front, corner) < 1.5,
		"el cubo recorta su arista junto a la diagonal, con doblez de ~45° (cot %.2f)" % _bend_at(cube_front, corner))
	check(not wedge_diag.is_empty() and _side_closed_at(wedge_diag, corner)
		and _bend_at(wedge_diag, corner) > 0.8 and _bend_at(wedge_diag, corner) < 1.5,
		"la diagonal recorta su arista junto al cubo, con doblez de ~45° (cot %.2f)" % _bend_at(wedge_diag, corner))
	var p := Vector3(0.995, 0.5, 0.0)
	var front := Vector3(0.5, 0.5, -1.0)
	var side := Vector3(0.3, 0.5, -0.5)
	check(_may_clip(cube_front, p, front, false) and not _may_clip(cube_front, p, front),
		"con las dos caras de frente no recorta (sin el doblez, sí)")
	check(_may_clip(cube_front, p, side), "con la diagonal de espaldas, sí recorta")
	# La escalera: la rampa siguiente, una celda en diagonal, sigue el plano.
	var stair := {Vector3i(1, 0, 0): wedge, Vector3i(2, 0, 1): wedge.duplicate()}
	for f: Dictionary in _faces(stair):
		if _facing(f, diag) and (f["center"] as Vector3).x < 2.0:
			check(not _side_closed_at(f, Vector3(2, 0.5, 1)) and _side_closed_at(f, corner),
				"en la escalera de rampas la diagonal sigue: no recorta entre una y otra, sí en el remate")


## Un cubo junto a una losa (media altura): la losa cuenta como celda llena (MeshBuffers.BOX_SHAPES,
## por coste), así que la cara de arriba del cubo no recorta por ese lado; por el otro, sí.
func _check_slab_step() -> void:
	var blocks := {Vector3i(0, 0, 0): _block(0, "ashlar"), Vector3i(1, 0, 0): _block(14, "ashlar")}
	for f: Dictionary in _faces(blocks):
		if _facing(f, Vector3.UP) and (f["center"] as Vector3).y > 0.9:
			check(not _side_closed_at(f, Vector3(1, 1, 0.5)) and _side_closed_at(f, Vector3(0, 1, 0.5)),
				"la losa de al lado cierra la arista del cubo como un bloque lleno; la libre recorta")


# --- Utilidades ---

func _block(id: int, mat: String) -> Dictionary:
	return {"block_id": id, "material_id": mat, "rotation_basis": Basis.IDENTITY}


func _arrays(blocks: Dictionary) -> Array:
	var mesh := ChunkMeshBuilder.build_mesh(blocks, 1.0, Transform3D.IDENTITY, {"ashlar": ASHLAR})
	return mesh.surface_get_arrays(0)


## Caras (una por quad o triángulo: vértices unidos por los triángulos del índice) con normal, ejes,
## centro y límites.
func _faces(blocks: Dictionary) -> Array:
	var arrays := _arrays(blocks)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
	var custom: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM0]
	var bends: PackedByteArray = arrays[Mesh.ARRAY_CUSTOM1]
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var root := PackedInt32Array()
	root.resize(verts.size())
	for i in verts.size():
		root[i] = i
	for t in range(0, index.size(), 3):
		var r := _find(root, index[t])
		for k in [1, 2]:
			root[_find(root, index[t + k])] = r
	var faces := {}
	for i in verts.size():
		var key := _find(root, i)
		if not faces.has(key):
			var u := Vector3(tangents[i * 4], tangents[i * 4 + 1], tangents[i * 4 + 2])
			faces[key] = {"normal": normals[i], "u": u, "v": u.cross(normals[i]),
				"bounds": Color(custom[i * 4], custom[i * 4 + 1], custom[i * 4 + 2], custom[i * 4 + 3]),
				"bend": Color(bends[i * 4], bends[i * 4 + 1], bends[i * 4 + 2], bends[i * 4 + 3]) \
					* (MeshBuffers.BEND_RANGE / 255.0),
				"points": []}
		(faces[key]["points"] as Array).append(verts[i])
	var out := []
	for f: Dictionary in faces.values():
		var c := Vector3.ZERO
		for q: Vector3 in f["points"]:
			c += q
		f["center"] = c / float((f["points"] as Array).size())
		out.append(f)
	return out


func _facing(face: Dictionary, dir: Vector3) -> bool:
	return (face["normal"] as Vector3).dot(dir) > 0.99


func _find(root: PackedInt32Array, i: int) -> int:
	while root[i] != i:
		i = root[i]
	return i


func _closed_sides(face: Dictionary) -> int:
	var b: Color = face["bounds"]
	var count := 0
	for k in 4:
		if absf(b[k]) < OPEN * 0.5:
			count += 1
	return count


## Si el lado de la cara que pasa por [point] recorta.
func _side_closed_at(face: Dictionary, point: Vector3) -> bool:
	var b: Color = face["bounds"]
	var pu := point.dot(face["u"])
	var pv := point.dot(face["v"])
	return _near(b.r, pu) or _near(b.g, pu) or _near(b.b, pv) or _near(b.a, pv)


## Las tangentes vuelven comprimidas de la malla: en una cara diagonal u se desvía ~2e-5.
func _near(a: float, b: float) -> bool:
	return absf(a - b) < 1e-3


## El doblez (cot) del lado de la cara que pasa por [point], o -1 si no recorta.
func _bend_at(face: Dictionary, point: Vector3) -> float:
	var b: Color = face["bounds"]
	var bend: Color = face["bend"]
	var pu := point.dot(face["u"])
	var pv := point.dot(face["v"])
	for k in 4:
		var at := pu if k < 2 else pv
		if absf(b[k]) < OPEN * 0.5 and _near(b[k], at):
			return bend[k]
	return -1.0
