///|
/// ラスターパージ / ミストボールの追加能力低下。
///
/// champout `c58cd0e` `WAZAINFO_SYN_295`: ラスターパージは時々相手の特防を下げる。
/// `WAZAINFO_SYN_296`: ミストボールは時々相手の特攻を下げる。百分率は本文に無い。
/// Showdown の `chance: 50` / `boosts` を 0.5 と -1 に使う。
///
/// DB の `stat_effects` に chance が無い既存技（シャドーボール等）はここへ足さない。
/// 確率が 1 未満の追加効果は、ダブルでは `branch_secondary` のときだけ枝を分ける。
/// ちからずくはダメージ技の追加効果を外し、この 2 技だけ威力を 5325/4096 にする
/// （エンジンは能力変化を追加効果に数えないため、書き換えは payoff 側）。
/// りんぷん、クリアボディ系、フラワーベール、かたやぶりは既存の能力低下と同じ。

///|
/// `(能力 index, 変化量)`。対象は相手。無い技は `None`。
fn chance_stat_of(name : String) -> (Int, Int)? {
  if name == "ラスターパージ" {
    Some((3, -1))
  } else if name == "ミストボール" {
    Some((2, -1))
  } else {
    None
  }
}

///|
fn move_with_sheer_chance(mv : @model.Move) -> @model.Move {
  match chance_stat_of(mv.name) {
    None => mv
    Some(_) => {
      let p = @damage.round5(mv.power, 5325)
      if p == mv.power { mv } else { { ..mv, power: p } }
    }
  }
}

///|
/// 下がったときだけ `Some`。床・無効・ブロックは `None`（同じ配列を共有しない）。
fn chance_dropped_ranks(
  ranks : Array[Int],
  stat : Int,
  delta : Int,
  ability : String,
  type1 : String,
  type2 : String,
) -> Array[Int]? {
  if stat < 0 || stat >= ranks.length() {
    return None
  }
  if ability_blocks_opp_stat_drop(ability, stat, type1~, type2~) {
    return None
  }
  let next = ranks.copy()
  if !apply_opp_stat_drop(ability, next, stat, delta) {
    return None
  }
  apply_opp_drop_reaction(ability, next)
  Some(next)
}

///|
fn maybe_apply_chance_stat_fanout(
  state : SwitchingGameState,
  target_is_me : Bool,
  target_slot : Int,
  attacker : Combatant,
  defender : Combatant,
  mv : @model.Move,
  lost : Int,
) -> Array[(Double, SwitchingGameState)] {
  if mv.power > 0 && lost <= 0 {
    return [(1.0, state)]
  }
  match chance_stat_of(mv.name) {
    None => [(1.0, state)]
    Some((stat, delta)) => {
      if ability_strips_secondaries(attacker.ability) {
        return [(1.0, state)]
      }
      let seen = defender_for_mold_breaker(attacker, defender)
      if ability_blocks_secondary(seen.ability) {
        return [(1.0, state)]
      }
      let hps = if target_is_me { state.my_hps } else { state.opp_hps }
      if target_slot < 0 || target_slot >= hps.length() || hps[target_slot] <= 0 {
        return [(1.0, state)]
      }
      let ranks = if target_is_me { state.my_ranks } else { state.opp_ranks }
      match chance_dropped_ranks(
        ranks,
        stat,
        delta,
        seen.ability,
        seen.pokemon.type1,
        seen.pokemon.type2,
      ) {
        None => [(1.0, state)]
        Some(next) => {
          let dropped = chance_stat_state(
            state, target_is_me, target_slot, next, defender,
          )
          [(0.5, state), (0.5, dropped)]
        }
      }
    }
  }
}

///|
fn chance_stat_state(
  state : SwitchingGameState,
  target_is_me : Bool,
  target_slot : Int,
  ranks : Array[Int],
  defender : Combatant,
) -> SwitchingGameState {
  if state.stat_herb_live != 0 {
    let hps = if target_is_me { state.my_hps } else { state.opp_hps }
    let consumed0 = if target_is_me {
      state.my_item_consumed
    } else {
      state.opp_item_consumed
    }
    if target_slot >= 0 &&
      target_slot < hps.length() &&
      target_slot < consumed0.length() {
      // シングルのランクはアクティブ 1 本。所持者は対象の combatant。
      let consumed = [false]
      apply_held_item_stat_reset(
        [defender], 0, [hps[target_slot]], ranks, consumed,
      )
      if consumed[0] {
        let full = consumed0.copy()
        full[target_slot] = true
        if target_is_me {
          return { ..state, my_ranks: ranks, my_item_consumed: full }
        } else {
          return { ..state, opp_ranks: ranks, opp_item_consumed: full }
        }
      }
    }
  }
  if target_is_me {
    { ..state, my_ranks: ranks }
  } else {
    { ..state, opp_ranks: ranks }
  }
}

///|
/// テクスチャー。`WAZAINFO_SYN_160`: 自分のタイプを覚えている最初の技のタイプにする。
/// シングルは既存の Protean ロック（タイプ1 をそのタイプ、タイプ2 を空）を使う。
/// テラスタル中は Showdown と同じく失敗。すでにその単タイプなら state を変えない。
fn maybe_apply_conversion(
  state : SwitchingGameState,
  attacker_is_me : Bool,
  attacker_slot : Int,
  attacker : Combatant,
  is_mega : Bool,
  mv : @model.Move,
) -> SwitchingGameState {
  if mv.name != "テクスチャー" || attacker.tera_type != "" {
    return state
  }
  if attacker.moves.length() == 0 {
    return state
  }
  let t = attacker.moves[0].type_
  if t == "" {
    return state
  }
  let locks = if attacker_is_me {
    state.my_protean_locked
  } else {
    state.opp_protean_locked
  }
  if attacker_slot < 0 || attacker_slot >= locks.length() {
    return state
  }
  let cur = locks[attacker_slot]
  let eff = effective_combatant(attacker, is_mega, protean_locked=cur)
  if eff.pokemon.type1 == t && eff.pokemon.type2 == "" {
    return state
  }
  let next = locks.copy()
  next[attacker_slot] = t
  if attacker_is_me {
    { ..state, my_protean_locked: next }
  } else {
    { ..state, opp_protean_locked: next }
  }
}

///|
///|
/// MC の追加効果。`extra_live = 0` のときは呼ばない。
fn apply_mc_v130(
  attacker_team : Array[Combatant],
  attacker_active : Int,
  attacker_ranks : Array[Int],
  attacker_hps : Array[Int],
  attacker_locked : Array[String],
  defender_team : Array[Combatant],
  defender_active : Int,
  defender_ranks : Array[Int],
  defender_hps : Array[Int],
  defender_consumed : Array[Bool],
  mv : @model.Move,
  attacker_ability : String,
  defender_ability : String,
  opp_alive : Bool,
  herb_live : Int,
  rng : @random.Rand?,
) -> Unit {
  let _ = attacker_ranks
  let _ = attacker_hps
  if mv.name == "テクスチャー" &&
    attacker_active >= 0 &&
    attacker_active < attacker_team.length() &&
    attacker_active < attacker_locked.length() {
    let mon = attacker_team[attacker_active]
    if mon.tera_type == "" && mon.moves.length() > 0 {
      let t = mon.moves[0].type_
      if t != "" {
        attacker_locked[attacker_active] = t
      }
    }
  }
  if !opp_alive {
    return
  }
  match (chance_stat_of(mv.name), rng) {
    (None, _) => ()
    (_, None) => ()
    (Some((stat, delta)), Some(r)) => {
      if ability_strips_secondaries(attacker_ability) ||
        ability_blocks_secondary(defender_ability) ||
        r.int(limit=2) != 0 {
        return
      }
      let mon = defender_team[defender_active]
      match chance_dropped_ranks(
        defender_ranks, stat, delta, defender_ability, mon.pokemon.type1, mon.pokemon.type2,
      ) {
        None => ()
        Some(next) => {
          for i in 0..<next.length() {
            if i < defender_ranks.length() {
              defender_ranks[i] = next[i]
            }
          }
          if herb_live != 0 {
            apply_held_item_stat_reset(
              defender_team, defender_active, defender_hps, defender_ranks, defender_consumed,
            )
          }
        }
      }
    }
  }
}

///|
/// ラスターパージ / ミストボール / テクスチャー。フラグが 0 のときは呼ばない。
fn maybe_apply_v130_fanout(
  state : SwitchingGameState,
  attacker_is_me : Bool,
  attacker_slot : Int,
  target_slot : Int,
  attacker_team : Array[Combatant],
  defender_team : Array[Combatant],
  mv : @model.Move,
  lost : Int,
) -> Array[(Double, SwitchingGameState)] {
  let atk_mega = if attacker_is_me {
    attacker_slot < state.my_megaed.length() && state.my_megaed[attacker_slot]
  } else {
    attacker_slot < state.opp_megaed.length() && state.opp_megaed[attacker_slot]
  }
  let def_mega = if attacker_is_me {
    target_slot < state.opp_megaed.length() && state.opp_megaed[target_slot]
  } else {
    target_slot < state.my_megaed.length() && state.my_megaed[target_slot]
  }
  let attacker = if attacker_slot >= 0 && attacker_slot < attacker_team.length() {
    effective_combatant(attacker_team[attacker_slot], atk_mega)
  } else {
    attacker_team[0]
  }
  let defender = if target_slot >= 0 && target_slot < defender_team.length() {
    effective_combatant(defender_team[target_slot], def_mega)
  } else {
    defender_team[0]
  }
  let chanced = maybe_apply_chance_stat_fanout(
    state, !attacker_is_me, target_slot, attacker, defender, mv, lost,
  )
  let out : Array[(Double, SwitchingGameState)] = []
  for leaf in chanced {
    let (p, s) = leaf
    out.push((
      p,
      maybe_apply_conversion(
        s, attacker_is_me, attacker_slot, attacker, atk_mega, mv,
      ),
    ))
  }
  out
}
