///|
priv enum LinkTarget {
  Mapped(LeafShares)
  Retire
  Unmapped
}

///|
priv struct IssuedCell {
  row : String
  column : String
  rounded : String
  ticks : Int64
}

///|
fn IssuedCell::identity(self : IssuedCell) -> Json {
  {
    "row": Json::string(self.row),
    "column": Json::string(self.column),
    "rounded": Json::string(self.rounded),
  }
}

///|
priv struct Contribution {
  source : IssuedCell
  ticks : Int64
  divided : Bool
}

///|
fn Contribution::json(self : Contribution) -> Json {
  let record : Map[String, Json] = {
    "row": Json::string(self.source.row),
    "column": Json::string(self.source.column),
    "rounded": Json::string(self.source.rounded),
  }
  if self.divided {
    record["allocated"] = Json::string(format_decimal(self.ticks))
  }
  Json::object(record)
}

///|
fn read_links(
  object : Map[String, Json],
  key : String,
  old : Axis,
  current : Axis,
) -> Array[LinkTarget] raise RequestError {
  let path = "/links/" + key
  let indexes : Map[String, LinkTarget] = Map([])
  let values = match object.get(key) {
    None => []
    Some(value) => array_at(value, path)
  }
  if values.length() > old.nodes.length() {
    raise Invalid(path, "too many leaf links")
  }
  for item in values {
    let entry = object_at(item, path)
    only_fields(entry, ["from", "to", "split"], path)
    let from = string_field(entry, "from", path)
    ignore(leaf_index(old, from, path))
    if indexes.contains(from) {
      raise Invalid(path, "duplicate link for " + from)
    }
    indexes[from] = match (entry.get("to"), entry.get("split")) {
      (Some(Null), None) => Retire
      (Some(String(to)), None) =>
        Mapped(LeafShares::direct(leaf_index(current, to, path)))
      (None, Some(parts)) =>
        Mapped(read_split(current, parts, path + "/" + from + "/split"))
      _ => raise Invalid(path, "provide exactly one of to or split for " + from)
    }
  }
  old.nodes.map(node => {
    match indexes.get(node.id) {
      Some(explicit) => explicit
      None =>
        match current.by_id.get(node.id) {
          Some(index) if current.leaf[index] =>
            Mapped(LeafShares::direct(index))
          _ => Unmapped
        }
    }
  })
}

///|
fn carried_values(
  old : Plan,
  current : Plan,
  issued : Array[Json],
  row_links : Array[LinkTarget],
  column_links : Array[LinkTarget],
) -> (Map[(Int32, Int32), Array[Contribution]], Array[Json], Int32) raise RequestError {
  let allowed : Map[(Int32, Int32), Bool] = Map([])
  for cell in current.cells {
    allowed[(cell.row, cell.column)] = true
  }
  let carry : Map[(Int32, Int32), Array[Contribution]] = Map([])
  let retired : Array[Json] = []
  let mut split_count = 0
  let mut count = 0
  for i, cell in old.cells {
    let item = object_at(issued[i], "/previous/report/cells")
    let rounded = string_field(item, "rounded", "/previous/report/cells")
    let value : IssuedCell = {
      row: old.rows.nodes[cell.row].id,
      column: old.columns.nodes[cell.column].id,
      rounded,
      ticks: parse_ticks(rounded, decimal_limit, "/previous/report/cells"),
    }
    let row = row_links[cell.row]
    let column = column_links[cell.column]
    match (row, column) {
      (Retire, _) | (_, Retire) => retired.push(value.identity())
      (Mapped(r), Mapped(c)) => {
        let parts = r.parts.length() * c.parts.length()
        count = count + parts
        if count > max_carried_parts {
          raise Invalid(
            "/links", "at most 8192 carried contributions are supported",
          )
        }
        let divided = parts > 1
        if divided {
          split_count = split_count + 1
        }
        let allocations = apportion(r, c, value.ticks / old.step)
        for allocation in allocations {
          let key = (allocation.row, allocation.column)
          if !allowed.contains(key) {
            raise Invalid(
              "/links",
              "mapped coordinate is missing from the current explicit cells: " +
              current.rows.nodes[allocation.row].id +
              "/" +
              current.columns.nodes[allocation.column].id,
            )
          }
          let contribution : Contribution = {
            source: value,
            ticks: allocation.units * old.step,
            divided,
          }
          match carry.get(key) {
            Some(group) => group.push(contribution)
            None => carry[key] = [contribution]
          }
        }
      }
      _ =>
        raise Invalid(
          "/links",
          "missing mapping for old cell " + value.row + "/" + value.column,
        )
    }
  }
  (carry, retired, split_count)
}

///|
fn prepare_reissue(
  old_source : String,
  old_answer : String,
  new_source : String,
  mapping : String,
) -> (Json, Json) raise RequestError {
  let (old_status, old_result) = checked_answer(old_source, old_answer)
  if old_status != "rounded" {
    raise Invalid(
      "/previous", "a previously verified rounded table is required",
    )
  }
  let old = prepare(decode_request(old_source))
  let request = decode_request(new_source)
  if !request.previous.is_empty() {
    raise Invalid(
      "/previous", "the revision baseline is derived from the old report and links",
    )
  }
  let current = prepare(request)
  let links = parse_object(
    mapping,
    request_character_limit,
    "/links",
    preserve_numbers=true,
  )
  only_fields(links, ["version", "rows", "columns"], "/links")
  match required(links, "version", "/links") {
    Number(value, repr=_) if value == 1.0 => ()
    _ => raise Invalid("/links/version", "only schema version 1 is supported")
  }
  let row_links = read_links(links, "rows", old.rows, current.rows)
  let col_links = read_links(links, "columns", old.columns, current.columns)
  let old_table = object_at(
    required(old_result, "result", ""),
    "/previous/result",
  )
  let issued = array_at(
    required(old_table, "cells", "/previous/result"),
    "/previous/result/cells",
  )
  let (carry, retired, split_count) = carried_values(
    old, current, issued, row_links, col_links,
  )
  let prior : Array[Json] = []
  let carried : Array[Json] = []
  let added : Array[Json] = []
  let mut merged = 0
  for cell in current.cells {
    let row = current.rows.nodes[cell.row].id
    let column = current.columns.nodes[cell.column].id
    match carry.get((cell.row, cell.column)) {
      None =>
        added.push({ "row": Json::string(row), "column": Json::string(column) })
      Some(group) => {
        let mut total = 0L
        for contribution in group {
          total = total + contribution.ticks
        }
        if total < -decimal_limit || total > decimal_limit {
          raise Invalid(
            "/previous", "merged prior value exceeds the supported magnitude",
          )
        }
        if group.length() > 1 {
          merged = merged + 1
        }
        let rounded = format_decimal(total)
        prior.push({
          "row": Json::string(row),
          "column": Json::string(column),
          "rounded": Json::string(rounded),
        })
        carried.push({
          "row": Json::string(row),
          "column": Json::string(column),
          "previous": Json::string(rounded),
          "from": Json::array(group.map(Contribution::json)),
        })
      }
    }
  }
  let derived = parse_object(new_source, request_character_limit, "")
  derived["previous"] = Json::array(prior)
  if optional_string(derived, "priority", "") is None {
    derived["priority"] = Json::string("stability")
  }
  let counts : Map[String, Json] = {
    "carried": Json::number(carried.length().to_double()),
    "merged": Json::number(merged.to_double()),
    "retired": Json::number(retired.length().to_double()),
    "added": Json::number(added.length().to_double()),
  }
  if split_count > 0 {
    counts["split"] = Json::number(split_count.to_double())
  }
  let lineage : Json = {
    "carried": Json::array(carried),
    "retired": Json::array(retired),
    "added": Json::array(added),
    "counts": Json::object(counts),
  }
  (Json::object(derived), lineage)
}

///|
let reissue_character_limit : Int32 = 8_000_000

///|
/// Verifies the old table, migrates its issued values and solves the new table.
pub fn reissue_json(
  old_source : String,
  old_answer : String,
  new_source : String,
  mapping : String,
) -> String {
  let reply : Json = try {
    let (derived, lineage) = prepare_reissue(
      old_source, old_answer, new_source, mapping,
    )
    let solved = parse_object(
      solve_json(derived.stringify()),
      report_character_limit,
      "/outcome",
    )
    let status = string_field(solved, "status", "/outcome")
    if status == "invalid" {
      raise Invalid("/outcome", string_field(solved, "message", "/outcome"))
    }
    {
      "version": 1,
      "status": "reissued",
      "request": derived,
      "outcome": Json::object(solved),
      "lineage": lineage,
    }
  } catch {
    Invalid(path, message) => encode_error(path, message)
  }
  let result = reply.stringify()
  if result.length() >= reissue_character_limit {
    encode_error("/reissue", "reissued report exceeds the output limit").stringify()
  } else {
    result
  }
}

///|
/// Reconstructs the old-to-new lineage and checks the new outcome's witness.
pub fn verify_reissue_json(
  old_source : String,
  old_answer : String,
  new_source : String,
  mapping : String,
  answer : String,
) -> String {
  let reply : Json = try {
    let (derived, lineage) = prepare_reissue(
      old_source, old_answer, new_source, mapping,
    )
    let record = parse_object(answer, reissue_character_limit, "/reissue")
    only_fields(
      record,
      ["version", "status", "request", "outcome", "lineage"],
      "/reissue",
    )
    match required(record, "version", "/reissue") {
      Number(value, repr=_) if value == 1.0 => ()
      _ =>
        raise Invalid("/reissue/version", "only schema version 1 is supported")
    }
    if string_field(record, "status", "/reissue") != "reissued" {
      raise Invalid("/reissue/status", "expected a reissued report")
    }
    if required(record, "request", "/reissue") != derived ||
      required(record, "lineage", "/reissue") != lineage {
      raise Invalid(
        "/reissue/lineage", "the recorded links or carried values differ from the original",
      )
    }
    let outcome = required(record, "outcome", "/reissue")
    let (kind, _) = checked_answer(derived.stringify(), outcome.stringify())
    { "version": 1, "status": "verified", "verified": Json::string(kind) }
  } catch {
    Invalid(path, message) => encode_error(path, message)
  }
  reply.stringify()
}
