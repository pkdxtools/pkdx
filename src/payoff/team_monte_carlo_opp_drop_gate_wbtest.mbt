///|
/// MC の `team_apply_post_hit` が、ダメージ技の相手への確定能力低下 (追加効果) を
/// `opp_drop_secondary_gated` と同じ規則で落とすことを直接 pin する白箱テスト。
/// 値の parity (DP / MC) では KO が無いと素早さ低下が値に出ないので、ランク配列を直接見る。

///|
/// 1 回の命中後処理を実行し、(相手のランク, 自分のランク) を返す。`hp_lost` は相手の減少量。
fn mdg_post(
  mv : @model.Move,
  atk_ability : String,
  def_ability : String,
  hp_lost : Int,
) -> (Array[Int], Array[Int]) {
  let attacker_hps = [200]
  let defender_hps = [200]
  let attacker_ranks = [0, 0, 0, 0, 0]
  let defender_ranks = [0, 0, 0, 0, 0]
  team_apply_post_hit(
    attacker_hps,
    0,
    attacker_ranks,
    [false],
    [@model.None],
    [-1],
    [crash_mon("Atk", [mv], 200, ability=atk_ability)],
    defender_hps,
    0,
    defender_ranks,
    [false],
    [crash_mon("Def", [im_tackle()], 200, ability=def_ability)],
    [false],
    [@model.Weather::None],
    [0],
    [@model.Field::None],
    [0],
    mv,
    60,
    hp_lost=hp_lost,
  )
  (defender_ranks, attacker_ranks)
}

///|
fn mdg_rock(stat_effects : Array[@model.StatEffect]) -> @model.Move {
  mk_move("がんせきふうじ", "いわ", @model.Physical, 60, accuracy=100, stat_effects~)
}

///|
fn mdg_speed_drop() -> Array[@model.StatEffect] {
  [@model.StatEffect::{ stat: 4, delta: -1, target: 1 }]
}

///|
/// 陽性対照: 普通の相手・HP が減った命中では、相手の素早さは -1 になる。
test "MC opp drop gate: 普通の相手の命中で相手の素早さが 1 段下がる (陽性対照)" {
  let (def, _) = mdg_post(mdg_rock(mdg_speed_drop()), "", "", 60)
  @debug.assert_eq(def[4], -1)
}

///|
/// HP を減らさなかった命中 (hp_lost = 0) では追加効果は付かない。
test "MC opp drop gate: HP を減らさない命中では相手の素早さは下がらない" {
  let (def, _) = mdg_post(mdg_rock(mdg_speed_drop()), "", "", 0)
  @debug.assert_eq(def[4], 0)
}

///|
/// 攻撃側の ちからずく は追加効果 (相手への確定低下) を剥がす。
test "MC opp drop gate: ちからずくの使用者は相手の素早さを下げない" {
  let (def, _) = mdg_post(mdg_rock(mdg_speed_drop()), "ちからずく", "", 60)
  @debug.assert_eq(def[4], 0)
}

///|
/// 受け手の りんぷん は追加効果を止める。
test "MC opp drop gate: りんぷんの相手は素早さを下げない" {
  let (def, _) = mdg_post(mdg_rock(mdg_speed_drop()), "", "りんぷん", 60)
  @debug.assert_eq(def[4], 0)
}

///|
/// かたやぶり は受け手の りんぷん を見ないので、低下が付く。
test "MC opp drop gate: かたやぶりはりんぷんを無視して素早さを下げる" {
  let (def, _) = mdg_post(mdg_rock(mdg_speed_drop()), "かたやぶり", "りんぷん", 60)
  @debug.assert_eq(def[4], -1)
}

///|
/// 変化技 (power = 0) の相手ダウンは りんぷん で止まらない (既存挙動の番人)。
test "MC opp drop gate: 変化技の相手ダウンはりんぷんで止まらない" {
  let scary = mk_move("こわいかお", "ノーマル", @model.Status, 0, stat_effects=[
    @model.StatEffect::{ stat: 4, delta: -2, target: 1 },
  ])
  let (def, _) = mdg_post(scary, "", "りんぷん", 0)
  @debug.assert_eq(def[4], -2)
}

///|
/// 自分への確定変化 (アームハンマー、対象 0) は ちからずく でも残る。
test "MC opp drop gate: ちからずくの使用者のアームハンマーは自分の素早さを下げる" {
  let hammer = mk_move("アームハンマー", "かくとう", @model.Physical, 100, accuracy=100, stat_effects=[
    @model.StatEffect::{ stat: 4, delta: -1, target: 0 },
  ])
  let (_, atk) = mdg_post(hammer, "ちからずく", "りんぷん", 60)
  @debug.assert_eq(atk[4], -1)
}
