///|
/// sec5 番人テスト（ダブルの防御側ランク）。
///
/// base (f63d226) の `double_hit_parts` は防御側の段階を 0 で渡すので、防御側の
/// 段階を変えても HP が変わらない。ここは新しい API を使わず、`fresh_field` と
/// `write_ranks` で状態を作って `resolve_opening_turn` で 1 ターン解決する。
/// 精度 100・追加効果なしの技だけを使うので、確率分岐の失敗側に依らず HP は決まる。
/// 急所は `crit_override` で切る。常に急所になる技（こおりのいぶき）だけ急所を入れる。
/// `crit_override` は各 helper の中で戻し、assert は戻したあとに置く。

///|
fn drk_move(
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
fn drk_status() -> @model.Move {
  drk_move("ちょうはつ", "あく", @model.Status, 0)
}

///|
fn drk_zero() -> Array[Int] {
  [0, 0, 0, 0, 0]
}

///|
fn drk_mon(
  name : String,
  type1 : String,
  hp : Int,
  atk : Int,
  def_ : Int,
  spa : Int,
  spd : Int,
  spe : Int,
  mv : @model.Move,
  ability : String,
) -> Combatant {
  let pokemon : @model.Pokemon = {
    global_no: "0000",
    name_ja: name,
    name_en: name,
    type1,
    type2: "",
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
  with_pool_hp({
    pokemon,
    moves: [mv],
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
  })
}

///|
/// 攻撃側（technique 0 番）。HP 300、攻撃 200、特攻 200、素早さ 150。
fn drk_user(mv : @model.Move, ability : String) -> Combatant {
  drk_mon("User", "ノーマル", 300, 200, 100, 200, 100, 150, mv, ability)
}

///|
/// 防御側（相手左、狙う相手）。HP 600。
fn drk_foe() -> Combatant {
  drk_mon("Foe", "ノーマル", 600, 100, 100, 100, 100, 50, drk_status(), "")
}

///|
fn drk_phys() -> @model.Move {
  drk_move("たいあたり", "ノーマル", @model.Physical, 80)
}

///|
fn drk_spec() -> @model.Move {
  drk_move("ねっとう", "ほのお", @model.Special, 80)
}

///|
/// 味方左（user）、味方右（ally）、相手左（foe、狙う相手）、相手右（bench）。
/// 段階は `mine` / `left` / `right` で指定する。各段階は [A, B, C, D, S]。
fn drk_turn(
  cache : DoubleEvalCache,
  user : Combatant,
  foe : Combatant,
  mine : Array[Int],
  left : Array[Int],
  right : Array[Int],
) -> (Double, Int) {
  let ally = drk_mon("Ally", "ノーマル", 300, 60, 60, 60, 60, 30, drk_status(), "")
  let bench = drk_mon("Bench", "ノーマル", 300, 60, 60, 60, 60, 20, drk_status(), "")
  let my = [user, ally]
  let opp = [foe, bench]
  let state = fresh_field(my, opp)
  write_ranks(state, 0, mine)
  write_ranks(state, 2, left)
  write_ranks(state, 3, right)
  let targets = [[0], [0], [0], [0]]
  let (v, field) = resolve_opening_turn(
    cache, state, my, opp, targets, targets,
    Some(@doubles.UseOn(0, @doubles.FoeLeft)), None, None, None,
  )
  (v, field.opp_hp[0])
}

///|
/// 相手左の 1 ターン後の HP の減り。急所の有無は `crit_on` で切り替える。
fn drk_loss(
  user : Combatant,
  foe : Combatant,
  mine : Array[Int],
  left : Array[Int],
  right : Array[Int],
  crit_on : Bool,
) -> Int {
  crit_override(Some(crit_on))
  let (_, hp) = drk_turn(new_double_eval(), user, foe, mine, left, right)
  crit_override(None)
  combatant_max_hp(foe) - hp
}

///|
/// 相手左の段階だけを変えたときのターン終端値（HP 比）。急所なし。
fn drk_value(user : Combatant, foe : Combatant, left : Array[Int]) -> Double {
  crit_override(Some(false))
  let (v, _) = drk_turn(new_double_eval(), user, foe, drk_zero(), left, drk_zero())
  crit_override(None)
  v
}

///|
test "sec5 guard: a defender's Def -2 raises a physical hit" {
  let user = drk_user(drk_phys(), "")
  let foe = drk_foe()
  let base = drk_loss(user, foe, drk_zero(), drk_zero(), drk_zero(), false)
  let lowered = drk_loss(user, foe, drk_zero(), [0, -2, 0, 0, 0], drk_zero(), false)
  assert_true(lowered > base)
}

///|
test "sec5 guard: a defender's Def +2 lowers a physical hit" {
  let user = drk_user(drk_phys(), "")
  let foe = drk_foe()
  let base = drk_loss(user, foe, drk_zero(), drk_zero(), drk_zero(), false)
  let raised = drk_loss(user, foe, drk_zero(), [0, 2, 0, 0, 0], drk_zero(), false)
  assert_true(raised < base)
}

///|
test "sec5 guard: a defender's SpD +2 lowers a special hit" {
  let user = drk_user(drk_spec(), "")
  let foe = drk_foe()
  let base = drk_loss(user, foe, drk_zero(), drk_zero(), drk_zero(), false)
  let raised = drk_loss(user, foe, drk_zero(), [0, 0, 0, 2, 0], drk_zero(), false)
  assert_true(raised < base)
}

///|
test "sec5 guard: a special hit ignores the defender's Def stage, a physical hit its SpD stage" {
  let sp = drk_user(drk_spec(), "")
  let ph = drk_user(drk_phys(), "")
  let foe = drk_foe()
  let sp_base = drk_loss(sp, foe, drk_zero(), drk_zero(), drk_zero(), false)
  let sp_def = drk_loss(sp, foe, drk_zero(), [0, 2, 0, 0, 0], drk_zero(), false)
  let ph_base = drk_loss(ph, foe, drk_zero(), drk_zero(), drk_zero(), false)
  let ph_spd = drk_loss(ph, foe, drk_zero(), [0, 0, 0, 2, 0], drk_zero(), false)
  assert_true(sp_def == sp_base)
  assert_true(ph_spd == ph_base)
}

///|
test "sec5 guard: a critical hit ignores the defender's positive SpD stage" {
  let user = drk_user(drk_move("こおりのいぶき", "こおり", @model.Special, 60), "")
  let foe = drk_foe()
  let crit_zero = drk_loss(user, foe, drk_zero(), drk_zero(), drk_zero(), true)
  let crit_plain = drk_loss(user, foe, drk_zero(), drk_zero(), drk_zero(), false)
  // 常に急所になることを先に確かめる（急所が入らないと下の比較は意味を持たない）。
  assert_true(crit_zero > crit_plain)
  let crit_raised = drk_loss(user, foe, drk_zero(), [0, 0, 0, 2, 0], drk_zero(), true)
  assert_true(crit_raised == crit_zero)
}

///|
test "sec5 guard: a critical hit keeps the defender's negative SpD stage" {
  let user = drk_user(drk_move("こおりのいぶき", "こおり", @model.Special, 60), "")
  let foe = drk_foe()
  let crit_zero = drk_loss(user, foe, drk_zero(), drk_zero(), drk_zero(), true)
  let crit_lowered = drk_loss(user, foe, drk_zero(), [0, 0, 0, -2, 0], drk_zero(), true)
  assert_true(crit_lowered > crit_zero)
}

///|
test "sec5 guard: せいなるつるぎ ignores the defender's positive Def stage" {
  let user = drk_user(drk_move("せいなるつるぎ", "かくとう", @model.Physical, 80), "")
  let foe = drk_foe()
  let base = drk_loss(user, foe, drk_zero(), drk_zero(), drk_zero(), false)
  let raised = drk_loss(user, foe, drk_zero(), [0, 2, 0, 0, 0], drk_zero(), false)
  assert_true(raised == base)
}

///|
test "sec5 guard: せいなるつるぎ keeps the defender's negative Def stage" {
  let user = drk_user(drk_move("せいなるつるぎ", "かくとう", @model.Physical, 80), "")
  let foe = drk_foe()
  let base = drk_loss(user, foe, drk_zero(), drk_zero(), drk_zero(), false)
  let lowered = drk_loss(user, foe, drk_zero(), [0, -2, 0, 0, 0], drk_zero(), false)
  assert_true(lowered > base)
}

///|
test "sec5 guard: サイコショック reads the defender's Def stage" {
  let user = drk_user(drk_move("サイコショック", "エスパー", @model.Special, 80), "")
  let foe = drk_foe()
  let base = drk_loss(user, foe, drk_zero(), drk_zero(), drk_zero(), false)
  let lowered = drk_loss(user, foe, drk_zero(), [0, -2, 0, 0, 0], drk_zero(), false)
  assert_true(lowered > base)
}

///|
test "sec5 guard: サイコショック ignores the defender's SpD stage" {
  let user = drk_user(drk_move("サイコショック", "エスパー", @model.Special, 80), "")
  let foe = drk_foe()
  let base = drk_loss(user, foe, drk_zero(), drk_zero(), drk_zero(), false)
  let spd_lowered = drk_loss(user, foe, drk_zero(), [0, 0, 0, -2, 0], drk_zero(), false)
  let own_spd_lowered = drk_loss(user, foe, [0, 0, 0, -2, 0], drk_zero(), drk_zero(), false)
  assert_true(spd_lowered == base)
  assert_true(own_spd_lowered == base)
}

///|
test "sec5 guard: the attacker's てんねん masks the defender's stages" {
  let user = drk_user(drk_phys(), "てんねん")
  let foe = drk_foe()
  let base = drk_loss(user, foe, drk_zero(), drk_zero(), drk_zero(), false)
  let lowered = drk_loss(user, foe, drk_zero(), [0, -2, 0, 0, 0], drk_zero(), false)
  assert_true(lowered == base)
}

///|
test "sec5 guard: body press reads the defender's Def stage" {
  let user = drk_user(drk_move("ボディプレス", "かくとう", @model.Physical, 70), "")
  let foe = drk_foe()
  let base = drk_loss(user, foe, drk_zero(), drk_zero(), drk_zero(), false)
  let lowered = drk_loss(user, foe, drk_zero(), [0, -2, 0, 0, 0], drk_zero(), false)
  assert_true(lowered > base)
}

///|
test "sec5 guard: the double hit equals the single engine at the same defender rank" {
  let phys_user = drk_user(drk_phys(), "")
  let spec_user = drk_user(drk_spec(), "")
  let psy = drk_move("サイコショック", "エスパー", @model.Special, 80)
  let psy_user = drk_user(psy, "")
  let foe = drk_foe()
  let d_m2 = drk_loss(phys_user, foe, drk_zero(), [0, -2, 0, 0, 0], drk_zero(), false)
  let d_p2 = drk_loss(phys_user, foe, drk_zero(), [0, 2, 0, 0, 0], drk_zero(), false)
  let s_m2 = drk_loss(spec_user, foe, drk_zero(), [0, 0, 0, -2, 0], drk_zero(), false)
  let p_m2 = drk_loss(psy_user, foe, drk_zero(), [0, -2, 0, 0, 0], drk_zero(), false)
  assert_true(d_m2 == compute_mean_damage(phys_user, foe, drk_phys(), 0, -2))
  assert_true(d_p2 == compute_mean_damage(phys_user, foe, drk_phys(), 0, 2))
  assert_true(s_m2 == compute_mean_damage(spec_user, foe, drk_spec(), 0, -2))
  assert_true(p_m2 == compute_mean_damage(psy_user, foe, psy, 0, -2))
}

///|
test "sec5 guard: one cache keeps different defender stages apart" {
  let user = drk_user(drk_phys(), "")
  let foe = drk_foe()
  crit_override(Some(false))
  let cache = new_double_eval()
  let (_, hp_zero) = drk_turn(cache, user, foe, drk_zero(), drk_zero(), drk_zero())
  let (_, hp_lowered) = drk_turn(cache, user, foe, drk_zero(), [0, -2, 0, 0, 0], drk_zero())
  crit_override(None)
  assert_true(hp_lowered < hp_zero)
}

///|
test "sec5 guard: a lowered defender Def raises the turn value" {
  let user = drk_user(drk_phys(), "")
  let foe = drk_foe()
  let v_zero = drk_value(user, foe, drk_zero())
  let v_lowered = drk_value(user, foe, [0, -2, 0, 0, 0])
  assert_true(v_lowered > v_zero)
}

///|
test "sec5 guard: only the targeted foe's stages count" {
  let user = drk_user(drk_phys(), "")
  let foe = drk_foe()
  let base = drk_loss(user, foe, drk_zero(), drk_zero(), drk_zero(), false)
  let other_foe = drk_loss(user, foe, drk_zero(), drk_zero(), [0, -2, 0, 0, 0], false)
  assert_true(other_foe == base)
}

///|
test "sec5 guard: the user's own Def stage does not change its normal physical hit" {
  let user = drk_user(drk_phys(), "")
  let foe = drk_foe()
  let base = drk_loss(user, foe, drk_zero(), drk_zero(), drk_zero(), false)
  let own_lowered = drk_loss(user, foe, [0, -2, 0, 0, 0], drk_zero(), drk_zero(), false)
  assert_true(own_lowered == base)
}

///|
test "sec5 guard: シェルアームズ's defender side follows the engine's physical choice" {
  // 攻撃 200 × 相手の特防 100 > 特攻 60 × 相手の防御 100 なので、エンジンは物理で
  // 防御値を使う。防御側の段階は防御 (B) を読み、特防 (D) は読まない。
  let sa = drk_move("シェルアームズ", "どく", @model.Special, 90)
  let user = drk_mon("User", "ノーマル", 300, 200, 100, 60, 100, 150, sa, "")
  let foe = drk_foe()
  let base = drk_loss(user, foe, drk_zero(), drk_zero(), drk_zero(), false)
  let def_lowered = drk_loss(user, foe, drk_zero(), [0, -2, 0, 0, 0], drk_zero(), false)
  let spd_lowered = drk_loss(user, foe, drk_zero(), [0, 0, 0, -2, 0], drk_zero(), false)
  assert_true(def_lowered > base)
  assert_true(spd_lowered == base)
  assert_true(def_lowered == compute_mean_damage(user, foe, sa, 0, -2))
}
