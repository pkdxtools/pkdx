///|
/// JSON entry point for browser targets (js / wasm-gc). Callers resolve
/// species, moves and investment themselves and pass plain data; the engine
/// never touches the database here.
pub fn calc(input : String) -> String {
  let response : Json = try calc_json(input) catch {
    InputError(message) => { "ok": false, "error": Json(message) }
  } noraise {
    result => { "ok": true, "result": result }
  }
  response.stringify()
}

///|
pub fn vocabulary() -> String {
  let champions = @damage.StatModel::Champions.limits()
  let standard = @damage.StatModel::Standard(ivs=FixedArray::make(6, 31)).limits()
  let vocabulary : Json = {
    "natures": Json::array(
      @model.all_natures().map(n => {
        "name": Json(n.name_ja),
        "up": optional_stat(n.up),
        "down": optional_stat(n.down),
      }),
    ),
    "types": Json(@types.all_types.map(@types.type_to_jp)),
    "weathers": Json(@model.all_weathers.map(w => w.to_jp())),
    "fields": Json(@model.all_fields.map(f => f.to_jp())),
    "walls": Json(@model.all_walls.map(w => w.to_jp())),
    "points": {
      "champions": {
        "max_per_stat": Json(champions.max_per_stat),
        "total": Json(champions.full_budget),
      },
      "standard": {
        "max_per_stat": Json(standard.max_per_stat),
        "total": Json(standard.full_budget),
      },
    },
  }
  vocabulary.stringify()
}

///|
pub fn move_stats(input : String) -> String {
  let response : Json = try move_stats_json(input) catch {
    InputError(message) => { "ok": false, "error": Json(message) }
  } noraise {
    result => { "ok": true, "result": result }
  }
  response.stringify()
}

///|
fn move_stats_json(input : String) -> Json raise InputError {
  let root = @json.parse(input) catch {
    e => raise InputError("invalid json: " + e.to_string())
  }
  let move_ = parse_move(as_object(root, "input"))
  let resolution = @damage.resolve_stat_resolution(
    move_,
    atk_atk=1,
    atk_spa=1,
    def_def=1,
    def_spd=1,
    atk_ability="",
    def_ability="",
    critical=false,
  )
  {
    "attack": Json(stat_letter(resolution.atk_stat_kind)),
    "attack_owner": Json(
      if uses_target_attack(move_) {
        "defender"
      } else {
        "attacker"
      },
    ),
    "defense": Json(stat_letter(resolution.def_stat_kind)),
  }
}

///|
fn uses_target_attack(move_ : @model.Move) -> Bool {
  move_.name == "イカサマ"
}

///|
fn stat_letter(kind : @model.StatIndex) -> String {
  match kind {
    HP => "h"
    Atk => "a"
    Def => "b"
    SpA => "c"
    SpD => "d"
    Spe => "s"
  }
}

///|
fn optional_stat(kind : @model.StatIndex?) -> Json {
  match kind {
    Some(k) => Json(stat_letter(k))
    None => Json::null()
  }
}

///|
priv suberror InputError {
  InputError(String)
}

///|
fn calc_json(input : String) -> Json raise InputError {
  let root = @json.parse(input) catch {
    e => raise InputError("invalid json: " + e.to_string())
  }
  let o = as_object(root, "input")
  let stat_system = parse_stat_system(get_string(o, "stat_system"))
  let stat_model : @damage.StatModel = match stat_system {
    Champions => Champions
    Standard => Standard(ivs=FixedArray::make(6, 31))
  }
  let attacker = parse_side(get_object(o, "attacker"), "attacker", stat_model)
  let defender = parse_side(get_object(o, "defender"), "defender", stat_model)
  let move_ = parse_move(get_object(o, "move"))
  let critical = get_bool(o, "critical")
  let resolution = @damage.resolve_stat_resolution(
    move_,
    atk_atk=attacker.stats[1],
    atk_spa=attacker.stats[3],
    def_def=defender.stats[2],
    def_spd=defender.stats[4],
    atk_ability=attacker.ability,
    def_ability=defender.ability,
    critical~,
  )
  let attacker_stat = if uses_target_attack(move_) {
    defender.stats[stat_slot(Atk)]
  } else {
    attacker.stats[stat_slot(resolution.atk_stat_kind)]
  }
  let defender_stat = defender.stats[stat_slot(resolution.def_stat_kind)]
  let calc_input : @model.DamageCalcInput = {
    attacker: attacker.pokemon,
    defender: defender.pokemon,
    move_,
    atk_ability: attacker.ability,
    def_ability: defender.ability,
    atk_item: attacker.item,
    def_item: defender.item,
    weather: @model.weather_from_jp(get_string(o, "weather")),
    field: @model.field_from_jp(get_string(o, "field")),
    tera_type: "",
    critical,
    atk_nature: Some(attacker.nature),
    def_nature: Some(defender.nature),
    atk_stat_override: attacker_stat,
    def_stat_override: defender_stat,
    def_hp_override: if defender.dynamax {
      defender.stats[0] * 2
    } else {
      defender.stats[0]
    },
    atk_rank: attacker.rank,
    def_rank: defender.rank,
    fainted_count: 0,
    is_double: get_bool(o, "is_double"),
    stat_system,
    wall: @model.wall_from_str(get_string(o, "wall")),
    screen_pierce: false,
    atk_status_condition: attacker.status,
    def_status_condition: defender.status,
    atk_rank_up_count: attacker.rank_up_count,
    def_rank_up_count: defender.rank_up_count,
    atk_hp_num: 2,
    atk_hp_den: 2,
    def_item_removable: defender.item != "",
    multi_hit_mode: Auto,
    disguise_active: false,
    protean_consumed: false,
    incoming: None,
  }
  let result = @damage.calc_damage(calc_input)
  {
    "damages": Json(result.damages),
    "percents": Json(result.percents),
    "min": Json(result.min_damage),
    "max": Json(result.max_damage),
    "min_percent": Json(result.min_percent),
    "max_percent": Json(result.max_percent),
    "ko": Json(result.ko_text),
    "defender_hp": Json(result.defender_hp),
    "is_immune": Json(result.is_immune),
    "hits_dealt": Json(result.hits_dealt),
    "attacker_stats": Json(attacker.stats),
    "defender_stats": Json(defender.stats),
    "attacker_stat": Json(attacker_stat),
    "defender_stat": Json(defender_stat),
    "attacker_nature": Json(attacker.nature.name_ja),
    "defender_nature": Json(defender.nature.name_ja),
  }
}

///|
priv struct Side {
  pokemon : @model.Pokemon
  ability : String
  item : String
  nature : @model.Nature
  stats : FixedArray[Int32]
  rank : Int32
  rank_up_count : Int32
  status : @model.StatusCondition
  dynamax : Bool
}

///|
fn parse_side(
  o : Map[String, Json],
  label : String,
  stat_model : @damage.StatModel,
) -> Side raise InputError {
  let pokemon = parse_pokemon(get_object(o, "pokemon"), label)
  let nature = parse_nature(get_string(o, "nature"), label)
  let points = parse_points(get_array(o, "points"), label, stat_model)
  let rank = get_int(o, "rank")
  if rank < -6 || rank > 6 {
    raise InputError(label + ".rank must be within -6..6")
  }
  let rank_up_count = get_int(o, "rank_up_count")
  if rank_up_count < 0 || rank_up_count > 42 {
    raise InputError(label + ".rank_up_count must be within 0..42")
  }
  {
    pokemon,
    ability: get_string(o, "ability"),
    item: get_string(o, "item"),
    nature,
    stats: @damage.calc_all_stats_with_model(
      stat_model, pokemon, points, nature,
    ),
    rank,
    rank_up_count,
    status: @model.status_condition_from_cli_str(get_string(o, "status")),
    dynamax: get_optional_bool(o, "dynamax"),
  }
}

///|
fn parse_pokemon(
  o : Map[String, Json],
  label : String,
) -> @model.Pokemon raise InputError {
  let types = get_array(o, "types").map(t => as_string(t, label + ".types"))
  let base = get_array(o, "base").map(b => as_int(b, label + ".base"))
  if types.length() < 1 || types.length() > 2 {
    raise InputError(label + ".pokemon.types must have 1 or 2 entries")
  }
  if base.length() != 6 {
    raise InputError(label + ".pokemon.base must have 6 entries")
  }
  {
    global_no: get_string(o, "global_no"),
    name_ja: get_string(o, "name"),
    name_en: "",
    type1: types[0],
    type2: if types.length() > 1 {
      types[1]
    } else {
      ""
    },
    hp: base[0],
    atk: base[1],
    def_: base[2],
    spa: base[3],
    spd: base[4],
    spe: base[5],
    bst: base[0] + base[1] + base[2] + base[3] + base[4] + base[5],
    ability1: "",
    ability2: "",
    dream_ability: "",
    weight: get_number(o, "weight"),
    forms: [],
  }
}

///|
fn parse_nature(
  name : String,
  label : String,
) -> @model.Nature raise InputError {
  let resolved = if name == "" { "まじめ" } else { name }
  match @model.nature_from_ja(resolved) {
    Some(n) => n
    None => raise InputError(label + ".nature is unknown: " + name)
  }
}

///|
fn parse_points(
  values : Array[Json],
  label : String,
  stat_model : @damage.StatModel,
) -> FixedArray[Int32] raise InputError {
  if values.length() != 6 {
    raise InputError(label + ".points must have 6 entries")
  }
  let limits = stat_model.limits()
  let points = FixedArray::make(6, 0)
  let mut total = 0
  for i, v in values {
    let p = as_int(v, label + ".points")
    if p < 0 || p > limits.max_per_stat {
      raise InputError(
        label +
        ".points[" +
        i.to_string() +
        "] must be within 0.." +
        limits.max_per_stat.to_string(),
      )
    }
    points[i] = p
    total = total + p
  }
  if total > limits.full_budget {
    raise InputError(
      label + ".points total exceeds " + limits.full_budget.to_string(),
    )
  }
  points
}

///|
fn parse_move(o : Map[String, Json]) -> @model.Move raise InputError {
  let ailment = get_string(o, "ailment")
  let ailment_chance = get_int(o, "ailment_chance")
  let status_effect = match @model.status_kind_from_jp(ailment) {
    Some(kind) =>
      Some(
        (
          kind,
          if ailment_chance <= 0 || ailment_chance > 100 {
            100
          } else {
            ailment_chance
          },
        ),
      )
    None => None
  }
  {
    name: get_string(o, "name"),
    type_: get_string(o, "type"),
    category: @model.category_from_jp(get_string(o, "category")),
    power: get_int(o, "power"),
    accuracy: 100,
    pp: 0,
    learn_method: "",
    priority: 0,
    stat_effects: [],
    status_effect,
    recoil_num: 0,
    recoil_den: 1,
    self_ko: false,
    recharge: false,
    healing: None,
    weather_set: None,
    field_set: None,
    flinch_chance: get_int(o, "flinch_chance"),
    confusion_chance: get_int(o, "confusion_chance"),
  }
}

///|
fn parse_stat_system(s : String) -> @model.StatSystem raise InputError {
  match s {
    "champions" => Champions
    "standard" => Standard
    _ => raise InputError("stat_system must be champions or standard")
  }
}

///|
fn stat_slot(kind : @model.StatIndex) -> Int32 {
  match kind {
    HP => 0
    Atk => 1
    Def => 2
    SpA => 3
    SpD => 4
    Spe => 5
  }
}

///|
fn as_object(j : Json, label : String) -> Map[String, Json] raise InputError {
  match j {
    Object(m) => m
    _ => raise InputError(label + " must be an object")
  }
}

///|
fn as_string(j : Json, label : String) -> String raise InputError {
  match j {
    String(s) => s
    _ => raise InputError(label + " must be a string")
  }
}

///|
fn as_int(j : Json, label : String) -> Int32 raise InputError {
  match j {
    Number(n, ..) => n.to_int()
    _ => raise InputError(label + " must be a number")
  }
}

///|
fn require(o : Map[String, Json], key : String) -> Json raise InputError {
  match o.get(key) {
    Some(v) => v
    None => raise InputError("missing field: " + key)
  }
}

///|
fn get_object(
  o : Map[String, Json],
  key : String,
) -> Map[String, Json] raise InputError {
  as_object(require(o, key), key)
}

///|
fn get_array(
  o : Map[String, Json],
  key : String,
) -> Array[Json] raise InputError {
  match require(o, key) {
    Array(xs) => xs
    _ => raise InputError(key + " must be an array")
  }
}

///|
fn get_string(o : Map[String, Json], key : String) -> String raise InputError {
  as_string(require(o, key), key)
}

///|
fn get_int(o : Map[String, Json], key : String) -> Int32 raise InputError {
  as_int(require(o, key), key)
}

///|
fn get_number(o : Map[String, Json], key : String) -> Double raise InputError {
  match require(o, key) {
    Number(n, ..) => n
    _ => raise InputError(key + " must be a number")
  }
}

///|
fn get_optional_bool(
  o : Map[String, Json],
  key : String,
) -> Bool raise InputError {
  match o.get(key) {
    None => false
    Some(True) => true
    Some(False) => false
    Some(_) => raise InputError(key + " must be a boolean")
  }
}

///|
fn get_bool(o : Map[String, Json], key : String) -> Bool raise InputError {
  match require(o, key) {
    True => true
    False => false
    _ => raise InputError(key + " must be a boolean")
  }
}
