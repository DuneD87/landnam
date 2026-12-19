// Rotura de la ola de orilla: lo que impide que cada cresta sea la isolínea exacta del campo de
// distancia horneado, es decir una cinta perfectamente recta y de anchura constante durante
// kilómetros. Devuelve a la vez el desplazamiento de fase (dobla la cresta) y el factor de amplitud
// (la parte en gaps, y con ella la espuma, que solo aparece por encima de un umbral de cresta).
//
// Vive en su propio archivo para poder incluirla desde un shader que no pueda traerse
// gerstner_waves entero: allí hay treinta uniforms de mapas de temporal y campos de costa. Aquí no
// hay uniforms, solo la función, así que incluirla no cuesta nada.
//
// Cuatro escalas, todas atadas a la longitud de onda salvo la primera:
//   - envolvente larga (~350 m): agrupa la rompiente en tramos, un mismo trozo de playa rompe
//     fuerte y el de al lado flojo. Sus dos fases avanzan a ritmos incommensurables y lentísimos
//     (periodos de ~170 y ~240 s); sin ese término está congelada en world-space y el mismo tramo
//     rompe siempre igual.
//   - meandro (3λ y 1.5λ): dobla la línea de cresta.
//   - celdas (4λ y 2.4λ): apagan la amplitud a trozos y parten la cinta de espuma.
//   - dos ondulaciones oblicuas (~0.82λ y 0.62λ) adelantan unos tramos y retrasan otros.
//     También varían la altura para que cada frente rompa en sitios distintos.
//
// El gradiente máximo de cada seno de fase es amplitud·(2π/periodo). Sumando los módulos,
// el meandro aporta hasta 0.30k y las dos ondulaciones cortas 0.55k. Con las longitudes
// de 32 a 38.4 m la envolvente suma menos de 0.06k. El total queda por debajo de k.
//
// WaterHeightSampler._shore_breakup es la réplica CPU; cambiar una obliga a cambiar la otra.

#ifndef SHORE_BREAKUP_INC
#define SHORE_BREAKUP_INC

const float SHORE_BREAKUP_TAU = 6.28318530718;

// x = desplazamiento de fase en radianes; y = factor de amplitud en [0,1].
vec2 shore_breakup(vec3 local, vec3 shift, float t, float wavelength) {
    float wl = max(wavelength, 1.0);

    vec3 p = local / 55.0;
    float a = sin(dot(p, vec3(0.73, 0.21, 0.65)) + t * 0.037);
    float b = sin(dot(p, vec3(-0.31, 0.88, 0.36)) * 1.37 + 1.7 - t * 0.026);
    float env = clamp(0.5 + a * 0.325 + b * 0.175, 0.0, 1.0);

    // Solo los términos que escalan con la longitud de onda llevan el rebase (ver shore_shift).
    vec3 scaled = local + shift;
    vec3 m1 = scaled * (SHORE_BREAKUP_TAU / (wl * 3.0));
    vec3 m2 = scaled * (SHORE_BREAKUP_TAU / (wl * 1.5));
    float w1 = sin(dot(m1, vec3(0.83, -0.28, 0.48)) + t * 0.19);
    float w2 = sin(dot(m2, vec3(-0.37, 0.62, 0.69)) + 1.3 - t * 0.31);

    vec3 c1 = scaled * (SHORE_BREAKUP_TAU / (wl * 4.0));
    float e1 = sin(dot(c1, vec3(0.29, 0.75, -0.60)) + t * 0.13);
    float e2 = sin(dot(c1, vec3(-0.71, 0.41, 0.57)) * 1.63 - t * 0.11);
    float cells = clamp(0.5 + e1 * 0.34 + e2 * 0.22, 0.0, 1.0);

    // Las dos envolventes pesan lo mismo y se suman ANTES del umbral, en vez de multiplicar dos
    // factores independientes: multiplicarlas encadena los mínimos y deja zonas de agua muerta.
    float packet = env * 0.5 + cells * 0.5;
    vec3 short_p = scaled * (SHORE_BREAKUP_TAU / wl);
    float cross_a = sin(dot(short_p, vec3(0.94, 0.72, -0.31)) + t * 0.23);
    float cross_b = sin(dot(short_p, vec3(-0.68, 1.24, 0.78)) - t * 0.37);
    packet += 0.225 * cross_a + 0.185 * cross_b;
    return vec2((env - 0.5) * 0.9 + w1 * 0.47 + w2 * 0.20 + cross_a * 0.26 - cross_b * 0.14,
        mix(0.26, 0.94, smoothstep(0.20, 0.98, packet)));
}

#endif
