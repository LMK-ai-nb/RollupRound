///|
pub(all) enum CsvSection {
  Cells
  Rows
  Columns
}

///|
fn CsvSection::field(self : CsvSection) -> String {
  match self {
    Cells => "cells"
    Rows => "rows"
    Columns => "columns"
  }
}

///|
fn CsvSection::headers(self : CsvSection) -> Array[String] {
  match self {
    Cells =>
      [
        "row", "column", "raw", "rounded", "change", "locked", "previous", "changed_from_previous",
      ]
    Rows | Columns =>
      ["id", "parent", "raw", "rounded", "lower", "upper", "pinned"]
  }
}

///|
fn csv_line(out : StringBuilder, fields : Array[String]) -> Unit {
  for index, field in fields {
    if index > 0 {
      out.write_char(',')
    }
    out.write_char('"')
    for ch in field {
      if ch == '"' {
        out.write_char('"')
      }
      out.write_char(ch)
    }
    out.write_char('"')
  }
  out.write_string("\r\n")
}

///|
fn csv_values(
  object : Map[String, Json],
  headers : Array[String],
  path : String,
) -> Array[String] raise RequestError {
  let fields : Array[String] = []
  for key in headers {
    let text = match required(object, key, path) {
      String(s) => s
      True => "true"
      False => "false"
      Null => ""
      _ =>
        raise Invalid(path, "unexpected non-text field in the verified report")
    }
    fields.push(text)
  }
  fields
}

///|
/// Exports one section of a rounded report. Input, table and proof are checked
/// before any CSV is produced. Decimal text is preserved.
pub fn export_csv(
  source : String,
  answer : String,
  section : CsvSection,
) -> String raise RequestError {
  let (status, envelope) = checked_answer(source, answer)
  if status != "rounded" {
    raise Invalid("/status", "an infeasible result has no table to export")
  }
  let report = object_at(required(envelope, "result", ""), "/result")
  let key = section.field()
  let path = "/result/" + key
  let records = array_at(required(report, key, "/result"), path)
  let headers = section.headers()
  let out = StringBuilder()
  csv_line(out, headers)
  for item in records {
    csv_line(out, csv_values(object_at(item, path), headers, path))
  }
  out.to_string()
}

///|
/// A JSON envelope for hosts that need structured export errors.
pub fn export_csv_json(
  source : String,
  answer : String,
  section : String,
) -> String {
  let envelope : Json = try {
    let chosen = match section {
      "cells" => Cells
      "rows" => Rows
      "columns" => Columns
      _ => raise Invalid("/section", "expected cells, rows, or columns")
    }
    {
      "status": "csv",
      "content": Json::string(export_csv(source, answer, chosen)),
    }
  } catch {
    Invalid(path, message) => encode_error(path, message)
  }
  envelope.stringify()
}
