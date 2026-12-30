//! The butler for the QML module (../qml): a few functions of C around one of him, and a picture in the colours that Qt
//! mixes with what lies behind. Whatever goes wrong in here ends in here: the shell that draws him also holds the lock
//! screen, so he rather stands still than takes it down.

use std::panic::{AssertUnwindSafe, catch_unwind};
use strix_butler::{Butler, Colours};

pub struct Face {
    butler: Butler,
    width: usize,
    height: usize,
    /// Something went wrong: he does nothing any more
    lost: bool,
}
impl Face {
    fn with<T>(&mut self, or: T, does: impl FnOnce(&mut Face) -> T) -> T {
        if self.lost {
            return or;
        }
        catch_unwind(AssertUnwindSafe(|| does(self))).unwrap_or_else(|_| {
            self.lost = true;
            or
        })
    }
}

/// No picture is larger, whatever a window says
const MOST: usize = 4096;

/// He stands there, in a picture of so many pixels. With `arrives` he comes out of gold dust first
#[unsafe(no_mangle)]
pub extern "C" fn butler_new(width: usize, height: usize, arrives: bool) -> *mut Face {
    let (width, height) = (width.clamp(1, MOST), height.clamp(1, MOST));
    let made = catch_unwind(|| {
        let mut butler = Butler::new(width, height);
        butler.stays();
        if !arrives {
            butler.there();
        }
        butler
    });
    made.map_or(std::ptr::null_mut(), |butler| {
        Box::into_raw(Box::new(Face {
            butler,
            width,
            height,
            lost: false,
        }))
    })
}
/// # Safety
/// `face` is from `butler_new` and is not used afterwards
#[unsafe(no_mangle)]
pub unsafe extern "C" fn butler_free(face: *mut Face) {
    if !face.is_null() {
        drop(unsafe { Box::from_raw(face) });
    }
}
/// # Safety
/// `face` is from `butler_new`
#[unsafe(no_mangle)]
pub unsafe extern "C" fn butler_size(face: *mut Face, width: usize, height: usize) {
    let Some(face) = (unsafe { face.as_mut() }) else {
        return;
    };
    face.with((), |face| {
        (face.width, face.height) = (width.clamp(1, MOST), height.clamp(1, MOST));
        face.butler.sized(face.width, face.height);
    });
}
/// Ink, accent and alert, as 0xRRGGBB
///
/// # Safety
/// `face` is from `butler_new`
#[unsafe(no_mangle)]
pub unsafe extern "C" fn butler_colours(face: *mut Face, ink: u32, accent: u32, alert: u32) {
    let Some(face) = (unsafe { face.as_mut() }) else {
        return;
    };
    let of = |c: u32| [16, 8, 0].map(|at| (c >> at & 0xff) as f32 / 255.0);
    face.with((), |face| {
        face.butler.colours = Colours {
            ink: of(ink),
            accent: of(accent),
            alert: of(alert),
        }
    });
}
/// One line, as they go to the small display too. False when he did not understand it
///
/// # Safety
/// `face` is from `butler_new`, and `line` points to `length` bytes
#[unsafe(no_mangle)]
pub unsafe extern "C" fn butler_tell(face: *mut Face, line: *const u8, length: usize) -> bool {
    let Some(face) = (unsafe { face.as_mut() }) else {
        return false;
    };
    if line.is_null() {
        return false;
    }
    let bytes = unsafe { std::slice::from_raw_parts(line, length) };
    std::str::from_utf8(bytes)
        .is_ok_and(|line| face.with(false, |face| face.butler.tell(line).is_ok()))
}
/// So many seconds later
///
/// # Safety
/// `face` is from `butler_new`
#[unsafe(no_mangle)]
pub unsafe extern "C" fn butler_tick(face: *mut Face, seconds: f32) {
    let Some(face) = (unsafe { face.as_mut() }) else {
        return;
    };
    if seconds.is_finite() && seconds > 0.0 {
        face.with((), |face| face.butler.tick(seconds.min(1.0)));
    }
}
/// How he looks now, in `length` pixels of 0xAARRGGBB, the colours already mixed with how much they cover. False, and
/// nothing is written, when that is not the size of the picture
///
/// # Safety
/// `face` is from `butler_new`, and `out` has room for `length` pixels
#[unsafe(no_mangle)]
pub unsafe extern "C" fn butler_paint(face: *mut Face, out: *mut u32, length: usize) -> bool {
    let Some(face) = (unsafe { face.as_mut() }) else {
        return false;
    };
    if out.is_null() || length != face.width * face.height {
        return false;
    }
    let out = unsafe { std::slice::from_raw_parts_mut(out, length) };
    face.with(false, |face| {
        face.butler.prepare();
        face.butler.rows(0, out);
        true
    })
}
/// Whether he does things of his own at rest
///
/// # Safety
/// `face` is from `butler_new`
#[unsafe(no_mangle)]
pub unsafe extern "C" fn butler_lives(face: *mut Face, lives: bool) {
    let Some(face) = (unsafe { face.as_mut() }) else {
        return;
    };
    face.with((), |face| face.butler.lives = lives);
}
/// How much goes on: 0 nothing, 1 he breathes, 2 he does something
///
/// # Safety
/// `face` is from `butler_new`
#[unsafe(no_mangle)]
pub unsafe extern "C" fn butler_pace(face: *mut Face) -> i32 {
    let Some(face) = (unsafe { face.as_mut() }) else {
        return 0;
    };
    face.with(0, |face| face.butler.pace().into())
}
/// True when a tap has shown him what was new, once
///
/// # Safety
/// `face` is from `butler_new`
#[unsafe(no_mangle)]
pub unsafe extern "C" fn butler_saw(face: *mut Face) -> bool {
    let Some(face) = (unsafe { face.as_mut() }) else {
        return false;
    };
    face.with(false, |face| face.butler.says() == Some("seen"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn he_leaves_free_what_is_not_him() {
        for (w, h) in [(300, 300), (456, 280), (200, 420)] {
            let face = butler_new(w, h, false);
            let mut out = vec![7u32; w * h];
            unsafe {
                assert!(butler_tell(face, b"mood tea".as_ptr(), 8));
                butler_tick(face, 0.5);
                assert!(butler_paint(face, out.as_mut_ptr(), out.len()));
                assert!(!butler_paint(face, out.as_mut_ptr(), 5));
                butler_free(face);
            }
            assert_eq!(out[0], 0);
            assert!(out.iter().any(|p| p >> 24 == 255));
            // Mixed already: no colour is more than how much of it covers
            assert!(out.iter().all(|p| {
                [16, 8, 0]
                    .iter()
                    .all(|at| (p >> at & 0xff) <= (p >> 24) + 1)
            }));
        }
    }
    #[test]
    fn he_comes_to_rest() {
        let face = butler_new(300, 300, false);
        let mut out = vec![0; 300 * 300];
        let mut after = |seconds: u32| unsafe {
            for _ in 0..seconds * 30 {
                butler_tick(face, 1.0 / 30.0);
                assert!(butler_paint(face, out.as_mut_ptr(), out.len()));
            }
            butler_pace(face)
        };
        unsafe {
            butler_lives(face, false);
            // Nobody says a word for two minutes, and he neither sleeps nor goes dark
            assert_eq!(after(120), 1);
            butler_tell(face, b"mood thinking".as_ptr(), 13);
            assert_eq!(after(20), 2);
            butler_tell(face, b"mood quiet".as_ptr(), 10);
            assert_eq!(after(5), 0);
            butler_free(face);
        }
    }
    #[test]
    fn nonsense_is_no_harm() {
        let face = butler_new(0, 9_999_999, true);
        unsafe {
            assert!(!butler_tell(face, b"\xff\xfe".as_ptr(), 2));
            assert!(!butler_tell(face, std::ptr::null(), 2));
            butler_tick(face, f32::NAN);
            butler_size(face, 40, 40);
            assert!(butler_paint(face, vec![0; 1600].as_mut_ptr(), 1600));
            butler_free(face);
            butler_free(std::ptr::null_mut());
        }
    }
}
