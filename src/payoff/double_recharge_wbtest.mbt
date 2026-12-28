///|
fn drc_gap(a : Double, b : Double) -> Double {
  (a - b).abs()
}

///|
fn drc_hyper(acc : Int) -> @model.Move {
  mk_move("はかいこうせん", "ノーマル", @model.Special, 150, accuracy=acc, recharge=true)
}

///|
fn drc_plain(acc : Int) -> @model.Move {
  mk_move("はかいこうせん", "ノーマル", @model.Special, 150, accuracy=acc)
}

///|
fn drc_user(mv : @model.Move) -> Combatant {
  dst_mon("User", "ノーマル", 1000, 40, 80, 180, 90, 100, mv)
}

///|
fn drc_foe(name : String, type1 : String) -> Combatant {
  dst_mon(name, type1, 1000, 40, 80, 40, 80, 10, dst_splash())
}

///|
fn drc_side(lead : Combatant) -> Array[Combatant] {
  let ally = dst_mon("Ally", "ノーマル", 1000, 40, 90, 40, 90, 20, dst_splash())
  [lead, ally, dst_dead(), dst_dead()]
}

///|
fn drc_foes() -> Array[Combatant] {
  [drc_foe("Foe", "ノーマル"), dst_dead(), dst_dead(), dst_dead()]
}

///|
fn drc_mine() -> Array[Array[Int]] {
  [[0], [7], [7], [7]]
}

///|
fn drc_theirs() -> Array[Array[Int]] {
  [[7], [7], [7], [7]]
}

///|
/// 1 ターン目から `turns` ターン先までの DP 値（1 ターン目も DP 経路で読む）。
/// `double_dp_cell` の 1 ターン経路は控えの交代を生存扱いするので使わない。
fn drc_value_with(
  my : Array[Combatant],
  opp : Array[Combatant],
  my_t : Array[Array[Int]],
  opp_t : Array[Array[Int]],
  turns : Int,
) -> Double {
  double_dp_value(
    new_dp_search(),
    new_double_eval(),
    fresh_field(my, opp),
    turns,
    my,
    opp,
    my_t,
    opp_t,
    NashSolverConfig::default(),
  )
}

///|
fn drc_value(my : Array[Combatant], opp : Array[Combatant], turns : Int) -> Double {
  drc_value_with(my, opp, drc_mine(), drc_theirs(), turns)
}

///|
test "a landed recharge move leaves the attacker idle on the next turn" {
  let none1 = drc_value(drc_side(drc_user(dst_splash())), drc_foes(), 1)
  let plain1 = drc_value(drc_side(drc_user(drc_plain(100))), drc_foes(), 1)
  let plain2 = drc_value(drc_side(drc_user(drc_plain(100))), drc_foes(), 2)
  let locked2 = drc_value(drc_side(drc_user(drc_hyper(100))), drc_foes(), 2)
  assert_true(plain1 > none1 + 1.0e-6)
  assert_true(plain2 > plain1 + 1.0e-6)
  assert_true(drc_gap(locked2, plain1) < 1.0e-9)
}

///|
test "the recharge lock releases after the idle turn" {
  let plain2 = drc_value(drc_side(drc_user(drc_plain(100))), drc_foes(), 2)
  let locked3 = drc_value(drc_side(drc_user(drc_hyper(100))), drc_foes(), 3)
  assert_true(drc_gap(locked3, plain2) < 1.0e-9)
}

///|
test "a missed recharge move does not lock, a landed one does" {
  let idle2 = drc_value(drc_side(drc_user(dst_splash())), drc_foes(), 2)
  let missed2 = drc_value(drc_side(drc_user(drc_hyper(0))), drc_foes(), 2)
  let plain1 = drc_value(drc_side(drc_user(drc_plain(100))), drc_foes(), 1)
  let landed2 = drc_value(drc_side(drc_user(drc_hyper(100))), drc_foes(), 2)
  assert_true(drc_gap(missed2, idle2) < 1.0e-9)
  assert_true(drc_gap(landed2, plain1) < 1.0e-9)
}

///|
test "an immune recharge hit does not lock, a landed one does" {
  let ghosts = [drc_foe("Ghost", "ゴースト"), dst_dead(), dst_dead(), dst_dead()]
  let immune2 = drc_value(drc_side(drc_user(drc_hyper(100))), ghosts, 2)
  let idle2 = drc_value(drc_side(drc_user(dst_splash())), ghosts, 2)
  let plain1 = drc_value(drc_side(drc_user(drc_plain(100))), drc_foes(), 1)
  let landed2 = drc_value(drc_side(drc_user(drc_hyper(100))), drc_foes(), 2)
  assert_true(drc_gap(immune2, idle2) < 1.0e-9)
  assert_true(drc_gap(landed2, plain1) < 1.0e-9)
}

///|
test "a protected recharge move does not lock, a landed one does" {
  let guard_foe = dst_mon(
    "Guard", "ノーマル", 1000, 40, 80, 40, 80, 10,
    mk_move("まもる", "ノーマル", @model.Status, 0, priority=4),
  )
  let guards = [guard_foe, dst_dead(), dst_dead(), dst_dead()]
  let blocked1 = drc_value(drc_side(drc_user(drc_hyper(100))), guards, 1)
  let blocked2 = drc_value(drc_side(drc_user(drc_hyper(100))), guards, 2)
  let guarded_plain2 = drc_value(drc_side(drc_user(drc_plain(100))), guards, 2)
  let plain1 = drc_value(drc_side(drc_user(drc_plain(100))), drc_foes(), 1)
  let landed2 = drc_value(drc_side(drc_user(drc_hyper(100))), drc_foes(), 2)
  // まもりが先に成立し、1 ターン目の攻撃は値が動かない。2 ターン目は動く。
  assert_true(drc_gap(blocked1, drc_value(drc_side(drc_user(dst_splash())), guards, 1)) < 1.0e-9)
  assert_true(blocked2 > blocked1 + 1.0e-6)
  assert_true(drc_gap(blocked2, guarded_plain2) < 1.0e-9)
  assert_true(drc_gap(landed2, plain1) < 1.0e-9)
}

///|
test "a recharge move that knocks out its target still locks the attacker" {
  let two_foes = [
    dst_mon("Weak", "ノーマル", 60, 40, 80, 40, 80, 10, dst_splash()),
    drc_foe("Second", "ノーマル"),
    dst_dead(),
    dst_dead(),
  ]
  let locked2 = drc_value(drc_side(drc_user(drc_hyper(100))), two_foes, 2)
  let plain2 = drc_value(drc_side(drc_user(drc_plain(100))), two_foes, 2)
  assert_true(locked2 < plain2 - 1.0e-6)
}

///|
test "the opposing side is idle after its landed recharge move" {
  let tank = dst_mon("Tank", "ノーマル", 2000, 40, 80, 40, 80, 10, dst_splash())
  let mine = [tank, dst_dead(), dst_dead(), dst_dead()]
  let opp_locked = [drc_user(drc_hyper(100)), dst_dead(), dst_dead(), dst_dead()]
  let opp_plain = [drc_user(drc_plain(100)), dst_dead(), dst_dead(), dst_dead()]
  let my_t = [[7], [7], [7], [7]]
  let opp_t = [[0], [7], [7], [7]]
  let plain1 = drc_value_with(mine, opp_plain, my_t, opp_t, 1)
  let plain2 = drc_value_with(mine, opp_plain, my_t, opp_t, 2)
  let locked2 = drc_value_with(mine, opp_locked, my_t, opp_t, 2)
  assert_true(plain2 < plain1 - 1.0e-6)
  assert_true(drc_gap(locked2, plain1) < 1.0e-9)
}

///|
test "a rollout turn after a landed recharge move is idle, and the next one attacks" {
  crit_override(Some(false))
  let my = drc_side(drc_user(drc_hyper(100)))
  let opp = drc_foes()
  let state = fresh_field(my, opp)
  let cache = new_double_eval()
  let rng = seeded_rng(5UL)
  let hp0 = hp_at(state, @doubles.FoeLeft)
  play_policy_turn(cache, state, rng, 0.0, my, opp, drc_mine(), drc_theirs())
  let hp1 = hp_at(state, @doubles.FoeLeft)
  play_policy_turn(cache, state, rng, 0.0, my, opp, drc_mine(), drc_theirs())
  let hp2 = hp_at(state, @doubles.FoeLeft)
  play_policy_turn(cache, state, rng, 0.0, my, opp, drc_mine(), drc_theirs())
  let hp3 = hp_at(state, @doubles.FoeLeft)
  crit_override(None)
  assert_true(hp1 < hp0)
  assert_true(hp2 == hp1)
  assert_true(hp3 < hp2)
}

///|
test "each plain hit is worth the same on turn one and turn two" {
  let none1 = drc_value(drc_side(drc_user(dst_splash())), drc_foes(), 1)
  let plain1 = drc_value(drc_side(drc_user(drc_plain(100))), drc_foes(), 1)
  let plain2 = drc_value(drc_side(drc_user(drc_plain(100))), drc_foes(), 2)
  assert_true(drc_gap(plain2 - none1, 2.0 * (plain1 - none1)) < 1.0e-9)
}

///|
test "before the leaf a locking move does not prune an equal non-locking move" {
  let hyper = mk_move("はかいこうせん", "ノーマル", @model.Special, 150, recharge=true)
  let plain = mk_move("ダミー", "ノーマル", @model.Special, 150)
  let mon = {
    ..dst_mon("Lead", "ノーマル", 400, 40, 80, 180, 90, 100, hyper),
    moves: [hyper, plain],
  }
  let foe = dst_mon("Foe", "ノーマル", 400, 40, 80, 40, 80, 10, dst_splash())
  let kept = prune_slot_actions(
    new_double_eval(),
    mon,
    [0, 0],
    [@doubles.Use(0), @doubles.Use(1)],
    [foe],
    [foe],
    false,
  )
  assert_true(kept.length() == 2)
}

///|
test "before the leaf a non-locking move prunes an equal locking move" {
  let hyper = mk_move("はかいこうせん", "ノーマル", @model.Special, 150, recharge=true)
  let plain = mk_move("ダミー", "ノーマル", @model.Special, 150)
  let mon = {
    ..dst_mon("Lead", "ノーマル", 400, 40, 80, 180, 90, 100, plain),
    moves: [plain, hyper],
  }
  let foe = dst_mon("Foe", "ノーマル", 400, 40, 80, 40, 80, 10, dst_splash())
  let kept = prune_slot_actions(
    new_double_eval(),
    mon,
    [0, 0],
    [@doubles.Use(0), @doubles.Use(1)],
    [foe],
    [foe],
    false,
  )
  assert_true(kept.length() == 1)
  match kept[0] {
    @doubles.Use(0) => assert_true(true)
    _ => assert_true(false)
  }
}

///|
test "at the leaf a locking move may prune a weaker non-locking move" {
  let hyper = mk_move("はかいこうせん", "ノーマル", @model.Special, 150, recharge=true)
  let thunder = mk_move("ほうでん", "ノーマル", @model.Special, 120)
  let mon = {
    ..dst_mon("Lead", "ノーマル", 400, 40, 80, 180, 90, 100, hyper),
    moves: [hyper, thunder],
  }
  let foe = dst_mon("Foe", "ノーマル", 400, 40, 80, 40, 80, 10, dst_splash())
  let kept = prune_slot_actions(
    new_double_eval(),
    mon,
    [0, 0],
    [@doubles.Use(0), @doubles.Use(1)],
    [foe],
    [foe],
    true,
  )
  assert_true(kept.length() == 1)
  match kept[0] {
    @doubles.Use(0) => assert_true(true)
    _ => assert_true(false)
  }
}
