///|
/// ダブルの命中後自己交代。とんぼがえり / ボルトチェンジ / クイックターン /
/// すてゼリフ / バトンタッチ。入場は `set_slot_squad` のあと
/// 設置と登場時いかく（`double_entry.mbt` / `double_hazard.mbt`）。
///
/// 交代先は同時手番の行動に載せる。既存のダブルはターン開始に同時行動の
/// Nash を解き、命中後の第二決定を持たない。シングル #303 と同じく、
/// 控えごとの行動にする。もう一方の味方スロットにいる控えは選べない。
/// 同じ控えを味方の `BenchTo` またはもう一方の自己交代が取る組は除く。
///
/// すてゼリフは Showdown `partingshot`（シングル #307 と同じ意味）:
/// 対象の攻撃と特攻を各 1 段階下げ、boost が成功したときだけ控えへ出る。
/// バインド中でも生きている控えがいれば出す。
/// バトンタッチは Showdown `batonpass`: 対象は自分、まもるは防がず、
/// 長さ 7 のランク・こんらん・急所ブーストを控えへ渡す（ダブルにほろびと
/// やどりぎのタネは無い）。バインド中と控えがいないときは出さない。

///|
fn is_double_pivot_move(name : String) -> Bool {
  is_self_switch_move(name)
}

///|
fn double_action_move_index(action : @doubles.DoubleAction) -> Int {
  match action {
    @doubles.Use(i) |
    @doubles.Mega(i) |
    @doubles.UseOn(i, _) |
    @doubles.MegaOn(i, _) |
    @doubles.UseSwitch(i, _) |
    @doubles.MegaSwitch(i, _) |
    @doubles.UseOnSwitch(i, _, _) |
    @doubles.MegaOnSwitch(i, _, _) => i
    @doubles.BenchTo(_) => -1
  }
}

///|
fn double_action_chosen(action : @doubles.DoubleAction) -> @doubles.DoubleSlot? {
  match action {
    @doubles.UseOn(_, slot) |
    @doubles.MegaOn(_, slot) |
    @doubles.UseOnSwitch(_, slot, _) |
    @doubles.MegaOnSwitch(_, slot, _) => Some(slot)
    _ => None
  }
}

///|
fn double_action_pivot_bench(action : @doubles.DoubleAction) -> Int {
  match action {
    @doubles.UseSwitch(_, bench) |
    @doubles.MegaSwitch(_, bench) |
    @doubles.UseOnSwitch(_, _, bench) |
    @doubles.MegaOnSwitch(_, _, bench) => bench
    _ => -1
  }
}

///|
fn double_action_bench_claim(action : @doubles.DoubleAction?) -> Int {
  match action {
    Some(@doubles.BenchTo(i)) => i
    Some(a) => double_action_pivot_bench(a)
    None => -1
  }
}

///|
fn double_claims_conflict(
  left : @doubles.DoubleAction?,
  right : @doubles.DoubleAction?,
) -> Bool {
  let a = double_action_bench_claim(left)
  let b = double_action_bench_claim(right)
  a >= 0 && a == b
}

///|
fn living_bench_indices(bench : Array[@doubles.DoubleOccupant]) -> Array[Int] {
  let out : Array[Int] = []
  for i in 0..<bench.length() {
    if bench[i] == @doubles.Alive {
      out.push(i)
    }
  }
  out
}

///|
fn push_pivot_or_plain(
  actions : Array[@doubles.DoubleAction],
  move_idx : Int,
  chosen : @doubles.DoubleSlot?,
  can_mega : Bool,
  pivot : Bool,
  benches : Array[Int],
) -> Unit {
  if pivot && benches.length() > 0 {
    for b in benches {
      match chosen {
        Some(slot) => {
          actions.push(@doubles.UseOnSwitch(move_idx, slot, b))
          if can_mega {
            actions.push(@doubles.MegaOnSwitch(move_idx, slot, b))
          }
        }
        None => {
          actions.push(@doubles.UseSwitch(move_idx, b))
          if can_mega {
            actions.push(@doubles.MegaSwitch(move_idx, b))
          }
        }
      }
    }
  } else {
    match chosen {
      Some(slot) => {
        actions.push(@doubles.UseOn(move_idx, slot))
        if can_mega {
          actions.push(@doubles.MegaOn(move_idx, slot))
        }
      }
      None => {
        actions.push(@doubles.Use(move_idx))
        if can_mega {
          actions.push(@doubles.Mega(move_idx))
        }
      }
    }
  }
}

///|
fn pivot_squad_of(
  action : @doubles.DoubleAction?,
  bench_ids : Array[Int],
) -> Int {
  match action {
    Some(a) => {
      let bench = double_action_pivot_bench(a)
      if bench >= 0 && bench < bench_ids.length() {
        bench_ids[bench]
      } else {
        -1
      }
    }
    None => -1
  }
}

///|
fn squad_on_side(state : DoubleFieldHp, is_me : Bool, squad : Int) -> Bool {
  let base = if is_me { 0 } else { 2 }
  (base < state.pos.length() && state.pos[base] == squad) ||
  (
    base + 1 < state.pos.length() && state.pos[base + 1] == squad
  )
}

///|
fn perform_double_pivot(
  state : DoubleFieldHp,
  actor : DoubleActor,
  my : Array[Combatant],
  opp : Array[Combatant],
  baton? : Bool = false,
) -> Unit {
  if actor.pivot_squad < 0 {
    return
  }
  let origin = live_slot(state, actor)
  if hp_at(state, origin) <= 0 {
    return
  }
  if slot_index(origin) >= state.pos.length() ||
    state.pos[slot_index(origin)] != actor.squad {
    return
  }
  let hps = if actor.is_me { state.my_hp } else { state.opp_hp }
  let dest = actor.pivot_squad
  if dest < 0 || dest >= hps.length() || hps[dest] <= 0 {
    return
  }
  if squad_on_side(state, actor.is_me, dest) {
    return
  }
  set_slot_squad(state, slot_index(origin), dest, baton~)
  apply_pending_entry_hazards(state, my, opp)
  fire_entry_intimidate(state, my, opp)
}

///|
/// 命中して使用者が生き残ったあと、行動に入っている控えへ出る。
/// 控えがひんし、すでに場にいる、使用者がひんし、命中していないときは出ない。
fn maybe_double_pivot(
  state : DoubleFieldHp,
  actor : DoubleActor,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  let connected = state.pivot_hit != 0
  state.pivot_hit = 0
  if !connected {
    return
  }
  perform_double_pivot(state, actor, my, opp)
}

///|
/// バトンタッチの交代。対象は自分でまもるに防がれない。
/// 長さ 7 のランク、こんらん、急所ブーストを控えへ渡す。
fn maybe_double_baton_pass(
  state : DoubleFieldHp,
  actor : DoubleActor,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  perform_double_pivot(state, actor, my, opp, baton=true)
}

///|
/// すてゼリフの命中解決。対象の攻撃・特攻を各 -1 し、boost が成功したか返す。
/// クリアボディ等・フラワーベール（味方を含む）・下限では false で交代しない。
/// まけんき / かちきは低下が先に乗るので true で交代する。しろいハーブは低下後に戻す。
fn apply_double_parting_shot(
  state : DoubleFieldHp,
  target : @doubles.DoubleSlot,
  mv : @model.Move,
  atk : Combatant,
  def : Combatant,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Bool {
  if hp_at(state, target) <= 0 {
    return false
  }
  let idx = slot_index(target)
  let seen = defender_for_mold_breaker(atk, def)
  if flower_veil_blocks(state, idx, seen, my, opp) {
    return false
  }
  let pre_ranks = read_ranks(state, idx)
  if !parting_shot_boost_succeeds(
      pre_ranks, seen.ability, seen.pokemon.type1, seen.pokemon.type2,
    ) {
    return false
  }
  if mv.stat_effects.length() == 0 {
    let before = rank_before(state, idx)
    let opp_ranks = read_ranks(state, idx)
    apply_parting_shot_drops(
      opp_ranks, true, mv, seen.ability, seen.pokemon.type1, seen.pokemon.type2,
    )
    write_ranks(state, idx, opp_ranks)
    settle_double_slot(state, idx, before, my, opp)
  }
  true
}

///|
fn expand_pivot_action(
  action : @doubles.DoubleAction,
  mon : Combatant,
  benches : Array[Int],
) -> Array[@doubles.DoubleAction] {
  let idx = double_action_move_index(action)
  if idx < 0 || idx >= mon.moves.length() || benches.length() == 0 {
    return [action]
  }
  if !is_double_pivot_move(mon.moves[idx].name) {
    return [action]
  }
  let chosen = double_action_chosen(action)
  let mega = action_declares_mega(action)
  let out : Array[@doubles.DoubleAction] = []
  for b in benches {
    match chosen {
      Some(slot) =>
        if mega {
          out.push(@doubles.MegaOnSwitch(idx, slot, b))
        } else {
          out.push(@doubles.UseOnSwitch(idx, slot, b))
        }
      None =>
        if mega {
          out.push(@doubles.MegaSwitch(idx, b))
        } else {
          out.push(@doubles.UseSwitch(idx, b))
        }
    }
  }
  out
}

///|
fn expand_pivot_option(
  action : @doubles.DoubleAction?,
  mon : Combatant,
  benches : Array[Int],
) -> Array[@doubles.DoubleAction?] {
  match action {
    None => [None]
    Some(a) => {
      let expanded = expand_pivot_action(a, mon, benches)
      let out : Array[@doubles.DoubleAction?] = []
      for e in expanded {
        out.push(Some(e))
      }
      out
    }
  }
}

///|
/// 段階 1 の同時行動へ、生きている控えがあるときの命中後交代を足す。
/// 先発の段階 1 は控え 2 体が生きている前提（`side_joints`）。
fn expand_pivot_joints(
  joints : Array[@doubles.DoubleJointAction],
  left : Combatant,
  right : Combatant,
) -> Array[@doubles.DoubleJointAction] {
  let benches = [0, 1]
  let out : Array[@doubles.DoubleJointAction] = []
  for joint in joints {
    let ls = expand_pivot_option(joint.left, left, benches)
    let rs = expand_pivot_option(joint.right, right, benches)
    for l in ls {
      for r in rs {
        if !double_claims_conflict(l, r) &&
          !(option_declares_mega(l) && option_declares_mega(r)) {
          out.push({ left: l, right: r })
        }
      }
    }
  }
  out
}

///|
fn strip_pivot_if_bound(action : @doubles.DoubleAction) -> @doubles.DoubleAction {
  match action {
    @doubles.UseSwitch(i, _) => @doubles.Use(i)
    @doubles.UseOnSwitch(i, slot, _) => @doubles.UseOn(i, slot)
    @doubles.MegaSwitch(i, _) => @doubles.Mega(i)
    @doubles.MegaOnSwitch(i, slot, _) => @doubles.MegaOn(i, slot)
    other => other
  }
}
