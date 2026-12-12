///|
/// 行動順の素早さは Lv50 の実数値 (`actual_stats` の S、無ければ種族値と
/// `stat_points` / `nature` から計算、どちらも無ければ無振り・無補正)。
/// 種族値で比べると、ランクが付いたときや S に振った体で順番が逆になる。

///|
fn tos_mon(
  name : String,
  type1 : String,
  spe : Int,
  moves : Array[@model.Move],
) -> Combatant {
  {
    pokemon: {
      global_no: "0000",
      name_ja: name,
      name_en: name,
      type1,
      type2: "",
      hp: 100,
      atk: 100,
      def_: 100,
      spa: 100,
      spd: 100,
      spe,
      bst: 500 + spe,
      ability1: "",
      ability2: "",
      dream_ability: "",
      weight: 50.0,
      forms: [],
    },
    moves,
    ability: "",
    item: "",
    tera_type: "",
    stat_system: @model.Champions,
    mega_form: None,
    nature: None,
    stat_points: None,
    actual_stats: None,
    ivs: None,
    gender: Gender::Unknown,
  }
}

///|
/// 最大 HP を `hp`、S を `spe` (0 は指定なし) に固定する。A〜D は 0 (既定)。
fn tos_stats(c : Combatant, hp : Int, spe : Int) -> Combatant {
  { ..c, actual_stats: Some([hp, 0, 0, 0, 0, spe]) }
}

///|
fn tos_charge() -> @model.Move {
  mk_move(
    "ニトロチャージ",
    "ほのお",
    @model.Physical,
    50,
    stat_effects=[@model.StatEffect::{ stat: 4, delta: 1, target: 0 }],
  )
}

///|
fn tos_tackle() -> @model.Move {
  mk_move("たいあたり", "ノーマル", @model.Physical, 40)
}

///|
fn tos_slam() -> @model.Move {
  mk_move("すてみタックル", "ノーマル", @model.Physical, 120)
}

///|
/// 1 体ずつ。互いの技で 2 発ひんし (最大 HP = 平均ダメージの 1.5 倍)。
/// 先手は 1 ターン目に相手 (種族値 110) が取る。2 ターン目は使用者 (種族値
/// `my_spe`) が素早さ +1 で、+1 の行動順だけが勝敗を決める。
fn tos_rank_duel(my_spe : Int) -> (Array[Combatant], Array[Combatant]) {
  let charge = tos_charge()
  let tackle = tos_tackle()
  let me = tos_mon("チャージ", "ほのお", my_spe, [charge])
  let opp = tos_mon("タックル", "ノーマル", 110, [tackle])
  let to_opp = compute_mean_damage(me, opp, charge, 0, 0)
  let to_me = compute_mean_damage(opp, me, tackle, 0, 0)
  (
    [tos_stats(me, to_me * 3 / 2, 0)],
    [tos_stats(opp, to_opp * 3 / 2, 0)],
  )
}

///|
/// 1 体ずつ。互いの技で 1 発ひんし。1 ターン目の先手が勝つ。
/// 使用者は種族値 `my_spe` で、`my_s` > 0 なら `actual_stats` の S にする。
fn tos_speed_race(
  my_spe : Int,
  my_s : Int,
) -> (Array[Combatant], Array[Combatant]) {
  let slam = tos_slam()
  let me = tos_mon("ようき", "ノーマル", my_spe, [slam])
  let opp = tos_mon("むふり", "ノーマル", 110, [slam])
  let to_opp = compute_mean_damage(me, opp, slam, 0, 0)
  let to_me = compute_mean_damage(opp, me, slam, 0, 0)
  ([tos_stats(me, to_me / 2, my_s)], [tos_stats(opp, to_opp / 2, 0)])
}

///|
fn tos_dp(my : Array[Combatant], opp : Array[Combatant]) -> Double {
  switching_game_winrate(my, opp, 3)
}

///|
fn tos_mc(my : Array[Combatant], opp : Array[Combatant]) -> Double {
  team_monte_carlo_value(my, opp, 16, 11UL, turn_limit=3)
}

///|
/// 種族値 70 は +1 で 105 < 110 だが、Lv50 (SP0) は 90 → 135 > 130。
/// 種族値 80 は種族値でも Lv50 でも +1 で先手 (対照)。
test "turn order: rank +1 uses the Lv50 speed in singles DP and MC" {
  crit_override(Some(false))
  let (my70, opp70) = tos_rank_duel(70)
  let (my80, opp80) = tos_rank_duel(80)
  assert_eq(tos_dp(my80, opp80), 1.0)
  assert_eq(tos_dp(my70, opp70), 1.0)
  assert_eq(tos_mc(my80, opp80), 1.0)
  assert_eq(tos_mc(my70, opp70), 1.0)
  crit_override(None)
}

///|
/// 種族値 100 で S 167 (ようき SP32) は、種族値 110 の無振り (130) より速い。
/// 種族値の比較 (100 < 110) では後手だった。種族値 115 の無振り (135) が対照。
test "turn order: actual_stats speed decides singles DP and MC" {
  crit_override(Some(false))
  let (fast, opp) = tos_speed_race(100, 167)
  let (control, opp_c) = tos_speed_race(115, 0)
  let (slow, opp_s) = tos_speed_race(100, 0)
  assert_eq(tos_dp(control, opp_c), 1.0)
  assert_eq(tos_dp(fast, opp), 1.0)
  assert_eq(tos_dp(slow, opp_s), -1.0)
  assert_eq(tos_mc(control, opp_c), 1.0)
  assert_eq(tos_mc(fast, opp), 1.0)
  assert_eq(tos_mc(slow, opp_s), -1.0)
  crit_override(None)
}

///|
/// `actual_stats` が無くても `stat_points` と `nature` から S を計算する。
test "turn order: stat_points and nature give the Lv50 speed" {
  crit_override(Some(false))
  let (bare, opp) = tos_speed_race(100, 0)
  let jolly = {
    ..bare[0],
    nature: @model.nature_from_ja("ようき"),
    stat_points: Some([0, 0, 0, 0, 0, 32]),
  }
  assert_eq(tos_dp([jolly], opp), 1.0)
  assert_eq(tos_mc([jolly], opp), 1.0)
  let sp_only = { ..bare[0], stat_points: Some([0, 0, 0, 0, 0, 32]) }
  assert_eq(tos_dp([sp_only], opp), 1.0)
  let brave = { ..bare[0], nature: @model.nature_from_ja("ゆうかん") }
  assert_eq(tos_dp([brave], opp), -1.0)
  crit_override(None)
}

///|
fn tos_double_teams(
  me : Combatant,
  opp : Combatant,
) -> (Array[Combatant], Array[Combatant]) {
  let pad = dt_status("Pad", 10, 300)
  ([me, pad, pad, pad], [opp, pad, pad, pad])
}

///|
fn tos_double_race(
  my_spe : Int,
  my_s : Int,
) -> (Array[Combatant], Array[Combatant]) {
  let slam = tos_slam()
  let me = tos_mon("ようき", "ノーマル", my_spe, [slam])
  let opp = tos_mon("むふり", "ノーマル", 110, [slam])
  let to_opp = double_move_mean(me, opp, slam)
  let to_me = double_move_mean(opp, me, slam)
  tos_double_teams(
    tos_stats(me, to_me / 2, my_s),
    tos_stats(opp, to_opp / 2, 0),
  )
}

///|
fn tos_double_turn(
  my : Array[Combatant],
  opp : Array[Combatant],
  my_spe_rank : Int,
) -> (Array[Int], Array[Int]) {
  let targets = [[0], [7], [7], [7]]
  let state = fresh_field(my, opp)
  write_ranks(state, slot_index(@doubles.MyLeft), [0, 0, 0, 0, my_spe_rank])
  let (_, field) = resolve_opening_turn(
    new_double_eval(),
    state,
    my,
    opp,
    targets,
    targets,
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    None,
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    None,
  )
  (copy_hp_row(field.my_hp), copy_hp_row(field.opp_hp))
}

///|
test "turn order: doubles use the Lv50 speed for actual_stats and ranks" {
  crit_override(Some(false))
  let (fast, opp) = tos_double_race(100, 167)
  let (my_hp, opp_hp) = tos_double_turn(fast, opp, 0)
  assert_eq(opp_hp[0], 0)
  assert_eq(my_hp[0], combatant_max_hp(fast[0]))
  let (slow, opp_s) = tos_double_race(100, 0)
  let (slow_hp, _) = tos_double_turn(slow, opp_s, 0)
  assert_eq(slow_hp[0], 0)
  let (rank70, opp70) = tos_double_race(70, 0)
  let (r_my, r_opp) = tos_double_turn(rank70, opp70, 1)
  assert_eq(r_opp[0], 0)
  assert_eq(r_my[0], combatant_max_hp(rank70[0]))
  let (r0_my, _) = tos_double_turn(rank70, opp70, 0)
  assert_eq(r0_my[0], 0)
  let t = [[0], [7], [7], [7]]
  let (control, opp_c) = tos_double_race(115, 0)
  let config = NashSolverConfig::default()
  let v_fast = double_dp_cell(new_double_eval(), fast, opp, t, t, config, 1)
  let v_control = double_dp_cell(
    new_double_eval(),
    control,
    opp_c,
    t,
    t,
    config,
    1,
  )
  let v_slow = double_dp_cell(new_double_eval(), slow, opp_s, t, t, config, 1)
  assert_eq(v_fast, v_control)
  assert_true(v_fast > v_slow)
  crit_override(None)
}

///|
/// カウンター系の後手確率も同じ素早さ。片方だけ `actual_stats` がある体で、
/// 実数値と種族値を比べていた (115 > 110 で先手扱い)。無振りの 130 より遅い。
test "turn order: reflect slow probability compares Lv50 speeds" {
  let burst = mk_move("メタルバースト", "はがね", @model.Physical, 0)
  let hit = tos_tackle()
  let user = tos_stats(tos_mon("バースト", "はがね", 100, [burst]), 175, 115)
  let foe = tos_mon("むふり", "ノーマル", 110, [hit])
  assert_eq(compute_p_slow(@damage.MetalBurst, hit, user, foe), 1.0)
  let quick = tos_stats(user, 175, 131)
  assert_eq(compute_p_slow(@damage.MetalBurst, hit, quick, foe), 0.0)
  let tie = tos_stats(user, 175, 130)
  assert_eq(compute_p_slow(@damage.MetalBurst, hit, tie, foe), 0.5)
}

///|
test "combatant_speed: actual_stats S, then stat_points and nature, then no investment" {
  let bare = tos_mon("むふり", "ノーマル", 100, [tos_tackle()])
  let jolly = @model.nature_from_ja("ようき")
  let brave = @model.nature_from_ja("ゆうかん")
  assert_eq(combatant_speed(bare), 120)
  assert_eq(combatant_speed(bare), @damage.calc_def_stat_champions(100))
  assert_eq(combatant_speed(tos_stats(bare, 175, 167)), 167)
  assert_eq(combatant_speed(tos_stats(bare, 175, 0)), 120)
  let sp32 = { ..bare, stat_points: Some([0, 0, 0, 0, 0, 32]) }
  assert_eq(combatant_speed(sp32), 152)
  assert_eq(combatant_speed({ ..sp32, nature: jolly }), 167)
  assert_eq(combatant_speed({ ..bare, nature: jolly }), 132)
  assert_eq(combatant_speed({ ..bare, nature: brave }), 108)
  let std = { ..bare, stat_system: @model.Standard }
  assert_eq(combatant_speed(std), 120)
  assert_eq(combatant_speed(std), @damage.calc_def_stat(100))
  let std_max = {
    ..std,
    nature: jolly,
    stat_points: Some([0, 0, 0, 0, 0, 252]),
  }
  assert_eq(
    combatant_speed(std_max),
    @damage.calc_other_full(100, 31, 252, 11, 10),
  )
  let std_trick = {
    ..std,
    nature: brave,
    ivs: Some([31, 31, 31, 31, 31, 0]),
  }
  assert_eq(
    combatant_speed(std_trick),
    @damage.calc_other_full(100, 0, 0, 9, 10),
  )
  assert_eq(combatant_speed(tos_mon("空き", "ノーマル", 0, [])), 0)
}

///|
fn tos_lopunny() -> Combatant {
  let mega : @model.MegaForm = {
    atk: 136,
    def_: 94,
    spa: 54,
    spd: 96,
    spe: 135,
    type1: "ノーマル",
    type2: "かくとう",
    ability: "きもったま",
    name_ja: "メガミミロップ",
  }
  {
    ..tos_mon("ミミロップ", "ノーマル", 105, [tos_tackle()]),
    mega_form: Some(mega),
  }
}

///|
/// メガ後はメガの種族値 (135) に同じ振り。`stat_points` と `nature` があれば
/// 再計算、無ければ pre-mega の S から振りを戻してメガの種族値へ移す。
test "combatant_speed: mega uses the mega base speed with the same investment" {
  let base = tos_lopunny()
  let jolly = @model.nature_from_ja("ようき")
  let brave = @model.nature_from_ja("ゆうかん")
  let full = {
    ..base,
    nature: jolly,
    stat_points: Some([0, 32, 0, 0, 2, 32]),
    actual_stats: Some([140, 167, 104, 74, 118, 172]),
  }
  let stats_only = { ..full, nature: None, stat_points: None }
  let nature_only = { ..full, stat_points: None }
  let neutral = { ..stats_only, actual_stats: Some([140, 0, 0, 0, 0, 140]) }
  let slow = { ..stats_only, actual_stats: Some([140, 0, 0, 0, 0, 112]) }
  let brave_slow = { ..slow, nature: brave }
  let cases = [
    (base, 125, 155),
    ({ ..base, nature: jolly }, 137, 170),
    (full, 172, 205),
    (stats_only, 172, 205),
    (nature_only, 172, 205),
    (neutral, 140, 170),
    (slow, 112, 139),
    (brave_slow, 112, 139),
  ]
  for case in cases {
    let (c, pre, post) = case
    assert_eq(combatant_speed(c), pre)
    assert_eq(combatant_speed(effective_combatant(c, true)), post)
    assert_eq(combatant_speed(mc_flatten_mega(c)), post)
  }
  let std = {
    ..base,
    stat_system: @model.Standard,
    nature: brave,
    stat_points: Some([0, 0, 0, 0, 0, 0]),
    ivs: Some([31, 31, 31, 31, 31, 0]),
  }
  assert_eq(
    combatant_speed(effective_combatant(std, true)),
    @damage.calc_other_full(135, 0, 0, 9, 10),
  )
  let mv = tos_tackle()
  let ranks = [0, 0, 0, 0, 0]
  let foe = tos_stats(tos_mon("はやい", "ノーマル", 110, [mv]), 175, 200)
  assert_true(
    move_turn_sign(
      stats_only, ranks, mv, true, false, 140, foe, ranks, mv, false, false, 175,
    ) >
    0,
  )
  assert_true(
    move_turn_sign(
      stats_only, ranks, mv, false, false, 140, foe, ranks, mv, false, false, 175,
    ) <
    0,
  )
}

///|
/// ほろびのうたの終了順とトレースの登場順も同じ素早さ。
test "turn order: perish end-of-turn and trace entry order read combatant_speed" {
  let c = tos_stats(tos_mon("ようき", "ノーマル", 100, [tos_tackle()]), 175, 167)
  let ranks = [0, 0, 0, 0, 1]
  assert_eq(perish_speed(c, false, [0, 0, 0, 0, 0], false, false), 167)
  assert_eq(perish_speed(c, false, ranks, true, false), 167 * 3 / 2 / 2)
  assert_eq(entry_speed_of([c], 0, [false], ranks, [@model.None]), 167 * 3 / 2)
  let bare = tos_mon("むふり", "ノーマル", 70, [tos_tackle()])
  assert_eq(entry_speed_of([bare], 0, [false], ranks, [@model.None]), 135)
}

///|
/// 種族値でも Lv50 でも順番が同じ入力は修正前と同じ値 (修正前に取った値)。
test "turn order: inputs whose order agrees keep pre-fix values" {
  let (my, opp) = hpp_singles()
  assert_eq(hpp_dp(my, opp), -0.18650863978732832)
  assert_eq(hpp_mc(my, opp), -0.014059765824126606)
  let (dmy, dopp) = hpp_doubles()
  assert_eq(hpp_double(dmy, dopp), 0.03126976710753304)
  assert_eq(
    hpp_select_value(hpp_select_json(false, false)),
    -0.021642220304860516,
  )
  crit_override(Some(false))
  let (control, opp_c) = tos_double_race(115, 0)
  let t = [[0], [7], [7], [7]]
  assert_eq(
    double_dp_cell(
      new_double_eval(),
      control,
      opp_c,
      t,
      t,
      NashSolverConfig::default(),
      1,
    ),
    0.05166666666666664,
  )
  crit_override(None)
}
