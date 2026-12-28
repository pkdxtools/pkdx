///|
/// 命中後に使用者が交代する技。控えが無い、または交代できないときは攻撃だけ。
/// すてゼリフ・バトンタッチ・しっぽきり・さむいギャグと、強制交代は含めない。
pub fn is_self_switch_move(name : String) -> Bool {
  name == "とんぼがえり" || name == "ボルトチェンジ" || name == "クイックターン"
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
    if active < my_leech.length() {
      my_leech[active] = false
    }
    clear_flash_fire_slot(my_flash, active)
    clear_crit_boost_slot(my_crit, active)
    if active < my_protean.length() {
      my_protean[active] = ""
    }
    clear_traced_slot(my_traced, active)
    apply_regenerator_switch_out(my_team, active, state.my_megaed, my_hps)
    for k in 0..<5 {
      if k < my_ranks.length() {
        my_ranks[k] = 0
      }
    }
    my_active = bench
    my_confusion = 0
    my_perish = 0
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
        opp_ranks,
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
    if active < opp_leech.length() {
      opp_leech[active] = false
    }
    clear_flash_fire_slot(opp_flash, active)
    clear_crit_boost_slot(opp_crit, active)
    if active < opp_protean.length() {
      opp_protean[active] = ""
    }
    clear_traced_slot(opp_traced, active)
    apply_regenerator_switch_out(opp_team, active, state.opp_megaed, opp_hps)
    for k in 0..<5 {
      if k < opp_ranks.length() {
        opp_ranks[k] = 0
      }
    }
    opp_active = bench
    opp_confusion = 0
    opp_perish = 0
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
        my_ranks,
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
    my_stall,
    opp_stall,
    my_protect,
    opp_protect,
    my_two_turn,
    opp_two_turn,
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
) -> Array[(Double, SwitchingGameState)] {
  if pivot_bench < 0 {
    return leaves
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
          opp_team_base,
        ),
      ))
    }
  }
  out
}
