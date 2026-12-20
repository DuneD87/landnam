class_name WeatherParticlePreset
extends Resource

## Datos de un efecto de precipitación. El mismo WeatherParticles construye cualquiera desde un
## preset, así que lluvia/nieve/etc. son solo datos. rain()/snow() traen los valores por defecto.

@export_group("Emisión")
## Nº máximo de partículas; la intensidad del clima lo escala en caliente (amount_ratio).
@export var amount: int = 2000
@export var lifetime: float = 2.0
## Mitad-extensión de la caja de emisión (m), centrada en el jugador y orientada en radial.
@export var box_extents: Vector3 = Vector3(85.0, 85.0, 85.0)
## Desplazamiento de la caja hacia arriba (m): deja la mayor parte sobre la cabeza.
@export var volume_offset: float = 6.0

@export_group("Movimiento")
## Aceleración de caída hacia el centro del planeta (m/s²).
@export var gravity_strength: float = 20.0
@export var initial_velocity_min: float = 8.0
@export var initial_velocity_max: float = 12.0
## Apertura del chorro inicial (grados). 0 = vertical.
@export_range(0.0, 180.0) var spread: float = 4.0
## Frenado por aire. Alto en nieve (flota); ~0 en lluvia.
@export var damping_min: float = 0.0
@export var damping_max: float = 0.0
## Deriva por turbulencia. 0 = recta; >0 = vaivén de copo.
@export var turbulence_strength: float = 0.0
@export var turbulence_scale: float = 9.0

@export_group("Aspecto")
@export var mesh_size: Vector2 = Vector2(0.5, 0.5)
@export var scale_min: float = 0.8
@export var scale_max: float = 1.2
@export var color: Color = Color(1.0, 1.0, 1.0, 0.85)
## Si es null, se genera un punto suave radial por código.
@export var texture: Texture2D

@export_group("Raya")
## Lluvia: el quad se alinea con la velocidad y se dibuja como una raya (ver weather_particle.gdshader).
## Sin esto, billboard a cámara con [texture] (nieve).
@export var streak: bool = false
## Ancho y largo de la raya (m) a escala 1; la escala por partícula los multiplica.
@export var streak_width: float = 0.006
@export var streak_length: float = 0.5
## La raya nunca baja de este ancho en pantalla: lo que ensancha lo devuelve en transparencia.
@export var min_pixel_width: float = 1.2
## Fracción de gotas gordas (más anchas, largas y opacas).
@export_range(0.0, 1.0) var big_fraction: float = 0.18

@export_group("Copo")
## Nieve: el quad mira a la cámara y dibuja una celda del atlas de copos (texture, 4 x 2 celdas) que
## elige el shader por partícula, con su tamaño, giro y desenfoque de cerca.
@export var flake: bool = false
## Vueltas por segundo (máximas) que da un copo sobre sí mismo.
@export var spin_speed: float = 0.35
## Cuánto se estira el copo a lo largo de su caída por cada m/s de viento (desenfoque de movimiento
## en la ventisca) y el tope de ese estirón.
@export var wind_stretch: float = 0.12
@export var max_stretch: float = 2.2
## Fundido de entrada y de salida (fracción de la vida): sin él los copos, que viven segundos,
## aparecen y desaparecen de golpe en medio del aire.
@export var life_fade: Vector2 = Vector2.ZERO

@export_group("Techo")
## Franja (m) por encima del techo de la rejilla de oclusión en la que la partícula también se oculta.
## Al aire libre ese "techo" es el propio suelo: con 4 m la lluvia (rápida) apenas lo nota, pero los
## copos, que bajan a 1 m/s, morían a 4-6 m del suelo y cerca de la cámara no se veía nevar.
@export var occ_margin: float = 4.0

@export_group("Viento y luz")
## Fracción de la velocidad del viento que arrastra cada partícula de lado. 0 = cae recta.
@export var wind_influence: float = 0.0
## Tope (m/s) del arrastre lateral, para que un vendaval no tumbe la lluvia del todo.
@export var wind_max: float = 12.0
## Brillo de más a contraluz del sol (0 = nada).
@export var backlight: float = 0.0


static func rain() -> WeatherParticlePreset:
	var p := WeatherParticlePreset.new()
	p.amount = 18000
	p.lifetime = 1.3
	p.box_extents = Vector3(20.0, 10.0, 20.0)
	p.volume_offset = 10.0
	p.gravity_strength = 22.0
	p.initial_velocity_min = 13.0
	p.initial_velocity_max = 17.0
	p.spread = 4.0
	p.mesh_size = Vector2.ONE
	p.scale_min = 0.8
	p.scale_max = 1.25
	p.color = Color(0.74, 0.8, 0.9, 0.55)
	p.streak = true
	p.streak_width = 0.006
	p.streak_length = 0.55
	p.min_pixel_width = 1.2
	p.big_fraction = 0.18
	p.wind_influence = 0.5
	p.wind_max = 12.0
	p.backlight = 1.6
	return p


## Nieve: los copos caen a su velocidad límite (~1 m/s, sin gravedad ni frenado: velocidad constante)
## y el viento los arrastra casi enteros. La turbulencia les da el vaivén.
static func snow() -> WeatherParticlePreset:
	var p := WeatherParticlePreset.new()
	# Caja pequeña y vida corta: con viento la caja se corre a barlovento media deriva y los copos la
	# cruzan; cuanto más larga la vida, más se reparten a lo largo del viento y menos se ven cerca.
	p.amount = 40000
	p.lifetime = 2.5
	p.box_extents = Vector3(12.0, 8.0, 12.0)
	p.volume_offset = 8.0
	p.gravity_strength = 0.0
	p.initial_velocity_min = 0.7
	p.initial_velocity_max = 1.7
	p.spread = 18.0
	p.turbulence_strength = 6.0
	p.turbulence_scale = 9.0
	# Quad de 1 m: la escala es el lado del copo en metros (el shader la multiplica por el de su tamaño:
	# polvo ×0,55, copo ×1, grumo gordo ×1,7). Copos reales: de unos milímetros a 2-3 cm los grumos.
	p.mesh_size = Vector2.ONE
	p.scale_min = 0.022
	p.scale_max = 0.036
	p.color = Color(1.0, 1.0, 1.0, 0.95)
	p.flake = true
	# Hasta el suelo: el techo ya va dilatado (el más alto de las celdas vecinas).
	p.occ_margin = -0.3
	p.spin_speed = 0.35
	p.wind_stretch = 0.12
	p.max_stretch = 2.2
	p.life_fade = Vector2(0.12, 0.15)
	p.min_pixel_width = 1.5
	p.wind_influence = 0.85
	p.wind_max = 16.0
	p.backlight = 0.6
	return p
