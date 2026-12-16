#version 300 es
// Liquid glass backdrop pyramid, down step (dual Kawase, 5 taps). The first
// step reads the full-resolution scene and folds in the colour preparation
// (saturation, contrast, brightness) at a quarter of the pixels.
precision mediump float;
in vec2 v_texcoord;
uniform sampler2D tex;
uniform vec2 texel;        // one source texel in UV
uniform float offset;      // tap distance in source texels
uniform int prepare;
uniform float saturation;
uniform float contrast;
uniform float brightness;
out vec4 fragColor;
void main() {
    vec2 uv = v_texcoord;
    vec2 h = texel * offset;
    vec4 s = texture(tex, uv) * 4.0;
    s += texture(tex, uv - h);
    s += texture(tex, uv + h);
    s += texture(tex, uv + vec2(h.x, -h.y));
    s += texture(tex, uv - vec2(h.x, -h.y));
    vec4 c = s * 0.125;
    if (prepare != 0) {
        float l = dot(c.rgb, vec3(0.2126, 0.7152, 0.0722));
        vec3 rgb = mix(vec3(l), c.rgb, saturation);
        rgb = (rgb - 0.5) * contrast + 0.5;
        c.rgb = clamp(rgb * brightness, 0.0, 1.0);
    }
    fragColor = c;
}
