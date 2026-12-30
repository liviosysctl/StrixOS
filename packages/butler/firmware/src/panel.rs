//! The AMOLED panel of the Waveshare ESP32-S3-Touch-AMOLED-1.64: 280 x 456 pixels, upright, on four data lines. It lies
//! on its side on the desk, so a picture of 456 x 280 is turned on its way out.

use core::sync::atomic::{AtomicU32, Ordering::Relaxed};
use esp_hal::{
    Blocking,
    delay::Delay,
    dma::DmaTxBuf,
    gpio::Output,
    spi::master::{Address, Command, DataMode, SpiDma, SpiDmaTransfer},
};

/// The picture as it is seen
pub const WIDTH: usize = 456;
pub const HEIGHT: usize = 280;
/// So many columns of the picture, which are rows of the panel, go out in one piece
const STRIP: usize = 24;
pub const PIECE: usize = STRIP * HEIGHT * 2;
/// The panel begins at this column of its driver
const OFFSET: u16 = 0x14;

/// So many commands and pieces did not go out since the start
pub static FAILED: AtomicU32 = AtomicU32::new(0);

type Bus = SpiDma<'static, Blocking>;
/// The bus is here, or out with a piece
enum State {
    Ready(Bus, DmaTxBuf),
    Out(SpiDmaTransfer<'static, Blocking, DmaTxBuf>),
    Lost,
}

pub struct Panel {
    state: State,
    /// The piece that is filled while the other one is on its way
    spare: Option<DmaTxBuf>,
    /// Boards of the first revision have the panel on one pin, later ones on the other; the pin that is not the panel's
    /// belongs to a sensor output that is switched off. So both say the same
    select: [Output<'static>; 2],
}

impl Panel {
    pub fn new(
        bus: Bus,
        pieces: [DmaTxBuf; 2],
        select: [Output<'static>; 2],
        reset: &mut Output<'static>,
    ) -> Self {
        let [one, two] = pieces;
        let mut panel = Self {
            state: State::Ready(bus, one),
            spare: Some(two),
            select,
        };
        let wait = Delay::new();
        reset.set_low();
        wait.delay_millis(10);
        reset.set_high();
        wait.delay_millis(150);
        panel.tell(0x11, &[]); // Out of sleep
        wait.delay_millis(80);
        panel.tell(0x3a, &[0x55]); // 16 bits a pixel
        panel.tell(0xc4, &[0x80]); // Pixels over four lines
        panel.tell(0x35, &[0x00]);
        panel.tell(0x53, &[0x20]); // The brightness can be set
        panel.tell(0x63, &[0xff]);
        panel.light(0);
        panel.tell(0x29, &[]); // On
        wait.delay_millis(10);
        panel
    }
    fn selected(&mut self, on: bool) {
        for pin in &mut self.select {
            if on { pin.set_low() } else { pin.set_high() }
        }
    }
    /// Waits until the last piece is out
    fn idle(&mut self) {
        if let State::Out(_) = self.state {
            if let State::Out(transfer) = core::mem::replace(&mut self.state, State::Lost) {
                let (bus, piece) = transfer.wait();
                self.selected(false);
                self.state = State::Ready(bus, piece);
            }
        }
    }
    /// Writes a register
    fn tell(&mut self, register: u8, values: &[u8]) {
        self.idle();
        self.selected(true);
        if let State::Ready(bus, _) = &mut self.state {
            let (command, address) = (
                Command::_8Bit(0x02, DataMode::Single),
                Address::_24Bit((register as u32) << 8, DataMode::Single),
            );
            if bus
                .half_duplex_write(DataMode::Single, command, address, 0, values)
                .is_err()
            {
                FAILED.fetch_add(1, Relaxed);
            }
        }
        self.selected(false);
    }
    /// How bright it shines, 0 is off
    pub fn light(&mut self, light: u8) {
        self.tell(0x51, &[light]);
    }
    /// Turned by half, for a device that stands on its other side
    pub fn turned(&mut self, turned: bool) {
        self.tell(0x36, &[if turned { 0xc0 } else { 0x00 }]);
    }
    /// Sends a picture, row by row as it is seen
    pub fn show(&mut self, picture: &[u16]) {
        for strip in 0..WIDTH / STRIP {
            let Some(mut piece) = self.spare.take() else {
                return;
            };
            let first = strip * STRIP;
            // The lowest row of the picture is the first column of the panel
            let bytes = piece.as_mut_slice();
            for (y, row) in picture.chunks_exact(WIDTH).enumerate() {
                let column = HEIGHT - 1 - y;
                for (i, pixel) in row[first..first + STRIP].iter().enumerate() {
                    let at = (i * HEIGHT + column) * 2;
                    bytes[at..at + 2].copy_from_slice(&pixel.to_be_bytes());
                }
            }
            self.window(first as u16);
            self.selected(true);
            self.state = match core::mem::replace(&mut self.state, State::Lost) {
                State::Ready(bus, last) => {
                    self.spare = Some(last);
                    let (command, address) = (
                        Command::_8Bit(0x32, DataMode::Single),
                        Address::_24Bit(0x2c00, DataMode::Single),
                    );
                    match bus.half_duplex_write_buffer(
                        DataMode::Quad,
                        command,
                        address,
                        0,
                        PIECE,
                        piece,
                    ) {
                        Ok(transfer) => State::Out(transfer),
                        Err((_, bus, piece)) => {
                            FAILED.fetch_add(1, Relaxed);
                            State::Ready(bus, piece)
                        }
                    }
                }
                other => other,
            };
        }
        self.idle();
    }
    fn window(&mut self, first: u16) {
        let ends = |from: u16, to: u16| {
            let ([a, b], [c, d]) = (from.to_be_bytes(), to.to_be_bytes());
            [a, b, c, d]
        };
        self.tell(0x2a, &ends(OFFSET, OFFSET + HEIGHT as u16 - 1));
        self.tell(0x2b, &ends(first, first + STRIP as u16 - 1));
    }
}
