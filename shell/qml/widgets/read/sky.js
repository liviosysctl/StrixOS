// Where the sun and the moon stand, worked out here (after the Astronomical Almanac, low precision:
// the sun within a minute or two, the phase of the moon within an hour or so).
.pragma library

const RAD = Math.PI / 180

/// Days since the first of January 2000 at noon
function days(ms) { return ms / 86400000 - 10957.5 }

/// The sun on the day of `date` at a place: { rise, set, noon } as dates, `up` when it does not set
/// and `down` when it does not rise
function sun(date, lat, lon) {
    const noonUtc = Date.UTC(date.getFullYear(), date.getMonth(), date.getDate(), 12) - lon * 240000
    const n = days(noonUtc)
    const g = (357.529 + 0.98560028 * n) * RAD
    const q = 280.459 + 0.98564736 * n
    const l = (q + 1.915 * Math.sin(g) + 0.02 * Math.sin(2 * g)) * RAD
    const e = (23.439 - 0.00000036 * n) * RAD
    const decl = Math.asin(Math.sin(e) * Math.sin(l))
    // The equation of time, in minutes
    let ra = Math.atan2(Math.cos(e) * Math.sin(l), Math.cos(l)) / RAD
    const eot = 4 * (((q - ra) % 360 + 540) % 360 - 180)
    const noon = noonUtc - eot * 60000
    const cos = (Math.sin(-0.833 * RAD) - Math.sin(lat * RAD) * Math.sin(decl)) / (Math.cos(lat * RAD) * Math.cos(decl))
    if (cos > 1) return { noon: new Date(noon), rise: null, set: null, down: true, up: false }
    if (cos < -1) return { noon: new Date(noon), rise: null, set: null, down: false, up: true }
    const half = Math.acos(cos) / RAD * 240000
    return { noon: new Date(noon), rise: new Date(noon - half), set: new Date(noon + half), down: false, up: false }
}

/// The moon now: `phase` from 0 (new) over 0.5 (full) to 1, `light` the lit share of its disc
function moon(date) {
    const n = days(date.getTime())
    const sunG = (357.529 + 0.98560028 * n) * RAD
    const sunL = 280.459 + 0.98564736 * n + 1.915 * Math.sin(sunG)
    const m = (134.963 + 13.064993 * n) * RAD, d = (297.850 + 12.190749 * n) * RAD, f = (93.272 + 13.22935 * n) * RAD
    const l = 218.316 + 13.176396 * n + 6.289 * Math.sin(m) - 1.274 * Math.sin(m - 2 * d) + 0.658 * Math.sin(2 * d) - 0.186 * Math.sin(sunG) - 0.114 * Math.sin(2 * f)
    const phase = (((l - sunL) % 360 + 360) % 360) / 360
    return { phase: phase, light: (1 - Math.cos(phase * 2 * Math.PI)) / 2 }
}

function moonName(phase) {
    const names = ["New moon", "Waxing crescent", "First quarter", "Waxing gibbous", "Full moon", "Waning gibbous", "Last quarter", "Waning crescent"]
    // The four moments hold for a day around them, the times between for the rest
    const day = 1 / 29.53
    for (let i = 0; i < 4; i++) if (Math.abs(((phase - i / 4 + 0.5) % 1 + 1) % 1 - 0.5) < day) return names[2 * i]
    return names[2 * Math.floor(phase * 4) + 1]
}

/// The next time the moon has this phase, to within a few minutes
function nextPhase(date, phase) {
    let t = date.getTime()
    let ahead = ((phase - moon(date).phase) % 1 + 1) % 1
    if (ahead < 0.002) ahead += 1
    t += ahead * 29.530588 * 86400000
    for (let i = 0; i < 4; i++) {
        const off = ((phase - moon(new Date(t)).phase + 0.5) % 1 + 1) % 1 - 0.5
        t += off * 29.530588 * 86400000
    }
    return new Date(t)
}
