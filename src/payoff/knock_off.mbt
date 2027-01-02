///|
/// はたきおとす (Knock Off) の持ち物判定。Showdown `knockoff` の 2 段に合わせる。
///
/// 威力 1.5 倍は受け手の持ち物そのものが剥がせるかだけで決まる (item 単体の
/// TakeItem。ねんちゃくは見ない)。剥がしは受け手の特性を含めて決まり、
/// ねんちゃくは止める。かたやぶり / ターボブレイズ / テラボルテージ は受け手の
/// 特性を無視するので止まらない。
///
/// 持ち主が自分のメガシンカに使うメガストーン (`mega_form` が `Some`) は剥がせない。
/// 種族の違う持ち主のメガストーンは剥がせる (Showdown の onTakeItem と同じ分岐)。

///|
pub fn is_knock_off(move_name : String) -> Bool {
  move_name == "はたきおとす"
}

///|
/// 持ち物があり、持ち主のメガストーンではない。消費済みの持ち物は呼び出し側で
/// 空にしてある (`live_roster` / `damage_cache_layer`)。
pub fn knock_off_can_take(c : Combatant) -> Bool {
  if c.item == "" {
    return false
  }
  match c.mega_form {
    Some(_) => false
    None => true
  }
}

///|
/// 1.5 倍の条件。受け手の持ち物が剥がせるとき (特性は見ない)。はたきおとす以外は false。
pub fn knock_off_boosts(mv : @model.Move, dfn : Combatant) -> Bool {
  is_knock_off(mv.name) && knock_off_can_take(dfn)
}

///|
fn breaks_holder_ability(atk_ability : String) -> Bool {
  atk_ability == "かたやぶり" ||
  atk_ability == "ターボブレイズ" ||
  atk_ability == "テラボルテージ"
}

///|
/// 受け手の持ち物を剥がせるか。`def` は受け手の有効な組み合わせ (特性は mega 後の値)。
pub fn knock_off_removes(def : Combatant, atk_ability : String) -> Bool {
  knock_off_can_take(def) &&
  (def.ability != "ねんちゃく" || breaks_holder_ability(atk_ability))
}

///|
/// 消費済みの持ち物を空にした名簿。消費済みの持ち物が無ければ同じ配列を返す。
/// 剥がし・木の実などで消費したスロットの持ち物は、以後どの読み手にも無いものとして見える。
pub fn live_roster(
  team : Array[Combatant],
  consumed : Array[Bool],
) -> Array[Combatant] {
  let mut any = false
  for i in 0..<team.length() {
    if i < consumed.length() && consumed[i] && team[i].item != "" {
      any = true
    }
  }
  if !any {
    return team
  }
  let out : Array[Combatant] = []
  for i in 0..<team.length() {
    let c = team[i]
    if i < consumed.length() && consumed[i] && c.item != "" {
      out.push({ ..c, item: "" })
    } else {
      out.push(c)
    }
  }
  out
}

///|
/// 命中後の剥がしを 1 葉に適用する。使用者が生きていて、受け手のスロットの持ち物が
/// まだ残っていて剥がせるときだけ受け手の消費フラグを立てる。命中で既に消費済み
/// (木の実・タスキ等) なら何もしない。
fn knock_off_leaf(
  s : SwitchingGameState,
  attacker_is_me : Bool,
  attacker_slot : Int,
  defender_slot : Int,
  def : Combatant,
  atk_ability : String,
) -> SwitchingGameState {
  let atk_hps = if attacker_is_me { s.my_hps } else { s.opp_hps }
  let def_consumed = if attacker_is_me {
    s.opp_item_consumed
  } else {
    s.my_item_consumed
  }
  if attacker_slot < 0 ||
    attacker_slot >= atk_hps.length() ||
    atk_hps[attacker_slot] <= 0 {
    return s
  }
  if defender_slot < 0 ||
    defender_slot >= def_consumed.length() ||
    def_consumed[defender_slot] {
    return s
  }
  if !knock_off_removes(def, atk_ability) {
    return s
  }
  let next = def_consumed.copy()
  next[defender_slot] = true
  if attacker_is_me {
    { ..s, opp_item_consumed: next }
  } else {
    { ..s, my_item_consumed: next }
  }
}

///|
/// はたきおとすの命中後の剥がし。呼び出し側は命中した葉 (みがわり・まもる・外れは
/// 渡さない) だけを渡す。それ以外の技では葉をそのまま返す。
pub fn knock_off_after_hit_leaves(
  leaves : Array[(Double, SwitchingGameState)],
  attacker_is_me : Bool,
  attacker_slot : Int,
  defender_slot : Int,
  def : Combatant,
  atk_ability : String,
  mv : @model.Move,
) -> Array[(Double, SwitchingGameState)] {
  if !is_knock_off(mv.name) {
    return leaves
  }
  let out : Array[(Double, SwitchingGameState)] = []
  for leaf in leaves {
    out.push(
      (
        leaf.0,
        knock_off_leaf(
          leaf.1,
          attacker_is_me,
          attacker_slot,
          defender_slot,
          def,
          atk_ability,
        ),
      ),
    )
  }
  out
}

///|
/// MC の命中後の剥がし。受け手の HP が減ったときだけ命中とみなす。みがわり・まもる・
/// 外れ・無効は HP が変わらないので剥がさない。使用者が倒れていれば剥がさない。
pub fn knock_off_mc_after_hit(
  mv : @model.Move,
  def_before : Int,
  def_after : Int,
  atk_hp : Int,
  atk_ability : String,
  defender : Combatant,
  def_consumed : Array[Bool],
  def_slot : Int,
) -> Unit {
  if !is_knock_off(mv.name) || def_after >= def_before || atk_hp <= 0 {
    return
  }
  if def_slot < 0 || def_slot >= def_consumed.length() || def_consumed[def_slot] {
    return
  }
  if knock_off_removes(defender, atk_ability) {
    def_consumed[def_slot] = true
  }
}
