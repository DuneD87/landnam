#[compute]
#version 450

// Solo transporte suave del aire. Las nubes con jitter tienen una capa independiente.
// El muestreo del aire se adapta a la distancia hasta la superficie.
#include "../liquid/underwater_params.glslinc"
#include "../liquid/underwater_optics.glslinc"

#define ATMOSPHERE_CACHE_PASS
#include "planet_atmosphere_pass.glslinc"
