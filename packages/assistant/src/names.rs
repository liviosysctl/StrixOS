//! The names of the staff, for notifications and the terminal

pub fn display(channel: &str) -> String {
    match channel {
        "glados" => "GLaDOS",
        "wheatley" => "Wheatley",
        "anxiety" => "Anxiety Core",
        "anger" => "Anger Core",
        "morality" => "Morality Core",
        "curiosity" => "Curiosity Core",
        "space" => "Space Core",
        "adventure" => "Adventure Core",
        "turrets" => "Turrets",
        "atlas" => "Atlas",
        "pbody" => "P-body",
        _ => "Aperture",
    }
    .to_string()
}
