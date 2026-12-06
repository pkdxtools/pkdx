///|
/// 急所の DP / MC parity（1v1、単一技。方策の選択差が入らない形）。
/// つじぎり（急所ランク +1）+ きょううん（+1）の攻撃は急所ランク 2（率 1/2）、同じ威力の
/// たいあたり（ランク 0、率 1/24）との差が、急所の期待値の差になる。DP は急所をヒットごとの
/// 平均混合で扱い、MC は攻撃ごとに急所を 1 回抽選する。HP 1000 で KO 閾値を跨がせない
/// （既存の parity と同じ方針）。

///|
fn crp_move(
  name : String,
  type_ : String,
  category : @model.MoveCategory,
  power : Int,
) -> @model.Move {
  {
    name,
    type_,
    category,
    power,
    accuracy: 100,
    pp: 10,
    learn_method: "",
    priority: 0,
    stat_effects: [],
    status_effect: None,
    recoil_num: 0,
    recoil_den: 1,
    self_ko: false,
    recharge: false,
    healing: None,
    weather_set: None,
    field_set: None,
    flinch_chance: 0,
    confusion_chance: 0,
  }
}

///|
fn crp_cmb(
  name : String,
  hp : Int,
  spe : Int,
  moves : Array[@model.Move],
  ability : String,
) -> Combatant {
  {
    pokemon: {
      global_no: "0000",
      name_ja: name,
      name_en: name,
      type1: "ノーマル",
      type2: "",
      hp,
      atk: 100,
      def_: 100,
      spa: 100,
      spd: 100,
      spe,
      bst: hp + 400 + spe,
      ability1: "",
      ability2: "",
      dream_ability: "",
      weight: 50.0,
      forms: [],
    },
    moves,
    ability,
    item: "",
    tera_type: "",
    stat_system: @model.Standard,
    mega_form: None,
    nature: None,
    stat_points: None,
    actual_stats: None,
    ivs: None,
    gender: Gender::Unknown,
  }
}

///|
test "crit DP/MC parity: つじぎり + きょううん (rank 2) vs たいあたり (rank 0), 1v1" {
  crit_override(Some(true))
  let slash = crp_move("つじぎり", "ノーマル", @model.Physical, 70)
  let tackle = crp_move("たいあたり", "ノーマル", @model.Physical, 70)
  let target = [crp_cmb("target", 1000, 60, [tackle], "")]
  let crit_user = [crp_cmb("slash", 1000, 120, [slash], "きょううん")]
  let plain_user = [crp_cmb("tackle", 1000, 120, [tackle], "")]
  let dp_crit = switching_game_winrate(crit_user, target, 4)
  let dp_plain = switching_game_winrate(plain_user, target, 4)
  let mc_crit = team_monte_carlo_value(crit_user, target, 8192, 20261201UL, turn_limit=4)
  let mc_plain = team_monte_carlo_value(plain_user, target, 8192, 20261201UL, turn_limit=4)
  // 感度ガード: 急所率の差が勝率に効いている。
  assert_true((dp_crit - dp_plain).abs() > 0.005)
  assert_true((dp_crit - mc_crit).abs() < 0.02)
  assert_true((dp_plain - mc_plain).abs() < 0.02)
  // PKDX_NO_CRIT=1 では急所を混ぜない: 両者の差はつじぎり / きょううん の急所だけなので消える。
  crit_override(Some(false))
  let off_crit = switching_game_winrate(crit_user, target, 4)
  let off_plain = switching_game_winrate(plain_user, target, 4)
  assert_true((off_crit - off_plain).abs() < 1.0e-9)
  crit_override(None)
}
