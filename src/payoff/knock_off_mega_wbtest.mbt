///|
fn ko_species(global_no : String, name_ja : String) -> @model.Pokemon {
  { ..flch_pokemon(name_ja, "ノーマル", 200, 60), global_no: global_no }
}

///|
fn ko_mega(name_ja : String) -> @model.MegaForm {
  {
    atk: 100,
    def_: 100,
    spa: 100,
    spd: 100,
    spe: 100,
    type1: "ノーマル",
    type2: "",
    ability: "",
    name_ja,
  }
}

///|
fn ko_holder(
  pokemon : @model.Pokemon,
  item : String,
  mega_form? : @model.MegaForm? = None,
) -> Array[Combatant] {
  [
    ko_cmb(
      pokemon,
      [flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)],
      "",
      item,
      mega_form~,
    ),
  ]
}

///|
fn ko_opp_hit_exp(
  holder : Array[Combatant],
  st : SwitchingGameState,
) -> Array[(Double, SwitchingGameState)] {
  attempt_turn_with_cache(
    st,
    UseMove(0),
    UseMove(0),
    ko_my_team(ko_move("はたきおとす", 65, 100), ""),
    holder,
    new_damage_cache(),
  )
}

///|
fn ko_opp_removed_any(outs : Array[(Double, SwitchingGameState)]) -> Bool {
  let mut removed = false
  for item in outs {
    let (_, s) = item
    if s.opp_item_consumed[0] {
      removed = true
    }
  }
  removed
}

///|
test "knock off: メガ可能な持ち主の たべのこし は剥がされ 1.5 倍になる" {
  let st = flch_state(200, 200, @model.None, @model.None)
  let holder = ko_holder(
    ko_species("0009", "カメックス"),
    "たべのこし",
    mega_form=Some(ko_mega("メガカメックス")),
  )
  let outs = ko_opp_hit_exp(holder, st)
  assert_true(ko_opp_removed_any(outs))
  let power97 = ko_run(ko_move("ダミー", 97, 100), "", "", "", st, UseMove(0))
  assert_true(flch_close(ko_exp_opp_hp(outs), ko_exp_opp_hp(power97)))
}

///|
test "knock off: 種族の違うメガストーンは剥がされ 1.5 倍になる" {
  let st = flch_state(200, 200, @model.None, @model.None)
  let holder = ko_holder(
    ko_species("0009", "カメックス"),
    "リザードナイトＸ",
    mega_form=Some(ko_mega("メガカメックス")),
  )
  let outs = ko_opp_hit_exp(holder, st)
  assert_true(ko_opp_removed_any(outs))
  let power97 = ko_run(ko_move("ダミー", 97, 100), "", "", "", st, UseMove(0))
  assert_true(flch_close(ko_exp_opp_hp(outs), ko_exp_opp_hp(power97)))
}

///|
test "knock off: 持ち主の種族のメガストーンは mega 前も後も剥がさず 1.5 倍も掛けない" {
  let st = flch_state(200, 200, @model.None, @model.None)
  let own = ko_holder(
    ko_species("0006", "リザードン"),
    "リザードナイトＸ",
    mega_form=Some(ko_mega("メガリザードンＸ")),
  )
  let outs = ko_opp_hit_exp(own, st)
  assert_true(!ko_opp_removed_any(outs))
  let power65 = ko_run(ko_move("ダミー", 65, 100), "", "", "", st, UseMove(0))
  assert_true(flch_close(ko_exp_opp_hp(outs), ko_exp_opp_hp(power65)))
  let mega_st = { ..st, opp_mega_used: true, opp_megaed: [true] }
  let mega_outs = ko_opp_hit_exp(own, mega_st)
  assert_true(!ko_opp_removed_any(mega_outs))
  let plain = ko_holder(
    ko_species("0006", "リザードン"),
    "",
    mega_form=Some(ko_mega("メガリザードンＸ")),
  )
  let plain_outs = ko_opp_hit_exp(plain, mega_st)
  assert_true(flch_close(ko_exp_opp_hp(mega_outs), ko_exp_opp_hp(plain_outs)))
}

///|
test "knock off: 持ち主の種族のメガストーンは mega_form が無くても剥がさない" {
  let st = flch_state(200, 200, @model.None, @model.None)
  let own = ko_holder(ko_species("0006", "リザードン"), "リザードナイトＸ")
  let outs = ko_opp_hit_exp(own, st)
  assert_true(!ko_opp_removed_any(outs))
  let power65 = ko_run(ko_move("ダミー", 65, 100), "", "", "", st, UseMove(0))
  assert_true(flch_close(ko_exp_opp_hp(outs), ko_exp_opp_hp(power65)))
}

///|
test "knock off: MC の mega 後も持ち主の種族のメガストーンは剥がさず、他種族は剥がす" {
  let own_base = ko_cmb(
    ko_species("0006", "リザードン"),
    [flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)],
    "",
    "リザードナイトＸ",
    mega_form=Some(ko_mega("メガリザードンＸ")),
  )
  let own = mc_flatten_mega(own_base)
  assert_true(own.pokemon.global_no == "0006")
  assert_true(!knock_off_can_take(own))
  let consumed : Array[Bool] = [false]
  knock_off_mc_after_hit(
    ko_move("はたきおとす", 65, 100),
    200,
    150,
    200,
    "",
    own,
    consumed,
    0,
  )
  assert_true(!consumed[0])
  let other = mc_flatten_mega(
    ko_cmb(
      ko_species("0009", "カメックス"),
      [flch_move("はねる", "ノーマル", @model.Status, 0, 100, 0)],
      "",
      "リザードナイトＸ",
      mega_form=Some(ko_mega("メガカメックス")),
    ),
  )
  knock_off_mc_after_hit(
    ko_move("はたきおとす", 65, 100),
    200,
    150,
    200,
    "",
    other,
    consumed,
    0,
  )
  assert_true(consumed[0])
}
