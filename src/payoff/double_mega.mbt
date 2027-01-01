///|
/// ダブルのメガシンカ。シングルの `can_mega` / `effective_combatant` /
/// `turn_start_mega` と同じ規則で、定数は分けない。
///
/// 宣言は技と同時（champout `50e7233` の `app_tutorial.json`
/// `btl_tut_02_win_context_02_p1_00`: メガシンカを選んでから技を選ぶ。
/// `help_syn.json` の `help_02_00` / `help_02_00_00` / `help_02_00_01`:
/// 能力が大きく上がり、タイプや特性が変わることがある。対応したメガストーンが
/// 必要。対戦中 1 度）。解決は技の命中・まひ・ねむり・外れより前。
/// Showdown の megaEvo（order 104、技は 200）とシングルの `turn_start_mega`
/// に合わせ、技が失敗しても進化は残る。
///
/// ゲートは `mega_form = Some`。ストーン名は見ない。シングルの `can_mega`
/// と同じで、所持の確認は構築を載せる側。1 チーム 1 体。すでにメガの個体
/// （`mega_form = None`）と控えは宣言できない。進化は squad に残り、交代しても
/// 戻らない。
///
/// 種族値・タイプ・特性は `effective_combatant`。HP と体重はベースのまま
/// （`MegaForm` に体重は無く、シングルも `weight: base.weight`）。
/// いかくは登場時だけ（`TOKUSEIINFO_SYN_022`「登場した時」）。メガでは
/// `entered` を立てないので撃たない。交代で入った相手のいかくは、残っている
/// 側のメガ後特性を見る。ひでり等の天候特性はメガでは撃たない（シングルの
/// DP / MC と同じ。登場時だけ `fire_board_on_entry`）。
///
/// 両スロットが同じターンに宣言した組は、段階 1 の展開と段階 3 の直積から
/// 除く。ロールアウトの ε 乱択だけ両方を宣言でき、そのときはメガ前の素早さが
/// 速い方だけ進化する。同速は左。段階 3 の刈り込みは、メガする行動としない
/// 行動を比べない。比較相手は、すでに進化している squad のメガ後の値。

///|
fn has_mega_form(c : Combatant) -> Bool {
  match c.mega_form {
    Some(_) => true
    None => false
  }
}

///|
fn action_declares_mega(action : @doubles.DoubleAction) -> Bool {
  match action {
    @doubles.Mega(_) |
    @doubles.MegaOn(_, _) |
    @doubles.MegaSwitch(_, _) |
    @doubles.MegaOnSwitch(_, _, _) => true
    _ => false
  }
}

///|
fn option_declares_mega(action : @doubles.DoubleAction?) -> Bool {
  match action {
    Some(a) => action_declares_mega(a)
    None => false
  }
}

///|
fn same_mega_flag(
  a : @doubles.DoubleAction,
  b : @doubles.DoubleAction,
) -> Bool {
  action_declares_mega(a) == action_declares_mega(b)
}

///|
/// その行動がメガ宣言ならメガ後の戦闘値。宣言でなければ `mon` そのもの。
fn mega_action_view(mon : Combatant, action : @doubles.DoubleAction) -> Combatant {
  if action_declares_mega(action) {
    effective_combatant(mon, true)
  } else {
    mon
  }
}

///|
fn mega_row(state : DoubleFieldHp, is_me : Bool) -> Array[Int] {
  if is_me {
    state.my_mega
  } else {
    state.opp_mega
  }
}

///|
fn mega_bit(state : DoubleFieldHp, is_me : Bool, squad : Int) -> Int {
  let row = mega_row(state, is_me)
  if squad >= 0 && squad < row.length() {
    row[squad]
  } else {
    0
  }
}

///|
fn side_mega_used(state : DoubleFieldHp, is_me : Bool) -> Bool {
  let mut used = false
  for bit in mega_row(state, is_me) {
    if bit != 0 {
      used = true
    }
  }
  used
}

///|
fn set_mega_bit(state : DoubleFieldHp, is_me : Bool, squad : Int) -> Unit {
  let row = mega_row(state, is_me)
  if squad >= 0 && squad < row.length() {
    row[squad] = 1
  }
}

///|
/// メモキー用。squad 0 が 1 の位。シフトは使わない。
fn pack_mega_bits(xs : Array[Int]) -> Int {
  let mut acc = 0
  let mut place = 1
  for bit in xs {
    if bit != 0 {
      acc = acc + place
    }
    place = place * 2
  }
  acc
}

///|
/// すでに進化している squad はメガ後の戦闘値。そうでなければ同じ参照。
fn battle_mon(
  state : DoubleFieldHp,
  is_me : Bool,
  squad : Int,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Combatant {
  let base = squad_mon(is_me, squad, my, opp)
  let eff0 = effective_combatant(base, mega_bit(state, is_me, squad) != 0)
  let eff = if state.type_live == 0 {
    eff0
  } else {
    let idx = field_slot_of(state, is_me, squad)
    if idx < 0 {
      eff0
    } else {
      mon_with_type_lock(eff0, quint_at(state.type_lock, idx))
    }
  }
  if state.herb_live == 0 || state.used_item == 0 || squad < 0 {
    return eff
  }
  if item_used(state, is_me, squad) && holds_stat_herb(eff.item) {
    { ..eff, item: "" }
  } else {
    eff
  }
}

///|
/// 場にいて、生きていて、`mega_form` があり、この squad もこのチームも
/// まだメガしていない。
fn slot_mega_available(
  state : DoubleFieldHp,
  slot : @doubles.DoubleSlot,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Bool {
  if hp_at(state, slot) <= 0 {
    return false
  }
  let is_me = slot_is_mine(slot)
  let squad = at_or0(state.pos, slot_index(slot))
  let mon = squad_mon(is_me, squad, my, opp)
  if !has_mega_form(mon) {
    return false
  }
  mega_bit(state, is_me, squad) == 0 && !side_mega_used(state, is_me)
}

///|
fn pre_mega_speed(
  state : DoubleFieldHp,
  slot : @doubles.DoubleSlot,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Int {
  let squad = at_or0(state.pos, slot_index(slot))
  double_speed_now(state, slot, squad_mon(slot_is_mine(slot), squad, my, opp))
}

///|
/// 交代のあと、いかくと行動順の前。両方が宣言したときはメガ前の素早さが
/// 速い方だけ。同速は左。
fn commit_side_megas(
  state : DoubleFieldHp,
  is_me : Bool,
  left : @doubles.DoubleAction?,
  right : @doubles.DoubleAction?,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  let left_slot = acting_slot(is_me, true)
  let right_slot = acting_slot(is_me, false)
  let left_ok = option_declares_mega(left) &&
    slot_mega_available(state, left_slot, my, opp)
  let right_ok = option_declares_mega(right) &&
    slot_mega_available(state, right_slot, my, opp)
  let mut take_left = false
  let mut take_right = false
  if left_ok && right_ok {
    let ls = pre_mega_speed(state, left_slot, my, opp)
    let rs = pre_mega_speed(state, right_slot, my, opp)
    if rs > ls {
      take_right = true
    } else {
      take_left = true
    }
  } else {
    take_left = left_ok
    take_right = right_ok
  }
  if take_left {
    set_mega_bit(state, is_me, at_or0(state.pos, slot_index(left_slot)))
  }
  if take_right {
    set_mega_bit(state, is_me, at_or0(state.pos, slot_index(right_slot)))
  }
}

///|
fn commit_turn_megas(
  state : DoubleFieldHp,
  my_left : @doubles.DoubleAction?,
  my_right : @doubles.DoubleAction?,
  opp_left : @doubles.DoubleAction?,
  opp_right : @doubles.DoubleAction?,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  commit_side_megas(state, true, my_left, my_right, my, opp)
  commit_side_megas(state, false, opp_left, opp_right, my, opp)
}

///|
fn with_mega_option(action : @doubles.DoubleAction?) -> @doubles.DoubleAction? {
  match action {
    Some(@doubles.Use(i)) => Some(@doubles.Mega(i))
    Some(@doubles.UseOn(i, slot)) => Some(@doubles.MegaOn(i, slot))
    Some(@doubles.UseSwitch(i, bench)) => Some(@doubles.MegaSwitch(i, bench))
    Some(@doubles.UseOnSwitch(i, slot, bench)) =>
      Some(@doubles.MegaOnSwitch(i, slot, bench))
    _ => None
  }
}

///|
fn action_options(
  action : @doubles.DoubleAction?,
  can : Bool,
) -> Array[@doubles.DoubleAction?] {
  let out : Array[@doubles.DoubleAction?] = [action]
  if can {
    match with_mega_option(action) {
      None => ()
      Some(mega) => out.push(Some(mega))
    }
  }
  out
}

///|
/// 先発の同時行動に、メガできる側の宣言を足す。どちらもメガできなければ
/// 同じ配列を返す。両方がメガする組は除く。
fn expand_mega_joints(
  joints : Array[@doubles.DoubleJointAction],
  left_can : Bool,
  right_can : Bool,
) -> Array[@doubles.DoubleJointAction] {
  if !left_can && !right_can {
    return joints
  }
  let out : Array[@doubles.DoubleJointAction] = []
  for joint in joints {
    let ls = action_options(joint.left, left_can)
    let rs = action_options(joint.right, right_can)
    for left in ls {
      for right in rs {
        if !(option_declares_mega(left) && option_declares_mega(right)) {
          out.push({ left, right })
        }
      }
    }
  }
  out
}
