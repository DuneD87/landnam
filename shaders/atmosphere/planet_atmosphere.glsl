#[compute]
#version 450

// Composición a resolución completa. La capa de nubes usa un filtro bilineal en cielo
// abierto y pesos por profundidad en las siluetas. Bajo el agua se recalcula el rayo.
// El muestreo del aire se adapta a la distancia hasta la superficie.
#include "../liquid/underwater_params.glslinc"
#include "../liquid/underwater_optics.glslinc"

#include "planet_atmosphere_pass.glslinc"
