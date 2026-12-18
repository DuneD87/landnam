# GodotVoxelTest

Prototipo en Godot 4.6: planetas voxel, construcción, fauna, combate y supervivencia.
Necesita una build del motor con las clases `Voxel*` y las extensiones del proyecto disponibles.
Abre `project.godot` y ejecuta la escena principal configurada en él.

Compatible con mando para movimiento, cámara, combate, construcción e interfaz.
Distribución y ajustes en [docs/gamepad.md](docs/gamepad.md).

## Mapa del código

| Sistema | Entrada y responsabilidades |
| --- | --- |
| Planetas | `PlanetLoader` monta terreno, agua, atmósfera, clima y fauna desde `data/planet/*.json`. |
| Configuración del terreno | `PlanetParser` carga una `PlanetDefinition`: biomas, materiales, vegetación, minerales, ríos y clima. El planeta y sus consumidores comparten este recurso; cada planeta tiene el suyo. |
| Generación de terreno | `PlanetRelief` prepara el relieve, `RiverHydrology` traza los cauces y `RiverGenerator` los talla. Ver [relieve y ríos](docs/terrain_generation.md) y [cuevas](docs/caves.md). |
| Vegetación | `Planet` registra los generadores, las bandas de LOD y las colisiones. `VegetationBaker` hornea las tarjetas de hierba y los impostores de árboles. |
| Jugador | `PlayerController` coordina movimiento, interacción, equipo y construcción; `scripts/player/` contiene sus componentes. |
| Nivel y atributos | `Progression` da XP por lo que se hace en el mundo y reparte un punto por nivel entre seis atributos; los números, en `data/progression/balance.tres`. Ver `docs/progression.md`. |
| Pesca | `PlayerFishing` lleva carga, lanzamiento, picada y recogida con los peces del hábitat; caña y aparejos crafteables. Ver `docs/fishing.md`. |
| Combate | `PlayerCombat` lleva las acciones del jugador; `CombatTargeting` selecciona el blanco y actualiza el punto de la cámara. Las criaturas usan `scripts/npc/ai/`. |
| Inventario | `Inventory` (`scripts/items/`) lleva capacidad, reglas y transferencias. `Storage` incorpora ese componente en los contenedores del mundo, configurados con `StorageTrait`. `InventoryPanel` presenta cualquier inventario y `InventoryUI` coordina el cursor. Ver `docs/storage.md`. |
| Audio | `AudioManager` mantiene el catálogo y las voces. Agua y clima calculan ganancias; `AmbientBedMixer` crea sus pistas y las funde. |
| Objetos | `ItemData` y sus rasgos describen los objetos; `data/items/` y `data/recipes/` contienen sus recursos. `ItemCatalog.get_item(id)` los busca por id. |
| Guardado y ajustes | Los autoloads `GameManager` y `Settings` mantienen partidas y preferencias. |
| Tiempo y descanso | `WorldTime` comparte la aceleración del reloj; `RestController` permite dormir en un lecho y recuperar descanso durante la noche. |
| Sendas | `TrailNetwork` traza las del mundo sobre el relieve al crear el planeta y `TrailField` las guarda en las imágenes que lee el grafo del terreno (`TrailGenerator`): se pintan, se hunden un poco y apartan la vegetación. Ver `docs/trails.md`. |
| Poblados | `SettlementField` elige al crear el planeta los sitios de las sendas (sus puntas sueltas y a sus lados) que llevan poblado y traza cada uno (`SettlementLayout`) con prefabs de bloques (`SettlementPrefab`, blueprints en `data/settlements/`); `SettlementManager` levanta las casas cerca del jugador. Ver `docs/settlements.md`. |
| Aldeanos | `SettlementVillagers` da gente a los poblados cercanos (`SettlementPopulation`: un vecino por lecho), vestida en un hilo; cada `Villager` duerme en su casa, trabaja con su herramienta en la leñera, el huerto o el banco y pasa el resto del día en la plaza según la hora del sitio. Ver `docs/villagers.md`. |
| Navegación | `BoatSailing` calcula el empuje de los aparejos con el viento del planeta; `PlayerSailing` lleva controles, remo e indicador. Ver `docs/sailing.md`. |
| Utilidades | En `scripts/core/`: `PhysicsLayers` y `RenderLayers` (todas las capas del proyecto), `Raycast` (rayos y sondeo de suelo), `ProcMesh` (mallas por código) y `AnimGraph` (montaje del AnimationTree). `HumanRig` nombra los huesos del esqueleto humano y `BurstParticles` crea los emisores de una ráfaga. |

La configuración JSON conserva su formato. Los datos compartidos de terreno se consultan como
`planet.definition`; radio, nivel del agua, viento y referencias a nodos siguen en el planeta.
Los shaders están en `shaders/`, las herramientas de horneado en `tools/` y la documentación
por sistema en `docs/`.

## Comprobaciones

Sustituye `godot` por la ruta a tu build. Las escenas de prueba cargan los autoloads normales:

```sh
godot --headless --path . res://tests/audio/test_ambient_mixer.tscn
godot --headless --path . res://tests/items/test_inventory_transfers.tscn
godot --headless --path . res://tests/items/test_storage.tscn
godot --headless --path . res://tests/items/test_backpacks.tscn
godot --headless --path . res://tests/items/test_item_conservation.tscn
godot --headless --path . res://tests/items/test_world_item_save.tscn
godot --headless --path . res://tests/player/test_item_save_load.tscn
godot --headless --path . res://tests/player/test_weapon_loadout.tscn
godot --headless --path . res://tests/player/test_respawn.tscn
godot --headless --path . res://tests/player/test_fishing.tscn
godot --headless --path . res://tests/player/test_gamepad.tscn
godot --headless --path . res://tests/player/test_use_target.tscn
godot --headless --path . res://tests/fauna/test_shore_fish.tscn
godot --headless --path . res://tests/ui/test_map_markers.tscn
godot --headless --path . res://tests/planet/test_planet_definition.tscn
godot --headless --path . res://tests/ui/test_drop_items.tscn
godot --headless --path . res://tests/ui/test_build_hammer.tscn
godot --headless --path . res://tests/ui/test_blueprints.tscn
godot --headless --path . res://tests/building/test_sailing.tscn
godot --headless --path . res://tests/building/test_rowing_benches.tscn
godot --headless --path . res://tests/building/test_building_mass.tscn
godot --headless --path . res://tests/building/test_boat_water.tscn
godot --headless --path . res://tests/building/test_boat_body_links.tscn
godot --headless --path . res://tests/combat/test_combat_core.tscn
godot --headless --path . res://tests/combat/test_targeting.tscn
godot --headless --path . res://tests/survival/test_cold_exposure.tscn
godot --headless --path . res://tests/survival/test_rest.tscn
godot --headless --path . res://tests/survival/test_waterskins.tscn
godot --headless --path . res://tests/console/test_toon_command.tscn
godot --headless --path . -s res://tests/world/test_river_profile.gd
godot --headless --path . res://tests/world/test_trails.tscn
godot --headless --path . res://tests/world/test_settlements.tscn
godot --headless --path . res://tests/world/test_settlers.tscn
```

El horneado necesita render real; la ventana puede abrirse fuera de pantalla:

```sh
godot --path . --audio-driver Dummy res://tests/vegetation/test_vegetation_baker.tscn -- --background
godot --path . --audio-driver Dummy res://tests/lighting/test_toon_shading.tscn -- --background
```

Las vistas previas de `tests/ui/`, `tests/vegetation/` y `tests/combat/` permiten revisar el
resultado visual sin recorrer una partida. Sus cabeceras describen los argumentos de captura.
