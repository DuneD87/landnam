# Mascotas (AnimalCompanion)

Las mascotas van con el jugador desde el principio de la partida y para siempre. La primera es **Nuca**,
un perro blanco pequeño o mediano. Más adelante vendrá un gato. El código es común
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
tools/fauna/import_pet.sh "/home/drive/Documents/Codex/2026-11-29/be/outputs/Perro - Rig y doce animaciones.blend" "Perro · rig" nuca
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
   - pone en bucle los clips de marcha, idle, sentado y nado (`LOOPS`).

Los materiales y la escala de juego (0,6) están en `scenes/companions/<id>_model.tscn`. Los nombres de
los clips van en el perfil (`clip_*`). Si falta un clip, se usa otro: el trote cae en el galope, el
herido en nada, el malherido en tumbado o sentado. Así, las animaciones nuevas del `.blend` solo
necesitan reimportar y, si se llaman distinto, su nombre en el perfil.

Las velocidades de clip (`*_clip_speed`, m/s a ritmo 1 y a tamaño de juego) se miden con
`tools/fauna/measure_gait.gd` y se multiplican por la escala del modelo. Para Nuca:

| Clip | Velocidad |
| --- | --- |
| Paso | 0,33 m/s |
| Galope | 2,7 m/s |
| Nado | 0,68 m/s |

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
