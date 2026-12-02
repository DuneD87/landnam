class_name ObsidianTerror
extends NPCController

## El Terror Alado de Obsidiana (Obsidian Winged Terror), primer jefe: guarda las bajadas al nivel 2 de
## las cuevas. Lo saca CaveGuardian en la sala del guardián de la primera bajada a la que llega el
## jugador, delante del sello de obsidiana, y sale una sola vez por partida: cuando muere, los sellos
## se rompen y el paso queda abierto para siempre (CaveGuardian.defeated).
##
## Es una fiera más (CombatState con su perfil), con:
##   - zarpazo derecho (claw_right) a corta distancia;
##   - salto y golpe doble (jump_slam): salta hacia su presa y cae con los dos puños; no se para con
##     la guardia, y al tocar el suelo suelta una onda (SLAM_RADIUS m) que derriba y hace temblar la
##     cámara de quien esté cerca;
##   - no se tambalea con cualquier golpe (mucha guardia); cuando lo hace, o le paran un golpe, hace
##     el clip "hurt" (retrocede, se apoya y vuelve);
##   - territorial: no persigue más allá de su sala (leash del perfil).
##
## Clips (models/monsters/obsidian_terror/obsidian_terror.glb, exportado con
## tools/monsters/blender/export_obsidian_terror.py): idle, walk, run, claw_right, jump_slam, hurt y
## death. Un modelo sin death se cae hacia atrás girando la raíz (hecho aquí).

const GUARDIAN_GROUP := &"obsidian_terror"
const SCENE_PATH := "res://scenes/monsters/ObsidianTerror.tscn"
const LOOPS: Array[StringName] = [&"idle", &"walk", &"run"]

## La onda del golpe doble: en qué momento del clip toca el suelo (s, a ritmo 1), su radio (m), lo
## que quita en el borde y en el centro, y el empujón.
const SLAM_ID := &"slam"
const SLAM_IMPACT := 1.27
const SLAM_RADIUS := 6.5
const SLAM_DAMAGE := Vector2(12.0, 30.0)
const SLAM_POISE := 80.0
const SLAM_KNOCKBACK := 4.5
## Temblor de cámara del golpe a quien está a 0 m (se apaga a SLAM_SHAKE_REACH m).
const SLAM_SHAKE := 0.45
const SLAM_SHAKE_REACH := 35.0

## Muerte de reserva: se cae hacia atrás girando la raíz.
const DEATH_TIME := 1.6
const DEATH_TILT := 80.0

## Rugido al despertar (CaveGuardian lo llama), y su eco más grave.
const WAKE_SOUND := &"cthulhu_roar"
const ROAR_SOUND := &"bear_roar"

var _combat: CreatureCombatState
var _slam_done := false


## Los clips de [player], listos: los ciclos en bucle y la muerte si no viene.
static func prepare_clips(player: AnimationPlayer, skel: Skeleton3D) -> void:
	var library := player.get_animation_library(&"")
	if library == null:
		return
	if not player.has_animation(&"death"):
		var death := _make_death(player, skel)
		if death != null:
			library.add_animation(&"death", death)
	for clip in LOOPS:
		var animation := player.get_animation(clip)
		if animation != null:
			animation.loop_mode = Animation.LOOP_LINEAR


## Se cae hacia atrás: la raíz gira DEATH_TILT grados sobre su eje lateral y se hunde un poco.
static func _make_death(player: AnimationPlayer, skel: Skeleton3D) -> Animation:
	var root_node := player.get_node_or_null(player.root_node)
	if skel == null or root_node == null:
		return null
	var bone := skel.find_bone("root")
	if bone < 0:
		return null
	var anim := Animation.new()
	anim.length = DEATH_TIME
	var path := NodePath(String(root_node.get_path_to(skel)) + ":root")
	var rot := anim.add_track(Animation.TYPE_ROTATION_3D)
	anim.track_set_path(rot, path)
	var rest := skel.get_bone_rest(bone)
	var rest_q := rest.basis.get_rotation_quaternion()
	# Tambaleo hacia delante y caída de espaldas.
	for key: Vector2 in [Vector2(0.0, 0.0), Vector2(0.35, -0.08), Vector2(0.8, 0.45), Vector2(1.3, 1.04), Vector2(DEATH_TIME, 1.0)]:
		var tilt := Quaternion(Vector3.RIGHT, -deg_to_rad(DEATH_TILT) * key.y)
		anim.rotation_track_insert_key(rot, key.x, tilt * rest_q)
	return anim


func _ready() -> void:
	var player := _anim_player()
	var skel := get_skeleton()
	if player != null:
		prepare_clips(player, skel)
	super._ready()
	add_to_group(GUARDIAN_GROUP)
	_combat = ai_controller.get_node_or_null(NodePath(detect_state)) as CreatureCombatState
	if animation_controller != null and animation_controller.animation_tree != null:
		animation_controller.animation_tree.active = true


func _anim_player() -> AnimationPlayer:
	var found := npc_model.find_children("*", "AnimationPlayer", true, false) if npc_model != null else []
	return found[0] as AnimationPlayer if not found.is_empty() else null


## Va a por [target] (el jugador o uno de sus compañeros).
func hunt(target: Node3D) -> void:
	if target == null or not is_instance_valid(target) or is_dead:
		return
	ai_controller.target = target
	ai_controller.transition_to(detect_state)


## Al despertar: ruge y va a por [target].
func awaken(target: Node3D) -> void:
	CombatFx.play(WAKE_SOUND, global_position, {"pitch": 0.75, "volume_offset_db": 6.0})
	CombatFx.play(ROAR_SOUND, global_position, {"pitch": 0.55, "volume_offset_db": 4.0})
	_shake_near(global_position, 0.25)
	hunt(target)


func _physics_step(delta: float) -> void:
	super._physics_step(delta)
	_update_slam()


## La onda del golpe doble, una vez por salto, cuando el clip toca el suelo.
func _update_slam() -> void:
	var time := _attack_time(SLAM_ID)
	if time < 0.0 or time < SLAM_IMPACT - 0.05:
		_slam_done = false
		return
	if _slam_done or is_dead:
		return
	_slam_done = true
	var at := _slam_point()
	_shockwave(at)


## Tiempo del ataque [id] en curso (s de animación), o -1 si no lo está haciendo.
func _attack_time(id: StringName) -> float:
	if _combat == null or _combat.runner == null or ai_controller.get_current_state() != detect_state:
		return -1.0
	var attack := _combat.runner.attack
	return _combat.runner.time if attack != null and attack.id == id else -1.0


## Donde caen los puños: entre las dos manos, en el suelo; o delante si no hay esqueleto.
func _slam_point() -> Vector3:
	var skel := get_skeleton()
	var up := up_direction
	var point := global_position + global_basis.z.normalized() * 2.8
	if skel != null:
		var l := skel.find_bone("hand.L")
		var r := skel.find_bone("hand.R")
		if l >= 0 and r >= 0:
			point = (skel.global_transform * skel.get_bone_global_pose(l).origin
				+ skel.global_transform * skel.get_bone_global_pose(r).origin) * 0.5
	var query := PhysicsRayQueryParameters3D.create(point + up * 1.5, point - up * 4.0, PhysicsLayers.WORLD)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return hit.position if not hit.is_empty() else point


## Derriba a quien esté a SLAM_RADIUS m de [at] (más cuanto más cerca), con polvo, piedras y temblor.
func _shockwave(at: Vector3) -> void:
	var up := up_direction
	CombatFx.play(&"hull_slam", at, {"pitch": 0.6, "volume_offset_db": 6.0})
	CombatFx.play(&"land_rock", at, {"pitch": 0.5, "volume_offset_db": 6.0})
	CombatFx.impact(self, at, ItemData.DamageKind.BLUNT, false)
	_shake_near(at, SLAM_SHAKE)
	var sweep := MeleeSweep.new(SLAM_RADIUS)
	for box in hurtboxes:
		sweep.exclude.append(box.get_rid())
	# Ya golpeados por los puños en este salto: no los vuelve a contar.
	var space := get_world_3d().direct_space_state
	var center := at + up * 1.0
	for result in sweep.sweep(space, center, center + up * 0.01):
		var box: Hurtbox = result.hurtbox
		var body := box.owner_body
		if body == self or body == null or is_ally(body):
			continue
		var flat := (body.global_position - at).slide(up)
		var reach := clampf(1.0 - flat.length() / SLAM_RADIUS, 0.0, 1.0)
		var dir := flat.normalized() if flat.length_squared() > 0.01 else global_basis.z.normalized()
		var info := DamageInfo.create(lerpf(SLAM_DAMAGE.x, SLAM_DAMAGE.y, reach) * damage_scale, self,
			box.global_position, dir, SLAM_POISE * damage_scale)
		info.kind = ItemData.DamageKind.BLUNT
		info.knockback = SLAM_KNOCKBACK * (0.5 + reach)
		info.parryable = false
		box.receive(info)


func _shake_near(at: Vector3, power: float) -> void:
	var player := GameManager.player
	if player == null or not is_instance_valid(player) or not "camera_controller" in player:
		return
	var distance := (player as Node3D).global_position.distance_to(at)
	var amount := power * clampf(1.0 - distance / SLAM_SHAKE_REACH, 0.0, 1.0)
	if amount > 0.01:
		player.camera_controller.add_shake(amount)
