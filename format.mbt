///|
let request_character_limit : Int32 = 2_000_000

///|
let invalid_json_message = "invalid JSON, duplicated object key, or excessive nesting"

///|
// Keep the request depth limit independent of the standard parser's options.
fn check_json_depth(source : String, path : String) -> Unit raise RequestError {
  let mut depth = 0
  let mut in_string = false
  let mut escaped = false
  for ch in source {
    if in_string {
      if escaped {
        escaped = false
      } else if ch == '\\' {
        escaped = true
      } else if ch == '"' {
        in_string = false
      }
    } else {
      match ch {
        '"' => in_string = true
        '[' | '{' => {
          depth += 1
          if depth > 20 {
            raise Invalid(path, invalid_json_message)
          }
        }
        ']' | '}' => depth -= 1
        _ => ()
      }
    }
  }
}

///|
fn parse_object(
  source : String,
  limit : Int32,
  path : String,
  preserve_numbers~ : Bool = false,
) -> Map[String, Json] raise RequestError {
  if source.length() > limit {
    raise Invalid(path, "JSON exceeds the input character limit")
  }
  check_json_depth(source, path)
  let value = @json.parse(
    source,
    reject_duplicate_keys=true,
    preserve_number_repr=preserve_numbers,
  ) catch {
    _ => raise Invalid(path, invalid_json_message)
  }
  object_at(value, path)
}

///|
fn object_at(
  value : Json,
  path : String,
) -> Map[String, Json] raise RequestError {
  match value {
    Object(object) => object
    _ => raise Invalid(path, "expected an object")
  }
}

///|
fn only_fields(
  object : Map[String, Json],
  names : Array[String],
  path : String,
) -> Unit raise RequestError {
  for key, _ in object {
    if !names.contains(key) {
      raise Invalid(path + "/" + key, "unknown field")
    }
  }
}

///|
fn required(
  object : Map[String, Json],
  key : String,
  path : String,
) -> Json raise RequestError {
  match object.get(key) {
    Some(value) => value
    None => raise Invalid(path + "/" + key, "missing field")
  }
}

///|
fn string_at(value : Json, path : String) -> String raise RequestError {
  match value {
    String(text) => text
    _ => raise Invalid(path, "expected a string")
  }
}

///|
fn string_field(
  object : Map[String, Json],
  key : String,
  path : String,
) -> String raise RequestError {
  string_at(required(object, key, path), path + "/" + key)
}

///|
fn optional_string(
  object : Map[String, Json],
  key : String,
  path : String,
) -> String? raise RequestError {
  match object.get(key) {
    None | Some(Null) => None
    Some(value) => Some(string_at(value, path + "/" + key))
  }
}

///|
fn array_at(value : Json, path : String) -> Array[Json] raise RequestError {
  match value {
    Array(items) => items
    _ => raise Invalid(path, "expected an array")
  }
}

///|
fn decode_axis(
  value : Json,
  path : String,
) -> Array[AxisNode] raise RequestError {
  let items = array_at(value, path)
  if items.length() < 1 || items.length() > axis_limit {
    raise Invalid(path, "expected one to 256 nodes")
  }
  let nodes : Array[AxisNode] = []
  for i, item in items {
    let at = path + "/" + i.to_string()
    let object = object_at(item, at)
    only_fields(object, ["id", "parent", "target"], at)
    nodes.push({
      id: string_field(object, "id", at),
      parent: optional_string(object, "parent", at),
      target: optional_string(object, "target", at),
    })
  }
  nodes
}

///|
fn decode_cells(value : Json) -> Array[Cell] raise RequestError {
  let items = array_at(value, "/cells")
  if items.length() > cell_count_limit {
    raise Invalid("/cells", "at most 4096 cells are supported")
  }
  let result : Array[Cell] = []
  for i, item in items {
    let at = "/cells/" + i.to_string()
    let object = object_at(item, at)
    only_fields(object, ["row", "column", "value", "locked"], at)
    result.push({
      row: string_field(object, "row", at),
      column: string_field(object, "column", at),
      value: string_field(object, "value", at),
      locked: optional_string(object, "locked", at),
    })
  }
  result
}

///|
fn decode_previous(
  object : Map[String, Json],
) -> Array[PreviousCell] raise RequestError {
  let items = match object.get("previous") {
    None => return []
    Some(value) => array_at(value, "/previous")
  }
  if items.length() > cell_count_limit {
    raise Invalid("/previous", "at most 4096 prior cells are supported")
  }
  let previous : Array[PreviousCell] = []
  for i, value in items {
    let path = "/previous/" + i.to_string()
    let cell = object_at(value, path)
    only_fields(cell, ["row", "column", "rounded"], path)
    previous.push({
      row: string_field(cell, "row", path),
      column: string_field(cell, "column", path),
      rounded: string_field(cell, "rounded", path),
    })
  }
  previous
}

///|
/// Reads a v1 JSON request. Decimal quantities use strings on every target.
pub fn decode_request(source : String) -> Request raise RequestError {
  let object = parse_object(source, request_character_limit, "")
  only_fields(
    object,
    [
      "version", "step", "rows", "columns", "cells", "midpoint", "total", "total_policy",
      "previous", "priority",
    ],
    "",
  )
  match required(object, "version", "") {
    Number(value, repr=_) if value == 1.0 => ()
    _ => raise Invalid("/version", "only schema version 1 is supported")
  }
  let midpoint = match optional_string(object, "midpoint", "") {
    None | Some("even") => Even
    Some("away") => AwayFromZero
    _ => raise Invalid("/midpoint", "expected even or away")
  }
  let total_policy = match optional_string(object, "total_policy", "") {
    None | Some("nearest") => Nearest
    Some("nearest_feasible") => NearestFeasible
    _ => raise Invalid("/total_policy", "expected nearest or nearest_feasible")
  }
  let priority = match optional_string(object, "priority", "") {
    None | Some("accuracy") => Accuracy
    Some("stability") => Stability
    _ => raise Invalid("/priority", "expected accuracy or stability")
  }
  {
    step: string_field(object, "step", ""),
    rows: decode_axis(required(object, "rows", ""), "/rows"),
    columns: decode_axis(required(object, "columns", ""), "/columns"),
    cells: decode_cells(required(object, "cells", "")),
    total: optional_string(object, "total", ""),
    midpoint,
    total_policy,
    previous: decode_previous(object),
    priority,
  }
}

///|
fn optional_json(text : String?) -> Json {
  match text {
    Some(value) => Json::string(value)
    None => Json::null()
  }
}

///|
fn encode_cell(item : CellResult) -> Json {
  {
    "row": Json::string(item.row),
    "column": Json::string(item.column),
    "raw": Json::string(item.raw),
    "rounded": Json::string(item.rounded),
    "change": Json::string(item.change),
    "locked": Json::boolean(item.locked),
    "previous": optional_json(item.previous),
    "changed_from_previous": match item.changed_from_previous {
      None => Json::null()
      Some(changed) => Json::boolean(changed)
    },
  }
}

///|
fn encode_margin(item : MarginResult) -> Json {
  {
    "id": Json::string(item.id),
    "parent": optional_json(item.parent),
    "raw": Json::string(item.raw),
    "rounded": Json::string(item.rounded),
    "lower": Json::string(item.lower),
    "upper": Json::string(item.upper),
    "pinned": Json::boolean(item.pinned),
  }
}

///|
fn encode_report(report : RoundingReport) -> Json {
  {
    "step": Json::string(report.step),
    "total": Json::string(report.total),
    "absolute_error": Json::string(report.absolute_error),
    "priority": if report.priority is Accuracy {
      Json::string("accuracy")
    } else {
      Json::string("stability")
    },
    "previous_cells": Json::number(report.previous_cells.to_double()),
    "dual": Json::array(
      report.dual.map(label => {
        let item : Json = {
          "vertex": Json::string(label.vertex),
          "first": Json::string(label.first.to_string()),
          "second": Json::string(label.second.to_string()),
        }
        item
      }),
    ),
    "changed_cells": Json::number(report.changed_cells.to_double()),
    "preferred_failure": match report.preferred_failure {
      None => Json::null()
      Some(failure) => encode_failed_total(failure)
    },
    "cells": Json::array(report.cells.map(encode_cell)),
    "rows": Json::array(report.rows.map(encode_margin)),
    "columns": Json::array(report.columns.map(encode_margin)),
  }
}

///|
fn encode_failed_total(conflict : FailedTotal) -> Json {
  {
    "total": Json::string(conflict.total),
    "required_units": Json::number(conflict.required_units.to_double()),
    "routed_units": Json::number(conflict.routed_units.to_double()),
    "deficit_units": Json::number(conflict.deficit_units.to_double()),
    "cut": {
      "source_side": Json::array(conflict.cut.source_side.map(Json::string)),
      "crossing": Json::array(
        conflict.cut.crossing.map(edge => {
          let item : Json = {
            "from": Json::string(edge.from),
            "to": Json::string(edge.to),
            "capacity": Json::number(edge.capacity.to_double()),
          }
          item
        }),
      ),
      "capacity": Json::number(conflict.cut.capacity.to_double()),
      "partial_flow": Json::array(
        conflict.cut.partial_flow.map(amount => Json::number(amount.to_double())),
      ),
    },
  }
}

///|
fn encode_error(path : String, message : String) -> Json {
  {
    "version": 1,
    "status": "invalid",
    "path": Json::string(path),
    "message": Json::string(message),
  }
}

///|
/// Produces a rounded table, a feasibility failure, or a request error.
pub fn solve_json(source : String) -> String {
  let value : Json = try {
    match solve(decode_request(source)) {
      Rounded(report) =>
        { "version": 1, "status": "rounded", "result": encode_report(report) }
      Infeasible(conflict) =>
        {
          "version": 1,
          "status": "infeasible",
          "conflict": {
            "attempts": Json::array(conflict.attempts.map(encode_failed_total)),
          },
        }
    }
  } catch {
    Invalid(path, message) => encode_error(path, message)
  }
  value.stringify()
}
