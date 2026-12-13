///|
/// ダメージ技の相手への確定能力低下 (追加効果) の DP / MC parity。DP は
/// `with_post_hit_effects` → `opp_drop_secondary_gated`、MC は `team_apply_post_hit` →
/// `opp_drop_secondary_gated` を通り、同じ SSoT で落とすことを pin する。
///
/// fixture は 1v1 で技を単一に絞る (強制手)。2 ターン (`sdb_parity_*` と同じ posture)。
/// HP は 260 で KO 境界から離す (docs: pkdx-dp-mc-mean-damage-ko-gap)。

///|
fn dom_rock(stat_effects : Array[@model.StatEffect]) -> @model.Move {
  mk_move("がんせきふうじ", "いわ", @model.Physical, 60, accuracy=100, stat_effects~)
}

///|
fn dom_rock_drop() -> Array[@model.StatEffect] {
  [@model.StatEffect::{ stat: 4, delta: -1, target: 1 }]
}

///|
/// 素早さ 90 の攻撃役 (技は 1 つ)。`ability` で りんぷん 等の差を作る。
fn dom_rock_user(mv : @model.Move, ability? : String = "") -> Combatant {
  let p = mk_pokemon("RockUser", "いわ", "", 260, 130, 100, 60, 100, 90)
  pl_cmb(p, [mv], ability~)
}

///|
/// 素早さ 120 の相手 (技は たいあたり 1 つ)。`ability` で りんぷん 等を置く。
fn dom_target(ability? : String = "") -> Combatant {
  let p = mk_pokemon("Target", "ノーマル", "", 260, 100, 100, 60, 100, 120)
  pl_cmb(p, [mk_move("たいあたり", "ノーマル", @model.Physical, 80)], ability~)
}

///|
/// **Case 1 (素早さだけが変わる効果は 2 ターンの HP 比を動かさない)**: 素早さ 90 が がんせきふうじ、
/// 相手 120 が たいあたり。1 ターン目に相手の素早さが下がり 2 ターン目で自分が先攻になるが、
/// 誰も倒れないので HP 比の終局値は効果の有無で変わらない (行動順の反転そのものは
/// switching_game 側の `move_turn_sign` テストで直接見る)。DP と MC は一致する。
/// KO 境界の fixture は DP の平均ダメージと MC の乱数で食い違うので使わない。
test "parity: がんせきふうじの素早さ低下は KO の無い 2 ターンの DP / MC 値を動かさない" {
  let own = [dom_rock_user(dom_rock(dom_rock_drop()))]
  let own_plain = [dom_rock_user(dom_rock([]))]
  let opp = [dom_target()]
  let dp = switching_game_winrate(own, opp, 2)
  let dp_plain = switching_game_winrate(own_plain, opp, 2)
  assert_true((dp - dp_plain).abs() < 0.000000001)
  // MC は単一 rollout だと damage roll の抽選が 1 本で揺れるので、16 seed の平均で比べる。
  let mut sum = 0.0
  for seed in [
    81001UL, 81002UL, 81003UL, 81004UL, 81005UL, 81006UL, 81007UL, 81008UL,
    81009UL, 81010UL, 81011UL, 81012UL, 81013UL, 81014UL, 81015UL, 81016UL,
  ] {
    sum = sum + team_rollout(own, opp, seeded_rng(seed), turn_limit=2, epsilon=0.0)
  }
  let mc = sum / 16.0
  assert_true((dp - mc).abs() < 0.03)
}

///|
/// **Case 2 (りんぷん の相手は効果無しと同値)**: 追加効果は止まるので、りんぷん の相手に対する
/// がんせきふうじ は効果の無い がんせきふうじ と DP の値が完全に一致する。MC も一致。
test "parity: りんぷんの相手はがんせきふうじの素早さ低下を受けない (DP 同値)" {
  let own = [dom_rock_user(dom_rock(dom_rock_drop()))]
  let own_plain = [dom_rock_user(dom_rock([]))]
  let shield = [dom_target(ability="りんぷん")]
  let plain = [dom_target()]
  let dp = switching_game_winrate(own, shield, 2)
  let dp_plain = switching_game_winrate(own_plain, plain, 2)
  assert_true((dp - dp_plain).abs() < 0.000000001)
  let mc = team_rollout(own, shield, seeded_rng(81002UL), turn_limit=2, epsilon=0.0)
  let mc_plain = team_rollout(own_plain, plain, seeded_rng(81002UL), turn_limit=2, epsilon=0.0)
  assert_true((mc - mc_plain).abs() < 0.000000001)
}

///|
/// **Case 3 (ちからずく の使用者は素早さ低下を与えない)**: ちからずく は追加効果 (相手の
/// 素早さ低下) を先に剥がすので、相手が りんぷん でも普通でも結果は同じ。剥がれていなければ
/// 相手の りんぷん で止まる/止まらないの差が出るため、この一致が剥離の証拠になる (DP と MC の両方)。
/// 1.3 倍の威力は両方に乗る。
test "parity: ちからずくの使用者のがんせきふうじは相手の特性によらず素早さを下げない" {
  let own = [dom_rock_user(dom_rock(dom_rock_drop()), ability="ちからずく")]
  let plain = [dom_target()]
  let shield = [dom_target(ability="りんぷん")]
  let dp_plain = switching_game_winrate(own, plain, 2)
  let dp_shield = switching_game_winrate(own, shield, 2)
  assert_true((dp_plain - dp_shield).abs() < 0.000000001)
  let mc_plain = team_rollout(own, plain, seeded_rng(81003UL), turn_limit=2, epsilon=0.0)
  let mc_shield = team_rollout(own, shield, seeded_rng(81003UL), turn_limit=2, epsilon=0.0)
  assert_true((mc_plain - mc_shield).abs() < 0.000000001)
  assert_true((dp_plain - mc_plain).abs() < 0.03)
}
