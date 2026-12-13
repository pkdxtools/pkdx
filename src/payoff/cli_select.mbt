///|
/// Handler logic for `pkdx select` — the selection-optimisation command.
///
/// Input JSON schema (simplified team-cache shape):
/// ```
/// {
///   "team":     [<combatant>, ...],
///   "opponent": [<combatant>, ...],
///   "format":   "single" | "singles" | "double" | "doubles",
///   "stat_system": "champions" | "standard",  // default: "champions"
///   "team_payoff_model": "switching_game" | "screened_switching_game:..."
///     | "double_turn" | "double_rollout:<trials>:<seed>:<turn_limit>"
///     | "double_dp:<turn_limit>",
///   // omitted: single -> switching_game (auto-screened when turn_limit >= 4)
///   //          double -> double_dp:<DOUBLE_DEFAULT_DP_TURN_LIMIT>
///   "my_fresh": true | false,    // optional. 省略 = 未追跡 (ねこだまし / であいがしら は従来どおり)
///   "opp_fresh": true | false    // optional. バトル開始のリードで撃つときは true
/// }
///
/// <combatant> = {
///   "name":    String,
///   "type1":   String, "type2": String,
///   "hp":      Int, "atk":  Int, "def": Int,
///   "spa":     Int, "spd":  Int, "spe": Int,
///   "ability": String, "item": String, "tera": String,
///   "mega_form": {"atk":Int, "def":Int, "spa":Int, "spd":Int, "spe":Int,
///                 "type1":String, "type2":String, "ability":String,
///                 "name_ja":String}?,  // optional; present if mega-capable
///   "ivs": {"h":Int, "a":Int, "b":Int, "c":Int, "d":Int, "s":Int}?,
///   "moves":   [{"name":..., "type":..., "category":"物理"|"特殊"|"変化",
///                "power":Int, "priority":Int?, "stat_effects":[[Int,Int], ...]?,
///                "status_effect":{"kind":String, "chance":Int}?,
///                "flinch_chance":Int?,
///                "recoil_num":Int?, "recoil_den":Int?, "self_ko":Bool?,
///                "recharge":Bool?, "heal_kind":String?, "heal_num":Int?,
///                "heal_den":Int?, "heal_sunny_num":Int?, "heal_sunny_den":Int?,
///                "heal_harsh_num":Int?, "heal_harsh_den":Int?,
///                "weather_set":String?, "field_set":String?}, ...]
///   // status_effect: kind は まひ/やけど/どく/もうどく/ねむり/こおり/あくび (和名)、
///   //   chance 省略 100、キー省略 = 状態異常なし。`pkdx moves` の出力はこの形。
///   // flinch_chance: ひるみ率 (%)、省略 0。
///   // recoil_num / recoil_den: 反動 (与ダメ × num / den)、省略 0 / 1。
///   // self_ko / recharge: じばく系 / 反動ターン、省略 false。
///   // heal_kind: fixed / weather / drain / rest / leech_seed / pain_split / wish、省略 = 回復なし。
///   //   heal_num / heal_den は fixed / drain / weather の既定分数、weather は
///   //   heal_sunny_* (晴れ) と heal_harsh_* (雨・雪・砂)、省略 0 / 1。
///   // weather_set: sun / rain / sand / snow、field_set: electric / grassy / misty / psychic、
///   //   省略 = 設定なし。
///   // 上の 014–016 系キーは `pkdx moves` の出力と同じ形 (DB の値をそのまま流す)。
///   // 名前だけで決まる効果 (崩れ技 / てっていこうせんの反動 / 技の分類) はキー不要 (name で判定)。
/// }
/// ```
///
/// Output JSON schema:
/// ```
/// {
///   "format": String,
///   "value":  Double,
///   "exploitability": Double,
///   "selections":      [[Int, Int, Int], ...],   // [lead, b1, b2]
///   "selection_names": [[String, String, String], ...],
///   "opp_selections":  [[Int, Int, Int], ...],
///   "opp_selection_names": [[String, String, String], ...],
///   "row_strategy":    [Double, ...],
///   "col_strategy":    [Double, ...]
/// }
/// ```
///
/// Each selection is an ordered tuple `[lead, b1, b2]` where index 0 is the
/// 先頭 (lead) Pokémon and the remaining slots are the bench (sorted
/// ascending). For singles this enumerates `6 × C(5, 2) = 60` selections per
/// side; for doubles the model is currently unsupported (Single only).

///|
/// CLI JSON 経由で `Move.healing` を直接指定する path。
///
/// `m014` 由来の DB カラム名 (`heal_kind` / `heal_num` / `heal_den` /
/// `heal_sunny_num` / `heal_sunny_den` / `heal_harsh_num` / `heal_harsh_den`)
/// と同名のフィールドを optional で受ける。`heal_kind` が無ければ `None` で、
/// 既存テスト fixture (回復技を持たない move JSON) は無改変で通る。
///
/// 主な用途: E2E golden test で DB 接続なしに回復技持ち team を組み立てる。
/// 通常運用では `pkdx query` 経由で DB から読まれた値が input JSON に乗るため
/// この path も DB と同じセマンティクスを保つ必要がある — そのため
/// `@db.parse_healing` を共有する。
///
/// `heal_kind` が present かつ未知の値 (typo / legacy 名) のとき
/// `@db.parse_healing` は `None` を返すが、ここで黙って回復技を無効化すると
/// payoff 行列が静かに変質し、利用者は回復技を入れたつもりで非回復として
/// 計算された結果を受け取ってしまう。select の数値は行列に直接効くので、
/// `parse_nature_field` と同様に検出可能な入力エラーは raise して気付かせる。
fn parse_healing_json(
  m : Map[String, Json],
  ctx : String,
) -> @model.HealingEffect? raise NashCliError {
  let kind = match m.get("heal_kind") {
    None => ""
    Some(String(s)) => s
    Some(_) => raise InvalidJson(ctx + ".heal_kind must be a string")
  }
  if kind == "" {
    return None
  }
  let n = match m.get("heal_num") {
    Some(Number(x, ..)) => x.to_int()
    _ => 0
  }
  let d = match m.get("heal_den") {
    Some(Number(x, ..)) => x.to_int()
    _ => 1
  }
  let sn = match m.get("heal_sunny_num") {
    Some(Number(x, ..)) => x.to_int()
    _ => 0
  }
  let sd = match m.get("heal_sunny_den") {
    Some(Number(x, ..)) => x.to_int()
    _ => 1
  }
  let hn = match m.get("heal_harsh_num") {
    Some(Number(x, ..)) => x.to_int()
    _ => 0
  }
  let hd = match m.get("heal_harsh_den") {
    Some(Number(x, ..)) => x.to_int()
    _ => 1
  }
  // `kind` は空文字を上で早期 return 済みなので、ここで `None` が返るのは
  // `@db.parse_healing` が受理しない未知の heal_kind に限られる。
  match @db.parse_healing(kind, n, d, sn, sd, hn, hd) {
    Some(h) => Some(h)
    None =>
      raise InvalidJson(
        ctx +
        ".heal_kind: unknown healing kind \"" +
        kind +
        "\" (expected one of fixed / weather / drain / rest / leech_seed / pain_split / wish)",
      )
  }
}

///|
fn parse_move_json(j : Json, ctx : String) -> @model.Move raise NashCliError {
  match j {
    Object(m) => {
      let name = match m.get("name") {
        Some(x) => json_string(x, ctx + ".name")
        None => raise MissingField(ctx + ".name")
      }
      let type_ = match m.get("type") {
        Some(x) => json_string(x, ctx + ".type")
        None => ""
      }
      let category = match m.get("category") {
        Some(String(s)) => @model.category_from_jp(s)
        _ => @model.Physical
      }
      let power = match m.get("power") {
        Some(Number(n, ..)) => n.to_int()
        _ => 0
      }
      let priority = match m.get("priority") {
        Some(Number(n, ..)) => n.to_int()
        _ => 0
      }
      let stat_effects = match m.get("stat_effects") {
        Some(Array(arr)) => parse_stat_effects_array(arr)
        _ => []
      }
      let accuracy = match m.get("accuracy") {
        Some(Number(n, ..)) => n.to_int()
        _ => 100
      }
      let status_effect = match m.get("status_effect") {
        Some(Object(se)) => parse_status_effect_object(se)
        _ => None
      }
      // ひるみ確率 (%)。省略は 0 (ひるみなし)。DB 経路は move_meta.flinch_chance (m019)。
      let flinch_chance = parse_int_field_or(m, "flinch_chance", 0)
      // こんらん確率 (%)。省略は 0。DB 経路は move_meta.confusion_chance (m022)。
      let confusion_chance = parse_int_field_or(m, "confusion_chance", 0)
      let recoil_num = match m.get("recoil_num") {
        Some(Number(n, ..)) => n.to_int()
        _ => 0
      }
      let recoil_den = match m.get("recoil_den") {
        Some(Number(n, ..)) => {
          let v = n.to_int()
          // Guard against zero denominator upstream; treat as no-recoil.
          if v <= 0 {
            1
          } else {
            v
          }
        }
        _ => 1
      }
      let self_ko = match m.get("self_ko") {
        Some(True) => true
        _ => false
      }
      let recharge = match m.get("recharge") {
        Some(True) => true
        _ => false
      }
      // healing / weather_set / field_set: 通常運用では DB 経路で m014 / m015
      // 由来の値が乗る。golden / E2E test では DB 接続なしで CLI JSON 経由で
      // move を組み立てたいため optional 受け。値域とパーサは @db.parse_healing
      // / parse_weather_set / parse_field_set と同一 (整合性を確保するため共有)。
      //
      // heal_kind と同じく、weather_set / field_set も present かつ未知の値は
      // payoff 行列を黙って変質させるため、parse_healing_json と同じ fail-fast
      // policy で raise する (PR #143 AI Rally suggestion)。
      let healing = parse_healing_json(m, ctx)
      let weather_set = match m.get("weather_set") {
        Some(String(s)) =>
          if s == "" {
            None
          } else {
            match @db.parse_weather_set(s) {
              Some(_) as ok => ok
              None =>
                raise InvalidJson(
                  ctx +
                  ".weather_set: unknown weather \"" +
                  s +
                  "\" (expected one of sun / rain / sand / snow)",
                )
            }
          }
        Some(_) => raise InvalidJson(ctx + ".weather_set must be a string")
        None => None
      }
      let field_set = match m.get("field_set") {
        Some(String(s)) =>
          if s == "" {
            None
          } else {
            match @db.parse_field_set(s) {
              Some(_) as ok => ok
              None =>
                raise InvalidJson(
                  ctx +
                  ".field_set: unknown field \"" +
                  s +
                  "\" (expected one of electric / grassy / misty / psychic)",
                )
            }
          }
        Some(_) => raise InvalidJson(ctx + ".field_set must be a string")
        None => None
      }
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
        flinch_chance,
        confusion_chance,
      }
    }
    _ => raise InvalidJson(ctx + " must be an object")
  }
}

///|
/// Parse `{"kind": "まひ" | "やけど" | ...,"chance": 100}` into a
/// `(StatusKind, Int)` tuple. Missing or unknown kind yields `None`; a
/// missing `chance` defaults to 100.
fn parse_status_effect_object(
  m : Map[String, Json],
) -> (@model.StatusKind, Int)? {
  let kind = match m.get("kind") {
    Some(String(s)) => @model.status_kind_from_jp(s)
    _ => None
  }
  match kind {
    None => None
    Some(k) => {
      let chance = match m.get("chance") {
        Some(Number(n, ..)) => n.to_int()
        _ => 100
      }
      Some((k, chance))
    }
  }
}

///|
/// Parse a JSON array of stat-effect entries. Accepts two shapes so existing
/// `pkdx moves` output keeps working while the new 3-element form flows
/// through:
///
/// - 2-element `[stat, delta]` — legacy; `target` defaults to `0` (self)
/// - 3-element `[stat, delta, target]` — `target` 0=self, 1=opp
///
/// Non-conforming entries (wrong arity, non-numeric members) are silently
/// skipped; a malformed JSON that still parsed as an Array yields an empty
/// effect list rather than raising.
fn parse_stat_effects_array(arr : Array[Json]) -> Array[@model.StatEffect] {
  let out : Array[@model.StatEffect] = []
  for item in arr {
    match item {
      Array(triple) => {
        let len = triple.length()
        if len == 2 || len == 3 {
          let a = match triple[0] {
            Number(n, ..) => Some(n.to_int())
            _ => None
          }
          let b = match triple[1] {
            Number(n, ..) => Some(n.to_int())
            _ => None
          }
          let t = if len == 3 {
            match triple[2] {
              Number(n, ..) => n.to_int()
              _ => 0
            }
          } else {
            0
          }
          match (a, b) {
            (Some(ai), Some(bi)) =>
              out.push(@model.StatEffect::{ stat: ai, delta: bi, target: t })
            _ => ()
          }
        }
      }
      _ => ()
    }
  }
  out
}

///|
fn parse_int_field(
  m : Map[String, Json],
  key : String,
  ctx : String,
) -> Int raise NashCliError {
  match m.get(key) {
    Some(Number(n, ..)) => n.to_int()
    Some(_) => raise InvalidJson(ctx + "." + key + " must be a number")
    None => raise MissingField(ctx + "." + key)
  }
}

///|
fn parse_str_field(m : Map[String, Json], key : String) -> String {
  match m.get(key) {
    Some(String(s)) => s
    _ => ""
  }
}

///|
/// トップレベルの optional bool。省略は `None` (未指定)。bool 以外は不正。
/// ねこだまし と であいがしら の `my_fresh` / `opp_fresh` に使う。select は DB から埋めない。
fn parse_optional_bool(
  m : Map[String, Json],
  key : String,
) -> Bool? raise NashCliError {
  match m.get(key) {
    None => None
    Some(True) => Some(true)
    Some(False) => Some(false)
    Some(_) => raise InvalidJson(key + " must be a boolean")
  }
}

///|
fn parse_int_field_or(
  m : Map[String, Json],
  key : String,
  default : Int,
) -> Int {
  match m.get(key) {
    Some(Number(n, ..)) => n.to_int()
    _ => default
  }
}

///|
fn parse_types_field(m : Map[String, Json]) -> (String, String) {
  match m.get("types") {
    Some(Array(arr)) => {
      let t1 = match arr.get(0) {
        Some(String(s)) => s
        _ => ""
      }
      let t2 = match arr.get(1) {
        Some(String(s)) => s
        _ => ""
      }
      (t1, t2)
    }
    _ => (parse_str_field(m, "type1"), parse_str_field(m, "type2"))
  }
}

///|
fn parse_stats_fields(
  m : Map[String, Json],
  ctx : String,
) -> (Int, Int, Int, Int, Int, Int) raise NashCliError {
  match m.get("base_stats") {
    Some(Object(bs)) =>
      (
        parse_int_field_or(bs, "h", 0),
        parse_int_field_or(bs, "a", 0),
        parse_int_field_or(bs, "b", 0),
        parse_int_field_or(bs, "c", 0),
        parse_int_field_or(bs, "d", 0),
        parse_int_field_or(bs, "s", 0),
      )
    _ =>
      match m.get("hp") {
        Some(_) =>
          (
            parse_int_field(m, "hp", ctx),
            parse_int_field(m, "atk", ctx),
            parse_int_field(m, "def", ctx),
            parse_int_field(m, "spa", ctx),
            parse_int_field(m, "spd", ctx),
            parse_int_field(m, "spe", ctx),
          )
        None =>
          raise MissingField(
            ctx + ": either 'hp/atk/def/spa/spd/spe' or 'base_stats' required",
          )
      }
  }
}

///|
fn parse_combatant_json(
  j : Json,
  ctx : String,
  stat_system? : @model.StatSystem = @model.Champions,
) -> Combatant raise NashCliError {
  match j {
    Object(m) => {
      let name = match m.get("name") {
        Some(String(s)) => s
        _ => raise MissingField(ctx + ".name")
      }
      let (type1, type2) = parse_types_field(m)
      let (hp, atk, def_, spa, spd, spe) = parse_stats_fields(m, ctx)
      let poke : @model.Pokemon = {
        global_no: "0000",
        name_ja: name,
        name_en: name,
        type1,
        type2,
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
      let moves : Array[@model.Move] = match m.get("moves") {
        Some(Array(arr)) => {
          let out = Array::make(arr.length(), @model.Move::{
            name: "",
            type_: "",
            category: @model.Physical,
            power: 0,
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
          })
          for i in 0..<arr.length() {
            out[i] = parse_move_json(
              arr[i],
              ctx + ".moves[" + i.to_string() + "]",
            )
          }
          out
        }
        _ => raise MissingField(ctx + ".moves")
      }
      let mega_form = match m.get("mega_form") {
        Some(mj) => Some(parse_mega_form_json(mj, ctx + ".mega_form"))
        None => None
      }
      let nature = parse_nature_field(m, ctx)
      let stat_points = parse_stat_points_field(m)
      let actual_stats = parse_actual_stats_field(m)
      let ivs = parse_ivs_field(m)
      let gender = parse_gender_field(m, ctx)
      {
        pokemon: poke,
        moves,
        ability: parse_str_field(m, "ability"),
        item: parse_str_field(m, "item"),
        tera_type: parse_str_field(m, "tera"),
        stat_system,
        mega_form,
        nature,
        stat_points,
        actual_stats,
        ivs,
        gender,
      }
    }
    _ => raise InvalidJson(ctx + " must be an object")
  }
}

///|
/// `nature` (日本語名) を `@model.Nature` へ解決する。
///
/// 振る舞い:
///   - キー欠損 / 明示 `null` / 空文字 → `None` (engine 既定にフォールバック)。
///   - 既知の性格名 → `Some(nature)`。
///   - 未知の文字列 / 文字列以外 → `InvalidJson` を raise。
///
/// 未知文字列を `None` に丸めてしまうと、damage engine の "攻撃側 None = +10% 補正"
/// 既定により、typo (例: `"ようき "` の末尾空白) の入力が黙って攻撃を底上げする。
/// select の数値は payoff 行列に直接効くので、検出可能な入力エラーは
/// 失敗させてユーザに気付かせる方針。
fn parse_nature_field(
  m : Map[String, Json],
  ctx : String,
) -> @model.Nature? raise NashCliError {
  match m.get("nature") {
    None => None
    Some(Null) => None
    Some(String(s)) => {
      if s.length() == 0 {
        return None
      }
      match @model.nature_from_ja(s) {
        Some(n) => Some(n)
        None =>
          raise InvalidJson(
            ctx +
            ".nature: unknown nature name " +
            s +
            " (expected a Japanese nature name like 'ようき' / 'ひかえめ')",
          )
      }
    }
    Some(_) => raise InvalidJson(ctx + ".nature must be a string")
  }
}

///|
fn parse_short_key_stats(
  m : Map[String, Json],
  field_name : String,
) -> Array[Int]? {
  match m.get(field_name) {
    Some(Object(st)) => {
      let keys = ["h", "a", "b", "c", "d", "s"]
      let out : Array[Int] = Array::make(6, 0)
      for i in 0..<6 {
        match st.get(keys[i]) {
          Some(Number(n, ..)) => out[i] = n.to_int()
          _ => return None
        }
      }
      Some(out)
    }
    _ => None
  }
}

///|
/// `stat_points`: `{h,a,b,c,d,s}` 形式の 6 要素 SP (Champions) / EV (Standard)。
/// post-mega 実数値の再計算に使う「振り」そのもので、`actual_stats` と違い
/// engine override には直接渡らない。スキーマ的には `actual_stats` と同じ
/// short key 形式のみ受け付ける。欠損・部分欠損は `None` (= 再計算不可、
/// post-mega は engine 既定投資にフォールバック)。
fn parse_stat_points_field(m : Map[String, Json]) -> Array[Int]? {
  parse_short_key_stats(m, "stat_points")
}

///|
/// `actual_stats`: `{h,a,b,c,d,s}` の 6 要素を HP/Atk/Def/SpA/SpD/Spe 順の
/// 配列として返す。team-builder の cache スキーマと揃えた short key 形式のみ
/// 受け付ける (long key は breed 側の pokemon_schema 専用)。欠損・部分欠損は
/// `None` にフォールバックする (厳密にして skill 側のバグを隠したくないが、
/// 既存の base_stats だけで動いていたケースの後方互換を取るため optional)。
fn parse_actual_stats_field(m : Map[String, Json]) -> Array[Int]? {
  parse_short_key_stats(m, "actual_stats")
}

///|
/// `ivs`: `{h,a,b,c,d,s}` 形式の 6 要素 IV (Standard format 専用)。
/// post-mega 実数値の再計算で使う「個体値」そのもの。Champions は IV 廃止
/// のため読み込んでも damage/stat 計算では無視される (schema 側でも Standard
/// 構築のみに emit する運用)。キー欠損・部分欠損は `None` フォールバックで、
/// recompute_actual_stats_for_mega 側で 31 揃い (完璧個体) を仮定する。
fn parse_ivs_field(m : Map[String, Json]) -> Array[Int]? {
  parse_short_key_stats(m, "ivs")
}

///|
/// Parse the optional `mega_form` object attached to a combatant JSON. Fields
/// mirror `@model.MegaForm`: post-mega atk/def/spa/spd/spe + type1/type2 +
/// ability. `hp` is intentionally not carried because mega evolution does not
/// change HP (max or current).
fn parse_mega_form_json(
  j : Json,
  ctx : String,
) -> @model.MegaForm raise NashCliError {
  match j {
    Object(m) => {
      let atk = parse_int_field(m, "atk", ctx)
      let def_ = parse_int_field(m, "def", ctx)
      let spa = parse_int_field(m, "spa", ctx)
      let spd = parse_int_field(m, "spd", ctx)
      let spe = parse_int_field(m, "spe", ctx)
      let type1 = parse_str_field(m, "type1")
      let type2 = parse_str_field(m, "type2")
      let ability = parse_str_field(m, "ability")
      let name_ja = parse_str_field(m, "name_ja")
      { atk, def_, spa, spd, spe, type1, type2, ability, name_ja }
    }
    _ => raise InvalidJson(ctx + " must be an object")
  }
}

///|
pub fn parse_team_array(
  j : Json,
  ctx : String,
  stat_system? : @model.StatSystem = @model.Champions,
) -> Array[Combatant] raise NashCliError {
  match j {
    Array(arr) => {
      let out = Array::make(arr.length(), mk_empty_combatant())
      for i in 0..<arr.length() {
        out[i] = parse_combatant_json(
          arr[i],
          ctx + "[" + i.to_string() + "]",
          stat_system~,
        )
      }
      out
    }
    _ => raise InvalidJson(ctx + " must be an array")
  }
}

///|
fn mk_empty_combatant() -> Combatant {
  {
    pokemon: {
      global_no: "0000",
      name_ja: "",
      name_en: "",
      type1: "",
      type2: "",
      hp: 0,
      atk: 0,
      def_: 0,
      spa: 0,
      spd: 0,
      spe: 0,
      bst: 0,
      ability1: "",
      ability2: "",
      dream_ability: "",
      weight: 0.0,
      forms: [],
    },
    moves: [],
    ability: "",
    item: "",
    tera_type: "",
    stat_system: @model.Champions,
    mega_form: None,
    nature: None,
    stat_points: None,
    actual_stats: None,
    ivs: None,
    gender: Gender::Unknown,
  }
}

///|
/// `gender`: `"オス"` / `"メス"` / `"不明"`。欠損は `Unknown` で、
/// 名前の固定性別 (`resolve_gender`) に任せる。未知の文字列は失敗させる。
fn parse_gender_field(
  m : Map[String, Json],
  ctx : String,
) -> Gender raise NashCliError {
  match m.get("gender") {
    None | Some(Null) => Gender::Unknown
    Some(String("")) | Some(String("不明")) => Gender::Unknown
    Some(String("オス")) => Gender::Male
    Some(String("メス")) => Gender::Female
    Some(String(s)) =>
      raise InvalidJson(
        ctx + ".gender: unknown gender " + s + " (expected オス / メス / 不明)",
      )
    Some(_) => raise InvalidJson(ctx + ".gender must be a string")
  }
}

///|
fn parse_format(s : String) -> BattleFormat raise NashCliError {
  match s {
    "single" | "singles" => Single
    "double" | "doubles" => Double
    _ =>
      raise InvalidJson(
        "format must be 'single', 'singles', 'double', or 'doubles'",
      )
  }
}

///|
/// `team_payoff_model` を省略したときのモデル。single は従来の
/// `SwitchingGame(DP_TURN_LIMIT)`。double は `double_dp:1`
/// （`DOUBLE_DEFAULT_DP_TURN_LIMIT`）。
fn default_team_payoff_model(format : BattleFormat) -> TeamPayoffModel {
  match format {
    Single => SwitchingGame(DP_TURN_LIMIT)
    Double => DoubleTurnGame(Exact(DOUBLE_DEFAULT_DP_TURN_LIMIT))
  }
}

///|
/// Parse the optional top-level `"nash_solver_config"` object. Both `tol` and
/// `iterations` are individually optional; missing fields fall back to
/// `NashSolverConfig::default()`. Validates that `tol > 0` and `iterations > 0`
/// because both feed into the iterative fallback chain.
fn parse_nash_solver_config(j : Json?) -> NashSolverConfig raise NashCliError {
  let default = NashSolverConfig::default()
  match j {
    None => default
    Some(Object(m)) => {
      let tol = match m.get("tol") {
        None => default.tol
        Some(Number(n, ..)) => n
        Some(_) => raise InvalidJson("nash_solver_config.tol must be a number")
      }
      let iterations = match m.get("iterations") {
        None => default.iterations
        Some(Number(n, ..)) => {
          let i = n.to_int()
          // Reject fractional values (1.5 等) explicitly: to_int() は黙って
          // 切り捨てるため、config の打ち間違いが要求より低い反復回数で
          // fallback chain を走らせてしまう
          if i.to_double() != n {
            raise InvalidJson(
              "nash_solver_config.iterations must be a positive integer",
            )
          }
          i
        }
        Some(_) =>
          raise InvalidJson(
            "nash_solver_config.iterations must be a positive integer",
          )
      }
      if tol <= 0.0 {
        raise InvalidJson("nash_solver_config.tol must be > 0")
      }
      if iterations <= 0 {
        raise InvalidJson("nash_solver_config.iterations must be > 0")
      }
      { tol, iterations }
    }
    Some(_) => raise InvalidJson("nash_solver_config must be an object")
  }
}

///|
/// Parse `team_payoff_model` string:
/// - `"switching_game"` → `SwitchingGame` (turn_limit = `DP_TURN_LIMIT`)
/// - `"screened_switching_game:<trials>:<seed>:<keep_top>"` → `ScreenedSwitchingGame`
///   (MC turn_limit = `MC_TURN_LIMIT`, refine turn_limit = `DP_TURN_LIMIT`)
fn parse_team_payoff_model(s : String) -> TeamPayoffModel raise NashCliError {
  if s == "switching_game" {
    return SwitchingGame(DP_TURN_LIMIT)
  }
  match s.strip_prefix("switching_game:") {
    Some(rest) => {
      let turn_limit = @string.parse_int(rest.to_owned()) catch {
        _ =>
          raise InvalidJson(
            "switching_game turn_limit must be a positive integer",
          )
      }
      if turn_limit <= 0 {
        raise InvalidJson(
          "switching_game turn_limit must be a positive integer",
        )
      }
      return SwitchingGame(turn_limit)
    }
    None => ()
  }
  if s == "double_turn" {
    return DoubleTurnGame(AllTargets)
  }
  match s.strip_prefix("double_rollout:") {
    Some(rest) => return parse_double_rollout_spec(rest.to_owned())
    None => ()
  }
  match s.strip_prefix("double_dp:") {
    Some(rest) => return parse_double_dp_spec(rest.to_owned())
    None => ()
  }
  match s.strip_prefix("screened_switching_game:") {
    Some(rest) => parse_screened_spec(rest.to_owned())
    None =>
      raise InvalidJson(
        "team_payoff_model must be 'switching_game', 'double_turn', 'double_rollout:<trials>:<seed>:<turn_limit>', 'double_dp:<turn_limit>', or 'screened_switching_game:<trials>:<seed>:<keep_top>'",
      )
  }
}

///|
/// `"<trials>:<seed>:<turn_limit>"` を `DoubleTurnGame(Rollout(...))` にする。
/// `trials` と `turn_limit` は正。seed は UInt64。
fn parse_double_rollout_spec(rest : String) -> TeamPayoffModel raise NashCliError {
  let (trials_str, after_trials) = match rest.split_once(":") {
    Some((a, b)) => (a.to_owned(), b.to_owned())
    None =>
      raise InvalidJson(
        "double_rollout must be 'double_rollout:<trials>:<seed>:<turn_limit>'",
      )
  }
  let (seed_str, turn_str) = match after_trials.split_once(":") {
    Some((a, b)) => (a.to_owned(), b.to_owned())
    None =>
      raise InvalidJson(
        "double_rollout must be 'double_rollout:<trials>:<seed>:<turn_limit>'",
      )
  }
  let trials = @string.parse_int(trials_str) catch {
    _ => raise InvalidJson("double_rollout trials must be a positive integer")
  }
  if trials <= 0 {
    raise InvalidJson("double_rollout trials must be a positive integer")
  }
  let seed = @string.parse_uint64(seed_str) catch {
    _ => raise InvalidJson("double_rollout seed must be a UInt64 literal")
  }
  let turn_limit = @string.parse_int(turn_str) catch {
    _ =>
      raise InvalidJson("double_rollout turn_limit must be a positive integer")
  }
  if turn_limit <= 0 {
    raise InvalidJson("double_rollout turn_limit must be a positive integer")
  }
  DoubleTurnGame(Rollout(trials, seed, turn_limit))
}

///|
/// `"<turn_limit>"` を `DoubleTurnGame(Exact(...))` にする。正の整数だけ。
fn parse_double_dp_spec(rest : String) -> TeamPayoffModel raise NashCliError {
  let turn_limit = @string.parse_int(rest) catch {
    _ => raise InvalidJson("double_dp turn_limit must be a positive integer")
  }
  if turn_limit <= 0 {
    raise InvalidJson("double_dp turn_limit must be a positive integer")
  }
  DoubleTurnGame(Exact(turn_limit))
}

///|
/// Parse `"<trials>:<seed>:<keep_top>"` or `"<trials>:<seed>:<keep_top>:<turn_limit>"`
/// into a `ScreenedSwitchingGame` variant. When `turn_limit` is omitted,
/// `DP_TURN_LIMIT` is used. Enforces `trials > 0` and `0 < keep_top <= 1`.
fn parse_screened_spec(rest : String) -> TeamPayoffModel raise NashCliError {
  let (trials_str, after_trials) = match rest.split_once(":") {
    Some((a, b)) => (a.to_owned(), b.to_owned())
    None =>
      raise InvalidJson(
        "screened_switching_game must be 'screened_switching_game:<trials>:<seed>:<keep_top>'",
      )
  }
  let (seed_str, keep_top_and_maybe_tl) = match
    after_trials.view().split_once(":") {
    Some((a, b)) => (a.to_owned(), b.to_owned())
    None =>
      raise InvalidJson(
        "screened_switching_game must be 'screened_switching_game:<trials>:<seed>:<keep_top>'",
      )
  }
  let (keep_top_str, opt_tl_str) = match
    keep_top_and_maybe_tl.view().split_once(":") {
    Some((a, b)) => (a.to_owned(), Some(b.to_owned()))
    None => (keep_top_and_maybe_tl, None)
  }
  let trials = @string.parse_int(trials_str) catch {
    _ =>
      raise InvalidJson(
        "screened_switching_game trials must be a positive integer",
      )
  }
  if trials <= 0 {
    raise InvalidJson(
      "screened_switching_game trials must be a positive integer",
    )
  }
  let seed = @string.parse_uint64(seed_str) catch {
    _ =>
      raise InvalidJson("screened_switching_game seed must be a UInt64 literal")
  }
  let keep_top = @string.parse_double(keep_top_str) catch {
    _ =>
      raise InvalidJson(
        "screened_switching_game keep_top_quantile must be a number in (0, 1]",
      )
  }
  if keep_top <= 0.0 || keep_top > 1.0 {
    raise InvalidJson(
      "screened_switching_game keep_top_quantile must be in (0, 1]",
    )
  }
  let refine_tl = match opt_tl_str {
    Some(s) => {
      let tl = @string.parse_int(s) catch {
        _ =>
          raise InvalidJson(
            "screened_switching_game turn_limit must be a positive integer",
          )
      }
      if tl <= 0 {
        raise InvalidJson(
          "screened_switching_game turn_limit must be a positive integer",
        )
      }
      tl
    }
    None => DP_TURN_LIMIT
  }
  ScreenedSwitchingGame(trials, seed, keep_top, refine_tl)
}

///|
/// Resolve the `--parallel` CLI flag into a concrete shard count.
/// Pure: every external dependency (CPU count, hard cap, env lookup)
/// is passed in so the function can be unit-tested without touching
/// real OS state.
///
/// - `"1"` → 1 (in-process path, default for backward compatibility)
/// - `"auto"` → `nproc_fn()` clamped to `max_cap_fn()` (Windows 64,
///   POSIX effectively unbounded). `PKDX_NO_PARALLEL=1` forces 1.
/// - `"N"` (positive integer) → N. On Windows the caller-provided
///   `max_cap_fn()` returns 64; we reject N > cap with a clear error
///   so the user picks an explicit value instead of silently clamping.
/// - Anything else raises `InvalidJson`.
pub fn parallel_count_from_env_and_flag(
  flag : String,
  nproc_fn : () -> Int,
  max_cap_fn : () -> Int,
  env_lookup : (String) -> String?,
) -> Int raise NashCliError {
  if flag == "1" {
    return 1
  }
  if flag == "auto" {
    match env_lookup("PKDX_NO_PARALLEL") {
      Some("1") => return 1
      _ => ()
    }
    let n = nproc_fn()
    let cap = max_cap_fn()
    let clamped = if n > cap { cap } else { n }
    return if clamped < 1 { 1 } else { clamped }
  }
  let n = @string.parse_int(flag) catch {
    _ =>
      raise InvalidJson(
        "--parallel must be a positive integer, \"1\", or \"auto\" (got: \"" +
        flag +
        "\")",
      )
  }
  if n < 1 {
    raise InvalidJson(
      "--parallel must be a positive integer (got: " + flag + ")",
    )
  }
  let cap = max_cap_fn()
  if n > cap {
    raise InvalidJson(
      "--parallel=" +
      n.to_string() +
      " exceeds the platform limit of " +
      cap.to_string() +
      " (Windows MAXIMUM_WAIT_OBJECTS). Use --parallel=auto for an automatic cap, or pick a value <= " +
      cap.to_string() +
      ".",
    )
  }
  n
}

///|
/// Convenience for production callers. Wires the pure parser above to
/// `@process.nproc`, `@process.max_parallel_shards`, and
/// `moonbitlang/x/sys::get_env_var`.
pub fn resolve_parallel(flag : String) -> Int raise NashCliError {
  parallel_count_from_env_and_flag(
    flag, @process.nproc, @process.max_parallel_shards, get_env_var_default,
  )
}

///|
/// Indirection for env access so the production path can be swapped in
/// without bringing `moonbitlang/x/sys` into the `@payoff` import block
/// of every test file.
fn get_env_var_default(key : String) -> String? {
  @env.get_env_var(key)
}

///|
/// `SwitchingGame(N)` で N が閾値以上なら `ScreenedSwitchingGame` に自動昇格する。
/// ユーザーが `screened_switching_game:...` を明示したケースは match されず
/// そのまま通る。閾値・既定 MC パラメータは `semantics.mbt` の定数に集約。
fn auto_upgrade_team_model(m : TeamPayoffModel) -> TeamPayoffModel {
  match m {
    SwitchingGame(n) if n >= AUTO_SCREEN_TURN_LIMIT =>
      ScreenedSwitchingGame(
        AUTO_SCREEN_TRIALS,
        AUTO_SCREEN_SEED,
        AUTO_SCREEN_KEEP_TOP,
        n,
      )
    _ => m
  }
}

///|
/// Selection result: distribution over k-selections for both sides, plus
/// game value, exploitability, and which solver in the fallback chain
/// produced the strategies (`solver_path`).
pub(all) struct SelectResult {
  format : BattleFormat
  value : Double
  exploitability : Double
  solver_path : NashSolverPath
  team_size : Int
  opp_size : Int
  selections : Array[Array[Int]]
  selection_names : Array[Array[String]]
  opp_selections : Array[Array[Int]]
  opp_selection_names : Array[Array[String]]
  row_strategy : Array[Double]
  col_strategy : Array[Double]
}

///|
fn selection_names(
  team : Array[Combatant],
  indices : Array[Int],
) -> Array[String] {
  let out = Array::make(indices.length(), "")
  for i in 0..<indices.length() {
    out[i] = team[indices[i]].pokemon.name_ja
  }
  out
}

///|
/// `pkdx select` の CLI 境界で許容するチームサイズ。ポケモン本編のパーティ
/// 上限と一致 (6 体)。lead-aware 列挙は `(n × C(n−1, k−1))²` セルなので、
/// ここを緩めると oversized JSON 1 件で行列が爆発する。低レベル
/// `team_payoff_matrix_*` (k ≦ n のみ要求) は単体テストから直接叩かれる
/// ため、サイズ制限は本関数 (= ユーザー入力の最初の関門) でのみ強制する。
pub const REQUIRED_TEAM_SIZE : Int = 6

///|
/// Compute the selection-level Nash distribution for `team` vs `opponent`
/// under a full `TeamPayoffModel` (Phase 13 entry point).
pub fn compute_select_with_team_model(
  team : Array[Combatant],
  opponent : Array[Combatant],
  format : BattleFormat,
  team_model : TeamPayoffModel,
  disk? : @damage_cache.DamageDiskCache? = None,
  progress? : (ProgressEvent) -> Unit = noop_progress,
  dp_log_every? : Int = 0,
  parallel? : Int = 1,
  input_path? : String = "",
  child_progress_mode? : String = "off",
  child_progress_every? : Int = 0,
  nash_config? : NashSolverConfig = NashSolverConfig::default(),
  mc_turn_limit? : Int = MC_TURN_LIMIT,
  my_fresh? : Bool? = None,
  opp_fresh? : Bool? = None,
  move_targets? : (Array[Array[Int]], Array[Array[Int]])? = None,
) -> (SelectResult, @nash.FiniteMatrix) raise NashCliError {
  if team.length() != REQUIRED_TEAM_SIZE ||
    opponent.length() != REQUIRED_TEAM_SIZE {
    raise InvalidJson(
      "team and opponent must each have exactly " +
      REQUIRED_TEAM_SIZE.to_string() +
      " members (got team=" +
      team.length().to_string() +
      ", opponent=" +
      opponent.length().to_string() +
      ")",
    )
  }
  match team_model {
    DoubleTurnGame(mode) => {
      match format {
        Single =>
          raise InvalidJson(
            "double_turn, double_rollout, and double_dp support only format double. Pass format \"double\" or \"doubles\", or use switching_game / screened_switching_game for single",
          )
        Double => ()
      }
      let (my_t, opp_t) = match move_targets {
        Some(pair) => pair
        None =>
          raise InvalidJson(
            "double_turn requires a move target for every move",
          )
      }
      let matrix = double_selection_matrix(
        team, opponent, my_t, opp_t, mode, nash_config,
      )
      let result = build_double_select_result(
        team, opponent, matrix, nash_config~,
      )
      return (result, matrix)
    }
    _ => ()
  }
  let (matrix, retained_rows, retained_cols) = match team_model {
    ScreenedSwitchingGame(trials, seed, keep_top, refine_tl) =>
      if parallel > 1 && input_path.length() > 0 {
        // Parallel fan-out path. `input_path` carries the raw JSON the
        // worker re-reads; the parent owns its lifetime.
        let (m, rows, cols) = team_payoff_matrix_screened_parallel(
          team,
          opponent,
          format,
          trials,
          seed,
          keep_top,
          parallel,
          input_path,
          refine_turn_limit=refine_tl,
          mc_turn_limit~,
          progress~,
          child_progress_mode~,
          child_progress_every~,
          nash_config~,
        ) catch {
          err => raise InnerError(@debug.to_string(err))
        }
        (m, Some(rows), Some(cols))
      } else {
        let (m, rows, cols) = team_payoff_matrix_screened(
          team,
          opponent,
          format,
          trials,
          seed,
          keep_top,
          refine_turn_limit=refine_tl,
          mc_turn_limit~,
          disk~,
          progress~,
          dp_log_every~,
          my_fresh~,
          opp_fresh~,
          nash_config~,
        ) catch {
          err => raise InnerError(@debug.to_string(err))
        }
        (m, Some(rows), Some(cols))
      }
    _ => {
      let m = team_payoff_matrix_with_team_model(
        team,
        opponent,
        format,
        team_model,
        disk~,
        progress~,
        dp_log_every~,
        my_fresh~,
        opp_fresh~,
      ) catch {
        err => raise InnerError(@debug.to_string(err))
      }
      (m, None, None)
    }
  }
  progress(PhaseStart("select-nash", 1))
  let result = build_select_result(
    format,
    team,
    opponent,
    matrix,
    retained_rows,
    retained_cols,
    nash_config~,
  )
  progress(PhaseEnd("select-nash"))
  (result, matrix)
}

///|
/// Build a `SelectResult` from the payoff matrix by solving the zero-sum
/// Nash equilibrium. When `retained_rows` / `retained_cols` are `Some`, the
/// matrix rows / columns index into `combinations_with_lead(|team|, k)` via
/// the given index arrays (used by the screened pipeline). When both are
/// `None`, the full lead-first enumeration is used (plain `SwitchingGame`
/// path).
fn build_select_result(
  format : BattleFormat,
  team : Array[Combatant],
  opponent : Array[Combatant],
  matrix : @nash.FiniteMatrix,
  retained_rows : Array[Int]?,
  retained_cols : Array[Int]?,
  nash_config? : NashSolverConfig = NashSolverConfig::default(),
) -> SelectResult raise NashCliError {
  let k = match format {
    Single => 3
    Double => 4
  }
  // `solve_with_fallback` raises the same `NashCliError` variants the old
  // direct `solve_zero_sum` callsite mapped to (Infeasible / Unbounded /
  // InnerError), plus `NashFallbackExhausted` when both iterative fallbacks
  // also exceed `nash_config.tol`. `SimplexFailure` and `InconsistentGame`
  // both enter that chain; a successful simplex is unchanged.
  let result = solve_with_fallback(matrix, config=nash_config)
  let value = result.value
  let p = strategy_to_array(result.row_strategy)
  let q = strategy_to_array(result.col_strategy)
  let expl = result.exploitability
  let solver_path = result.solver_path
  let all_team = combinations_with_lead(team.length(), k)
  let all_opp = combinations_with_lead(opponent.length(), k)
  let team_indices = match retained_rows {
    Some(idx) => idx
    None => {
      let r = Array::make(all_team.length(), 0)
      for i in 0..<all_team.length() {
        r[i] = i
      }
      r
    }
  }
  let opp_indices = match retained_cols {
    Some(idx) => idx
    None => {
      let r = Array::make(all_opp.length(), 0)
      for j in 0..<all_opp.length() {
        r[j] = j
      }
      r
    }
  }
  let sel_team = Array::make(team_indices.length(), ([] : Array[Int]))
  let sel_team_names = Array::make(team_indices.length(), ([] : Array[String]))
  for i in 0..<team_indices.length() {
    sel_team[i] = all_team[team_indices[i]]
    sel_team_names[i] = selection_names(team, all_team[team_indices[i]])
  }
  let sel_opp = Array::make(opp_indices.length(), ([] : Array[Int]))
  let sel_opp_names = Array::make(opp_indices.length(), ([] : Array[String]))
  for j in 0..<opp_indices.length() {
    sel_opp[j] = all_opp[opp_indices[j]]
    sel_opp_names[j] = selection_names(opponent, all_opp[opp_indices[j]])
  }
  {
    format,
    value,
    exploitability: expl,
    solver_path,
    team_size: team.length(),
    opp_size: opponent.length(),
    selections: sel_team,
    selection_names: sel_team_names,
    opp_selections: sel_opp,
    opp_selection_names: sel_opp_names,
    row_strategy: p,
    col_strategy: q,
  }
}

///|
fn fmt_int_2d(xs : Array[Array[Int]]) -> String {
  fmt_json_array(xs, fmt_int_array)
}

///|
fn fmt_string_2d(xs : Array[Array[String]]) -> String {
  fmt_json_array(xs, fmt_string_array)
}

///|
fn format_label(f : BattleFormat) -> String {
  match f {
    Single => "single"
    Double => "double"
  }
}

///|
/// 先発 2 + 控え 2。並びは `double_brings` と同じで、先頭 2 つが先発、後ろ 2 つが控え。
fn bring_index_row(b : @doubles.DoubleBring) -> Array[Int] {
  [b.leads.0, b.leads.1, b.bench.0, b.bench.1]
}

///|
fn bring_name_row(
  team : Array[Combatant],
  b : @doubles.DoubleBring,
) -> Array[String] {
  let idx = bring_index_row(b)
  let out = Array::make(idx.length(), "")
  for i in 0..<idx.length() {
    out[i] = team[idx[i]].pokemon.name_ja
  }
  out
}

///|
fn build_double_select_result(
  team : Array[Combatant],
  opponent : Array[Combatant],
  matrix : @nash.FiniteMatrix,
  nash_config? : NashSolverConfig = NashSolverConfig::default(),
) -> SelectResult raise NashCliError {
  let result = solve_with_fallback(matrix, config=nash_config)
  let brings_team = @doubles.double_brings(team.length())
  let brings_opp = @doubles.double_brings(opponent.length())
  let sel_team = Array::make(brings_team.length(), ([] : Array[Int]))
  let sel_team_names = Array::make(brings_team.length(), ([] : Array[String]))
  for i in 0..<brings_team.length() {
    sel_team[i] = bring_index_row(brings_team[i])
    sel_team_names[i] = bring_name_row(team, brings_team[i])
  }
  let sel_opp = Array::make(brings_opp.length(), ([] : Array[Int]))
  let sel_opp_names = Array::make(brings_opp.length(), ([] : Array[String]))
  for j in 0..<brings_opp.length() {
    sel_opp[j] = bring_index_row(brings_opp[j])
    sel_opp_names[j] = bring_name_row(opponent, brings_opp[j])
  }
  {
    format: Double,
    value: result.value,
    exploitability: result.exploitability,
    solver_path: result.solver_path,
    team_size: team.length(),
    opp_size: opponent.length(),
    selections: sel_team,
    selection_names: sel_team_names,
    opp_selections: sel_opp,
    opp_selection_names: sel_opp_names,
    row_strategy: strategy_to_array(result.row_strategy),
    col_strategy: strategy_to_array(result.col_strategy),
  }
}

///|
fn json_team(obj : Map[String, Json], field : String) -> Json raise NashCliError {
  match obj.get(field) {
    Some(j) => j
    None => raise MissingField(field)
  }
}

///|
fn resolve_move_target(
  m : Map[String, Json],
  ctx : String,
  table : Map[String, Int]?,
) -> Int raise NashCliError {
  let name = match m.get("name") {
    Some(String(s)) => s
    _ => ""
  }
  match m.get("target") {
    Some(Number(n, ..)) => {
      let i = n.to_int()
      if i.to_double() != n || i < 0 || i > 14 {
        raise InvalidJson(ctx + ".target must be an integer 0..14")
      }
      i
    }
    Some(_) => raise InvalidJson(ctx + ".target must be an integer 0..14")
    None =>
      match table {
        None =>
          raise InvalidJson(
            ctx + " (" + name + ") has no target and champions.db was not loaded",
          )
        Some(t) =>
          match t.get(name) {
            Some(code) => code
            None =>
              raise InvalidJson(
                ctx + " (" + name + ") is not in the champions move target table",
              )
          }
      }
  }
}

///|
fn team_move_targets(
  team_json : Json,
  ctx : String,
  table : Map[String, Int]?,
) -> Array[Array[Int]] raise NashCliError {
  match team_json {
    Array(arr) => {
      let out : Array[Array[Int]] = []
      for i in 0..<arr.length() {
        let mon_obj = match arr[i] {
          Object(m) => m
          _ => raise InvalidJson(ctx + "[" + i.to_string() + "] must be an object")
        }
        let moves = match mon_obj.get("moves") {
          Some(Array(ms)) => ms
          _ =>
            raise MissingField(ctx + "[" + i.to_string() + "].moves")
        }
        let codes : Array[Int] = []
        for k in 0..<moves.length() {
          let mv = match moves[k] {
            Object(m) => m
            _ =>
              raise InvalidJson(
                ctx +
                "[" +
                i.to_string() +
                "].moves[" +
                k.to_string() +
                "] must be an object",
              )
          }
          codes.push(
            resolve_move_target(
              mv,
              ctx +
              "[" +
              i.to_string() +
              "].moves[" +
              k.to_string() +
              "]",
              table,
            ),
          )
        }
        out.push(codes)
      }
      out
    }
    _ => raise InvalidJson(ctx + " must be an array")
  }
}

///|
fn targets_are_explicit(team_json : Json) -> Bool {
  match team_json {
    Array(arr) => {
      for mon_json in arr {
        match mon_json {
          Object(m) =>
            match m.get("moves") {
              Some(Array(ms)) =>
                for mv in ms {
                  match mv {
                    Object(mm) =>
                      match mm.get("target") {
                        Some(Number(_, ..)) => ()
                        _ => return false
                      }
                    _ => return false
                  }
                }
              _ => return false
            }
          _ => return false
        }
      }
      true
    }
    _ => false
  }
}

///|
fn load_champions_move_targets() -> Map[String, Int]? {
  let path = "pokedex/champions.db"
  if !@db.file_exists(path) {
    return None
  }
  match @db.open(path) {
    Err(_) => None
    Ok(db) => {
      let loaded = @doubles.load_move_target_table(db)
      @db.close(db)
      match loaded {
        Ok(t) => Some(t)
        Err(_) => None
      }
    }
  }
}

///|
/// 技の `target` が JSON にあればそれを使う。無い技があるときだけ
/// `pokedex/champions.db` の `move.target` を引く。
fn parse_double_move_targets(
  obj : Map[String, Json],
) -> (Array[Array[Int]], Array[Array[Int]]) raise NashCliError {
  let team_json = json_team(obj, "team")
  let opp_json = json_team(obj, "opponent")
  let table = if targets_are_explicit(team_json) && targets_are_explicit(opp_json) {
    None
  } else {
    load_champions_move_targets()
  }
  (
    team_move_targets(team_json, "team", table),
    team_move_targets(opp_json, "opponent", table),
  )
}

///|
/// `pkdx select` が champions.db の items で名前を確かめる持ち物。`stat_system` が
/// champions (既定) のときだけ、`team` / `opponent` の各体の空でない `item` を
/// (`team[i].item` の形の場所, 名前) で返す。形の誤りはここでは見ず、空を返して
/// `run_select` のエラーに任せる。
pub fn select_item_refs(input_json : String) -> Array[(String, String)] {
  let out : Array[(String, String)] = []
  let root = @json.parse(input_json) catch { _ => return out }
  let obj = match root {
    Object(m) => m
    _ => return out
  }
  match obj.get("stat_system") {
    Some(String("champions" | "Champions")) | None => ()
    _ => return out
  }
  for side in ["team", "opponent"] {
    let members = match obj.get(side) {
      Some(Array(a)) => a
      _ => continue
    }
    for i, member in members {
      match member {
        Object(m) =>
          match m.get("item") {
            Some(String(name)) if name.length() > 0 =>
              out.push((side + "[" + i.to_string() + "].item", name))
            _ => ()
          }
        _ => ()
      }
    }
  }
  out
}

///|
/// Parse `stat_system` field: `"champions"` (default) or `"standard"`.
fn parse_stat_system_field(s : String) -> @model.StatSystem raise NashCliError {
  match s {
    "champions" | "Champions" => @model.Champions
    "standard" | "Standard" => @model.Standard
    _ =>
      raise InvalidJson(
        "stat_system must be 'champions' or 'standard' (got '" + s + "')",
      )
  }
}

///|
/// Run `pkdx select` and return the typed `SelectResult` directly.
/// Callers that just need the JSON wire format should use `run_select`,
/// which serialises the same value via `serialize_select_result`. Tests
/// and CLI summary emission go through this typed entry point so they
/// avoid an extra parse round-trip.
pub fn run_select_typed(
  input_json : String,
  disk? : @damage_cache.DamageDiskCache? = None,
  progress? : (ProgressEvent) -> Unit = noop_progress,
  dp_log_every? : Int = 0,
  parallel? : Int = 1,
  child_progress_mode? : String = "off",
  child_progress_every? : Int = 0,
  emit_matrix_bits? : Bool = false,
) -> (SelectResult, String) raise NashCliError {
  let root = @json.parse(input_json) catch {
    err => raise InvalidJson(@debug.to_string(err))
  }
  let obj = match root {
    Object(m) => m
    _ => raise InvalidJson("top-level must be an object")
  }
  let stat_system = match obj.get("stat_system") {
    Some(String(s)) => parse_stat_system_field(s)
    Some(_) => raise InvalidJson("stat_system must be a string")
    None => @model.Champions
  }
  let team = match obj.get("team") {
    Some(j) => parse_team_array(j, "team", stat_system~)
    None => raise MissingField("team")
  }
  let opp = match obj.get("opponent") {
    Some(j) => parse_team_array(j, "opponent", stat_system~)
    None => raise MissingField("opponent")
  }
  let format = match obj.get("format") {
    Some(String(s)) => parse_format(s)
    _ => Single
  }
  let raw_team_model = match obj.get("team_payoff_model") {
    Some(String(s)) => parse_team_payoff_model(s)
    Some(_) => raise InvalidJson("team_payoff_model must be a string")
    None => default_team_payoff_model(format)
  }
  let team_model = auto_upgrade_team_model(raw_team_model)
  match (format, team_model) {
    (Double, SwitchingGame(_)) =>
      raise InvalidJson(
        "switching_game does not support double format (single-active model only). Pass double_turn, double_rollout:<trials>:<seed>:<turn_limit>, or double_dp:<turn_limit>, or omit team_payoff_model",
      )
    (Double, ScreenedSwitchingGame(_, _, _, _)) =>
      raise InvalidJson(
        "screened_switching_game does not support double format (single-active model only). Pass double_turn, double_rollout:<trials>:<seed>:<turn_limit>, or double_dp:<turn_limit>, or omit team_payoff_model",
      )
    (Single, DoubleTurnGame(_)) =>
      raise InvalidJson(
        "double_turn, double_rollout, and double_dp support only format double. Pass format \"double\" or \"doubles\", or use switching_game / screened_switching_game for single",
      )
    _ => ()
  }
  let move_targets = match team_model {
    DoubleTurnGame(_) => Some(parse_double_move_targets(obj))
    _ => None
  }
  let nash_config = parse_nash_solver_config(obj.get("nash_solver_config"))
  let mc_turn_limit = match obj.get("mc_turn_limit") {
    Some(Number(n, ..)) => {
      let v = n.to_int()
      // The shard CLI reads `--mc-turn-limit <= 0` as "use the default", so a
      // non-positive value would make parallel and in-process results differ.
      if v <= 0 {
        raise InvalidJson("mc_turn_limit must be a positive integer")
      }
      v
    }
    Some(_) => raise InvalidJson("mc_turn_limit must be a number")
    None => MC_TURN_LIMIT
  }
  // For the parallel path the children re-read the same raw JSON
  // (`team_payoff_model` is the auto-upgraded form by then, so the
  // worker also runs auto_upgrade and lands on the same params).
  // `mkstemp_file` returns an empty path on failure; we fall back to
  // the in-process path rather than crash.
  let input_path = if parallel > 1 {
    match @process.mkstemp_file("pkdx_select_input") {
      Some(p) =>
        match @db.write_file_str(p, input_json) {
          Ok(_) => p
          Err(_) => {
            let _ = @db.unlink_file(p)
            ""
          }
        }
      None => ""
    }
  } else {
    ""
  }
  let effective_parallel = if input_path.length() == 0 { 1 } else { parallel }
  errdefer {
    if input_path.length() > 0 {
      let _ = @db.unlink_file(input_path)
    }
  }
  let my_fresh = parse_optional_bool(obj, "my_fresh")
  let opp_fresh = parse_optional_bool(obj, "opp_fresh")
  let (r, matrix) = compute_select_with_team_model(
    team,
    opp,
    format,
    team_model,
    disk~,
    progress~,
    dp_log_every~,
    parallel=effective_parallel,
    input_path~,
    child_progress_mode~,
    child_progress_every~,
    nash_config~,
    mc_turn_limit~,
    my_fresh~,
    opp_fresh~,
    move_targets~,
  )
  let bits = if emit_matrix_bits { matrix_bits_json(matrix) } else { "" }
  if input_path.length() > 0 {
    let _ = @db.unlink_file(input_path)
  }
  (r, bits)
}

///|
/// JSON array of IEEE-754 hex strings, one per payoff cell. Same token as
/// the shard wire (`format_shard_cell`), so a byte compare of this field
/// is a bit compare.
fn matrix_bits_json(m : @nash.FiniteMatrix) -> String {
  let mut s = "["
  let nrows = m.rows()
  let ncols = m.cols()
  for i in 0..<nrows {
    if i > 0 {
      s = s + ","
    }
    s = s + "["
    for j in 0..<ncols {
      if j > 0 {
        s = s + ","
      }
      s = s + format_shard_cell(m.at(i, j))
    }
    s = s + "]"
  }
  s + "]"
}

///|
/// Serialize a `SelectResult` into the JSON wire format that
/// `pkdx select` writes to stdout. Field order matches the historical
/// `run_select` output so downstream consumers and golden tests are
/// not invalidated by the typed split.
pub fn serialize_select_result(
  r : SelectResult,
  matrix_bits? : String = "",
) -> String {
  let mut out = "{"
  out = out + "\"format\":\"" + format_label(r.format) + "\""
  out = out + ",\"value\":" + r.value.to_string()
  out = out + ",\"exploitability\":" + r.exploitability.to_string()
  out = out + ",\"nash_solver\":\"" + solver_path_string(r.solver_path) + "\""
  out = out + ",\"selections\":" + fmt_int_2d(r.selections)
  out = out + ",\"selection_names\":" + fmt_string_2d(r.selection_names)
  out = out + ",\"opp_selections\":" + fmt_int_2d(r.opp_selections)
  out = out + ",\"opp_selection_names\":" + fmt_string_2d(r.opp_selection_names)
  out = out + ",\"row_strategy\":" + fmt_double_array(r.row_strategy)
  out = out + ",\"col_strategy\":" + fmt_double_array(r.col_strategy)
  // ダブルだけ。シングルの JSON にはこのフィールドを足さない。
  match r.format {
    Double =>
      out = out + ",\"selection_roles\":[\"lead\",\"lead\",\"bench\",\"bench\"]"
    Single => ()
  }
  if matrix_bits.length() > 0 {
    out = out + ",\"matrix_bits\":" + matrix_bits
  }
  out + "}"
}

///|
/// Backwards-compatible JSON-string entry point. Delegates to
/// `run_select_typed` + `serialize_select_result` so tests that pin
/// the JSON shape stay valid.
pub fn run_select(
  input_json : String,
  disk? : @damage_cache.DamageDiskCache? = None,
  progress? : (ProgressEvent) -> Unit = noop_progress,
  dp_log_every? : Int = 0,
  parallel? : Int = 1,
  child_progress_mode? : String = "off",
  child_progress_every? : Int = 0,
  emit_matrix_bits? : Bool = false,
) -> String raise NashCliError {
  let (r, bits) = run_select_typed(
    input_json,
    disk~,
    progress~,
    dp_log_every~,
    parallel~,
    child_progress_mode~,
    child_progress_every~,
    emit_matrix_bits~,
  )
  serialize_select_result(r, matrix_bits=bits)
}

///|
/// Render a 2D `Array[Array[Double]]` payoff sub-matrix as JSON. Used by
/// the `__select-shard` worker to ship its row-range output to the
/// parent orchestrator.
fn fmt_shard_double_row(row : Array[Double]) -> String {
  let mut s = "["
  for j in 0..<row.length() {
    if j > 0 {
      s = s + ","
    }
    s = s + format_shard_cell(row[j])
  }
  s + "]"
}

///|
fn fmt_double_2d(rows : Array[Array[Double]]) -> String {
  let mut s = "["
  for i in 0..<rows.length() {
    if i > 0 {
      s = s + ","
    }
    s = s + fmt_shard_double_row(rows[i])
  }
  s + "]"
}

///|
/// Parse a CSV of integer indices (e.g. "0,3,7,12"). An empty string
/// yields an empty array.
fn parse_int_csv(s : String) -> Array[Int] raise NashCliError {
  if s.length() == 0 {
    return []
  }
  let parts = s.split(",")
  let out : Array[Int] = []
  for p in parts {
    let token = p.trim(chars=" \t\n\r").to_owned()
    if token.length() == 0 {
      continue
    }
    let n = @string.parse_int(token) catch {
      _ =>
        raise InvalidJson(
          "expected an integer in CSV but got \"" + token + "\"",
        )
    }
    out.push(n)
  }
  out
}

///|
/// `pkdx __select-shard` worker entry point. Reads team JSON from
/// `input_path`, computes the Phase-A or Phase-C sub-matrix for the
/// given `[row_start, row_end)` range, and writes the result JSON to
/// `output_path`. The parent orchestrator concatenates output files
/// from N shards to reproduce the full matrix; bit-exact parity with
/// the in-process path is guaranteed by `screen_phase_rows` /
/// `refine_phase_rows` (see `parallel_select_test.mbt`).
///
/// `--row-keep` / `--col-keep` are required for phase=refine and
/// ignored for phase=screen. Both default to empty strings at the CLI
/// level.
pub fn run_select_shard(
  input_path : String,
  output_path : String,
  phase : String,
  row_start : Int,
  row_end : Int,
  row_keep_csv : String,
  col_keep_csv : String,
  mc_turn_limit_override? : Int? = None,
  refine_turn_limit_override? : Int? = None,
  progress? : (ProgressEvent) -> Unit = noop_progress,
  dp_log_every? : Int = 0,
  rows_csv? : String = "",
) -> Unit raise NashCliError {
  let input_json = match @db.read_file(input_path) {
    Some(s) => s
    None => raise InvalidJson("could not read --input file: " + input_path)
  }
  let root = @json.parse(input_json) catch {
    err => raise InvalidJson(@debug.to_string(err))
  }
  let obj = match root {
    Object(m) => m
    _ => raise InvalidJson("top-level must be an object")
  }
  let stat_system = match obj.get("stat_system") {
    Some(String(s)) => parse_stat_system_field(s)
    Some(_) => raise InvalidJson("stat_system must be a string")
    None => @model.Champions
  }
  let team = match obj.get("team") {
    Some(j) => parse_team_array(j, "team", stat_system~)
    None => raise MissingField("team")
  }
  let opp = match obj.get("opponent") {
    Some(j) => parse_team_array(j, "opponent", stat_system~)
    None => raise MissingField("opponent")
  }
  let format = match obj.get("format") {
    Some(String(s)) => parse_format(s)
    _ => Single
  }
  let raw_team_model = match obj.get("team_payoff_model") {
    Some(String(s)) => parse_team_payoff_model(s)
    Some(_) => raise InvalidJson("team_payoff_model must be a string")
    None => default_team_payoff_model(format)
  }
  let team_model = auto_upgrade_team_model(raw_team_model)
  let (mc_trials, mc_seed, json_refine_tl) = match team_model {
    ScreenedSwitchingGame(trials, seed, _, tl) => (trials, seed, tl)
    SwitchingGame(_) =>
      raise InvalidJson(
        "__select-shard requires a ScreenedSwitchingGame team_payoff_model; got plain SwitchingGame. The orchestrator should auto-upgrade before fanning out.",
      )
    DoubleTurnGame(_) =>
      raise InvalidJson(
        "__select-shard does not run double_turn, double_rollout, or double_dp",
      )
  }
  // CLI overrides win when present. The orchestrator passes them so that
  // the public API parameters (`mc_turn_limit~`, `refine_turn_limit~`) are
  // honored even if they differ from what the input JSON encodes. When
  // absent (direct invocation, legacy callers) we fall back to the JSON
  // for refine and to MC_TURN_LIMIT for screen.
  let mc_tl = match mc_turn_limit_override {
    Some(n) => n
    None => MC_TURN_LIMIT
  }
  let refine_tl = match refine_turn_limit_override {
    Some(n) => n
    None => json_refine_tl
  }
  let my_fresh = parse_optional_bool(obj, "my_fresh")
  let opp_fresh = parse_optional_bool(obj, "opp_fresh")
  let row_indices = if rows_csv.length() > 0 {
    parse_int_csv(rows_csv)
  } else {
    let n = if row_end > row_start { row_end - row_start } else { 0 }
    let xs = Array::make(n, 0)
    for i in 0..<n {
      xs[i] = row_start + i
    }
    xs
  }
  // Per-shard cell loop. Unrolled here (instead of delegating to
  // `screen_phase_rows` / `refine_phase_rows`) so the worker can emit a
  // `CellStart` / `CellDone` pair around each per-cell compute. The
  // resulting matrix is bit-exact with the pure helpers because both call
  // the same `screen_one_cell` / `refine_one_cell` primitives.
  let matrix = match phase {
    "screen" => {
      let k = pick_count(format)
      let na = team.length()
      let nb = opp.length()
      if na < k || nb < k {
        raise InnerError(@debug.to_string(EmptyCombatants))
      }
      let sel_a = combinations_with_lead(na, k)
      let sel_b = combinations_with_lead(nb, k)
      let size_b = sel_b.length()
      let out = Array::make(row_indices.length(), ([] : Array[Double]))
      for i in 0..<row_indices.length() {
        let i_global = row_indices[i]
        if i_global < 0 || i_global >= sel_a.length() {
          raise InnerError(@debug.to_string(EmptyCombatants))
        }
        let row = Array::make(size_b, 0.0)
        for j in 0..<size_b {
          progress(
            CellStart(sel_a[i_global], sel_b[j], i_global, j, "screening"),
          )
          row[j] = screen_one_cell(
            team,
            opp,
            sel_a[i_global],
            sel_b[j],
            mc_trials,
            mc_seed,
            i_global * size_b + j,
            mc_tl,
            my_fresh~,
            opp_fresh~,
          )
          progress(
            CellDone(sel_a[i_global], sel_b[j], i_global, j, "screening"),
          )
        }
        out[i] = row
      }
      out
    }
    "refine" => {
      let row_keep = parse_int_csv(row_keep_csv)
      let col_keep = parse_int_csv(col_keep_csv)
      let k = pick_count(format)
      let na = team.length()
      let nb = opp.length()
      if na < k || nb < k {
        raise InnerError(@debug.to_string(EmptyCombatants))
      }
      let sel_a = combinations_with_lead(na, k)
      let sel_b = combinations_with_lead(nb, k)
      let n_cols = col_keep.length()
      let out = Array::make(row_indices.length(), ([] : Array[Double]))
      for i in 0..<row_indices.length() {
        let i_global = row_indices[i]
        if i_global < 0 || i_global >= row_keep.length() {
          raise InnerError(@debug.to_string(EmptyCombatants))
        }
        let row = Array::make(n_cols, 0.0)
        for j in 0..<n_cols {
          // Coordinates use original-grid indices (row_keep[i_global],
          // col_keep[j]) so the visualiser paints the same fixed grid as
          // the in-process path.
          progress(
            CellStart(
              sel_a[row_keep[i_global]],
              sel_b[col_keep[j]],
              row_keep[i_global],
              col_keep[j],
              "dp-refine",
            ),
          )
          row[j] = refine_one_cell(
            team,
            opp,
            sel_a[row_keep[i_global]],
            sel_b[col_keep[j]],
            refine_tl,
            progress~,
            dp_log_every~,
            my_fresh~,
            opp_fresh~,
          )
          progress(
            CellDone(
              sel_a[row_keep[i_global]],
              sel_b[col_keep[j]],
              row_keep[i_global],
              col_keep[j],
              "dp-refine",
            ),
          )
        }
        out[i] = row
      }
      out
    }
    _ =>
      raise InvalidJson(
        "--phase must be \"screen\" or \"refine\" (got \"" + phase + "\")",
      )
  }
  let mut out = "{"
  out = out + "\"row_start\":" + row_start.to_string()
  out = out + ",\"row_end\":" + row_end.to_string()
  out = out + ",\"rows\":" + fmt_int_array(row_indices)
  out = out + ",\"matrix\":" + fmt_double_2d(matrix)
  out = out + "}"
  match @db.write_file_str(output_path, out) {
    Ok(_) => ()
    Err(e) =>
      raise InnerError(
        "failed to write --output file " + output_path + ": " + e,
      )
  }
}

///|
/// Build a Markdown selection report from a `SelectResult`. Suitable for
/// writing under `box/teams/` as a companion to the team build doc.
pub fn render_select_markdown(r : SelectResult) -> String {
  let mut s = "# Selection Report\n\n"
  s = s + "- format: " + format_label(r.format) + "\n"
  s = s + "- value: " + r.value.to_string() + "\n"
  s = s + "- exploitability: " + r.exploitability.to_string() + "\n\n"
  s = s + "## Row-player selection distribution\n\n"
  s = s + "| probability | lead | bench |\n| --- | --- | --- |\n"
  for i in 0..<r.selections.length() {
    if r.row_strategy[i] > 1.0e-6 {
      let names = r.selection_names[i]
      let lead = if names.length() > 0 { names[0] } else { "" }
      s = s + "| " + r.row_strategy[i].to_string() + " | " + lead + " | "
      for j in 1..<names.length() {
        if j > 1 {
          s = s + ", "
        }
        s = s + names[j]
      }
      s = s + " |\n"
    }
  }
  s
}
