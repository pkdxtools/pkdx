///|
fn status_ability_input() -> @model.DamageCalcInput {
  let mon = mk_pokemon("test", 90, 100, 95, 100, 95, 90)
  mk_damage_input(
    mon,
    mon,
    mk_move("つじぎり", "あく", @model.Physical, 70),
    atk_stat_override=153,
    def_stat_override=100,
    stat_system=@model.Champions,
  )
}

///|
fn expect_equivalent_damage(
  actual : @model.DamageCalcInput,
  expected : @model.DamageCalcInput,
) -> Unit raise {
  assert_same_rolls(@damage.calc_damage(actual), @damage.calc_damage(expected))
}

///|
test "Champions Toxic Boost doubles physical move power only when the attacker is poisoned" {
  let base = status_ability_input()
  let user = { ..base, atk_ability: "どくぼうそう", }
  let doubled = { ..base, move_: { ..base.move_, power: 140, }, }
  let active : Array[@model.StatusCondition] = [Poison, BadPoison(3)]
  for status in active {
    expect_equivalent_damage({ ..user, atk_status_condition: status, }, doubled)
  }
  let inactive : Array[@model.StatusCondition] = [
    None,
    Paralyze,
    Burn,
    Sleep(2),
    Freeze(1),
    Drowsy(0),
  ]
  for status in inactive {
    expect_equivalent_damage(
      { ..user, atk_status_condition: status, def_status_condition: Poison, },
      base,
    )
  }
  let facade = { ..base.move_, name: "からげんき", }
  expect_equivalent_damage(
    { ..user, move_: facade, atk_status_condition: Poison, },
    { ..base, move_: { ..facade, power: 280, }, },
  )
}

///|
test "Champions Guts boosts Attack after ranks for each major status but not drowsiness" {
  let base = { ..status_ability_input(), atk_rank: -1, }
  let user = { ..base, atk_ability: "こんじょう", }
  let boosted = { ..base, atk_rank: 0, atk_stat_override: 153 * 2 / 3 * 3 / 2, }
  let active : Array[@model.StatusCondition] = [
    Burn,
    Paralyze,
    Poison,
    BadPoison(0),
    Sleep(1),
    RestSleep(2),
    Freeze(1),
  ]
  for status in active {
    expect_equivalent_damage({ ..user, atk_status_condition: status, }, boosted)
  }
  let inactive : Array[@model.StatusCondition] = [None, Drowsy(1)]
  for status in inactive {
    expect_equivalent_damage(
      { ..user, atk_status_condition: status, def_status_condition: Burn, },
      base,
    )
  }
}

///|
test "status abilities distinguish move category, offensive stat and battle rules" {
  let base = status_ability_input()
  let special = {
    ..base,
    move_: mk_move("かえんほうしゃ", "ほのお", @model.Special, 90),
  }
  let standard = { ..base, stat_system: @model.Standard, }
  for ability in ["どくぼうそう", "こんじょう"] {
    expect_equivalent_damage(
      { ..special, atk_ability: ability, atk_status_condition: Poison, },
      special,
    )
    expect_equivalent_damage(
      { ..standard, atk_ability: ability, atk_status_condition: Poison, },
      standard,
    )
  }
  let press = {
    ..base,
    move_: mk_move("ボディプレス", "かくとう", @model.Physical, 80),
  }
  expect_equivalent_damage(
    { ..press, atk_ability: "こんじょう", atk_status_condition: Burn, },
    press,
  )
  expect_equivalent_damage(
    {
      ..press,
      atk_ability: "どくぼうそう",
      atk_status_condition: Poison,
    },
    { ..press, move_: { ..press.move_, power: 160, }, },
  )
}
