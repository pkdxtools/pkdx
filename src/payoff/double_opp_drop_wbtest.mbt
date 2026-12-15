///|
/// ダブルのダメージ技の確定能力変化 (`stat_effects`) の配線テスト。
///
/// - 相手への低下 (対象 1) は当たったスロットごとに 1 回ずつ付く (`apply_struck_stats`)。
///   こごえるかぜ (champions target 5 = 敵全体) は両方の相手、りんぷん の相手だけ止まる。
/// - ちからずく の使用者は相手への低下を失う。
/// - 自分への変化 (対象 0) は追加効果ではないので ちからずく でも残る。
///
/// 対象コードは `de_codes` の第 1 引数 (自分の左) に入れる。5 = 敵全体、7 = 自分側。
/// スロットは 0 = 自分の左、1 = 自分の右、2 = 相手の左、3 = 相手の右。

///|
fn dod2_icy(stat_effects? : Array[@model.StatEffect] = [
  @model.StatEffect::{ stat: 4, delta: -1, target: 1 },
]) -> @model.Move {
  mk_move("こごえるかぜ", "こおり", @model.Special, 55, accuracy=100, stat_effects~)
}

///|
fn dod2_pair_foes(
  left_ability? : String = "",
  right_ability? : String = "",
) -> Array[Combatant] {
  let foe_l = de_mon("L", "ノーマル", 200, 80, 80, 40, 80, 30, dst_splash(), ability=left_ability)
  let foe_r = de_mon("R", "ノーマル", 200, 80, 80, 40, 80, 20, dst_splash(), ability=right_ability)
  [foe_l, foe_r]
}

///|
/// **Case 1 (敵全体の確定低下)**: こごえるかぜ は両方の相手の素早さを 1 段下げ、味方と自分は動かない。
test "double opp drop: こごえるかぜは両方の相手の素早さを 1 段ずつ下げ、味方は動かない" {
  let me = de_mon("Me", "こおり", 200, 80, 80, 40, 80, 100, dod2_icy())
  let ally = de_mon("Ally", "ノーマル", 180, 70, 80, 40, 80, 40, dst_splash())
  let my = de_pair(me, ally)
  let foes = dod2_pair_foes()
  let (_, s) = de_open(
    my, [foes[0], foes[1]], de_codes(5, 7), de_codes(7, 7),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  @debug.assert_eq(field_rank(s, 2, 4), -1)
  @debug.assert_eq(field_rank(s, 3, 4), -1)
  @debug.assert_eq(field_rank(s, 0, 4), 0)
  @debug.assert_eq(field_rank(s, 1, 4), 0)
}

///|
/// **Case 2 (りんぷん の相手だけ止まる)**: 左の相手が りんぷん なら、その相手だけ下がらず、
/// 右の相手は 1 段下がる。スロットごとの独立な判定。
test "double opp drop: りんぷんの相手だけ素早さ低下を受けず、もう一方は下がる" {
  let me = de_mon("Me", "こおり", 200, 80, 80, 40, 80, 100, dod2_icy())
  let ally = de_mon("Ally", "ノーマル", 180, 70, 80, 40, 80, 40, dst_splash())
  let my = de_pair(me, ally)
  let foes = dod2_pair_foes(left_ability="りんぷん")
  let (_, s) = de_open(
    my, [foes[0], foes[1]], de_codes(5, 7), de_codes(7, 7),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  @debug.assert_eq(field_rank(s, 2, 4), 0)
  @debug.assert_eq(field_rank(s, 3, 4), -1)
}

///|
/// **Case 3 (ちからずく の使用者)**: 相手への素早さ低下は付かず、両方の相手は動かない。
test "double opp drop: ちからずくの使用者のこごえるかぜは相手の素早さを下げない" {
  let me = de_mon("Me", "こおり", 200, 80, 80, 40, 80, 100, dod2_icy(), ability="ちからずく")
  let ally = de_mon("Ally", "ノーマル", 180, 70, 80, 40, 80, 40, dst_splash())
  let my = de_pair(me, ally)
  let foes = dod2_pair_foes()
  let (_, s) = de_open(
    my, [foes[0], foes[1]], de_codes(5, 7), de_codes(7, 7),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  @debug.assert_eq(field_rank(s, 2, 4), 0)
  @debug.assert_eq(field_rank(s, 3, 4), 0)
}

///|
/// **Case 4 (自分への確定低下は ちからずく でも残る)**: アームハンマー (自分 Spe -1、対象 0) は
/// 使用者が ちからずく でも自分の素早さが 1 段下がる。
test "double opp drop: ちからずくの使用者のアームハンマーは自分の素早さを 1 段下げる" {
  let hammer = mk_move("アームハンマー", "かくとう", @model.Physical, 100, accuracy=100, stat_effects=[
    @model.StatEffect::{ stat: 4, delta: -1, target: 0 },
  ])
  let me = de_mon("Me", "かくとう", 200, 80, 80, 40, 80, 100, hammer, ability="ちからずく")
  let my = de_pair(me, dst_dead())
  let foes = dod2_pair_foes()
  let (_, s) = de_open(
    my, [foes[0], foes[1]], de_codes(5, 7), de_codes(7, 7),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  @debug.assert_eq(field_rank(s, 0, 4), -1)
}
