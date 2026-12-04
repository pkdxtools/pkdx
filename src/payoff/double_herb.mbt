///|
/// ダブルのしろいハーブとものまねハーブ。
///
/// 本文（champout iteminfo）:
/// しろいハーブは能力が下がったとき元に戻して、一度で消える。
/// ものまねハーブは相手の能力が上がったとき同じ上昇をコピーして、一度で消える。
/// 味方の上昇はコピーしない。
///
/// `herb_live == 0` の入力では、このファイルの関数は呼び出し側が呼ばない。
/// 消費は既存の `used_item`。能力の書き込みは `apply_self_stage_delta` /
/// `clear_negative_stages_of`。

///|
fn herb_slot_hp(state : DoubleFieldHp, idx : Int) -> Int {
  if idx < 0 || idx > 3 {
    return 0
  }
  hp_at(state, slot_of_index(idx))
}

///|
fn white_herb_slot(
  state : DoubleFieldHp,
  idx : Int,
  ranks : Array[Int],
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  if herb_slot_hp(state, idx) <= 0 {
    return
  }
  let mine = idx < 2
  let squad = at_or0(state.pos, idx)
  if item_used(state, mine, squad) {
    return
  }
  let mon = mon_at(state, idx, my, opp)
  if !item_clears_negative_stages(mon.item) {
    return
  }
  if clear_negative_stages_of(ranks) {
    write_ranks(state, idx, ranks)
    mark_item_used(state, mine, squad)
  }
}

///|
fn mirror_one_foe(
  state : DoubleFieldHp,
  foe : Int,
  deltas : Array[Int],
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  if deltas.length() == 0 || herb_slot_hp(state, foe) <= 0 {
    return
  }
  let mine = foe < 2
  let squad = at_or0(state.pos, foe)
  if item_used(state, mine, squad) {
    return
  }
  let mon = mon_at(state, foe, my, opp)
  if !item_copies_opponent_boosts(mon.item) {
    return
  }
  let ranks = read_ranks(state, foe)
  apply_copied_stages(ranks, mon.ability, deltas)
  write_ranks(state, foe, ranks)
  mark_item_used(state, mine, squad)
}

///|
fn mirror_foes_of(
  state : DoubleFieldHp,
  idx : Int,
  deltas : Array[Int],
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  if deltas.length() == 0 {
    return
  }
  if idx < 2 {
    mirror_one_foe(state, 2, deltas, my, opp)
    mirror_one_foe(state, 3, deltas, my, opp)
  } else {
    mirror_one_foe(state, 0, deltas, my, opp)
    mirror_one_foe(state, 1, deltas, my, opp)
  }
}

///|
/// 1 スロットの変化のあと。差分はしろいハーブで負を消す前に取る。
fn settle_double_slot(
  state : DoubleFieldHp,
  idx : Int,
  before : Array[Int],
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  if state.herb_live == 0 || before.length() == 0 {
    return
  }
  let after = read_ranks(state, idx)
  let deltas = positive_stage_deltas(before, after)
  white_herb_slot(state, idx, after, my, opp)
  mirror_foes_of(state, idx, deltas, my, opp)
}

///|
/// いかくのように 2 スロットが同時に変わるとき。差分は両方のコピーより前に取る。
fn settle_double_pair(
  state : DoubleFieldHp,
  idx_a : Int,
  before_a : Array[Int],
  idx_b : Int,
  before_b : Array[Int],
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  if state.herb_live == 0 {
    return
  }
  let after_a = if before_a.length() == 0 { [] } else { read_ranks(state, idx_a) }
  let after_b = if before_b.length() == 0 { [] } else { read_ranks(state, idx_b) }
  let d_a = positive_stage_deltas(before_a, after_a)
  let d_b = positive_stage_deltas(before_b, after_b)
  if before_a.length() != 0 {
    white_herb_slot(state, idx_a, after_a, my, opp)
  }
  if before_b.length() != 0 {
    white_herb_slot(state, idx_b, after_b, my, opp)
  }
  mirror_foes_of(state, idx_a, d_a, my, opp)
  mirror_foes_of(state, idx_b, d_b, my, opp)
}

///|
fn rank_before(state : DoubleFieldHp, idx : Int) -> Array[Int] {
  if state.herb_live == 0 {
    []
  } else {
    read_ranks(state, idx)
  }
}
