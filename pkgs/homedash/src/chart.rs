//! Area charts of percentages, drawn as SVG points.
//!
//! The chart is `width` wide and 100 tall, newest sample at the right edge,
//! so a short history grows in from the right as samples arrive.

/// Chart height in SVG units; one unit per percent.
pub const HEIGHT: f32 = 100.0;

#[derive(Debug, Clone, Default, PartialEq)]
pub struct Chart {
    /// `points` of the outline's `<polyline>`.
    pub line: String,
    /// `points` of the filled `<polygon>` under it.
    pub area: String,
    pub width: usize,
}

pub fn chart(samples: &[f32], width: usize) -> Chart {
    let shown = &samples[samples.len().saturating_sub(width)..];

    // The newest sample sits at `width - 1`, each older one a unit left.
    let start = width - shown.len();
    let points: Vec<String> = shown
        .iter()
        .enumerate()
        .map(|(i, percent)| format!("{},{:.1}", start + i, HEIGHT - clamp(*percent)))
        .collect();

    let Some(last) = shown.len().checked_sub(1) else {
        return Chart {
            width,
            ..Chart::default()
        };
    };

    let line = points.join(" ");
    let area = format!("{start},{HEIGHT} {line} {},{HEIGHT}", start + last);

    Chart { line, area, width }
}

/// Into 0..=100; NaN, as a first CPU sample can be, counts as 0.
fn clamp(percent: f32) -> f32 {
    if percent.is_nan() {
        return 0.0;
    }

    percent.clamp(0.0, HEIGHT)
}

#[cfg(test)]
mod tests {
    use hegel::prelude::*;

    use super::*;

    fn parse(points: &str) -> Vec<(f32, f32)> {
        points
            .split_whitespace()
            .map(|point| {
                let (x, y) = point.split_once(',').unwrap();
                (x.parse().unwrap(), y.parse().unwrap())
            })
            .collect()
    }

    /// Up to `width` samples, any float including out of range and NaN.
    fn history(tc: &TestCase, width: usize) -> Vec<f32> {
        tc.draw(gs::vecs(gs::floats::<f32>()).max_size(width))
    }

    #[hegel::test]
    fn one_point_per_sample_in_bounds(tc: TestCase) {
        let width = tc.draw(gs::integers::<usize>().min_value(2).max_value(300));
        let samples = history(&tc, width);

        let line = parse(&chart(&samples, width).line);

        assert_eq!(line.len(), samples.len());
        for (x, y) in &line {
            assert!((0.0..=(width - 1) as f32).contains(x), "x {x}");
            assert!((0.0..=HEIGHT).contains(y), "y {y}");
        }
    }

    /// Newest at the right edge, one unit apart, oldest leftmost.
    #[hegel::test]
    fn newest_sample_is_rightmost(tc: TestCase) {
        let width = tc.draw(gs::integers::<usize>().min_value(2).max_value(300));
        let samples = history(&tc, width);
        tc.assume(!samples.is_empty());

        let xs: Vec<f32> = parse(&chart(&samples, width).line)
            .into_iter()
            .map(|(x, _)| x)
            .collect();

        assert_eq!(*xs.last().unwrap(), (width - 1) as f32);
        for pair in xs.windows(2) {
            assert_eq!(pair[1] - pair[0], 1.0);
        }
    }

    /// A percent p sits p units below the top.
    #[hegel::test]
    fn height_is_the_percent(tc: TestCase) {
        let samples = tc.draw(
            gs::vecs(gs::integers::<u8>().max_value(100).map(f32::from))
                .min_size(1)
                .max_size(50),
        );

        let ys: Vec<f32> = parse(&chart(&samples, 50).line)
            .into_iter()
            .map(|(_, y)| y)
            .collect();
        let expected: Vec<f32> = samples.iter().map(|percent| HEIGHT - percent).collect();

        assert_eq!(ys, expected);
    }

    /// The area is the line closed along the bottom edge.
    #[hegel::test]
    fn area_closes_the_line(tc: TestCase) {
        let width = tc.draw(gs::integers::<usize>().min_value(2).max_value(300));
        let samples = history(&tc, width);
        tc.assume(!samples.is_empty());

        let drawn = chart(&samples, width);
        let line = parse(&drawn.line);
        let area = parse(&drawn.area);

        assert_eq!(area[1..area.len() - 1], line[..]);
        assert_eq!(area[0], (line[0].0, HEIGHT));
        assert_eq!(*area.last().unwrap(), (line.last().unwrap().0, HEIGHT));
    }

    #[hegel::test]
    fn keeps_only_what_fits(tc: TestCase) {
        let width = tc.draw(gs::integers::<usize>().min_value(2).max_value(50));
        let samples = tc.draw(
            gs::vecs(gs::floats::<f32>())
                .min_size(width + 1)
                .max_size(200),
        );

        let drawn = chart(&samples, width);

        assert_eq!(drawn, chart(&samples[samples.len() - width..], width));
    }

    #[test]
    fn empty() {
        assert_eq!(
            chart(&[], 10),
            Chart {
                width: 10,
                ..Chart::default()
            }
        );
    }
}
