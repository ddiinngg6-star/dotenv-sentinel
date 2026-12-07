# dotenv-sentinel

`dotenv-sentinel` is a MoonBit tool for checking dotenv drift without
leaking values. It compares `.env` with `.env.example`, validates `.env`
against a small JSON schema, reports findings as text/JSON/Markdown, and
generates an `.env.example` draft that contains key names only.

Reports contain severity, code, key name, line number, and a value-free
message. They never include the parsed values.

## Install

This repository is a MoonBit module:

```bash
git clone https://github.com/ddiinngg6-star/dotenv-sentinel.git
cd dotenv-sentinel
moon test
```

The library core is target-independent. The file CLI in `cmd/main` is a
native executable because it uses MoonBit async file IO.

## Quick start

Run the built-in demo:

```bash
moon run cmd/main -- demo
```

Check an env file against its example:

```bash
moon run cmd/main -- check examples/.env examples/.env.example
moon run cmd/main -- check --format json examples/.env examples/.env.example
moon run cmd/main -- diff --format markdown examples/.env examples/.env.example
```

Validate against a schema:

```bash
moon run cmd/main -- validate examples/.env examples/schema.json
```

Generate an example draft from an env file:

```bash
moon run cmd/main -- example examples/.env
```

Exit codes: `0` means clean, `1` means findings were reported, and `2`
means usage or file error.

## Library API

```moonbit nocheck
///|
let diagnostics = @lib.compare(env_text, example_text)

///|
let report = @lib.render_json(diagnostics)

///|
let example = @lib.generate_example(env_text)
```

Main entry points:

- `parse(text)` parses dotenv text into entries and diagnostics.
- `compare(env_text, example_text)` reports missing keys, extra keys, empty
  values, duplicate keys, parse problems, and likely real secrets in the
  example file.
- `parse_schema(schema_text)` parses the JSON schema format below.
- `validate(env_text, schema_text)` validates required fields and types.
- `render_text`, `render_json`, `render_markdown`, and `render` format
  diagnostics.
- `generate_example(env_text)` emits key names with empty placeholders.
- `run_cli(args, primary_text, secondary_text)` is the pure CLI core used by
  `cmd/main` and tests.

## Schema format

```json
{
  "fields": {
    "APP_ENV": {
      "type": "enum",
      "values": ["dev", "test", "prod"],
      "required": true
    },
    "PORT": { "type": "port", "required": true, "default": "8080" },
    "DATABASE_URL": { "type": "url" },
    "API_KEY": { "type": "string", "required": true, "secret": true },
    "OLD_FLAG": { "type": "bool", "deprecated": true }
  }
}
```

Supported types are `string`, `int`, `float`, `bool`, `port`, `url`, and
`enum`. A field may also declare `required`, `default`, `secret`,
`deprecated`, and `values` for enums. The same field map may be placed at
the top level instead of under `fields`.

## Design boundaries

- Single-line dotenv syntax only: comments, blank lines, `export` prefix,
  unquoted values, single-quoted values, double-quoted values with common
  escapes, empty values, duplicate keys, and inline comments after unquoted
  values.
- No variable expansion, multiline quoted values, YAML/TOML config, remote
  secret-manager integration, or automatic fixing of real `.env` files.
- Secret detection in `.env.example` is heuristic. It catches common token
  prefixes and long values under secret-like key names, but it is not a
  substitute for a dedicated secret scanner.
- The CLI reads local files on the native target. The pure library functions
  accept strings so they can be reused from other MoonBit targets.

## AI assistance disclosure

This project was developed with AI assistance for code generation,
interface design, testing, and documentation. The maintainer is responsible
for reviewing the code, explaining the technical choices, and verifying the
results before submission or release.
