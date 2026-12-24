#version 440
#extension GL_GOOGLE_include_directive : require

// Clear glass lying on a control's own picture: the thumb of a slider, the knob
// of a switch, the choice of a segmented control.
#define LENS
#include "liquid-glass.glsl"
