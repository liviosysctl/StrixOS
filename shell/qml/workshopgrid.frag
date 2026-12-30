// The ground of a run: a wide grid of small faint dots. What runs lights the dots around it, and a step that is done
// sends a ring of light through them.
// Compiled with: qsb --qt6 -o workshopgrid.frag.qsb workshopgrid.frag
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
    float pitch;    // from dot to dot, in pixels
    vec2 size;      // in pixels
    vec2 shift;     // how far the canvas was moved
    vec2 edge;      // so far from the top and from the foot there are none: words stand there
    vec4 a; vec4 b; vec4 c; vec4 d;     // fields that give light: middle and half their size
    vec4 power;     // how strong each of them is; below 0 it is a fault
    vec4 wave;      // the ring: middle, front, strength
    vec4 ink;
    vec4 light;
    vec4 fault;
};
float near(vec2 q, vec4 box) { return exp(-length(max(abs(q - box.xy) - box.zw, 0.0)) / 52.0); }
void main() {
    vec2 p = qt_TexCoord0 * size;
    vec2 off = mod(p - shift + pitch * 0.5, pitch) - pitch * 0.5, q = p - off;
    vec4 n = vec4(near(q, a), near(q, b), near(q, c), near(q, d)) * power;
    vec4 up = max(n, 0.0), down = max(-n, 0.0);
    float g = min(1.0, up.x + up.y + up.z + up.w), bad = min(1.0, down.x + down.y + down.z + down.w);
    float far = (length(q - wave.xy) - wave.z) / 30.0;
    g = min(1.0, g + wave.w * exp(-far * far));
    float lit = max(g, bad), r = 1.0 + 0.8 * lit;
    float s = 1.0 - smoothstep(r - 0.55, r + 0.55, length(off));
    vec3 tone = mix(ink.rgb, bad > g ? fault.rgb : light.rgb, min(1.0, lit * 1.6));
    s *= smoothstep(edge.x - 24.0, edge.x + 24.0, p.y) * smoothstep(edge.y - 24.0, edge.y + 24.0, size.y - p.y);
    float o = s * (0.34 + 0.6 * lit) * qt_Opacity;
    fragColor = vec4(tone * o, o);
}
