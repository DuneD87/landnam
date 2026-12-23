class_name Locomotion
extends Node

## Andar y correr en todas direcciones, y agacharse.
##
## El cuerpo mira hacia donde mira la cámara (PlayerController.rotate_toward_movement), así que andar
## y correr eligen el clip según hacia dónde va respecto a él: delante, atrás, izquierda y derecha,
## en un BlendSpace2D que mezcla las diagonales. Todas las direcciones llevan la cadencia de la de
## delante (línea de tiempo propia, con el pie izquierdo adelantado a la misma fase del ciclo) para
## que al mezclarse no se pisen los pies; por eso cada una avanza lo que da su zancada a esa
## cadencia, y Movement.gait_scale ajusta la velocidad a la dirección para que los pies no patinen.
##
## Agachado (acción "crouch", Ctrl, alterna agachado y de pie): quieto y andar, encima de la
## locomoción y debajo del salto y el agua,
## con la cápsula baja y la cámara más abajo. De andar agachado solo hay hacia delante (muestra
## gratuita de MoCap Online): agachado, el cuerpo mira hacia donde va. Saltar o esprintar lo
## levantan, si cabe de pie.
##
## Correr y esprintar (run_anims.tres, tools/player/build_run_anims.gd) comparten un reloj, run_scale:
## bSprint mezcla los dos cuerpos y RunCarry pone encima los brazos según lo que se lleve.
##
## La antorcha (bIdleTorch, bRunningTorch, bTorchFocus) solo pone el brazo derecho: lo demás sale de
## aquí, en todas direcciones y agachado. En la mano izquierda (con un arma o el martillo en la
## derecha) suenan esos mismos clips reflejados, solo en el brazo izquierdo y encima de lo que haga
## la derecha (add_left_torch): bLeftTorch la saca y bLeftTorchRun pasa al de correr, que va al paso
## de las piernas (update lo arrastra a su fase).

const LIBRARY := "res://models/player/locomotion_anims.tres"
## Librería del AnimationPlayer con los clips de la antorcha reflejados a la mano izquierda.
const LEFT_TORCH_LIBRARY := "torch_left"

## Por dirección (x a la derecha, y adelante): [clip, lo que avanza a ritmo 1 (m/s, el pie apoyado
## sobre el cuerpo del jugador, como RUN_CLIP_SPEED), pasos dobles que trae, cuándo lleva el pie
## izquierdo más adelantado hacia donde va (s)]. La primera, la de delante, marca la cadencia.
const WALK_CLIPS := [
	[Vector2(0, 1), &"combat/walk_relaxed", 0.50, 3, 1.267],
	[Vector2(0, -1), &"loco/walk_back", 1.06, 1, 0.200],
	[Vector2(-1, 0), &"loco/walk_left", 1.70, 1, 0.200],
	[Vector2(1, 0), &"loco/walk_right", 1.70, 1, 0.733],
]
const RUN_CLIPS := [
	[Vector2(0, 1), &"run/run", RunCarry.RUN_CLIP_SPEED, 1, 0.677],
	[Vector2(0, -1), &"loco/run_back", 2.91, 1, 0.167],
	[Vector2(-1, 0), &"loco/run_left", 4.13, 1, 0.200],
	[Vector2(1, 0), &"loco/run_right", 4.13, 1, 0.500],
]

## Andar a paso normal (Movement.is_brisk, Shift andando hacia delante): «Walking» de Mixamo, de la
## librería de los aldeanos, que avanza BRISK_CLIP_SPEED m/s a ritmo 1 (build/settlers/clip_speed.tscn),
## encima del andar (bBrisk); solo hacia delante: con más de BRISK_SIDE de lado o hacia atrás, el andar
## de siempre. BRISK_BLEND: fundido (1/s).
const BRISK_ANIM := &"village/walk_normal"
const BRISK_CLIP_SPEED := 1.7
const BRISK_SIDE := 0.3
const BRISK_BLEND := 6.0

## Andar agachado: lo que avanza a ritmo 1 y a qué ritmo va.
const CROUCH_CLIP_SPEED := 0.97
const CROUCH_RATE := 1.0
## Cápsula agachado (m, de los pies arriba) y cuánto baja la cámara.
const CROUCH_HEIGHT := 1.2
const CROUCH_CAMERA_DROP := 0.55
## Fundido al agacharse y levantarse, y entre quieto y andar agachado (1/s).
const CROUCH_BLEND := 6.0
const CROUCH_MOVE_BLEND := 8.0
## Holgura con que se prueba si cabe de pie: la cápsula de pie, así de alta sobre el suelo.
const STAND_CLEARANCE := 0.1

var player: PlayerController
var crouching := false
## Pulsado "crouch": se aplica en el siguiente pre_update. Con Ctrl pulsado el jugador no pasa por
## la física (PlayerController._physics_step), así que se lee por evento y se aplica al soltarlo.
var _toggle_requested := false

## Velocidad de cada dirección respecto a la de delante: [delante, atrás, lado], andando y corriendo.
var _walk_gait := Vector3.ONE
var _run_gait := Vector3.ONE
var _carry := RunCarry.new()
var _crouch := 0.0
var _crouch_move := 0.0
var _brisk := 0.0
var _stand_shape: CapsuleShape3D
var _stand_y := 0.0
var _crouch_shape: CapsuleShape3D
var _crouch_y := 0.0


## Cambia andar y correr del árbol del jugador por sus BlendSpace2D ("loco_walk", "loco_run"),
## mete el agachado ("crouch") debajo del salto y deja la antorcha en el brazo derecho. Antes de
## que el árbol se asigne (PlayerCombat).
static func build(tree_root: AnimationNodeBlendTree, animator: AnimationPlayer, skeleton: Skeleton3D) -> void:
	if not animator.has_animation_library(&"loco"):
		animator.add_animation_library(&"loco", load(LIBRARY))
	_replace(tree_root, &"WALK", &"walk_scale", &"loco_walk", _space(WALK_CLIPS, animator))
	_add_brisk(tree_root, animator)
	_build_run(tree_root, animator, skeleton)
	CalmStance.build(tree_root, skeleton, animator)
	CombatStance.build(tree_root, skeleton, animator)
	var idle := AnimationNodeAnimation.new()
	idle.animation = &"loco/crouch_idle"
	var walk := AnimationNodeAnimation.new()
	walk.animation = &"loco/crouch_walk"
	tree_root.add_node(&"crouch_idle", idle)
	tree_root.add_node(&"crouch_walk", walk)
	tree_root.add_node(&"crouch_walk_scale", AnimationNodeTimeScale.new())
	tree_root.connect_node(&"crouch_walk_scale", 0, &"crouch_walk")
	tree_root.add_node(&"crouch_move", AnimationNodeBlend2.new())
	tree_root.connect_node(&"crouch_move", 0, &"crouch_idle")
	tree_root.connect_node(&"crouch_move", 1, &"crouch_walk_scale")
	# Debajo del salto: lo que entraba en él pasa por el agachado.
	var below := AnimGraph.input_of(tree_root, &"bJumpStart", 0)
	tree_root.disconnect_node(&"bJumpStart", 0)
	tree_root.add_node(&"crouch", AnimationNodeBlend2.new())
	tree_root.connect_node(&"crouch", 0, below)
	tree_root.connect_node(&"crouch", 1, &"crouch_move")
	tree_root.connect_node(&"bJumpStart", 0, &"crouch")
	for node in [&"bIdleTorch", &"bTorchFocus"]:
		AnimGraph.filter_branch(tree_root.get_node(node), skeleton, HumanRig.RIGHT_SHOULDER)


## La carrera en todas direcciones, el esprint encima y los brazos de lo que se lleve (RunCarry),
## todo debajo de run_scale: un solo reloj, y nada pierde el paso aunque no pese (sync).
static func _build_run(tree_root: AnimationNodeBlendTree, animator: AnimationPlayer, skeleton: Skeleton3D) -> void:
	if not animator.has_animation_library(&"run"):
		animator.add_animation_library(&"run", load(RunCarry.LIBRARY))
	# Los nodos de la escena que esto sustituye: el esprint y la antorcha con sus propios ritmos.
	var above_run := &"bJumpStart"
	tree_root.disconnect_node(above_run, 0)
	tree_root.disconnect_node(&"bIdleTorch", 0)
	for node in [&"Animation", &"Sprint", &"sprint_scale", &"bSprint", &"Animation 4", &"run_torch_scale", &"bRunningTorch"]:
		tree_root.remove_node(node)
	tree_root.connect_node(&"bIdleTorch", 0, &"bSwimIdle")
	tree_root.add_node(&"loco_run", _space(RUN_CLIPS, animator))
	var sprint := AnimationNodeAnimation.new()
	sprint.animation = &"run/sprint"
	tree_root.add_node(&"Sprint", sprint)
	var blend := AnimationNodeBlend2.new()
	blend.sync = true
	tree_root.add_node(&"bSprint", blend)
	tree_root.connect_node(&"bSprint", 0, &"loco_run")
	tree_root.connect_node(&"bSprint", 1, &"Sprint")
	tree_root.connect_node(&"run_scale", 0, RunCarry.build(tree_root, skeleton, &"bSprint"))
	tree_root.connect_node(above_run, 0, &"bRun")


## Pone la antorcha de la izquierda encima de [below] y devuelve el nodo que la mezcla, para
## conectar lo de encima.
static func add_left_torch(tree_root: AnimationNodeBlendTree, animator: AnimationPlayer, skeleton: Skeleton3D,
		below: StringName) -> StringName:
	if not animator.has_animation_library(LEFT_TORCH_LIBRARY):
		var library := AnimationLibrary.new()
		library.add_animation(&"idle", mirror_arm(animator.get_animation(&"idle_torch"), skeleton))
		library.add_animation(&"calm", mirror_arm(animator.get_animation(&"calm/torch"), skeleton))
		library.add_animation(&"run", mirror_arm(animator.get_animation(&"run/torch_run"), skeleton))
		animator.add_animation_library(LEFT_TORCH_LIBRARY, library)
	var idle := AnimationNodeAnimation.new()
	idle.animation = StringName(LEFT_TORCH_LIBRARY + "/idle")
	var run := AnimationNodeAnimation.new()
	run.animation = StringName(LEFT_TORCH_LIBRARY + "/run")
	tree_root.add_node(&"left_torch_idle", idle)
	tree_root.add_node(&"left_torch_run", run)
	tree_root.add_node(&"left_torch_seek", AnimationNodeTimeSeek.new())
	tree_root.connect_node(&"left_torch_seek", 0, &"left_torch_run")
	tree_root.add_node(&"bLeftTorchRun", AnimationNodeBlend2.new())
	tree_root.connect_node(&"bLeftTorchRun", 0, &"left_torch_idle")
	tree_root.connect_node(&"bLeftTorchRun", 1, &"left_torch_seek")
	CalmStance.insert(tree_root, &"bLeftTorchRun", 0, CalmStance.LEFT_TORCH, StringName(LEFT_TORCH_LIBRARY + "/calm"), "", skeleton)
	var layer := AnimationNodeBlend2.new()
	AnimGraph.filter_branch(layer, skeleton, HumanRig.LEFT_SHOULDER)
	tree_root.add_node(&"bLeftTorch", layer)
	tree_root.connect_node(&"bLeftTorch", 0, below)
	tree_root.connect_node(&"bLeftTorch", 1, &"bLeftTorchRun")
	return &"bLeftTorch"


## [anim] con el brazo derecho pasado al izquierdo, reflejado por el plano medio (el X del
## esqueleto va de lado a lado): solo trae las pistas del brazo izquierdo, para una mezcla filtrada
## a él. El rig refleja el eje X de los huesos de ese lado, así que cada giro es el de su pareja con
## ese eje dado la vuelta, corregido por lo poco que los reposos de los dos lados no son simétricos
## (el suyo y el de su padre; en los dedos, unos grados): el reposo sigue siendo el reposo y la mano
## va al reflejo de donde iba la otra.
static func mirror_arm(anim: Animation, skeleton: Skeleton3D) -> Animation:
	var mirrored := Animation.new()
	mirrored.length = anim.length
	mirrored.loop_mode = anim.loop_mode
	var right_root := skeleton.find_bone(HumanRig.RIGHT_SHOULDER)
	for track in anim.get_track_count():
		var path := anim.track_get_path(track)
		var right := skeleton.find_bone(path.get_concatenated_subnames())
		var parent := right
		while parent >= 0 and parent != right_root:
			parent = skeleton.get_bone_parent(parent)
		if right < 0 or parent != right_root:
			continue
		var bone_name := skeleton.get_bone_name(right).replace("Right", "Left")
		var left := skeleton.find_bone(bone_name)
		var type := anim.track_get_type(track)
		if left < 0 or type not in [Animation.TYPE_ROTATION_3D, Animation.TYPE_POSITION_3D, Animation.TYPE_SCALE_3D]:
			continue
		var fix := _mirror_fix(skeleton, right, left)
		var parent_fix := _mirror_fix(skeleton, skeleton.get_bone_parent(right), skeleton.get_bone_parent(left)).inverse()
		var shift := skeleton.get_bone_rest(left).origin - parent_fix * (Basis.FLIP_X * skeleton.get_bone_rest(right).origin)
		var out := mirrored.add_track(type)
		mirrored.track_set_path(out, NodePath(String(path).get_slice(":", 0) + ":" + bone_name))
		mirrored.track_set_interpolation_type(out, anim.track_get_interpolation_type(track))
		mirrored.track_set_interpolation_loop_wrap(out, anim.track_get_interpolation_loop_wrap(track))
		for key in anim.track_get_key_count(track):
			var time := anim.track_get_key_time(track, key)
			var value: Variant = anim.track_get_key_value(track, key)
			match type:
				Animation.TYPE_ROTATION_3D:
					mirrored.rotation_track_insert_key(out, time, (parent_fix * _flip(value) * fix).normalized())
				Animation.TYPE_POSITION_3D:
					mirrored.position_track_insert_key(out, time, parent_fix * (Basis.FLIP_X * value) + shift)
				Animation.TYPE_SCALE_3D:
					mirrored.scale_track_insert_key(out, time, value)
	return mirrored


## Lo que el reposo de [left] (en el esqueleto) se aparta del reflejo del de su pareja [right].
static func _mirror_fix(skeleton: Skeleton3D, right: int, left: int) -> Quaternion:
	var right_rest := skeleton.get_bone_global_rest(right).basis.get_rotation_quaternion()
	var left_rest := skeleton.get_bone_global_rest(left).basis.get_rotation_quaternion()
	return _flip(right_rest).inverse() * left_rest


## El giro [q] visto en el espejo del eje X: el mismo con ese eje dado la vuelta (FLIP_X·q·FLIP_X).
static func _flip(q: Quaternion) -> Quaternion:
	return Quaternion(q.x, -q.y, -q.z, q.w)


static func _space(clips: Array, animator: AnimationPlayer) -> AnimationNodeBlendSpace2D:
	var space := AnimationNodeBlendSpace2D.new()
	# Todas avanzan a la vez, aunque no pesen: así siguen a la misma fase.
	space.sync = true
	var front: Array = clips[0]
	var cycle: float = animator.get_animation(front[1]).length / float(front[3])
	var phase: float = float(front[4]) / cycle
	for clip in clips:
		var anim := AnimationNodeAnimation.new()
		anim.animation = clip[1]
		if clip != front:
			var length := animator.get_animation(clip[1]).length
			anim.use_custom_timeline = true
			anim.timeline_length = cycle * float(clip[3])
			anim.stretch_time_scale = true
			anim.loop_mode = Animation.LOOP_LINEAR
			anim.start_offset = fposmod(float(clip[4]) - phase * length / float(clip[3]), length)
		space.add_blend_point(anim, clip[0])
	return space


## Mete bBrisk (andar, paso normal) entre walk_scale y lo que lo usaba.
static func _add_brisk(tree_root: AnimationNodeBlendTree, animator: AnimationPlayer) -> void:
	if not animator.has_animation_library(&"village"):
		animator.add_animation_library(&"village", load(Villager.ANIMS))
	var users: Array = []
	var connections: Array = tree_root.get("node_connections")
	for i in range(0, connections.size(), 3):
		if connections[i + 2] == &"walk_scale":
			users.append([connections[i], int(connections[i + 1])])
	var anim := AnimationNodeAnimation.new()
	anim.animation = BRISK_ANIM
	tree_root.add_node(&"brisk_walk", anim)
	tree_root.add_node(&"brisk_scale", AnimationNodeTimeScale.new())
	tree_root.connect_node(&"brisk_scale", 0, &"brisk_walk")
	tree_root.add_node(&"bBrisk", AnimationNodeBlend2.new())
	for user in users:
		tree_root.disconnect_node(user[0], user[1])
		tree_root.connect_node(user[0], user[1], &"bBrisk")
	tree_root.connect_node(&"bBrisk", 0, &"walk_scale")
	tree_root.connect_node(&"bBrisk", 1, &"brisk_scale")


static func _replace(tree_root: AnimationNodeBlendTree, old: StringName, into: StringName, node_name: StringName,
		node: AnimationNode) -> void:
	tree_root.remove_node(old)
	tree_root.add_node(node_name, node)
	tree_root.connect_node(into, 0, node_name)


func setup(owner_player: PlayerController) -> void:
	player = owner_player
	var animator := player.animation_controller.animator
	_walk_gait = _gaits(WALK_CLIPS, animator)
	_run_gait = _gaits(RUN_CLIPS, animator)
	_stand_shape = player.collision_shape.shape as CapsuleShape3D
	_stand_y = player.collision_shape.position.y
	_crouch_shape = _stand_shape.duplicate() as CapsuleShape3D
	_crouch_shape.height = CROUCH_HEIGHT
	# Los pies, donde estaban.
	_crouch_y = _stand_y - (_stand_shape.height - CROUCH_HEIGHT) * 0.5


## Lo que avanza cada dirección respecto a la de delante, a la cadencia de esta.
static func _gaits(clips: Array, animator: AnimationPlayer) -> Vector3:
	var front: Array = clips[0]
	var cycle: float = animator.get_animation(front[1]).length / float(front[3])
	var stride := {}
	for clip in clips:
		var length := animator.get_animation(clip[1]).length
		# A la cadencia de delante, el clip va a length / (cycle * pasos) de su ritmo.
		stride[clip[0]] = float(clip[2]) * length / (cycle * float(clip[3]))
	var front_speed: float = stride[Vector2(0, 1)]
	return Vector3(1.0, stride[Vector2(0, -1)] / front_speed,
		(stride[Vector2(-1, 0)] + stride[Vector2(1, 0)]) * 0.5 / front_speed)


## Antes de leer el movimiento: agacharse o levantarse, y la velocidad según la dirección.
func pre_update() -> void:
	var movement := player.movement
	var combat := player.combat
	# En el aire, en el agua, trepando, lisiado o muerto, de pie aunque no quepa.
	var can_crouch := not movement.is_jumping and not movement.is_falling and not movement.is_swimming \
		and not player.climb.is_active() and not combat.cripple.active() and not combat.is_dead()
	# Golpear, esquivar o tambalearse lo levantan; apuntar y la guardia, no.
	var acting := combat.state in [PlayerCombat.State.ATTACK, PlayerCombat.State.DODGE, PlayerCombat.State.STAGGER]
	var toggle := _toggle_requested
	_toggle_requested = false
	if not can_crouch or acting:
		_set_crouching(false, not can_crouch)
	elif toggle:
		_set_crouching(not crouching)
	# Con un menú o la consola abiertos (PlayerController._hands_off_step) las teclas no son suyas.
	elif crouching and not movement.use_ai_input \
			and (Input.is_action_just_pressed("jump") or Input.is_action_just_pressed("Sprint")):
		_set_crouching(false)
	# Agachado no se salta ni se esprinta: saltar o esprintar solo lo levantan.
	if crouching or (Input.is_action_just_pressed("jump") and _crouch > 0.0):
		movement.jump_blocked = true
	if crouching:
		movement.sprint_blocked = true
	var dir := _local_dir()
	movement.brisk_allowed = not crouching and not combat.cripple.active() \
		and dir.y > 0.0 and absf(dir.x) <= BRISK_SIDE * dir.length()
	movement.gait_scale = _gait_scale()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("crouch") and player != null and player.input_enabled \
			and player.is_mouse_captured() and not player.is_transfixed():
		_toggle_requested = true


func _gait_scale() -> float:
	var movement := player.movement
	if crouching:
		return CROUCH_CLIP_SPEED * CROUCH_RATE / maxf(movement.walk_speed if movement.walking else movement.speed, 0.01)
	if player.combat.cripple.active():
		return 1.0
	if movement.walking and movement.is_brisk:
		return 1.0
	var dir := _local_dir()
	var gait := _walk_gait if movement.walking else _run_gait
	var weight := absf(dir.x) + absf(dir.y)
	if weight < 1e-3:
		return 1.0
	# Como el BlendSpace2D en el borde del rombo: cada eje pesa lo que su parte de la dirección.
	return (absf(dir.y) * (gait.x if dir.y >= 0.0 else gait.y) + absf(dir.x) * gait.z) / weight


## Hacia dónde va respecto al cuerpo: x a su derecha, y adelante.
func _local_dir() -> Vector2:
	var dir := player.movement.direction
	var basis := player.global_basis
	return Vector2(-dir.dot(basis.x), dir.dot(basis.z))


## Después del combate: el árbol y la cámara.
func update(delta: float) -> void:
	var tree := player.animation_controller.animation_tree
	if tree == null:
		return
	var dir := _local_dir()
	var weight := absf(dir.x) + absf(dir.y)
	if weight > 1e-3:
		tree.set(&"parameters/loco_walk/blend_position", dir / weight)
		tree.set(&"parameters/loco_run/blend_position", dir / weight)
	var movement := player.movement
	_update_run(tree, delta)
	_brisk = move_toward(_brisk, 1.0 if movement.walking and movement.is_brisk else 0.0, delta * BRISK_BLEND)
	tree.set(&"parameters/bBrisk/blend_amount", _brisk)
	tree.set(&"parameters/brisk_scale/scale", movement.brisk_speed / BRISK_CLIP_SPEED * movement.path_scale)
	_crouch = move_toward(_crouch, 1.0 if crouching else 0.0, delta * CROUCH_BLEND)
	var up := -player.gravity_direction.normalized()
	var flat_v := player.velocity - up * player.velocity.dot(up)
	var crouch_speed := CROUCH_CLIP_SPEED * CROUCH_RATE
	var moving := clampf(flat_v.length() / crouch_speed, 0.0, 1.0)
	_crouch_move = move_toward(_crouch_move, 1.0 if moving > 0.2 else 0.0, delta * CROUCH_MOVE_BLEND)
	tree.set(&"parameters/crouch/blend_amount", smoothstep(0.0, 1.0, _crouch))
	tree.set(&"parameters/crouch_move/blend_amount", smoothstep(0.0, 1.0, _crouch_move))
	tree.set(&"parameters/crouch_walk_scale/scale", CROUCH_RATE * maxf(moving, 0.3))
	player.camera_controller.crouch_drop = CROUCH_CAMERA_DROP * smoothstep(0.0, 1.0, _crouch)


## El ritmo de la carrera, entre el de correr y el de esprintar según cuánto pesa cada uno, y los
## brazos. La antorcha de la izquierda, que va fuera de la carrera para seguir en alto al golpear,
## se arrastra a la fase de las piernas (medio ciclo después: es el clip de la derecha reflejado).
func _update_run(tree: AnimationTree, delta: float) -> void:
	var movement := player.movement
	var sprint := float(player.animation_controller.current_values["bSprint"])
	tree.set(&"parameters/run_scale/scale",
		RunCarry.rate(sprint, movement.speed, movement.sprint_speed) * movement.path_scale)
	_carry.update(player.combat, tree, sprint, delta)
	if float(player.animation_controller.current_values["bLeftTorchRun"]) > 0.001:
		var length := float(tree.get(&"parameters/Sprint/current_length"))
		if length > 0.0:
			tree.set(&"parameters/left_torch_seek/seek_request",
				fposmod(float(tree.get(&"parameters/Sprint/current_position")) + length * 0.5, length))


## Lo agacha o lo levanta desde fuera (al despellejar: Butchering). Levantarse, solo si cabe.
func set_crouching(value: bool) -> void:
	_set_crouching(value)


## [force] lo levanta aunque no quepa (al nadar, trepar, caer o morir).
func _set_crouching(value: bool, force: bool = false) -> void:
	if value == crouching:
		return
	if not value and not force and not _fits_standing():
		return
	crouching = value
	player.collision_shape.shape = _crouch_shape if value else _stand_shape
	player.collision_shape.position.y = _crouch_y if value else _stand_y


## Si la cápsula de pie cabe donde está, algo levantada para no tocar el suelo.
func _fits_standing() -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _stand_shape
	query.transform = player.global_transform * Transform3D(Basis.IDENTITY,
		Vector3(0.0, _stand_y + STAND_CLEARANCE, 0.0))
	query.collision_mask = player.collision_mask
	query.exclude = [player.get_rid()]
	return player.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


## Al reaparecer o cargar: de pie.
func reset() -> void:
	_set_crouching(false, true)
	_crouch = 0.0
	_crouch_move = 0.0
	if player.camera_controller != null:
		player.camera_controller.crouch_drop = 0.0
