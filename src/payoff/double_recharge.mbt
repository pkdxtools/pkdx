///|
/// ダブルの反動待ち（はかいこうせん・ギガインパクト等）。命中して生き残った使用者は、
/// 次のターンに技も交代もできない。squad の bit は自陣が 0..7、相手陣が 8..15。
/// `recharge` は今のターンに行動できない squad（前のターンに命中した分）。
/// `recharge_next` はこのターン中に命中した分で、ターン終了時に `recharge` へ移す。
/// ひんしと交代で出ていく squad からは両方を外す。
fn recharge_bit(is_me : Bool, squad : Int) -> Int {
  if squad < 0 || squad > 7 {
    0
  } else if is_me {
    1 << squad
  } else {
    1 << (squad + 8)
  }
}

///|
fn recharge_locked(s : DoubleFieldHp, is_me : Bool, squad : Int) -> Bool {
  (s.recharge & recharge_bit(is_me, squad)) != 0
}

///|
fn recharge_mark_next(s : DoubleFieldHp, is_me : Bool, squad : Int) -> Unit {
  s.recharge_next = s.recharge_next | recharge_bit(is_me, squad)
}

///|
fn recharge_clear_squad(s : DoubleFieldHp, is_me : Bool, squad : Int) -> Unit {
  let b = recharge_bit(is_me, squad)
  s.recharge = s.recharge - (s.recharge & b)
  s.recharge_next = s.recharge_next - (s.recharge_next & b)
}

///|
fn clear_recharge_on_leave(s : DoubleFieldHp, idx : Int, old_squad : Int) -> Unit {
  recharge_clear_squad(s, slot_is_mine(slot_of_index(idx)), old_squad)
}

///|
fn recharge_roll_over(s : DoubleFieldHp) -> Unit {
  s.recharge = s.recharge_next
  s.recharge_next = 0
}

///|
fn recharge_key(s : DoubleFieldHp) -> Int {
  s.recharge | (s.recharge_next << 16)
}
