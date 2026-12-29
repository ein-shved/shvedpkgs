use std::ffi::CStr;
use std::io::{self, Write};
use std::thread;
use std::time::Duration;

use anyhow::{ensure, Result};
use gtk::glib::DateTime;
use regex::Regex;

fn locale_pattern(item: libc::nl_item) -> Result<String> {
    // SAFETY: nl_langinfo returns a NUL-terminated string for these format
    // items. Copy it before any other locale function can replace it.
    let pattern = unsafe { CStr::from_ptr(libc::nl_langinfo(item)) };
    Ok(pattern.to_str()?.to_owned())
}

pub fn date_pattern() -> Result<String> {
    locale_pattern(libc::D_FMT)
}

fn compact_format(date: &str, time: &str, am_pm: &str) -> String {
    let date = date.replace("%Y", "%y");
    let time = time.replace("%T", "%R").replace("%r", am_pm);
    // Preserve local separators, hour cycle and day periods while dropping
    // seconds (including unit suffixes) and time zone names.
    let extra = Regex::new(r"[:. ]?%O?S\w*|%[zZ]").unwrap();
    let time = extra.replace_all(&time, "");
    format!("{date} {}", time.trim())
}

pub fn run() -> Result<()> {
    // SAFETY: the clock is single-threaded and never starts GTK. An empty
    // locale name selects LC_ALL, LC_TIME or LANG in the standard order.
    let locale = unsafe { libc::setlocale(libc::LC_TIME, c"".as_ptr()) };
    ensure!(!locale.is_null(), "Cannot load the configured time locale");
    let format = compact_format(
        &date_pattern()?,
        &locale_pattern(libc::T_FMT)?,
        &locale_pattern(libc::T_FMT_AMPM)?,
    );
    let mut output = io::stdout().lock();
    loop {
        let now = DateTime::now_local()?;
        writeln!(output, "{}", now.format(&format)?)?;
        output.flush()?;
        thread::sleep(Duration::from_secs_f64(60.0 - now.seconds()));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn compact_clock_preserves_regional_formats() {
        let now = DateTime::from_local(2026, 12, 28, 17, 43, 15.0).unwrap();
        for (date, time, expected) in [
            ("%d.%m.%Y", "%T", "28.12.26 17:43"),
            ("%m/%d/%Y", "%r", "12/28/26 05:43 PM"),
            ("%d/%m/%y", "%H:%M:%S", "28/12/26 17:43"),
            ("%Y年%m月%d日", "%H時%M分%S秒", "26年12月28日 17時43分"),
        ] {
            let pattern = compact_format(date, time, "%I:%M:%S %p");
            assert_eq!(now.format(&pattern).unwrap().as_str(), expected);
        }
    }
}
