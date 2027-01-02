///|
/// Tests for status-aware damage and speed helpers introduced in Task 4.

///|
/// Whitebox-local `mk_move` helper. The payoff-package blackbox helper in
/// `test_helpers_test.mbt` is not visible to `_wbtest.mbt` files (different
/// test target), so this file keeps its own builder. Keeping the single
/// `@model.Move` literal here means future field additions touch exactly one
/// place for this file.
fn mk_move(
  name : String,
  type_ : String,
  category : @model.MoveCategory,
  power : Int,
  priority? : Int = 0,
  stat_effects? : Array[@model.StatEffect] = [],
  status_effect? : (@model.StatusKind, Int)? = None,
  accuracy? : Int = 100,
  recoil_num? : Int = 0,
  recoil_den? : Int = 1,
  self_ko? : Bool = false,
  recharge? : Bool = false,
  healing? : @model.HealingEffect? = None,
  weather_set? : @model.Weather? = None,
  field_set? : @model.Field? = None,
) -> @model.Move {
  {
    name,
    type_,
    category,
    power,
    accuracy,
    pp: 10,
    learn_method: "",
    priority,
    stat_effects,
    status_effect,
    recoil_num,
    recoil_den,
    self_ko,
    recharge,
    healing,
    weather_set,
    field_set,
    flinch_chance: 0,
    confusion_chance: 0,
  }
}

///|
test "compute_mean_damage: burned attacker halves physical damage" {
  let attacker_pokemon : @model.Pokemon = {
    global_no: "0006",
    name_ja: "リザードン",
    name_en: "Charizard",
    type1: "ほのお",
    type2: "ひこう",
    hp: 78,
    atk: 84,
    def_: 78,
    spa: 109,
    spd: 85,
    spe: 100,
    bst: 534,
    ability1: "",
    ability2: "",
    dream_ability: "",
    weight: 90.5,
    forms: [],
  }
  let defender_pokemon : @model.Pokemon = {
    global_no: "0143",
    name_ja: "カビゴン",
    name_en: "Snorlax",
    type1: "ノーマル",
    type2: "",
    hp: 160,
    atk: 110,
    def_: 65,
    spa: 65,
    spd: 110,
    spe: 30,
    bst: 540,
    ability1: "",
    ability2: "",
    dream_ability: "",
    weight: 460.0,
    forms: [],
  }
  let atk : Combatant = {
    pokemon: attacker_pokemon,
    moves: [],
    ability: "",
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
  let dfn : Combatant = {
    pokemon: defender_pokemon,
    moves: [],
    ability: "",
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
  let physical_move = mk_move("じしん", "じめん", @model.Physical, 100)
  let normal = compute_mean_damage(atk, dfn, physical_move, 0, 0)
  let burned = compute_mean_damage(atk, dfn, physical_move, 0, 0, atk_burn=true)
  assert_true(normal > 0)
  @debug.assert_eq(burned, normal / 2)
}

///|
test "compute_mean_damage: burned special attacker unchanged" {
  let attacker_pokemon : @model.Pokemon = {
    global_no: "0006",
    name_ja: "リザードン",
    name_en: "Charizard",
    type1: "ほのお",
    type2: "ひこう",
    hp: 78,
    atk: 84,
    def_: 78,
    spa: 109,
    spd: 85,
    spe: 100,
    bst: 534,
    ability1: "",
    ability2: "",
    dream_ability: "",
    weight: 90.5,
    forms: [],
  }
  let defender_pokemon : @model.Pokemon = {
    global_no: "0143",
    name_ja: "カビゴン",
    name_en: "Snorlax",
    type1: "ノーマル",
    type2: "",
    hp: 160,
    atk: 110,
    def_: 65,
    spa: 65,
    spd: 110,
    spe: 30,
    bst: 540,
    ability1: "",
    ability2: "",
    dream_ability: "",
    weight: 460.0,
    forms: [],
  }
  let atk : Combatant = {
    pokemon: attacker_pokemon,
    moves: [],
    ability: "",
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
  let dfn : Combatant = {
    pokemon: defender_pokemon,
    moves: [],
    ability: "",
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
  let special_move = mk_move(
    "かえんほうしゃ",
    "ほのお",
    @model.Special,
    90,
  )
  let normal = compute_mean_damage(atk, dfn, special_move, 0, 0)
  let burned = compute_mean_damage(atk, dfn, special_move, 0, 0, atk_burn=true)
  @debug.assert_eq(normal, burned)
}

///|
test "is_paralyzed / is_burned / sleep_turns: status predicates" {
  assert_true(is_paralyzed(@model.Paralyze))
  assert_false(is_paralyzed(@model.Burn))
  assert_false(is_paralyzed(@model.None))
  assert_true(is_burned(@model.Burn))
  assert_false(is_burned(@model.Paralyze))
  @debug.assert_eq(sleep_turns(@model.Sleep(2)), Some(2))
  @debug.assert_eq(sleep_turns(@model.Sleep(0)), Some(0))
  @debug.assert_eq(sleep_turns(@model.None), None)
  @debug.assert_eq(sleep_turns(@model.Paralyze), None)
}

///|
test "zero_status: builds None-filled array of given length" {
  let s = zero_status(3)
  @debug.assert_eq(s.length(), 3)
  @debug.assert_eq(s[0], @model.None)
  @debug.assert_eq(s[1], @model.None)
  @debug.assert_eq(s[2], @model.None)
}

///|
fn sum_probs(attempts : Array[SideAttempt]) -> Double {
  let mut s = 0.0
  for a in attempts {
    s += a.prob
  }
  s
}

///|
test "per_side_attempt: Switch is always 1.0 regardless of status" {
  let out = per_side_attempt(@model.Paralyze, false, Switch(1), 100)
  @debug.assert_eq(out.length(), 1)
  @debug.assert_eq(out[0].prob, 1.0)
  assert_true(out[0].acts)
  let out2 = per_side_attempt(@model.Sleep(2), false, Switch(1), 100)
  @debug.assert_eq(out2.length(), 1)
  assert_true(out2[0].acts)
}

///|
test "per_side_attempt: None + UseMove + acc=100 -> single act 1.0" {
  let out = per_side_attempt(@model.None, false, UseMove(0), 100)
  @debug.assert_eq(out.length(), 1)
  @debug.assert_eq(out[0].prob, 1.0)
  assert_true(out[0].acts)
}

///|
test "per_side_attempt: None + UseMove + acc=85 -> hit 0.85 / miss 0.15" {
  let out = per_side_attempt(@model.None, false, UseMove(0), 85)
  @debug.assert_eq(out.length(), 2)
  let total = sum_probs(out)
  assert_true((total - 1.0).abs() < 1.0e-9)
}

///|
test "per_side_attempt: Paralyze + UseMove + acc=100 -> 0.125 skip / 0.875 act" {
  let out = per_side_attempt(@model.Paralyze, false, UseMove(0), 100)
  @debug.assert_eq(out.length(), 2)
  let total = sum_probs(out)
  assert_true((total - 1.0).abs() < 1.0e-9)
}

///|
// Champions 規則 (help_syn.json:26333) に合わせて更新: 旧仕様は Sleep(n>0) を
// 一律の確定 skip としていたが、2 回目 (Sleep(1)) は 1/3 で目覚めるため確定 skip
// ではなくなった。確定 skip は Sleep(2) (1 回目) のみ。詳細は
// switching_game_sleep_wbtest.mbt を参照。
test "per_side_attempt: Sleep(2) is a sure skip and decrements to Sleep(1)" {
  let out = per_side_attempt(@model.Sleep(2), false, UseMove(0), 100)
  @debug.assert_eq(out.length(), 1)
  assert_false(out[0].acts)
  @debug.assert_eq(out[0].post_status, @model.Sleep(1))
}

///|
test "per_side_attempt: Sleep(1) is no longer a sure skip (1/3 wake on 2nd attempt)" {
  let out = per_side_attempt(@model.Sleep(1), false, UseMove(0), 100)
  @debug.assert_eq(out.length(), 2)
  let total = sum_probs(out)
  assert_true((total - 1.0).abs() < 1.0e-9)
  let mut woke = false
  for a in out {
    if a.acts {
      woke = true
    }
  }
  assert_true(woke)
}

///|
test "per_side_attempt: Sleep(0) wakes up and acts (status -> None)" {
  let out = per_side_attempt(@model.Sleep(0), false, UseMove(0), 100)
  @debug.assert_eq(out.length(), 1)
  assert_true(out[0].acts)
  @debug.assert_eq(out[0].post_status, @model.None)
}

///|
test "per_side_attempt: Paralyze + UseMove + acc=85 -> 3 branches sum to 1" {
  let out = per_side_attempt(@model.Paralyze, false, UseMove(0), 85)
  @debug.assert_eq(out.length(), 3)
  let total = sum_probs(out)
  assert_true((total - 1.0).abs() < 1.0e-9)
}

///|
test "eot_slip_active: Burn subtracts 1/16 of max HP, status unchanged" {
  let (hp, st) = eot_slip_active(160, 160, @model.Burn)
  @debug.assert_eq(hp, 150)
  @debug.assert_eq(st, @model.Burn)
}

///|
test "eot_slip_active: Poison subtracts 1/8 of max HP" {
  let (hp, st) = eot_slip_active(160, 160, @model.Poison)
  @debug.assert_eq(hp, 140)
  @debug.assert_eq(st, @model.Poison)
}

///|
test "eot_slip_active: BadPoison increments counter and applies (n+1)/16" {
  let (hp, st) = eot_slip_active(160, 160, @model.BadPoison(0))
  @debug.assert_eq(hp, 150) // 160 - 160*1/16 = 150
  @debug.assert_eq(st, @model.BadPoison(1))
  let (hp2, st2) = eot_slip_active(160, 160, @model.BadPoison(1))
  @debug.assert_eq(hp2, 140) // 160 - 160*2/16 = 140
  @debug.assert_eq(st2, @model.BadPoison(2))
}

///|
test "eot_slip_active: BadPoison saturates at TOXIC_MAX_TICKS=15" {
  let (_, st) = eot_slip_active(200, 200, @model.BadPoison(15))
  @debug.assert_eq(st, @model.BadPoison(15))
}

///|
test "eot_slip_active: None / Paralyze / Sleep are no-op for HP" {
  let (hp1, _) = eot_slip_active(100, 100, @model.None)
  @debug.assert_eq(hp1, 100)
  let (hp2, _) = eot_slip_active(100, 100, @model.Paralyze)
  @debug.assert_eq(hp2, 100)
  let (hp3, _) = eot_slip_active(100, 100, @model.Sleep(2))
  @debug.assert_eq(hp3, 100)
}

///|
test "eot_slip_active: fainted (hp=0) never takes additional damage" {
  let (hp, st) = eot_slip_active(0, 160, @model.Burn)
  @debug.assert_eq(hp, 0)
  @debug.assert_eq(st, @model.Burn)
}

///|
test "reset_toxic_counter_on_switch: BadPoison(n) -> BadPoison(0)" {
  @debug.assert_eq(
    reset_toxic_counter_on_switch(@model.BadPoison(7)),
    @model.BadPoison(0),
  )
  @debug.assert_eq(reset_toxic_counter_on_switch(@model.Poison), @model.Poison)
  @debug.assert_eq(reset_toxic_counter_on_switch(@model.None), @model.None)
}

///|
test "reset_toxic_counter_on_switch: Drowsy cleared to None on switch-out" {
  @debug.assert_eq(reset_toxic_counter_on_switch(@model.Drowsy(1)), @model.None)
  @debug.assert_eq(reset_toxic_counter_on_switch(@model.Drowsy(0)), @model.None)
}

///|
test "eot_slip_active: Drowsy(1) counts down to Drowsy(0)" {
  let (hp, st) = eot_slip_active(100, 100, @model.Drowsy(1))
  @debug.assert_eq(hp, 100)
  @debug.assert_eq(st, @model.Drowsy(0))
}

///|
test "eot_slip_active: Drowsy(0) triggers Sleep(2) at EOT" {
  let (hp, st) = eot_slip_active(100, 100, @model.Drowsy(0))
  @debug.assert_eq(hp, 100)
  @debug.assert_eq(st, @model.Sleep(2))
}

///|
test "eot_leftovers_heal: たべのこし adds max/16, capped at max" {
  // 80/160 → +10 → 90
  @debug.debug_inspect(
    eot_leftovers_heal(80, 160, "たべのこし"),
    content="90",
  )
  // 155/160 → +10 → cap at 160
  @debug.debug_inspect(
    eot_leftovers_heal(155, 160, "たべのこし"),
    content="160",
  )
  // already at max → no-op
  @debug.debug_inspect(
    eot_leftovers_heal(160, 160, "たべのこし"),
    content="160",
  )
  // fainted → no-op (たべのこし は瀕死では発動しない)
  @debug.debug_inspect(
    eot_leftovers_heal(0, 160, "たべのこし"),
    content="0",
  )
}

///|
test "eot_leftovers_heal: non-leftovers items are no-op" {
  @debug.debug_inspect(eot_leftovers_heal(80, 160, ""), content="80")
  @debug.debug_inspect(
    eot_leftovers_heal(80, 160, "オボンのみ"),
    content="80",
  )
  @debug.debug_inspect(
    eot_leftovers_heal(80, 160, "きあいのタスキ"),
    content="80",
  )
}

///|
test "apply_eot: たべのこし heals before status slip" {
  // たべのこし 装備 + Burn。EOT 順は heal → burn slip。
  // actual_stats で最大 HP を 100 にする。回復もやけど slip も 100/16 = 6。
  // pre 80 → 86 → 80。
  let poke = mk_test_pokemon("d", "ノーマル")
  let mut combatant = mk_test_combatant(poke)
  combatant = {
    ..combatant,
    item: "たべのこし",
    actual_stats: Some([100, 100, 100, 100, 100, 100]),
  }
  let team = [combatant]
  let mut state = mk_test_state(1, 80, 80, @model.Burn, @model.None)
  state = { ..state, my_must_recharge: [false], opp_must_recharge: [false] }
  let after = apply_eot(state, team, team)
  @debug.debug_inspect(after.my_hps[0], content="80")
}

///|
fn mk_test_pokemon(
  name : String,
  type1 : String,
  type2? : String = "",
) -> @model.Pokemon {
  {
    global_no: "0000",
    name_ja: name,
    name_en: name,
    type1,
    type2,
    hp: 100,
    atk: 100,
    def_: 100,
    spa: 100,
    spd: 100,
    spe: 100,
    bst: 600,
    ability1: "",
    ability2: "",
    dream_ability: "",
    weight: 50.0,
    forms: [],
  }
}

///|
fn mk_test_combatant(pokemon : @model.Pokemon) -> Combatant {
  {
    pokemon,
    moves: [],
    ability: "",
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
fn mk_test_state(
  team_size : Int,
  my_hp : Int,
  opp_hp : Int,
  my_status : @model.StatusCondition,
  opp_status : @model.StatusCondition,
) -> SwitchingGameState {
  let my_hps = Array::make(team_size, my_hp)
  let opp_hps = Array::make(team_size, opp_hp)
  let my_st : Array[@model.StatusCondition] = Array::make(
    team_size,
    @model.None,
  )
  let opp_st : Array[@model.StatusCondition] = Array::make(
    team_size,
    @model.None,
  )
  my_st[0] = my_status
  opp_st[0] = opp_status
  {
    my_active: 0,
    opp_active: 0,
    my_hps,
    opp_hps,
    my_ranks: [0, 0, 0, 0, 0],
    opp_ranks: [0, 0, 0, 0, 0],
    my_mega_used: false,
    opp_mega_used: false,
    my_megaed: Array::make(team_size, false),
    opp_megaed: Array::make(team_size, false),
    my_status: my_st,
    opp_status: opp_st,
    my_must_recharge: Array::make(team_size, false),
    my_crit_boost: Array::make(team_size, 0),
    opp_must_recharge: Array::make(team_size, false),
    opp_crit_boost: Array::make(team_size, 0),
    my_item_consumed: Array::make(team_size, false),
    my_disguise_busted: Array::make(team_size, false),
    opp_item_consumed: Array::make(team_size, false),
    my_item_override: [],
    opp_item_override: [],
    opp_disguise_busted: Array::make(team_size, false),
    my_flinched: false,
    opp_flinched: false,
    my_confusion: 0,
    opp_confusion: 0,
    my_attract: 0,
    opp_attract: 0,
    my_bind: 0,
    opp_bind: 0,
    my_choice: -1,
    opp_choice: -1,
    my_two_turn: -1,
    opp_two_turn: -1,
    my_stall: 0,
    opp_stall: 0,
    my_protect: 0,
    opp_protect: 0,
    my_reflect: 0,
    opp_reflect: 0,
    my_light: 0,
    opp_light: 0,
    my_aurora: 0,
    opp_aurora: 0,
    my_stealth: 0,
    opp_stealth: 0,
    my_spikes: 0,
    opp_spikes: 0,
    my_toxic: 0,
    opp_toxic: 0,
    my_web: 0,
    opp_web: 0,
    my_perish: 0,
    opp_perish: 0,
    my_sub: 0,
    opp_sub: 0,
    my_fresh: None,
    opp_fresh: None,
    my_moves_used: [],
    opp_moves_used: [],
    weather: @model.Weather::None,
    weather_turns_left: 0,
    my_leech_seeded: Array::make(team_size, false),
    my_protean_locked: Array::make(team_size, ""),
    opp_leech_seeded: Array::make(team_size, false),
    opp_protean_locked: Array::make(team_size, ""),
    my_wish_turns: no_wish_pending(team_size),
    opp_wish_turns: no_wish_pending(team_size),
    field: @model.Field::None,
    field_turns_left: 0,
    my_flash_fire: [],
    opp_flash_fire: [],
    my_traced: [],
    opp_traced: [],
    turn: 0,
    stat_herb_live: 0,
  }
}

///|
test "maybe_apply_status_fanout: move with no status_effect returns single outcome" {
  let state = mk_test_state(1, 100, 100, @model.None, @model.None)
  let target_team = [mk_test_combatant(mk_test_pokemon("A", "ノーマル"))]
  let mv = mk_move("たいあたり", "ノーマル", @model.Physical, 40)
  let out = maybe_apply_status_fanout(state, false, 0, target_team, mv)
  @debug.assert_eq(out.length(), 1)
  @debug.assert_eq(out[0].0, 1.0)
}

///|
test "maybe_apply_status_fanout: Will-o-wisp (85% burn) fans out" {
  let state = mk_test_state(1, 100, 100, @model.None, @model.None)
  let target_team = [mk_test_combatant(mk_test_pokemon("A", "みず"))]
  let mv = mk_move(
    "おにび",
    "ほのお",
    @model.Status,
    0,
    accuracy=85,
    status_effect=Some((@model.BurnKind, 100)),
  )
  let out = maybe_apply_status_fanout(state, false, 0, target_team, mv)
  // chance = 100 → deterministic apply
  @debug.assert_eq(out.length(), 1)
  @debug.assert_eq(out[0].1.opp_status[0], @model.Burn)
}

///|
test "maybe_apply_status_fanout: fire-type immune to burn" {
  let state = mk_test_state(1, 100, 100, @model.None, @model.None)
  let target_team = [mk_test_combatant(mk_test_pokemon("A", "ほのお"))]
  let mv = mk_move(
    "おにび",
    "ほのお",
    @model.Status,
    0,
    accuracy=85,
    status_effect=Some((@model.BurnKind, 100)),
  )
  let out = maybe_apply_status_fanout(state, false, 0, target_team, mv)
  @debug.assert_eq(out.length(), 1)
  @debug.assert_eq(out[0].1.opp_status[0], @model.None)
}

///|
test "maybe_apply_status_fanout: already statused target is not re-infected" {
  let state = mk_test_state(1, 100, 100, @model.None, @model.Paralyze)
  let target_team = [mk_test_combatant(mk_test_pokemon("A", "ノーマル"))]
  let mv = mk_move(
    "おにび",
    "ほのお",
    @model.Status,
    0,
    accuracy=85,
    status_effect=Some((@model.BurnKind, 100)),
  )
  let out = maybe_apply_status_fanout(state, false, 0, target_team, mv)
  @debug.assert_eq(out.length(), 1)
  @debug.assert_eq(out[0].1.opp_status[0], @model.Paralyze)
}

///|
/// Helper to run maybe_apply_status_fanout against a target that is already
/// carrying `existing` and return the resulting status. Chance is forced to
/// 100% so any 'apply' path would be observable.
fn run_no_overwrite_case(
  existing : @model.StatusCondition,
  incoming : @model.StatusKind,
) -> @model.StatusCondition {
  let state = mk_test_state(1, 100, 100, @model.None, existing)
  // Target is Normal-type so there's no incidental type immunity confounding
  // the overwrite-guard we actually want to test.
  let target_team = [mk_test_combatant(mk_test_pokemon("A", "ノーマル"))]
  let mv = mk_move(
    "test",
    "ノーマル",
    @model.Status,
    0,
    status_effect=Some((incoming, 100)),
  )
  let out = maybe_apply_status_fanout(state, false, 0, target_team, mv)
  out[0].1.opp_status[0]
}

///|
test "already-statused guard blocks overwrite for every existing variant" {
  // Paralyze blocks Burn / Poison / BadPoison / Sleep / Drowsy
  @debug.assert_eq(
    run_no_overwrite_case(@model.Paralyze, @model.BurnKind),
    @model.Paralyze,
  )
  @debug.assert_eq(
    run_no_overwrite_case(@model.Paralyze, @model.PoisonKind),
    @model.Paralyze,
  )
  @debug.assert_eq(
    run_no_overwrite_case(@model.Paralyze, @model.BadPoisonKind),
    @model.Paralyze,
  )
  @debug.assert_eq(
    run_no_overwrite_case(@model.Paralyze, @model.SleepKind),
    @model.Paralyze,
  )
  @debug.assert_eq(
    run_no_overwrite_case(@model.Paralyze, @model.DrowsyKind),
    @model.Paralyze,
  )
  // Burn blocks Paralyze / Poison / BadPoison / Sleep / Drowsy
  @debug.assert_eq(
    run_no_overwrite_case(@model.Burn, @model.ParalyzeKind),
    @model.Burn,
  )
  @debug.assert_eq(
    run_no_overwrite_case(@model.Burn, @model.PoisonKind),
    @model.Burn,
  )
  @debug.assert_eq(
    run_no_overwrite_case(@model.Burn, @model.BadPoisonKind),
    @model.Burn,
  )
  @debug.assert_eq(
    run_no_overwrite_case(@model.Burn, @model.SleepKind),
    @model.Burn,
  )
  @debug.assert_eq(
    run_no_overwrite_case(@model.Burn, @model.DrowsyKind),
    @model.Burn,
  )
  // Poison blocks Paralyze / Burn / BadPoison / Sleep / Drowsy
  @debug.assert_eq(
    run_no_overwrite_case(@model.Poison, @model.ParalyzeKind),
    @model.Poison,
  )
  @debug.assert_eq(
    run_no_overwrite_case(@model.Poison, @model.BurnKind),
    @model.Poison,
  )
  @debug.assert_eq(
    run_no_overwrite_case(@model.Poison, @model.BadPoisonKind),
    @model.Poison,
  )
  @debug.assert_eq(
    run_no_overwrite_case(@model.Poison, @model.SleepKind),
    @model.Poison,
  )
  @debug.assert_eq(
    run_no_overwrite_case(@model.Poison, @model.DrowsyKind),
    @model.Poison,
  )
  // BadPoison(n) blocks; counter must also be preserved, not reset.
  @debug.assert_eq(
    run_no_overwrite_case(@model.BadPoison(3), @model.BurnKind),
    @model.BadPoison(3),
  )
  @debug.assert_eq(
    run_no_overwrite_case(@model.BadPoison(3), @model.DrowsyKind),
    @model.BadPoison(3),
  )
  // Sleep(n) blocks other statuses; remaining turns are preserved.
  @debug.assert_eq(
    run_no_overwrite_case(@model.Sleep(1), @model.BurnKind),
    @model.Sleep(1),
  )
  @debug.assert_eq(
    run_no_overwrite_case(@model.Sleep(2), @model.DrowsyKind),
    @model.Sleep(2),
  )
  // Drowsy blocks other status applications — matches gen-mechanics where
  // the target can't be newly poisoned/burned while a yawn marker is active
  // (they're considered "about to be statused").
  @debug.assert_eq(
    run_no_overwrite_case(@model.Drowsy(1), @model.BurnKind),
    @model.Drowsy(1),
  )
  @debug.assert_eq(
    run_no_overwrite_case(@model.Drowsy(1), @model.ParalyzeKind),
    @model.Drowsy(1),
  )
  @debug.assert_eq(
    run_no_overwrite_case(@model.Drowsy(0), @model.SleepKind),
    @model.Drowsy(0),
  )
}

///|
test "maybe_apply_status_fanout: fainted target yields no status" {
  let state = mk_test_state(1, 100, 0, @model.None, @model.None)
  let target_team = [mk_test_combatant(mk_test_pokemon("A", "ノーマル"))]
  let mv = mk_move(
    "おにび",
    "ほのお",
    @model.Status,
    0,
    accuracy=85,
    status_effect=Some((@model.BurnKind, 100)),
  )
  let out = maybe_apply_status_fanout(state, false, 0, target_team, mv)
  @debug.assert_eq(out.length(), 1)
  @debug.assert_eq(out[0].1.opp_status[0], @model.None)
}

///|
test "maybe_apply_status_fanout: thunder-wave 90% fans to 2 outcomes" {
  let state = mk_test_state(1, 100, 100, @model.None, @model.None)
  let target_team = [mk_test_combatant(mk_test_pokemon("A", "ノーマル"))]
  let mv = mk_move(
    "でんじは",
    "でんき",
    @model.Status,
    0,
    accuracy=90,
    status_effect=Some((@model.ParalyzeKind, 90)),
  )
  let out = maybe_apply_status_fanout(state, false, 0, target_team, mv)
  @debug.assert_eq(out.length(), 2)
  let total = out[0].0 + out[1].0
  assert_true((total - 1.0).abs() < 1.0e-9)
}

///|
/// Build a stat-customised pokemon for the same-turn regression tests.
fn mk_stat_pokemon(
  name : String,
  hp : Int,
  atk : Int,
  spe : Int,
) -> @model.Pokemon {
  {
    global_no: "0000",
    name_ja: name,
    name_en: name,
    type1: "ノーマル",
    type2: "",
    hp,
    atk,
    def_: 100,
    spa: 100,
    spd: 100,
    spe,
    bst: hp + atk + 400 + spe,
    ability1: "",
    ability2: "",
    dream_ability: "",
    weight: 50.0,
    forms: [],
  }
}

///|
/// Forwards to `mk_move`. Local signature kept (all positional) because the
/// same-turn regression tests build every move with `type_ = "ノーマル"`, so
/// pinning it in this helper keeps call sites terse.
fn mk_move_move(
  name : String,
  category : @model.MoveCategory,
  power : Int,
  accuracy : Int,
  status_effect : (@model.StatusKind, Int)?,
) -> @model.Move {
  mk_move(name, "ノーマル", category, power, accuracy~, status_effect~)
}

///|
fn mk_combatant_with_moves(
  pokemon : @model.Pokemon,
  moves : Array[@model.Move],
) -> Combatant {
  {
    pokemon,
    moves,
    ability: "",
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
fn mk_same_turn_state(
  my_team : Array[Combatant],
  opp_team : Array[Combatant],
  my_hp : Int,
  opp_hp : Int,
) -> SwitchingGameState {
  let _ = my_team
  let _ = opp_team
  {
    my_active: 0,
    opp_active: 0,
    my_hps: [my_hp],
    opp_hps: [opp_hp],
    my_ranks: [0, 0, 0, 0, 0],
    opp_ranks: [0, 0, 0, 0, 0],
    my_mega_used: false,
    opp_mega_used: false,
    my_megaed: [false],
    opp_megaed: [false],
    my_status: zero_status(1),
    opp_status: zero_status(1),
    my_must_recharge: [false],
    my_crit_boost: [0],
    opp_must_recharge: [false],
    opp_crit_boost: [0],
    my_item_consumed: [false],
    my_disguise_busted: [false],
    opp_item_consumed: [false],
    my_item_override: [],
    opp_item_override: [],
    opp_disguise_busted: [false],
    my_flinched: false,
    opp_flinched: false,
    my_confusion: 0,
    opp_confusion: 0,
    my_attract: 0,
    opp_attract: 0,
    my_bind: 0,
    opp_bind: 0,
    my_choice: -1,
    opp_choice: -1,
    my_two_turn: -1,
    opp_two_turn: -1,
    my_stall: 0,
    opp_stall: 0,
    my_protect: 0,
    opp_protect: 0,
    my_reflect: 0,
    opp_reflect: 0,
    my_light: 0,
    opp_light: 0,
    my_aurora: 0,
    opp_aurora: 0,
    my_stealth: 0,
    opp_stealth: 0,
    my_spikes: 0,
    opp_spikes: 0,
    my_toxic: 0,
    opp_toxic: 0,
    my_web: 0,
    opp_web: 0,
    my_perish: 0,
    opp_perish: 0,
    my_sub: 0,
    opp_sub: 0,
    my_fresh: None,
    opp_fresh: None,
    my_moves_used: [],
    opp_moves_used: [],
    weather: @model.Weather::None,
    weather_turns_left: 0,
    my_leech_seeded: [false],
    my_protean_locked: [""],
    opp_leech_seeded: [false],
    opp_protean_locked: [""],
    my_wish_turns: -1,
    opp_wish_turns: -1,
    field: @model.Field::None,
    field_turns_left: 0,
    my_flash_fire: [],
    opp_flash_fire: [],
    my_traced: [],
    opp_traced: [],
    turn: 0,
    stat_herb_live: 0,
  }
}

///|
/// Regression: status inflicted by the faster attacker must take effect
/// before the slower attacker's move resolves. A faster Will-O-Wisp needs to
/// halve the slower target's physical damage on the same turn — previously
/// the burn flag was snapshotted from the pre-turn state and the second leg
/// dealt full physical damage.
test "resolve_moves: faster Will-O-Wisp halves slower target's physical damage same turn" {
  crit_override(Some(false))
  let burner = mk_stat_pokemon("burner", 200, 100, 120)
  let hitter = mk_stat_pokemon("hitter", 200, 150, 60)
  let wowisp = mk_move_move(
    "おにび",
    @model.Status,
    0,
    100,
    Some((@model.BurnKind, 100)),
  )
  let heavy = mk_move_move("じしん", @model.Physical, 100, 100, None)
  let my_team = [mk_combatant_with_moves(burner, [wowisp])]
  let opp_team = [mk_combatant_with_moves(hitter, [heavy])]
  let normal = compute_mean_damage(opp_team[0], my_team[0], heavy, 0, 0)
  let halved = compute_mean_damage(
    opp_team[0],
    my_team[0],
    heavy,
    0,
    0,
    atk_burn=true,
  )
  // Sanity: the burn halving must be a distinguishable effect.
  assert_true(normal > halved)
  let state = mk_same_turn_state(my_team, opp_team, 200, 200)
  let outs = transition_with_cache(
    state,
    UseMove(0),
    UseMove(0),
    my_team,
    opp_team,
    new_damage_cache(),
  )
  // Deterministic: wowisp accuracy 100, burn chance 100, no speed tie.
  @debug.assert_eq(outs.length(), 1)
  let (_p, ns) = outs[0]
  @debug.assert_eq(ns.opp_status[0], @model.Burn)
  // Damage dealt to my active must be the burn-halved value, NOT the full one.
  @debug.assert_eq(200 - ns.my_hps[0], halved)
  assert_true(200 - ns.my_hps[0] != normal)
  crit_override(None)
}

///|
/// Mirror case: if the burn user is SLOWER, the fast physical attacker gets
/// to hit at full (non-halved) damage on the turn the burn lands, and the
/// burn halving only matters from the next turn onward. Guards against a
/// regression where the fix over-applied the halving to every first-leg burn
/// regardless of action order.
test "resolve_moves: slower Will-O-Wisp does NOT halve the faster attacker's damage this turn" {
  crit_override(Some(false))
  let burner = mk_stat_pokemon("burner", 200, 100, 60)
  let hitter = mk_stat_pokemon("hitter", 200, 150, 120)
  let wowisp = mk_move_move(
    "おにび",
    @model.Status,
    0,
    100,
    Some((@model.BurnKind, 100)),
  )
  let heavy = mk_move_move("じしん", @model.Physical, 100, 100, None)
  let my_team = [mk_combatant_with_moves(burner, [wowisp])]
  let opp_team = [mk_combatant_with_moves(hitter, [heavy])]
  let normal = compute_mean_damage(opp_team[0], my_team[0], heavy, 0, 0)
  let halved = compute_mean_damage(
    opp_team[0],
    my_team[0],
    heavy,
    0,
    0,
    atk_burn=true,
  )
  assert_true(normal > halved)
  let state = mk_same_turn_state(my_team, opp_team, 200, 200)
  let outs = transition_with_cache(
    state,
    UseMove(0),
    UseMove(0),
    my_team,
    opp_team,
    new_damage_cache(),
  )
  @debug.assert_eq(outs.length(), 1)
  let (_p, ns) = outs[0]
  // Burn still lands (wowisp executes after the hitter's move).
  @debug.assert_eq(ns.opp_status[0], @model.Burn)
  // But the hitter already attacked at full damage this turn — not halved.
  @debug.assert_eq(200 - ns.my_hps[0], normal)
  assert_true(200 - ns.my_hps[0] != halved)
  crit_override(None)
}

///|
/// Regression: a faster sleep-inducing move must stop the slower target from
/// executing its own move on the turn the sleep lands. Previously the sleep
/// was applied only after both attacks resolved, so a fast Spore user still
/// took a same-turn hit from the target it had just put to sleep.
test "resolve_moves: faster Spore locks slower target out of the same turn" {
  let sleeper = mk_stat_pokemon("sleeper", 200, 100, 120)
  let hitter = mk_stat_pokemon("hitter", 200, 150, 60)
  let spore = mk_move_move(
    "キノコのほうし",
    @model.Status,
    0,
    100,
    Some((@model.SleepKind, 100)),
  )
  let heavy = mk_move_move("じしん", @model.Physical, 100, 100, None)
  let my_team = [mk_combatant_with_moves(sleeper, [spore])]
  let opp_team = [mk_combatant_with_moves(hitter, [heavy])]
  let state = mk_same_turn_state(my_team, opp_team, 200, 200)
  let outs = transition_with_cache(
    state,
    UseMove(0),
    UseMove(0),
    my_team,
    opp_team,
    new_damage_cache(),
  )
  @debug.assert_eq(outs.length(), 1)
  let (_p, ns) = outs[0]
  // Target is asleep. The landing turn is its first move attempt (a sure
  // skip, see `consume_sleep_attempt_on_block`), so the counter is Sleep(1)
  // and the next attempt is the 1/3 wake-up check (Champions help_syn.json:26333).
  // Before the Champions rule this was Sleep(2).
  @debug.assert_eq(ns.opp_status[0], @model.Sleep(1))
  // Target did not act this turn: faster Spore user is still at full HP.
  @debug.assert_eq(ns.my_hps[0], 200)
  // Spore does no damage; the target's HP is untouched too.
  @debug.assert_eq(ns.opp_hps[0], 200)
}

///|
/// Paralyze is a speed debuff whose fully-paralyzed roll is a pre-turn
/// attempt check — a mid-turn application does not skip the current action.
/// Guard against regressing the rule by accidentally blocking fresh-paralyze
/// targets the same way Sleep does.
test "resolve_moves: faster Thunder Wave still lets slower target attack this turn" {
  crit_override(Some(false))
  let twaver = mk_stat_pokemon("twaver", 200, 100, 120)
  let hitter = mk_stat_pokemon("hitter", 200, 150, 60)
  let twave = mk_move_move(
    "でんじは",
    @model.Status,
    0,
    100,
    Some((@model.ParalyzeKind, 100)),
  )
  let heavy = mk_move_move("じしん", @model.Physical, 100, 100, None)
  let my_team = [mk_combatant_with_moves(twaver, [twave])]
  let opp_team = [mk_combatant_with_moves(hitter, [heavy])]
  let normal = compute_mean_damage(opp_team[0], my_team[0], heavy, 0, 0)
  let state = mk_same_turn_state(my_team, opp_team, 200, 200)
  let outs = transition_with_cache(
    state,
    UseMove(0),
    UseMove(0),
    my_team,
    opp_team,
    new_damage_cache(),
  )
  @debug.assert_eq(outs.length(), 1)
  let (_p, ns) = outs[0]
  @debug.assert_eq(ns.opp_status[0], @model.Paralyze)
  // Fresh paralysis does not block the current turn's action; the hitter's
  // physical damage lands at its full (non-burn) value.
  @debug.assert_eq(200 - ns.my_hps[0], normal)
  crit_override(None)
}

///|
/// Phase 2 unit tests for `apply_recoil`. Mutates an attacker_hps array in
/// place so we can assert exact HP delta per call.
test "apply_recoil: 1/2 ratio subtracts half of damage dealt" {
  let hps = [200]
  apply_recoil(
    hps,
    0,
    mk_move(
      "head_smash",
      "いわ",
      @model.Physical,
      150,
      recoil_num=1,
      recoil_den=2,
    ),
    100,
  )
  // 100 * 1 / 2 = 50 (above the 1-HP minimum, so used as-is).
  @debug.assert_eq(hps[0], 150)
}

///|
test "apply_recoil: guaranteed minimum 1 HP when raw recoil rounds to 0" {
  let hps = [200]
  // 3 * 1 / 4 = 0, clamped up to 1.
  apply_recoil(
    hps,
    0,
    mk_move(
      "wild_charge",
      "でんき",
      @model.Physical,
      90,
      recoil_num=1,
      recoil_den=4,
    ),
    3,
  )
  @debug.assert_eq(hps[0], 199)
}

///|
test "apply_recoil: no loss when damage is zero (type-immune hit)" {
  let hps = [200]
  apply_recoil(
    hps,
    0,
    mk_move(
      "morohanozutsuki",
      "いわ",
      @model.Physical,
      150,
      recoil_num=1,
      recoil_den=2,
    ),
    0,
  )
  @debug.assert_eq(hps[0], 200)
}

///|
test "apply_recoil: no-op for non-recoil move regardless of damage" {
  let hps = [200]
  apply_recoil(
    hps,
    0,
    mk_move("tackle", "ノーマル", @model.Physical, 40),
    100,
  )
  @debug.assert_eq(hps[0], 200)
}

///|
test "apply_recoil: HP clamps at 0 on overkill recoil" {
  let hps = [10]
  apply_recoil(
    hps,
    0,
    mk_move(
      "big_recoil",
      "いわ",
      @model.Physical,
      150,
      recoil_num=1,
      recoil_den=1,
    ),
    9999,
  )
  @debug.assert_eq(hps[0], 0)
}

///|
test "resolve_post_hit_effects: self_ko zeroes attacker HP even on 0-damage hit" {
  // じばく (ノーマル, self_ko=true) against a Ghost target: dmg=0, self_ko still
  // applies — canonical behaviour worth pinning so future refactors don't
  // gate self_ko behind `dmg > 0`.
  let atk_hps = [100]
  let atk_ranks = [0, 0, 0, 0, 0]
  let def_hps = [200]
  let def_ranks = [0, 0, 0, 0, 0]
  let atk_mr = [false]
  let mv = mk_move("jibaku", "ノーマル", @model.Physical, 250, self_ko=true)
  resolve_post_hit_effects(
    atk_hps,
    0,
    atk_ranks,
    def_hps,
    0,
    def_ranks,
    atk_mr,
    mv,
    0,
    attacker_ability="",
    defender_ability="",
  )
  @debug.assert_eq(atk_hps[0], 0)
}

///|

///|
/// Phase 3 unit: `apply_stat_effects` routes each entry by `target` and
/// gates opponent-target drops when the defender is already fainted.
test "apply_stat_effects: target=0 routes to self_ranks, target=1 to opp_ranks" {
  let self_ranks = [0, 0, 0, 0, 0]
  let opp_ranks = [0, 0, 0, 0, 0]
  // Mixed: self +2 Atk (self_boost) and opp -2 Atk (Amaeru-shaped).
  let mv = mk_move("mix", "ノーマル", @model.Status, 0, stat_effects=[
    @model.StatEffect::{ stat: 0, delta: 2, target: 0 },
    @model.StatEffect::{ stat: 0, delta: -2, target: 1 },
  ])
  apply_stat_effects(
    self_ranks,
    opp_ranks,
    true,
    mv,
    attacker_ability="",
    defender_ability="",
  )
  @debug.assert_eq(self_ranks[0], 2)
  @debug.assert_eq(opp_ranks[0], -2)
}

///|
test "apply_stat_effects: opp-target entries skipped when opp_alive=false" {
  let self_ranks = [0, 0, 0, 0, 0]
  let opp_ranks = [0, 0, 0, 0, 0]
  let mv = mk_move("amaeru", "フェアリー", @model.Status, 0, stat_effects=[
    @model.StatEffect::{ stat: 0, delta: -2, target: 1 },
  ])
  apply_stat_effects(
    self_ranks,
    opp_ranks,
    false,
    mv,
    attacker_ability="",
    defender_ability="",
  )
  @debug.assert_eq(opp_ranks[0], 0)
}

///|
test "apply_stat_effects: multi-stat opp-target (Namidame) drops both Atk and SpA" {
  let self_ranks = [0, 0, 0, 0, 0]
  let opp_ranks = [0, 0, 0, 0, 0]
  let mv = mk_move("namidame", "ノーマル", @model.Status, 0, stat_effects=[
    @model.StatEffect::{ stat: 0, delta: -1, target: 1 },
    @model.StatEffect::{ stat: 2, delta: -1, target: 1 },
  ])
  apply_stat_effects(
    self_ranks,
    opp_ranks,
    true,
    mv,
    attacker_ability="",
    defender_ability="",
  )
  @debug.assert_eq(opp_ranks[0], -1)
  @debug.assert_eq(opp_ranks[2], -1)
  // self unchanged.
  for i in 0..<5 {
    @debug.assert_eq(self_ranks[i], 0)
  }
}

///|
test "apply_stat_effects: self-only setup move (つるぎのまい) leaves opp untouched" {
  let self_ranks = [0, 0, 0, 0, 0]
  let opp_ranks = [0, 0, 0, 0, 0]
  let mv = mk_move("sworddance", "ノーマル", @model.Status, 0, stat_effects=[
    @model.StatEffect::{ stat: 0, delta: 2, target: 0 },
  ])
  apply_stat_effects(
    self_ranks,
    opp_ranks,
    true,
    mv,
    attacker_ability="",
    defender_ability="",
  )
  @debug.assert_eq(self_ranks[0], 2)
  @debug.assert_eq(opp_ranks[0], 0)
}

///|
test "resolve_post_hit_effects: recharge sets flag only when attacker survives" {
  let def_hps = [200]
  let def_ranks = [0, 0, 0, 0, 0]
  let mv = mk_move(
    "hyper_beam",
    "ノーマル",
    @model.Special,
    150,
    recharge=true,
  )
  // Surviving attacker: recharge flag should be set.
  let hps_alive = [100]
  let ranks_alive = [0, 0, 0, 0, 0]
  let mr_alive = [false]
  resolve_post_hit_effects(
    hps_alive,
    0,
    ranks_alive,
    def_hps,
    0,
    def_ranks,
    mr_alive,
    mv,
    40,
    attacker_ability="",
    defender_ability="",
  )
  @debug.assert_eq(mr_alive[0], true)
  // Dead attacker (e.g. previously knocked to 0 by recoil) should not be
  // flagged for a recharge turn they can't take.
  let hps_dead = [0]
  let ranks_dead = [0, 0, 0, 0, 0]
  let mr_dead = [false]
  resolve_post_hit_effects(
    hps_dead,
    0,
    ranks_dead,
    def_hps,
    0,
    def_ranks,
    mr_dead,
    mv,
    40,
    attacker_ability="",
    defender_ability="",
  )
  @debug.assert_eq(mr_dead[0], false)
}

///|
test "alive_actions: must_recharge forces a single placeholder action (no switch)" {
  // Two alive teammates would normally yield Switch(1) as a legal action.
  // During recharge the whole turn is forfeit — switching is not allowed —
  // so the enumeration collapses to a single UseMove(0) placeholder that
  // `per_side_attempt` will short-circuit to `acts=false`.
  let poke = mk_test_pokemon("A", "ノーマル")
  let mv = mk_move("tackle", "ノーマル", @model.Physical, 40)
  let team = [
    { ..mk_test_combatant(poke), moves: [mv] },
    { ..mk_test_combatant(mk_test_pokemon("B", "みず")), moves: [mv] },
  ]
  let hps = [100, 100]
  let actions = alive_actions(0, hps, team, true, must_recharge=true)
  @debug.assert_eq(actions.length(), 1)
  match actions[0] {
    UseMove(i) => @debug.assert_eq(i, 0)
    _ => abort("expected UseMove(0) placeholder")
  }
}

///|
test "alive_actions: recharge=false retains full enumeration (baseline)" {
  // Sanity check that the default-false param leaves existing behaviour
  // unchanged: 1 move + 1 switch = 2 actions for a 2-slot alive team.
  let poke = mk_test_pokemon("A", "ノーマル")
  let mv = mk_move("tackle", "ノーマル", @model.Physical, 40)
  let team = [
    { ..mk_test_combatant(poke), moves: [mv] },
    { ..mk_test_combatant(mk_test_pokemon("B", "みず")), moves: [mv] },
  ]
  let hps = [100, 100]
  let actions = alive_actions(0, hps, team, true)
  @debug.assert_eq(actions.length(), 2)
}

///|
/// Regression: after a recharging Pokemon faints to end-of-turn damage the
/// slot keeps `must_recharge = true` until the next turn's
/// `clear_consumed_recharge` fires. `alive_actions` correctly enumerates a
/// forced `Switch(...)` (active KO-d, so the recharge short-circuit
/// intentionally does **not** apply). `per_side_attempt` must mirror that:
/// a Switch action must pass through even with `must_recharge=true`, so the
/// side can replace its dead active instead of being stranded.
test "per_side_attempt: Switch bypasses must_recharge (forced replacement)" {
  let out = per_side_attempt(@model.None, true, Switch(1), 100)
  @debug.assert_eq(out.length(), 1)
  @debug.assert_eq(out[0].prob, 1.0)
  assert_true(out[0].acts)
}

///|
test "per_side_attempt: UseMove still skipped by must_recharge" {
  let out = per_side_attempt(@model.None, true, UseMove(0), 100)
  @debug.assert_eq(out.length(), 1)
  @debug.assert_eq(out[0].prob, 1.0)
  assert_false(out[0].acts)
}

///|
test "per_side_attempt: Mega still skipped by must_recharge" {
  let out = per_side_attempt(@model.None, true, Mega(0), 100)
  @debug.assert_eq(out.length(), 1)
  @debug.assert_eq(out[0].prob, 1.0)
  assert_false(out[0].acts)
}

///|
/// End-to-end regression: a recharging Pokemon that faints to end-of-turn
/// poison on the same turn the recharge flag was set must still be able to
/// send a replacement next turn. Before the fix, `per_side_attempt`
/// short-circuited the forced Switch to `acts=false`, which left the DP in
/// an illegal state with a dead active and no way to replace it.
test "attempt_turn_with_cache: forced switch after recharger faints to EOT" {
  // Active (A) holds Hyper Beam. Poisoned with 1 HP so the end-of-turn tick
  // after firing Hyper Beam reduces HP to 0 (clamp_zero) on the same turn
  // that the recharge flag gets set. Faster than the opponent to avoid a
  // speed-tie fan-out that would inflate `outs1.length()` past 1.
  let a_with_hb = mk_combatant_with_moves(mk_stat_pokemon("A", 200, 100, 120), [
    mk_move("hb", "ノーマル", @model.Special, 150, recharge=true),
  ])
  let b_with_mv = mk_combatant_with_moves(mk_stat_pokemon("B", 200, 100, 100), [
    mk_move("tackle", "ノーマル", @model.Physical, 40),
  ])
  let opp_with_idle = mk_combatant_with_moves(
    mk_stat_pokemon("Z", 300, 100, 60),
    [mk_move("idle", "ノーマル", @model.Status, 0)],
  )
  let my_team = [a_with_hb, b_with_mv]
  let opp_team = [opp_with_idle]
  // Turn 0 → 1: Active at 1 HP, poisoned. Hyper Beam lands → recharge flag
  // set post-hit; EOT poison tick kills active (1 HP - max/8 clamped to 0).
  let s0 : SwitchingGameState = {
    my_active: 0,
    opp_active: 0,
    my_hps: [1, 200],
    opp_hps: [300],
    my_ranks: [0, 0, 0, 0, 0],
    opp_ranks: [0, 0, 0, 0, 0],
    my_mega_used: false,
    opp_mega_used: false,
    my_megaed: [false, false],
    opp_megaed: [false],
    my_status: [@model.Poison, @model.None],
    opp_status: [@model.None],
    my_must_recharge: [false, false],
    my_crit_boost: [0, 0],
    opp_must_recharge: [false],
    opp_crit_boost: [0],
    my_item_consumed: [false, false],
    my_disguise_busted: [false, false],
    opp_item_consumed: [false],
    my_item_override: [],
    opp_item_override: [],
    opp_disguise_busted: [false],
    my_flinched: false,
    opp_flinched: false,
    my_confusion: 0,
    opp_confusion: 0,
    my_attract: 0,
    opp_attract: 0,
    my_bind: 0,
    opp_bind: 0,
    my_choice: -1,
    opp_choice: -1,
    my_two_turn: -1,
    opp_two_turn: -1,
    my_stall: 0,
    opp_stall: 0,
    my_protect: 0,
    opp_protect: 0,
    my_reflect: 0,
    opp_reflect: 0,
    my_light: 0,
    opp_light: 0,
    my_aurora: 0,
    opp_aurora: 0,
    my_stealth: 0,
    opp_stealth: 0,
    my_spikes: 0,
    opp_spikes: 0,
    my_toxic: 0,
    opp_toxic: 0,
    my_web: 0,
    opp_web: 0,
    my_perish: 0,
    opp_perish: 0,
    my_sub: 0,
    opp_sub: 0,
    my_fresh: None,
    opp_fresh: None,
    my_moves_used: [],
    opp_moves_used: [],
    weather: @model.Weather::None,
    weather_turns_left: 0,
    my_leech_seeded: [false, false],
    my_protean_locked: ["", ""],
    opp_leech_seeded: [false],
    opp_protean_locked: [""],
    my_wish_turns: -1,
    opp_wish_turns: -1,
    field: @model.Field::None,
    field_turns_left: 0,
    my_flash_fire: [],
    opp_flash_fire: [],
    my_traced: [],
    opp_traced: [],
    turn: 0,
    stat_herb_live: 0,
  }
  let outs1 = attempt_turn_with_cache(
    s0,
    UseMove(0),
    UseMove(0),
    my_team,
    opp_team,
    new_damage_cache(),
  )
  @debug.assert_eq(outs1.length(), 1)
  let (_, s1) = outs1[0]
  // Active died to the EOT poison tick but the recharge flag is still live
  // (set fresh this turn, so `clear_consumed_recharge` did not consume it).
  @debug.assert_eq(s1.my_hps[0], 0)
  @debug.assert_eq(s1.my_must_recharge[0], true)
  // alive_actions must now enumerate a forced Switch to slot 1.
  let forced = alive_actions(
    s1.my_active,
    s1.my_hps,
    my_team,
    s1.my_mega_used,
    must_recharge=s1.my_must_recharge[s1.my_active],
  )
  @debug.assert_eq(forced.length(), 1)
  match forced[0] {
    Switch(i) => @debug.assert_eq(i, 1)
    _ => abort("expected forced Switch(1) after active KO")
  }
  // Turn 1 → 2: the forced Switch must execute even though the dead slot's
  // recharge flag is still set. Previously this was short-circuited to a
  // no-op, leaving the side with a dead active and no legal follow-up.
  let outs2 = attempt_turn_with_cache(
    s1,
    Switch(1),
    UseMove(0),
    my_team,
    opp_team,
    new_damage_cache(),
  )
  @debug.assert_eq(outs2.length(), 1)
  let (_, s2) = outs2[0]
  // Switch completed: new active is slot 1, at full HP.
  @debug.assert_eq(s2.my_active, 1)
  assert_true(s2.my_hps[1] > 0)
  // Dead slot's stale recharge flag cleared by `clear_consumed_recharge`
  // (it was true at the start of turn 2).
  @debug.assert_eq(s2.my_must_recharge[0], false)
}
