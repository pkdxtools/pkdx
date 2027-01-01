///|
/// ダブルの設置。先発には掛からない。交代したスロットだけ。

///|
fn dh_move(name : String, power : Int, accuracy : Int) -> @model.Move {
  let cat = if power <= 0 { @model.Status } else { @model.Physical }
  mk_move(name, "ノーマル", cat, power, accuracy=accuracy)
}

///|
fn dh_mon(
  name : String,
  type1 : String,
  hp : Int,
  spe : Int,
  mv : @model.Move,
  ability? : String = "",
  item? : String = "",
) -> Combatant {
  { ..de_mon(name, type1, hp, 100, 100, 80, 100, spe, mv, ability=ability), item }
}

///|
fn dh_actor(is_me : Bool, squad : Int) -> DoubleActor {
  {
    is_me,
    squad,
    slot: if is_me { @doubles.MyLeft } else { @doubles.FoeLeft },
    move_idx: 0,
    target_code: 11,
    chosen: None,
    priority: 0,
    speed: 1,
    pivot_squad: -1,
  }
}

///|
fn dh_four(
  a : Combatant,
  b : Combatant,
  c : Combatant,
  d : Combatant,
) -> Array[Combatant] {
  [a, b, c, d]
}

///|
test "hazard setters stack on the foe side and ignore protect and follow me" {
  let rocks = dh_move("ステルスロック", 0, 101)
  let spikes = dh_move("まきびし", 0, 101)
  let protect = mk_move("まもる", "ノーマル", @model.Status, 0, priority=4)
  let follow = mk_move("このゆびとまれ", "ノーマル", @model.Status, 0, priority=2)
  let setter = dh_mon("Set", "ノーマル", 200, 50, rocks)
  let mate = dh_mon("Mate", "ノーマル", 200, 40, spikes)
  let wall = dh_mon("Wall", "ノーマル", 200, 10, protect)
  let caller = dh_mon("Call", "ノーマル", 200, 10, follow)
  let my = dh_four(setter, mate, dg_dead(), dg_dead())
  let opp = dh_four(wall, caller, dg_dead(), dg_dead())
  let (_, field) = scripted_turn_field(
    new_double_eval(),
    my,
    opp,
    [[11], [11], [7], [7]],
    [[7], [7], [7], [7]],
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    [],
  )
  @debug.assert_eq(hazard_at(field, false, HAZARD_STEALTH), 1)
  @debug.assert_eq(hazard_at(field, false, HAZARD_SPIKES), 1)
  @debug.assert_eq(hazard_at(field, true, HAZARD_STEALTH), 0)
  @debug.assert_eq(field.my_hp[0], 200)
  @debug.assert_eq(field.opp_hp[0], 200)
  @debug.assert_eq(field.opp_hp[1], 200)
  let state = fresh_field(my, opp)
  let actor = dh_actor(true, 0)
  for i in 0..<4 {
    let _ = i
    commit_hazard_setter(state, actor, spikes, my, opp)
  }
  @debug.assert_eq(hazard_at(state, false, HAZARD_SPIKES), 3)
}

///|
test "a missed hazard setter and magic bounce do not layer the foe side" {
  let rocks = dh_move("ステルスロック", 0, 0)
  let sure = dh_move("ステルスロック", 0, 101)
  let splash = dh_move("はねる", 0, 101)
  let misser = dh_mon("Miss", "ノーマル", 200, 80, rocks)
  let plain = dh_mon("Plain", "ノーマル", 200, 20, splash)
  let mirror = dh_mon("Mirror", "ノーマル", 200, 20, splash, ability="マジックミラー")
  let both = dh_mon("Both", "ノーマル", 200, 80, sure, ability="マジックミラー")
  let mold = dh_mon("Mold", "ノーマル", 200, 80, sure, ability="かたやぶり")
  let my = dh_four(misser, dg_dead(), dg_dead(), dg_dead())
  let opp = dh_four(plain, dg_dead(), dg_dead(), dg_dead())
  let (_, missed) = scripted_turn_field(
    new_double_eval(),
    my,
    opp,
    [[11], [7], [7], [7]],
    [[7], [7], [7], [7]],
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
    [],
  )
  assert_true(!any_double_hazard(missed))
  let bouncer = dh_four(mirror, plain, dg_dead(), dg_dead())
  let setter = dh_four(
    dh_mon("Set", "ノーマル", 200, 80, sure),
    dg_dead(),
    dg_dead(),
    dg_dead(),
  )
  let (_, bounced) = scripted_turn_field(
    new_double_eval(),
    setter,
    bouncer,
    [[11], [7], [7], [7]],
    [[7], [7], [7], [7]],
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
    [],
  )
  @debug.assert_eq(hazard_at(bounced, true, HAZARD_STEALTH), 1)
  @debug.assert_eq(hazard_at(bounced, false, HAZARD_STEALTH), 0)
  let (_, failed) = scripted_turn_field(
    new_double_eval(),
    dh_four(both, dg_dead(), dg_dead(), dg_dead()),
    bouncer,
    [[11], [7], [7], [7]],
    [[7], [7], [7], [7]],
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
    [],
  )
  assert_true(!any_double_hazard(failed))
  let (_, broken) = scripted_turn_field(
    new_double_eval(),
    dh_four(mold, dg_dead(), dg_dead(), dg_dead()),
    bouncer,
    [[11], [7], [7], [7]],
    [[7], [7], [7], [7]],
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
    [],
  )
  @debug.assert_eq(hazard_at(broken, false, HAZARD_STEALTH), 1)
  @debug.assert_eq(hazard_at(broken, true, HAZARD_STEALTH), 0)
}

///|
test "both switched slots take rocks before intimidate, leads do not" {
  let splash = dh_move("はねる", 0, 101)
  let lead = dh_mon("Lead", "ほのお", 200, 30, splash)
  let bench_l = dh_mon("BenchL", "ほのお", 200, 80, splash, ability="いかく")
  let bench_r = dh_mon("BenchR", "ノーマル", 200, 40, splash, ability="いかく")
  let glass = dh_mon("Glass", "ノーマル", 1, 90, splash, ability="いかく")
  let foe = dh_mon("Foe", "ノーマル", 200, 20, splash)
  let my = dh_four(foe, foe, dg_dead(), dg_dead())
  let targets = [[7], [7], [7], [7]]
  let quiet = fresh_field(my, dh_four(lead, lead, bench_l, bench_r))
  add_hazard_layer(quiet, false, HAZARD_STEALTH)
  apply_pending_entry_hazards(quiet, my, dh_four(lead, lead, bench_l, bench_r))
  @debug.assert_eq(quiet.opp_hp[0], 200)
  @debug.assert_eq(quiet.opp_hp[1], 200)
  let ko_opp = dh_four(lead, lead, glass, glass)
  let ko_state = fresh_field(my, ko_opp)
  add_hazard_layer(ko_state, false, HAZARD_STEALTH)
  let (_, ko_field) = resolve_opening_turn(
    new_double_eval(),
    ko_state,
    my,
    ko_opp,
    targets,
    targets,
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.BenchTo(0)),
    Some(@doubles.BenchTo(1)),
  )
  @debug.assert_eq(ko_field.opp_hp[2], 0)
  @debug.assert_eq(ko_field.opp_hp[3], 0)
  @debug.assert_eq(field_rank(ko_field, 0, 0), 0)
  let opp = dh_four(lead, lead, bench_l, bench_r)
  let state = fresh_field(my, opp)
  add_hazard_layer(state, false, HAZARD_STEALTH)
  let (_, field) = resolve_opening_turn(
    new_double_eval(),
    state,
    my,
    opp,
    targets,
    targets,
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.BenchTo(0)),
    Some(@doubles.BenchTo(1)),
  )
  @debug.assert_eq(field.opp_hp[2], 150)
  @debug.assert_eq(field.opp_hp[3], 175)
  @debug.assert_eq(field_rank(field, 0, 0), -2)
  let clean_state = fresh_field(my, opp)
  let (_, clean) = resolve_opening_turn(
    new_double_eval(),
    clean_state,
    my,
    opp,
    targets,
    targets,
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.BenchTo(0)),
    Some(@doubles.BenchTo(1)),
  )
  @debug.assert_eq(clean.opp_hp[2], 200)
  @debug.assert_eq(field_rank(clean, 0, 0), -2)
}

///|
test "toxic spikes are absorbed by the faster poison type before the ally" {
  let splash = dh_move("はねる", 0, 101)
  let fast = dh_mon("Fast", "どく", 180, 120, splash)
  let slow = dh_mon("Slow", "ノーマル", 180, 20, splash)
  let my = dh_four(fast, slow, dg_dead(), dg_dead())
  let opp = dh_four(dh_mon("Foe", "ノーマル", 180, 10, splash), dg_dead(), dg_dead(), dg_dead())
  let state = fresh_field(my, opp)
  add_hazard_layer(state, true, HAZARD_TOXIC)
  add_hazard_layer(state, true, HAZARD_TOXIC)
  mark_hazard_entry(state, 0)
  mark_hazard_entry(state, 1)
  apply_pending_entry_hazards(state, my, opp)
  @debug.assert_eq(hazard_at(state, true, HAZARD_TOXIC), 0)
  assert_true(status_at(state, @doubles.MyLeft) is @model.StatusCondition::None)
  assert_true(status_at(state, @doubles.MyRight) is @model.StatusCondition::None)
  let webbed = fresh_field(my, opp)
  add_hazard_layer(webbed, true, HAZARD_WEB)
  add_hazard_layer(webbed, true, HAZARD_SPIKES)
  mark_hazard_entry(webbed, 1)
  apply_pending_entry_hazards(webbed, my, opp)
  @debug.assert_eq(field_rank(webbed, 1, 4), -1)
  @debug.assert_eq(webbed.my_hp[1], 180 - spikes_damage(180, 1))
  let flying = dh_mon("Fly", "ひこう", 180, 20, splash, item="くろいてっきゅう")
  let balloon = dh_mon("Ball", "ノーマル", 180, 20, splash, item="ふうせん")
  let ward = dh_mon("Ward", "ノーマル", 180, 20, splash, ability="マジックガード")
  let grounded = fresh_field(
    dh_four(flying, balloon, dg_dead(), dg_dead()),
    opp,
  )
  add_hazard_layer(grounded, true, HAZARD_SPIKES)
  add_hazard_layer(grounded, true, HAZARD_WEB)
  mark_hazard_entry(grounded, 0)
  mark_hazard_entry(grounded, 1)
  apply_pending_entry_hazards(
    grounded,
    dh_four(flying, balloon, dg_dead(), dg_dead()),
    opp,
  )
  @debug.assert_eq(grounded.my_hp[0], 180 - spikes_damage(180, 1))
  @debug.assert_eq(field_rank(grounded, 0, 4), -1)
  @debug.assert_eq(grounded.my_hp[1], 180)
  @debug.assert_eq(field_rank(grounded, 1, 4), 0)
  let shielded = fresh_field(dh_four(ward, dg_dead(), dg_dead(), dg_dead()), opp)
  add_hazard_layer(shielded, true, HAZARD_STEALTH)
  add_hazard_layer(shielded, true, HAZARD_WEB)
  add_hazard_layer(shielded, true, HAZARD_TOXIC)
  mark_hazard_entry(shielded, 0)
  apply_pending_entry_hazards(
    shielded,
    dh_four(ward, dg_dead(), dg_dead(), dg_dead()),
    opp,
  )
  @debug.assert_eq(shielded.my_hp[0], 180)
  @debug.assert_eq(field_rank(shielded, 0, 4), -1)
  assert_true(status_at(shielded, @doubles.MyLeft) is @model.Poison)
}

///|
test "follow me then stone axe sets rocks only when the redirected hit lands" {
  crit_override(Some(false))
  let axe = mk_move("がんせきアックス", "いわ", @model.Physical, 65, accuracy=101)
  let miss = mk_move("がんせきアックス", "いわ", @model.Physical, 65, accuracy=0)
  let edge = mk_move("ひけん・ちえなみ", "あく", @model.Physical, 65, accuracy=101)
  let follow = mk_move("このゆびとまれ", "ノーマル", @model.Status, 0, priority=2)
  let splash = dh_move("はねる", 0, 101)
  let frail = dh_mon("Frail", "ノーマル", 220, 10, splash)
  let caller = dh_mon("Call", "ノーマル", 220, 20, follow)
  let user = dh_mon("User", "ノーマル", 200, 40, axe)
  let sheer = dh_mon("Sheer", "ノーマル", 200, 40, axe, ability="ちからずく")
  let my = dh_four(frail, caller, dg_dead(), dg_dead())
  let opp = dh_four(user, dg_dead(), dg_dead(), dg_dead())
  let (_, field) = scripted_turn_field(
    new_double_eval(),
    my,
    opp,
    [[7], [7], [7], [7]],
    [[0], [7], [7], [7]],
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    None,
    [],
  )
  let dmg = double_move_mean(user, caller, axe)
  assert_true(dmg > 0)
  @debug.assert_eq(field.my_hp[0], 220)
  @debug.assert_eq(field.my_hp[1], 220 - dmg)
  @debug.assert_eq(hazard_at(field, true, HAZARD_STEALTH), 1)
  let (_, missed) = scripted_turn_field(
    new_double_eval(),
    my,
    dh_four(dh_mon("Miss", "ノーマル", 200, 40, miss), dg_dead(), dg_dead(), dg_dead()),
    [[7], [7], [7], [7]],
    [[0], [7], [7], [7]],
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    None,
    [],
  )
  @debug.assert_eq(missed.my_hp[1], 220)
  @debug.assert_eq(hazard_at(missed, true, HAZARD_STEALTH), 0)
  let (_, forced) = scripted_turn_field(
    new_double_eval(),
    my,
    dh_four(sheer, dg_dead(), dg_dead(), dg_dead()),
    [[7], [7], [7], [7]],
    [[0], [7], [7], [7]],
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    None,
    [],
  )
  assert_true(forced.my_hp[1] < 220)
  @debug.assert_eq(hazard_at(forced, true, HAZARD_STEALTH), 0)
  let edger = dh_mon("Edge", "ノーマル", 200, 40, edge)
  let (_, layered) = scripted_turn_field(
    new_double_eval(),
    my,
    dh_four(edger, dg_dead(), dg_dead(), dg_dead()),
    [[7], [7], [7], [7]],
    [[0], [7], [7], [7]],
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.UseOn(0, @doubles.MyRight)),
    None,
    [],
  )
  @debug.assert_eq(hazard_at(layered, true, HAZARD_SPIKES), 1)
  @debug.assert_eq(layered.my_hp[0], 220)
  crit_override(None)
}

///|
test "rapid spin, killer spin, defog, tidy up and court change edit layers" {
  let spin = mk_move("こうそくスピン", "ノーマル", @model.Physical, 50, accuracy=101)
  let killer = mk_move("キラースピン", "どく", @model.Physical, 30, accuracy=101)
  let defog = dh_move("きりばらい", 0, 101)
  let tidy = dh_move("おかたづけ", 0, 101)
  let court = dh_move("コートチェンジ", 0, 101)
  let protect = mk_move("まもる", "ノーマル", @model.Status, 0, priority=4)
  let splash = dh_move("はねる", 0, 101)
  let spinner = dh_mon("Spin", "ノーマル", 220, 80, spin)
  let foe = dh_mon("Foe", "ノーマル", 220, 20, splash)
  let my = dh_four(spinner, dg_dead(), dg_dead(), dg_dead())
  let opp = dh_four(foe, foe, dg_dead(), dg_dead())
  let state = fresh_field(my, opp)
  add_hazard_layer(state, true, HAZARD_STEALTH)
  add_hazard_layer(state, true, HAZARD_SPIKES)
  add_hazard_layer(state, false, HAZARD_WEB)
  let (_, spun) = resolve_opening_turn(
    new_double_eval(),
    state,
    my,
    opp,
    [[0], [7], [7], [7]],
    [[7], [7], [7], [7]],
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(hazard_at(spun, true, HAZARD_STEALTH), 0)
  @debug.assert_eq(hazard_at(spun, true, HAZARD_SPIKES), 0)
  @debug.assert_eq(hazard_at(spun, false, HAZARD_WEB), 1)
  @debug.assert_eq(field_rank(spun, 0, 4), 1)
  let poisoner = dh_mon("Kill", "ノーマル", 220, 80, killer)
  let poisoned_my = dh_four(poisoner, dg_dead(), dg_dead(), dg_dead())
  let poisoned_state = fresh_field(poisoned_my, opp)
  add_hazard_layer(poisoned_state, true, HAZARD_STEALTH)
  let (_, killed) = resolve_opening_turn(
    new_double_eval(),
    poisoned_state,
    poisoned_my,
    opp,
    [[5], [7], [7], [7]],
    [[7], [7], [7], [7]],
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(hazard_at(killed, true, HAZARD_STEALTH), 0)
  assert_true(status_at(killed, @doubles.FoeLeft) is @model.Poison)
  assert_true(status_at(killed, @doubles.FoeRight) is @model.Poison)
  @debug.assert_eq(field_rank(killed, 0, 4), 0)
  let fogger = dh_mon("Fog", "ノーマル", 200, 30, defog)
  let wall = dh_mon("Wall", "ノーマル", 200, 90, protect)
  let fog_my = dh_four(fogger, dg_dead(), dg_dead(), dg_dead())
  let fog_opp = dh_four(wall, foe, dg_dead(), dg_dead())
  let fog_state = fresh_field(fog_my, fog_opp)
  add_hazard_layer(fog_state, false, HAZARD_STEALTH)
  add_hazard_layer(fog_state, true, HAZARD_SPIKES)
  let (_, blocked) = resolve_opening_turn(
    new_double_eval(),
    fog_state,
    fog_my,
    fog_opp,
    [[0], [7], [7], [7]],
    [[7], [7], [7], [7]],
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(hazard_at(blocked, false, HAZARD_STEALTH), 1)
  @debug.assert_eq(hazard_at(blocked, true, HAZARD_SPIKES), 1)
  let open = fresh_field(fog_my, opp)
  add_hazard_layer(open, false, HAZARD_STEALTH)
  add_hazard_layer(open, true, HAZARD_SPIKES)
  let (_, fogged) = resolve_opening_turn(
    new_double_eval(),
    open,
    fog_my,
    opp,
    [[0], [7], [7], [7]],
    [[7], [7], [7], [7]],
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(hazard_at(fogged, false, HAZARD_STEALTH), 0)
  @debug.assert_eq(hazard_at(fogged, true, HAZARD_SPIKES), 1)
  let tidier = dh_mon("Tidy", "ノーマル", 200, 40, tidy)
  let tidy_my = dh_four(tidier, dg_dead(), dg_dead(), dg_dead())
  let tidy_state = fresh_field(tidy_my, opp)
  add_hazard_layer(tidy_state, true, HAZARD_WEB)
  add_hazard_layer(tidy_state, false, HAZARD_SPIKES)
  let (_, tidied) = resolve_opening_turn(
    new_double_eval(),
    tidy_state,
    tidy_my,
    opp,
    [[7], [7], [7], [7]],
    [[7], [7], [7], [7]],
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  assert_true(!any_double_hazard(tidied))
  @debug.assert_eq(field_rank(tidied, 0, 0), 1)
  @debug.assert_eq(field_rank(tidied, 0, 4), 1)
  let changer = dh_mon("Court", "ノーマル", 200, 40, court)
  let court_my = dh_four(changer, dg_dead(), dg_dead(), dg_dead())
  let court_state = fresh_field(court_my, opp)
  add_hazard_layer(court_state, true, HAZARD_STEALTH)
  add_hazard_layer(court_state, false, HAZARD_SPIKES)
  add_hazard_layer(court_state, false, HAZARD_SPIKES)
  let (_, swapped) = resolve_opening_turn(
    new_double_eval(),
    court_state,
    court_my,
    opp,
    [[10], [7], [7], [7]],
    [[7], [7], [7], [7]],
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(hazard_at(swapped, true, HAZARD_SPIKES), 2)
  @debug.assert_eq(hazard_at(swapped, true, HAZARD_STEALTH), 0)
  @debug.assert_eq(hazard_at(swapped, false, HAZARD_STEALTH), 1)
  @debug.assert_eq(hazard_at(swapped, false, HAZARD_SPIKES), 0)
}

///|
test "rapid spin and killer spin clear the user's bind" {
  let spin = mk_move("こうそくスピン", "ノーマル", @model.Physical, 50, accuracy=101)
  let miss = mk_move("こうそくスピン", "ノーマル", @model.Physical, 50, accuracy=0)
  let killer = mk_move("キラースピン", "どく", @model.Physical, 30, accuracy=101)
  let wrap = mk_move("まきつく", "ノーマル", @model.Physical, 15, accuracy=90)
  let splash = dh_move("はねる", 0, 101)
  let bench = dh_mon("Wrap", "ノーマル", 200, 10, wrap)
  let foe = dh_mon("Foe", "ノーマル", 220, 20, splash)
  let opp = dh_four(foe, foe, dg_dead(), dg_dead())
  let spinner = dh_mon("Spin", "ノーマル", 220, 80, spin)
  let my = dh_four(spinner, bench, dg_dead(), dg_dead())
  let state = fresh_field(my, opp)
  @debug.assert_eq(state.bind_live, 1)
  add_hazard_layer(state, true, HAZARD_STEALTH)
  put_double_bind(state, @doubles.MyLeft, dh_actor(false, 0), 4)
  let (_, spun) = resolve_opening_turn(
    new_double_eval(),
    state,
    my,
    opp,
    [[0], [7], [7], [7]],
    [[7], [7], [7], [7]],
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(nibble_at(spun.bind, 0), 0)
  @debug.assert_eq(hazard_at(spun, true, HAZARD_STEALTH), 0)
  @debug.assert_eq(field_rank(spun, 0, 4), 1)
  let misser = dh_mon("Miss", "ノーマル", 220, 80, miss)
  let miss_my = dh_four(misser, bench, dg_dead(), dg_dead())
  let missed_state = fresh_field(miss_my, opp)
  add_hazard_layer(missed_state, true, HAZARD_STEALTH)
  put_double_bind(missed_state, @doubles.MyLeft, dh_actor(false, 0), 4)
  let (_, after_miss) = resolve_opening_turn(
    new_double_eval(),
    missed_state,
    miss_my,
    opp,
    [[0], [7], [7], [7]],
    [[7], [7], [7], [7]],
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  assert_true(nibble_at(after_miss.bind, 0) != 0)
  @debug.assert_eq(hazard_at(after_miss, true, HAZARD_STEALTH), 1)
  let poisoner = dh_mon("Kill", "ノーマル", 220, 80, killer)
  let kill_my = dh_four(poisoner, bench, dg_dead(), dg_dead())
  let killed_state = fresh_field(kill_my, opp)
  add_hazard_layer(killed_state, true, HAZARD_STEALTH)
  put_double_bind(killed_state, @doubles.MyLeft, dh_actor(false, 0), 4)
  let (_, killed) = resolve_opening_turn(
    new_double_eval(),
    killed_state,
    kill_my,
    opp,
    [[5], [7], [7], [7]],
    [[7], [7], [7], [7]],
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(nibble_at(killed.bind, 0), 0)
  @debug.assert_eq(hazard_at(killed, true, HAZARD_STEALTH), 0)
}

///|
test "leaf pruning keeps hazard setters" {
  let rocks = dh_move("ステルスロック", 0, 101)
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 40)
  let mon = dh_mon("Set", "ノーマル", 200, 80, rocks)
  let foe = dh_mon("Foe", "ノーマル", 200, 40, hit)
  let kept = prune_slot_actions(
    new_double_eval(),
    mon,
    [11],
    [@doubles.Use(0)],
    [foe],
    [],
    true,
  )
  @debug.assert_eq(kept.length(), 1)
}
