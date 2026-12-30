//! What he does, as poses over time.

use crate::num::{TAU, cos, exp, fract, lands, part, pow, sin, soft, spring, visit};
use crate::pose::{Pose, REST};

/// Every mood, with the word for it on the wire. Those with a length happen once
macro_rules! moods {
    ($($(#[$doc:meta])* $name:ident $word:literal $lasts:expr,)*) => {
        #[derive(Clone, Copy, PartialEq, Eq, Debug)]
        pub enum Mood { $($(#[$doc])* $name,)* }
        impl Mood {
            pub const ALL: &'static [Mood] = &[$(Mood::$name,)*];
            pub fn word(self) -> &'static str { match self { $(Mood::$name => $word,)* } }
            /// How long it takes; 0 lasts until another one is set
            pub fn lasts(self) -> f32 { match self { $(Mood::$name => $lasts,)* } }
            pub fn named(word: &str) -> Option<Mood> { Self::ALL.iter().copied().find(|m| m.word() == word) }
        }
    };
}

moods! {
    Rest "rest" 0.0,
    Listening "listening" 0.0,
    Thinking "thinking" 0.0,
    Talking "talking" 0.0,
    /// He looks something up: the glass becomes a lens
    Searching "searching" 0.0,
    /// He writes a file or a long answer
    Writing "writing" 0.0,
    /// Something long runs, and the points show how far it is
    Working "working" 0.0,
    /// Something waits for a yes or a no
    Asking "asking" 0.0,
    /// A server is down, or something else that cannot wait
    Alarm "alarm" 0.0,
    /// The homelab is out of reach
    Lost "lost" 0.0,
    Timer "timer" 0.0,
    Music "music" 0.0,
    Rain "rain" 0.0,
    Snow "snow" 0.0,
    Asleep "asleep" 0.0,
    /// A game runs: he is still and nearly dark
    Quiet "quiet" 0.0,
    Greeting "greeting" 2.2,
    Done "done" 2.0,
    Fault "fault" 4.7,
    Cheer "cheer" 2.7,
    Nod "nod" 1.3,
    Shake "shake" 1.5,
    Poke "poke" 0.9,
    Dizzy "dizzy" 3.4,
    Wake "wake" 1.6,
    // Small things he does when nothing goes on
    Twirl "twirl" 1.9,
    Polish "polish" 3.6,
    Glance "glance" 2.6,
    Tidy "tidy" 3.0,
    /// Somebody touched him while he did something of his own: he is at their service
    Attend "attend" 1.4,
    // What he does then, see `life`
    Tea "tea" 16.0,
    Read "read" 40.0,
    Doze "doze" 14.0,
    Moth "moth" 14.0,
    Juggle "juggle" 8.0,
    Sneeze "sneeze" 6.0,
    Stars "stars" 14.0,
    Rose "rose" 14.0,
    Chess "chess" 20.0,
}
impl Mood {
    /// Something of his own that he leaves at once when he is wanted
    pub fn scene(self) -> bool {
        crate::life::SCENES.contains(&self)
    }
    /// Something that means nothing: nobody has to look
    pub fn idle(self) -> bool {
        self.scene() || self == Mood::Attend || crate::life::GESTURES.contains(&self)
    }
}

/// What he is told from outside
#[derive(Clone, Copy)]
pub struct Told {
    /// How far the work is, 0 to 1; below 0 nobody knows
    pub progress: f32,
    /// How much of the timer is left, 0 to 1
    pub left: f32,
    /// What the music does: whether any is heard, the last hit as it fades, and to which side he nods with it
    pub sound: f32,
    pub hit: f32,
    pub side: f32,
}

/// He falls asleep in this time
const DOZE: f32 = 1.1;

pub fn wink(t: f32) -> f32 {
    visit(fract(t / 5.7) * 5.7, 5.2, 5.3, 5.36, 5.5)
}
pub fn wink_talking(t: f32) -> f32 {
    let u = fract(t / 5.3) * 5.3;
    if u > 4.9 && u < 5.2 {
        sin((u - 4.9) / 0.3 * TAU / 2.0)
    } else {
        0.0
    }
}
/// Swings and dies away
fn rings_out(u: f32, fast: f32, fades: f32) -> f32 {
    if u <= 0.0 {
        0.0
    } else {
        sin(u * fast) * exp(-u * fades)
    }
}

/// `u` is the time in the mood, `t` any clock that runs on
pub fn pose(mood: Mood, u: f32, t: f32, told: &Told) -> Pose {
    match mood {
        Mood::Rest => Pose {
            breath: 1.0,
            lid: wink(t),
            glint: fract(part(fract(t / 9.0) * 9.0, 7.4, 8.3)),
            ..REST
        },
        Mood::Listening => Pose {
            listen: 1.0,
            wide: 0.6 * soft(u * 3.0),
            lid: 0.9 * wink(t),
            ..REST
        },
        Mood::Thinking => {
            let e = soft(u * 2.5);
            Pose {
                think: e,
                look_x: 3.0 * e,
                look_y: -4.0 * e,
                lid: wink(t),
                ..REST
            }
        }
        Mood::Talking => Pose {
            breath: 1.0,
            talk: 1.0,
            lid: wink_talking(t),
            ..REST
        },
        Mood::Searching => {
            let (x, y) = lens(u);
            let e = spring(part(u, 0.0, 0.8), 2.0, 5.0);
            Pose {
                seek: e,
                look_x: (x - 100.0) * 0.06 * e,
                look_y: (y - 110.0) * 0.05 * e,
                wide: 0.5 * e,
                lid: wink(t),
                ..REST
            }
        }
        Mood::Writing => {
            let e = soft(u / 0.6);
            let along = fract(u / crate::scene::LINE);
            Pose {
                pen: e,
                breath: 0.4,
                look_x: (-4.0 + 9.0 * soft(along * 1.3)) * e,
                look_y: 4.5 * e,
                lid: 0.25 * e + 0.75 * wink(t),
                ..REST
            }
        }
        Mood::Working => {
            let e = soft(u / 0.6);
            Pose {
                level: e,
                look_x: 4.0 * e,
                look_y: -e,
                lid: wink(t),
                ..REST
            }
        }
        Mood::Asking => {
            let e = spring(part(u, 0.0, 0.7), 2.0, 5.0);
            let again = visit(fract(u / 6.0) * 6.0, 3.0, 3.25, 3.6, 4.0);
            Pose {
                turn: 0.075 * e,
                side: 3.0 * e,
                wide: 0.7 * e,
                hat_up: 5.0 * again,
                listen: 0.35 * e,
                lid: 0.9 * wink(t),
                ..REST
            }
        }
        Mood::Alarm => {
            let v = fract(u / 1.6) * 1.6;
            let hop = visit(v, 0.0, 0.12, 0.16, 0.42);
            Pose {
                rings: soft(u * 4.0),
                wide: 1.0,
                hat_up: 9.0 * hop,
                hat_turn: 0.05 * hop,
                glass_swing: 1.6 * rings_out(v, 26.0, 5.0),
                ..REST
            }
        }
        Mood::Lost => {
            let e = soft((u - 1.4) / 0.8);
            let looks = visit(fract(u / 7.0) * 7.0, 2.4, 2.9, 4.6, 5.2);
            Pose {
                fallen: part(u, 0.0, 2.2),
                look_x: (6.0 * looks + 1.0) * e,
                look_y: 2.0 * e * looks,
                wide: 0.5 * e * looks,
                lid: 0.35 * e * (1.0 - looks) + 0.65 * wink(t),
                ..REST
            }
        }
        Mood::Timer => {
            let e = spring(part(u, 0.0, 0.9), 2.0, 5.0);
            let looks = visit(fract(u / 11.0) * 11.0, 1.0, 1.3, 2.4, 2.8);
            let soon = part(told.left, 0.12, 0.0);
            Pose {
                watch: e,
                breath: 1.0,
                look_x: 3.0 * looks,
                look_y: 5.0 * looks,
                wide: 0.7 * soon,
                lid: 0.3 * looks + 0.7 * wink(t),
                ..REST
            }
        }
        Mood::Music => {
            let (hit, side) = (told.hit, told.side);
            let e = soft(u / 0.6) * told.sound;
            Pose {
                pulse: e,
                breath: 1.0 - e,
                down: (4.5 * hit - 1.0) * e,
                turn: 0.035 * side * hit * e,
                hat_up: 3.0 * hit * e,
                hat_turn: 0.05 * side * hit * e,
                curl: 0.25 * hit * e,
                lid: (0.55 * e).max(wink(t) * (1.0 - e)),
                ..REST
            }
        }
        Mood::Rain => {
            let up = visit(fract(u / 8.0) * 8.0, 3.0, 3.4, 5.0, 5.5);
            Pose {
                rain: soft(u / 0.8),
                breath: 0.6,
                look_y: -4.0 * up,
                look_x: -2.0 * up,
                lid: 0.2 + 0.8 * wink(t) - 0.2 * up,
                ..REST
            }
        }
        Mood::Snow => {
            // Now and then he shakes it off
            let v = fract(u / 16.0) * 16.0;
            let shiver = visit(v, 13.6, 13.7, 14.3, 14.5) * sin(v * 42.0);
            Pose {
                snow: soft(u / 1.2),
                breath: 0.6,
                turn: 0.022 * shiver,
                hat_turn: 0.03 * shiver,
                lid: (0.15 + wink(t)).min(1.0),
                ..REST
            }
        }
        Mood::Asleep => {
            let e = soft(u / DOZE);
            Pose {
                breath: 1.6 * e,
                lid: e,
                hat_up: -17.0 * e - 0.01,
                hat_turn: -0.07 * e,
                down: 1.6 * sin(t * 1.1) * e,
                dark: 0.45 * soft((u - 1.0) / 2.0),
                ..REST
            }
        }
        Mood::Quiet => Pose {
            dark: 0.86 * soft(u / 0.8),
            lid: 0.5 * soft(u / 0.8),
            ..REST
        },

        Mood::Greeting => {
            let e = visit(u, 0.2, 0.8, 1.5, 2.2);
            Pose {
                breath: 0.5,
                hat_up: 13.0 * e,
                hat_side: 13.0 * e,
                hat_turn: 0.24 * e,
                down: 9.0 * e,
                lid: visit(u, 0.7, 0.9, 1.4, 1.6),
                ..REST
            }
        }
        Mood::Done => {
            let e = visit(u, 0.2, 0.8, 1.3, 2.0);
            Pose {
                breath: 0.5,
                down: 13.0 * e,
                turn: -0.07 * e,
                high: 1.0 - 0.09 * e,
                lid: e,
                ..REST
            }
        }
        Mood::Fault => {
            let fallen = if u < 0.25 {
                0.0
            } else if u < 0.6 {
                pow((u - 0.25) / 0.35, 2.0)
            } else {
                1.0 - soft((u - 3.7) / 0.8)
            };
            let swing = if u < 3.8 {
                7.0 * rings_out(u - 0.6, 7.0, 1.1)
            } else {
                0.0
            };
            Pose {
                breath: 0.4,
                glass_out: fallen,
                glass_swing: swing,
                wide: visit(u, 0.3, 0.45, 3.4, 4.0),
                lid: visit(u, 4.3, 4.4, 4.5, 4.7),
                ..REST
            }
        }
        Mood::Cheer => {
            // Even now he keeps his countenance: he throws the hat up, it turns over once, and then he bows
            let v = part(u, 0.4, 1.55);
            let landed = lands(u, 1.55, 0.45);
            let duck = visit(u, 0.05, 0.32, 0.36, 0.52);
            let bows = visit(u, 1.85, 2.15, 2.3, 2.7);
            Pose {
                down: 6.0 * duck + 8.0 * bows,
                high: (1.0 - 0.06 * duck - 0.05 * bows) * (0.7 + 0.3 * landed),
                hat_up: 62.0 * 4.0 * v * (1.0 - v),
                hat_turn: if v < 1.0 { TAU * soft(v) } else { 0.0 },
                turn: -0.04 * bows,
                look_y: -5.0 * visit(u, 0.5, 0.7, 1.2, 1.5),
                brow: 0.5 * visit(u, 0.4, 0.6, 1.4, 1.7),
                lid: 0.8 * bows,
                breath: 0.5,
                ..REST
            }
        }
        Mood::Nod => {
            let e = visit(u, 0.05, 0.22, 0.24, 0.5) + 0.6 * visit(u, 0.55, 0.7, 0.72, 1.0);
            Pose {
                down: 11.0 * e,
                high: 1.0 - 0.05 * e,
                turn: -0.03 * e,
                lid: 0.7 * e,
                ..REST
            }
        }
        Mood::Shake => {
            let e = sin(part(u, 0.05, 1.35) * TAU * 1.5)
                * soft(part(u, 0.0, 0.15))
                * (1.0 - soft(part(u, 1.0, 1.4)));
            Pose {
                yaw: 0.34 * e,
                turn: 0.02 * e,
                hat_turn: -0.03 * e,
                lid: 0.55 * visit(u, 0.0, 0.15, 1.1, 1.4),
                ..REST
            }
        }
        Mood::Poke => {
            // Touched, not shaken: the hat settles, and he raises a brow
            let e = rings_out(u, 15.0, 7.0);
            Pose {
                high: 1.0 - 0.045 * e,
                down: 1.5 * e,
                brow: visit(u, 0.05, 0.2, 0.55, 0.9),
                hat_up: 4.0 * visit(u, 0.05, 0.16, 0.2, 0.45),
                glass_swing: 1.0 * rings_out(u, 28.0, 7.0),
                ..REST
            }
        }
        Mood::Dizzy => {
            // The glass falls out of his eye, he collects himself, and it goes back
            let e = visit(u, 0.0, 0.2, 1.5, 2.6);
            let a = u * 5.5;
            Pose {
                glass_out: 0.7 * visit(u, 0.0, 0.25, 2.3, 2.9),
                glass_swing: 9.0 * sin(u * 7.0) * exp(-0.7 * u) * e,
                look_x: 2.6 * cos(a) * e,
                look_y: 2.0 * sin(a) * e,
                wide: 0.35 * e,
                hat_turn: 0.055 * sin(a * 0.8) * e,
                turn: 0.03 * sin(a * 0.8 + 1.2) * e,
                side: 2.0 * sin(a * 0.8) * e,
                lid: visit(u, 1.7, 1.9, 2.0, 2.3).max(visit(u, 2.9, 3.0, 3.1, 3.3)),
                ..REST
            }
        }
        Mood::Wake => {
            // Out of sleep: the hat jumps up from his eyes, he blinks twice
            let e = 1.0 - spring(part(u, 0.1, 0.7), 2.0, 5.0);
            Pose {
                hat_up: -17.0 * e,
                hat_turn: -0.07 * e,
                lid: (e.max(0.0)
                    + visit(u, 0.8, 0.88, 0.92, 1.0)
                    + visit(u, 1.15, 1.22, 1.26, 1.36))
                .min(1.0),
                wide: 0.6 * visit(u, 0.5, 0.7, 1.2, 1.6),
                dark: 0.45 * (1.0 - soft(u / 0.6)),
                ..REST
            }
        }
        Mood::Twirl => {
            let e = visit(u, 0.1, 0.4, 1.4, 1.8);
            Pose {
                breath: 1.0,
                curl: (0.55 + 0.35 * sin(u * 9.0)) * e,
                look_x: -3.0 * e,
                look_y: 3.0 * e,
                lid: 0.35 * e,
                hat_turn: 0.025 * e,
                ..REST
            }
        }
        Mood::Polish => {
            // He takes the glass out, it catches the light twice, and it goes back
            let e = visit(u, 0.1, 0.6, 2.7, 3.3);
            let rub = visit(u, 0.7, 0.9, 1.6, 1.8);
            let shine = fract(part(u, 1.75, 2.2)) + fract(part(u, 2.25, 2.65));
            Pose {
                breath: 1.0,
                glass_out: 0.62 * e,
                glass_swing: 3.4 * sin(u * 24.0) * rub,
                glint: shine,
                look_x: -3.0 * e,
                look_y: 1.0 * e,
                wide: -0.1 * e,
                ..REST
            }
        }
        Mood::Glance => {
            let (l, r) = (
                visit(u, 0.1, 0.35, 0.95, 1.2),
                visit(u, 1.15, 1.4, 2.1, 2.4),
            );
            Pose {
                breath: 1.0,
                yaw: 0.16 * (r - l),
                look_x: 5.0 * (r - l),
                lid: visit(u, 1.05, 1.12, 1.16, 1.24),
                hat_turn: 0.02 * (r - l),
                ..REST
            }
        }
        Mood::Tidy
        | Mood::Attend
        | Mood::Tea
        | Mood::Read
        | Mood::Doze
        | Mood::Moth
        | Mood::Juggle
        | Mood::Sneeze
        | Mood::Stars => crate::life::pose(mood, u, t),
        Mood::Rose | Mood::Chess => crate::table::pose(mood, u, t),
    }
}

/// Where the glass looks while he searches: over the points, line by line, and never twice the same way
pub fn lens(u: f32) -> (f32, f32) {
    let e = soft(part(u, 0.0, 0.8));
    let (x, y) = (
        138.0 + 27.0 * sin(u * 1.25),
        98.0 + 50.0 * sin(u * 0.73 + 2.4),
    );
    (
        crate::form::GLASS.0 + (x - crate::form::GLASS.0) * e,
        crate::form::GLASS.1 + (y - crate::form::GLASS.1) * e,
    )
}
