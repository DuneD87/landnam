// =============================================================================
//  tree_octa_impostor.gdshader
//  Impostor octaédrico de los árboles Branching (banda lejana del instancer). Un quad
//  orientado hacia la cámara (hacia la luz en el pase de sombras) que mezcla las cuatro
//  vistas horneadas más cercanas a la dirección de observación. Se ilumina con el sol real
//  a partir de la normal de copa horneada, con el mismo modelo que el follaje: el bosque
//  lejano se dora, se oscurece y hace sombra igual que el cercano.
//  Profundidad (alfa del atlas de normales): cada vista se lee donde el rayo de la cámara cruza
//  su plano, corregido con la profundidad horneada (paralaje), así las cuatro vistas coinciden
//  en vez de superponerse desplazadas; y la luz y la sombra se evalúan en ese punto de la copa
//  (LIGHT_VERTEX), no en el quad.
//  Atlas: tools/vegetation/bake_tree_impostors.gd. Malla y parámetros:
//  scripts/planet/tree_octa_impostor.gd.
// =============================================================================
shader_type spatial;
render_mode depth_draw_opaque, cull_disabled;

#include "res://shaders/lib/planet_lighting.gdshaderinc"
#include "res://shaders/lib/tree_wind.gdshaderinc"
#include "res://shaders/lib/octahedral.gdshaderinc"
#include "res://shaders/lib/climate.gdshaderinc"
#include "res://shaders/lib/season.gdshaderinc"
#include "res://shaders/lib/tree_leaf_palette.gdshaderinc"

uniform sampler2D leaf_clusters : filter_linear_mipmap, repeat_enable;
uniform sampler2D albedo_atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D normal_atlas : filter_linear_mipmap, repeat_disable;
// Hoja caduca: el mismo árbol horneado sin hoja (la madera y las ramillas de las tarjetas). Las
// hojas caídas del atlas normal se sustituyen por lo que hay detrás en este.
uniform bool deciduous = false;
uniform sampler2D bare_albedo_atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D bare_normal_atlas : filter_linear_mipmap, repeat_disable;
// Mismos colores de otoño que el follaje.
uniform vec4 autumn_early : source_color = vec4(0.92, 0.75, 0.22, 1.0);
uniform vec4 autumn_late : source_color = vec4(0.85, 0.4, 0.12, 1.0);
uniform vec4 autumn_withered : source_color = vec4(0.5, 0.33, 0.17, 1.0);
uniform float leaf_luma_ref = 0.2;
uniform float leaf_chroma_ref = 0.49;
uniform vec4 leaf_mask_edges = vec4(0.45, 0.6, -0.25, -0.05);
uniform float spring_shift = 0.0;
uniform vec4 blossom_color : source_color = vec4(1.0, 1.0, 1.0, 0.0);
uniform int frames = 8;
uniform vec3 center;
uniform float radius = 1.0;
uniform float alpha_scissor_threshold : hint_range(0.0, 1.0, 0.01) = 0.5;
// Mismos ajustes que el follaje (tree_foliage_body.gdshaderinc).
uniform float tint_variation : hint_range(0.0, 0.5, 0.01) = 0.1;
uniform vec3 variation_cool_tint = vec3(0.88, 1.0, 0.92);
uniform vec3 variation_warm_tint = vec3(1.1, 1.04, 0.8);
uniform float diffuse_wrap : hint_range(0.0, 1.0, 0.01) = 0.5;
uniform float transmission_strength : hint_range(0.0, 3.0, 0.01) = 0.9;
uniform float transmission_sharpness : hint_range(1.0, 8.0, 0.1) = 3.0;
uniform vec4 transmission_color : source_color = vec4(1.0, 0.95, 0.6, 1.0);
uniform float transmission_through_shadow : hint_range(0.0, 1.0, 0.01) = 0.45;
uniform float ao_strength : hint_range(0.0, 1.0, 0.01) = 1.0;
uniform float direct_occlusion : hint_range(0.0, 1.0, 0.01) = 0.45;
// Ajustes de la sombra del impostor. Medidos contra la geometría en la misma vista (misma
// media de color a mediodía y al atardecer, ±3 %): sombra completa con el quad por el
// centro de la copa. Quedan como parámetros para recalibrar si cambia el follaje.
// Densidad: fracción de píxeles de la silueta que proyectan sombra (tramado).
uniform float shadow_density : hint_range(0.0, 1.0, 0.01) = 1.0;
// Retroceso del quad de sombra desde el centro de la copa, alejándolo de la luz, en radios.
uniform float shadow_retreat : hint_range(0.0, 1.0, 0.01) = 0.0;
// Entrada de la sombra del impostor (distancia a la cámara). Empieza antes que el impostor
// visible: desde el LOD2 la sombra del árbol la proyecta este quad, visto desde la luz, en
// vez de la geometría (el LOD2 no proyecta; sus ~4.000 árboles eran 12 M de primitivas y
// ~1 ms en las cascadas). 0/0 = la misma entrada que el impostor visible.
// Paralaje con la profundidad horneada (nitidez al mezclar vistas). La banda 6
// (Planet._register_far_tree_item) la apaga: allí cada árbol son pocos píxeles. LIGHT_VERTEX
// sigue en todas: sin él el tono cambiaría en el relevo de bandas.
uniform bool depth_parallax = true;
uniform float shadow_fade_in_start = 0.0;
uniform float shadow_fade_in_end = 0.0;
uniform float shadow_fade_in_spread = 0.0;
// Salida de la sombra (distancia a la cámara), con tramado. La banda 5 recoge la sombra donde la
// deja la banda 4 y la apaga poco a poco: sin ella, en el relevo 4 → 5 se cortaban de golpe la
// sombra en el suelo y la de las copas, y se veía el anillo. 0/0 = la del fundido de la banda.
uniform float shadow_fade_out_start = 0.0;
uniform float shadow_fade_out_end = 0.0;

varying vec2 v_band;
varying vec4 v_tint;
// UV de cada vista donde el rayo cruza su plano (profundidad 0,5) y su desplazamiento por
// unidad de profundidad codificada (constante en el quad). Empaquetadas de dos en dos: cada
// varying ocupa un hueco aunque sea vec2, y el máximo es 32.
varying vec4 v_uv01;
varying vec4 v_uv23;
varying flat vec4 v_slope01;
varying flat vec4 v_slope23;
// Las cuatro vistas son vecinas. Basta transmitir la celda de origen del grupo
// o la única celda elegida para proyectar la sombra.
varying flat vec2 v_cell;
varying flat vec4 v_weights;
// Oclusión, nieve y máscara de hojas para la luz difusa del interior.
varying vec3 v_ao_snow_leaf;
// Nieve del clima frío, la misma regla que el follaje con la normal de copa horneada:
// x = cobertura del sitio, y = casquete. zw = estado de la hoja caduca (season_leaf_state).
varying vec4 v_snow_climate;
// Base de la instancia en espacio de vista. En fragment(), MODEL_MATRIX de un MultiMesh es la
// del nodo, sin el transform de la instancia: las normales del atlas salían sin la inclinación
// de cada árbol (la vertical del planeta) y la copa se iluminaba de lado.
varying vec3 v_basis_x;
varying vec3 v_basis_y;
varying vec3 v_basis_z;

// Rayo de vista (dirección -view, desde el punto `rel` del quad relativo al centro) en la vista
// `cell`: uv donde cruza el plano de la vista (por el centro) y cuánto se desplaza esa uv por
// unidad de profundidad codificada (0,5 por radio). La vista horneada es ortográfica a lo largo
// de su eje di: un punto de la copa a altura h sobre el plano cae en la uv de su proyección.
vec2 frame_ray(vec2 cell, vec3 rel, vec3 view, out vec2 slope) {
	vec3 di = hemi_oct_decode(cell / float(frames - 1));
	vec3 right;
	vec3 up;
	oct_frame_basis(di, right, up);
	float k = max(dot(view, di), 0.25);
	vec2 a = vec2(dot(rel, right), -dot(rel, up));
	vec2 along = vec2(dot(view, right), -dot(view, up));
	// Punto del rayo rel - view * t: altura dot(rel, di) - t * k sobre el plano de la vista.
	float t_plane = dot(rel, di) / k;
	slope = along / k;
	return (a - along * t_plane) / (2.0 * radius) + 0.5;
}

void vertex() {
	float camera_distance = distance(MODEL_MATRIX[3].xyz, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
	float phase = tree_lod_phase(MODEL_MATRIX);
	v_band = tree_band_fades(camera_distance, phase);
	if (IN_SHADOW_PASS && shadow_fade_in_end > shadow_fade_in_start) {
		v_band.x = smoothstep(shadow_fade_in_start, shadow_fade_in_end, camera_distance - phase * shadow_fade_in_spread);
	}
	if (IN_SHADOW_PASS && shadow_fade_out_end > shadow_fade_out_start) {
		v_band.y = min(v_band.y, 1.0 - smoothstep(shadow_fade_out_start, shadow_fade_out_end, camera_distance - phase * fade_out_spread));
	}

	// Los bloques cubren el relevo hasta su última esquina. Evitar el cálculo de clima,
	// vistas y paralaje de las demás instancias, también en las cascadas de sombra.
	if (min(v_band.x, v_band.y) <= 0.0) {
		VERTEX = vec3(0.0);
	} else {
		vec3 relative_base = MODEL_MATRIX[3].xyz - planet_position;
		float seed = tree_seed(relative_base, 17u);
		float hue = tree_seed(relative_base, 53u);
		vec3 tint = mix(variation_cool_tint, variation_warm_tint, hue) * (1.0 + (seed - 0.5) * 2.0 * tint_variation);
		v_snow_climate = vec4(0.0, 0.0, 2.0, 0.0);
		if (!IN_SHADOW_PASS) {
			float cold = climate_snow_coldness(relative_base);
			v_snow_climate.xy = vec2(climate_snow_cover(cold), climate_glacier(cold));
		}
		if (deciduous) {
			v_snow_climate.zw = season_leaf_state(relative_base, (tree_seed(relative_base, 71u) - 0.5) * SEASON_TREE_JITTER,
				spring_shift);
		}

		// Dirección hacia el observador en espacio del objeto, desde el centro de la copa.
		mat3 basis = mat3(MODEL_MATRIX);
		vec3 center_world = (MODEL_MATRIX * vec4(center, 1.0)).xyz;
		vec3 to_viewer = IN_SHADOW_PASS ? -CAMERA_DIRECTION_WORLD : CAMERA_POSITION_WORLD - center_world;
		vec3 local = vec3(dot(basis[0], to_viewer) / dot(basis[0], basis[0]),
			dot(basis[1], to_viewer) / dot(basis[1], basis[1]),
			dot(basis[2], to_viewer) / dot(basis[2], basis[2]));
		vec3 d = normalize(local);
		d.y = max(d.y, 0.0);
		d = normalize(d + vec3(0.0, 0.0001, 0.0));

		vec3 right;
		vec3 up;
		oct_frame_basis(d, right, up);
		vec2 corner = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y * 2.0);
		vec3 offset = (right * corner.x + up * corner.y) * radius;
		// Adelantado hacia el observador: el quad pasa por el centro de la copa y, visto desde
		// arriba, el terreno recortaba la parte baja del árbol.
		// En el pase de sombras el quad mira a la luz (ver shadow_retreat).
		VERTEX = center + offset + d * (radius * (IN_SHADOW_PASS ? -shadow_retreat : 0.25));
		NORMAL = d;

		// Desde arriba el azimut del quad cambia muy deprisa. Amortiguar el trazo
		// antes de que oct_frame_basis cambie de eje de referencia.
		v_tint = vec4(tint, 1.0 - smoothstep(0.85, 0.998, d.y));
		vec2 grid = hemi_oct_encode(d) * float(frames - 1);
		vec2 cell0 = clamp(floor(grid), vec2(0.0), vec2(float(frames - 2)));
		vec2 f = clamp(grid - cell0, 0.0, 1.0);
		vec3 rel = VERTEX - center;
		vec2 s0;
		if (IN_SHADOW_PASS) {
			// El peso bilineal máximo elige en cada eje la celda más cercana.
			// En empate conservar la primera, igual que al comparar los cuatro pesos.
			v_cell = cell0 + vec2(greaterThan(f, vec2(0.5)));
			v_uv01.xy = frame_ray(v_cell, rel, d, s0);
		} else {
			v_cell = cell0;
			// El peso cae a cero antes del borde para omitir lecturas marginales.
			vec4 w = vec4((1.0 - f.x) * (1.0 - f.y), f.x * (1.0 - f.y), (1.0 - f.x) * f.y, f.x * f.y);
			w = max(w - 0.055, vec4(0.0));
			v_weights = w * (0.25 + w);
			v_weights /= dot(v_weights, vec4(1.0));
			// El patrón se ancla al quad y varía por pie, nunca a la pantalla.
			UV = UV * 4.0 + vec2(seed, hue);
			vec2 s1;
			vec2 s2;
			vec2 s3;
			v_uv01 = vec4(frame_ray(cell0, rel, d, s0), frame_ray(cell0 + vec2(1.0, 0.0), rel, d, s1));
			v_uv23 = vec4(frame_ray(cell0 + vec2(0.0, 1.0), rel, d, s2), frame_ray(cell0 + vec2(1.0), rel, d, s3));
			v_slope01 = vec4(s0, s1);
			v_slope23 = vec4(s2, s3);
		}

		vertex_position_global = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		planet_normal = normalize(vertex_position_global - planet_position);
		mat3 model_view = mat3(MODELVIEW_MATRIX);
		v_basis_x = model_view[0];
		v_basis_y = model_view[1];
		v_basis_z = model_view[2];
	}
}

// season: 0 = sin estaciones (solo el atlas con hoja), 1 = mezcla por manchas, 2 = solo el atlas
// sin hoja. leaf_stage acumula (etapa de otoño, peso) de los píxeles de hoja.
// parallax: desplazamiento de la uv por la profundidad del punto de la copa (frame_ray × la
// profundidad leída en la vista dominante); vec2(0) = sin paralaje (sombras).
// depth acumula la profundidad codificada del punto leído, ponderada como el color.
void sample_frame(vec2 cell, vec2 uv, vec2 parallax, float weight, int season, vec2 state, inout vec4 color,
		inout vec4 normal_ao, inout vec2 leaf_stage, inout float depth) {
	if (weight <= 0.0) {
		return;
	}
	uv += parallax;
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
		return;
	}
	vec2 atlas_uv = (cell + uv) / float(frames);
	vec4 c;
	vec4 n;
	float leaf = 0.0;
	float stage = 0.0;
	if (season == 2) {
		c = texture(bare_albedo_atlas, atlas_uv);
		n = texture(bare_normal_atlas, atlas_uv);
	} else {
		c = texture(albedo_atlas, atlas_uv);
		n = texture(normal_atlas, atlas_uv);
		if (season == 1) {
			// Las tarjetas son manchas de ruido en la vista, del tamaño de un ramillete.
			float noise = climate_value_noise(vec3(uv * SEASON_IMPOSTOR_CELLS, dot(cell, vec2(1.0, 8.0)) * 3.7));
			vec3 card = season_card(state, clamp((noise - 0.5) * 1.8 + 0.5, 0.0, 0.999));
			leaf = season_leaf_mask(c.rgb, leaf_mask_edges);
			if (leaf > 0.5 && card.x < 0.5) {
				c = texture(bare_albedo_atlas, atlas_uv);
				n = texture(bare_normal_atlas, atlas_uv);
				leaf = 0.0;
			}
			stage = card.y;
		}
	}
	float w = weight * c.a;
	color.rgb += c.rgb * w;
	color.a += w;
	// Cerca del pliegue octaédrico, dos normales vecinas pueden estar en
	// extremos opuestos del atlas RG. Mezclar direcciones en espacio local.
	normal_ao += vec4(oct_normal_decode(n.xy), n.z) * w;
	leaf_stage += vec2(stage, 1.0) * leaf * w;
	depth += n.w * w;
}

void fragment() {
	vec4 color = vec4(0.0);
	vec4 normal_ao = vec4(0.0);
	vec2 leaf_stage = vec2(0.0);
	float depth = 0.0;
	vec2 state = v_snow_climate.zw;
	int season = 0;
	float cover = 1.0;
	if (deciduous && (state.x < 2.0 || state.y > 0.0)) {
		cover = season_leaf_cover(state);
		season = cover <= 0.0 ? 2 : 1;
	}
	if (IN_SHADOW_PASS) {
		// En la sombra basta la silueta del frame que más pesa. Las cuatro lecturas del atlas
		// por fragmento eran ~1,6 ms de GPU en un bosque (miles de quads recortados por alfa en
		// las cascadas), sin diferencia visible en la sombra.
		sample_frame(v_cell, v_uv01.xy, vec2(0.0), 1.0, season, state, color, normal_ao, leaf_stage, depth);
	} else {
		// La profundidad del punto de la copa se lee una vez, en la vista que más pesa y donde el
		// rayo cruza su plano. Vale para las cuatro: las vecinas están a menos de ~25°. Leerla en
		// cada vista costaba +22 % en el bosque visto desde arriba (casi todo impostores).
		vec2 cell = v_cell;
		vec2 uv = v_uv01.xy;
		float best = v_weights.x;
		if (v_weights.y > best) { best = v_weights.y; cell = v_cell + vec2(1.0, 0.0); uv = v_uv01.zw; }
		if (v_weights.z > best) { best = v_weights.z; cell = v_cell + vec2(0.0, 1.0); uv = v_uv23.xy; }
		if (v_weights.w > best) { cell = v_cell + vec2(1.0); uv = v_uv23.zw; }
		float h = 0.0;
		if (depth_parallax) {
			vec2 guess_uv = (cell + clamp(uv, vec2(0.0), vec2(1.0))) / float(frames);
			h = (season == 2 ? texture(bare_normal_atlas, guess_uv).a : texture(normal_atlas, guess_uv).a) - 0.5;
		}
		sample_frame(v_cell, v_uv01.xy, v_slope01.xy * h, v_weights.x, season, state, color, normal_ao, leaf_stage, depth);
		sample_frame(v_cell + vec2(1.0, 0.0), v_uv01.zw, v_slope01.zw * h, v_weights.y, season, state, color, normal_ao, leaf_stage, depth);
		sample_frame(v_cell + vec2(0.0, 1.0), v_uv23.xy, v_slope23.xy * h, v_weights.z, season, state, color, normal_ao, leaf_stage, depth);
		sample_frame(v_cell + vec2(1.0), v_uv23.zw, v_slope23.zw * h, v_weights.w, season, state, color, normal_ao, leaf_stage, depth);
	}
	// Dos vistas no siempre coinciden en las ramas finas. Compensar la
	// cobertura perdida al mezclarlas, sobre todo en el atlas sin hojas.
	float cutoff = alpha_scissor_threshold * mix(1.0, 0.86, cover);
	if (!IN_SHADOW_PASS) {
		float dominant = max(max(v_weights.x, v_weights.y), max(v_weights.z, v_weights.w));
		cutoff *= mix(0.72, 1.0, cover) * mix(0.64, 1.0, dominant);
	}
	if (color.a < cutoff || color.a <= 0.0) {
		discard;
	}
	if (IN_SHADOW_PASS) {
		float noise = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
		if (noise > shadow_density) {
			discard;
		}
	}
	color.rgb /= color.a;
	float crown_ao = normal_ao.w / color.a;
	if (!IN_SHADOW_PASS) {
		// Punto de la copa en el rayo: el quad está adelantado 0,25 radios; la profundidad
		// codificada 0,5 es el plano del centro y cada 0,5 un radio hacia la vista.
		float behind_quad = radius * (0.25 - (depth / color.a - 0.5) * 2.0);
		LIGHT_VERTEX = VERTEX + normalize(VERTEX) * behind_quad * length(v_basis_x);
	}
	vec3 n_object = dot(normal_ao.xyz, normal_ao.xyz) > 0.000001
		? normalize(normal_ao.xyz) : vec3(0.0, 1.0, 0.0);
	NORMAL = normalize(mat3(v_basis_x, v_basis_y, v_basis_z) * n_object);
	ALBEDO = color.rgb * v_tint.rgb;
	float leaf = 0.0;
	if (!IN_SHADOW_PASS && cover > 0.0) {
		leaf = smoothstep(-0.005, 0.018, color.g - color.r) * cover;
		// Recuperar variación de luz a la escala de la ramita. El filtro
		// la promedia a distancia y conserva el tono de la especie.
		float detail = (texture(leaf_clusters, UV).r - 0.5) * v_tint.a;
		vec3 tone = tree_leaf_palette(n_object.y, crown_ao, detail);
		ALBEDO *= mix(vec3(1.0), tone * vec3(0.84, 0.95, 1.06) * (1.0 + detail), leaf);
	}
	if (leaf_stage.y > 0.0) {
		vec3 card = vec3(1.0, leaf_stage.x / leaf_stage.y, clamp(2.0 - state.x, 0.0, 1.0));
		vec3 leaf_color = season_leaf_color(ALBEDO, card, autumn_early.rgb, autumn_late.rgb,
			autumn_withered.rgb, vec2(leaf_luma_ref, leaf_chroma_ref));
		if (blossom_color.a > 0.0) {
			// Sin tarjetas: la media entre el color de la flor y el blanco.
			vec3 flower = mix(blossom_color.rgb, SEASON_BLOSSOM_WHITE, 0.35);
			leaf_color = mix(leaf_color, season_flower_color(ALBEDO, flower, leaf_luma_ref),
				season_blossom(state.x));
		}
		ALBEDO = mix(ALBEDO, leaf_color, leaf_stage.y / color.a);
	}
	// Sin grano: a esta distancia cada árbol son pocos píxeles y la media es la que cuenta.
	float snow = climate_surface_snow(v_snow_climate.x, n_object.y + 0.12, v_snow_climate.y) * 0.85;
	ALBEDO = mix(ALBEDO, CLIMATE_SNOW_ALBEDO, snow);
	v_ao_snow_leaf = vec3(mix(1.0, crown_ao, ao_strength), snow, leaf * (1.0 - snow));
	AO = v_ao_snow_leaf.x;
	AO_LIGHT_AFFECT = 0.0;
	ROUGHNESS = 0.8;
	SPECULAR = 0.1;
	// El descarte del relevo va después de leer las texturas: con un píxel del bloque de 2 × 2 ya
	// descartado, las derivadas de los demás quedan sin definir, se leía el mipmap más pequeño y su
	// alfa no pasaba el corte. A mitad del relevo la copa perdía el 57 % de sus píxeles.
	if (tree_band_discard(v_band, FRAGCOORD.xy)) {
		discard;
	}
}

void light() {
	// El mismo modelo que tree_foliage_body.gdshaderinc (salvo el especular, que en una silueta
	// promediada no tiene sentido): cualquier diferencia se ve como un salto de tono en el relevo.
	float ndl = dot(NORMAL, LIGHT);
	float wrapped = max(ndl + diffuse_wrap, 0.0) / (1.0 + diffuse_wrap);
	float toward_sun = max(dot(VIEW, -LIGHT), 0.0);
	float transmission = pow(toward_sun, transmission_sharpness)
		* mix(max(-ndl, 0.0), 1.0, 0.4) * transmission_strength * (1.0 - v_ao_snow_leaf.y);
	float day = LIGHT_IS_DIRECTIONAL
		? planet_light_visibility(normalize((VIEW_MATRIX * vec4(planet_normal, 0.0)).xyz), LIGHT)
		: 1.0;
	float occlusion = mix(1.0, v_ao_snow_leaf.x, direct_occlusion);
	vec3 light_energy = LIGHT_COLOR * day / PI;
	// Solo el sol y la luna: en las luces locales ATTENUATION es también la caída con la
	// distancia, y saltársela iluminaba las hojas en recuadros de la rejilla de luces (las
	// setas de cueva, bajo tierra, teñían de amarillo el follaje de encima).
	float transmitted = LIGHT_IS_DIRECTIONAL ? mix(ATTENUATION, 1.0, transmission_through_shadow) : ATTENUATION;
	float direct = toon_direct(wrapped, ATTENUATION, toon_shadow_floor, LIGHT_IS_DIRECTIONAL);
	vec3 diffuse = LIGHT_IS_DIRECTIONAL ? tree_leaf_light(direct, v_ao_snow_leaf.x, v_ao_snow_leaf.z) : vec3(direct);
	DIFFUSE_LIGHT += diffuse * occlusion * light_energy
		+ transmission * transmission_color.rgb * v_ao_snow_leaf.x * transmitted * light_energy;
}
