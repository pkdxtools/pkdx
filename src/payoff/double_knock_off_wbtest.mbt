///|
fn dko_knock(power : Int) -> @model.Move {
  mk_move("はたきおとす", "あく", @model.Physical, power)
}

///|
fn dko_splash() -> @model.Move {
  mk_move("はねる", "ノーマル", @model.Status, 0)
}

///|
fn dko_sub_move() -> @model.Move {
  mk_move("みがわり", "ノーマル", @model.Status, 0, accuracy=101)
}

///|
fn dko_bench() -> Combatant {
  dt_mon("Bench", "ノーマル", 200, 40, 80, 40, 80, 20, dko_splash())
}

///|
fn dko_attacker(ability : String) -> Combatant {
  { ..dt_mon("Atk", "ノーマル", 200, 120, 80, 80, 80, 100, dko_knock(65)), ability: ability }
}

///|
fn dko_foe(name : String, item : String, ability : String) -> Combatant {
  {
    ..dt_mon(name, "ノーマル", 200, 60, 80, 60, 80, 50, dko_splash()),
    item: item,
    ability: ability,
  }
}

///|
fn dko_species(name : String, global_no : String, item : String) -> Combatant {
  let base = dko_foe(name, item, "")
  { ..base, pokemon: { ..base.pokemon, global_no: global_no } }
}

///|
fn dko_side(lead : Combatant) -> Array[Combatant] {
  [lead, dko_bench(), dko_bench(), dko_bench()]
}

///|
fn dko_hit(
  state : DoubleFieldHp,
  my : Array[Combatant],
  opp : Array[Combatant],
  target : @doubles.DoubleSlot,
) -> Bool {
  apply_hit(
    new_double_eval(),
    state,
    dko_actor(true, 0, @doubles.MyLeft, 0, target),
    target,
    my,
    opp,
  )
}

///|
test "ダブルはたきおとす: 命中で持ち物を剥がし、以後どの読み手にも空として見える" {
  crit_override(Some(false))
  let my = dko_side(dko_attacker(""))
  let opp = dko_side(dko_foe("Foe", "たべのこし", ""))
  let state = fresh_field(my, opp)
  assert_eq(battle_mon(state, false, 0, my, opp).item, "たべのこし")
  let _ = dko_hit(state, my, opp, @doubles.FoeLeft)
  assert_true(item_used(state, false, 0))
  assert_eq(battle_mon(state, false, 0, my, opp).item, "")
  crit_override(None)
}

///|
test "ダブルはたきおとす: 剥がせる持ち物があるときだけ威力 1.5 倍（65 は 97 と同じ）" {
  crit_override(Some(false))
  let atk = dko_attacker("")
  let boosted = double_hit_parts(atk, dko_foe("F", "たべのこし", ""), dko_knock(65), 0, 0, false).dmg
  let plain = double_hit_parts(atk, dko_foe("F", "", ""), dko_knock(65), 0, 0, false).dmg
  let power97 = double_hit_parts(atk, dko_foe("F", "", ""), dko_knock(97), 0, 0, false).dmg
  assert_true(boosted > plain)
  assert_eq(boosted, power97)
  crit_override(None)
}

///|
test "ダブルはたきおとす: ねんちゃくの持ち主は剥がさないが 1.5 倍は掛かる" {
  crit_override(Some(false))
  let my = dko_side(dko_attacker(""))
  let opp = dko_side(dko_foe("Foe", "たべのこし", "ねんちゃく"))
  let state = fresh_field(my, opp)
  let atk = battle_mon(state, true, 0, my, opp)
  let def = battle_mon(state, false, 0, my, opp)
  let boosted = double_hit_parts(atk, def, dko_knock(65), 0, 0, false).dmg
  let power97 = double_hit_parts(
    atk,
    dko_foe("F", "", "ねんちゃく"),
    dko_knock(97),
    0,
    0,
    false,
  ).dmg
  assert_eq(boosted, power97)
  let _ = dko_hit(state, my, opp, @doubles.FoeLeft)
  assert_true(!item_used(state, false, 0))
  assert_eq(battle_mon(state, false, 0, my, opp).item, "たべのこし")
  crit_override(None)
}

///|
test "ダブルはたきおとす: かたやぶりの使用者はねんちゃくを無視して剥がす" {
  crit_override(Some(false))
  let my = dko_side({ ..dko_attacker(""), ability: "かたやぶり" })
  let opp = dko_side(dko_foe("Foe", "たべのこし", "ねんちゃく"))
  let state = fresh_field(my, opp)
  let _ = dko_hit(state, my, opp, @doubles.FoeLeft)
  assert_true(item_used(state, false, 0))
  crit_override(None)
}

///|
test "ダブルはたきおとす: 持ち主自身のメガストーンは剥がさず 1.5 倍も掛けない" {
  crit_override(Some(false))
  let atk = dko_attacker("")
  let own = dko_species("フシギバナ", "0003", "フシギバナイト")
  let own_none = dko_species("フシギバナ", "0003", "")
  let plain = double_hit_parts(atk, own_none, dko_knock(65), 0, 0, false).dmg
  assert_eq(double_hit_parts(atk, own, dko_knock(65), 0, 0, false).dmg, plain)
  let my = dko_side(atk)
  let opp = dko_side(own)
  let state = fresh_field(my, opp)
  let _ = dko_hit(state, my, opp, @doubles.FoeLeft)
  assert_true(!item_used(state, false, 0))
  assert_eq(battle_mon(state, false, 0, my, opp).item, "フシギバナイト")
  crit_override(None)
}

///|
test "ダブルはたきおとす: 種族の違う持ち主のメガストーンは剥がせて 1.5 倍も掛かる" {
  crit_override(Some(false))
  let atk = dko_attacker("")
  let foreign = dko_species("リザードン", "0006", "フシギバナイト")
  let power97 = double_hit_parts(
    atk,
    dko_species("リザードン", "0006", ""),
    dko_knock(97),
    0,
    0,
    false,
  ).dmg
  assert_eq(double_hit_parts(atk, foreign, dko_knock(65), 0, 0, false).dmg, power97)
  let my = dko_side(atk)
  let opp = dko_side(foreign)
  let state = fresh_field(my, opp)
  let _ = dko_hit(state, my, opp, @doubles.FoeLeft)
  assert_true(item_used(state, false, 0))
  crit_override(None)
}

///|
test "ダブルはたきおとす: 名前から引ける持ち主自身のメガストーンは剥がさない" {
  let my = dko_side(dko_attacker(""))
  let opp = dko_side(dko_species("フシギバナ", "0000", "フシギバナイト"))
  let state = fresh_field(my, opp)
  let _ = dko_hit(state, my, opp, @doubles.FoeLeft)
  assert_true(!item_used(state, false, 0))
}

///|
test "ダブルはたきおとす: みがわりが一撃を全部吸うときは剥がさず、身代わりは 1.5 倍で削られる" {
  crit_override(Some(false))
  let my = dko_side(dko_attacker(""))
  let sub_foe = dt_mon("SubFoe", "ノーマル", 200, 60, 80, 60, 80, 50, dko_sub_move())
  let opp = [dko_foe("Foe", "たべのこし", ""), sub_foe, dko_bench(), dko_bench()]
  let state = fresh_field(my, opp)
  let idx = slot_index(@doubles.FoeLeft)
  state.sub[idx] = 200
  let boosted = double_hit_parts(
    battle_mon(state, true, 0, my, opp),
    battle_mon(state, false, 0, my, opp),
    dko_knock(65),
    0,
    0,
    false,
  ).dmg
  let hp_before = state.opp_hp[0]
  let _ = dko_hit(state, my, opp, @doubles.FoeLeft)
  assert_true(!item_used(state, false, 0))
  assert_eq(state.sub[idx], 200 - boosted)
  assert_eq(state.opp_hp[0], hp_before)
  crit_override(None)
}

///|
test "ダブルはたきおとす: みがわりが割れても本体に届かない一撃では剥がさない" {
  crit_override(Some(false))
  let my = dko_side(dko_attacker(""))
  let sub_foe = dt_mon("SubFoe", "ノーマル", 200, 60, 80, 60, 80, 50, dko_sub_move())
  let opp = [dko_foe("Foe", "たべのこし", ""), sub_foe, dko_bench(), dko_bench()]
  let state = fresh_field(my, opp)
  let idx = slot_index(@doubles.FoeLeft)
  state.sub[idx] = 1
  let hp_before = state.opp_hp[0]
  let _ = dko_hit(state, my, opp, @doubles.FoeLeft)
  assert_true(!item_used(state, false, 0))
  assert_eq(state.sub[idx], 0)
  assert_eq(state.opp_hp[0], hp_before)
  crit_override(None)
}

///|
test "ダブルはたきおとす: 剥がした持ち物は交代で出て戻っても残る" {
  crit_override(Some(false))
  let my = dko_side(dko_attacker(""))
  let opp = dko_side(dko_foe("Foe", "たべのこし", ""))
  let state = fresh_field(my, opp)
  let _ = dko_hit(state, my, opp, @doubles.FoeLeft)
  let idx = slot_index(@doubles.FoeLeft)
  set_slot_squad(state, idx, 2)
  assert_true(item_used(state, false, 0))
  set_slot_squad(state, idx, 0)
  assert_true(item_used(state, false, 0))
  assert_eq(battle_mon(state, false, 0, my, opp).item, "")
  crit_override(None)
}

///|
test "ダブルはたきおとす: まもるに止められた一撃では剥がさない" {
  crit_override(Some(false))
  let my = dko_side(dko_attacker(""))
  let opp = dko_side(dko_foe("Foe", "たべのこし", ""))
  let state = fresh_field(my, opp)
  state.shield[slot_index(@doubles.FoeLeft)] = PROTECT_FULL
  let _ = dko_hit(state, my, opp, @doubles.FoeLeft)
  assert_true(!item_used(state, false, 0))
  crit_override(None)
}

///|
test "ダブルはたきおとす: 外れると剥がさず、命中率の分だけ剥がす" {
  crit_override(Some(false))
  let miss = mk_move("はたきおとす", "あく", @model.Physical, 65, accuracy=50)
  let atk = { ..dko_attacker(""), moves: [miss] }
  let my = dko_side(atk)
  let opp = dko_side(dko_foe("Foe", "たべのこし", ""))
  let state = fresh_field(my, opp)
  let finish = fn(s : DoubleFieldHp) -> Double {
    if item_used(s, false, 0) {
      1.0
    } else {
      0.0
    }
  }
  let p = eval_turn(
    new_double_eval(),
    state,
    [dko_actor(true, 0, @doubles.MyLeft, 0, @doubles.FoeLeft)],
    0,
    [],
    0,
    false,
    my,
    opp,
    finish,
  )
  assert_true(flch_close(p, 0.5))
  crit_override(None)
}

///|
test "ダブルはたきおとす: 無効（ゴーストへのノーマル）の一撃では剥がさない" {
  crit_override(Some(false))
  let normal_knock = mk_move("はたきおとす", "ノーマル", @model.Physical, 65)
  let atk = dt_mon("Atk", "ノーマル", 200, 120, 80, 80, 80, 100, normal_knock)
  let ghost = {
    ..dt_mon("Ghost", "ゴースト", 200, 60, 80, 60, 80, 50, dko_splash()),
    item: "たべのこし",
  }
  let my = dko_side(atk)
  let opp = dko_side(ghost)
  let state = fresh_field(my, opp)
  assert_true(!dko_hit(state, my, opp, @doubles.FoeLeft))
  assert_true(!item_used(state, false, 0))
  assert_eq(battle_mon(state, false, 0, my, opp).item, "たべのこし")
  crit_override(None)
}

///|
test "ダブルはたきおとす: 使用者が倒れていれば剥がさない" {
  let my = dko_side(dko_attacker(""))
  let opp = dko_side(dko_foe("Foe", "たべのこし", ""))
  let state = fresh_field(my, opp)
  state.my_hp[0] = 0
  double_knock_off_remove(
    state,
    @doubles.MyLeft,
    @doubles.FoeLeft,
    battle_mon(state, false, 0, my, opp),
    "",
  )
  assert_true(!item_used(state, false, 0))
}

///|
test "ダブルはたきおとす: 剥がした持ち物は速度の読みにも空として効く" {
  crit_override(Some(false))
  let scarf = dko_foe("Foe", "こだわりスカーフ", "")
  let my = dko_side(dko_attacker(""))
  let opp = dko_side(scarf)
  let state = fresh_field(my, opp)
  let before = pre_mega_speed(state, @doubles.FoeLeft, my, opp)
  let plain = pre_mega_speed(
    fresh_field(my, dko_side(dko_foe("Foe", "", ""))),
    @doubles.FoeLeft,
    my,
    dko_side(dko_foe("Foe", "", "")),
  )
  assert_true(before > plain)
  let _ = dko_hit(state, my, opp, @doubles.FoeLeft)
  assert_eq(pre_mega_speed(state, @doubles.FoeLeft, my, opp), plain)
  crit_override(None)
}

///|
test "ダブルはたきおとす: DP の一撃と MC の一撃は同じ剥がしと HP になる" {
  crit_override(Some(false))
  let my = dko_side(dko_attacker(""))
  let opp = dko_side(dko_foe("Foe", "たべのこし", ""))
  let dp_state = fresh_field(my, opp)
  let mc_state = fresh_field(my, opp)
  let actor = dko_actor(true, 0, @doubles.MyLeft, 0, @doubles.FoeLeft)
  let _ = apply_hit(new_double_eval(), dp_state, actor, @doubles.FoeLeft, my, opp)
  let (_, _) = rollout_land(
    new_double_eval(),
    mc_state,
    actor,
    @doubles.FoeLeft,
    seeded_rng(3UL),
    my,
    opp,
  )
  assert_eq(item_used(dp_state, false, 0), item_used(mc_state, false, 0))
  assert_true(item_used(mc_state, false, 0))
  assert_eq(dp_state.opp_hp[0], mc_state.opp_hp[0])
  crit_override(None)
}
