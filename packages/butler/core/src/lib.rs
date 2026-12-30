//! The butler of Strix: his drawing, his moods, what he brings and his life at rest. No system, no files, no clock of its
//! own: whoever runs it says how much time went by and fetches the picture row by row. The desktop, the small display on
//! the desk and the preview in the browser run the same code.
#![no_std]

extern crate alloc;

mod butler;
mod dust;
mod form;
mod frame;
mod life;
mod moods;
mod num;
mod parts;
mod path;
mod pose;
mod props;
mod raster;
mod scene;
mod sheet;
mod table;
mod voice;

pub use butler::{Butler, Moment};
pub use frame::{Brush, Colours, Screen};
pub use moods::Mood;
pub use props::Thing;
