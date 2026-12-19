shader_type spatial;
// Cristales luminosos de las cuevas (GlowCrystal, scripts/planet/glow_crystal.gd).
//
// La malla trae en COLOR.r la altura a lo largo de cada prisma (0 en la base, 1 en la punta) y en
// COLOR.g el brillo propio de ese prisma. La luz sale de dentro: la emisión sube de base_glow en la
// base a la plena en la punta, y el borde (Fresnel) brilla más, como la luz que recorre un cristal y
// se escapa por las aristas; cada cara tiene su brillo (facet_variation). El cuerpo es oscuro y
// liso: la antorcha le saca reflejos.
//
// Cada cúmulo late despacio (pulse_amount, pulse_speed) con su propia fase, sacada de su posición: la
// galería no parpadea a la vez. La OmniLight del cúmulo no late (la luz no cuesta nada quieta).

render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 glow_color : source_color = vec3(0.35, 0.78, 1.0);
// Color de la cara del cristal donde no brilla (sin luz es casi negro).
uniform vec3 body_color : source_color = vec3(0.04, 0.09, 0.13);
uniform float glow_energy : hint_range(0.0, 20.0) = 2.2;
// Brillo en la base respecto a la punta.
uniform float base_glow : hint_range(0.0, 1.0) = 0.12;
uniform float tip_power : hint_range(0.2, 4.0) = 1.4;
uniform float rim_power : hint_range(0.5, 8.0) = 2.5;
uniform float rim_boost : hint_range(0.0, 4.0) = 0.8;
uniform float pulse_amount : hint_range(0.0, 0.5) = 0.12;
uniform float pulse_speed : hint_range(0.0, 4.0) = 0.7;
uniform float roughness : hint_range(0.0, 1.0) = 0.12;
// Cada cara plana con su propio brillo (sale de su normal): se leen las facetas aunque brille.
uniform float facet_variation : hint_range(0.0, 1.0) = 0.45;

varying float v_phase;

void vertex() {
	vec3 p = floor(NODE_POSITION_WORLD * 4.0);
	v_phase = fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453) * 6.2831853;
}

void fragment() {
	float h = COLOR.r;
	float bright = COLOR.g;
	float core = mix(base_glow, 1.0, pow(clamp(h, 0.0, 1.0), tip_power));
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power);
	float pulse = 1.0 + pulse_amount * sin(TIME * pulse_speed + v_phase + h * 1.5);
	vec3 n_world = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	float face = fract(sin(dot(round(n_world * 6.0), vec3(17.13, 61.7, 29.3)) + v_phase) * 43758.5453);
	float facet = 1.0 - facet_variation * face;
	ALBEDO = body_color;
	ROUGHNESS = roughness;
	SPECULAR = 0.7;
	EMISSION = glow_color * glow_energy * bright * pulse * (core * facet + rim * rim_boost * (0.4 + 0.6 * h));
}
