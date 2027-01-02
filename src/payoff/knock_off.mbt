///|
/// はたきおとす (Knock Off) の持ち物判定。Showdown `knockoff` の 2 段に合わせる。
///
/// 威力 1.5 倍は受け手の持ち物そのものが剥がせるかだけで決まる (item 単体の
/// TakeItem。ねんちゃくは見ない)。剥がしは受け手の特性を含めて決まり、
/// ねんちゃくは止める。かたやぶり / ターボブレイズ / テラボルテージ は受け手の
/// 特性を無視するので止まらない。
///
/// 持ち主の種族に対応するメガストーンは剥がせない。種族の違う持ち主のメガストーンは剥がせる
/// (Showdown の onTakeItem と同じ分岐。種族は `global_no`、無ければ名前から引いた番号で比べる)。

///|
pub fn is_knock_off(move_name : String) -> Bool {
  move_name == "はたきおとす"
}

///|
/// メガストーン (champions.db items の category 8、85 件) が指す種族の全国図鑑番号。
/// メガストーン以外は "" を返す。
fn mega_stone_species(item : String) -> String {
  match item {
    "フシギバナイト" => "0003"
    "リザードナイトＸ" => "0006"
    "リザードナイトＹ" => "0006"
    "カメックスナイト" => "0009"
    "スピアナイト" => "0015"
    "ピジョットナイト" => "0018"
    "ライチュウナイトＸ" => "0026"
    "ライチュウナイトＹ" => "0026"
    "ピクシナイト" => "0036"
    "フーディナイト" => "0065"
    "ウツボットナイト" => "0071"
    "ヤドランナイト" => "0080"
    "ゲンガナイト" => "0094"
    "ガルーラナイト" => "0115"
    "スターミナイト" => "0121"
    "カイロスナイト" => "0127"
    "ギャラドスナイト" => "0130"
    "プテラナイト" => "0142"
    "カイリュナイト" => "0149"
    "メガニウムナイト" => "0154"
    "オーダイルナイト" => "0160"
    "デンリュウナイト" => "0181"
    "ハガネールナイト" => "0208"
    "ハッサムナイト" => "0212"
    "ヘラクロスナイト" => "0214"
    "エアームドナイト" => "0227"
    "ヘルガナイト" => "0229"
    "バンギラスナイト" => "0248"
    "ジュカインナイト" => "0254"
    "バシャーモナイト" => "0257"
    "ラグラージナイト" => "0260"
    "サーナイトナイト" => "0282"
    "ヤミラミナイト" => "0302"
    "クチートナイト" => "0303"
    "ボスゴドラナイト" => "0306"
    "チャーレムナイト" => "0308"
    "ライボルトナイト" => "0310"
    "サメハダナイト" => "0319"
    "バクーダナイト" => "0323"
    "チルタリスナイト" => "0334"
    "ジュペッタナイト" => "0354"
    "チリーンナイト" => "0358"
    "アブソルナイト" => "0359"
    "アブソルナイトＺ" => "0359"
    "オニゴーリナイト" => "0362"
    "ボーマンダナイト" => "0373"
    "メタグロスナイト" => "0376"
    "ラティアスナイト" => "0380"
    "ラティオスナイト" => "0381"
    "ムクホークナイト" => "0398"
    "ミミロップナイト" => "0428"
    "ガブリアスナイト" => "0445"
    "ガブリアスナイトＺ" => "0445"
    "ルカリオナイト" => "0448"
    "ルカリオナイトＺ" => "0448"
    "ユキノオナイト" => "0460"
    "エルレイドナイト" => "0475"
    "ユキメノコナイト" => "0478"
    "ヒードラナイト" => "0485"
    "エンブオナイト" => "0500"
    "ドリュウズナイト" => "0530"
    "タブンネナイト" => "0531"
    "ペンドラナイト" => "0545"
    "ズルズキナイト" => "0560"
    "シビルドナイト" => "0604"
    "シャンデラナイト" => "0609"
    "ゴルーグナイト" => "0623"
    "ブリガロナイト" => "0652"
    "マフォクシナイト" => "0655"
    "ゲッコウガナイト" => "0658"
    "カエンジシナイト" => "0668"
    "ニャオニクスナイト" => "0678"
    "カラマネナイト" => "0687"
    "ガメノデスナイト" => "0689"
    "ドラミドナイト" => "0691"
    "ルチャブルナイト" => "0701"
    "ケケンカニナイト" => "0740"
    "グソクムシャナイト" => "0768"
    "ジジーロナイト" => "0780"
    "タイレーツナイト" => "0870"
    "スコヴィラナイト" => "0952"
    "キラフロルナイト" => "0970"
    "シャリタツナイト" => "0978"
    "セグレイブナイト" => "0998"
    "フラエッテナイト" => "0670"
    _ => ""
  }
}

///|
/// 持ち主が自分の種族に使うメガストーン。Showdown の onTakeItem と同じく種族だけで決まり、
/// `mega_form` の有無や mega 後の名前には依らない。select 入力は `global_no` に既定値 "0000"
/// を入れるので、番号が無いときは名前 (基本形・mega 後・`mega_form`) から種族を引く。
fn is_own_mega_stone(holder : Combatant) -> Bool {
  let stone = mega_stone_species(holder.item)
  if stone == "" {
    return false
  }
  let global_no = holder.pokemon.global_no
  if global_no != "" && global_no != "0000" {
    return stone == global_no
  }
  stone == holder_species_from_names(holder)
}

///|
/// 名前から引いた持ち主の種族番号。どの名前も引けなければ "" を返し、石は剥がせる側に倒れる。
fn holder_species_from_names(holder : Combatant) -> String {
  let by_base = mega_species_by_name(holder.pokemon.name_ja)
  if by_base != "" {
    return by_base
  }
  match holder.mega_form {
    Some(m) => mega_species_by_name(m.name_ja)
    None => ""
  }
}

///|
/// 持ち物があり、持ち主のメガストーンではない。消費済みの持ち物は呼び出し側で
/// 空にしてある (`live_roster` / `damage_cache_layer`)。
pub fn knock_off_can_take(c : Combatant) -> Bool {
  c.item != "" && !is_own_mega_stone(c)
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
pub fn slot_item_now(
  base_item : String,
  consumed : Array[Bool],
  item_override : Array[String?],
  slot : Int,
) -> String {
  if slot < consumed.length() && consumed[slot] {
    return ""
  }
  if slot < item_override.length() {
    match item_override[slot] {
      Some(x) => return x
      None => ()
    }
  }
  base_item
}

///|
/// 消費済みの持ち物を空に、移された持ち物を差し替えた名簿。どれも無ければ同じ配列を返す。
/// 剥がし・木の実などで消費したスロットの持ち物は、以後どの読み手にも無いものとして見える。
pub fn live_roster(
  team : Array[Combatant],
  consumed : Array[Bool],
  item_override? : Array[String?] = [],
) -> Array[Combatant] {
  let mut changed = false
  for i in 0..<team.length() {
    if slot_item_now(team[i].item, consumed, item_override, i) != team[i].item {
      changed = true
    }
  }
  if !changed {
    return team
  }
  let out : Array[Combatant] = []
  for i in 0..<team.length() {
    let item = slot_item_now(team[i].item, consumed, item_override, i)
    if item == team[i].item {
      out.push(team[i])
    } else {
      out.push({ ..team[i], item })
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
