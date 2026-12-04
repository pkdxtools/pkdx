///|
/// Shared fixtures for payoff tests. Built on the same idiom as
/// `damage/test_helpers_test.mbt` but specialised for `Combatant`.
fn mk_pokemon(
  name : String,
  type1 : String,
  type2 : String,
  hp : Int,
  atk : Int,
  def_ : Int,
  spa : Int,
  spd : Int,
  spe : Int,
) -> @model.Pokemon {
  {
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
}

///|
fn mk_move(
  name : String,
  type_ : String,
  category : @model.MoveCategory,
  power : Int,
  priority? : Int = 0,
  stat_effects? : Array[@model.StatEffect] = [],
  status_effect? : (@model.StatusKind, Int)? = None,
  accuracy? : Int = 100,
  recoil_num? : Int = 0,
  recoil_den? : Int = 1,
  self_ko? : Bool = false,
  recharge? : Bool = false,
  healing? : @model.HealingEffect? = None,
  weather_set? : @model.Weather? = None,
  field_set? : @model.Field? = None,
) -> @model.Move {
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
    flinch_chance: 0,
    confusion_chance: 0,
  }
}

///|
fn mk_combatant(
  pokemon : @model.Pokemon,
  moves : Array[@model.Move],
  ability? : String = "",
  item? : String = "",
  tera_type? : String = "",
  mega_form? : @model.MegaForm? = None,
  nature? : @model.Nature? = None,
  stat_points? : Array[Int]? = None,
  actual_stats? : Array[Int]? = None,
  ivs? : Array[Int]? = None,
) -> @payoff.Combatant {
  {
    pokemon,
    moves,
    ability,
    item,
    tera_type,
    stat_system: @model.Standard,
    mega_form,
    nature,
    stat_points,
    actual_stats,
    ivs,
    gender: @payoff.Gender::Unknown,
  }
}
