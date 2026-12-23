//! The settings file: an ini of `key = value` lines under `[section]`
//! headers, with `;` or `#` comments. Kept as its lines, so that a value
//! changed from the menu replaces its one line and every comment stays.

use super::options::{Page, SETTINGS, Setting, When};

pub(super) struct File {
    lines: Vec<String>,
}

/// One `key = value` line: its number (from 1), the key and the value,
/// trimmed, without an inline comment.
pub(super) struct Entry<'a> {
    pub(super) line: usize,
    pub(super) key: &'a str,
    pub(super) value: &'a str,
}

/// A line's key and value, if it is a `key = value` line.
fn entry(line: &str) -> Option<(&str, &str)> {
    let t = line.trim();
    if t.is_empty() || t.starts_with([';', '#', '[']) {
        return None;
    }
    let (key, value) = t.split_once('=')?;
    let value = value.split([';', '#']).next().unwrap_or("");
    Some((key.trim(), value.trim()))
}

/// The section a page's options are in.
pub(super) fn section(page: Page) -> &'static str {
    match page {
        Page::Graphics => "graphics",
        Page::Picture => "picture",
        Page::Controls => "controls",
        Page::DualSense => "dualsense",
    }
}

impl File {
    pub(super) fn parse(text: &str) -> File {
        File {
            lines: text.lines().map(str::to_owned).collect(),
        }
    }

    /// Lines that are not entries, comments, blank or a section header.
    pub(super) fn strays(&self) -> impl Iterator<Item = usize> + '_ {
        self.lines.iter().enumerate().filter_map(|(i, l)| {
            let t = l.trim();
            let plain = t.is_empty()
                || t.starts_with([';', '#'])
                || (t.starts_with('[') && t.ends_with(']'));
            (!plain && entry(l).is_none()).then_some(i + 1)
        })
    }

    pub(super) fn entries(&self) -> impl Iterator<Item = Entry<'_>> {
        self.lines.iter().enumerate().filter_map(|(i, l)| {
            entry(l).map(|(key, value)| Entry {
                line: i + 1,
                key,
                value,
            })
        })
    }

    /// `key = value` in place of the key's last line; a key the file does
    /// not have goes at the end of its section, a section it does not have
    /// at the end of the file.
    pub(super) fn set(&mut self, key: &str, value: &str, page: Page) {
        let line = format!("{key} = {value}");
        if let Some(i) = self
            .lines
            .iter()
            .rposition(|l| entry(l).is_some_and(|(k, _)| k == key))
        {
            self.lines[i] = line;
            return;
        }
        let header = format!("[{}]", section(page));
        match self.lines.iter().position(|l| l.trim() == header) {
            Some(start) => {
                // After the section's last entry, or its header.
                let end = self.lines[start + 1..]
                    .iter()
                    .position(|l| l.trim().starts_with('['))
                    .map_or(self.lines.len(), |n| start + 1 + n);
                let after = (start + 1..end)
                    .rev()
                    .find(|&i| entry(&self.lines[i]).is_some())
                    .unwrap_or(start);
                self.lines.insert(after + 1, line);
            }
            None => {
                self.lines.push(String::new());
                self.lines.push(header);
                self.lines.push(line);
            }
        }
    }

    /// Gives every option the file does not have its place, with its comments and at its default: a file written by an
    /// earlier version otherwise never shows a launcher the options made since. Whether any was missing.
    pub(super) fn add_missing(&mut self) -> bool {
        let mut added = false;
        for s in SETTINGS {
            if self.lines.iter().any(|l| entry(l).is_some_and(|(k, _)| k == s.key)) {
                continue;
            }
            self.set(s.key, "default", s.page);
            let at = self.lines.iter().rposition(|l| entry(l).is_some_and(|(k, _)| k == s.key)).expect("just set");
            self.lines.splice(at..at, std::iter::once(String::new()).chain(comments(s)));
            added = true;
        }
        added
    }

    pub(super) fn text(&self) -> String {
        let mut text = self.lines.join("\n");
        text.push('\n');
        text
    }
}

/// The values an option takes, for its comment and for a warning.
pub(super) fn values(setting: &Setting) -> String {
    let numbers: Vec<Option<i64>> = setting
        .choices
        .iter()
        .map(|c| c.text.parse::<i64>().ok().filter(|&n| n as f64 == c.value))
        .collect();
    let consecutive = numbers.len() > 4
        && numbers.iter().all(Option::is_some)
        && numbers
            .windows(2)
            .all(|w| w[1].unwrap() == w[0].unwrap() + 1);
    if consecutive {
        return format!(
            "default, {} to {}",
            setting.choices[0].text,
            setting.choices[setting.choices.len() - 1].text
        );
    }
    let mut out = String::from("default");
    for c in setting.choices {
        out.push_str(", ");
        out.push_str(c.text);
    }
    out
}

/// An option's two comment lines.
fn comments(s: &Setting) -> [String; 2] {
    [format!("; {}. {}", s.label, s.about), format!("; Values: {}. {}", values(s), when(s.when))]
}

/// When a change takes effect, as the file's comments and the menu say it.
pub(super) fn when(when: When) -> String {
    match when {
        When::Now => "Takes effect at once.".into(),
        When::NextLaunch => "Takes effect on the next start.".into(),
    }
}

/// The file as it is written when there is none: every option at its
/// default, which leaves what the launcher sets.
pub(super) fn default_text() -> String {
    let mut out = String::from(
        "; WinMac picture and input settings for this title.
; The title's own settings stay the title's.
;
; `default` leaves what the launcher's environment variables set: with every key at default this file
; changes nothing. The menu over the game (F10, or a pad's View and Menu buttons together) shows the
; same options and writes each change here at once, keeping these comments. Unknown keys and values not
; listed are reported in the log and ignored.
",
    );
    for page in [Page::Graphics, Page::Picture, Page::Controls, Page::DualSense] {
        out.push('\n');
        match page {
            Page::Graphics => out.push_str("; Graphics: the launcher's start-up options, used from its next start.\n"),
            Page::Picture => out.push_str("; Picture: the native Metal backend's options.\n"),
            Page::Controls => out.push_str("; Controls: the mouse.\n"),
            Page::DualSense => out.push_str("; Feedback for a native DualSense only.\n"),
        }
        out.push_str(&format!("[{}]\n", section(page)));
        for s in SETTINGS.iter().filter(|s| s.page == page) {
            out.push('\n');
            for line in comments(s) {
                out.push_str(&line);
                out.push('\n');
            }
            out.push_str(&format!("{} = default\n", s.key));
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_older_file_gains_the_options_made_since_and_keeps_its_choices() {
        let whole = default_text();
        let cut: String = whole.split("\n\n").filter(|b| !b.contains("shadow_brightness")).collect::<Vec<_>>().join("\n\n");
        assert_ne!(cut, whole);
        let mut file = File::parse(&cut.replace("vignette = default", "vignette = off"));
        assert!(file.add_missing());
        let text = file.text();
        assert!(text.contains("; Values: default, off, low, medium, high, max. Takes effect at once.\nshadow_brightness = default"));
        assert!(text.contains("\nvignette = off"));
        let picture = text.find("[picture]").unwrap()..text.find("[controls]").unwrap();
        assert!(picture.contains(&text.find("shadow_brightness").unwrap()));
        assert!(!File::parse(&text).add_missing());
    }
}
