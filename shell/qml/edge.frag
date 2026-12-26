// A form that grows out of an edge: out of a side of the screen, or out of one that is there already. Towards
// the picture it is round, at its foot it runs out into the edge in a hollow curve. One that is low for the size
// of these two bends has them meet before they have come round: large bends make the one long curve of the
// frame. The light of the sky falls on it as on every plate (lit.frag of StrixUI, whose measures these are).
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
    float side;     // of the edge: 0 top, 1 right, 2 bottom, 3 left
    vec2 size;      // of what is drawn, in pixels
    vec2 body;      // the length of the form along the edge, and how far it reaches into the picture
    vec2 bends;     // how large its round bend is, and the hollow one
    float foot;     // how far the edge lies inside of what is drawn
    float rim; float pool; float dots;      // the light on its edge, beside it, and on the dots
    vec4 paint;     // the colour of the plate
    vec2 from;      // where the light stands, in pixels of what is drawn
    vec2 pointer; vec2 tail;    // the pointer and what trails behind it
    vec4 ink;       // the colour of the light
    vec4 spark;     // that of the dots
    vec4 wave;      // its middle, how far its front is, how strong it is
    float near; float stir; float time;
};

// Along the edge from the middle of the form, and from the edge into the picture
vec2 onEdge(vec2 p) {
    if (side < 0.5) return vec2(p.x - 0.5 * size.x, p.y - foot);
    if (side < 1.5) return vec2(p.y - 0.5 * size.y, size.x - foot - p.x);
    if (side < 2.5) return vec2(p.x - 0.5 * size.x, size.y - foot - p.y);
    return vec2(p.y - 0.5 * size.y, p.x - foot);
}

// How far a point is from the outline, below zero inside. Exact beside the outline, which is all that is looked at
float form(vec2 p) {
    vec2 q = onEdge(p);
    float r = bends.x, f = bends.y, a = abs(q.x) - body.x * 0.5, v = q.y, high = body.y;
    float s = r + f, drop = max(s - high, 0.0), run = sqrt(max(s * s - drop * drop, 0.0));
    vec2 corner = vec2(-r * run / s, high - r), hollow = vec2(f * run / s, f), at = vec2(a, v);
    if (a <= corner.x) return v - high;
    if (a >= hollow.x) return v;
    if (drop > 0.0) {
        vec2 way = hollow - corner;
        return way.x * (v - corner.y) > way.y * (a - corner.x) ? length(at - corner) - r : f - length(at - hollow);
    }
    if (v > corner.y) return length(at - corner) - r;
    if (v < hollow.y) return f - length(at - hollow);
    return a;
}
float rnd(vec2 p) { vec3 q = fract(vec3(p.xyx) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }

// How much of the light a dot has: from the pointer and its trail, and from the wave that goes through
float called(vec2 at, float own, vec2 one, vec2 two, vec2 from) {
    vec2 run = two - one, w = at - one;
    float t = clamp(dot(w, run) / max(dot(run, run), 1.0), 0.0, 1.0);
    w -= run * t;
    float glow = near * exp(-dot(w, w) / mix(8200.0, 1800.0, t)) * (1.0 - 0.55 * stir * (0.5 + 0.5 * sin(time * (2.4 + 2.6 * own) + 6.2832 * own)));
    float s = length(at - from) - wave.z;
    float band = wave.w * (s > 0.0 ? exp(-s * s / 900.0) : exp(s / 70.0)) * (0.35 + 0.65 * own);
    return min(glow + band, 1.0);
}

void main() {
    vec2 p = qt_TexCoord0 * size;
    float d = form(p);
    vec2 e = vec2(0.75, 0.0);
    vec2 n = vec2(form(p + e.xy) - form(p - e.xy), form(p + e.yx) - form(p - e.yx));
    n = n / max(length(n), 1e-4);
    vec2 way = from - p; float far = length(way); way /= max(far, 1.0);
    float faces = max(dot(n, way), 0.0);
    float falls = 0.42 + 0.58 / (1.0 + pow(far / 620.0, 2.0));
    float line = smoothstep(-1.75, -0.75, d) * (1.0 - smoothstep(-0.6, 0.1, d));
    float inside = 1.0 - smoothstep(-0.8, 0.0, d);
    vec2 q = onEdge(p), o = onEdge(from);
    // Into the side of the screen the light goes out with the form; into another form it goes on
    line *= foot > 0.0 ? 1.0 : smoothstep(-1.0, 6.0, q.y);
    float l = rim * line * (0.10 + 0.80 * pow(faces, 1.4) * falls);
    // The light that lies on the plate beside that edge. It fades towards the foot, where the form is
    // one with what it grows out of
    vec2 b = vec2(clamp(o.x, -0.5 * body.x, 0.5 * body.x), clamp(o.y, 0.0, body.y));
    float reach = 70.0 + 0.55 * min(body.x, body.y);
    float lies = exp(-length(q - b) / reach) * falls * smoothstep(0.0, min(56.0, body.y), q.y);
    l += pool * inside * lies * 0.15;
    // The dots, from the middle of the edge on. A thin form has no room for them
    vec2 cell = floor(q / 8.0);
    float has = called((cell + 0.5) * 8.0, rnd(cell + 7.0), onEdge(pointer), onEdge(tail), onEdge(wave.xy));
    float big = mix(0.070, 0.165, has);
    float k = inside * dots * has * 0.34 * (1.0 - smoothstep(big, big + 0.075, length(fract(q / 8.0) - 0.5))) * smoothstep(12.0, 32.0, body.y);
    l += (rnd(p) - 0.5) * 0.006 * inside * step(0.001, pool);
    l = max(l, 0.0);
    float ground = paint.a * (1.0 - smoothstep(-0.5, 0.5, d));
    // What it covers of the edge ends softly, for a window can lie over that edge
    float ends = foot > 0.0 ? smoothstep(0.0, 8.0, 0.5 * (side == 0.0 || side == 2.0 ? size.x : size.y) - abs(q.x)) : 1.0;
    fragColor = vec4(paint.rgb * ground + ink.rgb * l + spark.rgb * k, max(ground, l + k)) * ends * qt_Opacity;
}
