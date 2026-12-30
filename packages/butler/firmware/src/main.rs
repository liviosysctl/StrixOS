//! The butler of Strix on the ESP32-S3 of a small AMOLED display. The PC says over USB what goes on, he shows it.
//!
//! Both cores paint. As soon as a frame is ready, the second one sends it to the panel while the first one goes on with
//! the next. No radio, no network, no password: the USB line is all there is.
#![no_std]
#![no_main]

extern crate alloc;

mod line;
mod panel;
mod senses;

use alloc::{boxed::Box, format, vec::Vec};
use core::{
    ptr::{addr_of_mut, null_mut},
    sync::atomic::{AtomicPtr, AtomicU8, AtomicU32, AtomicUsize, Ordering::*},
};
use esp_backtrace as _;
use esp_hal::{
    clock::CpuClock,
    dma_rx_buffer, dma_tx_buffer,
    gpio::{Level, Output, OutputConfig},
    i2c::master::{Config as I2cConfig, I2c},
    psram::{Psram, PsramConfig},
    spi::{
        Mode,
        master::{Config as SpiConfig, Spi},
    },
    system::{CpuControl, Stack},
    time::{Duration, Instant, Rate},
    timer::timg::{MwdtStage, TimerGroup},
    usb::usb_serial_jtag::{Config as UsbConfig, UsbSerialJtag},
};
use line::Line;
use panel::{HEIGHT, PIECE, Panel, WIDTH};
use senses::{Felt, Senses};
use strix_butler::{Brush, Butler};

esp_bootloader_esp_idf::esp_app_desc!();

/// So many rows are painted at a time
const ROWS: usize = 8;
const PARTS: usize = HEIGHT / ROWS;

/// What the two cores share. The first one makes a frame ready and publishes it by `NUMBER`; then both take parts of it
/// until none is left. Nobody touches the butler until all parts are `DONE`, and no picture is painted over before it
/// was `SENT`.
static BUTLER: AtomicPtr<Butler> = AtomicPtr::new(null_mut());
static PICTURES: [AtomicPtr<u16>; 2] = [AtomicPtr::new(null_mut()), AtomicPtr::new(null_mut())];
static NUMBER: AtomicU32 = AtomicU32::new(0);
/// The next part that nobody has taken yet, behind the number of its frame, so that nobody takes one of another frame
static TAKEN: AtomicU32 = AtomicU32::new(0);
static DONE: AtomicUsize = AtomicUsize::new(PARTS);
static SENT: AtomicU32 = AtomicU32::new(0);
/// How bright the panel shall be, and whether it stands on its other side
static LIGHT: AtomicU8 = AtomicU8::new(0);
static TURNED: AtomicU8 = AtomicU8::new(0);

/// How long the four steps of a frame take, in microseconds, slowly averaged: it is made ready, painted, waited for the
/// panel, and sent (this one on the second core)
static STEPS: [AtomicU32; 4] = [const { AtomicU32::new(0) }; 4];
fn lasted(step: usize, since: Instant) {
    let (now, before) = (
        since.elapsed().as_micros() as u32,
        STEPS[step].load(Relaxed),
    );
    STEPS[step].store((before * 15 + now) / 16, Relaxed);
}

static mut SECOND: Stack<16384> = Stack::new();

/// The next part of this frame, if there is one left
fn take(number: u32) -> Option<usize> {
    let taken = TAKEN.try_update(AcqRel, Acquire, |taken| {
        (taken >> 8 == number & 0xff_ffff && (taken & 0xff) < PARTS as u32).then_some(taken + 1)
    });
    taken.ok().map(|taken| (taken & 0xff) as usize)
}
/// Paints parts of a frame until all are taken
fn paint(number: u32, brush: &mut Brush) {
    let picture = PICTURES[(number % 2) as usize].load(Acquire);
    while let Some(part) = take(number) {
        // SAFETY: the first core lends the butler until all parts are done, and every part is given out once
        unsafe {
            let butler = &*BUTLER.load(Acquire);
            let rows =
                core::slice::from_raw_parts_mut(picture.add(part * ROWS * WIDTH), ROWS * WIDTH);
            butler.paint(brush, part * ROWS, rows);
        }
        DONE.fetch_add(1, AcqRel);
    }
}

/// The second core: it helps to paint, then it sends the picture
fn second(mut panel: Panel) -> ! {
    let mut brush = Brush::new(WIDTH);
    let (mut last, mut light, mut turned) = (0, 0, 0);
    loop {
        let number = NUMBER.load(Acquire);
        if number == last {
            core::hint::spin_loop();
            continue;
        }
        last = number;
        paint(number, &mut brush);
        while DONE.load(Acquire) < PARTS {
            core::hint::spin_loop();
        }
        if turned != TURNED.load(Relaxed) {
            turned = TURNED.load(Relaxed);
            panel.turned(turned == 1);
        }
        // SAFETY: all parts are done, and the first core leaves this picture alone until it was sent
        let began = Instant::now();
        panel.show(unsafe {
            core::slice::from_raw_parts(
                PICTURES[(number % 2) as usize].load(Acquire),
                WIDTH * HEIGHT,
            )
        });
        lasted(3, began);
        if light != LIGHT.load(Relaxed) {
            light = LIGHT.load(Relaxed);
            panel.light(light);
        }
        SENT.store(number, Release);
    }
}

#[esp_hal::main]
fn main() -> ! {
    let p = esp_hal::init(esp_hal::Config::default().with_cpu_clock(CpuClock::max()));
    esp_alloc::heap_allocator!(size: 208 * 1024);
    // The pictures lie in the large memory, all that is reckoned with in the small and fast one
    let (large, room) = Psram::new(p.PSRAM, PsramConfig::default()).raw_parts();
    assert!(room > 2 * WIDTH * HEIGHT * 2, "no room for the pictures");
    // SAFETY: nobody else uses this memory
    unsafe {
        let pictures = 2 * WIDTH * HEIGHT * 2;
        core::ptr::write_bytes(large, 0, pictures);
        // What the small memory cannot hold goes into the rest of it: slower, but no reason to fall over
        esp_alloc::HEAP.add_region(esp_alloc::HeapRegion::new(
            large.add(pictures),
            room - pictures,
            esp_alloc::MemoryCapability::External.into(),
        ));
    }
    for (i, picture) in PICTURES.iter().enumerate() {
        picture.store(
            unsafe { large.cast::<u16>().add(i * WIDTH * HEIGHT) },
            Release,
        );
    }

    let bus = I2c::new(
        p.I2C0,
        I2cConfig::default().with_frequency(Rate::from_khz(300)),
    )
    .expect("i2c")
    .with_sda(p.GPIO47)
    .with_scl(p.GPIO48);
    let mut senses = Senses::new(bus);
    let high = || OutputConfig::default();
    let select = [
        Output::new(p.GPIO9, Level::High, high()),
        Output::new(p.GPIO46, Level::High, high()),
    ];
    let mut reset = Output::new(p.GPIO21, Level::High, high());
    let bus = Spi::new(
        p.SPI2,
        SpiConfig::default()
            .with_frequency(Rate::from_mhz(40))
            .with_mode(Mode::_0),
    )
    .expect("spi")
    .with_sck(p.GPIO10)
    .with_sio0(p.GPIO11)
    .with_sio1(p.GPIO12)
    .with_sio2(p.GPIO13)
    .with_sio3(p.GPIO14)
    .with_dma(p.DMA_CH0)
    // Commands go through a buffer of the driver, which is empty unless it gets one
    .with_buffers(
        dma_rx_buffer!(4).expect("buffer"),
        dma_tx_buffer!(64).expect("buffer"),
    );
    let pieces = [
        dma_tx_buffer!(PIECE).expect("piece"),
        dma_tx_buffer!(PIECE).expect("piece"),
    ];
    let panel = Panel::new(bus, pieces, select, &mut reset);

    let mut line = Line::new(
        UsbSerialJtag::new(p.USB_DEVICE, p.GPIO20, p.GPIO19, UsbConfig::default()).expect("usb"),
    );
    let butler: *mut Butler = Box::into_raw(Box::new(Butler::new(WIDTH, HEIGHT)));
    BUTLER.store(butler, Release);
    let mut brush = Brush::new(WIDTH);

    let mut control = CpuControl::new(p.CPU_CTRL);
    // SAFETY: the stack is given away once
    let _second = control
        .start_app_core(unsafe { &mut *addr_of_mut!(SECOND) }, move || second(panel))
        .expect("second core");

    // If a frame ever takes this long, something hangs: begin anew
    let mut dog = TimerGroup::new(p.TIMG0).wdt;
    dog.set_timeout(MwdtStage::Stage0, Duration::from_secs(5));
    dog.enable();

    let (mut number, mut last, mut light) = (0u32, Instant::now(), 0.0f32);
    let mut spent: Vec<u32> = alloc::vec![0; 32];
    loop {
        dog.feed();
        let took = last.elapsed();
        last = Instant::now();
        spent[number as usize % 32] = took.as_micros() as u32;
        let seconds = (took.as_micros() as f32 / 1e6).min(0.1);
        {
            // SAFETY: all parts of the last frame are done, so the second core does not look at him now
            let butler = unsafe { &mut *butler };
            line.take(butler, |line| {
                let mean = spent.iter().sum::<u32>() / 32;
                line.say(&format!(
                    "strix-desk {} {WIDTH} {HEIGHT} {mean} us {:?} {} free {} failed\n",
                    env!("CARGO_PKG_VERSION"),
                    STEPS.each_ref().map(|step| step.load(Relaxed)),
                    esp_alloc::HEAP.free(),
                    panel::FAILED.load(Relaxed)
                ));
            });
            match senses.feel() {
                Some(Felt::Tap(x, y)) => butler.tap(x, y),
                Some(Felt::Shaken) => {
                    butler.mood(strix_butler::Mood::Dizzy);
                }
                Some(Felt::Turned(turned)) => TURNED.store(turned as u8, Relaxed),
                None => {}
            }
            let began = Instant::now();
            butler.tick(seconds);
            butler.prepare();
            lasted(0, began);
            if let Some(word) = butler.says() {
                line.say(word);
                line.say("\n");
            }
            // Brighter at once, darker slowly
            let aim = butler.shines();
            light += (aim - light).clamp(-seconds / 1.5, seconds / 0.25);
            LIGHT.store((light * 255.0) as u8, Relaxed);
        }
        number += 1;
        // The picture that is painted over now is the one before the last: it has to be out
        let began = Instant::now();
        while SENT.load(Acquire) + 2 < number {
            core::hint::spin_loop();
        }
        lasted(2, began);
        let began = Instant::now();
        DONE.store(0, Release);
        TAKEN.store(number << 8, Release);
        NUMBER.store(number, Release);
        paint(number, &mut brush);
        while DONE.load(Acquire) < PARTS {
            core::hint::spin_loop();
        }
        lasted(1, began);
    }
}
