class_name RunCarry
extends RefCounted

## Los brazos al correr y esprintar según lo que se lleva en las manos: el arma de una mano bracea
## al costado, la lanza va horizontal colgando del brazo, la de dos manos al hombro, el escudo
## recogido contra las costillas, el arco tumbado y la antorcha en alto y quieta.
##
## Cada una es una capa filtrada a su brazo encima de la carrera (loco_run y Sprint), y todas van
## debajo del mismo TimeScale (run_scale) y con sync: comparten el reloj de la zancada, así que el
## brazo va siempre al paso de las piernas y correr y esprintar se mezclan sin que se crucen los
## pies. Los clips los hace tools/player/build_run_anims.gd (todos duran lo mismo y empiezan con el
## pie izquierdo tocando el suelo).

const LIBRARY := "res://models/player/run_anims.tres"
## Lo que avanzan los clips a ritmo 1 (m/s): dos zancadas de cada forma de correr en lo que duran.
const RUN_CLIP_SPEED := 4.0
const SPRINT_CLIP_SPEED := 6.0 * 0.62 / 0.72
## Capa → brazos que pone. La de la antorcha la mueve el AnimationController, como las demás suyas.
const LAYERS := {
	&"onehand": [HumanRig.RIGHT_SHOULDER], &"spear": [HumanRig.RIGHT_SHOULDER],
	&"shield": [HumanRig.LEFT_SHOULDER], &"bow": [HumanRig.LEFT_SHOULDER],
	&"twohand": [HumanRig.RIGHT_SHOULDER, HumanRig.LEFT_SHOULDER], &"torch": [HumanRig.RIGHT_SHOULDER],
}
const TORCH_LAYER := &"bRunningTorch"
## Fundido al cambiar de arma corriendo (1/s).
const BLEND := 6.0

var _weights := {}


## Pone las capas encima de [below] y devuelve la última, para conectar lo de encima.
static func build(tree_root: AnimationNodeBlendTree, skeleton: Skeleton3D, below: StringName) -> StringName:
	for kind: StringName in LAYERS:
		var gait := gait_node(kind)
		var pair := AnimationNodeBlend2.new()
		pair.sync = true
		tree_root.add_node(gait, pair)
		for port in 2:
			var clip := AnimationNodeAnimation.new()
			clip.animation = StringName("run/%s_%s" % [kind, ["run", "sprint"][port]])
			var clip_name := StringName("carry_%s_%s" % [kind, ["run", "sprint"][port]])
			tree_root.add_node(clip_name, clip)
			tree_root.connect_node(gait, port, clip_name)
		var layer := AnimationNodeBlend2.new()
		layer.sync = true
		for shoulder: String in LAYERS[kind]:
			AnimGraph.filter_branch(layer, skeleton, shoulder)
		var layer_name := layer_node(kind)
		tree_root.add_node(layer_name, layer)
		tree_root.connect_node(layer_name, 0, below)
		tree_root.connect_node(layer_name, 1, gait)
		below = layer_name
	return below


static func layer_node(kind: StringName) -> StringName:
	return TORCH_LAYER if kind == &"torch" else StringName("carry_" + String(kind))


static func gait_node(kind: StringName) -> StringName:
	return StringName("carry_%s_gait" % kind)


## Las capas que pide lo que lleva en las manos [combat].
static func held(combat: PlayerCombat) -> Array[StringName]:
	var kinds: Array[StringName] = []
	var data := combat.weapon()
	if data != null:
		if data.weapon_type == ItemData.WeaponType.BOW:
			kinds.append(&"bow")
		elif combat.pose.grip_right and data.two_handed:
			kinds.append(&"twohand")
		elif data.weapon_type == ItemData.WeaponType.SPEAR:
			kinds.append(&"spear")
		elif combat.pose.grip_right or data.tool_type == ItemData.ToolType.HAMMER:
			kinds.append(&"onehand")
	if combat.pose.shield_on:
		kinds.append(&"shield")
	return kinds


## [sprint]: cuánto esprinta (0–1), lo mismo que pesa el clip de esprintar en el cuerpo.
func update(combat: PlayerCombat, tree: AnimationTree, sprint: float, delta: float) -> void:
	var wanted := held(combat)
	for kind: StringName in LAYERS:
		if kind != &"torch":
			_weights[kind] = move_toward(_weights.get(kind, 0.0), 1.0 if kind in wanted else 0.0, delta * BLEND)
			tree.set("parameters/%s/blend_amount" % layer_node(kind), smoothstep(0.0, 1.0, _weights[kind]))
		tree.set("parameters/%s/blend_amount" % gait_node(kind), sprint)


## El ritmo de la carrera a [run_speed] y [sprint_speed] m/s: los pies van al paso del suelo.
static func rate(sprint: float, run_speed: float, sprint_speed: float) -> float:
	return lerpf(run_speed / RUN_CLIP_SPEED, sprint_speed / SPRINT_CLIP_SPEED, sprint)
