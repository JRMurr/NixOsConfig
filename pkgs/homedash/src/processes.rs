//! The busiest processes, by CPU or memory.

use std::cmp::Ordering;

#[derive(Debug, Clone, PartialEq)]
pub struct Process {
    pub pid: u32,
    pub name: String,
    pub user: String,
    /// Percent of the whole machine, not of one core.
    pub cpu: f32,
    /// Bytes resident.
    pub memory: u64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SortBy {
    Cpu,
    Memory,
}

/// The `count` largest by `by`, largest first; ties go to the lower pid.
pub fn top(processes: &[Process], by: SortBy, count: usize) -> Vec<Process> {
    let mut sorted = processes.to_vec();
    sorted.sort_by(|a, b| compare(b, a, by).then(a.pid.cmp(&b.pid)));
    sorted.truncate(count);

    sorted
}

fn compare(a: &Process, b: &Process, by: SortBy) -> Ordering {
    match by {
        SortBy::Cpu => cpu(a).total_cmp(&cpu(b)),
        SortBy::Memory => a.memory.cmp(&b.memory),
    }
}

/// A process too new to have a CPU reading reports NaN.
fn cpu(process: &Process) -> f32 {
    if process.cpu.is_nan() {
        return 0.0;
    }

    process.cpu
}

#[cfg(test)]
mod tests {
    use hegel::prelude::*;

    use super::*;

    #[hegel::composite]
    fn process(tc: &TestCase) -> Process {
        Process {
            pid: tc.draw(gs::integers::<u32>()),
            name: tc.draw(gs::text().max_size(8)),
            user: tc.draw(gs::text().max_size(8)),
            cpu: tc.draw(gs::floats::<f32>()),
            memory: tc.draw(gs::integers::<u64>()),
        }
    }

    fn processes(tc: &TestCase) -> Vec<Process> {
        tc.draw(gs::vecs(process()).max_size(40))
    }

    fn key(process: &Process, by: SortBy) -> f64 {
        match by {
            SortBy::Cpu => f64::from(process.cpu),
            SortBy::Memory => process.memory as f64,
        }
    }

    fn sort_by(tc: &TestCase) -> SortBy {
        tc.draw(gs::sampled_from(vec![SortBy::Cpu, SortBy::Memory]))
    }

    #[hegel::test]
    fn takes_count_or_all(tc: TestCase) {
        let all = processes(&tc);
        let count = tc.draw(gs::integers::<usize>().max_value(50));

        assert_eq!(top(&all, sort_by(&tc), count).len(), count.min(all.len()));
    }

    /// Largest first; NaN CPU counts as 0, as a fresh process reports it.
    #[hegel::test]
    fn largest_first(tc: TestCase) {
        let all = processes(&tc);
        let by = sort_by(&tc);

        let shown = top(&all, by, 15);

        for pair in shown.windows(2) {
            let (a, b) = (key(&pair[0], by), key(&pair[1], by));
            let (a, b) = (
                if a.is_nan() { 0.0 } else { a },
                if b.is_nan() { 0.0 } else { b },
            );
            assert!(a >= b, "{a} before {b}");
        }
    }

    /// Nothing left out is bigger than anything shown.
    #[hegel::test]
    fn is_the_top(tc: TestCase) {
        let all = processes(&tc);
        let by = sort_by(&tc);
        let count = tc.draw(gs::integers::<usize>().max_value(50));

        let shown = top(&all, by, count);
        let Some(smallest) = shown.last() else {
            return;
        };

        let clean = |p: &Process| {
            let k = key(p, by);
            if k.is_nan() { 0.0 } else { k }
        };
        let bigger = all.iter().filter(|p| clean(p) > clean(smallest)).count();
        assert!(
            bigger < shown.len(),
            "{bigger} bigger than the smallest shown"
        );
    }

    /// Every shown row is one of the inputs.
    #[hegel::test]
    fn shows_only_inputs(tc: TestCase) {
        let all = processes(&tc);

        for shown in top(&all, sort_by(&tc), 15) {
            assert!(all.contains(&shown) || shown.cpu.is_nan());
        }
    }
}
