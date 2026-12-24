class_name WornMaterials
extends RefCounted

## Los materiales con iluminación planetaria que el jugador lleva encima (cuerpo, armaduras, herramienta en
## mano), dados de alta en el planeta en el que está para que reciban su luz.

## Los materiales y el nodo Planet en el que están dados de alta (no el loader).
var _materials: Array[ShaderMaterial] = []
var _core: Node = null
var _player: PlayerController


func _init(player: PlayerController) -> void:
	_player = player


## Da de alta en el planeta los materiales de iluminación planetaria de un nodo que el jugador
## pasa a llevar encima (armadura, herramienta) para que reciban sus parámetros de iluminación.
func register(node: Node) -> void:
	for mat in _collect(node):
		if not _materials.has(mat):
			_materials.append(mat)
			if _core != null:
				_core.register_planet_material(mat)


## Contrario de register: se llama ANTES de sacar el nodo del esqueleto.
func unregister(node: Node) -> void:
	for mat in _collect(node):
		_materials.erase(mat)
		if _core != null:
			_core.unregister_planet_material(mat)


## ShaderMaterials del subárbol que usan la iluminación planetaria, mirando override de nodo,
## overrides de superficie y los materiales propios de la malla (donde viven los de los .tscn
## de equipo). El uniform planet_position identifica el include de iluminación;
## también se admite light_direction para materiales antiguos.
func _collect(node: Node) -> Array[ShaderMaterial]:
	var found: Array[ShaderMaterial] = []
	for mesh in _meshes(node):
		var candidates: Array[Material] = [mesh.material_override, mesh.material_overlay]
		for surface in mesh.get_surface_override_material_count():
			candidates.append(mesh.get_surface_override_material(surface))
			if mesh.mesh != null:
				candidates.append(mesh.mesh.surface_get_material(surface))
		for mat in candidates:
			var shader_mat := mat as ShaderMaterial
			if shader_mat == null or shader_mat.shader == null or found.has(shader_mat):
				continue
			for uniform in shader_mat.shader.get_shader_uniform_list():
				if uniform.name == "planet_position" or uniform.name == "light_direction":
					found.append(shader_mat)
					break
	return found


func _meshes(node: Node) -> Array[MeshInstance3D]:
	var meshes: Array[MeshInstance3D] = []
	if node is MeshInstance3D:
		meshes.append(node as MeshInstance3D)
	for child in node.get_children():
		meshes.append_array(_meshes(child))
	return meshes


## Traslada el registro de lo que lleva puesto al planeta actual. Los parámetros los actualiza cada
## planeta sobre su propia lista, así que al cambiar de planeta hay que rehacerlo o el equipo
## se quedaría iluminado con el centro y el sol del anterior. Mientras el planeta no haya
## terminado de cargar no hay a quién registrarse y se reintenta en el siguiente frame.
func rebind() -> void:
	var core: Node = _player.planet.planet if _player.planet != null and is_instance_valid(_player.planet) else null
	if core == _core:
		return
	if _core != null and is_instance_valid(_core):
		for mat in _materials:
			_core.unregister_planet_material(mat)
	_core = core
	if core != null:
		for mat in _materials:
			core.register_planet_material(mat)
