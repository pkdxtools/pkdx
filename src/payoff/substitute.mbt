///|
fn is_substitute_move(name : String) -> Bool {
  name == "みがわり"
}

///|
fn is_sound_move(name : String) -> Bool {
  match name {
    "なきごえ" |
    "ほえる" |
    "うたう" |
    "ちょうおんぱ" |
    "いやなおと" |
    "いびき" |
    "ほろびのうた" |
    "いやしのすず" |
    "さわぐ" |
    "ハイパーボイス" |
    "きんぞくおん" |
    "くさぶえ" |
    "とおぼえ" |
    "むしのさざめき" |
    "おしゃべり" |
    "りんしょう" |
    "エコーボイス" |
    "いにしえのうた" |
    "バークアウト" |
    "おたけび" |
    "チャームボイス" |
    "すてゼリフ" |
    "ばくおんぱ" |
    "ないしょばなし" |
    "うたかたのアリア" |
    "スケイルノイズ" |
    "ソウルビート" |
    "オーバードライブ" |
    "ぶきみなじゅもん" |
    "フレアソング" |
    "ドラゴンエール" |
    "みわくのボイス" |
    "サイコノイズ" => true
    _ => false
  }
}

///|
fn substitute_cost(max_hp : Int) -> Int {
  max_hp / 4
}

///|
fn substitute_use_fails(hp : Int, max_hp : Int, sub_hp : Int) -> Bool {
  sub_hp > 0 || max_hp <= 1 || hp <= substitute_cost(max_hp)
}

///|
fn substitute_bypassed(attacker_ability : String, mv : @model.Move) -> Bool {
  @damage.is_wall_bypass_ability(attacker_ability) || is_sound_move(mv.name)
}

///|
fn substitute_blocks_hit(
  sub_hp : Int,
  attacker_ability : String,
  mv : @model.Move,
) -> Bool {
  sub_hp > 0 && !substitute_bypassed(attacker_ability, mv)
}

///|
fn has_foe_stat_effect(effects : Array[@model.StatEffect]) -> Bool {
  for e in effects {
    if e.target == 1 {
      return true
    }
  }
  false
}

///|
fn status_move_targets_foe(mv : @model.Move) -> Bool {
  if mv.category != @model.Status ||
    is_substitute_move(mv.name) ||
    is_protect_move(mv.name) ||
    is_screen_move(mv.name) ||
    is_hazard_setter(mv.name) ||
    mv.name == "おかたづけ" ||
    mv.name == "きりばらい" ||
    mv.name == "コートチェンジ" {
    return false
  }
  let has_field = match mv.field_set {
    Some(_) => true
    None => false
  }
  let has_weather = match mv.weather_set {
    Some(_) => true
    None => false
  }
  if has_field || has_weather {
    return false
  }
  let has_status = match mv.status_effect {
    Some(_) => true
    None => false
  }
  has_status || mv.name == "メロメロ" || mv.name == "やどりぎのタネ" ||
  has_foe_stat_effect(mv.stat_effects)
}

///|
fn substitute_blocks_status_hit(
  holder_sub : Int,
  attacker_ability : String,
  mv : @model.Move,
) -> Bool {
  substitute_blocks_hit(holder_sub, attacker_ability, mv) &&
  status_move_targets_foe(mv)
}

///|
fn substitute_blocks_status_move(
  holder_sub : Int,
  attacker_ability : String,
  mv : @model.Move,
) -> Bool {
  substitute_blocks_status_hit(holder_sub, attacker_ability, mv) ||
  (
    is_item_swap_move(mv.name) &&
    substitute_blocks_hit(holder_sub, attacker_ability, mv)
  )
}

///|
fn substitute_blocks_status(
  state : SwitchingGameState,
  attacker_is_me : Bool,
  attacker_ability : String,
  mv : @model.Move,
) -> Bool {
  let holder_sub = if attacker_is_me { state.opp_sub } else { state.my_sub }
  substitute_blocks_status_move(holder_sub, attacker_ability, mv)
}

///|
fn mc_substitute_use(
  hp_io : Array[Int],
  slot : Int,
  max_hp : Int,
  sub_io : Array[Int],
) -> Unit {
  if slot < 0 || slot >= hp_io.length() || sub_io.length() != 1 {
    return
  }
  if substitute_use_fails(hp_io[slot], max_hp, sub_io[0]) {
    return
  }
  let cost = substitute_cost(max_hp)
  hp_io[slot] = hp_io[slot] - cost
  sub_io[0] = cost
}

///|
fn with_side_sub(
  state : SwitchingGameState,
  holder_is_me : Bool,
  sub_hp : Int,
) -> SwitchingGameState {
  if holder_is_me {
    { ..state, my_sub: sub_hp }
  } else {
    { ..state, opp_sub: sub_hp }
  }
}

///|
fn sub_after_pivot(sub_hp : Int, baton : Bool) -> Int {
  if baton {
    sub_hp
  } else {
    0
  }
}

///|
fn sub_after_switch(sub_hp : Int, action : ActionKind) -> Int {
  match action {
    Switch(_) => 0
    _ => sub_hp
  }
}

///|
fn substitute_hit_damage(total : Int, hits : Int, index : Int) -> Int {
  let per = total / hits
  if index == hits - 1 {
    total - per * (hits - 1)
  } else {
    per
  }
}

///|
fn substitute_absorb(
  sub_hp : Int,
  total : Int,
  hits : Int,
) -> (Int, Int, Int, Int) {
  let mut remaining = sub_hp
  let mut absorbed = 0
  let mut i = 0
  while i < hits && remaining > 0 {
    let d = substitute_hit_damage(total, hits, i)
    let take = if d < remaining {
      d
    } else {
      remaining
    }
    absorbed = absorbed + take
    remaining = remaining - take
    i = i + 1
  }
  let mut leftover = 0
  for j = i; j < hits; j = j + 1 {
    leftover = leftover + substitute_hit_damage(total, hits, j)
  }
  (remaining, absorbed, leftover, hits - i)
}

///|
fn self_only_move(mv : @model.Move) -> @model.Move {
  let kept : Array[@model.StatEffect] = []
  for e in mv.stat_effects {
    if e.target == 0 {
      kept.push(e)
    }
  }
  { ..mv, stat_effects: kept }
}

///|
fn substitute_use_outcomes(
  state : SwitchingGameState,
  is_me : Bool,
  slot : Int,
  team : Array[Combatant],
  mv : @model.Move,
) -> Array[(Double, SwitchingGameState)] {
  let base = with_protean_on_use_state(state, is_me, slot, team, mv)
  let hp = if is_me { base.my_hps[slot] } else { base.opp_hps[slot] }
  let sub_hp = if is_me { base.my_sub } else { base.opp_sub }
  let max_hp = combatant_max_hp(team[slot])
  if substitute_use_fails(hp, max_hp, sub_hp) {
    return [(1.0, base)]
  }
  let cost = substitute_cost(max_hp)
  if is_me {
    let my_hps = base.my_hps.copy()
    my_hps[slot] = hp - cost
    [(1.0, { ..base, my_hps, my_sub: cost })]
  } else {
    let opp_hps = base.opp_hps.copy()
    opp_hps[slot] = hp - cost
    [(1.0, { ..base, opp_hps, opp_sub: cost })]
  }
}

///|
fn substitute_hit_leaves(
  state : SwitchingGameState,
  outcomes : Array[@model.DamageOutcome],
  attacker_is_me : Bool,
  attacker_active : Int,
  defender_active : Int,
  attacker_move : @model.Move,
  attacker_team : Array[Combatant],
  defender_team : Array[Combatant],
  pre_dmg_defender_hp : Int,
  extra_live : Int,
  pivot_bench : Int,
  my_team_base : Array[Combatant],
  opp_team_base : Array[Combatant],
) -> Array[(Double, SwitchingGameState)] {
  let holder_is_me = !attacker_is_me
  let sub_before = if holder_is_me { state.my_sub } else { state.opp_sub }
  let self_move = self_only_move(attacker_move)
  let leaves : Array[(Double, SwitchingGameState)] = []
  for outcome in outcomes {
    if outcome.hits_count <= 0 {
      let immune = apply_damage_variants_fanout(
        state,
        [outcome],
        attacker_is_me~,
        attacker_active~,
        defender_active~,
        attacker_move~,
        attacker_team~,
        defender_team~,
        pre_dmg_defender_hp~,
        extra_live=extra_live,
        pivot_bench=pivot_bench,
        my_team_base=my_team_base,
        opp_team_base=opp_team_base,
      )
      for leaf in immune {
        leaves.push(leaf)
      }
      continue
    }
    let (sub_after, absorbed, leftover, left_hits) = substitute_absorb(
      sub_before,
      outcome.mean_damage,
      outcome.hits_count,
    )
    let holder_state = with_side_sub(state, holder_is_me, sub_after)
    let self_state = with_post_hit_effects(
      holder_state,
      attacker_is_me,
      attacker_active,
      defender_active,
      attacker_team,
      defender_team,
      self_move,
      absorbed,
    )
    let recoil_state = with_max_hp_recoil(
      self_state,
      attacker_is_me,
      attacker_active,
      attacker_team,
      attacker_move,
      absorbed > 0,
    )
    if left_hits > 0 {
      let rest_outcome : @model.DamageOutcome = {
        probability: 1.0,
        mean_damage: leftover,
        hits_count: left_hits,
        hit_steps: [],
      }
      let rest = apply_damage_variants_fanout(
        recoil_state,
        [rest_outcome],
        attacker_is_me~,
        attacker_active~,
        defender_active~,
        attacker_move~,
        attacker_team~,
        defender_team~,
        pre_dmg_defender_hp~,
        extra_live=extra_live,
        pivot_bench=pivot_bench,
        my_team_base=my_team_base,
        opp_team_base=opp_team_base,
      )
      for (p, s) in rest {
        leaves.push((outcome.probability * p, s))
      }
    } else {
      let my_view = if attacker_is_me { attacker_team } else { defender_team }
      let opp_view = if attacker_is_me { defender_team } else { attacker_team }
      let my_base = if my_team_base.length() == 0 { my_view } else { my_team_base }
      let opp_base = if opp_team_base.length() == 0 { opp_view } else { opp_team_base }
      let pivoted = pivot_hit_leaves(
        [(outcome.probability, recoil_state)],
        attacker_is_me,
        attacker_active,
        pivot_bench,
        my_view,
        opp_view,
        my_base,
        opp_base,
        move_name=attacker_move.name,
        pre_state=Some(state),
      )
      for leaf in pivoted {
        leaves.push(leaf)
      }
    }
  }
  leaves
}
