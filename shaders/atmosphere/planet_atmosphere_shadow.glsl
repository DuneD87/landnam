#[compute]
#version 450

// Mapa de sombra de las nubes: una marcha hacia el sol por texel, alrededor de la cámara.
#include "../liquid/underwater_params.glslinc"
#include "../liquid/underwater_optics.glslinc"

#define ATMOSPHERE_SHADOW_PASS
#include "planet_atmosphere_pass.glslinc"
