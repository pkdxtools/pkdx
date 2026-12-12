///|
fn item_check_db(suffix : String) -> @db.Db {
  let path = "_build/test_item_check_" + suffix + ".db"
  let _ = @db.unlink_file(path)
  let db = match @db.open_rwc(path) {
    Ok(d) => d
    Err(e) => abort(e)
  }
  let stmts = [
    "CREATE TABLE items (name_ja TEXT PRIMARY KEY, name_en TEXT NOT NULL DEFAULT '', category TEXT NOT NULL, flavor TEXT NOT NULL DEFAULT '')",
    "INSERT INTO items (name_ja, category) VALUES ('こだわりハチマキ', '1'), ('こだわりメガネ', '1'), ('こだわりスカーフ', '1'), ('いのちのたま', '1'), ('オボンのみ', '2')",
  ]
  for sql in stmts {
    match @db.exec(db, sql) {
      Err(e) => abort(sql + ": " + e)
      Ok(_) => ()
    }
  }
  db
}

///|
test "check_champions_item accepts an empty name and a name in items" {
  let db = item_check_db("ok")
  assert_eq(@db.check_champions_item(db, "--atk-item", "", "champions.db"), Ok(()))
  assert_eq(
    @db.check_champions_item(db, "--atk-item", "こだわりハチマキ", "champions.db"),
    Ok(()),
  )
  @db.close(db)
}

///|
test "check_champions_item rejects an unknown name with candidates and a lookup hint" {
  let db = item_check_db("unknown")
  match
    @db.check_champions_item(db, "--def-item", "こだわりハチマ", "/x/champions.db") {
    Ok(_) => fail("an unknown item must be rejected")
    Err(msg) => {
      assert_true(msg.contains("--def-item"))
      assert_true(msg.contains("こだわりハチマ"))
      assert_true(msg.contains("こだわりハチマキ"))
      assert_true(!msg.contains("いのちのたま"))
      assert_true(msg.contains("SELECT name_ja FROM items"))
      assert_true(msg.contains("/x/champions.db"))
    }
  }
  match @db.check_champions_item(db, "--atk-item", "こだわりはちまき", "c.db") {
    Ok(_) => fail("a hiragana spelling must be rejected")
    Err(msg) => {
      assert_true(msg.contains("こだわりハチマキ"))
      assert_true(msg.contains("こだわりメガネ"))
      assert_true(msg.contains("こだわりスカーフ"))
    }
  }
  match @db.check_champions_item(db, "--atk-item", "ちからのハチマキ", "c.db") {
    Ok(_) => fail("an item missing from items must be rejected")
    Err(msg) => assert_true(msg.contains("SELECT name_ja FROM items"))
  }
  @db.close(db)
}
