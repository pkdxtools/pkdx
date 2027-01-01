///|
/// ひらいしんとよびみず。範囲は寄せない。よびみずがいない入力は drain_live = 0。

fn drd_bolt() -> @model.Move {
  mk_move("１０まんボルト", "でんき", @model.Special, 90)
}

///|
fn drd_spa(field : DoubleFieldHp, slot : Int) -> Int {
  field_rank(field, slot, 2)
}

///|
fn drd_turn(
  left : Combatant,
  right : Combatant,
  foe : Combatant,
  aim : @doubles.DoubleSlot,
  code : Int,
  left_act : @doubles.DoubleAction?,
  right_act : @doubles.DoubleAction?,
) -> DoubleFieldHp {
  de_field(
    de_four(left, right, dg_dead(), dg_dead()),
    dg_side(foe),
    [[7], [7], [7], [7]],
    dg_targets([code]),
    left_act,
    right_act,
    Some(@doubles.UseOn(0, aim)),
    None,
  )
}

///|
fn drd_open(
  my : Array[Combatant],
  opp : Array[Combatant],
  my_t : Array[Array[Int]],
  opp_t : Array[Array[Int]],
  my_left : @doubles.DoubleAction?,
  my_right : @doubles.DoubleAction?,
  opp_left : @doubles.DoubleAction?,
  opp_right : @doubles.DoubleAction?,
  prep : (DoubleFieldHp) -> Unit,
) -> DoubleFieldHp {
  let state = fresh_field(my, opp)
  prep(state)
  let (_, field) = resolve_opening_turn(
    new_double_eval(),
    state,
    my,
    opp,
    my_t,
    opp_t,
    my_left,
    my_right,
    opp_left,
    opp_right,
  )
  field
}

///|
test "lightning rod pulls a foe electric move onto the holder" {
  let bolt = drd_bolt()
  let frail = de_mon("Frail", "ノーマル", 220, 40, 80, 40, 80, 20, de_splash())
  let rod = de_mon(
    "Rod", "ノーマル", 200, 40, 80, 80, 80, 30, de_splash(), ability="ひらいしん",
  )
  let foe = de_mon("Foe", "ノーマル", 200, 40, 80, 140, 80, 90, bolt)
  let field = drd_turn(
    frail, rod, foe, @doubles.MyLeft, 0, Some(@doubles.Use(0)), None,
  )
  assert_true(double_move_mean(foe, frail, bolt) > 0)
  assert_true(field.my_hp[0] == 220)
  assert_true(field.my_hp[1] == 200)
  assert_true(drd_spa(field, 0) == 0)
  assert_true(drd_spa(field, 1) == 1)
  assert_true(field.opp_hp[0] == 200)
}

///|
test "an ally electric move is also drawn to lightning rod" {
  let bolt = drd_bolt()
  let user = de_mon("User", "ノーマル", 180, 40, 80, 130, 80, 40, bolt)
  let rod = de_mon(
    "Rod", "ノーマル", 200, 40, 80, 80, 80, 20, de_splash(), ability="ひらいしん",
  )
  let foe = de_mon("Foe", "ノーマル", 210, 40, 80, 40, 80, 10, de_splash())
  let field = de_field(
    de_four(user, rod, dg_dead(), dg_dead()),
    dg_side(foe),
    [[0], [7], [7], [7]],
    [[7], [7], [7], [7]],
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    Some(@doubles.Use(0)),
    None,
    None,
  )
  assert_true(field.opp_hp[0] == 210)
  assert_true(field.my_hp[0] == 180)
  assert_true(field.my_hp[1] == 200)
  assert_true(drd_spa(field, 1) == 1)
  assert_true(drd_spa(field, 0) == 0)
}

///|
test "the user does not draw its own electric move" {
  crit_override(Some(false))
  let bolt = drd_bolt()
  let rod = de_mon(
    "Rod", "ノーマル", 200, 40, 80, 140, 80, 80, bolt, ability="ひらいしん",
  )
  let foe = de_mon("Foe", "ノーマル", 220, 40, 90, 40, 90, 20, de_splash())
  let field = de_field(
    de_four(rod, dg_dead(), dg_dead(), dg_dead()),
    dg_side(foe),
    dg_targets([0]),
    [[7], [7], [7], [7]],
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    None,
    None,
    None,
  )
  let dmg = double_move_mean(rod, foe, bolt)
  assert_true(dmg > 0)
  assert_true(field.opp_hp[0] == 220 - dmg)
  assert_true(drd_spa(field, 0) == 0)
  crit_override(None)
}

///|
test "ground type lightning rod still nullifies and raises spa" {
  let bolt = drd_bolt()
  let rod = de_mon(
    "Rod", "じめん", 200, 40, 80, 80, 80, 30, de_splash(), ability="ひらいしん",
  )
  let foe = de_mon("Foe", "ノーマル", 200, 40, 80, 140, 80, 90, bolt)
  let field = drd_turn(
    rod, dg_dead(), foe, @doubles.MyLeft, 0, None, None,
  )
  assert_true(field.my_hp[0] == 200)
  assert_true(drd_spa(field, 0) == 1)
}

///|
test "a missed electric move still boosts lightning rod" {
  let bolt = mk_move("１０まんボルト", "でんき", @model.Special, 90, accuracy=0)
  let rod = de_mon(
    "Rod", "ノーマル", 200, 40, 80, 80, 80, 30, de_splash(), ability="ひらいしん",
  )
  let foe = de_mon("Foe", "ノーマル", 200, 40, 80, 140, 80, 90, bolt)
  let field = drd_turn(rod, dg_dead(), foe, @doubles.MyLeft, 0, None, None)
  assert_true(field.my_hp[0] == 200)
  assert_true(drd_spa(field, 0) == 1)
}

///|
test "lightning rod at plus six stays immune without a seventh stage" {
  let bolt = drd_bolt()
  let rod = de_mon(
    "Rod", "ノーマル", 200, 40, 80, 80, 80, 30, de_splash(), ability="ひらいしん",
  )
  let foe = de_mon("Foe", "ノーマル", 200, 40, 80, 140, 80, 90, bolt)
  let my = de_four(rod, dg_dead(), dg_dead(), dg_dead())
  let opp = dg_side(foe)
  let field = drd_open(
    my,
    opp,
    [[7], [7], [7], [7]],
    dg_targets([0]),
    None,
    None,
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    None,
    fn(state) { set_rank(state, 0, 2, 6) },
  )
  assert_true(field.my_hp[0] == 200)
  assert_true(drd_spa(field, 0) == 6)
}

///|
test "thunder wave is drawn, nullified, and does not paralyze" {
  let wave = mk_move(
    "でんじは",
    "でんき",
    @model.Status,
    0,
    accuracy=90,
    status_effect=Some((@model.ParalyzeKind, 100)),
  )
  let rod = de_mon(
    "Rod", "ノーマル", 200, 40, 80, 80, 80, 30, de_splash(), ability="ひらいしん",
  )
  let foe = de_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 90, wave)
  let field = drd_turn(rod, dg_dead(), foe, @doubles.MyLeft, 0, None, None)
  assert_true(status_at(field, @doubles.MyLeft) == @model.None)
  assert_true(drd_spa(field, 0) == 1)
}

///|
test "spread electric moves are not redirected but still nullify the holder" {
  crit_override(Some(false))
  let discharge = mk_move("ほうでん", "でんき", @model.Special, 80)
  let rod = de_mon(
    "Rod", "ノーマル", 240, 40, 90, 80, 90, 20, de_splash(), ability="ひらいしん",
  )
  let ally = de_mon("Ally", "ノーマル", 240, 40, 90, 40, 90, 20, de_splash())
  let foe = de_mon("Foe", "ノーマル", 200, 40, 80, 150, 80, 80, discharge)
  let field = de_field(
    de_four(rod, ally, dg_dead(), dg_dead()),
    dg_side(foe),
    [[7], [7], [7], [7]],
    dg_targets([4]),
    None,
    None,
    Some(@doubles.Use(0)),
    None,
  )
  let on_ally = double_move_mean(foe, ally, discharge)
  assert_true(on_ally > 0)
  assert_true(field.my_hp[0] == 240)
  assert_true(field.my_hp[1] == 240 - on_ally)
  assert_true(drd_spa(field, 0) == 1)
  assert_true(drd_spa(field, 1) == 0)
  crit_override(None)
}

///|
test "a spread miss still boosts only the lightning rod target" {
  let discharge = mk_move("ほうでん", "でんき", @model.Special, 80, accuracy=0)
  let rod = de_mon(
    "Rod", "ノーマル", 240, 40, 90, 80, 90, 20, de_splash(), ability="ひらいしん",
  )
  let ally = de_mon("Ally", "ノーマル", 240, 40, 90, 40, 90, 20, de_splash())
  let foe = de_mon("Foe", "ノーマル", 200, 40, 80, 150, 80, 80, discharge)
  let field = de_field(
    de_four(rod, ally, dg_dead(), dg_dead()),
    dg_side(foe),
    [[7], [7], [7], [7]],
    dg_targets([4]),
    None,
    None,
    Some(@doubles.Use(0)),
    None,
  )
  assert_true(field.my_hp[0] == 240)
  assert_true(field.my_hp[1] == 240)
  assert_true(drd_spa(field, 0) == 1)
  assert_true(drd_spa(field, 1) == 0)
}

///|
test "self and field electric moves are not drawn" {
  let charge = mk_move("じゅうでん", "でんき", @model.Status, 0)
  let user = de_mon(
    "User", "でんき", 180, 40, 80, 80, 80, 40, charge, ability="ひらいしん",
  )
  let charged = de_field(
    de_four(user, dg_dead(), dg_dead(), dg_dead()),
    dg_side(de_mon("Foe", "ノーマル", 180, 40, 80, 40, 80, 10, de_splash())),
    dg_targets([7]),
    [[7], [7], [7], [7]],
    Some(@doubles.Use(0)),
    None,
    None,
    None,
  )
  assert_true(drd_spa(charged, 0) == 0)
  let gear = mk_move("じばそうさ", "でんき", @model.Status, 0)
  let ally = de_mon(
    "Ally", "ノーマル", 180, 40, 80, 80, 80, 20, de_splash(), ability="ひらいしん",
  )
  let caster = de_mon("Cast", "でんき", 180, 40, 80, 40, 80, 30, gear)
  let field = de_field(
    de_four(caster, ally, dg_dead(), dg_dead()),
    dg_side(de_mon("Foe", "ノーマル", 180, 40, 80, 40, 80, 10, de_splash())),
    [[6], [7], [7], [7]],
    [[7], [7], [7], [7]],
    Some(@doubles.Use(0)),
    None,
    None,
    None,
  )
  assert_true(drd_spa(field, 1) == 0)
  assert_true(field.my_hp[1] == 180)
}

///|
test "ally-only electric moves are not drawn onto a foe" {
  crit_override(Some(false))
  let bolt = drd_bolt()
  let user = de_mon("User", "ノーマル", 180, 40, 80, 140, 80, 50, bolt)
  let ally = de_mon("Ally", "ノーマル", 200, 40, 70, 40, 70, 20, de_splash())
  let rod = de_mon(
    "Rod", "ノーマル", 200, 40, 80, 80, 80, 100, de_splash(), ability="ひらいしん",
  )
  let field = de_field(
    de_four(user, ally, dg_dead(), dg_dead()),
    dg_side(rod),
    [[2], [7], [7], [7]],
    [[7], [7], [7], [7]],
    Some(@doubles.UseOn(0, @doubles.MyRight)),
    None,
    None,
    None,
  )
  let dmg = double_move_mean(user, ally, bolt)
  assert_true(dmg > 0)
  assert_true(field.my_hp[1] == 200 - dmg)
  assert_true(field.opp_hp[0] == 200)
  assert_true(drd_spa(field, 2) == 0)
  crit_override(None)
}

///|
test "an ally lightning rod draws a move aimed at the user" {
  let bolt = drd_bolt()
  let user = de_mon("User", "ノーマル", 190, 40, 80, 120, 80, 40, bolt)
  let rod = de_mon(
    "Rod", "ノーマル", 190, 40, 80, 80, 80, 20, de_splash(), ability="ひらいしん",
  )
  let field = de_field(
    de_four(user, rod, dg_dead(), dg_dead()),
    dg_side(de_mon("Foe", "ノーマル", 180, 40, 80, 40, 80, 10, de_splash())),
    [[1], [7], [7], [7]],
    [[7], [7], [7], [7]],
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    None,
    None,
    None,
  )
  assert_true(field.my_hp[0] == 190)
  assert_true(field.my_hp[1] == 190)
  assert_true(drd_spa(field, 0) == 0)
  assert_true(drd_spa(field, 1) == 1)
}

///|
test "random foe electric moves are drawn, including past follow me" {
  let bolt = drd_bolt()
  let follow = mk_move("このゆびとまれ", "ノーマル", @model.Status, 0, priority=2)
  let caller = de_mon("Call", "ノーマル", 220, 40, 90, 40, 90, 40, follow)
  let rod = de_mon(
    "Rod", "ノーマル", 200, 40, 80, 80, 80, 20, de_splash(), ability="ひらいしん",
  )
  let foe = de_mon("Foe", "ノーマル", 180, 40, 80, 140, 80, 30, bolt)
  let field = de_field(
    de_four(caller, rod, dg_dead(), dg_dead()),
    dg_side(foe),
    [[7], [7], [7], [7]],
    dg_targets([9]),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  assert_true(field.my_hp[0] == 220)
  assert_true(field.my_hp[1] == 200)
  assert_true(drd_spa(field, 0) == 0)
  assert_true(drd_spa(field, 1) == 1)
}

///|
test "follow me beats lightning rod on a chosen foe move" {
  crit_override(Some(false))
  let bolt = drd_bolt()
  let follow = mk_move("このゆびとまれ", "ノーマル", @model.Status, 0, priority=2)
  let caller = de_mon("Call", "ノーマル", 260, 40, 80, 40, 80, 30, follow)
  let rod = de_mon(
    "Rod", "ノーマル", 200, 40, 90, 80, 90, 80, de_splash(), ability="ひらいしん",
  )
  let foe = de_mon("Foe", "ノーマル", 200, 40, 80, 150, 80, 40, bolt)
  let field = drd_turn(
    caller, rod, foe, @doubles.MyRight, 0, Some(@doubles.Use(0)), None,
  )
  let dmg = double_move_mean(foe, caller, bolt)
  assert_true(dmg > 0)
  assert_true(field.my_hp[0] == 260 - dmg)
  assert_true(field.my_hp[1] == 200)
  assert_true(drd_spa(field, 1) == 0)
  assert_true(drd_spa(field, 0) == 0)
  crit_override(None)
}

///|
test "follow me into lightning rod nullifies and raises spa" {
  let bolt = drd_bolt()
  let follow = mk_move("このゆびとまれ", "ノーマル", @model.Status, 0, priority=2)
  let rod = de_mon(
    "Rod", "ノーマル", 220, 40, 80, 80, 80, 30, follow, ability="ひらいしん",
  )
  let ally = de_mon("Ally", "ノーマル", 200, 40, 80, 40, 80, 20, de_splash())
  let foe = de_mon("Foe", "ノーマル", 180, 40, 80, 150, 80, 40, bolt)
  let field = drd_turn(
    rod, ally, foe, @doubles.MyRight, 0, Some(@doubles.Use(0)), None,
  )
  assert_true(field.my_hp[0] == 220)
  assert_true(field.my_hp[1] == 200)
  assert_true(drd_spa(field, 0) == 1)
  assert_true(drd_spa(field, 1) == 0)
}

///|
test "stalwart ignores follow me and lightning rod redirection" {
  crit_override(Some(false))
  let bolt = drd_bolt()
  let follow = mk_move("このゆびとまれ", "ノーマル", @model.Status, 0, priority=2)
  let frail = de_mon("Frail", "ノーマル", 220, 40, 70, 40, 70, 20, de_splash())
  let caller = de_mon("Call", "ノーマル", 200, 40, 80, 40, 80, 30, follow)
  let foe = de_mon(
    "Foe", "ノーマル", 180, 40, 80, 150, 80, 40, bolt, ability="すじがねいり",
  )
  let ignored = de_field(
    de_four(frail, caller, dg_dead(), dg_dead()),
    dg_side(foe),
    [[7], [7], [7], [7]],
    dg_targets([0]),
    None,
    Some(@doubles.Use(0)),
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    None,
  )
  let dmg = double_move_mean(foe, frail, bolt)
  assert_true(dmg > 0)
  assert_true(ignored.my_hp[0] == 220 - dmg)
  assert_true(ignored.my_hp[1] == 200)
  let rod = de_mon(
    "Rod", "ノーマル", 210, 40, 80, 80, 80, 90, de_splash(), ability="ひらいしん",
  )
  let direct = drd_turn(
    rod, dg_dead(), foe, @doubles.MyLeft, 0, None, None,
  )
  assert_true(direct.my_hp[0] == 210)
  assert_true(drd_spa(direct, 0) == 1)
  crit_override(None)
}

///|
test "mold breaker ignores the draw, the immunity, and the spa boost" {
  crit_override(Some(false))
  let bolt = drd_bolt()
  let rod = de_mon(
    "Rod", "ノーマル", 230, 40, 80, 80, 80, 100, de_splash(), ability="ひらいしん",
  )
  let ally = de_mon("Ally", "ノーマル", 230, 40, 70, 40, 70, 20, de_splash())
  let breaker = de_mon(
    "Break", "ノーマル", 180, 40, 80, 160, 80, 50, bolt, ability="かたやぶり",
  )
  let stolen = drd_turn(
    ally, rod, breaker, @doubles.MyLeft, 0, None, None,
  )
  let on_ally = double_move_mean(breaker, ally, bolt)
  assert_true(on_ally > 0)
  assert_true(stolen.my_hp[0] == 230 - on_ally)
  assert_true(stolen.my_hp[1] == 230)
  assert_true(drd_spa(stolen, 1) == 0)
  let direct = drd_turn(
    rod, dg_dead(), breaker, @doubles.MyLeft, 0, None, None,
  )
  let plain = { ..rod, ability: "" }
  let on_rod = double_move_mean(breaker, plain, bolt)
  assert_true(on_rod > 0)
  assert_true(direct.my_hp[0] == 230 - on_rod)
  assert_true(drd_spa(direct, 0) == 0)
  crit_override(None)
}

///|
test "mold breaker does not grant electric damage through ground" {
  let bolt = drd_bolt()
  let rod = de_mon(
    "Rod", "じめん", 200, 40, 80, 80, 80, 30, de_splash(), ability="ひらいしん",
  )
  let breaker = de_mon(
    "Break", "ノーマル", 180, 40, 80, 160, 80, 50, bolt, ability="かたやぶり",
  )
  let field = drd_turn(rod, dg_dead(), breaker, @doubles.MyLeft, 0, None, None)
  assert_true(field.my_hp[0] == 200)
  assert_true(drd_spa(field, 0) == 0)
}

///|
test "the fastest lightning rod wins, then the lower slot" {
  let bolt = drd_bolt()
  let left = de_mon(
    "Left", "ノーマル", 200, 40, 80, 80, 80, 40, de_splash(), ability="ひらいしん",
  )
  let right = de_mon(
    "Right", "ノーマル", 200, 40, 80, 80, 80, 120, de_splash(), ability="ひらいしん",
  )
  let foe = de_mon("Foe", "ノーマル", 180, 40, 80, 140, 80, 30, bolt)
  let fast = drd_turn(left, right, foe, @doubles.MyLeft, 0, None, None)
  assert_true(drd_spa(fast, 0) == 0)
  assert_true(drd_spa(fast, 1) == 1)
  let tied_left = de_mon(
    "Left", "ノーマル", 200, 40, 80, 80, 80, 80, de_splash(), ability="ひらいしん",
  )
  let tied_right = de_mon(
    "Right", "ノーマル", 200, 40, 80, 80, 80, 80, de_splash(), ability="ひらいしん",
  )
  let tied = drd_turn(tied_left, tied_right, foe, @doubles.MyRight, 0, None, None)
  assert_true(drd_spa(tied, 0) == 1)
  assert_true(drd_spa(tied, 1) == 0)
}

///|
test "paralysis, choice scarf, and speed rank pick the lightning rod" {
  let bolt = drd_bolt()
  let left = de_mon(
    "Left", "ノーマル", 200, 40, 80, 80, 80, 200, de_splash(), ability="ひらいしん",
  )
  let right = de_mon(
    "Right", "ノーマル", 200, 40, 80, 80, 80, 110, de_splash(), ability="ひらいしん",
  )
  let foe = de_mon("Foe", "ノーマル", 180, 40, 80, 140, 80, 30, bolt)
  let my = de_four(left, right, dg_dead(), dg_dead())
  let opp = dg_side(foe)
  let para = drd_open(
    my,
    opp,
    [[7], [7], [7], [7]],
    dg_targets([0]),
    None,
    None,
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    None,
    fn(state) { set_status(state, @doubles.MyLeft, @model.Paralyze) },
  )
  assert_true(drd_spa(para, 0) == 0)
  assert_true(drd_spa(para, 1) == 1)
  let scarfed = {
    ..de_mon(
      "Left", "ノーマル", 200, 40, 80, 80, 80, 80, de_splash(), ability="ひらいしん",
    ),
    item: "こだわりスカーフ",
  }
  let plain = de_mon(
    "Right", "ノーマル", 200, 40, 80, 80, 80, 100, de_splash(), ability="ひらいしん",
  )
  let scarf = drd_turn(scarfed, plain, foe, @doubles.MyLeft, 0, None, None)
  assert_true(drd_spa(scarf, 0) == 1)
  assert_true(drd_spa(scarf, 1) == 0)
  let slow = de_mon(
    "Left", "ノーマル", 200, 40, 80, 80, 80, 80, de_splash(), ability="ひらいしん",
  )
  let quicker = de_mon(
    "Right", "ノーマル", 200, 40, 80, 80, 80, 100, de_splash(), ability="ひらいしん",
  )
  let ranked = drd_open(
    de_four(slow, quicker, dg_dead(), dg_dead()),
    opp,
    [[7], [7], [7], [7]],
    dg_targets([0]),
    None,
    None,
    Some(@doubles.UseOn(0, @doubles.MyRight)),
    None,
    fn(state) { set_rank(state, 0, 4, 2) },
  )
  assert_true(drd_spa(ranked, 0) == 1)
  assert_true(drd_spa(ranked, 1) == 0)
}

///|
test "a fainted lightning rod is skipped and no living foe means no draw" {
  let bolt = drd_bolt()
  let left = de_mon(
    "Left", "ノーマル", 200, 40, 80, 80, 80, 200, de_splash(), ability="ひらいしん",
  )
  let right = de_mon(
    "Right", "ノーマル", 200, 40, 80, 80, 80, 40, de_splash(), ability="ひらいしん",
  )
  let foe = de_mon("Foe", "ノーマル", 180, 40, 80, 140, 80, 30, bolt)
  let skipped = drd_open(
    de_four(left, right, dg_dead(), dg_dead()),
    dg_side(foe),
    [[7], [7], [7], [7]],
    dg_targets([0]),
    None,
    None,
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    None,
    fn(state) { set_hp(state, @doubles.MyLeft, 0) },
  )
  assert_true(drd_spa(skipped, 0) == 0)
  assert_true(drd_spa(skipped, 1) == 1)
  assert_true(skipped.my_hp[1] == 200)
  let ally = de_mon(
    "Ally", "ノーマル", 180, 40, 80, 80, 80, 20, de_splash(), ability="ひらいしん",
  )
  let user = de_mon("User", "ノーマル", 180, 40, 80, 140, 80, 40, bolt)
  let none = drd_open(
    de_four(user, ally, dg_dead(), dg_dead()),
    de_four(
      de_mon("A", "ノーマル", 100, 40, 40, 40, 40, 10, de_splash()),
      de_mon("B", "ノーマル", 100, 40, 40, 40, 40, 10, de_splash()),
      dg_dead(),
      dg_dead(),
    ),
    [[0], [7], [7], [7]],
    [[7], [7], [7], [7]],
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    None,
    None,
    None,
    fn(state) {
      set_hp(state, @doubles.FoeLeft, 0)
      set_hp(state, @doubles.FoeRight, 0)
    },
  )
  assert_true(drd_spa(none, 1) == 0)
  assert_true(none.my_hp[1] == 180)
}

///|
test "protect blocks the boost and wide guard blocks only spread hits" {
  let bolt = drd_bolt()
  let protect = mk_move("まもる", "ノーマル", @model.Status, 0, priority=4)
  let rod = de_mon(
    "Rod", "ノーマル", 200, 40, 80, 80, 80, 20, protect, ability="ひらいしん",
  )
  let foe = de_mon("Foe", "ノーマル", 180, 40, 80, 140, 80, 30, bolt)
  let blocked = drd_turn(
    rod, dg_dead(), foe, @doubles.MyLeft, 0, Some(@doubles.Use(0)), None,
  )
  assert_true(blocked.my_hp[0] == 200)
  assert_true(drd_spa(blocked, 0) == 0)
  let wide = mk_move("ワイドガード", "いわ", @model.Status, 0, priority=3)
  let wall = de_mon("Wall", "いわ", 200, 40, 90, 40, 90, 40, wide)
  let holder = de_mon(
    "Rod", "ノーマル", 200, 40, 80, 80, 80, 20, de_splash(), ability="ひらいしん",
  )
  let discharge = mk_move("ほうでん", "でんき", @model.Special, 80)
  let spreader = de_mon("Foe", "ノーマル", 180, 40, 80, 150, 80, 20, discharge)
  let spread = de_field(
    de_four(wall, holder, dg_dead(), dg_dead()),
    dg_side(spreader),
    [[12], [7], [7], [7]],
    dg_targets([4]),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  assert_true(spread.my_hp[0] == 200)
  assert_true(spread.my_hp[1] == 200)
  assert_true(drd_spa(spread, 1) == 0)
  let single = drd_turn(
    wall, holder, foe, @doubles.MyLeft, 0, Some(@doubles.Use(0)), None,
  )
  assert_true(single.my_hp[0] == 200)
  assert_true(single.my_hp[1] == 200)
  assert_true(drd_spa(single, 1) == 1)
}

///|
test "fast guard blocks a priority electric move before the boost" {
  let bolt = mk_move("１０まんボルト", "でんき", @model.Special, 90, priority=1)
  let quick = mk_move("ファストガード", "いわ", @model.Status, 0, priority=3)
  let wall = de_mon("Wall", "いわ", 200, 40, 90, 40, 90, 20, quick)
  let rod = de_mon(
    "Rod", "ノーマル", 200, 40, 80, 80, 80, 20, de_splash(), ability="ひらいしん",
  )
  let foe = de_mon("Foe", "ノーマル", 180, 40, 80, 140, 80, 10, bolt)
  let field = de_field(
    de_four(wall, rod, dg_dead(), dg_dead()),
    dg_side(foe),
    [[12], [7], [7], [7]],
    dg_targets([0]),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    None,
  )
  assert_true(field.my_hp[1] == 200)
  assert_true(drd_spa(field, 1) == 0)
}

///|
test "mega evolution swaps the ability used for lightning rod" {
  crit_override(Some(false))
  let bolt = drd_bolt()
  let splash = de_splash()
  let gained = dm_mon(
    "Gain",
    "ノーマル",
    200,
    40,
    80,
    80,
    80,
    20,
    splash,
    mega=Some(dm_form(40, 80, 80, 80, 20, "でんき", "ひらいしん")),
  )
  let lost = dm_mon(
    "Lost",
    "ノーマル",
    200,
    40,
    80,
    80,
    80,
    20,
    splash,
    ability="ひらいしん",
    mega=Some(dm_form(40, 80, 80, 80, 20, "でんき", "")),
  )
  let ally = de_mon("Ally", "ノーマル", 210, 40, 70, 40, 70, 10, splash)
  let foe = de_mon("Foe", "ノーマル", 180, 40, 80, 150, 80, 40, bolt)
  let on = de_field(
    de_four(gained, ally, dg_dead(), dg_dead()),
    dg_side(foe),
    [[7], [7], [7], [7]],
    dg_targets([0]),
    Some(@doubles.Mega(0)),
    None,
    Some(@doubles.UseOn(0, @doubles.MyRight)),
    None,
  )
  assert_true(on.my_mega[0] == 1)
  assert_true(on.my_hp[1] == 210)
  assert_true(drd_spa(on, 0) == 1)
  let off = de_field(
    de_four(lost, ally, dg_dead(), dg_dead()),
    dg_side(foe),
    [[7], [7], [7], [7]],
    dg_targets([0]),
    Some(@doubles.Mega(0)),
    None,
    Some(@doubles.UseOn(0, @doubles.MyRight)),
    None,
  )
  let dmg = double_move_mean(foe, ally, bolt)
  assert_true(dmg > 0)
  assert_true(off.my_mega[0] == 1)
  assert_true(off.my_hp[1] == 210 - dmg)
  assert_true(drd_spa(off, 0) == 0)
  crit_override(None)
}

///|
test "the spa boost is applied before a slower lightning rod attacks" {
  crit_override(Some(false))
  let bolt = drd_bolt()
  let rod = de_mon(
    "Rod", "ノーマル", 200, 40, 80, 120, 80, 20, bolt, ability="ひらいしん",
  )
  let foe = de_mon("Foe", "ノーマル", 240, 40, 80, 140, 80, 100, bolt)
  let field = de_field(
    de_four(rod, dg_dead(), dg_dead(), dg_dead()),
    dg_side(foe),
    dg_targets([0]),
    dg_targets([0]),
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    None,
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    None,
  )
  let boosted = double_move_mean(rod, foe, bolt, stage=1)
  let plain = double_move_mean(rod, foe, bolt, stage=0)
  assert_true(boosted > plain)
  assert_true(field.my_hp[0] == 200)
  assert_true(field.opp_hp[0] == 240 - boosted)
  assert_true(drd_spa(field, 0) == 1)
  crit_override(None)
}

///|
test "an absorbed hit deals no recoil and does not count as landing" {
  let recoil = mk_move(
    "１０まんボルト", "でんき", @model.Special, 90, recoil_num=1, recoil_den=2,
  )
  let rod = de_mon(
    "Rod", "ノーマル", 200, 40, 80, 80, 80, 20, de_splash(), ability="ひらいしん",
  )
  let foe = de_mon("Foe", "ノーマル", 200, 40, 80, 140, 80, 80, recoil)
  let my = de_four(rod, dg_dead(), dg_dead(), dg_dead())
  let opp = dg_side(foe)
  let recoiled = drd_open(
    my,
    opp,
    [[7], [7], [7], [7]],
    dg_targets([0]),
    None,
    None,
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    None,
    fn(state) { set_hp(state, @doubles.FoeLeft, 80) },
  )
  assert_true(recoiled.opp_hp[0] == 80)
  assert_true(drd_spa(recoiled, 0) == 1)
  let heal = mk_move(
    "１０まんボルト",
    "でんき",
    @model.Special,
    90,
    healing=Some(@model.FixedFraction(1, 2)),
  )
  let healer = de_mon("Foe", "ノーマル", 200, 40, 80, 140, 80, 80, heal)
  let healed = drd_open(
    my,
    dg_side(healer),
    [[7], [7], [7], [7]],
    dg_targets([0]),
    None,
    None,
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    None,
    fn(state) { set_hp(state, @doubles.FoeLeft, 80) },
  )
  assert_true(healed.opp_hp[0] == 80)
  assert_true(drd_spa(healed, 0) == 1)
}

///|
test "storm drain draws a single-target water move and raises spa" {
  let pump = mk_move(
    "ハイドロポンプ",
    "みず",
    @model.Special,
    110,
    status_effect=Some((@model.BurnKind, 100)),
  )
  let drain = de_mon(
    "Drain", "みず", 200, 40, 80, 80, 80, 100, de_splash(), ability="よびみず",
  )
  let ally = de_mon("Ally", "ノーマル", 220, 40, 70, 40, 70, 20, de_splash())
  let foe = de_mon("Foe", "みず", 180, 40, 80, 150, 80, 40, pump)
  let my = de_four(ally, drain, dg_dead(), dg_dead())
  let opp = dg_side(foe)
  assert_true(fresh_field(my, opp).drain_live == 1)
  assert_true(
    fresh_field(de_four(ally, ally, dg_dead(), dg_dead()), opp).drain_live == 0,
  )
  let field = drd_turn(ally, drain, foe, @doubles.MyLeft, 0, None, None)
  let dmg = double_move_mean(foe, ally, pump)
  assert_true(dmg > 0)
  assert_true(field.my_hp[0] == 220)
  assert_true(field.my_hp[1] == 200)
  assert_true(status_at(field, @doubles.MyRight) == @model.None)
  assert_true(drd_spa(field, 1) == 1)
  assert_true(drd_spa(field, 0) == 0)
}

///|
test "spread water is not redirected but nullifies storm drain" {
  crit_override(Some(false))
  let surf = mk_move("なみのり", "みず", @model.Special, 90)
  let drain = de_mon(
    "Drain", "ノーマル", 240, 40, 90, 80, 90, 20, de_splash(), ability="よびみず",
  )
  let ally = de_mon("Ally", "ノーマル", 240, 40, 90, 40, 90, 20, de_splash())
  let foe = de_mon("Foe", "ノーマル", 200, 40, 80, 150, 80, 80, surf)
  let field = de_field(
    de_four(drain, ally, dg_dead(), dg_dead()),
    dg_side(foe),
    [[7], [7], [7], [7]],
    dg_targets([4]),
    None,
    None,
    Some(@doubles.Use(0)),
    None,
  )
  let on_ally = double_move_mean(foe, ally, surf)
  assert_true(on_ally > 0)
  assert_true(field.my_hp[0] == 240)
  assert_true(field.my_hp[1] == 240 - on_ally)
  assert_true(drd_spa(field, 0) == 1)
  assert_true(drd_spa(field, 1) == 0)
  crit_override(None)
}

///|
test "mold breaker ignores storm drain" {
  crit_override(Some(false))
  let pump = mk_move("ハイドロポンプ", "みず", @model.Special, 110)
  let drain = de_mon(
    "Drain", "ノーマル", 230, 40, 80, 80, 80, 100, de_splash(), ability="よびみず",
  )
  let ally = de_mon("Ally", "ノーマル", 230, 40, 70, 40, 70, 20, de_splash())
  let breaker = de_mon(
    "Break", "ノーマル", 180, 40, 80, 160, 80, 50, pump, ability="かたやぶり",
  )
  let stolen = drd_turn(ally, drain, breaker, @doubles.MyLeft, 0, None, None)
  let on_ally = double_move_mean(breaker, ally, pump)
  assert_true(on_ally > 0)
  assert_true(stolen.my_hp[0] == 230 - on_ally)
  assert_true(stolen.my_hp[1] == 230)
  assert_true(drd_spa(stolen, 1) == 0)
  let direct = drd_turn(drain, dg_dead(), breaker, @doubles.MyLeft, 0, None, None)
  let plain = { ..drain, ability: "" }
  let on_drain = double_move_mean(breaker, plain, pump)
  assert_true(on_drain > 0)
  assert_true(direct.my_hp[0] == 230 - on_drain)
  assert_true(drd_spa(direct, 0) == 0)
  crit_override(None)
}

///|
test "effective move type decides the draw" {
  let tackle = mk_move("たいあたり", "ノーマル", @model.Physical, 40)
  let rod = de_mon(
    "Rod", "ノーマル", 220, 40, 80, 80, 80, 20, de_splash(), ability="ひらいしん",
  )
  let sky = de_mon(
    "Sky", "ノーマル", 180, 80, 80, 40, 80, 40, tackle, ability="スカイスキン",
  )
  let flying = drd_turn(rod, dg_dead(), sky, @doubles.MyLeft, 0, None, None)
  let sky_dmg = double_move_mean(sky, rod, tackle)
  assert_true(sky_dmg > 0)
  assert_true(flying.my_hp[0] == 220 - sky_dmg)
  assert_true(drd_spa(flying, 0) == 0)
  // エレキスキンは tokusei に無い。実効タイプの経路だけを固定する。
  let elec = de_mon(
    "Elec", "ノーマル", 180, 80, 80, 40, 80, 40, tackle, ability="エレキスキン",
  )
  let drawn = drd_turn(rod, dg_dead(), elec, @doubles.MyLeft, 0, None, None)
  assert_true(drawn.my_hp[0] == 220)
  assert_true(drd_spa(drawn, 0) == 1)
}

///|
test "rollout absorbs a redirected bolt without a miss branch" {
  let bolt = mk_move("１０まんボルト", "でんき", @model.Special, 90, accuracy=0)
  let frail = de_mon("Frail", "ノーマル", 220, 40, 80, 40, 80, 20, de_splash())
  let rod = de_mon(
    "Rod", "ノーマル", 200, 40, 80, 80, 80, 30, de_splash(), ability="ひらいしん",
  )
  let foe = de_mon("Foe", "ノーマル", 200, 40, 80, 140, 80, 90, bolt)
  let my = de_four(frail, rod, dg_dead(), dg_dead())
  let opp = dg_side(foe)
  let state = fresh_field(my, opp)
  let actor : DoubleActor = {
    is_me: false,
    squad: 0,
    slot: @doubles.FoeLeft,
    move_idx: 0,
    target_code: 0,
    chosen: Some(@doubles.MyLeft),
    priority: 0,
    speed: 90,
    pivot_squad: -1,
  }
  resolve_actor_sampled(new_double_eval(), state, actor, seeded_rng(1), my, opp)
  assert_true(state.my_hp[0] == 220)
  assert_true(state.my_hp[1] == 200)
  assert_true(field_rank(state, 1, 2) == 1)
  assert_true(state.opp_hp[0] == 200)
}
