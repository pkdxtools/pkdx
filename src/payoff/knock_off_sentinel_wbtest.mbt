///|
test "センチネル: はたきおとすは命中で相手の持ち物を剥がす" {
  let knock = flch_move("はたきおとす", "あく", @model.Physical, 65, 100, 0)
  let my_team = [
    flch_cmb(flch_pokemon("me", "ノーマル", 200, 120), [knock], ""),
  ]
  let opp_team = [
    {
      ..flch_cmb(
        flch_pokemon("foe", "ノーマル", 200, 60),
        [flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)],
        "",
      ),
      item: "たべのこし",
    },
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
    if s.opp_hps[0] < 200 && s.opp_item_consumed[0] {
      total = total + p
    }
  }
  assert_true(flch_close(total, 1.0))
}
