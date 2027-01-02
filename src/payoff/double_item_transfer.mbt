///|
fn roster_item_transfer_live(my : Array[Combatant], opp : Array[Combatant]) -> Int {
  for mon in my {
    for mv in mon.moves {
      if is_item_transfer_move(mv.name) {
        return 1
      }
    }
  }
  for mon in opp {
    for mv in mon.moves {
      if is_item_transfer_move(mv.name) {
        return 1
      }
    }
  }
  0
}

///|
fn pack_moved_items(s : DoubleFieldHp) -> String {
  if s.item_live == 0 {
    ""
  } else {
    let mut out = ""
    for x in s.item_moved {
      out = out + x + "|"
    }
    out
  }
}

///|
fn write_held_item(
  s : DoubleFieldHp,
  mine : Bool,
  squad : Int,
  item : String,
) -> Unit {
  if item == "" {
    mark_item_used(s, mine, squad)
  } else {
    clear_item_used(s, mine, squad)
    set_moved_item(s, mine, squad, item)
  }
}

///|
fn double_item_transfer_hit(
  s : DoubleFieldHp,
  origin : @doubles.DoubleSlot,
  target : @doubles.DoubleSlot,
  mv : @model.Move,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  if s.item_live == 0 ||
    !is_item_transfer_move(mv.name) ||
    slot_index(origin) == slot_index(target) ||
    hp_at(s, origin) <= 0 ||
    hp_at(s, target) <= 0 {
    return
  }
  let atk_mine = slot_is_mine(origin)
  let atk_squad = s.pos[slot_index(origin)]
  let def_mine = slot_is_mine(target)
  let def_squad = s.pos[slot_index(target)]
  let atk = battle_mon(s, atk_mine, atk_squad, my, opp)
  let def = battle_mon(s, def_mine, def_squad, my, opp)
  match item_transfer_outcome(mv.name, atk, def) {
    Some((new_atk, new_def)) => {
      write_held_item(s, atk_mine, atk_squad, new_atk)
      write_held_item(s, def_mine, def_squad, new_def)
    }
    None => ()
  }
}

///|
// WHY: 移しと はたきおとす は持ち物の効果がダメージと状態に出ないので、刈り込みの比較では同じ技に見える。
fn item_move_protected(move_name : String) -> Bool {
  is_item_transfer_move(move_name) || is_knock_off(move_name)
}
