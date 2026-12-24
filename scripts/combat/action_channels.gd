class_name ActionChannels
extends CombatPart

## Los canales de acción del jugador: las animaciones que el combate y las tareas ponen encima de la
## locomoción (golpes, voltereta, arco, guardia, despellejar), con su tiempo y su ritmo.

## Fundido (s) de las animaciones de golpe al entrar, y al salir de vuelta a la guardia: al
## encadenar, el siguiente golpe se funde sobre el anterior.
const ATTACK_FADE_IN := 0.15
const ATTACK_FADE_OUT := 0.3
## Qué acciones usan la animación de Mixamo (true) y cuáles la procedural (false). Elegido a ojo
## en el juego: la voltereta y el arco (Pro Longbow Pack, con BowAnimRig) de Mixamo; el resto,
## las procedurales. Con el arco en false vuelve ArcheryPose.
const USE_MIXAMO := {
	&"roll": true,
	&"dodge_back": false,
	&"hit_react": false,
	&"death": false,
	&"bow": true,
	&"throw": false,
}
## Huesos que mueve el canal de tronco y brazos (y sus descendientes).
const UPPER_ROOT := HumanRig.SPINE
## Fundidos del canal de tronco y brazos (s): entrar y salir.
const UPPER_FADE_IN := 0.12
const UPPER_FADE_OUT := 0.25

var tree: AnimationTree
## El árbol tiene los canales montados.
var ready: bool = false
## Estado de los canales de acción: "full" (cuerpo entero), "attack_a"/"attack_b" (golpes),
## "run_a"/"run_b" (golpes en marcha, tronco y brazos) y "upper" (tronco y brazos). "loop": la
## animación es un ciclo y suena hasta que se pare; "weight": lo que pesa ahora "upper" (0-1).
var clips := {
	"full": _silent(), "attack_a": _silent(), "attack_b": _silent(), "run_a": _silent(), "run_b": _silent(),
	"upper": _silent(),
}


static func _silent() -> Dictionary:
	return {"anim": &"", "time": 0.0, "speed": 1.0, "length": 0.0, "active": false, "hold_end": false, "loop": false,
		"weight": 0.0}


## Monta los canales de acción sobre una copia del árbol de animación del jugador.
func setup() -> void:
	tree = _player.animation_controller.animation_tree
	if tree == null or not (tree.tree_root is AnimationNodeBlendTree):
		return
	var tree_root := (tree.tree_root as AnimationNodeBlendTree).duplicate(true) as AnimationNodeBlendTree
	_build(tree_root)
	tree.tree_root = tree_root
	# Las mezclas nuevas (la antorcha en la izquierda) las mueve el AnimationController.
	_player.animation_controller.cache_blend_paths()


## Canales de acción encima de todo el árbol (solo la escalada va encima de ellos): "upper",
## filtrado al tronco y los brazos (arco, lanzamiento: las piernas siguen con la locomoción);
## "attack_a" y "attack_b", los golpes cuerpo a cuerpo, que se turnan para que el siguiente se
## funda sobre el anterior al encadenar; "run_a" y "run_b", lo mismo para los golpes en marcha,
## filtrados al tronco y los brazos; la antorcha de la izquierda; y "full" (voltereta, paso
## atrás, tambaleo, muerte), encima de los otros. Cada uno: animación → TimeSeek → TimeScale →
## mezcla, para poder reproducirla, acelerarla o arrastrarla a un instante concreto. "full" mezcla
## con un OneShot; "upper" con un Blend2 cuyo peso lleva advance: un OneShot cuenta su propio
## tiempo desde que se dispara y se apaga al pasar la duración del clip aunque este vaya arrastrado
## (tensar y sostener el arco), y al cambiar de clip dentro de él se daría por acabado.
func _build(tree_root: AnimationNodeBlendTree) -> void:
	var animator: AnimationPlayer = _player.animation_controller.animator
	if animator == null or not ResourceLoader.exists(PlayerCombat.COMBAT_LIBRARY):
		return
	if not animator.has_animation_library(&"combat"):
		animator.add_animation_library(&"combat", load(PlayerCombat.COMBAT_LIBRARY))
	if not animator.has_animation_library(&"styles"):
		animator.add_animation_library(&"styles", load(PlayerCombat.STYLE_LIBRARY))
	# Andar y correr en todas direcciones y agachado, dentro de la locomoción de debajo.
	Locomotion.build(tree_root, animator, _combat.skeleton)
	var top := AnimGraph.input_of(tree_root, &"output", 0)
	if top == StringName():
		return
	tree_root.disconnect_node(&"output", 0)
	var below := Cripple.build(tree_root, top)
	for channel in ["upper", "attack_a", "attack_b", "run_a", "run_b", "full"]:
		if channel == "full":
			# La antorcha de la mano izquierda, encima de los golpes: se sigue sosteniendo en alto al
			# pegar con la derecha (PlayerTorch.hold_left la suelta en las tareas).
			below = Locomotion.add_left_torch(tree_root, animator, _combat.skeleton, below)
		var anim := AnimationNodeAnimation.new()
		anim.animation = &"combat/roll"
		var shot: AnimationNode
		if channel == "upper":
			shot = AnimationNodeBlend2.new()
		else:
			var oneshot := AnimationNodeOneShot.new()
			oneshot.fadein_time = 0.12 if channel == "full" else ATTACK_FADE_IN
			oneshot.fadeout_time = 0.25 if channel == "full" else ATTACK_FADE_OUT
			shot = oneshot
		if channel == "upper" or channel.begins_with("run"):
			AnimGraph.filter_branch(shot, _combat.skeleton, UPPER_ROOT)
		var clip := AnimGraph.add_clip(tree_root, "act_%s" % channel, anim)
		tree_root.add_node(StringName("act_%s" % channel), shot)
		tree_root.connect_node(StringName("act_%s" % channel), 0, below)
		tree_root.connect_node(StringName("act_%s" % channel), 1, clip)
		below = StringName("act_%s" % channel)
	# La escalada, encima de todo: en la pared no se golpea ni se apunta.
	below = ClimbController.build(tree_root, below)
	tree_root.connect_node(&"output", 0, below)
	ready = true


## Ruta de [anim_name]: primero "styles" (packs), después "combat" y, por último,
## la librería por defecto del rig (como los golpes originales).
func _path(anim_name: StringName) -> StringName:
	var combat := StringName("combat/" + String(anim_name))
	var style := StringName("styles/" + String(anim_name))
	var animator: AnimationPlayer = _player.animation_controller.animator
	if animator != null and animator.has_animation(style):
		return style
	return combat if animator == null or animator.has_animation(combat) else anim_name


## Reproduce [anim_name] (ver _path) en el canal, desde [from] y a [speed].
## [hold_end] la deja congelada en su último fotograma (muerte).
func play(channel: String, anim_name: StringName, speed: float, from: float = 0.0, hold_end: bool = false) -> void:
	if not ready:
		return
	_load(channel, anim_name, speed, from)
	clips[channel].active = true
	clips[channel].hold_end = hold_end
	if channel != "upper":
		tree.set("parameters/act_%s/request" % channel, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


## Cambia la animación de un canal que ya suena sin volver a dispararlo (disparar hace un fundido
## desde lo de debajo): para encadenar clips que empiezan donde acaba el anterior. Si el canal no
## suena, la reproduce como play.
func switch_to(channel: String, anim_name: StringName, speed: float, from: float = 0.0) -> void:
	if not ready:
		return
	if not clips[channel].active or (channel != "upper" and not bool(tree.get("parameters/act_%s/active" % channel))):
		play(channel, anim_name, speed, from)
		return
	_load(channel, anim_name, speed, from)
	clips[channel].hold_end = false


func _load(channel: String, anim_name: StringName, speed: float, from: float) -> void:
	var tree_root := tree.tree_root as AnimationNodeBlendTree
	(tree_root.get_node(StringName("act_%s_anim" % channel)) as AnimationNodeAnimation).animation = _path(anim_name)
	var ch: Dictionary = clips[channel]
	ch.anim = anim_name
	ch.length = clip_length(anim_name)
	ch.loop = _loops(anim_name)
	ch.time = from
	ch.speed = speed
	tree.set("parameters/act_%s_seek/seek_request" % channel, from)
	tree.set("parameters/act_%s_speed/scale" % channel, speed)


## Deja el canal quieto en [time] (tensar el arco, cargar la lanza): se arrastra, no se reproduce.
func scrub(channel: String, time: float) -> void:
	if not ready:
		return
	var ch: Dictionary = clips[channel]
	ch.time = clampf(time, 0.0, ch.length)
	ch.speed = 0.0
	tree.set("parameters/act_%s_speed/scale" % channel, 0.0)
	tree.set("parameters/act_%s_seek/seek_request" % channel, ch.time)


func set_speed(channel: String, speed: float) -> void:
	if not ready:
		return
	clips[channel].speed = speed
	tree.set("parameters/act_%s_speed/scale" % channel, speed)


func stop(channel: String) -> void:
	if not ready or not clips[channel].active:
		return
	clips[channel].active = false
	clips[channel].hold_end = false
	tree.set("parameters/act_%s_speed/scale" % channel, 1.0)
	if channel != "upper":
		tree.set("parameters/act_%s/request" % channel, AnimationNodeOneShot.ONE_SHOT_REQUEST_FADE_OUT)


## Giro de la cadera (grados, marco del modelo) en [anim_name] a [time], leído de la pista.
func hips_yaw(anim_name: StringName, time: float) -> float:
	var animator: AnimationPlayer = _player.animation_controller.animator
	var path := _path(anim_name)
	if animator == null or not animator.has_animation(path):
		return NAN
	var anim := animator.get_animation(path)
	var track := anim.find_track(NodePath("Armature/Skeleton3D:mixamorig_Hips"), Animation.TYPE_ROTATION_3D)
	if track < 0:
		return NAN
	var local := Basis(anim.rotation_track_interpolate(track, clampf(time, 0.0, anim.length)))
	var to_model := _player.player_model.global_basis.inverse() * _combat.skeleton.global_basis
	var z := (to_model * local).orthonormalized().z
	return rad_to_deg(atan2(z.x, z.z))


## Por dónde va lo que suena en el canal (s).
func time_of(channel: String) -> float:
	return clips[channel].time


## En el canal suena [anim_name].
func plays(channel: String, anim_name: StringName) -> bool:
	return clips[channel].active and clips[channel].anim == anim_name


## Lleva la cuenta del tiempo de cada canal (para sincronizar golpes, disparos e invulnerabilidad
## con la animación), congela al final los que lo piden y da la vuelta a los ciclos.
func advance(delta: float) -> void:
	if ready:
		# El canal de tronco y brazos entra y sale fundiéndose (Blend2, ver _build).
		var up: Dictionary = clips["upper"]
		up.weight = move_toward(up.weight, 1.0 if up.active else 0.0,
			delta / (UPPER_FADE_IN if up.active else UPPER_FADE_OUT))
		tree.set("parameters/act_upper/blend_amount", smoothstep(0.0, 1.0, up.weight))
	for channel in clips:
		var ch: Dictionary = clips[channel]
		if not ch.active:
			continue
		ch.time += delta * ch.speed
		if ch.loop and ch.speed > 0.0:
			ch.time = fmod(ch.time, maxf(ch.length, 0.001))
		elif ch.hold_end and ch.time >= ch.length - 0.03 and ch.speed > 0.0:
			scrub(channel, ch.length - 0.03)
		elif not ch.hold_end and ch.speed > 0.0 and ch.time >= ch.length:
			ch.active = false


## Una tarea con las manos (despellejar: Butchering): [anim_name] en el canal de tronco y brazos,
## sobre la locomoción (agachado), en bucle si el clip lo es.
func play_task(anim_name: StringName, speed: float = 1.0) -> void:
	play("upper", anim_name, speed)


## Quita la tarea [anim_name] si es lo que suena: no corta la guardia o el arco que la hayan
## interrumpido.
func stop_task(anim_name: StringName) -> void:
	if plays("upper", anim_name):
		stop("upper")


## Por dónde va la tarea [anim_name] en su clip (s), o -1 si no suena.
func task_time(anim_name: StringName) -> float:
	return time_of("upper") if plays("upper", anim_name) else -1.0


## Suena algo en el canal de tronco y brazos (una tarea, apuntar, lanzar): los brazos son suyos.
func upper_busy() -> bool:
	return clips["upper"].active


## La acción [action] se hace con la animación de Mixamo (ver USE_MIXAMO).
func uses_mixamo(action: StringName) -> bool:
	return ready and USE_MIXAMO.get(action, false)


## Lo que dura [anim_name] (s).
func clip_length(anim_name: StringName) -> float:
	var animator: AnimationPlayer = _player.animation_controller.animator
	var path := _path(anim_name)
	return animator.get_animation(path).length if animator.has_animation(path) else 1.0


func _loops(anim_name: StringName) -> bool:
	var animator: AnimationPlayer = _player.animation_controller.animator
	var path := _path(anim_name)
	return animator.has_animation(path) and animator.get_animation(path).loop_mode != Animation.LOOP_NONE
