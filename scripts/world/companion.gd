class_name Companion extends CompanionBody

## Un aldeano que se ha ido con el jugador (SettlementCompanions): lleva el humano que tenía en su
## poblado y anda por el mundo con física, con la gravedad del planeta. Sigue al jugador (andando,
## corriendo o a la carrera según lo lejos que se quede, saltando si algo le corta el paso y rodeando
## paredes y casas por un camino, steer), nada si el agua lo cubre, trepa por donde ha trepado el
## jugador (ClimbRoutes), lo espera donde se le diga o vuelve a casa. Si ni así sale de donde está, o se queda muy atrás, aparece detrás del jugador. Se le habla como
## a un aldeano (VillagerChat).
##
## Lleva cosas en su morral (pack), que el jugador le da y le quita en la charla, y se pone lo que haya
## de ropa, armadura, escudo y arco (CompanionGear). Pelea: va a por lo que ataca al jugador o a él y por
## lo que ha herido el jugador, con la mejor arma que lleve (o la herramienta de su oficio, o los puños),
## de lejos con el arco si tiene flechas, y alza el escudo cuando le van a golpear; las fieras se le
## revuelven (Perception lo sigue viendo). Sin
## vida cae malherido y se levanta al rato; fuera de pelea se recupera poco a poco y come lo asado que
## lleve si le hace falta.
##
## Se le puede decir que se quede a vivir donde está (SETTLE): es un colono de la base del jugador. Hace
## vida allí: de día pasea cerca, al atardecer se sienta junto a una hoguera encendida (Campfire), de
## noche duerme en un petate libre (Bedroll) o, si no lo hay, en el suelo; y defiende la base de lo que
## ataque cerca. En su horario de trabajo hace lo que se le haya mandado (SettlerWork: talar, picar o
## limpiar una zona). Un árbol que le cae encima lo mata (crush), pero casi siempre oye el crujido al
## empezar a caer y se aparta corriendo, o no se mete debajo (_watch_falls). Ver docs/villagers.md.

enum Mode {FOLLOW, WAIT, LEAVE, SETTLE}
## Lo que hace en la base.
enum Chore {STAND, WALK, SIT, SLEEP}

const GROUP := &"companion"
const WallRoute := preload("res://scripts/world/wall_route.gd")
const SettlerLeisure := preload("res://scripts/world/settler_leisure.gd")
const SettlerBonds := preload("res://scripts/world/settler_bonds.gd")
const SettlerWarmth := preload("res://scripts/world/settler_warmth.gd")
const AleBarrel := preload("res://scripts/world/ale_barrel.gd")
## Siguiendo: se para a STOP m del jugador y echa a andar a más de START; a más de JOG_FROM m trota y
## a más de RUN_FROM corre, cada vez más deprisa hasta la carrera (SPRINT_FROM m). Por pasos y no
## subiendo poco a poco: cada animación casa con su velocidad (a ritmo 1, Villager.*_CLIP_SPEED).
const STOP := 2.2
const START := 3.5
const JOG_FROM := 7.0
const RUN_FROM := 10.0
const SPRINT_FROM := 15.0
const WALK_SPEED := 1.4
const JOG_SPEED := 2.4
const RUN_SPEED := 4.0
const SPRINT_SPEED := 8.0
const ACCEL := 12.0
const TURN_RATE := 6.0
## La animación por la velocidad real (m/s): trota por encima de GAITS.x y corre por encima de GAITS.y;
## para volver a la de abajo tiene que bajar GAIT_MARGIN más.
const GAITS := Vector2(2.0, 3.2)
const GAIT_MARGIN := 0.3
const JUMP_SPEED := 5.0
## Su cuerpo (CompanionBody: _wall_ahead, _ledge_ahead): una pared es algo a WALL_HEIGHT m del suelo a
## WALL_REACH m por delante; los bordes los mira hasta su radio más LEDGE_MARGIN m más lo que tarda en
## frenar, en LEDGE_SAMPLES puntos, desde LEDGE_UP m por encima de los pies. Si se para en un borde y no
## hay camino, su trabajo lo da por imposible (SettlerWork.GIVE_UP). Siguiendo, a más de TELEPORT m del
## jugador aparece detrás de él.
const WALL_HEIGHT := 1.3
const WALL_REACH := 0.6
const LEDGE_MARGIN := 0.35
const LEDGE_UP := 1.0
const LEDGE_SAMPLES: Array[float] = [0.4, 0.7, 1.0]
const TELEPORT := 50.0
## Dónde aparece: a esto (m) del jugador, por detrás, o girando estos grados si ahí no cabe.
const BEHIND := 2.5
const TELEPORT_ANGLES: Array[float] = [0.0, 45.0, -45.0, 90.0, -90.0, 135.0, -135.0, 180.0]
## A más de esto (m) del jugador no se mueve ni cae: por allí el terreno no tiene colisión.
const FREEZE := 120.0
## A bordo (_kept): no se baja del barco por su cuenta (ni peleando, ni siguiendo al jugador, ni
## apareciendo a su lado); solo si una orden del jugador lo manda fuera (_let_off). No pisa donde, a su
## radio más DECK_MARGIN m (y DECK_SECOND m más allá: tras la borda está el agua) más lo que tarda en
## frenar, no haya cubierta de ese barco entre DECK_UP m por encima de los pies y CompanionBody.DECK_DROP
## m por debajo.
## Peleando cuerpo a cuerpo solo va a por lo que está a DECK_REACH m del casco (lo que trepa por él); con
## el arco, a todo.
const DECK_MARGIN := 0.35
const DECK_SECOND := 0.5
const DECK_UP := 1.2
const DECK_REACH := 1.5
## Esperando, se sienta al rato (s).
const SIT_AFTER := 25.0
## Quieto no se queda mirando al jugador: solo hablando con él, al echar a andar tras él y, a menos de
## FACE_PLAYER m, un momento al darle una orden (CompanionBody._glance).
const FACE_PLAYER := 6.0
## Volviendo a casa: se va del todo a más de LEAVE_GONE m del jugador o a los LEAVE_TIME s.
const LEAVE_GONE := 35.0
const LEAVE_TIME := 45.0
## Lo que aguanta, los huecos de su morral y lo que cuenta la protección de su ropa (no la lleva por
## partes, como el jugador: se suma toda).
const MAX_HEALTH := 100.0
const PACK_SLOTS := 12
const ARMOR_SHARE := 0.4
## Pelea con lo que ataca al jugador o a él a menos de ENGAGE m del jugador (esperando, de sí mismo), y
## con lo que el jugador ha herido; lo deja si se aleja más de LEASH m. Se mira cada SCAN_INTERVAL s.
const ENGAGE := 20.0
const LEASH := 30.0
const SCAN_INTERVAL := 0.3
## Golpea al DAMAGE_SCALE de lo que haría el jugador con lo mismo (sin arma, FIST_DAMAGE; nunca menos),
## a ATTACK_SPEED del ritmo del golpe del jugador (MeleeMoveset) y con un respiro de ATTACK_PAUSE s entre
## golpe y golpe. Llega a la fiera con el brazo y lo que mide el arma (ARM más reach).
const DAMAGE_SCALE := 0.8
const FIST_DAMAGE := 6.0
const ARM := 0.45
const ATTACK_SPEED := 1.3
const ATTACK_PAUSE := Vector2(0.4, 1.1)
## El arma se ve mientras pelea y hasta ARMED_TIME s después.
const ARMED_TIME := 5.0
## Lo que dura el respingo al encajar un golpe (s; a mitad de golpe no se inmuta).
const FLINCH_TIME := 0.45
## Sin vida, el que va con el jugador cae malherido: se levanta a los DOWN_TIME s con RISE_HEALTH de su vida,
## salvo que la fiera que lo ha tumbado lo remate (_finisher): sigue viva, a menos de FINISH_REACH m y sin
## huir; si además no pelea con nadie más, no espera al final, solo FINISH_AFTER s. El colono en la base
## muere sin más (_die).
const DOWN_TIME := 15.0
const RISE_HEALTH := 0.4
const FINISH_REACH := 12.0
const FINISH_AFTER := 3.0
## Siguiendo al jugador a menos de esto (m), las fieras lo oyen y lo ven como a él (get_noise).
const STEALTH_REACH := 25.0
## Fuera de pelea, a los REGEN_AFTER s del último golpe recupera REGEN por segundo; y por debajo de
## EAT_BELOW de su vida come, cada EAT_EVERY s, algo de lo que lleva: lo asado cura HEAL_FOOD, un remedio
## HEAL_REMEDY.
const REGEN_AFTER := 8.0
const REGEN := 0.5
const EAT_BELOW := 0.5
const EAT_EVERY := 6.0
const HEAL_FOOD := 25.0
const HEAL_REMEDY := 40.0
## Viviendo en la base: sus petates y hogueras son los que hay a menos de BASE_RADIUS m del sitio que se
## le dio; de día pasea a menos de ROAM m de donde duerme (living_position) y al atardecer se sienta alrededor de la hoguera (a
## FIRE_RING m). Llega a un sitio a menos de ARRIVE m. Pelea con lo que ataca a menos de DEFEND m de la
## base.
const BASE_RADIUS := 40.0
## Comer y beber (SettlerMeals.trip): llega al comedero o al bebedero a menos de MEAL_REACH m, se rinde a
## los MEAL_GIVE_UP s y se queda MEAL_TIME s de pie junto a él.
const MEAL_REACH := 1.3
const MEAL_GIVE_UP := 60.0
const MEAL_TIME := 6.0
const ROAM := 10.0
const FIRE_RING := Vector2(1.6, 2.4)
const ARRIVE := 0.6
const DEFEND := 25.0
## Caminos (CompanionBody.steer): llega a cada punto a menos de WAYPOINT m y mira si tiene una pared
## delante a las alturas de WALL_LOOK_HEIGHTS (rodillas y cabeza). Abre las puertas cerradas a menos de
## DOOR_OPEN m por las que pasa y las cierra al quedar a más de DOOR_CLOSE m.
const WAYPOINT := 0.6
## Para entrar centrado en el postigo de un metro.
const WALL_WAYPOINT := 0.22
const WALL_LOOK_HEIGHTS: Array[float] = [0.4, 1.5]
const DOOR_OPEN := 1.6
const DOOR_CLOSE := 2.5
## Muerto: si sus restos no llegan a montarse (NpcDevouring), se queda en el suelo GONE_TIME s y se va.
const GONE_TIME := 60.0
## Arrastrado al fondo (drag_under): lo que tarda en irse y lo deprisa que se hunde (m/s), forcejeando
## de lado a lado SINK_THRASH m.
const SINK_TIME := 2.2
const SINK_SPEED := 1.6
const SINK_THRASH := 0.25
## En formación (SettlementCompanions.slot_of): echa a andar a más de SLOT_START m de su hueco y se para a
## menos de SLOT_STOP con el jugador quieto. Va al paso del jugador y, si se queda atrás, más deprisa
## (SLOT_GAIN por metro; al menos al trote a más de SLOT_JOG m y corriendo a más de SLOT_RUN, hasta la
## carrera a SLOT_SPRINT). Si en
## SLOT_GIVE_UP s no se acerca al hueco (cae dentro de una pared) estando a menos de SLOT_NEAR m del
## jugador, se queda donde está hasta que el hueco se mueva SLOT_MOVED m. Se aparta de otro del grupo a
## menos de APART m.
const SLOT_START := 1.2
const SLOT_STOP := 0.5
const SLOT_JOG := 3.0
const SLOT_RUN := 6.0
const SLOT_SPRINT := 12.0
## Fuera de su hueco va al paso del jugador más SLOT_GAIN m/s por cada metro que le falta.
const SLOT_GAIN := 1.2
const SLOT_GIVE_UP := 1.5
const SLOT_NEAR := 7.0
const SLOT_MOVED := 1.5
## Yendo a su hueco a menos de esto (m/s), se queda quieto (ver _follow).
const SLOT_IDLE := 0.25
const APART := 0.9
## A la orden: a por la fiera que se le marca hasta ORDER_LEASH m del jugador; en retirada no pelea
## RETREAT_TIME s y vuelve corriendo.
const ORDER_LEASH := 60.0
const RETREAT_TIME := 12.0
## Mandado a su base desde lejos (homing): va derecho a ella, trotando, hasta quedar a HOME_NEAR m; fuera
## de la vista del jugador (FREEZE) llega cuando habría llegado andando.
const HOME_NEAR := 12.0
## Ir por donde pasó el jugador (_known_way): si por ahí no avanza, busca otro camino durante TRAIL_REST s;
## y solo hacia un sitio a menos de TRAIL_NEAR m del jugador (él o su hueco en la formación).
const TRAIL_REST := 8.0
const TRAIL_NEAR := 12.0
## Llamado por la campana (muster): lo que espera allí (s) y lo que se le da de más para llegar (s).
const MUSTER_STAY := 90.0
## Lo que se queda sentado en el banco de la iglesia (s), y a cuánto (m) del asiento deja de andar y se
## sienta (como en una bancada).
const PEW_STAY := 120.0
const PEW_TAKE := 1.2
## A cuánto (m) de delante de la puerta y de justo dentro (los dos últimos puntos de ChurchSeat.route_from)
## los da por pasados: por un hueco de una celda, desviado más de esto da en la jamba.
const DOOR_TAKE := 0.35
## Atascado (s) de camino a la iglesia (sin avanzar, ni por un camino de GroundPath): aparece delante de la puerta.
const PEW_STUCK := 10.0
## Lo que tiene de más para llegar a su sitio en la iglesia (s): la vuelta hasta la puerta.
const PEW_SPARE := 60.0
const MUSTER_SPARE := 30.0
const ANIM_HIT := &"combat/hit_react"
const ANIM_DOWN := &"combat/death"
## Un árbol que cae (FallingTree.HAZARD, mientras cae; _watch_falls): se da cuenta seguro (HEAR_SURE_CHANCE) a menos de HEAR_SURE m
## del tocón, y cada vez menos hasta HEAR_RANGE m; dormido, la mitad. Si está en su camino (a menos de
## su anchura más FLEE_MARGIN m del tronco, y no detrás del tocón), tras FLEE_REACT s lo deja todo (el
## golpe a medias, la pelea) y sale ya a la carrera por lo más corto: de lado o detrás del tocón, hasta
## quedar FLEE_EXTRA m fuera; si en FLEE_TIME s no lo ha conseguido, lo deja. Un árbol tarda de 2,3 s
## (6 m) a 3,4 s (15 m) en caer: no hay tiempo para más.
const HEAR_SURE := 20.0
const HEAR_RANGE := 50.0
const HEAR_SURE_CHANCE := 0.95
const FLEE_MARGIN := 0.6
const FLEE_EXTRA := 0.8
const FLEE_REACT := Vector2(0.15, 0.45)
const FLEE_TIME := 5.0
## Dónde estará dentro de esto (s), andando como anda: si va a meterse en su camino, se para fuera.
const LOOK_AHEAD := 0.8
## En una bancada (RowingBench): va hasta ella y se sienta a menos de SEAT_REACH m; si en BOARD_TIME s
## no llega (un barco en el agua, sin camino), aparece sentado. Sentarse es la del trono (sentarse al
## revés para levantarse no hace falta: aparece de pie delante). Remando, ANIM_ROW si existe, a la
## par de su remo (BoatOars.phase, más ROW_PHASE de desfase).
const SEAT_REACH := 1.2
const BOARD_TIME := 12.0
## A un sitio (go_to): llega a menos de GOTO_REACH m (en el plano) y se queda esperando allí. Si no
## llega en lo que tardaría al trote, más GOTO_SPARE s, se queda donde esté. Fuera de la vista del
## jugador (FREEZE), aparece allí.
const GOTO_REACH := 0.6
const GOTO_SPARE := 15.0
const ANIM_SIT_DOWN := &"village/throne_sit"
const ANIM_SEATED := &"village/throne_idle"
const ANIM_ROW := &"village/row"
const ROW_PHASE := 0.0
const RowingPoseScript = preload("res://scripts/world/rowing_pose.gd")
const HIPS := &"mixamorig_Hips"
## Al cargar: lo que espera a que aparezca su bancada (los barcos se recrean al cargar).
const PENDING_BENCH_TIME := 5.0
## Si al soltarlo su cápsula queda metida en algo, lo sube lo primero de estas alturas (m) en que cabe.
const UNBURY_LIFTS: Array[float] = [0.25, 0.5, 0.8, 1.2, 1.7]
## Nadar: se pone a nadar con los pies a más de SWIM_DEPTH m bajo la superficie (como el jugador,
## PlayerController.swimming_offset) y deja de nadar cuando hace pie: con el fondo a menos de SWIM_LEAVE
## m bajo la superficie (o fuera del agua). Flota con la cabeza fuera: con los pies a SWIM_FLOAT_MOVE m
## nadando (la cabeza de swimming va a 0,9 m de los pies, tumbada) y a SWIM_FLOAT_IDLE quieto (la de
## swimming_idle, a 1,55 m, de pie). Nada a SWIM_SPEED m/s y, si se queda atrás o va a pelear, a
## SWIM_FAST. En el agua no golpea ni dispara.
const SWIM_DEPTH := 1.45
const SWIM_LEAVE := 1.25
const SWIM_FLOAT_MOVE := 0.8
const SWIM_FLOAT_IDLE := 1.4
const SWIM_SPEED := 2.5
const SWIM_FAST := 3.2
const ANIM_SWIM := &"swimming"
const ANIM_SWIM_IDLE := &"swimming_idle"
## Arco (CompanionGear.bow, con flechas en el morral): dispara a lo que está a más de BOW_MIN m y a
## menos de BOW_RANGE (más lejos, se acerca); si se le echa encima a menos de BOW_CLOSE mientras tensa,
## lo deja y pelea con la mano. Tensa con bow_draw (a BOW_DRAW_SPEED), aguanta BOW_HOLD s, suelta con
## bow_recoil y respira BOW_PAUSE s. Apunta adelantándose a la fiera y a la caída de la flecha, con
## BOW_SPREAD grados de error.
const BOW_MIN := 6.0
const BOW_CLOSE := 3.0
const BOW_RANGE := 35.0
const BOW_DRAW_SPEED := 1.0
const BOW_HOLD := Vector2(0.15, 0.5)
const BOW_PAUSE := Vector2(0.5, 1.2)
const BOW_SPREAD := 1.5
const ANIM_BOW_DRAW := &"combat/bow_draw"
const ANIM_BOW_RECOIL := &"combat/bow_recoil"
## Escudo (CompanionGear.shield): cuando la fiera con la que pelea va a por él y empieza un golpe a menos
## de su alcance más GUARD_RANGE m, lo alza tras GUARD_REACT s (una vez de cada GUARD_MISS no se da
## cuenta) y lo baja GUARD_DROP s después de que acabe. Con el escudo alzado no golpea.
const GUARD_RANGE := 2.5
const GUARD_REACT := Vector2(0.08, 0.3)
const GUARD_MISS := 0.2
const GUARD_DROP := 0.35
const GUARD_RAISE_SPEED := 1.4
const GUARD_HIT_SPEED := 1.3
const ANIM_SHIELD_RAISE := &"combat/shield_block"
## Con un arma a dos manos que para (ItemData.guard_reduction: el espadón, el hacha grande, la maza),
## sin escudo, se cubre con ella igual: la alza con la guardia del espadón.
const ANIM_WEAPON_GUARD := &"combat/greatsword_block_idle"
## Sin con qué parar (una mano sin escudo, una herramienta, los puños), esquiva: al ver venir el golpe
## (como al alzar el escudo: tras GUARD_REACT s, y una vez de cada DODGE_MISS no se da cuenta) da un paso
## atrás, como el del jugador (BodyMotion.BACKSTEP en su CombatPose, PlayerCombat.BACKSTEP_*), hacia
## atrás o en diagonal (hasta DODGE_SIDE grados), sin dejar de mirarla y sin que le den en sus primeras
## décimas. Gasta DODGE_COST de aguante (sin él, no esquiva) y no vuelve a esquivar hasta DODGE_COOL s.
const DODGE_MISS := 0.3
const DODGE_SIDE := 40.0
const DODGE_COST := 10.0
const DODGE_COOL := 1.0
const ANIM_SHIELD_HOLD := &"combat/shield_block_idle"
const ANIM_SHIELD_HIT := &"combat/shield_block_hit"
## Trepar detrás del jugador (ClimbRoutes): busca ruta cada ROUTE_SCAN s; llega a su pie a menos de
## ROUTE_FOOT m (si en ROUTE_GIVE_UP s no llega, la deja) y espera allí su turno. Trepa por los puntos de
## la ruta a CLIMB_SPEED m/s, sin colisión, con climb_up o climb_down al ritmo que casa sus manos con
## la pared (ClimbController.UP_CLIP_SPEED), y corona con climb_top (a TOP_SPEED) hasta donde acabó de pie
## el jugador. climb_top acaba de pie en su origen y empieza colgado: su cadera, medida en el esqueleto,
## por TOP_HIPS (instante, cadera en su marco); el cuerpo corona desde donde su cadera casa con la suya
## (CLIMB_HIPS m sobre los pies, trepando) y llega de pie a TOP_SETTLE s.
const ROUTE_SCAN := 0.5
const ROUTE_FOOT := 0.9
const ROUTE_GIVE_UP := 30.0
const CLIMB_SPEED := 0.9
const CLIMB_HIPS := 1.1
const TOP_SPEED := 1.0
const TOP_SETTLE := 3.2
const TOP_HIPS: Array[Vector4] = [Vector4(0.0, 0.10, -0.68, -1.46), Vector4(0.8, -0.11, -0.26, -1.42),
	Vector4(1.6, 0.01, 0.36, -1.30), Vector4(2.4, -0.07, 0.98, -0.79), Vector4(3.2, -0.01, 1.0, -0.04),
	Vector4(4.0, 0.0, 0.99, 0.0)]
const ANIM_CLIMB_UP := &"combat/climb_up"
const ANIM_CLIMB_DOWN := &"combat/climb_down"
const ANIM_CLIMB_TOP := &"combat/climb_top"

## SettlementPopulation.residents: "id", "name", "sex", "job"...
var resident: Dictionary
## Su poblado (índice en el campo de poblados), su nombre y la confianza (la de SettlementManager).
var village := -1
var village_name := ""
var relations: SettlementRelations
var mode := Mode.FOLLOW
## Viviendo en la base: su sitio, en el marco del terreno (Vector3.INF si no).
var base := Vector3.INF
## Lo que lleva (se guarda con él) y su vida (la buscan las fieras y los golpes por su nombre).
var pack: Inventory
## El morral, con el nombre con el que la tala y la picada dan lo que sacan (DroppedItem.give).
var inventory: Inventory
var health: HealthComponent
## Lo que hace en su horario de trabajo (viviendo en la base), y su hambre (allí come de los cofres).
var work: SettlerWork
var meals: SettlerMeals
## Lo que hace en su rato libre.
var leisure: SettlerLeisure
## A quién conoce de la base (viaja con él) y el frío que pasa.
var bonds := SettlerBonds.new()
var warmth: SettlerWarmth
## El petate que ha hecho suyo (entity_id), o "": duerme siempre en él mientras esté.
var bed_id := ""
## Hasta dónde va (m, desde lo que guarda) a por la fiera que se le marca: el cazador, hasta más allá
## de su zona.
var order_leash := ORDER_LEASH
## La base y el trabajo (SettlerWork.save_data) que dejó al irse con el jugador: a ellos vuelve
## (return_to_base). Vector3.INF si no vivía en ninguna.
var return_base := Vector3.INF
var return_work := {}
## Muerto (_die): no se guarda y se va en cuanto sus restos ocupan su sitio. El que va con el jugador se pierde;
## el colono vuelve a la base al rato (SettlementCompanions: is_settler).
var dead := false
var _gone_left := 0.0
## Hundiéndose (drag_under): lo que le queda (s).
var _sink_left := 0.0
## La fiera que lo ha tumbado (malherido) y cuánto lleva en el suelo (s).
var _downed_by: NPCController
var _down_for := 0.0

## El centro de su poblado, en el marco del terreno (hacia donde vuelve).
var _home := Vector3.ZERO
var _model: Node3D
var _rig: CharacterAppearanceRig
## Lo que se anima y cómo se dibuja según dónde lo ve la cámara.
var detail: HumanDetail
var _anim_player: AnimationPlayer
var _anim := &""
## 0 anda, 1 trota, 2 corre.
var _gait := 0
var _idle := 0.0
var _leave_time := 0.0
var _chatting := false
var _say_left := 0.0
var _rng := RandomNumberGenerator.new()
var _hurtbox: Hurtbox
## Con lo que pelea (null: los puños), lo que tiene en la mano y lo que le queda a la vista.
var _weapon: ItemData
var _tool: Node3D
var _armed_left := 0.0
## La fiera con la que pelea, o null.
var _target: NPCController
var _scan_left := 0.0
## El golpe: lo que le queda a la animación, cuándo llega (s, −1 ya ha llegado) y el respiro.
var _attack_left := 0.0
var _hit_at := -1.0
var _pause_left := 0.0
var _flinch_left := 0.0
## Malherido: lo que le queda en el suelo.
var _down_left := 0.0
## Paralizado por una mirada (Wraith): lo que le queda, y quien le mira.
var _transfix_left := 0.0
var _transfix_from: Node3D
var _since_hit := INF
var _eat_left := 0.0
var _shape: CollisionShape3D
## En la base: lo que hace, lo que le queda, adónde va andando (marco del terreno) y qué hará al llegar,
## hacia dónde mira sentado (la hoguera, marco del terreno) y su petate.
var _chore := Chore.STAND
var _chore_left := 0.0
## Lo que lleva yendo al comedero o al bebedero (s); 0 si no va.
var _meal_time := 0.0
## Lo que le queda de pie junto al comedero o al bebedero tras comer o beber (s).
var _meal_left := 0.0
var _spot := Vector3.ZERO
var _then := Chore.STAND
var _look := Vector3.INF
var _bed: Bedroll
## Acostarse, dormir y levantarse (las animaciones encadenadas); y lo que falta para volver a apoyarse
## en el petate, dormido y quieto (s).
var _sleep_routine: SleepRoutine
var _bed_fit_left := 0.0
## Las puertas que ha abierto yendo por un camino (steer).
var _opened_doors: Array[WoodenDoor] = []
var _door_check := 0
## El viaje completo se conserva aunque GroundPath tenga que rodear algo entre dos puntos.
var _wall_route := PackedVector3Array()
var _wall_dest := Vector3.INF
var _wall_step := 0
var _wall_retried := false
## A la orden: la fiera se la ha marcado el jugador (order_attack), y lo que le queda de retirada (s).
var _ordered := false
var _retreat_left := 0.0
## En formación: lo más cerca que ha llegado de su hueco, lo que le queda para darlo por imposible y el
## hueco (marco del terreno) que dejó por imposible.
var _slot_best := INF
var _slot_left := SLOT_GIVE_UP
var _slot_held := Vector3.INF
## De vuelta a su base (return_to_base) y lo que lleva andado (s) fuera de la vista del jugador.
var homing := false
var _travel := 0.0
## Llamado por la campana (TowerBell, muster): adónde acude (marco del terreno, o INF), hacia dónde mira
## al llegar (la campana, marco del terreno), lo que le queda (s) y si ya ha llegado.
var _muster := Vector3.INF
var _muster_look := Vector3.INF
var _muster_left := 0.0
var _mustered := false
## El sitio en el banco de la iglesia que le ha tocado al acudir a la campana (null: espera fuera), y
## por dónde rodea la iglesia hasta su puerta (en el marco del terreno).
var _pew: ChurchSeat
var _pew_route: Array[Vector3] = []

# --- En una bancada ---
## La bancada en la que se sienta o a la que va (RowingBench); _on_bench mientras la tenga.
var bench: RowingBench
var _on_bench := false
## Se ha sentado a descansar (SettlerLeisure), no por una orden: se levanta en cuanto le toque otra cosa.
var _lounging := false
var _seated := false
var _board_left := 0.0
## Sentado: su cuerpo en el marco de la bancada; sentándose, de dónde viene y cuánto lleva.
var _seat_pose := Transform3D.IDENTITY
var _rowing_pose: RowingPoseScript
var _stand_pose := Transform3D.IDENTITY
var _sit_time := -1.0
var _sit_length := 0.0
## Al cargar: el entity_id de la bancada en la que iba sentado, hasta encontrarla.
var _pending_bench := ""
var _pending_left := 0.0

# --- Apartarse de un árbol que cae ---
## Adónde corre (marco del terreno), o INF; lo que tarda en reaccionar y lo que le queda para llegar.
var _flee := Vector3.INF
var _flee_wait := 0.0
var _flee_left := 0.0
## Si se ha dado cuenta de cada árbol que cae (instance_id -> bool: se decide una vez por árbol).
var _heard := {}
## El árbol que espera a que caiga, parado fuera de su camino (iba a meterse), o null.
var _hold_for: FallingTree

# --- A un sitio ---
## Lo que le queda para llegar a _goto (s).
var _goto_left := 0.0

# --- Equipo y pelea ---
## Lo que lleva puesto del morral: ropa, armadura, escudo y arco.
var gear: CompanionGear
## Si va por un encargo (SettlementQuests, QuestDirector): el perdido al que se lleva a casa o el que se
## escolta al poblado vecino. Es el "id" de quien lo pidió (el encargo es suyo), o "". No ocupa sitio en el
## grupo, no se le manda trabajar ni quedarse en la base: solo seguir o esperar.
var ward := ""
## Si el camino que lleva es el rastro del jugador, y hasta cuándo no vale (Time.get_ticks_msec).
var _on_trail := false
var _trail_rest := 0
## Brazos por código sobre su animación, como los del jugador (CombatPose, combat_pose()): el arco
## (BowAnimRig: el arco en el puño, la cuerda en los dedos y la flecha, sobre bow_draw y bow_recoil) y la
## caña del pescador (FishingPose, que lleva SettlerFish). Se crea la primera vez que hace falta.
var pose: CombatPose
var _aim := 0.0
## Con el arco fuera; tensándolo, lo que le queda para soltar (s; −1 si no tensa).
var _bow_out := false
var _draw_left := -1.0
## Escudo: alzado; lo que le falta para alzarlo (s; −1 si no va a alzarlo); lo que le queda alzado
## sin peligro; y si ya ha decidido qué hacer con el golpe que viene.
var _guard_up := false
var _guard_wait := -1.0
var _guard_calm := 0.0
var _guard_seen := false
## Esquivando: el tiempo que lleva (s, −1 si no), hacia dónde (mundo), lo que le falta para hacerlo tras
## verlo venir (−1 si nada) y para poder volver a esquivar.
var _dodge_t := -1.0
var _dodge_dir := Vector3.ZERO
var _dodge_wait := -1.0
var _dodge_cool := 0.0

# --- Trepar detrás del jugador ---
## La ruta por la que va a subir (ClimbRoutes) o {}; lo que le queda para llegar a su pie y para volver
## a buscar.
var _route := {}
var _route_left := 0.0
var _route_scan := 0.0
## Trepando (sin colisión): por qué punto de la ruta va; coronando, el instante de climb_top, el marco
## del clip al empezar (mundo) y dónde acaba de pie.
var _climbing := false
var _climb_i := 0
var _topping := false
var _top_t := 0.0
var _top_t0 := 0.0
var _top_from := Vector3.ZERO
var _top_basis := Basis.IDENTITY
var _top_stand := Vector3.ZERO


## [who]: su vecino (SettlementPopulation.residents) del poblado [v] ([v_name]); [model]: su humano
## vestido (Villager.build_model o el del aldeano); [home]: el centro del poblado en el marco del
## terreno [terrain].
func setup(who: Dictionary, v: int, v_name: String, trust: SettlementRelations, model: Node3D,
		terrain: Node3D, player: Node3D, home: Vector3) -> void:
	resident = who
	village = v
	village_name = v_name
	relations = trust
	_terrain = terrain
	_player = player
	_home = home
	name = "Companion_%s" % String(who.get("id", "")).replace(":", "_")
	add_to_group(GROUP)
	collision_layer = Villager.BODY_LAYER
	collision_mask = PhysicsLayers.WORLD
	floor_max_angle = deg_to_rad(50.0)
	floor_snap_length = 0.4
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = Villager.BODY_RADIUS
	capsule.height = Villager.BODY_HEIGHT
	shape.shape = capsule
	shape.position = Vector3(0.0, Villager.BODY_HEIGHT * 0.5, 0.0)
	add_child(shape)
	_shape = shape
	_model = model
	_model.transform = Transform3D.IDENTITY
	add_child(_model)
	_anim_player = _model.get_node("AnimationPlayer") as AnimationPlayer
	detail = HumanDetail.new(self, _model)
	# Los golpes, el respingo y la caída, los del jugador.
	if not _anim_player.has_animation_library(&"combat") and ResourceLoader.exists(PlayerCombat.COMBAT_LIBRARY):
		_anim_player.add_animation_library(&"combat", load(PlayerCombat.COMBAT_LIBRARY))
	# Trabajos agachados (despiezar), empalmados de los del jugador.
	AnimSplice.attach(_anim_player, _model.get_node("Armature/Skeleton3D") as Skeleton3D)
	_tool = _model.get_node_or_null("Armature/Skeleton3D/ToolHand/Grip/Tool") as Node3D
	(_model.get_node("Armature/Skeleton3D") as Skeleton3D).skeleton_updated.connect(_on_skeleton_updated)
	_rig = _model.get_node_or_null("AppearanceRig") as CharacterAppearanceRig
	_sleep_routine = SleepRoutine.new(_anim_player, hash([who.get("look", 0), "sleep"]), _rig)
	if _tool != null:
		_tool.visible = false
	_rng.seed = hash([who.get("look", 0), "companion"])
	gear = CompanionGear.new(self, _model, who.get("outfit", []))
	gear.before_change = detail.undo_merge
	gear.guard.blocked.connect(_on_guard_blocked)
	gear.guard.broken.connect(_on_guard_broken)
	health = HealthComponent.new()
	health.name = "HealthComponent"
	health.max_health = MAX_HEALTH
	health.guard = gear.guard
	health.hit_received.connect(_on_hit)
	health.died.connect(_on_down)
	add_child(health)
	_apply_armor()
	_hurtbox = Hurtbox.attach(self, self, capsule, shape.transform, &"body")
	_hurtbox.health = health
	pack = Inventory.new(PACK_SLOTS)
	pack.name = "Pack"
	add_child(pack)
	pack.inventory_changed.connect(_on_pack_changed)
	inventory = pack
	meals = SettlerMeals.new(self)
	work = SettlerWork.new(self)
	leisure = SettlerLeisure.new(self)
	warmth = SettlerWarmth.new(self)
	# La herramienta que ya trae en la mano (build_model) es la de su oficio.
	_weapon = _job_tool() if _tool != null else null
	refresh_weapon()


## Si aún se le está ajustando la ropa (en otros hilos).
func is_dressing() -> bool:
	return _rig != null and _rig.is_dressing()


## Su ropa ya ajustada, para otro modelo suyo (Villager.build_model).
func fitted_clothes() -> Dictionary:
	return _rig.share_fits() if _rig != null else {}


## Su cuerpo, para CompanionBody.
func _init() -> void:
	_accel = ACCEL
	_turn_rate = TURN_RATE
	_body_reach = Villager.BODY_RADIUS
	_ledge_margin = LEDGE_MARGIN
	_ledge_up = LEDGE_UP
	_ledge_samples = LEDGE_SAMPLES
	_wall_height = WALL_HEIGHT
	_wall_reach = WALL_REACH
	_wall_look_heights = WALL_LOOK_HEIGHTS
	_waypoint = WAYPOINT
	_deck_margin = DECK_MARGIN
	_deck_second = DECK_SECOND
	_deck_up = DECK_UP
	_behind = BEHIND
	_teleport_angles = TELEPORT_ANGLES
	_teleport_chest = 1.2
	_swim_depth = SWIM_DEPTH
	_swim_leave = SWIM_LEAVE
	_swim_exit = 0.3
	_swim_float_move = SWIM_FLOAT_MOVE
	_swim_float_idle = SWIM_FLOAT_IDLE
	_swim_spring = 2.0
	_swim_top = SWIM_FAST
	_swim_jump = 0.8
	_glance_range = FACE_PLAYER


func _ready() -> void:
	_forward = _tangent(global_basis.z)
	if _forward == Vector3.ZERO:
		_forward = _tangent(Vector3.FORWARD)
	_play(Villager.ANIM_IDLE, 0.0)


func _exit_tree() -> void:
	# Libera reservas y rompe el ciclo SettlerWork -> SettlerTask -> SettlerWork, también al
	# cargar otra partida o retirar el planeta (no solo al morir o cambiar de oficio).
	if work != null:
		work.stop()
	if detail != null:
		detail.leave_tree()


## Se queda donde está hasta que se le diga que siga.
func wait_here() -> void:
	_drop_route()
	stand_up()
	_leave_base()
	_goto = Vector3.INF
	mode = Mode.WAIT
	_idle = 0.0
	_heed()


## Va andando (al trote si está lejos) a [spot] (mundo) y se queda esperando allí, defendiendo el sitio,
## hasta que se le diga que siga. Por el camino pelea como esperando. Falso si no puede.
func go_to(spot: Vector3) -> bool:
	if dead or _down_left > 0.0 or mode == Mode.LEAVE or not spot.is_finite():
		return false
	wait_here()
	_target = null
	_ordered = false
	_chatting = false
	_goto = _terrain.global_transform.affine_inverse() * spot
	_goto_left = global_position.distance_to(spot) / JOG_SPEED + GOTO_SPARE
	_stuck = 0.0
	_path_dest = Vector3.INF
	_let_off(spot)
	return true


## A la orden del jugador (la rueda del grupo): se pone con [job] (SettlerWork.Job) en campo, en la zona
## de alrededor de [spot] (mundo), sin dejar de ir con el jugador: espera allí trabajando hasta que se
## le diga otra cosa (SettlerWork.field). Falso si no puede.
func field_work(job: SettlerWork.Job, spot: Vector3) -> bool:
	if dead or _down_left > 0.0 or mode == Mode.LEAVE or not spot.is_finite():
		return false
	wait_here()
	_target = null
	_ordered = false
	_chatting = false
	var radius := SettlerWork.CLEAR_RADIUS if job == SettlerWork.Job.CLEAR else SettlerWork.FIELD_RADIUS
	work.assign(job, _terrain.global_transform.affine_inverse() * spot, radius, 0, true)
	_let_off(spot)
	return true


## Si trabaja en campo (field_work).
func is_field_working() -> bool:
	return mode == Mode.WAIT and work.active() and work.field


## Si está malherido en el suelo (se levanta al rato).
func is_down() -> bool:
	return _down_left > 0.0


## Le paraliza la mirada de [source] (Wraith) [seconds] s: se queda quieto mirándole, sin pelear, sin
## alzar el escudo ni esquivar, y encaja lo que le den. false si no puede (muerto, malherido, trepando,
## sentado en una bancada).
func transfix(source: Node3D, seconds: float) -> bool:
	if dead or _down_left > 0.0 or _climbing or _seated or health.is_dead:
		return false
	_transfix_left = seconds
	_transfix_from = source
	_attack_left = 0.0
	_hit_at = -1.0
	_chatting = false
	_lower_guard()
	_cancel_draw()
	if _dodge_t >= 0.0:
		_end_dodge()
	_play(Villager.ANIM_IDLE, 0.25)
	return true


## Le suelta la mirada de [source], si es la que le tiene.
func release_transfix(source: Node3D) -> void:
	if _transfix_from == source:
		_transfix_left = 0.0
		_transfix_from = null


## Si una mirada le tiene paralizado (CombatRead: "transfixed").
func is_transfixed() -> bool:
	return _transfix_left > 0.0


func _transfixed(up: Vector3, delta: float) -> void:
	_transfix_left -= delta
	if _transfix_from == null or not is_instance_valid(_transfix_from):
		_transfix_left = 0.0
	_move(Vector3.ZERO, 0.0, up, delta)
	if _transfix_from != null and is_instance_valid(_transfix_from):
		_face(_transfix_from.global_position - global_position, delta)
	_pose(up)
	# Tras el respingo de un golpe, vuelve a quedarse quieto.
	if not _anim_player.is_playing():
		_play(Villager.ANIM_IDLE, 0.2, true)
	if _transfix_left <= 0.0:
		_transfix_from = null


## Si las fieras pueden ir a por él (Perception, como al jugador): no malherido, ni trepando, ni sentado
## en una bancada, ni yéndose a casa.
func is_prey() -> bool:
	return not dead and _down_left <= 0.0 and not _climbing and not _seated and mode != Mode.LEAVE \
		and not health.is_dead


## Lo que se le oye (Perception lo multiplica por su oído): siguiendo al jugador de cerca y sin pelear, lo
## mismo que a él (si va agachado, el grupo pasa desapercibido aunque no se agache); si no, como el jugador
## a paso normal.
func get_noise() -> float:
	var lead := _stealth_lead()
	return float(lead.call(&"get_noise")) if lead != null else 1.0


## Lo que se le ve (Perception lo multiplica por su vista), con la misma regla que get_noise.
func get_visibility() -> float:
	var lead := _stealth_lead()
	return float(lead.call(&"get_visibility")) if lead != null else 1.0


## El jugador, si el compañero va con él (siguiéndolo a menos de STEALTH_REACH m) y no pelea; null si no.
func _stealth_lead() -> Node3D:
	if mode != Mode.FOLLOW or _target != null or _player == null or not is_instance_valid(_player) \
			or not _player.has_method(&"get_noise") or not _player.has_method(&"get_visibility"):
		return null
	if global_position.distance_to(_player.global_position) > STEALTH_REACH:
		return null
	return _player


## Adónde va (marco del terreno), o INF.
func goto_spot() -> Vector3:
	return _goto


func follow() -> void:
	stand_up()
	_leave_base()
	_goto = Vector3.INF
	mode = Mode.FOLLOW
	_idle = 0.0
	_heed()
	_slot_held = Vector3.INF
	if _player != null and is_instance_valid(_player):
		_let_off(_player.global_position)


## Si tiene una base a la que volver (la que dejó para irse con el jugador).
func has_return_base() -> bool:
	return return_base.is_finite()


## Vuelve a vivir a la base que dejó, con el trabajo que tenía. Falso si no tenía ninguna.
func return_to_base() -> bool:
	if not return_base.is_finite() or dead or mode == Mode.LEAVE:
		return false
	var job := return_work
	_let_off()
	settle_here(return_base)
	work.restore(job)
	homing = true
	return true


## Su base en el mundo, o INF si no vive en ninguna.
func base_position() -> Vector3:
	if mode != Mode.SETTLE or not base.is_finite() or _terrain == null:
		return Vector3.INF
	return _terrain.global_transform * base


## Le llama la campana [bell] (mundo): deja lo que hace (despierta si duerme) y va a [spot] (mundo), al
## trote o corriendo si está lejos; allí espera MUSTER_STAY s mirando a la campana y vuelve a lo suyo.
## Con [pew] (un sitio en un banco de la iglesia), entra y se sienta en él PEW_STAY s; si el sitio se
## va, a [spot]. Fuera de la vista del jugador llega cuando habría llegado. Solo los colonos (viviendo
## en la base).
func muster(spot: Vector3, bell: Vector3, pew: ChurchSeat = null) -> bool:
	if dead or mode != Mode.SETTLE or _down_left > 0.0 or not spot.is_finite():
		return false
	if pew != null and not pew.is_free_for(self):
		pew = null
	stand_up()
	_drop_pew()
	_pew = pew
	_pew_route.clear()
	if pew != null:
		pew.occupant = self
		pew.seated = false
		var to_terrain := _terrain.global_transform.affine_inverse()
		for p in pew.route_from(global_position):
			_pew_route.append(to_terrain * p)
	_wake()
	homing = false
	_meal_left = 0.0
	_chore = Chore.STAND
	_chore_left = 0.0
	_look = Vector3.INF
	var to_local := _terrain.global_transform.affine_inverse()
	_muster = to_local * spot
	_muster_look = to_local * bell
	_muster_left = global_position.distance_to(spot) / JOG_SPEED + MUSTER_SPARE
	if pew != null:
		_muster_left = global_position.distance_to(pew.global_position) / JOG_SPEED * 1.5 + PEW_SPARE
	_mustered = false
	_travel = 0.0
	# El atasco de lo que hacía no cuenta para el camino a la iglesia (PEW_STUCK).
	_stuck = 0.0
	return true


## Si acude o espera a la llamada de la campana (también sentado en la iglesia).
func is_mustered() -> bool:
	return _muster.is_finite()


## El sitio del banco de la iglesia en el que va a sentarse o está sentado, o null.
func church_seat() -> ChurchSeat:
	return _pew if _pew != null and is_instance_valid(_pew) and _pew.is_inside_tree() else null


## Se levanta del banco de la iglesia (o deja de ir a él) y lo suelta.
func release_church_seat() -> void:
	if _on_bench and bench is ChurchSeat:
		stand_up()
	_drop_pew()


## Suelta el sitio del banco que tenía apartado (si se sentó en él, ya se ha levantado: stand_up).
func _drop_pew() -> void:
	if _pew != null and is_instance_valid(_pew) and _pew.occupant == self and not (_on_bench and bench == _pew):
		_pew.occupant = null
		_pew.seated = false
	_pew = null
	_pew_route.clear()


## Se acabó el rato en la iglesia: se levanta del banco y vuelve a lo suyo.
func _leave_pew() -> void:
	_muster = Vector3.INF
	stand_up()
	_drop_pew()
	_rest(Chore.STAND, 1.0)


## Se sienta en su sitio del banco: lo toma como una bancada (la anda los últimos pasos, _board) o, con
## [now], de golpe (fuera de la vista).
func _take_pew(now: bool) -> void:
	bench = _pew
	_on_bench = true
	_pew.occupant = self
	_pew.seated = false
	_board_left = BOARD_TIME
	_stuck = 0.0
	_path_dest = Vector3.INF
	_mustered = true
	_muster_left = PEW_STAY
	if now:
		global_position = _pew.global_transform * RowingBench.STAND
		reset_physics_interpolation()
		_sit(false)


## Un paso acudiendo a la campana: [hacia dónde, a qué velocidad], o [] si ya no (se acabó la espera).
func _go_muster(delta: float) -> Array:
	_muster_left -= delta
	if _muster_left <= 0.0:
		if church_seat() != null:
			print("[Companion] %s no llega a su banco de la iglesia (a %.1f m, %s, le quedan %d esquinas): vuelve a lo suyo" % [
				String(resident.get("name", "")), global_position.distance_to(_pew.global_position),
				"dentro" if _pew.in_church(global_position) else "fuera", _pew_route.size()])
		_muster = Vector3.INF
		_drop_pew()
		_rest(Chore.STAND, 1.0)
		return []
	# Con sitio en la iglesia: entra por la puerta hasta el pasillo de su fila (el camino la abre) y, ya
	# dentro, va de lado a su sitio y se sienta.
	if _pew != null and church_seat() == null:
		_pew = null
	if _pew != null:
		var speed := RUN_SPEED if _pew.global_position.distance_to(global_position) > HOME_NEAR else JOG_SPEED
		# Primero rodea la iglesia hasta delante de la puerta y entra por el centro del hueco, al paso,
		# abriéndola (o, si ya está dentro, nada).
		while not _pew_route.is_empty():
			# Dentro (ya en el umbral cuenta): solo le queda el punto de justo dentro de la puerta. Si se le
			# borraba todo en el umbral, el camino al pasillo lo sacaba otra vez y lo llevaba por fuera.
			if _pew.in_church(global_position) and _pew_route.size() > 1:
				_pew_route = _pew_route.slice(_pew_route.size() - 1)
			# Lleva rato atascado y ni por un camino sale (una casa en alto, un corte de la explanada):
			# aparece delante de la puerta y entra desde ahí.
			if _stuck > PEW_STUCK and _pew_route.size() >= 2:
				var front := _terrain.global_transform * _pew_route[_pew_route.size() - 2]
				print("[Companion] %s, atascado de camino a la iglesia, aparece delante de la puerta" %
					String(resident.get("name", "")))
				_pew_route = _pew_route.slice(_pew_route.size() - 2)
				global_position = front + up_direction * 0.1
				velocity = Vector3.ZERO
				_stuck = 0.0
				_path = PackedVector3Array()
				_path_dest = Vector3.INF
				reset_physics_interpolation()
			var corner := _terrain.global_transform * _pew_route[0]
			var at_door := _pew_route.size() <= 2
			var take := DOOR_TAKE if at_door else PEW_TAKE
			var left := (corner - global_position).slide(up_direction).length()
			if left > take:
				_chore = Chore.STAND
				_open_doors(corner)
				var pace := speed
				if at_door:
					pace = WALK_SPEED if left < 3.0 else JOG_SPEED
				return [steer(corner, take * 0.8, delta), pace]
			_pew_route.remove_at(0)
		# Fuera sin ruta (lo han sacado, se salió): otra vez por la puerta, desde donde esté.
		if not _pew.in_church(global_position):
			var to_local := _terrain.global_transform.affine_inverse()
			for p in _pew.route_from(global_position):
				_pew_route.append(to_local * p)
			if not _pew_route.is_empty():
				_chore = Chore.STAND
				return [steer(_terrain.global_transform * _pew_route[0], PEW_TAKE * 0.8, delta), speed]
		var aisle := _pew.aisle_point()
		var near := (aisle - global_position).slide(up_direction).length()
		if near > PEW_TAKE or not _pew.in_church(global_position):
			_chore = Chore.STAND
			return [steer(aisle, PEW_TAKE * 0.6, delta), RUN_SPEED if near > HOME_NEAR else JOG_SPEED]
		_take_pew(false)
		return [Vector3.ZERO, 0.0]
	var spot := _terrain.global_transform * _muster
	var far := (spot - global_position).slide(up_direction).length()
	if not _mustered and far > GOTO_REACH:
		_chore = Chore.STAND
		return [steer(spot, GOTO_REACH * 0.8, delta), RUN_SPEED if far > HOME_NEAR else JOG_SPEED]
	if not _mustered:
		_mustered = true
		_muster_left = MUSTER_STAY
	_face(_terrain.global_transform * _muster_look - global_position, delta)
	return [Vector3.ZERO, 0.0]


## Fuera de la vista: «anda» hacia la campana y aparece allí (o sentado en su sitio de la iglesia)
## cuando habría llegado; luego espera.
func _muster_away(delta: float) -> void:
	# Iba los últimos pasos hasta su sitio en el banco: se sienta ya.
	if _on_bench and bench is ChurchSeat and bench == _pew and not _seated:
		_sit(false)
		return
	_muster_left -= delta
	if _muster_left <= 0.0:
		if church_seat() != null:
			print("[Companion] %s (lejos) no llega a su banco de la iglesia" % String(resident.get("name", "")))
		_muster = Vector3.INF
		_drop_pew()
		return
	if _mustered:
		return
	if _pew != null and church_seat() == null:
		_pew = null
	var spot := _pew.global_position if _pew != null else _terrain.global_transform * _muster
	var far := global_position.distance_to(spot)
	_travel += delta
	if _travel * JOG_SPEED < far:
		return
	_travel = 0.0
	if _pew != null:
		_take_pew(true)
		return
	_mustered = true
	_muster_left = MUSTER_STAY
	global_position = spot + (spot - _terrain.global_position).normalized() * 0.1
	velocity = Vector3.ZERO
	reset_physics_interpolation()


## A la orden del jugador: a por [creature]. Falso si no puede (malherido, se va) o no vale.
func order_attack(creature: NPCController) -> bool:
	if dead or _down_left > 0.0 or mode == Mode.LEAVE or not _alive(creature):
		return false
	stand_up()
	_retreat_left = 0.0
	_chatting = false
	_target = creature
	_ordered = true
	_show_weapon()
	_to_arms()
	_let_off(creature.global_position)
	return true


## A la orden del jugador: deja la pelea y, si lo acompaña, vuelve con él corriendo.
func order_retreat() -> void:
	_target = null
	_ordered = false
	_retreat_left = RETREAT_TIME
	if _player != null and is_instance_valid(_player):
		_let_off(_player.global_position)


## Si pelea ahora.
func is_fighting() -> bool:
	return _target != null


## Se queda a vivir donde está (o en [at], marco del terreno: al cargar).
func settle_here(at := Vector3.INF) -> void:
	# Dormido o sentado, se levanta antes (si no, se quedaría de pie sin colisión y se hundiría).
	stand_up()
	_wake()
	_goto = Vector3.INF
	# El trabajo en campo era de ir con el jugador: viviendo aquí, se le manda otro desde el trono.
	if work.field:
		work.clear()
	mode = Mode.SETTLE
	_muster = Vector3.INF
	_drop_pew()
	base = at if at.is_finite() else _terrain.global_transform.affine_inverse() * global_position
	return_base = Vector3.INF
	return_work = {}
	homing = false
	_travel = 0.0
	_rest(Chore.STAND, 2.0)


## Se vuelve a su poblado: echa a andar hacia allí y se va del todo al perderse de vista
## (SettlementCompanions lo quita al salir del árbol).
func go_home() -> void:
	_drop_route()
	stand_up()
	_leave_base()
	_goto = Vector3.INF
	mode = Mode.LEAVE
	_leave_time = 0.0
	_let_off()


## Se le puede hablar si no se va, no pelea, no está malherido y no duerme.
func can_chat() -> bool:
	return not dead and mode != Mode.LEAVE and _target == null and _down_left <= 0.0 and _chore != Chore.SLEEP \
		and not _climbing


## Al cargar: la vida que tenía (si cayó, la de levantarse).
func restore_health(value: float) -> void:
	if value < 0.0:
		return
	health.health = clampf(maxf(value, MAX_HEALTH * RISE_HEALTH), 0.0, MAX_HEALTH)
	health.health_changed.emit(health.health, health.max_health)


## Dónde se le mira al buscarlo con la vista (Perception): el pecho.
func get_lock_point() -> Vector3:
	return global_position + global_basis.y * Villager.BODY_HEIGHT * 0.65


## Le cambia el morral: el arma, y se pone lo que lleve de ropa, armadura, escudo y arco (CompanionGear).
func _on_pack_changed() -> void:
	# Muerto, su morral se vacía en el saco (_die): lo que lleva puesto se queda en el cuerpo.
	if dead:
		return
	refresh_weapon()
	if gear.refresh(pack):
		_apply_armor()
	if gear.shield == null:
		_lower_guard()
	if gear.bow == null or gear.ammo_left(pack) <= 0:
		_cancel_draw()
		_bow_out = false
	_show_gear()


## Lo que le protege lo que lleva puesto (sumado, en ARMOR_SHARE: no la lleva por partes como el jugador).
func _apply_armor() -> void:
	var armor := gear.armor() * ARMOR_SHARE
	health.armor_slash = armor.x
	health.armor_blunt = armor.y
	health.armor_pierce = armor.z


## El escudo y el arco, a la vista cuando toca: el escudo salvo durmiendo, sentado, nadando, con el arco
## fuera o con un arma a dos manos; el arco, solo fuera.
func _show_gear() -> void:
	var resting := _chore == Chore.SLEEP or _seated or dead
	var two_hands := _weapon != null and _weapon.two_handed and _armed_left > 0.0
	gear.show(gear.shield != null and not resting and not _swimming and not _bow_out and not two_hands,
		_bow_out and not resting)


## Con qué pelea: lo mejor que lleve para golpear o, si no, la herramienta de su oficio (o nada: los
## puños). Lo pone en la mano.
func refresh_weapon() -> void:
	var best := _job_tool()
	var best_damage := float(best.damage) if best != null else 0.0
	for item in pack.get_all_items():
		if item != null and _strikes_with(item.data) and float(item.data.damage) > best_damage:
			best = item.data
			best_damage = float(item.data.damage)
	if best == _weapon and (best == null or _tool != null):
		return
	_weapon = best
	_tool = Villager.hold(_model, best.scene_path if best != null else "")
	if _tool != null:
		_tool.visible = _armed_left > 0.0 and not _bow_out


## El jugador le habla: se para y lo mira hasta end_chat.
func begin_chat() -> bool:
	if not can_chat():
		return false
	_chatting = true
	_say_left = 0.0
	if not _seated:
		_play(Villager.ANIM_IDLE)
	return true


## Dice una frase: gesticula un rato.
func say() -> void:
	if not _chatting:
		return
	_say_left = Villager.SAY_TIME
	if not _seated:
		_play(Villager.ANIM_TALK)


func end_chat() -> void:
	_chatting = false
	_idle = 0.0


func is_chatting() -> bool:
	return _chatting


## Dónde guardarlo (mundo): trepando, donde acabará de pie; si no, donde está.
func save_position() -> Vector3:
	# Sentado en la iglesia se guarda de pie en su sitio: el asiento no se guarda.
	if church_seat() != null and _seated:
		return _pew.global_transform * Vector3(0.0, 0.05, 0.0)
	if is_lounging() and is_instance_valid(bench):
		return bench.global_transform * bench.stand_point()
	if _climbing and _route.has("stand") and (_route.stand as Vector3).is_finite():
		return _terrain.global_transform * (_route.stand as Vector3)
	return global_position


## Si va trepando detrás del jugador.
func is_climbing() -> bool:
	return _climbing


# --- Trepar detrás del jugador (ClimbRoutes) -------------------------------------------------------

## Un paso hacia el pie de la ruta por la que ha trepado el jugador, y allí espera su turno y empieza a
## trepar: [hacia dónde, a qué velocidad], o [] si no hay ruta (sigue al jugador como siempre).
func _to_route(party: SettlementCompanions, delta: float) -> Array:
	if _target != null or _swimming:
		return []
	if _route.is_empty():
		_route_scan -= delta
		if _route_scan > 0.0:
			return []
		_route_scan = ROUTE_SCAN
		_route = party.routes.find_for(self, _terrain, _player)
		if _route.is_empty():
			return []
		_route_left = ROUTE_GIVE_UP
	if not party.routes.has(_route):
		_route = {}
		return []
	var points: PackedVector3Array = _route.points
	var foot := _terrain.global_transform * points[0]
	var to := (foot - global_position).slide(up_direction)
	if to.length() > ROUTE_FOOT:
		_route_left -= delta
		if _route_left <= 0.0:
			# No llega a su pie: la deja un rato.
			_route = {}
			_route_scan = ROUTE_GIVE_UP
			return []
		var heading := steer(foot, ROUTE_FOOT * 0.7, delta)
		return [heading if heading != Vector3.ZERO else _tangent(to), JOG_SPEED if to.length() > JOG_FROM else WALK_SPEED]
	# Al pie: de cara a la pared, espera a que el jugador corone y a que suba el de delante.
	_face(-(_terrain.global_transform.basis * (_route.normals as PackedVector3Array)[0]), delta)
	var now := party.routes.clock
	if _route.done and now >= float(_route.next):
		_route.next = now + ClimbRoutes.GAP
		_start_climb()
	return [Vector3.ZERO, 0.0]


## Se agarra: sin colisión ni nada en las manos, sube por la ruta.
func _start_climb() -> void:
	_climbing = true
	_topping = false
	_climb_i = 0
	_shape.disabled = true
	velocity = Vector3.ZERO
	_target = null
	_ordered = false
	_chatting = false
	_lower_guard()
	_cancel_draw()
	_bow_out = false
	_attack_left = 0.0
	_hit_at = -1.0
	_flinch_left = 0.0
	_armed_left = 0.0
	if _tool != null:
		_tool.visible = false
	_anim = &""


## Un paso trepando: hacia el siguiente punto de la ruta y, al acabarlos, a coronar.
func _climb_step(up: Vector3, delta: float) -> void:
	if not _route.has("points"):
		_end_climb(false)
		return
	if _topping:
		_top_step(up, delta)
		return
	var points: PackedVector3Array = _route.points
	var normals: PackedVector3Array = _route.normals
	if _climb_i >= points.size():
		_begin_top(up)
		return
	var target := _terrain.global_transform * points[_climb_i]
	var to := target - global_position
	var step := CLIMB_SPEED * delta
	if to.length() <= step:
		global_position = target
		_climb_i += 1
	else:
		global_position += to.normalized() * step
	var normal := _terrain.global_transform.basis * normals[mini(_climb_i, normals.size() - 1)]
	var facing := _tangent(-normal)
	if facing != Vector3.ZERO:
		_forward = facing
	_pose(up)
	var down := to.dot(up) < -0.3 * to.length()
	_play(ANIM_CLIMB_DOWN if down else ANIM_CLIMB_UP, 0.25)
	_anim_player.speed_scale = CLIMB_SPEED / (ClimbController.DOWN_CLIP_SPEED if down else ClimbController.UP_CLIP_SPEED)


## Empieza a coronar: el clip desde el instante en que su cadera queda tan por debajo del borde como la
## suya (una pared baja empieza más tarde), con su marco corrido para que las caderas casen.
func _begin_top(up: Vector3) -> void:
	var stand: Vector3 = _terrain.global_transform * (_route.stand as Vector3)
	var f := _tangent(_terrain.global_transform.basis * (_route.facing as Vector3))
	if f == Vector3.ZERO:
		f = _forward
	var stand_up_dir := (stand - _terrain.global_position).normalized()
	_top_basis = Basis(stand_up_dir.cross(f).normalized(), stand_up_dir, f)
	_top_stand = stand
	var rise := (stand - global_position).dot(up)
	# La cadera del clip a la altura (en su marco) a la que está la suya: CLIMB_HIPS sobre los pies.
	var want := CLIMB_HIPS - rise
	_top_t0 = 0.0
	for i in range(TOP_HIPS.size() - 1):
		var a := TOP_HIPS[i]
		var b := TOP_HIPS[i + 1]
		if want <= a.z:
			break
		if want <= b.z:
			_top_t0 = lerpf(a.x, b.x, (want - a.z) / maxf(b.z - a.z, 0.001))
			break
		_top_t0 = b.x
	_top_t0 = minf(_top_t0, TOP_SETTLE * 0.75)
	_top_t = _top_t0
	_top_from = global_position + up * CLIMB_HIPS - _top_basis * _top_hips(_top_t0)
	_topping = true
	_forward = f
	# El cuerpo salta al marco del clip (la cadera se queda donde estaba): sin interpolar ese salto.
	global_position = _top_from
	global_basis = _top_basis
	reset_physics_interpolation()
	_play(ANIM_CLIMB_TOP, 0.2, true)
	_anim_player.seek(_top_t0, true)
	_anim_player.speed_scale = TOP_SPEED


## Coronando: su marco va de donde empezó a donde acaba de pie, y al acabar el clip queda allí.
func _top_step(_up: Vector3, delta: float) -> void:
	_top_t += delta * TOP_SPEED
	var k := smoothstep(_top_t0, _top_t0 + (TOP_SETTLE - _top_t0) * 0.8, _top_t)
	global_position = _top_from.lerp(_top_stand, k)
	global_basis = _top_basis
	_forward = _top_basis.z
	if _top_t >= TOP_SETTLE:
		_end_climb(true)


## La cadera de climb_top en su marco en el instante [t] (TOP_HIPS).
func _top_hips(t: float) -> Vector3:
	for i in range(TOP_HIPS.size() - 1):
		var a := TOP_HIPS[i]
		var b := TOP_HIPS[i + 1]
		if t <= b.x:
			var k := clampf((t - a.x) / maxf(b.x - a.x, 0.001), 0.0, 1.0)
			return Vector3(a.y, a.z, a.w).lerp(Vector3(b.y, b.z, b.w), k)
	var last := TOP_HIPS[TOP_HIPS.size() - 1]
	return Vector3(last.y, last.z, last.w)


## Deja de trepar: de pie donde acabó el jugador ([arrived]) o, si no (malherido, muerto), donde esté,
## y vuelve a chocar (cae si está en el aire).
func _end_climb(arrived: bool) -> void:
	if not _climbing:
		_route = {}
		return
	_climbing = false
	_topping = false
	_shape.disabled = _chore == Chore.SLEEP or _seated
	if arrived:
		var up := (_top_stand - _terrain.global_position).normalized()
		global_position = _top_stand + up * 0.05
	velocity = Vector3.ZERO
	_route = {}
	_route_scan = ROUTE_SCAN
	_path_dest = Vector3.INF
	_stuck = 0.0
	_ground = true
	_anim = &""
	_play(Villager.ANIM_IDLE, 0.3)


## Olvida la ruta a la que iba (salvo que ya trepe: eso lo acaba).
func _drop_route() -> void:
	if not _climbing:
		_route = {}


func _physics_process(delta: float) -> void:
	var start := Time.get_ticks_usec()
	_step(delta)
	DebugStats.report_cost(&"companeros", Time.get_ticks_usec() - start)


func _step(delta: float) -> void:
	if _player == null or not is_instance_valid(_player) or _terrain == null \
			or GameManager.current_state != GameManager.State.PLAYING:
		return
	var up := (global_position - _terrain.global_position).normalized()
	up_direction = up
	# Aunque ya haya llegado a su destino, vuelve a mirar si terminó de pasar el siguiente.
	if not _opened_doors.is_empty() and Engine.get_physics_frames() % 12 == 0:
		_close_doors()
	if _sink_left > 0.0:
		_sink(up, delta)
		return
	var to_player := _player.global_position - global_position
	var distance := (to_player - up * to_player.dot(up)).length()
	_since_hit += delta
	# A bordo de un barco que se sigue simulando no se congela lejos del jugador (_ride).
	var riding := distance > FREEZE and _riding()
	if (distance <= FREEZE or riding) and not _seated and not _climbing:
		_update_swim()
	gear.guard.update(delta)
	_show_gear()
	# Una esquiva a medias que se queda sin pelea (o malherido, muerto, trepando) se acaba: vuelve a
	# poder recibir golpes.
	if _dodge_t >= 0.0 and (dead or _down_left > 0.0 or _climbing or not _alive(_target)):
		_end_dodge()
	if dead:
		_gone_left -= delta
		_move(Vector3.ZERO, 0.0, up, delta)
		_pose(up)
		if _gone_left <= 0.0:
			queue_free()
		return
	if _down_left > 0.0:
		_lie(up, delta)
		return
	if _transfix_left > 0.0:
		_transfixed(up, delta)
		return
	# Trepando detrás del jugador lo lleva la ruta: ni pelea ni se para.
	if _climbing:
		_climb_step(up, delta)
		return
	# Los árboles que caen: si se da cuenta y está (o se va a meter) en su camino, se aparta o se para.
	_watch_falls()
	# Ha oído caer un árbol: al reaccionar se levanta (de la bancada, del petate) para correr.
	if _flee.is_finite() and _flee_wait > 0.0:
		_flee_wait -= delta
		if _flee_wait <= 0.0:
			_start_flee(up)
	if _pending_bench != "":
		_find_pending_bench(delta)
		if _pending_bench != "":
			velocity = Vector3.ZERO
			return
	if _on_bench and (not is_instance_valid(bench) or not bench.is_inside_tree() or bench.is_queued_for_deletion()):
		stand_up()
	if _seated and _lounging:
		velocity = Vector3.ZERO
		if _lounge_step(delta, distance):
			return
	if _seated:
		# Sentado no pelea ni se mueve: su sitio lo pone _process, con la bancada.
		velocity = Vector3.ZERO
		_target = null
		_recover(delta)
		if _say_left > 0.0:
			_say_left -= delta
		# En el banco de la iglesia, un rato; luego vuelve a lo suyo.
		if bench is ChurchSeat:
			_muster_left -= delta
			if _pew != bench or _muster_left <= 0.0 or mode != Mode.SETTLE:
				_leave_pew()
		return
	# La fiera puede haberse ido del árbol (un cadáver suelto se libera).
	if _target != null and not is_instance_valid(_target):
		_target = null
	if not _chatting:
		_scan_left -= delta
		if _scan_left <= 0.0:
			_scan_left = SCAN_INTERVAL
			_scan(distance)
	_update_guard(delta)
	_update_aim(delta)
	if _target == null and _draw_left >= 0.0:
		_cancel_draw()
	if _armed_left > 0.0 and _target == null:
		_armed_left -= delta
		if _armed_left <= 0.0:
			_bow_out = false
			if _tool != null:
				_tool.visible = false
	# Siguiendo, primero intenta aparecer junto al jugador (al que, por ejemplo, ha reaparecido lejos).
	if mode == Mode.FOLLOW and not _chatting and _target == null and distance > TELEPORT and _teleport():
		return
	if _retreat_left > 0.0:
		_retreat_left -= delta
	leisure.watch()
	if mode == Mode.SETTLE or work.active():
		work.watch(delta)
	if mode == Mode.SETTLE:
		_tick_life(delta, distance <= FREEZE)
	if distance > FREEZE and mode != Mode.LEAVE:
		if riding:
			_ride(up, delta)
			return
		velocity = Vector3.ZERO
		if _goto.is_finite():
			_arrive_spot(true)
		if mode == Mode.SETTLE and _muster.is_finite():
			_muster_away(delta)
		elif mode == Mode.SETTLE and not _travel_home(delta):
			work.away(delta, _hour())
		return
	if _target == null:
		_recover(delta)
	# El golpe sigue hasta el final aunque la fiera caiga o se vaya.
	if _attack_left > 0.0:
		_attack_left -= delta
		if _hit_at >= 0.0:
			_hit_at -= delta
			if _hit_at < 0.0:
				_land_hit(up)

	var heading := Vector3.ZERO
	var speed := 0.0
	var guard := true
	_ledge_drop = LEDGE_DROP
	if _flinch_left > 0.0:
		_flinch_left -= delta
	elif _flee.is_finite() and _flee_wait <= 0.0:
		var step := _run_from_tree(delta)
		heading = step[0]
		speed = step[1]
	elif _hold_for != null:
		# Quieto fuera de su camino hasta que caiga.
		heading = Vector3.ZERO
		speed = 0.0
	elif _target != null:
		var step := _fight(up, delta)
		heading = step[0]
		speed = step[1]
	elif _chatting:
		_face(to_player, delta)
		if _say_left > 0.0:
			_say_left -= delta
			if _say_left <= 0.0:
				_play(Villager.ANIM_IDLE)
	elif _on_bench:
		var step := _board(up, delta)
		heading = step[0]
		speed = step[1]
		if _seated:
			return
	elif _goto.is_finite():
		var step := _go(up, delta)
		heading = step[0]
		speed = step[1]
	elif is_field_working():
		# Trabajando no se sienta a esperar.
		_idle = 0.0
		var step := work.step(delta)
		heading = step[0]
		speed = step[1]
	else:
		match mode:
			Mode.FOLLOW:
				var step := _follow(to_player, distance, up, delta)
				heading = step[0]
				speed = step[1]
				guard = false
			Mode.LEAVE:
				_leave_time += delta
				if distance > LEAVE_GONE or _leave_time > LEAVE_TIME:
					queue_free()
					return
				heading = _tangent(_terrain.global_transform * _home - global_position)
				speed = WALK_SPEED
			Mode.SETTLE:
				var step := _live(delta)
				if _seated:
					return
				heading = step[0]
				speed = step[1]
	# Tumbado en el petate (o en el suelo) no se mueve ni choca.
	if _chore == Chore.SLEEP:
		velocity = Vector3.ZERO
		_moving = false
		_pose(up)
		_animate()
		return
	# Nadando va a su ritmo (al de quien anda o al de quien corre).
	if _swimming and speed > 0.0:
		speed = SWIM_FAST if speed > JOG_SPEED else SWIM_SPEED
	# Al borde de un precipicio o de una cueva se para y busca otro camino.
	if guard and speed > 0.0 and _ledge_ahead(heading, _ledge_drop):
		heading = Vector3.ZERO
		speed = 0.0
		_blocked_by_ledge()
	# A bordo no se baja solo: se para donde se acaba la cubierta.
	if speed > 0.0 and _off_deck(heading):
		heading = Vector3.ZERO
		speed = 0.0
	# Si espera turno para buscar camino o no hay paso, tampoco camina en el sitio ni salta.
	if heading == Vector3.ZERO:
		speed = 0.0
	_moving = speed > 0.0
	_move(heading, speed, up, delta)
	_watch_deck(up)
	if _moving and _dodge_t < 0.0:
		_face(heading, delta)
		_unstick(heading, speed, distance, delta)
	elif _target != null:
		_stuck = 0.0
	elif not _chatting:
		_stuck = 0.0
		_idle += delta
		# Trabajando mira a lo que golpea; si no, recién mandado, un vistazo al jugador.
		if not work.busy():
			_glance(to_player, distance, delta)
	_pose(up)
	_animate()


## Un paso siguiendo al jugador: [hacia dónde, a qué velocidad]. Con formación (cuña o fila) va a su
## hueco, al paso del jugador y más deprisa si se queda atrás; suelto (o en retirada), hacia el jugador
## como siempre. Se aparta de los otros del grupo.
func _follow(to_player: Vector3, distance: float, up: Vector3, delta: float) -> Array:
	var party := _party()
	# Si el jugador ha trepado (o trepa), al pie de su ruta a subir detrás.
	if party != null and _retreat_left <= 0.0:
		var climb := _to_route(party, delta)
		if not climb.is_empty():
			return climb
	var slot := party.slot_of(self) if party != null and _retreat_left <= 0.0 else Vector3.INF
	var heading := Vector3.ZERO
	var speed := 0.0
	if not slot.is_finite():
		var stop := STOP + (party.loose_margin(self) if party != null else 0.0)
		if distance > stop + (START - STOP) or (_moving and distance > stop):
			# En línea recta y, si una pared o una casa se lo impide, por un camino (rodea, busca la puerta).
			heading = steer(_player.global_position, stop * 0.8, delta, true)
			if heading == Vector3.ZERO:
				heading = _tangent(to_player)
			if _retreat_left > 0.0:
				speed = remap(clampf(distance, stop, SPRINT_FROM), stop, SPRINT_FROM, RUN_SPEED, SPRINT_SPEED)
			elif distance < JOG_FROM:
				speed = WALK_SPEED
			elif distance < RUN_FROM:
				speed = JOG_SPEED
			else:
				speed = remap(minf(distance, SPRINT_FROM), RUN_FROM, SPRINT_FROM, RUN_SPEED, SPRINT_SPEED)
	else:
		var to_local := _terrain.global_transform.affine_inverse()
		var slot_local := to_local * slot
		# El hueco que dio por imposible sigue ahí: quieto.
		if _slot_held.is_finite():
			if _slot_held.distance_to(slot_local) < SLOT_MOVED:
				return [Vector3.ZERO, 0.0]
			_slot_held = Vector3.INF
			_slot_best = INF
			_slot_left = SLOT_GIVE_UP
		var d := (slot - global_position).slide(up).length()
		var body := _player as CharacterBody3D
		var pace := body.get_real_velocity().slide(up).length() if body != null else 0.0
		if d > SLOT_START or (_moving and (d > SLOT_STOP or pace > 0.3)):
			heading = steer(slot, SLOT_STOP * 0.8, delta, true)
			var catch_up := WALK_SPEED
			if d > SLOT_RUN:
				catch_up = remap(minf(d, SLOT_SPRINT), SLOT_RUN, SLOT_SPRINT, RUN_SPEED, SPRINT_SPEED)
			elif d > SLOT_JOG:
				catch_up = JOG_SPEED
			# Al paso del jugador y, fuera del hueco, más deprisa cuanto más lejos.
			speed = minf(maxf(catch_up, pace + d * SLOT_GAIN), SPRINT_SPEED) if d > SLOT_STOP \
				else minf(pace, SPRINT_SPEED)
			# Sin camino: la marcha del jugador más lo que le falta para el hueco, no derecho al hueco (a un
			# palmo, rozarlo o pasarse le daba la vuelta de golpe, y al cruzar SLOT_STOP cambiaba de rumbo:
			# temblaba). Lejos manda lo que falta; cerca, la marcha del jugador.
			if _path.is_empty() and body != null:
				var want := (body.get_real_velocity() - get_platform_velocity()).slide(up) \
					+ (slot - global_position).slide(up) * SLOT_GAIN
				if want.length() < SLOT_IDLE:
					# Por delante de su hueco lo que el jugador anda: quieto, que el hueco llegue (hacia el
					# hueco sería darse la vuelta, y hacia lo que sale de ahí, un rumbo cualquiera).
					return [Vector3.ZERO, 0.0]
				heading = _tangent(want)
				speed = minf(maxf(want.length(), catch_up) if d > SLOT_STOP else want.length(), SPRINT_SPEED)
			if d < _slot_best - PROGRESS:
				_slot_best = d
				_slot_left = SLOT_GIVE_UP
			else:
				_slot_left -= delta
				if _slot_left <= 0.0 and distance < SLOT_NEAR and pace < 0.3:
					_slot_held = slot_local
					return [Vector3.ZERO, 0.0]
		else:
			_slot_best = INF
			_slot_left = SLOT_GIVE_UP
	if speed > 0.0 and party != null:
		var push := party.apart_from(self, up)
		if push != Vector3.ZERO:
			heading = _tangent(heading + push * 0.7)
	return [heading, speed]


func _party() -> SettlementCompanions:
	return get_tree().get_first_node_in_group(SettlementCompanions.GROUP) as SettlementCompanions


## Fuera de la vista del jugador y lejos de su base: «anda» hacia ella y aparece allí cuando habría
## llegado. Cierto mientras va de camino (aún no trabaja).
func _travel_home(delta: float) -> bool:
	if not homing or not base.is_finite():
		return false
	var home := _terrain.global_transform * base
	var far := global_position.distance_to(home)
	_travel += delta
	if far > HOME_NEAR and _travel * WALK_SPEED < far:
		return true
	homing = false
	_travel = 0.0
	if far <= HOME_NEAR:
		return false
	global_position = home + (home - _terrain.global_position).normalized() * 0.1
	velocity = Vector3.ZERO
	reset_physics_interpolation()
	return false


## Si su cápsula cabe de pie con los pies en [feet] (mundo) sin meterse en el mundo: terreno,
## construcciones, barcos. Un CharacterBody metido dentro de algo sale despedido al soltarse, y metido
## en un casco es además un poste que no cede: lo choca el barco y el que sale volando es el barco.
func _fits_at(feet: Vector3, up: Vector3, _look := Vector3.ZERO) -> bool:
	var capsule := _shape.shape as CapsuleShape3D
	if capsule == null:
		return true
	var probe := CapsuleShape3D.new()
	probe.radius = capsule.radius * 0.9
	probe.height = maxf(capsule.height - 0.1, probe.radius * 2.0)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = probe
	query.transform = Transform3D(Basis(Quaternion(Vector3.UP, up)), feet + up * (capsule.height * 0.5 + 0.05))
	query.collision_mask = PhysicsLayers.WORLD
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


## Al soltarlo (vuelve a chocar) donde estaba sin colisión: si la cápsula ha quedado metida en algo (la
## cubierta bajo la bancada, una borda), lo sube a la primera altura de UNBURY_LIFTS en que cabe y cae
## desde ahí. Si no cabe en ninguna, se queda donde está.
func _unbury() -> void:
	if _terrain == null:
		return
	var up := (global_position - _terrain.global_position).normalized()
	if _fits_at(global_position, up):
		return
	for lift: float in UNBURY_LIFTS:
		var feet := global_position + up * lift
		if _fits_at(feet, up):
			global_position = feet
			velocity = Vector3.ZERO
			reset_physics_interpolation()
			return


## Andar o correr a la velocidad a la que va; quieto, de pie o (esperando un rato) sentado. El golpe, el
## respingo y la caída los pone quien los empieza.
func _animate(_delta: float = 0.0) -> void:
	if _chatting or _attack_left > 0.0 or _flinch_left > 0.0 or _guard_up or _climbing:
		return
	var up := up_direction
	var real := get_real_velocity()
	var speed := (real - up * real.dot(up)).length()
	if _swimming:
		if _moving and speed > 0.15:
			_play(ANIM_SWIM)
			_anim_player.speed_scale = clampf(speed / SWIM_SPEED, 0.6, 1.5)
		else:
			_play(ANIM_SWIM_IDLE)
		return
	if _moving and speed > 0.15:
		var gait := 2 if speed > GAITS.y else (1 if speed > GAITS.x else 0)
		if gait < _gait and speed > GAITS[gait] - GAIT_MARGIN:
			gait = _gait
		_gait = gait
		match gait:
			0:
				_play(Villager.ANIM_WALK)
				_anim_player.speed_scale = speed / Villager.WALK_CLIP_SPEED
			1:
				_play(Villager.ANIM_JOG)
				_anim_player.speed_scale = speed / Villager.JOG_CLIP_SPEED
			_:
				_play(Villager.ANIM_RUN)
				_anim_player.speed_scale = speed / Villager.RUN_CLIP_SPEED
		return
	_anim_player.speed_scale = 1.0
	var sitting := (mode == Mode.WAIT and _idle > SIT_AFTER) or (mode == Mode.SETTLE and _chore == Chore.SIT)
	if _target != null:
		_play(Villager.ANIM_IDLE)
	elif _chore == Chore.SLEEP:
		pass  # SleepRoutine
	else:
		_play(Villager.ANIM_SIT if sitting else (Villager.ANIM_TALK if leisure.talking() else Villager.ANIM_IDLE))


func _play(anim: StringName, blend := Villager.BLEND, again := false) -> void:
	if _anim == anim and not again:
		return
	_anim = anim
	detail.restart()
	_anim_player.speed_scale = 1.0
	_anim_player.play(anim, blend)
	if again:
		_anim_player.seek(0.0, true)


# --- Pelea ----------------------------------------------------------------------------------------

## Lo que guarda (el jugador; esperando, él mismo; viviendo en la base, la base): de ahí se mide lo que
## está a tiro.
func _guard_point() -> Vector3:
	match mode:
		Mode.WAIT:
			return global_position
		Mode.SETTLE:
			return work.guard_point()
	return _player.global_position


## Sigue con la que tiene si aún vale la pena, o busca otra.
func _scan(player_distance: float) -> void:
	if mode == Mode.LEAVE or _retreat_left > 0.0:
		_target = null
		_ordered = false
		return
	if _target != null and not _worth_chasing(_target, player_distance):
		_target = null
	if _target == null:
		_ordered = false
	if _target == null:
		_target = _pick()
		if _target != null:
			_show_weapon()
			_to_arms()
			if mode == Mode.SETTLE:
				work.on_engage(_target)


func _worth_chasing(creature: NPCController, player_distance: float) -> bool:
	var leash := order_leash if _ordered else LEASH
	# El guardia vigila una zona mayor: no suelta lo que aún está en ella.
	if mode == Mode.SETTLE:
		leash = maxf(leash, work.defend_radius() + 5.0)
	if not _alive(creature) or (mode == Mode.FOLLOW and player_distance > leash):
		return false
	if not _ordered and not _deck_reach(creature):
		return false
	return creature.global_position.distance_to(_guard_point()) <= leash


## La más cercana de las que van a por el jugador o a por él, o que ha herido el jugador (siguiéndolo).
func _pick() -> NPCController:
	var guard := _guard_point()
	var best: NPCController
	var settled := mode == Mode.SETTLE
	var reach := work.defend_radius() if settled else ENGAGE
	var best_distance := reach
	for creature in CreatureGrid.near(guard, reach):
		if not _alive(creature) or not (_hostile(creature) or (settled and work.is_threat(creature))) \
				or not _deck_reach(creature):
			continue
		var d := creature.global_position.distance_to(guard)
		if d < best_distance:
			best = creature
			best_distance = d
	return best


## Sin tipo en el parámetro: una fiera ya liberada (que desaparece mientras se la apunta) da false, no un
## error de tipo.
static func _alive(creature: Variant) -> bool:
	if creature == null or not is_instance_valid(creature):
		return false
	var npc := creature as NPCController
	return npc != null and npc.active and not npc.is_dead and not npc.dormant


## Si [creature] es de las suyas: le ataca a él, o al jugador o a otro compañero (peleando: la presa que
## huye del jugador también lo tiene de objetivo), o el jugador la ha herido (de caza: siguiéndolo).
func _hostile(creature: NPCController) -> bool:
	var ai := creature.ai_controller
	if ai.target == self:
		return true
	if (ai.target == _player or ai.target is Companion) \
			and ai.get_node_or_null(NodePath(String(ai.get_current_state()))) is CreatureCombatState:
		return true
	return mode == Mode.FOLLOW and creature.health_component != null \
		and creature.health_component.last_attacker == _player


## Un paso de pelea: [hacia dónde, a qué velocidad]. Corre hasta tenerla a tiro, la encara y golpea.
func _fight(up: Vector3, delta: float) -> Array:
	var to := _target.global_position - global_position
	var flat := to - up * to.dot(up)
	var distance := flat.length()
	var toward := _tangent(to)
	# Tensando el arco: suelta a su tiempo, salvo que se le eche encima (entonces, a la mano).
	if _draw_left >= 0.0:
		if distance < BOW_CLOSE:
			_cancel_draw()
		else:
			_face(toward, delta)
			_draw_left -= delta
			if _draw_left < 0.0:
				_loose(up)
			return [Vector3.ZERO, 0.0]
	if _dodge_t >= 0.0:
		_face(toward, delta)
		return _dodging(delta)
	if _attack_left > 0.0 or _guard_up:
		_face(toward, delta)
		return [Vector3.ZERO, 0.0]
	# Nadando no golpea: va hacia ella.
	if _swimming:
		return [toward, SWIM_FAST]
	if distance > BOW_MIN and _can_shoot():
		# Muy lejos o sin verla, se acerca; si no, quieto, la encara y tensa.
		if distance > BOW_RANGE or not _clear_shot():
			return [_pursue(BOW_RANGE * 0.6, toward, delta), RUN_SPEED]
		_face(toward, delta)
		_pause_left -= delta
		if _pause_left <= 0.0 and toward != Vector3.ZERO and _forward.angle_to(toward) < deg_to_rad(20.0):
			_draw()
		return [Vector3.ZERO, 0.0]
	if _bow_out:
		# Se le ha echado encima (o no le quedan flechas): guarda el arco y saca lo de la mano.
		_bow_out = false
		_show_weapon()
	var reach := _reach_to(_target)
	if distance > reach:
		# En línea recta y, si algo se lo impide, por un camino (steer).
		return [_pursue(reach * 0.8, toward, delta),
			remap(clampf(distance, reach, SPRINT_FROM), reach, SPRINT_FROM, RUN_SPEED, SPRINT_SPEED)]
	_face(toward, delta)
	_pause_left -= delta
	if _pause_left <= 0.0 and toward != Vector3.ZERO and _forward.angle_to(toward) < deg_to_rad(40.0):
		_swing()
	return [Vector3.ZERO, 0.0]


## Al localizar una presa de camino a su zona sigue necesitando el portón. Si no
## consigue acercarse, el oficio la descartará al volver de la persecución.
func _pursue(reach: float, toward: Vector3, delta: float) -> Vector3:
	var dest := _target.global_position
	if work.task is SettlerHunt and (work.task as SettlerHunt)._prey == _target:
		var heading := steer(dest, reach, delta, true, _target)
		if not work._approaching(_target, steer_remaining(dest), delta):
			_target = null
			_ordered = false
			return Vector3.ZERO
		return heading
	var direct := steer(dest, reach, delta, true)
	return direct if direct != Vector3.ZERO else toward


## Lo que hay del centro de él al de [creature] cuando la alcanza: los dos cuerpos, el brazo y el arma.
func _reach_to(creature: NPCController) -> float:
	var radius := 0.5
	var capsule := creature.collision_shape.shape as CapsuleShape3D if creature.collision_shape != null else null
	if capsule != null:
		radius = capsule.radius * creature.collision_shape.global_basis.get_scale().x
	return radius + Villager.BODY_RADIUS + ARM + (_weapon.reach if _weapon != null else 0.0)


## Empieza un golpe: de arriba abajo con lo contundente y las hachas, de lado con lo demás.
func _swing() -> void:
	var blunt := _weapon == null or _weapon.damage_kind == ItemData.DamageKind.BLUNT \
		or _weapon.tool_type == ItemData.ToolType.AXE
	var move: Dictionary = MeleeMoveset.VERTICAL if blunt else MeleeMoveset.HORIZONTAL
	_play(move.anim, 0.12, true)
	_anim_player.speed_scale = ATTACK_SPEED
	var window: Vector2 = move.hit
	_hit_at = (window.x + window.y) * 0.5 / ATTACK_SPEED
	_attack_left = float(move.end) / ATTACK_SPEED
	_pause_left = _rng.randf_range(ATTACK_PAUSE.x, ATTACK_PAUSE.y)
	_show_weapon()


## El golpe llega: si la fiera sigue a tiro y delante, le da en el cuerpo.
func _land_hit(up: Vector3) -> void:
	if not _alive(_target) or _target.hurtboxes.is_empty():
		return
	var to := _target.global_position - global_position
	var flat := to - up * to.dot(up)
	if flat.length() > _reach_to(_target) + 0.5 or _forward.angle_to(flat.normalized()) > deg_to_rad(70.0):
		return
	var dir := flat.normalized()
	var point := _target.get_lock_point()
	var damage := maxf(float(_weapon.damage) if _weapon != null else 0.0, FIST_DAMAGE) * DAMAGE_SCALE
	var poise := (_weapon.poise_damage if _weapon != null else 10.0) * DAMAGE_SCALE
	var info := DamageInfo.create(damage, self, point, dir, poise)
	info.kind = _weapon.damage_kind if _weapon != null and _weapon.damage > 0 else ItemData.DamageKind.BLUNT
	info.penetration = _weapon.armor_penetration if _weapon != null else 0.0
	info.knockback = 0.3
	if _target.hurtboxes[0].receive(info) > 0.0:
		CombatFx.hit_blood(_target, point, dir, info)
		CombatFx.impact(self, point, info.kind, true)


func _show_weapon() -> void:
	_armed_left = ARMED_TIME
	if _tool != null:
		_tool.visible = not _bow_out


# --- Arco -----------------------------------------------------------------------------------------

## Si tiene con qué pelear: un arma de mano (o la herramienta de su oficio) o un arco con flechas.
func armed() -> bool:
	return _weapon != null or _can_shoot()


## Si puede disparar: lleva arco y le quedan flechas.
func _can_shoot() -> bool:
	return gear.bow != null and gear.ammo_left(pack) > 0


## Si desde el pecho ve la fiera (nada del mundo entre medias).
func _clear_shot() -> bool:
	var from := global_position + up_direction * 1.4
	var query := PhysicsRayQueryParameters3D.create(from, _target.get_lock_point(), PhysicsLayers.WORLD,
		[get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## Saca el arco (guarda lo de la mano) y empieza a tensar: saca la flecha, la encaja y tensa.
func _draw() -> void:
	_bow_out = true
	_armed_left = ARMED_TIME
	if _tool != null:
		_tool.visible = false
	_lower_guard()
	_play(ANIM_BOW_DRAW, 0.15, true)
	_anim_player.speed_scale = BOW_DRAW_SPEED
	var length := _anim_player.get_animation(ANIM_BOW_DRAW).length / BOW_DRAW_SPEED \
		if _anim_player.has_animation(ANIM_BOW_DRAW) else 1.0
	_draw_left = length + _rng.randf_range(BOW_HOLD.x, BOW_HOLD.y)
	# Mientras tensa, el movimiento no le cambia la animación (_animate).
	_attack_left = _draw_left + 0.05
	_hit_at = -1.0


## Deja de tensar (sin soltar la flecha).
func _cancel_draw() -> void:
	if _draw_left < 0.0:
		return
	_draw_left = -1.0
	_attack_left = 0.0
	_anim = &""


## Suelta la flecha hacia la fiera: adelantándose a lo que corre y a lo que cae la flecha, con algo de
## error. Gasta una flecha del morral.
func _loose(up: Vector3) -> void:
	_draw_left = -1.0
	var bow := gear.bow
	var ammo := gear.ammo()
	if bow == null or ammo == null or pack.get_item_count(ammo) <= 0 or not _alive(_target):
		_attack_left = 0.0
		return
	var from := gear.bow_hand() + _forward * 0.3
	var aim := _target.get_lock_point()
	var speed := maxf(float(bow.projectile_speed), 10.0)
	var flight := from.distance_to(aim) / speed
	aim += _target.velocity * flight
	flight = from.distance_to(aim) / speed
	aim += up * 0.5 * gravity * flight * flight
	var dir := (aim - from).normalized()
	var side := dir.cross(up).normalized()
	dir = dir.rotated(up, deg_to_rad(_rng.randf_range(-BOW_SPREAD, BOW_SPREAD)))
	if side != Vector3.ZERO:
		dir = dir.rotated(side, deg_to_rad(_rng.randf_range(-BOW_SPREAD, BOW_SPREAD) * 0.6))
	var projectile := CombatProjectile.new()
	projectile.kind = CombatProjectile.Kind.ARROW
	projectile.shooter = self
	projectile.item_data = ammo
	projectile.planet_node = _player.get("planet")
	projectile.damage = (float(bow.damage) + float(ammo.damage)) * DAMAGE_SCALE
	projectile.poise = bow.poise_damage * DAMAGE_SCALE
	projectile.damage_kind = bow.damage_kind
	projectile.penetration = maxf(bow.armor_penetration, ammo.armor_penetration)
	projectile.set_exclude([get_rid(), _hurtbox.get_rid()])
	get_tree().current_scene.add_child(projectile)
	projectile.launch(from, dir, speed)
	CombatFx.play(&"bow_release", from)
	pack.remove_item(ammo, 1)
	_play(ANIM_BOW_RECOIL, 0.05, true)
	_attack_left = _anim_player.get_animation(ANIM_BOW_RECOIL).length \
		if _anim_player.has_animation(ANIM_BOW_RECOIL) else 0.5
	_pause_left = _rng.randf_range(BOW_PAUSE.x, BOW_PAUSE.y)
	_armed_left = ARMED_TIME


## La pose de brazos (CombatPose) colgada de su esqueleto; la crea si aún no la tiene.
func combat_pose() -> CombatPose:
	if pose == null:
		pose = CombatPose.new()
		pose.name = "CombatPose"
		pose.frame_node = _model
		pose.aim_style = &"bow"
		# Con las animaciones del arquero (bow_draw, bow_recoil): el cuerpo lo pone el clip.
		pose.aim_arms_ik = false
		pose.after_pose = _after_pose
		(_model.get_node("Armature/Skeleton3D") as Skeleton3D).add_child(pose)
	return pose


## Con el arco tensándose o soltando: la pose del arco entra (y sale al guardarlo) y sigue el clip que
## suena, con el tronco hacia la fiera.
func _update_aim(delta: float) -> void:
	var clip := &""
	if _bow_out and (_anim == ANIM_BOW_DRAW or _anim == ANIM_BOW_RECOIL) and _anim_player.is_playing():
		clip = &"bow_draw" if _anim == ANIM_BOW_DRAW else &"bow_recoil"
	_aim = move_toward(_aim, 1.0 if clip != &"" else 0.0, delta * 6.0)
	if pose == null and _aim <= 0.0:
		return
	var p := combat_pose()
	p.aim_weight = smoothstep(0.0, 1.0, _aim)
	p.bow_rig.clip = clip
	p.bow_rig.time = _anim_player.current_animation_position if clip != &"" else 0.0
	if _alive(_target):
		p.aim_dir = (_target.get_lock_point() - gear.bow_hand()).normalized()
	else:
		p.aim_dir = _forward


func _after_pose(p: CombatPose) -> void:
	gear.place_bow(p, p.aim_weight)


# --- Escudo ---------------------------------------------------------------------------------------

## Alza el escudo cuando la fiera va a por él y empieza un golpe (tras reaccionar, y no siempre), y lo
## baja al rato de acabar. Sin escudo, con el arco, nadando o sin pelea, abajo.
func _update_guard(delta: float) -> void:
	_dodge_cool -= delta
	var fighting := _target != null and not _bow_out and _draw_left < 0.0 and not _swimming and _down_left <= 0.0 \
		and not _seated
	var item := _guard_item()
	if not fighting or item == null:
		_lower_guard()
		if fighting and _dodge_t < 0.0:
			_watch_dodge(delta)
		else:
			_guard_seen = false
			_dodge_wait = -1.0
		return
	if _threatened():
		_guard_calm = GUARD_DROP
		if not _guard_up and _guard_wait < 0.0 and not _guard_seen and _attack_left <= 0.0:
			_guard_seen = true
			if _rng.randf() >= GUARD_MISS:
				_guard_wait = _rng.randf_range(GUARD_REACT.x, GUARD_REACT.y)
	else:
		_guard_seen = false
		if _guard_up:
			_guard_calm -= delta
			if _guard_calm <= 0.0:
				_lower_guard()
	if _guard_wait >= 0.0:
		_guard_wait -= delta
		if _guard_wait < 0.0 and _attack_left <= 0.0 and _flinch_left <= 0.0:
			_raise_guard()
	# Alzarlo y encajar un golpe acaban en la pose de sostenerlo (el arma a dos manos va siempre en ella).
	if _guard_up and gear.guard.item == gear.shield and _anim != ANIM_SHIELD_HOLD and not _anim_player.is_playing():
		_play(ANIM_SHIELD_HOLD, 0.1)


## Con qué para ahora: el arma si es a dos manos y para golpes; si no, el escudo; o null.
func _guard_item() -> ItemData:
	if _weapon != null and _weapon.two_handed:
		return _weapon if _weapon.guard_reduction > 0.0 else null
	return gear.shield


## Sin con qué parar: si la fiera va a por él y empieza un golpe, tras reaccionar (y no siempre) esquiva.
func _watch_dodge(delta: float) -> void:
	if _threatened():
		if _dodge_wait < 0.0 and not _guard_seen and _attack_left <= 0.0 and _dodge_cool <= 0.0:
			_guard_seen = true
			if _rng.randf() >= DODGE_MISS:
				_dodge_wait = _rng.randf_range(GUARD_REACT.x, GUARD_REACT.y)
	else:
		_guard_seen = false
	if _dodge_wait >= 0.0:
		_dodge_wait -= delta
		if _dodge_wait < 0.0 and _attack_left <= 0.0 and _flinch_left <= 0.0:
			_start_dodge()


## Paso atrás (o en diagonal) lejos de la fiera, con la pose del jugador.
func _start_dodge() -> void:
	if not _alive(_target) or not gear.stamina.spend(DODGE_COST):
		return
	var away := -_tangent(_target.global_position - global_position)
	if away == Vector3.ZERO:
		away = -_forward
	_dodge_dir = away.rotated(up_direction, deg_to_rad(_rng.randf_range(-DODGE_SIDE, DODGE_SIDE))).normalized()
	_dodge_t = 0.0
	_attack_left = PlayerDodge.BACKSTEP_TIME
	_hit_at = -1.0
	_play(Villager.ANIM_IDLE, 0.08)
	var p := combat_pose()
	p.motion = BodyMotion.BACKSTEP
	p.motion_travel = BodyMotion.backstep_travel
	p.motion_push = (_model.global_basis.inverse() * _dodge_dir).normalized()
	p.motion_distance = PlayerDodge.BACKSTEP_DISTANCE
	p.motion_power = 1.0
	p.motion_left_first = not p.motion_left_first
	p.motion_x = 0.0
	CombatFx.play(&"dodge", global_position)


## Un paso de la esquiva: la velocidad del paso atrás del jugador (se apaga al final y llega a su
## distancia), sin que le den en sus primeras décimas. [hacia dónde, a qué velocidad].
func _dodging(delta: float) -> Array:
	_dodge_t += delta
	var x := clampf(_dodge_t / PlayerDodge.BACKSTEP_TIME, 0.0, 1.0)
	var frames := PlayerDodge.BACKSTEP_IFRAMES
	_hurtbox.set_enabled(not (_dodge_t >= frames.x and _dodge_t <= frames.y))
	if pose != null:
		pose.motion_x = x
	if x >= 1.0:
		_end_dodge()
		return [Vector3.ZERO, 0.0]
	var speed := PlayerDodge.BACKSTEP_DISTANCE / PlayerDodge.BACKSTEP_TIME * 1.3333 * (1.0 - x * x * x)
	return [_dodge_dir, speed]


func _end_dodge() -> void:
	if _dodge_t < 0.0:
		return
	_dodge_t = -1.0
	_dodge_cool = DODGE_COOL
	_hurtbox.set_enabled(true)
	if pose != null:
		pose.motion_x = -1.0


## Si la fiera con la que pelea va a por él y está empezando (o dando) un golpe a su alcance.
func _threatened() -> bool:
	if not _alive(_target) or _target.ai_controller == null or _target.ai_controller.target != self:
		return false
	var situation := _target.get_combat_situation()
	if situation != &"windup" and situation != &"active":
		return false
	return _target.global_position.distance_to(global_position) <= _reach_to(_target) + GUARD_RANGE


func _raise_guard() -> void:
	var item := _guard_item()
	if item == null:
		return
	_guard_up = true
	_guard_wait = -1.0
	gear.guard.item = item
	gear.guard.raise()
	if item == gear.shield:
		_play(ANIM_SHIELD_RAISE, 0.1, true)
		_anim_player.speed_scale = GUARD_RAISE_SPEED
	else:
		_play(ANIM_WEAPON_GUARD, 0.12, true)


func _lower_guard() -> void:
	_guard_wait = -1.0
	if not _guard_up:
		return
	_guard_up = false
	gear.guard.lower()
	gear.guard.item = gear.shield
	_anim = &""


## Ha parado un golpe con el escudo: suena, salta alguna chispa si es metal y lo encaja.
func _on_guard_blocked(info: DamageInfo, _cost: float) -> void:
	var item := gear.guard.item
	if item == null:
		return
	CombatFx.play(item.guard_sound, info.point, {"pitch": _rng.randf_range(0.94, 1.06)})
	if item.guard_sound != &"block_wood":
		CombatFx.sparks(self, info.point, -info.direction, 0.6)
	if _guard_up and item == gear.shield:
		_play(ANIM_SHIELD_HIT, 0.05, true)
		_anim_player.speed_scale = GUARD_HIT_SPEED
	elif _guard_up:
		# Con el arma: encaja el golpe volviendo a la guardia.
		_play(ANIM_WEAPON_GUARD, 0.05, true)


## Sin aguante para pararlo: el escudo cede (lo que pasa del golpe lo hace tambalearse, _on_hit).
func _on_guard_broken(info: DamageInfo) -> void:
	CombatFx.play(&"guard_break", info.point)
	_lower_guard()


## Le han dado: un respingo (si no está a mitad de golpe), deja de hablar y se revuelve contra quien
## ha sido.
func _on_hit(info: DamageInfo, applied: float) -> void:
	_since_hit = 0.0
	_chatting = false
	# Trepando aguanta: no se suelta ni se revuelve.
	if _climbing:
		return
	# Sentado en su bancada aguanta: no se levanta a pelear (lo levanta una orden o caer malherido).
	if _seated:
		if not _lounging:
			return
		leisure.clear()
	if _target == null and info.source is NPCController and _alive(info.source as NPCController) \
			and mode != Mode.LEAVE and _retreat_left <= 0.0:
		_target = info.source as NPCController
		_show_weapon()
		_to_arms()
	# Lo parado con el escudo lo encaja (_on_guard_blocked); tensando el arco, un golpe le hace soltarlo.
	if applied > 0.0 and _draw_left >= 0.0:
		_cancel_draw()
	if applied > 0.0 and _attack_left <= 0.0 and health.health > 0.0 and info.guarded != Guard.Result.BLOCKED:
		_lower_guard()
		_flinch_left = FLINCH_TIME
		_play(ANIM_HIT, 0.05, true)


## Sin vida. El colono en la base muere (_die); el que va con el jugador cae y se queda en el suelo DOWN_TIME
## s (las fieras lo dejan: su vida está a cero) a la espera de levantarse o de que lo rematen (_lie).
func _on_down() -> void:
	var killer := health.last_attacker as NPCController
	if mode == Mode.SETTLE:
		_die(killer)
		return
	_downed_by = killer
	_down_for = 0.0
	stand_up()
	_end_climb(false)
	_down_left = DOWN_TIME
	_transfix_left = 0.0
	_transfix_from = null
	_target = null
	_ordered = false
	_lower_guard()
	_cancel_draw()
	_bow_out = false
	_attack_left = 0.0
	_hit_at = -1.0
	_flinch_left = 0.0
	_chatting = false
	_hurtbox.set_enabled(false)
	_armed_left = 0.0
	if _tool != null:
		_tool.visible = false
	_play(ANIM_DOWN, 0.15)
	notify(tr("COMPANION_DOWN") % String(resident.get("name", "")))


func _lie(up: Vector3, delta: float) -> void:
	_down_left -= delta
	_down_for += delta
	_move(Vector3.ZERO, 0.0, up, delta)
	_pose(up)
	var finisher := _finisher()
	if finisher != null and (_down_left <= 0.0 or (_down_for >= FINISH_AFTER and _free_to_finish(finisher))):
		_die(finisher)
		return
	if _down_left > 0.0:
		return
	_downed_by = null
	health.revive()
	health.health = MAX_HEALTH * RISE_HEALTH
	health.health_changed.emit(health.health, health.max_health)
	_hurtbox.set_enabled(true)
	_since_hit = 0.0
	_idle = 0.0
	_play(Villager.ANIM_IDLE, 0.8)


## Fuera de pelea: se recupera poco a poco y, si le hace falta, come algo de lo que lleva.
func _recover(delta: float) -> void:
	if health.is_dead or health.health >= health.max_health or _since_hit < REGEN_AFTER \
			or (mode == Mode.SETTLE and (meals.wanting() or warmth.cold)):
		return
	health.heal(REGEN * delta)
	_eat_left -= delta
	if _eat_left > 0.0 or health.get_health_ratio() >= EAT_BELOW:
		return
	_eat_left = EAT_EVERY
	for group in [&"cooked", &"remedy"]:
		for item in pack.get_all_items():
			if item == null or item.data.category != ItemData.Category.CONSUMABLE \
					or ItemTaxonomy.group_of(item.data) != group:
				continue
			pack.remove_item(item.data, 1)
			health.heal(HEAL_FOOD if group == &"cooked" else HEAL_REMEDY)
			return


# --- En la base -----------------------------------------------------------------------------------

## Un paso de su vida en la base: [hacia dónde, a qué velocidad].
func _live(delta: float) -> Array:
	# Le ha llamado la campana: antes que nada, allí.
	if _muster.is_finite():
		var called := _go_muster(delta)
		if not called.is_empty():
			return called
	# Lo han mandado volver a su base: va derecho a ella, trotando.
	if homing:
		var home := _terrain.global_transform * base
		if (home - global_position).slide(up_direction).length() > HOME_NEAR:
			_chore = Chore.STAND
			_chore_left = 0.0
			_travel = 0.0
			return [steer(home, HOME_NEAR * 0.8, delta), JOG_SPEED]
		homing = false
	# Acaba de comer o beber: se queda un rato allí.
	if _meal_left > 0.0:
		_meal_left -= delta
		leisure.gesture(delta)
		return [Vector3.ZERO, 0.0]
	# Con hambre o sed, antes de nada al comedero o al bebedero (SettlerMeals.trip).
	if _chore != Chore.SLEEP and meals.trip != null:
		var meal := _go_eat(delta)
		if not meal.is_empty():
			return meal
	# Con frío, al fuego hasta entrar en calor; luego sigue con lo suyo.
	var was_warming := leisure.warming
	if _chore != Chore.SLEEP and leisure.warm_up():
		if not was_warming:
			work.interrupt()
		var thawing := leisure.step(delta)
		if not thawing.is_empty():
			return thawing
	if _chore != Chore.SLEEP and work.on_duty(_hour()):
		_chore = Chore.STAND
		_chore_left = 0.0
		_look = Vector3.INF
		return work.step(delta)
	if _chore != Chore.SLEEP:
		var fetching := work.off_duty_step(delta)
		if not fetching.is_empty():
			_chore = Chore.STAND
			_chore_left = 0.0
			_look = Vector3.INF
			return fetching
		var resting := leisure.step(delta)
		if not resting.is_empty():
			return resting
	if _chore == Chore.WALK:
		var to := _terrain.global_transform * _spot - global_position
		var up := up_direction
		var spot := _terrain.global_transform * _spot
		# Si no llega ni por un camino (STUCK_TELEPORT s atascado tras los intentos), hace allí lo suyo.
		if (to - up * to.dot(up)).length() < ARRIVE or (_stuck > STUCK_TELEPORT and _path_tries >= PATH_TRIES):
			_stuck = 0.0
			_arrive()
			return [Vector3.ZERO, 0.0]
		return [steer(spot, ARRIVE, delta), WALK_SPEED]
	_chore_left -= delta
	var night := work.sleeps(_hour())
	if _chore == Chore.SLEEP:
		_bed_fit_left -= delta
		_sleep_routine.update(delta)
		if _sleep_routine.done():
			_wake()
			_decide()
		elif not night and _sleep_routine.asleep():
			_sleep_routine.get_up()
	elif night or _chore_left <= 0.0:
		_decide()
	if _chore == Chore.SIT and _look.is_finite():
		_face(_terrain.global_transform * _look - global_position, delta)
	return [Vector3.ZERO, 0.0]


## Un paso hacia el comedero o el bebedero (SettlerMeals.trip): [hacia dónde, a qué velocidad], o []
## si ya no va. Al llegar come o bebe allí y se queda un rato de pie,
## de cara a él.
func _go_eat(delta: float) -> Array:
	var at := meals.trip
	if not is_instance_valid(at) or not at.is_inside_tree() or at.is_queued_for_deletion():
		meals.trip = null
		_meal_time = 0.0
		return []
	if _meal_time == 0.0:
		# Deja lo que tenía a medias (el golpe); al volver sigue con su trabajo.
		work.interrupt()
		_chore = Chore.STAND
		_chore_left = 0.0
	_meal_time += delta
	var to := (at.global_position - global_position).slide(up_direction)
	if to.length() > MEAL_REACH or not GroundPath.accessible(self, global_position, at.global_position, up_direction, at):
		if _meal_time < MEAL_GIVE_UP:
			return [steer(at.global_position, MEAL_REACH * 0.8, delta, false, at), WALK_SPEED]
		work.skip_access(at)
		meals.trip = null
		_meal_time = 0.0
		return []
	_meal_time = 0.0
	_face(to, delta)
	var plate := SettlerMeals.best_food((at as Storage).inventory) if at is Storage \
		else ItemCatalog.get_item(AleBarrel.ALE if at is AleBarrel else SettlerLeisure.DRINK_ITEM)
	var before := meals.fed + meals.watered
	meals.arrive()
	if meals.fed + meals.watered > before:
		leisure.serve(plate)
	# Descansando se lo lleva junto al fuego; en horas de trabajo lo toma allí mismo, de pie.
	var stay := 1.5 if SettlerLeisure.resting_hour(_hour()) and not work._duty_at(_hour()) else MEAL_TIME
	_rest(Chore.STAND, 0.0 if stay < MEAL_TIME else MEAL_TIME)
	_meal_left = stay
	return [Vector3.ZERO, 0.0]


## Lo siguiente, según la hora: de noche a dormir, en los descansos a comer, a beber y junto al fuego
## (SettlerLeisure) y si no, por la base.
func _decide() -> void:
	_look = Vector3.INF
	var h := _hour()
	var to_local := _terrain.global_transform.affine_inverse()
	var fire := _fire()
	if work.sleeps(h):
		_bed = _own_bed()
		if _bed != null:
			var foot := _bed.global_position + _bed.global_basis.z * SettlementVillage.BED_FOOT
			_walk_to(to_local * foot, Chore.SLEEP)
		elif fire != null:
			_walk_to(to_local * _ring_spot(fire), Chore.SLEEP)
		else:
			_walk_to(_roam_spot(), Chore.SLEEP)
		return
	if leisure.plan(h):
		_rest(Chore.STAND, 0.0)
		return
	var roll := _rng.randf()
	if roll < 0.5:
		_walk_to(_roam_spot(), Chore.STAND)
	elif roll < 0.75:
		_rest(Chore.SIT, _rng.randf_range(Villager.SIT_TIME.x, Villager.SIT_TIME.y))
	else:
		_rest(Chore.STAND, _rng.randf_range(Villager.STAND_TIME.x, Villager.STAND_TIME.y))


func _walk_to(spot: Vector3, then: Chore) -> void:
	_chore = Chore.WALK
	_spot = spot
	_then = then
	_stuck = 0.0


func _arrive() -> void:
	match _then:
		Chore.SLEEP:
			_lie_down()
		Chore.SIT:
			_rest(Chore.SIT, _rng.randf_range(Villager.SIT_TIME.x, Villager.SIT_TIME.y))
		_:
			_rest(Chore.STAND, _rng.randf_range(Villager.STAND_TIME.x, Villager.STAND_TIME.y))


func _rest(chore: Chore, time: float) -> void:
	_chore = chore
	_chore_left = time


## Se tumba en su petate (si aún está) o donde está.
func _lie_down() -> void:
	_chore = Chore.SLEEP
	_shape.disabled = true
	velocity = Vector3.ZERO
	_sleep_routine.lie_down()
	_anim = &""
	_bed_fit_left = 0.0
	if _bed != null and is_instance_valid(_bed) and _bed.is_inside_tree():
		var up := (_bed.global_position - _terrain.global_position).normalized()
		global_position = _bed.global_position + up * Villager.BED_HEIGHT
		_forward = _tangent(_bed.global_basis.z)
		reset_physics_interpolation()


## Acostado: se apoya en el petate (o en el suelo) con la pose que se ve (Villager.bed_fit). Cambiando de
## pose, a cada una; dormido y quieto, de vez en cuando.
func _on_skeleton_updated() -> void:
	gear.place()
	if _chore != Chore.SLEEP:
		return
	if not _sleep_routine.settling():
		if _bed_fit_left > 0.0:
			return
		_bed_fit_left = Villager.BED_FIT_EVERY
	global_position += up_direction * Villager.bed_fit(_model, up_direction)


## Se levanta: de pie a los pies del petate.
func _wake() -> void:
	if _chore != Chore.SLEEP:
		return
	_sleep_routine.reset()
	_rest(Chore.STAND, 2.0)
	_shape.disabled = false
	if _bed != null and is_instance_valid(_bed) and _bed.is_inside_tree():
		var up := (_bed.global_position - _terrain.global_position).normalized()
		global_position = _bed.global_position + _bed.global_basis.z * SettlementVillage.BED_FOOT + up * 0.05
		reset_physics_interpolation()
	_bed = null


## A pelear: deja lo que hace en la base.
func _to_arms() -> void:
	_wake()
	_look = Vector3.INF
	if mode == Mode.SETTLE:
		_rest(Chore.STAND, 2.0)


func _leave_base() -> void:
	homing = false
	_muster = Vector3.INF
	# Sentado en la iglesia se levanta (el banco no es suyo fuera de la base).
	if _on_bench and bench is ChurchSeat:
		stand_up()
	_drop_pew()
	if mode == Mode.SETTLE and base.is_finite():
		return_base = base
		return_work = work.save_data()
	work.clear()
	_wake()
	_look = Vector3.INF
	_chore = Chore.STAND
	base = Vector3.INF


# --- Trabajo (SettlerWork) -----------------------------------------------------------------------


## Para los viajes de trabajo que cruzan una muralla calcula los pasos una vez por
## destino. El buscador local solo tiene que llegar al siguiente, aunque quede a más de 35 m.
func steer(dest: Vector3, reach: float, delta: float, moving := false,
		target: Node3D = null, work_trip := false) -> Vector3:
	if (target == null and not work_trip) or _swimming:
		_wall_dest = Vector3.INF
		_wall_route.clear()
		return super.steer(dest, reach, delta, moving, target, work_trip)
	var local := _terrain.to_local(dest)
	var target_id := _steer_key(target, work_trip)
	var slack := _steer_slack(dest, moving)
	if not _wall_dest.is_finite() or _wall_dest.distance_to(local) > slack \
			or _path_target != target_id or not _path_dest.is_finite():
		_wall_dest = local
		_wall_retried = false
		_wall_step = 0
		_wall_route.clear()
		if get_tree().has_group(Wall.GROUP):
			_wall_route = WallRoute.new().find(_terrain, _terrain.to_local(global_position), local)
	elif _path_failed and not _wall_retried and _wall_step < _wall_route.size():
		# Si cerraron el paso durante el viaje, prueba otro una sola vez. No reiniciar
		# el plazo en cada búsqueda local si sigue atrapado en el mismo sitio.
		_wall_retried = true
		var alternate := WallRoute.new().find(_terrain, _terrain.to_local(global_position), local)
		if not alternate.is_empty() and alternate != _wall_route.slice(_wall_step):
			_wall_route = alternate
			_wall_step = 0
			_path_dest = Vector3.INF
			work._approach_for = null
	while _wall_step < _wall_route.size():
		var next := _terrain.to_global(_wall_route[_wall_step])
		var distance := (next - global_position).slide(up_direction).length()
		if distance > WALL_WAYPOINT:
			if distance < WallDesign.THICKNESS.y + DOOR_OPEN + WallRoute.MARGIN and _path.is_empty():
				_steer_path(next)
			return super.steer(next, WALL_WAYPOINT, delta, false, target, work_trip)
		_wall_step += 1
		_path_dest = Vector3.INF
	return super.steer(dest, reach, delta, moving, target, work_trip)


## Lo que le queda hasta [dest] (m): por el camino, si va por uno; si no, en línea recta.
func steer_remaining(dest: Vector3) -> float:
	var up := up_direction
	if _wall_step >= _wall_route.size() and _path_index >= _path.size():
		return (dest - global_position).slide(up).length()
	var from_local := _terrain.global_transform
	var total := 0.0
	var last := global_position
	for i in range(_path_index, _path.size()):
		var point := from_local * _path[i]
		total += (point - last).slide(up).length()
		last = point
	for i in range(_wall_step, _wall_route.size()):
		var point := from_local * _wall_route[i]
		total += (point - last).slide(up).length()
		last = point
	return total + (dest - last).slide(up).length()


## Abre la puerta cerrada que haya entre él y [next] (el siguiente punto del camino), si está cerca.
func _open_doors(next: Vector3) -> void:
	for node in get_tree().get_nodes_in_group(WoodenDoor.GROUP):
		var door := node as WoodenDoor
		if door == null or door.open_side != 0 or door.global_position.distance_to(global_position) > DOOR_OPEN + 1.5:
			continue
		var size := GroundPath.door_size(door)
		var frame := door.closed_frame()
		if frame.basis.y.dot(up_direction) < 0.9 or size.y < Villager.BODY_HEIGHT:
			continue
		# Cruzar el plano del hueco, no solo pasar cerca por la calle o por otra planta.
		var local := frame.affine_inverse()
		var a := local * global_position
		var b := local * next
		if absf(a.y) > 0.9 or absf(a.z) > DOOR_OPEN + size.x * 0.5 or absf(a.z - b.z) < 0.01:
			continue
		var t := a.z / (a.z - b.z)
		if t >= 0.0 and (t <= 1.0 or absf(b.z) < GroundPath.CELL) and absf(lerpf(a.x, b.x, t)) <= size.x * 0.5 + 0.01:
			door.toggle(global_position)
			if not _opened_doors.has(door):
				_opened_doors.append(door)


## Cierra las que abrió al quedar lejos de ellas.
func _close_doors() -> void:
	for i in range(_opened_doors.size() - 1, -1, -1):
		var door := _opened_doors[i]
		if not is_instance_valid(door):
			_opened_doors.remove_at(i)
			continue
		var frame := door.passage_frame()
		if frame.origin.distance_to(global_position) > DOOR_CLOSE:
			var half := GroundPath.door_size(door).x * (1.0 if door.paired else 0.5)
			var side := frame.basis.x * half
			var occupied := false
			for node in get_tree().get_nodes_in_group(GROUP):
				if node == self:
					continue
				var feet := (node as Node3D).global_position
				var threshold := Geometry3D.get_closest_point_to_segment(feet, frame.origin - side, frame.origin + side)
				if feet.distance_to(threshold) < DOOR_OPEN:
					occupied = true
					break
			if occupied:
				continue
			if door.open_side != 0:
				door.toggle(global_position)
			_opened_doors.remove_at(i)


## Pone [data] en la mano, a la vista.
func hold_work_tool(data: ItemData) -> void:
	_bow_out = false
	if data != _weapon or _tool == null:
		_weapon = data
		_tool = Villager.hold(_model, data.scene_path)
	_armed_left = ARMED_TIME
	if _tool != null:
		_tool.visible = true


## Un golpe de trabajo: [anim] a [speed]; mientras, no se cambia de animación (set_busy).
func play_work(anim: StringName, speed: float) -> void:
	_play(anim, 0.12, true)
	_anim_player.speed_scale = speed


## Si tiene el clip [anim] (p. ej. los empalmados de AnimSplice).
func has_anim(anim: StringName) -> bool:
	return _anim_player.has_animation(anim)


## Ocupado [time] s en un golpe: el movimiento no le cambia la animación.
func set_busy(time: float) -> void:
	_attack_left = time
	_hit_at = -1.0


## Un aviso en la barra del jugador.
func notify(text: String) -> void:
	var hotbar: Node = _player.get("hotbar") if _player != null and is_instance_valid(_player) else null
	if hotbar != null:
		hotbar.notify(text)


## Su árbol ha caído (TreeFelling._fell).
func on_felled(falling: FallingTree) -> void:
	work.on_felled(falling)


## Cada paso: los árboles que caen ahora (FallingTree.HAZARD). De cada uno decide una vez si se da
## cuenta (hear_chance; al que lo tala no le hace falta: ya se aparta). Si se ha dado cuenta y está en su
## camino, se aparta (dodge_fall); si no está pero va a meterse (donde estará en LOOK_AHEAD s), se para
## fuera hasta que caiga (_hold_for).
func _watch_falls() -> void:
	var falling := get_tree().get_nodes_in_group(FallingTree.HAZARD)
	if falling.is_empty():
		if not _heard.is_empty():
			_heard.clear()
		_hold_for = null
		return
	if _hold_for != null and (not is_instance_valid(_hold_for) or not _hold_for.is_in_group(FallingTree.HAZARD)):
		_hold_for = null
	if _flee.is_finite():
		return
	for node in falling:
		var tree := node as FallingTree
		if tree == null or tree._chopper == self:
			continue
		var id := tree.get_instance_id()
		if not _heard.has(id):
			_heard[id] = _rng.randf() < hear_chance(global_position.distance_to(tree.hazard_a), _chore == Chore.SLEEP)
		if not _heard[id]:
			continue
		if dodge_fall(tree.hazard_a, tree.hazard_b, tree.hazard_half):
			_hold_for = null
			return
		var ahead := global_position + velocity.slide(up_direction) * LOOK_AHEAD
		if in_fall_path(tree.hazard_a, tree.hazard_b, tree.hazard_half, ahead):
			_hold_for = tree
			return


## Lo probable que es oír caer un árbol a [distance] m (dormido, [asleep], la mitad).
static func hear_chance(distance: float, asleep: bool) -> float:
	var chance := HEAR_SURE_CHANCE if distance <= HEAR_SURE \
		else remap(minf(distance, HEAR_RANGE), HEAR_SURE, HEAR_RANGE, HEAR_SURE_CHANCE, 0.0)
	return chance * (0.5 if asleep else 1.0)


## Si [at] está en el camino del árbol que cae de [a] a [b] con [half] m a cada lado (no detrás del
## tocón ni más allá de la punta con su copa).
func in_fall_path(a: Vector3, b: Vector3, half: float, at: Vector3) -> bool:
	var up := up_direction
	var axis := (b - a).slide(up)
	var length := axis.length()
	if length < 0.1:
		return false
	var dir := axis / length
	var rel := (at - a).slide(up)
	var t := rel.dot(dir)
	if t < -half * 0.5 or t > length + half:
		return false
	return (rel - dir * t).length() <= half + Villager.BODY_RADIUS + FLEE_MARGIN


## Si está en el camino del árbol que cae (in_fall_path), echa a correr para salirse. Falso si no
## estaba en su camino.
func dodge_fall(a: Vector3, b: Vector3, half: float) -> bool:
	var up := up_direction
	var axis := (b - a).slide(up)
	var length := axis.length()
	if length < 0.1:
		return false
	var dir := axis / length
	var rel := (global_position - a).slide(up)
	var t := rel.dot(dir)
	# Detrás del tocón no le cae; más allá de la punta (con su copa), tampoco.
	if t < -half * 0.5 or t > length + half:
		return false
	var side := rel - dir * t
	var reach := half + Villager.BODY_RADIUS + FLEE_MARGIN
	if side.length() > reach:
		return false
	var away := side.normalized() if side.length() > 0.05 else dir.cross(up).normalized() * (1.0 if _rng.randf() < 0.5 else -1.0)
	# Por lo más corto: de lado o, cerca de la base, detrás del tocón.
	var sideways := reach - side.length()
	var backwards := t + half * 0.5 + Villager.BODY_RADIUS
	var spot := a + dir * clampf(t, 0.0, length) + away * (reach + FLEE_EXTRA)
	if backwards < sideways:
		spot = a + side - dir * (half * 0.5 + Villager.BODY_RADIUS + FLEE_EXTRA)
	_flee = _terrain.global_transform.affine_inverse() * spot
	_flee_wait = _rng.randf_range(FLEE_REACT.x, FLEE_REACT.y)
	_flee_left = FLEE_TIME
	return true


## Reacciona al árbol que cae: lo deja todo (sentado, dormido, el golpe de trabajo a medias, la pelea)
## y sale ya a la carrera, sin ir acelerando.
func _start_flee(up: Vector3) -> void:
	stand_up()
	_wake()
	_chore = Chore.STAND
	work.interrupt()
	_lower_guard()
	_cancel_draw()
	_attack_left = 0.0
	_hit_at = -1.0
	_flinch_left = 0.0
	_target = null
	_ordered = false
	_chatting = false
	var heading := _tangent(_terrain.global_transform * _flee - global_position)
	velocity = heading * SPRINT_SPEED + up * velocity.dot(up)
	_anim = &""


## Un paso corriendo a apartarse: derecho y a la carrera (no hay tiempo para buscar camino).
func _run_from_tree(delta: float) -> Array:
	_flee_left -= delta
	var spot := _terrain.global_transform * _flee
	var to := (spot - global_position).slide(up_direction)
	if to.length() < 0.4 or _flee_left <= 0.0:
		_flee = Vector3.INF
		return [Vector3.ZERO, 0.0]
	return [_tangent(to), SPRINT_SPEED]


## La fiera que lo ha tumbado, si puede rematarlo: viva, a menos de FINISH_REACH m y sin huir. null si no
## (la han matado, espantado o se ha ido lejos).
func _finisher() -> NPCController:
	var beast := _downed_by
	if not _alive(beast) or not beast.active or beast.global_position.distance_to(global_position) > FINISH_REACH:
		return null
	var ai := beast.ai_controller
	if ai != null and ai.get_current_state() == &"FleeState":
		return null
	return beast


## Si [beast] no pelea con nadie más (ni con el jugador): entonces viene a rematarlo sin esperar.
static func _free_to_finish(beast: NPCController) -> bool:
	var ai := beast.ai_controller
	if ai == null or ai.target == null or not is_instance_valid(ai.target):
		return true
	return not (ai.get_node_or_null(NodePath(ai.get_current_state())) is CreatureCombatState)


## Le cae un árbol encima (FallingTree): muere.
func crush() -> void:
	_die(null, true)


## Si al morir vuelve a la base al rato (SettlementCompanions): vive en ella o va con el jugador desde ella.
func is_settler() -> bool:
	return mode == Mode.SETTLE or return_base.is_finite()


## Si, retenido a bordo, puede ir a por [creature]: con el arco, siempre; cuerpo a cuerpo, si está en el
## barco o pegada al casco (DECK_REACH m: la que trepa).
func _deck_reach(creature: NPCController) -> bool:
	if not is_kept_aboard() or _can_shoot():
		return true
	return _kept.contains_point(creature.global_position, DECK_REACH)


## Nadando, se lo lleva al fondo [killer] (un esbirro: Minion._try_snatch): muere sin dejar cuerpo, se
## hunde forcejeando SINK_TIME s y desaparece. Falso si no está nadando o ya está muerto.
func drag_under(killer: Node3D) -> bool:
	if dead or not _swimming or killer == null:
		return false
	_die(null, false, true)
	return true


## Hundiéndose: baja y forcejea hasta perderse de vista; luego se va.
func _sink(up: Vector3, delta: float) -> void:
	_sink_left -= delta
	var side := global_basis.x.slide(up).normalized()
	var thrash := sin(_sink_left * 19.0) * SINK_THRASH * clampf(_sink_left / SINK_TIME, 0.0, 1.0)
	global_position += (-up * SINK_SPEED + side * thrash * 6.0) * delta
	if _sink_left <= 0.0:
		queue_free()


## Muere: a manos de [killer] (una fiera; si come carne, se lo come: NpcDevouring), aplastado
## ([crushed]) o arrastrado al fondo ([taken], drag_under: sin cuerpo). Lo que lleva en el morral queda en
## un saco junto a él (DeathLoot.spawn_for); lo puesto, en el cuerpo. En cuanto sus restos ocupan su
## sitio, se va.
func _die(killer: NPCController, crushed := false, taken := false) -> void:
	if dead:
		return
	dead = true
	_downed_by = null
	leisure.clear()
	stand_up()
	_end_climb(false)
	work.stop()
	_wake()
	_lower_guard()
	_cancel_draw()
	_bow_out = false
	_target = null
	_chatting = false
	_attack_left = 0.0
	_down_left = 0.0
	_hurtbox.set_enabled(false)
	health.health = 0.0
	health.health_changed.emit(health.health, health.max_health)
	_armed_left = 0.0
	if _tool != null:
		_tool.visible = false
	_gone_left = GONE_TIME
	collision_layer = 0
	# Sus restos los llevan otros (NpcDevouring), con sus mallas y su esqueleto.
	detail.release()
	_play(ANIM_DOWN, 0.1)
	var who := String(resident.get("name", ""))
	var content: Array[InventoryItem] = []
	for item in pack.get_all_items():
		if item != null:
			content.append(item)
	pack.clear()
	DeathLoot.spawn_for(get_tree().current_scene, who, content, global_transform)
	if taken:
		_sink_left = SINK_TIME
		_shape.disabled = true
		velocity = Vector3.ZERO
		_play(ANIM_SWIM, 0.1)
	else:
		var skeleton := _model.get_node_or_null("Armature/Skeleton3D") as Skeleton3D
		NpcDevouring.begin(self, skeleton, _model, killer, -up_direction * gravity,
			StringName(resident.get("sex", &"")) == &"female", queue_free)
	if crushed:
		notify(tr("SETTLER_CRUSHED") % who)
	elif is_settler():
		notify(tr("SETTLER_DIED") % who)
	else:
		notify(tr("COMPANION_DIED") % who)


## La hora solar de la base (sin sol, mediodía).
func _hour() -> float:
	var h := Seasons.solar_hour(base)
	return 12.0 if is_nan(h) else h


## Si tiene dónde dormir: el petate en que duerme o uno libre cerca de su base (si no, en el suelo).
func has_bed() -> bool:
	if _bed != null and is_instance_valid(_bed) and _bed.is_inside_tree():
		return true
	return base.is_finite() and _free_bed() != null


## El petate más cercano a la base que no use otro compañero, o null.
func _free_bed() -> Bedroll:
	var center := _terrain.global_transform * base
	var taken := {}
	var owned := {}
	for node in get_tree().get_nodes_in_group(GROUP):
		var other := node as Companion
		if other == null or other == self:
			continue
		if other._bed != null:
			taken[other._bed] = true
		if other.bed_id != "" and other.mode == Mode.SETTLE and not other.dead:
			owned[other.bed_id] = true
	var best: Bedroll
	var best_distance := BASE_RADIUS
	for node in get_tree().get_nodes_in_group(Bedroll.GROUP):
		var bed := node as Bedroll
		if bed == null or not bed.is_inside_tree() or bed.is_queued_for_deletion() or taken.has(bed):
			continue
		var d := bed.global_position.distance_to(center)
		if bed.entity_id == bed_id and bed_id != "" and d < BASE_RADIUS:
			return bed
		if owned.has(bed.entity_id):
			continue
		if d < best_distance:
			best = bed
			best_distance = d
	return best


## Donde hace su vida (mundo): su petate (el suyo o el que le tocaría esta noche) o, sin ninguno, la base.
## INF si no vive en ninguna.
func living_position() -> Vector3:
	var home := base_position()
	if not home.is_finite():
		return home
	var bed := _bed if _bed != null and is_instance_valid(_bed) and _bed.is_inside_tree() else _free_bed()
	return bed.global_position if bed != null else home


## Su petate de siempre: el que hizo suyo o, si ya no está, otro de los que no son de nadie (y lo hace suyo).
func _own_bed() -> Bedroll:
	var bed := _free_bed()
	bed_id = bed.entity_id if bed != null else ""
	return bed


## Si tiene un petate suyo en la base.
func has_own_bed() -> bool:
	return bed_id != "" and PlacedStructure.with_id(get_tree(), Bedroll.GROUP, bed_id) != null


## La hoguera encendida más cercana a la base, o null.
func _fire() -> Campfire:
	var center := _terrain.global_transform * base
	var best: Campfire
	var best_distance := BASE_RADIUS
	for node in get_tree().get_nodes_in_group(Campfire.GROUP):
		var fire := node as Campfire
		if fire == null or not fire.lit or not fire.is_inside_tree():
			continue
		var d := fire.global_position.distance_to(center)
		if d < best_distance:
			best = fire
			best_distance = d
	return best


## Un sitio alrededor de [fire] (mundo).
func _ring_spot(fire: Campfire) -> Vector3:
	var up := (fire.global_position - _terrain.global_position).normalized()
	var side := up.cross(Vector3.UP if absf(up.y) < 0.99 else Vector3.RIGHT).normalized()
	return fire.global_position + side.rotated(up, _rng.randf() * TAU) * _rng.randf_range(FIRE_RING.x, FIRE_RING.y)


## Un sitio de la base para pasear (marco del terreno).
func _roam_spot() -> Vector3:
	var home := living_position()
	var center := _terrain.global_transform.affine_inverse() * home if home.is_finite() else base
	var up := center.normalized()
	var side := up.cross(Vector3.UP if absf(up.y) < 0.99 else Vector3.RIGHT).normalized()
	return center + side.rotated(up, _rng.randf() * TAU) * ROAM * sqrt(_rng.randf())


## La herramienta de su oficio (SettlementPopulation: "job"), o null.
func _job_tool() -> ItemData:
	var job: Dictionary = resident.get("job", {})
	return ItemCatalog.get_item(StringName(job.tool)) if job.has("tool") else null


## Si [data] sirve para golpear con la derecha: un arma o una herramienta con daño que no se dispara.
static func _strikes_with(data: ItemData) -> bool:
	if data == null or data.damage <= 0 or data.is_left_handed() or data.ammo_id != &"":
		return false
	if data.category == ItemData.Category.WEAPON:
		return data.weapon_type != ItemData.WeaponType.CANNON
	return data.category == ItemData.Category.TOOL and data.tool_type != ItemData.ToolType.TORCH \
		and data.tool_type != ItemData.ToolType.FISHING_ROD


## El que el jugador tiene delante en [at] mirando hacia [look] (como Villager.find), o null.
static func find(tree: SceneTree, at: Vector3, look: Vector3, reach := 2.6) -> Companion:
	return Villager.nearest(tree, GROUP, at, look, reach) as Companion


# --- En una bancada -------------------------------------------------------------------------------

## A sentarse en [b] (RowingBench): espera allí sentado (Mode.WAIT) hasta que se le diga que siga.
## Va andando y se sienta; si no llega en BOARD_TIME s, aparece sentado. Falso si no puede.
func board(b: RowingBench) -> bool:
	if b == null or dead or _down_left > 0.0 or mode == Mode.LEAVE or not b.is_free_for(self):
		return false
	if b == bench and _on_bench:
		return true
	stand_up()
	_leave_base()
	_target = null
	_ordered = false
	_chatting = false
	_goto = Vector3.INF
	mode = Mode.WAIT
	_idle = 0.0
	bench = b
	_on_bench = true
	b.occupant = self
	b.seated = false
	_board_left = BOARD_TIME
	_stuck = 0.0
	_path_dest = Vector3.INF
	return true


## Si va sentado en una bancada.
func is_seated() -> bool:
	return _seated


## Si va sentado a un remo.
func is_rowing() -> bool:
	return _seated and is_instance_valid(bench) and bench.has_oar()


## La bancada que tiene (sentado o yendo a ella), o null. Los bancos de la iglesia no cuentan (no se
## guardan ni son de «A los bancos»: church_seat).
func seat() -> RowingBench:
	return bench if _on_bench and not _lounging and is_instance_valid(bench) and not bench is ChurchSeat else null


## Si está sentado a descansar en un banco o a una mesa (lounge).
func is_lounging() -> bool:
	return _seated and _lounging


## Se sienta a descansar en [b] (SettlerLeisure), desde donde está. No es una orden: no espera ni se guarda.
func lounge(b: RowingBench) -> void:
	bench = b
	_on_bench = true
	_lounging = true
	b.occupant = self
	_sit(true)


## Un paso sentado a descansar: vigila, come y vive como de pie. Falso si se levanta: le toca otra cosa.
func _lounge_step(delta: float, distance: float) -> bool:
	_recover(delta)
	_tick_life(delta, true)
	if _say_left > 0.0:
		_say_left -= delta
	if not _chatting:
		_scan_left -= delta
		if _scan_left <= 0.0:
			_scan_left = SCAN_INTERVAL
			_scan(distance)
	var h := _hour()
	var stays := mode == Mode.SETTLE and _target == null and distance <= FREEZE and not _muster.is_finite() \
		and not homing and not _goto.is_finite() and not (_flee.is_finite() and _flee_wait <= 0.0)
	if stays and _chatting:
		return true
	if stays and not work.sleeps(h) and (meals.trip == null or not leisure._servings.is_empty()) \
			and (leisure.warm_up() if leisure.warming else not work.on_duty(h)) and leisure.lounge(delta):
		return true
	leisure.clear()
	if _lounging:
		stand_up()
	return false


## Lo que le pasa por vivir en la base: el hambre, la sed, el frío y el luto.
func _tick_life(delta: float, near: bool) -> void:
	meals.tick(delta, near)
	warmth.tick(delta, near)
	bonds.tick(delta)


## Guarda lo que lleve en la mano.
func _stow() -> void:
	_armed_left = 0.0
	if _tool != null:
		_tool.visible = false


## Al cargar: se sentará en la bancada [id] (entity_id) en cuanto aparezca, si aparece pronto.
## Mientras la busca va sin colisión y quieto: se guardó sentado, con la cápsula metida en la
## cubierta, y un CharacterBody solapado con el casco lo empuja como un muro y lo lanza por el aire.
func sit_on_load(id: String) -> void:
	_pending_bench = id
	_pending_left = PENDING_BENCH_TIME
	_shape.disabled = true
	velocity = Vector3.ZERO


## Se levanta de su bancada (o deja de ir a ella) y queda de pie delante de ella.
func stand_up() -> void:
	if _pending_bench != "":
		_pending_bench = ""
		_shape.disabled = _seated
		if not _seated:
			_unbury()
	if not _on_bench:
		return
	var b := bench if is_instance_valid(bench) else null
	bench = null
	_on_bench = false
	if b != null and b.occupant == self:
		b.occupant = null
		b.seated = false
	_lounging = false
	if not _seated:
		return
	_seated = false
	if _rowing_pose != null:
		_rowing_pose.active = false
		_rowing_pose.bench = null
	_sit_time = -1.0
	_shape.disabled = false
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
	velocity = Vector3.ZERO
	if b != null and b.is_inside_tree():
		global_position = b.global_transform * b.stand_point()
		_forward = _tangent(-b.global_basis.z)
	# Delante de la bancada puede haber otra bancada, un remo o la borda.
	_unbury()
	_pose((global_position - _terrain.global_position).normalized())
	reset_physics_interpolation()
	_play(Villager.ANIM_IDLE, 0.3)


func _find_pending_bench(delta: float) -> void:
	var b := RowingBench.find(get_tree(), _pending_bench)
	if b != null and b.is_free_for(self) and b.is_inside_tree():
		_pending_bench = ""
		if board(b):
			_sit(false)
		else:
			_shape.disabled = false
			_unbury()
		return
	_pending_left -= delta
	if _pending_left <= 0.0:
		# Se guardó sentado: su cápsula está metida en la cubierta.
		_pending_bench = ""
		_shape.disabled = false
		_unbury()


## Un paso hacia su bancada: [hacia dónde, a qué velocidad]. Al llegar (o al acabarse el tiempo) se sienta.
func _board(up: Vector3, delta: float) -> Array:
	_board_left -= delta
	var to := bench.global_position - global_position
	var flat := to.slide(up).length()
	if (flat < SEAT_REACH and absf(to.dot(up)) < 1.2) or _board_left <= 0.0:
		_sit(flat < SEAT_REACH * 2.0)
		return [Vector3.ZERO, 0.0]
	return [steer(bench.global_position, SEAT_REACH * 0.5, delta), WALK_SPEED if flat < JOG_FROM else JOG_SPEED]


## Un paso hacia el sitio al que va (go_to): [hacia dónde, a qué velocidad]. Al llegar (o al acabarse
## el tiempo) se queda allí esperando.
func _go(up: Vector3, delta: float) -> Array:
	_goto_left -= delta
	var spot := _terrain.global_transform * _goto
	var flat := (spot - global_position).slide(up).length()
	if flat < GOTO_REACH or _goto_left <= 0.0:
		_arrive_spot(false)
		return [Vector3.ZERO, 0.0]
	var heading := steer(spot, GOTO_REACH * 0.8, delta)
	var party := _party()
	if party != null:
		var push := party.apart_from(self, up)
		if push != Vector3.ZERO:
			heading = _tangent(heading + push * 0.5)
	return [heading, WALK_SPEED if flat < JOG_FROM else JOG_SPEED]


## Ya está (o, con [jump], aparece allí: lejos de la vista del jugador): espera en el sitio.
func _arrive_spot(jump: bool) -> void:
	if jump:
		var spot := _terrain.global_transform * _goto
		global_position = spot + (spot - _terrain.global_position).normalized() * 0.1
		reset_physics_interpolation()
	_goto = Vector3.INF
	_idle = 0.0
	_moving = false


## Se sienta en su bancada; con [walked], sentándose desde donde está (la del trono), y si no, de golpe.
func _sit(walked: bool) -> void:
	_seated = true
	bench.seated = true
	_target = null
	_lower_guard()
	_cancel_draw()
	_bow_out = false
	_moving = false
	_shape.disabled = true
	velocity = Vector3.ZERO
	_armed_left = 0.0
	if _tool != null:
		_tool.visible = false
	# Las caderas, en el asiento: se mide con la pose sentada puesta (como el jugador en el trono).
	_anim_player.speed_scale = 1.0
	_anim_player.play(ANIM_SEATED, 0.0)
	_anim_player.advance(0.0)
	var facing := Basis(Vector3.UP, PI)
	# La cadera debe quedar apoyada también en reposo, antes de que intervenga RowingPose.
	_seat_pose = Transform3D(facing, bench.seat_point() - facing * _hips_in_body())
	if _rowing_pose == null:
		_rowing_pose = RowingPoseScript.new()
		_rowing_pose.frame_node = self
		_model.get_node("Armature/Skeleton3D").add_child(_rowing_pose)
	_rowing_pose.bench = bench
	_rowing_pose.active = false
	_stand_pose = bench.global_transform.orthonormalized().affine_inverse() * global_transform
	_anim = &""
	if walked and _anim_player.has_animation(ANIM_SIT_DOWN):
		_play(ANIM_SIT_DOWN, 0.15)
		_sit_length = maxf(_anim_player.get_animation(ANIM_SIT_DOWN).length, 0.1)
		_sit_time = 0.0
	else:
		_play(ANIM_SEATED, 0.0)
		_sit_time = -1.0
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_seat_frame(0.0)


## Dónde quedan las caderas en su marco con su pose y sus proporciones (Villager.hips_in_body).
func _hips_in_body() -> Vector3:
	return Villager.hips_in_body(self, _model)


func _process(delta: float) -> void:
	_seat_frame(delta)
	var start := Time.get_ticks_usec()
	detail.advance(delta, _poses_matter())
	DebugStats.report_cost(&"companeros:anim", Time.get_ticks_usec() - start)


## Si algo de lo que hace se mide con sus huesos (el arco, el remo) o le va en ello la pose de cada
## fotograma (peleando): se anima entero aunque no se vea.
func _poses_matter() -> bool:
	return _target != null or _attack_left > 0.0 or _aim > 0.0 or _sit_time >= 0.0 or is_rowing()


## Sentado va pegado a la bancada en cada fotograma (con la pose interpolada del barco: en el paso
## de física iría un paso por detrás y resbalaría sobre el asiento al navegar).
func _seat_frame(delta: float) -> void:
	if not _seated or not is_instance_valid(bench) or not bench.is_inside_tree():
		return
	var frame := bench.get_global_transform_interpolated().orthonormalized()
	if _sit_time >= 0.0:
		_sit_time += delta
		var s := smoothstep(0.0, 1.0, clampf(_sit_time / _sit_length, 0.0, 1.0))
		global_transform = frame * _stand_pose.interpolate_with(_seat_pose, s)
		if _sit_time >= _sit_length:
			_sit_time = -1.0
			_play(ANIM_SEATED, 0.3)
		return
	global_transform = frame * _seat_pose
	_rowing_pose.active = bench.has_oar()
	_forward = _tangent(global_basis.z)
	if _chatting:
		return
	var body := bench.ship()
	var oars := body.oars() if body != null else null
	if oars != null and oars.direction != 0 and bench.is_rowing() and _anim_player.has_animation(ANIM_ROW):
		_play(ANIM_ROW, 0.3)
		_anim_player.speed_scale = 0.0
		var length := _anim_player.get_animation(ANIM_ROW).length
		_anim_player.seek(fposmod(oars.phase() + ROW_PHASE, 1.0) * length, true)
	elif _anim != ANIM_SEATED:
		_play(ANIM_SEATED, 0.3)


# --- Lo suyo de CompanionBody ---------------------------------------------------------------------

## Siguiendo al jugador, si algo le corta el paso va primero por donde pasó él (SettlementCompanions.way_behind).
## Si por ahí tampoco avanza (steer vuelve a pedir camino antes de acabarlo), lo deja TRAIL_REST s y busca.
func _known_way(dest: Vector3, up: Vector3) -> PackedVector3Array:
	if mode != Mode.FOLLOW or _target != null or _swimming or is_kept_aboard():
		return PackedVector3Array()
	var now := Time.get_ticks_msec()
	if _on_trail and not _path.is_empty():
		_trail_rest = now + int(TRAIL_REST * 1000.0)
	_on_trail = false
	var party := _party()
	if now < _trail_rest or party == null or dest.distance_to(_player.global_position) > TRAIL_NEAR:
		return PackedVector3Array()
	var way := party.way_behind(global_position, func(at: Vector3) -> bool: return _walks_straight(at, up))
	_on_trail = not way.is_empty()
	return way


## Si su cuerpo pasa derecho de donde está a [at] (mundo), por encima de lo que sube de un escalón.
func _walks_straight(at: Vector3, up: Vector3) -> bool:
	var probe := CapsuleShape3D.new()
	probe.radius = GroundPath.RADIUS
	probe.height = Villager.BODY_HEIGHT - GroundPath.STEP
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = probe
	query.collision_mask = PhysicsLayers.WORLD
	query.exclude = [get_rid()]
	query.transform = Transform3D(Basis(Quaternion(Vector3.UP, up)),
		global_position + up * (GroundPath.STEP + probe.height * 0.5))
	query.motion = at - global_position
	return get_world_3d().direct_space_state.cast_motion(query)[0] >= 1.0


## Los del grupo piden camino de uno en uno.
func _takes_turns() -> bool:
	return mode == Mode.FOLLOW


func _jump_speed() -> float:
	return JUMP_SPEED


## Esquivando, el paso va a su velocidad desde el primer instante.
func _burst() -> bool:
	return _dodge_t >= 0.0


func _may_jump_to_player() -> bool:
	return mode == Mode.FOLLOW and _target == null


## Al echarse a nadar baja el escudo, guarda el arco, corta el golpe y deja el trabajo.
func _swim_changed(on: bool) -> void:
	_anim = &""
	if on:
		_lower_guard()
		_cancel_draw()
		_bow_out = false
		_attack_left = 0.0
		_hit_at = -1.0
		work.interrupt()


## Abre la puerta que tiene delante en el camino.
func _steer_path(point: Vector3) -> void:
	var frame := Engine.get_physics_frames()
	if frame >= _door_check:
		_door_check = frame + 3
		_open_doors(point)


## Cada uno del grupo prueba primero un ángulo distinto: no aparecen todos en el mismo sitio.
func _teleport_first() -> int:
	var party := _party()
	return maxi(party.follower_index(self), 0) if party != null else 0
