///|
fn ko_move(name : String, power : Int, accuracy : Int) -> @model.Move {
  flch_move(name, "あく", @model.Physical, power, accuracy, 0)
}

///|
fn ko_cmb(
  pokemon : @model.Pokemon,
  moves : Array[@model.Move],
  ability : String,
  item : String,
  mega_form? : @model.MegaForm? = None,
) -> Combatant {
  { ..flch_cmb(pokemon, moves, ability), item: item, mega_form: mega_form }
}

///|
fn ko_exp_opp_hp(outs : Array[(Double, SwitchingGameState)]) -> Double {
  let mut acc = 0.0
  for item in outs {
    let (p, s) = item
    acc = acc + p * s.opp_hps[0].to_double()
  }
  acc
}

///|
fn ko_opp_team(item : String, ability : String) -> Array[Combatant] {
  [
    ko_cmb(
      flch_pokemon("foe", "ノーマル", 200, 60),
      [flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)],
      ability,
      item,
    ),
  ]
}

///|
fn ko_my_team(mv : @model.Move, ability : String) -> Array[Combatant] {
  [
    ko_cmb(
      flch_pokemon("me", "ノーマル", 200, 120),
      [mv],
      ability,
      "",
    ),
  ]
}

///|
fn ko_run(
  mv : @model.Move,
  my_ability : String,
  opp_item : String,
  opp_ability : String,
  opp_state : SwitchingGameState,
  opp_action : ActionKind,
) -> Array[(Double, SwitchingGameState)] {
  attempt_turn_with_cache(
    opp_state,
    UseMove(0),
    opp_action,
    ko_my_team(mv, my_ability),
    ko_opp_team(opp_item, opp_ability),
    new_damage_cache(),
  )
}

///|
test "knock off: 1.5 倍は剥がせる持ち物があるときだけ (97 と同じ威力)" {
  let st = flch_state(200, 200, @model.None, @model.None)
  let splash = UseMove(0)
  let with_item = ko_run(
    ko_move("はたきおとす", 65, 100),
    "",
    "たべのこし",
    "",
    st,
    splash,
  )
  let power97 = ko_run(
    ko_move("ダミー", 97, 100),
    "",
    "",
    "",
    st,
    splash,
  )
  let no_item = ko_run(ko_move("はたきおとす", 65, 100), "", "", "", st, splash)
  let power65 = ko_run(ko_move("ダミー", 65, 100), "", "", "", st, splash)
  assert_true(flch_close(ko_exp_opp_hp(with_item), ko_exp_opp_hp(power97)))
  assert_true(flch_close(ko_exp_opp_hp(no_item), ko_exp_opp_hp(power65)))
  assert_true(!flch_close(ko_exp_opp_hp(with_item), ko_exp_opp_hp(power65)))
}

///|
test "knock off: 持ち主のメガストーンは威力も剥がしも無い" {
  let st = flch_state(200, 200, @model.None, @model.None)
  let mega : @model.MegaForm = {
    atk: 100,
    def_: 100,
    spa: 100,
    spd: 100,
    spe: 100,
    type1: "ノーマル",
    type2: "",
    ability: "",
    name_ja: "メガ",
  }
  let my_team = ko_my_team(ko_move("はたきおとす", 65, 100), "")
  let opp_team = [
    ko_cmb(
      flch_pokemon("foe", "ノーマル", 200, 60),
      [flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)],
      "",
      "ダミーストーン",
      mega_form=Some(mega),
    ),
  ]
  let outs = attempt_turn_with_cache(
    st,
    UseMove(0),
    UseMove(0),
    my_team,
    opp_team,
    new_damage_cache(),
  )
  let power65 = ko_run(ko_move("ダミー", 65, 100), "", "", "", st, UseMove(0))
  assert_true(flch_close(ko_exp_opp_hp(outs), ko_exp_opp_hp(power65)))
  for item in outs {
    let (_, s) = item
    assert_true(!s.opp_item_consumed[0])
  }
}

///|
test "knock off: 命中した葉だけで持ち物を剥がす" {
  let st = flch_state(200, 200, @model.None, @model.None)
  let outs = ko_run(
    ko_move("はたきおとす", 65, 100),
    "",
    "たべのこし",
    "",
    st,
    UseMove(0),
  )
  let mut hit = 0
  for item in outs {
    let (_, s) = item
    if s.opp_hps[0] < 200 {
      hit = hit + 1
      assert_true(s.opp_item_consumed[0])
    }
  }
  assert_true(hit > 0)
}

///|
test "knock off: 外れた葉では持ち物を剥がさない" {
  let st = flch_state(200, 200, @model.None, @model.None)
  let outs = ko_run(
    ko_move("はたきおとす", 65, 30),
    "",
    "たべのこし",
    "",
    st,
    UseMove(0),
  )
  let mut miss = 0
  for item in outs {
    let (_, s) = item
    if s.opp_hps[0] == 200 {
      miss = miss + 1
      assert_true(!s.opp_item_consumed[0])
    }
  }
  assert_true(miss > 0)
}

///|
test "knock off: まもるで止まったら持ち物は残る" {
  let st = flch_state(200, 200, @model.None, @model.None)
  let protected_outs = attempt_turn_with_cache(
    st,
    UseMove(0),
    UseMove(0),
    ko_my_team(ko_move("はたきおとす", 65, 100), ""),
    [
      ko_cmb(
        flch_pokemon("foe", "ノーマル", 200, 200),
        [flch_move("まもる", "ノーマル", @model.Status, 0, 100, 0)],
        "",
        "たべのこし",
      ),
    ],
    new_damage_cache(),
  )
  for item in protected_outs {
    let (_, s) = item
    assert_true(!s.opp_item_consumed[0])
  }
}

///|
test "knock off: みがわりに当たったら持ち物は残る (威力は 1.5 倍のまま)" {
  let base = flch_state(200, 200, @model.None, @model.None)
  let with_sub = { ..base, opp_sub: 50 }
  let outs = ko_run(
    ko_move("はたきおとす", 65, 100),
    "",
    "たべのこし",
    "",
    with_sub,
    UseMove(0),
  )
  for item in outs {
    let (_, s) = item
    assert_true(!s.opp_item_consumed[0])
  }
  let power97 = ko_run(
    ko_move("ダミー", 97, 100),
    "",
    "",
    "",
    with_sub,
    UseMove(0),
  )
  assert_true(flch_close(ko_exp_opp_hp(outs), ko_exp_opp_hp(power97)))
}

///|
test "knock off: ねんちゃくは剥がしを止めるが威力の 1.5 倍は残る" {
  let st = flch_state(200, 200, @model.None, @model.None)
  let outs = ko_run(
    ko_move("はたきおとす", 65, 100),
    "",
    "ひかりのねんど",
    "ねんちゃく",
    st,
    UseMove(0),
  )
  for item in outs {
    let (_, s) = item
    assert_true(!s.opp_item_consumed[0])
  }
  let power97 = ko_run(
    ko_move("ダミー", 97, 100),
    "",
    "",
    "",
    st,
    UseMove(0),
  )
  assert_true(flch_close(ko_exp_opp_hp(outs), ko_exp_opp_hp(power97)))
}

///|
test "knock off: かたやぶりはねんちゃくを無視して剥がす" {
  let st = flch_state(200, 200, @model.None, @model.None)
  let outs = ko_run(
    ko_move("はたきおとす", 65, 100),
    "かたやぶり",
    "たべのこし",
    "ねんちゃく",
    st,
    UseMove(0),
  )
  let mut hit = 0
  for item in outs {
    let (_, s) = item
    if s.opp_hps[0] < 200 {
      hit = hit + 1
      assert_true(s.opp_item_consumed[0])
    }
  }
  assert_true(hit > 0)
}

///|
test "knock off: 剥がした たべのこし は以後の回復を止める" {
  let base = flch_state(200, 100, @model.None, @model.None)
  let my_team = ko_my_team(ko_move("はたきおとす", 65, 100), "")
  let opp_team = ko_opp_team("たべのこし", "")
  let healed = apply_eot(base, my_team, opp_team)
  assert_true(healed.opp_hps[0] > 100)
  let removed = { ..base, opp_item_consumed: [true] }
  let not_healed = apply_eot(removed, my_team, opp_team)
  assert_true(not_healed.opp_hps[0] == 100)
}

///|
test "knock off: 剥がした こだわりスカーフ は素早さと技固定が消える" {
  let scarf = "こだわりスカーフ"
  assert_true(effective_choice_lock(scarf, false, 0) == 0)
  assert_true(effective_choice_lock(scarf, true, 0) == -1)
  assert_true(speed_after_choice_scarf(100, scarf, false) == 150)
  assert_true(speed_after_choice_scarf(100, scarf, true) == 100)
  let team = [ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [], "", scarf)]
  assert_true(live_roster(team, [true])[0].item == "")
  assert_true(live_roster(team, [false])[0].item == scarf)
}

///|
test "knock off: 剥がした きあいのタスキ は HP 全快からの耐えを消す" {
  let sash_team = [
    ko_cmb(
      flch_pokemon("foe", "ノーマル", 200, 60),
      [flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)],
      "",
      "きあいのタスキ",
    ),
  ]
  let strong = flch_move("ダミー", "ノーマル", @model.Physical, 250, 100, 0)
  let my_team = ko_my_team(strong, "")
  let st = flch_state(200, 200, @model.None, @model.None)
  let kept = attempt_turn_with_cache(
    st,
    UseMove(0),
    UseMove(0),
    my_team,
    sash_team,
    new_damage_cache(),
  )
  let mut survived = 0
  for item in kept {
    let (_, s) = item
    if s.opp_hps[0] == 1 {
      survived = survived + 1
    }
  }
  assert_true(survived > 0)
  let used = { ..st, opp_item_consumed: [true] }
  let lost = attempt_turn_with_cache(
    used,
    UseMove(0),
    UseMove(0),
    my_team,
    sash_team,
    new_damage_cache(),
  )
  for item in lost {
    let (_, s) = item
    assert_true(s.opp_hps[0] == 0)
  }
}

///|
test "knock off: 剥がし後の状態は DP の状態キーを変える" {
  let st = flch_state(200, 200, @model.None, @model.None)
  let removed = { ..st, opp_item_consumed: [true] }
  assert_true(st != removed)
}
