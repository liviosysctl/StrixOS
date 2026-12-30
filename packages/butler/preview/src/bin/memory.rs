//! How much memory the drawing needs at most, over all that he can do: memory

use std::{
    alloc::{GlobalAlloc, Layout, System},
    sync::atomic::{AtomicUsize, Ordering::Relaxed},
};
use strix_butler::{Butler, Mood, Thing};

struct Counts;
static NOW: AtomicUsize = AtomicUsize::new(0);
static MOST: AtomicUsize = AtomicUsize::new(0);
// SAFETY: it only counts and hands everything on
unsafe impl GlobalAlloc for Counts {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        MOST.fetch_max(
            NOW.fetch_add(layout.size(), Relaxed) + layout.size(),
            Relaxed,
        );
        unsafe { System.alloc(layout) }
    }
    unsafe fn dealloc(&self, at: *mut u8, layout: Layout) {
        NOW.fetch_sub(layout.size(), Relaxed);
        unsafe { System.dealloc(at, layout) }
    }
}
#[global_allocator]
static COUNTS: Counts = Counts;

fn main() {
    let mut picture = vec![0u16; 456 * 280];
    let before = NOW.load(Relaxed);
    let mut butler = Butler::new(456, 280);
    let mut lines: Vec<String> = vec!["here".into(), "band red gold cream".into(), "loud 1".into()];
    for mood in Mood::ALL {
        lines.push(format!("mood {}", mood.word()));
        lines.extend(Thing::ALL.map(|thing| format!("bring {} 3", thing.word())));
    }
    lines.extend(["leave", "arrive"].map(String::from));
    for line in lines {
        butler.tell(&line).expect("line");
        for _ in 0..150 {
            butler.tell("here").expect("here");
            butler.tick(1.0 / 30.0);
            butler.prepare();
        }
        butler.rows(0, &mut picture);
    }
    println!("the butler himself {} B", size_of::<Butler>());
    println!(
        "at most {} KB, now {} KB",
        (MOST.load(Relaxed) - before) / 1024,
        (NOW.load(Relaxed) - before) / 1024
    );
}
