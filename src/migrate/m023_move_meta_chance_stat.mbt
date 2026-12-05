///|
/// 本文に百分率がある能力変化を `chance_stats_json` に書く。
/// 各要素は `[能力 0..4, 変化量, 対象 0=自分/1=相手, 百分率]`。
/// 命中・回避（だくりゅう、ナイトバースト）と available=0 は入れない。
/// payoff の名前表 `chance_stat_spec` と同じ数。
fn run_023(db : @db.Db, repo_root : String) -> Result[String, String] {
  match
    ensure_column(
      db,
      "move_meta",
      "chance_stats_json",
      "ALTER TABLE move_meta ADD COLUMN chance_stats_json TEXT NOT NULL DEFAULT '[]'",
    ) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let path = repo_root + "/pkdx_patch/023_move_meta_chance_stat/data.json"
  let raw = match @db.read_file(path) {
    Some(s) => s
    None => return Err(path + " not found.")
  }
  let json = @json.parse(raw) catch {
    e => return Err("JSON parse: " + e.to_string())
  }
  let entries = match expect_array(json) {
    Ok(a) => a
    Err(e) => return Err(e)
  }
  let mut updated = 0
  let mut inserted = 0
  for entry_json in entries {
    let entry = match entry_json {
      Object(o) => o
      _ => return Err("chance stat entry is not an object")
    }
    let name = str_field(entry, "name")
    let blob = str_field(entry, "chance_stats")
    let rows = match
      @db.query_binds(db, "SELECT 1 FROM move_meta WHERE name_ja = ? LIMIT 1", [
        @db.BindText(name),
      ]) {
      Err(e) => return Err(e)
      Ok(r) => r
    }
    if rows.length() > 0 {
      match
        @db.exec_binds(
          db,
          "UPDATE move_meta SET chance_stats_json = ? WHERE name_ja = ?",
          [@db.BindText(blob), @db.BindText(name)],
        ) {
        Err(e) => return Err(e)
        Ok(_) => ()
      }
      updated = updated + 1
    } else {
      match
        @db.exec_binds(
          db,
          "INSERT INTO move_meta (name_ja, priority, stat_effects_json, chance_stats_json) VALUES (?, 0, '[]', ?)",
          [@db.BindText(name), @db.BindText(blob)],
        ) {
        Err(e) => return Err(e)
        Ok(_) => ()
      }
      inserted = inserted + 1
    }
  }
  Ok(
    "chance stat rows; " +
    updated.to_string() +
    " updated, " +
    inserted.to_string() +
    " inserted",
  )
}
