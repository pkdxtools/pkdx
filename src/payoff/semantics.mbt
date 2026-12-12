///|
/// SwitchingGame DP の turn_limit。3 体選出なので最低 3 ターンは必要。
/// 5 は「素の `switching_game` で実用的に完走しつつ、3 体落としきる
/// 短期決着パスを十分カバーする」既定値。多技構成では tl=4 以上で
/// 急激に重くなるため、長期戦評価は `switching_game:<N>` で個別指定
/// する運用とする。
pub const DP_TURN_LIMIT : Int = 5

///|
/// MC screening rollout の turn_limit。screening は足切り用なので
/// 決着を待たず、5 ターン程度で HP ratio 差に収束させる。
pub const MC_TURN_LIMIT : Int = 5

///|
/// `pkdx select` の auto-screening 閾値。`SwitchingGame(N)` のまま DP が
/// 走ると 60×60 のマトリクス (`combinations_with_lead(6, 3)` の lead-aware
/// 列挙) 全セルで 4 ターン以上の先読みが必要になり、状態異常実装以降は
/// 確率ファンアウト (まひ 12.5% / 命中率 / 状態付与 chance) により DP 分岐数が
/// 倍増するため、この turn_limit 以上で自動的に `ScreenedSwitchingGame` に
/// フォールバックする。`screened_switching_game:...` を明示指定したときは
/// この閾値を無視してユーザー指定をそのまま使う。
pub const AUTO_SCREEN_TURN_LIMIT : Int = 4

///|
/// Auto-upgrade 時の既定 MC trials。`.claude/skills/nash/SKILL.md` の
/// チューニングガイド (1000 trials × 3600 セル = 60×60 lead-aware) と揃える。
pub const AUTO_SCREEN_TRIALS : Int = 1000

///|
/// Auto-upgrade 時の既定 MC seed (再現性担保)。
pub const AUTO_SCREEN_SEED : UInt64 = 42

///|
/// Auto-upgrade 時の既定 keep_top_quantile。
/// `combinations_with_lead(6, 3)` = 60 selections × 0.3 → 18 retained で
/// Nash support を十分カバーする下限 (lead-aware 列挙では同じメンバー集合
/// でも先頭違いがそれぞれエントリになるため、support サイズは旧 20-row
/// 時代より大きめ)。
pub const AUTO_SCREEN_KEEP_TOP : Double = 0.3

///|
/// `format=double` で `team_payoff_model` を省略したときの `double_dp` の
/// `turn_limit`。#256 後の 90×90（debug、技を持たない計測チーム）は、
/// 範囲技の深さ 1 が 5.9 秒、単体技の深さ 1 が 21 秒。深さ 2 は範囲技で
/// 133 秒、単体技は 1 行が 12 秒を超えるため外挿で約 29 分。既定は深さ 1。
pub const DOUBLE_DEFAULT_DP_TURN_LIMIT : Int = 1

///|
/// Team-level payoff model for converting Pokemon team matchups into zero-sum
/// selection matrices.
///
/// - `SwitchingGame(turn_limit)` evaluates each (selection, selection) cell as
///   an extensive-form game with switching (precise, deterministic). CLI 既定は
///   `DP_TURN_LIMIT` (5)。`switching_game:<N>` で個別に上書き可能。
/// - `ScreenedSwitchingGame(mc_trials, mc_seed, keep_top_quantile)` runs a
///   team-level Monte Carlo screening pass (rollout turn limit
///   `MC_TURN_LIMIT` = 5) over the full selection matrix, prunes rows/columns
///   below `keep_top_quantile` (by mean screening value), then evaluates only
///   the retained sub-matrix with SwitchingGame DP (`DP_TURN_LIMIT`).
///   `keep_top_quantile >= 1.0` short-circuits to the plain SwitchingGame path.
/// - `DoubleTurnGame(AllTargets)` はダブルの 1 ターン。先発 2 体の同時行動を
///   Nash で評価し、終端は HP 比。選出は `double_brings` の 90 行。
///   シングルの SwitchingGame とは別経路。
/// - `DoubleTurnGame(Rollout(trials, seed, turn_limit))` は同じ同時行動行列の
///   終端を、先発 1 ターンを含めて `turn_limit` ターン先までのモンテカルロ
///   期待値にする。CLI は `double_rollout:<trials>:<seed>:<turn_limit>`。
/// - `DoubleTurnGame(Exact(turn_limit))` は同じ選出を、数ターンの厳密 DP で
///   評価する。各ノードの同時行動行列で Nash を解き、`turn_limit` で HP 比に
///   する。CLI は `double_dp:<turn_limit>`。`turn_limit <= 1` は `AllTargets`
///   と同じ 1 ターン。
pub(all) enum DoubleTurnMode {
  AllTargets
  Rollout(Int, UInt64, Int)
  Exact(Int)
} derive(Debug, Eq)

///|
pub extend DoubleTurnMode with Debug::{to_repr}

///|
pub extend DoubleTurnMode with Eq::{not_equal, equal}

///|
pub(all) enum TeamPayoffModel {
  SwitchingGame(Int)
  ScreenedSwitchingGame(Int, UInt64, Double, Int)
  DoubleTurnGame(DoubleTurnMode)
} derive(Debug, Eq)

///|
pub extend TeamPayoffModel with Debug::{to_repr}

///|
pub extend TeamPayoffModel with Eq::{not_equal, equal}

///|
/// A single-Pokemon combatant with moves and equipment. The underlying
/// `Pokemon` carries base stats; `stat_system` controls Lv50 stat realisation
/// (Standard EV252/IV31 or Champions SP).
///
/// `nature` / `actual_stats` は team-builder (またはユーザー) が実数値・
/// 性格を確定させている場合のみ `Some`。`actual_stats` は 6 要素 (H/A/B/C/D/Spe)
/// の Lv50 実数値。damage engine の `atk_nature` / `def_nature` /
/// `atk_stat_override` / `def_stat_override` / `def_hp_override` へ流し込まれる
/// ため、select は base_stats + 既定投資ではなく、ユーザーの実構築そのままの
/// 打点を評価できる。両方 `None` のときは従来どおり engine デフォルト
/// (攻撃側 max SP+性格 / 防御側 無投資) にフォールバックする。
///
/// `stat_points` は 6 要素 (H/A/B/C/D/Spe) の SP (Champions) / EV (Standard)。
/// pre-mega の base_stats から `actual_stats` を再現できる「振り」そのもの。
/// メガ進化で base が変わると pre-mega `actual_stats` がそのまま使えなくなる
/// ため、`effective_combatant` がここから post-mega 実数値を再計算する。
///
/// `ivs` は Standard format 専用の 6 要素 IV 配列 (Champions は IV 廃止のため
/// 無視)。post-mega 実数値の再計算時に必要で、欠損時は 31 揃い (= 完璧個体)
/// を仮定する。ユーザーが敢えて 0 Atk 特殊アタッカーや 0 Spe トリルなど
/// 非 31 IV で組んだとき、ここを通さないと post-mega の stat が勝手に 31 IV
/// 基準にずれる。
pub(all) struct Combatant {
  pokemon : @model.Pokemon
  moves : Array[@model.Move]
  ability : String
  item : String
  tera_type : String
  stat_system : @model.StatSystem
  // メガ進化後のステータス差分。`None` なら mega 不可。`Some(_)` なら
  // `SwitchingGame` の `Mega` アクションで mega_form 値に切り替わる。
  mega_form : @model.MegaForm?
  nature : @model.Nature?
  stat_points : Array[Int]?
  actual_stats : Array[Int]?
  ivs : Array[Int]?
  // メロメロ用。未指定の構築は Gender::Unknown。性別不明の種族以外は、
  // 名前の固定性別 (`resolve_gender`) より明示が優先する。
  gender : Gender
} derive(Debug)

///|
pub extend Combatant with Debug::{to_repr}

///|
pub suberror PayoffError {
  EmptyCombatants
  EmptyMoves(String)
  UnsupportedFormat(String)
  // Subprocess fan-out failure (exit code, signal/timeout, or missing
  // output file). The string preserves the originating shard's identity
  // and failure mode so CLI users do not see a misleading "empty
  // combatants" message for a transport-layer error.
  ShardError(String)
  ScreeningNashError(String)
} derive(Debug)

///|
pub extend PayoffError with Debug::{to_repr}
