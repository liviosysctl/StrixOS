//! `<id>-battery limit [on|off]`: the charge limit of the laptop's battery, through UPower. With
//! it on, the battery stops charging at its end threshold (80 % unless the hardware database of
//! UPower knows better) and starts again below its start threshold: a battery that sits on the
//! cable all day lasts years longer. Without an argument it prints what is there as JSON for
//! Settings › Power: { "supported", "on", "start", "end" }; supported is false where the
//! firmware has no limit. The active user may switch it (polkit of UPower).

use crate::{Call, usage};
use dbus::arg::RefArg;
use dbus::blocking::stdintf::org_freedesktop_dbus::Properties;
use dbus::blocking::{Connection, Proxy};
use serde_json::{Value, json};
use std::process::ExitCode;
use std::time::Duration;

const UPOWER: &str = "org.freedesktop.UPower";
const DEVICE: &str = "org.freedesktop.UPower.Device";
/// UPower's device kind of a battery
const BATTERY: u32 = 2;

fn upower<'a>(bus: &'a Connection, path: dbus::Path<'a>) -> Proxy<'a, &'a Connection> {
    bus.with_proxy(UPOWER, path, Duration::from_secs(5))
}

/// The laptop's own battery: the first device that is a battery and powers the machine
fn battery(bus: &Connection) -> Option<dbus::Path<'static>> {
    let (devices,): (Vec<dbus::Path<'static>>,) = upower(bus, "/org/freedesktop/UPower".into())
        .method_call(UPOWER, "EnumerateDevices", ())
        .ok()?;
    devices.into_iter().find(|path| {
        let device = upower(bus, path.clone());
        let kind: Option<u32> = device.get(DEVICE, "Type").ok();
        let supply: Option<bool> = device.get(DEVICE, "PowerSupply").ok();
        kind == Some(BATTERY) && supply == Some(true)
    })
}

fn state(bus: &Connection) -> Value {
    let Some(path) = battery(bus) else {
        return json!({ "supported": false, "on": false });
    };
    let device = upower(bus, path);
    let all = device.get_all(DEVICE).unwrap_or_default();
    let flag = |name: &str| {
        all.get(name)
            .and_then(|v| v.as_i64())
            .is_some_and(|n| n != 0)
    };
    let number = |name: &str| all.get(name).and_then(|v| v.as_u64()).filter(|n| *n <= 100);
    json!({
        "supported": flag("ChargeThresholdSupported"),
        "on": flag("ChargeThresholdEnabled"),
        "start": number("ChargeStartThreshold"),
        "end": number("ChargeEndThreshold"),
    })
}

pub fn run(call: &Call, args: &[String]) -> Result<ExitCode, String> {
    let words: Vec<&str> = args.iter().map(String::as_str).collect();
    let bus = Connection::new_system().map_err(|e| format!("system bus: {e}"))?;
    match words.as_slice() {
        ["limit"] => {
            println!("{}", state(&bus));
            Ok(ExitCode::SUCCESS)
        }
        ["limit", choice @ ("on" | "off")] => {
            let path = battery(&bus).ok_or("this machine has no battery")?;
            upower(&bus, path)
                .method_call::<(), _, _, _>(DEVICE, "EnableChargeThreshold", (*choice == "on",))
                .map_err(|e| format!("UPower: {e}"))?;
            println!("{}", state(&bus));
            Ok(ExitCode::SUCCESS)
        }
        _ => Ok(usage(call, "limit [on|off]")),
    }
}
