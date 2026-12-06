///|
fn crit_pokemon(
  name : String,
  type1 : String,
  type2 : String,
  hp : Int,
  atk : Int,
  def_ : Int,
  spa : Int,
  spd : Int,
  spe : Int,
) -> @model.Pokemon {
  {
    global_no: "0000",
    name_ja: name,
    name_en: name,
    type1,
    type2,
    hp,
    atk,
    def_,
    spa,
    spd,
    spe,
    bst: hp + atk + def_ + spa + spd + spe,
    ability1: "",
    ability2: "",
    dream_ability: "",
    weight: 0.0,
    forms: [],
  }
}

///|
fn crit_move(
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
fn crit_mk(
  pokemon : @model.Pokemon,
  moves : Array[@model.Move],
  ability? : String = "",
  item? : String = "",
) -> Combatant {
  {
    pokemon,
    moves,
    ability,
    item,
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
/// 急所の混合（`compute_damage_variants` の `crit_key`）。ダメージエンジンの
/// 16 ロール表をそのまま使い、期待値が「急所表と通常表の確率混合」になることと、
/// 急所時にランク・壁が外れることを確かめる。
fn crit_fixture_atk() -> Combatant {
  crit_mk(
    crit_pokemon("クリッター", "ノーマル", "", 150, 130, 80, 90, 80, 110),
    [crit_move("たいあたり", "ノーマル", @model.Physical, 80)],
    ability="",
  )
}

///|
fn crit_fixture_dfn() -> Combatant {
  crit_mk(
    crit_pokemon("ターゲット", "ノーマル", "", 200, 90, 110, 80, 120, 70),
    [crit_move("たいあたり", "ノーマル", @model.Physical, 80)],
  )
}

///|
fn crit_mean(
  mv : @model.Move,
  atk_rank : Int,
  def_rank : Int,
  crit_key : Int,
  atk_burn : Bool,
  wall : @model.Wall,
) -> Int {
  compute_mean_damage(
    crit_fixture_atk(),
    crit_fixture_dfn(),
    mv,
    atk_rank,
    def_rank,
    atk_burn~,
    wall~,
    crit_key~,
  )
}

///|
test "crit damage: NONE gives the legacy mean (no critical table is used)" {
  let mv = crit_move("たいあたり", "ノーマル", @model.Physical, 80)
  let legacy = compute_mean_damage(crit_fixture_atk(), crit_fixture_dfn(), mv, 0, 0)
  let none = crit_mean(mv, 0, 0, CRIT_KEY_NONE, false, @model.Wall::NoWall)
  assert_eq(none, legacy)
}

///|
test "crit damage: key 3 (rate 1) equals the engine's critical=true table" {
  let mv = crit_move("たいあたり", "ノーマル", @model.Physical, 80)
  let r_c = @damage.calc_damage({
    ..build_input_with_ranks(crit_fixture_atk(), crit_fixture_dfn(), mv, 0, 0),
    critical: true,
  })
  let expected = weighted_mean_floor(outcomes_from_calc_result(r_c, mv.category, false))
  assert_eq(crit_mean(mv, 0, 0, CRIT_KEY_ALWAYS, false, @model.Wall::NoWall), expected)
  // 急所は通常より大きい (1.5 倍)。
  let plain = crit_mean(mv, 0, 0, CRIT_KEY_NONE, false, @model.Wall::NoWall)
  assert_true(expected > plain)
}

///|
test "crit damage: key 0 mixes the two tables with rate 1/24 (per-variant, within 1 of the exact mix)" {
  let mv = crit_move("たいあたり", "ノーマル", @model.Physical, 80)
  let normal = crit_mean(mv, 0, 0, CRIT_KEY_NONE, false, @model.Wall::NoWall).to_double()
  let crit = crit_mean(mv, 0, 0, CRIT_KEY_ALWAYS, false, @model.Wall::NoWall).to_double()
  let mixed = crit_mean(mv, 0, 0, 0, false, @model.Wall::NoWall).to_double()
  let want = (23.0 / 24.0) * normal + (1.0 / 24.0) * crit
  assert_true((mixed - want).abs() <= 1.0)
  assert_true(mixed > normal)
  assert_true(mixed < crit)
}

///|
test "crit damage: the crit mixture is monotone in the crit key (stage 0 < 1 < 2 < 3)" {
  let mv = crit_move("たいあたり", "ノーマル", @model.Physical, 80)
  let m0 = crit_mean(mv, 0, 0, 0, false, @model.Wall::NoWall)
  let m1 = crit_mean(mv, 0, 0, 1, false, @model.Wall::NoWall)
  let m2 = crit_mean(mv, 0, 0, 2, false, @model.Wall::NoWall)
  let m3 = crit_mean(mv, 0, 0, CRIT_KEY_ALWAYS, false, @model.Wall::NoWall)
  assert_true(m0 < m1)
  assert_true(m1 < m2)
  assert_true(m2 < m3)
}

///|
test "crit damage: a critical hit ignores the attacker's negative attack stage" {
  let mv = crit_move("たいあたり", "ノーマル", @model.Physical, 80)
  let neg_crit = crit_mean(mv, -2, 0, CRIT_KEY_ALWAYS, false, @model.Wall::NoWall)
  let zero_crit = crit_mean(mv, 0, 0, CRIT_KEY_ALWAYS, false, @model.Wall::NoWall)
  assert_eq(neg_crit, zero_crit)
  // 通常時は下降が効く。
  let neg_plain = crit_mean(mv, -2, 0, CRIT_KEY_NONE, false, @model.Wall::NoWall)
  let zero_plain = crit_mean(mv, 0, 0, CRIT_KEY_NONE, false, @model.Wall::NoWall)
  assert_true(neg_plain < zero_plain)
}

///|
test "crit damage: a critical hit ignores the defender's positive defence stage" {
  let mv = crit_move("たいあたり", "ノーマル", @model.Physical, 80)
  let pos_crit = crit_mean(mv, 0, 2, CRIT_KEY_ALWAYS, false, @model.Wall::NoWall)
  let zero_crit = crit_mean(mv, 0, 0, CRIT_KEY_ALWAYS, false, @model.Wall::NoWall)
  assert_eq(pos_crit, zero_crit)
  let pos_plain = crit_mean(mv, 0, 2, CRIT_KEY_NONE, false, @model.Wall::NoWall)
  let zero_plain = crit_mean(mv, 0, 0, CRIT_KEY_NONE, false, @model.Wall::NoWall)
  assert_true(pos_plain < zero_plain)
}

///|
test "crit damage: a critical hit ignores Reflect; the non-crit hit does not" {
  let mv = crit_move("たいあたり", "ノーマル", @model.Physical, 80)
  let walled_crit = crit_mean(mv, 0, 0, CRIT_KEY_ALWAYS, false, @model.Wall::Reflect)
  let open_crit = crit_mean(mv, 0, 0, CRIT_KEY_ALWAYS, false, @model.Wall::NoWall)
  assert_eq(walled_crit, open_crit)
  let walled_plain = crit_mean(mv, 0, 0, CRIT_KEY_NONE, false, @model.Wall::Reflect)
  let open_plain = crit_mean(mv, 0, 0, CRIT_KEY_NONE, false, @model.Wall::NoWall)
  assert_true(walled_plain < open_plain)
}

///|
test "crit damage: burn halves the crit mixture for physical moves only" {
  let phys = crit_move("たいあたり", "ノーマル", @model.Physical, 80)
  let spec = crit_move("ねっとう", "ほのお", @model.Special, 80)
  let burned = crit_mean(phys, 0, 0, CRIT_KEY_ALWAYS, true, @model.Wall::NoWall)
  let open = crit_mean(phys, 0, 0, CRIT_KEY_ALWAYS, false, @model.Wall::NoWall)
  assert_eq(burned, open / 2)
  let spec_burn = crit_mean(spec, 0, 0, CRIT_KEY_ALWAYS, true, @model.Wall::NoWall)
  let spec_open = crit_mean(spec, 0, 0, CRIT_KEY_ALWAYS, false, @model.Wall::NoWall)
  assert_eq(spec_burn, spec_open)
}

///|
test "crit damage: multi-hit variants keep their hit count and probability" {
  let mv = crit_move("トリプルアクセル", "こおり", @model.Physical, 20)
  let normal = compute_damage_variants(
    crit_fixture_atk(), crit_fixture_dfn(), mv, 0, 0,
  )
  let mixed = compute_damage_variants(
    crit_fixture_atk(), crit_fixture_dfn(), mv, 0, 0, crit_key=0,
  )
  assert_eq(mixed.length(), normal.length())
  for i = 0; i < normal.length(); i = i + 1 {
    assert_eq(mixed[i].hits_count, normal[i].hits_count)
    assert_eq(mixed[i].probability, normal[i].probability)
    assert_true(mixed[i].mean_damage >= normal[i].mean_damage)
  }
}

///|
test "crit damage: attack_crit_key reads the attacker's ability, item, boost and the defender's armour and poison" {
  let mv = crit_move("たいあたり", "ノーマル", @model.Physical, 80)
  crit_override(Some(true))
  let atk = crit_mk(
    crit_pokemon("クリッター", "ノーマル", "", 150, 130, 80, 90, 80, 110),
    [mv],
    ability="きょううん",
    item="ピントレンズ",
  )
  let dfn = crit_fixture_dfn()
  // 通常の攻撃: 1 (きょううん) + 1 (ピントレンズ) = 2
  assert_eq(attack_crit_key(atk, dfn, false, false, mv, 0, false), 2)
  // きあいだめ 2 を足すと 4 → 3 に丸まる
  assert_eq(attack_crit_key(atk, dfn, false, false, mv, 2, false), CRIT_KEY_ALWAYS)
  // 変化技は急所なし
  let st = crit_move("まもる", "ノーマル", @model.Status, 0)
  assert_eq(attack_crit_key(atk, dfn, false, false, st, 2, false), CRIT_KEY_NONE)
  // 防御側の特性がカブトアーマーなら防がれる
  let armoured = crit_mk(
    crit_pokemon("ヨロイ", "ノーマル", "", 200, 90, 110, 80, 120, 70),
    [mv],
    ability="カブトアーマー",
  )
  assert_eq(attack_crit_key(atk, armoured, false, false, mv, 2, false), CRIT_KEY_NONE)
  // ひとでなし (毒相手は 3)
  let merciless = crit_mk(
    crit_pokemon("ヒトデナシ", "どく", "", 150, 130, 80, 90, 80, 110),
    [mv],
    ability="ひとでなし",
  )
  assert_eq(attack_crit_key(merciless, dfn, false, false, mv, 0, true), CRIT_KEY_ALWAYS)
  assert_eq(attack_crit_key(merciless, dfn, false, false, mv, 0, false), 0)
  crit_override(None)
}

///|
test "crit damage: PKDX_NO_CRIT=1 makes attack_crit_key NONE for every input" {
  let mv = crit_move("やまあらし", "かくとう", @model.Physical, 60)
  crit_override(Some(false))
  let atk = crit_mk(
    crit_pokemon("クリッター", "ノーマル", "", 150, 130, 80, 90, 80, 110),
    [mv],
    ability="きょううん",
    item="ピントレンズ",
  )
  assert_eq(attack_crit_key(atk, crit_fixture_dfn(), false, false, mv, 2, true), CRIT_KEY_NONE)
  crit_override(None)
}
