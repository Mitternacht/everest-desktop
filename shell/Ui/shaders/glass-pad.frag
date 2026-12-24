#version 440
#extension GL_GOOGLE_include_directive : require

// The body of a button or a field on glass. The panel under it is glass
// already, so no picture is read: one quad, whatever size it swells to.
#define BODY
#include "liquid-glass.glsl"
