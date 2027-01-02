///|
/// ダブルの段階 3 の刈り込みが見る技の効果。規則は `prune_slot_actions`。
///
/// 支配の比較は、相手に入るダメージと効果が多いほど使用者側に悪くないことを
/// 前提にする。その前提が特性や持ち物で裏返るとき（まけんき・かちき・
/// あまのじゃく・ミラーアーマーへの低下、あまのじゃくの使用者とものまねハーブの
/// 相手がいるときの自分の上昇、状態異常で得をする特性やからげんきを持つ相手、
/// 葉より前のふくつのこころへのひるみ）は、効果が同じでなければ落とさない。

///|
fn any_ability_in(mons : Array[Combatant], names : Array[String]) -> Bool {
  for mon in mons {
    for name in names {
      if mon.ability == name {
        return true
      }
    }
  }
  false
}

///|
fn any_knows(mons : Array[Combatant], name : String) -> Bool {
  for mon in mons {
    for mv in mon.moves {
      if mv.name == name {
        return true
      }
    }
  }
  false
}

///|
fn prune_contact(mv : @model.Move) -> Bool {
  @damage.is_contact_move(mv.name) || mv.name == "シェルアームズ"
}

///|
fn contact_costly(foes : Array[Combatant]) -> Bool {
  any_knows(foes, "ニードルガード") ||
  any_ability_in(foes, ["メロメロボディ"])
}

///|
/// 技のタイプで寄せや無効化をする特性が場にいれば、その特性名。いなければ "".
fn absorb_risk(
  view : Combatant,
  mv : @model.Move,
  foes : Array[Combatant],
  allies : Array[Combatant],
  weather : @model.Weather,
) -> String {
  if @damage.is_absorb_non_foe_target_move(mv.name) {
    return ""
  }
  let now = @damage.resolve_effective_move_type(mv, weather, view.ability)
  let calm = @damage.resolve_effective_move_type(
    mv,
    @model.Weather::None,
    view.ability,
  )
  let pairs = [
    ("でんき", "ひらいしん"),
    ("みず", "よびみず"),
    ("ほのお", "もらいび"),
  ]
  for pair in pairs {
    let (ty, ability) = pair
    if (now == ty || calm == ty) &&
      (any_ability_in(foes, [ability]) || any_ability_in(allies, [ability])) {
      return ability
    }
  }
  ""
}

///|
fn hits_other_mons(code : Int) -> Bool {
  !(code == 7 || code == 10 || code == 11 || code == 12)
}

///|
fn status_backfires(foes : Array[Combatant]) -> Bool {
  any_ability_in(foes, [
    "こんじょう", "ポイズンヒール", "ふしぎなうろこ", "どくぼうそう",
    "ねつぼうそう", "はやあし", "シンクロ",
  ]) ||
  any_knows(foes, "からげんき")
}

///|
fn drop_backfires(foes : Array[Combatant]) -> Bool {
  any_ability_in(foes, [
    "まけんき", "かちき", "あまのじゃく", "ミラーアーマー",
  ])
}

///|
fn boost_backfires(view : Combatant, foes : Array[Combatant]) -> Bool {
  if view.ability == "あまのじゃく" {
    return true
  }
  for mon in foes {
    if mon.item == "ものまねハーブ" {
      return true
    }
  }
  false
}

///|
/// 能力変化を (能力, 変化量, 対象, 百分率) で並べる。確定の `stat_effects` は 100。
fn stat_profile(mv : @model.Move) -> Array[(Int, Int, Int, Int)] {
  let out : Array[(Int, Int, Int, Int)] = []
  for e in mv.stat_effects {
    out.push((e.stat, e.delta, e.target, 100))
  }
  match chance_stat_spec(mv.name) {
    Some((chance, target, pairs)) =>
      for pair in pairs {
        let (stat, delta) = pair
        out.push((stat, delta, target, chance))
      }
    None => ()
  }
  out
}

///|
fn stat_extra_ok(
  e : (Int, Int, Int, Int),
  view : Combatant,
  foes : Array[Combatant],
) -> Bool {
  let (_, delta, target, _) = e
  if target == 1 {
    delta < 0 && !drop_backfires(foes)
  } else {
    delta > 0 && !boost_backfires(view, foes)
  }
}

///|
fn stats_cover(
  view : Combatant,
  keeper : @model.Move,
  dropped : @model.Move,
  foes : Array[Combatant],
) -> Bool {
  let kp = stat_profile(keeper)
  let dp = stat_profile(dropped)
  for d in dp {
    let (ds, dd, dt, dc) = d
    let mut found = false
    for k in kp {
      let (ks, kd, kt, kc) = k
      if ks == ds && kd == dd && kt == dt && kc >= dc {
        found = true
      }
    }
    if !found {
      return false
    }
  }
  for k in kp {
    let (ks, kd, kt, kc) = k
    let mut same = false
    for d in dp {
      let (ds, dd, dt, dc) = d
      if ks == ds && kd == dd && kt == dt && kc == dc {
        same = true
      }
    }
    if !same && !stat_extra_ok(k, view, foes) {
      return false
    }
  }
  true
}

///|
fn status_cover(
  keeper : @model.Move,
  dropped : @model.Move,
  foes : Array[Combatant],
) -> Bool {
  if !secondary_covered_by(keeper, dropped) {
    false
  } else if same_status_effect(keeper, dropped) {
    true
  } else {
    !status_backfires(foes)
  }
}

///|
fn protect_code(v : ProtectVs) -> Int {
  match v {
    PvBlock => 0
    PvBreak => 1
    PvThrough => 2
    PvQuarter => 3
  }
}

///|
fn fail_gate(name : String) -> String {
  if name == "ねこだまし" ||
    name == "であいがしら" ||
    name == "はやてがえし" {
    name
  } else {
    ""
  }
}

///|
/// 変化技がモデルのターンで何かを変えるか。
fn status_move_acts(view : Combatant, mv : @model.Move) -> Bool {
  let inflicts = match mv.status_effect {
    Some((_, c)) => c > 0
    None => false
  }
  let (recoil_n, _) = recoil_parts(mv)
  let (drain_n, _) = drain_parts(mv)
  keeps_zero_damage_move(mv.name) ||
  is_double_pivot_move(mv.name) ||
  is_substitute_move(mv.name) ||
  is_focus_energy_move(mv.name) ||
  is_dragon_cheer_move(mv.name) ||
  mv.name == "テクスチャー" ||
  mv.name == "メロメロ" ||
  move_sets_board(mv) ||
  inflicts ||
  move_heals_self(mv) ||
  mv.stat_effects.length() > 0 ||
  mv.confusion_chance > 0 ||
  mv.flinch_chance > 0 ||
  chance_stat_spec(mv.name) is Some(_) ||
  move_binds(mv.name) ||
  recoil_n > 0 ||
  drain_n > 0 ||
  mc_move_thaws_user(view, mv)
}

///|
/// その行動がモデルの 1 ターンで何も変えないか。ダメージ技は今の生存相手で測る。
fn slot_move_inert(
  cache : DoubleEvalCache,
  view : Combatant,
  mv : @model.Move,
  code : Int,
  foes : Array[Combatant],
  allies : Array[Combatant],
  ranks : Array[Int],
  weather : @model.Weather,
  field : @model.Field,
  flash_lit : Int,
  crit_boost : Int,
  foe_poisoned : Array[Bool],
  foe_ranks : Array[Array[Int]],
  foe_screens? : Array[Int] = [],
  screen_live? : Bool = false,
) -> Bool {
  if is_screen_move(mv.name) || (screen_live && breaks_screens(mv.name)) {
    return false
  }
  if is_double_pivot_move(mv.name) || item_move_protected(mv.name) {
    return false
  }
  if mv.self_ko ||
    breaks_guard(mv.name) ||
    move_touches_hazards(mv.name) ||
    @damage.is_thaws_target_move(mv.name) ||
    mc_move_thaws_user(view, mv) {
    return false
  }
  if hits_other_mons(code) && absorb_risk(view, mv, foes, allies, weather) != "" {
    return false
  }
  if prune_contact(mv) && contact_costly(foes) {
    return false
  }
  if mv.category == @model.Status {
    return !status_move_acts(view, mv)
  }
  foe_only_code(code) &&
  max_vs(
    cache, view, mv, foes, ranks, weather~, field~, flash_lit~, crit_boost~,
    foe_poisoned~, foe_ranks~, foe_screens~,
  ) ==
  0
}

///|
/// 葉で、同じ優先度の「効果が無い」行動より使用者側に悪くならないダメージ技か。
/// 相手だけに当たり、自滅・反動・自分の能力低下が無く、相手の特性で
/// 裏返る効果も持たない。外れ・守られ・失敗は「効果が無い」と同じ。
fn leaf_beats_pass(
  view : Combatant,
  mv : @model.Move,
  code : Int,
  foes : Array[Combatant],
  allies : Array[Combatant],
  weather : @model.Weather,
) -> Bool {
  if !foe_only_code(code) || mv.category == @model.Status || mv.self_ko {
    return false
  }
  let (recoil_n, _) = recoil_parts(mv)
  let (drain_n, _) = drain_parts(mv)
  if recoil_n > 0 || (drain_n > 0 && any_ability_in(foes, ["ヘドロえき"])) {
    return false
  }
  if absorb_risk(view, mv, foes, allies, weather) != "" {
    return false
  }
  if (prune_contact(mv) && contact_costly(foes)) ||
    @damage.is_thaws_target_move(mv.name) {
    return false
  }
  let inflicts = match mv.status_effect {
    Some((_, c)) => c > 0
    None => false
  }
  if inflicts && status_backfires(foes) {
    return false
  }
  for e in stat_profile(mv) {
    if !stat_extra_ok(e, view, foes) {
      return false
    }
  }
  true
}

///|
/// `dropped` の効果を `keeper` がすべて持ち、`keeper` だけが持つ効果は
/// 使用者側に悪くならないか。ダメージと使用者 HP は別に比べる。
fn prune_effects_cover(
  view : Combatant,
  keeper : @model.Move,
  dropped : @model.Move,
  foes : Array[Combatant],
  allies : Array[Combatant],
  weather : @model.Weather,
  leaf : Bool,
  screen_live? : Bool = false,
) -> Bool {
  if screen_kind(keeper.name) != screen_kind(dropped.name) {
    return false
  }
  if is_parting_shot(dropped.name) != is_parting_shot(keeper.name) {
    return false
  }
  if is_baton_pass(dropped.name) != is_baton_pass(keeper.name) {
    return false
  }
  if is_double_pivot_move(dropped.name) && !is_double_pivot_move(keeper.name) {
    return false
  }
  if screen_live && breaks_screens(keeper.name) != breaks_screens(dropped.name) {
    return false
  }
  if !status_cover(keeper, dropped, foes) {
    return false
  }
  if dropped.flinch_chance > keeper.flinch_chance {
    return false
  }
  if keeper.flinch_chance != dropped.flinch_chance &&
    !leaf &&
    any_ability_in(foes, ["ふくつのこころ"]) {
    return false
  }
  if dropped.confusion_chance > keeper.confusion_chance {
    return false
  }
  if dropped.name == "メロメロ" && keeper.name != "メロメロ" {
    return false
  }
  if !stats_cover(view, keeper, dropped, foes) {
    return false
  }
  if move_binds(dropped.name) && !move_binds(keeper.name) {
    return false
  }
  let drop_layer = hazard_on_hit_kind(dropped.name)
  if drop_layer != 0 && hazard_on_hit_kind(keeper.name) != drop_layer {
    return false
  }
  if clears_user_hazards(dropped.name) != clears_user_hazards(keeper.name) &&
    (clears_user_hazards(dropped.name) || boost_backfires(view, foes)) {
    return false
  }
  if @damage.is_thaws_target_move(keeper.name) &&
    !@damage.is_thaws_target_move(dropped.name) {
    return false
  }
  if mc_move_thaws_user(view, dropped) && !mc_move_thaws_user(view, keeper) {
    return false
  }
  if prune_contact(keeper) && !prune_contact(dropped) && contact_costly(foes) {
    return false
  }
  if protect_code(protect_interaction(PROTECT_FULL, keeper, view.ability)) !=
    protect_code(protect_interaction(PROTECT_FULL, dropped, view.ability)) {
    return false
  }
  let keep_absorb = absorb_risk(view, keeper, foes, allies, weather)
  if keep_absorb != "" &&
    keep_absorb != absorb_risk(view, dropped, foes, allies, weather) {
    return false
  }
  let gate = fail_gate(keeper.name)
  gate == "" || gate == fail_gate(dropped.name)
}
