shader_type spatial;
render_mode blend_mix;
#include "res://shaders/terrain/terrain_utils.gdshaderinc"
#include "res://shaders/terrain/virtual_texturing.gdshaderinc"
#include "res://shaders/lib/climate.gdshaderinc"
#include "res://shaders/lib/regions.gdshaderinc"
#include "res://shaders/lib/stone_planes.gdshaderinc"
#include "res://shaders/lib/season.gdshaderinc"
#include "res://shaders/lib/toon_light.gdshaderinc"
#include "res://shaders/lib/rain.gdshaderinc"

// Escala en 1/metros: 0.006 => manchas de ~170 m, que es lo que rompe una ladera entera.
// Estaba en 0.15 (rasgos de ~7 m): a distancia se promediaba a cero y de cerca solo
// anadia ruido por pixel.
uniform float macro_variation_scale : hint_range(0.0, 0.03) = 0.006;
uniform float macro_variation_strength : hint_range(0.0, 0.5) = 0.18;
uniform float macro_variation_contrast : hint_range(0.5, 3.0) = 1.4;

uniform bool painted_ground = false;
uniform bool detail_blend_enabled = true;
uniform float detail_scale_multiplier : hint_range(2.0, 16.0) = 5.7;  // primo o irracional, NO 4.0 ni 8.0
uniform float detail_blend_weight : hint_range(0.0, 1.0) = 0.5;
// El detalle repite cada ~35 cm: más allá de unas decenas de metros el mip ya lo ha promediado a
// 1.0 y solo cuesta lecturas. Se apaga entre estas distancias (m) y deja de muestrearse.
uniform float detail_fade_start = 25.0;
uniform float detail_fade_end = 50.0;

// Capa lejana: la misma textura a una escala ~6 veces mayor (repite cada ~12.6 m con
// texture_scale = 0.5) modula el brillo de la muestra base. De lejos esa ya es su color
// medio por el mip y el suelo se leía como un color liso; esta capa es la que pone manchas y
// estructura ahí. De cerca pesa poco y solo rompe la repetición de 2 m. Ratio no múltiplo del
// detalle ni de 1/2, o los patrones se alinean.
uniform float far_scale_ratio : hint_range(0.05, 0.5) = 0.159;
uniform float far_blend_near : hint_range(0.0, 1.0) = 0.25;
uniform float far_blend_far : hint_range(0.0, 1.0) = 0.9;
uniform float far_fade_start = 10.0;
uniform float far_fade_end = 80.0;

uniform int u_transition_mask;
uniform float radius = 5000.0;
uniform vec3 center;
// Origen flotante: desplazamiento global del mundo (igual para todos los bloques y
// planetas). 'center' es CANÓNICO fijo (set una vez); el centro real desplazado es
// (center - u_world_offset). Necesario porque el material del terreno se copia por
// bloque y un set_shader_parameter no actualizaría los bloques ya mallados.
global uniform vec3 u_world_offset;
uniform float water_radius = 29960;
uniform int has_water = 0;
// Orilla mojada: hasta esta altura sobre el nivel del mar (m) el suelo queda oscurecido y liso, como
// la arena que la ola acaba de dejar. 0 = sin franja. shore_wet_darkening = cuánto albedo conserva.
uniform float shore_wet_height : hint_range(0.0, 3.0, 0.05) = 0.6;
uniform float shore_wet_darkening : hint_range(0.3, 1.0, 0.01) = 0.66;
// Lluvia (rain_wetness, rain_intensity: ver shaders/lib/rain.gdshaderinc). El suelo al aire libre se
// oscurece y se alisa al mojarse: lo áspero oscurece hasta wet_dark_rough, lo liso hasta wet_dark_smooth.
uniform float wet_dark_rough : hint_range(0.3, 1.0, 0.01) = 0.58;
uniform float wet_dark_smooth : hint_range(0.3, 1.0, 0.01) = 0.86;
// Brillo especular de más (luz directa) en lo mojado y en los charcos.
uniform float wet_specular_boost : hint_range(1.0, 12.0) = 5.0;
// Charcos: en los rellanos (coseno de la pendiente entre start y full), en manchas de ruido de
// ~1/puddle_scale m que crecen con la humedad hasta cubrir puddle_coverage del ruido; las sendas y
// calles los juntan más (puddle_trail_bonus). Hasta puddle_distance m de la cámara.
uniform float puddle_scale = 0.18;
uniform float puddle_coverage : hint_range(0.0, 1.0) = 0.45;
uniform float puddle_slope_start : hint_range(0.9, 1.0, 0.001) = 0.975;
uniform float puddle_slope_full : hint_range(0.9, 1.0, 0.001) = 0.993;
uniform float puddle_trail_bonus : hint_range(0.0, 1.0) = 0.25;
uniform float puddle_distance = 180.0;
uniform float puddle_ripple_strength : hint_range(0.0, 2.0) = 0.5;
#define MAX_TEXTURES 8
#define MAX_BIOMES 8 // máximo seguro (ajustable si necesitas más)
#define MAX_HEIGHTS 24
#define MAX_LATITUDE_RANGES 9
uniform sampler2D textures[MAX_TEXTURES]: source_color;
uniform sampler2D normal_textures[MAX_TEXTURES];
uniform sampler2D roughness_textures[MAX_TEXTURES];
uniform sampler2D ao_textures[MAX_TEXTURES];
uniform sampler2D height_textures[MAX_TEXTURES];
// Con packed_materials, height_textures y slope_height_texture contienen R=roughness,
// G=AO, B=height. Se reutilizan los samplers para no añadir ocho más al material.
uniform bool packed_materials = false;
uniform bool albedo_means_ready = false;
uniform float texture_mean_luma[MAX_TEXTURES];
uniform float slope_mean_luma = 0.5;

// Calibración del albedo por textura (planet.gd lo rellena siempre, desde "texture_albedo" del
// JSON): xyz = multiplicador lineal, w = saturación. Las texturas vienen de fuentes distintas y su
// albedo medio va de 0.025 a 0.36; sin esto unas salían casi negras al lado de otras.
uniform vec4 texture_albedo_adjust[MAX_TEXTURES];
uniform vec4 slope_albedo_adjust = vec4(1.0);

uniform float max_heights[MAX_HEIGHTS]; // 3 alturas por bioma
uniform int biome_count = 6;
uniform int textures_per_biome = 3;
uniform float biome_latitude_ranges[MAX_LATITUDE_RANGES]; // n+1 rangos para n biomas
uniform int biome_texture_indices[MAX_HEIGHTS];   // índices por bioma
uniform int biome_noise_enabled[MAX_BIOMES];
uniform int biome_noise_source_texture_indices[MAX_BIOMES];
uniform int biome_noise_target_texture_indices[MAX_BIOMES];
uniform float biome_noise_scales[MAX_BIOMES];
uniform float biome_noise_thresholds[MAX_BIOMES];
uniform float biome_noise_smoothness[MAX_BIOMES];
uniform float biome_noise_seeds[MAX_BIOMES];
uniform int biome_noise_invert[MAX_BIOMES];
uniform float biome_noise_abs_latitude_mins[MAX_BIOMES];
uniform float biome_noise_abs_latitude_maxs[MAX_BIOMES];
uniform float biome_noise_latitude_smoothness[MAX_BIOMES];
uniform sampler2D slope_texture;
uniform sampler2D slope_normal_texture;
uniform sampler2D slope_roughness_texture;
uniform sampler2D slope_height_texture;
uniform sampler2D slope_ao_texture;
uniform float slope_threshold = 0.5;
uniform float slope_smoothness = 0.5;

// Mezcla por height map en el contacto pendiente<->bioma. 0 = degradado lineal por angulo
// (comportamiento anterior). Con >0 la roca gana donde su height map sobresale y pierde en
// los huecos, asi que el borde se interdigita en vez de ser un aerografo.
// sharpness: pequeno = contacto duro, grande = difuso.
uniform float slope_height_blend_strength : hint_range(0.0, 1.0) = 0.0;
uniform float slope_height_blend_sharpness : hint_range(0.02, 1.0) = 0.2;
// Ruptura de la isolinea de pendiente: perturba el angulo con ruido world-space antes del
// smoothstep. Sin esto el contacto roca<->bioma es una cinta a pendiente constante que
// rodea el cerro, que es lo que se lee como "pintado". La perturbacion va ventaneada a la
// zona de contacto, asi que llanuras y cortados quedan intactos. 0 = comportamiento anterior.
uniform float slope_breakup_scale : hint_range(0.0, 0.2) = 0.025;
uniform float slope_breakup_strength : hint_range(0.0, 0.5) = 0.0;
// Comprime el eje gravitatorio en la entrada del ruido: manchas alargadas ladera abajo,
// como suelo lavado por el agua. 1 = isotropo.
uniform float slope_breakup_anisotropy : hint_range(1.0, 6.0) = 2.5;
// Estratos: el umbral de roca sube y baja en bandas horizontales de altitud, asi que la
// roca sale en repisas continuas con una causa legible en vez de motas repartidas por la
// ladera. thickness = metros por banda; warp ondula las bandas para que no sean anillos
// perfectos alrededor del planeta. 0 = off.
uniform float slope_strata_thickness : hint_range(2.0, 120.0) = 18.0;
uniform float slope_strata_strength : hint_range(0.0, 0.4) = 0.0;
uniform float slope_strata_warp : hint_range(0.0, 1.0) = 0.35;
// Pendiente a distancia. El height blend y la rotura fina dibujan un borde de pocos metros; desde
// lejos eso es subpíxel y el contacto se queda en una raya dura de 1-2 píxeles que además
// parpadea. Según los metros que cubre un píxel se apagan y la transición se ensancha, así que un
// escalón lejano tiñe la ladera en vez de rayarla. Metros por píxel donde empieza y acaba.
uniform float slope_far_footprint_start = 0.1;
uniform float slope_far_footprint_end = 0.8;
// Cuánto se ensancha la transición (slope_smoothness) a distancia: 1.5 = 2.5 veces más ancha.
uniform float slope_far_widen : hint_range(0.0, 4.0) = 1.5;
// 0=off, 1=mascara de pendiente (rojo=slope puro), 2=angulo crudo en grados/90,
// 3=roughness final. Para tunear slope_threshold/smoothness viendo lo que decide.
uniform int debug_slope_view : hint_range(0, 3) = 0;
// Vista del factor de brillo que aplica el detail blend, sin luz: gris medio = neutro (1.0),
// mas oscuro = oscurece la textura, mas claro = la aclara. Para tunear detail_blend_weight.
uniform bool debug_detail_blend_view = false;
uniform float transition_smoothness = 0.5;
// Recorte de los materiales que casi no pesan (ver 4b en fragment): parte del reparto por debajo de
// la cual un material no se muestrea (start) y a partir de la que pesa entero (end). end = 0: sin
// recorte. Solo de cerca: se apaga cuando el píxel cubre de material_cut_footprint_start a _end (m).
uniform float material_cut_start : hint_range(0.0, 0.1) = 0.07;
uniform float material_cut_end : hint_range(0.0, 0.12) = 0.12;
uniform float material_cut_footprint_start = 0.05;
uniform float material_cut_footprint_end = 0.15;

uniform float biome_transition_smoothness = 1.0;
// Vibración de las bandas de altura con ruido de ~2 m (metros de altura). Apagada: ±1 m sobre
// transiciones de 2 × transition_smoothness (20 m en la Tierra) no se ve, de lejos solo parpadea y
// costaba un fbm entero por píxel. La rotura de las bandas la pone height_transition_noise_*.
uniform float noise_strength = 0.0;
uniform float noise_scale = 0.5;
uniform float height_transition_noise_scale : hint_range(0.0, 0.2) = 0.035;
uniform float height_transition_noise_strength : hint_range(0.0, 200.0) = 35.0;
uniform float height_blend_strength : hint_range(0.0, 1.0) = 0.45;
uniform float height_blend_contrast : hint_range(0.25, 4.0) = 1.8;
uniform float texture_scale = 0.5;
uniform float normal_strength : hint_range(0.0, 4.0) = 1.0;

uniform bool parallax_enabled = false;
uniform float parallax_strength : hint_range(0.0, 3.0) = 0.09;
uniform float parallax_height_center : hint_range(0.0, 1.0) = 0.5;
uniform float parallax_height_contrast : hint_range(0.1, 4.0) = 1.0;
uniform float parallax_min_view_dot : hint_range(0.05, 0.75) = 0.28;
uniform float parallax_max_distance = 10.0;
uniform float parallax_fade_start = 5.0;

uniform float direct_ao_strength : hint_range(0.0, 1.0) = 0.35;
// AO de las texturas sobre el ambiente de cielo. Con el ambiente plano de antes (0.05) daba igual;
// ahora que el cielo rellena las sombras, sin esto las grietas y rincones quedan planos.
uniform float ambient_ao_strength : hint_range(0.0, 1.0) = 0.85;
uniform float specular_ao_strength : hint_range(0.0, 1.0) = 0.65;
uniform float terrain_specular_strength : hint_range(0.0, 1.0) = 0.12;
uniform float water_light_depth = 1000.0;
uniform float planet_shadow_softness : hint_range(0.0, 0.2) = 0.015;
uniform float specular_aa_strength : hint_range(0.0, 4.0) = 4.0;

uniform float sun_shadow_opacity : hint_range(0.0, 1.0) = 0.7;

// --- Profundidad bajo tierra (scripts/planet/underground_depth.gd) ---
// Metros de roca sobre cada vértice contra la superficie sin cuevas: valles y cumbres valen 0, solo
// lo que vació una cueva queda por debajo. La escribe el generador como el peso de la capa
// UNDERGROUND_DEPTH_LAYER (CUSTOM1, como las menas), codificada en raíz cuadrada sobre el rango.
// El cielo no llega dentro de la roca: con ella caen el ambiente y sus reflejos.
#define UNDERGROUND_DEPTH_LAYER 15
const float UNDERGROUND_DEPTH_RANGE = 64.0;
// Profundidad (m) donde el ambiente de cielo empieza a caer y donde ya no llega nada.
uniform float underground_dark_start : hint_range(0.0, 64.0) = 3.0;
uniform float underground_dark_end : hint_range(0.0, 64.0) = 16.0;
// Ambiente que queda en lo más hondo. 0 = negro: solo alumbran las antorchas.
uniform float underground_min_ambient : hint_range(0.0, 1.0) = 0.0;
// Distancia del primer anillo de LOD del VoxelLodTerrain (la pone Planet): con ella se estima el
// tamaño del vóxel a cada distancia.
uniform float underground_lod_distance = 32.0;
// Depuración: la profundidad leída, emisiva (verde = cielo abierto, rojo = underground_dark_end o más).
uniform int debug_underground_view : hint_range(0, 1) = 0;
varying float v_underground_depth;
varying vec2 v_regions;
varying float v_vent;
varying vec4 v_lava_local;
#include "res://shaders/volcano/lava_channels.gdshaderinc"

// --- Nieve y hielo del clima frío (climate.gdshaderinc) ---
// La nieve NO es una banda de textura por latitud: la decide el campo de frío del planeta
// (latitud + altitud + ruido), el mismo con el que crecen la taiga y la tundra y se hiela el mar.
// Cubre primero los huecos del suelo (height blend), resbala de las pendientes y en el casquete
// las laderas que no la sostienen enseñan hielo glaciar. La nevada del clima (climate_fresh_snow)
// baja la cota. Solo en planetas con "climate_settings" (Planet.setup_shader_parameters).
uniform bool climate_enabled = false;
// Estaciones (season.gdshaderinc): cuánto sigue cada textura a la pradera (0 nada, 1 entera): se
// agosta en otoño, queda parda en invierno y está tierna en primavera, como la hierba que crece
// encima, que termina a 130 m. "meadow_textures" en "climate_settings.terrain" del JSON.
uniform float texture_meadow[MAX_TEXTURES];
uniform int snow_texture_index = 2;
// Hielo glaciar de las laderas del casquete. -1 = roca, como sin clima.
uniform int glacier_texture_index = -1;
// Pendiente (1 - cos) a partir de la que la nieve resbala, templada y en el casquete.
uniform float snow_slope_limit : hint_range(0.0, 1.0) = 0.3;
uniform float snow_slope_limit_glacier : hint_range(0.0, 1.0) = 0.46;
uniform float snow_slope_softness : hint_range(0.01, 0.4) = 0.10;
// Rotura del borde de la nieve en manchas (grados de frío que suma el ruido) y su escala.
uniform float snow_patch_strength : hint_range(0.0, 20.0) = 7.0;
uniform float snow_patch_scale : hint_range(0.001, 0.2) = 0.03;
// Contacto nieve/suelo por height map: la nieve rellena los huecos primero.
uniform float snow_height_blend : hint_range(0.0, 1.0) = 0.6;
uniform float snow_height_sharpness : hint_range(0.02, 1.0) = 0.18;
uniform vec3 snow_tint : source_color = vec3(0.94, 0.96, 0.99);
// Luminancia media (lineal) de la textura de nieve, para quedarse solo con su relieve.
uniform float snow_texture_mean_luma = 0.49;
uniform float snow_detail_strength : hint_range(0.0, 1.0) = 0.55;
// Destellos de los cristales de nieve al sol (fracción de celdas de ~15 cm que brillan).
uniform float snow_sparkle_density : hint_range(0.0, 0.2) = 0.035;
uniform float snow_sparkle_strength : hint_range(0.0, 40.0) = 14.0;
uniform float snow_sparkle_distance = 45.0;
// Depuración: 1 = cobertura del clima (R), sujeción por pendiente (G), nieve final (B).
uniform int debug_snow_view : hint_range(0, 1) = 0;

varying vec3 world_pos;
varying float height;
varying float v_fragment_ao;
// Máscara de destellos de la nieve, de fragment() a light().
varying float v_snow_sparkle;
// Lo mojado del píxel (0..1, los charcos a 1): sube el brillo del sol en light().
varying float v_wet;
varying vec3 v_planet_up_view;
global uniform vec3 sky_sun_direction;
varying float v_surface_radius;

varying vec3 v_normal_model;
varying vec3 v_vertex_pos_model;
varying float v_caustics;

// Datos de texturing 4-blend del mesher (CUSTOM1): 4 índices + 4 pesos por vértice.
// El ore lo escribe el VoxelGraph (nodos Spots3D -> OutputWeight); aquí solo lo leemos.
varying vec4 v_ore_indices;
varying vec4 v_ore_weights;

#define MAX_ORE_TYPES 8
uniform int ore_count = 0;
uniform sampler2D ore_albedo_textures[MAX_ORE_TYPES] : source_color;
uniform sampler2D ore_normal_textures[MAX_ORE_TYPES];
uniform sampler2D ore_roughness_textures[MAX_ORE_TYPES];

// Sendas (TrailGenerator.TRAIL_LAYER): la capa de peso del vóxel que dice cuánto es senda, y el
// material de la tierra pisada (un índice de textures[], con su calibración). -1 = sin sendas.
#define TRAIL_LAYER 14
uniform int trail_texture_index = -1;
uniform vec4 trail_albedo_adjust = vec4(1.0);
// A partir de aquí la malla ya no resuelve una senda de 4 m (LOD 2: un vóxel cada 4 m): la de la malla
// se apaga y entra la de lejos, por píxel (trail_far.gdshaderinc), hasta trail_far_max_distance.
uniform float trail_fade_start = 70.0;
uniform float trail_fade_end = 130.0;
uniform float trail_far_max_distance = 1500.0;
// La senda de lejos con el ancho y el borde del grafo (trail_settings: half_width, edge_softness,
// width_variation, edge_noise_period); el ruido del borde no es el mismo, pero de lejos no se nota.
uniform float trail_half_width = 1.2;
uniform float trail_edge_softness = 0.35;
uniform float trail_width_variation = 0.3;
uniform float trail_edge_noise_period = 30.0;
// Contacto de la senda con el suelo de alrededor por la altura de los materiales, como la nieve: en el
// borde la tierra entra primero por los huecos del suelo y lo alto del suelo asoma en la senda.
// Cuánto pesa ese contacto frente al peso liso, y lo nítido que es.
uniform float trail_edge_blend : hint_range(0.0, 1.0) = 0.7;
uniform float trail_edge_sharpness : hint_range(0.02, 1.0) = 0.25;
// Con nieve la senda sigue ahí, nevada y pisada: le quita esta parte de la nieve (la tierra asoma
// primero por las rodadas, con el contacto por altura de 8.5) y lo que queda va de este tinte.
uniform float trail_snow_clear : hint_range(0.0, 1.0) = 0.5;
uniform vec3 trail_snow_tint : source_color = vec3(0.86, 0.84, 0.81);
#include "res://shaders/terrain/trail_far.gdshaderinc"
#include "res://shaders/lib/settlement_streets.gdshaderinc"
#include "res://shaders/lib/farmland.gdshaderinc"
// La tierra arada (farmland.gdshaderinc): el color del hondo de los surcos y el de los caballones
// (lineal), lo que la oscurece regada y cuánto se marcan los surcos en la normal.
uniform vec3 farmland_furrow_color = vec3(0.075, 0.052, 0.034);
uniform vec3 farmland_ridge_color = vec3(0.165, 0.118, 0.078);
uniform float farmland_wet_darkening : hint_range(0.0, 1.0) = 0.35;
uniform float farmland_furrow_relief : hint_range(0.0, 1.0) = 0.3;
// Los surcos se funden en tierra lisa cuando el píxel cubre de esto a esto (m): van cada medio metro
// y, más finos que el píxel, el dibujo se pliega en ondas grandes (muaré).
uniform float farmland_furrow_fade_start = 0.04;
uniform float farmland_furrow_fade_end = 0.14;

vec4 decode_8bit_vec4(float v) {
	uint i = floatBitsToUint(v);
	return vec4(
		float(i & uint(0xff)),
		float((i >> uint(8)) & uint(0xff)),
		float((i >> uint(16)) & uint(0xff)),
		float((i >> uint(24)) & uint(0xff)));
}

// Gate por latitud absoluta (grados) del override de ruido de un bioma.
float biome_noise_lat_gate(int b, float latitude) {
    float abs_lat = abs(latitude);
    float s = max(biome_noise_latitude_smoothness[b], 0.0001);
    return smoothstep(biome_noise_abs_latitude_mins[b] - s, biome_noise_abs_latitude_mins[b] + s, abs_lat)
         * (1.0 - smoothstep(biome_noise_abs_latitude_maxs[b] - s, biome_noise_abs_latitude_maxs[b] + s, abs_lat));
}

// Mascara del override: replica el ruido ridged del grafo de densidad de vegetacion
// (ZN_FastNoiseLite, 6 octavas, lacunarity 6, gain 0.1) para pintar tierra donde ese mismo
// ruido deja el terreno sin plantas. 1 = textura de destino, 0 = textura de origen.
// Solo las 3 primeras octavas: con gain 0.1 la 4.ª ya pesa 0.001 y mueve el borde menos de lo
// que se ve, pero cada una es un simplex 3D completo por fragmento.
float biome_noise_mask(vec3 planet_pos, int b) {
    int biome_seed = int(round(biome_noise_seeds[b]));
    float base_scale = biome_noise_scales[b]; // 1/period del nodo FastNoise3D del grafo
    float n      = 0.0;
    float amp    = 1.0;
    float fscale = base_scale;
    float norm   = 0.0;
    for (int o = 0; o < 3; o++) {
        float v = abs(fast_noise_lite_open_simplex2_3d(planet_pos, fscale, biome_seed + o));
        n      += (v * -2.0 + 1.0) * amp;
        norm   += amp;
        amp    *= 0.1;
        fscale *= 6.0;
    }
    n = (n / norm) * 0.5 + 0.5; // [0,1]

    float t = biome_noise_thresholds[b];
    float s = max(biome_noise_smoothness[b], 0.0001);
    float mask = smoothstep(t - s, t + s, n);
    if (biome_noise_invert[b] != 0) {
        mask = 1.0 - mask;
    }
    return mask;
}

vec3 adjust_albedo(vec3 c, vec4 adjust) {
    float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
    return mix(vec3(luma), c, adjust.w) * adjust.xyz;
}

// Conserva las siluetas del dibujo y agrupa el grano en tres valores de color.
// La variación de la capa lejana desplaza el borde entre luces y sombras.
vec3 paint_albedo(vec3 c, float mean_luma, float broad) {
    float value = dot(c, vec3(0.2126, 0.7152, 0.0722)) / max(mean_luma, 0.002);
    float mark = 0.33 * (value - 1.0) + (broad - 1.0);
    float shade = 1.0 - smoothstep(-0.131, -0.056, mark);
    float sun = smoothstep(0.06, 0.14, mark);
    vec3 base = c * mix(1.0, 1.0 / clamp(value, 0.45, 2.8), 0.78);
    return base * (vec3(1.0) - shade * vec3(0.29, 0.20, 0.10) + sun * vec3(0.24, 0.18, 0.08));
}

// Albedo de un material en triplanar (la roca de pendiente): muestra de-tilada, detalle de cerca,
// capa lejana y calibración. detail_factor devuelve el factor del detalle solo.
vec3 material_albedo(sampler2D tex, float mean_luma, vec4 adjust, TriplanarUVs uvs, vec3 axis, NotileFrame nt,
        TriplanarUVs detail_uvs, float detail_w, TriplanarUVs far_uvs, float far_w,
        out float detail_factor) {
    vec3 c = triplanar_sample_nt(tex, uvs, axis, nt);
    // Compatibilidad con ShaderMaterials creados fuera de Planet.setup_shader_parameters.
    if (!albedo_means_ready) {
        mean_luma = dot(textureLod(tex, vec2(0.5), 20.0).rgb, vec3(0.2126, 0.7152, 0.0722));
    }
    detail_factor = 1.0;
    if (detail_w > 0.001) {
        detail_factor = layer_blend_factor(mean_luma, triplanar_sample_nt(tex, detail_uvs, axis, nt), detail_w);
    }
    float far_factor = 1.0;
    if (far_w > 0.001) {
        // El sampler de pendiente entrega sRGB crudo. Aproximamos su valor lineal
        // para comparar las dos escalas con la luminancia media del material.
        vec3 broad = triplanar_sample_plain(tex, far_uvs, axis);
        far_factor = layer_blend_factor(mean_luma, painted_ground ? broad * broad : broad, far_w);
    }
    if (painted_ground) {
        return adjust_albedo(paint_albedo(c * c, mean_luma, far_factor), adjust);
    }
    return adjust_albedo(c, adjust) * (detail_factor * far_factor);
}

// Un material del suelo entero, en la proyección cenital (ground_frame en terrain_utils): parallax,
// mapas (R = roughness, G = AO, B = altura), albedo con su detalle y su capa lejana, y normal en
// mundo. Una lectura por textura y capa donde el triplanar hacía tres. Los JSON antiguos conservan
// sus mapas independientes.
struct GroundSample {
    vec3 albedo;
    vec3 normal;
    float tightness;
    vec3 maps;
    float detail_factor; // el factor del detalle solo (debug)
};

GroundSample ground_material_sample(
        sampler2D tex, sampler2D normal_tex, sampler2D height_tex, sampler2D rough_tex, sampler2D ao_tex,
        float mean_luma, vec4 adjust, GroundFrame f, vec3 surface_normal, vec3 view_world,
        float parallax_height, bool need_height, float detail_w, float far_w) {
    GroundSample s;
    vec2 uv = f.uv;
    if (parallax_height > 0.00001) {
        uv -= ground_parallax_offset(
            height_tex, packed_materials ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0), f,
            surface_normal, view_world, texture_scale, parallax_height,
            parallax_height_center, parallax_height_contrast, parallax_min_view_dot);
    }
    if (packed_materials) {
        s.maps = texture(height_tex, uv).rgb;
    } else {
        s.maps = vec3(texture(rough_tex, uv).r, texture(ao_tex, uv).r, need_height ? texture(height_tex, uv).r : 0.0);
    }
    vec3 c = notile_sample(tex, uv, f.np).rgb;
    // Compatibilidad con ShaderMaterials creados fuera de Planet.setup_shader_parameters.
    if (!albedo_means_ready) {
        mean_luma = dot(textureLod(tex, vec2(0.5), 20.0).rgb, vec3(0.2126, 0.7152, 0.0722));
    }
    s.detail_factor = 1.0;
    if (detail_w > 0.001) {
        s.detail_factor = layer_blend_factor(mean_luma, notile_sample(tex, f.uv_detail, f.np_detail).rgb, detail_w);
    }
    float far_factor = 1.0;
    if (far_w > 0.001) {
        far_factor = layer_blend_factor(mean_luma, texture(tex, f.uv_far).rgb, far_w);
    }
    s.albedo = painted_ground ? adjust_albedo(paint_albedo(c, mean_luma, far_factor), adjust)
        : adjust_albedo(c, adjust) * (s.detail_factor * far_factor);
    vec4 n = ground_normal_world(normal_tex, uv, f, surface_normal);
    s.normal = n.xyz;
    s.tightness = n.w;
    return s;
}

void vertex() {
	v_vertex_pos_model = VERTEX; // posición original antes de transvoxel — el atlas fue bakeado con estas coords
	VERTEX = get_transvoxel_position(VERTEX, CUSTOM0, u_transition_mask);
	v_normal_model = NORMAL;

	// INDICES crudos (0..15 por slot); WEIGHTS normalizados a [0,1].
	v_ore_indices = decode_8bit_vec4(CUSTOM1.x);
	v_ore_weights = decode_8bit_vec4(CUSTOM1.y) / 255.0;

	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	height = length(world_pos - (center - u_world_offset)) - radius;
	v_regions = region_weights(world_pos - (center - u_world_offset), height);
	v_vent = 0.0;
	v_lava_local = vec4(0.0);
	float closest_cone = 1.0;
	if (v_regions.y > 0.0) {
		vec3 surface = normalize(world_pos - (center - u_world_offset)) * radius;
		for (int i = 0; i < region_counts.y; i++) {
			vec4 focus = volcanic_centres[i];
			float d = distance(surface, focus.xyz) / focus.w;
			if (d < closest_cone) {
				closest_cone = d;
				vec3 axis = normalize(focus.xyz);
				vec3 east = cross(vec3(0,1,0), axis);
				east = length(east) > 0.000001 ? normalize(east) : vec3(1,0,0);
				v_lava_local = vec4(dot(surface, east), dot(surface, cross(east, axis)), focus.w * cone_fraction, float(i));
			}
			v_vent = max(v_vent, 1.0 - smoothstep(0.06, 0.22, d));
		}
	}

	// Profundidad bajo tierra. El nivel de 4 bits llega ×16 en los 8 bits del peso: el 15 (todo el
	// rango) es 240/255. El mallador interpola el peso por la arista entre el vóxel de dentro y el de
	// fuera, así que una ladera queda con una profundidad falsa de hasta ~1/4 de vóxel: nada a LOD 0,
	// metros en los lejanos. Se descuenta con el vóxel que toca a esta distancia (entre d/L y 2d/L);
	// MODEL_MATRIX no lo dice, porque el mallador ya escala los vértices de cada LOD.
	float depth_w = 0.0;
	for (int slot = 0; slot < 4; slot++) {
		depth_w = int(v_ore_indices[slot] + 0.5) == UNDERGROUND_DEPTH_LAYER ? v_ore_weights[slot] : depth_w;
	}
	float depth_s = clamp(depth_w * (255.0 / 240.0), 0.0, 1.0);
	float voxel_size = max(1.0, 2.0 * length(CAMERA_POSITION_WORLD - world_pos) / max(underground_lod_distance, 1.0));
	v_underground_depth = max(depth_s * depth_s * UNDERGROUND_DEPTH_RANGE - 0.25 * voxel_size, 0.0);
}

void fragment() {
#ifdef LOD_FADE_ENABLED
    // 0) Fundido de LOD: el bloque que se va y el que llega se reparten los pixeles con
    // un patron ordenado, asi que el salto de LOD se difumina en vez de aparecer de golpe.
    // Va lo primero para no muestrear texturas de un pixel que se descarta.
    if (debug_lod_fade == 0 && lod_fade_discards(FRAGCOORD.xy)) {
        discard;
    }
#endif

    // 1) Normal del voxel (detail normal map del atlas, con fallback a geometría)
    vec3 normal_model = safe_normalize(v_normal_model, vec3(0.0, 1.0, 0.0));
    get_voxel_normal_view_model(
        v_vertex_pos_model, NORMAL,
        VIEW_MATRIX * MODEL_MATRIX,
        v_normal_model, normal_model
    );
    normal_model = safe_normalize(normal_model, v_normal_model);
    vec3 normal_world = safe_normalize((MODEL_MATRIX * vec4(normal_model, 0.0)).xyz, vec3(0.0, 1.0, 0.0));
    vec3 planet_pos = world_pos - (center - u_world_offset);
	float distance_to_center = length(planet_pos);
    float underwater = (has_water != 0 && distance_to_center < water_radius) ? 1.0 : 0.0;
    vec3 planet_up = safe_normalize(planet_pos, normal_world);
    v_planet_up_view = safe_normalize((VIEW_MATRIX * vec4(planet_up, 0.0)).xyz, NORMAL);
    v_surface_radius = max(radius + height, radius + 0.001);

    // Distancia compartida por parallax, detalle, capa lejana y destellos.
    vec3 camera_delta = CAMERA_POSITION_WORLD - world_pos;
    float view_dist = length(camera_delta);

    // 2) Parallax opcional. Si esta apagado, no se muestrean height maps para desplazar UVs.
    bool use_parallax = parallax_enabled && parallax_strength > 0.0001 && underwater < 0.5;
    vec3 view_world = normal_world;
    float effective_height = 0.0;
    if (use_parallax) {
        view_world = safe_normalize(camera_delta, normal_world);
        float parallax_fade = 1.0 - smoothstep(parallax_fade_start, parallax_max_distance, view_dist);
        effective_height = parallax_strength * parallax_fade;
        use_parallax = effective_height > 0.00001;
    }

    // 2b) Lo que comparten todos los materiales: el reparto del anti-tiling (una vez por plano,
    // y aquí, fuera de ramas, porque lleva derivadas), las UV del detalle y de la capa lejana, y
    // cuánto pesa cada capa a esta distancia. El suelo (biomas, sendas, nieve) va en su proyección
    // cenital; la roca de pendiente, las menas y el hielo, que viven en paredes,
    // siguen en triplanar con los ejes del mundo.
    vec3 ground_origin = u_world_offset - center;
    GroundFrame gf = ground_frame(u_ground_frame_t, u_ground_frame_b, world_pos, ground_origin,
        texture_scale, detail_scale_multiplier, far_scale_ratio);
    // La senda y la nieve rehacen el marco en su rama con este 'detile' (lo único con derivadas) en vez
    // de mantener vivo gf hasta el final: eso subía el pico de registros (ground_frame_with).
    float gf_detile = gf.np.detile;
    float ground_parallax = use_parallax ? effective_height : 0.0;
    TriplanarUVs base_uvs = compute_triplanar_uvs(planet_pos, texture_scale);
    // Anti-tiling de lo triplanar: aquí solo lo que lleva derivadas. El reparto en regiones se hace
    // al primer uso (roca de pendiente o mena, con nt_ready): el suelo sin roca no lo paga.
    vec3 nt_detile = notile_detile3(planet_pos, texture_scale);
    NotileFrame nt;
    bool nt_ready = false;
    TriplanarUVs detail_uvs = compute_triplanar_uvs(planet_pos, texture_scale * detail_scale_multiplier);
    // El acabado pintado utiliza el albedo y la capa lejana. Evita la segunda
    // copia de la textura a escala fina, también en las paredes triplanares.
    float detail_w = detail_blend_enabled && !painted_ground
        ? detail_blend_weight * (1.0 - smoothstep(detail_fade_start, detail_fade_end, view_dist))
        : 0.0;
    TriplanarUVs far_uvs = compute_triplanar_uvs(planet_pos, texture_scale * far_scale_ratio);
    float far_w = mix(painted_ground ? 0.58 : far_blend_near, far_blend_far,
        smoothstep(far_fade_start, far_fade_end, view_dist));
    // Metros que cubre el píxel (rasante cuenta más que de frente): decide cuánto se suaviza la
    // máscara de pendiente.
    float pixel_footprint = max(length(dFdx(world_pos)), length(dFdy(world_pos)));
    float slope_far_t = smoothstep(slope_far_footprint_start, slope_far_footprint_end, pixel_footprint);

    // 3) Variables de mezcla
    float noise_value = 0.0;
    if (noise_strength != 0.0) {
        noise_value = signed_fbm(planet_pos * noise_scale) * noise_strength;
    }
    float transition_noise_active = step(0.0001, height_transition_noise_scale) * height_transition_noise_strength;
    float transition_noise = 0.0;
    if (transition_noise_active != 0.0) {
        transition_noise = signed_fbm(planet_pos * height_transition_noise_scale) * transition_noise_active;
    }
    float adjusted_height = height + noise_value;
    float transition_height = adjusted_height + transition_noise;

    // La pendiente se mide con la normal GEOMETRICA del mesh, no con la de la virtual
    // texture: esa ultima es detalle por celda bakeado del SDF fino, y dentro de una pared
    // hay celdas cuya normal apunta hacia arriba -> parches de bioma en mitad de la ladera.
    // Ademas cambia con el LOD, asi que el reparto roca/bioma bailaba al acercarse.
    vec3 geometry_normal_world = safe_normalize(
        (MODEL_MATRIX * vec4(safe_normalize(v_normal_model, vec3(0.0, 1.0, 0.0)), 0.0)).xyz,
        planet_up);
    float slope_cos = clamp(dot(geometry_normal_world, planet_up), -1.0, 1.0);
    float slope = 1.0 - slope_cos;
    // El umbral efectivo lo mueven los estratos; el breakup se ventanea contra ese umbral
    // ya movido, si no la ruptura del borde se descuelga de la repisa que esta dibujando.
    float slope_thr = slope_threshold;
    if (slope_strata_strength > 0.0001) {
        // Altitud por fragmento, no el varying 'height': ese se interpola entre vertices y
        // en LOD lejano estan mas separados que el grosor de una banda.
        float strata_h = (distance_to_center - radius) + signed_fbm(planet_pos * 0.004)
            * slope_strata_thickness * slope_strata_warp * 4.0;
        float f = 6.28318530718 / max(slope_strata_thickness, 0.1);
        float bands = sin(strata_h * f) * 0.6 + sin(strata_h * f * 2.37 + 1.7) * 0.4;
        slope_thr -= bands * slope_strata_strength;
    }
    float slope_smooth = slope_smoothness * (1.0 + slope_far_widen * slope_far_t);
    if (!painted_ground && slope_breakup_strength > 0.0001) {
        float band = 1.0 - clamp(abs(slope - slope_thr)
            / max(slope_smooth * 3.0, 0.0001), 0.0, 1.0);
        if (band > 0.0) {
            vec3 breakup_pos = planet_pos
                - planet_up * (distance_to_center * (1.0 - 1.0 / max(slope_breakup_anisotropy, 1.0)));
            // La octava fina (~4 m) se apaga de lejos: ahí solo rizaría la raya.
            float breakup = signed_fbm(breakup_pos * slope_breakup_scale) * 0.7;
            if (slope_far_t < 1.0) {
                breakup += signed_fbm(breakup_pos * slope_breakup_scale * 9.0) * 0.3 * (1.0 - slope_far_t);
            }
            slope += breakup * slope_breakup_strength * band;
        }
    }

    // La veta se ancla al planeta. Se comprime solo la altura para alargar
    // las caras en vertical. La nieve sigue usando la pendiente sin facetas.
    float facets = 0.0;
    float rock_slope = slope;
    float facet_weight = smoothstep(0.09, 0.26, slope) * (1.0 - smoothstep(0.8, 3.0, pixel_footprint));
    if (painted_ground && facet_weight > 0.0 && slope_breakup_scale > 0.0) {
        vec3 p = (planet_pos - planet_up * (distance_to_center - radius)
            * (1.0 - 1.0 / max(slope_breakup_anisotropy, 1.0))) * slope_breakup_scale;
        facets = stone_planes(p);
        if (slope_far_t < 1.0) {
            facets += stone_planes(p.yzx * 5.7) * (0.62 * (1.0 - slope_far_t));
        }
        rock_slope += clamp(facets, -1.0, 1.0) * slope_breakup_strength * facet_weight;
    }
    float slope_factor = smoothstep(slope_thr - slope_smooth,
                                     slope_thr + slope_smooth, rock_slope);

    // 4) Reparto por bioma/altura, sin muestrear materiales. Una textura puede aparecer en
    // varias bandas, biomas vecinos o como override: se suman sus pesos y se lee UNA vez.
    // El corte de 0.01 sigue aplicándose a cada banda, antes de sumar, como hasta ahora.
    uint active_textures = uint(0);
    float texture_factors[MAX_TEXTURES];
    float texture_height_factors[MAX_TEXTURES];
    for (int i = 0; i < MAX_TEXTURES; i++) {
        texture_factors[i] = 0.0;
        texture_height_factors[i] = 0.0;
    }
    // Las regiones sustituyen la parte llana. En los núcleos solo se
    // muestrea un material de suelo, como en la banda ecuatorial de arena.
    vec2 regions = v_regions * (1.0 - smoothstep(1.0, 3.0, v_underground_depth));
    float ordinary = max(0.0, 1.0 - regions.x - regions.y);
    if (regions.x > 0.001) {
        texture_factors[5] = regions.x * (1.0 - slope_factor);
        texture_height_factors[5] = texture_factors[5];
        active_textures |= uint(1) << uint(5);
    }
    if (regions.y > 0.001) {
        texture_factors[4] = regions.y * (1.0 - slope_factor);
        texture_height_factors[4] = texture_factors[4];
        active_textures |= uint(1) << uint(4);
    }
    float latitude = degrees(asin(planet_up.y));
    for (int b = 0; b < biome_count; b++) {
        float lower = biome_latitude_ranges[b];
        float upper = biome_latitude_ranges[b + 1];
        float center_lat = (lower + upper) * 0.5;
        float range = upper - lower;
        float w = 1.0 - abs(latitude - center_lat) / (range * biome_transition_smoothness);
        float biome_weight = ordinary * smoothstep(0.0, 1.0, clamp(w, 0.0, 1.0));
        if (biome_weight < 0.01) continue;

        int offset = b * textures_per_biome;
        int override_tex_index = biome_noise_target_texture_indices[b];
        bool has_override = biome_noise_enabled[b] != 0
            && override_tex_index >= 0 && override_tex_index < MAX_TEXTURES;
        float lat_gate = has_override ? biome_noise_lat_gate(b, latitude) : 0.0;
        // El mismo ruido puede usarse en varias bandas del bioma. Se evalúa al primer uso.
        float override_mask = -1.0;

        for (int j = 0; j < textures_per_biome; j++) {
            int tex_index = biome_texture_indices[offset + j];

            // Calcular factor primero — si es despreciable, saltar la banda.
            float factor;
            if (j == 0) {
                factor = smoothstep(-transition_smoothness, transition_smoothness,
                                     max_heights[offset + j] - transition_height);
            } else {
                float lower = max_heights[offset + j - 1];
                float upper = max_heights[offset + j];
                float s1 = smoothstep(-transition_smoothness, transition_smoothness, upper - transition_height);
                float s2 = smoothstep(-transition_smoothness, transition_smoothness, lower - transition_height);
                factor = s1 * (1.0 - s2);
            }
            factor *= (1.0 - slope_factor) * biome_weight;
            if (factor < 0.01) continue;  // si la textura no aporta, ni parallax ni muestras

            // El override divide el peso ANTES del height bias: cada material recibe
            // solo el sesgo de su propio height map en el bucle de muestreo.
            float base_factor = factor;
            float override_factor = 0.0;
            if (
                has_override &&
                lat_gate > 0.001 &&
                tex_index == biome_noise_source_texture_indices[b] &&
                override_tex_index != tex_index
            ) {
                if (override_mask < 0.0) {
                    override_mask = biome_noise_mask(planet_pos, b) * lat_gate;
                }
                override_factor = factor * override_mask;
                base_factor     = factor - override_factor;
            }

            active_textures |= uint(1) << uint(tex_index);
            texture_factors[tex_index] += base_factor;
            // Conserva el umbral original del height bias de la fuente: los restos
            // <= 0.0001 aportan color sin sesgo ni altura, aunque se sumen a otra banda.
            if (base_factor > 0.0001) {
                texture_height_factors[tex_index] += base_factor;
            }
            if (override_factor > 0.001) {
                active_textures |= uint(1) << uint(override_tex_index);
                texture_factors[override_tex_index] += override_factor;
                texture_height_factors[override_tex_index] += override_factor;
            }
        }
    }

    // 4b) Recorte de los materiales que casi no pesan. Cada material activo cuesta todas sus lecturas
    // (albedo, normal, mapas, detalle, capa lejana) pese lo que pese, y las colas de las transiciones
    // (el bioma vecino al 5 %, el final de una banda de altura) dejaban 3-4 materiales por píxel donde
    // se ven uno o dos. La parte del reparto de cada material se funde a cero entre material_cut_end y
    // material_cut_start, sin salto; la división por total_factor reparte lo que deja.
    // Solo de cerca: saltarse un material deja mal las derivadas implícitas de sus lecturas en el quad
    // de la frontera, y eso solo no se ve si ahí pesa ~0. De cerca el reparto cambia poco de un píxel
    // al siguiente y lo cumple; de lejos un píxel cubre metros y salta de golpe (puntos con el mip
    // equivocado), así que el recorte se apaga con lo que cubre el píxel.
    float cut_near = 1.0 - smoothstep(material_cut_footprint_start, material_cut_footprint_end, pixel_footprint);
    if (material_cut_end > 0.0001 && cut_near > 0.0) {
        float sum_f = 0.0;
        for (int i = 0; i < MAX_TEXTURES; i++) {
            sum_f += texture_factors[i];
        }
        if (sum_f > 0.0001) {
            for (int i = 0; i < MAX_TEXTURES; i++) {
                uint bit = uint(1) << uint(i);
                if ((active_textures & bit) == uint(0)) continue;
                float keep = mix(1.0,
                    smoothstep(material_cut_start, material_cut_end, texture_factors[i] / sum_f), cut_near);
                texture_factors[i] *= keep;
                texture_height_factors[i] *= keep;
                if (keep <= 0.0) {
                    active_textures &= ~bit;
                }
            }
        }
    }

    // 5) Acumulación con parallax y height bias por textura única.
    vec3 final_color = vec3(0.0);
    vec3 final_normal = vec3(0.0);
    float final_tightness = 0.0;
    float final_roughness = 0.0;
    float final_ao = 0.0;
    float total_factor = 0.0;
    float final_material_height = 0.0;
    float final_detail_factor = 0.0; // debug

    vec2 meadow_state = season_meadow_state(planet_pos);
    bool meadow_season = meadow_state.x > 0.0 || meadow_state.y > 0.0;
    for (int tex_index = 0; tex_index < MAX_TEXTURES; tex_index++) {
        float base_factor = texture_factors[tex_index];
        // Una fuente reemplazada al 100 % conserva sus muestras de peso cero. Cortar
        // aquí por base_factor cambia las derivadas implícitas de sus vecinos en los
        // quads del borde del override, y dibuja puntos con el mip equivocado a distancia.
        // (De cerca sí se quita, con el resto de materiales sin peso: es el recorte de 4b.)
        if ((active_textures & (uint(1) << uint(tex_index))) == uint(0)) continue;

        // Una sola evaluación (con su parallax) para todas las apariciones del material.
        float height_factor = texture_height_factors[tex_index];
        bool need_height = (height_blend_strength > 0.0001 || slope_height_blend_strength > 0.0001) && height_factor > 0.0;
        GroundSample gs = ground_material_sample(textures[tex_index], normal_textures[tex_index],
            height_textures[tex_index], roughness_textures[tex_index], ao_textures[tex_index],
            texture_mean_luma[tex_index], texture_albedo_adjust[tex_index], gf, normal_world, view_world,
            ground_parallax, need_height, detail_w, far_w);
        vec3 maps = gs.maps;
        if (need_height) {
            float material_height = maps.b;
            if (height_blend_strength > 0.0001) {
                float height_bias = mix(0.35, 1.35, pow(clamp(material_height, 0.0, 1.0), height_blend_contrast));
                float biased_factor = height_factor * mix(1.0, height_bias, height_blend_strength);
                base_factor = (base_factor - height_factor) + biased_factor;
                height_factor = biased_factor;
            }
            final_material_height += clamp(material_height, 0.0, 1.0) * height_factor;
        }

        vec3 c = gs.albedo;
        if (meadow_season && texture_meadow[tex_index] > 0.0) {
            c = mix(c, season_meadow_color(c, meadow_state), texture_meadow[tex_index]);
        }

        final_color     += c * base_factor;
        final_normal    += gs.normal * base_factor;
        final_tightness += gs.tightness * base_factor;
        final_roughness += maps.r * base_factor;
        final_ao        += maps.g * base_factor;
        total_factor    += base_factor;
        final_detail_factor += gs.detail_factor * base_factor;
    }

    // 6) Height blend del contacto pendiente<->bioma. El peso angular actua como offset de
    // altura de cada lado (height-lerp clasico): quien sobresale mas, gana. Solo se
    // recalcula el peso de la pendiente; los de bioma ya estan acumulados y la division
    // por total_factor reparte lo que sobra, igual que hace el resto del shader.
    float slope_mix = slope_factor;
    bool slope_height_active = slope_height_blend_strength > 0.0001 && slope_far_t < 1.0;
    float slope_hb_d = max(slope_height_blend_sharpness, 0.0001);
    float biome_height = (total_factor > 0.0001) ? (final_material_height / total_factor) : 0.5;
    // Atajo exacto: con biome_height >= 2 * slope_factor + d la roca no gana en el height-lerp de
    // abajo sea cual sea su altura (que no pasa de 1): ha = h + sf <= 1 + sf <= hb - d, así que
    // wa = 0 y slope_mix = mix(slope_factor, 0, k). Es lo normal en llano (slope_factor = 0), que
    // así no lee la altura de la roca ni su parallax; donde la hierba tiene huecos más hondos que d
    // se sigue leyendo y la roca puede asomar como hasta ahora.
    if (slope_height_active && biome_height >= 2.0 * slope_factor + slope_hb_d) {
        slope_mix = slope_factor * (1.0 - slope_height_blend_strength * (1.0 - slope_far_t));
        slope_height_active = false;
    }
    TriplanarUVs slope_uvs = base_uvs;
    if (use_parallax && (slope_factor > 0.0 || slope_height_active)) {
        slope_uvs = compute_parallax_uvs_limited(
            slope_height_texture, packed_materials ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0),
            planet_pos, normal_world, view_world,
            texture_scale, effective_height,
            parallax_height_center, parallax_height_contrast, parallax_min_view_dot
        );
    }
    vec3 slope_maps = vec3(0.0);
    if (packed_materials && (slope_height_active || slope_factor > 0.0)) {
        slope_maps = triplanar_sample_plain(slope_height_texture, slope_uvs, geometry_normal_world);
    }
    if (slope_height_active) {
        float slope_height = slope_maps.b;
        if (!packed_materials) {
            slope_height = triplanar_scalar_sample_uvs(slope_height_texture, slope_uvs, geometry_normal_world);
        }
        float d  = slope_hb_d;
        float ha = slope_height + slope_factor;
        float hb = biome_height + (1.0 - slope_factor);
        float m  = max(ha, hb) - d;
        float wa = max(ha - m, 0.0);
        float wb = max(hb - m, 0.0);
        // De lejos el borde interdigitado es subpíxel: vuelve al reparto por ángulo.
        slope_mix = mix(slope_factor, wa / max(wa + wb, 0.0001),
            slope_height_blend_strength * (1.0 - slope_far_t));
    }

    // Slope contribution. tightness DEBE sumarse igual que en el bucle de biomas: si no,
    // se diluye por total_factor y la specular AA de abajo satura la roughness a 1.0 en
    // cuanto hay algo de pendiente (con specular_aa_strength=4, a partir de ~39 grados).
    // Incluso con slope_factor = 0, el height blend puede introducir roca. El corte se
    // hace sobre slope_mix, después del blend, para conservar esos contactos.
    if (slope_mix > 0.0) {
        if (!nt_ready) { nt = notile_frame_regions(planet_pos, texture_scale, nt_detile); nt_ready = true; }
        float slope_detail_factor;
        vec3 slope_color = material_albedo(slope_texture, slope_mean_luma, slope_albedo_adjust, slope_uvs,
            geometry_normal_world, nt, detail_uvs, detail_w, far_uvs, far_w, slope_detail_factor);
        vec4 slope_n_v = triplanar_normal_sample_nt_v(slope_normal_texture, slope_uvs, normal_world, nt);
        if (!packed_materials) {
            slope_maps.r = triplanar_scalar_sample_uvs(slope_roughness_texture, slope_uvs, geometry_normal_world);
            slope_maps.g = triplanar_scalar_sample_uvs(slope_ao_texture, slope_uvs, geometry_normal_world);
        }
        final_color     += slope_color  * slope_mix;
        final_normal    += slope_n_v.xyz * slope_mix;
        final_tightness += slope_n_v.w   * slope_mix;
        final_roughness += slope_maps.r * slope_mix;
        final_ao        += slope_maps.g * slope_mix;
        total_factor    += slope_mix;
        final_detail_factor += slope_detail_factor * slope_mix;
    }

    if (total_factor > 0.0) {
        final_color     /= total_factor;
        final_detail_factor /= total_factor;
        final_normal     = apply_normal_strength(normal_world, safe_normalize(final_normal, normal_world), normal_strength);
        final_roughness /= total_factor;
        final_ao        /= total_factor;
	 	float tightness = clamp(final_tightness / total_factor, 0.0, 1.0);
	    float variance  = max(0.0, 1.0 - tightness * tightness);
	    float a2        = final_roughness * final_roughness + variance * specular_aa_strength;
	    final_roughness = clamp(sqrt(a2), 0.04, 1.0);
    } else {
        final_color = vec3(0.5);
        final_roughness = 0.5;
        final_ao = 1.0;
        final_normal = normal_world;
        final_detail_factor = 1.0;
    }

    float exposed_rock = slope_mix / max(total_factor, 0.0001);
    // Sombras frías y luces cálidas en la piedra. El contacto se oscurece
    // solo donde se ven ambos materiales y se desvanece a distancia.
    if (painted_ground && exposed_rock > 0.0) {
        float width = mix(0.035, 0.32, slope_far_t);
        vec3 tone = stone_tone(facets, width);
        final_color *= 1.0 + tone * (facet_weight * exposed_rock);
        final_color *= 1.0 - 0.85 * exposed_rock * (1.0 - exposed_rock) * (1.0 - slope_far_t);
    }

    // Hojarasca húmeda, basalto y vetas de óxido. Se conservan el relieve
    // triplanar y el detalle fino, antes de pintar caminos, menas y nieve.
    if (regions.x > 0.001) {
        final_color *= mix(vec3(1.0), vec3(0.46, 0.82, 0.52), regions.x);
        final_roughness = mix(final_roughness, 0.63, regions.x);
    }
    float vent = v_vent * regions.y;
    if (regions.y > 0.001) {
        float seams = fast_noise_lite_open_simplex2_3d(planet_pos, 0.038, 7231);
        float iron = smoothstep(0.36, 0.81, seams + 0.16 * facets + vent * 0.09);
        float luma = dot(final_color, vec3(0.2126, 0.7152, 0.0722));
        vec3 basalt = mix(vec3(0.46, 0.44, 0.49), vec3(1.05, 0.44, 0.21), iron);
        final_color = mix(final_color, basalt * luma, regions.y);
    }

    // 6c) Sendas: el peso TRAIL_LAYER del vóxel (CUSTOM1, como las menas) pinta la tierra pisada
    // encima del reparto ya normalizado. Llega por vértice, con un metro de resolución a LOD 0: el
    // contacto por altura con el suelo de alrededor lo vuelve un borde irregular. Más lejos la malla
    // gruesa muestrea la senda a trozos, así que se apaga con la distancia y entra la de lejos.
    // trail_t y trail_h (la altura de su material) los usa también la nieve de 8.5.
    float trail_t = 0.0;
    float trail_h = 0.5;
    if (trail_texture_index >= 0) {
        float trail_w = 0.0;
        for (int slot = 0; slot < 4; slot++) {
            if (int(v_ore_indices[slot] + 0.5) == TRAIL_LAYER) {
                trail_w = max(trail_w, v_ore_weights[slot]);
            }
        }
        // El nivel de 4 bits llega ×16: el 15 es 240/255.
        trail_w = clamp(trail_w * (255.0 / 240.0), 0.0, 1.0)
            * (1.0 - smoothstep(trail_fade_start, trail_fade_end, view_dist));
        // De lejos, por píxel con el campo, solo en la superficie (no en el suelo de una cueva). El
        // borde se suaviza al menos lo que mide el píxel: la senda que ya no llena uno se aclara en
        // vez de parpadear.
        float far_in = smoothstep(trail_fade_start, trail_fade_end, view_dist)
            * (1.0 - smoothstep(trail_far_max_distance * 0.75, trail_far_max_distance, view_dist))
            * (1.0 - smoothstep(1.0, 3.0, v_underground_depth));
        if (trail_far_layers > 0 && far_in > 0.002) {
            float soft = max(trail_edge_softness, pixel_footprint);
            float reach = trail_half_width * (1.0 + trail_width_variation) + soft;
            float axis = trail_far_axis(planet_up);
            if (axis < reach) {
                float widen = signed_fbm(planet_pos / trail_edge_noise_period)
                    * trail_half_width * trail_width_variation;
                trail_w = max(trail_w, far_in
                    * smoothstep(trail_half_width + soft, trail_half_width - soft, axis - widen));
            }
        }
        // Las calles y la plaza de las villas cercanas y las calzadas del jugador
        // (settlement_streets.gdshaderinc), por píxel a cualquier distancia, con el borde de la senda
        // de lejos; un tramo de calzada a medias, con lo hecho. Solo en la superficie.
        if (settlement_street_count > 0) {
            float soft = max(trail_edge_softness, pixel_footprint);
            vec2 street = settlement_street_edge_done(world_pos + u_world_offset);
            float edge = street.x;
            if (edge < trail_half_width * trail_width_variation + soft) {
                float widen = signed_fbm(planet_pos / trail_edge_noise_period)
                    * trail_half_width * trail_width_variation;
                trail_w = max(trail_w, smoothstep(soft, -soft, edge - widen) * street.y
                    * (1.0 - smoothstep(1.0, 3.0, v_underground_depth)));
            }
        }
        if (trail_w > 0.002) {
            int ti = trail_texture_index;
            GroundFrame tf = ground_frame_with(u_ground_frame_t, u_ground_frame_b, world_pos, ground_origin,
                texture_scale, detail_scale_multiplier, far_scale_ratio, gf_detile);
            GroundSample trail_s = ground_material_sample(textures[ti], normal_textures[ti], height_textures[ti],
                roughness_textures[ti], ao_textures[ti], texture_mean_luma[ti], trail_albedo_adjust,
                tf, normal_world, view_world, 0.0, true, detail_w, far_w);
            vec3 trail_maps = trail_s.maps;
            // Con el peso por (1 + nitidez) la senda gana entera en el eje y pierde entera fuera,
            // sean cuales sean las alturas; en medio decide la altura de cada material.
            float ground_h = (total_factor > 0.0001) ? final_material_height / total_factor : 0.5;
            float k = 1.0 + trail_edge_sharpness;
            float ha = trail_maps.b + trail_w * k;
            float hb = ground_h + (1.0 - trail_w) * k;
            float hm = max(ha, hb) - trail_edge_sharpness;
            float wa = max(ha - hm, 0.0);
            float wb = max(hb - hm, 0.0);
            trail_t = mix(trail_w, wa / max(wa + wb, 0.0001), trail_edge_blend);
            trail_h = trail_maps.b;
            if (trail_t > 0.001) {
                vec3 trail_normal = apply_normal_strength(normal_world,
                    safe_normalize(trail_s.normal, normal_world), normal_strength);
                final_color     = mix(final_color, trail_s.albedo, trail_t);
                final_normal    = safe_normalize(mix(final_normal, trail_normal, trail_t), normal_world);
                final_roughness = mix(final_roughness, trail_maps.r, trail_t);
                final_ao        = mix(final_ao, trail_maps.g, trail_t);
            }
        }
    }

    // 6d) Tierra arada de los campos cercanos (farmland.gdshaderinc), por píxel: surcos a lo largo
    // del eje X del campo, dos por celda, con los caballones donde van las matas (a 1/4 y 3/4 de la
    // celda); regada, más oscura y algo menos áspera, pero mate (tierra, no barro). De lejos los surcos
    // se funden (farmland_furrow_fade_*). Solo en la superficie; la nieve de 8.5 la tapa.
    if (farmland_count > 0) {
        vec3 farm_across;
        vec3 farm = farmland_at(world_pos + u_world_offset, farm_across);
        float till = farm.x * (1.0 - smoothstep(1.0, 3.0, v_underground_depth));
        if (till > 0.002) {
            float furrow_t = 1.0 - smoothstep(farmland_furrow_fade_start, farmland_furrow_fade_end, pixel_footprint);
            float phase = 6.2831853 * 2.0 * (farm.z - 0.25);
            float ridge = mix(0.5, 0.5 + 0.5 * cos(phase), furrow_t);
            float clod = signed_fbm(planet_pos * 2.3);
            vec3 soil = mix(farmland_furrow_color, farmland_ridge_color, ridge) * (1.0 + 0.3 * clod);
            float wet = clamp(farm.y, 0.0, 1.0);
            soil *= mix(1.0, 1.0 - farmland_wet_darkening, wet);
            // La normal del terreno (con su detalle) y el vaivén de los surcos encima, que se apaga de lejos.
            vec3 soil_normal = safe_normalize(final_normal + farm_across * sin(phase) * farmland_furrow_relief * furrow_t,
                normal_world);
            final_color     = mix(final_color, soil, till);
            final_normal    = safe_normalize(mix(final_normal, soil_normal, till), normal_world);
            final_roughness = mix(final_roughness, mix(0.96, 0.8, wet), till);
            final_ao        = mix(final_ao, mix(0.85, 1.0, ridge), till);
        }
    }

    // 7) Ore overlay leído del voxel (sistema de texturing 4-blend, canal CUSTOM1).
    // El VoxelGraph (OutputWeight layer=type_id) guardó el type_id del ore en un slot de
    // INDICES y su peso en WEIGHTS. Aquí solo lo leemos: lo que se ve es exactamente lo que hay en el
    // voxel (y lo que devuelve el minado). El índice guardado es type_id (1=iron...),
    // la textura del ore es ore_*_textures[type_id - 1].
    if (ore_count > 0) {
        for (int slot = 0; slot < 4; slot++) {
            int ore_id = int(v_ore_indices[slot] + 0.5);
            if (ore_id <= 0) continue;
            int oi = ore_id - 1;
            if (oi >= ore_count) continue;

            float ore_w = clamp(v_ore_weights[slot], 0.0, 1.0);
            if (ore_w > 0.0001) {
                // Eje de mezcla = normal geometrica, igual que la roca: las vetas viven en
                // paredes y techos de cueva, donde la proyeccion cenital estira sin limite.
                TriplanarUVs ore_uvs = base_uvs;
                if (!nt_ready) { nt = notile_frame_regions(planet_pos, texture_scale, nt_detile); nt_ready = true; }
                vec3 ore_color = triplanar_sample_nt(ore_albedo_textures[oi], ore_uvs, geometry_normal_world, nt);
                vec4 ore_n_v = triplanar_normal_sample_nt_v(ore_normal_textures[oi], ore_uvs, normal_world, nt);
                float ore_rough = triplanar_scalar_sample_uvs(ore_roughness_textures[oi], ore_uvs, geometry_normal_world);
                final_color = mix(final_color, ore_color, ore_w);
                final_normal = mix(final_normal, ore_n_v.xyz, ore_w);
                final_roughness = mix(final_roughness, ore_rough, ore_w);
            }
        }
    }

    // 8) Salidas
	if (macro_variation_strength != 0.0) {
		float macro_n = signed_fbm(planet_pos * macro_variation_scale);
		if (painted_ground) {
			macro_n = smoothstep(-0.31, -0.17, macro_n) + smoothstep(0.15, 0.32, macro_n) - 1.0;
		} else {
			macro_n = sign(macro_n) * pow(abs(macro_n), 1.0 / macro_variation_contrast);
		}
		final_color *= 1.0 + macro_n * macro_variation_strength;
	}

	// 8.5) Nieve y hielo del clima frío. Va después de la variación macro: la nieve no se
	// ensucia con las manchas de 170 m del suelo. Las vetas de mena atraviesan la nieve y el hielo,
	// que se minan.
	v_snow_sparkle = 0.0;
	float cold = climate_enabled ? climate_snow_coldness(planet_pos, snow_patch_strength) : -100.0;
	// Ni con las manchas a favor ni con la nevada llega a la cota: sin nieve, y sin pagar las manchas.
	bool snow_possible = cold + snow_patch_strength + climate_fresh_snow * CLIMATE_FRESH_SHIFT > climate_snow.x;
	if (debug_snow_view == 1 && cold > -50.0) {
		snow_possible = true;
	}
	// Lo que cubre la nieve o el hielo (0..1): ahí la lluvia no moja.
	float wet_snow = 0.0;
	if (cold > -50.0 && underwater < 0.5 && snow_possible) {
		// Manchas: el borde de la nieve se rompe a dos escalas (ventisqueros de ~30 m y calvas
		// de pocos metros). Suman grados de frío, así que las manchas se cierran al enfriar.
		float patches = signed_fbm(planet_pos * snow_patch_scale) * 0.7
			+ signed_fbm(planet_pos * snow_patch_scale * 6.3) * 0.3;
		float cover = climate_snow_cover(cold + patches * snow_patch_strength) * (1.0 - vent);
		float glacier = climate_glacier(cold);
		float limit = mix(snow_slope_limit, snow_slope_limit_glacier, glacier);
		float hold = 1.0 - smoothstep(limit - snow_slope_softness, limit + snow_slope_softness, slope);
		// Peso de mena: solo los slots con un tipo de mena (1..ore_count); el 0 es el suelo sin mena
		// y lleva casi siempre todo el peso. La profundidad bajo tierra y las sendas viajan en otros
		// slots y no son mena.
		float ore_w = 0.0;
		for (int slot = 0; slot < 4; slot++) {
			int slot_id = int(v_ore_indices[slot] + 0.5);
			ore_w = max(ore_w, slot_id > 0 && slot_id <= ore_count ? v_ore_weights[slot] : 0.0);
		}
		float bare = 1.0 - smoothstep(0.1, 0.5, ore_w * float(ore_count > 0));
		// Sobre la senda la nieve está pisada: queda menos.
		float snow = cover * hold * bare * (1.0 - trail_t * trail_snow_clear);
		// Hielo glaciar donde el casquete no sostiene la nieve: seracs azules en vez de roca.
		float ice = (glacier_texture_index >= 0) ? glacier * (1.0 - hold) * cover * bare : 0.0;
		wet_snow = max(snow, ice);
		if (debug_snow_view == 1) {
			v_snow_sparkle = -1.0;
			final_color = vec3(cover, hold, snow);
		}
		if (debug_snow_view == 0 && (snow > 0.002 || ice > 0.002)) {
			// Sin calibración, detalle ni capa lejana: de la textura solo se usa el relieve.
			int si = snow_texture_index;
			GroundFrame sf = ground_frame_with(u_ground_frame_t, u_ground_frame_b, world_pos, ground_origin,
				texture_scale, detail_scale_multiplier, far_scale_ratio, gf_detile);
			GroundSample snow_s = ground_material_sample(textures[si], normal_textures[si], height_textures[si],
				roughness_textures[si], ao_textures[si], 1.0, vec4(1.0),
				sf, normal_world, view_world, 0.0, true, 0.0, 0.0);
            vec3 snow_maps = snow_s.maps;
            float snow_h = snow_maps.b;
			if (snow_height_blend > 0.0001 && snow < 0.999) {
				// Height-lerp: la nieve (altura + cobertura) contra el suelo (altura + resto).
				float ground_h = (total_factor > 0.0001) ? final_material_height / total_factor : 0.5;
				ground_h = mix(ground_h, trail_h, trail_t);
				float d = snow_height_sharpness;
				float ha = snow_h + snow;
				float hb = ground_h + (1.0 - snow);
				float m = max(ha, hb) - d;
				float wa = max(ha - m, 0.0);
				float wb = max(hb - m, 0.0);
				snow = mix(snow, wa / max(wa + wb, 0.0001), snow_height_blend) * step(0.002, snow);
			}
			// La textura de nieve es oscura y azul (albedo ~0,5): se usa solo su relieve de luminancia
			// sobre el blanco de la nieve real, que a la sombra el cielo ya tiñe de azul.
			vec3 snow_tex = snow_s.albedo;
			float snow_detail = dot(snow_tex, vec3(0.2126, 0.7152, 0.0722)) / max(snow_texture_mean_luma, 0.01);
			vec3 snow_c = snow_tint * mix(1.0, snow_detail, snow_detail_strength)
				* mix(vec3(1.0), trail_snow_tint, trail_t);
			vec3 snow_normal = apply_normal_strength(normal_world, safe_normalize(snow_s.normal, normal_world), normal_strength);
			if (ice > 0.002) {
				TriplanarUVs ice_uvs = compute_triplanar_uvs(planet_pos, texture_scale * 0.6);
				vec3 ice_c = adjust_albedo(
					triplanar_sample_uvs(textures[glacier_texture_index], ice_uvs, geometry_normal_world),
					texture_albedo_adjust[glacier_texture_index]);
				vec4 ice_n = triplanar_normal_sample_uvs_v(normal_textures[glacier_texture_index], ice_uvs, normal_world);
                float ice_r;
                if (packed_materials) {
                    ice_r = triplanar_scalar_sample_uvs(height_textures[glacier_texture_index], ice_uvs, geometry_normal_world);
                } else {
                    ice_r = triplanar_scalar_sample_uvs(roughness_textures[glacier_texture_index], ice_uvs, geometry_normal_world);
                }
				vec3 ice_normal = apply_normal_strength(normal_world, safe_normalize(ice_n.xyz, normal_world), normal_strength);
				final_color = mix(final_color, ice_c, ice);
				final_normal = safe_normalize(mix(final_normal, ice_normal, ice), normal_world);
				final_roughness = mix(final_roughness, ice_r * 0.6, ice);
			}
			final_color = mix(final_color, snow_c, snow);
			final_normal = safe_normalize(mix(final_normal, snow_normal, snow), normal_world);
            final_roughness = mix(final_roughness, snow_maps.r, snow);
            final_ao = mix(final_ao, mix(1.0, snow_maps.g, 0.5), snow);

			// Destellos: algunas celdas de ~15 cm son un cristal con su propia faceta, que brilla
			// cuando refleja el sol hacia la cámara. Al moverse la vista se encienden y apagan
			// otras. light() les pone la sombra y el color del sol. Solo de cerca.
			float view_d = view_dist;
			if (snow_sparkle_density > 0.0 && view_d < snow_sparkle_distance && snow > 0.5 && trail_t < 0.5) {
				vec3 cell = floor(planet_pos * 6.5);
				if (hash(cell) > 1.0 - snow_sparkle_density) {
					vec3 jitter = vec3(hash(cell + vec3(3.1)), hash(cell + vec3(5.7)), hash(cell + vec3(9.3))) - 0.5;
					vec3 facet = normalize(snow_normal + jitter * 1.3);
					vec3 half_dir = normalize(normalize(sky_sun_direction) + normalize(CAMERA_POSITION_WORLD - world_pos));
					v_snow_sparkle = pow(max(dot(facet, half_dir), 0.0), 300.0)
						* (1.0 - smoothstep(snow_sparkle_distance * 0.5, snow_sparkle_distance, view_d))
						* smoothstep(0.5, 0.9, snow);
				}
			}
		}
	}

	if (regions.y > 0.01 && underwater < 0.5 && v_lava_local.z > 0.0) {
		lava_stream(v_lava_local, regions.y, TIME, final_color, final_roughness, EMISSION);
	}

	if (debug_snow_view == 1) {
		EMISSION = cold > -50.0 ? final_color : vec3(1.0, 0.0, 1.0);
		final_color = vec3(0.0);
	}

	// 8.6) Debug del detail blend: emisivo plano, gris medio = factor 1.0 (neutro).
	if (debug_detail_blend_view) {
		final_color = vec3(0.0);
		EMISSION = vec3(clamp(final_detail_factor * 0.5, 0.0, 1.0));
	}

	// 8.7) Debug de pendiente: emisivo plano, sin luz. Modo 1 = lo que decide el reparto
	// (rojo=roca pura, verde=bioma puro); si un parche de hierba sale rojo aqui, no lo
	// mete la pendiente sino la banda de altura (transition_height / height_blend).
	if (debug_slope_view > 0) {
		final_color = vec3(0.0);
		if (debug_slope_view == 1) {
			EMISSION = vec3(slope_mix, 1.0 - slope_mix, 0.0);
		} else if (debug_slope_view == 2) {
			EMISSION = vec3(clamp(degrees(acos(slope_cos)) / 90.0, 0.0, 1.0));
		} else {
			EMISSION = vec3(clamp(final_roughness, 0.0, 1.0));
		}
	}

#ifdef LOD_FADE_ENABLED
	// 8.8) Debug del fundido de LOD: emisivo plano, verde el bloque que aparece y rojo el
	// que desaparece, con la intensidad = progreso. Todo negro = no hay fundido en curso.
	if (debug_lod_fade > 0) {
		float fade_t = clamp(u_lod_fade.x, 0.0, 1.0);
		final_color = vec3(0.0);
		EMISSION = u_lod_fade.y > 0.5 ? vec3(0.0, fade_t, 0.0) : vec3(fade_t, 0.0, 0.0);
	}
#endif

    // Lluvia. El suelo al aire libre (rain_exposure: nada bajo techo, voladizo o en la cueva) se
    // oscurece según lo poroso que es y se alisa; con el suelo ya empapado, en los rellanos llanos se
    // hacen charcos: oscuros, lisos como un espejo, con la vertical del planeta por normal y los aros
    // de las gotas. v_wet sube el brillo del sol en light().
    v_wet = 0.0;
    if (rain_wetness > 0.001 && underwater < 0.5) {
        float exposure = rain_exposure(world_pos, 1.0 + 3.0 * (1.0 - slope_cos))
            * (1.0 - smoothstep(0.5, 2.0, v_underground_depth)) * (1.0 - wet_snow);
        float wet = rain_wetness * exposure;
        if (wet > 0.001) {
            final_color *= mix(1.0, mix(wet_dark_smooth, wet_dark_rough, clamp(final_roughness, 0.0, 1.0)), wet);
            final_roughness = mix(final_roughness, max(final_roughness * 0.4, 0.12), wet);
            v_wet = wet * 0.35;
            float flat_ground = smoothstep(puddle_slope_start, puddle_slope_full, slope_cos)
                * (1.0 - smoothstep(puddle_distance * 0.6, puddle_distance, view_dist));
            if (flat_ground > 0.001 && rain_wetness > 0.25) {
                float pn = noise(planet_pos * puddle_scale) * 0.75
                    + noise(planet_pos * (puddle_scale * 4.3) + vec3(13.7)) * 0.25 + trail_t * puddle_trail_bonus;
                float level = 1.0 - (rain_wetness - 0.25) / 0.75 * puddle_coverage;
                float puddle = smoothstep(level, level + 0.05, pn) * flat_ground * exposure;
                if (puddle > 0.001) {
                    // Metros que cubre el píxel (sin derivadas: estamos dentro de ramas), estirado
                    // al mirar el suelo de canto.
                    float facing = max(abs(dot(normalize(camera_delta), planet_up)), 0.15);
                    float footprint = 2.0 * view_dist / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y * facing);
                    vec2 rp = ground_frame_uv(u_ground_frame_t, u_ground_frame_b, world_pos, ground_origin, 1.0);
                    vec2 rg = rain_ripples(rp, TIME, rain_intensity * exposure, footprint) * puddle_ripple_strength;
                    vec3 puddle_normal = normalize(planet_up - u_ground_frame_t * rg.x - u_ground_frame_b * rg.y);
                    final_color = mix(final_color, final_color * 0.35, puddle);
                    final_roughness = mix(final_roughness, 0.03, puddle);
                    final_normal = safe_normalize(mix(final_normal, puddle_normal, puddle), normal_world);
                    final_ao = mix(final_ao, 1.0, puddle * 0.5);
                    v_wet = max(v_wet, puddle);
                }
            }
        }
    }

    // Orilla mojada. Entera en la línea de agua, se seca hacia arriba y se disuelve hacia abajo (bajo
    // el agua el suelo ya se ve a través de ella): sin el tramo sumergido quedaría un escalón de
    // color justo en la línea de contacto.
    if (has_water != 0 && shore_wet_height > 0.0) {
        float above_sea = distance_to_center - water_radius;
        float wet = (1.0 - smoothstep(shore_wet_height * 0.3, shore_wet_height, above_sea))
            * smoothstep(-1.5, -0.1, above_sea);
        final_color *= mix(1.0, shore_wet_darkening, wet);
        final_roughness = mix(final_roughness, min(final_roughness, 0.3), wet);
    }

    ALBEDO = final_color;
	NORMAL = normalize((VIEW_MATRIX * vec4(safe_normalize(final_normal, normal_world), 0.0)).xyz);
    ROUGHNESS = final_roughness;
    v_fragment_ao = mix(clamp(final_ao, 0.0, 1.0), 1.0, underwater);
    // Bajo tierra el cielo no llega: el ambiente cae con la roca que hay encima, y con él los
    // reflejos del cielo (el motor saca la oclusión especular de ese ambiente). La luz directa no
    // pasa por la AO (AO_LIGHT_AFFECT = 0): las antorchas alumbran igual.
    float sky_visibility = mix(underground_min_ambient, 1.0,
        1.0 - smoothstep(underground_dark_start, underground_dark_end, v_underground_depth));
    AO = mix(1.0, v_fragment_ao, ambient_ao_strength) * sky_visibility;
    AO_LIGHT_AFFECT = 0.0;
    if (debug_underground_view == 1) {
        float t = clamp(v_underground_depth / max(underground_dark_end, 0.001), 0.0, 1.0);
        ALBEDO = vec3(0.0);
        EMISSION = mix(vec3(0.05, 0.6, 0.1), vec3(0.8, 0.05, 0.05), t);
    }
    METALLIC = 0.0;
}
void light()
{
    vec3 n = normalize(NORMAL);
    vec3 l = normalize(LIGHT);
    vec3 v = normalize(VIEW);
    float ndotl = clamp(dot(n, l), 0.0, 1.0);

    float ao = clamp(v_fragment_ao, 0.0, 1.0);
    float direct_ao = mix(1.0, ao, direct_ao_strength);
    float specular_ao = mix(1.0, ao, specular_ao_strength);

    float planet_shadow = 1.0;
    float water_light_factor = 1.0;
    float effective_attenuation = ATTENUATION;
    if (LIGHT_IS_DIRECTIONAL) {
        // El sol usa shadow_opacity < 1.0 (relleno barato para sombras de exterior: árboles,
        // items). En el terreno NO queremos esa fuga: las cuevas deben quedar 100% a oscuras.
        // Con shadow_opacity = S, ATTENUATION ∈ [1-S, 1]; remapeamos a [0,1] para recuperar la
        // sombra completa como si la opacidad fuera 1.0. (Si S=1.0 esto es identidad.)
        effective_attenuation = clamp(
            (ATTENUATION - (1.0 - sun_shadow_opacity)) / max(sun_shadow_opacity, 0.0001),
            0.0, 1.0);

        float distance_to_center = length(world_pos - (center - u_world_offset));
        if (has_water != 0 && distance_to_center < water_radius) {
            float min_distance = water_radius - water_light_depth;
            water_light_factor = smoothstep(min_distance, water_radius, distance_to_center);
        }
        float radius_ratio = clamp(radius / max(v_surface_radius, radius + 0.001), 0.0, 1.0);
        float horizon_cos = -sqrt(max(0.0, 1.0 - radius_ratio * radius_ratio));
        float light_horizon_cos = dot(normalize(v_planet_up_view), l);
        planet_shadow = smoothstep(
            horizon_cos - planet_shadow_softness,
            horizon_cos + planet_shadow_softness,
            light_horizon_cos
        );
    }

    float light_visibility = effective_attenuation * water_light_factor * planet_shadow;

    // El ajuste global de toon sigue teniendo prioridad. Conservamos la respuesta
    // especular y la luz de antorchas y demás luces locales.
    float diffuse_ndotl = ndotl;
    if (painted_ground && LIGHT_IS_DIRECTIONAL) {
        float planes = smoothstep(0.07, 0.34, ndotl) * 0.38 + smoothstep(0.54, 0.72, ndotl) * 0.52;
        diffuse_ndotl = mix(ndotl, planes, 0.45 * (1.0 - toon_amount));
    }
    float direct = toon_direct(diffuse_ndotl, effective_attenuation, 0.0, LIGHT_IS_DIRECTIONAL);
    DIFFUSE_LIGHT += direct * water_light_factor * planet_shadow * direct_ao * LIGHT_COLOR / PI;

    vec3 h = normalize(l + v);
    float ndoth = clamp(dot(n, h), 0.0, 1.0);
    float roughness = clamp(ROUGHNESS, 0.04, 1.0);
    float spec_power = mix(96.0, 4.0, roughness);
    float specular = pow(ndoth, spec_power) * ndotl;
    specular *= light_visibility * terrain_specular_strength * SPECULAR_AMOUNT;
    specular *= specular_ao * (1.0 - roughness);
    specular *= mix(1.0, wet_specular_boost, v_wet);

    SPECULAR_LIGHT += specular * LIGHT_COLOR;

    // Destello de nieve (solo el sol), con la sombra y el horizonte del resto de la luz.
    if (v_snow_sparkle > 0.0 && LIGHT_IS_DIRECTIONAL
            && dot(l, normalize((VIEW_MATRIX * vec4(sky_sun_direction, 0.0)).xyz)) > 0.999) {
        SPECULAR_LIGHT += v_snow_sparkle * snow_sparkle_strength * ndotl * light_visibility * LIGHT_COLOR;
    }
}
