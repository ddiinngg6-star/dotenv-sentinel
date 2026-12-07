///|
fn count_severity(diagnostics : Array[Diagnostic], severity : String) -> Int32 {
  let mut count = 0
  for d in diagnostics {
    if d.severity == severity {
      count = count + 1
    }
  }
  count
}

///|
/// Render diagnostics as plain text, one finding per line.
pub fn render_text(diagnostics : Array[Diagnostic]) -> String {
  if diagnostics.length() == 0 {
    return "ok: no dotenv drift found\n"
  }
  let buf = StringBuilder()
  for d in diagnostics {
    buf.write_string(d.severity)
    buf.write_string(" ")
    buf.write_string(d.code)
    if !d.key.is_empty() {
      buf.write_string(" ")
      buf.write_string(d.key)
    }
    if d.line > 0 {
      buf.write_string(" line ")
      buf.write_string(d.line.to_string())
    }
    buf.write_string(": ")
    buf.write_string(d.message)
    buf.write_string("\n")
  }
  buf.to_string()
}

///|
/// Render diagnostics as JSON with summary counts.
///
/// The JSON contains severity, code, key, line, and message only. It never
/// contains dotenv values.
pub fn render_json(diagnostics : Array[Diagnostic]) -> String {
  let items : Array[Json] = []
  for d in diagnostics {
    let item : Map[String, Json] = Map([])
    item.set("severity", Json::string(d.severity))
    item.set("code", Json::string(d.code))
    item.set("key", Json::string(d.key))
    item.set("line", Json::number(d.line.to_double()))
    item.set("message", Json::string(d.message))
    items.push(Json::object(item))
  }
  let summary : Map[String, Json] = Map([])
  summary.set(
    "errors",
    Json::number(count_severity(diagnostics, "error").to_double()),
  )
  summary.set(
    "warnings",
    Json::number(count_severity(diagnostics, "warning").to_double()),
  )
  summary.set("total", Json::number(diagnostics.length().to_double()))
  let root : Map[String, Json] = Map([])
  root.set("ok", Json::boolean(!has_errors(diagnostics)))
  root.set("summary", Json::object(summary))
  root.set("diagnostics", Json::array(items))
  Json::object(root).stringify(indent=2) + "\n"
}

///|
fn markdown_escape(text : String) -> String {
  text.replace_all(old="|", new="\\|").replace_all(old="\n", new=" ")
}

///|
/// Render diagnostics as a Markdown table suitable for pull requests.
pub fn render_markdown(diagnostics : Array[Diagnostic]) -> String {
  let buf = StringBuilder()
  buf.write_string("# dotenv-sentinel report\n\n")
  if diagnostics.length() == 0 {
    buf.write_string("No dotenv drift found.\n")
    return buf.to_string()
  }
  buf.write_string(
    "Errors: \{count_severity(diagnostics, "error")}, warnings: \{count_severity(diagnostics, "warning")}\n\n",
  )
  buf.write_string("| Severity | Code | Key | Line | Message |\n")
  buf.write_string("| --- | --- | --- | ---: | --- |\n")
  for d in diagnostics {
    buf.write_string("| ")
    buf.write_string(markdown_escape(d.severity))
    buf.write_string(" | ")
    buf.write_string(markdown_escape(d.code))
    buf.write_string(" | ")
    buf.write_string(markdown_escape(d.key))
    buf.write_string(" | ")
    if d.line > 0 {
      buf.write_string(d.line.to_string())
    }
    buf.write_string(" | ")
    buf.write_string(markdown_escape(d.message))
    buf.write_string(" |\n")
  }
  buf.to_string()
}

///|
/// Render diagnostics in `text`, `json`, or `markdown` format.
/// Unknown formats fall back to text; the CLI validates format names before
/// calling this function.
pub fn render(diagnostics : Array[Diagnostic], format : String) -> String {
  match format.to_lower() {
    "json" => render_json(diagnostics)
    "markdown" | "md" => render_markdown(diagnostics)
    _ => render_text(diagnostics)
  }
}
