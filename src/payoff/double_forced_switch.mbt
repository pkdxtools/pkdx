///|
/// ダブルの強制交代。ドラゴンテール / ともえなげ / ふきとばし / ほえる。
/// 命中して対象スロットが生き残り、相手側に生きている控えがいるとき、
/// 対象をその控えの一様分布で入れ替える。DP は控えごとの chance node、
/// MC は一様乱択。入場は `set_slot_squad` のあと設置といかく。
/// もう一方の相手スロットにいる控えは `bench_squads` が外す。
/// すてゼリフとバトンタッチは入れない。

///|
fn double_force_dests(
  state : DoubleFieldHp,
  target : @doubles.DoubleSlot,
) -> Array[Int] {
  let is_me = slot_is_mine(target)
  let ids = bench_squads(state, is_me)
  let hps = side_hps(state, is_me)
  let out : Array[Int] = []
  for id in ids {
    if id >= 0 &&
      id < hps.length() &&
      hps[id] > 0 &&
      !squad_on_side(state, is_me, id) {
      out.push(id)
    }
  }
  out
}

///|
fn apply_double_forced_switch(
  state : DoubleFieldHp,
  target : @doubles.DoubleSlot,
  dest : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  set_slot_squad(state, slot_index(target), dest)
  apply_pending_entry_hazards(state, my, opp)
  fire_entry_intimidate(state, my, opp)
}

///|
fn double_force_should_switch(
  state : DoubleFieldHp,
  actor : DoubleActor,
  target : @doubles.DoubleSlot,
  connected : Bool,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Bool {
  if !connected {
    return false
  }
  let atk = battle_mon(state, actor.is_me, actor.squad, my, opp)
  if actor.move_idx < 0 || actor.move_idx >= atk.moves.length() {
    return false
  }
  let mv = atk.moves[actor.move_idx]
  if !is_forced_switch_move(mv.name) {
    return false
  }
  if hp_at(state, target) <= 0 {
    return false
  }
  let def = defender_of(state, target, my, opp)
  if forced_switch_type_blocked(mv, def, state.weather) {
    return false
  }
  double_force_dests(state, target).length() > 0
}

///|
/// 命中解決のあと、強制交代の chance node を通してから残りを続ける。
fn continue_after_double_force(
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
  connected : Bool,
) -> Double {
  let actor = actors[actor_idx]
  let cont = fn(s : DoubleFieldHp) -> Double {
    eval_turn(
      cache, s, actors, actor_idx, pending, hit_idx + 1, true, my, opp, finish,
      branch_secondary=branch_secondary,
      dealt=dealt,
      landed=landed,
    )
  }
  if !double_force_should_switch(state, actor, target, connected, my, opp) {
    return cont(state)
  }
  let dests = double_force_dests(state, target)
  if dests.length() == 1 {
    apply_double_forced_switch(state, target, dests[0], my, opp)
    return cont(state)
  }
  let p = 1.0 / dests.length().to_double()
  let mut acc = 0.0
  for dest in dests {
    let branch = copy_field(state)
    apply_double_forced_switch(branch, target, dest, my, opp)
    acc = acc + p * cont(branch)
  }
  acc
}

///|
/// MC: 命中して対象が生き残った強制交代を、生きている控えから一様に選ぶ。
fn maybe_double_forced_switch_sampled(
  state : DoubleFieldHp,
  actor : DoubleActor,
  target : @doubles.DoubleSlot,
  connected : Bool,
  rng : @random.Rand,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  if !double_force_should_switch(state, actor, target, connected, my, opp) {
    return
  }
  let dests = double_force_dests(state, target)
  let dest = dests[rng.int(limit=dests.length())]
  apply_double_forced_switch(state, target, dest, my, opp)
}

///|
fn actor_squad_on_field(state : DoubleFieldHp, actor : DoubleActor) -> Bool {
  squad_on_side(state, actor.is_me, actor.squad)
}
