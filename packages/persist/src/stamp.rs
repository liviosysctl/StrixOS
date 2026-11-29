//! Names of kept roots: the time of the boot that set them aside, in UTC, as
//! `YYYY-MM-DD_HH-MM-SS`, so they sort by age and say when they were in use.

const DAY: u64 = 86_400;

/// Seconds since 1970 to `YYYY-MM-DD_HH-MM-SS`
pub fn format(secs: u64) -> String {
    let (y, m, d) = civil_from_days((secs / DAY) as i64);
    let rest = secs % DAY;
    format!(
        "{y:04}-{m:02}-{d:02}_{:02}-{:02}-{:02}",
        rest / 3600,
        rest % 3600 / 60,
        rest % 60
    )
}

/// The time at the start of a name; None when the name does not start with one. A suffix after
/// the time (two boots in one second) is allowed.
pub fn parse(name: &str) -> Option<u64> {
    let (date, time) = name.get(..19)?.split_once('_')?;
    let mut date = date.splitn(3, '-').map(str::parse::<i64>);
    let (y, m, d) = (date.next()?.ok()?, date.next()?.ok()?, date.next()?.ok()?);
    let mut time = time.splitn(3, '-').map(str::parse::<u64>);
    let (h, min, s) = (time.next()?.ok()?, time.next()?.ok()?, time.next()?.ok()?);
    if !(1..=12).contains(&m) || !(1..=31).contains(&d) || h > 23 || min > 59 || s > 59 {
        return None;
    }
    let days = u64::try_from(days_from_civil(y, m, d)).ok()?;
    Some(days * DAY + h * 3600 + min * 60 + s)
}

/// Year, month and day of a day counted from 1970-01-01 (Howard Hinnant's algorithm)
fn civil_from_days(z: i64) -> (i64, i64, i64) {
    let z = z + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097);
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let y = yoe + era * 400 + i64::from(m <= 2);
    (y, m, d)
}

/// The day counted from 1970-01-01 of a date
fn days_from_civil(y: i64, m: i64, d: i64) -> i64 {
    let y = if m <= 2 { y - 1 } else { y };
    let era = y.div_euclid(400);
    let yoe = y.rem_euclid(400);
    let mp = if m > 2 { m - 3 } else { m + 9 };
    let doy = (153 * mp + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146_097 + doe - 719_468
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn formats_known_times() {
        assert_eq!(format(0), "1970-01-01_00-00-00");
        assert_eq!(format(951_782_400), "2000-02-29_00-00-00");
        assert_eq!(format(1_795_988_707), "2026-11-29_21-45-07");
    }

    #[test]
    fn parses_what_it_formats() {
        for secs in [0, 951_782_400, 1_795_988_707, 4_102_444_799] {
            assert_eq!(parse(&format(secs)), Some(secs));
        }
    }

    #[test]
    fn parses_a_name_with_a_suffix() {
        assert_eq!(parse("2026-11-29_21-45-07-2"), Some(1_795_988_707));
    }

    #[test]
    fn refuses_what_is_no_time() {
        for name in [
            "",
            "notes",
            "2026-13-01_00-00-00",
            "2026-11-29_24-00-00",
            "2026-11-29 21-45-07",
        ] {
            assert_eq!(parse(name), None, "{name}");
        }
    }
}
