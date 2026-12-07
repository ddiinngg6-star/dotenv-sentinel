///|
/// One field in a dotenv schema.
#derive(Eq, Debug)
pub(all) struct SchemaField {
  key : String
  required : Bool
  type_name : String
  default_value : String?
  secret : Bool
  deprecated : Bool
  enum_values : Array[String]
}

///|
/// Result of parsing a JSON schema document.
#derive(Eq, Debug)
pub(all) struct SchemaResult {
  fields : Array[SchemaField]
  diagnostics : Array[Diagnostic]
}

///|
fn json_string(value : Json?) -> String? {
  match value {
    Some(String(s)) => Some(s)
    _ => None
  }
}

///|
fn json_bool(value : Json?, default : Bool) -> Bool {
  match value {
    Some(True) => true
    Some(False) => false
    _ => default
  }
}

///|
fn schema_diag(code : String, key : String, message : String) -> Diagnostic {
  diagnostic("error", code, key, 0, message)
}

///|
/// Parse a JSON schema.
///
/// Accepted shapes:
///
/// ```json
/// { "fields": { "PORT": { "type": "port", "required": true } } }
/// ```
///
/// or the same field map at the top level. Supported field options are
/// `type`, `required`, `default`, `secret`, `deprecated`, and `values`
/// (for `enum`). Unknown types and malformed options are diagnostics, not
/// exceptions, and schema values are never echoed in messages.
pub fn parse_schema(schema_text : String) -> SchemaResult {
  let fields : Array[SchemaField] = []
  let diagnostics : Array[Diagnostic] = []
  let root = @json.parse(schema_text[:], reject_duplicate_keys=true) catch {
    _ => {
      diagnostics.push(
        schema_diag("schema-parse-error", "", "schema is not valid JSON"),
      )
      return { fields, diagnostics, }
    }
  }
  let field_map : Map[String, Json] = match root {
    Object(obj) =>
      match obj.get("fields") {
        Some(Object(fields_obj)) => fields_obj
        Some(_) => {
          diagnostics.push(
            schema_diag(
              "schema-invalid", "", "schema field \"fields\" must be an object",
            ),
          )
          return { fields, diagnostics, }
        }
        None => obj
      }
    _ => {
      diagnostics.push(
        schema_diag("schema-invalid", "", "schema root must be a JSON object"),
      )
      return { fields, diagnostics, }
    }
  }
  for key, raw_field in field_map {
    if !valid_key(key) {
      diagnostics.push(
        schema_diag("schema-invalid-key", "", "schema contains an invalid key"),
      )
      continue
    }
    let field_obj : Map[String, Json] = match raw_field {
      Object(obj) => obj
      _ => {
        diagnostics.push(
          schema_diag(
            "schema-invalid-field", key, "schema field must be a JSON object",
          ),
        )
        continue
      }
    }
    let type_name = match json_string(field_obj.get("type")) {
      Some(t) => t.to_lower()
      None => "string"
    }
    let known_type = type_name == "string" ||
      type_name == "int" ||
      type_name == "float" ||
      type_name == "bool" ||
      type_name == "port" ||
      type_name == "url" ||
      type_name == "enum"
    if !known_type {
      diagnostics.push(
        schema_diag(
          "schema-unknown-type", key, "schema type must be string, int, float, bool, port, url, or enum",
        ),
      )
      continue
    }
    let enum_values : Array[String] = []
    match field_obj.get("values") {
      Some(Array(values)) =>
        for value in values {
          match value {
            String(s) => enum_values.push(s)
            _ =>
              diagnostics.push(
                schema_diag(
                  "schema-invalid-values", key, "enum values must be strings",
                ),
              )
          }
        }
      Some(_) =>
        diagnostics.push(
          schema_diag(
            "schema-invalid-values", key, "enum values must be an array of strings",
          ),
        )
      None => ()
    }
    if type_name == "enum" && enum_values.length() == 0 {
      diagnostics.push(
        schema_diag(
          "schema-invalid-values", key, "enum schema field must declare at least one value",
        ),
      )
      continue
    }
    let default_value = match field_obj.get("default") {
      Some(String(s)) => Some(s)
      Some(Number(n, ..)) => Some(n.to_string())
      Some(True) => Some("true")
      Some(False) => Some("false")
      Some(_) => {
        diagnostics.push(
          schema_diag(
            "schema-invalid-default", key, "schema default must be a string, number, or boolean",
          ),
        )
        None
      }
      None => None
    }
    fields.push({
      key,
      required: json_bool(field_obj.get("required"), false),
      type_name,
      default_value,
      secret: json_bool(field_obj.get("secret"), false),
      deprecated: json_bool(field_obj.get("deprecated"), false),
      enum_values,
    })
  }
  { fields, diagnostics, }
}

///|
fn is_int_text(value : String) -> Bool {
  let chars = value.to_array()
  if chars.length() == 0 {
    return false
  }
  let mut i = 0
  if chars[0] == '+' || chars[0] == '-' {
    i = 1
  }
  if i >= chars.length() {
    return false
  }
  while i < chars.length() {
    if !chars[i].is_ascii_digit() {
      return false
    }
    i = i + 1
  }
  true
}

///|
fn parse_small_int(value : String) -> Int32? {
  if !is_int_text(value) {
    return None
  }
  let chars = value.to_array()
  let mut i = 0
  let mut sign = 1
  if chars[0] == '+' {
    i = 1
  } else if chars[0] == '-' {
    sign = -1
    i = 1
  }
  let mut result = 0
  while i < chars.length() {
    result = result * 10 + (chars[i].to_int() - '0'.to_int())
    if result > 1000000 {
      return None
    }
    i = i + 1
  }
  Some(sign * result)
}

///|
fn is_float_text(value : String) -> Bool {
  let lower = value.to_lower()
  if lower == "nan" ||
    lower == "inf" ||
    lower == "+inf" ||
    lower == "-inf" ||
    lower == "infinity" {
    return false
  }
  let chars = value.to_array()
  if chars.length() == 0 {
    return false
  }
  let mut i = 0
  if chars[0] == '+' || chars[0] == '-' {
    i = 1
  }
  let mut digits = 0
  while i < chars.length() && chars[i].is_ascii_digit() {
    digits = digits + 1
    i = i + 1
  }
  if i < chars.length() && chars[i] == '.' {
    i = i + 1
    while i < chars.length() && chars[i].is_ascii_digit() {
      digits = digits + 1
      i = i + 1
    }
  }
  if digits == 0 {
    return false
  }
  if i < chars.length() && (chars[i] == 'e' || chars[i] == 'E') {
    i = i + 1
    if i < chars.length() && (chars[i] == '+' || chars[i] == '-') {
      i = i + 1
    }
    let mut exp_digits = 0
    while i < chars.length() && chars[i].is_ascii_digit() {
      exp_digits = exp_digits + 1
      i = i + 1
    }
    if exp_digits == 0 {
      return false
    }
  }
  i == chars.length()
}

///|
fn is_bool_text(value : String) -> Bool {
  let lower = value.to_lower()
  lower == "true" ||
  lower == "false" ||
  lower == "1" ||
  lower == "0" ||
  lower == "yes" ||
  lower == "no" ||
  lower == "on" ||
  lower == "off"
}

///|
fn is_url_text(value : String) -> Bool {
  if value.contains(" ") || value.contains("\t") {
    return false
  }
  let schemes = ["http://", "https://", "ws://", "wss://", "ftp://"]
  for scheme in schemes {
    if value.to_lower().has_prefix(scheme) {
      let rest = value[scheme.length():].to_owned()
      return !rest.is_empty() &&
        !rest.has_prefix("/") &&
        !rest.has_prefix("?") &&
        !rest.has_prefix("#")
    }
  }
  false
}

///|
fn value_matches_type(field : SchemaField, value : String) -> Bool {
  match field.type_name {
    "string" => true
    "int" => is_int_text(value)
    "float" => is_float_text(value)
    "bool" => is_bool_text(value)
    "port" =>
      match parse_small_int(value) {
        Some(port) => port >= 1 && port <= 65535
        None => false
      }
    "url" => is_url_text(value)
    "enum" => field.enum_values.contains(value)
    _ => false
  }
}

///|
/// Validate dotenv text against a JSON schema.
///
/// Required fields may be satisfied by a schema default. Deprecated keys
/// that are still present produce warnings. Secret fields are checked for
/// presence and basic strength without printing their values; a non-empty
/// default for a secret field is reported because defaults tend to be
/// committed to source control.
pub fn validate(env_text : String, schema_text : String) -> Array[Diagnostic] {
  let env = parse(env_text)
  let schema = parse_schema(schema_text)
  let diagnostics : Array[Diagnostic] = []
  for d in env.diagnostics {
    diagnostics.push(d)
  }
  for d in schema.diagnostics {
    diagnostics.push(d)
  }
  let env_by_key = entry_map(env.entries)
  let schema_keys : Map[String, Bool] = Map([])
  for field in schema.fields {
    schema_keys.set(field.key, true)
    if field.secret {
      match field.default_value {
        Some(default) =>
          if !default.is_empty() {
            diagnostics.push(
              diagnostic(
                "warning",
                "secret-default",
                field.key,
                0,
                "secret field declares a default value; remove it from the schema",
              ),
            )
          }
        None => ()
      }
    }
    match env_by_key.get(field.key) {
      Some(entry) => {
        if field.deprecated {
          diagnostics.push(
            diagnostic(
              "warning",
              "deprecated-key",
              field.key,
              entry.line,
              "key is deprecated in the schema",
            ),
          )
        }
        if entry.value.is_empty() {
          if field.required && field.default_value is None {
            diagnostics.push(
              diagnostic(
                "error",
                "empty-required",
                field.key,
                entry.line,
                "required key has an empty value",
              ),
            )
          }
        } else if !value_matches_type(field, entry.value) {
          diagnostics.push(
            diagnostic(
              "error",
              "type-mismatch",
              field.key,
              entry.line,
              "value does not match schema type \{field.type_name}",
            ),
          )
        }
        if field.secret && !entry.value.is_empty() && entry.value.length() < 8 {
          diagnostics.push(
            diagnostic(
              "warning",
              "weak-secret",
              field.key,
              entry.line,
              "secret value is shorter than 8 characters",
            ),
          )
        }
      }
      None =>
        match field.default_value {
          Some(default) =>
            if !default.is_empty() && !value_matches_type(field, default) {
              diagnostics.push(
                diagnostic(
                  "error",
                  "invalid-default",
                  field.key,
                  0,
                  "schema default does not match schema type \{field.type_name}",
                ),
              )
            }
          None =>
            if field.required {
              diagnostics.push(
                diagnostic(
                  "error",
                  "missing-required",
                  field.key,
                  0,
                  "required key is missing",
                ),
              )
            }
        }
    }
  }
  for entry in last_entries(env.entries) {
    if !schema_keys.contains(entry.key) {
      diagnostics.push(
        diagnostic(
          "warning",
          "unknown-key",
          entry.key,
          entry.line,
          "key is not declared in the schema",
        ),
      )
    }
  }
  diagnostics
}
