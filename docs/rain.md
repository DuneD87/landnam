# Lluvia

La lluvia la gobierna `WeatherController` (el `rain_rate` del evento, con la cobertura local de nubes y la
altitud) y la dibuja `WeatherFX` (scripts/weather/weather_fx.gd). Hay cinco capas, y todas se ocultan bajo
techo con la rejilla de `WeatherOcclusionField` (un rayo por celda de ~1,5 m en 100 m alrededor del
jugador: R = primer techo desde arriba, G = lo primero que toca la lluvia, suelo o tejado, B,A = su
normal). Los rayos solo ven la capa del mundo: las criaturas no hacen de techo ni de suelo.

## Gotas

`WeatherParticles` con el preset `WeatherParticlePreset.rain()`: 18 000 partículas en una caja de
40 × 20 × 40 m sobre el jugador (escaladas por la opción gráfica de partículas del clima).

- **Rayas** (`streak`): el proceso alinea el eje Y de cada partícula con su velocidad
  (`particle_flag_align_y`) y `weather_particle.gdshader` estira el quad a lo largo de ella, girando solo
  sobre ese eje para mirar a la cámara. Mirando arriba o abajo se ven bien; mirando de frente a la caída la
  raya se queda en su punta. La raya se dibuja en el shader: cabeza más viva y cola que se afina.
- **Ancho mínimo** (`min_pixel_width`, 1,2 px): una raya de 6 mm mide menos de un píxel a pocos metros y
  parpadeaba; se ensancha hasta el mínimo y devuelve lo que sobra en transparencia.
- **Gotas gordas**: un 18 % (`big_fraction`), más anchas, largas y opacas (hash por ranura).
- **Viento**: `WeatherController._push_rain_wind` pasa el viento físico (`WindField.velocity`, el de las
  velas, con rachas) a `WeatherFX.set_wind`. La lluvia toma la mitad (`wind_influence`), hasta 12 m/s
  (`wind_max`), como velocidad lateral de salida, y el volumen se corre a barlovento la mitad de lo que
  deriva una gota en su vida. El `ParticleProcessMaterial` solo se rehace si el arrastre cambia más de
  0,3 m/s. La nieve toma el 85 % (ver snow.md).
- **Luz**: el sol y la luna van por `sun_light` como emisión, con brillo de más a contraluz
  (`backlight`). El rayo entra por `lightning_flash` (`WeatherFX.set_flash`) y el fuego que lleva el
  jugador por el global `torch_light` (`torch_gain`, `torch_reach`). Es `unshaded`: con sombreado de
  luces los copos de nieve salían con el centro inválido.
- La raya acota su UV: en el borde del quad la UV interpolada pasa de 1, `pow()` de un negativo da NaN
  y el glow lo convertía en una bola blanca con un punto negro (la lluvia parecía nieve).
- Las gotas que pasan a menos de ~2 m de la cámara se desvanecen (`near_fade`).

## Salpicaduras

`WeatherSplashParticles`: 750 partículas (también escaladas por la opción gráfica) que nacen en un disco
de 10 m sobre el jugador. Los puntos de emisión están precalculados y apretados hacia el centro
(`center_bias`), así que cerca de la cámara se ven más. Cada partícula se posa en el suelo del campo
(`rain_field.gdshaderinc`) y se dibuja en dos pasadas:

1. **Anillo** (`splash_particle.gdshader`): aro plano en la normal del terreno que crece y se apaga.
2. **Corona** (`splash_crown.gdshader`): quad vertical que gira sobre la normal hacia la cámara. Durante
   la primera mitad de la vida (`crown_life`) se abre un borde elíptico que sube y suelta seis gotitas en
   parábola. La edad sale de `INSTANCE_CUSTOM.y / INSTANCE_CUSTOM.w`. Pasada la corona, el quad se
   colapsa y no rasteriza.

Bajo un tejado no hay suelo donde posarse: el de la rejilla es el propio tejado, y ahí salpican. Entre
celdas, `rain_field_ground` compara la altura que da el plano de cada una de las cuatro vecinas. Si
discrepan más de `edge_tolerance` (0,3 m) hay un escalón (el canto de un tejado, un muro) y no se dibuja
nada: interpolar inventaba una rampa del tejado a la calle, y las salpicaduras se veían en las paredes
por dentro de las casas. A cambio, queda una franja de hasta ~1,5 m sin salpicaduras junto a los muros.

Sobre el agua no hay salpicaduras: `WeatherOcclusionField._is_under_water` deja el suelo sin dato
(G = 0) bajo el mar (salvo donde `Planet.is_sea_blocked`) y bajo los ríos (`RiverField.surface_at`).
Allí las ondas las pinta el shader del agua.

## Lluvia lejana

`WeatherRainCurtain`: dos cilindros abiertos de 90 m de alto alrededor de la cámara, a 28 y 65 m, con
una tesela de rayas generada por código (`rain_curtain.gdshader`). La textura baja a la velocidad de las
gotas y se inclina con el viento: la coordenada `x + (w/caída)·h` es constante a lo largo de la
trayectoria de una gota. Se oculta tras lo opaco (fundido de 4 m contra la profundidad) y bajo techo
(`rain_exposure`). Dentro de una cueva sin ningún claro en la rejilla se apaga entera. La intensidad
se suaviza (`FADE_RATE`).

## Globales de shader

`RainGlobals` (scripts/weather/rain_globals.gd) registra y escribe los globales que lee
`shaders/lib/rain.gdshaderinc`:

| Global | Qué es |
| --- | --- |
| `rain_intensity` | La lluvia que cae ahora (0..1). |
| `rain_wetness` | Lo mojado que está el suelo (0..1). |
| `rain_occlusion`, `rain_occ_*` | La rejilla de techos y su marco; `rain_occ_center.w = 0` sin rejilla (tras un rebase del origen flotante). |

La humedad la integra `WeatherFX._process` con el tiempo del mundo: tiende a la raíz de la intensidad.
Sube en `wet_time` (50 s) con lluvia fuerte, más despacio con lluvia floja, y se seca en `dry_time`
(300 s). Al cargar en plena lluvia arranca ya mojada. Mientras quede humedad, la rejilla sigue barriendo
aunque no llueva: el terreno la necesita para no mojar bajo techo.

`rain_exposure(pos, margen)` da 0 bajo un techo de la rejilla (cueva, voladizo, tejado) y 1 al aire libre
o fuera de ella. Hacia el filo de la rejilla se funde con el aire libre.

## Superficies mojadas

- **Terreno** (`planet_biomes.gdshader`): al aire libre, fuera de la nieve y lejos de bajo tierra
  (`v_underground_depth`), el suelo se oscurece según lo áspero que es (`wet_dark_rough` /
  `wet_dark_smooth`) y se alisa. Con la humedad por encima de 0,25 salen **charcos** en los rellanos
  (pendiente con coseno entre `puddle_slope_start` y `puddle_slope_full`), en manchas de ruido de ~5 m
  que crecen hasta cubrir `puddle_coverage`, más en sendas y calles (`puddle_trail_bonus`), hasta
  `puddle_distance` (180 m). Un charco es oscuro, casi espejo (rugosidad 0,03), tiene por normal la
  vertical del planeta y lleva los aros de las gotas. `v_wet` multiplica el brillo del sol en `light()`
  (`wet_specular_boost`).
- **Agua** (`water_shader.gdshader`, mar y ríos): los aros de las gotas en el plano del `GroundFrame`
  (`rain_ripple_strength`). Donde el píxel ya no los resuelve, solo la aspereza que dejan
  (`rain_far_variance`). Nada bajo techo ni sobre la banquisa.
- **Rocas** (`planet_rock.gdshader`): se oscurecen y alisan las caras que miran arriba.

Las ondas (`rain_ripples`) son dos capas de celdas de 42 y 29 cm. Cada celda recibe como mucho una gota
por ciclo, en un sitio nuevo cada vez, con probabilidad igual a la intensidad. Se apagan cuando el píxel
cubre más de 1-5 cm.

## Pruebas

La nieve tiene su propia página: [snow.md](snow.md).

`tests/weather/test_weather.tscn` cubre el controlador. Lo visual se prueba en el juego (consola:
`weather storm`).
