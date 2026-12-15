///|
/// ダメージ技の確定能力変化を `stat_effects_json` に書く (champout `c58cd0e` の `WAZAINFO_SYN_*`)。
/// 本文に「N% chance」が無く、対象 0 (自分) か 1 (相手) に 100% で付くもの。
/// 各要素は `[能力 0..4, 変化量, 対象 0=自分/1=相手]` (m005 と同じ形)。
/// 相手への低下は追加効果 (ちからずく / りんぷん / HP 減少なし で止まる) として payoff 側で扱う。
/// 行が無い技は INSERT する (priority は既定 0。リストの技は全て 0)。
/// 対象は `pkdx_patch/024_move_meta_damage_stat/data.json` (生成は notes の gen_m024.py)。
fn run_024(db : @db.Db, repo_root : String) -> Result[String, String] {
  let path = repo_root + "/pkdx_patch/024_move_meta_damage_stat/data.json"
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
      _ => return Err("damage stat entry is not an object")
    }
    let name = str_field(entry, "name")
    let blob = str_field(entry, "stat_effects")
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
          "UPDATE move_meta SET stat_effects_json = ? WHERE name_ja = ?",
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
          "INSERT INTO move_meta (name_ja, priority, stat_effects_json) VALUES (?, 0, ?)",
          [@db.BindText(name), @db.BindText(blob)],
        ) {
        Err(e) => return Err(e)
        Ok(_) => ()
      }
      inserted = inserted + 1
    }
  }
  Ok(
    "damage stat rows; " +
    updated.to_string() +
    " updated, " +
    inserted.to_string() +
    " inserted",
  )
}
