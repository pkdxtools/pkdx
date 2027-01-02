///|
fn it_move(name : String, type_ : String, cat : @model.MoveCategory, power : Int, acc : Int) -> @model.Move {
  flch_move(name, type_, cat, power, acc, 0)
}

///|
fn it_thief() -> @model.Move {
  it_move("どろぼう", "あく", @model.Physical, 40, 100)
}

///|
fn it_covet() -> @model.Move {
  it_move("ほしがる", "ノーマル", @model.Physical, 60, 100)
}

///|
fn it_trick() -> @model.Move {
  it_move("トリック", "エスパー", @model.Status, 0, 100)
}

///|
fn it_switcheroo() -> @model.Move {
  it_move("すりかえ", "あく", @model.Status, 0, 100)
}

///|
fn it_splash() -> @model.Move {
  it_move("はねる", "ノーマル", @model.Status, 0, 100)
}

///|
fn it_mass(
  outs : Array[(Double, SwitchingGameState)],
  pred : (SwitchingGameState) -> Bool,
) -> Double {
  let mut total = 0.0
  for item in outs {
    let (p, s) = item
    if pred(s) {
      total = total + p
    }
  }
  total
}

///|
fn it_turn(
  my_team : Array[Combatant],
  opp_team : Array[Combatant],
  my_hp : Int,
  opp_hp : Int,
) -> Array[(Double, SwitchingGameState)] {
  attempt_turn_with_cache(
    flch_state(my_hp, opp_hp, @model.None, @model.None),
    UseMove(0),
    UseMove(0),
    my_team,
    opp_team,
    new_damage_cache(),
  )
}

///|
test "item transfer: どろぼうは持ち物なしの使用者だけが相手の持ち物を奪う" {
  let foe = [
    ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [it_splash()], "", "たべのこし"),
  ]
  let bare = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [it_thief()], "", "")]
  let stole = it_turn(bare, foe, 200, 200)
  assert_true(
    flch_close(
      it_mass(stole, fn(s) {
        s.opp_item_consumed[0] && s.my_item_override[0] == Some("たべのこし")
      }),
      1.0,
    ),
  )
  let holding = [
    ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [it_thief()], "", "ひかりのねんど"),
  ]
  let kept = it_turn(holding, foe, 200, 200)
  assert_true(flch_close(it_mass(kept, fn(s) { s.opp_item_consumed[0] }), 0.0))
  assert_true(flch_close(it_mass(kept, fn(s) { s.opp_hps[0] < 200 }), 1.0))
}

///|
test "item transfer: ほしがるも持ち物なしの使用者だけが奪う" {
  let foe = [
    ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [it_splash()], "", "ひかりのねんど"),
  ]
  let bare = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [it_covet()], "", "")]
  let stole = it_turn(bare, foe, 200, 200)
  assert_true(
    flch_close(
      it_mass(stole, fn(s) {
        s.opp_item_consumed[0] && s.my_item_override[0] == Some("ひかりのねんど")
      }),
      1.0,
    ),
  )
  let holding = [
    ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [it_covet()], "", "たべのこし"),
  ]
  let kept = it_turn(holding, foe, 200, 200)
  assert_true(flch_close(it_mass(kept, fn(s) { s.opp_item_consumed[0] }), 0.0))
}

///|
test "item transfer: トリックは両者の持ち物を入れ替える" {
  let foe = [
    ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [it_splash()], "", "たべのこし"),
  ]
  let me = [
    ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [it_trick()], "", "ひかりのねんど"),
  ]
  let outs = it_turn(me, foe, 200, 200)
  assert_true(
    flch_close(
      it_mass(outs, fn(s) {
        s.my_item_override[0] == Some("たべのこし") &&
        s.opp_item_override[0] == Some("ひかりのねんど") &&
        !s.my_item_consumed[0] &&
        !s.opp_item_consumed[0]
      }),
      1.0,
    ),
  )
}

///|
test "item transfer: すりかえもトリックと同じく入れ替える" {
  let foe = [
    ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [it_splash()], "", "たべのこし"),
  ]
  let me = [
    ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [it_switcheroo()], "", "ひかりのねんど"),
  ]
  let outs = it_turn(me, foe, 200, 200)
  assert_true(
    flch_close(
      it_mass(outs, fn(s) {
        s.my_item_override[0] == Some("たべのこし") &&
        s.opp_item_override[0] == Some("ひかりのねんど")
      }),
      1.0,
    ),
  )
}

///|
test "item transfer: トリックは両方とも持ち物がなければ何も動かさない" {
  let foe = [ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [it_splash()], "", "")]
  let me = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [it_trick()], "", "")]
  let outs = it_turn(me, foe, 200, 200)
  assert_true(
    flch_close(
      it_mass(outs, fn(s) {
        s.my_item_consumed[0] ||
        s.opp_item_consumed[0] ||
        (s.my_item_override.length() > 0 && s.my_item_override[0] != None) ||
        (s.opp_item_override.length() > 0 && s.opp_item_override[0] != None)
      }),
      0.0,
    ),
  )
}

///|
test "item transfer: トリックは片方だけ持ち物があれば移し、持ち物のない側は空になる" {
  let foe = [
    ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [it_splash()], "", "たべのこし"),
  ]
  let me = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [it_trick()], "", "")]
  let outs = it_turn(me, foe, 200, 200)
  assert_true(
    flch_close(
      it_mass(outs, fn(s) {
        s.my_item_override[0] == Some("たべのこし") && s.opp_item_consumed[0]
      }),
      1.0,
    ),
  )
}

///|
test "item transfer: ねんちゃくの受け手からは奪えず、かたやぶりなら奪える" {
  let sticky = [
    ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [it_splash()], "ねんちゃく", "たべのこし"),
  ]
  let plain = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [it_thief()], "", "")]
  let blocked = it_turn(plain, sticky, 200, 200)
  assert_true(flch_close(it_mass(blocked, fn(s) { s.opp_item_consumed[0] }), 0.0))
  let breaker = [
    ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [it_thief()], "かたやぶり", ""),
  ]
  let through = it_turn(breaker, sticky, 200, 200)
  assert_true(flch_close(it_mass(through, fn(s) { s.opp_item_consumed[0] }), 1.0))
}

///|
test "item transfer: 持ち主自身のメガストーンは奪えず、別種族のメガストーンは奪える" {
  let own_pokemon = { ..flch_pokemon("foe", "ほのお", 200, 60), global_no: "0006" }
  let own_stone = [ko_cmb(own_pokemon, [it_splash()], "", "リザードナイトＸ")]
  let plain = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [it_thief()], "", "")]
  let refused = it_turn(plain, own_stone, 200, 200)
  assert_true(flch_close(it_mass(refused, fn(s) { s.opp_item_consumed[0] }), 0.0))
  let other_pokemon = { ..flch_pokemon("foe", "ほのお", 200, 60), global_no: "0003" }
  let other_stone = [ko_cmb(other_pokemon, [it_splash()], "", "リザードナイトＸ")]
  let taken = it_turn(plain, other_stone, 200, 200)
  assert_true(flch_close(it_mass(taken, fn(s) { s.opp_item_consumed[0] }), 1.0))
}

///|
test "item transfer: みがわりに当たった一撃は奪わず、まもると外れでも奪わない" {
  let thief_user = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [it_thief()], "", "")]
  let holder = [
    ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [it_splash()], "", "たべのこし"),
  ]
  let sub_state = { ..flch_state(200, 200, @model.None, @model.None), opp_sub: 50 }
  let behind_sub = attempt_turn_with_cache(
    sub_state,
    UseMove(0),
    UseMove(0),
    thief_user,
    holder,
    new_damage_cache(),
  )
  assert_true(flch_close(it_mass(behind_sub, fn(s) { s.opp_item_consumed[0] }), 0.0))
  let miss_user = [
    ko_cmb(
      flch_pokemon("me", "ノーマル", 200, 120),
      [flch_move("どろぼう", "あく", @model.Physical, 40, 0, 0)],
      "",
      "",
    ),
  ]
  let missed = it_turn(miss_user, holder, 200, 200)
  assert_true(flch_close(it_mass(missed, fn(s) { s.opp_item_consumed[0] }), 0.0))
  let guard_holder = [
    ko_cmb(flch_pokemon("foe", "ノーマル", 200, 200), [flch_move("まもる", "ノーマル", @model.Status, 0, 100, 0)], "", "たべのこし"),
  ]
  let guarded = it_turn(thief_user, guard_holder, 200, 200)
  assert_true(flch_close(it_mass(guarded, fn(s) { s.opp_item_consumed[0] }), 0.0))
}

///|
test "item transfer: 移された持ち物は交代を跨いで受けた slot に残る" {
  let foe = [
    ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [it_splash()], "", "たべのこし"),
    ko_cmb(flch_pokemon("bench", "ノーマル", 200, 60), [it_splash()], "", ""),
  ]
  let me = [
    ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [it_thief()], "", ""),
    ko_cmb(flch_pokemon("bench_me", "ノーマル", 200, 60), [it_splash()], "", ""),
  ]
  let start = pl_parity_state(me, foe)
  let stole = attempt_turn_with_cache(start, UseMove(0), UseMove(0), me, foe, new_damage_cache())
  let mut back = 0.0
  for item in stole {
    let (p1, s1) = item
    let away = attempt_turn_with_cache(s1, Switch(1), UseMove(0), me, foe, new_damage_cache())
    for item2 in away {
      let (p2, s2) = item2
      let returned = attempt_turn_with_cache(s2, Switch(0), UseMove(0), me, foe, new_damage_cache())
      for item3 in returned {
        let (p3, s3) = item3
        if s3.my_active == 0 && s3.my_item_override[0] == Some("たべのこし") {
          back = back + p1 * p2 * p3
        }
      }
    }
  }
  assert_true(flch_close(back, 1.0))
}

///|
test "item transfer: トリックは身代わりの相手で止まり、すりぬけの使用者は通す" {
  let foe = [
    ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [it_splash()], "", "たべのこし"),
  ]
  let plain = [
    ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [it_trick()], "", "ひかりのねんど"),
  ]
  let sub_state = { ..flch_state(200, 200, @model.None, @model.None), opp_sub: 50 }
  let blocked = attempt_turn_with_cache(
    sub_state,
    UseMove(0),
    UseMove(0),
    plain,
    foe,
    new_damage_cache(),
  )
  assert_true(
    flch_close(
      it_mass(blocked, fn(s) {
        s.my_item_override.length() > 0 && s.my_item_override[0] != None
      }),
      0.0,
    ),
  )
  let slipper = [
    ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [it_trick()], "すりぬけ", "ひかりのねんど"),
  ]
  let through = attempt_turn_with_cache(
    sub_state,
    UseMove(0),
    UseMove(0),
    slipper,
    foe,
    new_damage_cache(),
  )
  assert_true(
    flch_close(it_mass(through, fn(s) { s.my_item_override[0] == Some("たべのこし") }), 1.0),
  )
}

///|
test "item transfer: トリックは相手のねんちゃくなら持ち物の有無によらず失敗する" {
  let foe = [ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [it_splash()], "ねんちゃく", "")]
  let me = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [it_trick()], "", "ひかりのねんど")]
  let outs = it_turn(me, foe, 200, 200)
  assert_true(
    flch_close(
      it_mass(outs, fn(s) {
        s.my_item_consumed[0] || (s.opp_item_override.length() > 0 && s.opp_item_override[0] != None)
      }),
      0.0,
    ),
  )
}

///|
test "item transfer: 持ち主自身のねんちゃくはトリックで自分の持ち物を渡すのを止めない" {
  let foe = [ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [it_splash()], "", "")]
  let me = [
    ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [it_trick()], "ねんちゃく", "ひかりのねんど"),
  ]
  let outs = it_turn(me, foe, 200, 200)
  assert_true(
    flch_close(it_mass(outs, fn(s) { s.opp_item_override[0] == Some("ひかりのねんど") }), 1.0),
  )
}

///|
test "item transfer: 受け手と同じ種族のメガストーンは奪えず、渡すこともできない" {
  let thief_pokemon = { ..flch_pokemon("me", "ノーマル", 200, 120), global_no: "0006" }
  let thief = [ko_cmb(thief_pokemon, [it_thief()], "", "")]
  let holder_pokemon = { ..flch_pokemon("foe", "ノーマル", 200, 60), global_no: "0003" }
  let holder = [
    ko_cmb(holder_pokemon, [it_splash()], "", "リザードナイトＸ"),
  ]
  let stolen = it_turn(thief, holder, 200, 200)
  assert_true(flch_close(it_mass(stolen, fn(s) { s.opp_item_consumed[0] }), 0.0))
  let user_pokemon = { ..flch_pokemon("me", "ノーマル", 200, 120), global_no: "0003" }
  let giver = [
    ko_cmb(user_pokemon, [it_trick()], "", "リザードナイトＸ"),
  ]
  let receiver_pokemon = { ..flch_pokemon("foe", "ノーマル", 200, 60), global_no: "0006" }
  let receiver = [ko_cmb(receiver_pokemon, [it_splash()], "", "")]
  let refused = it_turn(giver, receiver, 200, 200)
  assert_true(
    flch_close(
      it_mass(refused, fn(s) {
        s.opp_item_override.length() > 0 && s.opp_item_override[0] != None
      }),
      0.0,
    ),
  )
  let own_pokemon = { ..flch_pokemon("me", "ノーマル", 200, 120), global_no: "0006" }
  let own_stone = [ko_cmb(own_pokemon, [it_trick()], "", "リザードナイトＸ")]
  let empty = [ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [it_splash()], "", "")]
  let own_refused = it_turn(own_stone, empty, 200, 200)
  assert_true(
    flch_close(
      it_mass(own_refused, fn(s) {
        s.opp_item_override.length() > 0 && s.opp_item_override[0] != None
      }),
      0.0,
    ),
  )
}
