class_name BuildPreviewPanel
extends BuildPanel

## Un BuildPanel con la pieza en 3D a la izquierda, que se gira arrastrando y se acerca con la rueda. Cada
## panel dice cuánto ocupa el modelo (_model_size), para encuadrarlo entero, y lo pone centrado en
## _holder: en _mesh o en lo que monte en _build_model.

var _preview_title: Label
var _view: SubViewportContainer
var _viewport: SubViewport
var _holder: Node3D
var _mesh: MeshInstance3D
var _camera: Camera3D
var _yaw := 0.6
var _pitch := 0.45
var _zoom := 1.0
## Lo más que se mira desde abajo (rad), lo más que se acerca y el aire alrededor del modelo.
var _pitch_min := -1.45
var _zoom_min := 0.5
var _margin := 1.25
## Si se puede girar y acercar; si no, la vista es fija.
var _orbits := true


func _ready() -> void:
	_build_view()
	super()
	_build_stage()
	visibility_changed.connect(func() -> void:
		if is_visible_in_tree():
			_render())


func apply_scale(scale_factor: float) -> void:
	super(scale_factor)
	_view.custom_minimum_size = Vector2(300, 280) * scale_factor


## Lo que ocupa el modelo (m), sin girar.
func _model_size() -> Vector3:
	return Vector3.ONE


## Monta en _holder lo que se enseña.
func _build_model() -> void:
	_mesh = MeshInstance3D.new()
	_holder.add_child(_mesh)


func _build_view() -> void:
	var visual := VBoxContainer.new()
	visual.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(visual)
	_preview_title = _label("BUILD_PREVIEW", &"SectionLabel")
	visual.add_child(_preview_title)
	_view = SubViewportContainer.new()
	_view.stretch = true
	_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	visual.add_child(_view)
	if not _orbits:
		return
	_view.gui_input.connect(_view_input)
	_view.resized.connect(func() -> void:
		if building_system:
			_update_camera())
	var orbit_hint := _label("NAVAL_ORBIT_HINT", &"HintLabel")
	orbit_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	visual.add_child(orbit_hint)


func _build_stage() -> void:
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.size = Vector2i(640, 640)
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_view.add_child(_viewport)
	var stage := Node3D.new()
	_viewport.add_child(stage)
	IconStudio.light(stage, IconStudio.BLOCK_EXPOSURE, IconStudio.BLOCK_FILL)
	_holder = Node3D.new()
	stage.add_child(_holder)
	_build_model()
	_camera = IconStudio.make_camera(4.0)
	stage.add_child(_camera)
	_camera.current = true


func _view_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_yaw -= event.relative.x * 0.008
		_pitch = clampf(_pitch + event.relative.y * 0.008, _pitch_min, 1.45)
		_update_camera()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom = maxf(_zoom_min, _zoom - 0.1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom = minf(2.0, _zoom + 0.1)
		_update_camera()


func _model_basis() -> Basis:
	return Basis(Vector3.RIGHT, _pitch) * Basis(Vector3.UP, _yaw)


## Gira el modelo y encuadra la cámara para que quepa entero.
func _update_camera() -> void:
	_holder.basis = _model_basis()
	var size := _model_size()
	var bounds: AABB = Transform3D(_holder.basis, Vector3.ZERO) * AABB(-size * 0.5, size)
	var aspect := maxf(0.1, _view.size.x / maxf(1.0, _view.size.y))
	_camera.size = maxf(bounds.size.y, bounds.size.x / aspect) * _margin * _zoom
	_camera.position.z = maxf(4.0, bounds.size.length() * 1.5)
	_camera.far = maxf(100.0, _camera.position.z * 3.0)
	_render()


func _render() -> void:
	if _viewport and DisplayServer.get_name() != "headless":
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


## La malla de [blocks] (GridBlueprint.blocks_dict), con el mallador de la partida y el material de cada uno.
static func _block_mesh(blocks: Dictionary, cell: float) -> ArrayMesh:
	var materials := {}
	for info: Dictionary in blocks.values():
		var id: String = info.get("material_id", "")
		if not materials.has(id):
			var material := BlockDatabase.get_material_by_id(id)
			materials[id] = material.surface_material if material != null else null
	return ChunkMeshBuilder.build_mesh(blocks, cell, Transform3D.IDENTITY, materials)
