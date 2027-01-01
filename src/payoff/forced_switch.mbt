///|
/// 相手を強制交代させる技。優先度 -6。命中して対象が生き残り、生きている控えが
/// いるとき、対象をその控えの一様分布で入れ替える。
/// ドラゴンテール / ともえなげは控えが無ければダメージだけ。
/// ダブルは `double_forced_switch.mbt` が同じ名前判定を使う。
pub fn is_forced_switch_move(name : String) -> Bool {
  name == "ドラゴンテール" ||
  name == "ともえなげ" ||
  name == "ふきとばし" ||
  name == "ほえる"
}

///|
/// 生きている控えスロット。いなければ空。
fn living_bench_slots(active : Int, hps : Array[Int]) -> Array[Int] {
  let out : Array[Int] = []
  for i in 0..<hps.length() {
    if i != active && hps[i] > 0 {
      out.push(i)
    }
  }
  out
}

///|
/// 変化技の強制交代がタイプで無効か。ダメージ技は fanout の hits_count=0 で既に落ちる。
/// ほえる / ふきとばしは `status_move_fails_on_foe` がタイプ無効を見ないので、ここで落とす。
fn forced_switch_type_blocked(
  mv : @model.Move,
  defender : Combatant,
  weather : @model.Weather,
) -> Bool {
  if mv.power > 0 {
    return false
  }
  let move_type = @damage.resolve_effective_move_type(mv, weather, "")
  let (e1, e2) = @damage.move_effectiveness_slots_x4(
    mv.name,
    move_type,
    defender.pokemon.type1,
    defender.pokemon.type2,
  )
  e1 == 0 || e2 == 0
}

///|
/// 命中 leaf へ強制交代を掛ける。対象がひんし、控えがいない、技が違うときは同じ配列。
/// 行き先は生きている控えの一様分布。入場は自発交代と同じ経路。
fn force_switch_hit_leaves(
  leaves : Array[(Double, SwitchingGameState)],
  attacker_is_me : Bool,
  attacker_move : @model.Move,
  my_team : Array[Combatant],
  opp_team : Array[Combatant],
  my_team_base : Array[Combatant],
  opp_team_base : Array[Combatant],
) -> Array[(Double, SwitchingGameState)] {
  if !is_forced_switch_move(attacker_move.name) {
    return leaves
  }
  let defender_is_me = !attacker_is_me
  let out : Array[(Double, SwitchingGameState)] = []
  for leaf in leaves {
    let (p, s) = leaf
    let active = if defender_is_me { s.my_active } else { s.opp_active }
    let hps = if defender_is_me { s.my_hps } else { s.opp_hps }
    if active < 0 || active >= hps.length() || hps[active] <= 0 {
      out.push((p, s))
      continue
    }
    let defender_team = if defender_is_me { my_team } else { opp_team }
    if active < defender_team.length() &&
      forced_switch_type_blocked(attacker_move, defender_team[active], s.weather) {
      out.push((p, s))
      continue
    }
    let benches = living_bench_slots(active, hps)
    if benches.length() == 0 {
      out.push((p, s))
      continue
    }
    let share = p / benches.length().to_double()
    for bench in benches {
      out.push((
        share,
        apply_self_switch_after_hit(
          s, defender_is_me, bench, my_team, opp_team, my_team_base,
          opp_team_base,
        ),
      ))
    }
  }
  out
}

///|
/// MC: 命中した強制交代を、生きている控えから一様に 1 体選んで確定する。
/// 外れ・まもる・タイプ無効・ひんし・控えなしでは引数をそのまま返す。
fn mc_try_forced_switch(
  connected : Bool,
  mv : @model.Move,
  defender_guard : Int,
  attacker_ability : String,
  rng : @random.Rand,
  weather : @model.Weather,
  active : Int,
  team : Array[Combatant],
  hps : Array[Int],
  status : Array[@model.StatusCondition],
  ranks : Array[Int],
  leech : Array[Bool],
  protean : Array[String],
  traced : Array[String],
  flash : Array[Bool],
  crit : Array[Int],
  confusion : Int,
  attract : Int,
  bind : Int,
  perish : Int,
  prot : Array[Int],
  two : Array[Int],
  foe_attract : Int,
  foe_bind : Int,
  hazard_buf : Array[Int],
  own_side : Bool,
  foe_team : Array[Combatant],
  foe_active : Int,
  foe_ranks : Array[Int],
  base : Array[Combatant],
  megaed : Array[Bool],
  foe_base : Array[Combatant],
  foe_megaed : Array[Bool],
  foe_traced : Array[String],
) -> McPivotCarry {
  let keep = McPivotCarry::{
    active, confusion, attract, bind, perish, foe_attract, foe_bind,
  }
  if !connected || !is_forced_switch_move(mv.name) {
    return keep
  }
  if active < 0 || active >= hps.length() || hps[active] <= 0 {
    return keep
  }
  if defender_guard != 0 {
    match protect_interaction(defender_guard, mv, attacker_ability) {
      PvBlock => return keep
      _ => ()
    }
  }
  if active < team.length() &&
    forced_switch_type_blocked(mv, team[active], weather) {
    return keep
  }
  let benches = living_bench_slots(active, hps)
  if benches.length() == 0 {
    return keep
  }
  let bench = benches[rng.int(limit=benches.length())]
  mc_commit_self_switch(
    true, bench, active, team, hps, status, ranks, leech, protean, traced, flash,
    crit, confusion, attract, bind, perish, prot, two, foe_attract, foe_bind,
    hazard_buf, own_side, weather, foe_team, foe_active, foe_ranks, base, megaed,
    foe_base, foe_megaed, foe_traced,
  )
}
