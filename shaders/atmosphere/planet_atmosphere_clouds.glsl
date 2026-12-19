#[compute]
#version 450

// Capa de nubes a la escala de render o superior, con perspectiva aérea.
// La guía de profundidad reserva el valor mínimo para el cielo abierto.
#include "../liquid/underwater_params.glslinc"
#include "../liquid/underwater_optics.glslinc"

#define ATMOSPHERE_CLOUD_PASS
#include "planet_atmosphere_pass.glslinc"
