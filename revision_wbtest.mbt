///|
test "stable and accurate objectives choose distinct optimal tables" {
  let request = {
    ..sample_request([
      { row: "a", column: "x", value: "0.60", locked: None, },
      { row: "a", column: "y", value: "0.40", locked: None, },
      { row: "b", column: "x", value: "0.40", locked: None, },
      { row: "b", column: "y", value: "0.60", locked: None, },
    ]),
    previous: [
      { row: "a", column: "x", rounded: "0", },
      { row: "a", column: "y", rounded: "1", },
      { row: "b", column: "x", rounded: "1", },
      { row: "b", column: "y", rounded: "0", },
    ],
  }
  match (solve(request), solve({ ..request, priority: Stability, })) {
    (Rounded(accurate), Rounded(stable)) => {
      assert_eq(accurate.changed_cells, 4)
      assert_eq(accurate.absolute_error, "1.6")
      assert_eq(stable.previous_cells, 4)
      assert_eq(stable.changed_cells, 0)
      assert_eq(stable.absolute_error, "2.4")
    }
    _ => fail("both revision objectives should succeed")
  }
}

///|
test "prior values can be off-grid but cannot name unused coordinates" {
  let request = {
    ..sample_request([{ row: "a", column: "x", value: "0.6", locked: None, }]),
    previous: [{ row: "a", column: "x", rounded: "0.3", }],
    priority: Stability,
  }
  match solve(request) {
    Infeasible(_) => fail("an old value is a preference")
    Rounded(report) => assert_eq(report.changed_cells, 1)
  }
  let rejected = try {
    validate_request({
      ..request,
      previous: [{ row: "b", column: "x", rounded: "0", }],
    })
    false
  } catch {
    Invalid(_, _) => true
  }
  assert_true(rejected)
}
