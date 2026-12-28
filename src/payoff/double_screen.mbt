///|
fn screen_side_base(mine : Bool) -> Int {
  if mine {
    0
  } else {
    3
  }
}

///|
fn screen_count_at(state : DoubleFieldHp, i : Int) -> Int {
  if i >= 0 && i < state.screens.length() {
    state.screens[i]
  } else {
    0
  }
}

///|
fn screens_of_side(state : DoubleFieldHp, mine : Bool) -> Array[Int] {
  if state.screen_live == 0 {
    return []
  }
  let base = screen_side_base(mine)
  [
    screen_count_at(state, base),
    screen_count_at(state, base + 1),
    screen_count_at(state, base + 2),
  ]
}

///|
fn screen_wall_on(
  counts : Array[Int],
  mv : @model.Move,
  atk_ability : String,
) -> @model.Wall {
  if counts.length() < 3 {
    return @model.Wall::NoWall
  }
  screen_wall(counts[0], counts[1], counts[2], mv.category, atk_ability, mv.name)
}

///|
fn hit_wall(
  state : DoubleFieldHp,
  origin : @doubles.DoubleSlot,
  target : @doubles.DoubleSlot,
  mv : @model.Move,
  atk_ability : String,
) -> @model.Wall {
  if state.screen_live == 0 || slot_index(origin) == slot_index(target) {
    return @model.Wall::NoWall
  }
  screen_wall_on(screens_of_side(state, slot_is_mine(target)), mv, atk_ability)
}

///|
fn shatter_side_screens(state : DoubleFieldHp, mine : Bool) -> Unit {
  let base = screen_side_base(mine)
  for k in 0..<3 {
    state.screens[base + k] = 0
  }
}

///|
fn shatter_double_screens(
  state : DoubleFieldHp,
  origin : @doubles.DoubleSlot,
  target : @doubles.DoubleSlot,
  mv : @model.Move,
) -> Unit {
  if state.screen_live == 0 ||
    !breaks_screens(mv.name) ||
    slot_index(origin) == slot_index(target) {
    return
  }
  shatter_side_screens(state, slot_is_mine(target))
}

///|
fn commit_screen_move(
  state : DoubleFieldHp,
  actor : DoubleActor,
  mv : @model.Move,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  let kind = screen_kind(mv.name)
  if kind == 0 {
    return
  }
  if kind == SCREEN_AURORA && state.weather != @model.Weather::Snow {
    return
  }
  let i = screen_side_base(actor.is_me) + kind - 1
  if state.screens[i] > 0 {
    return
  }
  let user = battle_mon(state, actor.is_me, actor.squad, my, opp)
  state.screens[i] = screen_duration(user.item)
}

///|
fn tick_double_screens(state : DoubleFieldHp) -> Unit {
  for i in 0..<6 {
    state.screens[i] = tick_screen(state.screens[i])
  }
}

///|
fn pack_screens(s : DoubleFieldHp) -> Int {
  if s.screen_live == 0 {
    return 0
  }
  let mut out = 0
  for i in 0..<6 {
    out = out * 16 + screen_count_at(s, i)
  }
  out
}

///|
fn roster_screen_live(my : Array[Combatant], opp : Array[Combatant]) -> Int {
  for mon in my {
    for mv in mon.moves {
      if is_screen_move(mv.name) {
        return 1
      }
    }
  }
  for mon in opp {
    for mv in mon.moves {
      if is_screen_move(mv.name) {
        return 1
      }
    }
  }
  0
}

///|
fn living_ally_screens(
  state : DoubleFieldHp,
  is_me : Bool,
  hps : Array[Int],
  actor_squad : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Array[Array[Int]] {
  let squad = if is_me { my } else { opp }
  let side = screens_of_side(state, is_me)
  let none : Array[Int] = []
  let out : Array[Array[Int]] = []
  let n = if hps.length() < squad.length() { hps.length() } else { squad.length() }
  for i in 0..<n {
    if hps[i] > 0 {
      out.push(if i == actor_squad { none } else { side })
    }
  }
  out
}
