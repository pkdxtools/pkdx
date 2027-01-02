# TeamPayoffModel 仕様と選択基準

`pkdx select` が受け取る `team_payoff_model` の選択肢と設計根拠。旧 pairwise 系 (`Best1v1` / `NashResponses` / `MonteCarloSim(pairwise)`) は 2026-04 に全廃し、team-level の 2 択に統一した。

## 共通仕様

- すべて team-level (選出 3v3 を直接評価するモデルのみ)
- 戻り値は `[-1, +1]` (own 視点の Nash value)
- Single 専用 (3 体選出)。Double は現時点で未対応
- `damage_utils.mbt` は公開 API を持たず、`avg_damage` / `build_input_with_ranks` の内部ヘルパーのみ残存
- 急所は期待値に混ぜる（シングル・ダブル。`PKDX_NO_CRIT=1` で全部 0% にして旧挙動を再現できる）。急所率は Showdown gen9 の `critMult` [24, 8, 2, 1] で、急所キー -1 / 0 / 1 / 2 / 3 は確率 0 / 1/24 / 1/8 / 1/2 / 1（`critical.mbt` の `crit_probability`）。急所ランクの入るもの（champout `wazainfo_syn.json` の本文と `available = 1`）: 技 +1 が 16 件（ゴッドバード・クラブハンマー・きりさく・クロスチョップ・ブレイズキック・エアカッター・リーフブレード・つじぎり・シャドークロー・サイコカッター・クロスポイズン・ストーンエッジ・ドリルライナー・ねらいうち・３ぼんのや・アクアカッター）、必ず急所 3 件（やまあらし・こおりのいぶき・トリックフラワー）、特性 きょううん +1 / スナイパー（急所時さらに 1.5 倍、計 2.25 倍）/ カブトアーマー・シェルアーマー（急所を防ぐ）/ ひとでなし（毒・もうどくの相手に必ず急所）、道具 ピントレンズ +1 / ながねぎ +2（カモネギ・ネギガナイト）、状態 きあいだめ（自分に +2）/ ドラゴンエール（ダブルで隣接の味方に +1、受け手がドラゴンタイプなら +2）。きあいだめとドラゴンエールは排他（受け手が既に付いていれば失敗、Showdown `focusenergy` / `dragoncheer`）。揮発は交代で出ていく側から消える。アリースイッチは急所ブーストを体と一緒に入れ替える（`swap_allies`）。ヒットごとに独立に急所判定し、各ヒットの 16 ロール平均を `p × 急所 + (1 − p) × 通常` で混ぜる（ヒット数の分岐は保つ）。DP は variant の整数平均、MC は攻撃ごとに急所を 1 回引く（p > 0 のときだけ乱数を消費。連続技は全発に共通の 1 回で、期待値は DP のヒット別混合と一致する）。急所の有無で MC の乱数列が変わるため、自動スクリーニング（`SwitchingGame` の `turn_limit ≥ 4`、`AUTO_SCREEN_TURN_LIMIT`）の保持集合は急所の有無で入れ替わり得る（回帰 B の rest_only・yawn_spore で確認。根の値は一致した）。KO の扱い: DP の KO 判定は既存どおり平均ダメージの閾値（急所も平均に混ざった後で判定する）。急所の KO 確率の混合（急所で KO / 通常で KO の重み付け）は MC（急所の抽選 → ロールの抽選）で出る。DP で急所を枝分けすると、急所率 > 0 の攻撃ごとに分岐が 2 倍になるため、平均混合にして分岐数を保った。急所は壁・負のランク（攻撃）・正のランク（防御）を外す（エンジン既存）。やけどは混ぜたあとも物理だけ半減。ばけのかわ intact は混ぜたあとに初段 0 + chip。入れないもの: いかりのつぼ（急所で攻撃 +6。急所の有無で状態が分岐し、平均混合では表せない）、するどいツメ・ラッキーパンチ（champout に無い）、あんこくきょうだ・すいりゅうれんだ・ばちばちアクセル・おまじない（available = 0 または champout に無い）、威力 1 の占位値の技（カウンター・ミラーコート・メタルバースト・ほうふく・ちきゅうなげ・ジャイロボール など champions.db の威力 1 の 24 技。可変威力・固定ダメージ・OHKO で、payoff は威力を解決しない。`crit_eligible_power` が威力 2 以上だけを通す）、混乱の自傷（急所なし）、方策の評価（greedy の技選択・`pkdx nash` の期待ダメージ比）は急所の静的要素（技・特性・道具）だけを見て、きあいだめ・ドラゴンエール・毒は見ない。キャッシュ: L1 の `DamageKey` / `DoubleMeanKey` は急所キーを持つ。L2 (sqlite) は従来どおり通常 16 ロール表だけを書き、急所表は書かない（ヒット別の平均が無いと混ぜられないため）。payoff の L2 キーは変えていない。ただし `pkdx damage --critical`（CLI）は同じ永続キャッシュを使い、スナイパーの急所補正（×1.5）で旧エントリの値が変わるため、`SCHEMA_VERSION` を 10 に上げて一括 invalidate した（`173dd16`）。DP のメモ化キーは急所ブーストを持つ（シングルは `SwitchingGameState` の Hash に含まれ、ダブルは `DoubleDpKey.cr`）。ブーストだけが違う状態を同じキーに載せると、きあいだめ後の値が前の状態に混ざる。

## SwitchingGame (TeamPayoffModel)

### enum

```moonbit
TeamPayoffModel {
  SwitchingGame(Int)                                  // DP turn_limit (既定 DP_TURN_LIMIT = 5、`switching_game:<N>` で上書き可)
  ScreenedSwitchingGame(Int, UInt64, Double, Int)     // trials, seed, keep_top, refine_turn_limit (MC turn_limit = MC_TURN_LIMIT (5)、refine 既定 5)
}
```

DP turn_limit 既定は 5 (3 体選出の最短決着 3 ターン以上を十分カバーしつつ、素の `switching_game` が多技構成でも実用時間で完走するライン)。長期戦評価が必要なら `switching_game:<N>` で個別上書きする。MC screening rollout は定数 `MC_TURN_LIMIT` = 5 (足切り用の粗い評価)。team-level の extensive-form ゲーム木として評価する。

### 状態空間

```moonbit
SwitchingGameState {
  my_active : Int            // 0..N
  opp_active : Int
  my_hps : Array[Int]        // 長さ N
  opp_hps : Array[Int]
  my_ranks : Array[Int]      // 長さ 7: [A, B, C, D, S, Acc, Eva]、active のランクのみ追跡
  opp_ranks : Array[Int]     // 長さ 7、交代でリセット
  turn : Int                 // 0..DP_TURN_LIMIT
} derive(Show, Eq, Hash)
```

`HashMap[SwitchingGameState, Double]` (`StateCache`) に値を memoize。ランクは `[-2, +2]` にクランプして状態爆発を抑える（通常攻略で支配的な範囲を保ちつつ、±2 の飽和で `からをやぶる` 等の混合ランクアップを表現可能）。例外: まけんき / かちき と、ランクを上げる吸収特性（そうしょく / ひらいしん / よびみず / でんきエンジン）の所持者のランクだけは実機どおり `[-6, +6]` で追跡する（`ability_tracks_full_stages` → `clamp_rank_for`、下記「まけんき / かちき」節と「吸収特性」節）。ランクはダメージ計算（`atk_rank` / `def_rank` 経由で `(2+|r|)/2` / `2/(2+|r|)` の乗数）と先制順序（実効素早さ）に反映される。

### Action space

action は `ActionKind { UseMove(Int) | Switch(Int) | Mega(Int) | SelfSwitch(Int, Int) | MegaSelfSwitch(Int, Int) }`:

- `UseMove(i)`: active pokemon の i 番目 move を使う (power=0 を含む全 move、ただし active が KO されている場合は除外)
- `Switch(i)`: alive かつ active 以外の i 番目 pokemon に交代
- `SelfSwitch(i, bench)` / `MegaSelfSwitch(i, bench)`: とんぼがえり / ボルトチェンジ / クイックターン / すてゼリフ / バトンタッチ。生きている控えがあるとき、技の代わりに控えごとの行動になる。とんぼがえり系とバトンタッチは交代できるときだけ。すてゼリフはバインド中でも出す。命中して使用者が生き残ったあと `bench` へ出る。すてゼリフは相手の攻撃と特攻の boost が成功したときだけ出る（クリアボディ・下限・まもる・ぼうおんでは出ない。まけんき / かちきは低下が乗るので出る）。バトンタッチは長さ 7 のランクと、こんらん・ほろび・やどりぎ・急所ブーストを渡す。まもるはバトンタッチを防がない。入場の設置・いかく・トレース・しろいハーブは `Switch` と同じ。外れ・タイプ無効・吸収・使用者のひんしでは出ない。控えがいない、反動待ち、溜め中は `UseMove` / `Mega` のまま。ダブルは `UseSwitch` / `UseOnSwitch` / `MegaSwitch` / `MegaOnSwitch` で、とんぼがえり / ボルトチェンジ / クイックターン / すてゼリフ / バトンタッチを扱う（バトンタッチが渡すのはダブルにある長さ 7 のランク・こんらん・急所ブースト）
- 強制交代（行動は `UseMove` / `Mega` のまま）: ドラゴンテール / ともえなげ / ふきとばし / ほえる。命中して対象が生き残り、生きている控えがいるとき、対象をその控えの一様分布で入れ替える。DP は chance node、MC は一様乱択。入場は `Switch` と同じ。外れ・まもる・タイプ無効・対象のひんしでは出ない。控えが無ければ起きない。先に強制交代された側は、そのターンのまだ出していない技を出さない。ダブルも同じ命中後強制交代をする（対象は当たった相手スロット。入れ替え先は相手側の生きている控えで、もう一方の相手スロットにいる控えは出さない。入場は `set_slot_squad` のあと設置といかく。同じターンの後の行動は交代後のスロットを見る）

active 自身が HP=0 の場合は forced switch のみ。

### Transition

- **交代 vs 交代**: 両者 active 更新、ランクを `[0, 0, 0, 0, 0, 0, 0]` にリセット、damage なし、turn+1
- **交代 vs 技**: 交代側 active 更新 / ランクリセット、技側は新しい active に damage (新しいランク=0 で計算)。技側の自己積み効果も適用
- **技 vs 技**: 優先度→実効素早さ (`turn_order_sign`) で先攻決定して逐次解決
  - 優先度は `move.priority` を直接参照 (例: しんそく=+2, バレットパンチ=+1)
  - 実効素早さは Lv50 の素早さ (`combatant_speed`) に Spe ランク (`effective_speed(spe, rank)`)、未消費のこだわりスカーフ (1.5 倍)、まひ (1/2) の順に掛けた数。`spe` / `base_stats.s` は種族値で、そのままは比べない
  - `combatant_speed`: `actual_stats` の S があればそれ。無ければ種族値に `stat_points` の S（無ければ 0）と `nature`（無ければ無補正）を入れて Lv50 の式で計算する（Standard の IV は `ivs`、無ければ 31）。どれも無ければ無振り・無補正で、Champions（SP0）も Standard（IV31・EV0）も種族値 + 20（ダメージ計算の防御側既定と同じ数）。種族値 0 以下は 0
  - メガ後はメガの種族値の S に同じ振り。`stat_points` と `nature` があれば再計算する。どちらかが無く `actual_stats` の S があるときは、S から性格補正を外した数にメガの種族値との差を足して補正を掛け直す（振りは補正の前に種族値へ足されるので、性格が分かっていれば再計算と同じ数）。性格も無ければ S が無補正で届く範囲（無振り〜最大振り）なら無補正、上なら 1.1、下なら 0.9 とみなす。`actual_stats` の S も無ければメガの種族値から `combatant_speed` の既定で計算する
  - 同じ素早さを MC (`turn_order_sign`)、ダブル (`double_actor_speed_at`)、ほろびのうたの終了順、トレースの登場順、カウンター系の後手確率 (`compute_p_slow`、ランク 0) が使う
  - 先攻 attack → defender HP 減算 → 先攻の積み技効果を反映 → KO 判定 → 後攻 alive なら attack / 積み効果
  - 先制 KO の場合、後攻の action は実行されない (リアル戦闘準拠)
  - 優先度・実効素早さが完全一致 (`turn_order_sign = 0`) のときは両者同時に damage を適用

### 積み技 (ランク補正)

`move.stat_effects` が `[(stat_idx, delta), ...]` の形で載っている技 (DB の `move_meta` テーブルから populate) は、使用者のランクベクトルを `clamp_rank_for` (`[-2, +2]`。所持者がまけんき / かちき / そうしょく / ひらいしん / よびみず / でんきエンジン なら `[-6, +6]`) しながら更新する。`pkdx_patch/002_move_meta/data.json` に収録済みの主要な積み技: `つるぎのまい` (A+2), `りゅうのまい` (A+1/S+1), `めいそう` (C+1/D+1), `わるだくみ` (C+2), `てっぺき` (B+2), `ちょうのまい` (C+1/D+1/S+1), `からをやぶる` (A+2/C+2/S+2/B-1/D-1), `ロックカット` / `こうそくいどう` (S+2)。未登録名はデフォルトで効果なし — 追加は `data.json` に行を 1 つ足して `./setup.sh` を走らせれば反映される。

### Terminal value

`turn_limit` 到達時、または片側全滅:

- my 全滅 → `-1.0`
- opp 全滅 → `+1.0`
- 両側生存 + turn ≥ turn_limit → `(my_ratio - opp_ratio) / 2 ∈ [-1, +1]` (clamp)
  - `hp_ratio = Σ (hp_i / max_hp_i) / N`
  - `max_hp_i` と初期 HP は `combatant_max_hp`（Lv50 の最大 HP）。`actual_stats` があればその H、無ければダメージ計算の防御側既定と同じ無振りの HP（Champions は SP0、Standard は IV31・EV0）。`hp` / `base_stats.h` は種族値で、そのままは使わない（例: カバルドン 種族値 108 → 183）。メガシンカで変わらない

### 再帰式

```
value(state, ..., cache, stats):
  match terminal_value(state, ..., turn_limit) {
    Some(v) => return v
  }
  if cache.has(state): stats.hits++; return cache[state]
  stats.misses++
  A = alive_actions(my_active, my_hps, my_team)
  B = alive_actions(opp_active, opp_hps, opp_team)
  M[i][j] = value(transition(state, A[i], B[j], ...), ...)  // 再帰
  v = solve_zero_sum(M).value
  cache[state] = v
  return v
```

### 計算量・推奨値

実到達 state は damage が整数刻みで離散化されるため有限。ランク (`my_ranks` / `opp_ranks`) は `[-2, +2]` に丸めて状態空間を抑える（まけんき / かちき / そうしょく / ひらいしん / よびみず / でんきエンジン の所持者のみ `[-6, +6]`）。`ValueStats.cached_states` で memoize 済みの固有状態数を取得可能。

**状態空間実測** (合成データ、各ポケモン 1 技):

| 構成 | turn_limit | cached_states | hits/misses | 推定メモリ |
|---|---|---|---|---|
| 2v2 ノーマル統一 HP200 | 20 | 113,295 | 2.0:1 | ~23 MB |
| 3v3 多型 HP150 | 5 | 2,664 | 0.66:1 | ~0.5 MB |

メモリ推定: `cached_states × ~200 bytes/state` (SwitchingGameState struct + HashMap overhead + Double value)。2v2 turn_limit=20 で ~23 MB に収まり、6v6 の選出 1 セル (3v3) でメモリ爆発は発生しない。ただし 3v3 turn_limit=20 は状態数が指数的に増加するため、実データでの計測が必要 (bit issue #a9de372d task B)。6v6 実データでの実測: turn_limit=1 は 1 秒未満、turn_limit=2 は 2 秒前後、turn_limit=3 は 40 秒前後で完走する (bit issue #38912f7b task C で pure-saddle fast path + node-level αβ-pruning 投入後)。turn_limit=4 以上は 5 分タイムアウトに収まらず、さらなる高速化は別タスクで検討。turn_limit を上げるほど積み技→全抜きのような多ターン脅威を評価できるようになるため、要件に応じて設定してよい (実用上限は現状 turn_limit=3)。`switching_game_winrate_stats` で `ValueStats.hits/misses` を取れるので、実行前に局所的に turn_limit を試して予算感を把握するのが推奨。

### LP 退化時の扱い (pure-saddle fast path)

選出レベル 60×60 行列 (`combinations_with_lead(6, 3)` の lead-aware 列挙) と `value` 再帰内部で解く per-state Nash の双方で、payoff matrix が **pure saddle** (`max_i min_j A[i,j] == min_j max_i A[i,j]` が `SADDLE_TOL = 1e-10` 内で成立) となる退化ケースを検出した時点で LP ソルバを skip し、純戦略と saddle value を直接返す。`@nash.solve_zero_sum` と `payoff.value` の双方に実装。

**動機**: turn_limit=3 以上の実データで状態空間が HP 離散 × 限定的な行動空間で多数の near-identical cell を生み、二相シンプレックスが数値的に不安定な pivot を繰り返し `InconsistentGame("col strategy has negative component ...")` を返していた (実データの 6v6 構成 tl=3 で ~70 秒後に失敗)。pure-saddle 検出はこの class の入力を simplex に渡さず直接解決するため、bug 回避と速度向上を同時に達成する。

**影響**: 既存の単体テスト (RPS, matching pennies, 2×2 mixed 等) は `maxmin < minmax` が strict に成立するため fast path を通らず、従来どおり shift-and-normalise LP 経由で解かれる。退化していない mixed Nash ケースへの影響なし。

### αβ-pruning (node-level, conservative)

`value` 関数が `alpha`, `beta` の labeled args (デフォルト `-1.0`, `+1.0`) を受け取り、以下の node-level 枝刈りを行う:

1. Matrix を 1 行ずつ埋めながら `row_min[i] = min_j A[i,j]` を計算し、`lower = max over filled rows of row_min[i]` を更新 (pure-maximin 下限)。
2. `lower >= beta - 1e-12` が成立したら残りの行をスキップして `lower` を返す (β-cutoff)。Nash(A) ≥ lower ≥ β より呼び出し側の関心範囲を超える。返すのは下限で、キャッシュしない。
3. 全 cell 埋めた後に `upper = min_j max_i A[i,j]` (pure-minimax 上限) を計算し、`upper <= alpha + 1e-12` なら LP を解かず `upper` を返す (α-cutoff)。返すのは上限で、キャッシュしない。
4. `upper - lower ≤ SADDLE_TOL` なら saddle と判定し LP skip。
5. 子再帰は常に `(-1.0, +1.0)` で呼ぶ。値は `[-1, +1]` なので、この範囲で cutoff が起きるのは下限か上限が ±1 から 1e-12 以内のときだけ。子の返り値は exact か、cutoff 時でも誤差 1e-12 以内 → top-level 値は non-pruning reference とビット一致する (bit-exact regression 保証)。

実測で turn_limit=3 の dominant team 比較で visited state 数が 15 → 3 (80% 削減)。top-level value は変わらないが中間 LP 回避で wall-clock が短縮する。

### 技メタ (`priority` / `stat_effects`)

技の `priority` と自己ランク補正 (`stat_effects`) は `@model.Move` 構造体に載っていて、`pkdx moves` / `pkdx damage` のクエリ時に `local_waza` と `pkdx_patch/002_move_meta` の `move_meta` テーブルを LEFT JOIN して自動的に populate される (未登録技はデフォルト `priority=0` / `stat_effects=[]`)。`--version champions` の `priority` は champions.db の `move.priority`（champout `masterdata/waza.json` の `priority`、`pkdx db init` → m010）を使い、NULL の行と列の無い古い champions.db だけ `move_meta` に戻る。

```moonbit
// @model.Move (抜粋)
pub(all) struct Move {
  ..., priority : Int, stat_effects : Array[(Int, Int)]
}
```

payoff 層 (`SwitchingGame` / `MonteCarloSim`) は再帰 / rollout 内で `move.priority` / `move.stat_effects` を直接参照するだけ。別キャッシュや lookup 関数は不要。

**ダメージ技の確定能力変化 (m024)**: 本文に「N% chance」が無く 100% で付く能力変化を `stat_effects` に持つダメージ技は 28 件 (`pkdx_patch/024_move_meta_damage_stat`、champout `c58cd0e` の `WAZAINFO_SYN_*`)。対象 1 (相手) は追加効果 (Showdown `secondary`) なので、`opp_drop_secondary_gated` (`switching_game_effects.mbt`) が次の 3 つで落とす: (1) この命中で相手の HP が減らない (`hp_lost <= 0`)、(2) 攻撃側が ちからずく (`ability_strips_secondaries`)、(3) 受け手が りんぷん (`ability_blocks_secondary`、かたやぶりで見ない特性は `defender_ability_for_move`)。ちからずく の 1.3 倍は `move_has_sheer_force_effect` が同じ集合で見る。対象 0 (自分) は追加効果ではないので、ちからずく でも残る。変化技 (power = 0) の相手ダウンは りんぷん で止まらない。DP (シングル `with_post_hit_effects`)、MC (`team_apply_post_hit`)、ダブル (`apply_struck_stats`) の 3 経路が同じ関数を通る。ダブルの敵全体技 (こごえるかぜ / エレキネット / ワイドブレイカー / バークアウト、champions target 5) は当たった相手ごとに 1 回。スケイルショット は 2〜5 連続技だが、自分への変化は技 1 回につき 1 回 (DP は連続技の分布の枝ごとに 1 回、MC は命中後に 1 回)。こうそくスピン の素早さ +1 は名前で別に扱う (`hazard.mbt` の `move_has_self_stat` ガードで二重にならない)。未投入: 変化技のうち m025 で入れなかったもの (README の「ランク変化」行)、いっちょうあがり、とどめばり。シングルの確定の命中・回避変化は `accuracy.mbt` が名前で入れる（下の命中・回避節）。だくりゅう / ナイトバーストの確率ダウンはシングルの `chance_stat_spec_singles`。

**変化技の確定能力変化 (m025)**: 本文に百分率が無く段階が固定の変化技 16 件を `pkdx_patch/025_move_meta_status_stat` で `stat_effects` に投入し、つぶらなひとみ に `priority` 1 (champions では技表 `move.priority` が先に使われ `COALESCE(m.priority, mm.priority, 0)` で、同じ値が入る。SV の `query_move` 経路では `mm.priority` で効く)、おきみやげ に `self_ko` を書く。変化技は追加効果ではないので、相手への低下・上昇 (対象 1) は命中して相手が生存すれば段階に入る（既存の遮断 `ability_blocks_opp_stat_drop` は従来どおり。ちからずく・りんぷんでは止まらない）。わたほうし は くさ の相手に不発（`status_move_fails_on_foe` の粉判定、名前で判定）。いばる / おだてる の混乱は m022 の `confusion_chance` で、マイペース の相手には付かないが上昇は残る (`pure_confusion_move_blocked`)。段階は通常の所持者で ±2 に飽和する (`clamp_rank`)。select は JSON の `stat_effects` を読み DB を読まないので、DB 行は `pkdx moves` の JSON を通じて効く。おきみやげ は champout の本文「使用すると ひんし」に従い、命中の有無に依らず使用者がひんしになる（参照の Showdown 〈版未確認〉は selfdestruct: ifHit で、命中しない場合の扱いは未確認）。しめりけ（ダブル）は攻撃技の自滅 (じばく・だいばくはつ) だけを止める（`damp_stops_move`、`double_self.mbt`）。テストの注意: MC の手選択は最大ダメージ技を選ぶ greedy なので、変化技を 1 手目に使ってから特殊技を使う列は MC で強制できない。うそなき・いとをはく の行動順と与ダメージの増加は DP の直接テストで見て、MC は いばる / おきみやげ の DP 一致で経路を確認する。

スキル側は `pkdx moves` 出力 (priority / stat_effects / status_effect / flinch_chance / recoil_num・recoil_den / self_ko / recharge / heal_* / weather_set / field_set 込み) をそのまま `pkdx select` の stdin JSON に流し込めば DB 由来のメタが正しく伝わる。効果のキーは既定値 (状態異常なし / flinch 0 / 反動なし / false / 回復・天候・フィールド設定なし) のときは省略される。新技を追加するときは `pkdx_patch/002_move_meta/data.json` に行を追加するだけ — コード変更は不要 (状態異常・ひるみは m017–m019 の投入先に行を足す)。

### `ValueStats` / `DamageCache` (memoization 観測)

```moonbit
ValueStats { mut hits : Int, mut misses : Int }
DamageCache { data : HashMap[DamageKey, Int], mut hits : Int, mut misses : Int }

DamageKey { my_attacker : Bool, atk_idx, def_idx, mv_idx, atk_rank, def_rank : Int }
```

2 段のキャッシュを持つ:

- **ValueStats** — state-value memo。`HashMap[SwitchingGameState, Double]` が保持する「state → Nash 値」の hit/miss を記録。
- **DamageCache** — damage-table memo。`(side, atk_idx, def_idx, mv_idx, atk_rank, def_rank)` をキーに 16-roll 平均ダメージをキャッシュ。1 turn 内の `transition` からも、異なる state からの遷移からも再利用される。

`switching_game_winrate` は両キャッシュを内部で作って捨てる。`switching_game_winrate_stats` は `(Double, ValueStats, DamageCache)` を返し、テスト / 診断でキャッシュ動作を black-box 観測可能。production で `DamageCache` のキー空間は `2 × N_atk × N_def × N_mv × 5 × 5` で上限されるため (ランクは `[-2, +2]` クランプ。`ability_tracks_full_stages` が真の所持者 (まけんき / かちき / そうしょく / ひらいしん / よびみず / でんきエンジン) のみ `[-6, +6]` で、その分キー空間はわずかに広がる)、state 数より圧倒的に小さく hit 比率は `misses ≪ hits` になる。

### CLI 文字列

JSON 入力の `team_payoff_model` フィールドで指定:

- `"switching_game"` (既定)
- `"screened_switching_game:<trials>:<seed>:<keep_top>"` 例: `"screened_switching_game:1000:42:0.3"`

既定 turn_limit: MC screening rollout = `MC_TURN_LIMIT` (5)、DP = `DP_TURN_LIMIT` (5)。`switching_game:<N>` / `screened_switching_game:<trials>:<seed>:<keep_top>:<turn_limit>` で個別に上書き可能 (MC rollout は定数で上書き不可)。

## ScreenedSwitchingGame (TeamPayoffModel)

### enum

```moonbit
TeamPayoffModel::ScreenedSwitchingGame(mc_trials: Int, mc_seed: UInt64,
                                       keep_top_quantile: Double)
```

Team-level の 2 段階パイプライン。SwitchingGame DP (refine turn_limit を 6 以上に上書きしたケース) が 6v6 の lead-aware 列挙 60² = 3,600 セル評価で重くなるケースで、team-level MC で「明らかに弱い選出」を事前に落としてから SwitchingGame DP を残存セルにだけ適用する。

### パイプライン

1. **Phase A — Screening**: `team_monte_carlo_value(selection_i, selection_j, mc_trials, mc_seed ^ cell_idx)` で全 3,600 セル (size_a × size_b = 60 × 60) を埋める。cell_idx = `i * size_b + j` でセル独立な RNG 状態を派生
2. **Phase B — Nash-weighted pruning**: screening 行列に Nash 均衡を解き、相手の Nash 戦略下での期待値で各行/列をスコアリング。top-`ceil(n * keep_top_quantile)` 行/列だけ残す (昇順ソート)
   - `row_score[i] = Σ_j col_nash[j] × A[i,j]` (row 視点)
   - `col_score[j] = -Σ_i row_nash[i] × A[i,j]` (column 視点、符号反転)
   - 均衡は選出結果と同じ `solve_with_fallback` で解く。simplex の解は `verify_simplex` で検算し、通らなければ修復 LP、fictitious play、MWU の順に替える。tol と iterations は入力の `nash_solver_config`
   - Nash support の選出はすべてゲーム値で同率首位になるため、`ceil(n * q) ≥ |Nash support|` であれば support が枝刈りされることは数学的に保証される
   - 旧方式 (mean-based) は「平均的に弱いが Nash support に入る specialist 選出」を落とすリスクがあったため廃止
3. **Phase C — Refine**: 残存 sub-matrix `R[i', j'] = switching_game_winrate(..., DP_TURN_LIMIT)` で精密評価
4. **出力**: Nash は残存 sub-matrix `R` で解く。`selections` / `opp_selections` / `row_strategy` / `col_strategy` は残した選出だけ。`exploitability` も `R` の上で測るので、落とした選出への逸脱は入らない

### Short-circuit

`keep_top_quantile >= 1.0` は screening を**完全に skip** して既存 `team_payoff_matrix_switching` に直接フォールスルーする。MC + refine の二重計算を避け、`keep_top=1.0` oracle test の bit-exact 保証 (`FiniteMatrix.at(i,j)` 全セル一致) にも必須。

### team-level MC rollout (`team_rollout`)

- 値域は **[-1, +1] (own 視点の value)**。winrate 名の関数は用意しない
- 各ターン両者が独立に action を選ぶ:
  - active KO → forced switch (相手 active への avg best-damage / hp 比最大の alive スロット)
  - active alive → ε-greedy。ε 確率で全 alive action (UseMove + Mega + Switch) から uniform、1-ε で greedy。Mega は `can_mega`（生存・`mega_form = Some`・サイド未使用）のときだけ候補に入る。リチャージ中はメガしない。溜め中とスカーフ固定中は、その技の Mega だけ
  - greedy 基準: `stay_value = best_expected_damage(active, opp_active) / opp_hp`、`switch_value = max over alive others s of best_expected_damage(s, opp_active) / opp_hp`。メガできるときは `mega_value` をプロテアンを外したメガ後種族の同じスカラーで計算し、`mega_value > stay_value` のとき stay を mega に置き換える。`switch_value > stay + SWITCH_HYSTERESIS` (0.05) のとき Switch、それ以外で mega が勝っていれば `TmMega`、なければ best move を UseMove。溜め中は ε を振らず、その技のメガ後ダメージが厳密に大きいときだけ Mega
  - 方策が見るのは与ダメージだけ。同ターンの相手メガ、防御専用、素早さ専用の得は greedy では選ばない（ε は一様なので Mega を引くことがある）
- 行動解決: 選ばれた Mega は命中・状態・交代より前に種族へ書き戻す（HP は据え置き、`mega_form` は外す、`megaed` とサイドの使用済みを立てる、その slot のプロテアンとトレースを外す、しろいハーブを見る）。外れ・まひ・ねむり・こおりでも戻さない。いかくは再発動しない。天候を呼ぶ特性は DP がメガで発動させないので MC も同じ。素早さと優先度は書き戻した種族。switch-switch は damage なし、switch-move は switch 側が fresh active で受ける、move-move は `turn_order_sign` 逐次解決
- 終了: 全滅 ±1、turn_limit 到達 → `hp_ratio_own - hp_ratio_opp` を [-1, +1] clamp
- `mega_form` が無い入力は行動数も乱数もダメージも変えない。メガ持ちが screening を通ると MC の値が変わり、残す選出が変わり得る

### 計算量

- Phase A: size_a × size_b × mc_trials × avg_turn × damage_calc ≈ (60 × 60 × 1000 × 10 × 数μs) ≈ 18-45 秒
- Phase C: retained_rows × retained_cols × SwitchingGame 評価時間 ≈ (retained率)² × (60×60 換算 SwitchingGame 全評価時間)
- keep_top=0.3 なら 18-45 秒 + (0.3)² × full_DP ≈ 旧 20×20 換算で 9 倍程度の絶対値だが、相対的な高速化率 (≈10x speedup at high turn_limit) は維持

### パラメータチューニング指針

`combinations_with_lead(6, 3)` = 60 selections → 60² = 3,600 セルの screening 空間を前提とした推奨値:

| パラメータ | 推奨範囲 | 既定推奨 | 根拠 |
|---|---|---|---|
| `trials` | 500–2000 | 1000 | MC 標準誤差 ∝ 1/√trials。√1000 ≈ 32 → 誤差 ≈ 3%。3,600 cells × 1000 trials = 3.6M rollout で Phase A 18–45 秒 |
| `keep_top` | 0.2–0.4 | 0.3 | 60 selections × 0.3 = 18 retained → Phase C 18² = 324 cells (元の 9%)。Nash support は同一メンバー集合の 3 lead 違いが同率首位になりがちなので、support size は旧 20-row 時代より大きい (典型 6–18) |
| `seed` | 任意 UInt64 | 42 | 再現性が必要な場合に固定。同一 seed → 同一結果 |

**入力サイズ別ガイド** (lead-aware enumeration `n × C(n−1, k−1)` ベース):
- n=4, k=3 → 12 selections: keep_top ≥ 0.4 推奨 (12 × 0.3 = 3.6 → ceil = 4)
- n=5, k=3 → 30 selections: keep_top=0.25–0.4 (8–12 retained)
- n=6, k=3 → 60 selections: keep_top=0.2–0.3 (12–18 retained)

**Phase B の Nash-weighted 安全性**: screening 行列に Nash を解き、opponent Nash 下の期待値でスコアリングする。Nash support は全てゲーム値で同率首位 → `ceil(n × q) ≥ |support|` なら support は枝刈りされない (数学的保証)。旧 mean-based は「平均的に弱いが最適応答にだけ刺さる specialist」を落とすリスクがあった。

### 使いどころ (実測ベースの指針)

**多様型 6v6 (各ポケモン 2 技、6タイプ分散) で実測** (macOS M-series, 旧 20×20 列挙):

| モデル | 時間 | Nash value | selections |
|---|---|---|---|
| `switching_game:2` | 0.4 秒 | 0.030 | 20 |
| `switching_game:3` | 5.0 秒 | 0.055 | 20 |
| `switching_game:4` | 77 秒 | 0.066 | 20 |
| `switching_game:5` | >2 分 (未完走) | — | — |
| `switching_game` (tl=20) | >2 分 (未完走) | — | — |
| `screened:500:42:0.3:3` | 29 秒 | 0.042 | 6 |
| `screened:500:42:0.3:4` | 43 秒 | 0.054 | 6 |

> **注意**: 上の表は lead-aware 列挙 (60×60) 導入前の計測。新しい列挙ではセル数が **20² → 60² = 9 倍**になるため、`switching_game` の絶対時間は概ね 9 倍前後を見込む必要がある (cell ごとの DP は不変だが cell 数が増える)。screening の break-even 点は `tl=3` 付近に下がる。実測の再取得は別タスク。

**ベンチマーク構成**: team=ガブリアス/サーフゴー/カイリュー/ウォッシュロトム/ハッサム/ランドロス vs opponent=ミミッキュ/ドラパルト/キノガッサ/ヒードラン/ウーラオス/カプ・レヒレ。各ポケモン 2 技 (先制技・積み技含む)。

**分析** (旧 20×20 列挙下の傾向、定性的には新列挙でも同方向):
- tl=3→4 で 15 倍増 (5s→77s)。tl=5 以上は多技構成で実用外
- screened は **tl=4 で break-even** (旧列挙下、新列挙では tl=3 寄りに前倒し)
- tl=3 では screened が逆に遅い (旧列挙下、MC overhead 支配的)
- tl=20 は switching_game / screened 両方 infeasible (3v3×2技の action space が指数的に膨張)

screening は **MC phase に 3,600 cells × N trials の rollout オーバヘッド**があり、素の `switching_game` が短時間で完走する場合は screening のほうが遅い。**使うべきは switching_game が 30 秒以上かかる場合のみ**。

- 先に `time bin/pkdx select` で素の `switching_game:<N>` を計測し、遅いことを確認してから使う
- 技数 1 (action space 小) なら tl=20 でも実用的 (2v2: 113K states, 数秒)
- 技数 2+ では tl=3–4 が実用上限

### CLI 文字列

`"screened_switching_game:<trials>:<seed>:<keep_top>"`
例: `"screened_switching_game:1000:42:0.3"`

**バリデーション**: `trials > 0`, `0 < keep_top <= 1`。`keep_top=0.0` は parser で即 reject。`keep_top > 1.0` も InvalidJson (short-circuit 経路は `>= 1.0` のみで、`1.5` のような不正値は parser で弾く)。

### Double format

`SwitchingGame` と `ScreenedSwitchingGame` は **Single 限定**。`format=double` にこれらを渡すと `run_select` が `InvalidJson("switching_game does not support double format ...")` または `InvalidJson("screened_switching_game does not support double format ...")` を raise する。逆に `double_turn` / `double_rollout` / `double_dp` を `format=single`（`singles` も single）に渡すと `InvalidJson("... support only format double ...")`。

ダブルの選出は `double_brings`（6 体で 90）。各行は `[先発, 先発, 控え, 控え]`。JSON の `selection_roles` は `["lead","lead","bench","bench"]`。single の JSON にはこのフィールドを足さない。

`format` は `double` と `doubles` の両方を受け、出力の `format` は `"double"`。`team_payoff_model` を省略したときの既定は `double_dp:1`（`DOUBLE_DEFAULT_DP_TURN_LIMIT`）。`double_dp` の `turn_limit <= 1` は `double_turn` と同じ 1 ターン評価。

明示指定:

| 文字列 | 中身 |
|---|---|
| `double_turn` | 1 ターンの厳密な同時行動 |
| `double_dp:<turn_limit>` | 深さ `turn_limit` の厳密 DP。既定は 1 |
| `double_rollout:<trials>:<seed>:<turn_limit>` | 先発 1 ターンは厳密、続きはモンテカルロ |

既定を深さ 1 にした理由は #253〜#256 の 90×90（debug）。#256 後は範囲技の深さ 1 が 5.9 秒、単体技の深さ 1 が 21 秒。深さ 2 は範囲技で 133 秒、単体技は 1 行が 12 秒を超えるため外挿で約 29 分。通常の CLI は深さ 1 に収める。深い `double_dp` と `double_rollout` は明示したときだけ。確率つき追加効果は深さによらず枝を分けるので、確率つき効果のある入力の深さ 2 はそれより重い。6v6・確率つき技 4 件の `double_dp:2` は 1 回計測で user 1342 秒（枝分けを残り 1 ターンだけにした旧仕様）から 3172 秒（全ターン）になった（sec4）。確率つき効果の無い入力は 340 秒から 343 秒（1.008 倍）。

`double_dp` の深さ 2 以上は、行列を作る前に 1 スロットずつ支配される行動と重複を落とす（`prune_slot_actions`）。深さ 1、`double_turn`、`double_rollout` は落とさない。モデルの 1 ターンで盤面を何も変えない行動（効果の無い変化技と、生きている相手全員に 0 ダメージで、自滅・守りの解除・設置と除去・解凍・ニードルガードとメロメロボディへの接触・ひらいしん / よびみず / もらいびも無い相手だけの技）は、メガ宣言の有無と優先度が同じ組ごとに 1 つだけ残す。天候・フィールド・テクスチャー・きあいだめ・ドラゴンエールなど効果のある変化技と、ダメージ 0 の自滅技は残す。最終ターンだけは、同じ組に自滅・反動・自分の能力低下が無く、相手の特性で効果が裏返らない相手だけのダメージ技があれば、効果の無い行動を落とす。相手だけに当たる技どうしは、優先度・命中・範囲・対象・メガ宣言が同じとき、相手ごとのダメージと、追加効果（状態異常・ひるみ・こんらん・能力変化・本文に百分率がある能力変化・バインド・設置と除去・解凍・接触・守りへの通り方・ひらいしん / よびみず / もらいび・失敗条件）を残す側が覆い、使用者 HP で悪くならないときだけ落とす。ダメージが厳密に勝るだけで落とすのは最終ターンだけ。味方も巻く技は完全な重複だけを落とす。前提は、相手に入るダメージと効果が多いほど使用者側に悪くないこと。まけんき・かちき・あまのじゃく・ミラーアーマー・ものまねハーブ・状態異常で得をする特性・からげんき・（最終ターンより前の）ふくつのこころで裏返るときは、効果が同じでなければ落とさない。ダメージは選んだ時点の盤面で測り、同じターンの相手のメガシンカ、ターン中の天候・ランク・状態の変化は見ない。HP で変わる威力と、ちからずくが本文に百分率がある能力変化の技に掛ける補正は掛けずに比べる。相手を先に倒したりひるませたりして相手の行動が消えることは、使用者側に悪くならないとみなす。最終ターンより前は、反動待ちの技は反動待ちでない技を落とさない（次のターンの行動不能が、このターンのダメージ比較に入らないため）。反動待ちでない技は、ダメージと効果が覆えば反動待ちの技を落とせる。最終ターンでは反動待ちの先の影響が無いので、ダメージが勝る反動待ちの技は弱い技を落としてよい。

ダブルの 3 モデルが入っている状態異常は やけど・どく・もうどく・まひ・ねむり・こおり・あくび。盤面の各ポケモン（squad）が持ち、DP のメモキーとロールアウトの盤面に入る。付与・無効・行動不能・ターン終了ダメージはシングルの `per_side_attempt` / `eot_slip_active` / `ability_blocks_status` / `status_move_fails_on_foe`。まひの行動不能は `PARALYZE_SKIP_RATE` 0.125（champout `help_syn.json`「１２．５％の確率で技が使えない。素早さが１／２になる。」）。素早さ半減はターン開始時の行動順に使う。ねむりは `Sleep(2)`、こおりは `Freeze(2)`。ターン終了は先発 4 体だけ。やけどは最大 HP/16、どくは /8、もうどくは `min(n+1, 15)/16` でカウンタを進める。交代で場を離れるともうどくのカウンタだけ 0。サイドチェンジでは戻さない。変化技は命中のあと `chance/100`（DB 経路は変化技の chance を 100 に正規化済み）。ダメージ技の追加効果はヒット数 variant を `1-(1-p)^hits` で平均した 1 回のベルヌーイで、範囲の対象ごとに独立。確率が 1 未満の追加効果は `double_dp` でも全ターンで枝を分ける（深さによらず厳密な期待値）。`double_turn` とロールアウトも毎回扱う。盤面がミストなら地上の状態異常を止め、エレキなら地上のねむりとあくびを止める。はれのリーフガードは起点があるとき止まる。あくびは available = 1 で、`double_volatile.mbt` が状態コード 500+n として付ける。

割合反動・自滅・吸収・自分への変化回復は 3 モデルとも `double_self.mbt`。量はシングルの `apply_recoil` / `apply_healing`（整数の切り捨て、1 以上なら最小 1）。Showdown の `Math.round` には合わせない。範囲の反動は対象ごとの実ダメージ（減った HP）を足して 1 回。Showdown `hitStepMoveHitLoop` が `move.totalDamage` を足したあと `applyRecoilDamage` を 1 回呼ぶ。champout の技説明は合計か対象ごとかを書かない。吸収は対象ごと。Showdown `spreadDamage`（gen>4）が対象のダメージで回復量を出してから `heal` する。ヘドロえき（`TOKUSEIINFO_SYN_064` "takes damage equal to the amount of HP it would have restored"）はその対象の分だけ反転する。順はダメージ、吸収、状態異常、対象が尽きたあと反動、自分への変化回復、自滅。自滅は外れ・まもる・タイプ無効でも使用者を瀕死にする。生きているしめりけ（`TOKUSEIINFO_SYN_006` "unable to use explosive moves"）が場にいれば技自体を出さない。いしあたま（`TOKUSEIINFO_SYN_069` "will not lose HP due to recoil damage from its moves"）とマジックガード（`TOKUSEIINFO_SYN_098` "takes damage only from attacks"）は割合反動だけをダブル側で止める。`apply_recoil` は変えない。自滅は止めない。マジックガードはヘドロえきを止めない（シングルと同じ）。天候が無いので天候依存回復は `Weather::None` の 1/2。ねむるは `RestSleep` を 400+n で残す。たべのこし（`ITEMINFO_SYN_234` "Restores 1/16 of the holder’s max HP"、unlock = 1）はターン終了に、状態異常ダメージの前へ最大 HP の 1/16 を足す。分母はシングルと同じ `combatant_max_hp`。反動・吸収・回復はダメージが決まったあと決定的なので、新しい確率の枝は増やさない。支配行動の刈り込みは反動割合・自滅・吸収割合を見て、反動が小さい技と自分を回復する変化技をダメージだけで落とさない。割合の比較なので、実回復が威力で逆転していても弱い吸収は残す。最終ターンより前は自滅の有無が違う技どうしを比べない（自滅は次のターンの補充を早める）。ヘドロえきの相手がいるときは吸収の割合が同じ技どうしだけを比べる。最大 HP 反動（てっていこうせん）、わるあがきの最大 HP 反動、やどりぎのタネ、いたみわけ、ねがいごとは入れない。

メガシンカは 3 モデルとも `double_mega.mbt`。宣言は技と同時（champout `50e7233` の `help_syn.json` `help_02_00` / `help_02_00_00` / `help_02_00_01`、`app_tutorial.json` の `btl_tut_02_win_context_02_p1_00`）。解決は交代のあと、設置・いかく・行動順の前。技が外れても、まひ・ねむりで動けなくても残る（Showdown の megaEvo とシングルの `turn_start_mega`）。ゲートは `mega_form = Some` で、ストーン名は見ない。1 チーム 1 体。すでにメガの個体と控えは宣言できない。進化は squad に残り、メモキーはサイドごとにビットを 1 整数へ詰める。種族値・タイプ・特性はシングルの `effective_combatant`。HP と体重はベースのまま（`MegaForm` に体重は無い）。いかくは登場時だけ（`TOKUSEIINFO_SYN_022`）で、メガでは撃たない。交代で入った相手のいかくは、残っている側のメガ後特性を見る。両スロットが同じターンにメガする組は段階 1 の展開と段階 3 の直積から除く。ロールアウトの ε 乱択だけ両方が宣言でき、メガ前の素早さが速い方だけ進化する（同速は左）。ε = 0 はメガ後の期待ダメージが厳密に高いときだけメガする。刈り込みはメガする行動としない行動を比べない。すでに進化している相手は、メガ後の種族値・タイプ・特性でダメージを比べる。ひでりなどの天候特性はメガでは撃たない。プライマルリバージョンとウルトラバーストはフォーム名に無い。

設置は 3 モデルとも `double_hazard.mbt`。層のダメージ・地面判定・どく・素早さ低下はシングルの `apply_entry_hazards`。張るのは available = 1 のステルスロック・まきびし・どくびし・ねばねばネット（target 11、命中 101。champout `50e7233` の `WAZAINFO_SYN_446` / `_191` / `_390` / `_564`「相手の場を … 状態にする。」）。場は引きつけ対象外で、まもるもワイドガードも通さない。命中してから張る。マジックミラー（`TOKUSEIINFO_SYN_156`）は相手側の生存者のどちらかが持っていれば使用者側へ跳ね返す。使用者自身もミラーなら不発（シングルと同じ。Showdown の `hasBounced` は使用者側に残す）。味方のミラーは二度目の跳ね返しにしない。かたやぶりは跳ね返さない。がんせきアックス（`_830`、命中 90）とひけん・ちえなみ（`_845`、命中 90）は引きつけと命中のあと、タイプ無効でなければ相手の場に 1 層。ちからずくは足さない。ひんしにしても張る。こうそくスピン（`_229`）は味方の場を外して素早さ +1。キラースピン（`_866`、相手全員）は命中した相手をどくにして味方の場を 1 回外す。きりばらい（`_432`）は当たった側の 4 つと、命中した相手の回避 -1。壁は当たった側を割る。フィールドは外さない。おかたづけ（`_882`）は両側と攻撃・素早さ +1。みがわりは未モデル。コートチェンジ（`_756`）は設置があるとき 4 種を入れ替える。まきびしの 2 層・3 層の分数（最大 HP の 1/6・1/4）は本文が「増える」とだけ書くので Showdown。発動は交代とひんし補充のスロットだけ。先発には掛けない。同じターンの両スロットは素早さ順（同速はスロット番号）。1 体の中はステルスロック、まきびし、ねばねばネット、どくびし。どくタイプが層を吸うと、遅い味方は吸ったあとを見る。いかくより前。ひんしにしたスロットはいかくを撃たない。交代はまとめてから設置し、そのあとまとめていかくする（Showdown は 1 体ずつ SwitchIn してから Intimidate）。ふうせん・くろいてっきゅう・マジックガードはシングルと同じ。ホイールスピンは available = 0。あつぞこブーツとキョダイコウジンは itemname に無い。バインド・やどりぎのタネの解除はダブルの状態に無い。層はメモキーに入れる。

ダブルのダメージは両側の段階を読む（`double_entry.mbt` の `stage_for_move` / `def_stage_for_move`、`double_turn.mbt` の `double_hit_parts`）。攻撃側は技の攻撃値に対応する段階（物理は攻撃、ボディプレスは防御、特殊は特攻）。防御側は防御値に対応する段階（物理・サイコショック系・ボディプレスは防御、特殊は特防）で、その技の目標スロットにいる体の段階を使う。交代で段階は 0 に戻る。急所（防御側の正の段階を無視）、せいなるつるぎ（防御側の正の段階を無視）、てんねん（攻撃側が持てば防御側の段階を無視）は `stat_resolution.mbt` の既存規則をそのまま通す。キャッシュキー `DoubleMeanKey` は両側の段階を持つ。範囲技の 0.75 倍とは独立。シェルアームズの防御側だけはエンジンと同じく基礎実数の比較（`resolve_stat_resolution`）で物理・特殊を決める。攻撃側は従来どおり `Move.category` で決める（エンジンは動的に選ぶため、攻撃側はこの点が未対応の残り。シングルの payoff も同じ）。`double_dp` の枝刈りは生きている相手・味方ごとの防御側の段階で比べる。ダブルの免疫判定（`double_hazard`）は段階に依らないので段階 0 のまま。
ひるみと能力ランク変化は 3 モデルとも `double_effect.mbt`。ひるみは `Move.flinch_chance` の追加効果で、先に動いた攻撃が、まだ動いていない対象にだけ効く。範囲は対象ごとに独立（champout `50e7233` の `WAZAINFO_SYN_157` は "making targets flinch" / 「相手をひるませる」で、共有乱数とは書かない。Showdown `hitStepMoveHitEffects` も対象ごと）。連続技は `marginal_status_p`。ねこだまし（`WAZAINFO_SYN_252`）は初行動だけ、はやてがえし（`WAZAINFO_SYN_918`）は相手の選択の実効優先度が正のときだけ、であいがしら（`WAZAINFO_SYN_660`）は初行動でなければ失敗する。判定はシングルの `flinch_chance_vs_choice` / `fake_out_fails` / `first_impression_fails` / `flinched_outcomes`。せいしんりょく・りんぷんは止め、ちからずくはひるみだけ外して能力変化は残す。ふくつのこころは行動が止まったときだけ素早さ +1。確率 1 未満は状態異常と同じく最終ターンだけ枝を分ける。ひるみはメモキーに入れない。ねこだましかであいがしらが先発か控えにいるときだけ fresh をキーに入れる。能力変化は `stat_effects` の確定行だけ（段階 0..4 の攻撃・防御・特攻・特防・素早さ。chance 列は無い。命中・回避は名前で判定する確定変化）。target 0 は自分に 1 回、target 1 は当たったスロット（相手でも味方でも）。`apply_stat_effects` と、味方のフラワーベールは `flower_veil_blocks`。該当技が先発にも控えにも無い入力は `effect_live` と `fresh_live` が 0 で、この判定を足さない。てんのめぐみは tokusei に無い。

こんらん・メロメロ・あくびは 3 モデルとも `double_volatile.mbt`。付与のゲートと自傷はシングルの `confusion_blocked` / `confusion_self_damage` / `confusion_awake_prefixes`、メロメロは `attract_blocked` / `resolve_gender`、あくびは `double_status_probability` と `eot_slip_active`。本文 `BTR_STATE_SYN_12_02` はこんらんを「１ー４ターンの間、１／３の確率で自分を攻撃する」と書く。内部の開始値は本文に無く、シングルと同じく 2, 3, 4, 5 を等分する。DP はその 4 分岐を作らず代表値 4 を置く（直後の自傷判定はどれでも同じ）。ロールアウトは 2..5 を一様に引く。自傷の 1/3 とメロメロの 1/2 は、付いている間はまひと同じく毎ターン枝を分ける。確率が 1 未満の付与（ダメージ技のこんらん、メロメロボディ）は最終ターンだけ枝を分ける。範囲は対象ごと。マイペース・りんぷん・ちからずく・粉（くさ / ぼうじん）はシングルと同じ。ぼうじんゴーグルとあかいいとは champions の items に無い。ミストフィールドは地上のこんらんを止め、エレキフィールドはこんらんを止めない。キーのみ / ラムのみはターン終了、状態異常ダメージの前にこんらんだけ解く。自傷はダブルの通常被弾と同じくタスキ / オボン / フィラを発動しない。交代でスロットのこんらんとメロメロは消え、メロメロを付けた体が場を離れるかひんしになると相手のフラグも消える。サイドチェンジはスロットのカウンタを入れ替える。あくびは着弾ターンの終了で `Drowsy(0)`、次の終了で `Sleep(2)`。既に状態異常なら付かない。ふみん / やるき / スイートベール / きよめのしお / フラワーベールはシングルの `ability_blocks_status`。交代で予告は消える。先発にも控えにも、こんらん付与・メロメロ・あくび・メロメロボディが無い入力は `vol_live = 0` で、この判定を足さない。カウンタはメモキーに入れる。

壁（リフレクター / ひかりのかべ / オーロラベール）は 3 モデルとも `double_screen.mbt`。側ごとに残りターンを持つ（自分 3 つ、相手 3 つ。交代では消えない）。張るのは使用者の側で、同じ壁が残っていれば失敗してターンは使う（Showdown の壁の条件ブロックに onSideRestart が無いので再張りは失敗する）。残りは 5 ターン、ひかりのねんどは使用者が持つとき 8 ターン。ターン終了は天候・フィールドのあとに 1 減る（切れるターンの行動中は残る）。オーロラベールはゆきのときだけ張れる（Showdown の `onTry`）。ダメージの軽減は 2732/4096 で、ダブルかどうかだけで決まり味方の生死は見ない（Showdown の `activePerHalf > 1`）。受け側が攻撃者本人でなければ味方への攻撃も受け側の側の壁で軽減する（Showdown の `target !== source`）。急所とすりぬけは無視。リフレクターは物理、ひかりのかべは特殊、オーロラベールは両方に効く。物理はリフレクターが残っていればそれだけ、特殊はひかりのかべが残っていればそれだけで、オーロラベールは重ねない（Showdown のオーロラベールの skip 条件）。かわらわり（`_280`）・サイコファング（`_706`）・レイジングブル（`_873`）・きりばらい（`_432`）は、ガードで止まらなかった当たりで受け側の側の 3 つを割る。壊す技自身の威力は軽減されない（Showdown の `onTryHit` / `onHit`）。DP のメモキーは壁の残りターンを持つ。枝刈りは壁の設置技と壊す技を落とさず、壁の種類が違う技同士は覆わない。コートチェンジ（`_756`）は設置を入れ替えるが壁は動かさない。Showdown は壁も入れ替えるので、既知の残りとして記録する（シングルと同じ扱い）。

ダブルの命中後自己交代は 3 モデルとも `double_self_switch.mbt`。対象は とんぼがえり / ボルトチェンジ / クイックターン / すてゼリフ / バトンタッチ（M-D の available = 1）。生きている控えがあるとき、技の代わりに控えごとの行動になる。行き先はターン開始の同時行動で、命中後の第二決定は持たない。もう一方の味方スロットにいる控えは `bench_squads` が外す。同じ控えを味方の `BenchTo` またはもう一方の自己交代が取る組は除く。命中して使用者が生き残ったあと、行動の控えへ `set_slot_squad` し、設置といかくを既存の入場経路で掛ける。同じターンの後の行動は交代後のスロットを見る。とんぼがえり系は外れ・まもる・タイプ無効・吸収（ひらいしん / よびみず / もらいび）・使用者のひんしでは出ない。控えがいない、バインド中は攻撃だけ。すてゼリフは対象の攻撃と特攻を各 1 段階下げ、Showdown の boost が成功したときだけ交代する（クリアボディ・フラワーベール・下限・まもる・ぼうおんでは出ない。まけんき / かちきは低下が先に乗るので出る。あまのじゃく・しろいハーブ・ミラーアーマーはシングル #307 と同じ扱い。バインド中でも控えがいれば出す）。バトンタッチは対象が自分でまもるに防がれず、長さ 7 のランク・こんらん・急所ブーストを控えへ渡す（ダブルにほろびのカウントとやどりぎのタネは無い。メロメロ・もらいび・バインド・タイプ変化・stall 等は渡さない。バインド中と控えがいないときは出さない）。解決時に行き先がひんし、またはすでに場にいるときは出ない。接触特性とばけのかわはダブル未対応のまま。

ダブルの強制交代は 3 モデルとも `double_forced_switch.mbt`。対象は ドラゴンテール / ともえなげ / ふきとばし / ほえる（M-D の available = 1）。命中して対象スロットが生き残り、相手側に生きている控えがいるとき、対象をその控えの一様分布で入れ替える。DP は控えごとの chance node、MC は一様乱択。もう一方の相手スロットにいる控えは `bench_squads` が外す。入場は `set_slot_squad` のあと設置といかく。同じターンの後の行動は交代後のスロットを見る。強制交代された側は、そのターンのまだ出していない技を出さない。外れ・まもる・タイプ無効（ドラゴンテール対フェアリー、ともえなげ対ゴースト、ほえる / ふきとばし対ゴースト）・対象のひんし・生きている控えなしでは出ない。きゅうばん・ばんけん・レッドカード・だっしゅつボタンは入れない。

ダブルの 3 モデルが入れないもの: いかりのつぼ（急所で攻撃 +6。急所の有無で状態が分岐する。上の共通仕様の急所は入る）、てんのめぐみ（tokusei に無い）、接触による状態異常、ばけのかわ、最大 HP 反動、わるあがきの反動、やどりぎのタネ、いたみわけ、ねがいごと、キングシールドの接触による攻撃低下とフォルム、トーチカのどく、2 ターン技の溜め（ゴーストダイブも含めて溜めずにそのターンに撃つ）、ほろびのうた、スポットライト（available = 0。ブロッキング / スレッドトラップ / かえんのまもり / シャドーダイブ / トリックガードも available = 0）。よびみずはひらいしんと同じ経路でみず単体を寄せ、無効にして特攻 +1（範囲は寄せない。`drain_live = 0` では判定しない）。もらいびはほのおを無効にしてスロットをもらいび状態にする（引き寄せない。特攻は上げない。状態中の自分のほのおだけ 1.5 倍。交代で消える。`flash_live = 0` では判定しない）。本文の百分率がある能力変化（A/B/C/D/S と、だくりゅう / ナイトバーストの命中 -1。該当技が無い入力は枝を分けない）と、こうそくスピン / キラースピンの自分のバインド解除も入っている。いかくのこうげき −1、まもる系、てだすけ、ワイドガード、ファストガード、こらえる、サイドチェンジ、このゆびとまれ、いかりのこな、上の状態異常、割合反動、自滅、吸収、自分への変化回復、たべのこし、メガシンカ、ひらいしんの引きつけ（でんき単体を生存者へ寄せて無効にし特攻 +1。範囲は寄せない。メガ後。このゆびとまれが先。すじがねいりは無視。かたやぶりは通す。同速はスロット順）、設置（上。交代とひんし補充。先発には掛けない）、ひるみ（上）、stat_effects の能力変化（上）、天候とフィールド（起点の技か特性が先発か控えにあるときだけ。持続 5。あついいわ等の延長とノーてんきは入れない）、反動待ち（`recharge`。はかいこうせん / ギガインパクト等）は入っている。反動待ちは、タイプ無効でなく、まもる系と引き寄せ（ひらいしん / よびみず / このゆびとまれ / いかりのこな）と外れを除いて命中し、使用者がその解決のあと生き残ったときだけ付く。相手を倒しても付く。付いた squad は次のターン、技も交代もできない。ターン終了で今のターンに付いた分を次のターンへ移し、そのターンを使い切ると外れる。ひんしと交代で場を離れると外れる。サイドチェンジでは squad に残る。`double_dp` のメモキーは反動待ちの bit を持つ。反動待ちの技が先発にも控えにも無い入力では bit は 0 のまま。`pkdx damage --double` は範囲技の威力 0.75 倍だけで、この選出ではない。

### 実装の検証

- `team_monte_carlo_test.mbt`: team-specific behavior (全滅 ±1 / HP 比 draw / 同 seed 決定性)
- `screened_switching_game_test.mbt`: keep_top=1.0 での `FiniteMatrix.at(i,j)` 全セル bit-exact 一致、quantile → 残存数 `ceil(n*q)`、残存 index の昇順ソート、monotonicity (`0.3 < 0.8` で残存数増加)
- `cli_select_test.mbt`: `run_select` 経由で retained selections の shape / Double 拒否

## 比較表

| 観点 | SwitchingGame | ScreenedSwitchingGame |
|---|---|---|
| 種別 | team-level | team-level |
| 計算量 (6v6 single) | 60² × state数 × Nash (lead-aware) | Phase A 18-45s + Phase C (keep²) × SG |
| 技選択 | 行動 Nash (技 + 交代) | Phase C で行動 Nash |
| 交代 | **モデル化** | **モデル化** (screen は簡易 / refine は精密) |
| 確率性 | 決定的 | 決定的 (screen の seed 固定) |
| 連続値 | [-1, +1] 連続 | [-1, +1] 連続 |
| 推奨場面 | 通常の選出最適 | SG が 30 秒以上かかる大規模検証 |

## CLI / JSON フィールド

`pkdx select` は stdin の JSON で受ける:

```jsonc
{ "team": [...], "opponent": [...], "format": "single", "team_payoff_model": "switching_game" }
{ "team": [...], "opponent": [...], "format": "single", "team_payoff_model": "screened_switching_game:1000:42:0.3" }
{ "team": [...], "opponent": [...], "format": "double" }
{ "team": [...], "opponent": [...], "format": "doubles", "team_payoff_model": "double_dp:2" }
```

`team_payoff_model` が未指定の場合、`format` が single（省略時も single）なら既定で `SwitchingGame` (DP turn_limit=`DP_TURN_LIMIT`=5)。ただし 5 は自動昇格閾値 4 以上のため、実行時は下記 Auto-screening により `ScreenedSwitchingGame` に置き換わる。`format` が double / doubles なら既定は `double_dp:1` で、auto-screening は通らない。`payoff_model` / `pairwise:*` / `best1v1` / `nash_responses` / `monte_carlo:*` は全て**廃止済み**で、渡すと `InvalidJson` となる。DP turn_limit は `switching_game:<N>` および `screened_switching_game:<trials>:<seed>:<keep_top>:<turn_limit>` で上書き可能。MC screening rollout の turn_limit は定数 (`MC_TURN_LIMIT` = 5)。

### Auto-screening (CLI 内部処理)

`run_select` は parse 結果を `auto_upgrade_team_model` に通してから DP に渡す。`SwitchingGame(N)` で `N >= AUTO_SCREEN_TURN_LIMIT` (= 4) のケースは自動で `ScreenedSwitchingGame(AUTO_SCREEN_TRIALS=1000, AUTO_SCREEN_SEED=42, AUTO_SCREEN_KEEP_TOP=0.3, refine_turn_limit=N)` に置き換わる。

- skill 側は turn_limit だけを考えて `switching_game:<N>` を組み立てればよく、screening を使うかどうかの判断は CLI が担う
- `screened_switching_game:...` を明示したケースは `auto_upgrade_team_model` の match が外れてパススルーするため、ユーザー指定の `trials` / `seed` / `keep_top` / `refine_turn_limit` がそのまま使われる
- 閾値未満 (N ≤ 3) の turn_limit、例えば `switching_game:3` は従来どおり pure SwitchingGame で動く
- 既定パラメータ (1000/42/0.3) は `src/payoff/semantics.mbt` の定数で集約管理。調整したい場合はここを書き換える

## Post-hit side effects (Phase 2-4)

`move_meta` に後付けされた post-hit 副次効果は 4 カラム:

- `recoil_num` / `recoil_den` — 反動ダメージ割合。`(0, 1)` なら反動なし。`dmg > 0` のとき `max(1, dmg * num / den)` HP を攻撃者から減算 (ゴースト無効化等で `dmg = 0` の場合は反動ゼロ)
- `self_ko` — `true` なら使用後に攻撃者 HP を 0 にする。**`dmg` によらず必ず発動** (ゴースト相手のじばくでも自爆する canonical 仕様)
- `recharge` — `true` なら次ターン行動不可。`SwitchingGameState.{my,opp}_must_recharge: Array[Bool]` に独立して保持 (`StatusCondition` とは別系統)。やけど+はかいこうせん等が共存可能

上の 3 種 (recoil / self_ko / recharge) は move_meta (m005) 由来で、`pkdx moves` の JSON も同じ名前 (`recoil_num` / `recoil_den` / `self_ko` / `recharge`) で出し、`pkdx select` の `parse_move_json` が読む (既定値は省略)。JSON 入力では DB を引かない。一方、崩れ技 (`is_crash_move`) の自傷とてっていこうせんの最大 HP 反動 (`is_max_hp_recoil_move`) は技名の判定 (`src/damage/move_flags.mbt`) なので、JSON の `name` だけで決まりキーは不要。回復 (`heal_*`、`HealingEffect` の 7 種) / 天候設定 (`weather_set`) / フィールド設定 (`field_set`) は m014 / m015 由来で、同じく JSON のキー (`heal_kind` 等) で届く。

`stat_effects_json` のスキーマは `[[stat, delta, target]]` の 3 要素 (legacy 2 要素 `[stat, delta]` は target=0 として解釈されるので 006 既存エントリとの後方互換あり)。`target`:

- `0` — 自分 (攻撃者) のランク
- `1` — 相手 (防御側) のランク。ターゲットが `hp <= 0` のときは適用しない

post-hit 処理順 (`resolve_post_hit_effects` / team_monte_carlo の `team_apply_post_hit`):
1. damage は呼び出し元で既に適用済み
2. opp-target `stat_effects` を `defender_hp > 0` のときのみ適用
3. self-target `stat_effects` を常に適用
4. recoil (`dmg > 0` かつ `recoil_num > 0`) を適用、HP は `clamp_zero`
5. `self_ko` を常に適用 (`dmg` 無視)
6. `recharge` は `mv.recharge && attacker 生存` のときのみ `must_recharge[active]=true` を立てる

免疫 leg (タイプ / 特性で無効な技) は 2〜4 と 6 を行わず、5 (`self_ko`) と Protean 記録だけを行う。詳細は下記「タイプ / 特性で無効な技 (immune leg)」。

`must_recharge` の消費規則:
- ターン開始時に flag が true だった active は、そのターン `UseMove`/`Mega` を `per_side_attempt` で強制 skip。Switch は許可 (switch 時に flag クリア)
- ターン終了時、**ターン開始時に flag=true だったスロットのみ** flag を false に戻す。ターン途中で新しく立った flag は次ターンに持ち越す

### 相手ダウンの防御特性 (技由来、Showdown `onTryBoost`)

`apply_stat_effects` (`target = 1` かつ `delta < 0`、あまのじゃく反転後) で、所持者の特性が `ability_blocks_opp_stat_drop` を満たすとそのダウンは不発になる。DP (`with_post_hit_effects`) と MC (`team_apply_post_hit`) は同じ関数を通る。

- **クリアボディ / しろいけむり**: 全能力の相手由来ダウンを不発。Champions `tokuseiinfo_syn.json` (`50e7233`) の `TOKUSEIINFO_SYN_029` / `TOKUSEIINFO_SYN_073` はどちらも「相手の技や特性で能力を下げられない。」Showdown は同一の `onTryBoost` body
- **かいりきバサミ**: 攻撃 (index 0) のダウンのみ不発。`TOKUSEIINFO_SYN_052` 「相手の技や特性で攻撃を下げられない。」防御・特攻・特防・素早さのダウンは通る
- **はとむね**: 防御 (index 1) のダウンのみ不発。`TOKUSEIINFO_SYN_145` 「相手の技や特性で防御を下げられない。」攻撃のダウン (なきごえ / いかく) は通る
- **不発のダウンは rank も反応も変えない**。`landed` が立たないので、まけんき / かちき の反応は起きない (Showdown は `AfterEachBoost` が不発のダウンに対して走らない)。くすぐる を はとむね が受けると防御だけ不発で攻撃は下がる。反応は `landed` の能力ごとに 1 回なので、防いだ防御は回数に入らない。はとむね と まけんき は同時に持てないため、はとむね 所持者の攻撃は +2 されない
- **自己ダウン (`target = 0`) は不発にならない**。本文は「相手の技や特性」に限る。Showdown は `target === source` で免除する (インファイト / ばかぢから の自己ダウンは クリアボディ / はとむね でも通る)
- **吸収の上昇は相手ダウンではない**。そうしょく / ひらいしん は `onTryHit` で技を消し、上昇 (`ability_absorb_boost`) だけを書く。消えた技の相手ダウンは `landed` に乗らず、まけんき / かちき は誘発しない。上昇そのものもダウンではないので反応しない
- **命中・回避ランク（シングルとダブル）**: 配列は `[A, B, C, D, S, Acc, Eva]`。命中判定は Showdown `sim/battle-actions.ts` の `hitStepAccuracy`。`boost = clamp(攻撃側の命中 − 防御側の回避, -6, +6)`。`boost > 0` なら `trunc(accuracy × (3+boost)/3)`、`boost < 0` なら `trunc(accuracy × 3/(3-boost))`。命中 101 は必中。ロール用に 100 を超えた値は 100 に落とす。確定変化: どろかけ（命中 -1。ダメージ技の追加効果なので HP 減少・ちからずく・りんぷん）、かげぶんしん（回避 +1）、あまいかおり（回避 -2）、ちいさくなる（回避 +2。ちいさくなる状態は付けない）、とぐろをまく（攻撃・防御・命中 +1）、きりばらい（回避 -1。命中した変化技。まもるで防がれたときは既存経路どおり付かない。変化技なので りんぷん では止まらない）。確率ダウンは だくりゅう（`WAZAINFO_SYN_330`、30%、命中 -1）と ナイトバースト（`WAZAINFO_SYN_539`、40%、命中 -1）。champout available = 1 の M-D 本文で確認した。オクタンほう / どろばくだん / ミラーショット / グラスミキサー は available = 0。既存の `maybe_apply_chance_stat_fanout` / `apply_mc_v130` に載せ、HP 減少・ちからずく・りんぷんのゲートを使う。てんのめぐみは tokusei に無く、他の確率つき能力変化と同じく確率を倍にしない。`chance_stat_spec` はダブルも読むので命中低下も載せる。交代で 7 段とも 0。ダメージキャッシュキーは変えない。入れないもの: つぼをつく、なみだめの回避無視、するどいめ (`TOKUSEIINFO_SYN_051`) / はっこう (`TOKUSEIINFO_SYN_035`) と他の命中特性、天候の命中、たんじゅん。この 2 特性は命中低下と回避無視を見ない。ダブルはスロットあたり長さ 7・場の ranks 28・パック 28 bit。命中判定は攻撃側スロットの命中と防御側スロットの回避を読む。範囲技は対象ごと。自分への変化は使用者スロットだけ。場を対象にする技は防御側の回避を見ない。
- **メタルプロテクト**: 名前が来れば クリアボディ と同じ全能力ブロックをする (Showdown の Full Metal Body)。`champout` `50e7233` の `tokusei.json` に項目は無いので、Champions のプールからは出ない
- **フラワーベール** (`TOKUSEIINFO_SYN_166`, usa `tokuseiinfo_syn.json:5470`, jpn `:5326`): 「味方のくさタイプのポケモンは能力が下がらず状態異常にもならない。」/ "cannot have their stats lowered." シングルでは味方が自分だけなので、所持者自身の `type1` / `type2` がくさのとき、クリアボディと同じく相手由来の負のランクを全能力で不発にする (`ability_blocks_opp_stat_drop`)。いかくもこの条件で不発 (`apply_intimidate_on_entry` の専用 arm。`ability_blocks_intimidate` には入れない)。くさでない所持者 (Champions のフラワーベール種はフェアリー) は従来どおり下がる。自己ダウン (`target = 0`、ばかぢから等) は不発にしない。判定タイプは能力と同じく DP はメガ後 (`effective_combatant`)、MC は raw。テラスタル後のタイプとダブルの味方は見ない
- **通す特性**: いかく 専用の防御特性 (どんかん / マイペース / せいしんりょく / きもったま) は Showdown で `effect.name === 'Intimidate'` に限定されるため技由来のダウンは防がない。ばんけん (Guard Dog) も いかく 専用で、技由来のダウンは通る
- **未対応**: ミラーアーマー (技由来のダウンを使用者へ反射する) は別経路で未モデル (下記「MVP 対象外」)
- **判定に使う特性**: DP は mega 後の実効特性 (`effective_combatant`)。メタグロス (クリアボディ) はメガ進化で かたいツメ になり、ブロックしなくなる。MC はメガした slot を種族へ書き戻すので、以降の raw 特性はそのメガ後特性。メガ前は素の特性。いかくは登場時だけ評価し、メガでは再発動しない

### 吸収特性 — DP / MC

Showdown の `onTryHit` (null を返す): 相手を狙う対応タイプの技 (攻撃・変化) は当たらず、所持者の効果だけが残る。`ability_absorbs_move` が吸収判定、`ability_absorb_boost` がランク、`ability_absorb_heal_denom` / `absorb_healed_hp` が回復を返す。DP は `apply_damage_variants_fanout` 冒頭で `with_absorb_effects` の単一 leaf を返し、`attempt_accuracy` が命中率を 100 にする。MC は `team_apply_post_hit` (上昇と回復だけ行って return)、`mc_try_apply_status` (状態付与をしない)、`mc_attempt_accuracy` (命中 100) で同じ判定を行う。

Champions `tokuseiinfo_syn.json` (`champout` `50e7233`) で吸収経路に載せる特性:

| 特性 | 本文 | モデル |
|---|---|---|
| そうしょく `TOKUSEIINFO_SYN_157` | くさ技で攻撃 +1 | 攻撃 +1 |
| ひらいしん `TOKUSEIINFO_SYN_031` | でんき技を引きつけ、当たらず特攻 +1 | 特攻 +1。シングルなので引き寄せはしない |
| よびみず `TOKUSEIINFO_SYN_114` | みず技を引きつけ、当たらず特攻 +1 | 特攻 +1。シングルは引き寄せない。ダブルは単体だけ寄せる |
| でんきエンジン `TOKUSEIINFO_SYN_078` | でんき技が当たらず素早さ +1 | 素早さ +1 |
| ちくでん `TOKUSEIINFO_SYN_010` | でんき技が当たらず最大 HP の 1/4 回復 | 1/4 回復 (`check_def_immunity` にも収録) |
| ちょすい `TOKUSEIINFO_SYN_011` | みず技が当たらず最大 HP の 1/4 回復 | 1/4 回復 |
| かんそうはだ `TOKUSEIINFO_SYN_087` | みず技で 1/4 回復。ほのおは 25% 増。雨で 1/8 回復、日照で 1/8 減少 | みずの 1/4。ほのおは威力段階の 1.25× 一度 (`get_def_type_resist`。最終 5120 は重ねない)。雨 / 日照の 1/8 は天候 residual（砂チップと同じ段、たべのこしの前） |
| もらいび `TOKUSEIINFO_SYN_018` | ほのお技が当たらず、もらいび状態になる。`BTR_STATE_SYN_121_02` はほのお技の威力 1.5 倍 | 無効 + slot ごとの状態。状態中の炎技だけ威力 ×3/2。未発動の炎技は 1.5 倍しない。交代で解除。ダブルも同じ。引き寄せも特攻上昇も無い |

よびみずは上の表どおり、ひらいしんと同じ特攻 +1 を `apply_self_stage_delta` で書く。シングルは引き寄せない。ダブルは単体のみずを寄せる。どしょく (じめんで 1/4) と うなぎのぼり は本文があるが、この変更の対象外。

かんそうはだのターン終了は `apply_dry_skin_weather_active`（DP `apply_eot` と MC Step 4.1 が同じ関数）。分母は水吸収・砂チップと同じ `combatant_max_hp`。切り捨ての 1/8 で、1 未満は 0（砂の max/16 と同じ。Showdown の間接ダメージ下限 1 は使わない）。ひんしは不変。控えは動かない。判定は DP ではメガ後の実効特性、MC は書き戻し後の raw。大雨・大日照とばんのうがさはモデルに無い。出力が変わるのは、場にかんそうはだがいて雨か日照のターン終了を迎えるときと、かんそうはだがほのお技を受けるときだけ。

- **吸収される技**: 防御側の特性 (DP は mega 後の実効特性) が上表のどれかで、技の解決タイプ (`resolve_effective_move_type`、engine と同じ前段) が対応タイプ、かつ技が相手を狙う。ダメージ技と変化技の両方が対象 (Showdown の `onTryHit` は両方で走る)。生存時の回復は `min(現HP + floor(最大HP / 4), 最大HP)`。満タンでも吸収は起きる。ランクは +6 で頭打ちだが、吸収自体は起きる。
- **吸収されない技** (`is_absorb_non_foe_target_move`、`src/damage/move_flags.mbt`): 自分・味方・フィールド・相手側に作用する技。くさ側は `is_grass_non_foe_target_move` (ねをはる / こうごうせい / せいちょう / コットンガード / ニードルガード / グラスフィールド / アロマセラピー / ジャングルヒール)。ほかは champout `waza.json` (`available=1`) の target 7 自分 (アクアリング / じゅうでん / でんじふゆう)、6 味方 (いのちのしずく / じばそうさ)、10 フィールド (あまごい / にほんばれ / エレキフィールド)、11 相手側 (まきびし)。`pokedex.db` には target 列がないため、同じ名前表で判定する。
- **吸収時に起きないこと**: ダメージ、状態異常、寄生、技由来の回復、ねがいごと、反動、自爆、recharge、相手ダウン、使用者の自己ダウン、接触 proc、道具 proc。残るのは上表のランク上昇と 1/4 回復だけ。Showdown は吸収で `targets` が空になり、`selfDrops` (`spreadMoveHit` の段) まで進まないため、リーフストーム / オーバーヒート の自己とくこう -2 も起きない。
- **Protean / Libero**: 吸収された技でもタイプ固定は記録する。Showdown は `PrepareHit` を `trySpreadMoveHit` の moveSteps (TryHit を含む) より前に実行する。
- **命中**: 吸収は命中判定より前に起きる (Gen 9 の moveSteps は Invulnerability → TryHit → TypeImmunity → TryImmunity → Accuracy)。そのため命中率が低い状態技 (ねむりごな 75 等) でも外れ枝は無く、単一 leaf (確率 1.0) になる。
- **メガしたターン**: `attempt_accuracy` は `turn_start_mega` がフラグを書く前に走る。判定は `effective_hit_pair` (このターンのメガ発動、または既にメガ済みの実効特性・タイプ。Protean ロックはメガ中は外す。技タイプは攻撃側のメガ後特性で `resolve_effective_move_type`)。そうしょく をメガで得るターンは命中 100 で A +1、失うターンはメガ前の吸収を使わず技の命中率で外れる。
- **ランク範囲**: ランク上昇を持つ吸収特性 (そうしょく / ひらいしん / よびみず / でんきエンジン) の所持者は ±6 で追跡する (`ability_tracks_full_stages` → `clamp_rank_for`)。通常特性の ±2 で丸めると、+1 の頭打ちが +2 になってしまう。回復だけの特性 (ちくでん / ちょすい / かんそうはだ) と もらいび は ±2 のまま。
- **もらいび状態**: `SwitchingGameState.{my,opp}_flash_fire` と MC の `own_flash_fire` / `opp_flash_fire` (slot ごと。長さ 0 は未追跡で false)。炎技を吸収した生存中の所持者だけ true (`with_absorb_effects` / `team_apply_post_hit`)。ひんしには付けない。にほんばれなど相手を狙わない炎技は吸収しないので付けない。重ねがけはしない。交代で出ていく slot だけ false (Showdown の volatile。champout は継続ターン数を書かない)。メガでは消さない。実効特性がもらいびのままのときだけ威力が乗る。ダブルは `DoubleFieldHp.flash` のスロットビット（`flash_live = 0` では能力名もタイプも見ない）。生存中の着弾で立ち、交代で消え、サイドチェンジでは体を追う。引き寄せも特攻 +1 も無い。ダメージ平均のキーは `atk_flash`、DP のメモは `ff`。
- **威力**: `BTR_STATE_SYN_121_02` の 1.5 倍は `apply_atk_ability_power` の `move_power * 3 / 2`。状態が立っている攻撃のときだけ能力名をもらいびのまま engine に渡す。未発動で解決タイプがほのおのときは `attacker_for_flash_fire` が能力名を外す。炎以外、もらいび以外は同じ Combatant を返す。同じターンに相手の炎技を先に吸収すると、後攻の炎技から 1.5 倍。先に自分が撃った炎技は未発動のまま。こおりはダメージを受けたときだけ解ける (`help_syn` `help_11_04_01`)。吸収はダメージ 0 なのでこおりのまま状態だけ付く。
- **キャッシュ**: L1 `DamageKey` は `atk_flash_fire` / `def_flash_fire` を持つ。防御側のビットは反射技の Step1 (反射元がもらいび状態) 用。L2 は能力名が鍵なので、未発動の炎技は空の能力名で書き、発動中は CLI と同じ「もらいび + 炎」のエントリを読む。`pkdx damage` は状態を持たないので、特性名もらいびの炎技は従来どおり常に 1.5 倍。
- **出力が変わる入力**: 特性がもらいびで、解決タイプがほのおの技を撃つときだけ。吸収前は 1.5 倍が外れ、吸収後からその slot が交代するまで 1.5 倍。それ以外の入力はダメージも分岐の加算順も変えない。
- **あまのじゃく**: 所持者は特性を 1 つしか持たないため、所持者側の反転は起きない。使用者があまのじゃくでも吸収された技は自己効果を出さないので、反転対象がない (`switching_game_sap_sipper_wbtest.mbt` で確認)。
- **かたやぶり**: 技の解決中だけ、受け手の breakable な特性を見ない (`defender_ability_for_move`)。攻撃側の実効特性が `かたやぶり` で受け手が無視対象のときだけ能力名を外す。それ以外は同じ文字列、同じ Combatant を返す。登場時いかくとターン終了は対象外。ターボブレイズ / テラボルテージは champout `50e7233` の tokusei に無い。L2 の `def_ability` も同じ条件で空にする。
- **瀕死の保持者**: 保持者が瀕死 (HP 0) ならランクは上がらず回復もしない (Showdown は瀕死の対象に技が通らない)。DP (`with_absorb_effects`) と MC (`team_apply_post_hit`) の両方で、生存時のみ上昇と回復を適用する。
- **MC**: 書き戻し後の raw 特性で判定する (DP は mega 後実効特性。メガ前は同じ)。ダメージ技のタイプ / 特性無効を命中 100 にする規則は DP と同じで、防御側の Protean ロックも見る。

### 崩れ技 (Crash damage) — DP / MC

Showdown の `hasCrashDamage` + `onMoveFail` (`data/moves.ts`): **技が命中しなかった leg で使用者が最大 HP の 1/2 を失う**。対象は `is_crash_move` (`src/damage/move_flags.mbt`) の名前表で、とびひざげり / かかとおとし / サンダーダイブ / とびげり (Past 専用、Champions の技プールには無い)。Mind Blown / Steel Beam は丸め (`Math.round`) と multihit の扱いが違い、pokedex.db にも champions.db にも無いので含めない。DB に crash 列は無い (`move_meta` は `recoil_*` / `self_ko` のみ)。

- **消費量**: `max(1, floor(maxHP / 2))`。Showdown は `this.damage(source.baseMaxhp / 2, …)` を `spreadDamage` の `clampIntRange(_, 1)` に通す (`sim/battle.ts:2130`)。`clampIntRange` は `Math.floor` の後に下限 1 を掛ける (`lib/utils.ts:320-326`)。pkdx は `combatant_max_hp` (最大 HP) を使う。Mind Blown / Steel Beam の `Math.round(maxhp / 2)` とは丸めが違う (対象外)。
- **発生する leg**: (a) 外れ (命中判定の失敗。眠りの目覚め枝で技を使って外れた場合も含む: DP は `wake_outs` の `miss = true`、MC は `mc_resolve_attempt` の `missed`)、(b) タイプ / 特性で無効な leg (免疫 leg、`hits_count = 0`)、(c) 吸収 leg (`onTryHit` が null)。どれも Showdown では対象が空になり `trySpreadMoveHit` が false を返すので、`useMove` の `!moveResult` 分岐 (`battle-actions.ts:589-596`) で `MoveFail` (崩れ) が走る。ゴーストへの とびひざげり、じめんへの サンダーダイブ、ちくでん / ひらいしん / でんきエンジン への サンダーダイブ が該当する。吸収 leg では崩れと同時に回復またはランク上昇が起きる (DP は `with_absorb_effects` のあと `with_crash_damage`。MC は `res_immune` で `mc_apply_crash` してから `team_apply_post_hit` が回復する。ダメージ技の吸収は `check_def_immunity` で immune なので、MC は吸収側で二度崩さない)。
- **発生しない leg**: 命中 (ダメージを与えた leg)、眠り / まひ / 反動による行動不能 (`per_side_attempt` の skip は `SideAttempt.miss = false`)、再使用 (`must_recharge`)。まもるで防がれた leg は崩れが起きる (`protect_blocked_state`)。
- **マジックガード**: 消費 0。Showdown `magicguard.onDamage` は `effect.effectType !== 'Move'` で `false` を返す (`data/abilities.ts:2466-2477`)。崩れのエフェクトは `dex.conditions.get('High Jump Kick')` で作られる `Condition` (`effectType` 既定 `'Condition'`、`sim/dex-data.ts:126`) なので対象になる。`ability_blocks_crash_damage` が唯一の判定。ほかの `onDamage` は崩れを防がない: Sturdy / Disguise / Ice Face は `effectType === 'Move'` 限定、Rock Head は `recoil` 限定 (`abilities.ts:3908`)。
- **ひんし**: 現 HP ≤ 消費量なら HP 0。反動 (recoil) と同じく HP 0 で表現し、交代は既存の瀕死処理に任せる。HP は `clamp_zero`。
- **行動順**: 崩れは使用者の行動枠で起きる (`MoveFail` は技の最後)。行動の速い側の崩れは相手の行動より前、遅い側は後。DP は `crash_miss_outcomes` で `move_turn_sign` を使い、同速は両順序の平均 (0.5 / 0.5)。切り替え (Switch) は常に先に解決するので、切り替えの相手がいる外れは崩れが後。MC は Step 3 の `own_first` の順に、各 leg の直後で適用する。
- **眠りで行動不能になった使用者**: 先に行動した相手の眠り技で眠った場合、崩れは起きない (Showdown は行動そのものが起きない)。DP は `action_blocked_by_fresh_status` (`crash_second` の blocked 枝、`with_landing_sleep_consumed`)、MC は `*_blocked_mid_turn` で判定する。どちらも着弾ターンの眠りの 1 回目を `consume_sleep_attempt_on_block` で消費する (崩れは起きなくても消費は起きる。`resolve_moves` と同じ規則)。
- **相手 HP への影響**: 崩れは使用者の HP だけを減らす。相手の HP / 状態 / ランクは変えない。
- **DP の実装位置**: 外れ = `attempt_turn_with_cache` の `(_, _, true)` arm → `miss_self_loss_outcomes` (`SideAttempt.miss` は accuracy miss だけ立つ。てっていこうせん の外れも同じ経路、下記「てっていこうせん」節)。免疫 = `apply_damage_variants_fanout` の `hits_count = 0` leg → `with_crash_damage` (てっていこうせん は `with_max_hp_recoil` を併用、どちらも他方の技では恒等)。崩れ技 / てっていこうせん の外れが無い attempt は従来の arm を通る (`attempt_has_miss_self_loss` が false)。
- **MC の実装位置**: 外れ = `mc_resolve_attempt` の 3 番目 (`missed`) → 各 leg 直後の `mc_apply_crash`。免疫 = `team_perform_attack` の 4 番目 (`immune`) → leg 内の `mc_apply_crash`。`team_perform_attack` の戻り値は 4 要素。
- **既知の差 (DP / MC 共通の既存差分)**: 先の leg で使用者が ひんし になった後、残りの leg の扱いが DP と MC で違う。MC は後の leg を target 生存でゲートする (`own_hps > 0 && opp_hps > 0`)。DP は actor の生存だけを見る (`resolve_moves` の `second_attacker_hps`)。崩れで先行の使用者が ひんし になるケースも、反動による ひんし と同じくこの差分に含まれる。parity テストは相手が行動しない (眠り / 交代) か、後行の使用者が崩れる構成に限っている。
- **テスト**: `switching_game_crash_wbtest.mbt` (DP: 免疫 / 外れ / マジックガード / 両者外れ / 行動順 / 眠り / 同速の確率質量 など) と `team_monte_carlo_crash_parity_wbtest.mbt` (MC の leg 単位 + DP / MC parity の感度ガード)。
- **未対応 (open)**: Mind Blown / Steel Beam (DB に無い)。まもるで防がれた崩れは `protect.mbt`。

### タイプ / 特性で無効な技 (immune leg) — DP / MC

タイプ相性 0 (例: インファイト → ゴースト) と特性による無効 (`check_def_immunity`: ちょすい / よびみず / もらいび / ひらいしん / でんきエンジン / ちくでん / ふゆう / そうしょく / かんそうはだ) は、DP では `compute_damage_variants` が返す `hits_count = 0` の sentinel、MC では `team_perform_attack` の 4 番目の戻り値 `immune` で判定する。この leg は技が当たらないので、DP は `with_immune_effects`、MC は `team_apply_post_hit(immune=true)` と `mc_try_apply_status(immune=true)` で次の 2 つだけを行う。吸収特性 (そうしょく / ちくでん / ちょすい / かんそうはだ のみず / でんきエンジン / ひらいしん / もらいび) は、この免疫 leg より前に `with_absorb_effects` へ入る。ふゆう は回復も上昇も無いので免疫 leg のまま (Champions `TOKUSEIINFO_SYN_026` はじめん技とまきびし / どくびし / ねばねばネット。設置技は未モデルで、使えるじめん変化技はまきびしだけなので吸収経路には載せない)。

- **残るもの**
  - 自爆 (`self_ko`): じばく / だいばくはつ は `selfdestruct: 'always'`。Showdown の `useMove` は対象判定より前に使用者を ひんし にするので、免疫でも倒れる (`battle-actions.ts:564-566`)。
  - Protean / Libero の記録: `PrepareHit` は `TryHit` より前に走る (`battle-actions.ts:652-654`)。`data/abilities.ts` の `protean.onPrepareHit` が記録する。
- **止まるもの**
  - 自己・相手のランク変化 (`stat_effects` の全件)、反動、回復・ドレイン、自己 `recharge` (はかいこうせん 等)、自己交代、状態異常、接触 proc、道具 proc。Showdown は対象が外れ、`trySpreadMoveHit` が `targets` 空で `moveResult = false` を返すため、`spreadMoveHit` (`runMoveEffects` / `selfDrops` / `secondaries`) に届かない (`battle-actions.ts:676-681`, `:1080-1192`)。反動は `hitStepMoveHitLoop` の中でしか適用されない (`:1040-1042`)。
  - しろいハーブ の判定: DP は通らず、MC は通る。理由は「しろいハーブ」節の「吸収 / 免疫 leg」。
- **ifHit の自爆は発動しない**: Memento (おきみやげ) / Final Gambit / Healing Wish (いやしのねがい) / Lunar Dance (みかづきのまい) は `selfdestruct: 'ifHit'` で、`runMoveEffects` の `damage[i] !== false` でしか倒れない (`battle-actions.ts:1342-1344`)。pkdx の `self_ko` は DB (`move_meta`) 上 じばく / だいばくはつ だけなので、この区別を持つ必要はない。
- **未対応: 先の leg で対象が ひんし になった場合**: 2 本目の leg は攻撃側の HP だけを見て解決される (`switching_game_turn.mbt:469`)。Showdown は `getMoveTargets` が空を返して技を失敗させる (`pokemon.ts:841-862`) ので、Protean 記録も崩れ技も起きない。本変更の対象外。
- **命中**: ダメージ技 (`power > 0`) のタイプ無効と `check_def_immunity` は命中判定より前 (`TypeImmunity` / `TryImmunity`)。DP の `attempt_accuracy` と MC の `mc_attempt_accuracy` は命中率を 100 にする。防御側は技が着弾するポケモンの `effective_combatant` (DP はメガ後のタイプ・特性。Protean ロックはメガ中は外し、それ以外は上書き。MC は書き戻した種族の raw 特性 + Protean ロック。メガしたターンは先にロックを外す)。交代は技より先に解決するので、判定対象は交代先であり、出ていくポケモンの無効では交代先への外れを消さない。出ていく側が無効でなくても、交代先が無効なら外れ枝は無い。変化技 (`power <= 0`) で、受け手が状態異常・タイプ・いたずらごころで無効なものは命中率を 100 にし、効果なしの単一 leaf にする (`status_move_fails_on_foe`)。判定は `immune_to_status` / `ability_blocks_status` / こおりの `ability_blocks_freeze` と はれ / `prankster_status_blocked` をそのまま使う。でんじはだけ `move_effectiveness_slots_x4` の 0 倍 (じめん。まひのタイプ免疫はでんきだけで、にらみつけるはじめんに当たる)。受け手は着弾側の `effective_combatant` (メガ後。Protean はメガ中は外す。交代先)。吸収は無効 leaf にしない。命中でも外れでも効果がない入力は分岐が潰れて 1 ULP ずれることがある。粉技（champout `waza.json` classification 6: どくのこな・しびれごな・ねむりごな・キノコのほうし・わたほうし・いかりのこな・ふんじん・まほうのこな。`help_11_15_01` / `help_10_03_00`）は、受け手がくさタイプまたは特性ぼうじんのとき `powder_move_blocked` 経由で命中分岐を作らず効果なし。吸収より後なのでそうしょくは先に吸収する。ぼうじんゴーグルは Champions の道具に無い。ほうしは接触特性の経路のまま。どくタイプのどくどく必中、フィールド、すでに状態異常の相手は命中率を変えない。吸収特性は別。交代先の そうしょく / ちくでん / ひらいしん は対応する変化技を外れの前に吸収し、出ていく側の吸収では交代先への外れを消さない。よびみず は Champions に無く、ダメージ技の水無効だけが残る。
- **参照テスト**: `src/payoff/switching_game_immune_wbtest.mbt` (DP、対照・Protean・そうしょく+しろいハーブ を含む)、`src/payoff/team_monte_carlo_immune_parity_wbtest.mbt` (MC と DP/MC parity)、`src/payoff/switching_game_mega_absorb_wbtest.mbt` (メガターンの吸収 / 無効と命中 100)、`src/payoff/switching_game_immune_switch_wbtest.mbt` (交代先で命中を判定する。出ていく側の無効では外れを消さない。そうしょく の交代先吸収と、じめん から出たあとの かみなりのキバ の外れを含む)。`src/payoff/switching_game_status_immunity_accuracy_wbtest.mbt` (無効な変化技は命中分岐を作らず効果なし。当たる変化技・吸収・交代先は従来どおり)。`src/payoff/switching_game_powder_wbtest.mbt` (粉技はくさタイプとぼうじんに命中分岐なし。そうしょくは先に吸収。どくどく・おにび・あくびは従来どおり)。

### てっていこうせん (最大 HP 1/2 反動) — DP / MC

- **根拠**: Champions `champout/rom-txt/usa/wazainfo_syn.json:13644` "After attacking, the user takes damage equal to 1/2 of its max HP."。Showdown `data/moves.ts` steelbeam は `mindBlownRecoil: true` と `onMoveFail` (`this.damage(Math.round(source.maxhp / 2), ...)`)。能力変化は無い (旧 `pkdx_patch/005` の自己 Def/SpD -2 は m016 で除去)。
- **量**: `Math.round(maxhp / 2)`。非負整数では ceil(maxhp / 2) (奇数 151 → 76)。`battle-actions.ts:1438` (`applyRecoilDamage`)。
- **発動条件** (Showdown の `moveResult` / `totalDamage` に対応):
  - 命中: 実ダメージ (`dmg_for_effects`) > 0 のとき。`applyRecoilDamage` は `move.totalDamage` が真のときだけ呼ばれる (`battle-actions.ts:1040-1041`、量は `:1438`)。ばけのかわ の初撃ブロックは 0 ダメージなので反動なし。
  - 免疫 / 外れ (`MoveFail`): 対象が生存しているとき。対象不在 (`!target` は `battle-actions.ts:525`、`!targets.length` は `:574`) は `MoveFail` (`:591`) に届かず反動なし。外れは `per_side_attempt` の `SideAttempt.miss` (命中判定の外れだけ true。麻痺・睡眠の不発は false。崩れ技と同じフラグを使う)。
  - 行動しない (麻痺・睡眠・反動硬直・ひんし): 技が使われないので反動なし。着弾ターンに眠らされた使用者 (`action_blocked_by_fresh_status`) の外れも同じく反動なしで、眠りの 1 回目が消費される (崩れ技と同じ規則。DP は `miss_self_loss_outcomes` の後攻枝、MC は `*_blocked_mid_turn`)。
- **マジックガード**: 反動を無効化する。Showdown では `magicguard.onDamage` が `effect.effectType !== 'Move'` で弾き、steelbeam の condition は `effectType: 'Condition'` (`dex-conditions.ts`)。Champions `tokuseiinfo_syn.json:3442` "The Pokémon takes damage only from attacks." と一致。DP は mega 後の実効特性。MC は書き戻した種族の raw 特性（メガ前は素の特性）。
- **まもる**: 防がれた命中は対象が生存していれば反動する (`protect_blocked_state`)。Showdown では Protect で `moveResult = false` になり反動は発動する (`moves.ts` の protect `onTryHit` が `NOT_FAIL` (= `''`) を返し、`hitStepTryHitEvent` (`battle-actions.ts:705-713`) で対象が落ちる)。Champions の技説明は反動に触れないので、この Showdown の扱いを採る。
- **順序**: 反動は使用者の leg の位置 (行動順) で適用する。DP は崩れ技と同じ `miss_self_loss_outcomes` (`switching_game_crash.mbt`) が外れ leg を行動順に挿入し、同速は両順序を 0.5 ずつ平均する。両者とも外した場合、崩れ技同士は順序に依らないが、反動は対象の生死を見るため両 leg を行動順に解決する (先に倒れた側には反動が入らない)。MC は `team_rollout` Step 3 の各 leg (`own_missed` / `opp_missed` → `mc_apply_miss_self_loss`)。
- **自己 KO**: HP は 0 床でクランプ。反動は実ダメージ適用の後 (対象の KO が先) に入る。MC は all-KO で即 return する既存 leg と同じ扱い。
- **参照テスト**: `src/payoff/switching_game_max_hp_recoil_wbtest.mbt` (DP: 命中・奇数丸め・感度・マジックガード・自己 KO・対象不在・免疫・外れの順序・外れ確率・`miss` フラグ)、`src/payoff/switching_game_miss_self_loss_wbtest.mbt` (DP: 崩れ技とてっていこうせんの同時外し・両者外しの行動順・同速の平均・着弾ターンの眠り)、`src/payoff/team_monte_carlo_max_hp_recoil_parity_wbtest.mbt` (MC leg 単位・ばけのかわ・`mc_resolve_attempt` の `missed`・DP/MC 値の parity・着弾ターンの眠り parity)、`src/damage/steelbeam_flags_test.mbt` (メガランチャー対象外・フラグ)、`src/migrate/m016_steelbeam_test.mbt` (データ)。

### まもる系 (Protect) — DP / MC

シングルの全身ガードだけ。`src/payoff/protect.mbt`。champout `50e7233` の `available = 1`。

- **技**: まもる (`WAZAINFO_SYN_182`) / みきり (`_197`) は技を防ぐ。キングシールド (`_588`) は攻撃を防ぎ、接触で攻撃 -1。ニードルガード (`_596`) は技を防ぎ、接触で最大 HP の 1/8。トーチカ (`_661`) は技を防ぎ、接触でどく。優先度は `waza.json` の +4。行動順は既存の実効優先度。
- **連続成功率**: 本文「連続で使うと成功率が前に使った時の１／３」。初回は連続ではないので確率 1 の 1 枚 (分岐を作らない)。次は 1/3、1/9、…。下限 1/729 は本文に無い。Showdown `conditions.ts` の stall (`counterMax` 729) で止める。失敗・不使用・自分の交代で 0。相手の交代では残す。
- **解除と貫通**: フェイント (`_364`) とゴーストダイブの解放 (`_566`) は守りを解除して当たる。接触の追加効果は出さない。なみだめ (`_715`) は無視して当たり、本文は解除と書かないので旗は残す。ふかしのこぶし (`TOKUSEIINFO_SYN_260`) とかんつうドリル (`_311`) は接触ダメージを 1/4 にし、守りの追加効果は残す。1/4 の丸めは本文に無い。`round5(_, 1024)`。えんかく (`_203`) は接触ではない。
- **防いだ技**: ダメージと技の追加効果は無い。プロテアン、自爆、崩れ、てっていこうせん (対象が生存しているとき) は残る。
- **行動前の順**: ひるみ、メロメロ、こんらん、まひ、命中のあとに技が解決する。まもるは行動できたときだけ成功する。バインドは行動を止めない。2ターン技の溜めは攻撃ではない。ゴーストダイブの姿隠し中は当たらず、解放だけ守るを貫通する。
- **サイコフィールド**: まもる系は自分対象なので、優先度 > 0 の無効より前に解決する。他の優先度技は従来どおり。
- **状態**: `my_stall` / `opp_stall` と `my_protect` / `opp_protect`。旗はターン末で 0。全部 0 のとき `settle_protect` は同じ state を返す。まもる系が選択肢に無い入力は、この分岐にも確率の加算順の変更にも入らない。
- **入れない**: `available = 0` のブロッキング、スレッドトラップ、かえんのまもり、シャドーダイブ、ハイパードリル、パワフルエッジ、たたみがえし、トリックガード。パワフルハーブは itemname に無い。こらえるは同じ 1/3 文だが攻撃を無効にしない。ワイドガード / ファストガード / サイドチェンジはダブル。くちばしキャノン、キングシールドのシールドフォルム、Showdown の「最後に行動したまもるは失敗」は入れない。

### ねむり (Champions 規則) — DP / MC

本家テキスト (Champions。`champout/rom-txt/usa/help_syn.json:26333`):

> After a Pokémon is put to sleep, it will remain asleep on its first turn, it will have a 1-in-3 chance of being cured on its second turn, and it will be cured on its third turn. A Pokémon that used the move Rest has no chance of being cured until its third turn.

JP (`champout/rom-txt/jpn/help_syn.json:23848`): 「ねむり状態になってから　１度目は技が使えない。２度目は　１／３の確率で回復する。３度目は　回復する。技ねむるでは　３度目まで回復しない。」 ねむる は `wazainfo_syn.json:2130` "The user falls asleep for 2 turns."、あくび は `wazainfo_syn.json:5264` "Makes the target drowsy."。

**状態表現** (`src/model/status_condition.mbt`):

- `Sleep(n)` — 通常ねむり (ねむり技、あくび経由)。眠ったまま技を出そうとするたびに `n` を 1 減らす。`n >= 2`: 確定で眠ったまま。`n == 1`: 1/3 で目覚めて行動 (命中判定あり)、2/3 で `Sleep(0)`。`n == 0`: 確定で目覚めて行動 (命中判定あり)。
- `RestSleep(n)` — ねむる 由来。`n >= 1`: 確定で眠ったまま、`n == 0`: 目覚めて行動。2 回目の抽選が無いのが `Sleep` との違い。`apply_healing` (`switching_game_effects.mbt`) が `RestSleep(2)` を直接書く。満タン失敗 / ふみん・やるき・スイートベール / エレキ・ミストの gate は従来どおり。
- `Drowsy(1)` (あくび) → EOT で `Drowsy(0)` → 次の EOT で `Sleep(2)`。Yawn 由来も通常ねむりの規則に従う。

**試行の数え方** (`per_side_attempt` / `mc_resolve_attempt`):

- 「眠らされてから技を出そうとした回数」を数える。先攻が眠らされる場合 (行動後に着弾) は翌ターンが 1 回目。
- 後攻が同ターンに眠らされる場合は、着弾ターンの行動 (眠ったまま) が 1 回目になる。`action_blocked_by_fresh_status` の枝で `consume_sleep_attempt_on_block` が `Sleep(2)` を `Sleep(1)` に進める (DP `transition_with_cache` と崩れ外れ時の `crash_second`、MC の mid-turn block 2 箇所)。Showdown `slp.onBeforeMove` が後攻の着弾ターンにも走るのと同じ。
- 交代: 眠りのカウンタは据え置き (交代は試行ではない。`per_side_attempt` は `Switch` で `Sleep` を進めない)。Champions 本文は交代を扱わないため Showdown に合わせた (`dl-pokemon/pokemon.ts:1530` の `clearVolatile` は boosts / volatiles を消すが status / statusState は残す)。
- 確率の枝: `Sleep(1)` の目覚め枝は `SLEEP_SECOND_TURN_WAKE_RATE` (= 1/3) × 命中。skip 回数は 1 (確率 1/3) か 2 (確率 2/3)。`RestSleep(2)` は skip 回数 2 固定。

**Showdown との比較** (`dl-conditions/conditions.ts` の `slp`: `startTime = random(2,5)`、`onBeforeMove` で減算、0 で目覚め。Rest は `time = 3` (`dl-moves/moves.ts:14959` 付近) なので 2 skip 後に目覚め、`RestSleep(2)` と一致): Showdown の通常ねむりは skip 回数が 1〜3 の一様分布。Champions 規則では 3 回目が確定目覚めのため skip は最大 2。Yawn は Showdown の volatile が 2 残留で `slp` を付与する (`moves.ts:21133` 付近) ので、付与から 2 ターン目の終わりに眠り、その次の試行が 1 回目 — pkdx の `Drowsy` 経路と一致。

**未対応 / 既知の近似**:

- ねごと / いびき (眠り中に使える技、JP help_syn.json:23848 "いびき　ねごと以外の技が使えない") は未モデル。眠りの行動制限は全技共通。
- はやおき (Early Bird、`tokuseiinfo_syn.json:1554` "awakens from sleep twice as fast") は未モデル。
- エレキ / ミストフィールドは眠りの付与のみ阻止 (`help_syn.json:28394` "they cannot fall asleep")。目覚めには影響しない。
- **同ターン再眠りの順序近似 (既存、DP / MC 共通)**: 目覚め抽選は `attempt_turn_with_cache` (DP) / 行動試行 (MC) で行動前に pre-turn 適用される。後攻が 2 回目 (1/3) で目覚めた直後に、同ターン先攻の眠らせ技が再び眠らせると、その標的は行動前にブロックされる。本家では先攻の技は眠ったままの標的に失敗し、標的は目覚めて行動する。Sleep(0) の既存挙動と同じ。例: 速い Spore 使いが遅い標的を毎ターン眠らせる fixture は DP / MC ともに標的が 0 回行動する。parity は取れるが期待値は本家とずれる。follow-up として「目覚めを後攻の leg 直前に適用する」順序修正が必要 (DP `transition_with_cache` と MC の mid-turn 2 箇所を同時に変える)。
- **参照テスト**: `src/payoff/switching_game_sleep_wbtest.mbt` (DP 分布・Rest・あくび・交代・着弾消費)、`src/payoff/team_monte_carlo_sleep_parity_wbtest.mbt` (MC 分布、DP/MC parity、感度ガード)、`src/payoff/team_monte_carlo_test.mbt` (着弾ブロックの MC 回帰)。

### こおり (Champions 規則) — DP / MC

本家テキスト (Champions。`champout/rom-txt/usa/help_syn.json:26184`):

> The Pokémon can't use almost any moves but has a 25% chance of being cured each time it tries to do so. The Pokémon will be cured on its third turn after becoming frozen or if it takes damage from a Fire-type move or certain other moves. Ice-type Pokémon are unaffected.

こおりタイプは凍らない (`help_syn.json:23193` "Ice Types ・ Cannot be frozen")。麻痺の 12.5% は同じ節の `help_syn.json:26071` (「12.5% chance of being unable to use moves」) で、`PARALYZE_SKIP_RATE` の根拠。

**状態表現** (`src/model/status_condition.mbt`):

- `Freeze(n)` — こおり。凍ったまま技を出そうとするたびに試行として数える。`n >= 1`: 25% (`FREEZE_THAW_RATE`) で解凍して行動 (命中判定あり)、75% で `Freeze(n-1)`。`n == 0`: 確定で解凍して行動 (命中判定あり)。付与時は `Freeze(2)`。
- 3 回の試行で必ず解凍する: 1 回目 1/4、2 回目 3/16、3 回目 9/16 (`switching_game_freeze_wbtest.mbt` の分布テスト)。
- 解凍技 (defrost) を使う凍った使用者は、乱数なしで行動前に解凍する (命中判定あり、外れても解凍)。対象は本文で「使用者を解凍」と書く フレアドライブ (`wazainfo_syn.json:7480`) / かえんボール (`:13396`) / もえつきる (`:12460`、炎タイプ使用者のみ) / ねっとう (`:9816`) / ねっさのだいち (`:14386`)、本文が黙る シャカシャカほう (`:15924`) は Showdown `flags.defrost` で補う。

**解凍 (こおり → None)**:

- 与ダメージのある 炎タイプ の攻撃技 (変化技は除く) が命中すると、二次効果より前に解凍する。本文 "takes damage from a Fire-type move" / Showdown `frz.onDamagingHit`。ダメージ 0 (ばけのかわ / 無効) では解凍しない。
- thawsTarget 技 (ねっとう / ねっさのだいち。本文 "Cures the user and target of being frozen"、`:9816` / `:14386`。シャカシャカほう は Showdown 補完) は命中後、二次効果の後に相手を解凍する (Showdown `onAfterMoveSecondary`)。凍っている間は やけど の二次効果が付かない。

**付与**:

- 技の追加効果 `status_effect` (FreezeKind、確率 %)。DB: `pkdx_patch/017_move_meta_freeze/data.json` (m017) が れいとうビーム / ふぶき / れいとうパンチ / こおりのキバ / フリーズドライ を 10% で投入 (本文 `wazainfo_syn.json:636` / `:658` / `:38` / `:8136`。フリーズドライ の `:11178` は凍結に触れないので Showdown の 10% で補う)。
- **トライアタック は未対応**: 本文 `:2208` "20% chance of leaving the target burned, frozen, or paralyzed" は 3 種を 1/3 ずつ振るが、`status_effect` は単一の種類と整数確率しか持てない (6.67% は表せない)。やけど / まひ の 3 分岐も同様に未モデル。
- 付与をブロックする条件 (`maybe_apply_status_fanout` / `mc_try_apply_status`): こおりタイプ、ミストフィールド (grounded、既存の `field_blocks_status`)、はれ (`Weather::Sun`)、マグマのよろい (`tokuseiinfo_syn.json:1348` "The Pokémon cannot be frozen.")、りんぷん (`:606` "immune to additional effects from attacks"、`power > 0` の技の追加効果のみ。やけど / まひ / どく / もうどく にも同じ規則で、下の節)、きよめのしお / はれのリーフガード / くさのフラワーベール (`ability_blocks_status`、下の状態異常免疫)。エレキフィールドは凍結を止めない (`field_blocks_status`)。既存の状態異常がある相手には付与しない (状態異常は同時に 1 つ)。
- はれ (Harsh Sunlight、`help_syn.json:27747`) の本文は凍結に触れない。Showdown `sunnyday.onImmunity` (`frz` → false) を採用 (判断事項)。
- きよめのしお / リーフガード (はれ) / フラワーベール (自分がくさ) は全状態異常の一部としてこおりも止める (`ability_blocks_status`)。ぜったいねむりは Champions の `tokusei.json` に無い。

**試行の数え方と行動時点の解決** (`per_side_attempt` / `mc_resolve_attempt`):

- 凍結の試行は「凍ってから技を出そうとした回数」。先攻が凍らされる場合 (行動後に着弾) は翌ターンが 1 回目。後攻が同ターンに凍らされる場合は、着弾ターンの行動試行が 1 回目 (#203 の眠りと同じ数え方)。この試行の 25% は本文どおり有効。
- 交代: 凍結カウンタは据え置き (交代は試行ではない)。`Switch` は `Freeze` を進めない。
- **行動時点の解決** (`freeze_roll_deferred` / `resolve_pending_freeze_attempt`、MC は Step 3): 両者が技を出す場合、相手の技が解凍 (炎の命中 / thawsTarget) か凍結 (こおりの追加効果) をしうるとき、その側の解凍抽選と命中は自分の行動時点で振る。先攻の技の結果 (解凍 / 凍結) が後攻の試行に反映される。遅らせない枝は事前抽選のままで、分布は同一。Showdown `frz.onBeforeMove` が行動時点で走るのと同じ順序。
- 後攻が凍らされた着弾ターンの試行は 25% の抽選を受ける。眠りの `consume_sleep_attempt_on_block` のように確定で行動を止めない (本文が「試行のたびに 25%」と書くため)。

**Showdown との比較** (`crash-scratch/freeze-showdown/conditions.ts` = `data/conditions.ts` の `frz`):

- 解凍確率: Showdown `frz.onBeforeMove` は `randomChance(1, 5)` = 20%。Champions 本文は 25% なので本文を採る。凍結の 3 ターン目の確定解凍は Showdown に無く本文由来 (Showdown の凍結は解凍されるまで続く)。
- 解凍技: `onModifyMove` で defrost 技は解凍後に技を出す (Showdown と同じ)。Burn Up は使用者が炎タイプでないと defrost されず、通常の試行になる (下記の未対応)。
- 炎の命中: `onDamagingHit` (`move.type === 'Fire' && move.category !== 'Status'`) と同じ。Polar Flare の例外 (`polarflare`) は Champions プールに無いので実装していない。

**未対応 / 既知の近似**:

- トライアタック (上記)。フレアドライブ 等の反動は既存の反動モデルのまま。
- もえつきる を炎タイプでない使用者が使った場合の「失敗」は未モデル (通常の試行として扱い、解凍しない。使用者の技は通常どおり解決)。
- 凍結の付与源は技の追加効果だけ (m017 は こおり 行のみ)。やけど / まひ / どく / もうどく の追加効果は m018 で投入 (下の節)。ひるみは未モデル。
- れいとうビーム 等の ふぶき「雪で必中」は未モデル (命中は 70 のまま)。こおりのキバ のひるみ 10% は未モデル。
- 「行動時点の解決」は凍っている側と凍らせる技の組み合わせだけに適用する。他の経路 (交代 / 行動しない相手) は事前抽選 (分布は同一)。
- **参照テスト**: `src/payoff/switching_game_freeze_wbtest.mbt` (試行の枝・分布・付与ブロック・解凍・着弾抽選・交代)、`src/payoff/team_monte_carlo_freeze_parity_wbtest.mbt` (MC の枝と真理値表、DP/MC parity と感度ガード)、`src/migrate/m017_freeze_test.mbt` (move_meta 投入の冪等性)。

### 攻撃技の二次状態異常 (やけど / まひ / どく / もうどく) — DP / MC

本家テキストの例 (`champout/rom-txt/usa/wazainfo_syn.json`、ラベル行の番号):

- やけど: ほのおのパンチ `:16` "Has a 10% chance of burning the target." / ねっとう `:9816` "Has a 30% chance of burning the target. Cures the user and target of being frozen."
- まひ: かみなりパンチ `:60` "Has a 10% chance of paralyzing the target." / でんじほう `:2936` "Paralyzes the target." (確率の記述なし = 100%)
- どく: ヘドロばくだん `:2848` "Has a 30% chance of poisoning the target." / キラースピン `:15152` "Poisons targets." (確率の記述なし = 100%)
- もうどく: どくどくのキバ `:5612` "Has a 50% chance of badly poisoning the target."

免疫・ブロック・既存の効果 (本文。判定は `secondary` 側の SSoT に従う):

- 免疫: ほのお は やけど (`help_syn.json:22637` "Fire Types ・ Cannot be burned")、でんき は まひ (`:22714` "Cannot be paralyzed")、どく / はがね は どく・もうどく (`:23003` / `:23500` "Cannot be poisoned or badly poisoned")。
- 特性: りんぷん (`tokuseiinfo_syn.json:606` "immune to additional effects from attacks") はダメージ技の追加効果を全 kind で止める。ちからずく (`:4170` "moves lose their additional effects, but ... boosted by 30%") は使用者の追加効果を失う。
- 効果 (既存): やけど は 1/16 EOT と物理半減 (`help_syn.json:25934`)、どく 1/8 EOT (`:25672`)、もうどく n/16 (`:25785`)、まひ は 12.5% 行動不能と素早さ半減 (`:26069`)。

**投入 (m018)**: `pkdx_patch/018_move_meta_status/data.json` (33 行、`src/migrate/m018_move_meta_status.mbt`)。各行の確率と行番号は m018 の doc コメントに列挙。内訳は やけど 14 (ほのおのパンチ 10 / かえんほうしゃ 10 / だいもんじ 10 / ねっぷう 10 全体 / ブレイズキック 10 / フレアドライブ 10 / ほのおのキバ 10 / ふんえん 30 全体 / ねっとう 30 / れんごく 100 / かえんボール 10 / ねっさのだいち 30 / ひゃっきやこう 30 / シャカシャカほう 20 全体)、まひ 10 (かみなりパンチ 10 / のしかかり 30 / １０まんボルト 10 / かみなり 30 / でんじほう 100 / とびはねる 30 / ボルテッカー 10 / かみなりのキバ 10 / ほうでん 30 全体 / ほっぺすりすり 100)、どく 8 (ヘドロばくだん 30 / どくづき 30 / クロスポイズン 10 / ダストシュート 30 / ヘドロウェーブ 10 全体 / シェルアームズ 20 / どくばりセンボン 50 / キラースピン 100 全体)、もうどく 1 (どくどくのキバ 50)。既存行 (フレアドライブ / ボルテッカー) は ailment 列だけ上書きし recoil を残す。m017 の こおり 行は触らない。

**投入しない技**: トライアタック `:2208` (やけど / こおり / まひ を 1/3 ずつ = 6.67%。単一の `status_effect` と整数確率で表せない)、フェイタルクロー `:14448` (どく / まひ / ねむり の 3 種。ねむりは本 PR の対象外)、しっとのほのお `:14120` (同ターンに相手の能力が上がった時だけ。能力上昇の追跡が必要)、くちばしキャノン `:12588` (接触技を受けた後に攻撃者をやけどにする別の仕組み)。

**判定規則** (DP `maybe_apply_status_fanout` + `secondary_gated_move` / MC `mc_try_apply_status`):

1. 追加効果は命中ごとに独立に抽選する (連続技は hit ごと。既存の per-hit 規則)。
2. この命中で相手の HP が減ったときだけ付く (`secondary_gated_move` の `hp_lost`。DP は `actual_dmg`、MC は `before - res_hp`)。ばけのかわ が初撃を吸収した命中は chip (最大 HP / 8) で HP が減るので付く (Showdown fallback、判断事項 1)。タイプ免疫と 特性による吸収 (そうしょく) は HP を減らさず、呼び出し元で抜けるので付かない。瀕死の対象 (HP 減少なし) にも付かない。命中で倒れた対象は HP 0 なので `maybe_apply_status_fanout` が付与しない。
3. 対象が既に状態異常なら付かない (こおり の凍結中も含む)。タイプ免疫。ミストフィールド (grounded) で止まる。エレキフィールドは止めない (既存の `field_blocks_status`)。
4. りんぷん (ダメージ技のみ) と ちからずく (攻撃側) で止める。マグマのよろい と はれ は こおり だけ止める。じゅうなん / めんえき / すいほう / ねつこうかん / きよめのしお / リーフガード (はれ) / フラワーベール (くさ) は `ability_blocks_status` で変化技と追加効果の両方を止める。
5. 変化技 (power 0) の状態異常は追加効果ではなく命中後の直接効果で、りんぷん・ちからずく の影響を受けない。
6. 凍結解除: 炎のダメージ技の命中で凍結が解けた後は、同じ技の追加効果が付く (解凍は二次効果より前)。ねっとう / ねっさのだいち の解凍は二次効果の後 (既存の thawsTarget 規則)。
7. 後攻が先攻の技で やけど になった場合、後攻の物理攻撃は行動時点の状態で半減する (`resolve_moves` の `second_burn` / MC の `opp_burn_now`)。まひ の 12.5% 行動不能は行動時点では振らない (下記の既知の近似)。

**DB 経路の正規化 (二重抽選の防止)**: `move_meta.ailment_chance` は変化技では命中率と同値 (おにび 85 / 命中 85、でんじは 90 / 命中 90、ねむりごな 75 / 命中 75 など。champions.db の `move.accuracy` と一致を確認済み)。命中は `move.accuracy` で既に抽選されるので、DB 経路の変化技の `status_effect` は確率 100 に正規化する (`normalize_status_effect_chance`、`src/db/query_moves.mbt`)。正規化しないと 命中 × 確率 の二重抽選になる。ダメージ技の二次効果は ailment_chance が追加効果の確率なのでそのまま残す。JSON 入力 (`pkdx select`) の `status_effect` は従来どおりで、変化技の確率は命中後の確率として扱う (命中率は `accuracy` に書き、JSON の `accuracy` を 100 のままにする既存の入力はそのまま有効)。

**payoff への接続**: `pkdx moves` の JSON (`src/cli/format_moves.mbt` `moves_to_json`) は `status_effect` を `{"kind":和名,"chance":N}` で出す。`pkdx select` の `parse_move_json` は同じ形を読むので、DB の行は nash スキル経由の select まで届く。キーは既定値 (None) のとき省略する (キー無し = None と同じ結果)。変化技の確率は上記「DB 経路の正規化」で 100 に揃っているので、JSON 経由でも 命中 × 確率 の二重抽選は起きない。手書きの JSON 入力では、変化技は `accuracy` に命中率を書き `chance` は 100 にする (`chance` にも命中率を入れると二重抽選になる)。回帰テスト: `src/payoff/cli_select_moves_roundtrip_wbtest.mbt` (DB 実値の往復)、`src/cli/format_moves_wbtest.mbt` (出力形式)。

**Showdown との比較** (本文が沈黙する点だけ補う。今回の 33 行は全て本文の確率で足り、Showdown の確率は使っていない。以下は規則の照合のみ、`crash-scratch/freeze-showdown/abilities.ts` と `crash-scratch/mega-showdown/battle-actions.ts`):

- ちからずく: Showdown `sheerforce.onModifyMove` は `move.secondaries` を削除して追加効果を失わせ、`onBasePower` の 1.3 倍 (`[5325, 4096]`) も `hasSheerForce` の技 (= 追加効果のある技) だけに掛ける。pkdx も、今剥がしている追加効果 (`status_effect` と `flinch_chance` と `confusion_chance`) があるダメージ技だけに同じ 5325/4096 を掛ける (`move_has_sheer_force_effect`)。Showdown が追加で落とす `move.self` (自分の能力低下) や `hasSheerForceBoost` (じゅうでん / オーダーアップ) は、pkdx がそれらを剥がしていないので威力も掛けない。下の「ちからずく の威力」。
- りんぷん: Showdown `shielddust.onModifySecondaries` は `effect.self` でない追加効果を全て落とす。本 PR の規則 (ダメージ技の追加効果を全 kind で止める) と一致。

**判断事項 (Judgment calls)**:

1. **HP が減った命中だけ追加効果 (ばけのかわ の chip を含む)。Showdown fallback。** Champions 本文 (`tokuseiinfo_syn.json:6600`、LabelName 行、本文は OriginalText の "loses 1/8 of its max HP instead of taking the damage") は chip だけを述べ、追加効果には触れない。字面の Showdown では、`disguise.onDamage` が 0 を返し (`crash-scratch/dl-abilities/abilities.ts:970-976`)、`battle-actions.ts:1146` / `:1164` の `if (!damage[i] && damage[i] !== 0) targets[i] = false` は 0 ダメージの対象を残すので、追加効果は走る。本 PR はこれを採る: ばけのかわ の初撃でも 100% まひの ほっぺすりすり は まひ を入れる。コードを読んだ限り、b102445 (#208) も ばけのかわ の chip で こおり を付けていた (gate なし)。本 PR の gate 追加で一度落ちたため、同じ規則に戻した (こおり も同じ gate)。タイプ免疫・吸収 (そうしょく)・瀕死は HP を減らさないので付かない。
2. **二ターン技 (とびはねる `:6368`) は 1 ターンの近似で扱う**。pkdx は溜ターンを持たず、二ターン技も 1 ターンの技として解決する (既存)。まひ の追加効果はその命中ターンに付く。
3. **確率の記述がない技 (でんじほう / ほっぺすりすり / れんごく / キラースピン) は 100%**。本文 "Paralyzes the target." / "Burns the target." / "Poisons targets." を確定と読む (Showdown も chance 100 で一致)。
4. **ちからずく の威力 1.3 倍は、剥がす追加効果がある技だけ** (`move_has_sheer_force_effect`)。以前は全技に掛かっていた。詳細は「ちからずく の威力」。
5. **りんぷん は こおり 以外の kind にも効かせる**。m017 の時点では こおり だけだったが、本 PR で ダメージ技の追加効果 (やけど / まひ / どく) へ広げた (本文 `:606` は種類を限定しない)。

**未モデル (既知の近似・未対応)**:

- フリンチ (ひるみ): こおりのキバ / ほのおのキバ / かみなりのキバ / 等。ひるみは本 PR の範囲外 (別 PR)。フリンチを足す時は、行動前の「ひるみ」判定を後攻の行動前に入れる (`action_blocked_by_fresh_status` と同じ位置) 必要がある。
- 複数状態異常の技: トライアタック (3 種 6.67% ずつ)、フェイタルクロー (どく / まひ / ねむり 各 10%)。単一の `status_effect` では表せない。
- 威力が条件で 2 倍になる技: ひゃっきやこう (状態異常の相手に 2 倍)、どくばりセンボン (毒の相手に 2 倍)、のしかかり (ミニマイズの相手に 2 倍)。確率の部分だけ入れ、威力は既存どおり (未モデル)。
- 特性 (反射・EOT。免疫は下の節でモデル済み): シンクロ `:926` (反射)、ふしょく `:6658` (毒・鋼 相手にも毒)、こんじょう `:2126` (状態異常中の攻撃 1.5 倍、やけどの物理半減無効)、ポイズンヒール `:3144` (毒中の回復)。未モデル。
- マジックガード: 状態異常の EOT (やけど / どく / もうどく) のダメージを防がない (既存の `eot_slip_active` が見ない)。
- ちからずく が能力変化 (`stat_effects`) を剥がさない。威力も掛けない (上記「ちからずく の威力」)。Showdown は `move.self` を消して 1.3 倍にする。
- 天候による命中 (かみなり の雨 / 晴れ の命中 50%)、ミニマイズ、フィールド効果の追加効果 (たつまき 等) は未モデル。
- 技由来でない状態異常 (ほのおのからだ 等の接触特性、とびだすハバネロ 等の接触持ち物) は `apply_contact_proc_fanout`。攻撃側の `ability_blocks_status` が付与を止める (本文は付与源を限定しない。MC に接触 proc は無い)。
- 変化技 (`power = 0`) の状態異常の命中・確率は既存のまま。JSON 入力で `accuracy` と `status_effect.chance` の両方に値を入れると二重抽選になる (既存の入力契約。DB 経路は正規化済み)。
- Champions に無い (参考): Serene Grace (てんのめぐみ 0 体。tokusei.json の 10 言語すべてで Index 32 が欠番、personal.json の特性 ID にも無い)、Covert Cloak (かくれみの: items に無し)。

**ターン終了時の やけど / どく / もうどく** (`eot_slip_active`。分母は `combatant_max_hp`):

Champions 本文 (`champout/rom-txt/usa/help_syn.json`):

- `help_11_03_02` Burned: 毎ターン終了時に最大 HP の 1/16。物理技のダメージは半減。ほのお は受けない。
- `help_11_03_00` Poisoned: 毎ターン終了時に最大 HP の 1/8。どく と はがね は受けない。
- `help_11_03_01` Badly Poisoned: 終了時ダメージは最大 HP の 1/16 から始まり、次は 2/16、その次は 3/16、と増える。交代して出直すと 1/16 に戻る。どく と はがね は受けない。
- `help_11_05_08` Toxic Spikes: 交代で出てきた相手を どく にし、2 層なら もうどく にする。終了時ダメージではない。ひこう や ふゆう は受けず、どく タイプが出ると消える。

DP (`apply_eot` step 4) と MC (`team_rollout` step 4.4) は同じ関数を同じ分母で呼ぶ。

- 分母はバトルの HP プール `combatant_max_hp`。初期 HP、終端の HP 比、再生力、砂・回復と同じ。以前は slip の分母がプールより大きく、DP / MC 差は式の違いではなく、その大きい chip が瀕死の閾値を跨ぐことだった。DP は 16 乱数の平均ダメージ、MC は 16 乱数の 1 つを引く。chip が閾値の近くまで HP を押し下げると、平均では倒れて MC の一部の乱数では残る (またはその逆) ので終端値が割れる。まひには終了ダメージが無く、差も出ていなかった。以前のノートが HP を書かずに残していた組 (特殊 威力 70、4 ターン): やけど 30% は DP -0.400 / MC -0.198、どく 30% は DP 0.020 / MC 0.142、まひ 30% は DP -0.839 / MC -0.835。
- 切り捨ては整数除算。やけど `max/16`、どく `max/8`、もうどく `max * n / 16` (n は 1 から)。付与されたターンの終了から入る (行動の後)。もうどくのカウンタは付与時 0 で、最初の終了時に 1 になる。
- n の上限は 15。本文は "and so on" で上限を書かない。上限が無いと DP の状態が無限になるので、Showdown の stage 上限 15 に合わせる。交代で 0 に戻す (本文の出直し)。
- ダメージが残り HP 以上なら HP は 0。すでに HP が 0 以下なら追加ダメージは無く、もうどくのカウンタも進まない。本文は倒れる時点を書かない。Showdown はひんしのポケモンに residual を掛けない。
- タイプ免疫は付与時に見る。終了時には再判定しない。ふしょく は未モデルなので、どく・はがね がどく状態のまま終了ダメージを受ける経路は無い。
- どくのトゲ の層数は終了ダメージの倍率にならない (交代時の状態異常)。

Showdown との差 (意図的):

- `this.damage` は 1 未満を 1 に切り上げる (`clampIntRange`)。本文は「最大 HP の何分の一」とだけ言う。max が 16 未満のやけどの 0 は 0 のまま。
- もうどくは Showdown が `floor(max/16) * stage` (1/16 を先に切ってから段数を掛ける)。pkdx は `floor(max * stage / 16)`。max 200、stage 2 では 24 と 25。本文の "2/16 of max HP" は積を切る側に合わせる。
- ねつこうかん (`TOKUSEIINFO_SYN_085`) はやけどのダメージを半減する。未モデル。ポイズンヒール (`TOKUSEIINFO_SYN_090`) はどく・もうどくでも最大 HP の 1/8 を回復する。未モデル (上の未モデル一覧)。マジックガードは Champions の特性本文に無い。`eot_slip_active` は状態異常の終了ダメージを特性で止めない。

残る DP / MC 差 (サンプル誤差ではなく、16 乱数を分岐させない既知の近似。ひるみの節と同じ):

終了ダメージの分母を直したあとも、ダメージ乱数の平均 (DP) と 1 つの乱数 (MC) が瀕死の閾値のどちら側にいるかで終端値が割れることがある。特殊 威力 70 の乱数は 55 から 66 で、4 発の平均は 240、最大は 264。HP 240 は状態異常が無くても平均だとちょうど瀕死になり、DP は 1、MC は約 0.31 になる。HP 260 の 30% やけどの差は、プール分母でも約 0.03 でしきい値を超える。HP 360 は、プール分母で やけど・どくとも 0.02 未満になる。瀕死の境界で 0.02 を強制すると、DP を 16 通りに分岐させるか MC を平均に固定する再設計になる。どちらもしていない。テストは HP 360 の 30% やけど / どく と、乱数の無い変化技 100% (HP 160、4 ターンで やけど 0.125、どく 0.25、もうどく 0.3125) を使う。物理 威力 50 の相手に特殊 威力 50 の やけど 30% を撃つ既存 fixture は、分母の修正前から差が 0.02 未満だった。

**参照テスト**: `src/payoff/switching_game_secstatus_wbtest.mbt` (付与の確率・免疫・ブロック・ちからずく / ばけのかわ の chip 経路 (まひ 100% / こおり 100%)・タイプ免疫と そうしょく の不発・解凍後の やけど・後攻の半減・りんぷん の e2e)、`src/payoff/team_monte_carlo_secstatus_parity_wbtest.mbt` (MC の分布・真理値表・ばけのかわ の chip・DP/MC parity と感度ガード)、`src/payoff/team_monte_carlo_status_slip_parity_wbtest.mbt` (終了ダメージの分母がプールであること、変化技 100% の厳密値、HP 360 の 30% やけど / どく parity)、`src/payoff/team_monte_carlo_freeze_parity_wbtest.mbt` (MC の ばけのかわ chip の こおり)、`src/migrate/m018_status_test.mbt` (投入の内容・既存行・冪等)、`src/db/status_effect_normalize_test.mbt` (DB 経路の正規化)。

### 特性の状態異常免疫 — DP / MC

ゲートは `ability_blocks_status` (`src/payoff/ability_immunity.mbt`)。DP は `status_blocked_by_holder_ability` (メガ後の特性とタイプ)、MC は raw。変化技・ダメージ技の追加効果・あくび (DrowsyKind) が同じ関数を通る。ねむるは `apply_healing` が `self_inflicted=true` で同じ関数を見る。あくびの EOT 発動 (`Drowsy(0)` → `Sleep(2)`) は `eot_slip_active` が眠りを止める特性なら `None` にする。接触特性・接触持ち物は `apply_contact_proc_fanout` (攻撃側。MC にこの経路は無い)。既存の状態は治さない。かたやぶりは技の解決中だけ受け手の免疫特性を外す。ねむるの自分付与とあくびのターン終了は外さない。

本文 (`champout` `50e7233`, `rom-txt/usa/tokuseiinfo_syn.json` の LabelName 行):

| 特性 | ラベル | 本文 | 止めるもの |
|---|---|---|---|
| じゅうなん | `TOKUSEIINFO_SYN_007:256` | cannot be paralyzed | まひ |
| めんえき | `:544` | cannot be poisoned or badly poisoned | どく / もうどく |
| すいほう | `:6396` | cannot be burned | やけど (威力・軽減はダメージ計算の既存) |
| ねつこうかん | `:7654` | cannot be burned | やけど (ほのおを受けた攻撃 +1 は未モデル) |
| きよめのしお | `:7712` | immune to status conditions | 全 StatusKind |
| リーフガード | `:3566` | immune to status conditions in harsh sunlight | はれ (`Weather::Sun`) のとき全 StatusKind |
| フラワーベール | `:5468` | Grass-type allies are immune to status conditions | シングルでは自分がくさのとき全 StatusKind。ねむるは通す |

ふみん / やるき / スイートベールの眠り・あくびは従来どおり。マグマのよろいのこおりは `ability_blocks_freeze` のまま。

**Champions に無いので入れない**: みずのベール (Water Veil。`TOKUSEI_011` は ちょすい)、パステルベール (Pastel Veil)、ぜったいねむり (Comatose)。マイペース (`TOKUSEIINFO_SYN_020:628`) はこんらん (下の節) といかく (既存の `ability_blocks_intimidate`) だけなので状態異常ゲートには入れない。

**Showdown fallback** (本文が述べない点):

1. 「状態異常」に あくびを含める。`help_syn.json:25431` の Status Conditions は どく / もうどく / やけど / まひ / こおり / ねむり の 6 つで、あくびを挙げない。Showdown は Purifying Salt / Leaf Guard (はれ) / Flower Veil (くさ) の `onTryAddVolatile` であくびを止める。
2. あくびの EOT で眠りを止める特性は予告を消して眠らない。Showdown `yawn.onResidual` は volatile を外してから `trySetStatus` する。
3. フラワーベールは自分でかける状態 (ねむる) を止めない。本文に例外は無い。Showdown `onAllySetStatus` は `target !== source`。
4. 既にある状態は治さない。本文は "cannot be" / 「ならない」。Showdown の `onUpdate` 治療は採らない。
5. 接触特性と接触持ち物も止める。本文は付与源を限定しない。`help_11_02_00` (`help_syn.json:25453`) は源に move / Ability / held item を含む。

**未モデル**: フラワーベールのダブルの味方全体とテラスタル後タイプ (能力低下防止そのものは上の相手ダウン節)、シンクロ、ねつこうかんの攻撃上昇、すいほうのダメージ補正以外の新規効果。

**参照テスト**: `src/payoff/ability_immunity_test.mbt`、`src/payoff/status_immunity_wbtest.mbt` (変化技 / 追加効果 / 既存状態 / はれ / 接触 / あくび発動 / ねむる / DP/MC `|dp-mc| < 0.02`)。

### ちからずく の威力 (Sheer Force, TOKUSEIINFO_SYN_125) — DP / MC

本文 (`champout` `50e7233`, `rom-txt/usa/tokuseiinfo_syn.json` 行 4170, `TOKUSEIINFO_SYN_125`):

> The Pokémon’s moves lose their additional effects, but the power of those moves will be boosted by 30%.

日本語 (同ラベル, `rom-txt/jpn/tokuseiinfo_syn.json` 行 4064): 「攻撃の追加効果はなくなるが１．３倍の威力で技を出すことができる。」英語の "those moves" に合わせ、追加効果を失う技だけを 1.3 倍 (5325/4096) にする。日本語は「それらの技」と繰り返さないが、同じ特性文で、追加効果と威力を一組に述べている。

**ゲート** (`damage/abilities.mbt` `move_has_sheer_force_effect`、ダメージ式と L2 キーの共通判定):

- ダメージ技 (`power > 0`) で、`status_effect` の chance が 0 より大きい、`flinch_chance > 0`、または `confusion_chance > 0`。
- この集合は `clear_damaging_secondaries` が消すフィールドと同じ。DP `secondary_gated_move` と MC (`mc_try_apply_status` / `mc_flinch_roll`) の `ability_strips_secondaries` がそれを剥がす。剥がす技はブーストし、ブーストする技は剥がす。
- 追加効果の無い技 (たいあたり 等) は 1.0 倍。chance 0 の `status_effect` も追加効果に数えない。
- 変化技 (`power = 0`) の状態異常は直接効果のまま。ちからずく では剥がさず、威力補正も無い。
- アナライズ は別アームのまま。従来どおり技を問わず 5325。移動順 (「ターンの最後」) ではゲートしない。

**Showdown と意図的に違う点** (`data/abilities.ts` の `sheerforce`):

- Showdown は `move.secondaries` に加えて `move.self` (インファイト / オーバーヒート 等の自分の能力低下) を消し、その技も 1.3 倍にする。pkdx の `stat_effects` は剥がしていないので、能力変化だけの技は 1.0 倍のまま能力変化も残る。状態異常やひるみと能力変化が両方ある技は、状態異常 / ひるみだけ剥がして 1.3 倍にし、能力変化は残る。
- Showdown の `hasSheerForceBoost` (じゅうでん / オーダーアップ) は技側の特別フラグ。Champions 本文は技ごとの例外を述べない。pkdx にはそのフラグが無く、`status_effect` / `flinch_chance` / `confusion_chance` が無ければブーストしない。
- 反動・ドレインは Showdown でも secondaries ではない。pkdx も掛けない。

**キャッシュ**: 技名は同じでも select の JSON は追加効果を DB から埋めない。L2 キー (`CacheKeyInput.sheer_force_boost`, prefix `v7`) にゲート結果を入れ、追加効果なしの 1.0 倍が追加効果ありの 1.3 倍を再利用しない。`SCHEMA_VERSION` は 10（現行値。8 → 9 は #276 のどくぼうそう・こんじょう、9 → 10 は急所のスナイパー補正。急所の節を参照）。ちからずく 以外の技はゲートが常に偽なので、キー上は互いに従来どおり衝突しない (ダメージも変わらない)。

**参照テスト**: `src/damage/abilities_test.mbt` (5325 の条件、アナライズ、`calc_damage`)、`src/payoff/sheer_force_boost_wbtest.mbt` (剥がしと威力の一致、キャッシュキー、DP/MC parity)。

### ひるみ (flinch, Champions 規則) — DP / MC

- 本文: `champout/rom-txt/usa/wazainfo_syn.json` の「N% chance of making the target flinch」(命中ごと)。特性: せいしんりょく は受けない (tokuseiinfo_syn.json:039)。ふくつのこころ はひるみで素早さ +1 (tokuseiinfo_syn.json:080)。りんぷん はダメージ技の追加効果を止め、ちからずく の使用者は追加効果を失う (既存のゲートを流用)。ひるみがあるダメージ技は、その剥がしと同時に威力 1.3 倍 (`move_has_sheer_force_effect`)。
- データ: `move_meta.flinch_chance` (m019、19 行 = 18 技 + 表記違い 1 件)。champions 経路は champout の全角 `３ぼんのや`、pokedex 経路は `3ぼんのや` (ASCII) で引くので両方を入れる。ねこだまし は m019 では行を作らない (初回行動ゲートは m020、下の節)。はやてがえし は m019 / m020 では行を作らない (失敗ゲート付きの行は m021、下の節)。DB → payoff 接続済み: `pkdx moves` の JSON (`moves_to_json`) は `flinch_chance` を出し (0 の技は省略)、`pkdx select` の `parse_move_json` が同じキーを読む。
- 規則 (DP / MC 共通): 先攻の技が命中して相手の HP が減り、相手が生存すると、命中数ぶんの独立抽選 (`1 - (1 - p)^n`) で `flinch_chance`% 成立する。成立した相手は同ターンの後攻の行動を失う (持ち越さない)。後攻が先に行動している場合は効かない。
- 行動時点の解決: 相手の技がひるみを付与しうる (`flinch_chance > 0`) ときは、こちらの試行 (眠り / 凍結 / まひ / 命中) を後攻の行動時点で振る (DP `flinch_roll_deferred`、MC `mc_flinch_deferred`、こおり の `freeze_roll_deferred` と同じ仕組み)。ひるみ成立枝は `flinched_outcomes` (DP / MC の SSoT) の分布を使い、命中判定を行わない。
- 優先度 (Showdown `data/conditions.ts`、Champions 本文は未記載): flinch 8 / slp・frz 10 (先に止まる) / par 1 (ひるみが先、まひ判定はしない) / mustrecharge 11 (リチャージは止まってひるみに到達しない)。defrost 技の使用者はひるみで止まっても凍ったまま (解凍は技の実行時)。ふくつのこころ は行動前にひるみが効いた枝だけ発火 (Showdown `Flinch` event)。せいしんりょく は付与自体を拒否 (`onTryAddVolatile`)。
- 状態: `SwitchingGameState.my_flinched` / `opp_flinched` (ターン内フラグ、`attempt_turn_with_cache` の出口で必ず false に戻す)。
- 判断事項: (1) ひるみ率は本文の % だけを使う (Showdown の確率は使わない)。2 ターン技 (ゴッドバード) は命中ターンに付ける 1 ターン近似 (とびはねる と同じ扱い)。(2) 多段技の命中数は DP が `1 - (1 - p)^n`、MC は 1 回として扱う (現データのひるみ技は全て単発)。おやこあい (`multi_hit.mbt` の 2 命中化) の 2 命中目も DP だけ抽選に入り、MC は 1 回 (状態異常の既存の近似と同じ)。(3) ばけのかわ の chip は HP 減少として数える (状態異常と同じ判定)。
- 未モデル: いびき の「ねむっている間だけ使える」(使用可否は未ゲート。ひるみ率だけ投入)、ドラゴンダイブ のミニマイズ時の威力 2 倍、におい (TOKUSEIINFO_SYN_001: 特性由来の 10% ひるみ、本 PR の仕様外)、てんのめぐみ (追加効果の確率 2 倍、pkdx 全体で未モデル)、3ぼんのや の防御ダウン (既存の `stat_effects` 側の扱い)。ねこだまし と はやてがえし は次の節。
- 既知の DP / MC 差 (本 PR で確認、ひるみ以前から存在): DP はダメージを平均値 1 点で扱い、MC は 16 乱数を抽選する。KO の閾値付近では終端値 (全滅 ±1) がずれる。例 (HP 200、たいあたり 60、ひるみなし、4 ターン): DP -1.000 / MC -0.937。parity テストは HP 1000 にして閾値を跨がせない (凍結 parity と同じ方針)。HP 1000、50% ひるみ: DP 0.000 / MC 0.001、対照 (ひるみなし) -0.068 / -0.068。
- 参照テスト: `src/payoff/switching_game_flinch_wbtest.mbt` (確率・ゲート・ふくつのこころ・眠り / まひ / 凍結 / defrost / リチャージ・持ち越し・SSoT 表・多段確率)、`src/payoff/team_monte_carlo_flinch_parity_wbtest.mbt` (MC の真理値表・分布・DP/MC parity と感度ガード)、`src/migrate/m019_flinch_test.mbt` (投入・既存行・冪等)、`src/db/query_moves_flinch_test.mbt` / `query_moves_flinch_wbtest.mbt` (DB 経路)、`src/payoff/cli_select_flinch_wbtest.mbt` (JSON 入力)。


### こんらん (confusion, Champions 規則) — DP / MC

- 本文: `champout/rom-txt/jpn/btl_state_syn.json` の `BTR_STATE_SYN_12_02`。「１ー４ターンの間」「１／３の確率で自分を攻撃する。」英語 `rom-txt/usa` は "For 1–4 turns, the Pokémon has a 1-in-3 chance of hurting itself." 自傷威力とカウンタの分布は本文に無い。
- 採った数値: 自傷確率は本文の 1/3 (`1.0/3.0`。33/100 にはしない)。持続の内部カウンタは Showdown `data/conditions.ts` の `confusion` (`random(2, 6)` の 2, 3, 4, 5 が一様)。行動前に 1 減らし、0 なら解除して技を出す。残っていれば 1/3 で自傷して技は失敗。観測できる自傷ウィンドウは 1, 2, 3, 4 ターンが等確率。自傷は Showdown `getConfusionDamage` のタイプ無し物理・威力 40・急所なし。STAB も相性も乗せない (`???`、`protean_consumed=true`)。ダメージは他の payoff と同じく 16 ロール平均のあと、やけどの物理半減。
- データ: `move_meta.confusion_chance` (m022、9 技)。100%: あやしいひかり / てんしのキッス / いばる / おだてる / フラフラダンス / ばくれつパンチ (本文は百分率を書かない。「相手をこんらん状態にする。」を確定付与と読む)。20%: みずのはどう。30%: ぼうふう / かかとおとし。JSON は `confusion_chance` を出し、0 の技はキーを省略する。`pkdx select` は同じキーを読む。
- 状態: `SwitchingGameState.my_confusion` / `opp_confusion`。0 はこんらんしていない。控えには残さない。交代した側は攻撃の前に 0。すでにこんらんの相手には上書きしない。
- 行動前の順 (Showdown `onBeforeMove` の優先度。本文は順を書かない): 眠り / こおり、ひるみ、まひ、こんらん。まひで動けない枝と、眠り (`Sleep(n>=2)` / `RestSleep`) で行動できない枝はカウンタを進めない。ひるみが先なら自傷しない。
- 付かない条件: マイペース (かたやぶりはここだけ無効を外す。いかく用の無視リストには入れない)、りんぷん (ダメージ技の追加効果。`defender_ability_for_move` のあと)、ミストフィールド上の地上 (`field_blocks_status` は変えない。ふゆう / ひこうタイプ / ふうせん)、ちからずく (ダメージ技の `confusion_chance` を剥がして 1.3 倍)。変化技のこんらんで能力変化も状態異常も無い技 (あやしいひかり等) は、マイペースとミストの地上では命中抽選の前に失敗する。いばる / おだてるは能力上昇が残る。
- 回復: ターン終了に キーのみ / ラムのみ。こんらんのときだけ消費してカウンタを 0 にする。ラムは major status を治さない。こんらんしていない所持者は消費しない。自傷の HP 減少には既存のきあいのタスキ / オボン / フィラが乗る。
- 試行の遅延: すでにこんらん、または相手の技が今ターンこんらんを付与しうるときだけ、まひ・命中の試行を行動時点へ遅らせる。chance が 0 でカウンタも 0 のときは既存の試行木のまま。
- 対象外（この節はシングル）: フラフラダンスの全体。ダブルの範囲は上の `double_volatile.mbt`。みわくのボイス (そのターンに能力が上がった相手だけ)、あばれ / げきりん / はなびらのまいのあばれ後こんらん、ちどりあしの回避 2 倍、フィラのみのこんらん副作用、ラムの状態異常治療、ぼうふうの天候命中、みがわり、プロテアン後タイプの地上判定 (major status と同じ穴)。いのちのたまの自傷反動は payoff 全体で未モデルなので、こんらん自傷にも掛けない (威力補正 5324/4096 はダメージ計算が掛ける)。ダブルの自傷は通常被弾と同じくタスキ / オボン / フィラを発動しない。

### メロメロ (attract, Champions 規則) — DP / MC

- 本文: 技は `WAZAINFO_SYN_213` のみ (「相手をメロメロ状態にする。同性　性別不明の相手には失敗する。」)。`wazaname` でメロメロ / Attract は `WAZANAME_213` だけ。状態は `BTR_STATE_SYN_13_02` (「メロメロ状態にした相手が場にいると５０％の確率で技が使えない。」)。ターン数は無い。特性 `TOKUSEIINFO_SYN_056` メロメロボディは接触で 30%。どんかんはメロメロにならない。アロマベールは自分と味方がならない (シングルは自分だけ)。メンタルハーブはメロメロを治してその戦闘で消費する。ミストフィールドの本文は状態異常とこんらんで、メロメロは含まれない。あかいいとは `itemname` に無い。
- 採った数値: 行動不能は本文の 50% を `0.5` (`1/2`)。Showdown `attract` の `randomChance(1, 2)` と同じ。メロメロボディは本文の 30% を、他の百分率追加効果と同じ `chance / 100` (`flinch_probability`)。Showdown の `randomChance(3, 10)` と同じ float。技の付与は本文に百分率が無いので命中すれば確定 (こんらんの「相手をこんらん状態にする。」と同じ読み)。命中 100 なので外れ枝は無い。
- 性別: `personal.json` の `sex` は champions.db に入っていない。`sex` 1 をオス、3 をメス、2 を性別不明として、日本語名と（オス）/（メス）/オスのすがた/メスのすがたから payoff 内で決める。両性 (`sex` 0) で明示が無ければ不明 (失敗)。明示の `gender` (`オス` / `メス` / `不明`) は性別不明の種族以外で名前より優先する。無印のニャオニクス / イエッサン / イダイトウはオス形。メガニャオニクスは名前だけでは決めず、メガ前の性別を引き継ぐ。
- 状態: `my_attract` / `opp_attract`。0 / 1。控えには残さない。シングルの付与元は相手のアクティブ。どちらかが交代するか、どちらかの HP が 0 のあいだは行動不能にしない。交代では両方 0。
- 行動前の順 (Showdown `onBeforeMove`。本文は順を書かない): 眠り / こおり、ひるみ、メロメロ (priority 2)、まひ、こんらん。メロメロで動けない枝はまひもこんらんも振らない。`Sleep(n>=2)` と `RestSleep(n>0)` は 50% を振らない。ひるみが先なら振らない。
- かたやぶり: 技の付与ではどんかんとアロマベールを無視する。いかく用の無視リストには入れない。メロメロボディ側のかたやぶりは攻撃側のどんかんを無視しない。攻撃側のかたやぶりは接触特性を出さない。
- 試行の遅延: フラグが生きている、または相手の選択が今ターン付与しうる メロメロ のときだけ。それ以外は既存の試行木のまま。交代相手には遅らせない (事前抽選のあと、交代がフラグを消してから攻撃する)。
- メロメロボディは接触特性の categorical roll の外。失敗枝を先に、`1 - (0.7)^hits`。MC はこんらんと同じく 1 回 (30%)。防御側か攻撃側がひんしのヒットでは乱数を引かない。
- 対象外（この節はシングル）: 味方のアロマベール。ダブルは `double_volatile.mbt` が味方を見る（かたやぶりは味方を外さない）。あかいいとの反射、マジックミラー、みがわり、とんぼがえり等の引き技での解除、メロメロ以外の付与技 (データに無い)、キャプティベート、ちょうはつ等の他の揮発。

### バインド (Bound, Champions 規則) — DP / MC

- 本文: `BTR_STATE_SYN_54_02`。「４ー５ターンの間、ターン終わりに最大ＨＰの１／８のダメージ。交代ができない。」英語は "For 4–5 turns ... 1/8 of its max HP ... cannot be switched out of battle." 比率は書かない。4 と 5 を `0.5` / `0.5` で、4 を先に fanout する。Showdown `partiallytrapped` の `random(5, 7)` (5 か 6) は採らない。
- 技: `wazainfo_syn` が「相手をバインド状態にする。」かつ `waza.json` の `available = 1`。しめつける (020) / まきつく (035) / ほのおのうず (083) / うずしお (250) / すなじごく (328) / まとわりつく (611) / トラバサミ (779) / マグマストーム (463) / サンダープリズン (819)。名前で判定する (`move_binds`)。命中して相手が生き残ったときだけ付く。すでにバインドなら上書きしない。免疫 (`hits_count == 0`) は fanout に来ない。463 / 819 の本文は champout `c58cd0e` の `WAZAINFO_SYN_463` / `_819`（`buf_ref` 45）。
- 入れない: からではさむ (`available = 0`、`buf_ref` も本文も無い)。うずしおの水中 2 倍は水中状態が未モデル。こうそくスピン / キラースピンのバインド解除は未モデル。にげられない状態 (くろいまなざし等) と かげふみは別ステータス。
- ダメージ: `combatant_max_hp / 8` の切り捨て。1 未満は 0 (砂・どくと同じ。Showdown の下限 1 は使わない)。しめつけバンド (`ITEMINFO_SYN_544`) を付与した側が持っているときだけ `/ 6`。持続は延ばさない。ねばりのかぎづめもこうこうのしっぽも `itemname` に無い。
- 順序: `apply_eot` の状態異常 slip の後、ねがいごとの前。自分側を先、相手側を後 (やどりぎと同じ固定順。素早さ順ではない)。自分側のダメージで付与元がひんしなら、相手側はダメージを入れずに解除する。どくが先にひんしにした場合もダメージを入れずカウンタを 0 にする。カウンタが両方 0 のターンは HP 配列を書かない。
- 解除: どちらかが交代したとき、攻撃の前に両方 0。付与した側の HP が EOT 時点で 0 のときもダメージなしで 0。本文は解除を書かない。Showdown `onResidual` が source 不在 / HP 0 で volatile を消すのに合わせた。
- 交代不可: `alive_actions` の `can_switch`。バインド 0 は既定 true で行動列は同じ。ひんしの強制交代は残す。きれいなぬけがら (`ITEMINFO_SYN_295`) と にげあし (`TOKUSEIINFO_SYN_050`) は「交代を邪魔する効果を無視して交代できる」。ゴーストはバインド本文に無い。`help_10_05_00` はにげられない状態だけ "Ghost-type Pokémon are unaffected"。Showdown `tryTrap` は partiallytrapped でもゴーストを捕えないので、交代だけ許可しダメージは入れる。判定はメガ後のタイプ・特性と Protean ロック。MC は書き戻し後の raw。
- マジックガード (`TOKUSEIINFO_SYN_098`): ダメージ 0、カウンタは減る、交代不可は残る。DP はメガ後の特性、MC は raw。
- 状態: `my_bind` / `opp_bind`。残りの EOT 回数。控えには残さない。MC は付与が成立したときだけ `rng.int(limit=2)` を 1 回引く。
- ダブル: `double_bind.mbt`。技リストにバインド技が無い入力は `bind_live = 0` で付与・終了・交代判定に入らない。付与元は squad（自分 1–4、相手 5–8）。場を離れるか HP 0 で解除。深さ 2 以降は枝を分けず 4 ターン。交代不可は `BenchTo` を落とし、すてゼリフ以外の命中後自己交代（とんぼがえり系・バトンタッチ）は交代を外す。ゴースト / きれいなぬけがら / にげあしはシングルと同じ。
- 対象外: こうそくスピン / キラースピン、かげふみ、にげられない状態そのもの、水中状態。みがわり越しではバインドを付与しない (`substitute.mbt`)。まもるはバインドを解除しない。バインドもまもるの行動を止めない (`protect.mbt`)。ダメージと交代不可は従来どおり。

### みがわり (Substitute) — DP / MC

実装: `substitute.mbt` (純関数とDP/MCの葉の組み立て)、DP は `switching_game_turn.mbt` の `resolve_attacker_leg` / `status_move_fail_state`、MC は `team_monte_carlo.mbt` の `team_perform_attack`。状態は `my_sub` / `opp_sub` (残 HP。0 は無し)。ダブルは `double_substitute.mbt` (状態・吸収・ブロック) と `double_turn.mbt` の `apply_hit` / `land_and_continue` / `eval_actor_move`、MC は `double_rollout.mbt` の `rollout_land` / `resolve_actor_sampled`。状態は `DoubleFieldHp.sub` (場のスロット 0..3、残 HP。入力に みがわり が無い `sub_live = 0` では書かない)。

- **使用**: 自分対象の変化技 (`waza.json` id 164)。失敗は既に身代わりが有る / 現在 HP ≤ 最大 HP の 1/4 / 最大 HP 1 (ヌケニン)。失敗時は HP を払わず、Protean の使用記録だけ残す。成功時は floor(最大 HP / 4) を払い、同じ残 HP の身代わりを出す。命中 101 は必中扱い (`move_skips_accuracy`。101/100 の枝を作らない)。
- **被弾 (ダメージ技)**: 身代わりが有り、使用者がすりぬけでなく、技が音技でないとき、相手の攻撃は残 HP を先に削る。相手 HP は減らさない。割れた段の超過は捨てる。多段は段ごとに削り、割れた後の段は使用者 HP へ行く (DP は `mean_damage` を hits で均等割り、MC は 1 ロールの総量を同じ割り方で吸収)。
- **吸収時の効果**: 使用者の反動・ドレイン (与えた量 = 吸収量で計算)・自己能力変化・自爆・リチャージは通す。相手への追加効果・状態異常・能力変化・ひるみ・接触特性・持ち物と特性の被弾反応・ばけのかわの剥がれは起きない。強制交代 (ドラゴンテール系) は起きず、自己交代 (とんぼがえり系) は起きる。
- **被弾 (変化技)**: 相手対象の変化技 (`status_effect` を持つ、相手対象の能力変化、メロメロ、やどりぎのタネ) は身代わり越しに不発。`status_move_targets_foe` が対象判定。まもる・壁・設置・天候・フィールド・みがわり自身・使用者対象の能力変化は止めない。
- **登場時いかく**: 相手に身代わりが有るとき、いかくは相手の能力を下げず、ばんけん / ミラーアーマー / まけんき / かちき の反応も起きない (`apply_intimidate_on_entry` の `target_sub`)。
- **バイパス**: 音技 (`waza.json` の classification 2、33 件。`is_sound_move`) と すりぬけ (使用者) は身代わりを無視する。すりぬけ の判定は `@damage.is_wall_bypass_ability`。
- **おかたづけ（シングル）**: 両側の身代わりを外す（Showdown の `removeVolatile('substitute')`）。DP は `hazard.mbt`、MC は `team_perform_attack` の状態技の分岐。
- **交代**: 交代で出ていく側の身代わりは消える。バトンタッチ (`pivot_hit_leaves` / `apply_self_switch_after_hit` / MC `tm_action_is_baton`) の交代だけ残す。
- **Showdown 準拠の確認点**: 設置・天候・フィールド・毎ターンの状態異常ダメージは身代わりを迂回する (止めない)。
- **ダブル**: 使用は `dsub_use` (場のスロット単位)。被弾は `apply_hit` の `inflict` を `dsub_or_inflict` に替え、割れた後の段だけ本体へ通す (`dsub_absorb` は `substitute_absorb` を使う)。多段の段数は `DoubleCachedHit.hits` (命中数の期待値を四捨五入し 1 以上。総量を段ごとに均等割り)。吸収が全部のとき (HP 減少 0 かつ身代わり減少あり) は二次効果・強制交代・凍結解除を通さず、使用者の反動・ドレイン (吸収量で計算)・リチャージ・自己交代は通す。相手対象の変化技は `dsub_blocks_status` が二次効果の前で止める (使用者対象の変化技は止めない)。登場時いかくは `intimidate_onto` が相手の身代わりで何もしない。交代は `set_slot_squad` (非バトンで消す) と `state_at` が消し、ひんしは `set_hp` が消す。バトンタッチの交代は残す。サイドチェンジは `swap_allies` が身代わりを体と一緒に入れ替える（`dsub_swap_slots`、`sub_live = 0` では書かない）。おかたづけは `on_hazard_connect` の経路 (目標は使用者、target 7) で両側を外す。味方の攻撃・全体技は対象スロットごとに吸う。DP は身代わりが入力に有る間 `double_dp_actions` の行動刈り込みを切る (身代わりで相手 HP の減少が変わり、ダメージ平均の支配関係が成り立たないため)。`status_move_acts` はみがわり自身を「効果が無い」行動にしない。
- **ダブルの近似・未対応**: 多段は段数の分布を見ず期待値で割る (シングルの DP は outcome ごとに割る)。揮発の付与 (こんらん等) は状態異常・能力変化・メロメロ・やどりぎのタネの範囲だけ止める。パーティングショットが身代わりに止まったときも自己交代は通す (Showdown 照合は未確認)。ラピッドスピン等の場の処理は吸収時も `on_hazard_connect` で通す。キラースピンのどくは、身代わりが一撃を全部吸った対象には付けない（`absorbed_whole`。本体に届いた段が一つでもあれば付く）。味方を対象にする効果付き変化技はデータに無いので、味方への変化技を止める経路は入れていない。きのみ (オボン等) の身代わり越し発動は未モデル (シングルと同じ)。
- **近似・未対応**: 多段の段割りは DP で `mean_damage / hits` の均等割り (段ごとの分布は見ない)。MC は 1 ロールの総量を段割り。MC の強制交代 (`forced_switch.mbt`) で入る側の登場いかくは相手の身代わりを見ない (シングル。ダブルは `fire_entry_intimidate` が見る)。身代わりのHP消費で きのみ (オボン等) は発動しない (未モデル)。
- **テスト**: `substitute_wbtest.mbt` (費用・失敗・吸収・割れ・ブロック・音技・すりぬけ・交代・割り算の純関数)、`substitute_sentinel_wbtest.mbt` (基底 ba6a085 で落ちる)、`team_monte_carlo_substitute_parity_wbtest.mbt` (DP / MC の値一致 3 件)。ダブルは `double_substitute_wbtest.mbt` (費用・失敗・吸収・割れ・多段・全体技・味方・音技・すりぬけ・変化技・交代・いかく・おかたづけ・サイドチェンジ・キラースピン・DP/MC 一致)、`double_substitute_sentinel_wbtest.mbt` (基底 08b843e で落ちる)。

### こだわりスカーフ (Choice Scarf) — DP / MC

- 対象は `ITEMNAME_287`「こだわりスカーフ」だけ。`champout` `55b49cd` の `rom-txt/jpn/itemname.json`（178 件）には こだわりハチマキ / こだわりメガネ / とつげきチョッキ もある。技固定と変化技の禁止はこの 3 つには入れない（スカーフだけ）。ダメージ計算の `* 3 / 2`（`src/damage/items.mbt`）は名前が一致すれば掛かる。
- 本文: `rom-txt/usa/iteminfo_syn.json` の `ITEMINFO_SYN_287`。"Boosts the holder’s Speed stat by 50%. However, once the holder uses a move, it becomes unable to use any other move but that one until it switches out of battle."
- 素早さ: ランク補正のあと、まひの 1/2 の前に `staged * 3 / 2`（切り捨て。`floor(x * 1.5)`。Showdown `chainModify(1.5)` = `floor(stat * 6144 / 4096)` と同じ整数）。本文に丸めも順番も無い。順番は Showdown `Pokemon#getStat`（`ModifySpe` のあとでまひ）。スカーフ以外と消費済みは `staged` そのものを返す。行動順 (`move_turn_sign` / MC の `turn_order_sign`) とトレースの登場順 (`entry_speed_of`) に入る。
- 技固定: `my_choice` / `opp_choice`。`-1` が未固定。スカーフを所持し未消費のときだけ `alive_actions` がその index の `UseMove` / `Mega` と交代だけになる。MC の `greedy_team_action` は `choice_lock >= 0` のときだけ別枝。`-1` は既存の ε 抽選と技の走査順のまま。
- 固定するタイミング: `UseMove` / `Mega` を選んだとき。命中・ひるみ・眠り・まひ・失敗で技本体が止まっても選んだ index。本文は "uses a move"。Showdown は道具の `onBeforeMove` で `choicelock` を立て、失敗より前。ねこだまし / であいがしら / はやてがえしは行動集合から外さず、既存の失敗ゲートに任せる。ふいうちの失敗は payoff に無いので、固定しても失敗させない。
- リチャージの `UseMove(0)` プレースホルダは選択ではない。ターン開始時にリチャージだった側は前の固定を残す。
- 解除: 交代（本文 "until it switches out"）。出てきた側は未固定。道具を失ったときも `-1`。本文は書いていない。Showdown の道具 `onEnd` に合わせ、既存の `item_consumed` または持ち物がスカーフでなくなったとき。はたきおとすは威力だけ上げて持ち物は残す。移しで scarf を受けた側は、受けた時点で固定が外れ、その後に技を出したときだけ固定される（「持ち物の移し」節）。
- 書き込み: DP は `attempt_turn_with_cache` の fresh 更新の直後（`value` が使う経路）。`transition` 単体は固定を書かない。MC はターン末の fresh 更新の隣。スカーフ以外で結果が `-1` のままなら同じ state を返す。
- 固定 index がとっておきのフィルタで消えて交代も無いときは、行動が空の既存終端。わるあがきは入れない。PP は未モデル。
- 対象外: マジックルーム / ぶきよう / さしおさえ / かるわざ / おいかぜ / はやあし、ダブル、消費済みスカーフのトレース登場順（`resolve_trace_entries` は消費配列を渡さないので、未消費と同じ +50%）。

### ねこだまし (Fake Out, WAZAINFO_SYN_252) — DP / MC

- 本文: `champout/rom-txt/usa/wazainfo_syn.json` 行 4432 (`WAZAINFO_SYN_252`)。"Makes the target flinch. This move fails unless it is the first move used by the user after it enters a battle." `help_syn.json` には該当文が無い。ひるみは「Makes the target flinch」なので確率抽選ではなく、命中すれば既存のひるみ経路で必ず付く (m020 の `flinch_chance` 100)。
- 状態: `SwitchingGameState.my_fresh` / `opp_fresh` (`Bool?`、サイドごと)。
  - `None` — select 入力で `my_fresh` / `opp_fresh` を省略した既定。失敗ゲートもひるみも掛けない。技は従来どおりの先制ダメージ技として解決し、`flinch_chance` が 100 でもひるまない。交代しても `None` のまま。既存の select 入力はここへ落ち、行列は変わらない。select は DB から `flinch_chance` も fresh も埋めない (入力 JSON が正)。
  - `Some(true)` — 登場後の初行動。バトル開始のリードで撃たせるときは呼び出し側が渡す。select は「毎選択がターン 1」とは仮定しない。
  - `Some(false)` — 登場後に技の行動を使った。ねこだまし は失敗する (ダメージもひるみも無い)。命中した扱いにはしない。
- 更新: ターン開始値から決める。`None` は何をしても `None`。`Some` は交代で `Some(true)` (そのターンは動かず、次のターンが初行動)、`UseMove` / `Mega` で `Some(false)`。技がひるみ・眠り・まひ・反動・外れで止まっても消費する。本文は "used" としか書かない。この消費位置は Showdown `sim/battle-actions.ts` の `runMove` 先頭 (`activeMoveActions++` が `BeforeMove` より前) に合わせた。交代で 0 に戻すのも同ファイルの `switchIn`。
- 他のひるみ技は fresh を見ない。せいしんりょく / りんぷん / ちからずく / ふくつのこころ / ひんし / 先攻だけ、は #210 の経路のまま。
- であいがしら (`WAZAINFO_SYN_660`) は同じ "first move" 失敗文を、同じ fresh で失敗させる。ひるみは無い。次の節。はやてがえし はその次。
- 参照テスト: `src/payoff/switching_game_fake_out_wbtest.mbt`、`src/migrate/m020_fake_out_test.mbt`。

### であいがしら (First Impression, WAZAINFO_SYN_660) — DP / MC

- 本文: `WAZAINFO_SYN_660` (Index 444)。"This move fails unless it is the first move used by the user after it enters a battle." 日本語は同じラベルで「登場して最初に出す技でない場合失敗する。」技名は `WAZANAME_660` = First Impression / であいがしら。
- ねこだまし と同じ「first move」失敗文。ひるみの文は無いので、ひるみは付けない。`flinch_chance` 行は m020 も m021 も作らない。
- 状態は新しいフラグを足さず、ねこだまし の `my_fresh` / `opp_fresh` を使用者側だけ見る。
  - `None` — 失敗させない。select は fresh を DB から埋めない。省略した既存入力は従来どおり先制のダメージ技として解決する。
  - `Some(true)` — 登場後の初行動。ダメージは入る。ひるみは無いので相手は行動する。
  - `Some(false)` — 技自体が失敗する (ダメージ無し)。命中した扱いにはしない。
- 更新規則は ねこだまし と同じ (`fresh_after_action` / `fresh_after_switch`)。ターン開始値で判定する。`UseMove` / `Mega` の消費と交代の `Some(true)` はターン出口。途中のメガシンカは解決前に fresh を消費しない。
- 基本スペックは champions の `move` 行のまま。`champout/masterdata/waza.json` id "660": むし / 物理 / 威力 100 / 命中 100 / PP 12 / 接触 / priority 2。priority 2 は m002 が既に入れている。move 行は変えない。
- Showdown (`data/moves.ts` の `firstimpression.onTry`) は `activeMoveActions > 1` で失敗する。失敗条件は ねこだまし と同じ fresh で合わせている。威力は Showdown が 90、champout が 100。PP は Showdown が 10、champout が 12。ひるみ (`secondary`) はどちらも無い。
- 参照テスト: `src/payoff/switching_game_first_impression_wbtest.mbt`。

### はやてがえし (Upper Hand, WAZAINFO_SYN_918) — DP / MC

- 本文: `champout/rom-txt/usa/wazainfo_syn.json` の `WAZAINFO_SYN_918` (Index 673)。"Makes the target flinch. This move fails if the target isn’t about to use a priority attack." 日本語は同じラベルで「相手が　先制できる攻撃を使っていない場合失敗する。相手をひるませる。」`help_syn.json` には該当文が無い。技名は `WAZANAME_918` = Upper Hand / はやてがえし。
- 優先度: `champout/masterdata/waza.json` id "918" の `"priority": "3"`。基本スペック (かくとう / 物理 / 威力 65 / 命中 100 / PP 16 / 接触) は champions の `move` 行が既に持つので、m021 は触らない。m002 は `move_meta` 行を作らない。失敗ゲート (`upper_hand_fails`) を入れてから、m021 が priority 3 と `flinch_chance` 100 を投入する。m019 と m020 は今も行を作らない。
- 失敗: このターンの相手の選択が `UseMove` / `Mega` で、その実効優先度 (`effective_priority`) が 0 以下のとき、技自体が失敗する (ダメージもひるみも無い)。交代、base priority 0 で特性補正も無い技、負の優先度、技が無い、がここへ落ちる。成功して命中したときは既存のひるみ経路 (#210) で 100%。fresh フラグは使わない。特性 / HP を渡さない呼び出しは補正 0 で `Move.priority` だけを見る。
- 「about to use」/「使っていない」はロックした選択を見る。その後にひるみ・眠り・まひ・リチャージで打てなくても、選択の実効優先度 > 0 なら成功する。交代は先制攻撃ではない。
- 「priority attack」/「先制できる攻撃」は選択技の実効優先度 > 0。変化の先制 (まもる +4、みきり +4、ファストガード +3、ねこだまし +3) を含む。本文の attack / 攻撃は説明文の言い方で、カテゴリでは切らない。特性が優先度を上げた技 (次節) も先制できる。サイコフィールドが後から相手の先制技を無効にしても、ゲートは選択時点の実効優先度を見る (本文は地形に触れない)。はやてがえし 自身は priority 3 なので、地上の相手への自分の技は既存のサイコフィールド無効 (G-3) のまま。
- 現在の Showdown (`data/moves.ts` の `upperhand.onTry`) は `priority <= 0.1` に加え `category === 'Status'` でも失敗する。整数の priority では `<= 0` と同じ閾値だが、変化技の除外は Champions 本文に無く、本実装は入れない。`queue.willMove` がロックした選択を見る点は同じ。PP は Showdown が 15、champout が 16。move 行は変えない。Showdown は gen>5 で行動の `move.priority` に特性補正を書き戻してからこのゲートを見る。本実装も実効優先度を見るが、Status 除外はコピーしない。そのためいたずらごころのでんじは (base 0、実効 +1、変化) にははやてがえしが成功する。Showdown は Status で失敗する。
- 未モデル: であいがしら は fresh の失敗ゲート (前節) で、この priority ゲートの対象外。まもる は priority 4 の変化技としてこのゲートを通る。ターン解決で攻撃を止めるのは `protect.mbt`。カウンター / ミラーコート / メタルバーストの `compute_p_slow` は相手技の `Move.priority` のまま (特性補正は見ていない)。優先度特性そのものは次節。
- select は DB から priority も `flinch_chance` も埋めない。入力 JSON が正。名前が はやてがえし でも、入力の `flinch_chance` が 0 ならひるまない。既存の select 入力にこの技は無く、行列は変わらない。
- 参照テスト: `src/payoff/switching_game_upper_hand_wbtest.mbt`、`src/migrate/m021_upper_hand_test.mbt`、`src/payoff/priority_abilities_wbtest.mbt`。

### いたずらごころ / はやてのつばさ (優先度特性) — DP / MC

実効優先度 = `Move.priority` + 特性補正。行動順 (`move_turn_sign` / MC `turn_order_sign`)、はやてがえし、サイコフィールドの既存ブロック、ひるみの遅延判定がこれを見る。ねこだまし / であいがしらの fresh 失敗は優先度ゲートではなく、この補正では変わらない。

**本文** (`champout` `50e7233`, `rom-txt/*/tokuseiinfo_syn.json`):

- いたずらごころ (`TOKUSEI_158` / `TOKUSEIINFO_SYN_158`, Prankster): "Increases the priority of the Pokémon’s status moves by 1 stage. However, the Pokémon’s status moves no longer work against Dark-type Pokémon." 日本語: 「変化技の優先度が１段階上がる。代わりに　あくタイプの　ポケモンには変化技が効かなくなる。」
- はやてのつばさ (`TOKUSEI_177` / `TOKUSEIINFO_SYN_177`, Gale Wings): "Increases the priority of the Pokémon’s Flying-type moves by 1 stage while its HP is full." 日本語: 「ＨＰが満タンの時　ひこうタイプの技の優先度が１段階上がる。」
- ヒーリングシフト (Triage) は `tokusei.json` (217 特性) にも `tokuseiinfo_syn.json` にも名前も本文も無い。Showdown (`data/abilities.ts` の `triage`: `move.flags['heal']` で +3) は入れない。名前が入力にあっても補正は 0。

**補正**:

- いたずらごころ: 変化技 (`category == Status`) なら +1。ダメージ技は +0。トリックルーム (-7) は -6。まもる (+4) は +5。
- はやてのつばさ: 技タイプが `ひこう` かつ満タンなら +1。ダメージ技も変化技 (はねやすめ) も本文は「ひこうタイプの技」。
- 満タンは戦闘状態の HP が最大 HP (`combatant_max_hp`。スロット初期値) 以上 (`hp >= max_hp` かつ `max_hp > 0`)。回復が状態上の最大を超えても満タン。`max_hp <= 0` は満タンにしない。省略した HP 引数の既定は 0 なので、既存呼び出しははやてのつばさが乗らない。
- DP はメガ後の実効特性 (`effective_combatant`)。メガは最大 HP を変えない。MC は書き戻した種族の raw ability（メガ前は素の特性）。

**あく無効** (本文の第 2 文。Showdown からの追加ではない):

- 実効特性がいたずらごころの変化技で、相手に効くペイロードを持ち、相手の実効タイプ (メガ後 + へんげんじざいのロック。テラスタルは既存どおりタイプを置き換えない) の type1 か type2 が `あく` のとき、技全体が無効 (サイコフィールド / はやてがえし失敗と同じ no-effect leaf)。
- 相手に効くペイロード: `status_effect` がある、`stat_effects` の `target != 0` がある、`healing` が `LeechSeed` か `PainSplit`。
- 自分対象だけ (つるぎのまい の target 0)、天候、フィールド、相手へのペイロードが無い変化技 (まもる系の効果は `protect.mbt`。あく無効の対象ではない) は失敗させない。「には」は相手のあくポケモンに対して効かない、という意味に読んだ。
- Showdown (`battle-actions.ts` `hitStepTryImmunity`, gen>=7) は `pranksterBoosted` かつ使用者に prankster かつ対象が味方でなく `getImmunity('prankster')` が無い (あく) ときに失敗する。自分対象は ally なので通る。この範囲は本文と一致する。未モデルの変化技まで Dark 免疫を広げる材料は本文に無いので、上のペイロードに限る。
- すてゼリフは技データに相手への効果が無いので上の判定に入らず、あくにも効く（Showdown の prankster は通さない。本文の「変化技」には当たるので未一致）。シングル #307 と同じ扱いで、ダブルも揃えている。直すには判定の入力を増やし、シングルとダブルを同時に直す（要判断）。
- ダブルは相手へ `stat_effects` を入れる変化技（いばる 等）にもあく無効の判定を掛けない。シングルは `status_move_fail_state` で掛ける。

**サイコフィールド** (既存 G-3 を実効優先度に差し替えただけ):

- 実効優先度 > 0 の技は、地上の相手には止まる。満タンのはやてのつばさのひこう技、いたずらごころの変化技を含む。priority 0 のままのひこう技は止まらない。ひこうタイプの相手は grounded でないので止まらない。
- まもる系は自分対象なので、このゲートの前に解決する (`protect.mbt`)。それ以外の自分対象 priority>0 (つるぎのまい) は地上相手がいると止まる。Showdown は自分対象を除外する。target をモデル化するまで、まもる系以外は絞らない。

**見送り**:

- ヒーリングシフト。Champions 本文が無い。
- `compute_p_slow` (カウンター / ミラーコート / メタルバーストが後攻になる確率) は相手技の `Move.priority` のまま。行動順の経路ではない。
- select は新しい JSON フィールドを足さない。特性は既存の `ability`、優先度は既存の `priority`。省略 / 空の特性は補正 0。DB から優先度も特性も埋め戻さない。

**参照テスト**: `src/payoff/priority_abilities_wbtest.mbt` (補正、はやてがえしが実効優先度を見ること、あく無効、行動順、サイコフィールド、ねこだましの fresh が変わらないこと、`pick_best_move`、DP/MC parity)。

### MVP 非対応 (将来拡張で検討)

- 確率副次効果 (アイアンテール 10% B-1 等) ― `stat_effects` は常に 100% 発動前提
- 特性免疫 (ぼうじん 等)。技由来の能力ダウンを防ぐ特性は上記「相手ダウンの防御特性」で対応
- どくどくのトゲ等の相手操作系。とんぼがえり / ボルトチェンジ / クイックターン / すてゼリフ / バトンタッチの命中後交代と、ドラゴンテール / ともえなげ / ふきとばし / ほえるの強制交代はシングル・ダブルの DP と MC に入っている（上の Action space）。しっぽきり・さむいギャグ・レッドカードは未対応

## Multi-hit chance-node integration (Phase 2-D/2-E、#91)

連続技 (`Random2to5` / `TripleVariant` / `PopulationBomb` / `ParentalBond`) と Skill Link で生まれる **per-hit hits_count 確率分布**を switching game の chance-node leaf 展開に統合する。

### 中核 API

```moonbit
@model.DamageOutcome {
  probability : Double           // この hits_count が realize される確率
  mean_damage : Int              // 当該 hits_count での mean damage (16-roll の平均、burn 等の effect 折込済み)
  hits_count : Int               // この outcome での実 hit 数
  hit_steps : Array[HitStep]     // 各 hit のメタ (def_stage_after / contact 等)
} derive(Show, Eq)

compute_damage_variants(atk, dfn, mv, atk_rank, def_rank, ...)
  -> Array[@model.DamageOutcome]                              // 純関数 (cache miss 時)

damage_variants_cached(cache, my_attacker, atk_idx, atk_ranks, def_idx, def_ranks, mv_idx, ...)
  -> Array[@model.DamageOutcome]                              // L1 (HashMap) + L2 (disk) 経由

apply_damage_variants_fanout(state, outcomes, attacker_is_me~, attacker_active~, defender_active~, ...)
  -> Array[(Double, SwitchingGameState)]                      // chance-node leaf 展開
```

### 5 つの attack site への統合

`switching_game.mbt` 内で「単一 mean damage を defender HP から減らす」という旧経路を持っていた 5 箇所をすべて `damage_variants_cached → apply_damage_variants_fanout` に置換:

1. `resolve_attacker_leg` (`UseMove vs UseMove` の attacker leg)
2. `(Switch, UseMove)` arm (defender が交代 → 攻撃側のみ damage)
3. `(UseMove, Switch)` arm (attacker が交代 → 防御側のみ damage)
4. `partial_act_outcomes` の `(true/false, UseMove)` 部分実行 arm
5. `Some(..)` 後段の post-hit fanout 共通 dispatch

`SwitchingGameState` の cache key shape (HP / status / ranks / megaed / item_consumed / must_recharge / turn) は variants 統合後も不変。`hits_count` や `landed` は **leaf state に焼き込まれず**、各 leaf は通常の `SwitchingGameState` として memoize される。

### `attack_event` payload の 4-tuple 化

旧: `(Bool, Int, @model.Move)?`  → 新: `(Bool, Int, @model.Move, Int)?`

4 番目に **`mv_idx`** を追加。`damage_variants_cached` が L1 cache key に `mv_idx` を必要とするため、`Some(..)` 後段の post-hit fanout 共通 dispatch で attack site から運ばれてくる。

### per_side_attempt と variants の責務分担

「accuracy / paralyze full / sleep / recharge / freeze 解除」 系の **行動が起きるか否か** の Bernoulli 試行は `per_side_attempt` が単独で担う。`apply_damage_variants_fanout` は「行動が起きた前提で hits_count がどう分岐するか」だけを扱う。

| 副次効果 | 担当 fanout |
|---|---|
| accuracy (move-level miss) | `per_side_attempt` |
| paralyze full / sleep / freeze 解除 / drowsy | `per_side_attempt` |
| recharge (はかいこうせん 等) | `per_side_attempt` |
| hits_count 分布 (Triple Axel / PopulationBomb / Random2to5) | `apply_damage_variants_fanout` |
| contact-proc (ほのおのからだ 等、per-hit Bernoulli) | `apply_contact_proc_fanout` (variants に rank-up された後) |
| secondary status (技 `status_effect` 30% paralyze 等、per-hit Bernoulli) | post-hit fanout の secondary 段 (variants の hits_count を引数化) |
| post-hit side effects (recoil / self_ko / stat_effects) | `with_post_hit_effects` (per-variant immutable) |

contact-proc と secondary status は **hits_count を渡されて per-hit Bernoulli compounding を行う** (例: ほのおのからだ × みだれづき hits=5 → P(burn) = 1 - 0.7^5 ≈ 0.832)。

### L2 disk cache の注意点

`damage_variants_cached` は cache miss 時に副作用として `mean_damage_via_disk` を呼んで scalar mean を温める。`@model.DamageOutcome` の variants payload 自体はまだ disk schema に永続化していない (将来 work)。同一プロセス内では L1 (HashMap) ヒットでフル variants を返せるが、プロセスを跨いだ復元では再計算が走る。Monte Carlo / select / nash CLI の cross-session L2 ヒット率は scalar mean のおかげで従来どおり保たれる。

### 検証範囲

- `damage_variants_cached_wbtest.mbt` — `compute_damage_variants` 単体 (variants 数 / 確率 / mean_damage)
- `apply_damage_variants_fanout_wbtest.mbt` — fanout 単体 (HP per variant / per-hit Bernoulli)
- `attack_site_variants_wbtest.mbt` — 5 attack site の `transition_with_cache` 出口
- `switching_game_variants_wbtest.mbt` — 8 ケース parameterized matrix (じしん / ハイドロポンプ / Skill Link ロックブラスト / トリプルアクセル / ネズミざん / みだれづき / つららばり / ParentalBond)
- `switching_game_variants_test.mbt` — black-box e2e (mirror match の anti-symmetry / 多重 fanout の per-hit compounding)
- `branch_count_test.mbt` — 決定論的 cached_states 上限 (Triple Axel ≤ 800 / PopulationBomb ≤ 4500 / 多重 fanout ≤ 1000)

## Protean / Libero (へんげんじざい / リベロ)

へんげんじざい / リベロ は「出そうとしている技の解決後タイプ」に使用者を単タイプ化する特性 (登場ごとに 1 回。命中外れでも発動し、既にその単タイプなら消費しない)。SwitchingGame (DP) と team-level MC の両方で再現する。engine (`@damage`) は非改変で、payoff 層が per-slot のロックタイプを保持し `effective_combatant` で type を override する。

### 状態 (per-slot ロックタイプ)

`SwitchingGameState` / `TurnWorkspace` に `my_protean_locked : Array[String]` / `opp_protean_locked : Array[String]` を持つ (長さ = チーム数)。`"" = 未発動`、型名 (`"ほのお"` 等) = ロック中。HP / ランク等と同じく状態の一部なので DP の cache key に含まれ、ロック有無で別 state として memoize される。team MC 側は `team_rollout` 内のローカル `own_protean_locked` / 相手側配列で同じ per-slot 表現を持つ。

### 発動 (ロックの記録)

`protean_lock_type` がロックするタイプを決める。DP は `record_protean_on_use` (命中・吸収・無効は `with_post_hit_effects` / `with_absorb_effects` / `with_immune_effects`、命中外れは `with_miss_self_loss` と `partial_act_with_miss_protean`)、MC は `record_protean_lock` (命中 leg と `*_missed` leg)。発動条件:

- 実効特性 (`atk_eff.ability`) が `へんげんじざい` または `リベロ`
- `atk_eff.tera_type == ""` — テラスタル中は型固定で Protean 非発動
- 当該スロットが未ロック (`== ""`) — **once per switch-in**。ロック済みなら以降何度撃っても最初のタイプのまま (再変化しない)
- カテゴリゲートなし — Status 技でも発動する
- 記録値は解決後の技タイプ (`resolve_effective_move_type`: ウェザーボールは天候タイプ、その後スキン)。`mv.type_` そのものではない
- 使用者が既にその単タイプ (`type2` が空または `type1` と同じ) なら変化が起きないのでロックを消費しない (Showdown `getTypes().join() !== type`)
- 命中外れでも記録する。Champions 本文は「出そうとしている技のタイプ」。Showdown は `PrepareHit` を Accuracy より前に実行する。速い側の外れは、遅い側の技のダメージ計算より前にロックする。同速は両順序を 0.5 ずつ平均する。この分割は、その外れが新しいロックを書くときだけ行う。特性が無い、既にロック済み、既にその単タイプ、では従来の単一 `partial_act_outcomes` のままにする。同じ後続を 0.5 ずつ再評価するとセル値が 1 ULP ずれ、選出シンプレックスが別の頂点を返す。眠り・まひ・ひるみ・反動ターンで技を出せなかったときは記録しない。命中率そのものの免除 (タイプ無効で外れ枝を作らない判定) はターン開始時のタイプのままなので、先攻の外れで後攻の無効が生まれたり消えたりしても命中分岐はやり直さない。ダメージ量はロック後のタイプで計算する

特性判定は base ではなく **mega 後の実効特性** (`effective_combatant(_, atk_is_mega)`) を見る。base げきりゅう → mega へんげんじざい のように mega で初めて Protean を得る個体でも正しく記録するため。発動技自身のダメージはこのフックより前に計算済みなので、記録されたロックは「次手以降」と、同ターンの後攻の被弾相性に効く。解決後タイプは variant 非依存なので、`apply_damage_variants_fanout` から variant ごとに呼ばれても全 leaf が同一ロック値へ収束する。

### ダメージへの反映 (`effective_combatant` override)

`effective_combatant(c, is_mega, protean_locked?)` の適用順 (precedence):

1. **mega form 解決** — `is_mega && mega_form` のとき type/ability/stats を override
2. **tera ゲート** — `tera_type != ""` のとき Protean override を無効化 (テラスがタイプを支配し、engine の `tera_type` 経路に委ねる)
3. **Protean lock** — `protean_locked != "" && tera_type == ""` のとき返す Pokemon を `type1=protean_locked, type2=""` に上書き

override を末尾に置くことで mega 解決結果にも一律でかぶせられる (mega と Protean は同ターン両立しないが、順序非依存にするため末尾)。

ロック中は attacker の type1 が override 済みなので、`build_input_with_ranks` / cache key の `protean_consumed = (atk_protean_locked != "")` を立てて engine 側の Protean STAB gate (二重 push) を止める。通常 STAB 経路が「ロックタイプ一致技に STAB」「ロックタイプで被弾」を担う。これにより:

- **offense**: ロック後はロックタイプ技にのみ STAB。未ロックの発動技には engine が STAB を push する (出てきて最初の攻撃挙動 = CLI 既定)
- **defense**: ロック後は被弾時の防御相性が変化後タイプで計算される

### リセット

ロックは以下で `""` へ戻り、再登場時に新しいタイプで再発動できる:

- **switch-out** — `transition_with_cache` / `partial_act_outcomes` の Switch arm で出ていくスロットを解除 (leech_seeded と同じ境界ガード・同じ index)
- **mega** — mega 発動はロックを解除し再発動可能にする (`megaed` と対)。mega 発動技は `protean_consumed=false` で STAB を得て、その後 `with_post_hit_effects` が新タイプで再ロックする

テラスタルはロックを記録しない (発動ゲートで弾く)。

### L2 cache key (v6)

`DamageKey` / `CacheKeyInput` に `atk_protean_locked` / `def_protean_locked` を追加。同一種族・同一技でも未ロック / ほのおロック / みずロック でダメージが変わる (type override) 一方 name_ja は不変なため、これらを key に含めないとロック前にキャッシュされた matchup が以降のロック後 lookup を shadow する (異なるロックタイプ同士も alias する)。`SCHEMA_VERSION` を v5→v6 に bump し、既存 `damage_cache.sqlite` は自動 invalidate される。

### MC parity

team-level MC (`team_monte_carlo.mbt`) も同一セマンティクスを実装。greedy 選択 (`pick_best_move` / `best_expected_damage` / `greedy_team_action`) と実ダメージ解決 (`team_perform_attack`) が **同一の** Protean override を共有し、ロック中の Protean 個体はロックタイプ技を選ぶ greedy が実ダメージと一致する。メガした slot は先に種族へ書き戻すので、`is_mega=false` の `effective_combatant` がその種族を返す (SSoT)。

### 検証範囲

- `switching_game_protean_wbtest.mbt` — DP の発動条件 (初手ロック / Status 技 / テラス非発動 / 2手目再ロックなし / 非Protean no-op / opp 側記録 / fanout 全 leaf 同一値)、offense STAB / defense type-chart、`effective_combatant` precedence (tera 優先 / 単タイプ override / `""` no-op)、switch / mega リセット、mega-acquired Protean、mega + Status、ウェザーボールの天候タイプ、既にその単タイプなら非消費、命中外れの行動順 (先攻は後攻の被弾前、後攻は被弾タイプを変えない、同速は両順序、ロックを書かない外れは二重化しない)、両者外れで崩れ技でない側もロック、眠りでは非発動
- `team_monte_carlo_protean_parity_wbtest.mbt` — MC/DP value parity を `|dp - mc| < 0.15` で pin (offense STAB + defense type-chart、自分側 / 相手側)、非Protean の決定性 (no-op)、テラス中の bit-exact (ロックゲート off)、greedy/damage coherence (ロック個体が STAB 技を選ぶ)

## いかく / あまのじゃく / ばけのかわ (Intimidate / Contrary / Disguise)

登場時ランク干渉 (いかく)・技のランク変化反転 (あまのじゃく)・初撃ダメージ無効 (ばけのかわ) の 3 特性を SwitchingGame (DP) と team-level MC の双方で再現する。engine (`@damage`) は既存経路を極力非改変で使い、payoff 層が「ランク配列への entry-time 適用」「`apply_stat_effects` チョークポイントでの符号反転」「per-slot busted フラグと damage transform」で挙動を足す。Protean と同じく DP / MC を同一セマンティクスで揃え、各特性を `|dp - mc| < 0.15` の parity test で pin する。

### いかく (Intimidate) — DP

真理値表は `entry_abilities.mbt` の `apply_intimidate_on_entry(entrant_ability, target_ability, target_ranks, entrant_ranks)` に集約。DP 配線ラッパ `apply_intimidate_entry` (`switching_game_turn.mbt`) が entrant / target 双方を **mega 後の実効特性** (`effective_combatant(_, megaed)`) で解決してから呼ぶ (base げきりゅう → mega いかく のような個体も正しく発動)。

- **発動タイミング (entry)**: 「場に出る」全イベント。
  - 初期 lead — top-level entry で `apply_intimidate_entry` を両サイドに 1 回ずつ (2 コール)
  - 交代 (voluntary switch) — `transition_with_cache` の Switch arm (switch-vs-switch は両 entrant、switch-vs-move は交代側)
  - 部分実行 (`partial_act` arm) の交代
  - 死に出し (瀕死後の forced switch) も entry として同じ arm を通る
- **mega では再発動しない** — mega 進化は form 切替のみで entry ではないため `apply_intimidate_entry` を呼ばない。
- **相互作用テーブル** (target は 1 特性のみ保持するため排他):

  | target_ability | 効果 |
  |---|---|
  | ばんけん (Guard Dog) | 下降が上昇に反転 → target A **+1** |
  | ミラーアーマー (Mirror Armor) | 反射 → **entrant** A -1、target 無変化 (再反射なし: いかく持ちは同時にブロック特性を持てないため素の -1 で exact) |
  | びびり (Rattled) | target A **-1** かつ S **+1** (Gen8+ でいかくが Rattled を誘発) |
  | あまのじゃく (Contrary) | 反転 → target A **+1** (`ability_reverses_stat_changes` 判定) |
  | `ability_blocks_intimidate` の 8 種 (どんかん / マイペース / せいしんりょく / きもったま / クリアボディ / かいりきバサミ / しろいけむり / メタルプロテクト) | no-op |
  | フラワーベール (所持者自身がくさ) | no-op。`ability_blocks_opp_stat_drop` と同じくさ判定。くさでないフラワーベールは「その他」と同じ A **-1** (タイプ未指定の呼び出しもこちら) |
  | まけんき / かちき | target A **-1** (`apply_opp_stat_drop`)。1 回の能力ダウンイベント (いかく 1 回) で実際に下がったときだけ 1 回反応 (`apply_opp_drop_reaction`): まけんき = 攻撃 **+2** / かちき = 特攻 **+2** (上限 +6) |
  | その他 | target A **-1** |

- 全 write は `clamp_rank_for` を通る（所持者が まけんき / かちき / そうしょく / ひらいしん / よびみず / でんきエンジン なら `[-6, +6]`、それ以外は `[-2, +2]` に飽和）。相互いかく (両 lead / 相互交代) は entrant を入れ替えた 2 独立コールで解決する。

### あまのじゃく (Contrary) — DP

技の `stat_effects` (自己積み・相手ダウン双方) のランク変化を**単一チョークポイント** `apply_stat_effects(self_ranks, opp_ranks, opp_alive, mv, attacker_ability~, defender_ability~)` で反転する。

- 各 effect の `target` で holder を選ぶ: `target == 0` → attacker (自己積み) の ranks と `attacker_ability`、`target == 1 && opp_alive` → defender (相手ダウン) の ranks と `defender_ability`。それ以外の target 値は forward-compat のため無視。
- holder が `ability_reverses_stat_changes(holder_ability)` を満たすとき `delta` を符号反転してから `clamp_rank`。非 Contrary 入力は反転前と **bit-identical** (両 ability 引数は default なしの必須引数にして、全 call site が解決済み特性を明示する契約)。
- 効く技: からをやぶる / オーバーヒート / インファイト 等の自己ダウン、あまえる 等の被弾ダウン。いかく反転も同じ `ability_reverses_stat_changes` 判定を entry テーブル側で共有する。

### まけんき / かちき (Defiant / Competitive) — DP

相手由来の能力ダウンに反応する特性。反応は 2 経路 (いかく の登場時ダウン / 技 `stat_effects` の相手ダウン) で同じ helper を共有する。ダウン適用は `apply_opp_stat_drop` (実際に下がったかを Bool で返す)、反応は `apply_opp_drop_reaction` (実際に下がった能力ごとに 1 回)。

- **発動条件**: 相手由来のダウン (いかく 1 回 / 1 つの技の相手ダウン群) のうち、**実際に適用された**ダウンの能力ごとに 1 回発動する。ランクが変化しなかったダウン (既に下限・ブロック・反射) は反応しない。同じ能力への重複エントリは 1 回に数える。自分の技の自己ダウン (`target = 0`) では発動しない。
- **反応**: まけんき = 攻撃 (index 0) +2、かちき = 特攻 (index 2) +2。反応の上限は +6 (`clamp_stat_stage`)。
- **同時に複数能力を下げる技** (くすぐる / なみだめ) は、その技の全ダウンを適用してから、下がった能力ごとに 1 回ずつ反応する (`apply_stat_effects` 1 呼び出しで、両方下がれば 2 回)。ダウンの判定は技の開始時点のランクで行う。Showdown の `boost()` は技の能力変化表を開始時点で上限・下限に切り詰めてから適用するため、開始時点で -6 の能力は、先に別能力の反応で持ち上がっても下がらない (例: 特攻 -6 のかちきへのなみだめ → 攻撃 -1 のみ適用・反応 1 回 → 特攻 -4)。反応を全ダウンの後にまとめても、各ダウン直後に反応する Showdown と結果が一致する (±1 のダウン 2 件・反応 +2 の全ランク組を総当たりで確認)。
- **ランク範囲**: 所持者のランクは実機どおり `[-6, +6]` で追跡する (`clamp_rank_for`)。下限 -6 で止まるため「既に下限なら不発」が実機どおりになる。他特性は従来の `[-2, +2]` (既存挙動は不変)。
- **対象の相手ダウン技**: `pkdx_patch/005_move_meta_posthit` 収録の `target = 1` 技 (あまえる / いやなおと / こわいかお / しっぽをふる / にらみつける / なきごえ / くすぐる / なみだめ)。表に無い技と、確率付きの追加効果による相手ダウンは未対応。
- **交代**: 所持者が交代で退場するとランクは 0 に戻る (switch-out リセット)。
- **MC**: 同じ `apply_intimidate_on_entry` / `apply_stat_effects` を呼ぶため、parity は構造的に一致する。
- **未モデル**: しろいきり等による阻止 (場の効果による阻止は無い)。みがわり越しの阻止は「みがわり」節。

### しろいハーブ (White Herb, 持ち物) — DP / MC

所持者の能力ランクに負のものが 1 つでもあれば、負のランクを全て 0 に戻し、持ち物を消費する (Showdown `whiteherb`、1 戦闘 1 回)。helper は `held_item_stat_reset.mbt` の `apply_held_item_stat_reset` (1 側) / `apply_held_item_stat_reset_pair` (両側)。

- **判定点**: Showdown の `onStart` / `onAnySwitchIn` (登場)、`onAnyAfterMove` (技の後)、`onAnyAfterMega` (メガ)、`onResidual` (残り HP 処理) に対応する。DP は (1) 登場時いかく (lead・交代・死に出し) の直後、(2) 技の効果 (`with_post_hit_effects`、両 active) の直後、(3) メガ直後、(4) `apply_eot` の直後に両 active を判定する。負のランクを生むのは「登場時いかく」と「技の効果」だけで、どちらの直後にも判定があるので、(3) と (4) は実到達では no-op (対応を残すために呼ぶ)。
- **まけんき / かちき との順序**: 相手ダウンを適用し、反応 (まけんき = 攻撃 +2 / かちき = 特攻 +2) の後に判定する。Showdown の `AfterEachBoost` (反応) が先、`onAnyAfterMove` (しろいハーブ) が後。反応で負でなくなった能力は解除されず、負のまま残った能力だけが 0 に戻る。例: まけんき の所持者が くすぐる (A-1 / B-1) を受けると、下がった能力ごとに 1 回ずつ反応するので A は -1 +2 +2 = +3 となり、負のまま残った B だけが 0 に戻って消費される。なきごえ (A-1) だけなら A は +1 となり、負が無いので消費されない。
- **不発は判定を起こさない**: クリアボディ 等で不発になったダウンは rank が変わらないので、負のランクは生じず消費もされない。かいりきバサミ で A のダウンだけ不発なら、同じ技の B のダウンは通って解除される。
- **自己ダウン**: 技の使用者の自己ダウン (インファイト の B-1 / D-1、からをやぶる の反対 等) も、その技の直後に解除される。自己ダウンは まけんき / かちき の反応を起こさない (既存どおり)。
- **消費状態**: 既存の `my_item_consumed` / `opp_item_consumed` (P5 の per-slot 持ち物消費フラグ) を流用する。しろいハーブ の所持者が消費したときだけ値が変わるので、他の matchup では状態キーも状態数も変わらない。消費後は交代を跨いで持続し、2 回目以降の負のランクは解除されない (1 戦闘 1 回)。
- **ダメージ計算への影響**: 消費済みの持ち物は DP では `damage_cache_layer` が itemless として扱い、MC では `consumed_item_view` が同じ swap を行う。しろいハーブ自体はダメージ補正を持たないので威力は変わらないが、はたきおとす (相手が持ち物を持つと威力 ×1.5) は消費後は効かなくなる (Showdown と一致)。
- **ひんし**: hp が 0 の所持者は判定しない (Showdown の `getAllActive` は ひんし を除外する)。技の効果で自分が ひんし になる場合 (自爆 / 自己 KO) は判定されず、消費もされない。
- **MC**: 同じ helper を技の効果 (6 leg)・登場 (lead / switch)・EOT の後に呼ぶ。メガを書き戻した直後にも呼ぶ（ランクが変わっていなければ no-op）。MC の単一 rollout と DP の値は、parity テストで感度ガード付きに確認する。
- **吸収 / 免疫 leg**: DP は `with_absorb_effects` / `with_immune_effects` の単一 leaf で判定 (2) を通らず、MC は通る。観測できない: この leg は負のランクを作らず、負のランクを作る経路 (登場時いかく・`apply_stat_effects`) は直後に判定されるので、消費前の保持者に解除対象が残らない。
- **未モデル**: なげつける で しろいハーブ を投げたときの効果 (使用者の負のランク解除と持ち物の消失、Showdown の `fling.effect`)。持ち物の移動 (トリック / ついばむ 等) による所持者の変化。
- **ダブル**: `double_turn` / `double_dp` / `double_rollout` も同じ解除を行う。消費は `used_item`。誰も持っていなければ `herb_live` が 0 で、ランク書き込みの前後比較はしない。

### ものまねハーブ (Mirror Herb, 持ち物) — シングル DP / MC とダブル

champout の iteminfo: 「相手の能力が上がった時　自分も同じように能力が上がる。１度使うと　その対戦中は　無くなる。」味方の上昇をコピーする本文は別 (`SynchroPower`) なので、ダブルでも相手側だけをコピーする。

- コピーするのは既存のランク処理のあとの正の差分。書き込みは `apply_self_stage_delta`（あまのじゃくと段階上限）。まけんきは再発火しない。
- しろいハーブが負を 0 に戻す前に差分を取る。コピー同士は連鎖しない。
- 消費後は持ち物なし。シングルは `my_item_consumed` / `opp_item_consumed`、ダブルは `used_item`。
- 誰もしろいハーブもものまねハーブも持っていなければ、探索中のコピー判定はしない。
- **未モデル**: なげつける、たんじゅん、味方の上昇のコピー（持ち物の移しは「持ち物の移し」節）。シングルとダブルの命中・回避ランクは上の命中・回避節。

### はたきおとす (Knock Off, 持ち物) — シングル / ダブル DP / MC

**威力 (1.5 倍)**: 受け手が剥がせる持ち物を持つとき `base * 3 / 2`（65 → 97）。剥がせる = 持ち物があり、消費済みでなく、持ち主の種族に対応するメガストーンではない。石が指す種族の全国図鑑番号（`champions.db` の category 8 の 85 件を `knock_off.mbt` の `mega_stone_species` に写した表）と持ち主の `global_no` を比べる。`mega_form` の有無や mega 後の名前には依らない（Showdown の `onTakeItem` と同じく種族だけで決まる）。特性は見ない。ねんちゃくの受け手にも 1.5 倍は掛かる。みがわりに当たった場合も、命中で剥がせていれば 1.5 倍のダメージがみがわりの HP を削る。実装: `src/payoff/knock_off.mbt` の `knock_off_boosts` が `build_input_with_ranks` と `combatant_to_cache_key_input` の `def_item_removable` に入る。

**剥がし**: 使用者が生きていて、命中した（みがわりに当たらず、まもる・外れ・無効では変化しない）ときに 1 回だけ、受け手の持ち物を消す。受け手が ねんちゃく なら剥がさない。使用者がかたやぶり / ターボブレイズ / テラボルテージなら ねんちゃく を無視して剥がす。受け手が倒れても剥がす（結果に影響しない）。DP は命中後の持ち物処理 `item_hit_leaves`（中身は `knock_off_after_hit_leaves`）を 3 経路で通す: `resolve_attacker_leg`（ダメージ・木の実・タスキ・まもるの接触反応のあと）、交代 vs 技の `transition_with_cache`、片側だけ行動の `partial_act_outcomes`。みがわりに当たった枝は通さない。MC は 6 か所の `team_perform_attack` 呼び出しの直後（`knock_off_mc_after_hit`。受け手の HP が減ったときだけ命中とみなす）。

**剥がしの表現**: 既存の `my_item_consumed` / `opp_item_consumed`（持ち物の消費フラグ）を流用する。消費済みの持ち物は `live_roster` で空として読まれる（DP は turn 入口・`value`・`apply_choice_locks`・各リーグ・EOT、MC は個体参照に `consumed_item_view`、配列引数に `live_roster` を渡す）ので、たべのこし・こだわりスカーフ（素早さと技固定）・きあいのタスキ・半減木の実・オボン / フィラのみ等、持ち物を読む既存の経路はすべて持ち物なしとして動く。フラグは交代を跨いで残る。DP のメモキーは `SwitchingGameState` の `derive(Hash, Eq)` に含まれる。

**Showdown との対応と近似**:
- 根拠: Showdown の `test/sim/moves/knockoff.js`（みがわりで剥がさない、プレート / ドライブ / 正しいメガストーンは剥がさない、誤ったメガストーンは剥がす、使用者が倒れると剥がさない、ねんちゃく / かたやぶり）。`data/moves.ts` の `knockoff` 本文は取得できなかった（WebFetch の 100k 文字上限）。
- ねんちゃくの威力: Showdown の威力判定は item 単体の TakeItem（`singleEvent`）で、ねんちゃくは剥がしの経路（`takeItem`）でだけ止まるという読みで、威力は 1.5 倍のまま。Bulbapedia の記述（みがわりとねんちゃくは「剥がさないが威力は上がる」）と一致する。ただし `knockoff` 本文で直接確認できていないので、本文を取れた時点で検証する。
- 剥がしのタイミング: 命中時の木の実・タスキ・まもるの反応のあとに剥がす（仕様の指定どおり）。Showdown で木の実の発動が剥がしより後になる場合、pkdx と差が出る（剥がされた木の実は発動しない）。
- 多段: はたきおとすは単発のみ。
- 未対応: なげつける（剥がした持ち物を捨てる経路は未実装）。剥がした持ち物を移す経路（どろぼう / トリック / すりかえ）は「持ち物の移し」節。
- 1 対 1 の平均ダメージ（`monte_carlo` / `cli_nash` の `mean_damage_ratio`）は `build_input_with_ranks` を経由するので、持ち物があれば 1.5 倍を掛ける（剥がしの状態を持たない単発の見積もり）。

#### ダブル DP / MC

**威力 (1.5 倍)**: シングルと同じ `knock_off_boosts`。`double_hit_parts` が `def_item_removable` を `false` に固定していた行を外したので、ダブルの DP / MC でも剥がせる持ち物があれば 1.5 倍（`cached_hit` と `board_cached_hit` の両方が `double_hit_parts` を通る）。受け手は `battle_mon` の実効値を渡すので、剥がし済みの持ち物には 1.5 倍を掛けない。みがわりが一撃を全部吸うときも、剥がせる持ち物があれば 1.5 倍のダメージがみがわりの HP を削る。

**剥がし**: 一撃の入口 `apply_hit`（DP の `land_and_continue` と MC の `rollout_land` が共有する）で、`double_land_damage` が次を満たすときだけ受け手の持ち主の `used_item` 印を立てる（`mark_item_used`、squad 単位）。
- 一撃が本体に届く（`dsub_reaches_body`）。単発の一撃は割れたみがわりの超過を本体へ通さない（`substitute_absorb` の `left_hits = 0`）ので、みがわりが一撃を全部吸う・ちょうど割れて超過が無いときは剥がさない。多段の後段だけが本体に届く場合は届いたものとして剥がす（はたきおとすは単発なので現状は発生しない）。
- 命中している。無効（`immune`、ワンダーガード等）は剥がさない。まもる（`GuardBlock`）は一撃が届かないので剥がさない。ふかしのこぶし / かんつうドリル の貫通（`GuardQuarter`、1/4 ダメージ）は届くので剥がす。
- 使用者が生きている（`double_knock_off_remove` の `hp_at(origin) > 0`）。ダブルのモデルは一撃で使用者を倒す経路を持たないので、この確認は防御的。
- `knock_off_removes` が真。受け手に剥がせる持ち物があり、持ち主の種族に対応するメガストーンでなく、ねんちゃくなら使用者が かたやぶり / ターボブレイズ / テラボルテージ。

**剥がした持ち物の読み方**: 消費の印 `used_item` を、すべての読み手が通る `battle_mon` が `held_view` で空の持ち物として返す。対象はたべのこし（`apply_double_eot`）・こだわりスカーフの素早さ（`double_speed_now`、`pre_mega_speed`、`push_mover` の行動順）・しろいハーブ / ものまねハーブ / メンタルハーブ（`double_herb`、`try_infatuate`）・混乱実（`cure_double_confusion_berries`）・ふうせん（`is_grounded` の接地）・こだわりハチマキ等のダメージ補正（`build_input_with_ranks` が受け取る実効値）・バインドの持ち物（`bind_source_item`）・スクリーンの延長（`screen_duration`）・メガストーンの判定（`is_own_mega_stone`）。印は squad 単位なので、交代で出入りしても残る。`battle_mon` の `herb_live` の条件は外した（剥がしはハーブの無い入力でも起きるため）。移しで受けた持ち物（`item_moved`）も同じ `held_view` が返す（「持ち物の移し」節のダブル）。

**対象**: ダブルの対象コード 0（`ChooseFoe`）は敵だけを選べる（`choice_legal`）。はたきおとすの DB の対象コードは、この checkout（pokedex 未初期化）では確認できていないが、通常の単体攻撃と同じ 0 と想定する。その場合、味方を狙う行動は生成されない。`strike_plan` の `double_slots_hit` と `redirect_fainted`、追従・いかりのこな等の引きつけで実際に当たった slot だけを剥がす（`apply_hit` に渡る `target`）。

**Showdown との差（ダブル）**:
- Showdown の `knockoff` は `target: "normal"` で、隣接する味方も選べる。pkdx のダブルは対象コード 0 を敵だけに固定しているので、はたきおとすも味方を狙わない。味方の持ち物は剥がさない。
- ダブルのモデルには きあいのタスキ・オボン / フィラのみ・接触反動・被弾反応の特性（ラフスキン系など）・いのちのたまの反動が無い（既存の未対応範囲）。使用者が一撃で倒れる経路が無いので、「使用者が倒れていれば剥がさない」は防御的な確認にとどまる。
- 剥がしは一撃の直後（ダメージとみがわり処理の直後、ドレイン・二次効果・状態異常・能力変化より前）に行う。Showdown の `onAfterHit` との順序の一致は確認していない。受け手に命中で発動する道具がダブルのモデルに無いので、ダブルではこの順序の差は結果に出ない。
- 多段なし（はたきおとすは単発）。
- 刈り込み（`prune_slot_actions`）は はたきおとす を落とさない（移しと同じ `item_move_protected`）。剥がしの効果はダメージに出ないので、同じ威力の技と比べて捨てない。
- みがわりで剥がさない規則は、シングルと同じく Showdown の `test/sim/moves/knockoff.js` の記載に従う（本文は未取得）。

### 持ち物の移し (どろぼう / ほしがる / トリック / すりかえ) — シングル / ダブル DP / MC

**対象**: シングルとダブルの DP / MC。規則は `item_transfer_outcome`（`src/payoff/item_transfer.mbt`）の 1 か所で決まり、シングルとダブルが共有する。ダブルの経路と差は下の「ダブル DP / MC」節。

**どろぼう / ほしがる (Thief / Covet)**: 命中後に、使用者が生きていて持ち物が無く、受け手が生きていて持ち物が取れるとき、受け手の持ち物を奪う。受け手の slot は消費済み（持ち物なし）になり、使用者の slot に同じ持ち物が載る。威力は変えない（40 / 60）。次の場合は奪わない: 使用者が持ち物を持つ / 受け手の持ち物が無い / 受け手が ねんちゃく（使用者がかたやぶり・ターボブレイズ・テラボルテージでない） / 受け手の持ち主自身のメガストーン / 使用者が同じ種族のメガストーンを受けられない / みがわりが一撃を吸う / まもる・外れ・無効 / 受け手が倒れた命中 / 使用者が倒れた。DP は剥がしと同じ `item_hit_leaves`（中身は `item_transfer_after_hit_leaves`）を `resolve_attacker_leg`・交代 vs 技の `transition_with_cache`・片側だけ行動の `partial_act_outcomes` の 3 経路で通す。命中葉が無い枝（`hits_count = 0`、無効）は通さない。片側だけ行動の経路は みがわり を `substitute_hit_leaves` で見てから通す。MC は 6 か所の `team_perform_attack` 呼び出しの直後（`item_transfer_mc_after_hit`。受け手の HP が減ったときだけ命中とみなす）。

**トリック / すりかえ (Trick / Switcheroo)**: 変化技。両者の持ち物を入れ替える。片方だけ持つときは、持つ側の持ち物を相手へ移す（空の側は空のまま）。次の場合は入れ替えず失敗する: 両方とも持ち物が無い / 受け手が ねんちゃく（持ち物の有無によらず。使用者がかたやぶり等でない限り） / 受け手の持ち物が取れない（持ち主自身のメガストーン、ねんちゃく） / 使用者の持ち物が取れない（持ち主自身のメガストーン。使用者自身の ねんちゃく は止めない） / 受け手が移される持ち物（メガストーン）を持てない / まもる / 受け手の身代わり（すりぬけの使用者は通す） / 受け手が倒れている。

**剥がしとの違い**: 移しは持ち物を消費フラグで空にし、受けた側へ `my_item_override` / `opp_item_override`（`Some(x)`）で載せる。`live_roster` が今の持ち物を返すので、たべのこし・こだわりスカーフ・きあいのタスキ・木の実などの読み手は受けた持ち物で動く。交代を跨いで slot に残る（消費フラグと同じ）。DP のメモキーは `SwitchingGameState` の `derive(Hash, Eq)` に含まれる。MC は rollout ごとに基底チームの複製を持ち、移しでは基底と重ねの両方の `item` と消費フラグを書く。

**こだわりスカーフの固定（移しの時点）**: 固定は技を出した時点で scarf を持っていた側に掛かる（Showdown の choicelock は ModifyMove で、道具を持っている使用者に掛かる）。移しで scarf を受けた側は、受けた時点で固定が外れる（Showdown の setItem の Start）。そのため、先に行動した側が後から受けた scarf は固定されず、後から行動する側が受けた scarf は次の技から固定される。移した側は持ち物を失うので `-1`（既存の規則）。どろぼう / ほしがる で scarf を得た使用者は、その技の時点で scarf を持っていないので固定されない。DP は `item_transfer_leaf` が `CHOICE_VOID`（-2）を立て、ターン末の `apply_choice_locks` が未固定に戻す。MC は `turn_void` の印で同じ規則。

**Showdown との対応**:
- トリック / すりかえ の順序（両者の takeItem → TakeItem 判定 → setItem、どちらかが取れなければ全体が失敗）: 一致。Showdown の `trick` / `switcheroo` の `onHit` を読んで確認。
- 身代わり: 変化技は身代わりに止まる（Showdown の substitute の `onTryPrimaryHit` は `getDamage` が無効なときに `-fail` を出し、変化技も対象）。すりぬけ（`move.infiltrates`）は通す。音技は `bypasssub` 経由で通る。マジックミラーは champout の本文どおり設置技だけを跳ね返す（`hazard.mbt`）ので、トリックは跳ね返らない。
- ねんちゃく: 受け手の ねんちゃく は `onTryImmunity` で トリック / すりかえ を持ち物の有無によらず失敗させる。どろぼう / ほしがる は受け手の持ち物を取れなくする（Showdown の stickyhold の `onTakeItem`）。かたやぶり / ターボブレイズ / テラボルテージ は止めない（`move.ignoreAbility`）。使用者自身の ねんちゃく は、自分の持ち物を `source.takeItem()` で渡す経路では止めない（`source === pokemon`）。一致。
- メガストーン: 持ち主の種族（`takeItem`）と受け取る側の種族（TakeItem の判定）の両方で判定する。一致。
- 差（瀕死の受け手）: Showdown の どろぼう / ほしがる の `onAfterHit` は使用者の HP だけを見て、受け手が命中で倒れていても奪う（`takeItem` に HP の確認が無い）。本モデルは依頼の規則どおり、受け手が倒れた命中では奪わない。
- 差（受け取った持ち物の発動）: Showdown は受け取った木の実・しろいハーブを更新判定で即時に発動する（オボンのみは HP が半分以下なら直後に回復）。本モデルは既存の発動点（命中で閾値を跨ぐ、技の後のハーブ判定、ターン末）でしか発動しない。受け取った直後には回復しない。
- 差（リチャージ中の受け手）: 受け手がリチャージ中のターンに、その行動位置より前に scarf を受けたときは、Showdown では固定が外れる。本モデルは移しの印を立てるのが行動位置の後に受けた場合だけなので、先に受けたターンの固定は残る（近似）。
- 未モデル: Sticky Barb（Showdown の stickyhold は Sticky Barb 持ちを除外する）。

#### ダブル DP / MC

**規則**: シングルと同じ `item_transfer_outcome`。持ち物の今の値は `battle_mon`（`held_view`）が返す。移しは squad 単位で、受けた持ち物名を `DoubleFieldHp.item_moved` に書き（添字 `moved_item_index`: 味方 squad 0..3、相手 4..7）、渡した側は消費の印 `used_item` を立てる。受けた側は印を下ろす（`clear_item_used`）。印と受けた持ち物は交代を跨いで squad に残る（剥がしの印と同じ）。`item_moved` は `item_live` が 1 の入力（どれかの体が どろぼう / ほしがる / トリック / すりかえ を持つ）だけ書く。0 の入力は配列を共有したまま書かず、従来と同じ値を返す。DP のメモキーは `pack_moved_items`（`DoubleDpKey.mi`）、`state_at` と `copy_field` が引き継ぐ。

**掛かる経路**: 命中の後処理は `double_item_transfer_hit` の 1 か所で、呼び出しは DP の `land_and_continue` と MC の `rollout_land` の 2 か所。どちらも `apply_hit`（ダメージとはたきおとすの剥がし）のあと、身代わりが全部吸った・受け手が倒れた・まもる・外れ・無効、の各枝で抜けた後にだけ通す。`apply_hit` の呼び出しも この 2 か所だけなので、一撃が体に届く経路はすべてここを通る。
- 両側が行動: 行動順どおりに解決する。
- 交代と技: DP は turn 入口の `apply_switch` で交代が先に済み、命中は入ってきた体に当たる。MC は `apply_snapshot_switch` / `send_best_bench` / `replace_fainted` で同じ。途中の交代（強制交代・命中後交代）の後の行動も `pos` の squad を読む。
- 片側だけ行動: ねむり・ひるみ・まひ・こんらん・リチャージで行動できない側は命中しないので移しも無い。行動できない相手に当たった一撃は、相手が動けなくても移す。
- 対象: `apply_hit` に渡る target（実際に当たった slot）だけ。このゆびとまれ・ひらいしん等で引きつけられた slot と、ひんしの振り替え先が当たった slot。

**ダブルの差**:
- 味方は選べない: ダブルの対象コード 0（`ChooseFoe`）は敵だけ。Showdown の normal は味方も選べるので、トリック / すりかえ は味方と入れ替えない。対象コードの DB 値は pokedex 未初期化のこの checkout では確認できていないが、はたきおとすと同じ 0 と想定する。
- 技固定なし: ダブルは技固定を持たない（DP / MC / select に `my_choice` 相当が無い）。そのため移しによる固定の解除・付与は効果が無い。こだわりスカーフの素早さ 1.5 倍だけが持ち物に従い、行動順は turn 入口の持ち物で決まるので、移しが起きたターンの行動順は変わらず、次のターンから受けた側が速くなる。
- 受けた持ち物の即時発動なし（シングルと同じ）。たべのこし・ものまねハーブ・しろいハーブ・メンタルハーブ・混乱実・ふうせん・こだわりハチマキ等のダメージ補正は、既存の発動点で受けた持ち物として読む。
- 刈り込み（`prune_slot_actions`）: 移しの技とはたきおとすは落とさない（`item_move_protected`）。持ち物の効果はダメージと状態に出ないので、ダメージと効果だけで比べると同じ技に見えてしまうため。トリック / すりかえは残す側にもしない（使用者の持ち物を失い得るので、支配の前提が成り立たない）。どろぼう / ほしがる は残す側になれる。
- MC の方策: 貪欲な選択はダメージの割合で比べる（`pick_slot_action` の `score_move_at`）。変化技は 0 点なので、トリック / すりかえ は与ダメージが正の技より選ばれず、点数 0 の行動と並んだときと ε 抽選でだけ選ばれ得る（既存の変化技と同じ扱い）。DP は全行動を比べる。

**Showdown との対応（ダブル）**:
- 身代わり: トリック / すりかえ は受け手の身代わりに止まる（シングルと同じ `substitute_blocks_status_move`）。すりぬけは通す。どろぼう / ほしがる は身代わりが一撃を全部吸えば奪わない。
- ねんちゃく・メガストーン・受け手が倒れた命中: シングルと同じ（上の差を含む）。
- 対象の味方選択: 上の「味方は選べない」の差だけ。

### ばけのかわ (Disguise, ミミッキュ専用) — DP

- **状態**: `SwitchingGameState` に per-slot `my_disguise_busted : Array[Bool]` / `opp_disguise_busted : Array[Bool]` を追加 (`false` = 未消費 intact、`true` = 剥がれ済み busted)。HP / ランク等と同じく state の一部なので DP cache key に含まれ、intact / busted で別 state として memoize される。書き込みは `with_disguise_busted` が copy-on-write で行い、**交代でリセットしない** (1 戦闘 1 回)。
- **cache key**: `DamageKey.def_disguise_intact : Bool` を追加。intact は初段ブロック + chip、busted はフルダメージで同一 matchup のダメージが変わるため、含めないと intact でキャッシュした reduced 値が busted lookup を shadow / alias する。**intact のときは L2 disk cache をバイパス** (disk には常に disguise 非考慮の素値のみを載せる契約。wire format が hit_steps を持たず busted 相手に誤読されるため)。
- **damage transform**: engine は `disguise_active = false` 固定で呼ばれ (`build_input_with_ranks`)、`r.variants` の `total_damages` は素の全ヒット合算。初段減算 + chip 付与は payoff 層の `outcomes_from_calc_result` → `disguise_reduced_mean` (`damage_utils.mbt`) で行う。
  - `chip = r.defender_hp / 8` (= `combatant_max_hp(defender) / 8` 床)。`r.defender_hp` は engine が `def_hp_override` 込みで解いた防御側最大 HP なので chip の SSoT。
  - `disguise_reduced_mean` は初段の `damage_per_roll` 合算 `s0` を全合算 `s` から引き (`reduced = max(s - s0, 0)`)、`/16` → burn fold → `+ chip`。単発技は `s0 = s` なので `reduced = 0`、mean = chip。連続技は**初段のみブロック**し 2 発目以降は通す。
  - reflect (反射) 経路も intact のとき同様に `combatant_max_hp(defender) / 8` の chip 化 (engine の `def_hp_override` と整合)。
- **反動/ドレイン精度 (`dmg_for_effects` 分離)**: 反動・ドレイン回復は「実際に与えたダメージ」基準で計算する必要があるため、`dmg_for_effects = actual_dmg - disguise_chip` を別に持つ。ブロック時は mean = chip なので `dmg_for_effects = 0` → 反動なし・ドレイン回復なし。接触判定・追加効果 (状態異常 proc 等) は chip ヒットでも通常どおり発生する。
- **bust フラグ書き込み条件**: intact かつ `power > 0` かつ `hits_count > 0` (実際に着弾したダメージ技ヒット) のときのみ被弾側 slot の busted を立てる。変化技・タイプ無効 (`is_immune`) では剥がれず chip も出さない。

### MC parity

`team_monte_carlo.mbt` が 3 特性とも DP と同一セマンティクスを実装。MC はメガした slot を種族へ書き戻したうえで **raw ability** (`is_mega = false`) を使い、screening 用に **単一ロール近似** (variant 加重平均 = `avg_damage` 相当) で評価する。

- **いかく**: `apply_intimidate_on_entry` を初期 lead 2 コール (`own`/`opp`) と交代 (voluntary / forced) の各 entry で呼ぶ (DP と同じ truth table を共有)。
- **あまのじゃく**: `apply_stat_effects` を DP と共有 (SSoT)。
- **まけんき / かちき**: いかく経路 (`apply_intimidate_on_entry`) と相手ダウン技 (`apply_stat_effects`) を DP と共有 (SSoT)。反応は両経路とも `apply_opp_drop_reaction` を、実際に下がった能力ごとに 1 回呼ぶ (いかく は 1 能力なので 1 回)。
- **ばけのかわ**: `disguise_intact_mc(team, active, busted)` が「ばけのかわ持ち かつ `busted[slot] == false`」で intact 判定。`own_disguise_busted` / `opp_disguise_busted : Array[Bool]` を `team_rollout` ローカルに持ち (slot-bound・戦闘持続、交代非リセット)、damage は同じ `disguise_reduced_mean` を再利用。busted は `res_bust` を返して被弾側配列へ書き戻す。
- 各特性を `|dp - mc| < 0.15` の value-tol で pin し、非該当チームでの決定性 (no-op) と greedy/damage coherence を感度ガードで確認する。

### 検証範囲

- `entry_abilities_test.mbt` — `apply_intimidate_on_entry` の分岐網羅 (無 / ばんけん / ミラーアーマー / びびり / あまのじゃく / 無効化 8 種 / 非いかく entrant no-op / 相互いかくの 2 独立コール)
- `ability_immunity_test.mbt` — `ability_blocks_intimidate` / `ability_reverses_stat_changes` の特性集合定義
- `switching_game_intimidate_wbtest.mbt` — DP 配線 (初期 lead / Switch arm / partial_act / 死に出し、mega 後実効特性判定、clamp)
- `team_monte_carlo_intimidate_parity_wbtest.mbt` — MC/DP value parity + 各分岐 (ばんけん / ミラーアーマー / びびり / あまのじゃく / 無効化) + 非いかくチーム no-op
- `switching_game_contrary_wbtest.mbt` — `apply_stat_effects` の反転 (からをやぶる 等の自己積み反転、あまえる 等の被弾反転、いかく反転、target 0/1)
- `team_monte_carlo_contrary_parity_wbtest.mbt` — Contrary の MC/DP parity
- `switching_game_disguise_wbtest.mbt` — 初撃ブロック + chip、連続技初段のみ、変化技/タイプ無効で非剥がれ、交代非リセット、`dmg_for_effects` 分離 (反動/ドレイン)、`def_disguise_intact` cache key
- `team_monte_carlo_disguise_parity_wbtest.mbt` — Disguise の MC/DP parity + busted 配列の戦闘持続
- `switching_game_defiant_competitive_wbtest.mbt` — まけんき / かちき の反応 (いかく / 相手ダウン技 / 複数ダウン技は下がった能力ごとに反応 / 開始時点で下限の能力は不変 / 重複エントリは 1 回 / 自傷不発 / 上限 +6 / 下限不発 / 防がれたダウン)、持ち主別 clamp (`clamp_rank_for`)、DP 配線 (交代いかく・連続交代の累積・交代退場リセット・くすぐるで攻撃のみ下限)
- `team_monte_carlo_defiant_competitive_parity_wbtest.mbt` — まけんき / かちき の MC/DP parity (lead いかく・相手ダウン技・複数ダウン技 (くすぐる) は下がった能力ごとに反応・MC no-op)
- `held_item_stat_reset_wbtest.mbt` — しろいハーブ の判定 helper (負のランクを全て 0・正は残す / 消費済み・他の持ち物・ひんし・範囲外は no-op / 両側独立 / 消費済み所持者の itemless view)
- `switching_game_white_herb_wbtest.mbt` — しろいハーブ の DP 判定点 (なきごえ・自己ダウン・まけんき / かちき の反応後・クリアボディ 不発・いかく (lead / 交代 / partial-act)・ミラーアーマー反射・消費の持続・技の後に後攻が解除後の B で受ける・EOT・メガ直後)
- `team_monte_carlo_white_herb_parity_wbtest.mbt` — しろいハーブ の MC/DP parity (自己ダウン後の被弾 / 登場時いかく の lead)
- `held_item_mirror_wbtest.mbt` — ものまねハーブ（正の差分だけ、あまのじゃくの反転、一度で消費、まけんきの正味、フラグ 0 ではコピーしない）
- `double_herb_wbtest.mbt` — ダブルのしろいハーブ（インファイト・登場時いかく）とものまねハーブ（相手だけ、味方はコピーしない、あまのじゃく）
- `switching_game_stat_drop_block_wbtest.mbt` — 相手ダウンの防御特性 (クリアボディ / しろいけむり / メタルプロテクト の全能力ブロック、かいりきバサミ の攻撃のみ、はとむね の防御のみ、フラワーベールは自分がくさのとき全能力、自己ダウン免除、不発のダウンは反応しない、いかく 専用特性 / ばんけん は通る、あまのじゃく は反転が先、そうしょく / ひらいしん の吸収上昇は反応しない、DP 配線 `with_post_hit_effects`、フラワーベールのメガ後タイプ)
- `team_monte_carlo_stat_drop_block_parity_wbtest.mbt` — クリアボディ による相手ダウン技 (なきごえ) と はとむね による攻撃技の防御ダウンの MC/DP parity。フラワーベールはくさならなきごえといかくを防ぎ、フェアリーは plain と bit 一致
- `switching_game_sap_sipper_wbtest.mbt` — そうしょく の吸収 (くさ攻撃 / 状態 / やどりぎのタネ / 相手素早さダウン / リーフストーム の自己ダウン不発 / 自分狙いのくさ技は非吸収 / グラスフィールド / くさ以外は通常 / A +6 頭打ち / ±6 積み上がり / Protean 固定 / 持ち主の技は非吸収 / 命中 100 の固定 / 1 ターン解決で単一 leaf)
- `switching_game_absorb_wbtest.mbt` — ちくでん / ちょすい / かんそうはだ の 1/4 回復、でんきエンジン の素早さ +1、ひらいしん の特攻 +1、もらいび の無効ともらいび状態、満タン頭打ち、瀕死は効果なし、+6 頭打ちと +2 を超える積み、自分・天候技は非吸収、Protean、サンダーダイブ の崩れ、命中 100、交代先と出ていく側
- `switching_game_dry_skin_wbtest.mbt` — かんそうはだの雨 1/8・日照 1/8（上限 / ひんし / 控え / 砂はチップのみ / たべのこしより前 / メガ後特性）と DP・MC の終端値
- `switching_game_flash_fire_wbtest.mbt` — 未発動の炎技は 1.5 倍しない、吸収後と同一ターンの後攻は 1.5 倍、交代で解除、非炎は不変、キャッシュが混ざらない、こおりのまま発動、瀕死とにほんばれは状態にしない
- `switching_game_mega_absorb_wbtest.mbt` — メガターンの吸収 / タイプ無効 / 特性無効をメガ後の実効特性・タイプで判定 (そうしょく を得る・失う、ふゆう、ゴースト、エレキスキン、Protean ロック解除)。MC はダメージ技の無効を命中 100 にし、変化技は技の命中率のまま
- `team_monte_carlo_sap_sipper_parity_wbtest.mbt` — そうしょく の MC 経路 (post-hit / 状態付与 / 命中) と、乱数の入らない matchup での DP/MC parity (horizon 2 / 3)
- `team_monte_carlo_absorb_parity_wbtest.mbt` — 回復 / ランク上昇 / もらいび / 瀕死 / でんじは / 命中 / あまごい の MC 経路と、ちょすい の DP/MC parity
- `team_monte_carlo_flash_fire_parity_wbtest.mbt` — MC の吸収で状態が付き、炎技の実ダメージだけ 1.5 倍になり、非炎は同じロール、先攻と後攻で rollout の値が分かれる

### MVP 対象外 (将来拡張)

- ミラーアーマーによる技由来 (非いかく) の能力ダウンの反射 — 反射された能力ダウンで まけんき / かちき の使用者が反応する経路を含めて未対応 (いかく の反射は `apply_intimidate_on_entry` で対応済み)
- あまのじゃく × はらだいこ — はらだいこ は `move_meta` 未収録のため現状 edge case は発生しない

## 将来拡張

- `SwitchingGame` / `ScreenedSwitchingGame` をダブルの同時行動に載せること（現在この 2 つは Single 専用。ダブル選出は `double_dp` / `double_turn` / `double_rollout`）
- 状態異常 / 天候 / フィールドのモデル化
- 変化技の効果拡充 — 上記 Post-hit 節 参照。`pkdx_patch/005_move_meta_posthit/data.json` に行を足すだけで追加可能。確率副次効果・特性免疫を扱う場合は `move_meta` テーブルのスキーマと `@model.Move` 側のフィールド追加が必要
- `team_rollout` の ε-greedy から局所 Nash LP への切替 (rollout の変化技評価を精緻化)
- Aggressive αβ-pruning (child alpha/beta propagation) — 現状の node-level 保守的実装は子を常に `(-1, +1)` で呼ぶため bit-exact だが、速度は saddle skip に依存する
- Iterative deepening + transposition-table による action reordering — αβ の β-cutoff ヒット率を上げる

新 team-level variant は `TeamPayoffModel` enum と `team_payoff_matrix_with_team_model` ディスパッチに分岐を足す。pairwise 系は意図的に削除したため、再導入は非推奨。
