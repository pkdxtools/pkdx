///|
/// 変化技の確定能力変化 (m025) のダブル配線。
///
/// - いとをはく は 敵全体 (champions target 5) なので、当たった相手の両方の素早さが 1 段ずつ下がる。
///   味方は動かない。
/// - ギアチェンジ は自分への変化 (対象 0)。使用者の攻撃 +1 と素早さ +2 が入る。
/// 対象コードは `de_codes` の第 1 引数 (自分の左)。5 = 敵全体、7 = 自分側。

///|
test "double status stat: いとをはく は両方の相手の素早さを 2 段ずつ下げ、味方は動かない" {
  let string_shot = mk_move(
    "いとをはく",
    "むし",
    @model.Status,
    0,
    accuracy=100,
    stat_effects=[@model.StatEffect::{ stat: 4, delta: -2, target: 1 }],
  )
  let me = de_mon("Me", "むし", 200, 80, 80, 40, 80, 100, string_shot)
  let ally = de_mon("Ally", "ノーマル", 200, 80, 80, 40, 80, 20, dst_splash())
  let my = de_pair(me, ally)
  let foe_l = de_mon("FoeL", "ノーマル", 200, 80, 80, 40, 80, 30, dst_splash())
  let foe_r = de_mon("FoeR", "ノーマル", 200, 80, 80, 40, 80, 20, dst_splash())
  let (_, s) = de_open(
    my, [foe_l, foe_r], de_codes(5, 7), de_codes(7, 7),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  @debug.assert_eq(field_rank(s, 2, 4), -2)
  @debug.assert_eq(field_rank(s, 3, 4), -2)
  @debug.assert_eq(field_rank(s, 0, 4), 0)
  @debug.assert_eq(field_rank(s, 1, 4), 0)
}

///|
test "double status stat: ギアチェンジ は使用者の攻撃 +1 と素早さ +2 を入れ、相手は動かない" {
  let shift_gear = mk_move(
    "ギアチェンジ",
    "はがね",
    @model.Status,
    0,
    accuracy=100,
    stat_effects=[
      @model.StatEffect::{ stat: 0, delta: 1, target: 0 },
      @model.StatEffect::{ stat: 4, delta: 2, target: 0 },
    ],
  )
  let me = de_mon("Me", "はがね", 200, 80, 80, 40, 80, 100, shift_gear)
  let ally = de_mon("Ally", "ノーマル", 200, 80, 80, 40, 80, 20, dst_splash())
  let my = de_pair(me, ally)
  let foe_l = de_mon("FoeL", "ノーマル", 200, 80, 80, 40, 80, 30, dst_splash())
  let foe_r = de_mon("FoeR", "ノーマル", 200, 80, 80, 40, 80, 20, dst_splash())
  let (_, s) = de_open(
    my, [foe_l, foe_r], de_codes(7, 7), de_codes(7, 7),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  @debug.assert_eq(field_rank(s, 0, 0), 1)
  @debug.assert_eq(field_rank(s, 0, 4), 2)
  @debug.assert_eq(field_rank(s, 2, 4), 0)
  @debug.assert_eq(field_rank(s, 3, 4), 0)
}

///|
/// おきみやげ は使用者を ひんし にし、相手の攻撃と特攻を 2 段下げる (しめりけ は無い)。
/// 自滅は命中の有無に依らず使用者に入る (`self_ko`)。しめりけ の判定は double_self_wbtest.mbt。
test "double status stat: おきみやげ は使用者をひんしにし、相手の攻撃と特攻を 2 段下げる" {
  let memento = mk_move(
    "おきみやげ",
    "あく",
    @model.Status,
    0,
    accuracy=100,
    stat_effects=[
      @model.StatEffect::{ stat: 0, delta: -2, target: 1 },
      @model.StatEffect::{ stat: 2, delta: -2, target: 1 },
    ],
    self_ko=true,
  )
  let me = de_mon("Me", "あく", 200, 80, 80, 40, 80, 100, memento)
  let ally = de_mon("Ally", "ノーマル", 200, 80, 80, 40, 80, 20, dst_splash())
  let foe = de_mon("Foe", "ノーマル", 200, 80, 80, 40, 80, 30, dst_splash())
  let (_, s) = de_open(
    de_pair(me, ally), [foe, dst_dead()], de_codes(0, 7), de_codes(7, 7),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  @debug.assert_eq(hp_at(s, @doubles.MyLeft), 0)
  @debug.assert_eq(hp_at(s, @doubles.MyRight), 200)
  @debug.assert_eq(field_rank(s, 2, 0), -2)
  @debug.assert_eq(field_rank(s, 2, 2), -2)
}
