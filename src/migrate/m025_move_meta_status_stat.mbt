///|
/// 変化技の確定能力変化 (本文に百分率が無く、段階が固定の技) を `stat_effects_json` に書く。
/// 対象は champout `c58cd0e` の `WAZAINFO_SYN_*` で、m024 (ダメージ技) と重ならない変化技。
/// 各要素は `[能力 0..4, 変化量, 対象 0=自分/1=相手]` (m024 と同じ形)。
/// `priority` (つぶらなひとみ の +1) と `self_ko` (おきみやげ の使用者ひんし) も同じ行に書く。
/// 既存行 (いばる / おだてる は m022 のこんらん列を持つ) は、この 3 列だけを上書きして他の列は残す。
/// 行が無い技は INSERT する (ailment / confusion などは既定値)。
/// 対象は `pkdx_patch/025_move_meta_status_stat/data.json` (生成は notes の gen_m025.py)。
/// 入れなかった技 (どくのいと: 毒と能力低下が同じ技で、毒が免疫で不発なら能力低下も落ちる既存判定と
/// 本家の順序が食い違う / 音技 / +3 / 交代不可 など) は data.json に無い。
fn run_025(db : @db.Db, repo_root : String) -> Result[String, String] {
  let path = repo_root + "/pkdx_patch/025_move_meta_status_stat/data.json"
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
      _ => return Err("status stat entry is not an object")
    }
    let name = str_field(entry, "name")
    let blob = str_field(entry, "stat_effects")
    let priority = int_field(entry, "priority", 0)
    let self_ko = int_field(entry, "self_ko", 0)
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
          "UPDATE move_meta SET stat_effects_json = ?, priority = ?, self_ko = ? WHERE name_ja = ?",
          [
            @db.BindText(blob),
            @db.BindInt(priority),
            @db.BindInt(self_ko),
            @db.BindText(name),
          ],
        ) {
        Err(e) => return Err(e)
        Ok(_) => ()
      }
      updated = updated + 1
    } else {
      match
        @db.exec_binds(
          db,
          "INSERT INTO move_meta (name_ja, priority, stat_effects_json, self_ko) VALUES (?, ?, ?, ?)",
          [
            @db.BindText(name),
            @db.BindInt(priority),
            @db.BindText(blob),
            @db.BindInt(self_ko),
          ],
        ) {
        Err(e) => return Err(e)
        Ok(_) => ()
      }
      inserted = inserted + 1
    }
  }
  Ok(
    "status stat rows; " +
    updated.to_string() +
    " updated, " +
    inserted.to_string() +
    " inserted",
  )
}
