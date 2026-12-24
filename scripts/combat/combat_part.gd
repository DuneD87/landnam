class_name CombatPart
extends RefCounted

## Una pieza del combate del jugador. No es un nodo: la crea PlayerCombat, que es quien la llama, y a
## través de él llega a las demás.

var _combat: PlayerCombat
var _player: PlayerController:
	get: return _combat.player


func _init(combat: PlayerCombat) -> void:
	_combat = combat
