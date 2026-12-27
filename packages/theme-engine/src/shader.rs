//! The ground of the terminal: a custom shader for Ghostty (Shadertoy style), written beside the
//! colours of the theme when it is on (Settings, Themes). Large soft forms lie on the slate of the
//! ground, as of a picture that is out of focus, and drift past each other so slowly that one sees that
//! they have moved and not that they move. When the cursor jumps, a line of light runs after it and is
//! gone. Text and everything a program fills stay as they are.
//!
//! All colours are those of the terminal (terminal.rs), so one shader serves every theme and follows a
//! change of it. How bright the ground can get is written down there as `brightest`, against which the
//! colours of the text are measured: the shares here and there are the same. The shader stays in Rust as
//! text, like the style sheets of Zen.

/// The shader. Ghostty hands over the terminal with its text, and with `ghostty_lines` its ground only
/// half opaque: how opaque a pixel is says how much of it is ground, to the edge of every letter. What
/// comes out is opaque again.
pub const GHOSTTY: &str = r#"// The ground of the terminal, written by the theme engine.

// The opacity of the ground as it comes in (background-opacity in the config)
const float OPACITY = 0.5;
// How fast the forms drift
const float SPEED = 0.045;
// The blue of a night, in which the ground lies with the second colour of the picture
const vec3 NIGHT = vec3(0.36, 0.47, 0.70);
// How much there is of a form in it, of one in the colour of the picture, of a dark one and of the light
const float FAR = 0.11;
const float NEAR = 0.13;
const float SHADE = 0.42;
const float GLOW = 0.05;
// The line of light behind the cursor: how long it stays, in seconds, how strong it is, and from how
// many pixels on
const float STAYS = 0.26;
const float LINE = 0.55;
const float JUMP = 60.0;

// A field of long waves that bend each other, smooth everywhere, from -1 to 1
float veil(vec2 p, float t, float own) {
    for (int n = 1; n < 4; n++) {
        float k = float(n);
        vec2 bend = vec2(
            sin(p.y * 1.25 * k + t * (0.9 + 0.21 * k) + own * 1.7),
            cos(p.x * 1.05 * k - t * (0.7 + 0.17 * k) + own));
        p += bend * 0.55 / k;
    }
    return 0.5 * (sin(p.x + 0.55 * p.y + own) + sin(0.8 * p.y - 0.45 * p.x + 2.1 * own + 0.6 * t));
}

// The colours come as they are written, the picture of the terminal in the light they stand for
vec3 lit(vec3 c) {
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

vec3 forms(vec2 at) {
    float t = iTime * SPEED + 11.0;
    vec2 p = at / clamp(iResolution.y, 700.0, 1400.0);
    vec3 night = mix(iPalette[4], NIGHT, 0.55);
    float far = veil(p * vec2(2.3, 2.6), t, 0.0);
    float mid = veil(p * vec2(2.7, 2.1) + 3.7, -0.8 * t, 2.4);
    float near = veil(p * vec2(1.9, 2.9) + 9.1, 0.6 * t, 4.9);
    vec3 c = iBackgroundColor;
    c = mix(c, night, FAR * smoothstep(-0.05, 0.42, far));
    c = mix(c, iPalette[5], NEAR * smoothstep(0.12, 0.55, mid));
    c = mix(c, 0.5 * iBackgroundColor, SHADE * smoothstep(0.05, 0.40, near));
    c = mix(c, iCursorColor, GLOW * smoothstep(0.30, 0.80, 0.6 * (mid - near)));
    // A grain too fine to see keeps the slopes from showing steps
    return lit(c + (fract(sin(dot(at, vec2(12.9898, 78.233))) * 43758.5453) - 0.5) / 170.0);
}

// The middle of a cursor; its place is its upper left corner, and up is the larger number
vec2 middle(vec4 cursor) {
    return vec2(cursor.x + 1.0, cursor.y - cursor.w * 0.5);
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec4 term = texture(iChannel0, fragCoord / iResolution.xy);
    // How much of the pixel is ground: 1 between the letters, 0 on them and where a program fills
    float empty = clamp((1.0 - term.a) / (1.0 - OPACITY), 0.0, 1.0);
    vec3 c = term.rgb;
    if (empty > 0.0) c += empty * (forms(fragCoord) - OPACITY * lit(iBackgroundColor));

    // The line of light, from where the cursor was to where it is: its end comes after
    if (iCursorVisible > 0 && iFocus > 0) {
        vec2 now = middle(iCurrentCursor);
        vec2 was = middle(iPreviousCursor);
        float age = clamp((iTime - iTimeCursorChange) / STAYS, 0.0, 1.0);
        if (age < 1.0 && distance(was, now) > JUMP) {
            vec2 tail = mix(was, now, 1.0 - pow(1.0 - age, 3.0));
            vec2 run = now - tail;
            float along = clamp(dot(fragCoord - tail, run) / max(dot(run, run), 1.0), 0.0, 1.0);
            float beside = distance(fragCoord, tail + run * along);
            float line = exp(-beside * beside / 2.0) + 0.10 * exp(-beside * beside / 90.0);
            c += lit(iCursorColor) * LINE * line * along * along * (1.0 - age);
        }
    }
    fragColor = vec4(c, 1.0);
}
"#;

/// The lines of the Ghostty config that turn the ground on, with the shader in `path`. It also moves in
/// a window without the focus: the forms follow the clock, and one that had stood still would jump to
/// where they are by now with the next line it shows.
pub fn ghostty_lines(path: &std::path::Path) -> String {
    format!(
        "# The moving ground of the terminal (Settings, Themes). The shader fills it and reads from the\n\
         # opacity where it is, in the light of this blending\n\
         custom-shader = {}\ncustom-shader-animation = always\n\
         background-opacity = 0.5\nalpha-blending = linear-corrected\n",
        path.display()
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_shader_has_its_entry_and_takes_its_colours_from_the_terminal() {
        assert!(GHOSTTY.contains("void mainImage(out vec4 fragColor, in vec2 fragCoord)"));
        for name in ["iPalette[4]", "iPalette[5]", "iCursorColor"] {
            assert!(GHOSTTY.contains(name), "{name}");
        }
        assert!(!GHOSTTY.contains('#'));
    }

    #[test]
    fn the_config_lines_point_at_the_file() {
        let text = ghostty_lines(std::path::Path::new(
            "/run/user/1000/strix/theme/ghostty.glsl",
        ));
        assert!(text.contains("custom-shader = /run/user/1000/strix/theme/ghostty.glsl\n"));
        assert!(text.contains("custom-shader-animation = always\n"));
        // The shader counts on the opacity that stands in the config
        assert!(text.contains("background-opacity = 0.5\n"));
        assert!(GHOSTTY.contains("const float OPACITY = 0.5;\n"));
    }
}
