///|
/// ダブルの 1 ターン評価。シングルの `SwitchingGameState` / `transition_with_cache`
/// は使わない。ダメージは `build_input_with_ranks` を使い、両側の段階を読む。
///
/// 解決順: 交代を先に行い、その後に技を優先度の高い順、同優先度は素早さの速い順。
/// 優先度はターン開始時の `effective_priority`（いたずらごころ / はやてのつばさ）。
/// 素早さは Lv50 の実数値 (`combatant_speed`) にランク (`effective_speed`)、
/// 未消費のこだわりスカーフを掛け、まひならさらに 1/2 する。メガシンカは
/// 交代のあと、いかくとこの値を読む前に確定する（`double_mega.mbt`）。
/// 行動順はその時点の値でターン中固定する。
/// 同優先度かつ同素早さは、シングルが 2 者の両順序を 0.5 ずつ平均するのと同じく、
/// その同速グループの全順列を等確率で平均する。
/// 値は状態ではなく終端値の平均。
///
/// ダメージは `build_input_with_ranks` の結果に `is_double: true` だけを足して
/// `calc_damage` し（攻撃側の段階は `stage_for_move`、防御側の段階は目標スロットの
/// 体について `def_stage_for_move`）、16 ロールと連続技 variant はシングルと同じ
/// `weighted_mean_floor` で 1 つの整数にする。命中は `accuracy/100` でその整数を
/// 入れる枝と 0 の枝に分け、終端値を確率で平均する（ダメージに命中率を掛けて
/// から 1 回引くのではない）。命中率は Showdown `hitStepAccuracy` で、
/// 攻撃側スロットの命中ランクと防御側スロットの回避ランクを読む。範囲は対象ごと。
///
/// target 0 で選んだ相手がすでにひんしのときは、生きている相手が 1 体ならそこへ
/// 振り替える。champout `50e7233` の `wazatarget.json` / `btl_target_select.json`
/// は範囲の名前だけで、ひんし時の振り替え文は無い。Showdown `Battle#getTarget` /
/// `getRandomTarget`（doubles は `randomFoe`）に合わせる。相手が残っていなければ
/// 当たらない。target 1 で味方がひんしのときは自分へ（Showdown、Gen5 以外）。
/// target 2 / 14 のひんしの味方へは振り替えない。
///
/// 終端はシングルの turn_limit 終端と同じ式。片方の 4 体が全員ひんしなら ±1。
/// そうでなければ `(my_ratio - opp_ratio) / 2` を [-1, 1] に収める。分母は
/// `combatant_max_hp`。この経路は 1 ターンでその終端を返す。`eval_turn` の終端関数は
/// ここへ HP 比を渡す。`double_rollout` は同じ解決のあと、その状態から
/// ロールアウトした値を渡す。終端関数は HP を書き換えない。
///
/// まもる・てだすけ・ワイドガード・ファストガード・こらえる・サイドチェンジは
/// `double_guard.mbt`。優先度は技の `priority` を `effective_priority` に通す。
/// 名前では上書きしない。1 ターン評価の直前の連続使用は
/// `scripted_value_and_hp_stall` の `opening_stall`（自陣左、自陣右、相手左、
/// 相手右）と `opening_switch`（サイドチェンジ専用のカウンタ）。空なら全員 0。
///
/// このゆびとまれ・いかりのこなといかくは `double_entry.mbt`。優先度は技の
/// `priority` を `effective_priority` に通す。ランクはスロットの
/// `[A, B, C, D, S, Acc, Eva]`。
/// ダメージの攻撃側段階は、その技が参照する能力だけを渡す。
/// サイドチェンジのあと、このゆびとまれの引きつけ先は使った体を追う。
///
/// 状態異常（やけど・どく・もうどく・まひ・ねむり・こおり）は `double_status.mbt`。
/// 付与・無効・行動不能・ターン終了ダメージはシングルの関数を使う。
/// ダメージ技の追加効果で入る状態異常は、確率 1 と変化技は常に枝を分ける。
/// 確率が 1 未満の追加効果は、呼び出し側が `branch_secondary` を渡したときだけ
/// 枝を分ける。範囲の対象ごとに独立。
///
/// 割合反動・自滅・吸収・自分への変化回復は `double_self.mbt`。
/// ひらいしんの引きつけと無効・特攻 +1 は `double_entry.mbt`。
/// 設置の設置・積層・登場時の発動は `double_hazard.mbt`。壁は `double_screen.mbt`。
/// ひるみと能力ランク変化は `double_effect.mbt`。
/// こんらん・メロメロ・あくびは `double_volatile.mbt`。
/// 天候とフィールドは `double_board.mbt`。起点が先発にも控えにも無い入力は
/// `board_live = 0` で、ダメージ・素早さ・状態・ターン終了の追加判定に入らない。
/// バインドは `double_bind.mbt`。技が無い入力は `bind_live = 0`。
/// こうそくスピンとキラースピンは命中で自分のバインドも外す。やどりぎのタネは無い。
/// 残り HP 比例の威力は `hp_live = 0` のとき威力を書き換えない。
/// 本文に百分率がある能力変化は `stat_live`。無い入力は枝を分けない。
/// テクスチャーは `type_live`。テクスチャー２は最後の技タイプが無いので入れない。
/// よびみずの引きつけは `drain_live`。ひらいしんと同じ経路。無い入力は判定しない。
/// もらいび状態は `flash_live`。無い入力は判定しない。引き寄せも特攻上昇も無い。
/// 入れないもの: ばけのかわ、
/// てんのめぐみ（tokusei に無い）、接触特性、
/// 最大 HP 反動、
/// わるあがきの反動、やどりぎのタネ、いたみわけ、ねがいごと。
/// キングシールドの攻撃低下、トーチカのどく、2 ターン技の溜め（ゴーストダイブも含めて
/// 溜めずにそのターンに撃つ）、ほろびのうたは入れない。
/// L2 ディスクには書かない。

///|
priv struct DoubleActor {
  is_me : Bool
  squad : Int
  slot : @doubles.DoubleSlot
  move_idx : Int
  target_code : Int
  chosen : @doubles.DoubleSlot?
  priority : Int
  speed : Int
  // 命中後自己交代の行き先 squad。交代しない行動は -1。
  pivot_squad : Int
}

///|
priv struct DoubleFieldHp {
  pos : Array[Int]
  my_hp : Array[Int]
  opp_hp : Array[Int]
  my_status : Array[Int]
  opp_status : Array[Int]
  stall : Array[Int]
  shield : Array[Int]
  wide : Array[Int]
  fast : Array[Int]
  hand : Array[Int]
  broken : Array[Int]
  endure : Array[Int]
  sw_stall : Array[Int]
  sw_held : Array[Int]
  ranks : Array[Int]
  entered : Array[Int]
  follow : Array[Int]
  rage : Array[Int]
  follow_at : Array[Int]
  rage_at : Array[Int]
  draw_clock : Array[Int]
  my_mega : Array[Int]
  opp_mega : Array[Int]
  hazards : Array[Int]
  hazard_in : Array[Int]
  hazard_live : Int
  screens : Array[Int]
  screen_live : Int
  mut flinched : Int
  effect_live : Int
  mut fresh : Int
  fresh_live : Int
  vol_live : Int
  mut confusion : Int
  mut attract : Int
  mut used_item : Int
  item_live : Int
  item_moved : Array[String]
  board_live : Int
  mut weather : @model.Weather
  mut weather_turns : Int
  mut field : @model.Field
  mut field_turns : Int
  herb_live : Int
  bind_live : Int
  drain_live : Int
  flash_live : Int
  mut flash : Int
  mut bind : Int
  mut bind_src : Int
  hp_live : Int
  stat_live : Int
  type_live : Int
  mut type_lock : Int
  // 急所の揮発ブースト（場のスロット 0..3、ランクと同じ添字）。きあいだめ = 2、
  // ドラゴンエール = 1 か 2（隣接の味方が受け手）。交代で出ていく側は 0 に戻す。
  crit : Array[Int]
  // 反動待ちの squad bit（double_recharge.mbt）。`recharge` は今のターン行動不可、
  // `recharge_next` は今のターンに命中した分（ターン末に `recharge` へ移す）。
  mut recharge : Int
  mut recharge_next : Int
  // 今のターン中に、反動技が無効でなく守られずに命中したか（使用者が生存していれば付く）。
  mut recharge_hit : Int
  // 今の行動で、自己交代技が無効でなく守られずに命中したか。
  mut pivot_hit : Int
  // みがわりの残り HP（場のスロット 0..3、`slot_index`）。使用・吸収・交代で変わる。
  // `sub_live = 0` の入力は書かない（コピーも共有する）。
  sub : Array[Int]
  sub_live : Int
}

///|
///|
/// ダメージ平均のキャッシュキー。文字列を連結せず、既存の文字列参照と
/// 数値だけを持つ。`double_move_mean` が読む項目に揃える。
priv struct DoubleMeanKey {
  atk_name : String
  atk_t1 : String
  atk_t2 : String
  atk_hp : Int
  atk_atk : Int
  atk_def : Int
  atk_spa : Int
  atk_spd : Int
  atk_spe : Int
  atk_weight : Double
  atk_ability : String
  atk_item : String
  atk_tera : String
  atk_sys : Int
  atk_nature : String
  atk_s0 : Int
  atk_s1 : Int
  atk_s2 : Int
  atk_s3 : Int
  atk_s4 : Int
  atk_s5 : Int
  def_name : String
  def_t1 : String
  def_t2 : String
  def_hp : Int
  def_atk : Int
  def_def : Int
  def_spa : Int
  def_spd : Int
  def_spe : Int
  def_weight : Double
  def_ability : String
  def_item : String
  def_tera : String
  def_sys : Int
  def_nature : String
  def_s0 : Int
  def_s1 : Int
  def_s2 : Int
  def_s3 : Int
  def_s4 : Int
  def_s5 : Int
  mv_name : String
  mv_type : String
  mv_cat : Int
  mv_power : Int
  mv_acc : Int
  mv_pri : Int
  atk_stage : Int
  // 防御側の段階（物理は防御、特殊は特防、`def_stage_for_move`）。0 固定だと
  // 防御側ランクの違う平均を同じキーに載せてしまう。
  def_stage : Int
  atk_burn : Int
  // もらいび状態。0 は未発動。発動中の炎技と未発動を同じ平均に載せない。
  atk_flash : Int
  // 急所キー (critical.mbt)。-1 は急所なし。急所を混ぜた平均と混ぜない平均を
  // 同じキーに載せない。
  crit : Int
} derive(Eq, Hash)

///|
priv struct DoubleCachedHit {
  dmg : Int
  status_p : Double
  flinch_p : Double
  confusion_p : Double
  // タイプ・特性で無効（`calc_damage` の `is_immune`）。反動待ちは無効な命中で付かない。
  immune : Bool
  // 命中数の期待値（四捨五入・1 以上）。みがわりが総量を段へ割る数。
  hits : Int
}

///|
priv struct DoubleEvalCache {
  dmg : @hashmap.HashMap[DoubleMeanKey, DoubleCachedHit]
  cell : @hashmap.HashMap[String, Double]
  board : @hashmap.HashMap[DoubleBoardKey, DoubleCachedHit]
}

///|
priv enum DoubleStrike {
  All(Array[@doubles.DoubleSlot])
  OneOf(Array[@doubles.DoubleSlot])
  Miss
}

///|
fn new_double_eval() -> DoubleEvalCache {
  {
    dmg: @hashmap.HashMap([]),
    cell: @hashmap.HashMap([]),
    board: @hashmap.HashMap([]),
  }
}

///|
fn copy_hp_row(xs : Array[Int]) -> Array[Int] {
  let out = Array::make(xs.length(), 0)
  for i in 0..<xs.length() {
    out[i] = xs[i]
  }
  out
}

///|
fn copy_item_row(xs : Array[String], live : Int) -> Array[String] {
  if live == 0 {
    return xs
  }
  let out : Array[String] = []
  for x in xs {
    out.push(x)
  }
  out
}

///|
fn copy_field(s : DoubleFieldHp) -> DoubleFieldHp {
  {
    pos: copy_hp_row(s.pos),
    my_hp: copy_hp_row(s.my_hp),
    opp_hp: copy_hp_row(s.opp_hp),
    my_status: copy_hp_row(s.my_status),
    opp_status: copy_hp_row(s.opp_status),
    stall: copy_hp_row(s.stall),
    shield: copy_hp_row(s.shield),
    wide: copy_hp_row(s.wide),
    fast: copy_hp_row(s.fast),
    hand: copy_hp_row(s.hand),
    broken: copy_hp_row(s.broken),
    endure: copy_hp_row(s.endure),
    sw_stall: copy_hp_row(s.sw_stall),
    sw_held: copy_hp_row(s.sw_held),
    ranks: copy_hp_row(s.ranks),
    crit: copy_hp_row(s.crit),
    recharge: s.recharge,
    recharge_next: s.recharge_next,
    recharge_hit: s.recharge_hit,
    pivot_hit: s.pivot_hit,
    entered: copy_hp_row(s.entered),
    follow: copy_hp_row(s.follow),
    rage: copy_hp_row(s.rage),
    follow_at: copy_hp_row(s.follow_at),
    rage_at: copy_hp_row(s.rage_at),
    draw_clock: copy_hp_row(s.draw_clock),
    my_mega: copy_hp_row(s.my_mega),
    opp_mega: copy_hp_row(s.opp_mega),
    hazards: copy_hp_row(s.hazards),
    hazard_in: copy_hp_row(s.hazard_in),
    hazard_live: s.hazard_live,
    screens: if s.screen_live == 0 { s.screens } else { copy_hp_row(s.screens) },
    screen_live: s.screen_live,
    flinched: s.flinched,
    effect_live: s.effect_live,
    fresh: s.fresh,
    fresh_live: s.fresh_live,
    vol_live: s.vol_live,
    confusion: s.confusion,
    attract: s.attract,
    used_item: s.used_item,
    item_live: s.item_live,
    item_moved: copy_item_row(s.item_moved, s.item_live),
    board_live: s.board_live,
    weather: s.weather,
    weather_turns: s.weather_turns,
    field: s.field,
    field_turns: s.field_turns,
    herb_live: s.herb_live,
    bind_live: s.bind_live,
    drain_live: s.drain_live,
    flash_live: s.flash_live,
    flash: s.flash,
    bind: s.bind,
    bind_src: s.bind_src,
    hp_live: s.hp_live,
    stat_live: s.stat_live,
    type_live: s.type_live,
    type_lock: s.type_lock,
    sub: if s.sub_live == 0 { s.sub } else { copy_hp_row(s.sub) },
    sub_live: s.sub_live,
  }
}

///|
fn slot_index(slot : @doubles.DoubleSlot) -> Int {
  match slot {
    @doubles.MyLeft => 0
    @doubles.MyRight => 1
    @doubles.FoeLeft => 2
    @doubles.FoeRight => 3
  }
}

///|
fn slot_is_mine(slot : @doubles.DoubleSlot) -> Bool {
  match slot {
    @doubles.MyLeft => true
    @doubles.MyRight => true
    @doubles.FoeLeft => false
    @doubles.FoeRight => false
  }
}

///|
/// 宣言時のスロットではなく、今その体がいるスロット。
/// サイドチェンジは `pos` と体に付く状態を入れ替え、`DoubleActor.slot` は
/// 固定なので、解決中はこちらを見る。選んだ対象スロット（`chosen`）は動かさない。
fn live_slot(state : DoubleFieldHp, actor : DoubleActor) -> @doubles.DoubleSlot {
  let base = if actor.is_me { 0 } else { 2 }
  if base < state.pos.length() && state.pos[base] == actor.squad {
    slot_of_index(base)
  } else if base + 1 < state.pos.length() && state.pos[base + 1] == actor.squad {
    slot_of_index(base + 1)
  } else {
    actor.slot
  }
}

///|
fn flip_slot(slot : @doubles.DoubleSlot) -> @doubles.DoubleSlot {
  match slot {
    @doubles.MyLeft => @doubles.FoeLeft
    @doubles.MyRight => @doubles.FoeRight
    @doubles.FoeLeft => @doubles.MyLeft
    @doubles.FoeRight => @doubles.MyRight
  }
}

///|
fn foe_slots(actor : @doubles.DoubleSlot) -> Array[@doubles.DoubleSlot] {
  if slot_is_mine(actor) {
    [@doubles.FoeLeft, @doubles.FoeRight]
  } else {
    [@doubles.MyLeft, @doubles.MyRight]
  }
}

///|
fn hp_at(s : DoubleFieldHp, slot : @doubles.DoubleSlot) -> Int {
  let squad = s.pos[slot_index(slot)]
  if slot_is_mine(slot) {
    s.my_hp[squad]
  } else {
    s.opp_hp[squad]
  }
}

///|
fn set_hp(s : DoubleFieldHp, slot : @doubles.DoubleSlot, hp : Int) -> Unit {
  let squad = s.pos[slot_index(slot)]
  let next = if hp > 0 { hp } else { 0 }
  if slot_is_mine(slot) {
    s.my_hp[squad] = next
  } else {
    s.opp_hp[squad] = next
  }
  if next <= 0 {
    clear_draw_slot(s, slot)
    recharge_clear_squad(s, slot_is_mine(slot), squad)
    dsub_clear_slot(s, slot_index(slot))
  }
}

///|
fn occupant_at(s : DoubleFieldHp, slot : @doubles.DoubleSlot) -> @doubles.DoubleOccupant {
  if hp_at(s, slot) > 0 {
    @doubles.Alive
  } else {
    @doubles.Fainted
  }
}

///|
fn field_of(s : DoubleFieldHp) -> @doubles.DoubleField {
  {
    my_left: occupant_at(s, @doubles.MyLeft),
    my_right: occupant_at(s, @doubles.MyRight),
    foe_left: occupant_at(s, @doubles.FoeLeft),
    foe_right: occupant_at(s, @doubles.FoeRight),
  }
}

///|
fn any_hp(hps : Array[Int]) -> Bool {
  for hp in hps {
    if hp > 0 {
      return true
    }
  }
  false
}

///|
fn side_ratio(hps : Array[Int], squad : Array[Combatant]) -> Double {
  let n = hps.length()
  if n == 0 {
    return 0.0
  }
  let mut total = 0.0
  for i in 0..<n {
    let max_hp = combatant_max_hp(squad[i])
    if max_hp > 0 {
      let cur = if hps[i] > 0 { hps[i] } else { 0 }
      total = total + cur.to_double() / max_hp.to_double()
    }
  }
  total / n.to_double()
}

///|
/// シングル `terminal_value` の turn_limit 終端と同じ式。
fn double_terminal(
  s : DoubleFieldHp,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Double {
  if !any_hp(s.my_hp) {
    return -1.0
  }
  if !any_hp(s.opp_hp) {
    return 1.0
  }
  let delta = (side_ratio(s.my_hp, my) - side_ratio(s.opp_hp, opp)) / 2.0
  if delta > 1.0 {
    1.0
  } else if delta < -1.0 {
    -1.0
  } else {
    delta
  }
}

///|
fn int_row_key(row : Array[Int]?) -> String {
  match row {
    Some(arr) => {
      let mut out = ""
      for v in arr {
        out = out + v.to_string() + "."
      }
      out
    }
    None => ""
  }
}

///|
fn mon_cache_key(c : Combatant, targets : Array[Int]) -> String {
  let sys = match c.stat_system {
    @model.Champions => "C"
    @model.Standard => "S"
  }
  let nature = match c.nature {
    Some(n) => n.name_ja
    None => ""
  }
  let stats = int_row_key(c.actual_stats) +
    "/" +
    int_row_key(c.stat_points) +
    "/" +
    int_row_key(c.ivs)
  let mut s = c.pokemon.name_ja +
    "," +
    c.pokemon.type1 +
    "," +
    c.pokemon.type2 +
    "," +
    c.pokemon.hp.to_string() +
    "," +
    c.pokemon.atk.to_string() +
    "," +
    c.pokemon.def_.to_string() +
    "," +
    c.pokemon.spa.to_string() +
    "," +
    c.pokemon.spd.to_string() +
    "," +
    c.pokemon.spe.to_string() +
    "," +
    c.ability +
    "," +
    c.item +
    "," +
    c.tera_type +
    "," +
    sys +
    "," +
    nature +
    "," +
    stats
  let n = c.moves.length()
  for i in 0..<n {
    let m = c.moves[i]
    let t = if i < targets.length() { targets[i] } else { -1 }
    let cat = match m.category {
      @model.Physical => "p"
      @model.Special => "s"
      @model.Status => "z"
    }
    s = s +
      "|" +
      m.name +
      ":" +
      cat +
      ":" +
      m.type_ +
      ":" +
      m.power.to_string() +
      ":" +
      m.accuracy.to_string() +
      ":" +
      m.priority.to_string() +
      ":" +
      t.to_string()
    if m.recharge {
      s = s + "!"
    }
  }
  match c.mega_form {
    None => ()
    Some(m) =>
      s = s +
        "|mega:" +
        m.name_ja +
        ":" +
        m.type1 +
        ":" +
        m.type2 +
        ":" +
        m.ability +
        ":" +
        m.atk.to_string() +
        ":" +
        m.def_.to_string() +
        ":" +
        m.spa.to_string() +
        ":" +
        m.spd.to_string() +
        ":" +
        m.spe.to_string()
  }
  s
}

///|
fn stat_at(c : Combatant, i : Int) -> Int {
  match c.actual_stats {
    Some(arr) => if i < arr.length() { arr[i] } else { -1 }
    None => -1
  }
}

///|
fn sys_id(c : Combatant) -> Int {
  match c.stat_system {
    @model.Champions => 1
    @model.Standard => 0
  }
}

///|
fn nature_id(c : Combatant) -> String {
  match c.nature {
    Some(n) => n.name_ja
    None => ""
  }
}

///|
fn cat_id(mv : @model.Move) -> Int {
  match mv.category {
    @model.Physical => 0
    @model.Special => 1
    @model.Status => 2
  }
}

///|
fn mean_cache_key(
  atk : Combatant,
  def : Combatant,
  mv : @model.Move,
  stage : Int,
  def_stage : Int,
  atk_burn : Int,
  atk_flash : Int,
  crit : Int,
) -> DoubleMeanKey {
  let ap = atk.pokemon
  let dp = def.pokemon
  {
    atk_name: ap.name_ja,
    atk_t1: ap.type1,
    atk_t2: ap.type2,
    atk_hp: ap.hp,
    atk_atk: ap.atk,
    atk_def: ap.def_,
    atk_spa: ap.spa,
    atk_spd: ap.spd,
    atk_spe: ap.spe,
    atk_weight: ap.weight,
    atk_ability: atk.ability,
    atk_item: atk.item,
    atk_tera: atk.tera_type,
    atk_sys: sys_id(atk),
    atk_nature: nature_id(atk),
    atk_s0: stat_at(atk, 0),
    atk_s1: stat_at(atk, 1),
    atk_s2: stat_at(atk, 2),
    atk_s3: stat_at(atk, 3),
    atk_s4: stat_at(atk, 4),
    atk_s5: stat_at(atk, 5),
    def_name: dp.name_ja,
    def_t1: dp.type1,
    def_t2: dp.type2,
    def_hp: dp.hp,
    def_atk: dp.atk,
    def_def: dp.def_,
    def_spa: dp.spa,
    def_spd: dp.spd,
    def_spe: dp.spe,
    def_weight: dp.weight,
    def_ability: def.ability,
    def_item: def.item,
    def_tera: def.tera_type,
    def_sys: sys_id(def),
    def_nature: nature_id(def),
    def_s0: stat_at(def, 0),
    def_s1: stat_at(def, 1),
    def_s2: stat_at(def, 2),
    def_s3: stat_at(def, 3),
    def_s4: stat_at(def, 4),
    def_s5: stat_at(def, 5),
    mv_name: mv.name,
    mv_type: mv.type_,
    mv_cat: cat_id(mv),
    mv_power: mv.power,
    mv_acc: mv.accuracy,
    mv_pri: mv.priority,
    atk_stage: stage,
    def_stage,
    atk_burn,
    atk_flash,
    crit,
  }
}

///|
/// ダブルの整数期待ダメージと、追加効果の状態異常が入る確率。
/// `is_double: true` 以外はシングルの `build_input_with_ranks` と同じ入力。
/// やけどは平均のあと `apply_burn_to_mean` で物理だけ半分にする。
/// 変化技のダメージは 0。追加効果の確率はヒット数 variant を 1 つに潰す。
fn double_hit_parts(
  atk : Combatant,
  def : Combatant,
  mv : @model.Move,
  stage : Int,
  def_stage : Int,
  atk_burn : Bool,
  weather? : @model.Weather = @model.Weather::None,
  field? : @model.Field = @model.Field::None,
  crit? : Int = -1,
  wall? : @model.Wall = @model.Wall::NoWall,
) -> DoubleCachedHit {
  if mv.category == @model.Status || mv.power <= 0 {
    return {
      dmg: 0,
      status_p: 0.0,
      flinch_p: 0.0,
      confusion_p: 0.0,
      immune: false,
      hits: 1,
    }
  }
  let input = {
    ..build_input_with_ranks(atk, def, mv, stage, def_stage, weather~, field~, wall~),
    is_double: true,
  }
  let r = @damage.calc_damage(input)
  if r.is_immune {
    return {
      dmg: 0,
      status_p: 0.0,
      flinch_p: 0.0,
      confusion_p: 0.0,
      immune: true,
      hits: 1,
    }
  }
  // 急所: シングルの `compute_damage_variants` と同じ混合 (ヒットごと・variant ごと)。
  // 急所なし (`crit = -1`、`PKDX_NO_CRIT=1`) は従来の式のまま。確率は急所に
  // 依らないので p 系は `r` (急所なし) から読む。
  let p = crit_probability(crit)
  let outcomes = if p <= 0.0 {
    outcomes_from_calc_result(r, mv.category, false)
  } else {
    let r_c = @damage.calc_damage({ ..input, critical: true })
    crit_mixed_outcomes(r, r_c, p, mv.category, false, false)
  }
  let mean = weighted_mean_floor(outcomes)
  let chance = match mv.status_effect {
    Some((_, c)) => c
    None => 0
  }
  let flinch_p = if mv.flinch_chance <= 0 {
    0.0
  } else {
    marginal_status_p(r, mv.flinch_chance)
  }
  let confusion_p = if mv.confusion_chance <= 0 {
    0.0
  } else {
    marginal_status_p(r, mv.confusion_chance)
  }
  {
    dmg: apply_burn_to_mean(mean, mv.category, atk_burn),
    status_p: marginal_status_p(r, chance),
    flinch_p,
    confusion_p,
    immune: false,
    hits: expected_hits(outcomes),
  }
}

///|
fn expected_hits(outcomes : Array[@model.DamageOutcome]) -> Int {
  let mut e = 0.0
  for o in outcomes {
    e = e + o.probability * o.hits_count.to_double()
  }
  let n = (e + 0.5).to_int()
  if n < 1 {
    1
  } else {
    n
  }
}

///|
fn double_move_mean(
  atk : Combatant,
  def : Combatant,
  mv : @model.Move,
  stage? : Int = 0,
  atk_burn? : Bool = false,
  def_stage? : Int = 0,
) -> Int {
  double_hit_parts(atk, def, mv, stage, def_stage, atk_burn).dmg
}

///|
fn burn_bit(atk_burn : Bool) -> Int {
  if atk_burn { 1 } else { 0 }
}

///|
fn cached_hit(
  cache : DoubleEvalCache,
  atk : Combatant,
  def : Combatant,
  mv : @model.Move,
  stage : Int,
  def_stage : Int,
  atk_burn : Bool,
  atk_flash? : Int = 0,
  crit? : Int = -1,
) -> DoubleCachedHit {
  let key = mean_cache_key(
    atk, def, mv, stage, def_stage, burn_bit(atk_burn), atk_flash, crit,
  )
  match cache.dmg.get(key) {
    Some(v) => v
    None => {
      let v = double_hit_parts(atk, def, mv, stage, def_stage, atk_burn, crit~)
      cache.dmg[key] = v
      v
    }
  }
}

///|
fn cached_move_mean(
  cache : DoubleEvalCache,
  atk : Combatant,
  def : Combatant,
  mv : @model.Move,
  stage : Int,
  def_stage : Int,
  atk_burn? : Bool = false,
  atk_flash? : Int = 0,
  crit? : Int = -1,
) -> Int {
  cached_hit(cache, atk, def, mv, stage, def_stage, atk_burn, atk_flash~, crit~).dmg
}

///|
fn cached_secondary_p(
  cache : DoubleEvalCache,
  atk : Combatant,
  def : Combatant,
  mv : @model.Move,
  stage : Int,
  def_stage : Int,
  atk_burn? : Bool = false,
) -> Double {
  cached_hit(cache, atk, def, mv, stage, def_stage, atk_burn).status_p
}

///|
/// `board_live = 0` のときは既存キャッシュだけを見る。
/// `flash_live = 0` のときは攻撃側を書き換えず、キャッシュの炎ビットも 0。
fn parts_for(
  cache : DoubleEvalCache,
  state : DoubleFieldHp,
  atk : Combatant,
  def : Combatant,
  mv : @model.Move,
  stage : Int,
  def_stage : Int,
  atk_burn : Bool,
  atk_slot? : Int = -1,
  crit? : Int = -1,
  wall? : @model.Wall = @model.Wall::NoWall,
) -> DoubleCachedHit {
  let (atk2, bit) = flash_calc_attacker(state, atk, mv, atk_slot)
  if state.board_live == 0 && wall == @model.Wall::NoWall {
    cached_hit(cache, atk2, def, mv, stage, def_stage, atk_burn, atk_flash=bit, crit~)
  } else {
    board_cached_hit(
      cache, atk2, def, mv, stage, def_stage, atk_burn, state.weather, state.field,
      atk_flash=bit, crit~, wall~,
    )
  }
}

///|
fn squad_mon(
  is_me : Bool,
  squad : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Combatant {
  if is_me {
    my[squad]
  } else {
    opp[squad]
  }
}

///|
fn double_actor_speed_at(c : Combatant, spe_rank : Int) -> Int {
  let staged = effective_speed(combatant_speed(c), spe_rank)
  speed_after_choice_scarf(staged, c.item, false)
}

///|
fn double_actor_priority(c : Combatant, mv : @model.Move) -> Int {
  let max_hp = combatant_max_hp(c)
  effective_priority(c.ability, mv, max_hp, max_hp)
}

///|
fn living_slots(
  s : DoubleFieldHp,
  slots : Array[@doubles.DoubleSlot],
) -> Array[@doubles.DoubleSlot] {
  let out : Array[@doubles.DoubleSlot] = []
  for slot in slots {
    if hp_at(s, slot) > 0 {
      out.push(slot)
    }
  }
  out
}

///|
/// target 0 / 1 のひんし振り替え。根拠はファイル先頭。
fn redirect_fainted(
  s : DoubleFieldHp,
  actor : @doubles.DoubleSlot,
  target_code : Int,
) -> Array[@doubles.DoubleSlot] {
  if target_code == 0 {
    let living = living_slots(s, foe_slots(actor))
    if living.length() == 1 {
      [living[0]]
    } else {
      []
    }
  } else if target_code == 1 {
    if hp_at(s, actor) > 0 {
      [actor]
    } else {
      []
    }
  } else {
    []
  }
}

///|
fn strike_plan(
  s : DoubleFieldHp,
  actor : DoubleActor,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> DoubleStrike {
  let mon = squad_mon(actor.is_me, actor.squad, my, opp)
  if actor.move_idx < 0 || actor.move_idx >= mon.moves.length() {
    return Miss
  }
  let mv = mon.moves[actor.move_idx]
  let origin = live_slot(s, actor)
  let resolved = @doubles.double_slots_hit(
    0,
    actor.target_code,
    origin,
    actor.chosen,
    field_of(s),
    s.board_live != 0 && s.field == @model.Field::Psychic,
    name=mv.name,
  )
  match resolved {
    @doubles.Struck(slots) => All(slots)
    @doubles.RandomOne(cands) => OneOf(cands)
    @doubles.Battlefield(_) => Miss
    @doubles.NoStrike => {
      let slots = redirect_fainted(s, origin, actor.target_code)
      if slots.length() == 0 {
        Miss
      } else {
        All(slots)
      }
    }
  }
}

///|
fn defender_of(
  s : DoubleFieldHp,
  slot : @doubles.DoubleSlot,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Combatant {
  let squad = s.pos[slot_index(slot)]
  battle_mon(s, slot_is_mine(slot), squad, my, opp)
}

///|
fn apply_hit(
  cache : DoubleEvalCache,
  s : DoubleFieldHp,
  actor : DoubleActor,
  target : @doubles.DoubleSlot,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Bool {
  if hp_at(s, target) <= 0 {
    return false
  }
  let atk = battle_mon(s, actor.is_me, actor.squad, my, opp)
  if actor.move_idx < 0 || actor.move_idx >= atk.moves.length() {
    return false
  }
  let mv0 = atk.moves[actor.move_idx]
  let origin = live_slot(s, actor)
  let mv = if s.hp_live == 0 && s.stat_live == 0 {
    mv0
  } else {
    payoff_scaled_move(
      mv0,
      atk,
      defender_of(s, target, my, opp),
      hp_at(s, origin),
      hp_at(s, target),
      s.hp_live,
      s.stat_live,
    )
  }
  let boosted = if hand_boosted(s, origin) {
    helping_hand_move(mv)
  } else {
    mv
  }
  let def = defender_for_flash_break(
    s,
    atk,
    defender_for_draw_break(
      atk, defender_of(s, target, my, opp), boosted, s.drain_live,
    ),
    boosted,
  )
  let stage = stage_for_move(boosted, read_ranks(s, slot_index(origin)))
  let def_stage = def_stage_for_move(boosted, atk, def, read_ranks(s, slot_index(target)))
  let burned = is_burned(status_at(s, origin))
  let atk_slot = slot_index(origin)
  let crit = double_attack_crit(s, atk_slot, atk, def, boosted, slot_index(target))
  let wall = hit_wall(s, origin, target, boosted, atk.ability)
  match double_guard_hit(s, actor, target, mv, atk.ability) {
    GuardThrough => {
      let hit = parts_for(
        cache, s, atk, def, boosted, stage, def_stage, burned, atk_slot~, crit~, wall~,
      )
      double_land_damage(
        s, origin, target, mv, atk.ability, hit, hit.dmg, my, opp,
      )
      !hit.immune
    }
    GuardQuarter => {
      let hit = parts_for(
        cache, s, atk, def, boosted, stage, def_stage, burned, atk_slot~, crit~, wall~,
      )
      double_land_damage(
        s,
        origin,
        target,
        mv,
        atk.ability,
        hit,
        @damage.round5(hit.dmg, 1024),
        my,
        opp,
      )
      !hit.immune
    }
    GuardBlock(kind) => {
      apply_spiky_chip(s, actor, atk, mv, kind)
      false
    }
  }
}

///|
/// こらえるが立っていて、このダメージでひんしになるなら HP 1 で止める。
fn inflict(s : DoubleFieldHp, target : @doubles.DoubleSlot, dmg : Int) -> Unit {
  let hp = hp_at(s, target)
  if hp <= 0 {
    return
  }
  if dmg > 0 && dmg >= hp && endure_up(s, target) {
    set_hp(s, target, 1)
  } else {
    set_hp(s, target, hp - dmg)
  }
}

///|
fn hit_probability(accuracy : Int) -> Double {
  if accuracy <= 0 {
    0.0
  } else if accuracy >= 100 {
    1.0
  } else {
    accuracy.to_double() / 100.0
  }
}

///|
/// 対象ごとの命中。攻撃側スロットの命中ランクと防御側スロットの回避ランク。
/// 命中 101 は必中。
fn double_hit_probability(
  state : DoubleFieldHp,
  actor : DoubleActor,
  target : @doubles.DoubleSlot,
  accuracy : Int,
) -> Double {
  if accuracy <= 0 || accuracy >= 101 {
    return hit_probability(accuracy)
  }
  let origin = live_slot(state, actor)
  let staged = accuracy_after_stages(
    accuracy,
    field_rank(state, slot_index(origin), ACC_STAT),
    field_rank(state, slot_index(target), EVA_STAT),
  )
  hit_probability(staged)
}

///|
/// 場を対象にする技。防御側の回避は無いので攻撃側の命中ランクだけを読む。
fn double_side_hit_probability(
  state : DoubleFieldHp,
  actor : DoubleActor,
  accuracy : Int,
) -> Double {
  if accuracy <= 0 || accuracy >= 101 {
    return hit_probability(accuracy)
  }
  let origin = live_slot(state, actor)
  let staged = accuracy_after_stages(
    accuracy,
    field_rank(state, slot_index(origin), ACC_STAT),
    0,
  )
  hit_probability(staged)
}

///|
fn turn_after(
  cache : DoubleEvalCache,
  state : DoubleFieldHp,
  actors : Array[DoubleActor],
  actor_idx : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
  finish : (DoubleFieldHp) -> Double,
  branch_secondary : Bool,
) -> Double {
  eval_turn(
    cache, state, actors, actor_idx, [], 0, false, my, opp, finish,
    branch_secondary=branch_secondary,
  )
}

///|
/// 命中した 1 対象。ダメージ、吸収、解凍、状態異常の順。
/// 確率 1 は元の状態を書き換える。1 未満は成功側だけコピーする。
/// `dealt` はその技でこれまでに減った HP の合計。`landed` は守られずに
/// 解決した対象が既にあるか。
fn land_and_continue(
  cache : DoubleEvalCache,
  state : DoubleFieldHp,
  actors : Array[DoubleActor],
  actor_idx : Int,
  pending : Array[@doubles.DoubleSlot],
  hit_idx : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
  finish : (DoubleFieldHp) -> Double,
  branch_secondary : Bool,
  dealt : Int,
  landed : Bool,
) -> Double {
  let actor = actors[actor_idx]
  let target = pending[hit_idx]
  let next = fn(s : DoubleFieldHp, d : Int, hit : Bool) -> Double {
    eval_turn(
      cache, s, actors, actor_idx, pending, hit_idx + 1, true, my, opp, finish,
      branch_secondary=branch_secondary,
      dealt=d,
      landed=hit,
    )
  }
  if hp_at(state, target) <= 0 {
    return next(state, dealt, landed)
  }
  let atk = battle_mon(state, actor.is_me, actor.squad, my, opp)
  if actor.move_idx < 0 || actor.move_idx >= atk.moves.length() {
    return next(state, dealt, landed)
  }
  let mv = atk.moves[actor.move_idx]
  if board_blocks_priority(state, actor, target, my, opp) {
    return next(state, dealt, landed)
  }
  let before = hp_at(state, target)
  let sub_before = dsub_at(state, target)
  let connected = apply_hit(cache, state, actor, target, my, opp)
  match double_guard_hit(state, actor, target, mv, atk.ability) {
    GuardBlock(_) => return next(state, dealt, landed)
    _ => ()
  }
  if dsub_blocks_status(state, target, atk.ability, mv) {
    if is_parting_shot(mv.name) {
      state.pivot_hit = 1
    }
    return next(state, dealt, landed)
  }
  shatter_double_screens(state, live_slot(state, actor), target, mv)
  if rod_nullifies(state, actor, target, my, opp) {
    raise_rod_spa(state, target, my, opp)
    return next(state, dealt, landed)
  }
  if flash_nullifies(state, actor, target, my, opp) {
    light_flash(state, target)
    return next(state, dealt, landed)
  }
  if is_parting_shot(mv.name) {
    let def_ps = defender_of(state, target, my, opp)
    if parting_shot_soundproof_blocks(atk.ability, def_ps.ability) {
      return next(state, dealt, landed)
    }
    if apply_double_parting_shot(state, target, mv, atk, def_ps, my, opp) {
      state.pivot_hit = 1
    }
  } else {
    if connected && mv.recharge {
      state.recharge_hit = 1
    }
    if connected {
      state.pivot_hit = 1
    }
  }
  let absorbed_whole = dsub_absorbs_whole(state, target, before, sub_before)
  on_hazard_connect(state, actor, target, mv, my, opp, absorbed_whole)
  let after = hp_at(state, target)
  let lost = if before > after { before - after } else { 0 }
  let absorbed = sub_before - dsub_at(state, target)
  let fully_absorbed = absorbed > 0 && lost == 0
  let dealt2 = dealt + lost + absorbed
  apply_double_drain(
    state, actor, mv, lost + absorbed, defender_of(state, target, my, opp).ability,
    my, opp,
  )
  if fully_absorbed {
    return next(state, dealt2, true)
  }
  if after > 0 {
    thaw_hit_target(state, target, mv)
  }
  if after <= 0 {
    return next(state, dealt2, true)
  }
  if connected {
    double_item_transfer_hit(state, live_slot(state, actor), target, mv, my, opp)
  }
  let def = defender_of(state, target, my, opp)
  if state.effect_live != 0 {
    return land_with_effects(
      cache, state, actors, actor_idx, pending, hit_idx, my, opp, finish,
      branch_secondary, dealt2, true, target, mv, atk, def, lost, connected,
    )
  }
  let origin = live_slot(state, actor)
  let boosted = if hand_boosted(state, origin) {
    helping_hand_move(mv)
  } else {
    mv
  }
  let stage = stage_for_move(boosted, read_ranks(state, slot_index(origin)))
  let def_stage = def_stage_for_move(boosted, atk, def, read_ranks(state, slot_index(target)))
  let burned = is_burned(status_at(state, origin))
  let secondary_p = if mv.power > 0 {
    parts_for(
      cache, state, atk, def, boosted, stage, def_stage, burned,
      atk_slot=slot_index(origin),
      wall=hit_wall(state, origin, target, boosted, atk.ability),
    ).status_p
  } else {
    1.0
  }
  let self_hit = slot_index(origin) == slot_index(target)
  let p = double_status_probability(
    atk,
    mv,
    def,
    ally_mon(state, target, my, opp),
    self_hit,
    status_at(state, target),
    lost,
    secondary_p,
    weather=state.weather,
    field=state.field,
  )
  let finish_hit = fn(s : DoubleFieldHp) -> Double {
    let go_vol = fn(t : DoubleFieldHp) -> Double {
      if t.vol_live == 0 {
        continue_after_double_force(
          cache, t, actors, actor_idx, pending, hit_idx, my, opp, finish,
          branch_secondary, dealt2, true, target, connected,
        )
      } else {
        branch_double_volatiles(
          t, actors, actor_idx, target, mv, atk, def, lost, my, opp,
          branch_secondary, cache, fn(u) {
            continue_after_double_force(
              cache, u, actors, actor_idx, pending, hit_idx, my, opp, finish,
              branch_secondary, dealt2, true, target, connected,
            )
          },
        )
      }
    }
    if s.bind_live == 0 && s.stat_live == 0 {
      go_vol(s)
    } else {
      branch_bind_stat(
        s, actors[actor_idx], target, mv, atk, def, lost, my, opp,
        branch_secondary, go_vol,
      )
    }
  }
  if p <= 0.0 {
    return finish_hit(state)
  }
  let kind = match mv.status_effect {
    None => return finish_hit(state)
    Some((k, _)) => k
  }
  if p >= 1.0 {
    set_status(state, target, @model.inflict_status(kind))
    return finish_hit(state)
  }
  if mv.power > 0 && !branch_secondary {
    return finish_hit(state)
  }
  let yes = copy_field(state)
  set_status(yes, target, @model.inflict_status(kind))
  p * finish_hit(yes) + (1.0 - p) * finish_hit(state)
}

///|
fn resolve_one_hit(
  cache : DoubleEvalCache,
  state : DoubleFieldHp,
  actors : Array[DoubleActor],
  actor_idx : Int,
  pending : Array[@doubles.DoubleSlot],
  hit_idx : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
  finish : (DoubleFieldHp) -> Double,
  branch_secondary : Bool,
  dealt : Int,
  landed : Bool,
) -> Double {
  if hit_idx >= pending.length() {
    finish_double_self(state, actors[actor_idx], dealt, landed, my, opp)
    maybe_double_pivot(state, actors[actor_idx], my, opp)
    return turn_after(
      cache, state, actors, actor_idx + 1, my, opp, finish, branch_secondary,
    )
  }
  let actor = actors[actor_idx]
  let mon = squad_mon(actor.is_me, actor.squad, my, opp)
  let acc = if actor.move_idx >= 0 && actor.move_idx < mon.moves.length() {
    mon.moves[actor.move_idx].accuracy
  } else {
    100
  }
  let target = pending[hit_idx]
  let p = if rod_nullifies(state, actor, target, my, opp) ||
    flash_nullifies(state, actor, target, my, opp) {
    1.0
  } else {
    double_hit_probability(state, actor, target, acc)
  }
  if p <= 0.0 {
    return eval_turn(
      cache, state, actors, actor_idx, pending, hit_idx + 1, true, my, opp, finish,
      branch_secondary=branch_secondary,
      dealt=dealt,
      landed=landed,
    )
  }
  if p >= 1.0 {
    return land_and_continue(
      cache, state, actors, actor_idx, pending, hit_idx, my, opp, finish,
      branch_secondary, dealt, landed,
    )
  }
  let hit_state = copy_field(state)
  let v_hit = land_and_continue(
    cache, hit_state, actors, actor_idx, pending, hit_idx, my, opp, finish,
    branch_secondary, dealt, landed,
  )
  let v_miss = eval_turn(
    cache, state, actors, actor_idx, pending, hit_idx + 1, true, my, opp, finish,
    branch_secondary=branch_secondary,
    dealt=dealt,
    landed=landed,
  )
  p * v_hit + (1.0 - p) * v_miss
}

///|
fn eval_actor_move(
  cache : DoubleEvalCache,
  state : DoubleFieldHp,
  actors : Array[DoubleActor],
  actor_idx : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
  finish : (DoubleFieldHp) -> Double,
  branch_secondary : Bool,
) -> Double {
  let actor = actors[actor_idx]
  let origin = live_slot(state, actor)
  if state.effect_live != 0 || state.fresh_live != 0 {
    match move_of_actor(actor, my, opp) {
      Some(mv) =>
        if double_move_fails(state, actors, actor_idx, mv, my, opp) {
          return turn_after(
            cache, state, actors, actor_idx + 1, my, opp, finish, branch_secondary,
          )
        }
      None => ()
    }
  }
  match move_of_actor(actor, my, opp) {
    Some(mv) =>
      if is_helping_hand(mv.name) {
        if !board_blocks_helping(state, actor, my, opp) {
          mark_helping_hand(state, actor)
        }
        return turn_after(
          cache, state, actors, actor_idx + 1, my, opp, finish, branch_secondary,
        )
      } else if crit_enabled() && is_focus_energy_move(mv.name) {
        // きあいだめ: 使用者スロットの急所ランク +2 (揮発)。失敗しない。
        mark_double_focus_energy(state, origin)
        return turn_after(
          cache, state, actors, actor_idx + 1, my, opp, finish, branch_secondary,
        )
      } else if crit_enabled() && is_dragon_cheer_move(mv.name) {
        // ドラゴンエール: 隣接の味方 (`chosen`) に +1 / 受け手が Dragon なら +2。
        mark_double_dragon_cheer(state, actor, my, opp)
        return turn_after(
          cache, state, actors, actor_idx + 1, my, opp, finish, branch_secondary,
        )
      } else if is_wide_guard(mv.name) {
        mark_wide_guard(state, origin)
        return turn_after(
          cache, state, actors, actor_idx + 1, my, opp, finish, branch_secondary,
        )
      } else if is_fast_guard(mv.name) {
        mark_fast_guard(state, origin)
        return turn_after(
          cache, state, actors, actor_idx + 1, my, opp, finish, branch_secondary,
        )
      } else if is_protect_move(mv.name) {
        return eval_protect_turn(
          cache, state, actors, actor_idx, my, opp, finish, mv,
          branch_secondary=branch_secondary,
        )
      } else if is_endure(mv.name) {
        return eval_endure_turn(
          cache, state, actors, actor_idx, my, opp, finish,
          branch_secondary=branch_secondary,
        )
      } else if is_ally_switch(mv.name) {
        return eval_ally_switch_turn(
          cache, state, actors, actor_idx, my, opp, finish,
          branch_secondary=branch_secondary,
        )
      } else if is_follow_me(mv.name) {
        mark_follow(state, origin)
        return turn_after(
          cache, state, actors, actor_idx + 1, my, opp, finish, branch_secondary,
        )
      } else if is_rage_powder(mv.name) {
        mark_rage(state, origin)
        return turn_after(
          cache, state, actors, actor_idx + 1, my, opp, finish, branch_secondary,
        )
      } else if state.hazard_live != 0 && is_hazard_setter(mv.name) {
        return eval_accurate_side(
          cache, state, actors, actor_idx, my, opp, finish, branch_secondary, mv,
          fn(s) { commit_hazard_setter(s, actor, mv, my, opp) },
        )
      } else if state.hazard_live != 0 && mv.name == "コートチェンジ" {
        return eval_accurate_side(
          cache, state, actors, actor_idx, my, opp, finish, branch_secondary, mv,
          fn(s) { commit_court_change(s) },
        )
      } else if state.type_live != 0 && mv.name == "テクスチャー" {
        apply_double_conversion(state, actor, my, opp)
        return turn_after(
          cache, state, actors, actor_idx + 1, my, opp, finish, branch_secondary,
        )
      } else if state.screen_live != 0 && is_screen_move(mv.name) {
        return eval_accurate_side(
          cache, state, actors, actor_idx, my, opp, finish, branch_secondary, mv,
          fn(s) { commit_screen_move(s, actor, mv, my, opp) },
        )
      } else if state.board_live != 0 && move_sets_board(mv) {
        return eval_accurate_side(
          cache, state, actors, actor_idx, my, opp, finish, branch_secondary, mv,
          fn(s) { commit_board_move(s, mv) },
        )
      } else if is_baton_pass(mv.name) {
        maybe_double_baton_pass(state, actor, my, opp)
        return turn_after(
          cache, state, actors, actor_idx + 1, my, opp, finish, branch_secondary,
        )
      } else if state.sub_live != 0 && is_substitute_move(mv.name) {
        let max_hp = combatant_max_hp(battle_mon(state, actor.is_me, actor.squad, my, opp))
        dsub_use(state, origin, max_hp)
        return turn_after(
          cache, state, actors, actor_idx + 1, my, opp, finish, branch_secondary,
        )
      }
    None => ()
  }
  match move_of_actor(actor, my, opp) {
    Some(mv) =>
      if damp_stops_move(mv, state, my, opp) {
        return turn_after(
          cache, state, actors, actor_idx + 1, my, opp, finish, branch_secondary,
        )
      }
    None => ()
  }
  match strike_with_draw(state, actor, my, opp) {
    Miss => {
      finish_double_self(state, actor, 0, false, my, opp)
      maybe_double_pivot(state, actor, my, opp)
      turn_after(
        cache, state, actors, actor_idx + 1, my, opp, finish, branch_secondary,
      )
    }
    All(slots) =>
      eval_turn(
        cache, state, actors, actor_idx, slots, 0, true, my, opp, finish,
        branch_secondary=branch_secondary,
      )
    OneOf(cands) => {
      let n = cands.length()
      if n == 0 {
        finish_double_self(state, actor, 0, false, my, opp)
        maybe_double_pivot(state, actor, my, opp)
        turn_after(
          cache, state, actors, actor_idx + 1, my, opp, finish, branch_secondary,
        )
      } else {
        let p = 1.0 / n.to_double()
        let mut acc = 0.0
        for c in cands {
          let branch = copy_field(state)
          let one : Array[@doubles.DoubleSlot] = [c]
          acc = acc +
            p *
            eval_turn(
              cache, branch, actors, actor_idx, one, 0, true, my, opp, finish,
              branch_secondary=branch_secondary,
            )
        }
        acc
      }
    }
  }
}

///|
/// 1 ターンの技を優先度と素早さの順に解決し、動き終わった状態を `finish` に渡す。
/// 命中と対象ランダムと同速と、まひ・ねむり・こおりの行動判定は、状態ではなく
/// `finish` の値を確率で平均する。行動不能の判定は命中より前で、命中率は
/// 100 を渡す（範囲技の命中は対象ごとに別）。
/// `branch_secondary` が偽のとき、確率 1 未満のダメージ追加効果は付けない。
fn eval_turn(
  cache : DoubleEvalCache,
  state : DoubleFieldHp,
  actors : Array[DoubleActor],
  actor_idx : Int,
  pending : Array[@doubles.DoubleSlot],
  hit_idx : Int,
  in_hits : Bool,
  my : Array[Combatant],
  opp : Array[Combatant],
  finish : (DoubleFieldHp) -> Double,
  branch_secondary? : Bool = true,
  dealt? : Int = 0,
  landed? : Bool = false,
) -> Double {
  if !in_hits && actor_idx == 0 && state.effect_live != 0 {
    state.flinched = 0
  }
  if in_hits {
    return resolve_one_hit(
      cache, state, actors, actor_idx, pending, hit_idx, my, opp, finish,
      branch_secondary, dealt, landed,
    )
  }
  if actor_idx >= actors.length() {
    if state.fresh_live != 0 {
      consume_turn_fresh(state, actors)
    }
    settle_double_guard(state)
    apply_double_eot(state, my, opp)
    return finish(state)
  }
  let actor = actors[actor_idx]
  state.pivot_hit = 0
  if !actor_squad_on_field(state, actor) {
    return turn_after(
      cache, state, actors, actor_idx + 1, my, opp, finish, branch_secondary,
    )
  }
  let origin = live_slot(state, actor)
  if hp_at(state, origin) <= 0 {
    return turn_after(
      cache, state, actors, actor_idx + 1, my, opp, finish, branch_secondary,
    )
  }
  if state.effect_live != 0 && flag_at(state.flinched, slot_index(origin)) == 1 {
    return stop_for_flinch(
      cache, state, actors, actor_idx, my, opp, finish, branch_secondary,
    )
  }
  if state.vol_live != 0 && volatile_pending(state, origin) {
    return eval_while_volatile(
      cache, state, actors, actor_idx, my, opp, finish, branch_secondary,
    )
  }
  let mon = battle_mon(state, actor.is_me, actor.squad, my, opp)
  let thaws = match move_of_actor(actor, my, opp) {
    Some(mv) => mc_move_thaws_user(mon, mv)
    None => false
  }
  let outs = per_side_attempt(
    status_at(state, origin),
    false,
    UseMove(0),
    100,
    thaws_user=thaws,
  )
  if outs.length() <= 1 {
    let acts = if outs.length() == 0 {
      true
    } else {
      set_status(state, origin, outs[0].post_status)
      outs[0].acts
    }
    if !acts {
      return turn_after(
        cache, state, actors, actor_idx + 1, my, opp, finish, branch_secondary,
      )
    }
    return eval_actor_move(
      cache, state, actors, actor_idx, my, opp, finish, branch_secondary,
    )
  }
  let mut acc = 0.0
  for o in outs {
    let branch = copy_field(state)
    set_status(branch, origin, o.post_status)
    if o.acts {
      acc = acc +
        o.prob *
        eval_actor_move(
          cache, branch, actors, actor_idx, my, opp, finish, branch_secondary,
        )
    } else {
      acc = acc +
        o.prob *
        turn_after(
          cache, branch, actors, actor_idx + 1, my, opp, finish, branch_secondary,
        )
    }
  }
  acc
}

///|
fn acts_before(a : DoubleActor, b : DoubleActor) -> Bool {
  if a.priority != b.priority {
    a.priority > b.priority
  } else {
    a.speed > b.speed
  }
}

///|
fn same_turn_key(a : DoubleActor, b : DoubleActor) -> Bool {
  a.priority == b.priority && a.speed == b.speed
}

///|
fn sort_actors(xs : Array[DoubleActor]) -> Array[DoubleActor] {
  let mut out : Array[DoubleActor] = []
  for a in xs {
    let mut i = 0
    while i < out.length() && acts_before(out[i], a) {
      i = i + 1
    }
    let next : Array[DoubleActor] = []
    for j in 0..<i {
      next.push(out[j])
    }
    next.push(a)
    for j in i..<out.length() {
      next.push(out[j])
    }
    out = next
  }
  out
}

///|
fn perm_actors(xs : Array[DoubleActor]) -> Array[Array[DoubleActor]] {
  if xs.length() == 0 {
    return [[]]
  }
  let out : Array[Array[DoubleActor]] = []
  for i in 0..<xs.length() {
    let rest : Array[DoubleActor] = []
    for j in 0..<xs.length() {
      if j != i {
        rest.push(xs[j])
      }
    }
    let tails = perm_actors(rest)
    for tail in tails {
      let one : Array[DoubleActor] = [xs[i]]
      for t in tail {
        one.push(t)
      }
      out.push(one)
    }
  }
  out
}

///|
fn tie_groups(sorted : Array[DoubleActor]) -> Array[Array[DoubleActor]] {
  let groups : Array[Array[DoubleActor]] = []
  let mut i = 0
  while i < sorted.length() {
    let mut j = i + 1
    while j < sorted.length() && same_turn_key(sorted[i], sorted[j]) {
      j = j + 1
    }
    let g : Array[DoubleActor] = []
    for k in i..<j {
      g.push(sorted[k])
    }
    groups.push(g)
    i = j
  }
  groups
}

///|
fn expand_orders(groups : Array[Array[DoubleActor]]) -> Array[Array[DoubleActor]] {
  let mut acc : Array[Array[DoubleActor]] = [[]]
  for g in groups {
    let ps = perm_actors(g)
    let next : Array[Array[DoubleActor]] = []
    for prefix in acc {
      for p in ps {
        let row : Array[DoubleActor] = []
        for a in prefix {
          row.push(a)
        }
        for a in p {
          row.push(a)
        }
        next.push(row)
      }
    }
    acc = next
  }
  acc
}

///|
fn action_orders(actors : Array[DoubleActor]) -> Array[Array[DoubleActor]] {
  expand_orders(tie_groups(sort_actors(actors)))
}

///|
fn push_mover(
  out : Array[DoubleActor],
  is_me : Bool,
  is_left : Bool,
  action : @doubles.DoubleAction?,
  squad : Array[Combatant],
  targets : Array[Array[Int]],
  state : DoubleFieldHp,
  bench_ids : Array[Int],
) -> Unit {
  let squad_idx = if is_left { 0 } else { 1 }
  let slot = if is_me {
    if is_left {
      @doubles.MyLeft
    } else {
      @doubles.MyRight
    }
  } else if is_left {
    @doubles.FoeLeft
  } else {
    @doubles.FoeRight
  }
  let (move_idx, chosen) = match action {
    Some(a) => (double_action_move_index(a), double_action_chosen(a))
    None => (-1, None)
  }
  if move_idx < 0 {
    return
  }
  let mon = held_view(
    state,
    is_me,
    squad_idx,
    effective_combatant(squad[squad_idx], mega_bit(state, is_me, squad_idx) != 0),
  )
  if move_idx >= mon.moves.length() {
    return
  }
  let code = if move_idx < targets[squad_idx].length() {
    targets[squad_idx][move_idx]
  } else {
    0
  }
  let mv = mon.moves[move_idx]
  out.push({
    is_me,
    squad: squad_idx,
    slot,
    move_idx,
    target_code: code,
    chosen,
    priority: double_actor_priority(mon, mv),
    speed: double_speed_now(state, slot, mon),
    pivot_squad: pivot_squad_of(action, bench_ids),
  })
}

///|
fn apply_switch(
  s : DoubleFieldHp,
  is_me : Bool,
  is_left : Bool,
  action : @doubles.DoubleAction?,
) -> Unit {
  match action {
    Some(@doubles.BenchTo(i)) => {
      let squad = 2 + i
      let idx = if is_me {
        if is_left { 0 } else { 1 }
      } else if is_left {
        2
      } else {
        3
      }
      set_slot_squad(s, idx, squad)
    }
    _ => ()
  }
}

///|
fn fresh_field(my : Array[Combatant], opp : Array[Combatant]) -> DoubleFieldHp {
  let my_hp = Array::make(my.length(), 0)
  let opp_hp = Array::make(opp.length(), 0)
  for i in 0..<my.length() {
    my_hp[i] = combatant_max_hp(my[i])
  }
  for i in 0..<opp.length() {
    opp_hp[i] = combatant_max_hp(opp[i])
  }
  let (effect_live, fresh_live) = roster_effect_flags(my, opp)
  let v130 = roster_v130_flags(my, opp)
  let s = {
    pos: [0, 1, 0, 1],
    my_hp,
    opp_hp,
    my_status: guard_zeros(my.length()),
    opp_status: guard_zeros(opp.length()),
    stall: guard_zeros(4),
    shield: guard_zeros(4),
    wide: guard_zeros(2),
    fast: guard_zeros(2),
    hand: guard_zeros(4),
    broken: guard_zeros(4),
    endure: guard_zeros(4),
    sw_stall: guard_zeros(4),
    sw_held: guard_zeros(4),
    ranks: guard_zeros(28),
    crit: guard_zeros(4),
    recharge: 0,
    recharge_next: 0,
    recharge_hit: 0,
    pivot_hit: 0,
    entered: guard_zeros(4),
    follow: Array::make(2, -1),
    rage: Array::make(2, -1),
    follow_at: guard_zeros(2),
    rage_at: guard_zeros(2),
    draw_clock: guard_zeros(1),
    my_mega: guard_zeros(my.length()),
    opp_mega: guard_zeros(opp.length()),
    hazards: guard_zeros(8),
    hazard_in: guard_zeros(4),
    hazard_live: if roster_has_hazard_move(my, opp) { 1 } else { 0 },
    screens: guard_zeros(6),
    screen_live: roster_screen_live(my, opp),
    flinched: 0,
    effect_live,
    fresh: if fresh_live != 0 { 15 } else { 0 },
    fresh_live,
    vol_live: roster_volatile_live(my, opp),
    confusion: 0,
    attract: 0,
    used_item: 0,
    item_live: roster_item_transfer_live(my, opp),
    item_moved: Array::make(8, ""),
    board_live: roster_board_live(my, opp),
    weather: @model.Weather::None,
    weather_turns: 0,
    field: @model.Field::None,
    field_turns: 0,
    herb_live: roster_stat_herb_live(my, opp),
    bind_live: v130.bind,
    drain_live: roster_drain_live(my, opp),
    flash_live: roster_flash_live(my, opp),
    flash: 0,
    bind: 0,
    bind_src: 0,
    hp_live: v130.hp,
    stat_live: v130.stat,
    type_live: v130.ty,
    type_lock: 0,
    sub: guard_zeros(4),
    sub_live: dsub_roster_live(my, opp),
  }
  for i in 0..<4 {
    s.entered[i] = 1
  }
  fire_entry_intimidate(s, my, opp)
  s
}

///|
fn scripted_value_and_hp(
  cache : DoubleEvalCache,
  my : Array[Combatant],
  opp : Array[Combatant],
  my_targets : Array[Array[Int]],
  opp_targets : Array[Array[Int]],
  my_left : @doubles.DoubleAction?,
  my_right : @doubles.DoubleAction?,
  opp_left : @doubles.DoubleAction?,
  opp_right : @doubles.DoubleAction?,
) -> (Double, Array[Int], Array[Int]) {
  scripted_value_and_hp_stall(
    cache, my, opp, my_targets, opp_targets, my_left, my_right, opp_left,
    opp_right, [],
  )
}

///|
/// `opening_stall` は交代の前に載せる。交代したスロットは 0 に戻る。
/// 返り値の HP は同速グループの先頭順列で、確率分岐では失敗側。
fn scripted_value_and_hp_stall(
  cache : DoubleEvalCache,
  my : Array[Combatant],
  opp : Array[Combatant],
  my_targets : Array[Array[Int]],
  opp_targets : Array[Array[Int]],
  my_left : @doubles.DoubleAction?,
  my_right : @doubles.DoubleAction?,
  opp_left : @doubles.DoubleAction?,
  opp_right : @doubles.DoubleAction?,
  opening_stall : Array[Int],
  opening_switch? : Array[Int] = [],
) -> (Double, Array[Int], Array[Int]) {
  let (v, field) = scripted_turn_field(
    cache, my, opp, my_targets, opp_targets, my_left, my_right, opp_left,
    opp_right, opening_stall, opening_switch~,
  )
  (v, copy_hp_row(field.my_hp), copy_hp_row(field.opp_hp))
}

///|
fn scripted_turn_field(
  cache : DoubleEvalCache,
  my : Array[Combatant],
  opp : Array[Combatant],
  my_targets : Array[Array[Int]],
  opp_targets : Array[Array[Int]],
  my_left : @doubles.DoubleAction?,
  my_right : @doubles.DoubleAction?,
  opp_left : @doubles.DoubleAction?,
  opp_right : @doubles.DoubleAction?,
  opening_stall : Array[Int],
  opening_switch? : Array[Int] = [],
) -> (Double, DoubleFieldHp) {
  let state = fresh_field(my, opp)
  apply_opening_stall(state, opening_stall)
  apply_opening_switch(state, opening_switch)
  resolve_opening_turn(
    cache, state, my, opp, my_targets, opp_targets, my_left, my_right, opp_left,
    opp_right,
  )
}

///|
/// `state` はすでに初期いかく済み。状態を先に書いてから呼ぶ。
fn resolve_opening_turn(
  cache : DoubleEvalCache,
  state : DoubleFieldHp,
  my : Array[Combatant],
  opp : Array[Combatant],
  my_targets : Array[Array[Int]],
  opp_targets : Array[Array[Int]],
  my_left : @doubles.DoubleAction?,
  my_right : @doubles.DoubleAction?,
  opp_left : @doubles.DoubleAction?,
  opp_right : @doubles.DoubleAction?,
  branch_secondary? : Bool = true,
) -> (Double, DoubleFieldHp) {
  let my_ids = bench_squads(state, true)
  let opp_ids = bench_squads(state, false)
  apply_switch(state, true, true, my_left)
  apply_switch(state, true, false, my_right)
  apply_switch(state, false, true, opp_left)
  apply_switch(state, false, false, opp_right)
  commit_turn_megas(
    state, my_left, my_right, opp_left, opp_right, my, opp,
  )
  apply_pending_entry_hazards(state, my, opp)
  fire_entry_intimidate(state, my, opp)
  let actors : Array[DoubleActor] = []
  push_mover(actors, true, true, my_left, my, my_targets, state, my_ids)
  push_mover(actors, true, false, my_right, my, my_targets, state, my_ids)
  push_mover(actors, false, true, opp_left, opp, opp_targets, state, opp_ids)
  push_mover(actors, false, false, opp_right, opp, opp_targets, state, opp_ids)
  let orders = action_orders(actors)
  if orders.length() == 0 {
    settle_double_guard(state)
    apply_double_eot(state, my, opp)
    let v = double_terminal(state, my, opp)
    return (v, state)
  }
  let mut sum = 0.0
  let mut first = copy_field(state)
  for i in 0..<orders.length() {
    let branch = copy_field(state)
    let v = eval_turn(
      cache, branch, orders[i], 0, [], 0, false, my, opp,
      fn(s) { double_terminal(s, my, opp) },
      branch_secondary=branch_secondary,
    )
    if i == 0 {
      first = branch
    }
    sum = sum + v
  }
  (sum / orders.length().to_double(), first)
}

///|
fn active_from(
  mon : Combatant,
  targets : Array[Int],
  alive : Bool,
) -> @doubles.DoubleActive {
  let moves : Array[@doubles.DoubleMoveSpec] = []
  for i in 0..<mon.moves.length() {
    let code = if i < targets.length() { targets[i] } else { 0 }
    moves.push({ id: 0, name: mon.moves[i].name, target: code })
  }
  let occ = if alive { @doubles.Alive } else { @doubles.Fainted }
  { occupant: occ, moves }
}

///|
fn side_joints(
  left : Combatant,
  right : Combatant,
  left_targets : Array[Int],
  right_targets : Array[Int],
) -> Array[@doubles.DoubleJointAction] {
  let joints = @doubles.double_joint_actions(
    active_from(left, left_targets, true),
    active_from(right, right_targets, true),
    [@doubles.Alive, @doubles.Alive],
    @doubles.Alive,
    @doubles.Alive,
    false,
  )
  expand_pivot_joints(
    expand_mega_joints(joints, has_mega_form(left), has_mega_form(right)),
    left,
    right,
  )
}

///|
fn translate_action(action : @doubles.DoubleAction?) -> @doubles.DoubleAction? {
  match action {
    None => None
    Some(@doubles.Use(i)) => Some(@doubles.Use(i))
    Some(@doubles.Mega(i)) => Some(@doubles.Mega(i))
    Some(@doubles.BenchTo(i)) => Some(@doubles.BenchTo(i))
    Some(@doubles.UseOn(i, slot)) => Some(@doubles.UseOn(i, flip_slot(slot)))
    Some(@doubles.MegaOn(i, slot)) => Some(@doubles.MegaOn(i, flip_slot(slot)))
    Some(@doubles.UseSwitch(i, bench)) => Some(@doubles.UseSwitch(i, bench))
    Some(@doubles.MegaSwitch(i, bench)) => Some(@doubles.MegaSwitch(i, bench))
    Some(@doubles.UseOnSwitch(i, slot, bench)) =>
      Some(@doubles.UseOnSwitch(i, flip_slot(slot), bench))
    Some(@doubles.MegaOnSwitch(i, slot, bench)) =>
      Some(@doubles.MegaOnSwitch(i, flip_slot(slot), bench))
  }
}

///|
fn translate_joint(j : @doubles.DoubleJointAction) -> @doubles.DoubleJointAction {
  { left: translate_action(j.left), right: translate_action(j.right) }
}

///|
fn matrix_is_constant(data : Array[Array[Double]]) -> Double? {
  if data.length() == 0 || data[0].length() == 0 {
    return None
  }
  let v = data[0][0]
  for row in data {
    for x in row {
      if x != v {
        return None
      }
    }
  }
  Some(v)
}

///|
fn row_dominated(data : Array[Array[Double]], i : Int) -> Bool {
  let cols = data[i].length()
  for k in 0..<data.length() {
    if k == i {
      continue
    }
    let mut ge_all = true
    let mut gt_one = false
    let mut c = 0
    while c < cols && ge_all {
      if data[k][c] < data[i][c] {
        ge_all = false
      } else if data[k][c] > data[i][c] {
        gt_one = true
      }
      c = c + 1
    }
    if ge_all && gt_one {
      return true
    }
  }
  false
}

///|
fn col_dominated(data : Array[Array[Double]], j : Int) -> Bool {
  let rows = data.length()
  let cols = data[0].length()
  for k in 0..<cols {
    if k == j {
      continue
    }
    let mut le_all = true
    let mut lt_one = false
    let mut r = 0
    while r < rows && le_all {
      if data[r][k] > data[r][j] {
        le_all = false
      } else if data[r][k] < data[r][j] {
        lt_one = true
      }
      r = r + 1
    }
    if le_all && lt_one {
      return true
    }
  }
  false
}

///|
fn project_matrix(
  data : Array[Array[Double]],
  rows : Array[Int],
  cols : Array[Int],
) -> Array[Array[Double]] {
  let out : Array[Array[Double]] = []
  for r in rows {
    let row = Array::make(cols.length(), 0.0)
    for c in 0..<cols.length() {
      row[c] = data[r][cols[c]]
    }
    out.push(row)
  }
  out
}

///|
/// 弱く支配される純戦略を行と列の両方から繰り返し落とす。弱く支配されるとは、
/// その側から見て他の 1 本に全成分で劣るか等しく、1 成分以上で真に劣ること。
/// 零和の値は変わらないが、落とした戦略を使う均衡は失われうるので、戻り値は
/// 値の計算（`nash_value_of`）にだけ使う。
fn eliminate_dominated(data : Array[Array[Double]]) -> Array[Array[Double]] {
  let mut cur = data
  let mut changed = true
  while changed {
    changed = false
    if cur.length() == 0 || cur[0].length() == 0 {
      return data
    }
    let keep_r : Array[Int] = []
    for i in 0..<cur.length() {
      if !row_dominated(cur, i) {
        keep_r.push(i)
      }
    }
    let keep_c : Array[Int] = []
    for j in 0..<cur[0].length() {
      if !col_dominated(cur, j) {
        keep_c.push(j)
      }
    }
    if keep_r.length() == 0 || keep_c.length() == 0 {
      return data
    }
    if keep_r.length() != cur.length() || keep_c.length() != cur[0].length() {
      cur = project_matrix(cur, keep_r, keep_c)
      changed = true
    }
  }
  cur
}

///|
fn nash_value_of(
  data : Array[Array[Double]],
  config : NashSolverConfig,
) -> Double raise NashCliError {
  match matrix_is_constant(data) {
    Some(v) => v
    None => {
      let reduced = eliminate_dominated(data)
      match matrix_is_constant(reduced) {
        Some(v) => v
        None =>
          match @nash.FiniteMatrix::new(reduced) {
            Err(_) => raise InvalidJson("double joint matrix was rejected")
            Ok(m) => solve_with_fallback(m, config~).value
          }
      }
    }
  }
}

///|
fn joint_matrix_value(
  cache : DoubleEvalCache,
  my : Array[Combatant],
  opp : Array[Combatant],
  my_targets : Array[Array[Int]],
  opp_targets : Array[Array[Int]],
  config : NashSolverConfig,
) -> Double raise NashCliError {
  if my.length() < 4 || opp.length() < 4 {
    raise InvalidJson("double turn expects 4 pokemon on each side")
  }
  let my_js = side_joints(my[0], my[1], my_targets[0], my_targets[1])
  let opp_raw = side_joints(opp[0], opp[1], opp_targets[0], opp_targets[1])
  let opp_js : Array[@doubles.DoubleJointAction] = []
  for j in opp_raw {
    opp_js.push(translate_joint(j))
  }
  if my_js.length() == 0 || opp_js.length() == 0 {
    return 0.0
  }
  let data : Array[Array[Double]] = []
  for mine in my_js {
    let row = Array::make(opp_js.length(), 0.0)
    for j in 0..<opp_js.length() {
      let opp_j = opp_js[j]
      let (v, _, _) = scripted_value_and_hp(
        cache,
        my,
        opp,
        my_targets,
        opp_targets,
        mine.left,
        mine.right,
        opp_j.left,
        opp_j.right,
      )
      row[j] = v
    }
    data.push(row)
  }
  nash_value_of(data, config)
}

///|
fn cell_key(
  my : Array[Combatant],
  opp : Array[Combatant],
  my_targets : Array[Array[Int]],
  opp_targets : Array[Array[Int]],
) -> String {
  let mut s = "M"
  for i in 0..<my.length() {
    s = s + "#" + mon_cache_key(my[i], my_targets[i])
  }
  s = s + "#O"
  for i in 0..<opp.length() {
    s = s + "#" + mon_cache_key(opp[i], opp_targets[i])
  }
  s
}

///|
fn cached_lead_value(
  cache : DoubleEvalCache,
  my : Array[Combatant],
  opp : Array[Combatant],
  my_targets : Array[Array[Int]],
  opp_targets : Array[Array[Int]],
  config : NashSolverConfig,
) -> Double raise NashCliError {
  let key = cell_key(my, opp, my_targets, opp_targets)
  match cache.cell.get(key) {
    Some(v) => v
    None => {
      let v = joint_matrix_value(
        cache, my, opp, my_targets, opp_targets, config,
      )
      cache.cell[key] = v
      v
    }
  }
}

///|
fn take4(
  team : Array[Combatant],
  targets : Array[Array[Int]],
  bring : @doubles.DoubleBring,
) -> (Array[Combatant], Array[Array[Int]]) raise NashCliError {
  let idx = [bring.leads.0, bring.leads.1, bring.bench.0, bring.bench.1]
  let mons : Array[Combatant] = []
  let ts : Array[Array[Int]] = []
  for i in idx {
    if i < 0 || i >= team.length() || i >= targets.length() {
      raise InvalidJson("double bring index out of range")
    }
    mons.push(team[i])
    ts.push(targets[i])
  }
  (mons, ts)
}

///|
/// `format=double` の選出利得。行も列も `double_brings`（6 体なら 90）。
fn double_selection_matrix(
  team : Array[Combatant],
  opponent : Array[Combatant],
  my_targets : Array[Array[Int]],
  opp_targets : Array[Array[Int]],
  mode : DoubleTurnMode,
  config : NashSolverConfig,
) -> @nash.FiniteMatrix raise NashCliError {
  if my_targets.length() != team.length() ||
    opp_targets.length() != opponent.length() {
    raise InvalidJson("double move targets must align with team members")
  }
  let brings = @doubles.double_brings(team.length())
  let n = brings.length()
  if n == 0 {
    raise InvalidJson("double_brings is empty")
  }
  let cache = new_double_eval()
  let data : Array[Array[Double]] = []
  match mode {
    AllTargets =>
      for i in 0..<n {
        let (my_sq, my_tg) = take4(team, my_targets, brings[i])
        let row = Array::make(n, 0.0)
        for j in 0..<n {
          let (op_sq, op_tg) = take4(opponent, opp_targets, brings[j])
          row[j] = cached_lead_value(cache, my_sq, op_sq, my_tg, op_tg, config)
        }
        data.push(row)
      }
    Rollout(trials, seed, turn_limit) => {
      let rng = seeded_rng(seed)
      for i in 0..<n {
        let (my_sq, my_tg) = take4(team, my_targets, brings[i])
        let row = Array::make(n, 0.0)
        for j in 0..<n {
          let (op_sq, op_tg) = take4(opponent, opp_targets, brings[j])
          row[j] = double_joint_rollout_value(
            cache,
            my_sq,
            op_sq,
            my_tg,
            op_tg,
            config,
            rng,
            trials,
            turn_limit,
            default_rollout_epsilon,
          )
        }
        data.push(row)
      }
    }
    Exact(turn_limit) =>
      for i in 0..<n {
        let (my_sq, my_tg) = take4(team, my_targets, brings[i])
        let row = Array::make(n, 0.0)
        for j in 0..<n {
          let (op_sq, op_tg) = take4(opponent, opp_targets, brings[j])
          row[j] = double_dp_cell(
            cache, my_sq, op_sq, my_tg, op_tg, config, turn_limit,
          )
        }
        data.push(row)
      }
  }
  match @nash.FiniteMatrix::new(data) {
    Ok(m) => m
    Err(_) => raise InvalidJson("double selection matrix was rejected")
  }
}
