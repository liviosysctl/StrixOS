//! Tries the borrowed pointer by hand, in the rig: click X Y
#[path = "../src/pointer.rs"]
#[allow(dead_code)]
mod pointer;
use pointer::*;
fn hypr(what: &str) -> String {
    let o = std::process::Command::new("hyprctl").args(["-j", what]).output().expect("hyprctl");
    String::from_utf8_lossy(&o.stdout).into_owned()
}
fn main() {
    let n: Vec<i64> = std::env::args().skip(1).filter_map(|a| a.parse().ok()).collect();
    let m: serde_json::Value = serde_json::from_str(&hypr("monitors")).expect("monitors");
    let all: Vec<_> = m.as_array().expect("list").iter().map(|m| (m["x"].as_i64().unwrap(), m["y"].as_i64().unwrap(), m["width"].as_i64().unwrap(), m["height"].as_i64().unwrap())).collect();
    let at = || serde_json::from_str::<serde_json::Value>(&hypr("cursorpos")).ok().and_then(|p| Some((p["x"].as_i64()?, p["y"].as_i64()?)));
    println!("before {:?}", at());
    let stroke = match n.len() { 4 => Stroke::Drag { to: (n[2], n[3]) }, 3 => Stroke::Scroll { down: n[2] as i32, right: 0 }, _ => Stroke::Click { button: Button::Left, times: 1 } };
    println!("{:?}", act(Room::around(&all).expect("a screen"), (n[0], n[1]), stroke, at, || false));
    println!("after {:?}", at());
}
