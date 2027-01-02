///|
/// どろぼう / トリック の移しを DP と MC で同じ値にする。感度ガード: 移しを使わない同じ技とは値が動く。
test "item transfer parity: 奪った たべのこし のターン末回復は DP と MC で一致する" {
  let thief = mk_move("どろぼう", "あく", @model.Physical, 40)
  let dummy = mk_move("ダミー", "あく", @model.Physical, 40)
  let own_thief = [wp_cmb("Thief", [thief], 200, "", "")]
  let own_plain = [wp_cmb("Plain", [dummy], 200, "", "")]
  let opp = [wp_cmb("Leftover", [wp_hit()], 100, "", "たべのこし")]
  let dp_steal = switching_game_winrate(own_thief, opp, 2)
  let dp_plain = switching_game_winrate(own_plain, opp, 2)
  let mc_steal = team_monte_carlo_value(own_thief, opp, 256, 74007UL, turn_limit=2)
  assert_true((dp_steal - mc_steal).abs() < 0.05)
  assert_true((dp_steal - dp_plain).abs() > 0.0001)
}

///|
test "item transfer parity: トリックで入れ替えた たべのこし は DP と MC で一致する" {
  let trick = mk_move("トリック", "エスパー", @model.Status, 0)
  let dummy = mk_move("ダミー", "エスパー", @model.Status, 0)
  let own_trick = [wp_cmb("Trick", [trick], 200, "", "")]
  let own_plain = [wp_cmb("Plain", [dummy], 200, "", "")]
  let opp = [wp_cmb("Leftover", [wp_hit()], 100, "", "たべのこし")]
  let dp_trick = switching_game_winrate(own_trick, opp, 2)
  let dp_plain = switching_game_winrate(own_plain, opp, 2)
  let mc_trick = team_monte_carlo_value(own_trick, opp, 256, 74007UL, turn_limit=2)
  assert_true((dp_trick - mc_trick).abs() < 0.05)
  assert_true((dp_trick - dp_plain).abs() > 0.0001)
}
