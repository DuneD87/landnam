# Volcanes activos

Los centros se leen de `climate_settings.regions.volcanic` del planeta. Cada entrada contiene latitud y longitud en grados, radio de la región y altura del borde en metros. En la Tierra se puede probar la caldera de 5° S, 89° E. Conviene acercarse en vuelo libre para observarla sin recibir daño.

## Relieve y lava

`PlanetRelief._raise_cone` abre cuatro salidas antes de hornear la hidrología, las sendas y los poblados. El marco tangente tiene los ejes X hacia el este, Y hacia arriba y Z hacia el sur. La posición sobre la esfera nominal permite situar el mismo cauce a distintas alturas.

`scripts/planet/volcano/lava_field.gd` define las curvas y la rasante. Cada fila de la textura de 513 muestras guarda una dirección, un semiancho y el calor de un brazo. La lava se anima en el material del terreno y sigue su LOD. El cauce se prolonga bajo la punta enfriada. Los detalles del terreno pueden introducir pequeños desniveles sobre la rasante. La colada sigue un trazado fijo, también al editar vóxeles.

El lago usa una malla independiente a un 79 % de la altura del borde. La superficie sigue la curvatura del planeta y se hunde en los aliviaderos. Las ondulaciones son visuales.

Si se modifica la talla del relieve hay que cambiar la versión de `cones` en `Planet.relief_fingerprint`. Al cambiar el perfil lateral hay que mantener sincronizados `LavaField.burns` y `shaders/volcano/lava_channels.gdshaderinc`.

## Charcos de las laderas

`lava_puddles.gd` distribuye charcos permanentes alrededor de cada caldera. La semilla depende del centro y del radio de la región. Al cargar el mismo terreno, los contornos y posiciones se repiten con independencia de las erupciones.

Se mide el terreno generado bajo el centro y alrededor del perímetro. Si el primer tamaño no cabe en el rellano se prueba uno menor. El centro de cada charco queda horizontal respecto a la gravedad local. La orilla baja hasta la roca siguiendo la pendiente que se mide en cada vértice del contorno. El terreno más alto puede asomar dentro del contorno. Cada volcán reúne hasta 240 charcos en una malla y busca el contacto del jugador por celdas de 24 m. La superficie es visual y el jugador pisa los vóxeles que hay debajo. Los charcos no se recalculan si se excava el terreno en partida.

## Erupciones y contacto

`scripts/planet/volcano/volcano.gd` controla las ráfagas en el sistema local de la caldera. Cuando el jugador o la cámara están a menos de 3,6 km se simulan hasta 24 rocas y 24 partículas por roca. Dos MultiMesh reúnen la geometría. Las rocas usan la gravedad del planeta, consultan el relieve generado y comprueban obstáculos físicos en los últimos 100 m alrededor del jugador.

| Contacto del jugador | Daño inicial |
| --- | --- |
| Lago, charco o núcleo caliente de una colada | 16 al tocarla y cada 0,5 s |
| Impacto directo de una roca | 45 una sola vez |
| Estela, chispas, ceniza o brasas | 0 |

El contacto con el lago usa la altura media de la lava. En los charcos se comprueba la altura de los pies y el contorno que se usa para la malla. En una colada se comprueba que los pies estén sobre el suelo, cerca de la superficie generada y dentro de la parte caliente. El impacto se comprueba entre dos posiciones de la roca contra la cápsula del jugador. La salud se descuenta mediante `HealthComponent.take_damage`, que respeta la invencibilidad.

## Ceniza e impactos

Las huellas se crean únicamente donde cae una roca en suelo firme. Se orientan con la normal de la colisión o, a distancia, con el gradiente del relieve generado. El lago y el núcleo de las coladas conservan su propio material.

`scripts/planet/volcano/impact.gd` proyecta hollín y ceniza en direcciones radiales. `slag.gd` apoya sobre la superficie un bloque fracturado y esquirlas de basalto en un único MultiMesh por impacto. La velocidad de llegada determina en qué dirección se dispersan los fragmentos. El brillo sale de la base de las piezas y se apaga al enfriarse. La ceniza del suelo no emite luz.

La nube inicial se dispersa, las chispas se apagan en 15 segundos y la marca desaparece a los 20 segundos. Se reutilizan hasta 16 huellas por volcán. Son efectos visuales locales, sin colisión ni cambios persistentes en los vóxeles. Al alejarse, se ocultan junto con los proyectiles.

## Pruebas

```sh
godot --headless --path . res://tests/volcano/test_volcano.tscn
godot --headless --path . -s res://tests/climate/test_climate_graph.gd
```
