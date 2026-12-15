///|
/// Migrations that target `pokedex.db`.
///
/// 過去に Champions マスターデータを pokedex.db に書いていた移行と、その
/// purge を担っていた cleanup migration はすべて削除済み。Champions の
/// マスターデータは champions.db 側で完結する。upstream pokedex.db には
/// Champions メガ行が残っているが、クエリ層は `version='champions'` のとき
/// champions.db を読むため無害。気になる場合は `rm pokedex/pokedex.db &&
/// ./setup.sh` で fresh な upstream に戻せる。
///
/// 番号の歴史:
///   - 001-007: pokedex.db ターゲット (現役)
///   - 008-013: champions.db ターゲット (`migrations_champions()` 側で管理)
///   - 014:   pokedex.db ターゲット (回復技 / 天候設定技用 m014_move_meta_healing)
///   - 015:   pokedex.db ターゲット (フィールド設定技用 m015_move_meta_field)
///   - 016:   pokedex.db ターゲット (てっていこうせんの誤った自己能力低下を除去 m016_move_meta_steelbeam)
///   - 017:   pokedex.db ターゲット (こおり の二次効果 move_meta 行 m017_move_meta_freeze)
///   - 018:   pokedex.db ターゲット (攻撃技の二次 やけど / まひ / どく / もうどく 行 m018_move_meta_status)
///   - 019:   pokedex.db ターゲット (攻撃技のひるみ確率 flinch_chance 列 + 行 m019_move_meta_flinch)
///   - 020:   pokedex.db ターゲット (ねこだまし の flinch_chance 100。失敗ゲートとセットで m020)
///   - 021:   pokedex.db ターゲット (はやてがえし の priority 3 と flinch_chance 100。失敗ゲートとセットで m021)
///   - 022:   pokedex.db ターゲット (こんらん確率 confusion_chance 列 + 行 m022)
///   - 023:   pokedex.db ターゲット (確率つき能力変化 chance_stats_json 列 + 行 m023)
///   - 024:   pokedex.db ターゲット (ダメージ技の確定能力変化 stat_effects_json 行 m024)
///   - 025:   pokedex.db ターゲット (変化技の確定能力変化 stat_effects_json / priority / self_ko 行 m025)
/// 007 → 014 で番号が飛んでいるのは「pokedex / champions の番号空間を
/// 共有しつつ、ファイルとしては別 DB を触る」設計を採っているため。新規
/// pokedex.db migration を追加するときは `migrations_champions()` 末尾より
/// 大きい次の番号を割り当てる。
pub fn migrations_pokedex() -> Array[Migration] {
  [
    { name: "001_mega_legendsza", run: run_001 },
    { name: "002_move_meta", run: run_002 },
    { name: "003_mega_forms", run: run_003 },
    { name: "004_move_meta_ailment", run: run_004 },
    { name: "005_move_meta_posthit", run: run_005 },
    { name: "006_form_name_aliases", run: run_006 },
    { name: "007_gender_symbol_aliases", run: run_007 },
    { name: "014_move_meta_healing", run: run_014 },
    { name: "015_move_meta_field", run: run_015 },
    { name: "016_move_meta_steelbeam", run: run_016 },
    { name: "017_move_meta_freeze", run: run_017 },
    { name: "018_move_meta_status", run: run_018 },
    { name: "019_move_meta_flinch", run: run_019 },
    { name: "020_move_meta_fake_out", run: run_020 },
    { name: "021_move_meta_upper_hand", run: run_021 },
    { name: "022_move_meta_confusion", run: run_022 },
    { name: "023_move_meta_chance_stat", run: run_023 },
    { name: "024_move_meta_damage_stat", run: run_024 },
    { name: "025_move_meta_status_stat", run: run_025 },
  ]
}

///|
/// Migrations that target `champions.db`. m008 が DDL を流し、m009〜m012 が
/// pkdx_patch 配下の中間 JSON (champout adapter 出力) を投入し、m013 が
/// form / gender 合成 alias を pokemon_name に投入する。
pub fn migrations_champions() -> Array[Migration] {
  [
    { name: "008_champions_init_schema", run: run_008 },
    { name: "009_champions_pokemon", run: run_009 },
    { name: "010_champions_moves", run: run_010 },
    { name: "011_champions_learnset", run: run_011 },
    { name: "012_champions_items", run: run_012 },
    { name: "013_champions_form_aliases", run: run_013 },
  ]
}

///|
/// Combined migration list (pokedex first, champions next) for callers
/// that need a single stream — typically tests. Each DB has its own
/// dedicated entry point (`migrations_pokedex` / `migrations_champions`)
/// because mixing them on one connection would pull tables that don't
/// belong there.
pub fn migrations() -> Array[Migration] {
  let pdx = migrations_pokedex()
  let cmp = migrations_champions()
  let combined : Array[Migration] = []
  for i = 0; i < pdx.length(); i = i + 1 {
    combined.push(pdx[i])
  }
  for i = 0; i < cmp.length(); i = i + 1 {
    combined.push(cmp[i])
  }
  combined
}
