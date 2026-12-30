//! How he holds himself: everything that can move in him, as numbers that can be mixed.

use crate::num::mix;

macro_rules! pose {
    ($($(#[$doc:meta])* $name:ident = $rest:expr,)*) => {
        #[derive(Clone, Copy, PartialEq, Debug)]
        pub struct Pose { $($(#[$doc])* pub $name: f32,)* }
        /// He stands and does nothing
        pub const REST: Pose = Pose { $($name: $rest,)* };
        impl Pose {
            pub fn mixed(a: &Pose, b: &Pose, t: f32) -> Pose { Pose { $($name: mix(a.$name, b.$name, t),)* } }
        }
    };
}

pose! {
    hat_up = 0.0,
    hat_side = 0.0,
    hat_turn = 0.0,
    /// All of him, as he bows
    side = 0.0,
    down = 0.0,
    turn = 0.0,
    high = 1.0,
    /// His face, to one side and the other
    yaw = 0.0,
    /// The glass: how far it fell out of his eye, and how far it swings there
    glass_out = 0.0,
    glass_swing = 0.0,
    look_x = 0.0,
    look_y = 0.0,
    wide = 0.0,
    /// Only the eye behind the glass opens wider, as others raise a brow
    brow = 0.0,
    lid = 0.0,
    /// A streak of light that runs over the glass, 0 to 1
    glint = 0.0,
    /// The two halves of the moustache like wings, and only its tips
    beat = 0.0,
    curl = 0.0,
    // What the points do
    breath = 0.0,
    think = 0.0,
    listen = 0.0,
    talk = 0.0,
    pulse = 0.0,
    /// The points show how full something is
    level = 0.0,
    /// The points lie on the ground
    fallen = 0.0,
    // What is around him, 0 to 1
    seek = 0.0,
    pen = 0.0,
    watch = 0.0,
    rings = 0.0,
    rain = 0.0,
    snow = 0.0,
    /// Something of his own is out of its place, and how much room it needs beside him
    own = 0.0,
    room = 0.0,
    /// The moustache is lifted over a cup, and its steam sits on the glass
    lip = 0.0,
    fog = 0.0,
    /// How dark it is
    dark = 0.0,
}
