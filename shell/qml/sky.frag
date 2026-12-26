#version 440
// The light of the hour on a picture (SkyPlate). ink: the drawing, 0 black to 1 paper; the brightness
// is the ink, and the colour of a painting tints the light that falls on it. mask: 1 where trees and
// shore stand before the sky. Everything is a colour that falls on the ink, so the lines of the plate
// stay what they are.
// sun and moon: xy the place in the picture, z the height in degrees, w the radius of the disc in
// heights of the picture; face: how much of the moon is lit, and the angle of its bright edge;
// land: the horizon, where still water begins that mirrors the sky (2 without water), how much of the
// discs shows through the bright gaps in what stands before them, and how softly the water begins
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf { mat4 qt_Matrix; float qt_Opacity; vec4 sun; vec4 moon; vec2 face; vec4 land; };
layout(binding = 1) uniform sampler2D ink;
layout(binding = 2) uniform sampler2D mask;

const float A = 16.0 / 9.0;
const vec3 CREAM = vec3(0.95, 0.885, 0.755);

float rnd(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}
float soft(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(rnd(i), rnd(i + vec2(1, 0)), f.x), mix(rnd(i + vec2(0, 1)), rnd(i + vec2(1, 1)), f.x), f.y);
}

vec3 light(vec2 uv, vec3 drawn, float cover) {
    float ink = dot(drawn, vec3(0.2126, 0.7152, 0.0722));
    float h = sun.z, horizon = land.x, shore = land.y;
    float day = smoothstep(-3.0, 16.0, h);
    float low = smoothstep(-7.0, 1.0, h) * (1.0 - smoothstep(3.0, 15.0, h));
    float ember = smoothstep(-13.0, -3.0, h) * (1.0 - smoothstep(-1.0, 6.0, h));
    float night = 1.0 - smoothstep(-13.0, -3.0, h);
    float moonlight = smoothstep(-1.0, 7.0, moon.z) * (0.12 + 0.88 * face.x * face.x) * night;
    // The water gives back the sky above it, a little darker
    float water = smoothstep(shore, shore + land.w, uv.y);
    vec2 q = vec2(uv.x * A, mix(uv.y, 2.0 * shore - uv.y, water));
    vec2 ds = q - vec2(sun.x * A, sun.y), dm = q - vec2(moon.x * A, moon.y);
    float rs = length(ds), rm = length(dm);

    vec3 l = mix(vec3(0.135, 0.131, 0.128), vec3(0.50, 0.44, 0.355), day);
    l = mix(l, vec3(0.27, 0.235, 0.215), max(low, ember) * 0.8 * (1.0 - day * 0.6));
    // The sun: warm around itself; near the ground it runs along the shore and turns red
    vec3 warm = mix(mix(vec3(0.93, 0.30, 0.13), vec3(1.0, 0.66, 0.34), smoothstep(-1.0, 7.0, h)), vec3(1.0, 0.87, 0.64), smoothstep(5.0, 17.0, h));
    l += warm * day * 0.62 * exp(-rs * 2.3);
    l += warm * low * 0.56 * exp(-pow(ds.x / 0.85, 2.0)) * exp(-pow((q.y - horizon + 0.035) / 0.24, 2.0));
    l += vec3(0.80, 0.16, 0.08) * ember * 0.66 * exp(-pow(ds.x / 0.95, 2.0)) * exp(-pow((q.y - horizon + 0.015) / 0.17, 2.0));
    // The moon: one light, far around it, and nothing else
    l += CREAM * moonlight * (0.50 * exp(-rm * 2.1) + 0.30 * exp(-rm * rm * 26.0) + 0.09);
    // Their way over the water
    float down = max(uv.y - shore, 0.0), way = water * exp(-down * 1.6);
    float rip = 0.55 + 0.9 * ink;
    l += warm * way * max(day * 0.35, low * 0.42) * rip * smoothstep(-2.0, 1.0, h) * exp(-pow((uv.x - sun.x) * A / (0.055 + 0.30 * down), 2.0));
    l += CREAM * way * moonlight * 0.80 * rip * exp(-pow((uv.x - moon.x) * A / (0.050 + 0.28 * down), 2.0));
    // Trees and shore stand against the light
    l *= mix(1.0, mix(mix(0.74, 0.90, day), 0.50, max(low, ember)), cover * (1.0 - 0.65 * water));
    // The ink times its colour: what is drawn in grey stays as grey as its light
    vec3 c = vec3(0.028, 0.026, 0.025) + drawn * l;

    // Through the gaps in the leaves the discs show
    float before = cover * (1.0 - 0.60 * land.z * smoothstep(0.30, 0.75, ink) * (1.0 - smoothstep(horizon - 0.135, horizon - 0.055, uv.y)));
    vec2 p = vec2(uv.x * A, uv.y);
    // A few stars where the sky is dark
    vec2 cell = floor(uv * vec2(150.0, 84.0)), at = fract(uv * vec2(150.0, 84.0)) - 0.5;
    vec2 off = vec2(rnd(cell + 3.1), rnd(cell + 7.7)) - 0.5;
    float star = step(0.972, rnd(cell)) * smoothstep(0.10, 0.03, length(at - off * 0.7)) * (0.35 + 0.65 * rnd(cell + 1.3));
    c += vec3(0.86, 0.84, 0.80) * star * night * (1.0 - 0.75 * moonlight) * (1.0 - cover) * (1.0 - smoothstep(horizon - 0.285, horizon - 0.055, uv.y));
    // The moon, lit from the side where the sun stands
    vec2 m = (p - vec2(moon.x * A, moon.y)) / moon.w;
    float disc = 1.0 - smoothstep(0.985, 1.015, length(m));
    if (disc > 0.0 && moon.z > -4.0) {
        vec2 u = vec2(sin(face.y), -cos(face.y));
        vec2 r = vec2(dot(m, u), dot(m, vec2(-u.y, u.x)));
        float lit = smoothstep(-0.05, 0.05, r.x - (1.0 - 2.0 * face.x) * sqrt(max(0.0, 1.0 - r.y * r.y)));
        float seas = 0.86 + 0.14 * smoothstep(0.35, 0.62, soft(m * 1.9 + 4.7) * 0.65 + soft(m * 4.3 + 1.2) * 0.35);
        vec3 mc = mix(vec3(0.93, 0.62, 0.38), CREAM * 1.02, smoothstep(0.0, 14.0, moon.z)) * seas * (0.70 + 0.30 * ink);
        vec3 full = mix(mix(c, vec3(0.75, 0.70, 0.62), 0.55), mc, night);
        c = mix(c, mix(c * mix(1.0, 0.45, night) + vec3(0.012) * night, full, lit), disc * (1.0 - before));
    }
    // The sun
    float sd = 1.0 - smoothstep(sun.w * 0.985, sun.w * 1.015, length(p - vec2(sun.x * A, sun.y)));
    if (sd > 0.0) {
        vec3 sc = mix(mix(vec3(0.88, 0.23, 0.10), vec3(0.99, 0.62, 0.29), smoothstep(-1.0, 7.0, h)), vec3(0.98, 0.90, 0.72), smoothstep(5.0, 17.0, h)) * (0.74 + 0.26 * ink);
        c = mix(c, sc, sd * (1.0 - before));
    }
    // Against steps in the dark
    return c + (rnd(uv * vec2(2560.0, 1440.0)) - 0.5) / 255.0;
}

void main() {
    fragColor = vec4(light(qt_TexCoord0, texture(ink, qt_TexCoord0).rgb, texture(mask, qt_TexCoord0).r), 1.0) * qt_Opacity;
}
