// How far a machine is, on a field of dots: every step has columns of its own. Those that are done are lit, those of the
// step that runs glimmer, those of one that failed stand in red.
// Compiled with: qsb --qt6 -o workshopmatrix.frag.qsb workshopmatrix.frag
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
    float full;     // the share that is done
    vec2 size;      // in pixels
    vec2 count;     // dots across and down
    float next;     // where the step that runs ends
    float way;      // 0 to 1 and again, while it runs
    float failed;   // 1: the step stopped here with a fault
    vec4 ink;
    vec4 hot;
    vec4 fault;
    vec4 rest;
};
float dice(vec2 c) { return fract(sin(dot(c, vec2(12.9898, 78.233))) * 43758.5453); }
void main() {
    vec2 p = qt_TexCoord0 * size, cell = size / count, c = floor(p / cell);
    float r = min(cell.x, cell.y) * 0.27, s = 1.0 - smoothstep(r - 0.5, r + 0.5, length(p - (c + 0.5) * cell));
    float u = (c.x + 0.5) / count.x, h = dice(c);
    float turns = 1.0 + floor(h * 3.0);
    float glimmer = 0.16 + 0.84 * pow(0.5 + 0.5 * sin(6.28318 * (way * turns + dice(c.yx + 3.0))), 3.0);
    bool done = u < full, now = !done && u < next;
    vec3 colour = done ? mix(ink.rgb, hot.rgb, clamp(1.0 - (full - u) * 2.2, 0.0, 1.0)) : now ? (failed > 0.5 ? fault.rgb : hot.rgb) : rest.rgb;
    float o = done ? 0.62 + 0.38 * clamp(1.0 - (full - u) * 5.0, 0.0, 1.0) : now ? (failed > 0.5 ? 0.95 : glimmer) : 0.15;
    o *= s * qt_Opacity;
    fragColor = vec4(colour * o, o);
}
