///|
/// はたきおとす の DP / MC parity。own (速い) の はたきおとす は opp の持ち物を 1 ターン目に剥がす。
/// たべのこし と ひかりのねんど はどちらも剥がせる持ち物で、同じ 1.5 倍を受ける。剥がしが効いていれば
/// 2 ターン目のターン終了の回復は起きず、両者の値は DP でも MC でも一致する。
/// 感度ガード: 1.5 倍を掛けない通常の 65 威力の技とは DP の値が動く (剥がせる持ち物があるときの威力の証拠)。

///|
test "knock off parity: 剥がした たべのこし は DP と MC で回復しない" {
  let ko = mk_move("はたきおとす", "あく", @model.Physical, 65)
  let own = [wp_cmb("Knock", [ko], 200, "", "")]
  let leftover = [wp_cmb("Leftover", [wp_hit()], 100, "", "たべのこし")]
  let light = [wp_cmb("Light", [wp_hit()], 100, "", "ひかりのねんど")]
  let dp_leftover = switching_game_winrate(own, leftover, 2)
  let dp_light = switching_game_winrate(own, light, 2)
  assert_true((dp_leftover - dp_light).abs() < 0.000000001)
  let mc_leftover = team_monte_carlo_value(own, leftover, 256, 74007UL, turn_limit=2)
  let mc_light = team_monte_carlo_value(own, light, 256, 74007UL, turn_limit=2)
  assert_true((mc_leftover - mc_light).abs() < 0.000000001)
  assert_true((dp_light - mc_light).abs() < 0.05)
}

///|
test "knock off parity: 剥がせる持ち物があると 1.5 倍で DP と MC が一致する" {
  let ko = mk_move("はたきおとす", "あく", @model.Physical, 65)
  let plain = mk_move("ダミー", "あく", @model.Physical, 65)
  let own_ko = [wp_cmb("Knock", [ko], 200, "", "")]
  let own_plain = [wp_cmb("Plain", [plain], 200, "", "")]
  let opp = [wp_cmb("Light", [wp_hit()], 100, "", "ひかりのねんど")]
  let dp_ko = switching_game_winrate(own_ko, opp, 2)
  let dp_plain = switching_game_winrate(own_plain, opp, 2)
  assert_true(dp_ko - dp_plain > 0.0)
  let mc_ko = team_monte_carlo_value(own_ko, opp, 256, 74007UL, turn_limit=2)
  assert_true((dp_ko - mc_ko).abs() < 0.05)
}
