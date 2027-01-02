///|
test "センチネル: みがわりは HP の 1/4 を払い、その後の攻撃は HP に当たらない" {
  let sub_move = flch_move("みがわり", "ノーマル", @model.Status, 0, 101, 0)
  let my_team = [
    flch_cmb(flch_pokemon("me", "ノーマル", 200, 120), [sub_move], ""),
  ]
  let opp_team = [
    flch_cmb(
      flch_pokemon("foe", "ノーマル", 200, 60),
      [flch_move("たいあたり", "ノーマル", @model.Physical, 40, 100, 0)],
      "",
    ),
  ]
  let outs = attempt_turn_with_cache(
    flch_state(200, 200, @model.None, @model.None),
    UseMove(0),
    UseMove(0),
    my_team,
    opp_team,
    new_damage_cache(),
  )
  let mut total = 0.0
  for item in outs {
    let (p, s) = item
    if s.my_hps[0] == 150 {
      total = total + p
    }
  }
  assert_true(flch_close(total, 1.0))
}
