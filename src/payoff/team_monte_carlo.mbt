///|
/// Team-level Monte Carlo rollout used by the Screened pipeline. Simulates
/// 3v3-style battles with switching as a cheap pre-screening signal for
/// `team_payoff_matrix_screened`.
///
/// Returned value is in `[-1, +1]` (own-side utility): +1 = own sweeps,
/// -1 = own swept, otherwise the HP-ratio difference clamped to that range
/// when the rollout hits `turn_limit`. Mega evolution uses the same rules as
/// SwitchingGame: once per side, before the move, on the post-mega species.
/// The rollout only adds a mega action when `can_mega` is true.

///|
/// Switch hysteresis threshold: only switch when the best alternative slot's
/// expected damage / opp_hp exceeds the current active's value by more than
/// this. Keeps the rollout from thrashing on marginal matchups.
const SWITCH_HYSTERESIS : Double = 0.05

///|
/// Compute the best avg-damage move a given attacker can land on the given
/// defender with the given ranks. Returns `0.0` when all moves are immune or
/// non-damaging. Cheap wrapper around `pick_best_move` used by the greedy
/// heuristic — the returned scalar is not the move index but the expected
/// damage scalar.
fn best_expected_damage(
  atk : Combatant,
  dfn : Combatant,
  atk_ranks : Array[Int],
  def_ranks : Array[Int],
  weather? : @model.Weather = @model.Weather::None,
  field? : @model.Field = @model.Field::None,
  atk_protean_locked? : String = "",
  def_protean_locked? : String = "",
  def_disguise_intact? : Bool = false,
  atk_hp? : Int = 0,
  atk_max_hp? : Int = 0,
  atk_flash_fire? : Bool = false,
  def_hp? : Int = -1,
  hp_live? : Int = 0,
  extra_live? : Int = 0,
  only_move? : Int = -1,
  def_reflect? : Int = 0,
  def_light? : Int = 0,
  def_aurora? : Int = 0,
) -> Double {
  // Stage 7 (Protean / Libero MC parity): override attacker / defender combatant
  // 経由で Protean ロックを適用する。メガ評価は呼び出し側が flatten 済みの
  // combatant を渡すので、ここは is_mega=false のまま `effective_combatant` を
  // 再利用する (SSoT)。`protean_locked`
  // が "" のときは override 無し (= 元 combatant そのまま、bit-exact)。
  // `protean_consumed = (locked != "")` を build_input_with_ranks に渡し、ロック中は
  // engine の Protean STAB gate を止める (override 済み type1 で通常 STAB 経路を
  // 通す)。team_perform_attack と同一の override をここでも掛けることで greedy
  // 選択と実ダメージの乖離を防ぐ。
  let atk_eff = effective_combatant(
    atk,
    false,
    protean_locked=atk_protean_locked,
  )
  let dfn_eff = effective_combatant(
    dfn,
    false,
    protean_locked=def_protean_locked,
  )
  let atk_consumed = atk_protean_locked != ""
  let mut best = 0.0
  for i in 0..<atk.moves.length() {
    if only_move >= 0 && i != only_move {
      continue
    }
    let mv = atk.moves[i]
    if mv.power <= 0 {
      continue
    }
    // Psychic Terrain priority block (DP/MC parity): grounded defender 下では
    // priority>0 の damage 期待値を 0 として評価する。これが無いと greedy が
    // 無効化される priority 技を選び続け、resolution 側で `mc_psychic_priority_
    // blocked` により毎ターン no-effect になって MC value が DP と乖離する。
    if mc_psychic_priority_blocked(
        mv,
        field,
        dfn,
        attacker_ability=atk.ability,
        attacker_hp=atk_hp,
        attacker_max_hp=atk_max_hp,
      ) {
      continue
    }
    let ar = match mv.category {
      @model.Physical => atk_ranks[0]
      @model.Special => atk_ranks[2]
      @model.Status => 0
    }
    let dr = match mv.category {
      @model.Physical => def_ranks[1]
      @model.Special => def_ranks[3]
      @model.Status => 0
    }
    let atk_for_calc = attacker_for_flash_fire(atk_eff, mv, weather, atk_flash_fire)
    let hit_wall = screen_wall(
      def_reflect, def_light, def_aurora, mv.category, atk.ability, mv.name,
    )
    let mv_calc = if hp_live == 0 && extra_live == 0 {
      mv
    } else {
      payoff_scaled_move(
        mv, atk_for_calc, dfn_eff, atk_hp, def_hp, hp_live, extra_live, acc_chance=true,
      )
    }
    let input = build_input_with_ranks(
      atk_for_calc,
      dfn_eff,
      mv_calc,
      ar,
      dr,
      weather~,
      field~,
      protean_consumed=atk_consumed,
      wall=hit_wall,
    )
    let r = @damage.calc_damage(input)
    // ばけのかわ (Disguise) greedy コヒーレンス: defender が intact な ばけのかわ
    // 持ちのとき、greedy が見る期待ダメージも「初段ブロック + chip」済みの reduced
    // 値にする。さもないと greedy が実際は無効化される攻撃を過大評価し、実ダメージ
    // (`team_perform_attack`) と乖離して DP / MC parity が崩れる (Protean の前例と
    // 同種)。immune (`r.is_immune`) は従来どおり 0。変換は DP と同じ
    // `disguise_reduced_mean` を variant 加重平均 (= avg_damage 相当) で適用する。
    // greedy は burn を模さないので atk_burn=false 固定 (best_expected_damage 全体
    // が burn 非考慮なのと整合)。
    // 急所は静的要素 (技・特性・道具) の急所キーだけ。揮発・毒は方策では見ない。
    let avg = policy_avg_damage(
      r,
      input,
      attack_crit_key(atk_eff, dfn_eff, false, false, mv_calc, 0, false),
      mv.category,
      def_disguise_intact,
    )
    if avg > best {
      best = avg
    }
  }
  best
}

///|
/// Team action chosen for one rollout turn: `UseMove(mv_idx)`, `Mega(mv_idx)`,
/// or `Switch(slot_idx)`. `TmMega` is legal only while `can_mega` is true.
/// `team_rollout` commits the form change and then treats it as `TmUseMove`.
priv enum TeamAction {
  TmUseMove(Int)
  TmMega(Int)
  TmSwitch(Int)
  /// とんぼがえり / ボルトチェンジ / クイックターン。技 index と交代先。
  TmSelfSwitch(Int, Int)
  TmMegaSelfSwitch(Int, Int)
}

///|
fn team_action_kind(a : TeamAction) -> ActionKind {
  match a {
    TmUseMove(i) | TmMega(i) => UseMove(i)
    TmSwitch(i) => Switch(i)
    TmSelfSwitch(i, bench) => SelfSwitch(i, bench)
    TmMegaSelfSwitch(i, bench) => MegaSelfSwitch(i, bench)
  }
}

/// 命中後交代の控え index。通常行動は -1。
fn tm_pivot_bench(action : TeamAction) -> Int {
  match action {
    TmSelfSwitch(_, bench) | TmMegaSelfSwitch(_, bench) => bench
    _ => -1
  }
}

/// この行動がバトンタッチか。ターン終了の再確定でも、まだ交代していなければ同じ技を見る。
fn tm_action_is_baton(
  action : TeamAction,
  team : Array[Combatant],
  active : Int,
) -> Bool {
  let idx = match action {
    TmUseMove(i) | TmMega(i) | TmSelfSwitch(i, _) | TmMegaSelfSwitch(i, _) => i
    TmSwitch(_) => -1
  }
  if idx < 0 || active < 0 || active >= team.length() {
    return false
  }
  if idx >= team[active].moves.length() {
    return false
  }
  is_baton_pass(team[active].moves[idx].name)
}

/// 生きている控えのうち HP が最大のスロット。同点は小さい index。いなければ -1。
fn mc_best_bench(active : Int, hps : Array[Int]) -> Int {
  let mut best = -1
  let mut best_hp = -1
  for i in 0..<hps.length() {
    if i != active && hps[i] > best_hp {
      best_hp = hps[i]
      best = i
    }
  }
  best
}

/// greedy が返した通常攻撃を、交代できるときの自己交代行動へ寄せる。
/// 控えがいない、交代できない、対象の技でないときはそのまま。
fn mc_attach_pivot(
  action : TeamAction,
  active : Int,
  team : Array[Combatant],
  hps : Array[Int],
  can_switch : Bool,
) -> TeamAction {
  if active < 0 || active >= team.length() {
    return action
  }
  let idx = match action {
    TmUseMove(i) | TmMega(i) => i
    _ => -1
  }
  if idx < 0 || idx >= team[active].moves.length() {
    return action
  }
  let pivot_name = team[active].moves[idx].name
  if !is_self_switch_move(pivot_name) {
    return action
  }
  // すてゼリフはバインド中でも交代する。ほかの自己交代は交代できるときだけ。
  if !can_switch && !is_parting_shot(pivot_name) {
    return action
  }
  let bench = mc_best_bench(active, hps)
  if bench < 0 {
    return action
  }
  match action {
    TmMega(_) => TmMegaSelfSwitch(idx, bench)
    _ => TmSelfSwitch(idx, bench)
  }
}

///|
/// Same gate as SwitchingGame `can_mega`: the side has not mega evolved, the
/// active is alive, and that active has `mega_form = Some`.
fn mc_side_can_mega(
  active : Int,
  hps : Array[Int],
  team : Array[Combatant],
  mega_used : Bool,
) -> Bool {
  if active < 0 || active >= hps.length() || active >= team.length() {
    return false
  }
  can_mega(active, hps, team, mega_used)
}

///|
/// Post-mega species written onto the combatant. HP stays at the base value.
/// `mega_form` is cleared so a later `effective_combatant(_, true)` does not
/// rebuild the species and drop a Trace overlay that was written onto
/// `ability`. Callers that still pass `is_mega=false` then read this species.
fn mc_flatten_mega(c : Combatant) -> Combatant {
  let e = effective_combatant(c, true)
  { ..e, mega_form: None }
}

///|
/// Expected damage of `atk` after mega, and the move index that damage came
/// from. Protean is cleared, matching the commit in `team_rollout`.
/// `only_move >= 0` scores that move alone (choice lock / two-turn lock).
fn mc_mega_damage(
  atk : Combatant,
  dfn : Combatant,
  atk_ranks : Array[Int],
  def_ranks : Array[Int],
  weather : @model.Weather,
  field : @model.Field,
  def_protean : String,
  def_team : Array[Combatant],
  def_slot : Int,
  def_disguise_busted : Array[Bool],
  atk_hp : Int,
  atk_max_hp : Int,
  atk_flash_fire : Bool,
  only_move : Int,
  def_reflect : Int,
  def_light : Int,
  def_aurora : Int,
  def_hp? : Int = -1,
  hp_live? : Int = 0,
  extra_live? : Int = 0,
) -> (Double, Int) {
  let view = mc_flatten_mega(atk)
  let intact = disguise_intact_mc(
    def_team,
    def_slot,
    def_disguise_busted,
    attacker_ability=view.ability,
  )
  let dmg = best_expected_damage(
    view,
    dfn,
    atk_ranks,
    def_ranks,
    weather~,
    field~,
    atk_protean_locked="",
    def_protean_locked=def_protean,
    def_disguise_intact=intact,
    atk_hp~,
    atk_max_hp~,
    atk_flash_fire~,
    only_move~,
    def_reflect~,
    def_light~,
    def_aurora~,
    def_hp~,
    hp_live~,
    extra_live~,
  )
  if only_move >= 0 {
    return (dmg, only_move)
  }
  let idx = match
    pick_best_move(
      view,
      dfn,
      atk_ranks~,
      def_ranks~,
      weather~,
      field~,
      atk_protean_locked="",
      def_protean_locked=def_protean,
      def_disguise_intact=intact,
      atk_hp~,
      atk_max_hp~,
      atk_flash_fire~,
      def_reflect~,
      def_light~,
      def_aurora~,
      def_hp~,
      hp_live~,
      extra_live~,
    ) {
    Some(i) => i
    None => 0
  }
  (dmg, idx)
}

///|
/// Greedy mega choice. Returns `(stay_value, -1)` when mega is illegal or the
/// post-mega damage is not strictly greater, so the caller's stay-vs-switch
/// comparison is unchanged.
fn mc_prefer_mega(
  stay_value : Double,
  opp_hp_denom : Double,
  legal : Bool,
  atk : Combatant,
  dfn : Combatant,
  atk_ranks : Array[Int],
  def_ranks : Array[Int],
  weather : @model.Weather,
  field : @model.Field,
  def_protean : String,
  def_team : Array[Combatant],
  def_slot : Int,
  def_disguise_busted : Array[Bool],
  atk_hp : Int,
  atk_max_hp : Int,
  atk_flash_fire : Bool,
  only_move : Int,
  def_reflect : Int,
  def_light : Int,
  def_aurora : Int,
  def_hp? : Int = -1,
  hp_live? : Int = 0,
  extra_live? : Int = 0,
) -> (Double, Int) {
  if !legal {
    return (stay_value, -1)
  }
  let (raw, idx) = mc_mega_damage(
    atk,
    dfn,
    atk_ranks,
    def_ranks,
    weather,
    field,
    def_protean,
    def_team,
    def_slot,
    def_disguise_busted,
    atk_hp,
    atk_max_hp,
    atk_flash_fire,
    only_move,
    def_reflect,
    def_light,
    def_aurora,
    def_hp~,
    hp_live~,
    extra_live~,
  )
  let mega_value = raw / opp_hp_denom
  if mega_value > stay_value {
    (mega_value, idx)
  } else {
    (stay_value, -1)
  }
}

///|
/// Commit `TmMega` before accuracy, switches, and moves. The returned action
/// is `TmUseMove` of the same index. A side that cannot mega is unchanged,
/// including the array reference, so a rollout with no mega keeps the same
/// team objects.
fn mc_apply_mega_action(
  action : TeamAction,
  base : Array[Combatant],
  traced : Array[String],
  protean : Array[String],
  active : Int,
  hps : Array[Int],
  mega_used : Bool,
) -> (TeamAction, Array[Combatant], Bool, Bool) {
  match action {
    TmMega(i) => {
      if !mc_side_can_mega(active, hps, base, mega_used) {
        return (TmUseMove(i), base, mega_used, false)
      }
      let next = base.copy()
      next[active] = mc_flatten_mega(next[active])
      if active < protean.length() {
        protean[active] = ""
      }
      clear_traced_slot(traced, active)
      (TmUseMove(i), next, true, true)
    }
    TmMegaSelfSwitch(i, bench) => {
      if !mc_side_can_mega(active, hps, base, mega_used) {
        return (TmSelfSwitch(i, bench), base, mega_used, false)
      }
      let next = base.copy()
      next[active] = mc_flatten_mega(next[active])
      if active < protean.length() {
        protean[active] = ""
      }
      clear_traced_slot(traced, active)
      (TmSelfSwitch(i, bench), next, true, true)
    }
    other => (other, base, mega_used, false)
  }
}

///|
/// Pick a TeamAction for the given side under a stay-vs-best-switch greedy
/// policy with ε-greedy exploration. When `active` is KO-d, returns the
/// best forced switch (or `None` if the entire side has fainted).
///
/// When `must_recharge` is true the whole turn is forfeit (mainline Hyper
/// Beam / Giga Impact behaviour); we emit a `TmUseMove(0)` placeholder that
/// the caller will short-circuit to `acts=false`.
///
/// Stage H: `weather~ / field~` を受け取り、`best_expected_damage` /
/// `pick_best_move` の damage 評価に thread する。DP 側 `value` が state.weather
/// / state.field を渡しているのと対称な配線。これが無いと「Sun で でんき
/// vs ほのお のうち greedy が ほのお を選ぶ」「Electric Terrain で でんき
/// vs ほのお のうち greedy が でんき を選ぶ」といった field 依存の選択が
/// MC で起きず DP / MC parity が崩れる。
fn greedy_team_action(
  active : Int,
  my_team : Array[Combatant],
  my_hps : Array[Int],
  my_ranks : Array[Int],
  opp_active : Int,
  opp_team : Array[Combatant],
  opp_ranks : Array[Int],
  rng : @random.Rand,
  epsilon : Double,
  must_recharge? : Bool = false,
  weather? : @model.Weather = @model.Weather::None,
  field? : @model.Field = @model.Field::None,
  my_protean_locked? : Array[String] = [],
  opp_protean_locked? : Array[String] = [],
  opp_disguise_busted? : Array[Bool] = [],
  my_flash_fire? : Array[Bool] = [],
  can_switch? : Bool = true,
  choice_lock? : Int = -1,
  two_turn_lock? : Int = -1,
  def_reflect? : Int = 0,
  def_light? : Int = 0,
  def_aurora? : Int = 0,
  mega_used? : Bool = false,
  hp_live? : Int = 0,
  extra_live? : Int = 0,
  foe_hps? : Array[Int] = [],
) -> TeamAction? {
  let foe_cur = if opp_active >= 0 && opp_active < foe_hps.length() {
    foe_hps[opp_active]
  } else {
    -1
  }
  // Stage 7 (Protean / Libero MC parity): per-slot ロックを greedy 評価に
  // 渡すための helper。slot が範囲外 / 配列未指定 (テスト用 default [] ) のとき
  // "" を返す (= override 無し)。
  fn locked_of(arr : Array[String], slot : Int) -> String {
    if slot >= 0 && slot < arr.length() {
      arr[slot]
    } else {
      ""
    }
  }
  // ばけのかわ (Disguise) greedy コヒーレンス: 被弾側 (= opp active) が intact な
  // ばけのかわ 持ちのとき、期待与ダメを reduced 値で評価する。`opp_disguise_busted`
  // は opp 視点の busted 配列 (team_rollout が渡す)。default [] のときは常に intact
  // 扱いだが、ability != "ばけのかわ" なら disguise_intact_mc が false を返すため
  // 非 disguise チームでは no-op。
  let opp_def_intact = disguise_intact_mc(
    opp_team,
    opp_active,
    opp_disguise_busted,
    attacker_ability=my_team[active].ability,
  )
  if must_recharge && my_hps[active] > 0 {
    return Some(TmUseMove(0))
  }
  let alive_slots : Array[Int] = []
  for i in 0..<my_hps.length() {
    if my_hps[i] > 0 {
      alive_slots.push(i)
    }
  }
  if alive_slots.length() == 0 {
    return None
  }
  // active KO → forced switch (only switch actions are legal)
  if my_hps[active] <= 0 {
    let mut best = alive_slots[0]
    let mut best_score = -1.0
    let zero_ranks = zero_ranks7()
    let opp_locked = locked_of(opp_protean_locked, opp_active)
    for s in alive_slots {
      let score = best_expected_damage(
        my_team[s],
        opp_team[opp_active],
        zero_ranks,
        opp_ranks,
        weather~,
        field~,
        atk_protean_locked=locked_of(my_protean_locked, s),
        def_protean_locked=opp_locked,
        def_disguise_intact=opp_def_intact,
        atk_hp=my_hps[s],
        atk_max_hp=combatant_max_hp(my_team[s]),
        atk_flash_fire=flash_fire_lit(my_flash_fire, s),
        def_reflect~,
        def_light~,
        def_aurora~,
        def_hp=foe_cur,
        hp_live~,
        extra_live~,
      )
      if score > best_score {
        best_score = score
        best = s
      }
    }
    return Some(TmSwitch(best))
  }
  // 溜め中は同じ技だけ。ε で別の技に逃げない (DP の合法手が 1 つのときと同じ)。
  // -1 のときはこの枝に入らない。メガできるときは、その技のメガ後期待ダメージが
  // 厳密に大きいときだけ TmMega。乱数は消費しない。
  if two_turn_lock >= 0 && two_turn_lock < my_team[active].moves.length() {
    if mc_side_can_mega(active, my_hps, my_team, mega_used) {
      let (mega_raw, _) = mc_mega_damage(
        my_team[active],
        opp_team[opp_active],
        my_ranks,
        opp_ranks,
        weather,
        field,
        locked_of(opp_protean_locked, opp_active),
        opp_team,
        opp_active,
        opp_disguise_busted,
        my_hps[active],
        combatant_max_hp(my_team[active]),
        flash_fire_lit(my_flash_fire, active),
        two_turn_lock,
        def_reflect,
        def_light,
        def_aurora,
        def_hp=foe_cur,
        hp_live~,
        extra_live~,
      )
      let base_raw = best_expected_damage(
        my_team[active],
        opp_team[opp_active],
        my_ranks,
        opp_ranks,
        weather~,
        field~,
        atk_protean_locked=locked_of(my_protean_locked, active),
        def_protean_locked=locked_of(opp_protean_locked, opp_active),
        def_disguise_intact=opp_def_intact,
        atk_hp=my_hps[active],
        atk_max_hp=combatant_max_hp(my_team[active]),
        atk_flash_fire=flash_fire_lit(my_flash_fire, active),
        only_move=two_turn_lock,
        def_reflect~,
        def_light~,
        def_aurora~,
        def_hp=foe_cur,
        hp_live~,
        extra_live~,
      )
      if mega_raw > base_raw {
        return Some(TmMega(two_turn_lock))
      }
    }
    return Some(TmUseMove(two_turn_lock))
  }
  // こだわりスカーフで技固定中。-1 のときは下の既存 ε-greedy をそのまま走る。
  if choice_lock >= 0 {
    let moves = my_team[active].moves
    let move_ok = choice_lock < moves.length()
    let n_switch = if !can_switch {
      0
    } else {
      let mut c = 0
      for s in alive_slots {
        if s != active {
          c = c + 1
        }
      }
      c
    }
    let n_moves = if move_ok { 1 } else { 0 }
    // メガは固定中の技 1 本だけ。持てないときは 0 で、下の idx は従来と同じ。
    let n_mega = if move_ok &&
      mc_side_can_mega(active, my_hps, my_team, mega_used) {
      1
    } else {
      0
    }
    let total_actions = n_moves + n_mega + n_switch
    if total_actions == 0 {
      return None
    }
    let draw = rng.int(limit=1000000).to_double() / 1000000.0
    if draw < epsilon {
      let idx = rng.int(limit=total_actions)
      if move_ok && idx == 0 {
        return Some(TmUseMove(choice_lock))
      }
      if n_mega > 0 && idx == n_moves {
        return Some(TmMega(choice_lock))
      }
      let mut k = idx - n_moves - n_mega
      for s in alive_slots {
        if s == active {
          continue
        }
        if k == 0 {
          return Some(TmSwitch(s))
        }
        k = k - 1
      }
      if move_ok {
        return Some(TmUseMove(choice_lock))
      }
      return None
    }
    let opp_hp_denom = {
      let h = combatant_max_hp(opp_team[opp_active])
      if h > 0 {
        h.to_double()
      } else {
        1.0
      }
    }
    let opp_locked = locked_of(opp_protean_locked, opp_active)
    let active_locked = locked_of(my_protean_locked, active)
    let stay_raw = if move_ok {
      best_expected_damage(
        my_team[active],
        opp_team[opp_active],
        my_ranks,
        opp_ranks,
        weather~,
        field~,
        atk_protean_locked=active_locked,
        def_protean_locked=opp_locked,
        def_disguise_intact=opp_def_intact,
        atk_hp=my_hps[active],
        atk_max_hp=combatant_max_hp(my_team[active]),
        atk_flash_fire=flash_fire_lit(my_flash_fire, active),
        only_move=choice_lock,
        def_reflect~,
        def_light~,
        def_aurora~,
        def_hp=foe_cur,
        hp_live~,
        extra_live~,
      )
    } else {
      0.0
    }
    let stay_value = stay_raw / opp_hp_denom
    let mut best_switch = -1
    let mut best_switch_value = 0.0
    let zero_ranks = zero_ranks7()
    for s in alive_slots {
      if !can_switch || s == active {
        continue
      }
      let v = best_expected_damage(
          my_team[s],
          opp_team[opp_active],
          zero_ranks,
          opp_ranks,
          weather~,
          field~,
          atk_protean_locked=locked_of(my_protean_locked, s),
          def_protean_locked=opp_locked,
          def_disguise_intact=opp_def_intact,
          atk_hp=my_hps[s],
          atk_max_hp=combatant_max_hp(my_team[s]),
          atk_flash_fire=flash_fire_lit(my_flash_fire, s),
          def_reflect~,
          def_light~,
          def_aurora~,
          def_hp=foe_cur,
          hp_live~,
          extra_live~,
        ) /
        opp_hp_denom
      if v > best_switch_value {
        best_switch_value = v
        best_switch = s
      }
    }
    let (active_value, mega_idx) = mc_prefer_mega(
      stay_value,
      opp_hp_denom,
      move_ok && mc_side_can_mega(active, my_hps, my_team, mega_used),
      my_team[active],
      opp_team[opp_active],
      my_ranks,
      opp_ranks,
      weather,
      field,
      opp_locked,
      opp_team,
      opp_active,
      opp_disguise_busted,
      my_hps[active],
      combatant_max_hp(my_team[active]),
      flash_fire_lit(my_flash_fire, active),
      choice_lock,
      def_reflect,
      def_light,
      def_aurora,
      def_hp=foe_cur,
      hp_live~,
      extra_live~,
    )
    if best_switch >= 0 && best_switch_value > active_value + SWITCH_HYSTERESIS {
      return Some(TmSwitch(best_switch))
    }
    if mega_idx >= 0 {
      return Some(TmMega(mega_idx))
    }
    if move_ok {
      return Some(TmUseMove(choice_lock))
    }
    if best_switch >= 0 {
      return Some(TmSwitch(best_switch))
    }
    return None
  }
  // ε-greedy: uniform over all legal actions (UseMove for every move, Mega
  // for every move when `can_mega`, and Switch for every alive teammate
  // other than `active`). `n_mega = 0` keeps the old index layout.
  let n_moves = my_team[active].moves.length()
  // バインド中は交代を候補に入れない。既定 true のとき従来と同じ本数。
  let n_switch = if !can_switch {
    0
  } else {
    let mut c = 0
    for s in alive_slots {
      if s != active {
        c = c + 1
      }
    }
    c
  }
  let n_mega = if mc_side_can_mega(active, my_hps, my_team, mega_used) {
    n_moves
  } else {
    0
  }
  let total_actions = n_moves + n_mega + n_switch
  if total_actions == 0 {
    return None
  }
  let draw = rng.int(limit=1000000).to_double() / 1000000.0
  if draw < epsilon {
    let idx = rng.int(limit=total_actions)
    if idx < n_moves {
      return Some(TmUseMove(idx))
    }
    if idx < n_moves + n_mega {
      return Some(TmMega(idx - n_moves))
    }
    // find the (idx - moves - megas)-th switch slot in alive_slots order
    let mut k = idx - n_moves - n_mega
    for s in alive_slots {
      if s == active {
        continue
      }
      if k == 0 {
        return Some(TmSwitch(s))
      }
      k = k - 1
    }
    return Some(TmUseMove(0))
  }
  // Greedy: stay vs best-switch comparison, normalised by opp active max HP.
  let opp_hp_denom = {
    let h = combatant_max_hp(opp_team[opp_active])
    if h > 0 {
      h.to_double()
    } else {
      1.0
    }
  }
  let opp_locked = locked_of(opp_protean_locked, opp_active)
  let active_locked = locked_of(my_protean_locked, active)
  let stay_value = best_expected_damage(
      my_team[active],
      opp_team[opp_active],
      my_ranks,
      opp_ranks,
      weather~,
      field~,
      atk_protean_locked=active_locked,
      def_protean_locked=opp_locked,
      def_disguise_intact=opp_def_intact,
      atk_hp=my_hps[active],
      atk_max_hp=combatant_max_hp(my_team[active]),
      atk_flash_fire=flash_fire_lit(my_flash_fire, active),
      def_reflect~,
      def_light~,
      def_aurora~,
      def_hp=foe_cur,
      hp_live~,
      extra_live~,
    ) /
    opp_hp_denom
  let mut best_switch = -1
  let mut best_switch_value = 0.0
  let zero_ranks = zero_ranks7()
  for s in alive_slots {
    if !can_switch || s == active {
      continue
    }
    let v = best_expected_damage(
        my_team[s],
        opp_team[opp_active],
        zero_ranks,
        opp_ranks,
        weather~,
        field~,
        atk_protean_locked=locked_of(my_protean_locked, s),
        def_protean_locked=opp_locked,
        def_disguise_intact=opp_def_intact,
        atk_hp=my_hps[s],
        atk_max_hp=combatant_max_hp(my_team[s]),
        atk_flash_fire=flash_fire_lit(my_flash_fire, s),
        def_reflect~,
        def_light~,
        def_aurora~,
        def_hp=foe_cur,
        hp_live~,
        extra_live~,
      ) /
      opp_hp_denom
    if v > best_switch_value {
      best_switch_value = v
      best_switch = s
    }
  }
  let (active_value, mega_idx) = mc_prefer_mega(
    stay_value,
    opp_hp_denom,
    mc_side_can_mega(active, my_hps, my_team, mega_used),
    my_team[active],
    opp_team[opp_active],
    my_ranks,
    opp_ranks,
    weather,
    field,
    opp_locked,
    opp_team,
    opp_active,
    opp_disguise_busted,
    my_hps[active],
    combatant_max_hp(my_team[active]),
    flash_fire_lit(my_flash_fire, active),
    -1,
    def_reflect,
    def_light,
    def_aurora,
    def_hp=foe_cur,
    hp_live~,
    extra_live~,
  )
  if best_switch >= 0 && best_switch_value > active_value + SWITCH_HYSTERESIS {
    return Some(TmSwitch(best_switch))
  }
  // メガ後の期待ダメージがメガ前を厳密に上回るときだけメガする。
  // 同点は従来の UseMove（防御や素早さだけのメガは ε 側でサンプルする）。
  if mega_idx >= 0 {
    return Some(TmMega(mega_idx))
  }
  // UseMove: greedy max-damage move. Fall back to move 0 if no damaging move.
  // Stage 7: ロック中の Protean 個体は active_locked / opp_locked を渡して
  // 実ダメージ (`team_perform_attack`) と同じ override で move を選ぶ。
  match
    pick_best_move(
      my_team[active],
      opp_team[opp_active],
      atk_ranks=my_ranks,
      def_ranks=opp_ranks,
      weather~,
      field~,
      atk_protean_locked=active_locked,
      def_protean_locked=opp_locked,
      def_disguise_intact=opp_def_intact,
      atk_hp=my_hps[active],
      atk_max_hp=combatant_max_hp(my_team[active]),
      atk_flash_fire=flash_fire_lit(my_flash_fire, active),
      def_reflect~,
      def_light~,
      def_aurora~,
      def_hp=foe_cur,
      hp_live~,
      extra_live~,
    ) {
    Some(i) => Some(TmUseMove(i))
    None => Some(TmUseMove(0))
  }
}

///|
/// Apply team-level post-hit side effects after a `team_perform_attack`
/// call. Mirrors `resolve_post_hit_effects` + `with_post_hit_effects` in
/// the DP layer so the two resolvers agree on post-hit semantics.
///
/// Order matches the DP helper:
///   1. `stat_effects` (self + opp-target with opp_alive gating)
///   2. recoil (attacker HP loss)
///   3. apply_healing (HealingEffect: FixedFraction / WeatherDependent /
///      Drain / Rest / LeechSeed planting / PainSplit / Wish setting)
///   4. self_ko (attacker HP forced to 0, post-heal — self_ko wins ordering)
///   5. recharge (set only if attacker is still alive after 4)
///   6. weather_set (にほんばれ / あまごい / すなあらし / ゆきげしき)
///
/// Stage 13 (healing parity): Stage 12 まで MC 側は recoil / self_ko / recharge
/// しか resolve していなかったため、回復技 (じこさいせい等) や 天候設定技を
/// MC で打っても完全に無視され、ScreenedSwitchingGame の MC phase と DP phase
/// が割れていた。本関数は DP 側 `with_post_hit_effects` の意味論を移植し、
/// `apply_healing` / LeechSeed planting / PainSplit / Wish set / 天候設定の
/// 経路を MC でも有効化する。
///
/// `weather_state` / `weather_turns_state` は 1-element 配列 (out-param) で
/// 渡し、天候設定技ヒット時に書き換える。`attacker_team` / `defender_team` は
/// `apply_healing` の defender_ability 解決と LeechSeed のくさタイプ判定に必要。
/// `defender_leech_seeded` は LeechSeed 植え付け先 (defender 側) を書き換える。
/// attacker 側の leech_seeded は post-hit では触らない (剥がしは Switch arm
/// 側で行う)。`attacker_wish_turns` は per-side scalar の Wish counter
/// (1-element 配列で mutable に渡す)。Wish 使用で `[0]` に 2 を書き、EOT で
/// `tick_and_fire_wish_inplace` が active slot へ向けて発動する。DP 側
/// (`SwitchingGameState.my_wish_turns : Int`) と同じ slot-bound 仕様。
/// `attacker_status` は Rest が `RestSleep(2)` を上書きするために必要。
/// `defender_megaed` は LeechSeed くさ判定の mega 後 type 解決に渡す。
/// メガした slot は種族へ書き戻して `mega_form` を外してあるので、
/// megaed が真でも偽でも `effective_combatant` は同じ種族を返す。
/// attacker の回復特性も、書き戻した combatant の raw ability を読む。
///
/// `applied for both damaging and status moves` — `team_perform_attack` は
/// status moves で damage を返さないが、本関数の全 phase (stat_effects 〜
/// weather_set) は damage の有無に依存せず適用される。
///
/// `immune=true` (タイプ / 特性で無効な leg) は吸収と同じく早期 return し、自爆
/// (`self_ko`) だけを適用する。DP `with_immune_effects` と同じ判定 (Protean の記録と
/// しろいハーブ判定は call site が行う)。
fn team_apply_post_hit(
  attacker_hps : Array[Int],
  attacker_active : Int,
  attacker_ranks : Array[Int],
  attacker_must_recharge : Array[Bool],
  attacker_status : Array[@model.StatusCondition],
  attacker_wish_turns : Array[Int],
  attacker_team : Array[Combatant],
  defender_hps : Array[Int],
  defender_active : Int,
  defender_ranks : Array[Int],
  defender_leech_seeded : Array[Bool],
  defender_team : Array[Combatant],
  defender_megaed : Array[Bool],
  weather_state : Array[@model.Weather],
  weather_turns_state : Array[Int],
  field_state : Array[@model.Field],
  field_turns_state : Array[Int],
  mv : @model.Move,
  dmg : Int,
  immune? : Bool = false,
  defender_flash_fire? : Array[Bool] = [],
  defender_status? : Array[@model.StatusCondition] = [],
  herb_live? : Int = 0,
  attacker_consumed? : Array[Bool] = [],
  defender_consumed? : Array[Bool] = [],
  extra_live? : Int = 0,
  rng? : @random.Rand? = None,
  attacker_locked? : Array[String] = [],
  // この命中で相手の HP が減った量 (`before - res_hp`)。0 なら相手への確定能力低下 (追加効果) は付かない。
  hp_lost? : Int = 1,
) -> Unit {
  let before_atk = stage_snapshot(herb_live, attacker_ranks)
  let before_def = stage_snapshot(herb_live, defender_ranks)
  // 吸収 (そうしょく / ちくでん / ちょすい / かんそうはだ / でんきエンジン /
  // ひらいしん / よびみず / もらいび): 技は当たらない。防御側のランク上昇と 1/4 回復だけ行い、
  // 以降の効果 (stat_effects / recoil / 回復 / 寄生 / ねがいごと / self_ko / recharge)
  // は起きない。崩れは呼び出し側が `res_immune` で先に適用する (ダメージ技は
  // `check_def_immunity` で immune)。Protean の記録は呼び出し側 (DP と同じ)。
  let absorb_type = @damage.resolve_effective_move_type(
    mv,
    weather_state[0],
    attacker_team[attacker_active].ability,
  )
  let absorb_ability = defender_ability_for_move(
    attacker_team[attacker_active].ability,
    defender_team[defender_active].ability,
  )
  if ability_absorbs_move(absorb_ability, mv.name, absorb_type) {
    // A fainted holder gains no boost (see `with_absorb_effects` on the DP side).
    if defender_hps[defender_active] > 0 {
      match ability_absorb_boost(absorb_ability) {
        Some((stat, delta)) =>
          apply_self_stage_delta(defender_ranks, absorb_ability, stat, delta)
        None => ()
      }
      if absorb_ability == "もらいび" &&
        defender_active >= 0 &&
        defender_active < defender_flash_fire.length() {
        defender_flash_fire[defender_active] = true
      }
      let max_hp = combatant_max_hp(defender_team[defender_active])
      defender_hps[defender_active] = absorb_healed_hp(
        absorb_ability,
        defender_hps[defender_active],
        max_hp,
      )
    }
    if herb_live != 0 {
      copy_rises_both(
        before_atk, attacker_ranks, attacker_team, attacker_active, attacker_hps, attacker_consumed,
        before_def, defender_ranks, defender_team, defender_active, defender_hps, defender_consumed,
      )
    }
    return
  }
  // タイプ / 特性で無効 (`team_perform_attack` の immune): 技は当たらず
  // spreadMoveHit に届かない。自己ダウン / 反動 / 回復 / 自己 recharge / 天候・フィールド
  // 設定は起きない。例外は selfdestruct: 'always' (じばく系 = self_ko) で、対象判定より前に
  // 使用者が ひんし になる (Showdown battle-actions.ts:564-566)。DP `with_immune_effects` と同じ。
  if immune {
    if mv.self_ko {
      attacker_hps[attacker_active] = 0
    }
    // 免疫 (MoveFail) でも てっていこうせん は最大 HP の 1/2 を失う (対象生存時のみ)。
    team_apply_max_hp_recoil(
      attacker_hps,
      attacker_active,
      attacker_team,
      mv,
      defender_hps[defender_active] > 0,
    )
    return
  }
  let opp_alive = defender_hps[defender_active] > 0
  // raw ability で足りる: あまのじゃく を持つ mega form は存在しないため raw =
  // mega 後実効と常に一致し、drain 経路の defender_ability raw 慣例とも整合する。
  let attacker_ability = attacker_team[attacker_active].ability
  let defender_ability = defender_ability_for_move(
    attacker_ability,
    defender_team[defender_active].ability,
  )
  // メガ後は書き戻した種族のタイプ。フラワーベール以外は
  // ability_blocks_opp_stat_drop が type を読まない。
  let defender_mon = defender_team[defender_active].pokemon
  // 相手への確定能力低下は追加効果: ちからずく / りんぷん / HP 減少なしで落とす (DP と同じ SSoT)。
  let opp_drop_mv = opp_drop_secondary_gated(
    mv,
    hp_lost,
    attacker_ability,
    defender_ability,
  )
  apply_stat_effects(
    attacker_ranks,
    defender_ranks,
    opp_alive,
    opp_drop_mv,
    attacker_ability~,
    defender_ability~,
    defender_type1=defender_mon.type1,
    defender_type2=defender_mon.type2,
  )
  apply_acc_eva_effects(
    attacker_ranks,
    defender_ranks,
    opp_alive,
    mv,
    attacker_ability,
    defender_ability,
    hp_lost,
    defender_type1=defender_mon.type1,
    defender_type2=defender_mon.type2,
  )
  apply_parting_shot_drops(
    defender_ranks, opp_alive, mv, defender_ability, defender_mon.type1, defender_mon.type2,
  )
  if extra_live != 0 {
    apply_mc_v130(
      attacker_team,
      attacker_active,
      attacker_ranks,
      attacker_hps,
      attacker_locked,
      defender_team,
      defender_active,
      defender_ranks,
      defender_hps,
      defender_consumed,
      mv,
      attacker_ability,
      defender_ability,
      opp_alive,
      herb_live,
      hp_lost,
      rng,
    )
  }
  if mv.recoil_num > 0 && dmg > 0 {
    let raw = dmg * mv.recoil_num / mv.recoil_den
    let recoil = if raw < 1 { 1 } else { raw }
    let new_hp = attacker_hps[attacker_active] - recoil
    attacker_hps[attacker_active] = if new_hp < 0 { 0 } else { new_hp }
  }
  // てっていこうせん の最大 HP 反動 (命中は実ダメージ > 0 のときだけ発動)。
  team_apply_max_hp_recoil(attacker_hps, attacker_active, attacker_team, mv, dmg > 0)
  // Stage 13: 回復技 (HealingEffect) を self_ko の **手前** で適用。じばく系 +
  // healing の組合せは現状ゲーム内には無いが、ある場合は self_ko 側 (HP=0 強制
  // 上書き) が後勝ち、という DP 側の順序契約を MC でも維持する。
  let attacker_max = combatant_max_hp(attacker_team[attacker_active])
  let weather = weather_state[0]
  // Stage H (terrain × sleep): Rest がエレキ / ミストフィールド下で grounded
  // 使用者に失敗する DP 挙動を MC でも再現する。grounded は書き戻し後の
  // raw combatant で解く (メガ前は素の種族。`effective_combatant(_, false)`
  // と同値)。field は現在の field_state[0]。
  let attacker_c = consumed_item_view(attacker_team, attacker_active, attacker_consumed)
  let attacker_grounded = @damage.is_grounded(
    type1=attacker_c.pokemon.type1,
    type2=attacker_c.pokemon.type2,
    ability=attacker_c.ability,
    item=attacker_c.item,
  )
  apply_healing(
    mv,
    attacker_active,
    attacker_hps,
    attacker_max,
    weather,
    attacker_status,
    attacker_ability,
    dmg,
    defender_ability,
    field=field_state[0],
    attacker_grounded~,
    attacker_type1=attacker_c.pokemon.type1,
    attacker_type2=attacker_c.pokemon.type2,
  )
  // Stage 13: LeechSeed 植え付け (apply_healing は attacker 側バッファしか
  // 触れない設計なので、defender_leech_seeded への書き込みは専用パス)。
  //   - defender が くさタイプ (mega 後 effective type) なら失敗
  //   - すでに seeded な相手にもう一度撃っても観測上 no-op (true 上書きは無害)
  //   - Magic Guard は植え付け自体は許容する (EOT tick 側で 0 化される)
  match mv.healing {
    Some(@model.LeechSeed) => {
      let def_megaed = if defender_active < defender_megaed.length() {
        defender_megaed[defender_active]
      } else {
        false
      }
      let defender_eff = effective_combatant(
        defender_team[defender_active],
        def_megaed,
      )
      let is_grass = defender_eff.pokemon.type1 == "くさ" ||
        defender_eff.pokemon.type2 == "くさ"
      if !is_grass && defender_active < defender_leech_seeded.length() {
        defender_leech_seeded[defender_active] = true
      }
    }
    // PainSplit: 双方の HP を平均化し、各 max でクランプ。`apply_healing` は
    // attacker バッファしか書けないため LeechSeed と同様に専用パス。
    Some(@model.PainSplit) => {
      let defender_max = combatant_max_hp(defender_team[defender_active])
      let attacker_cur = attacker_hps[attacker_active]
      let defender_cur = defender_hps[defender_active]
      let avg = (attacker_cur + defender_cur) / 2
      let new_attacker = if avg > attacker_max { attacker_max } else { avg }
      let new_defender = if avg > defender_max { defender_max } else { avg }
      attacker_hps[attacker_active] = new_attacker
      defender_hps[defender_active] = new_defender
    }
    // Wish: per-side scalar (1-element 配列) `[0]` を 2 にセット (DP 側と
    // 同じ後着優先の上書き semantics)。`attacker_active` は不要 — per-side
    // 1 wish counter のため。発動は EOT 側 (`tick_and_fire_wish_inplace`)。
    Some(@model.Wish) =>
      if attacker_wish_turns.length() > 0 {
        attacker_wish_turns[0] = 2
      }
    _ => ()
  }
  if mv.self_ko {
    attacker_hps[attacker_active] = 0
  }
  if mv.recharge && attacker_hps[attacker_active] > 0 {
    attacker_must_recharge[attacker_active] = true
  }
  // Stage 13: 天候設定技 (Move.weather_set) の効果を out-param に反映する。
  // Gen9 base の 5 ターン (天候石なし) を固定値とする。DP 側 `with_post_hit_effects`
  // 末尾の処理と整合。
  match mv.weather_set {
    Some(w) => {
      weather_state[0] = w
      weather_turns_state[0] = 5
    }
    None => ()
  }
  // Stage H: フィールド設定技 (Move.field_set) の効果を out-param に反映する。
  // Gen9 base の 5 ターン (Terrain Extender なし) を固定値とする。DP 側
  // `with_post_hit_effects` の `mv.field_set` 処理と semantics 一致 (later-wins
  // 上書き、turns=5 リセット)。weather_set と完全対称な処理パス。
  match mv.field_set {
    Some(f) => {
      field_state[0] = f
      field_turns_state[0] = 5
    }
    None => ()
  }
  // こうそくスピンの素早さ、おかたづけの攻撃・素早さ、キラースピンのどく。
  // Move 側に同じ効果があるときは足さない。設置が無くても除去技なので適用する。
  if !immune {
    let ab = attacker_team[attacker_active].ability
    if mv.name == "こうそくスピン" && !move_has_self_stat(mv, 4) {
      attacker_ranks[4] = clamp_rank_for(
        ab, attacker_ranks[4] + self_stage_delta(ab, 1),
      )
    }
    if mv.name == "おかたづけ" {
      if !move_has_self_stat(mv, 0) {
        attacker_ranks[0] = clamp_rank_for(
          ab, attacker_ranks[0] + self_stage_delta(ab, 1),
        )
      }
      if !move_has_self_stat(mv, 4) {
        attacker_ranks[4] = clamp_rank_for(
          ab, attacker_ranks[4] + self_stage_delta(ab, 1),
        )
      }
    }
    if mv.name == "キラースピン" &&
      mv.status_effect is None &&
      defender_active < defender_status.length() &&
      defender_hps[defender_active] > 0 &&
      defender_status[defender_active] == @model.None {
      let def = defender_team[defender_active]
      let kind = @model.PoisonKind
      if !@model.immune_to_status(kind, def.pokemon.type1, def.pokemon.type2) &&
        !ability_blocks_status(
          def.ability,
          kind,
          weather=weather_state[0],
          type1=def.pokemon.type1,
          type2=def.pokemon.type2,
        ) {
        defender_status[defender_active] = @model.inflict_status(kind)
      }
    }
  }
  if herb_live != 0 {
    copy_rises_both(
      before_atk, attacker_ranks, attacker_team, attacker_active, attacker_hps, attacker_consumed,
      before_def, defender_ranks, defender_team, defender_active, defender_hps, defender_consumed,
    )
  }
}

///|
/// In-place Wish tick + activate (per-side scalar、1-element 配列で mutable
/// に渡す)。
///   - `wish_turns[0] > 0`: -= 1 (tick).
///   - tick 後 `wish_turns[0] == 0`: fire — `hps[active] > 0` なら
///     `combatant_max_hp(team[active]) / 2` ぶん回復 (max クランプ)。HP=0 受け手
///     には発動扱いだが HP は不変 (蘇生しない、本家挙動)。発動の有無に関わらず
///     `wish_turns[0] = -1` で idle 化、Wish 自体は消費される。
///   - `wish_turns[0] < 0` (idle, sentinel `-1`): no-op (fixpoint).
///
/// per-side scalar 設計のため、Wisher が Switch で控えに退いた後でも、Wish
/// は active slot に残り、交代先で受け取る (mainline と一致)。MC 側の EOT
/// block (`team_rollout` の Step 4.5) と wbtest 双方から同じ実装を呼ぶことで
/// helper 二重化を防ぐ — DP 側 `apply_eot` Step 5 と semantics 一致。
pub fn tick_and_fire_wish_inplace(
  wish_turns : Array[Int],
  hps : Array[Int],
  active : Int,
  team : Array[Combatant],
) -> Unit {
  if wish_turns.length() == 0 {
    return
  }
  if wish_turns[0] > 0 {
    wish_turns[0] = wish_turns[0] - 1
  }
  if wish_turns[0] == 0 {
    if active >= 0 && active < hps.length() && hps[active] > 0 {
      let slot_max = combatant_max_hp(team[active])
      add_hp_capped(hps, active, slot_max / 2, slot_max)
    }
    wish_turns[0] = -1
  }
}

///|
/// MC 版 ばけのかわ (Disguise) intact 判定。`defender_slot` の被弾側が ばけのかわ を
/// 持ち、かつ `busted[defender_slot]` が false (まだ剥がれていない) なら true。DP 側
/// `disguise_intact_of` (switching_game_turn.mbt) と semantics 一致 — raw ability
/// を読む。メガ後は書き戻した種族なので、ばけのかわ を持つ mega form が無い限り
/// raw = mega 後実効。bounds check は他の per-slot ヘルパーと同じ防御スタ
/// イル。`busted` が空配列 (greedy の default) のときは busted 未設定 = intact 扱い。
fn disguise_intact_mc(
  defender_team : Array[Combatant],
  defender_slot : Int,
  busted : Array[Bool],
  attacker_ability? : String = "",
) -> Bool {
  if defender_slot < 0 || defender_slot >= defender_team.length() {
    return false
  }
  let ability = defender_ability_for_move(
    attacker_ability,
    defender_team[defender_slot].ability,
  )
  if ability != "ばけのかわ" {
    return false
  }
  if defender_slot < busted.length() && busted[defender_slot] {
    return false
  }
  true
}

///|
/// engine が legacy field (`r.damages`) を導出するのと同じ「最も確からしい variant」
/// を返す。確率最大、同点は hits_count が大きい方 (engine.mbt の argmax と bit 一致)。
/// これにより `most_likely_variant(r).total_damages == r.damages` が成り立ち、
/// ばけのかわ 初段ブロックを単一ロールで解決するとき `r.damages[idx]` (= total) と
/// `variant.hits[0].damage_per_roll[idx]` (= 初段) を同じ variant・同じ index から
/// 引けて整合する。variants が空なら None (実際には engine は必ず 1 要素以上返す)。
fn most_likely_variant(r : @model.DamageCalcResult) -> @model.DamageVariant? {
  if r.variants.is_empty() {
    return None
  }
  let mut best_idx = 0
  for i = 1; i < r.variants.length(); i = i + 1 {
    let cur = r.variants[i]
    let best = r.variants[best_idx]
    let strictly_better = cur.probability > best.probability
    let tie_higher_hits = cur.probability == best.probability &&
      cur.hits_count > best.hits_count
    if strictly_better || tie_higher_hits {
      best_idx = i
    }
  }
  Some(r.variants[best_idx])
}

///|
/// Apply one pre-selected attack in the team rollout. Mirrors
/// `perform_attack_with` in `monte_carlo.mbt` but free-standing so the team
/// rollout stays self-contained.
///
/// 戻り値 `(new_hp, dmg_for_effects, disguise_busted, immune)`:
///   - `immune`: 技がタイプ / 特性で無効 (`calc_damage` の `is_immune`)。caller は
///     `team_apply_post_hit` に渡し、自己効果を止める (DP の hits_count=0 leg と同じ)。
///     崩れ技の使用者はこの leg で崩れ HP を失う (`mc_apply_crash`)。status (power<=0) は false。
///   - `new_hp`: 解決後の防御側 HP (0 床クランプ)。
///   - `dmg_for_effects`: recoil / drain 計算に使う「技が実際に HP へ与えたダメージ」。
///     非 ばけのかわ 時は実 dealt (= defender_hp - new_hp) で従来の
///     `before - new_hp` と bit 一致。ばけのかわ intact ブロック時は chip を除いた
///     later-hits 分 (単発ブロックなら 0) — DP 側 `dmg_for_effects = actual_dmg -
///     chip` と semantics 一致。
///   - `disguise_busted`: この攻撃で ばけのかわ が剥がれたか (intact かつ power>0
///     かつ非 immune のダメージ技ヒット時 true)。caller が被弾側 slot の busted 配列
///     を立てる。status / immune では false。
///
/// `def_disguise_intact` が true のとき初段被弾をブロックする。MC は screening 用の
/// 単一ロール解決なので、most-likely variant の初段を同一 rng index で引いて近似する
/// (連続技では DP の variant 加重ブロックと厳密一致しないが tol 内、単発技では厳密一致)。
fn team_perform_attack(
  attacker : Combatant,
  defender : Combatant,
  defender_hp : Int,
  mv : @model.Move,
  rng : @random.Rand,
  atk_ranks : Array[Int],
  def_ranks : Array[Int],
  atk_burn? : Bool = false,
  weather? : @model.Weather = @model.Weather::None,
  field? : @model.Field = @model.Field::None,
  atk_protean_locked? : String = "",
  def_protean_locked? : String = "",
  def_disguise_intact? : Bool = false,
  atk_flash_fire? : Bool = false,
  track_two_turn? : Bool = false,
  two_turn_lock? : Int = -1,
  move_index? : Int = -1,
  defender_charged? : String = "",
  lock_out? : Array[Int] = [],
  defender_guard? : Int = 0,
  protect_io? : Array[Int] = [],
  contact_hps? : Array[Int] = [],
  contact_status? : Array[@model.StatusCondition] = [],
  contact_slot? : Int = 0,
  attacker_is_own? : Bool = true,
  screen_io? : Array[Int] = [],
  hazard_io? : Array[Int] = [],
  attacker_hp? : Int = -1,
  hp_live? : Int = 0,
  extra_live? : Int = 0,
  atk_crit_boost? : Int = 0,
  def_poisoned? : Bool = false,
  atk_hp_io? : Array[Int] = [],
  atk_slot? : Int = 0,
  atk_sub_io? : Array[Int] = [],
  def_sub_io? : Array[Int] = [],
) -> (Int, Int, Bool, Bool) {
  // まもる自体。バッファを渡したときだけ stall を進める。渡さない既存呼び出しは従来の return。
  if protect_io.length() >= 2 && is_protect_move(mv.name) {
    mc_commit_protect(mv.name, protect_io, rng)
    return (defender_hp, 0, false, false)
  }
  if atk_sub_io.length() == 1 && is_substitute_move(mv.name) {
    mc_substitute_use(atk_hp_io, atk_slot, combatant_max_hp(attacker), atk_sub_io)
    return (defender_hp, 0, false, false)
  }
  if def_sub_io.length() == 1 &&
    (
      substitute_blocks_status_hit(def_sub_io[0], attacker.ability, mv) ||
      (
        is_item_swap_move(mv.name) &&
        substitute_blocks_hit(def_sub_io[0], attacker.ability, mv)
      )
    ) {
    return (defender_hp, 0, false, true)
  }
  // 壁を張る技。長さ 6 のバッファを渡したときだけ。まもるで防がれたときは張らない。
  // オーロラベールはゆき以外では張らない。
  if mc_screen_ok(screen_io) && is_screen_move(mv.name) {
    if defender_guard != 0 {
      match protect_interaction(defender_guard, mv, attacker.ability) {
        PvBlock => return (defender_hp, 0, false, true)
        _ => ()
      }
    }
    if !(mv.name == "オーロラベール" && weather != @model.Weather::Snow) {
      mc_set_screen(
        screen_io,
        attacker_is_own,
        screen_kind(mv.name),
        screen_duration(attacker.item),
      )
    }
    return (defender_hp, 0, false, false)
  }
  // 設置を張る技。長さ 8 のバッファを渡したときだけ。無いときは下の威力 0 経路。
  if mc_hazard_ok(hazard_io) && is_hazard_setter(mv.name) {
    if defender_guard != 0 {
      match protect_interaction(defender_guard, mv, attacker.ability) {
        PvBlock => return (defender_hp, 0, false, true)
        _ => ()
      }
    }
    mc_commit_setter(hazard_io, attacker_is_own, attacker, defender, mv)
    return (defender_hp, 0, false, false)
  }
  if mv.power <= 0 {
    // すてゼリフは変化技なので下の威力 0 経路に入る。まもるは DP と同じく防ぐ。
    // ほかの変化技のまもる判定はここでは変えない。
    if is_parting_shot(mv.name) && defender_guard != 0 {
      match protect_interaction(defender_guard, mv, attacker.ability) {
        PvBlock => return (defender_hp, 0, false, true)
        _ => ()
      }
    }
    // Status moves: no damage and no in-place stat mutation. The caller
    // applies `stat_effects` (with opp_alive gating) via
    // `team_apply_post_hit` so both branches share one resolver. ばけのかわ は
    // 変化技では剥がれず chip も無い (dmg_for_effects=0, busted=false)。
    // きりばらいなど威力 0 の壁破壊。バッファが無いときは no-op。
    if breaks_screens(mv.name) {
      mc_clear_defender(screen_io, attacker_is_own)
    }
    // 設置が 0 のときは clear / swap が no-op。きりばらいの外れはこの関数に来ない。
    if mc_hazard_ok(hazard_io) {
      if mv.name == "きりばらい" {
        mc_clear_side(hazard_io, !attacker_is_own)
      } else if mv.name == "コートチェンジ" {
        mc_swap_hazards(hazard_io)
      } else if mv.name == "おかたづけ" {
        mc_clear_side(hazard_io, true)
        mc_clear_side(hazard_io, false)
      }
    }
    if mv.name == "おかたづけ" {
      if def_sub_io.length() == 1 {
        def_sub_io[0] = 0
      }
      if atk_sub_io.length() == 1 {
        atk_sub_io[0] = 0
      }
    }
    return (defender_hp, 0, false, false)
  }
  // track_two_turn が false のときはここを通らない。溜めと姿隠しの外れは rng を消費しない。
  if track_two_turn {
    let stop = mc_note_two_turn(
      lock_out,
      mv.name,
      weather,
      two_turn_lock,
      move_index,
      atk_ranks,
      effective_combatant(attacker, false).ability,
    )
    if stop ||
      (defender_charged != "" && !two_turn_hits(mv.name, defender_charged)) {
      return (defender_hp, 0, false, false)
    }
  }
  // 相手の守りが 0 のときはこの先のダメージロールも従来どおり。
  let mut protect_quarter = false
  if defender_guard != 0 {
    match protect_interaction(defender_guard, mv, attacker.ability) {
      PvBlock => {
        mc_apply_protect_contact(
          defender_guard,
          mv,
          attacker,
          contact_hps,
          contact_status,
          atk_ranks,
          contact_slot,
          weather,
          field,
        )
        return (defender_hp, 0, false, true)
      }
      PvQuarter => protect_quarter = true
      PvBreak | PvThrough => ()
    }
  }
  // 命中前に割る。まもるで防がれたときは上で return している。
  if breaks_screens(mv.name) {
    mc_clear_defender(screen_io, attacker_is_own)
  }
  let (def_reflect, def_light, def_aurora) = mc_defender_turns(
    screen_io, attacker_is_own,
  )
  let hit_wall = screen_wall(
    def_reflect,
    def_light,
    def_aurora,
    mv.category,
    attacker.ability,
    mv.name,
  )
  let atk_rank = match mv.category {
    @model.Physical => atk_ranks[0]
    @model.Special => atk_ranks[2]
    @model.Status => 0
  }
  let def_rank = match mv.category {
    @model.Physical => def_ranks[1]
    @model.Special => def_ranks[3]
    @model.Status => 0
  }
  // Stage 7 (Protean / Libero MC parity): 実ダメージ解決も greedy 選択
  // (`best_expected_damage` / `pick_best_move`) と **同一の** Protean override を
  // 適用する。片側だけ override すると greedy と実ダメージが乖離して DP / MC
  // parity が崩れる (過去類似バグ)。メガ済みの combatant は flatten 済みなので
  // is_mega=false の `effective_combatant` がその種族を返す (SSoT)。
  // "" のときは override 無しで bit-exact。
  let attacker_eff = effective_combatant(
    attacker,
    false,
    protean_locked=atk_protean_locked,
  )
  let defender_eff = effective_combatant(
    defender,
    false,
    protean_locked=def_protean_locked,
  )
  let atk_consumed = atk_protean_locked != ""
  let atk_for_calc = attacker_for_flash_fire(
    attacker_eff, mv, weather, atk_flash_fire,
  )
  let mv_calc = if hp_live == 0 && extra_live == 0 {
    mv
  } else {
    payoff_scaled_move(
      mv, atk_for_calc, defender_eff, attacker_hp, defender_hp, hp_live, extra_live,
      acc_chance=true,
    )
  }
  let r_plain = @damage.calc_damage(
    build_input_with_ranks(
      atk_for_calc,
      defender_eff,
      mv_calc,
      atk_rank,
      def_rank,
      weather~,
      field~,
      protean_consumed=atk_consumed,
      wall=hit_wall,
    ),
  )
  if r_plain.is_immune {
    // タイプ / 特性で無効: ばけのかわ は剥がれず chip も無い (DP `compute_damage_variants`
    // の immune 早期 return と一致)。自己効果は caller の `team_apply_post_hit`
    // (immune=true) が止める。
    return (defender_hp, 0, false, true)
  }
  // 急所: 攻撃ごとに 1 回引く (連続技も 1 回)。期待値は DP のヒット別混合と一致する
  // (線形性)。急所キーが NONE (急所なし / `PKDX_NO_CRIT=1`) のときは乱数を引かず、
  // 旧経路と同じ rng 消費になる。急所時は急所表から 1 ロール引く。
  let crit_key = attack_crit_key(
    attacker_eff,
    defender_eff,
    false,
    false,
    mv_calc,
    atk_crit_boost,
    def_poisoned,
  )
  let crit_hit = rand_bool(rng, crit_probability(crit_key))
  let r = if crit_hit {
    @damage.calc_damage(
      build_input_with_ranks(
        atk_for_calc,
        defender_eff,
        mv_calc,
        atk_rank,
        def_rank,
        weather~,
        field~,
        protean_consumed=atk_consumed,
        wall=hit_wall,
        critical=true,
      ),
    )
  } else {
    r_plain
  }
  // burn 半減: 従来の単一ロール挙動 (物理 → raw/2) を helper 化。ばけのかわ の
  // chip は特性由来の固定ダメージなので burn 半減しない (later-hits 分にのみ掛ける)。
  fn burn_halve(x : Int) -> Int {
    if atk_burn {
      match mv.category {
        @model.Physical => x / 2
        _ => x
      }
    } else {
      x
    }
  }

  let idx = rng.int(limit=16)
  let rolled = r.damages[idx]
  let raw = if !track_two_turn {
    rolled
  } else {
    let m = two_turn_power_mod(mv.name, weather, defender_charged)
    if m == 4096 { rolled } else { @damage.round5(rolled, m) }
  }
  if def_disguise_intact {
    // ばけのかわ intact: 初段被弾を無効化し、代わりに chip (= 最大HP/8 床) で剥がす。
    // 連続技は初段のみブロック → chip + (このロールの total − 初段) を通す。most-likely
    // variant を r.damages 由来と一致させて同一 rng index で初段を引く (単一ロール近似)。
    // hits が空 (per-hit 情報なし) なら全額ブロック扱い = 初段 = total → later 0。
    let chip = combatant_max_hp(defender) / 8
    let first_hit = match most_likely_variant(r) {
      Some(v) =>
        if v.hits.is_empty() {
          raw
        } else {
          v.hits[0].damage_per_roll[idx]
        }
      None => raw
    }
    let later = if raw - first_hit > 0 { raw - first_hit } else { 0 }
    let dealt0 = chip + burn_halve(later)
    let dealt = if protect_quarter {
      @damage.round5(dealt0, 1024)
    } else {
      dealt0
    }
    let new_hp = if defender_hp - dealt < 0 { 0 } else { defender_hp - dealt }
    // dmg_for_effects = actual_dealt - chip (DP と同 semantics)。単発ブロック時は
    // actual_dealt = chip なので 0 → recoil / drain 0。0 床でクランプ。
    let actual_dealt = defender_hp - new_hp
    let dmg_for_effects = if actual_dealt - chip > 0 {
      actual_dealt - chip
    } else {
      0
    }
    if protect_quarter {
      mc_apply_protect_contact(
        defender_guard, mv, attacker, contact_hps, contact_status, atk_ranks,
        contact_slot, weather, field,
      )
    }
    mc_on_damaging_hazard(hazard_io, attacker_is_own, attacker, mv)
    return (new_hp, dmg_for_effects, true, false)
  }
  // 非 ばけのかわ: 従来どおり (単一ロール、burn 半減、0 床クランプ)。rng 消費は
  // intact 分岐と同じ 1 回 (`idx`) なので、非 disguise チームの決定性は bit-exact。
  // overkill 分が dmg_for_effects で過大計上されないよう、HP を 0 床にした差分
  // (= actual dealt = min(dmg, defender_hp)) を dmg_for_effects として返す。
  if def_sub_io.length() == 1 &&
    substitute_blocks_hit(def_sub_io[0], attacker.ability, mv) {
    let hits = match most_likely_variant(r) {
      Some(v) => if v.hits.is_empty() { 1 } else { v.hits.length() }
      None => 1
    }
    let (sub_after, absorbed, leftover, _) = substitute_absorb(
      def_sub_io[0],
      burn_halve(raw),
      hits,
    )
    def_sub_io[0] = sub_after
    let new_hp = if defender_hp - leftover < 0 { 0 } else { defender_hp - leftover }
    return (new_hp, absorbed, false, false)
  }
  let dmg0 = burn_halve(raw)
  let dmg = if protect_quarter {
    @damage.round5(dmg0, 1024)
  } else {
    dmg0
  }
  let new_hp = if defender_hp - dmg < 0 { 0 } else { defender_hp - dmg }
  if protect_quarter {
    mc_apply_protect_contact(
      defender_guard, mv, attacker, contact_hps, contact_status, atk_ranks,
      contact_slot, weather, field,
    )
  }
  mc_on_damaging_hazard(hazard_io, attacker_is_own, attacker, mv)
  (new_hp, defender_hp - new_hp, false, false)
}

///|
/// Sample a Bernoulli outcome with success probability `p` in [0, 1] using
/// `rng.int(limit=N)` quantised at 1/1_000_000 granularity.
fn rand_bool(rng : @random.Rand, p : Double) -> Bool {
  if p <= 0.0 {
    return false
  }
  if p >= 1.0 {
    return true
  }
  rng.int(limit=1000000).to_double() / 1000000.0 < p
}

///|
/// Accuracy fed to the MC attempt roll. A move the defender absorbs, a
/// damaging move the defender's ability or typing nullifies, or a status move
/// `status_move_fails_on_foe` rejects, is not subject to the roll, so its
/// accuracy is 100. `defender_protean` is the defender's Protean lock (MC has
/// no mega; the lock is not cleared here). Mirrors `attempt_accuracy` on the
/// DP side for the non-mega case. The lock is the one from the start of the
/// turn: a faster Protean that changes the defender before this move does not
/// rebuild the roll.
fn mc_attempt_accuracy(
  attacker : Combatant,
  mv : @model.Move,
  defender : Combatant,
  weather : @model.Weather,
  defender_protean? : String = "",
  field? : @model.Field = @model.Field::None,
  two_turn_lock? : Int = -999,
  move_index? : Int = -1,
  attacker_ranks? : Array[Int] = [],
  defender_ranks? : Array[Int] = [],
) -> Int {
  // 既定 -999 は従来の呼び出し。溜めターンだけ命中判定をしない。
  if two_turn_lock != -999 &&
    two_turn_is_charging(mv.name, weather, two_turn_lock, move_index) {
    return 100
  }
  let atk_eff = effective_combatant(attacker, false)
  let def_eff0 = effective_combatant(
    defender, false, protean_locked=defender_protean,
  )
  let def_eff = defender_for_mold_breaker(atk_eff, def_eff0)
  let move_type = @damage.resolve_effective_move_type(
    mv,
    weather,
    atk_eff.ability,
  )
  if ability_absorbs_move(def_eff.ability, mv.name, move_type) ||
    damaging_move_immune(
      def_eff.ability,
      mv.name,
      move_type,
      mv.power,
      def_eff.pokemon.type1,
      def_eff.pokemon.type2,
    ) ||
    status_move_fails_on_foe(atk_eff, mv, def_eff, weather, field=field) {
    100
  } else {
    accuracy_with_ranks(mv.accuracy, attacker_ranks, defender_ranks)
  }
}

///|
/// Resolve a single attack attempt for `me` in the MC rollout, respecting
/// paralysis (12.5% failure), sleep (skip + counter decrement / wake-up),
/// and move accuracy. Returns the new status of `me`, whether the action
/// executes this turn, and `missed` = the move was used and missed (accuracy
/// miss). Sleep / paralysis / recharge skips are never `missed` (only a
/// missed move reaches Showdown's `MoveFail`, the crash of 崩れ技). Mirrors
/// `SideAttempt.miss` on the DP side.
fn mc_resolve_attempt(
  status : @model.StatusCondition,
  mv_acc : Int,
  rng : @random.Rand,
  thaws_user? : Bool = false,
) -> (@model.StatusCondition, Bool, Bool) {
  match status {
    @model.Freeze(n) => {
      // 解凍技 (defrost) は使用者を行動前に解凍する (乱数なし)。外れても解凍は起きる。
      if thaws_user {
        let acts = rand_bool(rng, mv_acc.to_double() / 100.0)
        return (@model.None, acts, !acts)
      }
      // 凍結: 1 / 2 回目 (Freeze(n >= 1)) は 25% で解凍して行動、75% で凍ったまま。
      // 3 回目 (Freeze(0)) は確定解凍。解凍して行動する枝は命中判定する (DP `per_side_attempt`)。
      if n >= 1 && !rand_bool(rng, FREEZE_THAW_RATE) {
        return (@model.Freeze(n - 1), false, false)
      }
      let acts = rand_bool(rng, mv_acc.to_double() / 100.0)
      (@model.None, acts, !acts)
    }
    @model.Sleep(n) => {
      if n >= 2 {
        return (@model.Sleep(n - 1), false, false)
      }
      if n == 1 {
        // 2 回目: 1/3 で目覚めて行動 (命中判定あり)、2/3 で眠ったまま。
        if !rand_bool(rng, SLEEP_SECOND_TURN_WAKE_RATE) {
          return (@model.Sleep(0), false, false)
        }
      }
      // Sleep(0) (3 回目) と 2 回目の目覚め: 命中判定して行動。命中外れは
      // 技を使ったうえでの外れ (`missed = true`、崩れ技の判定に使う)。
      let acts = rand_bool(rng, mv_acc.to_double() / 100.0)
      (@model.None, acts, !acts)
    }
    @model.RestSleep(n) => {
      if n > 0 {
        return (@model.RestSleep(n - 1), false, false)
      }
      // RestSleep(0): 3 回目。確定で目覚めて行動 (命中判定あり)。
      let acts = rand_bool(rng, mv_acc.to_double() / 100.0)
      (@model.None, acts, !acts)
    }
    @model.Paralyze => {
      if rand_bool(rng, PARALYZE_SKIP_RATE) {
        return (@model.Paralyze, false, false)
      }
      let acts = rand_bool(rng, mv_acc.to_double() / 100.0)
      (@model.Paralyze, acts, !acts)
    }
    other => {
      let acts = rand_bool(rng, mv_acc.to_double() / 100.0)
      (other, acts, !acts)
    }
  }
}

///|
/// MC の こおり 補助: 行動者の解凍技 (defrost) 判定。もえつきる は炎タイプ使用者のみ。
fn mc_move_thaws_user(c : Combatant, mv : @model.Move) -> Bool {
  if !@damage.is_defrost_user_move(mv.name) {
    return false
  }
  mv.name != "もえつきる" || c.pokemon.type1 == "ほのお" || c.pokemon.type2 == "ほのお"
}

///|
/// MC の こおり 補助: 行動時点へ解凍抽選を遅らせる側 (DP `freeze_roll_deferred` と同じ規則)。
/// 両者が技を出すことは呼び出し側で保証する。
fn mc_freeze_deferred(
  status : @model.StatusCondition,
  recharging : Bool,
  thaws_user : Bool,
  opp_freezes : Bool,
) -> Bool {
  if recharging || thaws_user {
    return false
  }
  match status {
    @model.Freeze(_) => true
    @model.None => opp_freezes
    _ => false
  }
}

///|
/// MC のひるみ: 相手の技がひるみを付与しうるとき、行動時点へ試行を遅らせる側 (DP
/// `flinch_roll_deferred` と同じ規則)。両者が技を出すことは呼び出し側で保証する。
/// リチャージ中の側は行動しないので遅らせない。
fn mc_flinch_deferred(recharging : Bool, opp_flinch_chance : Int) -> Bool {
  !recharging && opp_flinch_chance > 0
}

///|
/// MC のひるみ抽選 (DP `maybe_apply_flinch_fanout` の 1 命中版)。先攻の技が命中して相手が生存し、
/// この命中で相手の HP が減り (ばけのかわ の chip を含む)、ちからずく でなく、相手の特性で遮断
/// されないときに `flinch_chance` % で成立する。多段技の命中数ぶんの抽選は持たず 1 回として扱う
/// (現データのひるみ技は全て単発。DP は `hits_count` 回の独立抽選)。
fn mc_flinch_roll(
  rng : @random.Rand,
  mv : @model.Move,
  attacker_ability : String,
  defender : Combatant,
  hp_before : Int,
  hp_after : Int,
  immune : Bool,
  user_fresh? : Bool? = None,
) -> Bool {
  let chance = flinch_chance_if_fresh(mv, user_fresh)
  if immune || mv.power <= 0 || chance <= 0 {
    return false
  }
  if hp_after <= 0 || hp_before - hp_after <= 0 {
    return false
  }
  if ability_strips_secondaries(attacker_ability) {
    return false
  }
  if flinch_blocked_by_ability(
    defender_ability_for_move(attacker_ability, defender.ability),
    mv,
  ) {
    return false
  }
  rand_bool(rng, flinch_probability(chance, 1))
}

///|
/// MC の保留試行 (こおり / ひるみ) を行動時点で解決する。`flinched` が true ならひるみの分布
/// (`flinched_outcomes`、DP と同じ SSoT) から 1 つ引く。行動しない (命中判定なし)。戻り値は
/// (新しい状態, 行動するか, 外れたか, ふくつのこころ が発火したか)。`flinched = false` は従来どおり。
fn mc_resolve_pending_attempt(
  rng : @random.Rand,
  status : @model.StatusCondition,
  mv_acc : Int,
  thaws_user : Bool,
  flinched : Bool,
) -> (@model.StatusCondition, Bool, Bool, Bool) {
  if !flinched {
    let (st, acts, missed) = mc_resolve_attempt(
      status,
      mv_acc,
      rng,
      thaws_user=thaws_user,
    )
    return (st, acts, missed, false)
  }
  let outs = flinched_outcomes(status, thaws_user)
  let u = rng.int(limit=1000000).to_double() / 1000000.0
  let mut cum = 0.0
  for i = 0; i < outs.length(); i = i + 1 {
    let (p, post, steadfast) = outs[i]
    cum = cum + p
    if u < cum {
      return (post, false, false, steadfast)
    }
  }
  let (_, post, steadfast) = outs[outs.length() - 1]
  (post, false, false, steadfast)
}

///|
/// ふくつのこころ (MC): ひるみで行動を止められた側の素早さランクを +1 する (DP
/// `ws_with_flinch_speed_boost` と同じ `clamp_rank_for`)。特性は書き戻し後の raw。
fn mc_flinch_speed_boost(ranks : Array[Int], ability : String) -> Unit {
  if ability_flinch_speed_boost(ability) {
    ranks[4] = clamp_rank_for(ability, ranks[4] + 1)
  }
}

///|
fn mc_flinch_and_mirror(
  live : Int,
  ranks : Array[Int],
  ability : String,
  foe_team : Array[Combatant],
  foe_slot : Int,
  foe_hps : Array[Int],
  foe_ranks : Array[Int],
  foe_consumed : Array[Bool],
) -> Unit {
  if live == 0 {
    mc_flinch_speed_boost(ranks, ability)
    return
  }
  let before = ranks.copy()
  mc_flinch_speed_boost(ranks, ability)
  let deltas = positive_stage_deltas(before, ranks)
  let foe_ability = if foe_slot >= 0 && foe_slot < foe_team.length() {
    foe_team[foe_slot].ability
  } else {
    ""
  }
  let _ = try_mirror_copy(
    foe_team, foe_slot, foe_hps, foe_ranks, foe_consumed, foe_ability, deltas,
  )
}

///|
/// 解凍 (こおり → None)。こおり以外は変えない。
fn mc_thaw(defender_status : Array[@model.StatusCondition], slot : Int) -> Unit {
  match defender_status[slot] {
    @model.Freeze(_) => defender_status[slot] = @model.None
    _ => ()
  }
}

///|
/// 炎タイプの攻撃技が実ダメージを与えたら凍った相手を解凍 (DP `apply_damage_variants_fanout`
/// の Fire 解凍と同じ条件。`dealt` は immune / Disguise 破壊の chip を除いた実ダメージ > 0)。
fn mc_thaw_on_fire_hit(
  defender_status : Array[@model.StatusCondition],
  slot : Int,
  mv : @model.Move,
  weather : @model.Weather,
  atk_ability : String,
  dealt : Bool,
) -> Unit {
  if dealt &&
    mv.category != @model.Status &&
    @damage.resolve_effective_move_type(mv, weather, atk_ability) == "ほのお" {
    mc_thaw(defender_status, slot)
  }
}

///|
/// thawsTarget 技 (Scald 等) は命中後、二次効果の後に相手を解凍する (DP の順序と同じ)。
fn mc_thaw_target_after_secondary(
  defender_status : Array[@model.StatusCondition],
  slot : Int,
  mv : @model.Move,
  dealt : Bool,
) -> Unit {
  if dealt && @damage.is_thaws_target_move(mv.name) {
    mc_thaw(defender_status, slot)
  }
}

///|
/// MC rollout variant of `maybe_apply_status_fanout` — samples the chance
/// roll directly. Mutates `defender_status_arr[defender_slot]` in place when
/// the status lands (ignored when already statused, type immune, fainted, or
/// the chance roll fails).
///
/// Stage H parity: `field` を受け取り、DP 側 `maybe_apply_status_fanout` の
/// Misty Terrain block (switching_game_effects.mbt Stage G-2) を移植する。
/// ミストフィールド下で grounded な defender には major status + confusion +
/// freeze-dry の凍りが付与されない。grounded SSoT は `@damage.is_grounded`。
/// raw combatant を読む。メガ後は書き戻した種族なので
/// `effective_combatant(c, false)` と一致する。これが無いと ScreenedSwitchingGame
/// の MC screening phase が Misty 下で status 技を過大評価し、DP refine phase と
/// payoff が割れる。
fn mc_try_apply_status(
  rng : @random.Rand,
  mv : @model.Move,
  defender_team : Array[Combatant],
  defender_hps : Array[Int],
  defender_status_arr : Array[@model.StatusCondition],
  defender_slot : Int,
  field? : @model.Field = @model.Field::None,
  immune? : Bool = false,
  weather? : @model.Weather = @model.Weather::None,
  // 攻撃側の事情と命中結果 (DP `secondary_gated_move` と同じ規則): `hp_lost` は この命中で
  // 相手の HP が減った量 (ばけのかわ の吸収 chip を含む。0 なら追加効果は付かない)、
  // `attacker_ability` は攻撃側の特性 (ちからずく)。既定値 (1 / "") は従来どおり付く。
  hp_lost? : Int = 1,
  attacker_ability? : String = "",
  // 変化技の受け手 Protean。"" のときは素のタイプ (ダメージ技の追加効果は見ない)。
  defender_protean? : String = "",
) -> Unit {
  // タイプ / 特性で無効な leg は技が当たらないので状態異常も付与しない (DP の
  // `apply_damage_variants_fanout` は immune leg で fanout を回さない)。
  if immune {
    return
  }
  // 追加効果 (power > 0) は、相手の HP を減らした命中で、攻撃側がちからずく でなければ付く。
  if mv.power > 0 && (hp_lost <= 0 || ability_strips_secondaries(attacker_ability)) {
    return
  }
  // 吸収された状態技は状態異常を付与しない (DP `with_absorb_effects` と同じ判定)。
  // Weather は type 解決に効かない (Weather Ball は草タイプにならない)。
  if defender_slot < defender_team.length() &&
    ability_absorbs_move(
      defender_ability_for_move(
        attacker_ability,
        defender_team[defender_slot].ability,
      ),
      mv.name,
      @damage.resolve_effective_move_type(mv, @model.Weather::None, ""),
    ) {
    return
  }
  let eff = match mv.status_effect {
    None => return
    Some(x) => x
  }
  let (kind, chance) = eff
  if chance <= 0 {
    return
  }
  if defender_hps[defender_slot] <= 0 {
    return
  }
  if defender_status_arr[defender_slot] != @model.None {
    return
  }
  let c = defender_team[defender_slot]
  // 変化技は Protean 後のタイプと特性。ダメージ技の追加効果は素のまま。
  let (imm_t1, imm_t2, imm_ab) = if mv.power <= 0 {
    let eff = effective_combatant(c, false, protean_locked=defender_protean)
    (eff.pokemon.type1, eff.pokemon.type2, eff.ability)
  } else {
    (c.pokemon.type1, c.pokemon.type2, c.ability)
  }
  if @model.immune_to_status(kind, imm_t1, imm_t2) {
    return
  }
  // 特性の状態異常免疫。DP `status_blocked_by_holder_ability` と同じ
  // `ability_blocks_status`。特性は書き戻し後の raw combatant
  // (変化技だけ Protean でタイプを上書きした eff)。
  if ability_blocks_status(
    defender_ability_for_move(attacker_ability, imm_ab),
    kind,
    weather~,
    type1=imm_t1,
    type2=imm_t2,
  ) {
    return
  }
  // りんぷん: ダメージ技の追加効果を全 kind で止める。こおり だけ はれ / マグマのよろい も止める
  // (DP `secondary_blocked_by_holder` と同じ規則)。特性は書き戻し後の raw。
  let seen_ability = defender_ability_for_move(attacker_ability, c.ability)
  if mv.power > 0 && ability_blocks_secondary(seen_ability) {
    return
  }
  if kind == @model.FreezeKind &&
    (weather == @model.Weather::Sun || ability_blocks_freeze(seen_ability)) {
    return
  }
  // Stage H: terrain (Misty / Electric) は grounded defender への状態異常付与を
  // 阻止する (DP `maybe_apply_status_fanout` Stage G-2 / H と semantics 一致)。
  // 阻止対象 kind は `field_blocks_status` に集約: Misty は全状態、Electric は
  // ねむり / あくび予告 のみ。判定は書き戻し後の raw combatant。
  if field_blocks_status(field, kind) {
    if @damage.is_grounded(
        type1=c.pokemon.type1,
        type2=c.pokemon.type2,
        ability=defender_ability_for_move(attacker_ability, c.ability),
        item=c.item,
      ) {
      return
    }
  }
  if !rand_bool(rng, chance.to_double() / 100.0) {
    return
  }
  defender_status_arr[defender_slot] = @model.inflict_status(kind)
}

///|
/// MC variant of the DP Psychic-terrain priority block (switching_game_turn.mbt
/// Stage G-3). Returns `true` when the move's effective priority is > 0 and the
/// grounded `defender` is under Psychic Terrain — the attack is fully negated
/// (no damage / post-hit / status), matching the DP single-leaf no-effect branch.
/// MC does not model mega, so the raw combatant is read directly (= DP's
/// `effective_combatant(defender, false)`). Without this gate the MC screening
/// phase overvalues priority moves under Psychic Terrain vs the DP refine phase.
fn mc_psychic_priority_blocked(
  mv : @model.Move,
  field : @model.Field,
  defender : Combatant,
  attacker_ability? : String = "",
  attacker_hp? : Int = 0,
  attacker_max_hp? : Int = 0,
) -> Bool {
  // まもるは自分対象。サイコフィールドは相手への先制を止める。
  if is_protect_move(mv.name) {
    return false
  }
  // 省略時は補正 0。既存の base priority>0 テストはそのまま。
  if effective_priority(attacker_ability, mv, attacker_hp, attacker_max_hp) <= 0 {
    return false
  }
  match field {
    @model.Field::Psychic =>
      @damage.is_grounded(
        type1=defender.pokemon.type1,
        type2=defender.pokemon.type2,
        ability=defender_ability_for_move(attacker_ability, defender.ability),
        item=defender.item,
      )
    _ => false
  }
}

///|
/// 技解決前の失敗。はやてがえし (相手の実効優先度)、サイコフィールド、
/// いたずらごころのあく無効。ねこだまし / であいがしらは別 (fresh ゲート)。
fn mc_attack_negated(
  mv : @model.Move,
  foe_mv : @model.Move?,
  attacker : Combatant,
  attacker_hp : Int,
  defender : Combatant,
  defender_hp : Int,
  field : @model.Field,
  defender_protean : String,
) -> Bool {
  if upper_hand_fails(
      mv,
      foe_mv,
      foe_ability=defender.ability,
      foe_hp=defender_hp,
      foe_max_hp=combatant_max_hp(defender),
    ) {
    return true
  }
  if mc_psychic_priority_blocked(
      mv,
      field,
      defender,
      attacker_ability=attacker.ability,
      attacker_hp=attacker_hp,
      attacker_max_hp=combatant_max_hp(attacker),
    ) {
    return true
  }
  // 吸収は TryHit がいたずらごころより前。ここで true を返すと回復・上昇が消える。
  let move_type = @damage.resolve_effective_move_type(
    mv,
    @model.Weather::None,
    attacker.ability,
  )
  if ability_absorbs_move(
    defender_ability_for_move(attacker.ability, defender.ability),
    mv.name,
    move_type,
  ) {
    return false
  }
  prankster_status_blocked(
    attacker,
    false,
    mv,
    defender,
    false,
    defender_protean,
  )
}

///|
/// 変化技が受け手に効かない。true のとき呼び出し側は Protean だけ残して
/// ダメージ・状態・ランクを付けない。はやてがえしとサイコフィールドは
/// PrepareHit より前に技自体が失敗するので false
/// (呼び出し側は `mc_attack_negated` に任せる)。
fn mc_status_fail_before_hit(
  mv : @model.Move,
  foe_mv : @model.Move?,
  attacker : Combatant,
  attacker_hp : Int,
  defender : Combatant,
  defender_hp : Int,
  field : @model.Field,
  weather : @model.Weather,
  defender_protean : String,
) -> Bool {
  if upper_hand_fails(
    mv,
    foe_mv,
    foe_ability=defender.ability,
    foe_hp=defender_hp,
    foe_max_hp=combatant_max_hp(defender),
  ) {
    return false
  }
  if mc_psychic_priority_blocked(
    mv,
    field,
    defender,
    attacker_ability=attacker.ability,
    attacker_hp~,
    attacker_max_hp=combatant_max_hp(attacker),
  ) {
    return false
  }
  let atk = effective_combatant(attacker, false)
  let def0 = effective_combatant(
    defender, false, protean_locked=defender_protean,
  )
  let def_seen = defender_for_mold_breaker(atk, def0)
  status_move_fails_on_foe(atk, mv, def_seen, weather, field=field) ||
  (
    is_parting_shot(mv.name) &&
    parting_shot_soundproof_blocks(atk.ability, def_seen.ability)
  )
}

// Stage 13: `mc_eot_slip` は削除。MC rollout の EOT 状態異常 slip は DP 側
// `eot_slip_active` (switching_game_effects.mbt) を直接呼ぶようになったため、
// 重複定義 (semantics 一致だがコピー実装) を廃止し SSoT を保つ。挙動は
// pre-Stage-13 と完全一致 (関数本体が同じ).

///|
/// Stage 7 (Protean / Libero MC parity): 攻撃を出そうとした時点で attacker
/// スロットへ Protean ロックを記録する。DP 側 `protean_lock_type` と同じ条件
/// (解決後タイプ、単タイプ一致では消費しない、テラスタル中は非発動)。命中・
/// 無効・吸収に加え、命中外れでも呼ぶ (Showdown `PrepareHit` は Accuracy より前)。
/// 特性は書き戻し後の raw ability（メガしたターンは先にロックを外してある）。
fn record_protean_lock(
  locked : Array[String],
  active : Int,
  attacker : Combatant,
  mv : @model.Move,
  weather : @model.Weather,
) -> Unit {
  if active < 0 || active >= locked.length() || locked[active] != "" {
    return
  }
  let t = protean_lock_type(attacker, mv, weather)
  if t != "" {
    locked[active] = t
  }
}

priv struct McPivotCarry {
  active : Int
  confusion : Int
  attract : Int
  bind : Int
  perish : Int
  foe_attract : Int
  foe_bind : Int
}

///|
/// すてゼリフ以外は命中をそのまま返す。すてゼリフは命中前ランクで boost が
/// 成功したときだけ true。しろいハーブの前に呼ぶ。
fn mc_parting_shot_keeps_switch(
  mv : @model.Move,
  defender_ranks : Array[Int],
  defender_team : Array[Combatant],
  defender_active : Int,
  defender_megaed : Array[Bool],
  attacker_team : Array[Combatant],
  attacker_active : Int,
  attacker_megaed : Array[Bool],
) -> Bool {
  if !is_parting_shot(mv.name) {
    return true
  }
  if defender_active < 0 || defender_active >= defender_team.length() {
    return false
  }
  let mega = defender_active < defender_megaed.length() &&
    defender_megaed[defender_active]
  let def = defender_team[defender_active]
  let (ability, type1, type2) = if mega {
    let eff = effective_combatant(def, true)
    (eff.ability, eff.pokemon.type1, eff.pokemon.type2)
  } else {
    (def.ability, def.pokemon.type1, def.pokemon.type2)
  }
  let atk_mega = attacker_active < attacker_megaed.length() &&
    attacker_megaed[attacker_active]
  let atk_ability = if attacker_active >= 0 &&
    attacker_active < attacker_team.length() {
    if atk_mega {
      effective_combatant(attacker_team[attacker_active], true).ability
    } else {
      attacker_team[attacker_active].ability
    }
  } else {
    ""
  }
  parting_shot_boost_succeeds(
    defender_ranks,
    defender_ability_for_move(atk_ability, ability),
    type1,
    type2,
  )
}

/// 命中した自己交代を、任意交代と同じ後処理で確定する。
/// 外れた・ひんし・控えがいないときは引数をそのまま返す。
/// バトンタッチはランクと、こんらん・ほろび・やどりぎ・急所ブーストを残す。
fn mc_commit_self_switch(
  connected : Bool,
  bench : Int,
  active : Int,
  team : Array[Combatant],
  hps : Array[Int],
  status : Array[@model.StatusCondition],
  ranks : Array[Int],
  leech : Array[Bool],
  protean : Array[String],
  traced : Array[String],
  flash : Array[Bool],
  crit : Array[Int],
  confusion : Int,
  attract : Int,
  bind : Int,
  perish : Int,
  prot : Array[Int],
  two : Array[Int],
  foe_attract : Int,
  foe_bind : Int,
  hazard_buf : Array[Int],
  own_side : Bool,
  weather : @model.Weather,
  foe_team : Array[Combatant],
  foe_active : Int,
  foe_ranks : Array[Int],
  base : Array[Combatant],
  megaed : Array[Bool],
  foe_base : Array[Combatant],
  foe_megaed : Array[Bool],
  foe_traced : Array[String],
  baton? : Bool = false,
  foe_sub? : Int = 0,
) -> McPivotCarry {
  let keep = McPivotCarry::{
    active, confusion, attract, bind, perish, foe_attract, foe_bind,
  }
  if !connected || bench < 0 || bench == active || bench >= hps.length() {
    return keep
  }
  if hps[bench] <= 0 || active < 0 || active >= hps.length() || hps[active] <= 0 {
    return keep
  }
  apply_regenerator_on_switch_out(
    team[active].ability,
    hps,
    active,
    combatant_max_hp(team[active]),
  )
  status[active] = reset_toxic_counter_on_switch(status[active])
  if baton {
    pass_baton_slot(leech, crit, active, bench)
  } else if active < leech.length() {
    leech[active] = false
  }
  if active < protean.length() {
    protean[active] = ""
  }
  clear_traced_slot(traced, active)
  clear_flash_fire_slot(flash, active)
  if !baton {
    clear_crit_boost_slot(crit, active)
  }
  if prot.length() > 0 {
    prot[0] = 0
  }
  if prot.length() > 1 {
    prot[1] = 0
  }
  if two.length() > 0 {
    two[0] = -1
  }
  if !baton {
    reset_ranks(ranks)
  }
  let entry_ko = mc_entry_hazards(
    hazard_buf, own_side, team, bench, hps, status, ranks, weather,
  )
  if !entry_ko &&
    bench < team.length() &&
    foe_active >= 0 &&
    foe_active < foe_team.length() {
    apply_intimidate_on_entry(
      team[bench].ability,
      foe_team[foe_active].ability,
      foe_ranks,
      ranks,
      target_type1=foe_team[foe_active].pokemon.type1,
      target_type2=foe_team[foe_active].pokemon.type2,
      target_sub=foe_sub,
    )
    apply_trace_after_switch(
      base, bench, megaed, traced, ranks,
      foe_base, foe_active, foe_megaed, foe_traced, foe_ranks,
    )
  }
  McPivotCarry::{
    active: bench,
    confusion: if baton { confusion } else { 0 },
    attract: 0,
    bind: 0,
    perish: if baton { perish } else { 0 },
    foe_attract: 0,
    foe_bind: 0,
  }
}

///|
/// Run a single team rollout trial. Returns own-side value in `[-1, +1]`:
///
/// - `+1.0` when all opponents are KO'd
/// - `-1.0` when all own Pokemon are KO'd
/// - `(own_team_hp_ratio - opp_team_hp_ratio) / 2` clamped to `[-1, +1]` when
///   `turn_limit` elapses with both sides still alive (same draw convention
///   as the DP `terminal_value`)
///
/// Mega evolution follows SwitchingGame: once per side, before the move.
pub fn team_rollout(
  own_in : Array[Combatant],
  opp_in : Array[Combatant],
  rng : @random.Rand,
  turn_limit? : Int = MC_TURN_LIMIT,
  epsilon? : Double = default_rollout_epsilon,
  weather? : @model.Weather = @model.Weather::None,
  field? : @model.Field = @model.Field::None,
  my_fresh? : Bool? = None,
  opp_fresh? : Bool? = None,
) -> Double {
  let mut own_base = own_in.copy()
  let mut opp_base = opp_in.copy()
  let mut own = own_base
  let mut opp = opp_base
  let own_traced : Array[String] = Array::make(own.length(), "")
  let opp_traced : Array[String] = Array::make(opp.length(), "")
  let own_hps = Array::make(own.length(), 0)
  let opp_hps = Array::make(opp.length(), 0)
  for i in 0..<own.length() {
    own_hps[i] = combatant_max_hp(own[i])
  }
  for i in 0..<opp.length() {
    opp_hps[i] = combatant_max_hp(opp[i])
  }
  let own_ranks = zero_ranks7()
  let opp_ranks = zero_ranks7()
  let herb_live = roster_stat_herb_live(own_in, opp_in)
  let v130 = roster_v130_flags(own_in, opp_in)
  let hp_live = v130.hp
  let extra_live = if v130.extra != 0 ||
    roster_has_chance_acc_drop(own_in, opp_in) {
    1
  } else {
    0
  }
  let own_status : Array[@model.StatusCondition] = Array::make(
    own.length(),
    @model.None,
  )
  let opp_status : Array[@model.StatusCondition] = Array::make(
    opp.length(),
    @model.None,
  )
  // Per-slot recharge flag. Set by a recharge move (Hyper Beam etc.) landing;
  // consumed next turn by forcing a skipped UseMove. Switching is blocked
  // during recharge (matches mainline), so the flag only clears at end-of-
  // turn after the forced skip.
  let own_must_recharge : Array[Bool] = Array::make(own.length(), false)
  let opp_must_recharge : Array[Bool] = Array::make(opp.length(), false)
  // 急所の揮発ブースト (きあいだめ = 2)。交代で出ていく側は 0 に戻す。
  let own_crit_boost : Array[Int] = Array::make(own.length(), 0)
  let opp_crit_boost : Array[Int] = Array::make(opp.length(), 0)
  // Stage 13: 回復技 / 天候設定 / LeechSeed / Wish 用の state を追加。
  // DP 側 `SwitchingGameState` の対応フィールドと同じ semantics:
  //   - weather / weather_turns_left: 1-element 配列で out-param スタイル
  //     (Bool の 1 要素配列に値を流す)
  //   - *_leech_seeded[i]: i 番スロットがやどりぎ tick を受けるか
  //   - *_wish_turns: per-side scalar (1-element 配列で mutable に渡す)。
  //     active slot に貼り付く Wish を表現する (DP 側 Int と同 semantics)。
  // メガした slot は combatant へ種族を書き戻し、mega_form を外す。
  // megaed は DP と同じく slot フラグ。書き戻し後は effective_combatant が
  // 恒等なので、raw 読みと megaed 読みが同じ種族を見る。
  // Stage H: caller-provided initial weather / field を seed して MC を回す。
  // 既存 default (Weather::None / Field::None + turns=0) 動作は引数省略時に
  // bit-exact 維持される。caller が `Sun` を渡せば、Sun の効果が damage 計算 +
  // greedy 選択 + EOT (Sand chip / Sun heal 倍率) に反映される。`turns=999` の
  // 大きな値で初期化することで、テスト用に DP horizon 内で weather/field が
  // 切れないように引き受ける (DP 側 `b4_state_from_weather` の `999` と同じ
  // 設計)。weather が None / field が None で渡された場合は turns=0 を保ち、
  // EOT tick が weather/field を立てない無害な状態にする。
  let init_weather_turns = if weather.is_active() { 999 } else { 0 }
  let init_field_turns = if field.is_active() { 999 } else { 0 }
  let weather_state : Array[@model.Weather] = [weather]
  let weather_turns_state : Array[Int] = [init_weather_turns]
  let field_state : Array[@model.Field] = [field]
  let field_turns_state : Array[Int] = [init_field_turns]
  let own_leech_seeded : Array[Bool] = Array::make(own.length(), false)
  let opp_leech_seeded : Array[Bool] = Array::make(opp.length(), false)
  // per-side scalar Wish counter (DP 側 `SwitchingGameState.my_wish_turns : Int`
  // と同じ slot-bound 仕様)。Mutability のため 1-element 配列で持つ。
  let own_wish_turns : Array[Int] = [-1]
  let opp_wish_turns : Array[Int] = [-1]
  let own_megaed : Array[Bool] = Array::make(own.length(), false)
  let opp_megaed : Array[Bool] = Array::make(opp.length(), false)
  let mut own_mega_used = false
  let mut opp_mega_used = false
  // ばけのかわ (Disguise): per-slot 消費フラグ。false = intact (初段被弾を無効化)。
  // ミミッキュ が初めてダメージ技を受けたとき chip で剥がれ true になる。1 戦闘
  // 1 回のみ・交代しても回復しないため、Switch arm では **リセットしない** (DP 側
  // `SwitchingGameState.{my,opp}_disguise_busted` と同じ slot-bound・戦闘持続 semantics)。
  let own_disguise_busted : Array[Bool] = Array::make(own.length(), false)
  let opp_disguise_busted : Array[Bool] = Array::make(opp.length(), false)
  // Stage 7 (Protean / Libero MC parity): per-slot ロックタイプ。へんげんじざい /
  // リベロ 使用者が初手で撃った技のタイプを記録し、以降の攻撃 STAB / 被弾相性に
  // override で効かせる (DP 側 `SwitchingGameState.{my,opp}_protean_locked` と同じ
  // slot-bound semantics)。"" = 未ロック。switch-out で "" に戻る (once per
  // switch-in)。メガしたターンは `mc_apply_mega_action` が先にロックを外す。
  let own_protean_locked : Array[String] = Array::make(own.length(), "")
  let opp_protean_locked : Array[String] = Array::make(opp.length(), "")
  // もらいび状態。炎技を吸収した slot だけ true。交代で出ていく slot は false。
  let own_flash_fire : Array[Bool] = Array::make(own.length(), false)
  let opp_flash_fire : Array[Bool] = Array::make(opp.length(), false)
  // しろいハーブ (held_item_stat_reset.mbt) の消費フラグ。DP の my/opp_item_consumed と
  // 同じ slot-bound・戦闘持続 semantics (交代で回復しない)。Switch arm ではリセットしない。
  let own_item_consumed : Array[Bool] = Array::make(own.length(), false)
  let opp_item_consumed : Array[Bool] = Array::make(opp.length(), false)
  let turn_void : Array[Bool] = [false, false]
  // 壁。0..2 が自分、3..5 が相手。交代では消さない。
  let screen_buf : Array[Int] = [0, 0, 0, 0, 0, 0]
  // 設置。0..3 が自分、4..7 が相手 (ステルスロック, まきびし, どくびし, ねばねばネット)。
  let hazard_buf : Array[Int] = [0, 0, 0, 0, 0, 0, 0, 0]
  let mut own_active = 0
  let mut opp_active = 0
  // こんらんは場のアクティブだけ。交代で 0。控えには残さない。
  let mut own_confusion = 0
  let mut opp_confusion = 0
  // メロメロは場のアクティブだけ。交代 (どちらが出ても) で両方 0。
  let mut own_attract = 0
  let mut opp_attract = 0
  // バインドは場のアクティブだけ。交代 (どちらが出ても) で両方 0。
  let mut own_bind = 0
  let mut opp_bind = 0
  // ほろびのうたは場のアクティブだけ。交代した側だけ 0。相手側は残る。
  let mut own_perish = 0
  let mut opp_perish = 0
  let own_sub_arr : Array[Int] = [0]
  let opp_sub_arr : Array[Int] = [0]
  // ねこだまし。None は未追跡 (select の既定)。Some は交代で true、技の行動で false。
  let mut own_fresh : Bool? = my_fresh
  let mut opp_fresh : Bool? = opp_fresh
  // こだわりスカーフの技固定。-1 は未固定。スカーフ以外は -1 のまま。
  let mut own_choice = -1
  let mut opp_choice = -1
  // 2ターン技の溜め。-1 は溜めていない。中身を perform が書き換える。
  let own_two_buf = [-1]
  let opp_two_buf = [-1]
  // まもる系。[stall, guard]。guard はターン末に 0。まもるを撃たないときは 0 のまま。
  let own_prot = [0, 0]
  let opp_prot = [0, 0]
  // 登場時いかく: 先発 lead 同士 (双方 slot 0)。DP 側 switching_game_winrate_stats
  // の初期 lead 配線 (apply_intimidate_entry x2) と同 semantics。
  // 先発はまだメガしていないので raw ability はメガ前。メガでは再発動しない。
  // どちらもトレースでないときは下の 2 呼び出しが従来どおり。rng は消費しない。
  let own_status_lead : Array[@model.StatusCondition] = [own_status[0]]
  let opp_status_lead : Array[@model.StatusCondition] = [opp_status[0]]
  let before_own_lead = stage_snapshot(herb_live, own_ranks)
  let before_opp_lead = stage_snapshot(herb_live, opp_ranks)
  match resolve_trace_entries(
    own_base, 0, own_megaed, own_status_lead, own_ranks, own_traced,
    opp_base, 0, opp_megaed, opp_status_lead, opp_ranks, opp_traced,
  ) {
    None => {
      apply_intimidate_on_entry(
        own[own_active].ability,
        opp[opp_active].ability,
        opp_ranks,
        own_ranks,
        target_type1=opp[opp_active].pokemon.type1,
        target_type2=opp[opp_active].pokemon.type2,
        target_sub=opp_sub_arr[0],
      )
      apply_intimidate_on_entry(
        opp[opp_active].ability,
        own[own_active].ability,
        own_ranks,
        opp_ranks,
        target_type1=own[own_active].pokemon.type1,
        target_type2=own[own_active].pokemon.type2,
        target_sub=own_sub_arr[0],
      )
    }
    Some(snaps) => {
      let snap = if snaps.length() >= 2 && rng.boolean() {
        snaps[1]
      } else {
        snaps[0]
      }
      install_trace_snap(snap, own_ranks, opp_ranks, own_traced, opp_traced)
      own = overlay_traced_team(own_base, own_traced, own_megaed)
      opp = overlay_traced_team(opp_base, opp_traced, opp_megaed)
    }
  }
  // しろいハーブ: 先発の登場時いかく直後に両 lead を判定する (DP の lead 配線と同じ位置)。
  settle_pair_herbs(
    herb_live, before_own_lead, before_opp_lead,
    own, own_active, own_hps, own_ranks, own_item_consumed,
    opp, opp_active, opp_hps, opp_ranks, opp_item_consumed,
  )
  for _ in 0..<turn_limit {
    let a_own_raw = greedy_team_action(
      own_active,
      live_roster(own, own_item_consumed),
      own_hps,
      own_ranks,
      opp_active,
      opp,
      opp_ranks,
      rng,
      epsilon,
      must_recharge=own_must_recharge[own_active],
      weather=weather_state[0],
      field=field_state[0],
      my_protean_locked=own_protean_locked,
      opp_protean_locked~,
      opp_disguise_busted~,
      my_flash_fire=own_flash_fire,
      can_switch=bind_switch_free(
        own_bind,
        consumed_item_view(own, own_active, own_item_consumed),
        false,
        if own_active < own_protean_locked.length() {
          own_protean_locked[own_active]
        } else {
          ""
        },
      ),
      choice_lock=effective_choice_lock(
        own[own_active].item,
        slot_flag(own_item_consumed, own_active),
        own_choice,
      ),
      two_turn_lock=own_two_buf[0],
      def_reflect=screen_buf[3],
      def_light=screen_buf[4],
      def_aurora=screen_buf[5],
      mega_used=own_mega_used,
      hp_live~,
      extra_live~,
      foe_hps=opp_hps,
    )
    let a_opp_raw = greedy_team_action(
      opp_active,
      live_roster(opp, opp_item_consumed),
      opp_hps,
      opp_ranks,
      own_active,
      own,
      own_ranks,
      rng,
      epsilon,
      must_recharge=opp_must_recharge[opp_active],
      weather=weather_state[0],
      field=field_state[0],
      my_protean_locked=opp_protean_locked,
      opp_protean_locked=own_protean_locked,
      opp_disguise_busted=own_disguise_busted,
      my_flash_fire=opp_flash_fire,
      can_switch=bind_switch_free(
        opp_bind,
        consumed_item_view(opp, opp_active, opp_item_consumed),
        false,
        if opp_active < opp_protean_locked.length() {
          opp_protean_locked[opp_active]
        } else {
          ""
        },
      ),
      choice_lock=effective_choice_lock(
        opp[opp_active].item,
        slot_flag(opp_item_consumed, opp_active),
        opp_choice,
      ),
      two_turn_lock=opp_two_buf[0],
      def_reflect=screen_buf[0],
      def_light=screen_buf[1],
      def_aurora=screen_buf[2],
      mega_used=opp_mega_used,
      hp_live~,
      extra_live~,
      foe_hps=own_hps,
    )
    let a_own = match a_own_raw {
      Some(a) =>
        Some(
          mc_attach_pivot(
            a,
            own_active,
            own,
            own_hps,
            bind_switch_free(
              own_bind,
              consumed_item_view(own, own_active, own_item_consumed),
              false,
              if own_active < own_protean_locked.length() {
                own_protean_locked[own_active]
              } else {
                ""
              },
            ),
          ),
        )
      None => None
    }
    let a_opp = match a_opp_raw {
      Some(a) =>
        Some(
          mc_attach_pivot(
            a,
            opp_active,
            opp,
            opp_hps,
            bind_switch_free(
              opp_bind,
              consumed_item_view(opp, opp_active, opp_item_consumed),
              false,
              if opp_active < opp_protean_locked.length() {
                opp_protean_locked[opp_active]
              } else {
                ""
              },
            ),
          ),
        )
      None => None
    }
    match (a_own, a_opp) {
      (None, _) => return -1.0
      (_, None) => return 1.0
      (Some(ao_picked), Some(ap_picked)) => {
        // 技の命中・状態・交代より前。外れてもメガは戻さない (DP turn_start_mega)。
        let (ao, own_base_next, own_mega_next, own_mega_now) = mc_apply_mega_action(
          ao_picked,
          own_base,
          own_traced,
          own_protean_locked,
          own_active,
          own_hps,
          own_mega_used,
        )
        let (ap, opp_base_next, opp_mega_next, opp_mega_now) = mc_apply_mega_action(
          ap_picked,
          opp_base,
          opp_traced,
          opp_protean_locked,
          opp_active,
          opp_hps,
          opp_mega_used,
        )
        own_base = own_base_next
        opp_base = opp_base_next
        own_mega_used = own_mega_next
        opp_mega_used = opp_mega_next
        if own_mega_now && own_active < own_megaed.length() {
          own_megaed[own_active] = true
        }
        if opp_mega_now && opp_active < opp_megaed.length() {
          opp_megaed[opp_active] = true
        }
        if own_mega_now || opp_mega_now {
          own = overlay_traced_team(own_base, own_traced, own_megaed)
          opp = overlay_traced_team(opp_base, opp_traced, opp_megaed)
          // しろいハーブ。メガはランクを変えないので、負ランクが残っていない限り no-op。
          apply_held_item_stat_reset_pair(
            own,
            own_active,
            own_hps,
            own_ranks,
            own_item_consumed,
            opp,
            opp_active,
            opp_hps,
            opp_ranks,
            opp_item_consumed,
          )
        }
        let own_switches = match ao {
          TmSwitch(_) => true
          _ => false
        }
        let opp_switches = match ap {
          TmSwitch(_) => true
          _ => false
        }
        // Capture turn-start active indices + recharge flags. Consumed at
        // turn end only for the *start-of-turn* slot (keyed off the captured
        // index, not the post-switch `*_active`) so a mid-turn switch can't
        // clear a freshly-set flag on the switched-in Pokemon. Mirrors
        // `clear_consumed_recharge` in the DP layer.
        let own_start_active = own_active
        let opp_start_active = opp_active
        let own_start_recharging = own_must_recharge[own_start_active]
        let opp_start_recharging = opp_must_recharge[opp_start_active]
        let own_two_start = own_two_buf[0]
        let opp_two_start = opp_two_buf[0]
        // ねこだまし / であいがしら の判定はターン開始時の値を見る。更新はターン末 (Step 4 の前)。
        let own_fresh_at_turn = own_fresh
        let opp_fresh_at_turn = opp_fresh
        // Step 1: resolve status-phase attempts for move attempts (switches are
        // always successful and bypass sleep / paralyze). Recharge short-
        // circuits UseMove to `acts=false` regardless of status.
        let mut own_attempt_acts = true
        let mut opp_attempt_acts = true
        let mut own_missed = false
        let mut opp_missed = false
        let mut own_connected = false
        let mut opp_connected = false
        let mut own_sub_hit = false
        let mut opp_sub_hit = false
        // 強制交代で場を離れた側は、まだ出していない技を出さない。
        let mut own_phazed = false
        let mut opp_phazed = false
        // ひるみ (追加効果) のターン内フラグ。先攻の技の命中で後攻側に立つ (DP の `*_flinched` と同じ)。
        let mut own_flinch = false
        let mut opp_flinch = false
        // こおり: 両者が技を出し、こちらが凍っている / 相手の技が凍らせうるとき、解凍抽選と命中を
        // 行動時点 (Step 3) で振る (DP `freeze_roll_deferred` と同じ規則)。ここでは仮の値を置く。
        let own_thaws = match ao {
          TmUseMove(mi) | TmSelfSwitch(mi, _) => mc_move_thaws_user(consumed_item_view(own, own_active, own_item_consumed), own[own_active].moves[mi])
          _ => false
        }
        let opp_thaws = match ap {
          TmUseMove(mi) | TmSelfSwitch(mi, _) => mc_move_thaws_user(consumed_item_view(opp, opp_active, opp_item_consumed), opp[opp_active].moves[mi])
          _ => false
        }
        let own_pending_on = match (ao, ap) {
          (TmUseMove(mi) | TmSelfSwitch(mi, _), TmUseMove(mj) | TmSelfSwitch(mj, _)) =>
            mc_freeze_deferred(
              own_status[own_active],
              own_start_recharging,
              own_thaws,
              move_can_freeze(opp[opp_active].moves[mj]),
            ) ||
            mc_flinch_deferred(
              own_start_recharging,
              flinch_chance_vs_choice(
                opp[opp_active].moves[mj],
                opp_fresh_at_turn,
                Some(own[own_active].moves[mi]),
                foe_ability=own[own_active].ability,
                foe_hp=own_hps[own_active],
                foe_max_hp=combatant_max_hp(consumed_item_view(own, own_active, own_item_consumed)),
              ),
            ) ||
            (own_confusion > 0 && !own_start_recharging) ||
            mc_confusion_can_land(
              opp[opp_active].moves[mj],
              consumed_item_view(opp, opp_active, opp_item_consumed),
              consumed_item_view(own, own_active, own_item_consumed),
              field_state[0],
              own_protean_locked[own_active],
            ) ||
            mc_attract_pending(
              own_attract,
              own_hps[own_active],
              opp_hps[opp_active],
              own_start_recharging,
              opp[opp_active].moves[mj],
              consumed_item_view(opp, opp_active, opp_item_consumed),
              consumed_item_view(own, own_active, own_item_consumed),
            )
          _ => false
        }
        let opp_pending_on = match (ao, ap) {
          (TmUseMove(mi) | TmSelfSwitch(mi, _), TmUseMove(mj) | TmSelfSwitch(mj, _)) =>
            mc_freeze_deferred(
              opp_status[opp_active],
              opp_start_recharging,
              opp_thaws,
              move_can_freeze(own[own_active].moves[mi]),
            ) ||
            mc_flinch_deferred(
              opp_start_recharging,
              flinch_chance_vs_choice(
                own[own_active].moves[mi],
                own_fresh_at_turn,
                Some(opp[opp_active].moves[mj]),
                foe_ability=opp[opp_active].ability,
                foe_hp=opp_hps[opp_active],
                foe_max_hp=combatant_max_hp(consumed_item_view(opp, opp_active, opp_item_consumed)),
              ),
            ) ||
            (opp_confusion > 0 && !opp_start_recharging) ||
            mc_confusion_can_land(
              own[own_active].moves[mi],
              consumed_item_view(own, own_active, own_item_consumed),
              consumed_item_view(opp, opp_active, opp_item_consumed),
              field_state[0],
              opp_protean_locked[opp_active],
            ) ||
            mc_attract_pending(
              opp_attract,
              opp_hps[opp_active],
              own_hps[own_active],
              opp_start_recharging,
              own[own_active].moves[mi],
              consumed_item_view(own, own_active, own_item_consumed),
              consumed_item_view(opp, opp_active, opp_item_consumed),
            )
          _ => false
        }
        let mut own_pending_acc = 100
        let mut opp_pending_acc = 100
        // Switches resolve before moves. Accuracy and immunity see the
        // Pokémon that will be hit, not the one that is switching out.
        let opp_acc_slot = match ap {
          TmSwitch(j) => j
          _ => opp_active
        }
        let own_acc_slot = match ao {
          TmSwitch(i) => i
          _ => own_active
        }
        match ao {
          TmUseMove(mi) | TmSelfSwitch(mi, _) =>
            if own_start_recharging {
              own_attempt_acts = false
            } else if own_pending_on {
              own_pending_acc = mc_attempt_accuracy(
                consumed_item_view(own, own_active, own_item_consumed),
                own[own_active].moves[mi],
                preview_traced_combatant(
                  opp[opp_acc_slot], opp_switches, own[own_active].ability,
                ),
                weather_state[0],
                defender_protean=opp_protean_locked[opp_acc_slot],
                field=field_state[0],
                two_turn_lock=own_two_buf[0],
                move_index=mi,
                attacker_ranks=own_ranks,
                defender_ranks=if opp_switches { zero_ranks7() } else { opp_ranks },
              )
            } else if own_confusion > 0 {
              let (st, acts, missed, next, self_hit) = mc_resolve_confused(
                rng,
                own_status[own_active],
                mc_attempt_accuracy(
                  consumed_item_view(own, own_active, own_item_consumed),
                  own[own_active].moves[mi],
                  preview_traced_combatant(
                    opp[opp_acc_slot], opp_switches, own[own_active].ability,
                  ),
                  weather_state[0],
                  defender_protean=opp_protean_locked[opp_acc_slot],
                  field=field_state[0],
                  two_turn_lock=own_two_buf[0],
                  move_index=mi,
                  attacker_ranks=own_ranks,
                  defender_ranks=if opp_switches { zero_ranks7() } else { opp_ranks },
                ),
                own_thaws,
                own_confusion,
              )
              own_status[own_active] = st
              own_confusion = next
              own_attempt_acts = acts
              own_missed = missed
              if self_hit {
                mc_apply_confusion_self_hit(
                  own_hps, own_active, consumed_item_view(own, own_active, own_item_consumed), own_ranks, st,
                  weather_state[0], field_state[0], own_item_consumed,
                )
              }
            } else {
              let (st, acts, missed) = mc_resolve_attempt(
                own_status[own_active],
                mc_attempt_accuracy(
                  consumed_item_view(own, own_active, own_item_consumed),
                  own[own_active].moves[mi],
                  preview_traced_combatant(
                    opp[opp_acc_slot], opp_switches, own[own_active].ability,
                  ),
                  weather_state[0],
                  defender_protean=opp_protean_locked[opp_acc_slot],
                  field=field_state[0],
                  two_turn_lock=own_two_buf[0],
                  move_index=mi,
                  attacker_ranks=own_ranks,
                  defender_ranks=if opp_switches { zero_ranks7() } else { opp_ranks },
                ),
                rng,
                thaws_user=own_thaws,
              )
              own_status[own_active] = st
              own_attempt_acts = acts
              own_missed = missed
            }
          _ => ()
        }
        match ap {
          TmUseMove(mi) | TmSelfSwitch(mi, _) =>
            if opp_start_recharging {
              opp_attempt_acts = false
            } else if opp_pending_on {
              opp_pending_acc = mc_attempt_accuracy(
                consumed_item_view(opp, opp_active, opp_item_consumed),
                opp[opp_active].moves[mi],
                preview_traced_combatant(
                  own[own_acc_slot], own_switches, opp[opp_active].ability,
                ),
                weather_state[0],
                defender_protean=own_protean_locked[own_acc_slot],
                field=field_state[0],
                two_turn_lock=opp_two_buf[0],
                move_index=mi,
                attacker_ranks=opp_ranks,
                defender_ranks=if own_switches { zero_ranks7() } else { own_ranks },
              )
            } else if opp_confusion > 0 {
              let (st, acts, missed, next, self_hit) = mc_resolve_confused(
                rng,
                opp_status[opp_active],
                mc_attempt_accuracy(
                  consumed_item_view(opp, opp_active, opp_item_consumed),
                  opp[opp_active].moves[mi],
                  preview_traced_combatant(
                    own[own_acc_slot], own_switches, opp[opp_active].ability,
                  ),
                  weather_state[0],
                  defender_protean=own_protean_locked[own_acc_slot],
                  field=field_state[0],
                  two_turn_lock=opp_two_buf[0],
                  move_index=mi,
                  attacker_ranks=opp_ranks,
                  defender_ranks=if own_switches { zero_ranks7() } else { own_ranks },
                ),
                opp_thaws,
                opp_confusion,
              )
              opp_status[opp_active] = st
              opp_confusion = next
              opp_attempt_acts = acts
              opp_missed = missed
              if self_hit {
                mc_apply_confusion_self_hit(
                  opp_hps, opp_active, consumed_item_view(opp, opp_active, opp_item_consumed), opp_ranks, st,
                  weather_state[0], field_state[0], opp_item_consumed,
                )
              }
            } else {
              let (st, acts, missed) = mc_resolve_attempt(
                opp_status[opp_active],
                mc_attempt_accuracy(
                  consumed_item_view(opp, opp_active, opp_item_consumed),
                  opp[opp_active].moves[mi],
                  preview_traced_combatant(
                    own[own_acc_slot], own_switches, opp[opp_active].ability,
                  ),
                  weather_state[0],
                  defender_protean=own_protean_locked[own_acc_slot],
                  field=field_state[0],
                  two_turn_lock=opp_two_buf[0],
                  move_index=mi,
                  attacker_ranks=opp_ranks,
                  defender_ranks=if own_switches { zero_ranks7() } else { own_ranks },
                ),
                rng,
                thaws_user=opp_thaws,
              )
              opp_status[opp_active] = st
              opp_attempt_acts = acts
              opp_missed = missed
            }
          _ => ()
        }
        // Step 2: apply switches. Reset toxic counter on the switched-out
        // slot. (Switches are never chosen while must_recharge is set, so
        // there is no recharge flag to clear here.) Stage 13: LeechSeed は
        // switched-out slot で剥がれる (mainline: ordinary switch で seed が
        // 消える)。Wish はスロットに残るため触らない (= 受け手は交代後の
        // Pokemon、DP 側 SwitchingGame の Switch arm と同じ semantics)。
        match ao {
          TmSwitch(i) => {
            // 再生力: 出ていく slot。DP の Switch arm と同じく active 更新前。
            // 特性は書き戻し後の raw。HP はメガでも変わらない。
            // ひんしの死に出しは helper が HP<=0 で不発にする。
            apply_regenerator_on_switch_out(
              own[own_active].ability,
              own_hps,
              own_active,
              combatant_max_hp(consumed_item_view(own, own_active, own_item_consumed)),
            )
            own_status[own_active] = reset_toxic_counter_on_switch(
              own_status[own_active],
            )
            if own_active < own_leech_seeded.length() {
              own_leech_seeded[own_active] = false
            }
            // Stage 7: switch-out で出ていくスロットの Protean ロックを解除
            // (DP 側 transition_with_cache / partial_act_outcomes の Switch arm と
            // 同 semantics)。leech_seeded と同じ index・同じタイミング。
            if own_active < own_protean_locked.length() {
              own_protean_locked[own_active] = ""
            }
            clear_traced_slot(own_traced, own_active)
            clear_flash_fire_slot(own_flash_fire, own_active)
            clear_crit_boost_slot(own_crit_boost, own_active)
            own_confusion = 0
            own_attract = 0
            opp_attract = 0
            own_bind = 0
            opp_bind = 0
            own_perish = 0
            own_sub_arr[0] = 0
            own_prot[0] = 0
            own_prot[1] = 0
            own_two_buf[0] = -1
            own_active = i
            reset_ranks(own_ranks)
          }
          _ => ()
        }
        match ap {
          TmSwitch(i) => {
            apply_regenerator_on_switch_out(
              opp[opp_active].ability,
              opp_hps,
              opp_active,
              combatant_max_hp(consumed_item_view(opp, opp_active, opp_item_consumed)),
            )
            opp_status[opp_active] = reset_toxic_counter_on_switch(
              opp_status[opp_active],
            )
            if opp_active < opp_leech_seeded.length() {
              opp_leech_seeded[opp_active] = false
            }
            if opp_active < opp_protean_locked.length() {
              opp_protean_locked[opp_active] = ""
            }
            clear_traced_slot(opp_traced, opp_active)
            clear_flash_fire_slot(opp_flash_fire, opp_active)
            clear_crit_boost_slot(opp_crit_boost, opp_active)
            opp_confusion = 0
            own_attract = 0
            opp_attract = 0
            own_bind = 0
            opp_bind = 0
            opp_perish = 0
            opp_sub_arr[0] = 0
            opp_prot[0] = 0
            opp_prot[1] = 0
            opp_two_buf[0] = -1
            opp_active = i
            reset_ranks(opp_ranks)
          }
          _ => ()
        }
        let before_own_sw = stage_snapshot(herb_live, own_ranks)
        let before_opp_sw = stage_snapshot(herb_live, opp_ranks)
        // 設置はランクリセットの後、いかくの前。層が 0 なら HP もフラグも変わらない。
        let mut own_entry_ko = false
        let mut opp_entry_ko = false
        if own_switches {
          own_entry_ko = mc_entry_hazards(
            hazard_buf, true, own, own_active, own_hps, own_status, own_ranks,
            weather_state[0],
          )
        }
        if opp_switches {
          opp_entry_ko = mc_entry_hazards(
            hazard_buf, false, opp, opp_active, opp_hps, opp_status, opp_ranks,
            weather_state[0],
          )
        }
        // 登場時いかく: 双方の switch 解決 (active 更新 + rank reset) が済んだ
        // 後に entrant ごとに 1 回ずつ適用する。両者同時 switch でも相手側の
        // reset が先に完了しているため、いかくの -1 が reset で消されない (DP
        // transition_with_cache の (Switch,Switch) arm と同順序)。switch-vs-move
        // では Step 3 の move 解決より前 = 交代→いかく→技 の本家順序 (直後の
        // 物理技は A-1 の rank で計算される)。死に出し (KO 後に
        // greedy_team_action が返す forced TmSwitch) も上と同じ TmSwitch arm を
        // 通るので追加配線は不要。特性は書き戻し後の raw
        // （メガ後特性。メガではいかくを再発動しない）。
        // 設置でひんしになった側はいかくを撃たない。両方生きているときは従来の分岐。
        if own_switches && opp_switches {
          if !own_entry_ko && !opp_entry_ko {
            match resolve_trace_entries(
              own_base, own_active, own_megaed, own_status, own_ranks, own_traced,
              opp_base, opp_active, opp_megaed, opp_status, opp_ranks, opp_traced,
            ) {
              None => {
                apply_intimidate_on_entry(
                  own[own_active].ability,
                  opp[opp_active].ability,
                  opp_ranks,
                  own_ranks,
                  target_type1=opp[opp_active].pokemon.type1,
                  target_type2=opp[opp_active].pokemon.type2,
                  target_sub=opp_sub_arr[0],
                )
                apply_intimidate_on_entry(
                  opp[opp_active].ability,
                  own[own_active].ability,
                  own_ranks,
                  opp_ranks,
                  target_type1=own[own_active].pokemon.type1,
                  target_type2=own[own_active].pokemon.type2,
                  target_sub=own_sub_arr[0],
                )
              }
              Some(snaps) => {
                let snap = if snaps.length() >= 2 && rng.boolean() {
                  snaps[1]
                } else {
                  snaps[0]
                }
                install_trace_snap(snap, own_ranks, opp_ranks, own_traced, opp_traced)
              }
            }
          } else {
            if !own_entry_ko {
              apply_intimidate_on_entry(
                own[own_active].ability,
                opp[opp_active].ability,
                opp_ranks,
                own_ranks,
                target_type1=opp[opp_active].pokemon.type1,
                target_type2=opp[opp_active].pokemon.type2,
                target_sub=opp_sub_arr[0],
              )
              apply_trace_after_switch(
                own_base, own_active, own_megaed, own_traced, own_ranks,
                opp_base, opp_active, opp_megaed, opp_traced, opp_ranks,
              )
            }
            if !opp_entry_ko {
              apply_intimidate_on_entry(
                opp[opp_active].ability,
                own[own_active].ability,
                own_ranks,
                opp_ranks,
                target_type1=own[own_active].pokemon.type1,
                target_type2=own[own_active].pokemon.type2,
                target_sub=own_sub_arr[0],
              )
              apply_trace_after_switch(
                opp_base, opp_active, opp_megaed, opp_traced, opp_ranks,
                own_base, own_active, own_megaed, own_traced, own_ranks,
              )
            }
          }
        } else {
          if own_switches && !own_entry_ko {
            apply_intimidate_on_entry(
              own[own_active].ability,
              opp[opp_active].ability,
              opp_ranks,
              own_ranks,
              target_type1=opp[opp_active].pokemon.type1,
              target_type2=opp[opp_active].pokemon.type2,
              target_sub=opp_sub_arr[0],
            )
            apply_trace_after_switch(
              own_base, own_active, own_megaed, own_traced, own_ranks,
              opp_base, opp_active, opp_megaed, opp_traced, opp_ranks,
            )
          }
          if opp_switches && !opp_entry_ko {
            apply_intimidate_on_entry(
              opp[opp_active].ability,
              own[own_active].ability,
              own_ranks,
              opp_ranks,
              target_type1=own[own_active].pokemon.type1,
              target_type2=own[own_active].pokemon.type2,
              target_sub=own_sub_arr[0],
            )
            apply_trace_after_switch(
              opp_base, opp_active, opp_megaed, opp_traced, opp_ranks,
              own_base, own_active, own_megaed, own_traced, own_ranks,
            )
          }
        }
        own = overlay_traced_team(own_base, own_traced, own_megaed)
        opp = overlay_traced_team(opp_base, opp_traced, opp_megaed)
        // しろいハーブ: 登場時いかく (双方の switch 解決後) の直後に両 active を判定する。
        // 技 (Step 3) より前なので、いかく で下がったランクはこのターンの技に効く前に解除される。
        settle_pair_herbs(
          herb_live, before_own_sw, before_opp_sw,
          own, own_active, own_hps, own_ranks, own_item_consumed,
          opp, opp_active, opp_hps, opp_ranks, opp_item_consumed,
        )
        // Step 3: resolve moves honouring paralysis speed halving and skips.
        turn_void[0] = false
        turn_void[1] = false
        if !own_switches && !opp_switches {
          let mi_own = match ao {
            TmUseMove(i) | TmSelfSwitch(i, _) => i
            _ => -1
          }
          let mi_opp = match ap {
            TmUseMove(i) | TmSelfSwitch(i, _) => i
            _ => -1
          }
          let mv_own = own[own_active].moves[mi_own]
          let mv_opp = opp[opp_active].moves[mi_opp]
          let staged_spe_own = effective_speed(
            combatant_speed(consumed_item_view(own, own_active, own_item_consumed)),
            own_ranks[4],
          )
          let staged_spe_opp = effective_speed(
            combatant_speed(consumed_item_view(opp, opp_active, opp_item_consumed)),
            opp_ranks[4],
          )
          // ランク → スカーフ → まひ。スカーフ以外は staged そのもの。
          let base_spe_own = speed_after_choice_scarf(
            staged_spe_own,
            own[own_active].item,
            slot_flag(own_item_consumed, own_active),
          )
          let base_spe_opp = speed_after_choice_scarf(
            staged_spe_opp,
            opp[opp_active].item,
            slot_flag(opp_item_consumed, opp_active),
          )
          let eff_spe_own = if is_paralyzed(own_status[own_active]) {
            base_spe_own / 2
          } else {
            base_spe_own
          }
          let eff_spe_opp = if is_paralyzed(opp_status[opp_active]) {
            base_spe_opp / 2
          } else {
            base_spe_opp
          }
          let s = turn_order_sign(
            consumed_item_view(own, own_active, own_item_consumed),
            effective_priority(
              own[own_active].ability,
              mv_own,
              own_hps[own_active],
              combatant_max_hp(consumed_item_view(own, own_active, own_item_consumed)),
            ),
            eff_spe_own,
            consumed_item_view(opp, opp_active, opp_item_consumed),
            effective_priority(
              opp[opp_active].ability,
              mv_opp,
              opp_hps[opp_active],
              combatant_max_hp(consumed_item_view(opp, opp_active, opp_item_consumed)),
            ),
            eff_spe_opp,
          )
          let own_first = if s > 0 {
            true
          } else if s < 0 {
            false
          } else {
            rng.boolean()
          }
          // Pre-first-leg statuses. Captured so the second leg can detect a
          // mid-turn sleep (Spore/Hypnosis) that locks the target out and read
          // the post-first-leg burn (Will-O-Wisp halving physical damage).
          let own_pre_status = own_status[own_active]
          let opp_pre_status = opp_status[opp_active]
          if own_first {
            // こおり / ひるみ: 先攻 (own) の遅らせた試行は行動時点 (ここ) で振る。先攻はひるまない。
            if own_pending_on {
              if mc_attract_live(own_attract, own_hps[own_active], opp_hps[opp_active]) &&
                !own_flinch {
                let (st, acts, missed, next, self_hit) = mc_resolve_attracted(
                  rng, own_status[own_active], own_pending_acc, own_thaws, own_confusion,
                )
                own_status[own_active] = st
                own_confusion = next
                own_attempt_acts = acts
                own_missed = missed
                if self_hit {
                  mc_apply_confusion_self_hit(
                    own_hps, own_active, consumed_item_view(own, own_active, own_item_consumed), own_ranks, st,
                    weather_state[0], field_state[0], own_item_consumed,
                  )
                }
              } else if own_confusion > 0 && !own_flinch {
                let (st, acts, missed, next, self_hit) = mc_resolve_confused(
                  rng, own_status[own_active], own_pending_acc, own_thaws, own_confusion,
                )
                own_status[own_active] = st
                own_confusion = next
                own_attempt_acts = acts
                own_missed = missed
                if self_hit {
                  mc_apply_confusion_self_hit(
                    own_hps, own_active, consumed_item_view(own, own_active, own_item_consumed), own_ranks, st,
                    weather_state[0], field_state[0], own_item_consumed,
                  )
                }
              } else {
                let (st, acts, missed, _) = mc_resolve_pending_attempt(
                  rng,
                  own_status[own_active],
                  own_pending_acc,
                  own_thaws,
                  own_flinch,
                )
                own_status[own_active] = st
                own_attempt_acts = acts
                own_missed = missed
              }
            }
            let mut opp_blocked_mid_turn = false
            // Stage H: Psychic Terrain priority block — own の priority>0 技は
            // grounded な opp に対し無効化 (DP resolve 側 Stage G-3 と一致)。
            // 無効な変化技は命中分岐を作らず、Protean だけ残して効果を付けない。
            if own_attempt_acts &&
              !fake_out_fails(mv_own, own_fresh_at_turn) &&
              !first_impression_fails(mv_own, own_fresh_at_turn) &&
              mc_status_fail_before_hit(
                mv_own,
                Some(mv_opp),
                consumed_item_view(own, own_active, own_item_consumed),
                own_hps[own_active],
                consumed_item_view(opp, opp_active, opp_item_consumed),
                opp_hps[opp_active],
                field_state[0],
                weather_state[0],
                opp_protean_locked[opp_active],
              ) {
              record_protean_lock(
                own_protean_locked,
                own_active,
                consumed_item_view(own, own_active, own_item_consumed),
                mv_own,
                weather_state[0],
              )
            } else if own_attempt_acts &&
              !fake_out_fails(mv_own, own_fresh_at_turn) &&
              !first_impression_fails(mv_own, own_fresh_at_turn) &&
              !mc_attack_negated(
                mv_own,
                Some(mv_opp),
                consumed_item_view(own, own_active, own_item_consumed),
                own_hps[own_active],
                consumed_item_view(opp, opp_active, opp_item_consumed),
                opp_hps[opp_active],
                field_state[0],
                opp_protean_locked[opp_active],
              ) {
              let before = opp_hps[opp_active]
              let opp_intact = disguise_intact_mc(
                opp,
                opp_active,
                opp_disguise_busted,
                attacker_ability=own[own_active].ability,
              )
              let res_sub_blocks = opp_sub_arr[0] > 0 && substitute_blocks_hit(opp_sub_arr[0], own[own_active].ability, mv_own)
              let (res_hp, res_eff, res_bust, res_immune) = team_perform_attack(
                consumed_item_view(own, own_active, own_item_consumed),
                consumed_item_view(opp, opp_active, opp_item_consumed),
                before,
                mv_own,
                rng,
                own_ranks,
                opp_ranks,
                atk_burn=is_burned(own_pre_status),
                weather=weather_state[0],
                field=field_state[0],
                atk_protean_locked=own_protean_locked[own_active],
                def_protean_locked=opp_protean_locked[opp_active],
                def_disguise_intact=opp_intact,
                atk_flash_fire=flash_fire_lit(own_flash_fire, own_active),
                track_two_turn=true,
                two_turn_lock=own_two_buf[0],
                move_index=mi_own,
                defender_charged=charged_vanish_name(opp, opp_active, opp_two_buf[0]),
                lock_out=own_two_buf,
                defender_guard=opp_prot[1],
                protect_io=own_prot,
                contact_hps=own_hps,
                contact_status=own_status,
                contact_slot=own_active,
                attacker_is_own=true,
                screen_io=screen_buf,
                hazard_io=hazard_buf,
                atk_crit_boost=crit_boost_at(own_crit_boost, own_active),
                def_poisoned=is_poisoned_at(opp_status, opp_active),
                attacker_hp=own_hps[own_active],
                hp_live~,
                extra_live~,
                atk_hp_io=own_hps,
                atk_slot=own_active,
                atk_sub_io=own_sub_arr,
                def_sub_io=opp_sub_arr,
              )
              opp_hps[opp_active] = res_hp
              knock_off_mc_after_hit(mv_own, before, res_hp, own_hps[own_active], own[own_active].ability, consumed_item_view(opp, opp_active, opp_item_consumed), opp_item_consumed, opp_active)
              item_transfer_mc_after_hit(
                mv_own, item_transfer_mc_landed(mv_own, before, res_hp, res_immune), true,
                own_base, own, own_item_consumed, own_active, own_hps[own_active],
                own[own_active].ability, opp_base, opp, opp_item_consumed, opp_active,
                res_hp, false, turn_void,
              )
              own_sub_hit = res_sub_blocks
              own_connected = !res_immune &&
                mc_parting_shot_keeps_switch(
                  mv_own, opp_ranks, opp, opp_active, opp_megaed, own, own_active,
                  own_megaed,
                )
              if !res_immune && clears_user_hazards(mv_own.name) {
                own_bind = 0
                if own_active < own_leech_seeded.length() {
                  own_leech_seeded[own_active] = false
                }
              }
              mc_thaw_on_fire_hit(opp_status, opp_active, mv_own, weather_state[0], own[own_active].ability, !res_immune && !res_bust && res_hp < before)
              if res_bust && opp_active < opp_disguise_busted.length() {
                opp_disguise_busted[opp_active] = true
              }
              if res_immune {
                mc_apply_crash(own_hps, own_active, consumed_item_view(own, own_active, own_item_consumed), mv_own)
              }
              team_apply_post_hit(
                own_hps, own_active, own_ranks, own_must_recharge, own_status, own_wish_turns,
                own, opp_hps, opp_active, opp_ranks, opp_leech_seeded, opp, opp_megaed,
                weather_state, weather_turns_state, field_state, field_turns_state,
                mv_own, res_eff, immune=res_immune, hp_lost=before - res_hp,
                defender_flash_fire=opp_flash_fire,
                defender_status=opp_status,
                herb_live~,
                attacker_consumed=own_item_consumed,
                defender_consumed=opp_item_consumed,
                extra_live~,
                rng=Some(rng),
                attacker_locked=own_protean_locked,
              )
              apply_held_item_stat_reset_pair(
                own, own_active, own_hps, own_ranks, own_item_consumed,
                opp, opp_active, opp_hps, opp_ranks, opp_item_consumed,
              )
              record_protean_lock(
                own_protean_locked,
                own_active,
                consumed_item_view(own, own_active, own_item_consumed),
                mv_own,
                weather_state[0],
              )
              mc_try_apply_status(
                rng,
                mv_own,
                live_roster(opp, opp_item_consumed),
                opp_hps,
                opp_status,
                opp_active,
                field=field_state[0],
                immune=res_immune,
                weather=weather_state[0],
                hp_lost=before - res_hp,
                attacker_ability=own[own_active].ability,
                defender_protean=opp_protean_locked[opp_active],
              )
              opp_confusion = mc_apply_confusion(
                rng,
                mv_own,
                consumed_item_view(opp, opp_active, opp_item_consumed),
                opp_hps[opp_active],
                opp_confusion,
                field_state[0],
                res_immune,
                before - res_hp,
                own[own_active].ability,
                opp_protean_locked[opp_active],
              )
              let (own_attract_next, opp_attract_next) = mc_apply_attract_effects(
                rng, mv_own,
                consumed_item_view(own, own_active, own_item_consumed), own_hps[own_active], own_attract, own_item_consumed, own_active,
                consumed_item_view(opp, opp_active, opp_item_consumed), opp_hps[opp_active], opp_attract, opp_item_consumed, opp_active,
                res_immune, before - res_hp,
              )
              own_attract = own_attract_next
              opp_attract = opp_attract_next
              opp_bind = mc_apply_bind(
                rng, mv_own, opp_hps[opp_active], opp_bind, res_immune,
              )
              let (own_perish_n, opp_perish_n) = mc_apply_perish(
                mv_own,
                consumed_item_view(own, own_active, own_item_consumed),
                own_hps[own_active],
                own_perish,
                consumed_item_view(opp, opp_active, opp_item_consumed),
                opp_hps[opp_active],
                opp_perish,
                charged_vanish_name(opp, opp_active, opp_two_buf[0]),
              )
              own_perish = own_perish_n
              opp_perish = opp_perish_n
              mc_apply_focus_energy(mv_own, own_crit_boost, own_active)
              mc_thaw_target_after_secondary(opp_status, opp_active, mv_own, !res_immune && !res_bust && res_hp < before)
              if all_ko(own_hps) {
                return -1.0
              }
              if all_ko(opp_hps) {
                return 1.0
              }
              // ひるみ: 先攻 (own) の命中で後攻 (opp) にひるみ抽選 (DP `maybe_apply_flinch_fanout`)。
              if mc_flinch_roll(
                rng,
                mv_own,
                own[own_active].ability,
                consumed_item_view(opp, opp_active, opp_item_consumed),
                before,
                res_hp,
                res_immune,
                user_fresh=own_fresh_at_turn,
              ) {
                opp_flinch = true
              }
              if action_blocked_by_fresh_status(
                  opp_pre_status,
                  opp_status[opp_active],
                ) {
                opp_blocked_mid_turn = true
                // 着弾ターンが眠りの 1 回目の試行 (DP `transition_with_cache` と同じ)。
                opp_status[opp_active] = consume_sleep_attempt_on_block(
                  opp_status[opp_active],
                )
              }
            }
            if own_missed && own_hps[own_active] > 0 {
              if breaks_screens(mv_own.name) {
                mc_clear_defender(screen_buf, true)
              }
              record_protean_lock(
                own_protean_locked,
                own_active,
                consumed_item_view(own, own_active, own_item_consumed),
                mv_own,
                weather_state[0],
              )
              mc_apply_miss_self_loss(
                own_hps,
                own_active,
                own,
                mv_own,
                opp_hps[opp_active] > 0,
              )
              if all_ko(own_hps) {
                return -1.0
              }
            }
            let before_own_piv = stage_snapshot(herb_live, own_ranks)
            let before_opp_piv = stage_snapshot(herb_live, opp_ranks)
            let own_piv = mc_commit_self_switch(
              own_connected, tm_pivot_bench(ao), own_active, own, own_hps, own_status,
              own_ranks, own_leech_seeded, own_protean_locked, own_traced, own_flash_fire,
              own_crit_boost, own_confusion, own_attract, own_bind, own_perish, own_prot,
              own_two_buf, opp_attract, opp_bind, hazard_buf, true, weather_state[0],
              opp, opp_active, opp_ranks, own_base, own_megaed, opp_base, opp_megaed, opp_traced,
              baton=tm_action_is_baton(ao, own, own_active),
              foe_sub=opp_sub_arr[0],
            )
            if own_piv.active != own_active {
              own_sub_arr[0] = sub_after_pivot(own_sub_arr[0], tm_action_is_baton(ao, own, own_active))
            }
            own_active = own_piv.active
            own_confusion = own_piv.confusion
            own_attract = own_piv.attract
            own_bind = own_piv.bind
            own_perish = own_piv.perish
            opp_attract = own_piv.foe_attract
            opp_bind = own_piv.foe_bind
            own = overlay_traced_team(own_base, own_traced, own_megaed)
            opp = overlay_traced_team(opp_base, opp_traced, opp_megaed)
            settle_pair_herbs(
              herb_live, before_own_piv, before_opp_piv,
              own, own_active, own_hps, own_ranks, own_item_consumed,
              opp, opp_active, opp_hps, opp_ranks, opp_item_consumed,
            )
            let opp_fs_before = opp_active
            let before_own_fs = stage_snapshot(herb_live, own_ranks)
            let before_opp_fs = stage_snapshot(herb_live, opp_ranks)
            let opp_fs = mc_try_forced_switch(
              own_connected && !own_sub_hit, mv_own, opp_prot[1], own[own_active].ability, rng,
              weather_state[0], opp_active, opp, opp_hps, opp_status, opp_ranks,
              opp_leech_seeded, opp_protean_locked, opp_traced, opp_flash_fire,
              opp_crit_boost, opp_confusion, opp_attract, opp_bind, opp_perish,
              opp_prot, opp_two_buf, own_attract, own_bind, hazard_buf, false, own,
              own_active, own_ranks, opp_base, opp_megaed, own_base, own_megaed,
              own_traced,
            )
            if opp_fs.active != opp_active {
              opp_sub_arr[0] = 0
            }
            opp_active = opp_fs.active
            opp_confusion = opp_fs.confusion
            opp_attract = opp_fs.attract
            opp_bind = opp_fs.bind
            opp_perish = opp_fs.perish
            own_attract = opp_fs.foe_attract
            own_bind = opp_fs.foe_bind
            if opp_active != opp_fs_before {
              opp_phazed = true
            }
            own = overlay_traced_team(own_base, own_traced, own_megaed)
            opp = overlay_traced_team(opp_base, opp_traced, opp_megaed)
            settle_pair_herbs(
              herb_live, before_own_fs, before_opp_fs,
              own, own_active, own_hps, own_ranks, own_item_consumed,
              opp, opp_active, opp_hps, opp_ranks, opp_item_consumed,
            )
            if all_ko(own_hps) {
              return -1.0
            }
            if all_ko(opp_hps) {
              return 1.0
            }
            // こおり: 後攻 (opp) の遅らせた試行は先攻の技の結果を見てから振る。
            if !opp_phazed && opp_pending_on && opp_hps[opp_active] > 0 && own_hps[own_active] > 0 {
              if mc_attract_live(opp_attract, opp_hps[opp_active], own_hps[own_active]) &&
                !opp_flinch {
                let (st, acts, missed, next, self_hit) = mc_resolve_attracted(
                  rng, opp_status[opp_active], opp_pending_acc, opp_thaws, opp_confusion,
                )
                opp_status[opp_active] = st
                opp_confusion = next
                opp_attempt_acts = acts
                opp_missed = missed
                if self_hit {
                  mc_apply_confusion_self_hit(
                    opp_hps, opp_active, consumed_item_view(opp, opp_active, opp_item_consumed), opp_ranks, st,
                    weather_state[0], field_state[0], opp_item_consumed,
                  )
                }
              } else if opp_confusion > 0 && !opp_flinch {
                let (st, acts, missed, next, self_hit) = mc_resolve_confused(
                  rng, opp_status[opp_active], opp_pending_acc, opp_thaws, opp_confusion,
                )
                opp_status[opp_active] = st
                opp_confusion = next
                opp_attempt_acts = acts
                opp_missed = missed
                if self_hit {
                  mc_apply_confusion_self_hit(
                    opp_hps, opp_active, consumed_item_view(opp, opp_active, opp_item_consumed), opp_ranks, st,
                    weather_state[0], field_state[0], opp_item_consumed,
                  )
                }
              } else {
                let (st, acts, missed, steadfast) = mc_resolve_pending_attempt(
                  rng,
                  opp_status[opp_active],
                  opp_pending_acc,
                  opp_thaws,
                  opp_flinch,
                )
                if steadfast {
                  mc_flinch_and_mirror(
                    herb_live, opp_ranks, opp[opp_active].ability,
                    own, own_active, own_hps, own_ranks, own_item_consumed,
                  )
                }
                opp_status[opp_active] = st
                opp_attempt_acts = acts
                opp_missed = missed
              }
            }
            if !opp_phazed &&
              opp_hps[opp_active] > 0 &&
              own_hps[own_active] > 0 &&
              opp_attempt_acts &&
              !opp_blocked_mid_turn &&
              !fake_out_fails(mv_opp, opp_fresh_at_turn) &&
              !first_impression_fails(mv_opp, opp_fresh_at_turn) &&
              mc_status_fail_before_hit(
                mv_opp,
                Some(mv_own),
                consumed_item_view(opp, opp_active, opp_item_consumed),
                opp_hps[opp_active],
                consumed_item_view(own, own_active, own_item_consumed),
                own_hps[own_active],
                field_state[0],
                weather_state[0],
                own_protean_locked[own_active],
              ) {
              record_protean_lock(
                opp_protean_locked,
                opp_active,
                consumed_item_view(opp, opp_active, opp_item_consumed),
                mv_opp,
                weather_state[0],
              )
            } else if !opp_phazed &&
              opp_hps[opp_active] > 0 &&
              own_hps[own_active] > 0 &&
              opp_attempt_acts &&
              !opp_blocked_mid_turn &&
              !fake_out_fails(mv_opp, opp_fresh_at_turn) &&
              !first_impression_fails(mv_opp, opp_fresh_at_turn) &&
              !mc_attack_negated(
                mv_opp,
                Some(mv_own),
                consumed_item_view(opp, opp_active, opp_item_consumed),
                opp_hps[opp_active],
                consumed_item_view(own, own_active, own_item_consumed),
                own_hps[own_active],
                field_state[0],
                own_protean_locked[own_active],
              ) {
              // Read burn *after* first leg's status fan-out so a fresh burn
              // from own's move halves opp's physical damage this turn.
              let opp_burn_now = is_burned(opp_status[opp_active])
              let before = own_hps[own_active]
              let own_intact = disguise_intact_mc(
                own,
                own_active,
                own_disguise_busted,
                attacker_ability=opp[opp_active].ability,
              )
              let res_sub_blocks = own_sub_arr[0] > 0 && substitute_blocks_hit(own_sub_arr[0], opp[opp_active].ability, mv_opp)
              let (res_hp, res_eff, res_bust, res_immune) = team_perform_attack(
                consumed_item_view(opp, opp_active, opp_item_consumed),
                consumed_item_view(own, own_active, own_item_consumed),
                before,
                mv_opp,
                rng,
                opp_ranks,
                own_ranks,
                atk_burn=opp_burn_now,
                weather=weather_state[0],
                field=field_state[0],
                atk_protean_locked=opp_protean_locked[opp_active],
                def_protean_locked=own_protean_locked[own_active],
                def_disguise_intact=own_intact,
                atk_flash_fire=flash_fire_lit(opp_flash_fire, opp_active),
                track_two_turn=true,
                two_turn_lock=opp_two_buf[0],
                move_index=mi_opp,
                defender_charged=charged_vanish_name(own, own_active, own_two_buf[0]),
                lock_out=opp_two_buf,
                defender_guard=own_prot[1],
                protect_io=opp_prot,
                contact_hps=opp_hps,
                contact_status=opp_status,
                contact_slot=opp_active,
                attacker_is_own=false,
                screen_io=screen_buf,
                hazard_io=hazard_buf,
                atk_crit_boost=crit_boost_at(opp_crit_boost, opp_active),
                def_poisoned=is_poisoned_at(own_status, own_active),
                attacker_hp=opp_hps[opp_active],
                hp_live~,
                extra_live~,
                atk_hp_io=opp_hps,
                atk_slot=opp_active,
                atk_sub_io=opp_sub_arr,
                def_sub_io=own_sub_arr,
              )
              own_hps[own_active] = res_hp
              knock_off_mc_after_hit(mv_opp, before, res_hp, opp_hps[opp_active], opp[opp_active].ability, consumed_item_view(own, own_active, own_item_consumed), own_item_consumed, own_active)
              item_transfer_mc_after_hit(
                mv_opp, item_transfer_mc_landed(mv_opp, before, res_hp, res_immune), false,
                opp_base, opp, opp_item_consumed, opp_active, opp_hps[opp_active],
                opp[opp_active].ability, own_base, own, own_item_consumed, own_active,
                res_hp, true, turn_void,
              )
              opp_sub_hit = res_sub_blocks
              opp_connected = !res_immune &&
                mc_parting_shot_keeps_switch(
                  mv_opp, own_ranks, own, own_active, own_megaed, opp, opp_active,
                  opp_megaed,
                )
              if !res_immune && clears_user_hazards(mv_opp.name) {
                opp_bind = 0
                if opp_active < opp_leech_seeded.length() {
                  opp_leech_seeded[opp_active] = false
                }
              }
              mc_thaw_on_fire_hit(own_status, own_active, mv_opp, weather_state[0], opp[opp_active].ability, !res_immune && !res_bust && res_hp < before)
              if res_bust && own_active < own_disguise_busted.length() {
                own_disguise_busted[own_active] = true
              }
              if res_immune {
                mc_apply_crash(opp_hps, opp_active, consumed_item_view(opp, opp_active, opp_item_consumed), mv_opp)
              }
              team_apply_post_hit(
                opp_hps, opp_active, opp_ranks, opp_must_recharge, opp_status, opp_wish_turns,
                opp, own_hps, own_active, own_ranks, own_leech_seeded, own, own_megaed,
                weather_state, weather_turns_state, field_state, field_turns_state,
                mv_opp, res_eff, immune=res_immune, hp_lost=before - res_hp,
                defender_flash_fire=own_flash_fire,
                defender_status=own_status,
                herb_live~,
                attacker_consumed=opp_item_consumed,
                defender_consumed=own_item_consumed,
                extra_live~,
                rng=Some(rng),
                attacker_locked=opp_protean_locked,
              )
              apply_held_item_stat_reset_pair(
                own, own_active, own_hps, own_ranks, own_item_consumed,
                opp, opp_active, opp_hps, opp_ranks, opp_item_consumed,
              )
              record_protean_lock(
                opp_protean_locked,
                opp_active,
                consumed_item_view(opp, opp_active, opp_item_consumed),
                mv_opp,
                weather_state[0],
              )
              mc_try_apply_status(
                rng,
                mv_opp,
                live_roster(own, own_item_consumed),
                own_hps,
                own_status,
                own_active,
                field=field_state[0],
                immune=res_immune,
                weather=weather_state[0],
                hp_lost=before - res_hp,
                attacker_ability=opp[opp_active].ability,
                defender_protean=own_protean_locked[own_active],
              )
              own_confusion = mc_apply_confusion(
                rng,
                mv_opp,
                consumed_item_view(own, own_active, own_item_consumed),
                own_hps[own_active],
                own_confusion,
                field_state[0],
                res_immune,
                before - res_hp,
                opp[opp_active].ability,
                own_protean_locked[own_active],
              )
              let (opp_attract_next, own_attract_next) = mc_apply_attract_effects(
                rng, mv_opp,
                consumed_item_view(opp, opp_active, opp_item_consumed), opp_hps[opp_active], opp_attract, opp_item_consumed, opp_active,
                consumed_item_view(own, own_active, own_item_consumed), own_hps[own_active], own_attract, own_item_consumed, own_active,
                res_immune, before - res_hp,
              )
              opp_attract = opp_attract_next
              own_attract = own_attract_next
              own_bind = mc_apply_bind(
                rng, mv_opp, own_hps[own_active], own_bind, res_immune,
              )
              let (opp_perish_n, own_perish_n) = mc_apply_perish(
                mv_opp,
                consumed_item_view(opp, opp_active, opp_item_consumed),
                opp_hps[opp_active],
                opp_perish,
                consumed_item_view(own, own_active, own_item_consumed),
                own_hps[own_active],
                own_perish,
                charged_vanish_name(own, own_active, own_two_buf[0]),
              )
              opp_perish = opp_perish_n
              own_perish = own_perish_n
              mc_apply_focus_energy(mv_opp, opp_crit_boost, opp_active)
              mc_thaw_target_after_secondary(own_status, own_active, mv_opp, !res_immune && !res_bust && res_hp < before)
              if all_ko(own_hps) {
                return -1.0
              }
              if all_ko(opp_hps) {
                return 1.0
              }
            }
            if !opp_phazed && opp_missed && opp_hps[opp_active] > 0 && !opp_blocked_mid_turn {
              if breaks_screens(mv_opp.name) {
                mc_clear_defender(screen_buf, false)
              }
              record_protean_lock(
                opp_protean_locked,
                opp_active,
                consumed_item_view(opp, opp_active, opp_item_consumed),
                mv_opp,
                weather_state[0],
              )
              mc_apply_miss_self_loss(
                opp_hps,
                opp_active,
                opp,
                mv_opp,
                own_hps[own_active] > 0,
              )
              if all_ko(opp_hps) {
                return 1.0
              }
            }
            let before_own_fs3 = stage_snapshot(herb_live, own_ranks)
            let before_opp_fs3 = stage_snapshot(herb_live, opp_ranks)
            let own_fs2 = mc_try_forced_switch(
              opp_connected && !opp_sub_hit, mv_opp, own_prot[1], opp[opp_active].ability, rng,
              weather_state[0], own_active, own, own_hps, own_status, own_ranks,
              own_leech_seeded, own_protean_locked, own_traced, own_flash_fire,
              own_crit_boost, own_confusion, own_attract, own_bind, own_perish,
              own_prot, own_two_buf, opp_attract, opp_bind, hazard_buf, true, opp,
              opp_active, opp_ranks, own_base, own_megaed, opp_base, opp_megaed,
              opp_traced,
            )
            if own_fs2.active != own_active {
              own_sub_arr[0] = 0
            }
            own_active = own_fs2.active
            own_confusion = own_fs2.confusion
            own_attract = own_fs2.attract
            own_bind = own_fs2.bind
            own_perish = own_fs2.perish
            opp_attract = own_fs2.foe_attract
            opp_bind = own_fs2.foe_bind
            own = overlay_traced_team(own_base, own_traced, own_megaed)
            opp = overlay_traced_team(opp_base, opp_traced, opp_megaed)
            settle_pair_herbs(
              herb_live, before_own_fs3, before_opp_fs3,
              own, own_active, own_hps, own_ranks, own_item_consumed,
              opp, opp_active, opp_hps, opp_ranks, opp_item_consumed,
            )
            if all_ko(own_hps) {
              return -1.0
            }
            if all_ko(opp_hps) {
              return 1.0
            }
          } else {
            // こおり / ひるみ: 先攻 (opp) の遅らせた試行は行動時点 (ここ) で振る。先攻はひるまない。
            if opp_pending_on {
              if mc_attract_live(opp_attract, opp_hps[opp_active], own_hps[own_active]) &&
                !opp_flinch {
                let (st, acts, missed, next, self_hit) = mc_resolve_attracted(
                  rng, opp_status[opp_active], opp_pending_acc, opp_thaws, opp_confusion,
                )
                opp_status[opp_active] = st
                opp_confusion = next
                opp_attempt_acts = acts
                opp_missed = missed
                if self_hit {
                  mc_apply_confusion_self_hit(
                    opp_hps, opp_active, consumed_item_view(opp, opp_active, opp_item_consumed), opp_ranks, st,
                    weather_state[0], field_state[0], opp_item_consumed,
                  )
                }
              } else if opp_confusion > 0 && !opp_flinch {
                let (st, acts, missed, next, self_hit) = mc_resolve_confused(
                  rng, opp_status[opp_active], opp_pending_acc, opp_thaws, opp_confusion,
                )
                opp_status[opp_active] = st
                opp_confusion = next
                opp_attempt_acts = acts
                opp_missed = missed
                if self_hit {
                  mc_apply_confusion_self_hit(
                    opp_hps, opp_active, consumed_item_view(opp, opp_active, opp_item_consumed), opp_ranks, st,
                    weather_state[0], field_state[0], opp_item_consumed,
                  )
                }
              } else {
                let (st, acts, missed, _) = mc_resolve_pending_attempt(
                  rng,
                  opp_status[opp_active],
                  opp_pending_acc,
                  opp_thaws,
                  opp_flinch,
                )
                opp_status[opp_active] = st
                opp_attempt_acts = acts
                opp_missed = missed
              }
            }
            let mut own_blocked_mid_turn = false
            // Stage H: Psychic Terrain priority block — opp の priority>0 技は
            // grounded な own に対し無効化 (DP resolve 側 Stage G-3 と一致)。
            if opp_attempt_acts &&
              !fake_out_fails(mv_opp, opp_fresh_at_turn) &&
              !first_impression_fails(mv_opp, opp_fresh_at_turn) &&
              mc_status_fail_before_hit(
                mv_opp,
                Some(mv_own),
                consumed_item_view(opp, opp_active, opp_item_consumed),
                opp_hps[opp_active],
                consumed_item_view(own, own_active, own_item_consumed),
                own_hps[own_active],
                field_state[0],
                weather_state[0],
                own_protean_locked[own_active],
              ) {
              record_protean_lock(
                opp_protean_locked,
                opp_active,
                consumed_item_view(opp, opp_active, opp_item_consumed),
                mv_opp,
                weather_state[0],
              )
            } else if opp_attempt_acts &&
              !fake_out_fails(mv_opp, opp_fresh_at_turn) &&
              !first_impression_fails(mv_opp, opp_fresh_at_turn) &&
              !mc_attack_negated(
                mv_opp,
                Some(mv_own),
                consumed_item_view(opp, opp_active, opp_item_consumed),
                opp_hps[opp_active],
                consumed_item_view(own, own_active, own_item_consumed),
                own_hps[own_active],
                field_state[0],
                own_protean_locked[own_active],
              ) {
              let before = own_hps[own_active]
              let own_intact = disguise_intact_mc(
                own,
                own_active,
                own_disguise_busted,
                attacker_ability=opp[opp_active].ability,
              )
              let res_sub_blocks = own_sub_arr[0] > 0 && substitute_blocks_hit(own_sub_arr[0], opp[opp_active].ability, mv_opp)
              let (res_hp, res_eff, res_bust, res_immune) = team_perform_attack(
                consumed_item_view(opp, opp_active, opp_item_consumed),
                consumed_item_view(own, own_active, own_item_consumed),
                before,
                mv_opp,
                rng,
                opp_ranks,
                own_ranks,
                atk_burn=is_burned(opp_pre_status),
                weather=weather_state[0],
                field=field_state[0],
                atk_protean_locked=opp_protean_locked[opp_active],
                def_protean_locked=own_protean_locked[own_active],
                def_disguise_intact=own_intact,
                atk_flash_fire=flash_fire_lit(opp_flash_fire, opp_active),
                track_two_turn=true,
                two_turn_lock=opp_two_buf[0],
                move_index=mi_opp,
                defender_charged=charged_vanish_name(own, own_active, own_two_buf[0]),
                lock_out=opp_two_buf,
                defender_guard=own_prot[1],
                protect_io=opp_prot,
                contact_hps=opp_hps,
                contact_status=opp_status,
                contact_slot=opp_active,
                attacker_is_own=false,
                screen_io=screen_buf,
                hazard_io=hazard_buf,
                atk_crit_boost=crit_boost_at(opp_crit_boost, opp_active),
                def_poisoned=is_poisoned_at(own_status, own_active),
                attacker_hp=opp_hps[opp_active],
                hp_live~,
                extra_live~,
                atk_hp_io=opp_hps,
                atk_slot=opp_active,
                atk_sub_io=opp_sub_arr,
                def_sub_io=own_sub_arr,
              )
              own_hps[own_active] = res_hp
              knock_off_mc_after_hit(mv_opp, before, res_hp, opp_hps[opp_active], opp[opp_active].ability, consumed_item_view(own, own_active, own_item_consumed), own_item_consumed, own_active)
              item_transfer_mc_after_hit(
                mv_opp, item_transfer_mc_landed(mv_opp, before, res_hp, res_immune), false,
                opp_base, opp, opp_item_consumed, opp_active, opp_hps[opp_active],
                opp[opp_active].ability, own_base, own, own_item_consumed, own_active,
                res_hp, false, turn_void,
              )
              opp_sub_hit = res_sub_blocks
              opp_connected = !res_immune &&
                mc_parting_shot_keeps_switch(
                  mv_opp, own_ranks, own, own_active, own_megaed, opp, opp_active,
                  opp_megaed,
                )
              if !res_immune && clears_user_hazards(mv_opp.name) {
                opp_bind = 0
                if opp_active < opp_leech_seeded.length() {
                  opp_leech_seeded[opp_active] = false
                }
              }
              mc_thaw_on_fire_hit(own_status, own_active, mv_opp, weather_state[0], opp[opp_active].ability, !res_immune && !res_bust && res_hp < before)
              if res_bust && own_active < own_disguise_busted.length() {
                own_disguise_busted[own_active] = true
              }
              if res_immune {
                mc_apply_crash(opp_hps, opp_active, consumed_item_view(opp, opp_active, opp_item_consumed), mv_opp)
              }
              team_apply_post_hit(
                opp_hps, opp_active, opp_ranks, opp_must_recharge, opp_status, opp_wish_turns,
                opp, own_hps, own_active, own_ranks, own_leech_seeded, own, own_megaed,
                weather_state, weather_turns_state, field_state, field_turns_state,
                mv_opp, res_eff, immune=res_immune, hp_lost=before - res_hp,
                defender_flash_fire=own_flash_fire,
                defender_status=own_status,
                herb_live~,
                attacker_consumed=opp_item_consumed,
                defender_consumed=own_item_consumed,
                extra_live~,
                rng=Some(rng),
                attacker_locked=opp_protean_locked,
              )
              apply_held_item_stat_reset_pair(
                own, own_active, own_hps, own_ranks, own_item_consumed,
                opp, opp_active, opp_hps, opp_ranks, opp_item_consumed,
              )
              record_protean_lock(
                opp_protean_locked,
                opp_active,
                consumed_item_view(opp, opp_active, opp_item_consumed),
                mv_opp,
                weather_state[0],
              )
              mc_try_apply_status(
                rng,
                mv_opp,
                live_roster(own, own_item_consumed),
                own_hps,
                own_status,
                own_active,
                field=field_state[0],
                immune=res_immune,
                weather=weather_state[0],
                hp_lost=before - res_hp,
                attacker_ability=opp[opp_active].ability,
                defender_protean=own_protean_locked[own_active],
              )
              own_confusion = mc_apply_confusion(
                rng,
                mv_opp,
                consumed_item_view(own, own_active, own_item_consumed),
                own_hps[own_active],
                own_confusion,
                field_state[0],
                res_immune,
                before - res_hp,
                opp[opp_active].ability,
                own_protean_locked[own_active],
              )
              let (opp_attract_next, own_attract_next) = mc_apply_attract_effects(
                rng, mv_opp,
                consumed_item_view(opp, opp_active, opp_item_consumed), opp_hps[opp_active], opp_attract, opp_item_consumed, opp_active,
                consumed_item_view(own, own_active, own_item_consumed), own_hps[own_active], own_attract, own_item_consumed, own_active,
                res_immune, before - res_hp,
              )
              opp_attract = opp_attract_next
              own_attract = own_attract_next
              own_bind = mc_apply_bind(
                rng, mv_opp, own_hps[own_active], own_bind, res_immune,
              )
              let (opp_perish_n, own_perish_n) = mc_apply_perish(
                mv_opp,
                consumed_item_view(opp, opp_active, opp_item_consumed),
                opp_hps[opp_active],
                opp_perish,
                consumed_item_view(own, own_active, own_item_consumed),
                own_hps[own_active],
                own_perish,
                charged_vanish_name(own, own_active, own_two_buf[0]),
              )
              opp_perish = opp_perish_n
              own_perish = own_perish_n
              mc_apply_focus_energy(mv_opp, opp_crit_boost, opp_active)
              mc_thaw_target_after_secondary(own_status, own_active, mv_opp, !res_immune && !res_bust && res_hp < before)
              if all_ko(own_hps) {
                return -1.0
              }
              if all_ko(opp_hps) {
                return 1.0
              }
              // ひるみ: 先攻 (opp) の命中で後攻 (own) にひるみ抽選 (DP `maybe_apply_flinch_fanout`)。
              if mc_flinch_roll(
                rng,
                mv_opp,
                opp[opp_active].ability,
                consumed_item_view(own, own_active, own_item_consumed),
                before,
                res_hp,
                res_immune,
                user_fresh=opp_fresh_at_turn,
              ) {
                own_flinch = true
              }
              if action_blocked_by_fresh_status(
                  own_pre_status,
                  own_status[own_active],
                ) {
                own_blocked_mid_turn = true
                // 着弾ターンが眠りの 1 回目の試行 (DP `transition_with_cache` と同じ)。
                own_status[own_active] = consume_sleep_attempt_on_block(
                  own_status[own_active],
                )
              }
            }
            if opp_missed && opp_hps[opp_active] > 0 {
              if breaks_screens(mv_opp.name) {
                mc_clear_defender(screen_buf, false)
              }
              record_protean_lock(
                opp_protean_locked,
                opp_active,
                consumed_item_view(opp, opp_active, opp_item_consumed),
                mv_opp,
                weather_state[0],
              )
              mc_apply_miss_self_loss(
                opp_hps,
                opp_active,
                opp,
                mv_opp,
                own_hps[own_active] > 0,
              )
              if all_ko(opp_hps) {
                return 1.0
              }
            }
            let before_own_piv = stage_snapshot(herb_live, own_ranks)
            let before_opp_piv = stage_snapshot(herb_live, opp_ranks)
            let opp_piv = mc_commit_self_switch(
              opp_connected, tm_pivot_bench(ap), opp_active, opp, opp_hps, opp_status,
              opp_ranks, opp_leech_seeded, opp_protean_locked, opp_traced, opp_flash_fire,
              opp_crit_boost, opp_confusion, opp_attract, opp_bind, opp_perish, opp_prot,
              opp_two_buf, own_attract, own_bind, hazard_buf, false, weather_state[0],
              own, own_active, own_ranks, opp_base, opp_megaed, own_base, own_megaed, own_traced,
              baton=tm_action_is_baton(ap, opp, opp_active),
              foe_sub=own_sub_arr[0],
            )
            if opp_piv.active != opp_active {
              opp_sub_arr[0] = sub_after_pivot(opp_sub_arr[0], tm_action_is_baton(ap, opp, opp_active))
            }
            opp_active = opp_piv.active
            opp_confusion = opp_piv.confusion
            opp_attract = opp_piv.attract
            opp_bind = opp_piv.bind
            opp_perish = opp_piv.perish
            own_attract = opp_piv.foe_attract
            own_bind = opp_piv.foe_bind
            own = overlay_traced_team(own_base, own_traced, own_megaed)
            opp = overlay_traced_team(opp_base, opp_traced, opp_megaed)
            settle_pair_herbs(
              herb_live, before_own_piv, before_opp_piv,
              own, own_active, own_hps, own_ranks, own_item_consumed,
              opp, opp_active, opp_hps, opp_ranks, opp_item_consumed,
            )
            let own_fs_before = own_active
            let before_own_fs2 = stage_snapshot(herb_live, own_ranks)
            let before_opp_fs2 = stage_snapshot(herb_live, opp_ranks)
            let own_fs = mc_try_forced_switch(
              opp_connected && !opp_sub_hit, mv_opp, own_prot[1], opp[opp_active].ability, rng,
              weather_state[0], own_active, own, own_hps, own_status, own_ranks,
              own_leech_seeded, own_protean_locked, own_traced, own_flash_fire,
              own_crit_boost, own_confusion, own_attract, own_bind, own_perish,
              own_prot, own_two_buf, opp_attract, opp_bind, hazard_buf, true, opp,
              opp_active, opp_ranks, own_base, own_megaed, opp_base, opp_megaed,
              opp_traced,
            )
            if own_fs.active != own_active {
              own_sub_arr[0] = 0
            }
            own_active = own_fs.active
            own_confusion = own_fs.confusion
            own_attract = own_fs.attract
            own_bind = own_fs.bind
            own_perish = own_fs.perish
            opp_attract = own_fs.foe_attract
            opp_bind = own_fs.foe_bind
            if own_active != own_fs_before {
              own_phazed = true
            }
            own = overlay_traced_team(own_base, own_traced, own_megaed)
            opp = overlay_traced_team(opp_base, opp_traced, opp_megaed)
            settle_pair_herbs(
              herb_live, before_own_fs2, before_opp_fs2,
              own, own_active, own_hps, own_ranks, own_item_consumed,
              opp, opp_active, opp_hps, opp_ranks, opp_item_consumed,
            )
            if all_ko(own_hps) {
              return -1.0
            }
            if all_ko(opp_hps) {
              return 1.0
            }
            // こおり: 後攻 (own) の遅らせた試行は先攻の技の結果を見てから振る。
            if !own_phazed && own_pending_on && own_hps[own_active] > 0 && opp_hps[opp_active] > 0 {
              if mc_attract_live(own_attract, own_hps[own_active], opp_hps[opp_active]) &&
                !own_flinch {
                let (st, acts, missed, next, self_hit) = mc_resolve_attracted(
                  rng, own_status[own_active], own_pending_acc, own_thaws, own_confusion,
                )
                own_status[own_active] = st
                own_confusion = next
                own_attempt_acts = acts
                own_missed = missed
                if self_hit {
                  mc_apply_confusion_self_hit(
                    own_hps, own_active, consumed_item_view(own, own_active, own_item_consumed), own_ranks, st,
                    weather_state[0], field_state[0], own_item_consumed,
                  )
                }
              } else if own_confusion > 0 && !own_flinch {
                let (st, acts, missed, next, self_hit) = mc_resolve_confused(
                  rng, own_status[own_active], own_pending_acc, own_thaws, own_confusion,
                )
                own_status[own_active] = st
                own_confusion = next
                own_attempt_acts = acts
                own_missed = missed
                if self_hit {
                  mc_apply_confusion_self_hit(
                    own_hps, own_active, consumed_item_view(own, own_active, own_item_consumed), own_ranks, st,
                    weather_state[0], field_state[0], own_item_consumed,
                  )
                }
              } else {
                let (st, acts, missed, steadfast) = mc_resolve_pending_attempt(
                  rng,
                  own_status[own_active],
                  own_pending_acc,
                  own_thaws,
                  own_flinch,
                )
                if steadfast {
                  mc_flinch_and_mirror(
                    herb_live, own_ranks, own[own_active].ability,
                    opp, opp_active, opp_hps, opp_ranks, opp_item_consumed,
                  )
                }
                own_status[own_active] = st
                own_attempt_acts = acts
                own_missed = missed
              }
            }
            if !own_phazed &&
              own_hps[own_active] > 0 &&
              opp_hps[opp_active] > 0 &&
              own_attempt_acts &&
              !own_blocked_mid_turn &&
              !fake_out_fails(mv_own, own_fresh_at_turn) &&
              !first_impression_fails(mv_own, own_fresh_at_turn) &&
              mc_status_fail_before_hit(
                mv_own,
                Some(mv_opp),
                consumed_item_view(own, own_active, own_item_consumed),
                own_hps[own_active],
                consumed_item_view(opp, opp_active, opp_item_consumed),
                opp_hps[opp_active],
                field_state[0],
                weather_state[0],
                opp_protean_locked[opp_active],
              ) {
              record_protean_lock(
                own_protean_locked,
                own_active,
                consumed_item_view(own, own_active, own_item_consumed),
                mv_own,
                weather_state[0],
              )
            } else if !own_phazed &&
              own_hps[own_active] > 0 &&
              opp_hps[opp_active] > 0 &&
              own_attempt_acts &&
              !own_blocked_mid_turn &&
              !fake_out_fails(mv_own, own_fresh_at_turn) &&
              !first_impression_fails(mv_own, own_fresh_at_turn) &&
              !mc_attack_negated(
                mv_own,
                Some(mv_opp),
                consumed_item_view(own, own_active, own_item_consumed),
                own_hps[own_active],
                consumed_item_view(opp, opp_active, opp_item_consumed),
                opp_hps[opp_active],
                field_state[0],
                opp_protean_locked[opp_active],
              ) {
              let own_burn_now = is_burned(own_status[own_active])
              let before = opp_hps[opp_active]
              let opp_intact = disguise_intact_mc(
                opp,
                opp_active,
                opp_disguise_busted,
                attacker_ability=own[own_active].ability,
              )
              let res_sub_blocks = opp_sub_arr[0] > 0 && substitute_blocks_hit(opp_sub_arr[0], own[own_active].ability, mv_own)
              let (res_hp, res_eff, res_bust, res_immune) = team_perform_attack(
                consumed_item_view(own, own_active, own_item_consumed),
                consumed_item_view(opp, opp_active, opp_item_consumed),
                before,
                mv_own,
                rng,
                own_ranks,
                opp_ranks,
                atk_burn=own_burn_now,
                weather=weather_state[0],
                field=field_state[0],
                atk_protean_locked=own_protean_locked[own_active],
                def_protean_locked=opp_protean_locked[opp_active],
                def_disguise_intact=opp_intact,
                atk_flash_fire=flash_fire_lit(own_flash_fire, own_active),
                track_two_turn=true,
                two_turn_lock=own_two_buf[0],
                move_index=mi_own,
                defender_charged=charged_vanish_name(opp, opp_active, opp_two_buf[0]),
                lock_out=own_two_buf,
                defender_guard=opp_prot[1],
                protect_io=own_prot,
                contact_hps=own_hps,
                contact_status=own_status,
                contact_slot=own_active,
                attacker_is_own=true,
                screen_io=screen_buf,
                hazard_io=hazard_buf,
                atk_crit_boost=crit_boost_at(own_crit_boost, own_active),
                def_poisoned=is_poisoned_at(opp_status, opp_active),
                attacker_hp=own_hps[own_active],
                hp_live~,
                extra_live~,
                atk_hp_io=own_hps,
                atk_slot=own_active,
                atk_sub_io=own_sub_arr,
                def_sub_io=opp_sub_arr,
              )
              opp_hps[opp_active] = res_hp
              knock_off_mc_after_hit(mv_own, before, res_hp, own_hps[own_active], own[own_active].ability, consumed_item_view(opp, opp_active, opp_item_consumed), opp_item_consumed, opp_active)
              item_transfer_mc_after_hit(
                mv_own, item_transfer_mc_landed(mv_own, before, res_hp, res_immune), true,
                own_base, own, own_item_consumed, own_active, own_hps[own_active],
                own[own_active].ability, opp_base, opp, opp_item_consumed, opp_active,
                res_hp, true, turn_void,
              )
              own_sub_hit = res_sub_blocks
              own_connected = !res_immune &&
                mc_parting_shot_keeps_switch(
                  mv_own, opp_ranks, opp, opp_active, opp_megaed, own, own_active,
                  own_megaed,
                )
              if !res_immune && clears_user_hazards(mv_own.name) {
                own_bind = 0
                if own_active < own_leech_seeded.length() {
                  own_leech_seeded[own_active] = false
                }
              }
              mc_thaw_on_fire_hit(opp_status, opp_active, mv_own, weather_state[0], own[own_active].ability, !res_immune && !res_bust && res_hp < before)
              if res_bust && opp_active < opp_disguise_busted.length() {
                opp_disguise_busted[opp_active] = true
              }
              if res_immune {
                mc_apply_crash(own_hps, own_active, consumed_item_view(own, own_active, own_item_consumed), mv_own)
              }
              team_apply_post_hit(
                own_hps, own_active, own_ranks, own_must_recharge, own_status, own_wish_turns,
                own, opp_hps, opp_active, opp_ranks, opp_leech_seeded, opp, opp_megaed,
                weather_state, weather_turns_state, field_state, field_turns_state,
                mv_own, res_eff, immune=res_immune, hp_lost=before - res_hp,
                defender_flash_fire=opp_flash_fire,
                defender_status=opp_status,
                herb_live~,
                attacker_consumed=own_item_consumed,
                defender_consumed=opp_item_consumed,
                extra_live~,
                rng=Some(rng),
                attacker_locked=own_protean_locked,
              )
              apply_held_item_stat_reset_pair(
                own, own_active, own_hps, own_ranks, own_item_consumed,
                opp, opp_active, opp_hps, opp_ranks, opp_item_consumed,
              )
              record_protean_lock(
                own_protean_locked,
                own_active,
                consumed_item_view(own, own_active, own_item_consumed),
                mv_own,
                weather_state[0],
              )
              mc_try_apply_status(
                rng,
                mv_own,
                live_roster(opp, opp_item_consumed),
                opp_hps,
                opp_status,
                opp_active,
                field=field_state[0],
                immune=res_immune,
                weather=weather_state[0],
                hp_lost=before - res_hp,
                attacker_ability=own[own_active].ability,
                defender_protean=opp_protean_locked[opp_active],
              )
              opp_confusion = mc_apply_confusion(
                rng,
                mv_own,
                consumed_item_view(opp, opp_active, opp_item_consumed),
                opp_hps[opp_active],
                opp_confusion,
                field_state[0],
                res_immune,
                before - res_hp,
                own[own_active].ability,
                opp_protean_locked[opp_active],
              )
              let (own_attract_next, opp_attract_next) = mc_apply_attract_effects(
                rng, mv_own,
                consumed_item_view(own, own_active, own_item_consumed), own_hps[own_active], own_attract, own_item_consumed, own_active,
                consumed_item_view(opp, opp_active, opp_item_consumed), opp_hps[opp_active], opp_attract, opp_item_consumed, opp_active,
                res_immune, before - res_hp,
              )
              own_attract = own_attract_next
              opp_attract = opp_attract_next
              opp_bind = mc_apply_bind(
                rng, mv_own, opp_hps[opp_active], opp_bind, res_immune,
              )
              let (own_perish_n, opp_perish_n) = mc_apply_perish(
                mv_own,
                consumed_item_view(own, own_active, own_item_consumed),
                own_hps[own_active],
                own_perish,
                consumed_item_view(opp, opp_active, opp_item_consumed),
                opp_hps[opp_active],
                opp_perish,
                charged_vanish_name(opp, opp_active, opp_two_buf[0]),
              )
              own_perish = own_perish_n
              opp_perish = opp_perish_n
              mc_apply_focus_energy(mv_own, own_crit_boost, own_active)
              mc_thaw_target_after_secondary(opp_status, opp_active, mv_own, !res_immune && !res_bust && res_hp < before)
              if all_ko(own_hps) {
                return -1.0
              }
              if all_ko(opp_hps) {
                return 1.0
              }
            }
            if !own_phazed && own_missed && own_hps[own_active] > 0 && !own_blocked_mid_turn {
              if breaks_screens(mv_own.name) {
                mc_clear_defender(screen_buf, true)
              }
              record_protean_lock(
                own_protean_locked,
                own_active,
                consumed_item_view(own, own_active, own_item_consumed),
                mv_own,
                weather_state[0],
              )
              mc_apply_miss_self_loss(
                own_hps,
                own_active,
                own,
                mv_own,
                opp_hps[opp_active] > 0,
              )
              if all_ko(own_hps) {
                return -1.0
              }
            }
            let before_own_fs4 = stage_snapshot(herb_live, own_ranks)
            let before_opp_fs4 = stage_snapshot(herb_live, opp_ranks)
            let opp_fs2 = mc_try_forced_switch(
              own_connected && !own_sub_hit, mv_own, opp_prot[1], own[own_active].ability, rng,
              weather_state[0], opp_active, opp, opp_hps, opp_status, opp_ranks,
              opp_leech_seeded, opp_protean_locked, opp_traced, opp_flash_fire,
              opp_crit_boost, opp_confusion, opp_attract, opp_bind, opp_perish,
              opp_prot, opp_two_buf, own_attract, own_bind, hazard_buf, false, own,
              own_active, own_ranks, opp_base, opp_megaed, own_base, own_megaed,
              own_traced,
            )
            if opp_fs2.active != opp_active {
              opp_sub_arr[0] = 0
            }
            opp_active = opp_fs2.active
            opp_confusion = opp_fs2.confusion
            opp_attract = opp_fs2.attract
            opp_bind = opp_fs2.bind
            opp_perish = opp_fs2.perish
            own_attract = opp_fs2.foe_attract
            own_bind = opp_fs2.foe_bind
            own = overlay_traced_team(own_base, own_traced, own_megaed)
            opp = overlay_traced_team(opp_base, opp_traced, opp_megaed)
            settle_pair_herbs(
              herb_live, before_own_fs4, before_opp_fs4,
              own, own_active, own_hps, own_ranks, own_item_consumed,
              opp, opp_active, opp_hps, opp_ranks, opp_item_consumed,
            )
            if all_ko(own_hps) {
              return -1.0
            }
            if all_ko(opp_hps) {
              return 1.0
            }
          }
        } else if !own_switches && !opp_entry_ko {
          let mi_own = match ao {
            TmUseMove(i) | TmSelfSwitch(i, _) => i
            _ => -1
          }
          let mv_own = own[own_active].moves[mi_own]
          let own_burn = is_burned(own_status[own_active])
          // Stage H: Psychic Terrain priority block (DP resolve Stage G-3 と一致)。
          // 相手は交代したので、はやてがえし は先制攻撃を選んでいない。
          if own_attempt_acts &&
            !fake_out_fails(mv_own, own_fresh_at_turn) &&
            !first_impression_fails(mv_own, own_fresh_at_turn) &&
            mc_status_fail_before_hit(
              mv_own,
              None,
              consumed_item_view(own, own_active, own_item_consumed),
              own_hps[own_active],
              consumed_item_view(opp, opp_active, opp_item_consumed),
              opp_hps[opp_active],
              field_state[0],
              weather_state[0],
              opp_protean_locked[opp_active],
            ) {
            record_protean_lock(
              own_protean_locked,
              own_active,
              consumed_item_view(own, own_active, own_item_consumed),
              mv_own,
              weather_state[0],
            )
          } else if own_attempt_acts &&
            !fake_out_fails(mv_own, own_fresh_at_turn) &&
            !first_impression_fails(mv_own, own_fresh_at_turn) &&
            !mc_attack_negated(
              mv_own,
              None,
              consumed_item_view(own, own_active, own_item_consumed),
              own_hps[own_active],
              consumed_item_view(opp, opp_active, opp_item_consumed),
              opp_hps[opp_active],
              field_state[0],
              opp_protean_locked[opp_active],
            ) {
            let before = opp_hps[opp_active]
            let opp_intact = disguise_intact_mc(
              opp,
              opp_active,
              opp_disguise_busted,
              attacker_ability=own[own_active].ability,
            )
            let res_sub_blocks = opp_sub_arr[0] > 0 && substitute_blocks_hit(opp_sub_arr[0], own[own_active].ability, mv_own)
            let (res_hp, res_eff, res_bust, res_immune) = team_perform_attack(
              consumed_item_view(own, own_active, own_item_consumed),
              consumed_item_view(opp, opp_active, opp_item_consumed),
              before,
              mv_own,
              rng,
              own_ranks,
              opp_ranks,
              atk_burn=own_burn,
              weather=weather_state[0],
              field=field_state[0],
              atk_protean_locked=own_protean_locked[own_active],
              def_protean_locked=opp_protean_locked[opp_active],
              def_disguise_intact=opp_intact,
              atk_flash_fire=flash_fire_lit(own_flash_fire, own_active),
              track_two_turn=true,
              two_turn_lock=own_two_buf[0],
              move_index=mi_own,
              defender_charged=charged_vanish_name(opp, opp_active, opp_two_buf[0]),
              lock_out=own_two_buf,
              defender_guard=opp_prot[1],
              protect_io=own_prot,
              contact_hps=own_hps,
              contact_status=own_status,
              contact_slot=own_active,
              attacker_is_own=true,
              screen_io=screen_buf,
                hazard_io=hazard_buf,
              atk_crit_boost=crit_boost_at(own_crit_boost, own_active),
              def_poisoned=is_poisoned_at(opp_status, opp_active),
              attacker_hp=own_hps[own_active],
              hp_live~,
              extra_live~,
              atk_hp_io=own_hps,
              atk_slot=own_active,
              atk_sub_io=own_sub_arr,
              def_sub_io=opp_sub_arr,
            )
            opp_hps[opp_active] = res_hp
            knock_off_mc_after_hit(mv_own, before, res_hp, own_hps[own_active], own[own_active].ability, consumed_item_view(opp, opp_active, opp_item_consumed), opp_item_consumed, opp_active)
            item_transfer_mc_after_hit(
              mv_own, item_transfer_mc_landed(mv_own, before, res_hp, res_immune), true,
              own_base, own, own_item_consumed, own_active, own_hps[own_active],
              own[own_active].ability, opp_base, opp, opp_item_consumed, opp_active,
              res_hp, false, turn_void,
            )
            own_sub_hit = res_sub_blocks
            own_connected = !res_immune &&
              mc_parting_shot_keeps_switch(
                mv_own, opp_ranks, opp, opp_active, opp_megaed, own, own_active,
                own_megaed,
              )
            if !res_immune && clears_user_hazards(mv_own.name) {
              own_bind = 0
              if own_active < own_leech_seeded.length() {
                own_leech_seeded[own_active] = false
              }
            }
            mc_thaw_on_fire_hit(opp_status, opp_active, mv_own, weather_state[0], own[own_active].ability, !res_immune && !res_bust && res_hp < before)
            if res_bust && opp_active < opp_disguise_busted.length() {
              opp_disguise_busted[opp_active] = true
            }
            if res_immune {
              mc_apply_crash(own_hps, own_active, consumed_item_view(own, own_active, own_item_consumed), mv_own)
            }
            team_apply_post_hit(
              own_hps, own_active, own_ranks, own_must_recharge, own_status, own_wish_turns,
              own, opp_hps, opp_active, opp_ranks, opp_leech_seeded, opp, opp_megaed,
              weather_state, weather_turns_state, field_state, field_turns_state,
              mv_own, res_eff, immune=res_immune, hp_lost=before - res_hp,
              defender_flash_fire=opp_flash_fire,
                defender_status=opp_status,
              herb_live~,
              attacker_consumed=own_item_consumed,
              defender_consumed=opp_item_consumed,
              extra_live~,
              rng=Some(rng),
              attacker_locked=own_protean_locked,
            )
            apply_held_item_stat_reset_pair(
              own, own_active, own_hps, own_ranks, own_item_consumed,
              opp, opp_active, opp_hps, opp_ranks, opp_item_consumed,
            )
            record_protean_lock(
              own_protean_locked,
              own_active,
              consumed_item_view(own, own_active, own_item_consumed),
              mv_own,
              weather_state[0],
            )
            mc_try_apply_status(
              rng,
              mv_own,
              live_roster(opp, opp_item_consumed),
              opp_hps,
              opp_status,
              opp_active,
              field=field_state[0],
              immune=res_immune,
              weather=weather_state[0],
              hp_lost=before - res_hp,
              attacker_ability=own[own_active].ability,
              defender_protean=opp_protean_locked[opp_active],
            )
            opp_confusion = mc_apply_confusion(
              rng,
              mv_own,
              consumed_item_view(opp, opp_active, opp_item_consumed),
              opp_hps[opp_active],
              opp_confusion,
              field_state[0],
              res_immune,
              before - res_hp,
              own[own_active].ability,
              opp_protean_locked[opp_active],
            )
            let (own_attract_next, opp_attract_next) = mc_apply_attract_effects(
              rng, mv_own,
              consumed_item_view(own, own_active, own_item_consumed), own_hps[own_active], own_attract, own_item_consumed, own_active,
              consumed_item_view(opp, opp_active, opp_item_consumed), opp_hps[opp_active], opp_attract, opp_item_consumed, opp_active,
              res_immune, before - res_hp,
            )
            own_attract = own_attract_next
            opp_attract = opp_attract_next
            opp_bind = mc_apply_bind(
              rng, mv_own, opp_hps[opp_active], opp_bind, res_immune,
            )
            let (own_perish_n, opp_perish_n) = mc_apply_perish(
              mv_own,
              consumed_item_view(own, own_active, own_item_consumed),
              own_hps[own_active],
              own_perish,
              consumed_item_view(opp, opp_active, opp_item_consumed),
              opp_hps[opp_active],
              opp_perish,
              charged_vanish_name(opp, opp_active, opp_two_buf[0]),
            )
            own_perish = own_perish_n
            opp_perish = opp_perish_n
            mc_apply_focus_energy(mv_own, own_crit_boost, own_active)
            mc_thaw_target_after_secondary(opp_status, opp_active, mv_own, !res_immune && !res_bust && res_hp < before)
            if all_ko(own_hps) {
              return -1.0
            }
            if all_ko(opp_hps) {
              return 1.0
            }
          }
          if own_missed && own_hps[own_active] > 0 {
            if breaks_screens(mv_own.name) {
              mc_clear_defender(screen_buf, true)
            }
            record_protean_lock(
              own_protean_locked,
              own_active,
              consumed_item_view(own, own_active, own_item_consumed),
              mv_own,
              weather_state[0],
            )
            mc_apply_miss_self_loss(
              own_hps,
              own_active,
              own,
              mv_own,
              opp_hps[opp_active] > 0,
            )
            if all_ko(own_hps) {
              return -1.0
            }
          }
          let before_own_fs5 = stage_snapshot(herb_live, own_ranks)
          let before_opp_fs5 = stage_snapshot(herb_live, opp_ranks)
          let opp_fs3 = mc_try_forced_switch(
            own_connected && !own_sub_hit, mv_own, opp_prot[1], own[own_active].ability, rng,
            weather_state[0], opp_active, opp, opp_hps, opp_status, opp_ranks,
            opp_leech_seeded, opp_protean_locked, opp_traced, opp_flash_fire,
            opp_crit_boost, opp_confusion, opp_attract, opp_bind, opp_perish,
            opp_prot, opp_two_buf, own_attract, own_bind, hazard_buf, false, own,
            own_active, own_ranks, opp_base, opp_megaed, own_base, own_megaed,
            own_traced,
          )
          if opp_fs3.active != opp_active {
            opp_sub_arr[0] = 0
          }
          opp_active = opp_fs3.active
          opp_confusion = opp_fs3.confusion
          opp_attract = opp_fs3.attract
          opp_bind = opp_fs3.bind
          opp_perish = opp_fs3.perish
          own_attract = opp_fs3.foe_attract
          own_bind = opp_fs3.foe_bind
          own = overlay_traced_team(own_base, own_traced, own_megaed)
          opp = overlay_traced_team(opp_base, opp_traced, opp_megaed)
          settle_pair_herbs(
            herb_live, before_own_fs5, before_opp_fs5,
            own, own_active, own_hps, own_ranks, own_item_consumed,
            opp, opp_active, opp_hps, opp_ranks, opp_item_consumed,
          )
          if all_ko(own_hps) {
            return -1.0
          }
          if all_ko(opp_hps) {
            return 1.0
          }
        } else if !opp_switches && !own_entry_ko {
          let mi_opp = match ap {
            TmUseMove(i) | TmSelfSwitch(i, _) => i
            _ => -1
          }
          let mv_opp = opp[opp_active].moves[mi_opp]
          let opp_burn = is_burned(opp_status[opp_active])
          // Stage H: Psychic Terrain priority block (DP resolve Stage G-3 と一致)。
          // 相手は交代したので、はやてがえし は先制攻撃を選んでいない。
          if opp_attempt_acts &&
            !fake_out_fails(mv_opp, opp_fresh_at_turn) &&
            !first_impression_fails(mv_opp, opp_fresh_at_turn) &&
            mc_status_fail_before_hit(
              mv_opp,
              None,
              consumed_item_view(opp, opp_active, opp_item_consumed),
              opp_hps[opp_active],
              consumed_item_view(own, own_active, own_item_consumed),
              own_hps[own_active],
              field_state[0],
              weather_state[0],
              own_protean_locked[own_active],
            ) {
            record_protean_lock(
              opp_protean_locked,
              opp_active,
              consumed_item_view(opp, opp_active, opp_item_consumed),
              mv_opp,
              weather_state[0],
            )
          } else if opp_attempt_acts &&
            !fake_out_fails(mv_opp, opp_fresh_at_turn) &&
            !first_impression_fails(mv_opp, opp_fresh_at_turn) &&
            !mc_attack_negated(
              mv_opp,
              None,
              consumed_item_view(opp, opp_active, opp_item_consumed),
              opp_hps[opp_active],
              consumed_item_view(own, own_active, own_item_consumed),
              own_hps[own_active],
              field_state[0],
              own_protean_locked[own_active],
            ) {
            let before = own_hps[own_active]
            let own_intact = disguise_intact_mc(
              own,
              own_active,
              own_disguise_busted,
              attacker_ability=opp[opp_active].ability,
            )
            let res_sub_blocks = own_sub_arr[0] > 0 && substitute_blocks_hit(own_sub_arr[0], opp[opp_active].ability, mv_opp)
            let (res_hp, res_eff, res_bust, res_immune) = team_perform_attack(
              consumed_item_view(opp, opp_active, opp_item_consumed),
              consumed_item_view(own, own_active, own_item_consumed),
              before,
              mv_opp,
              rng,
              opp_ranks,
              own_ranks,
              atk_burn=opp_burn,
              weather=weather_state[0],
              field=field_state[0],
              atk_protean_locked=opp_protean_locked[opp_active],
              def_protean_locked=own_protean_locked[own_active],
              def_disguise_intact=own_intact,
              atk_flash_fire=flash_fire_lit(opp_flash_fire, opp_active),
              track_two_turn=true,
              two_turn_lock=opp_two_buf[0],
              move_index=mi_opp,
              defender_charged=charged_vanish_name(own, own_active, own_two_buf[0]),
              lock_out=opp_two_buf,
              defender_guard=own_prot[1],
              protect_io=opp_prot,
              contact_hps=opp_hps,
              contact_status=opp_status,
              contact_slot=opp_active,
              attacker_is_own=false,
              screen_io=screen_buf,
                hazard_io=hazard_buf,
              atk_crit_boost=crit_boost_at(opp_crit_boost, opp_active),
              def_poisoned=is_poisoned_at(own_status, own_active),
              attacker_hp=opp_hps[opp_active],
              hp_live~,
              extra_live~,
              atk_hp_io=opp_hps,
              atk_slot=opp_active,
              atk_sub_io=opp_sub_arr,
              def_sub_io=own_sub_arr,
            )
            own_hps[own_active] = res_hp
            knock_off_mc_after_hit(mv_opp, before, res_hp, opp_hps[opp_active], opp[opp_active].ability, consumed_item_view(own, own_active, own_item_consumed), own_item_consumed, own_active)
            item_transfer_mc_after_hit(
              mv_opp, item_transfer_mc_landed(mv_opp, before, res_hp, res_immune), false,
              opp_base, opp, opp_item_consumed, opp_active, opp_hps[opp_active],
              opp[opp_active].ability, own_base, own, own_item_consumed, own_active,
              res_hp, false, turn_void,
            )
            opp_sub_hit = res_sub_blocks
            opp_connected = !res_immune &&
              mc_parting_shot_keeps_switch(
                mv_opp, own_ranks, own, own_active, own_megaed, opp, opp_active,
                opp_megaed,
              )
            if !res_immune && clears_user_hazards(mv_opp.name) {
              opp_bind = 0
              if opp_active < opp_leech_seeded.length() {
                opp_leech_seeded[opp_active] = false
              }
            }
            mc_thaw_on_fire_hit(own_status, own_active, mv_opp, weather_state[0], opp[opp_active].ability, !res_immune && !res_bust && res_hp < before)
            if res_bust && own_active < own_disguise_busted.length() {
              own_disguise_busted[own_active] = true
            }
            if res_immune {
              mc_apply_crash(opp_hps, opp_active, consumed_item_view(opp, opp_active, opp_item_consumed), mv_opp)
            }
            team_apply_post_hit(
              opp_hps, opp_active, opp_ranks, opp_must_recharge, opp_status, opp_wish_turns,
              opp, own_hps, own_active, own_ranks, own_leech_seeded, own, own_megaed,
              weather_state, weather_turns_state, field_state, field_turns_state,
              mv_opp, res_eff, immune=res_immune, hp_lost=before - res_hp,
              defender_flash_fire=own_flash_fire,
                defender_status=own_status,
              herb_live~,
              attacker_consumed=opp_item_consumed,
              defender_consumed=own_item_consumed,
              extra_live~,
              rng=Some(rng),
              attacker_locked=opp_protean_locked,
            )
            apply_held_item_stat_reset_pair(
              own, own_active, own_hps, own_ranks, own_item_consumed,
              opp, opp_active, opp_hps, opp_ranks, opp_item_consumed,
            )
            record_protean_lock(
              opp_protean_locked,
              opp_active,
              consumed_item_view(opp, opp_active, opp_item_consumed),
              mv_opp,
              weather_state[0],
            )
            mc_try_apply_status(
              rng,
              mv_opp,
              live_roster(own, own_item_consumed),
              own_hps,
              own_status,
              own_active,
              field=field_state[0],
              immune=res_immune,
              weather=weather_state[0],
              hp_lost=before - res_hp,
              attacker_ability=opp[opp_active].ability,
              defender_protean=own_protean_locked[own_active],
            )
            own_confusion = mc_apply_confusion(
              rng,
              mv_opp,
              consumed_item_view(own, own_active, own_item_consumed),
              own_hps[own_active],
              own_confusion,
              field_state[0],
              res_immune,
              before - res_hp,
              opp[opp_active].ability,
              own_protean_locked[own_active],
            )
            let (opp_attract_next, own_attract_next) = mc_apply_attract_effects(
              rng, mv_opp,
              consumed_item_view(opp, opp_active, opp_item_consumed), opp_hps[opp_active], opp_attract, opp_item_consumed, opp_active,
              consumed_item_view(own, own_active, own_item_consumed), own_hps[own_active], own_attract, own_item_consumed, own_active,
              res_immune, before - res_hp,
            )
            opp_attract = opp_attract_next
            own_attract = own_attract_next
            own_bind = mc_apply_bind(
              rng, mv_opp, own_hps[own_active], own_bind, res_immune,
            )
            let (opp_perish_n, own_perish_n) = mc_apply_perish(
              mv_opp,
              consumed_item_view(opp, opp_active, opp_item_consumed),
              opp_hps[opp_active],
              opp_perish,
              consumed_item_view(own, own_active, own_item_consumed),
              own_hps[own_active],
              own_perish,
              charged_vanish_name(own, own_active, own_two_buf[0]),
            )
            opp_perish = opp_perish_n
            own_perish = own_perish_n
            mc_apply_focus_energy(mv_opp, opp_crit_boost, opp_active)
            mc_thaw_target_after_secondary(own_status, own_active, mv_opp, !res_immune && !res_bust && res_hp < before)
            if all_ko(own_hps) {
              return -1.0
            }
            if all_ko(opp_hps) {
              return 1.0
            }
          }
          if opp_missed && opp_hps[opp_active] > 0 {
            if breaks_screens(mv_opp.name) {
              mc_clear_defender(screen_buf, false)
            }
            record_protean_lock(
              opp_protean_locked,
              opp_active,
              consumed_item_view(opp, opp_active, opp_item_consumed),
              mv_opp,
              weather_state[0],
            )
            mc_apply_miss_self_loss(
              opp_hps,
              opp_active,
              opp,
              mv_opp,
              own_hps[own_active] > 0,
            )
            if all_ko(opp_hps) {
              return 1.0
            }
          }
          let before_own_fs6 = stage_snapshot(herb_live, own_ranks)
          let before_opp_fs6 = stage_snapshot(herb_live, opp_ranks)
          let own_fs3 = mc_try_forced_switch(
            opp_connected && !opp_sub_hit, mv_opp, own_prot[1], opp[opp_active].ability, rng,
            weather_state[0], own_active, own, own_hps, own_status, own_ranks,
            own_leech_seeded, own_protean_locked, own_traced, own_flash_fire,
            own_crit_boost, own_confusion, own_attract, own_bind, own_perish,
            own_prot, own_two_buf, opp_attract, opp_bind, hazard_buf, true, opp,
            opp_active, opp_ranks, own_base, own_megaed, opp_base, opp_megaed,
            opp_traced,
          )
          if own_fs3.active != own_active {
            own_sub_arr[0] = 0
          }
          own_active = own_fs3.active
          own_confusion = own_fs3.confusion
          own_attract = own_fs3.attract
          own_bind = own_fs3.bind
          own_perish = own_fs3.perish
          opp_attract = own_fs3.foe_attract
          opp_bind = own_fs3.foe_bind
          own = overlay_traced_team(own_base, own_traced, own_megaed)
          opp = overlay_traced_team(opp_base, opp_traced, opp_megaed)
          settle_pair_herbs(
            herb_live, before_own_fs6, before_opp_fs6,
            own, own_active, own_hps, own_ranks, own_item_consumed,
            opp, opp_active, opp_hps, opp_ranks, opp_item_consumed,
          )
          if all_ko(own_hps) {
            return -1.0
          }
          if all_ko(opp_hps) {
            return 1.0
          }
        }
        // Clear recharge flag for the slot that entered the turn already
        // recharging — one-turn penalty is paid. Keyed off the captured
        // start-of-turn index so a mid-turn switch + fresh recharge hit
        // on the switched-in slot is not mistakenly cleared.
        if own_start_recharging &&
          own_start_active >= 0 &&
          own_start_active < own_must_recharge.length() {
          own_must_recharge[own_start_active] = false
        }
        if opp_start_recharging &&
          opp_start_active >= 0 &&
          opp_start_active < opp_must_recharge.length() {
          opp_must_recharge[opp_start_active] = false
        }
        // 交代した側は次ターンが初行動。技を選んだ側は成否にかかわらず消費する。
        // None は None のまま (未指定の入力を追跡し始めない)。
        own_fresh = fresh_after_switch(
          own_fresh_at_turn, own_switches || own_active != own_start_active,
        )
        opp_fresh = fresh_after_switch(
          opp_fresh_at_turn, opp_switches || opp_active != opp_start_active,
        )
        // スカーフの固定。交代後の active を渡しても Switch は -1。技のときは
        // active は変わっていない。リチャージ開始ターンは前の固定を残す。
        own_choice = if turn_void[0] {
          CHOICE_UNLOCKED
        } else {
          choice_lock_after_action(
            own_choice,
            team_action_kind(ao),
            own[own_active].item,
            slot_flag(own_item_consumed, own_active),
            own_start_recharging,
          )
        }
        opp_choice = if turn_void[1] {
          CHOICE_UNLOCKED
        } else {
          choice_lock_after_action(
            opp_choice,
            team_action_kind(ap),
            opp[opp_active].item,
            slot_flag(opp_item_consumed, opp_active),
            opp_start_recharging,
          )
        }
        // ターン開始時に溜めていて、解放も交代もしていないなら外す。
        // 開始が -1 の新規の溜めは buf に残っているので触らない。
        if own_two_start >= 0 && own_two_buf[0] == own_two_start {
          own_two_buf[0] = -1
        }
        if opp_two_start >= 0 && opp_two_buf[0] == opp_two_start {
          opp_two_buf[0] = -1
        }
        // まもるを成功させていなければ stall を戻す。旗はターンを跨がない。
        // 両方 0 のときは代入しても値は変わらない。
        if own_prot[1] == 0 {
          own_prot[0] = 0
        }
        if opp_prot[1] == 0 {
          opp_prot[0] = 0
        }
        own_prot[1] = 0
        opp_prot[1] = 0
        // キーのみ / ラムのみ。こんらんのときだけ消費する。
        if own_confusion > 0 {
          own_confusion = mc_cure_confusion_berry(
            own, own_active, own_item_consumed, own_confusion,
          )
        }
        if opp_confusion > 0 {
          opp_confusion = mc_cure_confusion_berry(
            opp, opp_active, opp_item_consumed, opp_confusion,
          )
        }
        let before_own_eot = stage_snapshot(herb_live, own_ranks)
        let before_opp_eot = stage_snapshot(herb_live, opp_ranks)
        let own_eot = mc_commit_self_switch(
          own_connected, tm_pivot_bench(ao), own_active, own, own_hps, own_status,
          own_ranks, own_leech_seeded, own_protean_locked, own_traced, own_flash_fire,
          own_crit_boost, own_confusion, own_attract, own_bind, own_perish, own_prot,
          own_two_buf, opp_attract, opp_bind, hazard_buf, true, weather_state[0],
          opp, opp_active, opp_ranks, own_base, own_megaed, opp_base, opp_megaed, opp_traced,
          baton=tm_action_is_baton(ao, own, own_active),
          foe_sub=opp_sub_arr[0],
        )
        own_active = own_eot.active
        own_confusion = own_eot.confusion
        own_attract = own_eot.attract
        own_bind = own_eot.bind
        own_perish = own_eot.perish
        opp_attract = own_eot.foe_attract
        opp_bind = own_eot.foe_bind
        let opp_eot = mc_commit_self_switch(
          opp_connected, tm_pivot_bench(ap), opp_active, opp, opp_hps, opp_status,
          opp_ranks, opp_leech_seeded, opp_protean_locked, opp_traced, opp_flash_fire,
          opp_crit_boost, opp_confusion, opp_attract, opp_bind, opp_perish, opp_prot,
          opp_two_buf, own_attract, own_bind, hazard_buf, false, weather_state[0],
          own, own_active, own_ranks, opp_base, opp_megaed, own_base, own_megaed, own_traced,
          baton=tm_action_is_baton(ap, opp, opp_active),
          foe_sub=own_sub_arr[0],
        )
        opp_active = opp_eot.active
        opp_confusion = opp_eot.confusion
        opp_attract = opp_eot.attract
        opp_bind = opp_eot.bind
        opp_perish = opp_eot.perish
        own_attract = opp_eot.foe_attract
        own_bind = opp_eot.foe_bind
        own = overlay_traced_team(own_base, own_traced, own_megaed)
        opp = overlay_traced_team(opp_base, opp_traced, opp_megaed)
        settle_pair_herbs(
          herb_live, before_own_eot, before_opp_eot,
          own, own_active, own_hps, own_ranks, own_item_consumed,
          opp, opp_active, opp_hps, opp_ranks, opp_item_consumed,
        )
        // Step 4: end-of-turn — Gen9 公式順序で適用する。DP 側 `apply_eot`
        // (switching_game_effects.mbt) と同じ順序を保つことで、MC と DP の
        // 意味論 parity を保証する。順序:
        //   1. 天候ダメ (Sand chip、かんそうはだの雨 1/8 / 日照 1/8)
        //   2. アイテム回復 (たべのこし)
        //   3. やどりぎのタネ tick
        //   4. 状態異常 slip
        //   5. ねがいごと発動 (atomic tick + activate)
        //   6. 天候カウンタ tick
        //   7. wish_turns カウンタ tick (Stage 12 SSoT: atomic と組み合わせ済み)
        //
        // DP 側のヘルパー (`apply_sand_damage_active` / `eot_leftovers_heal` /
        // `eot_slip_active` / `add_hp_capped` / `sub_hp_floor0`) を直接呼び、
        // 二重実装の乖離リスクを排除する (= 単一ソース)。
        let own_max = combatant_max_hp(consumed_item_view(own, own_active, own_item_consumed))
        let opp_max = combatant_max_hp(consumed_item_view(opp, opp_active, opp_item_consumed))

        // === Step 4.1: 天候ダメ (Sand chip) ===
        apply_sand_damage_active(
          own_active,
          own_hps,
          own,
          own_megaed,
          own_max,
          weather_state[0],
        )
        apply_sand_damage_active(
          opp_active,
          opp_hps,
          opp,
          opp_megaed,
          opp_max,
          weather_state[0],
        )
        // かんそうはだ: 砂と同じ天候 residual。DP `apply_eot` と同じ関数。
        // 雨と日照以外、特性が違う側は HP を書かない。
        apply_dry_skin_weather_active(
          own_active,
          own_hps,
          own,
          own_megaed,
          own_max,
          weather_state[0],
        )
        apply_dry_skin_weather_active(
          opp_active,
          opp_hps,
          opp,
          opp_megaed,
          opp_max,
          weather_state[0],
        )

        // === Step 4.2: アイテム回復 (たべのこし) ===
        // eot_leftovers_heal は HP<=0 で early return するので、Sand チップで
        // KO されたあとは heal が発火しない (DP 側と整合)。
        own_hps[own_active] = eot_leftovers_heal(
          own_hps[own_active],
          own_max,
          consumed_item_view(own, own_active, own_item_consumed).item,
        )
        opp_hps[opp_active] = eot_leftovers_heal(
          opp_hps[opp_active],
          opp_max,
          consumed_item_view(opp, opp_active, opp_item_consumed).item,
        )

        // === Step 4.2-bis: グラスフィールド回復 (Stage H parity) ===
        // field == Grassy で active が grounded なら HP += max(1, max/16)。
        // leftovers (Step 4.2) の **後**、leech tick (Step 4.3) の **前** に
        // 走る (Gen9 mainline residual order)。DP 側 `apply_eot` Step 2-bis
        // (`apply_grassy_heal_active`) を直接呼び SSoT を共有する。これが無いと
        // ScreenedSwitchingGame の MC screening phase が Grassy 回復を無視し、
        // DP refine phase と payoff が割れる。
        apply_grassy_heal_active(
          own_active,
          own_hps,
          live_roster(own, own_item_consumed),
          own_megaed,
          own_max,
          field_state[0],
        )
        apply_grassy_heal_active(
          opp_active,
          opp_hps,
          live_roster(opp, opp_item_consumed),
          opp_megaed,
          opp_max,
          field_state[0],
        )

        // === Step 4.3: やどりぎのタネ tick ===
        // 種付き側 HP -= max/8、相手 active HP += 同量。Magic Guard は seed
        // 側 tick を完全スキップ (HP 不変 + 相手側加算も 0)。HP<=0 (faint 後) は
        // tick skip (faint 後の二度発火抑止)。my → opp の固定順序で逐次適用。
        let own_seeded = own_active < own_leech_seeded.length() &&
          own_leech_seeded[own_active]
        if own_seeded && own_hps[own_active] > 0 {
          if !ability_blocks_leech_seed(own[own_active].ability) {
            // 種付き側 HP が max/8 未満なら実際に吸えた分しか相手に渡らない
            // (本家挙動: actual drained を基準とし overkill 分を回復に
            // 転用しない)。DP 側 `apply_eot` と同じ semantics。sub / add 両側で
            // 同じ `drained` を渡し、Issue #4 の「HP が空から生まれる」退化を
            // 構造的に防ぐ。
            //
            // ヘドロえき (Liquid Ooze) × Leech Seed: Gen5+ mainline では
            // Liquid Ooze は HP 吸収効果を反転させ、Drain 系技だけでなく
            // Leech Seed の EOT 吸収にも適用される (Showdown 競技標準 +
            // pokedex.db `ability.json` "ヘドロえき" の Sun_Moon 以降のテキスト
            // と一致)。DP 側 `apply_eot` Step 3 と semantics 完全一致。詳細
            // citation は switching_game_effects.mbt の同 step を参照。
            let raw = own_max / 8
            let cur_hp = own_hps[own_active]
            let drained = if cur_hp < raw { cur_hp } else { raw }
            sub_hp_floor0(own_hps, own_active, drained)
            if ability_reverses_drain(own[own_active].ability) {
              sub_hp_floor0(opp_hps, opp_active, drained)
            } else {
              add_hp_capped(opp_hps, opp_active, drained, opp_max)
            }
          }
        }
        let opp_seeded = opp_active < opp_leech_seeded.length() &&
          opp_leech_seeded[opp_active]
        if opp_seeded && opp_hps[opp_active] > 0 {
          if !ability_blocks_leech_seed(opp[opp_active].ability) {
            let raw = opp_max / 8
            let cur_hp = opp_hps[opp_active]
            let drained = if cur_hp < raw { cur_hp } else { raw }
            sub_hp_floor0(opp_hps, opp_active, drained)
            if ability_reverses_drain(opp[opp_active].ability) {
              sub_hp_floor0(own_hps, own_active, drained)
            } else {
              add_hp_capped(own_hps, own_active, drained, own_max)
            }
          }
        }

        // === Step 4.4: 状態異常 slip ===
        // DP 側 `eot_slip_active` を直接呼ぶ。分母も DP と同じ
        // `combatant_max_hp` (バトルの HP プール)。
        let own_c = consumed_item_view(own, own_active, own_item_consumed)
        let (new_own_hp, new_own_st) = eot_slip_active(
          own_hps[own_active],
          combatant_max_hp(own_c),
          own_status[own_active],
          ability=own_c.ability,
          weather=weather_state[0],
          type1=own_c.pokemon.type1,
          type2=own_c.pokemon.type2,
        )
        own_hps[own_active] = new_own_hp
        own_status[own_active] = new_own_st
        let opp_c = consumed_item_view(opp, opp_active, opp_item_consumed)
        let (new_opp_hp, new_opp_st) = eot_slip_active(
          opp_hps[opp_active],
          combatant_max_hp(opp_c),
          opp_status[opp_active],
          ability=opp_c.ability,
          weather=weather_state[0],
          type1=opp_c.pokemon.type1,
          type2=opp_c.pokemon.type2,
        )
        opp_hps[opp_active] = new_opp_hp
        opp_status[opp_active] = new_opp_st

        // === Step 4.45: バインド ===
        // DP `apply_eot` の step 4-bis と同じ関数。両方 0 のときは HP を書かない。
        // 特性は書き戻し後の raw。分母は slip と同じ HP プール。
        if own_bind > 0 || opp_bind > 0 {
          let (hp_m, hp_o, b_m, b_o) = apply_bind_eot_pair(
            own_bind,
            opp_bind,
            own_hps[own_active],
            opp_hps[opp_active],
            combatant_max_hp(own_c),
            combatant_max_hp(opp_c),
            own_c.ability,
            opp_c.ability,
            own_c.item,
            opp_c.item,
          )
          own_hps[own_active] = hp_m
          opp_hps[opp_active] = hp_o
          own_bind = b_m
          opp_bind = b_o
        }

        // === Step 4.5: ねがいごと (Wish) 発動 (atomic tick + activate) ===
        // 共通 helper `tick_and_fire_wish_inplace` に集約 (DP 側 `apply_eot`
        // Step 5 と semantics 一致)。テスト (`_wbtest.mbt`) からも同じ helper
        // を呼んで HP の実加算を直接観測できる。
        tick_and_fire_wish_inplace(own_wish_turns, own_hps, own_active, own)
        tick_and_fire_wish_inplace(opp_wish_turns, opp_hps, opp_active, opp)

        // ほろびのうた。両方 0 のときは HP を書かない。DP の apply_eot と同じ位置。
        if own_perish > 0 || opp_perish > 0 {
          let (hp_m, hp_o, c_m, c_o) = apply_perish_eot_pair(
            own_perish,
            opp_perish,
            own_hps[own_active],
            opp_hps[opp_active],
            consumed_item_view(own, own_active, own_item_consumed),
            consumed_item_view(opp, opp_active, opp_item_consumed),
            false,
            false,
            own_ranks,
            opp_ranks,
            is_paralyzed(own_status[own_active]),
            is_paralyzed(opp_status[opp_active]),
            slot_flag(own_item_consumed, own_active),
            slot_flag(opp_item_consumed, opp_active),
            perish_other_alive(own_hps, own_active),
            perish_other_alive(opp_hps, opp_active),
          )
          own_hps[own_active] = hp_m
          opp_hps[opp_active] = hp_o
          own_perish = c_m
          opp_perish = c_o
        }

        // === Step 4.6: 天候カウンタ tick ===
        // weather_turns_left > 0 ならデクリメント、0 になった瞬間に
        // Weather::None へリセット。Step 4.1 の Sand チップは tick 前の
        // weather を参照するため、「カウンタが 0 になる EOT」も Sand チップは
        // 入る (= 切れる前の最後の Sand チップが成立、本家挙動)。
        if weather_turns_state[0] > 0 {
          let dec = weather_turns_state[0] - 1
          if dec <= 0 {
            weather_state[0] = @model.Weather::None
            weather_turns_state[0] = 0
          } else {
            weather_turns_state[0] = dec
          }
        }

        // === Step 4.7: フィールドカウンタ tick (Stage H) ===
        // weather と完全対称: `field_turns_left > 0` ならデクリメント、0 に
        // なった瞬間に Field::None へリセット。DP 側 `apply_eot` の field tick
        // (switching_game_effects.mbt) と semantics 一致。Step 4.2-bis の Grassy
        // heal は tick **前** の field_state[0] を読むため、heal とリセットの
        // 順序整合は EOT 順序内で確保される (= 切れる前の最後の Grassy 回復が
        // 成立する、本家挙動)。
        if field_turns_state[0] > 0 {
          let dec = field_turns_state[0] - 1
          if dec <= 0 {
            field_state[0] = @model.Field::None
            field_turns_state[0] = 0
          } else {
            field_turns_state[0] = dec
          }
        }
        // 壁は天候・フィールドのあと。0 のときは関数内で何もしない。
        mc_tick_screens(screen_buf)
        // しろいハーブ: 残り HP 処理 (Showdown onResidual)。EOT はランクを変えないので
        // 実到達では no-op。DP の apply_eot と同じ判定点を置く。
        apply_held_item_stat_reset_pair(
          own, own_active, own_hps, own_ranks, own_item_consumed,
          opp, opp_active, opp_hps, opp_ranks, opp_item_consumed,
        )

        if all_ko(own_hps) {
          return -1.0
        }
        if all_ko(opp_hps) {
          return 1.0
        }
      }
    }
  }
  // Turn limit hit: return the HP ratio difference halved, clamped to
  // [-1, +1]. The `/ 2` matches the DP draw convention
  // (`terminal_value` in switching_game.mbt: `(my_r - opp_r) / 2`), keeping
  // horizon draws in [-0.5, +0.5] so they never outweigh a decisive KO
  // (±1.0). Without it MC draws sit on a 2x scale vs DP and every
  // non-saturating MC/DP parity fixture diverges by |draw|/2.
  //
  // NOTE (cross-cutting correctness fix — NOT ability wiring): this halving
  // corrects a pre-existing MC/DP scale mismatch and therefore changes the
  // horizon-draw value of **every** rollout, ability or not. Because
  // ScreenedSwitchingGame Phase A ranks selections by these MC values, the
  // screening / pruning order for ordinary (no Intimidate/Contrary/Disguise)
  // teams can shift too — the change is not bit-identical for non-ability
  // configs on the MC screening path (the DP path is unaffected). Draws are
  // compressed toward 0 relative to decisive ±1.0 KO terminals, so the fix is
  // not a uniform scaling of the payoff matrix. Baseline coverage that pins
  // the corrected scale for an ordinary team lives in
  // `team_monte_carlo_terminal_scale_wbtest.mbt`.
  let own_ratio = team_hp_ratio(own, own_hps)
  let opp_ratio = team_hp_ratio(opp, opp_hps)
  let v = (own_ratio - opp_ratio) / 2.0
  if v > 1.0 {
    1.0
  } else if v < -1.0 {
    -1.0
  } else {
    v
  }
}

///|
/// Aggregate team rollout result over `trials` seeded runs. Returns value in
/// `[-1, +1]`. `trials <= 0` returns `0.0` (neutral prior).
pub fn team_monte_carlo_value(
  own : Array[Combatant],
  opp : Array[Combatant],
  trials : Int,
  seed : UInt64,
  turn_limit? : Int = MC_TURN_LIMIT,
  weather? : @model.Weather = @model.Weather::None,
  field? : @model.Field = @model.Field::None,
  my_fresh? : Bool? = None,
  opp_fresh? : Bool? = None,
) -> Double {
  if trials <= 0 {
    return 0.0
  }
  let rng = seeded_rng(seed)
  let mut total = 0.0
  for _ in 0..<trials {
    total += team_rollout(
      own, opp, rng, turn_limit~, weather~, field~, my_fresh~, opp_fresh~,
    )
  }
  total / trials.to_double()
}

///|
fn reset_ranks(ranks : Array[Int]) -> Unit {
  for i in 0..<ranks.length() {
    ranks[i] = 0
  }
}

///|
fn all_ko(hps : Array[Int]) -> Bool {
  for h in hps {
    if h > 0 {
      return false
    }
  }
  true
}

///|
/// Sum of `(hp_i / max_hp_i)` divided by team size.
fn team_hp_ratio(team : Array[Combatant], hps : Array[Int]) -> Double {
  let mut total = 0.0
  for i in 0..<team.length() {
    let max_hp = combatant_max_hp(team[i])
    if max_hp > 0 {
      let h = if hps[i] > 0 { hps[i] } else { 0 }
      total += h.to_double() / max_hp.to_double()
    }
  }
  total / team.length().to_double()
}
