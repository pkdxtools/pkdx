///|
/// ダブルの設置。層のダメージ・地面・どく・素早さはシングルの `hazard.mbt`
/// を呼ぶ。盤面はスロットではなくサイド（自 0..3、相手 4..7:
/// ステルスロック、まきびし、どくびし、ねばねばネット）。
///
/// 張る（`waza.json` available = 1、target 11、命中 101）:
/// ステルスロック / まきびし / どくびし / ねばねばネット。
/// 本文は `WAZAINFO_SYN_446` / `_191` / `_390` / `_564`
/// 「相手の場を … 状態にする。」場（target 11）は
/// `double_entry.mbt` の引きつけ対象外（このゆびとまれもひらいしんも寄せない）。
/// まもる・ワイドガードも通さない（ポケモンを選ばない）。
/// 命中してから張る。マジックミラーは相手側の生存者のどちらかが持っていれば
/// 使用者側へ跳ね返す。使用者自身もミラーなら不発（シングルと同じ）。
/// 味方のミラーは二度目の跳ね返しにしない。かたやぶりは跳ね返さない。
///
/// 命中したダメージ技の追加設置（target 0、命中 90）:
/// がんせきアックス `_830` はステルスロック、ひけん・ちえなみ `_845` はまきびし。
/// 引きつけ（このゆびとまれ / いかりのこな / ひらいしん）で着地点が決まってから、
/// その着弾が無効でなければ相手の場に 1 層。ちからずくは足さない。
/// ひんしにしても張る。範囲ではないので層は 1 回。
///
/// 外す（available = 1）:
/// こうそくスピン `_229`（target 0）は命中で味方の場の 4 つと自分のバインドを外し素早さ +1。
/// キラースピン `_866`（target 5、相手全員）は、身代わりが一撃を全部吸った対象を除き、命中した対象ごとにどくを試し、
/// 味方の場と自分のバインドは 1 回外す。きりばらい `_432`（target 0）は当たった側の 4 つ。
/// まもるでは止まる。命中で相手の回避を 1 段階下げる。壁は当たった側を割る。フィールドは外さない。
/// おかたづけ `_882`（target 7）は両側と攻撃・素早さ +1。両側の身代わりも外す（`dsub_clear_all`）。
/// コートチェンジ `_756`（target 10）は設置が 1 つでもあるとき 4 種を入れ替える。
/// こうそくスピンとキラースピンは `bind_live != 0` のとき自分のバインドも外す。
/// やどりぎのタネはダブルの状態に無い。
/// ホイールスピンは available = 0 なので入れない。
///
/// 先発と控えのどちらにも設置へ触る技が無いときは `hazard_live = 0`。
/// 着弾時の再ダメージ計算と設置技の分岐は通さない。
/// 層が 0 のあいだは交代順のソートもせず、入場フラグだけ戻す。
/// 発動は交代とひんし補充で入ったスロットだけ。先発には掛けない。
/// 同じターンに入った両スロットは、素早さの速い方から
/// ステルスロック、まきびし、ねばねばネット、どくびしの順（`apply_entry_hazards`）。
/// どくタイプが層を吸うと、遅い味方は吸われたあとの層を見る。
/// いかくより前。ひんしにしたスロットはいかくを撃たない。
/// 地面・マジックガード・ふうせん・くろいてっきゅうはシングルと同じ。
/// あつぞこブーツとキョダイコウジンは itemname に無い。

///|
fn hazard_base(mine : Bool) -> Int {
  if mine { 0 } else { 4 }
}

///|
fn hazard_at(state : DoubleFieldHp, mine : Bool, kind : Int) -> Int {
  if state.hazards.length() < 8 {
    return 0
  }
  let base = hazard_base(mine)
  let i = match kind {
    HAZARD_STEALTH => base
    HAZARD_SPIKES => base + 1
    HAZARD_TOXIC => base + 2
    _ => base + 3
  }
  state.hazards[i]
}

///|
fn double_side_hazard(state : DoubleFieldHp, mine : Bool) -> Bool {
  side_has_hazard(
    hazard_at(state, mine, HAZARD_STEALTH),
    hazard_at(state, mine, HAZARD_SPIKES),
    hazard_at(state, mine, HAZARD_TOXIC),
    hazard_at(state, mine, HAZARD_WEB),
  )
}

///|
fn any_double_hazard(state : DoubleFieldHp) -> Bool {
  double_side_hazard(state, true) || double_side_hazard(state, false)
}

///|
fn add_hazard_layer(state : DoubleFieldHp, mine : Bool, kind : Int) -> Unit {
  if state.hazards.length() < 8 || kind == 0 {
    return
  }
  let base = hazard_base(mine)
  let i = match kind {
    HAZARD_STEALTH => base
    HAZARD_SPIKES => base + 1
    HAZARD_TOXIC => base + 2
    _ => base + 3
  }
  state.hazards[i] = bump_layer(state.hazards[i], hazard_cap(kind))
}

///|
fn clear_hazard_side(state : DoubleFieldHp, mine : Bool) -> Unit {
  if !double_side_hazard(state, mine) {
    return
  }
  let base = hazard_base(mine)
  for k in 0..<4 {
    state.hazards[base + k] = 0
  }
}

///|
fn swap_double_hazards(state : DoubleFieldHp) -> Unit {
  if state.hazards.length() < 8 || !any_double_hazard(state) {
    return
  }
  for i in 0..<4 {
    let t = state.hazards[i]
    state.hazards[i] = state.hazards[i + 4]
    state.hazards[i + 4] = t
  }
}

///|
fn side_has_magic_bounce(
  state : DoubleFieldHp,
  mine : Bool,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Bool {
  let slots = if mine {
    [@doubles.MyLeft, @doubles.MyRight]
  } else {
    [@doubles.FoeLeft, @doubles.FoeRight]
  }
  for slot in slots {
    if hp_at(state, slot) > 0 &&
      defender_of(state, slot, my, opp).ability == "マジックミラー" {
      return true
    }
  }
  false
}

///|
/// 命中した設置技を張る。跳ね返し先は使用者のサイド。
fn commit_hazard_setter(
  state : DoubleFieldHp,
  actor : DoubleActor,
  mv : @model.Move,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  let kind = hazard_setter_kind(mv.name)
  if kind == 0 {
    return
  }
  let atk = battle_mon(state, actor.is_me, actor.squad, my, opp)
  let onto_mine = !actor.is_me
  let bounced = !is_mold_breaker_ability(atk.ability) &&
    side_has_magic_bounce(state, onto_mine, my, opp)
  if bounced && atk.ability == "マジックミラー" {
    return
  }
  let mine = if bounced { actor.is_me } else { onto_mine }
  add_hazard_layer(state, mine, kind)
}

///|
fn commit_court_change(state : DoubleFieldHp) -> Unit {
  swap_double_hazards(state)
}

///|
fn raise_own_stage(
  state : DoubleFieldHp,
  slot : @doubles.DoubleSlot,
  ability : String,
  stat : Int,
  delta : Int,
) -> Unit {
  let i = slot_index(slot)
  let cur = field_rank(state, i, stat)
  let next = clamp_rank_for(ability, cur + self_stage_delta(ability, delta))
  if next != cur {
    set_rank(state, i, stat, next)
  }
}

///|
fn hazard_move_immune(
  atk : Combatant,
  def : Combatant,
  mv : @model.Move,
) -> Bool {
  if mv.power <= 0 || mv.category == @model.Status {
    return false
  }
  let input = { ..build_input_with_ranks(atk, def, mv, 0, 0), is_double: true }
  @damage.calc_damage(input).is_immune
}

///|
fn poison_from_killer_spin(
  state : DoubleFieldHp,
  target : @doubles.DoubleSlot,
  mv : @model.Move,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  if mv.name != "キラースピン" || mv.status_effect is Some(_) {
    return
  }
  if hp_at(state, target) <= 0 || status_at(state, target) != @model.None {
    return
  }
  let eff = defender_of(state, target, my, opp)
  let kind = @model.PoisonKind
  let t1 = eff.pokemon.type1
  let t2 = eff.pokemon.type2
  if @model.immune_to_status(kind, t1, t2) {
    return
  }
  if state.field != @model.Field::None &&
    field_blocks_status(state.field, kind) &&
    @damage.is_grounded(
      type1=t1,
      type2=t2,
      ability=eff.ability,
      item=eff.item,
    ) {
    return
  }
  if ability_blocks_status(
    eff.ability,
    kind,
    weather=state.weather,
    type1=t1,
    type2=t2,
  ) {
    return
  }
  if ally_blocks_status(ally_mon(state, target, my, opp), kind, t1, t2, false) {
    return
  }
  set_status(state, target, @model.inflict_status(kind))
}

///|
/// 引きつけと命中のあとの着弾。無効なら設置も除去もしない。
fn on_hazard_connect(
  state : DoubleFieldHp,
  actor : DoubleActor,
  target : @doubles.DoubleSlot,
  mv : @model.Move,
  my : Array[Combatant],
  opp : Array[Combatant],
  absorbed_whole : Bool,
) -> Unit {
  if state.hazard_live == 0 || !move_touches_hazards(mv.name) {
    return
  }
  let atk = battle_mon(state, actor.is_me, actor.squad, my, opp)
  if mv.power > 0 &&
    mv.category != @model.Status &&
    hazard_move_immune(atk, defender_of(state, target, my, opp), mv) {
    return
  }
  let kind = hazard_on_hit_kind(mv.name)
  if kind != 0 && !ability_strips_secondaries(atk.ability) {
    add_hazard_layer(state, !actor.is_me, kind)
  }
  if mv.name == "きりばらい" {
    clear_hazard_side(state, slot_is_mine(target))
    return
  }
  if mv.name == "おかたづけ" {
    clear_hazard_side(state, true)
    clear_hazard_side(state, false)
    dsub_clear_all(state)
    let slot = live_slot(state, actor)
    let before = rank_before(state, slot_index(slot))
    if !move_has_self_stat(mv, 0) {
      raise_own_stage(state, slot, atk.ability, 0, 1)
    }
    if !move_has_self_stat(mv, 4) {
      raise_own_stage(state, slot, atk.ability, 4, 1)
    }
    settle_double_slot(state, slot_index(slot), before, my, opp)
    return
  }
  if clears_user_hazards(mv.name) {
    clear_hazard_side(state, actor.is_me)
    if state.bind_live != 0 {
      clear_bind_slot(state, slot_index(live_slot(state, actor)))
    }
    if mv.name == "こうそくスピン" && !move_has_self_stat(mv, 4) {
      let slot = live_slot(state, actor)
      let before = rank_before(state, slot_index(slot))
      raise_own_stage(state, slot, atk.ability, 4, 1)
      settle_double_slot(state, slot_index(slot), before, my, opp)
    }
    if !absorbed_whole {
      poison_from_killer_spin(state, target, mv, my, opp)
    }
  }
}

///|
fn eval_accurate_side(
  cache : DoubleEvalCache,
  state : DoubleFieldHp,
  actors : Array[DoubleActor],
  actor_idx : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
  finish : (DoubleFieldHp) -> Double,
  branch_secondary : Bool,
  mv : @model.Move,
  apply : (DoubleFieldHp) -> Unit,
) -> Double {
  let p = double_side_hit_probability(state, actors[actor_idx], mv.accuracy)
  if p <= 0.0 {
    return turn_after(
      cache, state, actors, actor_idx + 1, my, opp, finish, branch_secondary,
    )
  }
  if p >= 1.0 {
    apply(state)
    return turn_after(
      cache, state, actors, actor_idx + 1, my, opp, finish, branch_secondary,
    )
  }
  let hit = copy_field(state)
  apply(hit)
  let v_hit = turn_after(
    cache, hit, actors, actor_idx + 1, my, opp, finish, branch_secondary,
  )
  let v_miss = turn_after(
    cache, state, actors, actor_idx + 1, my, opp, finish, branch_secondary,
  )
  p * v_hit + (1.0 - p) * v_miss
}

///|
fn sample_accurate_side(
  state : DoubleFieldHp,
  actor : DoubleActor,
  rng : @random.Rand,
  mv : @model.Move,
  apply : (DoubleFieldHp) -> Unit,
) -> Unit {
  if sample_hit(rng, double_side_hit_probability(state, actor, mv.accuracy)) {
    apply(state)
  }
}

///|
fn keeps_hazard_move(name : String) -> Bool {
  is_hazard_setter(name) ||
  name == "きりばらい" ||
  name == "おかたづけ" ||
  name == "コートチェンジ"
}

///|
fn move_touches_hazards(name : String) -> Bool {
  keeps_hazard_move(name) ||
  hazard_on_hit_kind(name) != 0 ||
  clears_user_hazards(name)
}

///|
fn combatant_has_hazard_move(mon : Combatant) -> Bool {
  for mv in mon.moves {
    if move_touches_hazards(mv.name) {
      return true
    }
  }
  false
}

///|
/// 先発と控えのどちらにも設置へ触る技が無い。
fn roster_has_hazard_move(
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Bool {
  for mon in my {
    if combatant_has_hazard_move(mon) {
      return true
    }
  }
  for mon in opp {
    if combatant_has_hazard_move(mon) {
      return true
    }
  }
  false
}

///|
fn pack_hazard_layers(state : DoubleFieldHp) -> Int {
  let mut p = 0
  let n = if state.hazards.length() < 8 { state.hazards.length() } else { 8 }
  for i in 0..<n {
    p = p * 4 + at_or0(state.hazards, i)
  }
  p
}

///|
fn mark_hazard_entry(state : DoubleFieldHp, idx : Int) -> Unit {
  if idx >= 0 && idx < state.hazard_in.length() {
    state.hazard_in[idx] = 1
  }
}

///|
fn hazard_faster(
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
fn hazard_switch_order(
  state : DoubleFieldHp,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Array[Int] {
  let raw : Array[Int] = []
  let n = if state.hazard_in.length() < 4 { state.hazard_in.length() } else { 4 }
  for i in 0..<n {
    if state.hazard_in[i] != 0 && hp_at(state, slot_of_index(i)) > 0 {
      raw.push(i)
    }
    state.hazard_in[i] = 0
  }
  let mut out : Array[Int] = []
  for a in raw {
    let mut i = 0
    while i < out.length() && hazard_faster(state, out[i], a, my, opp) {
      i = i + 1
    }
    let next : Array[Int] = []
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
fn apply_one_entry_hazard(
  state : DoubleFieldHp,
  idx : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  let slot = slot_of_index(idx)
  if hp_at(state, slot) <= 0 {
    return
  }
  let mine = idx < 2
  if !double_side_hazard(state, mine) {
    return
  }
  let mon = defender_of(state, slot, my, opp)
  let hps = [hp_at(state, slot)]
  let st = [status_at(state, slot)]
  let before = rank_before(state, idx)
  let ranks = read_ranks(state, idx)
  let toxic_next = apply_entry_hazards(
    [mon],
    0,
    [false],
    hps,
    st,
    ranks,
    hazard_at(state, mine, HAZARD_STEALTH),
    hazard_at(state, mine, HAZARD_SPIKES),
    hazard_at(state, mine, HAZARD_TOXIC),
    hazard_at(state, mine, HAZARD_WEB),
    @model.Weather::None,
  )
  set_hp(state, slot, hps[0])
  set_status(state, slot, st[0])
  write_ranks(state, idx, ranks)
  settle_double_slot(state, idx, before, my, opp)
  if state.hazards.length() >= 8 {
    state.hazards[hazard_base(mine) + 2] = toxic_next
  }
}

///|
/// `hazard_in` が立っているスロットだけ。速い方から。フラグは戻す。
fn apply_pending_entry_hazards(
  state : DoubleFieldHp,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  if !any_double_hazard(state) {
    let n = if state.hazard_in.length() < 4 {
      state.hazard_in.length()
    } else {
      4
    }
    for i in 0..<n {
      state.hazard_in[i] = 0
    }
    return
  }
  let order = hazard_switch_order(state, my, opp)
  for idx in order {
    apply_one_entry_hazard(state, idx, my, opp)
  }
}
