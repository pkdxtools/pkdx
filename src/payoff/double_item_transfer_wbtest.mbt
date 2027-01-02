///|
fn dit_thief_move(name : String) -> @model.Move {
  mk_move(name, "あく", @model.Physical, 40)
}

///|
fn dit_trick() -> @model.Move {
  mk_move("トリック", "エスパー", @model.Status, 0)
}

///|
fn dit_swap() -> @model.Move {
  mk_move("すりかえ", "あく", @model.Status, 0)
}

///|
fn dit_splash() -> @model.Move {
  mk_move("はねる", "ノーマル", @model.Status, 0)
}

///|
fn dit_sub_move() -> @model.Move {
  mk_move("みがわり", "ノーマル", @model.Status, 0, accuracy=101)
}

///|
fn dit_bench() -> Combatant {
  dt_mon("Bench", "ノーマル", 200, 40, 80, 40, 80, 20, dit_splash())
}

///|
fn dit_user(item : String, ability : String, mv : @model.Move) -> Combatant {
  {
    ..dt_mon("User", "ノーマル", 200, 120, 80, 80, 80, 100, mv),
    item: item,
    ability: ability,
  }
}

///|
fn dit_foe(name : String, item : String, ability : String) -> Combatant {
  {
    ..dt_mon(name, "ノーマル", 200, 60, 80, 60, 80, 50, dit_splash()),
    item: item,
    ability: ability,
  }
}

///|
fn dit_species(
  name : String,
  global_no : String,
  item : String,
  mv : @model.Move,
) -> Combatant {
  let base = dit_foe(name, item, "")
  { ..base, moves: [mv], pokemon: { ..base.pokemon, global_no: global_no } }
}

///|
fn dit_side(lead : Combatant) -> Array[Combatant] {
  [lead, dit_bench(), dit_bench(), dit_bench()]
}

///|
fn dit_actor(
  is_me : Bool,
  squad : Int,
  slot : @doubles.DoubleSlot,
  chosen : @doubles.DoubleSlot,
) -> DoubleActor {
  {
    is_me: is_me,
    squad: squad,
    slot: slot,
    move_idx: 0,
    target_code: 0,
    chosen: Some(chosen),
    priority: 0,
    speed: 120,
    pivot_squad: -1,
  }
}

///|
fn dit_final(
  state : DoubleFieldHp,
  actors : Array[DoubleActor],
  my : Array[Combatant],
  opp : Array[Combatant],
) -> DoubleFieldHp {
  let got : Array[DoubleFieldHp] = []
  let finish = fn(s : DoubleFieldHp) -> Double {
    got.push(copy_field(s))
    0.0
  }
  let _ = eval_turn(new_double_eval(), state, actors, 0, [], 0, false, my, opp, finish)
  got[0]
}

///|
fn dit_item_of(
  s : DoubleFieldHp,
  is_me : Bool,
  squad : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> String {
  battle_mon(s, is_me, squad, my, opp).item
}

///|
fn dit_targets() -> Array[Array[Int]] {
  [[0], [0], [0], [0]]
}

///|
fn dit_switch_lead(
  holder : Combatant,
  lead : Combatant,
) -> Array[Combatant] {
  [lead, dit_bench(), holder, dit_bench()]
}

///|
test "ダブルどろぼう: 使用者が持ち物なしのとき受け手の持ち物を奪い、受け手は空になる" {
  crit_override(Some(false))
  let my = dit_side(dit_user("", "", dit_thief_move("どろぼう")))
  let opp = dit_side(dit_foe("Foe", "たべのこし", ""))
  let state = fresh_field(my, opp)
  let end = dit_final(state, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my, opp)
  assert_eq(dit_item_of(end, true, 0, my, opp), "たべのこし")
  assert_eq(dit_item_of(end, false, 0, my, opp), "")
  assert_true(item_used(end, false, 0))
  crit_override(None)
}

///|
test "ダブルどろぼう: 使用者が持ち物を持つときは奪わない" {
  crit_override(Some(false))
  let my = dit_side(dit_user("いのちのたま", "", dit_thief_move("どろぼう")))
  let opp = dit_side(dit_foe("Foe", "たべのこし", ""))
  let state = fresh_field(my, opp)
  let end = dit_final(state, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my, opp)
  assert_eq(dit_item_of(end, true, 0, my, opp), "いのちのたま")
  assert_eq(dit_item_of(end, false, 0, my, opp), "たべのこし")
  assert_true(!item_used(end, false, 0))
  crit_override(None)
}

///|
test "ダブルほしがる: どろぼうと同じ規則で奪う" {
  crit_override(Some(false))
  let my = dit_side(dit_user("", "", dit_thief_move("ほしがる")))
  let opp = dit_side(dit_foe("Foe", "たべのこし", ""))
  let state = fresh_field(my, opp)
  let end = dit_final(state, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my, opp)
  assert_eq(dit_item_of(end, true, 0, my, opp), "たべのこし")
  assert_eq(dit_item_of(end, false, 0, my, opp), "")
  crit_override(None)
}

///|
test "ダブルトリック: 両者の持ち物を入れ替える" {
  let my = dit_side(dit_user("いのちのたま", "", dit_trick()))
  let opp = dit_side(dit_foe("Foe", "たべのこし", ""))
  let state = fresh_field(my, opp)
  let end = dit_final(state, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my, opp)
  assert_eq(dit_item_of(end, true, 0, my, opp), "たべのこし")
  assert_eq(dit_item_of(end, false, 0, my, opp), "いのちのたま")
  assert_true(!item_used(end, true, 0) && !item_used(end, false, 0))
}

///|
test "ダブルすりかえ: 入れ替えはトリックと同じ" {
  let my = dit_side(dit_user("いのちのたま", "", dit_swap()))
  let opp = dit_side(dit_foe("Foe", "たべのこし", ""))
  let state = fresh_field(my, opp)
  let end = dit_final(state, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my, opp)
  assert_eq(dit_item_of(end, true, 0, my, opp), "たべのこし")
  assert_eq(dit_item_of(end, false, 0, my, opp), "いのちのたま")
}

///|
test "ダブルトリック: 片方だけ持つときは持つ側の持ち物を相手へ移し、空になった側は空として残る" {
  let my = dit_side(dit_user("", "", dit_trick()))
  let opp = dit_side(dit_foe("Foe", "たべのこし", ""))
  let state = fresh_field(my, opp)
  let end = dit_final(state, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my, opp)
  assert_eq(dit_item_of(end, true, 0, my, opp), "たべのこし")
  assert_eq(dit_item_of(end, false, 0, my, opp), "")
  assert_true(item_used(end, false, 0))
  let my2 = dit_side(dit_user("いのちのたま", "", dit_trick()))
  let opp2 = dit_side(dit_foe("Foe", "", ""))
  let state2 = fresh_field(my2, opp2)
  let end2 = dit_final(state2, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my2, opp2)
  assert_eq(dit_item_of(end2, true, 0, my2, opp2), "")
  assert_eq(dit_item_of(end2, false, 0, my2, opp2), "いのちのたま")
  assert_true(item_used(end2, true, 0))
}

///|
test "ダブルトリック: 両方とも持ち物が無ければ失敗し、どの持ち物の印も立たない" {
  let my = dit_side(dit_user("", "", dit_trick()))
  let opp = dit_side(dit_foe("Foe", "", ""))
  let state = fresh_field(my, opp)
  let end = dit_final(state, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my, opp)
  assert_true(!item_used(end, true, 0) && !item_used(end, false, 0))
  assert_eq(dit_item_of(end, true, 0, my, opp), "")
  assert_eq(dit_item_of(end, false, 0, my, opp), "")
}

///|
test "ダブルどろぼう: 受け手がねんちゃくなら奪わず、かたやぶりの使用者は奪う" {
  crit_override(Some(false))
  let my = dit_side(dit_user("", "", dit_thief_move("どろぼう")))
  let opp = dit_side(dit_foe("Foe", "たべのこし", "ねんちゃく"))
  let state = fresh_field(my, opp)
  let end = dit_final(state, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my, opp)
  assert_eq(dit_item_of(end, false, 0, my, opp), "たべのこし")
  assert_eq(dit_item_of(end, true, 0, my, opp), "")
  let my2 = dit_side(dit_user("", "かたやぶり", dit_thief_move("どろぼう")))
  let state2 = fresh_field(my2, opp)
  let end2 = dit_final(state2, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my2, opp)
  assert_eq(dit_item_of(end2, true, 0, my2, opp), "たべのこし")
  assert_eq(dit_item_of(end2, false, 0, my2, opp), "")
  crit_override(None)
}

///|
test "ダブルトリック: 受け手がねんちゃくなら持ち物の有無によらず失敗し、かたやぶりは通す" {
  let opp = dit_side(dit_foe("Foe", "たべのこし", "ねんちゃく"))
  let my = dit_side(dit_user("いのちのたま", "", dit_trick()))
  let state = fresh_field(my, opp)
  let end = dit_final(state, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my, opp)
  assert_eq(dit_item_of(end, true, 0, my, opp), "いのちのたま")
  assert_eq(dit_item_of(end, false, 0, my, opp), "たべのこし")
  let my2 = dit_side(dit_user("", "", dit_trick()))
  let state2 = fresh_field(my2, opp)
  let end2 = dit_final(state2, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my2, opp)
  assert_eq(dit_item_of(end2, false, 0, my2, opp), "たべのこし")
  assert_true(!item_used(end2, false, 0))
  let my3 = dit_side(dit_user("いのちのたま", "かたやぶり", dit_trick()))
  let state3 = fresh_field(my3, opp)
  let end3 = dit_final(state3, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my3, opp)
  assert_eq(dit_item_of(end3, true, 0, my3, opp), "たべのこし")
  assert_eq(dit_item_of(end3, false, 0, my3, opp), "いのちのたま")
}

///|
test "ダブルどろぼう: 持ち主自身のメガストーンは奪わず、種族の違うメガストーンは奪う" {
  crit_override(Some(false))
  let my = dit_side(dit_user("", "", dit_thief_move("どろぼう")))
  let own = dit_species("フシギバナ", "0003", "フシギバナイト", dit_splash())
  let opp = dit_side(own)
  let state = fresh_field(my, opp)
  let end = dit_final(state, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my, opp)
  assert_eq(dit_item_of(end, false, 0, my, opp), "フシギバナイト")
  assert_eq(dit_item_of(end, true, 0, my, opp), "")
  let foreign = dit_species("リザードン", "0006", "フシギバナイト", dit_splash())
  let opp2 = dit_side(foreign)
  let state2 = fresh_field(my, opp2)
  let end2 = dit_final(state2, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my, opp2)
  assert_eq(dit_item_of(end2, true, 0, my, opp2), "フシギバナイト")
  assert_eq(dit_item_of(end2, false, 0, my, opp2), "")
  crit_override(None)
}

///|
test "ダブルどろぼう: 受け手の持ち主自身のメガストーンは、使用者が同じ種族でも奪わない" {
  crit_override(Some(false))
  let my = dit_side(dit_species("フシギバナ", "0003", "", dit_thief_move("どろぼう")))
  let opp = dit_side(dit_species("フシギバナ", "0003", "フシギバナイト", dit_splash()))
  let state = fresh_field(my, opp)
  let end = dit_final(state, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my, opp)
  assert_eq(dit_item_of(end, false, 0, my, opp), "フシギバナイト")
  assert_eq(dit_item_of(end, true, 0, my, opp), "")
  crit_override(None)
}

///|
test "ダブルトリック: 使用者が自分の種族のメガストーンを持つときは失敗する" {
  let my = dit_side(dit_species("フシギバナ", "0003", "フシギバナイト", dit_trick()))
  let opp = dit_side(dit_foe("Foe", "たべのこし", ""))
  let state = fresh_field(my, opp)
  let end = dit_final(state, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my, opp)
  assert_eq(dit_item_of(end, true, 0, my, opp), "フシギバナイト")
  assert_eq(dit_item_of(end, false, 0, my, opp), "たべのこし")
}

///|
test "ダブルどろぼう: みがわりが一撃を全部吸うときは奪わない" {
  crit_override(Some(false))
  let my = dit_side(dit_user("", "", dit_thief_move("どろぼう")))
  let sub_foe = dt_mon("SubFoe", "ノーマル", 200, 60, 80, 60, 80, 50, dit_sub_move())
  let opp = [dit_foe("Foe", "たべのこし", ""), sub_foe, dit_bench(), dit_bench()]
  let state = fresh_field(my, opp)
  let idx = slot_index(@doubles.FoeLeft)
  state.sub[idx] = 200
  let end = dit_final(state, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my, opp)
  assert_eq(dit_item_of(end, false, 0, my, opp), "たべのこし")
  assert_eq(dit_item_of(end, true, 0, my, opp), "")
  assert_true(end.sub[idx] < 200)
  crit_override(None)
}

///|
test "ダブルトリック: 相手の身代わりに止められて失敗し、すりぬけの使用者は通す" {
  let sub_foe = dt_mon("SubFoe", "ノーマル", 200, 60, 80, 60, 80, 50, dit_sub_move())
  let opp = [dit_foe("Foe", "たべのこし", ""), sub_foe, dit_bench(), dit_bench()]
  let my = dit_side(dit_user("いのちのたま", "", dit_trick()))
  let state = fresh_field(my, opp)
  state.sub[slot_index(@doubles.FoeLeft)] = 50
  let end = dit_final(state, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my, opp)
  assert_eq(dit_item_of(end, true, 0, my, opp), "いのちのたま")
  assert_eq(dit_item_of(end, false, 0, my, opp), "たべのこし")
  let my2 = dit_side(dit_user("いのちのたま", "すりぬけ", dit_trick()))
  let state2 = fresh_field(my2, opp)
  state2.sub[slot_index(@doubles.FoeLeft)] = 50
  let end2 = dit_final(state2, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my2, opp)
  assert_eq(dit_item_of(end2, true, 0, my2, opp), "たべのこし")
  assert_eq(dit_item_of(end2, false, 0, my2, opp), "いのちのたま")
}

///|
test "ダブルどろぼう: まもるに止められた一撃では奪わない" {
  crit_override(Some(false))
  let my = dit_side(dit_user("", "", dit_thief_move("どろぼう")))
  let opp = dit_side(dit_foe("Foe", "たべのこし", ""))
  let state = fresh_field(my, opp)
  state.shield[slot_index(@doubles.FoeLeft)] = PROTECT_FULL
  let end = dit_final(state, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my, opp)
  assert_eq(dit_item_of(end, false, 0, my, opp), "たべのこし")
  assert_eq(dit_item_of(end, true, 0, my, opp), "")
  crit_override(None)
}

///|
test "ダブルどろぼう: 外れの枝では奪わず、命中の枝の確率だけ奪う" {
  crit_override(Some(false))
  let miss = mk_move("どろぼう", "あく", @model.Physical, 40, accuracy=50)
  let my = dit_side(dit_user("", "", miss))
  let opp = dit_side(dit_foe("Foe", "たべのこし", ""))
  let state = fresh_field(my, opp)
  let finish = fn(s : DoubleFieldHp) -> Double {
    if dit_item_of(s, true, 0, my, opp) == "たべのこし" {
      1.0
    } else {
      0.0
    }
  }
  let p = eval_turn(
    new_double_eval(),
    state,
    [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)],
    0,
    [],
    0,
    false,
    my,
    opp,
    finish,
  )
  assert_true(flch_close(p, 0.5))
  crit_override(None)
}

///|
test "ダブルどろぼう: 受け手が倒れる一撃では奪わない" {
  crit_override(Some(false))
  let my = dit_side(dit_user("", "", dit_thief_move("どろぼう")))
  let opp = dit_side(dit_foe("Foe", "たべのこし", ""))
  let state = fresh_field(my, opp)
  state.opp_hp[0] = 1
  let end = dit_final(state, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my, opp)
  assert_eq(end.opp_hp[0], 0)
  assert_eq(dit_item_of(end, true, 0, my, opp), "")
  assert_true(!item_used(end, true, 0))
  crit_override(None)
}

///|
test "ダブルどろぼう: 奪ったこだわりスカーフは次の素早さで 1.5 倍になり、渡した側は外れる" {
  crit_override(Some(false))
  let my = dit_side(dit_user("", "", dit_thief_move("どろぼう")))
  let opp = dit_side(dit_foe("Foe", "こだわりスカーフ", ""))
  let state = fresh_field(my, opp)
  let user_plain = pre_mega_speed(
    fresh_field(dit_side(dit_user("", "", dit_thief_move("どろぼう"))), dit_side(dit_foe("Foe", "", ""))),
    @doubles.MyLeft,
    dit_side(dit_user("", "", dit_thief_move("どろぼう"))),
    dit_side(dit_foe("Foe", "", "")),
  )
  let end = dit_final(state, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my, opp)
  assert_true(pre_mega_speed(end, @doubles.MyLeft, my, opp) > user_plain)
  let foe_plain = pre_mega_speed(
    fresh_field(my, dit_side(dit_foe("Foe", "", ""))),
    @doubles.FoeLeft,
    my,
    dit_side(dit_foe("Foe", "", "")),
  )
  assert_eq(pre_mega_speed(end, @doubles.FoeLeft, my, opp), foe_plain)
  crit_override(None)
}

///|
test "ダブルトリック: 交代で出て戻った squad に移した持ち物が残る" {
  let my = dit_side(dit_user("いのちのたま", "", dit_trick()))
  let opp = dit_side(dit_foe("Foe", "たべのこし", ""))
  let state = fresh_field(my, opp)
  let end = dit_final(state, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my, opp)
  set_slot_squad(end, slot_index(@doubles.MyLeft), 2)
  set_slot_squad(end, slot_index(@doubles.FoeLeft), 2)
  set_slot_squad(end, slot_index(@doubles.MyLeft), 0)
  set_slot_squad(end, slot_index(@doubles.FoeLeft), 0)
  assert_eq(dit_item_of(end, true, 0, my, opp), "たべのこし")
  assert_eq(dit_item_of(end, false, 0, my, opp), "いのちのたま")
}

///|
test "ダブルどろぼう: 受け取った持ち物を消費すると、以後どの読み手にも空として見える" {
  crit_override(Some(false))
  let my = dit_side(dit_user("", "", dit_thief_move("どろぼう")))
  let opp = dit_side(dit_foe("Foe", "オボンのみ", ""))
  let state = fresh_field(my, opp)
  let end = dit_final(state, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my, opp)
  assert_eq(dit_item_of(end, true, 0, my, opp), "オボンのみ")
  mark_item_used(end, true, 0)
  assert_eq(dit_item_of(end, true, 0, my, opp), "")
  crit_override(None)
}

///|
test "ダブルどろぼう: 交代で入った控えの持ち物を奪い、出ていった側は持ち物を残す（交代の経路）" {
  crit_override(Some(false))
  let my = dit_side(dit_user("", "", dit_thief_move("どろぼう")))
  let opp = dit_switch_lead(dit_foe("Holder", "たべのこし", ""), dit_foe("Lead", "いのちのたま", ""))
  let state = fresh_field(my, opp)
  let (_, end) = resolve_opening_turn(
    new_double_eval(), state, my, opp, dit_targets(), dit_targets(),
    Some(@doubles.UseOn(0, @doubles.FoeLeft)), None,
    Some(@doubles.BenchTo(0)), None,
  )
  assert_eq(end.pos[2], 2)
  assert_eq(dit_item_of(end, true, 0, my, opp), "たべのこし")
  assert_eq(dit_item_of(end, false, 2, my, opp), "")
  assert_eq(dit_item_of(end, false, 0, my, opp), "いのちのたま")
  crit_override(None)
}

///|
test "ダブルはたきおとす: 交代で入った控えの持ち物も剥がす（交代の経路）" {
  crit_override(Some(false))
  let knock = mk_move("はたきおとす", "あく", @model.Physical, 65)
  let my = dit_side(dit_user("", "", knock))
  let opp = dit_switch_lead(dit_foe("Holder", "たべのこし", ""), dit_foe("Lead", "いのちのたま", ""))
  let state = fresh_field(my, opp)
  let (_, end) = resolve_opening_turn(
    new_double_eval(), state, my, opp, dit_targets(), dit_targets(),
    Some(@doubles.UseOn(0, @doubles.FoeLeft)), None,
    Some(@doubles.BenchTo(0)), None,
  )
  assert_true(item_used(end, false, 2))
  assert_eq(dit_item_of(end, false, 0, my, opp), "いのちのたま")
  crit_override(None)
}

///|
test "ダブルどろぼう: 相手が眠って行動できなくても、命中した一撃は奪う（片側だけ行動）" {
  crit_override(Some(false))
  let my = dit_side(dit_user("", "", dit_thief_move("どろぼう")))
  let opp = dit_side(dit_foe("Foe", "たべのこし", ""))
  let state = fresh_field(my, opp)
  set_status(state, @doubles.FoeLeft, @model.Sleep(2))
  let end = dit_final(
    state,
    [
      dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft),
      dit_actor(false, 0, @doubles.FoeLeft, @doubles.MyLeft),
    ],
    my,
    opp,
  )
  assert_eq(dit_item_of(end, true, 0, my, opp), "たべのこし")
  assert_eq(dit_item_of(end, false, 0, my, opp), "")
  crit_override(None)
}

///|
test "ダブルどろぼう: 使用者が眠っていれば行動せず、奪わない（片側だけ行動）" {
  crit_override(Some(false))
  let my = dit_side(dit_user("", "", dit_thief_move("どろぼう")))
  let opp = dit_side(dit_foe("Foe", "たべのこし", ""))
  let state = fresh_field(my, opp)
  set_status(state, @doubles.MyLeft, @model.Sleep(2))
  let end = dit_final(state, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my, opp)
  assert_eq(dit_item_of(end, false, 0, my, opp), "たべのこし")
  assert_eq(dit_item_of(end, true, 0, my, opp), "")
  crit_override(None)
}

///|
test "ダブルどろぼう: このゆびとまれで引きつけられた slot の持ち物だけを奪う" {
  crit_override(Some(false))
  let my = dit_side(dit_user("", "", dit_thief_move("どろぼう")))
  let opp = [
    dit_foe("Lead", "たべのこし", ""),
    dit_foe("Right", "いのちのたま", ""),
    dit_bench(),
    dit_bench(),
  ]
  let state = fresh_field(my, opp)
  mark_follow(state, @doubles.FoeLeft)
  let end = dit_final(state, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeRight)], my, opp)
  assert_eq(dit_item_of(end, true, 0, my, opp), "たべのこし")
  assert_eq(dit_item_of(end, false, 1, my, opp), "いのちのたま")
  crit_override(None)
}

///|
test "ダブルどろぼう: 交代で入った相手への DP と MC の一撃は同じ持ち物と HP になる" {
  crit_override(Some(false))
  let my = dit_side(dit_user("", "", dit_thief_move("どろぼう")))
  let opp = dit_switch_lead(dit_foe("Holder", "たべのこし", ""), dit_foe("Lead", "いのちのたま", ""))
  let dp_state = fresh_field(my, opp)
  let (_, dp_end) = resolve_opening_turn(
    new_double_eval(), dp_state, my, opp, dit_targets(), dit_targets(),
    Some(@doubles.UseOn(0, @doubles.FoeLeft)), None,
    Some(@doubles.BenchTo(0)), None,
  )
  let mc_state = fresh_field(my, opp)
  apply_snapshot_switch(mc_state, false, true, Some(@doubles.BenchTo(0)), bench_squads(mc_state, false))
  resolve_actor_sampled(
    new_double_eval(),
    mc_state,
    dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft),
    seeded_rng(3UL),
    my,
    opp,
  )
  assert_eq(dit_item_of(mc_state, true, 0, my, opp), dit_item_of(dp_end, true, 0, my, opp))
  assert_eq(dit_item_of(mc_state, false, 2, my, opp), dit_item_of(dp_end, false, 2, my, opp))
  assert_eq(mc_state.opp_hp[2], dp_end.opp_hp[2])
  crit_override(None)
}

///|
test "ダブルトリック: 交代で入った相手との入れ替えは DP と MC で同じ持ち物になる" {
  let my = dit_side(dit_user("いのちのたま", "", dit_trick()))
  let opp = dit_switch_lead(dit_foe("Holder", "オボンのみ", ""), dit_foe("Lead", "たべのこし", ""))
  let dp_state = fresh_field(my, opp)
  let (_, dp_end) = resolve_opening_turn(
    new_double_eval(), dp_state, my, opp, dit_targets(), dit_targets(),
    Some(@doubles.UseOn(0, @doubles.FoeLeft)), None,
    Some(@doubles.BenchTo(0)), None,
  )
  let mc_state = fresh_field(my, opp)
  apply_snapshot_switch(mc_state, false, true, Some(@doubles.BenchTo(0)), bench_squads(mc_state, false))
  resolve_actor_sampled(
    new_double_eval(),
    mc_state,
    dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft),
    seeded_rng(5UL),
    my,
    opp,
  )
  assert_eq(dit_item_of(dp_end, true, 0, my, opp), "オボンのみ")
  assert_eq(dit_item_of(mc_state, true, 0, my, opp), "オボンのみ")
  assert_eq(dit_item_of(dp_end, false, 2, my, opp), "いのちのたま")
  assert_eq(dit_item_of(mc_state, false, 2, my, opp), "いのちのたま")
}

///|
test "ダブル移し: 移しの無い入力は持ち物の印と移しの配列を書き換えない" {
  let my = dit_side(dit_user("いのちのたま", "", dit_splash()))
  let opp = dit_side(dit_foe("Foe", "たべのこし", ""))
  let state = fresh_field(my, opp)
  assert_eq(state.item_live, 0)
  let end = dit_final(state, [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)], my, opp)
  assert_eq(dit_item_of(end, true, 0, my, opp), "いのちのたま")
  assert_eq(dit_item_of(end, false, 0, my, opp), "たべのこし")
  assert_eq(pack_moved_items(end), "")
}

///|
test "ダブル移し: トリックは はねる と同じ優先度でも刈り込みで落ちない" {
  let mon = { ..dit_user("", "", dit_splash()), moves: [dit_splash(), dit_trick()] }
  let foe = dit_foe("Foe", "たべのこし", "")
  let kept = prune_slot_actions(
    new_double_eval(),
    mon,
    [0, 0],
    [@doubles.Use(0), @doubles.Use(1)],
    [foe],
    [],
    false,
  )
  assert_eq(kept.length(), 2)
}

///|
test "ダブル移し: 同じ威力の技に支配されず、どろぼうは刈り込みで落ちない" {
  let plain = dit_thief_move("はたく")
  let mon = { ..dit_user("", "", plain), moves: [plain, dit_thief_move("どろぼう")] }
  let foe = dit_foe("Foe", "たべのこし", "")
  let kept = prune_slot_actions(
    new_double_eval(),
    mon,
    [0, 0],
    [@doubles.Use(0), @doubles.Use(1)],
    [foe],
    [],
    false,
  )
  assert_eq(kept.length(), 2)
}

///|
test "ダブル移し: 同じ威力の技に支配されず、はたきおとすは刈り込みで落ちない" {
  let knock = mk_move("はたきおとす", "あく", @model.Physical, 65)
  let plain = mk_move("はたく", "あく", @model.Physical, 65)
  let mon = { ..dit_user("", "", plain), moves: [plain, knock] }
  let foe = dit_foe("Foe", "たべのこし", "")
  let kept = prune_slot_actions(
    new_double_eval(),
    mon,
    [0, 0],
    [@doubles.Use(0), @doubles.Use(1)],
    [foe],
    [],
    false,
  )
  assert_eq(kept.length(), 2)
}

///|
test "ダブル移し: 移った持ち物が違えば DP のメモキーも違う" {
  let my = dit_side(dit_user("", "", dit_thief_move("どろぼう")))
  let opp = dit_side(dit_foe("Foe", "たべのこし", ""))
  let before = fresh_field(my, opp)
  let after = fresh_field(my, opp)
  write_held_item(after, true, 0, "たべのこし")
  assert_true(dp_key_of(before, 2) != dp_key_of(after, 2))
}

///|
test "ダブル移し: state_at は移った持ち物を引き継ぎ、交代しても squad に残る" {
  let my = dit_side(dit_user("", "", dit_thief_move("どろぼう")))
  let opp = dit_side(dit_foe("Foe", "たべのこし", ""))
  let state = fresh_field(my, opp)
  write_held_item(state, true, 0, "たべのこし")
  let next = state_at(state, [2, 1, 0, 1])
  assert_eq(dit_item_of(next, true, 0, my, opp), "たべのこし")
  assert_eq(pack_moved_items(next), pack_moved_items(state))
}

///|
test "ダブル移し: 移しの規則は単体の関数としてシングルと同じ組を返す" {
  let thief = dit_thief_move("どろぼう")
  let none = dit_user("", "", thief)
  let held = dit_user("いのちのたま", "", thief)
  let target = dit_foe("Foe", "たべのこし", "")
  assert_eq(item_transfer_outcome("どろぼう", none, target), Some(("たべのこし", "")))
  assert_eq(item_transfer_outcome("どろぼう", held, target), None)
  assert_eq(item_transfer_outcome("トリック", held, target), Some(("たべのこし", "いのちのたま")))
}

///|
test "ダブルどろぼう: 命中後交代で入ってきた控えの持ち物を、後から動く どろぼう が奪う（途中交代の経路）" {
  crit_override(Some(false))
  let pivot = mk_move("とんぼがえり", "むし", @model.Physical, 30)
  let lead = { ..dit_foe("Lead", "いのちのたま", ""), moves: [pivot] }
  let my = dit_side(dit_user("", "", dit_thief_move("どろぼう")))
  let opp = [lead, dit_bench(), dit_foe("Holder", "たべのこし", ""), dit_bench()]
  let state = fresh_field(my, opp)
  let foe_pivot : DoubleActor = {
    is_me: false,
    squad: 0,
    slot: @doubles.FoeLeft,
    move_idx: 0,
    target_code: 0,
    chosen: Some(@doubles.MyLeft),
    priority: 0,
    speed: 200,
    pivot_squad: 2,
  }
  let end = dit_final(
    state,
    [foe_pivot, dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft)],
    my,
    opp,
  )
  assert_eq(end.pos[2], 2)
  assert_eq(dit_item_of(end, true, 0, my, opp), "たべのこし")
  assert_eq(dit_item_of(end, false, 2, my, opp), "")
  assert_eq(dit_item_of(end, false, 0, my, opp), "いのちのたま")
  crit_override(None)
}

///|
test "ダブルはたきおとす: 相手が眠って行動できなくても、命中した一撃は剥がす（片側だけ行動）" {
  crit_override(Some(false))
  let knock = mk_move("はたきおとす", "あく", @model.Physical, 65)
  let my = dit_side(dit_user("", "", knock))
  let opp = dit_side(dit_foe("Foe", "たべのこし", ""))
  let state = fresh_field(my, opp)
  set_status(state, @doubles.FoeLeft, @model.Sleep(2))
  let end = dit_final(
    state,
    [
      dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft),
      dit_actor(false, 0, @doubles.FoeLeft, @doubles.MyLeft),
    ],
    my,
    opp,
  )
  assert_true(item_used(end, false, 0))
  assert_eq(dit_item_of(end, false, 0, my, opp), "")
  crit_override(None)
}

///|
test "ダブルはたきおとす: このゆびとまれで引きつけられた slot の持ち物だけを剥がす" {
  crit_override(Some(false))
  let knock = mk_move("はたきおとす", "あく", @model.Physical, 65)
  let my = dit_side(dit_user("", "", knock))
  let opp = [
    dit_foe("Lead", "たべのこし", ""),
    dit_foe("Right", "いのちのたま", ""),
    dit_bench(),
    dit_bench(),
  ]
  let state = fresh_field(my, opp)
  mark_follow(state, @doubles.FoeLeft)
  let end = dit_final(
    state,
    [dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeRight)],
    my,
    opp,
  )
  assert_true(item_used(end, false, 0))
  assert_true(!item_used(end, false, 1))
  assert_eq(dit_item_of(end, false, 1, my, opp), "いのちのたま")
  crit_override(None)
}

///|
test "ダブルはたきおとす: 交代で入った控えへの一撃は DP と MC で同じ持ち物を剥がす" {
  crit_override(Some(false))
  let knock = mk_move("はたきおとす", "あく", @model.Physical, 65)
  let my = dit_side(dit_user("", "", knock))
  let opp = dit_switch_lead(dit_foe("Holder", "たべのこし", ""), dit_foe("Lead", "いのちのたま", ""))
  let dp_state = fresh_field(my, opp)
  let (_, dp_end) = resolve_opening_turn(
    new_double_eval(), dp_state, my, opp, dit_targets(), dit_targets(),
    Some(@doubles.UseOn(0, @doubles.FoeLeft)), None,
    Some(@doubles.BenchTo(0)), None,
  )
  let mc_state = fresh_field(my, opp)
  apply_snapshot_switch(mc_state, false, true, Some(@doubles.BenchTo(0)), bench_squads(mc_state, false))
  resolve_actor_sampled(
    new_double_eval(),
    mc_state,
    dit_actor(true, 0, @doubles.MyLeft, @doubles.FoeLeft),
    seeded_rng(7UL),
    my,
    opp,
  )
  assert_true(item_used(dp_end, false, 2))
  assert_true(item_used(mc_state, false, 2))
  assert_eq(mc_state.opp_hp[2], dp_end.opp_hp[2])
  crit_override(None)
}
