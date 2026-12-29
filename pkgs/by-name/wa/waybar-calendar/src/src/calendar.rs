use std::cell::{Cell, RefCell};
use std::rc::Rc;

use anyhow::{bail, ensure, Result};
use clap::Parser;
use gtk::glib::{self, DateTime, Propagation};
use gtk::prelude::*;
use gtk::{
    gdk, gio, Align, Application, Button, Calendar, CalendarDisplayOptions, Entry, Grid, HeaderBar,
    IconSize, Label, Orientation, Window, WindowType,
};
use gtk_layer_shell::{Edge, KeyboardMode, Layer, LayerShell};

use crate::selection::{self, Selection, Target};
use crate::{clock, Mode};

struct Month {
    year: u32,
    // GTK numbers months from zero and uses day zero to clear the selection.
    index: u32,
    selected_day: u32,
}

fn months(today: &DateTime, year: Option<i32>) -> impl Iterator<Item = Month> {
    let current = today.year() * 12 + today.month() - 1;
    let day = today.day_of_month() as u32;
    let range = match year {
        Some(year) => year * 12..(year + 1) * 12,
        None => current - 1..current + 2,
    };
    range.map(move |month| Month {
        year: (month / 12) as u32,
        index: (month % 12) as u32,
        selected_day: if month == current { day } else { 0 },
    })
}

fn month_heading(month: i32, name: &str) -> String {
    let mut chars = name.chars();
    let Some(first) = chars.next() else {
        return format!("{month:02}");
    };
    format!("{month:02} {}{}", first.to_uppercase(), chars.as_str())
}

fn calendars(grid: &Grid, year: Option<i32>) -> Result<Vec<Calendar>> {
    let style = gtk::CssProvider::new();
    style.load_from_data(
        b"
        calendar { padding: 2px; background-color: @theme_bg_color; }
        .year-view calendar:active { color: #326600; }
        .year-view.dark calendar:active:not(:selected) { color: #9eff64; }
        calendar:selected { background: #fcd34d; color: #171717; }
        .year-view calendar:selected { color: black; }
    ",
    )?;
    grid.set_column_homogeneous(true);
    grid.set_row_homogeneous(true);
    let (columns, rows) = if year.is_some() { (4, 3) } else { (3, 1) };
    let mut widgets = Vec::new();
    for i in 0..columns * rows {
        let calendar = Calendar::new();
        calendar
            .style_context()
            .add_provider(&style, gtk::STYLE_PROVIDER_PRIORITY_APPLICATION);
        calendar.set_can_focus(false);
        calendar.connect_scroll_event(|_, _| Propagation::Stop);
        if let Some(year) = year {
            calendar.set_display_options(CalendarDisplayOptions::SHOW_DAY_NAMES);
            let first = DateTime::from_utc(year, i + 1, 1, 0, 0, 0.0)?;
            // %OB requests the standalone form of the month name.
            let heading = month_heading(i + 1, &first.format("%OB")?);
            let month = gtk::Box::new(Orientation::Vertical, 2);
            month.pack_start(&Label::new(Some(&heading)), false, false, 0);
            month.pack_start(&calendar, true, true, 0);
            grid.attach(&month, i % columns, i / columns, 1, 1);
        } else {
            calendar.set_display_options(
                CalendarDisplayOptions::SHOW_HEADING
                    | CalendarDisplayOptions::SHOW_DAY_NAMES
                    | CalendarDisplayOptions::NO_MONTH_CHANGE,
            );
            grid.attach(&calendar, i % columns, i / columns, 1, 1);
        }
        widgets.push(calendar);
    }
    Ok(widgets)
}

fn display(calendars: &[Calendar], today: &DateTime, year: Option<i32>) {
    for (calendar, month) in calendars.iter().zip(months(today, year)) {
        // Clear the old selection before moving to a potentially shorter month.
        calendar.select_day(0);
        calendar.select_month(month.index, month.year);
        calendar.select_day(month.selected_day);
    }
}

fn popup(window: &Window, grid: &Grid, height: u16) -> Result<()> {
    window.init_layer_shell();
    window.set_layer(Layer::Overlay);
    window.set_keyboard_mode(KeyboardMode::Exclusive);
    // Let Waybar receive both clock buttons even while the popup is open.
    window.set_exclusive_zone(-1);
    window.set_layer_shell_margin(Edge::Top, i32::from(height));
    for edge in [Edge::Top, Edge::Right, Edge::Bottom, Edge::Left] {
        window.set_anchor(edge, true);
    }
    let visual = WidgetExt::screen(window).and_then(|screen| screen.rgba_visual());
    window.set_visual(visual.as_ref());
    window.set_app_paintable(true);
    window.add_events(gdk::EventMask::BUTTON_PRESS_MASK);
    window.connect_button_press_event(|window, _| {
        window.close();
        Propagation::Stop
    });
    window.connect_focus_out_event(|window, _| {
        window.close();
        Propagation::Proceed
    });
    grid.set_halign(Align::End);
    grid.set_valign(Align::Start);
    grid.set_margin_top(6);
    grid.set_margin_end(8);
    let widgets = calendars(grid, None)?;
    for calendar in &widgets {
        calendar.connect_button_press_event(|_, _| Propagation::Stop);
    }
    display(&widgets, &DateTime::now_local()?, None);
    window.add(grid);
    Ok(())
}

struct YearView {
    year: Cell<i32>,
    today: Cell<(i32, i32, i32)>,
    selection: RefCell<Option<Selection>>,
    format: String,
    header: HeaderBar,
    entry: Entry,
    previous: Button,
    next: Button,
    calendars: Vec<Calendar>,
    status: Label,
}

impl YearView {
    fn show(&self, year: i32) {
        let Ok(today) = DateTime::now_local() else {
            return;
        };
        self.year.set(year);
        self.today.set(today.ymd());
        self.header.set_title(Some(&year.to_string()));
        self.entry.set_text(&year.to_string());
        self.entry.style_context().remove_class("error");
        self.previous.set_sensitive(year > 1);
        self.next.set_sensitive(year < 9999);

        display(&self.calendars, &today, Some(year));
        let selection = self.selection.borrow();
        for calendar in &self.calendars {
            calendar.clear_marks();
            if let Some(range) = &*selection {
                for day in range.marked_days(year, calendar.month() + 1) {
                    calendar.mark_day(day);
                }
            }
        }
        if let Some(range) = &*selection {
            self.status.set_text(&range.summary(&self.format));
        } else {
            self.status
                .set_text("Click a date, then Shift+click another to select a range.");
        }
    }

    fn select_day(&self, calendar: &Calendar, event: &gdk::Event) {
        if let Ok(date) = DateTime::from_utc(
            calendar.year(),
            calendar.month() + 1,
            calendar.day(),
            0,
            0,
            0.0,
        ) {
            let extend = event
                .state()
                .is_some_and(|state| state.contains(gdk::ModifierType::SHIFT_MASK));
            self.select(date, extend);
        } else {
            self.show(self.year.get());
        }
    }

    fn select(&self, date: DateTime, extend: bool) {
        let year = date.year();
        {
            let mut selection = self.selection.borrow_mut();
            match selection.as_mut() {
                Some(range) if extend => range.extend(date),
                _ => *selection = Some(Selection::new(date)),
            }
        }
        self.show(year);
    }

    fn enter_date(&self) {
        match selection::parse(&self.entry.text(), &self.format) {
            Some(Target::Year(year)) => self.show(year),
            Some(Target::Date(date)) => self.select(date, false),
            None => {
                self.entry.style_context().add_class("error");
                let example = DateTime::now_local()
                    .and_then(|now| now.format(&self.format))
                    .unwrap_or_default();
                self.status.set_text(&format!(
                    "Invalid date. Enter a year or a date such as {example}."
                ));
                self.entry.select_region(0, -1);
            }
        }
    }
}

fn year_view(window: &Window, grid: &Grid) -> Result<()> {
    let header = HeaderBar::new();
    header.set_show_close_button(true);
    let entry = Entry::new();
    entry.set_width_chars(12);
    entry.set_xalign(0.5);
    entry.set_tooltip_text(Some("Enter a year or date and press Enter"));
    header.set_custom_title(Some(&entry));
    window.set_titlebar(Some(&header));
    let previous = Button::from_icon_name(Some("go-previous-symbolic"), IconSize::Button);
    let next = Button::from_icon_name(Some("go-next-symbolic"), IconSize::Button);
    let current = Button::from_icon_name(Some("go-home-symbolic"), IconSize::Button);
    current.set_tooltip_text(Some("Return to the current year"));
    header.pack_start(&previous);
    header.pack_end(&next);
    header.pack_end(&current);

    let style = grid.style_context();
    style.add_class("year-view");
    if style
        .lookup_color("theme_bg_color")
        .is_some_and(|bg| bg.red() + bg.green() + bg.blue() < 1.5)
    {
        style.add_class("dark");
    }
    grid.set_column_spacing(6);
    grid.set_row_spacing(6);
    grid.set_border_width(8);
    let content = gtk::Box::new(Orientation::Vertical, 0);
    let status = Label::new(None);
    status.set_margin_bottom(8);
    content.pack_start(grid, true, true, 0);
    content.pack_start(&status, false, false, 0);
    window.add(&content);

    let today = DateTime::now_local()?;
    let view = Rc::new(YearView {
        year: Cell::new(today.year()),
        today: Cell::new(today.ymd()),
        selection: RefCell::new(None),
        format: clock::date_pattern()?,
        header,
        entry,
        previous,
        next,
        status,
        calendars: calendars(grid, Some(today.year()))?,
    });
    for (button, offset) in [(&view.previous, -1), (&view.next, 1)] {
        button.connect_clicked(
            glib::clone!(@weak view => move |_| view.show(view.year.get() + offset)),
        );
    }
    current.connect_clicked(glib::clone!(@weak view => move |_| {
        if let Ok(today) = DateTime::now_local() {
            view.show(today.year());
        }
    }));
    view.entry
        .connect_activate(glib::clone!(@weak view => move |_| view.enter_date()));
    for calendar in &view.calendars {
        // Let GTK resolve adjacent-month cells during the click. It can emit
        // day-selected twice, so read the final date after its default handler.
        calendar.connect_button_press_event(|calendar, event| {
            if event.button() != 1 || event.event_type() != gdk::EventType::ButtonPress {
                return Propagation::Stop;
            }
            calendar.select_day(0);
            Propagation::Proceed
        });
        calendar.connect_event_after(glib::clone!(@weak view => move |calendar, event| {
            if event.event_type() == gdk::EventType::ButtonPress && event.button() == Some(1) {
                view.select_day(calendar, event);
            }
        }));
    }
    view.show(today.year());
    // Keep an open calendar current across midnight and suspend.
    let timer = glib::timeout_add_seconds_local(60, move || {
        if DateTime::now_local().is_ok_and(|now| now.ymd() != view.today.get()) {
            view.show(view.year.get());
        }
        glib::ControlFlow::Continue
    });
    let timer = Cell::new(Some(timer));
    window.connect_destroy(move |_| {
        if let Some(timer) = timer.take() {
            timer.remove();
        }
    });
    Ok(())
}

fn close_popup(app: &Application) -> bool {
    let Some(popup) = app.windows().into_iter().find(|w| w.is_layer_window()) else {
        return false;
    };
    popup.close();
    true
}

fn open(app: &Application, mode: Mode) -> Result<()> {
    if close_popup(app) && matches!(mode, Mode::Popup { .. }) {
        return Ok(());
    }
    if mode == Mode::Year {
        if let Some(year) = app.windows().into_iter().find(|w| !w.is_layer_window()) {
            year.present();
            return Ok(());
        }
    }
    let window = Window::new(WindowType::Toplevel);
    let grid = Grid::new();
    match mode {
        Mode::Popup { bar_height } => popup(&window, &grid, bar_height)?,
        Mode::Year => year_view(&window, &grid)?,
        Mode::Clock => bail!("The clock runs separately from the calendar windows"),
    }
    window.connect_key_press_event(|window, event| {
        if event.keyval() == gdk::keys::constants::Escape {
            window.close();
            Propagation::Stop
        } else {
            Propagation::Proceed
        }
    });
    app.add_window(&window);
    window.show_all();
    Ok(())
}

pub fn run() -> Result<()> {
    let app = Application::new(
        Some("org.shvedpkgs.WaybarCalendar"),
        gio::ApplicationFlags::HANDLES_COMMAND_LINE,
    );
    let dismiss = gio::SimpleAction::new("close-popup", None);
    dismiss.connect_activate(glib::clone!(@weak app => move |_, _| {
        close_popup(&app);
    }));
    app.add_action(&dismiss);
    app.connect_command_line(|app, command| {
        match Mode::try_parse_from(command.arguments())
            .map_err(anyhow::Error::from)
            .and_then(|mode| open(app, mode))
        {
            Ok(()) => 0,
            Err(error) => {
                eprintln!("waybar-calendar: {error:#}");
                1
            }
        }
    });
    ensure!(
        app.run() == glib::ExitCode::SUCCESS,
        "Cannot open the calendar"
    );
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn year_headings_number_and_capitalize_local_month_names() {
        assert_eq!(month_heading(1, "январь"), "01 Январь");
        assert_eq!(month_heading(2, "февраль"), "02 Февраль");
        assert_eq!(month_heading(10, "October"), "10 October");
        assert_eq!(month_heading(12, "декабрь"), "12 Декабрь");
    }

    #[test]
    fn popup_headings_cross_year_boundaries_in_both_directions() {
        for (year, month, day, expected) in [
            (2026, 12, 31, [(2026, 11), (2026, 12), (2027, 1)]),
            (2027, 1, 1, [(2026, 12), (2027, 1), (2027, 2)]),
        ] {
            let today = DateTime::from_utc(year, month, day, 12, 0, 0.0).unwrap();
            let popup: Vec<_> = months(&today, None).collect();
            let headings: Vec<_> = popup.iter().map(|m| (m.year, m.index + 1)).collect();
            assert_eq!(headings, expected);
            let selected: Vec<_> = popup.iter().map(|m| m.selected_day).collect();
            assert_eq!(selected, [0, day as u32, 0]);
        }
    }

    #[test]
    fn navigating_away_from_this_year_and_back_restores_today() {
        let today = DateTime::from_utc(2024, 2, 29, 12, 0, 0.0).unwrap();
        for year in [2024, 2025, 2023, 2024] {
            let grid: Vec<_> = months(&today, Some(year)).collect();
            assert_eq!(grid.len(), 12);
            for (index, month) in grid.iter().enumerate() {
                assert_eq!((month.year, month.index), (year as u32, index as u32));
                let expected = if year == 2024 && index == 1 { 29 } else { 0 };
                assert_eq!(month.selected_day, expected);
            }
        }
    }
}
