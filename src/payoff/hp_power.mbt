///|
/// 残り HP に比例する威力。champout `c58cd0e` の `wazainfo_syn`:
/// - ふんか / しおふき / ドラゴンエナジー: 自分の残り HP が少ないほど下がる。1–150。
/// - にぎりつぶす: 相手の残り HP が多いほど高い。1–120。
/// - ハードプレス: 同じ。1–100。
/// - じたばた / きしかいせい: 自分の残り HP が少ないほど上がる。20–200。
///
/// 本文は区切りを書かない。線形の 5 つは `base * cur / max` の切り捨てで、
/// 1 未満は 1。満タンなら DB の威力そのもの（キャッシュキーは既存のまま）。
/// じたばた / きしかいせいの段階は本文に無い。Showdown の
/// `floor(48 * hp / max)` の閾値 (2 / 5 / 10 / 17 / 33) を使う。
/// 満タンは 20 で、DB の威力 1 とは一致しない。
///
/// 該当技が技リストに無い入力は `hp = 0`。呼び出し側はそのときこの関数を呼ばない。

///|
priv struct RosterV130 {
  hp : Int
  extra : Int
  bind : Int
  stat : Int
  ty : Int
}

///|
/// 0 = 比例しない。1 = 自分の HP に線形。2 = 相手の HP に線形。3 = じたばた表。
fn hp_power_kind(name : String) -> Int {
  if name == "ふんか" || name == "しおふき" || name == "ドラゴンエナジー" {
    1
  } else if name == "にぎりつぶす" || name == "ハードプレス" {
    2
  } else if name == "じたばた" || name == "きしかいせい" {
    3
  } else {
    0
  }
}

///|
fn note_v130_move(mv : @model.Move, acc : RosterV130) -> RosterV130 {
  let hp = if acc.hp != 0 || hp_power_kind(mv.name) == 0 { acc.hp } else { 1 }
  let bind = if acc.bind != 0 || !move_binds(mv.name) { acc.bind } else { 1 }
  let stat = if acc.stat != 0 || chance_stat_spec(mv.name) is None {
    acc.stat
  } else {
    1
  }
  let ty = if acc.ty != 0 || mv.name != "テクスチャー" { acc.ty } else { 1 }
  let extra = if stat != 0 || ty != 0 { 1 } else { 0 }
  { hp, extra, bind, stat, ty }
}

///|
fn roster_v130_flags(
  my : Array[Combatant],
  opp : Array[Combatant],
) -> RosterV130 {
  let mut acc = { hp: 0, extra: 0, bind: 0, stat: 0, ty: 0 }
  for mon in my {
    for mv in mon.moves {
      acc = note_v130_move(mv, acc)
    }
  }
  for mon in opp {
    for mv in mon.moves {
      acc = note_v130_move(mv, acc)
    }
  }
  acc
}

///|
fn ratio_power(base : Int, cur : Int, max_hp : Int) -> Int {
  if max_hp <= 0 {
    return base
  }
  if cur <= 0 {
    return 1
  }
  if cur >= max_hp {
    return base
  }
  let p = base * cur / max_hp
  if p < 1 { 1 } else { p }
}

///|
/// `n = floor(48 * cur / max)`。本文は 20–200 と「少ないほど高い」だけ。
fn flail_power(cur : Int, max_hp : Int) -> Int {
  if max_hp <= 0 {
    return 20
  }
  let mut n = 48 * cur / max_hp
  if n < 1 {
    n = 1
  }
  if n < 2 {
    200
  } else if n < 5 {
    150
  } else if n < 10 {
    100
  } else if n < 17 {
    80
  } else if n < 33 {
    40
  } else {
    20
  }
}

///|
/// 比例しない技、または計算後の威力が元と同じときは引数を返す。
fn move_with_hp_power(
  mv : @model.Move,
  user_cur : Int,
  user_max : Int,
  tgt_cur : Int,
  tgt_max : Int,
) -> @model.Move {
  let kind = hp_power_kind(mv.name)
  if kind == 0 {
    return mv
  }
  let p = if kind == 1 {
    ratio_power(mv.power, user_cur, user_max)
  } else if kind == 2 {
    ratio_power(mv.power, tgt_cur, tgt_max)
  } else {
    flail_power(user_cur, user_max)
  }
  if p == mv.power { mv } else { { ..mv, power: p } }
}

///|
///|
fn arm_v130_cache(
  cache : DamageCache,
  my : Array[Combatant],
  opp : Array[Combatant],
) -> Unit {
  let f = roster_v130_flags(my, opp)
  cache.hp_scale = f.hp
  cache.extra_live = f.extra
  // だくりゅう / ナイトバーストは chance_stat_spec に載る。念のため extra も立てる。
  if cache.extra_live == 0 && roster_has_chance_acc_drop(my, opp) {
    cache.extra_live = 1
  }
}

///|
/// `cur < 0` は満タン。フラグが 0 のアームは名前を見ない。
fn payoff_scaled_move(
  mv : @model.Move,
  atk : Combatant,
  def : Combatant,
  atk_hp : Int,
  def_hp : Int,
  hp_live : Int,
  extra_live : Int,
  acc_chance? : Bool = false,
) -> @model.Move {
  let mut out = mv
  if hp_live != 0 {
    let amax = combatant_max_hp(atk)
    let dmax = combatant_max_hp(def)
    let ac = if atk_hp < 0 { amax } else { atk_hp }
    let dc = if def_hp < 0 { dmax } else { def_hp }
    out = move_with_hp_power(out, ac, amax, dc, dmax)
  }
  if extra_live != 0 && ability_strips_secondaries(atk.ability) {
    out = if acc_chance {
      move_with_sheer_chance_singles(out)
    } else {
      move_with_sheer_chance(out)
    }
  }
  out
}
