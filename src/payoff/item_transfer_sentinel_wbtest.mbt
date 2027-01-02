///|
test "センチネル: どろぼうは持ち物なしの使用者に相手のたべのこしを移し、使用者だけターン末に回復する" {
  let thief = flch_move("どろぼう", "あく", @model.Physical, 40, 100, 0)
  let splash = flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)
  let my_team = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [thief], "", "")]
  let opp_team = [
    ko_cmb(
      flch_pokemon("foe", "ノーマル", 200, 60),
      [splash],
      "",
      "たべのこし",
    ),
  ]
  let outs = attempt_turn_with_cache(
    flch_state(100, 200, @model.None, @model.None),
    UseMove(0),
    UseMove(0),
    my_team,
    opp_team,
    new_damage_cache(),
  )
  let mut total = 0.0
  for item in outs {
    let (p, s) = item
    if s.my_hps[0] > 100 && s.opp_item_consumed[0] {
      total = total + p
    }
  }
  assert_true(flch_close(total, 1.0))
}
