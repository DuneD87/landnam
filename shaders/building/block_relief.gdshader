shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Materiales de bloque con relieve (ORMMaterial3D con heightmap) en las mallas de chunk. Sustituye al
// shader que Godot genera para esos materiales y recorta la silueta: si el rayo de parallax sale de la
// cara por una arista que da al aire antes de tocar el relieve, el píxel se descarta. La arista se ve
// mordida como la textura (juntas, piedras que asoman, vetas) en vez de como un corte recto.
//
// El parallax es de hondura real (el desplazamiento crece como 1 / cos del ángulo de la vista), no el
// de Godot, que lo limita a heightmap_scale: mirando de canto, que es como se ve una silueta, ese tope
// se escorza a unos píxeles y la arista seguía recta. Termina con un refinado binario, que además
// quita los escalones entre capas que se veían en las caras al mirarlas de lado.
//
// Los límites de cada cara llegan en CUSTOM0 (MeshBuffers.use_edges): u_min, u_max, v_min, v_max en
// el espacio de la UV planar, en metros; los lados que no recortan, a ±EDGE_OPEN. Un rayo solo puede
// cruzar una arista cuando la cara de al lado queda de espaldas a la cámara, así que el recorte solo
// actúa en las siluetas (contra el cielo, el terreno o lo que haya detrás). La mordida más honda es la
// hondura del relieve: heightmap_scale / 100 / uv1_scale metros (ChunkMeshBuilder.relief_depth_scale).
//
// Eso vale para las esquinas de 90°. Donde la superficie se dobla menos (135°: un cubo junto a la cara
// diagonal de una rampa, los ingletes de las murallas) el rayo cruza la arista también con las dos caras
// de frente, y descartar abriría una rendija de cielo en la esquina. CUSTOM1 trae por lado el doblez,
// cot(ángulo) / BEND_RANGE, y ese lado solo recorta cuando la otra cara da la espalda a la cámara.
//
// El material lo arma ChunkMeshBuilder.relief_material a partir del ORMMaterial3D.

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D texture_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool vertex_color_albedo = true;
uniform sampler2D texture_orm : hint_roughness_g, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool normal_enabled = true;
uniform sampler2D texture_normal : hint_roughness_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float normal_scale = 1.0;
uniform bool ao_enabled = true;
uniform float ao_light_affect = 0.0;
uniform sampler2D texture_heightmap : hint_default_black, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float heightmap_scale = 5.0;
uniform int heightmap_min_layers = 8;
uniform int heightmap_max_layers = 16;
uniform vec2 uv1_scale = vec2(1.0);
// Recortar también al pintar sombras: la sombra de una arista recortada sale igual de mordida.
uniform bool shadow_silhouette = true;
// Coseno mínimo de la vista con la normal: tope del recorrido del rayo mirando muy de canto (a 0,65,
// 1,5 veces la hondura; ChunkMeshBuilder.RELIEF_MIN_VIEW_COS).
uniform float min_view_cos = 0.65;
// Depuración: 1 pinta en rojo donde el rayo puede salir de la cara y en verde lo que se recortaría
// (sin descartarlo).
uniform int debug_view = 0;

const float EDGE_OPEN = 1.0e4;
const int MAX_STEPS = 64;
const int REFINE_STEPS = 5;
const float BEND_RANGE = 4.0;

varying vec4 edge_bounds;
varying vec4 edge_bend;

void vertex() {
	// Una malla sin CUSTOM0 lo trae a cero: sin recorte, en vez de descartarlo todo.
	edge_bounds = all(equal(CUSTOM0, vec4(0.0))) ? vec4(-EDGE_OPEN, EDGE_OPEN, -EDGE_OPEN, EDGE_OPEN) : CUSTOM0;
	edge_bend = CUSTOM1 * BEND_RANGE;
}

float relief_depth(vec2 p, vec2 gx, vec2 gy) {
	return 1.0 - textureGrad(texture_heightmap, p, gx, gy).r;
}

// Desplazamiento del rayo en base_uv hasta el fondo del relieve.
vec2 relief_reach(vec3 view_dir) {
	return view_dir.xy / max(view_dir.z, min_view_cos) * heightmap_scale * 0.01;
}

// Parallax por capas con hondura real y refinado binario, con las derivadas fijadas para poder
// llamarlo dentro de una rama.
vec2 relief_offset(vec2 base_uv, vec3 view_dir, vec2 gx, vec2 gy) {
	// Las capas del recurso, como Godot: el rayo no pasa de 1 / min_view_cos veces la hondura y el
	// refinado quita los escalones. Con el doble (cuando llegaba a 8 veces) eran hasta 64 pasos.
	float num_layers = min(mix(float(heightmap_max_layers), float(heightmap_min_layers),
		clamp(view_dir.z, 0.0, 1.0)), float(MAX_STEPS));
	float layer_depth = 1.0 / num_layers;
	vec2 delta = relief_reach(view_dir) / num_layers;
	vec2 ofs = base_uv;
	float depth = relief_depth(ofs, gx, gy);
	float current_depth = 0.0;
	for (int i = 0; i < MAX_STEPS && current_depth < depth; i++) {
		ofs -= delta;
		current_depth += layer_depth;
		depth = relief_depth(ofs, gx, gy);
	}
	if (current_depth <= 0.0) {
		return base_uv;
	}
	// Entre la capa anterior (encima del relieve) y esta (debajo).
	vec2 above = ofs + delta;
	float above_depth = current_depth - layer_depth;
	vec2 below = ofs;
	float below_depth = current_depth;
	for (int i = 0; i < REFINE_STEPS; i++) {
		vec2 mid = (above + below) * 0.5;
		float mid_depth = (above_depth + below_depth) * 0.5;
		if (mid_depth >= relief_depth(mid, gx, gy)) {
			below = mid;
			below_depth = mid_depth;
		} else {
			above = mid;
			above_depth = mid_depth;
		}
	}
	return (above + below) * 0.5;
}

bool outside_face(vec2 p, vec4 bounds) {
	return any(lessThan(p, bounds.xz)) || any(greaterThan(p, bounds.yw));
}

// Los límites que pueden recortar con esta vista: un lado cuenta si la cara de al lado (la normal girada
// hacia ese lado lo que se dobla la superficie) da la espalda al ojo. En una esquina de 90° (doblez 0)
// es lo mismo que que el rayo vaya hacia ese lado, así que no quita nada.
vec4 silhouette_bounds(vec3 view_dir) {
	vec4 b = edge_bounds;
	vec4 lim = edge_bend * view_dir.z;
	b.x = view_dir.x > lim.x ? b.x : -EDGE_OPEN;
	b.y = view_dir.x < -lim.y ? b.y : EDGE_OPEN;
	b.z = view_dir.y > lim.z ? b.z : -EDGE_OPEN;
	b.w = view_dir.y < -lim.w ? b.w : EDGE_OPEN;
	return b;
}

void fragment() {
	vec2 base_uv = UV * uv1_scale;
	vec2 gx = dFdx(base_uv);
	vec2 gy = dFdy(base_uv);
	// La sombra del sol se pinta con proyección ortográfica: la vista es el eje Z, no la dirección al
	// vértice (que en ortográfica no significa nada).
	vec3 eye = PROJECTION_MATRIX[3][3] > 0.5 ? vec3(0.0, 0.0, 1.0) : normalize(-VERTEX);
	vec3 view_dir = normalize(eye * mat3(TANGENT, -BINORMAL, NORMAL));

	// Si ni el desplazamiento máximo del rayo sale de la cara, no hay recorte posible y en las pasadas
	// de profundidad y sombra el parallax ni se calcula (solo lo usa el recorte).
	vec2 reach = UV - relief_reach(view_dir) / uv1_scale;
	vec4 bounds = silhouette_bounds(view_dir);
	bool may_clip = outside_face(reach, bounds) && (shadow_silhouette || !IN_SHADOW_PASS);
	vec2 ofs;
	bool clipped = false;
	if (may_clip) {
		ofs = relief_offset(base_uv, view_dir, gx, gy);
		clipped = outside_face(UV + (ofs - base_uv) / uv1_scale, bounds);
		if (clipped && debug_view == 0) {
			discard;
		}
	} else {
		ofs = relief_offset(base_uv, view_dir, gx, gy);
	}

	vec4 albedo_tex = textureGrad(texture_albedo, ofs, gx, gy);
	if (vertex_color_albedo) {
		albedo_tex *= COLOR;
	}
	ALBEDO = albedo.rgb * albedo_tex.rgb;
	if (debug_view == 1) {
		ALBEDO = clipped ? vec3(0.0, 1.0, 0.0) : (may_clip ? mix(ALBEDO, vec3(1.0, 0.0, 0.0), 0.6) : ALBEDO);
	}
	vec4 orm_tex = textureGrad(texture_orm, ofs, gx, gy);
	ROUGHNESS = orm_tex.g;
	METALLIC = orm_tex.b;
	if (normal_enabled) {
		NORMAL_MAP = textureGrad(texture_normal, ofs, gx, gy).rgb;
		NORMAL_MAP_DEPTH = normal_scale;
	}
	if (ao_enabled) {
		AO = orm_tex.r;
		AO_LIGHT_AFFECT = ao_light_affect;
	}
}
