///|
test "item transfer paths: 交代してきた相手の たべのこし を どろぼう が奪う" {
  let thief = flch_move("どろぼう", "あく", @model.Physical, 40, 100, 0)
  let splash = flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)
  let me = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [thief], "", "")]
  let foe = [
    ko_cmb(flch_pokemon("lead", "ノーマル", 200, 60), [splash], "", ""),
    ko_cmb(flch_pokemon("holder", "ノーマル", 200, 60), [splash], "", "たべのこし"),
  ]
  let outs = attempt_turn_with_cache(
    pl_parity_state(me, foe),
    UseMove(0),
    Switch(1),
    me,
    foe,
    new_damage_cache(),
  )
  assert_true(
    flch_close(
      it_mass(outs, fn(s) {
        s.opp_item_consumed[1] &&
        s.my_item_override.length() > 0 &&
        s.my_item_override[0] == Some("たべのこし")
      }),
      1.0,
    ),
  )
}

///|
test "item transfer paths: 交代してきた相手と トリック で持ち物を入れ替え、一度だけ移す" {
  let trick = flch_move("トリック", "エスパー", @model.Status, 0, 100, 0)
  let splash = flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)
  let me = [
    ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [trick], "", "ひかりのねんど"),
  ]
  let foe = [
    ko_cmb(flch_pokemon("lead", "ノーマル", 200, 60), [splash], "", ""),
    ko_cmb(flch_pokemon("holder", "ノーマル", 200, 60), [splash], "", "たべのこし"),
  ]
  let outs = attempt_turn_with_cache(
    pl_parity_state(me, foe),
    UseMove(0),
    Switch(1),
    me,
    foe,
    new_damage_cache(),
  )
  assert_true(
    flch_close(
      it_mass(outs, fn(s) {
        s.my_item_override.length() > 0 &&
        s.my_item_override[0] == Some("たべのこし") &&
        s.opp_item_override.length() > 1 &&
        s.opp_item_override[1] == Some("ひかりのねんど") &&
        !s.my_item_consumed[0] &&
        !s.opp_item_consumed[1]
      }),
      1.0,
    ),
  )
}

///|
test "item transfer paths: 交代してきた相手から はたきおとす は持ち物を剥がす" {
  let knock = flch_move("はたきおとす", "あく", @model.Physical, 65, 100, 0)
  let splash = flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)
  let me = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [knock], "", "")]
  let foe = [
    ko_cmb(flch_pokemon("lead", "ノーマル", 200, 60), [splash], "", ""),
    ko_cmb(flch_pokemon("holder", "ノーマル", 200, 60), [splash], "", "たべのこし"),
  ]
  let outs = attempt_turn_with_cache(
    pl_parity_state(me, foe),
    UseMove(0),
    Switch(1),
    me,
    foe,
    new_damage_cache(),
  )
  assert_true(flch_close(it_mass(outs, fn(s) { s.opp_item_consumed[1] }), 1.0))
}

///|
test "item transfer paths: 交代してきた相手がねんちゃくなら どろぼう は奪えない" {
  let thief = flch_move("どろぼう", "あく", @model.Physical, 40, 100, 0)
  let splash = flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)
  let me = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [thief], "", "")]
  let foe = [
    ko_cmb(flch_pokemon("lead", "ノーマル", 200, 60), [splash], "", ""),
    ko_cmb(flch_pokemon("holder", "ノーマル", 200, 60), [splash], "ねんちゃく", "たべのこし"),
  ]
  let outs = attempt_turn_with_cache(
    pl_parity_state(me, foe),
    UseMove(0),
    Switch(1),
    me,
    foe,
    new_damage_cache(),
  )
  assert_true(flch_close(it_mass(outs, fn(s) { s.opp_item_consumed[1] }), 0.0))
}

///|
test "item transfer paths: 行動できない相手 (リチャージ) に当たった どろぼう は奪う" {
  let thief = flch_move("どろぼう", "あく", @model.Physical, 40, 100, 0)
  let splash = flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)
  let me = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [thief], "", "")]
  let foe = [
    ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [splash], "", "たべのこし"),
  ]
  let start = { ..pl_parity_state(me, foe), opp_must_recharge: [true] }
  let outs = attempt_turn_with_cache(
    start,
    UseMove(0),
    UseMove(0),
    me,
    foe,
    new_damage_cache(),
  )
  assert_true(
    flch_close(
      it_mass(outs, fn(s) {
        s.opp_item_consumed[0] &&
        s.my_item_override.length() > 0 &&
        s.my_item_override[0] == Some("たべのこし")
      }),
      1.0,
    ),
  )
}

///|
test "item transfer paths: 行動できない相手 (ねむり) に当たった どろぼう は奪う" {
  let thief = flch_move("どろぼう", "あく", @model.Physical, 40, 100, 0)
  let splash = flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)
  let me = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [thief], "", "")]
  let foe = [
    ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [splash], "", "たべのこし"),
  ]
  let start = { ..pl_parity_state(me, foe), opp_status: [@model.Sleep(2)] }
  let outs = attempt_turn_with_cache(
    start,
    UseMove(0),
    UseMove(0),
    me,
    foe,
    new_damage_cache(),
  )
  assert_true(
    flch_close(
      it_mass(outs, fn(s) {
        s.opp_item_consumed[0] &&
        s.my_item_override.length() > 0 &&
        s.my_item_override[0] == Some("たべのこし")
      }),
      1.0,
    ),
  )
}

///|
test "item transfer paths: 行動できない相手 (リチャージ) に はたきおとす は持ち物を剥がす" {
  let knock = flch_move("はたきおとす", "あく", @model.Physical, 65, 100, 0)
  let splash = flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)
  let me = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [knock], "", "")]
  let foe = [
    ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [splash], "", "たべのこし"),
  ]
  let start = { ..pl_parity_state(me, foe), opp_must_recharge: [true] }
  let outs = attempt_turn_with_cache(
    start,
    UseMove(0),
    UseMove(0),
    me,
    foe,
    new_damage_cache(),
  )
  assert_true(flch_close(it_mass(outs, fn(s) { s.opp_item_consumed[0] }), 1.0))
}

///|
test "item transfer paths: 行動できない相手の身代わりは どろぼう を止め、HP も削らせない" {
  let thief = flch_move("どろぼう", "あく", @model.Physical, 40, 100, 0)
  let splash = flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)
  let me = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [thief], "", "")]
  let foe = [
    ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [splash], "", "たべのこし"),
  ]
  let foe_max = combatant_max_hp(foe[0])
  let start = {
    ..pl_parity_state(me, foe),
    opp_must_recharge: [true],
    opp_sub: 50,
  }
  let outs = attempt_turn_with_cache(
    start,
    UseMove(0),
    UseMove(0),
    me,
    foe,
    new_damage_cache(),
  )
  assert_true(flch_close(it_mass(outs, fn(s) { s.opp_item_consumed[0] }), 0.0))
  assert_true(flch_close(it_mass(outs, fn(s) { s.opp_hps[0] == foe_max }), 1.0))
}

///|
test "item transfer paths: 行動できない相手の身代わりは はたきおとす を止め、HP も削らせない" {
  let knock = flch_move("はたきおとす", "あく", @model.Physical, 65, 100, 0)
  let splash = flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)
  let me = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [knock], "", "")]
  let foe = [
    ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [splash], "", "たべのこし"),
  ]
  let foe_max = combatant_max_hp(foe[0])
  let start = {
    ..pl_parity_state(me, foe),
    opp_must_recharge: [true],
    opp_sub: 50,
  }
  let outs = attempt_turn_with_cache(
    start,
    UseMove(0),
    UseMove(0),
    me,
    foe,
    new_damage_cache(),
  )
  assert_true(flch_close(it_mass(outs, fn(s) { s.opp_item_consumed[0] }), 0.0))
  assert_true(flch_close(it_mass(outs, fn(s) { s.opp_hps[0] == foe_max }), 1.0))
}

///|
test "item transfer paths: ほしがるは ゴースト に当たらないので奪えない (両者技)" {
  let covet = flch_move("ほしがる", "ノーマル", @model.Physical, 60, 100, 0)
  let splash = flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)
  let me = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [covet], "", "")]
  let foe = [
    ko_cmb(flch_pokemon("ghost", "ゴースト", 200, 60), [splash], "", "たべのこし"),
  ]
  let outs = attempt_turn_with_cache(
    pl_parity_state(me, foe),
    UseMove(0),
    UseMove(0),
    me,
    foe,
    new_damage_cache(),
  )
  assert_true(flch_close(it_mass(outs, fn(s) { s.opp_item_consumed[0] }), 0.0))
}

///|
test "item transfer paths: ほしがるは交代してきた ゴースト に当たらないので奪えない" {
  let covet = flch_move("ほしがる", "ノーマル", @model.Physical, 60, 100, 0)
  let splash = flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)
  let me = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [covet], "", "")]
  let foe = [
    ko_cmb(flch_pokemon("lead", "ノーマル", 200, 60), [splash], "", ""),
    ko_cmb(flch_pokemon("ghost", "ゴースト", 200, 60), [splash], "", "たべのこし"),
  ]
  let outs = attempt_turn_with_cache(
    pl_parity_state(me, foe),
    UseMove(0),
    Switch(1),
    me,
    foe,
    new_damage_cache(),
  )
  assert_true(flch_close(it_mass(outs, fn(s) { s.opp_item_consumed[1] }), 0.0))
}
