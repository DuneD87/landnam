// Dos vistas de un grupo de matas. COLOR.r elige lateral (aspa) o cenital.
// El atlas compartido de la Tierra guarda el recorrido de la hoja en gris.
// Las tarjetas antiguas horneadas en ejecución guardan el albedo directamente.
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_burley, alpha_to_coverage;

#include "res://shaders/lib/planet_lighting.gdshaderinc"

#include "res://shaders/lib/season.gdshaderinc"
#include "res://shaders/lib/wind_globals.gdshaderinc"
global uniform vec3 u_world_offset;
#include "res://shaders/lib/settlement_streets.gdshaderinc"
#include "res://shaders/lib/farmland.gdshaderinc"

uniform bool use_meadow_field = false;
uniform sampler3D meadow_field : repeat_enable, filter_linear;
global uniform vec3 grass_wind_offset;
uniform vec3 wind_direction;
uniform float wind_speed = 0.2;
uniform float wind_sheen = 0.15;
uniform vec4 base_color : source_color;
uniform vec4 tip_color : source_color;
uniform vec4 ground_tint : source_color;
uniform float ground_tint_amount = 0.52;
uniform float base_occlusion = 0.38;
uniform float meadow_value = 0.24;
uniform float transmission_strength = 0.76;
uniform float patch_width = 1.0;
uniform float fade_in_start = 64.0;
uniform float fade_in_end = 88.0;
uniform float fade_end = 160.0;

uniform sampler2DArray patch_atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform float alpha_scissor_threshold : hint_range(0.0, 1.0, 0.01) = 0.25;

// Con el atlas compartido fade_start marca la salida. En la ruta antigua, la entrada.
uniform float fade_start : hint_range(0.0, 3000.0, 1.0) = 70.0;
uniform float fade_width : hint_range(1.0, 1000.0, 1.0) = 40.0;

// El quad horizontal solo funciona si se mira desde arriba: rasante se ve de canto,
// la textura cenital se comprime en pantalla y queda un borrón horizontal. Se apaga
// por ángulo (|cos| entre la vista y el "arriba" radial) y deja el trabajo al aspa.
uniform float ground_fade_min : hint_range(0.0, 1.0, 0.01) = 0.10;
uniform float ground_fade_max : hint_range(0.0, 1.0, 0.01) = 0.35;

// Diagnóstico: apagar un quad para ver cuál sostiene realmente la imagen.
uniform float cross_enabled : hint_range(0.0, 1.0, 1.0) = 1.0;
uniform float ground_enabled : hint_range(0.0, 1.0, 1.0) = 1.0;
// 0 = normal | 1 = aspa roja / suelo azul | 2 = UV en color (rojo=u, verde=v):
// si el mapeo estuviera deformado, el degradado saldría comprimido en un eje |
// 3 = sin recorte de alfa: enseña el rectángulo entero que ocupa la textura.
// Los modos 1 y 2 salen por EMISSION, sin iluminar, para que se lean a cualquier hora.
uniform int debug_mode : hint_range(0, 3, 1) = 0;

varying flat float atlas_layer;
varying flat vec3 tint;
varying flat vec2 season;
varying flat float snow;
varying flat float dryness;

float meadow_noise(vec3 p) {
	vec3 f = fract(p);
	return textureLod(meadow_field, (floor(p) + f*f*(3.0 - 2.0*f) + 0.5) / 32.0, 0.0).r;
}

void vertex() {
	vec3 base = MODEL_MATRIX[3].xyz;
	atlas_layer = step(0.5, COLOR.r);

	vec3 to_cam = MAIN_CAM_INV_VIEW_MATRIX[3].xyz - base;
	vec3 relative = base - planet_position;
	vec3 up = normalize(relative);
	float dist = length(to_cam);
	float visible = use_meadow_field
		? smoothstep(fade_in_start, fade_in_end, dist) * (1.0 - smoothstep(fade_start, fade_end, dist))
		: smoothstep(fade_start, fade_start + max(fade_width, 0.001), dist);
	float angle = abs(dot(to_cam, up)) / max(dist, 0.001);
	float ground_w = smoothstep(ground_fade_min, ground_fade_max, angle);
	float weight = mix(cross_enabled * (1.0 - smoothstep(0.65, 0.97, angle)),
		ground_enabled * ground_w, atlas_layer);
	if (visible * weight <= 0.0) {
		VERTEX = vec3(0.0);
	} else if (use_meadow_field) {
		// El mismo campo de color y las mismas ráfagas que en grass_wind.
		float a = meadow_noise(relative / 26.0);
		float b = meadow_noise(relative / 7.8 + vec3(17.3, 5.1, 9.7));
		float detail = smoothstep(0.28, 0.72, b);
		float hue = mix(smoothstep(0.28, 0.72, a), detail, 0.3);
		float dry = smoothstep(0.56, 0.70, mix(a, b, 0.3));
		season = season_meadow_state(relative);
		dryness = dry * 0.5 * (1.0 - season.y);
		snow = climate_snow_cover(climate_snow_coldness(relative));
		float gust = smoothstep(0.31, 0.74, meadow_noise((relative - grass_wind_offset) * 0.125));
		tint = mix(vec3(0.84, 1.0, 0.91), vec3(1.14, 1.045, 0.77), hue)
			* (1.0 + (hue - 0.5) * meadow_value + gust * wind_sheen * wind_gain * wind_speed);
		// Ampliar la huella cenital al dejar de verse las aspas de perfil.
		VERTEX.xz *= patch_width * (1.0 + atlas_layer * 0.30 * ground_w);
		VERTEX.y *= (1.0 - 0.24 * detail - 0.12 * dry) * (1.0 - 0.2 * smoothstep(0.6, 1.0, season.x));
		vec2 wind = vec2(dot(wind_direction, normalize(MODEL_MATRIX[0].xyz)),
			dot(wind_direction, normalize(MODEL_MATRIX[2].xyz)));
		VERTEX.xz += wind * wind_speed * wind_gain * (0.25 + gust) * VERTEX.y;
		VERTEX.y -= 0.055 + 0.35 * snow;
		VERTEX *= sqrt(visible) * weight;
		if (settlement_street_edge(base + u_world_offset) < -0.4 || farmland_tilled(base + u_world_offset)) {
			VERTEX = vec3(0.0);
		}
	} else {
		VERTEX *= visible * weight;
	}

	NORMAL = vec3(0.0, 1.0, 0.0);

	vertex_position_global = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	planet_normal = up;
}

void fragment() {
	vec4 tex = texture(patch_atlas, vec3(UV, atlas_layer));
	// Recorte nativo: con MSAA suaviza la silueta por cobertura; sin MSAA sigue
	// recortando el fondo. No descartar antes los píxeles que el MSAA necesita.
	ALPHA = debug_mode >= 2 ? 1.0 : tex.a;
	// Al reducirse a unos pocos píxeles, el filtrado entre dos mips
	// vuelve a diluir las puntas aunque cada mip conserve su cobertura.
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor_threshold - (use_meadow_field ? 0.055 : 0.0);
	// Godot suma EDGE al umbral de recorte. 0 mantiene el borde en el mismo
	// alfa con el que se preservó la cobertura, sin erosionar otra vez los mips.
	ALPHA_ANTIALIASING_EDGE = 0.0;
	// Los mips ya conservan cobertura al hornearse. Coordenadas normalizadas
	// evitan aplicar además el refuerzo de alfa por mip del antialiasing de Godot.
	ALPHA_TEXTURE_COORDINATE = UV;

	vec3 debug_col = vec3(0.0);
	if (debug_mode == 1) {
		debug_col = mix(vec3(1.0, 0.0, 0.0), vec3(0.0, 0.3, 1.0), atlas_layer);
	} else if (debug_mode == 2) {
		debug_col = vec3(UV, 0.0);
	}
	bool is_debug = debug_mode == 1 || debug_mode == 2;

	// El reverso del aspa recibe luz por arriba igual que el anverso.
	NORMAL = normalize((VIEW_MATRIX * vec4(planet_normal, 0.0)).xyz);
	vec3 albedo = tex.rgb;
	if (use_meadow_field) {
		float blade = smoothstep(0.0, 0.70, tex.r);
		float root = 1.0 - smoothstep(0.0, 0.5, tex.r);
		albedo = mix(base_color.rgb, tip_color.rgb, blade);
		albedo = mix(albedo, vec3(0.39, 0.37, 0.13), dryness * blade) * tint;
		albedo = season_meadow_color(mix(albedo, ground_tint.rgb, ground_tint_amount), season);
		albedo = mix(albedo, ground_tint.rgb, root * ground_tint_amount);
		albedo = mix(albedo, CLIMATE_SNOW_ALBEDO, snow * blade);
		AO = 1.0 - root * base_occlusion;
	}
	ALBEDO = is_debug ? vec3(0.0) : albedo;
	EMISSION = debug_col;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

void light() {
	// Difuso envolvente y transmisión de la pradera, con la normal media radial.
	float day = LIGHT_IS_DIRECTIONAL ? planet_light_visibility(NORMAL, LIGHT) : 1.0;
	float wrapped = max(dot(NORMAL, LIGHT) + 0.42, 0.0) / 1.42;
	float direct = toon_direct(wrapped, ATTENUATION, toon_shadow_floor, LIGHT_IS_DIRECTIONAL) / 1.42;
	float back = pow(max(dot(VIEW, -LIGHT), 0.0), 3.0) * transmission_strength * 0.26;
	float scatter = LIGHT_IS_DIRECTIONAL ? (1.0 - wrapped * ATTENUATION) * 0.06 : 0.0;
	DIFFUSE_LIGHT += (direct + scatter + back * ATTENUATION) * LIGHT_COLOR * day / PI;
}
