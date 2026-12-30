//! The butler on the desk: what he is told, what he does with it, and the picture of it.

use crate::dust::{APPEARS, SITS, Seat, flight, seats};
use crate::form::{Form, GLASS};
use crate::frame::{
    Aside, Brush, COLUMNS, Cell, Colours, ECHO, Glow, Light, Marks, NOCTURNE, PITCH, ROWS, Screen,
    Stirred, cell, measure, measure_from,
};
use crate::life::{self, Bag, GESTURES, SCENES};
use crate::moods::{Mood, Told, lens, pose};
use crate::num::{P, TAU, chance, cos, exp, fract, mix, part, sin, soft, spring, unit};
use crate::parts::{Lens, butler, on_screen};
use crate::pose::{Pose, REST};
use crate::props::{Band, Card, SHOWS, Show, TUCKS, Thing, hidden_by_cup, scatter, tea, tray};
use crate::raster::{Row, Slice, View};
use crate::scene;
use crate::sheet::{Paint, Sheet, UPRIGHT};
use crate::table;
use crate::voice::Voice;
use alloc::vec::Vec;

/// From one mood into the next
const MIXES: f32 = 0.36;
/// A second thing that happens once waits this long for the first, then it is dropped
const WAITS: f32 = 5.0;
/// Without a line for so long the PC is gone, and he sleeps
const ALONE: f32 = 10.0;
/// Asleep for so long the display goes dark, and it takes this long
const DARK_AFTER: f32 = 600.0;
const DARKENS: f32 = 4.0;
/// The whole picture wanders this far, in pixels, so that nothing burns in
const WANDERS: f32 = 4.0;

/// On a wide display what he brings, writes with or hangs up stands beside him: so far away
const BESIDE: P = (172.0, -88.0);
/// His own clock begins anew after this time, so that it stays exact however long the power is on. The slow wandering of
/// the picture comes round just then
const TURNS: f32 = 2.0 * 3910.0;
const DAY: u32 = (86400.0 / TURNS) as u32;
/// In no scene before he has rested for so long
const RESTS: f32 = 20.0;
/// Between two things of his own he is only there for so long
const APART: f32 = 60.0;
/// The right end of his brim
const BRIM: P = (187.0, 75.0);

/// He comes out of the dust, or goes into it
#[derive(Clone, Copy, PartialEq)]
enum Being {
    Here,
    Coming(f32),
    Going(f32),
    Away,
}

/// What can be held still
#[derive(Clone, Copy)]
pub enum Moment {
    Mood(Mood),
    Appear,
}

/// A card of the band
#[derive(Clone, Copy, Default)]
struct Held {
    /// Whether it is true, and what he shows for it
    there: bool,
    of: Option<(Thing, u32)>,
    /// How far it is in, and since when it goes away as dust
    shown: f32,
    gone: Option<f32>,
}

/// The beat of what plays, taken from its loudness alone
#[derive(Default)]
struct Beat {
    mean: f32,
    above: bool,
    hit: f32,
    left: bool,
    ago: f32,
}
impl Beat {
    fn hear(&mut self, loud: f32, seconds: f32) {
        self.ago += seconds;
        self.hit *= exp(-5.0 * seconds);
        let above = loud > 1.25 * self.mean + 0.05;
        if above && !self.above && self.ago > 0.28 {
            (self.hit, self.left, self.ago) = (1.0, !self.left, 0.0);
        }
        self.above = if self.above {
            loud > 1.05 * self.mean + 0.02
        } else {
            above
        };
        self.mean = mix(self.mean, loud, (seconds / 1.2).min(1.0));
    }
}

/// The accent of a light desktop is dark, and here it stands on black: then it is as bright as it has to be
fn shining(colour: [f32; 3]) -> [f32; 3] {
    let most = colour.iter().fold(0.0f32, |a, b| a.max(*b));
    if most < 0.05 {
        NOCTURNE.accent
    } else {
        colour.map(|c| c * (0.7 / most).max(1.0))
    }
}

pub struct Butler {
    width: usize,
    height: usize,
    form: Form,
    seats: Vec<Seat>,
    pub colours: Colours,
    pub told: Told,
    /// What lasts, what he does right now, and for how long already
    lasting: Mood,
    doing: Mood,
    since: f32,
    /// Something that happens once and waits for its turn, and for how long already
    after: Option<(Mood, f32)>,
    /// What he did before, its own clock, and how he held himself then
    was: (Mood, f32),
    before: Option<Pose>,
    pose: Pose,
    now: f32,
    /// When the last line came
    heard: f32,
    being: Being,
    /// How far the display has gone dark because nobody is there
    faded: f32,
    show: Option<Show>,
    /// What he shows next, and whether a finger asked for it
    next: Option<(Thing, u32)>,
    asked: bool,
    /// How far the pen or the watch has made room for it
    yields: f32,
    band: [Held; 3],
    /// When a tap took the cream card, and whether the PC knows it
    seen_at: f32,
    says: Option<&'static str>,
    /// How far the points have fallen to the ground
    fallen: f32,
    loudness: f32,
    loud_at: f32,
    voice: Voice,
    beat: Beat,
    /// When he does something small by himself, when something that takes longer, and when the last of it was over
    idles: f32,
    strays: f32,
    idled: f32,
    small: Bag,
    large: Bag,
    /// The last thing of his own, how long ago it began, and what of him is somewhere else because of it
    scene: (Mood, f32),
    loose: Vec<life::Loose>,
    /// What the PC says about the hour and about "Do not disturb"
    hour: Option<u32>,
    hushed: bool,
    /// When he has his tea today, and in which turn of his clock he sneezed
    tea_at: Option<f32>,
    turn: u32,
    sneezed: Option<u32>,
    /// He looks at a finger: where, and since when
    looks: Option<(f32, f32, f32)>,
    // The picture
    framed: Option<View>,
    /// How far the picture wanders so that nothing burns in, in pixels
    wanders: f32,
    /// Without a line for a while he falls asleep, and then it gets dark
    tires: bool,
    /// He does things of his own at rest
    pub lives: bool,
    sheet: Sheet,
    shut: Sheet,
    aside: Sheet,
    aside_view: View,
    beside: Vec<Cell>,
    /// The cup has a middle of its own, wherever it is
    cup: Sheet,
    cup_view: View,
    right: Vec<Cell>,
    closed: Vec<Cell>,
    line: Row,
    slice: Slice,
    marks: Marks,
    brush: Brush,
    light: Light,
}

impl Butler {
    /// The power comes on: he appears
    pub fn new(width: usize, height: usize) -> Self {
        let form = Form::default();
        let (mut line, mut slice) = (Row::new(width.max(COLUMNS * 4)), Slice::default());
        let mut sheet = Sheet::default();
        let (mut right, mut left) = (Vec::new(), Vec::new());
        butler(&mut sheet, &form, &REST, [0.0, 0.0], None, &[0.0; 3]);
        measure(&mut line, &mut slice, &sheet, &mut right, 0);
        measure(&mut line, &mut slice, &sheet, &mut left, 1);
        let view = View {
            scale: 1.0,
            left: 0.0,
            top: 0.0,
        };
        Self {
            width,
            height,
            form,
            seats: seats(&right, &left),
            colours: NOCTURNE,
            told: Told {
                progress: -1.0,
                left: 1.0,
                sound: 0.0,
                hit: 0.0,
                side: 1.0,
            },
            lasting: Mood::Rest,
            doing: Mood::Rest,
            since: 0.0,
            after: None,
            was: (Mood::Rest, 0.0),
            before: None,
            pose: REST,
            now: 0.0,
            heard: 0.0,
            being: Being::Coming(0.0),
            faded: 0.0,
            show: None,
            next: None,
            asked: false,
            yields: 0.0,
            band: [Held::default(); 3],
            seen_at: -9.0,
            says: None,
            fallen: 0.0,
            loudness: 0.0,
            loud_at: 0.0,
            voice: Voice::default(),
            beat: Beat::default(),
            idles: 240.0,
            strays: 300.0,
            idled: 0.0,
            small: Bag::new(),
            large: Bag::new(),
            scene: (Mood::Rest, 0.0),
            loose: Vec::new(),
            hour: None,
            hushed: false,
            tea_at: None,
            turn: 0,
            sneezed: None,
            looks: None,
            framed: None,
            wanders: WANDERS,
            tires: true,
            lives: true,
            sheet,
            shut: Sheet::default(),
            aside: Sheet::default(),
            aside_view: view,
            beside: Vec::new(),
            cup: Sheet::default(),
            cup_view: view,
            right,
            closed: Vec::new(),
            line,
            marks: Marks::default(),
            brush: Brush::new(width),
            slice,
            light: Light {
                view,
                width,
                glow: Glow::default(),
                glass: (0.0, 0.0),
                lens: None,
                dark: 0.0,
                colours: NOCTURNE,
                melt: None,
            },
        }
    }
    /// In a window nothing burns in, and whoever shows him is always there: he stands where he stands, and sleeps only
    /// when he is told
    pub fn stays(&mut self) {
        (self.wanders, self.tires) = (0.0, false);
    }
    /// How much goes on in the picture: 0 nothing, 1 he breathes, 2 he does something. So whoever draws him can draw less
    pub fn pace(&self) -> u8 {
        let settled = self.before.is_none()
            && self.show.is_none()
            && self.next.is_none()
            && self.after.is_none()
            && self.looks.is_none();
        let cards = self
            .band
            .iter()
            .all(|held| held.gone.is_none() && held.shown == if held.there { 1.0 } else { 0.0 });
        match self.doing {
            _ if self.being == Being::Away => 0,
            _ if !settled || !cards || !self.stands() || self.since < 2.0 => 2,
            Mood::Quiet => 0,
            Mood::Rest | Mood::Asleep => 1,
            _ => 2,
        }
    }
    /// The picture has another size now
    pub fn sized(&mut self, width: usize, height: usize) {
        if (width, height) != (self.width, self.height) {
            (self.width, self.height) = (width, height);
            (self.line, self.brush) = (Row::new(width.max(COLUMNS * 4)), Brush::new(width));
        }
    }
    /// Another place for the head than the one of the desk, for comparing it with other pictures
    pub fn framed(&mut self, scale: f32, left: f32, top: f32) {
        self.framed = Some(View { scale, left, top });
    }
    /// One moment out of rest, held still, for comparing it with other pictures
    pub fn hold(&mut self, moment: Moment, t: f32) {
        self.arrive();
        (self.being, self.now, self.since, self.before) = (Being::Here, t, t, Some(REST));
        match moment {
            Moment::Mood(mood) => (self.lasting, self.doing) = (mood, mood),
            Moment::Appear => self.being = Being::Coming(t),
        }
    }
    pub fn hear(&mut self, t: f32, loudness: f32) {
        self.voice.hear(t, loudness);
    }

    // ------------------------------------------------------------ what he is told

    /// While a game runs or he sleeps nothing moves
    fn still(&self) -> bool {
        matches!(self.lasting, Mood::Quiet | Mood::Asleep)
    }
    /// A mood: one that lasts stays until the next, one that happens once goes back to what was
    pub fn mood(&mut self, mood: Mood) {
        if mood.lasts() > 0.0 {
            return self.once(mood);
        }
        self.lasting = mood;
        if self.still() {
            (self.after, self.next) = (None, None);
            if let Some(show) = &mut self.show {
                show.away = Some(show.away.unwrap_or(0.0).max(0.45));
            }
            if self.doing != mood && self.stands() {
                self.enter(mood);
            }
            return;
        }
        match self.being {
            Being::Away | Being::Going(_) => self.arrive(),
            Being::Here if self.doing == Mood::Asleep && self.stands() => {
                return self.enter(Mood::Wake);
            }
            _ => {}
        }
        self.lasting = mood;
        let leaves = if self.doing.scene() {
            mood != Mood::Rest
        } else {
            self.doing != mood && self.doing.lasts() == 0.0
        };
        if leaves && self.stands() {
            self.enter(mood);
        }
    }
    /// He is there, and not on the way
    fn stands(&self) -> bool {
        self.being == Being::Here
    }
    /// One at a time; the next waits a little, and then it is too late for it
    fn once(&mut self, mood: Mood) {
        if self.still() || matches!(self.being, Being::Away | Being::Going(_)) {
            return;
        }
        if self.busy() {
            self.after = Some((mood, 0.0))
        } else {
            self.enter(mood)
        }
    }
    fn busy(&self) -> bool {
        self.doing.lasts() > 0.0 && !self.doing.scene() || !self.stands()
    }
    /// How loud what he says is, or what plays; 30 times a second
    pub fn loud(&mut self, loudness: f32) {
        (self.loudness, self.loud_at) = (unit(loudness), self.now);
    }
    /// He has something: he shows it, then keeps it in the band of his hat
    pub fn bring(&mut self, thing: Thing, count: u32) {
        let held = &mut self.band[thing.card() as usize];
        (held.there, held.of) = (true, Some((thing, count)));
        if self.still() || matches!(self.being, Being::Away | Being::Going(_)) {
            return;
        }
        let stands = self.stands();
        match &mut self.show {
            Some(show) if show.thing == thing && show.away.is_none() => show.count = count,
            None if stands => self.show(thing, count, true),
            // Never two things at once: the most important one waits, the others are just there
            _ => {
                if self
                    .next
                    .is_none_or(|(waits, _)| thing.rank() <= waits.rank())
                {
                    (self.next, self.asked) = (Some((thing, count)), false);
                }
            }
        }
    }
    fn show(&mut self, thing: Thing, count: u32, stays: bool) {
        if self.doing.scene() {
            self.enter(self.lasting);
        }
        self.show = Some(Show {
            thing,
            count,
            since: 0.0,
            away: None,
            stays,
        });
    }
    /// Which cards are true now. One that is not true any more goes at once
    pub fn band(&mut self, there: [bool; 3]) {
        for card in Card::ALL {
            let i = card as usize;
            // The PC may not know yet that a tap has just taken it
            let there = there[i] && !(card == Card::Cream && self.now - self.seen_at < 3.0);
            self.band[i].there = there;
            if !there {
                self.band[i].of = None;
                self.next = self.next.filter(|(thing, _)| thing.card() != card);
                if let Some(show) = self
                    .show
                    .as_mut()
                    .filter(|s| s.thing.card() == card && s.stays)
                {
                    (show.stays, show.away) = (false, show.away.or(Some(0.0)));
                }
            }
        }
    }
    fn held(&self) -> [bool; 3] {
        self.band.map(|held| held.there)
    }
    /// What was new was seen: the cream card goes. The others stay until they are not true any more
    pub fn seen(&mut self) {
        let [red, gold, _] = self.held();
        self.band([red, gold, false]);
    }
    pub fn arrive(&mut self) {
        self.being = Being::Coming(0.0);
        (self.lasting, self.doing, self.since, self.before) = (Mood::Rest, Mood::Rest, 0.0, None);
        (self.fallen, self.faded) = (0.0, 0.0);
    }
    /// He is there already, without coming out of the dust
    pub fn there(&mut self) {
        self.arrive();
        self.being = Being::Here;
    }
    pub fn leave(&mut self) {
        if self.being == Being::Here {
            self.being = Being::Going(APPEARS);
            (self.show, self.next, self.after) = (None, None, None);
        }
    }
    /// A finger on the screen, in pixels. He looks at it and shows what he has once more, the most important first. It
    /// is never a yes: only what is new counts as seen by it
    pub fn tap(&mut self, x: f32, y: f32) {
        if !self.stands() || self.still() {
            return;
        }
        let view = self.view();
        self.looks = Some((
            ((x - view.left) / view.scale - 100.0) / 100.0,
            ((y - view.top) / view.scale - 125.0) / 100.0,
            0.0,
        ));
        let there = |after: usize| {
            Card::ALL
                .into_iter()
                .skip(after)
                .find(|card| self.band[*card as usize].there)
        };
        match self.show {
            // On what he shows: he puts it away and shows what comes after it
            Some(show) if show.away.is_none() => {
                let next = there(show.thing.rank() + 1);
                (self.next, self.asked) = (next.map(|card| self.of(card)), true);
                if show.thing.card() == Card::Cream {
                    self.touched();
                } else if let Some(show) = &mut self.show {
                    show.away = Some(0.0);
                }
            }
            Some(_) => {}
            None => match there(0) {
                Some(card) => {
                    let (thing, count) = self.of(card);
                    self.show(thing, count, card != Card::Cream);
                    if card == Card::Cream {
                        self.touched();
                    }
                }
                // The bow is for whoever touched him, so he looks there a little later
                None if self.doing.scene() => {
                    self.looks = self.looks.map(|(x, y, _)| (x, y, -0.15));
                    self.enter(Mood::Attend);
                }
                None if self.doing.lasts() == 0.0 => self.enter(Mood::Poke),
                None => {}
            },
        }
    }
    fn of(&self, card: Card) -> (Thing, u32) {
        self.band[card as usize].of.unwrap_or((card.thing(), 1))
    }
    fn touched(&mut self) {
        self.seen();
        self.seen_at = self.now;
        self.says = Some("seen");
    }
    /// A word for the PC, once
    pub fn says(&mut self) -> Option<&'static str> {
        self.says.take()
    }

    /// One line as it comes over the wire. The answer is what was wrong with it
    pub fn tell(&mut self, line: &str) -> Result<(), &'static str> {
        let mut words = line.split_ascii_whitespace();
        let word = words.next().ok_or("empty")?;
        let mut number = |or: f32| {
            words
                .next()
                .and_then(|w| w.parse::<f32>().ok())
                .filter(|n| n.is_finite())
                .unwrap_or(or)
        };
        match word {
            // Somebody is there, and nothing else
            "here" => {}
            "progress" => self.told.progress = number(-1.0),
            "left" => self.told.left = number(1.0),
            "loud" => {
                let loud = number(0.0);
                self.loud(loud);
            }
            "tap" => {
                let (x, y) = (number(0.0), number(0.0));
                self.tap(x, y);
            }
            "seen" => self.seen(),
            "arrive" => self.arrive(),
            "leave" => self.leave(),
            "hour" => {
                let hour = number(-1.0);
                if !(0.0..24.0).contains(&hour) {
                    return Err("no hour");
                }
                self.strikes(hour as u32);
            }
            "accent" => {
                let hex = words.next().filter(|hex| hex.len() == 6);
                let rgb = hex
                    .and_then(|hex| u32::from_str_radix(hex, 16).ok())
                    .ok_or("no colour")?;
                self.colours.accent =
                    shining([16, 8, 0].map(|at| (rgb >> at & 0xff) as f32 / 255.0));
            }
            "still" => {
                self.hushed = match words.next() {
                    Some("yes") => true,
                    Some("no") => false,
                    _ => return Err("yes or no"),
                }
            }
            "bring" => {
                let thing = words.next().and_then(Thing::named).ok_or("unknown thing")?;
                let count = words.next().and_then(|w| w.parse().ok()).unwrap_or(1);
                self.bring(thing, count);
            }
            "band" => {
                let mut there = [false; 3];
                for word in words {
                    there[Card::named(word).ok_or("unknown card")? as usize] = true;
                }
                self.band(there);
            }
            "mood" => {
                let mood = words.next().and_then(Mood::named).ok_or("unknown mood")?;
                self.mood(mood);
            }
            _ => return Err("unknown word"),
        }
        self.heard = self.now;
        Ok(())
    }

    // ------------------------------------------------------------ time

    fn enter(&mut self, next: Mood) {
        if self.doing.scene() {
            // The pen and the watch wait until his own things are cleared away
            self.yields = self.yields.max(self.pose.room);
        }
        if self.doing.idle() {
            self.idled = self.now;
        }
        self.was = (self.doing, self.since);
        self.before = Some(self.pose);
        self.doing = next;
        self.since = 0.0;
        // Each has a clock of its own: many scenes do not keep the small things away
        if GESTURES.contains(&next) {
            self.idles = self.now + 240.0 + 360.0 * self.luck(1);
        }
        if next.scene() || next == Mood::Tidy {
            self.scene = (next, 0.0);
        }
        if next.scene() {
            self.strays = self.now + 240.0 + 120.0 * self.luck(2);
        }
    }
    /// Never the same after the power came on: it hangs on when the lines came
    fn luck(&self, n: u32) -> f32 {
        chance(
            self.now
                .to_bits()
                .wrapping_mul(31)
                .wrapping_add(n + 97 * self.turn),
        )
    }
    fn strikes(&mut self, hour: u32) {
        if self.hour == Some(15) && hour == 16 {
            // A habit is something one can rely on
            self.tea_at = Some(self.now + 1500.0 * self.luck(3));
        }
        if self.hour.is_some_and(|before| before > hour) {
            self.sneezed = None;
        }
        self.hour = Some(hour);
    }
    /// What he does when nothing goes on. A scene only while the house is well and nobody wants him undisturbed
    fn live(&mut self) {
        let free = !self.hushed && !self.band[Card::Red as usize].there;
        if self.doing.scene() && !free {
            return self.enter(self.lasting);
        }
        if !self.lives
            || self.doing != Mood::Rest
            || self.busy()
            || self.show.is_some()
            || self.next.is_some()
        {
            return;
        }
        if self.since < RESTS || self.now - self.idled < APART {
            return;
        }
        if free && self.tea_at.is_some_and(|at| self.now > at) {
            self.tea_at = None;
            self.large.took(&SCENES, Mood::Tea);
            self.enter(Mood::Tea);
        } else if free && self.now > self.strays {
            let (hour, sneezed) = (
                self.hour,
                self.sneezed.is_some_and(|turn| self.turn - turn < DAY),
            );
            let likes = |scene| {
                if scene == Mood::Sneeze && sneezed {
                    0.0
                } else {
                    life::likes(scene, hour)
                }
            };
            if let Some(scene) = self.large.draw(&SCENES, likes, self.luck(4)) {
                if scene == Mood::Sneeze {
                    self.sneezed = Some(self.turn);
                }
                self.enter(scene);
            }
        } else if self.now > self.idles && (!free || self.strays - self.now > APART) {
            // Not right before a scene: then it comes after it
            if let Some(gesture) = self.small.draw(&GESTURES, |_| 1.0, self.luck(5)) {
                self.enter(gesture);
            }
        }
    }
    /// The clock begins anew, and everything that waits for it goes along
    fn turns(&mut self) {
        if self.now < TURNS
            || self.show.is_some()
            || !matches!(self.doing, Mood::Rest | Mood::Asleep | Mood::Quiet)
        {
            return;
        }
        self.turn += 1;
        for at in [
            &mut self.now,
            &mut self.heard,
            &mut self.seen_at,
            &mut self.loud_at,
            &mut self.idles,
            &mut self.strays,
            &mut self.idled,
        ] {
            *at -= TURNS;
        }
        self.tea_at = self.tea_at.map(|at| at - TURNS);
        self.voice = Voice::default();
    }
    /// So many seconds later
    pub fn tick(&mut self, seconds: f32) {
        self.now += seconds;
        self.since += seconds;
        self.was.1 += seconds;
        self.scene.1 += seconds;
        self.turns();
        match &mut self.being {
            Being::Coming(t) => {
                *t += seconds;
                if *t >= APPEARS {
                    self.being = Being::Here;
                    self.since = 0.0;
                    if self.lasting != Mood::Rest {
                        self.enter(self.lasting);
                    }
                }
            }
            Being::Going(t) => {
                *t -= seconds * 1.35;
                if *t <= 0.0 {
                    self.being = Being::Away;
                }
            }
            _ => {}
        }
        self.wait(seconds);
        self.carry(seconds);
        let target = if self.doing == Mood::Lost {
            self.pose_of(Mood::Lost, self.since).fallen
        } else {
            0.0
        };
        self.fallen = if target > self.fallen {
            target
        } else {
            (self.fallen - seconds / 1.5).max(target)
        };
        if let Some(looks) = &mut self.looks {
            looks.2 += seconds;
            if looks.2 > 1.4 {
                self.looks = None;
            }
        }
        // What nobody has said for a moment is not loud any more
        let loud =
            if matches!(self.doing, Mood::Talking | Mood::Music) && self.now - self.loud_at < 0.3 {
                self.loudness
            } else {
                0.0
            };
        self.voice.hear(self.now, loud);
        self.beat.hear(loud, seconds);
        (self.told.sound, self.told.hit, self.told.side) = (
            soft(self.beat.mean / 0.04),
            self.beat.hit,
            if self.beat.left { -1.0 } else { 1.0 },
        );
    }
    /// What comes by itself: the end of something, the next thing, sleep and the dark
    fn wait(&mut self, seconds: f32) {
        if let Some((_, waits)) = &mut self.after {
            *waits += seconds;
            if *waits > WAITS {
                self.after = None;
            }
        }
        if self.doing.lasts() > 0.0 && self.since >= self.doing.lasts() {
            self.enter(self.lasting);
        }
        if self.after.is_some()
            && !self.busy()
            && let Some((mood, _)) = self.after.take()
        {
            self.enter(mood);
        }
        self.live();
        if self.tires && self.now - self.heard > ALONE && !self.still() && self.stands() {
            self.mood(Mood::Asleep);
        }
        let sleeps = self.tires && self.doing == Mood::Asleep && self.since > DARK_AFTER;
        self.faded = unit(self.faded + if sleeps { seconds / DARKENS } else { -seconds });
        if sleeps && self.faded == 1.0 {
            self.being = Being::Away;
        }
    }
    /// What he shows, what he keeps, and what comes next
    fn carry(&mut self, seconds: f32) {
        let still = self.still();
        for card in Card::ALL {
            // What is being shown is not in the band, and neither is what comes next
            let shows = self.show.is_some_and(|s| {
                s.thing.card() == card && (!s.stays || s.away.unwrap_or(0.0) < Show::TUCKED)
            });
            let hidden =
                !still && (shows || self.next.is_some_and(|(thing, _)| thing.card() == card));
            let held = &mut self.band[card as usize];
            held.gone = held.gone.map(|u| u + seconds).filter(|u| *u < 1.0);
            if still {
                (held.shown, held.gone) = (if held.there { 1.0 } else { 0.0 }, None);
            } else if held.there && !hidden {
                held.shown = unit(held.shown + seconds / 0.3);
            } else {
                if !hidden && held.shown > 0.5 && held.gone.is_none() {
                    held.gone = Some(0.0);
                }
                held.shown = unit(held.shown - seconds / 0.25);
            }
        }
        let clears = self.pose.room > 0.02 && !self.doing.scene();
        let shows = self.show.is_some_and(|s| s.away.unwrap_or(0.0) < 0.45);
        self.yields = unit(self.yields + if clears || shows { seconds } else { -seconds } / 0.45);
        let waits =
            self.pose.pen.max(self.pose.watch) > 0.02 && self.yields < 1.0 || self.pose.room > 0.02;
        if let Some(show) = &mut self.show {
            show.since += if waits { 0.0 } else { seconds };
            let holds = if show.thing == Thing::Cards {
                SHOWS * 1.8
            } else {
                SHOWS
            };
            match &mut show.away {
                None if show.since > holds => show.away = Some(0.0),
                None => {}
                Some(away) => {
                    *away += seconds;
                    if *away >= TUCKS {
                        self.show = None;
                    }
                }
            }
        } else if !still
            && self.stands()
            && let Some((thing, count)) = self.next.take()
        {
            let cream = self.asked && thing.card() == Card::Cream;
            self.show(thing, count, !cream);
            if cream {
                self.touched();
            }
        }
    }
    fn cards(&self) -> Band {
        self.band.map(|held| soft(held.shown))
    }
    /// How much light the panel gives, 0 to 1: he shines when something goes on, and what is only his own stays dimmer
    pub fn shines(&self) -> f32 {
        if self.being == Being::Away {
            0.0
        } else if self.show.is_some()
            || !matches!(self.doing, Mood::Rest | Mood::Asleep | Mood::Quiet)
        {
            if self.show.is_none() && self.doing.idle() {
                0.6
            } else {
                1.0
            }
        } else {
            0.4
        }
    }
    fn pose_of(&self, mood: Mood, u: f32) -> Pose {
        pose(mood, u, self.now, &self.told)
    }
    fn posture(&mut self) {
        let wide = self.wide();
        self.pose = if let Being::Coming(t) | Being::Going(t) = self.being {
            let g = part(t, 2.4, 2.95);
            Pose {
                glint: if g < 1.0 { g } else { 0.0 },
                lid: sin(part(t, 2.95, 3.15) * crate::num::PI),
                ..REST
            }
        } else {
            let mut next = self.pose_of(self.doing, self.since);
            next.pen *= 1.0 - soft(self.yields);
            next.watch *= 1.0 - soft(self.yields);
            if wide {
                // What he works on stands beside him, not below
                let e = unit(next.pen.max(next.watch).max(next.room));
                next.look_x += 3.0
                    * e
                    * if next.pen > 0.0 {
                        1.0
                    } else {
                        unit(next.look_y / 5.0)
                    };
                next.look_y *= 1.0 - 0.6 * e;
            } else if matches!(self.doing, Mood::Rose | Mood::Chess) {
                // The table stands below him then
                next.look_x *= 0.4;
                next.look_y += 5.0 * next.room;
            }
            if let Some(show) = &self.show {
                next.look_x += if wide { 6.0 } else { 0.0 } * show.nod();
                next.look_y += if wide { 1.5 } else { 5.0 } * show.nod();
                next.down += if wide { 2.0 } else { 5.0 } * show.nod();
                next.lid = next.lid.max(0.3 * show.nod());
                next.hat_up += 6.0 * show.takes();
            }
            if let Some((x, y, u)) = self.looks {
                let e = crate::num::visit(u, 0.0, 0.12, 0.8, 1.3);
                next.look_x = mix(next.look_x, 6.0 * x.clamp(-1.0, 1.0), e);
                next.look_y = mix(next.look_y, 6.0 * y.clamp(-1.0, 1.0), e);
            }
            self.mixed(next)
        };
        self.pose.fallen = self.fallen;
    }
    fn mixed(&mut self, next: Pose) -> Pose {
        let share = soft(self.since / MIXES);
        if share >= 1.0 {
            self.before = None;
        }
        self.before
            .as_ref()
            .map_or(next, |before| Pose::mixed(before, &next, share))
    }
    /// The clock of a mood that is still to be seen while the next one begins
    fn clock(&self, mood: Mood) -> f32 {
        if self.doing != mood && self.was.0 == mood {
            self.was.1
        } else {
            self.since
        }
    }

    // ------------------------------------------------------------ the picture

    /// What he brings stands beside him, not below
    fn wide(&self) -> bool {
        self.width >= self.height
    }
    /// How far what stands beside him is away from him
    fn off(&self) -> P {
        let e = match self.show.as_ref().filter(|show| show.since > 0.0) {
            _ if !self.wide() => 0.0,
            Some(show) => show.low(),
            // The tray of his tea comes out of the brim as well
            None if self.pose.room > 0.0 && self.scene.0 == Mood::Tea => soft(self.pose.room),
            None => 1.0,
        };
        (BESIDE.0 * e, BESIDE.1 * e)
    }
    /// How much he needs room below or beside him, 0 to 1
    fn low(&self) -> f32 {
        unit(unit(self.pose.pen) + unit(self.pose.watch) + soft(self.pose.room) + soft(self.yields))
    }
    fn view(&self) -> View {
        if let Some(view) = self.framed {
            return view;
        }
        let (wide, high) = (self.width as f32, self.height as f32);
        // He stands as large as there is room. With something beside or below him he needs so much of it too: on the desk
        // there is enough, in a square he makes himself smaller
        let (low, full) = (self.low(), wide.min(high) / 233.333);
        let (left, top, scale);
        if self.wide() {
            scale = mix(full, full.min(wide / 380.0), low);
            // The two of them stand in the middle
            (left, top) = (
                mix(wide / 2.0 - 100.0 * scale, wide / 2.0 - 180.0 * scale, low),
                high / 2.0 - 96.0 * scale,
            );
        } else {
            scale = mix(full, full.min(high / 330.0), low);
            let free = high - 200.0 * scale;
            (left, top) = (
                wide / 2.0 - 100.0 * scale,
                mix(free * 0.472, 0.136 * high, low).min(free),
            );
        }
        let wanders = |lasts: f32| self.wanders * sin(self.now * TAU / lasts);
        View {
            scale,
            left: left + wanders(170.0),
            top: top + wanders(230.0),
        }
    }
    /// Makes the next frame ready; then `rows` gives it out
    pub fn prepare(&mut self) {
        self.posture();
        let at = self.pose;
        let view = self.view();
        let cards = self.cards();
        self.marks.begin(view, self.height as f32);
        self.sheet.clear();
        self.shut.clear();
        self.aside.clear();
        self.cup.clear();
        let off = self.off();
        self.aside_view = View {
            scale: view.scale,
            left: view.left + off.0 * view.scale,
            top: view.top + off.1 * view.scale,
        };
        if self.being == Being::Away {
            self.light.dark = 1.0;
            return;
        }
        let glass = (at.seek > 0.01).then(|| {
            let (x, y) = lens(self.clock(Mood::Searching));
            let e = at.seek;
            Lens {
                x: mix(GLASS.0, x, e),
                y: mix(GLASS.1, y, e),
                r: mix(19.0, 31.0, unit(e)),
            }
        });
        scene::behind(&mut self.sheet, &at, self.now);
        {
            let at = if self.wide() {
                Pose { watch: 0.0, ..at }
            } else {
                at
            };
            butler(
                &mut self.sheet,
                &self.form,
                &at,
                [at.lid, 0.0],
                glass,
                &cards,
            );
            if at.lid > 0.01 {
                butler(&mut self.shut, &self.form, &at, [1.0, 1.0], glass, &cards);
            }
        }
        let place = on_screen(&self.sheet, view, GLASS);
        self.around(&at);
        self.points(&at);
        let (melt, flying) = match self.being {
            Being::Coming(t) | Being::Going(t) if t < SITS => (Some(t), true),
            _ => (None, false),
        };
        if let (Some(t), true) = (melt, flying) {
            flight(&self.seats, t, &mut self.marks);
        }
        self.marks.sort();
        let loud = self.voice.loud(self.now, 0.0);
        self.light = Light {
            view,
            width: self.width,
            glow: Glow {
                strong: at.talk * (0.3 + 0.7 * loud),
                reach: 22.0 + 34.0 * loud,
            },
            glass: place,
            lens: glass.map(|l| Lens {
                x: l.x * view.scale + view.left,
                y: l.y * view.scale + view.top,
                r: (l.r - 1.0) * view.scale,
            }),
            dark: 1.0 - (1.0 - unit(at.dark)) * (1.0 - self.faded),
            colours: self.colours,
            melt,
        };
    }
    /// The scenes, what he brings, and the dust of it
    fn around(&mut self, at: &Pose) {
        self.sheet.stand(UPRIGHT);
        self.shut.stand(UPRIGHT);
        let writes = self.clock(Mood::Writing);
        let (wide, off, view) = (self.wide(), self.off(), self.view());
        // Where the display begins and ends, in the units of the head
        let sky = (
            (-view.left / view.scale - 2.0).min(-14.0),
            ((self.width as f32 - view.left) / view.scale + 2.0).max(214.0),
        );
        let brim = wide.then_some((BRIM.0 - off.0, BRIM.1 - off.1 - at.hat_up + at.down));
        self.marks.turn_to(self.aside_view);
        let to = if wide {
            &mut self.aside
        } else {
            &mut self.sheet
        };
        to.stand(UPRIGHT);
        scene::before(
            to,
            &mut self.marks,
            at,
            writes,
            self.now,
            self.told.left,
            brim,
        );
        let lidded = at.lid > 0.01 && !wide;
        if lidded {
            let mut none = Marks::default();
            scene::before(
                &mut self.shut,
                &mut none,
                at,
                writes,
                self.now,
                self.told.left,
                None,
            );
        }
        if let Some(show) = self.show {
            show.draw(to, &self.form, self.now, off);
            if lidded {
                show.draw(&mut self.shut, &self.form, self.now, off);
            }
            let marks = &mut self.marks;
            show.dust(off, |x, y, r, light| {
                marks.dot(x, y, r, Paint::Accent, light)
            });
        }
        self.own(at, off);
        self.marks.turn_to(view);
        if at.snow > 0.0 {
            let (c, s) = (cos(at.hat_turn + at.turn), sin(at.hat_turn + at.turn));
            let worn = |p: (f32, f32)| {
                (
                    100.0 + (p.0 - 100.0) * c - (p.1 - 130.0) * s,
                    130.0 - at.hat_up + at.down + (p.0 - 100.0) * s + (p.1 - 130.0) * c,
                )
            };
            let u = self.clock(Mood::Snow);
            scene::snow(
                &mut self.sheet,
                &mut self.marks,
                &self.form,
                at.snow,
                u,
                sky,
                &worn,
            );
            if at.lid > 0.01 {
                let mut none = Marks::default();
                scene::snow(
                    &mut self.shut,
                    &mut none,
                    &self.form,
                    at.snow,
                    u,
                    sky,
                    &worn,
                );
            }
        }
        if at.rain > 0.0 {
            let u = self.clock(Mood::Rain);
            scene::rain(&mut self.marks, &self.form, at.rain, u, sky);
        }
        for card in Card::ALL {
            if let Some(u) = self.band[card as usize].gone {
                let marks = &mut self.marks;
                scatter(u, card, |x, y, r, light| {
                    marks.dot(x, y, r, Paint::Accent, light)
                });
            }
        }
        if at.fallen > 0.95 {
            scene::beacon(&mut self.marks, unit((at.fallen - 0.95) / 0.05), self.now);
        }
    }
    /// What he has of his own beside him, and what of him is somewhere else
    fn own(&mut self, at: &Pose, off: P) {
        let ((scene, u), view) = (self.scene, self.view());
        self.loose.clear();
        if at.own <= 0.01 {
            return;
        }
        let sky = (
            (-view.left / view.scale).min(-14.0) + 6.0,
            ((self.width as f32 - view.left) / view.scale).max(214.0) - 6.0,
        );
        self.loose = life::strays(
            scene,
            u,
            unit(at.own),
            self.now,
            sky,
            -view.top / view.scale,
        );
        if at.room > 0.0 {
            // Below him it has to stay clear of his moustache
            let down = match scene {
                _ if self.wide() => 0.0,
                Mood::Rose => 54.0,
                Mood::Chess => 14.0,
                _ => 0.0,
            };
            self.aside_view.top += down * soft(at.room) * view.scale;
            let to = &mut self.aside;
            match scene {
                Mood::Read => life::book(to, at.room, u),
                Mood::Chess => table::chess(to, at.room, u),
                Mood::Rose => {
                    table::rose(to, at.room, u);
                    let marks = &mut self.marks;
                    marks.turn_to(self.aside_view);
                    table::scent(u, at.room, |x, y, r, light| {
                        marks.dot(x, y, r, Paint::Accent, light)
                    });
                }
                _ => {}
            }
        }
        if at.room > 0.0 && scene == Mood::Tea {
            let e = soft(at.room);
            tray(&mut self.aside, &self.form, e, 0.0);
            let (up, full, steam) = life::cup(u);
            // It has a middle of its own, and stands on (100, 150) there
            let p = life::cup_at(up * e, off);
            let size = spring(part(at.room, 0.5, 1.0), 1.0, 3.0);
            self.cup_view = View {
                scale: view.scale,
                left: view.left + (p.0 - 100.0) * view.scale,
                top: view.top + (p.1 - 150.0) * view.scale,
            };
            if size > 0.02 {
                tea(&mut self.cup, full, steam * e, self.now, size, &|q| {
                    (100.0 + q.0 * size, 150.0 + q.1 * size)
                });
                let hides = |q: P| (p.0 + q.0 * size, p.1 + q.1 * size);
                hidden_by_cup(&mut self.sheet, size, &hides);
                if at.lid > 0.01 {
                    hidden_by_cup(&mut self.shut, size, &hides);
                }
            }
        }
        if let (Mood::Sneeze, Some((p, light))) = (scene, life::grain(u)) {
            self.marks.turn_to(view);
            self.marks
                .dot(p.0, p.1, 1.9, Paint::Accent, light * unit(at.own));
        }
    }
    /// The right side: every cell of the net becomes a point
    fn points(&mut self, at: &Pose) {
        if matches!(self.being, Being::Coming(t) | Being::Going(t) if t < SITS) {
            return;
        }
        measure(
            &mut self.line,
            &mut self.slice,
            &self.sheet,
            &mut self.right,
            0,
        );
        let lidded = !self.shut.shapes.is_empty();
        if lidded {
            measure_from(
                &mut self.line,
                &mut self.slice,
                &self.shut,
                &mut self.closed,
                &self.sheet,
                &self.right,
            );
        }
        let t = self.now;
        let (view, mut echo) = (self.view(), [0.0; 12]);
        // Where the display ends: a point without room there is left out, never cut
        let edge = (self.width as f32 - view.left) / view.scale;
        let ground = scene::GROUND.min((self.height as f32 - view.top) / view.scale - 7.0);
        if at.pulse > 0.0 {
            for (i, loud) in echo.iter_mut().enumerate() {
                *loud = self.voice.loud(t, i as f32 * ECHO);
            }
        }
        let stirred = Stirred {
            breath: at.breath,
            think: at.think,
            think_at: fract(t * 0.55),
            listen: at.listen,
            talk: at.talk,
            loud: self.voice.loud(t, 0.0),
            pulse: at.pulse,
            echo,
        };
        let rings = scene::rings(t);
        // From the bottom up, in the order in which they come to lie on the ground
        let mut rank = 0;
        for r in (0..ROWS).rev() {
            for c in 0..COLUMNS {
                let i = r * COLUMNS + c;
                let (mut held, p) = (self.right[i], cell(c as i32, r as i32));
                if lidded {
                    let shut = self.closed[i];
                    held.paint = if at.lid > 0.5 && shut.size > 0.0 || held.size == 0.0 {
                        shut.paint
                    } else {
                        held.paint
                    };
                    held.size = mix(held.size, shut.size, at.lid);
                }
                if held.size <= 0.12 {
                    let ring = if at.rings > 0.0 && p.0 + 2.7 < edge {
                        scene::ringed(p, &rings) * at.rings
                    } else {
                        0.0
                    };
                    self.marks.dot(p.0, p.1, 2.7 * ring, Paint::Alert, 1.0);
                    continue;
                }
                let mut q = held.size * stirred.size(p, t);
                if at.level > 0.0 {
                    let (full, rim) = scene::filled(p.1, p.0, t, self.told.progress);
                    q *= mix(1.0, full, at.level);
                    if rim && at.level > 0.5 {
                        (held.paint, q) = (Paint::Accent, q.max(2.0));
                    }
                }
                if let Some(one) = self.loose.iter().find(|one| one.cell == (c, r)) {
                    let one = *one;
                    self.stray(
                        &one,
                        one.size.map_or(q, |size| mix(q, size, unit(at.own))),
                        edge,
                    );
                    continue;
                }
                let (mut x, mut y) = p;
                if at.own > 0.0 && self.scene.0 == Mood::Sneeze {
                    let (to, size) = life::blown(self.scene.1, unit(at.own), p, i as u32);
                    ((x, y), q) = (to, q * size);
                }
                if at.fallen > 0.0 && p.1 < ground {
                    let v = scene::falls(at.fallen, p.1, c as u32, self.doing != Mood::Lost);
                    let lies = scene::heap(rank, ground);
                    (x, y) = (mix(x, lies.0, v), mix(y, lies.1, v));
                    q *= mix(1.0, 0.6, v);
                }
                rank += 1;
                let q = q.min(PITCH * 0.56);
                if q > 0.12 && x + q < edge {
                    self.marks.dot(x, y, q, held.paint, 1.0);
                }
            }
        }
        if at.rings > 0.0 {
            // The rings go on where the net of the head ends
            for (r, c) in (0..ROWS).flat_map(|r| (COLUMNS..COLUMNS + 20).map(move |c| (r, c))) {
                let p = cell(c as i32, r as i32);
                if p.0 + 2.7 >= edge {
                    continue;
                }
                self.marks.dot(
                    p.0,
                    p.1,
                    2.7 * scene::ringed(p, &rings) * at.rings,
                    Paint::Alert,
                    1.0,
                );
            }
        }
        for (sheet, place) in [(&self.aside, self.aside_view), (&self.cup, self.cup_view)] {
            if sheet.shapes.is_empty() {
                continue;
            }
            measure(&mut self.line, &mut self.slice, sheet, &mut self.beside, 0);
            self.marks.turn_to(place);
            let edge = (self.width as f32 - place.left) / view.scale;
            for (i, held) in self
                .beside
                .iter()
                .enumerate()
                .filter(|(_, held)| held.size > 0.12)
            {
                let p = cell((i % COLUMNS) as i32, (i / COLUMNS) as i32);
                if p.0 + held.size < edge {
                    self.marks.dot(p.0, p.1, held.size, held.paint, 1.0);
                }
            }
            self.marks.turn_to(view);
        }
        if at.talk > 0.0 {
            self.voice
                .rays(&self.right, t, at.talk, edge, &mut self.marks);
        }
    }
    /// A point that is not where it belongs
    fn stray(&mut self, one: &life::Loose, size: f32, edge: f32) {
        let ((x, y), marks) = (one.at, &mut self.marks);
        if x + size >= edge {
            return;
        }
        if let Some(from) = one.from {
            marks.line(from, (x, y), 0.7, Paint::Ink, 0.55);
        }
        if one.wings > 0.02 {
            let w = life::WING * one.wings;
            for side in [-1.0, 1.0] {
                marks.line(
                    (x, y),
                    (x + side * w, y - 0.75 * w),
                    size * 0.8,
                    Paint::Ink,
                    1.0,
                );
            }
        }
        if one.spark > 0.05 {
            let w = 5.5 * one.spark;
            marks.line((x - w, y), (x + w, y), 0.45, Paint::Ink, 0.8);
            marks.line((x, y - w), (x, y + w), 0.45, Paint::Ink, 0.8);
        }
        marks.dot(x, y, size, Paint::Ink, 1.0);
    }
    /// The rows from `top` on, as many as fit into `out`
    pub fn rows<S: Screen>(&mut self, top: usize, out: &mut [S]) {
        let mut brush = core::mem::replace(&mut self.brush, Brush::new(0));
        self.paint(&mut brush, top, out);
        self.brush = brush;
    }
    /// The same with a brush of ones own
    pub fn paint<S: Screen>(&self, brush: &mut Brush, top: usize, out: &mut [S]) {
        let asides = [
            Aside {
                sheet: &self.aside,
                view: self.aside_view,
            },
            Aside {
                sheet: &self.cup,
                view: self.cup_view,
            },
        ];
        brush.paint(&self.sheet, &asides, &self.marks, &self.light, top, out);
    }
    /// How many shapes, edges and marks the last frame had
    pub fn weight(&self) -> (usize, usize, usize) {
        (
            self.sheet.shapes.len(),
            self.sheet.edges.len(),
            self.marks.all.len(),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn there() -> Butler {
        let mut butler = Butler::new(280, 456);
        butler.arrive();
        pass(&mut butler, 3.5);
        butler
    }
    /// Time in which the PC speaks
    fn pass(butler: &mut Butler, seconds: f32) {
        for _ in 0..(seconds * 30.0) as usize {
            butler.tell("here").unwrap();
            alone(butler, 1.0 / 30.0);
        }
    }
    /// Time in which it does not
    fn alone(butler: &mut Butler, seconds: f32) {
        for _ in 0..(seconds * 30.0 + 0.5) as usize {
            butler.tick(1.0 / 30.0);
            butler.prepare();
        }
    }
    fn tell(butler: &mut Butler, lines: &[&str]) {
        for line in lines {
            butler.tell(line).unwrap();
        }
    }
    fn band(butler: &Butler) -> [bool; 3] {
        butler.band.map(|held| held.shown == 1.0)
    }
    fn shows(butler: &Butler) -> Option<Thing> {
        butler.show.map(|show| show.thing)
    }

    #[test]
    fn one_card_for_a_colour_in_its_own_place() {
        let mut b = there();
        for thing in ["letter", "watch", "parcel", "bell", "bell"] {
            tell(&mut b, &[&alloc::format!("bring {thing}")]);
            pass(&mut b, 6.0);
        }
        assert_eq!(band(&b), [true, false, true]);
        tell(&mut b, &["band gold"]);
        pass(&mut b, 1.5);
        assert_eq!(band(&b), [false, true, false]);
    }
    #[test]
    fn of_several_things_the_most_important_comes_next() {
        let mut b = there();
        tell(
            &mut b,
            &["bring letter", "bring parcel", "bring bell", "bring cards"],
        );
        assert_eq!(shows(&b), Some(Thing::Letter));
        pass(&mut b, 5.5);
        assert_eq!(shows(&b), Some(Thing::Bell));
        pass(&mut b, 5.5);
        assert_eq!((shows(&b), band(&b)), (None, [true; 3]));
    }
    #[test]
    fn a_tap_takes_only_what_is_new() {
        let mut b = there();
        tell(&mut b, &["band red gold cream"]);
        pass(&mut b, 1.0);
        for thing in [Thing::Bell, Thing::Cards, Thing::Letter] {
            tell(&mut b, &["tap 140 200"]);
            pass(&mut b, 1.3);
            assert_eq!(shows(&b), Some(thing));
        }
        assert_eq!(b.says(), Some("seen"));
        assert_eq!(b.says(), None);
        pass(&mut b, 6.0);
        assert_eq!((shows(&b), band(&b)), (None, [true, true, false]));
    }
    #[test]
    fn a_tap_with_nothing_there_is_a_poke() {
        let mut b = there();
        tell(&mut b, &["tap 140 200"]);
        assert_eq!((b.doing, b.says()), (Mood::Poke, None));
    }
    #[test]
    fn during_a_game_nothing_moves() {
        let mut b = there();
        tell(&mut b, &["bring letter"]);
        pass(&mut b, 1.0);
        tell(&mut b, &["mood quiet"]);
        pass(&mut b, 2.0);
        tell(&mut b, &["bring bell", "mood done", "tap 140 200"]);
        b.tick(0.03);
        assert_eq!(
            (shows(&b), band(&b), b.doing),
            (None, [true, false, true], Mood::Quiet)
        );
        let still = b.pose_of(Mood::Quiet, 5.0);
        assert_eq!(still, b.pose_of(Mood::Quiet, 9.0));
        // And nothing of it is made up for
        tell(&mut b, &["mood rest"]);
        pass(&mut b, 1.0);
        assert_eq!((shows(&b), b.doing), (None, Mood::Rest));
    }
    #[test]
    fn a_second_thing_waits_but_not_for_long() {
        let mut b = there();
        tell(&mut b, &["mood done", "mood nod"]);
        pass(&mut b, 2.2);
        assert_eq!(b.doing, Mood::Nod);
        pass(&mut b, 2.0);
        assert_eq!(b.doing, Mood::Rest);
        tell(&mut b, &["mood polish", "mood fault"]);
        b.after = Some((Mood::Fault, 3.0));
        pass(&mut b, 4.0);
        assert_eq!(b.doing, Mood::Rest);
    }
    #[test]
    fn with_the_power_he_appears_and_sleeps_until_the_pc_is_there() {
        let mut b = Butler::new(456, 280);
        assert!(matches!(b.being, Being::Coming(_)));
        alone(&mut b, 5.0);
        assert_eq!((b.being == Being::Here, b.doing), (true, Mood::Rest));
        alone(&mut b, 6.0);
        assert_eq!(b.doing, Mood::Asleep);
        tell(&mut b, &["mood thinking"]);
        pass(&mut b, 4.0);
        assert_eq!(b.doing, Mood::Thinking);
    }
    #[test]
    fn a_scene_gives_way_to_everything() {
        for (line, then) in [
            ("mood thinking", Mood::Thinking),
            ("mood done", Mood::Done),
            ("bring letter", Mood::Rest),
            ("band red", Mood::Rest),
            ("still yes", Mood::Rest),
            ("tap 200 100", Mood::Attend),
        ] {
            let mut b = there();
            tell(&mut b, &["mood tea"]);
            pass(&mut b, 4.0);
            tell(&mut b, &["mood rest"]);
            assert_eq!(b.doing, Mood::Tea);
            tell(&mut b, &[line]);
            alone(&mut b, 0.04);
            assert_eq!(b.doing, then, "{line}");
            pass(&mut b, 0.5);
            assert!(b.pose.own < 0.01 && b.pose.room < 0.01, "{line}");
        }
    }
    /// Nothing is shown before the thing of the scene is gone
    #[test]
    fn a_scene_is_cleared_away_before_something_is_shown() {
        for scene in ["mood tea", "mood read", "mood rose", "mood chess"] {
            for line in ["bring bell", "tap 300 100"] {
                let mut b = there();
                tell(&mut b, &["band gold", scene]);
                pass(&mut b, 7.0);
                assert!(b.pose.room == 1.0);
                tell(&mut b, &[line]);
                let mut shown = false;
                for _ in 0..60 {
                    alone(&mut b, 1.0 / 30.0);
                    shown |= b.show.is_some_and(|show| show.since > 0.0);
                    assert!(!shown || b.pose.room <= 0.02, "{scene}, {line}");
                }
                assert!(shown);
            }
        }
    }
    /// What he does by himself in so many minutes, in order
    fn lives(b: &mut Butler, minutes: usize) -> Vec<Mood> {
        let (mut all, mut last) = (Vec::new(), b.doing);
        for i in 0..minutes * 60 * 5 {
            if i % 5 == 0 {
                b.tell("here").unwrap();
            }
            b.tick(0.2);
            b.posture();
            if b.doing != last && b.doing != Mood::Rest {
                all.push(b.doing);
            }
            last = b.doing;
        }
        all
    }
    #[test]
    fn he_has_a_life_of_his_own() {
        let mut b = there();
        tell(&mut b, &["hour 23"]);
        let all = lives(&mut b, 24 * 60);
        let count = |mood| all.iter().filter(|m| **m == mood).count();
        let scenes: Vec<Mood> = all.iter().copied().filter(|m| m.scene()).collect();
        assert!((230..330).contains(&scenes.len()), "{}", scenes.len());
        assert!(
            (130..260).contains(&(all.len() - scenes.len())),
            "{}",
            all.len() - scenes.len()
        );
        assert!(scenes.windows(2).all(|two| two[0] != two[1]));
        assert!(SCENES.iter().all(|scene| count(*scene) > 0));
        assert!(
            count(Mood::Sneeze) <= 2 && count(Mood::Juggle) * 3 < count(Mood::Doze) * 2,
            "{all:?}"
        );
        assert!(count(Mood::Twirl) * 3 < count(Mood::Glance) * 2);
        assert!(b.now < TURNS + 60.0 && b.turn > 8);
    }
    /// A scene about every five minutes, and a minute of rest between any two things
    #[test]
    fn scenes_and_small_things_keep_apart() {
        let mut b = there();
        let (mut last, mut over, mut scenes, mut small) =
            (Mood::Rest, None, Vec::new(), Vec::new());
        for i in 0..6 * 3600 * 5 {
            if i % 5 == 0 {
                tell(&mut b, &["here"]);
            }
            b.tick(0.2);
            b.posture();
            let at = i as f32 * 0.2;
            if b.doing != last {
                if last.idle() {
                    over = Some(at);
                }
                if b.doing.idle() {
                    assert!(
                        over.is_none_or(|over| at - over > APART - 0.5),
                        "{:?} at {at}",
                        b.doing
                    );
                    if b.doing.scene() {
                        scenes.push(at)
                    } else {
                        small.push(at)
                    }
                }
            }
            last = b.doing;
        }
        assert!(
            scenes
                .windows(2)
                .all(|two| (239.0..362.0).contains(&(two[1] - two[0]))),
            "{scenes:?}"
        );
        assert!(
            small
                .windows(2)
                .all(|two| (239.0..780.0).contains(&(two[1] - two[0]))),
            "{small:?}"
        );
        assert!(small.len() > 30, "{}", small.len());
    }
    #[test]
    fn tea_in_the_afternoon_and_no_stars_by_day() {
        let mut b = there();
        tell(&mut b, &["hour 15"]);
        assert!(!lives(&mut b, 60).contains(&Mood::Stars));
        tell(&mut b, &["hour 16"]);
        assert!(lives(&mut b, 30).contains(&Mood::Tea));
    }
    #[test]
    fn no_scene_while_something_is_down_or_he_is_to_be_still() {
        for line in ["band red", "still yes"] {
            let mut b = there();
            tell(&mut b, &[line]);
            let all = lives(&mut b, 180);
            assert!(
                !all.is_empty() && all.iter().all(|m| GESTURES.contains(m)),
                "{all:?}"
            );
        }
    }
    #[test]
    fn without_the_pc_he_sleeps_then_it_is_dark() {
        let mut b = there();
        tell(&mut b, &["band red"]);
        alone(&mut b, 9.0);
        assert_eq!(b.doing, Mood::Rest);
        alone(&mut b, 2.0);
        assert_eq!(b.doing, Mood::Asleep);
        tell(&mut b, &["mood rest"]);
        assert_eq!(b.doing, Mood::Wake);
        alone(&mut b, 11.0 + DARK_AFTER + DARKENS + 5.0);
        assert!(b.being == Being::Away && b.shines() == 0.0);
        tell(&mut b, &["mood music"]);
        assert!(matches!(b.being, Being::Coming(_)));
        pass(&mut b, 4.0);
        assert_eq!((b.doing, band(&b)), (Mood::Music, [true, false, false]));
    }
    #[test]
    fn he_takes_the_colour_of_the_desktop() {
        let mut b = Butler::new(456, 280);
        b.tell("accent d98a4e").unwrap();
        assert!((b.colours.accent[0] - 217.0 / 255.0).abs() < 0.001);
        b.tell("accent 201008").unwrap();
        assert!((b.colours.accent[0] - 0.7).abs() < 0.001 && b.colours.accent[1] < 0.36);
        for wrong in ["accent", "accent red", "accent 12345", "accent +12345"] {
            assert!(b.tell(wrong).is_err() || wrong.contains('+'), "{wrong}");
        }
    }
    #[test]
    fn nobody_is_there_for_a_long_time() {
        let (mut b, mut brush, mut out) = (
            Butler::new(456, 280),
            Brush::new(456),
            alloc::vec![7u16; 456 * 280],
        );
        // He falls asleep, and at last it is dark: that is painted too
        for i in 0..640 * 20 {
            b.tick(0.05);
            if i % 400 == 0 || i > 600 * 20 && i % 5 == 0 {
                b.prepare();
                b.paint(&mut brush, 0, &mut out);
            }
        }
        assert!(b.being == Being::Away && out.iter().all(|p| *p == 0));
        b.tell("mood rest").unwrap();
        b.tick(3.0);
        b.prepare();
        b.paint(&mut brush, 0, &mut out);
        assert!(out.iter().any(|p| *p != 0));
    }
    #[test]
    fn he_nods_only_with_what_is_heard() {
        let mut b = there();
        tell(&mut b, &["mood music"]);
        pass(&mut b, 3.0);
        assert!(b.told.hit < 0.01 && b.told.sound < 0.01);
        let mut hits = 0;
        for i in 0..200 {
            let loud = if i % 25 < 5 { 0.9 } else { 0.2 };
            b.loud(loud);
            b.tick(0.02);
            hits += (b.told.hit == 1.0) as u32;
        }
        assert!((6..=8).contains(&hits), "{hits}");
        pass(&mut b, 6.0);
        assert!(b.told.sound < 0.05);
    }
    #[test]
    fn nonsense_changes_nothing() {
        let mut b = there();
        for line in [
            "",
            "   ",
            "mood",
            "mood grumpy",
            "bring",
            "bring moon 3",
            "band blue",
            "hello",
            "bring letter -4",
            "loud nan",
            "progress x",
        ] {
            let _ = b.tell(line);
        }
        assert_eq!(
            (b.doing, b.band.map(|held| held.there)),
            (Mood::Rest, [false, false, true])
        );
        assert!(b.loudness.is_finite() && b.told.progress.is_finite());
    }
    /// Two hands that share a frame paint the same as one
    #[test]
    fn two_brushes_paint_one_picture() {
        let mut b = Butler::new(456, 280);
        b.arrive();
        pass(&mut b, 3.5);
        let mut brushes = [Brush::new(456), Brush::new(456)];
        for line in [
            "mood alarm",
            "bring letter 2",
            "mood searching",
            "mood snow",
        ] {
            tell(&mut b, &[line]);
            pass(&mut b, 1.0);
            let (mut one, mut two) = (alloc::vec![0u16; 456 * 280], alloc::vec![1u16; 456 * 280]);
            b.rows(0, &mut one);
            for (i, out) in two.chunks_mut(456 * 8).enumerate() {
                b.paint(&mut brushes[i * 7 % 5 % 2], i * 8, out);
            }
            assert!(one == two, "{line}");
        }
    }
    #[test]
    fn every_word_is_understood() {
        for mood in Mood::ALL {
            assert_eq!(Mood::named(mood.word()), Some(*mood));
        }
        for thing in Thing::ALL {
            assert_eq!(Thing::named(thing.word()), Some(thing));
        }
    }
}
