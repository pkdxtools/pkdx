///|
fn dself_gap(a : Double, b : Double) -> Double {
  (a - b).abs()
}

///|
test "recoil uses the shared trunc formula on hp actually lost" {
  let mv = mk_move(
    "もろはのずつき",
    "ノーマル",
    @model.Physical,
    120,
    recoil_num=1,
    recoil_den=2,
  )
  let user = dst_mon("User", "ノーマル", 200, 180, 100, 40, 90, 180, mv)
  let ally = dst_mon("Ally", "ノーマル", 200, 40, 90, 40, 90, 20, dst_splash())
  let foe = dst_mon("Foe", "ノーマル", 5, 40, 80, 40, 80, 10, dst_splash())
  let other = dst_mon("Other", "ゴースト", 200, 40, 90, 40, 90, 9, dst_splash())
  let dead = dst_dead()
  let my = [user, ally, dead, dead]
  let opp = [foe, other, dead, dead]
  let targets = [[0], [7], [7], [7]]
  let dmg = double_move_mean(user, foe, mv)
  assert_true(dmg >= 5)
  let (_, my_hp, opp_hp) = scripted_value_and_hp(
    new_double_eval(),
    my,
    opp,
    targets,
    targets,
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
  )
  // 実ダメージ 5、1/2 は切り捨て 2。四捨五入なら 3。
  assert_true(opp_hp[0] == 0)
  assert_true(my_hp[0] == 198)
  assert_true(opp_hp[1] == 200)
}

///|
test "spread recoil applies once to the sum, not once per target" {
  let mv = mk_move(
    "なみのり",
    "みず",
    @model.Special,
    90,
    recoil_num=1,
    recoil_den=2,
  )
  let user = dst_mon("User", "みず", 200, 40, 80, 160, 80, 180, mv)
  let ally = dst_mon("Ally", "ノーマル", 200, 40, 90, 40, 90, 20, dst_splash())
  let foe = dst_mon("Foe", "ノーマル", 1, 40, 80, 40, 80, 10, dst_splash())
  let foe2 = dst_mon("Foe2", "ノーマル", 1, 40, 80, 40, 80, 9, dst_splash())
  let dead = dst_dead()
  let my = [user, ally, dead, dead]
  let opp = [foe, foe2, dead, dead]
  let mine = [[5], [7], [7], [7]]
  let theirs = [[7], [7], [7], [7]]
  let d1 = double_move_mean(user, foe, mv)
  let d2 = double_move_mean(user, foe2, mv)
  assert_true(d1 >= 1 && d2 >= 1)
  let (_, my_hp, opp_hp) = scripted_value_and_hp(
    new_double_eval(),
    my,
    opp,
    mine,
    theirs,
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
  )
  // 各 1。合計 2 の 1/2 は 1。対象ごとに最小 1 だと 2。
  assert_true(opp_hp[0] == 0 && opp_hp[1] == 0)
  assert_true(my_hp[0] == 199)
  assert_true(my_hp[1] == 200)
}

///|
test "rock head and magic guard skip percent recoil" {
  let mv = mk_move(
    "ブレイブバード",
    "ひこう",
    @model.Physical,
    120,
    recoil_num=1,
    recoil_den=3,
  )
  let foe = dst_mon("Foe", "ノーマル", 80, 40, 80, 40, 80, 10, dst_splash())
  let ally = dst_mon("Ally", "ノーマル", 180, 40, 90, 40, 90, 20, dst_splash())
  let other = dst_dead()
  let plain = dst_mon("User", "ひこう", 180, 170, 90, 40, 90, 160, mv)
  let rock = dst_mon(
    "User", "ひこう", 180, 170, 90, 40, 90, 160, mv, ability="いしあたま",
  )
  let magic = dst_mon(
    "User", "ひこう", 180, 170, 90, 40, 90, 160, mv, ability="マジックガード",
  )
  let cache = new_double_eval()
  let targets = [[0], [7], [7], [7]]
  let run = fn(lead : Combatant) -> (Array[Int], Array[Int]) {
    let (_, my_hp, opp_hp) = scripted_value_and_hp(
      cache,
      [lead, ally, other, other],
      [foe, other, other, other],
      targets,
      targets,
      Some(@doubles.Use(0)),
      Some(@doubles.Use(0)),
      Some(@doubles.Use(0)),
      Some(@doubles.Use(0)),
    )
    (my_hp, opp_hp)
  }
  let (plain_hp, plain_opp) = run(plain)
  let (rock_hp, rock_opp) = run(rock)
  let (magic_hp, _) = run(magic)
  assert_true(plain_opp[0] < 80 && rock_opp[0] == plain_opp[0])
  assert_true(plain_hp[0] < 180)
  assert_true(rock_hp[0] == 180 && magic_hp[0] == 180)
}

///|
test "immune hits do not recoil, and self-ko still faints" {
  let recoil = mk_move(
    "すてみタックル",
    "ノーマル",
    @model.Physical,
    120,
    recoil_num=1,
    recoil_den=4,
  )
  let boom = mk_move(
    "じばく",
    "ノーマル",
    @model.Physical,
    200,
    self_ko=true,
  )
  let ghost = dst_mon("Ghost", "ゴースト", 160, 40, 80, 40, 80, 10, dst_splash())
  let ally = dst_mon("Ally", "ノーマル", 220, 40, 90, 40, 90, 20, dst_splash())
  let dead = dst_dead()
  let targets = [[0], [7], [7], [7]]
  let cache = new_double_eval()
  let user = dst_mon("User", "ノーマル", 180, 170, 90, 40, 90, 150, recoil)
  let (_, my_hp, opp_hp) = scripted_value_and_hp(
    cache,
    [user, ally, dead, dead],
    [ghost, dead, dead, dead],
    targets,
    targets,
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
  )
  assert_true(my_hp[0] == 180 && opp_hp[0] == 160)
  let bomber = dst_mon("Boom", "ノーマル", 180, 170, 90, 40, 90, 150, boom)
  let (_, boom_hp, boom_opp) = scripted_value_and_hp(
    cache,
    [bomber, ally, dead, dead],
    [ghost, dead, dead, dead],
    targets,
    targets,
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
  )
  assert_true(boom_hp[0] == 0 && boom_opp[0] == 160 && boom_hp[1] == 220)
}

///|
test "explosion hits the ally and damp blocks the whole move" {
  crit_override(Some(false))
  let boom = mk_move("だいばくはつ", "ノーマル", @model.Physical, 250, self_ko=true)
  let user = dst_mon("User", "ノーマル", 200, 180, 90, 40, 90, 180, boom)
  let ally = dst_mon("Ally", "ノーマル", 300, 40, 90, 40, 90, 20, dst_splash())
  let damp = dst_mon(
    "Damp", "みず", 300, 40, 90, 40, 90, 20, dst_splash(), ability="しめりけ",
  )
  let foe = dst_mon("Foe", "ノーマル", 300, 40, 80, 40, 80, 10, dst_splash())
  let foe2 = dst_mon("Foe2", "ノーマル", 300, 40, 80, 40, 80, 9, dst_splash())
  let dead = dst_dead()
  let mine = [[4], [7], [7], [7]]
  let theirs = [[7], [7], [7], [7]]
  let cache = new_double_eval()
  let (_, my_hp, opp_hp) = scripted_value_and_hp(
    cache,
    [user, ally, dead, dead],
    [foe, foe2, dead, dead],
    mine,
    theirs,
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
  )
  let ally_hit = double_move_mean(user, ally, boom)
  assert_true(ally_hit > 0)
  assert_true(my_hp[0] == 0)
  assert_true(my_hp[1] == 300 - ally_hit)
  assert_true(opp_hp[0] < 300 && opp_hp[1] < 300)
  let (_, damp_hp, damp_opp) = scripted_value_and_hp(
    cache,
    [user, damp, dead, dead],
    [foe, foe2, dead, dead],
    mine,
    theirs,
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
  )
  assert_true(damp_hp[0] == 200 && damp_hp[1] == 300)
  assert_true(damp_opp[0] == 300 && damp_opp[1] == 300)
  crit_override(None)
}

///|
/// 変化技の自滅 (おきみやげ: 使用者が ひんし) は しめりけ が居ても止まらない。Showdown の しめりけ は
/// 攻撃技の自爆 id (explosion / mindblown / mistyexplosion / selfdestruct) だけを拒否するため。
/// 攻撃技の じばく / だいばくはつ は上のテストどおり止まる。
test "memento-style self-KO status move is not stopped by damp; the user faints" {
  let memento = mk_move(
    "おきみやげ",
    "あく",
    @model.Status,
    0,
    accuracy=100,
    stat_effects=[
      @model.StatEffect::{ stat: 0, delta: -2, target: 1 },
      @model.StatEffect::{ stat: 2, delta: -2, target: 1 },
    ],
    self_ko=true,
  )
  let user = dst_mon("User", "あく", 200, 180, 90, 40, 90, 180, memento)
  let damp = dst_mon(
    "Damp", "みず", 300, 40, 90, 40, 90, 20, dst_splash(), ability="しめりけ",
  )
  let foe = dst_mon("Foe", "ノーマル", 300, 40, 80, 40, 80, 10, dst_splash())
  let foe2 = dst_mon("Foe2", "ノーマル", 300, 40, 80, 40, 80, 9, dst_splash())
  let dead = dst_dead()
  let mine = [[0], [7], [7], [7]]
  let theirs = [[7], [7], [7], [7]]
  let cache = new_double_eval()
  let (_, my_hp, opp_hp) = scripted_value_and_hp(
    cache,
    [user, damp, dead, dead],
    [foe, foe2, dead, dead],
    mine,
    theirs,
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
  )
  assert_true(my_hp[0] == 0)
  assert_true(my_hp[1] == 300)
  assert_true(opp_hp[0] == 300 && opp_hp[1] == 300)
}

///|
test "liquid ooze reverses one target, and spread drain is per target" {
  let drain = mk_move(
    "ギガドレイン",
    "くさ",
    @model.Special,
    75,
    healing=Some(@model.Drain(1, 2)),
  )
  let user = dst_mon("User", "くさ", 220, 40, 90, 170, 90, 180, drain)
  let ally = dst_mon("Ally", "ノーマル", 200, 40, 90, 40, 90, 20, dst_splash())
  let ooze = dst_mon(
    "Ooze", "みず", 160, 40, 80, 40, 80, 10, dst_splash(), ability="ヘドロえき",
  )
  let dead = dst_dead()
  let targets = [[0], [7], [7], [7]]
  let cache = new_double_eval()
  let lost = double_move_mean(user, ooze, drain)
  assert_true(lost > 0)
  let (_, my_hp, opp_hp) = scripted_value_and_hp(
    cache,
    [user, ally, dead, dead],
    [ooze, dead, dead, dead],
    targets,
    targets,
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
  )
  let dealt = if lost > 160 { 160 } else { lost }
  let raw_dealt = dealt * 1 / 2
  let ooze_dmg = if raw_dealt < 1 { 1 } else { raw_dealt }
  assert_true(opp_hp[0] == 160 - dealt)
  assert_true(my_hp[0] == 220 - ooze_dmg)
  let tiny = dst_mon(
    "Tiny", "みず", 1, 40, 40, 40, 40, 8, dst_splash(), ability="ヘドロえき",
  )
  let tiny2 = dst_mon(
    "Tiny2", "みず", 1, 40, 40, 40, 40, 7, dst_splash(), ability="ヘドロえき",
  )
  let spread = [[5], [7], [7], [7]]
  let still = [[7], [7], [7], [7]]
  assert_true(double_move_mean(user, tiny, drain) >= 1)
  let (_, spread_hp, spread_opp) = scripted_value_and_hp(
    cache,
    [user, ally, dead, dead],
    [tiny, tiny2, dead, dead],
    spread,
    still,
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
  )
  // 各 1 ダメージの 1/2 は最小 1。対象ごとなので 2。合計してからなら 1。
  assert_true(spread_opp[0] == 0 && spread_opp[1] == 0)
  assert_true(spread_hp[0] == 218)
}

///|
test "recover and rest apply after a faster hit, weather heal stays at one half" {
  crit_override(Some(false))
  let recover = mk_move(
    "じこさいせい",
    "ノーマル",
    @model.Status,
    0,
    healing=Some(@model.FixedFraction(1, 2)),
  )
  let rest = mk_move("ねむる", "エスパー", @model.Status, 0, healing=Some(@model.Rest))
  let sun = mk_move(
    "あさのひざし",
    "ノーマル",
    @model.Status,
    0,
    healing=Some(@model.WeatherDependent(1, 2, 2, 3, 1, 4)),
  )
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let foe = dst_mon("Foe", "ノーマル", 240, 160, 90, 40, 90, 150, hit)
  let ally = dst_mon("Ally", "ノーマル", 200, 40, 90, 40, 90, 20, dst_splash())
  let dead = dst_dead()
  let quiet = dst_mon("Quiet", "ノーマル", 240, 40, 90, 40, 90, 10, dst_splash())
  let cache = new_double_eval()
  let opp_t = [[0], [7], [7], [7]]
  let mine = [[7], [7], [7], [7]]
  let healer = dst_mon("Heal", "ノーマル", 300, 40, 70, 40, 70, 40, recover)
  let dmg = double_move_mean(foe, healer, hit)
  assert_true(dmg > 0 && dmg < 300)
  let (_, healed, _) = scripted_value_and_hp(
    cache,
    [healer, ally, dead, dead],
    [foe, quiet, dead, dead],
    mine,
    opp_t,
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    Some(@doubles.Use(0)),
  )
  let remain = 300 - dmg
  let expect = {
    let sum = remain + 300 / 2
    if sum > 300 { 300 } else { sum }
  }
  assert_true(healed[0] == expect && expect > remain)
  let sleeper = dst_mon("Sleep", "ノーマル", 300, 40, 70, 40, 70, 40, rest)
  let (_, field) = scripted_turn_field(
    cache,
    [sleeper, ally, dead, dead],
    [foe, quiet, dead, dead],
    mine,
    opp_t,
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    Some(@doubles.Use(0)),
    [],
  )
  assert_true(hp_at(field, @doubles.MyLeft) == 300)
  assert_true(status_at(field, @doubles.MyLeft) == @model.RestSleep(2))
  let awake = dst_mon(
    "Awake", "ノーマル", 300, 40, 70, 40, 70, 40, rest, ability="ふみん",
  )
  let (_, awake_field) = scripted_turn_field(
    cache,
    [awake, ally, dead, dead],
    [foe, quiet, dead, dead],
    mine,
    opp_t,
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    Some(@doubles.Use(0)),
    [],
  )
  let awake_dmg = double_move_mean(foe, awake, hit)
  assert_true(hp_at(awake_field, @doubles.MyLeft) == 300 - awake_dmg)
  assert_true(status_at(awake_field, @doubles.MyLeft) == @model.None)
  let morning = dst_mon("Sun", "ノーマル", 90, 40, 180, 40, 180, 40, sun)
  let sun_dmg = double_move_mean(foe, morning, hit)
  let (_, sun_hp, _) = scripted_value_and_hp(
    cache,
    [morning, ally, dead, dead],
    [foe, quiet, dead, dead],
    mine,
    opp_t,
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    Some(@doubles.Use(0)),
  )
  let sun_remain = 90 - sun_dmg
  let half = {
    let sum = sun_remain + 90 / 2
    if sum > 90 { 90 } else { sum }
  }
  let two_thirds = {
    let sum = sun_remain + 90 * 2 / 3
    if sum > 90 { 90 } else { sum }
  }
  assert_true(sun_hp[0] == half)
  assert_true(half != two_thirds)
  crit_override(None)
}

///|
test "leftovers heals before burn slip on the double board" {
  let lead = {
    ..dst_mon("Lead", "ノーマル", 160, 40, 80, 40, 80, 50, dst_splash()),
    item: "たべのこし",
  }
  let ally = dst_dead()
  let state = fresh_field([lead, ally, ally, ally], [ally, ally, ally, ally])
  set_hp(state, @doubles.MyLeft, 155)
  set_status(state, @doubles.MyLeft, @model.Burn)
  apply_double_eot(state, [lead, ally, ally, ally], [ally, ally, ally, ally])
  // 155 + 10 で 160、やけど 10 で 150。slip が先なら 155 のまま。
  assert_true(hp_at(state, @doubles.MyLeft) == 150)
}

///|
test "leaf prune keeps low recoil and self-heal, drops the worse recoil" {
  let low = mk_move(
    "すてみタックル",
    "ノーマル",
    @model.Physical,
    80,
    recoil_num=1,
    recoil_den=4,
  )
  let high = mk_move(
    "もろはのずつき",
    "ノーマル",
    @model.Physical,
    80,
    recoil_num=1,
    recoil_den=2,
  )
  let weak = mk_move("たいあたり", "ノーマル", @model.Physical, 40)
  let heavy = mk_move(
    "ウッドハンマー",
    "くさ",
    @model.Physical,
    120,
    recoil_num=1,
    recoil_den=3,
  )
  let recover = mk_move(
    "じこさいせい",
    "ノーマル",
    @model.Status,
    0,
    healing=Some(@model.FixedFraction(1, 2)),
  )
  let mon = {
    ..dst_mon("User", "ノーマル", 180, 160, 80, 40, 80, 100, low),
    moves: [low, high],
  }
  let foe = dst_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 40, dst_splash())
  let cache = new_double_eval()
  let kept = prune_slot_actions(
    cache,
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
  let mixed = {
    ..dst_mon("Mix", "ノーマル", 180, 160, 80, 40, 80, 100, weak),
    moves: [weak, heavy, recover],
  }
  let both = prune_slot_actions(
    cache,
    mixed,
    [0, 0, 7],
    [@doubles.Use(0), @doubles.Use(1), @doubles.Use(2)],
    [foe],
    [foe],
    true,
  )
  let mut saw_weak = false
  let mut saw_heavy = false
  let mut saw_heal = false
  for action in both {
    match action {
      @doubles.Use(0) => saw_weak = true
      @doubles.Use(1) => saw_heavy = true
      @doubles.Use(2) => saw_heal = true
      _ => ()
    }
  }
  assert_true(saw_weak && saw_heavy && saw_heal)
}

///|
test "a dominated higher recoil does not change the nash value" {
  let low = mk_move(
    "ワイルドボルト",
    "でんき",
    @model.Physical,
    90,
    recoil_num=1,
    recoil_den=4,
  )
  let high = mk_move(
    "ボルテッカー",
    "でんき",
    @model.Physical,
    90,
    recoil_num=1,
    recoil_den=3,
  )
  let both = { ..dst_mon("Lead", "でんき", 210, 170, 90, 40, 90, 140, low), moves: [low, high] }
  let only_low = dst_mon("Lead", "でんき", 210, 170, 90, 40, 90, 140, low)
  let only_high = dst_mon("Lead", "でんき", 210, 170, 90, 40, 90, 140, high)
  let ally = dst_mon("Ally", "ノーマル", 180, 40, 90, 40, 90, 20, dst_splash())
  let foe = dst_mon("Foe", "みず", 500, 40, 250, 40, 250, 30, dst_splash())
  let dead = dst_dead()
  let opp = [foe, foe, foe, foe]
  let opp_t = [[7], [7], [7], [7]]
  let cache = new_double_eval()
  let config = NashSolverConfig::default()
  let v_both = double_dp_cell(
    cache, [both, ally, dead, dead], opp, [[0, 0], [7], [7], [7]], opp_t, config, 1,
  )
  let v_low = double_dp_cell(
    cache, [only_low, ally, dead, dead], opp, [[0], [7], [7], [7]], opp_t, config, 1,
  )
  let v_high = double_dp_cell(
    cache, [only_high, ally, dead, dead], opp, [[0], [7], [7], [7]], opp_t, config, 1,
  )
  assert_true(dself_gap(v_both, v_low) < 1.0e-9)
  assert_true(v_low > v_high + 1.0e-6)
}

///|
test "recover after a faster hit is worth more than passing" {
  let pass = dst_splash()
  let recover = mk_move(
    "じこさいせい",
    "ノーマル",
    @model.Status,
    0,
    healing=Some(@model.FixedFraction(1, 2)),
  )
  let foe_mv = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let healer = dst_mon("Heal", "ノーマル", 300, 40, 70, 40, 70, 40, recover)
  let passer = dst_mon("Pass", "ノーマル", 300, 40, 70, 40, 70, 40, pass)
  let ally = dst_mon("Ally", "ノーマル", 200, 40, 90, 40, 90, 20, pass)
  let foe = dst_mon("Foe", "ノーマル", 240, 160, 90, 40, 90, 150, foe_mv)
  let quiet = dst_mon("Quiet", "ノーマル", 240, 40, 90, 40, 90, 10, pass)
  let dead = dst_dead()
  let cache = new_double_eval()
  let mine = [[7], [7], [7], [7]]
  let opp_t = [[0], [7], [7], [7]]
  let (heal_v, heal_hp, _) = scripted_value_and_hp(
    cache,
    [healer, ally, dead, dead],
    [foe, quiet, dead, dead],
    mine,
    opp_t,
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    Some(@doubles.Use(0)),
  )
  let (pass_v, pass_hp, _) = scripted_value_and_hp(
    cache,
    [passer, ally, dead, dead],
    [foe, quiet, dead, dead],
    mine,
    opp_t,
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    Some(@doubles.Use(0)),
  )
  assert_true(heal_hp[0] > pass_hp[0])
  assert_true(heal_v > pass_v + 1.0e-6)
}

///|
test "rollout applies the same recoil as the exact turn" {
  let mv = mk_move(
    "フレアドライブ",
    "ほのお",
    @model.Physical,
    120,
    recoil_num=1,
    recoil_den=3,
  )
  let user = dst_mon("User", "ほのお", 210, 170, 90, 40, 90, 160, mv)
  let ally = dst_mon("Ally", "ノーマル", 180, 40, 90, 40, 90, 30, dst_splash())
  let foe = dst_mon("Foe", "くさ", 190, 40, 80, 40, 80, 20, dst_splash())
  let foe2 = dst_mon("Foe2", "くさ", 170, 40, 80, 40, 80, 10, dst_splash())
  let dead = dst_dead()
  let my = [user, ally, dead, dead]
  let opp = [foe, foe2, dead, dead]
  let mine = [[5], [7], [7], [7]]
  let theirs = [[7], [7], [7], [7]]
  let cache = new_double_eval()
  let (_, exact_hp, _) = scripted_value_and_hp(
    cache,
    my,
    opp,
    mine,
    theirs,
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
  )
  let state = fresh_field(my, opp)
  play_policy_turn(cache, state, seeded_rng(1UL), 0.0, my, opp, mine, theirs)
  assert_true(hp_at(state, @doubles.MyLeft) == exact_hp[0])
  assert_true(hp_at(state, @doubles.MyLeft) < 210)
  assert_true(hp_at(state, @doubles.FoeLeft) < 190)
  assert_true(hp_at(state, @doubles.FoeRight) < 170)
}

///|
test "self-ko sends the bench on the next exact turn" {
  let boom = mk_move("じばく", "ノーマル", @model.Physical, 20, self_ko=true)
  let user = dst_mon("User", "ノーマル", 160, 80, 90, 40, 90, 100, boom)
  let ally = dst_mon("Ally", "ノーマル", 200, 40, 90, 40, 90, 40, dst_splash())
  let surf = mk_move("なみのり", "みず", @model.Special, 90)
  let strong = dst_mon("Bench", "みず", 180, 40, 90, 180, 90, 80, surf)
  let weak = { ..strong, moves: [dst_splash()] }
  let foe = dst_mon("Foe", "ほのお", 260, 40, 90, 40, 90, 30, dst_splash())
  let foe2 = dst_mon("Foe2", "ノーマル", 260, 40, 90, 40, 90, 20, dst_splash())
  let dead = dst_dead()
  let cache = new_double_eval()
  let config = NashSolverConfig::default()
  let mine = [[4], [7], [0], [7]]
  let theirs = [[7], [7], [7], [7]]
  let v_strong = double_dp_cell(
    cache,
    [user, ally, strong, dead],
    [foe, foe2, dead, dead],
    mine,
    theirs,
    config,
    2,
  )
  let v_weak = double_dp_cell(
    cache,
    [user, ally, weak, dead],
    [foe, foe2, dead, dead],
    mine,
    theirs,
    config,
    2,
  )
  let v1_strong = double_dp_cell(
    cache,
    [user, ally, strong, dead],
    [foe, foe2, dead, dead],
    mine,
    theirs,
    config,
    1,
  )
  let v1_weak = double_dp_cell(
    cache,
    [user, ally, weak, dead],
    [foe, foe2, dead, dead],
    mine,
    theirs,
    config,
    1,
  )
  assert_true(dself_gap(v1_strong, v1_weak) < 1.0e-9)
  assert_true(v_strong > v_weak + 1.0e-4)
}
