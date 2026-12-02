///|
let max_parts_per_axis : Int32 = 16

///|
let max_axis_weight : Int32 = 10_000

///|
let max_carried_parts : Int32 = 8192

///|
priv struct WeightedLeaf {
  leaf : Int32
  weight : Int64
}

///|
priv struct LeafShares {
  parts : Array[WeightedLeaf]
  total : Int64
}

///|
fn LeafShares::direct(leaf : Int32) -> LeafShares {
  { parts: [{ leaf, weight: 1L, }], total: 1L, }
}

///|
fn split_weight(
  entry : Map[String, Json],
  path : String,
) -> Int32 raise RequestError {
  match required(entry, "weight", path) {
    Number(value, repr=Some(text)) if value >= 1.0 &&
      value <= max_axis_weight.to_double() => {
      let integer = value.to_int()
      if text == integer.to_string() {
        return integer
      }
    }
    _ => ()
  }
  raise Invalid(path + "/weight", "expected an integer weight from 1 to 10000")
}

///|
fn read_split(
  current : Axis,
  entries : Json,
  path : String,
) -> LeafShares raise RequestError {
  let items = array_at(entries, path)
  if items.length() < 2 || items.length() > max_parts_per_axis {
    raise Invalid(path, "a split must name two to 16 new leaves")
  }
  let parts : Array[WeightedLeaf] = []
  let mut total = 0
  for i, item in items {
    let position = path + "/" + i.to_string()
    let entry = object_at(item, position)
    only_fields(entry, ["to", "weight"], position)
    let name = string_field(entry, "to", position)
    let leaf = leaf_index(current, name, position + "/to")
    let weight = split_weight(entry, position)
    total = total + weight
    if total > max_axis_weight {
      raise Invalid(path, "split weights must sum to at most 10000")
    }
    parts.push({ leaf, weight: weight.to_int64(), })
  }
  parts.sort_by((a, b) => a.leaf - b.leaf)
  for i in 1..<parts.length() {
    if parts[i].leaf == parts[i - 1].leaf {
      raise Invalid(path, "duplicate destination in split")
    }
  }
  { parts, total: total.to_int64(), }
}

///|
priv struct Allocation {
  row : Int32
  column : Int32
  mut units : Int64
  remainder : Int64
}

///|
/// Splits a published amount in units of its original step. A quotient and
/// remainder decomposition avoids multiplying the entire amount by a weight.
fn apportion(
  rows : LeafShares,
  columns : LeafShares,
  published_units : Int64,
) -> Array[Allocation] {
  let magnitude = if published_units < 0L {
    -published_units
  } else {
    published_units
  }
  let denominator = rows.total * columns.total
  let quotient = magnitude / denominator
  let tail = magnitude % denominator
  let result : Array[Allocation] = []
  let mut assigned = 0L
  for row in rows.parts {
    for column in columns.parts {
      let weight = row.weight * column.weight
      let partial = tail * weight
      let units = quotient * weight + partial / denominator
      assigned = assigned + units
      result.push({
        row: row.leaf,
        column: column.leaf,
        units,
        remainder: partial % denominator,
      })
    }
  }
  let order = Array::makei(result.length(), i => i)
  order.sort_by((a, b) => {
    let first = result[a].remainder
    let second = result[b].remainder
    if first > second {
      -1
    } else if first < second {
      1
    } else {
      a - b
    }
  })
  for i in 0..<(magnitude - assigned).to_int() {
    let piece = result[order[i]]
    piece.units = piece.units + 1L
  }
  if published_units < 0L {
    for piece in result {
      piece.units = -piece.units
    }
  }
  result
}
