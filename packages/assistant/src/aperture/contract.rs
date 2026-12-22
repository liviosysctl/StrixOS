//! What aperture.rs says of the sheet against the sheet itself: the shell's own files are read,
//! and a limit, a size or a scene that changed there and not here fails.

use super::*;

/// A file of the shell. In the repository it lies beside this package; the flake's check has only
/// the files read here and names their folder in APERTURE_QML (default.nix).
fn qml(name: &str) -> String {
    let dir = env::var("APERTURE_QML").map_or_else(
        |_| Path::new(env!("CARGO_MANIFEST_DIR")).join("../../shell/qml"),
        PathBuf::from,
    );
    let path = dir.join(name);
    fs::read_to_string(&path).unwrap_or_else(|e| panic!("{}: {e}", path.display()))
}

/// The whole number after `key:` in a line of QML
fn number(line: &str, key: &str) -> Option<i64> {
    let at = [format!(" {key}: "), format!("{{{key}: ")]
        .iter()
        .find_map(|k| line.find(k.as_str()).map(|i| i + k.len()))?;
    let digits: String = line[at..]
        .chars()
        .take_while(char::is_ascii_digit)
        .collect();
    digits.parse().ok()
}

/// The line of a file of the shell that sets a property
fn property<'a>(text: &'a str, start: &str) -> &'a str {
    text.lines()
        .map(str::trim)
        .find(|l| l.starts_with(start))
        .unwrap_or_else(|| panic!("the shell has no \"{start}\" any more"))
}

#[test]
fn a_tile_may_be_what_the_sheet_lets_it_be() {
    let model = qml("ApModel.qml");
    let kinds = model
        .split_once("readonly property var kinds: ({")
        .and_then(|(_, rest)| rest.split_once("})"))
        .expect("ApModel.kinds")
        .0;
    let lines: Vec<&str> = kinds
        .lines()
        .map(str::trim)
        .filter(|l| l.contains("minW"))
        .collect();
    assert_eq!(lines.len(), KINDS.len(), "a kind of tile is missing here");
    for k in &KINDS {
        let line = lines
            .iter()
            .find(|l| l.starts_with(&format!("{}:", k.id)))
            .unwrap_or_else(|| panic!("the sheet has no {}", k.id));
        let pair = |a: &str, b: &str| (number(line, a).unwrap(), number(line, b).unwrap());
        assert_eq!(pair("minW", "minH"), k.least, "least of {}", k.id);
        assert_eq!(pair("maxW", "maxH"), k.most, "most of {}", k.id);
    }
    let columns = property(&model, "readonly property int columns:");
    assert_eq!(number(columns, "columns"), Some(COLUMNS));
    let slide = qml("ApSheet.qml");
    let rows = property(&slide, "readonly property int gridRows:");
    assert_eq!(number(rows, "gridRows"), Some(ROWS));
    // The number of the sheet is not known here, only kept: the shell must go on writing it
    assert!(model.contains("JSON.stringify({ sheet: root.sheet, tiles: tiles, hidden:"));
}

#[test]
fn the_scenes_are_those_of_the_stage() {
    let stage = qml("ApStage.qml");
    let known = property(&stage, "readonly property var known:");
    let named: Vec<&str> = known.split('"').skip(1).step_by(2).collect();
    assert_eq!(named, SCENES);
    assert!(
        stage.contains(&format!(".slice(0, {MOST_CUES})")),
        "the stage takes another number of cues"
    );
}

#[test]
fn the_taken_cells_are_those_of_the_sheet() {
    let slide = qml("ApSheet.qml");
    let blocked = property(&slide, "readonly property var blocked:");
    let names: Vec<&str> = blocked
        .split("sheet.regions.")
        .skip(1)
        .map(|n| n.trim_end_matches([',', ' ', ']']))
        .collect();
    assert_eq!(names, TAKEN.map(|t| t.0));
    for (name, _, cells) in TAKEN {
        let line = property(&slide, &format!("{name}: {{ x:"));
        let there = ["x", "y", "w", "h"].map(|k| number(line, k).unwrap());
        assert_eq!(there, cells, "{name}");
    }
}
