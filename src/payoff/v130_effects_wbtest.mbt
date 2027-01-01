///|
/// v1.3.0 の追加効果。技が無い入力はフラグが 0 で、名前比較にも入らない。

///|
test "hp power: linear full HP keeps listed power, half truncates, flail table" {
  assert_eq(ratio_power(150, 150, 150), 150)
  assert_eq(ratio_power(150, 75, 150), 75)
  assert_eq(ratio_power(120, 1, 200), 1)
  assert_eq(ratio_power(100, 0, 100), 1)
  assert_eq(flail_power(100, 100), 20)
  assert_eq(flail_power(1, 48), 200)
  assert_eq(flail_power(4, 48), 150)
  assert_eq(flail_power(9, 48), 100)
  assert_eq(flail_power(16, 48), 80)
  assert_eq(flail_power(32, 48), 40)
  let eruption = flch_move("ふんか", "ほのお", @model.Special, 150, 100, 0)
  let full = move_with_hp_power(eruption, 200, 200, 200, 200)
  assert_eq(full.power, 150)
  let half = move_with_hp_power(eruption, 100, 200, 200, 200)
  assert_eq(half.power, 75)
  let grip = flch_move("にぎりつぶす", "ノーマル", @model.Physical, 120, 100, 0)
  let grip_half = move_with_hp_power(grip, 200, 200, 80, 160)
  assert_eq(grip_half.power, 60)
  let flail = flch_move("じたばた", "ノーマル", @model.Physical, 1, 100, 0)
  let flail_full = move_with_hp_power(flail, 160, 160, 160, 160)
  assert_eq(flail_full.power, 20)
  let tackle = flch_move("たいあたり", "ノーマル", @model.Physical, 40, 100, 0)
  let same = move_with_hp_power(tackle, 10, 100, 10, 100)
  assert_eq(same.power, 40)
}

///|
test "v130 roster flags stay 0 when nobody has the moves" {
  let mv = flch_move("たいあたり", "ノーマル", @model.Physical, 40, 100, 0)
  let mon = flch_cmb(flch_pokemon("a", "ノーマル", 160, 100), [mv], "")
  let f = roster_v130_flags([mon], [mon])
  assert_eq(f.hp, 0)
  assert_eq(f.extra, 0)
  assert_eq(f.bind, 0)
  assert_eq(f.stat, 0)
  assert_eq(f.ty, 0)
  let muddy = flch_move("だくりゅう", "みず", @model.Special, 90, 85, 0)
  let muddy_mon = flch_cmb(flch_pokemon("m", "みず", 160, 100), [muddy], "")
  let muddy_flags = roster_v130_flags([muddy_mon], [mon])
  assert_eq(muddy_flags.stat, 1)
  assert_eq(muddy_flags.extra, 1)
  assert_true(roster_has_chance_acc_drop([muddy_mon], [mon]))
  let state = fresh_field([mon, mon, mon, mon], [mon, mon, mon, mon])
  assert_eq(state.bind_live, 0)
  assert_eq(state.drain_live, 0)
  assert_eq(state.hp_live, 0)
  assert_eq(state.stat_live, 0)
  assert_eq(state.type_live, 0)
  assert_eq(state.bind, 0)
  assert_eq(state.type_lock, 0)
}

///|
test "chance stat: luster purge is SpD, mist ball is SpA, half the leaves" {
  match chance_stat_of("ラスターパージ") {
    Some((stat, delta)) => {
      assert_eq(stat, 3)
      assert_eq(delta, -1)
    }
    None => assert_true(false)
  }
  match chance_stat_of("ミストボール") {
    Some((stat, delta)) => {
      assert_eq(stat, 2)
      assert_eq(delta, -1)
    }
    None => assert_true(false)
  }
  match chance_stat_spec("シャドーボール") {
    Some((chance, tgt, pairs)) => {
      assert_eq(chance, 20)
      assert_eq(tgt, 1)
      let (stat, delta) = pairs[0]
      assert_eq(stat, 3)
      assert_eq(delta, -1)
    }
    None => assert_true(false)
  }
  match chance_stat_of("シャドーボール") {
    Some((stat, delta)) => {
      assert_eq(stat, 3)
      assert_eq(delta, -1)
    }
    None => assert_true(false)
  }
  match chance_stat_spec("だくりゅう") {
    Some((chance, tgt, pairs)) => {
      assert_eq(chance, 30)
      assert_eq(tgt, 1)
      let (stat, delta) = pairs[0]
      assert_eq(stat, 5)
      assert_eq(delta, -1)
    }
    None => assert_true(false)
  }
  match chance_stat_spec("ナイトバースト") {
    Some((chance, tgt, pairs)) => {
      assert_eq(chance, 40)
      assert_eq(tgt, 1)
      let (stat, delta) = pairs[0]
      assert_eq(stat, 5)
      assert_eq(delta, -1)
    }
    None => assert_true(false)
  }
  match chance_stat_spec_singles("だくりゅう") {
    Some((chance, tgt, pairs)) => {
      assert_eq(chance, 30)
      assert_eq(tgt, 1)
      let (stat, delta) = pairs[0]
      assert_eq(stat, 5)
      assert_eq(delta, -1)
    }
    None => assert_true(false)
  }
  match chance_stat_spec_singles("ナイトバースト") {
    Some((chance, tgt, pairs)) => {
      assert_eq(chance, 40)
      assert_eq(tgt, 1)
      let (stat, delta) = pairs[0]
      assert_eq(stat, 5)
      assert_eq(delta, -1)
    }
    None => assert_true(false)
  }
  assert_true(chance_stat_spec("たいあたり") is None)
  assert_true(chance_acc_drop_spec("オクタンほう") is None)
  assert_true(chance_acc_drop_spec("どろばくだん") is None)
  assert_true(chance_acc_drop_spec("ミラーショット") is None)
  assert_true(chance_acc_drop_spec("グラスミキサー") is None)
  let mv = flch_move("ラスターパージ", "エスパー", @model.Special, 95, 100, 0)
  let atk = flch_cmb(flch_pokemon("a", "エスパー", 160, 100), [mv], "")
  let def = flch_cmb(flch_pokemon("b", "ノーマル", 160, 80), [mv], "")
  let st = flch_state(160, 160, @model.None, @model.None)
  let outs = maybe_apply_chance_stat_fanout(st, false, 0, atk, def, mv, 40)
  assert_eq(outs.length(), 2)
  assert_eq(outs[0].1.opp_ranks[3], 0)
  assert_eq(outs[1].1.opp_ranks[3], -1)
  let floor = { ..st, opp_ranks: [0, 0, 0, -2, 0] }
  let stuck = maybe_apply_chance_stat_fanout(floor, false, 0, atk, def, mv, 40)
  assert_eq(stuck.length(), 1)
  assert_true(stuck[0].1 == floor)
  let sheer = flch_cmb(flch_pokemon("c", "エスパー", 160, 100), [mv], "ちからずく")
  let stripped = maybe_apply_chance_stat_fanout(st, false, 0, sheer, def, mv, 40)
  assert_eq(stripped.length(), 1)
  let boosted = move_with_sheer_chance(mv)
  assert_eq(boosted.power, @damage.round5(95, 5325))
  let wing = flch_move("はがねのつばさ", "はがね", @model.Physical, 70, 100, 0)
  let wing_outs = maybe_apply_chance_stat_fanout(st, false, 0, atk, def, wing, 40)
  assert_eq(wing_outs.length(), 2)
  assert_true((wing_outs[0].0 - 0.9).abs() < 1.0e-12)
  assert_true((wing_outs[1].0 - 0.1).abs() < 1.0e-12)
  assert_eq(wing_outs[0].1.my_ranks[1], 0)
  assert_eq(wing_outs[1].1.my_ranks[1], 1)
  let dust = flch_cmb(flch_pokemon("d", "ノーマル", 160, 80), [mv], "りんぷん")
  let blocked = maybe_apply_chance_stat_fanout(st, false, 0, atk, dust, mv, 40)
  assert_eq(blocked.length(), 1)
  let self_dust = maybe_apply_chance_stat_fanout(st, false, 0, atk, dust, wing, 40)
  assert_eq(self_dust.length(), 2)
  let ancient = flch_move("げんしのちから", "いわ", @model.Special, 60, 100, 0)
  let anc = maybe_apply_chance_stat_fanout(st, false, 0, atk, def, ancient, 40)
  assert_eq(anc.length(), 2)
  assert_true((anc[1].0 - 0.1).abs() < 1.0e-12)
  assert_eq(anc[1].1.my_ranks[0], 1)
  assert_eq(anc[1].1.my_ranks[4], 1)
  let miss = maybe_apply_chance_stat_fanout(st, false, 0, atk, def, wing, 0)
  assert_eq(miss.length(), 1)
  let tri = flch_move("３ぼんのや", "はがね", @model.Physical, 80, 100, 30)
  assert_true(move_with_sheer_chance(tri).power == 80)
  assert_eq(move_with_sheer_chance(wing).power, @damage.round5(70, 5325))
}

///|
test "texture sets the protean lock to the first move type" {
  let fire = flch_move("かえんほうしゃ", "ほのお", @model.Special, 90, 100, 0)
  let conv = flch_move("テクスチャー", "ノーマル", @model.Status, 0, 101, 0)
  let atk = flch_cmb(flch_pokemon("a", "ノーマル", 160, 100), [fire, conv], "")
  let st = flch_state(160, 160, @model.None, @model.None)
  let next = maybe_apply_conversion(st, true, 0, atk, false, conv)
  assert_eq(next.my_protean_locked[0], "ほのお")
  let again = maybe_apply_conversion(next, true, 0, atk, false, conv)
  assert_true(again == next)
  let tera = { ..atk, tera_type: "みず" }
  let blocked = maybe_apply_conversion(st, true, 0, tera, false, conv)
  assert_true(blocked == st)
  let other = flch_move("たいあたり", "ノーマル", @model.Physical, 40, 100, 0)
  let skip = maybe_apply_conversion(st, true, 0, atk, false, other)
  assert_true(skip == st)
}

///|
fn v130_bind_field() -> (DoubleFieldHp, Array[Combatant], Array[Combatant]) {
  let wrap = flch_move("まきつく", "ノーマル", @model.Physical, 15, 90, 0)
  let me = flch_cmb(flch_pokemon("Src", "ノーマル", 160, 100), [wrap], "")
  let foe = flch_cmb(flch_pokemon("Tgt", "みず", 160, 80), [wrap], "")
  let bench = flch_cmb(flch_pokemon("B", "ノーマル", 160, 40), [wrap], "")
  let my = [me, bench, bench, bench]
  let opp = [foe, bench, bench, bench]
  let state = fresh_field(my, opp)
  (state, my, opp)
}

///|
test "doubles bind chips one eighth and blocks switch" {
  let (state, my, opp) = v130_bind_field()
  assert_eq(state.bind_live, 1)
  put_double_bind(
    state,
    @doubles.FoeLeft,
    {
      is_me: true,
      squad: 0,
      slot: @doubles.MyLeft,
      move_idx: 0,
      target_code: 0,
      chosen: None,
      priority: 0,
      speed: 100,
      pivot_squad: -1,
    },
    4,
  )
  assert_eq(nibble_at(state.bind, 2), 4)
  apply_double_eot(state, my, opp)
  assert_eq(hp_at(state, @doubles.FoeLeft), 140)
  assert_eq(nibble_at(state.bind, 2), 3)
  let actions = [
    @doubles.Use(0),
    @doubles.BenchTo(0),
  ]
  let locked = without_bound_switch(state, @doubles.FoeLeft, actions, my, opp)
  assert_eq(locked.length(), 1)
  let ghost = flch_cmb(flch_pokemon("G", "ゴースト", 160, 80), [my[0].moves[0]], "")
  let ghost_opp = [ghost, opp[1], opp[2], opp[3]]
  let free = without_bound_switch(state, @doubles.FoeLeft, actions, my, ghost_opp)
  assert_eq(free.length(), 2)
}

///|
test "doubles texture retypes the user and clears on switch" {
  let fire = flch_move("かえんほうしゃ", "ほのお", @model.Special, 90, 100, 0)
  let conv = flch_move("テクスチャー", "ノーマル", @model.Status, 0, 101, 0)
  let user = flch_cmb(flch_pokemon("P", "ノーマル", 160, 90), [fire, conv], "")
  let bench = flch_cmb(flch_pokemon("B", "みず", 150, 40), [fire], "")
  let my = [user, bench, bench, bench]
  let opp = [bench, bench, bench, bench]
  let state = fresh_field(my, opp)
  assert_eq(state.type_live, 1)
  let actor : DoubleActor = {
    is_me: true,
    squad: 0,
    slot: @doubles.MyLeft,
    move_idx: 1,
    target_code: 0,
    chosen: None,
    priority: 0,
    speed: 90,
    pivot_squad: -1,
  }
  apply_double_conversion(state, actor, my, opp)
  let seen = battle_mon(state, true, 0, my, opp)
  assert_eq(seen.pokemon.type1, "ほのお")
  assert_eq(seen.pokemon.type2, "")
  set_slot_squad(state, 0, 1)
  let after = battle_mon(state, true, 1, my, opp)
  assert_eq(after.pokemon.type1, "みず")
  assert_eq(quint_at(state.type_lock, 0), 0)
}

///|
test "doubles chance stat follows the text percent" {
  let ball = flch_move("シャドーボール", "ゴースト", @model.Special, 80, 100, 0)
  let wing = flch_move("はがねのつばさ", "はがね", @model.Physical, 70, 100, 0)
  let atk = flch_cmb(flch_pokemon("A", "ゴースト", 160, 100), [ball, wing], "")
  let def = flch_cmb(flch_pokemon("D", "ノーマル", 160, 80), [ball], "")
  let bench = flch_cmb(flch_pokemon("B", "ノーマル", 160, 40), [ball], "")
  let my = [atk, bench, bench, bench]
  let opp = [def, bench, bench, bench]
  let state = fresh_field(my, opp)
  assert_eq(state.stat_live, 1)
  let actor : DoubleActor = {
    is_me: true,
    squad: 0,
    slot: @doubles.MyLeft,
    move_idx: 0,
    target_code: 0,
    chosen: Some(@doubles.FoeLeft),
    priority: 0,
    speed: 100,
    pivot_squad: -1,
  }
  let yes = copy_field(state)
  assert_true(
    apply_double_chance_stat(
      yes, actor, @doubles.FoeLeft, ball, atk, def, 20, my, opp,
    ),
  )
  assert_eq(field_rank(yes, 2, 3), -1)
  let p = branch_double_chance(
    state,
    actor,
    @doubles.FoeLeft,
    ball,
    atk,
    def,
    20,
    my,
    opp,
    true,
    fn(s) { if field_rank(s, 2, 3) == -1 { 1.0 } else { 0.0 } },
  )
  assert_true((p - 0.2).abs() < 1.0e-12)
  let deep = branch_double_chance(
    state,
    actor,
    @doubles.FoeLeft,
    ball,
    atk,
    def,
    20,
    my,
    opp,
    false,
    fn(s) { if field_rank(s, 2, 3) == -1 { 1.0 } else { 0.0 } },
  )
  assert_true(deep.abs() < 1.0e-12)
  let wing_actor = { ..actor, move_idx: 1 }
  let raised = copy_field(state)
  assert_true(
    apply_double_chance_stat(
      raised, wing_actor, @doubles.FoeLeft, wing, atk, def, 20, my, opp,
    ),
  )
  assert_eq(field_rank(raised, 0, 1), 1)
}

///|
test "doubles だくりゅうは命中ランクを下げ stat_live を立てる" {
  let muddy = flch_move("だくりゅう", "みず", @model.Special, 90, 85, 0)
  let splash = flch_move("はねる", "ノーマル", @model.Status, 0, 101, 0)
  let atk = flch_cmb(flch_pokemon("a", "みず", 160, 100), [muddy], "")
  let def = flch_cmb(flch_pokemon("b", "ノーマル", 160, 80), [splash], "")
  let bench = flch_cmb(flch_pokemon("B", "ノーマル", 160, 40), [splash], "")
  let my = [atk, bench, bench, bench]
  let opp = [def, bench, bench, bench]
  let state = fresh_field(my, opp)
  assert_eq(state.stat_live, 1)
  let actor : DoubleActor = {
    is_me: true,
    squad: 0,
    slot: @doubles.MyLeft,
    move_idx: 0,
    target_code: 0,
    chosen: Some(@doubles.FoeLeft),
    priority: 0,
    speed: 100,
    pivot_squad: -1,
  }
  let yes = copy_field(state)
  assert_true(
    apply_double_chance_stat(
      yes, actor, @doubles.FoeLeft, muddy, atk, def, 20, my, opp,
    ),
  )
  assert_eq(field_rank(yes, 2, 5), -1)
  let p = branch_double_chance(
    state,
    actor,
    @doubles.FoeLeft,
    muddy,
    atk,
    def,
    20,
    my,
    opp,
    true,
    fn(s) { if field_rank(s, 2, 5) == -1 { 1.0 } else { 0.0 } },
  )
  assert_true((p - 0.3).abs() < 1.0e-12)
}
