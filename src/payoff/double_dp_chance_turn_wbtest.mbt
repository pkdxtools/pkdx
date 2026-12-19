///|
/// ダブル DP の確率つき追加効果が、深さ 2 以上の最初のターンでも枝を分けることを pin する白箱テスト。
///
/// 相手 X (攻撃側) は味方 L より速い。L のミストボール (50%: 相手 X の特攻 -1) は X の行動の後に入る。
/// したがって 1 ターン目の低下は 2 ターン目の X の攻撃だけを変える。
/// - turn_limit = 1: 低下は終端の前に効かない。確率つきと確率なしの値は一致する。
/// - turn_limit = 2: 1 ターン目の低下が 2 ターン目の X の与ダメージを変え、値が動く。
///   1 ターン目を枝分けしない旧仕様 (`branch_secondary = turns_left <= 1`) では、この差が 0 になる。

///|
/// L (味方の特殊攻撃) と X (相手の特殊攻撃、速い) の 1v1 + 控え。
/// `chance` が真なら L の技は ミストボール (50%: 相手の特攻 -1) で、偽なら同じ威力・タイプの無関係な名前。
/// 確率つき低下の段階は A/B/C/D/S = 0..4 で、ミストボール は index 2 (特攻)。
fn ddc_side(chance : Bool) -> (Array[Combatant], Array[Combatant], Array[Array[Int]], Array[Array[Int]]) {
  let ball = if chance {
    mk_move("ミストボール", "フェアリー", @model.Special, 90, accuracy=100)
  } else {
    mk_move("ミストフォース", "フェアリー", @model.Special, 90, accuracy=100)
  }
  let surf = mk_move("なみのり", "みず", @model.Special, 90, accuracy=100)
  // 味方: L が攻撃、R は状態技 (攻撃しない)。
  let l = dt_mon("L", "あく", 200, 90, 90, 100, 90, 150, ball)
  let r = dt_status("R", 120, 200)
  // 相手: X が特殊攻撃 (速い)、Y は状態技。
  let x = dt_mon("X", "じめん", 300, 90, 90, 150, 90, 200, surf)
  let y = dt_status("Y", 60, 300)
  let my = [l, r, dt_status("B0", 40, 200), dt_status("B1", 30, 200)]
  let opp = [x, y, dt_status("C0", 40, 300), dt_status("C1", 30, 300)]
  let my_t = [[0], [7], [7], [7]]
  let opp_t = [[0], [7], [7], [7]]
  (my, opp, my_t, opp_t)
}

///|
/// 確率つき (ミストボール) と確率なし (ミストフォース) の 2 つの値の差。
fn ddc_gap(turn_limit : Int) -> Double raise NashCliError {
  let (my_c, opp_c, my_t, opp_t) = ddc_side(true)
  let (my_p, opp_p, _, _) = ddc_side(false)
  let config = NashSolverConfig::default()
  let vc = double_dp_cell(new_double_eval(), my_c, opp_c, my_t, opp_t, config, turn_limit)
  let vp = double_dp_cell(new_double_eval(), my_p, opp_p, my_t, opp_t, config, turn_limit)
  (vc - vp).abs()
}

///|
/// 終端は 1 ターン目: 低下は 2 ターン目以降の攻撃にしか効かないので、値は一致する。
test "double_dp chance turn: turn_limit 1 is unchanged by a chance drop after the foe moved" {
  assert_true(ddc_gap(1) < 1.0e-12)
}

///|
/// 深さ 2: 1 ターン目の確率つき低下が 2 ターン目の X の与ダメージを変える。旧仕様 (1 ターン目を枝分けしない) では 0。
test "double_dp chance turn: turn_limit 2 values a chance drop on the first turn" {
  assert_true(ddc_gap(2) > 1.0e-6)
}
