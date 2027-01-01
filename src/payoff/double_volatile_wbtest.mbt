///|
fn dv_gap(a : Double, b : Double) -> Double {
  (a - b).abs()
}

///|
fn dv_confuse() -> @model.Move {
  let base = mk_move("あやしいひかり", "ゴースト", @model.Status, 0)
  { ..base, confusion_chance: 100 }
}

///|
fn dv_yawn() -> @model.Move {
  mk_move(
    "あくび", "ノーマル", @model.Status, 0,
    status_effect=Some((@model.DrowsyKind, 100)),
  )
}

///|
fn dv_attract() -> @model.Move {
  mk_move("メロメロ", "ノーマル", @model.Status, 0)
}

///|
fn dv_hp_value(
  field : DoubleFieldHp,
  my_hp : Int,
  opp_hp : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Double {
  let s = copy_field(field)
  s.my_hp[0] = my_hp
  s.opp_hp[0] = opp_hp
  double_terminal(s, my, opp)
}

///|
fn dv_actor(is_me : Bool, squad : Int, slot : @doubles.DoubleSlot) -> DoubleActor {
  {
    is_me,
    squad,
    slot,
    move_idx: 0,
    target_code: 0,
    chosen: None,
    priority: 0,
    speed: 1,
    pivot_squad: -1,
  }
}

///|
test "double volatile flag is off unless confusion, attract, yawn, or cute charm is on the roster" {
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 40)
  let me = de_mon("Me", "ノーマル", 200, 100, 80, 40, 80, 100, hit)
  let foe = de_mon("Foe", "ノーマル", 200, 100, 80, 40, 80, 50, hit)
  let quiet = fresh_field(de_pair(me, dst_dead()), de_pair(foe, dst_dead()))
  @debug.assert_eq(quiet.vol_live, 0)
  @debug.assert_eq(quiet.confusion, 0)
  @debug.assert_eq(quiet.attract, 0)
  let bench = de_mon("Bench", "ノーマル", 180, 40, 80, 40, 80, 10, dv_yawn())
  let yawn_team = [me, dst_dead(), bench, dst_dead()]
  @debug.assert_eq(fresh_field(yawn_team, de_pair(foe, dst_dead())).vol_live, 1)
  let charm = de_mon(
    "Charm", "ノーマル", 180, 40, 80, 40, 80, 10, hit, ability="メロメロボディ",
  )
  @debug.assert_eq(
    fresh_field(de_pair(me, dst_dead()), de_pair(charm, dst_dead())).vol_live,
    1,
  )
  @debug.assert_eq(
    fresh_field(de_pair(de_mon("C", "ノーマル", 180, 40, 80, 40, 80, 10, dv_confuse()), dst_dead()), de_pair(foe, dst_dead())).vol_live,
    1,
  )
  @debug.assert_eq(
    fresh_field(de_pair(de_mon("A", "ノーマル", 180, 40, 80, 40, 80, 10, dv_attract()), dst_dead()), de_pair(foe, dst_dead())).vol_live,
    1,
  )
}

///|
test "double confusion status move sticks at 4 when the target already moved" {
  let me = de_mon("Me", "ノーマル", 220, 80, 90, 40, 90, 40, dv_confuse())
  let foe = de_mon("Foe", "ノーマル", 240, 100, 80, 40, 80, 180, dst_splash())
  let my = de_pair(me, dst_dead())
  let opp = de_pair(foe, dst_dead())
  let (_, field) = de_open(
    my, opp, de_codes(0, 7), de_codes(0, 7), Some(@doubles.Use(0)), None,
    Some(@doubles.Use(0)), None,
  )
  @debug.assert_eq(nibble_at(field.confusion, 2), 4)
  @debug.assert_eq(field.my_hp[0], 220)
  @debug.assert_eq(field.opp_hp[0], 240)
}

///|
test "double confusion self-hit is one third and the counter ticks on the act path" {
  let tack = mk_move("たいあたり", "ノーマル", @model.Physical, 40)
  let me = de_mon("Me", "ノーマル", 260, 40, 120, 40, 90, 30, dst_splash())
  let foe = {
    ..de_mon("Foe", "ノーマル", 300, 90, 80, 40, 80, 160, tack),
    moves: [tack, dv_confuse()],
  }
  let my = de_pair(me, dst_dead())
  let opp = de_pair(foe, dst_dead())
  let state = fresh_field(my, opp)
  state.confusion = with_nibble(0, 2, 4)
  let (v, field) = de_cont(
    state, my, opp, de_codes(0, 7), de_codes(0, 7), Some(@doubles.Use(0)), None,
    Some(@doubles.Use(0)), None, branch=false,
  )
  let dmg = double_move_mean(foe, me, foe.moves[0])
  let self_dmg = confusion_self_damage(
    foe, [0, 0, 0, 0, 0], @model.None, @model.Weather::None, @model.Field::None,
  )
  assert_true(dmg > 0 && self_dmg > 0 && dmg < 260 && self_dmg < 300)
  let act = dv_hp_value(state, 260 - dmg, 300, my, opp)
  let hurt = dv_hp_value(state, 260, 300 - self_dmg, my, opp)
  let expect = (1.0 - CONFUSION_SELF_HIT_RATE) * act + CONFUSION_SELF_HIT_RATE * hurt
  assert_true(dv_gap(v, expect) < 1.0e-9)
  @debug.assert_eq(nibble_at(field.confusion, 2), 3)
  @debug.assert_eq(field.my_hp[0], 260 - dmg)
  @debug.assert_eq(field.opp_hp[0], 300)
}

///|
test "double confusion is blocked by own tempo, shield dust, and sheer force" {
  let pulse = {
    ..mk_move("みずのはどう", "みず", @model.Special, 40),
    confusion_chance: 100,
  }
  let me = de_mon("Me", "みず", 220, 40, 80, 110, 80, 40, dv_confuse())
  let tempo = de_mon(
    "Tempo", "ノーマル", 240, 40, 80, 40, 80, 180, dst_splash(), ability="マイペース",
  )
  let my = de_pair(me, dst_dead())
  let (_, own) = de_open(
    my, de_pair(tempo, dst_dead()), de_codes(0, 7), de_codes(0, 7),
    Some(@doubles.Use(0)), None, Some(@doubles.Use(0)), None,
  )
  @debug.assert_eq(nibble_at(own.confusion, 2), 0)
  let breaker = de_mon(
    "Break", "ノーマル", 220, 40, 80, 40, 80, 40, dv_confuse(), ability="かたやぶり",
  )
  let (_, opened) = de_open(
    de_pair(breaker, dst_dead()),
    de_pair(tempo, dst_dead()),
    de_codes(0, 7),
    de_codes(0, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(nibble_at(opened.confusion, 2), 4)
  let dust = de_mon(
    "Dust", "みず", 240, 40, 90, 40, 90, 30, dst_splash(), ability="りんぷん",
  )
  let attacker = de_mon("Pulse", "みず", 220, 40, 80, 130, 80, 200, pulse)
  let (_, dusted) = de_open(
    de_pair(attacker, dst_dead()),
    de_pair(dust, dst_dead()),
    de_codes(0, 7),
    de_codes(0, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(nibble_at(dusted.confusion, 2), 0)
  assert_true(dusted.opp_hp[0] < 240)
  let force = de_mon(
    "Force", "みず", 220, 40, 80, 130, 80, 200, pulse, ability="ちからずく",
  )
  let plain = de_mon("Plain", "みず", 240, 40, 90, 40, 90, 30, dst_splash())
  let (_, stripped) = de_open(
    de_pair(force, dst_dead()),
    de_pair(plain, dst_dead()),
    de_codes(0, 7),
    de_codes(0, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(nibble_at(stripped.confusion, 2), 0)
  assert_true(stripped.opp_hp[0] < 240)
}

///|
test "double confusion spread is independent per target" {
  let me = de_mon("Me", "ノーマル", 220, 40, 80, 40, 80, 20, dv_confuse())
  let tempo = de_mon(
    "Tempo", "ノーマル", 200, 40, 80, 40, 80, 150, dst_splash(), ability="マイペース",
  )
  let plain = de_mon("Plain", "ノーマル", 200, 40, 80, 40, 80, 140, dst_splash())
  let (_, field) = de_open(
    de_pair(me, dst_dead()),
    de_pair(tempo, plain),
    de_codes(5, 7),
    de_codes(0, 0),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
  )
  @debug.assert_eq(nibble_at(field.confusion, 2), 0)
  @debug.assert_eq(nibble_at(field.confusion, 3), 4)
}

///|
test "double damaging confusion below 1 is skipped off the final turn" {
  let pulsed = {
    ..mk_move("みずのはどう", "みず", @model.Special, 40),
    confusion_chance: 50,
  }
  let plain = mk_move("みずのはどう", "みず", @model.Special, 40)
  let foe_mv = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let me = de_mon("Me", "みず", 240, 40, 100, 120, 90, 200, pulsed)
  let quiet = de_mon("Me", "みず", 240, 40, 100, 120, 90, 200, plain)
  let foe = de_mon("Foe", "みず", 260, 140, 80, 40, 80, 40, foe_mv)
  let opp = de_pair(foe, dst_dead())
  let (off, off_field) = de_open(
    de_pair(me, dst_dead()),
    opp,
    de_codes(0, 7),
    de_codes(0, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
    branch=false,
  )
  let (base, _) = de_open(
    de_pair(quiet, dst_dead()),
    opp,
    de_codes(0, 7),
    de_codes(0, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
    branch=false,
  )
  assert_true(dv_gap(off, base) < 1.0e-9)
  @debug.assert_eq(nibble_at(off_field.confusion, 2), 0)
  let (on, _) = de_open(
    de_pair(me, dst_dead()),
    opp,
    de_codes(0, 7),
    de_codes(0, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
    branch=true,
  )
  assert_true(dv_gap(on, base) > 1.0e-6)
}

///|
test "double attract immobilizes half the time and fails on gender, oblivious, and mental herb" {
  crit_override(Some(false))
  let me = {
    ..de_mon("Me", "ノーマル", 280, 40, 100, 40, 90, 180, dv_attract()),
    gender: Gender::Male,
  }
  let foe = {
    ..de_mon("Foe", "ノーマル", 240, 130, 80, 40, 80, 40, mk_move("たいあたり", "ノーマル", @model.Physical, 60)),
    gender: Gender::Female,
  }
  let my = de_pair(me, dst_dead())
  let opp = de_pair(foe, dst_dead())
  let (v, field) = de_open(
    my, opp, de_codes(0, 7), de_codes(0, 7), Some(@doubles.Use(0)), None,
    Some(@doubles.Use(0)), None,
  )
  let dmg = double_move_mean(foe, me, foe.moves[0])
  assert_true(dmg > 0 && dmg < 280)
  let state = fresh_field(my, opp)
  let stopped = dv_hp_value(state, 280, 240, my, opp)
  let acted = dv_hp_value(state, 280 - dmg, 240, my, opp)
  let expect = ATTRACT_IMMOBILIZE_RATE * stopped + (1.0 - ATTRACT_IMMOBILIZE_RATE) * acted
  assert_true(dv_gap(v, expect) < 1.0e-9)
  @debug.assert_eq(nibble_at(field.attract, 2), 1)
  @debug.assert_eq(field.my_hp[0], 280 - dmg)
  let same = { ..foe, gender: Gender::Male }
  let (_, miss) = de_open(
    my, de_pair(same, dst_dead()), de_codes(0, 7), de_codes(0, 7),
    Some(@doubles.Use(0)), None, Some(@doubles.Use(0)), None,
  )
  @debug.assert_eq(nibble_at(miss.attract, 2), 0)
  @debug.assert_eq(miss.my_hp[0], 280 - double_move_mean(same, me, same.moves[0]))
  let dull = { ..foe, ability: "どんかん" }
  let (_, blocked) = de_open(
    my, de_pair(dull, dst_dead()), de_codes(0, 7), de_codes(0, 7),
    Some(@doubles.Use(0)), None, Some(@doubles.Use(0)), None,
  )
  @debug.assert_eq(nibble_at(blocked.attract, 2), 0)
  let herb = { ..foe, item: "メンタルハーブ" }
  let herb_opp = de_pair(herb, dst_dead())
  let (_, first) = de_open(
    my, herb_opp, de_codes(0, 7), de_codes(0, 7), Some(@doubles.Use(0)), None,
    Some(@doubles.Use(0)), None,
  )
  @debug.assert_eq(nibble_at(first.attract, 2), 0)
  @debug.assert_eq(item_used(first, false, 0), true)
  let (_, second) = de_cont(
    first, my, herb_opp, de_codes(0, 7), de_codes(0, 7), Some(@doubles.Use(0)),
    None, Some(@doubles.Use(0)), None,
  )
  @debug.assert_eq(nibble_at(second.attract, 2), 1)
  crit_override(None)
}

///|
test "double cute charm needs opposite genders, contact, and no mold breaker or oblivious" {
  let hit = mk_move("でんこうせっか", "ノーマル", @model.Physical, 40)
  let far = mk_move("なみのり", "みず", @model.Special, 40)
  let me = {
    ..de_mon("Me", "ノーマル", 200, 120, 80, 40, 80, 150, hit),
    gender: Gender::Male,
  }
  let foe = {
    ..de_mon("Foe", "ノーマル", 200, 100, 80, 40, 80, 40, hit, ability="メロメロボディ"),
    gender: Gender::Female,
  }
  let s = fresh_field(de_pair(me, dst_dead()), de_pair(foe, dst_dead()))
  let actor = dv_actor(true, 0, @doubles.MyLeft)
  let p = cute_charm_p(s, actor, @doubles.FoeLeft, hit, me, foe, 10)
  assert_true(dv_gap(p, 0.3) < 1.0e-12)
  let same = { ..me, gender: Gender::Female }
  @debug.assert_eq(cute_charm_p(s, actor, @doubles.FoeLeft, hit, same, foe, 10), 0.0)
  @debug.assert_eq(cute_charm_p(s, actor, @doubles.FoeLeft, far, me, foe, 10), 0.0)
  let mold = { ..me, ability: "かたやぶり" }
  @debug.assert_eq(cute_charm_p(s, actor, @doubles.FoeLeft, hit, mold, foe, 10), 0.0)
  let dull = { ..me, ability: "どんかん" }
  @debug.assert_eq(cute_charm_p(s, actor, @doubles.FoeLeft, hit, dull, foe, 10), 0.0)
  @debug.assert_eq(cute_charm_p(s, actor, @doubles.FoeLeft, hit, me, foe, 0), 0.0)
}

///|
test "double switch clears confusion and attract sourced from the leaver" {
  let me = de_mon("Me", "ノーマル", 200, 80, 80, 40, 80, 100, dv_confuse())
  let ally = de_mon("Ally", "ノーマル", 180, 40, 80, 40, 80, 90, dst_splash())
  let foe = de_mon("Foe", "ノーマル", 200, 80, 80, 40, 80, 50, dst_splash())
  let s = fresh_field(de_pair(me, ally), de_pair(foe, dst_dead()))
  s.confusion = with_nibble(0, 0, 4)
  s.attract = with_nibble(0, 2, 1)
  set_slot_squad(s, 0, 2)
  @debug.assert_eq(nibble_at(s.confusion, 0), 0)
  @debug.assert_eq(nibble_at(s.attract, 2), 0)
  let swapped = fresh_field(de_pair(me, ally), de_pair(foe, dst_dead()))
  swapped.confusion = with_nibble(with_nibble(0, 0, 4), 1, 2)
  assert_true(swap_allies(swapped, @doubles.MyLeft))
  @debug.assert_eq(nibble_at(swapped.confusion, 0), 2)
  @debug.assert_eq(nibble_at(swapped.confusion, 1), 4)
}

///|
test "double yawn sleeps at the end of the next turn and fails into status or insomnia" {
  let me = de_mon("Me", "ノーマル", 220, 40, 80, 40, 80, 180, dv_yawn())
  let foe = de_mon("Foe", "ノーマル", 240, 40, 80, 40, 80, 40, dst_splash())
  let my = de_pair(me, dst_dead())
  let opp = de_pair(foe, dst_dead())
  let (_, t1) = de_open(
    my, opp, de_codes(0, 7), de_codes(0, 7), Some(@doubles.Use(0)), None,
    Some(@doubles.Use(0)), None,
  )
  @debug.assert_eq(t1.opp_status[0], 500)
  @debug.assert_eq(t1.my_hp[0], 220)
  let (_, t2) = de_cont(
    t1, my, opp, de_codes(0, 7), de_codes(0, 7), Some(@doubles.Use(0)), None,
    Some(@doubles.Use(0)), None,
  )
  @debug.assert_eq(t2.opp_status[0], 202)
  let tack = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let hitter = de_mon("Foe", "ノーマル", 240, 160, 80, 40, 80, 200, tack)
  let slow = de_mon("Me", "ノーマル", 220, 40, 80, 40, 80, 30, dst_splash())
  let sleep_my = de_pair(slow, dst_dead())
  let sleep_opp = de_pair(hitter, dst_dead())
  let preset = fresh_field(sleep_my, sleep_opp)
  preset.opp_status[0] = 202
  let (_, t3) = de_cont(
    preset, sleep_my, sleep_opp, de_codes(0, 7), de_codes(0, 7),
    Some(@doubles.Use(0)), None, Some(@doubles.Use(0)), None,
  )
  @debug.assert_eq(t3.my_hp[0], 220)
  @debug.assert_eq(t3.opp_status[0], 201)
  let immune = de_mon(
    "Immune", "ノーマル", 240, 40, 80, 40, 80, 40, dst_splash(), ability="ふみん",
  )
  let (_, blocked) = de_open(
    my, de_pair(immune, dst_dead()), de_codes(0, 7), de_codes(0, 7),
    Some(@doubles.Use(0)), None, Some(@doubles.Use(0)), None,
  )
  @debug.assert_eq(blocked.opp_status[0], 0)
  let burned = fresh_field(my, opp)
  set_status(burned, @doubles.FoeLeft, @model.Burn)
  let (_, still) = de_cont(
    burned, my, opp, de_codes(0, 7), de_codes(0, 7), Some(@doubles.Use(0)), None,
    Some(@doubles.Use(0)), None,
  )
  @debug.assert_eq(still.opp_status[0], 2)
  let veil = de_mon(
    "Veil", "フェアリー", 180, 40, 80, 40, 80, 100, dst_splash(), ability="スイートベール",
  )
  let other = de_mon("Other", "ノーマル", 200, 40, 80, 40, 80, 90, dst_splash())
  let (_, veiled) = de_open(
    my,
    de_pair(veil, other),
    de_codes(0, 7),
    de_codes(0, 0),
    Some(@doubles.UseOn(0, @doubles.FoeRight)),
    None,
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
  )
  @debug.assert_eq(veiled.opp_status[1], 0)
  let slip = fresh_field(my, opp)
  set_status(slip, @doubles.FoeLeft, @model.Drowsy(0))
  apply_double_eot(slip, my, opp)
  @debug.assert_eq(slip.opp_status[0], 202)
  let warded = fresh_field(my, de_pair(immune, dst_dead()))
  set_status(warded, @doubles.FoeLeft, @model.Drowsy(0))
  apply_double_eot(warded, my, de_pair(immune, dst_dead()))
  @debug.assert_eq(warded.opp_status[0], 0)
}

///|
test "double flinch does not tick confusion and a lum berry cures only confusion" {
  let bite = {
    ..mk_move("かみつく", "あく", @model.Physical, 40),
    flinch_chance: 100,
  }
  let tack = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let me = de_mon("Me", "あく", 220, 130, 80, 40, 80, 200, bite)
  let foe = {
    ..de_mon("Foe", "ノーマル", 240, 150, 80, 40, 80, 40, tack),
    moves: [tack, dv_confuse()],
  }
  let my = de_pair(me, dst_dead())
  let opp = de_pair(foe, dst_dead())
  let state = fresh_field(my, opp)
  state.confusion = with_nibble(0, 2, 4)
  let (_, field) = de_cont(
    state, my, opp, de_codes(0, 7), de_codes(0, 7), Some(@doubles.Use(0)), None,
    Some(@doubles.Use(0)), None,
  )
  @debug.assert_eq(nibble_at(field.confusion, 2), 4)
  @debug.assert_eq(field.my_hp[0], 220)
  let lum = { ..me, item: "ラムのみ", moves: [dv_confuse()] }
  let berry = fresh_field(de_pair(lum, dst_dead()), opp)
  berry.confusion = with_nibble(0, 0, 4)
  apply_double_eot(berry, de_pair(lum, dst_dead()), opp)
  @debug.assert_eq(nibble_at(berry.confusion, 0), 0)
  @debug.assert_eq(item_used(berry, true, 0), true)
  let calm = fresh_field(de_pair(lum, dst_dead()), opp)
  apply_double_eot(calm, de_pair(lum, dst_dead()), opp)
  @debug.assert_eq(item_used(calm, true, 0), false)
}

///|
test "double prune keeps pure confusion and attract beside a damaging move" {
  let cache = new_double_eval()
  let tack = mk_move("たいあたり", "ノーマル", @model.Physical, 40)
  let mon = {
    ..de_mon("Me", "ノーマル", 200, 120, 80, 40, 80, 100, tack),
    moves: [tack, dv_confuse()],
  }
  let foe = de_mon("Foe", "ノーマル", 200, 80, 80, 40, 80, 40, tack)
  let kept = prune_slot_actions(
    cache, mon, [0, 0], [@doubles.Use(0), @doubles.Use(1)], [foe], [], true,
  )
  @debug.assert_eq(kept.length(), 2)
  let lover = { ..mon, moves: [tack, dv_attract()] }
  let kept_at = prune_slot_actions(
    cache, lover, [0, 0], [@doubles.Use(0), @doubles.Use(1)], [foe], [], true,
  )
  @debug.assert_eq(kept_at.length(), 2)
}

///|
test "double rollout confusion duration is drawn from 2 to 5" {
  let me = de_mon("Me", "ノーマル", 200, 80, 80, 40, 80, 100, dv_confuse())
  let foe = de_mon("Foe", "ノーマル", 200, 80, 80, 40, 80, 40, dst_splash())
  let my = de_pair(me, dst_dead())
  let opp = de_pair(foe, dst_dead())
  let state = fresh_field(my, opp)
  let actor = dv_actor(true, 0, @doubles.MyLeft)
  let mut saw_other = false
  for seed in [1UL, 2UL, 3UL, 4UL, 5UL, 6UL, 7UL, 8UL] {
    let branch = copy_field(state)
    sample_double_volatiles(
      branch, actor, @doubles.FoeLeft, dv_confuse(), me, foe, 0, seeded_rng(seed),
      my, opp, new_double_eval(),
    )
    let n = nibble_at(branch.confusion, 2)
    assert_true(n >= 2 && n <= 5)
    if n != 4 {
      saw_other = true
    }
  }
  assert_true(saw_other)
}
