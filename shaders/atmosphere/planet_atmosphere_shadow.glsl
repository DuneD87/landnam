#[compute]
#version 450

// Sombra de nubes alrededor de la cámara. Cada texel integra hacia el sol
// la banda de forma, con la misma inclinación por viento que la vista.
#include "../liquid/underwater_params.glslinc"
#include "../liquid/underwater_optics.glslinc"

#define ATMOSPHERE_SHADOW_PASS
#include "planet_atmosphere_pass.glslinc"
