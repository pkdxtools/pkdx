///|
/// Held item that resets negative stat stages: しろいハーブ (White Herb).
///
/// Showdown `items.ts` `whiteherb`: when the holder has at least one negative
/// stage, every negative stage is set to 0 and the item is consumed. The item
/// is single-use and stays consumed across switches (it is not returned to the
/// holder), so the per-slot consumption flag persists like the other held
/// items tracked by `my_item_consumed`.
///
/// Showdown checks the holder on switch-in (`onStart` / `onAnySwitchIn`), after
/// any move (`onAnyAfterMove`), after mega evolution (`onAnyAfterMega`) and at
/// residual (`onResidual`). pkdx calls `apply_held_item_stat_reset` at the same
/// four points, for both active slots:
///
/// - switch-in: after the entry いかく (and the Mirror Armor / Rattled
///   reflections it produces), before the turn's moves;
/// - after each move's effects: after `apply_stat_effects` (drops and the
///   まけんき / かちき reactions), so Defiant's boost is applied first and the
///   herb then clears only what is still negative;
/// - after mega evolution and at residual (`apply_eot`).
///
/// Negative stages can only be created by the entry いかく path and by
/// `apply_stat_effects`, and both are followed by a check, so the mega and
/// residual calls never find a negative stage in pkdx's own transitions.
/// They are kept so every Showdown check point has a counterpart here.
///
/// The consumed flag is the existing `my_item_consumed` / `opp_item_consumed`
/// slot array. It is written only for holders of this item, so a matchup
/// without it keeps every state byte-for-byte (same key, same state count).
/// A consumed item reads as itemless in the damage path (`damage_cache_layer`),
/// which matches Showdown; White Herb has no damage effect of its own.
///
/// Showdown does not run the holder's check when it has fainted (`getAllActive`
/// excludes fainted Pokemon), so `hp <= 0` is skipped here.

///|
/// Return `true` when the held item is しろいハーブ (White Herb), which resets
/// negative stat stages once. The DB name is the canonical spelling
/// (`champions.db` `items.name_ja`).
pub fn item_clears_negative_stages(item : String) -> Bool {
  item == "しろいハーブ"
}

///|
/// Return `true` when any stat stage of the rank array is negative.
fn has_negative_stage(ranks : Array[Int]) -> Bool {
  for r in ranks {
    if r < 0 {
      return true
    }
  }
  false
}

///|
/// Apply しろいハーブ to one side's active slot, mutating `ranks` and
/// `consumed` in place (the caller passes copies it owns).
///
/// `slot` is the side's active index; `hps` / `consumed` are the per-slot
/// arrays of the same side. Out-of-range slots are a no-op, which matches the
/// other per-slot helpers and legacy fixtures that size arrays short.
/// Triggers only when the slot holds the item, the flag is still unset, the
/// holder is alive, and at least one stage is negative. Every negative stage
/// is reset to 0 (positive stages, including a Defiant boost, are left alone).
pub fn apply_held_item_stat_reset(
  team : Array[Combatant],
  slot : Int,
  hps : Array[Int],
  ranks : Array[Int],
  consumed : Array[Bool],
) -> Unit {
  if slot < 0 || slot >= team.length() || slot >= hps.length() ||
    slot >= consumed.length() {
    return
  }
  if consumed[slot] || hps[slot] <= 0 || !has_negative_stage(ranks) {
    return
  }
  if !item_clears_negative_stages(team[slot].item) {
    return
  }
  clear_negative_stages(ranks)
  consumed[slot] = true
}

///|
/// The combatant the damage engine should read for `slot`: itemless once the
/// held item is consumed, the same swap `damage_cache_layer` applies on the DP
/// side. The MC rollout passes raw combatants, so without this a consumed
/// しろいハーブ would still count as held for Knock Off (はたきおとす), which
/// boosts only a target that still has a removable item.
pub fn consumed_item_view(
  team : Array[Combatant],
  slot : Int,
  consumed : Array[Bool],
) -> Combatant {
  let c = team[slot]
  if slot < consumed.length() && consumed[slot] && c.item != "" {
    { ..c, item: "" }
  } else {
    c
  }
}

///|
/// `apply_held_item_stat_reset` for both sides' active slots. Each side only
/// touches its own arrays, so the order of the two calls does not matter.
pub fn apply_held_item_stat_reset_pair(
  my_team : Array[Combatant],
  my_active : Int,
  my_hps : Array[Int],
  my_ranks : Array[Int],
  my_consumed : Array[Bool],
  opp_team : Array[Combatant],
  opp_active : Int,
  opp_hps : Array[Int],
  opp_ranks : Array[Int],
  opp_consumed : Array[Bool],
) -> Unit {
  apply_held_item_stat_reset(my_team, my_active, my_hps, my_ranks, my_consumed)
  apply_held_item_stat_reset(opp_team, opp_active, opp_hps, opp_ranks, opp_consumed)
}

///|
/// 負の段階を 0 にする。呼び出し側が「しろいハーブを消費する」と決めたあとだけ使う。
fn clear_negative_stages(ranks : Array[Int]) -> Unit {
  for k in 0..<ranks.length() {
    if ranks[k] < 0 {
      ranks[k] = 0
    }
  }
}

///|
/// 負の段階があれば 0 にして `true`。無ければ配列を変えず `false`。
pub fn clear_negative_stages_of(ranks : Array[Int]) -> Bool {
  if !has_negative_stage(ranks) {
    return false
  }
  clear_negative_stages(ranks)
  true
}

///|
/// ものまねハーブ。champout `iteminfo`（jpn）: 「相手の能力が上がった時
/// 自分も同じように能力が上がる。１度使うと　その対戦中は　無くなる。」
/// 味方の上昇をコピーする本文は別（`BTL_STRID_SET_SynchroPower`）なので、
/// ダブルでも相手側だけを見る。
pub fn item_copies_opponent_boosts(item : String) -> Bool {
  item == "ものまねハーブ"
}

///|
/// しろいハーブかものまねハーブ。消費後に持ち物なしとみなす対象。
pub fn holds_stat_herb(item : String) -> Bool {
  item_clears_negative_stages(item) || item_copies_opponent_boosts(item)
}

///|
/// 先発も控えもどちらも持っていなければ 0。探索中の判定を止めるフラグ。
pub fn roster_stat_herb_live(my : Array[Combatant], opp : Array[Combatant]) -> Int {
  for c in my {
    if holds_stat_herb(c.item) {
      return 1
    }
  }
  for c in opp {
    if holds_stat_herb(c.item) {
      return 1
    }
  }
  0
}

///|
/// `live == 0` のときは配列を複製しない。
pub fn stage_snapshot(live : Int, ranks : Array[Int]) -> Array[Int] {
  if live == 0 {
    []
  } else {
    ranks.copy()
  }
}

///|
/// 上がった段階だけ。長さ 0 は上昇なし。下がった段階は 0 のまま（コピーしない）。
/// しろいハーブが負を 0 に戻す前の配列で測る。
pub fn positive_stage_deltas(before : Array[Int], after : Array[Int]) -> Array[Int] {
  let n = if before.length() < after.length() {
    before.length()
  } else {
    after.length()
  }
  if n == 0 {
    return []
  }
  let out = Array::make(n, 0)
  let mut any = false
  for i in 0..<n {
    let d = after[i] - before[i]
    if d > 0 {
      out[i] = d
      any = true
    }
  }
  if any {
    out
  } else {
    []
  }
}

///|
/// 正の差分だけを自分への能力変化として書く。あまのじゃくと上限は
/// `apply_self_stage_delta`。まけんきは再発火しない（自分対象の経路）。
pub fn apply_copied_stages(
  ranks : Array[Int],
  ability : String,
  deltas : Array[Int],
) -> Unit {
  let n = if deltas.length() < ranks.length() {
    deltas.length()
  } else {
    ranks.length()
  }
  for i in 0..<n {
    if deltas[i] > 0 {
      apply_self_stage_delta(ranks, ability, i, deltas[i])
    }
  }
}

///|
fn ability_of_slot(team : Array[Combatant], slot : Int) -> String {
  if slot >= 0 && slot < team.length() {
    team[slot].ability
  } else {
    ""
  }
}

///|
/// ものまねハーブを 1 回消費して `deltas` をコピーする。上昇が無い、ひんし、
/// 消費済み、道具が違うときは何もしない。
pub fn try_mirror_copy(
  team : Array[Combatant],
  slot : Int,
  hps : Array[Int],
  ranks : Array[Int],
  consumed : Array[Bool],
  ability : String,
  deltas : Array[Int],
) -> Bool {
  if deltas.length() == 0 {
    return false
  }
  if slot < 0 || slot >= team.length() || slot >= hps.length() {
    return false
  }
  if ranks.length() == 0 {
    return false
  }
  if slot < consumed.length() && consumed[slot] {
    return false
  }
  if hps[slot] <= 0 {
    return false
  }
  if !item_copies_opponent_boosts(team[slot].item) {
    return false
  }
  apply_copied_stages(ranks, ability, deltas)
  if slot < consumed.length() {
    consumed[slot] = true
  }
  true
}

///|
/// 双方の上昇を、相手側のハーブへ一度だけコピーする。コピー同士は連鎖しない
/// （差分はコピー前の配列から取る）。
pub fn copy_rises_both(
  before_my : Array[Int],
  my_ranks : Array[Int],
  my_team : Array[Combatant],
  my_slot : Int,
  my_hps : Array[Int],
  my_consumed : Array[Bool],
  before_opp : Array[Int],
  opp_ranks : Array[Int],
  opp_team : Array[Combatant],
  opp_slot : Int,
  opp_hps : Array[Int],
  opp_consumed : Array[Bool],
) -> Unit {
  let up_my = positive_stage_deltas(before_my, my_ranks)
  let up_opp = positive_stage_deltas(before_opp, opp_ranks)
  let _ = try_mirror_copy(
    opp_team,
    opp_slot,
    opp_hps,
    opp_ranks,
    opp_consumed,
    ability_of_slot(opp_team, opp_slot),
    up_my,
  )
  let _ = try_mirror_copy(
    my_team,
    my_slot,
    my_hps,
    my_ranks,
    my_consumed,
    ability_of_slot(my_team, my_slot),
    up_opp,
  )
}

///|
/// `live == 0` のときはものまねハーブを見ず、しろいハーブだけを従来どおり行う。
pub fn settle_pair_herbs(
  live : Int,
  before_my : Array[Int],
  before_opp : Array[Int],
  my_team : Array[Combatant],
  my_active : Int,
  my_hps : Array[Int],
  my_ranks : Array[Int],
  my_consumed : Array[Bool],
  opp_team : Array[Combatant],
  opp_active : Int,
  opp_hps : Array[Int],
  opp_ranks : Array[Int],
  opp_consumed : Array[Bool],
) -> Unit {
  if live != 0 {
    copy_rises_both(
      before_my,
      my_ranks,
      my_team,
      my_active,
      my_hps,
      my_consumed,
      before_opp,
      opp_ranks,
      opp_team,
      opp_active,
      opp_hps,
      opp_consumed,
    )
  }
  apply_held_item_stat_reset_pair(
    my_team, my_active, my_hps, my_ranks, my_consumed,
    opp_team, opp_active, opp_hps, opp_ranks, opp_consumed,
  )
}
