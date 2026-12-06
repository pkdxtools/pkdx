///|
/// 急所 (Gen9) を payoff の期待ダメージに混ぜるための純粋な判定群。
///
/// 出典:
/// - 急所確率: Showdown `sim/battle-actions.ts` の `critMult` (gen9 =
///   [0, 24, 8, 2, 1])。急所ランクは 0..4 にクランプ（4 以上は必ず急所）。
/// - 技の急所ランク上昇: champout `rom-txt/usa/wazainfo_syn.json` の
///   「Critical-Hit Ratio Boost」本文と `masterdata/waza.json` の available = 1。
/// - 必ず急所: 同じ本文の「Always a critical hit.」（available = 1）。
/// - 特性: `tokuseiinfo_syn.json`（きょううん / カブトアーマー / シェルアーマー /
///   ひとでなし）。スナイパーは急所時に 2.25 倍（engine の atk ability final）。
/// - 道具: `iteminfo_syn.json`（ピントレンズ +1 / ながねぎ +2、カモネギ・ネギガナイト）。
/// - 状態: きあいだめ（+2、自分）/ ドラゴンエール（隣接の味方へ +1、受け手が
///   ドラゴンタイプなら +2）。Showdown では互いに排他 (`focusenergy` /
///   `dragoncheer` の onStart)。
///
/// champout に無い・available = 0 のものは入れない（あんこくきょうだ /
/// すいりゅうれんだ / ばちばちアクセル / おまじない / するどいツメ /
/// ラッキーパンチ）。いかりのつぼ（急所時に攻撃を +6）は急所の有無で状態が
/// 分岐するため平均混合では表せず、今回は入れない。
///
/// 急所キー（`crit_key`）は確率そのものを一意に決める小さな整数:
///   -1 = 確率 0（急所なし / 防がれる / `PKDX_NO_CRIT=1`）
///    0 = ランク 0 (1/24)、1 = ランク 1 (1/8)、2 = ランク 2 (1/2)
///    3 = 確率 1（ランク 3 以上 / 必中急所 / ひとでなし）
/// キャッシュは急所キーで分ける。キーに載せるのは確率を決める値だけ。

///|
/// 環境変数名。`PKDX_NO_CRIT=1` で急所確率を全部 0 にし、旧 (急所なし) の
/// 出力を再現する。回帰ハーネスの「急所なし経路が旧と一致する」確認用。
pub const NO_CRIT_ENV_VAR : String = "PKDX_NO_CRIT"

///|
/// 急所なし（確率 0）。
pub const CRIT_KEY_NONE : Int = -1

///|
/// 急所を混ぜてよい威力か。DB の威力 1 は可変威力・固定ダメージ・OHKO の占位値
/// （カウンター / ミラーコート / ちきゅうなげ / ジャイロボール など 24 技）で、
/// payoff は威力を解決しない。そこへ急所を混ぜると根拠のない値になるので、
/// 威力 1 は急所なし（旧挙動のまま）。実在する威力は 2 以上。
pub fn crit_eligible_power(power : Int) -> Bool {
  power > 1
}

///|
/// 確率 1。ランク 3 以上・必中急所・ひとでなし（毒相手）がここに入る。
pub const CRIT_KEY_ALWAYS : Int = 3

///|
/// 環境変数の読み取り結果。`None` は未読。プロセス内で 1 回だけ読む
/// （DP の内側ループで毎回 `getenv` しないため）。
let crit_env_enabled : Ref[Bool?] = { val: None }

///|
/// 急所を混ぜるか。`PKDX_NO_CRIT=1` のときだけ false。
pub fn crit_enabled() -> Bool {
  match crit_env_enabled.val {
    Some(b) => b
    None => {
      let b = match @env.get_env_var(NO_CRIT_ENV_VAR) {
        Some("1") => false
        _ => true
      }
      crit_env_enabled.val = Some(b)
      b
    }
  }
}

///|
/// テスト用。`Some(b)` で強制、`None` で環境変数を読み直す。
pub fn crit_override(v : Bool?) -> Unit {
  crit_env_enabled.val = v
}

///|
/// 技の急所ランク上昇 (+1)。champout の本文「1-stage Critical-Hit Ratio
/// Boost」かつ available = 1 の 16 件。必中急所 (`crit_always_move`) は含まない。
fn crit_move_bonus(name : String) -> Int {
  match name {
    "ゴッドバード" |
    "クラブハンマー" |
    "きりさく" |
    "クロスチョップ" |
    "ブレイズキック" |
    "エアカッター" |
    "リーフブレード" |
    "つじぎり" |
    "シャドークロー" |
    "サイコカッター" |
    "クロスポイズン" |
    "ストーンエッジ" |
    "ドリルライナー" |
    "ねらいうち" |
    "３ぼんのや" |
    "アクアカッター" => 1
    _ => 0
  }
}

///|
/// 必ず急所に当たる技（champout「Always a critical hit.」、available = 1）。
fn crit_always_move(name : String) -> Bool {
  match name {
    "やまあらし" | "こおりのいぶき" | "トリックフラワー" => true
    _ => false
  }
}

///|
/// 特性による急所ランク上昇（攻撃側）。きょううん +1。
fn crit_ability_bonus(ability : String) -> Int {
  match ability {
    "きょううん" => 1
    _ => 0
  }
}

///|
/// 受け手の特性で急所を防ぐ（`onCriticalHit: false`）。カブトアーマー /
/// シェルアーマー。かたやぶりは `defender_ability_for_move` で先に外す。
fn crit_blocking_ability(ability : String) -> Bool {
  match ability {
    "カブトアーマー" | "シェルアーマー" => true
    _ => false
  }
}

///|
/// ひとでなし: 毒 / もうどくの相手には必ず急所。
fn crit_always_vs_poison_ability(ability : String) -> Bool {
  ability == "ひとでなし"
}

///|
/// 道具による急所ランク上昇（攻撃側）。ピントレンズ +1。ながねぎは
/// カモネギ / ネギガナイトのとき +2。
fn crit_item_bonus(item : String, species : String) -> Int {
  match item {
    "ピントレンズ" => 1
    "ながねぎ" =>
      if species == "カモネギ" || species == "ネギガナイト" {
        2
      } else {
        0
      }
    _ => 0
  }
}

///|
/// ダブルのドラゴンエールが付与する値（受け手が Dragon なら 2、他は 1）。
pub fn dragon_cheer_boost(receiver_has_dragon : Bool) -> Int {
  if receiver_has_dragon {
    2
  } else {
    1
  }
}

///|
/// きあいだめの付与値。
pub const FOCUS_ENERGY_BOOST : Int = 2

///|
/// 攻撃 1 発の急所キー。
///
/// - `damaging`: 威力のある技のみ true（変化技は急所を持たない → NONE）。
/// - `boost`: 攻撃側の揮発（きあいだめ 2 / ドラゴンエール 1 か 2 / なし 0）。
/// - `def_ability` は `defender_ability_for_move` 通過後（かたやぶりで外れた
///   特性は防がない）。`def_poisoned` は毒 / もうどく。
///
/// 優先順: 無効化（急所なし） > 必中・ひとでなし（確率 1） > 合計ランク。
/// 必中は防がれる（`CriticalHit` イベントは必中にも効く）。
pub fn crit_key_for(
  damaging : Bool,
  mv_name : String,
  atk_ability : String,
  atk_item : String,
  atk_species : String,
  boost : Int,
  def_ability : String,
  def_poisoned : Bool,
) -> Int {
  if !crit_enabled() || !damaging {
    return CRIT_KEY_NONE
  }
  if crit_blocking_ability(def_ability) {
    return CRIT_KEY_NONE
  }
  if crit_always_move(mv_name) {
    return CRIT_KEY_ALWAYS
  }
  if def_poisoned && crit_always_vs_poison_ability(atk_ability) {
    return CRIT_KEY_ALWAYS
  }
  let total = crit_move_bonus(mv_name) +
    crit_ability_bonus(atk_ability) +
    crit_item_bonus(atk_item, atk_species) +
    boost
  if total >= 3 {
    CRIT_KEY_ALWAYS
  } else {
    total
  }
}

///|
/// 急所キーから急所率を返す。`-1` → 0、`0` → 1/24、`1` → 1/8、`2` → 1/2、
/// `3` 以上 → 1。Showdown gen9 `critMult` と一致させる。
pub fn crit_probability(key : Int) -> Double {
  if key < 0 {
    0.0
  } else if key == 0 {
    1.0 / 24.0
  } else if key == 1 {
    1.0 / 8.0
  } else if key == 2 {
    0.5
  } else {
    1.0
  }
}
