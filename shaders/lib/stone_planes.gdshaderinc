// Ruido lineal por tetraedros. El mismo campo recorta el contorno y da tono
// a las caras de roca. Las cuatro esquinas se comparten entre celdas vecinas.
float stone_value(vec3 p) {
    // Las coordenadas enteras hacen que dos celdas compartan exactamente
    // el valor de cada esquina, incluso lejos del origen del planeta.
    uvec3 k = uvec3(ivec3(p));
    uint h = k.x * 1597334677u ^ k.y * 3812015801u ^ k.z * 2798796415u;
    h = (h ^ (h >> 16u)) * 2246822519u;
    h = (h ^ (h >> 13u)) * 3266489917u;
    return float(h) * (2.0 / 4294967296.0) - 1.0;
}

float stone_planes(vec3 p) {
    // Girar la retícula evita alinear las caras con los ejes del mundo.
    p = vec3(dot(p, vec3(2.0 / 3.0))) - p;
    vec3 cell = floor(p);
    vec3 f = fract(p);
    vec3 order = step(f.yzx, f);
    vec3 other = 1.0 - order.zxy;
    vec3 first = min(order, other);
    vec3 second = max(order, other);
    float hi = max(f.x, max(f.y, f.z));
    float lo = min(f.x, min(f.y, f.z));
    float mid = f.x + f.y + f.z - hi - lo;
    return (1.0 - hi) * stone_value(cell) + (hi - mid) * stone_value(cell + first)
        + (mid - lo) * stone_value(cell + second) + lo * stone_value(cell + 1.0);
}

vec3 stone_tone(float facets, float width) {
    float dark = 1.0 - smoothstep(-0.2 - width, -0.2 + width, facets);
    float light = smoothstep(0.22 - width, 0.22 + width, facets);
    return light * vec3(0.38, 0.32, 0.19) - dark * vec3(0.42, 0.35, 0.24);
}
