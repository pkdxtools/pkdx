///|
/// シングルの命中・回避ランク。最初の切り出し: 長さ 7 と確定変化だけ。

///|
fn acc_mon(
  name : String,
  moves : Array[@model.Move],
  spe? : Int = 100,
) -> Combatant {
  im_combatant(im_pokemon(name, spe=spe), moves)
}

///|
fn acc_state7() -> SwitchingGameState {
  let s = im_state(my_hps=[200, 200, 200], opp_hps=[200, 200, 200])
  { ..s, my_ranks: [0, 0, 0, 0, 0, 0, 0], opp_ranks: [0, 0, 0, 0, 0, 0, 0] }
}

///|
test "命中段階: Showdown の trunc 式で命中と回避を合成する" {
  @debug.assert_eq(accuracy_after_stages(100, 0, 0), 100)
  @debug.assert_eq(accuracy_after_stages(100, -1, 0), 75)
  @debug.assert_eq(accuracy_after_stages(80, 0, 1), 60)
  @debug.assert_eq(accuracy_after_stages(80, 1, 0), 100)
  @debug.assert_eq(accuracy_after_stages(75, -1, 0), 56)
  @debug.assert_eq(accuracy_after_stages(101, -2, 2), 101)
}

///|
test "どろかけのあと相手の命中75の技は外れ枝が増える" {
  let mud = mk_move("どろかけ", "じめん", @model.Special, 20, accuracy=100)
  let blast = mk_move("はどうだん", "かくとう", @model.Special, 80, accuracy=75)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let me = acc_mon("自分", [mud, splash], spe=120)
  let foe = acc_mon("相手", [splash, blast], spe=80)
  let first = attempt_turn_with_cache(
    acc_state7(), UseMove(0), UseMove(0), [me], [foe], new_damage_cache(),
  )
  assert_true(first.length() > 0)
  let after = first[0].1
  @debug.assert_eq(after.opp_ranks[5], -1)
  @debug.assert_eq(
    attempt_accuracy(after, UseMove(1), false, [foe], [me]),
    56,
  )
  let second = attempt_turn_with_cache(
    after, UseMove(1), UseMove(1), [me], [foe], new_damage_cache(),
  )
  let mut miss_mass = 0.0
  for item in second {
    let (p, s) = item
    if s.my_hps[0] == after.my_hps[0] {
      miss_mass = miss_mass + p
    }
  }
  assert_true(miss_mass > 0.43 && miss_mass < 0.45)
}

///|
test "かげぶんしんは自分の回避を1段階上げ、相手の命中を下げる" {
  let dodge = mk_move("かげぶんしん", "ノーマル", @model.Status, 0, accuracy=101)
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 40, accuracy=80)
  let me = acc_mon("自分", [dodge], spe=80)
  let foe = acc_mon("相手", [hit], spe=120)
  let outs = attempt_turn_with_cache(
    acc_state7(), UseMove(0), UseMove(0), [me], [foe], new_damage_cache(),
  )
  let after = outs[0].1
  @debug.assert_eq(after.my_ranks[6], 1)
  @debug.assert_eq(
    attempt_accuracy(after, UseMove(0), false, [foe], [me]),
    60,
  )
}

///|
test "あまいかおり・ちいさくなる・とぐろをまくの確定変化" {
  let sweet = mk_move("あまいかおり", "ノーマル", @model.Status, 0, accuracy=100)
  let mini = mk_move("ちいさくなる", "ノーマル", @model.Status, 0, accuracy=101)
  let coil = mk_move("とぐろをまく", "どく", @model.Status, 0, accuracy=101)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let foe = acc_mon("相手", [splash], spe=80)
  let sweet_out = attempt_turn_with_cache(
    acc_state7(),
    UseMove(0),
    UseMove(0),
    [acc_mon("自分", [sweet], spe=120)],
    [foe],
    new_damage_cache(),
  )
  @debug.assert_eq(sweet_out[0].1.opp_ranks[6], -2)
  let mini_out = attempt_turn_with_cache(
    acc_state7(),
    UseMove(0),
    UseMove(0),
    [acc_mon("自分", [mini], spe=120)],
    [foe],
    new_damage_cache(),
  )
  @debug.assert_eq(mini_out[0].1.my_ranks[6], 2)
  let coil_out = attempt_turn_with_cache(
    acc_state7(),
    UseMove(0),
    UseMove(0),
    [acc_mon("自分", [coil], spe=120)],
    [foe],
    new_damage_cache(),
  )
  @debug.assert_eq(coil_out[0].1.my_ranks[0], 1)
  @debug.assert_eq(coil_out[0].1.my_ranks[1], 1)
  @debug.assert_eq(coil_out[0].1.my_ranks[5], 1)
}

///|
test "交代は命中と回避のランクも0に戻す" {
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let lead = acc_mon("先発", [splash], spe=100)
  let bench = acc_mon("控え", [splash], spe=80)
  let foe = acc_mon("相手", [splash], spe=90)
  let st = acc_state7()
  st.my_ranks[5] = -1
  st.my_ranks[6] = 2
  st.opp_ranks[5] = 1
  st.opp_ranks[6] = -2
  let outs = attempt_turn_with_cache(
    st, Switch(1), UseMove(0), [lead, bench], [foe], new_damage_cache(),
  )
  let after = outs[0].1
  @debug.assert_eq(after.my_active, 1)
  @debug.assert_eq(after.my_ranks[5], 0)
  @debug.assert_eq(after.my_ranks[6], 0)
  @debug.assert_eq(after.opp_ranks[5], 1)
  @debug.assert_eq(after.opp_ranks[6], -2)
}

///|
test "だくりゅうは命中ランクを下げない" {
  let muddy = mk_move("だくりゅう", "みず", @model.Special, 90, accuracy=85)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0, accuracy=101)
  let me = acc_mon("自分", [muddy], spe=120)
  let foe = acc_mon("相手", [splash], spe=80)
  let outs = attempt_turn_with_cache(
    acc_state7(), UseMove(0), UseMove(0), [me], [foe], new_damage_cache(),
  )
  for item in outs {
    let (_, s) = item
    if s.opp_ranks.length() > 5 {
      @debug.assert_eq(s.opp_ranks[5], 0)
    }
  }
}

///|
test "MC: かげぶんしんのあと相手の命中判定が回避ランクを読む" {
  let dodge = mk_move("かげぶんしん", "ノーマル", @model.Status, 0, accuracy=101)
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 40, accuracy=80)
  let me = acc_mon("自分", [dodge])
  let foe = acc_mon("相手", [hit])
  let plain = mc_attempt_accuracy(foe, hit, me, @model.Weather::None)
  @debug.assert_eq(plain, 80)
  let ranked = mc_attempt_accuracy(
    foe,
    hit,
    me,
    @model.Weather::None,
    attacker_ranks=[0, 0, 0, 0, 0, 0, 0],
    defender_ranks=[0, 0, 0, 0, 0, 0, 1],
  )
  @debug.assert_eq(ranked, 60)
}
