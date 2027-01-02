///|
fn itc_scarf_move(name : String, cat : @model.MoveCategory, power : Int) -> @model.Move {
  flch_move(name, "ノーマル", cat, power, 100, 0)
}

///|
fn itc_turn(
  my_team : Array[Combatant],
  opp_team : Array[Combatant],
  my_choice : Int,
  opp_choice : Int,
) -> Array[(Double, SwitchingGameState)] {
  let start = {
    ..flch_state(200, 200, @model.None, @model.None),
    my_choice,
    opp_choice,
  }
  attempt_turn_with_cache(
    start,
    UseMove(0),
    UseMove(0),
    my_team,
    opp_team,
    new_damage_cache(),
  )
}

///|
test "item transfer choice: 先に行動した側は後から受けたこだわりスカーフで固定されない" {
  let trick = itc_scarf_move("トリック", @model.Status, 0)
  let splash = itc_scarf_move("はねる", @model.Status, 0)
  let me = [
    ko_cmb(flch_pokemon("me", "ノーマル", 200, 60), [trick], "", "こだわりスカーフ"),
  ]
  let foe = [ko_cmb(flch_pokemon("foe", "ノーマル", 200, 120), [splash], "", "")]
  let outs = itc_turn(me, foe, -1, -1)
  assert_true(flch_close(it_mass(outs, fn(s) { s.opp_choice == -1 }), 1.0))
  assert_true(flch_close(it_mass(outs, fn(s) { s.my_choice == -1 }), 1.0))
}

///|
test "item transfer choice: 後から受けた側は受けたこだわりスカーフで固定される" {
  let trick = itc_scarf_move("トリック", @model.Status, 0)
  let splash = itc_scarf_move("はねる", @model.Status, 0)
  let me = [
    ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [trick], "", "こだわりスカーフ"),
  ]
  let foe = [ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [splash], "", "")]
  let outs = itc_turn(me, foe, -1, -1)
  assert_true(flch_close(it_mass(outs, fn(s) { s.opp_choice == 0 }), 1.0))
  assert_true(flch_close(it_mass(outs, fn(s) { s.my_choice == -1 }), 1.0))
}

///|
test "item transfer choice: どろぼうで持ち物を得た使用者は固定されず、奪われた側は解除される" {
  let thief = itc_scarf_move("どろぼう", @model.Physical, 40)
  let splash = itc_scarf_move("はねる", @model.Status, 0)
  let me = [ko_cmb(flch_pokemon("me", "あく", 200, 60), [thief], "", "")]
  let foe = [
    ko_cmb(flch_pokemon("foe", "ノーマル", 200, 120), [splash], "", "こだわりスカーフ"),
  ]
  let outs = itc_turn(me, foe, -1, -1)
  assert_true(flch_close(it_mass(outs, fn(s) { s.my_choice == -1 }), 1.0))
  assert_true(flch_close(it_mass(outs, fn(s) { s.opp_choice == -1 }), 1.0))
  assert_true(flch_close(it_mass(outs, fn(s) { s.my_item_override[0] == Some("こだわりスカーフ") }), 1.0))
}

///|
test "item transfer choice: 受けた固定は次のターンも残り、持ち物と一緒に読まれる" {
  let trick = itc_scarf_move("トリック", @model.Status, 0)
  let splash = itc_scarf_move("はねる", @model.Status, 0)
  let me = [
    ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [trick], "", "こだわりスカーフ"),
  ]
  let foe = [ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [splash], "", "")]
  let first = itc_turn(me, foe, -1, -1)
  let me_plain = [
    ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [splash], "", ""),
  ]
  let mut second = 0.0
  for item in first {
    let (p, s) = item
    let next = attempt_turn_with_cache(
      s,
      UseMove(0),
      UseMove(0),
      me_plain,
      foe,
      new_damage_cache(),
    )
    for item2 in next {
      let (p2, s2) = item2
      if s2.opp_choice == 0 &&
        s2.opp_item_override[0] == Some("こだわりスカーフ") &&
        s2.my_item_consumed[0] {
        second = second + p * p2
      }
    }
  }
  assert_true(flch_close(second, 1.0))
}
