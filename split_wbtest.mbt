///|
test "signed old-step units are conserved across both split axes" {
  let rows : LeafShares = {
    parts: [{ leaf: 0, weight: 2L, }, { leaf: 1, weight: 1L, }],
    total: 3L,
  }
  let columns : LeafShares = {
    parts: [{ leaf: 2, weight: 3L, }, { leaf: 3, weight: 1L, }],
    total: 4L,
  }
  assert_eq(apportion(rows, columns, 105L).map(piece => piece.units), [
    53L, 17L, 26L, 9L,
  ])
  assert_eq(apportion(rows, columns, -105L).map(piece => piece.units), [
    -53L, -17L, -26L, -9L,
  ])
}

///|
test "large old totals at maximum axis weights stay exact" {
  let shares : LeafShares = {
    parts: [{ leaf: 0, weight: 9999L, }, { leaf: 1, weight: 1L, }],
    total: 10_000L,
  }
  let amount = 999_999_999_999_999L
  let allocation = apportion(shares, shares, amount)
  let mut sum = 0L
  for piece in allocation {
    sum = sum + piece.units
    assert_true(piece.units > 0L)
  }
  assert_eq(sum, amount)
  assert_eq(allocation[0].units, 999_800_009_999_999L)
}
