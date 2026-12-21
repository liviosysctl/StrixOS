// The eye of a core (ApEye), built as the eyes of the cores in the game are built: a board of
// small lights (cells of a honeycomb, square cells, bars, blocks in a ring) deep in the eye,
// a lit haze behind them, and a glass dome in front that mirrors the room. Each light has a
// face that is brighter in its middle, spills a little light around itself, and turns from
// its colour towards white the harder it is driven. What does not shine is dark glass in
// which the cells that are off can still be made out.
//
// `kind` picks the eye (its place in ApEye.designs), `tint` its colour, `pupil` how wide it
// is open, `lit` how bright it is, `spin` (degrees) turns what can turn, `time` lets the cells
// shimmer a little as lights do.
VARYING vec2 spot;
VARYING vec3 sight;

const float TAU = 6.2831853;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
mat2 turn(float a) { float c = cos(a), s = sin(a); return mat2(c, s, -s, c); }

// A cell of a honeycomb of unit pitch: where in its cell p lies, and which cell it is
vec4 honeycomb(vec2 p)
{
    const vec2 s = vec2(1.0, 1.7320508);
    vec4 hc = floor(vec4(p, p - vec2(0.5, 1.0)) / s.xyxy) + 0.5;
    vec4 h = vec4(p - hc.xy * s, p - (hc.zw + 0.5) * s);
    return dot(h.xy, h.xy) < dot(h.zw, h.zw) ? vec4(h.xy, hc.xy) : vec4(h.zw, hc.zw + 0.5);
}
// How far from the middle of a honeycomb cell, 0.5 on its edge
float hexEdge(vec2 h) { h = abs(h); return max(dot(h, vec2(0.5, 0.8660254)), h.x); }

// Signed distance to a box of half size b with rounded corners
float box(vec2 p, vec2 b, float round)
{
    vec2 d = abs(p) - b + round;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - round;
}
// Signed distance to the nearest of n blocks of a ring between r0 and r1, with a gap between
// two of them, the first starting at angle a0
float blocks(vec2 q, float n, float r0, float r1, float gap, float a0)
{
    float r = length(q);
    float k = TAU / n;
    float f = (fract((atan(q.y, q.x) - a0) / k) - 0.5) * k;
    float across = abs(f) * r - max(0.0, k * r - gap) * 0.5;
    float along = abs(r - (r0 + r1) * 0.5) - (r1 - r0) * 0.5;
    return length(max(vec2(across, along), 0.0)) + min(max(across, along), 0.0);
}
// Signed distance to the nearest of n straight bars pointing out from the middle, between r0
// and r1, of the given width; `index` says which bar it is
float bars(vec2 q, float n, float r0, float r1, float width, float a0, out float index)
{
    float k = TAU / n;
    float a = atan(q.y, q.x) - a0;
    index = floor(a / k);
    float c = (index + 0.5) * k + a0;
    vec2 l = vec2(dot(q, vec2(cos(c), sin(c))), dot(q, vec2(-sin(c), cos(c))));
    return box(l - vec2((r0 + r1) * 0.5, 0.0), vec2((r1 - r0) * 0.5, width * 0.5), width * 0.35);
}
// The light of one lamp whose edge is at the signed distance d: a face brighter in its middle,
// soft at its edge, and the light it spills into the glass around it
float lamp(float d, float px, float size)
{
    // The edge of a lamp is soft, as light through frosted glass is, and never sharper than a
    // pixel
    float soft = max(px, size * 0.3);
    float face = 1.0 - smoothstep(-soft, soft, d);
    float middle = smoothstep(0.0, -size, d);
    float spill = exp(-max(d, 0.0) / (size * 2.2)) * 0.42;
    return face * (0.62 + 0.6 * middle) + (1.0 - face) * spill;
}

// The board of one eye at q (1 is the rim of what can be seen), as light, and how much the
// light behind is let through (0 where something dark stands in front)
vec2 board(vec2 q, vec2 slide, float px)
{
    int which = int(kind + 0.5);
    float r = length(q);
    float open = clamp(pupil, 0.4, 1.6);
    float a0 = radians(spin);
    float light = 0.0;
    float through = 1.0;

    if (which == 1) {
        // Wheatley: a fine honeycomb of cells, a bright ring and a hot middle
        float pitch = 0.052;
        vec4 h = honeycomb(q / pitch);
        float c = length(q - h.xy * pitch);
        float drive = 0.2 + 0.2 * (1.0 - c * c)
            + 0.75 * exp(-pow((c - 0.74) / 0.075, 2.0))
            + 0.6 * exp(-pow(c / (0.5 * open), 2.0))
            + 0.5 * exp(-pow(c / (0.2 * open), 2.0))
            + 2.4 * exp(-pow(c / (0.065 * open), 2.0));
        float cell = lamp(hexEdge(h.xy) * pitch - 0.42 * pitch, px, 0.16 * pitch);
        light = drive * (0.92 + 0.16 * hash(h.zw)) * cell;
    } else if (which == 2) {
        // Anxiety: eight blocks of lamps that turn around a hot hub
        float pitch = 0.05;
        vec4 h = honeycomb(q / pitch);
        float c = length(q - h.xy * pitch);
        float hub = 0.1 + 1.6 * exp(-pow(c / (0.08 * open), 2.0)) + 0.6 * exp(-pow(c / (0.24 * open), 2.0));
        light = hub * lamp(hexEdge(h.xy) * pitch - 0.42 * pitch, px, 0.16 * pitch);
        // Each block is three tiles side by side
        float block = blocks(q, 8.0, 0.5, 0.78, 0.12, a0);
        float tiles = max(block, blocks(q, 24.0, 0.5, 0.78, 0.035, a0));
        light += 1.0 * lamp(tiles, px, 0.05);
        light += 0.35 * lamp(abs(r - 0.9) - 0.006, px, 0.006) + 0.3 * lamp(abs(r - 0.38) - 0.005, px, 0.005);
    } else if (which == 3) {
        // Anger: forty bars of light from a dark hub to the rim, every second one hotter
        float hub = 0.3 / max(0.6, open);
        float i;
        float d = bars(q, 40.0, hub + 0.05, 0.96, 0.042, a0, i);
        float hot = mod(i, 2.0) < 0.5 ? 1.45 : 1.0;
        // Each bar is a row of four lamps
        float seg = (0.96 - hub - 0.05) / 4.0;
        float along = abs(fract((r - hub - 0.05) / seg) - 0.5) * seg - (seg - 0.016) * 0.5;
        light = hot * lamp(max(d, along), px, 0.017);
        light += 0.26 * smoothstep(hub - 0.02, hub + 0.12, r);
        light += 1.4 * lamp(r - 0.055, px, 0.03);
        through = smoothstep(hub - 0.01, hub + 0.03, r) * 0.7 + 0.3;
    } else if (which == 4) {
        // Morality: three rings of blocks around a dark pupil with a rim of fine lamps
        float pr = 0.4 * open;
        light = 1.1 * lamp(blocks(q, 30.0, 0.8, 0.94, 0.022, a0 * 0.2), px, 0.04);
        light += 0.95 * lamp(blocks(q, 40.0, 0.62, 0.72, 0.024, -a0 * 0.3), px, 0.03);
        light += 0.8 * lamp(blocks(q, 52.0, 0.5, 0.56, 0.02, a0 * 0.5), px, 0.02);
        light += 1.6 * lamp(blocks(q, 64.0, pr - 0.035, pr, 0.012, 0.0), px, 0.012);
        light += 1.0 * lamp(r - 0.04, px, 0.02);
        light += 0.12 * smoothstep(pr, pr + 0.06, r);
        through = smoothstep(pr - 0.04, pr, r) * 0.92 + 0.08;
    } else if (which == 5) {
        // Curiosity: a bright honeycomb behind six blades that leave a six-sided opening;
        // the blades stand in front of the lamps and slide against them as the core turns
        float pitch = 0.056;
        vec4 h = honeycomb(q / pitch);
        float c = length(q - h.xy * pitch);
        float drive = 0.45 + 0.45 * smoothstep(0.9, 0.5, c) + 1.8 * exp(-pow(c / (0.07 * open), 2.0));
        light = drive * (0.92 + 0.16 * hash(h.zw)) * lamp(hexEdge(h.xy) * pitch - 0.41 * pitch, px, 0.16 * pitch);
        vec2 b = turn(-(radians(15.0) + a0)) * (q - slide * 0.35);
        float hole = clamp(0.42 * open, 0.18, 0.72);
        float edge = hexEdge(b) - hole * 0.8660254;
        float outer = 1.0 - smoothstep(0.86, 0.9, length(b));
        float blade = smoothstep(-px, px, edge) * outer;
        // Where one blade lies over the next: each side of the opening runs on past its corner
        float seam = 1.0, shade = 0.0;
        for (int k = 0; k < 6; k++) {
            float t = radians(60.0 * float(k));
            vec2 nk = vec2(cos(t), sin(t));
            float on = dot(b, nk) - hole * 0.8660254;
            float past = dot(b, vec2(-nk.y, nk.x)) - hole * 0.5;
            if (past > 0.0) {
                seam = min(seam, smoothstep(0.0, 1.5 * px + 0.004, abs(on)));
                shade += 0.5 + 0.5 * tanh(on / 0.05);
            }
        }
        through = 1.0 - blade;
        // Dark metal that catches the light of the opening on its edges and on its seams
        light *= through;
        float metal = 0.05 + 0.025 * mod(shade, 2.0) + 0.06 * smoothstep(0.9, 0.2, length(b));
        light += blade * (metal * seam + 0.55 * exp(-edge / 0.025) + 0.12 * (1.0 - seam) * exp(-edge / 0.25));
    } else if (which == 6) {
        // Space: a wreath of short bars around a hub of cells
        float pitch = 0.05;
        vec4 h = honeycomb(q / pitch);
        float c = length(q - h.xy * pitch);
        float hubR = 0.36 * open;
        float drive = 0.14 + 0.7 * smoothstep(hubR, hubR - 0.08, c) + 1.3 * exp(-pow(c / (0.08 * open), 2.0));
        light = drive * lamp(hexEdge(h.xy) * pitch - 0.42 * pitch, px, 0.16 * pitch);
        float i;
        light += 1.35 * lamp(bars(q, 28.0, 0.56, 0.86, 0.055, a0, i), px, 0.028);
        light += 0.4 * lamp(abs(r - 0.47) - 0.006, px, 0.006);
    } else if (which == 7) {
        // Adventure: a broad bar of square lamps with dark rows across it
        float pitch = 0.074;
        vec2 g = q / pitch;
        vec2 id = floor(g + 0.5);
        vec2 f = (g - id) * pitch;
        vec2 c = id * pitch;
        float cell = lamp(box(f, vec2(0.36 * pitch), 0.08 * pitch), px, 0.14 * pitch);
        float shape = box(c, vec2(0.8, 0.26 * open), 0.24 * open);
        float on = 1.0 - smoothstep(-0.02, 0.02, shape);
        float row = mod(id.y, 2.0) < 0.5 ? 0.18 : 1.0;
        float drive = 0.16 + on * row * (0.9 + 0.5 * smoothstep(0.7, 0.0, abs(c.x)));
        light = drive * (0.9 + 0.2 * hash(id)) * cell;
        light += 0.06 * (1.0 - smoothstep(0.0, 0.1, shape));
    } else {
        // Anyone else: a plain disc of cells, brightest in the middle
        float pitch = 0.05;
        vec4 h = honeycomb(q / pitch);
        float c = length(q - h.xy * pitch);
        float drive = 0.25 + 0.6 * smoothstep(0.85, 0.2, c) + 1.6 * exp(-pow(c / (0.2 * open), 2.0));
        light = drive * lamp(hexEdge(h.xy) * pitch - 0.42 * pitch, px, 0.16 * pitch);
    }
    return vec2(light, through);
}

void MAIN()
{
    // 1 at the inner edge of the ring that holds the glass
    vec2 q = spot * 1.165;
    vec3 v = normalize(sight);
    // How much a layer one unit of the model deeper moves across the eye, seen from here
    vec2 slide = vec2(-v.z, v.y) / max(0.25, -v.x) / 4.6;
    float px = max(length(fwidth(q)), 1e-5);

    // The board lies half a unit behind the glass, the haze that lights it a unit behind that
    vec2 qb = q + slide * 0.5;
    vec2 lights = board(qb, slide, px);
    float r = length(qb);
    // How strongly the haze behind the board glows in each eye: in the game the whole dome is
    // lit in the colour of the eye, and what is drawn on it is only brighter
    const float hazes[8] = float[8](0.32, 0.3, 0.14, 0.55, 0.34, 0.3, 0.44, 0.24);
    float haze = hazes[clamp(int(kind + 0.5), 0, 7)] * (0.35 + 0.65 * exp(-pow(length(q + slide * 1.5) / 0.85, 2.0)));
    float drive = lights.x + haze * lights.y;
    // The cells shimmer a very little, as lights do
    drive *= 1.0 + 0.025 * sin(time * 9.0 + hash(floor(qb * 20.0)) * TAU);
    // Towards the rim the board lies in the shadow of the ring
    drive *= mix(1.0, 0.3, smoothstep(0.78, 1.08, r));
    drive *= clamp(lit, 0.0, 1.8);

    // The colour: its own while it glows softly, towards white the harder it is driven
    vec3 base = tint.rgb;
    // (a warm light turns yellow as it gets hotter, as the bars on the red and orange eyes of
    // the game do; a cool one turns pale)
    vec3 hot = base.b > base.r ? mix(base, vec3(0.85, 0.97, 1.0), 0.6) : vec3(1.0, max(base.g, 0.8), max(base.b * 0.6, 0.28));
    vec3 col = base * min(drive, 0.9) + hot * max(drive - 0.6, 0.0) * 0.85 + vec3(max(drive - 1.6, 0.0) * 0.45);

    // The glass: dark, and it mirrors the pale room, more so where it is seen at a slant
    vec3 n = normalize(vec3(1.0, spot.y * 0.45, -spot.x * 0.45));
    vec3 m = reflect(v, n);
    // The room is pale above and dark below; a bright window stands high to the left
    float room = mix(0.02, 1.0, smoothstep(-0.05, 0.6, m.y)) * mix(0.7, 1.0, smoothstep(-0.5, 0.5, m.z));
    float window = pow(max(dot(m, normalize(vec3(0.75, 0.5, 0.42))), 0.0), 40.0);
    float fresnel = 0.04 + 0.96 * pow(1.0 - clamp(dot(-v, n), 0.0, 1.0), 5.0);
    col = col * 0.9 + vec3(0.9, 0.94, 1.0) * (room * (0.09 + fresnel * 0.6) + window * 0.12);

    FRAGCOLOR = vec4(col, 1.0);
}
