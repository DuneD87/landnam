class_name PhysicsLayers
extends RefCounted

## Las capas de física del proyecto, como bits de collision_layer / collision_mask. Una capa nueva
## se añade aquí (y con su nombre en project.godot, layer_names/3d_physics) para no pisar otra.

## Capa 1: terreno, rocas, árboles, grids estáticas y barcos.
const WORLD := 1
## Capa 2: cuerpos dinámicos (grids que se mueven) y criaturas vivas. Muertas pasan a la 0.
const BODIES := 1 << 1
## Capa 9: hurtboxes. Nada choca con ella; la consultan los golpes y los proyectiles.
const HURTBOX := 1 << 8
## Capa 10: solo los barridos de criaturas ven una esquiva precisa. No recibe daño.
const PERFECT_DODGE := 1 << 9
## Capa 12: las partes de un muñeco de trapo, que chocan entre sí y con el suelo, no con el jugador.
const RAGDOLL := 1 << 11
## Capa 13: lo que se recoge del suelo. Nadie choca con ella; solo la consulta GroundPickup.
const PICKUP := 1 << 12
## Capa 14: lo que se trepa sin chocar con ello (las escalas de cuerda). Nadie choca con ella; la
## consultan los rayos del jugador para apuntarlo y quitarlo con el martillo.
const CLIMBABLE := 1 << 13
## Capa 17: el suelo bajo la banquisa, que solo pisa quien está sobre el hielo.
const SEA_ICE_FLOOR := 1 << 16
## Capa 18: los muebles de las casas (los bancos de la iglesia). Solo el jugador choca con ellos: los
## compañeros y sus caminos (GroundPath) pasan entre ellos para sentarse.
const FURNITURE := 1 << 17
## Capas 19 y 20: las cápsulas se frenan en ambos sentidos, incluso entre monstruos
## que ignoran BODIES para no atascarse entre ellos. Independientes de la esquiva.
const PLAYER_BODY := 1 << 18
const CREATURE_BODY := 1 << 19
