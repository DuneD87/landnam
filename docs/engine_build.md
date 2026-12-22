# Motor: Godot 4.6 con Voxel Tools parcheado

El juego funciona con el Godot 4.6 de Voxel Tools 1.6 sin tocar, pero varios repartos de trabajo por
fotograma (colisión del terreno en trozos, retirada de vegetación, instancer sin descargas de la GPU) y la
histéresis de las cajas de LOD del terreno solo existen en el módulo parcheado. Sin él, `PlanetLoader._apply_streaming_budgets` y `Planet._init` no
encuentran las propiedades y no tocan nada.

- Módulo: fork `git@github.com:DuneD87/godot_voxel.git`, rama `mejoras-landnam` (sobre `v1.6`).
  Qué lleva y por qué: `landnam/README.md` y `git log v1.6..mejoras-landnam`.
- Cambios en el propio Godot: parches en `landnam/patches/godot/` del fork (hoy, uno de Jolt).

## Compilar

Con el módulo clonado en `~/godot-build/godot_voxel`:

    ~/godot-build/godot_voxel/landnam/build.sh            # editor
    ~/godot-build/godot_voxel/landnam/build.sh template_release template_debug

Clona Godot 4.6-stable en `~/godot-build/godot` si no está, aplica los parches, enlaza el módulo y
compila. El editor sale en `~/godot-build/godot/bin/godot.linuxbsd.editor.x86_64`; la primera vez son
unos 15 min con 10 hilos, luego solo lo que cambie. Las plantillas de exportación hay que compilarlas
igual para que el juego exportado lleve los mismos cambios.

## Terreno antes que plantas al cargar

Desde el commit `404d3fe7` del fork (el que pide `CLAUDE.md`).

Las tareas que siembran plantas (`GenerateInstancesBlock`) no tenían prioridad propia y el módulo les daba
la máxima: el terreno esperaba a que acabaran todas. Ahora van después de las mallas del terreno y antes
que las texturas de detalle, las cercanas primero. También hizo falta que `ThreadedTaskRunner` coloque
cada tarea nueva en su sitio de la cola: antes las nuevas se colaban hasta la siguiente ordenación (200 ms)
y bajar solo la prioridad no cambiaba casi nada.

Medido el 22 de diciembre de 2026 en `NewVillageTest`, 6 hilos, tiempos desde el arranque (tres cargas con
el motor nuevo y tres con el anterior, jugador quieto):

| | Antes | Ahora |
|---|---:|---:|
| Suelo con colisión bajo el jugador | 63,5-63,8 s | 33,5-33,9 s |
| Terreno completo | 63,8-64,0 s | 33,6-34,0 s |
| Todas las plantas | 59,7-60,2 s | 57,8-59,7 s |

Las dos versiones acaban con las mismas 321 016 instancias, iguales en cada item. Antes se agotaban los
15 s de `GROUND_READY_TIMEOUT` y el jugador recibía el control sin suelo: caía a través del planeta.
