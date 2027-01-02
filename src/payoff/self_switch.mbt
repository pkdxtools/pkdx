///|
/// 命中後に使用者が交代する技。控えが無いときは攻撃だけ。
/// しっぽきり・さむいギャグは含めない。強制交代は `forced_switch.mbt`。
/// すてゼリフは Showdown `partingshot`: 能力が実際に動いたときだけ交代し、
/// バインド中でも控えがいれば交代する。バトンタッチは Showdown `batonpass`:
/// 交代できないときは失敗し、まもるは抜けない（flags に protect が無い）。
pub fn is_self_switch_move(name : String) -> Bool {
  name == "とんぼがえり" ||
  name == "ボルトチェンジ" ||
  name == "クイックターン" ||
  name == "すてゼリフ" ||
  name == "バトンタッチ"
}

///|
pub fn is_parting_shot(name : String) -> Bool {
  name == "すてゼリフ"
}

///|
pub fn is_baton_pass(name : String) -> Bool {
  name == "バトンタッチ"
}

///|
/// 自己交代の行動を出すか。とんぼがえり系とバトンタッチは交代できるときだけ。
/// すてゼリフは本文どおり、バインド中でも生きている控えがいれば出す。
pub fn self_switch_action_open(name : String, can_switch : Bool, bench_count : Int) -> Bool {
  if bench_count <= 0 || !is_self_switch_move(name) {
    return false
  }
  if is_parting_shot(name) {
    true
  } else {
    can_switch
  }
}

///|
/// Showdown `battle.boost` は、どれか 1 段階でも実際に動くと success。
/// すてゼリフは攻撃と特攻を各 -1。あまのじゃくは符号が反転して上がる。
/// クリアボディ等と下限では動かない。まけんき / かちきの反応は success の後。
/// しろいハーブは success の後に戻すので、判定は命中前のランクで行う。
pub fn parting_shot_boost_succeeds(
  ranks : Array[Int],
  ability : String,
  type1 : String,
  type2 : String,
) -> Bool {
  let probe = ranks.copy()
  pad_ranks7(probe)
  let mut changed = false
  let stats = [0, 2]
  for stat in stats {
    let before = probe[stat]
    let delta = self_stage_delta(ability, -1)
    if delta < 0 {
      if !ability_blocks_opp_stat_drop(ability, stat, type1~, type2~) &&
        apply_opp_stat_drop(ability, probe, stat, delta) {
        changed = true
      }
    } else {
      apply_self_stage_delta(probe, ability, stat, -1)
      if probe[stat] != before {
        changed = true
      }
    }
  }
  changed
}

///|
/// 命中前の盤面で、すてゼリフの boost が成功するか。メガ後の実効特性と
/// かたやぶりを、`with_post_hit_effects` と同じ順で見る。
pub fn parting_shot_lands(
  state : SwitchingGameState,
  attacker_is_me : Bool,
  attacker_slot : Int,
  defender_slot : Int,
  attacker_team : Array[Combatant],
  defender_team : Array[Combatant],
) -> Bool {
  let defender_hps = if attacker_is_me { state.opp_hps } else { state.my_hps }
  if defender_slot < 0 ||
    defender_slot >= defender_hps.length() ||
    defender_hps[defender_slot] <= 0 {
    return false
  }
  let ranks = if attacker_is_me { state.opp_ranks } else { state.my_ranks }
  let defender_megaed = if attacker_is_me {
    state.opp_megaed
  } else {
    state.my_megaed
  }
  let defender_is_mega = defender_slot < defender_megaed.length() &&
    defender_megaed[defender_slot]
  let defender = defender_team[defender_slot]
  let (ability, type1, type2) = if defender_is_mega {
    let eff = effective_combatant(defender, true)
    (eff.ability, eff.pokemon.type1, eff.pokemon.type2)
  } else {
    (defender.ability, defender.pokemon.type1, defender.pokemon.type2)
  }
  let attacker_megaed = if attacker_is_me {
    state.my_megaed
  } else {
    state.opp_megaed
  }
  let atk_mega = attacker_slot < attacker_megaed.length() &&
    attacker_megaed[attacker_slot]
  let atk_ability = if atk_mega {
    effective_combatant(attacker_team[attacker_slot], true).ability
  } else {
    attacker_team[attacker_slot].ability
  }
  let seen = defender_ability_for_move(atk_ability, ability)
  parting_shot_boost_succeeds(ranks, seen, type1, type2)
}

///|
/// すてゼリフの確定低下。シングルと、ダブルの `apply_double_parting_shot` から呼ぶ。`stat_effects` が既にある入力は
/// 二重に下げない。反応はまけんき / かちきで、下がった能力ごとに 1 回。
pub fn apply_parting_shot_drops(
  opp_ranks : Array[Int],
  opp_alive : Bool,
  mv : @model.Move,
  defender_ability : String,
  type1 : String,
  type2 : String,
) -> Unit {
  if !is_parting_shot(mv.name) || !opp_alive || mv.stat_effects.length() > 0 {
    return
  }
  pad_ranks7(opp_ranks)
  let landed : Array[Bool] = [false, false]
  let stats = [0, 2]
  for i in 0..<stats.length() {
    let stat = stats[i]
    let delta = self_stage_delta(defender_ability, -1)
    if delta < 0 {
      if !ability_blocks_opp_stat_drop(
          defender_ability,
          stat,
          type1~,
          type2~,
        ) &&
        apply_opp_stat_drop(defender_ability, opp_ranks, stat, delta) {
        landed[i] = true
      }
    } else {
      apply_self_stage_delta(opp_ranks, defender_ability, stat, -1)
    }
  }
  for flag in landed {
    if flag {
      apply_opp_drop_reaction(defender_ability, opp_ranks)
    }
  }
}

///|
/// すてゼリフがぼうおんに防がれるか。かたやぶりは相手のぼうおんだけ貫く。
pub fn parting_shot_soundproof_blocks(
  attacker_ability : String,
  defender_ability : String,
) -> Bool {
  defender_ability == "ぼうおん" && !is_mold_breaker_ability(attacker_ability)
}

///|
/// 行動に載っている交代先。自己交代でなければ -1。
pub fn self_switch_bench(action : ActionKind) -> Int {
  match action {
    SelfSwitch(_, bench) | MegaSelfSwitch(_, bench) => bench
    UseMove(_) | Mega(_) | Switch(_) => -1
  }
}

///|
/// 技を出す行動か。自発交代は false。自己交代は技を撃ってから交代する。
pub fn action_is_move(action : ActionKind) -> Bool {
  match action {
    UseMove(_) | Mega(_) | SelfSwitch(_) | MegaSelfSwitch(_) => true
    Switch(_) => false
  }
}

///|
/// 技を出す行動の技 index。交代だけの行動は -1。
pub fn action_move_index(action : ActionKind) -> Int {
  match action {
    UseMove(i) | Mega(i) | SelfSwitch(i, _) | MegaSelfSwitch(i, _) => i
    Switch(_) => -1
  }
}

///|
/// 命中後の自己交代。入場は自発交代と同じく、出ていく側の再生力・揮発の解除、
/// ランクリセット、設置、いかく、トレース、しろいハーブをこの順で通す。
/// 使用者がひんし、交代先が生存していない、または交代先が今の場と同じときは何もしない。
fn apply_self_switch_after_hit(
  state : SwitchingGameState,
  is_me : Bool,
  bench : Int,
  my_team : Array[Combatant],
  opp_team : Array[Combatant],
  my_team_base : Array[Combatant],
  opp_team_base : Array[Combatant],
  baton? : Bool = false,
) -> SwitchingGameState {
  if bench < 0 {
    return state
  }
  let active = if is_me { state.my_active } else { state.opp_active }
  let hps = if is_me { state.my_hps } else { state.opp_hps }
  if active < 0 ||
    active >= hps.length() ||
    hps[active] <= 0 ||
    bench == active ||
    bench >= hps.length() ||
    hps[bench] <= 0 {
    return state
  }
  let my_hps = state.my_hps.copy()
  let opp_hps = state.opp_hps.copy()
  let my_ranks = state.my_ranks.copy()
  let opp_ranks = state.opp_ranks.copy()
  let my_status = state.my_status.copy()
  let opp_status = state.opp_status.copy()
  let my_leech = state.my_leech_seeded.copy()
  let opp_leech = state.opp_leech_seeded.copy()
  let my_flash = state.my_flash_fire.copy()
  let opp_flash = state.opp_flash_fire.copy()
  let my_crit = state.my_crit_boost.copy()
  let opp_crit = state.opp_crit_boost.copy()
  let my_protean = state.my_protean_locked.copy()
  let opp_protean = state.opp_protean_locked.copy()
  let my_traced = state.my_traced.copy()
  let opp_traced = state.opp_traced.copy()
  let my_item = state.my_item_consumed.copy()
  let opp_item = state.opp_item_consumed.copy()
  let mut my_toxic = state.my_toxic
  let mut opp_toxic = state.opp_toxic
  let mut my_active = state.my_active
  let mut opp_active = state.opp_active
  let mut my_confusion = state.my_confusion
  let mut opp_confusion = state.opp_confusion
  let mut my_perish = state.my_perish
  let mut opp_perish = state.opp_perish
  let mut my_sub = state.my_sub
  let mut opp_sub = state.opp_sub
  let mut my_stall = state.my_stall
  let mut opp_stall = state.opp_stall
  let mut my_protect = state.my_protect
  let mut opp_protect = state.opp_protect
  let mut my_two_turn = state.my_two_turn
  let mut opp_two_turn = state.opp_two_turn
  // 片方が場を離れると、メロメロとバインドは両側とも終わる。
  let my_attract = 0
  let opp_attract = 0
  let my_bind = 0
  let opp_bind = 0
  if is_me {
    my_status[active] = reset_toxic_counter_on_switch(my_status[active])
    if baton {
      pass_baton_slot(my_leech, my_crit, active, bench)
    } else if active < my_leech.length() {
      my_leech[active] = false
    }
    clear_flash_fire_slot(my_flash, active)
    if !baton {
      clear_crit_boost_slot(my_crit, active)
    }
    if active < my_protean.length() {
      my_protean[active] = ""
    }
    clear_traced_slot(my_traced, active)
    apply_regenerator_switch_out(my_team, active, state.my_megaed, my_hps)
    if !baton {
      reset_rank_array(my_ranks)
    }
    my_active = bench
    my_sub = sub_after_pivot(my_sub, baton)
    if !baton {
      my_confusion = 0
      my_perish = 0
    }
    my_stall = 0
    my_protect = 0
    my_two_turn = -1
    let (tx, dead) = note_switch_hazards(
      my_team, bench, state.my_megaed, my_hps, my_status, my_ranks, state.my_stealth,
      state.my_spikes, my_toxic, state.my_web, state.weather,
    )
    my_toxic = tx
    if !dead {
      let before_my = if state.stat_herb_live != 0 {
        my_ranks.copy()
      } else {
        []
      }
      let before_opp = if state.stat_herb_live != 0 {
        opp_ranks.copy()
      } else {
        []
      }
      apply_intimidate_entry(
        my_team, bench, state.my_megaed, my_ranks, opp_team, opp_active, state.opp_megaed,
        opp_ranks, target_sub=opp_sub,
      )
      apply_trace_after_switch(
        my_team_base, bench, state.my_megaed, my_traced, my_ranks, opp_team_base,
        opp_active, state.opp_megaed, opp_traced, opp_ranks,
      )
      settle_pair_herbs(
        state.stat_herb_live, before_my, before_opp, my_team, my_active, my_hps,
        my_ranks, my_item, opp_team, opp_active, opp_hps, opp_ranks, opp_item,
      )
    }
  } else {
    opp_status[active] = reset_toxic_counter_on_switch(opp_status[active])
    if baton {
      pass_baton_slot(opp_leech, opp_crit, active, bench)
    } else if active < opp_leech.length() {
      opp_leech[active] = false
    }
    clear_flash_fire_slot(opp_flash, active)
    if !baton {
      clear_crit_boost_slot(opp_crit, active)
    }
    if active < opp_protean.length() {
      opp_protean[active] = ""
    }
    clear_traced_slot(opp_traced, active)
    apply_regenerator_switch_out(opp_team, active, state.opp_megaed, opp_hps)
    if !baton {
      reset_rank_array(opp_ranks)
    }
    opp_active = bench
    opp_sub = sub_after_pivot(opp_sub, baton)
    if !baton {
      opp_confusion = 0
      opp_perish = 0
    }
    opp_stall = 0
    opp_protect = 0
    opp_two_turn = -1
    let (tx, dead) = note_switch_hazards(
      opp_team, bench, state.opp_megaed, opp_hps, opp_status, opp_ranks, state.opp_stealth,
      state.opp_spikes, opp_toxic, state.opp_web, state.weather,
    )
    opp_toxic = tx
    if !dead {
      let before_my = if state.stat_herb_live != 0 {
        my_ranks.copy()
      } else {
        []
      }
      let before_opp = if state.stat_herb_live != 0 {
        opp_ranks.copy()
      } else {
        []
      }
      apply_intimidate_entry(
        opp_team, bench, state.opp_megaed, opp_ranks, my_team, my_active, state.my_megaed,
        my_ranks, target_sub=my_sub,
      )
      apply_trace_after_switch(
        opp_team_base, bench, state.opp_megaed, opp_traced, opp_ranks, my_team_base,
        my_active, state.my_megaed, my_traced, my_ranks,
      )
      settle_pair_herbs(
        state.stat_herb_live, before_my, before_opp, my_team, my_active, my_hps,
        my_ranks, my_item, opp_team, opp_active, opp_hps, opp_ranks, opp_item,
      )
    }
  }
  {
    ..state,
    my_active,
    opp_active,
    my_hps,
    opp_hps,
    my_ranks,
    opp_ranks,
    my_status,
    opp_status,
    my_leech_seeded: my_leech,
    opp_leech_seeded: opp_leech,
    my_flash_fire: my_flash,
    opp_flash_fire: opp_flash,
    my_crit_boost: my_crit,
    opp_crit_boost: opp_crit,
    my_protean_locked: my_protean,
    opp_protean_locked: opp_protean,
    my_traced,
    opp_traced,
    my_item_consumed: my_item,
    opp_item_consumed: opp_item,
    my_toxic,
    opp_toxic,
    my_confusion,
    opp_confusion,
    my_attract,
    opp_attract,
    my_bind,
    opp_bind,
    my_perish,
    opp_perish,
    my_sub,
    opp_sub,
    my_stall,
    opp_stall,
    my_protect,
    opp_protect,
    my_two_turn,
    opp_two_turn,
  }
}

///|
/// バトンタッチで渡す、モデルが持っている揮発。やどりぎはスロットからスロットへ移し、
/// きあいだめ相当の急所ブーストも同じ。こんらんとほろびは場の値のまま残す。
fn pass_baton_slot(
  leech : Array[Bool],
  crit : Array[Int],
  active : Int,
  bench : Int,
) -> Unit {
  let seeded = active >= 0 && active < leech.length() && leech[active]
  if active >= 0 && active < leech.length() {
    leech[active] = false
  }
  if seeded && bench >= 0 && bench < leech.length() {
    leech[bench] = true
  }
  let boost = if active >= 0 && active < crit.length() { crit[active] } else { 0 }
  if active >= 0 && active < crit.length() {
    crit[active] = 0
  }
  if bench >= 0 && bench < crit.length() {
    crit[bench] = boost
  }
}

///|
/// 命中 leaf の配列へ自己交代を掛ける。`pivot_bench < 0` のときは同じ配列を返す。
fn pivot_hit_leaves(
  leaves : Array[(Double, SwitchingGameState)],
  attacker_is_me : Bool,
  attacker_slot : Int,
  pivot_bench : Int,
  my_team : Array[Combatant],
  opp_team : Array[Combatant],
  my_team_base : Array[Combatant],
  opp_team_base : Array[Combatant],
  move_name? : String = "",
  pre_state? : SwitchingGameState? = None,
) -> Array[(Double, SwitchingGameState)] {
  if pivot_bench < 0 {
    return leaves
  }
  let baton = is_baton_pass(move_name)
  if is_parting_shot(move_name) {
    let defender_slot = match pre_state {
      Some(s) => if attacker_is_me { s.opp_active } else { s.my_active }
      None => -1
    }
    let lands = match pre_state {
      Some(s) => {
        let atk_team = if attacker_is_me { my_team } else { opp_team }
        let def_team = if attacker_is_me { opp_team } else { my_team }
        parting_shot_lands(
          s, attacker_is_me, attacker_slot, defender_slot, atk_team, def_team,
        )
      }
      None => false
    }
    if !lands {
      return leaves
    }
  }
  let out : Array[(Double, SwitchingGameState)] = []
  for leaf in leaves {
    let (p, s) = leaf
    let hp = if attacker_is_me {
      if attacker_slot >= 0 && attacker_slot < s.my_hps.length() {
        s.my_hps[attacker_slot]
      } else {
        0
      }
    } else if attacker_slot >= 0 && attacker_slot < s.opp_hps.length() {
      s.opp_hps[attacker_slot]
    } else {
      0
    }
    // 接触などで使用者がひんしなら交代しない。
    if hp <= 0 {
      out.push((p, s))
    } else {
      out.push((
        p,
        apply_self_switch_after_hit(
          s, attacker_is_me, pivot_bench, my_team, opp_team, my_team_base,
          opp_team_base, baton~,
        ),
      ))
    }
  }
  out
}
