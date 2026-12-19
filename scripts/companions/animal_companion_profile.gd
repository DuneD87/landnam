class_name AnimalCompanionProfile
extends Resource

## Lo que hace distinta a cada mascota (AnimalCompanion): el perro Nuca, el gato... El código es el
## mismo; aquí van el modelo, sus clips, sus velocidades, a qué se atreve y cómo pelea. Ver
## data/companions/*.tres y docs/animal_companions.md.

## Lo que la distingue en la partida guardada (AnimalCompanions) y su nombre en el juego.
@export var id := &"pet"
@export var display_name := "Pet"

@export_group("Modelo")
## La escena del modelo (las mallas con sus materiales, el esqueleto y un AnimationPlayer), mirando a +Z,
## con los pies en el origen y ya a su tamaño de juego.
@export var model_scene: PackedScene
## Sus clips (tools/fauna/import_pet.sh), que se ponen en el AnimationPlayer del modelo.
@export var animations: AnimationLibrary
## El cuerpo que choca: una cápsula tumbada a lo largo (su radio y su largo, m) que toca el suelo.
## [body_height]: la altura (m) del centro del cuerpo, a donde se apunta.
@export var body_radius := 0.2
@export var body_length := 0.75
@export var body_height := 0.32
## La boca: el hueso del que cuelga lo que lleva (lo que caza) y dónde, en el marco del cuerpo (m: x a
## la derecha, y arriba, z adelante), si no tiene ese hueso.
@export var mouth_bone := &""
@export var mouth_offset := Vector3(0.0, 0.45, 0.45)
## Lo alto (m) a que salen su número de la rueda y lo que se apunta a él.
@export var mark_height := 0.9

@export_group("Clips")
## El nombre de cada clip en [animations]. Uno que falte (o vacío) cae en el siguiente que haya: el
## trote en el paso o el galope, el herido en nada, el malherido en el sentado...
@export var clip_idle := &"idle_alert"
@export var clip_sit := &"sit"
@export var clip_lie := &""
@export var clip_walk := &"walk"
@export var clip_trot := &"trot"
@export var clip_run := &"gallop"
@export var clip_swim := &"swim"
@export var clip_swim_idle := &"swim_idle"
@export var clip_jump := &"jump"
@export var clip_fall := &"fall_land"
@export var clip_bite := &"bite"
@export var clip_leap := &"bite_leap"
@export var clip_hurt := &"hurt"
@export var clip_down := &"down"
## Malherido en el suelo tras [clip_down] (en bucle: respira), y el que se levanta al acabar.
@export var clip_down_idle := &"down_idle"
@export var clip_rise := &"rise"
## Transiciones: antes de un clip en bucle, el que lleva a él desde estar de pie ({clip: entrada}).
@export var clip_intros := {&"sit": &"sit_down", &"lie": &"lie_down"}
@export var clip_eat := &"eat"
@export var clip_bark := &"growl"
## De pie con poca vida (por debajo de [hurt_idle_below] de la vida), en vez de clip_idle.
@export var clip_idle_hurt := &"idle_hurt"
@export var hurt_idle_below := 0.35
## De pie y quieta, olfatea el suelo cada [sniff_every] s (entre x e y).
@export var clip_sniff := &"sniff"
@export var sniff_every := Vector2(8.0, 18.0)
## Las orejas, una capa aparte (tools/fauna/pet_ears.py): [clip_ears] siempre (las caídas, en bucle) y
## de vez en cuando, cada [ear_every] s (entre x e y), uno de [ear_clips] (alzar una o las dos). Sin
## [clip_ears] en los clips, las orejas van con los del cuerpo.
@export var clip_ears := &"ears_down"
@export var ear_clips: Array[StringName] = [&"ear_left_up", &"ears_up"]
@export var ear_every := Vector2(25.0, 70.0)
## Lo que avanza cada clip de marcha a ritmo 1 (m/s, ya a su tamaño: tools/fauna/measure_gait.gd por la
## escala del modelo). La marcha se reproduce a velocidad / esto, entre CLIP_RATE.x y CLIP_RATE.y.
@export var walk_clip_speed := 0.5
@export var trot_clip_speed := 1.6
@export var run_clip_speed := 2.7
@export var swim_clip_speed := 0.7

@export_group("Marcha")
## Siguiendo al jugador: se para a [follow_stop] m de él y echa a andar a más de [follow_start]; a más
## de [trot_from] trota, a más de [run_from] corre y a [sprint_from] va a toda velocidad.
@export var follow_stop := 2.0
@export var follow_start := 3.2
@export var trot_from := 5.0
@export var run_from := 9.0
@export var sprint_from := 16.0
@export var walk_speed := 1.3
@export var trot_speed := 3.0
@export var run_speed := 6.0
@export var sprint_speed := 10.0
## Lo que sube de un salto (m/s) y lo que gira (rad/s).
@export var jump_speed := 4.5
@export var turn_rate := 7.0
## Nadando: se pone a nadar con los pies a más de [swim_depth] m bajo la superficie y sale haciendo pie
## (el fondo a menos de [swim_leave]); flota con los pies a [swim_float] m. Nada a [swim_speed] m/s.
@export var swim_depth := 0.5
@export var swim_leave := 0.4
@export var swim_float := 0.38
@export var swim_speed := 1.6
## Quieto más de [sit_after] s, se sienta; esperando más de [lie_after], se tumba (si tiene el clip).
@export var sit_after := 6.0
@export var lie_after := 40.0

@export_group("Caza")
## A qué se atreve: a toda la fauna pequeña del suelo (conejos, liebres, zorros, ratas, lemmings:
## AmbientSmallGroundAnimal) si [hunts_small_fauna], y a las criaturas (NPCController) cuyo npc_type
## esté en [prey_species]. A lo demás (osos, lobos, felinos...) no va: se niega.
@export var hunts_small_fauna := true
@export var prey_species: Array[StringName] = []
## Hasta dónde (m del jugador) persigue; sin acercarse en [give_up_after] s, lo deja.
@export var leash := 60.0
@export var give_up_after := 15.0
## El mordisco: a [bite_reach] m (desde el borde de la presa), [bite_damage] de daño, en el instante
## [bite_hit] (0-1 del clip) y otro mordisco a los [bite_pause] s. A [leap_reach] m, se lanza (el
## mordisco con salto): avanza [leap_speed] m/s en el aire.
@export var bite_reach := 0.45
@export var bite_damage := 22.0
@export var bite_hit := 0.45
@export var bite_pause := 0.35
@export var leap_reach := 2.4
@export var leap_hit := 0.55
@export var leap_speed := 5.0
@export var leap_cooldown := 2.5
## Lo que mató: lo pequeño (un cadáver de FaunaCorpse) se lo trae al jugador en la boca; lo grande se
## queda guardándolo (sentado al lado) hasta que llega el jugador o pasan [guard_time] s.
@export var guard_time := 90.0

@export_group("Vida")
## No muere: sin vida cae malherido [down_time] s y se levanta con [rise_health] (0-1) de vida; fuera
## de peligro recupera [regen] por segundo a los [regen_after] s del último daño. Una caída de más de
## [fall_safe] m/s le quita [fall_damage] por cada m/s de más.
@export var max_health := 60.0
@export var down_time := 25.0
@export var rise_health := 0.4
@export var regen := 1.5
@export var regen_after := 8.0
@export var fall_safe := 9.0
@export var fall_damage := 8.0

@export_group("Voz")
## Sus sonidos: eventos de CombatFx (los SoundEvent "combat_<id>", tools/audio/build_combat_events.gd);
## vacío, mudo. Ladra ([sound_bark]) al lanzarse a por una presa y al dejar lo cazado a los pies del
## jugador; gruñe ([sound_growl]) al negarse; enseña los dientes ([sound_snarl]) al morder; gaña
## ([sound_hurt]) al hacerse daño y al caer; malherida gime ([sound_whine]) cada [whine_every] s (y de
## pie con poca vida, el doble de espaciado); olfatea ([sound_sniff]) con su clip y jadea
## ([sound_pant]) tras correr. Con algo en la boca no ladra, ni gime, ni jadea. Todo con su tono
## ([voice_pitch]).
@export var voice_pitch := 1.0
@export var sound_bark := &""
@export var sound_growl := &""
@export var sound_snarl := &""
@export var sound_hurt := &""
@export var sound_whine := &""
@export var sound_sniff := &""
@export var sound_pant := &""
@export var whine_every := Vector2(4.0, 9.0)
## Jadea tras [pant_after] s corriendo (más deprisa que al trote) y hasta [pant_for] s sin correr:
## un clip y un respiro de [pant_gap] s callada, no un jadeo seguido. Lo que jadea le descansa la
## carrera: para volver a jadear tiene que correr otra vez [pant_after] s.
@export var pant_after := 12.0
@export var pant_for := 9.0
@export var pant_gap := Vector2(2.5, 6.0)


## El clip [wanted] si lo tiene; si no, el primero de [fallbacks] que tenga; si ninguno, &"".
func pick_clip(player: AnimationPlayer, wanted: StringName, fallbacks: Array[StringName] = []) -> StringName:
	if wanted != &"" and player.has_animation(wanted):
		return wanted
	for clip in fallbacks:
		if clip != &"" and player.has_animation(clip):
			return clip
	return &""


## Si se atreve con [creature] (un NPCController o una fauna pequeña, AmbientAnimal).
func dares(creature: Node) -> bool:
	if creature is NPCController:
		return prey_species.has((creature as NPCController).npc_type)
	if creature is AmbientSmallGroundAnimal:
		return hunts_small_fauna
	return false
