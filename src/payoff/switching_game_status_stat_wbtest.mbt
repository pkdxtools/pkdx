///|
/// 変化技の確定能力変化 (m025 の 16 技) の単体 DP 配線テスト。
///
/// - 相手への低下 / 上昇 (対象 1) と自分への変化 (対象 0) は、命中した全分岐で段階に入る。
///   相手が はねる (何もしない) なので、段階は技の効果だけで決まる。
/// - 段階は ±2 に飽和する (通常の所持者、`clamp_rank`)。おきみやげ の使用者は ひんし になる。
/// - いばる の混乱は マイペース の相手には付かないが、能力上昇は残る (`pure_confusion_move_blocked`)。
/// - 行動順は Lv50 の実数値 S × ランク補正で決まる (#289)。いとをはく の素早さ低下で次ターンの順が反転する。
/// - つぶらなひとみ の優先度 +1 は、素早さが下でも先に動く (move.priority)。
/// - わたほうし の草タイプ無効は `powder_move_blocked` (既存の判定) で、`switching_game_powder_wbtest.mbt` が見る。

///|
fn sss_splash() -> @model.Move {
  mk_move("はねる", "ノーマル", @model.Status, 0)
}

///|
fn sss_side(
  name : String,
  type1 : String,
  mvs : Array[@model.Move],
  spe : Int,
  ability? : String = "",
) -> Combatant {
  im_combatant({ ..im_pokemon(name, spe=spe), type1 }, mvs, ability~)
}

///|
/// Lv50 実数値 S を `real` に固定する (`actual_stats` の 6 番目が素早さ)。
fn sss_real(c : Combatant, real : Int) -> Combatant {
  { ..c, actual_stats: Some([200, 0, 0, 0, 0, real]) }
}

///|
fn sss_ranks_eq(a : Array[Int], b : Array[Int]) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for i = 0; i < a.length(); i = i + 1 {
    if a[i] != b[i] {
      return false
    }
  }
  true
}

///|
/// 1 ターン (自分は技 0、相手ははねる)。命中 100 なので分岐は命中の 1 本だけ。
fn sss_turn(me : Combatant, opp : Combatant, st : SwitchingGameState) -> Array[(Double, SwitchingGameState)] {
  attempt_turn_with_cache(st, UseMove(0), UseMove(0), [me], [opp], new_damage_cache())
}

///|
fn sss_mv(
  name : String,
  type_ : String,
  stat_effects : Array[@model.StatEffect],
  priority? : Int = 0,
  self_ko? : Bool = false,
) -> @model.Move {
  mk_move(
    name,
    type_,
    @model.Status,
    0,
    accuracy=100,
    priority~,
    stat_effects~,
    self_ko~,
  )
}

///|
/// 16 技の 1 ターン配線。`my` は自分の段階、`opp` は相手の段階 (5 能力: 攻撃 防御 特攻 特防 素早さ)。
/// 自分が速いので技は先に動き、相手のはねるは何も変えない。
test "変化技 16 技: 1 ターンで自分と相手の段階が期待どおりに入る (全分岐)" {
  let cases : Array[(String, @model.Move, Array[Int], Array[Int])] = [
    ("いとをはく", sss_mv("いとをはく", "むし", [@model.StatEffect::{ stat: 4, delta: -2, target: 1 }]), [0, 0, 0, 0, 0], [0, 0, 0, 0, -2]),
    ("わたほうし", sss_mv("わたほうし", "くさ", [@model.StatEffect::{ stat: 4, delta: -2, target: 1 }]), [0, 0, 0, 0, 0], [0, 0, 0, 0, -2]),
    ("いばる", sss_mv("いばる", "ノーマル", [@model.StatEffect::{ stat: 0, delta: 2, target: 1 }]), [0, 0, 0, 0, 0], [2, 0, 0, 0, 0]),
    ("おだてる", sss_mv("おだてる", "あく", [@model.StatEffect::{ stat: 2, delta: 1, target: 1 }]), [0, 0, 0, 0, 0], [0, 0, 1, 0, 0]),
    ("おきみやげ", sss_mv("おきみやげ", "あく", [@model.StatEffect::{ stat: 0, delta: -2, target: 1 }, @model.StatEffect::{ stat: 2, delta: -2, target: 1 }], self_ko=true), [0, 0, 0, 0, 0], [-2, 0, -2, 0, 0]),
    ("フェザーダンス", sss_mv("フェザーダンス", "ひこう", [@model.StatEffect::{ stat: 0, delta: -2, target: 1 }]), [0, 0, 0, 0, 0], [-2, 0, 0, 0, 0]),
    ("うそなき", sss_mv("うそなき", "ノーマル", [@model.StatEffect::{ stat: 3, delta: -2, target: 1 }]), [0, 0, 0, 0, 0], [0, 0, 0, -2, 0]),
    ("コスモパワー", sss_mv("コスモパワー", "エスパー", [@model.StatEffect::{ stat: 1, delta: 1, target: 0 }, @model.StatEffect::{ stat: 3, delta: 1, target: 0 }]), [0, 1, 0, 1, 0], [0, 0, 0, 0, 0]),
    ("ギアチェンジ", sss_mv("ギアチェンジ", "はがね", [@model.StatEffect::{ stat: 0, delta: 1, target: 0 }, @model.StatEffect::{ stat: 4, delta: 2, target: 0 }]), [1, 0, 0, 0, 2], [0, 0, 0, 0, 0]),
    ("かいでんぱ", sss_mv("かいでんぱ", "でんき", [@model.StatEffect::{ stat: 2, delta: -2, target: 1 }]), [0, 0, 0, 0, 0], [0, 0, -2, 0, 0]),
    ("つぶらなひとみ", sss_mv("つぶらなひとみ", "フェアリー", [@model.StatEffect::{ stat: 0, delta: -1, target: 1 }], priority=1), [0, 0, 0, 0, 0], [-1, 0, 0, 0, 0]),
    ("デコレーション", sss_mv("デコレーション", "フェアリー", [@model.StatEffect::{ stat: 0, delta: 2, target: 1 }, @model.StatEffect::{ stat: 2, delta: 2, target: 1 }]), [0, 0, 0, 0, 0], [2, 0, 2, 0, 0]),
    ("たてこもる", sss_mv("たてこもる", "ノーマル", [@model.StatEffect::{ stat: 1, delta: 2, target: 0 }]), [0, 2, 0, 0, 0], [0, 0, 0, 0, 0]),
    ("ハバネロエキス", sss_mv("ハバネロエキス", "くさ", [@model.StatEffect::{ stat: 1, delta: -2, target: 1 }, @model.StatEffect::{ stat: 0, delta: 2, target: 1 }]), [0, 0, 0, 0, 0], [2, -2, 0, 0, 0]),
    ("ドわすれ", sss_mv("ドわすれ", "エスパー", [@model.StatEffect::{ stat: 3, delta: 2, target: 0 }]), [0, 0, 0, 2, 0], [0, 0, 0, 0, 0]),
    ("とける", sss_mv("とける", "どく", [@model.StatEffect::{ stat: 1, delta: 2, target: 0 }]), [0, 2, 0, 0, 0], [0, 0, 0, 0, 0]),
  ]
  for c in cases {
    let (name, mv, want_my, want_opp) = c
    let me = sss_side("自分", "ノーマル", [mv], 120)
    let foe = sss_side("相手", "ノーマル", [sss_splash()], 80)
    let outs = sss_turn(me, foe, im_state(my_hps=[200, 200, 200], opp_hps=[200, 200, 200]))
    assert_true(outs.length() > 0)
    for (_, s) in outs {
      if !sss_ranks_eq(s.my_ranks, want_my) || !sss_ranks_eq(s.opp_ranks, want_opp) {
        fail(name + ": my=" + s.my_ranks.to_string() + " opp=" + s.opp_ranks.to_string())
      }
    }
  }
}

///|
/// おきみやげ の使用者はひんしになる (相手は能力が下がる)。
test "おきみやげ: 使用者がひんしになり、相手の攻撃と特攻が 2 段下がる" {
  let memento = sss_mv("おきみやげ", "あく", [@model.StatEffect::{ stat: 0, delta: -2, target: 1 }, @model.StatEffect::{ stat: 2, delta: -2, target: 1 }], self_ko=true)
  let me = sss_side("自分", "あく", [memento], 120)
  let foe = sss_side("相手", "ノーマル", [sss_splash()], 80)
  let outs = sss_turn(me, foe, im_state(my_hps=[200, 200, 200], opp_hps=[200, 200, 200]))
  assert_true(outs.length() > 0)
  for (_, s) in outs {
    @debug.assert_eq(s.my_hps[0], 0)
    @debug.assert_eq(s.opp_ranks[0], -2)
    @debug.assert_eq(s.opp_ranks[2], -2)
  }
}

///|
/// いとをはく: 相手の素早さが 2 段下がり、次ターンの行動順が反転する。
/// 1 ターン目は相手が先攻 (S 150 > 110)。いとをはく の命中で相手の S は 150 × 2/4 = 75 になり、
/// 2 ターン目は自分が先攻 (110 > 75) に反転する。
test "いとをはく: 次ターンの行動順が反転する (実数値 S × ランク補正)" {
  let string_shot = sss_mv("いとをはく", "むし", [@model.StatEffect::{ stat: 4, delta: -2, target: 1 }])
  let tackle = mk_move("たいあたり", "ノーマル", @model.Physical, 40)
  let me = sss_real(sss_side("自分", "ノーマル", [string_shot, tackle], 110), 110)
  let opp = sss_real(sss_side("相手", "ノーマル", [tackle], 100), 150)
  let zero = [0, 0, 0, 0, 0]
  @debug.assert_eq(effective_speed(combatant_speed(opp), -2), 75)
  let before = move_turn_sign(
    me, zero, tackle, false, false, 200,
    opp, zero, tackle, false, false, 200,
  )
  @debug.assert_eq(before, -1)
  let outs = attempt_turn_with_cache(
    im_state(my_hps=[200, 200, 200], opp_hps=[200, 200, 200]),
    UseMove(0),
    UseMove(0),
    [me],
    [opp],
    new_damage_cache(),
  )
  assert_true(outs.length() > 0)
  for (_, s1) in outs {
    @debug.assert_eq(s1.opp_ranks[4], -2)
    let after = move_turn_sign(
      me, s1.my_ranks, tackle, false, false, 200,
      opp, s1.opp_ranks, tackle, false, false, 200,
    )
    @debug.assert_eq(after, 1)
  }
}

///|
/// うそなき: 相手の特防が 2 段下がり、次ターンの特殊技の与ダメージが増える (DP の平均 HP で比べる)。
/// 2 ターン目の技は同じ特殊技。HP 1000 は KO の閾値を跨がない。
test "うそなき: 相手の特防 -2 で次ターンの特殊技の与ダメージが増える" {
  let fake_tears = sss_mv("うそなき", "ノーマル", [@model.StatEffect::{ stat: 3, delta: -2, target: 1 }])
  let flame = mk_move("かえんほうしゃ", "ほのお", @model.Special, 90, accuracy=100)
  let me = sss_side("自分", "ノーマル", [fake_tears, flame], 120)
  let foe = sss_side("相手", "ノーマル", [sss_splash()], 80)
  let st = im_state(my_hps=[1000, 1000, 1000], opp_hps=[1000, 1000, 1000])
  // うそなき を使った後の状態 (分岐ごとに重み p1)。その後の特殊技の平均残り HP を比べる。
  let mut with_drop = 0.0
  for (p1, s1) in attempt_turn_with_cache(st, UseMove(0), UseMove(0), [me], [foe], new_damage_cache()) {
    for (p2, s2) in attempt_turn_with_cache(s1, UseMove(1), UseMove(0), [me], [foe], new_damage_cache()) {
      with_drop = with_drop + p1 * p2 * s2.opp_hps[0].to_double()
    }
  }
  let mut without_drop = 0.0
  for (p2, s2) in attempt_turn_with_cache(st, UseMove(1), UseMove(0), [me], [foe], new_damage_cache()) {
    without_drop = without_drop + p2 * s2.opp_hps[0].to_double()
  }
  // 段階が入ると相手の残り HP が下がる (同じ技で与ダメージが増える)。
  assert_true(with_drop < without_drop - 1.0)
}

///|
/// いばる: 相手の攻撃は 2 段上がる。混乱は マイペース の相手には付かず、上昇は残る。
test "いばる: マイペースの相手は混乱しないが、攻撃は 2 段上がる" {
  let swagger = {
    ..sss_mv("いばる", "ノーマル", [@model.StatEffect::{ stat: 0, delta: 2, target: 1 }]),
    confusion_chance: 100,
  }
  let me = sss_side("自分", "ノーマル", [swagger], 120)
  let own_tempo = sss_side("相手", "ノーマル", [sss_splash()], 80, ability="マイペース")
  for (_, s) in sss_turn(me, own_tempo, im_state()) {
    @debug.assert_eq(s.opp_ranks[0], 2)
    @debug.assert_eq(s.opp_confusion, 0)
  }
  let plain = sss_side("相手", "ノーマル", [sss_splash()], 80)
  let outs = sss_turn(me, plain, im_state())
  assert_true(outs.length() > 0)
  for (_, s) in outs {
    @debug.assert_eq(s.opp_ranks[0], 2)
    assert_true(s.opp_confusion > 0)
  }
}

///|
/// つぶらなひとみ は優先度 +1。素早さが下でも相手の素早い たいあたり より先に動く。
test "つぶらなひとみ: 優先度 +1 で素早さが上の相手より先に動く" {
  let baby = sss_mv("つぶらなひとみ", "フェアリー", [@model.StatEffect::{ stat: 0, delta: -1, target: 1 }], priority=1)
  let tackle = mk_move("たいあたり", "ノーマル", @model.Physical, 40)
  let me = sss_side("自分", "フェアリー", [baby], 80)
  let opp = sss_side("相手", "ノーマル", [tackle], 120)
  let zero = [0, 0, 0, 0, 0]
  @debug.assert_eq(
    move_turn_sign(
      me, zero, baby, false, false, 200,
      opp, zero, tackle, false, false, 200,
    ),
    1,
  )
}
