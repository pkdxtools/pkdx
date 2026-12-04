# Project Overview

ポケモン対戦を支援する統合ツール。pkdx cliとワークフローを記述したAgent Skillによるハーネスで構成されている。

- **team-builder**: 6体構築のシングル（3体選出）/ダブル（4体選出）対戦チームビルドを対話的にガイド。取り込んだ構築を元に構築ブログの作成
- **calc**: Lv50ダメージ計算（特性・持ち物・天候・フィールド・テラスタル・急所対応、16段階乱数テーブル出力）
- **breed**: ポケモン育成シミュレーション（性格・努力値・実数値の対話的計算、.mdファイル出力）
- **nash**: 零和ナッシュ均衡ソルバー / 選出最適化（`pkdx select`） / メタ乖離分析（`pkdx meta-divergence`）。`format` が `double` または `doubles` でモデルを省略すると既定は `double_dp:1`（先発 2・控え 2、`selection_roles`）。シングル用モデルを double に、ダブル用モデルを single に渡すとエラー。ダブルは やけど・どく・もうどく・まひ・ねむり・こおり、あくび、こんらん、メロメロ、割合反動、自滅、吸収、自分への変化回復、たべのこし、メガシンカ、ひらいしんの引きつけ、設置、ひるみ、技の能力ランク変化、天候、フィールド、バインド、残り HP 比例の威力、ラスターパージ / ミストボールの 50% 能力低下、テクスチャー を扱う。天候とフィールドは起点が先発にも控えにも無い入力では判定しない。命中ランクと回避ランク・確率つきの能力変化（DB に chance が無い。ラスターパージとミストボールだけ本文の 50% を付ける）・てんのめぐみ（tokusei に無い）・よびみずの引きつけ（シャリタツの特性。本文はあるが未接続）・接触による状態異常・最大 HP 反動・わるあがきの反動・やどりぎのタネ・いたみわけ・ねがいごとなどは未対応（README のダブル行と nash スキル）。以下の回復・状態異常・いかく・ばけのかわはシングルの `switching_game`。`pkdx select` は回復技（じこさいせい等）・ドレイン技（ギガドレイン等）・やどりぎのタネ・ねむる・いたみわけ・ねがいごと・天候依存回復（つきのひかり等）を考慮する。天候設定技を撃った後に天候依存回復が強化される動的挙動や、ヘドロえき / ふみん / マジックガード等の関連特性による回復技・状態異常の干渉もモデル化される。さらに いかく（登場時に相手の攻撃ランクを下げ、ばんけん・ミラーアーマー・びびり・あまのじゃく・無効化特性との相互作用を含む）、あまのじゃく（技による能力変化の反転）、ばけのかわ（初撃無効化と最大HP/8 の剥がれダメージ）も選出評価に反映される。
- **self-update**: フォーク先でupstreamの最新変更を安全にマージ
- **blog**: 構築ブログの管理
- **battle**: 対戦中の高速応答モード（calc 事前ロード + ダメ計/メモのラベル分岐、終了時にバトルログ保存）

CLIツール `pkdx` (MoonBit native binary) が pokedex.db への全クエリ、ダメージ計算、実数値計算・逆算、および構築・育成データのマークダウン出力、ゲーム理論に基づいた選出最適化計算などを担う。

**運用モデル**: fork-based。ユーザーはリポジトリをフォークし、`box/` 配下に構築・育成データを蓄積。`self-update` スキルでupstreamに追従する。

## 求められる振る舞い

1. ユーザーから要望や質問なしに、エージェントがレスポンスに独自の解釈の結果を含めてはならない。事実（DB クエリ結果・計算結果）のみを返し、評価・推奨・相性判断などの主観的解釈はユーザーから明示的に求められた場合にのみ提供する。
    - 例（NG）: 〇〇は✕✕に有利なため相性が良い
    - 例（NG）: 〇〇なので✕✕すべきです
2. ユーザーの情報を未確認のままupstreamへ送信してはならない。必ずremoteを確認し、送信対象が合っているかユーザーへ確認すること。
3. 利用可能なポケモン、道具、技のプールを常にDBへ問い合わせ確認する。ユーザーが指定したフォーマット外の情報をフィードバックしてはならない
    例: `Champions M-C` レギュレーション選択中に、ミュウツーやノココッチを案内してしまう（M-Cフォーマット外。レジ系・ラティアス・ラティオス・ヒードラン・レジギガスは champout `55b49cd` でプール内）
    例: `Champions M-C` レギュレーション選択中に、しんかのきせきやメタルパウダーを案内してしまう（M-Cフォーマット外。こだわりハチマキ・こだわりメガネ・とつげきチョッキはプール内）
    例: DBデータからわからない場合は、ユーザーに許可をもらってから `WebSearch` を実行して最新の情報を取得する
4. ダメージ計算に関しては必ず `pkdx damage` で計算してからフィードバックする。あなたが次に間違えやすい箇所
5. タイプ相性に関しては必ず `pkdx type-chart` で計算してからフィードバックする。あなたが最も間違える箇所
6. 性別でステータス・タイプ・特性が異なるポケモン (イダイトウ / イエッサン / パフュートン / ニャオニクス 等) を扱う際は、性別を明示した名前で `pkdx query` する。受け入れ可能な表記:
    - `イダイトウ（オス）` / `イダイトウ（メス）` (DB の正準形)
    - `Basculegion (Male)` / `Basculegion (Female)` (英名)
    - 性別未指定の `イダイトウ` は M base の値 (= ♂側) を返す。これに依存して F 側の値を出してはならない
    - ユーザー入力が `イダイトウ♂` / `イダイトウ♀` (ゲーム内表記) で来た場合は `♂ → （オス）` / `♀ → （メス）` に正規化してから `pkdx query` する。`♂` / `♀` 表記は DB に登録されていない

## Setup

各種ツールを実行する前に必ず setup.sh を実行すること。これによりDBの作成、マイグレーション適用、バイナリダウンロードが冪等実行される。
setup.sh実行前ではすべてのツールが利用不可。

```bash
./setup.sh    # remote設定 + submodule初期化 + pokedex.db生成 + pkdxバイナリDL + box/ディレクトリ作成 を一括実行
```

`setup.sh` はフォーク/クローンを自動判定し、フォークの場合は upstream remote を自動設定する。

### セットアップ方法

#### A. GitHubアカウントがある場合（推奨）

1. GitHub で `pkdxtools/pkdx` をフォーク
2. `git clone https://github.com/<user>/pkdx.git && cd pkdx && ./setup.sh`
3. upstream remote は `setup.sh` が自動設定（手動不要）
4. 出力は `box/` 配下に保存。`self-update` スキルでupstreamに追従

クラウドバックアップ・PC間共有・変更履歴の保存と復元が利用可能。

#### B. GitHubアカウントがない場合

1. `git clone https://github.com/pkdxtools/pkdx.git && cd pkdx && ./setup.sh`
2. 全機能が利用可能。データは手元のPCにのみ保存される
3. あとからGitHubアカウントを作成してフォークに移行可能

`pokedex.db` と `pkdx` バイナリが存在しないとスキルは動作しない。

## Architecture

```
moon.mod              # MoonBit モジュール定義 (deps: moonbitlang/x, mizchi/markdown) — バージョンの SSoT
src/                       # MoonBit CLI ツール (native binary) のソースツリー
  main/                    # エントリポイント + SQLite C-FFI + File I/O FFI
    main.mbt, cwrap.c, sqlite3.c, io_ffi.mbt
    version.mbt             # 自動生成 (scripts/sync_version.sh → moon.mod から同期)
  db/                      # DB接続 + クエリ関数
  damage/                  # Gen9ダメージ計算エンジン (4096丸め, 16段階乱数)
  types/                   # 18x18タイプ相性テーブル (ハードコード)
  model/                   # Pokemon, Move, DamageCalcInput/Result 型
  cli/                     # サブコマンドパーサー + JSON/テーブルフォーマッタ
  writer/                  # JSON→マークダウンCST変換 (mizchi/markdown使用)
    validate.mbt            # JSONスキーマ検証
    teams.mbt               # TeamReport JSON→CST
    pokemon.mbt             # PokemonBuild JSON→CST
  payoff/                  # pkdx ドメイン変換 + nash CLI ハンドラ — Layer 2 + 3
    semantics.mbt           # TeamPayoffModel enum (SwitchingGame / ScreenedSwitchingGame)
    from_character.mbt      # monocycle (p, v) モデル (pkdx nash solve 用)
    damage_utils.mbt        # damage 共通ヘルパー (avg_damage / build_input_with_ranks)
    monte_carlo.mbt         # seeded RNG + ε-greedy helpers (team_monte_carlo から利用)
    team_monte_carlo.mbt    # team-level 3v3 MC rollout
    switching_game.mbt      # team-level extensive-form DP (+ αβ pruning)
    screened_switching_game.mbt  # MC screening → SwitchingGame refine パイプライン
    team_payoff.mbt         # 選出 (k-combination) ディスパッチ
    cli_nash.mbt, cli_select.mbt, cli_meta.mbt  # JSON/DOT ハンドラ
  migrate/                 # pkdx_patch マイグレーションランナー (2-stage, bookkeeping なし)
    runner.mbt              # トランザクション + 順次適用 (pokedex.db / champions.db 別々)
    migrations.mbt          # 登録配列 (migrations_pokedex / migrations_champions / 互換用 migrations)
    json_util.mbt           # Json アクセサ
    m001-m007               # pokedex.db ターゲット (mega_legendsza → move_meta → mega_forms → ailment → posthit → form_name_aliases → gender_symbol_aliases)
    m008-m012               # champions.db ターゲット (init_schema → pokemon → moves → learnset → items)
  champions_schema/        # champions.db のスキーマ宣言 (DDL / 型 / parse / serialize)
    ddl.mbt, types.mbt, validate.mbt, serialize.mbt
  champout_adapter/        # champout (= projectpokemon/champout submodule) → 中間 JSON アダプター
    label_index.mbt         # rom-txt/jpn の OriginalText 解決 (typename / tokusei / monsname / wazaname / itemname / zkn_form)
    resolve.mbt             # ID → 名前変換 (type の Index 9 欠番対応含む)
    pokemon_mapper.mbt      # personal.json → PokemonEntry (fo='0' は base 形態として form='' に正規化)
    move_mapper.mbt, learnset_mapper.mbt, item_mapper.mbt

bin/
  pkdx                    # Unix用ラッパースクリプト (ローカルビルド優先)
  pkdx.cmd                # Windows用ラッパー

scripts/
  sync_version.sh          # moon.mod → version.mbt バージョン同期

box/                      # ユーザーデータ出力先（フォーク先でgit管理）
  teams/                   # team-builder出力 (.md)
  pokemons/                # breed出力 (.md)
  cache/                   # skill キャッシュ (.json, gitignored / team-builder・breed が使用)

.claude/skills/
  team-builder/
    SKILL.md              # 構築スキル本体（Phase 0-8 の対話フロー定義）
    references/
      format_rules.md     # メカニクス定義（メガ/ダイマ/Z/テラスタル）
      stat_thresholds.md  # 種族値ベンチマーク・素早さティア
  calc/
    SKILL.md              # ダメージ計算スキル本体
  breed/
    SKILL.md              # 育成シミュレーションスキル本体（Phase 0-8 の対話フロー定義）
  nash/
    SKILL.md              # Nash 均衡ソルバー / pkdx select / meta-divergence
    references/
      theory.md              # 一次資料は ushironoko/nash-mbt の docs/theory.md
      exploitability.md      # 一次資料は ushironoko/nash-mbt の docs/exploitability.md
      payoff_semantics.md    # SwitchingGame / ScreenedSwitchingGame 仕様 (pkdx 固有)
  self-update/
    SKILL.md              # upstream追従スキル
  blog/
    SKILL.md              # site/配下のブログ情報を管理するスキル
  battle/
    SKILL.md              # 対戦中の高速応答モード（calc 事前ロード + ダメ計/メモのラベル分岐）

pokedex/                  # git submodule (towakey/pokedex)
  pokedex.db              # SQLiteデータベース (生成が必要、共有 upstream スキーマ)
  champions.db            # Champions 専用 DB (sibling、`pkdx migrate` が自動生成)
  er.md                   # pokedex.db の ER 図

champout/                 # git submodule (projectpokemon/champout) — Champions 入力ソース。setup.sh が init
  masterdata/             # personal.json / waza.json / waza_array.json / item.json
  rom-txt/jpn/            # OriginalText ラベル (typename / tokusei / monsname / wazaname / itemname / zkn_form_syn)

site/
  src/                    # GitHub PagesへデプロイされるAstro製のブログ
```

## Database Notes

データは **2 つの SQLite ファイル** に分かれて格納される:

- `pokedex/pokedex.db` — towakey/pokedex submodule 由来の **共有** DB。`scarlet_violet` 等のレギュレーションがここに入る
- `pokedex/champions.db` — `champions` レギュレーション専用の **sibling** DB。`pkdx migrate` が自動生成し、`open_for(path, "champions")` が pokedex.db を ATTACH して open する

### pokedex.db (共有スキーマ)

- テーブル群は `globalNo` + フォーム識別カラム（`form`, `region`, `mega_evolution`, `gigantamax`）で結合する
- 通常フォームの取得には `COALESCE(form, '') = ''` 等の条件が必要（NULL/空文字が混在）
- `local_pokedex_*` テーブルの `version` は小文字スネーク（`scarlet_violet`）
- `local_waza*` / `local_pokedex_waza*` テーブルの `version` は Mixed Case（`Scarlet_Violet`）— pkdx 内部で自動変換
- タイプ名は日本語（`ほのお`, `みず` 等）
- `globalNo` はゼロ埋め4桁（`0445`）— pkdx は入力を自動正規化

### champions.db (Champions 専用スキーマ)

- 7 テーブル: `pokemon` / `pokemon_name` / `move` / `move_name` / `learnset` / `items` / `item_effect` (+ 3 index)
- 主キー `pokemon.id` = `<globalNo:4><form:3>` の 7 桁文字列 (例: `0959000` = デカヌチャン base)
- `region` / `mega_evolution` / `gigantamax` カラム廃止 → `form` 1 カラムに統合 (空文字 = base、それ以外は表示名 e.g. `メガリザードンＸ`)
- 名前は `pokemon_name (id, language='jpn', name)` に分離 (現状 jpn のみ。別言語の追加は後続)
- `learnset (id, conditions, waza)` は champout 由来のため経路情報を持たず、conditions は全て `'基本'`

### マイグレーション

- `pkdx_patch/NNN_name/data.json` に中間 JSON、ロジックは `src/migrate/mNNN_*.mbt`
- ランナーは **2-stage**: `migrations_pokedex()` が pokedex.db に、`migrations_champions()` が champions.db に対して順次適用する。`pkdx migrate` は両方を一度に流す
- `setup.sh` Step 3.5 が `pkdx db init` で `pkdx_patch/{009..012}/data.json` を champout から再生成 → `champions.db` を rm → `pkdx migrate --repo-root` の順で実行する。毎回 fresh から再構築されるので、pokedex.db / champions.db にユーザーランタイムの書き込みは存在しない（damage cache は別ファイル `box/cache/damage_cache.sqlite`）。pokedex.db は upstream submodule 管理 — 完全に作り直したい場合は `rm pokedex/pokedex.db && ./setup.sh`
- bookkeeping は廃止済み。各 migration は冪等（DELETE → 再投入 / INSERT OR REPLACE / existence-check / ALTER TABLE は ensure_column）として実装されており、何度流しても data.json の状態へ収束する

### Champions 中間 JSON の生成

`pkdx_patch/{009_champions_pokemon, 010_champions_moves, 011_champions_learnset, 012_items}/data.json` は **commit せず** (`.gitignore`)、`setup.sh` 実行時に毎回ローカル生成する。これでフォーク間で champout 由来のデータ (~9MB) が複製されず、repo size を抑えられる。エンドユーザーも champout submodule の init とローカル生成を行うため、ネットワーク前提の運用となる。

手動で再生成したい場合 (champout を先頭に追従させた等):

```bash
git submodule update --remote champout
bin/pkdx db init --champout ./champout --out ./pkdx_patch --repo-root .
bin/pkdx migrate --repo-root .
```

## Champions SP (Stat Points) システム

**重要**: Champions (`--version champions`) では従来の EV/IV が**完全に廃止**され、SP に統一されている。従来作品の EV/IV の知識をそのまま適用してはならない。計算式: `HP = base + SP + 75`, `他 = floor((base + SP + 20) × Nature)`。各ステ最大 32、合計 66。従来の 508 EV 配分を SP で再現すると 1 ポイント余り、追加ステに振れる（SP の +1 優位）。CLI では `--ev` が SP として解釈され `--iv` は無視される。

**詳細は `.claude/skills/team-builder/references/champions_sp.md` を参照。** SP 計算式の導出、従来式との同値性証明、+1 優位の具体例、性格補正境界、HBD 最適化の差分、逆算アルゴリズムを記載。

## Version Management

バージョンは `moon.mod` の `version` フィールドが SSoT。変更時:

```bash
# 1. moon.mod の version を編集
# 2. 同期スクリプトを実行
scripts/sync_version.sh
# 3. ローカルバイナリをリビルド (必須)
bash scripts/moon_build_native.sh --release
# 4. moon.mod と version.mbt をコミット
```

Step 3 を飛ばすと、ローカルセッションの `pkdx context --json` (SessionStart hook) が
`version_drift=true` を返し続ける。バイナリに焼き込まれた `pkdx_version` と
`moon.mod` の `version` を比較して drift を検知している。
配布バイナリ (GitHub Releases) を使っているユーザーには影響しない。

### SessionStart で `version_drift_message` を見たとき

エージェントは `pkdx context --json` の結果に `version_drift_message` が含まれて
いる (= 空文字でない) 場合、ユーザーへ以下を伝える:

- ローカル pkdx バイナリと repo の version が乖離している事実
- メッセージに含まれる再ビルド手順 (通常は `./setup.sh` 再実行 or
  `bash scripts/moon_build_native.sh --release`)

drift があるとダメージ計算や migration 等の挙動と SSoT が一致しない可能性がある
ため、放置せず最初に通知する。

### `pkdx context --json` 出力スキーマ

SessionStart hook (`.claude/settings.json`) から呼ばれる 1-line JSON。
失敗時も hook を止めない設計で、すべてのフィールドは必ず存在する。

| フィールド | 型 | 内容 |
|---|---|---|
| `version` | string | 現在の `box/regulation.json` の `version` (例: `"champions"`)。未設定時 `"champions"` |
| `regulation` | string | 現在の `box/regulation.json` の `regulation` (例: `"M-C"`)。未設定時、または退役した名前 (`M-B` 等) が残っている場合は `"M-C"` (stderr に警告を出して既定へフォールバック) |
| `pkdx_version` | string | バイナリ build 時に焼き込まれた `version.mbt` の値 |
| `repo_pkdx_version` | string | `moon.mod` の `version` を実行時に読んだ値。読めない場合は `""` |
| `version_drift` | bool | `repo_pkdx_version != ""` かつ `repo_pkdx_version != pkdx_version` のとき `true`。`""` 比較は意図的に false 側 (silent) |
| `version_drift_message` | string | `version_drift=true` のときのみ再ビルド指示文。それ以外は `""` |
| `items_count` | int | champions.db 内の item 行数。読めない場合 `0` |
| `champions_pokemon_count` | int | champions.db 内の pokemon 行数。読めない場合 `0` |

`PKDX_REPO_MOON_MOD` 環境変数で `moon.mod` のパスを上書き可 (テスト用)。

## Reference documents

ドメイン理論・設計背景・数式導出など、コードからは読み取れない知識は `.claude/skills/*/references/` に置き、エージェントが質問に自力で回答できるようにする。システム全体のパス / データフロー俯瞰は `.claude/architecture.md` に Mermaid 図で整理されている。

- **`.claude/architecture.md`** — ユーザー入力 → skill → CLI → DB → 出力までの全パスを Mermaid ステートマシン / フローチャートで図示。skill の Phase 遷移、CLI dispatch、DB テーブルアクセス、payoff 内部ゲーム木、データ型の流れ。新機能を足す前にまずここを眺めて全体整合性を確認する。
- **`.claude/skills/team-builder/references/bulk_theory.md`** — 耐久指数 HBD/(B+D) の導出、H=B+D 則、greedy 勾配法アルゴリズム、11n調整との関係、HP条件の根拠。`hbd` サブコマンドや努力値配分に関する質問はここを第一参照。
- **`.claude/skills/team-builder/references/champions_sp.md`** — Champions SP システムの全仕様。EV/IV との同値性、+1 優位、性格補正境界、HBD 最適化差分、逆算アルゴリズム。Champions フォーマットのステータス計算に関する質問はここを第一参照。
- **`.claude/skills/team-builder/references/format_rules.md`** — メガ/ダイマ/Z/テラスタル等のメカニクス定義
- **`.claude/skills/team-builder/references/stat_thresholds.md`** — 種族値ベンチマーク・素早さティア
- **`.claude/skills/team-builder/references/items_abilities.md`** — 道具・特性の考察用データ
- **`.claude/skills/calc/references/special_cases.md`** — ダメージ計算の特殊パターン網羅。デフォルト実数値 (攻撃側 SP32/EV252+性格1.1・防御側 SP0/EV0 無補正の攻防非対称) / おやこあい / ばけのかわ / てんねん / Psyshock 系 / シェルアームズ / ボディプレス / せいなるつるぎ / ウェザーボール / 可変威力技 / 天候 (--weather 値域・ダメ補正・ステ補正・天候依存特性) / 壁 / 連続技 / 半減実 (タイプ対応表・抜群ゲート・初撃のみ消費) / 急所ランク無視 / JSON 出力フィールド。各項目に実装ファイル:行の根拠つき。`pkdx damage` のフラグが何をしているか迷ったらここを第一参照。
- **`.claude/skills/nash/references/theory.md`** — Layer 1 (零和 LP / Simplex / Fictitious play / MWU) は外部 repo `ushironoko/nash-mbt` (GitHub: pkdxtools/nash-mbt) に切り出し済み。pkdx 側からは shim として参照ポインタのみ残す。実装の正当性・数値安定性・退化ケースは新 repo の `docs/theory.md` を第一参照。
- **`.claude/skills/nash/references/exploitability.md`** — Layer 1 (exploitability / NashConv / KL / L1) も同様に外部 repo へ移行。pkdx 側の shim は新 repo の `docs/exploitability.md` への参照ポインタ。
- **`.claude/skills/nash/references/payoff_semantics.md`** — `TeamPayoffModel` (SwitchingGame / ScreenedSwitchingGame) の仕様・計算量・選択基準。pkdx ドメイン固有の Layer 2 のため pkdx 側に残す。選出最適化のどのモデルを使うべきか、廃止済みの pairwise 系に関する履歴もここ。
