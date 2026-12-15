// ダメージ技の確定能力変化 (move_meta.stat_effects_json, m024) の DB 経路スモーク。
//
// `query_move` が m024 の列を Move.stat_effects に載せることを確認する。相手への低下 (対象 1) と
// 自分への変化 (対象 0) の両方を引く。DB が用意されていない環境では他の DB 統合テストと同じく
// silent skip (`return`)。

///|
test "query_move: がんせきふうじ carries the opponent Speed drop (m024, pokedex path)" {
  let db_path = match find_test_db() {
    Some(p) => p
    None => return
  }
  let db = match @db.open(db_path) {
    Ok(d) => d
    Err(e) => fail("failed to open test db: " + e)
  }
  let result = @db.query_move(db, "がんせきふうじ", @model.Other("scarlet_violet"))
  @db.close(db)
  match result {
    Ok(mv) => {
      assert_true(mv.stat_effects.length() == 1)
      assert_true(mv.stat_effects[0].stat == 4)
      assert_true(mv.stat_effects[0].delta == -1)
      assert_true(mv.stat_effects[0].target == 1)
    }
    Err(e) => fail("query_move failed: " + e)
  }
}

///|
test "query_move: ばかぢから carries the user's Attack and Defense drops (m024)" {
  let db_path = match find_test_db() {
    Some(p) => p
    None => return
  }
  let db = match @db.open(db_path) {
    Ok(d) => d
    Err(e) => fail("failed to open test db: " + e)
  }
  let result = @db.query_move(db, "ばかぢから", @model.Other("scarlet_violet"))
  @db.close(db)
  match result {
    Ok(mv) => {
      assert_true(mv.stat_effects.length() == 2)
      assert_true(mv.stat_effects[0].stat == 0 && mv.stat_effects[0].delta == -1 && mv.stat_effects[0].target == 0)
      assert_true(mv.stat_effects[1].stat == 1 && mv.stat_effects[1].delta == -1 && mv.stat_effects[1].target == 0)
    }
    Err(e) => fail("query_move failed: " + e)
  }
}

///|
test "query_move: たいあたり has no stat_effects (no row, default)" {
  let db_path = match find_test_db() {
    Some(p) => p
    None => return
  }
  let db = match @db.open(db_path) {
    Ok(d) => d
    Err(e) => fail("failed to open test db: " + e)
  }
  let result = @db.query_move(db, "たいあたり", @model.Other("scarlet_violet"))
  @db.close(db)
  match result {
    Ok(mv) => assert_true(mv.stat_effects.length() == 0)
    Err(e) => fail("query_move failed: " + e)
  }
}
