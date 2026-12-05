# Mascotas (AnimalCompanion)

Las mascotas van con el jugador desde el principio de la partida y para siempre. La primera es **Nuca**,
un perro blanco pequeño (unos 38 cm a la cruz). Más adelante vendrá un gato. El código es común
(`scripts/companions/`) y lo que distingue a cada animal está en su perfil (`data/companions/<id>.tres`,
`AnimalCompanionProfile`).

## Comportamiento

- **Permanente.** No se despide, no se queda en la base y no muere: sin vida cae malherido
  (`down_time` s) y se levanta con `rise_health` de vida. Fuera de peligro se recupera (`regen`). Una
  caída de más de `fall_safe` m/s le hace daño.
- **Sigue al jugador** suelto, a su lado. Anda, trota, corre o va a la carrera según la distancia
  (`follow_*`, `*_from`) y nunca va más lento que el jugador. Salta lo bajo y busca camino con
  `GroundPath` si una pared se lo impide. No se tira por un precipicio, salvo si el jugador baja por
  él. Si se queda atascado o muy atrás (50 m), aparece detrás del jugador.
- **Se inclina con el suelo.** En una cuesta, el modelo (no el cuerpo físico, que sigue recto con la
  gravedad) sube o baja el morro y se ladea con ella. Lo mide con cuatro rayos cortos, bajo el pecho, la
  cadera y los lados (`_tilt`, constantes `TILT_*`: hasta 35° de cabeceo y 20° de alabeo). Además baja
  hasta el suelo bajo su centro, porque en una cuesta la cápsula tumbada se apoya por un extremo. En el
  aire, nadando o al borde de un escalón vuelve a recto, y a más de 40 m del jugador no sondea.
- **Nada** si el agua le cubre (`swim_*`). No se baja solo de un barco, igual que `Companion`.
- **Órdenes** con la rueda del grupo (`GroupCommand`). Las mascotas van detrás de los compañeros, con
  su número. Atienden a seguidme, esperad, id allí, atacad y retirada. A casa, a los bancos, trabajad
  y la formación son solo para los compañeros.
- **Solo ataca a la orden, y solo a lo que se atreve** (`AnimalCompanionProfile.dares`):
  - a toda la fauna pequeña del suelo (`hunts_small_fauna`: conejos, liebres, zorros, ratones,
    lemmings);
  - a las criaturas cuyo `npc_type` esté en `prey_species`. Para Nuca son ciervo, cierva, cabra,
    cabra montés, muflón, berrendo y ternero.

  A lo demás (oso, lobo, felinos...) se niega: lo dice la barra y se echa atrás. «Atacad» también vale
  con una fauna pequeña en el centro de la vista, que los compañeros no persiguen.
- **Lo que mata:**
  - Lo pequeño (un `FaunaCorpse`) lo lleva en la boca (`mouth_bone`) y lo deja a los pies del jugador,
    que lo despieza como siempre.
  - Lo grande (un `NPCController`) se queda guardándolo, sentado al lado, hasta que llega el jugador
    (6 m) o pasan `guard_time` s.
- **Las fieras no van a por él.** No está en el grupo `companion` ni tiene hurtbox, y nadie choca con
  él (`collision_layer = 0`). Él sí choca con el mundo y con los cuerpos.

## Partida guardada

`AnimalCompanions` (bajo `SettlementManager`, entidad `<id>_pets`, categoría `npc`) guarda de cada mascota:

- dónde está (marco del terreno) y hacia dónde mira;
- si sigue o espera, y dónde espera;
- su vida y lo que le queda para levantarse si está malherido.

Una partida de antes de que existieran las mascotas las saca junto al jugador en cuanto este pisa suelo.

## Modelo de Meshy (en prueba)

Desde el 2026-12-05 Nuca usa un modelo nuevo de Meshy, ya animado y sin pelo añadido
(`scenes/companions/nuca_meshy_model.tscn`, escala 0,725: unos 38 cm a la cruz). El modelo anterior
(`nuca_model.tscn`, con los mechones de `pet_fur.py`) sigue en el repositorio: para volver a él basta
con cambiar `model_scene`, `animations`, `mouth_bone` y los clips de `data/companions/nuca.tres`.

Se importa sin Blender, directamente del FBX de Meshy (`..._All_animation.fbx`), copiado en
`models/_pack/nuca_meshy/` (fuera de git):

```
godot --headless --path . --script res://tools/fauna/import_pack_model.gd -- \
    --source=res://models/_pack/nuca_meshy/nuca_meshy.fbx --out=res://models/animals/nuca_meshy/nuca_meshy.scn \
    --anims=res://models/animals/nuca_meshy/nuca_meshy_anims.res \
    --loop="dog_idle,dog_walk,dog_run,dog_yaoweiba,fox_mon_xiaohuli_01_sit,cat_shuijiao" \
    --alias="idle:dog_idle,walk:dog_walk,run:dog_run,sit:fox_mon_xiaohuli_01_sit,lie:cat_shuijiao,eat:dog_chigouliang,sniff:dog_chigouliang,wag:dog_yaoweiba,petted:dog_beifumo"
```

- Esqueleto de Meshy (`purebind_armature`, 26 huesos: `spine_01`–`04`, `head_01`–`03`, patas y cola).
  No tiene mandíbula ni huesos en las orejas: lo cazado cuelga de `head_03` (el morro) y no hay capa de
  orejas.
- Los clips van en el sitio (la cadera no avanza). Sus nombres son pinyin: `shuijiao` es dormir,
  `chigouliang` comer pienso, `yaoweiba` mover la cola y `beifumo` que lo acaricien. `dog_over` y
  `dog_squat` son variaciones de estar de pie y no se usan.
- Hay paso (0,58 m/s), galope (2,2 m/s; sin trote, así que del paso pasa al galope), quieto, sentado,
  tumbado (enroscado) y olfatear o comer. No hay nado, saltos, mordisco, daño, caída ni levantarse: el
  código usa el clip de repuesto (anda nadando, se tumba malherido, muerde sin gesto).
- Material: el color y la normal de Meshy, mate (`nuca_meshy_fur.tres`, rugosidad 0,9, sin el metálico
  ni la rugosidad de Meshy).

## Modelo y clips

```
tools/fauna/import_pet.sh "<mascota>.blend" "<nombre del esqueleto>" <id>
tools/fauna/import_pet.sh "/home/drive/Documents/Codex/2026-11-29/be/outputs/Perro - Rig y dieciocho animaciones.blend" "Perro · rig" nuca
```

1. `export_pet_blend.py`, con el Blender portable 5.2 (el del sistema no trae numpy):
   - deja solo el esqueleto y sus mallas;
   - hornea al color de los vértices los materiales procedurales (orejas y cola);
   - guarda las texturas;
   - exporta un GLB con todas las acciones, muestreadas (las patas llevan IK) y con nombres ASCII
     (`CLIP_NAMES`; las nuevas, en minúsculas sin acentos).
2. `import_pack_model.gd`:
   - modelo `.scn` y clips `<id>_anims.res`;
   - quita la pista de posición de la raíz (`--in_place`), así que lo que avanza o salta lo pone el
     código;
   - pone en bucle los clips de marcha, idle, sentado, tumbado, malherido en el suelo y nado (`LOOPS`; las
     transiciones no).

Los materiales y la escala de juego (0,4: unos 33 cm a la cruz) están en `scenes/companions/<id>_model.tscn`. Los nombres de
los clips van en el perfil (`clip_*`); el nombre de cada acción del `.blend`, en `CLIP_NAMES`
(`export_pet_blend.py`). Si falta un clip, se usa otro: el trote cae en el galope, el herido en nada, el
malherido en tumbado o sentado.

## Animaciones del cuerpo

Las de Nuca no son las del `.blend`: las hace `tools/fauna/pet_anims.py` (el motor) con
`tools/fauna/nuca_anims.py` (el perro) al exportar (`import_pet.sh` pasa `--anims` si existe
`tools/fauna/<id>_anims.py`). Sustituyen a las acciones con el mismo nombre de juego y añaden las que
faltan. Para otra mascota (el gato): su propio `<id>_anims.py` con su `SPEC` (qué hueso es qué) y sus
clips.

- **Marchas** (`Gait`): salen del patrón de pisadas de cada pata (cuándo apoya, cuánto rato, cuánto
  levanta, cuánto dobla la mano). La punta de la pata apoyada no se mueve respecto al suelo. El tronco
  sube lo que dejan las patas apoyadas, con la extensión que toca, y gira y se inclina con ellas.
  - Paso: secuencia lateral de cuatro tiempos, con la cabeza que asiente.
  - Trote: diagonales, con un instante en el aire; el cuerpo se hunde al apoyar y la cabeza va estable.
  - Galope rotatorio: la columna se recoge y se estira.
- **El resto** (`keyed`): poses clave suavizadas, con capas encima: respiración, jadeo y el peso que
  pasa de una pata a otra.
- **La cola** tiene inercia (un muelle por vértebra) en todos los clips.
- **La cabeza y la cola** del modelo vienen giradas a un lado: el motor las endereza.

Nuca tiene 22 clips del cuerpo:

- **Marcha:** paso, trote y galope, según la velocidad. Cambia de uno a otro antes de que el clip
  patine.
- **Agua:** nado y flotar, con brazadas de perro.
- **Saltos:** saltar y caer.
- **Ataque:** mordisco (cierra al 45 % del clip, `bite_hit`) y mordisco con salto (al 55 %,
  `leap_hit`; el salto lo da el código al empezar).
- **Quieto:**
  - de pie en alerta (mira alrededor y jadea), o el reposo herido con poca vida (`hurt_idle_below`):
    cabeza baja, cola recogida y una mano sin apoyar;
  - de vez en cuando olfatea el suelo (`sniff_every`);
  - sentado pasado un rato, y tumbado si lleva mucho esperando (`lie_after`). Para los dos hay una
    entrada (`sit_down`, `lie_down`; ver `clip_intros`) antes del bucle.
- **Daño:** respingo al recibirlo. Cae malherido de costado (`down`), respira en el suelo
  (`down_idle`) y se levanta con su clip (`rise`).
- **Negarse:** gruñe cuando no se atreve con algo.

Vista previa sin ventana, en hojas de fotogramas (Workbench, unos segundos):

```
~/tools/blender-5.2.3-linux-x64/blender -b "<mascota>.blend" --factory-startup -P tools/fauna/pet_anims.py -- \
    --rig="Perro · rig" --anims=tools/fauna/nuca_anims.py --sheet=build/pet/anims [--clips=walk,sit] \
    [--n=8] [--views=side,three,front,top] [--size=320x260]
```

La línea `ANIM` de cada clip avisa si alguna pata no llega a su sitio ("no llega"): si pasa de 1 o 2 cm,
la pose pide más de lo que da la pata.

Velocidades de clip (`*_clip_speed`, m/s a ritmo 1 y a tamaño de juego): la velocidad del clip en
unidades del esqueleto (la línea `SPEED` al exportar) por la escala del modelo. Para Nuca:

| Clip | Velocidad |
| --- | --- |
| Paso | 0,52 m/s |
| Trote | 1,28 m/s |
| Galope | 2,48 m/s |
| Nado | 1,1 m/s (sin apoyos: el ritmo de brazada que queda natural a 1,3 m/s) |

## Orejas

Las orejas van en una capa aparte, con un segundo `AnimationPlayer` sobre el mismo esqueleto:

- **Siempre** están caídas, a los lados de la cabeza, con un leve vaivén (`clip_ears`).
- **De vez en cuando**, cada 25 a 70 s (`ear_every`), alza solo la izquierda o las dos (`ear_clips`), y
  vuelven a caer. No lo hace nadando ni malherido.

Los tres clips (`ears_down`, `ear_left_up` y `ears_up`) los crea `tools/fauna/pet_ears.py` al exportar,
con las poses de `tools/fauna/pet_ears.json`: giros en grados de cada hueso en el marco del esqueleto. La
oreja alzada es la del modelo en reposo. `import_pack_model.gd --layer` deja esos clips solo con los
huesos de las orejas y se los quita a los del cuerpo, que ya no las mueven.

## Tuna, la gata

Gata negra de ojos dorados. Va con el jugador desde el principio, como Nuca (`AnimalCompanions.STARTING`).
Perfil `data/companions/tuna.tres`; modelo `scenes/companions/tuna_model.tscn` a escala 0,26 (~25 cm a la
cruz), con la piel mate (`models/animals/tuna/tuna_fur.tres`, rugosidad 0,9, sin el ORM de Meshy).

En qué se diferencia de Nuca por ahora, solo con el perfil:
- Es más lenta: anda a 0,45 m/s, trota a 1,2, corre a 3,5 y esprinta a 6. A 6 m/s el galope va al tope
  de ritmo (3,5×) y patina un poco.
- No caza nada grande (`prey_species` vacío): solo fauna pequeña, que trae a los pies del jugador.
- Tiene 40 de vida.
- Es muda.
- No tiene capa de orejas: las orejas van en los clips del cuerpo.

Falta su comportamiento propio, el pelo y la voz.

`tests/companions/test_animal_companion.tscn -- --profile=res://data/companions/tuna.tres` la prueba. Fallan,
como se espera, las comprobaciones de voz y de ir a por un ciervo.

**Rig.** El `.blend` de Meshy (`~/Downloads/Meshy_AI_Golden_Eyed_Midnight_20261201_texture.blend`) trae
solo la malla. Está de pie a media zancada, con el tronco curvado y la cabeza girada ~90° a su izquierda.
`tools/fauna/tuna_rig.py` hace el esqueleto entero, repetible:

```
~/tools/blender-5.2.3-linux-x64/blender -b ~/Downloads/Meshy_AI_Golden_Eyed_Midnight_20261201_texture.blend \
    --factory-startup -P tools/fauna/tuna_rig.py -- --out=~/Documents/Tuna/tuna_rig.blend [--preview=build/pet/tuna]
```

1. Pone la malla de pie en z = 0, mirando a -y.
2. Crea el esqueleto con los nombres del de Nuca y seis vértebras de cola. Lo coloca en la pose del modelo:
   - las patas siguen su eje, medido por conectividad, con la misma longitud a cada lado;
   - la cabeza sigue los ojos (el dorado de la textura), la nariz y las orejas.
3. Pone pesos de calor y los suaviza entre columna, cuello y cabeza, para que no quede un pliegue al
   girar el cuello.
4. Endereza la pose con el propio esqueleto (columna y cabeza al frente, patas simétricas) y la aplica
   como reposo. Las manos quedan bajo el pecho (`STANCE`): un poco más atrás, al andar y correr, parecían
   ir arrastradas.
5. Alisa el surco esculpido detrás del hombro izquierdo (`CREASES`).
6. Acorta los pies a la mitad (`shorten_feet`, `FOOT_SCALE`): lo que apoya, la almohadilla y los dedos,
   pasa de ~0,155 a ~0,078 unidades. Los de Meshy eran largos y, al levantar la pata, parecían pezuñas.
   Solo se acerca al talón en horizontal, y el efecto se apaga por encima de los dedos: las piernas no
   cambian.
7. Recorta los pesos de la cabeza (`clean_head_weights`). Los de calor se desbordaban: las orejas llegaban
   a los ojos (15-30 %), la mandíbula a la nariz y el cuello casi a los ojos. En los reposos, cada
   sacudida de oreja o giro brusco de cabeza deformaba un ojo o la cara entera. Ahora:
   - cada oreja mueve solo la oreja y su base;
   - la mandíbula, solo la de abajo;
   - el cuello acaba en la nuca;
   - todo, solo cerca de la cabeza: por delante de la nuca, muy abajo, quedan también las manos y el
     pecho.

   Lo que sobra pasa a la cabeza, o, lejos de ella, a los huesos que ya mueven ese vértice. Se hace ya
   en reposo, así que la malla no cambia.
8. Añade los controles de Nuca: IK de dos huesos con polo, con el ángulo del polo buscado para que el
   reposo no se mueva.

La cruz queda a ~0,97 unidades. El `.blend` va fuera del proyecto: dentro, el editor de Godot intenta
importarlo y falla la importación del GLB.

**Animaciones.** `tools/fauna/tuna_anims.py` tiene 29 clips:

- Los 22 del perfil, con carácter de gato:
  - paso bajo y deslizado, con la cola alta en gancho;
  - galope con mucha flexión de columna;
  - sentada con la cola enroscada al lado;
  - tumbada como una esfinge;
  - bufido de lado con el lomo arqueado y las orejas aplastadas (`growl`);
  - zarpazo y mordisco (`bite`);
  - salto de caza con las manos por delante (`bite_leap`);
  - nado a disgusto, con la cabeza alta y las orejas atrás.
- Siete propios:
  - `groom`: lame la mano y se lava la cara;
  - `groom_flank`: se lame el costado;
  - `stretch`: se despereza;
  - `knead`: amasa;
  - `circle_lie`: da una vuelta sobre sí misma y se tumba en ovillo;
  - `curl`: el ovillo, en bucle;
  - `stalk`: acecha meneando el trasero.

El juego todavía no usa los siete propios: falta una lista de clips de reposo en el perfil.

Lo que el motor tiene para ella (Nuca no lo usa y sale igual, comprobado curva a curva):

- `tail_dyn`: cola de N vértebras.
- `tail.wrap`: la cola curvada de lado.
- `tail_axes: "bone"`: lo lateral gira sobre el eje dorsal de cada vértebra. Así la cola se enrosca sobre
  el suelo aunque la grupa esté inclinada.
- `tail_settle`: los clips sueltos empiezan con la cola ya asentada, sin latigazo.
- `tail_erect` con el canal `tail.erect`: la cola erguida de gato al andar, trotar y galopar. Es vertical
  desde la base, con un gancho suave en la punta. Con ella, la inercia empuja cada vértebra según hacia
  dónde apunta. Las marchas la llevan tiesa (`tail.stiff` 2,4-3,2): con menos, el bote del paso entra en
  resonancia con la punta y la cola cabecea.
- Las orejas van en los clips del cuerpo (`ears.*`, `earL.*`, `earR.*`) en vez de en una capa aparte.

```
LAYER="" LOOPS="sit,lie,idle*,walk*,trot*,gallop*,swim*,eat*,down_idle,curl,knead,stalk" \
    tools/fauna/import_pet.sh ~/Documents/Tuna/tuna_rig.blend "Gata · rig" tuna
```

`LAYER=""` deja las orejas en los clips del cuerpo.

Velocidades de clip en unidades del esqueleto:

| Clip | Unidades/s |
| --- | --- |
| Paso | 1,1 |
| Trote | 2,7 |
| Galope | 6,4 |

A escala ~0,26 (25 cm a la cruz) son 0,29, 0,70 y 1,66 m/s.

Para revisar las animaciones a ojo:

- `pet_anims.py --save=<.blend>` guarda el esqueleto con todas las acciones.
- `tools/fauna/pet_video.py` hace un vídeo con todos los clips seguidos y rotulados, sin ventana:
  - en gris (Workbench), que es como mejor se lee el movimiento;
  - con `--look=color`, con su textura (EEVEE con sol y cielo, la piel mate como en el juego).

Ya hechos, en `~/Documents/Tuna/`: `Tuna - rig y animaciones.blend`, `Tuna - repaso de animaciones.mp4` y
`Tuna - repaso en color.mp4`.

## Pelo

El modelo de Meshy es una malla cerrada con los mechones esculpidos y pintados, y se ve liso, "de
plástico". Encima lleva mechones de verdad: tarjetas de pelo como las de las prendas de piel.
`tools/fauna/pet_fur.py` los hace crecer al exportar, con lo que dice `tools/fauna/pet_fur.json` para
cada mascota. Para Nuca son unos 11.000 mechones (60.000 triángulos) y tres capas de subpelo (39.000):

- Salen del cuerpo, las orejas (solo por fuera) y la cola, repartidos por área.
- Las mechas esculpidas del modelo (placas lisas que asomaban entre los mechones, sobre todo en la
  cabeza) se funden con el cuerpo al exportar (`flatten`): la piel se alisa donde va pelo, sin borrar
  nada (es una malla cerrada). La cara (lo oscuro de la textura, buscado también dentro de los
  triángulos, y 11 cm alrededor) y el morro se quedan como están, para no entornar los ojos.
- **Capas de subpelo** (`shells`, `shaders/character/fur_shell.gdshader`): copias de la piel del cuerpo
  y las orejas separadas hasta 1,2 cm hacia fuera, la primera opaca con el color del pelaje y las demás
  con pelos sueltos que se afinan. Entre los mechones ya no se ve el cuerpo del modelo, sino subpelo
  (medido pintando la piel de magenta: del 3–5 % de la imagen a casi nada, salvo la cara, que se deja
  a propósito). De lejos, cuando un pelo mide menos de un píxel, quedan solo la capa opaca y los
  mechones. Sin capas en la cara (que se vea la pintada del modelo) ni en lo que mira hacia abajo
  bajo la barbilla (el modelo tiene ahí pocos polígonos y salían placas): ahí, barba de mechones
  largos que cuelgan de la mandíbula y del cuello y nacen pegados al labio (`clear_skip`).
- La raíz no va en la piel sino encima de las mechas esculpidas del modelo, que sobresalen hasta 5 cm
  (`envelope`): en la piel quedaban tapados y en el lomo se veía el pelo liso de Meshy.
- Más tupidos donde el modelo asomaba más: la cabeza (el doble), el cuello y las orejas por fuera
  (`density` por región y por malla). La coronilla va peinada hacia atrás, no de punta.
- La piel del modelo no brilla (sin especular ni borde de luz): lo poco que asoma entre mechones se lee
  como subpelo, no como plástico.
- No hay pelo donde la textura es oscura (ojos, nariz, boca), cerca de los ojos ni en las plantas.
- Cada zona tiene su peinado y su largo, según el hueso que mueve la raíz y su posición:
  - lomo hacia la cola y costados y patas hacia abajo;
  - morro corto, coronilla de punta, cejas hacia atrás y barba colgando;
  - orejas y cola a lo largo, con la cola en penacho.
- Cada mechón lleva el color de la textura bajo su raíz (promediado por zonas) y los pesos de la piel,
  así que sigue la animación.

En el juego usan el shader de las pieles (`fur_card` y su pasada de flecos) con
`models/animals/nuca/nuca_fur_cards.tres`:

- **Atlas propio** (`models/animals/pet_fur/pet_fur_cards.png`, de
  `render_fur_maps.py --only=cards --style=pet`): mechones lanudos que ondean enteros.
- **Más luz que atraviesa el pelo** (`backlight`) y raíces menos oscuras que en las pieles, para que el
  lado en sombra del pelo blanco no salga gris.
- **Solo de cerca:** se dibujan a menos de 45 m (`visibility_range_end` en la escena del modelo); de
  lejos basta el cuerpo.

Para verlo sin jugar, una ventana que se cierra sola y guarda capturas en `build/pet/captures/`:

```
godot --path . res://build/pet/fur_capture.tscn -- [--tag=a] [--studio] [--clip=gallop --at=0.2] [--views=front,three,face,side]
```

`--studio` pone una luz como la del visor de Meshy. `--nofur` quita los mechones y `--onlyfur` deja
solo ellos, para ver cuál es cuál. Con la luz del juego (carga la partida, pone a Nuca al sol y la
fotografía de cerca, con ventana): `godot --path . res://build/pet/game_shot.tscn -- --tag=a [--nofur|--onlyfur|--magenta] [--headonly]`; `--magenta` pinta la piel del modelo de magenta y `build/pet/magenta.py <tag>` cuenta cuánto asoma. Otras vistas: `top` (el lomo) y `mouth`/`mouth_side` (primer plano
de la boca, sigue a la mandíbula). La escena está en `build/`, fuera de git.

## Voz

Los sonidos de la mascota son eventos de CombatFx (`combat_<id>`), uno por campo del grupo «Voz» del
perfil; uno vacío la deja muda en eso. Suenan en su cabeza y la voz la sigue mientras dura. Se oyen
como desde los ojos del jugador (`AudioManager.heard_from_player`): en tercera persona, con la cámara
metros detrás, suenan igual de fuerte que en primera.

| Cuándo | Campo | Nuca |
| --- | --- | --- |
| Se lanza a por una presa; deja lo cazado a los pies del jugador | `sound_bark` | `dog_bark` |
| Se niega a atacar | `sound_growl` | `dog_growl` |
| Muerde | `sound_snarl` | `dog_snarl` |
| Se hace daño o cae malherida | `sound_hurt` | `dog_yelp` |
| En el suelo, cada `whine_every` s; de pie con poca vida y quieta, el doble de espaciado | `sound_whine` | `dog_whine` |
| Olfatea (con su clip) | `sound_sniff` | `dog_sniff` |
| Tras correr `pant_after` s, hasta `pant_for` s sin correr | `sound_pant` | `dog_pant` |

Con algo en la boca no ladra, ni gime, ni jadea. `voice_pitch` sube o baja todo (el gato, más
adelante).

Los clips salen de `tools/audio/build_combat_sounds.py` (carpetas `audio/combat/dog_*`) y los
eventos, con su mezcla, de `tools/audio/build_combat_events.gd`. Las fuentes son CC0: los ladridos,
el jadeo y el olfateo, de [BigSoundBank](https://bigsoundbank.com); los gemidos y los gañidos, de
Freesound. Gruñido y dientes son los clips de perro del lobo, a su tono. El detalle está en
[audio_credits.md](audio_credits.md).

Freesound ya no deja bajar a los scripts (403, también su API sin clave): lo que está en
`build/audio/freesound/` se puede volver a cortar, pero una fuente nueva de allí hay que bajarla a
mano. BigSoundBank (`"bsb:<número>"` en las fuentes) sí deja.

## Prueba

```
godot --headless --path . --audio-driver Dummy res://tests/companions/test_animal_companion.tscn [-- --only=follow,hunt]
```

Comprueba:

- que sigue al jugador y se sienta;
- que espera y va a un sitio;
- que se niega con el lobo y el oso;
- que muerde al ciervo y lo guarda;
- que trae el conejo a los pies del jugador;
- que cae malherido y se levanta;
- su voz al negarse, al lanzarse a por la presa y al caer malherido;
- el guardado y la carga.
