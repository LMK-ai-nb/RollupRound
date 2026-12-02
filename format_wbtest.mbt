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

///|
test "JSON request depth counts containers but ignores quoted brackets" {
  let prefix =
    #|{"note":"escaped quote \" [[[[[[[[[[[[[[[[[[[[[[[[ and backslash \\","data":
  let at_limit = prefix + "[".repeat(19) + "null" + "]".repeat(19) + "}"
  let parsed = parse_object(at_limit, request_character_limit, "/request")
  assert_true(parsed.get("data") is Some(Array(_)))
  let over_limit = prefix + "[".repeat(20) + "null" + "]".repeat(20) + "}"
  let rejected = try {
    ignore(parse_object(over_limit, request_character_limit, "/request"))
    false
  } catch {
    Invalid(path, _) => path == "/request"
  }
  assert_true(rejected)
}
