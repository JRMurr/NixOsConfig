//! Log messages as HTML, with terminal colours kept.
//!
//! The 16 colours become `var(--ansi-NAME)`, set to Catppuccin Mocha in
//! assets/app.css. 256-colour and truecolour codes keep their exact colour.

/// Prefix of the CSS variables for the 16 colours, e.g. `--ansi-red`.
const COLOUR_VAR_PREFIX: &str = "ansi-";

/// `message`, escaped, with its colour codes as styled spans.
pub fn to_html(message: &str) -> String {
    let converter =
        ansi_to_html::Converter::new().four_bit_var_prefix(Some(COLOUR_VAR_PREFIX.into()));

    // A malformed code: show the text plainly rather than lose the line.
    converter
        .convert(message)
        .unwrap_or_else(|_| ansi_to_html::Esc(message).to_string())
}

#[cfg(test)]
mod tests {
    use hegel::prelude::*;

    use super::*;

    const ESC: char = '\u{1b}';

    /// The library's documented escaping.
    fn escaped(text: &str) -> String {
        text.replace('&', "&amp;")
            .replace('<', "&lt;")
            .replace('>', "&gt;")
            .replace('"', "&quot;")
            .replace('\'', "&#39;")
    }

    fn unescaped(html: &str) -> String {
        html.replace("&lt;", "<")
            .replace("&gt;", ">")
            .replace("&quot;", "\"")
            .replace("&#39;", "'")
            .replace("&amp;", "&")
    }

    fn without_tags(html: &str) -> String {
        let mut text = String::new();
        let mut in_tag = false;
        for c in html.chars() {
            match c {
                '<' => in_tag = true,
                '>' if in_tag => in_tag = false,
                _ if !in_tag => text.push(c),
                _ => {}
            }
        }
        text
    }

    fn plain_text() -> impl PrintableGenerator<String> {
        gs::text().filter(|text: &String| !text.contains(ESC))
    }

    /// SGR codes a logger might write: styles, the 16 colours, resets,
    /// 256-colour and truecolour.
    fn sgr() -> impl PrintableGenerator<String> {
        gs::sampled_from(vec![
            "0",
            "1",
            "2",
            "3",
            "4",
            "22",
            "31",
            "32",
            "33",
            "34",
            "35",
            "36",
            "37",
            "39",
            "90",
            "91",
            "97",
            "41",
            "1;31",
            "2;32",
            "38;5;211",
            "38;2;224;176;255",
            "",
        ])
        .map(|codes: &str| format!("{ESC}[{codes}m"))
    }

    #[hegel::test]
    fn plain_text_is_escaped(tc: TestCase) {
        let text = tc.draw(plain_text());

        assert_eq!(to_html(&text), escaped(&text));
    }

    /// Text between colour codes comes through intact.
    #[hegel::test]
    fn keeps_the_text(tc: TestCase) {
        let parts = tc.draw(gs::vecs(gs::tuples!(sgr(), plain_text())).max_size(6));

        let message: String = parts
            .iter()
            .map(|(code, text)| format!("{code}{text}"))
            .collect();
        let text: String = parts.iter().map(|(_, text)| text.as_str()).collect();

        assert_eq!(unescaped(&without_tags(&to_html(&message))), text);
    }

    /// Whatever a log line holds, it can't add markup of its own.
    #[hegel::test]
    fn only_style_tags(tc: TestCase) {
        let parts =
            tc.draw(gs::vecs(gs::one_of(vec![sgr().boxed(), gs::text().boxed()])).max_size(8));
        let message: String = parts.concat();

        let html = to_html(&message);

        const TAGS: [&str; 10] = [
            "<b>", "</b>", "<i>", "</i>", "<u", "</u>", "<s>", "</s>", "<span ", "</span>",
        ];
        for (at, _) in html.match_indices('<') {
            assert!(
                TAGS.iter().any(|tag| html[at..].starts_with(tag)),
                "unexpected tag at {at} in {html:?}"
            );
        }
    }

    #[test]
    fn colours_use_the_theme() {
        let html = to_html(&format!("{ESC}[32m INFO{ESC}[0m started"));

        assert!(html.contains("var(--ansi-green"), "{html}");
        assert!(html.ends_with(" started"), "{html}");
    }
}
