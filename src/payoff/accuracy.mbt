///|
/// 命中ランクと回避ランク。シングルの DP / MC とダブルの命中判定が使う。
///
/// ランク配列は `[A, B, C, D, S, Acc, Eva]`（長さ 7）。添字 5 が命中、6 が回避。
/// 段階のクランプは既存どおり `clamp_rank_for`（通常 ±2）。
///
/// 命中段階の式は Showdown `sim/battle-actions.ts` の `hitStepAccuracy`:
/// `boost = clamp(攻撃側の命中段階 − 防御側の回避段階, -6, +6)`。
/// `boost > 0` なら `trunc(accuracy * (3 + boost) / 3)`、
/// `boost < 0` なら `trunc(accuracy * 3 / (3 - boost))`。
/// 命中 101 は必中のまま（ランクを見ない）。ロール用に 100 を超えた値は 100 に落とす
/// （Showdown の `randomChance(accuracy, 100)` は 100 超を必中として扱う）。
/// ダブルは対象ごとに攻撃側スロットの命中と防御側スロットの回避を読む。
/// 場を対象にする技は防御側の回避を 0 とする。

///|
pub const RANK_LEN : Int = 7

///|
pub const ACC_STAT : Int = 5

///|
pub const EVA_STAT : Int = 6

///|
fn zero_ranks7() -> Array[Int] {
  [0, 0, 0, 0, 0, 0, 0]
}

///|
fn acc_rank_at(ranks : Array[Int], stat : Int) -> Int {
  if stat >= 0 && stat < ranks.length() {
    ranks[stat]
  } else {
    0
  }
}

///|
fn reset_rank_array(ranks : Array[Int]) -> Unit {
  for k in 0..<ranks.length() {
    ranks[k] = 0
  }
}

///|
/// 長さ 5 の fixture でも命中・回避を書けるように 7 まで 0 で伸ばす。
fn pad_ranks7(ranks : Array[Int]) -> Unit {
  while ranks.length() < RANK_LEN {
    ranks.push(0)
  }
}

///|
/// Showdown `hitStepAccuracy` の段階倍率。`base` は技の命中（1..100）。
fn accuracy_after_stages(base : Int, acc_rank : Int, eva_rank : Int) -> Int {
  if base <= 0 {
    return base
  }
  if base >= 101 {
    return base
  }
  let mut boost = acc_rank - eva_rank
  if boost > 6 {
    boost = 6
  } else if boost < -6 {
    boost = -6
  }
  let staged = if boost > 0 {
    base * (3 + boost) / 3
  } else if boost < 0 {
    base * 3 / (3 - boost)
  } else {
    base
  }
  if staged > 100 {
    100
  } else {
    staged
  }
}

///|
fn accuracy_with_ranks(
  base : Int,
  atk_ranks : Array[Int],
  def_ranks : Array[Int],
) -> Int {
  accuracy_after_stages(
    base,
    acc_rank_at(atk_ranks, ACC_STAT),
    acc_rank_at(def_ranks, EVA_STAT),
  )
}

///|
fn apply_opp_rank_drop(
  ranks : Array[Int],
  ability : String,
  stat : Int,
  delta : Int,
  type1 : String,
  type2 : String,
) -> Unit {
  if stat < 0 || stat >= ranks.length() || delta >= 0 {
    return
  }
  let flipped = self_stage_delta(ability, delta)
  if flipped >= 0 {
    apply_self_stage_delta(ranks, ability, stat, delta)
    return
  }
  if ability_blocks_opp_stat_drop(ability, stat, type1~, type2~) {
    return
  }
  if apply_opp_stat_drop(ability, ranks, stat, flipped) {
    apply_opp_drop_reaction(ability, ranks)
  }
}

///|
/// 確定の命中・回避変化。名前で判定する。シングルとダブルが同じ関数を呼ぶ。
/// どろかけはダメージ技の追加効果なので、HP 減少・ちからずく・りんぷんで落とす。
/// だくりゅう / ナイトバーストの確率ダウンは `chance_stat.mbt`。
/// きりばらいは命中した変化技として相手の回避を 1 段階下げる。
/// ダブルの範囲技は当たった対象ごとにこの関数を呼ぶ。自分への変化は使用者スロットだけ。
fn is_acc_eva_move(name : String) -> Bool {
  name == "かげぶんしん" ||
  name == "ちいさくなる" ||
  name == "とぐろをまく" ||
  name == "あまいかおり" ||
  name == "どろかけ" ||
  name == "きりばらい"
}

///|
fn is_self_acc_eva_move(name : String) -> Bool {
  name == "かげぶんしん" || name == "ちいさくなる" || name == "とぐろをまく"
}

///|
fn apply_acc_eva_effects(
  self_ranks : Array[Int],
  opp_ranks : Array[Int],
  opp_alive : Bool,
  mv : @model.Move,
  attacker_ability : String,
  defender_ability : String,
  hp_lost : Int,
  defender_type1? : String = "",
  defender_type2? : String = "",
) -> Unit {
  if mv.name != "かげぶんしん" &&
    mv.name != "ちいさくなる" &&
    mv.name != "とぐろをまく" &&
    mv.name != "あまいかおり" &&
    mv.name != "どろかけ" &&
    mv.name != "きりばらい" {
    return
  }
  pad_ranks7(self_ranks)
  pad_ranks7(opp_ranks)
  if mv.name == "かげぶんしん" {
    apply_self_stage_delta(self_ranks, attacker_ability, EVA_STAT, 1)
  } else if mv.name == "ちいさくなる" {
    apply_self_stage_delta(self_ranks, attacker_ability, EVA_STAT, 2)
  } else if mv.name == "とぐろをまく" {
    apply_self_stage_delta(self_ranks, attacker_ability, 0, 1)
    apply_self_stage_delta(self_ranks, attacker_ability, 1, 1)
    apply_self_stage_delta(self_ranks, attacker_ability, ACC_STAT, 1)
  } else if mv.name == "あまいかおり" {
    if opp_alive {
      apply_opp_rank_drop(
        opp_ranks, defender_ability, EVA_STAT, -2, defender_type1, defender_type2,
      )
    }
  } else if mv.name == "どろかけ" {
    if opp_alive &&
      hp_lost > 0 &&
      !ability_strips_secondaries(attacker_ability) &&
      !ability_blocks_secondary(defender_ability) {
      apply_opp_rank_drop(
        opp_ranks, defender_ability, ACC_STAT, -1, defender_type1, defender_type2,
      )
    }
  } else if mv.name == "きりばらい" {
    if opp_alive {
      apply_opp_rank_drop(
        opp_ranks, defender_ability, EVA_STAT, -1, defender_type1, defender_type2,
      )
    }
  }
}
