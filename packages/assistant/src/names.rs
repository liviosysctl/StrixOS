//! The names of the staff, for notifications and the terminal

pub const STAFF: [(&str, &str); 11] = [
    ("glados", "GLaDOS"),
    ("wheatley", "Wheatley"),
    ("anxiety", "Anxiety Core"),
    ("anger", "Anger Core"),
    ("morality", "Morality Core"),
    ("curiosity", "Curiosity Core"),
    ("space", "Space Core"),
    ("adventure", "Adventure Core"),
    ("turrets", "Turrets"),
    ("atlas", "Atlas"),
    ("pbody", "P-body"),
];

pub fn display(id: &str) -> String {
    let known = STAFF.iter().find(|(s, _)| *s == id);
    known.map_or("Aperture", |(_, name)| name).to_string()
}
