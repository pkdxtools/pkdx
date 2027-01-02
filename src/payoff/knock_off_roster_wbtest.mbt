///|
fn kr_value(
  st : SwitchingGameState,
  my_team : Array[Combatant],
  opp_team : Array[Combatant],
) -> Double {
  let cache : @hashmap.HashMap[SwitchingGameState, Double] = @hashmap.HashMap([])
  let stats = new_stats_with_progress(noop_progress, 0)
  value(st, my_team, opp_team, 4, cache, stats, new_damage_cache())
}

///|
test "knock off roster: 剥がした ひかりのねんど の壁は 5 ターン (DP)" {
  let reflect = flch_move("リフレクター", "エスパー", @model.Status, 0, 100, 0)
  let st = flch_state(200, 200, @model.None, @model.None)
  let my = [
    ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [reflect], "", "ひかりのねんど"),
  ]
  let foe = [
    ko_cmb(
      flch_pokemon("foe", "ノーマル", 200, 60),
      [flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)],
      "",
      "",
    ),
  ]
  let kept = attempt_turn_with_cache(
    st,
    UseMove(0),
    UseMove(0),
    my,
    foe,
    new_damage_cache(),
  )
  let removed = attempt_turn_with_cache(
    { ..st, my_item_consumed: [true] },
    UseMove(0),
    UseMove(0),
    my,
    foe,
    new_damage_cache(),
  )
  assert_true(kept[0].1.my_reflect - removed[0].1.my_reflect == 3)
}

///|
test "knock off roster: 剥がした ふうせん はグラスフィールド回復の対象になる (DP)" {
  let splash = flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)
  let st = {
    ..flch_state(200, 100, @model.None, @model.None),
    field: @model.Field::Grassy,
    field_turns_left: 5,
  }
  let my = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [splash], "", "")]
  let foe = [
    ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [splash], "", "ふうせん"),
  ]
  let floating = apply_eot(st, my, foe)
  let grounded = apply_eot({ ..st, opp_item_consumed: [true] }, my, foe)
  assert_true(floating.opp_hps[0] == 100)
  assert_true(grounded.opp_hps[0] > 100)
}

///|
test "knock off roster: 剥がした きれいなぬけがら は拘束中の交代を開けない (DP)" {
  let tackle = flch_move("たいあたり", "ノーマル", @model.Physical, 40, 100, 0)
  let splash = flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)
  let my = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [tackle], "", "")]
  let holder = ko_cmb(
    flch_pokemon("foe", "ノーマル", 200, 60),
    [splash],
    "",
    "きれいなぬけがら",
  )
  let bare = { ..holder, item: "" }
  let bench = ko_cmb(flch_pokemon("bench", "ゴースト", 200, 60), [splash], "", "")
  let base = h1_state_from_weather_field(
    @model.Weather::None,
    @model.Field::None,
    my,
    [holder, bench],
  )
  let bound = { ..base, opp_bind: 2 }
  let removed = kr_value(
    { ..bound, opp_item_consumed: [true, false] },
    my,
    [holder, bench],
  )
  let bare_v = kr_value(
    { ..bound, opp_item_consumed: [false, false] },
    my,
    [bare, bench],
  )
  let kept = kr_value(
    { ..bound, opp_item_consumed: [false, false] },
    my,
    [holder, bench],
  )
  assert_true(flch_close(removed, bare_v))
  assert_true(!flch_close(kept, bare_v))
}

///|
test "knock off roster: 剥がした持ち物は交代で出入りしても残る (DP)" {
  let splash = flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)
  let a = ko_cmb(flch_pokemon("a", "ノーマル", 200, 120), [splash], "", "たべのこし")
  let b = ko_cmb(flch_pokemon("b", "ノーマル", 200, 60), [splash], "", "")
  let foe = [ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [splash], "", "")]
  let st = {
    ..h1_state_from_weather_field(
      @model.Weather::None,
      @model.Field::None,
      [a, b],
      foe,
    ),
    my_item_consumed: [true, false],
  }
  let out1 = attempt_turn_with_cache(
    st,
    Switch(1),
    UseMove(0),
    [a, b],
    foe,
    new_damage_cache(),
  )
  let mut switched_out = true
  for item in out1 {
    let (_, s) = item
    if s.my_active != 1 || !s.my_item_consumed[0] {
      switched_out = false
    }
  }
  assert_true(switched_out)
  let out2 = attempt_turn_with_cache(
    out1[0].1,
    Switch(0),
    UseMove(0),
    [a, b],
    foe,
    new_damage_cache(),
  )
  let mut switched_back = true
  for item in out2 {
    let (_, s) = item
    if s.my_active != 0 || !s.my_item_consumed[0] {
      switched_back = false
    }
  }
  assert_true(switched_back)
}
