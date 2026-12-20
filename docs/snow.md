# Nieve

La nevada sale del `snow_rate` del evento de tiempo (`snow`, y el nuevo `blizzard`) en tierra fría, la
gobierna `WeatherController` y la dibuja `WeatherFX` (scripts/weather/weather_fx.gd), como la lluvia
(ver [rain.md](rain.md)). Todo lo que cae o se posa se oculta bajo techo con la rejilla de
`WeatherOcclusionField`. El bioma nevado (cota de nieve, terreno, fauna) está en
[snow_biome.md](snow_biome.md).

## Copos

`WeatherParticles` con `WeatherParticlePreset.snow()`: 40 000 partículas (escaladas por la opción gráfica
de partículas del clima) en una caja de 24 × 16 × 24 m, vida 2,5 s, sin gravedad, cayendo a 0,7–1,7 m/s
con turbulencia y con el 85 % del viento (`wind_influence`, hasta 16 m/s). Caja pequeña y vida corta: con
viento la caja se corre a barlovento y, cuanto más vive un copo, más se reparten a lo largo del viento y
menos se ven cerca.

- **Forma** (`streak_mode` 2 en `weather_particle.gdshader`): un grumo blando, redondo e irregular (dos
  ondas de lóbulos por hash), dibujado sin textura. Tamaños: polvo (45 %, ×0,55), copo (×1) y grumo gordo
  (12 %, ×1,5) sobre una escala de 2,2–3,6 cm. Las estrellas de 15 cm del primer intento parecían confeti.
- **Hasta el suelo**: el preset lleva `occ_margin` −0,3 (la lluvia, 4 m). Al aire libre el "techo" de la
  rejilla de oclusión es el propio suelo, y con 4 m los copos morían a 4-6 m del suelo: cerca de la
  cámara no se veía nevar.
- **Luz**: `flake_gain` 1,4 sobre `sun_light`, porque con el cielo cubierto los copos salían grises.
- **Viento**: el quad se orienta con la caída en pantalla y se estira con el arrastre (`wind_stretch`,
  tope `max_stretch` 2,2).
- **Cerca de la cámara** (`blur_range` 0,5–2,6 m): el copo crece y pierde opacidad (desenfocado).
  Unos pocos destellan al sol (`sparkle`).

## Cortina lejana

`WeatherRainCurtain.setup(center, true)` monta tres cilindros (18, 34 y 62 m) con
`snow_curtain.gdshader`. Solo es un velo blando (`haze` 0,07 / 0,11 / 0,17) que se espesa en rachas y
se cierra con viento fuerte (`storm_wind` 6–16 m/s, `storm_gain`). Las rachas son un ruido 3D en
coordenadas del planeta. El arrastre del aire (viento y caída) lo integra la CPU en `drift_offset`, que
se envuelve cada 4096 m.

- **Nada de TIME × viento en el shader.** La primera versión movía la textura con TIME por el viento
  lateral, que cambia alrededor del cilindro. Con unos minutos de juego, columnas vecinas quedaban
  separadas cientos de teselas y la cortina se veía como rayas verticales y manchas de viento.
- No lee la rejilla de oclusión por píxel: recortaba la cortina por las celdas de las copas de los
  árboles. A cubierto, `set_sheltered` la apaga entera.
- La cortina de lluvia tenía una costura vertical y lleva el mismo arreglo de vueltas enteras.

## Ventisca

Evento `blizzard` (data/weather/weather_events.json): nubes cerradas, sol al 45 %, viento ×2,8, nieve al
máximo y niebla espesa hasta 260 m. Sale en los perfiles fríos (`planet_earth.json`: 8 % en los biomas
nevados, 15 % en cumbres, más con frío y ×1,8 en invierno, ×0,2 en verano).

## Nieve levantada

`WeatherDriftParticles` (scripts/weather/weather_drift_particles.gd): con viento entre
`drift_wind_start` 7 y `drift_wind_full` 18 m/s sobre suelo nevado, jirones que corren pegados al suelo
(hasta 1 m, casi todos más bajos) en 12 m alrededor del jugador. Nacen corridos a barlovento y van con
el viento (`wind_follow` 0,75). `drift_particle.gdshader` los posa en el suelo de la rejilla de
oclusión (`rain_field_ground`) y los estira a lo largo de `wind_dir`, la dirección del viento, con un
leve culebreo propio (`wobble`) y hebras que corren por dentro (`strand_flow`). No se orientan con la
velocidad de la partícula ni llevan turbulencia: la turbulencia de `ParticleProcessMaterial` se aplica
cada fotograma, en medio segundo cambiaba la velocidad por la del ruido y cada jirón apuntaba a un lado
(rayas sueltas y cruces vistas desde arriba). Jirones anchos y tenues (1,6–4,2 × 0,28–0,75 m, alfa
0,2, 1300 como máximo) para que se lean como un velo que corre y no como arañazos. No salen a cubierto
ni bajo el agua.
La intensidad la calcula `WeatherController._update_snow` (`get_drift`).

## Nieve reciente

`WeatherController` lleva `_fresh_snow` (0–1, se guarda en la partida como `fresh_snow`) y lo publica en
el global `climate_fresh_snow`, que baja la cota de nieve hasta 9° (`CLIMATE_FRESH_SHIFT`):

- **Cuaja** con la nevada en `snow_settle_time` (240 s a nevada plena).
- **Se derrite** en `snow_melt_time` (1500 s) a ritmo base, más deprisa con sol (`_daylight`) y cielo
  despejado, cuanto más templado esté respecto al inicio de la nieve, y ×4 si llueve.
- Antes solo cambiaba en las transiciones de evento; ahora se integra cada fotograma y solo se publica
  si cambia más de 0,002.

## Nieve en edificios

`SnowSurfaces` (scripts/weather/snow_surfaces.gd) pone `shaders/building/snow_overlay.gdshader` como
`material_overlay` en las mallas del grupo `snow_surface` (las de `GridBase`, una vez por segundo y solo
si no llevan ya overlay) mientras hay nieve a menos de 4° de frío del jugador (`_snow_near`). El overlay
blanquea las caras que miran arriba según la cobertura de nieve del clima y `rain_exposure` (margen
0,4 m): no nieva bajo los tejados. Lo quita al irse la nieve, solo donde lo puso. Mientras está activo
la rejilla de oclusión sigue viva aunque no nieve.

## Nieve en las personas y vaho

`CharacterSnow` (scripts/weather/character_snow.gd), creado por `WeatherFX.set_weather`, recorre
jugador, colonos, aldeanos, compañeros y animales de compañía a menos de 45 m cada 0,25 s:

- **Cantidad**: sube con la nevada si está a la intemperie (`exposure_at` > 0,5, la réplica en CPU de
  `rain_exposure`) y lejos del fuego (cuaja en 150 s); baja en 900 s a la intemperie, 200 s a cubierto,
  25 s junto al fuego (dividido por el calor) y 120 s en tierra templada.
- **Dibujo**: el parámetro de instancia `body_snow` (xyz = arriba, w = cantidad,
  `shaders/lib/body_snow.gdshaderinc`) en todas sus mallas. Las opacas llevan el overlay
  `body_snow_overlay.gdshader` (hombros, cabeza, lo que mira arriba). Pelo y pelaje no pueden llevar
  overlay (son transparentes): sus shaders leen `body_snow` directamente (`hair_snowed`, `fur_snowed`).
- **Vaho**: con frío (de 1 a 9° por debajo del inicio de la nieve), una bocanada de 7 partículas en la
  boca (`MOUTH_OFFSET` desde `mixamorig_Head`) cada 3,6 s, 1,5 s corriendo. Usa el shader de partículas
  del clima en modo punto y la luz del sol de `WeatherFX`.
- Coste en DebugStats: `clima:nieve_personajes`.

## Sonido

- **Ventisca**: lecho `wind_blizzard` (Freesound 875997, CC0, ver docs/ambient_audio_credits.md; lo baja
  `tools/audio/build_ambient_beds.py`). `WeatherAmbience` lo sube con el viento entre
  `blizzard_wind_start` 0,45 y `blizzard_wind_full` 0,9, por la nevada o la nieve levantada, y le quita
  la mitad al viento fuerte (`blizzard_takes_wind`).
- **Silencio de la nieve**: `AudioManager.snow_hush` (de la nevada y del suelo nevado, ×0,3 a cubierto)
  baja el corte de atenuación por distancia de los sonidos 3D de 5000 a 1400 Hz: lo lejano suena
  apagado.

## Consola y pruebas

- `weather snow`, `weather blizzard`: fuerza el evento.
- `snow`: reciente, suelo, levantada, viento y nieve encima del jugador. `snow fresh <0-1>` fija la nieve
  reciente (baja la cota). `snow body <0-1>` fija la nieve sobre las personas.
- `audio`: incluye ventisca y silencio.

Lo visual se prueba en el juego. Pendiente: huellas y rastros en la nieve.
