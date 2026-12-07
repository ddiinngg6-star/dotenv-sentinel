///|
/// One parsed `KEY=value` entry from a dotenv document.
///
/// `value` is kept in memory for validation only. Reports produced by this
/// package never include entry values.
#derive(Eq, Debug)
pub(all) struct Entry {
  key : String
  value : String
  line : Int32
  quoted : Bool
}

///|
/// A single finding. `line` is 1-based, or 0 when the finding is not tied to
/// one physical line. Messages are value-free by design.
#derive(Eq, Debug)
pub(all) struct Diagnostic {
  severity : String
  code : String
  key : String
  line : Int32
  message : String
}

///|
/// Result of parsing one dotenv document.
#derive(Eq, Debug)
pub(all) struct ParseResult {
  entries : Array[Entry]
  diagnostics : Array[Diagnostic]
}

///|
fn diagnostic(
  severity : String,
  code : String,
  key : String,
  line : Int32,
  message : String,
) -> Diagnostic {
  { severity, code, key, line, message, }
}

///|
fn is_space(c : Char) -> Bool {
  c == ' ' || c == '\t' || c == '\r'
}

///|
fn trim_string(s : String) -> String {
  s.trim().to_owned()
}

///|
fn substring_chars(chars : Array[Char], start : Int32, end : Int32) -> String {
  let buf = StringBuilder()
  let mut i = start
  while i < end && i < chars.length() {
    buf.write_char(chars[i])
    i = i + 1
  }
  buf.to_string()
}

///|
fn split_lines(text : String) -> Array[String] {
  let lines : Array[String] = []
  let chars = text.to_array()
  let mut start = 0
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '\n' {
      lines.push(substring_chars(chars, start, i))
      start = i + 1
    }
    i = i + 1
  }
  if start < chars.length() || text.is_empty() {
    lines.push(substring_chars(chars, start, chars.length()))
  } else if chars.length() > 0 && chars[chars.length() - 1] == '\n' {
    // A trailing newline does not create an extra logical line.
  }
  lines
}

///|
fn valid_key(key : String) -> Bool {
  let chars = key.to_array()
  if chars.length() == 0 {
    return false
  }
  let first = chars[0]
  if !(first.is_ascii_alphabetic() || first == '_') {
    return false
  }
  for c in chars {
    if !(c.is_ascii_alphabetic() ||
      c.is_ascii_digit() ||
      c == '_' ||
      c == '-' ||
      c == '.') {
      return false
    }
  }
  true
}

///|
fn strip_inline_comment(value : String) -> String {
  let chars = value.to_array()
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '#' && i > 0 && is_space(chars[i - 1]) {
      return trim_string(substring_chars(chars, 0, i))
    }
    i = i + 1
  }
  value
}

///|
fn unescape_double_quoted(inner : String) -> String {
  let chars = inner.to_array()
  let buf = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '\\' && i + 1 < chars.length() {
      let next = chars[i + 1]
      match next {
        'n' => buf.write_char('\n')
        'r' => buf.write_char('\r')
        't' => buf.write_char('\t')
        '"' => buf.write_char('"')
        '\\' => buf.write_char('\\')
        '$' => buf.write_char('$')
        _ => {
          buf.write_char('\\')
          buf.write_char(next)
        }
      }
      i = i + 2
    } else {
      buf.write_char(chars[i])
      i = i + 1
    }
  }
  buf.to_string()
}

///|
/// Parse dotenv text.
///
/// Supported syntax: blank lines, `#` comments, optional `export` prefix,
/// unquoted values, single-quoted values, double-quoted values with common
/// escapes, empty values, and inline comments after unquoted values.
/// Duplicate keys keep the last entry for lookup purposes, but every
/// duplicate is reported. Invalid lines and keys are reported with line
/// numbers and never echo the raw line back.
pub fn parse(text : String) -> ParseResult {
  let entries : Array[Entry] = []
  let diagnostics : Array[Diagnostic] = []
  let seen : Map[String, Int32] = Map([])
  let lines = split_lines(text)
  for index, raw_line in lines {
    let line_no = index + 1
    let mut line = trim_string(raw_line)
    if line.is_empty() || line.has_prefix("#") {
      continue
    }
    if line.has_prefix("export ") || line.has_prefix("export\t") {
      line = trim_string(line[7:].to_owned())
    }
    let eq = line.find("=")
    match eq {
      None =>
        diagnostics.push(
          diagnostic(
            "error", "invalid-line", "", line_no, "line is not a KEY=value assignment",
          ),
        )
      Some(pos) => {
        let key = trim_string(line[:pos].to_owned())
        let raw_value = trim_string(line[pos + 1:].to_owned())
        if !valid_key(key) {
          diagnostics.push(
            diagnostic(
              "error", "invalid-key", "", line_no, "key must start with a letter or underscore and contain only letters, digits, underscore, hyphen, or dot",
            ),
          )
          continue
        }
        let mut value = raw_value
        let mut quoted = false
        if raw_value.length() >= 2 &&
          raw_value.has_prefix("\"") &&
          raw_value.has_suffix("\"") {
          quoted = true
          value = unescape_double_quoted(
            raw_value[1:raw_value.length() - 1].to_owned(),
          )
        } else if raw_value.length() >= 2 &&
          raw_value.has_prefix("'") &&
          raw_value.has_suffix("'") {
          quoted = true
          value = raw_value[1:raw_value.length() - 1].to_owned()
        } else if raw_value.has_prefix("\"") || raw_value.has_prefix("'") {
          diagnostics.push(
            diagnostic(
              "error", "unterminated-quote", key, line_no, "quoted value is not terminated on the same line",
            ),
          )
          continue
        } else {
          value = strip_inline_comment(raw_value)
        }
        match seen.get(key) {
          Some(first_line) =>
            diagnostics.push(
              diagnostic(
                "warning",
                "duplicate-key",
                key,
                line_no,
                "duplicate key; first defined on line \{first_line}, last value wins",
              ),
            )
          None => seen.set(key, line_no)
        }
        entries.push({ key, value, line: line_no, quoted, })
      }
    }
  }
  { entries, diagnostics, }
}

///|
fn last_entries(entries : Array[Entry]) -> Array[Entry] {
  let by_key : Map[String, Entry] = Map([])
  let order : Array[String] = []
  for entry in entries {
    if !by_key.contains(entry.key) {
      order.push(entry.key)
    }
    by_key.set(entry.key, entry)
  }
  let result : Array[Entry] = []
  for key in order {
    match by_key.get(key) {
      Some(entry) => result.push(entry)
      None => ()
    }
  }
  result
}

///|
fn entry_map(entries : Array[Entry]) -> Map[String, Entry] {
  let result : Map[String, Entry] = Map([])
  for entry in last_entries(entries) {
    result.set(entry.key, entry)
  }
  result
}

///|
fn contains_ascii_case_insensitive(haystack : String, needle : String) -> Bool {
  haystack.to_lower().contains(needle.to_lower())
}

///|
fn looks_like_placeholder(value : String) -> Bool {
  let lower = value.to_lower()
  value.is_empty() ||
  lower.contains("example") ||
  lower.contains("changeme") ||
  lower.contains("change-me") ||
  lower.contains("your-") ||
  lower.contains("your_") ||
  lower.contains("placeholder") ||
  lower.contains("xxx") ||
  lower.has_prefix("<") ||
  lower == "todo" ||
  lower == "redacted"
}

///|
fn secret_like_key(key : String) -> Bool {
  contains_ascii_case_insensitive(key, "secret") ||
  contains_ascii_case_insensitive(key, "token") ||
  contains_ascii_case_insensitive(key, "password") ||
  contains_ascii_case_insensitive(key, "passwd") ||
  contains_ascii_case_insensitive(key, "api_key") ||
  contains_ascii_case_insensitive(key, "apikey") ||
  contains_ascii_case_insensitive(key, "private") ||
  contains_ascii_case_insensitive(key, "credential")
}

///|
fn looks_like_real_secret(key : String, value : String) -> Bool {
  if looks_like_placeholder(value) {
    return false
  }
  if value.has_prefix("sk-") ||
    value.has_prefix("ghp_") ||
    value.has_prefix("github_pat_") ||
    value.has_prefix("AKIA") ||
    value.has_prefix("-----BEGIN") {
    return true
  }
  secret_like_key(key) && value.length() >= 8
}

///|
/// Compare a real `.env` document with an `.env.example` document.
///
/// Reports missing keys, extra keys, empty values, duplicate keys, parse
/// problems, and likely real secrets committed to the example file. The
/// returned diagnostics contain key names and line numbers only.
pub fn compare(env_text : String, example_text : String) -> Array[Diagnostic] {
  let env = parse(env_text)
  let example = parse(example_text)
  let diagnostics : Array[Diagnostic] = []
  for d in env.diagnostics {
    diagnostics.push(d)
  }
  for d in example.diagnostics {
    diagnostics.push(d)
  }
  let env_by_key = entry_map(env.entries)
  let example_by_key = entry_map(example.entries)
  for entry in last_entries(example.entries) {
    match env_by_key.get(entry.key) {
      None =>
        diagnostics.push(
          diagnostic(
            "error",
            "missing-key",
            entry.key,
            entry.line,
            "key is present in example but missing from env",
          ),
        )
      Some(env_entry) =>
        if env_entry.value.is_empty() {
          diagnostics.push(
            diagnostic(
              "warning",
              "empty-value",
              entry.key,
              env_entry.line,
              "key is present but has an empty value",
            ),
          )
        }
    }
    if looks_like_real_secret(entry.key, entry.value) {
      diagnostics.push(
        diagnostic(
          "error",
          "possible-secret-in-example",
          entry.key,
          entry.line,
          "example value looks like a real secret; replace it with a placeholder",
        ),
      )
    }
  }
  for entry in last_entries(env.entries) {
    if !example_by_key.contains(entry.key) {
      diagnostics.push(
        diagnostic(
          "warning",
          "extra-key",
          entry.key,
          entry.line,
          "key is present in env but not documented in example",
        ),
      )
    }
  }
  diagnostics
}

///|
/// Generate an `.env.example` draft from dotenv text.
///
/// Only key names are copied. Values are replaced with empty placeholders,
/// so generating an example cannot leak the source values.
pub fn generate_example(env_text : String) -> String {
  let parsed = parse(env_text)
  let buf = StringBuilder()
  buf.write_string(
    "# Generated by dotenv-sentinel. Fill in real values locally.\n",
  )
  for entry in last_entries(parsed.entries) {
    buf.write_string(entry.key)
    buf.write_string("=\n")
  }
  buf.to_string()
}

///|
/// Whether any diagnostic has error severity.
pub fn has_errors(diagnostics : Array[Diagnostic]) -> Bool {
  for d in diagnostics {
    if d.severity == "error" {
      return true
    }
  }
  false
}
