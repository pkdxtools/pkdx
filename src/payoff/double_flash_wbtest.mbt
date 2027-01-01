///|
/// ダブルのもらいび。引き寄せず、特攻も上げない。生存中のほのおで状態が付き、
/// そのスロットのほのお技だけ 1.5 倍。交代で消える。`flash_live = 0` は判定しない。

///|
fn dff_fire() -> @model.Move {
  mk_move("かえんほうしゃ", "ほのお", @model.Special, 90)
}

///|
fn dff_holder(spe : Int, mv : @model.Move) -> Combatant {
  de_mon("FF", "ノーマル", 220, 40, 80, 140, 80, spe, mv, ability="もらいび")
}

///|
fn dff_lit_mean(holder : Combatant, foe : Combatant, mv : @model.Move) -> Int {
  double_move_mean(attacker_for_flash_fire(holder, mv, @model.Weather::None, true), foe, mv)
}

///|
fn dff_unlit_mean(holder : Combatant, foe : Combatant, mv : @model.Move) -> Int {
  double_move_mean(
    attacker_for_flash_fire(holder, mv, @model.Weather::None, false), foe, mv,
  )
}

///|
test "flash_live はもらいびがいるときだけ 1" {
  let splash = de_splash()
  let plain = de_mon("P", "ノーマル", 100, 40, 40, 40, 40, 40, splash)
  let holder = dff_holder(40, splash)
  assert_true(fresh_field(de_four(plain, plain, plain, plain), dg_side(plain)).flash_live == 0)
  assert_true(fresh_field(de_four(holder, plain, plain, plain), dg_side(plain)).flash_live == 1)
  let mega = {
    ..plain,
    mega_form: Some(dm_form(40, 40, 40, 40, 40, "ノーマル", "もらいび")),
  }
  assert_true(fresh_field(de_four(mega, plain, plain, plain), dg_side(plain)).flash_live == 1)
  assert_true(fresh_field(de_four(plain, plain, plain, plain), dg_side(plain)).flash == 0)
}

///|
test "もらいび: ほのおを無効にして状態にする。特攻は上がらない" {
  let fire = dff_fire()
  let holder = dff_holder(20, de_splash())
  let foe = de_mon("Foe", "くさ", 200, 40, 80, 150, 80, 90, fire)
  let field = drd_turn(holder, dg_dead(), foe, @doubles.MyLeft, 0, None, None)
  assert_true(double_move_mean(foe, holder, fire) == 0)
  assert_true(field.my_hp[0] == 220)
  assert_true(field.opp_hp[0] == 200)
  assert_true(flag_at(field.flash, 0) == 1)
  assert_true(field_rank(field, 0, 2) == 0)
}

///|
test "もらいび: 範囲のほのおは寄せず、当たった所持者だけ状態になる" {
  crit_override(Some(false))
  let burst = mk_move("ふんか", "ほのお", @model.Special, 150)
  let holder = dff_holder(20, de_splash())
  let ally = de_mon("Ally", "ノーマル", 240, 40, 90, 40, 90, 20, de_splash())
  let foe = de_mon("Foe", "ノーマル", 200, 40, 80, 120, 80, 80, burst)
  let field = de_field(
    de_four(ally, holder, dg_dead(), dg_dead()),
    dg_side(foe),
    [[7], [7], [7], [7]],
    dg_targets([4]),
    None,
    None,
    Some(@doubles.Use(0)),
    None,
  )
  let on_ally = double_move_mean(foe, ally, burst)
  assert_true(on_ally > 0)
  assert_true(field.my_hp[0] == 240 - on_ally)
  assert_true(field.my_hp[1] == 220)
  assert_true(flag_at(field.flash, 0) == 0)
  assert_true(flag_at(field.flash, 1) == 1)
  assert_true(field_rank(field, 1, 2) == 0)
  crit_override(None)
}

///|
test "もらいび: 外れのほのおでも状態になる" {
  let fire = mk_move("かえんほうしゃ", "ほのお", @model.Special, 90, accuracy=0)
  let holder = dff_holder(20, de_splash())
  let foe = de_mon("Foe", "くさ", 200, 40, 80, 150, 80, 90, fire)
  let field = drd_turn(holder, dg_dead(), foe, @doubles.MyLeft, 0, None, None)
  assert_true(field.my_hp[0] == 220)
  assert_true(flag_at(field.flash, 0) == 1)
}

///|
test "もらいび: おにびはやけどさせず状態にする" {
  let wisp = mk_move(
    "おにび",
    "ほのお",
    @model.Status,
    0,
    accuracy=85,
    status_effect=Some((@model.BurnKind, 100)),
  )
  let holder = dff_holder(20, de_splash())
  let foe = de_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 90, wisp)
  let field = drd_turn(holder, dg_dead(), foe, @doubles.MyLeft, 0, None, None)
  assert_true(status_at(field, @doubles.MyLeft) == @model.None)
  assert_true(flag_at(field.flash, 0) == 1)
  assert_true(field_rank(field, 0, 2) == 0)
}

///|
test "もらいび: にほんばれは吸収せず天候を張る" {
  let sun = mk_move(
    "にほんばれ",
    "ほのお",
    @model.Status,
    0,
    weather_set=Some(@model.Weather::Sun),
  )
  let holder = dff_holder(20, de_splash())
  let foe = de_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 90, sun)
  let field = drd_turn(holder, dg_dead(), foe, @doubles.MyLeft, 0, None, None)
  assert_true(field.weather == @model.Weather::Sun)
  assert_true(flag_at(field.flash, 0) == 0)
}

///|
test "もらいび: 瀕死は状態にしない" {
  let fire = dff_fire()
  let holder = dff_holder(20, de_splash())
  let foe = de_mon("Foe", "くさ", 200, 40, 80, 150, 80, 90, fire)
  let field = drd_open(
    de_four(holder, dg_dead(), dg_dead(), dg_dead()),
    dg_side(foe),
    [[7], [7], [7], [7]],
    dg_targets([0]),
    None,
    None,
    Some(@doubles.Use(0)),
    None,
    fn(s) { s.my_hp[0] = 0 },
  )
  assert_true(field.my_hp[0] == 0)
  assert_true(flag_at(field.flash, 0) == 0)
}

///|
test "もらいび: かたやぶりはダメージを通し、状態にしない" {
  crit_override(Some(false))
  let fire = dff_fire()
  let holder = dff_holder(20, de_splash())
  let foe = de_mon(
    "Foe", "くさ", 200, 40, 80, 150, 80, 90, fire, ability="かたやぶり",
  )
  let field = drd_turn(holder, dg_dead(), foe, @doubles.MyLeft, 0, None, None)
  let seen = { ..holder, ability: "" }
  let dmg = double_move_mean(foe, seen, fire)
  assert_true(dmg > 0)
  assert_true(field.my_hp[0] == 220 - dmg)
  assert_true(flag_at(field.flash, 0) == 0)
  assert_true(field_rank(field, 0, 2) == 0)
  crit_override(None)
}

///|
test "もらいび: 先に吸収した後攻のほのおだけ 1.5 倍" {
  crit_override(Some(false))
  let fire = dff_fire()
  let grass = de_mon("Grass", "くさ", 400, 40, 80, 40, 80, 100, fire)
  let slow = dff_holder(20, fire)
  let fast = dff_holder(180, fire)
  let lit = dff_lit_mean(slow, grass, fire)
  let unlit = dff_unlit_mean(fast, grass, fire)
  assert_true(lit > unlit)
  let after_slow = de_field(
    de_four(slow, dg_dead(), dg_dead(), dg_dead()),
    dg_side(grass),
    dg_targets([0]),
    dg_targets([0]),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  assert_true(after_slow.my_hp[0] == 220)
  assert_true(flag_at(after_slow.flash, 0) == 1)
  assert_true(after_slow.opp_hp[0] == 400 - lit)
  let after_fast = de_field(
    de_four(fast, dg_dead(), dg_dead(), dg_dead()),
    dg_side(grass),
    dg_targets([0]),
    dg_targets([0]),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  assert_true(after_fast.opp_hp[0] == 400 - unlit)
  assert_true(flag_at(after_fast.flash, 0) == 1)
  crit_override(None)
}

///|
test "もらいび: たいあたりは状態が付いてもダメージが変わらない" {
  let tackle = mk_move("たいあたり", "ノーマル", @model.Physical, 40)
  let holder = dff_holder(40, tackle)
  let foe = de_mon("Foe", "ノーマル", 300, 40, 80, 40, 80, 40, de_splash())
  let state = fresh_field(de_four(holder, dg_dead(), dg_dead(), dg_dead()), dg_side(foe))
  let cache = new_double_eval()
  let off = parts_for(cache, state, holder, foe, tackle, 0, 0, false, atk_slot=0).dmg
  state.flash = with_flag(state.flash, 0, true)
  let on = parts_for(cache, state, holder, foe, tackle, 0, 0, false, atk_slot=0).dmg
  assert_true(off == on)
  assert_true(off == double_move_mean(holder, foe, tackle))
}

///|
test "もらいび: 炎の平均キャッシュは発動と未発動が混ざらない" {
  let fire = dff_fire()
  let holder = dff_holder(40, fire)
  let foe = de_mon("Foe", "くさ", 400, 40, 80, 40, 80, 40, de_splash())
  let state = fresh_field(de_four(holder, dg_dead(), dg_dead(), dg_dead()), dg_side(foe))
  let cache = new_double_eval()
  let off = parts_for(cache, state, holder, foe, fire, 0, 0, false, atk_slot=0).dmg
  state.flash = with_flag(0, 0, true)
  let on = parts_for(cache, state, holder, foe, fire, 0, 0, false, atk_slot=0).dmg
  assert_true(on > off)
  assert_true(off == dff_unlit_mean(holder, foe, fire))
  assert_true(on == dff_lit_mean(holder, foe, fire))
  let cache2 = new_double_eval()
  let on2 = parts_for(cache2, state, holder, foe, fire, 0, 0, false, atk_slot=0).dmg
  state.flash = 0
  let off2 = parts_for(cache2, state, holder, foe, fire, 0, 0, false, atk_slot=0).dmg
  assert_true(on2 == on)
  assert_true(off2 == off)
}

///|
test "もらいびがいない平均はフラグを見ない" {
  let fire = dff_fire()
  let plain = de_mon("P", "ほのお", 200, 40, 80, 140, 80, 40, fire)
  let foe = de_mon("Foe", "くさ", 400, 40, 80, 40, 80, 40, de_splash())
  let state = fresh_field(de_four(plain, dg_dead(), dg_dead(), dg_dead()), dg_side(foe))
  assert_true(state.flash_live == 0)
  state.flash = with_flag(0, 0, true)
  let cache = new_double_eval()
  let dmg = parts_for(cache, state, plain, foe, fire, 0, 0, false, atk_slot=0).dmg
  assert_true(dmg == double_move_mean(plain, foe, fire))
}

///|
test "もらいび: 交代で消え、サイドチェンジでは体を追う" {
  let splash = de_splash()
  let holder = dff_holder(40, splash)
  let ally = de_mon("Ally", "ノーマル", 200, 40, 80, 40, 80, 40, splash)
  let state = fresh_field(
    de_four(holder, ally, dg_dead(), dg_dead()),
    dg_side(ally),
  )
  state.flash = with_flag(0, 0, true)
  let swapped = copy_field(state)
  assert_true(swap_allies(swapped, @doubles.MyLeft))
  assert_true(flag_at(swapped.flash, 0) == 0)
  assert_true(flag_at(swapped.flash, 1) == 1)
  let stayed = state_at(state, [0, 1, 0, 1])
  assert_true(flag_at(stayed.flash, 0) == 1)
  set_slot_squad(state, 0, 2)
  assert_true(flag_at(state.flash, 0) == 0)
  let left = state_at(stayed, [2, 1, 0, 1])
  assert_true(flag_at(left.flash, 0) == 0)
  assert_true(dp_key_of(stayed, 1).ff != dp_key_of(left, 1).ff)
}

///|
test "ロールアウト: 吸収で状態が付き、その後のほのおは 1.5 倍" {
  crit_override(Some(false))
  let fire = dff_fire()
  let holder = dff_holder(40, fire)
  let grass = de_mon("Grass", "くさ", 400, 40, 80, 40, 80, 80, fire)
  let my = de_four(holder, dg_dead(), dg_dead(), dg_dead())
  let opp = dg_side(grass)
  let state = fresh_field(my, opp)
  let cache = new_double_eval()
  let rng = seeded_rng(1UL)
  let foe_actor : DoubleActor = {
    is_me: false,
    squad: 0,
    slot: @doubles.FoeLeft,
    move_idx: 0,
    target_code: 0,
    chosen: None,
    priority: 0,
    speed: 0,
    pivot_squad: -1,
  }
  resolve_actor_sampled(cache, state, foe_actor, rng, my, opp)
  assert_true(state.my_hp[0] == 220)
  assert_true(flag_at(state.flash, 0) == 1)
  let before = state.opp_hp[0]
  let mine : DoubleActor = {
    is_me: true,
    squad: 0,
    slot: @doubles.MyLeft,
    move_idx: 0,
    target_code: 0,
    chosen: None,
    priority: 0,
    speed: 0,
    pivot_squad: -1,
  }
  resolve_actor_sampled(cache, state, mine, rng, my, opp)
  assert_true(before - state.opp_hp[0] == dff_lit_mean(holder, grass, fire))
  crit_override(None)
}
