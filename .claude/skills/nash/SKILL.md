---
name: nash
description: "ナッシュ均衡ソルバー。零和対戦 (ポケモン選出、構築マッチアップ、じゃんけん型メタ) の最適混合戦略、選出最適化 (pkdx select)、メタ乖離分析 (pkdx meta-divergence) を提供。「最適選出」「選出分布」「構築メタ」「対面ジャンケン」「使用率 vs 最適」等の質問時に使用。"
allowed-tools: Bash, Read, AskUserQuestion
---

# Nash Equilibrium Skill

零和 2 人ゲームの混合戦略ナッシュ均衡ソルバーと、その上に構築された選出最適化・メタ乖離分析。

## パス定義

```
SKILL_DIR=（このSKILL.mdが置かれたディレクトリ）
REPO_ROOT=$SKILL_DIR/../../../..
PKDX=$REPO_ROOT/bin/pkdx
VIZ=$REPO_ROOT/scripts/select_grid_viz.sh   # pkdx select の進捗可視化
```

`$VIZ` は `pkdx select --progress=json` の stderr (JSON Lines) を受け取り、stdout が TTY なら 60×60 グリッドを live 描画、TTY 以外では phase 境界 + dp ノードサマリの数行ログに自動切替する。single の `pkdx select` を呼ぶときは原則として `2> >($VIZ)` を付ける。double はセルイベントを出さないので付けない。Phase 2b では実行主体 (エージェント / ユーザー手動) を AskUserQuestion で選ばせる。

## 用語

| 用語 | 意味 |
|---|---|
| value | 行プレイヤーから見たゲーム値 (期待利得) |
| exploitability | 現在の戦略 σ に対する最良応答で得られる追加利得。零和で 0 なら σ は Nash 均衡 |
| support | 確率 > 0 の純戦略 index 集合 |
| TeamPayoffModel | 利得の作り方。single は `switching_game` / `screened_switching_game:<trials>:<seed>:<keep_top>`（turn_limit 既定は MC=5 / DP=5。`switching_game:<N>` で個別上書き可）。double は `double_turn` / `double_dp:<turn_limit>` / `double_rollout:<trials>:<seed>:<turn_limit>`。double で省略したときの既定は `double_dp:1` |
| BattleFormat | `single` / `singles` = 先頭 1 + 控え 2（60 通り）。`double` / `doubles` = 先発 2 + 控え 2（`double_brings` で 6 体なら 90 通り）。JSON の `selection_roles` は `["lead","lead","bench","bench"]` |

詳細はまず `references/` を参照:
- `references/theory.md` — 零和 LP / Simplex / Fictitious play / MWU の数式と根拠
- `references/exploitability.md` — exploitability / NashConv / KL / L1 の定義と使い分け
- `references/payoff_semantics.md` — SwitchingGame / ScreenedSwitchingGame と、ダブルの `double_dp` / `double_turn` / `double_rollout` の仕様と選択基準

## Phase 0: 初期化

### 0-1: pkdx 存在確認

```bash
$PKDX nash --help >/dev/null 2>&1 && echo "OK" || echo "NOT_FOUND"
```

NOT_FOUND の場合は以下を案内してスキルを終了:
```
pkdx CLI が見つかりません。リポジトリルートで以下を実行:
  ./setup.sh
  bash scripts/moon_build_native.sh
```

## Phase 1: タスク選択 (AskUserQuestion)

| # | 質問 | header | オプション |
|---|------|--------|-----------|
| 1 | 何を計算しますか？ | 計算種別 | 既知の行列を解く (nash solve), 選出最適 (select), メタ乖離分析 (meta-divergence), 構築マッチアップ DOT グラフ (nash graph) |

選択に応じて Phase 2 以降に分岐。

## Phase 2a: `pkdx nash solve` — 行列 / monocycle characters を解く

### 入力形式の決定

| # | 質問 | header | オプション |
|---|------|--------|-----------|
| 1 | 入力の種類は？ | 入力形式 | 行列を直接入力 (matrix), monocycle character (p, v) リスト (characters) |

**matrix 形式**: m×n の実数行列（1×N / N×1 を含む）。正方でなくてよい。入力は行プレイヤーの利得で、ソルバは列プレイヤーの利得を `-A` とする零和ゲームとして解く。simplex が iteration limit（`SimplexFailure`）で止まった場合、または有限な行列なのに数値誤差で `InconsistentGame` になった場合は、正方と同じく fictitious play → MWU に fallback する。各行の長さは n で揃える。0 行・0 列の空行列と、行の長さが揃っていない入力はエラー。`labels` の長さは行数 m。m = n のとき、このラベルは列の行動にも同じ順で対応する。m ≠ n のとき、列の行動は `col_strategy` と `support.col` の index で参照する。

**characters 形式**: 各キャラに `label` (名前)、`power` (スカラー p)、`v` (2D ベクトル {x, y})。利得は `A[i,j] = (pᵢ − pⱼ) + vᵢ × vⱼ` で自動生成され、キャラ数の正方行列になる。

### 実行

```bash
cat <<'JSON' | $PKDX nash solve
{
  "matrix": [[0, 1, -1], [-1, 0, 1], [1, -1, 0]],
  "labels": ["R", "P", "S"]
}
JSON
```

または:

```bash
cat <<'JSON' | $PKDX nash solve
{
  "characters": [
    {"label": "A", "power": 0, "v": {"x": 2, "y": 0}},
    {"label": "B", "power": 0, "v": {"x": -1, "y": 1.7}},
    {"label": "C", "power": 0, "v": {"x": -1, "y": -1.7}}
  ]
}
JSON
```

出力 JSON:
```json
{
  "value": 0,
  "row_strategy": [0.333, 0.333, 0.333],
  "col_strategy": [0.333, 0.333, 0.333],
  "exploitability": 0,
  "nash_solver": "simplex",
  "support": {"row": [0, 1, 2], "col": [0, 1, 2]},
  "labels": ["R", "P", "S"]
}
```

`nash_solver` は解を返した経路 (`simplex` / `fictitious_play` / `mwu`)。simplex が iteration limit（`SimplexFailure`）で止まった場合、有限な行列なのに数値誤差で `InconsistentGame`（col LP unbounded など）になった場合、または結果が保証区間の検算（`verify_simplex`）を通らない場合は、まず安定化した列 LP（`src/payoff/nash_repair.mbt`）で解き直す。その解も検算を通れば `simplex` として返す（`nash_solver` は `simplex`、exploitability は検算した区間幅）。それでも通らなければ fictitious play に切り替わり、その exploitability が tol 以上なら mwu に進む。空行列や NaN/Inf は行列構築時に拒否され、fallback しない。tol の既定は 0.05、反復回数の既定は 10000。入力の `nash_solver_config.tol` と `nash_solver_config.iterations` で上書きできる。両方とも tol を超えたときはコマンドが失敗する。pure-saddle は simplex 経路の内側で返り、`nash_solver` は `simplex` のまま。simplex が成功したときの value・戦略・exploitability は変わらない。

### 結果整形

```markdown
## Nash 均衡結果

- **ゲーム値**: {value}
- **exploitability**: {exploitability} (< 1e-6 なら厳密解とみなしてよい)
- **solver**: {nash_solver}

### 行プレイヤーの混合戦略
| index | label | 確率 |
|---|---|---|
| 0 | {labels[0]} | {row_strategy[0]:.3f} |
...

### 列プレイヤーの混合戦略
(同上)

### support
- 行: {labels of support.row}
- 列: {labels of support.col}
```

## Phase 2b: `pkdx select` — 選出最適化

### 入力の収集

team (6 体), opponent (6 体), format (`single` / `singles` または `double` / `doubles`), `team_payoff_model` を取得する。

#### データソース

1. **`box/teams/*.meta.json`** (推奨) — team-builder Phase 8 または Champions スクショ取り込みで生成される。`.meta.json` の `members` 配列がそのまま combatant として使える (`types[]` + `base_stats{}` 形式を `pkdx select` が直接受け付ける)。
2. **ユーザー直接入力** — 上記がない場合、ポケモン名・ステータス・技を対話で収集する。

#### `.meta.json` からの読み込み手順

```bash
# 1. 自チームの .meta.json を特定
ls box/teams/*.meta.json

# 2. members を team / opponent に詰め替えて select に渡す
# skill は .meta.json の "members" を "team" キーに、
# 相手の .meta.json の "members" を "opponent" キーに設定する。
# battle_format は "singles" → "single"、"doubles" → "double"（または "doubles" のまま）。
# ダブルに switching_game / screened_switching_game は付けない。
# シングルに double_turn / double_dp / double_rollout は付けない。
```

**重要**: `base_stats{h,a,b,c,d,s}` と `hp`/`atk`/`def`/`spa`/`spd`/`spe` は、どちらも種族値として読まれる。Lv50 の実数値は `actual_stats{h,a,b,c,d,s}` に入れる。Champions スクショ取り込み経由なら `actual_stats` が揃っているが、skill 手順で作成した場合は種族値のみの可能性がある。`actual_stats` の無い体は、ダメージ計算が攻撃側 SP32・性格補正 1.1、防御側 SP0・無補正の既定を使い、HP (初期 HP と HP 比の分母) は防御側と同じ無振りの Lv50 HP になる (例: カバルドン 種族値 108 → 183)。`actual_stats` がある体はその H を使う。行動順の素早さも Lv50 の実数値で、`actual_stats` の S、無ければ種族値と `stat_points` の S・`nature` から計算した数、どれも無ければ無振り・無補正 (種族値 + 20) になる。S に振った体や性格で S が上がる体は、`actual_stats` か `stat_points` / `nature` を入れないと遅い側に数えられる。メガ後はメガの種族値に同じ振り (`stat_points` / `nature` が無いときは pre-mega の S から振りを戻す)。足りないデータ (実数値、priority、stat_effects 等) がある場合はユーザーに補完を促す。

**持ち物の名前**: `stat_system` が champions (既定) のとき、`pkdx select` は各体の `item` を champions.db の `items` と照合し、無い名前 (例: きあいのたすき) は `team[i].item` / `opponent[i].item` の場所と候補を添えたエラーで止まる。空文字は持ち物なし。champions.db が見つからない環境では stderr に警告を 1 行出し、照合せずに計算する。

#### モデル選択肢 (`team_payoff_model` フィールド)

format が single のとき:

- `"switching_game"` (single の既定) — 交代込み extensive-form ゲーム木。DP turn_limit=5 既定 (先制技 / ランク補正技に対応)。ただし turn_limit=5 は自動昇格閾値 (`N >= 4`) 以上のため、実行時は下記「CLI 側の自動フォールバック」により screening 版に置き換わる。長期戦評価が必要なら `"switching_game:<N>"` で turn_limit を上書き可
- `"screened_switching_game:<trials>:<seed>:<keep_top>"` — MC で選出行列を screening (rollout turn_limit=5)、下位を quantile cutoff で枝刈り、残存 sub-matrix だけ SwitchingGame DP (refine turn_limit=5 既定)。例: `"screened_switching_game:1000:42:0.3"`。パラメータを細かくチューニングしたいときだけ明示指定する

**CLI 側の自動フォールバック**（single のみ）: `switching_game:<N>` で `N >= 4` のとき、`pkdx select` は内部で `ScreenedSwitchingGame(trials=1000, seed=42, keep_top=0.3, refine_turn_limit=N)` に自動昇格する。skill 側で screening をどう使うか判断する必要はなく、常に `switching_game:<N>` で turn_limit だけ指定すればよい。明示的に `screened_switching_game:...` を書いた場合はそのまま使われる。double のモデルは昇格しない。

format が double のとき（省略時の既定は `double_dp:1`。フィールド自体を書かなくてよい）:

- `"double_dp:<turn_limit>"` — 先発 2 体の同時行動を、深さ `turn_limit` の厳密 DP で評価する。`1` は 1 ターンで、`double_turn` と同じ値
- `"double_turn"` — 1 ターンの厳密な同時行動
- `"double_rollout:<trials>:<seed>:<turn_limit>"` — 先発 1 ターンは厳密、その後をモンテカルロ

`switching_game` / `screened_switching_game` を double に渡すとエラー。double 用の 3 つを single に渡すとエラー。

詳細は `references/payoff_semantics.md`。

#### ダブルで未対応のもの

`double_turn` / `double_dp` / `double_rollout` は次を計算に入れない。結果を返すときに、この一覧が評価に入っていないことを一文で添える。

- てんのめぐみ（tokusei に無い）
- スポットライトは available = 0
- 接触による状態異常、ばけのかわ
- 最大 HP 反動（てっていこうせん）、わるあがきの反動、やどりぎのタネ、いたみわけ、ねがいごと
- キングシールドの接触による攻撃低下とフォルム、トーチカのどく
- 2 ターン技の溜め（ゴーストダイブも含めて溜めずにそのターンに撃つ）、ほろびのうた
- available = 0 の守り技（ブロッキング、スレッドトラップ、かえんのまもり、シャドーダイブ、トリックガード）
- いたずらごころのあく無効: すてゼリフは技データに相手への効果が無く判定に入らない（シングルと同じ。Champions 本文とは未一致）。相手へ能力変化を入れる変化技（いばる 等）はダブルでは判定しない（シングルは判定する）

入っているもの: とんぼがえり / ボルトチェンジ / クイックターン / すてゼリフ / バトンタッチの命中後交代（行き先は同時行動。もう一方の味方スロットにいる控えは選べない。同じ控えの取り合いの組は除く。入場は交代と同じ設置といかく。同じターンの後の行動は交代後のスロットを見る。とんぼがえり系は外れ・まもる・タイプ無効・吸収・使用者のひんし・控えなし・バインド中は出ない。すてゼリフは対象の攻撃と特攻を各 1 段階下げ、Showdown の boost が成功したときだけ交代する。クリアボディ・フラワーベール・下限・まもる・ぼうおんでは出ず、まけんき / かちき・あまのじゃく・しろいハーブ・ミラーアーマーはシングルと同じ扱い。バインド中でも控えがいれば出る。バトンタッチはまもるを抜け、長さ 7 のランク・こんらん・急所ブーストを控えへ渡す。ダブルにほろびのカウントとやどりぎのタネは無く、バインド中と控えなしでは出ない。解決時に行き先が場にいれば出ない）、ドラゴンテール / ともえなげ / ふきとばし / ほえるの強制交代（命中して対象が生き残り、相手側に生きている控えがいるとき、対象スロットをその控えの一様分布で入れ替える。DP は chance node、MC は一様乱択。もう一方の相手スロットにいる控えは出さない。入場は交代と同じ設置といかく。同じターンの後の行動は交代後のスロットを見る。強制交代された側はまだ出していない技を出さない。外れ・まもる・タイプ無効・対象のひんし・控えなしでは出ない）、しろいハーブ（下がった能力を 0 に戻して消費）とものまねハーブ（相手の上昇だけを同じだけコピーして消費。味方はコピーしない。誰も持っていなければ判定しない）、まもる系（みきり / キングシールドの防止 / ニードルガード / トーチカの防止）、てだすけ、ワイドガード、ファストガード、こらえる、サイドチェンジ、このゆびとまれ、いかりのこな、登場時のいかく、交代とひんし補充、状態異常（やけど・どく・もうどく・まひ・ねむり・こおり。変化技とダメージ技の追加効果。まひの行動不能は 12.5%）、割合反動（範囲は対象の実ダメージ合計に 1 回。いしあたま / マジックガードは止める）、自滅（味方を含む。しめりけで不発）、吸収（対象ごと。ヘドロえきは反転）、自分への変化回復（天候があるときはシングルと同じ倍率。起点が無いときは 1/2。ねむるは行動不能）、たべのこし、メガシンカ（1 チーム 1 体。行動順の前。いかくは撃たない）、ひらいしん（でんきの単体を生存中の特性へ寄せて無効にし特攻 +1。範囲は寄せず当たったときだけ。メガ後の特性。このゆびとまれが先。すじがねいりは寄せを無視。かたやぶりは通す。同速はスロット順）、よびみず（みず単体を同じ経路で寄せる。範囲は寄せない。誰も持っていなければ判定しない）、もらいび（ほのおを無効にしてそのスロットをもらいび状態にする。引き寄せも特攻上昇も無い。状態中の自分のほのお技だけ威力 1.5 倍。交代で消える。誰も持っていなければ判定しない）、設置（ステルスロック・まきびし・どくびし・ねばねばネット。交代とひんし補充の両スロット。先発には掛けない。メガのあと、いかくの前。命中と引きつけのあと。除去とコートチェンジを含む。こうそくスピンとキラースピンは自分のバインドも外す。やどりぎのタネは外さない。ホイールスピンは available = 0）、ひるみ（先に動いた攻撃だけ。範囲は対象ごとに独立。ねこだましは初行動、はやてがえしは相手の実効優先度が正のときだけ、であいがしらは初行動でなければ失敗。確率 1 未満は最終ターンだけ分岐。せいしんりょく・りんぷん・ちからずく・ふくつのこころはシングルと同じ）、stat_effects の能力変化（段階 0..4。自分は 1 回、当たったスロットは相手でも味方でも。クリアボディ・あまのじゃく・まけんき・かちき。ちからずくは残す）。本文に百分率がある能力変化（A/B/C/D/S。相手低下と自分上昇。げんしのちからは 1 回。りんぷんは相手だけ。該当技が無い入力は枝を分けない。命中低下は だくりゅう と ナイトバースト）。命中・回避ランク（スロットごと。命中判定は攻撃側の命中と防御側の回避。確定変化は どろかけ・かげぶんしん・あまいかおり・ちいさくなる・とぐろをまく・きりばらい。範囲は対象ごと）。こんらん（`confusion_chance`。範囲は対象ごと。マイペース・りんぷん・ちからずく・粉。DP の持続は代表値 4、ロールアウトは 2..5 一様。自傷 1/3 は付いている間。キーのみ / ラムのみは終了時にこんらんだけ。交代で消える。ぼうじんゴーグルは items に無く、ミストフィールドは地上のこんらんを止める）、メロメロ（性別が逆。どんかんと自分のアロマベールはかたやぶりで外れ、味方のアロマベールは外れない。メンタルハーブは消費して付かない。相手のその体が場を離れるかひんしになると解ける。行動不能は 1/2。メロメロボディは接触 30% を 1 回。あかいいとは items に無い）、あくび（着弾ターンの終了で予告が残り、次の終了で Sleep(2)。既に状態異常なら不発。ふみん / やるき / スイートベール / きよめのしお / フラワーベール。エレキフィールドは地上のねむりとあくびを止め、ミストフィールドは地上の状態異常を止める。交代で予告は消える）。天候（あめ・はれ・すな・ゆき）とフィールド（エレキ・グラス・ミスト・サイコ）は起点の技か特性が先発か控えにあるときだけ。持続 5。技威力、砂と雪の防御、砂の終了ダメージ、すいすい・ようりょくそ・すなかき・ゆきかき、あめうけざら・アイスボディ・サンパワー・かんそうはだ、グラス回復、サイコの先制防止とワイドフォース。あついいわ等の延長、ノーてんき、こだいかっせいの素早さは入れない。反動待ち（`recharge`。はかいこうせん / ギガインパクト等。無効でない命中で使用者が生き残ったときだけ付き、次のターンは技も交代もできない。外れ・まもる・タイプ無効・引き寄せでは付かない。相手を倒しても付く。深さ 2 以上の刈り込みは、最終ターンより前に反動待ちの技で反動待ちでない技を落とさない）。`pkdx damage --double` は範囲技の 0.75 倍だけで、選出の format ではない。

#### 読みターン数の決定 (AskUserQuestion)

format が **single** のときだけ、`team_payoff_model` 文字列を構築する直前に、ユーザーに「何ターン先まで読むか」を AskUserQuestion で必ず確認する。選択結果を `switching_game:<N>` / `screened_switching_game:<trials>:<seed>:<keep_top>:<N>` の `<N>` に埋め込む。

format が **double** のときはこの質問をしない。モデルは省略し、CLI の既定 `double_dp:1` に任せる。#256 後の 90×90（debug）は範囲技の深さ 1 が約 6 秒、単体技の深さ 1 が約 21 秒。深さ 2 は範囲技で約 2.2 分、単体技は外挿で約 29 分。ユーザーが深い探索を明示したときだけ `double_dp:<N>` または `double_rollout:<trials>:<seed>:<turn_limit>` を書き、単体技の 90×90 は深さが 2 以上で長くなると伝える。

| # | 質問 | header | オプション |
|---|------|--------|-----------|
| 1 | 何ターン先まで読みますか？ | 読みの深さ | おまかせ（5ターン先まで・通常対戦向け）, じっくり読む（10ターン先まで・積み展開も評価／時間長め）, サクッと（3ターン先まで・パーティ調整中の素早い確認） |

ユーザー視点の言い換え（質問・選択肢に出す表現はこちら、内部で扱う turn_limit 値は次の対応表）:

| ラベル | turn_limit | こう案内する |
|---|---|---|
| おまかせ（5ターン先まで） | 5 | 通常の対戦想定。ほとんどの構築・選出で十分な精度 |
| じっくり読む（10ターン先まで） | 10 | 積み技や全抜き展開、長期戦の見極めに。計算は数倍〜10 倍ほど時間がかかります |
| サクッと（3ターン先まで） | 3 | パーティを調整しながら大まかな選出傾向だけ早く確認したいとき |

ユーザーが「Other」で任意の正整数を入力した場合はそれを `<N>` に埋め込む。負値・0 は弾く。「ターン」を「先読み」「深さ」と言い換えても OK だが、`turn_limit` / `DP` などの内部用語はユーザー向け文面に出さないこと。

**エンコード**:

- 基本は `"switching_game:<N>"` を組み立てるだけでよい。`N >= 4` のとき CLI が内部で screening 版に自動昇格するので、skill 側で `screened_switching_game:...` を構築する必要はない
- screening パラメータ (`trials`/`seed`/`keep_top`) をユーザーが明示的に変更したい場合のみ `"screened_switching_game:<trials>:<seed>:<keep_top>:<N>"` を直接指定する

### 実行

#### 1. 入力 JSON をファイルへ保存

実行主体に関わらず、入力 JSON はまず `/tmp/pkdx_select_input.json` に書き出す (ユーザー手動ルートでも同じファイルを参照させるため heredoc ではなくファイル経由に統一する)。技の priority / stat_effects / status_effect / flinch_chance / recoil_num・recoil_den / self_ko / recharge / heal_kind 系 / weather_set / field_set は `pkdx moves` 出力をそのまま流せる。省略時はデフォルト (priority=0 / stat_effects=[] / 状態異常なし / flinch_chance=0 / 反動なし / self_ko・recharge=false / 回復なし / 天候・フィールド設定なし) 扱い。`recharge=true` はシングルの `switching_game` と、ダブルの `double_dp` / `double_rollout` が次のターンの行動不能として読む。`status_effect` は `{"kind":"やけど","chance":10}` の形、`flinch_chance` は ひるみ率 (%) の整数。トップレベルの `my_fresh` / `opp_fresh` (bool、省略可) はねこだまし用で、省略時は未追跡 (失敗もひるみも掛けない)。バトル開始のリードでねこだましを撃たせるときは `true` を入れる。select は毎選択をターン 1 とは扱わない。`heal_kind` は fixed / weather / drain / rest / leech_seed / pain_split / wish のいずれか (数値は `heal_num` / `heal_den`、weather のみ `heal_sunny_*` / `heal_harsh_*` も)。`weather_set` は sun / rain / sand / snow、`field_set` は electric / grassy / misty / psychic。崩れ技 (とびひざげり 等) とてっていこうせんの反動は名前で判定されるのでキー不要。

```bash
cat > /tmp/pkdx_select_input.json <<'JSON'
{
  "team": [
    {"name":"P0","type1":"ノーマル","type2":"","hp":100,"atk":100,"def":80,"spa":80,"spd":80,"spe":100,
     "ability":"","item":"","tera":"",
     "moves":[{"name":"のしかかり","type":"ノーマル","category":"物理","power":85,"priority":0,"stat_effects":[]}]},
    ...
  ],
  "opponent": [...],
  "format": "single",
  "stat_system": "champions",
  "team_payoff_model": "switching_game:<N>"
}
JSON
```

single の `<N>` は直前の AskUserQuestion で得た値を埋める (おまかせ=5 / じっくり読む=10 / サクッと=3、Other 入力時はその正整数)。`screened_switching_game` を選んだ場合は `"screened_switching_game:1000:42:0.3:<N>"` のように 4 番目のフィールドとして同じ値を付ける。double では `"format": "double"`（meta の `doubles` はそのままでも可）とし、`team_payoff_model` は書かない。技の `target` が無いときは `pokedex/champions.db` の move.target を引く。DB が無い入力は各技に `target`（0..14）を付ける。

#### 2. 実行主体の決定 (AskUserQuestion)

| # | 質問 | header | オプション |
|---|------|--------|-----------|
| 1 | 計算を誰が実行しますか？ | 実行主体 | エージェントが実行（結果だけ受け取る）, ターミナルで自分で実行（計算過程をグリッドで見たい） |

ユーザー視点の言い換え（質問・選択肢の文面はこちら、内部分岐は下記）:

| ラベル | 挙動 | こう案内する |
|---|---|---|
| エージェントが実行 | skill が直接 Bash 実行 | サクッと結果だけ欲しいとき。進捗は `[viz] phase ... done` の数行ログのみ |
| ターミナルで自分で実行 | コマンドを提示してユーザーが別ターミナルで実行 | single で計算過程を 60×60 グリッドで眺めたいとき。double はグリッドを出さない |

#### 3a. 「エージェントが実行」を選んだ場合

single:

```bash
$PKDX select --parallel=auto --progress=json 2> >($VIZ) > /tmp/pkdx_select_result.json < /tmp/pkdx_select_input.json
cat /tmp/pkdx_select_result.json   # ← 結果整形フェーズで使う
```

double はセル進捗を出さない。グリッドは 60×60 の single 用なので付けない。`--parallel` は double の行列を分割しない（既定の 1 のまま）。

```bash
$PKDX select > /tmp/pkdx_select_result.json < /tmp/pkdx_select_input.json
cat /tmp/pkdx_select_result.json
```

**進捗フィードバックを止めたい場合**: `--progress=off` (既定値) を明示するか、`2> >($VIZ)` を外す。長い `--progress-every` を渡せば dp ノードサンプル頻度を間引ける (例: `--progress-every=5000`)。

**`--parallel` フラグ**:

- 既定値 `1` は in-process 計算で、damage cache (`box/cache/damage_cache.sqlite`) の L2 を活用する。**同じチーム / 相手で複数回連続呼ぶ場合はこちらの方が速い** (ヒット率が高いと 2 回目以降が大幅短縮)。
- `auto` は `nproc()` (Windows は 64 で clamp) でシャード並列実行する。**turn_limit が大きい (5+) で初回計算かつ単発で結果を欲しい場合に最速**。シャードでは damage cache (disk) を使わないため L2 ヒット率は下がるが、CPU を全コア使い切れる利得が遥かに大きい。
- 明示的に整数を渡すこともできる (`--parallel=8` 等)。Windows 上では `MAXIMUM_WAIT_OBJECTS=64` の制約があり、それを超える明示指定はエラーになる。
- 緊急時は `PKDX_NO_PARALLEL=1` 環境変数で `auto` 指定を強制 1 に落とせる (テスト・デバッグ用 escape hatch)。

bit-exact parity は保たれているため、single の結果 JSON は `--parallel` 値に依存しない。double の `double_dp` / `double_turn` / `double_rollout` はシャードしない。`--parallel` を付けても in-process のまま。

#### 3b. 「ターミナルで自分で実行」を選んだ場合

1. ユーザーへコマンドを提示する。`<REPO_ROOT>` は `pwd` で取得した実体パス (例: `/Users/.../pkdx`) に展開し、コードブロックでそのままコピペできる形で渡すこと:

   ````markdown
   別ターミナルで以下を実行してください。完了したら次の選択肢で教えてください。

   ```bash
   cd <REPO_ROOT> && cat /tmp/pkdx_select_input.json \
     | bin/pkdx select --parallel=auto --progress=json 2> >(scripts/select_grid_viz.sh) \
     > /tmp/pkdx_select_result.json
   ```

   上は single。double は次にする（グリッドも `--parallel=auto` も付けない）。

   ```bash
   cd <REPO_ROOT> && cat /tmp/pkdx_select_input.json \
     | bin/pkdx select > /tmp/pkdx_select_result.json
   ```

   グリッドビジュアライザは single の並列パスでも動くが、子プロセスは `--progress=off` を強制するため細粒度の `cell_start` イベントは出ない。`PhaseStart` / `PhaseEnd` レベルの進捗だけ流れる。細粒度表示を見たい場合は `--parallel=1` を明示する (代わりに数倍遅くなる)。
   ````

2. 提示後、AskUserQuestion で完了確認を取る:

   | # | 質問 | header | オプション |
   |---|------|--------|-----------|
   | 1 | 実行は完了しましたか？ | 実行状況 | 完了したので結果を見せて, やっぱりエージェントに実行させる, キャンセル |

3. 分岐:
   - **完了したので結果を見せて**: `/tmp/pkdx_select_result.json` を Read で読み込み、結果整形フェーズへ進む。ファイル不在 / 空 / `value` キー欠落のときはエラーを伝えて再実行 or フォールバックを促す
   - **やっぱりエージェントに実行させる**: 3a へフォールバック
   - **キャンセル**: スキルを終了

出力:
```json
{
  "format": "single",
  "value": 0.0,
  "exploitability": 0.0,
  "selections": [[0,1,2], [0,1,3], ..., [1,0,2], ...],
  "selection_names": [["P0","P1","P2"], ...],
  "opp_selections": [...],
  "opp_selection_names": [...],
  "row_strategy": [...],
  "col_strategy": [...]
}
```

single の各 selection は `[lead, b1, b2]` の **順序付きタプル**で、**位置 0 が先頭選出 (lead)**、後ろ 2 体は控え (昇順)。シングル 6v6 では `6 × C(5,2) = 60` 通り列挙されるので `row_strategy` / `col_strategy` も長さ 60。同じメンバー集合でも先頭が違えば別エントリ扱いになる点に注意 (例: `[0,1,2]` と `[1,0,2]` は別物)。single の JSON に `selection_roles` は付かない。

screening（`screened_switching_game`、または turn_limit 4 以上の自動昇格）が行・列を落としたときは、Nash は残した部分行列で解く。`selections` / `opp_selections` と `row_strategy` / `col_strategy` は残した選出だけになり（keep_top 0.3 なら 60 のうち 18）、`exploitability` もその部分行列の上で測る（`max_i (Aq)_i − min_j (pᵀA)_j`）。落とした選出への逸脱は入らないので、全選出に対する exploitability ではない。

double の各 selection は `[lead, lead, bench, bench]`。6 体なら 90 通り。`selection_roles` は `["lead","lead","bench","bench"]` で、位置 0 と 1 が先発、位置 2 と 3 が控え。先発の左右は番号の小さい方が左。

### 結果整形

確率 > 1% の選出のみ表示。single は先頭の Pokémon を **太字**にする。double は先発 2 体を **太字**にし、未対応一覧を一文添える。

single:

```markdown
## 選出分布 ({format})

- **期待勝率 (value)**: {value:.3f}
- **exploitability**: {exploitability:.6f}

### 採用すべき選出
| 確率 | 先頭 → 控え |
|---|---|
| {p:.1%} | **{names[0]}** → {names[1]}, {names[2]} |
...

### 相手の最適選出
(同上)
```

double:

```markdown
## 選出分布 (double)

- **期待勝率 (value)**: {value:.3f}
- **exploitability**: {exploitability:.6f}
- 評価に入っていないもの: いかりのつぼ（急所で攻撃 +6。状態が分岐するため平均混合では表せない）、てんのめぐみ（tokusei に無い）、接触による状態異常、ばけのかわ、最大 HP 反動、わるあがきの反動、やどりぎのタネ、いたみわけ、ねがいごと

### 採用すべき選出
| 確率 | 先発 → 控え |
|---|---|
| {p:.1%} | **{names[0]}**, **{names[1]}** → {names[2]}, {names[3]} |
...

### 相手の最適選出
(同上)
```

## Phase 2c: `pkdx meta-divergence` — メタ乖離分析

### 入力の収集

- `usage`: 各ポケモン/構築の使用率 (合計 1)
- `matrix`: 対応するマッチアップ行列
- `labels`: 名前

### 実行

```bash
cat <<'JSON' | $PKDX meta-divergence
{
  "usage": [0.4, 0.3, 0.3],
  "matrix": [[0, 1, -1], [-1, 0, 1], [1, -1, 0]],
  "labels": ["R", "P", "S"]
}
JSON
```

出力:
```json
{
  "exploitability": 0.0,
  "expected_value": 0.0,
  "regrets": [0.0, 0.0, 0.0],
  "over_used": [],
  "under_used": [],
  "labels": ["R", "P", "S"]
}
```

`exploitability` は `max_i (Aσ)_i − σᵀAσ`（0 未満は 0）。σ から純戦略 1 つへ逸脱したときの利得増の最大で、片側の regret。`nash solve` の `exploitability` は零和の gap `max_i (Aq)_i − min_j (pᵀA)_j` で、対称な定和ゲーム（`A[i][j] + A[j][i]` が全ての i, j で同じ定数。反対称な零和を含む）に p = q = σ を入れると、meta-divergence の値のちょうど 2 倍になる。`over_used` は使用率 > 1e-3 かつ regret < −1e-3、`under_used` は regret > 1e-3 かつ使用率 < 1e-3。

### 結果整形

```markdown
## メタ乖離レポート

- **期待利得 σᵀAσ**: {expected_value:.3f}
- **exploitability**: {exploitability:.3f}

### 各要素の regret
| label | 使用率 | regret |
|---|---|---|
| {labels[i]} | {usage[i]:.1%} | {regrets[i]:+.3f} |

### 過剰使用 (over_used)
{names — 使用率 > ε だが regret < −ε}

### 過少使用 (under_used)
{names — regret > ε だが使用率 < ε}
```

## Phase 2d: `pkdx nash graph` — DOT 可視化

3 種類の入力を受け付ける:

1. **matrix 形式**: 既知の正方利得行列を直接渡す
2. **characters 形式**: monocycle (p, v) リストから自動生成（正方）
3. **team + opponent 形式**: `pkdx select` と同じ Combatant JSON。`box/teams/*.meta.json` の `members` をそのまま流せる

matrix / characters 形式は正方だけを受け付ける。DOT はノード集合が 1 つの有向グラフで、辺 `i -> j` のラベルが `A[i, j]`、両端が同じ `labels` を共有する。非正方は行と列で行動集合が違うのでこのグラフにはならない。矩形の零和は `pkdx nash solve` に渡す。team + opponent 形式は `(n+m) × (n+m)` の正方に埋め込んでから描くので、人数が違っても渡せる。

```bash
# matrix 形式
cat <<'JSON' | $PKDX nash graph --threshold 0.5
{"matrix": [[0, 1, -1], [-1, 0, 1], [1, -1, 0]], "labels": ["R", "P", "S"]}
JSON

# team + opponent 形式 (.meta.json 直接利用)
jq -n \
  --slurpfile team box/teams/<自>.meta.json \
  --slurpfile opp  box/teams/<相手>.meta.json \
  '{team: $team[0].members, opponent: $opp[0].members}' \
  | $PKDX nash graph --threshold 0.2 > matchup.dot
dot -Tpng matchup.dot -o matchup.png
```

### team + opponent 形式の詳細

- 入力フィールド: `team` / `opponent` (必須、Combatant 配列)、`stat_system` (任意、既定 `"champions"`)、`turn_limit` (任意、既定 `1`)
- 行列サイズ: `(n + m) × (n + m)` の零和拡張。上半 `[0..n)` が自チーム、下半 `[n..n+m)` が相手チーム。同陣営ブロックは可視化用ゼロ埋め
- ノード ID: `team_<i>` / `opp_<j>` の安定 ID + `label="..."` 属性。両陣営に同名ポケモンが居ても DOT で衝突しない
- `labels` フィールドは指定不可（メンバー名から自動生成）。明示するとエラー
- `matrix` / `characters` との同時指定もエラー

#### turn_limit の使い分け

| `turn_limit` | 評価方式 | コスト |
|---|---|---|
| `1` (既定) | 攻撃技の平均削り率差 (fast path) | 36セルで <1秒 |
| `>=2` | `switching_game_winrate([a],[b],N)` 1v1 DP | turn_limit に応じて秒〜数十秒 |

`turn_limit` を上げると積み技や交代評価が反映されるが、6×6=36 セルで全1v1 DP を解くため 5以上は本物の 6体構築では数十秒以上かかる。先に `1` で傾向を見てから必要なら上げる。

`threshold` で |A[i,j]| がその値以下のエッジを削除。大きな行列の可視化で有効。

## エラーハンドリング

| 状況 | 対応 |
|------|------|
| `invalid JSON: ...` | 入力 JSON の構文エラー。再入力を依頼 |
| `missing field: ...` | 必須フィールド不足。仕様を再提示して再入力 |
| `both matrix and characters provided; pick one` | どちらか一方を削除 |
| `matrix is not square: RxC` | `nash graph` の matrix / characters が非正方。正方にするか、矩形の零和は `nash solve` に渡す |
| `invalid JSON: matrix rows have inconsistent lengths: ...` | 各行の要素数を揃える |
| `invalid JSON: matrix must be non-empty` | 0 行または 0 列の行列は受け付けない |
| `usage does not sum to 1 (got X)` | 使用率を正規化し直す |
| `game is infeasible` / `unbounded` | 入力が退化 (LP が解けない)。対角/反対称性を確認 |
| `switching_game does not support double format` | format が double。モデルを消すか `double_dp` / `double_turn` / `double_rollout` にする |
| `screened_switching_game does not support double format` | 同上。screening は single 専用 |
| `support only format double` | ダブル用モデルを single に渡している。format を double にするか、single なら `switching_game` にする |

## 計算条件の注意

- **stat_system**: `pkdx select` は Champions SP 既定 (`"stat_system": "champions"`)。トップレベル JSON の `"stat_system"` フィールドで `"champions"` (既定) / `"standard"` を切り替え可能。旧バージョン (SV 等) のデータを使う場合は `"stat_system": "standard"` を明示する。
- **天候・フィールド**: ダブルは起点の技か特性が先発か控えにあるときだけ。持続は 5。あついいわ等の延長、ノーてんき、こだいかっせいの素早さは入れない。ランク変化は stat_effects として入っている。防御側の段階もダメージに入る（物理・サイコショック系は防御、特殊は特防。急所・せいなるつるぎ・てんねんはエンジンの規則どおり）。
- **命中・回避ランク（シングル）**: ランク配列は `[A, B, C, D, S, Acc, Eva]`。DP と MC の命中判定は攻撃側の命中と防御側の回避を読む。確定変化は どろかけ（命中 -1）、かげぶんしん（回避 +1）、あまいかおり（回避 -2）、ちいさくなる（回避 +2。ちいさくなる状態は付けない）、とぐろをまく（攻撃・防御・命中 +1）、きりばらい（回避 -1。命中時。まもると既存の壁・設置解除と同じ経路）。確率ダウンは だくりゅう（30%）と ナイトバースト（40%）の命中 -1 で、既存の確率つき能力変化（HP 減少・ちからずく・りんぷん）に載せる。てんのめぐみは tokusei に無く、確率を倍にしない。つぼをつく、なみだめの回避無視、するどいめ / はっこうなどの命中特性、天候の命中、たんじゅんは入れない。ダブルも同じ式で、スロットごとの命中と回避を読む。範囲技は対象ごとに判定し、自分への変化は使用者スロットだけ。
- **tera_type**: `combatant.tera` フィールドで指定可能。攻撃側 STAB のみに作用し、防御側タイプ書換は未実装。
