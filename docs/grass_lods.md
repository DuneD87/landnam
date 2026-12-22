# Hierba con hojas geométricas e impostores

Las cinco variantes terrestres (verde, verde pajizo, amarilla, tundra y jungla)
usan hojas geométricas hasta 88 m. A partir de 64 m entran las tarjetas de
grupos de matas. El ajuste **Distancia de la hierba** se aplica al volver a
cargar el planeta. Corta llega a 40 m, Media a 160 m y Larga a 320 m.
El ajuste de densidad afecta a todas las bandas.

## Mallas cercanas

`scripts/planet/grass_geometry_lods.gd` separa las 64 hojas del asset por conectividad
y construye una selección anidada de hojas, repartida por las puntas de la mata.
Reconstruye cada hoja como una cinta Bézier y añade 32 hojas más bajas (copias
giradas del asset, al 40–76 % de su altura) que se extienden más allá de la mata.
Las zonas cálidas también admiten hasta cuatro espigas por mata. Sus tallos
reservan seis de sus nueve tramos para la espiga. Se estrechan con el frío y
desaparecen en el mismo relevo que las hojas bajas, entre 10 y 16 m.

| Mesh LOD | Hojas | Vértices | Triángulos | Forma |
|---|---:|---:|---:|---|
| 0 | 96 + 4 tallos | 676 | 476 | Cuatro tramos en las 12 hojas de silueta, tres en las 36 siguientes y dos en las 48 bajas |
| 1 | 48 | 336 | 240 | Tres segmentos de la misma curva, anchura ×1,55 |
| 2 | 24 | 120 | 72 | Dos segmentos siguiendo la hoja, anchura ×2,4 |
| 3 | 12 | 36 | 12 | Un triángulo por hoja, anchura ×3,7 |

- **Forma de la hoja.** El factor de anchura (`WIDTH_SCALE`) es 0,54. La base
  mantiene la cobertura y la hoja se afina pronto hacia una punta larga.
- **Arqueado.** Las 12 hojas de silueta (las que llegan a LOD3) conservan raíz y
  punta del asset, y con ellas la altura y el contorno de la mata. Las demás se
  abren hacia fuera y caen por la punta, hasta unos 20° por debajo de la horizontal,
  según su semilla. Se doblan por la cara: su anchura queda perpendicular a la
  dirección en la que caen. La normal de la punta usa la tangente de su último
  tramo, para que no se invierta en los LODs de pocos tramos.
- **Anchura por nivel.** Crece ×1,55 por nivel (`GrassGeometryLods.WIDTH_GROWTH`) y
  compensa parte de la cobertura perdida sin aumentar la altura de la mata.

Todos los niveles heredan el material de su variante y el mismo shader de viento.

## Bandas del instancer

Cada banda de `VoxelInstancer` genera bloques también cerca de la cámara.
El shader encoge las instancias al entrar y salir según su distancia real.
Los bloques salen del dibujo cuando incluso la esquina más cercana queda fuera
del fundido y del margen de seguridad.

| Banda | Visible | Fundido de salida | Representación | Desde el ajuste |
|---|---|---|---|---|
| 0 | 0–40 m | 28–40 m | LOD0–LOD2 | Corta |
| 1 | 28–88 m | 64–88 m | LOD2–LOD3 | Media |
| 2 | 64–160 m | 136–160 m | Tarjetas | Media |
| 3 | 136–320 m | 296–320 m | Tarjetas a media densidad | Larga |

`grass_lods.patch_mesh` en `planet_earth.json` apunta a
`data/vegetation/grass_patch.res`. Los ajustes `patch_split_m` y `max_distance_m`
fijan los extremos de las dos bandas de tarjetas. La distancia del sotobosque
sigue su propia tabla. Las bandas nuevas se registran después de los impostores
de árboles para conservar los identificadores y las semillas de los demás objetos.

### Horneado y aspecto

`tools/vegetation/bake_grass_patch.tscn` distribuye cuatro matas de LOD2 y
guarda su silueta de perfil y desde arriba en dos capas de 256 × 256 con mipmaps
que conservan la cobertura. Cada capa guarda en gris la posición a lo largo de
la hoja. Solo hay que repetir el horneado si cambia la geometría o el reparto.

```sh
godot --path . res://tools/vegetation/bake_grass_patch.tscn
```

Cada tarjeta usa dos planos cruzados y uno horizontal (seis triángulos).
El ángulo con la vertical del planeta regula el paso a la vista cenital.
La última banda ensancha el grupo ×1,55 en horizontal y conserva su altura.
`grass_patch_impostor.gdshader` aplica la paleta de la variante, las manchas
del prado, las ráfagas, el cambio de estación y la nieve. La luz usa la normal
radial media. Los generadores conservan las máscaras del bioma y el shader
excluye las calles y la tierra arada en la raíz del grupo.

`Planet._set_mesh_lod_ratios` asigna los cuatro ratios en dos pasadas. El módulo
recorta cada ratio al intervalo [anterior, siguiente] con los valores que tiene en ese
momento, así que asignados en orden los primeros quedaban recortados al valor por
defecto del siguiente. Por ese motivo la hierba pedía LOD0 hasta 40 m y usaba 0,35 · 48 m.
Los árboles, que no configuran distancias, conservan las que venían usando de hecho
(270 / 460 / 768 m).

## Morph de LOD por mata

Cada bloque del instancer comparte una malla. El shader interpola por mata
antes de que cambie la geometría del bloque entero.

- La geometría hornea en `CUSTOM0` el desplazamiento de cada borde respecto al eje de
  su hoja (xz) y `4 · LOD de la malla + último LOD en el que sigue la hoja` (w).
  Como la cinta tiene el borde horizontal, el canal y queda disponible para
  la raíz local (x y z en milímetros, 12 bits por eje). El signo negativo
  identifica las espigas. El sotobosque sigue usando los tres ejes para el borde.
- El shader calcula un nivel continuo a partir de la distancia de la mata y las
  ventanas `lod_morph_start/end` (hierba: 10→16, 24→34 y 46→62 m). Las hojas que no
  existen en el siguiente nivel se estrechan hasta cero y las supervivientes se
  ensanchan ×1,55 por nivel. Una malla más detallada de lo necesario imita la
  siguiente; una más simple se deja como está.
- Con `mesh_lod_range_from_bounds` la distancia se mide al punto más cercano
  de la caja del bloque. Después del morph, el instancer espera otros 4 m
  en la primera banda, 5 m en la segunda y 8 m en las tarjetas para absorber
  el ajuste al relieve y el intervalo entre revisiones. Puede retirar
  triángulos ya invisibles sin cortar la parte visible de la mata. En motores
  sin esa propiedad se mantiene una malla por banda y se mide desde el centro
  con margen para la semidiagonal del bloque.
- Una semianchura mínima de 0,6 px (tope ×2,5) evita que las hojas lejanas parpadeen
  y dejen de cubrir el suelo.

`test_grass_instancer.gd` comprueba en cada banda que ningún bloque cambia a una malla
más simple antes de que sus matas terminen el morph y que el rango cubra el fundido.

## Densidad y manchas

Los cinco generadores cercanos usan `EMIT_FROM_FACES`. La densidad es por m² y no
depende de la resolución del terreno. La verde lleva además ruido 3D de manchas
(frecuencia 0,045, `threshold` 0,3, `falloff` 0,25, `on_scale` 0,3), que deja el
~70 % del suelo dentro de alguna mancha, con bordes suaves. La capa lejana usa la
misma semilla, así que las manchas continúan en todas las bandas. La escala mínima
de las matas verdes sube de 0,5 a 0,75: las más pequeñas apenas se veían y más
cobertura por mata cuesta menos que más matas.

| Generador | Dentro de las manchas | Media | Antes |
|---|---:|---:|---:|
| Verde, banda 0 | 1,2 /m² | ~0,84 /m² | ~1,25 /m² (bandas 0 y 1 superpuestas) |
| Verde, banda 1 | 0,84 /m² | ~0,59 /m² | ~0,25 /m² |
| Verde, banda 2 | 0,1875 tarjetas/m² | ~0,13 /m² | 0,75 matas/m² |
| Verde, banda 3 | 0,09375 tarjetas/m² | ~0,066 /m² | Sin cobertura |

El umbral del ruido de `VoxelInstanceGenerator` recorta más cuanto más negativo es:
con 0 sobrevive el 53 %, con −0,2 el 28 %, con 0,15 / `falloff` 0,2 el 55 % y con
0,3 / `falloff` 0,25 el 70 %. Con hojas finas, una cobertura menor se leía como una
pradera calva. Las variantes amarilla y verde-amarilla mantienen sus densidades: son
la hierba principal de sus biomas. En el planeta real las máscaras de bioma
(`noise_graph`) se aplican además del ruido.

### Pradera entre el bosque y la taiga

Las cuatro bandas de hierba verde empiezan a la cota −25 m respecto al radio del
planeta (25 m sobre el mar). La densidad crece durante los primeros 8 m de
desnivel para suavizar la transición desde la arena. A partir de 34,5° de latitud norte o sur
(`meadow_from_latitude`), el nodo `open_meadow` deja pasar la hierba aunque ya
haya terminado la franja de bosque. El clima sigue marcando el relevo con la
hierba de tundra. Se conservan las manchas, la pendiente máxima y los filtros
de superficie, ríos y caminos. Los demás generadores usan el umbral por defecto
del grafo y mantienen la máscara de bosque.

### Hierba alta de la jungla

`low_poly_grass_jungle.tscn` es la misma malla con un gradiente verde amarillento
(raíz `(0,26, 0,34, 0,10)`, punta `(0,70, 0,76, 0,30)`). La siembran `jungle_grass`
(bandas 0 y 1, 1,3 /m² dentro de las manchas) y `jungle_grass_far` (bandas 2 y 3,
0,20 y 0,10 tarjetas/m²), solo en las regiones `jungle` (`"region": "jungle"`). Escala 1,7-2,2: la
mayoría de las puntas de la malla quedan entre 0,4 y 0,6 m, así que la mata típica
llega a la cintura (~1-1,1 m) y alguna hoja pasa de 1,5 m; la verde normal (0,75-2,0)
se queda por debajo de la rodilla de media. Manchas más marcadas que las del prado
(frecuencia 0,03, `threshold` −0,1, `falloff` 0,25: ~40 % del suelo, clapas de
15-30 m), con la misma semilla en las dos capas.

## Modelo, paleta e iluminación

Los cinco materiales de `low_poly_grass*.tscn` tienen su propio gradiente en
sRGB. La raíz se mezcla al 52 % con el tono de suelo de cada variante. Entre
28 y 105 m se suavizan las normales y se aproxima el color al suelo antes de
aplicar el cambio estacional. Las mallas fuente permanecen intactas. El juego
genera las hojas al cargar la vegetación, antes de registrar los LODs.

Atributos generados en los cuatro niveles:

- **UV.x**: transversal de la hoja, de 0 a 1. El shader curva ligeramente la normal
  a lo ancho para dar un pliegue suave.
- **UV.y**: semilla por hoja, compartida entre LODs.
- **UV2.x**: recorrido raíz–punta, independiente de la altura y escala de la mata.
  Controla el gradiente, la oclusión, la transmisión y la flexión.
- **UV2.y** guarda 1 más la altura de la hoja antes de arquearla. Las dos orillas
  y todos sus LODs comparten la misma altura. El 1 distingue la cinta de la malla original.
- **CUSTOM0**: datos del morph (ver arriba). Sin ellos el morph no desplaza nada.

La variación por mata usa un hash entero de celdas de 25 cm relativas al centro
del planeta, en lugar del índice de instancia que se repite en cada MultiMesh.
Encima, dos ruidos de valor 3D (26 m y ~8 m, `meadow_scale`) forman manchas de
prado: deciden el tono de cada mata entre verde profundo y verde amarillento, su
luminosidad (hasta ±12 % por zona) y, en su extremo cálido, zonas secas que tiran hacia paja. Un
8 % de las hojas de cada mata sale seca (`dead_blade_ratio`). Las hojas que dobla
una ráfaga se aclaran (`wind_sheen`), y una onda de brillo recorre el prado con el
viento. Los mismos campos de ruido reducen la altura de la mata hasta un 24 % por
zona y un 12 % adicional en zonas secas.

## Movimiento y coste del viento

`Planet._move_grass_wind` acumula el desplazamiento del aire de `WindField`.
El frente viaja al 55 % de la velocidad con brisa suave y se aproxima a 7 m/s
en un temporal. Al virar, las ráfagas siguen desde su posición actual. La Luna
carece de hierba y deja intactas las variables globales que publica la Tierra.

`GrassGeometryLods` genera una textura 3D de ruido de 32³ texeles R8 (32 KiB)
compartida por todas las bandas. El color la consulta en coordenadas del planeta
y el viento la desplaza a dos escalas, con celdas de 8 y 2 m. Al envolver el
desplazamiento cada 256 m encajan los dos periodos. La GPU interpola las ocho
esquinas de cada celda. La semilla de la hoja modula su flexibilidad y el temblor
de la punta se apaga entre 8 y 28 m.

Cada raíz muestrea el frente en su posición. La punta responde con retraso
según la altura de la hoja y la cresta de la ráfaga aclara el haz. La rotación
progresiva incluye la inclinación inicial para evitar que las hojas se estiren.
El sotobosque y los cultivos conservan su deformación propia.

`Planet.update_grass_contact` publica la posición de los pies respecto al
planeta y un segmento de hasta 2,2 m que se acorta al detenerse. Solo las matas
a menos de 5 m calculan la distancia de sus raíces a ese segmento y combinan
la presión lateral con el viento. El vuelo libre y los teletransportes reinician
la estela. El contacto es visual y no se guarda en la partida.

### Coste de las tarjetas de hierba

Pradera plana de `grass_lod_preview.tscn`, cuatro variantes juntas sin máscaras
de bioma, densidad media, RX 9070, Godot 4.6 Forward+, 1280 × 720 con escala
de render 0,65. Se alternaron dos terrenos en el mismo proceso, cada uno con
su instancer. El anterior usaba las bandas geométricas de 88 y 130 m. Se midió
el viewport completo en orden anterior, nuevo, nuevo y anterior. Cada valor es
la media de dos medianas de 70 fotogramas, tras descartar los 20 primeros de
cada tanda. La frecuencia en estas vistas estuvo alrededor de 2,9 GHz.

| Distancia | Altura de cámara | GPU anterior | GPU con tarjetas |
|---|---:|---:|---:|
| Media | 1,7 m | 0,83 ms | 0,85 ms |
| Media | 42 m | 0,59 ms | 0,65 ms |
| Larga | 1,7 m | 0,98 ms | 0,87 ms |
| Larga | 42 m | 0,74 ms | 0,69 ms |

Media añade una banda. Larga sustituye la geometría lejana por tarjetas y
añade la banda exterior. El resultado depende del relieve, la resolución y
la vegetación visible. Estas medidas corresponden a la escena de prueba.

### Medición anterior a los impostores en pradera plana con viento

Godot 4.6 Forward+, RX 9070, 1920 × 1080 a escala 1, distancia y densidad medias,
viento ×1,8. Misma distribución del instancer en `grass_lod_preview.tscn`,
alternando mallas, distancias de cambio y shader de ambas versiones. Tiempo de GPU del viewport
completo, media de dos medianas de 180 fotogramas por versión tras 65 de calentamiento.

| Altura de cámara | Ráfagas viajeras | Con espigas, contacto y cambio por caja | Reducción |
|---|---:|---:|---:|
| 1,5 m | 1,45 ms | 1,19 ms | 18 % |
| 9 m | 1,78 ms | 1,52 ms | 15 % |

Con la cámara a 3 m se recorrieron 200 m en 600 fotogramas, dos veces por
versión. La media de las medianas de GPU pasó de 1,48 a 1,25 ms. El intervalo
entre fotogramas en el percentil 95 pasó de 1,72 a 1,47 ms. La mediana de CPU
del render se mantuvo cerca de 0,24 ms. Los tiempos corresponden a la escena
de prueba. En el juego también cuentan el relieve, la atmósfera y el resto
de la simulación.

## Luz de las hojas

El shader de hierba compone una sola luz difusa envolvente, transmisión cálida
hacia las puntas y un reflejo ancho tenue. No añade el SSS ni el rim genéricos del
include, que duplicarían la contribución. La transmisión y los reflejos reciben
las sombras; las luces locales funcionan también de noche.

El entorno proporciona el ambiente del cielo. En la hierba, cada luz direccional
sobre el horizonte aporta un poco de luz dispersa entre las hojas, más intensa
en las puntas en sombra. La oclusión de la raíz atenúa cada contribución una
vez. Las luces locales, los cultivos y el sotobosque conservan su iluminación.

`planet_lighting.gdshaderinc` sigue proporcionando los uniforms y el terminador
planetario. La normal radial se inicializa antes de pasársela al helper. La
iluminación compartida de los árboles y otros materiales no se modifica.

### Entorno de la prueba

La pradera de prueba conserva el ACES, glow, niebla, luz ambiental y configuración
de sombras de `scenes/maps/sun.tscn`. El suelo usa la textura del bioma verde con la
escala triplanar del terreno (`meadow_ground_material()`): con un color liso, los
claros entre matas parecían agujeros y no el césped corto que se ve en el juego. Carga los ocho items de hierba (cuatro variantes,
cada una con capa cercana y lejana). El cielo es un color plano; no reproduce el
compositor de atmósfera ni el terreno completo del planeta.

La galería `grass_quality_preview.tscn` añade primeros planos y vistas con luz
frontal, contraluz, sombra proyectada y antorcha nocturna. Usa distribución fija
y viento parado para comparar forma e iluminación. La sombra de la galería es
completa, más severa que la opacidad 0,85 configurada para la pradera.

## Validación

Con el ejecutable personalizado de Godot que contiene Voxel Tools:

```sh
godot --headless --path . --script res://tests/vegetation/test_grass_geometry_lods.gd
godot --headless --path . --script res://tests/vegetation/test_grass_patch_mipmaps.gd
godot --headless --path . res://tests/vegetation/test_grass_instancer.tscn
godot --path . --script res://tests/vegetation/test_foliage_lighting.gd
godot --path . res://tests/vegetation/grass_lod_preview.tscn -- --capture
godot --path . res://tests/vegetation/grass_quality_preview.tscn -- --capture
```

Las pruebas comprueban los cinco assets, puntas y altura conservadas, normales,
triángulos no degenerados y orientación de caras, UVs, datos de morph y anidamiento
de hojas por LOD, presupuesto geométrico, registro de las 20 bandas, asignación de
ratios, relevos encadenados, mallas por banda sin saltos, materiales y viento.
La prueba del instancer recorre los tres alcances en memoria y restaura el valor previo.

La escena gráfica usa el VoxelInstancer real sobre un terreno plano, con las
densidades, escalas y LODs del planeta para las cuatro variantes. Desactiva las máscaras
de bioma para llenar el terreno de prueba. Guarda capturas a ras de suelo, elevadas,
durante un recorrido y a contraluz en `build/grass_lods/`. La vista `native_backlit`
baja el sol al horizonte delante de la cámara para comprobar la transmisión.
`native_flight` mira desde 42 m de altura y `native_100m` amplía el relevo
con el centro del encuadre a 100 m. Con `--green` se aísla la variante verde.
`--grass-distance=0`, `1` o `2` selecciona Corta, Media o Larga sin guardar
el ajuste. Sin `--capture`, permite recorrer la pradera con WASD, subir/bajar con E/Q y
acelerar con Shift. Con `--understory` carga también el sotobosque.

### Coste medido en la optimización original de los LODs

Tiempo de GPU de la vegetación (fotograma completo menos el mismo fotograma con el
instancer oculto), mediana de 200 fotogramas en la pradera de prueba con hierba,
sotobosque y el suelo con textura, 2560×1440, Godot 4.6 Forward+, RTX 4080 SUPER:

| Vista | Antes | Después | Primitivas antes → después |
|---|---:|---:|---:|
| A ras de suelo | 4,38 ms | 2,11 ms | 11,1 M → 5,3 M |
| A ras de suelo, lateral | 3,83 ms | 2,05 ms | 8,9 M → 4,9 M |
| Elevada (14 m) | 4,17 ms | 2,03 ms | 8,1 M → 4,5 M |
| Alta (45 m) | 4,20 ms | 1,60 ms | 7,3 M → 3,3 M |

El fotograma completo a ras de suelo pasa de 5,28 a 3,01 ms, y las instancias
cargadas de 860.937 a 213.430. Solo las mejoras de rendimiento dejaban la vegetación
en ~1,5 ms; las hojas finas y más numerosas, las matas más grandes y el color
cuestan el resto. Antes, las bandas lejanas 2 y 3 costaban 1,0 y 2,4 ms casi por
completo en matas ocultas cerca de la cámara con mallas LOD0. La prueba plana no
reproduce el relieve ni la atmósfera del planeta: es una comparación de carga con
la misma escena, no una medida de FPS del juego.

Un recorrido de 90 pasos de 25 cm con el viento parado no muestra picos de
diferencia entre fotogramas en las franjas donde cambian las mallas de los bloques.

El arranque del proyecto presenta avisos previos del complemento de Git ausente,
dos audios no encontrados y recursos retenidos por autoloads al salir.
