///|
fn sen_four(
  a : Combatant,
  b : Combatant,
  c : Combatant,
  d : Combatant,
) -> Array[Combatant] {
  [a, b, c, d]
}

///|
fn sen_codes() -> Array[Array[Int]] {
  [[0], [0], [0], [0]]
}

///|
test "センチネル: ダブルすてゼリフの DP 値は はねる より高い（低下と控えへの交代）" {
  crit_override(Some(false))
  let shot = mk_move("すてゼリフ", "あく", @model.Status, 0, accuracy=100)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let lead_ps = dt_mon("LeadPS", "ノーマル", 180, 40, 80, 40, 80, 200, shot)
  let lead_sp = dt_mon("LeadSP", "ノーマル", 180, 40, 80, 40, 80, 200, splash)
  let ally = dt_mon("Ally", "ノーマル", 180, 40, 80, 40, 80, 30, splash)
  let ghost = dt_mon("Ghost", "ゴースト", 180, 40, 80, 40, 80, 20, splash)
  let foe = dt_mon("Foe", "ノーマル", 180, 140, 80, 40, 80, 50, hit)
  let opp = sen_four(foe, ally, ally, ally)
  let v_ps = double_dp_cell(
    new_double_eval(),
    sen_four(lead_ps, ally, ghost, ally),
    opp,
    sen_codes(),
    sen_codes(),
    NashSolverConfig::default(),
    1,
  )
  let v_sp = double_dp_cell(
    new_double_eval(),
    sen_four(lead_sp, ally, ghost, ally),
    opp,
    sen_codes(),
    sen_codes(),
    NashSolverConfig::default(),
    1,
  )
  assert_true(v_ps > v_sp)
  crit_override(None)
}
