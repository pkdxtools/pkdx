///|
fn sr_mon(
  name : String,
  hp : Int,
  spe : Int,
  moves : Array[@model.Move],
  ability : String,
  item : String,
) -> Combatant {
  sc_mon(name, "ノーマル", hp, spe, moves, ability, item)
}

///|
fn sr_kara() -> @model.Move {
  mk_move("かわらわり", "かくとう", @model.Physical, 75)
}

///|
fn sr_defog() -> @model.Move {
  mk_move("きりばらい", "ひこう", @model.Status, 0, accuracy=101)
}

///|
fn sr_aurora_user(spe : Int) -> Combatant {
  sr_mon(
    "Frost", 3000, spe,
    [sc_aurora(), sc_neutral()], "ゆきふらし", "",
  )
}

///|
fn sr_run(
  my : Array[Combatant],
  atk : Combatant,
  my_left : Array[@doubles.DoubleAction],
  my_right : Array[@doubles.DoubleAction],
  opp_left : Array[@doubles.DoubleAction],
) -> Array[Int] {
  let opp = db_side(atk, sc_pad())
  let mut st = fresh_field(my, opp)
  let out : Array[Int] = []
  for t in 0..<my_left.length() {
    let (_, next) = resolve_opening_turn(
      new_double_eval(), st, my, opp,
      [[7, 7], [7, 7], [7], [7]], [[0, 0], [7], [7], [7]],
      Some(my_left[t]), Some(my_right[t]),
      Some(opp_left[t]), Some(@doubles.Use(0)),
    )
    st = next
    out.push(st.my_hp[0])
  }
  out
}

///|
test "hit_wall follows the screened side, the attacker's own slot, the category and すりぬけ" {
  let user = sc_mon("User", "ノーマル", 1000, 90, [sc_reflect(), sc_neutral()], "", "")
  let atk = sc_mon("Hitter", "ノーマル", 1000, 10, [sc_slash()], "", "")
  let s = fresh_field(db_side(user, sc_pad()), db_side(atk, sc_pad()))
  assert_true(s.screen_live == 1)
  s.screens[0] = 5
  assert_true(hit_wall(s, @doubles.FoeLeft, @doubles.MyLeft, sc_slash(), "") == @model.Wall::Reflect)
  assert_true(hit_wall(s, @doubles.FoeLeft, @doubles.MyRight, sc_slash(), "") == @model.Wall::Reflect)
  assert_true(hit_wall(s, @doubles.MyLeft, @doubles.MyLeft, sc_slash(), "") == @model.Wall::NoWall)
  assert_true(hit_wall(s, @doubles.MyLeft, @doubles.FoeLeft, sc_slash(), "") == @model.Wall::NoWall)
  assert_true(hit_wall(s, @doubles.FoeLeft, @doubles.MyLeft, sc_blast(), "") == @model.Wall::NoWall)
  assert_true(hit_wall(s, @doubles.FoeLeft, @doubles.MyLeft, sc_slash(), "すりぬけ") == @model.Wall::NoWall)
  assert_true(hit_wall(s, @doubles.FoeLeft, @doubles.MyLeft, sr_kara(), "") == @model.Wall::NoWall)
}

///|
test "aurora veil covers both categories, and reflect takes over for physical hits" {
  let user = sc_mon("User", "ノーマル", 1000, 90, [sc_reflect(), sc_neutral()], "", "")
  let atk = sc_mon("Hitter", "ノーマル", 1000, 10, [sc_slash()], "", "")
  let s = fresh_field(db_side(user, sc_pad()), db_side(atk, sc_pad()))
  s.screens[2] = 3
  assert_true(hit_wall(s, @doubles.FoeLeft, @doubles.MyLeft, sc_blast(), "") == @model.Wall::AuroraVeil)
  assert_true(hit_wall(s, @doubles.FoeLeft, @doubles.MyLeft, sc_slash(), "") == @model.Wall::AuroraVeil)
  s.screens[0] = 5
  assert_true(hit_wall(s, @doubles.FoeLeft, @doubles.MyLeft, sc_slash(), "") == @model.Wall::Reflect)
}

///|
test "a reflect wall cuts the parts mean by 2732/4096 and leaves a critical hit alone" {
  let user = sc_mon("User", "ノーマル", 1000, 90, [sc_reflect(), sc_neutral()], "シェルアーマー", "")
  let atk = sc_mon("Hitter", "ノーマル", 1000, 10, [sc_slash()], "", "")
  let plain = double_hit_parts(atk, user, sc_slash(), 0, 0, false)
  let walled = double_hit_parts(atk, user, sc_slash(), 0, 0, false, wall=@model.Wall::Reflect)
  assert_true(plain.dmg > 0)
  let diff = walled.dmg * 3 - plain.dmg * 2
  assert_true(diff <= 6 && diff >= -6)
}

///|
test "the DP key separates the same board with different screen timers" {
  let user = sc_mon("User", "ノーマル", 1000, 90, [sc_reflect(), sc_neutral()], "", "")
  let atk = sc_mon("Hitter", "ノーマル", 1000, 10, [sc_slash()], "", "")
  let base = fresh_field(db_side(user, sc_pad()), db_side(atk, sc_pad()))
  let five = fresh_field(db_side(user, sc_pad()), db_side(atk, sc_pad()))
  five.screens[0] = 5
  let four = fresh_field(db_side(user, sc_pad()), db_side(atk, sc_pad()))
  four.screens[0] = 4
  assert_true(dp_key_of(five, 2) != dp_key_of(four, 2))
  assert_true(dp_key_of(five, 2) != dp_key_of(base, 2))
}

///|
test "the double DP keeps reflect and light screen as two actions" {
  let user = sc_mon(
    "User", "ノーマル", 1000, 90, [sc_reflect(), sr_light_move()], "シェルアーマー", "",
  )
  let atk = sc_mon("Hitter", "ノーマル", 1000, 10, [sc_slash()], "", "")
  let out = prune_slot_actions(
    new_double_eval(), user, [12, 12],
    [@doubles.Use(0), @doubles.Use(1)],
    [atk], [sc_pad()], true,
    ranks=[0, 0, 0, 0, 0], screen_live=true,
  )
  assert_true(out.length() == 2)
}

///|
fn sr_light_move() -> @model.Move {
  sc_light()
}

///|
test "a breaking move is not inert in the double DP while screens are possible" {
  let user = sc_mon("User", "ノーマル", 1000, 90, [sc_reflect(), sc_neutral()], "", "")
  let atk = sc_mon("Hitter", "ノーマル", 1000, 10, [sr_kara()], "", "")
  let inert = slot_move_inert(
    new_double_eval(), atk, sr_kara(), 0, [user], [sc_pad()], [0, 0, 0, 0, 0],
    @model.Weather::None, @model.Field::None, -1, 0, [], [],
    screen_live=true,
  )
  assert_true(!inert)
}

///|
test "brick break shatters the walls before it lands and is not cut itself" {
  let user = sc_mon("User", "ノーマル", 3000, 90, [sc_reflect(), sc_neutral()], "シェルアーマー", "")
  let atk = sc_mon("Hitter", "ノーマル", 3000, 10, [sc_slash(), sr_kara()], "", "")
  let max = combatant_max_hp(user)
  let walled = sc_losses(
    sr_run(
      [user, sc_pad()], atk,
      [@doubles.Use(0), @doubles.Use(1), @doubles.Use(1)],
      [@doubles.Use(0), @doubles.Use(0), @doubles.Use(0)],
      [@doubles.UseOn(0, @doubles.MyLeft), @doubles.UseOn(1, @doubles.MyLeft), @doubles.UseOn(0, @doubles.MyLeft)],
    ),
    max,
  )
  let plain = sc_losses(
    sr_run(
      [user, sc_pad()], atk,
      [@doubles.Use(1), @doubles.Use(1), @doubles.Use(1)],
      [@doubles.Use(0), @doubles.Use(0), @doubles.Use(0)],
      [@doubles.UseOn(0, @doubles.MyLeft), @doubles.UseOn(1, @doubles.MyLeft), @doubles.UseOn(0, @doubles.MyLeft)],
    ),
    max,
  )
  assert_true(walled[0] < plain[0])
  assert_true(walled[1] == plain[1])
  assert_true(walled[2] == plain[2])
}

///|
test "defog clears the target side's screens" {
  let user = sc_mon("User", "ノーマル", 3000, 90, [sc_reflect(), sc_neutral()], "シェルアーマー", "")
  let atk = sc_mon("Hitter", "ノーマル", 3000, 10, [sc_slash(), sr_defog()], "", "")
  let max = combatant_max_hp(user)
  let walled = sc_losses(
    sr_run(
      [user, sc_pad()], atk,
      [@doubles.Use(0), @doubles.Use(1)],
      [@doubles.Use(0), @doubles.Use(0)],
      [@doubles.UseOn(1, @doubles.MyLeft), @doubles.UseOn(0, @doubles.MyLeft)],
    ),
    max,
  )
  let plain = sc_losses(
    sr_run(
      [user, sc_pad()], atk,
      [@doubles.Use(1), @doubles.Use(1)],
      [@doubles.Use(0), @doubles.Use(0)],
      [@doubles.UseOn(1, @doubles.MyLeft), @doubles.UseOn(0, @doubles.MyLeft)],
    ),
    max,
  )
  assert_true(walled[1] == plain[1])
}

///|
test "reflect with aurora veil in place does the same as aurora veil alone" {
  let user = sc_mon("User", "ノーマル", 3000, 90, [sc_reflect(), sc_neutral()], "シェルアーマー", "")
  let frost = sr_aurora_user(50)
  let atk = sc_mon("Hitter", "ノーマル", 3000, 10, [sc_slash()], "", "")
  let max = combatant_max_hp(user)
  let both = sc_losses(
    sr_run(
      [user, frost], atk,
      [@doubles.Use(0)],
      [@doubles.Use(0)],
      [@doubles.UseOn(0, @doubles.MyLeft)],
    ),
    max,
  )
  let aurora_only = sc_losses(
    sr_run(
      [user, frost], atk,
      [@doubles.Use(1)],
      [@doubles.Use(0)],
      [@doubles.UseOn(0, @doubles.MyLeft)],
    ),
    max,
  )
  assert_true(both[0] == aurora_only[0])
}

///|
fn sr_protect() -> @model.Move {
  mk_move("まもる", "ノーマル", @model.Status, 0, priority=4, accuracy=101)
}

///|
fn sr_run_right(
  my : Array[Combatant],
  atk : Combatant,
  my_left : Array[@doubles.DoubleAction],
  my_right : Array[@doubles.DoubleAction],
  opp_left : Array[@doubles.DoubleAction],
) -> Array[Int] {
  let opp = db_side(atk, sc_pad())
  let mut st = fresh_field(my, opp)
  let out : Array[Int] = []
  for t in 0..<my_left.length() {
    let (_, next) = resolve_opening_turn(
      new_double_eval(), st, my, opp,
      [[7, 7], [7, 7], [7], [7]], [[0, 0], [7], [7], [7]],
      Some(my_left[t]), Some(my_right[t]),
      Some(opp_left[t]), Some(@doubles.Use(0)),
    )
    st = next
    out.push(st.my_hp[1])
  }
  out
}

///|
test "a sure critical hit ignores the reflect wall in the parts mean" {
  let user = sc_mon("User", "ノーマル", 1000, 90, [sc_reflect(), sc_neutral()], "", "")
  let atk = sc_mon("Hitter", "ノーマル", 1000, 10, [sc_slash()], "", "")
  let plain = double_hit_parts(atk, user, sc_slash(), 0, 0, false, crit=3)
  let walled = double_hit_parts(
    atk, user, sc_slash(), 0, 0, false, crit=3, wall=@model.Wall::Reflect,
  )
  assert_true(plain.dmg > 0)
  assert_true(walled.dmg == plain.dmg)
}

///|
test "a guarded breaking move does not shatter the walls" {
  let guard_user = sc_mon("Guard", "ノーマル", 3000, 50, [sr_protect(), sc_neutral()], "", "")
  let reflect_user = sc_mon(
    "Reflector", "ノーマル", 3000, 90, [sc_reflect(), sc_neutral()], "シェルアーマー", "",
  )
  let atk = sc_mon("Hitter", "ノーマル", 3000, 10, [sc_slash(), sr_kara()], "", "")
  let max = combatant_max_hp(reflect_user)
  let walled = sc_losses(
    sr_run_right(
      [guard_user, reflect_user], atk,
      [@doubles.Use(0), @doubles.Use(1)],
      [@doubles.Use(0), @doubles.Use(1)],
      [@doubles.UseOn(1, @doubles.MyLeft), @doubles.UseOn(0, @doubles.MyRight)],
    ),
    max,
  )
  let plain = sc_losses(
    sr_run_right(
      [guard_user, reflect_user], atk,
      [@doubles.Use(1), @doubles.Use(1)],
      [@doubles.Use(1), @doubles.Use(1)],
      [@doubles.UseOn(1, @doubles.MyLeft), @doubles.UseOn(0, @doubles.MyRight)],
    ),
    max,
  )
  assert_true(walled[1] < plain[1])
}
