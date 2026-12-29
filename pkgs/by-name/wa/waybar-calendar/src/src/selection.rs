use std::ffi::CString;
use std::mem::MaybeUninit;

use gtk::glib::{self, Date, DateTime};

#[derive(Debug, PartialEq, Eq)]
pub enum Target {
    Year(i32),
    Date(DateTime),
}

pub fn parse(input: &str, format: &str) -> Option<Target> {
    let input = input.trim();
    if input.bytes().all(|b| b.is_ascii_digit()) {
        let year = input.parse().ok()?;
        return (1..=9999).contains(&year).then_some(Target::Year(year));
    }

    let input = CString::new(input).ok()?;
    // Try %y first because %Y also accepts one or two digits literally.
    for pattern in [format.replace("%Y", "%y"), format.replace("%y", "%Y")] {
        let pattern = CString::new(pattern).ok()?;
        let mut tm = MaybeUninit::<libc::tm>::zeroed();
        // SAFETY: both strings are NUL-terminated, tm is initialized to zero,
        // and a successful strptime returns a pointer into input.
        let tm = unsafe {
            let rest = libc::strptime(input.as_ptr(), pattern.as_ptr(), tm.as_mut_ptr());
            if rest.is_null() || *rest != 0 {
                continue;
            }
            tm.assume_init()
        };
        // strptime permits impossible combinations such as 31 February.
        let date =
            DateTime::from_utc(tm.tm_year + 1900, tm.tm_mon + 1, tm.tm_mday, 0, 0, 0.0).ok()?;
        return Some(Target::Date(date));
    }
    None
}

pub struct Selection {
    anchor: DateTime,
    end: DateTime,
}

impl Selection {
    pub fn new(date: DateTime) -> Self {
        Self {
            anchor: date.clone(),
            end: date,
        }
    }

    pub fn extend(&mut self, date: DateTime) {
        self.end = date;
    }

    fn bounds(&self) -> (&DateTime, &DateTime) {
        ((&self.anchor).min(&self.end), (&self.anchor).max(&self.end))
    }

    pub fn marked_days(&self, year: i32, month: i32) -> impl Iterator<Item = u32> {
        let (start, end) = self.bounds();
        let dates = start.ymd()..=end.ymd();
        // SAFETY: months are one-based here, matching GLib's GDateMonth.
        let name = unsafe { glib::translate::from_glib(month) };
        let count = Date::days_in_month(name, year as u16);
        (1..=count)
            .filter(move |&day| dates.contains(&(year, month, i32::from(day))))
            .map(u32::from)
    }

    pub fn summary(&self, format: &str) -> String {
        let (start, end) = self.bounds();
        let text = |date: &DateTime| date.format(format).unwrap_or_default();
        if start == end {
            text(start).to_string()
        } else {
            format!("{} – {}", text(start), text(end))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn accepts_year_or_complete_local_dates_and_rejects_invalid_input() {
        let ru = "%d.%m.%Y";
        assert_eq!(parse(" 2030 ", ru), Some(Target::Year(2030)));
        let leap = DateTime::from_utc(2024, 2, 29, 0, 0, 0.0).unwrap();
        for (text, format) in [
            ("29.02.24", ru),
            ("29.02.2024", ru),
            ("02/29/2024", "%m/%d/%y"),
        ] {
            assert_eq!(parse(text, format), Some(Target::Date(leap.clone())));
        }
        for text in [
            "",
            "0",
            "10000",
            "29.02.25",
            "31.02.2024",
            "12.03.24x",
            "02/29/2024",
        ] {
            assert_eq!(parse(text, ru), None, "{text}");
        }
    }

    #[test]
    fn range_includes_both_ends_and_preserves_its_anchor() {
        let date = |year, month, day| DateTime::from_utc(year, month, day, 0, 0, 0.0).unwrap();
        let mut selection = Selection::new(date(2027, 1, 2));
        assert_eq!(selection.summary("%d.%m.%Y"), "02.01.2027");
        selection.extend(date(2026, 12, 31));
        assert_eq!(selection.summary("%d.%m.%Y"), "31.12.2026 – 02.01.2027");
        assert!(selection.marked_days(2026, 12).eq([31]));
        assert!(selection.marked_days(2027, 1).eq([1, 2]));
        selection.extend(date(2027, 1, 4));
        assert!(selection.marked_days(2027, 1).eq([2, 3, 4]));
    }

    #[test]
    fn ranges_only_mark_days_in_the_displayed_month() {
        let date = |year, month, day| DateTime::from_utc(year, month, day, 0, 0, 0.0).unwrap();
        let mut selection = Selection::new(date(2024, 1, 31));
        selection.extend(date(2025, 12, 1));
        assert!(selection.marked_days(2024, 2).eq(1..=29));
        assert!(selection.marked_days(2025, 2).eq(1..=28));
        assert!(selection.marked_days(2025, 11).eq(1..=30));
        assert!(selection.marked_days(2025, 12).eq([1]));
    }
}
