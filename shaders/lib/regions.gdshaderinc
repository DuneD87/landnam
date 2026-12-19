// Posición relativa al planeta. Misma distancia y ruido que ClimateField y
// ClimateGraph. En el terreno se calcula por vértice, en los mapas por píxel.
#include "res://shaders/lib/fnl_simplex.gdshaderinc"

uniform ivec2 region_counts = ivec2(0);
uniform vec4 jungle_centres[8];
uniform vec4 volcanic_centres[8];
uniform vec4 region_noise;
uniform vec3 region_edges;

vec2 region_weights(vec3 p, float h) {
    if (region_counts.x + region_counts.y == 0 || h < -51.0) {
        return vec2(0.0);
    }
    vec2 edge = vec2(-1e8);
    if (h < 285.0) {
        for (int i = 0; i < region_counts.x; i++) {
            vec4 c = jungle_centres[i];
            edge.x = max(edge.x, c.w - distance(p, c.xyz));
        }
    }
    for (int i = 0; i < region_counts.y; i++) {
        vec4 c = volcanic_centres[i];
        edge.y = max(edge.y, c.w - distance(p, c.xyz));
    }
    // Solo los bordes necesitan las dos octavas.
    if (min(abs(edge.x), abs(edge.y)) < dot(region_edges, vec3(1.0))) {
        edge += fast_noise_lite_open_simplex2_3d(p, region_noise.x, int(region_noise.y)) * region_edges.y
              + fast_noise_lite_open_simplex2_3d(p, region_noise.z, int(region_noise.w)) * region_edges.z;
    }
    vec2 w = smoothstep(vec2(-region_edges.x), vec2(region_edges.x), edge);
    w.y *= smoothstep(-51.0, -42.0, h);
    w.x *= smoothstep(-45.0, -32.0, h) * (1.0 - smoothstep(160.0, 285.0, h)) * (1.0 - w.y);
    return w;
}
