///|
pub suberror RequestError {
  Invalid(String, String)
}

///|
pub(all) enum Midpoint {
  Even
  AwayFromZero
}

///|
let ticks_per_one : Int64 = 1_000_000_000L

///|
let decimal_limit : Int64 = 5_000_000_000_000_000_000L

///|
/// Parses a decimal string into signed nanounits. The supported magnitude is
/// 5,000,000,000 and fractions have at most nine digits.
pub fn parse_decimal(text : String) -> Int64 raise RequestError {
  parse_ticks(text, decimal_limit, "decimal")
}

///|
fn parse_ticks(
  text : String,
  limit : Int64,
  path : String,
) -> Int64 raise RequestError {
  if text.length() == 0 || text.length() > 32 {
    raise Invalid(path, "expected a decimal string of 1 to 32 characters")
  }
  let chars = text.to_array()
  let negative = chars[0] == '-'
  let start = if negative { 1 } else { 0 }
  if start == chars.length() {
    raise Invalid(path, "missing decimal digits")
  }
  let mut magnitude = 0L
  let mut dot = false
  let mut fraction = 0
  for i in start..<chars.length() {
    let ch = chars[i]
    if ch == '.' && !dot && i > start && i + 1 < chars.length() {
      dot = true
    } else {
      if ch < '0' || ch > '9' {
        raise Invalid(
          path, "expected digits with an optional leading minus and decimal point",
        )
      }
      let digit = (ch.to_int() - 48).to_int64()
      if magnitude > (limit - digit) / 10L {
        raise Invalid(path, "decimal magnitude exceeds the limit")
      }
      magnitude = magnitude * 10L + digit
      if dot {
        fraction = fraction + 1
        if fraction > 9 {
          raise Invalid(path, "at most nine fractional digits are supported")
        }
      }
    }
  }
  for _ in fraction..<9 {
    if magnitude > limit / 10L {
      raise Invalid(path, "decimal magnitude exceeds the limit")
    }
    magnitude = magnitude * 10L
  }
  if negative {
    -magnitude
  } else {
    magnitude
  }
}

///|
/// Formats signed nanounits without loss of precision or trailing zeros.
pub fn format_decimal(ticks : Int64) -> String {
  let sign = if ticks < 0L { "-" } else { "" }
  let truncated = ticks / ticks_per_one
  let whole = if truncated < 0L { -truncated } else { truncated }
  let remainder = ticks % ticks_per_one
  if remainder == 0L {
    return sign + whole.to_string()
  }
  let mut fraction = if remainder < 0L { -remainder } else { remainder }
  let mut width = 9
  while fraction % 10L == 0L {
    fraction = fraction / 10L
    width = width - 1
  }
  let digits = fraction.to_string()
  let result = StringBuilder()
  result.write_string(sign)
  result.write_string(whole.to_string())
  result.write_char('.')
  for _ in digits.length()..<width {
    result.write_char('0')
  }
  result.write_string(digits)
  result.to_string()
}

///|
priv struct Bracket {
  floor : Int64
  ceil : Int64
  remainder : Int64
}

///|
fn bracket(value : Int64, step : Int64) -> Bracket {
  let quotient = value / step
  let tail = value % step
  if tail < 0L {
    { floor: quotient - 1L, ceil: quotient, remainder: tail + step, }
  } else {
    let ceil = if tail == 0L { quotient } else { quotient + 1L }
    { floor: quotient, ceil, remainder: tail, }
  }
}

///|
fn nearest(value : Int64, step : Int64, midpoint : Midpoint) -> Int64 {
  let range = bracket(value, step)
  let twice = range.remainder * 2L
  if twice < step {
    range.floor
  } else if twice > step {
    range.ceil
  } else {
    match midpoint {
      Even => if range.floor % 2L == 0L { range.floor } else { range.ceil }
      AwayFromZero => if value < 0L { range.floor } else { range.ceil }
    }
  }
}

///|
/// Rounds one decimal independently to a positive decimal step.
pub fn round_decimal(
  value : String,
  step : String,
  midpoint : Midpoint,
) -> String raise RequestError {
  let ticks = parse_decimal(value)
  let increment = parse_step(step)
  format_decimal(nearest(ticks, increment, midpoint) * increment)
}

///|
fn parse_step(text : String) -> Int64 raise RequestError {
  let ticks = parse_ticks(text, 1_000_000_000_000_000L, "step")
  if ticks <= 0L {
    raise Invalid("step", "step must be positive")
  }
  ticks
}
