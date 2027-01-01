///|
/// 命中後の自己交代。とんぼがえり / ボルトチェンジ / クイックターン。

///|
fn ss_mon(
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
fn pivot_move(name : String, type_ : String, power : Int) -> @model.Move {
  mk_move(name, type_, @model.Physical, power)
}

///|
test "自己交代: とんぼがえりは命中のあと控えに出て、後攻は控えを殴る" {
  let pivot = pivot_move("とんぼがえり", "むし", 40)
  let hit = pivot_move("たいあたり", "ノーマル", 80)
  let lead = ss_mon("リード", "むし", 160, 180, 40, 200, pivot)
  let bench = ss_mon("控え", "ノーマル", 160, 40, 40, 20, hit)
  let foe = ss_mon("相手", "ノーマル", 160, 180, 40, 20, hit)
  let outs = transition_with_cache(
    rg_state([160, 160], [160, 160]),
    SelfSwitch(0, 1),
    UseMove(0),
    [lead, bench],
    [foe, foe],
    new_damage_cache(),
  )
  let mut mass = 0.0
  for item in outs {
    let (p, s) = item
    mass = mass + p
    if p > 0.0 {
      @debug.assert_eq(s.my_active, 1)
      @debug.assert_eq(s.my_hps[0], 160)
      assert_true(s.my_hps[1] < 160)
      assert_true(s.opp_hps[0] < 160)
    }
  }
  assert_true(mass > 0.99 && mass < 1.01)
}

///|
test "自己交代: ボルトチェンジとクイックターンも命中後に交代する" {
  let names = ["ボルトチェンジ", "クイックターン"]
  let types = ["でんき", "みず"]
  for n in 0..<names.length() {
    let pivot = pivot_move(names[n], types[n], 40)
    let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
    let lead = ss_mon("リード", types[n], 120, 160, 80, 180, pivot)
    let bench = ss_mon("控え", "ノーマル", 120, 40, 80, 20, splash)
    let foe = ss_mon("相手", "ノーマル", 120, 40, 40, 20, splash)
    let outs = transition_with_cache(
      rg_state([120, 120], [120, 120]),
      SelfSwitch(0, 1),
      UseMove(0),
      [lead, bench],
      [foe, foe],
      new_damage_cache(),
    )
    for item in outs {
      let (p, s) = item
      if p > 0.0 {
        @debug.assert_eq(s.my_active, 1)
        assert_true(s.opp_hps[0] < 120)
      }
    }
  }
}

///|
test "自己交代: タイプ無効ではダメージも交代も無い" {
  let pivot = pivot_move("ボルトチェンジ", "でんき", 70)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let lead = ss_mon("リード", "でんき", 100, 200, 40, 200, pivot)
  let bench = ss_mon("控え", "ノーマル", 100, 40, 40, 20, splash)
  let ground = ss_mon("じめん", "じめん", 100, 40, 40, 20, splash)
  let outs = transition_with_cache(
    rg_state([100, 100], [100, 100]),
    SelfSwitch(0, 1),
    UseMove(0),
    [lead, bench],
    [ground, ground],
    new_damage_cache(),
  )
  @debug.assert_eq(outs.length(), 1)
  let s = outs[0].1
  @debug.assert_eq(s.my_active, 0)
  @debug.assert_eq(s.my_hps[0], 100)
  @debug.assert_eq(s.my_hps[1], 100)
  @debug.assert_eq(s.opp_hps[0], 100)
}

///|
test "自己交代: 生きている控えがいるときだけ行動に交代先が入る" {
  let pivot = pivot_move("とんぼがえり", "むし", 40)
  let lead = ss_mon("リード", "むし", 100, 100, 40, 100, pivot)
  let bench = ss_mon("控え", "ノーマル", 100, 40, 40, 20, pivot)
  let open = alive_actions(0, [100, 100], [lead, bench], false)
  let mut saw_pivot = false
  let mut saw_plain = false
  for a in open {
    match a {
      SelfSwitch(0, 1) => saw_pivot = true
      UseMove(0) => saw_plain = true
      _ => ()
    }
  }
  assert_true(saw_pivot && !saw_plain)
  let alone = alive_actions(0, [100], [lead], false)
  let mut alone_plain = false
  let mut alone_pivot = false
  for a in alone {
    match a {
      UseMove(0) => alone_plain = true
      SelfSwitch(_) | MegaSelfSwitch(_) => alone_pivot = true
      _ => ()
    }
  }
  assert_true(alone_plain && !alone_pivot)
  let trapped = alive_actions(0, [100, 100], [lead, bench], false, can_switch=false)
  let mut trapped_plain = false
  let mut trapped_pivot = false
  for a in trapped {
    match a {
      UseMove(0) => trapped_plain = true
      SelfSwitch(_) | MegaSelfSwitch(_) => trapped_pivot = true
      _ => ()
    }
  }
  assert_true(trapped_plain && !trapped_pivot)
}

///|
test "自己交代: MC は命中したときだけ控えへ入る" {
  let pivot = pivot_move("クイックターン", "みず", 40)
  let lead = ss_mon("リード", "みず", 100, 100, 40, 100, pivot)
  let bench = ss_mon("控え", "ゴースト", 100, 40, 40, 20, pivot)
  let team = [lead, bench]
  let hps = [100, 100]
  let status = [@model.StatusCondition::None, @model.StatusCondition::None]
  let ranks = [0, 0, 0, 0, 0]
  let empty_s : Array[String] = ["", ""]
  let empty_b : Array[Bool] = [false, false]
  let crit = [0, 0]
  let prot = [0, 0]
  let two = [-1]
  let hazards = [0, 0, 0, 0, 0, 0, 0, 0]
  let mega = [false, false]
  let moved = mc_commit_self_switch(
    true, 1, 0, team, hps, status, ranks, empty_b, empty_s, empty_s, empty_b, crit,
    3, 2, 4, 1, prot, two, 2, 4, hazards, true, @model.Weather::None, team, 0, ranks,
    team, mega, team, mega, empty_s,
  )
  @debug.assert_eq(moved.active, 1)
  @debug.assert_eq(moved.confusion, 0)
  @debug.assert_eq(moved.attract, 0)
  @debug.assert_eq(moved.bind, 0)
  @debug.assert_eq(hps[0], 100)
  let stayed = mc_commit_self_switch(
    false, 1, 0, team, hps, status, ranks, empty_b, empty_s, empty_s, empty_b, crit,
    3, 2, 4, 1, prot, two, 2, 4, hazards, true, @model.Weather::None, team, 0, ranks,
    team, mega, team, mega, empty_s,
  )
  @debug.assert_eq(stayed.active, 0)
  @debug.assert_eq(stayed.confusion, 3)
  let attached = mc_attach_pivot(TmUseMove(0), 0, team, [100, 80], true)
  match attached {
    TmSelfSwitch(0, 1) => ()
    _ => abort("expected a pivot onto the living bench")
  }
  let bound = mc_attach_pivot(TmUseMove(0), 0, team, [100, 80], false)
  match bound {
    TmUseMove(0) => ()
    _ => abort("a bound user keeps the plain attack")
  }
}

///|
fn ps_status(name : String) -> @model.Move {
  mk_move(name, if name == "すてゼリフ" { "あく" } else { "ノーマル" }, @model.Status, 0, accuracy=if name == "バトンタッチ" { 101 } else { 100 })
}

///|
fn ps_with_ability(mon : Combatant, ability : String) -> Combatant {
  { ..mon, ability, }
}

///|
test "すてゼリフ: 攻撃と特攻を下げてから控えへ出る" {
  let shot = ps_status("すてゼリフ")
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let lead = ss_mon("リード", "あく", 120, 80, 80, 180, shot)
  let bench = ss_mon("控え", "ノーマル", 120, 40, 80, 20, splash)
  let foe = ss_mon("相手", "ノーマル", 120, 40, 80, 20, splash)
  let outs = transition_with_cache(
    rg_state([120, 120], [120]),
    SelfSwitch(0, 1),
    UseMove(0),
    [lead, bench],
    [foe],
    new_damage_cache(),
  )
  @debug.assert_eq(outs.length(), 1)
  let s = outs[0].1
  @debug.assert_eq(s.my_active, 1)
  @debug.assert_eq(s.opp_ranks[0], -1)
  @debug.assert_eq(s.opp_ranks[2], -1)
}

///|
test "すてゼリフ: クリアボディでは能力も交代も起きない" {
  let shot = ps_status("すてゼリフ")
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let lead = ss_mon("リード", "あく", 120, 80, 80, 180, shot)
  let bench = ss_mon("控え", "ノーマル", 120, 40, 80, 20, splash)
  let foe = ps_with_ability(ss_mon("相手", "はがね", 120, 40, 80, 20, splash), "クリアボディ")
  let outs = transition_with_cache(
    rg_state([120, 120], [120]),
    SelfSwitch(0, 1),
    UseMove(0),
    [lead, bench],
    [foe],
    new_damage_cache(),
  )
  let s = outs[0].1
  @debug.assert_eq(s.my_active, 0)
  @debug.assert_eq(s.opp_ranks[0], 0)
  @debug.assert_eq(s.opp_ranks[2], 0)
}

///|
test "すてゼリフ: まけんきは能力が下がるので交代する" {
  let shot = ps_status("すてゼリフ")
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let lead = ss_mon("リード", "あく", 120, 80, 80, 180, shot)
  let bench = ss_mon("控え", "ノーマル", 120, 40, 80, 20, splash)
  let foe = ps_with_ability(ss_mon("相手", "ノーマル", 120, 40, 80, 20, splash), "まけんき")
  let outs = transition_with_cache(
    {
      ..rg_state([120, 120], [120]),
      opp_ranks: [0, 0, 0, 0, 0, 0, 0],
    },
    SelfSwitch(0, 1),
    UseMove(0),
    [lead, bench],
    [foe],
    new_damage_cache(),
  )
  let s = outs[0].1
  @debug.assert_eq(s.my_active, 1)
  // 攻撃 -1 のあと まけんき +2。特攻 -1 でもう一度 +2。
  @debug.assert_eq(s.opp_ranks[0], 3)
  @debug.assert_eq(s.opp_ranks[2], -1)
}

///|
test "すてゼリフ: まもるとぼうおんでは交代しない" {
  let shot = ps_status("すてゼリフ")
  let protect = mk_move("まもる", "ノーマル", @model.Status, 0, priority=4)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let lead = ss_mon("リード", "あく", 120, 80, 80, 200, shot)
  let bench = ss_mon("控え", "ノーマル", 120, 40, 80, 20, splash)
  let foe = ss_mon("相手", "ノーマル", 120, 40, 80, 20, protect)
  let blocked = transition_with_cache(
    rg_state([120, 120], [120]),
    SelfSwitch(0, 1),
    UseMove(0),
    [lead, bench],
    [foe],
    new_damage_cache(),
  )
  @debug.assert_eq(blocked[0].1.my_active, 0)
  @debug.assert_eq(blocked[0].1.opp_ranks[0], 0)
  let deaf = ps_with_ability(ss_mon("ぼうおん", "ノーマル", 120, 40, 80, 20, splash), "ぼうおん")
  let missed = transition_with_cache(
    rg_state([120, 120], [120]),
    SelfSwitch(0, 1),
    UseMove(0),
    [lead, bench],
    [deaf],
    new_damage_cache(),
  )
  @debug.assert_eq(missed[0].1.my_active, 0)
  @debug.assert_eq(missed[0].1.opp_ranks[0], 0)
}

///|
test "すてゼリフ: バインド中でも控えへ出る" {
  let shot = ps_status("すてゼリフ")
  let lead = ss_mon("リード", "あく", 120, 80, 80, 100, shot)
  let bench = ss_mon("控え", "ノーマル", 120, 40, 80, 20, shot)
  let open = alive_actions(0, [120, 120], [lead, bench], false, can_switch=false)
  let mut saw = false
  for a in open {
    match a {
      SelfSwitch(0, 1) => saw = true
      _ => ()
    }
  }
  assert_true(saw)
}

///|
test "バトンタッチ: 長さ7のランクを渡し、まもるは抜け、バインド中は出さない" {
  let baton = ps_status("バトンタッチ")
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let protect = mk_move("まもる", "ノーマル", @model.Status, 0, priority=4)
  let lead = ss_mon("リード", "ノーマル", 120, 80, 80, 200, baton)
  let bench = ss_mon("控え", "ノーマル", 120, 40, 80, 20, splash)
  let foe = ss_mon("相手", "ノーマル", 120, 40, 80, 20, splash)
  let passed = transition_with_cache(
    {
      ..rg_state([120, 120], [120]),
      my_ranks: [2, 0, 1, 0, -1, 1, 2],
      my_confusion: 3,
      my_perish: 2,
    },
    SelfSwitch(0, 1),
    UseMove(0),
    [lead, bench],
    [foe],
    new_damage_cache(),
  )
  let s = passed[0].1
  @debug.assert_eq(s.my_active, 1)
  @debug.assert_eq(s.my_ranks[0], 2)
  @debug.assert_eq(s.my_ranks[2], 1)
  @debug.assert_eq(s.my_ranks[4], -1)
  @debug.assert_eq(s.my_ranks[5], 1)
  @debug.assert_eq(s.my_ranks[6], 2)
  @debug.assert_eq(s.my_confusion, 3)
  @debug.assert_eq(s.my_perish, 2)
  let guarded = transition_with_cache(
    {
      ..rg_state([120, 120], [120]),
      my_ranks: [1, 0, 0, 0, 0, 0, 0],
    },
    SelfSwitch(0, 1),
    UseMove(0),
    [lead, bench],
    [ss_mon("守り", "ノーマル", 120, 40, 80, 20, protect)],
    new_damage_cache(),
  )
  @debug.assert_eq(guarded[0].1.my_active, 1)
  @debug.assert_eq(guarded[0].1.my_ranks[0], 1)
  let trapped = alive_actions(0, [120, 120], [lead, bench], false, can_switch=false)
  let mut baton_pivot = false
  let mut baton_plain = false
  for a in trapped {
    match a {
      SelfSwitch(_) => baton_pivot = true
      UseMove(0) => baton_plain = true
      _ => ()
    }
  }
  assert_true(baton_plain && !baton_pivot)
}
