///|
test "crit: probability per key matches Showdown gen9 critMult [24, 8, 2, 1]" {
  assert_eq(crit_probability(CRIT_KEY_NONE), 0.0)
  assert_eq(crit_probability(0), 1.0 / 24.0)
  assert_eq(crit_probability(1), 1.0 / 8.0)
  assert_eq(crit_probability(2), 0.5)
  assert_eq(crit_probability(3), 1.0)
  assert_eq(crit_probability(CRIT_KEY_ALWAYS), 1.0)
}

///|
test "crit: a plain damaging move has stage 0 (1/24)" {
  crit_override(Some(true))
  let k = crit_key_for(true, "たいあたり", "", "", "ヒトカゲ", 0, "", false)
  assert_eq(k, 0)
  crit_override(None)
}

///|
test "crit: a status move never crits" {
  crit_override(Some(true))
  let k = crit_key_for(false, "やまあらし", "", "", "", 0, "", false)
  assert_eq(k, CRIT_KEY_NONE)
  crit_override(None)
}

///|
test "crit: +1 moves from champout (ストーンエッジ / つじぎり / ねらいうち) give stage 1" {
  crit_override(Some(true))
  assert_eq(crit_key_for(true, "ストーンエッジ", "", "", "", 0, "", false), 1)
  assert_eq(crit_key_for(true, "つじぎり", "", "", "", 0, "", false), 1)
  assert_eq(crit_key_for(true, "ねらいうち", "", "", "", 0, "", false), 1)
  assert_eq(crit_key_for(true, "３ぼんのや", "", "", "", 0, "", false), 1)
  crit_override(None)
}

///|
test "crit: always-crit moves from champout (やまあらし / こおりのいぶき / トリックフラワー) give key 3" {
  crit_override(Some(true))
  assert_eq(crit_key_for(true, "やまあらし", "", "", "", 0, "", false), 3)
  assert_eq(crit_key_for(true, "こおりのいぶき", "", "", "", 0, "", false), 3)
  assert_eq(crit_key_for(true, "トリックフラワー", "", "", "", 0, "", false), 3)
  crit_override(None)
}

///|
test "crit: unavailable crit moves (あんこくきょうだ / すいりゅうれんだ) are not modelled" {
  crit_override(Some(true))
  assert_eq(crit_key_for(true, "あんこくきょうだ", "", "", "", 0, "", false), 0)
  assert_eq(crit_key_for(true, "すいりゅうれんだ", "", "", "", 0, "", false), 0)
  crit_override(None)
}

///|
test "crit: きょううん is +1, スナイパー itself does not change the ratio" {
  crit_override(Some(true))
  assert_eq(crit_key_for(true, "たいあたり", "きょううん", "", "", 0, "", false), 1)
  assert_eq(crit_key_for(true, "たいあたり", "スナイパー", "", "", 0, "", false), 0)
  crit_override(None)
}

///|
test "crit: カブトアーマー / シェルアーマー on the defender block every crit, including always-crit moves" {
  crit_override(Some(true))
  assert_eq(crit_key_for(true, "たいあたり", "", "", "", 0, "カブトアーマー", false), CRIT_KEY_NONE)
  assert_eq(crit_key_for(true, "たいあたり", "", "", "", 0, "シェルアーマー", false), CRIT_KEY_NONE)
  assert_eq(crit_key_for(true, "こおりのいぶき", "", "", "", 0, "シェルアーマー", false), CRIT_KEY_NONE)
  assert_eq(crit_key_for(true, "たいあたり", "", "", "", 0, "スナイパー", false), 0)
  crit_override(None)
}

///|
test "crit: ひとでなし is always-crit only against a poisoned defender" {
  crit_override(Some(true))
  assert_eq(crit_key_for(true, "たいあたり", "ひとでなし", "", "", 0, "", true), CRIT_KEY_ALWAYS)
  assert_eq(crit_key_for(true, "たいあたり", "ひとでなし", "", "", 0, "", false), 0)
  crit_override(None)
}

///|
test "crit: ピントレンズ +1, ながねぎ +2 only for カモネギ / ネギガナイト" {
  crit_override(Some(true))
  assert_eq(crit_key_for(true, "たいあたり", "", "ピントレンズ", "", 0, "", false), 1)
  assert_eq(crit_key_for(true, "たいあたり", "", "ながねぎ", "カモネギ", 0, "", false), 2)
  assert_eq(crit_key_for(true, "たいあたり", "", "ながねぎ", "ネギガナイト", 0, "", false), 2)
  assert_eq(crit_key_for(true, "たいあたり", "", "ながねぎ", "ピカチュウ", 0, "", false), 0)
  crit_override(None)
}

///|
test "crit: stages add up and cap at key 3 (きあいだめ 2 + ピントレンズ 1)" {
  crit_override(Some(true))
  assert_eq(crit_key_for(true, "たいあたり", "", "ピントレンズ", "", 2, "", false), 3)
  assert_eq(crit_key_for(true, "つじぎり", "きょううん", "", "", 2, "", false), 3)
  crit_override(None)
}

///|
test "crit: PKDX_NO_CRIT=1 turns every key to NONE (env read and override)" {
  @env.set_env_var("PKDX_NO_CRIT", "1")
  crit_override(None)
  assert_eq(crit_enabled(), false)
  assert_eq(crit_key_for(true, "やまあらし", "きょううん", "ピントレンズ", "", 2, "", true), CRIT_KEY_NONE)
  @env.set_env_var("PKDX_NO_CRIT", "")
  crit_override(None)
  assert_eq(crit_enabled(), true)
  crit_override(None)
}

///|
/// DB の威力 1 は可変威力・固定ダメージ・OHKO の占位値。payoff は威力を解決しないので
/// 急所を混ぜない（きあいだめ・ピントレンズがあっても NONE）。威力 2 以上の実在技は対象。
test "crit: power-1 placeholder moves (カウンター / ちきゅうなげ / ジャイロボール) never crit" {
  crit_override(Some(true))
  let atk = crit_fixture_atk()
  let dfn = crit_fixture_dfn()
  for name in ["カウンター", "ちきゅうなげ", "ジャイロボール"] {
    let mv = crit_move(name, "ノーマル", @model.Physical, 1)
    assert_eq(crit_eligible_power(mv.power), false)
    assert_eq(attack_crit_key(atk, dfn, false, false, mv, 2, false), CRIT_KEY_NONE)
  }
  let real = crit_move("たいあたり", "ノーマル", @model.Physical, 40)
  assert_eq(crit_eligible_power(real.power), true)
  assert_eq(attack_crit_key(atk, dfn, false, false, real, 0, false), 0)
  crit_override(None)
}
