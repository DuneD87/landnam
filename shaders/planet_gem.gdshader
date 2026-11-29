shader_type spatial;
// Vetas de gemas de las cuevas (scenes/planet/planet_items/rocks/gem_*.tscn): una roca de
// ProceduralRock con la piedra de las rocas grandes por fuera y cristales de la gema metidos en ella.
//
// - La roca madre es la de planet_rock (bumpy_worn_ground × 0,55, triplanar en los ejes de la roca),
//   más oscura: en la cueva solo la ve la antorcha.
// - Los cristales son celdas de Voronoi 3D en metros de la roca (crystal_size). Por fuera (COLOR.g = 1,
//   la cara curtida) solo asoma la fracción crystal_amount de las celdas; en las caras que deja un corte
//   al picarla (COLOR.g = 0), core_amount: al partirla sale el interior lleno, como una geoda.
// - Cada cristal tiene su cara: la normal se ladea por celda (facet_tilt), así que al moverse con la
//   antorcha unos se encienden y otros se apagan. Más claros en el centro que en el borde de la celda.
// - Destello de la antorcha: un especular Blinn-Phong solo con las luces que no son el sol y solo en los
//   cristales (light() lo distingue por la rugosidad). El light() planetario no calcula especular, y
//   con el sol quemaría las caras a blanco; dentro de la cueva el sol no llega.
// - glow: una brasa propia muy floja, para que una veta se intuya en la oscuridad antes de alumbrarla.
// - Reflejo de la antorcha de lejos: la luz de verdad no pasa de su alcance (12 m, 19 m alzada) y la
//   galería queda negra, pero el jugador publica dónde está su fuego (global torch_light, ver
//   PlayerController._publish_torch_light) y aquí cada cristal lo refleja hacia la cámara como
//   emisión, con una caída suave (torch_reach): de lejos se ven puntos de color que centellean al
//   moverse, como ojos en la oscuridad, y la roca de alrededor sigue negra. Sin sombras: el fuego va
//   junto a la cámara, así que lo que ve la cámara lo ve el fuego.

render_mode depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/lib/planet_lighting.gdshaderinc"

const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);
// Por debajo de esta rugosidad, light() lo trata como cristal (los cristales van a gem_roughness).
const float GEM_ROUGH_GATE = 0.4;

group_uniforms stone;
uniform sampler2D texture_albedo : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D texture_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
// R = rugosidad, G = oclusión, B = altura del relieve.
uniform sampler2D texture_rah : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float texture_scale = 0.4;
uniform float albedo_gain = 0.42;
uniform vec3 albedo_tint = vec3(1.0, 0.98, 0.95);
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform float cavity_strength : hint_range(0.0, 1.0) = 1.0;
uniform float texture_ao_strength : hint_range(0.0, 1.0) = 0.8;
uniform float direct_ao : hint_range(0.0, 1.0) = 0.35;

group_uniforms gem;
uniform vec3 gem_color : source_color = vec3(0.85, 0.9, 0.95);
// Variación de tono de un cristal a otro (hacia gem_color_alt).
uniform vec3 gem_color_alt : source_color = vec3(0.7, 0.75, 0.85);
// Tamaño de los cristales (m).
uniform float crystal_size = 0.18;
// Fracción de celdas que son cristal por fuera y en las caras del corte.
uniform float crystal_amount : hint_range(0.0, 1.0) = 0.35;
uniform float core_amount : hint_range(0.0, 1.0) = 0.8;
// Cuánto se ladea la cara de cada cristal.
uniform float facet_tilt : hint_range(0.0, 1.5) = 0.55;
// Claro en el centro del cristal y oscuro en la junta con el vecino.
uniform float inner_light : hint_range(0.0, 2.0) = 0.6;
uniform float gem_roughness : hint_range(0.02, 0.4) = 0.12;
// Destello con la luz de la antorcha.
uniform float sparkle_strength = 6.0;
uniform float sparkle_power = 90.0;
uniform float glow : hint_range(0.0, 1.0) = 0.03;
// Reflejo de la antorcha de lejos: destello de cada cara, color de fondo del cristal y distancia (m) a
// la que se queda en la mitad.
uniform float torch_glint = 4.0;
uniform float torch_glint_power = 40.0;
uniform float torch_catch = 0.35;
uniform float torch_reach = 22.0;
uniform vec3 torch_tint = vec3(1.0, 0.7, 0.42);
group_uniforms;

// xyz: el fuego que lleva el jugador en la mano; w: su brillo (0 sin fuego).
global uniform vec4 torch_light;

// Dónde queda la malla de un trozo dentro de la roca entera (RockFracture la recentra en su
// centroide): los trozos siguen con sus cristales en el mismo sitio.
instance uniform vec3 rock_offset;

varying vec3 v_rock_pos;
varying vec3 v_rock_normal;

vec3 hash3(vec3 p) {
	p = vec3(dot(p, vec3(127.1, 311.7, 74.7)), dot(p, vec3(269.5, 183.3, 246.1)),
		dot(p, vec3(113.5, 271.9, 124.6)));
	return fract(sin(p) * 43758.5453);
}

// Voronoi 3D: x = distancia al punto más cercano, y = al segundo; rand = el azar de su celda.
vec2 voronoi(vec3 p, out vec3 rand) {
	vec3 cell = floor(p);
	vec3 local = fract(p);
	float f1 = 8.0;
	float f2 = 8.0;
	rand = vec3(0.0);
	for (int z = -1; z <= 1; z++) {
		for (int y = -1; y <= 1; y++) {
			for (int x = -1; x <= 1; x++) {
				vec3 o = vec3(float(x), float(y), float(z));
				vec3 h = hash3(cell + o);
				float d = length(o + h - local);
				if (d < f1) {
					f2 = f1;
					f1 = d;
					rand = hash3(cell + o + 17.0);
				} else if (d < f2) {
					f2 = d;
				}
			}
		}
	}
	return vec2(f1, f2);
}

void vertex() {
	vec3 scale = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	v_rock_pos = (VERTEX + rock_offset) * scale;
	v_rock_normal = NORMAL;
	vertex_position_global = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	planet_normal = normalize(vertex_position_global - planet_position);
}

void fragment() {
	vec3 n_geo = normalize(v_rock_normal);
	vec3 w = pow(abs(n_geo), vec3(4.0));
	w /= w.x + w.y + w.z;
	vec3 s = vec3(n_geo.x < 0.0 ? -1.0 : 1.0, n_geo.y < 0.0 ? -1.0 : 1.0, n_geo.z < 0.0 ? -1.0 : 1.0);
	vec3 p = v_rock_pos * texture_scale;
	vec2 uv_x = vec2(-p.z * s.x, -p.y);
	vec2 uv_y = vec2(p.x * s.y, p.z);
	vec2 uv_z = vec2(p.x * s.z, -p.y);

	vec3 color = texture(texture_albedo, uv_x).rgb * w.x + texture(texture_albedo, uv_y).rgb * w.y
		+ texture(texture_albedo, uv_z).rgb * w.z;
	color *= albedo_tint * albedo_gain;
	vec3 rah = texture(texture_rah, uv_x).rgb * w.x + texture(texture_rah, uv_y).rgb * w.y
		+ texture(texture_rah, uv_z).rgb * w.z;
	float rough = max(rah.r, GEM_ROUGH_GATE + 0.1);

	vec3 tx = texture(texture_normal, uv_x).rgb * 2.0 - 1.0;
	vec3 ty = texture(texture_normal, uv_y).rgb * 2.0 - 1.0;
	vec3 tz = texture(texture_normal, uv_z).rgb * 2.0 - 1.0;
	tx.xy *= normal_strength;
	ty.xy *= normal_strength;
	tz.xy *= normal_strength;
	vec3 nx = vec3(abs(tx.z) * n_geo.x, tx.y + n_geo.y, -s.x * tx.x + n_geo.z);
	vec3 ny = vec3(s.y * ty.x + n_geo.x, abs(ty.z) * n_geo.y, -ty.y + n_geo.z);
	vec3 nz = vec3(s.z * tz.x + n_geo.x, tz.y + n_geo.y, abs(tz.z) * n_geo.z);
	vec3 n = normalize(nx * w.x + ny * w.y + nz * w.z);
	float ao = mix(1.0, rah.g, texture_ao_strength) * mix(1.0, COLOR.r, cavity_strength);

	// Cristales: por fuera los que asoman, en el corte casi todo.
	vec3 rand;
	vec2 f = voronoi(v_rock_pos / max(crystal_size, 0.01), rand);
	float amount = mix(core_amount, crystal_amount, clamp(COLOR.g, 0.0, 1.0));
	float edge = f.y - f.x;
	float crystal = (1.0 - step(amount, rand.x)) * smoothstep(0.02, 0.08, edge);
	if (crystal > 0.0) {
		float inner = smoothstep(0.05, 0.6, edge);
		vec3 gem = mix(gem_color, gem_color_alt, rand.y) * (0.75 + rand.z * 0.5);
		gem *= mix(1.0 - inner_light * 0.5, 1.0 + inner_light * 0.5, inner);
		color = mix(color, gem, crystal);
		vec3 tilt = (rand * 2.0 - 1.0) * facet_tilt;
		n = normalize(mix(n, normalize(n_geo + tilt), crystal));
		rough = mix(rough, gem_roughness, crystal);
		ao = mix(ao, 1.0, crystal * 0.6);
		EMISSION = gem * glow * crystal * (0.4 + 0.6 * inner);
		if (torch_light.w > 0.0) {
			vec3 to_torch = torch_light.xyz - vertex_position_global;
			float dist = max(length(to_torch), 0.01);
			vec3 l = to_torch / dist;
			vec3 v = normalize(CAMERA_POSITION_WORLD - vertex_position_global);
			vec3 world_n = normalize(MODEL_NORMAL_MATRIX * n);
			float facing = max(dot(world_n, l), 0.0);
			float glint = pow(max(dot(world_n, normalize(l + v)), 0.0), torch_glint_power) * facing;
			float reach = 1.0 / (1.0 + dist * dist / (torch_reach * torch_reach));
			vec3 lit = torch_tint * torch_light.w * reach * crystal;
			// El tono de la gema a todo brillo: el granate, oscuro de albedo, también se enciende.
			vec3 hue = gem / max(max(gem.r, gem.g), max(gem.b, 0.001));
			EMISSION += lit * (glint * torch_glint * (0.5 + 0.5 * inner) * mix(vec3(1.0), hue, 0.6)
				+ hue * torch_catch * (0.3 + 0.7 * facing));
		}
	}

	ALBEDO = color;
	ROUGHNESS = rough;
	METALLIC = 0.0;
	SPECULAR = 0.0;
	AO = ao;
	AO_LIGHT_AFFECT = direct_ao;
	NORMAL = normalize(mat3(VIEW_MATRIX) * (MODEL_NORMAL_MATRIX * n));
}

void light() {
	vec3 up_view = normalize((VIEW_MATRIX * vec4(planet_normal, 0.0)).xyz);
	vec3 d, s;
	compute_planet_light(
		NORMAL, VIEW, LIGHT, LIGHT_COLOR, ATTENUATION,
		ALBEDO, METALLIC, ROUGHNESS, 0.0,
		up_view, LIGHT_IS_DIRECTIONAL, 0.0, d, s);
	DIFFUSE_LIGHT += d;
	SPECULAR_LIGHT += s;
	// Destello de la antorcha en los cristales.
	if (!LIGHT_IS_DIRECTIONAL && ROUGHNESS < GEM_ROUGH_GATE) {
		vec3 h = normalize(LIGHT + VIEW);
		float n_dot_l = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
		float glint = pow(clamp(dot(NORMAL, h), 0.0, 1.0), sparkle_power) * n_dot_l;
		SPECULAR_LIGHT += glint * sparkle_strength * ATTENUATION * LIGHT_COLOR / PI;
	}
}
