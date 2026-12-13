///|
/// ダメージ技の確定能力変化 (`stat_effects`) の単体 DP 配線テスト。
///
/// - 相手への低下 (対象 1) は追加効果: 命中・相手生存・HP 減少ありのときだけ付く。
///   ちからずく の使用者と りんぷん の受け手 (かたやぶりで見ない) では付かない。
/// - 自分への変化 (対象 0) は追加効果ではない: ちからずく でも残る。
/// - 変化技 (power = 0) の りんぷん は止めない (既存挙動の番人)。
///
/// 行動順は Lv50 の実数値 S × ランク補正で決まる (#289。種族値では決めない)。
/// Case 2 は種族値と実数値を逆向きに置いて、その規則を縛る: 自分は種族値が速いが実数値 S は 110、
/// 相手は種族値が遅いが実数値 S は 150。1 ターン目は相手が先攻。がんせきふうじ の命中で相手の
/// S は 1 段下がり 150 × 2/3 = 100 になるので、2 ターン目は自分が先攻 (+1) に反転する。

///|
fn dod_rock_tomb(accuracy? : Int = 100) -> @model.Move {
  mk_move("がんせきふうじ", "いわ", @model.Physical, 60, accuracy~, stat_effects=[
    @model.StatEffect::{ stat: 4, delta: -1, target: 1 },
  ])
}

///|
fn dod_tackle() -> @model.Move {
  mk_move("たいあたり", "ノーマル", @model.Physical, 40)
}

///|
fn dod_mon(name : String, spe : Int, type1? : String = "ノーマル") -> @model.Pokemon {
  let p = im_pokemon(name, hp=200, atk=100, def_=100, spe~)
  { ..p, type1: type1 }
}

///|
/// 自分 (素早さ 90)。`moves` の 0 番を使う。
fn dod_me(moves : Array[@model.Move], ability? : String = "") -> Combatant {
  im_combatant(dod_mon("自分", 90), moves, ability~)
}

///|
/// 相手 (素早さ 120)。
fn dod_opp(
  moves : Array[@model.Move],
  ability? : String = "",
  type1? : String = "ノーマル",
  hp_scale? : Int = 200,
) -> Combatant {
  let p = dod_mon("相手", 120, type1~)
  im_combatant({ ..p, hp: hp_scale }, moves, ability~)
}

///|
fn dod_state(opp_hp : Int) -> SwitchingGameState {
  im_state(my_hps=[200, 200, 200], opp_hps=[opp_hp, 200, 200])
}

///|
/// 1 ターン分の遷移。自分は `my_action`、相手は `opp_action` (両方とも技 0 番)。
fn dod_step(
  state : SwitchingGameState,
  me : Combatant,
  opp : Combatant,
) -> Array[(Double, SwitchingGameState)] {
  let filler = im_combatant(dod_mon("控え", 100), [dod_tackle()])
  transition_with_cache(
    state,
    ActionKind::UseMove(0),
    ActionKind::UseMove(0),
    [me, filler, filler],
    [opp, filler, filler],
    new_damage_cache(),
  )
}

///|
/// **Case 1 (がんせきふうじ 命中)**: 全分岐で相手の素早さが 1 段下がる (100%)。
/// 自分の攻撃側のランクは変わらない。
test "がんせきふうじ: 命中で相手の素早さが 1 段下がる (全分岐)" {
  let me = dod_me([dod_rock_tomb(), dod_tackle()])
  let opp = dod_opp([dod_tackle()])
  let outs = dod_step(dod_state(200), me, opp)
  assert_true(outs.length() > 0)
  for (_, s) in outs {
    @debug.assert_eq(s.opp_ranks[4], -1)
    @debug.assert_eq(s.my_ranks[4], 0)
  }
}

///|
/// 実数値 S を `real`、種族値の素早さを `base` にする。行動順は実数値 S で決まる (#289)。
/// 種族値を実数値と逆向きに置くと、種族値で判定するエンジンは符号が逆になる (感度ガード)。
fn dod_real_spe(c : Combatant, real : Int, base : Int) -> Combatant {
  {
    ..c,
    pokemon: { ..c.pokemon, spe: base },
    actual_stats: Some([200, 0, 0, 0, 0, real]),
  }
}

///|
/// **Case 2 (行動順の反転・Lv50 実数値)**: 種族値では自分が速く、実数値 S では相手が速い組。
/// 1 ターン目は相手が先攻 (S 150 > 110)。がんせきふうじ の命中で相手の S は 1 段下がり
/// `effective_speed(150, -1) = 100` になり、2 ターン目は自分が先攻 (110 > 100) に反転する。
test "がんせきふうじ: 次ターンの行動順が反転する (実数値 S × ランク補正、種族値では逆)" {
  let rock = dod_rock_tomb()
  let tackle = dod_tackle()
  let me = dod_real_spe(dod_me([rock, tackle]), 110, 150)
  let opp = dod_real_spe(dod_opp([tackle]), 150, 100)
  let zero = [0, 0, 0, 0, 0]
  // 実数値 S × ランク補正 (`effective_speed`) を直接確認する。
  @debug.assert_eq(effective_speed(combatant_speed(opp), -1), 100)
  let before = move_turn_sign(
    me, zero, tackle, false, false, 200,
    opp, zero, tackle, false, false, 200,
  )
  @debug.assert_eq(before, -1)
  let outs = dod_step(dod_state(200), me, opp)
  let (_, s1) = outs[0]
  @debug.assert_eq(s1.opp_ranks[4], -1)
  let after = move_turn_sign(
    me, s1.my_ranks, tackle, false, false, 200,
    opp, s1.opp_ranks, tackle, false, false, 200,
  )
  @debug.assert_eq(after, 1)
}

///|
/// **Case 3 (りんぷん の相手)**: 追加効果の低下は止まる。
test "りんぷん: 相手のがんせきふうじの素早さ低下を止める (全分岐)" {
  let me = dod_me([dod_rock_tomb(), dod_tackle()])
  let opp = dod_opp([dod_tackle()], ability="りんぷん")
  for (_, s) in dod_step(dod_state(200), me, opp) {
    @debug.assert_eq(s.opp_ranks[4], 0)
  }
}

///|
/// **Case 4 (ちからずく の使用者)**: 追加効果を失うので相手の素早さは下がらない。
/// 同じ技の 1.3 倍の判定は `sheer_force_boost_applies` で pin する (damage 層)。
test "ちからずく: 使用者のがんせきふうじは相手の素早さを下げない (全分岐)" {
  let me = dod_me([dod_rock_tomb(), dod_tackle()], ability="ちからずく")
  let opp = dod_opp([dod_tackle()])
  for (_, s) in dod_step(dod_state(200), me, opp) {
    @debug.assert_eq(s.opp_ranks[4], 0)
  }
}

///|
/// **Case 5 (既存の遮断は従来どおり)**: クリアボディ の相手は低下を受けない。
test "クリアボディ: 相手のがんせきふうじの素早さ低下を止める (全分岐)" {
  let me = dod_me([dod_rock_tomb(), dod_tackle()])
  let opp = dod_opp([dod_tackle()], ability="クリアボディ")
  for (_, s) in dod_step(dod_state(200), me, opp) {
    @debug.assert_eq(s.opp_ranks[4], 0)
  }
}

///|
/// **Case 6 (かたやぶり は りんぷん を見ない)**: 技の解決で受け手の特性を外すので低下が付く。
test "かたやぶり: 相手のりんぷんを無視してがんせきふうじの素早さ低下が付く" {
  let me = dod_me([dod_rock_tomb(), dod_tackle()], ability="かたやぶり")
  let opp = dod_opp([dod_tackle()], ability="りんぷん")
  for (_, s) in dod_step(dod_state(200), me, opp) {
    @debug.assert_eq(s.opp_ranks[4], -1)
  }
}

///|
/// **Case 7 (タイプ無効)**: エレキネット (でんき) は じめん の相手に当たらないので低下しない。
test "タイプ無効: じめんの相手にはエレキネットの素早さ低下が付かない" {
  let elec = mk_move("エレキネット", "でんき", @model.Special, 55, accuracy=100, stat_effects=[
    @model.StatEffect::{ stat: 4, delta: -1, target: 1 },
  ])
  let me = dod_me([elec, dod_tackle()])
  let opp = dod_opp([dod_tackle()], type1="じめん")
  for (_, s) in dod_step(dod_state(200), me, opp) {
    @debug.assert_eq(s.opp_ranks[4], 0)
  }
}

///|
/// **Case 8 (相手が倒れる命中)**: 倒れた相手には低下が付かない (生存ゲート)。
test "相手が倒れる命中: がんせきふうじの素早さ低下は付かない" {
  let me = dod_me([dod_rock_tomb(), dod_tackle()])
  let opp = dod_opp([dod_tackle()])
  let mut fainted = 0
  for (_, s) in dod_step(dod_state(1), me, opp) {
    if s.opp_hps[0] <= 0 {
      fainted = fainted + 1
      @debug.assert_eq(s.opp_ranks[4], 0)
    }
  }
  assert_true(fainted > 0)
}

///|
/// **Case 9 (変化技は りんぷん で止まらない)**: こわいかお (相手 A/Spe -2、変化技) は
/// 追加効果ではないので、りんぷん の相手にも下がる。既存挙動の番人。
test "りんぷん: 変化技の相手ダウン (power=0) は止まらない" {
  let scary = mk_move("こわいかお", "ノーマル", @model.Status, 0, stat_effects=[
    @model.StatEffect::{ stat: 4, delta: -2, target: 1 },
  ])
  let me = dod_me([scary, dod_tackle()])
  let opp = dod_opp([dod_tackle()], ability="りんぷん")
  for (_, s) in dod_step(dod_state(200), me, opp) {
    @debug.assert_eq(s.opp_ranks[4], -2)
  }
}

///|
/// **Case 10 (自分への低下は追加効果ではない)**: アームハンマー (自分 Spe -1) は
/// ちからずく でも残る。相手のりんぷんとも無関係。
test "ちからずく: 使用者のアームハンマーは自分の素早さを 1 段下げる (全分岐)" {
  let hammer = mk_move("アームハンマー", "かくとう", @model.Physical, 100, accuracy=90, stat_effects=[
    @model.StatEffect::{ stat: 4, delta: -1, target: 0 },
  ])
  let me = dod_me([hammer, dod_tackle()], ability="ちからずく")
  let opp = dod_opp([dod_tackle()], ability="りんぷん")
  for (_, s) in dod_step(dod_state(200), me, opp) {
    @debug.assert_eq(s.my_ranks[4], -1)
  }
}

///|
/// **Case 11 (自分への上昇・複数段)**: ニトロチャージ (自分 Spe +1) と
/// ばかぢから (自分 Atk -1, Def -1) を同じ経路で pin する。
test "自分への確定変化: ニトロチャージは素早さ +1、ばかぢからは攻撃・防御 -1" {
  let nitro = mk_move("ニトロチャージ", "ほのお", @model.Physical, 50, stat_effects=[
    @model.StatEffect::{ stat: 4, delta: 1, target: 0 },
  ])
  let superpower = mk_move("ばかぢから", "かくとう", @model.Physical, 120, stat_effects=[
    @model.StatEffect::{ stat: 0, delta: -1, target: 0 },
    @model.StatEffect::{ stat: 1, delta: -1, target: 0 },
  ])
  let opp = dod_opp([dod_tackle()])
  for (_, s) in dod_step(dod_state(200), dod_me([nitro, dod_tackle()]), opp) {
    @debug.assert_eq(s.my_ranks[4], 1)
  }
  for (_, s) in dod_step(dod_state(200), dod_me([superpower, dod_tackle()]), opp) {
    @debug.assert_eq(s.my_ranks[0], -1)
    @debug.assert_eq(s.my_ranks[1], -1)
  }
}

///|
/// **Case 12 (no-op)**: 対象 1 の無い技 (たいあたり) は相手ランクを変えない。
test "no-op: 能力変化の無いダメージ技は相手ランクを変えない" {
  let me = dod_me([dod_tackle(), dod_tackle()])
  let opp = dod_opp([dod_tackle()])
  for (_, s) in dod_step(dod_state(200), me, opp) {
    for i in 0..<5 {
      @debug.assert_eq(s.opp_ranks[i], 0)
      @debug.assert_eq(s.my_ranks[i], 0)
    }
  }
}
