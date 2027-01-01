///|
/// ダブルのひるみと、技が持つ能力ランク変化。
///
/// ひるみ（`Move.flinch_chance`）はダメージ技の追加効果。先に動いた側の攻撃で、
/// まだ動いていない対象にだけ効く。範囲は対象ごとに独立で、
/// 連続技は `marginal_status_p`（`1-(1-p)^hits`）に潰す。
/// champout `55b49cd` の `WAZAINFO_SYN_157`（いわなだれ）は
/// "Has a 20% chance of making targets flinch." /
/// 「２０％の確率で相手をひるませる。」共有乱数とは書いていない。
/// 状態異常の範囲と同じく、Showdown `hitStepMoveHitEffects` の対象ごと抽選に合わせる。
/// ねこだましは `WAZAINFO_SYN_252`、はやてがえしは `WAZAINFO_SYN_918`、
/// であいがしらは `WAZAINFO_SYN_660`。判定はシングルの
/// `flinch_chance_vs_choice` / `fake_out_fails` / `first_impression_fails` /
/// `flinched_outcomes` / `flinch_blocked_by_ability` を使う。
/// ふくつのこころはひるみが行動を止めたときだけ素早さ +1。
/// ちからずくはひるみを外す。相手への確定能力低下 (対象 1) も追加効果として外す（`opp_drop_secondary_gated`、
/// シングルと同じ SSoT）。自分への能力変化は残す。
///
/// 能力変化は `stat_effects` の確定効果と、名前で判定する命中・回避変化。
/// `stat_effects` の段階は 0..4（攻撃・防御・特攻・特防・素早さ）。
/// 命中・回避は `apply_acc_eva_effects`（かげぶんしん、ちいさくなる、とぐろをまく、
/// あまいかおり、どろかけ、きりばらい）。範囲は当たった対象ごと。
/// `target` 0 は自分（命中した技につき 1 回）、1 は当たったスロット
/// （相手でも味方でも、そのスロット）。判定は `apply_stat_effects`。
/// フラワーベールの味方は `flower_veil_blocks`（かたやぶりは味方のベールを消さない）。
///
/// 確率が 1 未満のひるみは、状態異常と同じく `branch_secondary` のときだけ枝を分ける。
/// ひるみはターン内だけで、メモキーに入れない。
/// ねこだまし / であいがしら が先発か控えにいるときだけ fresh をキーに入れる。
/// どちらもいない入力は `effect_live` と `fresh_live` が 0 で、判定を足さない。
/// てんのめぐみは tokusei に無いので入れない。

///|
fn flag_weight(idx : Int) -> Int {
  if idx == 0 {
    1
  } else if idx == 1 {
    2
  } else if idx == 2 {
    4
  } else if idx == 3 {
    8
  } else {
    0
  }
}

///|
fn flag_at(bits : Int, idx : Int) -> Int {
  let w = flag_weight(idx)
  if w == 0 {
    0
  } else {
    (bits / w) % 2
  }
}

///|
fn with_flag(bits : Int, idx : Int, on : Bool) -> Int {
  let w = flag_weight(idx)
  if w == 0 {
    bits
  } else if on {
    if flag_at(bits, idx) == 1 { bits } else { bits + w }
  } else if flag_at(bits, idx) == 1 {
    bits - w
  } else {
    bits
  }
}

///|
fn note_effect_move(mv : @model.Move, effect : Int, fresh : Int) -> (Int, Int) {
  let e = if mv.flinch_chance > 0 ||
    mv.stat_effects.length() > 0 ||
    is_acc_eva_move(mv.name) {
    1
  } else {
    effect
  }
  let f = if mv.name == "ねこだまし" || mv.name == "であいがしら" {
    1
  } else {
    fresh
  }
  (e, f)
}

///|
fn roster_effect_flags(
  my : Array[Combatant],
  opp : Array[Combatant],
) -> (Int, Int) {
  let mut effect = 0
  let mut fresh = 0
  for mon in my {
    for mv in mon.moves {
      let (e, f) = note_effect_move(mv, effect, fresh)
      effect = e
      fresh = f
    }
  }
  for mon in opp {
    for mv in mon.moves {
      let (e, f) = note_effect_move(mv, effect, fresh)
      effect = e
      fresh = f
    }
  }
  (effect, fresh)
}

///|
fn mark_slot_fresh(state : DoubleFieldHp, idx : Int) -> Unit {
  if state.fresh_live != 0 {
    state.fresh = with_flag(state.fresh, idx, true)
  }
}

///|
fn consume_turn_fresh(state : DoubleFieldHp, actors : Array[DoubleActor]) -> Unit {
  if state.fresh_live == 0 {
    return
  }
  for a in actors {
    let i = slot_index(live_slot(state, a))
    state.fresh = with_flag(state.fresh, i, false)
  }
}

///|
fn user_fresh_of(state : DoubleFieldHp, actor : DoubleActor) -> Bool? {
  if state.fresh_live == 0 {
    None
  } else {
    Some(flag_at(state.fresh, slot_index(live_slot(state, actor))) == 1)
  }
}

///|
fn slot_acts_later(
  state : DoubleFieldHp,
  actors : Array[DoubleActor],
  actor_idx : Int,
  target : @doubles.DoubleSlot,
) -> Bool {
  let want = slot_index(target)
  let mut i = actor_idx + 1
  while i < actors.length() {
    if slot_index(live_slot(state, actors[i])) == want {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn move_chosen_on(
  state : DoubleFieldHp,
  actors : Array[DoubleActor],
  target : @doubles.DoubleSlot,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> @model.Move? {
  let want = slot_index(target)
  for a in actors {
    if slot_index(live_slot(state, a)) == want {
      return move_of_actor(a, my, opp)
    }
  }
  None
}

///|
fn has_effect_target(mv : @model.Move, target : Int) -> Bool {
  for e in mv.stat_effects {
    if e.target == target {
      return true
    }
  }
  false
}

///|
fn effects_for(mv : @model.Move, target : Int) -> Array[@model.StatEffect] {
  let xs : Array[@model.StatEffect] = []
  for e in mv.stat_effects {
    if e.target == target {
      xs.push(e)
    }
  }
  xs
}

///|
fn move_for_target(mv : @model.Move, target : Int) -> @model.Move {
  { ..mv, stat_effects: effects_for(mv, target) }
}

///|
fn apply_flinch_result(
  state : DoubleFieldHp,
  origin : @doubles.DoubleSlot,
  mon : Combatant,
  st : @model.StatusCondition,
  fire : Bool,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  set_status(state, origin, st)
  if !fire || !ability_flinch_speed_boost(mon.ability) {
    return
  }
  let i = slot_index(origin)
  let before = rank_before(state, i)
  let ranks = read_ranks(state, i)
  if ranks.length() > 4 {
    ranks[4] = clamp_rank_for(mon.ability, ranks[4] + 1)
    write_ranks(state, i, ranks)
  }
  settle_double_slot(state, i, before, my, opp)
}

///|
fn stop_for_flinch(
  cache : DoubleEvalCache,
  state : DoubleFieldHp,
  actors : Array[DoubleActor],
  actor_idx : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
  finish : (DoubleFieldHp) -> Double,
  branch_secondary : Bool,
) -> Double {
  let actor = actors[actor_idx]
  let origin = live_slot(state, actor)
  let mon = battle_mon(state, actor.is_me, actor.squad, my, opp)
  let thaws = match move_of_actor(actor, my, opp) {
    Some(mv) => mc_move_thaws_user(mon, mv)
    None => false
  }
  let outs = flinched_outcomes(status_at(state, origin), thaws)
  if outs.length() <= 1 {
    if outs.length() == 1 {
      let (_, st, fire) = outs[0]
      apply_flinch_result(state, origin, mon, st, fire, my, opp)
    }
    return turn_after(
      cache, state, actors, actor_idx + 1, my, opp, finish, branch_secondary,
    )
  }
  let mut acc = 0.0
  for o in outs {
    let (prob, st, fire) = o
    let branch = copy_field(state)
    apply_flinch_result(branch, origin, mon, st, fire, my, opp)
    acc = acc +
      prob *
      turn_after(
        cache, branch, actors, actor_idx + 1, my, opp, finish, branch_secondary,
      )
  }
  acc
}

///|
fn sample_flinch_stop(
  state : DoubleFieldHp,
  actor : DoubleActor,
  rng : @random.Rand,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  let origin = live_slot(state, actor)
  let mon = battle_mon(state, actor.is_me, actor.squad, my, opp)
  let thaws = match move_of_actor(actor, my, opp) {
    Some(mv) => mc_move_thaws_user(mon, mv)
    None => false
  }
  let outs = flinched_outcomes(status_at(state, origin), thaws)
  if outs.length() == 0 {
    return
  }
  let u = rollout_unit(rng)
  let mut acc = 0.0
  let mut st = status_at(state, origin)
  let mut fire = false
  let mut found = false
  for o in outs {
    let (prob, next_st, next_fire) = o
    if !found {
      acc = acc + prob
      if u < acc {
        st = next_st
        fire = next_fire
        found = true
      }
    }
  }
  if !found {
    let (_, last_st, last_fire) = outs[outs.length() - 1]
    st = last_st
    fire = last_fire
  }
  apply_flinch_result(state, origin, mon, st, fire, my, opp)
}

///|
fn double_move_fails(
  state : DoubleFieldHp,
  actors : Array[DoubleActor],
  actor_idx : Int,
  mv : @model.Move,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Bool {
  let actor = actors[actor_idx]
  if state.fresh_live != 0 {
    let fresh = user_fresh_of(state, actor)
    if fake_out_fails(mv, fresh) || first_impression_fails(mv, fresh) {
      return true
    }
  }
  if mv.name != "はやてがえし" {
    return false
  }
  match strike_with_draw(state, actor, my, opp) {
    All(slots) =>
      if slots.length() != 1 {
        true
      } else {
        let slot = slots[0]
        let foe = defender_of(state, slot, my, opp)
        upper_hand_fails(
          mv,
          move_chosen_on(state, actors, slot, my, opp),
          foe_ability=foe.ability,
          foe_hp=hp_at(state, slot),
          foe_max_hp=combatant_max_hp(foe),
        )
      }
    _ => true
  }
}

///|
fn apply_self_stats(
  state : DoubleFieldHp,
  actor : DoubleActor,
  dealt : Int,
  landed : Bool,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  if !landed {
    return
  }
  match move_of_actor(actor, my, opp) {
    None => ()
    Some(mv) => {
      if !has_effect_target(mv, 0) && !is_self_acc_eva_move(mv.name) {
        return
      }
      if mv.power > 0 && dealt <= 0 {
        return
      }
      let origin = live_slot(state, actor)
      if hp_at(state, origin) <= 0 {
        return
      }
      let idx = slot_index(origin)
      let before = rank_before(state, idx)
      let mon = battle_mon(state, actor.is_me, actor.squad, my, opp)
      let ranks = read_ranks(state, idx)
      let dummy = Array::make(RANK_LEN, 0)
      if has_effect_target(mv, 0) {
        apply_stat_effects(
          ranks,
          dummy,
          false,
          move_for_target(mv, 0),
          attacker_ability=mon.ability,
          defender_ability="",
        )
      }
      if is_self_acc_eva_move(mv.name) {
        apply_acc_eva_effects(
          ranks, dummy, false, mv, mon.ability, "", 0,
        )
      }
      write_ranks(state, idx, ranks)
      settle_double_slot(state, idx, before, my, opp)
    }
  }
}

///|
fn apply_struck_stats(
  state : DoubleFieldHp,
  actor : DoubleActor,
  target : @doubles.DoubleSlot,
  mv : @model.Move,
  atk : Combatant,
  def : Combatant,
  lost : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  if !has_effect_target(mv, 1) {
    return
  }
  if mv.power > 0 && lost <= 0 {
    return
  }
  if hp_at(state, target) <= 0 {
    return
  }
  let idx = slot_index(target)
  let before = rank_before(state, idx)
  let seen = defender_for_mold_breaker(atk, def)
  // 相手への確定能力低下は追加効果: ちからずく / りんぷん / HP 減少なしで落とす (DP / MC と同じ SSoT)。
  let opp_mv = opp_drop_secondary_gated(mv, lost, atk.ability, seen.ability)
  if !has_effect_target(opp_mv, 1) {
    return
  }
  if flower_veil_blocks(state, idx, seen, my, opp) {
    return
  }
  let self_ranks = read_ranks(state, slot_index(live_slot(state, actor)))
  let opp_ranks = read_ranks(state, idx)
  apply_stat_effects(
    self_ranks,
    opp_ranks,
    true,
    move_for_target(opp_mv, 1),
    attacker_ability=atk.ability,
    defender_ability=seen.ability,
    defender_type1=seen.pokemon.type1,
    defender_type2=seen.pokemon.type2,
  )
  write_ranks(state, idx, opp_ranks)
  settle_double_slot(state, idx, before, my, opp)
}

///|
/// 当たった対象への確定の命中・回避変化。範囲は対象ごと。
fn apply_double_acc_eva_struck(
  state : DoubleFieldHp,
  target : @doubles.DoubleSlot,
  mv : @model.Move,
  atk : Combatant,
  def : Combatant,
  lost : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  if mv.name != "あまいかおり" && mv.name != "どろかけ" && mv.name != "きりばらい" {
    return
  }
  if hp_at(state, target) <= 0 {
    return
  }
  let idx = slot_index(target)
  let seen = defender_for_mold_breaker(atk, def)
  if flower_veil_blocks(state, idx, seen, my, opp) {
    return
  }
  let before = rank_before(state, idx)
  let dummy = Array::make(RANK_LEN, 0)
  let opp_ranks = read_ranks(state, idx)
  apply_acc_eva_effects(
    dummy,
    opp_ranks,
    true,
    mv,
    atk.ability,
    seen.ability,
    lost,
    defender_type1=seen.pokemon.type1,
    defender_type2=seen.pokemon.type2,
  )
  write_ranks(state, idx, opp_ranks)
  settle_double_slot(state, idx, before, my, opp)
}

///|
fn flinch_p_now(
  cache : DoubleEvalCache,
  state : DoubleFieldHp,
  actors : Array[DoubleActor],
  actor_idx : Int,
  target : @doubles.DoubleSlot,
  mv : @model.Move,
  atk : Combatant,
  def : Combatant,
  lost : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Double {
  if mv.power <= 0 || mv.flinch_chance <= 0 || lost <= 0 {
    return 0.0
  }
  if hp_at(state, target) <= 0 {
    return 0.0
  }
  if !slot_acts_later(state, actors, actor_idx, target) {
    return 0.0
  }
  if ability_strips_secondaries(atk.ability) {
    return 0.0
  }
  let seen = defender_ability_for_move(atk.ability, def.ability)
  if flinch_blocked_by_ability(seen, mv) {
    return 0.0
  }
  let actor = actors[actor_idx]
  let chance = flinch_chance_vs_choice(
    mv,
    user_fresh_of(state, actor),
    move_chosen_on(state, actors, target, my, opp),
    foe_ability=def.ability,
    foe_hp=hp_at(state, target),
    foe_max_hp=combatant_max_hp(def),
  )
  if chance <= 0 {
    return 0.0
  }
  if chance >= 100 {
    return 1.0
  }
  let origin = live_slot(state, actor)
  let boosted = if hand_boosted(state, origin) {
    helping_hand_move(mv)
  } else {
    mv
  }
  let stage = stage_for_move(boosted, read_ranks(state, slot_index(origin)))
  let def_stage = def_stage_for_move(boosted, atk, def, read_ranks(state, slot_index(target)))
  let burned = is_burned(status_at(state, origin))
  let p = parts_for(
    cache, state, atk, def, boosted, stage, def_stage, burned,
    atk_slot=slot_index(origin),
    wall=hit_wall(state, origin, target, boosted, atk.ability),
  ).flinch_p
  if p <= 0.0 {
    0.0
  } else if p >= 1.0 {
    1.0
  } else {
    p
  }
}

///|
fn branch_flinch(
  cache : DoubleEvalCache,
  state : DoubleFieldHp,
  actors : Array[DoubleActor],
  actor_idx : Int,
  pending : Array[@doubles.DoubleSlot],
  hit_idx : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
  finish : (DoubleFieldHp) -> Double,
  branch_secondary : Bool,
  dealt : Int,
  landed : Bool,
  target : @doubles.DoubleSlot,
  mv : @model.Move,
  atk : Combatant,
  def : Combatant,
  lost : Int,
  connected : Bool,
) -> Double {
  let cont = fn(s : DoubleFieldHp) -> Double {
    continue_after_double_force(
      cache, s, actors, actor_idx, pending, hit_idx, my, opp, finish,
      branch_secondary, dealt, landed, target, connected,
    )
  }
  let p = flinch_p_now(
    cache, state, actors, actor_idx, target, mv, atk, def, lost, my, opp,
  )
  if p <= 0.0 {
    return cont(state)
  }
  let bit = slot_index(target)
  if p >= 1.0 {
    state.flinched = with_flag(state.flinched, bit, true)
    return cont(state)
  }
  if !branch_secondary {
    return cont(state)
  }
  let yes = copy_field(state)
  yes.flinched = with_flag(yes.flinched, bit, true)
  p * cont(yes) + (1.0 - p) * cont(state)
}

///|
fn land_with_effects(
  cache : DoubleEvalCache,
  state : DoubleFieldHp,
  actors : Array[DoubleActor],
  actor_idx : Int,
  pending : Array[@doubles.DoubleSlot],
  hit_idx : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
  finish : (DoubleFieldHp) -> Double,
  branch_secondary : Bool,
  dealt : Int,
  landed : Bool,
  target : @doubles.DoubleSlot,
  mv : @model.Move,
  atk : Combatant,
  def : Combatant,
  lost : Int,
  connected : Bool,
) -> Double {
  let go0 = fn(s : DoubleFieldHp) -> Double {
    let proceed = fn(t : DoubleFieldHp) -> Double {
      apply_struck_stats(t, actors[actor_idx], target, mv, atk, def, lost, my, opp)
      apply_double_acc_eva_struck(
        t, target, mv, atk, def, lost, my, opp,
      )
      branch_flinch(
        cache, t, actors, actor_idx, pending, hit_idx, my, opp, finish,
        branch_secondary, dealt, landed, target, mv, atk, def, lost, connected,
      )
    }
    if s.vol_live == 0 {
      proceed(s)
    } else {
      branch_double_volatiles(
        s, actors, actor_idx, target, mv, atk, def, lost, my, opp,
        branch_secondary, cache, proceed,
      )
    }
  }
  let go = fn(s : DoubleFieldHp) -> Double {
    if s.bind_live == 0 && s.stat_live == 0 {
      go0(s)
    } else {
      branch_bind_stat(
        s, actors[actor_idx], target, mv, atk, def, lost, my, opp,
        branch_secondary, go0,
      )
    }
  }
  let actor = actors[actor_idx]
  let origin = live_slot(state, actor)
  let boosted = if hand_boosted(state, origin) {
    helping_hand_move(mv)
  } else {
    mv
  }
  let stage = stage_for_move(boosted, read_ranks(state, slot_index(origin)))
  let def_stage = def_stage_for_move(boosted, atk, def, read_ranks(state, slot_index(target)))
  let burned = is_burned(status_at(state, origin))
  let wall = hit_wall(state, origin, target, boosted, atk.ability)
  let secondary_p = if mv.power > 0 {
    if wall == @model.Wall::NoWall {
      cached_secondary_p(
        cache, atk, def, boosted, stage, def_stage, atk_burn=burned,
      )
    } else {
      parts_for(
        cache, state, atk, def, boosted, stage, def_stage, burned,
        atk_slot=slot_index(origin), wall~,
      ).status_p
    }
  } else {
    1.0
  }
  let self_hit = slot_index(origin) == slot_index(target)
  let p = double_status_probability(
    atk,
    mv,
    def,
    ally_mon(state, target, my, opp),
    self_hit,
    status_at(state, target),
    lost,
    secondary_p,
  )
  if p <= 0.0 {
    return go(state)
  }
  let kind = match mv.status_effect {
    None => return go(state)
    Some((k, _)) => k
  }
  if p >= 1.0 {
    set_status(state, target, @model.inflict_status(kind))
    return go(state)
  }
  if mv.power > 0 && !branch_secondary {
    return go(state)
  }
  let yes = copy_field(state)
  set_status(yes, target, @model.inflict_status(kind))
  p * go(yes) + (1.0 - p) * go(state)
}

///|
fn rollout_connected_effects(
  cache : DoubleEvalCache,
  state : DoubleFieldHp,
  actors : Array[DoubleActor],
  actor_idx : Int,
  actor : DoubleActor,
  target : @doubles.DoubleSlot,
  mv : @model.Move,
  atk : Combatant,
  def : Combatant,
  lost : Int,
  rng : @random.Rand,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  let origin = live_slot(state, actor)
  let boosted = if hand_boosted(state, origin) {
    helping_hand_move(mv)
  } else {
    mv
  }
  let stage = stage_for_move(boosted, read_ranks(state, slot_index(origin)))
  let def_stage = def_stage_for_move(boosted, atk, def, read_ranks(state, slot_index(target)))
  let burned = is_burned(status_at(state, origin))
  let wall = hit_wall(state, origin, target, boosted, atk.ability)
  let secondary_p = if mv.power > 0 {
    if wall == @model.Wall::NoWall {
      cached_secondary_p(
        cache, atk, def, boosted, stage, def_stage, atk_burn=burned,
      )
    } else {
      parts_for(
        cache, state, atk, def, boosted, stage, def_stage, burned,
        atk_slot=slot_index(origin), wall~,
      ).status_p
    }
  } else {
    1.0
  }
  let self_hit = slot_index(origin) == slot_index(target)
  let p = double_status_probability(
    atk,
    mv,
    def,
    ally_mon(state, target, my, opp),
    self_hit,
    status_at(state, target),
    lost,
    secondary_p,
  )
  if p > 0.0 && (p >= 1.0 || sample_hit(rng, p)) {
    match mv.status_effect {
      Some((k, _)) => set_status(state, target, @model.inflict_status(k))
      None => ()
    }
  }
  if state.vol_live != 0 {
    sample_double_volatiles(
      state, actor, target, mv, atk, def, lost, rng, my, opp, cache,
    )
  }
  apply_struck_stats(state, actor, target, mv, atk, def, lost, my, opp)
  apply_double_acc_eva_struck(
    state, target, mv, atk, def, lost, my, opp,
  )
  sample_bind_stat(state, actor, target, mv, atk, def, lost, rng, my, opp)
  let fp = flinch_p_now(
    cache, state, actors, actor_idx, target, mv, atk, def, lost, my, opp,
  )
  if fp > 0.0 && sample_hit(rng, fp) {
    state.flinched = with_flag(state.flinched, slot_index(target), true)
  }
}
