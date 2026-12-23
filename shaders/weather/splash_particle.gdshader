shader_type spatial;
// Anillo de las salpicaduras de lluvia: cada partícula se posa sobre el suelo (rain_field.gdshaderinc)
// y se dibuja como un aro alineado a la normal del terreno. La animación (crecer + desvanecer) la lleva
// el ParticleProcessMaterial vía scale_curve + color_ramp; aquí solo se coloca/orienta el quad y se
// descarta donde no hay suelo, hay un escalón (el canto de un tejado) o hay agua. La corona que salta encima es la otra pasada
// (splash_crown.gdshader).
render_mode blend_mix, cull_disabled, unshaded, depth_draw_never;

#include "res://shaders/weather/rain_field.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear;

// Luz solar (día/noche + tinte de atardecer) que multiplica el albedo. La empuja WeatherFX cada
// frame, igual que en la lluvia, para que las salpicaduras se oscurezcan de noche. 1,1,1 = día.
uniform vec3 sun_light = vec3(1.0);
// Destello del rayo (0..~1).
uniform float lightning_flash = 0.0;

varying float v_hidden;

void vertex() {
	vec3 ground_pos;
	vec3 normal;
	v_hidden = rain_field_ground(MODEL_MATRIX[3].xyz, ground_pos, normal) > 0.5 ? 0.0 : 1.0;

	// Quad en el plano perpendicular a la normal del terreno (tangente estable derivada de field_x),
	// con la escala por partícula (la columna del model matrix la fija scale_min/max * scale_curve).
	vec3 tangent = normalize(field_x - normal * dot(field_x, normal));
	vec3 bitangent = cross(normal, tangent);
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	vec3 world = ground_pos + VERTEX.x * sx * tangent + VERTEX.y * sy * bitangent;
	POSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(world, 1.0));
}

void fragment() {
	if (v_hidden > 0.5) {
		discard;
	}
	ALBEDO = COLOR.rgb * (sun_light + vec3(0.85, 0.9, 1.0) * lightning_flash * 1.5);
	ALPHA = texture(albedo_tex, UV).a * COLOR.a;
}
