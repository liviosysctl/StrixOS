//! The light in the terminal: a custom shader for Ghostty (Shadertoy style), written beside the
//! colours of the theme when the light is on (Settings, Themes). It is the light of the shell's plates:
//! a little of it lies in the upper right corner, where a terminal is mostly empty, with the fine dots
//! of a plate in it, and a little around the cursor. When the cursor jumps, a line of light runs after
//! it and is gone. Text is never covered: the dots give way to it, and the light lies on the ground.
//!
//! The colour is that of the cursor, which carries the light of the theme (terminal.rs), so one shader
//! serves every theme and follows a change of it. It stays in Rust as text, like the style sheets of
//! Zen.

/// The shader. Ghostty hands over the terminal premultiplied; the padding of the window in its corner
/// is always ground, so a pixel is ground where it equals that corner.
pub const GHOSTTY: &str = r#"// The light in the terminal, written by the theme engine.

// The light of the corner: how strong it is, and how far it reaches as a share of the window
const float CORNER = 0.034;
const float REACH = 0.20;
// The dots in it: how far apart, how large (a share of that) and how strong
const float PITCH = 8.0;
const float DOT = 0.10;
const float DOTS = 0.16;
// How far the dots keep from text, in pixels
const float CLEAR = 20.0;
// The light around the cursor, and how far it reaches
const float HALO = 0.022;
const float NEAR = 30.0;
// The line of light: how long it stays, in seconds, how strong it is, and from how many pixels on
const float STAYS = 0.26;
const float LINE = 0.55;
const float JUMP = 60.0;

// 1 on text, the cursor and selections, 0 on the ground
float ink(vec2 at, vec4 ground) {
    return smoothstep(0.015, 0.06, distance(texture(iChannel0, at / iResolution.xy), ground));
}

// How near text is: 1 next to it, 0 at CLEAR away
float nearText(vec2 at, vec4 ground) {
    float near = 0.0;
    for (int n = 0; n < 8; n++) {
        float a = float(n) * 0.7853982;
        vec2 way = vec2(cos(a), sin(a));
        near = max(near, ink(at + way * CLEAR * 0.5, ground));
        near = max(near, 0.6 * ink(at + way * CLEAR, ground));
    }
    return near;
}

// The middle of a cursor; its place is its upper left corner, and up is the larger number
vec2 middle(vec4 cursor) {
    return vec2(cursor.x + 1.0, cursor.y - cursor.w * 0.5);
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec4 term = texture(iChannel0, fragCoord / iResolution.xy);
    vec4 ground = texture(iChannel0, vec2(1.5) / iResolution.xy);
    float empty = 1.0 - smoothstep(0.015, 0.06, distance(term, ground));
    float light = 0.0;

    // The corner, and the dots where it is bright enough to see them
    float reach = clamp(REACH * length(iResolution.xy), 160.0, 460.0);
    float lies = exp(-distance(fragCoord, iResolution.xy) / reach * 2.2);
    light += empty * CORNER * lies;
    float dots = DOTS * smoothstep(0.12, 0.9, lies);
    if (dots > 0.0 && empty > 0.0) {
        vec2 cell = (floor(fragCoord / PITCH) + 0.5) * PITCH;
        float dot = 1.0 - smoothstep(DOT, DOT + 0.08, distance(fragCoord, cell) / PITCH);
        if (dot > 0.0) light += dots * dot * (1.0 - nearText(cell, ground));
    }

    if (iCursorVisible > 0 && iFocus > 0) {
        vec2 now = middle(iCurrentCursor);
        float away = distance(fragCoord, now);
        light += empty * HALO * exp(-away * away / (NEAR * NEAR));

        // The line of light, from where the cursor was to where it is: its end comes after
        vec2 was = middle(iPreviousCursor);
        float age = clamp((iTime - iTimeCursorChange) / STAYS, 0.0, 1.0);
        float far = distance(was, now);
        if (age < 1.0 && far > JUMP) {
            vec2 tail = mix(was, now, 1.0 - pow(1.0 - age, 3.0));
            vec2 run = now - tail;
            float along = clamp(dot(fragCoord - tail, run) / max(dot(run, run), 1.0), 0.0, 1.0);
            float beside = distance(fragCoord, tail + run * along);
            float line = exp(-beside * beside / 2.0) + 0.16 * exp(-beside * beside / 90.0);
            light += LINE * line * along * along * (1.0 - age);
        }
    }

    // A grain too fine to see keeps the light from showing steps
    light += (fract(sin(dot(fragCoord, vec2(12.9898, 78.233))) * 43758.5453) - 0.5) * 0.005 * empty * lies;
    light = max(light, 0.0);
    fragColor = vec4(term.rgb + iCursorColor * light, clamp(term.a + light, 0.0, 1.0));
}
"#;

/// The lines of the Ghostty config that turn the light on, with the shader in `path`. It moves only in
/// the window that has the focus.
pub fn ghostty_lines(path: &std::path::Path) -> String {
    format!(
        "# The light in the terminal (Settings, Themes)\ncustom-shader = {}\ncustom-shader-animation = true\n",
        path.display()
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_shader_has_its_entry_and_takes_its_colour_from_the_cursor() {
        assert!(GHOSTTY.contains("void mainImage(out vec4 fragColor, in vec2 fragCoord)"));
        assert!(GHOSTTY.contains("iCursorColor * light"));
        assert!(!GHOSTTY.contains('#'));
        // It keeps clear of the text
        assert!(GHOSTTY.contains("nearText(cell, ground)"));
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
