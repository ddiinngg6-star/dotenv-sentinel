///|
fn positional_args(args : Array[String]) -> Array[String] {
  let result : Array[String] = []
  let mut i = 1
  while i < args.length() {
    if args[i] == "--format" {
      i = i + 2
    } else if args[i].has_prefix("--format=") {
      i = i + 1
    } else {
      result.push(args[i])
      i = i + 1
    }
  }
  result
}

///|
async fn read_required(path : String) -> String? {
  let text = @fs.read_text(path) catch {
    _ => {
      @stdio.stderr.text.write("error: cannot read file: \{path}\n")
      return None
    }
  }
  Some(text)
}

///|
/// Native CLI entry point. The library core stays target-independent; this
/// package owns argument handling, file IO, printing, and exit codes.
async fn main {
  let all_args = @env.args()
  let args : Array[String] = []
  let mut i = 1
  while i < all_args.length() {
    args.push(all_args[i])
    i = i + 1
  }
  if args.length() == 0 {
    println(@lib.cli_usage())
    @env.exit(2)
  }
  let command = args[0].to_lower()
  if command == "help" ||
    command == "--help" ||
    command == "-h" ||
    command == "demo" {
    let result = @lib.run_cli(args, "", "")
    @stdio.stdout.text.write(result.output)
    @env.exit(result.exit_code)
  }
  let files = positional_args(args)
  let needed = if command == "example" { 1 } else { 2 }
  if (
      command != "check" &&
      command != "diff" &&
      command != "validate" &&
      command != "example"
    ) ||
    files.length() != needed {
    @stdio.stderr.text.write(@lib.cli_usage())
    @env.exit(2)
  }
  let primary = match read_required(files[0]) {
    Some(text) => text
    None => {
      @env.exit(2)
      ""
    }
  }
  let secondary = if needed == 2 {
    match read_required(files[1]) {
      Some(text) => text
      None => {
        @env.exit(2)
        ""
      }
    }
  } else {
    ""
  }
  let result = @lib.run_cli(args, primary, secondary)
  @stdio.stdout.text.write(result.output)
  @env.exit(result.exit_code)
}
