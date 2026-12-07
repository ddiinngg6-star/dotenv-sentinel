///|
/// Result of the pure CLI core: process exit code plus text to print.
#derive(Eq, Debug)
pub(all) struct CliResult {
  exit_code : Int32
  output : String
}

///|
/// Usage text for the `dotenv-sentinel` command.
pub fn cli_usage() -> String {
  (
    #|dotenv-sentinel - check dotenv drift without leaking values
    #|
    #|Usage:
    #|  dotenv-sentinel check [--format text|json|markdown] <env-file> <example-file>
    #|  dotenv-sentinel diff [--format text|json|markdown] <env-file> <example-file>
    #|  dotenv-sentinel validate [--format text|json|markdown] <env-file> <schema-file>
    #|  dotenv-sentinel example <env-file>
    #|  dotenv-sentinel demo
    #|
    #|Exit codes: 0 = clean, 1 = findings, 2 = usage or file error.
    #|
  )
}

///|
fn cli_format(args : Array[String]) -> String? {
  let mut i = 0
  while i < args.length() {
    if args[i] == "--format" {
      if i + 1 < args.length() {
        let format = args[i + 1].to_lower()
        if format == "text" ||
          format == "json" ||
          format == "markdown" ||
          format == "md" {
          return Some(format)
        }
      }
      return None
    }
    if args[i].has_prefix("--format=") {
      let format = args[i][9:].to_owned().to_lower()
      if format == "text" ||
        format == "json" ||
        format == "markdown" ||
        format == "md" {
        return Some(format)
      }
      return None
    }
    i = i + 1
  }
  Some("text")
}

///|
fn diagnostics_result(
  diagnostics : Array[Diagnostic],
  format : String,
) -> CliResult {
  {
    exit_code: if diagnostics.length() == 0 {
      0
    } else {
      1
    },
    output: render(diagnostics, format),
  }
}

///|
/// Pure CLI core used by `cmd/main` and tests.
///
/// `args` excludes the program name. File contents are passed in by the
/// caller, which keeps this function deterministic and target-independent.
/// For `check`/`diff`, `primary_text` is `.env` and `secondary_text` is
/// `.env.example`. For `validate`, `secondary_text` is the JSON schema.
/// For `example`, only `primary_text` is used.
pub fn run_cli(
  args : Array[String],
  primary_text : String,
  secondary_text : String,
) -> CliResult {
  if args.length() == 0 {
    return { exit_code: 2, output: cli_usage(), }
  }
  let command = args[0].to_lower()
  if command == "help" || command == "--help" || command == "-h" {
    return { exit_code: 0, output: cli_usage(), }
  }
  if command == "demo" {
    let env_text = "APP_ENV=prod\nPORT=8080\nAPI_KEY=demo-secret-value\nEXTRA=1\n"
    let example_text = "APP_ENV=dev\nPORT=8080\nAPI_KEY=\nDATABASE_URL=\n"
    return diagnostics_result(compare(env_text, example_text), "text")
  }
  let format = match cli_format(args) {
    Some(f) => f
    None => return { exit_code: 2, output: cli_usage(), }
  }
  match command {
    "check" | "diff" =>
      diagnostics_result(compare(primary_text, secondary_text), format)
    "validate" =>
      diagnostics_result(validate(primary_text, secondary_text), format)
    "example" => { exit_code: 0, output: generate_example(primary_text), }
    _ => { exit_code: 2, output: cli_usage(), }
  }
}
