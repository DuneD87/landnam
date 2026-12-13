# Caballos

El caballo es ganado (docs/livestock.md) que además se monta. La yegua y el semental se compran al
granjero de los poblados, se crían como las vacas y, con una silla, se montan. El potro solo crece.

## Comprarlos y criarlos

| Animal | `id` | Valor | Cuántos y con qué probabilidad al día |
|---|---|---|---|
| Yegua | `mare` | 110 | 1, 20 % |
| Semental | `stallion` | 120 | 1, 12 % |
| Potro | `foal` | 50 | 1, 20 % |

Lo demás es como el resto del ganado (`FarmAnimal`, docs/livestock.md):

- Siguen al jugador o esperan, y pastan.
- Beben del bebedero y comen del pesebre.
- Al sacrificarlos queda la fauna del caballo (`scenes/animals/Horse.tscn`).

| | Come | Sitio | Preñez (días contenta) | Descanso | Crece en |
|---|---|---|---|---|---|
| Yegua | como la vaca (apetito 2) | 16 m² | 6 | 5 | |
| Semental | como la vaca | 16 m² | | | |
| Potro | apetito 1 | 8 m² | | | 5 días (yegua o semental) |

El modelo es el caballo de la fauna para los tres:

- El semental va a escala 1,04 y más oscuro; el potro, a 0,62 y más claro (`SettlementAnimal.SPECIES`).
- Las superficies de la silla del modelo (`M_Saddle1`: silla y zalea; `M_Saddle2`: correas, cinchas,
  estribos y brida) van ocultas, y se enseñan al ensillarlo (`FarmAnimal.SADDLE_SURFACES`, materiales
  `models/animals/horse/horse_saddle*.tres`).

**Los aires del caballo.** El modelo trae el paso (`G0_Walk`, 1,19 m/s a ritmo 1) y el galope
(`G3_Gallop`, 6,38 m/s). Al montarlo se añade el trote (`saddle/trot`, 4 m/s).

- `HorseTrot` genera el trote una vez a partir del paso. Acorta los apoyos, empareja cada mano con
  la pata trasera opuesta, ajusta la grupa y añade dos suspensiones breves por zancada.
- La animación sigue la velocidad del caballo. Al acelerar pasa al trote por encima de 2,8 m/s y al
  galope por encima de 5,6 m/s. Al frenar cambia 0,3 m/s más abajo para evitar cambios continuos
  cerca del límite. Sin jinete se conservan los dos clips originales.
- El paso y el galope llevan el avance en el hueso `root`. `SettlementAnimal._still_root` lo deja
  quieto en una copia de la librería para que el caballo no retroceda al terminar cada ciclo.
  El trote parte de esa copia.

**La cuesta.** El caballo inclina el cuerpo con ella (`tilt`): mira el suelo un 40 % de su largo por
delante y por detrás, hasta 26°.

## La silla

La **silla de montar** (`saddle`) se fabrica en el banco de piedra con 3 de madera, 3 pieles y 2 tendones.
También la vende a veces el tendero (30 %).

**Los iconos** de la yegua, el semental, el potro y la silla se hornean con `bake_weapons.gd`. La silla
sale de las superficies de silla del modelo del caballo, en la pose de estar:

```
godot --path . --script res://tools/combat/bake_weapons.gd -- --only=mare,stallion,foal,saddle
```

Abre ventana. Luego, `--headless --import`.

| Con | Qué hace |
|---|---|
| Clic con la silla en la barra, mirando a una yegua o un semental | Se la pone (`LivestockActions._saddle`) |
| **Mayús+E** sobre un caballo ensillado | Se la quita: vuelve al inventario, si cabe |

- Al potro y al resto del ganado no se les pone silla.
- Si se sacrifica un caballo ensillado, su silla va al inventario (o al suelo).
- La silla se guarda con el caballo (`"saddled"`).

## Montar

`PlayerRiding` (`scripts/player/player_riding.gd`).

**Subir.** **E** sobre un caballo ensillado lo monta (`LivestockActions.use`), siempre por su izquierda
(`riding/mount`, 1,2 s):

1. Va hasta su costado, a 0,4 m (`MOUNT_SIDE`), a 2 m/s.
2. Se arrima 0,2 m y mete el pie izquierdo en el estribo, con las manos en la cruz y en la silla.
3. Se pone de pie en el estribo, echado sobre la silla, con la pierna derecha estirada hacia atrás por
   encima de la grupa.
4. Pasa la pierna derecha al otro lado.
5. Se sienta.

El clip solo mueve los huesos. Las caderas las lleva `PlayerRiding._mount_transform`, por los puntos de
`MOUNT_HIPS` (respecto al asiento).

No se puede montar:

- en el agua;
- trepando, en pleno golpe, en vuelo libre o con el lecho o el trono abiertos.

**Las animaciones del jinete.** `RiderPose` mide el esqueleto del jugador la primera vez que monta
y prepara los clips en su `AnimationPlayer`.

| Clip | Movimiento |
|---|---|
| `riding/ride` | Respira en reposo a partir de `village/throne_idle`, con las manos en las riendas y las piernas alrededor del lomo. |
| `riding/walk` | Compensa el balanceo del paso y acompaña el cabeceo del caballo con las manos. |
| `riding/trot` | Se levanta unos 6 cm sobre una diagonal y vuelve a sentarse sobre la otra. |
| `riding/gallop` | Se inclina hacia delante, mantiene la mirada al frente y amortigua el movimiento de la silla. |

Cada ciclo en movimiento cubre una zancada. En cada paso de física, `PlayerRiding` toma el aire
y la fase de la animación del caballo para que coincidan incluso al acelerar o frenar. La flexión
de rodillas y codos se calcula al crear los clips. El árbol de animación y el ajuste de los pies
al suelo se desactivan hasta bajar.

**En la silla.**

- En reposo, las caderas del jugador van 9 cm sobre el asiento (`FarmAnimal.seat_point`).
- El asiento es un punto fijo en el hueso `spine_02` del caballo, sacado de la malla de la silla: el hondo
  entre el borrén y el arzón, a 1,63 m del suelo. Por eso el jinete sigue la silla en los tres aires.
- El cuerpo del jugador no choca ni anda.
- El caballo lleva una cápsula más a la altura del jinete (1,45–2,75 m), para no meterlo por un dintel o
  bajo una rama.

**Llevarlo.** Con WASD respecto a la cámara, como a pie, pero el caballo solo avanza hacia donde mira y
gira poco a poco (`FarmAnimal.ride_step`):

| Aire | Cómo | Velocidad | Giro |
|---|---|---|---|
| Al paso | tecla de andar (Bloq Mayús) | 1,7 m/s | 2,2 rad/s |
| Al trote | por defecto | 4,2 m/s | 1,8 rad/s |
| Al galope | tecla de esprintar (Mayús) | 9 m/s | 1,25 rad/s |

- Acelera 3,5 m/s² y frena 6 m/s².
- Si se le lleva a más de 100° de adonde mira yendo despacio, gira sobre sí mismo. Entre 45° y 100° frena
  hasta la mitad mientras gira.
- No se tira por donde el suelo cae más de 2,5 m.
- Salta solo un escalón bajo, como el resto del ganado.
- En el agua nada al paso, con el jinete encima.
- Con un menú abierto se para.

**El aguante** (`FarmAnimal.stamina`):

- Galopando se gasta entero en 45 s.
- Se recupera en 25 s parado o al paso, y en el doble de tiempo al trote.
- Agotado no galopa hasta recuperar un 35 %.
- Sin comida o sin agua (`is_content`) tampoco galopa.

**El panel** (`RidingHUD`), bajo el minimapa como el de navegar, enseña:

- el caballo, el aire y la velocidad;
- el aliento, en rojo si está agotado;
- por qué no galopa;
- las teclas.

**Bajar.** **E** baja al jugador por la izquierda del caballo: `riding/mount` al revés, 1,3 veces más
deprisa. Si ahí no cabe, salta en 0,35 s por la derecha, detrás o delante; si no cabe en ningún lado, lo
dice. El caballo se queda esperando ahí.

Se baja de golpe:

- al morir;
- al cargar partida;
- al pasar a vuelo libre;
- si el caballo desaparece (lo matan).

**Guardar.** Montado, la partida guarda al jugador de pie junto al caballo: al cargar no está montado.

Montado no se golpea, ni se usa nada de la barra, ni se pesca, ni se trepa. Los menús, el mapa y el
inventario sí se abren.

## El silbido

**Z** (`horse_call`, se cambia en Opciones → Interfaz):

- Si un caballo tuyo te sigue a menos de 30 m, se queda donde está.
- Si no, el más cercano que espere a menos de 250 m viene y te sigue. El ensillado cuenta como si estuviera
  a la mitad de distancia.
- Viene corriendo. Solo aparece de golpe a tu lado si está a más de 120 m, donde no hay colisión del
  terreno.

## Prueba sin ventana

`godot --headless --path . res://tests/player/test_riding.tscn` comprueba con la yegua y el semental
la subida y la bajada, las diagonales del trote, la postura del jinete, la estabilidad de los pies
respecto a la silla y la sincronización de los dos esqueletos al cambiar de aire.

## Limitaciones

- Subir es siempre por la izquierda. Si el jugador está al otro lado, pasa a través del caballo para
  llegar al costado.
- Las botas se colocan a la altura de los estribos de la yegua en reposo. Pueden separarse un poco
  al balancearse las correas o al montar el semental, que es algo más grande.
- No se combate a caballo, y las fieras no tiran al jinete.
- Los compañeros no montan.
- No hay caballos salvajes que domar: se compran, como el resto del ganado.
- Una capa larga puede meterse en el lomo: la pose no la aparta.
