///|
fn double_knock_off_remove(
  s : DoubleFieldHp,
  origin : @doubles.DoubleSlot,
  target : @doubles.DoubleSlot,
  def : Combatant,
  atk_ability : String,
) -> Unit {
  if hp_at(s, origin) <= 0 || !knock_off_removes(def, atk_ability) {
    return
  }
  mark_item_used(s, slot_is_mine(target), at_or0(s.pos, slot_index(target)))
}

///|
fn double_land_damage(
  s : DoubleFieldHp,
  origin : @doubles.DoubleSlot,
  target : @doubles.DoubleSlot,
  mv : @model.Move,
  atk_ability : String,
  hit : DoubleCachedHit,
  dmg : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  let reached = dsub_reaches_body(s, target, atk_ability, mv, dmg, hit.hits)
  dsub_or_inflict(s, target, dmg, hit.hits, atk_ability, mv)
  if is_knock_off(mv.name) && !hit.immune && reached {
    double_knock_off_remove(
      s,
      origin,
      target,
      defender_of(s, target, my, opp),
      atk_ability,
    )
  }
}
