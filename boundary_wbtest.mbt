///|
fn deep_row_tree(depth : Int32) -> Array[AxisNode] {
  let tree : Array[AxisNode] = [{ id: "root", parent: None, target: None, }]
  let mut parent = "root"
  for i in 0..<depth {
    let id = "node" + i.to_string()
    tree.push({ id, parent: Some(parent), target: None, })
    parent = id
  }
  tree
}

///|
test "depth 32 is usable and depth 33 is rejected" {
  let shallow = { ..sample_request([]), rows: deep_row_tree(32), }
  assert_true(solve(shallow) is Rounded(_))
  let deep = { ..shallow, rows: deep_row_tree(33), }
  let rejected = try {
    validate_request(deep)
    false
  } catch {
    Invalid(_, _) => true
  }
  assert_true(rejected)
}

///|
test "arbitrary step and tie modes are exact for negative quotients" {
  assert_eq(round_decimal("-7.5", "5", AwayFromZero), "-10")
  assert_eq(round_decimal("-2.5", "5", Even), "0")
  assert_eq(round_decimal("0.000000005", "0.000000002", Even), "0.000000004")
  assert_eq(
    round_decimal("0.000000005", "0.000000002", AwayFromZero),
    "0.000000006",
  )
}

///|
test "preparing a request keeps the caller's input hierarchy in place" {
  let request = {
    ..sample_request([]),
    rows: [
      { id: "last", parent: Some("root"), target: None, },
      { id: "root", parent: None, target: None, },
      { id: "first", parent: Some("root"), target: None, },
    ],
  }
  ignore(solve(request))
  assert_eq(request.rows[0].id, "last")
  assert_eq(request.rows[2].id, "first")
}

///|
test "default accuracy policy retains the old table when accuracy is tied" {
  let request = {
    ..sample_request([
      { row: "a", column: "x", value: "0.5", locked: None, },
      { row: "a", column: "y", value: "0.5", locked: None, },
      { row: "b", column: "x", value: "0.5", locked: None, },
      { row: "b", column: "y", value: "0.5", locked: None, },
    ]),
    previous: [
      { row: "a", column: "x", rounded: "0", },
      { row: "a", column: "y", rounded: "1", },
      { row: "b", column: "x", rounded: "1", },
      { row: "b", column: "y", rounded: "0", },
    ],
  }
  match solve(request) {
    Rounded(report) => {
      assert_eq(report.absolute_error, "2")
      assert_eq(report.changed_cells, 0)
    }
    Infeasible(_) => fail("both old marginal totals agree")
  }
}
