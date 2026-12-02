///|
pub fn run_request(source : String) -> String {
  @grid.solve_json(source)
}

///|
pub fn verify_report(source : String, answer : String) -> String {
  @grid.verify_json(source, answer)
}
