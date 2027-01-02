///|
test "knock off MC: 剥がした ひかりのねんど の壁は 5 ターン (MC)" {
  let reflect = flch_move("リフレクター", "エスパー", @model.Status, 0, 100, 0)
  let foe = ko_cmb(
    flch_pokemon("foe", "ノーマル", 200, 60),
    [flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)],
    "",
    "",
  )
  let user = ko_cmb(
    flch_pokemon("me", "ノーマル", 200, 120),
    [reflect],
    "",
    "ひかりのねんど",
  )
  let ranks = [0, 0, 0, 0, 0]
  let kept_buf = [0, 0, 0, 0, 0, 0]
  let _ = team_perform_attack(
    user,
    foe,
    200,
    reflect,
    seeded_rng(1UL),
    ranks,
    ranks,
    screen_io=kept_buf,
  )
  let removed_buf = [0, 0, 0, 0, 0, 0]
  let removed_user = consumed_item_view([user], 0, [true])
  let _ = team_perform_attack(
    removed_user,
    foe,
    200,
    reflect,
    seeded_rng(1UL),
    ranks,
    ranks,
    screen_io=removed_buf,
  )
  assert_true(kept_buf[0] == 8)
  assert_true(removed_buf[0] == 5)
}

///|
test "knock off MC: 剥がした ふうせん は MC のグラスフィールド回復の対象になる" {
  let splash = flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)
  let team = [
    ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [splash], "", "ふうせん"),
  ]
  let floating = [100]
  apply_grassy_heal_active(
    0,
    floating,
    live_roster(team, [false]),
    [false],
    200,
    @model.Field::Grassy,
  )
  assert_true(floating[0] == 100)
  let grounded = [100]
  apply_grassy_heal_active(
    0,
    grounded,
    live_roster(team, [true]),
    [false],
    200,
    @model.Field::Grassy,
  )
  assert_true(grounded[0] > 100)
}

///|
test "knock off MC: 剥がした きれいなぬけがら は拘束中の交代を開けない" {
  let splash = flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)
  let holder = ko_cmb(
    flch_pokemon("foe", "ノーマル", 200, 60),
    [splash],
    "",
    "きれいなぬけがら",
  )
  assert_true(bind_switch_free(2, consumed_item_view([holder], 0, [false]), false, ""))
  assert_true(!bind_switch_free(2, consumed_item_view([holder], 0, [true]), false, ""))
}
