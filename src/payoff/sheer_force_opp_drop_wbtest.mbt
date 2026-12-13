///|
/// ちからずく の 1.3 倍が乗る集合 (`move_has_sheer_force_effect`) に、相手への確定能力低下
/// (対象 1 の `stat_effects`、追加効果) が入ること、自分への変化 (対象 0) と変化技は入らないこと。
/// 剥離の集合 (`opp_drop_secondary_gated`) と一致させる。

///|
fn sfo_move(
  power : Int,
  stat_effects : Array[@model.StatEffect],
) -> @model.Move {
  mk_move("テスト技", "ノーマル", @model.Physical, power, stat_effects~)
}

///|
test "sheer force: 相手への確定低下のあるダメージ技は 1.3 倍が乗る (がんせきふうじ型)" {
  let mv = sfo_move(60, [@model.StatEffect::{ stat: 4, delta: -1, target: 1 }])
  assert_true(@damage.move_has_sheer_force_effect(mv))
  assert_true(@damage.sheer_force_boost_applies("ちからずく", mv))
}

///|
test "sheer force: 自分への確定変化だけのダメージ技は 1.3 倍が乗らない (アームハンマー型)" {
  let mv = sfo_move(100, [@model.StatEffect::{ stat: 4, delta: -1, target: 0 }])
  assert_true(!@damage.move_has_sheer_force_effect(mv))
  assert_true(!@damage.sheer_force_boost_applies("ちからずく", mv))
}

///|
test "sheer force: 変化技の相手ダウンは 1.3 倍の対象にならない (power = 0)" {
  let mv = sfo_move(0, [@model.StatEffect::{ stat: 4, delta: -2, target: 1 }])
  assert_true(!@damage.move_has_sheer_force_effect(mv))
}

///|
test "sheer force: 能力変化の無い技は従来どおり 1.3 倍が乗らない (no-op)" {
  let mv = sfo_move(40, [])
  assert_true(!@damage.sheer_force_boost_applies("ちからずく", mv))
}
