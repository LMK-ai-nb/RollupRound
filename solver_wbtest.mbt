///|
test "rounding preserves row and column totals together" {
  let request = sample_request([
    { row: "a", column: "x", value: "0.4", locked: None, },
    { row: "a", column: "y", value: "0.4", locked: None, },
    { row: "b", column: "x", value: "0.4", locked: None, },
    { row: "b", column: "y", value: "0.4", locked: None, },
  ])
  match solve(request) {
    Infeasible(_) => fail("expected a rounding")
    Rounded(report) => {
      assert_eq(report.total, "2")
      assert_eq(report.absolute_error, "2")
      for margin in report.rows + report.columns {
        if margin.parent is Some(_) {
          assert_eq(margin.rounded, "1")
        }
      }
    }
  }
}

///|
test "individually valid locks can conflict across the table" {
  let request = sample_request([
    { row: "a", column: "x", value: "0.5", locked: Some("1"), },
    { row: "a", column: "y", value: "0.5", locked: None, },
    { row: "b", column: "x", value: "0.5", locked: Some("1"), },
    { row: "b", column: "y", value: "0.5", locked: None, },
  ])
  match solve(request) {
    Rounded(_) => fail("no table can carry two units in column x")
    Infeasible(conflict) => {
      let failure = conflict.attempts[0]
      assert_true(failure.required_units > failure.routed_units)
      assert_eq(failure.deficit_units, 1)
    }
  }
}

///|
test "alternate total is tried only under the requested fallback policy" {
  let request = sample_request([
    { row: "a", column: "x", value: "0.6", locked: Some("0"), },
  ])
  assert_true(solve(request) is Infeasible(_))
  match solve({ ..request, total_policy: NearestFeasible, }) {
    Infeasible(_) => fail("fallback should keep the issued zero")
    Rounded(report) => {
      assert_eq(report.total, "0")
      assert_eq(report.preferred_failure.unwrap().total, "1")
    }
  }
  assert_true(
    solve({ ..request, total_policy: NearestFeasible, total: Some("1"), })
    is Infeasible(_),
  )
}

///|
test "both eligible totals can fail when a column is overcommitted" {
  let request = {
    ..sample_request([
      { row: "a", column: "x", value: "0.5", locked: Some("1"), },
      { row: "a", column: "y", value: "0.6", locked: None, },
      { row: "b", column: "x", value: "0.5", locked: Some("1"), },
      { row: "b", column: "y", value: "0.5", locked: None, },
    ]),
    total_policy: NearestFeasible,
  }
  match solve(request) {
    Rounded(_) => fail("both totals conflict with the day column")
    Infeasible(report) => {
      assert_eq(report.attempts.length(), 2)
      assert_eq(report.attempts[0].total, "2")
      assert_eq(report.attempts[1].total, "3")
    }
  }
}

///|
test "signed corrections use floor and ceiling on each cell" {
  let request = {
    ..sample_request([
      { row: "a", column: "x", value: "-0.23", locked: None, },
      { row: "b", column: "y", value: "0.14", locked: None, },
    ]),
    step: "0.05",
  }
  match solve(request) {
    Infeasible(_) => fail("expected a rounding")
    Rounded(report) => {
      assert_eq(report.total, "-0.1")
      assert_eq(report.cells[0].rounded, "-0.25")
      assert_eq(report.cells[1].rounded, "0.15")
      assert_eq(report.absolute_error, "0.03")
    }
  }
}
