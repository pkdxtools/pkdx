///|
/// m024 はダメージ技の確定能力変化を `stat_effects_json` に書き、2 回目も同じ文字列に収束する。
/// 空の move_meta への 1 回目は全件 INSERT、2 回目は全件 UPDATE になる。

///|
fn m024_setup(suffix : String) -> Result[@db.Db, String] {
  let path = "_build/test_m024_damage_" + suffix + ".db"
  let _ = @db.unlink_file(path)
  let db = match @db.open_rwc(path) {
    Ok(d) => d
    Err(e) => return Err("open_rwc: " + e)
  }
  let create_sql = "CREATE TABLE IF NOT EXISTS move_meta (name_ja TEXT PRIMARY KEY, priority INTEGER NOT NULL DEFAULT 0, stat_effects_json TEXT NOT NULL DEFAULT '[]')"
  match @db.exec(db, create_sql) {
    Err(e) => Err("CREATE TABLE: " + e)
    Ok(_) => Ok(db)
  }
}

///|
fn m024_blob(db : @db.Db, name : String) -> String? {
  let rows = match
    @db.query_binds(
      db,
      "SELECT stat_effects_json FROM move_meta WHERE name_ja = ?",
      [@db.BindText(name)],
    ) {
    Ok(r) => r
    Err(_) => return None
  }
  if rows.length() == 0 {
    return None
  }
  match rows[0].get(0) {
    Some(Some(s)) => Some(s)
    _ => None
  }
}

///|
test "m024 damage stat: inserts the rows once and converges on a second run" {
  let db = match m024_setup("converge") {
    Ok(d) => d
    Err(_) => {
      assert_true(false)
      return
    }
  }
  match run_024(db, ".") {
    Ok(msg) => assert_true(msg.contains("28 inserted"))
    Err(_) => assert_true(false)
  }
  assert_true(m024_blob(db, "がんせきふうじ") == Some("[[4,-1,1]]"))
  assert_true(m024_blob(db, "スケイルショット") == Some("[[1,-1,0],[4,1,0]]"))
  assert_true(m024_blob(db, "たいあたり") == None)
  match run_024(db, ".") {
    Ok(msg) => assert_true(msg.contains("28 updated"))
    Err(_) => assert_true(false)
  }
  assert_true(m024_blob(db, "がんせきふうじ") == Some("[[4,-1,1]]"))
  let _ = @db.close(db)
}
