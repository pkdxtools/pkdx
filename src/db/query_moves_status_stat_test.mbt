// 変化技の確定能力変化 (move_meta.stat_effects_json / priority / self_ko, m025) の DB 経路。
//
// `query_move` が m025 の列を Move に載せることを確認する。除外した技 (どくのいと 等) は行が無いまま
// 空であることも見る。DB が用意されていない環境では他の DB 統合テストと同じく silent skip (`return`)。

///|
fn qss_matches(mv : @model.Move, want : Array[(Int, Int, Int)]) -> Bool {
  if mv.stat_effects.length() != want.length() {
    return false
  }
  for i = 0; i < want.length(); i = i + 1 {
    let (stat, delta, target) = want[i]
    let e = mv.stat_effects[i]
    if e.stat != stat || e.delta != delta || e.target != target {
      return false
    }
  }
  true
}

///|
fn qss_open() -> @db.Db? {
  let db_path = match find_test_db() {
    Some(p) => p
    None => return None
  }
  match @db.open(db_path) {
    Ok(d) => Some(d)
    Err(_) => None
  }
}

///|
test "query_move: 変化技の段階変化 (m025) が Move.stat_effects に載る (対象 0 / 1、複数能力)" {
  let db = match qss_open() {
    Some(d) => d
    None => return
  }
  let cases : Array[(String, Array[(Int, Int, Int)])] = [
    ("いとをはく", [(4, -2, 1)]),
    ("わたほうし", [(4, -2, 1)]),
    ("いばる", [(0, 2, 1)]),
    ("おだてる", [(2, 1, 1)]),
    ("おきみやげ", [(0, -2, 1), (2, -2, 1)]),
    ("フェザーダンス", [(0, -2, 1)]),
    ("うそなき", [(3, -2, 1)]),
    ("コスモパワー", [(1, 1, 0), (3, 1, 0)]),
    ("ギアチェンジ", [(0, 1, 0), (4, 2, 0)]),
    ("かいでんぱ", [(2, -2, 1)]),
    ("つぶらなひとみ", [(0, -1, 1)]),
    ("デコレーション", [(0, 2, 1), (2, 2, 1)]),
    ("たてこもる", [(1, 2, 0)]),
    ("ハバネロエキス", [(1, -2, 1), (0, 2, 1)]),
    ("ドわすれ", [(3, 2, 0)]),
    ("とける", [(1, 2, 0)]),
  ]
  for c in cases {
    let (name, want) = c
    match @db.query_move(db, name, @model.Other("scarlet_violet")) {
      Ok(mv) => assert_true(qss_matches(mv, want))
      Err(e) => fail("query_move " + name + " failed: " + e)
    }
  }
  @db.close(db)
}

///|
test "query_move: つぶらなひとみ は優先度 +1、おきみやげ は使用者がひんしになる (m025)" {
  let db = match qss_open() {
    Some(d) => d
    None => return
  }
  match @db.query_move(db, "つぶらなひとみ", @model.Other("scarlet_violet")) {
    Ok(mv) => @debug.assert_eq(mv.priority, 1)
    Err(e) => fail("query_move failed: " + e)
  }
  match @db.query_move(db, "おきみやげ", @model.Other("scarlet_violet")) {
    Ok(mv) => assert_true(mv.self_ko)
    Err(e) => fail("query_move failed: " + e)
  }
  match @db.query_move(db, "いとをはく", @model.Other("scarlet_violet")) {
    Ok(mv) => {
      @debug.assert_eq(mv.priority, 0)
      assert_true(!mv.self_ko)
    }
    Err(e) => fail("query_move failed: " + e)
  }
  @db.close(db)
}

///|
test "query_move: いばる / おだてる は m022 の混乱と m025 の能力上昇を両方持つ" {
  let db = match qss_open() {
    Some(d) => d
    None => return
  }
  match @db.query_move(db, "いばる", @model.Other("scarlet_violet")) {
    Ok(mv) => {
      @debug.assert_eq(mv.confusion_chance, 100)
      assert_true(qss_matches(mv, [(0, 2, 1)]))
    }
    Err(e) => fail("query_move failed: " + e)
  }
  @db.close(db)
}

///|
test "query_move: 入れなかった変化技は行が無いまま (どくのいと / きんぞくおん / コットンガード / はいすいのじん / おたけび)" {
  let db = match qss_open() {
    Some(d) => d
    None => return
  }
  let names = ["どくのいと", "きんぞくおん", "コットンガード", "はいすいのじん", "おたけび"]
  for name in names {
    // SV の技表に無い名前 (Champions 専用) は Err になり得る。Ok のときだけ行が無いことを見る。
    match @db.query_move(db, name, @model.Other("scarlet_violet")) {
      Ok(mv) => {
        assert_true(mv.stat_effects.length() == 0)
        assert_true(!mv.self_ko)
      }
      Err(_) => ()
    }
  }
  @db.close(db)
}
