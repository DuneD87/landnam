extends Node

const BLOCK_CUBE_ID := 0
const BLOCK_SLOPE_ID := 1
const BLOCK_CORNER_ID := 2
const BLOCK_INV_CORNER_ID := 3
const BLOCK_PANE_ID := 4
const BLOCK_PANE_SLOPE_ID := 5
const BLOCK_THATCH_SLOPE_ID := 6
const BLOCK_THATCH_RIDGE_ID := 7
const BLOCK_PANE_TRIANGLE_ID := 8
const BLOCK_NAVAL_CURVE_ID := 9
const BLOCK_NAVAL_FULL_ID := 10
## Carpintería y losa (BlockMeshGenerator: POST_BOX, BEAM_BOX, brace_points, SLAB_BOX).
const BLOCK_POST_ID := 11
const BLOCK_BEAM_ID := 12
const BLOCK_BRACE_ID := 13
const BLOCK_SLAB_ID := 14
const BLOCK_BEAM_L_ID := 15
## Tejado a cuatro aguas (ThatchRoofMesh.HIP_IDS): esquina de limatesa, remate de cumbrera y cúspide.
const BLOCK_THATCH_HIP_ID := 16
const BLOCK_THATCH_RIDGE_END_ID := 17
const BLOCK_THATCH_APEX_ID := 18
## Tejados de planta en L o redonda (HouseDesign): limahoya, dos limahoyas, cruce de cuatro y limatesa con
## limahoya (ThatchRoofMesh.PIECE_MASKS).
const BLOCK_THATCH_VALLEY_ID := 19
const BLOCK_THATCH_VALLEYS_ID := 20
const BLOCK_THATCH_CROSS_ID := 21
const BLOCK_THATCH_HIP_VALLEY_ID := 22
const BASIC_BLOCK_IDS: Array[int] = [0, 1, 2, 3, 4, 5]
const CARPENTRY_IDS: Array[int] = [BLOCK_POST_ID, BLOCK_BEAM_ID, BLOCK_BEAM_L_ID, BLOCK_BRACE_ID]
const ROOF_IDS: Array[int] = [BLOCK_THATCH_SLOPE_ID, BLOCK_THATCH_RIDGE_ID, BLOCK_THATCH_HIP_ID,
	BLOCK_THATCH_RIDGE_END_ID, BLOCK_THATCH_APEX_ID, BLOCK_THATCH_VALLEY_ID, BLOCK_THATCH_VALLEYS_ID,
	BLOCK_THATCH_CROSS_ID, BLOCK_THATCH_HIP_VALLEY_ID]

signal materials_ready
## Salta cada vez que un item estrena icono, para que la UI ya pintada se refresque sobre la
## marcha en vez de esperar al final de una tanda que dura segundos.
signal icon_generated

var _blocks: Dictionary = {}
var _block_items: Dictionary = {}

var build_materials: Array[BuildMaterial] = []
var _block_material_items: Array[ItemData] = []
var _icon_generator: BlockIconGenerator = null
var _materials_generated: bool = false
var _translucent_materials: Array[Material] = []

func _ready() -> void:
	_register_default_blocks()
	_register_default_materials()
	_icon_generator = BlockIconGenerator.new()
	add_child(_icon_generator)
	_create_block_material_items()
	_generate_all_icons()

	print("[BlockDatabase] Registrados %d bloques." % _blocks.size())


## Si los iconos ya están renderizados. Quien pinte items antes de tiempo tiene que repintarlos
## con icon_generated, o se queda con la textura vacía para siempre.
func are_materials_ready() -> bool:
	return _materials_generated


## Renderiza en serie todos los iconos del juego. Un único coroutine a propósito: el generador
## comparte viewport y MeshInstance, y dos cadenas de iconos a la vez se pisan el render entre
## await y await, de modo que cada una acaba capturando el bloque de la otra.
func _generate_all_icons() -> void:
	await _generate_material_item_icons()
	await _generate_block_material_icons()
	_assign_generic_block_icons()
	_materials_generated = true
	materials_ready.emit()

	var missing := 0
	for item in _block_material_items:
		if not item.icon:
			missing += 1
	if missing > 0:
		push_warning("[BlockDatabase] %d de %d items bloque+material se quedaron sin icono." % [missing, _block_material_items.size()])
	print("[BlockDatabase] Generated icons for %d block+material items." % _block_material_items.size())


## El icono genérico reutiliza el primer material compatible que ya esté renderizado.
## Cada render cuesta dos frames; en el arranque, con el terreno streameando, son décimas de segundo.
func _assign_generic_block_icons() -> void:
	if build_materials.is_empty():
		return
	for item in _block_material_items:
		if not item.icon:
			continue
		var block := get_block(item.block_id)
		if block and not block.preview_icon:
			block.preview_icon = item.icon
		var generic := _block_items.get(item.block_id) as ItemData
		if generic and not generic.icon:
			generic.icon = item.icon


func _register_default_materials() -> void:
	var stone := BuildMaterial.new()
	stone.material_id = "stone"
	stone.display_name = "BUILD_MAT_STONE"
	stone.item = ItemCatalog.get_item(&"stone_01")
	stone.base_cost = 1
	stone.density_kg_m3 = 2400.0
	stone.allowed_block_ids = BASIC_BLOCK_IDS.duplicate()
	stone.allowed_block_ids.append_array([BLOCK_SLAB_ID, BLOCK_POST_ID])
	stone.sound_material = &"rock"
	stone.surface_material = stone.item.surface_material
	build_materials.append(stone)

	var wood := BuildMaterial.new()
	wood.material_id = "wood"
	wood.display_name = "BUILD_MAT_WOOD"
	wood.item = ItemCatalog.get_item(&"wood_01")
	wood.base_cost = 1
	wood.density_kg_m3 = 500.0
	# Peso por volumen estanco: tablas y entramado, más cuadernas, cubierta, aparejo, lastre y la carga
	# de a bordo, que no se construyen bloque a bloque. Con el 10 % (solo tablas) un casco de 24 m
	# calaba 20 cm y flotaba como un corcho; con la mitad cala ~1,2 m, un cuarto de su volumen.
	wood.solid_fraction = 0.50
	wood.buoyant = true
	wood.allowed_block_ids = BASIC_BLOCK_IDS.duplicate()
	wood.allowed_block_ids.append(BLOCK_PANE_TRIANGLE_ID)
	wood.allowed_block_ids.append_array(CARPENTRY_IDS)
	wood.allowed_block_ids.append(BLOCK_SLAB_ID)
	wood.sound_material = &"wood"
	wood.surface_material = wood.item.surface_material
	build_materials.append(wood)

	var glass := BuildMaterial.new()
	glass.material_id = "glass"
	glass.display_name = "BUILD_MAT_GLASS"
	glass.item = ItemCatalog.get_item(&"glass_01")
	glass.base_cost = 1
	glass.density_kg_m3 = 2500.0
	glass.allowed_block_ids = BASIC_BLOCK_IDS
	glass.sound_material = &"tile"
	glass.surface_material = glass.item.surface_material
	glass.preview_color = Color(0.60, 0.85, 0.95)
	glass.translucent = true
	# El icono se renderiza sobre fondo transparente y con el shader del cristal saldría un
	# fantasma; se dibuja con un sucedáneo opaco del mismo color.
	var glass_icon := StandardMaterial3D.new()
	glass_icon.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_icon.albedo_color = Color(0.74, 0.85, 0.87, 0.7)
	glass_icon.roughness = 0.25
	glass.icon_material = glass_icon
	build_materials.append(glass)

	var thatch := BuildMaterial.new()
	thatch.material_id = "thatch"
	thatch.display_name = "BUILD_MAT_THATCH"
	thatch.item = ItemCatalog.get_item(&"plant_fiber")
	thatch.base_cost = 2
	thatch.density_kg_m3 = 80.0
	thatch.allowed_block_ids = ROOF_IDS.duplicate()
	thatch.surface_material = preload("res://data/building/thatch.tres")
	thatch.preview_color = Color("b99a57")
	thatch.sound_material = &"wood"
	build_materials.append(thatch)

	_register_village_materials()
	_publish_translucent_materials()
	print("[BlockDatabase] Registered %d materials." % build_materials.size())


## Los materiales de las casas de los poblados (texturas de tools/building/gen_block_textures.py):
## enlucido, tablas, tejuelas, tepe, sillería y lona; y los de la casa a medida (HouseDesign): piedra
## seca, bálago (con sus capas de briznas, straw_shell.gdshader) y madera curtida. Las tejuelas, el tepe
## y el bálago cubren las piezas de tejado de la paja.
func _register_village_materials() -> void:
	var plain: Array[int] = [BLOCK_CUBE_ID, BLOCK_SLOPE_ID, BLOCK_CORNER_ID, BLOCK_INV_CORNER_ID]
	var specs := [
		# id, objeto, coste, densidad, sonido, formas
		["plaster", &"stone_01", 1, 1600.0, &"rock", plain + [BLOCK_PANE_ID, BLOCK_PANE_TRIANGLE_ID, BLOCK_SLAB_ID]],
		["planks", &"wood_01", 1, 500.0, &"wood", BASIC_BLOCK_IDS + CARPENTRY_IDS + [BLOCK_PANE_TRIANGLE_ID, BLOCK_SLAB_ID]],
		["shingles", &"wood_01", 1, 450.0, &"wood", ROOF_IDS + [BLOCK_SLOPE_ID, BLOCK_CORNER_ID]],
		["turf", &"plant_fiber", 2, 1500.0, &"rock", plain + ROOF_IDS],
		["ashlar", &"stone_01", 2, 2500.0, &"rock", BASIC_BLOCK_IDS + [BLOCK_SLAB_ID, BLOCK_POST_ID]],
		["cloth", &"plant_fiber", 1, 300.0, &"wood", [BLOCK_PANE_ID, BLOCK_PANE_SLOPE_ID, BLOCK_PANE_TRIANGLE_ID]],
		# Los de la casa de la edad del hierro (HouseDesign): piedra seca, bálago y madera curtida.
		["drystone", &"stone_01", 1, 2300.0, &"rock", BASIC_BLOCK_IDS + [BLOCK_SLAB_ID, BLOCK_POST_ID]],
		["straw", &"plant_fiber", 2, 90.0, &"wood", ROOF_IDS],
		["weathered", &"wood_01", 1, 500.0, &"wood", BASIC_BLOCK_IDS + CARPENTRY_IDS + [BLOCK_PANE_TRIANGLE_ID, BLOCK_SLAB_ID]],
	]
	for spec: Array in specs:
		var mat := BuildMaterial.new()
		mat.material_id = spec[0]
		mat.display_name = "BUILD_MAT_" + String(spec[0]).to_upper()
		mat.item = ItemCatalog.get_item(spec[1])
		mat.base_cost = spec[2]
		mat.density_kg_m3 = spec[3]
		mat.sound_material = spec[4]
		var ids: Array[int] = []
		ids.assign(spec[5])
		mat.allowed_block_ids = ids
		mat.surface_material = load("res://data/building/%s.tres" % spec[0])
		if spec[0] == "planks" or spec[0] == "weathered":
			mat.solid_fraction = 0.5
			mat.buoyant = true
		build_materials.append(mat)


## Publica al mallador qué materiales dejan ver lo que hay detrás. La opacidad de un ShaderMaterial
## no se puede leer del recurso y el culling de caras depende de ella.
func _publish_translucent_materials() -> void:
	var ids: Dictionary = {}
	_translucent_materials.clear()
	for mat in build_materials:
		if not mat.translucent:
			continue
		ids[mat.material_id] = true
		if mat.surface_material:
			_translucent_materials.append(mat.surface_material)
	ChunkMeshBuilder.translucent_material_ids = ids


## Materiales de construcción traslúcidos. Los usa el sistema de agua para empujarles los
## parámetros de niebla cada frame (un cristal sumergido se nieblea a sí mismo), así que devuelve
## el array cacheado y no uno nuevo.
func get_translucent_materials() -> Array[Material]:
	return _translucent_materials

## Material con el que dibujar el icono de un material de construcción.
func _icon_material_of(mat: BuildMaterial) -> Material:
	return mat.icon_material if mat.icon_material else mat.surface_material


## El sucedáneo de icono de un material de superficie de construcción (el cristal), o el mismo si
## no tiene. Para las miniaturas, que copian mallas ya hechas con el material de verdad.
func icon_material_for_surface(surface: Material) -> Material:
	for mat in build_materials:
		if mat.surface_material == surface and mat.icon_material:
			return mat.icon_material
	return surface


## Rellena el icono de los items de material que no traen uno pintado, renderizando un cubo con su
## material. Los que ya tienen icono (piedra, madera) se dejan como están.
func _generate_material_item_icons() -> void:
	var cube := get_block(BLOCK_CUBE_ID)
	if not cube:
		return
	for mat in build_materials:
		if not mat.item or mat.item.icon:
			continue
		var icon := await _icon_generator.generate_icon(cube.mesh, _icon_material_of(mat))
		if icon:
			mat.item.icon = icon
			icon_generated.emit()

## Crea el ItemData de cada combinación bloque+material. Su nombre es la clave ITEM_<ID>
## (ITEM_BLOCK_CUBE_STONE): cada idioma lo forma a su manera («Stone cube», «Cubo de piedra»). Síncrono a propósito: el hotbar restaura
## sus huecos por (block_id, material_id) y, si los items todavía no existen, cae al bloque
## genérico —que no lleva material— y acaba colocando el que hubiera seleccionado.
func _create_block_material_items() -> void:
	_block_material_items.clear()
	for mat in build_materials:
		for block_id in get_all_ids():
			if not mat.allowed_block_ids.is_empty() and block_id not in mat.allowed_block_ids:
				continue
			var block := get_block(block_id)
			var item := ItemData.new()
			item.id = StringName("block_%s_%s" % [block.block_name, mat.material_id])
			item.display_name = "ITEM_" + String(item.id).to_upper()
			item.description = block.block_description
			item.category = ItemData.Category.BLOCK
			item.block_id = block.block_id
			item.build_material_id = mat.material_id
			item.surface_material = mat.surface_material
			item.stackable = false
			item.max_stack = 1
			_block_material_items.append(item)


## Rellena el icono de los items bloque+material, ya creados.
func _generate_block_material_icons() -> void:
	for item in _block_material_items:
		var block := get_block(item.block_id)
		var mat := get_material_by_id(item.build_material_id)
		if not block or not mat:
			continue
		var icon := await _icon_generator.generate_icon(block.for_material(mat.material_id).mesh, _icon_material_of(mat), block.icon_yaw)
		if icon:
			item.icon = icon
			icon_generated.emit()


func get_block_items_by_material() -> Dictionary:
	var result := {}
	for mat in build_materials:
		result[mat.material_id] = {
			"display_name": mat.display_name,
			"items": [] as Array[ItemData]
		}
	for item in _block_material_items:
		if result.has(item.build_material_id):
			result[item.build_material_id]["items"].append(item)
	return result

## El item de una combinación bloque+material, o null si no existe.
func get_block_material_item(block_id: int, mat_id: String) -> ItemData:
	for item in _block_material_items:
		if item.block_id == block_id and item.build_material_id == mat_id:
			return item
	return null

func get_material_by_id(mat_id: String) -> BuildMaterial:
	for mat in build_materials:
		if mat.material_id == mat_id:
			return mat
	return null

func get_material_at(index: int) -> BuildMaterial:
	if index >= 0 and index < build_materials.size():
		return build_materials[index]
	return null

func _register_default_blocks() -> void:
	var cube := BlockData.new()
	cube.block_id = BLOCK_CUBE_ID
	cube.block_name = "cube"
	cube.block_description = "BLOCK_CUBE_DESC"
	cube.mesh = BlockMeshGenerator.generate_cube()
	cube.collision_shape = BlockMeshGenerator.generate_cube_collision()
	cube.can_rotate = false
	cube.rotation_steps = 4
	register_block(cube)

	var slope := BlockData.new()
	slope.block_id = BLOCK_SLOPE_ID
	slope.block_name = "slope"
	slope.block_description = "BLOCK_SLOPE_DESC"
	slope.mesh = BlockMeshGenerator.generate_slope()
	slope.collision_shape = BlockMeshGenerator.generate_slope_collision()
	slope.can_rotate = true
	slope.rotation_steps = 4
	slope.icon_yaw = 135.0
	register_block(slope)

	var corner := BlockData.new()
	corner.block_id = BLOCK_CORNER_ID
	corner.block_name = "corner"
	corner.block_description = "BLOCK_CORNER_DESC"
	corner.mesh = BlockMeshGenerator.generate_corner()
	corner.collision_shape = BlockMeshGenerator.generate_corner_collision()
	corner.can_rotate = true
	corner.rotation_steps = 4
	corner.icon_yaw = 225.0
	register_block(corner)

	var inv_corner := BlockData.new()
	inv_corner.block_id = BLOCK_INV_CORNER_ID
	inv_corner.block_name = "inv_corner"
	inv_corner.block_description = "BLOCK_INV_CORNER_DESC"
	inv_corner.mesh = BlockMeshGenerator.generate_inv_corner()
	inv_corner.collision_shape = BlockMeshGenerator.generate_inv_corner_collision()
	inv_corner.can_rotate = true
	inv_corner.rotation_steps = 4
	inv_corner.icon_yaw = 315.0
	register_block(inv_corner)

	var pane := BlockData.new()
	pane.block_id = BLOCK_PANE_ID
	pane.block_name = "pane"
	pane.block_description = "BLOCK_PANE_DESC"
	pane.mesh = BlockMeshGenerator.generate_pane()
	pane.collision_shape = BlockMeshGenerator.generate_pane_collision()
	pane.can_rotate = true
	pane.rotation_steps = 4
	pane.icon_yaw = 160.0
	# Los frontones de madera deben continuar exactamente el plano de los muros. El cristal
	# conserva el retranqueo de las ventanas para evitar caras coplanares contra un cubo.
	var wood_pane := pane.duplicate() as BlockData
	wood_pane.mesh = BlockMeshGenerator.generate_pane(1.0, 0.0)
	wood_pane.collision_shape = BlockMeshGenerator.generate_pane_collision(1.0, 0.1, 0.0)
	for flush: String in BlockMeshGenerator.FLUSH_PANE_MATERIALS:
		pane.material_variants[flush] = wood_pane
	register_block(pane)

	var pane_slope := BlockData.new()
	pane_slope.block_id = BLOCK_PANE_SLOPE_ID
	pane_slope.block_name = "pane_slope"
	pane_slope.block_description = "BLOCK_PANE_SLOPE_DESC"
	pane_slope.mesh = BlockMeshGenerator.generate_pane_slope()
	pane_slope.collision_shape = BlockMeshGenerator.generate_pane_slope_collision()
	pane_slope.can_rotate = true
	pane_slope.rotation_steps = 4
	pane_slope.icon_yaw = 135.0
	register_block(pane_slope)

	var thatch_slope := BlockData.new()
	thatch_slope.block_id = BLOCK_THATCH_SLOPE_ID
	thatch_slope.block_name = "thatch_slope"
	thatch_slope.block_description = "BLOCK_THATCH_SLOPE_DESC"
	thatch_slope.mesh = ThatchRoofMesh.generate_mesh()
	thatch_slope.collision_shape = ThatchRoofMesh.generate_collision()
	thatch_slope.can_rotate = true
	thatch_slope.rotation_steps = 4
	thatch_slope.icon_yaw = 135.0
	register_block(thatch_slope)

	var thatch_ridge := BlockData.new()
	thatch_ridge.block_id = BLOCK_THATCH_RIDGE_ID
	thatch_ridge.block_name = "thatch_ridge"
	thatch_ridge.block_description = "BLOCK_THATCH_RIDGE_DESC"
	thatch_ridge.mesh = ThatchRoofMesh.generate_mesh(true)
	thatch_ridge.collision_shape = ThatchRoofMesh.generate_collision(true)
	thatch_ridge.can_rotate = true
	thatch_ridge.rotation_steps = 4
	register_block(thatch_ridge)

	for spec: Array in [[BLOCK_THATCH_HIP_ID, "thatch_hip", 45.0], [BLOCK_THATCH_RIDGE_END_ID, "thatch_ridge_end", 135.0],
			[BLOCK_THATCH_APEX_ID, "thatch_apex", 135.0], [BLOCK_THATCH_VALLEY_ID, "thatch_valley", 225.0],
			[BLOCK_THATCH_VALLEYS_ID, "thatch_valleys", 135.0], [BLOCK_THATCH_CROSS_ID, "thatch_cross", 135.0],
			[BLOCK_THATCH_HIP_VALLEY_ID, "thatch_hip_valley", 45.0]]:
		var hip := BlockData.new()
		hip.block_id = spec[0]
		hip.block_name = spec[1]
		hip.block_description = "BLOCK_%s_DESC" % String(spec[1]).to_upper()
		hip.mesh = ThatchRoofMesh.generate_piece_mesh(spec[0])
		hip.collision_shape = ThatchRoofMesh.generate_piece_collision(spec[0])
		hip.can_rotate = true
		hip.rotation_steps = 4
		hip.icon_yaw = spec[2]
		register_block(hip)

	var pane_triangle := BlockData.new()
	pane_triangle.block_id = BLOCK_PANE_TRIANGLE_ID
	pane_triangle.block_name = "pane_triangle"
	pane_triangle.block_description = "BLOCK_PANE_TRIANGLE_DESC"
	pane_triangle.mesh = BlockMeshGenerator.generate_pane_triangle()
	pane_triangle.collision_shape = BlockMeshGenerator.generate_pane_triangle_collision()
	pane_triangle.can_rotate = true
	pane_triangle.rotation_steps = 4
	pane_triangle.icon_yaw = 160.0
	register_block(pane_triangle)
	_register_carpentry_blocks()
	# Geometría naval por instancia; no se ofrece como bloque suelto en los materiales.
	for id in [BLOCK_NAVAL_CURVE_ID, BLOCK_NAVAL_FULL_ID]:
		var naval := BlockData.new()
		naval.block_id = id
		naval.block_name = "naval"
		naval.block_description = "NAVAL_DESCRIPTION"
		naval.mesh = cube.mesh
		naval.collision_shape = cube.collision_shape
		naval.material_override = NavalHullMesh.WOOD
		register_block(naval)

## Poste, listón de fachada, riostra y losa.
func _register_carpentry_blocks() -> void:
	var specs := [
		[BLOCK_POST_ID, "post", BlockMeshGenerator.POST_BOX, 135.0],
		[BLOCK_BEAM_ID, "beam", BlockMeshGenerator.BEAM_BOX, 160.0],
		[BLOCK_BRACE_ID, "brace", [] as Array[Vector3], 160.0],
		[BLOCK_BEAM_L_ID, "beam_l", [] as Array[Vector3], 160.0],
		[BLOCK_SLAB_ID, "slab", BlockMeshGenerator.SLAB_BOX, 135.0],
	]
	for spec: Array in specs:
		var block := BlockData.new()
		block.block_id = spec[0]
		block.block_name = spec[1]
		block.block_description = "BLOCK_%s_DESC" % String(spec[1]).to_upper()
		var box: Array = spec[2]
		if spec[0] == BLOCK_BEAM_L_ID:
			block.mesh = BlockMeshGenerator.generate_beam_l_mesh()
			block.collision_shape = BlockMeshGenerator.generate_beam_l_collision()
		elif box.is_empty():
			block.mesh = BlockMeshGenerator.generate_brace_mesh()
			block.collision_shape = BlockMeshGenerator.generate_brace_collision()
		else:
			block.mesh = BlockMeshGenerator.generate_box_mesh(box)
			block.collision_shape = BlockMeshGenerator.generate_box_collision(box)
		block.can_rotate = true
		block.rotation_steps = 4
		block.icon_yaw = spec[3]
		register_block(block)


func _create_block_item(block: BlockData) -> ItemData:
	var item := ItemData.new()
	item.id = StringName("block_%s" % block.block_name)
	item.display_name = "ITEM_" + String(item.id).to_upper()
	item.description = block.block_description
	item.icon = block.preview_icon
	item.category = ItemData.Category.BLOCK
	item.block_id = block.block_id
	item.stackable = false
	item.max_stack = 1
	return item

func get_block_item(block_id: int) -> ItemData:
	return _block_items.get(block_id, null)

func register_block(block: BlockData) -> void:
	_blocks[block.block_id] = block
	_block_items[block.block_id] = _create_block_item(block)

func get_block(id: int) -> BlockData:
	return _blocks.get(id, null)

func get_all_blocks() -> Array[BlockData]:
	var result: Array[BlockData] = []
	for block in _blocks.values():
		result.append(block)
	return result

func get_all_ids() -> Array[int]:
	var ids: Array[int] = []
	for id in _blocks.keys():
		ids.append(id)
	ids.sort()
	return ids
