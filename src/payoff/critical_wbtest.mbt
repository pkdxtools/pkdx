///|
test "crit: move table is exactly the champout +1 set (16) and the always set (3)" {
  let plus1 = [
    "ゴッドバード", "クラブハンマー", "きりさく", "クロスチョップ",
    "ブレイズキック", "エアカッター", "リーフブレード", "つじぎり",
    "シャドークロー", "サイコカッター", "クロスポイズン", "ストーンエッジ",
    "ドリルライナー", "ねらいうち", "３ぼんのや", "アクアカッター",
  ]
  assert_eq(plus1.length(), 16)
  for n in plus1 {
    assert_eq(crit_move_bonus(n), 1)
    assert_eq(crit_always_move(n), false)
  }
  for n in ["やまあらし", "こおりのいぶき", "トリックフラワー"] {
    assert_eq(crit_always_move(n), true)
    assert_eq(crit_move_bonus(n), 0)
  }
  // 状態技（きあいだめ / ドラゴンエール）は技の急所ランクには入れない。
  assert_eq(crit_move_bonus("きあいだめ"), 0)
  assert_eq(crit_move_bonus("ドラゴンエール"), 0)
}

///|
test "crit: blocking and poison-triggered ability sets" {
  assert_eq(crit_blocking_ability("カブトアーマー"), true)
  assert_eq(crit_blocking_ability("シェルアーマー"), true)
  assert_eq(crit_blocking_ability("いかりのつぼ"), false)
  assert_eq(crit_always_vs_poison_ability("ひとでなし"), true)
  assert_eq(crit_ability_bonus("きょううん"), 1)
  assert_eq(crit_ability_bonus("スナイパー"), 0)
}

///|
test "crit: dragon cheer boost is 2 for a Dragon receiver, 1 otherwise" {
  assert_eq(dragon_cheer_boost(true), 2)
  assert_eq(dragon_cheer_boost(false), 1)
  assert_eq(FOCUS_ENERGY_BOOST, 2)
}
