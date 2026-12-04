///|
fn db_idle(name : String, spe : Int, hp : Int) -> Combatant {
  dt_mon(name, "ノーマル", hp, 40, 80, 40, 80, spe, mk_move("はねる", "ノーマル", @model.Status, 0))
}

///|
fn db_typed(
  name : String,
  type1 : String,
  hp : Int,
  spe : Int,
  mv : @model.Move,
  ability? : String = "",
) -> Combatant {
  {
    ..dt_mon(name, type1, hp, 160, 100, 160, 100, spe, mv),
    ability,
  }
}

///|
fn db_side(left : Combatant, right : Combatant) -> Array[Combatant] {
  let pad = db_idle("Pad", 5, 200)
  [left, right, pad, pad]
}

///|
fn db_bench_drizzle() -> Array[Combatant] {
  let pad = db_idle("Pad", 5, 200)
  let rain = db_typed(
    "Rain", "みず", 200, 20, mk_move("はねる", "ノーマル", @model.Status, 0),
    ability="あめふらし",
  )
  [pad, pad, rain, pad]
}

///|
test "board stays off when nothing summons weather or field" {
  let my = db_side(db_idle("A", 20, 160), db_idle("B", 10, 160))
  let opp = db_side(db_idle("C", 15, 160), db_idle("D", 8, 160))
  let s = fresh_field(my, opp)
  assert_true(s.board_live == 0)
  assert_true(s.weather == @model.Weather::None)
  assert_true(s.field == @model.Field::None)
  let targets = [[7], [7], [7], [7]]
  let (_, after) = scripted_turn_field(
    new_double_eval(), my, opp, targets, targets, Some(@doubles.Use(0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)), [],
  )
  assert_true(after.board_live == 0)
  assert_true(after.weather == @model.Weather::None)
  assert_true(after.field == @model.Field::None)
}

///|
test "a bench summoner turns the board on without setting weather yet" {
  let my = db_bench_drizzle()
  let opp = db_side(db_idle("C", 15, 160), db_idle("D", 8, 160))
  let s = fresh_field(my, opp)
  assert_true(s.board_live == 1)
  assert_true(s.weather == @model.Weather::None)
  let dance = mk_move(
    "あまごい", "みず", @model.Status, 0, accuracy=101,
    weather_set=Some(@model.Weather::Rain),
  )
  let holder = db_typed("Hold", "みず", 160, 40, dance)
  let live = fresh_field(db_side(holder, db_idle("B", 10, 160)), opp)
  assert_true(live.board_live == 1)
  assert_true(live.weather == @model.Weather::None)
}

///|
test "the slower weather ability overwrites, and a speed tie keeps the higher slot" {
  let slow_sun = db_typed(
    "Sun", "ほのお", 160, 40, mk_move("はねる", "ノーマル", @model.Status, 0),
    ability="ひでり",
  )
  let fast_rain = db_typed(
    "Rain", "みず", 160, 90, mk_move("はねる", "ノーマル", @model.Status, 0),
    ability="あめふらし",
  )
  let s = fresh_field(
    db_side(fast_rain, slow_sun),
    db_side(db_idle("C", 10, 160), db_idle("D", 8, 160)),
  )
  assert_true(s.weather == @model.Weather::Sun)
  assert_true(s.weather_turns == 5)
  let tie_l = db_typed(
    "L", "ほのお", 160, 50, mk_move("はねる", "ノーマル", @model.Status, 0),
    ability="ひでり",
  )
  let tie_r = db_typed(
    "R", "みず", 160, 50, mk_move("はねる", "ノーマル", @model.Status, 0),
    ability="あめふらし",
  )
  let tied = fresh_field(
    db_side(tie_l, tie_r),
    db_side(db_idle("C", 10, 160), db_idle("D", 8, 160)),
  )
  assert_true(tied.weather == @model.Weather::Rain)
}

///|
test "mega evolution does not summon weather" {
  let miss = mk_move("はずす", "ノーマル", @model.Physical, 40, accuracy=0)
  let user = dm_mon(
    "User", "ノーマル", 200, 80, 80, 40, 80, 40, miss,
    mega=Some(dm_form(80, 80, 40, 80, 40, "ほのお", "ひでり")),
  )
  let my = dm_side(user, dm_pad())
  let opp = dm_side(dm_pad(), dm_pad())
  let targets = [[0], [7], [7], [7]]
  let (_, evolved) = scripted_turn_field(
    new_double_eval(), my, opp, targets, targets,
    Some(@doubles.MegaOn(0, @doubles.FoeLeft)), None, Some(@doubles.Use(0)),
    None, [],
  )
  assert_true(evolved.my_mega[0] == 1)
  assert_true(evolved.weather == @model.Weather::None)
}

///|
test "rain dance lasts five end steps and the expiring sand turn still chips" {
  let dance = mk_move(
    "あまごい", "みず", @model.Status, 0, accuracy=101,
    weather_set=Some(@model.Weather::Rain),
  )
  let user = db_typed("User", "みず", 160, 80, dance)
  let my = db_side(user, db_idle("B", 10, 160))
  let opp = db_side(db_idle("C", 15, 160), db_idle("D", 8, 160))
  let targets = [[10], [7], [7], [7]]
  let (_, after) = scripted_turn_field(
    new_double_eval(), my, opp, targets, targets, Some(@doubles.Use(0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)), [],
  )
  assert_true(after.weather == @model.Weather::Rain)
  assert_true(after.weather_turns == 4)
  let sand = db_typed(
    "Sand", "ノーマル", 160, 30, mk_move("はねる", "ノーマル", @model.Status, 0),
    ability="すなおこし",
  )
  let chip_my = db_side(sand, db_idle("B", 10, 160))
  let victim = db_typed(
    "Vic", "ノーマル", 160, 20, mk_move("はねる", "ノーマル", @model.Status, 0),
  )
  let rock = db_typed(
    "Rock", "いわ", 160, 12, mk_move("はねる", "ノーマル", @model.Status, 0),
  )
  let chip_opp = [victim, rock, db_idle("P", 5, 160), db_idle("Q", 4, 160)]
  let field = fresh_field(chip_my, chip_opp)
  assert_true(field.weather == @model.Weather::Sand)
  field.weather_turns = 1
  apply_double_eot(field, chip_my, chip_opp)
  assert_true(field.weather == @model.Weather::None)
  assert_true(hp_at(field, @doubles.FoeLeft) == 150)
  assert_true(hp_at(field, @doubles.FoeRight) == 160)
  assert_true(hp_at(field, @doubles.MyLeft) == 150)
}

///|
test "rain lowers fire damage and raises water damage" {
  let fire = mk_move("かえんほうしゃ", "ほのお", @model.Special, 90)
  let water = mk_move("ハイドロポンプ", "みず", @model.Special, 90)
  let dry = db_typed("Atk", "ノーマル", 200, 100, fire)
  let wet = db_typed("Atk", "みず", 200, 100, water, ability="あめふらし")
  let foe = db_idle("Foe", 10, 400)
  let ally = db_idle("Ally", 8, 200)
  let targets = [[0], [7], [7], [7]]
  let (_, _, dry_hp) = scripted_value_and_hp(
    new_double_eval(), db_side(dry, ally), db_side(foe, ally), targets, targets,
    Some(@doubles.UseOn(0, @doubles.FoeLeft)), None, Some(@doubles.Use(0)), None,
  )
  let rain_user = db_typed("Atk", "ノーマル", 200, 100, fire, ability="あめふらし")
  let (_, _, rain_hp) = scripted_value_and_hp(
    new_double_eval(), db_side(rain_user, ally), db_side(foe, ally), targets,
    targets, Some(@doubles.UseOn(0, @doubles.FoeLeft)), None,
    Some(@doubles.Use(0)), None,
  )
  let (_, _, plain_water) = scripted_value_and_hp(
    new_double_eval(),
    db_side(db_typed("Atk", "みず", 200, 100, water), ally), db_side(foe, ally),
    targets, targets, Some(@doubles.UseOn(0, @doubles.FoeLeft)), None,
    Some(@doubles.Use(0)), None,
  )
  let (_, _, rain_water) = scripted_value_and_hp(
    new_double_eval(), db_side(wet, ally), db_side(foe, ally), targets, targets,
    Some(@doubles.UseOn(0, @doubles.FoeLeft)), None, Some(@doubles.Use(0)), None,
  )
  assert_true(rain_hp[0] > dry_hp[0])
  assert_true(rain_water[0] < plain_water[0])
}

///|
test "sand raises rock special defense and snow raises ice defense" {
  let special = mk_move("はどうだん", "かくとう", @model.Special, 80)
  let physical = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let ice = db_typed("Ice", "こおり", 300, 10, mk_move("はねる", "ノーマル", @model.Status, 0))
  let ally = db_idle("Ally", 8, 200)
  let plain = db_typed("Atk", "ノーマル", 200, 120, special)
  let sand_atk = db_typed("Atk", "じめん", 200, 120, special, ability="すなおこし")
  let targets = [[0], [7], [7], [7]]
  let rock_foe = db_typed("Rock", "いわ", 300, 10, mk_move("はねる", "ノーマル", @model.Status, 0))
  let (_, _, plain_hp) = scripted_value_and_hp(
    new_double_eval(), db_side(plain, ally), db_side(rock_foe, ally), targets,
    targets, Some(@doubles.UseOn(0, @doubles.FoeLeft)), None,
    Some(@doubles.Use(0)), None,
  )
  let (_, _, sand_hp) = scripted_value_and_hp(
    new_double_eval(), db_side(sand_atk, ally), db_side(rock_foe, ally), targets,
    targets, Some(@doubles.UseOn(0, @doubles.FoeLeft)), None,
    Some(@doubles.Use(0)), None,
  )
  assert_true(sand_hp[0] > plain_hp[0])
  let body = db_typed("Atk", "ノーマル", 200, 120, physical)
  let snow_atk = db_typed("Atk", "こおり", 200, 120, physical, ability="ゆきふらし")
  let (_, _, ice_plain) = scripted_value_and_hp(
    new_double_eval(), db_side(body, ally), db_side(ice, ally), targets, targets,
    Some(@doubles.UseOn(0, @doubles.FoeLeft)), None, Some(@doubles.Use(0)), None,
  )
  let (_, _, ice_snow) = scripted_value_and_hp(
    new_double_eval(), db_side(snow_atk, ally), db_side(ice, ally), targets,
    targets, Some(@doubles.UseOn(0, @doubles.FoeLeft)), None,
    Some(@doubles.Use(0)), None,
  )
  assert_true(ice_snow[0] > ice_plain[0])
}

///|
test "swift swim in rain outspeeds a higher base speed" {
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 200)
  let swimmer = db_typed("Swim", "みず", 200, 40, hit, ability="すいすい")
  let rain = db_typed(
    "Rain", "みず", 160, 10, mk_move("はねる", "ノーマル", @model.Status, 0),
    ability="あめふらし",
  )
  let foe = db_typed("Foe", "ノーマル", 40, 70, hit)
  let my = [swimmer, rain, db_idle("P", 5, 160), db_idle("Q", 4, 160)]
  let opp = db_side(foe, db_idle("O", 8, 160))
  let targets = [[0], [7], [0], [7]]
  let (_, my_hp, opp_hp) = scripted_value_and_hp(
    new_double_eval(), my, opp, targets, targets,
    Some(@doubles.UseOn(0, @doubles.FoeLeft)), Some(@doubles.Use(0)),
    Some(@doubles.UseOn(0, @doubles.MyLeft)), None,
  )
  assert_true(opp_hp[0] == 0)
  assert_true(my_hp[0] == 200)
}

///|
test "rain dish and weather healing use the singles fractions" {
  let rest = mk_move("はねる", "ノーマル", @model.Status, 0)
  let dish = db_typed("Dish", "みず", 160, 40, rest, ability="あめうけざら")
  let rain = db_typed("Rain", "みず", 160, 80, rest, ability="あめふらし")
  let opp = db_side(db_idle("C", 10, 160), db_idle("D", 8, 160))
  let my = db_side(dish, rain)
  let state = fresh_field(my, opp)
  set_hp(state, @doubles.MyLeft, 100)
  let targets = [[7], [7], [7], [7]]
  let (_, healed) = resolve_opening_turn(
    new_double_eval(), state, my, opp, targets, targets, Some(@doubles.Use(0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_true(hp_at(healed, @doubles.MyLeft) == 110)
  let sun_move = mk_move(
    "こうごうせい", "くさ", @model.Status, 0,
    healing=Some(@model.HealingEffect::WeatherDependent(1, 2, 2, 3, 1, 4)),
  )
  let healer = db_typed("Heal", "くさ", 90, 50, sun_move)
  let drought = db_typed("Sun", "ほのお", 160, 90, rest, ability="ひでり")
  let sun_my = db_side(healer, drought)
  let sun = fresh_field(sun_my, opp)
  set_hp(sun, @doubles.MyLeft, 30)
  let sun_targets = [[7], [7], [7], [7]]
  let (_, sunned) = resolve_opening_turn(
    new_double_eval(), sun, sun_my, opp, sun_targets, sun_targets,
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
  )
  assert_true(hp_at(sunned, @doubles.MyLeft) == 90)
  let plain_my = db_side(healer, db_idle("B", 10, 160))
  let plain = fresh_field(plain_my, opp)
  set_hp(plain, @doubles.MyLeft, 30)
  let (_, plain_after) = resolve_opening_turn(
    new_double_eval(), plain, plain_my, opp, sun_targets, sun_targets,
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
  )
  assert_true(hp_at(plain_after, @doubles.MyLeft) == 75)
}

///|
test "electric grassy and misty change move power" {
  let bolt = mk_move("10まんボルト", "でんき", @model.Special, 90)
  let quake = mk_move("じしん", "じめん", @model.Physical, 100)
  let dragon = mk_move("りゅうのはどう", "ドラゴン", @model.Special, 85)
  let ally = db_idle("Ally", 8, 200)
  let foe = db_idle("Foe", 10, 400)
  let targets = [[0], [7], [7], [7]]
  let plain = db_typed("Atk", "でんき", 200, 100, bolt)
  let surge = db_typed("Atk", "でんき", 200, 100, bolt, ability="エレキメイカー")
  let (_, _, plain_hp) = scripted_value_and_hp(
    new_double_eval(), db_side(plain, ally), db_side(foe, ally), targets,
    targets, Some(@doubles.UseOn(0, @doubles.FoeLeft)), None,
    Some(@doubles.Use(0)), None,
  )
  let (_, _, surge_hp) = scripted_value_and_hp(
    new_double_eval(), db_side(surge, ally), db_side(foe, ally), targets,
    targets, Some(@doubles.UseOn(0, @doubles.FoeLeft)), None,
    Some(@doubles.Use(0)), None,
  )
  assert_true(surge_hp[0] < plain_hp[0])
  let digger = db_typed("Atk", "じめん", 200, 100, quake)
  let grass = db_typed("Atk", "くさ", 200, 100, quake, ability="グラスメイカー")
  let spread = [[4], [7], [7], [7]]
  let (_, _, quake_plain) = scripted_value_and_hp(
    new_double_eval(), db_side(digger, ally), db_side(foe, ally), spread, spread,
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
  )
  let (_, _, quake_grass) = scripted_value_and_hp(
    new_double_eval(), db_side(grass, ally), db_side(foe, ally), spread, spread,
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
  )
  assert_true(quake_grass[0] > quake_plain[0])
  let drake = db_typed("Atk", "ドラゴン", 200, 100, dragon)
  let mist = db_typed("Atk", "フェアリー", 200, 100, dragon, ability="ミストメイカー")
  let (_, _, drag_plain) = scripted_value_and_hp(
    new_double_eval(), db_side(drake, ally), db_side(foe, ally), targets,
    targets, Some(@doubles.UseOn(0, @doubles.FoeLeft)), None,
    Some(@doubles.Use(0)), None,
  )
  let (_, _, drag_mist) = scripted_value_and_hp(
    new_double_eval(), db_side(mist, ally), db_side(foe, ally), targets, targets,
    Some(@doubles.UseOn(0, @doubles.FoeLeft)), None, Some(@doubles.Use(0)), None,
  )
  assert_true(drag_mist[0] > drag_plain[0])
}

///|
test "misty blocks status on grounded pokemon and electric blocks sleep only" {
  let wave = mk_move(
    "でんじは", "でんき", @model.Status, 0,
    status_effect=Some((@model.ParalyzeKind, 100)),
  )
  let spore = mk_move(
    "キノコのほうし", "くさ", @model.Status, 0,
    status_effect=Some((@model.SleepKind, 100)),
  )
  let mist = db_typed("Mist", "フェアリー", 160, 80, wave, ability="ミストメイカー")
  let grounded = db_idle("Ground", 10, 160)
  let flying = db_typed(
    "Fly", "ひこう", 160, 12, mk_move("はねる", "ノーマル", @model.Status, 0),
  )
  let targets = [[0], [7], [7], [7]]
  let (_, blocked) = scripted_turn_field(
    new_double_eval(), db_side(mist, db_idle("A", 8, 160)),
    db_side(grounded, db_idle("B", 6, 160)), targets, targets,
    Some(@doubles.UseOn(0, @doubles.FoeLeft)), None, Some(@doubles.Use(0)), None,
    [],
  )
  assert_true(status_at(blocked, @doubles.FoeLeft) == @model.None)
  let (_, aired) = scripted_turn_field(
    new_double_eval(), db_side(mist, db_idle("A", 8, 160)),
    db_side(flying, db_idle("B", 6, 160)), targets, targets,
    Some(@doubles.UseOn(0, @doubles.FoeLeft)), None, Some(@doubles.Use(0)), None,
    [],
  )
  assert_true(status_at(aired, @doubles.FoeLeft) == @model.Paralyze)
  let surge = db_typed("Surge", "でんき", 160, 80, spore, ability="エレキメイカー")
  let (_, slept) = scripted_turn_field(
    new_double_eval(), db_side(surge, db_idle("A", 8, 160)),
    db_side(grounded, db_idle("B", 6, 160)), targets, targets,
    Some(@doubles.UseOn(0, @doubles.FoeLeft)), None, Some(@doubles.Use(0)), None,
    [],
  )
  assert_true(status_at(slept, @doubles.FoeLeft) == @model.None)
  let bolt = db_typed("Surge", "でんき", 160, 80, wave, ability="エレキメイカー")
  let (_, shocked) = scripted_turn_field(
    new_double_eval(), db_side(bolt, db_idle("A", 8, 160)),
    db_side(grounded, db_idle("B", 6, 160)), targets, targets,
    Some(@doubles.UseOn(0, @doubles.FoeLeft)), None, Some(@doubles.Use(0)), None,
    [],
  )
  assert_true(status_at(shocked, @doubles.FoeLeft) == @model.Paralyze)
}

///|
test "grassy terrain heals grounded pokemon and not flying ones" {
  let rest = mk_move("はねる", "ノーマル", @model.Status, 0)
  let grass = db_typed("Grass", "くさ", 160, 40, rest, ability="グラスメイカー")
  let bird = db_typed("Bird", "ひこう", 160, 20, rest)
  let my = db_side(grass, bird)
  let opp = db_side(db_idle("C", 10, 160), db_idle("D", 8, 160))
  let state = fresh_field(my, opp)
  set_hp(state, @doubles.MyLeft, 100)
  set_hp(state, @doubles.MyRight, 100)
  let targets = [[7], [7], [7], [7]]
  let (_, healed) = resolve_opening_turn(
    new_double_eval(), state, my, opp, targets, targets, Some(@doubles.Use(0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_true(hp_at(healed, @doubles.MyLeft) == 110)
  assert_true(hp_at(healed, @doubles.MyRight) == 100)
}

///|
test "psychic terrain blocks priority and spreads expanding force" {
  let quick = mk_move("でんこうせっか", "ノーマル", @model.Physical, 40, priority=1)
  let surge = db_typed("Psy", "エスパー", 180, 100, quick, ability="サイコメイカー")
  let foe = db_idle("Foe", 10, 200)
  let ally = db_idle("Ally", 8, 180)
  let targets = [[0], [7], [7], [7]]
  let (_, _, blocked) = scripted_value_and_hp(
    new_double_eval(), db_side(surge, ally), db_side(foe, ally), targets,
    targets, Some(@doubles.UseOn(0, @doubles.FoeLeft)), None,
    Some(@doubles.Use(0)), None,
  )
  assert_true(blocked[0] == 200)
  let open = db_typed("Psy", "エスパー", 180, 100, quick)
  let (_, _, landed) = scripted_value_and_hp(
    new_double_eval(), db_side(open, ally), db_side(foe, ally), targets, targets,
    Some(@doubles.UseOn(0, @doubles.FoeLeft)), None, Some(@doubles.Use(0)), None,
  )
  assert_true(landed[0] < 200)
  let bird = db_typed("Bird", "ひこう", 200, 10, mk_move("はねる", "ノーマル", @model.Status, 0))
  let (_, _, air) = scripted_value_and_hp(
    new_double_eval(), db_side(surge, ally), db_side(bird, ally), targets,
    targets, Some(@doubles.UseOn(0, @doubles.FoeLeft)), None,
    Some(@doubles.Use(0)), None,
  )
  assert_true(air[0] < 200)
  let wide = mk_move("ワイドフォース", "エスパー", @model.Special, 80)
  let caster = db_typed("Psy", "エスパー", 180, 100, wide, ability="サイコメイカー")
  let foe_r = db_idle("FoeR", 9, 200)
  let wide_targets = [[0], [7], [7], [7]]
  let (_, _, spread) = scripted_value_and_hp(
    new_double_eval(), db_side(caster, ally), [foe, foe_r, ally, ally],
    wide_targets, wide_targets, Some(@doubles.UseOn(0, @doubles.FoeLeft)), None,
    Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_true(spread[0] < 200)
  assert_true(spread[1] < 200)
  let single = db_typed("Psy", "エスパー", 180, 100, wide)
  let (_, _, one) = scripted_value_and_hp(
    new_double_eval(), db_side(single, ally), [foe, foe_r, ally, ally],
    wide_targets, wide_targets, Some(@doubles.UseOn(0, @doubles.FoeLeft)), None,
    Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_true(one[0] < 200)
  assert_true(one[1] == 200)
}
