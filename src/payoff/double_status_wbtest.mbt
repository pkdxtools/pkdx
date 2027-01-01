///|
fn dst_gap(a : Double, b : Double) -> Double {
  (a - b).abs()
}

///|
fn dst_dead() -> Combatant {
  dt_status("Dead", 1, 0)
}

///|
fn dst_pair(lead : Combatant, ally : Combatant) -> Array[Combatant] {
  let dead = dst_dead()
  [lead, ally, dead, dead]
}

///|
fn dst_wisp() -> @model.Move {
  mk_move(
    "おにび",
    "ほのお",
    @model.Status,
    0,
    status_effect=Some((@model.BurnKind, 100)),
  )
}

///|
fn dst_splash() -> @model.Move {
  mk_move("はねる", "ノーマル", @model.Status, 0)
}

///|
fn dst_mon(
  name : String,
  type1 : String,
  hp : Int,
  atk : Int,
  def_ : Int,
  spa : Int,
  spd : Int,
  spe : Int,
  mv : @model.Move,
  ability? : String = "",
) -> Combatant {
  let base = with_pool_hp(
    mk_combatant(mk_pokemon(name, type1, "", hp, atk, def_, spa, spd, spe), [mv]),
  )
  { ..base, ability }
}

///|
fn dst_field(
  my_lead : Combatant,
  opp_lead : Combatant,
) -> (Double, DoubleFieldHp) {
  let dead = dst_dead()
  let my = dst_pair(my_lead, dead)
  let opp = dst_pair(opp_lead, dead)
  scripted_turn_field(
    new_double_eval(),
    my,
    opp,
    [[0], [7], [7], [7]],
    [[0], [7], [7], [7]],
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
    [],
  )
}

///|
test "burn chips one sixteenth at the end of the turn" {
  let me = dst_mon("Me", "ノーマル", 200, 40, 80, 40, 80, 200, dst_wisp())
  let opp = dst_mon("Opp", "ノーマル", 160, 40, 80, 40, 80, 40, dst_splash())
  let (v, field) = dst_field(me, opp)
  assert_true(status_code_at(field, false, 0) == encode_status(@model.Burn))
  assert_true(field.opp_hp[0] == 160 - 160 / 16)
  assert_true(v > 0.0)
}

///|
test "poison chips one eighth and bad poison starts at one sixteenth" {
  let poison = mk_move(
    "どくどくのキバ",
    "どく",
    @model.Status,
    0,
    status_effect=Some((@model.PoisonKind, 100)),
  )
  let toxic = mk_move(
    "どくどく",
    "どく",
    @model.Status,
    0,
    status_effect=Some((@model.BadPoisonKind, 100)),
  )
  let me_p = dst_mon("Me", "ノーマル", 200, 40, 80, 40, 80, 200, poison)
  let me_t = dst_mon("Me", "ノーマル", 200, 40, 80, 40, 80, 200, toxic)
  let opp = dst_mon("Opp", "ノーマル", 160, 40, 80, 40, 80, 40, dst_splash())
  let (_, poisoned) = dst_field(me_p, opp)
  let (_, tox) = dst_field(me_t, opp)
  assert_true(poisoned.opp_hp[0] == 160 - 160 / 8)
  assert_true(status_code_at(poisoned, false, 0) == encode_status(@model.Poison))
  assert_true(tox.opp_hp[0] == 160 - 160 / 16)
  assert_true(status_code_at(tox, false, 0) == encode_status(@model.BadPoison(1)))
}

///|
test "sleep blocks the slower move and advances the counter" {
  let sleep = mk_move(
    "さいみんじゅつ",
    "エスパー",
    @model.Status,
    0,
    status_effect=Some((@model.SleepKind, 100)),
  )
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let me = dst_mon("Me", "ノーマル", 220, 40, 80, 40, 80, 200, sleep)
  let opp = dst_mon("Opp", "ノーマル", 180, 200, 80, 40, 80, 40, hit)
  let (_, field) = dst_field(me, opp)
  assert_true(field.my_hp[0] == 220)
  assert_true(status_code_at(field, false, 0) == encode_status(@model.Sleep(1)))
}

///|
test "full paralysis is between always acting and never acting" {
  let wave = mk_move(
    "でんじは",
    "でんき",
    @model.Status,
    0,
    status_effect=Some((@model.ParalyzeKind, 100)),
  )
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let me = dst_mon("Me", "ノーマル", 240, 40, 120, 40, 120, 200, wave)
  let slow = dst_mon("Opp", "ノーマル", 200, 180, 80, 40, 80, 30, hit)
  let quiet = dst_mon("Quiet", "ノーマル", 200, 180, 80, 40, 80, 30, dst_splash())
  let plain = dst_mon("Plain", "ノーマル", 240, 40, 120, 40, 120, 200, dst_splash())
  let (acted, _) = dst_field(plain, slow)
  let (skipped, _) = dst_field(plain, quiet)
  let (paralyzed, field) = dst_field(me, slow)
  assert_true(acted < paralyzed && paralyzed < skipped)
  assert_true(status_code_at(field, false, 0) == encode_status(@model.Paralyze))
  let actors : Array[DoubleActor] = []
  push_mover(
    actors, false, true, Some(@doubles.Use(0)), [slow, dst_dead(), dst_dead(), dst_dead()],
    [[0], [7], [7], [7]], field, [2, 3],
  )
  let halved = double_actor_speed_at(slow, 0) / 2
  assert_true(actors.length() == 1 && actors[0].speed == halved)
}

///|
test "burn halves a later physical hit" {
  crit_override(Some(false))
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let me = dst_mon("Me", "ノーマル", 300, 40, 100, 40, 100, 180, dst_wisp())
  let opp = dst_mon("Opp", "ノーマル", 220, 160, 80, 40, 80, 40, hit)
  let (_, field) = dst_field(me, opp)
  let burned = double_move_mean(opp, me, hit, atk_burn=true)
  let raw = double_move_mean(opp, me, hit, atk_burn=false)
  assert_true(burned == raw / 2 && burned > 0)
  assert_true(field.my_hp[0] == 300 - burned)
  assert_true(status_code_at(field, false, 0) == encode_status(@model.Burn))
  crit_override(None)
}

///|
test "type and ability immunities block status but not damage" {
  crit_override(Some(false))
  let wave = mk_move(
    "でんじは",
    "でんき",
    @model.Status,
    0,
    status_effect=Some((@model.ParalyzeKind, 100)),
  )
  let powder = mk_move(
    "ねむりごな",
    "くさ",
    @model.Status,
    0,
    status_effect=Some((@model.SleepKind, 100)),
  )
  let flame = mk_move(
    "かえんほうしゃ",
    "ほのお",
    @model.Special,
    40,
    status_effect=Some((@model.BurnKind, 100)),
  )
  let fire = dst_mon("Fire", "ほのお", 180, 40, 80, 40, 80, 40, dst_splash())
  let limber = dst_mon(
    "Limber", "ノーマル", 180, 40, 80, 40, 80, 40, dst_splash(), ability="じゅうなん",
  )
  let grass = dst_mon("Grass", "くさ", 180, 40, 80, 40, 80, 40, dst_splash())
  let dust = dst_mon(
    "Dust", "ノーマル", 200, 40, 80, 40, 80, 40, dst_splash(), ability="りんぷん",
  )
  let plain = dst_mon("Plain", "ノーマル", 200, 40, 80, 40, 80, 40, dst_splash())
  let me_w = dst_mon("Me", "ノーマル", 200, 40, 80, 40, 80, 160, dst_wisp())
  let me_e = dst_mon("Me", "ノーマル", 200, 40, 80, 40, 80, 160, wave)
  let me_p = dst_mon("Me", "ノーマル", 200, 40, 80, 40, 80, 160, powder)
  let me_f = dst_mon("Me", "ほのお", 200, 40, 80, 180, 80, 160, flame)
  let (_, fire_field) = dst_field(me_w, fire)
  let (_, limp_field) = dst_field(me_e, limber)
  let (_, grass_field) = dst_field(me_p, grass)
  let (_, dust_field) = dst_field(me_f, dust)
  let (_, open_field) = dst_field(me_f, plain)
  assert_true(status_code_at(fire_field, false, 0) == 0)
  assert_true(fire_field.opp_hp[0] == 180)
  assert_true(status_code_at(limp_field, false, 0) == 0)
  assert_true(status_code_at(grass_field, false, 0) == 0)
  let dmg = double_move_mean(me_f, dust, flame)
  assert_true(dmg > 0)
  assert_true(dust_field.opp_hp[0] == 200 - dmg)
  assert_true(status_code_at(dust_field, false, 0) == 0)
  assert_true(status_code_at(open_field, false, 0) == encode_status(@model.Burn))
  assert_true(open_field.opp_hp[0] == 200 - dmg - 200 / 16)
  crit_override(None)
}

///|
test "spread burn is rolled independently for each foe" {
  let flame = mk_move(
    "だいもんじ",
    "ほのお",
    @model.Special,
    40,
    status_effect=Some((@model.BurnKind, 100)),
  )
  let me = dst_mon("Me", "ほのお", 220, 40, 80, 160, 80, 150, flame)
  let left = dst_mon("Left", "ノーマル", 180, 40, 80, 40, 80, 40, dst_splash())
  let right = dst_mon("Right", "ほのお", 180, 40, 80, 40, 80, 30, dst_splash())
  let dead = dst_dead()
  let (_, field) = scripted_turn_field(
    new_double_eval(),
    dst_pair(me, dead),
    [left, right, dead, dead],
    [[5], [7], [7], [7]],
    [[7], [7], [7], [7]],
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    [],
  )
  assert_true(status_code_at(field, false, 0) == encode_status(@model.Burn))
  assert_true(status_code_at(field, false, 1) == 0)
  assert_true(field.opp_hp[0] < 180)
  assert_true(field.opp_hp[1] < 180 && field.opp_hp[1] > field.opp_hp[0])
}

///|
test "a partial secondary sits strictly between zero and certain" {
  let plain = mk_move("ひのこ", "ほのお", @model.Special, 40)
  let mid = mk_move(
    "ひのこ",
    "ほのお",
    @model.Special,
    40,
    status_effect=Some((@model.BurnKind, 30)),
  )
  let full = mk_move(
    "ひのこ",
    "ほのお",
    @model.Special,
    40,
    status_effect=Some((@model.BurnKind, 100)),
  )
  let opp = dst_mon("Opp", "ノーマル", 240, 40, 90, 40, 90, 20, dst_splash())
  let (v0, _) = dst_field(
    dst_mon("A", "ほのお", 200, 40, 80, 150, 80, 100, plain), opp,
  )
  let (v30, _) = dst_field(
    dst_mon("B", "ほのお", 200, 40, 80, 150, 80, 100, mid), opp,
  )
  let (v100, _) = dst_field(
    dst_mon("C", "ほのお", 200, 40, 80, 150, 80, 100, full), opp,
  )
  assert_true(v100 > v30 && v30 > v0)
}

///|
test "status moves are not pruned as dominated damage" {
  let weak = mk_move("なみのり", "みず", @model.Special, 40)
  let strong = mk_move("なみのり", "みず", @model.Special, 90)
  let wisp = dst_wisp()
  let ember = mk_move(
    "ひのこ",
    "ほのお",
    @model.Special,
    40,
    status_effect=Some((@model.BurnKind, 30)),
  )
  let blast = mk_move("ねっぷう", "ほのお", @model.Special, 95)
  let mon = mk_combatant(
    mk_pokemon("User", "みず", "", 180, 40, 80, 160, 80, 100),
    [weak, strong, wisp],
  )
  let foe = dst_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 40, dst_splash())
  let cache = new_double_eval()
  let kept = prune_slot_actions(
    cache,
    mon,
    [0, 0, 0],
    [@doubles.Use(0), @doubles.Use(1), @doubles.Use(2)],
    [foe],
    [foe],
    true,
  )
  assert_true(kept.length() == 2)
  let mut saw_strong = false
  let mut saw_wisp = false
  for action in kept {
    match action {
      @doubles.Use(1) => saw_strong = true
      @doubles.Use(2) => saw_wisp = true
      _ => ()
    }
  }
  assert_true(saw_strong && saw_wisp)
  let burner = mk_combatant(
    mk_pokemon("Burner", "ほのお", "", 180, 40, 80, 160, 80, 100),
    [ember, blast],
  )
  let both = prune_slot_actions(
    cache,
    burner,
    [0, 0],
    [@doubles.Use(0), @doubles.Use(1)],
    [foe],
    [foe],
    true,
  )
  assert_true(both.length() == 2)
}

///|
test "adding a dominated attack beside will o wisp does not change the value" {
  let weak = mk_move("なみのり", "みず", @model.Special, 20)
  let strong = mk_move("なみのり", "みず", @model.Special, 35)
  let wisp = dst_wisp()
  let body = mk_pokemon("Lead", "みず", "", 210, 40, 140, 80, 140, 160)
  let rich = mk_combatant(body, [weak, strong, wisp])
  let thin = mk_combatant(body, [strong, wisp])
  let only = mk_combatant(body, [strong])
  let ally = dst_mon("Ally", "ノーマル", 180, 40, 90, 40, 90, 20, dst_splash())
  let foe = dst_mon("Foe", "ノーマル", 260, 220, 90, 40, 90, 50, mk_move("たいあたり", "ノーマル", @model.Physical, 80))
  let dead = dst_dead()
  let opp = dst_pair(foe, dead)
  let opp_t = [[0], [7], [7], [7]]
  let cache = new_double_eval()
  let config = NashSolverConfig::default()
  let rich_v = double_dp_cell(
    cache, dst_pair(rich, ally), opp, [[0, 0, 0], [7], [7], [7]], opp_t, config, 2,
  )
  let thin_v = double_dp_cell(
    cache, dst_pair(thin, ally), opp, [[0, 0], [7], [7], [7]], opp_t, config, 2,
  )
  let only_v = double_dp_cell(
    cache, dst_pair(only, ally), opp, [[0], [7], [7], [7]], opp_t, config, 2,
  )
  assert_true(dst_gap(rich_v, thin_v) < 1.0e-9)
  assert_true(dst_gap(thin_v, only_v) > 1.0e-4)
}

///|
test "switching out resets the bad poison counter and ally switch does not" {
  let me = dst_mon("Me", "ノーマル", 180, 40, 80, 40, 80, 100, dst_splash())
  let left = dst_mon("Left", "ノーマル", 180, 40, 80, 40, 80, 40, dst_splash())
  let right = dst_mon("Right", "ノーマル", 180, 40, 80, 40, 80, 30, dst_splash())
  let dead = dst_dead()
  let (_, field) = scripted_turn_field(
    new_double_eval(),
    dst_pair(me, dead),
    [left, right, dead, dead],
    [[7], [7], [7], [7]],
    [[7], [7], [7], [7]],
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    [],
  )
  set_status(field, @doubles.FoeLeft, @model.BadPoison(4))
  let swapped = copy_field(field)
  assert_true(swap_allies(swapped, @doubles.FoeLeft))
  assert_true(status_code_at(swapped, false, 0) == encode_status(@model.BadPoison(4)))
  set_slot_squad(field, 2, 2)
  assert_true(status_code_at(field, false, 0) == encode_status(@model.BadPoison(0)))
}

///|
test "depth 2 burn matches an epsilon zero rollout" {
  let plain = dd_surf(15, 100)
  let burning = mk_move(
    "なみのり",
    "みず",
    @model.Special,
    15,
    status_effect=Some((@model.BurnKind, 100)),
  )
  fn pack(mv : @model.Move) -> Array[Combatant] {
    let l = dt_mon("L", "みず", 240, 70, 100, 170, 100, 160, mv)
    let r = dt_mon("R", "みず", 230, 70, 100, 155, 100, 150, mv)
    [l, r, dt_status("Pad", 20, 240), dt_status("Pad2", 18, 240)]
  }
  let (opp, opp_t) = dd_status_side(40)
  let my_t = [[5], [5], [7], [7]]
  let config = NashSolverConfig::default()
  let burned = double_dp_cell(
    new_double_eval(), pack(burning), opp, my_t, opp_t, config, 2,
  )
  let quiet = double_dp_cell(
    new_double_eval(), pack(plain), opp, my_t, opp_t, config, 2,
  )
  let rolled = double_joint_rollout_value(
    new_double_eval(),
    pack(burning),
    opp,
    my_t,
    opp_t,
    config,
    seeded_rng(11UL),
    8,
    2,
    0.0,
  )
  assert_true(burned > quiet)
  assert_true(dst_gap(burned, rolled) < 1.0e-9)
}

///|
test "rollout draws the singles paralysis and freeze rates" {
  let rng = seeded_rng(20261130UL)
  let mut skips = 0
  let mut thaws = 0
  for i in 0..<800 {
    let _ = i
    let para = sample_status_attempt(rng, @model.Paralyze, false)
    if !para.acts {
      skips = skips + 1
    }
    let ice = sample_status_attempt(rng, @model.Freeze(2), false)
    if ice.acts {
      thaws = thaws + 1
    }
  }
  let skip_rate = skips.to_double() / 800.0
  let thaw_rate = thaws.to_double() / 800.0
  assert_true(skip_rate > 0.08 && skip_rate < 0.18)
  assert_true(thaw_rate > 0.18 && thaw_rate < 0.33)
  let asleep = sample_status_attempt(rng, @model.Sleep(2), false)
  let mut sleep_advanced = false
  if !asleep.acts {
    match asleep.post_status {
      @model.Sleep(1) => sleep_advanced = true
      _ => ()
    }
  }
  assert_true(sleep_advanced)
  let thawed = sample_status_attempt(rng, @model.Freeze(2), true)
  assert_true(thawed.acts)
  match thawed.post_status {
    @model.None => assert_true(true)
    _ => assert_true(false)
  }
}
