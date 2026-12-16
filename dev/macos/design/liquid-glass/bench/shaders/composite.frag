#version 300 es
// Stand-in for Hyprland's renderTexture with rounding: draw the blurred card
// texture into the scene inside the rounded card, premultiplied.
precision highp float;
in vec2 v_texcoord;
uniform sampler2D tex;
uniform vec4 box;
uniform float radius;
uniform float power;
out vec4 fragColor;
void main() {
    vec2 half_ = box.zw * 0.5;
    vec2 p = gl_FragCoord.xy - box.xy - half_;
    vec2 q = abs(p) - half_ + radius;
    vec2 m = max(q, 0.0);
    float corner = pow(pow(m.x, power) + pow(m.y, power), 1.0 / power);
    float d = corner + min(max(q.x, q.y), 0.0) - radius;
    float a = clamp(0.5 - d, 0.0, 1.0);
    fragColor = texture(tex, v_texcoord) * a;
}
