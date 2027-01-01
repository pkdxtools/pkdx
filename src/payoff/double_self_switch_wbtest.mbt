///|
/// ダブルの命中後自己交代。とんぼがえり / ボルトチェンジ / クイックターン。

///|
fn dss_four(
  a : Combatant,
  b : Combatant,
  c : Combatant,
  d : Combatant,
) -> Array[Combatant] {
  [a, b, c, d]
}

///|
fn dss_codes() -> Array[Array[Int]] {
  [[0], [0], [0], [0]]
}

///|
fn dss_has(actions : Array[@doubles.DoubleAction], want : @doubles.DoubleAction) -> Bool {
  for a in actions {
    if a == want {
      return true
    }
  }
  false
}

///|
test "ダブル自己交代: とんぼがえりは命中のあと控えに出て、後攻は控えを殴る" {
  crit_override(Some(false))
  let pivot = mk_move("とんぼがえり", "むし", @model.Physical, 70)
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let lead = dt_mon("Lead", "むし", 180, 160, 80, 40, 80, 200, pivot)
  let ally = dt_mon("Ally", "ノーマル", 180, 40, 80, 40, 80, 30, splash)
  let bench0 = dt_mon("Bench0", "ノーマル", 180, 40, 80, 40, 80, 20, splash)
  let bench1 = dt_mon("Bench1", "ノーマル", 180, 40, 80, 40, 80, 10, splash)
  let foe = dt_mon("Foe", "ノーマル", 180, 140, 80, 40, 80, 50, hit)
  let foe_ally = dt_mon("FoeAlly", "ノーマル", 180, 40, 80, 40, 80, 40, splash)
  let my = dss_four(lead, ally, bench0, bench1)
  let opp = dss_four(foe, foe_ally, dt_status("OB0", 15, 180), dt_status("OB1", 12, 180))
  let (_, field) = de_open(
    my, opp, dss_codes(), dss_codes(),
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.UseOn(0, @doubles.MyLeft)),
    Some(@doubles.Use(0)),
  )
  let pivot_dmg = double_move_mean(lead, foe, pivot)
  let hit_dmg = double_move_mean(foe, bench0, hit)
  assert_true(pivot_dmg > 0)
  assert_true(hit_dmg > 0)
  assert_eq(field.pos[0], 2)
  assert_eq(field.my_hp[0], 180)
  assert_eq(field.my_hp[2], 180 - hit_dmg)
  assert_eq(field.opp_hp[0], 180 - pivot_dmg)
  crit_override(None)
}

///|
test "ダブル自己交代: ボルトチェンジとクイックターンも命中後に交代する" {
  crit_override(Some(false))
  let names = ["ボルトチェンジ", "クイックターン"]
  let types = ["でんき", "みず"]
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  for n in 0..<names.length() {
    let pivot = mk_move(names[n], types[n], @model.Special, 70)
    let lead = dt_mon("Lead", types[n], 160, 40, 80, 160, 80, 180, pivot)
    let ally = dt_mon("Ally", "ノーマル", 160, 40, 80, 40, 80, 30, splash)
    let bench0 = dt_mon("Bench0", "ノーマル", 160, 40, 80, 40, 80, 20, splash)
    let bench1 = dt_mon("Bench1", "ノーマル", 160, 40, 80, 40, 80, 10, splash)
    let foe = dt_mon("Foe", "ノーマル", 160, 40, 80, 40, 80, 40, splash)
    let my = dss_four(lead, ally, bench0, bench1)
    let opp = dss_four(foe, foe, foe, foe)
    let (_, field) = de_open(
      my, opp, dss_codes(), dss_codes(),
      Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 1)),
      Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
    )
    assert_eq(field.pos[0], 3)
    assert_true(field.opp_hp[0] < 160)
  }
  crit_override(None)
}

///|
test "ダブル自己交代: 外れ・まもる・タイプ無効・使用者のひんしでは出ない" {
  crit_override(Some(false))
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let miss = mk_move("とんぼがえり", "むし", @model.Physical, 70, accuracy=0)
  let pivot = mk_move("とんぼがえり", "むし", @model.Physical, 70)
  let volt = mk_move("ボルトチェンジ", "でんき", @model.Special, 70)
  let wall = mk_move("まもる", "ノーマル", @model.Status, 0, priority=4)
  let ko = mk_move("たいあたり", "ノーマル", @model.Physical, 200)
  let lead_miss = dt_mon("Lead", "むし", 120, 160, 40, 40, 40, 200, miss)
  let lead = dt_mon("Lead", "むし", 120, 160, 40, 40, 40, 80, pivot)
  let volt_lead = dt_mon("Volt", "でんき", 120, 40, 40, 160, 40, 200, volt)
  let ally = dt_mon("Ally", "ノーマル", 120, 40, 80, 40, 80, 30, splash)
  let bench0 = dt_mon("Bench0", "ノーマル", 120, 40, 80, 40, 80, 20, splash)
  let bench1 = dt_mon("Bench1", "ノーマル", 120, 40, 80, 40, 80, 10, splash)
  let my_miss = dss_four(lead_miss, ally, bench0, bench1)
  let my = dss_four(lead, ally, bench0, bench1)
  let my_volt = dss_four(volt_lead, ally, bench0, bench1)
  let foe_splash = dt_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 40, splash)
  let foe_wall = dt_mon("Wall", "ノーマル", 200, 40, 80, 40, 80, 40, wall)
  let ground = dt_mon("Ground", "じめん", 200, 40, 80, 40, 80, 40, splash)
  let foe_ko = dt_mon("KO", "ノーマル", 200, 200, 80, 40, 80, 200, ko)
  let opp_splash = dss_four(foe_splash, foe_splash, foe_splash, foe_splash)
  let (_, missed) = de_open(
    my_miss, opp_splash, dss_codes(), dss_codes(),
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(missed.pos[0], 0)
  let opp_wall = dss_four(foe_wall, foe_splash, foe_splash, foe_splash)
  let (_, blocked) = de_open(
    my, opp_wall, dss_codes(), [[7], [0], [0], [0]],
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(blocked.pos[0], 0)
  let opp_ground = dss_four(ground, foe_splash, foe_splash, foe_splash)
  let (_, immune) = de_open(
    my_volt, opp_ground, dss_codes(), dss_codes(),
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(immune.pos[0], 0)
  let opp_ko = dss_four(foe_ko, foe_splash, foe_splash, foe_splash)
  let (_, fainted) = de_open(
    my, opp_ko, dss_codes(), dss_codes(),
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.UseOn(0, @doubles.MyLeft)),
    Some(@doubles.Use(0)),
  )
  assert_eq(fainted.my_hp[0], 0)
  assert_eq(fainted.pos[0], 0)
  crit_override(None)
}

///|
test "ダブル自己交代: 生きている控えが無い、または味方スロットにいる控えは出さない" {
  let pivot = mk_move("とんぼがえり", "むし", @model.Physical, 70)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let lead = dt_mon("Lead", "むし", 160, 120, 80, 40, 80, 100, pivot)
  let ally = dt_mon("Ally", "ノーマル", 160, 40, 80, 40, 80, 80, splash)
  let dead = dst_dead()
  let my_none = dss_four(lead, ally, dead, dead)
  let opp = dss_four(ally, ally, ally, ally)
  let state = fresh_field(my_none, opp)
  let none = legal_slot_actions(
    lead, [0], @doubles.MyLeft, field_of(state), bench_occupants(
      state, true, bench_squads(state, true),
    ),
  )
  assert_true(dss_has(none, @doubles.UseOn(0, @doubles.FoeLeft)))
  assert_true(!dss_has(none, @doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)))
  let bench0 = dt_mon("Bench0", "ノーマル", 160, 40, 80, 40, 80, 20, splash)
  let bench1 = dt_mon("Bench1", "ノーマル", 160, 40, 80, 40, 80, 10, splash)
  let my = dss_four(lead, ally, bench0, bench1)
  let live = fresh_field(my, opp)
  let acts = legal_slot_actions(
    lead, [0], @doubles.MyLeft, field_of(live), bench_occupants(
      live, true, bench_squads(live, true),
    ),
  )
  assert_true(dss_has(acts, @doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)))
  assert_true(dss_has(acts, @doubles.UseOnSwitch(0, @doubles.FoeLeft, 1)))
  assert_true(!dss_has(acts, @doubles.UseOn(0, @doubles.FoeLeft)))
  let joints = side_joints(lead, ally, [0], [0])
  for joint in joints {
    assert_true(!double_claims_conflict(joint.left, joint.right))
  }
}

///|
test "ダブル自己交代: 解決時に行き先が場にいれば出ない" {
  crit_override(Some(false))
  let pivot = mk_move("とんぼがえり", "むし", @model.Physical, 70)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let lead = dt_mon("Lead", "むし", 160, 140, 80, 40, 80, 200, pivot)
  let ally = dt_mon("Ally", "ノーマル", 160, 40, 80, 40, 80, 30, splash)
  let bench0 = dt_mon("Bench0", "ノーマル", 160, 40, 80, 40, 80, 20, splash)
  let bench1 = dt_mon("Bench1", "ノーマル", 160, 40, 80, 40, 80, 10, splash)
  let foe = dt_mon("Foe", "ノーマル", 160, 40, 80, 40, 80, 40, splash)
  let my = dss_four(lead, ally, bench0, bench1)
  let opp = dss_four(foe, foe, foe, foe)
  let (_, field) = de_open(
    my, opp, dss_codes(), dss_codes(),
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.BenchTo(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(field.pos[1], 2)
  assert_eq(field.pos[0], 0)
  crit_override(None)
}

///|
test "ダブル自己交代: ロールアウトも命中後に控えへ出す" {
  crit_override(Some(false))
  let pivot = mk_move("とんぼがえり", "むし", @model.Physical, 70)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let lead = dt_mon("Lead", "むし", 160, 140, 80, 40, 80, 120, pivot)
  let ally = dt_mon("Ally", "ノーマル", 160, 40, 80, 40, 80, 30, splash)
  let bench0 = dt_mon("Bench0", "ノーマル", 160, 40, 80, 40, 80, 20, splash)
  let bench1 = dt_mon("Bench1", "ノーマル", 160, 40, 80, 40, 80, 10, splash)
  let foe = dt_mon("Foe", "ノーマル", 160, 40, 80, 40, 80, 40, splash)
  let my = dss_four(lead, ally, bench0, bench1)
  let opp = dss_four(foe, foe, foe, foe)
  let state = fresh_field(my, opp)
  let actor : DoubleActor = {
    is_me: true,
    squad: 0,
    slot: @doubles.MyLeft,
    move_idx: 0,
    target_code: 0,
    chosen: Some(@doubles.FoeLeft),
    priority: 0,
    speed: 120,
    pivot_squad: 2,
  }
  resolve_actor_sampled(new_double_eval(), state, actor, seeded_rng(1), my, opp)
  assert_eq(state.pos[0], 2)
  assert_true(state.opp_hp[0] < 160)
  crit_override(None)
}
