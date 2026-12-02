///|
pub fn run_request(source : String) -> String {
  @grid.solve_json(source)
}

///|
pub fn verify_report(source : String, answer : String) -> String {
  @grid.verify_json(source, answer)
}

///|
pub fn run_csv(source : String, answer : String, section : String) -> String {
  @grid.export_csv_json(source, answer, section)
}

///|
pub fn run_reissue(
  old_source : String,
  old_answer : String,
  new_source : String,
  mapping : String,
) -> String {
  @grid.reissue_json(old_source, old_answer, new_source, mapping)
}

///|
pub fn check_reissue(
  old_source : String,
  old_answer : String,
  new_source : String,
  mapping : String,
  answer : String,
) -> String {
  @grid.verify_reissue_json(old_source, old_answer, new_source, mapping, answer)
}
