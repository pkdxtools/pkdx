///|
/// ダブルの割合反動、自滅、吸収、自分を回復する変化技。
///
/// 量の式はシングルの `apply_recoil` / `apply_healing` をそのまま呼ぶ。
/// 割合は切り捨てで、1 以上のときは最小 1。Showdown の `Math.round` には
/// 合わせない（シングルと揃える）。
///
/// 範囲の反動は対象ごとの実ダメージ（HP が減った分）を足して 1 回。
/// Showdown `hitStepMoveHitLoop` が `move.totalDamage` を対象のあいだ足し、
/// そのあと `applyRecoilDamage` を 1 回呼ぶ。champout の技説明に合計か
/// 対象ごとかは書いていない。
/// 吸収は対象ごと。Showdown `spreadDamage`（gen>4）が対象のダメージで
/// 回復量を出してから `heal` する。ヘドロえきはその対象の特性で反転する。
///
/// 1 体への順は、ダメージ、吸収、状態異常、対象が尽きたあと反動、
/// 自分への変化回復、自滅。自滅は外したとき・守られたとき・タイプ無効でも
/// 使用者を瀕死にする。しめりけが生きている場にいれば攻撃技の自滅（じばく・だいばくはつ）は
/// 技自体を出さない（ダメージも自滅も無い）。変化技の自滅（おきみやげ）は しめりけ では止めない
/// （Showdown の しめりけ は explosion / mindblown / mistyexplosion / selfdestruct、いずれも攻撃技）。
/// いしあたま / マジックガードは割合反動だけを止める。`apply_recoil` 自体は
/// 変えない（シングルの出力を変えない）。最大 HP 反動とわるあがきはここでは
/// 扱わない。
///
/// 回復の最大 HP は盤面と同じ `combatant_max_hp`。天候は無いので天候依存回復は
/// `Weather::None`（既定の 1/2）。ねむるは `RestSleep` を 400+n でメモに残す。
/// やどりぎのタネ・いたみわけ・ねがいごとは状態を増やさないので no-op のまま。

///|
fn blocks_percent_recoil(ability : String) -> Bool {
  ability == "いしあたま" || ability == "マジックガード"
}

///|
fn damp_blocks(state : DoubleFieldHp, my : Array[Combatant], opp : Array[Combatant]) -> Bool {
  let slots = [
    @doubles.MyLeft, @doubles.MyRight, @doubles.FoeLeft, @doubles.FoeRight,
  ]
  let mut blocked = false
  for slot in slots {
    if hp_at(state, slot) > 0 && defender_of(state, slot, my, opp).ability == "しめりけ" {
      blocked = true
    }
  }
  blocked
}

///|
/// しめりけが生きている場で、この技を出さないか。しめりけは攻撃技の自滅 (じばく・だいばくはつ) だけを
/// 止める。変化技の自滅 (おきみやげ) は止めない (Showdown: しめりけ は攻撃技の自爆 id だけを拒否する)。
/// 既存データに変化技の self_ko は無いので、この条件の変更は攻撃技の出力を変えない。
fn damp_stops_move(
  mv : @model.Move,
  state : DoubleFieldHp,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Bool {
  mv.self_ko && mv.category != @model.Status && damp_blocks(state, my, opp)
}

///|
fn move_heals_self(mv : @model.Move) -> Bool {
  match mv.healing {
    Some(@model.FixedFraction(_, _)) => true
    Some(@model.WeatherDependent(_, _, _, _, _, _)) => true
    Some(@model.Rest) => true
    _ => false
  }
}

///|
fn recoil_parts(mv : @model.Move) -> (Int, Int) {
  if mv.recoil_num <= 0 || mv.recoil_den <= 0 {
    (0, 1)
  } else {
    (mv.recoil_num, mv.recoil_den)
  }
}

///|
fn drain_parts(mv : @model.Move) -> (Int, Int) {
  match mv.healing {
    Some(@model.Drain(n, d)) =>
      if n <= 0 || d <= 0 {
        (0, 1)
      } else {
        (n, d)
      }
    _ => (0, 1)
  }
}

///|
fn frac_le(an : Int, ad : Int, bn : Int, bd : Int) -> Bool {
  an * bd <= bn * ad
}

///|
fn frac_eq(an : Int, ad : Int, bn : Int, bd : Int) -> Bool {
  an * bd == bn * ad
}

///|
/// 残す技が、落とす技より使用者の HP を悪くしない。
/// 反動割合は残す側が同じか小さい。自滅は落とす側も自滅のときだけ。
/// 葉より前では自滅の有無が同じときだけ（自滅は次のターンの補充を早める）。
/// 吸収割合は残す側が同じか大きい。ヘドロえきの相手がいれば同じときだけ。
/// 割合の比較だけなので、威力差で実回復が逆転していても残す
/// （落とす方向には倒さない）。
fn self_hp_not_worse(
  keeper : @model.Move,
  dropped : @model.Move,
  leaf? : Bool = true,
  ooze? : Bool = false,
) -> Bool {
  if keeper.self_ko && !dropped.self_ko {
    return false
  }
  if !leaf && keeper.self_ko != dropped.self_ko {
    return false
  }
  let (kn, kd) = recoil_parts(keeper)
  let (dn, dd) = recoil_parts(dropped)
  if !frac_le(kn, kd, dn, dd) {
    return false
  }
  let (kdrain_n, kdrain_d) = drain_parts(keeper)
  let (ddrains_n, ddrains_d) = drain_parts(dropped)
  if ooze {
    frac_eq(ddrains_n, ddrains_d, kdrain_n, kdrain_d)
  } else {
    frac_le(ddrains_n, ddrains_d, kdrain_n, kdrain_d)
  }
}

///|
fn self_cost_equal(a : @model.Move, b : @model.Move) -> Bool {
  if a.self_ko != b.self_ko {
    return false
  }
  let (an, ad) = recoil_parts(a)
  let (bn, bd) = recoil_parts(b)
  if !frac_eq(an, ad, bn, bd) {
    return false
  }
  let (adn, add) = drain_parts(a)
  let (bdn, bdd) = drain_parts(b)
  frac_eq(adn, add, bdn, bdd)
}

///|
fn write_user_healing(
  state : DoubleFieldHp,
  slot : @doubles.DoubleSlot,
  mon : Combatant,
  mv : @model.Move,
  dmg : Int,
  defender_ability : String,
) -> Unit {
  if hp_at(state, slot) <= 0 {
    return
  }
  let hps = [hp_at(state, slot)]
  let sts = [status_at(state, slot)]
  if state.board_live == 0 {
    apply_healing(
      mv,
      0,
      hps,
      combatant_max_hp(mon),
      @model.Weather::None,
      sts,
      mon.ability,
      dmg,
      defender_ability,
      field=@model.Field::None,
      attacker_grounded=true,
      attacker_type1=mon.pokemon.type1,
      attacker_type2=mon.pokemon.type2,
    )
  } else {
    apply_healing(
      mv,
      0,
      hps,
      combatant_max_hp(mon),
      state.weather,
      sts,
      mon.ability,
      dmg,
      defender_ability,
      field=state.field,
      attacker_grounded=@damage.is_grounded(
        type1=mon.pokemon.type1,
        type2=mon.pokemon.type2,
        ability=mon.ability,
        item=mon.item,
      ),
      attacker_type1=mon.pokemon.type1,
      attacker_type2=mon.pokemon.type2,
    )
  }
  set_hp(state, slot, hps[0])
  set_status(state, slot, sts[0])
}

///|
fn apply_double_drain(
  state : DoubleFieldHp,
  actor : DoubleActor,
  mv : @model.Move,
  lost : Int,
  defender_ability : String,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  match mv.healing {
    Some(@model.Drain(_, _)) => ()
    _ => return
  }
  if lost <= 0 {
    return
  }
  let origin = live_slot(state, actor)
  let mon = battle_mon(state, actor.is_me, actor.squad, my, opp)
  write_user_healing(state, origin, mon, mv, lost, defender_ability)
}

///|
/// 対象が尽きたあとの使用者側。反動は合計ダメージに 1 回。
/// 自分への変化回復は、守られず解決した対象が 1 体でもあるとき。
/// 自滅はそれより後で HP を 0 にする。
fn finish_double_self(
  state : DoubleFieldHp,
  actor : DoubleActor,
  dealt : Int,
  landed : Bool,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  let hit = state.recharge_hit
  state.recharge_hit = 0
  if state.effect_live != 0 {
    apply_self_stats(state, actor, dealt, landed, my, opp)
  }
  match move_of_actor(actor, my, opp) {
    None => ()
    Some(mv) => {
      let origin = live_slot(state, actor)
      let mon = battle_mon(state, actor.is_me, actor.squad, my, opp)
      if hp_at(state, origin) > 0 && !blocks_percent_recoil(mon.ability) {
        let hps = [hp_at(state, origin)]
        apply_recoil(hps, 0, mv, dealt)
        set_hp(state, origin, hps[0])
      }
      if landed && hp_at(state, origin) > 0 && move_heals_self(mv) {
        write_user_healing(state, origin, mon, mv, 0, "")
      }
      if mv.self_ko {
        set_hp(state, origin, 0)
      }
      if hit != 0 && hp_at(state, origin) > 0 {
        recharge_mark_next(state, actor.is_me, actor.squad)
      }
    }
  }
}
