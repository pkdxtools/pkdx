///|
/// 急所の揮発ブースト（きあいだめ / ドラゴンエール）のスロット単位の読み書き。
///
/// 値は 0 / 1 / 2 で、急所ランクへの寄与そのもの。きあいだめ = 2（自分）、
/// ドラゴンエール = 1 か 2（隣接の味方、受け手が Dragon なら 2）。Showdown では
/// `focusenergy` と `dragoncheer` は互いに排他なので、0 でないスロットには
/// どちらの技も付かない（付与は失敗して何も変えない）。交代で出ていく側は 0 に
/// 戻す（volatile）。
///
/// 配列の長さは team サイズ。長さ 0 や範囲外は未追跡とみなし、読みは 0、書きは
/// no-op。`PKDX_NO_CRIT=1` のときは付与を行わない（旧 DP 木を保つ）。

///|
/// きあいだめの技名（champout waza.json id 116、available = 1）。
fn is_focus_energy_move(name : String) -> Bool {
  name == "きあいだめ"
}

///|
/// ドラゴンエールの技名（champout waza.json id 913、available = 1）。
fn is_dragon_cheer_move(name : String) -> Bool {
  name == "ドラゴンエール"
}

///|
/// 毒 / もうどく（ひとでなしの判定に使う）。
fn is_poisoned_status(s : @model.StatusCondition) -> Bool {
  match s {
    Poison => true
    BadPoison(_) => true
    _ => false
  }
}

///|
/// スロットの毒判定。範囲外は false。
fn is_poisoned_at(statuses : Array[@model.StatusCondition], slot : Int) -> Bool {
  if slot >= 0 && slot < statuses.length() {
    is_poisoned_status(statuses[slot])
  } else {
    false
  }
}

///|
/// スロットの急所ブースト。範囲外は 0。
fn crit_boost_at(boosts : Array[Int], slot : Int) -> Int {
  if slot >= 0 && slot < boosts.length() {
    boosts[slot]
  } else {
    0
  }
}

///|
/// 交代で出ていくスロットの急所ブーストを消す。範囲外は何もしない。
fn clear_crit_boost_slot(boosts : Array[Int], slot : Int) -> Unit {
  if slot >= 0 && slot < boosts.length() {
    boosts[slot] = 0
  }
}

///|
/// きあいだめの付与後の配列。既に 0 でないスロットは変えない（排他・失敗）。
/// 範囲外・未追跡（長さ 0）は元の配列の複製をそのまま返す。
fn with_focus_energy_boosts(boosts : Array[Int], slot : Int) -> Array[Int] {
  let next = boosts.copy()
  if slot >= 0 && slot < next.length() && next[slot] == 0 {
    next[slot] = FOCUS_ENERGY_BOOST
  }
  next
}

///|
/// きあいだめの単一 leaf。きあいだめ以外、または急所を混ぜない（`PKDX_NO_CRIT=1`）
/// ときは `None`（呼び出し側は従来の解決へ進む）。付与は確率 1、使用者自身に
/// 掛かるので失敗しない（既に付いていれば状態は変わらない）。
fn focus_energy_or_none(
  state : SwitchingGameState,
  attacker_is_me : Bool,
  attacker_slot : Int,
  mv : @model.Move,
) -> Array[(Double, SwitchingGameState)]? {
  if !is_focus_energy_move(mv.name) || !crit_enabled() {
    return None
  }
  if attacker_is_me {
    Some([(1.0, { ..state, my_crit_boost: with_focus_energy_boosts(state.my_crit_boost, attacker_slot) })])
  } else {
    Some([(1.0, { ..state, opp_crit_boost: with_focus_energy_boosts(state.opp_crit_boost, attacker_slot) })])
  }
}

///|
/// team MC 用の付与。きあいだめなら使用者スロットを 2 にする（in-place）。
/// 既に 0 でないスロット、範囲外、`PKDX_NO_CRIT=1` は何もしない。乱数は引かない。
fn mc_apply_focus_energy(
  mv : @model.Move,
  boosts : Array[Int],
  slot : Int,
) -> Unit {
  if is_focus_energy_move(mv.name) &&
    crit_enabled() &&
    slot >= 0 &&
    slot < boosts.length() &&
    boosts[slot] == 0 {
    boosts[slot] = FOCUS_ENERGY_BOOST
  }
}

///|
/// 状態コードが毒 / もうどく（`double_status.mbt` の `encode_status`: 毒 = 3、
/// もうどく = 100 + n）。
fn is_poisoned_code(code : Int) -> Bool {
  code == 3 || (code >= 100 && code < 200)
}

///|
/// 配列の k 番目。範囲外は false（未追跡 = 毒なし）。
fn flag_at_or_false(xs : Array[Bool], k : Int) -> Bool {
  if k >= 0 && k < xs.length() {
    xs[k]
  } else {
    false
  }
}

///|
/// ダブルの攻撃 1 発の急所キー。`atk` / `dfn` はその時点の view（かたやぶり・
/// もらいびの差し替え後）。`boost` は攻撃側スロットの揮発、`def_poisoned` は
/// 防御側の毒。
fn double_crit_key(
  atk : Combatant,
  dfn : Combatant,
  mv : @model.Move,
  boost : Int,
  def_poisoned : Bool,
) -> Int {
  crit_key_for(
    crit_eligible_power(mv.power) && mv.category != @model.Status,
    mv.name,
    atk.ability,
    atk.item,
    atk.pokemon.name_ja,
    boost,
    defender_ability_for_move(atk.ability, dfn.ability),
    def_poisoned,
  )
}

///|
/// 場のスロット `slot_i` の急所ブースト。範囲外は 0。
fn double_crit_at(state : DoubleFieldHp, slot_i : Int) -> Int {
  if slot_i >= 0 && slot_i < state.crit.length() {
    state.crit[slot_i]
  } else {
    0
  }
}

///|
/// 場の急所ブースト 4 スロットを 1 つの整数に詰める（各値は 0..2、基数 4）。
/// DP のメモ化キー (`dp_key_of`) に入れ、急所ブーストの有無で状態を分ける。
fn pack_crit_boosts(s : DoubleFieldHp) -> Int {
  let mut acc = 0
  let mut place = 1
  for i in 0..<4 {
    acc = acc + double_crit_at(s, i) * place
    place = place * 4
  }
  acc
}

///|
/// 交代で出ていく場のスロットの急所ブーストを消す。
fn clear_double_crit_slot(state : DoubleFieldHp, slot_i : Int) -> Unit {
  if slot_i >= 0 && slot_i < state.crit.length() {
    state.crit[slot_i] = 0
  }
}

///|
/// ダブル: 攻撃 1 発の急所キー（場の状態から）。攻撃側スロット `atk_slot` の
/// 揮発と、受け手スロット `def_slot` の毒を読む。`atk` / `dfn` は解決に使う view。
fn double_attack_crit(
  state : DoubleFieldHp,
  atk_slot : Int,
  atk : Combatant,
  dfn : Combatant,
  mv : @model.Move,
  def_slot : Int,
) -> Int {
  let def_mine = def_slot < 2
  let squad = if def_slot >= 0 && def_slot < state.pos.length() {
    state.pos[def_slot]
  } else {
    -1
  }
  let poisoned = is_poisoned_code(status_code_at(state, def_mine, squad))
  double_crit_key(atk, dfn, mv, double_crit_at(state, atk_slot), poisoned)
}

///|
/// 生存者の並び（`living_battle_mons` と同じ順）に毒フラグを付ける。
fn double_side_poison(
  s : DoubleFieldHp,
  side_is_me : Bool,
  hps : Array[Int],
  squad_len : Int,
) -> Array[Bool] {
  let n = if hps.length() < squad_len { hps.length() } else { squad_len }
  let out : Array[Bool] = []
  for i in 0..<n {
    if hps[i] > 0 {
      out.push(is_poisoned_code(status_code_at(s, side_is_me, i)))
    }
  }
  out
}

///|
/// ダブル: きあいだめ（使用者スロット）。既に 0 でないスロットは変えない。
fn mark_double_focus_energy(
  state : DoubleFieldHp,
  origin : @doubles.DoubleSlot,
) -> Unit {
  let i = slot_index(origin)
  if i >= 0 && i < state.crit.length() && state.crit[i] == 0 {
    state.crit[i] = FOCUS_ENERGY_BOOST
  }
}

///|
/// ダブル: ドラゴンエール。隣接の味方（`actor.chosen` が味方で生存しているとき
/// だけ）に付与。受け手が Dragon なら 2、他は 1。既に 0 でなければ失敗。
fn mark_double_dragon_cheer(
  state : DoubleFieldHp,
  actor : DoubleActor,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  let origin = live_slot(state, actor)
  match actor.chosen {
    None => ()
    Some(slot) =>
      if slot == ally_slot(origin) && hp_at(state, slot) > 0 {
        let i = slot_index(slot)
        if i >= 0 && i < state.crit.length() && state.crit[i] == 0 {
          let recv = battle_mon(state, actor.is_me, state.pos[i], my, opp)
          let has_dragon = recv.pokemon.type1 == "ドラゴン" ||
            recv.pokemon.type2 == "ドラゴン"
          state.crit[i] = dragon_cheer_boost(has_dragon)
        }
      }
  }
}
