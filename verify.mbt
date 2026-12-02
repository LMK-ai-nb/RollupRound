///|
let report_character_limit : Int32 = 5_000_000

///|
fn proof_integer(
  value : Json,
  limit : Int32,
  path : String,
) -> Int32 raise RequestError {
  match value {
    Number(number, repr=_) if number >= 0.0 && number <= limit.to_double() => {
      let integer = number.to_int()
      if number == integer.to_double() {
        return integer
      }
    }
    _ => ()
  }
  raise Invalid(path, "expected a nonnegative integer inside the proof bound")
}

///|
fn potential_value(text : String, path : String) -> Int64 raise RequestError {
  if text.length() > 20 {
    raise Invalid(path, "potential exceeds the magnitude limit")
  }
  let ticks = @string.parse_int64(text) catch {
    _ => raise Invalid(path, "expected a signed integer string")
  }
  // A simple residual path has fewer than 514 edges, each with magnitude
  // at most 10^15. Bound imported labels before computing differences.
  if ticks < -1_000_000_000_000_000_000L || ticks > 1_000_000_000_000_000_000L {
    raise Invalid(path, "potential exceeds the magnitude limit")
  }
  ticks
}

///|
fn check_failure(
  plan : Plan,
  supplied : Json,
) -> FailedTotal raise RequestError {
  let path = "/conflict/attempt"
  let report = object_at(supplied, path)
  let witness = object_at(required(report, "cut", path), path + "/cut")
  let blueprint = Blueprint::make(plan)
  let reduced = blueprint.reduction()
  let source = blueprint.count
  let sink = source + 1
  let side = Array::make(blueprint.names.length(), false)
  let positions : Map[String, Int32] = Map([])
  for i, name in blueprint.names {
    positions[name] = i
  }
  let listed = array_at(
    required(witness, "source_side", path),
    path + "/source_side",
  )
  if listed.length() > side.length() {
    raise Invalid(path, "too many vertices in the cut")
  }
  for item in listed {
    let name = string_at(item, path + "/source_side")
    match positions.get(name) {
      Some(index) if !side[index] => side[index] = true
      _ => raise Invalid(path, "unknown or duplicate cut vertex")
    }
  }
  if !side[source] || side[sink] {
    raise Invalid(path, "the cut must separate supply from demand")
  }
  let amounts = array_at(
    required(witness, "partial_flow", path),
    path + "/partial_flow",
  )
  if amounts.length() != reduced.edges.length() {
    raise Invalid(path, "partial flow must cover every reduced edge")
  }
  let flow : Array[Int32] = []
  let net = Array::make(side.length(), 0)
  for i, edge in reduced.edges {
    let amount = proof_integer(
      amounts[i],
      edge.capacity,
      path + "/partial_flow",
    )
    flow.push(amount)
    net[edge.from] = net[edge.from] + amount
    net[edge.to] = net[edge.to] - amount
  }
  let cut = blueprint.describe_cut(reduced, side, flow)
  if cut.capacity >= reduced.required {
    raise Invalid(path, "the cut does not prove a capacity shortfall")
  }
  for i, value in net {
    let expected = if i == source {
      cut.capacity
    } else if i == sink {
      -cut.capacity
    } else {
      0
    }
    if value != expected {
      raise Invalid(
        path, "partial flow fails conservation or does not attain the cut",
      )
    }
  }
  let expected : FailedTotal = {
    total: format_decimal(plan.total * plan.step),
    required_units: reduced.required,
    routed_units: cut.capacity,
    deficit_units: reduced.required - cut.capacity,
    cut,
  }
  if supplied != encode_failed_total(expected) {
    raise Invalid(path, "reported conflict fields differ from the verified cut")
  }
  expected
}

///|
fn read_choices(
  plan : Plan,
  cells : Array[Json],
) -> Array[Int32] raise RequestError {
  if cells.length() != plan.cells.length() {
    raise Invalid("/result/cells", "report must cover every model cell")
  }
  let picks : Array[Int32] = []
  for i, cell in plan.cells {
    let path = "/result/cells/" + i.to_string()
    let actual = object_at(cells[i], path)
    let rounded = parse_ticks(
      string_field(actual, "rounded", path),
      decimal_limit,
      path + "/rounded",
    )
    let low = cell.floor * plan.step
    let high = cell.ceil * plan.step
    if rounded != low && rounded != high {
      raise Invalid(path, "reported rounding is outside the cell bracket")
    }
    picks.push(if rounded == low { 0 } else { 1 })
  }
  picks
}

///|
fn read_dual(
  blueprint : Blueprint,
  input : Array[Json],
) -> Array[DualLabel] raise RequestError {
  if input.length() != blueprint.count {
    raise Invalid(
      "/result/dual", "one potential is required per original vertex",
    )
  }
  let result : Array[DualLabel] = []
  for i, item in input {
    let path = "/result/dual/" + i.to_string()
    let object = object_at(item, path)
    let vertex = string_field(object, "vertex", path)
    if vertex != blueprint.names[i] {
      raise Invalid(path, "vertices must use the result order")
    }
    let first = potential_value(
      string_field(object, "first", path),
      path + "/first",
    )
    let second = potential_value(
      string_field(object, "second", path),
      path + "/second",
    )
    result.push({ vertex, first, second, })
  }
  result
}

///|
fn check_minimum(
  plan : Plan,
  blueprint : Blueprint,
  picks : Array[Int32],
  dual : Array[DualLabel],
) -> Unit raise RequestError {
  let rows = Array::make(plan.rows.nodes.length(), 0L)
  let columns = Array::make(plan.columns.nodes.length(), 0L)
  for i, cell in plan.cells {
    let increment = picks[i].to_int64()
    rows[cell.row] = rows[cell.row] + increment
    columns[cell.column] = columns[cell.column] + increment
  }
  rollup_units(plan.rows, rows)
  rollup_units(plan.columns, columns)
  if rows[plan.rows.root] != blueprint.extra.to_int64() ||
    columns[plan.columns.root] != blueprint.extra.to_int64() {
    raise Invalid("/result/total", "rounded cells miss the grand total")
  }
  let offset = rows.length()
  let cost = dual.map(label => {
    let value : Cost = { first: label.first, second: label.second, }
    value
  })
  for i, arc in blueprint.arcs {
    let selected = if i >= blueprint.cell_start {
      picks[i - blueprint.cell_start]
    } else if arc.from < offset {
      rows[arc.to].to_int()
    } else {
      columns[arc.from - offset].to_int()
    }
    if selected < arc.lower || selected > arc.upper {
      raise Invalid(
        "/result/cells", "the selected table violates a cell lock or subtotal bound",
      )
    }
    let reduced = arc.cost.plus(cost[arc.from]).minus(cost[arc.to])
    if (selected < arc.upper && reduced.before(zero_cost)) ||
      (selected > arc.lower && zero_cost.before(reduced)) {
      raise Invalid(
        "/result/dual", "negative residual cost invalidates optimality",
      )
    }
  }
}

///|
fn check_report(
  plans : Array[Plan],
  supplied : Json,
) -> Unit raise RequestError {
  let path = "/result"
  let object = object_at(supplied, path)
  let total = string_field(object, "total", path)
  let mut chosen = -1
  for i, plan in plans {
    if total == format_decimal(plan.total * plan.step) {
      chosen = i
    }
  }
  if chosen < 0 {
    raise Invalid(path + "/total", "reported total is not a legal candidate")
  }
  let preferred_failure = if chosen == 0 {
    None
  } else {
    Some(check_failure(plans[0], required(object, "preferred_failure", path)))
  }
  let plan = plans[chosen]
  let blueprint = Blueprint::make(plan)
  let picks = read_choices(
    plan,
    array_at(required(object, "cells", path), path + "/cells"),
  )
  let dual = read_dual(
    blueprint,
    array_at(required(object, "dual", path), path + "/dual"),
  )
  check_minimum(plan, blueprint, picks, dual)
  if supplied !=
    encode_report(make_report(plan, picks, preferred_failure, dual)) {
    raise Invalid(path, "reported values differ from the verified table")
  }
}

///|
fn checked_answer(
  source : String,
  answer : String,
) -> (String, Map[String, Json]) raise RequestError {
  let plans = candidate_plans(decode_request(source))
  let object = parse_object(answer, report_character_limit, "/answer")
  match required(object, "version", "") {
    Number(value, repr=_) if value == 1.0 => ()
    _ => raise Invalid("/version", "only schema version 1 is supported")
  }
  let kind = string_field(object, "status", "")
  match kind {
    "rounded" => {
      only_fields(object, ["version", "status", "result"], "")
      check_report(plans, required(object, "result", ""))
    }
    "infeasible" => {
      only_fields(object, ["version", "status", "conflict"], "")
      let failure = object_at(required(object, "conflict", ""), "/conflict")
      only_fields(failure, ["attempts"], "/conflict")
      let attempts = array_at(
        required(failure, "attempts", "/conflict"),
        "/conflict/attempts",
      )
      if attempts.length() != plans.length() {
        raise Invalid(
          "/conflict/attempts", "every allowed total needs a certificate",
        )
      }
      for i, plan in plans {
        ignore(check_failure(plan, attempts[i]))
      }
    }
    _ => raise Invalid("/status", "expected a rounded or infeasible report")
  }
  (kind, object)
}

///|
/// Checks a result against its request by verifying flow and residual
/// inequalities. Does not run the minimum-cost search.
pub fn verify_json(source : String, answer : String) -> String {
  let status : Json = try {
    let (kind, _) = checked_answer(source, answer)
    { "version": 1, "status": "verified", "verified": Json::string(kind) }
  } catch {
    Invalid(path, reason) => encode_error(path, reason)
  }
  status.stringify()
}
