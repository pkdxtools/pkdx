///|
/// Priority-aware, rank-aware turn order sign between the two actives for the
/// given moves. Returns `+1` if my active acts first, `-1` if opp acts first,
/// `0` on full ties. Priority is the ability-adjusted value
/// (`combatant_move_priority`: いたずらごころ / はやてのつばさ), not the raw
/// `Move.priority`. `me_hp` / `opp_hp` are the turn-start HP used for 満タン.
///
/// When either side is currently running on mega-form stats (`me_mega` /
/// `opp_mega`), the post-mega speed and the post-mega ability are used.
/// Mega does not change `combatant_max_hp`, which is the full-HP denominator.
fn move_turn_sign(
  me : Combatant,
  me_ranks : Array[Int],
  mv_me : @model.Move,
  me_mega : Bool,
  me_para : Bool,
  me_hp : Int,
  opp : Combatant,
  opp_ranks : Array[Int],
  mv_opp : @model.Move,
  opp_mega : Bool,
  opp_para : Bool,
  opp_hp : Int,
  me_item_consumed? : Bool = false,
  opp_item_consumed? : Bool = false,
) -> Int {
  let me_eff = effective_combatant(me, me_mega)
  let opp_eff = effective_combatant(opp, opp_mega)
  let base_me = effective_speed(combatant_speed(me_eff), me_ranks[4])
  let base_opp = effective_speed(combatant_speed(opp_eff), opp_ranks[4])
  // ランク → スカーフ → まひ。スカーフ以外は base そのもの。
  let scarf_me = speed_after_choice_scarf(base_me, me_eff.item, me_item_consumed)
  let scarf_opp = speed_after_choice_scarf(
    base_opp,
    opp_eff.item,
    opp_item_consumed,
  )
  // まひは最終素早さを 1/2 (gen7+ ルール)。ランク補正と重複して反映。
  let eff_me = if me_para { scarf_me / 2 } else { scarf_me }
  let eff_opp = if opp_para { scarf_opp / 2 } else { scarf_opp }
  turn_order_sign(
    me_eff,
    effective_priority(me_eff.ability, mv_me, me_hp, combatant_max_hp(me_eff)),
    eff_me,
    opp_eff,
    effective_priority(
      opp_eff.ability,
      mv_opp,
      opp_hp,
      combatant_max_hp(opp_eff),
    ),
    eff_opp,
  )
}

///|
/// Does a status condition that was freshly inflicted on the second actor this
/// turn prevent them from executing their move? Canonical rule: a Pokemon put
/// to sleep mid-turn cannot act on the turn the sleep lands. Fresh burn,
/// poison, and paralysis do not skip the current action (burn only re-shapes
/// damage; paralysis speed halving is moot since action order is already
/// decided, and the fully-paralyzed roll is a pre-turn attempt that was
/// already resolved).
fn action_blocked_by_fresh_status(
  pre : @model.StatusCondition,
  now : @model.StatusCondition,
) -> Bool {
  match (pre, now) {
    (@model.None, @model.Sleep(_)) => true
    (@model.None, @model.RestSleep(_)) => true
    _ => false
  }
}

///|
/// こおり (Freeze) の技が こおり を付与しうるか (追加効果 `status_effect` が FreezeKind で
/// chance > 0)。Champions 本文の「凍らせる」技 (れいとうビーム 等) がこれに当たる。
fn move_can_freeze(mv : @model.Move) -> Bool {
  match mv.status_effect {
    Some((@model.FreezeKind, chance)) => chance > 0
    _ => false
  }
}

///|
/// 行動が解凍技 (defrost) で、かつ使用者が解凍技として扱える (もえつきる は炎タイプ使用者のみ、
/// Champions 本文 wazainfo_syn.json:12460 "fails unless it is used by a Fire type")。
/// `per_side_attempt` の `thaws_user` に渡す。Move ではない行動 (Switch) は false。
fn freeze_move_thaws_user(
  state : SwitchingGameState,
  is_me : Bool,
  team : Array[Combatant],
  action : ActionKind,
) -> Bool {
  let active = if is_me { state.my_active } else { state.opp_active }
  match action_move_of(team, active, action) {
    Some(mv) =>
      if !@damage.is_defrost_user_move(mv.name) {
        false
      } else if mv.name == "もえつきる" {
        let megaed = if is_me { state.my_megaed } else { state.opp_megaed }
        let is_mega = active < megaed.length() && megaed[active]
        let eff = effective_combatant(team[active], is_mega)
        eff.pokemon.type1 == "ほのお" || eff.pokemon.type2 == "ほのお"
      } else {
        true
      }
    None => false
  }
}

///|
/// こおり の解凍抽選を行動時点へ遅らせるか (DP / MC 共通の規則)。自分が技を出し、相手も技を
/// 出す (交代ではない) ときに限る。
/// - 自分が凍っている (解凍技を除く): 相手の技が解凍 (炎の命中 / thawsTarget) しうるので遅らせる。
/// - 自分が凍っていない: 相手の技が こおり を付与しうる (追加効果) ときだけ遅らせる。
/// 遅らせた側は行動時点で `per_side_attempt` (解凍抽選 → 命中) を振るので、先攻の技の結果
/// (解凍・凍結) が後攻の試行に反映される。それ以外は従来どおり事前抽選 (分布は同一)。
fn freeze_roll_deferred(
  state : SwitchingGameState,
  is_me : Bool,
  action : ActionKind,
  team : Array[Combatant],
  opp_action : ActionKind,
  opp_team : Array[Combatant],
) -> Bool {
  let active = if is_me { state.my_active } else { state.opp_active }
  let opp_active = if is_me { state.opp_active } else { state.my_active }
  let status = if is_me {
    state.my_status[active]
  } else {
    state.opp_status[active]
  }
  let recharge = if is_me {
    state.my_must_recharge[active]
  } else {
    state.opp_must_recharge[active]
  }
  let is_move = action_is_move(action)
  let opp_is_move = action_is_move(opp_action)
  if !is_move || !opp_is_move || recharge {
    return false
  }
  if freeze_move_thaws_user(state, is_me, team, action) {
    return false
  }
  match status {
    @model.Freeze(_) => true
    @model.None =>
      match action_move_of(opp_team, opp_active, opp_action) {
        Some(mv) => move_can_freeze(mv)
        None => false
      }
    _ => false
  }
}

///|
/// ひるみ (追加効果 `flinch_chance`) の抽選を行動時点へ遅らせるか。自分が技を出し、相手も技を出す
/// (交代ではない) ときに、相手の技がひるみを付与しうる (`flinch_chance > 0`) なら遅らせる。
/// ひるみは後攻の行動を止めるので、後攻の試行 (眠り / 凍結 / まひ / 命中) は先攻の技の結果を見て
/// から振る必要がある。先攻側は遅らせても分布は変わらない (先攻の試行は他の結果に依存しない)。
/// 遅らせた側の試行は `resolve_pending_attempt` が行動時点で振る。
fn flinch_roll_deferred(
  state : SwitchingGameState,
  is_me : Bool,
  action : ActionKind,
  team : Array[Combatant],
  opp_action : ActionKind,
  opp_team : Array[Combatant],
) -> Bool {
  let active = if is_me { state.my_active } else { state.opp_active }
  let recharge = if is_me {
    state.my_must_recharge[active]
  } else {
    state.opp_must_recharge[active]
  }
  let is_move = action_is_move(action)
  let opp_is_move = action_is_move(opp_action)
  if !is_move || !opp_is_move || recharge {
    return false
  }
  let opp_active = if is_me { state.opp_active } else { state.my_active }
  // ひるませる側の fresh。ねこだまし は Some(true) 以外では実効確率 0 なので遅らせない。
  // はやてがえし は相手の選択の実効優先度が > 0 でないと失敗するので、そのときは遅らせない。
  let flincher_fresh = if is_me { state.opp_fresh } else { state.my_fresh }
  let target_mv = action_move_of(team, active, action)
  let target_hp = if is_me { state.my_hps[active] } else { state.opp_hps[active] }
  let target_megaed = if is_me { state.my_megaed } else { state.opp_megaed }
  let target_mega = active < target_megaed.length() && target_megaed[active]
  let target_eff = effective_combatant(team[active], target_mega)
  match action_move_of(opp_team, opp_active, opp_action) {
    Some(mv) =>
      flinch_chance_vs_choice(
        mv,
        flincher_fresh,
        target_mv,
        foe_ability=target_eff.ability,
        foe_hp=target_hp,
        foe_max_hp=combatant_max_hp(target_eff),
      ) > 0
    None => false
  }
}

///|
/// 行動時点で振る試行 (保留) の判定。こおり (`freeze_roll_deferred`) かひるみ
/// (`flinch_roll_deferred`) のどちらかで遅らせる。
fn attempt_roll_deferred(
  state : SwitchingGameState,
  is_me : Bool,
  action : ActionKind,
  team : Array[Combatant],
  opp_action : ActionKind,
  opp_team : Array[Combatant],
) -> Bool {
  freeze_roll_deferred(state, is_me, action, team, opp_action, opp_team) ||
  flinch_roll_deferred(state, is_me, action, team, opp_action, opp_team) ||
  confusion_roll_deferred(state, is_me, action, team, opp_action, opp_team) ||
  attract_roll_deferred(state, is_me, action, team, opp_action, opp_team)
}

///|
/// ターン内ひるみフラグを両サイドとも false に戻す (ひるみは持ち越さない)。
fn clear_turn_flinch(state : SwitchingGameState) -> SwitchingGameState {
  if !state.my_flinched && !state.opp_flinched {
    state
  } else {
    { ..state, my_flinched: false, opp_flinched: false }
  }
}

///|
/// ふくつのこころ: ひるみで行動を止められた側の素早さランクを +1 する (`clamp_rank_for`)。
/// 発火条件は `flinched_outcomes` の第 3 要素 (行動前にひるみが効いた枝) に限る。
fn ws_mirror_flinch(
  ws : TurnWorkspace,
  is_me : Bool,
  before : Array[Int],
  my_team : Array[Combatant],
  opp_team : Array[Combatant],
) -> TurnWorkspace {
  let my_ranks = ws.my_ranks.copy()
  let opp_ranks = ws.opp_ranks.copy()
  let my_c = ws.my_item_consumed.copy()
  let opp_c = ws.opp_item_consumed.copy()
  let before_my = if is_me { before } else { my_ranks.copy() }
  let before_opp = if is_me { opp_ranks.copy() } else { before }
  copy_rises_both(
    before_my, my_ranks, my_team, ws.my_active, ws.my_hps, my_c,
    before_opp, opp_ranks, opp_team, ws.opp_active, ws.opp_hps, opp_c,
  )
  { ..ws, my_ranks, opp_ranks, my_item_consumed: my_c, opp_item_consumed: opp_c }
}

///|
fn ws_with_flinch_speed_boost(
  ws : TurnWorkspace,
  is_me : Bool,
  ability : String,
) -> TurnWorkspace {
  if !ability_flinch_speed_boost(ability) {
    return ws
  }
  if is_me {
    let my_ranks = ws.my_ranks.copy()
    my_ranks[4] = clamp_rank_for(ability, my_ranks[4] + 1)
    { ..ws, my_ranks }
  } else {
    let opp_ranks = ws.opp_ranks.copy()
    opp_ranks[4] = clamp_rank_for(ability, opp_ranks[4] + 1)
    { ..ws, opp_ranks }
  }
}

///|
/// `ws` の指定スロットの状態だけを差し替えた workspace (配列は複製)。
fn ws_with_status(
  ws : TurnWorkspace,
  is_me : Bool,
  slot : Int,
  st : @model.StatusCondition,
) -> TurnWorkspace {
  if is_me {
    let my_status = ws.my_status.copy()
    my_status[slot] = st
    { ..ws, my_status }
  } else {
    let opp_status = ws.opp_status.copy()
    opp_status[slot] = st
    { ..ws, opp_status }
  }
}

///|
/// 保留した試行 (こおり / ひるみ) を行動時点で解決する (DP)。`ws` は行動者の行動前 workspace
/// (先攻の技の結果を反映済み)。
/// - ひるみが成立している (`ws` の当該サイドの `*_flinched`): 命中判定なしの `flinched_outcomes`。
///   行動はしない。ふくつのこころ が発火するなら素早さ +1。
/// - ひるみなし: 解凍抽選 (`per_side_attempt`: 凍っていれば 25% / 3 回目は確定、defrost 技は
///   解凍のみ) と命中判定を行い、行動した枝は `resolve_attacker_leg`、行動しなかった枝は状態だけ
///   更新する。外れた枝は崩れ技 / てっていこうせん の自傷を行動者に適用する (`with_miss_self_loss`)。
/// `pre_state` は命中判定の基準 (ターン頭の状態。`attempt_accuracy` と同じ)。
fn resolve_pending_attempt(
  ws_in : TurnWorkspace,
  is_me : Bool,
  mv : @model.Move,
  mv_idx : Int,
  mega_now : Bool,
  def_mega_now : Bool,
  pre_state : SwitchingGameState,
  my_team : Array[Combatant],
  opp_team : Array[Combatant],
  dmg_cache : DamageCache,
  foe_move : @model.Move?,
  pivot_bench? : Int = -1,
  my_team_base? : Array[Combatant] = [],
  opp_team_base? : Array[Combatant] = [],
  defender_acted? : Bool = false,
) -> Array[(Double, SwitchingGameState)] {
  // フラグが 0 のときは同じ workspace。ひんしの付与元だけ 0 にする。
  let ws = scrub_attract_workspace(ws_in)
  let slot = if is_me { ws.my_active } else { ws.opp_active }
  let user_team = if is_me { my_team } else { opp_team }
  let status_now = if is_me { ws.my_status[slot] } else { ws.opp_status[slot] }
  let flinched = if is_me { ws.my_flinched } else { ws.opp_flinched }
  let thaws = freeze_move_thaws_user(pre_state, is_me, user_team, UseMove(mv_idx))
  let result : Array[(Double, SwitchingGameState)] = []
  if flinched {
    // ひるみ成立: 行動しない (命中判定なし)。眠り / 凍結の継続はひるみより先に効く。
    let outs = flinched_outcomes(status_now, thaws)
    for i = 0; i < outs.length(); i = i + 1 {
      let (p, post, steadfast) = outs[i]
      let ws_o = ws_with_status(ws, is_me, slot, post)
      let holder_ability = holder_ability_of(
        pre_state,
        is_me,
        slot,
        user_team,
      )
      let before_rise = if steadfast && ws.stat_herb_live != 0 {
        if is_me { ws_o.my_ranks.copy() } else { ws_o.opp_ranks.copy() }
      } else {
        []
      }
      let ws_f = if steadfast {
        ws_with_flinch_speed_boost(ws_o, is_me, holder_ability)
      } else {
        ws_o
      }
      let ws_h = if before_rise.length() == 0 {
        ws_f
      } else {
        ws_mirror_flinch(ws_f, is_me, before_rise, my_team, opp_team)
      }
      result.push((p, ws_to_state(ws_h, bump_turn=false)))
    }
    return result
  }
  // メロメロはひるみの後、まひ / こんらんの前。フラグが無い、または確定で眠っている
  // ときは下の既存ループのまま (加算順を変えない)。
  if attract_live_ws(ws, is_me) && !confusion_held_through_sleep(status_now) {
    return resolve_while_attracted(
      ws, is_me, mv, mv_idx, mega_now, def_mega_now, pre_state, my_team, opp_team,
      dmg_cache, foe_move, pivot_bench~, my_team_base~, opp_team_base~, defender_acted~,
    )
  }
  resolve_pending_after_flinch(
    ws, is_me, mv, mv_idx, mega_now, def_mega_now, pre_state, my_team, opp_team,
    dmg_cache, foe_move, pivot_bench~, my_team_base~, opp_team_base~, defender_acted~,
  )
}

///|
/// ひるみとメロメロのあとの試行。こんらん、それからまひ・命中。
/// メロメロが無いときの本体。ここは従来のループのまま。
fn resolve_pending_after_flinch(
  ws : TurnWorkspace,
  is_me : Bool,
  mv : @model.Move,
  mv_idx : Int,
  mega_now : Bool,
  def_mega_now : Bool,
  pre_state : SwitchingGameState,
  my_team : Array[Combatant],
  opp_team : Array[Combatant],
  dmg_cache : DamageCache,
  foe_move : @model.Move?,
  pivot_bench? : Int = -1,
  my_team_base? : Array[Combatant] = [],
  opp_team_base? : Array[Combatant] = [],
  defender_acted? : Bool = false,
) -> Array[(Double, SwitchingGameState)] {
  let slot = if is_me { ws.my_active } else { ws.opp_active }
  let user_team = if is_me { my_team } else { opp_team }
  let status_now = if is_me { ws.my_status[slot] } else { ws.opp_status[slot] }
  let thaws = freeze_move_thaws_user(pre_state, is_me, user_team, UseMove(mv_idx))
  let acc = if is_me {
    attempt_accuracy(
      pre_state, UseMove(mv_idx), true, my_team, opp_team,
      attacker_mega_trigger=mega_now, defender_mega_trigger=def_mega_now,
    )
  } else {
    attempt_accuracy(
      pre_state, UseMove(mv_idx), false, opp_team, my_team,
      attacker_mega_trigger=mega_now, defender_mega_trigger=def_mega_now,
    )
  }
  let result : Array[(Double, SwitchingGameState)] = []
  // こんらんはひるみの後、まひの前。カウンタ 0 のときは従来のループのまま。
  // 確定で眠っている / ねむる途中はカウンタを進めず、同じループに落とす。
  let ctime = if is_me { ws.my_confusion } else { ws.opp_confusion }
  if ctime > 0 && !confusion_held_through_sleep(status_now) {
    return resolve_while_confused(
      ws, is_me, mv, mv_idx, mega_now, def_mega_now, pre_state, my_team, opp_team,
      dmg_cache, foe_move, pivot_bench~, my_team_base~, opp_team_base~, defender_acted~,
    )
  }
  for o in per_side_attempt(status_now, false, UseMove(mv_idx), acc, thaws_user=thaws) {
    let s_o = ws_to_state(ws_with_status(ws, is_me, slot, o.post_status), bump_turn=false)
    if o.acts {
      // 解凍して命中: 技は通常どおり解決する (解凍後の状態で。こおりの燃焼等は無関係)。
      for leg in resolve_attacker_leg(
        ws_from_state(s_o), is_me, mv, mv_idx, mega_now, def_mega_now, false,
        my_team, opp_team, dmg_cache, foe_move, pivot_bench~, my_team_base~,
        opp_team_base~,
        defender_acted~,
      ) {
        let (p, s) = leg
        result.push((o.prob * p, s))
      }
    } else {
      // 行動しない (凍結の継続 / 解凍した上での外れ)。外れは自傷のみ残す。
      let s_m = if o.miss {
        with_miss_self_loss(s_o, is_me, slot, user_team, mv)
      } else {
        s_o
      }
      // 壊す技の外れ。壁が無いときは同じ state。
      result.push((o.prob, shatter_defender_state(s_m, is_me, mv)))
    }
  }
  result
}

///|
/// Snapshot of the mutable per-turn buffers handed off between the first and
/// second attacker. All arrays are defensively copied on entry; callers treat
/// `advance_turn` as the only way to freeze this snapshot into a `SwitchingGameState`.
priv struct TurnWorkspace {
  my_active : Int
  opp_active : Int
  my_hps : Array[Int]
  opp_hps : Array[Int]
  my_ranks : Array[Int]
  opp_ranks : Array[Int]
  my_megaed : Array[Bool]
  opp_megaed : Array[Bool]
  my_mega_used : Bool
  opp_mega_used : Bool
  my_status : Array[@model.StatusCondition]
  opp_status : Array[@model.StatusCondition]
  my_must_recharge : Array[Bool]
  opp_must_recharge : Array[Bool]
  my_crit_boost : Array[Int]
  opp_crit_boost : Array[Int]
  my_item_consumed : Array[Bool]
  opp_item_consumed : Array[Bool]
  my_item_override : Array[String?]
  opp_item_override : Array[String?]
  // ばけのかわ per-slot 消費フラグ (SwitchingGameState と同構造)。ws round-trip
  // で保持する。書き込みは apply_damage_variants_fanout 側、Switch でリセット
  // しない (1 戦闘 1 回のみ)。
  my_disguise_busted : Array[Bool]
  opp_disguise_busted : Array[Bool]
  my_flinched : Bool
  opp_flinched : Bool
  // SwitchingGameState のこんらんカウンタ。ws round-trip で落とさない。
  my_confusion : Int
  opp_confusion : Int
  // SwitchingGameState のメロメロ。ws round-trip で落とさない。0 / 1。
  my_attract : Int
  opp_attract : Int
  // SwitchingGameState のバインド残ターン。ws round-trip で落とさない。0 は未付与。
  my_bind : Int
  opp_bind : Int
  // こだわりスカーフの技固定。-1 は未固定。ws round-trip で落とさない。
  my_choice : Int
  opp_choice : Int
  // SwitchingGameState の 2ターン技ロック。ws round-trip で落とさない。
  my_two_turn : Int
  opp_two_turn : Int
  // まもる系。ws round-trip で落とさない。0 は未使用。
  my_stall : Int
  opp_stall : Int
  my_protect : Int
  opp_protect : Int
  // 壁の残りターン。ws round-trip で落とさない。0 は無し。
  my_reflect : Int
  opp_reflect : Int
  my_light : Int
  opp_light : Int
  my_aurora : Int
  opp_aurora : Int
  // 設置。ws round-trip で落とさない。0 は無し。詳細は hazard.mbt。
  my_stealth : Int
  opp_stealth : Int
  my_spikes : Int
  opp_spikes : Int
  my_toxic : Int
  opp_toxic : Int
  my_web : Int
  opp_web : Int
  // SwitchingGameState のほろびカウント。ws round-trip で落とさない。0 は未付与。
  my_perish : Int
  opp_perish : Int
  my_sub : Int
  opp_sub : Int
  // ターン開始時の ねこだまし / であいがしら 初行動フラグ。行動の成否では途中更新しない。
  my_fresh : Bool?
  opp_fresh : Bool?
  my_moves_used : Array[Int]
  opp_moves_used : Array[Int]
  // Stage 2 (healing-moves plan): mirror the new state fields so
  // `ws_from_state` / `ws_to_state` preserve healing infrastructure across
  // workspace round-trips. Stage 2 keeps them at no-op defaults.
  weather : @model.Weather
  weather_turns_left : Int
  my_leech_seeded : Array[Bool]
  opp_leech_seeded : Array[Bool]
  // per-slot Protean/Libero ロックタイプ。""=未発動、型名=ロック中。
  // switch-out と mega でリセット（後段）。
  my_protean_locked : Array[String]
  opp_protean_locked : Array[String]
  my_wish_turns : Int
  opp_wish_turns : Int
  // Stage D (field semantics): mirror state.field / state.field_turns_left so
  // workspace round-trips preserve terrain. Stage D keeps them at no-op
  // defaults; Move.field_set consumption and EOT counter tick land in Stage E.
  field : @model.Field
  field_turns_left : Int
  // SwitchingGameState と同じ slot ごとのもらいび状態。ws round-trip で落とさない。
  my_flash_fire : Array[Bool]
  opp_flash_fire : Array[Bool]
  my_traced : Array[String]
  opp_traced : Array[String]
  turn : Int
  stat_herb_live : Int
}

///|
fn ws_from_state(state : SwitchingGameState) -> TurnWorkspace {
  {
    my_active: state.my_active,
    opp_active: state.opp_active,
    my_hps: state.my_hps.copy(),
    opp_hps: state.opp_hps.copy(),
    my_ranks: state.my_ranks.copy(),
    opp_ranks: state.opp_ranks.copy(),
    my_megaed: state.my_megaed.copy(),
    opp_megaed: state.opp_megaed.copy(),
    my_mega_used: state.my_mega_used,
    opp_mega_used: state.opp_mega_used,
    my_status: state.my_status.copy(),
    opp_status: state.opp_status.copy(),
    my_must_recharge: state.my_must_recharge.copy(),
    my_crit_boost: state.my_crit_boost.copy(),
    opp_must_recharge: state.opp_must_recharge.copy(),
    opp_crit_boost: state.opp_crit_boost.copy(),
    my_item_consumed: state.my_item_consumed.copy(),
    opp_item_consumed: state.opp_item_consumed.copy(),
    my_item_override: state.my_item_override.copy(),
    opp_item_override: state.opp_item_override.copy(),
    my_disguise_busted: state.my_disguise_busted.copy(),
    opp_disguise_busted: state.opp_disguise_busted.copy(),
    my_flinched: state.my_flinched,
    opp_flinched: state.opp_flinched,
    my_confusion: state.my_confusion,
    opp_confusion: state.opp_confusion,
    my_attract: state.my_attract,
    opp_attract: state.opp_attract,
    my_bind: state.my_bind,
    opp_bind: state.opp_bind,
    my_choice: state.my_choice,
    opp_choice: state.opp_choice,
    my_two_turn: state.my_two_turn,
    opp_two_turn: state.opp_two_turn,
    my_stall: state.my_stall,
    opp_stall: state.opp_stall,
    my_protect: state.my_protect,
    opp_protect: state.opp_protect,
    my_reflect: state.my_reflect,
    opp_reflect: state.opp_reflect,
    my_light: state.my_light,
    opp_light: state.opp_light,
    my_aurora: state.my_aurora,
    opp_aurora: state.opp_aurora,
    my_stealth: state.my_stealth,
    opp_stealth: state.opp_stealth,
    my_spikes: state.my_spikes,
    opp_spikes: state.opp_spikes,
    my_toxic: state.my_toxic,
    opp_toxic: state.opp_toxic,
    my_web: state.my_web,
    opp_web: state.opp_web,
    my_perish: state.my_perish,
    opp_perish: state.opp_perish,
    my_sub: state.my_sub,
    opp_sub: state.opp_sub,
    my_fresh: state.my_fresh,
    opp_fresh: state.opp_fresh,
    my_moves_used: state.my_moves_used.copy(),
    opp_moves_used: state.opp_moves_used.copy(),
    weather: state.weather,
    weather_turns_left: state.weather_turns_left,
    my_leech_seeded: state.my_leech_seeded.copy(),
    opp_leech_seeded: state.opp_leech_seeded.copy(),
    my_protean_locked: state.my_protean_locked.copy(),
    opp_protean_locked: state.opp_protean_locked.copy(),
    my_wish_turns: state.my_wish_turns,
    opp_wish_turns: state.opp_wish_turns,
    field: state.field,
    field_turns_left: state.field_turns_left,
    my_flash_fire: state.my_flash_fire.copy(),
    opp_flash_fire: state.opp_flash_fire.copy(),
    my_traced: state.my_traced.copy(),
    opp_traced: state.opp_traced.copy(),
    turn: state.turn,
    stat_herb_live: state.stat_herb_live,
  }
}

///|
fn ws_to_state(ws : TurnWorkspace, bump_turn~ : Bool) -> SwitchingGameState {
  {
    my_active: ws.my_active,
    opp_active: ws.opp_active,
    my_hps: ws.my_hps.copy(),
    opp_hps: ws.opp_hps.copy(),
    my_ranks: ws.my_ranks.copy(),
    opp_ranks: ws.opp_ranks.copy(),
    my_mega_used: ws.my_mega_used,
    opp_mega_used: ws.opp_mega_used,
    my_megaed: ws.my_megaed.copy(),
    opp_megaed: ws.opp_megaed.copy(),
    my_status: ws.my_status.copy(),
    opp_status: ws.opp_status.copy(),
    my_must_recharge: ws.my_must_recharge.copy(),
    my_crit_boost: ws.my_crit_boost.copy(),
    opp_must_recharge: ws.opp_must_recharge.copy(),
    opp_crit_boost: ws.opp_crit_boost.copy(),
    my_item_consumed: ws.my_item_consumed.copy(),
    opp_item_consumed: ws.opp_item_consumed.copy(),
    my_item_override: ws.my_item_override.copy(),
    opp_item_override: ws.opp_item_override.copy(),
    my_disguise_busted: ws.my_disguise_busted.copy(),
    opp_disguise_busted: ws.opp_disguise_busted.copy(),
    my_flinched: ws.my_flinched,
    opp_flinched: ws.opp_flinched,
    my_confusion: ws.my_confusion,
    opp_confusion: ws.opp_confusion,
    my_attract: ws.my_attract,
    opp_attract: ws.opp_attract,
    my_bind: ws.my_bind,
    opp_bind: ws.opp_bind,
    my_choice: ws.my_choice,
    opp_choice: ws.opp_choice,
    my_two_turn: ws.my_two_turn,
    opp_two_turn: ws.opp_two_turn,
    my_stall: ws.my_stall,
    opp_stall: ws.opp_stall,
    my_protect: ws.my_protect,
    opp_protect: ws.opp_protect,
    my_reflect: ws.my_reflect,
    opp_reflect: ws.opp_reflect,
    my_light: ws.my_light,
    opp_light: ws.opp_light,
    my_aurora: ws.my_aurora,
    opp_aurora: ws.opp_aurora,
    my_stealth: ws.my_stealth,
    opp_stealth: ws.opp_stealth,
    my_spikes: ws.my_spikes,
    opp_spikes: ws.opp_spikes,
    my_toxic: ws.my_toxic,
    opp_toxic: ws.opp_toxic,
    my_web: ws.my_web,
    opp_web: ws.opp_web,
    my_perish: ws.my_perish,
    opp_perish: ws.opp_perish,
    my_sub: ws.my_sub,
    opp_sub: ws.opp_sub,
    my_fresh: ws.my_fresh,
    opp_fresh: ws.opp_fresh,
    my_moves_used: ws.my_moves_used.copy(),
    opp_moves_used: ws.opp_moves_used.copy(),
    weather: ws.weather,
    weather_turns_left: ws.weather_turns_left,
    my_leech_seeded: ws.my_leech_seeded.copy(),
    opp_leech_seeded: ws.opp_leech_seeded.copy(),
    my_protean_locked: ws.my_protean_locked.copy(),
    opp_protean_locked: ws.opp_protean_locked.copy(),
    my_wish_turns: ws.my_wish_turns,
    opp_wish_turns: ws.opp_wish_turns,
    field: ws.field,
    field_turns_left: ws.field_turns_left,
    my_flash_fire: ws.my_flash_fire.copy(),
    opp_flash_fire: ws.opp_flash_fire.copy(),
    my_traced: ws.my_traced.copy(),
    opp_traced: ws.opp_traced.copy(),
    turn: if bump_turn {
      ws.turn + 1
    } else {
      ws.turn
    },
    stat_herb_live: ws.stat_herb_live,
  }
}

///|
/// Stage G-3: サイコフィールド は地面にいる防御側への priority>0 技を無効化
/// する (Gen9 mainline)。block 対象なら true を返す — 呼び出し側は damage=0,
/// post-hit fanout なし, status 付与なしで単一 leaf を返す。priority<=0 /
/// Field != Psychic / 非 grounded defender では false。
///
/// Gen9 仕様: サイコフィールドの効果テキスト "地面にいるポケモンに対して
/// 優先度の高い技を受け付けない"。Helping Hand 等の補助 priority>0 も同様に
/// 無効 (Showdown 実装と一致)。pkdx は 1v1 / シングル選出 なので単体技のみが
/// 対象 (全体技 Perish Song / Flower Shield / Rototiller は priority=0)。
///
/// grounded SSoT は `@damage.is_grounded` (Stage F-1)。defender mega 後の
/// type/ability/item を反映するため `effective_combatant` 経由で評価する
/// (Mega Gengar はメガ後にふゆうが消えて grounded になり block を受ける、等)。
///
/// 注意: 現状は priority>0 を一律 block する。これは相手対象の攻撃技には
/// 正しいが、self-target priority 技 (将来モデル化する場合) は本来 Psychic の
/// 影響を受けない。target semantics をモデル化した時点で「相手対象技のみ」に
/// 絞る余地がある。
fn psychic_blocks_priority(
  field : @model.Field,
  move_priority : Int,
  defender : Combatant,
  defender_megaed : Bool,
  attacker_ability? : String = "",
) -> Bool {
  if move_priority <= 0 {
    return false
  }
  match field {
    @model.Field::Psychic => {
      let def_eff = effective_combatant(defender, defender_megaed)
      @damage.is_grounded(
        type1=def_eff.pokemon.type1,
        type2=def_eff.pokemon.type2,
        ability=defender_ability_for_move(attacker_ability, def_eff.ability),
        item=def_eff.item,
      )
    }
    _ => false
  }
}

///|
/// 変化技が実効の受け手に効かないときの単一 leaf。Protean と自爆、崩れ、
/// てっていこうせんだけが残る (`with_immune_effects` と同じ残り方)。
/// 吸収は `status_move_fails_on_foe` が false なので、ここには来ない。
/// `None` のとき呼び出し側は従来の解決に進む。
fn status_move_fail_state(
  state : SwitchingGameState,
  attacker_is_me : Bool,
  attacker_slot : Int,
  defender_slot : Int,
  attacker_team : Array[Combatant],
  defender_team : Array[Combatant],
  mv : @model.Move,
  defender_hp : Int,
) -> SwitchingGameState? {
  match effective_hit_pair(
    state,
    attacker_is_me,
    attacker_slot,
    defender_slot,
    attacker_team,
    defender_team,
    false,
    false,
  ) {
    None => None
    Some((atk, def)) =>
      if status_move_fails_on_foe(atk, mv, def, state.weather, field=state.field) ||
        substitute_blocks_status(state, attacker_is_me, atk.ability, mv) ||
        (
          is_parting_shot(mv.name) &&
          parting_shot_soundproof_blocks(atk.ability, def.ability)
        ) {
        Some(
          with_max_hp_recoil(
            with_crash_damage(
              with_immune_effects(
                state,
                attacker_is_me,
                attacker_slot,
                attacker_team,
                mv,
              ),
              attacker_is_me,
              attacker_slot,
              attacker_team,
              mv,
            ),
            attacker_is_me,
            attacker_slot,
            attacker_team,
            mv,
            defender_hp > 0,
          ),
        )
      } else {
        None
      }
  }
}

///|
/// Resolve one attacker's move leg: apply damage, update ranks, fan out the
/// attacker's status effect onto the target. Mutates the caller's workspace
/// for damage / rank changes but produces the status branches as new states
/// (turn unchanged — caller advances the turn when finalising).
fn resolve_attacker_leg(
  ws : TurnWorkspace,
  attacker_is_me : Bool,
  attacker_move : @model.Move,
  attacker_mv_idx : Int,
  attacker_mega_now : Bool,
  defender_mega_now : Bool,
  attacker_burn : Bool,
  my_team : Array[Combatant],
  opp_team : Array[Combatant],
  dmg_cache : DamageCache,
  foe_move : @model.Move?,
  pivot_bench? : Int = -1,
  my_team_base? : Array[Combatant] = [],
  opp_team_base? : Array[Combatant] = [],
  defender_acted? : Bool = false,
) -> Array[(Double, SwitchingGameState)] {
  let my_team = live_roster(my_team, ws.my_item_consumed, item_override=ws.my_item_override)
  let opp_team = live_roster(opp_team, ws.opp_item_consumed, item_override=ws.opp_item_override)
  let attacker_for_tt = if attacker_is_me {
    my_team[ws.my_active]
  } else {
    opp_team[ws.opp_active]
  }
  let (ws, tt_phase) = apply_two_turn_to_ws(
    ws,
    attacker_is_me,
    attacker_move,
    attacker_mv_idx,
    attacker_for_tt,
    attacker_mega_now,
  )
  // Phase 2-E (#91): damage application + post-hit effects + 4 fanout は
  // apply_damage_variants_fanout に統合され、variant ごとに chance-node leaf
  // を生成する。workspace は damage 適用前の状態で state にスナップショット
  // する (apply_damage_variants_fanout が per-variant に HP/recoil を扱う)。
  let attacker_active = if attacker_is_me {
    ws.my_active
  } else {
    ws.opp_active
  }
  let defender_active = if attacker_is_me {
    ws.opp_active
  } else {
    ws.my_active
  }
  let attacker_ranks = if attacker_is_me { ws.my_ranks } else { ws.opp_ranks }
  let defender_ranks = if attacker_is_me { ws.opp_ranks } else { ws.my_ranks }
  let defender_hps = if attacker_is_me { ws.opp_hps } else { ws.my_hps }
  let atk_consumed_arr = if attacker_is_me {
    ws.my_item_consumed
  } else {
    ws.opp_item_consumed
  }
  let def_consumed_arr = if attacker_is_me {
    ws.opp_item_consumed
  } else {
    ws.my_item_consumed
  }
  let atk_consumed = if attacker_active < atk_consumed_arr.length() {
    atk_consumed_arr[attacker_active]
  } else {
    false
  }
  let def_consumed = if defender_active < def_consumed_arr.length() {
    def_consumed_arr[defender_active]
  } else {
    false
  }
  let pre_dmg_defender_hp = defender_hps[defender_active]
  let pre_damage_state = ws_to_state(ws, bump_turn=false)
  let tt_charge = match tt_phase {
    TtCharge => true
    _ => false
  }
  if tt_charge {
    return [(1.0, pre_damage_state)]
  }
  // まもるは攻撃ではない。姿隠しの外れやサイコフィールドより前に解決する。
  // まもる以外はこの if に入らない。
  if is_protect_move(attacker_move.name) {
    let protect_team = if attacker_is_me { my_team } else { opp_team }
    return protect_use_outcomes(
      pre_damage_state,
      attacker_is_me,
      attacker_active,
      protect_team,
      attacker_move,
    )
  }
  if is_substitute_move(attacker_move.name) {
    let sub_team = if attacker_is_me { my_team } else { opp_team }
    return substitute_use_outcomes(
      pre_damage_state,
      attacker_is_me,
      attacker_active,
      sub_team,
      attacker_move,
    )
  }
  let tt_def_lock = if attacker_is_me { ws.opp_two_turn } else { ws.my_two_turn }
  let tt_def_team = if attacker_is_me { opp_team } else { my_team }
  let tt_def_name = charged_vanish_name(tt_def_team, defender_active, tt_def_lock)
  // ほろびのうた以外は従来どおり姿隠しで技全体が不発。ほろびのうたは相手だけ外し、
  // 自分のカウントは下の perish_song_outcomes で付ける。
  let foe_vanished = tt_def_name != "" &&
    !two_turn_hits(attacker_move.name, tt_def_name)
  if foe_vanished && !is_perish_song(attacker_move.name) {
    return [(1.0, pre_damage_state)]
  }
  let attacker_team = if attacker_is_me { my_team } else { opp_team }
  let defender_team_eff = if attacker_is_me { opp_team } else { my_team }
  // Stage G-3: Psychic field blocks priority>0 moves against grounded
  // defenders — see `psychic_blocks_priority` for the Gen9 spec. blocked なら
  // 攻撃自体が無効: damage 適用も post-hit fanout もスキップし、単一 leaf
  // (確率 1.0) で pre_damage_state をそのまま返す。turn は resolve_moves 側で
  // advance するため bump_turn=false の pre_damage_state をそのまま使う。
  let def_megaed_arr = if attacker_is_me { ws.opp_megaed } else { ws.my_megaed }
  let def_is_mega = defender_active < def_megaed_arr.length() &&
    def_megaed_arr[defender_active]
  let atk_megaed_arr = if attacker_is_me { ws.my_megaed } else { ws.opp_megaed }
  let atk_is_mega = attacker_active < atk_megaed_arr.length() &&
    atk_megaed_arr[attacker_active]
  let atk_hp_arr = if attacker_is_me { ws.my_hps } else { ws.opp_hps }
  let atk_c = attacker_team[attacker_active]
  let atk_prio = combatant_move_priority(
    atk_c,
    attacker_move,
    atk_hp_arr[attacker_active],
    atk_is_mega,
  )
  if psychic_blocks_priority(
      ws.field,
      atk_prio,
      defender_team_eff[defender_active],
      def_is_mega,
      attacker_ability=effective_combatant(atk_c, atk_is_mega).ability,
    ) {
    return [(1.0, pre_damage_state)]
  }
  // ねこだまし / であいがしら: 登場後に技を使ったあと (`Some(false)`) は技自体が失敗する。
  // ダメージもひるみも付けない。`None` は未指定なのでここでは失敗させない。
  // 見るのは使用者の fresh。であいがしら にひるみは無い。
  let user_fresh = if attacker_is_me { ws.my_fresh } else { ws.opp_fresh }
  if fake_out_fails(attacker_move, user_fresh) ||
    first_impression_fails(attacker_move, user_fresh) {
    return [(1.0, pre_damage_state)]
  }
  // はやてがえし: 相手の選択の実効優先度が > 0 でなければ失敗する。ダメージもひるみも無い。
  let foe_eff = effective_combatant(
    defender_team_eff[defender_active],
    def_is_mega,
  )
  if upper_hand_fails(
      attacker_move,
      foe_move,
      foe_ability=foe_eff.ability,
      foe_hp=defender_hps[defender_active],
      foe_max_hp=combatant_max_hp(foe_eff),
    ) {
    return [(1.0, pre_damage_state)]
  }
  // 変化技が受け手に効かない (状態異常免疫 / 粉 / でんじはのタイプ無効 / いたずらごころ)。
  // 命中分岐は attempt 側で既に潰してある。ここは効果なし。Protean は残す。
  // サイコフィールド / ねこだまし / はやてがえしより後 (それらに Protean は付かない)。
  match status_move_fail_state(
    pre_damage_state,
    attacker_is_me,
    attacker_active,
    defender_active,
    attacker_team,
    defender_team_eff,
    attacker_move,
    pre_dmg_defender_hp,
  ) {
    Some(st) => return [(1.0, st)]
    None => ()
  }
  // ほろびのうたはまもるより前。音技一般はここを通らない。
  // サイコフィールド / 状態異常の不発より後なので、それらで技全体が落ちたときは付かない。
  if is_perish_song(attacker_move.name) {
    return perish_song_outcomes(
      pre_damage_state,
      attacker_is_me,
      attacker_active,
      defender_active,
      attacker_team,
      defender_team_eff,
      attacker_move,
      foe_vanished,
    )
  }
  // 相手がこのターンに守っているときだけ。旗が 0 なら従来のダメージ経路。
  let def_guard = if attacker_is_me { ws.opp_protect } else { ws.my_protect }
  let mut protect_quarter = false
  if def_guard != 0 {
    let atk_ab = effective_combatant(atk_c, atk_is_mega).ability
    match protect_interaction(def_guard, attacker_move, atk_ab) {
      PvBlock =>
        return [
          (
            1.0,
            protect_blocked_state(
              pre_damage_state,
              attacker_is_me,
              attacker_active,
              defender_active,
              attacker_team,
              attacker_move,
              def_guard,
              pre_dmg_defender_hp > 0,
            ),
          ),
        ]
      PvQuarter => protect_quarter = true
      PvBreak | PvThrough => ()
    }
  }
  // 壁を張る技だけ。まもるで防がれたときは上で return している。
  if is_screen_move(attacker_move.name) {
    return screen_use_outcomes(
      pre_damage_state,
      attacker_is_me,
      attacker_active,
      attacker_team,
      attacker_move,
      atk_consumed,
    )
  }
  // 設置を張る技だけ。まもるで防がれたときは上で return している。
  if is_hazard_setter(attacker_move.name) {
    return hazard_set_outcomes(
      pre_damage_state,
      attacker_is_me,
      attacker_active,
      defender_active,
      attacker_team,
      defender_team_eff,
      attacker_move,
    )
  }
  // 壊す技で受け側に壁があるときだけ割る。無いときは同じ workspace / state。
  // きりばらいは相手側に設置があるときだけ外す。0 なら #243 の壁だけ。
  let hazard_cleared = attacker_move.name == "きりばらい" &&
    defender_has_hazard_ws(ws, attacker_is_me)
  let screen_broken = breaks_screens(attacker_move.name) &&
    defender_has_screen(ws, attacker_is_me)
  let ws_hit = if screen_broken {
    let cleared = clear_defender_screens_ws(ws, attacker_is_me)
    if hazard_cleared {
      clear_defender_hazards_ws(cleared, attacker_is_me)
    } else {
      cleared
    }
  } else if hazard_cleared {
    clear_defender_hazards_ws(ws, attacker_is_me)
  } else {
    ws
  }
  let hit_state = if screen_broken || hazard_cleared {
    ws_to_state(ws_hit, bump_turn=false)
  } else {
    pre_damage_state
  }
  // Protean/Libero: 攻撃側スロットの type は変化後タイプ (attacker STAB) に、
  // 被弾側スロットの type は変化後タイプ (防御相性) に override する。攻撃側の
  // 配列は attacker_is_me で決まり、被弾側はその逆。index は active スロット。
  let atk_locked_arr = if attacker_is_me {
    ws.my_protean_locked
  } else {
    ws.opp_protean_locked
  }
  let def_locked_arr = if attacker_is_me {
    ws.opp_protean_locked
  } else {
    ws.my_protean_locked
  }
  let atk_protean_locked = if attacker_active < atk_locked_arr.length() {
    atk_locked_arr[attacker_active]
  } else {
    ""
  }
  let def_protean_locked = if defender_active < def_locked_arr.length() {
    def_locked_arr[defender_active]
  } else {
    ""
  }
  // ばけのかわ: 被弾側 slot が ばけのかわ intact なら初段ブロック + chip を
  // damage transform で反映する (`disguise_intact_of` が SSoT)。pre_damage_state
  // は ws から round-trip 済みで disguise_busted を保持している。
  let def_disguise_intact = disguise_intact_of(
    pre_damage_state,
    attacker_is_me,
    defender_team_eff,
    defender_active,
    attacker_ability=effective_combatant(atk_c, atk_is_mega).ability,
  )
  let (atk_flash_fire, def_flash_fire) = side_flash_fire(
    ws.my_flash_fire,
    ws.opp_flash_fire,
    attacker_is_me,
    attacker_active,
    defender_active,
  )
  let (def_reflect, def_light, def_aurora) = if attacker_is_me {
    (ws_hit.opp_reflect, ws_hit.opp_light, ws_hit.opp_aurora)
  } else {
    (ws_hit.my_reflect, ws_hit.my_light, ws_hit.my_aurora)
  }
  let hit_wall = screen_wall(
    def_reflect,
    def_light,
    def_aurora,
    attacker_move.category,
    effective_combatant(atk_c, atk_is_mega).ability,
    attacker_move.name,
  )
  let outcomes_raw = damage_variants_cached(
    dmg_cache,
    attacker_is_me,
    attacker_active,
    attacker_ranks,
    defender_active,
    defender_ranks,
    attacker_mv_idx,
    my_team,
    opp_team,
    atk_mega=attacker_mega_now,
    def_mega=defender_mega_now,
    atk_burn=attacker_burn,
    atk_item_consumed=atk_consumed,
    def_item_consumed=def_consumed,
    weather=ws.weather,
    field=ws.field,
    atk_protean_locked~,
    def_protean_locked~,
    def_disguise_intact~,
    atk_flash_fire~,
    def_flash_fire~,
    wall=hit_wall,
    atk_crit_boost=crit_boost_at(
      if attacker_is_me { ws.my_crit_boost } else { ws.opp_crit_boost },
      attacker_active,
    ),
    def_poisoned=is_poisoned_at(
      if attacker_is_me { ws.opp_status } else { ws.my_status },
      defender_active,
    ),
    atk_hp=if attacker_is_me { ws.my_hps[ws.my_active] } else { ws.opp_hps[ws.opp_active] },
    def_hp=pre_dmg_defender_hp,
  )
  let scaled = scale_two_turn_outcomes(
    outcomes_raw, attacker_move.name, ws.weather, tt_def_name,
  )
  let outcomes = if protect_quarter {
    scale_protect_quarter(scaled)
  } else {
    scaled
  }
  let holder_sub = if attacker_is_me { ws.opp_sub } else { ws.my_sub }
  let atk_ability = effective_combatant(atk_c, atk_is_mega).ability
  if attacker_move.category != @model.Status &&
    substitute_blocks_hit(holder_sub, atk_ability, attacker_move) {
    let sub_leaves = substitute_hit_leaves(
      hit_state,
      outcomes,
      attacker_is_me,
      attacker_active,
      defender_active,
      attacker_move,
      attacker_team,
      defender_team_eff,
      pre_dmg_defender_hp,
      dmg_cache.extra_live,
      pivot_bench,
      my_team_base,
      opp_team_base,
    )
    let after_protect_sub = if protect_quarter {
      map_protect_contact(
        sub_leaves,
        attacker_is_me,
        attacker_active,
        attacker_team,
        attacker_move,
        def_guard,
      )
    } else {
      sub_leaves
    }
    return hazard_after_hit_leaves(
      after_protect_sub,
      attacker_is_me,
      attacker_active,
      defender_active,
      attacker_team,
      defender_team_eff,
      attacker_move,
      atk_ability,
    )
  }
  let leaves = apply_damage_variants_fanout(
    hit_state,
    outcomes,
    attacker_is_me~,
    attacker_active~,
    defender_active~,
    attacker_move~,
    attacker_team~,
    defender_team=defender_team_eff,
    pre_dmg_defender_hp~,
    extra_live=dmg_cache.extra_live,
    pivot_bench~,
    my_team_base~,
    opp_team_base~,
  )
  let after_protect = if protect_quarter {
    map_protect_contact(
      leaves,
      attacker_is_me,
      attacker_active,
      attacker_team,
      attacker_move,
      def_guard,
    )
  } else {
    leaves
  }
  let def_eff_for_knock = effective_combatant(
    defender_team_eff[defender_active],
    def_is_mega,
  )
  let after_items = item_hit_leaves(
    after_protect,
    outcomes,
    attacker_is_me,
    attacker_active,
    defender_active,
    effective_combatant(atk_c, atk_is_mega),
    def_eff_for_knock,
    attacker_move,
    defender_acted,
  )
  // 設置でも除去でもない技は同じ配列を返す。
  hazard_after_hit_leaves(
    after_items,
    attacker_is_me,
    attacker_active,
    defender_active,
    attacker_team,
    defender_team_eff,
    attacker_move,
    effective_combatant(atk_c, atk_is_mega).ability,
  )
}

///|
/// Resolve a turn where both sides use a move, with proper damage recomputation
/// after the first actor's stat boosts. `my_first` determines action order.
///
/// Status effects inflicted by the faster attacker are applied **before** the
/// slower attacker's move resolves, so same-turn effects are honoured:
/// - A faster Will-O-Wisp halves the slower target's physical attack on the
///   same turn (the second-leg damage calc reads the post-fanout burn flag).
/// - A faster Spore / Hypnosis prevents the slower target from acting on the
///   turn the sleep lands.
///
/// `my_mega_now` / `opp_mega_now` capture whether each side is **currently
/// running on mega stats** this turn. This is the union of "was already megaed
/// going into the turn" and "chose a Mega action this turn". Mega state is
/// carried on the returned state via `my_megaed` / `opp_megaed`, with the
/// side-level `*_mega_used` flag handled upstream in `transition_with_cache`.
fn resolve_moves(
  state : SwitchingGameState,
  mi : Int,
  mj : Int,
  my_first : Bool,
  my_mega_now : Bool,
  opp_mega_now : Bool,
  my_team : Array[Combatant],
  opp_team : Array[Combatant],
  dmg_cache : DamageCache,
  my_pending? : Bool = false,
  opp_pending? : Bool = false,
  my_pivot? : Int = -1,
  opp_pivot? : Int = -1,
  my_team_base? : Array[Combatant] = [],
  opp_team_base? : Array[Combatant] = [],
) -> Array[(Double, SwitchingGameState)] {
  let ws = ws_from_state(state)
  if my_mega_now {
    ws.my_megaed[state.my_active] = true
    // Stage 5: mega は Protean ロックを解除し再発動可能にする (= 引っ込めて
    // 出し直しと等価)。このリセットは resolve_attacker_leg の damage 呼び出し
    // (ws.my_protean_locked を読む) より前に走るため、mega 発動技は
    // protean_consumed=false で STAB を得て、その後 with_post_hit_effects が
    // 新しいタイプで再ロックする。
    if state.my_active < ws.my_protean_locked.length() {
      ws.my_protean_locked[state.my_active] = ""
    }
  }
  if opp_mega_now {
    ws.opp_megaed[state.opp_active] = true
    if state.opp_active < ws.opp_protean_locked.length() {
      ws.opp_protean_locked[state.opp_active] = ""
    }
  }
  let ws : TurnWorkspace = {
    ..ws,
    my_mega_used: ws.my_mega_used || my_mega_now,
    opp_mega_used: ws.opp_mega_used || opp_mega_now,
  }
  let mv_me = my_team[state.my_active].moves[mi]
  let mv_opp = opp_team[state.opp_active].moves[mj]
  let pre_my_burn = is_burned(state.my_status[state.my_active])
  let pre_opp_burn = is_burned(state.opp_status[state.opp_active])
  let (
    first_is_me,
    first_move,
    first_mv_idx,
    first_pre_burn,
    first_mega_now,
    first_def_mega_now,
    second_is_me,
    second_move,
    second_mv_idx,
    second_mega_now,
    second_def_mega_now,
  ) = if my_first {
    (
      true, mv_me, mi, pre_my_burn, my_mega_now, opp_mega_now, false, mv_opp, mj,
      opp_mega_now, my_mega_now,
    )
  } else {
    (
      false, mv_opp, mj, pre_opp_burn, opp_mega_now, my_mega_now, true, mv_me, mi,
      my_mega_now, opp_mega_now,
    )
  }
  let second_pre_status = if second_is_me {
    state.my_status[state.my_active]
  } else {
    state.opp_status[state.opp_active]
  }
  // Step 1: first attacker acts. Damage + stat boost applied, then the
  // attacker's status move (if any) fans out onto the second actor.
  // こおり: 遅らせた側 (`freeze_roll_deferred`) の試行は行動時点で振る (先攻はこの時点、
  // 後攻は先攻の技の後)。
  let first_pending = if my_first { my_pending } else { opp_pending }
  let second_pending = if my_first { opp_pending } else { my_pending }
  let first_pivot = if first_is_me { my_pivot } else { opp_pivot }
  let second_pivot = if second_is_me { my_pivot } else { opp_pivot }
  let after_first = if first_pending {
    resolve_pending_attempt(
      ws, first_is_me, first_move, first_mv_idx, first_mega_now, first_def_mega_now,
      state, my_team, opp_team, dmg_cache, Some(second_move), pivot_bench=first_pivot,
      my_team_base~, opp_team_base~,
    )
  } else {
    resolve_attacker_leg(
      ws, first_is_me, first_move, first_mv_idx, first_mega_now, first_def_mega_now,
      first_pre_burn, my_team, opp_team, dmg_cache, Some(second_move),
      pivot_bench=first_pivot, my_team_base~, opp_team_base~,
    )
  }
  // Step 2: for each branch, resolve the second attacker with the potentially
  // updated status (fresh burn halves their physical damage; fresh sleep
  // locks them out entirely).
  let final_outs : Array[(Double, SwitchingGameState)] = []
  for b in after_first {
    let (p1, s1) = b
    // 先攻が交代して設置でひんしなら、後攻の技は対象がいない。
    let entry_fainted = if first_pivot < 0 {
      false
    } else if first_is_me {
      s1.my_active != state.my_active &&
      s1.my_active >= 0 &&
      s1.my_active < s1.my_hps.length() &&
      s1.my_hps[s1.my_active] <= 0
    } else {
      s1.opp_active != state.opp_active &&
      s1.opp_active >= 0 &&
      s1.opp_active < s1.opp_hps.length() &&
      s1.opp_hps[s1.opp_active] <= 0
    }
    if entry_fainted {
      final_outs.push((p1, clone_state(s1, 1)))
      continue
    }
    // 先攻の強制交代で後攻が場を離れたら、後攻の技は出ない。
    let second_phazed = if second_is_me {
      s1.my_active != state.my_active
    } else {
      s1.opp_active != state.opp_active
    }
    if second_phazed {
      final_outs.push((p1, clone_state(s1, 1)))
      continue
    }
    let second_attacker_active = if second_is_me {
      s1.my_active
    } else {
      s1.opp_active
    }
    let second_attacker_hps = if second_is_me { s1.my_hps } else { s1.opp_hps }
    let second_now_status = if second_is_me {
      s1.my_status[second_attacker_active]
    } else {
      s1.opp_status[second_attacker_active]
    }
    // Second actor KO'd by first attacker's hit: no second leg, just advance.
    if second_attacker_hps[second_attacker_active] <= 0 {
      final_outs.push((p1, clone_state(s1, 1)))
      continue
    }
    // こおり: 後攻の遅らせた試行 (解凍抽選 + 命中) を先攻の技の結果を見てから振る。
    if second_pending {
      for x in resolve_pending_attempt(
        ws_from_state(s1), second_is_me, second_move, second_mv_idx,
        second_mega_now, second_def_mega_now, state, my_team, opp_team, dmg_cache,
        Some(first_move), pivot_bench=second_pivot, my_team_base~, opp_team_base~, defender_acted=true,
      ) {
        let (p2, s2) = x
        final_outs.push((p1 * p2, clone_state(s2, 1)))
      }
      continue
    }
    // Second actor newly slept / frozen mid-turn: skip their move. For sleep
    // this landing turn is the sleeper's first move attempt (sure skip), so
    // the counter steps down here (`consume_sleep_attempt_on_block`).
    if action_blocked_by_fresh_status(second_pre_status, second_now_status) {
      let s2 = clone_state(s1, 1)
      let consumed = consume_sleep_attempt_on_block(second_now_status)
      if second_is_me {
        s2.my_status[second_attacker_active] = consumed
      } else {
        s2.opp_status[second_attacker_active] = consumed
      }
      final_outs.push((p1, s2))
      continue
    }
    let second_burn = is_burned(second_now_status)
    let ws2 = ws_from_state(s1)
    let after_second = resolve_attacker_leg(
      ws2, second_is_me, second_move, second_mv_idx, second_mega_now, second_def_mega_now,
      second_burn, my_team, opp_team, dmg_cache, Some(first_move),
      pivot_bench=second_pivot, my_team_base~, opp_team_base~, defender_acted=true,
    )
    for x in after_second {
      let (p2, s2) = x
      final_outs.push((p1 * p2, clone_state(s2, 1)))
    }
  }
  // ひるみフラグはこのターンの後攻の試行で使い切る。出口でどちらも false に戻す。
  final_outs.map(fn(x) {
    let (p, s) = x
    (p, clear_turn_flinch(s))
  })
}

///|
/// Return a fresh copy of `state` with `turn` shifted by `turn_delta`. Used
/// at the tail of `resolve_moves` to advance the turn counter once both
/// attacker legs are fully resolved (turn_delta=1), and elsewhere when a
/// pristine deep copy is needed (turn_delta=0).
fn clone_state(
  state : SwitchingGameState,
  turn_delta : Int,
) -> SwitchingGameState {
  {
    my_active: state.my_active,
    opp_active: state.opp_active,
    my_hps: state.my_hps.copy(),
    opp_hps: state.opp_hps.copy(),
    my_ranks: state.my_ranks.copy(),
    opp_ranks: state.opp_ranks.copy(),
    my_mega_used: state.my_mega_used,
    opp_mega_used: state.opp_mega_used,
    my_megaed: state.my_megaed.copy(),
    opp_megaed: state.opp_megaed.copy(),
    my_status: state.my_status.copy(),
    opp_status: state.opp_status.copy(),
    my_must_recharge: state.my_must_recharge.copy(),
    my_crit_boost: state.my_crit_boost.copy(),
    opp_must_recharge: state.opp_must_recharge.copy(),
    opp_crit_boost: state.opp_crit_boost.copy(),
    my_item_consumed: state.my_item_consumed.copy(),
    opp_item_consumed: state.opp_item_consumed.copy(),
    my_item_override: state.my_item_override.copy(),
    opp_item_override: state.opp_item_override.copy(),
    my_disguise_busted: state.my_disguise_busted.copy(),
    opp_disguise_busted: state.opp_disguise_busted.copy(),
    my_flinched: state.my_flinched,
    opp_flinched: state.opp_flinched,
    my_confusion: state.my_confusion,
    opp_confusion: state.opp_confusion,
    my_attract: state.my_attract,
    opp_attract: state.opp_attract,
    my_bind: state.my_bind,
    opp_bind: state.opp_bind,
    my_choice: state.my_choice,
    opp_choice: state.opp_choice,
    my_two_turn: state.my_two_turn,
    opp_two_turn: state.opp_two_turn,
    my_stall: state.my_stall,
    opp_stall: state.opp_stall,
    my_protect: state.my_protect,
    opp_protect: state.opp_protect,
    my_reflect: state.my_reflect,
    opp_reflect: state.opp_reflect,
    my_light: state.my_light,
    opp_light: state.opp_light,
    my_aurora: state.my_aurora,
    opp_aurora: state.opp_aurora,
    my_stealth: state.my_stealth,
    opp_stealth: state.opp_stealth,
    my_spikes: state.my_spikes,
    opp_spikes: state.opp_spikes,
    my_toxic: state.my_toxic,
    opp_toxic: state.opp_toxic,
    my_web: state.my_web,
    opp_web: state.opp_web,
    my_perish: state.my_perish,
    opp_perish: state.opp_perish,
    my_sub: state.my_sub,
    opp_sub: state.opp_sub,
    my_fresh: state.my_fresh,
    opp_fresh: state.opp_fresh,
    my_moves_used: state.my_moves_used.copy(),
    opp_moves_used: state.opp_moves_used.copy(),
    weather: state.weather,
    weather_turns_left: state.weather_turns_left,
    my_leech_seeded: state.my_leech_seeded.copy(),
    opp_leech_seeded: state.opp_leech_seeded.copy(),
    my_protean_locked: state.my_protean_locked.copy(),
    opp_protean_locked: state.opp_protean_locked.copy(),
    my_wish_turns: state.my_wish_turns,
    opp_wish_turns: state.opp_wish_turns,
    field: state.field,
    field_turns_left: state.field_turns_left,
    my_flash_fire: state.my_flash_fire.copy(),
    opp_flash_fire: state.opp_flash_fire.copy(),
    my_traced: state.my_traced.copy(),
    opp_traced: state.opp_traced.copy(),
    turn: state.turn + turn_delta,
    stat_herb_live: state.stat_herb_live,
  }
}

///|
/// Convenience: pick the active slot on the side indicated by `is_me`.
pub fn target_active(state : SwitchingGameState, is_me : Bool) -> Int {
  if is_me {
    state.my_active
  } else {
    state.opp_active
  }
}

///|
/// Read the Protean/Libero type lock for `slot` on the `is_me` side from a
/// `SwitchingGameState`. Returns "" (= no lock) when out of bounds, so callers
/// that pass it to `damage_variants_cached` default to base-type behaviour.
///|
/// (attacker lit, defender lit) for the damage cache. Empty arrays read as false.
fn side_flash_fire(
  my_ff : Array[Bool],
  opp_ff : Array[Bool],
  attacker_is_me : Bool,
  atk_slot : Int,
  def_slot : Int,
) -> (Bool, Bool) {
  let atk_flags = if attacker_is_me { my_ff } else { opp_ff }
  let def_flags = if attacker_is_me { opp_ff } else { my_ff }
  (flash_fire_lit(atk_flags, atk_slot), flash_fire_lit(def_flags, def_slot))
}

///|
fn protean_locked_of(
  state : SwitchingGameState,
  is_me : Bool,
  slot : Int,
) -> String {
  let arr = if is_me {
    state.my_protean_locked
  } else {
    state.opp_protean_locked
  }
  if slot >= 0 && slot < arr.length() {
    arr[slot]
  } else {
    ""
  }
}

///|
/// 被弾側 slot の ばけのかわ が intact (= まだ剥がれていない) かどうか。
/// `attacker_is_me` から見て被弾側は逆サイド: 特性が ばけのかわ かつ該当 slot の
/// `*_disguise_busted` が false のとき true を返す。`damage_variants_cached` /
/// `apply_damage_variants_fanout` の disguise transform 配線用の SSoT。
///
/// ミミッキュに mega form はないので raw ability で判定できる (mega 後の
/// effective ability を解く必要がない)。slot が bounds 外、または busted 配列が
/// team より短い旧 fixture のケースは「未 bust = intact」寄りに倒す (item_consumed
/// と同じ防御スタイル。production では常に team 長なのでこの分岐は通らない)。
fn disguise_intact_of(
  state : SwitchingGameState,
  attacker_is_me : Bool,
  defender_team : Array[Combatant],
  target_slot : Int,
  attacker_ability? : String = "",
) -> Bool {
  if target_slot < 0 || target_slot >= defender_team.length() {
    return false
  }
  let ability = defender_ability_for_move(
    attacker_ability,
    defender_team[target_slot].ability,
  )
  if ability != "ばけのかわ" {
    return false
  }
  let busted_arr = if attacker_is_me {
    state.opp_disguise_busted
  } else {
    state.my_disguise_busted
  }
  if target_slot < busted_arr.length() {
    !busted_arr[target_slot]
  } else {
    true
  }
}

///|
/// 登場時いかくの DP 配線用ラッパ。entrant / target とも mega 後の実効特性
/// (`effective_combatant`) で判定する。megaed は旧 fixture 対策の bounds check
/// 込み (他配列と同じ防御スタイル)。rank 配列は in-place で mutate される。
fn apply_intimidate_entry(
  entrant_team : Array[Combatant],
  entrant_slot : Int,
  entrant_megaed : Array[Bool],
  entrant_ranks : Array[Int],
  target_team : Array[Combatant],
  target_slot : Int,
  target_megaed : Array[Bool],
  target_ranks : Array[Int],
  target_sub? : Int = 0,
) -> Unit {
  let entrant_mega = entrant_slot < entrant_megaed.length() &&
    entrant_megaed[entrant_slot]
  let target_mega = target_slot < target_megaed.length() &&
    target_megaed[target_slot]
  // フラワーベールはメガ後の実効タイプがくさのときだけいかくを防ぐ。特性文字列は
  // 従来と同じ effective_combatant の ability。タイプを読まない特性は
  // apply_intimidate_on_entry 側でこの引数を見ない。
  let target_eff = effective_combatant(target_team[target_slot], target_mega)
  apply_intimidate_on_entry(
    effective_combatant(entrant_team[entrant_slot], entrant_mega).ability,
    target_eff.ability,
    target_ranks,
    entrant_ranks,
    target_type1=target_eff.pokemon.type1,
    target_type2=target_eff.pokemon.type2,
    target_sub=target_sub,
  )
}

///|
/// 再生力の DP 配線。出ていく slot の mega 後実効特性で判定し、最大 HP は
/// `combatant_max_hp`（メガは HP を変えない。HP プールの上限）。ひんし・非再生力は
/// helper 内で no-op。登場時いかくより前（switch-out → switch-in）に呼ぶ。
fn apply_regenerator_switch_out(
  team : Array[Combatant],
  slot : Int,
  megaed : Array[Bool],
  hps : Array[Int],
) -> Unit {
  if slot < 0 || slot >= team.length() || slot >= hps.length() {
    return
  }
  let is_mega = slot < megaed.length() && megaed[slot]
  let eff = effective_combatant(team[slot], is_mega)
  apply_regenerator_on_switch_out(eff.ability, hps, slot, combatant_max_hp(eff))
}

///|
/// Apply one game step to `state` given both players' actions, using
/// `dmg_cache` to memoize the 16-roll damage computations. Damage is applied
/// in action-order (priority → effective speed; first KO skips the slower
/// side's attack), switches reset the switcher's ranks, stat-boost moves
/// update the user's ranks. Always advances `turn` by 1.
///
/// Returns an array of `(probability, next_state)` pairs. For most actions
/// there is exactly one outcome with probability 1.0. Speed ties produce two
/// outcomes each with probability 0.5 so that the caller can average successor
/// *values* rather than successor *states* (Jensen's inequality).
pub fn transition_with_cache(
  state : SwitchingGameState,
  my_action : ActionKind,
  opp_action : ActionKind,
  my_team : Array[Combatant],
  opp_team : Array[Combatant],
  dmg_cache : DamageCache,
  my_pending? : Bool = false,
  opp_pending? : Bool = false,
) -> Array[(Double, SwitchingGameState)] {
  let my_team = live_roster(my_team, state.my_item_consumed, item_override=state.my_item_override)
  let opp_team = live_roster(opp_team, state.opp_item_consumed, item_override=state.opp_item_override)
  // Normalise `Mega(mi)` into `UseMove(mi)` plus a same-turn mega trigger.
  // This keeps the existing per-pair arms minimal and funnels every damage
  // call through the `resolve_moves` helper, which is already rank-aware.
  let (my_core, my_mega_trigger, my_pivot) = normalize_action(my_action)
  let (opp_core, opp_mega_trigger, opp_pivot) = normalize_action(opp_action)
  // "Currently running on mega stats" for this resolution = already megaed
  // going into the turn OR triggered now.
  let my_mega_now = state.my_megaed[state.my_active] || my_mega_trigger
  let opp_mega_now = state.opp_megaed[state.opp_active] || opp_mega_trigger
  let my_hps_new = state.my_hps.copy()
  let opp_hps_new = state.opp_hps.copy()
  let my_ranks_new = state.my_ranks.copy()
  let opp_ranks_new = state.opp_ranks.copy()
  let my_megaed_new = state.my_megaed.copy()
  let opp_megaed_new = state.opp_megaed.copy()
  let my_status_new = state.my_status.copy()
  let opp_status_new = state.opp_status.copy()
  let my_must_recharge_new = state.my_must_recharge.copy()
  let opp_must_recharge_new = state.opp_must_recharge.copy()
  let my_crit_boost_new = state.my_crit_boost.copy()
  let opp_crit_boost_new = state.opp_crit_boost.copy()
  let my_item_consumed_new = state.my_item_consumed.copy()
  let opp_item_consumed_new = state.opp_item_consumed.copy()
  let my_moves_used_new = state.my_moves_used.copy()
  let opp_moves_used_new = state.opp_moves_used.copy()
  // Stage 9: leech_seeded は slot-scoped で剥がれる。Switch arm で switched-out
  // slot を false に書き戻すため、まず copy をローカルに持つ。Switch しない
  // arm では state.copy() が base_state にそのまま流れるので影響なし。
  let my_leech_seeded_new = state.my_leech_seeded.copy()
  let opp_leech_seeded_new = state.opp_leech_seeded.copy()
  let my_flash_fire_new = state.my_flash_fire.copy()
  let opp_flash_fire_new = state.opp_flash_fire.copy()
  let my_protean_locked_new = state.my_protean_locked.copy()
  let opp_protean_locked_new = state.opp_protean_locked.copy()
  let my_traced_new = state.my_traced.copy()
  let opp_traced_new = state.opp_traced.copy()
  if my_mega_trigger {
    my_megaed_new[state.my_active] = true
    // Stage 5: mega は Protean ロックを解除し再発動可能にする (megaed と対)。
    if state.my_active < my_protean_locked_new.length() {
      my_protean_locked_new[state.my_active] = ""
    }
    // メガの瞬間はトレースしない。前のコピーはここで外す。
    clear_traced_slot(my_traced_new, state.my_active)
  }
  if opp_mega_trigger {
    opp_megaed_new[state.opp_active] = true
    if state.opp_active < opp_protean_locked_new.length() {
      opp_protean_locked_new[state.opp_active] = ""
    }
    clear_traced_slot(opp_traced_new, state.opp_active)
  }
  // しろいハーブ: メガ進化の直後に両 active を判定する (Showdown onAnyAfterMega)。
  // メガはランクを変えないので、実到達では no-op (held_item_stat_reset.mbt 参照)。
  if my_mega_trigger || opp_mega_trigger {
    apply_held_item_stat_reset_pair(
      my_team, state.my_active, my_hps_new, my_ranks_new, my_item_consumed_new,
      opp_team, state.opp_active, opp_hps_new, opp_ranks_new, opp_item_consumed_new,
    )
  }
  let my_mega_used_new = state.my_mega_used || my_mega_trigger
  let opp_mega_used_new = state.opp_mega_used || opp_mega_trigger
  // トレースが無い（全 "" / 長さ 0）ときは同じ参照。あるときだけ複製する。
  let my_team_base = my_team
  let opp_team_base = opp_team
  let mut my_team = overlay_traced_team(
    my_team_base, my_traced_new, my_megaed_new,
  )
  let mut opp_team = overlay_traced_team(
    opp_team_base, opp_traced_new, opp_megaed_new,
  )
  let mut trace_tie : Array[TraceEntrySnap] = []
  let mut my_active_new = state.my_active
  let mut opp_active_new = state.opp_active
  // Track a single attack event for status fan-out after the state is built.
  // Set to `Some((attacker_is_me, target_slot, used_move))` in the two
  // Switch+UseMove arms; None for pure-Switch / pure-UseMove handled below.
  // Phase 2-E (#91): payload extended to (attacker_is_me, target_slot,
  // used_move, mv_idx) so the Some(...) arm can call damage_variants_cached
  // with the attacker move's index.
  let mut attack_event : (Bool, Int, @model.Move, Int)? = None
  // P5 (#97): defender HP just before damage application — captured at the
  // damage sites so apply_item_pre/post_damage_proc_fanout can reconstruct
  // the dealt damage (= pre - post) and gate full-HP triggers (きあいのタスキ).
  let mut pre_dmg_defender_hp : Int = 0
  // どくびしの吸収だけ層が減る。0 のままなら下のリテラルは従来と同じ値。
  let mut my_toxic_now = state.my_toxic
  let mut opp_toxic_now = state.opp_toxic
  let mut before_my_entry : Array[Int] = []
  let mut before_opp_entry : Array[Int] = []
  match (my_core, opp_core) {
    (Switch(i), Switch(j)) => {
      my_active_new = i
      opp_active_new = j
      // Ranks reset on switch-in. Mega state is slot-scoped so it survives.
      reset_rank_array(my_ranks_new)
      reset_rank_array(opp_ranks_new)
      if state.stat_herb_live != 0 {
        before_my_entry = my_ranks_new.copy()
        before_opp_entry = opp_ranks_new.copy()
      }
      my_status_new[state.my_active] = reset_toxic_counter_on_switch(
        my_status_new[state.my_active],
      )
      opp_status_new[state.opp_active] = reset_toxic_counter_on_switch(
        opp_status_new[state.opp_active],
      )
      // Stage 9: LeechSeed は switched-out slot に対して剥がれる (mainline:
      // 種付き が控えに下がると seed は消える)。双方同時 Switch でも両側
      // 独立に剥がす。Defensive: 旧テスト fixture が leech_seeded 配列を
      // team サイズより短く構築している場合があるので bounds check で吸収
      // (他の配列、例 my_item_consumed も同じパターンで防衛している)。
      if state.my_active < my_leech_seeded_new.length() {
        my_leech_seeded_new[state.my_active] = false
      }
      if state.opp_active < opp_leech_seeded_new.length() {
        opp_leech_seeded_new[state.opp_active] = false
      }
      // もらいび状態は出ていく slot で消える (volatile)。メガでは消さない。
      clear_flash_fire_slot(my_flash_fire_new, state.my_active)
      clear_crit_boost_slot(my_crit_boost_new, state.my_active)
      clear_flash_fire_slot(opp_flash_fire_new, state.opp_active)
      clear_crit_boost_slot(opp_crit_boost_new, state.opp_active)
      // Stage 4: switched-out slot の Protean/Libero ロックを解除。再登場時に
      // 未発動 ("") へ戻すことで新しいタイプで再発動できる。leech_seeded と
      // 同じ境界ガード・同じ index で出ていくスロットをリセットする。
      if state.my_active < my_protean_locked_new.length() {
        my_protean_locked_new[state.my_active] = ""
      }
      if state.opp_active < opp_protean_locked_new.length() {
        opp_protean_locked_new[state.opp_active] = ""
      }
      clear_traced_slot(my_traced_new, state.my_active)
      clear_traced_slot(opp_traced_new, state.opp_active)
      // 再生力: 出ていく slot だけ。同時交代でも互いの回復は独立。ひんしは不発。
      // 判定はクリア前の実効特性（コピーした再生力を含む view）。
      apply_regenerator_switch_out(
        my_team, state.my_active, my_megaed_new, my_hps_new,
      )
      apply_regenerator_switch_out(
        opp_team, state.opp_active, opp_megaed_new, opp_hps_new,
      )
      // 設置はランクリセットの後、いかくの前。層が 0 なら配列もフラグも変わらない。
      let (my_tx, my_dead) = note_switch_hazards(
        my_team, i, my_megaed_new, my_hps_new, my_status_new, my_ranks_new,
        state.my_stealth, state.my_spikes, my_toxic_now, state.my_web, state.weather,
      )
      let (opp_tx, opp_dead) = note_switch_hazards(
        opp_team, j, opp_megaed_new, opp_hps_new, opp_status_new, opp_ranks_new,
        state.opp_stealth, state.opp_spikes, opp_toxic_now, state.opp_web, state.weather,
      )
      my_toxic_now = my_tx
      opp_toxic_now = opp_tx
      // どちらも生きているときは従来のトレース解決をそのまま通す。
      if !my_dead && !opp_dead {
        // どちらもトレースでないときは従来どおり自分→相手の順でいかく。
        // トレースがいるときだけ素早さ順。結果が同じなら分岐を増やさない。
        match resolve_trace_entries(
          my_team_base, i, my_megaed_new, my_status_new, my_ranks_new, my_traced_new,
          opp_team_base, j, opp_megaed_new, opp_status_new, opp_ranks_new, opp_traced_new,
        ) {
          None => {
            apply_intimidate_entry(
              my_team, i, my_megaed_new, my_ranks_new, opp_team, j, opp_megaed_new, opp_ranks_new,
              target_sub=state.opp_sub,
            )
            apply_intimidate_entry(
              opp_team, j, opp_megaed_new, opp_ranks_new, my_team, i, my_megaed_new, my_ranks_new,
              target_sub=state.my_sub,
            )
          }
          Some(snaps) =>
            if snaps.length() == 1 {
              install_trace_snap(
                snaps[0], my_ranks_new, opp_ranks_new, my_traced_new, opp_traced_new,
              )
            } else {
              trace_tie = snaps
            }
        }
      } else {
        // 設置でひんしになった側のいかくは撃たない。生きている側だけ。
        if !my_dead {
          apply_intimidate_entry(
            my_team, i, my_megaed_new, my_ranks_new, opp_team, j, opp_megaed_new, opp_ranks_new,
            target_sub=state.opp_sub,
          )
          apply_trace_after_switch(
            my_team_base, i, my_megaed_new, my_traced_new, my_ranks_new,
            opp_team_base, j, opp_megaed_new, opp_traced_new, opp_ranks_new,
          )
        }
        if !opp_dead {
          apply_intimidate_entry(
            opp_team, j, opp_megaed_new, opp_ranks_new, my_team, i, my_megaed_new, my_ranks_new,
            target_sub=state.my_sub,
          )
          apply_trace_after_switch(
            opp_team_base, j, opp_megaed_new, opp_traced_new, opp_ranks_new,
            my_team_base, i, my_megaed_new, my_traced_new, my_ranks_new,
          )
        }
      }
    }
    (Switch(i), UseMove(mj)) => {
      my_active_new = i
      reset_rank_array(my_ranks_new)
      if state.stat_herb_live != 0 {
        before_my_entry = my_ranks_new.copy()
        before_opp_entry = opp_ranks_new.copy()
      }
      my_status_new[state.my_active] = reset_toxic_counter_on_switch(
        my_status_new[state.my_active],
      )
      // Stage 9: switched-out my slot から seed が剥がれる。Defensive:
      // legacy test fixtures may size leech_seeded shorter than my_team.
      if state.my_active < my_leech_seeded_new.length() {
        my_leech_seeded_new[state.my_active] = false
      }
      clear_flash_fire_slot(my_flash_fire_new, state.my_active)
      clear_crit_boost_slot(my_crit_boost_new, state.my_active)
      // Stage 4: switched-out my slot の Protean/Libero ロックを解除。
      if state.my_active < my_protean_locked_new.length() {
        my_protean_locked_new[state.my_active] = ""
      }
      clear_traced_slot(my_traced_new, state.my_active)
      // 再生力: 自分の出ていく slot。交代先 (i) と相手 active は回復しない。
      apply_regenerator_switch_out(
        my_team, state.my_active, my_megaed_new, my_hps_new,
      )
      let (tx, dead) = note_switch_hazards(
        my_team, i, my_megaed_new, my_hps_new, my_status_new, my_ranks_new,
        state.my_stealth, state.my_spikes, my_toxic_now, state.my_web, state.weather,
      )
      my_toxic_now = tx
      // 設置でひんしなら相手の技もいかくも撃たない。層 0 では dead は false。
      if !dead {
        // 登場時いかく: base_state 構築前 (= 交代→いかく→技 の本家順序)。この
        // 直後の opp の物理技は A-1 の opp_ranks_new で計算される。
        apply_intimidate_entry(
          my_team,
          i,
          my_megaed_new,
          my_ranks_new,
          opp_team,
          state.opp_active,
          opp_megaed_new,
          opp_ranks_new,
          target_sub=state.opp_sub,
        )
        apply_trace_after_switch(
          my_team_base, i, my_megaed_new, my_traced_new, my_ranks_new,
          opp_team_base, state.opp_active, opp_megaed_new, opp_traced_new, opp_ranks_new,
        )
        // Phase 2-E (#91): damage application + post-hit effects + 4 fanout
        // are deferred to apply_damage_variants_fanout in the Some(...) arm
        // below, which fans the chance-node leaves across hit-count variants.
        // Only the pre-damage HP snapshot survives in the local mut so the
        // post-hit fanouts can gate full-HP triggers (resist berry / sash).
        pre_dmg_defender_hp = my_hps_new[i]
        attack_event = Some((false, i, opp_team[state.opp_active].moves[mj], mj))
        // Last Resort 解禁判定用に opp が選択した move を「使用済み」として記録。
        mark_move_used_inplace(opp_moves_used_new, state.opp_active, mj)
      }
    }
    (UseMove(mi), Switch(j)) => {
      opp_active_new = j
      reset_rank_array(opp_ranks_new)
      if state.stat_herb_live != 0 {
        before_my_entry = my_ranks_new.copy()
        before_opp_entry = opp_ranks_new.copy()
      }
      opp_status_new[state.opp_active] = reset_toxic_counter_on_switch(
        opp_status_new[state.opp_active],
      )
      // Stage 9: switched-out opp slot から seed が剥がれる。Defensive:
      // legacy test fixtures may size leech_seeded shorter than opp_team.
      if state.opp_active < opp_leech_seeded_new.length() {
        opp_leech_seeded_new[state.opp_active] = false
      }
      clear_flash_fire_slot(opp_flash_fire_new, state.opp_active)
      clear_crit_boost_slot(opp_crit_boost_new, state.opp_active)
      // Stage 4: switched-out opp slot の Protean/Libero ロックを解除。
      if state.opp_active < opp_protean_locked_new.length() {
        opp_protean_locked_new[state.opp_active] = ""
      }
      clear_traced_slot(opp_traced_new, state.opp_active)
      // 再生力: 相手の出ていく slot。交代先 (j) と自分 active は回復しない。
      apply_regenerator_switch_out(
        opp_team, state.opp_active, opp_megaed_new, opp_hps_new,
      )
      let (tx, dead) = note_switch_hazards(
        opp_team, j, opp_megaed_new, opp_hps_new, opp_status_new, opp_ranks_new,
        state.opp_stealth, state.opp_spikes, opp_toxic_now, state.opp_web, state.weather,
      )
      opp_toxic_now = tx
      // 設置でひんしなら自分の技もいかくも撃たない。層 0 では dead は false。
      if !dead {
        // 登場時いかく: base_state 構築前 (= 交代→いかく→技 の本家順序)。my の
        // 物理技は A-1 の my_ranks_new で計算される。
        apply_intimidate_entry(
          opp_team,
          j,
          opp_megaed_new,
          opp_ranks_new,
          my_team,
          state.my_active,
          my_megaed_new,
          my_ranks_new,
          target_sub=state.my_sub,
        )
        apply_trace_after_switch(
          opp_team_base, j, opp_megaed_new, opp_traced_new, opp_ranks_new,
          my_team_base, state.my_active, my_megaed_new, my_traced_new, my_ranks_new,
        )
        // Phase 2-E (#91): see (Switch, UseMove) for rationale — damage and
        // post-hit effects are handled per-variant in the Some(...) arm.
        pre_dmg_defender_hp = opp_hps_new[j]
        attack_event = Some((true, j, my_team[state.my_active].moves[mi], mi))
        // Last Resort 解禁判定用に my が選択した move を「使用済み」として記録。
        mark_move_used_inplace(my_moves_used_new, state.my_active, mi)
      }
    }
    (UseMove(mi), UseMove(mj)) => {
      let me = my_team[state.my_active]
      let opp = opp_team[state.opp_active]
      let mv_me = me.moves[mi]
      let mv_opp = opp.moves[mj]
      let my_para = is_paralyzed(state.my_status[state.my_active])
      let opp_para = is_paralyzed(state.opp_status[state.opp_active])
      let s = move_turn_sign(
        me,
        my_ranks_new,
        mv_me,
        my_mega_now,
        my_para,
        state.my_hps[state.my_active],
        opp,
        opp_ranks_new,
        mv_opp,
        opp_mega_now,
        opp_para,
        state.opp_hps[state.opp_active],
        me_item_consumed=slot_flag(state.my_item_consumed, state.my_active),
        opp_item_consumed=slot_flag(state.opp_item_consumed, state.opp_active),
      )
      // Last Resort 解禁判定用に両サイドの move を「使用済み」として記録。
      // resolve_moves は state を ws に変換して回すので、state を新しい mask で
      // 上書きしてから渡す。
      let state_marked : SwitchingGameState = {
        ..state,
        my_moves_used: mark_move_used(state.my_moves_used, state.my_active, mi),
        opp_moves_used: mark_move_used(
          state.opp_moves_used,
          state.opp_active,
          mj,
        ),
        // resolve_moves は state から workspace を作り直す。メガの瞬間に外した
        // トレースを渡さないと、出力が発動前のコピーを持ち越す。内容が同じ
        // （トレース無し / メガ無し）なら参照が変わるだけで値は変わらない。
        my_traced: my_traced_new,
        opp_traced: opp_traced_new,
      }
      if s == 0 {
        // Speed tie: return two outcomes so the caller averages successor
        // *values* (not states). resolve_moves recomputes the second hit's
        // damage after the first actor's stat boosts.
        let outs : Array[(Double, SwitchingGameState)] = []
        for
          half in resolve_moves(
            state_marked, mi, mj, true, my_mega_now, opp_mega_now, my_team, opp_team,
            dmg_cache, my_pending=my_pending, opp_pending=opp_pending, my_pivot~,
            opp_pivot~, my_team_base~, opp_team_base~,
          ) {
          outs.push((0.5 * half.0, half.1))
        }
        for
          half in resolve_moves(
            state_marked, mi, mj, false, my_mega_now, opp_mega_now, my_team, opp_team,
            dmg_cache, my_pending=my_pending, opp_pending=opp_pending, my_pivot~,
            opp_pivot~, my_team_base~, opp_team_base~,
          ) {
          outs.push((0.5 * half.0, half.1))
        }
        return settle_fresh_outcomes(
          outs, state.my_fresh, state.opp_fresh, my_action, opp_action, my_before=state.my_active, opp_before=state.opp_active,
        )
      } else {
        let my_first = s > 0
        return settle_fresh_outcomes(
          resolve_moves(
            state_marked, mi, mj, my_first, my_mega_now, opp_mega_now, my_team, opp_team,
            dmg_cache, my_pending=my_pending, opp_pending=opp_pending, my_pivot~,
            opp_pivot~, my_team_base~, opp_team_base~,
          ),
          state.my_fresh,
          state.opp_fresh,
          my_action,
          opp_action,
          my_before=state.my_active,
          opp_before=state.opp_active,
        )
      }
    }
    // Switch-variants are the only non-UseMove pairs that reach this point;
    // `Mega` is already normalised away, and a pair-of-Switch is handled above.
    // Any remaining arm is unreachable — treat as a no-op turn advance.
    (_, _) => ()
  }
  // 交代した側のこんらんは、このあとの攻撃より前に捨てる。交代していない側は
  // そのまま。攻撃で付いたこんらんは fanout がこの 0 の上に書く。
  let my_confusion_sw = confusion_after_switch(state, my_action, true)
  let opp_confusion_sw = confusion_after_switch(state, opp_action, false)
  // 交代が片方でもあれば両方のメロメロを、攻撃より前に捨てる。
  let (my_attract_sw, opp_attract_sw) = attract_flags_after_switch(
    state, my_action, opp_action,
  )
  // バインドも同じ境界。付与した側が出ても、された側が出ても両方 0。
  let (my_bind_sw, opp_bind_sw) = bind_flags_after_switch(
    state, my_action, opp_action,
  )
  // 同時登場の同速で、順序によって着地が違うときだけ 2 本に分ける。
  // トレースが無い arm では trace_tie は空のまま。
  if trace_tie.length() >= 2 {
    let outs : Array[(Double, SwitchingGameState)] = []
    for snap in trace_tie {
      let my_r = my_ranks_new.copy()
      let opp_r = opp_ranks_new.copy()
      let my_t = my_traced_new.copy()
      let opp_t = opp_traced_new.copy()
      let my_h = my_hps_new.copy()
      let opp_h = opp_hps_new.copy()
      let my_i = my_item_consumed_new.copy()
      let opp_i = opp_item_consumed_new.copy()
      install_trace_snap(snap, my_r, opp_r, my_t, opp_t)
      settle_pair_herbs(
        state.stat_herb_live, before_my_entry, before_opp_entry,
        my_team_base, my_active_new, my_h, my_r, my_i,
        opp_team_base, opp_active_new, opp_h, opp_r, opp_i,
      )
      outs.push((
        snap.prob,
        {
          my_active: my_active_new,
          opp_active: opp_active_new,
          my_hps: my_h,
          opp_hps: opp_h,
          my_ranks: my_r,
          opp_ranks: opp_r,
          my_mega_used: my_mega_used_new,
          opp_mega_used: opp_mega_used_new,
          my_megaed: my_megaed_new,
          opp_megaed: opp_megaed_new,
          my_status: my_status_new,
          opp_status: opp_status_new,
          my_must_recharge: my_must_recharge_new,
          my_crit_boost: my_crit_boost_new,
          opp_must_recharge: opp_must_recharge_new,
          opp_crit_boost: opp_crit_boost_new,
          my_item_consumed: my_i,
          opp_item_consumed: opp_i,
          my_item_override: state.my_item_override.copy(),
          opp_item_override: state.opp_item_override.copy(),
          my_disguise_busted: state.my_disguise_busted.copy(),
          opp_disguise_busted: state.opp_disguise_busted.copy(),
          my_flinched: state.my_flinched,
          opp_flinched: state.opp_flinched,
          my_confusion: my_confusion_sw,
          opp_confusion: opp_confusion_sw,
          my_attract: my_attract_sw,
          opp_attract: opp_attract_sw,
          my_bind: my_bind_sw,
          opp_bind: opp_bind_sw,
          my_choice: -1,
          opp_choice: -1,
          my_two_turn: -1,
          opp_two_turn: -1,
          my_stall: stall_after_switch(state.my_stall, my_action),
          opp_stall: stall_after_switch(state.opp_stall, opp_action),
          my_protect: 0,
          opp_protect: 0,
          my_reflect: state.my_reflect,
          opp_reflect: state.opp_reflect,
          my_light: state.my_light,
          opp_light: state.opp_light,
          my_aurora: state.my_aurora,
          opp_aurora: state.opp_aurora,
          my_stealth: state.my_stealth,
          opp_stealth: state.opp_stealth,
          my_spikes: state.my_spikes,
          opp_spikes: state.opp_spikes,
          my_toxic: my_toxic_now,
          opp_toxic: opp_toxic_now,
          my_web: state.my_web,
          opp_web: state.opp_web,
          my_perish: perish_after_switch(state.my_perish, my_action),
          opp_perish: perish_after_switch(state.opp_perish, opp_action),
          my_sub: sub_after_switch(state.my_sub, my_action),
          opp_sub: sub_after_switch(state.opp_sub, opp_action),
          my_fresh: state.my_fresh,
          opp_fresh: state.opp_fresh,
          my_moves_used: my_moves_used_new,
          opp_moves_used: opp_moves_used_new,
          weather: state.weather,
          weather_turns_left: state.weather_turns_left,
          my_leech_seeded: my_leech_seeded_new,
          opp_leech_seeded: opp_leech_seeded_new,
          my_protean_locked: my_protean_locked_new,
          opp_protean_locked: opp_protean_locked_new,
          my_wish_turns: state.my_wish_turns,
          opp_wish_turns: state.opp_wish_turns,
          field: state.field,
          field_turns_left: state.field_turns_left,
          my_flash_fire: my_flash_fire_new,
          opp_flash_fire: opp_flash_fire_new,
          my_traced: my_t,
          opp_traced: opp_t,
          turn: state.turn + 1,
          stat_herb_live: state.stat_herb_live,
        },
      ))
    }
    return settle_fresh_outcomes(
      outs, state.my_fresh, state.opp_fresh, my_action, opp_action, my_before=state.my_active, opp_before=state.opp_active,
    )
  }
  my_team = overlay_traced_team(my_team_base, my_traced_new, my_megaed_new)
  opp_team = overlay_traced_team(opp_team_base, opp_traced_new, opp_megaed_new)
  // しろいハーブ: 登場時いかく (Switch arm 内) の直後に両 active を判定する。登場した
  // 個体は技より前に判定されるので、いかく で下がった能力はこのターンの技に効く前に解除される。
  settle_pair_herbs(
    state.stat_herb_live, before_my_entry, before_opp_entry,
    my_team, my_active_new, my_hps_new, my_ranks_new, my_item_consumed_new,
    opp_team, opp_active_new, opp_hps_new, opp_ranks_new, opp_item_consumed_new,
  )
  let base_state : SwitchingGameState = {
    my_active: my_active_new,
    opp_active: opp_active_new,
    my_hps: my_hps_new,
    opp_hps: opp_hps_new,
    my_ranks: my_ranks_new,
    opp_ranks: opp_ranks_new,
    my_mega_used: my_mega_used_new,
    opp_mega_used: opp_mega_used_new,
    my_megaed: my_megaed_new,
    opp_megaed: opp_megaed_new,
    my_status: my_status_new,
    opp_status: opp_status_new,
    my_must_recharge: my_must_recharge_new,
    my_crit_boost: my_crit_boost_new,
    opp_must_recharge: opp_must_recharge_new,
    opp_crit_boost: opp_crit_boost_new,
    my_item_consumed: my_item_consumed_new,
    opp_item_consumed: opp_item_consumed_new,
    my_item_override: state.my_item_override.copy(),
    opp_item_override: state.opp_item_override.copy(),
    // ばけのかわ: transition では剥がれ状態を書き換えず、そのまま持ち越す
    // (Switch でもリセットしない)。実際の bust 書き込みは attack_event の
    // apply_damage_variants_fanout が copy-on-write で行う。
    my_disguise_busted: state.my_disguise_busted.copy(),
    opp_disguise_busted: state.opp_disguise_busted.copy(),
    my_flinched: state.my_flinched,
    opp_flinched: state.opp_flinched,
    my_confusion: my_confusion_sw,
    opp_confusion: opp_confusion_sw,
    my_attract: my_attract_sw,
    opp_attract: opp_attract_sw,
    my_bind: my_bind_sw,
    opp_bind: opp_bind_sw,
    my_choice: -1,
    opp_choice: -1,
    my_two_turn: -1,
    opp_two_turn: -1,
    my_stall: stall_after_switch(state.my_stall, my_action),
    opp_stall: stall_after_switch(state.opp_stall, opp_action),
    my_protect: 0,
    opp_protect: 0,
    my_reflect: state.my_reflect,
    opp_reflect: state.opp_reflect,
    my_light: state.my_light,
    opp_light: state.opp_light,
    my_aurora: state.my_aurora,
    opp_aurora: state.opp_aurora,
    my_stealth: state.my_stealth,
    opp_stealth: state.opp_stealth,
    my_spikes: state.my_spikes,
    opp_spikes: state.opp_spikes,
    my_toxic: my_toxic_now,
    opp_toxic: opp_toxic_now,
    my_web: state.my_web,
    opp_web: state.opp_web,
    my_perish: perish_after_switch(state.my_perish, my_action),
    opp_perish: perish_after_switch(state.opp_perish, opp_action),
    my_sub: sub_after_switch(state.my_sub, my_action),
    opp_sub: sub_after_switch(state.opp_sub, opp_action),
    my_fresh: state.my_fresh,
    opp_fresh: state.opp_fresh,
    my_moves_used: my_moves_used_new,
    opp_moves_used: opp_moves_used_new,
    weather: state.weather,
    weather_turns_left: state.weather_turns_left,
    my_leech_seeded: my_leech_seeded_new,
    opp_leech_seeded: opp_leech_seeded_new,
    my_protean_locked: my_protean_locked_new,
    opp_protean_locked: opp_protean_locked_new,
    my_wish_turns: state.my_wish_turns,
    opp_wish_turns: state.opp_wish_turns,
    field: state.field,
    field_turns_left: state.field_turns_left,
    my_flash_fire: my_flash_fire_new,
    opp_flash_fire: opp_flash_fire_new,
    my_traced: my_traced_new,
    opp_traced: opp_traced_new,
    turn: state.turn + 1,
    stat_herb_live: state.stat_herb_live,
  }
  // fresh はターン開始値から決める。途中のコピーが落としてもここで上書きする。
  settle_fresh_outcomes(
    match attack_event {
    None => [(1.0, base_state)]
    Some((attacker_is_me, target_slot, used_move, mv_idx)) => {
      let attacker_slot = target_active(base_state, attacker_is_me)
      let atk_team_tt = if attacker_is_me { my_team } else { opp_team }
      let def_team_tt = if attacker_is_me { opp_team } else { my_team }
      let atk_lock_tt = if attacker_is_me {
        state.my_two_turn
      } else {
        state.opp_two_turn
      }
      let atk_mega_tt = if attacker_is_me { my_mega_now } else { opp_mega_now }
      let def_lock_tt = -1
      let base_state = match gate_two_turn_attack(
          base_state,
          attacker_is_me,
          attacker_slot,
          target_slot,
          used_move,
          mv_idx,
          atk_team_tt,
          def_team_tt,
          atk_mega_tt,
          atk_lock_tt,
          def_lock_tt,
        ) {
        TwoTurnStop(st) =>
          return settle_fresh_outcomes(
            [(1.0, st)],
            state.my_fresh,
            state.opp_fresh,
            my_action,
            opp_action,
          )
        TwoTurnGo(st) => st
      }
      let attacker_ranks = if attacker_is_me {
        base_state.my_ranks
      } else {
        base_state.opp_ranks
      }
      let defender_ranks = if attacker_is_me {
        base_state.opp_ranks
      } else {
        base_state.my_ranks
      }
      let attacker_team = if attacker_is_me { my_team } else { opp_team }
      let defender_team_eff = if attacker_is_me { opp_team } else { my_team }
      let attacker_mega = if attacker_is_me {
        my_mega_now
      } else {
        opp_mega_now
      }
      let defender_mega = if attacker_is_me {
        base_state.opp_megaed[target_slot]
      } else {
        base_state.my_megaed[target_slot]
      }
      if is_protect_move(used_move.name) {
        return settle_fresh_outcomes(
          protect_use_outcomes(
            base_state,
            attacker_is_me,
            attacker_slot,
            attacker_team,
            used_move,
          ),
          state.my_fresh,
          state.opp_fresh,
          my_action,
          opp_action,
          my_before=state.my_active,
          opp_before=state.opp_active,
        )
      }
      // Stage G-3: resolve_attacker_leg と同じ Psychic-priority guard を
      // Switch-vs-UseMove の DP path にも適用する。これがないと priority 技が
      // Psychic 下の grounded な switch-in に当たってしまう。base_state は
      // 既に turn を advance 済みなので blocked leaf は base_state をそのまま返す。
      // 優先度は特性補正込み (いたずらごころ / はやてのつばさ)。
      let atk_hp_switch = if attacker_is_me {
        base_state.my_hps[attacker_slot]
      } else {
        base_state.opp_hps[attacker_slot]
      }
      if psychic_blocks_priority(
          base_state.field,
          combatant_move_priority(
            attacker_team[attacker_slot],
            used_move,
            atk_hp_switch,
            attacker_mega,
          ),
          defender_team_eff[target_slot],
          defender_mega,
          attacker_ability=effective_combatant(
            attacker_team[attacker_slot],
            attacker_mega,
          ).ability,
        ) {
        return settle_fresh_outcomes(
          [(1.0, base_state)],
          state.my_fresh,
          state.opp_fresh,
          my_action,
          opp_action,
          my_before=state.my_active,
          opp_before=state.opp_active,
        )
      }
      // ねこだまし / であいがしら は登場後の初行動でなければ失敗する。交代は先制攻撃
      // ではないので はやてがえし も失敗する (ダメージもひるみも無い)。
      let user_fresh = if attacker_is_me {
        base_state.my_fresh
      } else {
        base_state.opp_fresh
      }
      if fake_out_fails(used_move, user_fresh) ||
        first_impression_fails(used_move, user_fresh) ||
        upper_hand_fails(used_move, None) {
        return settle_fresh_outcomes(
          [(1.0, base_state)],
          state.my_fresh,
          state.opp_fresh,
          my_action,
          opp_action,
          my_before=state.my_active,
          opp_before=state.opp_active,
        )
      }
      // 交代先が変化技を無効にする。出ていく側の無効では潰さない (slot は target)。
      match status_move_fail_state(
        base_state,
        attacker_is_me,
        attacker_slot,
        target_slot,
        attacker_team,
        defender_team_eff,
        used_move,
        if attacker_is_me {
          base_state.opp_hps[target_slot]
        } else {
          base_state.my_hps[target_slot]
        },
      ) {
        Some(st) =>
          return settle_fresh_outcomes(
            [(1.0, st)],
            state.my_fresh,
            state.opp_fresh,
            my_action,
            opp_action,
          )
        None => ()
      }
      match perish_song_or_none(
        base_state,
        attacker_is_me,
        attacker_slot,
        target_slot,
        attacker_team,
        defender_team_eff,
        used_move,
        charged_vanish_name(def_team_tt, target_slot, def_lock_tt),
      ) {
        Some(outs) =>
          return settle_fresh_outcomes(
            outs, state.my_fresh, state.opp_fresh, my_action, opp_action, my_before=state.my_active, opp_before=state.opp_active,
          )
        None => ()
      }
      match focus_energy_or_none(base_state, attacker_is_me, attacker_slot, used_move) {
        Some(outs) =>
          return settle_fresh_outcomes(
            outs, state.my_fresh, state.opp_fresh, my_action, opp_action, my_before=state.my_active, opp_before=state.opp_active,
          )
        None => ()
      }
      let attacker_burn = if attacker_is_me {
        is_burned(state.my_status[state.my_active])
      } else {
        is_burned(state.opp_status[state.opp_active])
      }
      let atk_item_consumed = if attacker_is_me {
        base_state.my_item_consumed[state.my_active]
      } else {
        base_state.opp_item_consumed[state.opp_active]
      }
      let def_item_consumed = if attacker_is_me {
        if target_slot < base_state.opp_item_consumed.length() {
          base_state.opp_item_consumed[target_slot]
        } else {
          false
        }
      } else if target_slot < base_state.my_item_consumed.length() {
        base_state.my_item_consumed[target_slot]
      } else {
        false
      }
      // Protean/Libero: 攻撃側 (attacker_slot) のロックで attacker STAB を、
      // 被弾側 (target_slot) のロックで防御相性を override する。
      let atk_protean_locked = protean_locked_of(
        base_state, attacker_is_me, attacker_slot,
      )
      let def_protean_locked = protean_locked_of(
        base_state,
        !attacker_is_me,
        target_slot,
      )
      // ばけのかわ: 被弾側 slot が ばけのかわ intact なら初段ブロック + chip。
      let def_disguise_intact = disguise_intact_of(
        base_state,
        attacker_is_me,
        defender_team_eff,
        target_slot,
        attacker_ability=effective_combatant(
          attacker_team[attacker_slot],
          attacker_mega,
        ).ability,
      )
      let (atk_flash_fire, def_flash_fire) = side_flash_fire(
        base_state.my_flash_fire,
        base_state.opp_flash_fire,
        attacker_is_me,
        attacker_slot,
        target_slot,
      )
      let outcomes = damage_variants_cached(
        dmg_cache,
        attacker_is_me,
        attacker_slot,
        attacker_ranks,
        target_slot,
        defender_ranks,
        mv_idx,
        my_team,
        opp_team,
        atk_mega=attacker_mega,
        def_mega=defender_mega,
        atk_burn=attacker_burn,
        atk_item_consumed~,
        def_item_consumed~,
        weather=base_state.weather,
        field=base_state.field,
        atk_protean_locked~,
        def_protean_locked~,
        def_disguise_intact~,
        atk_flash_fire~,
        def_flash_fire~,
        atk_crit_boost=crit_boost_at(
          if attacker_is_me { base_state.my_crit_boost } else { base_state.opp_crit_boost },
          attacker_slot,
        ),
        def_poisoned=is_poisoned_at(
          if attacker_is_me { base_state.opp_status } else { base_state.my_status },
          target_slot,
        ),
        atk_hp=if attacker_is_me {
          base_state.my_hps[attacker_slot]
        } else {
          base_state.opp_hps[attacker_slot]
        },
        def_hp=pre_dmg_defender_hp,
      )
      let hit_outcomes = scale_two_turn_outcomes(
        outcomes,
        used_move.name,
        base_state.weather,
        charged_vanish_name(def_team_tt, target_slot, def_lock_tt),
      )
      let hit_leaves = apply_damage_variants_fanout(
        base_state,
        hit_outcomes,
        attacker_is_me~,
        attacker_active=attacker_slot,
        defender_active=target_slot,
        attacker_move=used_move,
        attacker_team~,
        defender_team=defender_team_eff,
        pre_dmg_defender_hp~,
        extra_live=dmg_cache.extra_live,
        pivot_bench=if attacker_is_me { my_pivot } else { opp_pivot },
        my_team_base~,
        opp_team_base~,
      )
      item_hit_leaves(
        hit_leaves,
        hit_outcomes,
        attacker_is_me,
        attacker_slot,
        target_slot,
        effective_combatant(attacker_team[attacker_slot], attacker_mega),
        effective_combatant(defender_team_eff[target_slot], defender_mega),
        used_move,
        false,
      )
    }
  },
    state.my_fresh,
    state.opp_fresh,
    my_action,
    opp_action,
    my_before=state.my_active,
    opp_before=state.opp_active,
  )
}

///|
/// Normalise `Mega(mi)` into `(UseMove(mi), true)`; `UseMove(mi)` /
/// `Switch(i)` pass through with `false`. Keeps the main transition dispatch
/// minimal — same-turn mega is handled as "this side's attack runs on mega
/// stats" with a side-effect flag to flip `*_mega_used` / `*_megaed`.
fn normalize_action(a : ActionKind) -> (ActionKind, Bool, Int) {
  match a {
    Mega(mi) => (UseMove(mi), true, -1)
    SelfSwitch(mi, bench) => (UseMove(mi), false, bench)
    MegaSelfSwitch(mi, bench) => (UseMove(mi), true, bench)
    other => (other, false, -1)
  }
}

///|
/// Backwards-compatible wrapper around `transition_with_cache` that allocates
/// a fresh single-use `DamageCache`. Suitable for standalone calls (unit
/// tests, one-off transitions); inside a recursion prefer `transition_with_cache`
/// with a shared cache so repeated damage computations are memoized.
pub fn transition(
  state : SwitchingGameState,
  my_action : ActionKind,
  opp_action : ActionKind,
  my_team : Array[Combatant],
  opp_team : Array[Combatant],
) -> SwitchingGameState {
  let outcomes = transition_with_cache(
    state,
    my_action,
    opp_action,
    my_team,
    opp_team,
    new_damage_cache(),
  )
  outcomes[0].1
}

///|
/// Look up an action's accuracy. Switch has no accuracy (returns 100).
/// `UseMove` / `Mega` read the move's accuracy from the active combatant.
fn action_accuracy(
  action : ActionKind,
  active : Int,
  team : Array[Combatant],
) -> Int {
  match action {
    Switch(_) => 100
    UseMove(mi) | Mega(mi) | SelfSwitch(mi, _) | MegaSelfSwitch(mi, _) =>
      team[active].moves[mi].accuracy
  }
}

///|
/// Accuracy of `action` for the attempt-phase split (`per_side_attempt`).
/// Showdown runs TryHit (absorb), TypeImmunity, and TryImmunity before
/// Accuracy, so an absorbed move, or a damaging move the defender is immune
/// to, is fixed at 100. The defender and the attacker's move type are the
/// post-mega `effective_combatant` (ability, types, Protean override). This
/// runs before `turn_start_mega` writes the flags, so a Mega chosen this turn
/// is `attacker_mega_trigger` / `defender_mega_trigger` (or `Mega` on `action`).
/// Every other action keeps `action_accuracy`.
///
/// Switches resolve before moves, so the defender is the Pokémon that will be
/// on the field when the move runs. `defender_switch_slot >= 0` is that
/// incoming slot (`Switch` of the defender). Immunity against the Pokémon
/// that is switching out must not cancel the miss into the switch-in.
fn attempt_accuracy(
  state : SwitchingGameState,
  action : ActionKind,
  attacker_is_me : Bool,
  attacker_team : Array[Combatant],
  defender_team : Array[Combatant],
  attacker_mega_trigger? : Bool = false,
  defender_mega_trigger? : Bool = false,
  defender_switch_slot? : Int = -1,
) -> Int {
  let attacker_active = if attacker_is_me {
    state.my_active
  } else {
    state.opp_active
  }
  let defender_active = if defender_switch_slot >= 0 {
    defender_switch_slot
  } else if attacker_is_me {
    state.opp_active
  } else {
    state.my_active
  }
  let atk_trigger = attacker_mega_trigger || is_mega_action(action)
  // 交代先がトレースのときだけ、命中判定の前にコピー後の特性を見せる。
  // それ以外は defender_team と同じ参照。
  let (atk_traced, atk_megaed, def_megaed) = if attacker_is_me {
    (state.my_traced, state.my_megaed, state.opp_megaed)
  } else {
    (state.opp_traced, state.opp_megaed, state.my_megaed)
  }
  let stayer_ability = traced_slot_ability(
    attacker_team,
    attacker_active,
    atk_megaed,
    atk_traced,
    mega_now=atk_trigger,
  )
  let def_mega = slot_mega_for_hit(def_megaed, defender_active, defender_mega_trigger)
  let defender_team = if defender_switch_slot >= 0 {
    preview_incoming_trace(
      defender_team, defender_active, def_mega, stayer_ability,
    )
  } else {
    defender_team
  }
  let skips = match action {
    Switch(_) => false
    UseMove(mi) | Mega(mi) | SelfSwitch(mi, _) | MegaSelfSwitch(mi, _) => {
      let mv = attacker_team[attacker_active].moves[mi]
      let lock = if attacker_is_me { state.my_two_turn } else { state.opp_two_turn }
      if two_turn_is_charging(mv.name, state.weather, lock, mi) {
        true
      } else {
        move_skips_accuracy(
          state,
          attacker_is_me,
          attacker_active,
          defender_active,
          attacker_team,
          defender_team,
          mv,
          atk_trigger,
          defender_mega_trigger,
        )
      }
    }
  }
  if skips {
    100
  } else {
    let base = action_accuracy(action, attacker_active, attacker_team)
    let atk_ranks = if attacker_is_me { state.my_ranks } else { state.opp_ranks }
    let def_ranks = if defender_switch_slot >= 0 {
      zero_ranks()
    } else if attacker_is_me {
      state.opp_ranks
    } else {
      state.my_ranks
    }
    accuracy_with_ranks(base, atk_ranks, def_ranks)
  }
}

///|
/// Slot a `Switch` brings in, or `-1` when the action is not a switch.
/// `attempt_accuracy` uses it as the defender that actually receives the move.
fn switch_slot_of(action : ActionKind) -> Int {
  match action {
    Switch(j) => j
    _ => -1
  }
}

///|
/// Apply a pre-turn status override to an active slot — used by
/// `attempt_turn_with_cache` to thread sleep-wake / sleep-tick / paralysis
/// through to the next state. Returns a fresh status array copy.
fn override_active_status(
  base : Array[@model.StatusCondition],
  active : Int,
  new_status : @model.StatusCondition,
) -> Array[@model.StatusCondition] {
  let out = base.copy()
  out[active] = new_status
  out
}

///|
/// Construct a no-op next state where neither side acted this turn (e.g. both
/// paralyzed-skip / sleep-skip / miss). Advances the turn counter, keeps HPs
/// / ranks / mega state intact, and only overrides the two active slots'
/// statuses to reflect any sleep-counter ticks or wake-ups.
fn pass_turn_state(
  state : SwitchingGameState,
  my_post_status : @model.StatusCondition,
  opp_post_status : @model.StatusCondition,
) -> SwitchingGameState {
  let my_status = override_active_status(
    state.my_status,
    state.my_active,
    my_post_status,
  )
  let opp_status = override_active_status(
    state.opp_status,
    state.opp_active,
    opp_post_status,
  )
  {
    my_active: state.my_active,
    opp_active: state.opp_active,
    my_hps: state.my_hps.copy(),
    opp_hps: state.opp_hps.copy(),
    my_ranks: state.my_ranks.copy(),
    opp_ranks: state.opp_ranks.copy(),
    my_mega_used: state.my_mega_used,
    opp_mega_used: state.opp_mega_used,
    my_megaed: state.my_megaed.copy(),
    opp_megaed: state.opp_megaed.copy(),
    my_status,
    opp_status,
    my_must_recharge: state.my_must_recharge.copy(),
    my_crit_boost: state.my_crit_boost.copy(),
    opp_must_recharge: state.opp_must_recharge.copy(),
    opp_crit_boost: state.opp_crit_boost.copy(),
    my_item_consumed: state.my_item_consumed.copy(),
    opp_item_consumed: state.opp_item_consumed.copy(),
    my_item_override: state.my_item_override.copy(),
    opp_item_override: state.opp_item_override.copy(),
    my_disguise_busted: state.my_disguise_busted.copy(),
    opp_disguise_busted: state.opp_disguise_busted.copy(),
    my_flinched: state.my_flinched,
    opp_flinched: state.opp_flinched,
    my_confusion: state.my_confusion,
    opp_confusion: state.opp_confusion,
    my_attract: state.my_attract,
    opp_attract: state.opp_attract,
    my_bind: state.my_bind,
    opp_bind: state.opp_bind,
    my_choice: state.my_choice,
    opp_choice: state.opp_choice,
    my_two_turn: state.my_two_turn,
    opp_two_turn: state.opp_two_turn,
    my_stall: state.my_stall,
    opp_stall: state.opp_stall,
    my_protect: state.my_protect,
    opp_protect: state.opp_protect,
    my_reflect: state.my_reflect,
    opp_reflect: state.opp_reflect,
    my_light: state.my_light,
    opp_light: state.opp_light,
    my_aurora: state.my_aurora,
    opp_aurora: state.opp_aurora,
    my_stealth: state.my_stealth,
    opp_stealth: state.opp_stealth,
    my_spikes: state.my_spikes,
    opp_spikes: state.opp_spikes,
    my_toxic: state.my_toxic,
    opp_toxic: state.opp_toxic,
    my_web: state.my_web,
    opp_web: state.opp_web,
    my_perish: state.my_perish,
    opp_perish: state.opp_perish,
    my_sub: state.my_sub,
    opp_sub: state.opp_sub,
    my_fresh: state.my_fresh,
    opp_fresh: state.opp_fresh,
    my_moves_used: state.my_moves_used.copy(),
    opp_moves_used: state.opp_moves_used.copy(),
    weather: state.weather,
    weather_turns_left: state.weather_turns_left,
    my_leech_seeded: state.my_leech_seeded.copy(),
    opp_leech_seeded: state.opp_leech_seeded.copy(),
    my_protean_locked: state.my_protean_locked.copy(),
    opp_protean_locked: state.opp_protean_locked.copy(),
    my_wish_turns: state.my_wish_turns,
    opp_wish_turns: state.opp_wish_turns,
    field: state.field,
    field_turns_left: state.field_turns_left,
    my_flash_fire: state.my_flash_fire.copy(),
    opp_flash_fire: state.opp_flash_fire.copy(),
    my_traced: state.my_traced.copy(),
    opp_traced: state.opp_traced.copy(),
    turn: state.turn + 1,
    stat_herb_live: state.stat_herb_live,
  }
}

///|
/// メガ進化のターン頭適用。Showdown では megaEvo が独立の行動 (行動順 104、技は 200) として
/// 技より前に走り、`runMegaEvo` は命中・まひ・ねむり・外れ・免疫・先制 KO のいずれも見ない。
/// よって使用者の技が行動しない枝でも進化は起きる。両者行動の枝は `transition_with_cache` が
/// 同じ適用 (mega trigger) を行うので、`attempt_turn_with_cache` は一方または両方が行動しない
/// 枝でだけこの helper を呼ぶ。適用内容は mega trigger と同じ: `*_megaed` / `*_mega_used` /
/// Protean ロック解除 / しろいハーブ (onAnyAfterMega、両 active)。Mega 行動が無ければ state を
/// そのまま返す。
fn turn_start_mega(
  state : SwitchingGameState,
  my_action : ActionKind,
  opp_action : ActionKind,
  my_team : Array[Combatant],
  opp_team : Array[Combatant],
) -> SwitchingGameState {
  let my_trigger = is_mega_action(my_action)
  let opp_trigger = is_mega_action(opp_action)
  if !my_trigger && !opp_trigger {
    return state
  }
  let my_megaed = state.my_megaed.copy()
  let opp_megaed = state.opp_megaed.copy()
  let my_protean_locked = state.my_protean_locked.copy()
  let opp_protean_locked = state.opp_protean_locked.copy()
  let my_traced = if my_trigger && state.my_traced.length() > 0 {
    let t = state.my_traced.copy()
    clear_traced_slot(t, state.my_active)
    t
  } else {
    state.my_traced
  }
  let opp_traced = if opp_trigger && state.opp_traced.length() > 0 {
    let t = state.opp_traced.copy()
    clear_traced_slot(t, state.opp_active)
    t
  } else {
    state.opp_traced
  }
  let my_hps = state.my_hps.copy()
  let opp_hps = state.opp_hps.copy()
  let my_ranks = state.my_ranks.copy()
  let opp_ranks = state.opp_ranks.copy()
  let my_item_consumed = state.my_item_consumed.copy()
  let opp_item_consumed = state.opp_item_consumed.copy()
  if my_trigger {
    my_megaed[state.my_active] = true
    if state.my_active < my_protean_locked.length() {
      my_protean_locked[state.my_active] = ""
    }
  }
  if opp_trigger {
    opp_megaed[state.opp_active] = true
    if state.opp_active < opp_protean_locked.length() {
      opp_protean_locked[state.opp_active] = ""
    }
  }
  apply_held_item_stat_reset_pair(
    my_team,
    state.my_active,
    my_hps,
    my_ranks,
    my_item_consumed,
    opp_team,
    state.opp_active,
    opp_hps,
    opp_ranks,
    opp_item_consumed,
  )
  {
    ..state,
    my_hps,
    opp_hps,
    my_ranks,
    opp_ranks,
    my_megaed,
    opp_megaed,
    my_mega_used: state.my_mega_used || my_trigger,
    opp_mega_used: state.opp_mega_used || opp_trigger,
    my_protean_locked,
    opp_protean_locked,
    my_item_consumed,
    opp_item_consumed,
    my_traced,
    opp_traced,
  }
}

///|
/// Entry point that composes `per_side_attempt` status-driven fan-out with
/// `transition_with_cache`. Returns a list of `(prob, next_state)` pairs
/// summing to 1.0 (modulo floating-point drift).
///
/// For outcomes where both sides act, the existing `transition_with_cache`
/// drives resolution (with pre-turn status overrides applied so burn / para
/// damage-calc helpers see the post-attempt status). For outcomes where one
/// or both sides skip, `pass_turn_state` / partial-execution arms build the
/// next state directly. In those skip arms a Mega action still evolves its
/// user at turn start (`turn_start_mega`), so the Mega flags are applied
/// before the arm runs.
///
/// **Turn counter contract** (single source of truth): every branch returned
/// by the four cases below — `transition_with_cache` (both act),
/// `partial_act_outcomes` (one side skips), `pass_turn_state` (both skip) —
/// produces states with `turn = state.turn + 1`. `apply_eot` is then called
/// on that post-bump state and preserves `turn` unchanged. So weather /
/// Wish counters and the `state.turn >= turn_limit` terminal check observe
/// **exactly one** turn boundary per `attempt_turn_with_cache` call,
/// regardless of whether the turn contained an attack event, a switch, a
/// pass, or any mix. The four producers must keep this invariant — if a
/// future change inserts an extra `+1` or removes one, attack-vs-pass paths
/// will fall out of phase and EOT counters will tick at different cadences.
pub fn attempt_turn_with_cache(
  state : SwitchingGameState,
  my_action : ActionKind,
  opp_action : ActionKind,
  my_team : Array[Combatant],
  opp_team : Array[Combatant],
  dmg_cache : DamageCache,
) -> Array[(Double, SwitchingGameState)] {
  let my_team = live_roster(my_team, state.my_item_consumed, item_override=state.my_item_override)
  let opp_team = live_roster(opp_team, state.opp_item_consumed, item_override=state.opp_item_override)
  // 命中判定はメガフラグを書く前。このターンの Mega を実効特性・タイプへ渡す。
  let my_mega_trigger = is_mega_action(my_action)
  let opp_mega_trigger = is_mega_action(opp_action)
  // トレースが無ければ同じ参照。遷移には素の team を渡し、view を base にしない
  // （クリア後にコピー特性が combatant 側へ残る）。
  let my_team_base = my_team
  let opp_team_base = opp_team
  let my_team = overlay_except_mega_trigger(
    my_team_base, state.my_traced, state.my_megaed, state.my_active, my_mega_trigger,
  )
  let opp_team = overlay_except_mega_trigger(
    opp_team_base, state.opp_traced, state.opp_megaed, state.opp_active, opp_mega_trigger,
  )
  let my_acc = attempt_accuracy(
    state, my_action, true, my_team, opp_team,
    attacker_mega_trigger=my_mega_trigger,
    defender_mega_trigger=opp_mega_trigger,
    defender_switch_slot=switch_slot_of(opp_action),
  )
  let opp_acc = attempt_accuracy(
    state, opp_action, false, opp_team, my_team,
    attacker_mega_trigger=opp_mega_trigger,
    defender_mega_trigger=my_mega_trigger,
    defender_switch_slot=switch_slot_of(my_action),
  )
  let my_attempts = per_side_attempt(
    state.my_status[state.my_active],
    state.my_must_recharge[state.my_active],
    my_action,
    my_acc,
    thaws_user=freeze_move_thaws_user(state, true, my_team, my_action),
  )
  let opp_attempts = per_side_attempt(
    state.opp_status[state.opp_active],
    state.opp_must_recharge[state.opp_active],
    opp_action,
    opp_acc,
    thaws_user=freeze_move_thaws_user(state, false, opp_team, opp_action),
  )
  // こおりの解凍抽選を行動時点へ遅らせる側は「保留」の試行 (`true`) として扱い、
  // transition 側で振る。相手が行動しない枝では遅らせる意味がないので、保留側は事前抽選の
  // 試行に戻す (`my_plain` / `opp_plain`)。保留以外の枝の順序は従来と同じ。
  let my_plain : Array[(SideAttempt, Bool)] = my_attempts.map(fn(a) { (a, false) })
  let opp_plain : Array[(SideAttempt, Bool)] = opp_attempts.map(fn(a) { (a, false) })
  let my_entries : Array[(SideAttempt, Bool)] = if attempt_roll_deferred(
    state, true, my_action, my_team, opp_action, opp_team,
  ) {
    [
      (
        {
          prob: 1.0,
          acts: true,
          action: my_action,
          post_status: state.my_status[state.my_active],
          miss: false,
        },
        true,
      ),
    ]
  } else {
    my_plain
  }
  let opp_entries : Array[(SideAttempt, Bool)] = if attempt_roll_deferred(
    state, false, opp_action, opp_team, my_action, my_team,
  ) {
    [
      (
        {
          prob: 1.0,
          acts: true,
          action: opp_action,
          post_status: state.opp_status[state.opp_active],
          miss: false,
        },
        true,
      ),
    ]
  } else {
    opp_plain
  }
  let pairs : Array[(SideAttempt, Bool, SideAttempt, Bool)] = []
  for ma0_e in my_entries {
    let (_, ma0_pend) = ma0_e
    for oa0_e in opp_entries {
      let (oa0, oa0_pend) = oa0_e
      let my_set = if ma0_pend && !oa0.acts {
        my_plain
      } else {
        [ma0_e]
      }
      for ma_e in my_set {
        let (ma, ma_pend) = ma_e
        let opp_set = if oa0_pend && !ma.acts {
          opp_plain
        } else {
          [oa0_e]
        }
        for oa_e in opp_set {
          let (oa, oa_pend) = oa_e
          pairs.push((ma, ma_pend, oa, oa_pend))
        }
      }
    }
  }
  let results : Array[(Double, SwitchingGameState)] = []
  for pr in pairs {
    let (ma, ma_pend, oa, oa_pend) = pr
    let joint = ma.prob * oa.prob
    if joint <= 0.0 {
      continue
    }
      // Apply the attempt-phase status overrides to the active slots so
      // downstream damage / action-order logic reads the post-attempt status.
      let pre_state : SwitchingGameState = {
        my_active: state.my_active,
        opp_active: state.opp_active,
        my_hps: state.my_hps,
        opp_hps: state.opp_hps,
        my_ranks: state.my_ranks,
        opp_ranks: state.opp_ranks,
        my_mega_used: state.my_mega_used,
        opp_mega_used: state.opp_mega_used,
        my_megaed: state.my_megaed,
        opp_megaed: state.opp_megaed,
        my_status: override_active_status(
          state.my_status,
          state.my_active,
          ma.post_status,
        ),
        opp_status: override_active_status(
          state.opp_status,
          state.opp_active,
          oa.post_status,
        ),
        my_must_recharge: state.my_must_recharge,
        my_crit_boost: state.my_crit_boost.copy(),
        opp_must_recharge: state.opp_must_recharge,
        opp_crit_boost: state.opp_crit_boost.copy(),
        my_item_consumed: state.my_item_consumed,
        opp_item_consumed: state.opp_item_consumed,
    my_item_override: state.my_item_override,
    opp_item_override: state.opp_item_override,
        my_disguise_busted: state.my_disguise_busted,
        opp_disguise_busted: state.opp_disguise_busted,
        my_flinched: state.my_flinched,
        opp_flinched: state.opp_flinched,
        my_confusion: state.my_confusion,
        opp_confusion: state.opp_confusion,
        my_attract: state.my_attract,
        opp_attract: state.opp_attract,
        my_bind: state.my_bind,
        opp_bind: state.opp_bind,
        my_choice: state.my_choice,
        opp_choice: state.opp_choice,
        my_two_turn: state.my_two_turn,
        opp_two_turn: state.opp_two_turn,
        my_stall: state.my_stall,
        opp_stall: state.opp_stall,
        my_protect: state.my_protect,
        opp_protect: state.opp_protect,
        my_reflect: state.my_reflect,
        opp_reflect: state.opp_reflect,
        my_light: state.my_light,
        opp_light: state.opp_light,
        my_aurora: state.my_aurora,
        opp_aurora: state.opp_aurora,
        my_stealth: state.my_stealth,
        opp_stealth: state.opp_stealth,
        my_spikes: state.my_spikes,
        opp_spikes: state.opp_spikes,
        my_toxic: state.my_toxic,
        opp_toxic: state.opp_toxic,
        my_web: state.my_web,
        opp_web: state.opp_web,
        my_perish: state.my_perish,
        opp_perish: state.opp_perish,
        my_sub: state.my_sub,
        opp_sub: state.opp_sub,
        my_fresh: state.my_fresh,
        opp_fresh: state.opp_fresh,
        my_moves_used: state.my_moves_used,
        opp_moves_used: state.opp_moves_used,
        weather: state.weather,
        weather_turns_left: state.weather_turns_left,
        my_leech_seeded: state.my_leech_seeded,
        opp_leech_seeded: state.opp_leech_seeded,
        my_protean_locked: state.my_protean_locked,
        opp_protean_locked: state.opp_protean_locked,
        my_wish_turns: state.my_wish_turns,
        opp_wish_turns: state.opp_wish_turns,
        field: state.field,
        field_turns_left: state.field_turns_left,
        my_flash_fire: state.my_flash_fire.copy(),
        opp_flash_fire: state.opp_flash_fire.copy(),
        my_traced: state.my_traced,
        opp_traced: state.opp_traced,
        turn: state.turn,
        stat_herb_live: state.stat_herb_live,
      }
      // メガ進化はターン頭に起きる。両者行動の枝は transition_with_cache が適用するので
      // そのまま渡し、それ以外の枝 (非行動側の Mega を含む) は先に `turn_start_mega` で適用する。
      let mega_pre = if ma.acts && oa.acts {
        pre_state
      } else {
        turn_start_mega(pre_state, ma.action, oa.action, my_team_base, opp_team_base)
      }
      // 崩れ技 / てっていこうせん の外れ (`SideAttempt.miss`) は使用者の HP 消費を含むので専用経路へ。
      let crash_miss = attempt_has_miss_self_loss(
        mega_pre,
        ma,
        oa,
        my_team,
        opp_team,
      )
      let branch_outs : Array[(Double, SwitchingGameState)] = match
        (ma.acts, oa.acts, crash_miss) {
        (_, _, true) =>
          miss_self_loss_outcomes(mega_pre, ma, oa, my_team, opp_team, dmg_cache)
        (true, true, false) =>
          transition_with_cache(
            mega_pre,
            ma.action,
            oa.action,
            my_team_base,
            opp_team_base,
            dmg_cache,
            my_pending=ma_pend,
            opp_pending=oa_pend,
          )
        (true, false, false) =>
          partial_act_with_miss_protean(
            mega_pre, ma, oa, true, my_team_base, opp_team_base, dmg_cache,
          )
        (false, true, false) =>
          partial_act_with_miss_protean(
            mega_pre, ma, oa, false, my_team_base, opp_team_base, dmg_cache,
          )
        (false, false, false) => {
          let s0 = pass_turn_state(mega_pre, ma.post_status, oa.post_status)
          let s1 = match missed_move_of(ma, my_team, s0.my_active) {
            Some(mv) =>
              with_protean_on_use_state(s0, true, s0.my_active, my_team, mv)
            None => s0
          }
          let s2 = match missed_move_of(oa, opp_team, s1.opp_active) {
            Some(mv) =>
              with_protean_on_use_state(s1, false, s1.opp_active, opp_team, mv)
            None => s1
          }
          [(1.0, s2)]
        }
      }
      for s in branch_outs {
        let (p, ns_flat) = s
        let ns_pre_eot = clear_turn_flinch(ns_flat)
        // Consume must_recharge **only for slots that had the flag set at
        // turn start** (they just paid their one-turn penalty). Slots that
        // gained the flag *this turn* via a recharge move (Hyper Beam etc.)
        // must keep it set so the penalty actually applies next turn.
        // Must run before apply_eot so caching / downstream logic never sees
        // a stale flag.
        let ns_recharge_cleared = clear_consumed_recharge(
          ns_pre_eot,
          state.my_active,
          state.my_must_recharge[state.my_active],
          state.opp_active,
          state.opp_must_recharge[state.opp_active],
        )
        let ns = apply_eot(
          ns_recharge_cleared,
          overlay_traced_team(
            my_team_base,
            ns_recharge_cleared.my_traced,
            ns_recharge_cleared.my_megaed,
          ),
          overlay_traced_team(
            opp_team_base,
            ns_recharge_cleared.opp_traced,
            ns_recharge_cleared.opp_megaed,
          ),
        )
        // 選んだ行動で fresh を更新する。技がひるみ・眠り・まひ・外れで止まっても
        // UseMove / Mega は消費する (Showdown は runMove の入口で数える)。
        // transition 側が先に同じ開始値から決めていても結果は同じ。
        let settled = with_turn_fresh(
          ns, state.my_fresh, state.opp_fresh, my_action, opp_action,
          my_before=state.my_active, opp_before=state.opp_active,
        )
        // こだわりスカーフの固定。スカーフ以外で前後が -1 なら同じ state。
        // リチャージはターン開始のフラグを見る (clear 後の結果は false)。
        let locked = apply_choice_locks(
          settled,
          state.my_choice,
          state.opp_choice,
          my_action,
          opp_action,
          my_team_base,
          opp_team_base,
          state.my_must_recharge[state.my_active],
          state.opp_must_recharge[state.opp_active],
        )
        let finished = settle_protect(
          settle_interrupted_two_turn(
            locked, state.my_two_turn, state.opp_two_turn,
          ),
        )
        results.push((joint * p, finished))
      }
  }
  results
}

///|
/// The move a side used and missed, or `None` when it never reached accuracy
/// (sleep, paralysis, flinch, recharge). `SideAttempt.miss` is only the
/// accuracy miss.
fn missed_move_of(
  attempt : SideAttempt,
  team : Array[Combatant],
  active : Int,
) -> @model.Move? {
  if !attempt.miss {
    return None
  }
  action_move_of(team, active, attempt.action)
}

///|
/// One side acts. If the other side's move missed and that miss would write a
/// new Protean / Libero lock, the type changes in speed order around the
/// acting side. Showdown runs `PrepareHit` before Accuracy, so a faster miss
/// is already the new type when the slower move lands. A switch always
/// resolves before the missed move. Speed ties average both orders, matching
/// `miss_self_loss_outcomes`.
///
/// When the miss would not write a lock (no ability, already locked, already
/// that single type), this is exactly `partial_act_outcomes`. Averaging two
/// identical orders is not bitwise identical after a deep tree and shifts
/// `pkdx select`.
fn partial_act_with_miss_protean(
  state : SwitchingGameState,
  ma : SideAttempt,
  oa : SideAttempt,
  actor_is_me : Bool,
  my_team : Array[Combatant],
  opp_team : Array[Combatant],
  dmg_cache : DamageCache,
) -> Array[(Double, SwitchingGameState)] {
  let actor_action = if actor_is_me { ma.action } else { oa.action }
  let idle = if actor_is_me { oa } else { ma }
  let idle_is_me = !actor_is_me
  let idle_team = if idle_is_me { my_team } else { opp_team }
  let idle_active = if idle_is_me { state.my_active } else { state.opp_active }
  let act = fn(base : SwitchingGameState) {
    partial_act_outcomes(
      base,
      actor_action,
      actor_is_me,
      my_team,
      opp_team,
      dmg_cache,
      idle.action,
    )
  }
  match missed_move_of(idle, idle_team, idle_active) {
    None => act(state)
    Some(mv) => {
      // 壁が無い、または壊す技でないときは下の既存の Protean 経路のまま。
      if breaks_screens(mv.name) &&
        state_defender_has_screen(state, idle_is_me) {
        let pre = fn(s : SwitchingGameState) -> SwitchingGameState {
          let typed = if protean_miss_would_lock(
            s, idle_is_me, idle_active, idle_team, mv,
          ) {
            with_protean_on_use_state(s, idle_is_me, idle_active, idle_team, mv)
          } else {
            s
          }
          shatter_defender_state(typed, idle_is_me, mv)
        }
        let post = fn(outs : Array[(Double, SwitchingGameState)]) -> Array[(Double, SwitchingGameState)] {
          let next : Array[(Double, SwitchingGameState)] = []
          for out in outs {
            let typed = if protean_miss_would_lock(
              out.1, idle_is_me, idle_active, idle_team, mv,
            ) {
              with_protean_on_use_state(
                out.1, idle_is_me, idle_active, idle_team, mv,
              )
            } else {
              out.1
            }
            next.push((out.0, shatter_defender_state(typed, idle_is_me, mv)))
          }
          next
        }
        let missed_first = match actor_action {
          Switch(_) => -1
          _ => {
            let sign = attempt_turn_sign(state, ma, oa, my_team, opp_team)
            if idle_is_me { sign } else { -sign }
          }
        }
        if missed_first > 0 {
          return act(pre(state))
        }
        if missed_first < 0 {
          return post(act(state))
        }
        let outs : Array[(Double, SwitchingGameState)] = []
        for x in act(pre(state)) {
          outs.push((0.5 * x.0, x.1))
        }
        for x in post(act(state)) {
          outs.push((0.5 * x.0, x.1))
        }
        return outs
      }
      if !protean_miss_would_lock(
        state, idle_is_me, idle_active, idle_team, mv,
      ) {
        return act(state)
      }
      let missed_first = match actor_action {
        Switch(_) => -1
        _ => {
          let sign = attempt_turn_sign(state, ma, oa, my_team, opp_team)
          if idle_is_me {
            sign
          } else {
            -sign
          }
        }
      }
      let protean_first = fn() {
        act(with_protean_on_use_state(state, idle_is_me, idle_active, idle_team, mv))
      }
      let protean_second = fn() {
        let outs : Array[(Double, SwitchingGameState)] = []
        for out in act(state) {
          outs.push((
            out.0,
            with_protean_on_use_state(out.1, idle_is_me, idle_active, idle_team, mv),
          ))
        }
        outs
      }
      if missed_first > 0 {
        protean_first()
      } else if missed_first < 0 {
        protean_second()
      } else {
        let outs : Array[(Double, SwitchingGameState)] = []
        for x in protean_first() {
          outs.push((0.5 * x.0, x.1))
        }
        for x in protean_second() {
          outs.push((0.5 * x.0, x.1))
        }
        outs
      }
    }
  }
}

///|
/// Resolve a turn where only one side acts (the other skipped due to para /
/// sleep / miss). `me_is_actor = true` means `action` belongs to `my_team`
/// and `opp_team`'s active is idle; false mirrors. Returns probabilistic
/// outcomes (usually a single 1.0 pair).
fn partial_act_outcomes(
  state : SwitchingGameState,
  action : ActionKind,
  me_is_actor : Bool,
  my_team : Array[Combatant],
  opp_team : Array[Combatant],
  dmg_cache : DamageCache,
  idle_action : ActionKind,
) -> Array[(Double, SwitchingGameState)] {
  let (core, mega_trigger, pivot_bench) = normalize_action(action)
  let my_status_copy = state.my_status.copy()
  let opp_status_copy = state.opp_status.copy()
  let my_hps = state.my_hps.copy()
  let opp_hps = state.opp_hps.copy()
  let my_ranks = state.my_ranks.copy()
  let opp_ranks = state.opp_ranks.copy()
  let my_megaed = state.my_megaed.copy()
  let opp_megaed = state.opp_megaed.copy()
  let my_must_recharge = state.my_must_recharge.copy()
  let opp_must_recharge = state.opp_must_recharge.copy()
  let my_crit_boost = state.my_crit_boost.copy()
  let opp_crit_boost = state.opp_crit_boost.copy()
  let my_item_consumed = state.my_item_consumed.copy()
  let opp_item_consumed = state.opp_item_consumed.copy()
  let my_moves_used = state.my_moves_used.copy()
  let opp_moves_used = state.opp_moves_used.copy()
  // Stage 4: Switch arm で switched-out slot の Protean/Libero ロックを
  // "" へ戻すため、leech_seeded と同様に local mutable コピーを持つ
  // (base_state はこのコピーを参照する)。
  let my_protean_locked = state.my_protean_locked.copy()
  let opp_protean_locked = state.opp_protean_locked.copy()
  let my_flash_fire = state.my_flash_fire.copy()
  let opp_flash_fire = state.opp_flash_fire.copy()
  let my_traced = state.my_traced.copy()
  let opp_traced = state.opp_traced.copy()
  let my_team_base = my_team
  let opp_team_base = opp_team
  let mut my_team = overlay_traced_team(my_team_base, my_traced, my_megaed)
  let mut opp_team = overlay_traced_team(opp_team_base, opp_traced, opp_megaed)
  let mut my_active = state.my_active
  let mut opp_active = state.opp_active
  let mut my_mega_used = state.my_mega_used
  let mut opp_mega_used = state.opp_mega_used
  // Phase 2-E (#91): payload extended to (attacker_is_me, target_slot,
  // used_move, mv_idx) so the Some(...) arm can call damage_variants_cached
  // with the attacker move's index.
  let mut attack_event : (Bool, Int, @model.Move, Int)? = None
  // P5 (#97): pre-damage defender HP — see transition_with_cache for rationale.
  let mut pre_dmg_defender_hp : Int = 0
  let mut my_toxic_now = state.my_toxic
  let mut opp_toxic_now = state.opp_toxic
  let mut before_my_entry : Array[Int] = []
  let mut before_opp_entry : Array[Int] = []
  match (me_is_actor, core) {
    (true, Switch(i)) => {
      my_active = i
      reset_rank_array(my_ranks)
      if state.stat_herb_live != 0 {
        before_my_entry = my_ranks.copy()
        before_opp_entry = opp_ranks.copy()
      }
      my_status_copy[state.my_active] = reset_toxic_counter_on_switch(
        my_status_copy[state.my_active],
      )
      // Stage 4: switched-out my slot の Protean/Libero ロックを解除。
      if state.my_active < my_protean_locked.length() {
        my_protean_locked[state.my_active] = ""
      }
      clear_flash_fire_slot(my_flash_fire, state.my_active)
      clear_crit_boost_slot(my_crit_boost, state.my_active)
      clear_traced_slot(my_traced, state.my_active)
      // 再生力: 自分の出ていく slot。相手が skip でも交代で回復する。
      apply_regenerator_switch_out(
        my_team, state.my_active, my_megaed, my_hps,
      )
      let (tx, dead) = note_switch_hazards(
        my_team, i, my_megaed, my_hps, my_status_copy, my_ranks,
        state.my_stealth, state.my_spikes, my_toxic_now, state.my_web, state.weather,
      )
      my_toxic_now = tx
      // 層 0 では dead は false。ひんしの登場はいかくを撃たない。
      if !dead {
        // 登場時いかく: 相手が skip でも交代登場で発動する。
        apply_intimidate_entry(
          my_team,
          i,
          my_megaed,
          my_ranks,
          opp_team,
          state.opp_active,
          opp_megaed,
          opp_ranks,
          target_sub=state.opp_sub,
        )
        apply_trace_after_switch(
          my_team_base, i, my_megaed, my_traced, my_ranks,
          opp_team_base, state.opp_active, opp_megaed, opp_traced, opp_ranks,
        )
      }
    }
    (false, Switch(j)) => {
      opp_active = j
      reset_rank_array(opp_ranks)
      if state.stat_herb_live != 0 {
        before_my_entry = my_ranks.copy()
        before_opp_entry = opp_ranks.copy()
      }
      opp_status_copy[state.opp_active] = reset_toxic_counter_on_switch(
        opp_status_copy[state.opp_active],
      )
      // Stage 4: switched-out opp slot の Protean/Libero ロックを解除。
      if state.opp_active < opp_protean_locked.length() {
        opp_protean_locked[state.opp_active] = ""
      }
      clear_flash_fire_slot(opp_flash_fire, state.opp_active)
      clear_crit_boost_slot(opp_crit_boost, state.opp_active)
      clear_traced_slot(opp_traced, state.opp_active)
      // 再生力: 相手の出ていく slot。自分が skip でも交代で回復する。
      apply_regenerator_switch_out(
        opp_team, state.opp_active, opp_megaed, opp_hps,
      )
      let (tx, dead) = note_switch_hazards(
        opp_team, j, opp_megaed, opp_hps, opp_status_copy, opp_ranks,
        state.opp_stealth, state.opp_spikes, opp_toxic_now, state.opp_web, state.weather,
      )
      opp_toxic_now = tx
      if !dead {
        // 登場時いかく: 相手が skip でも交代登場で発動する。
        apply_intimidate_entry(
          opp_team,
          j,
          opp_megaed,
          opp_ranks,
          my_team,
          state.my_active,
          my_megaed,
          my_ranks,
          target_sub=state.my_sub,
        )
        apply_trace_after_switch(
          opp_team_base, j, opp_megaed, opp_traced, opp_ranks,
          my_team_base, state.my_active, my_megaed, my_traced, my_ranks,
        )
      }
    }
    (true, UseMove(mi)) => {
      if mega_trigger {
        my_megaed[state.my_active] = true
        my_mega_used = true
        // Stage 5: mega は Protean ロックを解除し再発動可能にする (megaed と対)。
        if state.my_active < my_protean_locked.length() {
          my_protean_locked[state.my_active] = ""
        }
        clear_traced_slot(my_traced, state.my_active)
      }
      // Phase 2-E (#91): damage application + post-hit effects + 4 fanout
      // are handled per-variant in the Some(...) arm via
      // apply_damage_variants_fanout. Pre-damage HP is captured here so
      // resist-berry / sash gating can compare against full HP.
      pre_dmg_defender_hp = opp_hps[state.opp_active]
      attack_event = Some(
        (true, state.opp_active, my_team[state.my_active].moves[mi], mi),
      )
      mark_move_used_inplace(my_moves_used, state.my_active, mi)
    }
    (false, UseMove(mj)) => {
      if mega_trigger {
        opp_megaed[state.opp_active] = true
        opp_mega_used = true
        // Stage 5: mega は Protean ロックを解除し再発動可能にする (megaed と対)。
        if state.opp_active < opp_protean_locked.length() {
          opp_protean_locked[state.opp_active] = ""
        }
        clear_traced_slot(opp_traced, state.opp_active)
      }
      // Phase 2-E (#91): see (true, UseMove) for rationale.
      pre_dmg_defender_hp = my_hps[state.my_active]
      attack_event = Some(
        (false, state.my_active, opp_team[state.opp_active].moves[mj], mj),
      )
      mark_move_used_inplace(opp_moves_used, state.opp_active, mj)
    }
    (_, _) => ()
  }
  my_team = overlay_traced_team(my_team_base, my_traced, my_megaed)
  opp_team = overlay_traced_team(opp_team_base, opp_traced, opp_megaed)
  // しろいハーブ: 登場時いかく / メガ進化の直後に両 active を判定する (transition_with_cache
  // と同じ位置。ここでは技は撃たれないので、登場・メガの後で判定すれば各判定点を覆う)。
  settle_pair_herbs(
    state.stat_herb_live, before_my_entry, before_opp_entry,
    my_team, my_active, my_hps, my_ranks, my_item_consumed,
    opp_team, opp_active, opp_hps, opp_ranks, opp_item_consumed,
  )
  let base_state : SwitchingGameState = {
    my_active,
    opp_active,
    my_hps,
    opp_hps,
    my_ranks,
    opp_ranks,
    my_mega_used,
    opp_mega_used,
    my_megaed,
    opp_megaed,
    my_status: my_status_copy,
    opp_status: opp_status_copy,
    my_must_recharge,
    opp_must_recharge,
    my_crit_boost,
    opp_crit_boost,
    my_item_consumed,
    opp_item_consumed,
    my_item_override: state.my_item_override,
    opp_item_override: state.opp_item_override,
    // ばけのかわ: partial-act でも剥がれ状態は書き換えず持ち越す。bust 書き込み
    // は attack_event の apply_damage_variants_fanout が担う。
    my_disguise_busted: state.my_disguise_busted.copy(),
    opp_disguise_busted: state.opp_disguise_busted.copy(),
    my_flinched: state.my_flinched,
    opp_flinched: state.opp_flinched,
    my_confusion: state.my_confusion,
    opp_confusion: state.opp_confusion,
    my_attract: state.my_attract,
    opp_attract: state.opp_attract,
    my_bind: state.my_bind,
    opp_bind: state.opp_bind,
    my_choice: state.my_choice,
    opp_choice: state.opp_choice,
    my_two_turn: state.my_two_turn,
    opp_two_turn: state.opp_two_turn,
    my_stall: state.my_stall,
    opp_stall: state.opp_stall,
    my_protect: state.my_protect,
    opp_protect: state.opp_protect,
    my_reflect: state.my_reflect,
    opp_reflect: state.opp_reflect,
    my_light: state.my_light,
    opp_light: state.opp_light,
    my_aurora: state.my_aurora,
    opp_aurora: state.opp_aurora,
    my_stealth: state.my_stealth,
    opp_stealth: state.opp_stealth,
    my_spikes: state.my_spikes,
    opp_spikes: state.opp_spikes,
    my_toxic: my_toxic_now,
    opp_toxic: opp_toxic_now,
    my_web: state.my_web,
    opp_web: state.opp_web,
    my_perish: state.my_perish,
    opp_perish: state.opp_perish,
    my_sub: state.my_sub,
    opp_sub: state.opp_sub,
    my_fresh: state.my_fresh,
    opp_fresh: state.opp_fresh,
    my_moves_used,
    opp_moves_used,
    weather: state.weather,
    weather_turns_left: state.weather_turns_left,
    my_leech_seeded: state.my_leech_seeded.copy(),
    opp_leech_seeded: state.opp_leech_seeded.copy(),
    my_protean_locked,
    opp_protean_locked,
    my_wish_turns: state.my_wish_turns,
    opp_wish_turns: state.opp_wish_turns,
    field: state.field,
    field_turns_left: state.field_turns_left,
    my_flash_fire,
    opp_flash_fire,
    my_traced,
    opp_traced,
    turn: state.turn + 1,
    stat_herb_live: state.stat_herb_live,
  }
  match attack_event {
    None => [(1.0, base_state)]
    Some((attacker_is_me, target_slot, used_move, mv_idx)) => {
      let attacker_slot = target_active(base_state, attacker_is_me)
      let atk_team_tt = if attacker_is_me { my_team } else { opp_team }
      let def_team_tt = if attacker_is_me { opp_team } else { my_team }
      let atk_lock_tt = if attacker_is_me {
        state.my_two_turn
      } else {
        state.opp_two_turn
      }
      let def_lock_tt = if attacker_is_me {
        state.opp_two_turn
      } else {
        state.my_two_turn
      }
      let atk_mega_tt = if attacker_is_me {
        base_state.my_megaed[state.my_active]
      } else {
        base_state.opp_megaed[state.opp_active]
      }
      let base_state = match gate_two_turn_attack(
          base_state,
          attacker_is_me,
          attacker_slot,
          target_slot,
          used_move,
          mv_idx,
          atk_team_tt,
          def_team_tt,
          atk_mega_tt,
          atk_lock_tt,
          def_lock_tt,
        ) {
        TwoTurnStop(st) => return [(1.0, st)]
        TwoTurnGo(st) => st
      }
      let attacker_ranks = if attacker_is_me {
        base_state.my_ranks
      } else {
        base_state.opp_ranks
      }
      let defender_ranks = if attacker_is_me {
        base_state.opp_ranks
      } else {
        base_state.my_ranks
      }
      let attacker_team = if attacker_is_me { my_team } else { opp_team }
      let defender_team_eff = if attacker_is_me { opp_team } else { my_team }
      let attacker_mega = if attacker_is_me {
        base_state.my_megaed[state.my_active]
      } else {
        base_state.opp_megaed[state.opp_active]
      }
      let defender_mega = if attacker_is_me {
        base_state.opp_megaed[target_slot]
      } else {
        base_state.my_megaed[target_slot]
      }
      if is_protect_move(used_move.name) {
        return protect_use_outcomes(
          base_state, attacker_is_me, attacker_slot, attacker_team, used_move,
        )
      }
      // Stage G-3: partial-act (相手が para/sleep/miss で skip) でも actor の
      // priority 技は Psychic 下の grounded defender に当たってはならない。
      // resolve_attacker_leg / Switch-vs-UseMove path と同じ guard を funnel する。
      // 優先度は特性補正込み。
      let atk_hp_partial = if attacker_is_me {
        base_state.my_hps[attacker_slot]
      } else {
        base_state.opp_hps[attacker_slot]
      }
      if psychic_blocks_priority(
          base_state.field,
          combatant_move_priority(
            attacker_team[attacker_slot],
            used_move,
            atk_hp_partial,
            attacker_mega,
          ),
          defender_team_eff[target_slot],
          defender_mega,
          attacker_ability=effective_combatant(
            attacker_team[attacker_slot],
            attacker_mega,
          ).ability,
        ) {
        return [(1.0, base_state)]
      }
      // ねこだまし / であいがしら の失敗ゲート。fresh の更新は attempt_turn の出口で行う。
      let user_fresh = if attacker_is_me {
        base_state.my_fresh
      } else {
        base_state.opp_fresh
      }
      if fake_out_fails(used_move, user_fresh) ||
        first_impression_fails(used_move, user_fresh) {
        return [(1.0, base_state)]
      }
      // 動かなかった側の選択技。実行できたかは見ない (リチャージ・眠りでも選択は残る)。
      // ゲートは選択の実効優先度を見る。
      let foe_move = if attacker_is_me {
        action_move_of(opp_team, state.opp_active, idle_action)
      } else {
        action_move_of(my_team, state.my_active, idle_action)
      }
      let foe_eff = effective_combatant(
        defender_team_eff[target_slot],
        defender_mega,
      )
      let foe_hp_partial = if attacker_is_me {
        base_state.opp_hps[target_slot]
      } else {
        base_state.my_hps[target_slot]
      }
      if upper_hand_fails(
          used_move,
          foe_move,
          foe_ability=foe_eff.ability,
          foe_hp=foe_hp_partial,
          foe_max_hp=combatant_max_hp(foe_eff),
        ) {
        return [(1.0, base_state)]
      }
      match status_move_fail_state(
        base_state,
        attacker_is_me,
        attacker_slot,
        target_slot,
        attacker_team,
        defender_team_eff,
        used_move,
        foe_hp_partial,
      ) {
        Some(st) => return [(1.0, st)]
        None => ()
      }
      match perish_song_or_none(
        base_state,
        attacker_is_me,
        attacker_slot,
        target_slot,
        attacker_team,
        defender_team_eff,
        used_move,
        charged_vanish_name(def_team_tt, target_slot, def_lock_tt),
      ) {
        Some(outs) => return outs
        None => ()
      }
      match focus_energy_or_none(base_state, attacker_is_me, attacker_slot, used_move) {
        Some(outs) => return outs
        None => ()
      }
      let attacker_burn = if attacker_is_me {
        is_burned(state.my_status[state.my_active])
      } else {
        is_burned(state.opp_status[state.opp_active])
      }
      let atk_item_consumed = if attacker_is_me {
        base_state.my_item_consumed[state.my_active]
      } else {
        base_state.opp_item_consumed[state.opp_active]
      }
      let def_item_consumed = if attacker_is_me {
        if target_slot < base_state.opp_item_consumed.length() {
          base_state.opp_item_consumed[target_slot]
        } else {
          false
        }
      } else if target_slot < base_state.my_item_consumed.length() {
        base_state.my_item_consumed[target_slot]
      } else {
        false
      }
      // Protean/Libero: 攻撃側 (attacker_slot) のロックで attacker STAB を、
      // 被弾側 (target_slot) のロックで防御相性を override する。
      let atk_protean_locked = protean_locked_of(
        base_state, attacker_is_me, attacker_slot,
      )
      let def_protean_locked = protean_locked_of(
        base_state,
        !attacker_is_me,
        target_slot,
      )
      // ばけのかわ: 被弾側 slot が ばけのかわ intact なら初段ブロック + chip。
      let def_disguise_intact = disguise_intact_of(
        base_state,
        attacker_is_me,
        defender_team_eff,
        target_slot,
        attacker_ability=effective_combatant(
          attacker_team[attacker_slot],
          attacker_mega,
        ).ability,
      )
      let (atk_flash_fire, def_flash_fire) = side_flash_fire(
        base_state.my_flash_fire,
        base_state.opp_flash_fire,
        attacker_is_me,
        attacker_slot,
        target_slot,
      )
      let outcomes = damage_variants_cached(
        dmg_cache,
        attacker_is_me,
        attacker_slot,
        attacker_ranks,
        target_slot,
        defender_ranks,
        mv_idx,
        my_team,
        opp_team,
        atk_mega=attacker_mega,
        def_mega=defender_mega,
        atk_burn=attacker_burn,
        atk_item_consumed~,
        def_item_consumed~,
        weather=base_state.weather,
        field=base_state.field,
        atk_protean_locked~,
        def_protean_locked~,
        def_disguise_intact~,
        atk_flash_fire~,
        def_flash_fire~,
        atk_crit_boost=crit_boost_at(
          if attacker_is_me { base_state.my_crit_boost } else { base_state.opp_crit_boost },
          attacker_slot,
        ),
        def_poisoned=is_poisoned_at(
          if attacker_is_me { base_state.opp_status } else { base_state.my_status },
          target_slot,
        ),
        atk_hp=if attacker_is_me {
          base_state.my_hps[attacker_slot]
        } else {
          base_state.opp_hps[attacker_slot]
        },
        def_hp=pre_dmg_defender_hp,
      )
      let hit_outcomes = scale_two_turn_outcomes(
        outcomes,
        used_move.name,
        base_state.weather,
        charged_vanish_name(def_team_tt, target_slot, def_lock_tt),
      )
      let holder_sub = if attacker_is_me {
        base_state.opp_sub
      } else {
        base_state.my_sub
      }
      let atk_effective = effective_combatant(attacker_team[attacker_slot], attacker_mega)
      let def_effective = effective_combatant(defender_team_eff[target_slot], defender_mega)
      if used_move.category != @model.Status &&
        substitute_blocks_hit(holder_sub, atk_effective.ability, used_move) {
        return substitute_hit_leaves(
          base_state,
          hit_outcomes,
          attacker_is_me,
          attacker_slot,
          target_slot,
          used_move,
          attacker_team,
          defender_team_eff,
          pre_dmg_defender_hp,
          dmg_cache.extra_live,
          pivot_bench,
          [],
          [],
        )
      }
      let hit_leaves = apply_damage_variants_fanout(
        base_state,
        hit_outcomes,
        attacker_is_me~,
        attacker_active=attacker_slot,
        defender_active=target_slot,
        attacker_move=used_move,
        attacker_team~,
        defender_team=defender_team_eff,
        pre_dmg_defender_hp~,
        extra_live=dmg_cache.extra_live,
        pivot_bench~,
      )
      item_hit_leaves(
        hit_leaves,
        hit_outcomes,
        attacker_is_me,
        attacker_slot,
        target_slot,
        atk_effective,
        def_effective,
        used_move,
        false,
      )
    }
  }
}

///|
/// Consume the `must_recharge` flag for active slots that started the turn
/// with the flag set — their mandatory skip is now paid. Slots that gained
/// the flag *during* this turn (recharge-move hit landing) must keep it so
/// the penalty fires next turn. Called once per branch outcome in
/// `attempt_turn_with_cache`; returns a copy with the two flags cleared iff
/// the corresponding `*_start_was_recharging` flag was `true`.
fn clear_consumed_recharge(
  state : SwitchingGameState,
  my_start_active : Int,
  my_start_was_recharging : Bool,
  opp_start_active : Int,
  opp_start_was_recharging : Bool,
) -> SwitchingGameState {
  let my_mr = state.my_must_recharge.copy()
  let opp_mr = state.opp_must_recharge.copy()
  if my_start_was_recharging &&
    my_start_active >= 0 &&
    my_start_active < my_mr.length() {
    my_mr[my_start_active] = false
  }
  if opp_start_was_recharging &&
    opp_start_active >= 0 &&
    opp_start_active < opp_mr.length() {
    opp_mr[opp_start_active] = false
  }
  { ..state, my_must_recharge: my_mr, opp_must_recharge: opp_mr }
}

///|
/// Tolerance for the node-level pure-saddle early-exit in `value`. When the
/// fully-filled payoff matrix has `maxmin == minmax` within this tolerance, we
/// skip the LP solve and return the saddle value directly. Matches the solver-
/// level `SADDLE_TOL` in spirit; kept separate so the payoff layer can be
/// tuned independently of the LP solver's internal tolerance.
const VALUE_SADDLE_TOL : Double = 1.0e-10

///|
/// Tolerance for the β- and α-cutoffs in `value`: the β-cutoff fires when the
/// running pure-maximin lower bound reaches `beta - ε`, and the α-cutoff when
/// the pure-minimax upper bound falls to `alpha + ε`.
const VALUE_PRUNE_EPS : Double = 1.0e-12

///|
/// Global diagnostics counter: how often the recursive DP path silently
/// degraded to 0.0 on a solver failure. Tests can verify a given fixture
/// does NOT exercise this path (= baseline for the scope-out claim
/// "internal callsites are unaffected by the cli_select fallback").
///
/// This is intentionally NOT thread-safe: pkdx's switching_game DP runs
/// single-threaded per process (parallelism happens at the outer shard
/// level in cli_select). If parallel DP is ever introduced, swap to
/// AtomicInt or similar.
pub let silent_dp_fallback_count : Ref[Int] = { val: 0 }

///|
/// Observational counters for `pkdx select-bench`.
///
/// Default `dp_profile_enabled = false`. While false, `value` and
/// `screen_nash_scores` only read the flag; they do not change returned
/// values, prune decisions, or which solver runs. While true, the counters
/// below increment. Not thread-safe — same constraint as
/// `silent_dp_fallback_count`. `dp_profile_nodes` counts cache misses
/// (expanded DP nodes). `dp_profile_lp` counts `solve_zero_sum` calls inside
/// `value` that returned `Optimal` (saddle / prune paths are not LPs).
/// `dp_profile_screen_lp` counts the Phase B screening Nash solve.
pub let dp_profile_enabled : Ref[Bool] = { val: false }

///|
pub let dp_profile_nodes : Ref[Int] = { val: 0 }

///|
pub let dp_profile_hits : Ref[Int] = { val: 0 }

///|
pub let dp_profile_lp : Ref[Int] = { val: 0 }

///|
pub let dp_profile_lp_fail : Ref[Int] = { val: 0 }

///|
pub let dp_profile_saddle : Ref[Int] = { val: 0 }

///|
pub let dp_profile_pruned : Ref[Int] = { val: 0 }

///|
pub let dp_profile_screen_lp : Ref[Int] = { val: 0 }

///|
pub fn dp_profile_reset() -> Unit {
  dp_profile_nodes.val = 0
  dp_profile_hits.val = 0
  dp_profile_lp.val = 0
  dp_profile_lp_fail.val = 0
  dp_profile_saddle.val = 0
  dp_profile_pruned.val = 0
  dp_profile_screen_lp.val = 0
}

///|
fn dp_profile_add(counter : Ref[Int]) -> Unit {
  if dp_profile_enabled.val {
    counter.val = counter.val + 1
  }
}

///|
/// Recursive Nash value of a `SwitchingGameState`. Solves a per-state zero-sum
/// matrix whose cells are `value(next_state, ...)` for each action pair.
/// Memoized by `cache` (state-value memo) and `dmg_cache` (damage-table memo);
/// both caches' hit/miss counters are recorded on `stats` and `dmg_cache`
/// respectively.
///
/// ## αβ-pruning semantics
///
/// `alpha` / `beta` bracket the range of values the caller cares about:
/// `alpha ≤ v ≤ beta`. Both bounds are used, and in either cutoff `value`
/// returns a bound instead of the exact Nash value and does not cache it:
///
/// - β-cutoff: while filling rows, `value` keeps the pure-maximin lower bound
///   `lower = max_i min_j A[i][j]` (Nash ≥ `lower`). Once
///   `lower ≥ beta - VALUE_PRUNE_EPS`, it skips the remaining rows and returns
///   `lower`, a lower bound on the Nash value.
/// - α-cutoff: after all rows are filled, it computes the pure-minimax upper
///   bound `upper = min_j max_i A[i][j]` (Nash ≤ `upper`). If
///   `upper ≤ alpha + VALUE_PRUNE_EPS`, it skips the LP and returns `upper`,
///   an upper bound on the Nash value.
///
/// The recursion is **conservative**: it only prunes at the current node and
/// always calls children with the full range `(-1.0, +1.0)`. Payoffs lie in
/// `[-1, +1]`, so with that range a cutoff fires only when the bound is
/// within `VALUE_PRUNE_EPS` of ±1, and the returned bound is within that
/// margin of the exact value.
pub fn value(
  state : SwitchingGameState,
  my_team : Array[Combatant],
  opp_team : Array[Combatant],
  turn_limit : Int,
  cache : @hashmap.HashMap[SwitchingGameState, Double],
  stats : ValueStats,
  dmg_cache : DamageCache,
  alpha? : Double = -1.0,
  beta? : Double = 1.0,
  depth? : Int = 0,
) -> Double {
  match terminal_value(state, my_team, opp_team, turn_limit) {
    Some(v) => return v
    None => ()
  }
  match cache.get(state) {
    Some(v) => {
      stats.hits = stats.hits + 1
      dp_profile_add(dp_profile_hits)
      return v
    }
    None => {
      stats.misses = stats.misses + 1
      dp_profile_add(dp_profile_nodes)
    }
  }
  let my_team = live_roster(my_team, state.my_item_consumed, item_override=state.my_item_override)
  let opp_team = live_roster(opp_team, state.opp_item_consumed, item_override=state.opp_item_override)
  let actions_me = alive_actions(
    state.my_active,
    state.my_hps,
    my_team,
    state.my_mega_used,
    must_recharge=state.my_must_recharge[state.my_active],
    moves_used=state.my_moves_used,
    can_switch=bind_switch_free(
      state.my_bind,
      my_team[state.my_active],
      state.my_active < state.my_megaed.length() &&
      state.my_megaed[state.my_active],
      protean_locked_of(state, true, state.my_active),
    ),
    choice_lock=effective_choice_lock(
      my_team[state.my_active].item,
      slot_flag(state.my_item_consumed, state.my_active),
      state.my_choice,
    ),
    two_turn_lock=state.my_two_turn,
  )
  let actions_opp = alive_actions(
    state.opp_active,
    state.opp_hps,
    opp_team,
    state.opp_mega_used,
    must_recharge=state.opp_must_recharge[state.opp_active],
    moves_used=state.opp_moves_used,
    can_switch=bind_switch_free(
      state.opp_bind,
      opp_team[state.opp_active],
      state.opp_active < state.opp_megaed.length() &&
      state.opp_megaed[state.opp_active],
      protean_locked_of(state, false, state.opp_active),
    ),
    choice_lock=effective_choice_lock(
      opp_team[state.opp_active].item,
      slot_flag(state.opp_item_consumed, state.opp_active),
      state.opp_choice,
    ),
    two_turn_lock=state.opp_two_turn,
  )
  if actions_me.length() == 0 {
    return -1.0
  }
  if actions_opp.length() == 0 {
    return 1.0
  }
  let rows = actions_me.length()
  let cols = actions_opp.length()
  let data = Array::make(rows, ([] : Array[Double]))
  for i in 0..<rows {
    data[i] = Array::make(cols, 0.0)
  }
  let mut total_outcomes = 0
  // Running pure-maximin lower bound on the Nash value. Nash(A) ≥ max_i row_min_i
  // holds for every filled row, so once this lower bound is ≥ β we can
  // return it: the caller only needs `≤ β` to be informative.
  let mut lower = -2.0 // sentinel: any actual row_min ∈ [-1, +1] will dominate
  let mut pruned_early = false
  for i in 0..<rows {
    let mut row_min = 2.0 // sentinel: any actual cell ∈ [-1, +1] will dominate
    for j in 0..<cols {
      let outcomes = attempt_turn_with_cache(
        state,
        actions_me[i],
        actions_opp[j],
        my_team,
        opp_team,
        dmg_cache,
      )
      total_outcomes = total_outcomes + outcomes.length()
      let mut ev = 0.0
      for outcome in outcomes {
        let (prob, next) = outcome
        ev += prob *
          value(
            next,
            my_team,
            opp_team,
            turn_limit,
            cache,
            stats,
            dmg_cache,
            depth=depth + 1,
          )
      }
      data[i][j] = ev
      if ev < row_min {
        row_min = ev
      }
    }
    if row_min > lower {
      lower = row_min
    }
    // β-cutoff: Nash(A) ≥ lower ≥ β ⇒ caller's interest range exhausted.
    if lower >= beta - VALUE_PRUNE_EPS {
      pruned_early = true
      break
    }
  }
  if pruned_early {
    // Do NOT cache: the returned value is a lower bound, not the exact Nash.
    // A different caller with a wider β would miss the true value.
    dp_profile_add(dp_profile_pruned)
    maybe_emit_dp_node(stats, depth, rows, cols, total_outcomes, "pruned")
    return lower
  }
  // All rows filled: compute upper = min over j of col_max[j], which is now
  // the tight minimax bound on this node's Nash value (Nash(A) ≤ upper).
  let mut upper = 2.0
  for j in 0..<cols {
    let mut col_max = -2.0
    for i in 0..<rows {
      let v = data[i][j]
      if v > col_max {
        col_max = v
      }
    }
    if col_max < upper {
      upper = col_max
    }
  }
  // α-cutoff: caller's interest range is `[alpha, beta]`. If Nash ≤ upper ≤ α,
  // we know the value is below the caller's threshold without solving the LP.
  // Return `upper` as a valid upper bound; do NOT cache because a different
  // caller with a tighter `α` would miss the true Nash. Symmetric to the
  // β-cutoff above (which returns `lower` as a valid lower bound).
  if upper <= alpha + VALUE_PRUNE_EPS {
    dp_profile_add(dp_profile_pruned)
    maybe_emit_dp_node(stats, depth, rows, cols, total_outcomes, "alpha_pruned")
    return upper
  }
  // Pure saddle check: maxmin == minmax within tolerance ⇒ skip the LP. Speeds
  // up trivially-resolved subgames and avoids funnelling highly degenerate
  // matrices into the simplex path.
  if upper - lower <= VALUE_SADDLE_TOL {
    let saddle = (upper + lower) / 2.0
    cache.set(state, saddle)
    dp_profile_add(dp_profile_saddle)
    maybe_emit_dp_node(stats, depth, rows, cols, total_outcomes, "saddle")
    return saddle
  }
  let m = match @nash.FiniteMatrix::new(data) {
    Ok(x) => x
    Err(_) => return 0.0
  }
  let lp = @nash.solve_zero_sum(m) catch {
    _ => {
      silent_dp_fallback_count.val = silent_dp_fallback_count.val + 1
      dp_profile_add(dp_profile_lp_fail)
      return 0.0
    }
  }
  let result = match lp {
    Optimal(value~, ..) => {
      dp_profile_add(dp_profile_lp)
      value
    }
    _ => {
      dp_profile_add(dp_profile_lp_fail)
      0.0
    }
  }
  cache.set(state, result)
  maybe_emit_dp_node(stats, depth, rows, cols, total_outcomes, "nash")
  result
}

///|
/// Emit a `DpNode` checkpoint when the running miss-count crosses the
/// `log_every` gate. Called from `value()` at each non-pruned exit so the
/// payload reflects the node that actually completed (depth + matrix dims +
/// outcome count + classification).
fn maybe_emit_dp_node(
  stats : ValueStats,
  depth : Int,
  rows : Int,
  cols : Int,
  outcomes : Int,
  classification : String,
) -> Unit {
  if stats.log_every > 0 && stats.misses - stats.last_logged >= stats.log_every {
    stats.last_logged = stats.misses
    (stats.progress)(
      DpNode(
        stats.misses,
        stats.hits,
        depth,
        rows,
        cols,
        outcomes,
        classification,
      ),
    )
  }
}

///|
/// Entry point: compute the Nash value of a SwitchingGame between `my_team`
/// and `opp_team` starting at full HP with active slot 0 on each side, zero
/// ranks, and `turn = 0`. Return value is in `[-1, +1]`. Priority and
/// stat-boost metadata are read directly from each `move.priority` /
/// `move.stat_effects` — populate those fields via `pkdx moves` (which JOINs
/// `move_meta`) before building the combatants.
pub fn switching_game_winrate(
  my_team : Array[Combatant],
  opp_team : Array[Combatant],
  turn_limit : Int,
  disk? : @damage_cache.DamageDiskCache? = None,
  progress? : (ProgressEvent) -> Unit = noop_progress,
  dp_log_every? : Int = 0,
  my_fresh? : Bool? = None,
  opp_fresh? : Bool? = None,
) -> Double {
  let (v, _, _) = switching_game_winrate_stats(
    my_team,
    opp_team,
    turn_limit,
    disk~,
    progress~,
    dp_log_every~,
    my_fresh~,
    opp_fresh~,
  )
  v
}

///|
/// Same as `switching_game_winrate`, but also returns the `ValueStats` and
/// `DamageCache` collected during the recursion. Useful for CI smoke tests
/// and diagnostics that need to sanity-check cache behaviour at larger
/// `turn_limit`.
pub fn switching_game_winrate_stats(
  my_team : Array[Combatant],
  opp_team : Array[Combatant],
  turn_limit : Int,
  disk? : @damage_cache.DamageDiskCache? = None,
  progress? : (ProgressEvent) -> Unit = noop_progress,
  dp_log_every? : Int = 0,
  my_fresh? : Bool? = None,
  opp_fresh? : Bool? = None,
) -> (Double, ValueStats, DamageCache) {
  let my_hps = Array::make(my_team.length(), 0)
  let opp_hps = Array::make(opp_team.length(), 0)
  for i in 0..<my_team.length() {
    my_hps[i] = combatant_max_hp(my_team[i])
  }
  for i in 0..<opp_team.length() {
    opp_hps[i] = combatant_max_hp(opp_team[i])
  }
  let state : SwitchingGameState = {
    my_active: 0,
    opp_active: 0,
    my_hps,
    opp_hps,
    my_ranks: zero_ranks(),
    opp_ranks: zero_ranks(),
    my_mega_used: false,
    opp_mega_used: false,
    my_megaed: Array::make(my_team.length(), false),
    opp_megaed: Array::make(opp_team.length(), false),
    my_status: zero_status(my_team.length()),
    opp_status: zero_status(opp_team.length()),
    my_must_recharge: Array::make(my_team.length(), false),
    my_crit_boost: Array::make(my_team.length(), 0),
    opp_must_recharge: Array::make(opp_team.length(), false),
    opp_crit_boost: Array::make(opp_team.length(), 0),
    my_item_consumed: Array::make(my_team.length(), false),
    opp_item_consumed: Array::make(opp_team.length(), false),
    my_item_override: [],
    opp_item_override: [],
    my_disguise_busted: Array::make(my_team.length(), false),
    opp_disguise_busted: Array::make(opp_team.length(), false),
    my_flinched: false,
    opp_flinched: false,
    my_confusion: 0,
    opp_confusion: 0,
    my_attract: 0,
    opp_attract: 0,
    my_bind: 0,
    opp_bind: 0,
    my_choice: -1,
    opp_choice: -1,
    my_two_turn: -1,
    opp_two_turn: -1,
    my_stall: 0,
    opp_stall: 0,
    my_protect: 0,
    opp_protect: 0,
    my_reflect: 0,
    opp_reflect: 0,
    my_light: 0,
    opp_light: 0,
    my_aurora: 0,
    opp_aurora: 0,
    my_stealth: 0,
    opp_stealth: 0,
    my_spikes: 0,
    opp_spikes: 0,
    my_toxic: 0,
    opp_toxic: 0,
    my_web: 0,
    opp_web: 0,
    my_perish: 0,
    opp_perish: 0,
    my_sub: 0,
    opp_sub: 0,
    // 省略時は None。バトル開始のリードで ねこだまし / であいがしら を撃たせるときは Some(true)。
    my_fresh: my_fresh,
    opp_fresh: opp_fresh,
    my_moves_used: Array::make(my_team.length(), 0),
    opp_moves_used: Array::make(opp_team.length(), 0),
    weather: @model.Weather::None,
    weather_turns_left: 0,
    my_leech_seeded: Array::make(my_team.length(), false),
    opp_leech_seeded: Array::make(opp_team.length(), false),
    my_protean_locked: Array::make(my_team.length(), ""),
    opp_protean_locked: Array::make(opp_team.length(), ""),
    my_wish_turns: no_wish_pending(my_team.length()),
    opp_wish_turns: no_wish_pending(opp_team.length()),
    field: @model.Field::None,
    field_turns_left: 0,
    my_flash_fire: Array::make(my_team.length(), false),
    opp_flash_fire: Array::make(opp_team.length(), false),
    my_traced: Array::make(my_team.length(), ""),
    opp_traced: Array::make(opp_team.length(), ""),
    turn: 0,
    stat_herb_live: roster_stat_herb_live(my_team, opp_team),
  }
  // 登場時いかく: 先発 lead 同士 (双方 slot 0、megaed 全 false)。再帰前なので
  // state の rank 配列を直接 mutate してよい。どちらもトレースでないときは
  // 下の 2 呼び出しが従来どおり自分→相手の順。
  let before_my_lead = stage_snapshot(state.stat_herb_live, state.my_ranks)
  let before_opp_lead = stage_snapshot(state.stat_herb_live, state.opp_ranks)
  match resolve_trace_entries(
    my_team, 0, state.my_megaed, state.my_status, state.my_ranks, state.my_traced,
    opp_team, 0, state.opp_megaed, state.opp_status, state.opp_ranks, state.opp_traced,
  ) {
    None => {
      apply_intimidate_entry(
        my_team, 0, state.my_megaed, state.my_ranks,
        opp_team, 0, state.opp_megaed, state.opp_ranks,
        target_sub=state.opp_sub,
      )
      apply_intimidate_entry(
        opp_team, 0, state.opp_megaed, state.opp_ranks,
        my_team, 0, state.my_megaed, state.my_ranks,
        target_sub=state.my_sub,
      )
    }
    Some(snaps) =>
      if snaps.length() >= 2 {
        let cache : @hashmap.HashMap[SwitchingGameState, Double] = @hashmap.HashMap([])
        let stats = new_stats_with_progress(progress, dp_log_every)
        let dmg_cache = new_damage_cache(disk~)
        arm_v130_cache(dmg_cache, my_team, opp_team)
        let mut v = 0.0
        for snap in snaps {
          let my_ranks = state.my_ranks.copy()
          let opp_ranks = state.opp_ranks.copy()
          let my_traced = state.my_traced.copy()
          let opp_traced = state.opp_traced.copy()
          let my_hps = state.my_hps.copy()
          let opp_hps = state.opp_hps.copy()
          let my_item = state.my_item_consumed.copy()
          let opp_item = state.opp_item_consumed.copy()
          install_trace_snap(snap, my_ranks, opp_ranks, my_traced, opp_traced)
          settle_pair_herbs(
            state.stat_herb_live, before_my_lead, before_opp_lead,
            my_team, 0, my_hps, my_ranks, my_item,
            opp_team, 0, opp_hps, opp_ranks, opp_item,
          )
          let branched = {
            ..state,
            my_ranks,
            opp_ranks,
            my_traced,
            opp_traced,
            my_hps,
            opp_hps,
            my_item_consumed: my_item,
            opp_item_consumed: opp_item,
          }
          v = v + snap.prob * value(
            branched, my_team, opp_team, turn_limit, cache, stats, dmg_cache,
          )
        }
        stats.cached_states = cache.length()
        return (v, stats, dmg_cache)
      } else {
        install_trace_snap(
          snaps[0], state.my_ranks, state.opp_ranks, state.my_traced, state.opp_traced,
        )
      }
  }
  // しろいハーブ: 先発の登場時いかく直後に両 lead を判定する (rank 配列は state 直書き)。
  settle_pair_herbs(
    state.stat_herb_live, before_my_lead, before_opp_lead,
    my_team, 0, state.my_hps, state.my_ranks, state.my_item_consumed,
    opp_team, 0, state.opp_hps, state.opp_ranks, state.opp_item_consumed,
  )
  let cache : @hashmap.HashMap[SwitchingGameState, Double] = @hashmap.HashMap([])
  let stats = new_stats_with_progress(progress, dp_log_every)
  let dmg_cache = new_damage_cache(disk~)
  arm_v130_cache(dmg_cache, my_team, opp_team)
  let v = value(state, my_team, opp_team, turn_limit, cache, stats, dmg_cache)
  stats.cached_states = cache.length()
  (v, stats, dmg_cache)
}

///|
/// Enumerate legal actions for a side whose `active` slot is Pokemon `active`.
/// If `active` is alive, all of its moves (power=0 included) are legal. If
/// `active` is fainted (HP = 0), only `Switch(i)` actions to alive teammates
/// are legal (forced-switch semantics).
///
/// When this side has not yet consumed its mega (`mega_used = false`) and the
/// active carries a `mega_form`, one `Mega(mi)` action is appended per move,
/// letting the caller decide whether to trade the mega now (in exchange for
/// post-mega stats / type / ability on this turn's attack).
///
/// When `must_recharge` is true the entire turn is forfeit on this side —
/// matches the mainline behaviour for Hyper Beam / Giga Impact / Blast Burn /
/// Hydro Cannon / Frenzy Plant, where the next turn is fully skipped (no
/// move, no mega, no switch). A single `UseMove(0)` placeholder is returned
/// so the game tree still has exactly one branch; `per_side_attempt` will
/// short-circuit it to `acts=false`.
pub fn alive_actions(
  active : Int,
  hps : Array[Int],
  team : Array[Combatant],
  mega_used : Bool,
  must_recharge? : Bool = false,
  moves_used? : Array[Int] = [],
  can_switch? : Bool = true,
  choice_lock? : Int = -1,
  two_turn_lock? : Int = -1,
) -> Array[ActionKind] {
  let active_alive = hps[active] > 0
  if must_recharge && active_alive {
    return [UseMove(0)]
  }
  // 溜め中は同じ技だけ。-1 のときはこの枝に入らず、下の行動列は従来どおり。
  // ひんしのときはここに入らず、下の強制交代が残る。
  if two_turn_lock >= 0 && active_alive && two_turn_lock < team[active].moves.length() {
    let out : Array[ActionKind] = [UseMove(two_turn_lock)]
    if can_mega(active, hps, team, mega_used) {
      out.push(Mega(two_turn_lock))
    }
    return out
  }
  // とっておき (Last Resort) のフィルタ用に slot ごとの mask を取得。
  // 旧テスト fixture など length 0 の untracked 入力は 0 扱いで
  // last_resort_barred 内の "他の技を使っていない → barred" 条件に流れ込み、
  // 1 技目に Last Resort を投げると即フィルタされる。テストが Last Resort
  // を持たないなら結果は不変。
  let used_for_slot = if active < moves_used.length() {
    moves_used[active]
  } else {
    0
  }
  let moves = team[active].moves
  let out : Array[ActionKind] = []
  let benches : Array[Int] = []
  let trapped_benches : Array[Int] = []
  if active_alive {
    for i in 0..<hps.length() {
      if i != active && hps[i] > 0 {
        trapped_benches.push(i)
        if can_switch {
          benches.push(i)
        }
      }
    }
  }
  if active_alive {
    for i in 0..<moves.length() {
      if last_resort_barred(moves, i, used_for_slot) {
        continue
      }
      // スカーフ固定。-1 のときは条件が偽で、push 順は従来どおり。
      if choice_lock >= 0 && i != choice_lock {
        continue
      }
      let pivot_benches = if is_parting_shot(moves[i].name) {
        trapped_benches
      } else {
        benches
      }
      if self_switch_action_open(moves[i].name, can_switch, pivot_benches.length()) {
        for b in pivot_benches {
          out.push(SelfSwitch(i, b))
        }
      } else {
        out.push(UseMove(i))
      }
    }
  }
  if active_alive && can_mega(active, hps, team, mega_used) {
    for i in 0..<moves.length() {
      if last_resort_barred(moves, i, used_for_slot) {
        continue
      }
      if choice_lock >= 0 && i != choice_lock {
        continue
      }
      let pivot_benches = if is_parting_shot(moves[i].name) {
        trapped_benches
      } else {
        benches
      }
      if self_switch_action_open(moves[i].name, can_switch, pivot_benches.length()) {
        for b in pivot_benches {
          out.push(MegaSelfSwitch(i, b))
        }
      } else {
        out.push(Mega(i))
      }
    }
  }
  // バインド中の生存アクティブは交代できない。ひんしの強制交代は残す。
  // `can_switch` の既定 true は、バインドが 0 の呼び出しと同じ行動列になる。
  if !active_alive || can_switch {
    for i in 0..<hps.length() {
      if i != active && hps[i] > 0 {
        out.push(Switch(i))
      }
    }
  }
  out
}
