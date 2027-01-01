///|
/// 本文に百分率がある能力変化。
///
/// champout `c58cd0e` の `WAZAINFO_SYN_*`。能力は A/B/C/D/S（index 0..4）。
/// 対象 0 は自分、1 は相手。`chance_stat_spec` はダブルも読む。
/// だくりゅう（30%）と ナイトバースト（40%）の命中 -1 もここに載せる。
/// available=0 の技
/// （オクタンほう、どろばくだん、ミラーショット、グラスミキサー）は入れない。
/// ３ぼんのやの急所率 +1 は能力ランクではない。てんのめぐみは tokusei に無く、
/// 既存の確率つき能力変化と同じく確率を倍にしない。
///
/// 確率が 1 未満の追加効果は、ダブルでは `branch_secondary` のときだけ枝を分ける。
/// ちからずくはダメージ技の追加効果を外し、エンジンが追加効果と数えない技だけ
/// 威力を 5325/4096 にする（ひるみ等が既にある技はエンジン側で上がる）。
/// りんぷんは相手への変化だけ止める。クリアボディ系とフラワーベールは相手への
/// 低下だけ。自分の上昇は残す。

///|
/// `(百分率, 対象 0=自分/1=相手, [(能力, 変化量)])`。無い技は `None`。
fn chance_stat_spec(name : String) -> (Int, Int, Array[(Int, Int)])? {
  if name == "サイコキネシス" ||
    name == "むしのさざめき" ||
    name == "きあいだま" ||
    name == "エナジーボール" ||
    name == "だいちのちから" ||
    name == "ラスターカノン" {
    Some((10, 1, [(3, -1)]))
  } else if name == "シャドーボール" {
    Some((20, 1, [(3, -1)]))
  } else if name == "かみくだく" || name == "アクアブレイク" {
    Some((20, 1, [(1, -1)]))
  } else if name == "アイアンテール" {
    Some((30, 1, [(1, -1)]))
  } else if name == "ブレイククロー" || name == "シェルブレード" || name == "３ぼんのや" {
    Some((50, 1, [(1, -1)]))
  } else if name == "ラスターパージ" {
    Some((50, 1, [(3, -1)]))
  } else if name == "ミストボール" {
    Some((50, 1, [(2, -1)]))
  } else if name == "じゃれつく" {
    Some((10, 1, [(0, -1)]))
  } else if name == "ムーンフォース" {
    Some((10, 1, [(2, -1)]))
  } else if name == "はがねのつばさ" {
    Some((10, 0, [(1, 1)]))
  } else if name == "コメットパンチ" {
    Some((20, 0, [(0, 1)]))
  } else if name == "ほのおのまい" {
    Some((50, 0, [(2, 1)]))
  } else if name == "チャージビーム" {
    Some((70, 0, [(2, 1)]))
  } else if name == "げんしのちから" {
    Some((10, 0, [(0, 1), (1, 1), (2, 1), (3, 1), (4, 1)]))
  } else if name == "だくりゅう" {
    Some((30, 1, [(ACC_STAT, -1)]))
  } else if name == "ナイトバースト" {
    Some((40, 1, [(ACC_STAT, -1)]))
  } else {
    None
  }
}

///|
/// シングルの確率つき命中低下。champout available = 1 かつ M-D 本文:
/// だくりゅう `WAZAINFO_SYN_330` 30%、ナイトバースト `WAZAINFO_SYN_539` 40%。
/// どちらも相手の命中を 1 段階下げる。`chance_stat_spec` にも同じ行がある。
fn chance_acc_drop_spec(name : String) -> (Int, Int, Array[(Int, Int)])? {
  if name == "だくりゅう" {
    Some((30, 1, [(ACC_STAT, -1)]))
  } else if name == "ナイトバースト" {
    Some((40, 1, [(ACC_STAT, -1)]))
  } else {
    None
  }
}

///|
fn chance_stat_spec_singles(name : String) -> (Int, Int, Array[(Int, Int)])? {
  match chance_stat_spec(name) {
    Some(s) => Some(s)
    None => chance_acc_drop_spec(name)
  }
}

///|
fn roster_has_chance_acc_drop(
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Bool {
  for mon in my {
    for mv in mon.moves {
      if chance_acc_drop_spec(mv.name) is Some(_) {
        return true
      }
    }
  }
  for mon in opp {
    for mv in mon.moves {
      if chance_acc_drop_spec(mv.name) is Some(_) {
        return true
      }
    }
  }
  false
}

///|
/// 相手への単一低下だけ。自分上昇と複数変化は `None`。
fn chance_stat_of(name : String) -> (Int, Int)? {
  match chance_stat_spec(name) {
    Some((chance, 1, pairs)) =>
      if chance > 0 && pairs.length() == 1 {
        let (stat, delta) = pairs[0]
        Some((stat, delta))
      } else {
        None
      }
    _ => None
  }
}

///|
fn move_with_sheer_chance(mv : @model.Move) -> @model.Move {
  move_with_sheer_chance_spec(mv, chance_stat_spec(mv.name) is Some(_))
}

///|
fn move_with_sheer_chance_singles(mv : @model.Move) -> @model.Move {
  move_with_sheer_chance_spec(mv, chance_stat_spec_singles(mv.name) is Some(_))
}

///|
fn move_with_sheer_chance_spec(mv : @model.Move, listed : Bool) -> @model.Move {
  if !listed {
    return mv
  }
  if @damage.move_has_sheer_force_effect(mv) {
    return mv
  }
  let p = @damage.round5(mv.power, 5325)
  if p == mv.power { mv } else { { ..mv, power: p } }
}

///|
/// 下がったときだけ `Some`。床・無効・ブロックは `None`（同じ配列を共有しない）。
fn chance_dropped_ranks(
  ranks : Array[Int],
  stat : Int,
  delta : Int,
  ability : String,
  type1 : String,
  type2 : String,
) -> Array[Int]? {
  if stat < 0 || stat >= ranks.length() {
    return None
  }
  if ability_blocks_opp_stat_drop(ability, stat, type1~, type2~) {
    return None
  }
  let next = ranks.copy()
  if !apply_opp_stat_drop(ability, next, stat, delta) {
    return None
  }
  apply_opp_drop_reaction(ability, next)
  Some(next)
}

///|
/// 変化した配列だけ `Some`。床・上限・無効・ブロックは `None`。
fn chance_changed_ranks(
  ranks : Array[Int],
  target : Int,
  pairs : Array[(Int, Int)],
  ability : String,
  type1 : String,
  type2 : String,
) -> Array[Int]? {
  if pairs.length() == 0 {
    return None
  }
  if target == 1 && pairs.length() == 1 {
    let (stat, delta) = pairs[0]
    return chance_dropped_ranks(ranks, stat, delta, ability, type1, type2)
  }
  let next = ranks.copy()
  let mut moved = false
  for pair in pairs {
    let (stat, delta) = pair
    if stat < 0 || stat >= next.length() {
      continue
    }
    if target == 0 {
      let before = next[stat]
      apply_self_stage_delta(next, ability, stat, delta)
      if next[stat] != before {
        moved = true
      }
    } else if !ability_blocks_opp_stat_drop(ability, stat, type1~, type2~) &&
      apply_opp_stat_drop(ability, next, stat, delta) {
      moved = true
    }
  }
  if !moved {
    return None
  }
  if target == 1 {
    apply_opp_drop_reaction(ability, next)
  }
  Some(next)
}

///|
fn maybe_apply_chance_stat_fanout(
  state : SwitchingGameState,
  target_is_me : Bool,
  target_slot : Int,
  attacker : Combatant,
  defender : Combatant,
  mv : @model.Move,
  lost : Int,
) -> Array[(Double, SwitchingGameState)] {
  if mv.power > 0 && lost <= 0 {
    return [(1.0, state)]
  }
  match chance_stat_spec_singles(mv.name) {
    None => [(1.0, state)]
    Some((chance, tgt, pairs)) => {
      if chance <= 0 || ability_strips_secondaries(attacker.ability) {
        return [(1.0, state)]
      }
      let seen = defender_for_mold_breaker(attacker, defender)
      if tgt == 1 && ability_blocks_secondary(seen.ability) {
        return [(1.0, state)]
      }
      let self_boost = tgt == 0
      let holder_is_me = if self_boost { !target_is_me } else { target_is_me }
      let holder_slot = if self_boost {
        if holder_is_me { state.my_active } else { state.opp_active }
      } else {
        target_slot
      }
      let hps = if holder_is_me { state.my_hps } else { state.opp_hps }
      if holder_slot < 0 || holder_slot >= hps.length() || hps[holder_slot] <= 0 {
        return [(1.0, state)]
      }
      let holder = if self_boost { attacker } else { seen }
      let ranks = if holder_is_me { state.my_ranks } else { state.opp_ranks }
      match chance_changed_ranks(
        ranks,
        tgt,
        pairs,
        holder.ability,
        holder.pokemon.type1,
        holder.pokemon.type2,
      ) {
        None => [(1.0, state)]
        Some(next) => {
          let changed = chance_stat_state(
            state, holder_is_me, holder_slot, next, holder,
          )
          let p = chance.to_double() / 100.0
          [(1.0 - p, state), (p, changed)]
        }
      }
    }
  }
}

///|
fn chance_stat_state(
  state : SwitchingGameState,
  target_is_me : Bool,
  target_slot : Int,
  ranks : Array[Int],
  defender : Combatant,
) -> SwitchingGameState {
  if state.stat_herb_live != 0 {
    let hps = if target_is_me { state.my_hps } else { state.opp_hps }
    let consumed0 = if target_is_me {
      state.my_item_consumed
    } else {
      state.opp_item_consumed
    }
    if target_slot >= 0 &&
      target_slot < hps.length() &&
      target_slot < consumed0.length() {
      // シングルのランクはアクティブ 1 本。所持者は対象の combatant。
      let consumed = [false]
      apply_held_item_stat_reset(
        [defender], 0, [hps[target_slot]], ranks, consumed,
      )
      if consumed[0] {
        let full = consumed0.copy()
        full[target_slot] = true
        if target_is_me {
          return { ..state, my_ranks: ranks, my_item_consumed: full }
        } else {
          return { ..state, opp_ranks: ranks, opp_item_consumed: full }
        }
      }
    }
  }
  if target_is_me {
    { ..state, my_ranks: ranks }
  } else {
    { ..state, opp_ranks: ranks }
  }
}

///|
/// テクスチャー。`WAZAINFO_SYN_160`: 自分のタイプを覚えている最初の技のタイプにする。
/// シングルは既存の Protean ロック（タイプ1 をそのタイプ、タイプ2 を空）を使う。
/// テラスタル中は Showdown と同じく失敗。すでにその単タイプなら state を変えない。
fn maybe_apply_conversion(
  state : SwitchingGameState,
  attacker_is_me : Bool,
  attacker_slot : Int,
  attacker : Combatant,
  is_mega : Bool,
  mv : @model.Move,
) -> SwitchingGameState {
  if mv.name != "テクスチャー" || attacker.tera_type != "" {
    return state
  }
  if attacker.moves.length() == 0 {
    return state
  }
  let t = attacker.moves[0].type_
  if t == "" {
    return state
  }
  let locks = if attacker_is_me {
    state.my_protean_locked
  } else {
    state.opp_protean_locked
  }
  if attacker_slot < 0 || attacker_slot >= locks.length() {
    return state
  }
  let cur = locks[attacker_slot]
  let eff = effective_combatant(attacker, is_mega, protean_locked=cur)
  if eff.pokemon.type1 == t && eff.pokemon.type2 == "" {
    return state
  }
  let next = locks.copy()
  next[attacker_slot] = t
  if attacker_is_me {
    { ..state, my_protean_locked: next }
  } else {
    { ..state, opp_protean_locked: next }
  }
}

///|
///|
/// MC の追加効果。`extra_live = 0` のときは呼ばない。
/// 確率つきの抽選は、ダメージ技がこの命中で HP を 1 でも減らしたときだけ行う (DP の
/// `maybe_apply_chance_stat_fanout` と同じ `lost <= 0` のゲート。抽選も乱数も消費しない)。
/// `hp_lost` は相手の HP 減少量 (ばけのかわ の chip を含む、`opp_drop_secondary_gated` と同じ量)。
fn apply_mc_v130(
  attacker_team : Array[Combatant],
  attacker_active : Int,
  attacker_ranks : Array[Int],
  attacker_hps : Array[Int],
  attacker_locked : Array[String],
  defender_team : Array[Combatant],
  defender_active : Int,
  defender_ranks : Array[Int],
  defender_hps : Array[Int],
  defender_consumed : Array[Bool],
  mv : @model.Move,
  attacker_ability : String,
  defender_ability : String,
  opp_alive : Bool,
  herb_live : Int,
  hp_lost : Int,
  rng : @random.Rand?,
) -> Unit {
  if mv.name == "テクスチャー" &&
    attacker_active >= 0 &&
    attacker_active < attacker_team.length() &&
    attacker_active < attacker_locked.length() {
    let mon = attacker_team[attacker_active]
    if mon.tera_type == "" && mon.moves.length() > 0 {
      let t = mon.moves[0].type_
      if t != "" {
        attacker_locked[attacker_active] = t
      }
    }
  }
  match (chance_stat_spec_singles(mv.name), rng) {
    (None, _) => ()
    (_, None) => ()
    (Some((chance, tgt, pairs)), Some(r)) => {
      // HP を減らさなかったダメージ技は抽選しない (DP と同じゲート。先頭で止めて乱数を消費しない)。
      if chance <= 0 ||
        (mv.power > 0 && hp_lost <= 0) ||
        ability_strips_secondaries(attacker_ability) ||
        r.int(limit=100) >= chance {
        return
      }
      if tgt == 0 {
        if attacker_active < 0 ||
          attacker_active >= attacker_hps.length() ||
          attacker_hps[attacker_active] <= 0 {
          return
        }
        match chance_changed_ranks(
          attacker_ranks, 0, pairs, attacker_ability, "", "",
        ) {
          None => ()
          Some(next) =>
            for i in 0..<next.length() {
              if i < attacker_ranks.length() {
                attacker_ranks[i] = next[i]
              }
            }
        }
      } else {
        if !opp_alive || ability_blocks_secondary(defender_ability) {
          return
        }
        let mon = defender_team[defender_active]
        match chance_changed_ranks(
          defender_ranks, 1, pairs, defender_ability, mon.pokemon.type1, mon.pokemon.type2,
        ) {
          None => ()
          Some(next) => {
            for i in 0..<next.length() {
              if i < defender_ranks.length() {
                defender_ranks[i] = next[i]
              }
            }
            if herb_live != 0 {
              apply_held_item_stat_reset(
                defender_team, defender_active, defender_hps, defender_ranks, defender_consumed,
              )
            }
          }
        }
      }
    }
  }
}

///|
/// 確率つき能力変化とテクスチャー。フラグが 0 のときは呼ばない。
fn maybe_apply_v130_fanout(
  state : SwitchingGameState,
  attacker_is_me : Bool,
  attacker_slot : Int,
  target_slot : Int,
  attacker_team : Array[Combatant],
  defender_team : Array[Combatant],
  mv : @model.Move,
  lost : Int,
) -> Array[(Double, SwitchingGameState)] {
  let atk_mega = if attacker_is_me {
    attacker_slot < state.my_megaed.length() && state.my_megaed[attacker_slot]
  } else {
    attacker_slot < state.opp_megaed.length() && state.opp_megaed[attacker_slot]
  }
  let def_mega = if attacker_is_me {
    target_slot < state.opp_megaed.length() && state.opp_megaed[target_slot]
  } else {
    target_slot < state.my_megaed.length() && state.my_megaed[target_slot]
  }
  let attacker = if attacker_slot >= 0 && attacker_slot < attacker_team.length() {
    effective_combatant(attacker_team[attacker_slot], atk_mega)
  } else {
    attacker_team[0]
  }
  let defender = if target_slot >= 0 && target_slot < defender_team.length() {
    effective_combatant(defender_team[target_slot], def_mega)
  } else {
    defender_team[0]
  }
  let chanced = maybe_apply_chance_stat_fanout(
    state, !attacker_is_me, target_slot, attacker, defender, mv, lost,
  )
  let out : Array[(Double, SwitchingGameState)] = []
  for leaf in chanced {
    let (p, s) = leaf
    out.push((
      p,
      maybe_apply_conversion(
        s, attacker_is_me, attacker_slot, attacker, atk_mega, mv,
      ),
    ))
  }
  out
}
