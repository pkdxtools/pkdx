///|
/// 本文に百分率がある能力変化 (確率つき能力変化、`chance_stat_spec`) の HP 減少ゲートと、
/// 免疫・ちからずく・りんぷん・クリアボディの扱いを、MC の命中後処理 (`team_apply_post_hit`) と
/// DP (`transition_with_cache` の 1 ターン) で揃えて pin する白箱テスト。
///
/// 規則 (DP `maybe_apply_chance_stat_fanout` の SSoT): ダメージ技は、この命中で HP が 1 でも減った
/// ときだけ抽選する。HP 減少は ばけのかわ の chip を含む (`opp_drop_secondary_gated` と同じ量)。
/// MC の抽選は乱数 seed 0..<n の決定的な列で数える。

///|
/// シャドーボール (20%: 相手の特防 -1) か げんしのちから (10%: 自分の全能力 +1) を、
/// MC の命中後処理に 1 回ずつ通す。戻り値は (相手の特防が下がった試行数, 自分の攻撃が上がった試行数)。
/// `dmg` は この命中の実ダメージ (ばけのかわ の chip のみなら 0)、`hp_lost` は相手の HP 減少量。
fn mcg_count(
  mv : @model.Move,
  atk_ability : String,
  def_ability : String,
  dmg : Int,
  hp_lost : Int,
  immune : Bool,
  n : Int,
) -> (Int, Int) {
  let mut low = 0
  let mut high = 0
  let mut s = 1UL
  for _i = 0; _i < n; _i = _i + 1 {
    let atk_ranks = [0, 0, 0, 0, 0]
    let def_ranks = [0, 0, 0, 0, 0]
    team_apply_post_hit(
      [200],
      0,
      atk_ranks,
      [false],
      [@model.None],
      [-1],
      [crash_mon("Atk", [mv], 200, ability=atk_ability)],
      [200],
      0,
      def_ranks,
      [false],
      [crash_mon("Def", [im_tackle()], 200, ability=def_ability)],
      [false],
      [@model.Weather::None],
      [0],
      [@model.Field::None],
      [0],
      mv,
      dmg,
      immune=immune,
      hp_lost=hp_lost,
      extra_live=1,
      rng=Some(seeded_rng(s)),
    )
    if def_ranks[3] < 0 {
      low = low + 1
    }
    if atk_ranks[0] > 0 {
      high = high + 1
    }
    s = s + 1UL
  }
  (low, high)
}

///|
fn mcg_ball() -> @model.Move {
  mk_move("シャドーボール", "ゴースト", @model.Special, 80)
}

///|
fn mcg_ancient() -> @model.Move {
  mk_move("げんしのちから", "いわ", @model.Special, 60)
}

///|
/// 陽性対照: 普通の相手・HP が減った命中では、シャドーボールの特防低下が抽選で起きる。
test "chance stat gate MC: 普通の相手の命中では相手の特防が下がる (陽性対照)" {
  let (low, _) = mcg_count(mcg_ball(), "", "", 60, 60, false, 60)
  assert_true(low > 0)
}

///|
/// HP を減らさない命中 (hp_lost = 0) では、確率つき低下は抽選もされず付かない。DP は同じ入力で
/// `maybe_apply_chance_stat_fanout` の `lost <= 0` で no-op。MC はこのゲートが無く、抽選で下げていた。
test "chance stat gate MC: HP を減らさない命中では相手の特防は下がらない" {
  let (low, _) = mcg_count(mcg_ball(), "", "", 0, 0, false, 60)
  assert_eq(low, 0)
}

///|
/// 同じゲートは自分への確率上昇 (げんしのちから、対象 0) にも掛かる。DP は `lost <= 0` で上昇も付けない。
test "chance stat gate MC: HP を減らさない命中では自分の攻撃も上がらない (自分への確率上昇)" {
  let (_, high) = mcg_count(mcg_ancient(), "", "", 0, 0, false, 60)
  assert_eq(high, 0)
}

///|
/// 自分への確率上昇の陽性対照: HP が減った命中では上がる。
test "chance stat gate MC: HP が減った命中では自分の攻撃が上がる (陽性対照)" {
  let (_, high) = mcg_count(mcg_ancient(), "", "", 60, 60, false, 60)
  assert_true(high > 0)
}

///|
/// 免疫 (タイプ無効) の命中は `team_apply_post_hit` の immune 早期 return で、確率低下は付かない (既存の番人)。
test "chance stat gate MC: 免疫の命中では相手の特防は下がらない" {
  let (low, _) = mcg_count(mcg_ball(), "", "", 0, 0, true, 60)
  assert_eq(low, 0)
}

///|
/// ちからずくの使用者は追加効果を失うので、確率低下は付かない。
test "chance stat gate MC: ちからずくの使用者は相手の特防を下げない" {
  let (low, _) = mcg_count(mcg_ball(), "ちからずく", "", 60, 60, false, 60)
  assert_eq(low, 0)
}

///|
/// りんぷんの相手は追加効果を止めるので、確率低下は付かない。
test "chance stat gate MC: りんぷんの相手は特防を下げない" {
  let (low, _) = mcg_count(mcg_ball(), "", "りんぷん", 60, 60, false, 60)
  assert_eq(low, 0)
}

///|
/// かたやぶりは相手の りんぷん を見ないので、確率低下が付く。
test "chance stat gate MC: かたやぶりはりんぷんを無視して特防を下げる" {
  let (low, _) = mcg_count(mcg_ball(), "かたやぶり", "りんぷん", 60, 60, false, 60)
  assert_true(low > 0)
}

///|
/// クリアボディの相手は能力低下を受けないので、確率低下は付かない。
test "chance stat gate MC: クリアボディの相手は特防を下げない" {
  let (low, _) = mcg_count(mcg_ball(), "", "クリアボディ", 60, 60, false, 60)
  assert_eq(low, 0)
}

///|
/// ばけのかわ の剥がし (chip のみ、この技の実ダメージは 0、HP は chip 分だけ減る) でも、
/// HP が減った命中なので確率低下は抽選される。DP はこの量を `actual_dmg` で渡すように直す。
test "chance stat gate MC: ばけのかわの chip だけの命中でも確率低下は抽選される" {
  let (low, _) = mcg_count(mcg_ball(), "", "", 0, 16, false, 60)
  assert_true(low > 0)
}

///|
/// DP の 1 ターン解決。`シャドーボール` (20%: 相手の特防 -1) を 1v1 で当てたときに、
/// 相手の特防が -1 になる確率質量を返す。
fn mcg_dp_spd_mass(opp : Combatant, opp_busted : Bool, atk_ability : String) -> Double {
  let mv = sgd_move("シャドーボール", power=80, category=@model.Special, type_="ゴースト")
  let attacker = { ..sgd_attacker(mv), ability: atk_ability }
  let state = sgd_state(30000, 30000, opp_busted=opp_busted)
  // 確率つき能力変化の枝は `extra_live != 0` のときだけ作られる (入力のフラグ)。テストでは立てる。
  let cache = new_damage_cache()
  cache.extra_live = 1
  let leaves = transition_with_cache(
    state,
    UseMove(0),
    UseMove(0),
    [attacker],
    [opp],
    cache,
  )
  let mut mass = 0.0
  for leaf in leaves {
    let (p, s) = leaf
    if s.opp_ranks[3] == -1 {
      mass = mass + p
    }
  }
  mass
}

///|
/// DP 陽性対照: 剥がれ済み (busted) のミミッキュには、フルダメージが入り確率 0.2 で特防が下がる。
test "chance stat gate DP: 剥がれ済みのばけのかわには確率低下が 0.2 で付く (陽性対照)" {
  let mimikyu = sgd_mimikyu(ability="ばけのかわ")
  let mass = mcg_dp_spd_mass(mimikyu, true, "")
  assert_true((mass - 0.2).abs() < 1.0e-12)
}

///|
/// DP の chip 命中: intact のばけのかわは最初の被弾を chip (最大 HP/8) だけで受け、
/// この命中では技のダメージは 0。HP は減っているので、確率低下は 0.2 で付く (MC と同じ)。
test "chance stat gate DP: ばけのかわの chip だけの命中でも確率低下が 0.2 で付く" {
  let mimikyu = sgd_mimikyu(ability="ばけのかわ")
  let mass = mcg_dp_spd_mass(mimikyu, false, "")
  assert_true((mass - 0.2).abs() < 1.0e-12)
}

///|
/// DP の免疫: ゴーストの技はノーマルに無効。確率低下は付かない (既存の番人)。
test "chance stat gate DP: タイプ無効の相手には確率低下が付かない" {
  let base = sgd_mimikyu(ability="")
  let normal = { ..base, pokemon: { ..base.pokemon, type1: "ノーマル", type2: "" } }
  let mass = mcg_dp_spd_mass(normal, false, "")
  assert_true(mass.abs() < 1.0e-12)
}

///|
/// DP のちからずく: 攻撃側の追加効果は剥がれるので確率低下は付かない (既存の番人)。
test "chance stat gate DP: ちからずくの使用者は確率低下が付かない" {
  let mimikyu = sgd_mimikyu(ability="")
  let mass = mcg_dp_spd_mass(mimikyu, true, "ちからずく")
  assert_true(mass.abs() < 1.0e-12)
}

///|
/// DP のりんぷん: 受け手の りんぷん は追加効果を止める (既存の番人)。
test "chance stat gate DP: りんぷんの相手には確率低下が付かない" {
  let mimikyu = sgd_mimikyu(ability="りんぷん")
  let mass = mcg_dp_spd_mass(mimikyu, true, "")
  assert_true(mass.abs() < 1.0e-12)
}

///|
/// DP の守り: 相手が先に まもる を使うと、後から来た シャドーボール は守りに防がれ、HP も減らず、
/// 確率低下の抽選にも入らない。陽性対照として、同じ速さで まもる を使わない相手には 0.2 で付く。
/// 守りは相手が先に動くように、相手の素早さを上げる (ここでは 300 > 攻撃側 200)。
test "chance stat gate DP: 相手のまもるで防がれた命中では確率低下が付かない" {
  let protect = sgd_move("まもる", power=0, category=@model.Status, type_="ノーマル")
  let prot_mon = sgd_mimikyu(ability="", spe=300, mv=protect)
  let plain = sgd_mimikyu(ability="", spe=300)
  assert_true((mcg_dp_spd_mass(plain, true, "") - 0.2).abs() < 1.0e-12)
  assert_true(mcg_dp_spd_mass(prot_mon, true, "").abs() < 1.0e-12)
}
