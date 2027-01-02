///|
fn dsw_four(
  a : Combatant,
  b : Combatant,
  c : Combatant,
  d : Combatant,
) -> Array[Combatant] {
  [a, b, c, d]
}

///|
fn dsw_codes() -> Array[Array[Int]] {
  [[0], [0], [0], [0]]
}

///|
fn dsw_sub_move() -> @model.Move {
  mk_move("みがわり", "ノーマル", @model.Status, 0, accuracy=101)
}

///|
fn dsw_splash() -> @model.Move {
  mk_move("はねる", "ノーマル", @model.Status, 0)
}

///|
fn dsw_hit() -> @model.Move {
  mk_move("たいあたり", "ノーマル", @model.Physical, 100)
}

///|
fn dsw_burn() -> @model.Move {
  mk_move("おにび", "ほのお", @model.Status, 0, status_effect=Some((@model.BurnKind, 100)))
}

///|
fn dsw_actor(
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
/// 味方（MyRight）も みがわり を持たせ、入力に みがわり があるので `sub_live = 1` にする。
fn dsw_my_side(lead : Combatant, ally : Combatant) -> Array[Combatant] {
  let bench = dt_mon("Bench", "ノーマル", 200, 40, 80, 40, 80, 20, dsw_splash())
  dsw_four(lead, ally, bench, bench)
}

///|
fn dsw_opp_side(foe : Combatant, foe2 : Combatant) -> Array[Combatant] {
  let bench = dt_mon("OppBench", "ノーマル", 200, 40, 80, 40, 80, 20, dsw_splash())
  dsw_four(foe, foe2, bench, bench)
}

///|
fn dsw_dp_final(
  state : DoubleFieldHp,
  actor : DoubleActor,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> DoubleFieldHp {
  let got : Array[DoubleFieldHp] = []
  let finish = fn(s : DoubleFieldHp) -> Double {
    got.push(s)
    0.0
  }
  let _ = eval_turn(new_double_eval(), state, [actor], 0, [], 0, false, my, opp, finish)
  got[0]
}

///|
test "ダブルみがわり: 使用は最大 HP の 1/4 を払い、同じ残 HP の身代わりを出す" {
  let lead = dt_mon("Lead", "ノーマル", 200, 40, 80, 40, 80, 120, dsw_sub_move())
  let foe = dt_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 40, dsw_splash())
  let my = dsw_my_side(lead, lead)
  let opp = dsw_opp_side(foe, foe)
  let state = fresh_field(my, opp)
  let max_hp = combatant_max_hp(lead)
  assert_eq(state.sub_live, 1)
  dsub_use(state, @doubles.MyLeft, max_hp)
  assert_eq(state.my_hp[0], max_hp - max_hp / 4)
  assert_eq(state.sub[0], max_hp / 4)
  assert_eq(dsub_at(state, @doubles.MyLeft), max_hp / 4)
}

///|
test "ダブルみがわり: 既に有る・現在 HP が 1/4 以下・最大 HP 1 は失敗して HP を払わない" {
  let lead = dt_mon("Lead", "ノーマル", 200, 40, 80, 40, 80, 120, dsw_sub_move())
  let foe = dt_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 40, dsw_splash())
  let my = dsw_my_side(lead, lead)
  let opp = dsw_opp_side(foe, foe)
  let max_hp = combatant_max_hp(lead)
  let existing = fresh_field(my, opp)
  existing.sub[0] = 10
  dsub_use(existing, @doubles.MyLeft, max_hp)
  assert_eq(existing.my_hp[0], max_hp)
  assert_eq(existing.sub[0], 10)
  let low = fresh_field(my, opp)
  low.my_hp[0] = max_hp / 4
  dsub_use(low, @doubles.MyLeft, max_hp)
  assert_eq(low.my_hp[0], max_hp / 4)
  assert_eq(low.sub[0], 0)
  let tiny = fresh_field(my, opp)
  dsub_use(tiny, @doubles.MyLeft, 1)
  assert_eq(tiny.my_hp[0], max_hp)
  assert_eq(tiny.sub[0], 0)
}

///|
test "ダブルみがわり: DP と MC の使用は同じ残 HP と身代わりになる" {
  let lead = dt_mon("Lead", "ノーマル", 200, 40, 80, 40, 80, 120, dsw_sub_move())
  let foe = dt_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 40, dsw_splash())
  let my = dsw_my_side(lead, lead)
  let opp = dsw_opp_side(foe, foe)
  let max_hp = combatant_max_hp(lead)
  let actor = dsw_actor(true, 0, @doubles.MyLeft, 0, @doubles.FoeLeft)
  let state_mc = fresh_field(my, opp)
  resolve_actor_sampled(new_double_eval(), state_mc, actor, seeded_rng(1), my, opp)
  let state_dp = dsw_dp_final(fresh_field(my, opp), actor, my, opp)
  assert_eq(state_dp.my_hp[0], max_hp - max_hp / 4)
  assert_eq(state_mc.my_hp[0], state_dp.my_hp[0])
  assert_eq(state_mc.sub[0], state_dp.sub[0])
  assert_eq(state_mc.sub[0], max_hp / 4)
}

///|
test "ダブルみがわり: 単発の一撃は身代わりを割るが超過は使用者へ行かない" {
  crit_override(Some(false))
  let ally = dt_mon("Ally", "ノーマル", 200, 40, 80, 40, 80, 30, dsw_sub_move())
  let lead = dt_mon("Lead", "ノーマル", 200, 140, 80, 40, 80, 120, dsw_hit())
  let foe = dt_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 40, dsw_splash())
  let my = dsw_my_side(lead, ally)
  let opp = dsw_opp_side(foe, foe)
  let state = fresh_field(my, opp)
  state.sub[2] = 30
  let cache = new_double_eval()
  let actor = dsw_actor(true, 0, @doubles.MyLeft, 0, @doubles.FoeLeft)
  let connected = apply_hit(cache, state, actor, @doubles.FoeLeft, my, opp)
  assert_true(connected)
  assert_eq(state.sub[2], 0)
  assert_eq(state.opp_hp[0], combatant_max_hp(foe))
  crit_override(None)
}

///|
test "ダブルみがわり: 残り HP より小さい一撃は身代わりだけを削り、本体は減らない" {
  crit_override(Some(false))
  let ally = dt_mon("Ally", "ノーマル", 200, 40, 80, 40, 80, 30, dsw_sub_move())
  let lead = dt_mon("Lead", "ノーマル", 200, 140, 80, 40, 80, 120, dsw_hit())
  let foe = dt_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 40, dsw_splash())
  let my = dsw_my_side(lead, ally)
  let opp = dsw_opp_side(foe, foe)
  let state = fresh_field(my, opp)
  state.sub[2] = 2000
  let cache = new_double_eval()
  let actor = dsw_actor(true, 0, @doubles.MyLeft, 0, @doubles.FoeLeft)
  let _ = apply_hit(cache, state, actor, @doubles.FoeLeft, my, opp)
  assert_true(state.sub[2] > 0)
  assert_true(state.sub[2] < 2000)
  assert_eq(state.opp_hp[0], combatant_max_hp(foe))
  crit_override(None)
}

///|
test "ダブルみがわり: 多段は段ごとに吸収し、割れた後の段は本体へ通る" {
  let foe = dt_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 40, dsw_splash())
  let lead = dt_mon("Lead", "ノーマル", 200, 40, 80, 40, 80, 120, dsw_sub_move())
  let my = dsw_my_side(lead, lead)
  let opp = dsw_opp_side(foe, foe)
  let max_hp = combatant_max_hp(foe)
  let breaks = fresh_field(my, opp)
  breaks.sub[2] = 10
  dsub_absorb(breaks, @doubles.FoeLeft, 60, 2)
  assert_eq(breaks.sub[2], 0)
  assert_eq(breaks.opp_hp[0], max_hp - 30)
  let exact = fresh_field(my, opp)
  exact.sub[2] = 40
  dsub_absorb(exact, @doubles.FoeLeft, 60, 2)
  assert_eq(exact.sub[2], 0)
  assert_eq(exact.opp_hp[0], max_hp)
  let intact = fresh_field(my, opp)
  intact.sub[2] = 100
  dsub_absorb(intact, @doubles.FoeLeft, 60, 2)
  assert_eq(intact.sub[2], 40)
  assert_eq(intact.opp_hp[0], max_hp)
}

///|
test "ダブルみがわり: 全体技は対象ごとの身代わりを別々に吸収する" {
  crit_override(Some(false))
  let ally = dt_mon("Ally", "ノーマル", 200, 40, 80, 40, 80, 30, dsw_sub_move())
  let lead = dt_mon("Lead", "ノーマル", 200, 140, 80, 40, 80, 120, dsw_hit())
  let foe = dt_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 40, dsw_splash())
  let my = dsw_my_side(lead, ally)
  let opp = dsw_opp_side(foe, foe)
  let state = fresh_field(my, opp)
  state.sub[2] = 10
  state.sub[3] = 2000
  let cache = new_double_eval()
  let actor = dsw_actor(true, 0, @doubles.MyLeft, 0, @doubles.FoeLeft)
  let _ = apply_hit(cache, state, actor, @doubles.FoeLeft, my, opp)
  let _ = apply_hit(cache, state, actor, @doubles.FoeRight, my, opp)
  assert_eq(state.sub[2], 0)
  assert_true(state.sub[3] > 0)
  assert_true(state.sub[3] < 2000)
  assert_eq(state.opp_hp[0], combatant_max_hp(foe))
  assert_eq(state.opp_hp[1], combatant_max_hp(foe))
  crit_override(None)
}

///|
test "ダブルみがわり: 味方の攻撃は味方の身代わりに吸われ、てだすけは素通しになる" {
  crit_override(Some(false))
  let ally = dt_mon("Ally", "ノーマル", 200, 40, 80, 40, 80, 30, dsw_sub_move())
  let lead = dt_mon("Lead", "ノーマル", 200, 140, 80, 40, 80, 120, dsw_hit())
  let foe = dt_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 40, dsw_splash())
  let my = dsw_my_side(lead, ally)
  let opp = dsw_opp_side(foe, foe)
  let state = fresh_field(my, opp)
  state.sub[1] = 2000
  let cache = new_double_eval()
  let actor = dsw_actor(true, 0, @doubles.MyLeft, 0, @doubles.MyRight)
  let _ = apply_hit(cache, state, actor, @doubles.MyRight, my, opp)
  assert_true(state.sub[1] < 2000)
  assert_eq(state.my_hp[1], combatant_max_hp(ally))
  let helping = mk_move("てだすけ", "ノーマル", @model.Status, 0)
  assert_false(dsub_blocks_status(state, @doubles.MyRight, "", helping))
  crit_override(None)
}

///|
test "ダブルみがわり: 音技とすりぬけは身代わりを無視する" {
  crit_override(Some(false))
  let ally = dt_mon("Ally", "ノーマル", 200, 40, 80, 40, 80, 30, dsw_sub_move())
  let lead = dt_mon("Lead", "ノーマル", 200, 140, 80, 40, 80, 120, dsw_hit())
  let foe = dt_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 40, dsw_splash())
  let cache = new_double_eval()
  let sound = mk_move("ハイパーボイス", "ノーマル", @model.Special, 90)
  let lead_sound = dt_mon("Lead", "ノーマル", 200, 140, 80, 40, 80, 120, sound)
  let my_sound = dsw_my_side(lead_sound, ally)
  let opp = dsw_opp_side(foe, foe)
  let state_sound = fresh_field(my_sound, opp)
  state_sound.sub[2] = 2000
  let actor_sound = dsw_actor(true, 0, @doubles.MyLeft, 0, @doubles.FoeLeft)
  let _ = apply_hit(cache, state_sound, actor_sound, @doubles.FoeLeft, my_sound, opp)
  assert_eq(state_sound.sub[2], 2000)
  assert_true(state_sound.opp_hp[0] < combatant_max_hp(foe))
  let lead_pierce = { ..lead, ability: "すりぬけ" }
  let my_pierce = dsw_my_side(lead_pierce, ally)
  let state_pierce = fresh_field(my_pierce, opp)
  state_pierce.sub[2] = 2000
  let actor_pierce = dsw_actor(true, 0, @doubles.MyLeft, 0, @doubles.FoeLeft)
  let _ = apply_hit(cache, state_pierce, actor_pierce, @doubles.FoeLeft, my_pierce, opp)
  assert_eq(state_pierce.sub[2], 2000)
  assert_true(state_pierce.opp_hp[0] < combatant_max_hp(foe))
  crit_override(None)
}

///|
test "ダブルみがわり: 相手対象の変化技は身代わり越しに止まり、使用者の変化技は通る" {
  let ally = dt_mon("Ally", "ノーマル", 200, 40, 80, 40, 80, 30, dsw_sub_move())
  let lead = dt_mon("Lead", "ノーマル", 200, 140, 80, 40, 80, 120, dsw_burn())
  let foe = dt_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 40, dsw_splash())
  let my = dsw_my_side(lead, ally)
  let opp = dsw_opp_side(foe, foe)
  let actor = dsw_actor(true, 0, @doubles.MyLeft, 0, @doubles.FoeLeft)
  let blocked = fresh_field(my, opp)
  blocked.sub[2] = 30
  let after_blocked = dsw_dp_final(blocked, actor, my, opp)
  assert_false(is_burned(status_at(after_blocked, @doubles.FoeLeft)))
  assert_eq(after_blocked.sub[2], 30)
  let open = fresh_field(my, opp)
  let after_open = dsw_dp_final(open, actor, my, opp)
  assert_true(is_burned(status_at(after_open, @doubles.FoeLeft)))
}

///|
test "ダブルみがわり: 交代で身代わりは消え、バトンタッチの交代だけ残す" {
  let ally = dt_mon("Ally", "ノーマル", 200, 40, 80, 40, 80, 30, dsw_sub_move())
  let lead = dt_mon("Lead", "ノーマル", 200, 140, 80, 40, 80, 120, dsw_hit())
  let foe = dt_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 40, dsw_splash())
  let my = dsw_my_side(lead, ally)
  let opp = dsw_opp_side(foe, foe)
  let plain = fresh_field(my, opp)
  plain.sub[2] = 30
  set_slot_squad(plain, 2, 2)
  assert_eq(plain.sub[2], 0)
  let baton = fresh_field(my, opp)
  baton.sub[2] = 30
  set_slot_squad(baton, 2, 2, baton=true)
  assert_eq(baton.sub[2], 30)
}

///|
test "ダブルみがわり: いかくは身代わりの相手に効かない" {
  let ally = dt_mon("Ally", "ノーマル", 200, 40, 80, 40, 80, 30, dsw_sub_move())
  let lead = dt_mon("Lead", "ノーマル", 200, 140, 80, 40, 80, 120, dsw_splash())
  let intim = { ..lead, ability: "いかく" }
  let foe = dt_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 40, dsw_splash())
  let my = dsw_my_side(intim, ally)
  let opp = dsw_opp_side(foe, foe)
  let before = fresh_field(my, opp)
  let ranks_before = read_ranks(before, 2)
  before.sub[2] = 30
  let ranks_blocked = read_ranks(before, 2)
  intimidate_onto(before, 0, 2, my, opp)
  assert_eq(read_ranks(before, 2), ranks_blocked)
  let open = fresh_field(my, opp)
  intimidate_onto(open, 0, 2, my, opp)
  assert_true(read_ranks(open, 2) != ranks_before)
}

///|
test "ダブルみがわり: おかたづけは両側の身代わりを外す" {
  let ally = dt_mon("Ally", "ノーマル", 200, 40, 80, 40, 80, 30, dsw_sub_move())
  let lead = dt_mon("Lead", "ノーマル", 200, 140, 80, 40, 80, 120, dsw_splash())
  let foe = dt_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 40, dsw_splash())
  let my = dsw_my_side(lead, ally)
  let opp = dsw_opp_side(foe, foe)
  let state = fresh_field(my, opp)
  state.sub[0] = 10
  state.sub[1] = 20
  state.sub[2] = 30
  state.sub[3] = 40
  dsub_clear_all(state)
  assert_eq(state.sub[0] + state.sub[1] + state.sub[2] + state.sub[3], 0)
}

///|
test "ダブルみがわり: DP と MC は一撃の後の HP と身代わりが一致する（割れる場合と残る場合）" {
  crit_override(Some(false))
  let ally = dt_mon("Ally", "ノーマル", 200, 40, 80, 40, 80, 30, dsw_sub_move())
  let lead = dt_mon("Lead", "ノーマル", 200, 140, 80, 40, 80, 120, dsw_hit())
  let foe = dt_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 40, dsw_splash())
  let my = dsw_my_side(lead, ally)
  let opp = dsw_opp_side(foe, foe)
  let actor = dsw_actor(true, 0, @doubles.MyLeft, 0, @doubles.FoeLeft)
  for sub_hp in [30, 2000] {
    let start = fresh_field(my, opp)
    start.sub[2] = sub_hp
    let state_mc = copy_field(start)
    resolve_actor_sampled(new_double_eval(), state_mc, actor, seeded_rng(1), my, opp)
    let state_dp = dsw_dp_final(copy_field(start), actor, my, opp)
    assert_eq(state_mc.opp_hp[0], state_dp.opp_hp[0])
    assert_eq(state_mc.sub[2], state_dp.sub[2])
    assert_eq(state_mc.my_hp[0], state_dp.my_hp[0])
  }
  crit_override(None)
}

///|
test "ダブルみがわり: サイドチェンジは身代わりを体と一緒に入れ替える（DP と MC）" {
  let switch_mv = mk_move("サイドチェンジ", "エスパー", @model.Status, 0, priority=2)
  let user = dt_mon("User", "ノーマル", 200, 40, 80, 40, 80, 120, switch_mv)
  let ally = dt_mon("Ally", "ノーマル", 200, 40, 80, 40, 80, 30, dsw_sub_move())
  let foe = dt_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 40, dsw_splash())
  let my = dsw_my_side(user, ally)
  let opp = dsw_opp_side(foe, foe)
  let actor = { ..dsw_actor(true, 0, @doubles.MyLeft, 0, @doubles.MyLeft), target_code: 7 }
  let start = fresh_field(my, opp)
  start.my_hp[0] = 120
  start.sub[0] = 30
  start.sub[1] = 50
  let state_dp = dsw_dp_final(copy_field(start), actor, my, opp)
  let state_mc = copy_field(start)
  resolve_actor_sampled(new_double_eval(), state_mc, actor, seeded_rng(1), my, opp)
  for s in [state_dp, state_mc] {
    assert_eq(s.pos[0], 1)
    assert_eq(s.pos[1], 0)
    assert_eq(hp_at(s, @doubles.MyRight), 120)
    assert_eq(dsub_at(s, @doubles.MyRight), 30)
    assert_eq(dsub_at(s, @doubles.MyLeft), 50)
  }
}

///|
test "ダブルみがわり: キラースピンは身代わりが全部吸った相手に毒を付けず、身代わりの無い相手には付ける（DP と MC）" {
  crit_override(Some(false))
  let killer = mk_move("キラースピン", "どく", @model.Physical, 30, accuracy=101)
  let user = dt_mon("Kill", "ノーマル", 200, 140, 80, 40, 80, 120, killer)
  let helper = dt_mon("Helper", "ノーマル", 200, 40, 80, 40, 80, 30, dsw_sub_move())
  let foe = dt_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 40, dsw_splash())
  let my = dsw_my_side(user, helper)
  let opp = dsw_opp_side(foe, foe)
  let max_foe = combatant_max_hp(foe)
  let mc_actor = { ..dsw_actor(true, 0, @doubles.MyLeft, 0, @doubles.FoeLeft), target_code: 5 }
  for sub_hp in [2000, 1] {
    let start = fresh_field(my, opp)
    start.sub[2] = sub_hp
    add_hazard_layer(start, true, HAZARD_STEALTH)
    let (_, state_dp) = resolve_opening_turn(
      new_double_eval(), copy_field(start), my, opp,
      [[5], [7], [7], [7]], [[7], [7], [7], [7]],
      Some(@doubles.Use(0)), None, Some(@doubles.Use(0)), None,
    )
    let state_mc = copy_field(start)
    resolve_actor_sampled(new_double_eval(), state_mc, mc_actor, seeded_rng(1), my, opp)
    for s in [state_dp, state_mc] {
      assert_true(s.sub[2] < sub_hp)
      assert_eq(s.opp_hp[0], max_foe)
      assert_false(status_at(s, @doubles.FoeLeft) is @model.Poison)
      assert_true(s.opp_hp[1] < max_foe)
      assert_true(status_at(s, @doubles.FoeRight) is @model.Poison)
      assert_eq(hazard_at(s, true, HAZARD_STEALTH), 0)
    }
  }
  crit_override(None)
}
