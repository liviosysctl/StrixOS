// The ground of the window: the picture as it is at the head, below it the same picture blurred, and smoke over both.
// The list at the left lies on it as a darker glass. Compiled with: qsb --qt6 -o AppGlass.frag.qsb AppGlass.frag
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
    vec2 size;      // in pixels
    float side;     // how wide the list at the left is
    vec4 ground;    // the smoke
    float open;     // 1: the picture fills the window, with only a little smoke over it
};
layout(binding = 1) uniform sampler2D sharp;
layout(binding = 2) uniform sampler2D soft;
float rnd(vec2 p) { vec3 q = fract(vec3(p.xyx) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
void main() {
    vec2 uv = qt_TexCoord0, p = uv * size;
    float left = 1.0 - smoothstep(side - 0.5, side + 0.5, p.x);
    float clear = clamp((250.0 - p.y) / 190.0, 0.0, 1.0) * (1.0 - left);
    clear = mix(clear, 1.0 - left, open);
    vec3 c = mix(texture(soft, uv).rgb, texture(sharp, uv).rgb, clear);
    float smoke = p.y < 260.0 ? mix(0.28, 0.60, p.y / 260.0) : mix(0.60, 0.72, (p.y - 260.0) / max(1.0, size.y - 260.0));
    smoke = mix(smoke, 0.34, open);
    c = mix(c, ground.rgb, smoke);
    c = mix(c, ground.rgb * 0.92, 0.44 * left);
    fragColor = vec4(c + (rnd(p) - 0.5) / 255.0, 1.0) * qt_Opacity;
}
