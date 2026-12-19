shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;

void vertex() {
	vec4 eye = VIEW_MATRIX * MODEL_MATRIX[3];
	eye.xy += VERTEX.xy * length(MODEL_MATRIX[0].xyz);
	POSITION = PROJECTION_MATRIX * eye;
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float spark = max(0.0, 1.0 - dot(q, q));
	ALBEDO = vec3(2.35, 0.56, 0.018) * COLOR.rgb;
	ALPHA = COLOR.a * spark * spark;
}
