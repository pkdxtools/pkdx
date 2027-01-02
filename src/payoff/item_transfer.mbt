///|
pub fn is_thief_move(move_name : String) -> Bool {
  move_name == "どろぼう" || move_name == "ほしがる"
}

///|
pub fn is_item_swap_move(move_name : String) -> Bool {
  move_name == "トリック" || move_name == "すりかえ"
}

///|
pub fn is_item_transfer_move(move_name : String) -> Bool {
  is_thief_move(move_name) || is_item_swap_move(move_name)
}

///|
fn transfer_flags(flags : Array[Bool], n : Int) -> Array[Bool] {
  Array::makei(n, fn(i) { i < flags.length() && flags[i] })
}

///|
fn transfer_overrides(items : Array[String?], n : Int) -> Array[String?] {
  Array::makei(n, fn(i) {
    if i < items.length() {
      items[i]
    } else {
      None
    }
  })
}

///|
fn write_slot_item(
  flags : Array[Bool],
  items : Array[String?],
  n : Int,
  slot : Int,
  item : String,
) -> (Array[Bool], Array[String?]) {
  let next_flags = transfer_flags(flags, n)
  let next_items = transfer_overrides(items, n)
  if item == "" {
    next_flags[slot] = true
    next_items[slot] = None
  } else {
    next_flags[slot] = false
    next_items[slot] = Some(item)
  }
  (next_flags, next_items)
}

///|
fn mark_choice_void(s : SwitchingGameState, is_me : Bool) -> SwitchingGameState {
  if is_me {
    { ..s, my_choice: CHOICE_VOID }
  } else {
    { ..s, opp_choice: CHOICE_VOID }
  }
}

///|
fn item_transfer_leaf(
  s : SwitchingGameState,
  attacker_is_me : Bool,
  attacker_slot : Int,
  defender_slot : Int,
  attacker : Combatant,
  defender : Combatant,
  mv : @model.Move,
  defender_acted : Bool,
) -> SwitchingGameState {
  let my_n = s.my_hps.length()
  let opp_n = s.opp_hps.length()
  let (atk_hps, def_hps, atk_flags, atk_items, def_flags, def_items) = if attacker_is_me {
    (s.my_hps, s.opp_hps, s.my_item_consumed, s.my_item_override, s.opp_item_consumed, s.opp_item_override)
  } else {
    (s.opp_hps, s.my_hps, s.opp_item_consumed, s.opp_item_override, s.my_item_consumed, s.my_item_override)
  }
  let atk_n = if attacker_is_me { my_n } else { opp_n }
  let def_n = if attacker_is_me { opp_n } else { my_n }
  if attacker_slot < 0 ||
    attacker_slot >= atk_hps.length() ||
    defender_slot < 0 ||
    defender_slot >= def_hps.length() {
    return s
  }
  if atk_hps[attacker_slot] <= 0 || def_hps[defender_slot] <= 0 {
    return s
  }
  let atk_item = slot_item_now(attacker.item, atk_flags, atk_items, attacker_slot)
  let def_item = slot_item_now(defender.item, def_flags, def_items, defender_slot)
  let atk_c = { ..attacker, item: atk_item }
  let def_c = { ..defender, item: def_item }
  let (new_atk, new_def) = if is_thief_move(mv.name) {
    if atk_item != "" || def_item == "" || !knock_off_removes(def_c, attacker.ability) {
      return s
    }
    if is_own_mega_stone({ ..attacker, item: def_item }) {
      return s
    }
    (def_item, "")
  } else {
    if defender.ability == "ねんちゃく" && !breaks_holder_ability(attacker.ability) {
      return s
    }
    if atk_item == "" && def_item == "" {
      return s
    }
    if def_item != "" && !knock_off_removes(def_c, attacker.ability) {
      return s
    }
    if atk_item != "" && !knock_off_can_take(atk_c) {
      return s
    }
    if atk_item != "" && is_own_mega_stone({ ..defender, item: atk_item }) {
      return s
    }
    if def_item != "" && is_own_mega_stone({ ..attacker, item: def_item }) {
      return s
    }
    (def_item, atk_item)
  }
  let (atk_flags2, atk_items2) = write_slot_item(
    atk_flags, atk_items, atk_n, attacker_slot, new_atk,
  )
  let (def_flags2, def_items2) = write_slot_item(
    def_flags, def_items, def_n, defender_slot, new_def,
  )
  let moved = if attacker_is_me {
    {
      ..s,
      my_item_consumed: atk_flags2,
      my_item_override: atk_items2,
      opp_item_consumed: def_flags2,
      opp_item_override: def_items2,
    }
  } else {
    {
      ..s,
      opp_item_consumed: atk_flags2,
      opp_item_override: atk_items2,
      my_item_consumed: def_flags2,
      my_item_override: def_items2,
    }
  }
  let with_own_void = if new_atk == CHOICE_SCARF {
    mark_choice_void(moved, attacker_is_me)
  } else {
    moved
  }
  if defender_acted && new_def == CHOICE_SCARF {
    mark_choice_void(with_own_void, !attacker_is_me)
  } else {
    with_own_void
  }
}

///|
pub fn item_transfer_after_hit_leaves(
  leaves : Array[(Double, SwitchingGameState)],
  attacker_is_me : Bool,
  attacker_slot : Int,
  defender_slot : Int,
  attacker : Combatant,
  defender : Combatant,
  mv : @model.Move,
  defender_acted : Bool,
) -> Array[(Double, SwitchingGameState)] {
  if !is_item_transfer_move(mv.name) {
    return leaves
  }
  leaves.map(fn(leaf) {
    (
      leaf.0,
      item_transfer_leaf(
        leaf.1,
        attacker_is_me,
        attacker_slot,
        defender_slot,
        attacker,
        defender,
        mv,
        defender_acted,
      ),
    )
  })
}

///|
fn outcomes_hit(outcomes : Array[@model.DamageOutcome]) -> Bool {
  for outcome in outcomes {
    if outcome.hits_count > 0 {
      return true
    }
  }
  false
}

///|
pub fn item_hit_leaves(
  leaves : Array[(Double, SwitchingGameState)],
  outcomes : Array[@model.DamageOutcome],
  attacker_is_me : Bool,
  attacker_slot : Int,
  defender_slot : Int,
  attacker : Combatant,
  defender : Combatant,
  mv : @model.Move,
  defender_acted : Bool,
) -> Array[(Double, SwitchingGameState)] {
  if !outcomes_hit(outcomes) {
    return leaves
  }
  let after_knock = knock_off_after_hit_leaves(
    leaves,
    attacker_is_me,
    attacker_slot,
    defender_slot,
    defender,
    attacker.ability,
    mv,
  )
  item_transfer_after_hit_leaves(
    after_knock,
    attacker_is_me,
    attacker_slot,
    defender_slot,
    attacker,
    defender,
    mv,
    defender_acted,
  )
}

///|
pub fn item_transfer_mc_landed(
  mv : @model.Move,
  hp_before : Int,
  hp_after : Int,
  immune : Bool,
) -> Bool {
  if is_thief_move(mv.name) {
    hp_after < hp_before
  } else {
    !immune
  }
}

///|
fn mc_set_slot_item(
  base : Array[Combatant],
  team : Array[Combatant],
  consumed : Array[Bool],
  slot : Int,
  item : String,
) -> Unit {
  if item == "" {
    consumed[slot] = true
  } else {
    consumed[slot] = false
    base[slot] = { ..base[slot], item }
    team[slot] = { ..team[slot], item }
  }
}

///|
pub fn item_transfer_mc_after_hit(
  mv : @model.Move,
  landed : Bool,
  attacker_is_own : Bool,
  atk_base : Array[Combatant],
  atk_team : Array[Combatant],
  atk_consumed : Array[Bool],
  atk_slot : Int,
  atk_hp : Int,
  atk_ability : String,
  def_base : Array[Combatant],
  def_team : Array[Combatant],
  def_consumed : Array[Bool],
  def_slot : Int,
  def_hp : Int,
  defender_acted : Bool,
  turn_void : Array[Bool],
) -> Unit {
  if !is_item_transfer_move(mv.name) || !landed || atk_hp <= 0 || def_hp <= 0 {
    return
  }
  if atk_slot < 0 ||
    atk_slot >= atk_team.length() ||
    def_slot < 0 ||
    def_slot >= def_team.length() {
    return
  }
  let atk_item = if atk_consumed[atk_slot] { "" } else { atk_team[atk_slot].item }
  let def_item = if def_consumed[def_slot] { "" } else { def_team[def_slot].item }
  let def_c = { ..def_team[def_slot], item: def_item }
  let atk_c = { ..atk_team[atk_slot], item: atk_item }
  let (new_atk, new_def) = if is_thief_move(mv.name) {
    if atk_item != "" || def_item == "" || !knock_off_removes(def_c, atk_ability) {
      return
    }
    if is_own_mega_stone({ ..atk_c, item: def_item }) {
      return
    }
    (def_item, "")
  } else {
    if def_c.ability == "ねんちゃく" && !breaks_holder_ability(atk_ability) {
      return
    }
    if atk_item == "" && def_item == "" {
      return
    }
    if def_item != "" && !knock_off_removes(def_c, atk_ability) {
      return
    }
    if atk_item != "" && !knock_off_can_take(atk_c) {
      return
    }
    if atk_item != "" && is_own_mega_stone({ ..def_c, item: atk_item }) {
      return
    }
    if def_item != "" && is_own_mega_stone({ ..atk_c, item: def_item }) {
      return
    }
    (def_item, atk_item)
  }
  mc_set_slot_item(atk_base, atk_team, atk_consumed, atk_slot, new_atk)
  mc_set_slot_item(def_base, def_team, def_consumed, def_slot, new_def)
  let atk_side = if attacker_is_own { 0 } else { 1 }
  let def_side = 1 - atk_side
  if new_atk == CHOICE_SCARF {
    turn_void[atk_side] = true
  }
  if defender_acted && new_def == CHOICE_SCARF {
    turn_void[def_side] = true
  }
}
