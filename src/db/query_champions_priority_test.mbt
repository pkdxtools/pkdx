///|
fn prio_exec(db : @db.Db, sql : String) -> Unit {
  match @db.exec(db, sql) {
    Err(e) => abort(sql + ": " + e)
    Ok(_) => ()
  }
}

///|
/// `with_priority` false is a champions.db built before `move.priority`.
fn prio_open(suffix : String, with_priority : Bool) -> @db.Db {
  let pokedex_path = "_build/test_champions_priority_pokedex_" + suffix + ".db"
  let champions_path = "_build/test_champions_priority_champions_" + suffix + ".db"
  let _ = @db.unlink_file(pokedex_path)
  let _ = @db.unlink_file(champions_path)
  let pokedex = match @db.open_rwc(pokedex_path) {
    Ok(d) => d
    Err(e) => abort(e)
  }
  prio_exec(
    pokedex, "CREATE TABLE move_meta (name_ja TEXT PRIMARY KEY, priority INTEGER NOT NULL DEFAULT 0, stat_effects_json TEXT NOT NULL DEFAULT '[]', ailment_ja TEXT NOT NULL DEFAULT '', ailment_chance INTEGER NOT NULL DEFAULT 100, recoil_num INTEGER NOT NULL DEFAULT 0, recoil_den INTEGER NOT NULL DEFAULT 1, self_ko INTEGER NOT NULL DEFAULT 0, recharge INTEGER NOT NULL DEFAULT 0)",
  )
  prio_exec(
    pokedex, "INSERT INTO move_meta (name_ja, priority) VALUES ('でんこうせっか', 1)",
  )
  @db.close(pokedex)
  let champions = match @db.open_rwc(champions_path) {
    Ok(d) => d
    Err(e) => abort(e)
  }
  let priority_col = if with_priority { ", priority INTEGER" } else { "" }
  prio_exec(
    champions,
    "CREATE TABLE move (waza TEXT PRIMARY KEY, type TEXT NOT NULL, category TEXT NOT NULL, pp TEXT NOT NULL, power TEXT NOT NULL, accuracy TEXT NOT NULL, direct INTEGER NOT NULL DEFAULT 0, target INTEGER NOT NULL DEFAULT 0" +
    priority_col +
    ")",
  )
  prio_exec(
    champions, "CREATE TABLE learnset (id TEXT NOT NULL, waza TEXT NOT NULL, conditions TEXT NOT NULL DEFAULT '', PRIMARY KEY (id, waza))",
  )
  if with_priority {
    prio_exec(
      champions, "INSERT INTO move (waza, type, category, pp, power, accuracy, priority) VALUES ('てだすけ', 'ノーマル', '変化', '20', '-', '-', 5), ('このゆびとまれ', 'ノーマル', '変化', '20', '-', '-', 2), ('トリックルーム', 'エスパー', '変化', '5', '-', '-', -7), ('でんこうせっか', 'ノーマル', '物理', '30', '40', '100', NULL)",
    )
  } else {
    prio_exec(
      champions, "INSERT INTO move (waza, type, category, pp, power, accuracy) VALUES ('てだすけ', 'ノーマル', '変化', '20', '-', '-'), ('でんこうせっか', 'ノーマル', '物理', '30', '40', '100')",
    )
  }
  prio_exec(
    champions, "INSERT INTO learnset (id, waza) SELECT '0001000', waza FROM move",
  )
  @db.close(champions)
  match @db.open_champions_rw(champions_path, pokedex_path) {
    Ok(d) => d
    Err(e) => abort(e)
  }
}

///|
fn prio_of(db : @db.Db, name : String) -> Int {
  match @db.query_champions_move(db, name) {
    Ok(m) => m.priority
    Err(e) => abort(e)
  }
}

///|
test "query_champions_move reads priority from champions move" {
  let db = prio_open("with", true)
  assert_eq(prio_of(db, "てだすけ"), 5)
  assert_eq(prio_of(db, "このゆびとまれ"), 2)
  assert_eq(prio_of(db, "トリックルーム"), -7)
  assert_eq(prio_of(db, "でんこうせっか"), 1)
  let moves = match @db.query_champions_moves(db, "0001000") {
    Ok(ms) => ms
    Err(e) => fail(e)
  }
  let got : Map[String, Int] = Map([])
  for m in moves {
    got[m.name] = m.priority
  }
  assert_eq(got.get("てだすけ"), Some(5))
  assert_eq(got.get("このゆびとまれ"), Some(2))
  assert_eq(got.get("トリックルーム"), Some(-7))
  assert_eq(got.get("でんこうせっか"), Some(1))
  @db.close(db)
}

///|
test "query_champions_move falls back to move_meta without move.priority" {
  let db = prio_open("without", false)
  assert_eq(prio_of(db, "てだすけ"), 0)
  assert_eq(prio_of(db, "でんこうせっか"), 1)
  let moves = match @db.query_champions_moves(db, "0001000") {
    Ok(ms) => ms
    Err(e) => fail(e)
  }
  assert_eq(moves.length(), 2)
  @db.close(db)
}
