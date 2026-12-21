class_name Farmland
extends RefCounted

## La tierra arada de los campos (CropField) pintada por el propio terreno: cada campo cercano se pasa a
## los sombreadores (shaders/lib/farmland.gdshaderinc) como su rejilla (esquina, ejes y celdas) y un
## bloque de máscara (arada, regada), en texturas globales en coordenadas canónicas (mundo + el
## desplazamiento del origen flotante). planet_biomes.gdshader dibuja los surcos y grass_wind.gdshader
## no deja brotar la hierba encima. Van los MAX más cercanos a la cámara a menos de REACH m.
## Ver docs/farming.md.

const MAX := 16
const SPAN := 32
const REACH := 400.0
## Cada cuánto (s) se vuelven a elegir los cercanos aunque no cambie nada (la cámara se mueve).
const RESELECT := 2.0

static var _dirty := true
static var _last_frame := -1
static var _reselect_left := 0.0
static var _data_image: Image
static var _data_texture: ImageTexture
static var _mask_image: Image
static var _mask_texture: ImageTexture
static var _origin: FloatingOrigin
static var _shown := 0


## Las variables globales del shader, por si project.godot no las trae: sin ellas no compilan el
## terreno ni la hierba. Antes de cargar el planeta.
static func register_globals() -> void:
	for entry in [[&"farmland", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, null],
			[&"farmland_mask", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, null],
			[&"farmland_count", RenderingServer.GLOBAL_VAR_TYPE_INT, 0],
			[&"farmland_bounds", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO]]:
		if not ProjectSettings.has_setting("shader_globals/" + String(entry[0])):
			RenderingServer.global_shader_parameter_add(entry[0], entry[1], entry[2])


## Algo ha cambiado en un campo (arado, regado, quitado): se vuelve a subir en el próximo update.
static func touch() -> void:
	_dirty = true


## Lo llama cada campo en su _process; sube una vez por fotograma como mucho, si ha cambiado algo o
## cada RESELECT s.
static func update(tree: SceneTree, delta: float) -> void:
	var frame := Engine.get_process_frames()
	if frame == _last_frame:
		return
	_last_frame = frame
	_reselect_left -= delta
	if not _dirty and _reselect_left > 0.0:
		return
	_dirty = false
	_reselect_left = RESELECT
	_upload(tree)


## Sin campos (al cargar otra partida): vacía lo que ven los sombreadores.
static func clear() -> void:
	if _data_texture != null and _shown > 0:
		_shown = 0
		RenderingServer.global_shader_parameter_set(&"farmland_count", 0)
	_dirty = true


static func _upload(tree: SceneTree) -> void:
	if _data_image == null:
		_data_image = Image.create(MAX, 4, false, Image.FORMAT_RGBAF)
		_data_texture = ImageTexture.create_from_image(_data_image)
		_mask_image = Image.create(MAX * SPAN, SPAN, false, Image.FORMAT_RG8)
		_mask_texture = ImageTexture.create_from_image(_mask_image)
		RenderingServer.global_shader_parameter_set(&"farmland", _data_texture)
		RenderingServer.global_shader_parameter_set(&"farmland_mask", _mask_texture)
	var camera := tree.root.get_viewport().get_camera_3d() if tree.root != null else null
	var eye := camera.global_position if camera != null else Vector3.ZERO
	var fields: Array[CropField] = []
	# Los del jugador y los de adorno de los poblados (CropField.decor), juntos por distancia.
	for node in tree.get_nodes_in_group(CropField.GROUP) + tree.get_nodes_in_group(CropField.DECOR_GROUP):
		var field := node as CropField
		if field != null and field.is_inside_tree() and not field.is_queued_for_deletion() \
				and not field.cells.is_empty() and field.global_position.distance_to(eye) <= REACH:
			fields.append(field)
	fields.sort_custom(func(a: CropField, b: CropField) -> bool:
		return a.global_position.distance_squared_to(eye) < b.global_position.distance_squared_to(eye))
	if fields.size() > MAX:
		fields.resize(MAX)
	_data_image.fill(Color(0, 0, 0, 0))
	_mask_image.fill(Color(0, 0, 0, 0))
	var offset := _offset()
	var low := Vector3.INF
	var high := -Vector3.INF
	for i in fields.size():
		var field := fields[i]
		var box := field.bounds()
		var xf := field.global_transform
		var corner := xf * Vector3(box.position.x, 0.0, box.position.y) + offset
		var ax := xf.basis.x.normalized()
		var az := xf.basis.z.normalized()
		var up := xf.basis.y.normalized()
		_data_image.set_pixel(i, 0, Color(corner.x, corner.y, corner.z, box.size.x))
		_data_image.set_pixel(i, 1, Color(ax.x, ax.y, ax.z, box.size.y))
		_data_image.set_pixel(i, 2, Color(az.x, az.y, az.z, 0.0))
		_data_image.set_pixel(i, 3, Color(up.x, up.y, up.z, 0.0))
		for key: Vector2i in field.cells:
			var x := key.x - box.position.x
			var z := key.y - box.position.y
			if x < 0 or z < 0 or x >= SPAN or z >= SPAN:
				continue
			_mask_image.set_pixel(i * SPAN + x, z, Color(1.0, field.wetness(key), 0.0))
		for k in 4:
			var p := xf * Vector3(box.position.x + box.size.x * float(k & 1), 0.0,
				box.position.y + box.size.y * float(k >> 1)) + offset
			low = low.min(p)
			high = high.max(p)
	_data_texture.update(_data_image)
	_mask_texture.update(_mask_image)
	_shown = fields.size()
	RenderingServer.global_shader_parameter_set(&"farmland_count", _shown)
	var bounds := Vector4.ZERO
	if _shown > 0:
		var mid := (low + high) * 0.5
		bounds = Vector4(mid.x, mid.y, mid.z, (high - low).length() * 0.5 + 4.0)
	RenderingServer.global_shader_parameter_set(&"farmland_bounds", bounds)


## Desplazamiento del origen flotante (global canónico = global actual + esto).
static func _offset() -> Vector3:
	if _origin == null or not is_instance_valid(_origin):
		var tree := Engine.get_main_loop() as SceneTree
		_origin = tree.get_first_node_in_group(&"floating_origin_manager") as FloatingOrigin if tree != null else null
	return _origin.total_offset if _origin != null else Vector3.ZERO
