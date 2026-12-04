#version 300 es
// Bench vertex shader: a quad over `rect` (pixels) in a target of `target` pixels.
// v_texcoord is the pixel's position in the target, 0..1, like Hyprland's.
in vec2 pos;
uniform vec4 rect;
uniform vec2 target;
out vec2 v_texcoord;
void main() {
    vec2 p = rect.xy + pos * rect.zw;
    v_texcoord = p / target;
    gl_Position = vec4(p / target * 2.0 - 1.0, 0.0, 1.0);
}
