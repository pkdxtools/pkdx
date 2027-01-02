///|
/// Shared damage-calculation helpers used by the payoff layer
/// (`switching_game`, `team_monte_carlo`, `monte_carlo`). Hosts the 16-roll
/// mean-damage reduction and the canonical `DamageCalcInput` builder.

///|
/// Mean damage for scalar payoff callers (`monte_carlo`, `team_monte_carlo`,
/// `cli_nash.mean_damage_ratio`). Now delegates to `expected_damage` so that
/// chance-node moves (Random2to5 / TripleVariant) report the probability-
/// weighted mean over `variants[]` instead of the most-likely variant's
/// central value. ばけのかわ chip add-on / immune zero are handled inside
/// `expected_damage_variants`, so callers see a single coherent formula.
fn avg_damage(r : @model.DamageCalcResult) -> Double {
  expected_damage(r)
}

///|
/// Per-variant mean damage paired with the variant's probability. The
/// pair list sums to (probability, mean) over all chance-node outcomes
/// surfaced by the engine's hit-by-hit `variants[]` payload.
///
/// Immune は単一 0 エントリに畳む。ばけのかわは payoff 側で
/// disguise_active=false 固定 (build_input_with_ranks) なので
/// r.disguise_blocked は payoff 経路で立たない — 仮に立っていれば
/// engine がすでに chip を total_damages に加算済みなので追加処理は不要。
fn expected_damage_variants(
  r : @model.DamageCalcResult,
) -> Array[(Double, Double)] {
  if r.is_immune {
    return [(1.0, 0.0)]
  }
  let out : Array[(Double, Double)] = []
  for i = 0; i < r.variants.length(); i = i + 1 {
    let v = r.variants[i]
    let mut sum = 0
    for j = 0; j < v.total_damages.length(); j = j + 1 {
      sum = sum + v.total_damages[j]
    }
    let mean = sum.to_double() / v.total_damages.length().to_double()
    out.push((v.probability, mean))
  }
  out
}

///|
/// Probability-weighted expected damage. The single-turn payoff path
/// (cli_select / team_payoff) uses this to compute scalar payoffs
/// without expanding the game tree. Equal to avg_damage when there's
/// only one variant; for multi-variant moves it's the chance-node mean.
fn expected_damage(r : @model.DamageCalcResult) -> Double {
  let pairs = expected_damage_variants(r)
  let mut acc = 0.0
  for i = 0; i < pairs.length(); i = i + 1 {
    let (p, mean) = pairs[i]
    acc = acc + p * mean
  }
  acc
}

///|
/// ばけのかわ (Disguise) の初段ブロックを反映した 1 variant 分の mean damage。
///
/// 本家仕様: intact なミミッキュへの最初のダメージ技は初段被弾が無効化され、
/// 代わりに `chip` (= 最大HP/8 床) の固定ダメージで剥がれる。連続技は初段のみ
/// ブロックし 2 段目以降は通常どおり通る。
///
/// variant の 16 ロール累積総和 `s` (= `total_damages`) から初段 16 ロール `s0`
/// (= `hits[0].damage_per_roll`) を差し引き、残りを 16 で割って burn 補正を掛けた
/// のち `chip` を加算する (chip は特性由来の固定ダメージなので burn 半減しない)。
/// `hits` が空 (L2 由来などで per-hit 情報を持たない) 場合は全額ブロック扱い
/// (`s0 = s`) とし mean = chip に落とす。単発技では `s0 = s` なので (s - s0)/16 = 0、
/// mean = chip となる。
///
/// 初段減算は roll レベルで行うため小さなヘルパーに切り出してある。後続の
/// team_monte_carlo (MC rollout) 側の disguise 実装も同じロジックを再利用する。
fn disguise_reduced_mean(
  variant : @model.DamageVariant,
  category : @model.MoveCategory,
  atk_burn : Bool,
  chip : Int,
) -> Int {
  let mut s = 0
  for j = 0; j < variant.total_damages.length(); j = j + 1 {
    s = s + variant.total_damages[j]
  }
  let s0 = if variant.hits.is_empty() {
    s
  } else {
    let first = variant.hits[0].damage_per_roll
    let mut acc = 0
    for j = 0; j < first.length(); j = j + 1 {
      acc = acc + first[j]
    }
    acc
  }
  let reduced = if s - s0 > 0 { s - s0 } else { 0 }
  apply_burn_to_mean(reduced / 16, category, atk_burn) + chip
}

///|
/// Lv50 の最大 HP。HP プールの大きさ (初期 HP・HP 比の分母・満タン判定・
/// 最大 HP の割合で決まる量) はすべてこれを使う。`c.pokemon.hp` は種族値。
///
/// ダメージ計算が防御側に使う HP と同じ数: `actual_stats` があればその H
/// (`def_hp_override`)、無ければ防御側の既定 (無振り。Champions は SP0、
/// Standard は IV31・EV0)。メガは HP を変えない (`effective_combatant` が保つ)。
/// 種族値 0 以下 (欠けた入力・空きスロット) は 0 で、最初からひんし。
pub fn combatant_max_hp(c : Combatant) -> Int {
  match c.actual_stats {
    Some(arr) if arr.length() > 0 && arr[0] > 0 => arr[0]
    _ if c.pokemon.hp <= 0 => 0
    _ =>
      match c.stat_system {
        @model.Champions =>
          @damage.calc_def_stat_champions(c.pokemon.hp, is_hp=true)
        @model.Standard => @damage.calc_def_stat(c.pokemon.hp, is_hp=true)
      }
  }
}

///|
/// 行動順に使う Lv50 の素早さ。ランク・スカーフ・まひ・天候の特性はこの数に
/// 掛ける。`c.pokemon.spe` は種族値。
///
/// `actual_stats` の S があればそれ。無ければ種族値に `stat_points` の S
/// (無ければ 0) と `nature` (無ければ無補正) を入れて計算する。どちらも
/// 無ければ無振り・無補正で、Champions (SP0) も Standard (IV31・EV0) も
/// 種族値 + 20。メガ後の S は `effective_combatant` が決める。
/// 種族値 0 以下 (欠けた入力・空きスロット) は 0。
pub fn combatant_speed(c : Combatant) -> Int {
  match c.actual_stats {
    Some(arr) if arr.length() > 5 && arr[5] > 0 => arr[5]
    _ if c.pokemon.spe <= 0 => 0
    _ => {
      let pt = match c.stat_points {
        Some(p) if p.length() == 6 => p[5]
        _ => 0
      }
      let (num, den) = speed_nature_mult(c)
      speed_stat(c, c.pokemon.spe, pt, num, den)
    }
  }
}

///|
/// 種族値 `base` の S 実数値。Standard の IV は `ivs` の S (無ければ 31)。
fn speed_stat(
  c : Combatant,
  base : Int,
  pt : Int,
  num : Int,
  den : Int,
) -> Int {
  match c.stat_system {
    @model.Champions => @damage.calc_other_champions(base, pt, num, den)
    @model.Standard => {
      let iv = match c.ivs {
        Some(arr) if arr.length() == 6 => arr[5]
        _ => 31
      }
      @damage.calc_other_full(base, iv, pt, num, den)
    }
  }
}

///|
fn speed_nature_mult(c : Combatant) -> (Int, Int) {
  match c.nature {
    Some(n) => @model.nature_mult_int(n, @model.StatIndex::Spe)
    None => (1, 1)
  }
}

///|
/// 実数値の式。Standard の IV は `ivs` (無ければ 31 揃い)。
fn combatant_stat_model(c : Combatant) -> @damage.StatModel {
  match c.stat_system {
    @model.Champions => @damage.Champions
    @model.Standard => {
      let ivs : FixedArray[Int] = match c.ivs {
        Some(arr) if arr.length() == 6 =>
          [arr[0], arr[1], arr[2], arr[3], arr[4], arr[5]]
        _ => [31, 31, 31, 31, 31, 31]
      }
      @damage.Standard(ivs~)
    }
  }
}

///|
/// `actual_stats` は `[H, A, B, C, D, Spe]` 順の HABCDS 配列。engine.mbt の
/// `stat_resolution` と同じ分岐を payoff 層でも辿る:
///   - ボディプレス → 攻撃側 Def (index 2)
///   - Psyshock family (サイコショック / サイコブレイク / しんぴのつるぎ)
///       → 防御側 Def (2) を参照する特殊技
///   - 物理技   → 攻撃側 Atk (1)、防御側 Def (2)
///   - 特殊技   → 攻撃側 SpA (3)、防御側 SpD (4)
///
/// シェルアームズは payoff 層では補正済み stat を持たない段階で判定できない
/// ので、現状 Move.category (Special) のまま扱う。将来の PR で actual_stats
/// から動的選択する場合は `payoff/team_monte_carlo` 側で早期判定する。
fn attack_defense_stat_indices(mv : @model.Move) -> (Int, Int) {
  let is_physical = mv.category == @model.Physical
  let name = mv.name
  let is_body_press = name == "ボディプレス"
  let is_psyshock_family = name == "サイコショック" ||
    name == "サイコブレイク" ||
    name == "しんぴのつるぎ"
  let atk_idx = if is_body_press { 2 } else if is_physical { 1 } else { 3 }
  let def_idx = if is_psyshock_family { 2 } else if is_physical { 2 } else { 4 }
  (atk_idx, def_idx)
}

///|
/// Build a `DamageCalcInput` with the combatants' abilities/items/tera, the
/// given attacker/defender ranks, and the supplied weather and field.
/// Used as the canonical reference input for payoff computation.
///
/// Combatant が `nature` / `actual_stats` を保持しているとき、対応する
/// engine フィールドへ流し込む。欠損時は engine の legacy default
/// (攻撃側 max SP+性格 / 防御側 無投資) にフォールバックする。
///
/// `weather~` default is `Weather::None` so the ~13 existing fixtures and
/// the 1078-test baseline stay green without per-call churn while callers
/// are migrated to thread `state.weather` through the cache layer.
/// Stage F-3: `field~` mirrors `weather~` — default `Field::None` so the
/// pre-Stage-F fixtures stay green; production callers thread
/// `state.field` through the cache layer.
fn build_input_with_ranks(
  atk : Combatant,
  dfn : Combatant,
  mv : @model.Move,
  atk_rank : Int,
  def_rank : Int,
  weather? : @model.Weather = @model.Weather::None,
  field? : @model.Field = @model.Field::None,
  protean_consumed? : Bool = false,
  wall? : @model.Wall = @model.Wall::NoWall,
  critical? : Bool = false,
) -> @model.DamageCalcInput {
  let (atk_idx, def_idx) = attack_defense_stat_indices(mv)
  let atk_stat_override = match atk.actual_stats {
    Some(arr) => arr[atk_idx]
    None => 0
  }
  let def_stat_override = match dfn.actual_stats {
    Some(arr) => arr[def_idx]
    None => 0
  }
  let def_hp_override = match dfn.actual_stats {
    Some(arr) => arr[0]
    None => 0
  }
  {
    attacker: atk.pokemon,
    defender: dfn.pokemon,
    move_: mv,
    atk_ability: atk.ability,
    def_ability: defender_ability_for_move(atk.ability, dfn.ability),
    atk_item: atk.item,
    def_item: dfn.item,
    weather,
    field,
    tera_type: atk.tera_type,
    critical,
    atk_nature: atk.nature,
    def_nature: dfn.nature,
    atk_stat_override,
    def_stat_override,
    def_hp_override,
    atk_rank,
    def_rank,
    fainted_count: 0,
    is_double: false,
    stat_system: atk.stat_system,
    wall,
    screen_pierce: false,
    atk_status_condition: @model.StatusCondition::None,
    def_status_condition: @model.StatusCondition::None,
    atk_rank_up_count: 0,
    def_rank_up_count: 0,
    atk_hp_num: 2,
    atk_hp_den: 2,
    def_item_removable: knock_off_boosts(mv, dfn),
    multi_hit_mode: @model.MultiHit::Auto,
    disguise_active: false,
    // Protean/Libero ロック中 (`protean_consumed=true`) は attacker の type1 が
    // ロックタイプへ override 済み (effective_combatant)。engine の通常 STAB 経路が
    // 「ロックタイプ一致技に STAB」「ロックタイプで被弾」を担うため、engine 側の
    // Protean gate (二重 push) は止める。未ロック (false) なら発動技に engine が
    // STAB を push する (出てきて最初の攻撃挙動 = CLI 既定と一致)。
    protean_consumed,
    incoming: None,
  }
}

///|
/// 方策（greedy の技選択・`pkdx nash` の期待ダメージ比）用の期待ダメージ
/// （variant 加重平均、Double）。
///
/// 急所は `crit_key` を使う。呼び出し側は技・特性・道具から決まる静的な急所キー
/// (`attack_crit_key(..., 0, false)`) だけを渡す。きあいだめ・ドラゴンエールの揮発と
/// 防御側の毒は方策の評価では見ない（実ダメージ解決 `team_perform_attack` /
/// DP の `apply_hit` は見る）。burn も方策側では見ないのと同じ扱い。
///
/// 急所なし（`crit_key < 0`）は従来どおり。ばけのかわ intact は
/// `disguise_reduced_mean` の加重平均、それ以外は `avg_damage(r)`。急所ありは
/// 急所表を `crit_mixed_outcomes` でヒットごとに混ぜた outcome の加重平均。
fn policy_avg_damage(
  r : @model.DamageCalcResult,
  input : @model.DamageCalcInput,
  crit_key : Int,
  category : @model.MoveCategory,
  def_disguise_intact : Bool,
) -> Double {
  if r.is_immune {
    return 0.0
  }
  let p = crit_probability(crit_key)
  if p > 0.0 {
    let r_c = @damage.calc_damage({ ..input, critical: true })
    let outs = crit_mixed_outcomes(r, r_c, p, category, false, def_disguise_intact)
    let mut acc = 0.0
    for i = 0; i < outs.length(); i = i + 1 {
      acc = acc + outs[i].probability * outs[i].mean_damage.to_double()
    }
    acc
  } else if def_disguise_intact {
    let chip = r.defender_hp / 8
    let mut acc = 0.0
    for vi = 0; vi < r.variants.length(); vi = vi + 1 {
      let v = r.variants[vi]
      acc = acc + v.probability * disguise_reduced_mean(v, category, false, chip).to_double()
    }
    acc
  } else {
    avg_damage(r)
  }
}
