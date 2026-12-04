// Seeded ChaCha8 RNG + ε-greedy move selection helpers

///|
/// Default ε for ε-greedy rollout move selection. Rationale: 10% keeps the
/// expected-damage greedy signal dominant while giving status / non-damaging
/// moves non-zero sampling weight, so MC winrates reflect their presence
/// rather than collapsing to best-damaging-only behaviour. Overridable per
/// call for sensitivity analysis.
pub let default_rollout_epsilon : Double = 0.1

///|
/// Convert a `UInt64` seed into a 32-byte seed for `Rand::chacha8`. The
/// value is packed into the first 8 bytes (little-endian) with the remaining
/// 24 bytes zero-padded. `Rand::chacha8` aborts unless the seed is exactly
/// 32 bytes (MoonBit core specification).
pub fn seed_to_bytes(seed : UInt64) -> Bytes {
  Bytes::makei(32, fn(i) {
    if i < 8 {
      ((seed >> (i * 8)) & 0xFFUL).to_byte()
    } else {
      b'\x00'
    }
  })
}

///|
/// Create a seeded ChaCha8 RNG from a `UInt64` seed.
pub fn seeded_rng(seed : UInt64) -> @random.Rand {
  @random.Rand::chacha8(seed=seed_to_bytes(seed))
}

///|
/// Pick the index of the damage move (`power > 0`) with the highest average
/// damage against `dfn`, scoring with the given attacker/defender rank
/// vectors. Returns `None` if `atk` has no damaging moves.
///
/// This is the greedy baseline used by `rollout_pick_move` — callers should
/// prefer `rollout_pick_move` to get ε-greedy semantics. Ranks default to
/// zero when the optional args are omitted to keep the old single-shot
/// signature usable from tests / diagnostics.
pub fn pick_best_move(
  atk : Combatant,
  dfn : Combatant,
  atk_ranks? : Array[Int] = [0, 0, 0, 0, 0],
  def_ranks? : Array[Int] = [0, 0, 0, 0, 0],
  weather? : @model.Weather = @model.Weather::None,
  field? : @model.Field = @model.Field::None,
  atk_protean_locked? : String = "",
  def_protean_locked? : String = "",
  def_disguise_intact? : Bool = false,
  atk_hp? : Int = 0,
  atk_max_hp? : Int = 0,
  atk_flash_fire? : Bool = false,
  def_reflect? : Int = 0,
  def_light? : Int = 0,
  def_aurora? : Int = 0,
  def_hp? : Int = -1,
  hp_live? : Int = 0,
  extra_live? : Int = 0,
) -> Int? {
  // Stage 7 (Protean / Libero MC parity): greedy 選択も `best_expected_damage` /
  // `team_perform_attack` と同じ Protean override を見る。ロック中の Protean 個体は
  // ロックタイプ技だけが STAB を保つので、ロックタイプ技を選ぶ greedy が
  // 実ダメージと一致する。メガ後は書き戻した種族を渡すので is_mega=false 固定で
  // `effective_combatant` を再利用 (SSoT)。"" のときは override 無しで bit-exact。
  let atk_eff = effective_combatant(
    atk,
    false,
    protean_locked=atk_protean_locked,
  )
  let dfn_eff = effective_combatant(
    dfn,
    false,
    protean_locked=def_protean_locked,
  )
  let atk_consumed = atk_protean_locked != ""
  let mut best_idx = -1
  let mut best_avg = 0.0
  for i in 0..<atk.moves.length() {
    let mv = atk.moves[i]
    if mv.power <= 0 {
      continue
    }
    // Psychic Terrain priority block (DP/MC parity): grounded defender 下で
    // 実効優先度 >0 は no-effect になるので greedy 選択から除外する。判定は
    // `mc_psychic_priority_blocked` (team_monte_carlo.mbt) と同 semantics を
    // インライン化 (cross-file 依存を避けるため、ここでは `@damage.is_grounded`
    // を直接呼ぶ)。atk_hp 省略時ははやてのつばさが乗らない。
    if effective_priority(atk.ability, mv, atk_hp, atk_max_hp) > 0 {
      match field {
        @model.Field::Psychic =>
          if @damage.is_grounded(
              type1=dfn.pokemon.type1,
              type2=dfn.pokemon.type2,
              ability=defender_ability_for_move(atk.ability, dfn.ability),
              item=dfn.item,
            ) {
            continue
          }
        _ => ()
      }
    }
    let ar = match mv.category {
      @model.Physical => atk_ranks[0]
      @model.Special => atk_ranks[2]
      @model.Status => 0
    }
    let dr = match mv.category {
      @model.Physical => def_ranks[1]
      @model.Special => def_ranks[3]
      @model.Status => 0
    }
    let atk_for_calc = attacker_for_flash_fire(atk_eff, mv, weather, atk_flash_fire)
    let hit_wall = screen_wall(
      def_reflect, def_light, def_aurora, mv.category, atk.ability, mv.name,
    )
    let mv_calc = if hp_live == 0 && extra_live == 0 {
      mv
    } else {
      payoff_scaled_move(mv, atk_for_calc, dfn_eff, atk_hp, def_hp, hp_live, extra_live)
    }
    let r = @damage.calc_damage(
      build_input_with_ranks(
        atk_for_calc,
        dfn_eff,
        mv_calc,
        ar,
        dr,
        weather~,
        field~,
        protean_consumed=atk_consumed,
        wall=hit_wall,
      ),
    )
    // ばけのかわ (Disguise) greedy コヒーレンス: defender が intact な ばけのかわ
    // 持ちのとき、move 選択が見る期待ダメージも「初段ブロック + chip」済みの reduced
    // 値にする。`best_expected_damage` (stay/switch スコアリング) と `team_perform_-
    // attack` (実ダメージ) は既に reduced を見ているので、ここだけ素の avg_damage を
    // 使うと「実際は無効化される高威力単発技」を選び、多段技より過小評価になって
    // DP / MC parity が崩れる (Protean の前例と同種)。変換は DP と同じ
    // `disguise_reduced_mean` を variant 加重平均 (= avg_damage 相当) で適用する。
    // greedy は burn を模さないので atk_burn=false 固定。immune (`r.is_immune`) は
    // 従来どおり 0。
    let avg = if def_disguise_intact && !r.is_immune {
      let chip = r.defender_hp / 8
      let mut acc = 0.0
      for vi = 0; vi < r.variants.length(); vi = vi + 1 {
        let v = r.variants[vi]
        let mean = disguise_reduced_mean(v, mv.category, false, chip)
        acc = acc + v.probability * mean.to_double()
      }
      acc
    } else {
      avg_damage(r)
    }
    if avg > best_avg {
      best_avg = avg
      best_idx = i
    }
  }
  if best_idx >= 0 {
    Some(best_idx)
  } else {
    None
  }
}

///|
/// ε-greedy move selection for a rollout turn. With probability `epsilon`
/// returns a uniform random move from the attacker's full moveset (including
/// status / non-damaging moves); otherwise returns the greedy
/// max-expected-damage move under the given ranks. Returns `None` only when
/// `atk` has no moves at all — status-only movesets still return a random
/// move, not `None`.
pub fn rollout_pick_move(
  atk : Combatant,
  dfn : Combatant,
  rng : @random.Rand,
  epsilon : Double,
  atk_ranks? : Array[Int] = [0, 0, 0, 0, 0],
  def_ranks? : Array[Int] = [0, 0, 0, 0, 0],
  weather? : @model.Weather = @model.Weather::None,
  field? : @model.Field = @model.Field::None,
) -> Int? {
  let n = atk.moves.length()
  if n == 0 {
    return None
  }
  // Uniform-over-[0,1) draw built from a single int sample — `@random.Rand`
  // does not expose `double()`, and this keeps determinism tight.
  let draw = rng.int(limit=1000000).to_double() / 1000000.0
  if draw < epsilon {
    return Some(rng.int(limit=n))
  }
  match pick_best_move(atk, dfn, atk_ranks~, def_ranks~, weather~, field~) {
    Some(idx) => Some(idx)
    None =>
      // Fallback: no damaging moves, but status moves exist — pick a random
      // status move so non-damaging rollouts still advance.
      Some(rng.int(limit=n))
  }
}
