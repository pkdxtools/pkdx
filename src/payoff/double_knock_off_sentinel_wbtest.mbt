///|
fn dko_actor(
  is_me : Bool,
  squad : Int,
  slot : @doubles.DoubleSlot,
  move_idx : Int,
  chosen : @doubles.DoubleSlot,
) -> DoubleActor {
  {
    is_me: is_me,
    squad: squad,
    slot: slot,
    move_idx: move_idx,
    target_code: 0,
    chosen: Some(chosen),
    priority: 0,
    speed: 120,
    pivot_squad: -1,
  }
}

///|
test "センチネル: ダブルのはたきおとすは たべのこし を剥がし、ターン終了の回復を止める" {
  crit_override(Some(false))
  let knock = mk_move("はたきおとす", "あく", @model.Physical, 65)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let lead = dt_mon("Lead", "ノーマル", 200, 120, 80, 80, 80, 100, knock)
  let bench = dt_mon("Bench", "ノーマル", 200, 40, 80, 40, 80, 20, splash)
  let foe = { ..dt_mon("Foe", "ノーマル", 200, 60, 80, 60, 80, 50, splash), item: "たべのこし" }
  let my = [lead, bench, bench, bench]
  let opp = [foe, bench, bench, bench]
  let state = fresh_field(my, opp)
  state.opp_hp[0] = combatant_max_hp(foe) / 2
  let actor = dko_actor(true, 0, @doubles.MyLeft, 0, @doubles.FoeLeft)
  let probe = copy_field(state)
  let _ = apply_hit(new_double_eval(), probe, actor, @doubles.FoeLeft, my, opp)
  let hp_hit = probe.opp_hp[0]
  assert_true(hp_hit < combatant_max_hp(foe) / 2)
  let got : Array[DoubleFieldHp] = []
  let finish = fn(s : DoubleFieldHp) -> Double {
    got.push(copy_field(s))
    0.0
  }
  let _ = eval_turn(new_double_eval(), state, [actor], 0, [], 0, false, my, opp, finish)
  let end = got[0]
  assert_true(item_used(end, false, 0))
  assert_eq(end.opp_hp[0], hp_hit)
  crit_override(None)
}
