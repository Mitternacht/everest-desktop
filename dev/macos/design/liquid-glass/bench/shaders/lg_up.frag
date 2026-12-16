#version 300 es
// Liquid glass backdrop pyramid, up step (dual Kawase, 8 taps, weights 1 and 2).
precision mediump float;
in vec2 v_texcoord;
uniform sampler2D tex;
uniform vec2 texel;        // one source texel in UV
uniform float offset;
out vec4 fragColor;
void main() {
    vec2 uv = v_texcoord;
    vec2 h = texel * 0.5 * offset;
    vec4 s = texture(tex, uv + vec2(-h.x * 2.0, 0.0));
    s += texture(tex, uv + vec2(-h.x, h.y)) * 2.0;
    s += texture(tex, uv + vec2(0.0, h.y * 2.0));
    s += texture(tex, uv + vec2(h.x, h.y)) * 2.0;
    s += texture(tex, uv + vec2(h.x * 2.0, 0.0));
    s += texture(tex, uv + vec2(h.x, -h.y)) * 2.0;
    s += texture(tex, uv + vec2(0.0, -h.y * 2.0));
    s += texture(tex, uv + vec2(-h.x, -h.y)) * 2.0;
    fragColor = s / 12.0;
}
