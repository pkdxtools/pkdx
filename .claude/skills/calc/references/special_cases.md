# ダメージ計算の特殊パターン

`pkdx damage` エンジンに実装されている「通常の物理/特殊ダメージ式から外れる計算」の網羅リファレンス。SKILL.md Phase 2 のフラグ定義では意味が取りきれない「なぜこのフラグがあるのか」「どう発動するのか」「出力 JSON に何が出るのか」をここにまとめる。

実装ファイル (`src/` 配下) と行番号を都度添える。疑わしい時は必ず実装で裏を取ること (仕様の更新で本ドキュメントが先に陳腐化する可能性がある)。

---

## 0. デフォルト実数値 (フラグ未指定時の暗黙投資量)

`--atk-stat` / `--def-stat` / `--def-hp` / `--atk-nature` / `--def-nature` を渡さないとき、エンジンは種族値から実数値を **攻防非対称のデフォルト** で自動計算する (`damage/engine.mbt:118-170`)。ここを誤解すると以降の全計算がズレるため最初に確認すること。

| 側 | Champions (SP) | scarlet_violet 等 (EV/IV) | 性格補正 | 実装 |
|----|----|----|----|----|
| 攻撃側 (攻撃に使う stat) | **SP=32 (最大)** | **EV=252 / IV=31** | **×1.1 (特化相当)** | `damage/stat.mbt:308-337` |
| 防御側 (受ける stat) | **SP=0 (無投資)** | **EV=0 / IV=31** | **×1.0 (無補正)** | `damage/stat.mbt:343-372` |
| 防御側 HP | **SP=0 (無投資)** | **EV=0 / IV=31** | ─ | 同上 |

- **「指定なし = 無投資 (SP=0)」では *ない***。攻撃側だけ最大投資 + 特化相当補正が暗黙適用される。「攻撃側は最大投資・防御側は無投資」は Showdown 等の主要ダメ計ツールと同じ前提で、意図的な設計 (`engine.mbt:144-146` のコメント参照)
- **検証例 (Champions)**: デカヌチャン (A 種族値 75) の攻撃側デフォルト = floor((75+32+20)×1.1) = **139**。防御側 HP (種族値 85) = 85+0+75 = **160** (いずれも実機確認済み)
- **実際の個体に合わせるには**: `pkdx damage` に SP / EV を直接渡すフラグは **無い**。投資量がデフォルトと異なる場合は実数値を自前計算し `--atk-stat` / `--def-stat` / `--def-hp` で渡す (rank 前の実数値として扱われる、Section 10 参照)。性格は `--atk-nature` / `--def-nature` に性格名を渡せば参照 stat に応じた補正が解決される (`engine.mbt:121-128`)
- **典型的な間違い**:
  - 無振り・無補正のアタッカーをフラグ無しで計算 → SP32+1.1 前提の過大ダメージを提示
  - 耐久振りの受けポケモンをフラグ無しで計算 → SP0 前提の過大な被ダメージを提示

---

## 1. 特性に由来する特殊処理

### おやこあい (Parental Bond)

- **発動条件**: 攻撃側特性 `おやこあい` かつ **単発技**。既に連続技 (Double Kick, Bullet Seed 等) には非適用
- **hit plan 解決**: `resolve_hit_plan` が `ParentalBond` variant を返す (`damage/multi_hit.mbt:115`)
- **計算**: 1 撃目は通常どおり 16 段階ロールを取る。2 撃目は **威力 1/4** で **フルパイプラインを再実行** (STAB / Skin / タイプ相性 / 特性 / 壁 / 道具 / きのみ / min-1 床補正 が独立に掛かる)。その上で 16 段階ごとに `damages[i] + damages2[i]` で合算 (`damage/engine.mbt:465-476`)
- **JSON 出力**: `hits_dealt: 2`
- **Skill Link・連続技との関係**: 連続技には乗らない (hit plan が `FixedHits(n)` / `Random2to5` に落ちるルートでは ParentalBond 分岐に来ない)

```bash
# おやこあいの検証 (単発技)
pkdx damage "メガガルーラ" "ハピナス" "すてみタックル" \
  --atk-ability おやこあい --format json
# → hits_dealt=2, damages は 1撃目 + 2撃目(威力1/4) の合算
```

### ばけのかわ (Disguise)

- **発動条件**: 防御側特性 `ばけのかわ` かつ `--disguise-active` (`disguise_active: true`)
- **挙動**: 通常のダメージ計算結果に「ばけのかわ消費 chip = 防御側 HP / 8 (整数床)」を 16 段階の各ロールに加算して返す。これにより `damages[]` は「ばけのかわが剥がれる際の chip + 実際の技ダメージ」を一発で表す合算値になる (`damage/engine.mbt` の variants ループ末尾)
- **JSON 出力**:
  - `damages[i] = base_damage[i] + chip` (chip = `def_hp / 8`)
  - `disguise_blocked: true` (chip 加算済みフラグ)
  - `disguise_chip: <chip 値>` (内訳)
  - `ko_text` は加算後の値で再計算
  - `is_immune: false`
  - `hits_dealt`: 通常通り技の hit 数 (chip は ability proc であり hit ではない)
- **2 撃目以降**: `--disguise-active` を外して再計算 (エンジンは状態を持たない)
- **非 ばけのかわ防御側**: `--disguise-active` 指定でも chip は加算されない (通常ダメージ)

### てんねん (Unaware)

- **双方向・独立**: 攻撃側が持てば防御側ランクを無視、防御側が持てば攻撃側ランクを無視 (両方同時可)
- **実装**: `damage/stat_resolution.mbt:135-140` で `atk_rank_mask` / `def_rank_mask` を OR で立てる
- **注**: `--atk-stat` / `--def-stat` の override は「rank 前の実数値」として扱われるため、てんねん下でも override は効く

### スキルリンク (Skill Link)

- **発動条件**: 攻撃側特性 `スキルリンク` かつ 2-5 乱数技
- **挙動**: `Random2to5` を `FixedHits(5)` に昇格 (`damage/multi_hit.mbt:119`)
- **ParentalBond との優先順位**: 連続技判定が先に来るので、スキルリンクで 5 固定になった技にはおやこあいは乗らない

### へんげんじざい / リベロ (Protean / Libero)

- **発動条件**: 攻撃側特性 `へんげんじざい` または `リベロ`
- **Gen 9 では交代出しごとに 1 回だけ発動**: 場に出てから最初の技を出す瞬間だけ使用者のタイプが技タイプへ変化し、STAB (1.5x) が乗る。一度発動した後は同じ交代出しの間は再変化しないため、**「常に STAB」ではない**。`pkdx damage` は次の 2 状態をフラグで切り替える:
  - **既定 (まだ発動していない / 出てきて最初の攻撃)**: STAB 判定用の `stab_types` に技タイプ (skin 解決後の最終 type) を追加し、`has_stab=true` → 1.5x (4096 ベースで 6144) を掛ける (`damage/engine.mbt:55-71`)
  - **`--protean-consumed` 指定 (この交代出しで既に発動済み)**: 技タイプを追加せず、Protean/Libero 由来の STAB を付与しない。発動後の使用者は変化済みタイプを保持するので、その実タイプを攻撃側のタイプとして扱い、技がそれと一致するときだけ通常 STAB が成立する (= 別タイプの技には STAB が乗らない)
- **変化技では auto-STAB を付与しない**: STAB はダメージ技にしか乗らないため、変化技 (`category=変化`) に対しては技タイプ追加を `mv.category != Status` でゲートする。これがないと変化技で `has_stab=true` が立ち、ダメージを伴う他経路 (可変威力等) へ波及しうる。物理 / 特殊 のみが対象
- **テラスタル中は非発動**: テラスタルするとタイプが固定され Protean/Libero は発動しない。そのため `--tera` 指定時 (`tera_type` 非空) は技タイプを追加せず、既存のテラ STAB ロジックに委ねる。Tera 一致 STAB (2x 等) はそちらで処理される
- **てきおうりょく との関係**: 特性は排他なので共存せず、発動時は常に 1.5x 固定で正しい (2x にはならない)
- **タイプ一致技の場合**: 元から STAB が成立しているので二重には掛からない (`stab_mult` は has_stab の有無のみで決まる)

```bash
# リベロ: 出てきて最初の攻撃。みず単タイプがでんき技を撃つと STAB が乗る
pkdx damage "<みず単ポケモン>" "<相手>" "<でんき技>" \
  --atk-ability リベロ --format json
# → でんき技にも 1.5x STAB。--tera 指定時は発動しない

# 既に発動済み (2 手目以降で別タイプの技を撃つ): STAB は乗らない
pkdx damage "<みず単ポケモン>" "<相手>" "<でんき技>" \
  --atk-ability リベロ --protean-consumed --format json
# → でんき技に STAB なし (特性なしと同じ)。変化後タイプと一致する技を撃つ場合は
#   攻撃側のタイプにその変化後タイプを与えて通常 STAB として計算する
```

### わざわい系と Body Press の相互作用

- **わざわいのつるぎ (Sword of Ruin)** ─ 通常技では相手 Def × 3/4。**ボディプレスに限り** 攻撃側自身の Def が攻撃値として使われるので、同じ能力が「攻撃値を下げる」方向に働く (`damage/engine.mbt:175-178`)
- **わざわいのおふだ (Tablets of Ruin)** ─ 物理技時に攻撃側 Atk × 3/4 (`damage/abilities.mbt:303`)。ボディプレス時は Atk を参照しないので非適用

### 体重依存技

- **けたぐり / くさむすび**: 防御側の体重で威力決定
- **ヘビーボンバー / ヒートスタンプ**: 自身 / 相手の体重比で 40 / 60 / 80 / 100 / 120 を決定 (`damage/engine.mbt:532-547`)
- **ヘヴィメタル** ×2 / **ライトメタル** ×1/2 を体重に適用 (`damage/engine.mbt:501-509`)
- **フラグ**: ユーザー側で制御するものは無い。ポケモンデータの `weight` 列で自動計算

---

## 2. 技に由来する特殊処理

### カテゴリ／参照ステータス override

| 技分類 | 判定 | 効果 | 実装 |
|--------|------|------|------|
| サイコショック / サイコブレイク / しんぴのつるぎ | 技名で自動 | Special のまま **防御側 Def を参照** | `stat_resolution.mbt:89-97` |
| ボディプレス | 技名で自動 | Physical のまま **攻撃側 Def を参照** | `stat_resolution.mbt:84-87`, `engine.mbt:87-93` |
| シェルアームズ | 動的 | `atk_atk × def_spd > atk_spa × def_def` で物理/特殊を選択 (**同点は特殊に落ちる**) | `stat_resolution.mbt:102-116` |
| せいなるつるぎ | 技名で自動 | **防御側の正ランクのみ無視** (負ランクは乗る) | `stat_resolution.mbt:130-132` |

- **シェルアームズの同点処理**: 厳密 `>` で物理判定。等号は特殊側 ─ 境界ケースで期待と食い違いやすいので注意
- **Wonder Room**: 上記すべて **未対応** (`WONDER_ROOM_NOT_SUPPORTED` コメント多数)。シングル前提で設計されているため、Wonder Room 下の Def/SpD 入れ替えは考慮していない
- **ボディプレス時の `--atk-rank`**: B ランクを渡す (攻撃ランクではなく防御ランク)。SKILL.md 側でもユーザーに注記する

### フリーズドライ (みずタイプへの特殊相性)

技名で自動判定。**みずタイプに対して相性 2 倍** を取る (通常チャートの こおり→みず 0.5 倍を上書き)。実装は `damage/freeze_dry.mbt` の `move_effectiveness_x4` に集約され、エンジンは `effectiveness_slots_x4` 経由でここを呼ぶ。フライングプレスの追加相性タイプも同じ関数が掛ける。

- **複合タイプはみず側スロットのみ上書き**: みず/ひこう (ギャラドス) = 2×2 = **4 倍**、みず/こおり (ラプラス) = 2×0.5 = **等倍**、みず/ドラゴン = 2×2 = **4 倍**
- **みずを含まない相手には影響なし**: 通常チャート通り
- **技「名」で判定** するため、スキン系等で技タイプが変わっても維持される (Gen9 準拠)
- **抜群判定の下流にそのまま伝播**: `total_eff_x16` 経由で いろめがね / たつじんのおび / 半減実の抜群ゲートすべてに効く。みず相手のフリーズドライで **ヤチェのみが発動する** (Section 6 の発動条件 2 を満たす)
- payoff 層の半減実ゲート (`damage/items.mbt` の `is_super_effective`) も `move_name~` 引数で同じ上書きを共有する (`items.mbt:173-176`)
- ピン留めテスト: `damage/freeze_dry_test.mbt` (等価構成: みず単への 2 倍 = 同ステータスのひこう単への通常こおり技と完全一致)

### フライングプレス (かくとう×ひこうの複合相性)

技名で自動判定。威力 100 / 命中 95 / 物理接触 / タイプはかくとう。**各防御タイプへの相性は、解決後の技タイプの相性とひこう相性の積** (Showdown `moves.ts` の `onEffectiveness`: `typeMod + getEffectiveness('Flying', type)`。Bulbapedia の単タイプ表と一致)。

実装は `damage/freeze_dry.mbt` の `extra_effectiveness_type` (技名 → 追加相性タイプ) と `move_effectiveness_x4`。エンジン (`effectiveness_slots_x4`)・`is_super_effective`・接触 fanout の無効判定が同じ関数を使う。`pkdx select` の SwitchingGame DP と MC screening は `calc_damage` 経由で揃う。

- **単タイプの例**: くさ / かくとう / ノーマル / こおり / あく = 2 倍、ひこう / どく / でんき / エスパー / フェアリー = 0.5 倍、ゴースト = 無効。むし / いわ / はがね は等倍
- **はがね/いわ**: 両スロット等倍 (素のかくとうなら 4 倍)。**かくとう/ひこう**: 2 倍 × 0.5 倍 = 等倍
- **ゴースト複合**: 片方が無効ならダメージ 0。ひこう側はゴースト無効を解除しない
- **STAB はかくとうのみ**。ひこうタイプやひこうテラスタルだけでは STAB も技タイプも変わらない。テラスタルで技タイプがかくとうと一致したときの STAB 強化は既存のテラスタル処理
- **タイプ変化**: 追加相性は Weather Ball / Skin 解決後の技タイプに掛かる。フェアリースキンはノーマル技にしか効かないので、通常のフライングプレス (かくとう) はスキン対象外。技タイプがノーマル / でんきに変わった場合はそれぞれノーマル×ひこう、でんき×ひこう (じめん無効は残る)。ノーマライズ / そうでん特性そのものは未実装
- **抜群ゲートは複合後**: たつじんのおび / フィルター / ハードロック / プリズムアーマー / いろめがねは `total_eff_x16`。くさ (複合 2 倍) ではたつじんのおびとフィルターが乗り、はがね/いわ (等倍) では乗らない。むし (等倍) にいろめがねは乗らず、でんき (半減) には乗る
- **半減実**: 実のタイプは技タイプ (かくとう = ヨプのみ)。発動条件の抜群は複合後。くさ相手のヨプのみは発動し、バコウのみ (ひこう) は技タイプ不一致で不発。通常かくとうが等倍のくさにはヨプのみは乗らない
- **タイプ強化道具** (くろおび / するどいくちばし) も技タイプのみ。くろおびは乗り、するどいくちばしは乗らない
- **未モデル**: ちいさくなる中の威力 2 倍・必中 (`minimize` フラグ)。じゅうりょく下で使えない点。命中 95 自体は技の `accuracy` をシミュレーションが読む
- ピン留めテスト: `damage/flying_press_test.mbt`、接触 fanout、`payoff/team_monte_carlo_flying_press_parity_wbtest.mbt` (DP / MC)

### 反射技 (カウンター / ミラーコート / メタルバースト / ほうふく)

| 技 | 倍率 | 反射対象 | タイプ | 優先度 | タイプ無効 |
|---|---|---|---|---|---|
| カウンター | 2.0 | 物理のみ | かくとう | -5 | ゴースト |
| ミラーコート | 2.0 | 特殊のみ | エスパー | -5 | あく |
| メタルバースト | 1.5 | 物理 + 特殊 | はがね | 0 (後攻時) | (なし) |
| ほうふく | 1.5 | 物理 + 特殊 | あく | 0 (後攻時) | (なし) |

通常の威力ベース計算 (`base_power → effective_power → 16-roll`) は **走らない**。
受けたダメージ × 倍率の固定計算 + 反射技自身のタイプ無効判定のみ適用される。
急所・乱数は仕様上なしだが、CLI 出力では Step1 の 16 段乱数に倍率を乗算した
配列を `damages[]` に返すので、相手側の乱数幅を継承した結果になる。

**CLI 例**:

```bash
# 必須フラグ (両方欠損なら反射技指定はエラー、非反射技に --incoming-* 指定もエラー)
bin/pkdx damage <reflect_user> <reflected_target> <反射技> \
  --incoming-attacker <reflected_target> \
  --incoming-move <相手の技> \
  --format json

# Incoming 側の補正フラグ群 (全て任意、外側 --atk-* と対称)
#   --incoming-atk-ability    特性 (もうか / すなのちから / いかく ...)
#   --incoming-atk-item       持ち物 (こだわりハチマキ / いのちのたま / とつげきチョッキ ...)
#   --incoming-atk-nature     性格 (いじっぱり / ようき / ひかえめ ...)
#   --incoming-atk-rank       攻撃ランク段 (-6..+6)
#   --incoming-atk-stat       攻撃stat実数値 override
#   --incoming-atk-status     状態異常 (burn 等)
#   --incoming-atk-rank-up-count  ランク上昇累計 (アシストパワー用)
#   --incoming-atk-hp         HP 比 (やけっぱち用、例 1/2)
#   --incoming-tera-type      テラスタイプ
#   --incoming-critical       急所だった場合
```

- 反射ダメージは「相手 = `--incoming-attacker`」に与える。JSON の `defender_hp`
  は反射先の HP (`--def-hp` override 適用後)。
- JSON の `input.reflect` には `kind` / `multiplier_num,den` / incoming 側の
  全 modifier を echo する (反射技以外では完全に省略され、既存 JSON 形状と互換)。
- 反射する側の **防御コンテキスト** (外側 `--atk-ability` / `--atk-item` /
  `--atk-rank` / `--atk-status` / `--atk-nature`) は Step1 の defender 側に
  そのまま流れる。例: `ハピナス カウンター --atk-ability マルチスケイル` で
  ハピナスの HP 満タン時にマルチスケイル軽減を反映できる。

**Nash 側の制約**: `payoff/switching_game.mbt` の反射評価は「相手の物理/特殊技
の平均ダメージ × 反射倍率 × p_slow × p_hit」で行う。メタルバースト / ほうふく
は base speed 比較で「明らかに先制する場合は 0」とし、相手の優先度技に対しては
p_slow=1 で必ず反射が成立する扱い。speed rank・スカーフ等の補正は payoff 経路
では未反映 (compute_damage_variants が speed rank を伝播していないため)。CLI
の damage では incoming-* で全補正反映できる。

### ウェザーボール

- **タイプ変化**: 晴 → ほのお / 雨 → みず / 砂 → いわ / 雪 → こおり (`damage/variable_power.mbt:20-35`)
- **威力変化**: 基本 35 → 天候あれば 100
- **Skin 特性との順序**: `resolve_move_type_override` がフェアリースキン等の前段で走るため、ウェザーボールはまず天候でタイプ解決されてから Skin 判定に掛かる

### 可変威力技

すべて `damage/variable_power.mbt` 内。引数は技名で分岐。

| 技 | フラグ | 発動条件 | 威力変化 |
|----|--------|----------|----------|
| アシストパワー | `--atk-rank-up-count <n>` | `n` = 攻撃側の正ランクアップ累積段数 | `20 + 20n` (上限 860) |
| つけあがる | `--def-rank-up-count <n>` | `n` = 防御側の正ランクアップ累積段数 | `20 + 20n` |
| やけっぱち | `--atk-hp <ratio>` | 攻撃側 HP ≤ 1/2 (`num×2 ≤ den` で判定) | `base × 2` |
| からげんき | `--atk-status <cond>` | まひ / やけど / どく / もうどく (**ねむり・あくび は対象外**) | `base × 2` |
| たたりめ | `--def-status <cond>` | 相手が任意の状態異常 | `base × 2` |
| はたきおとす | `--def-item-removable` | 相手が剥がせる持ち物を持つ | `base × 3/2` (65 → 97 整数切り捨て) |

- **ランクアップ数は「現時点のランク段数」ではなく「累積」**: つけあがるの仕様上、相手が +2 状態でも「+2 を経由して 0 に戻った」なら 2。呼び出し側が累積を管理する
- **やけっぱちの HP 書式**: CLI 側でパースして `atk_hp_num` / `atk_hp_den` に分解。`1/2`, `50%`, `1/3` などが渡せる
- **からげんき の BadPoison カウンタ**: `BadPoison(n)` の `n` は無視。どくターン数に関わらず発動

```bash
# アシストパワー (A+2 を 2 stat ぶん = 計 +4 段)
pkdx damage "ミュウツー" "ハピナス" "アシストパワー" --atk-rank-up-count 4
# → 威力 = 20 + 20×4 = 100

# やけっぱち (HP ちょうど半分)
pkdx damage "パチリス" "ガブリアス" "やけっぱち" --atk-hp 1/2

# はたきおとす (持ち物剥がせる相手)
pkdx damage "サザンドラ" "ハピナス" "はたきおとす" --def-item-removable
# → 威力 65 × 3 / 2 = 97
```

---

## 3. 天候 (Weather)

### `--weather` フラグの値域

CLI は **日本語名のみ** を受け取る (`src/main/main.mbt:1266`、`src/model/weather.mbt:13-21`)。未指定または不明な文字列は `Weather::None` に落ちる。

| `--weather` 値 | enum | 備考 |
|----------------|------|------|
| 省略 / 空文字 / それ以外 | `None` | 天候なし。`is_active() == false` |
| `はれ` | `Sun` | 「ひでり」「日本晴れ」等のエイリアスは **無い** |
| `あめ` | `Rain` | 「あめふらし」等のエイリアスは **無い** |
| `すなあらし` | `Sand` | 略称 (`すな` 等) は不可 |
| `ゆき` | `Snow` | 第 9 世代以降の「ゆき」。旧「あられ」表記は受理されない |

英語値 (`sun` / `rain` / `sand` / `snow`) や旧表記 (`あられ`) は **受け付けない**。Phase 2 のユーザー入力正規化はスキル側 (SKILL.md Phase 1-2) が担当する。

### 天候が効く 3 ヶ所

1. **技ダメージ乗数** (`damage/weather_field.mbt:3-14`、`damage/engine.mbt:364-368`)
   - `はれ` × ほのお技: `6144/4096 = 1.5x`
   - `はれ` × みず技: `2048/4096 = 0.5x`
   - `あめ` × みず技: `1.5x`
   - `あめ` × ほのお技: `0.5x`
   - `すなあらし` / `ゆき` には技タイプ別の威力補正は **無い** (ステ補正のみ)
2. **防御側ステータス補正** (`damage/weather_field.mbt:18-44`、`damage/engine.mbt:229-230`)
   - `すなあらし`: 防御側が **いわタイプ** かつ **特殊技** を受けるとき SpD ×1.5
   - `ゆき`: 防御側が **こおりタイプ** かつ **物理技** を受けるとき Def ×1.5
   - rank/性格/特性/道具補正の **後** に乗る (`engine.mbt:204-230` の順序コメント参照)
   - ボディプレス時は **攻撃側自身の Def** が攻撃値になるため、攻撃側がいわ/こおりタイプなら同じロジックで `atk_stat` 側に反映される (`engine.mbt:193-200`)
3. **天候依存特性** ─ 後述 3-2 節

### 3-2. 天候依存特性

`damage/abilities.mbt` 内で `weather` enum を直接参照する分岐。`--atk-ability` / `--def-ability` を渡さない限り **発動しない**。

| 特性 | 発動条件 | 効果 | 実装 |
|------|----------|------|------|
| サンパワー | `はれ` かつ 特殊技 | 攻撃側 SpA ×1.5 | `abilities.mbt:18-23` |
| こだいかっせい | `はれ` (技分類問わず) | 攻撃側 atk_stat ×1.3 (`13/10`) | `abilities.mbt:24-29` |
| ひひいろのこどう | `はれ` かつ 物理技 | 攻撃側 Atk ×`5461/4096` ≈ 1.333x | `abilities.mbt:36-41` |
| すなのちから | `すなあらし` かつ 技タイプが `いわ` / `じめん` / `はがね` | 威力 ×1.3 (`13/10`) | `abilities.mbt:148-158` |

- **クォークチャージ** / **ハドロンエンジン** は天候ではなく **エレキフィールド** 駆動 (`abilities.mbt:30-35`, `42-47`)。`--field エレキフィールド` で発動する
- **こだいかっせい / クォークチャージ**: pkdx は「最大ステの自動選択」をしない。`atk_stat` 側にしか乗らない実装になっているので、防御側のブースト効果 (本家では防御ステが最高の場合 D/B ×1.3) は **未対応**

### 3-3. 天候発生特性は自動発動しない

ひでり / ひざしがつよい / あめふらし / すなおこし / ゆきふらし / オーロベール 等の **天候を呼ぶ特性** は `pkdx damage` 内では一切自動発動しない。`--atk-ability ひでり` 等を渡しても天候は `None` のまま計算される。

天候下で計算したい場合は **必ず `--weather` を明示的に指定** する。逆に「天候特性は持っているが交代直後で発動前」のシナリオも `--weather` を省略するだけで再現できる。

### 3-4. ウェザーボール

タイプと威力を天候で書き換える唯一の技 (`damage/variable_power.mbt:21-43`)。**Section 2 の同名項目を参照**。要点だけ再掲:

- `Weather::None` → 35 / ノーマル、`Sun` → 100 / ほのお、`Rain` → 100 / みず、`Sand` → 100 / いわ、`Snow` → 100 / こおり
- タイプ解決はフェアリースキン等の **Skin 系特性より前** に走る

### 3-5. CLI 例

```bash
# はれ下のフレアドライブ (ほのお技 1.5x)
pkdx damage "リザードン" "ハピナス" "フレアドライブ" --weather はれ

# あめ下のハイドロポンプ (みず技 1.5x) + すいすい想定の素早さは別途
pkdx damage "カイオーガ" "グラードン" "ハイドロポンプ" --weather あめ

# すなあらし下、防御側いわタイプの SpD ×1.5 (特殊技を受ける場合のみ)
pkdx damage "ゲンガー" "バンギラス" "シャドーボール" --weather すなあらし
# → バンギラスのいわタイプ補正で SpD が 1.5x される

# ゆき下、防御側こおりタイプの Def ×1.5 (物理技を受ける場合のみ)
pkdx damage "ガブリアス" "パルシェン" "じしん" --weather ゆき

# 天候依存特性は --weather と --atk-ability の両方が必要
pkdx damage "リザードン" "ハピナス" "オーバーヒート" \
  --weather はれ --atk-ability サンパワー
# → SpA ×1.5 + ほのお技ダメ ×1.5 が独立に乗る

# こだいかっせい (はれ起動)
pkdx damage "トドロクツキ" "ハピナス" "じゃれつく" \
  --weather はれ --atk-ability こだいかっせい
# → Atk ×1.3 (技分類問わず atk_stat 側にのみ乗る)

# すなのちから (すなあらし起動、いわ/じめん/はがね 技のみ)
pkdx damage "ガブリアス" "ハピナス" "じしん" \
  --weather すなあらし --atk-ability すなのちから
# → 威力 ×1.3
```

### 3-6. 未対応 / 注意

- **天候ターン数の概念は無し**: pkdx damage は単発の状態を計算するだけで、5/8 ターンの残量や「天候石」効果は扱わない
- **エアロック / ノーてんき**: 天候を打ち消す特性は **未対応**。`--weather` を渡せばそのまま乗る
- **やどりぎのタネ / どくびし** 等の field hazard、`おいかぜ` 等の side condition は damage 計算には現れない (素早さ調整は SKILL.md 側で扱う)
- **`こだいかっせい` / `クォークチャージ` の最高ステ自動判定**: 未実装。`atk_stat` 側にしか乗らないため、本家で D/B がブーストされるケースは `--def-ability` 経由でも再現できない。代替として `--def-stat` で実数値を 1.3 倍した値を渡すのが現状のワークアラウンド

---

## 4. 壁 (Reflect / Light Screen / Aurora Veil)

### 適用ペア

`damage/wall.mbt:16-23`:

| 壁 | 物理 | 特殊 |
|----|------|------|
| `Reflect` (リフレクター) | 0.5x / Double 0.667x | ─ |
| `LightScreen` (ひかりのかべ) | ─ | 0.5x / Double 0.667x |
| `AuroraVeil` (オーロラベール) | 0.5x / Double 0.667x | 0.5x / Double 0.667x |

- **シングル乗数**: `2048 / 4096 = 0.5` 厳密
- **ダブル乗数**: `2732 / 4096 ≈ 0.6670` (**0.75x ではない**)
- **ダブル時は `--double` フラグが必要** (壁の乗数判定に `is_double` を参照する)

### 貫通条件

以下のどれかを満たすと壁はスキップ (`damage/engine.mbt:391-398`):

1. `--critical` (急所)
2. `--pierce-screen` (技側の貫通フラグ ─ かわらわり / サイコファング / ブリックブレイク等)
3. 攻撃側特性が壁貫通 (`damage/wall.mbt:29-34`):
   - かたやぶり / すりぬけ / ターボブレイズ / テラボルテージ

### 適用順序

Showdown 準拠で **「特性 final → 壁 → いろめがね → 道具 final → きのみ」** の順に掛かる (`damage/engine.mbt:388-404`)。きのみ (半減実) の詳細は Section 6 を参照。「壁のあとに弱点保険で反撃」等のタイミングとは別物なので注意。

```bash
# シングル・リフレクター下 (物理技 → 0.5x)
pkdx damage "ガブリアス" "カイリュー" "じしん" --wall reflect

# ダブル・オーロラベール下 (0.667x)
pkdx damage "ウーラオス" "ハピナス" "すいりゅうれんだ" \
  --wall aurora-veil --double

# 貫通技は壁無視
pkdx damage "ローブシン" "ハピナス" "かわらわり" \
  --wall reflect --pierce-screen
```

---

## 5. 連続技 (Multi-hit)

### 技の分類 (`damage/multi_hit.mbt`)

| 分類 | 例 | hit plan |
|------|-----|----------|
| `Single` | 単発技一般 | `Single` (+ ParentalBond で 2 回に昇格可) |
| `FixedHits(2)` | にどげり / ダブルアタック / ダブルウイング / ドラゴンアロー / ツインビーム | 2 固定 |
| `FixedHits(3)` | トリプルキック / トリプルアクセル / トリプルダイブ / すいりゅうれんだ | 3 固定 |
| `Random2to5` | みだれひっかき / みだれづき / ボーンラッシュ / ロックブラスト 等 10 種 | Auto 時 **中央値 3**、Skill Link で 5 |
| `PopulationBomb` | ネズミざん | Auto 時 **幾何分布 1〜10** (各 hit 90% で次に進む)、Skill Link で 10 固定 |

### `--multi-hit` フラグ値域 (`damage/multi_hit.mbt:20-52`)

- `auto` (既定): move table を参照
- `1..5` の整数: その回数で固定 (範囲外は 1 / 5 にクランプ)
- `expected`: **pkdx damage では拒否される** (payoff レイヤ専用の期待値近似)

```bash
# Skill Link ロックブラスト (auto でも 5 固定)
pkdx damage "ドリュウズ" "ナットレイ" "ロックブラスト" \
  --atk-ability スキルリンク --multi-hit 5
# あるいは
pkdx damage "ドリュウズ" "ナットレイ" "ロックブラスト" \
  --atk-ability スキルリンク  # auto で自動的に 5 になる

# 最小ケース (乱数の下振れ想定)
pkdx damage "ニャース" "ハピナス" "みだれひっかき" --multi-hit 2
```

### 連続技と ParentalBond の相互作用

`resolve_hit_plan` は以下の優先順で評価される (`damage/multi_hit.mbt`):

1. 技が `Random2to5` **かつ** スキルリンク → `FixedHits(5)`
2. 技が `FixedHits(n)` / `Random2to5` → そのまま (ParentalBond 分岐には来ない)
3. 技が `Single` **かつ** 攻撃側が `おやこあい` → `ParentalBond`
4. それ以外 → `Single`

つまり **「連続技 × おやこあい」は連続技が勝つ**。

### JSON 出力との対応

- `hits_dealt`: 実際に命中した回数 (1 / 2 / 3 / 5 / ParentalBond で 2)
- `damages[]` / `percents[]`: 合算済みの 16 段階値 (各回分を足したもの)
- `ko` / `ko_text`: 合算ダメージから計算された確定数

### `variants[]` (hit-by-hit chance-node 出力)

P1-A (issue #90) で導入された **`variants[]` 配列**は連続技の確率分岐を hit 単位で表現する。各 variant は `probability`, `hits_count`, `hits[]` (各 hit のメタ) と派生キャッシュ (`total_damages` / `min` / `max` / `ko`) を持つ。`variants[].probability` の合計は **1.0 ± 1e-9** が保証される (chance-node soundness)。

| 技分類 | variants 数 | 確率 |
|---|---|---|
| 単発技 / `FixedHits(n)` 固定 / ParentalBond / Skill Link 経由の `FixedHits(5)` | 1 | 1.0 |
| `Random2to5` (Skill Link 無し) | 4 | 0.375 / 0.375 / 0.125 / 0.125 (hits=2/3/4/5) |
| `TripleVariant` (トリプルアクセル / トリプルキック) | 3 | 0.10 / 0.09 / 0.81 (hits=1/2/3、命中率 90% × 各回独立判定) |
| `PopulationBomb` (ネズミざん) | 10 | 幾何分布 hits=N で `0.9^(N-1) * 0.1` (N=1..9)、hits=10 で `0.9^9 ≈ 0.3874` |

各 `hits[i]` は `damage_per_roll` (この hit 単独の 16 段階) / `def_stage_after` (この hit 後の防御段階、#92 じきゅうりょくが mutate) / `contact` (`is_contact_move(name)`、#93 が参照) を持つ。`event` は将来 (#93/#97) 用の予約フィールドで現状は常に `None`。

legacy `damages` / `hits_dealt` / `min` / `max` / `ko` フィールドは **最確 variant** から派生される。確率タイの場合は **大きい hits_count** が選ばれる (`Random2to5` の 0.375 タイ → hits=3 を採用、旧 `FixedHits(3)` 中央値挙動と整合)。

```bash
# トリプルアクセルの 3 variants を観測
pkdx damage "ガラルニャース" "ハピナス" "トリプルアクセル" --format json \
  | jq '.variants[] | {hits: .hits_count, p: .probability, total_min: .min}'

# Random2to5 (みだれづき) の 4 variants
pkdx damage "ニャース" "ハピナス" "みだれづき" --format json \
  | jq '.variants[] | {hits: .hits_count, p: .probability}'

# Skill Link で variants が 1 個に縮退
pkdx damage "ドリュウズ" "ナットレイ" "ロックブラスト" \
  --atk-ability スキルリンク --format json | jq '.variants | length'  # → 1

# PopulationBomb (ネズミざん) の 10 variants
pkdx damage "イッカネズミ" "ピカチュウ" "ネズミざん" --version scarlet_violet \
  --format json | jq '.variants | length'  # → 10
```

下流フェーズ (#91 leaf 分岐 / #92 じきゅうりょく / #97 resist berry) はこの中間表現を入力に取り、`Array[(probability, state_after)]` の chance-node fanout を構築する。

---

## 6. 半減実 (Resist Berry)

防御側の持ち物 (`--def-item`) に半減実を渡すと、条件を満たした技ダメージが 0.5x (4096 ベースで `round5(dmg, 2048)`) になる (`damage/engine.mbt:520-527`)。

### 発動条件

次の **両方** を満たすときだけ掛かる:

1. **技タイプ = 実の対応タイプ** (下表)。タイプ判定は Skin 特性 / ウェザーボール解決 **後** の最終タイプで行われる
2. **抜群 (効果ばつぐん) であること**。等倍・半減・無効では発動しない。**唯一の例外がホズのみ**: ノーマル技なら相性を問わず発動する (`engine.mbt:523`)

### タイプ対応表 (全 18 種)

`damage/items.mbt:110-132` のハードコードが正で、エンジンは DB を参照しない (`get_resist_berry_type_db` は shadow test 専用)。アイテム名は下表の **日本語表記に完全一致** が必要 (英名・略記は不可)。マッピング全 18 種は `damage/resist_berry_mapping_wbtest.mbt` で pin されている。

| 半減実 | 半減タイプ | | 半減実 | 半減タイプ |
|---|---|---|---|---|
| オッカのみ | ほのお | | ウタンのみ | エスパー |
| イトケのみ | みず | | タンガのみ | むし |
| ソクノのみ | でんき | | ヨロギのみ | いわ |
| リンドのみ | くさ | | カシブのみ | ゴースト |
| ヤチェのみ | こおり | | ハバンのみ | ドラゴン |
| ヨプのみ | かくとう | | ナモのみ | あく |
| ビアーのみ | どく | | リリバのみ | はがね |
| シュカのみ | じめん | | ロゼルのみ | フェアリー |
| バコウのみ | ひこう | | ホズのみ | ノーマル (※抜群不問) |

### 適用位置・連続技との相互作用

- Section 4 の適用順序「特性 final → 壁 → いろめがね → 道具 final → きのみ」の **最後尾** で掛かる。min-1 床補正の直前 (`engine.mbt:517-531`)
- **連続技は初撃のみ半減**: 実は最初の有効ヒットで消費されるため、2 撃目以降には掛からない (初撃のみ `apply_resist_berry=true` で `compute_rolls` を呼び、以降の hit は no-berry テーブルを使う — `engine.mbt:538`, `592-604`, `654-673`)。スキルリンク 5 連でも半減されるのは 1 ヒット分だけ
- **おやこあいの 2 撃目も非適用**: 初撃で消費済み、またはタイプ不一致で発動しなかったかのどちらかなので、2 撃目で再発動することはない (`engine.mbt:584`)
- **エンジンは状態を持たない**: 「前のターンで実を消費済み」のシナリオは `--def-item` を外して再計算する (ばけのかわの `--disguise-active` と同じ運用)

### JSON 出力

半減実専用の出力フィールドは **無い**。`damages[]` / `variants[]` は半減適用後の値で返り、`input.defender.item` の echo で渡したアイテムを確認できるのみ。発動有無を機械的に確かめたい場合は `--def-item` 無しの同条件と比較する。

### CLI 例 (数値は実機検証済み)

```bash
# ハバンのみ: 抜群ドラゴン技を半減 (270-320 → 135-160、確1 → 確2)
pkdx damage ガブリアス ボーマンダ げきりん --def-item ハバンのみ --version scarlet_violet

# ホズのみ: 等倍ノーマル技でも発動する (唯一の例外。283-334 → 141-167)
pkdx damage カビゴン ハピナス のしかかり --def-item ホズのみ --version scarlet_violet

# 抜群でなければ発動しない (ハピナスにこおり技は等倍 → ヤチェのみは無効果)
pkdx damage パルシェン ハピナス つららばり --def-item ヤチェのみ --version scarlet_violet

# 連続技は初撃のみ半減 (つららばり 3 hit: 252-300 → 210-250 = 1 hit 分だけ半減)
pkdx damage パルシェン ガブリアス つららばり --def-item ヤチェのみ --version scarlet_violet

# ソクノのみ: 抜群でんき技を半減 (268-316 → 134-158)
pkdx damage ライチュウ ギャラドス 10まんボルト --def-item ソクノのみ --version scarlet_violet
```

### 未対応・注意

- **アイテム実在チェックは Champions だけ**: Champions では `--atk-item` / `--def-item` / `--incoming-atk-item` を champions.db の `items` と照合し、無い名前はエラーにする。他の version は照合せず、ハードコード一覧に一致したときだけ適用されるので、タイプミスは黙って無視される。半減が掛かったかは出力値で確認すること。レギュレーション内で実際に入手可能かは別途 DB (`items` テーブル) を確認する。Champions の `item_effect` seed は現状オッカのみだけ (`migrate/m012_champions_items.mbt:52-61`) だが、CLI のダメ計はこの DB を見ないため 18 種が一律に効く
- **payoff 層 (select / nash) は消費を状態として追跡**: `item_consumed` フラグで 1 試合 1 回の消費をモデル化し、消費後はアイテム無しでエンジンを呼ぶ (`payoff/switching_game_effects.mbt:562-650`, `payoff/damage_cache_layer.mbt:485-491`)。CLI 単発計算とは消費の扱いが異なる

---

## 7. 状態異常 (Status Condition)

### パーサ値域 (`damage/status_condition.mbt:82-93`, `model/status_condition.mbt`)

英語 / 日本語どちらでも受け付ける:

| enum | 英語 | 日本語 |
|------|------|--------|
| `Paralyze` | `paralyze` | `まひ` |
| `Burn` | `burn` | `やけど` |
| `Poison` | `poison` | `どく` |
| `BadPoison(n)` | `badpoison` | `もうどく` |
| `Sleep` | `sleep` | `ねむり` |
| `Freeze(n)` | `freeze` | `こおり` |
| `Drowsy` | `drowsy` | `あくび` |

既定値: `None` (無状態)。

### 対応技

- **からげんき** (`--atk-status`): Paralyze / Burn / Poison / BadPoison で 2x
- **たたりめ** (`--def-status`): None 以外なら何でも 2x (Sleep / Drowsy 含む)

### Champions の攻撃側特性

- `pkdx damage ザングース ハッサム つじぎり --atk-ability どくぼうそう --atk-status poison`：どく・もうどくで物理技の**威力が2倍**。最終ダメージの2倍ではない。
- `pkdx damage ヘラクロス ハッサム インファイト --atk-ability こんじょう --atk-status burn`：本人の状態異常で**攻撃が1.5倍**。やけどで半減せず、あくびの予告だけでは発動しない。

### 未実装

- `pkdx damage` は、こんじょう以外での通常のやけどによる物理ダメージ半減を自動適用しない。

---

## 8. 急所 (Critical Hit)

### ランク無視ルール (`damage/stat_resolution.mbt:143-146`)

急所時は以下 **2 マスクだけ** が立つ:

- `atk_rank_negative_mask = true` → **攻撃側の負ランクを無視**
- `def_rank_positive_mask = true` → **防御側の正ランクを無視**

**適用されるランク**:

| ランク方向 | 急所時 |
|------------|--------|
| 攻撃側 + | **効く** |
| 攻撃側 − | 無視 |
| 防御側 + | 無視 |
| 防御側 − | **効く** |

### 乗数

`1.5x` 厳密 (4096 ベースで `6144`)。`damage/engine.mbt:347` の `round5(dmg, 6144)`。

### 急所 × 壁

急所時は壁を必ず貫通 (`damage/engine.mbt:391-398` の `wall_ok` 条件に `not(input.critical)` が入っている)。

---

## 9. JSON 出力フィールド一覧

`model/calc_result.mbt` 参照。

| フィールド | 型 | 意味 |
|------------|-----|------|
| `damages` | `[Int; 16]` | 85..100 の 16 段階ダメージ (合算済み) |
| `percents` | `[Double; 16]` | `damages[i] / defender_hp × 100` |
| `min_damage` / `max_damage` | `Int` | damages の min/max |
| `min_percent` / `max_percent` | `Double` | percents の min/max |
| `ko` / `ko_text` | `String` | 確定数テキスト (`"確定1発"` / `"乱数1発(X/16)"` / `"確定2発"` ...) |
| `defender_hp` | `Int` | 防御側 HP 実数値 |
| `is_immune` | `Bool` | タイプ相性 0 / 特性無効時 `true`。**ばけのかわの場合は `false`** |
| `disguise_blocked` | `Bool` | ばけのかわ chip が `damages` に加算された時 `true` |
| `disguise_chip` | `Int` | 加算された chip 値 (`def_hp / 8`、整数床)。0 なら未加算 |
| `hits_dealt` | `Int` | 技の hit 数 (免疫時 1、Disguise 時も技の hit 数を保持、ParentalBond 時 2) |
| `input` | `Object` | ダメ計に実際に渡した入力一式の echo (`cli/format.mbt` の `damage_input_to_json`)。下記 9.1 参照 |

### 9.1 `input` フィールド

LLM が `damages` / `percents` / `ko` だけを読んで前提を取り違えるのを防ぐため、エンジンに渡した `DamageCalcInput` を echo back する。Phase 3 の条件テーブルは **必ずここから引く**。エンジンは出力したそのままで計算しているため、`input.*` と乖離した値をユーザーへ提示してはならない。

| パス | 型 | 意味 |
|------|-----|------|
| `input.attacker.name` / `defender.name` | `String` | DB から正規化された jpn 名 |
| `input.attacker.types` / `defender.types` | `String[]` | 1 or 2 要素 (フォーム判別の根拠) |
| `input.attacker.base_stats` / `defender.base_stats` | `{hp, atk, def, spa, spd, spe: Int}` | フォーム別の種族値 |
| `input.attacker.ability` / `defender.ability` | `String` | 空文字 = 指定なし |
| `input.attacker.item` / `defender.item` | `String` | 空文字 = 持ち物なし |
| `input.attacker.nature` / `defender.nature` | `String` | 空文字 = 攻撃側「特化相当 +10%」/ 防御側「無補正」のデフォルト (Section 0) |
| `input.attacker.rank` / `defender.rank` | `Int` | -6..+6 |
| `input.attacker.stat_override` / `defender.stat_override` | `Int` | `0` = 未指定 (Section 0 のデフォルト投資量で自動計算)。非 0 ならユーザー指定の rank 前実数値 |
| `input.defender.hp_override` | `Int` | `0` = 未指定 (防御側 HP は SP=0/EV=0 で自動計算)。非 0 ならユーザー指定の HP 実数値 |
| `input.attacker.status` / `defender.status` | `String` | `"none"`/`"paralyze"`/`"burn"`/`"poison"`/`"badpoison"`/`"sleep"`/`"drowsy"` |
| `input.attacker.rank_up_count` / `defender.rank_up_count` | `Int` | アシストパワー / つけあがる用 |
| `input.attacker.hp_num` / `hp_den` | `Int` | 攻撃側 HP 比 (やけっぱち)。デフォルトは `2/2` (満タン) |
| `input.defender.item_removable` | `Bool` | はたきおとす倍率 (1.5x) 判定 |
| `input.move.name` / `type` / `category` / `power` / `accuracy` | `String` / `Int` | DB から引いた技情報 |
| `input.tera_type` | `String` | 空文字 = テラスタル無し |
| `input.weather` | `String` | `"none"` / `"はれ"` / `"あめ"` / `"すなあらし"` / `"ゆき"` |
| `input.field` | `String` | `"none"` / `"エレキ"` / `"グラス"` / `"サイコ"` / `"ミスト"` |
| `input.critical` | `Bool` | 急所 |
| `input.wall` | `String` | `"none"` / `"reflect"` / `"light-screen"` / `"aurora-veil"` |
| `input.screen_pierce` | `Bool` | 壁貫通 move |
| `input.fainted_count` | `Int` | そうだいしょう / おはかまいり 用 |
| `input.is_double` | `Bool` | ダブル (spread 0.75x) |
| `input.stat_system` | `String` | `"champions"` / `"standard"` |
| `input.multi_hit_mode` | `String` | `"auto"` / `"fixed:N"` (1..5) / `"expected"` (damage CLI では発生しない) |
| `input.disguise_active` | `Bool` | ばけのかわ初撃ガード |

`status` は counter 値 (`BadPoison(n)` / `Sleep(n)` / `Drowsy(n)`) を握り潰して種別だけ返す。これはダメ計が counter に依存しない (たたりめ / からげんき判定は「ステータス異常がついているか」だけで足りる) ためで、ターン経過を追跡したい場合は payoff 層へ。

---

## 10. 未実装・注意点

### 未実装

- **イカサマ (Foul Play)**: 相手 ATK 参照の自動化は未実装。回避策として `--atk-stat <相手のATK実数値>` を渡す
- **Wonder Room**: Def/SpD 入れ替え環境は全面的に非対応 (Psyshock / Shell Side Arm で明示コメント)
- **特性由来の状態異常免疫の damage 層での自動補正**: じゅうなん等のタイプ免疫は model 層で処理されるが、みずのベール等の "特性で状態異常にならない" 類は damage 計算側では考慮しない (そもそも状態異常フラグを渡さなければ問題ない)

### 設計上の注意点

- **`--atk-stat` / `--def-stat` / `--def-hp` の override は「rank 前の実数値」**: ランク補正・特性補正・道具補正・天候補正はすべて override の後にも掛かる。イカサマ用途では相手の Atk 実数値を渡せば OK (自分のランクは無視、相手の状態異常は乗る挙動を期待する場合は別途フラグ指定)
- **`--def-item きあいのタスキ` は確定数だけに効く**: 防御側は満タンとして計算するので、単発の技は 1 発目を HP1 で耐える扱いで `ko_text` を数える (`確定1発` → `確定2発`、`乱数1発(n/16)` → 2 発の判定)。`damages[]` は変えない。連続技とおやこあいは 2 発目以降が満タンでないので変わらない
- **`--multi-hit expected` は damage では禁止**: payoff レイヤ (nash / select / meta-divergence) 専用の 19/6 期待値近似。pkdx damage で指定すると abort する
- **`resolve_hit_plan` と ParentalBond の排他性**: 連続技 × おやこあい は連続技が優先。ダブルアタック持ちメガガルーラに `--atk-ability おやこあい` を渡しても 2 回のままで、3〜4 回にはならない

---

## 11. 4096 ベースの乗数表 (参考)

Showdown 準拠の整数乗算ベース。`round5(dmg, m) = (dmg × m + 2048) / 4096` の丸め規則。

| 補正 | 値 (/4096) | 近似 |
|------|------------|------|
| STAB 通常 | 6144 | 1.5x |
| STAB テラスタル一致 | 8192 | 2.0x |
| STAB テラスタル不一致新タイプ | 6144 | 1.5x |
| 急所 | 6144 | 1.5x |
| Skin 特性 (フェアリースキン等) | 4915 | 1.2x |
| 壁 (シングル) | 2048 | 0.5x |
| 壁 (ダブル) | 2732 | ≈ 0.667x |
| テクニシャン (威力 ≤ 60) | 6144 | 1.5x |
| 半減実 (Section 6) | 2048 | 0.5x |

具体的な適用順序と丸めタイミングは `damage/engine.mbt` の `compute_rolls` を直接読むこと。
