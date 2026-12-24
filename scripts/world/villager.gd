class_name Villager extends Node3D

## Un aldeano (SettlementVillagers): un humano vestido de pieles que vive según la hora del sitio. De
## noche duerme en su lecho. De día, si tiene oficio (SettlementPopulation: "job"), trabaja en su sitio
## con su herramienta en la mano: el leñador parte leña en el tajo, el granjero cava el huerto y el
## artesano golpea en el banco; a mediodía se sienta delante de su casa. Sin oficio, o fuera de esas
## horas, pasea por la plaza, se queda de pie, se sienta en el suelo o se junta con otro a charlar; al
## atardecer se sienta en corro junto a la hoguera. Al jugador lo mira si está cerca y a veces lo
## saluda; a él y a los demás los esquiva al andar; si una fiera ataca cerca corre a su casa y no sale
## hasta que acaba (SettlementVillage.danger), salvo la guardia y quien tiene herramienta y la tiene
## cerca, que le plantan cara (_should_fight).
##
## Encaja los golpes (Hurtbox): se dobla y, si se lo ha dado el jugador, el poblado se lo apunta
## (SettlementVillage.struck) y corre a esconderse un rato a su casa; el guardia, en cambio, se revuelve.
## Solo las fieras le quitan vida: sin ella cae malherido un rato (no muere) y luego se va a casa. Con el
## poblado hostil (SettlementRelations.hostile) la guardia va a por
## el jugador como a por una fiera, y los demás se esconden.
##
## Va por los sitios de su poblado (SettlementVillage) en línea recta y sin física: sigue el suelo con
## un rayo y abre y cierra las puertas al cruzarlas. Un collider lo hace sólido para el jugador. Su
## sitio va en el marco del terreno (el del plano), y su pose en el mundo sale de él en cada paso: así
## el origen flotante no lo mueve. El humano se viste fuera del árbol (build_model, en un hilo), y mientras
## tanto el aldeano ya vive: anda, trabaja y se le habla con un cuerpo de multitud prestado (lend), que
## suelta cuando el suyo está vestido (wear).

const MODEL := "res://scenes/character/character_model.tscn"
const ANIMS := "res://models/player/village_anims.tres"
const ANIM_IDLE := &"idle"
## Andar a paso normal y trotar (Mixamo «Walking» y «Jogging»); el paseo relajado del jugador
## (village/walk) avanza 0,5 m/s y a su paso se veía acelerado.
const ANIM_WALK := &"village/walk_normal"
const ANIM_JOG := &"village/jog"
const ANIM_RUN := &"running"
const ANIM_SIT := &"village/sit_idle"
const ANIM_TALK := &"village/talk"
const ANIM_DIG := &"village/dig"
const ANIM_WAVE := &"village/wave"
## El golpe de arriba abajo del jugador (el del pico y la azada): partir leña y martillear.
const ANIM_STRIKE := &"attack_vertical"
## Al andar y al correr (m/s), y lo que avanzan sus clips a ritmo 1 (el pie apoyado respecto al cuerpo,
## medido con build/settlers/clip_speed.gd; como en Locomotion).
const WALK_SPEED := 1.3
const WALK_CLIP_SPEED := 1.7
const JOG_CLIP_SPEED := 1.6
const RUN_SPEED := 3.5
const RUN_CLIP_SPEED := 4.3
## Giro al andar y al encarar a alguien (rad/s).
const TURN_RATE := 4.0
## Llega a un punto a menos de esto (m).
const ARRIVE := 0.15
## Fundido entre animaciones (s).
const BLEND := 0.4
## El rayo del suelo: de esto por encima de los pies a esto por debajo (m), cada tanto (s) al andar.
const PROBE_UP := 1.2
const PROBE_DOWN := 2.5
const PROBE_INTERVAL := 0.15
## Fuera, quieto y aún sin suelo (al aparecer, o sin la colisión del terreno todavía), lo busca cada
## tanto (s) desde más arriba (m): la plaza tiene desnivel.
const GROUND_RETRY := 1.0
const GROUND_SEARCH := 4.0
## Hasta dónde mira hacia abajo cuando el rayo corto no encuentra suelo (m).
const FALL_SEARCH := 60.0
## Cuánto se sube al echarse en el lecho (m), hasta que se apoya en él (bed_fit, en cuanto el esqueleto
## tiene la pose): lo típico. Varía con el cuerpo, porque BodyProportions corre la cadera (la raíz) en
## vertical para que de pie los pies toquen el suelo, también tumbado o sentado.
const BED_HEIGHT := 0.25
## Dormido y quieto, cada cuánto se vuelve a apoyar en el lecho (s); cambiando de pose, a cada una.
const BED_FIT_EVERY := 0.5
## Por dónde se apoya tumbado: hueso -> lo que baja el cuerpo por debajo de él en la pose de dormir
## (m; medido en los vértices de varios cuerpos, tirando a lo menos: lo que se pasa lo hace flotar y lo
## que se queda corto apenas se hunde en la piel). bed_fit deja lo más bajo sobre la colisión del lecho.
const BED_CONTACTS := {&"mixamorig_Head": 0.075, &"mixamorig_Spine2": 0.05, &"mixamorig_Spine1": 0.055,
	&"mixamorig_Spine": 0.07, &"mixamorig_Hips": 0.105, &"mixamorig_LeftUpLeg": 0.07,
	&"mixamorig_RightUpLeg": 0.07, &"mixamorig_LeftLeg": 0.10, &"mixamorig_RightLeg": 0.10,
	&"mixamorig_LeftFoot": 0.05, &"mixamorig_RightFoot": 0.05, &"mixamorig_LeftArm": 0.085,
	&"mixamorig_RightArm": 0.085, &"mixamorig_LeftForeArm": 0.02, &"mixamorig_RightForeArm": 0.02,
	&"mixamorig_LeftHand": 0.015, &"mixamorig_RightHand": 0.015}
## Lo que se mueve como mucho al apoyarse (m): un rayo que dé con otra cosa no lo manda lejos.
const BED_FIT_MAX := 0.35
## Capa del collider: la 3, con la que choca el jugador (no la del mundo, que es la que mira el rayo).
const BODY_LAYER := 4
const BODY_RADIUS := 0.28
const BODY_HEIGHT := 1.7
## La herramienta, como la lleva el jugador (PlayerCombat): un marco de agarre en el hueso del dedo
## corazón; las de "combat" van en metros en él.
const HAND_BONE := "mixamorig_RightHandMiddle2"
const ANIM_HIPS := &"mixamorig_Hips"
const VillagerRest := preload("res://scripts/world/villager_rest.gd")
## Horas solares del sitio.
const BED_HOUR := 21.5
const WAKE_HOUR := 6.5
const WORK_HOURS: Array[Vector2] = [Vector2(8.0, 12.0), Vector2(13.0, 18.0)]
const LUNCH := Vector2(12.0, 13.0)
const EVENING_HOUR := 18.5
## Cuánto dura cada cosa (s, entre las dos).
const STAND_TIME := Vector2(6.0, 20.0)
const SIT_TIME := Vector2(25.0, 70.0)
const TALK_TIME := Vector2(12.0, 30.0)
const WORK_TIME := Vector2(60.0, 150.0)
const BREAK_TIME := Vector2(5.0, 15.0)
const SHELTER_TIME := Vector2(15.0, 40.0)
## Cuando escampa, lo que tarda cada uno en salir de casa (s).
const CLEAR_DELAY := Vector2(2.0, 12.0)
## Entre golpe y golpe (s), y el ritmo del golpe en el banco (más corto que partir leña).
const STRIKE_PAUSE := Vector2(0.4, 1.3)
const BENCH_STRIKE_SPEED := 1.25
## Quien vende (SettlementWorkplace.SELLERS): lo que está callado y lo que pregona, por turnos (s).
const SELL_IDLE := Vector2(4.0, 10.0)
## La guardia: lo a menudo que hace la ronda al volver a su puesto y cuántos puntos de la cerca recorre.
const PATROL_CHANCE := 0.4
const PATROL_POINTS := Vector2i(4, 8)
## Peleando: hasta dónde llega la lanza desde su cuerpo al de la fiera (m), el daño como poco (si su
## lanza pega menos) y el ritmo del golpe.
const FIGHT_REACH := 1.6
const FIGHT_DAMAGE := 14.0
const FIGHT_STRIKE_SPEED := 1.3
const SELL_CALL := Vector2(2.0, 5.0)
## Lo que espera de pie a su pareja de charla (s) y a qué distancia se ponen (m).
const WAIT_PARTNER := 25.0
const TALK_GAP := 1.3
## Dormido, o escondido en casa, cada cuánto mira si ya puede salir (s).
const SLEEP_CHECK := 20.0
const HIDE_CHECK := 6.0
## El jugador: de pie lo mira a menos de FACE_PLAYER m y lo saluda a menos de GREET m, una vez cada
## GREET_COOLDOWN s; el saludo dura WAVE_TIME s. Se mira cada LOOK_INTERVAL s.
const FACE_PLAYER := 4.0
const GREET := 6.0
const GREET_COOLDOWN := 90.0
const WAVE_TIME := 2.2
## La marca de quien pide algo: a qué altura sobre sus pies y hasta dónde se ve (m).
const MARK_HEIGHT := 2.15
const MARK_RANGE := 45.0
const LOOK_INTERVAL := 0.5
## Al andar se aparta de quien tenga a menos de esto (m) por delante.
const AVOID := 1.3
## Con el plano del poblado (SettlementNav): lo cerca (m) que da por pisado un punto de paso, lo que se aparta
## como mucho de ellos, siempre hacia el mismo lado, y cada cuánto mira por dónde seguir a quien persigue (s).
const ARRIVE_WAY := 0.35
const LANE := 0.8
const CHASE_INTERVAL := 0.3
## Los aldeanos de ahora, para que el jugador encuentre con quién hablar (find).
const GROUP := &"villager"
## A más de esto de la cámara (m), o fuera de ella, el pelo y la ropa no se mecen: no se ve, y cada
## vaivén obliga a su esqueleto a actualizarse entero en cada fotograma.
const SWING_REACH := 25.0
## A más de esto de la cámara (m) no da sombra (son casi cien dibujos por humano entre las cascadas);
## vuelve a darla SHADOW_MARGIN m antes, para que no parpadee en el borde.
const SHADOW_REACH := 10.0
const SHADOW_MARGIN := 1.0
## Cada cuánto se mira lo anterior (s), y cada cuántas veces se repasan las mallas del que no da sombra.
const DETAIL_INTERVAL := 0.25
const SHADOW_RESCAN := 8
## Cómo se dibuja según lo lejos que está de la cámara: entero (hasta SHADOW_REACH, con su sombra);
## fundido (HumanMerge: todo lo que lleva en una malla sobre su esqueleto, hasta SWING_REACH); y de
## multitud (CrowdBody: sin esqueleto ni animación en CPU, lo posa una textura). Los dos últimos se
## hacen en un hilo cuando ya está vestido; hasta entonces va entero. TIER_MARGIN: lo que hay que
## acercarse de más para volver del de multitud, para que no baile en el borde.
enum Tier { FULL, MERGED, CROWD }
const TIER_MARGIN := 1.5
## A más de esto de la cámara (m), o fuera de ella, no se nota que cambie el cuerpo prestado por el suyo, o por
## otro: es otra cara y otro pelo, y a la vista se transformaba en otra persona.
const UNNOTICED := 60.0
## Cuántas miradas seguidas (DETAIL_INTERVAL) tiene que llevar vestido antes de pedir sus versiones ligeras.
const LIGHT_SETTLE := 4
enum Light { NONE, BUILDING, READY, REDOING, FAILED }
## Hablando con el jugador: lo que dura cada frase (s).
const SAY_TIME := 2.6

## Encajar un golpe: la animación del jugador (combat/hit_react), lo que dura (s) y lo que se queda
## escondido en casa después (s), tras un golpe del jugador o tras levantarse malherido.
const ANIM_HIT := &"combat/hit_react"
const FLINCH_TIME := 0.6
const SCARED_TIME := 45.0
## Su vida: solo la gastan las fieras (los golpes del jugador llegan, pero no quitan nada). Sin ella muere
## (_die: ANIM_DOWN, y la fiera se lo come) y vuelve a su cama a los SettlementDeaths.RESPAWN_TIME s. Fuera
## de pelea, a los REGEN_AFTER s del último golpe recupera REGEN por segundo.
const HEALTH := 100.0
const ANIM_DOWN := &"combat/death"
## La gravedad con la que caen sus restos (m/s²).
const GRAVITY := 9.8
const REGEN_AFTER := 10.0
const REGEN := 2.0
## Quien tiene herramienta (no la guardia, que va siempre) planta cara a la fiera que ataca el poblado si
## está fuera de casa y la tiene a menos de esto (m), o si la fiera va a por uno de los suyos; ya peleando,
## la sigue hasta el doble.
const DEFEND_REACH := 15.0
## Peleando con el jugador: su radio y a qué altura le da (m).
const PLAYER_RADIUS := 0.35
const PLAYER_HIT_HEIGHT := 1.2
enum Act {STAND, WALK, SIT, TALK, SLEEP, WORK, WAVE, HIDE, CHAT, SHELTER, FIGHT, FLINCH, DEAD}

## SettlementPopulation.residents: "name", "home", "bed", "job"...
var resident: Dictionary
var village: SettlementVillage
var act := Act.STAND
## Sentarse a un fuego o a la mesa, comer y las veladas.
var rest := VillagerRest.new(self)

var _pos := Vector3.ZERO
## Hacia dónde mira el cuerpo (+Z del modelo), tangente.
var _forward := Vector3.FORWARD
var _left := 0.0
var _path := PackedVector3Array()
## Por punto del camino: la casa cuya puerta se cruza al ir hacia él, o -1; y en qué casa queda al
## llegar a él (-1 fuera; -2 donde estaba).
var _doors := PackedInt32Array()
var _after := PackedInt32Array()
var _step := 0
var _speed := WALK_SPEED
## Por dónde va en este tramo (SettlementNav.Walk), o null si derecho; y a dónde corre ahora peleando.
var _walk_plan: SettlementNav.Walk
var _lane := 0.0
var _chase: SettlementNav.Walk
var _chase_left := 0.0
## Sale de casa a pelear.
var _sallying := false
## Lo que hace al acabar el camino.
var _arrive := Callable()
## La casa en la que está (índice en el plano), o -1 fuera.
var _inside := -1
var _partner: Villager
var _waiting := false
## Al trabajar: hacia dónde mira y, si es a golpes, cuánto falta para el siguiente.
var _look_at := Vector3.ZERO
var _strike_left := 0.0
var _striking := false
## Peleando (_fight): lo que le queda para poder golpear otra vez y para que llegue el golpe.
var _fight_cool := 0.0
var _hit_left := INF
## Atiende un puesto o una tienda (_work), y lo que le queda hasta cambiar de reposo a pregón.
var _selling := false
var _sell_left := 0.0
## Lo que hacía antes de saludar: [act, lo que le quedaba].
var _before_wave := []
var _greet_left := 0.0
## La marca sobre la cabeza (set_mark), o null.
var _mark: Label3D
var _look_left := 0.0
## De pie con el jugador cerca: lo va mirando (a _look_at).
var _eyeing := false
## Hablando con el jugador: lo que le queda a la frase de ahora (s).
var _say_left := 0.0
var _rng := RandomNumberGenerator.new()
var _model: Node3D
var health: HealthComponent
var _hurtbox: Hurtbox
## Lo que le queda de miedo tras un golpe del jugador (s): mientras, no sale de casa.
var _scared_left := 0.0
## Segundos desde el último golpe que le ha quitado vida (para recuperarla: REGEN_AFTER).
var _since_hit := INF
## Acostarse, dormir y levantarse (las animaciones encadenadas).
var _sleep_routine: SleepRoutine
## Lo que falta para volver a apoyarse en el lecho, dormido y quieto (s).
var _bed_fit_left := 0.0
var _player: AnimationPlayer
var _skeleton: Skeleton3D
var _rig: CharacterAppearanceRig
var _detail_left := 0.0
var _shadow_mode := HumanDetail.Shadows.OWN
## Su puesto entre los de cerca (HumanDetail.rank).
var _rank := 0
var _shadow_scan := 0
## Malla -> la sombra que daba, de las que se la ha quitado (_set_shadows).
var _shadows := {}
var _tier := Tier.FULL
var _light := Light.NONE
var _light_wait := 0
## Sus versiones ligeras son del ajuste rápido de la ropa (CharacterAppearanceRig.is_draft): se rehacen.
var _light_draft := false
## La malla fundida (bajo su esqueleto) y las mallas a las que sustituye.
var _merged: MeshInstance3D
var _merged_for: Array[MeshInstance3D] = []
var _merged_next: Array[MeshInstance3D] = []
## Su cuerpo de multitud y dónde se dibuja (CrowdBody.figure, en sus pies).
var _crowd_body: CrowdBody
var _crowd: Node3D
## El cuerpo de multitud prestado con el que se le ve mientras el suyo no está (lend), y su figura.
var _borrowed: CrowdBody
var _figure: Node3D
## Cuándo empezó el clip que suena, en el reloj de la multitud (CrowdClips.time).
var _clip_started := 0.0
## La última pose puesta (_pose): si no cambia, no se vuelve a poner.
var _posed := Transform3D()
var _posed_frame := Transform3D()
var _body: AnimatableBody3D
var _tool: Node3D
## Si la lleva en la mano (_show_tool), también antes de tener mano.
var _tool_shown := false
var _anim := &""
var _anim_speed := 1.0
var _anim_accum := 0.0
var _frame := 0
var _probe_left := 0.0
## Ha encontrado el suelo desde que llegó a donde está.
var _grounded := false


## El humano de [who] (SettlementPopulation.residents), vestido con [pieces] ([ruta de la escena, si
## tapa el pelo] por pieza), con [tool] (la escena de su herramienta, o "") en la mano derecha, oculta,
## y con sus animaciones, fuera del árbol. Se puede llamar desde un hilo, de uno en uno
## (AppearanceCatalog ya cargado): el ajuste de la ropa sigue en el WorkerThreadPool y lo recoge el rig
## al entrar en el árbol. [fits]: la ropa ya ajustada de otro modelo suyo (CharacterAppearanceRig.share_fits).
## [draft]: la ropa, con el ajuste rápido primero (CharacterAppearanceRig.draft_first).
static func build_model(who: Dictionary, pieces: Array, tool := "", fits := {}, draft := false) -> Node3D:
	var model := (load(MODEL) as PackedScene).instantiate() as Node3D
	var rig := model.get_node("AppearanceRig") as CharacterAppearanceRig
	var skeleton := model.get_node("Armature/Skeleton3D") as Skeleton3D
	var look := CharacterAppearance.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(who.get("look", 0))
	look.set_sex(StringName(who.get("sex", &"male")))
	look.randomize_values(rng, [], &"north")
	rig.apply(look)
	rig.adopt_fits(fits)
	rig.draft_first = draft
	for piece: Array in pieces:
		var item := (load(String(piece[0])) as PackedScene).instantiate()
		skeleton.add_child(item)
		rig.dress(item, bool(piece[1]))
	if tool != "":
		hold(model, tool)
	var player := model.get_node("AnimationPlayer") as AnimationPlayer
	player.add_animation_library(&"village", load(ANIMS))
	if ResourceLoader.exists(PlayerCombat.COMBAT_LIBRARY):
		player.add_animation_library(&"combat", load(PlayerCombat.COMBAT_LIBRARY))
	return model


## Pone en la mano derecha del humano [model] (build_model) la escena [scene] (una herramienta o un arma,
## de las que van en metros en el marco de agarre), oculta, en lugar de lo que llevase; con "", nada. Lo
## que pone, o null.
static func hold(model: Node3D, scene: String) -> Node3D:
	var skeleton := model.get_node("Armature/Skeleton3D") as Skeleton3D
	var grip := skeleton.get_node_or_null("ToolHand/Grip") as Node3D
	if grip != null:
		var old := grip.get_node_or_null("Tool")
		if old != null:
			grip.remove_child(old)
			old.queue_free()
	if scene == "":
		return null
	if grip == null:
		var hand := BoneAttachment3D.new()
		hand.name = "ToolHand"
		hand.bone_name = HAND_BONE
		skeleton.add_child(hand)
		grip = Node3D.new()
		grip.name = "Grip"
		grip.transform = CombatPose.RIGHT_GRIP
		hand.add_child(grip)
	var item := (load(scene) as PackedScene).instantiate() as Node3D
	item.name = "Tool"
	item.visible = false
	grip.add_child(item)
	return item


## Lo pone en su poblado con su humano (build_model), donde le toca a esta hora. Antes de add_child. Sin
## [model], vive ya con un cuerpo prestado (lend) y se lo pone después (wear).
func setup(who: Dictionary, home_village: SettlementVillage, model: Node3D = null) -> void:
	resident = who
	village = home_village
	name = "Villager_%s" % String(who.get("id", "")).replace(":", "_")
	_rng.seed = hash([who.get("look", 0), "routine"])
	add_to_group(GROUP)
	add_to_group(UseTarget.GROUP)
	if model != null:
		_take(model)
	_body = AnimatableBody3D.new()
	_body.collision_layer = BODY_LAYER
	_body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = BODY_RADIUS
	capsule.height = BODY_HEIGHT
	shape.shape = capsule
	shape.position = Vector3(0.0, BODY_HEIGHT * 0.5, 0.0)
	_body.add_child(shape)
	add_child(_body)
	health = HealthComponent.new()
	health.name = "HealthComponent"
	health.max_health = HEALTH
	health.fall_damage_enabled = false
	health.hit_received.connect(_on_hit)
	health.died.connect(_die)
	add_child(health)
	_hurtbox = Hurtbox.attach(self, self, capsule, shape.transform, &"body")
	_hurtbox.health = health
	_frame = _rng.randi() % 8
	_lane = remap(hash(who.get("id", "")) % 1000, 0, 999, -LANE, LANE)
	_greet_left = _rng.randf() * GREET_COOLDOWN * 0.3
	var h := village.hour()
	if _is_night(h):
		_sleep(true)
	elif (village.danger and not _spawns_to_fight(who, village, h)) or _back_from_dead(who, village):
		# Escondido de la fiera, o de vuelta tras morir: a los pies de su lecho; sale cuando toque (HIDE).
		_sleep()
		_get_up()
		_hide()
	elif village.raining:
		_sleep()
		_get_up()
		_sheltered()
	elif not who.get("job", {}).is_empty() and _work_hour(h):
		# En hora de trabajo aparece en su puesto, trabajando (en la villa, donde trabaja, no todos en la plaza).
		var job: Dictionary = who.job
		var work := village.workplace(job)
		_pos = (work.stands as PackedVector3Array)[job.stand]
		var look: Vector3 = (work.looks as PackedVector3Array)[job.stand]
		if _indoor(work):
			_inside = job.building
		_forward = _tangent(look - _pos, _pos)
		_work(look)
	else:
		_pos = village.plaza_spot(_rng)
		_forward = _tangent(village.center - _pos, _pos)
		_stand(_rng.randf_range(1.0, STAND_TIME.y))
	if village.deaths != null:
		village.deaths.clear_back(String(who.get("id", "")))
	if village.danger and act != Act.SLEEP and act != Act.HIDE:
		# Sale con la alarma ya dada y le toca pelear (_spawns_to_fight): desde su sitio, a por ella.
		_decide()


## [model] (build_model) pasa a ser su humano.
func _take(model: Node3D) -> void:
	_model = model
	add_child(_model)
	_player = _model.get_node("AnimationPlayer") as AnimationPlayer
	_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_tool = _model.get_node_or_null("Armature/Skeleton3D/ToolHand/Grip/Tool") as Node3D
	_skeleton = _model.get_node("Armature/Skeleton3D") as Skeleton3D
	_skeleton.skeleton_updated.connect(_on_skeleton_updated)
	# Con modificadores (las proporciones, los vaivenes), el esqueleto se actualiza entero en cada
	# fotograma aunque nadie lo pose. A mano va al paso de la animación (_process), que se espacia
	# lejos y fuera de cámara.
	_skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	_rig = _model.get_node_or_null("AppearanceRig") as CharacterAppearanceRig
	_sleep_routine = SleepRoutine.new(_player, hash([resident.get("look", 0), "sleep"]),
		_model.get_node_or_null("AppearanceRig") as CharacterAppearanceRig)


## Ya en el árbol y sin cuerpo propio: el suyo, [model] (build_model). Con uno prestado, sigue con él hasta
## que acabe el ajuste de la ropa (_update_figure).
func wear(model: Node3D) -> void:
	if _model != null:
		return
	# Oculto de entrada: al meterlo en el árbol se vería sin la ropa.
	model.visible = _figure == null
	_take(model)
	if act == Act.SLEEP:
		_sleep_routine.lie_down(true)
	elif _anim != &"":
		_player.play(_anim, 0.0, _anim_speed)
		_seek_clip()
	_show_tool(_tool_shown)


## Si le hace falta un cuerpo prestado: el suyo no está, o su ropa se está ajustando. Dormido no (la
## multitud no sabe tumbarse).
func wants_figure() -> bool:
	if act == Act.SLEEP or act == Act.DEAD:
		return false
	return _model == null or (_rig != null and _rig.is_dressing())


## Le presta [body] mientras se viste el suyo, si le va mejor que el que ya tenga y no se nota el cambio
## ([appearing]: acaba de salir, no hay cambio que notar).
func lend(body: CrowdBody, appearing := false) -> void:
	var id := String(resident.get("id", ""))
	var kind := CrowdBody.kind_of(resident)
	if body == null or CrowdBody.fitness(body, id, kind) <= CrowdBody.fitness(_borrowed, id, kind):
		return
	if not appearing and not _unnoticed() and not (_figure == null and body == CrowdBody.own(id)):
		return
	if _figure != null:
		_figure.queue_free()
	_borrowed = body
	_figure = body.figure(true)
	_figure.name = "Borrowed"
	add_child(_figure)
	if _model != null:
		_model.visible = false
	_sync_crowd()


## Si ahora puede cambiar de aspecto sin que se vea: lejos (UNNOTICED) o fuera de cámara.
func _unnoticed() -> bool:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	return camera != null and (camera.global_position.distance_to(global_position) > UNNOTICED
		or not AnimationLod.in_view(self, 2.0))


## Si se le ve con su propio humano.
func has_own_body() -> bool:
	return _model != null and _figure == null


## Con un cuerpo prestado, a [d] m de la cámara: lo suelta en cuanto el suyo se puede ver (vestido y, de
## lejos, con sus versiones ligeras: entero costaría casi cien dibujos) y nadie ve el cambio, salvo que el
## prestado ya fuera el suyo.
func _update_figure(d: float) -> void:
	_figure.visible = act != Act.SLEEP
	if _model == null or (_rig != null and _rig.is_dressing()):
		return
	if d > SWING_REACH and act != Act.SLEEP and not _has_light() and _light != Light.FAILED:
		return
	if act != Act.SLEEP and _borrowed != CrowdBody.own(String(resident.get("id", ""))) and not _unnoticed():
		return
	_drop_figure()


func _drop_figure() -> void:
	_borrowed = null
	if _figure == null:
		return
	_figure.queue_free()
	_figure = null
	if _model != null:
		_model.visible = true
		if act != Act.SLEEP and act != Act.DEAD:
			_seek_clip()


## Pone la animación por donde va el clip en el reloj de la multitud.
func _seek_clip() -> void:
	_anim_accum = 0.0
	if not _player.is_playing():
		return
	var length := _player.current_animation_length
	if length <= 0.0:
		return
	var at := (CrowdClips.time - _clip_started) * _anim_speed
	var loops := _player.get_animation(_player.current_animation).loop_mode != Animation.LOOP_NONE
	_player.seek(fposmod(at, length) if loops else minf(at, length), true)


## Lo que dura la animación [anim] (s), tenga ya su humano o no.
func _clip_length(anim: StringName) -> float:
	return _player.get_animation(anim).length if _player != null else CrowdClips.length(anim)


## Dónde y cómo aparecería [who] en [village] ahora (setup), para su figura de multitud mientras no
## tiene cuerpo (SettlementVillagers): {"at" y "forward" (marco del terreno), "inside", "clip"}.
static func spawn_pose(who: Dictionary, village: SettlementVillage) -> Dictionary:
	var h := village.hour()
	var job: Dictionary = who.get("job", {})
	if _is_night(h) or (village.danger and not _spawns_to_fight(who, village, h)) or village.raining \
			or _back_from_dead(who, village):
		return {"at": village.bed(who.home, who.bed).origin, "forward": Vector3.ZERO, "inside": true, "clip": ANIM_IDLE}
	if not job.is_empty() and _work_hour(h):
		var work := village.workplace(job)
		var at: Vector3 = (work.stands as PackedVector3Array)[job.stand]
		var look: Vector3 = (work.looks as PackedVector3Array)[job.stand]
		return {"at": at, "forward": _tangent(look - at, at), "inside": bool(work.get("indoor", StringName(work.kind) == &"bench")),
			"clip": ANIM_DIG if StringName(work.kind) == &"garden" else ANIM_IDLE}
	# El sitio de la plaza que le toca en setup: las mismas tiradas, en el mismo orden.
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([who.get("look", 0), "routine"])
	rng.randi()
	rng.randf()
	var spot := village.plaza_spot(rng)
	return {"at": spot, "forward": _tangent(village.center - spot, spot), "inside": false, "clip": ANIM_IDLE}


## Dónde aparecería [who] en [village] ahora (Villager.setup): {"at" (marco del terreno), "inside": si es
## dentro de una casa}. Para repartir la gente por cercanía (SettlementVillagers).
static func spawn_point(who: Dictionary, village: SettlementVillage) -> Dictionary:
	var h := village.hour()
	var job: Dictionary = who.get("job", {})
	if _is_night(h) or (village.danger and not _spawns_to_fight(who, village, h)) or village.raining \
			or _back_from_dead(who, village):
		return {"at": village.bed(who.home, who.bed).origin, "inside": true}
	if not job.is_empty() and _work_hour(h):
		var work := village.workplace(job)
		var indoor: bool = work.get("indoor", StringName(work.kind) == &"bench")
		return {"at": (work.stands as PackedVector3Array)[job.stand], "inside": indoor}
	return {"at": village.center, "inside": false}


func _ready() -> void:
	if _player == null:
		pass
	elif act == Act.SLEEP:
		# Se acostó en setup (de noche): ya dormido.
		_sleep_routine.lie_down(true)
	else:
		_player.play(_anim, 0.0, _anim_speed)
	if _inside < 0:
		_grounded = _follow_ground(GROUND_SEARCH)
	_pose()
	reset_physics_interpolation()


## Su sitio en el marco del terreno.
func local_position() -> Vector3:
	return _pos


## Si está de pie en la plaza sin hacer nada en concreto (se le puede proponer charlar).
func free_to_talk() -> bool:
	return act == Act.STAND and _inside < 0 and _partner == null and not village.danger


## El aldeano al que habla el jugador en [at] (mundo) mirando hacia [look]: el más a mano a menos de
## [reach] m y por delante, o null.
static func find(tree: SceneTree, at: Vector3, look: Vector3, reach := 2.6) -> Villager:
	return nearest(tree, GROUP, at, look, reach) as Villager


## Como find, entre los nodos del grupo [group] (los aldeanos, los compañeros: Companion.find).
static func nearest(tree: SceneTree, group: StringName, at: Vector3, look: Vector3, reach := 2.6) -> Node3D:
	var best: Node3D
	var best_score := INF
	for node in tree.get_nodes_in_group(group):
		var v := node as Node3D
		if v == null or not v.is_inside_tree():
			continue
		var to := v.global_position - at
		var up := v.global_basis.y
		var flat := to - up * to.dot(up)
		var d := flat.length()
		if d > reach or absf(to.dot(up)) > 2.0:
			continue
		var ahead := flat.normalized().dot((look - up * look.dot(up)).normalized()) if d > 0.3 else 1.0
		if ahead < 0.35:
			continue
		var score := d * (2.0 - ahead)
		if score < best_score:
			best = v
			best_score = score
	return best


## Si se le puede hablar ahora (dormido no).
func can_chat() -> bool:
	return act != Act.SLEEP and act != Act.DEAD


func use(player: PlayerController) -> bool:
	return player.villager_chat.try_talk(self)


func use_segment() -> PackedVector3Array:
	return UseTarget.person(self)


func use_radius() -> float:
	return UseTarget.PERSON_RADIUS


## El jugador le habla: deja lo que haga, se para y lo mira hasta end_chat. Falso si no puede.
func begin_chat() -> bool:
	if not can_chat():
		return false
	if act == Act.CHAT:
		return true
	_abort_leg()
	_waiting = false
	_striking = false
	_show_tool(false)
	_drop_partner()
	_before_wave = []
	act = Act.CHAT
	_left = INF
	_say_left = 0.0
	_play(ANIM_IDLE)
	return true


## Dice una frase: gesticula un rato.
func say() -> void:
	if act != Act.CHAT:
		return
	_say_left = SAY_TIME
	_play(ANIM_TALK)


## El jugador se va: vuelve a lo suyo.
func end_chat() -> void:
	if act == Act.CHAT:
		_greet_left = GREET_COOLDOWN
		_decide()


func is_chatting() -> bool:
	return act == Act.CHAT


## Se va con el jugador (SettlementCompanions): sale de su poblado y suelta su humano, que se lleva el
## compañero. Después se puede liberar.
func leave_with_player() -> Node3D:
	if _model == null:
		# Aún sin vestir: se viste ahora, que se va ya.
		CharacterAppearanceRig.warm_materials()
		_take(build_model(resident, SettlementVillagers.pieces_of(resident), SettlementVillagers.tool_of(resident)))
	_drop_figure()
	if _rig != null:
		_rig.refine()
	_abort_leg()
	_drop_partner()
	village.villagers.erase(self)
	act = Act.STAND
	# Nada suyo en el esqueleto: el compañero pone lo que necesite.
	var skeleton := _model.get_node("Armature/Skeleton3D")
	for extra: String in ["RestPose", "MealHand", "Lyre"]:
		var node := skeleton.get_node_or_null(extra)
		if node != null:
			node.free()
	# El humano se va entero: sin sus versiones ligeras, con sus vaivenes, su sombra y el esqueleto por
	# su cuenta.
	HumanMerge.cancel(get_instance_id())
	_light = Light.FAILED
	_set_tier(Tier.FULL)
	if _merged != null:
		HumanMerge.discard(_merged)
		_merged = null
	_set_shadows(HumanDetail.Shadows.OWN)
	if _rig != null:
		_rig.swings_enabled = true
		_rig.process_mode = Node.PROCESS_MODE_INHERIT
	_skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_IDLE
	var model := _model
	remove_child(model)
	_model = null
	set_process(false)
	set_physics_process(false)
	return model


## Ataca una fiera (SettlementVillage): deja lo que haga y corre a casa.
func alarm() -> void:
	if act != Act.SLEEP and act != Act.HIDE and act != Act.DEAD:
		_decide()


## La fiera sigue atacando el poblado (SettlementVillage, cada segundo): quien no está ya peleando va a por
## una si ahora le toca (_should_fight): la guardia, en cuanto hay a quién ir (también si acabó con la suya y
## se fue a casa); quien tiene herramienta, si se le ha acercado o va a por uno de los suyos.
func rally() -> void:
	if act in [Act.FIGHT, Act.FLINCH, Act.DEAD, Act.SLEEP, Act.CHAT] or (_sallying and act == Act.WALK):
		return
	if _should_fight():
		_decide()


## Cambia el tiempo (SettlementVillage): si empieza a llover, quien no esté a cubierto corre a casa; si
## empieza a nevar, quien esté sentado fuera se levanta; si escampa, los de casa salen al poco.
func weather_turned() -> void:
	match act:
		Act.SLEEP, Act.HIDE, Act.CHAT, Act.DEAD:
			pass
		Act.SHELTER:
			if not village.raining:
				_left = minf(_left, _rng.randf_range(CLEAR_DELAY.x, CLEAR_DELAY.y))
		Act.WORK:
			if village.raining and _inside < 0:
				_decide()
		Act.SIT:
			if _inside < 0 and (village.raining or village.snowing):
				_decide()
		_:
			if village.raining:
				_decide()


func _physics_process(delta: float) -> void:
	_greet_left -= delta
	_scared_left -= delta
	_since_hit += delta
	if act != Act.DEAD and _since_hit >= REGEN_AFTER and health.health < health.max_health \
			and not health.is_dead:
		health.heal(REGEN * delta)
	_look_left -= delta
	if _look_left <= 0.0:
		_look_left = LOOK_INTERVAL
		_watch_player()
	match act:
		Act.WALK:
			_walk(delta)
		Act.TALK:
			if _partner_lost():
				_decide()
			else:
				_face(_partner.local_position() - _pos, delta)
				_tick(delta, _end_talk)
		Act.WORK:
			_face(_look_at - _pos, delta)
			_settle(delta)
			_strike(delta)
			_tick(delta, _decide)
		Act.FIGHT:
			_fight(delta)
		Act.FLINCH:
			_tick(delta, _decide)
		Act.DEAD:
			pass
		Act.WAVE:
			var at := village.player_local()
			if at.is_finite():
				_face(at - _pos, delta)
			_tick(delta, _end_wave)
		Act.CHAT:
			var at := village.player_local()
			if at.is_finite():
				_face(at - _pos, delta)
			_settle(delta)
			if _say_left > 0.0:
				_say_left -= delta
				if _say_left <= 0.0:
					_play(ANIM_IDLE)
		Act.HIDE:
			_tick(delta, func() -> void:
				if village.danger or _scared_left > 0.0:
					_left = HIDE_CHECK
				else:
					_decide())
		Act.SLEEP:
			_bed_fit_left -= delta
			if _sleep_routine == null:
				# Sin cuerpo todavía: ni se acuesta ni se levanta poco a poco.
				if village.danger:
					_decide()
				else:
					_tick(delta, _decide)
				_pose()
				return
			_sleep_routine.update(delta)
			if village.danger or _sleep_routine.done():
				# Con una fiera, de un salto; si no, ya sentado: de pie.
				_decide()
			elif _sleep_routine.asleep():
				_tick(delta, func() -> void:
					if _is_night(village.hour()):
						_left = SLEEP_CHECK
					else:
						_sleep_routine.get_up())
		Act.SHELTER:
			rest.step(delta)
			_settle(delta)
			_tick(delta, func() -> void:
				if village.raining and not village.danger and not _is_night(village.hour()):
					_sheltered()
				else:
					_decide())
		_:
			if act == Act.SIT:
				rest.step(delta)
			_settle(delta)
			if act == Act.STAND and _eyeing and not _waiting:
				_face(_look_at - _pos, delta)
			if _waiting:
				if _partner_lost():
					_waiting = false
					_partner = null
				else:
					_face(_partner.local_position() - _pos, delta)
			_tick(delta, _decide)
	_pose()


func _tick(delta: float, then: Callable) -> void:
	_left -= delta
	if _left <= 0.0:
		then.call()


func _process(delta: float) -> void:
	_anim_accum += delta
	_frame += 1
	_detail_left -= delta
	if _detail_left <= 0.0:
		_detail_left = DETAIL_INTERVAL
		_update_detail()
	if _tier == Tier.CROWD or not has_own_body():
		# Lo posa su textura: ni animación ni esqueleto.
		_anim_accum = 0.0
		return
	var stride := maxi(AnimationLod.stride_for(self, 1.0, AnimationLod.CREATURE_STRIDES), _crowd_stride())
	if _frame % stride == 0:
		# El esqueleto va a mano (setup): sus modificadores, con el mismo tiempo que la animación.
		_skeleton.advance(_anim_accum)
		_player.advance(_anim_accum)
		_anim_accum = 0.0


## Lo que cambia con la distancia a la cámara: cómo se dibuja (Tier), los vaivenes del pelo y la ropa
## (en cámara y a menos de SWING_REACH) y, mientras no tiene sus versiones ligeras, la sombra.
func _update_detail() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or (_model == null and _figure == null):
		return
	var d := camera.global_position.distance_to(global_position)
	var t0 := Time.get_ticks_usec()
	_rank = HumanDetail.rank(self, d) if _model != null and _figure == null else 0
	if _model != null:
		_prepare_light()
	if _figure != null:
		_update_figure(d)
		if _figure != null:
			return
	DebugStats.report_cost(&"aldeanos:ligeras", Time.get_ticks_usec() - t0)
	var tier := _tier_for(d)
	if tier != _tier:
		t0 = Time.get_ticks_usec()
		_set_tier(tier)
		DebugStats.report_cost(&"aldeanos:nivel", Time.get_ticks_usec() - t0)
	if _tier == Tier.CROWD:
		return
	if _rig != null:
		_rig.swings_enabled = d < SWING_REACH and AnimationLod.in_view(self, 1.0)
	# Lejos, entero (aún sin sus versiones ligeras) o fundido, sin sombra; de cerca, la da la fundida.
	var far := d > (SHADOW_REACH - SHADOW_MARGIN if _shadow_mode == HumanDetail.Shadows.NONE else SHADOW_REACH)
	var mode := HumanDetail.Shadows.NONE if far else (HumanDetail.Shadows.PROXY if _has_light() and act != Act.DEAD
		else HumanDetail.Shadows.OWN)
	_shadow_scan += 1
	# Se repasa de vez en cuando: el rig puede cambiarle la sombra a una pieza después.
	if mode != _shadow_mode or (mode != HumanDetail.Shadows.OWN and _shadow_scan % SHADOW_RESCAN == 0):
		_set_shadows(mode)


## De cada cuántos fotogramas se anima por ir en un corro.
func _crowd_stride() -> int:
	if act in [Act.CHAT, Act.FIGHT, Act.FLINCH, Act.DEAD]:
		return 1
	return HumanDetail.crowd_stride(_rank, act in [Act.SIT, Act.STAND, Act.SHELTER, Act.TALK])


## Si tiene sus versiones ligeras (aunque se estén rehaciendo).
func _has_light() -> bool:
	return _light == Light.READY or _light == Light.REDOING


## Cómo le toca dibujarse a [d] m de la cámara. Dormido no va de multitud (sus clips no están en la
## textura y se apoya en el lecho con el esqueleto), ni hablando con el jugador.
func _tier_for(d: float) -> Tier:
	if not _has_light() or act == Act.DEAD:
		return Tier.FULL
	if _crowd != null and act != Act.SLEEP and act != Act.CHAT and CrowdClips.has(_anim) \
			and d > (SWING_REACH - TIER_MARGIN if _tier == Tier.CROWD else SWING_REACH):
		return Tier.CROWD
	if d > (SHADOW_REACH - SHADOW_MARGIN if _tier != Tier.FULL else SHADOW_REACH) \
			or (act != Act.CHAT and HumanDetail.crowded(_rank, d, _tier == Tier.MERGED) and not _snowed()):
		return Tier.MERGED
	return Tier.FULL


## Con nieve encima (CharacterSnow, una capa por malla): fundido de cerca se vería perderla.
func _snowed() -> bool:
	for mesh in _merged_for:
		if is_instance_valid(mesh) and mesh.material_overlay != null and mesh.visible:
			return true
	return false


## Pide sus versiones ligeras cuando lleva un rato vestido (el ajuste de la ropa acaba ya en el árbol) y
## las recoge cuando están (HumanMerge las hace en un hilo, de uno en uno).
func _prepare_light() -> void:
	if _rig != null:
		# De multitud el humano está parado (_set_tier), pero el rig aún tiene que recoger el ajuste fino.
		_rig.process_mode = Node.PROCESS_MODE_PAUSABLE if _rig.is_draft() else Node.PROCESS_MODE_INHERIT
	match _light:
		Light.NONE:
			if _rig == null or _rig.is_dressing():
				_light_wait = 0
				return
			_light_wait += 1
			if _light_wait < LIGHT_SETTLE:
				return
			var job := HumanMerge.gather(_model)
			if job.is_empty():
				MeshArrays.forget(_model)
				_light = Light.FAILED
				return
			_merged_for = job.nodes
			_light_draft = _rig.is_draft()
			job.close = not CrowdBody.has_close(CrowdBody.kind_of(resident))
			HumanMerge.request(get_instance_id(), job)
			_light = Light.BUILDING
		Light.READY:
			# Ya con la ropa bien ajustada: otra vez, y mientras se queda con las que tiene.
			if not _light_draft or _rig.is_draft():
				return
			# Fundido, sus mallas están ocultas y no contarían.
			for mesh in _merged_for:
				if is_instance_valid(mesh):
					mesh.visible = true
			var job := HumanMerge.gather(_model)
			_set_tier_meshes()
			_light_draft = false
			if job.is_empty():
				return
			job.close = false
			_merged_next = job.nodes
			HumanMerge.request(get_instance_id(), job)
			_light = Light.REDOING
		Light.REDOING:
			HumanMerge.pump()
			var result: Variant = HumanMerge.take(get_instance_id())
			if result == null:
				return
			MeshArrays.forget(_model)
			_light = Light.READY
			if not (result as Dictionary).is_empty():
				_merged_for = _merged_next
				_wear_light(result)
				_set_shadows(_shadow_mode)
				if _tier == Tier.CROWD:
					_sync_crowd()
		Light.BUILDING:
			HumanMerge.pump()
			var result: Variant = HumanMerge.take(get_instance_id())
			if result == null:
				return
			# Ya nadie las vuelve a leer: fuera la copia de sus mallas que se guardó al hacerlas (MeshArrays).
			MeshArrays.forget(_model)
			if (result as Dictionary).is_empty():
				_light = Light.FAILED
				return
			_wear_light(result)
			_light = Light.READY


## Sus versiones ligeras, las de [result] (HumanMerge.build), en lugar de las que tuviera; ocultas.
func _wear_light(result: Dictionary) -> void:
	if _merged != null:
		HumanMerge.discard(_merged)
	_merged = HumanMerge.merged(result)
	HumanMerge.attach(_merged, _skeleton)
	var body := HumanMerge.crowd(result)
	if body == null:
		return
	_crowd_body = body
	_crowd_body.kind = CrowdBody.kind_of(resident)
	var before := CrowdBody.own(String(resident.get("id", "")))
	if before != null and before.kind == body.kind and before.close != null:
		# La de cerca sigue siendo la buena de su clase, aunque sea del ajuste rápido.
		_crowd_body.close = before.close
	CrowdBody.remember(String(resident.get("id", "")), _crowd_body)
	if _crowd != null:
		_crowd.free()
	_crowd = _crowd_body.figure()
	_crowd.name = "Crowd"
	_crowd.visible = false
	add_child(_crowd)


## Pasa a dibujarse como [tier].
func _set_tier(tier: Tier) -> void:
	var was := _tier
	_tier = tier
	var crowd := tier == Tier.CROWD
	_model.visible = not crowd
	# De multitud el humano entero se para: ni el rig, ni el parpadeo, ni los vaivenes.
	_model.process_mode = Node.PROCESS_MODE_DISABLED if crowd else Node.PROCESS_MODE_INHERIT
	if _crowd != null:
		_crowd.visible = crowd
	if crowd:
		# La textura sigue el clip por donde iba.
		var at := _player.current_animation_position if _player.is_playing() else 0.0
		_clip_started = CrowdClips.time - at / maxf(_anim_speed, 0.01)
		_sync_crowd()
	elif was == Tier.CROWD and _player.is_playing():
		# Y al volver, la animación por donde iba la textura.
		_seek_clip()
	_set_tier_meshes()


## Enseña la malla fundida, las que lleva o la de multitud, según su nivel.
func _set_tier_meshes() -> void:
	var merged := _tier == Tier.MERGED
	if _crowd != null:
		_crowd.visible = _tier == Tier.CROWD
	if _merged != null:
		HumanDetail.show_merged(_merged, _merged_for, merged, _shadow_mode)


## El clip que suena, a su instancia de multitud (y a la prestada).
func _sync_crowd() -> void:
	for figure: Node3D in [_crowd, _figure]:
		if figure != null:
			CrowdBody.clip(figure, CrowdClips.params(_anim, _anim_speed, (CrowdClips.time - _clip_started) * _anim_speed))


## Quién da su sombra: sus piezas (como la tenían), la fundida o nadie.
func _set_shadows(mode: HumanDetail.Shadows) -> void:
	if mode != _shadow_mode:
		HumanDetail.restore_shadows(_shadows)
	_shadow_mode = mode
	if _model == null:
		return
	match mode:
		HumanDetail.Shadows.NONE:
			HumanDetail.cut_shadows(_model, _merged, _shadows)
		HumanDetail.Shadows.PROXY:
			HumanDetail.cut_pieces(_merged_for, _shadows)
	_set_tier_meshes()


func _exit_tree() -> void:
	HumanDetail.leave_rank(self)
	if _light == Light.BUILDING or _light == Light.REDOING:
		HumanMerge.cancel(get_instance_id())


## Lo siguiente, según la hora, el tiempo y si ataca una fiera.
func _decide() -> void:
	var h := village.hour()
	_abort_leg()
	_waiting = false
	_striking = false
	_show_tool(false)
	_drop_partner()
	if village.danger or _scared_left > 0.0:
		if _should_fight():
			_defend()
		else:
			_flee()
		return
	if _is_night(h):
		if act != Act.SLEEP:
			var b: int = resident.home
			_go_to(village.bed_foot(b, resident.bed), b, _sleep)
		else:
			_left = SLEEP_CHECK
		return
	if act == Act.SLEEP:
		_get_up()
	var job: Dictionary = resident.get("job", {})
	var roll := _rng.randf()
	if village.raining:
		# Con lluvia solo se trabaja bajo techo; los demás, a casa.
		if not job.is_empty() and _work_hour(h) and roll < 0.85 and _indoor(village.workplace(job)):
			_go_work(job)
		else:
			_shelter()
	elif not job.is_empty() and _work_hour(h) and roll < 0.85:
		_go_work(job)
	elif village.chilly and not village.snowing and h >= EVENING_HOUR and roll < 0.8:
		# Una tarde de frío: junto a un fuego, el de casa o el de la plaza.
		if roll < 0.4 or not rest.go(-1, Act.SIT, SIT_TIME):
			_shelter()
	elif village.snowing or village.chilly:
		# Con nieve o con frío nadie se sienta fuera: a casa, al hogar, a calentarse a la hoguera o de pie en
		# la plaza.
		var pick := _rng.randf()
		if pick < 0.45:
			_shelter()
		elif pick < 0.75:
			_go_to(village.ring_spot(_rng), -1, func() -> void:
				_forward = _tangent(village.center - _pos, _pos)
				_stand(_rng.randf_range(STAND_TIME.x, STAND_TIME.y) * 2.0))
		elif not _start_talk():
			_go_to(village.plaza_spot(_rng), -1, func() -> void:
				_stand(_rng.randf_range(STAND_TIME.x, STAND_TIME.y)))
	elif h >= LUNCH.x and h < LUNCH.y and roll < 0.8:
		var b: int = resident.home
		# La mitad come dentro, a la mesa o en el banco; los demás, delante de casa.
		if roll < 0.4 and rest.go(b, Act.SIT, SIT_TIME, true):
			return
		var spot := village.front_spot(b, _rng)
		_go_to(spot, -1, func() -> void:
			_forward = _tangent(village.homes[b].out as Vector3, _pos)
			_sit())
	elif _inside >= 0:
		# Sale y se queda delante un rato.
		var b := _inside
		_go_to(village.front_spot(b, _rng), -1, func() -> void:
			_stand(_rng.randf_range(STAND_TIME.x, STAND_TIME.y)))
	elif h >= EVENING_HOUR and roll < 0.7:
		rest.go(-1, Act.SIT, SIT_TIME)
	elif roll < 0.35 and _start_talk():
		pass
	elif roll < 0.6:
		_go_to(village.plaza_spot(_rng), -1, _sit)
	else:
		_go_to(village.plaza_spot(_rng), -1, func() -> void:
			_stand(_rng.randf_range(STAND_TIME.x, STAND_TIME.y)))


static func _is_night(h: float) -> bool:
	return h >= BED_HOUR or h < WAKE_HOUR


static func _work_hour(h: float) -> bool:
	for hours in WORK_HOURS:
		if h >= hours.x and h < hours.y:
			return true
	return false


## A su puesto ([job]: SettlementPopulation "job"), y a trabajar. El guardia, a veces, antes hace la ronda.
func _go_work(job: Dictionary) -> void:
	var work := village.workplace(job)
	var stand: Vector3 = (work.stands as PackedVector3Array)[job.stand]
	var look: Vector3 = (work.looks as PackedVector3Array)[job.stand]
	if StringName(job.kind) == &"guard" and _rng.randf() < PATROL_CHANCE and _patrol(stand, look):
		return
	_go_to(stand, job.building if _indoor(work) else -1, func() -> void: _work(look))


## La ronda: desde el punto de la cerca más cercano a [stand], unos cuantos por dentro de ella en un
## sentido al azar, y de vuelta a su puesto, donde se queda de guardia mirando a [look]. Falso si no hay
## ronda.
func _patrol(stand: Vector3, look: Vector3) -> bool:
	var route := village.patrol()
	if route.size() < 3:
		return false
	var start := 0
	for i in route.size():
		if route[i].distance_to(stand) < route[start].distance_to(stand):
			start = i
	var step := 1 if _rng.randf() < 0.5 else -1
	var points: Array = []
	for k in _rng.randi_range(PATROL_POINTS.x, PATROL_POINTS.y):
		points.append(route[posmod(start + k * step, route.size())])
	points.append(stand)
	var doors: Array = []
	var after: Array = []
	for i in points.size():
		doors.append(-1)
		after.append(-2)
	if _inside >= 0:
		# Sale primero de donde esté.
		var here: Dictionary = village.homes[_inside]
		points = [here.inside, here.outside] + points
		doors = [-1, _inside] + doors
		after = [-2, -1] + after
	_go(points, doors, after, func() -> void: _work(look), WALK_SPEED)
	return true


## Si es de la guardia de la cerca.
func is_guard() -> bool:
	return StringName(resident.get("job", {}).get("kind", &"")) == &"guard"


## Si [creature] sigue viva.
static func _alive(creature: NPCController) -> bool:
	return creature != null and is_instance_valid(creature) and not creature.is_dead


## Le llega un golpe (Hurtbox): se dobla. Solo el de una fiera le quita vida (sin ella muere: _die), y no
## mientras lleva un cuerpo prestado, que no puede caer; si
## se lo ha dado el jugador, el poblado se lo apunta (SettlementVillage.struck) y se asusta: corre a casa, o
## el guardia se revuelve.
func _on_hit(info: DamageInfo, _applied: float) -> void:
	if info.source is NPCController and has_own_body():
		_since_hit = 0.0
	else:
		# hit_received va antes de descontar el golpe: se le devuelve lo que se le va a quitar.
		health.health += info.mitigated
	var by_player := info.source != null and is_instance_valid(info.source) and info.source.is_in_group(&"player")
	if by_player:
		village.struck(self)
		if not is_guard():
			_scared_left = SCARED_TIME
	if act == Act.SLEEP or act == Act.FLINCH:
		if act == Act.SLEEP:
			_decide()
		return
	_abort_leg()
	_drop_partner()
	_waiting = false
	_striking = false
	_hit_left = INF
	act = Act.FLINCH
	_left = FLINCH_TIME
	_play(ANIM_HIT, 1.0, 0.05)


## Sin vida (se la ha quitado una fiera): muere. Cae con su animación (entero, no de multitud), su poblado
## lo apunta (SettlementVillage.died: vuelve a su cama a los SettlementDeaths.RESPAWN_TIME s de juego) y la
## fiera que lo ha matado, si come carne, se lo come (NpcDevouring); si no, se queda como ha caído. En
## cuanto sus restos ocupan su sitio, se va (_gone).
func _die() -> void:
	if act == Act.DEAD:
		return
	_abort_leg()
	_drop_partner()
	_waiting = false
	_striking = false
	_hit_left = INF
	_before_wave = []
	_show_tool(false)
	_hurtbox.set_enabled(false)
	_set_solid(false)
	act = Act.DEAD
	_left = INF
	if _tier != Tier.FULL:
		_set_tier(Tier.FULL)
	_play(ANIM_DOWN, 1.0, 0.15)
	village.died(self)
	var up := (village.frame().basis * _pos).normalized()
	NpcDevouring.begin(self, _skeleton, _model, health.last_attacker as NPCController, -up * GRAVITY,
		StringName(resident.get("sex", &"")) == &"female", _gone)


## Sus restos ya ocupan su sitio: se va (su poblado no lo vuelve a sacar hasta que le toque volver).
func _gone() -> void:
	village.villagers.erase(self)
	queue_free()


## Si planta cara (_defend) en vez de correr a casa: no asustado (por un golpe del jugador) y, la
## guardia, con alguien a quien ir (SettlementVillage.target); los demás, con herramienta, fuera de casa y
## con la fiera a su alcance (_foe).
func _should_fight() -> bool:
	if _scared_left > 0.0 or act == Act.DEAD or health.is_dead:
		return false
	if is_guard():
		return village.target(_pos) != null
	return _inside < 0 and _armed() and _foe() != null


## Si [who] vuelve tras morir (SettlementDeaths.is_back) y aún no ha salido: sale en su cama.
static func _back_from_dead(who: Dictionary, village: SettlementVillage) -> bool:
	return village.deaths != null and village.deaths.is_back(String(who.get("id", "")))


## Si [who], al salir con la alarma ya dada (setup, spawn_point), aparece en su sitio de siempre para pelear
## en vez de escondido en casa: la guardia, si hay a quién ir; quien tiene herramienta, en hora de trabajo, con el
## puesto fuera de casa y una fiera a su alcance desde él (DEFEND_REACH).
static func _spawns_to_fight(who: Dictionary, village: SettlementVillage, h: float) -> bool:
	var job: Dictionary = who.get("job", {})
	if StringName(job.get("kind", &"")) == &"guard":
		return village.target() != null
	if String(job.get("tool", "")) == "" or not _work_hour(h):
		return false
	var work := village.workplace(job)
	if work.get("indoor", StringName(work.get("kind", &"")) == &"bench"):
		return false
	return village.beast_for((work.stands as PackedVector3Array)[job.stand], DEFEND_REACH) != null


## Si tiene una herramienta con la que golpear (su oficio la tiene: hacha, azada, martillo, lanza).
func _armed() -> bool:
	return String(resident.get("job", {}).get("tool", "")) != ""


## A quién va peleando: la guardia, a quien diga el poblado (la fiera o el jugador hostil); los demás, solo
## a la fiera, si la tienen a menos de DEFEND_REACH (el doble si ya pelean) o va a por uno de los suyos.
func _foe() -> Node3D:
	if is_guard():
		return village.target(_pos)
	return village.beast_for(_pos, DEFEND_REACH * (2.0 if act == Act.FIGHT else 1.0))


## Una fiera ataca el poblado, o el jugador con el poblado hostil (SettlementVillage.target): el guardia va
## a por él con la lanza en la mano (_fight), y quien tiene herramienta, a por la fiera si la tiene cerca.
func _defend() -> void:
	_chase = null
	if village.nav != null and _inside >= 0:
		# Primero, por la puerta.
		_go_to(village.homes[_inside].outside, -1, _decide, RUN_SPEED)
		_sallying = true
		_show_tool(true)
		return
	act = Act.FIGHT
	_show_tool(true)
	_fight_cool = _rng.randf_range(0.2, 0.6)
	_hit_left = INF
	_play(ANIM_RUN, RUN_SPEED / RUN_CLIP_SPEED)


## Pelea con la fiera del poblado o con el jugador (_foe): corre hasta tenerlo a tiro, lo encara y le da con
## la lanza o la herramienta; cuando cae o se va, vuelve a lo suyo.
func _fight(delta: float) -> void:
	var target := _foe()
	if target == null:
		_decide()
		return
	var at := village.frame().affine_inverse() * target.global_position
	var to := _tangent_raw(at - _pos, _pos)
	var distance := to.length()
	var reach := FIGHT_REACH + _target_radius(target)
	if village.nav == null or distance <= reach:
		_face(to, delta)
	if _hit_left != INF:
		_hit_left -= delta
		if _hit_left <= 0.0:
			_hit_left = INF
			_land_hit(target, to)
	_fight_cool -= delta
	if distance > reach:
		if _fight_cool <= -0.2 or _anim != ANIM_STRIKE:
			_play(ANIM_RUN, RUN_SPEED / RUN_CLIP_SPEED)
			var heading := to / maxf(distance, 0.001)
			if village.nav != null:
				heading = _chase_heading(at, delta, heading)
				_face(heading, delta)
			var move := heading * minf(RUN_SPEED * delta, distance - reach * 0.8)
			if village.nav != null and _chase.last and not village.nav.is_open(at) \
					and village.nav.kind_at(_pos + move) == SettlementNav.Ground.BLOCKED:
				# Está donde no se llega (en un tejado, dentro de una casa): lo espera abajo.
				_play(ANIM_IDLE)
				return
			var radius := _pos.length()
			_pos = (_pos + move).normalized() * radius
			_probe_left -= delta
			if _probe_left <= 0.0:
				_probe_left = PROBE_INTERVAL
				_follow_ground()
		return
	if _fight_cool <= 0.0:
		var length := _clip_length(ANIM_STRIKE) / FIGHT_STRIKE_SPEED
		_play(ANIM_STRIKE, FIGHT_STRIKE_SPEED, 0.1)
		_hit_left = length * 0.45
		_fight_cool = length + _rng.randf_range(0.3, 0.8)
	elif _anim == ANIM_STRIKE and _fight_cool < _rng.randf_range(0.2, 0.5):
		_play(ANIM_IDLE)


## El radio en el suelo de lo que pelea (una fiera o el jugador).
static func _target_radius(target: Node3D) -> float:
	return _body_radius(target as NPCController) if target is NPCController else PLAYER_RADIUS


## El radio del cuerpo de [creature] en el suelo (m).
static func _body_radius(creature: NPCController) -> float:
	var capsule := creature.collision_shape.shape as CapsuleShape3D if creature.collision_shape != null else null
	if capsule == null:
		return 0.5
	return capsule.radius * creature.collision_shape.global_basis.get_scale().x


## El lanzazo llega: si la fiera o el jugador sigue a tiro (en la dirección [to]), le da.
func _land_hit(target: Node3D, to: Vector3) -> void:
	if to.length() > FIGHT_REACH + _target_radius(target) + 0.6:
		return
	var box: Hurtbox
	var point: Vector3
	if target is NPCController:
		var creature := target as NPCController
		if creature.hurtboxes.is_empty():
			return
		box = creature.hurtboxes[0]
		point = creature.get_lock_point()
	else:
		var combat: Variant = target.get("combat")
		box = combat.get("hurtbox") as Hurtbox if combat != null else null
		if box == null:
			return
		point = target.global_position + village.frame().basis * (_pos.normalized() * PLAYER_HIT_HEIGHT)
	var weapon: ItemData = ItemCatalog.get_item(StringName(resident.get("job", {}).get("tool", &"")))
	var damage := maxf(float(weapon.damage) if weapon != null else 0.0, FIGHT_DAMAGE)
	var dir := (village.frame().basis * to).normalized()
	var info := DamageInfo.create(damage, self, point, dir, damage * 0.6)
	info.kind = weapon.damage_kind if weapon != null else ItemData.DamageKind.PIERCE
	info.knockback = 0.2
	if box.receive(info) > 0.0:
		CombatFx.hit_blood(target, point, dir, info)
		CombatFx.impact(self, point, info.kind, true)


## Si el sitio de trabajo [work] está dentro de su casa (en su suelo, no en el terreno).
func _indoor(work: Dictionary) -> bool:
	return work.get("indoor", StringName(work.kind) == &"bench")


func _stand(time: float) -> void:
	act = Act.STAND
	_left = time
	_play(ANIM_IDLE)


func _sit() -> void:
	act = Act.SIT
	_left = _rng.randf_range(SIT_TIME.x, SIT_TIME.y)
	_play(ANIM_SIT)


## Trabaja en su sitio mirando a [look]: el granjero cava; el leñador y el artesano, a golpes.
func _work(look: Vector3) -> void:
	act = Act.WORK
	_left = _rng.randf_range(WORK_TIME.x, WORK_TIME.y)
	_look_at = look
	_show_tool(true)
	var kind := StringName(resident.job.kind)
	_selling = kind in SettlementWorkplace.SELLERS
	if kind == &"garden":
		_striking = false
		_play(ANIM_DIG)
	elif kind == &"guard":
		# De guardia: de pie con la lanza, mirando fuera.
		_striking = false
		_play(ANIM_IDLE)
	elif _selling:
		# Tras el mostrador: de pie y de vez en cuando pregonando o charlando con quien pasa.
		_striking = false
		_sell_left = _rng.randf_range(SELL_IDLE.x, SELL_IDLE.y)
		_play(ANIM_IDLE)
	else:
		_striking = true
		_strike_left = _rng.randf_range(0.2, 1.0)
		_play(ANIM_IDLE)


## A golpes: el golpe entero y, entre uno y otro, un respiro de pie.
func _strike(delta: float) -> void:
	if _selling:
		_sell_left -= delta
		if _sell_left <= 0.0:
			if _anim == ANIM_TALK:
				_play(ANIM_IDLE)
				_sell_left = _rng.randf_range(SELL_IDLE.x, SELL_IDLE.y)
			else:
				_play(ANIM_TALK)
				_sell_left = _rng.randf_range(SELL_CALL.x, SELL_CALL.y)
		return
	if not _striking:
		return
	_strike_left -= delta
	if _strike_left > 0.0:
		return
	if _anim == ANIM_STRIKE:
		_play(ANIM_IDLE)
		_strike_left = _rng.randf_range(STRIKE_PAUSE.x, STRIKE_PAUSE.y)
	else:
		var speed := BENCH_STRIKE_SPEED if StringName(resident.job.kind) in [&"bench", &"forge"] else 1.0
		_play(ANIM_STRIKE, speed, 0.15)
		_strike_left = _clip_length(ANIM_STRIKE) / speed


## Hacia dónde correr para llegar a quien está en [at] por el plano del poblado; [straight], si ya está al lado.
func _chase_heading(at: Vector3, delta: float, straight: Vector3) -> Vector3:
	_chase_left -= delta
	if _chase == null or _chase.nav != village.nav:
		_chase = SettlementNav.Walk.new(village.nav, _pos, at)
	elif _chase_left <= 0.0 or _tangent_raw(_chase.way - _pos, _pos).length() < ARRIVE_WAY:
		_chase_left = CHASE_INTERVAL
		_chase.follow(_pos, at)
	var heading := _tangent(_chase.way - _pos, _pos)
	return heading if heading != Vector3.ZERO else straight


## Busca pareja y van los dos a encontrarse a medio camino. Falso si no hay nadie libre.
func _start_talk() -> bool:
	var other := village.partner_for(self)
	if other == null:
		return false
	var mid := (_pos + other._pos) * 0.5
	var apart := _tangent(_pos - other._pos, mid)
	if apart == Vector3.ZERO:
		apart = _tangent(_forward, mid)
	if village.nav != null and not (village.nav.is_open(mid - apart * TALK_GAP * 0.5) and village.nav.is_open(mid + apart * TALK_GAP * 0.5)):
		# A medio camino hay una casa: se queda donde está el otro, si ahí caben los dos.
		mid = other._pos + apart * TALK_GAP * 0.5
		if not village.nav.is_open(mid + apart * TALK_GAP * 0.5):
			return false
	_partner = other
	other._partner = self
	other._go_meet(mid - apart * TALK_GAP * 0.5)
	_go_meet(mid + apart * TALK_GAP * 0.5)
	return true


func _go_meet(spot: Vector3) -> void:
	_go_to(spot, -1, func() -> void:
		if _partner_lost():
			_partner = null
			_stand(_rng.randf_range(STAND_TIME.x, STAND_TIME.y))
		elif _partner.act == Act.STAND and _partner._waiting:
			var time := _rng.randf_range(TALK_TIME.x, TALK_TIME.y)
			_partner._talk(time)
			_talk(time)
		else:
			_stand(WAIT_PARTNER)
			_waiting = true)


func _talk(time: float) -> void:
	_waiting = false
	act = Act.TALK
	_left = time
	_play(ANIM_TALK)


func _end_talk() -> void:
	_drop_partner()
	_stand(_rng.randf_range(2.0, 6.0))


func _drop_partner() -> void:
	if _partner != null and is_instance_valid(_partner) and _partner._partner == self:
		_partner._partner = null
	_partner = null


func _partner_lost() -> bool:
	return _partner == null or not is_instance_valid(_partner) or _partner._partner != self


## Lo mira si está de pie y el jugador cerca, y a veces lo saluda (de pie o trabajando).
func _watch_player() -> void:
	_eyeing = false
	var at := village.player_local()
	if not at.is_finite() or village.danger or village.closed():
		return
	var distance := _tangent_raw(at - _pos, _pos).length()
	if distance > GREET or distance < 0.8:
		return
	if _greet_left <= 0.0 and (act == Act.STAND or act == Act.WORK) and _partner == null:
		_greet_left = GREET_COOLDOWN
		_before_wave = [act, _left]
		act = Act.WAVE
		_left = WAVE_TIME
		_striking = false
		_show_tool(false)
		_play(ANIM_WAVE)
	elif act == Act.STAND and distance < FACE_PLAYER:
		_look_at = at
		_eyeing = true


## La marca sobre su cabeza: &"offer" (tiene algo que pedir, «!»), &"ready" (hay que cobrarle uno, «?») o
## &"" (ninguna). La pone SettlementVillage._update_marks.
func set_mark(kind: StringName) -> void:
	if kind == &"":
		if _mark != null:
			_mark.visible = false
		return
	if _mark == null:
		_mark = Label3D.new()
		_mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_mark.fixed_size = true
		_mark.pixel_size = 0.0009
		_mark.font_size = 44
		_mark.outline_size = 12
		_mark.outline_modulate = Color(0.12, 0.07, 0.02)
		_mark.no_depth_test = false
		_mark.visibility_range_end = MARK_RANGE
		_mark.position = Vector3.UP * MARK_HEIGHT
		add_child(_mark)
	_mark.visible = true
	_mark.text = "!" if kind == &"offer" else "?"
	_mark.modulate = Color(1.0, 0.78, 0.25) if kind == &"offer" else Color(0.75, 0.95, 0.55)


## Llama al jugador para pedirle algo: lo saluda (si está de pie o trabajando y sin pareja). Si lo ha hecho.
func call_player() -> bool:
	if village.danger or _partner != null or not (act == Act.STAND or act == Act.WORK):
		return false
	_greet_left = GREET_COOLDOWN
	_before_wave = [act, _left]
	act = Act.WAVE
	_left = WAVE_TIME
	_striking = false
	_show_tool(false)
	_play(ANIM_WAVE)
	var at := village.player_local()
	if at.is_finite():
		_look_at = at
	return true


## Vuelve a lo que hacía antes de saludar.
func _end_wave() -> void:
	var was: Act = _before_wave[0] if not _before_wave.is_empty() else Act.STAND
	var left: float = _before_wave[1] if not _before_wave.is_empty() else STAND_TIME.x
	_before_wave = []
	if was == Act.WORK and not resident.get("job", {}).is_empty():
		_work(_look_at if _look_at != Vector3.ZERO else _pos + _forward)
		_left = maxf(left, BREAK_TIME.x)
	else:
		_stand(maxf(left, 2.0))


## A su casa corriendo, y dentro se queda (HIDE) hasta que pase el peligro.
func _flee() -> void:
	var b: int = resident.home
	_go_to(village.bed_foot(b, resident.bed), b, _hide, RUN_SPEED)


func _hide() -> void:
	act = Act.HIDE
	_left = HIDE_CHECK
	_play(ANIM_IDLE)


## A cubierto del tiempo en su casa, junto al hogar (VillagerRest) o, si no tiene, a los pies de su lecho
## (con lluvia, corriendo: _go_to).
func _shelter() -> void:
	var b: int = resident.home
	if rest.go(b, Act.SHELTER, SHELTER_TIME):
		return
	_go_to(village.bed_foot(b, resident.bed), b, _sheltered)


## Ya en casa: sentado al hogar, como estuviera; o de pie o sentado en el suelo, mirando a la puerta, hasta
## que escampe.
func _sheltered() -> void:
	var b: int = resident.home
	if act == Act.SHELTER and rest.there:
		_left = _rng.randf_range(SHELTER_TIME.x, SHELTER_TIME.y)
		return
	_forward = _tangent(village.homes[b].inside - _pos, _pos)
	act = Act.SHELTER
	_left = _rng.randf_range(SHELTER_TIME.x, SHELTER_TIME.y)
	_play(ANIM_SIT if _rng.randf() < 0.5 else ANIM_IDLE)


## Se acuesta en su lecho; [instant]: ya dormido (al aparecer de noche).
func _sleep(instant := false) -> void:
	var pose := village.bed(resident.home, resident.bed)
	_inside = resident.home
	act = Act.SLEEP
	_left = SLEEP_CHECK
	_pos = pose.origin + pose.origin.normalized() * BED_HEIGHT
	_forward = pose.basis.z
	_grounded = true
	_set_solid(false)
	# Sin mezcla: de los pies del lecho aparece sentado en él (SleepRoutine lleva las animaciones).
	# Fuera del árbol (setup) lo acuesta _ready.
	if is_inside_tree() and _sleep_routine != null:
		_sleep_routine.lie_down(instant)
	_anim = &""
	_bed_fit_left = 0.0
	reset_physics_interpolation()


## Se levanta del lecho: de pie a sus pies.
func _get_up() -> void:
	var b: int = resident.home
	if _sleep_routine != null:
		_sleep_routine.reset()
	_pos = village.bed_foot(b, resident.bed)
	_forward = _tangent(village.homes[b].inside - _pos, _pos)
	_set_solid(true)
	act = Act.STAND
	reset_physics_interpolation()


## Echa a andar hacia [to] (marco del terreno), que está en la casa [building] (o fuera: -1), por las
## puertas que hagan falta, y al llegar hace [then]. Si llueve y hay que pasar por fuera, corriendo.
func _go_to(to: Vector3, building: int, then: Callable, speed := WALK_SPEED) -> void:
	if village.raining and (_inside < 0 or _inside != building):
		speed = maxf(speed, RUN_SPEED)
	var points: Array = []
	var doors: Array = []
	var after: Array = []
	if _inside >= 0 and _inside != building:
		var here: Dictionary = village.homes[_inside]
		points.append_array([here.inside, here.outside])
		doors.append_array([-1, _inside])
		after.append_array([-2, -1])
	if building >= 0 and building != _inside:
		var there: Dictionary = village.homes[building]
		points.append_array([there.outside, there.inside])
		doors.append_array([-1, building])
		after.append_array([-2, building])
	points.append(to)
	doors.append(-1)
	after.append(-2)
	_go(points, doors, after, then, speed)


func _go(points: Array, doors: Array, after: Array, then: Callable, speed: float) -> void:
	act = Act.WALK
	_sallying = false
	_path = PackedVector3Array(points)
	_doors = PackedInt32Array(doors)
	_after = PackedInt32Array(after)
	_step = 0
	_arrive = then
	_speed = speed
	_probe_left = 0.0
	_grounded = false
	if speed > WALK_SPEED:
		_play(ANIM_RUN, speed / RUN_CLIP_SPEED)
	else:
		_play(ANIM_WALK, speed / WALK_CLIP_SPEED)
	_begin_leg()


func _begin_leg() -> void:
	_walk_plan = null
	if _doors[_step] >= 0:
		village.open_door(_doors[_step], self, _pos)
	elif village.nav != null:
		_walk_plan = SettlementNav.Walk.new(village.nav, _pos, _path[_step], _lane)


## Si lo cortan a medio cruzar una puerta, la suelta (que se cierre si nadie más la cruza); y si estaba
## sentado, se levanta (VillagerRest).
func _abort_leg() -> void:
	if act == Act.WALK and _step < _doors.size() and _doors[_step] >= 0:
		village.release_door(_doors[_step], self)
	_doors = PackedInt32Array()
	_arrive = Callable()
	_walk_plan = null
	rest.clear()


func _walk(delta: float) -> void:
	var target := _path[_step] if _walk_plan == null else _walk_plan.way
	var to := _tangent_raw(target - _pos, _pos)
	var distance := to.length()
	if _walk_plan != null and not _walk_plan.last and distance <= ARRIVE_WAY:
		_walk_plan.advance(_pos)
		return
	if distance <= ARRIVE:
		if _doors[_step] >= 0:
			village.release_door(_doors[_step], self)
		if _after[_step] != -2:
			_inside = _after[_step]
		_step += 1
		if _step >= _path.size():
			_grounded = _follow_ground()
			_probe_left = 0.0
			var then := _arrive
			_arrive = Callable()
			_doors = PackedInt32Array()
			if then.is_valid():
				then.call()
			else:
				_stand(STAND_TIME.x)
			return
		_begin_leg()
		return
	var heading := to / distance
	# Fuera y sin cruzar una puerta, se aparta de quien tenga delante.
	if _inside < 0 and _doors[_step] < 0 and distance > AVOID:
		heading = _avoid(heading)
		# Sin meterse en una pared por esquivar.
		if village.nav != null and village.nav.kind_at(_pos + heading * AVOID * 0.5) == SettlementNav.Ground.BLOCKED:
			heading = to / distance
	_face(heading, delta)
	var move := heading * minf(_speed * delta, distance)
	var radius := _pos.length()
	_pos = (_pos + move).normalized() * radius
	_probe_left -= delta
	if _probe_left <= 0.0:
		_probe_left = PROBE_INTERVAL
		_follow_ground()


## [heading] torcido para no chocar con los demás, el jugador o la hoguera que tenga delante.
func _avoid(heading: Vector3) -> Vector3:
	var push := Vector3.ZERO
	var others: Array[Vector3] = []
	for v in village.villagers:
		if v != self and is_instance_valid(v) and v._inside < 0:
			others.append(v._pos)
	var player := village.player_local()
	if player.is_finite():
		others.append(player)
	if village.fire != null:
		others.append(village.center)
	for o in others:
		var away := _tangent_raw(_pos - o, _pos)
		var d := away.length()
		if d >= AVOID or d < 1e-4 or heading.dot(-away) <= 0.0:
			continue
		# De lado, hacia donde ya se aparta.
		var side := heading.cross(_pos.normalized())
		push += side * signf(side.dot(away) + 1e-3) * (AVOID - d) / AVOID
	if push == Vector3.ZERO:
		return heading
	return _tangent(heading + push * 1.5, _pos)


## Quieto fuera: busca el suelo si aún no lo tiene.
func _settle(delta: float) -> void:
	if _grounded or _inside >= 0:
		return
	_probe_left -= delta
	if _probe_left <= 0.0:
		_probe_left = GROUND_RETRY
		_grounded = _follow_ground(GROUND_SEARCH)


## En el lecho, con la pose que se ve (la de las proporciones de su cuerpo): se apoya en él. Cambiando
## de pose (sentarse, echarse, darse la vuelta), a cada una; dormido y quieto, de vez en cuando.
func _on_skeleton_updated() -> void:
	if act != Act.SLEEP or village == null:
		return
	if not _sleep_routine.settling():
		if _bed_fit_left > 0.0:
			return
		_bed_fit_left = BED_FIT_EVERY
	var up := _pos.normalized()
	_pos += up * bed_fit(_model, village.frame().basis * up)
	_pose()


## Lo que hay que subir (m, hacia [up], mundo; negativo: bajar) al humano [model], tumbado, para que
## se apoye en lo que tiene debajo (la colisión del lecho, o el suelo): cada punto de BED_CONTACTS
## (el hueso y lo que sobresale el cuerpo de él) tira un rayo hacia abajo, y manda el que más se hunde.
## 0 si no da con nada. Con la pose ya calculada (Skeleton3D.skeleton_updated).
static func bed_fit(model: Node3D, up: Vector3) -> float:
	var skeleton := model.get_node_or_null("Armature/Skeleton3D") as Skeleton3D
	if skeleton == null or not skeleton.is_inside_tree():
		return 0.0
	var space := skeleton.get_world_3d().direct_space_state
	var lift := -INF
	for bone: StringName in BED_CONTACTS:
		var i := skeleton.find_bone(bone)
		if i < 0:
			continue
		var at := skeleton.global_transform * skeleton.get_bone_global_pose(i).origin
		var query := PhysicsRayQueryParameters3D.create(at + up * BED_FIT_MAX * 2.0, at - up * BED_FIT_MAX * 2.0, 1)
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		lift = maxf(lift, ((hit.position as Vector3) - at).dot(up) + float(BED_CONTACTS[bone]))
	return clampf(lift, -BED_FIT_MAX, BED_FIT_MAX) if lift > -INF else 0.0


## Dónde quedan las caderas del humano [model] en el marco de [body] (de quien cuelga), con la pose que tiene y
## sus proporciones. Las articulaciones las mueve BodyProportions cada fotograma sobre la animación (a quien
## tiene las piernas más cortas, la cadera más abajo), y lo que deja un modificador no queda en la pose que se
## lee aquí; sin sumarlo, los de piernas cortas se sentaban hundidos en el banco (y con los pies en el suelo).
static func hips_in_body(body: Node3D, model: Node3D) -> Vector3:
	var skeleton := model.get_node_or_null("Armature/Skeleton3D") as Skeleton3D
	var bone := skeleton.find_bone(ANIM_HIPS) if skeleton != null else -1
	if bone < 0:
		return Vector3(0.0, 0.55, 0.0)
	var offsets := {}
	for child in skeleton.get_children():
		if child is BodyProportions and (child as BodyProportions).active:
			offsets = (child as BodyProportions).bone_offsets
	var chain: Array[int] = []
	var b := bone
	while b >= 0:
		chain.push_front(b)
		b = skeleton.get_bone_parent(b)
	var pose := Transform3D.IDENTITY
	for k in chain:
		var local := skeleton.get_bone_pose(k)
		local.origin += offsets.get(k, Vector3.ZERO)
		pose = pose * local
	return body.global_transform.affine_inverse() * (skeleton.global_transform * pose.origin)


## Lo pega al suelo (terreno, suelos de las casas): un rayo de arriba abajo, desde [above] m sobre los
## pies. Si no da con nada, otro más largo (FALL_SEARCH): pudo aparecer o andar antes de que llegara
## la colisión del terreno, a la altura del plano, y quedarse en el aire más abajo de lo que mira el
## corto. Sin nada debajo (lejos de la colisión del terreno), sigue a la misma altura: falso.
func _follow_ground(above := PROBE_UP) -> bool:
	if not is_inside_tree():
		return false
	var frame := village.frame()
	var up := _pos.normalized()
	var space := get_world_3d().direct_space_state
	if village.nav != null:
		var at := village.nav.ground_at(space, frame, _pos, above, PROBE_DOWN)
		if not at.is_finite():
			at = village.nav.ground_at(space, frame, _pos, maxf(above, GROUND_SEARCH), FALL_SEARCH)
		if at.is_finite():
			_pos = at
		return at.is_finite()
	var query := PhysicsRayQueryParameters3D.create(frame * (_pos + up * above),
		frame * (_pos - up * PROBE_DOWN), 1)
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		query = PhysicsRayQueryParameters3D.create(frame * (_pos + up * maxf(above, GROUND_SEARCH)),
			frame * (_pos - up * FALL_SEARCH), 1)
		hit = space.intersect_ray(query)
	if hit.is_empty():
		return false
	_pos = frame.affine_inverse() * (hit.position as Vector3)
	return true


func _face(direction: Vector3, delta: float) -> void:
	var want := _tangent(direction, _pos)
	if want == Vector3.ZERO:
		return
	var up := _pos.normalized()
	var angle := _forward.signed_angle_to(want, up)
	_forward = _forward.rotated(up, clampf(angle, -TURN_RATE * delta, TURN_RATE * delta))
	_forward = _tangent(_forward, _pos)


func _pose() -> void:
	if village == null:
		return
	var up := _pos.normalized()
	var forward := _tangent(_forward, _pos)
	if forward == Vector3.ZERO:
		forward = _tangent(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT, _pos)
	_forward = forward
	# Quieto no se vuelve a poner: cada vez avisa a todo lo que cuelga de él.
	var frame := village.frame()
	var local := Transform3D(Basis(up.cross(forward), up, forward), _pos)
	if local == _posed and frame == _posed_frame:
		return
	_posed = local
	_posed_frame = frame
	global_transform = frame * local


func _set_solid(solid: bool) -> void:
	_body.collision_layer = BODY_LAYER if solid else 0


func _show_tool(shown: bool) -> void:
	_tool_shown = shown
	if _tool != null:
		_tool.visible = shown


func _play(anim: StringName, speed := 1.0, blend := BLEND) -> void:
	if _anim == anim and is_equal_approx(_anim_speed, speed):
		return
	_anim = anim
	_anim_speed = speed
	_clip_started = CrowdClips.time
	if _tier == Tier.CROWD or _figure != null:
		_sync_crowd()
	# Fuera del árbol (setup) arranca en _ready; sin su humano todavía, en wear.
	if is_inside_tree() and _player != null:
		_player.play(anim, blend, speed)


## [v] sobre el plano tangente en [at], unitario, o cero.
static func _tangent(v: Vector3, at: Vector3) -> Vector3:
	var t := _tangent_raw(v, at)
	return t.normalized() if t.length_squared() > 1e-10 else Vector3.ZERO


static func _tangent_raw(v: Vector3, at: Vector3) -> Vector3:
	var up := at.normalized()
	return v - up * v.dot(up)
