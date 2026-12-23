class_name SavedTransform
extends RefCounted

## La transformación local de un nodo dentro de sus datos de partida: "basis" (los tres ejes, nueve
## números seguidos) y "origin" (tres). Es el formato de todo lo plantado en el planeta (PlacedStructure,
## House, Well, Fence, CropField): cambiarlo deja sin sitio lo de las partidas guardadas.

static func of(node: Node3D) -> Dictionary:
	var t := node.transform
	return {
		"basis": [t.basis.x.x, t.basis.x.y, t.basis.x.z, t.basis.y.x, t.basis.y.y, t.basis.y.z,
			t.basis.z.x, t.basis.z.y, t.basis.z.z],
		"origin": [t.origin.x, t.origin.y, t.origin.z],
	}


## Pone en [node] la transformación de [data]. Si falta o está incompleta, lo deja donde está.
static func restore(node: Node3D, data: Dictionary) -> void:
	var b: Array = data.get("basis", [])
	var o: Array = data.get("origin", [])
	if b.size() == 9 and o.size() == 3:
		node.transform = Transform3D(Basis(Vector3(b[0], b[1], b[2]), Vector3(b[3], b[4], b[5]),
			Vector3(b[6], b[7], b[8])), Vector3(o[0], o[1], o[2]))
