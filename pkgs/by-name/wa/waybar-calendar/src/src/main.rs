mod calendar;
mod clock;
mod selection;

use anyhow::Result;
use clap::Parser;

#[derive(Debug, PartialEq, Eq, Parser)]
#[command(version, about = "Display a localized Waybar clock or calendar")]
enum Mode {
    /// Print the date and time once per minute.
    Clock,

    /// Show three months below the bar.
    Popup {
        /// Height of the bar in pixels.
        bar_height: u16,
    },

    /// Open a calendar window with year navigation.
    Year,
}

fn main() -> Result<()> {
    match Mode::parse() {
        Mode::Clock => clock::run(),
        Mode::Popup { .. } | Mode::Year => calendar::run(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use clap::error::ErrorKind;

    #[test]
    fn accepts_the_three_waybar_actions() {
        let parse = |args: &[&str]| Mode::try_parse_from(args).unwrap();
        assert_eq!(parse(&["waybar-calendar", "clock"]), Mode::Clock);
        assert_eq!(parse(&["waybar-calendar", "year"]), Mode::Year);
        assert_eq!(
            parse(&["waybar-calendar", "popup", "36"]),
            Mode::Popup { bar_height: 36 }
        );
    }

    #[test]
    fn requires_exactly_one_mode_and_a_valid_popup_height() {
        for args in [
            "",
            "clock year",
            "popup 36 year",
            "popup",
            "popup -1",
            "popup 65536",
            "popup tall",
            "--clock",
            "--popup 36",
            "--year",
        ] {
            let argv = std::iter::once("waybar-calendar").chain(args.split_whitespace());
            assert!(Mode::try_parse_from(argv).is_err(), "{args}");
        }
        let help = Mode::try_parse_from(["waybar-calendar", "--help"]).unwrap_err();
        assert_eq!(help.kind(), ErrorKind::DisplayHelp);
    }
}
