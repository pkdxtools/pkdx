///|
/// ダブルのしろいハーブとものまねハーブ。味方の上昇はコピーしない。

///|
fn dh_splash() -> @model.Move {
  dst_splash()
}

///|
fn dh_with(mon : Combatant, item : String, ability : String) -> Combatant {
  { ..mon, item, ability }
}

///|
test "double herb flag stays off when nobody holds a stat herb" {
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 40)
  let me = de_mon("Me", "ノーマル", 200, 100, 80, 40, 80, 100, hit)
  let foe = de_mon("Foe", "ノーマル", 200, 100, 80, 40, 80, 50, hit)
  let quiet = fresh_field(de_pair(me, dst_dead()), de_pair(foe, dst_dead()))
  @debug.assert_eq(quiet.herb_live, 0)
}

///|
test "ダブル しろいハーブ: インファイトの自己ダウンを戻して消費する" {
  let brawl = mk_move("インファイト", "かくとう", @model.Physical, 20, accuracy=101, stat_effects=[
    @model.StatEffect::{ stat: 1, delta: -1, target: 0 },
    @model.StatEffect::{ stat: 3, delta: -1, target: 0 },
  ])
  let me = dh_with(
    de_mon("Me", "ノーマル", 220, 120, 80, 40, 80, 100, brawl),
    "しろいハーブ",
    "",
  )
  let foe = de_mon("Foe", "ノーマル", 220, 40, 80, 40, 80, 40, dh_splash())
  let (_, field) = de_open(
    de_pair(me, dst_dead()),
    de_pair(foe, dst_dead()),
    de_codes(0, 7),
    de_codes(0, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(read_ranks(field, 0), [0, 0, 0, 0, 0, 0, 0])
  @debug.assert_eq(item_used(field, true, 0), true)
  @debug.assert_eq(field.herb_live, 1)
}

///|
test "ダブル しろいハーブ: 登場時いかくの攻撃低下を戻して消費する" {
  let splash = dh_splash()
  let me = dh_with(
    de_mon("Me", "ノーマル", 200, 100, 80, 40, 80, 80, splash),
    "しろいハーブ",
    "",
  )
  let foe = de_mon(
    "Foe", "ノーマル", 200, 100, 80, 40, 80, 90, splash, ability="いかく",
  )
  let field = fresh_field(de_pair(me, dst_dead()), de_pair(foe, dst_dead()))
  @debug.assert_eq(read_ranks(field, 0), [0, 0, 0, 0, 0, 0, 0])
  @debug.assert_eq(item_used(field, true, 0), true)
  let plain = de_mon("Plain", "ノーマル", 200, 100, 80, 40, 80, 80, splash)
  let dropped = fresh_field(de_pair(plain, dst_dead()), de_pair(foe, dst_dead()))
  @debug.assert_eq(read_ranks(dropped, 0), [-1, 0, 0, 0, 0, 0, 0])
}

///|
test "ダブル ものまねハーブ: 相手のとおぼえをコピーし、味方はコピーしない" {
  let dance = mk_move("とおぼえ", "ノーマル", @model.Status, 0, accuracy=101, stat_effects=[
    @model.StatEffect::{ stat: 0, delta: 1, target: 0 },
  ])
  let splash = dh_splash()
  let me = de_mon("Me", "ノーマル", 200, 100, 80, 40, 80, 120, dance)
  let ally = dh_with(
    de_mon("Ally", "ノーマル", 200, 80, 80, 40, 80, 50, splash),
    "ものまねハーブ",
    "",
  )
  let foe = dh_with(
    de_mon("Foe", "ノーマル", 200, 80, 80, 40, 80, 40, splash),
    "ものまねハーブ",
    "",
  )
  let foe2 = de_mon("Foe2", "ノーマル", 200, 80, 80, 40, 80, 30, splash)
  let (_, field) = de_open(
    de_four(me, ally, dst_dead(), dst_dead()),
    de_four(foe, foe2, dst_dead(), dst_dead()),
    de_codes(7, 7),
    de_codes(7, 7),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
  )
  @debug.assert_eq(read_ranks(field, 0), [1, 0, 0, 0, 0, 0, 0])
  @debug.assert_eq(read_ranks(field, 1), [0, 0, 0, 0, 0, 0, 0])
  @debug.assert_eq(read_ranks(field, 2), [1, 0, 0, 0, 0, 0, 0])
  @debug.assert_eq(read_ranks(field, 3), [0, 0, 0, 0, 0, 0, 0])
  @debug.assert_eq(item_used(field, false, 0), true)
  @debug.assert_eq(item_used(field, true, 1), false)
  let (_, next) = de_cont(
    field,
    de_four(me, ally, dst_dead(), dst_dead()),
    de_four(foe, foe2, dst_dead(), dst_dead()),
    de_codes(7, 7),
    de_codes(7, 7),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
  )
  @debug.assert_eq(read_ranks(next, 0), [2, 0, 0, 0, 0, 0, 0])
  @debug.assert_eq(read_ranks(next, 2), [1, 0, 0, 0, 0, 0, 0])
}

///|
test "ダブル ものまねハーブ: あまのじゃくは相手の上昇を反転してコピーする" {
  let dance = mk_move("つるぎのまい", "ノーマル", @model.Status, 0, accuracy=101, stat_effects=[
    @model.StatEffect::{ stat: 0, delta: 2, target: 0 },
  ])
  let splash = dh_splash()
  let me = de_mon("Me", "ノーマル", 200, 100, 80, 40, 80, 100, dance)
  let foe = dh_with(
    de_mon("Foe", "ノーマル", 200, 80, 80, 40, 80, 40, splash),
    "ものまねハーブ",
    "あまのじゃく",
  )
  let (_, field) = de_open(
    de_pair(me, dst_dead()),
    de_pair(foe, dst_dead()),
    de_codes(7, 7),
    de_codes(7, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(read_ranks(field, 2), [-2, 0, 0, 0, 0, 0, 0])
  @debug.assert_eq(item_used(field, false, 0), true)
}
