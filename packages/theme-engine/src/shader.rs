//! The effect of the terminal: a custom shader for Ghostty (Shadertoy style), written beside
//! the colours of the theme when the effect is on. A slowly flowing field, folded like marbled
//! paper, whose contour lines show as fine lines in one toned-down colour; only on the background
//! of the terminal, so text, the cursor and a selection keep their colours, and the window stays
//! as translucent as it is.
//!
//! The colour comes from Ghostty itself (iCursorColor is the accent of every theme), so one
//! shader serves all of them. It stays in Rust as text, like the style sheets of Zen.

/// The shader. Ghostty hands over the terminal premultiplied; the padding of the window in its
/// corner is always background, so a pixel is background where it equals that corner.
pub const GHOSTTY: &str = r#"// The marbling of the theme behind the text, written by the theme engine.

// How fast the field flows, how large its folds are (larger is smaller) and how far it is turned
// towards the middle of the window
const float TEMPO = 3.0;
const float SCALE = 11.0;
const float TWIST = 2.2;
// Contour lines across the field, and how strong a line is at most
const float LINES = 7.0;
const float STRENGTH = 0.24;
// How much of the accent's colour stays; the rest is its grey
const float COLOUR = 0.55;

// A value from 0 to 1 that flows: the window turned towards its middle, then folded five times
float field(vec2 fragCoord) {
    vec2 centred = (fragCoord - 0.5 * iResolution.xy) / length(iResolution.xy);
    float radius = length(centred);
    float time = iTime * TEMPO + 40.0;
    float angle = atan(centred.y, centred.x) - TWIST * radius + time * 0.01;
    vec2 p = vec2(cos(angle), sin(angle)) * radius * SCALE;
    float flow = time * 0.06;
    for (int n = 0; n < 5; n++) {
        float k = float(n);
        p += 0.7 * vec2(cos(p.y * 0.9 + flow + k * 1.9), sin(p.x * 0.8 - flow * 0.7 + k * 0.7));
        p += 0.3 * vec2(sin(p.x * 0.55 + p.y * 0.45 + flow * 0.5), cos(p.y * 0.5 - p.x * 0.35 - flow * 0.4));
    }
    return 0.5 + 0.5 * sin(p.x * 0.75 + cos(p.y * 0.6) * 1.4);
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec2 uv = fragCoord / iResolution.xy;
    vec4 term = texture(iChannel0, uv);
    vec4 ground = texture(iChannel0, vec2(1.5) / iResolution.xy);

    // 1 on the background, 0 on text, the cursor and selections
    float background = 1.0 - smoothstep(0.015, 0.06, distance(term, ground));

    // The contour lines, about a pixel wide at any size, stronger where the field is bright
    float value = field(fragCoord);
    float contour = value * LINES;
    float apart = abs(fract(contour - 0.5) - 0.5) / max(fwidth(contour), 0.0001);
    float line = 1.0 - smoothstep(0.0, 1.2, apart);
    float bright = smoothstep(0.45, 1.0, value);

    // One tone: the accent with part of its colour taken out
    float grey = dot(iCursorColor, vec3(0.2126, 0.7152, 0.0722));
    vec3 tone = mix(vec3(grey), iCursorColor, COLOUR);

    float amount = background * line * (0.4 + 0.6 * bright) * STRENGTH;
    fragColor = vec4(term.rgb + tone * amount * term.a, term.a);
}
"#;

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
        assert!(GHOSTTY.contains("iCursorColor"));
        assert!(!GHOSTTY.contains('#'));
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
