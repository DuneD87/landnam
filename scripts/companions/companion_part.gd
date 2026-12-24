class_name CompanionPart
extends RefCounted

## Una pieza de lo que hace el compañero (Companion). No es un nodo: la crea Companion, que es quien la
## llama, y a través de él llega a las demás.

## Un paso ([hacia dónde, a qué velocidad]) sin moverse.
const STILL: Array = [Vector3.ZERO, 0.0]

var _c: Companion
var _terrain: Node3D:
	get: return _c._terrain
var _player: Node3D:
	get: return _c._player


func _init(companion: Companion) -> void:
	_c = companion
