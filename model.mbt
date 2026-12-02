///|
/// An axis is one rooted tree. Only leaves can hold cells; a non-root node can
/// pin its rounded subtotal. IDs are stable across input ordering.
pub(all) struct AxisNode {
  id : String
  parent : String?
  target : String?
}

///|
/// An omitted coordinate has an exact value of zero. A lock must be an
/// admissible rounded value at the requested step.
pub(all) struct Cell {
  row : String
  column : String
  value : String
  locked : String?
}

///|
pub(all) enum TotalPolicy {
  Nearest
  NearestFeasible
}

///|
pub(all) struct PreviousCell {
  row : String
  column : String
  rounded : String
}

///|
pub(all) enum Priority {
  Accuracy
  Stability
}

///|
pub(all) struct Request {
  step : String
  rows : Array[AxisNode]
  columns : Array[AxisNode]
  cells : Array[Cell]
  total : String?
  midpoint : Midpoint
  total_policy : TotalPolicy
  previous : Array[PreviousCell]
  priority : Priority
}

///|
let cell_limit : Int64 = 1_000_000_000_000_000L

///|
let axis_limit : Int32 = 256

///|
let cell_count_limit : Int32 = 4096

///|
let depth_limit : Int32 = 32

///|
priv struct Node {
  id : String
  parent : Int32
  target : String?
}

///|
priv struct Axis {
  nodes : Array[Node]
  by_id : Map[String, Int32]
  leaf : Array[Bool]
  order : Array[Int32]
  root : Int32
}

///|
priv struct ModelCell {
  row : Int32
  column : Int32
  value : Int64
  floor : Int64
  ceil : Int64
  locked : Int64?
  previous : Int64?
}

///|
priv struct Margin {
  raw : Int64
  base : Int64
  lower : Int64
  upper : Int64
}

///|
priv struct Plan {
  step : Int64
  rows : Axis
  columns : Axis
  cells : Array[ModelCell]
  row_margins : Array[Margin]
  column_margins : Array[Margin]
  total : Int64
  priority : Priority
}

///|
/// Checks decimal syntax, shape, and local bounds before a solve. Network
/// feasibility across both axes is evaluated by the solver.
pub fn validate_request(request : Request) -> Unit raise RequestError {
  ignore(prepare(request))
}

///|
fn valid_id(text : String) -> Bool {
  if text.length() == 0 || text.length() > 64 {
    return false
  }
  for ch in text {
    if !((ch >= 'a' && ch <= 'z') ||
      (ch >= 'A' && ch <= 'Z') ||
      (ch >= '0' && ch <= '9') ||
      ch == '_' ||
      ch == '-') {
      return false
    }
  }
  true
}

///|
fn compile_axis(
  input : Array[AxisNode],
  label : String,
) -> Axis raise RequestError {
  if input.length() < 1 || input.length() > axis_limit {
    raise Invalid(label, "expected one to 256 nodes")
  }
  let sorted = input.copy()
  sorted.sort_by((a, b) => a.id.compare(b.id))
  let by_id : Map[String, Int32] = Map([])
  for i, node in sorted {
    if !valid_id(node.id) {
      raise Invalid(
        label + "/" + i.to_string(),
        "identifier must contain one to 64 ASCII letters, digits, underscores or dashes",
      )
    }
    if by_id.contains(node.id) {
      raise Invalid(label + "/" + node.id, "duplicate axis identifier")
    }
    by_id[node.id] = i
  }
  let nodes : Array[Node] = []
  let children : Array[Array[Int32]] = Array::makei(sorted.length(), _ => [])
  let mut root = -1
  for i, node in sorted {
    let path = label + "/" + node.id
    let parent = match node.parent {
      None => {
        if root >= 0 {
          raise Invalid(label, "only one root is allowed")
        }
        if node.target is Some(_) {
          raise Invalid(path, "root target belongs in the total field")
        }
        root = i
        -1
      }
      Some(id) =>
        match by_id.get(id) {
          Some(index) => index
          None => raise Invalid(path, "unknown parent " + id)
        }
    }
    if parent >= 0 {
      children[parent].push(i)
    }
    nodes.push({ id: node.id, parent, target: node.target, })
  }
  if root < 0 {
    raise Invalid(label, "a root is required")
  }
  let order = [root]
  let depth = Array::make(nodes.length(), 0)
  for cursor = 0; cursor < order.length(); cursor = cursor + 1 {
    let node = order[cursor]
    for child in children[node] {
      depth[child] = depth[node] + 1
      if depth[child] > depth_limit {
        raise Invalid(label, "axis depth exceeds 32")
      }
      order.push(child)
    }
  }
  if order.length() != nodes.length() {
    raise Invalid(label, "every node must connect to the root; cycle detected")
  }
  let leaf = children.map(group => group.is_empty())
  { nodes, by_id, leaf, order, root, }
}

///|
fn leaf_index(
  axis : Axis,
  id : String,
  path : String,
) -> Int32 raise RequestError {
  match axis.by_id.get(id) {
    Some(index) if axis.leaf[index] => index
    Some(_) => raise Invalid(path, "cell coordinate must refer to a leaf")
    None => raise Invalid(path, "unknown coordinate " + id)
  }
}

///|
fn pinned_units(
  text : String,
  step : Int64,
  bounds : Bracket,
  path : String,
) -> Int64 raise RequestError {
  let ticks = parse_ticks(text, decimal_limit, path)
  if ticks % step != 0L {
    raise Invalid(path, "locked value must be an exact multiple of the step")
  }
  let units = ticks / step
  if units < bounds.floor || units > bounds.ceil {
    raise Invalid(path, "locked value is outside the two admissible roundings")
  }
  units
}

///|
fn compile_previous(
  input : Array[PreviousCell],
  rows : Axis,
  columns : Axis,
) -> Map[(Int32, Int32), Int64] raise RequestError {
  if input.length() > cell_count_limit {
    raise Invalid("previous", "at most 4096 prior cells are supported")
  }
  let previous : Map[(Int32, Int32), Int64] = Map([])
  for i, cell in input {
    let at = "previous/" + i.to_string()
    let row = leaf_index(rows, cell.row, at + "/row")
    let column = leaf_index(columns, cell.column, at + "/column")
    let key = (row, column)
    if previous.contains(key) {
      raise Invalid(at, "duplicate previous coordinate")
    }
    previous[key] = parse_ticks(cell.rounded, decimal_limit, at + "/rounded")
  }
  previous
}

///|
fn compile_cells(
  input : Array[Cell],
  rows : Axis,
  columns : Axis,
  step : Int64,
  previous : Map[(Int32, Int32), Int64],
) -> Array[ModelCell] raise RequestError {
  if input.length() > cell_count_limit {
    raise Invalid("cells", "at most 4096 cells are supported")
  }
  let result : Array[ModelCell] = []
  let mut matched = 0
  for i, cell in input {
    let index = "cells/" + i.to_string()
    let row = leaf_index(rows, cell.row, index + "/row")
    let column = leaf_index(columns, cell.column, index + "/column")
    let value = parse_ticks(cell.value, cell_limit, index + "/value")
    let bounds = bracket(value, step)
    let locked = match cell.locked {
      None => None
      Some(text) => Some(pinned_units(text, step, bounds, index + "/locked"))
    }
    let prior = previous.get((row, column))
    if prior is Some(_) {
      matched = matched + 1
    }
    result.push({
      row,
      column,
      value,
      floor: bounds.floor,
      ceil: bounds.ceil,
      locked,
      previous: prior,
    })
  }
  result.sort_by((a, b) => {
    if a.row == b.row {
      a.column - b.column
    } else {
      a.row - b.row
    }
  })
  for i in 1..<result.length() {
    let a = result[i - 1]
    let b = result[i]
    if a.row == b.row && a.column == b.column {
      raise Invalid(
        "cells",
        "duplicate coordinate " +
        rows.nodes[a.row].id +
        "/" +
        columns.nodes[a.column].id,
      )
    }
  }
  if matched != previous.length() {
    raise Invalid(
      "previous", "every previous coordinate must exist in current cells",
    )
  }
  result
}

///|
fn compile_margins(
  axis : Axis,
  cells : Array[ModelCell],
  column : Bool,
  step : Int64,
  total : Int64,
) -> Array[Margin] raise RequestError {
  let raw = Array::make(axis.nodes.length(), 0L)
  let base = Array::make(axis.nodes.length(), 0L)
  for cell in cells {
    let i = if column { cell.column } else { cell.row }
    raw[i] = raw[i] + cell.value
    base[i] = base[i] + cell.floor
  }
  for cursor = axis.order.length() - 1; cursor > 0; cursor = cursor - 1 {
    let node = axis.order[cursor]
    let parent = axis.nodes[node].parent
    raw[parent] = raw[parent] + raw[node]
    base[parent] = base[parent] + base[node]
  }
  let label = if column { "columns" } else { "rows" }
  let margins : Array[Margin] = []
  for i, node in axis.nodes {
    let bounds = bracket(raw[i], step)
    let fixed = if i == axis.root {
      Some(total)
    } else {
      match node.target {
        None => None
        Some(text) =>
          Some(
            pinned_units(text, step, bounds, label + "/" + node.id + "/target"),
          )
      }
    }
    let (lower, upper) = match fixed {
      None => (bounds.floor, bounds.ceil)
      Some(units) => (units, units)
    }
    margins.push({ raw: raw[i], base: base[i], lower, upper, })
  }
  margins
}

///|
fn prepare(request : Request) -> Plan raise RequestError {
  let step = parse_step(request.step)
  let rows = compile_axis(request.rows, "rows")
  let columns = compile_axis(request.columns, "columns")
  let previous = compile_previous(request.previous, rows, columns)
  let cells = compile_cells(request.cells, rows, columns, step, previous)
  let mut raw_total = 0L
  for cell in cells {
    raw_total = raw_total + cell.value
  }
  let total = match request.total {
    None => nearest(raw_total, step, request.midpoint)
    Some(text) => pinned_units(text, step, bracket(raw_total, step), "total")
  }
  let row_margins = compile_margins(rows, cells, false, step, total)
  let column_margins = compile_margins(columns, cells, true, step, total)
  {
    step,
    rows,
    columns,
    cells,
    row_margins,
    column_margins,
    total,
    priority: request.priority,
  }
}

///|
fn Plan::with_total(self : Plan, total : Int64) -> Plan {
  let row_margins = self.row_margins.copy()
  let column_margins = self.column_margins.copy()
  let row_root = self.rows.root
  let column_root = self.columns.root
  row_margins[row_root] = {
    ..row_margins[row_root],
    lower: total,
    upper: total,
  }
  column_margins[column_root] = {
    ..column_margins[column_root],
    lower: total,
    upper: total,
  }
  { ..self, row_margins, column_margins, total, }
}

///|
fn candidate_plans(request : Request) -> Array[Plan] raise RequestError {
  let preferred = prepare(request)
  if request.total is Some(_) || request.total_policy is Nearest {
    return [preferred]
  }
  let bounds = bracket(
    preferred.row_margins[preferred.rows.root].raw,
    preferred.step,
  )
  if bounds.floor == bounds.ceil {
    return [preferred]
  }
  let other = if preferred.total == bounds.floor {
    bounds.ceil
  } else {
    bounds.floor
  }
  [preferred, preferred.with_total(other)]
}
