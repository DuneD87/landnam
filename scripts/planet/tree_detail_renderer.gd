class_name TreeDetailRenderer
extends Node3D

## Geometría cercana de los árboles Branching, en las MISMAS posiciones que sus impostores.
##
## Todos los árboles salen de una sola banda del instancer (la lejana), que dibuja el
## impostor octaédrico y crea un VoxelInstancerRigidBody por árbol cercano (colisión, tala,
## posaderos) con el transform exacto de la instancia. Este nodo lee esos cuerpos y dibuja
## con MultiMesh el LOD0/LOD1/LOD2 de cada árbol según su distancia real a la cámara.
## Antes había una banda cercana aparte y el instancer genera posiciones distintas por
## item (su semilla lleva el id): en el relevo unos árboles se desvanecían y aparecían
## otros, además de cambiar de aspecto.
##
## Entre LODs, las hojas del que sale se transforman en las del siguiente (lod_fade); la madera y el
## impostor se funden con tramado sobre el mismo árbol (fade_in/fade_out de
## tree_wind.gdshaderinc, por distancia a la cámara del jugador). Aquí solo se decide qué
## árboles entran en cada MultiMesh, con margen: el shader hace el corte exacto cada frame.
## El reparto lo hace TreeInstanceIndex (C++, extensión Tree3D): en GDScript costaba varios
## milisegundos por barrido en un bosque denso.

## [inicio, fin] del fundido de salida de LOD0, LOD1 y LOD2 (el impostor entra en el último).
## A 45 m/s, los relevos de 4 m duraban apenas 5 fotogramas a 60 Hz. Se amplían
## alrededor de los mismos centros para que la copa y su sombra cambien poco a poco.
const LOD_FADES := [Vector2(25.0, 35.0), Vector2(51.0, 63.0), Vector2(132.0, 163.0)]
## Desplazamiento máximo del tramo por árbol, en metros. Las celdas cubren los dos
## extremos. Con el margen, el detalle sigue dentro de los 200 m de los cuerpos.
const LOD_SPREAD := [6.0, 11.0, 26.0]
## Margen de pertenencia: cuánto puede moverse la cámara entre dos repartos.
const MARGIN := 4.0
const REFRESH_MOVE := 3.0
## Presupuesto por fotograma para subir celdas cambiadas (µs). Un reparto cambia ~200 celdas
## y subirlas de golpe costaba ~1 ms en un solo fotograma; MARGIN cubre el retraso.
## Solo mientras la cámara va despacio: el retraso de la subida diferida es REFRESH_MOVE más lo
## que avanza durante la subida, y al volar deprisa pasaba de MARGIN y los árboles de los
## bordes de cada LOD quedaban en la celda de otro (a 80 m/s, huecos de hasta 240 árboles
## que parpadeaban). Entonces el reparto se sube entero en su fotograma.
const UPLOAD_BUDGET_USEC := 350
## Celdas de los MultiMesh. Godot recorta un MultiMesh entero por su AABB: con uno solo por
## LOD se dibujaban todos sus árboles (y en cada cascada de sombra) aunque casi todos
## quedaran fuera de cámara.
const CELL_SIZE := 64.0
## Multiplicador de celda por LOD: el anillo del LOD2 tiene la mayoría de los árboles, y con
## celdas de 32 m eran ~1.200 MultiMesh (9 especies x 3 LODs). Con celdas base de 64 m
## se reducen las llamadas sin cambiar posiciones, mallas ni distancias de los relevos.
const LOD_CELL_SCALES: Array[int] = [1, 1, 2]
## LODs que proyectan sombra. Desde el LOD2 la sombra la proyecta el impostor (un quad visto
## desde la luz) con el mismo tramado con que sale la del LOD1: la geometría del LOD2 en las
## cascadas eran 12 M de primitivas y ~1 ms de GPU en un bosque denso.
const SHADOW_LODS := 2

var instancer: VoxelInstancer
## LODs que proyectan sombra con las opciones gráficas: todos los de SHADOW_LODS, solo el LOD0
## (sombras de vegetación cercanas) o ninguno.
var _shadow_lods := SHADOW_LODS
## Coste del último reparto (µs) y del último _process (µs), para las medidas.
var last_sweep_usec := 0
var last_frame_usec := 0
## Parte del reparto que se va en el índice (C++) y número de celdas subidas.
var last_collect_usec := 0
var last_changed_cells := 0
## Por item: mallas, celdas activas y nodos libres de cada LOD. El número de nodos depende
## del máximo de celdas simultáneas, aunque el jugador recorra el planeta entero.
var _items: Dictionary = {}
var _index := TreeInstanceIndex.new()
## Cuerpos recién creados: su transform se lee en el siguiente reparto.
var _pending: Array[VoxelInstancerRigidBody] = []
var _dirty := true
var _last_camera := Vector3(INF, INF, INF)
var _previous_eye := Vector3(INF, INF, INF)
## Fotogramas que lleva la subida diferida en curso y los que tardó la última.
var _upload_frames := 0
var _last_upload_frames := 3
var _lod_ranges := PackedFloat32Array()
## Celdas cambiadas pendientes de subir: [library id, Vector4i, PackedFloat32Array].
var _uploads: Array = []
var _next_upload := 0


func _init(p_instancer: VoxelInstancer) -> void:
	name = "TreeDetailRenderer"
	instancer = p_instancer
	_shadow_lods = shadow_lods()
	top_level = true
	# El proyecto tiene la interpolación física activada: un MultiMesh interpolado mezcla cada
	# instancia con la del mismo índice en el buffer anterior. Al rehacer el reparto de una
	# celda cambia qué árbol ocupa cada índice, y durante un fotograma los árboles aparecían a
	# medio camino entre dos árboles distintos (parpadeo, árboles de otro tamaño).
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_index.cell_size = CELL_SIZE
	_index.lod_cell_scales = PackedInt32Array(LOD_CELL_SCALES)
	for lod in 3:
		var limits := lod_range(lod)
		_lod_ranges.append(limits.x)
		_lod_ranges.append(limits.y)
	instancer.child_entered_tree.connect(_on_instancer_child_entered)
	instancer.child_exiting_tree.connect(_on_instancer_child_exiting)


## Intervalo que debe estar disponible para todos los árboles, también los talados.
static func lod_range(lod: int) -> Vector2:
	var begin := 0.0
	if lod > 0:
		begin = LOD_FADES[lod - 1].x - LOD_SPREAD[lod - 1] - MARGIN
	return Vector2(begin, LOD_FADES[lod].y + LOD_SPREAD[lod] + MARGIN)


## Número de LODs que proyectan sombra con las opciones gráficas.
static func shadow_lods() -> int:
	return [0, 1, SHADOW_LODS][SettingsManager.vegetation_shadows()]


## Relevo de un LOD de geometría: sale en su tramo y entra en el del LOD anterior. Entre LODs de
## geometría la hoja se transforma en vez de fundirse (lod_morph_*, tree_foliage_body.gdshaderinc) si
## la especie trae los datos; la madera, las palmeras y el paso al impostor van con tramado.
static func lod_fade(lod: int) -> Dictionary:
	var fade := {"fade_out_start": LOD_FADES[lod].x, "fade_out_end": LOD_FADES[lod].y,
		"fade_out_spread": LOD_SPREAD[lod], "lod_morph_in": lod > 0, "lod_morph_out": lod < LOD_FADES.size() - 1,
		"shadow_fade_dither": lod == shadow_lods() - 1}
	if lod > 0:
		fade["fade_in_start"] = LOD_FADES[lod - 1].x
		fade["fade_in_end"] = LOD_FADES[lod - 1].y
		fade["fade_in_spread"] = LOD_SPREAD[lod - 1]
	return fade


## Fundido de entrada del impostor: el mismo tramo en que sale el LOD2. Su sombra entra
## donde deja de proyectarla la geometría (ver SHADOW_LODS).
static func impostor_fade() -> Dictionary:
	return {"fade_in_start": LOD_FADES[2].x, "fade_in_end": LOD_FADES[2].y,
		"fade_in_spread": LOD_SPREAD[2],
		"shadow_fade_in_spread": LOD_SPREAD[SHADOW_LODS - 1],
		"shadow_fade_in_start": LOD_FADES[SHADOW_LODS - 1].x,
		"shadow_fade_in_end": LOD_FADES[SHADOW_LODS - 1].y}


func register_item(library_id: int, lod_meshes: Array) -> void:
	_items[library_id] = {"meshes": lod_meshes, "cells": {}, "free": [[], [], []]}
	_index.reset_changes()
	# Cuerpos que ya existían antes del registro (recarga de la vegetación).
	for child in instancer.get_children():
		if child is VoxelInstancerRigidBody and child.get_library_item_id() == library_id:
			_on_instancer_child_entered(child)


## Mallas de detalle (LOD0-LOD2) de un item registrado, con sus materiales de fundido.
func lod_meshes(library_id: int) -> Array:
	return _items.get(library_id, {}).get("meshes", [])


func _on_instancer_child_entered(node: Node) -> void:
	var body := node as VoxelInstancerRigidBody
	if body != null and _items.has(body.get_library_item_id()):
		_pending.append(body)
		_dirty = true


func _on_instancer_child_exiting(node: Node) -> void:
	var body := node as VoxelInstancerRigidBody
	if body == null:
		return
	var id := body.get_instance_id()
	if _index.has(id):
		_index.remove(id)
		_dirty = true
	else:
		_pending.erase(body)


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or _items.is_empty():
		return
	var eye := camera.global_position
	var frame_start := Time.get_ticks_usec()
	var step := eye.distance_to(_previous_eye) if _previous_eye.is_finite() else 0.0
	_previous_eye = eye
	var due := _dirty or eye.distance_to(_last_camera) >= REFRESH_MOVE
	if step * (_last_upload_frames + 1) > MARGIN - REFRESH_MOVE:
		_flush_uploads(-1)
		if due:
			refresh(eye, true)
	# El reparto y la subida van en fotogramas distintos: juntos sumaban ~1,5 ms en uno.
	elif _uploads.is_empty() and due:
		refresh(eye, false)
		_upload_frames = 0
	elif not _uploads.is_empty():
		_flush_uploads(UPLOAD_BUDGET_USEC)
		_upload_frames += 1
		if _uploads.is_empty():
			_last_upload_frames = _upload_frames
	last_frame_usec = Time.get_ticks_usec() - frame_start


## Reparte los árboles cercanos entre los MultiMesh de su celda y LOD. Con immediate = false
## las celdas cambiadas se suben en los fotogramas siguientes (ver UPLOAD_BUDGET_USEC).
func refresh(eye: Vector3, immediate: bool = true) -> void:
	var t0 := Time.get_ticks_usec()
	_dirty = false
	_last_camera = eye
	for body in _pending:
		if not is_instance_valid(body) or not body.is_inside_tree():
			continue
		# Un cuerpo que el instancer ya ha soltado (detach_and_destroy: _parent a null y
		# queue_free) sigue en el árbol hasta el final del fotograma y su id sale -1.
		var library_id := body.get_library_item_id()
		if _items.has(library_id):
			_index.add(body.get_instance_id(), library_id, body.global_transform)
	_pending.clear()

	# Solo llegan las celdas que cambian (y las que se vacían, con el buffer vacío).
	var t1 := Time.get_ticks_usec()
	var changes: Array = _index.collect_changes(eye, _lod_ranges[-1], _lod_ranges)
	last_collect_usec = Time.get_ticks_usec() - t1
	last_changed_cells = changes.size()
	_uploads.append_array(changes)
	if immediate:
		_flush_uploads(-1)
	last_sweep_usec = Time.get_ticks_usec() - t0


## Sube celdas pendientes hasta agotar el presupuesto (µs); -1 = todas.
func _flush_uploads(budget_usec: int) -> void:
	if _uploads.is_empty():
		return
	var start := Time.get_ticks_usec()
	while _next_upload < _uploads.size():
		var result: Array = _uploads[_next_upload]
		_set_cell(result[0], result[1], result[2])
		_uploads[_next_upload] = null
		_next_upload += 1
		if budget_usec >= 0 and Time.get_ticks_usec() - start >= budget_usec:
			break
	if _next_upload == _uploads.size():
		_uploads.clear()
		_next_upload = 0


## Sube `buffer` al MultiMesh de la celda (lo crea si hace falta) o lo oculta si está vacío.
func _set_cell(library_id: int, slot: Vector4i, buffer: PackedFloat32Array) -> void:
	var item: Dictionary = _items[library_id]
	var cells: Dictionary = item.cells
	var mmi: MultiMeshInstance3D = cells.get(slot)
	if buffer.is_empty():
		if mmi != null:
			mmi.visible = false
			mmi.multimesh.instance_count = 0
			cells.erase(slot)
			item.free[slot.w].append(mmi)
		return
	if mmi == null:
		var available: Array = item.free[slot.w]
		if not available.is_empty():
			mmi = available.pop_back()
		else:
			mmi = _new_cell(item.meshes[slot.w], slot.w)
		cells[slot] = mmi
	var count: int = buffer.size() / 12
	if mmi.multimesh.instance_count != count:
		mmi.multimesh.instance_count = count
	mmi.multimesh.buffer = buffer
	mmi.visible = true


func _new_cell(mesh: Mesh, lod: int) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = multimesh
	# La muesca de la tala (TreeFelling) solo pinta la capa NOTCH; las otras dos separan lo que hace
	# sombra a los fuegos.
	mmi.layers = RenderLayers.NOTCH | (RenderLayers.TREES if lod == 0 else RenderLayers.TREES_FAR)
	if lod >= _shadow_lods:
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	return mmi
