# Resolución de la atmósfera

**Opciones → Gráficos → Calidad de la atmósfera** controla la resolución de la dispersión del aire
(Rayleigh/Mie y perspectiva aérea) y de los rayos de luz. **Las nubes, sus sombras, la niebla y la
aurora mantienen la resolución interna de la escena**. Las nubes se filtran y pueden aumentar su
resolución por separado (ver [Capa de nubes](#capa-de-nubes)). El ajuste de pasos de las nubes
sigue siendo independiente.

| Calidad | Resolución del aire y rayos | Píxeles respecto a completa |
|---------|----------------------------|----------------------------|
| Alta | Completa | 100 % |
| Media | Mitad en cada eje | Aproximadamente 25 % |
| Baja | Un cuarto en cada eje | Aproximadamente 6,25 % |

Los presets Bajo/Medio/Alto/Ultra usan respectivamente Baja/Media/Media/Alta. El ajuste se aplica
en caliente. El valor predeterminado es Media; Alta usa el cálculo completo y permite comparar
nitidez y rendimiento. Estos porcentajes cuentan píxeles del aire/rayos, no equivalen a ganancias
de FPS: nubes, niebla, composición, bordes y el resto de la escena mantienen su coste.

## Aire reducido, nubes y escena completas

La dispersión del aire se expresa como `color_final = color_escena * transmisión + luz`.
El pase reducido guarda solo estos coeficientes suaves en dos imágenes RGBA16F por vista.
El pase completo aplica las sombras de nube al color de escena, reconstruye la luz y transmisión
del aire con cuatro muestras, filtra la capa de nubes y calcula la aurora y la niebla por píxel.
Después aplica Purkinje y compone el agua. Se mantienen el color, las estrellas, el sol, las texturas y las siluetas
originales. Las imágenes admiten resoluciones impares y se recrean al cambiar tamaño, calidad
o número de vistas.

La profundidad lineal guía el filtrado: no se mezclan muestras de cielo, geometría y rayos que
no cruzan aire; tampoco profundidades que difieran más del 3 %. Si no hay una muestra compatible
(por ejemplo, una rama fina que el render reducido no captó), se calcula ese píxel completo.
Los píxeles bajo el agua mantienen el transporte refractado completo. Purkinje se aplica al color
compuesto, ya que depende de su luminancia y no es un coeficiente lineal del medio.

Los rayos de luz calculan su integral a la misma resolución reducida y reutilizan la imagen de
luz después de consumir el caché del aire. Su máscara de oclusión se calcula con las nubes a
resolución completa. La composición de los rayos conserva la atenuación por la
profundidad completa y la exclusión de los píxeles sumergidos. Sus modos de depuración usan el
pase original completo. Si el sol queda fuera del rango de visibilidad, se omiten los despachos
de rayos salvo en depuración. La composición usa la misma decisión por vista (`P(29).w`) para
escribir la máscara solo cuando se va a leer. Cada pase usa una compute list separada para
sincronizar escritura y lectura de sus imágenes.

Si la cámara está fuera del alcance del oleaje o dentro de un compartimento seco,
`UnderwaterRenderPass.prepare` actualiza las matrices y los parámetros de la vista, conserva
el modo de depuración y omite la preparación de los dos campos de olas. Los samplers de
detalle y cáusticas se enlazan a una textura de reserva mientras el efecto está inactivo.

## Capa de nubes

Las nubes se marchan en un pase propio (`planet_atmosphere_clouds.glsl`) y la composición las
filtra. Con 10 pasos de vista y salto doble en aire limpio, un borde fino de nube caía o no dentro
de un paso según el jitter IGN de cada píxel, y sin filtro ni TAA se veía como un tramado de puntos
a cualquier resolución, más marcado aún con FSR 1.0. El filtro quitaba los puntos, pero dejaba un
rayado fino (IGN solo avanza 0,31 por fila, así que en vertical se promedia mal). Por eso los pasos
de vista de la Tierra (`cloud_quality.cloud_steps` en `planet_earth.json`) suben de 10 a 24; los
presets de calidad los escalan como antes.

La composición aplica un filtro de tienda que cubre la huella del píxel más 1,5 texels
(`cloud_filter_margin`), 1-2-1 a la misma resolución. Las muestras se ponderan por la guía de
profundidad de su píxel (la misma que usa el caché del aire): cielo, relieve y aire vacío no se
mezclan, ni profundidades que difieran más del 3 %, así que la nube no se cuela por las siluetas.
El filtro es exacto para la composición porque la luz de detrás es la misma en todas las muestras:
`media(luz*T + C) = luz*media(T) + media(C)`. Cada texel guarda el color de la nube con su
perspectiva aérea y la transmitancia (RGBA16F), y la transmitancia en crudo para la máscara de los
rayos más la guía (RG16F). Los píxeles bajo el agua siguen marchando sus nubes en el pase
completo, porque su rayo se refracta.

Con el margen predeterminado de 1,5 y la capa a escala 1, cuatro lecturas bilineales por textura
a medio texel reproducen el filtro 3×3 en cielo abierto. La guía de las nubes vale −1 para el cielo,
entre 0 y 60000 para la geometría y 64000 para texels inválidos. Este último valor queda fuera de
la tolerancia del 3 % incluso a la distancia máxima. Solo el cielo puede dar una media de −1.
Si hay un vecino distinto, si el píxel toca el borde de pantalla o si cambia el filtro o la escala,
se calculan los pesos individuales solo dentro de la huella del filtro.

Cuando la cámara está por debajo de las nubes, `before_clouds` compara la profundidad del
relieve con la distancia vertical a la base de las nubes. Si ni la muestra más lejana que
admitiría el filtro puede llegar a esa base, se omiten tanto el recorrido como el filtrado.
El margen del 4 % más un metro cubre la tolerancia del filtro y el redondeo de la guía R16F.
La capa guarda un texel transparente con su profundidad para que los vecinos puedan filtrarlo.
Se excluyen de este atajo el cielo, el agua refractada y las distancias desde 57 km.
En el lado nocturno se evita también calcular la sombra donde el aporte diurno ya es cero.

Con la escala de render por debajo del 100 %, `cloud_resolution_boost` permite subir la resolución
de la capa. Indica la fracción del camino entre la resolución interna y la de salida (0 a 1), con un
tope del doble por eje. Por defecto vale 0. Con 0,35 al 65 % sobre
3840×2160, la escena va a 2496×1404 y las nubes a 2966×1668 (antes, con 1,5, iban a la de salida:
2,4 veces los píxeles de la escena). Con 0,5, al 75 % sobre 1920×1080, la escena va a 1440×810
y las nubes a 1680×945. Cada texel marcha su propio rayo, con su jitter y su huella para el LOD, pero
con la profundidad del píxel interno que lo contiene (`cloud_owner`).

Medido con `lighting_capture --perf` a la tarde, con `--weather=cloudy` y
`--atmo=cloud_group_strength:0`, al 75 % con FSR 1.0 en una RTX 4080 SUPER (media de dos tandas,
GPU por frame):

| Pasos de vista | `clouds_up` (nubes desde abajo) | `ridges_sun` (horizonte) |
|----------------|---------------------------------|--------------------------|
| 10 | 2,60 ms | 4,26 ms |
| 24 | 2,70 ms | 4,62 ms |
| 40 | 3,26 ms | 4,61 ms |

En `clouds_up`, la desviación del laplaciano de toda la imagen, que mide el grano, es 29,5 con 10
pasos sin filtro, 8,2 con filtro, 7,2 con 24 pasos y filtro, y 7,2 con 40. A simple vista, 24
pasos ya no muestran el rayado que quedaba con 10.

### Relieve y coste de las nubes

El canal B de la misma lectura de detalle aporta ruido Worley a los contornos. La luz difusa
disminuye con la densidad local y con la fracción de nube que queda por encima. La vista y la
sombra comparten una inclinación fija en la dirección del viento. Antes, tras una hora con
`cloud_wind_speed = 0.025`, la cima y la base llegaban a separarse 40,5 unidades de ruido.
Ahora avanzan juntas y la diferencia se mantiene en 0,45 unidades.

Las celdas que ni con la variación máxima de cobertura llegan al umbral de 0,02 se saltan
la lectura de ruido regional. La iluminación y la sombra leen solo la banda de forma. El
recorrido de vista reutiliza el espesor óptico hacia la luz durante un 10 % del grosor de
la capa como máximo, limitado además al 15 % de la longitud de onda base del detalle. Si la
transmitancia cae al 30 % o menos, lo reutiliza hasta salir de la nube. El aire limpio descarta
la muestra para evitar que un cúmulo herede la sombra del anterior.

En una prueba aislada de la atmósfera con Godot 4.6 y una RTX 4080 SUPER a 1920×1080, se
alternaron tres tandas de 80 fotogramas por versión con cámara y viento fijos. La tabla da
la mediana de las tres medianas del tiempo de GPU de la vista. Se usaron 24 pasos de vista,
4 de luz, aire a media resolución, sin terreno, niebla ni rayos de luz. Se desactivó la
agrupación en las vistas nubladas. Los tiempos no representan los FPS de una partida.

| Vista | Antes | Después |
|-------|------:|--------:|
| Nublado, cámara a 55°, sol a 24° | 1,368 ms | 1,177 ms |
| Misma vista tras una hora de viento simulado | 1,759 ms | 1,282 ms |
| Tormenta, cámara a 50°, sol a 24° | 0,899 ms | 0,794 ms |
| Nublado, cámara a 22°, sol a 7° | 1,537 ms | 1,546 ms |

Para revisar las siluetas en la escena completa, la herramienta de capturas reaplica los
ajustes de nubes después del controlador de clima. Así se puede forzar un cielo con nubes
incluso si la ubicación de la cámara cae en un claro del mapa.

```sh
godot --path . res://tests/lighting/lighting_capture.tscn -- --tag=nubes \
  --views=clouds_up,ridges_sun --times=afternoon,golden --weather=cloudy \
  --atmo=cloud_group_strength:0,cloud_wind_speed:0.0,cloud_coverage:0.78
```

## Niebla a ras de suelo

`march_fog` recorre como mucho `fog_view_distance` (25 m en la Tierra). El ruido del banco y sus
jirones tienen ondas de kilómetros y la luz del sol apenas cambia en ese tramo, así que, si el
tramo es corto frente a la octava más fina del ruido (2 % de ella, tope 100 m), la masa del banco
(agrupación + dos FBM) y la iluminación se calculan una vez por rayo, en su punto medio. Por paso
solo quedan el gradiente de altura y la oclusión de cueva (PCF 3×3). Un tramo largo, sin
distancia de visibilidad, lo sigue evaluando todo por paso.

Medido con `lighting_capture --perf` en `shore` a mediodía, 1920×1080 al 65 % con FSR 1.0 y
MSAA 2x, RTX 4080 SUPER, con marcas de GPU en el callback:

| Clima | Pase completo | Capa de nubes | GPU del frame |
|-------|---------------|---------------|---------------|
| Niebla, antes | 3,5 ms | 0,42 ms | 10,95 ms |
| Niebla, después | 1,9 ms | 0,26 ms | 8,93 ms |
| Tormenta, antes | 1,7–2,9 ms | 0,26–0,66 ms | 10,52 ms |
| Tormenta, después | 1,7–2,2 ms | 0,25–0,35 ms | 9,65 ms |

## Historia temporal

No se usa historia temporal: al mover la cámara no quedan muestras de frames anteriores.
Para valorar el cambio conviene comparar Media con Alta mirando cielo y horizonte, bosque,
tormenta/niebla, puesta de sol y agua. La ganancia será menor cuando dominen el coste de las nubes,
los bordes o los píxeles sumergidos.

## Código

- `scripts/atmosphere/planet_atmosphere.gd`: asignación de imágenes, resolución y despachos.
- `shaders/atmosphere/planet_atmosphere_pass.glslinc`: integral del aire compartida, reconstrucción
  bilateral, capa de nubes y volúmenes de nube/niebla/aurora del pase completo.
- `shaders/atmosphere/god_rays_pass.glslinc`: integral y composición de los rayos.
- Los `.glsl` de entrada seleccionan el pase mediante defines y declaran los includes de agua
  directamente para que el importador de Godot no tenga que resolver includes anidados.

El UBO tiene **46 vec4**. `P(42).x` es el divisor de resolución (1/2/4) y `P(42).y` vale 1 cuando
el pase completo lee la capa de nubes; los demás parámetros conservan sus índices. La compilación
desde texto del editor resuelve los includes recursivamente.
Al modificar un `.glslinc` también se deben reimportar las entradas `.glsl` antes de exportar:
el importador no sigue cambios de las dependencias. Si un pipeline reducido falla, se usa completo.
Si falla la asignación del caché del aire, se intenta el pase completo con imágenes auxiliares de 1×1;
si falla la capa de nubes, se deja con imágenes de 1×1 que no se leen y las nubes se marchan, sin
filtro, en el pase completo.

Los cuatro pases de `planet_atmosphere` y el generador de ruido se compilaron a SPIR-V con
Godot 4.6. Al comparar solo los dos filtros sobre el mismo contenido con obstáculos finos,
la diferencia máxima en ocho capturas fue de 1 sobre 255 por canal. Las pruebas incluyeron
resolución impar, escala reducida, varios márgenes de filtro y luz de luna.
