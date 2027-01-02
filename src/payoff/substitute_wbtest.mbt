///|
fn sb_sub_move() -> @model.Move {
  flch_move("みがわり", "ノーマル", @model.Status, 0, 101, 0)
}

///|
fn sb_splash() -> @model.Move {
  flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)
}

///|
fn sb_stat_drop(name : String, category : @model.MoveCategory) -> @model.Move {
  {
    ..flch_move(name, "ノーマル", category, 0, 100, 0),
    stat_effects: [@model.StatEffect::{ stat: 0, delta: -1, target: 1 }],
  }
}

///|
fn sb_poison() -> @model.Move {
  {
    ..flch_move("どくどく", "どく", @model.Status, 0, 100, 0),
    status_effect: Some((@model.PoisonKind, 100)),
  }
}

///|
fn sb_fast_bite() -> Array[Combatant] {
  [
    flch_cmb(
      flch_pokemon("fast", "ノーマル", 200, 120),
      [flch_bite(100)],
      "",
    ),
  ]
}

///|
fn sb_slow_tackle() -> Array[Combatant] {
  [
    flch_cmb(
      flch_pokemon("slow", "ノーマル", 200, 60),
      [flch_tackle()],
      "",
    ),
  ]
}

///|
fn sb_all(outs : Array[(Double, SwitchingGameState)], pred : (SwitchingGameState) -> Bool) -> Bool {
  flch_close(flch_mass(outs, pred), 1.0)
}

///|
test "みがわり: 最大 HP の 1/4 を払い、同じ残 HP の みがわり を出す" {
  let outs = flch_turn(
    flch_state(200, 200, @model.None, @model.None),
    flch_my_first_team(sb_sub_move(), ""),
    flch_opp_team(sb_splash(), ""),
  )
  assert_true(sb_all(outs, fn(s) { s.my_hps[0] == 150 && s.my_sub == 50 }))
}

///|
test "みがわり: 現在 HP が最大 HP の 1/4 以下なら失敗し HP を払わない" {
  let outs = flch_turn(
    flch_state(50, 200, @model.None, @model.None),
    flch_my_first_team(sb_sub_move(), ""),
    flch_opp_team(sb_splash(), ""),
  )
  assert_true(sb_all(outs, fn(s) { s.my_hps[0] == 50 && s.my_sub == 0 }))
}

///|
test "みがわり: 現在 HP が 1/4 を 1 上回れば成功する" {
  let outs = flch_turn(
    flch_state(51, 200, @model.None, @model.None),
    flch_my_first_team(sb_sub_move(), ""),
    flch_opp_team(sb_splash(), ""),
  )
  assert_true(sb_all(outs, fn(s) { s.my_hps[0] == 1 && s.my_sub == 50 }))
}

///|
test "みがわり: 既にみがわりがあれば失敗し HP を払わない" {
  let base = { ..flch_state(200, 200, @model.None, @model.None), my_sub: 30 }
  let outs = flch_turn(
    base,
    flch_my_first_team(sb_sub_move(), ""),
    flch_opp_team(sb_splash(), ""),
  )
  assert_true(sb_all(outs, fn(s) { s.my_hps[0] == 200 && s.my_sub == 30 }))
}

///|
test "みがわり: 最大 HP 1 (ヌケニン) は出せない" {
  let shed = [
    flch_cmb(flch_pokemon("shed", "ノーマル", 1, 120), [sb_sub_move()], ""),
  ]
  let outs = flch_turn(
    flch_state(1, 200, @model.None, @model.None),
    shed,
    flch_opp_team(sb_splash(), ""),
  )
  assert_true(sb_all(outs, fn(s) { s.my_hps[0] == 1 && s.my_sub == 0 }))
}

///|
test "みがわり: 残 HP を超える攻撃は割り、超過は使用者に行かない" {
  let base = { ..flch_state(200, 200, @model.None, @model.None), my_sub: 5 }
  let outs = flch_turn(
    base,
    flch_my_first_team(sb_splash(), ""),
    flch_opp_team(flch_tackle(), ""),
  )
  assert_true(sb_all(outs, fn(s) { s.my_hps[0] == 200 && s.my_sub == 0 }))
}

///|
test "みがわり: 残 HP が大きければ攻撃は残 HP だけを削る" {
  let base = { ..flch_state(200, 200, @model.None, @model.None), my_sub: 500 }
  let outs = flch_turn(
    base,
    flch_my_first_team(sb_splash(), ""),
    flch_opp_team(flch_tackle(), ""),
  )
  assert_true(sb_all(outs, fn(s) { s.my_hps[0] == 200 && s.my_sub > 0 && s.my_sub < 500 }))
}

///|
test "みがわり: 相手の能力変化技を止める (対照: みがわりが無ければ下がる)" {
  let drop = sb_stat_drop("にらみつける", @model.Status)
  let blocked = flch_turn(
    { ..flch_state(200, 200, @model.None, @model.None), my_sub: 50 },
    flch_my_first_team(sb_splash(), ""),
    flch_opp_team(drop, ""),
  )
  assert_true(sb_all(blocked, fn(s) { s.my_ranks[0] == 0 && s.my_hps[0] == 200 }))
  let open = flch_turn(
    flch_state(200, 200, @model.None, @model.None),
    flch_my_first_team(sb_splash(), ""),
    flch_opp_team(drop, ""),
  )
  assert_true(sb_all(open, fn(s) { s.my_ranks[0] == -1 }))
}

///|
test "みがわり: 相手の状態異常技を止める (対照: みがわりが無ければ どく)" {
  let poison = sb_poison()
  let blocked = flch_turn(
    { ..flch_state(200, 200, @model.None, @model.None), my_sub: 50 },
    flch_my_first_team(sb_splash(), ""),
    flch_opp_team(poison, ""),
  )
  assert_true(sb_all(blocked, fn(s) { s.my_status[0] == @model.None }))
  let open = flch_turn(
    flch_state(200, 200, @model.None, @model.None),
    flch_my_first_team(sb_splash(), ""),
    flch_opp_team(poison, ""),
  )
  assert_true(sb_all(open, fn(s) { s.my_status[0] == @model.Poison }))
}

///|
test "みがわり: 相手の追加効果 (ひるみ) を止める (対照: みがわりが無ければ ひるむ)" {
  let my_team = flch_opp_team(flch_tackle(), "")
  let blocked = flch_turn(
    { ..flch_state(200, 200, @model.None, @model.None), my_sub: 50 },
    my_team,
    sb_fast_bite(),
  )
  assert_true(sb_all(blocked, fn(s) { s.opp_hps[0] < 200 }))
  let open = flch_turn(
    flch_state(200, 200, @model.None, @model.None),
    my_team,
    sb_fast_bite(),
  )
  assert_true(sb_all(open, fn(s) { s.opp_hps[0] == 200 }))
}

///|
test "みがわり: 音技の能力変化は みがわりを無視する" {
  let shout = sb_stat_drop("なきごえ", @model.Status)
  let outs = flch_turn(
    { ..flch_state(200, 200, @model.None, @model.None), my_sub: 50 },
    flch_my_first_team(sb_splash(), ""),
    flch_opp_team(shout, ""),
  )
  assert_true(sb_all(outs, fn(s) { s.my_ranks[0] == -1 && s.my_sub == 50 }))
}

///|
test "みがわり: 音の攻撃は みがわりを無視して HP に当たる" {
  let voice = flch_move("ハイパーボイス", "ノーマル", @model.Special, 90, 100, 0)
  let outs = flch_turn(
    { ..flch_state(200, 200, @model.None, @model.None), my_sub: 50 },
    flch_my_first_team(sb_splash(), ""),
    flch_opp_team(voice, ""),
  )
  assert_true(sb_all(outs, fn(s) { s.my_hps[0] < 200 && s.my_sub == 50 }))
}

///|
test "みがわり: すりぬけの攻撃は みがわりを無視する" {
  let outs = flch_turn(
    { ..flch_state(200, 200, @model.None, @model.None), my_sub: 50 },
    flch_my_first_team(sb_splash(), ""),
    flch_opp_team(flch_tackle(), "すりぬけ"),
  )
  assert_true(sb_all(outs, fn(s) { s.my_hps[0] < 200 && s.my_sub == 50 }))
}

///|
test "みがわり: 交代で みがわりは消える" {
  let my_team = [
    flch_cmb(flch_pokemon("a", "ノーマル", 200, 120), [sb_splash()], ""),
    flch_cmb(flch_pokemon("b", "ノーマル", 200, 120), [sb_splash()], ""),
  ]
  let opp_team = [
    flch_cmb(flch_pokemon("o", "ノーマル", 200, 60), [sb_splash()], ""),
    flch_cmb(flch_pokemon("p", "ノーマル", 200, 60), [sb_splash()], ""),
  ]
  let outs = attempt_turn_with_cache(
    { ..rg_state([200, 200], [200, 200]), my_sub: 50 },
    Switch(1),
    UseMove(0),
    my_team,
    opp_team,
    new_damage_cache(),
  )
  assert_true(sb_all(outs, fn(s) { s.my_active == 1 && s.my_sub == 0 }))
}

///|
test "みがわり: バトンタッチの交代は みがわりを残す" {
  assert_true(sub_after_pivot(50, true) == 50)
  assert_true(sub_after_pivot(50, false) == 0)
  assert_true(sub_after_switch(50, Switch(1)) == 0)
  assert_true(sub_after_switch(50, UseMove(0)) == 50)
}

///|
test "みがわり: 吸収の割り算 (一段・突破・多段の残り)" {
  let (r1, a1, l1, h1) = substitute_absorb(50, 30, 1)
  @debug.assert_eq((r1, a1, l1, h1), (20, 30, 0, 0))
  let (r2, a2, l2, h2) = substitute_absorb(50, 60, 1)
  @debug.assert_eq((r2, a2, l2, h2), (0, 50, 0, 0))
  let (r3, a3, l3, h3) = substitute_absorb(10, 40, 2)
  @debug.assert_eq((r3, a3, l3, h3), (0, 10, 20, 1))
  let (r4, a4, l4, h4) = substitute_absorb(30, 40, 2)
  @debug.assert_eq((r4, a4, l4, h4), (0, 30, 0, 0))
  let (r5, a5, l5, h5) = substitute_absorb(50, 9, 3)
  @debug.assert_eq((r5, a5, l5, h5), (41, 9, 0, 0))
  let (r6, a6, l6, h6) = substitute_absorb(100, 10, 3)
  @debug.assert_eq((r6, a6, l6, h6), (90, 10, 0, 0))
}

///|
test "みがわり: 費用・失敗条件・音技・対象判定の純関数" {
  @debug.assert_eq(substitute_cost(200), 50)
  @debug.assert_eq(substitute_cost(1), 0)
  assert_true(substitute_use_fails(50, 200, 0))
  assert_true(!substitute_use_fails(51, 200, 0))
  assert_true(substitute_use_fails(200, 200, 30))
  assert_true(substitute_use_fails(200, 1, 0))
  assert_true(is_sound_move("ほえる"))
  assert_true(is_sound_move("ハイパーボイス"))
  assert_true(!is_sound_move("たいあたり"))
  assert_true(!is_sound_move("みがわり"))
  assert_true(status_move_targets_foe(sb_stat_drop("にらみつける", @model.Status)))
  assert_true(status_move_targets_foe(sb_poison()))
  assert_true(!status_move_targets_foe(sb_sub_move()))
  assert_true(!status_move_targets_foe(sb_splash()))
  assert_true(!status_move_targets_foe(flch_tackle()))
}

///|
test "みがわり: 身代わり越しのドラゴンテールは交代を起こさない (対照: 無ければ交代する)" {
  let tail = flch_move("ドラゴンテール", "ドラゴン", @model.Physical, 60, 100, 0)
  let my_team = [
    flch_cmb(flch_pokemon("a", "ノーマル", 200, 120), [sb_splash()], ""),
    flch_cmb(flch_pokemon("b", "ノーマル", 200, 120), [sb_splash()], ""),
  ]
  let opp_team = [
    flch_cmb(flch_pokemon("o", "ノーマル", 200, 60), [tail], ""),
    flch_cmb(flch_pokemon("p", "ノーマル", 200, 60), [sb_splash()], ""),
  ]
  let blocked = attempt_turn_with_cache(
    { ..rg_state([200, 200], [200, 200]), my_sub: 50 },
    UseMove(0),
    UseMove(0),
    my_team,
    opp_team,
    new_damage_cache(),
  )
  assert_true(sb_all(blocked, fn(s) { s.my_active == 0 }))
  let open = attempt_turn_with_cache(
    rg_state([200, 200], [200, 200]),
    UseMove(0),
    UseMove(0),
    my_team,
    opp_team,
    new_damage_cache(),
  )
  assert_true(flch_mass(open, fn(s) { s.my_active == 1 }) > 0.0)
}
