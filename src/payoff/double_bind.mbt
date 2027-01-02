///|
/// ダブルのバインド。持続・ダメージ・交代不可はシングルの `bind.mbt` と同じ。
/// 付与元は相手側の squad。場を離れるか HP が 0 ならダメージを入れずに解除する。
/// `bind_live = 0`（技リストにバインド技が無い）のときは付与・終了・交代判定に入らない。
///
/// ターン数はニブル、付与元は別ニブル。0 はなし。自分の squad は 1–4、相手は 5–8。
/// `branch_secondary = false`（DP は全ターンで true を渡す。偽は対照用）のときは他の確率 1 未満の
/// 追加効果と同じく枝を分けず、本文の短い方 (4) だけを付ける。ロールアウトは `rng.int(limit=2)`。

///|
fn bind_src_code(is_me : Bool, squad : Int) -> Int {
  if squad < 0 {
    0
  } else if is_me {
    squad + 1
  } else {
    squad + 5
  }
}

///|
fn field_slot_of(state : DoubleFieldHp, is_me : Bool, squad : Int) -> Int {
  let base = if is_me { 0 } else { 2 }
  if at_or0(state.pos, base) == squad {
    base
  } else if at_or0(state.pos, base + 1) == squad {
    base + 1
  } else {
    -1
  }
}

///|
/// 場にいる付与元の HP。場を離れていれば -1。
fn bind_source_hp(state : DoubleFieldHp, code : Int) -> Int {
  if code <= 0 {
    return 0
  }
  let is_me = code <= 4
  let squad = if is_me { code - 1 } else { code - 5 }
  let idx = field_slot_of(state, is_me, squad)
  if idx < 0 {
    return -1
  }
  let hps = if is_me { state.my_hp } else { state.opp_hp }
  if squad >= 0 && squad < hps.length() { hps[squad] } else { 0 }
}

///|
fn bind_source_item(
  state : DoubleFieldHp,
  code : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> String {
  if code <= 0 {
    return ""
  }
  let is_me = code <= 4
  let squad = if is_me { code - 1 } else { code - 5 }
  let team = if is_me { my } else { opp }
  if squad < 0 || squad >= team.length() {
    ""
  } else {
    held_view(state, is_me, squad, team[squad]).item
  }
}

///|
fn clear_bind_slot(state : DoubleFieldHp, idx : Int) -> Unit {
  state.bind = with_nibble(state.bind, idx, 0)
  state.bind_src = with_nibble(state.bind_src, idx, 0)
}

///|
/// 出ていく体のバインドと、その体が付与したバインドを消す。
fn clear_bind_on_leave(state : DoubleFieldHp, idx : Int, old_squad : Int) -> Unit {
  if state.bind_live == 0 {
    return
  }
  clear_bind_slot(state, idx)
  let code = bind_src_code(idx < 2, old_squad)
  if code == 0 {
    return
  }
  for i in 0..<4 {
    if nibble_at(state.bind_src, i) == code {
      clear_bind_slot(state, i)
    }
  }
}

///|
fn clear_type_on_leave(state : DoubleFieldHp, idx : Int) -> Unit {
  if state.type_live == 0 {
    return
  }
  state.type_lock = with_quint(state.type_lock, idx, 0)
}

///|
fn quint_weight(idx : Int) -> Int {
  if idx == 0 {
    1
  } else if idx == 1 {
    32
  } else if idx == 2 {
    1024
  } else if idx == 3 {
    32768
  } else {
    0
  }
}

///|
fn quint_at(bits : Int, idx : Int) -> Int {
  let w = quint_weight(idx)
  if w == 0 { 0 } else { (bits / w) % 32 }
}

///|
fn with_quint(bits : Int, idx : Int, value : Int) -> Int {
  let w = quint_weight(idx)
  if w == 0 {
    return bits
  }
  let cur = (bits / w) % 32
  let v = if value < 0 {
    0
  } else if value > 31 {
    31
  } else {
    value
  }
  bits - cur * w + v * w
}

///|
fn swap_quints(bits : Int, i : Int, j : Int) -> Int {
  let a = quint_at(bits, i)
  let b = quint_at(bits, j)
  with_quint(with_quint(bits, i, b), j, a)
}

///|
fn swap_bind_and_type(state : DoubleFieldHp, i : Int, j : Int) -> Unit {
  if state.bind_live != 0 {
    state.bind = swap_nibbles(state.bind, i, j)
    state.bind_src = swap_nibbles(state.bind_src, i, j)
  }
  if state.type_live != 0 {
    state.type_lock = swap_quints(state.type_lock, i, j)
  }
}

///|
fn type_nibble(name : String) -> Int {
  match @types.type_from_jp(name) {
    None => 0
    Some(t) => {
      let mut i = 0
      for x in @types.all_types {
        i = i + 1
        if x == t {
          return i
        }
      }
      0
    }
  }
}

///|
fn type_from_nibble(n : Int) -> String {
  if n <= 0 || n > @types.all_types.length() {
    ""
  } else {
    @types.type_to_jp(@types.all_types[n - 1])
  }
}

///|
fn mon_with_type_lock(mon : Combatant, code : Int) -> Combatant {
  if code == 0 || mon.tera_type != "" {
    return mon
  }
  let t = type_from_nibble(code)
  if t == "" {
    return mon
  }
  let locked = { ..mon.pokemon, type1: t, type2: "" }
  { ..mon, pokemon: locked }
}

///|
fn apply_double_conversion(
  state : DoubleFieldHp,
  actor : DoubleActor,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  if state.type_live == 0 {
    return
  }
  let mon = battle_mon(state, actor.is_me, actor.squad, my, opp)
  if mon.tera_type != "" || mon.moves.length() == 0 {
    return
  }
  let t = mon.moves[0].type_
  let code = type_nibble(t)
  if code == 0 {
    return
  }
  if mon.pokemon.type1 == t && mon.pokemon.type2 == "" {
    return
  }
  let idx = field_slot_of(state, actor.is_me, actor.squad)
  if idx < 0 {
    return
  }
  state.type_lock = with_quint(state.type_lock, idx, code)
}

///|
fn tick_double_binds(
  state : DoubleFieldHp,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  if state.bind_live == 0 || state.bind == 0 {
    return
  }
  let slots = [
    @doubles.MyLeft, @doubles.MyRight, @doubles.FoeLeft, @doubles.FoeRight,
  ]
  for i in 0..<4 {
    let turns = nibble_at(state.bind, i)
    if turns <= 0 {
      continue
    }
    let slot = slots[i]
    let hp = hp_at(state, slot)
    if hp <= 0 {
      clear_bind_slot(state, i)
      continue
    }
    let code = nibble_at(state.bind_src, i)
    let source_hp = bind_source_hp(state, code)
    if source_hp <= 0 {
      clear_bind_slot(state, i)
      continue
    }
    let mon = defender_of(state, slot, my, opp)
    let item = bind_source_item(state, code, my, opp)
    let (next_hp, next_turns) = tick_one_bind(
      turns, hp, source_hp, combatant_max_hp(mon), mon.ability, item,
    )
    set_hp(state, slot, next_hp)
    if next_turns <= 0 {
      clear_bind_slot(state, i)
    } else {
      state.bind = with_nibble(state.bind, i, next_turns)
    }
  }
}

///|
fn double_bind_free(
  state : DoubleFieldHp,
  slot : @doubles.DoubleSlot,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Bool {
  if state.bind_live == 0 {
    return true
  }
  let turns = nibble_at(state.bind, slot_index(slot))
  if turns <= 0 {
    return true
  }
  let squad = at_or0(state.pos, slot_index(slot))
  let mon = battle_mon(state, slot_is_mine(slot), squad, my, opp)
  bind_switch_free(turns, mon, false, "")
}

///|
fn without_bound_switch(
  state : DoubleFieldHp,
  slot : @doubles.DoubleSlot,
  actions : Array[@doubles.DoubleAction],
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Array[@doubles.DoubleAction] {
  if state.bind_live == 0 || state.bind == 0 {
    return actions
  }
  if double_bind_free(state, slot, my, opp) {
    return actions
  }
  let squad = at_or0(state.pos, slot_index(slot))
  let mon = battle_mon(state, slot_is_mine(slot), squad, my, opp)
  let out : Array[@doubles.DoubleAction] = []
  for a in actions {
    match a {
      @doubles.BenchTo(_) => ()
      _ => {
        let keep = match double_slot_move(mon, a) {
          Some(mv) => is_parting_shot(mv.name)
          None => false
        }
        let next = if keep { a } else { strip_pivot_if_bound(a) }
        let mut dup = false
        for existing in out {
          if existing == next {
            dup = true
            break
          }
        }
        if !dup {
          out.push(next)
        }
      }
    }
  }
  if out.length() == 0 { actions } else { out }
}

///|
fn put_double_bind(
  state : DoubleFieldHp,
  target : @doubles.DoubleSlot,
  actor : DoubleActor,
  turns : Int,
) -> Unit {
  let idx = slot_index(target)
  if nibble_at(state.bind, idx) > 0 || turns <= 0 {
    return
  }
  state.bind = with_nibble(state.bind, idx, turns)
  state.bind_src = with_nibble(
    state.bind_src, idx, bind_src_code(actor.is_me, actor.squad),
  )
}

///|
fn branch_double_bind(
  state : DoubleFieldHp,
  actor : DoubleActor,
  target : @doubles.DoubleSlot,
  mv : @model.Move,
  lost : Int,
  branch_secondary : Bool,
  cont : (DoubleFieldHp) -> Double,
) -> Double {
  if state.bind_live == 0 || !move_binds(mv.name) || lost <= 0 {
    return cont(state)
  }
  if hp_at(state, target) <= 0 {
    return cont(state)
  }
  let idx = slot_index(target)
  if nibble_at(state.bind, idx) > 0 {
    return cont(state)
  }
  if !branch_secondary {
    put_double_bind(state, target, actor, BIND_TURNS_SHORT)
    return cont(state)
  }
  let long = copy_field(state)
  put_double_bind(state, target, actor, BIND_TURNS_SHORT)
  put_double_bind(long, target, actor, BIND_TURNS_LONG)
  0.5 * cont(state) + 0.5 * cont(long)
}

///|
fn apply_double_chance_stat(
  state : DoubleFieldHp,
  actor : DoubleActor,
  target : @doubles.DoubleSlot,
  mv : @model.Move,
  atk : Combatant,
  def : Combatant,
  lost : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Bool {
  if state.stat_live == 0 || lost <= 0 {
    return false
  }
  match chance_stat_spec(mv.name) {
    None => false
    Some((_, tgt, pairs)) => {
      if ability_strips_secondaries(atk.ability) {
        return false
      }
      let self_boost = tgt == 0
      let slot = if self_boost { live_slot(state, actor) } else { target }
      if hp_at(state, slot) <= 0 {
        return false
      }
      let seen = defender_for_mold_breaker(atk, def)
      if !self_boost && ability_blocks_secondary(seen.ability) {
        return false
      }
      let idx = slot_index(slot)
      if !self_boost && flower_veil_blocks(state, idx, seen, my, opp) {
        return false
      }
      let holder = if self_boost { atk } else { seen }
      let before = rank_before(state, idx)
      let ranks = read_ranks(state, idx)
      match chance_changed_ranks(
        ranks, tgt, pairs, holder.ability, holder.pokemon.type1, holder.pokemon.type2,
      ) {
        None => false
        Some(next) => {
          write_ranks(state, idx, next)
          settle_double_slot(state, idx, before, my, opp)
          true
        }
      }
    }
  }
}

///|
fn branch_double_chance(
  state : DoubleFieldHp,
  actor : DoubleActor,
  target : @doubles.DoubleSlot,
  mv : @model.Move,
  atk : Combatant,
  def : Combatant,
  lost : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
  branch_secondary : Bool,
  cont : (DoubleFieldHp) -> Double,
) -> Double {
  let chance = match chance_stat_spec(mv.name) {
    Some((c, _, _)) => c
    None => 0
  }
  if state.stat_live == 0 || chance <= 0 {
    return cont(state)
  }
  if !branch_secondary {
    return cont(state)
  }
  let yes = copy_field(state)
  if !apply_double_chance_stat(yes, actor, target, mv, atk, def, lost, my, opp) {
    return cont(state)
  }
  let p = chance.to_double() / 100.0
  p * cont(yes) + (1.0 - p) * cont(state)
}

///|
fn branch_bind_stat(
  state : DoubleFieldHp,
  actor : DoubleActor,
  target : @doubles.DoubleSlot,
  mv : @model.Move,
  atk : Combatant,
  def : Combatant,
  lost : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
  branch_secondary : Bool,
  cont : (DoubleFieldHp) -> Double,
) -> Double {
  let after_bind = fn(s : DoubleFieldHp) -> Double {
    branch_double_chance(
      s, actor, target, mv, atk, def, lost, my, opp, branch_secondary, cont,
    )
  }
  branch_double_bind(state, actor, target, mv, lost, branch_secondary, after_bind)
}

///|
fn sample_bind_stat(
  state : DoubleFieldHp,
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
  if state.bind_live == 0 && state.stat_live == 0 {
    return
  }
  if state.bind_live != 0 &&
    move_binds(mv.name) &&
    lost > 0 &&
    hp_at(state, target) > 0 &&
    nibble_at(state.bind, slot_index(target)) <= 0 {
    let turns = if rng.int(limit=2) == 0 {
      BIND_TURNS_SHORT
    } else {
      BIND_TURNS_LONG
    }
    put_double_bind(state, target, actor, turns)
  }
  let chance = match chance_stat_spec(mv.name) {
    Some((c, _, _)) => c
    None => 0
  }
  if state.stat_live != 0 && chance > 0 && rng.int(limit=100) < chance {
    let _ = apply_double_chance_stat(
      state, actor, target, mv, atk, def, lost, my, opp,
    )
  }
}
