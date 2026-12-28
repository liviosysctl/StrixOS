.pragma library
// Where the sun and the moon stand at a moment over a place, and where that is in a picture.
// Low precision formulas of the Astronomical Almanac: good to about a third of a degree, less than
// the width of the moon. Angles in degrees; `edge` and the numbers inside in radians.
const R = Math.PI / 180
const wrap = a => ((a % 360) + 540) % 360 - 180

/// { sun: { alt, az }, moon: { alt, az, lit, phase, edge } } at `ms` (since 1970) and a place.
/// lit: how much of the disc is lit; edge: to which side, from the top clockwise
function heaven(ms, lat, lon) {
    const n = ms / 86400000 - 10957.5
    const e = (23.439 - 0.0000004 * n) * R, lst = 280.46062 + 360.98564737 * n + lon, phi = lat * R
    function place(l, b) {
        const ra = Math.atan2(Math.sin(l) * Math.cos(e) - Math.tan(b) * Math.sin(e), Math.cos(l))
        const de = Math.asin(Math.sin(b) * Math.cos(e) + Math.cos(b) * Math.sin(e) * Math.sin(l))
        const h = lst * R - ra
        const alt = Math.asin(Math.sin(phi) * Math.sin(de) + Math.cos(phi) * Math.cos(de) * Math.cos(h))
        const az = Math.atan2(-Math.cos(de) * Math.sin(h), Math.sin(de) * Math.cos(phi) - Math.cos(de) * Math.cos(h) * Math.sin(phi))
        return { alt: alt / R, az: (az / R + 360) % 360 }
    }
    const g = (357.529 + 0.98560028 * n) * R
    const sl = 280.459 + 0.98564736 * n + 1.915 * Math.sin(g) + 0.02 * Math.sin(2 * g)
    const m = (134.963 + 13.064993 * n) * R, d = (297.850 + 12.190749 * n) * R, f = (93.272 + 13.22935 * n) * R
    const ml = 218.316 + 13.176396 * n + 6.289 * Math.sin(m) - 1.274 * Math.sin(m - 2 * d) + 0.658 * Math.sin(2 * d)
        + 0.214 * Math.sin(2 * m) - 0.186 * Math.sin(g) - 0.114 * Math.sin(2 * f)
    const mb = 5.128 * Math.sin(f) + 0.281 * Math.sin(m + f) + 0.278 * Math.sin(m - f) + 0.173 * Math.sin(2 * d - f)
    const sun = place(sl * R, 0), moon = place(ml * R, mb * R)
    // Seen from the ground and not from the middle of the earth the moon stands up to a degree lower;
    // the air lifts both at the horizon
    moon.alt -= 0.95 * Math.cos(moon.alt * R)
    for (const b of [sun, moon]) if (b.alt > -1) b.alt += 0.0167 / Math.tan((b.alt + 7.31 / (b.alt + 4.4)) * R)
    const away = Math.acos(Math.cos(mb * R) * Math.cos((ml - sl) * R)), da = (sun.az - moon.az) * R
    moon.lit = (1 - Math.cos(away)) / 2
    moon.phase = ((ml - sl) % 360 + 360) % 360 / 360
    moon.edge = Math.atan2(Math.cos(sun.alt * R) * Math.sin(da),
        Math.sin(sun.alt * R) * Math.cos(moon.alt * R) - Math.cos(sun.alt * R) * Math.sin(moon.alt * R) * Math.cos(da))
    return { sun: sun, moon: moon }
}

/// The same with x and y, the place in a picture as shares of its width and height. One looks towards
/// the noon sun: south, or north where it stands there. view, from Skies/index.json of StrixUI: the
/// `horizon`, how far the highest sun `rise`s over it, and how far to the `left` and the `right` they may stand
function inPicture(sky, lat, view) {
    const { horizon = 0.635, rise = 0.5, left = 0.2, right = 1 } = view || {}
    const noon = lat < 0 ? 0 : 180
    const seen = b => {
        const turn = wrap(b.az - noon) / 236
        const x = 0.5 + 2 * turn * (turn < 0 ? 0.5 - left : right - 0.5)
        const y = b.alt > 0 ? horizon - rise * Math.pow(b.alt / 68, 0.78) : horizon - b.alt * 0.012
        return Object.assign({}, b, { x: x, y: y })
    }
    return { sun: seen(sky.sun), moon: seen(sky.moon) }
}
