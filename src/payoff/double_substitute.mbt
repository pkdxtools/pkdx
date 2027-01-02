///|
/// ダブルのみがわり。身代わり HP は場のスロットごと（`DoubleFieldHp.sub`、添字は
/// `slot_index`）。入力に みがわり が無い (`sub_live = 0`) ときは全関数が何もしない。
/// 単体の判定（費用・失敗・吸収・ブロック・バイパス）は `substitute.mbt` を使う。
/// 多段の段割りは `DoubleCachedHit.hits`（命中数の期待値）で均等割り。

///|
fn dsub_roster_live(my : Array[Combatant], opp : Array[Combatant]) -> Int {
  for mon in my {
    for mv in mon.moves {
      if is_substitute_move(mv.name) {
        return 1
      }
    }
  }
  for mon in opp {
    for mv in mon.moves {
      if is_substitute_move(mv.name) {
        return 1
      }
    }
  }
  0
}

///|
fn dsub_at(s : DoubleFieldHp, slot : @doubles.DoubleSlot) -> Int {
  if s.sub_live == 0 {
    0
  } else {
    s.sub[slot_index(slot)]
  }
}

///|
fn dsub_clear_slot(s : DoubleFieldHp, idx : Int) -> Unit {
  if s.sub_live != 0 && idx >= 0 && idx < s.sub.length() {
    s.sub[idx] = 0
  }
}

///|
fn dsub_clear_all(s : DoubleFieldHp) -> Unit {
  if s.sub_live != 0 {
    for i in 0..<s.sub.length() {
      s.sub[i] = 0
    }
  }
}

///|
/// メモキー用の 2 語。`Int` は 32 bit なので 1 語に 4 スロットは入らない。
/// 各スロットの残り HP（最大 HP / 4）は 15 bit に収まる。
fn dsub_pack_lo(s : DoubleFieldHp) -> Int {
  if s.sub_live == 0 {
    0
  } else {
    s.sub[0] + s.sub[1] * 32768
  }
}

///|
fn dsub_pack_hi(s : DoubleFieldHp) -> Int {
  if s.sub_live == 0 {
    0
  } else {
    s.sub[2] + s.sub[3] * 32768
  }
}

///|
fn dsub_use(s : DoubleFieldHp, slot : @doubles.DoubleSlot, max_hp : Int) -> Unit {
  if s.sub_live == 0 {
    return
  }
  let hp = hp_at(s, slot)
  let i = slot_index(slot)
  if substitute_use_fails(hp, max_hp, s.sub[i]) {
    return
  }
  set_hp(s, slot, hp - substitute_cost(max_hp))
  s.sub[i] = substitute_cost(max_hp)
}

///|
fn dsub_blocks_hit(
  s : DoubleFieldHp,
  target : @doubles.DoubleSlot,
  attacker_ability : String,
  mv : @model.Move,
) -> Bool {
  s.sub_live != 0 && substitute_blocks_hit(dsub_at(s, target), attacker_ability, mv)
}

///|
fn dsub_blocks_status(
  s : DoubleFieldHp,
  target : @doubles.DoubleSlot,
  attacker_ability : String,
  mv : @model.Move,
) -> Bool {
  s.sub_live != 0 &&
  substitute_blocks_status_move(dsub_at(s, target), attacker_ability, mv)
}

///|
/// 身代わりが割れたあとの段は本体へ通す（`substitute_absorb` の leftover）。
fn dsub_absorb(
  s : DoubleFieldHp,
  target : @doubles.DoubleSlot,
  dmg : Int,
  hits : Int,
) -> Unit {
  if dmg <= 0 {
    return
  }
  let i = slot_index(target)
  let (sub_after, _, leftover, left_hits) = substitute_absorb(s.sub[i], dmg, hits)
  s.sub[i] = sub_after
  if left_hits > 0 && leftover > 0 {
    inflict(s, target, leftover)
  }
}

///|
fn dsub_or_inflict(
  s : DoubleFieldHp,
  target : @doubles.DoubleSlot,
  dmg : Int,
  hits : Int,
  attacker_ability : String,
  mv : @model.Move,
) -> Unit {
  if dsub_blocks_hit(s, target, attacker_ability, mv) {
    dsub_absorb(s, target, dmg, hits)
  } else {
    inflict(s, target, dmg)
  }
}

///|
fn dsub_reaches_body(
  s : DoubleFieldHp,
  target : @doubles.DoubleSlot,
  attacker_ability : String,
  mv : @model.Move,
  dmg : Int,
  hits : Int,
) -> Bool {
  if !dsub_blocks_hit(s, target, attacker_ability, mv) {
    true
  } else if dmg <= 0 {
    false
  } else {
    let (_, _, leftover, left_hits) = substitute_absorb(
      s.sub[slot_index(target)],
      dmg,
      hits,
    )
    left_hits > 0 && leftover > 0
  }
}

///|
fn dsub_swap_slots(s : DoubleFieldHp, i : Int, j : Int) -> Unit {
  if s.sub_live != 0 {
    exchange_ints(s.sub, i, j)
  }
}

///|
fn dsub_absorbs_whole(
  s : DoubleFieldHp,
  target : @doubles.DoubleSlot,
  hp_before : Int,
  sub_before : Int,
) -> Bool {
  sub_before > dsub_at(s, target) && hp_at(s, target) >= hp_before
}
