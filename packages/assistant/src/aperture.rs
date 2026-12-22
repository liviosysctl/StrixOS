//! Aperture, GLaDOS's sheet, from the assistant's side: where its tiles stand (`desktop_tiles`,
//! `desktop_arrange`, in the grid file the shell watches) and what its stage plays (`desktop_show`,
//! in the file with the cues).
//!
//! What a tile may be and which scenes there are is decided in the shell (ApModel.qml, ApStage.qml).
//! What stands here is a copy, so that GLaDOS is told the truth before she arranges something; the
//! tests at the end read the shell's own files and fail when the two differ. Where a tile stands
//! at first is not copied: the shell writes that into the grid file itself.

use crate::config;
use serde_json::{Map, Value, json};
use std::{
    env, fs,
    path::{Path, PathBuf},
    time::{SystemTime, UNIX_EPOCH},
};

/// The grid of the sheet: twelve columns by eight rows (ApModel.columns, ApSheet.gridRows)
const COLUMNS: i64 = 12;
const ROWS: i64 = 8;
/// The most cues the stage takes at once (ApStage.play)
const MOST_CUES: usize = 12;
/// The scenes the stage can play (ApStage.known)
const SCENES: [&str; 8] = [
    "say", "focus", "card", "load", "arrange", "point", "clear", "wait",
];

/// What stands on the sheet for good, in cells: no tile goes there (ApSheet.blocked). The name of
/// its region in the shell, how GLaDOS is told of it, and x, y, w, h.
const TAKEN: [(&str, &str, [i64; 4]); 5] = [
    ("glados", "your own place", [0, 0, 2, 4]),
    ("voice", "your note", [0, 3, 3, 1]),
    ("hanger", "the core with its alert", [6, 0, 3, 2]),
    ("mark", "the mark of the house", [9, 0, 3, 1]),
    ("title", "the title", [9, 7, 3, 1]),
];

/// What a tile would stand on, when it is one of the things above
fn on_top_of(x: i64, y: i64, w: i64, h: i64) -> Option<&'static str> {
    TAKEN
        .iter()
        .find(|(_, _, [tx, ty, tw, th])| x < tx + tw && *tx < x + w && y < ty + th && *ty < y + h)
        .map(|t| t.1)
}

/// The plates GLaDOS puts up herself: one kind, each with an id of its own (`board-12`)
const PLATE: &str = "board";

/// A kind of tile and how small and how large it may be, in cells, as ApModel.kinds has it
struct Kind {
    id: &'static str,
    least: (i64, i64),
    most: (i64, i64),
}

const KINDS: [Kind; 6] = [
    kind("todos", (3, 2), (6, 8)),
    kind("today", (3, 2), (6, 8)),
    kind("system", (3, 2), (6, 4)),
    kind("facility", (3, 1), (12, 8)),
    kind("staff", (3, 2), (12, 6)),
    kind(PLATE, (3, 2), (8, 8)),
];

const fn kind(id: &'static str, least: (i64, i64), most: (i64, i64)) -> Kind {
    Kind { id, least, most }
}

impl Kind {
    /// The limits as GLaDOS reads them: "w 3-6, h 2-8"
    fn limits(&self) -> String {
        format!(
            "w {}-{}, h {}-{}",
            self.least.0, self.most.0, self.least.1, self.most.1
        )
    }
}

/// The number of a plate's tile id: `board-12`
fn plate(id: &str) -> Option<&str> {
    id.strip_prefix("board-")
        .filter(|n| !n.is_empty() && n.chars().all(|c| c.is_ascii_digit()))
}

/// The kind of a tile by its id
fn kind_of(id: &str) -> Option<&'static Kind> {
    let name = if plate(id).is_some() { PLATE } else { id };
    KINDS
        .iter()
        .find(|k| k.id == name && (name != PLATE || plate(id).is_some()))
}

/// Where Aperture keeps its figures (ApModel.qml): { sheet, tiles: { id: {x, y, w, h} }, hidden }
fn grid_file() -> PathBuf {
    let base = env::var("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|_| PathBuf::from(env::var("HOME").unwrap_or_default()).join(".config"));
    base.join(config::id()).join("aperture-grid.json")
}

/// The grid as the shell wrote it. The shell writes one as soon as it runs, with the number of its
/// sheet; a file made up here would lack that number, and the shell would throw its places away.
fn read_grid(path: &Path) -> Result<Value, String> {
    let mut grid: Value = fs::read_to_string(path)
        .ok()
        .and_then(|t| serde_json::from_str(&t).ok())
        .filter(|g: &Value| g["sheet"].is_number())
        .ok_or("Aperture has not laid out its sheet yet; it does when Strix starts")?;
    if !grid["tiles"].is_object() {
        grid["tiles"] = json!({});
    }
    if !grid["hidden"].is_array() {
        grid["hidden"] = json!([]);
    }
    Ok(grid)
}

/// Written beside and moved over, so the shell never reads half a file
fn write_whole(path: &Path, text: &str) -> std::io::Result<()> {
    if let Some(dir) = path.parent() {
        fs::create_dir_all(dir)?;
    }
    let tmp = path.with_extension("json.tmp");
    fs::write(&tmp, text)?;
    fs::rename(&tmp, path)
}

/// The tiles as they stand, and what each may be
pub fn tiles() -> Result<String, String> {
    Ok(told(&read_grid(&grid_file())?).to_string())
}

fn told(grid: &Value) -> Value {
    let limits: Map<String, Value> = KINDS
        .iter()
        .map(|k| {
            let id = if k.id == PLATE { "board-*" } else { k.id };
            (id.to_string(), json!(k.limits()))
        })
        .collect();
    let taken: Vec<String> = TAKEN
        .iter()
        .map(|(_, who, [x, y, w, h])| format!("{who} at x {x}, y {y}, {w} by {h}"))
        .collect();
    json!({
        "columns": COLUMNS,
        "rows": ROWS,
        "tiles": grid["tiles"],
        "hidden": grid["hidden"],
        "limits": limits,
        "note": format!(
            "x and w count columns, y and h rows, from the upper left. These cells are taken: {}. \
             The building stands in columns 3 to 8, and a tile there makes it smaller. Aperture \
             moves a tile to the nearest free place when something stands where it should go.",
            taken.join("; ")
        ),
    })
}

/// One tile moved, sized, hidden or shown; Aperture sees the file change and makes room
pub fn arrange(input: &Value) -> Result<String, String> {
    arrange_in(&grid_file(), input)
}

fn arrange_in(path: &Path, input: &Value) -> Result<String, String> {
    let id = input["tile"].as_str().unwrap_or("");
    let kind = kind_of(id).ok_or_else(|| {
        format!(
            "no tile \"{id}\"; there are todos, today, system, facility, staff and board-<plate id>"
        )
    })?;
    let hide = input["hidden"].as_bool();
    if hide == Some(true) && kind.id == PLATE {
        return Err("a plate is not hidden but taken off, with board_remove".into());
    }
    let asked = |k: &str| input[k].as_i64();
    let placed = ["x", "y", "w", "h"].iter().any(|k| asked(k).is_some());
    if !placed && hide.is_none() {
        return Err("nothing to arrange: give x, y, w, h or hidden".into());
    }

    let mut grid = read_grid(path)?;
    let mut said = vec![];
    if placed {
        let before = grid["tiles"][id].clone();
        // What is not asked for stays as it stands
        let wanted = |k: &str| {
            asked(k).or(before[k].as_i64()).ok_or(format!(
                "{id} has no place yet; give x, y, w and h, or let Aperture place it"
            ))
        };
        let w = wanted("w")?.clamp(kind.least.0, kind.most.0);
        let h = wanted("h")?.clamp(kind.least.1, kind.most.1);
        let x = wanted("x")?.clamp(0, COLUMNS - w);
        let y = wanted("y")?.clamp(0, ROWS - h);
        grid["tiles"][id] = json!({ "x": x, "y": y, "w": w, "h": h });
        said.push(format!("{id} goes to x {x}, y {y}, {w} wide and {h} high"));
        if let Some(what) = on_top_of(x, y, w, h) {
            said.push(format!(
                "that is {what}, so Aperture takes the nearest free place"
            ));
        }
        let cut = |k: &str, is: i64| asked(k).is_some_and(|a| a != is);
        if cut("w", w) || cut("h", h) {
            said.push(format!("it may be {}", kind.limits()));
        }
    }
    if let Some(hide) = hide {
        let mut hidden: Vec<Value> = grid["hidden"].as_array().cloned().unwrap_or_default();
        hidden.retain(|h| h != id);
        if hide {
            hidden.push(json!(id));
        }
        grid["hidden"] = Value::Array(hidden);
        said.push(format!("{id} is {}", if hide { "hidden" } else { "shown" }));
    }
    // Aperture applies it as if Livio had dragged it: this mark tells it which one
    grid["moved"] = json!(id);
    let text = serde_json::to_string_pretty(&grid).map_err(|e| e.to_string())? + "\n";
    write_whole(path, &text).map_err(|e| format!("cannot write the grid: {e}"))?;
    Ok(said.join("; "))
}

/// Where the shell looks for what the stage of Aperture is to play (Aperture.qml)
fn stage_file() -> Option<PathBuf> {
    env::var("XDG_RUNTIME_DIR").ok().map(|d| {
        PathBuf::from(d)
            .join(config::id())
            .join("aperture-stage.json")
    })
}

/// What GLaDOS wants to show, as the scenes the director of the service picked for it
/// (`cues`): the shell sees the file change and plays them (ApStage.qml). Every list has an id, so
/// one that was played is not played again.
pub fn show(input: &Value) -> Result<String, String> {
    let path = stage_file().ok_or("no session to show it in")?;
    show_to(&path, input)
}

fn show_to(path: &Path, input: &Value) -> Result<String, String> {
    // The stage leaves out what it does not know without a word: GLaDOS is not told that
    // something is shown which is not
    let cues: Vec<&Value> = input["cues"]
        .as_array()
        .into_iter()
        .flatten()
        .filter(|c| c["scene"].as_str().is_some_and(|s| SCENES.contains(&s)))
        .take(MOST_CUES)
        .collect();
    if cues.is_empty() {
        return Err("the stage has nothing to show for this; say it in your answer instead".into());
    }
    let at = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0);
    let body = json!({ "id": at.to_string(), "at": at, "cues": cues });
    write_whole(path, &(body.to_string() + "\n"))
        .map_err(|e| format!("cannot write the cues: {e}"))?;
    // GLaDOS reads this before she answers. The scenes come from the director of her service, so
    // she has not seen them: with them she knows what he has been told, and what is missing.
    Ok(format!(
        "Aperture plays this: {}. Livio sees and hears it: in your answer add only what is not on it.",
        json!(cues)
    ))
}

#[cfg(test)]
mod contract;

#[cfg(test)]
mod tests {
    use super::*;

    /// A grid file as the shell leaves it
    fn grid_in(name: &str, grid: &Value) -> PathBuf {
        let path = env::temp_dir().join(format!("aperture-{name}-{}.json", std::process::id()));
        fs::write(&path, grid.to_string()).unwrap();
        path
    }

    fn laid_out() -> Value {
        json!({ "sheet": 6, "tiles": { "todos": { "x": 0, "y": 4, "w": 3, "h": 4 } }, "hidden": ["staff"] })
    }

    #[test]
    fn tiles_go_by_their_ids() {
        assert_eq!(kind_of("todos").map(|k| k.id), Some("todos"));
        assert_eq!(kind_of("board-12").map(|k| k.id), Some("board"));
        for wrong in ["board-", "board", "board-1x", "../x", ""] {
            assert!(kind_of(wrong).is_none(), "{wrong}");
        }
    }

    #[test]
    fn glados_is_told_the_limits_the_sheet_keeps() {
        let told = told(&laid_out());
        assert_eq!(told["limits"]["todos"], "w 3-6, h 2-8");
        assert_eq!(told["limits"]["system"], "w 3-6, h 2-4");
        assert_eq!(told["limits"]["facility"], "w 3-12, h 1-8");
        assert_eq!(told["limits"]["board-*"], "w 3-8, h 2-8");
        assert_eq!((&told["columns"], &told["rows"]), (&json!(12), &json!(8)));
        let note = told["note"].as_str().unwrap();
        assert!(note.contains("the title at x 9, y 7, 3 by 1"), "{note}");
    }

    #[test]
    fn a_tile_stays_inside_its_limits_and_the_sheet() {
        let path = grid_in("limits", &laid_out());
        let said =
            arrange_in(&path, &json!({ "tile": "todos", "x": 11, "y": 40, "w": 9 })).unwrap();
        assert_eq!(
            said,
            "todos goes to x 6, y 4, 6 wide and 4 high; that is the title, so Aperture takes the \
             nearest free place; it may be w 3-6, h 2-8"
        );
        let grid = read_grid(&path).unwrap();
        assert_eq!(grid["sheet"], 6, "else the shell throws the places away");
        assert_eq!(grid["moved"], "todos");
        // Only what changes is asked for: the rest stays as it stands
        arrange_in(&path, &json!({ "tile": "todos", "x": 0 })).unwrap();
        assert_eq!(
            read_grid(&path).unwrap()["tiles"]["todos"],
            json!({ "x": 0, "y": 4, "w": 6, "h": 4 })
        );
        fs::remove_file(&path).unwrap();
    }

    #[test]
    fn a_tile_on_what_hangs_there_is_told_so() {
        let path = grid_in("taken", &laid_out());
        let to = |x: i64, y: i64| {
            arrange_in(
                &path,
                &json!({ "tile": "todos", "x": x, "y": y, "w": 3, "h": 2 }),
            )
            .unwrap()
        };
        assert!(to(0, 0).contains("that is your own place"));
        assert!(to(9, 6).contains("that is the title"));
        // Beside them, edge to edge
        for (x, y) in [(3, 0), (0, 4), (9, 1), (9, 5), (6, 2)] {
            assert!(!to(x, y).contains("that is"), "{x}, {y}");
        }
        fs::remove_file(&path).unwrap();
    }

    #[test]
    fn a_tile_brought_back_goes_where_the_sheet_puts_it() {
        let path = grid_in("back", &laid_out());
        let said = arrange_in(&path, &json!({ "tile": "staff", "hidden": false })).unwrap();
        assert_eq!(said, "staff is shown");
        let grid = read_grid(&path).unwrap();
        assert_eq!(grid["hidden"], json!([]));
        // No made-up place in the corner where GLaDOS hangs: without one the sheet finds its own
        assert!(grid["tiles"]["staff"].is_null());
        fs::remove_file(&path).unwrap();
    }

    #[test]
    fn a_sheet_that_is_not_laid_out_is_left_alone() {
        let path = grid_in("none", &json!({ "tiles": {}, "hidden": [] }));
        let todos = json!({ "tile": "todos", "x": 1 });
        assert!(arrange_in(&path, &todos).is_err());
        fs::write(&path, "{ half a fi").unwrap();
        assert!(arrange_in(&path, &todos).is_err());
        assert_eq!(fs::read_to_string(&path).unwrap(), "{ half a fi");
        fs::remove_file(&path).unwrap();
        assert!(arrange_in(&path, &todos).is_err());
        assert!(!path.exists());
    }

    #[test]
    fn what_cannot_be_arranged_is_said() {
        let path = grid_in("wrong", &laid_out());
        for (input, why) in [
            (json!({ "tile": "bar", "x": 1 }), "no tile \"bar\""),
            (json!({ "tile": "todos" }), "nothing to arrange"),
            (json!({ "tile": "board-3", "hidden": true }), "board_remove"),
            (json!({ "tile": "board-3", "w": 4 }), "no place yet"),
        ] {
            let said = arrange_in(&path, &input).unwrap_err();
            assert!(said.contains(why), "{said}");
        }
        assert_eq!(read_grid(&path).unwrap(), laid_out());
        fs::remove_file(&path).unwrap();
    }

    #[test]
    fn nothing_to_show_is_an_error() {
        let path = env::temp_dir().join(format!("stage-none-{}.json", std::process::id()));
        for input in [
            json!({ "show": "words only" }),
            json!({ "cues": [] }),
            json!({ "cues": "none" }),
            json!({ "cues": [{ "scene": "dance" }, "say", null] }),
        ] {
            assert!(show_to(&path, &input).is_err(), "{input}");
        }
        assert!(!path.exists());
    }

    #[test]
    fn the_cues_reach_the_file_the_shell_reads() {
        let dir = env::temp_dir().join(format!("stage-{}", std::process::id()));
        let path = dir.join("aperture-stage.json");
        let input = json!({ "show": "tell him", "cues": [
            { "scene": "say", "who": "glados", "text": "DEG-CI-01 is down." },
            { "scene": "focus", "machine": "DEG-CI-01" },
            { "scene": "dance" },
        ] });
        let said = show_to(&path, &input).unwrap();
        assert!(
            said.contains("DEG-CI-01 is down.") && !said.contains("dance"),
            "{said}"
        );
        let read: Value = serde_json::from_str(&fs::read_to_string(&path).unwrap()).unwrap();
        assert_eq!(read["cues"].as_array().unwrap().len(), 2);
        assert_eq!(read["cues"][1], input["cues"][1]);
        assert!(read["id"].as_str().is_some_and(|id| !id.is_empty()));
        assert!(read["at"].as_u64().is_some());
        assert!(!dir.join("aperture-stage.json.tmp").exists());
        // Never more than the stage takes at once
        let many: Vec<Value> = (0..20).map(|_| json!({ "scene": "wait" })).collect();
        show_to(&path, &json!({ "cues": many })).unwrap();
        let read: Value = serde_json::from_str(&fs::read_to_string(&path).unwrap()).unwrap();
        assert_eq!(read["cues"].as_array().unwrap().len(), MOST_CUES);
        fs::remove_dir_all(&dir).unwrap();
    }
}
