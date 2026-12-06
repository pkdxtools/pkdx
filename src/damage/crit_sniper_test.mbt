///|
/// スナイパー (Showdown `onModifyDamage` の chainModify(1.5)): 急所に当たったときだけ
/// 最終段で 1.5 倍。急所 1.5 倍と掛けて 2.25 倍 (champout TOKUSEIINFO_SYN_097)。
test "sniper: crit with スナイパー is about 1.5x the plain crit (2.25x the normal hit)" {
  let atk = mk_pokemon_typed("アタッカー", "ノーマル", "", 100, 150, 80, 80, 80, 100)
  let dfn = mk_pokemon_typed("ターゲット", "ノーマル", "", 200, 80, 100, 80, 100, 80)
  let mv = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let normal = @damage.calc_damage(mk_damage_input(atk, dfn, mv))
  let crit = @damage.calc_damage(mk_damage_input(atk, dfn, mv, critical=true))
  let sniper = @damage.calc_damage(
    mk_damage_input(atk, dfn, mv, critical=true, atk_ability="スナイパー"),
  )
  let plain_crit_max = crit.max_damage.to_double()
  let sniper_max = sniper.max_damage.to_double()
  // 16 ロール最大値の比が 1.5 (丸め込みの誤差を見込む)。
  let ratio = sniper_max / plain_crit_max
  assert_true(ratio > 1.45 && ratio < 1.55)
  // 通常ヒット比では概ね 2.25 倍。
  let vs_normal = sniper_max / normal.max_damage.to_double()
  assert_true(vs_normal > 2.2 && vs_normal < 2.3)
}

///|
test "sniper: スナイパー does nothing on a non-critical hit" {
  let atk = mk_pokemon_typed("アタッカー", "ノーマル", "", 100, 150, 80, 80, 80, 100)
  let dfn = mk_pokemon_typed("ターゲット", "ノーマル", "", 200, 80, 100, 80, 100, 80)
  let mv = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let plain = @damage.calc_damage(mk_damage_input(atk, dfn, mv))
  let sniper = @damage.calc_damage(mk_damage_input(atk, dfn, mv, atk_ability="スナイパー"))
  assert_eq(plain.max_damage, sniper.max_damage)
  assert_eq(plain.min_damage, sniper.min_damage)
}
