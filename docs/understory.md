# Sotobosque estilizado

La Tierra registra 24 especies de sotobosque en `planet_earth.json`. Sus prefabs
están en `scenes/planet/planet_items/vegetation/understory/`. Se dibujan en
multimallas. Las plantas recolectables tienen colisión de recogida cerca del
jugador. La tabla reúne las ocho especies de la pradera templada.

| Especie | Prefab | Densidad nominal/m² | LOD0 | LOD1 | LOD2 | LOD3 |
|---|---|---:|---:|---:|---:|---:|
| Helecho de bosque | wood_fern | 0,035 | 2886 | 1103 | 557 | 167 |
| Helecho alto | royal_fern | 0,015 | 2028 | 848 | 475 | 138 |
| Arbusto redondo | round_shrub | 0,016 | 3990 | 1052 | 352 | 116 |
| Arbusto de hoja larga | willow_shrub | 0,010 | 2080 | 864 | 390 | 90 |
| Arbusto florido | flowering_shrub | 0,020 | 3788 | 978 | 312 | 84 |
| Esparraguera | wild_asparagus | 0,020 | 3000 | 1039 | 384 | 207 |
| Planta de hojas anchas | broadleaf | 0,023 | 554 | 264 | 156 | 32 |
| Flores silvestres | wildflowers | 0,030 | 792 | 486 | 270 | 90 |

Las columnas de LOD cuentan triángulos por planta. Las densidades son anteriores
a los filtros de ruido, bioma, altura y pendiente; no son una cuenta final de
plantas por metro cuadrado.

### Jungla

| Especie | Prefab | Generador | Densidad nominal/m² | Escala | LOD0 | LOD1 | LOD2 | LOD3 |
|---|---|---|---:|---|---:|---:|---:|---:|
| Helecho alto | royal_fern | jungle_ferns | 0,11 | 1,1-2,1 | 2028 | 848 | 475 | 138 |
| Planta de hojas anchas | broadleaf | jungle_broadleaf | 0,17 | 1,35-2,6 | 554 | 264 | 156 | 32 |
| Helecho arborescente | tree_fern | jungle_tree_ferns | 0,012 | 1,6-2,7 | 4024 | 1644 | 764 | 217 |
| Heliconia | heliconia | jungle_heliconia | 0,02 | 1,1-1,6 | 552 | 308 | 135 | 45 |
| Oreja de elefante | elephant_ear | jungle_elephant_ear | 0,025 | 1,0-1,6 | 210 | 134 | 99 | 32 |

- **Helecho arborescente**: estípite fibroso de 1,4 m en la malla (3-4 m en el mundo), más grueso
  al pie, con peciolos secos bajo la corona; doce frondas de 13 pares de pinnas que se arquean y
  caen por la punta, y tres báculos enrollados en el centro. El estípite usa tramos sin cono
  (`taper` de `_stem`: cada tramo acaba con el ancho del siguiente) y 7 caras.
- **Heliconia**: ocho hojas en pala (`PROFILE_PADDLE`) sobre peciolos largos, las viejas abiertas
  y con la punta doblada, y tres inflorescencias de brácteas rojas en zigzag con la quilla amarilla
  (flores todo el año).
- **Oreja de elefante**: siete hojas acorazonadas (`PROFILE_HEART`) que cuelgan de peciolos
  largos; las nuevas, más claras y erguidas.
- Las tres son perennes (`kind` 3), se recogen como fibra y usan siembra única hasta la banda 2
  (176 m), como los arbustos: plantas de 2 a 5 m no pueden aparecer de golpe a 88 m. Los morph del
  helecho arborescente y la heliconia empiezan más lejos (22/48/80 y 16/36/60 m). Sin sombra.
- `_leaf` admite un perfil (`PROFILE_LANCE` por defecto, el de siempre) y `_stem` un `taper` y un
  número de caras; con los valores por defecto las demás especies no cambian.

## Modelo y material

`scripts/planet/understory_geometry.gd` construye hojas curvas con pliegue,
tallos y pétalos opacos, sin texturas ni recortes alfa. Los helechos tienen
frondes con pares de hojuelas algo arqueadas; las esparragueras tienen tallos,
ramillos y hojas finas.

- El arbusto redondo, el florido y el abedul enano combinan un lóbulo central
  y cuatro o cinco laterales a distintas alturas. El esqueleto conecta la cepa
  con 48 a 54 ramilletes. Los brotes altos tienen un verde más cálido y el
  interior de la copa se oscurece. El arbusto redondo se extiende hacia el suelo
  y el florido crece en vertical. Sus racimos tienen tres flores de cinco pétalos.
- **Sauce arbustivo**: doce varas curvas abiertas en abanico, cada una con su
  inclinación, y alguna rama lateral; hojas estrechas alternas en espiral que apuntan
  hacia la punta y cuelgan un poco (antes, pares a los lados como un helecho y una
  estrella regular vista desde arriba).
- **Esparraguera**: diez tallos finos que se arquean hacia fuera y caen, quebrados en
  zigzag en cada nudo, con ramillas cortas y penachos de tres cladodios (antes, seis
  cañas rectas que parecían bambú).
- **Enebro rastrero**: siete brazos que serpentean a ras de suelo, cada uno con un
  brazo secundario, cubiertos de ramillas en cepillo con acículas en verticilos de
  tres (antes, una estrella de diez brazos con rosetas de acículas).
- **Brezo**: las puntas de 26 brotes cubren una cúpula baja, más ancha que alta;
  cada brote sale de la horquilla de un tallo de la cepa, tumbado hacia el borde y
  derecho en el centro (antes, una empalizada de varillas rectas).
- **Hojas anchas**: roseta de trece hojas, las exteriores más viejas, grandes,
  oscuras y caídas; las del centro, tiernas y erguidas. Cuatro tramos de curva en
  LOD0.

Cada especie define su copa como un elipsoide, o como la unión de lóbulos en las
matas de `_branching_shrub`. Las hojas se orientan hacia fuera de la copa y sus
normales se mezclan con la normal de la copa (0,2 en flores, 0,84 en los arbustos
redondos). Así la mata se ilumina como un volumen. Con lóbulos,
la normal es una mezcla suave de las de cada lóbulo, así que cada bulto tiene su luz
y la junta entre dos no hace escalón. Esa normal nunca apunta hacia abajo y se inclina hacia el cielo: las hojas
bajas y tumbadas quedaban de espaldas a la luz y salían negras. El material activa `volume_normal_both_faces`, para que el envés use la
misma normal; con el volteo normal de Godot, una hoja vista por detrás recibía una
normal hacia el interior y salía casi negra. El interior y la base de la copa se
oscurecen en el color de vértice, y cada rama o fronde tiene su propio tono. La luz
ambiental del material sube de 0,08 a 0,14; las zonas secas, las hojas muertas y el
brillo de ráfaga de la hierba no se aplican (o muy atenuados) al sotobosque.

La construcción es determinista. Las instancias de una especie comparten sus cuatro mallas.
`understory_mesh.gd` permite ver cada prefab en el editor y entrega los cuatro
LODs al cargador del planeta sin necesitar que el nodo entre en el árbol.

Se reutiliza `grass_wind.gdshader`, activando `use_vertex_color` para distinguir
hojas, ramas y pétalos dentro de una sola superficie/material. Esta opción queda
desactivada por defecto en la hierba existente. Los colores de vértice se
convierten a lineal al construir la malla; los uniforms siguen usando
`source_color`.

UV contiene la transversal y semilla por hoja; UV2 codifica altura normalizada
de la planta y la marca de geometría refinada. `CUSTOM0` lleva los datos del morph
de LOD, como en la hierba: desplazamiento respecto al eje de cada hoja o tallo y
`4 · LOD de la malla + último LOD de la pieza`. El viento mantiene la raíz fija
y aumenta la flexión hacia arriba. Los materiales reciben la dirección del sol,
posición del planeta y viento/clima por la misma ruta que la hierba.

## LODs

Cada grupo de hojas conserva el contorno con la hoja terminal y una hoja
intermedia. Las hojas del interior desaparecen antes. Las ramillas de los
arbustos solo se dibujan en LOD0 y las ramas llegan hasta LOD1. En el lino
y el nabo silvestres, los tallos que sostienen flores permanecen mientras
se vea el racimo, también en las dos mallas lejanas.
Una hoja de un solo tramo es un triángulo con la base en su parte ancha.

Las supervivientes se ensanchan ×1,23 por nivel (`WIDTH_GROWTH`), el mismo factor
que usa el morph del shader: las hojas que desaparecen se estrechan hasta cero y el
resto se ensancha de forma continua con la distancia (ventanas de 14→20, 30→42 y
48→64 m). No se generan impostores de imagen.

## Distribución y distancia

Cada especie tiene un generador por superficie (`EMIT_FROM_FACES`), con ruido 3D,
semilla propia y variación de escala. Los helechos, arbustos verdes, hojas anchas
y flores usan la máscara verde; el arbusto florido y la esparraguera usan la
transición verde/arena. Es una distribución de bioma, no una detección de sombra
de árboles ni una simulación de humedad.

Los límites inferiores están entre -35 y -20 m respecto al radio del planeta,
por encima del mar actual (radio - 50 m). La pendiente máxima es de 32 grados.
Los límites superiores y densidades se ajustan en los generadores del JSON.

Por defecto, `understory_lods` encadena las bandas de terreno como la hierba
(`grass_lods.md`). La banda 0 llega a 40 m, la 1 cubre de 28 a 88 m y la 2 de
64 a 176 m. En este caso la banda 2 solo registra LOD3.

El sauce de pradera, el arbusto redondo y el florido usan `single_band`.
Cada banda del instancer genera posiciones distintas, así que se elige una
sola para todo el recorrido según la distancia de vegetación (0, 1 o 2).
La raíz se ajusta al SDF y la misma instancia sirve para recoger fibra.
El sauce de ribera usa su propia máscara y llega como máximo a la banda 1.

Con distancia larga, el motor mide desde el punto más cercano de la caja del
bloque. A los 28, 50 y 72 m puede sustituir la malla de los arbustos por una
más ligera. Son los finales del morph más 8 m de margen para el ajuste al
terreno y la actualización de bloques. En motores sin
`mesh_lod_range_from_bounds` se conserva la malla detallada con morph.

## Comprobación

Con el ejecutable de Godot que contiene Voxel Tools:

```sh
godot --headless --path . res://tests/vegetation/test_understory.tscn
godot --headless --path . res://tests/vegetation/test_grass_instancer.tscn
godot --path . res://tests/vegetation/understory_preview.tscn -- --capture
godot --path . res://tests/vegetation/grass_lod_preview.tscn -- --capture --understory
```

La prueba recorre los prefabs que la Tierra registra con `understory_lods`.
Verifica las cuatro mallas, caché, normales, orientación de triángulos, datos de
morph y presupuestos. Comprueba el relevo de bandas por generador según la
distancia configurada y las colisiones de recogida.

La galería guarda catálogo, los cuatro niveles de detalle, un primer plano de
helechos y una composición mixta de día y a contraluz en `build/understory/`.
La prueba nativa usa las densidades y escalas del JSON con un terreno plano:
desactiva las máscaras de bioma para hacer visibles todas las especies y
mantiene el ruido de grupos. Guarda vistas cercanas, elevadas y un recorrido.
El coste medido junto con la hierba está en `grass_lods.md`.

Para ver las incorporaciones en una partida abierta, recargar la escena del
planeta: los items y mallas se registran durante la carga.

## Estaciones

Cada pieza lleva su tipo en `COLOR.a` (hoja, tallo o flor) y cada especie su comportamiento en
`SEASONS` de `understory_geometry.gd`: las herbáceas se agostan, los arbustos caducos cambian de
color y pierden la hoja, y las flores se abren en su ventana. En primavera florecen el arbusto
redondo (amarillo), el florido (más racimos coral), el sauce (amentos) y la hoja ancha (espigas);
las flores se generan al final de cada especie para no cambiar la forma de la mata. Ver
[seasons.md](seasons.md).
