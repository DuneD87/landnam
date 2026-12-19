@tool
extends CompositorEffect
class_name PlanetAtmosphere

const DEFAULT_SHADER_PATH := "res://shaders/atmosphere/planet_atmosphere.glsl"
const CACHE_SHADER_PATH := "res://shaders/atmosphere/planet_atmosphere_cache.glsl"
const CLOUD_SHADER_PATH := "res://shaders/atmosphere/planet_atmosphere_clouds.glsl"
const SHADOW_SHADER_PATH := "res://shaders/atmosphere/planet_atmosphere_shadow.glsl"
const NOISE_GEN_SHADER_PATH := "res://shaders/atmosphere/cloud_noise_gen.glsl"
## Segundo pase (god rays screen-space). Comparte el UBO de params de este efecto.
const GOD_RAYS_SHADER_PATH := "res://shaders/atmosphere/god_rays.glsl"
const GOD_RAYS_CACHE_SHADER_PATH := "res://shaders/atmosphere/god_rays_cache.glsl"
const GOD_RAYS_COMPOSITE_SHADER_PATH := "res://shaders/atmosphere/god_rays_composite.glsl"
const LOCAL_SIZE := 8
const PARAM_VEC4_COUNT := 46
## Lado de la textura 3D de ruido de nubes (RGBA8 → size³ × 4 bytes; 128 ≈ 8.4 MB de VRAM).
const NOISE_TEX_SIZE := 128
## local_size del generador de ruido (4×4×4, ver cloud_noise_gen.glsl).
const NOISE_GEN_LOCAL_SIZE := 4
## Mapa lat-long de agrupación planetaria de nubes (RG8 → 64 KB; R = cobertura, G = densidad).
## Envuelve el planeta una sola vez: sin repetición de patrón desde el espacio. 2:1 = proporción
## equirectangular.
const GROUP_TEX_W := 256
const GROUP_TEX_H := 128

@export var shader_file_path: String = DEFAULT_SHADER_PATH
## Solo se reducen el aire (Rayleigh/Mie) y los rayos; nubes/niebla/sombra/aurora
## mantienen resolución completa. Nunca se reduce el color de la escena.
## Los bordes sin profundidad compatible y los píxeles bajo el agua usan el pase completo.
@export_enum("Completa:1", "Mitad:2", "Un cuarto:4") var resolution_divisor: int = 2
## Las nubes se marchan en su propia capa, que la composición filtra para quitar el tramado del
## jitter. Con la escala de render por debajo del 100 % la capa va a más resolución que la escena:
## esta fracción del camino que va de la resolución interna a la de salida (0 = la de la escena,
## 1 = la nativa). El coste de las nubes crece con su área: a 0,35 costaba unos 0,16 ms de GPU
## a 1440p con escala 0,75, y se dejó en la resolución de la escena.
@export_range(0.0, 1.0, 0.05) var cloud_resolution_boost: float = 0.0
## Margen del filtro de la capa de nubes, en texels, más allá de la huella del píxel: 1,5 = 1-2-1 a
## la misma resolución. Quita el tramado del jitter del march; 0 = sin filtro (solo la huella).
@export_range(0.0, 3.0, 0.1) var cloud_filter_margin: float = 1.5

@export_group("Planet")
@export var planet_center: Vector3 = Vector3.ZERO
@export var planet_radius: float = 1000.0
@export var atmosphere_radius: float = 1080.0

@export_group("Lighting")
@export var sun_direction: Vector3 = Vector3(1.0, 0.25, 0.1).normalized()

@export_group("Look")
@export var wavelengths: Vector3 = Vector3(700.0, 530.0, 440.0)
@export_range(0.1, 30.0, 0.01) var density_falloff: float = 4.0
@export_range(0.01, 30.0, 0.00015) var scattering_strength: float = 0.55
@export_range(0.0, 100.0, 0.01) var sun_intensity: float = 20.0

@export_group("Sky Model")
## Aerosoles (Mie): el halo alrededor del sol y la bruma clara del horizonte. Relativo a
## scattering_strength.
@export_range(0.0, 1.0, 0.005) var mie_strength: float = 0.04
## Anisotropía de Mie: cuánto se concentra el halo alrededor del sol (y de la luna).
@export_range(0.0, 0.99, 0.01) var mie_g: float = 0.85
## Cuánto más pegados al suelo están los aerosoles que el aire (multiplica density_falloff).
@export_range(1.0, 10.0, 0.1) var mie_height_ratio: float = 3.0
## Capa de ozono: absorbe el naranja de la luz rasante y mantiene azul el cénit al atardecer y en
## el crepúsculo. 0 = cénit gris-amarillento tras la puesta.
@export_range(0.0, 10.0, 0.05) var ozone_strength: float = 2.5
## Escala del espesor óptico en el camino al sol. Con el aire real del planeta (1) la luz rasante
## apenas se filtra; a escala terrestre sale blanca cálida alta, dorada, naranja y roja al tocar el
## horizonte. La misma curva da el color de la luz del sol en SkyLighting.
@export_range(1.0, 20.0, 0.1) var sun_path_scale: float = 4.5
## Escala del espesor óptico de los rayos de cielo (no los del terreno): satura el horizonte, que
## pasa a blanco a mediodía y a naranja al ponerse el sol.
@export_range(1.0, 30.0, 0.1) var sky_view_scale: float = 9.0
## El cielo se calcula como el de un planeta tantas veces mayor (a ras de suelo; se funde con la
## geometría real al salir de la atmósfera). En el real, a 10 km hacia el sol ya es media tarde.
@export_range(1.0, 64.0, 0.5) var sky_curvature: float = 16.0
## Dispersión múltiple: luz de cielo que rellena la bóveda y da el azul del crepúsculo.
@export_range(0.0, 0.5, 0.005) var multiple_scattering: float = 0.06
## Velo del aire visto desde fuera, respecto al de la superficie (se funde al alejarse). A 1 el
## planeta se ve cian lavado: sun_intensity está afinado para el cielo desde el suelo.
@export_range(0.0, 1.0, 0.01) var space_scatter_scale: float = 0.35

@export_group("Clouds")
@export var clouds_enabled: bool = true
@export_range(0.0, 5000.0, 1.0) var cloud_min_height: float = 400.0
@export_range(0.0, 5000.0, 1.0) var cloud_max_height: float = 600.0
@export_range(0.0, 5.0, 0.1) var cloud_density: float = 0.5
@export_range(0.0, 1.0, 0.01) var cloud_coverage: float = 0.55
@export_range(0.01, 1.0, 0.01) var cloud_absorption: float = 0.15
@export_range(0.0, 0.99, 0.01) var cloud_g: float = 0.9
## Frecuencia del DETALLE de la nube (bordes, coliflor). Sube = borde más fino y picado.
@export_range(1.0, 600.0, 0.1) var cloud_noise_scale: float = 5
## Tamaño de la masa de nube, como fracción de cloud_noise_scale: 0.1 = nubes ~10× más grandes
## que el detalle que las erosiona, 1.0 = masa y detalle a la misma escala (todas del tamaño del
## noise scale, que era el comportamiento anterior). Es el parámetro para tener nubes GRANDES sin
## perder granularidad: baja esto en vez de bajar cloud_noise_scale.
@export_range(0.05, 0.95, 0.01) var cloud_shape_ratio: float = 0.2
## Cuánto varía el TAMAÑO de nube entre regiones del planeta: 0 = todas del mismo tamaño,
## 1 = de borregos sueltos a masas enormes según la zona. Reparte amplitud entre la banda de
## forma y la de detalle, así que no altera la cobertura ni cuesta un tap más.
@export_range(0.0, 1.0, 0.01) var cloud_size_variation: float = 0.6
@export var cloud_wind_direction: Vector3 = Vector3(1.0, 0.0, 0.0)
@export_range(0.0, 1.0, 0.005) var cloud_wind_speed: float = 0.05
## Cuánto oscurecen las nubes el terreno bajo ellas (0 = sin sombra, 1 = máxima).
@export_range(0.0, 1.0, 0.01) var cloud_shadow_strength: float = 0.85
## Albedo de las nubes: 1 = blanco pleno, valores bajos = gris de tormenta. Lo fija el WeatherController.
@export_range(0.0, 1.0, 0.01) var cloud_albedo: float = 1.0
@export_range(0.01, 0.5, 0.01) var cloud_edge_softness: float = 0.08

## Desviación típica del campo de ruido de nubes. Calibra el mapeo cobertura → umbral: con el
## valor correcto, cloud_coverage 0.95 cubre ~95% del cielo. Si la tormenta no cierra, SUBE esto;
## si el cielo despejado sale demasiado nublado, bájalo. El error casi no se nota en coberturas
## medias y es máximo en los extremos, así que calíbralo mirando una tormenta, no un cielo raso.
@export_range(0.1, 0.8, 0.005) var cloud_field_sigma: float = 0.455
## Agrupación planetaria: 0 = cobertura uniforme en todo el planeta (comportamiento clásico),
## 1 = las nubes solo existen dentro de las celdas del mapa de agrupación (cielo despejado entre ellas).
@export_range(0.0, 10.0, 0.01) var cloud_group_strength: float = 0.0
## Nº aproximado de celdas de agrupación alrededor del planeta. Cambiarlo regenera el mapa.
@export_range(1.0, 120.0, 0.1) var cloud_group_scale: float = 3.0:
	set(v):
		cloud_group_scale = v
		_group_dirty = true
## Contraste del borde de las celdas: 0 = transición larga y gradual entre celda y claro (cielos
## que se van cerrando poco a poco), 1 = frontera casi binaria. Cambiarlo regenera el mapa.
@export_range(0.0, 1.0, 0.01) var cloud_group_contrast: float = 0.6:
	set(v):
		cloud_group_contrast = v
		_group_dirty = true
## Cuánto mandan los frentes de gran escala sobre las celdas: 0 = celdas sueltas todas iguales,
## 1 = regiones enteras del planeta cuajadas de celdas frente a regiones casi vacías. Cambiarlo
## regenera el mapa.
@export_range(0.0, 1.0, 0.01) var cloud_group_front_strength: float = 0.5:
	set(v):
		cloud_group_front_strength = v
		_group_dirty = true
## Variación de DENSIDAD entre cúmulos: 0 = todos igual de gruesos, 1 = van de casi transparentes
## al doble de densos. Es un ruido independiente de la cobertura, así que una zona muy nublada no
## es automáticamente una zona de nubes densas. Se escala por cloud_group_strength.
@export_range(0.0, 1.0, 0.01) var cloud_group_density_variation: float = 0.45
## Celda del evento: el cúmulo que el WeatherController abre sobre el jugador cuando llega un
## temporal, sumado al mapa de agrupación (gana el mayor de los dos). Sin ella la lluvia dependía
## de que el sitio del jugador cayese dentro de una celda fija del mapa, y en los claros no llovía
## nunca. Radio en metros sobre la superficie.
@export_range(500.0, 30000.0, 100.0) var cloud_cell_radius: float = 6000.0
## Fracción del radio que es borde degradado; de ahí hacia dentro la celda está plena.
@export_range(0.05, 1.0, 0.01) var cloud_cell_edge: float = 0.5

@export_group("Atmosphere")
## Multiplicador del in-scatter de Rayleigh (velo azul de perspectiva aérea). 1 = dispersión plena;
## valores bajos apagan el azul hacia un horizonte plomizo. El WeatherController lo fija por evento.
@export_range(0.0, 1.0, 0.01) var atmosphere_scatter: float = 1.0
## Destello de rayo (0..1) que el WeatherController empuja durante un relámpago: ilumina la base de
## las nubes como emisión breve (el compute no ve la luz auxiliar de escena). 0 = sin destello.
@export_range(0.0, 1.0, 0.01) var lightning_flash: float = 0.0

@export_group("Night")
## Efecto Purkinje: en penumbra la visión humana (bastones) pierde saturación y vira a azul.
## Fuerza del viraje cuando el observador está en plena noche. 0 = desactivado.
@export_range(0.0, 1.0, 0.01) var purkinje_strength: float = 0.65
## Tinte escotópico hacia el que deriva la escena nocturna (azul lunar).
@export var purkinje_tint: Color = Color(0.45, 0.6, 1.0)

@export_group("Fog")
## Niebla a ras de suelo: capa volumétrica baja, independiente de las nubes. Su densidad
## la modula un ruido de gran escala advectado por el viento → el banco "llega de lejos".
@export var fog_enabled: bool = true
## Densidad global de la niebla. 0 = sin niebla. El WeatherController la sube/baja en las
## transiciones, así la niebla se desvanece en su sitio (no baja del cielo).
@export_range(0.0, 5.0, 0.05) var fog_density: float = 0.0
## Cobertura del banco: cuánta área cubre el frente (0 = parches sueltos, 1 = manto denso).
@export_range(0.0, 1.0, 0.01) var fog_coverage: float = 0.6
## Cuánto confina la niebla a la celda de agrupación de nubes: 0 = manto global (niebla de valle),
## 1 = solo cuaja bajo las nubes (bruma de tormenta). Se multiplica por cloud_group_strength.
@export_range(0.0, 1.0, 0.01) var fog_group_strength: float = 0.0
## Altura del suelo de la niebla sobre la superficie (m). Suele ser 0 = a ras.
@export_range(-50.0, 500.0, 1.0) var fog_floor_height: float = 0.0
## Altura del techo de la niebla sobre la superficie (m). Espesor = techo - suelo.
@export_range(10.0, 800.0, 1.0) var fog_top_height: float = 130.0
## Tinte de la niebla (se ilumina con el sol; más cálido en el terminador).
@export var fog_color: Color = Color(0.82, 0.84, 0.88)
## Brillo de la niebla en el lado nocturno (resplandor del cielo). 0 = se apaga del todo con el
## sol bajo el horizonte. Es luminancia ABSOLUTA, independiente de sun_intensity, así que subirla
## poco a poco es seguro: de día la niebla anda por ~2.6, valores sobre ~0.15 ya se leen lechosos.
@export_range(0.0, 0.3, 0.005) var fog_night_ambient: float = 0.03
## Velocidad con la que el banco de niebla viaja con el viento. Lo sobrescribe el WeatherController.
@export_range(0.0, 1.0, 0.005) var fog_wind_speed: float = 0.04
## Escala del ruido de gran escala del banco (bajo = masas grandes que se ven venir).
@export_range(0.2, 8.0, 0.1) var fog_noise_scale: float = 2.0
## Pasos de la marcha de la niebla. Más = transiciones más suaves en distancia, más coste.
@export_range(1, 64, 1) var fog_steps: int = 12
## Distancia de visibilidad de la niebla (m); mantenla bajo el radio de la rejilla de oclusión. 0 = sin límite.
@export_range(0.0, 400.0, 1.0) var fog_view_distance: float = 25.0
## Suavizado (m) del borde de oclusión de niebla en la boca de las cuevas (promedio 3x3).
@export_range(0.5, 30.0, 0.5) var fog_occlusion_softness: float = 15.0

@export_group("Cloud Quality")
## Pasos de la marcha de vista: más = menos banding y detalle más fino, más coste.
@export_range(1, 64, 1) var cloud_steps: int = 10
## Pasos de la marcha de luz (auto-sombra interna de la nube).
@export_range(1, 32, 1) var cloud_light_steps: int = 4
## Pasos de la marcha de la sombra proyectada sobre el suelo. Se paga en cada píxel de suelo a
## resolución completa: con 8 costaba unos 0,3 ms de GPU más que con 4.
@export_range(1, 32, 1) var cloud_shadow_steps: int = 4
## Mapa de sombra de las nubes: una marcha hacia el sol por texel alrededor de la cámara, una vez
## por frame, en vez de una por píxel. Lado del mapa en texels (0 = sin mapa: todo por píxel).
@export_range(0, 2048, 64) var cloud_shadow_map_size: int = 512
## Semiancho del mapa en metros. Fuera de él (terreno lejano, desde el espacio) la sombra se sigue
## marchando por píxel con cloud_shadow_steps. 4 km con 512 = texels de ~16 m.
@export_range(500.0, 20000.0, 100.0) var cloud_shadow_map_extent: float = 4000.0
## Pasos por texel del mapa. Se pagan 512² veces y no por píxel, así que pueden ser muchos.
@export_range(1, 64, 1) var cloud_shadow_map_steps: int = 16
## Bajo cielo cubierto (tormenta): cuánto se oscurece el suelo bajo la nube más gruesa y se aclara
## bajo la más fina, respecto a la media de la zona. Son las bandas que se ven pasar con el viento.
## 0 = manto uniforme. Solo dentro del mapa de sombra.
@export_range(0.0, 2.0, 0.01) var cloud_overcast_banding: float = 1.0
## k de la luz difusa que atraviesa la nube, ≈ 1/(1 + k·τ). Más alto = más contraste entre zonas de
## distinto grosor (satura en τ/τ_medio cuando k·τ ≫ 1).
@export_range(0.0, 1.0, 0.001) var cloud_overcast_diffusion: float = 0.02

@export_group("God Rays")
## Shafts de luz screen-space (Mitchell): por cada píxel se marcha hacia el sol en pantalla
## acumulando cuánto del trayecto es cielo abierto. Segundo pase de compute, después de las nubes.
@export var god_rays_enabled: bool = true
## Fracción de sun_intensity que alcanza un píxel con el camino al sol totalmente despejado.
## Los rayos escalan con el sol, así que subir sun_intensity no obliga a re-tunear esto.
@export_range(0.0, 0.5, 0.001) var god_rays_exposure: float = 0.05
## Tinte de los shafts. Cálido por defecto (la luz que rasa la atmósfera se enrojece).
@export var god_rays_tint: Color = Color(1.0, 0.92, 0.78)
## Ángulo (grados) entre el eje de cámara y el sol al que los shafts se apagan del todo. El techo
## son 89°: a 90° el sol cruza el plano de cámara y deja de tener proyección en pantalla.
@export_range(10.0, 89.0, 1.0) var god_rays_max_angle: float = 85.0
## Forma de ese fundido. 1 = casi igual de fuertes de lado que de frente, 3 = concentrado
## alrededor del sol. Es el mando para "se ven poco salvo mirando al sol".
@export_range(0.2, 5.0, 0.05) var god_rays_angle_falloff: float = 1.2
## Longitud del trayecto marchado, como fracción de la distancia al sol en pantalla: 1 = hasta el
## sol (rayos largos), 0.5 = medio camino. Bajar acorta los rayos y junta las muestras.
@export_range(0.1, 1.0, 0.01) var god_rays_density: float = 0.85
## Tope absoluto de esa longitud, en fracción de pantalla: mantiene las muestras juntas cuando el
## sol se va lejos del encuadre. Subirlo alarga los rayos, y hay que compensar con más samples.
@export_range(0.1, 2.0, 0.05) var god_rays_max_length: float = 0.6
## Atenuación por paso. Más bajo = rayos que se apagan rápido cerca del sol; cerca de 1 = shafts
## largos que cruzan la pantalla. No afecta al brillo de pico (la acumulación va normalizada).
@export_range(0.5, 1.0, 0.005) var god_rays_decay: float = 0.96
## Muestras por píxel. Cada una es un tap a la máscara: es el único coste real del efecto.
## Por debajo de ~32 aparecen bandas radiales en las siluetas grandes.
@export_range(4, 128, 1) var god_rays_samples: int = 48
## Ancho del desparramo de las muestras a lo ancho del rayo, en fracción de pantalla. Difumina el
## borde de los shafts y crece con la distancia recorrida (penumbra). 0 = bordes de sierra.
@export_range(0.0, 0.05, 0.001) var god_rays_blur: float = 0.006
## Cuánto varía el brillo de un haz a otro. 0 = abanico plano y muerto.
@export_range(0.0, 1.0, 0.01) var god_rays_shimmer: float = 0.35
## Tamaño del patrón de haces EN METROS: el ruido está anclado al mundo y hace paralaje al
## desplazarte. Bajo = muchos haces finos.
@export_range(2.0, 400.0, 1.0) var god_rays_shimmer_size: float = 60.0
## Velocidad a la que deriva ese patrón. Muy bajo a propósito: por encima de ~0.3 se lee como
## interferencia en vez de como aire en movimiento.
@export_range(0.0, 1.0, 0.005) var god_rays_shimmer_speed: float = 0.05
## Ondulación de los haces, en radianes. Los curva como aire caliente; sobre ~0.06 empiezan a
## despegarse de su oclusor.
@export_range(0.0, 0.15, 0.001) var god_rays_wobble: float = 0.02
## Distancia (m) en la que el aire acumula el grueso de la dispersión: a esta distancia un píxel
## recibe el 63% del shaft y a un cuarto de ella, el 22%. Es lo que hace que los rayos se lean
## como haces en el espacio y no como una calca. También ancla la profundidad del shimmer.
@export_range(5.0, 2000.0, 5.0) var god_rays_scatter_distance: float = 150.0
## Distancia (m) a la que un oclusor pasa a bloquear del todo. Lo muy cercano se descuenta porque
## solo ensombrece el aire que tiene detrás, no la columna entera: es el mando contra los abanicos
## de sombra que salen de la borda o del marco de una escotilla.
@export_range(1.0, 300.0, 1.0) var god_rays_occluder_distance: float = 20.0
## Fracción de pantalla en la que se apagan las muestras que caen fuera del encuadre (leen el píxel
## del borde y lo convertirían en una raya dura). Bajarlo mata la raya y acorta los rayos.
@export_range(0.01, 1.0, 0.01) var god_rays_edge_fade: float = 0.15
## 0 = normal, 1 = máscara de oclusión cruda (incluye nubes) + cruz en la posición proyectada del
## sol (verde = activo, rojo = gateado), 2 = solo los rayos sobre negro, 3 = solo la atenuación
## por distancia (negro = primer plano, blanco = cielo).
@export_enum("Off:0", "Occlusion mask:1", "Rays only:2", "Depth falloff:3") var god_rays_debug: int = 0

@export_group("Aurora")
## Auroras polares: la del cielo del observador (space_sky.gdshader) y la vista desde fuera de sus
## cortinas (este compute). Las gobierna SkyLighting con estos valores.
@export var aurora_enabled: bool = true
## Multiplicador de la actividad (que sube y baja sola en ciclos de decenas de minutos).
@export_range(0.0, 4.0, 0.01) var aurora_strength: float = 1.0
## Altura del pie de las cortinas, como fracción del grosor de la atmósfera. El techo queda
## SkyLighting.AURORA_TOP_RATIO veces más arriba: por encima de 0.67 se saldría del aire.
@export_range(0.05, 0.67, 0.01) var aurora_base_height: float = 0.6
## Latitud del centro del óvalo (grados). Desde el suelo se ve de ~16° antes a ~20° después.
@export_range(30.0, 85.0, 0.5) var aurora_latitude: float = 68.0
## Brillo de la aurora vista desde fuera (una columna vertical; rasante al limbo sale más).
@export_range(0.0, 10.0, 0.05) var aurora_space_gain: float = 2.2
## Color del pie de las cortinas (verde del oxígeno) y de su parte alta (violeta).
@export var aurora_low_color: Color = Color(0.10, 1.0, 0.45)
@export var aurora_high_color: Color = Color(0.75, 0.25, 0.85)

## Escalas por evento climático que empuja el WeatherController. Sin exportar a propósito: así el
## inspector sigue siendo la referencia y un guardado del .tres no puede pisar el tuning.
var god_rays_weather_strength: float = 1.0
var god_rays_weather_reach: float = 1.0

## Calidad de las opciones gráficas (SettingsManager): escala de los pasos de nubes y niebla sobre
## los del inspector (0 = sin nubes) y god rays. Sin exportar, por lo mismo que las del clima.
var quality_step_scale: float = 1.0
var quality_god_rays: bool = true

## Luz de luna que empuja SkyLighting cada frame: dirección HACIA la luna, intensidad relativa al
## sol (0 = sin luna: el compute se salta todo su trabajo) y color. Ilumina el cielo nocturno, las
## nubes y la niebla con la misma integral que el sol. Sin exportar: es estado, no tuning.
var moon_direction: Vector3 = Vector3.UP
var moon_intensity: float = 0.0
var moon_color: Color = Color(0.62, 0.73, 1.0)
## Color de la luz del sol en el observador (normalizado), para los god rays: al atardecer los haces
## son naranjas. Lo empuja SkyLighting; blanco si nadie lo hace.
var sun_tint: Color = Color(1.0, 1.0, 1.0)
## Aurora vista desde fuera de sus cortinas, que empuja SkyLighting: eje del polo del planeta,
## intensidad (0 = el compute no la recorre) y alturas del pie y del techo sobre la superficie.
var aurora_pole: Vector3 = Vector3.UP
var aurora_intensity: float = 0.0
var aurora_heights: Vector2 = Vector2(1800.0, 2700.0)
## Centro de la celda del evento (dirección unitaria desde el centro del planeta) y su presencia
## 0..1. Las empuja el WeatherController con set_cloud_cell.
var cloud_cell_direction: Vector3 = Vector3.ZERO
var cloud_cell_amount: float = 0.0

## Propiedades que no se configuran desde el JSON del planeta: las pisa el WeatherController en cada
## evento (se ajustan en weather_events.json) o el PlanetAtmosphereController cada frame.
const WEATHER_DRIVEN_PROPERTIES: Array[StringName] = [
	&"clouds_enabled", &"cloud_coverage", &"cloud_density", &"cloud_absorption",
	&"cloud_shadow_strength", &"cloud_albedo", &"atmosphere_scatter", &"cloud_min_height",
	&"cloud_max_height", &"cloud_wind_speed", &"fog_density", &"fog_coverage",
	&"fog_group_strength", &"fog_wind_speed", &"fog_floor_height", &"fog_top_height",
	&"lightning_flash", &"cloud_cell_direction", &"cloud_cell_amount",
]
const CONTROLLER_DRIVEN_PROPERTIES: Array[StringName] = [
	&"planet_center", &"planet_radius", &"atmosphere_radius", &"sun_direction",
]

## Espesor óptico vertical de la capa de ozono por ozone_strength (R, G, B a 700/530/440 nm: la
## banda de Chappuis absorbe verde y naranja y casi nada de azul). Ya en escala del camino al sol.
const OZONE_COLUMN := Vector3(0.0045, 0.016, 0.0007)
## Base y techo de la capa de ozono, en fracción del grosor de la atmósfera.
const OZONE_LAYER := Vector2(0.43, 0.93)

var underwater_pass := UnderwaterRenderPass.new()

var rd: RenderingDevice
var shader: RID
var pipeline: RID
var depth_sampler: RID
var params_buffers: Array[RID] = []

var noise_tex: RID
var noise_sampler: RID
var _noise_gen_shader: RID
var _noise_gen_pipeline: RID

var _god_rays_shader: RID
var _god_rays_pipeline: RID
var _god_rays_cache_shader: RID
var _god_rays_cache_pipeline: RID
var _god_rays_composite_shader: RID
var _god_rays_composite_pipeline: RID
var _cache_shader: RID
var _cache_pipeline: RID
var _scatter_textures: Array[RID] = []
var _transmittance_textures: Array[RID] = []
var _cache_size := Vector2i.ZERO
var _cloud_shader: RID
var _cloud_pipeline: RID
## Capa de nubes por vista: RGBA16F (color con perspectiva aérea + transmitancia) y RG16F
## (transmitancia en crudo para la máscara de los rayos + guía de profundidad del filtro).
var _cloud_textures: Array[RID] = []
var _cloud_mask_textures: Array[RID] = []
var _cloud_size := Vector2i.ZERO
var _shadow_shader: RID
var _shadow_pipeline: RID
## Mapa de sombra de las nubes (RG16F: transmitancia hacia el sol y espesor óptico de la columna). 1×1 sin mapa: el pase completo
## lo declara siempre.
var _shadow_map: RID
var _shadow_map_size := 0
## Fracción de la luz del suelo que es sol directo; la que tapa la sombra de una nube. La empuja
## SkyLighting (set_direct_sun_fraction); 1 = la sombra oscurece el color entero, como antes.
var _direct_sun_fraction := 1.0
## Cuánto cubre el cielo al observador (0..1, el _shade del clima); activa las bandas del manto.
var _overcast := 0.0
## Lo que queda de cielo abierto en la cámara (1 al aire libre, 0 en lo hondo de una cueva): lo pone
## SkyLighting (set_sky_open). Apaga la perspectiva aérea sobre la roca de la cueva (P(45).x).
var _sky_open := 1.0
## Máscara de oclusión (R8) que escribe el pase de atmósfera y lee el de god rays. Una por vista,
## recreadas al cambiar el tamaño interno del render.
var _mask_textures: Array[RID] = []
var _mask_size := Vector2i.ZERO
var _mask_sampler: RID

var group_tex: RID
var group_sampler: RID
## Copia CPU del mapa de agrupación: la consulta el weather system (get_cloud_group_envelope)
## sin readback de GPU. Es EXACTAMENTE lo que muestrea el shader (misma Image que se sube).
var _group_image: Image = null
var _group_dirty := false
var _wind_last_usec: int = Time.get_ticks_usec()
var _cloud_wind_offset: float = 0.0
var _fog_wind_offset: float = 0.0

var _params_mutex := Mutex.new()

var _occ_enabled: bool = false
var _occ_center: Vector3 = Vector3.ZERO
var _occ_x: Vector3 = Vector3.RIGHT
var _occ_z: Vector3 = Vector3.BACK
var _occ_up: Vector3 = Vector3.UP
var _occ_half_size: float = 50.0
var _occ_span: float = 140.0
var _occ_below: float = 60.0
# Franja extra sin niebla por encima del techo. En 0: el campo sondea de arriba abajo, así que la
# altura que llega ya es la cara superior de la roca. Subirlo abre agujeros de niebla sobre el suelo.
var _occ_margin: float = 0.0
var _occ_texture: Texture2D = null


func _init() -> void:
	effect_callback_type = CompositorEffect.EFFECT_CALLBACK_TYPE_POST_TRANSPARENT

	access_resolved_color = true
	access_resolved_depth = true

	rd = RenderingServer.get_rendering_device()
	RenderingServer.call_on_render_thread(_initialize_compute)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and rd != null:
		# At refcount zero calling another instance method is invalid. Capture only
		# owned resources and release them on the render thread through a static helper.
		var resources: Array[RID] = []
		resources.append_array(params_buffers)
		resources.append_array(_mask_textures)
		resources.append_array(_scatter_textures)
		resources.append_array(_transmittance_textures)
		resources.append_array(_cloud_textures)
		resources.append_array(_cloud_mask_textures)
		resources.append_array([_shadow_map, _shadow_shader])
		resources.append_array([depth_sampler, noise_sampler, noise_tex, group_sampler,
			group_tex, _noise_gen_shader, _god_rays_shader, _god_rays_cache_shader,
			_god_rays_composite_shader, _cache_shader, _cloud_shader, _mask_sampler, shader])
		RenderingServer.call_on_render_thread(
			UnderwaterRenderPass.release_owned_resources.bind(rd, underwater_pass, resources))


func set_planet_data(
	p_center: Vector3,
	p_planet_radius: float,
	p_atmosphere_radius: float,
	p_sun_direction: Vector3
) -> void:
	_params_mutex.lock()

	planet_center = p_center
	planet_radius = max(p_planet_radius, 0.001)
	atmosphere_radius = max(p_atmosphere_radius, planet_radius + 0.001)

	if p_sun_direction.length_squared() > 0.000001:
		sun_direction = p_sun_direction.normalized()

	_params_mutex.unlock()


## La empuja SkyLighting. `intensity` va relativa al sol (luna llena alta ≈ 0.15).
func set_moon_light(direction: Vector3, intensity: float, color: Vector3) -> void:
	_params_mutex.lock()
	if direction.length_squared() > 0.000001:
		moon_direction = direction.normalized()
	moon_intensity = maxf(intensity, 0.0)
	moon_color = Color(color.x, color.y, color.z)
	_params_mutex.unlock()


## La empuja SkyLighting. `heights` = pie y techo de las cortinas sobre la superficie (m).
func set_aurora(pole: Vector3, intensity: float, heights: Vector2) -> void:
	_params_mutex.lock()
	if pole.length_squared() > 0.000001:
		aurora_pole = pole.normalized()
	aurora_intensity = maxf(intensity, 0.0)
	aurora_heights = Vector2(maxf(heights.x, 1.0), maxf(heights.y, heights.x + 1.0))
	_params_mutex.unlock()


## Aplica la sección "atmosphere_settings" del JSON del planeta: cada grupo ("look", "sky_model",
## "clouds", "night", "fog", "cloud_quality", "god_rays", "aurora") es un diccionario de propiedades
## de este efecto por su nombre. Los grupos solo ordenan el JSON; las claves de primer nivel que no
## son diccionarios ("enabled", "atmosphere_height") las lee el PlanetLoader. Vector3 y Color van
## como arrays ([r, g, b] o [r, g, b, a]); un Color también admite "#rrggbb".
func apply_settings(settings: Dictionary) -> void:
	for group in settings:
		var props: Variant = settings[group]
		if not props is Dictionary:
			continue
		for key in props:
			var prop := StringName(key)
			if prop in WEATHER_DRIVEN_PROPERTIES:
				push_warning("PlanetAtmosphere: '%s.%s' lo fija el clima en cada evento (weather_events.json); se ignora." % [group, key])
				continue
			if prop in CONTROLLER_DRIVEN_PROPERTIES:
				push_warning("PlanetAtmosphere: '%s.%s' lo pone el PlanetAtmosphereController; se ignora." % [group, key])
				continue
			var current: Variant = get(prop)
			if current == null:
				push_warning("PlanetAtmosphere: '%s.%s' no es una propiedad de la atmósfera." % [group, key])
				continue
			var value: Variant = _settings_value(props[key], typeof(current))
			if value == null:
				push_warning("PlanetAtmosphere: valor no válido para '%s.%s': %s" % [group, key, props[key]])
				continue
			set(prop, value)


static func _settings_value(raw: Variant, type: int) -> Variant:
	match type:
		TYPE_BOOL:
			return bool(raw) if raw is bool or raw is float or raw is int else null
		TYPE_INT:
			return int(raw) if raw is float or raw is int else null
		TYPE_FLOAT:
			return float(raw) if raw is float or raw is int else null
		TYPE_STRING:
			return str(raw)
		TYPE_VECTOR3:
			if raw is Array and raw.size() == 3:
				return Vector3(raw[0], raw[1], raw[2])
		TYPE_COLOR:
			if raw is String and Color.html_is_valid(raw):
				return Color.html(raw)
			if raw is Array and (raw.size() == 3 or raw.size() == 4):
				return Color(raw[0], raw[1], raw[2], raw[3] if raw.size() == 4 else 1.0)
	return null


## La empuja SkyLighting: color de la luz del sol que ve el observador (el tono de los god rays).
func set_sun_tint(color: Color) -> void:
	_params_mutex.lock()
	sun_tint = color
	_params_mutex.unlock()


## Lo que queda de cielo abierto en la cámara (SkyLighting: 1 - lo que está bajo tierra).
func set_sky_open(value: float) -> void:
	_params_mutex.lock()
	_sky_open = clampf(value, 0.0, 1.0)
	_params_mutex.unlock()


## La empuja SkyLighting: qué parte de la luz que recibe el suelo es sol directo (0..1) y cuánto cubre
## el cielo al observador (0..1).
func set_direct_sun_fraction(fraction: float, overcast: float = 0.0) -> void:
	_params_mutex.lock()
	_direct_sun_fraction = clampf(fraction, 0.0, 1.0)
	_overcast = clampf(overcast, 0.0, 1.0)
	_params_mutex.unlock()


## SettingsManager aplica los pasos de nubes/niebla, los rayos y la resolución del aire.
func set_quality(step_scale: float, god_rays: bool, divisor: int = 2) -> void:
	_params_mutex.lock()
	quality_step_scale = maxf(step_scale, 0.0)
	quality_god_rays = god_rays
	resolution_divisor = divisor if divisor in [1, 2, 4] else 2
	_params_mutex.unlock()


## La empuja el WeatherController por evento: aire con más vapor o polvo dispersa más (shafts más
## marcados) y a menos distancia (shafts que ya se ven en el primer plano, como en la niebla).
func set_god_ray_weather(strength: float, reach: float) -> void:
	_params_mutex.lock()
	god_rays_weather_strength = maxf(strength, 0.0)
	god_rays_weather_reach = maxf(reach, 0.01)
	_params_mutex.unlock()


## La empuja el WeatherController: dónde está la celda del evento y cuánto se ve (0 = no hay).
func set_cloud_cell(direction: Vector3, amount: float) -> void:
	_params_mutex.lock()
	var has_center := direction.length_squared() > 0.000001
	cloud_cell_direction = direction.normalized() if has_center else Vector3.ZERO
	cloud_cell_amount = clampf(amount, 0.0, 1.0) if has_center else 0.0
	_params_mutex.unlock()


## La empuja el WeatherController con el estado del WeatherOcclusionField; enabled=false rellena niebla en todas partes.
func set_fog_occlusion(
	enabled: bool,
	center: Vector3, x_axis: Vector3, z_axis: Vector3, up: Vector3,
	half_size: float, span: float, below: float,
	height_tex: Texture2D, margin: float = 0.0
) -> void:
	_params_mutex.lock()
	_occ_enabled = enabled and height_tex != null
	_occ_center = center
	_occ_x = x_axis
	_occ_z = z_axis
	_occ_up = up
	_occ_half_size = max(half_size, 0.001)
	_occ_span = max(span, 0.001)
	_occ_below = below
	_occ_margin = margin
	_occ_texture = height_tex
	_params_mutex.unlock()


func _compute_source(path: String) -> String:
	var code := FileAccess.get_file_as_string(path)
	var include_pattern := RegEx.new()
	include_pattern.compile('#include "([^"]+)"')
	# Los pases completo y reducido comparten el código de los includes.
	for include_match in include_pattern.search_all(code):
		var include_path := include_match.get_string(1)
		if not include_path.begins_with("res://"):
			include_path = path.get_base_dir().path_join(include_path).simplify_path()
		code = code.replace(include_match.get_string(), _compute_source(include_path))
	return code.replace("#[compute]", "")


func _load_compute_spirv(path: String) -> RDShaderSPIRV:
	print("PlanetAtmosphere: loading shader from: ", path)

	# El importador de RDShaderFile NO rastrea las dependencias #include: editar un
	# .glslinc no marca sucio al .glsl que lo incluye, así que el juego sigue corriendo el
	# SPIR-V viejo sin avisar de nada. Eso hace que un cambio de shader parezca no existir
	# mientras los cambios de GDScript sí se ven, que es imposible de depurar a ciegas.
	# Corriendo desde el editor se compila del texto, que relee los includes del disco.
	# En un export NO se puede: las plantillas de release no llevan glslang, así que allí
	# manda el recurso importado: hay que reimportar las entradas tras editar sus includes.
	var resource: Resource = null
	if not OS.has_feature("editor"):
		resource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	else:
		print("PlanetAtmosphere: editor run, compiling from source to pick up #include edits.")

	if resource != null:
		print("PlanetAtmosphere: loaded resource class: ", resource.get_class())
	else:
		print("PlanetAtmosphere: resource is null")

	if resource is RDShaderFile:
		print("PlanetAtmosphere: using RDShaderFile import.")
		var spirv: RDShaderSPIRV = (resource as RDShaderFile).get_spirv()

		print("PlanetAtmosphere: RDShaderFile compute error: ", spirv.compile_error_compute)
		print("PlanetAtmosphere: RDShaderFile compute bytecode size: ", spirv.bytecode_compute.size())

		return spirv

	print("PlanetAtmosphere: compiling manually from text.")

	var shader_code := _compute_source(path)

	if shader_code.is_empty():
		push_error("PlanetAtmosphere: shader file is empty or could not be read: %s" % path)
		return null

	var shader_source := RDShaderSource.new()
	shader_source.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	shader_source.source_compute = shader_code

	var spirv: RDShaderSPIRV = rd.shader_compile_spirv_from_source(shader_source)

	print("PlanetAtmosphere: manual compile error: ", spirv.compile_error_compute)
	print("PlanetAtmosphere: manual bytecode size: ", spirv.bytecode_compute.size())

	if spirv.compile_error_compute != "":
		push_error("PlanetAtmosphere shader compile error:\n%s" % spirv.compile_error_compute)
		return null

	if spirv.bytecode_compute.is_empty():
		push_error("PlanetAtmosphere: shader compiled but compute bytecode is empty.")
		return null

	return spirv

func _initialize_compute() -> void:
	print("PlanetAtmosphere: _initialize_compute()")

	rd = RenderingServer.get_rendering_device()
	if not rd:
		push_error("PlanetAtmosphere: RenderingDevice no disponible. ¿Renderer Compatibility activo?")
		return

	var shader_spirv := _load_compute_spirv(shader_file_path)
	if shader_spirv == null:
		push_error("PlanetAtmosphere: no shader SPIR-V.")
		return

	if shader_spirv.compile_error_compute != "":
		push_error("PlanetAtmosphere shader compile error:\n%s" % shader_spirv.compile_error_compute)
		return

	if shader_spirv.bytecode_compute.is_empty():
		push_error("PlanetAtmosphere: compute bytecode vacío.")
		return

	shader = rd.shader_create_from_spirv(shader_spirv)
	print("PlanetAtmosphere: shader RID valid: ", shader.is_valid())

	if not shader.is_valid():
		push_error("PlanetAtmosphere: shader RID inválido.")
		return

	pipeline = rd.compute_pipeline_create(shader)
	print("PlanetAtmosphere: pipeline RID valid: ", pipeline.is_valid())

	if not pipeline.is_valid():
		push_error("PlanetAtmosphere: pipeline RID inválido.")
		return

	var sampler_state := RDSamplerState.new()
	sampler_state.min_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	sampler_state.mag_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	sampler_state.mip_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	sampler_state.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	sampler_state.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	sampler_state.repeat_w = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	depth_sampler = rd.sampler_create(sampler_state)

	var noise_state := RDSamplerState.new()
	noise_state.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	noise_state.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	noise_state.mip_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	noise_state.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT
	noise_state.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT
	noise_state.repeat_w = RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT
	noise_sampler = rd.sampler_create(noise_state)

	# Mapa de agrupación: REPEAT en u (la costura de longitud es continua por construcción)
	# pero CLAMP en v (los polos no deben mezclarse entre sí al filtrar).
	var group_state := RDSamplerState.new()
	group_state.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	group_state.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	group_state.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT
	group_state.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	group_sampler = rd.sampler_create(group_state)

	# Máscara de oclusión: LINEAR para que el filtrado bilineal suavice el rayo gratis, y CLAMP
	# para que los taps que se salen de pantalla (sol fuera del encuadre) repitan el borde.
	var mask_state := RDSamplerState.new()
	mask_state.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	mask_state.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	mask_state.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	mask_state.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_mask_sampler = rd.sampler_create(mask_state)

	_generate_cloud_noise()
	_create_group_texture()
	_initialize_god_rays()
	_initialize_atmosphere_cache()
	_initialize_cloud_layer()
	_initialize_cloud_shadow()

	print("PlanetAtmosphere: compute initialized OK.")


## Segundo pase de god rays. Su fallo NO tumba el efecto: el pipeline queda inválido y
## _render_callback se salta el dispatch, así que la atmósfera sigue funcionando sin shafts.
func _initialize_god_rays() -> void:
	var spirv := _load_compute_spirv(GOD_RAYS_SHADER_PATH)
	if spirv == null or spirv.compile_error_compute != "" or spirv.bytecode_compute.is_empty():
		push_error("PlanetAtmosphere: god rays deshabilitados (shader no compiló).")
		return

	_god_rays_shader = rd.shader_create_from_spirv(spirv)
	if not _god_rays_shader.is_valid():
		push_error("PlanetAtmosphere: shader de god rays inválido.")
		return

	_god_rays_pipeline = rd.compute_pipeline_create(_god_rays_shader)
	if not _god_rays_pipeline.is_valid():
		push_error("PlanetAtmosphere: pipeline de god rays inválido.")
		return
	var cache_spirv := _load_compute_spirv(GOD_RAYS_CACHE_SHADER_PATH)
	var composite_spirv := _load_compute_spirv(GOD_RAYS_COMPOSITE_SHADER_PATH)
	for reduced_spirv in [cache_spirv, composite_spirv]:
		if reduced_spirv == null or reduced_spirv.compile_error_compute != "" or reduced_spirv.bytecode_compute.is_empty():
			push_error("PlanetAtmosphere: rayos reducidos no disponibles; se usa el pase completo.")
			return
	_god_rays_cache_shader = rd.shader_create_from_spirv(cache_spirv)
	_god_rays_composite_shader = rd.shader_create_from_spirv(composite_spirv)
	if _god_rays_cache_shader.is_valid() and _god_rays_composite_shader.is_valid():
		_god_rays_cache_pipeline = rd.compute_pipeline_create(_god_rays_cache_shader)
		_god_rays_composite_pipeline = rd.compute_pipeline_create(_god_rays_composite_shader)


func _initialize_atmosphere_cache() -> void:
	var spirv := _load_compute_spirv(CACHE_SHADER_PATH)
	if spirv == null or spirv.compile_error_compute != "" or spirv.bytecode_compute.is_empty():
		push_error("PlanetAtmosphere: caché volumétrico no disponible; se usa resolución completa.")
		return
	_cache_shader = rd.shader_create_from_spirv(spirv)
	if _cache_shader.is_valid():
		_cache_pipeline = rd.compute_pipeline_create(_cache_shader)


func _initialize_cloud_layer() -> void:
	var spirv := _load_compute_spirv(CLOUD_SHADER_PATH)
	if spirv == null or spirv.compile_error_compute != "" or spirv.bytecode_compute.is_empty():
		push_error("PlanetAtmosphere: capa de nubes no disponible; las nubes se marchan sin filtro en el pase completo.")
		return
	_cloud_shader = rd.shader_create_from_spirv(spirv)
	if _cloud_shader.is_valid():
		_cloud_pipeline = rd.compute_pipeline_create(_cloud_shader)


func _initialize_cloud_shadow() -> void:
	var spirv := _load_compute_spirv(SHADOW_SHADER_PATH)
	if spirv == null or spirv.compile_error_compute != "" or spirv.bytecode_compute.is_empty():
		push_error("PlanetAtmosphere: mapa de sombra de nubes no disponible; la sombra se marcha por píxel.")
		return
	_shadow_shader = rd.shader_create_from_spirv(spirv)
	if _shadow_shader.is_valid():
		_shadow_pipeline = rd.compute_pipeline_create(_shadow_shader)


func _ensure_cloud_shadow_map(side: int) -> bool:
	if _shadow_map.is_valid() and _shadow_map_size == side:
		return true
	if _shadow_map.is_valid():
		rd.free_rid(_shadow_map)
	_shadow_map_size = 0
	var format := RDTextureFormat.new()
	format.format = RenderingDevice.DATA_FORMAT_R16G16_SFLOAT
	format.width = side
	format.height = side
	# CAN_COPY_FROM: para poder leerlo de vuelta (texture_get_data) al depurar.
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT \
		| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	_shadow_map = rd.texture_create(format, RDTextureView.new(), [])
	if not _shadow_map.is_valid():
		push_error("PlanetAtmosphere: no se pudo crear el mapa de sombra de nubes.")
		return false
	_shadow_map_size = side
	return true


func _shadow_uniform_set() -> RID:
	var uniform := RDUniform.new()
	uniform.binding = 0
	uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	uniform.add_id(_shadow_map)
	return UniformSetCacheRD.get_cache(_shadow_shader, 2, [uniform])


## Sin capa activa se dejan imágenes de 1×1: el pase completo las declara aunque no las lea.
func _ensure_cloud_layer(size: Vector2i, count: int) -> bool:
	if _cloud_size == size and _cloud_textures.size() == count and _cloud_mask_textures.size() == count:
		return true
	for texture in _cloud_textures + _cloud_mask_textures:
		if texture.is_valid():
			rd.free_rid(texture)
	_cloud_textures.clear()
	_cloud_mask_textures.clear()
	_cloud_size = Vector2i.ZERO
	var color_format := RDTextureFormat.new()
	color_format.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	color_format.width = size.x
	color_format.height = size.y
	color_format.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	var mask_format := RDTextureFormat.new()
	mask_format.format = RenderingDevice.DATA_FORMAT_R16G16_SFLOAT
	mask_format.width = size.x
	mask_format.height = size.y
	mask_format.usage_bits = color_format.usage_bits
	for i in count:
		var color := rd.texture_create(color_format, RDTextureView.new(), [])
		var mask := rd.texture_create(mask_format, RDTextureView.new(), [])
		_cloud_textures.append(color)
		_cloud_mask_textures.append(mask)
		if not color.is_valid() or not mask.is_valid():
			push_error("PlanetAtmosphere: no se pudo crear la capa de nubes.")
			return false
	_cloud_size = size
	return true


func _cloud_uniform_set(view: int) -> RID:
	var uniforms: Array[RDUniform] = []
	var textures: Array[RID] = [_cloud_textures[view], _cloud_mask_textures[view]]
	for binding in textures.size():
		var uniform := RDUniform.new()
		uniform.binding = binding
		uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		uniform.add_id(textures[binding])
		uniforms.append(uniform)
	return UniformSetCacheRD.get_cache(_cloud_shader, 2, uniforms)


## Dos RGBA16F por vista: luz del aire + profundidad guía, transmisión del aire.
## Se reconstruyen al cambiar tamaño/calidad; no conservan historia temporal.
func _ensure_atmosphere_cache(size: Vector2i, count: int) -> bool:
	if _cache_size == size and _scatter_textures.size() == count and _transmittance_textures.size() == count:
		return true
	for texture in _scatter_textures + _transmittance_textures:
		if texture.is_valid():
			rd.free_rid(texture)
	_scatter_textures.clear()
	_transmittance_textures.clear()
	_cache_size = Vector2i.ZERO
	var format := RDTextureFormat.new()
	format.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	format.width = size.x
	format.height = size.y
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	for i in count:
		var scatter := rd.texture_create(format, RDTextureView.new(), [])
		var transmittance := rd.texture_create(format, RDTextureView.new(), [])
		_scatter_textures.append(scatter)
		_transmittance_textures.append(transmittance)
		if not scatter.is_valid() or not transmittance.is_valid():
			push_error("PlanetAtmosphere: no se pudo crear el caché volumétrico.")
			return false
	_cache_size = size
	return true


## Set 2. El pase completo lee además la capa de nubes (bindings 2 y 3) y el mapa de sombra de las
## nubes (binding 4). Los tres usan LINEAR para la tienda del cielo y la penumbra.
func _cache_uniform_set(view: int, target_shader: RID, storage: bool) -> RID:
	var uniforms: Array[RDUniform] = []
	var textures: Array[RID] = [_scatter_textures[view], _transmittance_textures[view]]
	if not storage:
		textures.append_array([_cloud_textures[view], _cloud_mask_textures[view], _shadow_map])
	for binding in textures.size():
		var uniform := RDUniform.new()
		uniform.binding = binding
		uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE if storage else RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		if not storage:
			uniform.add_id(_mask_sampler if binding >= 2 else depth_sampler)
		uniform.add_id(textures[binding])
		uniforms.append(uniform)
	return UniformSetCacheRD.get_cache(target_shader, 2, uniforms)


## Máscara de oclusión, una por vista, al tamaño interno del render. La necesita SIEMPRE el pase
## de atmósfera (declara el binding 6 incondicionalmente), no solo los god rays. Devuelve false si
## no se pudo crear, y entonces no hay dispatch que valga.
func _ensure_masks(size: Vector2i, view_count: int) -> bool:
	if _mask_size == size and _mask_textures.size() >= view_count:
		return true

	for tex in _mask_textures:
		if tex.is_valid():
			rd.free_rid(tex)
	_mask_textures.clear()
	_mask_size = Vector2i.ZERO

	var format := RDTextureFormat.new()
	format.format = RenderingDevice.DATA_FORMAT_R8_UNORM
	format.width = size.x
	format.height = size.y
	format.usage_bits = (
		RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
		| RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	)

	if not rd.texture_is_format_supported_for_usage(format.format, format.usage_bits):
		push_error("PlanetAtmosphere: R8_UNORM no soporta storage+sampling en esta GPU.")
		return false

	var view := RDTextureView.new()
	for i in view_count:
		var tex := rd.texture_create(format, view, [])
		if not tex.is_valid():
			push_error("PlanetAtmosphere: no se pudo crear la máscara de oclusión.")
			return false
		_mask_textures.append(tex)

	_mask_size = size
	return true


## Genera la textura 3D de ruido de nubes en GPU, una sola vez. Si algo falla, noise_tex
## queda inválido y _render_callback no despacha (el efecto entero se apaga con error).
func _generate_cloud_noise() -> void:
	var spirv := _load_compute_spirv(NOISE_GEN_SHADER_PATH)
	if spirv == null:
		push_error("PlanetAtmosphere: no se pudo cargar el generador de ruido de nubes.")
		return

	_noise_gen_shader = rd.shader_create_from_spirv(spirv)
	if not _noise_gen_shader.is_valid():
		push_error("PlanetAtmosphere: shader del generador de ruido inválido.")
		return

	_noise_gen_pipeline = rd.compute_pipeline_create(_noise_gen_shader)
	if not _noise_gen_pipeline.is_valid():
		push_error("PlanetAtmosphere: pipeline del generador de ruido inválido.")
		return

	var fmt := RDTextureFormat.new()
	fmt.texture_type = RenderingDevice.TEXTURE_TYPE_3D
	fmt.format = RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
	fmt.width = NOISE_TEX_SIZE
	fmt.height = NOISE_TEX_SIZE
	fmt.depth = NOISE_TEX_SIZE
	fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT \
		| RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	noise_tex = rd.texture_create(fmt, RDTextureView.new())
	if not noise_tex.is_valid():
		push_error("PlanetAtmosphere: no se pudo crear la textura 3D de ruido.")
		return

	var img_uniform := RDUniform.new()
	img_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	img_uniform.binding = 0
	img_uniform.add_id(noise_tex)
	var gen_set := rd.uniform_set_create([img_uniform], _noise_gen_shader, 0)

	@warning_ignore("integer_division")
	var groups: int = NOISE_TEX_SIZE / NOISE_GEN_LOCAL_SIZE
	var compute_list := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(compute_list, _noise_gen_pipeline)
	rd.compute_list_bind_uniform_set(compute_list, gen_set, 0)
	rd.compute_list_dispatch(compute_list, groups, groups, groups)
	rd.compute_list_end()

	rd.free_rid(gen_set)
	print("PlanetAtmosphere: cloud noise 3D texture generated (%d³)." % NOISE_TEX_SIZE)


## Construye la Image lat-long de agrupación en CPU. Ruido FastNoiseLite muestreado SOBRE la
## esfera (dirección unitaria × escala) → sin costura en longitud. Domain warp + estiramiento
## zonal moldean las celdas como frentes curvos alargados este-oeste (sistemas meteorológicos)
## en vez de manchas redondas. Seed fija: las celdas son deterministas entre ejecuciones, así
## el weather system podrá confiar en sus posiciones. La curva S hornea el contraste (celda
## sólida / cielo despejado con borde suave); shader y CPU leen el valor ya moldeado.
## R = envolvente de cobertura, G = variación de densidad (ruido aparte, ver más abajo).
func _build_group_image() -> void:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 4
	noise.seed = 0
	# 1/TAU compensa la circunferencia (2π·radio): así cloud_group_scale = nº de longitudes
	# de onda (celdas grandes) alrededor del ecuador, tal como promete el export.
	noise.frequency = 1.0 / TAU
	# Domain warp: arremolina las celdas en frentes curvos. La longitud de onda de una celda
	# es TAU en unidades de entrada → amplitud 2.2 ≈ 1/3 de celda: retuerce la silueta sin
	# desintegrarla. Subir la amplitud = espirales más agresivas.
	noise.domain_warp_enabled = true
	noise.domain_warp_type = FastNoiseLite.DOMAIN_WARP_SIMPLEX
	noise.domain_warp_amplitude = 2.2
	noise.domain_warp_frequency = 0.12
	noise.domain_warp_fractal_type = FastNoiseLite.DOMAIN_WARP_FRACTAL_PROGRESSIVE
	noise.domain_warp_fractal_octaves = 3
	var freq := maxf(cloud_group_scale, 0.1)
	# Estiramiento zonal: comprime las celdas en latitud → bandas alargadas este-oeste, como
	# los sistemas frontales reales. 1.0 = celdas isótropas (comportamiento antiguo).
	var lat_stretch := 1.8

	# Frente de gran escala: sesga el ruido de celda ANTES de la curva S, así que no borra
	# celdas — desplaza cuántas cuajan en cada región. Con una sola frecuencia todas las celdas
	# salían del mismo tamaño y repartidas por igual; con el frente hay zonas del planeta
	# cuajadas y zonas casi limpias, que es la jerarquía que se ve desde órbita.
	var front := FastNoiseLite.new()
	front.noise_type = FastNoiseLite.TYPE_SIMPLEX
	front.fractal_type = FastNoiseLite.FRACTAL_FBM
	front.fractal_octaves = 2
	front.seed = 1701
	front.frequency = 1.0 / TAU
	var front_freq := freq * 0.27
	var front_bias := clampf(cloud_group_front_strength, 0.0, 1.0) * 0.45

	# Densidad: ruido INDEPENDIENTE (otra seed, frecuencia entre celda y frente). Separarlo de la
	# cobertura es lo que hace que un cielo muy cubierto pueda ser de estratos finos y un claro
	# pueda tener un cúmulo aislado y espeso. La curva S es simétrica en 0.5 para no desplazar la
	# media: el multiplicador que reconstruye el shader queda centrado en 1.
	var dens := FastNoiseLite.new()
	dens.noise_type = FastNoiseLite.TYPE_SIMPLEX
	dens.fractal_type = FastNoiseLite.FRACTAL_FBM
	dens.fractal_octaves = 3
	dens.seed = 907
	dens.frequency = 1.0 / TAU
	var dens_freq := freq * 0.6

	# Semianchura de la curva S de cobertura. Contraste 0.6 reproduce el smoothstep(0.35, 0.65)
	# original; hacia 1 la frontera celda/claro se vuelve un corte, hacia 0 se disuelve en degradado.
	var edge := lerpf(0.32, 0.03, clampf(cloud_group_contrast, 0.0, 1.0))

	var img := Image.create_empty(GROUP_TEX_W, GROUP_TEX_H, false, Image.FORMAT_RG8)
	for y in GROUP_TEX_H:
		# Mapeo inverso EXACTO de latlong_uv() del shader: v = colatitud/PI, u = atan(z,x)/TAU + 0.5.
		var polar := (float(y) + 0.5) / float(GROUP_TEX_H) * PI
		var sp := sin(polar)
		var cp := cos(polar)
		for x in GROUP_TEX_W:
			var azimuth := ((float(x) + 0.5) / float(GROUP_TEX_W) - 0.5) * TAU
			var dir := Vector3(sp * cos(azimuth), cp * lat_stretch, sp * sin(azimuth))
			var n: float = noise.get_noise_3dv(dir * freq) * 0.5 + 0.5
			n += front.get_noise_3dv(dir * front_freq) * 0.5 * front_bias
			var env := smoothstep(0.5 - edge, 0.5 + edge, n)
			var d: float = dens.get_noise_3dv(dir * dens_freq) * 0.5 + 0.5
			img.set_pixel(x, y, Color(env, smoothstep(0.25, 0.75, d), 0.0))
	_group_image = img


func _create_group_texture() -> void:
	_build_group_image()

	var fmt := RDTextureFormat.new()
	fmt.texture_type = RenderingDevice.TEXTURE_TYPE_2D
	fmt.format = RenderingDevice.DATA_FORMAT_R8G8_UNORM
	fmt.width = GROUP_TEX_W
	fmt.height = GROUP_TEX_H
	fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT \
		| RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	group_tex = rd.texture_create(fmt, RDTextureView.new(), [_group_image.get_data()])
	if not group_tex.is_valid():
		push_error("PlanetAtmosphere: no se pudo crear el mapa de agrupación de nubes.")


## Envolvente de agrupación (0..1) en una posición del mundo — el MISMO valor que ve el shader
## (misma Image, mismo mapeo lat-long, con la celda del evento encima), ya escalado por
## cloud_group_strength. Pensada para que
## el WeatherController decida dónde llueve, sin readback de GPU. 1 = zona de nubes plena.
func get_cloud_group_envelope(world_pos: Vector3) -> float:
	if _group_image == null:
		return 1.0
	var offset := world_pos - planet_center
	if offset.length_squared() < 0.000001:
		return 1.0
	var dir := offset.normalized()
	var u := atan2(dir.z, dir.x) / TAU + 0.5
	var v := acos(clampf(dir.y, -1.0, 1.0)) / PI
	# Mismo filtrado LINEAR del sampler GPU: texels centrados en (i + 0.5), longitud
	# periódica y latitud acotada. El nearest anterior adelantaba/atrasaba la lluvia en bordes.
	var width := _group_image.get_width()
	var height := _group_image.get_height()
	var px := u * width - 0.5
	var py := v * height - 0.5
	var x0 := floori(px)
	var y0 := floori(py)
	var x1 := posmod(x0 + 1, width)
	var y1 := clampi(y0 + 1, 0, height - 1)
	x0 = posmod(x0, width)
	y0 = clampi(y0, 0, height - 1)
	var a := lerpf(_group_image.get_pixel(x0, y0).r, _group_image.get_pixel(x1, y0).r, px - floorf(px))
	var b := lerpf(_group_image.get_pixel(x0, y1).r, _group_image.get_pixel(x1, y1).r, px - floorf(px))
	var envelope := maxf(lerpf(a, b, py - floorf(py)), _cloud_cell_envelope(dir))
	return lerpf(1.0, envelope, clampf(cloud_group_strength, 0.0, 1.0))


## Presencia de la celda del evento en una dirección unitaria. Misma fórmula que group_sample()
## del shader, con los cosenos de _cloud_cell_cos_range.
func _cloud_cell_envelope(dir: Vector3) -> float:
	if cloud_cell_amount <= 0.0:
		return 0.0
	var cos_range := _cloud_cell_cos_range(planet_radius)
	return cloud_cell_amount * smoothstep(cos_range.x, cos_range.y, dir.dot(cloud_cell_direction))


## Cosenos del ángulo de la celda vistos desde el centro del planeta: borde exterior (x) e interior (y).
func _cloud_cell_cos_range(radius: float) -> Vector2:
	var outer := clampf(cloud_cell_radius / maxf(radius, 1.0), 0.001, PI)
	var inner := outer * (1.0 - clampf(cloud_cell_edge, 0.05, 1.0))
	return Vector2(cos(outer), cos(inner))


## Integra la velocidad: tiempo_total * velocidad hacía saltar las nubes y la niebla
## cuando el clima cambiaba la velocidad, especialmente tras partidas largas.
func _advance_wind(now_usec: int) -> void:
	var delta := maxf(float(now_usec - _wind_last_usec) / 1000000.0, 0.0)
	_wind_last_usec = now_usec
	_cloud_wind_offset += delta * cloud_wind_speed
	_fog_wind_offset += delta * fog_wind_speed


func _render_callback(p_effect_callback_type: EffectCallbackType, p_render_data: RenderData) -> void:
	if not enabled:
		return

	if p_effect_callback_type != effect_callback_type:
		return

	if rd == null or not pipeline.is_valid() or not shader.is_valid():
		return

	# Sin textura de ruido no hay uniform set completo: mejor no dibujar nada que crashear.
	if not noise_tex.is_valid() or not group_tex.is_valid():
		return

	# Regenera el mapa de agrupación si cambió cloud_group_scale (solo al tunear; ~32k
	# muestras de ruido en CPU, asumible en el hilo de render como evento puntual).
	if _group_dirty:
		_group_dirty = false
		_build_group_image()
		rd.texture_update(group_tex, 0, _group_image.get_data())

	var render_scene_buffers := p_render_data.get_render_scene_buffers()
	if render_scene_buffers == null:
		return

	var scene_data := p_render_data.get_render_scene_data()
	if scene_data == null:
		return

	var size: Vector2i = render_scene_buffers.get_internal_size()
	if size.x <= 0 or size.y <= 0:
		return

	_advance_wind(Time.get_ticks_usec())
	var view_count: int = render_scene_buffers.get_view_count()
	_ensure_params_buffers(view_count)
	_params_mutex.lock()
	var divisor := resolution_divisor
	var cloud_boost := clampf(cloud_resolution_boost, 0.0, 1.0)
	var shadow_side := cloud_shadow_map_size
	_params_mutex.unlock()

	# Mapa de sombra de las nubes. Sin él se deja uno de 1×1 (el pase completo lo declara siempre)
	# y P(44).z = 0 hace que la sombra se marche por píxel como antes.
	var shadow_map := _shadow_pipeline.is_valid() and shadow_side > 0
	if not _ensure_cloud_shadow_map(shadow_side if shadow_map else 1):
		if not shadow_map or not _ensure_cloud_shadow_map(1):
			return
		shadow_map = false

	# Capa de nubes entre la resolución interna y la de salida. Hasta el doble por eje: es lo que
	# cubre el filtro de la composición (cached_clouds) y lo que da la escala mínima del menú (50 %).
	var target_size: Vector2i = render_scene_buffers.get_target_size()
	var cloud_size := Vector2i((Vector2(size) + Vector2(target_size - size).maxf(0.0) * cloud_boost).round())
	cloud_size = cloud_size.clamp(size, size * 2)
	var cloud_layer := _cloud_pipeline.is_valid()
	if not _ensure_cloud_layer(cloud_size if cloud_layer else Vector2i.ONE, view_count):
		if not cloud_layer:
			return
		cloud_layer = false
		if not _ensure_cloud_layer(Vector2i.ONE, view_count):
			return

	if divisor not in [1, 2, 4] or not _cache_pipeline.is_valid():
		divisor = 1
	@warning_ignore("integer_division")
	var cache_size := Vector2i((size.x + divisor - 1) / divisor, (size.y + divisor - 1) / divisor) if divisor > 1 else Vector2i.ONE
	if not _ensure_atmosphere_cache(cache_size, view_count):
		if divisor == 1:
			return
		# El pase completo solo necesita imágenes de 1×1 para sus bindings inactivos.
		divisor = 1
		cache_size = Vector2i.ONE
		if not _ensure_atmosphere_cache(cache_size, view_count):
			return

	# El pase de atmósfera declara la máscara de oclusión en el binding 6, así que sin ella no se
	# puede completar el uniform set y no hay nada que despachar.
	if not _ensure_masks(size, view_count):
		return

	@warning_ignore("integer_division")
	var x_groups: int = (size.x - 1) / LOCAL_SIZE + 1
	@warning_ignore("integer_division")
	var y_groups: int = (size.y - 1) / LOCAL_SIZE + 1

	for view in view_count:
		var projection: Projection = scene_data.get_view_projection(view)

		if projection.is_orthogonal():
			continue

		var color_image: RID = render_scene_buffers.get_color_layer(view, false)
		var depth_image: RID = render_scene_buffers.get_depth_layer(view, false)

		if not color_image.is_valid() or not depth_image.is_valid():
			continue

		var water_uniforms := underwater_pass.prepare(rd, size, scene_data, projection, view, depth_image, color_image)
		if water_uniforms.is_empty():
			continue

		var params_bytes := _build_params_bytes(size, scene_data, projection, view, divisor, cloud_layer, shadow_map)
		rd.buffer_update(params_buffers[view], 0, params_bytes.size(), params_bytes)

		var color_uniform := RDUniform.new()
		color_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		color_uniform.binding = 0
		color_uniform.add_id(color_image)

		var depth_uniform := RDUniform.new()
		depth_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		depth_uniform.binding = 1
		depth_uniform.add_id(depth_sampler)
		depth_uniform.add_id(depth_image)

		var params_uniform := RDUniform.new()
		params_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER
		params_uniform.binding = 2
		params_uniform.add_id(params_buffers[view])

		_params_mutex.lock()
		var occ_on := _occ_enabled
		var occ_tex_ref := _occ_texture
		_params_mutex.unlock()
		var occ_rd_tex: RID = depth_image
		if occ_on and occ_tex_ref != null:
			var rid := RenderingServer.texture_get_rd_texture(occ_tex_ref.get_rid())
			if rid.is_valid():
				occ_rd_tex = rid

		var occ_uniform := RDUniform.new()
		occ_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		occ_uniform.binding = 3
		occ_uniform.add_id(depth_sampler)
		occ_uniform.add_id(occ_rd_tex)

		var noise_uniform := RDUniform.new()
		noise_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		noise_uniform.binding = 4
		noise_uniform.add_id(noise_sampler)
		noise_uniform.add_id(noise_tex)

		var group_uniform := RDUniform.new()
		group_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		group_uniform.binding = 5
		group_uniform.add_id(group_sampler)
		group_uniform.add_id(group_tex)

		# Binding 6: la escribe este pase como writeonly image, la lee el siguiente filtrada.
		var mask_tex: RID = _mask_textures[view]

		var mask_image_uniform := RDUniform.new()
		mask_image_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		mask_image_uniform.binding = 6
		mask_image_uniform.add_id(mask_tex)

		var uniform_set := UniformSetCacheRD.get_cache(
			shader,
			0,
			[
				color_uniform, depth_uniform, params_uniform,
				occ_uniform, noise_uniform, group_uniform, mask_image_uniform
			]
		)
		if divisor > 1:
			var cache_set := UniformSetCacheRD.get_cache(_cache_shader, 0,
				[depth_uniform, params_uniform, occ_uniform, noise_uniform, group_uniform])
			var cache_list := rd.compute_list_begin()
			rd.compute_list_bind_compute_pipeline(cache_list, _cache_pipeline)
			rd.compute_list_bind_uniform_set(cache_list, cache_set, 0)
			rd.compute_list_bind_uniform_set(cache_list, UniformSetCacheRD.get_cache(_cache_shader, 1, water_uniforms), 1)
			rd.compute_list_bind_uniform_set(cache_list, _cache_uniform_set(view, _cache_shader, true), 2)
			@warning_ignore("integer_division")
			rd.compute_list_dispatch(cache_list, (cache_size.x + LOCAL_SIZE - 1) / LOCAL_SIZE,
				(cache_size.y + LOCAL_SIZE - 1) / LOCAL_SIZE, 1)
			# The separate list provides the write→sample dependency before composition.
			rd.compute_list_end()

		# Capa de nubes: solo con nubes activas (P(13).w); sin ellas el pase completo no la lee.
		if cloud_layer and params_bytes.decode_float((13 * 4 + 3) * 4) > 0.5:
			var cloud_set := UniformSetCacheRD.get_cache(_cloud_shader, 0,
				[depth_uniform, params_uniform, occ_uniform, noise_uniform, group_uniform])
			var cloud_list := rd.compute_list_begin()
			rd.compute_list_bind_compute_pipeline(cloud_list, _cloud_pipeline)
			rd.compute_list_bind_uniform_set(cloud_list, cloud_set, 0)
			rd.compute_list_bind_uniform_set(cloud_list, UniformSetCacheRD.get_cache(_cloud_shader, 1, water_uniforms), 1)
			rd.compute_list_bind_uniform_set(cloud_list, _cloud_uniform_set(view), 2)
			@warning_ignore("integer_division")
			rd.compute_list_dispatch(cloud_list, (cloud_size.x + LOCAL_SIZE - 1) / LOCAL_SIZE,
				(cloud_size.y + LOCAL_SIZE - 1) / LOCAL_SIZE, 1)
			# Lista propia: su fin ordena la escritura de la capa antes de que la lea la composición.
			rd.compute_list_end()

		# Mapa de sombra de las nubes: no depende de la vista (va en coordenadas del planeta), así que
		# basta con la primera. Solo con nubes (P(13).w) y sombra (P(8).w) activas.
		if shadow_map and view == 0 and params_bytes.decode_float((13 * 4 + 3) * 4) > 0.5 \
				and params_bytes.decode_float((8 * 4 + 3) * 4) > 0.0:
			var shadow_set := UniformSetCacheRD.get_cache(_shadow_shader, 0,
				[depth_uniform, params_uniform, occ_uniform, noise_uniform, group_uniform])
			var shadow_list := rd.compute_list_begin()
			rd.compute_list_bind_compute_pipeline(shadow_list, _shadow_pipeline)
			rd.compute_list_bind_uniform_set(shadow_list, shadow_set, 0)
			rd.compute_list_bind_uniform_set(shadow_list, UniformSetCacheRD.get_cache(_shadow_shader, 1, water_uniforms), 1)
			rd.compute_list_bind_uniform_set(shadow_list, _shadow_uniform_set(), 2)
			@warning_ignore("integer_division")
			var shadow_groups := (shadow_side + LOCAL_SIZE - 1) / LOCAL_SIZE
			rd.compute_list_dispatch(shadow_list, shadow_groups, shadow_groups, 1)
			# Lista propia: su fin ordena la escritura del mapa antes de que lo lea la composición.
			rd.compute_list_end()

		var compute_list := rd.compute_list_begin()
		rd.compute_list_bind_compute_pipeline(compute_list, pipeline)
		rd.compute_list_bind_uniform_set(compute_list, uniform_set, 0)
		rd.compute_list_bind_uniform_set(compute_list, UniformSetCacheRD.get_cache(shader, 1, water_uniforms), 1)
		rd.compute_list_bind_uniform_set(compute_list, _cache_uniform_set(view, shader, false), 2)
		rd.compute_list_dispatch(compute_list, x_groups, y_groups, 1)
		rd.compute_list_end()

		# Pase 2: god rays. En su PROPIA compute list para que la barrera implícita del
		# compute_list_end() de arriba garantice que la máscara ya está escrita.
		# La misma decisión que usa la composición para escribir la máscara.
		if params_bytes.decode_float((29 * 4 + 3) * 4) > 0.5 and _god_rays_pipeline.is_valid():
			var mask_sampled_uniform := RDUniform.new()
			mask_sampled_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
			mask_sampled_uniform.binding = 1
			mask_sampled_uniform.add_id(_mask_sampler)
			mask_sampled_uniform.add_id(mask_tex)

			# Binding 3: el depth, para la atenuación por distancia. El 1 lo ocupa la máscara.
			var rays_depth_uniform := RDUniform.new()
			rays_depth_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
			rays_depth_uniform.binding = 3
			rays_depth_uniform.add_id(depth_sampler)
			rays_depth_uniform.add_id(depth_image)

			var rays_set := UniformSetCacheRD.get_cache(
				_god_rays_shader,
				0,
				[color_uniform, mask_sampled_uniform, params_uniform, rays_depth_uniform]
			)
			if divisor > 1 and god_rays_debug == 0 and _god_rays_cache_pipeline.is_valid() and _god_rays_composite_pipeline.is_valid():
				# The atmosphere cache has already been consumed; reuse its scatter image.
				var rays_output := RDUniform.new()
				rays_output.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
				rays_output.binding = 0
				rays_output.add_id(_scatter_textures[view])
				var rays_cache_set := UniformSetCacheRD.get_cache(_god_rays_cache_shader, 0,
					[rays_output, mask_sampled_uniform, params_uniform, rays_depth_uniform])
				var cache_list := rd.compute_list_begin()
				rd.compute_list_bind_compute_pipeline(cache_list, _god_rays_cache_pipeline)
				rd.compute_list_bind_uniform_set(cache_list, rays_cache_set, 0)
				rd.compute_list_bind_uniform_set(cache_list, UniformSetCacheRD.get_cache(_god_rays_cache_shader, 1, water_uniforms), 1)
				@warning_ignore("integer_division")
				rd.compute_list_dispatch(cache_list, (cache_size.x + LOCAL_SIZE - 1) / LOCAL_SIZE,
					(cache_size.y + LOCAL_SIZE - 1) / LOCAL_SIZE, 1)
				rd.compute_list_end()
				var cached_rays := RDUniform.new()
				cached_rays.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
				cached_rays.binding = 0
				cached_rays.add_id(_mask_sampler)
				cached_rays.add_id(_scatter_textures[view])
				var composite_set := UniformSetCacheRD.get_cache(_god_rays_composite_shader, 0,
					[color_uniform, mask_sampled_uniform, params_uniform, rays_depth_uniform])
				var composite_list := rd.compute_list_begin()
				rd.compute_list_bind_compute_pipeline(composite_list, _god_rays_composite_pipeline)
				rd.compute_list_bind_uniform_set(composite_list, composite_set, 0)
				rd.compute_list_bind_uniform_set(composite_list, UniformSetCacheRD.get_cache(_god_rays_composite_shader, 1, water_uniforms), 1)
				rd.compute_list_bind_uniform_set(composite_list,
					UniformSetCacheRD.get_cache(_god_rays_composite_shader, 2, [cached_rays]), 2)
				rd.compute_list_dispatch(composite_list, x_groups, y_groups, 1)
				rd.compute_list_end()
				continue
			var rays_list := rd.compute_list_begin()
			rd.compute_list_bind_compute_pipeline(rays_list, _god_rays_pipeline)
			rd.compute_list_bind_uniform_set(rays_list, rays_set, 0)
			rd.compute_list_bind_uniform_set(rays_list, UniformSetCacheRD.get_cache(_god_rays_shader, 1, water_uniforms), 1)
			rd.compute_list_dispatch(rays_list, x_groups, y_groups, 1)
			rd.compute_list_end()



func _ensure_params_buffers(count: int) -> void:
	if params_buffers.size() >= count:
		return
	var zero_bytes := _zero_params_bytes()

	# Uniform buffer (no storage): lectura uniforme por todos los hilos → constant cache.
	# El shader declara vec4 data[N]; PARAM_VEC4_COUNT debe coincidir con esa N.
	while params_buffers.size() < count:
		var buffer := rd.uniform_buffer_create(zero_bytes.size(), zero_bytes)
		params_buffers.append(buffer)


func _zero_params_bytes() -> PackedByteArray:
	var floats := PackedFloat32Array()
	floats.resize(PARAM_VEC4_COUNT * 4)
	return floats.to_byte_array()


func _build_params_bytes(
	size: Vector2i,
	scene_data,
	projection: Projection,
	view: int,
	divisor: int = 1,
	cloud_layer: bool = false,
	shadow_map: bool = false
) -> PackedByteArray:
	var cam_transform: Transform3D = scene_data.get_cam_transform()
	var cam_origin: Vector3 = cam_transform.origin

	if scene_data.get_view_count() > 1:
		cam_origin += cam_transform.basis * scene_data.get_view_eye_offset(view)

	var inv_projection: Projection = projection.inverse()

	_params_mutex.lock()
	var local_center := planet_center
	var local_planet_radius : float = max(planet_radius, 0.001)
	var local_atmo_radius   : float = max(atmosphere_radius, local_planet_radius + 0.001)
	var local_sun_dir       := sun_direction.normalized()
	var local_wavelengths   := wavelengths
	var local_density       := density_falloff
	var local_scattering    := scattering_strength / 10000.0
	var local_sun_intensity   := sun_intensity
	var local_clouds_enabled  := clouds_enabled and quality_step_scale > 0.0
	var local_cloud_min_h     := cloud_min_height
	var local_cloud_max_h     := cloud_max_height
	var local_cloud_density   := cloud_density
	var local_cloud_coverage  := cloud_coverage
	var local_cloud_absorb    := cloud_absorption
	var local_cloud_g         := cloud_g
	var local_cloud_nscale    := cloud_noise_scale
	var local_shape_ratio     := cloud_shape_ratio
	var local_cloud_filter    := clampf(cloud_filter_margin, 0.0, 3.0)
	var local_size_variation  := cloud_size_variation
	var local_wind_direction  := cloud_wind_direction
	var local_wind_offset     := _cloud_wind_offset
	var local_cloud_shadow    := cloud_shadow_strength
	var local_cloud_albedo    := cloud_albedo
	var local_cloud_edge      := cloud_edge_softness
	var local_field_sigma     := cloud_field_sigma
	var local_group_strength  := cloud_group_strength
	var local_group_dens_var  := cloud_group_density_variation
	var local_cell_dir        := cloud_cell_direction
	var local_cell_amount     := cloud_cell_amount
	var local_cell_cos        := _cloud_cell_cos_range(local_planet_radius)
	var local_atmo_scatter    := atmosphere_scatter
	var local_lightning_flash := lightning_flash
	var local_purkinje        := purkinje_strength
	var local_purkinje_tint   := purkinje_tint
	var local_cloud_steps     := maxi(1, roundi(cloud_steps * quality_step_scale))
	var local_light_steps     := maxi(1, roundi(cloud_light_steps * quality_step_scale))
	var local_shadow_steps    := maxi(1, roundi(cloud_shadow_steps * quality_step_scale))
	var local_shadow_map_steps := maxi(1, roundi(cloud_shadow_map_steps * quality_step_scale))
	var local_shadow_map_extent := cloud_shadow_map_extent
	var local_direct_fraction := _direct_sun_fraction
	var local_sky_open := _sky_open
	var local_overcast := _overcast
	var local_banding := cloud_overcast_banding
	var local_diffusion := cloud_overcast_diffusion
	var local_fog_enabled     := fog_enabled
	var local_fog_density     := fog_density
	var local_fog_coverage    := fog_coverage
	var local_fog_group       := fog_group_strength
	var local_fog_floor_h     := fog_floor_height
	var local_fog_top_h       := maxf(fog_top_height, fog_floor_height + 1.0)
	var local_fog_color       := fog_color
	var local_fog_night_amb   := fog_night_ambient
	var local_fog_wind_offset := _fog_wind_offset
	var local_fog_nscale      := fog_noise_scale
	# Sin nubes la niebla sigue: sus pasos no bajan de la mitad.
	var local_fog_steps       := maxi(1, roundi(fog_steps * maxf(quality_step_scale, 0.5)))
	var local_fog_view_dist   := fog_view_distance
	var local_occ_soft        := fog_occlusion_softness
	var local_occ_enabled     := _occ_enabled
	var local_occ_center      := _occ_center
	var local_occ_x           := _occ_x
	var local_occ_z           := _occ_z
	var local_occ_up          := _occ_up
	var local_occ_half        := _occ_half_size
	var local_occ_span        := _occ_span
	var local_occ_below       := _occ_below
	var local_occ_margin      := _occ_margin
	var local_ray_strength    := god_rays_weather_strength
	var local_ray_reach       := god_rays_weather_reach
	var local_moon_dir        := moon_direction
	var local_moon_intensity  := moon_intensity
	var local_moon_color      := moon_color
	var local_sun_tint        := sun_tint
	var local_aurora_pole     := aurora_pole
	var local_aurora_int      := aurora_intensity
	var local_aurora_h        := aurora_heights
	var local_aurora_low      := aurora_low_color
	var local_aurora_high     := aurora_high_color
	var local_aurora_gain     := aurora_space_gain
	var local_aurora_oval     := cos(deg_to_rad(aurora_latitude))
	_params_mutex.unlock()

	var floats := PackedFloat32Array()

	# 0: render size + radii.
	_append_vec4(floats, Vector4(size.x, size.y, local_planet_radius, local_atmo_radius))

	# 1-4: inverse projection.
	_append_vec4(floats, inv_projection.x)
	_append_vec4(floats, inv_projection.y)
	_append_vec4(floats, inv_projection.z)
	_append_vec4(floats, inv_projection.w)

	# 5-7: basis cámara (view -> world) + parámetros de scattering.
	_append_vec4(floats, Vector4(
		cam_transform.basis.x.x, cam_transform.basis.x.y, cam_transform.basis.x.z,
		local_density
	))
	_append_vec4(floats, Vector4(
		cam_transform.basis.y.x, cam_transform.basis.y.y, cam_transform.basis.y.z,
		local_scattering
	))
	_append_vec4(floats, Vector4(
		cam_transform.basis.z.x, cam_transform.basis.z.y, cam_transform.basis.z.z,
		local_sun_intensity
	))

	# 8: origen cámara relativo (siempre 0,0,0) + intensidad de sombra de nubes (w).
	_append_vec4(floats, Vector4(0.0, 0.0, 0.0, local_cloud_shadow))

	# 9: centro del planeta relativo a cámara (.xyz) + destello de rayo (.w, lightning_flash).
	var rel_center := local_center - cam_origin
	_append_vec4(floats, Vector4(rel_center.x, rel_center.y, rel_center.z, local_lightning_flash))

	# 10: dirección del sol (.xyz) + anchura del borde de nube (.w, cloud_edge_softness).
	_append_vec4(floats, Vector4(local_sun_dir.x, local_sun_dir.y, local_sun_dir.z, local_cloud_edge))

	# 11: wavelengths (nm) + enabled.
	_append_vec4(floats, Vector4(
		local_wavelengths.x, local_wavelengths.y, local_wavelengths.z, 1.0
	))

	# 12: capa de nubes — alturas sobre la superficie, densidad, cobertura.
	_append_vec4(floats, Vector4(
		local_cloud_min_h, local_cloud_max_h, local_cloud_density, local_cloud_coverage
	))

	# 13: absorción, factor g de Henyey-Greenstein, escala de ruido, habilitado.
	_append_vec4(floats, Vector4(
		local_cloud_absorb, local_cloud_g, local_cloud_nscale,
		1.0 if local_clouds_enabled else 0.0
	))

	# 14: viento — dirección (xyz normalizada) + offset acumulado (tiempo × velocidad).
	var wind_dir_n := local_wind_direction.normalized() if local_wind_direction.length_squared() > 0.0001 else Vector3.ZERO
	_append_vec4(floats, Vector4(wind_dir_n.x, wind_dir_n.y, wind_dir_n.z, local_wind_offset))

	# 15: pasos de marcha de nubes — view (x), light (y), shadow (z) + fuerza de agrupación (w).
	_append_vec4(floats, Vector4(local_cloud_steps, local_light_steps, local_shadow_steps, local_group_strength))

	# 16: niebla — suelo/techo sobre la superficie (m), densidad, cobertura.
	_append_vec4(floats, Vector4(
		local_fog_floor_h, local_fog_top_h, local_fog_density, local_fog_coverage
	))

	# 17: color de la niebla + habilitada.
	_append_vec4(floats, Vector4(
		local_fog_color.r, local_fog_color.g, local_fog_color.b,
		1.0 if local_fog_enabled else 0.0
	))

	# 18: niebla — escala de ruido (x), offset de viento acumulado (y), pasos de marcha (z),
	# distancia de visibilidad (w; 0 = sin límite). Reutiliza la dirección de viento de las nubes
	# P(14).xyz para que el banco viaje con él.
	_append_vec4(floats, Vector4(local_fog_nscale, local_fog_wind_offset, local_fog_steps, local_fog_view_dist))

	# 19-23: oclusión de niebla en cuevas (rejilla del WeatherOcclusionField). El centro va
	# relativo a la cámara (como el del planeta); los ejes son direcciones (sin trasladar).
	var occ_rel_center := local_occ_center - cam_origin
	_append_vec4(floats, Vector4(
		occ_rel_center.x, occ_rel_center.y, occ_rel_center.z,
		1.0 if local_occ_enabled else 0.0
	))
	_append_vec4(floats, Vector4(local_occ_x.x, local_occ_x.y, local_occ_x.z, local_occ_half))
	_append_vec4(floats, Vector4(local_occ_z.x, local_occ_z.y, local_occ_z.z, local_occ_span))
	_append_vec4(floats, Vector4(local_occ_up.x, local_occ_up.y, local_occ_up.z, local_occ_below))
	# P(23): .x=margen oclusión, .y=suavizado oclusión, .z=albedo de nube, .w=multiplicador in-scatter.
	_append_vec4(floats, Vector4(local_occ_margin, local_occ_soft, local_cloud_albedo, local_atmo_scatter))

	# P(24): efecto Purkinje — tinte escotópico (.rgb) + fuerza (.w).
	_append_vec4(floats, Vector4(
		local_purkinje_tint.r, local_purkinje_tint.g, local_purkinje_tint.b, local_purkinje
	))

	# P(25): .x=sigma del campo de nubes, .y=agrupación de la niebla, .z=variación de densidad
	# entre cúmulos (canal G del mapa de agrupación), .w=fracción de noise_scale a la que va la
	# banda de forma (cloud_shape_ratio).
	_append_vec4(floats, Vector4(
		local_field_sigma, local_fog_group, local_group_dens_var, local_shape_ratio
	))

	# P(26): .x=variación de tamaño de nube entre regiones, .y=brillo nocturno de la niebla
	# (absoluto, sin escalar por sun_intensity), .z=velo del aire visto desde el espacio. .w libre.
	# .w = fuerza de las bandas del manto cubierto (ver MANTO CUBIERTO en el shader).
	_append_vec4(floats, Vector4(local_size_variation, local_fog_night_amb, space_scatter_scale, local_banding))

	# P(27-32): god rays. Los consume god_rays.glsl salvo P(32).x, que lo aplica el shader de
	# atmósfera al escribir la máscara.
	# P(27): tinte (.rgb) + exposición (.w), escalada por el clima.
	_append_vec4(floats, Vector4(
		god_rays_tint.r * local_sun_tint.r, god_rays_tint.g * local_sun_tint.g,
		god_rays_tint.b * local_sun_tint.b,
		god_rays_exposure * local_ray_strength
	))

	# P(28): .x=densidad (fracción del trayecto al sol), .y=decay por paso, .z=nº de muestras,
	# .w=ancho del desparramo perpendicular (blur).
	_append_vec4(floats, Vector4(
		god_rays_density, god_rays_decay, god_rays_samples, god_rays_blur
	))

	# P(29): .xy=posición del sol en pantalla, .z=visibilidad [0,1], .w=se usan los rayos en esta vista.
	var sun_screen := _build_god_ray_sun(cam_transform, cam_origin, projection, local_sun_dir, local_center)
	var use_rays := god_rays_enabled and quality_god_rays and (sun_screen.z > 0.001 or god_rays_debug != 0)
	_append_vec4(floats, Vector4(
		sun_screen.x, sun_screen.y, sun_screen.z, 1.0 if use_rays else 0.0
	))

	# P(30): .x=modo debug, .y=fuerza del shimmer, .z=frecuencia del patrón (ciclos por metro, de
	# ahí la inversa del tamaño), .w=deriva acumulada (tiempo × velocidad).
	var shimmer_offset := (Time.get_ticks_msec() / 1000.0) * god_rays_shimmer_speed
	_append_vec4(floats, Vector4(
		god_rays_debug, god_rays_shimmer,
		1.0 / maxf(god_rays_shimmer_size, 0.1), shimmer_offset
	))

	# P(31): .x=ondulación de los haces (radianes), .y=tope de longitud del trayecto,
	# .z=distancia de dispersión (m), acortada por el clima. .w libre.
	_append_vec4(floats, Vector4(
		god_rays_wobble, god_rays_max_length,
		god_rays_scatter_distance * local_ray_reach, 0.0
	))

	# P(32): .x=distancia de descuento de oclusores cercanos (m), .y=fundido de los taps fuera de
	# encuadre. .zw libres.
	_append_vec4(floats, Vector4(
		god_rays_occluder_distance, god_rays_edge_fade, 0.0, 0.0
	))

	# P(33): dirección hacia la luna (.xyz) + intensidad relativa al sol (.w; 0 = sin luna).
	_append_vec4(floats, Vector4(local_moon_dir.x, local_moon_dir.y, local_moon_dir.z, local_moon_intensity))
	# P(34): color de la luz de luna (.rgb). .w libre.
	# .w = cuánto cubre el cielo al observador (activa las bandas del manto cubierto).
	_append_vec4(floats, Vector4(local_moon_color.r, local_moon_color.g, local_moon_color.b, local_overcast))

	# P(35-37): modelo de cielo (ver MODELO DE CIELO en planet_atmosphere.glsl).
	# P(35): dispersión de Mie (1/m), anisotropía, aerosoles más bajos que el aire, dispersión múltiple.
	_append_vec4(floats, Vector4(
		mie_strength * local_scattering, mie_g, mie_height_ratio, multiple_scattering
	))
	# P(36): espesor óptico vertical del ozono (.rgb) + escala del camino al sol (.w).
	var ozone := OZONE_COLUMN * ozone_strength
	_append_vec4(floats, Vector4(ozone.x, ozone.y, ozone.z, sun_path_scale))
	# P(37): escala óptica de los rayos de cielo, curvatura efectiva, base y techo del ozono.
	_append_vec4(floats, Vector4(sky_view_scale, sky_curvature, OZONE_LAYER.x, OZONE_LAYER.y))

	# P(38-41): aurora vista desde fuera (ver AURORA VISTA DESDE FUERA en planet_atmosphere.glsl).
	# P(38): eje del polo (.xyz) + intensidad (.w). P(39): pie y techo de las cortinas sobre la
	# superficie, tiempo (envuelto: el ruido solo lo usa en senos y giros lentos), brillo.
	# P(40): color bajo + radio del óvalo (seno de su colatitud). P(41): color alto.
	var aurora_time := fmod(Time.get_ticks_msec() / 1000.0, 36000.0)
	_append_vec4(floats, Vector4(local_aurora_pole.x, local_aurora_pole.y, local_aurora_pole.z, local_aurora_int))
	_append_vec4(floats, Vector4(local_aurora_h.x, local_aurora_h.y, aurora_time, local_aurora_gain))
	_append_vec4(floats, Vector4(local_aurora_low.r, local_aurora_low.g, local_aurora_low.b, local_aurora_oval))
	# .w = k de la luz difusa a través del manto cubierto.
	_append_vec4(floats, Vector4(local_aurora_high.r, local_aurora_high.g, local_aurora_high.b, local_diffusion))

	# 42: resolución del transporte (1 = completo; 2/4 = reconstrucción bilateral), capa de nubes
	# (1 = el pase completo filtra la capa en vez de marchar las nubes) y margen de su filtro.
	# .w = pasos por texel del mapa de sombra de las nubes.
	_append_vec4(floats, Vector4(divisor, 1.0 if cloud_layer else 0.0, local_cloud_filter, local_shadow_map_steps))

	# 43-44: celda del evento sobre el mapa de agrupación (ver group_sample en el shader).
	# P(43): centro (.xyz, dirección desde el centro del planeta) + presencia (.w).
	# P(44): coseno del borde exterior (.x) e interior (.y), semiancho del mapa de sombra de las nubes
	# (.z, 0 = sin mapa) y fracción de la luz del suelo que es sol directo (.w).
	_append_vec4(floats, Vector4(local_cell_dir.x, local_cell_dir.y, local_cell_dir.z, local_cell_amount))
	_append_vec4(floats, Vector4(local_cell_cos.x, local_cell_cos.y,
		local_shadow_map_extent if shadow_map else 0.0, local_direct_fraction))

	# 45: bajo tierra. .x = lo que queda de cielo abierto en la cámara (la perspectiva aérea sobre la
	# roca de una cueva se apaga con él). .yzw libres.
	_append_vec4(floats, Vector4(local_sky_open, 0.0, 0.0, 0.0))
	return floats.to_byte_array()


## Proyecta el sol (direccional, a distancia infinita) a coordenadas de pantalla y devuelve
## (uv.x, uv.y, visibilidad). La visibilidad funde en un solo escalar los tres casos en los que
## los shafts no deben dibujarse: sol a la espalda, sol fuera de pantalla y sol bajo el horizonte.
func _build_god_ray_sun(
	cam_transform: Transform3D,
	cam_origin: Vector3,
	projection: Projection,
	sun_dir: Vector3,
	center: Vector3
) -> Vector3:
	# Mundo -> vista. La base de una cámara es ortonormal, así que la inversa es la transpuesta.
	var sun_view: Vector3 = cam_transform.basis.inverse() * sun_dir

	# La cámara mira a -Z: con z >= 0 el sol está detrás y la proyección lo devolvería ESPEJADO
	# dentro de la pantalla, o sea rayos saliendo del sitio equivocado.
	if sun_view.z >= -0.0001:
		return Vector3(0.5, 0.5, 0.0)

	var clip: Vector4 = projection * Vector4(sun_view.x, sun_view.y, sun_view.z, 0.0)
	if absf(clip.w) < 0.0001:
		return Vector3(0.5, 0.5, 0.0)

	# Misma convención de uv que el compute (ndc * 0.5 + 0.5, fila 0 arriba). El clamp es una red
	# contra el sol casi tangente al plano de cámara, y por eso deja tanto sitio fuera de pantalla:
	# a ángulos medios el sol cae a varios encuadres y de ahí sale la DIRECCIÓN de los shafts.
	var uv := Vector2(clip.x / clip.w, clip.y / clip.w) * 0.5 + Vector2(0.5, 0.5)
	uv.x = clampf(uv.x, -64.0, 65.0)
	uv.y = clampf(uv.y, -64.0, 65.0)

	# Fundido angular, no por cuánto se sale el sol de pantalla: medirlo en uv ata el efecto al FOV
	# y al aspecto, y dejaba los rayos muertos a pocos grados del borde.
	var forward := -cam_transform.basis.z
	var angle := acos(clampf(forward.dot(sun_dir), -1.0, 1.0))
	var t := clampf(angle / deg_to_rad(maxf(god_rays_max_angle, 1.0)), 0.0, 1.0)
	var visibility: float = pow(1.0 - t, maxf(god_rays_angle_falloff, 0.05))

	# Fundido bajo el horizonte, medido en el OBSERVADOR. El margen negativo deja que el atardecer,
	# cuando mejor lucen, llegue hasta un poco después de la puesta.
	var up := cam_origin - center
	if up.length_squared() > 0.000001:
		visibility *= smoothstep(-0.12, 0.02, up.normalized().dot(sun_dir))

	return Vector3(uv.x, uv.y, visibility)


func _append_vec4(array: PackedFloat32Array, value: Vector4) -> void:
	array.push_back(value.x)
	array.push_back(value.y)
	array.push_back(value.z)
	array.push_back(value.w)
