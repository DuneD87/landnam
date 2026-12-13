# Mapas del material del terreno

## Acabado pintado

En `data/planet/planet_earth.json`, `biome_settings.painted_ground.enabled` selecciona el acabado
al cargar el planeta. Con `false` o sin esa sección se usan la paleta y el sombreado base. La Luna
conserva esos valores. Cambiar de acabado no modifica la generación de vóxeles ni las partidas.

La paleta pintada reutiliza los mapas de cada material. El shader agrupa los tonos según la
luminancia del albedo y la variación de la capa lejana. Prescinde de la copia de detalle fino
y mantiene el parallax si la calidad gráfica lo permite. El sombreado del sol y de la luna
cede al ajuste global de `toon` cuando se activa.

Dentro de `painted_ground`, `texture_albedo` sigue el orden de `textures` y `slope_albedo`
controla las pendientes. También se pueden ajustar `normal_strength`, `terrain_specular_strength`,
`parallax_strength`, `macro_variation_scale` y `macro_variation_strength`. Los ajustes omitidos
se toman de `biome_settings`.

### Contacto de la roca con el suelo

Las laderas usan un patrón de caras angulosas anclado al planeta. Los [escollos](rocks.md)
usan el mismo patrón anclado a su propia malla.
El patrón cambia el color y el borde de la roca sin añadir lecturas de textura. En llano
se desvanece. A distancia desaparecen primero las caras pequeñas y la sombra de contacto.

Estos ajustes de `painted_ground` se aplican al cargar el material de la Tierra.

| Ajuste | Efecto |
| --- | --- |
| `slope_smoothness` | Ancho de la transición entre el suelo y la roca de pendiente. |
| `slope_breakup_scale` | Frecuencia en metros inversos. Con 0,125 cada celda grande mide 8 m. |
| `slope_breakup_strength` | Cuánto puede desplazarse el borde en función de la pendiente. |
| `slope_breakup_anisotropy` | Estiramiento vertical de las caras. Con 1 se conserva la misma escala en todas las direcciones. |

## Mapas empaquetados

`planet_biomes.gdshader` comparte las lecturas triplanares de los mapas escalares:

| Canal | Dato | Espacio |
|-------|------|---------|
| R | Roughness | Lineal |
| G | Oclusión ambiental (AO) | Lineal |
| B | Altura | Lineal |

Los JSON de Tierra y Luna declaran `biome_settings.packed_material_textures`, en el mismo orden que
`textures`, y `slope_packed_material_texture`. El material de los escollos reutiliza el mapa
de `jagged-rocky-ground1-bl`. Los archivos originales y sus rutas se conservan para regenerar los mapas.
Un JSON sin los campos nuevos carga los mapas separados. No se empaquetan imágenes durante la carga
del planeta, y los mapas separados no se cargan cuando existe la versión empaquetada.

Para regenerar los ocho materiales (Python 3 y Pillow):

```sh
python3 tools/terrain/pack_material_maps.py
python3 tools/terrain/pack_material_maps.py --check
```

Después hay que abrir el proyecto en Godot para importar los PNG, o usar el ejecutable compatible
con Voxel Tools con `--headless --editor --path . --import`. La importación usa compresión VRAM de
alta calidad y mipmaps; los mapas empaquetados no llevan `source_color` ni importación de normales.
R/G/B reproducen exactamente el canal rojo de cada PNG original antes de la compresión VRAM.

Por cada material activo, roughness/AO/altura pasan de hasta nueve lecturas a tres. El parallax
mantiene sus tres muestras de altura previas al desplazamiento de UV, leyendo B. Biomas, pendientes,
nieve, hielo y escollos usan la misma codificación. Albedo y normales mantienen sus muestras.

`TerrainMaterialData.mean_luma()` extrae el último mip del albedo importado al cargar el planeta,
lo convierte de sRGB a lineal y cachea la luminancia. El detalle cercano y la capa lejana reutilizan
ese escalar, evitando leer el mip 1×1 por fragmento. Un `ShaderMaterial` creado fuera de `Planet`
puede mantener el comportamiento anterior dejando `albedo_means_ready=false`.

**Material del terreno**, en Opciones → Gráficos, controla el detalle cercano, parallax y antitiling
independientemente de la geometría. Ver [options.md](options.md). La calidad Alta conserva los
efectos del planeta; el empaquetado y las medias precalculadas se usan en las tres calidades.

## Recorte de los materiales que casi no pesan

El coste del shader es casi proporcional al número de materiales activos por píxel: cada uno hace todas
sus lecturas (albedo, normal, mapas, detalle, capa lejana, parallax) pese lo que pese. Las colas de las
transiciones (el bioma vecino al 5 %, el final de una banda de altura) dejaban 3-4 materiales activos
donde solo se ven uno o dos. Tras el reparto por bioma y altura, el paso 4b de `fragment()` funde a cero
el material cuya parte del reparto baja de `material_cut_end` (0,12) a `material_cut_start` (0,07) y por
debajo no lo muestrea; el resto se reparte lo que deja. `material_cut_end = 0` lo desactiva.

Solo actúa de cerca (se apaga cuando el píxel cubre de `material_cut_footprint_start` a `_end`, 0,05 a
0,15 m): saltarse un material estropea las derivadas implícitas de sus lecturas en el quad de la
frontera, y eso solo no se ve si ahí el material pesa casi nada. De lejos un píxel cubre metros, el
reparto salta de un píxel al siguiente y salían puntos con el mip equivocado.

Medido con `build/perf_save` (4K a escala 0,65, RTX 4080 S, suelo con hierba + arena + dos colas):
pasada opaca 4,4 → 4,1 ms, GPU 9,4 → 8,9 ms.

Se probó también leer con `textureGrad`/`textureLod` (derivadas explícitas, para saltarse dentro de
ramas los planos triplanares y las regiones de anti-tiling sin peso) y salió más lento, pero esas
medidas se hicieron cambiando de shader cada pocos segundos, antes de saber lo del pipeline de reserva
(más abajo): no son concluyentes.

## Registros: lo que más pesa en el coste

Lo que limita el fragmento no es el número de lecturas ni el de operaciones, sino los **registros** que
usa por hilo: cuantos más, menos oleadas caben a la vez en cada SIMD de la GPU y peor se esconde la espera
de cada lectura de textura. En la RX 9070 (RDNA4, RADV) el shader usaba 192 registros vectoriales: 8
oleadas por SIMD. Con 144 caben 10. El pico de uso lo marca el peor punto del shader, así que un solo
bloque pesado con muchas cosas vivas alrededor lo encarece todo, aunque casi nunca se ejecute.

Diciembre de 2026 (sin cambio visible):

- **Marco del suelo rehecho en su rama** (`ground_frame_with`): las sendas y la nieve reconstruyen el
  marco con el `detile` guardado (lo único con derivadas) en vez de reutilizar `gf`, que así deja de
  estar vivo (~24 valores) hasta el final. La muestra de la senda, con todo eso vivo, era el pico:
  192 → 144 registros.
- **Anti-tiling de lo triplanar** (`nt`): el reparto en regiones de los tres planos se calcula al
  primer uso, dentro de la roca de pendiente o la mena (`notile_frame_regions`). Fuera de
  ramas solo va lo que lleva derivadas (`notile_detile3`).
- **`noise_strength` = 0**: era una vibración de ±1 m con ruido de ~2 m sobre transiciones de 20 m
  (`transition_smoothness` = 10). No se veía y costaba un fbm por píxel. El JSON no lo fijaba.
- **Contacto suelo-roca en llano**: si la altura media del suelo es al menos
  `2 × slope_factor + slope_height_blend_sharpness`, la roca no puede ganar sea cual sea su altura, y
  `slope_mix` sale sin leerla (antes, todo el suelo cercano leía su altura y su parallax).

Medido en el banco controlado (planeta solo, cámara fija ante una montaña con hierba, roca y nieve, sin
vegetación; 4K a escala 0,65): GPU 4,81 → 4,30 ms; el fragmento del terreno, de 6,8 a 5,4 Mciclos.
Desglose de entonces (lo que ahorraba quitar cada bloque): materiales del suelo 0,61 ms, anti-tiling
0,57, nieve 0,39, sendas 0,37 (por los registros), `light()` 0,37, ruidos 0,18, roca 0,18; normalmap del
vóxel, parallax, detalle y capa lejana, ~0.

Al tocar el shader, mirar los registros, no solo los ms: un cambio que vuelva a pasar de 144 devuelve
el shader a 8 oleadas. La demanda está en ~140, con poco margen. Herramientas (en `build/ab/`, fuera
del repositorio): `ps_stats.sh [variante.gdshader]` compila el shader sobre un plano y da instrucciones,
registros (y la demanda antes de planificar, "presched") y oleadas con `RADV_DEBUG=shaderstats`, en
unos segundos; `terrain_bench.tscn` (`-- --parts` para el desglose, `--shots` para capturas) mide los
ms en el banco controlado.

## Proyección cenital del suelo

Los materiales del suelo (los de bioma, la tierra de sendas y calzadas, la nieve) no siguen la normal de
la malla: se proyectan desde arriba, para que no cambien con el LOD. Hasta diciembre de 2026 eso se hacía
con un triplanar de ejes del mundo pesado por la vertical del planeta, que solo es cenital donde la
vertical coincide con un eje. En el resto del planeta el suelo era la mezcla de tres copias de la textura,
cada una estirada 1/cos del ángulo entre su eje y la vertical (a 30° N y 45° E: 1,6×, 1,6× y 2×): rayas a
lo largo de la pendiente, detalle lavado, y el triple de lecturas por material.

Ahora se proyectan sobre un solo plano perpendicular a la vertical de la zona (`ground_frame` en
`terrain_utils.gdshaderinc`, `ground_material_sample` en el shader): una lectura por textura y capa. El
plano es el mismo para todo lo que se ve, y lo fija `GroundFrame` (`scripts/planet/ground_frame.gd`) en
los globales `u_ground_frame_t` y `u_ground_frame_b`:

- El planeta se reparte en celdas (rejilla de 8 × 8 por cara del cubo que lo envuelve, ~7 km en la
  Tierra); el marco es el de la celda donde está la cámara, así que un sitio tiene casi siempre el mismo
  dibujo de una sesión a otra. Dentro de una celda el estirado no pasa del 5 % (lo normal, menos del 2 %).
- Al pasar a otra celda (con histéresis de un cuarto de celda) el dibujo del suelo cambia de golpe: mismos
  materiales, textura girada y desplazada. No se funde: muestrear el suelo con dos marcos cuesta 1,2 ms
  mientras se dibuja con el pipeline de reserva aunque no haya fundido en curso.
- Las UV se calculan con la posición relativa al origen flotante y la parte grande (del centro del planeta
  al origen) solo aporta su fracción, así que conservan la precisión de float32 cerca del origen; antes se
  proyectaba la posición respecto al centro del planeta, con escalones de 2 mm.
- La roca de pendiente, las menas y el hielo glaciar viven en paredes y siguen en triplanar
  con los ejes del mundo y la normal geométrica.
- Sin `GroundFrame` (una escena suelta con el shader) los globales valen el eje Y del mundo.

Medido (misma partida, estancias de 14 s alternadas): GPU 9,4 → 8,8 ms. La ganancia es modesta porque las
lecturas de textura no eran lo caro; lo que cambia es el aspecto.

## El pipeline de reserva (ubershader)

Godot dibuja cada material con un pipeline especializado que compila en segundo plano (tareas de baja
prioridad) y, mientras no está, con uno de reserva en el que las opciones de iluminación son ramas
dinámicas y el recorte de caras se hace con `discard`. Con este shader el de reserva es bastante más lento,
y lo es más cuanto más código lleve el shader aunque sus ramas no se tomen (0,3-0,7 ms; con el fundido de
marcos compilado, 2 ms). Se nota:

- Los primeros ~40 s tras cargar una partida (la compilación espera a que acabe la carga del mundo).
- Unos segundos cada vez que un bloque necesita una combinación nueva (luces con sombra suave o con
  proyector) o que se le cambia el material al terreno.

Al medir: no comparar variantes del shader cambiándolas cada pocos segundos. Hay que dejar cada una
10-15 s y quedarse con lo que se estabiliza (`build/perf_save`, modo `--dwell`).

## Menas

Los diez materiales del mundo, de la Edad de piedra a la del Hierro:

| Material | Objeto | Dónde | Cómo sale |
|---|---|---|---|
| Sílex | `flint` | Templado y taiga (frío < 53°), cualquier bioma, de la orilla a 200 m, en campos de rocas de creta | Afloramiento |
| Obsidiana | `obsidian` | Norte frío (latitud > 41°), de 150 a 900 m | Afloramiento |
| Cobre (malaquita) | `copper_ore` | Cualquier bioma, de 60 a 600 m | Afloramiento |
| Hierro de pantano (limonita) | `bog_iron` | Tierras bajas, hasta 15 m sobre el radio | Veta |
| Carbón | `coal` | Llanuras y colinas, de 15 a 110 m | Veta |
| Estaño (casiterita) | `tin_ore` | Colinas, de 110 a 210 m | Veta |
| Plata (galena) | `silver_ore` | Montañas, de 210 a 320 m | Veta |
| Oro | `gold_01` | Montañas altas, de 320 a 420 m | Veta |
| Azufre | `sulfur` | Cumbres, por encima de 420 m | Veta |
| Hierro (hematites) | `iron_01` | En cualquier sitio, en manchas propias | Veta (y en las cuevas, de 30 a 120 m de hondo) |

Las alturas son sobre el radio del planeta, como las de la vegetación (el mar está en −50). En tierra
firme la mitad queda por debajo de 88 m, tres cuartos por debajo de 186 y solo un 5 % por encima de
343, así que cuanto más alta la franja, más rara la mena: el hierro de pantano y el carbón abundan,
el oro y el azufre escasean.

### Afloramientos

Rocas del instancer (`scenes/planet/planet_items/rocks/outcrop_*.tscn`, `ProceduralRock` con su
material de `data/resources/rocks/`, ver [rocks.md](rocks.md)) que
se pican con el pico como las demás (`RockMining`). Dan su mena en vez de piedra, en menos trozos
(`Item.mining_yield`: 0,6 el sílex, 0,5 la obsidiana y el cobre). Salen en campos: sus generadores
(`*_outcrop_generator`) llevan un ruido con umbral, así que donde hay una suele haber más.

### Vetas

Parches en el terreno (pesos de vóxel, una capa por `type_id`) que el pico excava y que dan su mena
(`ActionController.dig_hole`, la tabla `ore_drops` de cada `type_id`). Se ven con la textura de su mena
(`planet_biomes.gdshader`, hasta 8 tipos: `MAX_ORE_TYPES`).

- **Nivel de pico** (`pick_tier`, 1 si no lo lleva): el que pide la veta (`ItemData.mining_power`: el
  pico de piedra es 1 y el de bronce, 2). El estaño y el carbón, los del bronce, se pican con el de
  piedra; el hierro (también el de pantano y el de las cuevas), la plata, el oro y el azufre piden el de
  bronce. Con menos, la veta se desmenuza en piedra y sale el aviso. Los afloramientos (sílex, obsidiana
  y malaquita) se pican con cualquiera. Cambiarlo no toca el grafo ni la huella del generador.
- **Cuánto da:** lo de su tabla (`drop_count_min`, `drop_count_max`) por golpe, por lo que cunde el pico
  (`harvest_multiplier`: el de bronce, ×1,5).

- **`ore_settings`** en `planet_earth.json`: una por `type_id`, en orden (el shader coge la textura de
  cada una por su posición). Las de cueva llevan `depth_min`.
- **Grupos** (`spot_group`): el hierro de pantano, el carbón, el estaño, la plata, el oro y el azufre
  comparten manchas (`ore_spots_metal`, las pone la primera del grupo: el oro) y se reparten las
  alturas en franjas seguidas (`min_height`, `max_height`; la suavidad de los bordes,
  `height_softness`). La semilla, `cell_size` (240 m), `spot_radius` y `surface_depth` del oro son
  los del grupo entero: todas tienen la misma densidad de manchas, y lo que hace rara a una es la
  poca tierra que queda en su franja. Cada `Spots3D` es lo más caro de una veta: así seis vetas
  cuestan una red de manchas. Con las siete vetas de superficie el generador de la Tierra pasa de
  2,25 a 2,40 µs por vóxel (`VoxelGeneratorGraph.debug_measure_microseconds_per_voxel`).
- **El grafo** (`data/graph_functions/earth_ore_field.tres`) lo genera
  `tools/terrain/build_ore_field.py` desde el JSON, y conecta cada salida a su `OutputWeight` en
  `earth_terrain_terraces.tres`. `Planet._apply_ore_params` vuelve a poner al cargar los valores del
  JSON (semillas, celdas, profundidad y franjas), así que retocarlos no pide regenerar; añadir o
  quitar vetas, o cambiar sus grupos, sí. Cambiar el grafo cambia la huella del generador: la primera
  carga vuelve a hornear el mapa del mundo y los ríos.

### Texturas

`tools/terrain/make_ore_textures.py` las hace sobre las rocas que ya hay, recoloreadas y con su
mineral pintado donde le toca (en las grietas, en las crestas, en manchas o en vetas de ruido
periódico, para que repitan sin costura): casiterita en granito, limonita, capas de carbón en
pizarra, galena, costras de azufre; y para los afloramientos, nódulos de sílex en creta, obsidiana y
malaquita con algo de azurita.

```sh
python3 tools/terrain/make_ore_textures.py [--only=tin,flint]
python3 tools/terrain/build_ore_field.py
godot --headless --editor --quit --path .   # importa
```

Los trozos de cada mena (los objetos, sus escenas y sus iconos) salen de `SurvivalMeshes.ore_chunk` con
`tools/combat/bake_weapons.gd`.
