//! Sums and curves in single precision, the same on the chip and on the PC. The chip has no unit for doubles, so nothing
//! here uses them.

pub const PI: f32 = core::f32::consts::PI;
pub const TAU: f32 = core::f32::consts::TAU;
/// A place, x to the right and y down
pub type P = (f32, f32);

pub fn floor(v: f32) -> f32 {
    let whole = v as i32 as f32;
    if whole > v { whole - 1.0 } else { whole }
}
pub fn fract(v: f32) -> f32 {
    v - floor(v)
}
/// The chip has neither roots nor divisions in hardware, only a slow program for them. Both of these begin with a guess
/// out of the bits of the number and come so near in a few steps that no pixel tells the difference
pub fn sqrt(v: f32) -> f32 {
    if v < 1e-12 {
        return 0.0;
    }
    let half = 0.5 * v;
    let mut per = f32::from_bits(0x5f37_5a86 - (v.to_bits() >> 1));
    for _ in 0..3 {
        per *= 1.5 - half * per * per;
    }
    v * per
}
/// One divided by it. For anything but 0
pub fn per(v: f32) -> f32 {
    let mut per = f32::from_bits(0x7ef3_11c7u32.wrapping_sub(v.to_bits()));
    for _ in 0..3 {
        per *= 2.0 - v * per;
    }
    per
}
pub fn hypot(x: f32, y: f32) -> f32 {
    sqrt(x * x + y * y)
}
pub fn exp(v: f32) -> f32 {
    libm::expf(v)
}
pub fn pow(v: f32, by: f32) -> f32 {
    libm::powf(v, by)
}
pub fn sin(v: f32) -> f32 {
    let x = v - floor(v * (1.0 / TAU) + 0.5) * TAU;
    let x = if x > PI / 2.0 {
        PI - x
    } else if x < -PI / 2.0 {
        -PI - x
    } else {
        x
    };
    let q = x * x;
    x * (1.0 - q * (0.166_666_67 - q * (0.008_333_33 - q * (0.000_198_409 - q * 0.000_002_752_6))))
}
pub fn cos(v: f32) -> f32 {
    sin(v + PI / 2.0)
}
pub fn asin(v: f32) -> f32 {
    libm::asinf(v)
}
pub fn atan2(y: f32, x: f32) -> f32 {
    libm::atan2f(y, x)
}

pub fn mix(a: f32, b: f32, t: f32) -> f32 {
    a + (b - a) * t
}
pub fn between(a: P, b: P, t: f32) -> P {
    (mix(a.0, b.0, t), mix(a.1, b.1, t))
}
pub fn unit(v: f32) -> f32 {
    v.clamp(0.0, 1.0)
}
/// How far something is that begins and ends at these moments
pub fn part(u: f32, from: f32, to: f32) -> f32 {
    unit((u - from) / (to - from))
}
pub fn soft(v: f32) -> f32 {
    let v = unit(v);
    v * v * (3.0 - 2.0 * v)
}
/// There and back: comes from a to b, goes from c to d
pub fn visit(u: f32, a: f32, b: f32, c: f32, d: f32) -> f32 {
    soft((u - a) / (b - a)) * (1.0 - soft((u - c) / (d - c)))
}
pub fn out(v: f32) -> f32 {
    let w = 1.0 - v;
    1.0 - w * w * w
}
/// Swings past its place and comes to rest
pub fn spring(v: f32, turns: f32, hard: f32) -> f32 {
    if v <= 0.0 {
        0.0
    } else if v >= 1.0 {
        1.0
    } else {
        1.0 - cos(v * PI * turns) * exp(-hard * v) * (1.0 - v)
    }
}
/// Lands, and gives a little
pub fn lands(u: f32, at: f32, lasts: f32) -> f32 {
    let v = (u - at) / lasts;
    if !(0.0..=1.0).contains(&v) {
        1.0
    } else {
        1.0 - 0.15 * sin(v * PI * 2.5) * pow(1.0 - v, 1.5)
    }
}
/// The same number always gives the same chance, 0 to 1
pub fn chance(n: u32) -> f32 {
    let mut h = n.wrapping_mul(0x9e37_79b9) ^ 0x5bd1_e995;
    h = (h ^ (h >> 15)).wrapping_mul(0x85eb_ca6b);
    h = (h ^ (h >> 13)).wrapping_mul(0xc2b2_ae35);
    ((h ^ (h >> 16)) & 0xffff) as f32 / 65536.0
}
