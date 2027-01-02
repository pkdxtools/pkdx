///|
fn sp_pokemon(name : String, hp : Int, spe : Int) -> @model.Pokemon {
  mk_pokemon(name, "ノーマル", "", hp, 100, 100, 100, 100, spe)
}

///|
fn sp_dp_and_mc(
  own : Array[Combatant],
  opp : Array[Combatant],
  seed : UInt64,
) -> (Double, Double) {
  let state = pl_parity_state(own, opp)
  let cache : @hashmap.HashMap[SwitchingGameState, Double] = @hashmap.HashMap([])
  let stats = new_stats_with_progress(noop_progress, 0)
  let dmg = new_damage_cache()
  let dp = value(state, own, opp, 3, cache, stats, dmg)
  let mc = team_monte_carlo_value(own, opp, 64, seed, turn_limit=3)
  (dp, mc)
}

///|
test "MC/DP parity: みがわりは たいあたり を吸う (残 HP が残る)" {
  crit_override(Some(false))
  let sub = mk_move("みがわり", "ノーマル", @model.Status, 0, accuracy=101)
  let tackle = mk_move("たいあたり", "ノーマル", @model.Physical, 40)
  let own = [pl_cmb(sp_pokemon("Holder", 200, 120), [sub])]
  let opp = [pl_cmb(sp_pokemon("Foe", 200, 60), [tackle])]
  let (dp, mc) = sp_dp_and_mc(own, opp, 4242UL)
  assert_true((dp - mc).abs() < 0.15)
  crit_override(None)
}

///|
test "MC/DP parity: みがわりは大きな攻撃で割れ、超過は使用者に行かない" {
  crit_override(Some(false))
  let sub = mk_move("みがわり", "ノーマル", @model.Status, 0, accuracy=101)
  let strong = mk_move("ばかぢから", "かくとう", @model.Physical, 150)
  let own = [pl_cmb(sp_pokemon("Holder", 200, 120), [sub])]
  let opp = [pl_cmb(sp_pokemon("Foe", 200, 60), [strong])]
  let (dp, mc) = sp_dp_and_mc(own, opp, 5151UL)
  assert_true((dp - mc).abs() < 0.15)
  crit_override(None)
}

///|
test "MC/DP parity: みがわりは相手の どく を止める" {
  crit_override(Some(false))
  let sub = mk_move("みがわり", "ノーマル", @model.Status, 0, accuracy=101)
  let poison = mk_move(
    "どくどく",
    "どく",
    @model.Status,
    0,
    accuracy=100,
    status_effect=Some((@model.PoisonKind, 100)),
  )
  let own = [pl_cmb(sp_pokemon("Holder", 200, 120), [sub])]
  let opp = [pl_cmb(sp_pokemon("Foe", 200, 60), [poison])]
  let (dp, mc) = sp_dp_and_mc(own, opp, 6262UL)
  assert_true((dp - mc).abs() < 0.15)
  crit_override(None)
}
