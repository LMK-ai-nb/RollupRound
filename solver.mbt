///|
pub(all) struct CellResult {
  row : String
  column : String
  raw : String
  rounded : String
  change : String
  locked : Bool
  previous : String?
  changed_from_previous : Bool?
}

///|
pub(all) struct MarginResult {
  id : String
  parent : String?
  raw : String
  rounded : String
  lower : String
  upper : String
  pinned : Bool
}

///|
pub(all) struct DualLabel {
  vertex : String
  first : Int64
  second : Int64
}

///|
pub(all) struct RoundingReport {
  step : String
  total : String
  absolute_error : String
  priority : Priority
  previous_cells : Int32
  changed_cells : Int32
  preferred_failure : FailedTotal?
  dual : Array[DualLabel]
  cells : Array[CellResult]
  rows : Array[MarginResult]
  columns : Array[MarginResult]
}

///|
pub(all) struct CutEdge {
  from : String
  to : String
  capacity : Int32
}

///|
pub(all) struct CutProof {
  source_side : Array[String]
  crossing : Array[CutEdge]
  capacity : Int32
  partial_flow : Array[Int32]
}

///|
pub(all) struct FailedTotal {
  total : String
  required_units : Int32
  routed_units : Int32
  deficit_units : Int32
  cut : CutProof
}

///|
pub(all) struct Conflict {
  attempts : Array[FailedTotal]
}

///|
pub(all) enum Outcome {
  Rounded(RoundingReport)
  Infeasible(Conflict)
}

///|
priv struct Arc {
  from : Int32
  to : Int32
  lower : Int32
  upper : Int32
  cost : Cost
}

///|
priv struct Blueprint {
  count : Int32
  supply_vertex : Int32
  demand_vertex : Int32
  extra : Int32
  arcs : Array[Arc]
  cell_start : Int32
  names : Array[String]
}

///|
fn change_cost(previous : Int64, current : Int64) -> Int64 {
  if previous == current {
    0L
  } else {
    1L
  }
}

///|
fn Blueprint::make(plan : Plan) -> Blueprint {
  let arcs : Array[Arc] = []
  let offset = plan.rows.nodes.length()
  let names = plan.rows.nodes.map(node => "rows/" + node.id) +
    plan.columns.nodes.map(node => "columns/" + node.id)
  names.push("supply")
  names.push("demand")
  for i, node in plan.rows.nodes {
    if node.parent >= 0 {
      let margin = plan.row_margins[i]
      arcs.push({
        from: node.parent,
        to: i,
        lower: (margin.lower - margin.base).to_int(),
        upper: (margin.upper - margin.base).to_int(),
        cost: zero_cost,
      })
    }
  }
  for i, node in plan.columns.nodes {
    if node.parent >= 0 {
      let margin = plan.column_margins[i]
      arcs.push({
        from: offset + i,
        to: offset + node.parent,
        lower: (margin.lower - margin.base).to_int(),
        upper: (margin.upper - margin.base).to_int(),
        cost: zero_cost,
      })
    }
  }
  let cell_start = arcs.length()
  for cell in plan.cells {
    let (lower, upper) = match cell.locked {
      Some(units) => {
        let extra = (units - cell.floor).to_int()
        (extra, extra)
      }
      None => (0, (cell.ceil - cell.floor).to_int())
    }
    let floor_ticks = cell.floor * plan.step
    let remainder = cell.value - floor_ticks
    let error_delta = plan.step - 2L * remainder
    let changed_delta = match cell.previous {
      None => 0L
      Some(old) =>
        change_cost(old, cell.ceil * plan.step) - change_cost(old, floor_ticks)
    }
    let cost = match plan.priority {
      Accuracy => { first: error_delta, second: changed_delta, }
      Stability => { first: changed_delta, second: error_delta, }
    }
    arcs.push({ from: cell.row, to: offset + cell.column, lower, upper, cost, })
  }
  {
    count: offset + plan.columns.nodes.length(),
    supply_vertex: plan.rows.root,
    demand_vertex: offset + plan.columns.root,
    extra: (plan.total - plan.row_margins[plan.rows.root].base).to_int(),
    arcs,
    cell_start,
    names,
  }
}

///|
priv struct ReducedEdge {
  from : Int32
  to : Int32
  capacity : Int32
  cost : Cost
}

///|
priv struct Reduction {
  edges : Array[ReducedEdge]
  required : Int32
}

///|
fn Blueprint::reduction(self : Blueprint) -> Reduction {
  let balance = Array::make(self.count, 0)
  balance[self.supply_vertex] = self.extra
  balance[self.demand_vertex] = -self.extra
  let edges : Array[ReducedEdge] = []
  for arc in self.arcs {
    balance[arc.from] = balance[arc.from] - arc.lower
    balance[arc.to] = balance[arc.to] + arc.lower
    edges.push({
      from: arc.from,
      to: arc.to,
      capacity: arc.upper - arc.lower,
      cost: arc.cost,
    })
  }
  let mut required = 0
  for i, units in balance {
    if units > 0 {
      edges.push({ from: self.count, to: i, capacity: units, cost: zero_cost, })
      required = required + units
    } else if units < 0 {
      edges.push({
        from: i,
        to: self.count + 1,
        capacity: -units,
        cost: zero_cost,
      })
    }
  }
  { edges, required, }
}

///|
fn Blueprint::describe_cut(
  self : Blueprint,
  reduced : Reduction,
  side : Array[Bool],
  partial_flow : Array[Int32],
) -> CutProof {
  let source_side : Array[String] = []
  let crossing : Array[CutEdge] = []
  let mut capacity = 0
  for i, name in self.names {
    if side[i] {
      source_side.push(name)
    }
  }
  for edge in reduced.edges {
    if side[edge.from] && !side[edge.to] {
      capacity = capacity + edge.capacity
      crossing.push({
        from: self.names[edge.from],
        to: self.names[edge.to],
        capacity: edge.capacity,
      })
    }
  }
  { source_side, crossing, capacity, partial_flow, }
}

///|
priv enum Routing {
  Complete(Array[Int32], Array[DualLabel])
  Stalled(FailedTotal)
}

///|
fn Blueprint::route(self : Blueprint, total : String) -> Routing {
  let source = self.count
  let sink = source + 1
  let network = Network::new(self.count + 2)
  let reduced = self.reduction()
  let positions = reduced.edges.map(edge => {
    network.connect(edge.from, edge.to, edge.capacity, edge.cost)
  })
  let sent = network.send(source, sink, reduced.required)
  if sent < reduced.required {
    let partial_flow = reduced.edges.mapi((i, edge) => {
      edge.capacity - network.edges[edge.from][positions[i]].capacity
    })
    let cut = self.describe_cut(
      reduced,
      network.reachable(source),
      partial_flow,
    )
    return Stalled({
      total,
      required_units: reduced.required,
      routed_units: sent,
      deficit_units: reduced.required - sent,
      cut,
    })
  }
  let picks : Array[Int32] = []
  for i in self.cell_start..<self.arcs.length() {
    let arc = self.arcs[i]
    picks.push(arc.upper - network.edges[arc.from][positions[i]].capacity)
  }
  let potentials = network.labels()
  let dual : Array[DualLabel] = []
  for i in 0..<self.count {
    dual.push({
      vertex: self.names[i],
      first: potentials[i].first,
      second: potentials[i].second,
    })
  }
  Complete(picks, dual)
}

///|
fn rollup_units(axis : Axis, units : Array[Int64]) -> Unit {
  for i = axis.order.length() - 1; i > 0; i = i - 1 {
    let node = axis.order[i]
    let parent = axis.nodes[node].parent
    units[parent] = units[parent] + units[node]
  }
}

///|
fn summarize_axis(
  axis : Axis,
  limits : Array[Margin],
  units : Array[Int64],
  step : Int64,
) -> Array[MarginResult] {
  rollup_units(axis, units)
  axis.nodes.mapi((i, node) => {
    let bound = limits[i]
    let parent = if node.parent < 0 {
      None
    } else {
      Some(axis.nodes[node.parent].id)
    }
    {
      id: node.id,
      parent,
      raw: format_decimal(bound.raw),
      rounded: format_decimal(units[i] * step),
      lower: format_decimal(bound.lower * step),
      upper: format_decimal(bound.upper * step),
      pinned: node.target is Some(_) || node.parent < 0,
    }
  })
}

///|
fn make_report(
  plan : Plan,
  picks : Array[Int32],
  preferred_failure : FailedTotal?,
  dual : Array[DualLabel],
) -> RoundingReport {
  let row_units = Array::make(plan.rows.nodes.length(), 0L)
  let col_units = Array::make(plan.columns.nodes.length(), 0L)
  let rows : Array[CellResult] = []
  let mut absolute_error = 0L
  let mut previous_cells = 0
  let mut changed_cells = 0
  for i, info in plan.cells {
    let units = info.floor + picks[i].to_int64()
    let ticks = units * plan.step
    let delta = ticks - info.value
    absolute_error = absolute_error + (if delta < 0L { -delta } else { delta })
    row_units[info.row] = row_units[info.row] + units
    col_units[info.column] = col_units[info.column] + units
    let changed = info.previous.map(old => old != ticks)
    if changed is Some(value) {
      previous_cells = previous_cells + 1
      if value {
        changed_cells = changed_cells + 1
      }
    }
    rows.push({
      row: plan.rows.nodes[info.row].id,
      column: plan.columns.nodes[info.column].id,
      raw: format_decimal(info.value),
      rounded: format_decimal(ticks),
      change: format_decimal(delta),
      locked: info.locked is Some(_),
      previous: info.previous.map(format_decimal),
      changed_from_previous: changed,
    })
  }
  {
    step: format_decimal(plan.step),
    total: format_decimal(plan.total * plan.step),
    absolute_error: format_decimal(absolute_error),
    priority: plan.priority,
    previous_cells,
    changed_cells,
    preferred_failure,
    dual,
    cells: rows,
    rows: summarize_axis(plan.rows, plan.row_margins, row_units, plan.step),
    columns: summarize_axis(
      plan.columns,
      plan.column_margins,
      col_units,
      plan.step,
    ),
  }
}

///|
/// Optimizes the two objectives lexicographically under both trees' margins.
pub fn solve(request : Request) -> Outcome raise RequestError {
  let failures : Array[FailedTotal] = []
  for plan in candidate_plans(request) {
    let total = format_decimal(plan.total * plan.step)
    match Blueprint::make(plan).route(total) {
      Complete(picks, dual) =>
        return Rounded(make_report(plan, picks, failures.get(0), dual))
      Stalled(failure) => failures.push(failure)
    }
  }
  Infeasible({ attempts: failures, })
}
