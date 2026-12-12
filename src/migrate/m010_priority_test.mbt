///|
fn m010_priority_db(suffix : String) -> @db.Db {
  let path = "_build/test_m010_priority_" + suffix + ".db"
  let _ = @db.unlink_file(path)
  match @db.open_rwc(path) {
    Ok(d) => d
    Err(e) => abort("open_rwc: " + e)
  }
}

///|
fn m010_column_names(db : @db.Db, table : String) -> Array[String] {
  let rows = match @db.query_binds(db, "PRAGMA table_info(" + table + ")", []) {
    Ok(r) => r
    Err(e) => abort(e)
  }
  let out : Array[String] = []
  for row in rows {
    match row.get(1) {
      Some(Some(name)) => out.push(name)
      _ => ()
    }
  }
  out
}

///|
test "m008 adds move.priority to a champions.db created before the column" {
  let db = m010_priority_db("old_schema")
  let old_move = "CREATE TABLE move (waza TEXT PRIMARY KEY, type TEXT NOT NULL, category TEXT NOT NULL, pp TEXT NOT NULL, power TEXT NOT NULL, accuracy TEXT NOT NULL, direct INTEGER NOT NULL DEFAULT 0, target INTEGER NOT NULL DEFAULT 0)"
  match @db.exec(db, old_move) {
    Err(e) => fail(e)
    Ok(_) => ()
  }
  match @migrate.run_008(db, ".") {
    Err(e) => fail(e)
    Ok(_) => ()
  }
  assert_true(m010_column_names(db, "move").contains("priority"))
  match @migrate.run_008(db, ".") {
    Err(e) => fail(e)
    Ok(_) => ()
  }
  @db.close(db)
}

///|
test "m010 stores priority as an integer and an absent priority as NULL" {
  let db = m010_priority_db("insert")
  match @migrate.run_008(db, ".") {
    Err(e) => fail(e)
    Ok(_) => ()
  }
  let entries : Array[@champions_schema.MoveEntry] = [
    {
      waza: "てだすけ",
      type_: "ノーマル",
      category: "変化",
      pp: "20",
      power: "-",
      accuracy: "-",
      direct: "0",
      target: "3",
      priority: "5",
    },
    {
      waza: "トリックルーム",
      type_: "エスパー",
      category: "変化",
      pp: "5",
      power: "-",
      accuracy: "-",
      direct: "0",
      target: "10",
      priority: "-7",
    },
    {
      waza: "でんこうせっか",
      type_: "ノーマル",
      category: "物理",
      pp: "30",
      power: "40",
      accuracy: "100",
      direct: "1",
      target: "0",
      priority: "",
    },
  ]
  match @migrate.insert_champions_moves(db, entries) {
    Err(e) => fail(e)
    Ok(n) => assert_eq(n, 3)
  }
  let rows = match
    @db.query_binds(
      db,
      "SELECT waza, typeof(priority), priority FROM move ORDER BY waza",
      [],
    ) {
    Ok(r) => r
    Err(e) => fail(e)
  }
  let got : Array[(String, String, String)] = []
  for row in rows {
    let cell = fn(i : Int) {
      match row.get(i) {
        Some(Some(s)) => s
        _ => ""
      }
    }
    got.push((cell(0), cell(1), cell(2)))
  }
  assert_eq(got, [
    ("てだすけ", "integer", "5"),
    ("でんこうせっか", "null", ""),
    ("トリックルーム", "integer", "-7"),
  ])
  @db.close(db)
}
