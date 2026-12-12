///|
/// フィクスチャの数字を最大 HP にする `actual_stats`。H だけ固定し、他は 0
/// (ダメージ計算の override なし = 既定)。0 以下は最初からひんしの体。
fn pool_hp_stats(hp : Int) -> Array[Int]? {
  if hp > 0 {
    Some([hp, 0, 0, 0, 0, 0])
  } else {
    None
  }
}

///|
/// `pokemon.hp` の数字をそのまま最大 HP (HP プール) にしたフィクスチャ。
fn with_pool_hp(c : Combatant) -> Combatant {
  { ..c, actual_stats: pool_hp_stats(c.pokemon.hp) }
}

///|
fn hpp_mon(
  name : String,
  type1 : String,
  base : Array[Int],
  mv : @model.Move,
) -> Combatant {
  {
    pokemon: {
      global_no: "0000",
      name_ja: name,
      name_en: name,
      type1,
      type2: "",
      hp: base[0],
      atk: base[1],
      def_: base[2],
      spa: base[3],
      spd: base[4],
      spe: base[5],
      bst: base[0] + base[1] + base[2] + base[3] + base[4] + base[5],
      ability1: "",
      ability2: "",
      dream_ability: "",
      weight: 100.0,
      forms: [],
    },
    moves: [mv],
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
/// 物理技だけの入力で、ダメージ計算の既定と同じ実数値を `actual_stats` に置き、
/// `hp` にも Lv50 の HP を入れた同じポケモン。
fn hpp_lv50(c : Combatant) -> Combatant {
  let p = c.pokemon
  let h = @damage.calc_def_stat_champions(p.hp, is_hp=true)
  let stats = [
    h,
    @damage.calc_stat_champions(p.atk),
    @damage.calc_def_stat_champions(p.def_),
    @damage.calc_stat_champions(p.spa),
    @damage.calc_def_stat_champions(p.spd),
    @damage.calc_stat_champions(p.spe),
  ]
  { ..c, pokemon: { ..p, hp: h }, actual_stats: Some(stats) }
}

///|
/// `hpp_lv50` と同じ実数値で、HP だけ種族値。修正前のプールと同じ大きさ。
fn hpp_base_pool(c : Combatant) -> Combatant {
  let lv50 = hpp_lv50(c)
  let stats = match lv50.actual_stats {
    Some(a) => a.copy()
    None => []
  }
  stats[0] = c.pokemon.hp
  { ..c, actual_stats: Some(stats) }
}

///|
fn hpp_singles() -> (Array[Combatant], Array[Combatant]) {
  let quake = mk_move("じしん", "じめん", @model.Physical, 100)
  let head = mk_move("アイアンヘッド", "はがね", @model.Physical, 80)
  let my = [
    hpp_mon("カバルドン", "じめん", [108, 112, 118, 68, 72, 47], quake),
    hpp_mon("ハガネール", "はがね", [75, 85, 200, 55, 65, 30], head),
  ]
  let opp = [
    hpp_mon("ドリュウズ", "じめん", [110, 135, 60, 50, 65, 88], quake),
    hpp_mon("メタグロス", "はがね", [80, 135, 130, 95, 90, 70], head),
  ]
  (my, opp)
}

///|
fn hpp_doubles() -> (Array[Combatant], Array[Combatant]) {
  let quake = mk_move("じしん", "じめん", @model.Physical, 100)
  let tackle = mk_move("のしかかり", "ノーマル", @model.Physical, 85)
  let my = [
    hpp_mon("カバルドン", "じめん", [108, 112, 118, 68, 72, 47], quake),
    hpp_mon("カビゴン", "ノーマル", [160, 110, 65, 65, 110, 30], tackle),
    hpp_mon("ハガネール", "はがね", [75, 85, 200, 55, 65, 30], quake),
    hpp_mon("ケンタロス", "ノーマル", [75, 100, 95, 40, 70, 110], tackle),
  ]
  let opp = [
    hpp_mon("ドリュウズ", "じめん", [110, 135, 60, 50, 65, 88], quake),
    hpp_mon("ポリゴン2", "ノーマル", [85, 80, 90, 105, 95, 60], tackle),
    hpp_mon("ドサイドン", "じめん", [115, 140, 130, 55, 55, 40], quake),
    hpp_mon("ハピナス", "ノーマル", [255, 10, 10, 75, 135, 55], tackle),
  ]
  (my, opp)
}

///|
fn hpp_select_teams() -> (Array[Combatant], Array[Combatant]) {
  let quake = mk_move("じしん", "じめん", @model.Physical, 100)
  let head = mk_move("アイアンヘッド", "はがね", @model.Physical, 80)
  let slam = mk_move("のしかかり", "ノーマル", @model.Physical, 85)
  let crunch = mk_move("かみくだく", "あく", @model.Physical, 80)
  let team = [
    hpp_mon("カバルドン", "じめん", [108, 112, 118, 68, 72, 47], quake),
    hpp_mon("ドリュウズ", "じめん", [110, 135, 60, 50, 65, 88], quake),
    hpp_mon("ハガネール", "はがね", [75, 85, 200, 55, 65, 30], head),
    hpp_mon("メタグロス", "はがね", [80, 135, 130, 95, 90, 70], head),
    hpp_mon("カビゴン", "ノーマル", [160, 110, 65, 65, 110, 30], slam),
    hpp_mon("ケンタロス", "ノーマル", [75, 100, 95, 40, 70, 110], slam),
  ]
  let opp = [
    hpp_mon("ドサイドン", "じめん", [115, 140, 130, 55, 55, 40], quake),
    hpp_mon("ハピナス", "ノーマル", [255, 10, 10, 75, 135, 55], slam),
    hpp_mon("ポリゴン2", "ノーマル", [85, 80, 90, 105, 95, 60], slam),
    hpp_mon("ガブリアス", "ドラゴン", [108, 130, 95, 80, 85, 102], quake),
    hpp_mon("ブラッキー", "あく", [95, 65, 110, 60, 130, 65], crunch),
    hpp_mon("ナットレイ", "はがね", [74, 94, 131, 54, 116, 20], head),
  ]
  (team, opp)
}

///|
/// `pkdx select` の入力。`hp_lv50` は `hp` を Lv50 の HP にする。
/// `with_actual` は `hpp_lv50` と同じ実数値を `actual_stats` に置く
/// (team-builder の `base_stats` + `actual_stats` と同じ形)。
fn hpp_select_json(hp_lv50 : Bool, with_actual : Bool) -> String {
  let mk = fn(prefix : String, team : Array[Combatant]) -> String {
    let mut s = "["
    for i in 0..<team.length() {
      let c = team[i]
      let p = c.pokemon
      let lv = hpp_lv50(c)
      if i > 0 {
        s = s + ","
      }
      let h = if hp_lv50 { lv.pokemon.hp } else { p.hp }
      s = s +
        "{\"name\":\"" +
        prefix +
        p.name_ja +
        "\",\"type1\":\"" +
        p.type1 +
        "\",\"type2\":\"\",\"hp\":" +
        h.to_string() +
        ",\"atk\":" +
        p.atk.to_string() +
        ",\"def\":" +
        p.def_.to_string() +
        ",\"spa\":" +
        p.spa.to_string() +
        ",\"spd\":" +
        p.spd.to_string() +
        ",\"spe\":" +
        p.spe.to_string()
      match (with_actual, lv.actual_stats) {
        (true, Some(a)) =>
          s = s +
            ",\"actual_stats\":{\"h\":" +
            a[0].to_string() +
            ",\"a\":" +
            a[1].to_string() +
            ",\"b\":" +
            a[2].to_string() +
            ",\"c\":" +
            a[3].to_string() +
            ",\"d\":" +
            a[4].to_string() +
            ",\"s\":" +
            a[5].to_string() +
            "}"
        _ => ()
      }
      let mv = c.moves[0]
      s = s +
        ",\"ability\":\"\",\"item\":\"\",\"tera\":\"\",\"moves\":[{\"name\":\"" +
        mv.name +
        "\",\"type\":\"" +
        mv.type_ +
        "\",\"category\":\"物理\",\"power\":" +
        mv.power.to_string() +
        "}]}"
    }
    s + "]"
  }
  let (team, opp) = hpp_select_teams()
  "{\"team\":" +
  mk("T", team) +
  ",\"opponent\":" +
  mk("O", opp) +
  ",\"format\":\"single\",\"stat_system\":\"champions\"" +
  ",\"team_payoff_model\":\"switching_game:1\"}"
}

///|
fn hpp_select_value(input : String) -> Double raise {
  let out = run_select(input)
  match @json.parse(out) {
    Object(m) =>
      match m.get("value") {
        Some(Number(v, ..)) => v
        _ => fail("value missing")
      }
    _ => fail("select output must be an object")
  }
}

///|
test "combatant_max_hp: Lv50 HP with the damage engine's defender default" {
  let quake = mk_move("じしん", "じめん", @model.Physical, 100)
  let hippo = hpp_mon("カバルドン", "じめん", [108, 112, 118, 68, 72, 47], quake)
  assert_eq(combatant_max_hp(hippo), 183)
  assert_eq(
    combatant_max_hp(hippo),
    @damage.calc_def_stat_champions(108, is_hp=true),
  )
  let std = { ..hippo, stat_system: @model.Standard }
  assert_eq(combatant_max_hp(std), @damage.calc_def_stat(108, is_hp=true))
  let given = { ..hippo, actual_stats: Some([215, 132, 170, 88, 92, 67]) }
  assert_eq(combatant_max_hp(given), 215)
  let attacker = hpp_mon("ドリュウズ", "じめん", [110, 135, 60, 50, 65, 88], quake)
  for dfn in [hippo, given] {
    let r = @damage.calc_damage(
      build_input_with_ranks(attacker, dfn, quake, 0, 0),
    )
    assert_eq(r.defender_hp, combatant_max_hp(dfn))
  }
  let std_atk = { ..attacker, stat_system: @model.Standard }
  let r = @damage.calc_damage(build_input_with_ranks(std_atk, std, quake, 0, 0))
  assert_eq(r.defender_hp, combatant_max_hp(std))
}

///|
/// メガシンカは HP を変えない。メガ後の戦闘値 (DP の `effective_combatant`、
/// MC の書き戻し) でも最大 HP は同じ。
test "combatant_max_hp: unchanged by mega evolution" {
  let mega : @model.MegaForm = {
    atk: 150,
    def_: 140,
    spa: 85,
    spd: 115,
    spe: 110,
    type1: "はがね",
    type2: "エスパー",
    ability: "かたいツメ",
    name_ja: "メガメタグロス",
  }
  let head = mk_move("アイアンヘッド", "はがね", @model.Physical, 80)
  let base = {
    ..hpp_mon("メタグロス", "はがね", [80, 135, 130, 95, 90, 70], head),
    mega_form: Some(mega),
  }
  let with_sp = {
    ..base,
    nature: Some(@model.nature_from_ja("いじっぱり").unwrap()),
    stat_points: Some([32, 32, 0, 0, 2, 0]),
  }
  let with_all = { ..with_sp, actual_stats: Some([187, 205, 150, 103, 112, 90]) }
  let stats_only = { ..base, actual_stats: Some([187, 205, 150, 103, 112, 90]) }
  let expected = [155, 155, 187, 187]
  let cases = [base, with_sp, with_all, stats_only]
  for i in 0..<cases.length() {
    let c = cases[i]
    assert_eq(combatant_max_hp(c), expected[i])
    assert_eq(combatant_max_hp(effective_combatant(c, true)), expected[i])
    assert_eq(combatant_max_hp(mc_flatten_mega(c)), expected[i])
  }
  match effective_combatant(stats_only, true).actual_stats {
    Some(a) => assert_eq(a, [187, 0, 0, 0, 0, 130])
    None => fail("post-mega view must keep the HP override")
  }
}

///|
fn hpp_dp(my : Array[Combatant], opp : Array[Combatant]) -> Double {
  switching_game_winrate(my, opp, 3)
}

///|
fn hpp_mc(my : Array[Combatant], opp : Array[Combatant]) -> Double {
  team_monte_carlo_value(my, opp, 64, 7UL, turn_limit=3)
}

///|
fn hpp_double(
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Double raise NashCliError {
  let t = [[0], [0], [0], [0]]
  double_dp_cell(new_double_eval(), my, opp, t, t, NashSolverConfig::default(), 1)
}

///|
/// 種族値だけの入力は、同じポケモンに Lv50 の実数値を与えた入力と同じ値になる。
/// 修正前はプールが種族値の HP (カバルドン 108) で、Lv50 の 183 と割れていた。
/// `base_stats` + `actual_stats` の入力も、修正前は種族値の HP をプールにしていた。
test "hp pool: base-stat input matches the same team given Lv50 stats" {
  let (my, opp) = hpp_singles()
  let my50 = my.map(hpp_lv50)
  let opp50 = opp.map(hpp_lv50)
  let dp = hpp_dp(my, opp)
  assert_eq(dp, hpp_dp(my50, opp50))
  assert_true(
    (dp - hpp_dp(my.map(hpp_base_pool), opp.map(hpp_base_pool))).abs() > 0.1,
  )
  assert_eq(hpp_mc(my, opp), hpp_mc(my50, opp50))
  let (dmy, dopp) = hpp_doubles()
  assert_eq(
    hpp_double(dmy, dopp),
    hpp_double(dmy.map(hpp_lv50), dopp.map(hpp_lv50)),
  )
  let select = hpp_select_value(hpp_select_json(false, false))
  assert_eq(select, hpp_select_value(hpp_select_json(true, true)))
  assert_eq(select, hpp_select_value(hpp_select_json(false, true)))
}

///|
/// `hp` と `actual_stats` の H が同じ入力は修正前と同じ値（修正前に取った値）。
test "hp pool: inputs whose hp equals actual_stats keep pre-fix values" {
  let (my, opp) = hpp_singles()
  let my50 = my.map(hpp_lv50)
  let opp50 = opp.map(hpp_lv50)
  assert_eq(hpp_dp(my50, opp50), -0.18650863978732832)
  assert_eq(hpp_mc(my50, opp50), -0.014059765824126606)
  let (dmy, dopp) = hpp_doubles()
  assert_eq(
    hpp_double(dmy.map(hpp_lv50), dopp.map(hpp_lv50)),
    0.03126976710753304,
  )
  assert_eq(
    hpp_select_value(hpp_select_json(true, true)),
    -0.021642220304860516,
  )
}
