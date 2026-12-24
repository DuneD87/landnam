class_name CalmStance
extends RefCounted

## La postura del jugador sin peligro cerca: de pie, con el peso en una pierna, y cada cosa llevada
## con soltura (la espada baja, la lanza plantada, el espadón al hombro). Con un enemigo encima, el
## blanco fijado o recién peleado vuelve a la de siempre, agazapada, y a las guardias de
## CombatStance, que con calma no ponen nada.
##
## El cuerpo ("stand") sustituye al "idle" del árbol y los brazos son capas filtradas encima de andar
## y debajo de correr, donde los pone RunCarry. Andando siguen las que descansan en el cuerpo (el
## hombro, el escudo, el arco); las demás bracean con el paso. Los clips los hace
## tools/player/build_calm_anims.gd: duran todos lo mismo y van con sync, así que respiran a la vez.

const LIBRARY := "res://models/player/calm_anims.tres"
const RIGHT := HumanRig.RIGHT_SHOULDER
const LEFT := HumanRig.LEFT_SHOULDER
const LAYERS := {&"onehand": RIGHT, &"spear": RIGHT, &"shoulder": RIGHT, &"shield": LEFT, &"bow": LEFT}
const LEFT_TORCH := &"calm_left_torch"
const WALKING_LAYERS := [&"shoulder", &"shield", &"bow"]
## A la guardia se pasa deprisa, y a la calma, despacio (1/s).
const ALERT_RATE := 5.0
const CALM_RATE := 1.4
const LAYER_RATE := 5.0
## Lo que tarda en calmarse tras golpear, apuntar o encajar algo (s), y a qué distancia lo pone en
## guardia una criatura que va a por él (m).
const COOL_DOWN := 6.0
const THREAT_RANGE := 25.0
const THREAT_EVERY := 0.25

## En calma. Lo decide update.
var on := true
## Parado o andando con el arma de dos manos al hombro en una sola: la izquierda no va al mango.
var one_handed := false

var _calm := 1.0
var _weights := {}
var _cool := 0.0
var _threat := false
var _threat_left := 0.0


static func build(tree: AnimationNodeBlendTree, skeleton: Skeleton3D, animator: AnimationPlayer) -> void:
	if not animator.has_animation_library(&"calm"):
		animator.add_animation_library(&"calm", load(LIBRARY))
	insert(tree, &"bWalk", 0, &"calm_body", &"calm/stand", "", skeleton)
	for kind: StringName in LAYERS:
		insert(tree, &"bRun", 0, StringName("calm_" + String(kind)), StringName("calm/" + String(kind)), LAYERS[kind], skeleton)
	# La antorcha ya va filtrada a su brazo (bIdleTorch, y bLeftTorch en la izquierda).
	insert(tree, &"bIdleTorch", 1, &"calm_torch", &"calm/torch", "", skeleton)


## Mete en la entrada [port] de [above] una mezcla de lo que entraba con el clip [clip], filtrada a la
## rama de [root_bone] si se da.
static func insert(tree: AnimationNodeBlendTree, above: StringName, port: int, blend_name: StringName,
		clip: StringName, root_bone: String, skeleton: Skeleton3D) -> void:
	var below := AnimGraph.input_of(tree, above, port)
	tree.disconnect_node(above, port)
	var anim := AnimationNodeAnimation.new()
	anim.animation = clip
	var blend := AnimationNodeBlend2.new()
	blend.sync = true
	if root_bone != "":
		AnimGraph.filter_branch(blend, skeleton, root_bone)
	tree.add_node(StringName(String(blend_name) + "_clip"), anim)
	tree.add_node(blend_name, blend)
	tree.connect_node(blend_name, 0, below)
	tree.connect_node(blend_name, 1, StringName(String(blend_name) + "_clip"))
	tree.connect_node(above, port, blend_name)


func update(combat: PlayerCombat, delta: float) -> void:
	if not combat.channels.ready:
		return
	var player := combat.player
	_watch(combat, delta)
	# En primera persona las manos se ven con la postura de siempre.
	on = not _threat and _cool <= 0.0 and not player.camera_controller.first_person and not combat.cripple.active() \
		and not player.locomotion.crouching
	_calm = move_toward(_calm, 1.0 if on else 0.0, delta * (CALM_RATE if on else ALERT_RATE))
	var tree := player.animation_controller.animation_tree
	for blend: StringName in [&"calm_body", &"calm_torch", LEFT_TORCH]:
		tree.set("parameters/%s/blend_amount" % blend, smoothstep(0.0, 1.0, _calm))
	var up := -player.gravity_direction.normalized()
	var still := (player.velocity - up * player.velocity.dot(up)).length() < 0.4
	var kinds := held(combat)
	for kind: StringName in LAYERS:
		var wanted := on and kind in kinds and (still or kind in WALKING_LAYERS)
		_weights[kind] = move_toward(_weights.get(kind, 0.0), 1.0 if wanted else 0.0,
			delta * (LAYER_RATE if wanted or not on else ALERT_RATE))
		tree.set("parameters/calm_%s/blend_amount" % kind, smoothstep(0.0, 1.0, _weights[kind]))
	one_handed = on and &"shoulder" in kinds and (still or player.movement.walking)


## Las capas que pide lo que lleva en las manos [combat].
static func held(combat: PlayerCombat) -> Array[StringName]:
	var kinds: Array[StringName] = []
	for kind in RunCarry.held(combat):
		match kind:
			&"twohand":
				kinds.append(&"shoulder")
			_:
				kinds.append(kind)
	return kinds


## Lleva la cuenta de lo que lo pone en guardia.
func _watch(combat: PlayerCombat, delta: float) -> void:
	_cool = maxf(_cool - delta, 0.0)
	# Talar, picar o pescar no es pelear, pero mientras tanto manda su animación.
	if combat.state != PlayerCombat.State.IDLE:
		_cool = maxf(_cool, 1.0 if combat.strikes.working else COOL_DOWN)
	elif combat.player.fishing != null and combat.player.fishing.is_active():
		_cool = maxf(_cool, 0.3)
	_threat_left -= delta
	if _threat_left <= 0.0:
		_threat_left = THREAT_EVERY
		_threat = combat.lock_target != null or _hunted(combat.player)


## Lo acaban de herir: a la guardia aunque no vea quién.
func alarm() -> void:
	_cool = COOL_DOWN


static func _hunted(player: PlayerController) -> bool:
	for node in player.get_tree().get_nodes_in_group(&"npc"):
		var npc := node as NPCController
		if npc == null or not npc.active or npc.is_dead or npc.ai_controller == null or npc.ai_controller.target != player:
			continue
		if npc.global_position.distance_squared_to(player.global_position) > THREAT_RANGE * THREAT_RANGE:
			continue
		var state := npc.ai_controller.get_node_or_null(NodePath(npc.ai_controller.get_current_state()))
		if state is CreatureCombatState or state is TerritorialState:
			return true
	return false
