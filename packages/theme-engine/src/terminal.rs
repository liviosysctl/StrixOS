//! The colours of the terminal, made from the tokens of the theme: the 16 of the palette, the greys
//! and the grounds of a diff above them, the light of the cursor and the selection.
//!
//! Everything in the terminal takes its colours by number (the prompt, the completion, ls, git, less,
//! fzf, delta and bat), never by value. A window that is open therefore changes with the theme at once,
//! with all that stands in it, and a server behind SSH shows the colours of the terminal in front.
//! The ground is a slate and not the near black of the shell: large soft forms drift over it (shader.rs).
//! What the numbers mean is the same everywhere:
//!
//!   1  red      wrong (`alert-text`, deepened towards `alert`), and what a diff takes away
//!   2  green    done, what a diff adds, and what can be run: a command, a program
//!   3  yellow   look here, text in quotes, and the files a project begins with
//!   4  blue     the second colour of the picture (`second-text`): links, pictures
//!   5  magenta  the colour of the picture (`accent-text`): the place, folders, what is chosen
//!   6  cyan     what belongs to something: a switch, a name in brackets
//!   8  grey     what may be overlooked (`text-faint`)
//!  16  black    text on a filled ground of any bright colour (the pill of the prompt)
//!  17  navy     a dark filled ground with bright text on it, plainly apart from the slate
//! 160  red      the filled ground of what went wrong, as deep as bright text needs it
//!
//! 2, 3 and 6 are clear and the same in every theme, so that kinds stand apart at a glance whatever the
//! two colours of the picture are. The other numbers are the theme's own.

use crate::adapters::extra_or;
use crate::color::Rgb;
use crate::theme::{Theme, Variant};

/// How much of the second colour the dark plate in the pill of the prompt has
const PLATE: f64 = 0.28;
/// The three clear colours no picture gives: green, yellow and cyan
const CLEAR: [(usize, Rgb); 3] = [
    (2, Rgb::new(0xa9, 0xcf, 0x5c)),
    (3, Rgb::new(0xef, 0xbb, 0x52)),
    (6, Rgb::new(0x5f, 0xc9, 0xd4)),
];
/// The blue of a night, and how much of it is in the ground beside the second colour (shader.rs has both)
const NIGHT: Rgb = Rgb::new(92, 120, 178);
const DUSK: f64 = 0.55;
/// How far the ground goes from the dark sheet of the shell towards that night
const SLATE: f64 = 0.17;
/// How far the light of the sky goes towards the colour of the picture (`light-tint` of StrixUI)
const TINT: f64 = 0.34;

/// The colour of the picture on the desktop, as text
pub fn accent(variant: &Variant) -> Rgb {
    extra_or(variant, "accent-text", "accent")
}

/// Its quieter partner, as text; a theme without one gets its blue
pub fn second(variant: &Variant) -> Rgb {
    let blue = variant.terminal.palette[4];
    let get = |name: &str| variant.colors.get(name).map(|c| c.rgb);
    get("second-text").or(get("info")).unwrap_or(blue)
}

/// What is wrong, as text. Beside words in the colours of the picture the text tone of the alert is
/// too near to some of them (the branch of a rust red plate looked like an error), so it goes as far
/// towards the red of the fill as it can still be read on the ground. That is one red for every plate.
pub fn alert(variant: &Variant) -> Rgb {
    let text = extra_or(variant, "alert-text", "error");
    // A theme without a fill of its own keeps the text tone
    let fill = variant.colors.get("alert").map_or(text, |c| c.rgb);
    let ground = variant.terminal.background;
    (0..=20u8)
        .rev()
        .map(|step| text.mix(fill, f64::from(step) / 20.0))
        .find(|red| red.contrast(ground) >= 4.5)
        .unwrap_or(text)
}

/// The light of the moon, tinted by the picture as in the shell. The cursor has it, and the shader of
/// the terminal takes it from there.
pub fn light(variant: &Variant) -> Rgb {
    extra_or(variant, "light-moon", "text").mix(accent(variant), TINT)
}

/// The night the ground lies in
fn night(variant: &Variant) -> Rgb {
    second(variant).mix(NIGHT, DUSK)
}

/// The ground of the terminal
pub fn ground(variant: &Variant) -> Rgb {
    variant.terminal.background.mix(night(variant), SLATE)
}

/// The brightest place the moving forms make of it: a far one, one in the colour of the picture and the
/// light, one on the other (FAR, NEAR and GLOW in shader.rs)
fn brightest(variant: &Variant) -> Rgb {
    ground(variant)
        .mix(night(variant), 0.11)
        .mix(accent(variant), 0.13)
        .mix(light(variant), 0.05)
}

/// `color`, as much brighter as it takes to read it on that place: first in its own colour, and nearer to
/// the text only where that is not enough
fn readable(variant: &Variant, color: Rgb, least: f64) -> Rgb {
    let on = brightest(variant);
    let text = variant.color("text");
    let most = 255.0 / f64::from(color.r.max(color.g).max(color.b).max(1));
    let brighter = |step: u8| {
        let by = 1.0 + (most - 1.0) * f64::from(step) / 20.0;
        let channel = |c: u8| (f64::from(c) * by).round().min(255.0) as u8;
        Rgb::new(channel(color.r), channel(color.g), channel(color.b))
    };
    let own = (0..=20).map(brighter);
    let nearer = (1..=20).map(|step| brighter(20).mix(text, f64::from(step) / 20.0));
    own.chain(nearer)
        .find(|color| color.contrast(on) >= least)
        .unwrap_or(text)
}

/// The ground of selected text, plainly in the colour of the picture and dark enough to read on
pub fn selection(variant: &Variant) -> Rgb {
    ground(variant).mix(accent(variant), 0.30)
}

/// The 16 colours of the terminal, in ANSI order
pub fn palette(variant: &Variant) -> [Rgb; 16] {
    let text = variant.color("text");
    let mut colors = variant.terminal.palette;
    // A bright colour is the same one nearer to the text
    let of_the_picture = [
        (1, alert(variant)),
        (4, second(variant)),
        (5, accent(variant)),
    ];
    for (index, color) in of_the_picture.into_iter().chain(CLEAR) {
        colors[index] = readable(variant, color, 4.5);
        colors[index + 8] = colors[index].mix(text, 0.4);
    }
    // What may be overlooked is still there to be read
    colors[8] = readable(variant, extra_or(variant, "text-faint", "text-muted"), 3.2);
    colors
}

/// The colours above the 16, with their numbers: the 24 greys run from the ground of the terminal to
/// its text, as far apart as in any terminal, so a program that asks for a grey gets one of the theme.
/// The dark greens and reds are the grounds of a diff (delta asks for these four by itself), the black, the
/// dark blue and the full red are for the pill of the prompt: a terminal without the theme has them alike.
pub fn above(variant: &Variant) -> Vec<(u8, Rgb)> {
    let ground = ground(variant);
    let green = CLEAR[0].1;
    let red = alert(variant);
    let wrong = extra_or(variant, "alert", "error");
    let wrong = (0..=20u8)
        .map(|step| wrong.mix(ground, f64::from(step) / 20.0))
        .find(|fill| fill.contrast(variant.terminal.foreground) >= 4.5)
        .unwrap_or(ground);
    let mut colors = vec![
        (16, variant.terminal.background),
        (17, ground.mix(second(variant), PLATE)),
        (22, ground.mix(green, 0.14)),
        (28, ground.mix(green, 0.36)),
        (52, ground.mix(red, 0.14)),
        (124, ground.mix(red, 0.38)),
        (160, wrong),
    ];
    colors.extend((0..24u8).map(|step| {
        let share = f64::from(8 + 10 * u32::from(step)) / 238.0;
        (232 + step, ground.mix(variant.terminal.foreground, share))
    }));
    colors
}

/// ghostty: the terminal colors as a Ghostty config file
pub fn ghostty(theme: &Theme, variant: &Variant) -> String {
    let ground = ground(variant);
    let text = variant.color("text");
    let light = light(variant);
    let on_light = extra_or(variant, "on-light", "background");
    let mut out = format!(
        "# The colors of {} ({}:{}), written by the theme engine.\n",
        theme.name, theme.id, variant.id,
    );
    for (name, color) in [
        ("background", ground),
        ("foreground", variant.terminal.foreground),
        ("cursor-color", light),
        ("cursor-text", on_light),
        ("selection-background", selection(variant)),
        ("selection-foreground", text),
        ("search-background", ground.mix(accent(variant), 0.32)),
        ("search-foreground", text),
        ("search-selected-background", light),
        ("search-selected-foreground", on_light),
        (
            "split-divider-color",
            extra_or(variant, "border-strong", "border"),
        ),
        ("unfocused-split-fill", ground),
    ] {
        out.push_str(&format!("{name} = {}\n", color.hex()));
    }
    let sixteen = (0u8..).zip(palette(variant));
    for (index, color) in sixteen.chain(above(variant)) {
        out.push_str(&format!("palette = {index}={}\n", color.hex()));
    }
    out
}

/// ghostty.css: the tabs, the search field and the menus of Ghostty in the look of StrixUI. The tab
/// that is open lies in the light like a chosen row, the others are only their names.
pub fn tabs(theme: &Theme, variant: &Variant) -> String {
    let ground = ground(variant).hex();
    let raised = extra_or(variant, "surface-raised", "surface").hex();
    let edge = extra_or(variant, "border-strong", "border").hex();
    let text = variant.color("text").hex();
    let muted = variant.color("text-muted").hex();
    let light = light(variant).hex();
    format!(
        r#"/* The tabs of {name} ({id}:{variant_id}), written by the theme engine. */
tabbar .box {{
  background: {ground};
  box-shadow: none;
  border: none;
  padding: 6px 8px 0;
}}
tabbar tabbox {{ padding: 0; }}
tabbar tab {{
  min-height: 30px;
  margin: 0 2px;
  padding: 0 8px;
  border-radius: 10px;
  background: none;
  box-shadow: none;
  color: {muted};
  font-family: Barlow, sans-serif;
  font-size: 15px;
  font-weight: 500;
}}
tabbar tab:hover {{ background: alpha({light}, 0.07); color: {text}; }}
tabbar tab:selected {{
  background-image: linear-gradient(to right, alpha({light}, 0.05), alpha({light}, 0.22));
  box-shadow: inset 0 0 0 1px alpha({light}, 0.16), inset -1px -1px 0 0 alpha({light}, 0.35);
  color: {text};
}}
tabbar tabboxchild + separator, tabbar separator {{ background: none; }}
tabbar button {{ min-height: 26px; min-width: 26px; border-radius: 7px; color: {muted}; }}
tabbar button:hover {{ background: alpha({light}, 0.12); color: {text}; }}
popover > contents, popover.menu > contents {{
  background: {raised};
  border: 1px solid {edge};
  border-radius: 12px;
  color: {text};
  font-family: Barlow, sans-serif;
}}
popover modelbutton:hover, popover modelbutton:focus {{
  background: alpha({light}, 0.14);
  border-radius: 7px;
}}
toast {{
  background: {raised};
  box-shadow: inset 0 0 0 1px {edge};
  border-radius: 12px;
  color: {text};
  font-family: Barlow, sans-serif;
  font-weight: 500;
}}
"#,
        name = theme.name,
        id = theme.id,
        variant_id = variant.id,
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::color::Color;
    use crate::theme::tests::good;

    fn with(names: &[(&str, &str)]) -> Theme {
        let mut theme = good();
        let variant = theme.variants.get_mut("dark").unwrap();
        for (name, value) in names {
            variant
                .colors
                .insert(name.to_string(), Color::parse(value).unwrap());
        }
        theme
    }

    #[test]
    fn wrong_is_deeper_than_the_text_of_the_alert_and_can_be_read() {
        let theme = with(&[
            ("accent-text", "#ec907e"),
            ("alert-text", "#ff8a6b"),
            ("alert", "#c43a24"),
        ]);
        let variant = &theme.variants["dark"];
        let red = alert(variant);
        assert!(red.contrast(variant.terminal.background) >= 4.5);
        let away = |a: Rgb, b: Rgb| {
            let (a, b) = (a.oklab(), b.oklab());
            (0..3).map(|i| (a[i] - b[i]).powi(2)).sum::<f64>().sqrt()
        };
        let text = extra_or(variant, "alert-text", "error");
        assert!(away(accent(variant), text) < 0.05);
        assert!(away(accent(variant), red) > 0.1, "{}", red.hex());
    }

    #[test]
    fn the_numbers_carry_the_tokens() {
        let theme = with(&[
            ("accent-text", "#e0a080"),
            ("second-text", "#a0c0f0"),
            ("alert-text", "#ff9a7b"),
            ("text-faint", "#777777"),
        ]);
        let colors = palette(&theme.variants["dark"]);
        assert_eq!(colors[1].hex(), "#ff9a7b");
        assert_eq!(colors[4].hex(), "#a0c0f0");
        assert_eq!(colors[5].hex(), "#e0a080");
        for (index, color) in CLEAR {
            assert_eq!(colors[index], color);
        }
        // The others stay the theme's
        for index in [0, 7, 15] {
            assert_eq!(
                colors[index],
                theme.variants["dark"].terminal.palette[index]
            );
        }
    }

    #[test]
    fn every_colour_can_be_read_where_the_ground_is_brightest() {
        let theme = with(&[
            ("accent-text", "#ec907e"),
            ("second-text", "#6a5a90"),
            ("alert", "#c43a24"),
            ("text-faint", "#555555"),
        ]);
        let variant = &theme.variants["dark"];
        let on = brightest(variant);
        assert!(on.luminance() > ground(variant).luminance());
        let colors = palette(variant);
        for index in (1..=6).chain(9..=14) {
            assert!(colors[index].contrast(on) >= 4.5, "{index}");
        }
        assert!(colors[8].contrast(on) >= 3.2);
        assert!(variant.terminal.foreground.contrast(on) >= 7.0);
    }

    #[test]
    fn a_theme_with_only_the_required_colours_gets_all_of_them() {
        let theme = good();
        let variant = &theme.variants["dark"];
        let colors = palette(variant);
        let as_text = |color| readable(variant, color, 4.5);
        assert_eq!(colors[1], as_text(variant.color("error")));
        assert_eq!(colors[5], as_text(variant.color("accent")));
        assert_eq!(colors[4], as_text(variant.terminal.palette[4]));
        let text = ghostty(&theme, variant);
        assert!(text.starts_with("# The colors of Test (test:dark)"));
        assert!(text.contains(&format!("background = {}\n", ground(variant).hex())));
        assert_eq!(text.matches("palette = ").count(), 16 + 7 + 24);
        assert!(text.contains(&format!("palette = 5={}\n", colors[5].hex())));
    }

    #[test]
    fn the_greys_run_from_the_ground_to_the_text() {
        let theme = good();
        let variant = &theme.variants["dark"];
        let greys: Vec<_> = above(variant).split_off(7);
        assert_eq!(greys[0].0, 232);
        assert_eq!(greys[23].0, 255);
        for pair in greys.windows(2) {
            assert!(pair[0].1.luminance() < pair[1].1.luminance());
        }
        assert!(greys[0].1.contrast(ground(variant)) < 1.1);
    }

    #[test]
    fn text_on_the_pill_of_the_prompt_can_be_read() {
        let theme = with(&[("accent-text", "#ffb09a"), ("second-text", "#a0c8e0")]);
        let variant = &theme.variants["dark"];
        let colors = above(variant);
        let get = |number| colors.iter().find(|(n, _)| *n == number).unwrap().1;
        // The name and the folder, then the plate and what went wrong
        assert!(get(16).contrast(palette(variant)[5]) > 4.5);
        assert!(get(16).contrast(get(255)) > 4.5);
        assert!(get(17).contrast(get(255)) > 4.5);
        assert!(get(160).contrast(get(255)) >= 4.5);
        // The plate stands out from the slate
        assert!(get(17).contrast(ground(variant)) > 1.5);
    }

    #[test]
    fn selected_text_can_be_read() {
        let theme = with(&[("accent-text", "#ffb09a")]);
        let variant = &theme.variants["dark"];
        assert!(selection(variant).contrast(variant.color("text")) > 4.5);
    }
}
