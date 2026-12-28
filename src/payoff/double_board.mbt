///|
/// ダブルの天候とフィールド。ダメージ倍率・砂ダメージ・乾燥肌・グラス回復・
/// 状態異常の防止・サイコの先制防止はシングルの関数を呼ぶ。
///
/// 持続はシングルと同じ 5 ターン。あついいわ / しめったいわ / さらさらいわ /
/// つめたいいわ / グランドコートは延長しない。
/// ノーてんき・エアロック・こだいかっせいとクォークチャージの素早さ・
/// はなふぶき・てんきや・すながくれの命中は入れない。
///
/// 先発にも控えにも、天候かフィールドを起こす技か特性が無いときは
/// `board_live = 0`。ダメージキャッシュ・素早さ・状態・ターン終了は
/// その整数が 0 のあいだ既存の経路だけを通る。

///|
const BOARD_TURNS : Int = 5

///|
priv struct DoubleBoardKey {
  base : DoubleMeanKey
  weather : Int
  field : Int
  wall : Int
} derive(Eq, Hash)

///|
fn ability_summons_weather(ability : String) -> @model.Weather? {
  match ability {
    "あめふらし" => Some(@model.Weather::Rain)
    "ひでり" => Some(@model.Weather::Sun)
    "すなおこし" => Some(@model.Weather::Sand)
    "ゆきふらし" => Some(@model.Weather::Snow)
    _ => None
  }
}

///|
fn ability_summons_field(ability : String) -> @model.Field? {
  match ability {
    "エレキメイカー" => Some(@model.Field::Electric)
    "グラスメイカー" => Some(@model.Field::Grassy)
    "ミストメイカー" => Some(@model.Field::Misty)
    "サイコメイカー" => Some(@model.Field::Psychic)
    _ => None
  }
}

///|
fn move_sets_board(mv : @model.Move) -> Bool {
  match mv.weather_set {
    Some(_) => true
    None =>
      match mv.field_set {
        Some(_) => true
        None => false
      }
  }
}

///|
fn combatant_sets_board(c : Combatant) -> Bool {
  match ability_summons_weather(c.ability) {
    Some(_) => return true
    None => ()
  }
  match ability_summons_field(c.ability) {
    Some(_) => return true
    None => ()
  }
  for mv in c.moves {
    if move_sets_board(mv) {
      return true
    }
  }
  false
}

///|
fn roster_board_live(my : Array[Combatant], opp : Array[Combatant]) -> Int {
  for mon in my {
    if combatant_sets_board(mon) {
      return 1
    }
  }
  for mon in opp {
    if combatant_sets_board(mon) {
      return 1
    }
  }
  0
}

///|
fn weather_code(w : @model.Weather) -> Int {
  match w {
    @model.Weather::None => 0
    @model.Weather::Sun => 1
    @model.Weather::Rain => 2
    @model.Weather::Sand => 3
    @model.Weather::Snow => 4
  }
}

///|
fn field_code(f : @model.Field) -> Int {
  match f {
    @model.Field::None => 0
    @model.Field::Electric => 1
    @model.Field::Grassy => 2
    @model.Field::Misty => 3
    @model.Field::Psychic => 4
  }
}

///|
/// `board_live = 0` のメモキーは 0。天候がある探索だけ中身を詰める。
fn pack_board(s : DoubleFieldHp) -> Int {
  if s.board_live == 0 {
    return 0
  }
  weather_code(s.weather) * 4096 +
  s.weather_turns * 256 +
  field_code(s.field) * 16 +
  s.field_turns
}

///|
fn board_speed(ability : String, weather : @model.Weather, spe : Int) -> Int {
  let boost = match weather {
    @model.Weather::Rain => ability == "すいすい"
    @model.Weather::Sun => ability == "ようりょくそ"
    @model.Weather::Sand => ability == "すなかき"
    @model.Weather::Snow => ability == "ゆきかき"
    @model.Weather::None => false
  }
  if boost {
    spe * 2
  } else {
    spe
  }
}

///|
fn board_faster(
  state : DoubleFieldHp,
  a : Int,
  b : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Bool {
  let sa = double_speed_now(state, slot_of_index(a), mon_at(state, a, my, opp))
  let sb = double_speed_now(state, slot_of_index(b), mon_at(state, b, my, opp))
  if sa != sb {
    sa > sb
  } else {
    a < b
  }
}

///|
fn summon_from(state : DoubleFieldHp, ability : String) -> Unit {
  match ability_summons_weather(ability) {
    Some(w) => {
      state.weather = w
      state.weather_turns = BOARD_TURNS
    }
    None => ()
  }
  match ability_summons_field(ability) {
    Some(f) => {
      state.field = f
      state.field_turns = BOARD_TURNS
    }
    None => ()
  }
}

///|
/// 登場フラグは消さない。いかくの順番は `order_entrants` のまま。
/// 速い方から書き、遅い方が残る。同速はスロット番号が大きい方が残る。
/// 素早さは今の天候とまひを含む。メガでは呼ばない。
fn fire_board_on_entry(
  state : DoubleFieldHp,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  if state.board_live == 0 {
    return
  }
  let raw : Array[Int] = []
  let n = if state.entered.length() < 4 { state.entered.length() } else { 4 }
  for i in 0..<n {
    if state.entered[i] != 0 && hp_at(state, slot_of_index(i)) > 0 {
      let mon = mon_at(state, i, my, opp)
      match ability_summons_weather(mon.ability) {
        Some(_) => raw.push(i)
        None =>
          match ability_summons_field(mon.ability) {
            Some(_) => raw.push(i)
            None => ()
          }
      }
    }
  }
  let mut order : Array[Int] = []
  for a in raw {
    let mut i = 0
    while i < order.length() && board_faster(state, order[i], a, my, opp) {
      i = i + 1
    }
    let next : Array[Int] = []
    for j in 0..<i {
      next.push(order[j])
    }
    next.push(a)
    for j in i..<order.length() {
      next.push(order[j])
    }
    order = next
  }
  for idx in order {
    summon_from(state, mon_at(state, idx, my, opp).ability)
  }
}

///|
fn commit_board_move(state : DoubleFieldHp, mv : @model.Move) -> Unit {
  match mv.weather_set {
    Some(w) => {
      state.weather = w
      state.weather_turns = BOARD_TURNS
    }
    None => ()
  }
  match mv.field_set {
    Some(f) => {
      state.field = f
      state.field_turns = BOARD_TURNS
    }
    None => ()
  }
}

///|
fn board_blocks_priority(
  state : DoubleFieldHp,
  actor : DoubleActor,
  target : @doubles.DoubleSlot,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Bool {
  if state.board_live == 0 || actor.priority <= 0 {
    return false
  }
  let origin = live_slot(state, actor)
  if slot_index(origin) == slot_index(target) {
    return false
  }
  let atk = battle_mon(state, actor.is_me, actor.squad, my, opp)
  let def = defender_of(state, target, my, opp)
  psychic_blocks_priority(
    state.field, actor.priority, def, false, attacker_ability=atk.ability,
  )
}

///|
fn board_blocks_helping(
  state : DoubleFieldHp,
  actor : DoubleActor,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Bool {
  if state.board_live == 0 {
    return false
  }
  match actor.chosen {
    None => false
    Some(slot) => board_blocks_priority(state, actor, slot, my, opp)
  }
}

///|
fn board_ability_residual(
  hps : Array[Int],
  mon : Combatant,
  max_hp : Int,
  weather : @model.Weather,
) -> Unit {
  match weather {
    @model.Weather::Rain =>
      if mon.ability == "あめうけざら" {
        add_hp_capped(hps, 0, max_hp / 16, max_hp)
      }
    @model.Weather::Snow =>
      if mon.ability == "アイスボディ" {
        add_hp_capped(hps, 0, max_hp / 16, max_hp)
      }
    @model.Weather::Sun =>
      if mon.ability == "サンパワー" {
        sub_hp_floor0(hps, 0, max_hp / 8)
      }
    _ => ()
  }
}

///|
/// たべのこしの前。砂・乾燥肌はシングルの EOT と同じ関数。
fn apply_board_residuals(
  state : DoubleFieldHp,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  let slots = [
    @doubles.MyLeft, @doubles.MyRight, @doubles.FoeLeft, @doubles.FoeRight,
  ]
  for slot in slots {
    let hp = hp_at(state, slot)
    if hp <= 0 {
      continue
    }
    let mon = defender_of(state, slot, my, opp)
    let hps = [hp]
    let team = [mon]
    let megaed = [false]
    let max_hp = combatant_max_hp(mon)
    apply_sand_damage_active(0, hps, team, megaed, max_hp, state.weather)
    apply_dry_skin_weather_active(0, hps, team, megaed, max_hp, state.weather)
    board_ability_residual(hps, mon, max_hp, state.weather)
    set_hp(state, slot, hps[0])
  }
}

///|
fn tick_board(state : DoubleFieldHp) -> Unit {
  if state.weather_turns > 0 {
    let dec = state.weather_turns - 1
    if dec <= 0 {
      state.weather = @model.Weather::None
      state.weather_turns = 0
    } else {
      state.weather_turns = dec
    }
  }
  if state.field_turns > 0 {
    let dec = state.field_turns - 1
    if dec <= 0 {
      state.field = @model.Field::None
      state.field_turns = 0
    } else {
      state.field_turns = dec
    }
  }
}

///|
fn board_cached_hit(
  cache : DoubleEvalCache,
  atk : Combatant,
  def : Combatant,
  mv : @model.Move,
  stage : Int,
  def_stage : Int,
  atk_burn : Bool,
  weather : @model.Weather,
  field : @model.Field,
  atk_flash? : Int = 0,
  crit? : Int = -1,
  wall? : @model.Wall = @model.Wall::NoWall,
) -> DoubleCachedHit {
  let key : DoubleBoardKey = {
    base: mean_cache_key(
      atk, def, mv, stage, def_stage, burn_bit(atk_burn), atk_flash, crit,
    ),
    weather: weather_code(weather),
    field: field_code(field),
    wall: wall_id(wall),
  }
  match cache.board.get(key) {
    Some(v) => v
    None => {
      let v = double_hit_parts(
        atk, def, mv, stage, def_stage, atk_burn, weather~, field~, crit~, wall~,
      )
      cache.board[key] = v
      v
    }
  }
}
