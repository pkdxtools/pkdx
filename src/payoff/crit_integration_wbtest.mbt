///|
/// 統合: キャッシュ経路 (`damage_variants_cached`) とダブル (`double_hit_parts`) で、
/// 急所キーが実際に期待値を動かすこと。キーが同じなら同じ値（キャッシュ整合）。
test "crit integration: damage_variants_cached with a きあいだめ boost has a higher mean and is cached per key" {
  crit_override(Some(true))
  let mv = crit_move("たいあたり", "ノーマル", @model.Physical, 80)
  let atk = crit_mk(crit_pokemon("アタッカー", "ノーマル", "", 150, 130, 80, 90, 80, 110), [mv])
  let dfn = crit_mk(crit_pokemon("ターゲット", "ノーマル", "", 200, 90, 110, 80, 120, 70), [mv])
  let ranks = [0, 0, 0, 0, 0]
  let cache = new_damage_cache()
  let plain = damage_variants_cached(cache, true, 0, ranks, 0, ranks, 0, [atk], [dfn])
  let boosted = damage_variants_cached(cache, true, 0, ranks, 0, ranks, 0, [atk], [dfn], atk_crit_boost=2)
  let again = damage_variants_cached(cache, true, 0, ranks, 0, ranks, 0, [atk], [dfn], atk_crit_boost=2)
  assert_true(boosted[0].mean_damage > plain[0].mean_damage)
  assert_eq(again[0].mean_damage, boosted[0].mean_damage)
  // 同じ盤面でも揮発が違えば別のエントリ (キーに載る)。
  assert_true(cache.variants_data.length() >= 2)
  crit_override(None)
}

///|
test "crit integration: double_hit_parts mixes the crit table only when the crit key is set" {
  crit_override(Some(true))
  let mv = crit_move("たいあたり", "ノーマル", @model.Physical, 80)
  let atk = crit_mk(crit_pokemon("アタッカー", "ノーマル", "", 150, 130, 80, 90, 80, 110), [mv])
  let dfn = crit_mk(crit_pokemon("ターゲット", "ノーマル", "", 200, 90, 110, 80, 120, 70), [mv])
  let none = double_hit_parts(atk, dfn, mv, 0, 0, false, crit=-1)
  let standard = double_hit_parts(atk, dfn, mv, 0, 0, false)
  let rate_1_24 = double_hit_parts(atk, dfn, mv, 0, 0, false, crit=0)
  let always = double_hit_parts(atk, dfn, mv, 0, 0, false, crit=CRIT_KEY_ALWAYS)
  assert_eq(none.dmg, standard.dmg)
  assert_true(rate_1_24.dmg > none.dmg)
  assert_true(always.dmg > rate_1_24.dmg)
  // 確率は急所では変わらない (追加効果の確率は通常表から読む)。
  assert_eq(rate_1_24.flinch_p, none.flinch_p)
  crit_override(None)
}

///|
/// 混合分布の KO 確率（MC 経路）。通常ロールの最大は HP 未満、急所ロールの最小は HP 以上
/// のとき、KO は急所の時だけ起きるので KO 頻度は急所率に一致する。きあいだめ (ブースト 2)
/// なので p = 1/2。`team_perform_attack` は急所を 1 回引き、そのロールで HP を減らす。
test "crit integration: MC KO frequency equals the crit rate when only a crit can KO" {
  crit_override(Some(true))
  let mv = crit_move("たいあたり", "ノーマル", @model.Physical, 80)
  let atk = crit_mk(crit_pokemon("アタッカー", "ノーマル", "", 150, 130, 80, 90, 80, 110), [mv])
  let dfn = crit_mk(crit_pokemon("ターゲット", "ノーマル", "", 200, 90, 110, 80, 120, 70), [mv])
  let ranks = [0, 0, 0, 0, 0]
  let input_n = build_input_with_ranks(atk, dfn, mv, 0, 0)
  let r_n = @damage.calc_damage(input_n)
  let r_c = @damage.calc_damage({ ..input_n, critical: true })
  let hp = r_c.min_damage
  assert_true(r_n.max_damage < hp)
  let rng = seeded_rng(21UL)
  let n = 8000
  let mut ko = 0
  for _ in 0..<n {
    let (after, _, _, _) = team_perform_attack(
      atk, dfn, hp, mv, rng, ranks, ranks, atk_crit_boost=2,
    )
    if after <= 0 {
      ko = ko + 1
    }
  }
  let freq = ko.to_double() / n.to_double()
  assert_true(freq > 0.46 && freq < 0.54)
  crit_override(None)
}
