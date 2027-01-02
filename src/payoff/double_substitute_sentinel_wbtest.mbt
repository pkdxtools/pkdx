///|
fn sbs_four(
  a : Combatant,
  b : Combatant,
  c : Combatant,
  d : Combatant,
) -> Array[Combatant] {
  [a, b, c, d]
}

///|
test "センチネル: ダブルみがわりの DP 値は はねる より高い（身代わりが一撃を受ける）" {
  crit_override(Some(false))
  let sub = mk_move("みがわり", "ノーマル", @model.Status, 0, accuracy=101)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let lead_sub = dt_mon("LeadSub", "ノーマル", 200, 40, 80, 40, 80, 200, sub)
  let lead_sp = dt_mon("LeadSP", "ノーマル", 200, 40, 80, 40, 80, 200, splash)
  let ally = dt_mon("Ally", "ノーマル", 180, 40, 80, 40, 80, 30, splash)
  let foe = dt_mon("Foe", "ノーマル", 180, 140, 80, 40, 80, 50, hit)
  let opp = sbs_four(foe, ally, ally, ally)
  let my_targets = [[0], [0], [0], [0]]
  let opp_targets = [[5], [0], [0], [0]]
  let v_sub = double_dp_value(
    new_dp_search(),
    new_double_eval(),
    fresh_field(sbs_four(lead_sub, ally, ally, ally), opp),
    1,
    sbs_four(lead_sub, ally, ally, ally),
    opp,
    my_targets,
    opp_targets,
    NashSolverConfig::default(),
  )
  let v_sp = double_dp_value(
    new_dp_search(),
    new_double_eval(),
    fresh_field(sbs_four(lead_sp, ally, ally, ally), opp),
    1,
    sbs_four(lead_sp, ally, ally, ally),
    opp,
    my_targets,
    opp_targets,
    NashSolverConfig::default(),
  )
  assert_true(v_sub > v_sp)
  crit_override(None)
}
