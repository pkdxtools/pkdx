///|
/// ダブルの状態異常。盤面の各ポケモン（先発も控えも、squad 添字）が
/// やけど / どく / もうどく / まひ / ねむり / こおり を持つ。
///
/// 付与・無効・行動不能・ターン終了ダメージはシングルの関数を呼ぶ。
/// `per_side_attempt` / `eot_slip_active` / `ability_blocks_status` /
/// `status_move_fails_on_foe` / `reset_toxic_counter_on_switch`。
/// 定数（`PARALYZE_SKIP_RATE` 0.125、眠り 1/3、こおり 25%）はそちらにある。
///
/// コードはメモキー用の整数。範囲は重ならない。
/// 0 なし、1 まひ、2 やけど、3 どく、100+n もうどく (n=0..15)、
/// 200+n ねむり (n=0..2)、300+n こおり (n=0..2)、400+n ねむる (n=0..2)、
/// 500+n あくび (n=0..1)。ねむるとあくびは別コード。0 に潰すと行動不能や
/// 予告を払わずに評価される。
///
/// ダメージ技の追加効果は、シングルと同じ `1-(1-p)^hits` をヒット数 variant で
/// 平均した 1 回のベルヌーイにする。ダメージ自体は従来どおり平均 1 整数。
/// 範囲の対象ごとに独立。DP の残りターンが 2 以上のときは、確率が 1 未満の
/// 追加効果は枝を分けず付けない（100% と変化技は付ける）。ロールアウトは毎ターン抽選する。

///|
fn encode_status(s : @model.StatusCondition) -> Int {
  match s {
    @model.None => 0
    @model.Paralyze => 1
    @model.Burn => 2
    @model.Poison => 3
    @model.BadPoison(n) => 100 + clamp_counter(n, 15)
    @model.Sleep(n) => 200 + clamp_counter(n, 2)
    @model.Freeze(n) => 300 + clamp_counter(n, 2)
    @model.RestSleep(n) => 400 + clamp_counter(n, 2)
    @model.Drowsy(n) => 500 + clamp_counter(n, 1)
  }
}

///|
fn decode_status(n : Int) -> @model.StatusCondition {
  if n == 1 {
    @model.Paralyze
  } else if n == 2 {
    @model.Burn
  } else if n == 3 {
    @model.Poison
  } else if n >= 100 && n <= 115 {
    @model.BadPoison(n - 100)
  } else if n >= 200 && n <= 202 {
    @model.Sleep(n - 200)
  } else if n >= 300 && n <= 302 {
    @model.Freeze(n - 300)
  } else if n >= 400 && n <= 402 {
    @model.RestSleep(n - 400)
  } else if n >= 500 && n <= 501 {
    @model.Drowsy(n - 500)
  } else {
    @model.None
  }
}

///|
fn clamp_counter(n : Int, hi : Int) -> Int {
  if n < 0 {
    0
  } else if n > hi {
    hi
  } else {
    n
  }
}

///|
fn status_row(s : DoubleFieldHp, mine : Bool) -> Array[Int] {
  if mine {
    s.my_status
  } else {
    s.opp_status
  }
}

///|
fn status_at(s : DoubleFieldHp, slot : @doubles.DoubleSlot) -> @model.StatusCondition {
  let row = status_row(s, slot_is_mine(slot))
  let squad = at_or0(s.pos, slot_index(slot))
  if squad < 0 || squad >= row.length() {
    @model.None
  } else {
    decode_status(row[squad])
  }
}

///|
fn set_status(
  s : DoubleFieldHp,
  slot : @doubles.DoubleSlot,
  st : @model.StatusCondition,
) -> Unit {
  let row = status_row(s, slot_is_mine(slot))
  let squad = at_or0(s.pos, slot_index(slot))
  if squad >= 0 && squad < row.length() {
    row[squad] = encode_status(st)
  }
}

///|
/// 交代で場を離れる側。もうどくのカウンタは 0 に戻し、ほかは残す。
fn reset_status_on_switch_out(s : DoubleFieldHp, slot_idx : Int, squad : Int) -> Unit {
  let row = status_row(s, slot_idx < 2)
  if squad < 0 || squad >= row.length() {
    return
  }
  row[squad] = encode_status(
    reset_toxic_counter_on_switch(decode_status(row[squad])),
  )
}

///|
fn status_code_at(s : DoubleFieldHp, mine : Bool, squad : Int) -> Int {
  let row = status_row(s, mine)
  if squad < 0 || squad >= row.length() {
    0
  } else {
    row[squad]
  }
}

///|
fn double_speed_now(
  state : DoubleFieldHp,
  slot : @doubles.DoubleSlot,
  mon : Combatant,
) -> Int {
  let raw = double_actor_speed_at(mon, spe_rank_at(state, slot))
  let base = if state.board_live == 0 {
    raw
  } else {
    board_speed(mon.ability, state.weather, raw)
  }
  if is_paralyzed(status_at(state, slot)) {
    base / 2
  } else {
    base
  }
}

///|
/// ヒット数回の独立な追加効果で、1 回以上入る確率。ヒット 0 は 0。
/// シングル `maybe_apply_status_fanout` の `1-(1-p)^n` と同じ。
fn status_chance_after_hits(chance : Int, hits : Int) -> Double {
  if chance <= 0 || hits <= 0 {
    return 0.0
  }
  if chance >= 100 {
    return 1.0
  }
  let step = chance.to_double() / 100.0
  let mut q = 1.0
  for i in 0..<hits {
    let _ = i
    q = q * (1.0 - step)
  }
  1.0 - q
}

///|
/// ダメージ計算のヒット数 variant を 1 つの付与確率に潰す。
fn marginal_status_p(r : @model.DamageCalcResult, chance : Int) -> Double {
  if chance <= 0 || r.is_immune {
    return 0.0
  }
  let n = r.variants.length()
  if n == 0 {
    return status_chance_after_hits(chance, 1)
  }
  let mut p = 0.0
  for i in 0..<n {
    let v = r.variants[i]
    p = p + v.probability * status_chance_after_hits(chance, v.hits_count)
  }
  if p <= 0.0 {
    0.0
  } else if p >= 1.0 {
    1.0
  } else {
    p
  }
}

///|
fn is_pure_status_infliction(mv : @model.Move) -> Bool {
  if mv.power > 0 || mv.category != @model.Status {
    return false
  }
  match mv.status_effect {
    Some((_, c)) => c > 0
    None => false
  }
}

///|
fn same_status_effect(a : @model.Move, b : @model.Move) -> Bool {
  match (a.status_effect, b.status_effect) {
    (None, None) => true
    (Some((k1, c1)), Some((k2, c2))) => k1 == k2 && c1 == c2
    _ => false
  }
}

///|
/// 落とす技の追加状態を、残す技が同じ種類で同じかそれ以上の確率で持つか。
fn secondary_covered_by(keeper : @model.Move, dropped : @model.Move) -> Bool {
  match dropped.status_effect {
    None => true
    Some((k, c)) =>
      if c <= 0 {
        true
      } else {
        match keeper.status_effect {
          None => false
          Some((k2, c2)) => k == k2 && c2 >= c
        }
      }
  }
}

///|
fn ally_mon(
  state : DoubleFieldHp,
  slot : @doubles.DoubleSlot,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Combatant? {
  let ally = ally_slot(slot)
  if hp_at(state, ally) <= 0 {
    None
  } else {
    Some(defender_of(state, ally, my, opp))
  }
}

///|
/// 味方の特性で対象を守るのはスイートベールとフラワーベールだけ。
/// じゅうなん等は所持者本人しか守らない。かたやぶりは味方の特性を消さない。
/// フラワーベールは対象がくさのとき（所持者のタイプではない）。
fn ally_blocks_status(
  ally : Combatant?,
  kind : @model.StatusKind,
  type1 : String,
  type2 : String,
  self_inflicted : Bool,
) -> Bool {
  match ally {
    None => false
    Some(a) =>
      if a.ability != "スイートベール" && a.ability != "フラワーベール" {
        false
      } else {
        ability_blocks_status(
          a.ability,
          kind,
          weather=@model.Weather::None,
          type1=type1,
          type2=type2,
          self_inflicted=self_inflicted,
        )
      }
  }
}

///|
/// この命中で状態が入る確率。0 は付かない。変化技は `chance/100`。
/// ダメージ技は `secondary_p`（variant を潰した確率）。ゲートはシングルと同じ。
fn double_status_probability(
  atk : Combatant,
  mv : @model.Move,
  def : Combatant,
  ally : Combatant?,
  self_inflicted : Bool,
  current : @model.StatusCondition,
  hp_lost : Int,
  secondary_p : Double,
  weather? : @model.Weather = @model.Weather::None,
  field? : @model.Field = @model.Field::None,
) -> Double {
  if current != @model.None {
    return 0.0
  }
  let eff = match mv.status_effect {
    None => return 0.0
    Some(x) => x
  }
  let (kind, chance) = eff
  if chance <= 0 {
    return 0.0
  }
  let seen = defender_for_mold_breaker(atk, def)
  if @model.immune_to_status(kind, seen.pokemon.type1, seen.pokemon.type2) {
    return 0.0
  }
  if ability_blocks_status(
    seen.ability,
    kind,
    weather~,
    type1=seen.pokemon.type1,
    type2=seen.pokemon.type2,
    self_inflicted=self_inflicted,
  ) {
    return 0.0
  }
  if ally_blocks_status(
    ally,
    kind,
    seen.pokemon.type1,
    seen.pokemon.type2,
    self_inflicted,
  ) {
    return 0.0
  }
  if field != @model.Field::None &&
    field_blocks_status(field, kind) &&
    @damage.is_grounded(
      type1=seen.pokemon.type1,
      type2=seen.pokemon.type2,
      ability=seen.ability,
      item=seen.item,
    ) {
    return 0.0
  }
  if kind == @model.FreezeKind && weather == @model.Weather::Sun {
    return 0.0
  }
  if mv.power <= 0 {
    let move_type = @damage.resolve_effective_move_type(mv, weather, atk.ability)
    if ability_absorbs_move(seen.ability, mv.name, move_type) {
      return 0.0
    }
    if status_move_fails_on_foe(atk, mv, seen, weather, field~) {
      return 0.0
    }
    if chance >= 100 {
      1.0
    } else {
      chance.to_double() / 100.0
    }
  } else {
    if hp_lost <= 0 {
      return 0.0
    }
    if ability_strips_secondaries(atk.ability) {
      return 0.0
    }
    if ability_blocks_secondary(seen.ability) {
      return 0.0
    }
    if kind == @model.FreezeKind && ability_blocks_freeze(seen.ability) {
      return 0.0
    }
    if secondary_p <= 0.0 {
      0.0
    } else if secondary_p >= 1.0 {
      1.0
    } else {
      secondary_p
    }
  }
}

///|
fn apply_double_eot(
  state : DoubleFieldHp,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  if state.vol_live != 0 && state.confusion != 0 {
    cure_double_confusion_berries(state, my, opp)
  }
  let board = state.board_live != 0
  if board {
    apply_board_residuals(state, my, opp)
  }
  let slots = [
    @doubles.MyLeft, @doubles.MyRight, @doubles.FoeLeft, @doubles.FoeRight,
  ]
  for slot in slots {
    let hp = hp_at(state, slot)
    if hp <= 0 {
      continue
    }
    let mon = defender_of(state, slot, my, opp)
    // たべのこしはシングルと同じく slip の前。分母は盤面の `pokemon.hp`
    // （slip と同じプール）。シングルの EOT が渡す実数値最大 HP とは
    // 盤面の単位が違うだけで、割合 max/16 は `eot_leftovers_heal` のまま。
    let healed0 = eot_leftovers_heal(hp, mon.pokemon.hp, mon.item)
    let healed = if board && state.field == @model.Field::Grassy {
      let hps = [healed0]
      apply_grassy_heal_active(
        0, hps, [mon], [false], mon.pokemon.hp, state.field,
      )
      hps[0]
    } else {
      healed0
    }
    let (next_hp, next_st) = eot_slip_active(
      healed,
      status_slip_max_hp(mon),
      status_at(state, slot),
      ability=mon.ability,
      weather=@model.Weather::None,
      type1=mon.pokemon.type1,
      type2=mon.pokemon.type2,
    )
    set_hp(state, slot, next_hp)
    set_status(state, slot, next_st)
  }
  tick_double_binds(state, my, opp)
  if state.vol_live != 0 && state.attract != 0 {
    scrub_stale_attract(state)
  }
  if board {
    tick_board(state)
  }
}

///|
fn sample_status_attempt(
  rng : @random.Rand,
  status : @model.StatusCondition,
  thaws_user : Bool,
) -> SideAttempt {
  let outs = per_side_attempt(
    status,
    false,
    UseMove(0),
    100,
    thaws_user=thaws_user,
  )
  if outs.length() == 0 {
    return {
      prob: 1.0,
      acts: true,
      action: UseMove(0),
      post_status: status,
      miss: false,
    }
  }
  if outs.length() == 1 {
    return outs[0]
  }
  let u = rollout_unit(rng)
  let mut acc = 0.0
  for o in outs {
    acc = acc + o.prob
    if u < acc {
      return o
    }
  }
  outs[outs.length() - 1]
}

///|
fn thaw_hit_target(
  state : DoubleFieldHp,
  target : @doubles.DoubleSlot,
  mv : @model.Move,
) -> Unit {
  if !@damage.is_thaws_target_move(mv.name) {
    return
  }
  match status_at(state, target) {
    @model.Freeze(_) => set_status(state, target, @model.None)
    _ => ()
  }
}
