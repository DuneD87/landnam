class_name FenceBuildPanel
extends BuildPreviewPanel

## Las cercas del menú de bloques (B → Cercas): la cerca de postes y varas, que se pone poste a poste,
## y el portillo, que cambia un tramo de varas por una hoja que se abre. Una vista de muestra, lo que
## cuesta cada poste y cada tramo y lo que se lleva. «Construir» la deja en el martillo
## (BuildingSystem.pick_fence; la pone PlayerFencing).
signal piece_picked()

const KINDS: Array[StringName] = [&"fence", &"fence_gate"]
## Lo que hay entre los postes de la muestra (m).
const SPAN := 2.4

var _kind := &"fence"
var _description: Label


func _init() -> void:
	_orbits = false
	_yaw = 0.45
	_pitch = 0.3


func title() -> String:
	return "FENCE_BUILD_TITLE"


func _build_controls() -> void:
	var names := KINDS.map(func(kind: StringName) -> String: return "FENCE_KIND_" + String(kind).to_upper())
	_add_tabs(HBoxContainer.new(), names, func(index: int) -> void:
		_kind = KINDS[index]
		_refresh())
	_description = _add_label("", &"StatLabel")
	_controls.add_child(HSeparator.new())
	_cost = _add_label("", &"ValueLabel")
	_add_footer("FENCE_BUILD_HINT", "FENCE_BUILD_USE")


## La muestra: tres postes, un tramo de varas y un portillo entreabierto.
func _build_model() -> void:
	var builder := ProcMesh.Builder.new()
	var feet := [Vector3(-SPAN, 0.0, 0.0), Vector3(0.0, 0.0, 0.0), Vector3(SPAN, 0.0, 0.0)]
	for i in feet.size():
		FenceMesh.post(builder, feet[i], Vector3.UP, i + 1)
	FenceMesh.rails(builder, feet[0], Vector3.UP, feet[1], Vector3.UP)
	_mesh = MeshInstance3D.new()
	_mesh.mesh = FenceMesh.commit(builder)
	_mesh.position = Vector3(0.0, -FenceMesh.POST_HEIGHT * 0.5, 0.0)
	_holder.add_child(_mesh)
	var leaf := ProcMesh.Builder.new()
	FenceMesh.gate_leaf(leaf, FenceMesh.gate_length(feet[1], feet[2]))
	var gate := MeshInstance3D.new()
	gate.mesh = FenceMesh.commit(leaf)
	gate.position = _mesh.position + Vector3(FenceMesh.POST_RADIUS.x, 0.0, 0.0)
	gate.rotation.y = deg_to_rad(35.0)
	_holder.add_child(gate)


## La muestra no cambia: la cámara se queda como se pone aquí.
func _build_stage() -> void:
	super()
	_holder.basis = _model_basis()
	_camera.size = SPAN * 2.6
	_camera.position.z = 10.0
	_camera.far = 40.0


func _load_current() -> void:
	if building_system.is_fence_mode():
		_kind = building_system.fence_kind


func _refresh() -> void:
	_press_tab(KINDS.find(_kind))
	if _kind == &"fence_gate":
		_description.text = "FENCE_GATE_DESCRIPTION"
		_show_cost(FenceMesh.GATE_COST, tr("FENCE_COST_GATE"))
	else:
		_description.text = "FENCE_DESCRIPTION"
		_show_cost(FenceMesh.add_cost(FenceMesh.POST_COST, FenceMesh.RAIL_COST), tr("FENCE_COST_SPAN"))
	_render()


func _pick() -> void:
	building_system.pick_fence(_kind)
	piece_picked.emit()
