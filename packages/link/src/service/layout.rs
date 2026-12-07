//! Which key to press for a character. The phone's keyboard types on the layout the desktop
//! already has: every key sits where it sits on the real keyboard, so the compositor's
//! shortcuts and every app read it the same way. What that layout lacks (an emoji, a letter of
//! another language) is put on keys the layout leaves empty.

use std::collections::HashMap;

use xkbcommon::xkb;

/// One key of the layout and the modifiers that have to be held with it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Stroke {
    /// Keycode as the keymap counts, eight above the evdev code.
    pub code: u32,
    pub mods: u32,
}

/// Masks of the modifiers a phone can hold.
#[derive(Debug, Clone, Copy, Default)]
pub struct Mods {
    pub shift: u32,
    pub ctrl: u32,
    pub alt: u32,
    pub logo: u32,
}

pub struct Layout {
    /// The keymap as the desktop has it.
    base: String,
    keys: HashMap<u32, Stroke>,
    pub mods: Mods,
    /// Keys the layout names but leaves empty, and what was put on them, oldest first.
    spare: Vec<(u32, String)>,
    extra: Vec<(u32, String, xkb::Keysym)>,
}

impl Layout {
    /// From a keymap in text form (XKB_V1), as a compositor hands it to its clients.
    pub fn new(base: String) -> Option<Self> {
        let keymap = compile(&base)?;
        let mask = |name: &str| match keymap.mod_get_index(name) {
            xkb::MOD_INVALID => 0,
            index => 1u32 << index,
        };
        let mods = Mods {
            shift: mask(xkb::MOD_NAME_SHIFT),
            ctrl: mask(xkb::MOD_NAME_CTRL),
            alt: mask(xkb::MOD_NAME_ALT),
            logo: mask(xkb::MOD_NAME_LOGO),
        };
        // the third level (AltGr) is Mod5 on every layout of xkeyboard-config
        let third = mask("Mod5");
        let (first, last) = (keymap.min_keycode().raw(), keymap.max_keycode().raw());

        // plain keys first, so a character takes the fewest modifiers it can be typed with
        let mut keys = HashMap::new();
        for held in [0, mods.shift, third, mods.shift | third] {
            let mut state = xkb::State::new(&keymap);
            state.update_mask(held, 0, 0, 0, 0, 0);
            for code in first..=last {
                let sym = state.key_get_one_sym(code.into());
                if sym.raw() != 0 {
                    keys.entry(sym.raw()).or_insert(Stroke { code, mods: held });
                }
            }
        }
        let spare = (first..=last.min(255))
            .filter(|code| keymap.num_layouts_for_key((*code).into()) == 0)
            .filter_map(|code| Some((code, keymap.key_get_name(code.into())?.to_owned())))
            .collect();
        Some(Self {
            base,
            keys,
            mods,
            spare,
            extra: Vec::new(),
        })
    }

    /// The layout of this system's defaults, for a seat that has no keyboard of its own.
    pub fn fallback() -> Option<Self> {
        let context = xkb::Context::new(xkb::CONTEXT_NO_FLAGS);
        let keymap =
            xkb::Keymap::new_from_names(&context, "", "", "", "", None, xkb::COMPILE_NO_FLAGS)?;
        Self::new(keymap.get_as_string(xkb::KEYMAP_FORMAT_TEXT_V1))
    }

    /// Whether `text` is this layout, with or without the keys added to it.
    pub fn is(&self, text: &str) -> bool {
        text == self.base || text == self.text()
    }

    /// The key for `sym` and whether the keymap had to change for it. `None` when the layout
    /// has no room left for a character it lacks.
    pub fn stroke(&mut self, sym: xkb::Keysym) -> Option<(Stroke, bool)> {
        if let Some(stroke) = self.keys.get(&sym.raw()) {
            return Some((*stroke, false));
        }
        if let Some((code, _, _)) = self.extra.iter().find(|(_, _, s)| *s == sym) {
            return Some((
                Stroke {
                    code: *code,
                    mods: 0,
                },
                false,
            ));
        }
        // an empty key, or the one whose character was typed longest ago
        let (code, name) = if self.extra.len() < self.spare.len() {
            self.spare[self.extra.len()].clone()
        } else if self.extra.is_empty() {
            return None;
        } else {
            let (code, name, _) = self.extra.remove(0);
            (code, name)
        };
        self.extra.push((code, name, sym));
        if compile(&self.text()).is_none() {
            self.extra.pop();
            return None;
        }
        Some((Stroke { code, mods: 0 }, true))
    }

    /// The keymap to give the compositor: the desktop's, plus the keys added to it.
    pub fn text(&self) -> String {
        if self.extra.is_empty() {
            return self.base.clone();
        }
        let Some(end) = symbols_end(&self.base) else {
            return self.base.clone();
        };
        let added: String = self
            .extra
            .iter()
            .map(|(_, name, sym)| {
                format!("key <{name}> {{ [ {} ] }};\n", xkb::keysym_get_name(*sym))
            })
            .collect();
        format!("{}{added}{}", &self.base[..end], &self.base[end..])
    }
}

fn compile(text: &str) -> Option<xkb::Keymap> {
    let context = xkb::Context::new(xkb::CONTEXT_NO_FLAGS);
    xkb::Keymap::new_from_string(
        &context,
        text.to_owned(),
        xkb::KEYMAP_FORMAT_TEXT_V1,
        xkb::COMPILE_NO_FLAGS,
    )
}

/// Where the symbols section of a keymap closes: new keys go right before it.
fn symbols_end(text: &str) -> Option<usize> {
    let start = text.rfind("xkb_symbols")?;
    let mut depth = 0;
    for (at, c) in text[start..].char_indices() {
        match c {
            '{' => depth += 1,
            '}' => {
                depth -= 1;
                if depth == 0 {
                    return Some(start + at);
                }
            }
            _ => {}
        }
    }
    None
}

/// The keysym a character is typed with.
pub fn keysym_of_char(c: char) -> xkb::Keysym {
    match c {
        '\n' => xkb::Keysym::Return,
        '\t' => xkb::Keysym::Tab,
        c => xkb::utf32_to_keysym(c as u32),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn swiss() -> Layout {
        let context = xkb::Context::new(xkb::CONTEXT_NO_FLAGS);
        let keymap =
            xkb::Keymap::new_from_names(&context, "", "", "ch", "", None, xkb::COMPILE_NO_FLAGS)
                .expect("the Swiss layout of xkeyboard-config");
        Layout::new(keymap.get_as_string(xkb::KEYMAP_FORMAT_TEXT_V1)).unwrap()
    }

    #[test]
    fn keys_sit_where_the_real_keyboard_has_them() {
        let mut layout = swiss();
        let mut stroke = |c: char| layout.stroke(keysym_of_char(c)).unwrap();
        // evdev: Escape 1, Z (the Swiss Y) 21, L 38, Right 106; the keymap counts eight above
        assert_eq!(stroke('l'), (Stroke { code: 46, mods: 0 }, false));
        assert_eq!(stroke('z'), (Stroke { code: 29, mods: 0 }, false));
        assert_eq!(stroke('L'), (Stroke { code: 46, mods: 1 }, false));
        assert_eq!(stroke('ä').0.mods, 0);
        // the at sign is AltGr 2 on the Swiss keyboard
        let at = stroke('@').0;
        assert_eq!(at.code, 11);
        assert_ne!(at.mods, 0);
        let escape = layout.stroke(xkb::Keysym::Escape).unwrap().0;
        let right = layout.stroke(xkb::Keysym::Right).unwrap().0;
        assert_eq!((escape.code, right.code), (9, 114));
        assert_eq!(layout.text(), layout.base);
    }

    #[test]
    fn what_the_layout_lacks_goes_on_empty_keys() {
        let mut layout = swiss();
        let (first, changed) = layout.stroke(keysym_of_char('ж')).unwrap();
        assert!(changed && first.mods == 0);
        assert_eq!(layout.stroke(keysym_of_char('ж')), Some((first, false)));
        let (second, _) = layout.stroke(keysym_of_char('🦉')).unwrap();
        assert_ne!(first.code, second.code);

        // the keymap with them compiles, and nothing moved on the keys the layout had
        let text = layout.text();
        assert!(layout.is(&text) && layout.is(&layout.base));
        let grown = Layout::new(text).unwrap();
        assert_eq!(grown.keys[&keysym_of_char('ж').raw()], first);
        assert_eq!(grown.keys[&keysym_of_char('l').raw()].code, 46);
    }
}
