///|
fn sc_pad() -> Combatant {
  dt_mon(
    "Pad", "ノーマル", 200, 40, 80, 40, 80, 5,
    mk_move("はねる", "ノーマル", @model.Status, 0),
  )
}

///|
fn sc_mon(
  name : String,
  type1 : String,
  hp : Int,
  spe : Int,
  moves : Array[@model.Move],
  ability : String,
  item : String,
) -> Combatant {
  let base = with_pool_hp(
    mk_combatant(mk_pokemon(name, type1, "", hp, 200, 100, 200, 100, spe), moves),
  )
  { ..base, ability, item }
}

///|
fn sc_my_targets() -> Array[Array[Int]] {
  [[7, 7], [7], [7], [7]]
}

///|
fn sc_opp_targets() -> Array[Array[Int]] {
  [[0, 0], [7], [7], [7]]
}

///|
fn sc_run(
  user : Combatant,
  atk : Combatant,
  my_acts : Array[@doubles.DoubleAction],
  opp_acts : Array[@doubles.DoubleAction],
) -> Array[Int] {
  let my = db_side(user, sc_pad())
  let opp = db_side(atk, sc_pad())
  let mut st = fresh_field(my, opp)
  let out : Array[Int] = []
  for t in 0..<my_acts.length() {
    let (_, next) = resolve_opening_turn(
      new_double_eval(), st, my, opp, sc_my_targets(), sc_opp_targets(),
      Some(my_acts[t]), Some(@doubles.Use(0)),
      Some(opp_acts[t]), Some(@doubles.Use(0)),
    )
    st = next
    out.push(st.my_hp[0])
  }
  out
}

///|
fn sc_losses(hp : Array[Int], max : Int) -> Array[Int] {
  let out : Array[Int] = []
  let mut prev = max
  for h in hp {
    out.push(prev - h)
    prev = h
  }
  out
}

///|
fn sc_hit_each_turn(n : Int) -> Array[@doubles.DoubleAction] {
  Array::make(n, @doubles.UseOn(0, @doubles.MyLeft))
}

///|
fn sc_neutral() -> @model.Move {
  mk_move("はねる", "ノーマル", @model.Status, 0)
}

///|
fn sc_reflect() -> @model.Move {
  mk_move("リフレクター", "エスパー", @model.Status, 0, accuracy=101)
}

///|
fn sc_light() -> @model.Move {
  mk_move("ひかりのかべ", "エスパー", @model.Status, 0, accuracy=101)
}

///|
fn sc_aurora() -> @model.Move {
  mk_move("オーロラベール", "こおり", @model.Status, 0, accuracy=101)
}

///|
fn sc_slash() -> @model.Move {
  mk_move("たいあたり", "ノーマル", @model.Physical, 80)
}

///|
fn sc_blast() -> @model.Move {
  mk_move("かえんほうしゃ", "ほのお", @model.Special, 80)
}

///|
test "guard: reflect cuts a physical hit to two thirds in doubles, not one half" {
  let user = sc_mon("User", "ノーマル", 1000, 90, [sc_reflect(), sc_neutral()], "シェルアーマー", "")
  let atk = sc_mon("Hitter", "ノーマル", 1000, 10, [sc_slash()], "", "")
  let max = combatant_max_hp(user)
  let plain = sc_losses(
    sc_run(user, atk, [@doubles.Use(1)], sc_hit_each_turn(1)), max,
  )
  let walled = sc_losses(
    sc_run(user, atk, [@doubles.Use(0)], sc_hit_each_turn(1)), max,
  )
  assert_true(plain[0] > 0)
  assert_true(walled[0] < plain[0])
  let diff = walled[0] * 3 - plain[0] * 2
  assert_true(diff <= 6 && diff >= -6)
}

///|
test "guard: light screen cuts a special hit to two thirds in doubles" {
  let user = sc_mon("User", "ノーマル", 1000, 90, [sc_light(), sc_neutral()], "シェルアーマー", "")
  let atk = sc_mon("Blaster", "ほのお", 1000, 10, [sc_blast()], "", "")
  let max = combatant_max_hp(user)
  let plain = sc_losses(
    sc_run(user, atk, [@doubles.Use(1)], sc_hit_each_turn(1)), max,
  )
  let walled = sc_losses(
    sc_run(user, atk, [@doubles.Use(0)], sc_hit_each_turn(1)), max,
  )
  assert_true(plain[0] > 0)
  assert_true(walled[0] < plain[0])
  let diff = walled[0] * 3 - plain[0] * 2
  assert_true(diff <= 6 && diff >= -6)
}

///|
test "control: light screen does not cut a physical hit" {
  let user = sc_mon("User", "ノーマル", 1000, 90, [sc_light(), sc_neutral()], "", "")
  let atk = sc_mon("Hitter", "ノーマル", 1000, 10, [sc_slash()], "", "")
  let max = combatant_max_hp(user)
  let plain = sc_losses(
    sc_run(user, atk, [@doubles.Use(1)], sc_hit_each_turn(1)), max,
  )
  let walled = sc_losses(
    sc_run(user, atk, [@doubles.Use(0)], sc_hit_each_turn(1)), max,
  )
  assert_true(walled[0] == plain[0])
}

///|
test "guard: reflect is gone after its five turns, and not before" {
  let user = sc_mon("User", "ノーマル", 3000, 90, [sc_reflect(), sc_neutral()], "", "")
  let atk = sc_mon("Hitter", "ノーマル", 3000, 10, [sc_slash()], "", "")
  let max = combatant_max_hp(user)
  let walled = sc_losses(
    sc_run(
      user, atk,
      [@doubles.Use(0), @doubles.Use(1), @doubles.Use(1), @doubles.Use(1), @doubles.Use(1), @doubles.Use(1)],
      sc_hit_each_turn(6),
    ),
    max,
  )
  let plain = sc_losses(
    sc_run(
      user, atk,
      [@doubles.Use(1), @doubles.Use(1), @doubles.Use(1), @doubles.Use(1), @doubles.Use(1), @doubles.Use(1)],
      sc_hit_each_turn(6),
    ),
    max,
  )
  for t in 0..<5 {
    assert_true(walled[t] < plain[t])
  }
  assert_true(walled[5] == plain[5])
}

///|
test "guard: light clay makes reflect last eight turns" {
  let user = sc_mon(
    "User", "ノーマル", 4000, 90, [sc_reflect(), sc_neutral()], "", "ひかりのねんど",
  )
  let atk = sc_mon("Hitter", "ノーマル", 4000, 10, [sc_slash()], "", "")
  let max = combatant_max_hp(user)
  let walled = sc_losses(
    sc_run(
      user, atk,
      [@doubles.Use(0), @doubles.Use(1), @doubles.Use(1), @doubles.Use(1), @doubles.Use(1), @doubles.Use(1), @doubles.Use(1), @doubles.Use(1), @doubles.Use(1)],
      sc_hit_each_turn(9),
    ),
    max,
  )
  let plain = sc_losses(
    sc_run(
      user, atk,
      [@doubles.Use(1), @doubles.Use(1), @doubles.Use(1), @doubles.Use(1), @doubles.Use(1), @doubles.Use(1), @doubles.Use(1), @doubles.Use(1), @doubles.Use(1)],
      sc_hit_each_turn(9),
    ),
    max,
  )
  for t in 0..<8 {
    assert_true(walled[t] < plain[t])
  }
  assert_true(walled[8] == plain[8])
}

///|
test "guard: using reflect again while active does not refresh its timer" {
  let user = sc_mon("User", "ノーマル", 3000, 90, [sc_reflect(), sc_neutral()], "", "")
  let atk = sc_mon("Hitter", "ノーマル", 3000, 10, [sc_slash()], "", "")
  let max = combatant_max_hp(user)
  let walled = sc_losses(
    sc_run(
      user, atk,
      [@doubles.Use(0), @doubles.Use(0), @doubles.Use(1), @doubles.Use(1), @doubles.Use(1), @doubles.Use(1)],
      sc_hit_each_turn(6),
    ),
    max,
  )
  let plain = sc_losses(
    sc_run(
      user, atk,
      [@doubles.Use(1), @doubles.Use(1), @doubles.Use(1), @doubles.Use(1), @doubles.Use(1), @doubles.Use(1)],
      sc_hit_each_turn(6),
    ),
    max,
  )
  for t in 0..<5 {
    assert_true(walled[t] < plain[t])
  }
  assert_true(walled[5] == plain[5])
}

///|
test "guard: aurora veil cuts a physical hit while snow is up" {
  let user = sc_mon(
    "User", "こおり", 1000, 90, [sc_aurora(), sc_neutral()], "ゆきふらし", "",
  )
  let atk = sc_mon("Hitter", "ノーマル", 1000, 10, [sc_slash()], "", "")
  let max = combatant_max_hp(user)
  let walled = sc_losses(
    sc_run(user, atk, [@doubles.Use(0)], sc_hit_each_turn(1)), max,
  )
  let plain = sc_losses(
    sc_run(user, atk, [@doubles.Use(1)], sc_hit_each_turn(1)), max,
  )
  assert_true(walled[0] < plain[0])
}

///|
test "control: aurora veil fails without snow" {
  let user = sc_mon("User", "こおり", 1000, 90, [sc_aurora(), sc_neutral()], "", "")
  let atk = sc_mon("Hitter", "ノーマル", 1000, 10, [sc_slash()], "", "")
  let max = combatant_max_hp(user)
  let walled = sc_losses(
    sc_run(user, atk, [@doubles.Use(0)], sc_hit_each_turn(1)), max,
  )
  let plain = sc_losses(
    sc_run(user, atk, [@doubles.Use(1)], sc_hit_each_turn(1)), max,
  )
  assert_true(walled[0] == plain[0])
}

///|
test "control: infiltrator-style ability ignores reflect" {
  let user = sc_mon("User", "ノーマル", 1000, 90, [sc_reflect(), sc_neutral()], "", "")
  let atk = sc_mon("Hitter", "ノーマル", 1000, 10, [sc_slash()], "すりぬけ", "")
  let max = combatant_max_hp(user)
  let walled = sc_losses(
    sc_run(user, atk, [@doubles.Use(0)], sc_hit_each_turn(1)), max,
  )
  let plain = sc_losses(
    sc_run(user, atk, [@doubles.Use(1)], sc_hit_each_turn(1)), max,
  )
  assert_true(walled[0] == plain[0])
}

///|
test "guard: a screen setter is never an inert action in the double DP" {
  let user = sc_mon("User", "ノーマル", 1000, 90, [sc_reflect(), sc_neutral()], "", "")
  let atk = sc_mon("Hitter", "ノーマル", 1000, 10, [sc_slash()], "", "")
  let inert = slot_move_inert(
    new_double_eval(),
    user,
    sc_reflect(),
    7,
    [atk],
    [sc_pad()],
    [0, 0, 0, 0, 0],
    @model.Weather::None,
    @model.Field::None,
    -1,
    0,
    [],
    [],
  )
  assert_true(!inert)
}
