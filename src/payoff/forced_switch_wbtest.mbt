///|
/// シングルの強制交代。ドラゴンテール / ともえなげ / ふきとばし / ほえる。

///|
fn fs_mon(
  name : String,
  type1 : String,
  hp : Int,
  atk : Int,
  def_ : Int,
  spe : Int,
  mv : @model.Move,
) -> Combatant {
  mk_combatant(
    mk_pokemon(name, type1, "", hp, atk, def_, 40, 40, spe),
    [mv],
  )
}

///|
fn fs_state(n : Int, hp : Int) -> SwitchingGameState {
  let hps : Array[Int] = []
  for _i in 0..<n {
    hps.push(hp)
  }
  im_state(my_hps=hps, opp_hps=hps.copy())
}

///|
test "強制交代: ドラゴンテールは命中して生き残った相手を控えへ出す" {
  let roar = mk_move("ドラゴンテール", "ドラゴン", @model.Physical, 60, priority=-6, accuracy=101)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let me = fs_mon("自分", "ドラゴン", 200, 80, 80, 20, roar)
  let foe = fs_mon("相手", "ノーマル", 200, 40, 80, 200, splash)
  let bench = fs_mon("控え", "ノーマル", 200, 40, 80, 20, splash)
  let outs = transition_with_cache(
    fs_state(2, 200),
    UseMove(0),
    UseMove(0),
    [me, me],
    [foe, bench],
    new_damage_cache(),
  )
  let mut mass = 0.0
  for item in outs {
    let (p, s) = item
    mass = mass + p
    if p > 0.0 {
      @debug.assert_eq(s.opp_active, 1)
      assert_true(s.opp_hps[0] < 200)
      @debug.assert_eq(s.opp_hps[1], 200)
    }
  }
  assert_true(mass > 0.99 && mass < 1.01)
}

///|
test "強制交代: 控えが2体なら等確率で分かれる" {
  let whirl = mk_move("ふきとばし", "ノーマル", @model.Status, 0, priority=-6, accuracy=101)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let me = fs_mon("自分", "ノーマル", 200, 40, 80, 20, whirl)
  let foe = fs_mon("相手", "ノーマル", 200, 40, 80, 200, splash)
  let outs = transition_with_cache(
    fs_state(3, 200),
    UseMove(0),
    UseMove(0),
    [me, me, me],
    [foe, foe, foe],
    new_damage_cache(),
  )
  let mut p1 = 0.0
  let mut p2 = 0.0
  for item in outs {
    let (p, s) = item
    if s.opp_active == 1 {
      p1 = p1 + p
    } else if s.opp_active == 2 {
      p2 = p2 + p
    } else {
      assert_true(p == 0.0 || s.opp_active == 1 || s.opp_active == 2)
    }
  }
  assert_true(p1 > 0.49 && p1 < 0.51)
  assert_true(p2 > 0.49 && p2 < 0.51)
}

///|
test "強制交代: 控えがいなければドラゴンテールはダメージだけ" {
  let roar = mk_move("ドラゴンテール", "ドラゴン", @model.Physical, 60, priority=-6, accuracy=101)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let me = fs_mon("自分", "ドラゴン", 200, 80, 80, 20, roar)
  let foe = fs_mon("相手", "ノーマル", 200, 40, 80, 200, splash)
  let outs = transition_with_cache(
    im_state(my_hps=[200, 0], opp_hps=[200, 0]),
    UseMove(0),
    UseMove(0),
    [me, me],
    [foe, foe],
    new_damage_cache(),
  )
  @debug.assert_eq(outs.length(), 1)
  let s = outs[0].1
  @debug.assert_eq(s.opp_active, 0)
  assert_true(s.opp_hps[0] < 200)
}

///|
test "強制交代: タイプ無効では交代しない" {
  let roar = mk_move("ドラゴンテール", "ドラゴン", @model.Physical, 60, priority=-6, accuracy=101)
  let circle = mk_move("ともえなげ", "かくとう", @model.Physical, 60, priority=-6, accuracy=101)
  let whirl = mk_move("ほえる", "ノーマル", @model.Status, 0, priority=-6, accuracy=101)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let fairy = fs_mon("フェアリー", "フェアリー", 200, 40, 80, 200, splash)
  let ghost = fs_mon("ゴースト", "ゴースト", 200, 40, 80, 200, splash)
  let bench = fs_mon("控え", "ノーマル", 200, 40, 80, 20, splash)
  let dragon = fs_mon("自分", "ドラゴン", 200, 80, 80, 20, roar)
  let fighter = fs_mon("自分", "かくとう", 200, 80, 80, 20, circle)
  let shouter = fs_mon("自分", "ノーマル", 200, 40, 80, 20, whirl)
  let fairy_outs = transition_with_cache(
    fs_state(2, 200), UseMove(0), UseMove(0), [dragon, dragon], [fairy, bench],
    new_damage_cache(),
  )
  for item in fairy_outs {
    let (p, s) = item
    if p > 0.0 {
      @debug.assert_eq(s.opp_active, 0)
      @debug.assert_eq(s.opp_hps[0], 200)
    }
  }
  let ghost_outs = transition_with_cache(
    fs_state(2, 200), UseMove(0), UseMove(0), [fighter, fighter], [ghost, bench],
    new_damage_cache(),
  )
  for item in ghost_outs {
    let (p, s) = item
    if p > 0.0 {
      @debug.assert_eq(s.opp_active, 0)
      @debug.assert_eq(s.opp_hps[0], 200)
    }
  }
  let roar_outs = transition_with_cache(
    fs_state(2, 200), UseMove(0), UseMove(0), [shouter, shouter], [ghost, bench],
    new_damage_cache(),
  )
  for item in roar_outs {
    let (p, s) = item
    if p > 0.0 {
      @debug.assert_eq(s.opp_active, 0)
    }
  }
  let whirl = mk_move("ふきとばし", "ノーマル", @model.Status, 0, priority=-6, accuracy=101)
  let blower = fs_mon("自分", "ノーマル", 200, 40, 80, 20, whirl)
  let whirl_outs = transition_with_cache(
    fs_state(2, 200), UseMove(0), UseMove(0), [blower, blower], [ghost, bench],
    new_damage_cache(),
  )
  for item in whirl_outs {
    let (p, s) = item
    if p > 0.0 {
      @debug.assert_eq(s.opp_active, 0)
    }
  }
}

///|
test "強制交代: ひんしなら交代しない" {
  let roar = mk_move("ドラゴンテール", "ドラゴン", @model.Physical, 60, priority=-6, accuracy=101)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let me = fs_mon("自分", "ドラゴン", 200, 200, 80, 20, roar)
  let foe = fs_mon("相手", "ノーマル", 20, 40, 20, 200, splash)
  let bench = fs_mon("控え", "ノーマル", 200, 40, 80, 20, splash)
  let outs = transition_with_cache(
    im_state(my_hps=[200, 200], opp_hps=[20, 200]),
    UseMove(0),
    UseMove(0),
    [me, me],
    [foe, bench],
    new_damage_cache(),
  )
  for item in outs {
    let (p, s) = item
    if p > 0.0 {
      @debug.assert_eq(s.opp_hps[0], 0)
      @debug.assert_eq(s.opp_active, 0)
    }
  }
}

///|
test "強制交代: まもるでは交代しない" {
  let roar = mk_move("ドラゴンテール", "ドラゴン", @model.Physical, 60, priority=-6, accuracy=101)
  let protect = mk_move("まもる", "ノーマル", @model.Status, 0, priority=4, accuracy=101)
  let me = fs_mon("自分", "ドラゴン", 200, 80, 80, 20, roar)
  let foe = fs_mon("相手", "ノーマル", 200, 40, 80, 200, protect)
  let bench = fs_mon("控え", "ノーマル", 200, 40, 80, 20, protect)
  let outs = transition_with_cache(
    fs_state(2, 200),
    UseMove(0),
    UseMove(0),
    [me, me],
    [foe, bench],
    new_damage_cache(),
  )
  for item in outs {
    let (p, s) = item
    if p > 0.0 {
      @debug.assert_eq(s.opp_active, 0)
      @debug.assert_eq(s.opp_hps[0], 200)
    }
  }
}

///|
test "強制交代: 入場でランクが戻る" {
  let whirl = mk_move("ふきとばし", "ノーマル", @model.Status, 0, priority=-6, accuracy=101)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let me = fs_mon("自分", "ノーマル", 200, 40, 80, 20, whirl)
  let foe = fs_mon("相手", "ノーマル", 200, 40, 80, 200, splash)
  let st = fs_state(2, 200)
  let ranked = { ..st, opp_ranks: [2, 0, 0, 0, 0, 0, 0] }
  let outs = transition_with_cache(
    ranked, UseMove(0), UseMove(0), [me, me], [foe, foe], new_damage_cache(),
  )
  for item in outs {
    let (p, s) = item
    if p > 0.0 {
      @debug.assert_eq(s.opp_active, 1)
      @debug.assert_eq(s.opp_ranks[0], 0)
    }
  }
}

///|
test "強制交代: MC は生きている控えから一様に選ぶ" {
  let whirl = mk_move("ふきとばし", "ノーマル", @model.Status, 0, priority=-6, accuracy=101)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let foe = fs_mon("相手", "ノーマル", 100, 40, 80, 20, splash)
  let team = [foe, foe, foe]
  let hps = [100, 100, 0]
  let status = [
    @model.StatusCondition::None, @model.StatusCondition::None, @model.StatusCondition::None,
  ]
  let ranks = [0, 0, 0, 0, 0, 0, 0]
  let empty_s : Array[String] = ["", "", ""]
  let empty_b : Array[Bool] = [false, false, false]
  let crit = [0, 0, 0]
  let prot = [0, 0]
  let two = [-1]
  let hazards = [0, 0, 0, 0, 0, 0, 0, 0]
  let mega = [false, false, false]
  let rng = seeded_rng(1UL)
  let moved = mc_try_forced_switch(
    true, whirl, 0, "", rng, @model.Weather::None, 0, team, hps, status, ranks,
    empty_b, empty_s, empty_s, empty_b, crit, 3, 2, 4, 1, prot, two, 2, 4, hazards,
    false, team, 0, ranks, team, mega, team, mega, empty_s,
  )
  @debug.assert_eq(moved.active, 1)
  @debug.assert_eq(moved.confusion, 0)
  let stayed = mc_try_forced_switch(
    false, whirl, 0, "", rng, @model.Weather::None, 0, team, [100, 100, 100],
    status, ranks, empty_b, empty_s, empty_s, empty_b, crit, 3, 2, 4, 1, prot, two,
    2, 4, hazards, false, team, 0, ranks, team, mega, team, mega, empty_s,
  )
  @debug.assert_eq(stayed.active, 0)
  @debug.assert_eq(stayed.confusion, 3)
  let ghost = fs_mon("ゴースト", "ゴースト", 100, 40, 80, 20, splash)
  let blocked = mc_try_forced_switch(
    true, whirl, 0, "", rng, @model.Weather::None, 0, [ghost, foe, foe],
    [100, 100, 100], status, ranks, empty_b, empty_s, empty_s, empty_b, crit, 3,
    2, 4, 1, prot, two, 2, 4, hazards, false, team, 0, ranks, [ghost, foe, foe],
    mega, team, mega, empty_s,
  )
  @debug.assert_eq(blocked.active, 0)
}
