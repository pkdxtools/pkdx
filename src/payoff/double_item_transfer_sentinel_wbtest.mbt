///|
test "センチネル: ダブルのどろぼうは持ち物なしの使用者に相手のたべのこしを移し、使用者だけターン末に回復する" {
  crit_override(Some(false))
  let thief = mk_move("どろぼう", "あく", @model.Physical, 40)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let user = dt_mon("User", "ノーマル", 200, 120, 80, 80, 80, 100, thief)
  let foe = {
    ..dt_mon("Foe", "ノーマル", 200, 60, 80, 60, 80, 50, splash),
    item: "たべのこし",
  }
  let bench = dt_mon("Bench", "ノーマル", 200, 40, 80, 40, 80, 20, splash)
  let my = [user, bench, bench, bench]
  let opp = [foe, bench, bench, bench]
  let state = fresh_field(my, opp)
  state.my_hp[0] = combatant_max_hp(user) / 2
  let my_before = state.my_hp[0]
  let actor : DoubleActor = {
    is_me: true,
    squad: 0,
    slot: @doubles.MyLeft,
    move_idx: 0,
    target_code: 0,
    chosen: Some(@doubles.FoeLeft),
    priority: 0,
    speed: 120,
    pivot_squad: -1,
  }
  let probe = copy_field(state)
  let _ = apply_hit(new_double_eval(), probe, actor, @doubles.FoeLeft, my, opp)
  let hp_hit = probe.opp_hp[0]
  let got : Array[DoubleFieldHp] = []
  let finish = fn(s : DoubleFieldHp) -> Double {
    got.push(copy_field(s))
    0.0
  }
  let _ = eval_turn(new_double_eval(), state, [actor], 0, [], 0, false, my, opp, finish)
  let end = got[0]
  assert_true(end.my_hp[0] > my_before)
  assert_eq(end.opp_hp[0], hp_hit)
  assert_eq(battle_mon(end, true, 0, my, opp).item, "たべのこし")
  assert_eq(battle_mon(end, false, 0, my, opp).item, "")
  crit_override(None)
}
