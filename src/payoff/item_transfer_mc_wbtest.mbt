///|
test "item transfer MC: どろぼうは持ち物なしの使用者に相手の持ち物を移し、基底と重ねの両方へ書く" {
  let thief = flch_move("どろぼう", "あく", @model.Physical, 40, 100, 0)
  let own = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [thief], "", "")]
  let opp = [ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [thief], "", "たべのこし")]
  let own_base = own.copy()
  let opp_base = opp.copy()
  let own_consumed = [false]
  let opp_consumed = [false]
  let turn_void = [false, false]
  item_transfer_mc_after_hit(
    thief, true, true, own_base, own, own_consumed, 0, 200, own[0].ability,
    opp_base, opp, opp_consumed, 0, 150, false, turn_void,
  )
  assert_true(!own_consumed[0])
  assert_true(own[0].item == "たべのこし")
  assert_true(own_base[0].item == "たべのこし")
  assert_true(opp_consumed[0])
  assert_true(turn_void[0] == false && turn_void[1] == false)
}

///|
test "item transfer MC: 持ち物を持つ使用者のどろぼうと、外れ・まもる (landed 偽) は何も移さない" {
  let thief = flch_move("どろぼう", "あく", @model.Physical, 40, 100, 0)
  let own = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [thief], "", "ひかりのねんど")]
  let opp = [ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [thief], "", "たべのこし")]
  let own_consumed = [false]
  let opp_consumed = [false]
  let turn_void = [false, false]
  item_transfer_mc_after_hit(
    thief, true, true, own.copy(), own, own_consumed, 0, 200, own[0].ability,
    opp.copy(), opp, opp_consumed, 0, 150, false, turn_void,
  )
  assert_true(!opp_consumed[0])
  assert_true(own[0].item == "ひかりのねんど")
  let own2 = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [thief], "", "")]
  let untouched = [false]
  item_transfer_mc_after_hit(
    thief, false, true, own2.copy(), own2, [false], 0, 200, own2[0].ability,
    opp.copy(), opp, untouched, 0, 200, false, turn_void,
  )
  assert_true(!untouched[0])
  assert_true(own2[0].item == "")
}

///|
test "item transfer MC: トリックは両者の持ち物を入れ替え、どちらの消費フラグも立てない" {
  let trick = flch_move("トリック", "エスパー", @model.Status, 0, 100, 0)
  let own = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [trick], "", "ひかりのねんど")]
  let opp = [ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [trick], "", "たべのこし")]
  let own_consumed = [false]
  let opp_consumed = [false]
  let turn_void = [false, false]
  item_transfer_mc_after_hit(
    trick, true, true, own.copy(), own, own_consumed, 0, 200, own[0].ability,
    opp.copy(), opp, opp_consumed, 0, 200, false, turn_void,
  )
  assert_true(own[0].item == "たべのこし" && !own_consumed[0])
  assert_true(opp[0].item == "ひかりのねんど" && !opp_consumed[0])
}

///|
test "item transfer MC: 先に動いた側が後から受けたこだわりスカーフは未固定の印を残さない" {
  let trick = flch_move("トリック", "エスパー", @model.Status, 0, 100, 0)
  let own = [ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [trick], "", "こだわりスカーフ")]
  let opp = [ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [trick], "", "")]
  let own_consumed = [false]
  let opp_consumed = [false]
  let turn_void = [false, false]
  item_transfer_mc_after_hit(
    trick, true, true, own.copy(), own, own_consumed, 0, 200, own[0].ability,
    opp.copy(), opp, opp_consumed, 0, 200, true, turn_void,
  )
  assert_true(opp[0].item == "こだわりスカーフ")
  assert_true(turn_void[1])
  assert_true(!turn_void[0])
}

///|
test "item transfer MC: 移しの着弾判定は どろぼう が HP の減りを、トリック が免疫・まもる・みがわりの無いことを見る" {
  let thief = flch_move("どろぼう", "あく", @model.Physical, 40, 100, 0)
  let trick = flch_move("トリック", "エスパー", @model.Status, 0, 100, 0)
  assert_true(item_transfer_mc_landed(thief, 200, 150, false))
  assert_true(!item_transfer_mc_landed(thief, 200, 200, false))
  assert_true(item_transfer_mc_landed(trick, 200, 200, false))
  assert_true(!item_transfer_mc_landed(trick, 200, 200, true))
}

///|
test "item transfer MC: トリックは身代わりの相手で止まり、すりぬけの使用者は通す" {
  let trick = flch_move("トリック", "エスパー", @model.Status, 0, 100, 0)
  let user = ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [trick], "", "")
  let foe = ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [trick], "", "")
  let ranks = [0, 0, 0, 0, 0]
  let (_, _, _, blocked) = team_perform_attack(
    user, foe, 200, trick, seeded_rng(1UL), ranks, ranks, def_sub_io=[50],
  )
  assert_true(blocked)
  let slipper = { ..user, ability: "すりぬけ" }
  let (_, _, _, through) = team_perform_attack(
    slipper, foe, 200, trick, seeded_rng(1UL), ranks, ranks, def_sub_io=[50],
  )
  assert_true(!through)
}

///|
test "item transfer MC: 相手のねんちゃくはトリックを止め、持ち主自身のねんちゃくは止めない" {
  let trick = flch_move("トリック", "エスパー", @model.Status, 0, 100, 0)
  let user = ko_cmb(flch_pokemon("me", "ノーマル", 200, 120), [trick], "", "ひかりのねんど")
  let sticky_foe = ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [trick], "ねんちゃく", "")
  let own_base = [user]
  let own_team = [user]
  let own_consumed = [false]
  let foe_base = [sticky_foe]
  let foe_team = [sticky_foe]
  let opp_consumed = [false]
  let turn_void = [false, false]
  item_transfer_mc_after_hit(
    trick, true, true, own_base, own_team, own_consumed, 0, 200, user.ability,
    foe_base, foe_team, opp_consumed, 0, 200, false, turn_void,
  )
  assert_true(!own_consumed[0] && own_team[0].item == "ひかりのねんど")
  assert_true(foe_team[0].item == "")
  let own_sticky = { ..user, ability: "ねんちゃく" }
  let empty_foe = ko_cmb(flch_pokemon("foe", "ノーマル", 200, 60), [trick], "", "")
  let own_base2 = [own_sticky]
  let own_team2 = [own_sticky]
  let own_consumed2 = [false]
  let foe_base2 = [empty_foe]
  let foe_team2 = [empty_foe]
  let opp_consumed2 = [false]
  item_transfer_mc_after_hit(
    trick, true, true, own_base2, own_team2, own_consumed2, 0, 200, own_sticky.ability,
    foe_base2, foe_team2, opp_consumed2, 0, 200, false, turn_void,
  )
  assert_true(foe_team2[0].item == "ひかりのねんど" && own_consumed2[0])
}

///|
test "item transfer MC: 受け手と同じ種族のメガストーンは奪えない" {
  let thief_pokemon = { ..flch_pokemon("me", "ノーマル", 200, 120), global_no: "0006" }
  let thief_move = flch_move("どろぼう", "あく", @model.Physical, 40, 100, 0)
  let thief = ko_cmb(thief_pokemon, [thief_move], "", "")
  let holder_pokemon = { ..flch_pokemon("foe", "ノーマル", 200, 60), global_no: "0003" }
  let holder = ko_cmb(holder_pokemon, [thief_move], "", "リザードナイトＸ")
  let own_base = [thief]
  let own_team = [thief]
  let own_consumed = [false]
  let foe_base = [holder]
  let foe_team = [holder]
  let opp_consumed = [false]
  let turn_void = [false, false]
  item_transfer_mc_after_hit(
    thief_move, true, true, own_base, own_team, own_consumed, 0, 200, thief.ability,
    foe_base, foe_team, opp_consumed, 0, 200, false, turn_void,
  )
  assert_true(foe_team[0].item == "リザードナイトＸ" && !opp_consumed[0])
  assert_true(!own_consumed[0] && own_team[0].item == "")
}
