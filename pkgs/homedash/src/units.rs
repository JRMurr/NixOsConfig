//! The unit browser: which units to list, and which log lines to show.

use serde::Deserialize;

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct Unit {
    #[serde(rename = "unit")]
    pub name: String,
    pub load: String,
    pub active: String,
    pub sub: String,
    pub description: String,
}

impl Unit {
    pub fn failed(&self) -> bool {
        self.active == "failed"
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Kind {
    #[default]
    Services,
    All,
}

/// How far back a log starts.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Since {
    Quarter,
    #[default]
    Hour,
    Today,
    Boot,
}

impl Since {
    pub const ALL: [Since; 4] = [Since::Quarter, Since::Hour, Since::Today, Since::Boot];

    pub fn journalctl_arg(self) -> &'static str {
        match self {
            Since::Quarter => "--since=-15m",
            Since::Hour => "--since=-1h",
            Since::Today => "--since=today",
            Since::Boot => "--boot",
        }
    }

    pub fn value(self) -> &'static str {
        match self {
            Since::Quarter => "quarter",
            Since::Hour => "hour",
            Since::Today => "today",
            Since::Boot => "boot",
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Since::Quarter => "last 15 minutes",
            Since::Hour => "last hour",
            Since::Today => "today",
            Since::Boot => "this boot",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Severity {
    Error,
    Warning,
    Normal,
    Debug,
}

/// From syslog priority: 0-3 are errors, 4 warnings, 7 debug.
pub fn severity(priority: Option<u8>) -> Severity {
    match priority {
        Some(0..=3) => Severity::Error,
        Some(4) => Severity::Warning,
        Some(7) => Severity::Debug,
        _ => Severity::Normal,
    }
}

/// Units matching `query` (ASCII case-insensitive, in name or description),
/// failed first, then by name.
pub fn select(units: &[Unit], query: &str, kind: Kind) -> Vec<Unit> {
    let mut selected: Vec<Unit> = units
        .iter()
        .filter(|unit| kind == Kind::All || unit.name.ends_with(".service"))
        .filter(|unit| matches(&unit.name, query) || matches(&unit.description, query))
        .cloned()
        .collect();

    selected.sort_by(|a, b| {
        b.failed()
            .cmp(&a.failed())
            .then_with(|| a.name.cmp(&b.name))
    });
    selected
}

/// Whether a log line contains `grep`, ignoring ASCII case. Empty matches all.
pub fn matches(message: &str, grep: &str) -> bool {
    message
        .to_ascii_lowercase()
        .contains(&grep.to_ascii_lowercase())
}

/// A name systemd could have given a unit, so never a journalctl option.
pub fn valid_name(name: &str) -> bool {
    // systemd's own limit and character set for unit names.
    const MAX_LEN: usize = 256;

    !name.is_empty()
        && name.len() <= MAX_LEN
        && !name.starts_with('-')
        && name
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || ":_.@-\\".contains(c))
}

#[cfg(test)]
mod tests {
    use hegel::prelude::*;

    use super::*;

    const STATES: [&str; 4] = ["active", "inactive", "failed", "activating"];
    const SUFFIXES: [&str; 4] = [".service", ".timer", ".mount", ".socket"];

    #[hegel::composite]
    fn unit(tc: &TestCase) -> Unit {
        let stem = tc.draw(gs::text().max_size(10));
        let suffix = tc.draw(gs::sampled_from(SUFFIXES.to_vec()));
        Unit {
            name: format!("{stem}{suffix}"),
            load: "loaded".into(),
            active: tc.draw(gs::sampled_from(STATES.to_vec())).into(),
            sub: "running".into(),
            description: tc.draw(gs::text().max_size(20)),
        }
    }

    fn kind(tc: &TestCase) -> Kind {
        tc.draw(gs::sampled_from(vec![Kind::Services, Kind::All]))
    }

    fn wanted(unit: &Unit, query: &str, kind: Kind) -> bool {
        let query = query.to_ascii_lowercase();
        let named = unit.name.to_ascii_lowercase().contains(&query)
            || unit.description.to_ascii_lowercase().contains(&query);
        let kind_ok = kind == Kind::All || unit.name.ends_with(".service");
        named && kind_ok
    }

    #[hegel::test]
    fn selects_exactly_the_matches(tc: TestCase) {
        let units = tc.draw(gs::vecs(unit()).max_size(30));
        let query = tc.draw(gs::text().max_size(3));
        let kind = kind(&tc);

        let selected = select(&units, &query, kind);

        assert!(selected.iter().all(|unit| wanted(unit, &query, kind)));
        let expected = units
            .iter()
            .filter(|unit| wanted(unit, &query, kind))
            .count();
        assert_eq!(selected.len(), expected);
    }

    #[hegel::test]
    fn failed_first_then_by_name(tc: TestCase) {
        let units = tc.draw(gs::vecs(unit()).max_size(30));

        let selected = select(&units, "", Kind::All);

        for pair in selected.windows(2) {
            let (a, b) = (&pair[0], &pair[1]);
            assert!(a.failed() >= b.failed(), "{} before {}", a.name, b.name);
            if a.failed() == b.failed() {
                assert!(a.name <= b.name, "{} before {}", a.name, b.name);
            }
        }
    }

    #[hegel::test]
    fn empty_grep_matches_everything(tc: TestCase) {
        assert!(matches(&tc.draw(gs::text()), ""));
    }

    /// Any slice of a line, in any ASCII case, finds the line.
    #[hegel::test]
    fn finds_any_part_in_any_case(tc: TestCase) {
        let message = tc.draw(gs::text().filter(|text: &String| text.is_ascii()));
        let start = tc.draw(gs::integers::<usize>().max_value(message.len()));
        let end = tc.draw(
            gs::integers::<usize>()
                .min_value(start)
                .max_value(message.len()),
        );

        let part = &message[start..end];
        assert!(matches(&message, &part.to_ascii_uppercase()));
        assert!(matches(&message, &part.to_ascii_lowercase()));
    }

    #[hegel::test]
    fn missing_text_is_not_found(tc: TestCase) {
        let message = tc.draw(gs::text());
        let grep = tc.draw(gs::text().min_size(1));
        tc.assume(
            !message
                .to_ascii_lowercase()
                .contains(&grep.to_ascii_lowercase()),
        );

        assert!(!matches(&message, &grep));
    }

    #[hegel::test]
    fn real_unit_names_are_valid(tc: TestCase) {
        let stem = tc.draw(
            gs::text()
                .alphabet("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789:_.@-\\")
                .min_size(1)
                .max_size(40)
                .filter(|stem: &String| !stem.starts_with('-')),
        );
        let suffix = tc.draw(gs::sampled_from(SUFFIXES.to_vec()));

        assert!(valid_name(&format!("{stem}{suffix}")));
    }

    #[hegel::test]
    fn options_and_odd_text_are_invalid(tc: TestCase) {
        let name = tc.draw(gs::text());
        let odd = name.is_empty()
            || name.starts_with('-')
            || name.len() > 256
            || name
                .chars()
                .any(|c| !(c.is_ascii_alphanumeric() || ":_.@-\\".contains(c)));
        tc.assume(odd);

        assert!(!valid_name(&name));
    }

    #[test]
    fn severities() {
        let got: Vec<_> = [None, Some(0), Some(3), Some(4), Some(5), Some(6), Some(7)]
            .into_iter()
            .map(severity)
            .collect();

        assert_eq!(
            got,
            [
                Severity::Normal,
                Severity::Error,
                Severity::Error,
                Severity::Warning,
                Severity::Normal,
                Severity::Normal,
                Severity::Debug,
            ]
        );
    }
}
