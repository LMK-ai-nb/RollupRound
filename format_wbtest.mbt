///|
test "JSON distinguishes invalid values from valid empty sparse tables" {
  let empty =
    #|{"version":1,"step":"0.05","rows":[{"id":"r"}],"columns":[{"id":"c"}],"cells":[]}
  let result = @json.parse(solve_json(empty))
  assert_true(
    result
    is {
      "status": String("rounded"),
      "result": { "total": String("0"), .. },
      ..
    },
  )
  let missing = @json.parse(solve_json("{}"))
  assert_true(
    missing is { "status": String("invalid"), "path": String("/version"), .. },
  )
  let duplicate = @json.parse(solve_json("{\"version\":1,\"version\":1}"))
  assert_true(
    duplicate is { "status": String("invalid"), "path": String(""), .. },
  )
}
