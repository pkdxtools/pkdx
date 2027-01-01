///|
/// ダブルの命中・回避ランク。シングルと同じ式と効果。範囲は対象ごと。

///|
fn da_mon(
  name : String,
  mv : @model.Move,
  spe? : Int = 100,
  ability? : String = "",
) -> Combatant {
  de_mon(name, "ノーマル", 200, 100, 80, 100, 80, spe, mv, ability=ability)
}

///|
fn da_two(name : String, a : @model.Move, b : @model.Move, spe : Int) -> Combatant {
  {
    ..de_mon(name, "ノーマル", 200, 100, 80, 100, 80, spe, a),
    moves: [a, b],
  }
}

///|
test "ダブル: かげぶんしんは使用者スロットの回避だけ上げる" {
  let dodge = mk_move("かげぶんしん", "ノーマル", @model.Status, 0, accuracy=101)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let me = da_mon("Me", dodge, spe=120)
  let ally = da_mon("Ally", splash, spe=10)
  let foe = da_mon("Foe", splash, spe=40)
  let my = de_pair(me, ally)
  let opp = de_pair(foe, dst_dead())
  let state = fresh_field(my, opp)
  @debug.assert_eq(state.effect_live, 1)
  let (_, field) = de_open(
    my, opp, [[7], [7], [7], [7]], [[7], [7], [7], [7]],
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)), None,
  )
  @debug.assert_eq(field_rank(field, 0, 6), 1)
  @debug.assert_eq(field_rank(field, 1, 6), 0)
  @debug.assert_eq(field_rank(field, 2, 6), 0)
}

///|
test "ダブル: ちいさくなるととぐろをまくの確定変化" {
  let mini = mk_move("ちいさくなる", "ノーマル", @model.Status, 0, accuracy=101)
  let coil = mk_move("とぐろをまく", "どく", @model.Status, 0, accuracy=101)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let foe = da_mon("Foe", splash, spe=40)
  let (_, mini_f) = de_open(
    de_pair(da_mon("Me", mini, spe=120), dst_dead()),
    de_pair(foe, dst_dead()),
    de_codes(7, 7),
    de_codes(7, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(field_rank(mini_f, 0, 6), 2)
  let (_, coil_f) = de_open(
    de_pair(da_mon("Me", coil, spe=120), dst_dead()),
    de_pair(foe, dst_dead()),
    de_codes(7, 7),
    de_codes(7, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(field_rank(coil_f, 0, 0), 1)
  @debug.assert_eq(field_rank(coil_f, 0, 1), 1)
  @debug.assert_eq(field_rank(coil_f, 0, 5), 1)
}

///|
test "ダブル: あまいかおりは相手全体の回避を対象ごとに下げる" {
  let sweet = mk_move("あまいかおり", "ノーマル", @model.Status, 0, accuracy=100)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let me = da_mon("Me", sweet, spe=120)
  let ally = da_mon("Ally", splash, spe=10)
  let left = da_mon("Left", splash, spe=40)
  let right = da_mon("Right", splash, spe=30)
  let (_, field) = de_open(
    de_pair(me, ally),
    de_pair(left, right),
    [[5], [7], [7], [7]],
    [[7], [7], [7], [7]],
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
  )
  @debug.assert_eq(field_rank(field, 2, 6), -2)
  @debug.assert_eq(field_rank(field, 3, 6), -2)
  @debug.assert_eq(field_rank(field, 0, 6), 0)
  @debug.assert_eq(field_rank(field, 1, 6), 0)
}

///|
test "ダブル: どろかけは当たった相手の命中を1段階下げる" {
  crit_override(Some(false))
  let mud = mk_move("どろかけ", "じめん", @model.Special, 20, accuracy=100)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let me = da_mon("Me", mud, spe=120)
  let foe = da_mon("Foe", splash, spe=40)
  let (_, field) = de_open(
    de_pair(me, dst_dead()),
    de_pair(foe, dst_dead()),
    de_codes(0, 7),
    de_codes(7, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(field_rank(field, 2, 5), -1)
  crit_override(None)
}

///|
test "ダブル: きりばらいは命中で相手の回避を下げ、まもるでは下げない" {
  let defog = mk_move("きりばらい", "ひこう", @model.Status, 0, accuracy=101)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let wall = mk_move("まもる", "ノーマル", @model.Status, 0, priority=4, accuracy=101)
  let me = da_mon("Me", defog, spe=80)
  let foe = da_mon("Foe", splash, spe=40)
  let (_, hit) = de_open(
    de_pair(me, dst_dead()),
    de_pair(foe, dst_dead()),
    de_codes(0, 7),
    de_codes(7, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(field_rank(hit, 2, 6), -1)
  let shielded = da_mon("Shield", wall, spe=120)
  let (_, blocked) = de_open(
    de_pair(me, dst_dead()),
    de_pair(shielded, dst_dead()),
    de_codes(0, 7),
    de_codes(7, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(field_rank(blocked, 2, 6), 0)
}

///|
test "ダブル: 命中判定は攻撃側の命中と防御側の回避を読む" {
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 40, accuracy=80)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let me = da_mon("Me", hit, spe=120)
  let foe = da_mon("Foe", splash, spe=40)
  let my = de_pair(me, dst_dead())
  let opp = de_pair(foe, dst_dead())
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
    pivot_squad: -1,
  }
  assert_true((double_hit_probability(state, actor, @doubles.FoeLeft, 80) - 0.8).abs() < 1.0e-12)
  set_rank(state, 2, EVA_STAT, 1)
  assert_true((double_hit_probability(state, actor, @doubles.FoeLeft, 80) - 0.6).abs() < 1.0e-12)
  set_rank(state, 0, ACC_STAT, -1)
  assert_true((double_hit_probability(state, actor, @doubles.FoeLeft, 80) - 0.48).abs() < 1.0e-12)
  assert_true((double_hit_probability(state, actor, @doubles.FoeLeft, 101) - 1.0).abs() < 1.0e-12)
}

///|
test "ダブル: かげぶんしんのあと相手の命中80は回避ランクを読む" {
  crit_override(Some(false))
  let dodge = mk_move("かげぶんしん", "ノーマル", @model.Status, 0, accuracy=101)
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 80, accuracy=80)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let me = da_two("Me", dodge, splash, 200)
  let foe = da_two("Foe", splash, hit, 40)
  let my = de_pair(me, dst_dead())
  let opp = de_pair(foe, dst_dead())
  let (_, after) = de_open(
    my, opp, de_codes(7, 7), de_codes(7, 7),
    Some(@doubles.Use(0)), None, Some(@doubles.Use(0)), None,
  )
  @debug.assert_eq(field_rank(after, 0, 6), 1)
  let (boosted, _) = de_cont(
    after, my, opp, de_codes(7, 7), de_codes(0, 7),
    Some(@doubles.Use(1)), None, Some(@doubles.Use(1)), None,
  )
  let plain = da_two("Plain", splash, splash, 200)
  let plain_my = de_pair(plain, dst_dead())
  let (_, base_after) = de_open(
    plain_my, opp, de_codes(7, 7), de_codes(7, 7),
    Some(@doubles.Use(0)), None, Some(@doubles.Use(0)), None,
  )
  let (plain_v, _) = de_cont(
    base_after, plain_my, opp, de_codes(7, 7), de_codes(0, 7),
    Some(@doubles.Use(1)), None, Some(@doubles.Use(1)), None,
  )
  assert_true(boosted > plain_v)
  crit_override(None)
}

///|
test "ダブル: ナイトバーストは命中低下を抽選する" {
  let night = flch_move("ナイトバースト", "あく", @model.Special, 90, 95, 0)
  let splash = flch_move("はねる", "ノーマル", @model.Status, 0, 101, 0)
  let atk = flch_cmb(flch_pokemon("a", "あく", 160, 100), [night], "")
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
  let p = branch_double_chance(
    state, actor, @doubles.FoeLeft, night, atk, def, 20, my, opp, true,
    fn(s) { if field_rank(s, 2, 5) == -1 { 1.0 } else { 0.0 } },
  )
  assert_true((p - 0.4).abs() < 1.0e-12)
}

///|
test "ダブル: だくりゅうの命中低下はちからずくとりんぷんで落ちる" {
  let muddy = flch_move("だくりゅう", "みず", @model.Special, 90, 100, 0)
  let splash = flch_move("はねる", "ノーマル", @model.Status, 0, 101, 0)
  let sheer = flch_cmb(flch_pokemon("c", "みず", 160, 120), [muddy], "ちからずく")
  let dust = flch_cmb(flch_pokemon("d", "ノーマル", 160, 80), [splash], "りんぷん")
  let bench = flch_cmb(flch_pokemon("B", "ノーマル", 160, 40), [splash], "")
  let my = [sheer, bench, bench, bench]
  let opp = [dust, bench, bench, bench]
  let state = fresh_field(my, opp)
  let actor : DoubleActor = {
    is_me: true,
    squad: 0,
    slot: @doubles.MyLeft,
    move_idx: 0,
    target_code: 5,
    chosen: None,
    priority: 0,
    speed: 120,
    pivot_squad: -1,
  }
  let yes = copy_field(state)
  assert_true(
    !apply_double_chance_stat(
      yes, actor, @doubles.FoeLeft, muddy, sheer, dust, 20, my, opp,
    ),
  )
  assert_eq(field_rank(yes, 2, 5), 0)
}
