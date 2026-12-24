# Agricultura

El campo es una inversión: se ara, se siembra con parte de lo que se cosechó (la cebada y las habas se
siembran con su propio grano) y, regado y en su estación, da al cabo de unos días más de lo que costó.
Lo lleva el jugador desde el principio de la partida y, con una base, también un colono labrador.

Por defecto nada se pierde. Lo que no se riega o está fuera de su estación no crece, pero tampoco se
seca ni se hiela; espera a que se le atienda. Las reglas duras se encienden en `FarmingRules`.

## Cultivos

`Crops.DATA` (`scripts/farming/crops.gd`). El índice en `Crops.LIST` es el turno de la orden del
Labrador.

| Cultivo | Se siembra con | Días | Frío máximo | Da por celda |
|---|---|---|---|---|
| Cebada | `barley` (el grano) | 4 | 0,6 | 4-6 de cebada |
| Habas | `broad_bean` (las habas) | 3 | 0,55 | 3-5 de habas |
| Nabos | `turnip_seed` | 3 | 0,8 | 3-4 nabos (uno por mata) y 1-2 semillas |
| Lino | `flax_seed` | 4 | 0,6 | 3-5 de fibra vegetal y 1-2 semillas |

- **Días**: los días de juego (una hora real cada uno) que tarda en madurar, regado y en su estación.
- **Frío máximo**: el `Seasons.chill` del sitio a partir del cual deja de crecer. Se apaga poco a poco
  en los 0,15 anteriores (`Crops.season_factor`). El nabo aguanta casi todo el invierno; las habas son
  las más delicadas.

Crece a la vista, sin saltos (`Crops.look`):

1. Del 0 al 15 %, el brote (`crop_sprout`), de 0,55 a 1,4 de escala. Recién sembrado ya se ve un
   tallito donde se ha sembrado, y salta un poco de tierra.
2. Del 15 % al 100 %, la mata joven, desde lo que mide el brote crecido (`young_from` en `Crops.DATA`:
   0,22 la cebada y el lino, 0,25 las habas, 0,5 el nabo) hasta 1.
3. Al 100 %, la mata madura.

El campo se vuelve a dibujar en cuanto alguna mata ha cambiado de tamaño un 2,5 % desde la última vez
(`REDRAW_SCALE`).

Las mallas son del sotobosque (`UnderstoryGeometry`: `barley_young` / `barley_ripe`, `bean_*`,
`turnip_*`, `flax_*`), con su viento y sus colores de estación.

### Las primeras semillas

En los prados crecen las variantes silvestres (`wild_barley`, `wild_bean`, `wild_turnip`,
`wild_flax`): sueltas, como la milenrama (generadores `wild_*_generator_green`; el nabo y el lino
también en los fríos, `_cold`). Se arrancan con E mirándolas (`GroundPickup.PLANTS`) y dan su semilla
o su grano. Los huertos y los puestos de comida de los poblados también las venden
(`SettlementTrade.STOCK`).

## El jugador

La **azada** tiene dos modos. **B** con la azada en la mano los cambia (`PlayerFarming.toggle_mode`),
con un aviso:

- **Allanar**: lo de siempre (`TerrainLeveling`).
- **Arar**: el golpe allana la celda de 1 m que se mira y la deja arada. El aro de la azada pasa a ser
  un cuadrado verde sobre la celda (tenue si ya está arada; rojo si no se puede arar).
  - No se ara en roca (suena y salta polvo, como al picar).
  - Tampoco donde estorba algo del mundo: un tronco, una piedra o un mueble (`blocked_at`).
  - La primera celda empieza un campo, orientado hacia donde mira el jugador. Las siguientes, a menos
    de 1,5 m de altura de él, se suman a la rejilla de ese campo (como mucho 32 × 32 celdas).

Con algo seleccionado en la barra rápida, el **clic** sobre la tierra arada:

- **Semillas** (cualquier objeto con `SeedTrait`): siembra la celda. Manteniendo el clic se sigue
  sembrando cada 0,25 s según se mira. Las habas, si no se mira tierra arada, se comen como siempre.
- **Odre**: riega la celda y las de alrededor (3 × 3), un trago por celda que lo necesite. Si no se
  mira tierra arada, se bebe.

**E** sobre una celda:

- Madura, la cosecha al inventario; lo que no cabe cae al suelo.
- Si no, dice cómo está: vacía, creciendo (con su %), seca o con frío. Creciendo, también cuánto le
  falta al ritmo de ahora (estación y `growth_speed`, en tiempo de juego) y, si el agua no le llega
  hasta entonces, cuánto le dura.

Arar da 1 de XP por celda (`till`, con límite de lo repetido) y cosechar 3 (`harvest_crop`). Ver
docs/progression.md.

## El campo

`CropField` (`scenes/world/crop_field.tscn`) es una rejilla de celdas de 1 m sobre su propio plano. Se
guarda como un objeto más del planeta (`save_category = "planet"`). Cada celda lleva:

- su altura;
- el cultivo;
- lo crecido (0 a 1);
- el agua (días de humedad que le quedan);
- los días que lleva seca.

Cada 2 s el campo avanza el tiempo de juego que ha pasado (`_grow`):

- La lluvia cercana moja (`rain_days_per_hour`, hasta `rain_cap_days`; la nieve, la mitad). Solo cerca
  del jugador, como los bebederos.
- El agua se gasta un día por día.
- Lo que tenía agua y está en su estación crece `días × factor de estación × growth_speed / días del
  cultivo`.
- Lo seco suma días de sequía.

Lo maduro se queda maduro hasta que se cosecha. Cosechar deja la celda arada y vacía.

**Lo que se ve.** La tierra arada no es una malla. La dibuja el terreno (`planet_biomes.gdshader`,
bloque 6d), así que no se separa del suelo con los LOD:

- `Farmland` sube a los sombreadores, como texturas globales, los 16 campos más cercanos a la cámara (a
  menos de 400 m): su rejilla y una máscara de arado y húmedo (`shaders/lib/farmland.gdshaderinc`).
- El terreno pinta los surcos (dos por celda, a lo largo del eje X del campo) con terrones, relieve en
  la normal y más oscuro lo húmedo. La tierra es mate también mojada (rugosidad 0,96 seca, 0,8
  mojada) y conserva el detalle de la normal del terreno.
- De lejos los surcos se funden en tierra lisa: cuando un píxel cubre de 4 a 14 cm
  (`farmland_furrow_fade_start` / `_end`). Más finos que el píxel, el dibujo se plegaba en ondas
  grandes (muaré).
- La hierba (`grass_wind.gdshader`) no brota sobre la tierra arada.

Las matas son un MultiMesh por malla, en dos filas por celda, con el material del sotobosque y
`farmland_crop = true` para que no se escondan a sí mismas.

**El suelo bajo las matas.** Cada celda mide la altura del suelo en cuatro puntos (`SAMPLES`, a 1/4 y
3/4 de cada lado) y cada mata va a la altura que sale entre ellos, 3 cm hundida. Así sigue una celda
en cuesta. Se mide con el rayo afinado de la azada (`TerrainLeveling.voxel_tool`): sin afinar, el rayo
da la altura de vóxel en vóxel y las matas quedaban en el aire.

- Al arar, se miden la celda y las de dos alrededor, que el allanado también toca.
- Con la cámara a menos de 60 m, se vuelven a medir 24 celdas cada 2 s, por turnos, para seguir lo
  que se cave o se allane al lado.
- Al cargar la partida, se miden todas en cuanto el suelo de alrededor está cargado.

## Los campos de los poblados

Alrededor de los poblados hay campos de adorno (`SettlementCropland`, ver docs/settlements.md): un
`CropField` con `decor`. Van en `CropField.DECOR_GROUP` y no en `GROUP`, así que ni el jugador ni el
labrador los aran, siembran o cosechan; no se guardan y crecen con la estación, no con el agua. `Farmland`
pinta su tierra junto con la de los campos del jugador, los 16 más cercanos entre todos.

Las matas de cualquier campo se ponen de una vez por malla (`_plant_buffers`: el búfer de la MultiMesh,
12 floats por mata) en vez de mata a mata. Las de un campo de adorno se calculan en un hilo.

## FarmingRules

`data/farming/farming_rules.tres` (`FarmingRules`):

| Campo | Por defecto | Qué hace |
|---|---|---|
| `growth_speed` | 1,0 | Multiplica lo rápido que crece todo |
| `water_days` | 1,25 | Lo que dura húmeda una celda regada (días) |
| `rain_days_per_hour` | 0,2 | Lo que moja la lluvia más fuerte por hora de juego |
| `rain_cap_days` | 1,5 | Hasta cuánta humedad deja la lluvia |
| `frost_spoils` | no | Una helada (`Crops.frozen`: 0,1 por encima de su frío máximo) echa a perder lo que no está maduro |
| `drought_kills` | no | `drought_days` (3) días seguidos sin agua secan lo sembrado |
| `livestock_speed` | 1,0 | Lo rápido que pasa todo en el ganado (docs/livestock.md) |
| `starve_kills` | no | `starve_days` (4) días seguidos sin comer o sin beber matan al animal |

Para probar, la consola: `farm speed <0.1-100>` cambia `growth_speed` y `livestock_speed` solo en la
sesión (no toca el `.tres`); `farm` sin nada dice cuánto está.

## El Labrador

Es un oficio de colono (`SettlerFarm`, `SettlerWork.Job.FARM`) en la categoría **Campo** del trono:

- **Sembrar cebada**
- **Sembrar habas**
- **Sembrar nabos**
- **Sembrar lino**

Cada orden pide su zona, un rectángulo de 32 × 32 m como mucho (lo que da de sí un campo,
`CropField.SPAN`). Su campo son las celdas que caen dentro, empezando por el centro, con los surcos a
lo largo de la zona; un labrador solo tarda en arar uno grande, y se le puede poner otro. El cultivo va en el turno de la orden, como el día y la noche de la
guardia.

Cada vez que acaba algo, mira qué toca, por este orden:

1. **Cosechar** lo maduro de su zona, sea del cultivo que sea. Con 16 cosas en el morral, o sin nada
   más que hacer, lo lleva:
   - lo que se come, al barril de comida, si no hay cocinero;
   - lo demás, al cofre que acepte **Labrador** («Para colonos» en el cofre).

   De su propia semilla se queda 12.
2. **Regar** lo sembrado que está seco, con los odres de su morral, que llena en el bebedero de la
   base que tenga agua. Sin odre o sin agua, solo la lluvia.
3. **Sembrar** lo arado vacío, con semilla de su morral o de los cofres.
4. **Arar** lo que falta, con la azada del morral, a golpes como los del jugador.
   - Sin azada, se para: *necesita una azada*.
   - Sin semilla y sin nada más que hacer, se para: *no tiene semilla*.

Dos labradores no trabajan la misma celda.

Lejos del jugador no ara, porque no hay suelo cargado. Cada 40 s, sin moverse, cosecha lo maduro y lo
guarda, siembra lo vacío y riega lo seco con el agua de los bebederos, hasta 6 celdas.

## Cocina

| Plato | `id` | Cómo |
|---|---|---|
| Torta de cebada | `barley_flatbread` | Cebada asada en la hoguera (45 s) |
| Habas tostadas | `roasted_beans` | Habas asadas en la hoguera |
| Nabo asado | `roasted_turnip` | Nabo asado en la hoguera |
| Gachas de cebada | `barley_porridge` | 2 de cebada y 2 de agua, en la hoguera |
| Guiso | `stew` | 1 nabo, 2 de habas, 1 de carne cruda y 2 de agua, en la hoguera |

Las habas y el nabo crudos también se comen, pero alimentan poco. El guiso es la mejor comida de la
hoguera: hambre 0,6, sed 0,12, vida 15 y un poco de cordura.

Los iconos y las mallas se hornean con `tools/combat/bake_weapons.gd` (entradas `SURVIVAL`), desde
`SurvivalMeshes`.

## Comprobaciones

`tests/world/test_farming.tscn` prueba, sin mundo:

- los cultivos, sus objetos y las recetas;
- arar, sembrar, regar, crecer y cosechar una celda;
- lo blando por defecto y la sequía con `drought_kills`;
- que el campo se guarde;
- las órdenes del Labrador.

```
godot --headless --path . --audio-driver Dummy res://tests/world/test_farming.tscn
```

Lo que se ve (surcos, matas, la hierba que se aparta) y el labrador trabajando, en juego.

## Limitaciones

- Las matas siguen el suelo de cuatro puntos por celda: un hoyo o un bulto más pequeño que media celda
  no lo ven.
- Los surcos solo se ven en los 16 campos más cercanos. Un campo más allá de 400 m es tierra normal.
- La lluvia solo moja los campos cerca del jugador.
- Pendiente: el Pastor (fase 2, ver docs/livestock.md); el estiércol, el heno, el lino hilado y el
  queso (fase 3).
