///|
fn dpr_mon(
  name : String,
  type1 : String,
  hp : Int,
  atk : Int,
  spe : Int,
  moves : Array[@model.Move],
  ability? : String = "",
  item? : String = "",
) -> Combatant {
  {
    ..mk_combatant(
      mk_pokemon(name, type1, "", hp, atk, 80, atk, 80, spe),
      moves,
    ),
    ability,
    item,
  }
}

///|
fn dpr_dead() -> Combatant {
  dt_status("Dead", 1, 0)
}

///|
fn dpr_side(left : Combatant, right : Combatant) -> Array[Combatant] {
  [left, right, dpr_dead(), dpr_dead()]
}

///|
fn dpr_splash() -> @model.Move {
  mk_move("はねる", "ノーマル", @model.Status, 0)
}

///|
fn dpr_taunt() -> @model.Move {
  mk_move("ちょうはつ", "あく", @model.Status, 0)
}

///|
fn dpr_rain() -> @model.Move {
  mk_move(
    "あまごい",
    "みず",
    @model.Status,
    0,
    weather_set=Some(@model.Weather::Rain),
  )
}

///|
fn dpr_boom(power : Int) -> @model.Move {
  mk_move(
    "だいばくはつ",
    "ノーマル",
    @model.Physical,
    power,
    self_ko=true,
  )
}

///|
fn dpr_uses(n : Int) -> Array[@doubles.DoubleAction] {
  let out : Array[@doubles.DoubleAction] = []
  for i in 0..<n {
    out.push(@doubles.Use(i))
  }
  out
}

///|
fn dpr_kept(
  actions : Array[@doubles.DoubleAction],
  want : @doubles.DoubleAction,
) -> Bool {
  for a in actions {
    if a == want {
      return true
    }
  }
  false
}

///|
fn dpr_values(
  my : Array[Combatant],
  opp : Array[Combatant],
  my_t : Array[Array[Int]],
  opp_t : Array[Array[Int]],
  turns : Int,
) -> (Double, Double) {
  let config = NashSolverConfig::default()
  let cut = double_dp_value(
    new_dp_search(),
    new_double_eval(),
    fresh_field(my, opp),
    turns,
    my,
    opp,
    my_t,
    opp_t,
    config,
  )
  let full = double_dp_value(
    new_dp_search(prune=false),
    new_double_eval(),
    fresh_field(my, opp),
    turns,
    my,
    opp,
    my_t,
    opp_t,
    config,
  )
  (cut, full)
}

///|
fn dpr_same(pair : (Double, Double)) -> Bool {
  let (cut, full) = pair
  (cut - full).abs() < 1.0e-9
}

///|
test "prune keeps status moves with a modeled effect and collapses inert ones" {
  let texture = mk_move("テクスチャー", "ノーマル", @model.Status, 0)
  let mon = dpr_mon("Set", "ノーマル", 200, 100, 80, [
    dpr_rain(),
    texture,
    dpr_splash(),
  ])
  let foe = dpr_mon("Foe", "ノーマル", 200, 100, 40, [dpr_splash()])
  let targets = [10, 7, 7]
  for leaf in [false, true] {
    let kept = prune_slot_actions(
      new_double_eval(),
      mon,
      targets,
      dpr_uses(3),
      [foe],
      [mon],
      leaf,
    )
    @debug.assert_eq(kept.length(), 3)
  }
  let focus = mk_move("きあいだめ", "ノーマル", @model.Status, 0)
  let cheer = mk_move("ドラゴンエール", "ドラゴン", @model.Status, 0)
  let terrain = mk_move(
    "エレキフィールド",
    "でんき",
    @model.Status,
    0,
    field_set=Some(@model.Field::Electric),
  )
  let crit_mon = dpr_mon("Crit", "ノーマル", 200, 100, 80, [
    dpr_splash(),
    focus,
    cheer,
    terrain,
  ])
  let crit_kept = prune_slot_actions(
    new_double_eval(),
    crit_mon,
    [7, 7, 14, 10],
    dpr_uses(4),
    [foe],
    [crit_mon],
    false,
  )
  @debug.assert_eq(crit_kept.length(), 4)
  let inert = dpr_mon("Inert", "ノーマル", 200, 100, 80, [
    dpr_splash(),
    dpr_taunt(),
  ])
  let one = prune_slot_actions(
    new_double_eval(),
    inert,
    [7, 0],
    dpr_uses(2),
    [foe],
    [inert],
    false,
  )
  @debug.assert_eq(one, [@doubles.Use(0)])
}

///|
test "prune keeps inert moves with a different priority apart" {
  let quick = mk_move("ちょうはつ", "あく", @model.Status, 0, priority=1)
  let mon = dpr_mon("Inert", "ノーマル", 200, 100, 80, [dpr_splash(), quick])
  let foe = dpr_mon("Foe", "ノーマル", 200, 100, 40, [dpr_splash()])
  let kept = prune_slot_actions(
    new_double_eval(),
    mon,
    [7, 0],
    dpr_uses(2),
    [foe],
    [mon],
    false,
  )
  @debug.assert_eq(kept.length(), 2)
}

///|
test "a zero-damage self-ko move does not stand in for a harmless pass" {
  let mon = dpr_mon("Boom", "ノーマル", 200, 150, 80, [
    dpr_boom(250),
    dpr_splash(),
  ])
  let ghost = dpr_mon("Ghost", "ゴースト", 200, 100, 40, [dpr_splash()])
  for leaf in [false, true] {
    let kept = prune_slot_actions(
      new_double_eval(),
      mon,
      [0, 7],
      dpr_uses(2),
      [ghost],
      [mon],
      leaf,
    )
    assert_true(dpr_kept(kept, @doubles.Use(1)))
    assert_true(dpr_kept(kept, @doubles.Use(0)))
  }
}

///|
test "leaf prune keeps a pass when the only hit costs the user hp" {
  let foe = dpr_mon("Foe", "ノーマル", 300, 100, 40, [dpr_splash()])
  let head = mk_move(
    "もろはのずつき",
    "いわ",
    @model.Physical,
    150,
    recoil_num=1,
    recoil_den=2,
  )
  let reckless = dpr_mon("Reck", "いわ", 120, 150, 80, [head, dpr_splash()])
  let kept = prune_slot_actions(
    new_double_eval(),
    reckless,
    [0, 7],
    dpr_uses(2),
    [foe],
    [reckless],
    true,
  )
  assert_true(dpr_kept(kept, @doubles.Use(1)))
  let bomber = dpr_mon("Bomb", "ノーマル", 120, 150, 80, [
    dpr_boom(250),
    dpr_splash(),
  ])
  let boom = prune_slot_actions(
    new_double_eval(),
    bomber,
    [0, 7],
    dpr_uses(2),
    [foe],
    [bomber],
    true,
  )
  assert_true(dpr_kept(boom, @doubles.Use(1)))
  let tackle = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let plain = dpr_mon("Plain", "ノーマル", 120, 150, 80, [
    tackle,
    dpr_splash(),
  ])
  let clean = prune_slot_actions(
    new_double_eval(),
    plain,
    [0, 7],
    dpr_uses(2),
    [foe],
    [plain],
    true,
  )
  @debug.assert_eq(clean, [@doubles.Use(0)])
  let quick = mk_move(
    "でんこうせっか",
    "ノーマル",
    @model.Physical,
    80,
    priority=1,
  )
  let fast = dpr_mon("Fast", "ノーマル", 120, 150, 80, [quick, dpr_splash()])
  let apart = prune_slot_actions(
    new_double_eval(),
    fast,
    [0, 7],
    dpr_uses(2),
    [foe],
    [fast],
    true,
  )
  assert_true(dpr_kept(apart, @doubles.Use(1)))
}

///|
test "equal damage keeps a move whose flinch or stat drop the other lacks" {
  let chop = mk_move("じごくづき", "あく", @model.Physical, 80)
  let flinch = {
    ..mk_move("かみつく", "あく", @model.Physical, 80),
    flinch_chance: 30,
  }
  let drop = mk_move("かみくだく", "あく", @model.Physical, 80, stat_effects=[
    { stat: 1, delta: -1, target: 1, },
  ])
  let named = mk_move("かみくだく", "あく", @model.Physical, 80)
  let foe = dpr_mon("Foe", "ノーマル", 300, 100, 40, [dpr_splash()])
  for extra in [flinch, drop, named] {
    let mon = dpr_mon("Bite", "あく", 200, 150, 80, [chop, extra])
    for leaf in [false, true] {
      let kept = prune_slot_actions(
        new_double_eval(),
        mon,
        [0, 0],
        dpr_uses(2),
        [foe],
        [mon],
        leaf,
      )
      assert_true(dpr_kept(kept, @doubles.Use(1)))
    }
  }
}

///|
test "pruned doubles value matches the unpruned value on a weather board" {
  let surf = mk_move("なみのり", "みず", @model.Special, 60)
  let fire = mk_move("かえんほうしゃ", "ほのお", @model.Special, 90)
  let setter = dpr_mon("Setter", "ノーマル", 160, 60, 120, [
    dpr_splash(),
    dpr_rain(),
  ])
  let surfer = dpr_mon("Surfer", "みず", 160, 140, 100, [surf])
  let f1 = dpr_mon("F1", "ノーマル", 300, 140, 40, [fire])
  let f2 = dpr_mon("F2", "ノーマル", 300, 140, 30, [fire])
  let my = dpr_side(setter, surfer)
  let opp = dpr_side(f1, f2)
  let my_t = [[7, 10], [5], [7], [7]]
  let opp_t = [[0], [0], [7], [7]]
  for turns in [1, 2] {
    let (cut, full) = dpr_values(my, opp, my_t, opp_t, turns)
    assert_true(dpr_same((cut, full)))
  }
}

///|
test "pruned doubles value matches the unpruned value with a ghost-immune explosion" {
  let bite = mk_move("かみつく", "あく", @model.Physical, 60)
  let bomber = dpr_mon("Bomb", "ノーマル", 160, 150, 120, [
    dpr_boom(250),
    dpr_splash(),
  ])
  let biter = dpr_mon("Biter", "あく", 160, 120, 100, [bite])
  let g1 = dpr_mon("G1", "ゴースト", 170, 110, 40, [bite])
  let g2 = dpr_mon("G2", "ゴースト", 170, 110, 30, [bite])
  let my = dpr_side(bomber, biter)
  let opp = dpr_side(g1, g2)
  let my_t = [[0, 7], [0], [7], [7]]
  let opp_t = [[0], [0], [7], [7]]
  for turns in [1, 2] {
    assert_true(dpr_same(dpr_values(my, opp, my_t, opp_t, turns)))
  }
}

///|
test "pruned doubles value matches the unpruned value when the only hit has a self cost" {
  let head = mk_move(
    "もろはのずつき",
    "いわ",
    @model.Physical,
    150,
    recoil_num=1,
    recoil_den=2,
  )
  let tackle = mk_move("たいあたり", "ノーマル", @model.Physical, 40)
  let wall1 = dpr_mon("W1", "ノーマル", 400, 60, 40, [tackle])
  let wall2 = dpr_mon("W2", "ノーマル", 400, 60, 30, [tackle])
  let opp = dpr_side(wall1, wall2)
  let opp_t = [[0], [0], [7], [7]]
  let helper = dpr_mon("Help", "ノーマル", 200, 60, 20, [dpr_splash()])
  let reckless = dpr_mon("Reck", "いわ", 90, 150, 100, [head, dpr_splash()])
  assert_true(
    dpr_same(
      dpr_values(
        dpr_side(reckless, helper),
        opp,
        [[0, 7], [7], [7], [7]],
        opp_t,
        1,
      ),
    ),
  )
  let bomber = dpr_mon("Bomb", "ノーマル", 90, 120, 100, [
    dpr_boom(250),
    dpr_splash(),
  ])
  assert_true(
    dpr_same(
      dpr_values(
        dpr_side(bomber, helper),
        opp,
        [[0, 7], [7], [7], [7]],
        opp_t,
        1,
      ),
    ),
  )
}

///|
test "pruned doubles value matches the unpruned value with flinch and stat drops" {
  let chop = mk_move("じごくづき", "あく", @model.Physical, 80)
  let flinch = {
    ..mk_move("かみつく", "あく", @model.Physical, 80),
    flinch_chance: 100,
  }
  let drop = mk_move("かみくだく", "あく", @model.Physical, 80, stat_effects=[
    { stat: 1, delta: -1, target: 1, },
  ])
  let smash = mk_move("たいあたり", "ノーマル", @model.Physical, 120)
  let foe = dpr_mon("Foe", "ノーマル", 260, 150, 40, [smash])
  let opp = dpr_side(foe, dpr_dead())
  let opp_t = [[0], [7], [7], [7]]
  let partner = dpr_mon("Partner", "ノーマル", 200, 120, 60, [smash])
  for extra in [flinch, drop] {
    let biter = dpr_mon("Bite", "あく", 200, 150, 120, [chop, extra])
    let my = dpr_side(biter, partner)
    let my_t = [[0, 0], [0], [7], [7]]
    for turns in [1, 2] {
      assert_true(dpr_same(dpr_values(my, opp, my_t, opp_t, turns)))
    }
  }
}

///|
test "pruned doubles value matches the unpruned value on mixed boards" {
  let tackle = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let head = mk_move(
    "もろはのずつき",
    "いわ",
    @model.Physical,
    120,
    recoil_num=1,
    recoil_den=3,
  )
  let surf = mk_move("なみのり", "みず", @model.Special, 60)
  let bite = {
    ..mk_move("かみつく", "あく", @model.Physical, 60),
    flinch_chance: 30,
  }
  let flame = mk_move(
    "かえんほうしゃ",
    "ほのお",
    @model.Special,
    90,
    status_effect=Some((@model.BurnKind, 10)),
  )
  let wisp = mk_move(
    "おにび",
    "ほのお",
    @model.Status,
    0,
    status_effect=Some((@model.BurnKind, 100)),
  )
  let wave = mk_move("ねっぷう", "ほのお", @model.Special, 70)
  let my = dpr_side(
    dpr_mon("L", "ノーマル", 170, 130, 90, [tackle, head, dpr_splash()]),
    dpr_mon("R", "みず", 160, 110, 70, [surf, bite, dpr_rain()]),
  )
  let opp = dpr_side(
    dpr_mon("FL", "ほのお", 180, 120, 80, [flame, wisp]),
    dpr_mon("FR", "ノーマル", 190, 110, 60, [wave, dpr_taunt()]),
  )
  let my_t = [[0, 0, 7], [5, 0, 10], [7], [7]]
  let opp_t = [[0, 0], [5, 0], [7], [7]]
  for turns in [1, 2] {
    assert_true(dpr_same(dpr_values(my, opp, my_t, opp_t, turns)))
  }
  let giga = mk_move(
    "ギガドレイン",
    "くさ",
    @model.Special,
    75,
    healing=Some(@model.Drain(1, 2)),
  )
  let volt = mk_move(
    "10まんボルト",
    "でんき",
    @model.Special,
    90,
    status_effect=Some((@model.ParalyzeKind, 10)),
  )
  let fake = {
    ..mk_move(
      "ねこだまし",
      "ノーマル",
      @model.Physical,
      40,
      priority=3,
    ),
    flinch_chance: 100,
  }
  let drop = mk_move("かみくだく", "あく", @model.Physical, 80, stat_effects=[
    { stat: 1, delta: -1, target: 1, },
  ])
  let chop = mk_move("じごくづき", "あく", @model.Physical, 80)
  let mine = dpr_side(
    dpr_mon("Drain", "くさ", 160, 120, 90, [giga, volt, dpr_taunt()]),
    dpr_mon("Fake", "あく", 170, 130, 100, [fake, chop, drop]),
  )
  let theirs = dpr_side(
    dpr_mon(
      "Rod",
      "みず",
      200,
      110,
      70,
      [tackle, dpr_splash()],
      ability="ひらいしん",
    ),
    dpr_mon(
      "Ooze",
      "どく",
      190,
      120,
      60,
      [flame, wisp],
      ability="ヘドロえき",
    ),
  )
  let mine_t = [[0, 0, 0], [0, 0, 0], [7], [7]]
  let theirs_t = [[0, 7], [0, 0], [7], [7]]
  for turns in [1, 2] {
    assert_true(dpr_same(dpr_values(mine, theirs, mine_t, theirs_t, turns)))
  }
}

///|
test "leaf prune keeps a weaker hit when the stronger one lowers the user's defenses" {
  let close = mk_move(
    "インファイト",
    "かくとう",
    @model.Physical,
    120,
    stat_effects=[
      { stat: 1, delta: -1, target: 0, },
      { stat: 3, delta: -1, target: 0, },
    ],
  )
  let brick = mk_move("かわらわり", "かくとう", @model.Physical, 75)
  let smash = mk_move("たいあたり", "ノーマル", @model.Physical, 100)
  let fighter = dpr_mon("Fight", "かくとう", 150, 120, 120, [close, brick])
  let foe = dpr_mon("Foe", "ノーマル", 400, 160, 40, [smash])
  let kept = prune_slot_actions(
    new_double_eval(),
    fighter,
    [0, 0],
    dpr_uses(2),
    [foe],
    [fighter],
    true,
  )
  assert_true(dpr_kept(kept, @doubles.Use(1)))
  let helper = dpr_mon("Help", "ノーマル", 200, 60, 20, [dpr_splash()])
  assert_true(
    dpr_same(
      dpr_values(
        dpr_side(fighter, helper),
        dpr_side(foe, dpr_dead()),
        [[0, 0], [7], [7], [7]],
        [[0], [7], [7], [7]],
        1,
      ),
    ),
  )
}
