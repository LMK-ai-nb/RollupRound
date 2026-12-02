///|
fn make_axis(ids : Array[String]) -> Array[AxisNode] {
  let nodes : Array[AxisNode] = [{ id: "root", parent: None, target: None, }]
  for id in ids {
    nodes.push({ id, parent: Some("root"), target: None, })
  }
  nodes
}

///|
fn sample_request(cells : Array[Cell]) -> Request {
  {
    step: "1",
    rows: make_axis(["a", "b"]),
    columns: make_axis(["x", "y"]),
    cells,
    total: None,
    midpoint: Even,
    total_policy: Nearest,
    previous: [],
    priority: Accuracy,
  }
}

///|
test "nested axes aggregate signed values through the root" {
  let q = sample_request([
    { row: "a", column: "x", value: "-0.2", locked: None, },
    { row: "b", column: "y", value: "0.7", locked: None, },
  ])
  let rows : Array[AxisNode] = [
    { id: "b", parent: Some("team"), target: None, },
    { id: "team", parent: Some("root"), target: Some("0"), },
    { id: "root", parent: None, target: None, },
    { id: "a", parent: Some("team"), target: None, },
  ]
  let plan = prepare({ ..q, rows, })
  let team = plan.rows.by_id["team"]
  assert_eq(plan.row_margins[team].raw, 500_000_000L)
  assert_eq(plan.row_margins[team].base, -1L)
  assert_eq(plan.row_margins[team].lower, 0L)
  assert_eq(plan.row_margins[team].upper, 0L)
  assert_eq(plan.total, 0L)
}

///|
test "invalid graph and coordinates produce explicit model errors" {
  let q = sample_request([])
  let invalid = [
    {
      ..q,
      rows: [
        { id: "root", parent: None, target: None, },
        { id: "a", parent: Some("b"), target: None, },
        { id: "b", parent: Some("a"), target: None, },
      ],
    },
    {
      ..q,
      rows: [
        { id: "root", parent: None, target: None, },
        { id: "root", parent: None, target: None, },
      ],
    },
    { ..q, cells: [{ row: "root", column: "y", value: "1", locked: None, }], },
    {
      ..q,
      cells: [{ row: "a", column: "x", value: "0.2", locked: Some("2"), }],
    },
    { ..q, total: Some("0.1"), },
  ]
  for request in invalid {
    let rejected = try {
      validate_request(request)
      false
    } catch {
      Invalid(_, _) => true
    }
    assert_true(rejected)
  }
}
