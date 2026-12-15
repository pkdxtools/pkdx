///|
/// 変化技の相手への上昇 (いばる: 相手の攻撃 +2) の MC 配線と DP / MC の parity。
///
/// 1v1 で両者とも技 1 本 (行動の選択なし)。自分の いばる が先に動き、相手の たいあたり の攻撃が
/// 2 段上がる。DP (exact) と MC (rollout 平均) が許容誤差内で一致し、対照 (はねる) との差が閾値より大きい。
/// HP 1000 は KO の閾値を跨がせない (DP は平均ダメージ、MC は乱数を抽選するため)。
/// いばる の混乱は見ない (confusion_chance 0)。上昇の経路だけを見る。

///|
fn sspm_side(name : String, mv : @model.Move, spe : Int) -> Combatant {
  im_combatant({ ..im_pokemon(name, hp=1000, spe=spe), type1: "ノーマル" }, [mv], ability="")
}

///|
test "いばる MC/DP parity: 相手の攻撃 +2 が MC と DP で一致し、対照との差がある" {
  let swagger = mk_move(
    "いばる",
    "ノーマル",
    @model.Status,
    0,
    accuracy=100,
    stat_effects=[@model.StatEffect::{ stat: 0, delta: 2, target: 1 }],
  )
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let tackle = mk_move("たいあたり", "ノーマル", @model.Physical, 80, accuracy=100)
  let target = [sspm_side("target", tackle, 80)]
  let mine = [sspm_side("swagger", swagger, 120)]
  let control = [sspm_side("control", splash, 120)]
  let dp = switching_game_winrate(mine, target, 3)
  let dp_control = switching_game_winrate(control, target, 3)
  let mc = team_monte_carlo_value(mine, target, 8192, 20261215UL, turn_limit=3)
  // 相手の攻撃が上がると自分の被ダメが増え、自分の値は下がる (対照より小さい)。
  assert_true(dp_control - dp > 0.005)
  assert_true((dp - mc).abs() < 0.02)
}

///|
/// おきみやげ (変化技の自滅) の DP / MC parity。使用者は 1 体 1 技 (強制手) で、先攻して使うと
/// ひんし になり全滅する。全滅の終局値は両方とも -1 なので一致は厳密 (乱数に依らない)。
/// 対照 (はねる) は 2 ターン生き残るので値が上がる。自滅 (`self_ko`) が MC の変化技の経路
/// (`team_apply_post_hit`) でも効くことを pin する。
test "おきみやげ MC/DP parity: 使用者が ひんし になり、MC と DP の値は一致する" {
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
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let tackle = mk_move("たいあたり", "ノーマル", @model.Physical, 80, accuracy=100)
  let target = [sspm_side("target", tackle, 80)]
  let mine = [sspm_side("memento", memento, 120)]
  let control = [sspm_side("control", splash, 120)]
  let dp = switching_game_winrate(mine, target, 2)
  let dp_control = switching_game_winrate(control, target, 2)
  let mc = team_rollout(mine, target, seeded_rng(20261216UL), turn_limit=2, epsilon=0.0)
  assert_true((dp - mc).abs() < 0.000000001)
  assert_true(dp_control - dp > 0.5)
}
