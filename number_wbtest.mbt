///|
test "strings bridge signed decimals and nanounits losslessly" {
  inspect(parse_decimal("-4.000000001"), content="-4000000001")
  inspect(parse_decimal("0.0012"), content="1200000")
  inspect(format_decimal(-4000000001L), content="-4.000000001")
  inspect(format_decimal(1200000L), content="0.0012")
  inspect(format_decimal(parse_decimal("-0.0")), content="0")
  inspect(format_decimal(parse_decimal("5000000000")), content="5000000000")
}

///|
test "decimal grammar rejects precision loss, binary numbers, and overflow" {
  for
    text in [
      "", "-", ".1", "1.", "1e2", "1.0000000001", "+1", " 0", "５", "5000000000.000000001",
    ] {
    let rejected = try {
      ignore(parse_decimal(text))
      false
    } catch {
      Invalid(_, _) => true
    }
    assert_true(rejected)
  }
}

///|
test "floor, ceiling, and nearest use signed Euclidean remainders" {
  assert_eq(bracket(-1L, 10L).floor, -1L)
  assert_eq(bracket(-1L, 10L).ceil, 0L)
  assert_eq(bracket(-1L, 10L).remainder, 9L)
  assert_eq(nearest(-15L, 10L, Even), -2L)
  assert_eq(nearest(-5L, 10L, Even), 0L)
  assert_eq(nearest(-5L, 10L, AwayFromZero), -1L)
  assert_eq(nearest(25L, 10L, Even), 2L)
  assert_eq(nearest(25L, 10L, AwayFromZero), 3L)
}
