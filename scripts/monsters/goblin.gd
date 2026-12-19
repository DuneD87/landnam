class_name Goblin
extends Wraith

## El trasgo de las cuevas (Goblin Nightmare de Meshy): flaco, encorvado y más bajo que un hombre. Sale en
## el primer nivel de las cuevas, por encima de donde viven los espectros, en grupos de 2 a 4
## (WraithDirector, la especie goblin). Es el espectro sin lo sobrenatural: trepa por paredes y techo y
## se deja caer encima igual, salta, come lo que mata y caza en grupo, pero no tiene la mirada, no le
## brillan los ojos y el fuego no lo aparta (fears_fire: hay que pelear). Más débil y más rápido.
##
## Clips (models/monsters/goblin/goblin.glb, tools/monsters/blender/export_cave_mixamo.py): idle, walk,
## run, claw, slash, combo, pounce, drop, feed, death, climb_up, climb_down, climb_left, climb_right y
## climb_idle. Voz: audio/monsters/goblin (tools/audio/build_goblin_sounds.py).

const GOBLIN_GROUP := &"goblin"
const GOBLIN_SCENE := "res://scenes/monsters/Goblin.tscn"
