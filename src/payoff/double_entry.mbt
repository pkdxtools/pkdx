///|
/// ダブルの引きつけと登場時いかく。
///
/// 引きつけの本文は champout `50e7233` の `wazainfo_syn.json`（jpn）。
/// このゆびとまれ (`WAZAINFO_SYN_266`): 「相手の技を全て自分が受ける。
/// 相手を選ぶ技にしか効果はない。」
/// いかりのこな (`WAZAINFO_SYN_476`): 同じ文に「くさタイプのポケモンには効かない。」
/// `waza.json` ではどちらも available = 1、target 7、priority +2、accuracy 101。
/// 優先度は技の `priority` を `effective_priority` に通す。名前では上書きしない。
/// `move_meta` にこの 2 技の行は無い。
///
/// 相手を選ぶ技は target 0 だけ。範囲（4 / 5 / 8）と、選ばない target 9 は
/// 引きつけない。味方が自分に撃つ技も引きつけない（本文は「相手の技」）。
/// 後から成功した方が先のものを上書きする。両方残っているとき、いかりのこなを
/// 粉で受けない相手はフォロー側へ戻る。使った側がひんしになったら、その引きつけは
/// そこで終わる。ターン末に消す。DP のメモキーには入れない。
/// サイドチェンジで場所が入れ替わると、引きつけ先のスロット添字は使った体の
/// 新しい位置へ追従する（`swap_allies`）。本文は「自分が受ける」なので、
/// スロットではなく体を追う。
///
/// いかりのこなの粉無効は `powder_move_blocked`。根拠は `help_syn.json` の
/// Powder Moves（ぼうじんとくさタイプ）。ぼうじんゴーグルは champions の
/// `items` に無いので見ない。
///
/// いかくは `TOKUSEIINFO_SYN_022`「登場した時、相手の攻撃を 1 段階下げる。」
/// 先発 4 体はターン行動の前（`fresh_field`）。ひんし補充と自発交代で入った
/// ポケモンは、そのターンの技の前。補充のあとすぐに自発交代で入れ替わった
/// 途中の 1 体は、技の時点で場にいないので撃たない。相手の場に残っている
/// 2 体のこうげきを 1 段階下げる。反応と無効化は `apply_intimidate_on_entry`。
/// フラワーベールは本文が「味方のくさタイプ」なので、ダブルでは場の味方の
/// フラワーベールも見る。シングルの関数は変えない。
///
/// ランクはスロットの `[A, B, C, D, S, Acc, Eva]`。交代で 0 に戻してからいかくを掛ける。
/// メモキーは 7 段階を 1 整数にパックし、未処理の登場フラグも入れる。
/// 命中判定は攻撃側スロットの命中と防御側スロットの回避を読む。
/// 命中・回避の効果は `double_effect.mbt`。
///
/// ひらいしんとよびみずの引きつけは下の `strike_with_draw`。
/// よびみずは `drain_live = 0` のとき名前もタイプも見ない。
/// スポットライトは available = 0。
/// しろいハーブとものまねハーブは `double_herb.mbt`。技の能力ランク変化は `double_effect.mbt`。
/// メガシンカではいかくを撃たない（`double_mega.mbt`）。
/// 状態異常は `double_status.mbt`。

///|
fn is_follow_me(name : String) -> Bool {
  name == "このゆびとまれ"
}

///|
fn is_rage_powder(name : String) -> Bool {
  name == "いかりのこな"
}

///|
fn is_redirect_move(name : String) -> Bool {
  is_follow_me(name) || is_rage_powder(name)
}

///|
fn slot_of_index(i : Int) -> @doubles.DoubleSlot {
  if i == 0 {
    @doubles.MyLeft
  } else if i == 1 {
    @doubles.MyRight
  } else if i == 2 {
    @doubles.FoeLeft
  } else {
    @doubles.FoeRight
  }
}

///|
fn field_rank(state : DoubleFieldHp, slot_i : Int, stat : Int) -> Int {
  let i = slot_i * RANK_LEN + stat
  if slot_i < 0 || stat < 0 || i >= state.ranks.length() {
    0
  } else {
    state.ranks[i]
  }
}

///|
fn set_rank(state : DoubleFieldHp, slot_i : Int, stat : Int, v : Int) -> Unit {
  let i = slot_i * RANK_LEN + stat
  if slot_i >= 0 && stat >= 0 && i < state.ranks.length() {
    state.ranks[i] = v
  }
}

///|
fn read_ranks(state : DoubleFieldHp, slot_i : Int) -> Array[Int] {
  let out = Array::make(RANK_LEN, 0)
  for k in 0..<RANK_LEN {
    out[k] = field_rank(state, slot_i, k)
  }
  out
}

///|
fn write_ranks(state : DoubleFieldHp, slot_i : Int, ranks : Array[Int]) -> Unit {
  let n = if ranks.length() < RANK_LEN { ranks.length() } else { RANK_LEN }
  for k in 0..<n {
    set_rank(state, slot_i, k, ranks[k])
  }
}

///|
fn zero_slot_ranks(state : DoubleFieldHp, slot_i : Int) -> Unit {
  for k in 0..<RANK_LEN {
    set_rank(state, slot_i, k, 0)
  }
}

///|
/// `-6..+6` を 4 bit ずつ。0 段は 6。7 段階（A B C D S Acc Eva）で 28 bit に収まる。
fn pack_slot_ranks(state : DoubleFieldHp, slot_i : Int) -> Int {
  let mut p = 0
  for k in 0..<RANK_LEN {
    let r = field_rank(state, slot_i, k)
    let u = if r < -6 {
      0
    } else if r > 6 {
      12
    } else {
      r + 6
    }
    p = p * 16 + u
  }
  p
}

///|
fn spe_rank_at(state : DoubleFieldHp, slot : @doubles.DoubleSlot) -> Int {
  field_rank(state, slot_index(slot), 4)
}

///|
/// `attack_defense_stat_indices` は HABCDS（1=A .. 4=D）。ランク配列は
/// `[A, B, C, D, S, Acc, Eva]`。ボディプレスは B、特殊技は C を使う。
/// 命中と回避はダブルのダメージ段階には使わない。
fn stage_for_move(mv : @model.Move, ranks : Array[Int]) -> Int {
  if ranks.length() < 5 {
    return 0
  }
  let (idx, _) = attack_defense_stat_indices(mv)
  let ri = if idx == 1 {
    0
  } else if idx == 2 {
    1
  } else if idx == 3 {
    2
  } else if idx == 4 {
    3
  } else {
    -1
  }
  if ri < 0 {
    0
  } else {
    ranks[ri]
  }
}

///|
/// 防御側の段階。ダメージ計算が防御値に掛ける段階と同じ stat を選ぶ。
/// 物理・ボディプレス・サイコショック系は防御 (B)、特殊は特防 (D)。
/// シェルアームズだけはエンジンと同じく基礎実数の比較
/// (`resolve_stat_resolution`) で物理 / 特殊を決める。攻撃側の段階
/// `stage_for_move` は従来どおり Move.category で決める（既知の残り）。
fn def_stage_for_move(
  mv : @model.Move,
  atk : Combatant,
  dfn : Combatant,
  ranks : Array[Int],
) -> Int {
  if ranks.length() < 5 {
    return 0
  }
  let ri = if mv.name == "シェルアームズ" {
    let sr = @damage.resolve_stat_resolution(
      mv,
      atk_atk=atk.pokemon.atk,
      atk_spa=atk.pokemon.spa,
      def_def=dfn.pokemon.def_,
      def_spd=dfn.pokemon.spd,
      atk_ability="",
      def_ability="",
      critical=false,
    )
    if sr.def_stat_kind == @model.StatIndex::Def {
      1
    } else {
      3
    }
  } else {
    let (_, idx) = attack_defense_stat_indices(mv)
    if idx == 2 {
      1
    } else if idx == 4 {
      3
    } else {
      -1
    }
  }
  if ri < 0 {
    0
  } else {
    ranks[ri]
  }
}

///|
fn mon_at(
  state : DoubleFieldHp,
  idx : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Combatant {
  let squad = if idx >= 0 && idx < state.pos.length() { state.pos[idx] } else { 0 }
  battle_mon(state, idx < 2, squad, my, opp)
}

///|
fn type_is_grass(mon : Combatant) -> Bool {
  mon.pokemon.type1 == "くさ" || mon.pokemon.type2 == "くさ"
}

///|
/// 持っている本人がくさのときと、場の味方がフラワーベールのとき。
/// シングルは味方がいないので本人だけを見る。
fn flower_veil_blocks(
  state : DoubleFieldHp,
  target_idx : Int,
  target : Combatant,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Bool {
  if !type_is_grass(target) {
    return false
  }
  if target.ability == "フラワーベール" {
    return true
  }
  let ally = ally_slot(slot_of_index(target_idx))
  if hp_at(state, ally) <= 0 {
    return false
  }
  mon_at(state, slot_index(ally), my, opp).ability == "フラワーベール"
}

///|
fn intimidate_onto(
  state : DoubleFieldHp,
  entrant_idx : Int,
  target_idx : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  if hp_at(state, slot_of_index(target_idx)) <= 0 {
    return
  }
  if dsub_at(state, slot_of_index(target_idx)) > 0 {
    return
  }
  let entrant = mon_at(state, entrant_idx, my, opp)
  if entrant.ability != "いかく" {
    return
  }
  let target = mon_at(state, target_idx, my, opp)
  if flower_veil_blocks(state, target_idx, target, my, opp) {
    return
  }
  let before_e = rank_before(state, entrant_idx)
  let before_t = rank_before(state, target_idx)
  let e_ranks = read_ranks(state, entrant_idx)
  let t_ranks = read_ranks(state, target_idx)
  apply_intimidate_on_entry(
    entrant.ability,
    target.ability,
    t_ranks,
    e_ranks,
    target_type1=target.pokemon.type1,
    target_type2=target.pokemon.type2,
  )
  write_ranks(state, entrant_idx, e_ranks)
  write_ranks(state, target_idx, t_ranks)
  settle_double_pair(
    state, entrant_idx, before_e, target_idx, before_t, my, opp,
  )
}

///|
fn faster_entrant(
  state : DoubleFieldHp,
  a : Int,
  b : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Bool {
  let sa = double_actor_speed_at(mon_at(state, a, my, opp), 0)
  let sb = double_actor_speed_at(mon_at(state, b, my, opp), 0)
  if sa != sb {
    sa > sb
  } else {
    a < b
  }
}

///|
fn order_entrants(
  state : DoubleFieldHp,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Array[Int] {
  let raw : Array[Int] = []
  let n = if state.entered.length() < 4 { state.entered.length() } else { 4 }
  for i in 0..<n {
    if state.entered[i] != 0 && hp_at(state, slot_of_index(i)) > 0 {
      raw.push(i)
    }
    state.entered[i] = 0
  }
  let mut out : Array[Int] = []
  for a in raw {
    let mut i = 0
    while i < out.length() && faster_entrant(state, out[i], a, my, opp) {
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
/// `entered` が立っているスロットだけ。速い方から。呼び出した側はフラグを戻す。
fn fire_entry_intimidate(
  state : DoubleFieldHp,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  fire_board_on_entry(state, my, opp)
  let order = order_entrants(state, my, opp)
  for idx in order {
    if mon_at(state, idx, my, opp).ability != "いかく" {
      continue
    }
    let foes = if idx < 2 { [2, 3] } else { [0, 1] }
    for foe in foes {
      intimidate_onto(state, idx, foe, my, opp)
    }
  }
}

///|
fn bump_clock(state : DoubleFieldHp) -> Int {
  if state.draw_clock.length() == 0 {
    return 1
  }
  let n = state.draw_clock[0] + 1
  state.draw_clock[0] = n
  n
}

///|
fn mark_follow(state : DoubleFieldHp, slot : @doubles.DoubleSlot) -> Unit {
  let side = side_of_slot(slot)
  if side < 0 || side >= state.follow.length() || side >= state.follow_at.length() {
    return
  }
  state.follow[side] = slot_index(slot)
  state.follow_at[side] = bump_clock(state)
}

///|
fn mark_rage(state : DoubleFieldHp, slot : @doubles.DoubleSlot) -> Unit {
  let side = side_of_slot(slot)
  if side < 0 || side >= state.rage.length() || side >= state.rage_at.length() {
    return
  }
  state.rage[side] = slot_index(slot)
  state.rage_at[side] = bump_clock(state)
}

///|
fn clear_draw_slot(state : DoubleFieldHp, slot : @doubles.DoubleSlot) -> Unit {
  let i = slot_index(slot)
  let side = side_of_slot(slot)
  if side >= 0 && side < state.follow.length() && state.follow[side] == i {
    state.follow[side] = -1
  }
  if side >= 0 && side < state.rage.length() && state.rage[side] == i {
    state.rage[side] = -1
  }
}

///|
fn clear_redirect(state : DoubleFieldHp) -> Unit {
  for i in 0..<state.follow.length() {
    state.follow[i] = -1
  }
  for i in 0..<state.rage.length() {
    state.rage[i] = -1
  }
}

///|
fn draw_alive(state : DoubleFieldHp, idx : Int) -> Bool {
  if idx < 0 || idx > 3 {
    false
  } else {
    hp_at(state, slot_of_index(idx)) > 0
  }
}

///|
fn powder_draw_blocked(mon : Combatant) -> Bool {
  powder_move_blocked(
    "いかりのこな",
    mon.pokemon.type1,
    mon.pokemon.type2,
    mon.ability,
  )
}

///|
/// 攻撃側から見た相手サイドの引きつけ先。無ければ -1。
fn drawn_index(
  state : DoubleFieldHp,
  actor : DoubleActor,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Int {
  if actor.target_code != 0 {
    return -1
  }
  let side = if actor.is_me { 1 } else { 0 }
  if side < 0 || side >= state.follow.length() || side >= state.rage.length() {
    return -1
  }
  let follow_i = state.follow[side]
  let rage_i = state.rage[side]
  let follow_ok = draw_alive(state, follow_i)
  let attacker = battle_mon(state, actor.is_me, actor.squad, my, opp)
  let rage_ok = draw_alive(state, rage_i) && !powder_draw_blocked(attacker)
  if follow_ok && rage_ok {
    if state.rage_at[side] >= state.follow_at[side] {
      rage_i
    } else {
      follow_i
    }
  } else if rage_ok {
    rage_i
  } else if follow_ok {
    follow_i
  } else {
    -1
  }
}

///|
/// ひらいしん。champout `50e7233` の `tokuseiinfo_syn.json`
/// `TOKUSEIINFO_SYN_031`（jpn）: 「でんきタイプの技を自分によせつける。
/// その技は効かずに特攻が１段階上がる。」usa は "draws in all Electric-type
/// moves"。範囲の名前は `help_syn.json` `help_11_11_00`: 相手は
/// 「自分以外の１匹」。自分は `help_11_11_01`、味方は `help_11_11_02`、
/// 全体・相手全体・相手ランダムは同ファイルの続き。
///
/// よせない範囲は Showdown `getMoveTargets` が `RedirectTarget` を呼ばない
/// 全体（target 4 / 5 / 6 / 8）と場（10 / 11 / 12）と自分（7）。
/// 相手（0）と相手ランダム（9）は `normal` に直し、自分以外の生存者なら
/// 味方でも受ける。自分か味方（1）と味方（2 / 14）は味方だけ。
/// 使用者自身には寄せない。`is_absorb_non_foe_target_move`（じゅうでん、
/// でんじふゆう、エレキフィールド、じばそうさ）も寄せない。
///
/// このゆびとまれ・いかりのこなは `onFoeRedirectTargetPriority: 1`、
/// ひらいしんは 0。`priorityEvent` は先に返した方で終わるので、
/// 引きつけ技が有効なら特性は上書きしない。本文は「相手を選ぶ技」だけ
/// なので target 9 は特性側が受ける（Showdown の randomNormal は
/// Follow Me も受けるが、本文を優先する）。全体技はどちらも寄せない。
/// 当たったひらいしんは、守られていなければダメージも状態も無く特攻 +1。
/// 命中より前（`hitStepTryHitEvent` が `hitStepAccuracy` の前）なので
/// 外れ枝は作らない。+6 でも無効のまま。範囲技は寄せず、当たった
/// ひらいしんだけ無効にして特攻 +1。
///
/// 複数いるときは Showdown `compareRedirectOrder` の速い方。同速の
/// effectOrder（特性が付いた順）は盤面に無いので、スロットの若い方
/// （自左、自右、相手左、相手右）に固定する。素早さは麻痺・スカーフ・
/// 素早さランク込みの `double_speed_now`。ひんしは寄せない。
/// 判定は `battle_mon` / `defender_of`（メガ後）。
///
/// かたやぶり（`TOKUSEIINFO_SYN_104`、breakable）は寄せず、直接当たっても
/// 無効にも特攻上昇にもしない。すじがねいり（`TOKUSEIINFO_SYN_242`
/// 「技を引き受ける特性や技の影響を無視する」）は特性の寄せも、
/// このゆびとまれ・いかりのこなも受けない。直接ひらいしんへ撃った技の
/// 無効と特攻 +1 は残る。よびみず（`TOKUSEIINFO_SYN_114`）は同じ文でみず技。
/// 範囲は寄せず、当たった本人だけ無効にして特攻 +1。`drain_live = 0` では
/// よびみずを見ない。かがくへんかガス・アビリティシールドは tokusei に無い。
/// スポットライトは available = 0。
fn ignores_move_draw(ability : String) -> Bool {
  ability == "すじがねいり"
}

///|
fn typed_now(atk : Combatant, mv : @model.Move, ty : String) -> Bool {
  @damage.resolve_effective_move_type(mv, @model.Weather::None, atk.ability) == ty
}

///|
fn electric_now(atk : Combatant, mv : @model.Move) -> Bool {
  typed_now(atk, mv, "でんき")
}

///|
/// もらいびが先発にも控えにも、メガ後にも無いとき 0。
fn roster_flash_live(my : Array[Combatant], opp : Array[Combatant]) -> Int {
  fn side(team : Array[Combatant]) -> Bool {
    for mon in team {
      if mon.ability == "もらいび" {
        return true
      }
      match mon.mega_form {
        Some(form) =>
          if form.ability == "もらいび" {
            return true
          }
        None => ()
      }
    }
    false
  }

  if side(my) || side(opp) { 1 } else { 0 }
}

///|
/// 攻撃側のダメージ計算。`flash_live = 0` かスロット不明なら引数のまま。
/// 未発動のもらいびの炎技は能力名を外し、キャッシュビットは 0。発動中は 1。
fn flash_calc_attacker(
  state : DoubleFieldHp,
  atk : Combatant,
  mv : @model.Move,
  slot : Int,
) -> (Combatant, Int) {
  if state.flash_live == 0 || slot < 0 {
    return (atk, 0)
  }
  let lit = flag_at(state.flash, slot) == 1
  (attacker_for_flash_fire(atk, mv, state.weather, lit), if lit { 1 } else { 0 })
}

///|
fn light_flash(state : DoubleFieldHp, slot : @doubles.DoubleSlot) -> Unit {
  if state.flash_live == 0 {
    return
  }
  state.flash = with_flag(state.flash, slot_index(slot), true)
}

///|
fn clear_flash_slot(state : DoubleFieldHp, idx : Int) -> Unit {
  if state.flash_live == 0 || state.flash == 0 {
    return
  }
  state.flash = with_flag(state.flash, idx, false)
}

///|
fn swap_flash_slots(state : DoubleFieldHp, i : Int, j : Int) -> Unit {
  if state.flash_live == 0 || state.flash == 0 {
    return
  }
  let a = flag_at(state.flash, i) == 1
  let b = flag_at(state.flash, j) == 1
  if a != b {
    state.flash = with_flag(with_flag(state.flash, i, b), j, a)
  }
}

///|
fn fire_now(state : DoubleFieldHp, atk : Combatant, mv : @model.Move) -> Bool {
  @damage.resolve_effective_move_type(mv, state.weather, atk.ability) == "ほのお"
}

///|
/// 当たったもらいびを無効にする。引き寄せない。特攻は上げない。
/// `flash_live = 0` では能力名もタイプも見ない。
fn flash_nullifies(
  state : DoubleFieldHp,
  actor : DoubleActor,
  target : @doubles.DoubleSlot,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Bool {
  if state.flash_live == 0 || hp_at(state, target) <= 0 {
    return false
  }
  if slot_index(live_slot(state, actor)) == slot_index(target) {
    return false
  }
  let def = defender_of(state, target, my, opp)
  if def.ability != "もらいび" {
    return false
  }
  let atk = battle_mon(state, actor.is_me, actor.squad, my, opp)
  if is_mold_breaker_ability(atk.ability) {
    return false
  }
  match move_of_actor(actor, my, opp) {
    None => false
    Some(mv) =>
      !@damage.is_absorb_non_foe_target_move(mv.name) && fire_now(state, atk, mv)
  }
}

///|
/// かたやぶりのほのおは、ダメージ計算の特性無効を外す。状態は付けない。
fn defender_for_flash_break(
  state : DoubleFieldHp,
  atk : Combatant,
  def : Combatant,
  mv : @model.Move,
) -> Combatant {
  if state.flash_live == 0 ||
    def.ability != "もらいび" ||
    !is_mold_breaker_ability(atk.ability) {
    return def
  }
  if @damage.is_absorb_non_foe_target_move(mv.name) || !fire_now(state, atk, mv) {
    return def
  }
  { ..def, ability: "" }
}

///|
fn roster_drain_live(my : Array[Combatant], opp : Array[Combatant]) -> Int {
  fn side(team : Array[Combatant]) -> Bool {
    for mon in team {
      if mon.ability == "よびみず" {
        return true
      }
      match mon.mega_form {
        Some(form) =>
          if form.ability == "よびみず" {
            return true
          }
        None => ()
      }
    }
    false
  }

  if side(my) || side(opp) { 1 } else { 0 }
}

///|
fn rod_redirects(code : Int) -> Bool {
  code == 0 || code == 1 || code == 2 || code == 9 || code == 14
}

///|
fn rod_can_take(
  code : Int,
  user : @doubles.DoubleSlot,
  holder : @doubles.DoubleSlot,
) -> Bool {
  if slot_index(user) == slot_index(holder) {
    return false
  }
  let ally = slot_is_mine(user) == slot_is_mine(holder)
  if code == 0 || code == 9 {
    true
  } else if code == 1 || code == 2 || code == 14 {
    ally
  } else {
    false
  }
}

///|
fn strike_has_target(strike : DoubleStrike) -> Bool {
  match strike {
    All(slots) => slots.length() > 0
    OneOf(slots) => slots.length() > 0
    Miss => false
  }
}

///|
/// 寄せ先のスロット。無ければ -1。ひらいしんとよびみずで共有する。
fn absorb_draw_index(
  state : DoubleFieldHp,
  actor : DoubleActor,
  my : Array[Combatant],
  opp : Array[Combatant],
  ability : String,
  ty : String,
) -> Int {
  if !rod_redirects(actor.target_code) {
    return -1
  }
  let atk = battle_mon(state, actor.is_me, actor.squad, my, opp)
  if is_mold_breaker_ability(atk.ability) {
    return -1
  }
  match move_of_actor(actor, my, opp) {
    None => -1
    Some(mv) => {
      if @damage.is_absorb_non_foe_target_move(mv.name) || !typed_now(atk, mv, ty) {
        return -1
      }
      let user = live_slot(state, actor)
      let slots = [
        @doubles.MyLeft, @doubles.MyRight, @doubles.FoeLeft, @doubles.FoeRight,
      ]
      let mut best = -1
      let mut best_spe = 0
      for holder in slots {
        if hp_at(state, holder) <= 0 ||
          !rod_can_take(actor.target_code, user, holder) {
          continue
        }
        let mon = defender_of(state, holder, my, opp)
        if mon.ability != ability {
          continue
        }
        let spe = double_speed_now(state, holder, mon)
        let idx = slot_index(holder)
        if best < 0 || spe > best_spe || (spe == best_spe && idx < best) {
          best = idx
          best_spe = spe
        }
      }
      best
    }
  }
}

///|
fn rod_draw_index(
  state : DoubleFieldHp,
  actor : DoubleActor,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Int {
  absorb_draw_index(state, actor, my, opp, "ひらいしん", "でんき")
}

///|
fn drain_draw_index(
  state : DoubleFieldHp,
  actor : DoubleActor,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Int {
  if state.drain_live == 0 {
    return -1
  }
  absorb_draw_index(state, actor, my, opp, "よびみず", "みず")
}

///|
/// この着弾を無効にして特攻 +1 にするか。寄せと、範囲で本人に当たったとき。
fn absorb_nullifies(
  state : DoubleFieldHp,
  actor : DoubleActor,
  target : @doubles.DoubleSlot,
  my : Array[Combatant],
  opp : Array[Combatant],
  ability : String,
  ty : String,
) -> Bool {
  if hp_at(state, target) <= 0 {
    return false
  }
  if slot_index(live_slot(state, actor)) == slot_index(target) {
    return false
  }
  let def = defender_of(state, target, my, opp)
  if def.ability != ability {
    return false
  }
  let atk = battle_mon(state, actor.is_me, actor.squad, my, opp)
  if is_mold_breaker_ability(atk.ability) {
    return false
  }
  match move_of_actor(actor, my, opp) {
    None => false
    Some(mv) => !@damage.is_absorb_non_foe_target_move(mv.name) && typed_now(atk, mv, ty)
  }
}

///|
fn rod_nullifies(
  state : DoubleFieldHp,
  actor : DoubleActor,
  target : @doubles.DoubleSlot,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Bool {
  if absorb_nullifies(state, actor, target, my, opp, "ひらいしん", "でんき") {
    return true
  }
  state.drain_live != 0 &&
  absorb_nullifies(state, actor, target, my, opp, "よびみず", "みず")
}

///|
fn raise_rod_spa(
  state : DoubleFieldHp,
  target : @doubles.DoubleSlot,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  let i = slot_index(target)
  let before = rank_before(state, i)
  set_rank(state, i, 2, clamp_stat_stage(field_rank(state, i, 2) + 1))
  settle_double_slot(state, i, before, my, opp)
}

///|
/// かたやぶりのでんきは、ダメージ計算の特性無効を外す。
fn defender_for_electric_break(
  atk : Combatant,
  def : Combatant,
  mv : @model.Move,
) -> Combatant {
  if def.ability != "ひらいしん" || !is_mold_breaker_ability(atk.ability) {
    return def
  }
  if @damage.is_absorb_non_foe_target_move(mv.name) || !electric_now(atk, mv) {
    return def
  }
  { ..def, ability: "" }
}

///|
/// `drain_live = 0` のときはでんきだけ。よびみずはみず技のときだけ外す。
fn defender_for_draw_break(
  atk : Combatant,
  def : Combatant,
  mv : @model.Move,
  drain_live : Int,
) -> Combatant {
  let broken = defender_for_electric_break(atk, def, mv)
  if broken.ability != def.ability {
    return broken
  }
  if drain_live == 0 ||
    def.ability != "よびみず" ||
    !is_mold_breaker_ability(atk.ability) {
    return def
  }
  if @damage.is_absorb_non_foe_target_move(mv.name) || !typed_now(atk, mv, "みず") {
    return def
  }
  { ..def, ability: "" }
}

///|
fn strike_with_draw(
  state : DoubleFieldHp,
  actor : DoubleActor,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> DoubleStrike {
  let atk = battle_mon(state, actor.is_me, actor.squad, my, opp)
  let stalwart = ignores_move_draw(atk.ability)
  if !stalwart {
    let draw = drawn_index(state, actor, my, opp)
    if draw >= 0 {
      return All([slot_of_index(draw)])
    }
  }
  let base = strike_plan(state, actor, my, opp)
  if stalwart || !strike_has_target(base) {
    return base
  }
  let rod = rod_draw_index(state, actor, my, opp)
  if rod >= 0 {
    return All([slot_of_index(rod)])
  }
  let drain = drain_draw_index(state, actor, my, opp)
  if drain < 0 {
    base
  } else {
    All([slot_of_index(drain)])
  }
}
