//! What the stand-in knows: data.json. Times in it are minutes ago, so that it always looks like
//! today.

use serde_json::Value;
use std::time::{SystemTime, UNIX_EPOCH};

pub struct House {
    pub messages: Value,
    pub items: Value,
    pub machines: Value,
}

impl House {
    pub fn new() -> Self {
        let mut data: Value = serde_json::from_str(include_str!("data.json")).expect("data.json");
        Self {
            messages: data["messages"].take(),
            items: data["items"].take(),
            machines: data["machines"].take(),
        }
    }
}

/// So many minutes ago, as RFC 3339
pub fn ago(minutes: i64) -> String {
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_secs() as i64);
    let at = now - minutes * 60;
    let (days, rest) = (at.div_euclid(86400), at.rem_euclid(86400));
    // The day of the civil calendar (Howard Hinnant's days_from_civil, backwards)
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097);
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let month = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = yoe + era * 400 + i64::from(month <= 2);
    format!(
        "{year:04}-{month:02}-{:02}T{:02}:{:02}:{:02}Z",
        doy - (153 * mp + 2) / 5 + 1,
        rest / 3600,
        rest % 3600 / 60,
        rest % 60
    )
}
