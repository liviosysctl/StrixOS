//! The effect of the terminal: a custom shader for Ghostty (Shadertoy style), written beside
//! the colours of the theme when the effect is on. A field that drifts very slowly, folded like
//! marbled paper, whose contour lines show as a few faint, soft grey lines. They keep clear of the
//! text: near it they fade out, so they never run behind what is read, and show only where the
//! terminal is empty. Only on the background of the terminal, so text, the cursor and a selection
//! keep their colours, and the window stays as translucent as it is.
//!
//! The lines are grey in every theme, not in its accent, so one shader serves all of them. It
//! stays in Rust as text, like the style sheets of Zen.

use crate::color::Rgb;

/// The shader. Ghostty hands over the terminal premultiplied; the padding of the window in its
/// corner is always background, so a pixel is background where it equals that corner.
pub const GHOSTTY: &str = r#"// The marbling of the theme behind the text, written by the theme engine.

// How fast the field flows, how large its folds are (larger is smaller) and how far it is turned
// towards the middle of the window
const float TEMPO = 0.4;
const float SCALE = 8.0;
const float TWIST = 1.2;
// Contour lines across the field, how strong a line is at most, how soft its edge (in pixels)
// and their grey
const float LINES = 3.0;
const float STRENGTH = 0.012;
const float SOFT = 2.2;
const vec3 GREY = vec3(0.8);
// How far the lines keep from text, in pixels
const float CLEAR = 22.0;

// A value from 0 to 1 that flows: the window turned towards its middle, then folded three times
float field(vec2 fragCoord) {
    vec2 centred = (fragCoord - 0.5 * iResolution.xy) / length(iResolution.xy);
    float radius = length(centred);
    float time = iTime * TEMPO + 40.0;
    float angle = atan(centred.y, centred.x) - TWIST * radius + time * 0.01;
    vec2 p = vec2(cos(angle), sin(angle)) * radius * SCALE;
    float flow = time * 0.06;
    for (int n = 0; n < 3; n++) {
        float k = float(n);
        p += 0.7 * vec2(cos(p.y * 0.9 + flow + k * 1.9), sin(p.x * 0.8 - flow * 0.7 + k * 0.7));
    }
    return 0.5 + 0.5 * sin(p.x * 0.75 + cos(p.y * 0.6) * 1.4);
}

// 1 on text, the cursor and selections, 0 on the background
float ink(vec2 at, vec4 ground) {
    return smoothstep(0.015, 0.06, distance(texture(iChannel0, at / iResolution.xy), ground));
}

// How near text is: 1 next to it, fading to 0 at CLEAR away, looked for on two rings round the pixel
float nearText(vec2 fragCoord, vec4 ground) {
    float near = 0.0;
    for (int n = 0; n < 8; n++) {
        float a = float(n) * 0.7853982;
        vec2 way = vec2(cos(a), sin(a));
        near = max(near, ink(fragCoord + way * CLEAR * 0.5, ground));
        near = max(near, 0.55 * ink(fragCoord + way * CLEAR, ground));
    }
    return near;
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec2 uv = fragCoord / iResolution.xy;
    vec4 term = texture(iChannel0, uv);
    vec4 ground = texture(iChannel0, vec2(1.5) / iResolution.xy);

    // 1 on the background, 0 on text, the cursor and selections
    float background = 1.0 - smoothstep(0.015, 0.06, distance(term, ground));

    // The contour lines, soft and a little over a pixel wide at any size, all equally faint
    float contour = field(fragCoord) * LINES;
    float apart = abs(fract(contour - 0.5) - 0.5) / max(fwidth(contour), 0.0001);
    float line = 1.0 - smoothstep(0.0, SOFT, apart);

    // Only where there is a line, it looks for text, and gives way to it
    float amount = background * line * STRENGTH;
    if (amount > 0.0) amount *= 1.0 - nearText(fragCoord, ground);
    fragColor = vec4(term.rgb + GREY * amount * term.a, term.a);
}
"#;

/// The selection, as see-through as the terminal behind it. Ghostty draws a selected cell fully
/// opaque whatever `background-opacity` says, and hands its colour to no shader, so the theme's
/// colour is written in: where exactly that colour shows fully opaque, the alpha drops to the
/// terminal's own plus a little, so the selection still reads. It is matched as written and
/// linearised, as Ghostty may blend in either. The text in the selection keeps its colour and
/// stays opaque. This shader runs whether the effect is on or off, after it.
pub fn selection(color: Rgb) -> String {
    let channel = |c: u8| f64::from(c) / 255.0;
    format!(
        r#"// The selection as see-through as the terminal, written by the theme engine.

// The colour of the selection, as the theme writes it
const vec3 SELECTION = vec3({:.4}, {:.4}, {:.4});
// How much more the selection covers than the background of the terminal
const float COVER = 0.15;

vec3 linear(vec3 c) {{
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {{
    vec2 uv = fragCoord / iResolution.xy;
    vec4 term = texture(iChannel0, uv);
    vec4 ground = texture(iChannel0, vec2(1.5) / iResolution.xy);

    // 1 where the selection's own colour shows, fully opaque: not its text, not the background
    float apart = min(distance(term.rgb, SELECTION), distance(term.rgb, linear(SELECTION)));
    float selected = (1.0 - smoothstep(0.01, 0.04, apart)) * step(0.995, term.a);

    float alpha = min(1.0, ground.a + COVER);
    fragColor = mix(term, vec4(term.rgb * alpha, alpha), selected);
}}
"#,
        channel(color.r),
        channel(color.g),
        channel(color.b),
    )
}

/// The line of the Ghostty config for the selection shader in `path`
pub fn selection_lines(path: &std::path::Path) -> String {
    format!(
        "# The selection, see-through like the terminal\ncustom-shader = {}\n",
        path.display()
    )
}

/// The lines of the Ghostty config that turn the effect on, with the shader in `path`. It moves
/// only in the window that has the focus.
pub fn ghostty_lines(path: &std::path::Path) -> String {
    format!(
        "# The effect of the terminal (Settings › Themes)\ncustom-shader = {}\ncustom-shader-animation = true\n",
        path.display()
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_shader_has_its_entry_and_no_colours_of_its_own() {
        assert!(GHOSTTY.contains("void mainImage(out vec4 fragColor, in vec2 fragCoord)"));
        // Grey, not the accent of the theme
        assert!(!GHOSTTY.contains("iCursorColor"));
        assert!(!GHOSTTY.contains('#'));
        // It keeps clear of the text
        assert!(GHOSTTY.contains("nearText(fragCoord, ground)"));
    }

    #[test]
    fn the_selection_shader_carries_the_colour_of_the_theme() {
        let text = selection(Rgb::new(0x3a, 0x3a, 0x3a));
        assert!(text.contains("void mainImage(out vec4 fragColor, in vec2 fragCoord)"));
        assert!(text.contains("const vec3 SELECTION = vec3(0.2275, 0.2275, 0.2275);"));
        assert!(!text.contains('#'));
        assert_eq!(
            selection_lines(std::path::Path::new(
                "/run/user/1000/strix/theme/ghostty-selection.glsl"
            )),
            "# The selection, see-through like the terminal\n\
             custom-shader = /run/user/1000/strix/theme/ghostty-selection.glsl\n"
        );
    }

    #[test]
    fn the_config_lines_point_at_the_file() {
        let text = ghostty_lines(std::path::Path::new(
            "/run/user/1000/strix/theme/ghostty.glsl",
        ));
        assert!(text.contains("custom-shader = /run/user/1000/strix/theme/ghostty.glsl\n"));
        assert!(text.contains("custom-shader-animation = true\n"));
    }
}
