@tool
extends Node3D

enum Kind { HOOK, BAIT, RAW_FISH, COOKED_FISH }
@export var kind: Kind = Kind.HOOK


## El secadero y la mercancía se montan antes de entrar al árbol. Comparten la
## sardina del inventario y los colores de sus aletas, vientre y ojos.
static var _scales := {}


static func fish(cooked: bool) -> MeshInstance3D:
	if not _scales.has(cooked):
		var scales := StandardMaterial3D.new()
		scales.vertex_color_use_as_albedo = true
		scales.cull_mode = BaseMaterial3D.CULL_DISABLED  # La cola y las aletas son paños de una sola cara.
		scales.albedo_color = Color("fe9143") if cooked else Color.WHITE
		scales.roughness = 0.79 if cooked else 0.41
		_scales[cooked] = scales
	var visual := MeshInstance3D.new()
	visual.mesh = SimpleFishMesh.mesh(SimpleFishMesh.Kind.SARDINE)
	visual.scale = Vector3.ONE * 0.8
	visual.material_override = _scales[cooked]
	return visual


func _ready() -> void:
	if kind in [Kind.RAW_FISH, Kind.COOKED_FISH]:
		add_child(fish(kind == Kind.COOKED_FISH))
		return
	var visual := MeshInstance3D.new()
	var material := StandardMaterial3D.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var points := PackedVector3Array()
	var radii := PackedVector2Array()
	if kind == Kind.HOOK:
		points.append(Vector3(0.04, 0.12, 0))
		radii.append(Vector2.ONE * 0.007)
		for i in 17:
			var angle := -PI * float(i) / 16.0
			points.append(Vector3(cos(angle) * 0.04, sin(angle) * 0.04, 0))
			radii.append(Vector2.ONE * lerpf(0.007, 0.002, float(i) / 16.0))
		material.albedo_color = Color(0.81, 0.76, 0.58)
	else:
		for i in 17:
			var t := float(i) / 16.0
			points.append(Vector3((t - 0.5) * 0.20, sin(t * TAU) * 0.025, 0))
			radii.append(Vector2.ONE * (0.006 + sin(t * PI) * 0.007))
		material.albedo_color = Color(0.65, 0.28, 0.25)
	ProcMesh.tube(st, points, radii, 6, Vector3.FORWARD)
	st.generate_normals()
	visual.mesh = st.commit()
	visual.material_override = material
	add_child(visual)
