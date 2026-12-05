///|
/// m023 は本文の能力変化を chance_stats_json に書き、2 回目も同じ文字列に収束する。

///|
fn m023_setup(suffix : String) -> Result[@db.Db, String] {
  let path = "_build/test_m023_chance_" + suffix + ".db"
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
fn m023_blob(db : @db.Db, name : String) -> String? {
  let rows = match
    @db.query_binds(
      db,
      "SELECT chance_stats_json FROM move_meta WHERE name_ja = ?",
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
test "m023 chance stat: text percents, accuracy drops stay absent" {
  let db = match m023_setup("representative") {
    Ok(d) => d
    Err(_) => {
      assert_true(false)
      return
    }
  }
  match run_023(db, ".") {
    Ok(_) => ()
    Err(_) => {
      @db.close(db)
      assert_true(false)
      return
    }
  }
  assert_true(m023_blob(db, "シャドーボール") == Some("[[3,-1,1,20]]"))
  assert_true(m023_blob(db, "はがねのつばさ") == Some("[[1,1,0,10]]"))
  assert_true(m023_blob(db, "ラスターパージ") == Some("[[3,-1,1,50]]"))
  assert_true(
    m023_blob(db, "げんしのちから") ==
    Some("[[0,1,0,10],[1,1,0,10],[2,1,0,10],[3,1,0,10],[4,1,0,10]]"),
  )
  assert_true(m023_blob(db, "だくりゅう") == None)
  assert_true(m023_blob(db, "ナイトバースト") == None)
  @db.close(db)
}

///|
test "m023 chance stat: second run keeps the same blob" {
  let db = match m023_setup("idempotent") {
    Ok(d) => d
    Err(_) => {
      assert_true(false)
      return
    }
  }
  let _ = run_023(db, ".")
  let _ = run_023(db, ".")
  assert_true(m023_blob(db, "シャドーボール") == Some("[[3,-1,1,20]]"))
  assert_true(m023_blob(db, "チャージビーム") == Some("[[2,1,0,70]]"))
  @db.close(db)
}
