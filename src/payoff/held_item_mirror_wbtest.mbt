///|
/// ものまねハーブ。本文は champout iteminfo「相手の能力が上がった時　自分も同じように」。

///|
test "ものまねハーブ: 名前が完全一致するときだけコピーする" {
  @debug.assert_eq(item_copies_opponent_boosts("ものまねハーブ"), true)
  @debug.assert_eq(item_copies_opponent_boosts("しろいハーブ"), false)
  @debug.assert_eq(item_copies_opponent_boosts(""), false)
  @debug.assert_eq(holds_stat_herb("しろいハーブ"), true)
  @debug.assert_eq(holds_stat_herb("ものまねハーブ"), true)
  @debug.assert_eq(holds_stat_herb("オボンのみ"), false)
}

///|
test "ものまねハーブ: 上がった段階だけをコピーし、下がった段階はコピーしない" {
  let d = positive_stage_deltas([0, 1, 0, 0, 0], [2, 0, 0, -1, 1])
  @debug.assert_eq(d, [2, 0, 0, 0, 1])
  @debug.assert_eq(positive_stage_deltas([0], [0]).length(), 0)
  @debug.assert_eq(positive_stage_deltas([], [1, 0, 0, 0, 0]).length(), 0)
}

///|
test "ものまねハーブ: あまのじゃくはコピーした上昇を反転する" {
  let ranks = [0, 0, 0, 0, 0]
  apply_copied_stages(ranks, "あまのじゃく", [2, 0, 1, 0, 0])
  @debug.assert_eq(ranks, [-2, 0, -1, 0, 0])
  let plain = [0, 0, 0, 0, 0]
  apply_copied_stages(plain, "", [2, 0, 0, 0, 0])
  @debug.assert_eq(plain[0], 2)
}

///|
test "ものまねハーブ: 一度コピーすると消費し、2 回目はコピーしない" {
  let howl = [1, 0, 0, 0, 0]
  let team = [wh_mon("Mirror", [wh_nop()], "", "ものまねハーブ")]
  let hps = [100]
  let ranks = [0, 0, 0, 0, 0]
  let consumed = [false]
  let copied = try_mirror_copy(team, 0, hps, ranks, consumed, "", howl)
  @debug.assert_eq(copied, true)
  @debug.assert_eq(ranks, [1, 0, 0, 0, 0])
  @debug.assert_eq(consumed[0], true)
  ranks[0] = 0
  let again = try_mirror_copy(team, 0, hps, ranks, consumed, "", howl)
  @debug.assert_eq(again, false)
  @debug.assert_eq(ranks[0], 0)
  let view = consumed_item_view(team, 0, consumed)
  @debug.assert_eq(view.item, "")
}

///|
test "ものまねハーブ: 誰も持っていなければ roster フラグは 0" {
  let plain = wh_team(wh_mon("Plain", [wh_nop()], "", ""))
  @debug.assert_eq(roster_stat_herb_live(plain, plain), 0)
  let herb = wh_team(wh_mon("Herb", [wh_nop()], "", "しろいハーブ"))
  @debug.assert_eq(roster_stat_herb_live(plain, herb), 1)
  let mirror = wh_team(wh_mon("Mirror", [wh_nop()], "", "ものまねハーブ"))
  @debug.assert_eq(roster_stat_herb_live(mirror, plain), 1)
  @debug.assert_eq(stage_snapshot(0, [1, 2, 3, 4, 5]).length(), 0)
}

///|
fn mh_state() -> SwitchingGameState {
  { ..im_state(), stat_herb_live: 1 }
}

///|
fn mh_howl() -> @model.Move {
  mk_move("とおぼえ", "ノーマル", @model.Status, 0, stat_effects=[
    @model.StatEffect::{ stat: 0, delta: 1, target: 0 },
  ])
}

///|
test "ものまねハーブ: 相手のとおぼえを同じだけコピーして消費する" {
  let howl = mh_howl()
  let my = wh_team(wh_mon("Howler", [howl], "", ""))
  let opp = wh_team(wh_mon("Mirror", [wh_nop()], "", "ものまねハーブ"))
  let s = with_post_hit_effects(mh_state(), true, 0, 0, my, opp, howl, 0)
  @debug.assert_eq(s.my_ranks, [1, 0, 0, 0, 0])
  @debug.assert_eq(s.opp_ranks, [1, 0, 0, 0, 0])
  @debug.assert_eq(s.opp_item_consumed[0], true)
  @debug.assert_eq(s.my_item_consumed[0], false)
  let again = with_post_hit_effects(s, true, 0, 0, my, opp, howl, 0)
  @debug.assert_eq(again.my_ranks[0], 2)
  @debug.assert_eq(again.opp_ranks[0], 1)
  @debug.assert_eq(again.opp_item_consumed[0], true)
}

///|
test "ものまねハーブ: あまのじゃくの所持者はコピーを反転して消費する" {
  let howl = mh_howl()
  let my = wh_team(wh_mon("Howler", [howl], "", ""))
  let opp = wh_team(wh_mon("Contrary", [wh_nop()], "あまのじゃく", "ものまねハーブ"))
  let s = with_post_hit_effects(mh_state(), true, 0, 0, my, opp, howl, 0)
  @debug.assert_eq(s.opp_ranks, [-1, 0, 0, 0, 0])
  @debug.assert_eq(s.opp_item_consumed[0], true)
}

///|
test "ものまねハーブ: まけんきの正味の上昇をコピーする" {
  let growl = wh_growl()
  let my = wh_team(wh_mon("Mirror", [growl], "", "ものまねハーブ"))
  let opp = wh_team(wh_mon("Defiant", [wh_nop()], "まけんき", ""))
  let s = with_post_hit_effects(mh_state(), true, 0, 0, my, opp, growl, 0)
  @debug.assert_eq(s.opp_ranks[0], 1)
  @debug.assert_eq(s.my_ranks, [1, 0, 0, 0, 0])
  @debug.assert_eq(s.my_item_consumed[0], true)
}

///|
test "ものまねハーブ: フラグが 0 のときはコピーしない" {
  let howl = mh_howl()
  let my = wh_team(wh_mon("Howler", [howl], "", ""))
  let opp = wh_team(wh_mon("Mirror", [wh_nop()], "", "ものまねハーブ"))
  let s = with_post_hit_effects(im_state(), true, 0, 0, my, opp, howl, 0)
  @debug.assert_eq(s.my_ranks[0], 1)
  @debug.assert_eq(s.opp_ranks[0], 0)
  @debug.assert_eq(s.opp_item_consumed[0], false)
}
