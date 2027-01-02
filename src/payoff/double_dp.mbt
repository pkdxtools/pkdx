///|
/// ダブルの段階 3。段階 1 の同時行動を、深さ `turn_limit` の厳密 DP にする。
///
/// 各ノードは両陣営の同時行動行列で、値は零和 Nash。速度順、同速グループの
/// 全順列、命中の枝、対象ひんし時の振り替えは `action_orders` / `eval_turn` /
/// `strike_plan` をそのまま使う。自発交代は `BenchTo` で、そのターンは技を
/// 出さない（段階 2 と同じ）。
///
/// ひんし補充は技の解決後ではなく、次のターンの行動選択の前。出たポケモンは
/// そのターンから技を出せる。champout `50e7233` の `app_tutorial.json`
/// （交代したターンは技が使えない）と、Showdown のターン間 faint switch。
/// 補充の選び方は段階 2 の攻撃期待貪欲ではなく、その場の Nash。自陣の補充案が
/// 行、相手が列。両スロットがひんしで控えが 1 体のときは左から埋める
/// （段階 2 と同じ）。控えが 2 体なら左右の割り当てを両方解く。
/// 入ったポケモンのいかくは、そのターンの技の前に `fire_entry_intimidate` が掛ける。
///
/// 深さの終端は HP 比（`double_terminal`）。ロールアウトは終端に使わない。
/// `turn_limit <= 1` は段階 1 の `joint_matrix_value` と同じ経路。
///
/// メモはシングルの `value` と同じく、状態（位置・HP・状態異常・まもるの stall・
/// サイドチェンジの stall・5 段階のパック・未処理の登場フラグ・メガした squad
/// のビット・残りターン）から値への写像。ターン内の盾・ワイドガード・ファストガード・てだすけ・
/// こらえるの旗・引きつけはキーに入れない。
/// ダメージ平均は段階 1 の `DoubleEvalCache`。選出行列では
/// `V(A,B) = -V(B,A)` を使い、同じ 4 対 4 を二度解かない。
/// 行列を作る前に、1 スロットごとに支配される行動と重複を落とす
/// （`prune_slot_actions`）。モデルの効果が 1 つでもある行動は、効果を覆う
/// 行動が無ければ残す。ダメージが厳密に劣る技を落とすのは葉だけ。それより前は
/// KO すると次に強い控えが出るため、弱い技を値の前に捨てると厳密でなくなる。
/// 行列を埋めたあと、純鞍点を調べ、重複する行と列を落とし、`nash_value_of`
/// が弱く支配される純戦略を落としてから LP を解く。
///
/// 状態異常は盤面の squad ごとに持ち、メモキーに入れる。確率 1 未満の
/// ダメージ追加効果（状態異常・ひるみ・こんらん・確率つき能力変化・バインド）は、
/// どの深さでも枝を分ける。深さ 1 だけ枝を分けると、先のターンの確率つき効果が
/// 期待値から落ちる。変化技と確率 1 の追加効果はどの深さでも付ける。
///
/// 割合反動・自滅・吸収・自分への変化回復は `eval_turn` と同じ `double_self.mbt`。
/// メガシンカは `double_mega.mbt`。刈り込みはメガする行動としない行動を比べない。
/// すでに進化している相手は、メガ後の種族値・タイプ・特性でダメージを比べる。
/// ひらいしんの引きつけと無効・特攻 +1 は `double_entry.mbt`。
/// 設置は `double_hazard.mbt`。層はメモキーに入れる。壁は `double_screen.mbt`。残りターンはメモキーに入れる。
/// ひるみと能力ランク変化は `double_effect.mbt`。fresh はメモキーに入れる。
/// ひるみそのものはターン内だけで、キーに入れない。
/// こんらん・メロメロ・あくびは `double_volatile.mbt`。カウンタはメモキーに入れる。
/// 天候とフィールドは `double_board.mbt`。`board_live = 0` のメモは `wf = 0`。
/// バインド・タイプ変更・HP 比例威力は `bind_live` / `type_live` / `hp_live` が
/// 0 のメモでは `bn` `bs` `ty` が 0 のまま。確率つき能力変化は `stat_live = 0`
/// のとき枝を分けない。よびみずは `drain_live = 0` のとき判定しない。
/// もらいびは `flash_live = 0` のとき判定しない。状態ビットはメモキーに入れる。
/// 入れないもの:
/// てんのめぐみ（tokusei に無い）、接触特性、
/// 最大 HP 反動、わるあがきの反動、やどりぎのタネ、いたみわけ、ねがいごと。

///|
const DOUBLE_DP_SADDLE_TOL : Double = 1.0e-10

///|
priv struct DoubleDpKey {
  p0 : Int
  p1 : Int
  p2 : Int
  p3 : Int
  h0 : Int
  h1 : Int
  h2 : Int
  h3 : Int
  o0 : Int
  o1 : Int
  o2 : Int
  o3 : Int
  s0 : Int
  s1 : Int
  s2 : Int
  s3 : Int
  u0 : Int
  u1 : Int
  u2 : Int
  u3 : Int
  k0 : Int
  k1 : Int
  k2 : Int
  k3 : Int
  e0 : Int
  e1 : Int
  e2 : Int
  e3 : Int
  a0 : Int
  a1 : Int
  a2 : Int
  a3 : Int
  b0 : Int
  b1 : Int
  b2 : Int
  b3 : Int
  gm : Int
  go : Int
  hz : Int
  fr : Int
  cf : Int
  at : Int
  iu : Int
  mi : String
  wf : Int
  bn : Int
  bs : Int
  ty : Int
  ff : Int
  // 急所ブースト 4 スロット (`pack_crit_boosts`)。きあいだめ / ドラゴンエールの有無で
  // 後続の攻撃の急所率が変わるため、メモ化キーに入れる。
  cr : Int
  sc : Int
  // 反動待ちの squad bit (`recharge_key`)。反動待ちの有無で後続のできることが変わる。
  rc : Int
  sbl : Int
  sbh : Int
  turns : Int
} derive(Eq, Hash)

///|
priv struct DoubleDpSearch {
  memo : @hashmap.HashMap[DoubleDpKey, Double]
  nodes : Ref[Int]
  hits : Ref[Int]
  failed : Ref[Bool]
  prune : Bool
}

///|
fn new_dp_search(prune? : Bool = true) -> DoubleDpSearch {
  {
    memo: @hashmap.HashMap([]),
    nodes: { val: 0 },
    hits: { val: 0 },
    failed: { val: false },
    prune,
  }
}

///|
fn at_or0(xs : Array[Int], i : Int) -> Int {
  if i >= 0 && i < xs.length() {
    xs[i]
  } else {
    0
  }
}

///|
fn dp_key_of(s : DoubleFieldHp, turns : Int) -> DoubleDpKey {
  {
    p0: at_or0(s.pos, 0),
    p1: at_or0(s.pos, 1),
    p2: at_or0(s.pos, 2),
    p3: at_or0(s.pos, 3),
    h0: at_or0(s.my_hp, 0),
    h1: at_or0(s.my_hp, 1),
    h2: at_or0(s.my_hp, 2),
    h3: at_or0(s.my_hp, 3),
    o0: at_or0(s.opp_hp, 0),
    o1: at_or0(s.opp_hp, 1),
    o2: at_or0(s.opp_hp, 2),
    o3: at_or0(s.opp_hp, 3),
    s0: at_or0(s.stall, 0),
    s1: at_or0(s.stall, 1),
    s2: at_or0(s.stall, 2),
    s3: at_or0(s.stall, 3),
    u0: at_or0(s.sw_stall, 0),
    u1: at_or0(s.sw_stall, 1),
    u2: at_or0(s.sw_stall, 2),
    u3: at_or0(s.sw_stall, 3),
    k0: pack_slot_ranks(s, 0),
    k1: pack_slot_ranks(s, 1),
    k2: pack_slot_ranks(s, 2),
    k3: pack_slot_ranks(s, 3),
    e0: at_or0(s.entered, 0),
    e1: at_or0(s.entered, 1),
    e2: at_or0(s.entered, 2),
    e3: at_or0(s.entered, 3),
    a0: status_code_at(s, true, 0),
    a1: status_code_at(s, true, 1),
    a2: status_code_at(s, true, 2),
    a3: status_code_at(s, true, 3),
    b0: status_code_at(s, false, 0),
    b1: status_code_at(s, false, 1),
    b2: status_code_at(s, false, 2),
    b3: status_code_at(s, false, 3),
    gm: pack_mega_bits(s.my_mega),
    go: pack_mega_bits(s.opp_mega),
    hz: pack_hazard_layers(s),
    fr: s.fresh,
    cf: s.confusion,
    at: s.attract,
    iu: s.used_item,
    mi: pack_moved_items(s),
    wf: pack_board(s),
    bn: s.bind,
    bs: s.bind_src,
    ty: s.type_lock,
    ff: s.flash,
    cr: pack_crit_boosts(s),
    sc: pack_screens(s),
    rc: recharge_key(s),
    sbl: dsub_pack_lo(s),
    sbh: dsub_pack_hi(s),
    turns,
  }
}

///|
fn state_at(s : DoubleFieldHp, pos : Array[Int]) -> DoubleFieldHp {
  let next = {
    pos: copy_hp_row(pos),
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
    flinched: 0,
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
  let n = if pos.length() < 4 { pos.length() } else { 4 }
  for i in 0..<n {
    if at_or0(s.pos, i) != at_or0(pos, i) {
      dsub_clear_slot(next, i)
      reset_status_on_switch_out(next, i, at_or0(s.pos, i))
      clear_flash_slot(next, i)
      clear_double_crit_slot(next, i)
      clear_volatile_on_leave(next, i, at_or0(s.pos, i))
      clear_bind_on_leave(next, i, at_or0(s.pos, i))
      clear_type_on_leave(next, i)
      clear_recharge_on_leave(next, i, at_or0(s.pos, i))
      zero_slot_ranks(next, i)
      if i < next.entered.length() {
        next.entered[i] = 1
      }
      mark_hazard_entry(next, i)
      mark_slot_fresh(next, i)
      clear_draw_slot(next, slot_of_index(i))
      if i < next.stall.length() {
        next.stall[i] = 0
      }
      if i < next.shield.length() {
        next.shield[i] = 0
      }
      if i < next.hand.length() {
        next.hand[i] = 0
      }
      if i < next.broken.length() {
        next.broken[i] = 0
      }
      if i < next.endure.length() {
        next.endure[i] = 0
      }
      if i < next.sw_stall.length() {
        next.sw_stall[i] = 0
      }
      if i < next.sw_held.length() {
        next.sw_held[i] = 0
      }
    }
  }
  next
}

///|
fn pos_same(a : Array[Int], b : Array[Int]) -> Bool {
  a.length() == b.length() &&
  at_or0(a, 0) == at_or0(b, 0) &&
  at_or0(a, 1) == at_or0(b, 1) &&
  at_or0(a, 2) == at_or0(b, 2) &&
  at_or0(a, 3) == at_or0(b, 3)
}

///|
/// 刈り込みの比較相手。進化済みの squad はメガ後の種族値・タイプ・特性。
/// ビットが 0 のときは `effective_combatant` が同じ参照を返す。
fn living_battle_mons(
  state : DoubleFieldHp,
  is_me : Bool,
  hps : Array[Int],
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Array[Combatant] {
  let squad = if is_me { my } else { opp }
  let out : Array[Combatant] = []
  let n = if hps.length() < squad.length() { hps.length() } else { squad.length() }
  for i in 0..<n {
    if hps[i] > 0 {
      out.push(battle_mon(state, is_me, i, my, opp))
    }
  }
  out
}

///|
/// `living_battle_mons` と同じ側・同じ順で、生きている各体の段階 [A, B, C, D, S]。
/// 段階は体がいまスロットにいるときだけ持つ（交代のたびに 0 へ戻る）。
fn living_battle_ranks(
  state : DoubleFieldHp,
  is_me : Bool,
  hps : Array[Int],
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Array[Array[Int]] {
  let squad = if is_me { my } else { opp }
  let out : Array[Array[Int]] = []
  let n = if hps.length() < squad.length() { hps.length() } else { squad.length() }
  for i in 0..<n {
    if hps[i] > 0 {
      out.push(squad_ranks_on_side(state, is_me, i))
    }
  }
  out
}

///|
/// 側 `is_me` の squad 番号 `squad` の体が今いるスロットの段階。いなければ全 0。
fn squad_ranks_on_side(
  state : DoubleFieldHp,
  is_me : Bool,
  squad : Int,
) -> Array[Int] {
  let base = if is_me { 0 } else { 2 }
  for j in 0..<2 {
    let idx = base + j
    if idx < state.pos.length() && state.pos[idx] == squad {
      return read_ranks(state, idx)
    }
  }
  zero_ranks7()
}

///|
/// 生きている体の並び `xs` の k 番目の段階。範囲外は空（防御側の段階は 0 扱い）。
fn ranks_at_or_empty(xs : Array[Array[Int]], k : Int) -> Array[Int] {
  if k >= 0 && k < xs.length() {
    xs[k]
  } else {
    []
  }
}

///|
fn copy_pos(s : DoubleFieldHp) -> Array[Int] {
  copy_hp_row(s.pos)
}

///|
/// 補充案。各要素は適用後の `pos`。候補が無いときは現状の 1 通り。
fn replacement_positions(s : DoubleFieldHp, is_me : Bool) -> Array[Array[Int]] {
  let left_i = if is_me { 0 } else { 2 }
  let right_i = if is_me { 1 } else { 3 }
  let left_slot = acting_slot(is_me, true)
  let right_slot = acting_slot(is_me, false)
  let left_f = hp_at(s, left_slot) <= 0
  let right_f = hp_at(s, right_slot) <= 0
  let bench = living_bench_ids(s, is_me)
  if (!left_f && !right_f) || bench.length() == 0 {
    return [copy_pos(s)]
  }
  if left_f && right_f {
    if bench.length() == 1 {
      let pos = copy_pos(s)
      pos[left_i] = bench[0]
      return [pos]
    }
    let out : Array[Array[Int]] = []
    for i in 0..<bench.length() {
      for j in 0..<bench.length() {
        if i != j {
          let pos = copy_pos(s)
          pos[left_i] = bench[i]
          pos[right_i] = bench[j]
          out.push(pos)
        }
      }
    }
    if out.length() == 0 {
      [copy_pos(s)]
    } else {
      out
    }
  } else {
    let idx = if left_f { left_i } else { right_i }
    let out : Array[Array[Int]] = []
    for b in bench {
      let pos = copy_pos(s)
      pos[idx] = b
      out.push(pos)
    }
    out
  }
}

///|
fn living_bench_ids(s : DoubleFieldHp, is_me : Bool) -> Array[Int] {
  let ids = bench_squads(s, is_me)
  let hps = side_hps(s, is_me)
  let out : Array[Int] = []
  for id in ids {
    if id >= 0 && id < hps.length() && hps[id] > 0 {
      out.push(id)
    }
  }
  out
}

///|
fn merge_replacement(
  s : DoubleFieldHp,
  mine : Array[Int],
  opp : Array[Int],
) -> DoubleFieldHp {
  let pos = copy_pos(s)
  pos[0] = at_or0(mine, 0)
  pos[1] = at_or0(mine, 1)
  pos[2] = at_or0(opp, 2)
  pos[3] = at_or0(opp, 3)
  state_at(s, pos)
}

///|
fn double_slot_move(
  mon : Combatant,
  action : @doubles.DoubleAction,
) -> @model.Move? {
  let idx = double_action_move_index(action)
  if idx >= 0 && idx < mon.moves.length() {
    Some(mon.moves[idx])
  } else {
    None
  }
}

///|
fn action_code_of(targets : Array[Int], action : @doubles.DoubleAction) -> Int {
  let idx = double_action_move_index(action)
  if idx >= 0 {
    code_at(targets, idx)
  } else {
    -1
  }
}

///|
fn chosen_index_of(action : @doubles.DoubleAction) -> Int {
  match double_action_chosen(action) {
    Some(slot) => slot_index(slot)
    None => -1
  }
}

///|
fn foe_only_code(code : Int) -> Bool {
  code == 0 || code == 5 || code == 9
}

///|
fn prune_mean(
  cache : DoubleEvalCache,
  atk : Combatant,
  foe : Combatant,
  mv : @model.Move,
  stage : Int,
  weather : @model.Weather,
  field : @model.Field,
  flash_lit? : Int = -1,
  crit_boost? : Int = 0,
  foe_poisoned? : Bool = false,
  dfn_ranks? : Array[Int] = [],
  dfn_screens? : Array[Int] = [],
) -> Int {
  let (atk2, foe2, bit) = if flash_lit < 0 {
    (atk, foe, 0)
  } else {
    let lit = flash_lit == 1
    let broken = if foe.ability == "もらいび" &&
      is_mold_breaker_ability(atk.ability) &&
      !@damage.is_absorb_non_foe_target_move(mv.name) &&
      @damage.resolve_effective_move_type(mv, weather, atk.ability) == "ほのお" {
      { ..foe, ability: "" }
    } else {
      foe
    }
    (
      attacker_for_flash_fire(atk, mv, weather, lit),
      broken,
      if lit { 1 } else { 0 },
    )
  }
  let crit = double_crit_key(
    atk2, foe2, mv, crit_boost, foe_poisoned,
  )
  let def_stage = def_stage_for_move(mv, atk2, foe2, dfn_ranks)
  let wall = screen_wall_on(dfn_screens, mv, atk2.ability)
  if weather == @model.Weather::None && field == @model.Field::None && wall == @model.Wall::NoWall {
    cached_move_mean(cache, atk2, foe2, mv, stage, def_stage, atk_flash=bit, crit~)
  } else {
    board_cached_hit(
      cache, atk2, foe2, mv, stage, def_stage, false, weather, field,
      atk_flash=bit, crit~, wall~,
    ).dmg
  }
}

///|
fn max_vs(
  cache : DoubleEvalCache,
  atk : Combatant,
  mv : @model.Move,
  foes : Array[Combatant],
  ranks : Array[Int],
  weather? : @model.Weather = @model.Weather::None,
  field? : @model.Field = @model.Field::None,
  flash_lit? : Int = -1,
  crit_boost? : Int = 0,
  foe_poisoned? : Array[Bool] = [],
  foe_ranks? : Array[Array[Int]] = [],
  foe_screens? : Array[Int] = [],
) -> Int {
  let stage = stage_for_move(mv, ranks)
  let mut best = 0
  for k in 0..<foes.length() {
    let d = prune_mean(
      cache, atk, foes[k], mv, stage, weather, field, flash_lit~,
      crit_boost~, foe_poisoned=flag_at_or_false(foe_poisoned, k),
      dfn_ranks=ranks_at_or_empty(foe_ranks, k),
      dfn_screens=foe_screens,
    )
    if d > best {
      best = d
    }
  }
  best
}

///|
fn damages_cover(
  cache : DoubleEvalCache,
  atk : Combatant,
  a : @model.Move,
  b : @model.Move,
  foes : Array[Combatant],
  allies : Array[Combatant],
  foe_only : Bool,
  ranks : Array[Int],
  weather? : @model.Weather = @model.Weather::None,
  field? : @model.Field = @model.Field::None,
  flash_lit? : Int = -1,
  crit_boost? : Int = 0,
  foe_poisoned? : Array[Bool] = [],
  ally_poisoned? : Array[Bool] = [],
  foe_ranks? : Array[Array[Int]] = [],
  ally_ranks? : Array[Array[Int]] = [],
  foe_screens? : Array[Int] = [],
  ally_screens? : Array[Array[Int]] = [],
) -> Int {
  let sa = stage_for_move(a, ranks)
  let sb = stage_for_move(b, ranks)
  let mut strict = false
  for k in 0..<foes.length() {
    let foe = foes[k]
    let fp = flag_at_or_false(foe_poisoned, k)
    let fr = ranks_at_or_empty(foe_ranks, k)
    let da = prune_mean(
      cache, atk, foe, a, sa, weather, field, flash_lit~,
      crit_boost~, foe_poisoned=fp, dfn_ranks=fr, dfn_screens=foe_screens,
    )
    let db = prune_mean(
      cache, atk, foe, b, sb, weather, field, flash_lit~,
      crit_boost~, foe_poisoned=fp, dfn_ranks=fr, dfn_screens=foe_screens,
    )
    if da < db {
      return -1
    }
    if da > db {
      strict = true
    }
  }
  if !foe_only {
    for k in 0..<allies.length() {
      let ally = allies[k]
      let ap = flag_at_or_false(ally_poisoned, k)
      let ar = ranks_at_or_empty(ally_ranks, k)
      let asc = ranks_at_or_empty(ally_screens, k)
      let da = prune_mean(
        cache, atk, ally, a, sa, weather, field, flash_lit~,
        crit_boost~, foe_poisoned=ap, dfn_ranks=ar, dfn_screens=asc,
      )
      let db = prune_mean(
        cache, atk, ally, b, sb, weather, field, flash_lit~,
        crit_boost~, foe_poisoned=ap, dfn_ranks=ar, dfn_screens=asc,
      )
      if da > db {
        return -1
      }
      if da < db {
        strict = true
      }
    }
  }
  if strict {
    1
  } else {
    0
  }
}

///|
/// 1 スロットの行動を刈り込む。控えへの交代は落とさない。全部落ちたら元の配列を返す。
///
/// 「効果が無い」行動は `slot_move_inert` が決める。モデルの 1 ターンで盤面を
/// 何も変えない変化技と、相手だけに当たり生きている相手全員へのダメージが 0 で、
/// それでも起きる効果（自滅・守りの解除・設置と除去・解凍・ニードルガードと
/// メロメロボディへの接触・ひらいしん / よびみず / もらいび）を持たない技。
/// 天候・フィールド・テクスチャー・きあいだめ・ドラゴンエールなど効果のある
/// 変化技と、ダメージ 0 の自滅技は「効果が無い」に入らない。
/// - 「効果が無い」行動は、メガ宣言の有無と優先度が同じ組ごとに先頭の 1 つだけ残す
///   （深さは問わない）。この 2 つが同じなら行動順も相手のはやてがえしの成否も同じ。
/// - 葉では、メガ宣言の有無と優先度が同じダメージ技で `leaf_beats_pass` を満たす
///   ものがあれば、その組の「効果が無い」行動を落とす。相手だけに当たり、自滅・
///   反動・自分の能力低下・ひらいしん / よびみず / もらいび・ニードルガードと
///   メロメロボディへの接触・相手の解凍が無く、状態異常と能力変化が相手の特性で
///   裏返らない技。
///
/// 相手だけに当たる技は、優先度・命中・範囲・対象・メガ宣言が同じ技 k があれば、
/// 生きている相手ごとのダメージで比べて i を落とす（深さは問わない）。
/// どの場合も、i の効果を k が覆い、k だけの効果が使用者側に悪くならないとき
/// だけ（`prune_effects_cover`。状態異常・ひるみ・こんらん・能力変化・本文に
/// 百分率がある能力変化・バインド・設置と除去・解凍・接触・守りへの通り方・
/// ひらいしん / よびみず / もらいび・失敗条件）。使用者 HP の増減は自滅の有無と
/// 反動・吸収の割合。
/// - ダメージ・使用者 HP の増減・状態異常が同じなら、後ろの i を落とす。
/// - ダメージが同じで使用者 HP の増減が違うなら、k が使用者 HP で悪くならない
///   ときだけ落とす。葉より前は自滅の有無が同じときだけ（自滅は補充を早める）。
/// - 葉だけは、k のダメージが厳密に勝り、使用者 HP で悪くならないときも落とす。
/// 使用者 HP は割合で比べ、実回復量は見ない。吸収の割合が小さい技は、ダメージが
/// 大きく実回復が多くても、割合の大きい技を落とさない。ヘドロえきの相手がいれば
/// 吸収の割合が同じときだけ落とす。
/// 味方も巻く技は、技・優先度・範囲・対象・メガ宣言がすべて同じ重複だけ落とす。
///
/// ダメージは選んだ時点の盤面で測る。同じターンの相手のメガシンカ、ターン中の
/// 天候・ランク・状態の変化は見ない。HP で変わる威力と、ちからずくが本文に百分率が
/// ある能力変化の技に掛ける補正は掛けずに比べる。相手を先に倒したりひるませたり
/// して相手の行動が消えることは、使用者側に悪くならないとみなす。
fn prune_slot_actions(
  cache : DoubleEvalCache,
  mon : Combatant,
  targets : Array[Int],
  actions : Array[@doubles.DoubleAction],
  foes : Array[Combatant],
  allies : Array[Combatant],
  leaf : Bool,
  ranks? : Array[Int] = [],
  weather? : @model.Weather = @model.Weather::None,
  field? : @model.Field = @model.Field::None,
  flash_lit? : Int = -1,
  crit_boost? : Int = 0,
  foe_poisoned? : Array[Bool] = [],
  ally_poisoned? : Array[Bool] = [],
  foe_ranks? : Array[Array[Int]] = [],
  ally_ranks? : Array[Array[Int]] = [],
  foe_screens? : Array[Int] = [],
  ally_screens? : Array[Array[Int]] = [],
  screen_live? : Bool = false,
) -> Array[@doubles.DoubleAction] {
  let n = actions.length()
  if n == 0 {
    return actions
  }
  let drop = Array::make(n, false)
  let inert = Array::make(n, false)
  let locks = Array::make(n, false)
  let pri = Array::make(n, 0)
  for i in 0..<n {
    match actions[i] {
      @doubles.BenchTo(_) => ()
      _ =>
        match double_slot_move(mon, actions[i]) {
          None => drop[i] = true
          Some(mv) => {
            let view = mega_action_view(mon, actions[i])
            pri[i] = double_actor_priority(view, mv)
            locks[i] = mv.recharge
            inert[i] = slot_move_inert(
              cache,
              view,
              mv,
              action_code_of(targets, actions[i]),
              foes,
              allies,
              ranks,
              weather,
              field,
              flash_lit,
              crit_boost,
              foe_poisoned,
              foe_ranks,
              foe_screens~,
              screen_live~,
            )
          }
        }
    }
  }
  for i in 0..<n {
    if !inert[i] {
      continue
    }
    for k in 0..<i {
      if inert[k] &&
        !drop[k] &&
        pri[k] == pri[i] &&
        same_mega_flag(actions[i], actions[k]) {
        drop[i] = true
        break
      }
    }
  }
  if leaf {
    for i in 0..<n {
      if !inert[i] || drop[i] {
        continue
      }
      for k in 0..<n {
        if inert[k] ||
          pri[k] != pri[i] ||
          !same_mega_flag(actions[i], actions[k]) {
          continue
        }
        match double_slot_move(mon, actions[k]) {
          None => ()
          Some(mk) =>
            if leaf_beats_pass(
                mega_action_view(mon, actions[k]),
                mk,
                action_code_of(targets, actions[k]),
                foes,
                allies,
                weather,
              ) {
              drop[i] = true
              break
            }
        }
      }
    }
  }
  let ooze = any_ability_in(foes, ["ヘドロえき"])
  for i in 0..<n {
    if drop[i] {
      continue
    }
    let skip = match actions[i] {
      @doubles.BenchTo(_) => true
      _ => false
    }
    if skip {
      continue
    }
    match double_slot_move(mon, actions[i]) {
      None => ()
      Some(mi) => {
        let view_i = mega_action_view(mon, actions[i])
        let code_i = action_code_of(targets, actions[i])
        let chosen_i = chosen_index_of(actions[i])
        if !foe_only_code(code_i) {
          for k in 0..<i {
            if drop[k] ||
              !same_mega_flag(actions[i], actions[k]) ||
              (!leaf && locks[k] && !locks[i]) {
              continue
            }
            match double_slot_move(mon, actions[k]) {
              None => ()
              Some(mk) =>
                if pri[k] == pri[i] &&
                  mk == mi &&
                  action_code_of(targets, actions[k]) == code_i &&
                  chosen_index_of(actions[k]) == chosen_i &&
                  double_action_pivot_bench(actions[k]) ==
                  double_action_pivot_bench(actions[i]) {
                  drop[i] = true
                }
            }
          }
        } else {
          for k in 0..<n {
            if k == i ||
              drop[i] ||
              !same_mega_flag(actions[i], actions[k]) ||
              (!leaf && locks[k] && !locks[i]) {
              continue
            }
            match double_slot_move(mon, actions[k]) {
              None => ()
              Some(mk) =>
                if pri[k] == pri[i] &&
                  mk.accuracy == mi.accuracy &&
                  action_code_of(targets, actions[k]) == code_i &&
                  chosen_index_of(actions[k]) == chosen_i &&
                  double_action_pivot_bench(actions[k]) ==
                  double_action_pivot_bench(actions[i]) {
                  let rel = damages_cover(
                    cache, view_i, mk, mi, foes, allies, true, ranks, weather~,
                    field~, flash_lit~, crit_boost~, foe_poisoned~,
                    ally_poisoned~, foe_ranks~, ally_ranks~,
                    foe_screens~, ally_screens~,
                  )
                  let same = same_status_effect(mk, mi)
                  let covered = prune_effects_cover(
                    view_i, mk, mi, foes, allies, weather, leaf,
                    screen_live~,
                  )
                  let self_ok = self_hp_not_worse(mk, mi, leaf~, ooze~)
                  let self_eq = self_cost_equal(mk, mi)
                  if !item_move_protected(mi.name) &&
                    !is_item_swap_move(mk.name) &&
                    ((rel == 0 && self_eq && k < i && same && covered) ||
                      (rel == 0 && !self_eq && self_ok && covered) ||
                      (leaf && rel == 1 && covered && self_ok)) {
                    drop[i] = true
                  }
                }
            }
          }
        }
      }
    }
  }
  let out : Array[@doubles.DoubleAction] = []
  for i in 0..<n {
    if !drop[i] {
      out.push(actions[i])
    }
  }
  if out.length() == 0 {
    actions
  } else {
    out
  }
}

///|
fn raw_slot_actions(
  state : DoubleFieldHp,
  is_me : Bool,
  is_left : Bool,
  my : Array[Combatant],
  opp : Array[Combatant],
  all_targets : Array[Array[Int]],
) -> Array[@doubles.DoubleAction] {
  let slot = acting_slot(is_me, is_left)
  if hp_at(state, slot) <= 0 {
    return []
  }
  let squad = state.pos[slot_index(slot)]
  if recharge_locked(state, is_me, squad) {
    return []
  }
  let mon = squad_mon(is_me, squad, my, opp)
  let ids = bench_squads(state, is_me)
  without_bound_switch(
    state,
    slot,
    legal_slot_actions(
      mon,
      targets_of(all_targets, squad),
      slot,
      field_of(state),
      bench_occupants(state, is_me, ids),
      can_mega=slot_mega_available(state, slot, my, opp),
    ),
    my,
    opp,
  )
}

///|
fn same_bench_action(
  left : @doubles.DoubleAction?,
  right : @doubles.DoubleAction?,
) -> Bool {
  match (left, right) {
    _ => double_claims_conflict(left, right)
  }
}

///|
fn product_joints(
  left : Array[@doubles.DoubleAction],
  right : Array[@doubles.DoubleAction],
) -> Array[@doubles.DoubleJointAction] {
  let ls : Array[@doubles.DoubleAction?] = if left.length() == 0 {
    [None]
  } else {
    let acc : Array[@doubles.DoubleAction?] = []
    for a in left {
      acc.push(Some(a))
    }
    acc
  }
  let rs : Array[@doubles.DoubleAction?] = if right.length() == 0 {
    [None]
  } else {
    let acc : Array[@doubles.DoubleAction?] = []
    for a in right {
      acc.push(Some(a))
    }
    acc
  }
  let out : Array[@doubles.DoubleJointAction] = []
  for l in ls {
    for r in rs {
      if !same_bench_action(l, r) &&
        !(option_declares_mega(l) && option_declares_mega(r)) {
        out.push({ left: l, right: r })
      }
    }
  }
  out
}

///|
fn prune_one_slot(
  cache : DoubleEvalCache,
  state : DoubleFieldHp,
  is_me : Bool,
  is_left : Bool,
  actions : Array[@doubles.DoubleAction],
  my : Array[Combatant],
  opp : Array[Combatant],
  all_targets : Array[Array[Int]],
  leaf : Bool,
) -> Array[@doubles.DoubleAction] {
  if actions.length() == 0 {
    return actions
  }
  let slot = acting_slot(is_me, is_left)
  if hp_at(state, slot) <= 0 {
    return actions
  }
  let squad = state.pos[slot_index(slot)]
  let mon = battle_mon(state, is_me, squad, my, opp)
  let foes = if is_me {
    living_battle_mons(state, false, state.opp_hp, my, opp)
  } else {
    living_battle_mons(state, true, state.my_hp, my, opp)
  }
  let allies = if is_me {
    living_battle_mons(state, true, state.my_hp, my, opp)
  } else {
    living_battle_mons(state, false, state.opp_hp, my, opp)
  }
  // 防御側の段階は選んだ時点の盤面の値（foes / allies と同じ側・同じ順）。
  let foe_ranks = if is_me {
    living_battle_ranks(state, false, state.opp_hp, my, opp)
  } else {
    living_battle_ranks(state, true, state.my_hp, my, opp)
  }
  let ally_ranks = if is_me {
    living_battle_ranks(state, true, state.my_hp, my, opp)
  } else {
    living_battle_ranks(state, false, state.opp_hp, my, opp)
  }
  let flash_lit = if state.flash_live == 0 {
    -1
  } else {
    flag_at(state.flash, slot_index(slot))
  }
  // foes / allies と同じ側・同じ順 (living_battle_mons) で毒フラグを作る。
  let crit_boost = double_crit_at(state, slot_index(slot))
  let foe_poisoned = if is_me {
    double_side_poison(state, false, state.opp_hp, opp.length())
  } else {
    double_side_poison(state, true, state.my_hp, my.length())
  }
  let ally_poisoned = if is_me {
    double_side_poison(state, true, state.my_hp, my.length())
  } else {
    double_side_poison(state, false, state.opp_hp, opp.length())
  }
  let screened = state.screen_live != 0
  let foe_screen = screens_of_side(state, !is_me)
  let ally_screen = if screened {
    living_ally_screens(
      state, is_me, if is_me { state.my_hp } else { state.opp_hp }, squad, my, opp,
    )
  } else {
    []
  }
  if state.board_live == 0 {
    prune_slot_actions(
      cache,
      mon,
      targets_of(all_targets, squad),
      actions,
      foes,
      allies,
      leaf,
      ranks=read_ranks(state, slot_index(slot)),
      flash_lit~,
      crit_boost~,
      foe_poisoned~,
      ally_poisoned~,
      foe_ranks~,
      ally_ranks~,
      foe_screens=foe_screen,
      ally_screens=ally_screen,
      screen_live=screened,
    )
  } else {
    prune_slot_actions(
      cache,
      mon,
      targets_of(all_targets, squad),
      actions,
      foes,
      allies,
      leaf,
      ranks=read_ranks(state, slot_index(slot)),
      weather=state.weather,
      field=state.field,
      flash_lit~,
      crit_boost~,
      foe_poisoned~,
      ally_poisoned~,
      foe_ranks~,
      ally_ranks~,
      foe_screens=foe_screen,
      ally_screens=ally_screen,
      screen_live=screened,
    )
  }
}

///|
/// 今の場の同時行動。スロットはグローバル座標。ひんしのスロットは `None`。
fn joints_for(
  cache : DoubleEvalCache,
  state : DoubleFieldHp,
  is_me : Bool,
  leaf : Bool,
  my : Array[Combatant],
  opp : Array[Combatant],
  all_targets : Array[Array[Int]],
  prune? : Bool = true,
) -> Array[@doubles.DoubleJointAction] {
  let left_raw = raw_slot_actions(state, is_me, true, my, opp, all_targets)
  let right_raw = raw_slot_actions(state, is_me, false, my, opp, all_targets)
  if !prune {
    return product_joints(left_raw, right_raw)
  }
  let left = prune_one_slot(
    cache, state, is_me, true, left_raw, my, opp, all_targets, leaf,
  )
  let right = prune_one_slot(
    cache, state, is_me, false, right_raw, my, opp, all_targets, leaf,
  )
  product_joints(left, right)
}

///|
fn turn_after_joint(
  search : DoubleDpSearch,
  cache : DoubleEvalCache,
  state : DoubleFieldHp,
  turns_left : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
  my_targets : Array[Array[Int]],
  opp_targets : Array[Array[Int]],
  config : NashSolverConfig,
  my_left : @doubles.DoubleAction?,
  my_right : @doubles.DoubleAction?,
  opp_left : @doubles.DoubleAction?,
  opp_right : @doubles.DoubleAction?,
) -> Double {
  let my_ids = bench_squads(state, true)
  let opp_ids = bench_squads(state, false)
  let branch = copy_field(state)
  apply_snapshot_switch(branch, true, true, my_left, my_ids)
  apply_snapshot_switch(branch, true, false, my_right, my_ids)
  apply_snapshot_switch(branch, false, true, opp_left, opp_ids)
  apply_snapshot_switch(branch, false, false, opp_right, opp_ids)
  commit_turn_megas(
    branch, my_left, my_right, opp_left, opp_right, my, opp,
  )
  apply_pending_entry_hazards(branch, my, opp)
  fire_entry_intimidate(branch, my, opp)
  let actors : Array[DoubleActor] = []
  push_policy_actor(actors, branch, true, true, my_left, my_targets, my, opp, my_ids)
  push_policy_actor(actors, branch, true, false, my_right, my_targets, my, opp, my_ids)
  push_policy_actor(actors, branch, false, true, opp_left, opp_targets, my, opp, opp_ids)
  push_policy_actor(actors, branch, false, false, opp_right, opp_targets, my, opp, opp_ids)
  let orders = action_orders(actors)
  let finish = fn(s : DoubleFieldHp) -> Double {
    if search.failed.val {
      0.0
    } else if turns_left <= 1 {
      double_terminal(s, my, opp)
    } else {
      double_dp_value(
        search,
        cache,
        copy_field(s),
        turns_left - 1,
        my,
        opp,
        my_targets,
        opp_targets,
        config,
      )
    }
  }
  if orders.length() == 0 {
    settle_double_guard(branch)
    apply_double_eot(branch, my, opp)
    return finish(branch)
  }
  let mut sum = 0.0
  let n = orders.length()
  for i in 0..<n {
    if search.failed.val {
      return 0.0
    }
    let b2 = copy_field(branch)
    sum = sum +
      eval_turn(
        cache, b2, orders[i], 0, [], 0, false, my, opp, finish,
        branch_secondary=true,
      )
  }
  sum / n.to_double()
}

///|
fn drop_dup_rows(data : Array[Array[Double]]) -> Array[Array[Double]] {
  let out : Array[Array[Double]] = []
  for row in data {
    let mut seen = false
    let mut i = 0
    while i < out.length() && !seen {
      let prev = out[i]
      if prev.length() == row.length() {
        let mut eq = true
        let mut c = 0
        while c < row.length() && eq {
          if prev[c] != row[c] {
            eq = false
          }
          c = c + 1
        }
        if eq {
          seen = true
        }
      }
      i = i + 1
    }
    if !seen {
      out.push(row)
    }
  }
  out
}

///|
fn transpose_matrix(data : Array[Array[Double]]) -> Array[Array[Double]] {
  let rows = data.length()
  let cols = if rows == 0 { 0 } else { data[0].length() }
  let out : Array[Array[Double]] = []
  for j in 0..<cols {
    let col = Array::make(rows, 0.0)
    for i in 0..<rows {
      col[i] = data[i][j]
    }
    out.push(col)
  }
  out
}

///|
fn saddle_value(data : Array[Array[Double]]) -> Double? {
  let rows = data.length()
  if rows == 0 {
    return None
  }
  let cols = data[0].length()
  if cols == 0 {
    return None
  }
  let mut lower = -2.0
  for i in 0..<rows {
    let mut row_min = 2.0
    for j in 0..<cols {
      let v = data[i][j]
      if v < row_min {
        row_min = v
      }
    }
    if row_min > lower {
      lower = row_min
    }
  }
  let mut upper = 2.0
  for j in 0..<cols {
    let mut col_max = -2.0
    for i in 0..<rows {
      let v = data[i][j]
      if v > col_max {
        col_max = v
      }
    }
    if col_max < upper {
      upper = col_max
    }
  }
  if upper - lower <= DOUBLE_DP_SADDLE_TOL {
    Some((upper + lower) / 2.0)
  } else {
    None
  }
}

///|
fn dp_nash(
  search : DoubleDpSearch,
  data : Array[Array[Double]],
  config : NashSolverConfig,
) -> Double {
  if search.failed.val {
    return 0.0
  }
  if data.length() == 0 || data[0].length() == 0 {
    return 0.0
  }
  if data.length() == 1 && data[0].length() == 1 {
    return data[0][0]
  }
  match saddle_value(data) {
    Some(v) => v
    None => {
      let slim = transpose_matrix(drop_dup_rows(transpose_matrix(drop_dup_rows(data))))
      match saddle_value(slim) {
        Some(v) => v
        None =>
          try {
            nash_value_of(slim, config)
          } catch {
            _ => {
              search.failed.val = true
              0.0
            }
          }
      }
    }
  }
}

///|
fn double_dp_actions(
  search : DoubleDpSearch,
  cache : DoubleEvalCache,
  state : DoubleFieldHp,
  turns_left : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
  my_targets : Array[Array[Int]],
  opp_targets : Array[Array[Int]],
  config : NashSolverConfig,
) -> Double {
  let leaf = turns_left <= 1
  // 身代わりが有る入力は刈り込みを切る。身代わりで相手 HP の減少が変わり、ダメージ平均の支配関係が成り立たないため。
  let prune = search.prune && state.sub_live == 0
  let my_js = joints_for(
    cache,
    state,
    true,
    leaf,
    my,
    opp,
    my_targets,
    prune=prune,
  )
  let opp_js = joints_for(
    cache,
    state,
    false,
    leaf,
    my,
    opp,
    opp_targets,
    prune=prune,
  )
  if my_js.length() == 0 || opp_js.length() == 0 {
    return double_terminal(state, my, opp)
  }
  let data : Array[Array[Double]] = []
  for mine in my_js {
    if search.failed.val {
      return 0.0
    }
    let row = Array::make(opp_js.length(), 0.0)
    for j in 0..<opp_js.length() {
      if search.failed.val {
        return 0.0
      }
      let opp_j = opp_js[j]
      row[j] = turn_after_joint(
        search,
        cache,
        state,
        turns_left,
        my,
        opp,
        my_targets,
        opp_targets,
        config,
        mine.left,
        mine.right,
        opp_j.left,
        opp_j.right,
      )
    }
    data.push(row)
  }
  dp_nash(search, data, config)
}

///|
fn double_dp_decide(
  search : DoubleDpSearch,
  cache : DoubleEvalCache,
  state : DoubleFieldHp,
  turns_left : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
  my_targets : Array[Array[Int]],
  opp_targets : Array[Array[Int]],
  config : NashSolverConfig,
) -> Double {
  let my_plans = replacement_positions(state, true)
  let opp_plans = replacement_positions(state, false)
  if my_plans.length() <= 1 && opp_plans.length() <= 1 {
    let mine = if my_plans.length() == 1 { my_plans[0] } else { copy_pos(state) }
    let theirs = if opp_plans.length() == 1 { opp_plans[0] } else { copy_pos(state) }
    let next = merge_replacement(state, mine, theirs)
    if pos_same(next.pos, state.pos) {
      double_dp_actions(
        search, cache, state, turns_left, my, opp, my_targets, opp_targets, config,
      )
    } else {
      double_dp_value(
        search, cache, next, turns_left, my, opp, my_targets, opp_targets, config,
      )
    }
  } else {
    let data : Array[Array[Double]] = []
    for mine in my_plans {
      if search.failed.val {
        return 0.0
      }
      let row = Array::make(opp_plans.length(), 0.0)
      for j in 0..<opp_plans.length() {
        if search.failed.val {
          return 0.0
        }
        let next = merge_replacement(state, mine, opp_plans[j])
        row[j] = double_dp_value(
          search, cache, next, turns_left, my, opp, my_targets, opp_targets, config,
        )
      }
      data.push(row)
    }
    dp_nash(search, data, config)
  }
}

///|
fn double_dp_value(
  search : DoubleDpSearch,
  cache : DoubleEvalCache,
  state : DoubleFieldHp,
  turns_left : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
  my_targets : Array[Array[Int]],
  opp_targets : Array[Array[Int]],
  config : NashSolverConfig,
) -> Double {
  if search.failed.val {
    return 0.0
  }
  apply_pending_entry_hazards(state, my, opp)
  if !any_hp(state.my_hp) {
    return -1.0
  }
  if !any_hp(state.opp_hp) {
    return 1.0
  }
  if turns_left <= 0 {
    return double_terminal(state, my, opp)
  }
  let key = dp_key_of(state, turns_left)
  match search.memo.get(key) {
    Some(v) => {
      search.hits.val = search.hits.val + 1
      v
    }
    None => {
      search.nodes.val = search.nodes.val + 1
      let v = double_dp_decide(
        search, cache, state, turns_left, my, opp, my_targets, opp_targets, config,
      )
      if !search.failed.val {
        search.memo[key] = v
      }
      v
    }
  }
}

///|
fn dp_line_key(
  turn_limit : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
  my_targets : Array[Array[Int]],
  opp_targets : Array[Array[Int]],
) -> String {
  "D" + turn_limit.to_string() + "#" + cell_key(my, opp, my_targets, opp_targets)
}

///|
/// 先発 4 対 4 の厳密値。`turn_limit <= 1` は段階 1 と同一経路。
fn double_dp_cell_stats(
  cache : DoubleEvalCache,
  my : Array[Combatant],
  opp : Array[Combatant],
  my_targets : Array[Array[Int]],
  opp_targets : Array[Array[Int]],
  config : NashSolverConfig,
  turn_limit : Int,
) -> (Double, Int, Int) raise NashCliError {
  if turn_limit <= 1 {
    let v = cached_lead_value(
      cache, my, opp, my_targets, opp_targets, config,
    )
    return (v, 0, 0)
  }
  let key = dp_line_key(turn_limit, my, opp, my_targets, opp_targets)
  match cache.cell.get(key) {
    Some(v) => return (v, 0, 0)
    None => ()
  }
  let rev = dp_line_key(turn_limit, opp, my, opp_targets, my_targets)
  match cache.cell.get(rev) {
    Some(v) => {
      let n = 0.0 - v
      cache.cell[key] = n
      return (n, 0, 0)
    }
    None => ()
  }
  let search = new_dp_search()
  let v = double_dp_value(
    search,
    cache,
    fresh_field(my, opp),
    turn_limit,
    my,
    opp,
    my_targets,
    opp_targets,
    config,
  )
  if search.failed.val {
    raise InvalidJson("double joint matrix was rejected")
  }
  cache.cell[key] = v
  (v, search.nodes.val, search.hits.val)
}

///|
fn double_dp_cell(
  cache : DoubleEvalCache,
  my : Array[Combatant],
  opp : Array[Combatant],
  my_targets : Array[Array[Int]],
  opp_targets : Array[Array[Int]],
  config : NashSolverConfig,
  turn_limit : Int,
) -> Double raise NashCliError {
  let (v, _, _) = double_dp_cell_stats(
    cache, my, opp, my_targets, opp_targets, config, turn_limit,
  )
  v
}
