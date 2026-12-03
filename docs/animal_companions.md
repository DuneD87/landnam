# Mascotas (AnimalCompanion)

Las mascotas van con el jugador desde el principio de la partida y para siempre. La primera es **Nuca**,
un perro blanco pequeño (unos 33 cm a la cruz). Más adelante vendrá un gato. El código es común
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
- el guardado y la carga.
