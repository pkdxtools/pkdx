///|
/// m025 は変化技の確定能力変化 (stat_effects_json)・priority・self_ko を move_meta に書き、2 回目も
/// 同じ値に収束する。既存行 (いばる の混乱列 confusion_chance) は上書きしない。

///|
fn m025_setup(suffix : String) -> Result[@db.Db, String] {
  let path = "_build/test_m025_status_" + suffix + ".db"
  let _ = @db.unlink_file(path)
  let db = match @db.open_rwc(path) {
    Ok(d) => d
    Err(e) => return Err("open_rwc: " + e)
  }
  let create_sql = "CREATE TABLE IF NOT EXISTS move_meta (name_ja TEXT PRIMARY KEY, priority INTEGER NOT NULL DEFAULT 0, stat_effects_json TEXT NOT NULL DEFAULT '[]', self_ko INTEGER NOT NULL DEFAULT 0, confusion_chance INTEGER NOT NULL DEFAULT 0)"
  match @db.exec(db, create_sql) {
    Err(e) => Err("CREATE TABLE: " + e)
    Ok(_) => Ok(db)
  }
}

///|
/// `move_meta` の 1 列を文字列で読む (整数列は CAST して比べる)。行が無ければ None。
fn m025_text(db : @db.Db, name : String, col : String) -> String? {
  let rows = match
    @db.query_binds(
      db,
      "SELECT CAST(" + col + " AS TEXT) FROM move_meta WHERE name_ja = ?",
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
test "m025 status stat: inserts the rows once and converges on a second run" {
  let db = match m025_setup("converge") {
    Ok(d) => d
    Err(_) => {
      assert_true(false)
      return
    }
  }
  match run_025(db, ".") {
    Ok(msg) => assert_true(msg.contains("0 updated, 16 inserted"))
    Err(_) => assert_true(false)
  }
  assert_true(m025_text(db, "いとをはく", "stat_effects_json") == Some("[[4,-2,1]]"))
  assert_true(m025_text(db, "おきみやげ", "stat_effects_json") == Some("[[0,-2,1],[2,-2,1]]"))
  assert_true(m025_text(db, "おきみやげ", "self_ko") == Some("1"))
  assert_true(m025_text(db, "いとをはく", "self_ko") == Some("0"))
  assert_true(m025_text(db, "つぶらなひとみ", "priority") == Some("1"))
  assert_true(m025_text(db, "いとをはく", "priority") == Some("0"))
  assert_true(m025_text(db, "たいあたり", "stat_effects_json") == None)
  match run_025(db, ".") {
    Ok(msg) => assert_true(msg.contains("16 updated, 0 inserted"))
    Err(_) => assert_true(false)
  }
  assert_true(m025_text(db, "おきみやげ", "stat_effects_json") == Some("[[0,-2,1],[2,-2,1]]"))
  assert_true(m025_text(db, "つぶらなひとみ", "priority") == Some("1"))
  assert_true(m025_text(db, "おきみやげ", "self_ko") == Some("1"))
  let _ = @db.close(db)
}

///|
test "m025 status stat: an existing row keeps its confusion column (いばる)" {
  let db = match m025_setup("existing") {
    Ok(d) => d
    Err(_) => {
      assert_true(false)
      return
    }
  }
  match
    @db.exec(
      db,
      "INSERT INTO move_meta (name_ja, priority, stat_effects_json, confusion_chance) VALUES ('いばる', 0, '[]', 100)",
    ) {
    Ok(_) => ()
    Err(_) => assert_true(false)
  }
  match run_025(db, ".") {
    Ok(msg) => assert_true(msg.contains("1 updated, 15 inserted"))
    Err(_) => assert_true(false)
  }
  assert_true(m025_text(db, "いばる", "stat_effects_json") == Some("[[0,2,1]]"))
  assert_true(m025_text(db, "いばる", "confusion_chance") == Some("100"))
  let _ = @db.close(db)
}
