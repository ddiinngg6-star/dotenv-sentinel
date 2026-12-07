///|
fn codes(diagnostics : Array[@dotenv-sentinel.Diagnostic]) -> Array[String] {
  let result : Array[String] = []
  for d in diagnostics {
    result.push(d.code)
  }
  result
}

///|
test "parse handles comments export quotes empty and duplicates" {
  let parsed = @dotenv-sentinel.parse(
    "# comment\n\nexport APP_ENV=prod # inline\nEMPTY=\nSINGLE='a b'\nDOUBLE=\"x\\ny\"\nAPP_ENV=dev\n",
  )
  assert_eq(parsed.entries.length(), 5)
  assert_eq(parsed.entries[0].key, "APP_ENV")
  assert_eq(parsed.entries[0].value, "prod")
  assert_eq(parsed.entries[1].value, "")
  assert_eq(parsed.entries[2].value, "a b")
  assert_eq(parsed.entries[3].value, "x\ny")
  assert_eq(codes(parsed.diagnostics), ["duplicate-key"])
  assert_eq(parsed.diagnostics[0].line, 7)
}

///|
test "parse reports invalid lines keys and quotes without echoing values" {
  let parsed = @dotenv-sentinel.parse(
    "NOT_AN_ASSIGNMENT\n1BAD=secret-value\nBROKEN=\"unterminated\n",
  )
  assert_eq(codes(parsed.diagnostics), [
    "invalid-line", "invalid-key", "unterminated-quote",
  ])
  let report = @dotenv-sentinel.render_text(parsed.diagnostics)
  assert_eq(report.contains("secret-value"), false)
  assert_eq(report.contains("unterminated"), true)
}

///|
test "compare reports drift and possible secret in example" {
  let diagnostics = @dotenv-sentinel.compare(
    "APP_ENV=prod\nPORT=\nEXTRA=1\n", "APP_ENV=dev\nPORT=8080\nDATABASE_URL=\nAPI_KEY=sk-live-123456789\n",
  )
  let found = codes(diagnostics)
  assert_eq(found.contains("empty-value"), true)
  assert_eq(found.contains("missing-key"), true)
  assert_eq(found.contains("possible-secret-in-example"), true)
  assert_eq(found.contains("extra-key"), true)
  let report = @dotenv-sentinel.render_json(diagnostics)
  assert_eq(report.contains("sk-live-123456789"), false)
  assert_eq(report.contains("possible-secret-in-example"), true)
}

///|
test "validate schema types required default deprecated and secret" {
  let schema =
    #|{
    #|  "fields": {
    #|    "PORT": { "type": "port", "required": true },
    #|    "MODE": { "type": "enum", "values": ["dev", "prod"], "required": true },
    #|    "DEBUG": { "type": "bool", "default": "false" },
    #|    "RATIO": { "type": "float" },
    #|    "COUNT": { "type": "int" },
    #|    "HOME_URL": { "type": "url" },
    #|    "API_KEY": { "type": "string", "required": true, "secret": true },
    #|    "OLD_FLAG": { "type": "bool", "deprecated": true }
    #|  }
    #|}
  let diagnostics = @dotenv-sentinel.validate(
    "PORT=70000\nMODE=stage\nRATIO=1.5e3\nCOUNT=42\nHOME_URL=https://example.com\nAPI_KEY=abc123\nOLD_FLAG=true\nUNKNOWN=1\n",
    schema,
  )
  let found = codes(diagnostics)
  assert_eq(found.contains("type-mismatch"), true)
  assert_eq(found.contains("weak-secret"), true)
  assert_eq(found.contains("deprecated-key"), true)
  assert_eq(found.contains("unknown-key"), true)
  assert_eq(found.contains("missing-required"), false)
  let report = @dotenv-sentinel.render_markdown(diagnostics)
  assert_eq(report.contains("abc123"), false)
  assert_eq(report.contains("API_KEY"), true)
}

///|
test "validate reports missing required and schema errors safely" {
  let missing = @dotenv-sentinel.validate(
    "", "{\"fields\":{\"TOKEN\":{\"type\":\"string\",\"required\":true,\"secret\":true}}}",
  )
  assert_eq(codes(missing), ["missing-required"])
  let invalid = @dotenv-sentinel.validate("A=1\n", "{not json")
  assert_eq(codes(invalid).contains("schema-parse-error"), true)
  let unknown_type = @dotenv-sentinel.validate(
    "A=1\n", "{\"A\":{\"type\":\"uuid\"}}",
  )
  assert_eq(codes(unknown_type).contains("schema-unknown-type"), true)
}

///|
test "generate example copies keys only" {
  let example = @dotenv-sentinel.generate_example(
    "APP_ENV=prod\nAPI_KEY=real-secret-value\nAPP_ENV=dev\n",
  )
  assert_eq(example.contains("APP_ENV="), true)
  assert_eq(example.contains("API_KEY="), true)
  assert_eq(example.contains("real-secret-value"), false)
  assert_eq(example.contains("prod"), false)
}

///|
test "reports render text json and markdown" {
  let diagnostics = @dotenv-sentinel.compare("A=1\n", "A=1\nB=2\n")
  assert_eq(
    @dotenv-sentinel.render_text(diagnostics).contains("missing-key"),
    true,
  )
  assert_eq(
    @dotenv-sentinel.render_json(diagnostics).contains("\"ok\": false"),
    true,
  )
  assert_eq(
    @dotenv-sentinel.render_markdown(diagnostics).contains("| Severity |"),
    true,
  )
  assert_eq(@dotenv-sentinel.render([], "json").contains("\"ok\": true"), true)
}

///|
test "cli pure core handles check validate example demo and usage" {
  let check = @dotenv-sentinel.run_cli(
    ["check", "--format", "json"],
    "A=1\n",
    "A=1\nB=2\n",
  )
  assert_eq(check.exit_code, 1)
  assert_eq(check.output.contains("missing-key"), true)
  let validate = @dotenv-sentinel.run_cli(
    ["validate"],
    "PORT=8080\n",
    "{\"PORT\":{\"type\":\"port\",\"required\":true}}",
  )
  assert_eq(validate.exit_code, 0)
  let example = @dotenv-sentinel.run_cli(["example"], "A=secret\n", "")
  assert_eq(example.exit_code, 0)
  assert_eq(example.output.contains("secret"), false)
  let demo = @dotenv-sentinel.run_cli(["demo"], "", "")
  assert_eq(demo.exit_code, 1)
  assert_eq(demo.output.contains("demo-secret-value"), false)
  let usage = @dotenv-sentinel.run_cli(["nope"], "", "")
  assert_eq(usage.exit_code, 2)
}
