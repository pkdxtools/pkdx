///|
/// ダブルのこんらん・メロメロ・あくび。
///
/// 付与のゲートと自傷ダメージはシングルの `confusion_blocked` /
/// `confusion_self_damage` / `confusion_awake_prefixes` /
/// `confusion_berry_item`、メロメロは `attract_blocked` / `resolve_gender` /
/// `opposite_genders`、あくびは `double_status_probability` と
/// `eot_slip_active` を使う。
///
/// 先発にも控えにも、こんらん付与・メロメロ・あくび・メロメロボディが無い入力は
/// `vol_live = 0`。行動前と着弾後の追加判定には入らない。
///
/// 確率が 1 未満の付与（ダメージ技のこんらん、メロメロボディ）は、状態異常と
/// 同じく `branch_secondary` のときだけ枝を分ける。ロールアウトは毎ターン抽選する。
/// こんらんの本文は `BTR_STATE_SYN_12_02`（１ー４ターン、１／３で自傷）。
/// カウンタの内部値は本文に無く、シングルと同じ Showdown `random(2, 6)` の
/// 2,3,4,5 を使う（観測できる自傷ターンは 1..4）。ダブルの DP は
/// その 4 分岐を作らず代表値 4 を置く（直後の自傷判定は 2..5 のどれでも同じ）。
/// ロールアウトは 2..5 を一様に引く。自傷の 1/3 とメロメロの 1/2 は、付いている間は
/// まひと同じく毎ターン枝を分ける。ひるみ・眠り・こおりの確定不能、メロメロの不能、
/// まひの不能ではカウンタを進めない。
///
/// あくびは状態コード 500+n（0 か 1）。既に状態異常なら付かない。着弾ターンの
/// 終了で `Drowsy(0)`、次のターンの終了で `Sleep(2)`。ふみん / やるき / スイートベール /
/// きよめのしお / フラワーベールはシングルの `ability_blocks_status`。
/// 交代で場を離れると `reset_toxic_counter_on_switch` が予告を消す。
///
/// 入れないもの: ぼうじんゴーグル（champions の items に無い）、あかいいと（無い）、
/// みわくのボイス、あばれ後のこんらん、接触の状態異常。
/// ミストフィールドのこんらん防止は盤面のフィールドを `confusion_blocked` に渡す。
/// エレキフィールドはこんらんを止めない。リーフガードは状態異常側。

///|
const DOUBLE_CONFUSION_MARK : Int = 4

///|
fn nibble_weight(idx : Int) -> Int {
  if idx == 0 {
    1
  } else if idx == 1 {
    16
  } else if idx == 2 {
    256
  } else if idx == 3 {
    4096
  } else {
    0
  }
}

///|
fn nibble_at(bits : Int, idx : Int) -> Int {
  let w = nibble_weight(idx)
  if w == 0 {
    0
  } else {
    (bits / w) % 16
  }
}

///|
fn with_nibble(bits : Int, idx : Int, value : Int) -> Int {
  let w = nibble_weight(idx)
  if w == 0 {
    return bits
  }
  let cur = (bits / w) % 16
  let v = if value < 0 {
    0
  } else if value > 15 {
    15
  } else {
    value
  }
  bits - cur * w + v * w
}

///|
fn swap_nibbles(bits : Int, i : Int, j : Int) -> Int {
  let a = nibble_at(bits, i)
  let b = nibble_at(bits, j)
  with_nibble(with_nibble(bits, i, b), j, a)
}

///|
fn item_bit(mine : Bool, squad : Int) -> Int {
  if squad < 0 || squad > 3 {
    return 0
  }
  let mut idx = squad
  if !mine {
    idx = squad + 4
  }
  if idx == 0 {
    1
  } else if idx == 1 {
    2
  } else if idx == 2 {
    4
  } else if idx == 3 {
    8
  } else if idx == 4 {
    16
  } else if idx == 5 {
    32
  } else if idx == 6 {
    64
  } else if idx == 7 {
    128
  } else {
    0
  }
}

///|
fn item_used(state : DoubleFieldHp, mine : Bool, squad : Int) -> Bool {
  let bit = item_bit(mine, squad)
  bit != 0 && (state.used_item / bit) % 2 == 1
}

///|
fn clear_item_used(state : DoubleFieldHp, mine : Bool, squad : Int) -> Unit {
  let bit = item_bit(mine, squad)
  if bit != 0 && (state.used_item / bit) % 2 == 1 {
    state.used_item = state.used_item - bit
  }
}

///|
fn moved_item_index(mine : Bool, squad : Int) -> Int {
  if squad < 0 || squad > 3 {
    -1
  } else if mine {
    squad
  } else {
    squad + 4
  }
}

///|
fn moved_item_of(state : DoubleFieldHp, mine : Bool, squad : Int) -> String {
  let i = moved_item_index(mine, squad)
  if state.item_live == 0 || i < 0 || i >= state.item_moved.length() {
    ""
  } else {
    state.item_moved[i]
  }
}

///|
fn set_moved_item(
  state : DoubleFieldHp,
  mine : Bool,
  squad : Int,
  item : String,
) -> Unit {
  let i = moved_item_index(mine, squad)
  if state.item_live != 0 && i >= 0 && i < state.item_moved.length() {
    state.item_moved[i] = item
  }
}

///|
fn mark_item_used(state : DoubleFieldHp, mine : Bool, squad : Int) -> Unit {
  let bit = item_bit(mine, squad)
  if bit != 0 && (state.used_item / bit) % 2 == 0 {
    state.used_item = state.used_item + bit
  }
  set_moved_item(state, mine, squad, "")
}

///|
fn held_view(
  state : DoubleFieldHp,
  is_me : Bool,
  squad : Int,
  mon : Combatant,
) -> Combatant {
  let moved = moved_item_of(state, is_me, squad)
  if moved != "" {
    { ..mon, item: moved }
  } else if state.used_item == 0 || mon.item == "" || !item_used(state, is_me, squad) {
    mon
  } else {
    { ..mon, item: "" }
  }
}

///|
fn move_is_volatile(mv : @model.Move) -> Bool {
  if mv.confusion_chance > 0 || mv.name == "メロメロ" {
    return true
  }
  match mv.status_effect {
    Some((@model.DrowsyKind, c)) => c > 0
    _ => false
  }
}

///|
fn mon_is_volatile(mon : Combatant) -> Bool {
  if mon.ability == "メロメロボディ" {
    return true
  }
  let mut i = 0
  while i < mon.moves.length() {
    if move_is_volatile(mon.moves[i]) {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn roster_volatile_live(my : Array[Combatant], opp : Array[Combatant]) -> Int {
  for mon in my {
    if mon_is_volatile(mon) {
      return 1
    }
  }
  for mon in opp {
    if mon_is_volatile(mon) {
      return 1
    }
  }
  0
}

///|
fn squad_hp_of(state : DoubleFieldHp, mine : Bool, squad : Int) -> Int {
  let row = if mine { state.my_hp } else { state.opp_hp }
  at_or0(row, squad)
}

///|
fn squad_on_field(state : DoubleFieldHp, mine : Bool, squad : Int) -> Bool {
  let a = if mine { 0 } else { 2 }
  at_or0(state.pos, a) == squad || at_or0(state.pos, a + 1) == squad
}

///|
fn attract_live(state : DoubleFieldHp, slot : @doubles.DoubleSlot) -> Bool {
  let src = nibble_at(state.attract, slot_index(slot))
  if src <= 0 || hp_at(state, slot) <= 0 {
    return false
  }
  let squad = src - 1
  let src_mine = !slot_is_mine(slot)
  squad_hp_of(state, src_mine, squad) > 0 && squad_on_field(state, src_mine, squad)
}

///|
fn volatile_pending(state : DoubleFieldHp, slot : @doubles.DoubleSlot) -> Bool {
  nibble_at(state.confusion, slot_index(slot)) > 0 || attract_live(state, slot)
}

///|
fn clear_attract_sourced(
  state : DoubleFieldHp,
  source_mine : Bool,
  source_squad : Int,
) -> Unit {
  let mark = source_squad + 1
  let a = if source_mine { 2 } else { 0 }
  let n0 = nibble_at(state.attract, a)
  if n0 == mark {
    state.attract = with_nibble(state.attract, a, 0)
  }
  let n1 = nibble_at(state.attract, a + 1)
  if n1 == mark {
    state.attract = with_nibble(state.attract, a + 1, 0)
  }
}

///|
fn clear_volatile_on_leave(state : DoubleFieldHp, idx : Int, old_squad : Int) -> Unit {
  if state.vol_live == 0 {
    return
  }
  state.confusion = with_nibble(state.confusion, idx, 0)
  state.attract = with_nibble(state.attract, idx, 0)
  clear_attract_sourced(state, idx < 2, old_squad)
}

///|
/// バトンタッチ用: こんらんは引き継ぎ、メロメロだけ外す。
fn clear_attract_on_leave(state : DoubleFieldHp, idx : Int, old_squad : Int) -> Unit {
  if state.vol_live == 0 {
    return
  }
  state.attract = with_nibble(state.attract, idx, 0)
  clear_attract_sourced(state, idx < 2, old_squad)
}

///|
fn swap_volatile_slots(state : DoubleFieldHp, i : Int, j : Int) -> Unit {
  if state.vol_live == 0 {
    return
  }
  state.confusion = swap_nibbles(state.confusion, i, j)
  state.attract = swap_nibbles(state.attract, i, j)
}

///|
fn scrub_stale_attract(state : DoubleFieldHp) -> Unit {
  for idx in 0..<4 {
    if nibble_at(state.attract, idx) != 0 &&
      !attract_live(state, slot_of_index(idx)) {
      state.attract = with_nibble(state.attract, idx, 0)
    }
  }
}

///|
fn cure_double_confusion_berries(
  state : DoubleFieldHp,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  let slots = [
    @doubles.MyLeft, @doubles.MyRight, @doubles.FoeLeft, @doubles.FoeRight,
  ]
  for slot in slots {
    let idx = slot_index(slot)
    if nibble_at(state.confusion, idx) > 0 && hp_at(state, slot) > 0 {
      let squad = at_or0(state.pos, idx)
      let mine = slot_is_mine(slot)
      let mon = defender_of(state, slot, my, opp)
      if !item_used(state, mine, squad) && confusion_berry_item(mon.item) {
        state.confusion = with_nibble(state.confusion, idx, 0)
        mark_item_used(state, mine, squad)
      }
    }
  }
}

///|
fn mark_confusion(state : DoubleFieldHp, target : @doubles.DoubleSlot, turns : Int) -> Unit {
  let idx = slot_index(target)
  if hp_at(state, target) <= 0 || nibble_at(state.confusion, idx) > 0 {
    return
  }
  state.confusion = with_nibble(state.confusion, idx, turns)
}

///|
fn try_infatuate(
  state : DoubleFieldHp,
  victim : @doubles.DoubleSlot,
  source_squad : Int,
  holder : Combatant,
) -> Unit {
  let idx = slot_index(victim)
  if hp_at(state, victim) <= 0 || nibble_at(state.attract, idx) > 0 {
    return
  }
  if source_squad < 0 || source_squad > 3 {
    return
  }
  let squad = at_or0(state.pos, idx)
  let mine = slot_is_mine(victim)
  if holder.item == "メンタルハーブ" && !item_used(state, mine, squad) {
    mark_item_used(state, mine, squad)
    return
  }
  state.attract = with_nibble(state.attract, idx, source_squad + 1)
}

///|
fn ally_aroma_veil(
  state : DoubleFieldHp,
  target : @doubles.DoubleSlot,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Bool {
  match ally_mon(state, target, my, opp) {
    Some(a) => a.ability == "アロマベール"
    None => false
  }
}

///|
fn opponents(origin : @doubles.DoubleSlot, target : @doubles.DoubleSlot) -> Bool {
  slot_is_mine(origin) != slot_is_mine(target)
}

///|
fn confusion_apply_p(
  cache : DoubleEvalCache,
  state : DoubleFieldHp,
  actor : DoubleActor,
  target : @doubles.DoubleSlot,
  mv : @model.Move,
  atk : Combatant,
  def : Combatant,
  lost : Int,
) -> Double {
  if mv.confusion_chance <= 0 || hp_at(state, target) <= 0 {
    return 0.0
  }
  if nibble_at(state.confusion, slot_index(target)) > 0 {
    return 0.0
  }
  if mv.power > 0 && (lost <= 0 || ability_strips_secondaries(atk.ability)) {
    return 0.0
  }
  let seen = defender_ability_for_move(atk.ability, def.ability)
  if powder_move_blocked(mv.name, def.pokemon.type1, def.pokemon.type2, seen) {
    return 0.0
  }
  if confusion_blocked(atk.ability, def, state.field, mv) {
    return 0.0
  }
  if mv.power <= 0 {
    if mv.confusion_chance >= 100 {
      1.0
    } else {
      mv.confusion_chance.to_double() / 100.0
    }
  } else {
    let origin = live_slot(state, actor)
    let boosted = if hand_boosted(state, origin) {
      helping_hand_move(mv)
    } else {
      mv
    }
    let stage = stage_for_move(boosted, read_ranks(state, slot_index(origin)))
    let def_stage = def_stage_for_move(boosted, atk, def, read_ranks(state, slot_index(target)))
    let burned = is_burned(status_at(state, origin))
    let p = parts_for(
      cache, state, atk, def, boosted, stage, def_stage, burned,
      atk_slot=slot_index(origin),
      wall=hit_wall(state, origin, target, boosted, atk.ability),
    ).confusion_p
    if p <= 0.0 {
      0.0
    } else if p >= 1.0 {
      1.0
    } else {
      p
    }
  }
}

///|
fn cute_charm_p(
  state : DoubleFieldHp,
  actor : DoubleActor,
  target : @doubles.DoubleSlot,
  mv : @model.Move,
  atk : Combatant,
  def : Combatant,
  lost : Int,
) -> Double {
  if def.ability != "メロメロボディ" || !opponents(live_slot(state, actor), target) {
    return 0.0
  }
  if mv.power > 0 && lost <= 0 {
    return 0.0
  }
  let origin = live_slot(state, actor)
  if hp_at(state, origin) <= 0 || hp_at(state, target) <= 0 {
    return 0.0
  }
  if nibble_at(state.attract, slot_index(origin)) > 0 {
    return 0.0
  }
  if is_mold_breaker_ability(atk.ability) || attract_blocked("", atk.ability) {
    return 0.0
  }
  let sr = @damage.resolve_stat_resolution(
    mv,
    atk_atk=atk.pokemon.atk,
    atk_spa=atk.pokemon.spa,
    def_def=def.pokemon.def_,
    def_spd=def.pokemon.spd,
    atk_ability=atk.ability,
    def_ability=def.ability,
    critical=false,
  )
  if !@damage.resolve_move_contact(mv, sr.force_contact) {
    return 0.0
  }
  if !opposite_genders(resolve_gender(atk), resolve_gender(def)) {
    return 0.0
  }
  flinch_probability(CUTE_CHARM_CHANCE, 1)
}

///|
fn land_attract_move(
  state : DoubleFieldHp,
  actor : DoubleActor,
  target : @doubles.DoubleSlot,
  mv : @model.Move,
  atk : Combatant,
  def : Combatant,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  if mv.name != "メロメロ" {
    return
  }
  let origin = live_slot(state, actor)
  if !opponents(origin, target) || hp_at(state, origin) <= 0 || hp_at(state, target) <= 0 {
    return
  }
  if attract_blocked(atk.ability, def.ability) || ally_aroma_veil(state, target, my, opp) {
    return
  }
  if !opposite_genders(resolve_gender(atk), resolve_gender(def)) {
    return
  }
  try_infatuate(state, target, actor.squad, def)
}

///|
fn hit_can_volatile(mv : @model.Move, def : Combatant) -> Bool {
  mv.confusion_chance > 0 || mv.name == "メロメロ" || def.ability == "メロメロボディ"
}

///|
fn split_chance(
  state : DoubleFieldHp,
  p : Double,
  apply : (DoubleFieldHp) -> Unit,
  cont : (DoubleFieldHp) -> Double,
) -> Double {
  if p <= 0.0 {
    return cont(state)
  }
  if p >= 1.0 {
    apply(state)
    return cont(state)
  }
  let yes = copy_field(state)
  apply(yes)
  p * cont(yes) + (1.0 - p) * cont(state)
}

///|
fn branch_double_volatiles(
  state : DoubleFieldHp,
  actors : Array[DoubleActor],
  actor_idx : Int,
  target : @doubles.DoubleSlot,
  mv : @model.Move,
  atk : Combatant,
  def : Combatant,
  lost : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
  branch_secondary : Bool,
  cache : DoubleEvalCache,
  cont : (DoubleFieldHp) -> Double,
) -> Double {
  if state.vol_live == 0 || !hit_can_volatile(mv, def) {
    return cont(state)
  }
  let actor = actors[actor_idx]
  land_attract_move(state, actor, target, mv, atk, def, my, opp)
  let cp = confusion_apply_p(cache, state, actor, target, mv, atk, def, lost)
  let p_conf = if cp >= 1.0 {
    cp
  } else if cp > 0.0 && (mv.power <= 0 || branch_secondary) {
    cp
  } else {
    0.0
  }
  split_chance(state, p_conf, fn(s) { mark_confusion(s, target, DOUBLE_CONFUSION_MARK) }, fn(s) {
    let ch = cute_charm_p(s, actor, target, mv, atk, def, lost)
    let p_ch = if ch >= 1.0 {
      ch
    } else if ch > 0.0 && branch_secondary {
      ch
    } else {
      0.0
    }
    let origin = live_slot(s, actor)
    split_chance(
      s, p_ch, fn(t) { try_infatuate(t, origin, at_or0(t.pos, slot_index(target)), atk) },
      cont,
    )
  })
}

///|
fn sample_double_volatiles(
  state : DoubleFieldHp,
  actor : DoubleActor,
  target : @doubles.DoubleSlot,
  mv : @model.Move,
  atk : Combatant,
  def : Combatant,
  lost : Int,
  rng : @random.Rand,
  my : Array[Combatant],
  opp : Array[Combatant],
  cache : DoubleEvalCache,
) -> Unit {
  if state.vol_live == 0 || !hit_can_volatile(mv, def) {
    return
  }
  land_attract_move(state, actor, target, mv, atk, def, my, opp)
  let cp = confusion_apply_p(cache, state, actor, target, mv, atk, def, lost)
  if cp > 0.0 && sample_hit(rng, cp) {
    mark_confusion(state, target, rng.int(limit=4) + 2)
  }
  let ch = cute_charm_p(state, actor, target, mv, atk, def, lost)
  if ch > 0.0 && sample_hit(rng, ch) {
    let origin = live_slot(state, actor)
    try_infatuate(state, origin, at_or0(state.pos, slot_index(target)), atk)
  }
}

///|
fn apply_confusion_self_damage(
  state : DoubleFieldHp,
  origin : @doubles.DoubleSlot,
  mon : Combatant,
  status : @model.StatusCondition,
) -> Unit {
  let dmg = confusion_self_damage(
    mon,
    read_ranks(state, slot_index(origin)),
    status,
    state.weather,
    state.field,
  )
  inflict(state, origin, dmg)
}

///|
fn act_while_confused(
  cache : DoubleEvalCache,
  state : DoubleFieldHp,
  actors : Array[DoubleActor],
  actor_idx : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
  finish : (DoubleFieldHp) -> Double,
  branch_secondary : Bool,
  origin : @doubles.DoubleSlot,
  keep : @model.StatusCondition,
  time : Int,
  p : Double,
) -> Double {
  if p <= 0.0 {
    return 0.0
  }
  set_status(state, origin, keep)
  let idx = slot_index(origin)
  if time <= 0 {
    return p *
      eval_actor_move(
        cache, state, actors, actor_idx, my, opp, finish, branch_secondary,
      )
  }
  let left = time - 1
  if left <= 0 {
    state.confusion = with_nibble(state.confusion, idx, 0)
    return p *
      eval_actor_move(
        cache, state, actors, actor_idx, my, opp, finish, branch_secondary,
      )
  }
  let hit = copy_field(state)
  hit.confusion = with_nibble(hit.confusion, idx, left)
  let mon = battle_mon(state, actors[actor_idx].is_me, actors[actor_idx].squad, my, opp)
  apply_confusion_self_damage(hit, origin, mon, keep)
  state.confusion = with_nibble(state.confusion, idx, left)
  p * CONFUSION_SELF_HIT_RATE *
  turn_after(cache, hit, actors, actor_idx + 1, my, opp, finish, branch_secondary) +
  p * (1.0 - CONFUSION_SELF_HIT_RATE) *
  eval_actor_move(cache, state, actors, actor_idx, my, opp, finish, branch_secondary)
}

///|
fn after_attract_stop(
  cache : DoubleEvalCache,
  state : DoubleFieldHp,
  actors : Array[DoubleActor],
  actor_idx : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
  finish : (DoubleFieldHp) -> Double,
  branch_secondary : Bool,
  origin : @doubles.DoubleSlot,
  st : @model.StatusCondition,
  time : Int,
  p : Double,
) -> Double {
  if p <= 0.0 {
    return 0.0
  }
  match st {
    @model.Paralyze => {
      let stop = copy_field(state)
      set_status(stop, origin, @model.Paralyze)
      p * PARALYZE_SKIP_RATE *
      turn_after(
        cache, stop, actors, actor_idx + 1, my, opp, finish, branch_secondary,
      ) +
      act_while_confused(
        cache, state, actors, actor_idx, my, opp, finish, branch_secondary,
        origin, @model.Paralyze, time, p * (1.0 - PARALYZE_SKIP_RATE),
      )
    }
    other =>
      act_while_confused(
        cache, state, actors, actor_idx, my, opp, finish, branch_secondary,
        origin, other, time, p,
      )
  }
}

///|
fn step_held_sleep(st : @model.StatusCondition) -> @model.StatusCondition {
  match st {
    @model.Sleep(n) => @model.Sleep(n - 1)
    @model.RestSleep(n) => @model.RestSleep(n - 1)
    other => other
  }
}

///|
fn eval_while_volatile(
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
  let st0 = status_at(state, origin)
  if confusion_held_through_sleep(st0) {
    set_status(state, origin, step_held_sleep(st0))
    return turn_after(
      cache, state, actors, actor_idx + 1, my, opp, finish, branch_secondary,
    )
  }
  let mon = battle_mon(state, actor.is_me, actor.squad, my, opp)
  let thaws = match move_of_actor(actor, my, opp) {
    Some(mv) => mc_move_thaws_user(mon, mv)
    None => false
  }
  let prefixes = confusion_awake_prefixes(st0, thaws)
  let time = nibble_at(state.confusion, slot_index(origin))
  let n = prefixes.length()
  if n == 0 {
    return eval_actor_move(
      cache, state, actors, actor_idx, my, opp, finish, branch_secondary,
    )
  }
  let mut acc = 0.0
  for i in 0..<n {
    let (p_pre, st, awake) = prefixes[i]
    if p_pre > 0.0 {
      let s = if i == n - 1 { state } else { copy_field(state) }
      if !awake {
        set_status(s, origin, st)
        acc = acc +
          p_pre *
          turn_after(cache, s, actors, actor_idx + 1, my, opp, finish, branch_secondary)
      } else if attract_live(s, origin) {
        let stop = copy_field(s)
        set_status(stop, origin, st)
        acc = acc +
          p_pre *
          ATTRACT_IMMOBILIZE_RATE *
          turn_after(
            cache, stop, actors, actor_idx + 1, my, opp, finish, branch_secondary,
          )
        acc = acc +
          after_attract_stop(
            cache, s, actors, actor_idx, my, opp, finish, branch_secondary, origin,
            st, time, p_pre * (1.0 - ATTRACT_IMMOBILIZE_RATE),
          )
      } else {
        acc = acc +
          after_attract_stop(
            cache, s, actors, actor_idx, my, opp, finish, branch_secondary, origin,
            st, time, p_pre,
          )
      }
    }
  }
  acc
}

///|
fn pick_awake_prefix(
  rng : @random.Rand,
  prefixes : Array[(Double, @model.StatusCondition, Bool)],
) -> (@model.StatusCondition, Bool) {
  let n = prefixes.length()
  if n == 0 {
    return (@model.None, true)
  }
  let u = rollout_unit(rng)
  let mut chosen = n - 1
  let mut acc = 0.0
  let mut found = false
  for i in 0..<n {
    if !found {
      let (p, _, _) = prefixes[i]
      acc = acc + p
      if u < acc {
        chosen = i
        found = true
      }
    }
  }
  let (_, st, awake) = prefixes[chosen]
  (st, awake)
}

///|
/// 行動するなら true。状態・カウンタ・自傷 HP は書き換える。
fn sample_while_volatile(
  state : DoubleFieldHp,
  actor : DoubleActor,
  rng : @random.Rand,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Bool {
  let origin = live_slot(state, actor)
  let st0 = status_at(state, origin)
  if confusion_held_through_sleep(st0) {
    set_status(state, origin, step_held_sleep(st0))
    return false
  }
  let mon = battle_mon(state, actor.is_me, actor.squad, my, opp)
  let thaws = match move_of_actor(actor, my, opp) {
    Some(mv) => mc_move_thaws_user(mon, mv)
    None => false
  }
  let prefixes = confusion_awake_prefixes(st0, thaws)
  let (st, awake) = pick_awake_prefix(rng, prefixes)
  if !awake {
    set_status(state, origin, st)
    return false
  }
  if attract_live(state, origin) && sample_hit(rng, ATTRACT_IMMOBILIZE_RATE) {
    set_status(state, origin, st)
    return false
  }
  let keep = match st {
    @model.Paralyze => {
      if sample_hit(rng, PARALYZE_SKIP_RATE) {
        set_status(state, origin, @model.Paralyze)
        return false
      }
      @model.Paralyze
    }
    other => other
  }
  set_status(state, origin, keep)
  let idx = slot_index(origin)
  let time = nibble_at(state.confusion, idx)
  if time <= 0 {
    return true
  }
  let left = time - 1
  if left <= 0 {
    state.confusion = with_nibble(state.confusion, idx, 0)
    return true
  }
  state.confusion = with_nibble(state.confusion, idx, left)
  if sample_hit(rng, CONFUSION_SELF_HIT_RATE) {
    apply_confusion_self_damage(state, origin, mon, keep)
    return false
  }
  true
}
