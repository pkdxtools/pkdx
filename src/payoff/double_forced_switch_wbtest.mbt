///|
/// ダブルの強制交代。ドラゴンテール / ともえなげ / ふきとばし / ほえる。

///|
fn dfs_four(
  a : Combatant,
  b : Combatant,
  c : Combatant,
  d : Combatant,
) -> Array[Combatant] {
  [a, b, c, d]
}

///|
fn dfs_codes() -> Array[Array[Int]] {
  [[0], [0], [0], [0]]
}

///|
test "ダブル強制交代: ドラゴンテールは命中して生き残った対象を控えへ出す" {
  crit_override(Some(false))
  let roar = mk_move("ドラゴンテール", "ドラゴン", @model.Physical, 60, priority=-6, accuracy=101)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let lead = dt_mon("Lead", "ドラゴン", 180, 120, 80, 40, 80, 40, roar)
  let ally = dt_mon("Ally", "ノーマル", 180, 40, 80, 40, 80, 30, splash)
  let bench0 = dt_mon("Bench0", "ノーマル", 180, 40, 80, 40, 80, 20, splash)
  let bench1 = dt_mon("Bench1", "ノーマル", 180, 40, 80, 40, 80, 10, splash)
  let foe = dt_mon("Foe", "ノーマル", 180, 40, 80, 40, 80, 50, splash)
  let foe_ally = dt_mon("FoeAlly", "ノーマル", 180, 40, 80, 40, 80, 45, splash)
  let dead = dst_dead()
  let my = dfs_four(lead, ally, bench0, bench1)
  let opp = dfs_four(foe, foe_ally, dt_mon("OB0", "ノーマル", 180, 40, 80, 40, 80, 15, splash), dead)
  let (_, field) = de_open(
    my, opp, dfs_codes(), dfs_codes(),
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  let dmg = double_move_mean(lead, foe, roar)
  assert_true(dmg > 0)
  assert_eq(field.pos[2], 2)
  assert_eq(field.opp_hp[0], 180 - dmg)
  assert_eq(field.opp_hp[2], 180)
  crit_override(None)
}

///|
test "ダブル強制交代: ふきとばしのあと遅い行動は入れ替わった相手を狙う" {
  crit_override(Some(false))
  let whirl = mk_move("ふきとばし", "ノーマル", @model.Status, 0, priority=-6, accuracy=101)
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 80, priority=-6, accuracy=101)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let lead = dt_mon("Lead", "ノーマル", 180, 40, 80, 40, 80, 80, whirl)
  let ally = dt_mon("Ally", "ノーマル", 180, 140, 80, 40, 80, 10, hit)
  let bench0 = dt_mon("Bench0", "ノーマル", 180, 40, 80, 40, 80, 20, splash)
  let bench1 = dt_mon("Bench1", "ノーマル", 180, 40, 80, 40, 80, 10, splash)
  let foe = dt_mon("Foe", "ノーマル", 180, 40, 80, 40, 80, 50, splash)
  let foe_ally = dt_mon("FoeAlly", "ノーマル", 180, 40, 80, 40, 80, 45, splash)
  let ghost = dt_mon("Ghost", "ゴースト", 180, 40, 80, 40, 80, 15, splash)
  let dead = dst_dead()
  let my = dfs_four(lead, ally, bench0, bench1)
  let opp = dfs_four(foe, foe_ally, ghost, dead)
  let (_, field) = de_open(
    my, opp, dfs_codes(), dfs_codes(),
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(field.pos[2], 2)
  assert_eq(field.opp_hp[0], 180)
  assert_eq(field.opp_hp[2], 180)
  crit_override(None)
}

///|
test "ダブル強制交代: ともえなげとほえるも命中後に交代する" {
  crit_override(Some(false))
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let names = ["ともえなげ", "ほえる"]
  let types = ["かくとう", "ノーマル"]
  let cats = [@model.Physical, @model.Status]
  let powers = [60, 0]
  for n in 0..<names.length() {
    let mv = mk_move(names[n], types[n], cats[n], powers[n], priority=-6, accuracy=101)
    let lead = dt_mon("Lead", types[n], 180, 120, 80, 40, 80, 40, mv)
    let ally = dt_mon("Ally", "ノーマル", 180, 40, 80, 40, 80, 30, splash)
    let bench = dt_mon("Bench", "ノーマル", 180, 40, 80, 40, 80, 20, splash)
    let foe = dt_mon("Foe", "ノーマル", 180, 40, 80, 40, 80, 50, splash)
    let my = dfs_four(lead, ally, bench, dst_dead())
    let opp = dfs_four(foe, foe, bench, dst_dead())
    let (_, field) = de_open(
      my, opp, dfs_codes(), dfs_codes(),
      Some(@doubles.UseOn(0, @doubles.FoeLeft)),
      Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
    )
    assert_eq(field.pos[2], 2)
  }
  crit_override(None)
}

///|
test "ダブル強制交代: 外れ・まもる・タイプ無効・ひんし・控えなしでは出ない" {
  crit_override(Some(false))
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let miss = mk_move("ドラゴンテール", "ドラゴン", @model.Physical, 60, priority=-6, accuracy=0)
  let roar = mk_move("ドラゴンテール", "ドラゴン", @model.Physical, 60, priority=-6, accuracy=101)
  let circle = mk_move("ともえなげ", "かくとう", @model.Physical, 60, priority=-6, accuracy=101)
  let whirl = mk_move("ほえる", "ノーマル", @model.Status, 0, priority=-6, accuracy=101)
  let wall = mk_move("まもる", "ノーマル", @model.Status, 0, priority=4, accuracy=101)
  let ko = mk_move("ドラゴンテール", "ドラゴン", @model.Physical, 200, priority=-6, accuracy=101)
  let ally = dt_mon("Ally", "ノーマル", 180, 40, 80, 40, 80, 30, splash)
  let bench = dt_mon("Bench", "ノーマル", 180, 40, 80, 40, 80, 20, splash)
  let foe = dt_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 40, splash)
  let fairy = dt_mon("Fairy", "フェアリー", 200, 40, 80, 40, 80, 40, splash)
  let ghost = dt_mon("Ghost", "ゴースト", 200, 40, 80, 40, 80, 40, splash)
  let waller = dt_mon("Wall", "ノーマル", 200, 40, 80, 40, 80, 40, wall)
  let frail = dt_mon("Frail", "ノーマル", 20, 40, 20, 40, 20, 40, splash)
  let lead_miss = dt_mon("Miss", "ドラゴン", 180, 120, 80, 40, 80, 80, miss)
  let lead = dt_mon("Lead", "ドラゴン", 180, 120, 80, 40, 80, 80, roar)
  let fighter = dt_mon("Fight", "かくとう", 180, 120, 80, 40, 80, 80, circle)
  let shouter = dt_mon("Shout", "ノーマル", 180, 40, 80, 40, 80, 80, whirl)
  let koer = dt_mon("KO", "ドラゴン", 180, 200, 80, 40, 80, 80, ko)
  let my_miss = dfs_four(lead_miss, ally, bench, bench)
  let my = dfs_four(lead, ally, bench, bench)
  let opp_live = dfs_four(foe, foe, bench, bench)
  let (_, missed) = de_open(
    my_miss, opp_live, dfs_codes(), dfs_codes(),
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(missed.pos[2], 0)
  let opp_wall = dfs_four(waller, foe, bench, bench)
  let (_, blocked) = de_open(
    my, opp_wall, dfs_codes(), [[7], [0], [0], [0]],
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(blocked.pos[2], 0)
  let opp_fairy = dfs_four(fairy, foe, bench, bench)
  let (_, immune) = de_open(
    my, opp_fairy, dfs_codes(), dfs_codes(),
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(immune.pos[2], 0)
  let my_fight = dfs_four(fighter, ally, bench, bench)
  let opp_ghost = dfs_four(ghost, foe, bench, bench)
  let (_, fight_immune) = de_open(
    my_fight, opp_ghost, dfs_codes(), dfs_codes(),
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(fight_immune.pos[2], 0)
  let my_roar = dfs_four(shouter, ally, bench, bench)
  let (_, roar_ghost) = de_open(
    my_roar, opp_ghost, dfs_codes(), dfs_codes(),
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(roar_ghost.pos[2], 0)
  let my_ko = dfs_four(koer, ally, bench, bench)
  let opp_frail = dfs_four(frail, foe, bench, bench)
  let (_, fainted) = de_open(
    my_ko, opp_frail, dfs_codes(), dfs_codes(),
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(fainted.opp_hp[0], 0)
  assert_eq(fainted.pos[2], 0)
  let opp_none = dfs_four(foe, foe, dst_dead(), dst_dead())
  let (_, none) = de_open(
    my, opp_none, dfs_codes(), dfs_codes(),
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(none.pos[2], 0)
  assert_true(none.opp_hp[0] < 200)
  crit_override(None)
}

///|
test "ダブル強制交代: もう一方の相手スロットにいる控えは出さない" {
  crit_override(Some(false))
  let whirl = mk_move("ふきとばし", "ノーマル", @model.Status, 0, priority=-6, accuracy=101)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let lead = dt_mon("Lead", "ノーマル", 180, 40, 80, 40, 80, 80, whirl)
  let ally = dt_mon("Ally", "ノーマル", 180, 40, 80, 40, 80, 30, splash)
  let bench = dt_mon("Bench", "ノーマル", 180, 40, 80, 40, 80, 20, splash)
  let foe = dt_mon("Foe", "ノーマル", 180, 40, 80, 40, 80, 50, splash)
  let my = dfs_four(lead, ally, bench, bench)
  let opp = dfs_four(foe, bench, dst_dead(), dst_dead())
  let (_, field) = de_open(
    my, opp, dfs_codes(), dfs_codes(),
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(field.pos[2], 0)
  assert_eq(field.pos[3], 1)
  crit_override(None)
}

///|
test "ダブル強制交代: 入場でランクが戻る" {
  crit_override(Some(false))
  let whirl = mk_move("ふきとばし", "ノーマル", @model.Status, 0, priority=-6, accuracy=101)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let lead = dt_mon("Lead", "ノーマル", 180, 40, 80, 40, 80, 80, whirl)
  let ally = dt_mon("Ally", "ノーマル", 180, 40, 80, 40, 80, 30, splash)
  let bench = dt_mon("Bench", "ノーマル", 180, 40, 80, 40, 80, 20, splash)
  let foe = dt_mon("Foe", "ノーマル", 180, 40, 80, 40, 80, 50, splash)
  let my = dfs_four(lead, ally, bench, dst_dead())
  let opp = dfs_four(foe, foe, bench, dst_dead())
  let state = fresh_field(my, opp)
  state.ranks[2 * 7] = 2
  apply_double_forced_switch(state, @doubles.FoeLeft, 2, my, opp)
  assert_eq(state.pos[2], 2)
  assert_eq(state.ranks[2 * 7], 0)
  crit_override(None)
}

///|
test "ダブル強制交代: ロールアウトも命中後に控えへ出す" {
  crit_override(Some(false))
  let whirl = mk_move("ふきとばし", "ノーマル", @model.Status, 0, priority=-6, accuracy=101)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let lead = dt_mon("Lead", "ノーマル", 180, 40, 80, 40, 80, 80, whirl)
  let ally = dt_mon("Ally", "ノーマル", 180, 40, 80, 40, 80, 30, splash)
  let bench = dt_mon("Bench", "ノーマル", 180, 40, 80, 40, 80, 20, splash)
  let foe = dt_mon("Foe", "ノーマル", 180, 40, 80, 40, 80, 50, splash)
  let my = dfs_four(lead, ally, bench, dst_dead())
  let opp = dfs_four(foe, foe, bench, dst_dead())
  let state = fresh_field(my, opp)
  let actor : DoubleActor = {
    is_me: true,
    squad: 0,
    slot: @doubles.MyLeft,
    move_idx: 0,
    target_code: 0,
    chosen: Some(@doubles.FoeLeft),
    priority: -6,
    speed: 80,
    pivot_squad: -1,
  }
  resolve_actor_sampled(new_double_eval(), state, actor, seeded_rng(1), my, opp)
  assert_eq(state.pos[2], 2)
  crit_override(None)
}

///|
test "ダブル強制交代: 強制交代された側はそのターンの残り行動を出さない" {
  crit_override(Some(false))
  let roar = mk_move("ドラゴンテール", "ドラゴン", @model.Physical, 60, priority=-6, accuracy=101)
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 80, priority=-6, accuracy=101)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let lead = dt_mon("Lead", "ドラゴン", 180, 80, 80, 40, 80, 200, roar)
  let ally = dt_mon("Ally", "ノーマル", 180, 40, 80, 40, 80, 30, splash)
  let bench = dt_mon("Bench", "ノーマル", 180, 40, 80, 40, 80, 20, splash)
  let foe = dt_mon("Foe", "ノーマル", 180, 200, 80, 40, 80, 10, hit)
  let foe_ally = dt_mon("FoeAlly", "ノーマル", 180, 40, 80, 40, 80, 40, splash)
  let my = dfs_four(lead, ally, bench, bench)
  let opp = dfs_four(foe, foe_ally, bench, dst_dead())
  let (_, field) = de_open(
    my, opp, dfs_codes(), dfs_codes(),
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    Some(@doubles.Use(0)),
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    Some(@doubles.Use(0)),
  )
  assert_eq(field.pos[2], 2)
  assert_eq(field.my_hp[0], 180)
  crit_override(None)
}
