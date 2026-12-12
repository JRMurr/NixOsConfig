//! Step progress, read from marker lines a job prints:
//!
//! ```text
//! ==> NAME      step started
//! OK: NAME      step succeeded
//! FAILED: NAME  step failed
//! SKIP: NAME    step skipped
//! ```
//!
//! The last marker for a step wins. A job that lists its steps shows only
//! those, so stray build output can't add any; one that lists none shows
//! steps in the order they first appear.

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum StepState {
    Pending,
    Running,
    Ok,
    Failed,
    Skipped,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Step {
    pub name: String,
    pub state: StepState,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Progress {
    steps: Vec<Step>,
    unlisted: Unlisted,
}

/// What a marker for a step not yet shown does.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Unlisted {
    Append,
    Ignore,
}

const MARKERS: [(&str, StepState); 4] = [
    ("==> ", StepState::Running),
    ("OK: ", StepState::Ok),
    ("FAILED: ", StepState::Failed),
    ("SKIP: ", StepState::Skipped),
];

/// The step a line reports on, if it is a marker.
pub fn parse(line: &str) -> Option<(&str, StepState)> {
    MARKERS.iter().find_map(|(prefix, state)| {
        let name = line.strip_prefix(prefix)?.trim();
        if name.is_empty() {
            return None;
        }

        Some((name, *state))
    })
}

impl Progress {
    pub fn new(names: &[String]) -> Self {
        let mut progress = Self {
            steps: Vec::new(),
            unlisted: Unlisted::Append,
        };

        // Trimmed as markers are, so a padded name still matches.
        for name in names.iter().map(|name| name.trim()) {
            if name.is_empty() {
                continue;
            }
            progress.add(name);
        }

        if !progress.steps.is_empty() {
            progress.unlisted = Unlisted::Ignore;
        }

        progress
    }

    pub fn steps(&self) -> &[Step] {
        &self.steps
    }

    pub fn apply(&mut self, line: &str) {
        let Some((name, state)) = parse(line) else {
            return;
        };

        if let Some(step) = self.steps.iter_mut().find(|step| step.name == name) {
            step.state = state;
            return;
        }

        if self.unlisted == Unlisted::Append {
            self.add(name).state = state;
        }
    }

    /// Adds `name` as pending, unless it is already shown.
    fn add(&mut self, name: &str) -> &mut Step {
        let index = match self.steps.iter().position(|step| step.name == name) {
            Some(index) => index,
            None => {
                self.steps.push(Step {
                    name: name.to_owned(),
                    state: StepState::Pending,
                });
                self.steps.len() - 1
            }
        };

        &mut self.steps[index]
    }
}

#[cfg(test)]
mod tests {
    use hegel::prelude::*;

    use super::*;

    const STATES: [StepState; 4] = [
        StepState::Running,
        StepState::Ok,
        StepState::Failed,
        StepState::Skipped,
    ];

    fn marker(name: &str, state: StepState) -> String {
        let (prefix, _) = MARKERS.iter().find(|(_, s)| *s == state).unwrap();
        format!("{prefix}{name}")
    }

    /// Names as a job would print them: no surrounding whitespace.
    fn names() -> impl PrintableGenerator<String> {
        gs::text()
            .min_size(1)
            .filter(|name: &String| name.trim() == name && !name.contains('\n'))
    }

    #[hegel::test]
    fn marker_roundtrips(tc: TestCase) {
        let name = tc.draw(names());
        let state = tc.draw(gs::sampled_from(STATES.to_vec()));

        assert_eq!(parse(&marker(&name, state)), Some((name.as_str(), state)));
    }

    /// Model: each step's state is that of its last marker, pending if none.
    /// With no configured steps, steps appear in order of first marker;
    /// otherwise markers for unlisted names are ignored.
    #[hegel::test]
    fn last_marker_wins(tc: TestCase) {
        let pool = tc.draw(gs::vecs(names()).min_size(1).max_size(6).unique(true));
        let configured: Vec<String> = pool
            .iter()
            .filter(|_| tc.draw(gs::booleans()))
            .cloned()
            .collect();
        let events = tc.draw(gs::vecs(gs::tuples!(
            gs::sampled_from(pool.clone()),
            gs::sampled_from(STATES.to_vec()),
        )));

        let mut progress = Progress::new(&configured);
        for (name, state) in &events {
            progress.apply(&marker(name, *state));
        }

        let mut expected: Vec<Step> = configured
            .iter()
            .map(|name| Step {
                name: name.clone(),
                state: StepState::Pending,
            })
            .collect();
        for (name, state) in &events {
            match expected.iter_mut().find(|step| &step.name == name) {
                Some(step) => step.state = *state,
                None if configured.is_empty() => expected.push(Step {
                    name: name.clone(),
                    state: *state,
                }),
                None => {}
            }
        }

        assert_eq!(progress.steps(), expected.as_slice());
    }

    /// The config's padding doesn't hide a step from its markers.
    #[hegel::test]
    fn padded_config_matches_markers(tc: TestCase) {
        let name = tc.draw(names());
        let pad = tc.draw(gs::sampled_from(vec![" ", "  ", "\t", " \t "]));
        let state = tc.draw(gs::sampled_from(STATES.to_vec()));

        let mut progress = Progress::new(&[format!("{pad}{name}{pad}"), pad.to_owned()]);
        progress.apply(&marker(&name, state));

        assert_eq!(
            progress.steps(),
            [Step {
                name: name.clone(),
                state
            }]
        );
    }

    /// Build output never moves a step.
    #[hegel::test]
    fn non_markers_are_ignored(tc: TestCase) {
        let configured = tc.draw(gs::vecs(names()).max_size(4).unique(true));
        let line = tc.draw(gs::text().filter(|line: &String| parse(line).is_none()));

        let mut progress = Progress::new(&configured);
        let before = progress.clone();
        progress.apply(&line);

        assert_eq!(progress, before);
    }

    #[test]
    fn existing_cache_job_markers() {
        let mut progress = Progress::new(&["eval".into(), "framework".into()]);
        for line in [
            "==> eval",
            "EVAL FAILED: desktop",
            "==> framework",
            "building '/nix/store/abc-foo.drv'...",
            "FAILED: framework",
        ] {
            progress.apply(line);
        }

        let states: Vec<_> = progress.steps().iter().map(|step| step.state).collect();
        assert_eq!(states, [StepState::Running, StepState::Failed]);
    }
}
