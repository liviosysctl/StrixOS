// A card of smoked glass: what lies under it of the blurred picture, darker, with a fine field of dots, round corners
// and a shadow around it. Compiled with: qsb --qt6 -o AppPane.frag.qsb AppPane.frag
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
    vec2 size;      // of the item, in pixels; the card lies in it with `air` around it
    vec2 at;        // where the card stands in the window
    vec2 window;    // the size of the window
    float air; float radius;
    vec4 ground; vec4 plate; vec4 light;
};
layout(binding = 1) uniform sampler2D soft;
float box(vec2 p, vec2 h, float r) { vec2 q = abs(p) - h + r; return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r; }
float rnd(vec2 p) { vec3 q = fract(vec3(p.xyx) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
void main() {
    vec2 p = qt_TexCoord0 * size - air, h = size * 0.5 - air, w = at + p;
    float d = box(p - h, h, radius);
    vec3 c = texture(soft, clamp(w / window, 0.0, 1.0)).rgb;
    float smoke = w.y < 260.0 ? mix(0.28, 0.60, max(w.y, 0.0) / 260.0) : mix(0.60, 0.72, (w.y - 260.0) / max(1.0, window.y - 260.0));
    c = mix(mix(c, ground.rgb, smoke), plate.rgb, 0.66);
    // The same field that Lit draws around the light and the pointer, so the two are one
    c += light.rgb * 0.028 * (1.0 - smoothstep(0.075, 0.150, length(fract(p / 8.0) - 0.5)));
    c += (rnd(w) - 0.5) / 255.0;
    float on = 1.0 - smoothstep(-0.6, 0.4, d);
    float far = max(0.0, box(p - h - vec2(0.0, 14.0), h, radius) + 14.0);
    float shade = 0.40 * exp(-far * far / 330.0) * smoothstep(0.0, 10.0, min(min(qt_TexCoord0.x, 1.0 - qt_TexCoord0.x) * size.x, min(qt_TexCoord0.y, 1.0 - qt_TexCoord0.y) * size.y));
    fragColor = vec4(c * on, on + shade * (1.0 - on)) * qt_Opacity;
}
