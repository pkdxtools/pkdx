///|
/// champions.db に新スキーマ (`champions_schema.champions_ddl()`) を適用する。
/// 後続の m015〜m018 が依存する pokemon / pokemon_name / move / move_name /
/// learnset / items / item_effect テーブルをここで作る。冪等。
/// `CREATE TABLE IF NOT EXISTS` は既存の表に列を足さないので、後から増えた列は
/// `ensure_column` で足す。
pub fn run_008(db : @db.Db, _repo_root : String) -> Result[String, String] {
  match @champions_schema.apply_ddl(db) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  match
    ensure_column(
      db, "move", "priority", "ALTER TABLE move ADD COLUMN priority INTEGER",
    ) {
    Err(e) => Err(e)
    Ok(_) => Ok("Applied champions.db schema (10 statements)")
  }
}
