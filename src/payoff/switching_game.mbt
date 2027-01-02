///|
/// Phase 13 SwitchingGame: turn-limited extensive-form 2-player zero-sum
/// game that models Pokemon switching, stat-rank-affecting setup moves, and
/// priority-aware action order. Each turn both players simultaneously choose
/// an action (use a move or switch), transitions advance the state by one
/// turn, and the value is computed recursively from terminal HP via Nash
/// equilibria of the induced per-turn payoff matrix.
///
/// ## αβ-pruning readiness
///
/// The state representation is intentionally αβ-friendly: it is immutable
/// (`derive(Eq, Hash)`), all side-effects of a turn are captured in the
/// returned next-state, and `value` is a pure recursion over the state-action
/// tree with `solve_zero_sum` as the per-node aggregator. Adding αβ bounds
/// (minimax with bound propagation) amounts to threading `alpha` / `beta`
/// arguments through `value`, walking rows / columns with an ordering
/// heuristic (e.g. by negated expected payoff), and pruning when the running
/// upper/lower bounds cross. No state-structure changes are required — the
/// existing `SwitchingGameState` + per-state Nash solve is the structure αβ
/// expects.

///|
/// Immutable state of a `SwitchingGame`: which Pokemon is active on each
/// side, HPs for all Pokemon, stat ranks of the current actives (clamped to
/// `[-2, +2]` per the payoff-layer convention; holders listed in
/// `ability_tracks_full_stages` use `[-6, +6]`, see `clamp_rank_for`; reset on
/// switch), and turn
/// counter. Used as a `HashMap` key for the memoized `value` recursion.
///
/// `my_ranks` / `opp_ranks` have length 7: `[A, B, C, D, S, Acc, Eva]` (see
/// `move_meta.mbt` for the index convention). They track only the currently-
/// active Pokemon; a `Switch` action resets them to `[0, 0, 0, 0, 0, 0, 0]`.
pub(all) struct SwitchingGameState {
  my_active : Int
  opp_active : Int
  my_hps : Array[Int]
  opp_hps : Array[Int]
  my_ranks : Array[Int]
  opp_ranks : Array[Int]
  // 各サイドで mega をすでに 1 回消費したか。Mega は各サイド 1 回までの制約。
  my_mega_used : Bool
  opp_mega_used : Bool
  // team 各スロットが mega 済みか。switch 後に戻ってきたスロットの mega 状態を
  // 維持するために slot ごとに保存する。長さは team サイズ。
  my_megaed : Array[Bool]
  opp_megaed : Array[Bool]
  // Slot-scoped status condition for each team member. Length = team size.
  // Persists across switches (conditions don't heal on switch-out); counter
  // semantics per StatusCondition variant docs (BadPoison resets on switch,
  // Sleep persists).
  my_status : Array[@model.StatusCondition]
  opp_status : Array[@model.StatusCondition]
  // Volatile "must recharge this turn" flag per team slot. Separate from
  // StatusCondition so major conditions (burn / paralysis / sleep) can
  // coexist with a recharge turn. Set by recharge moves (Hyper Beam etc.)
  // on the turn after the hit lands; consumed when the slot's next `UseMove`
  // is attempted and cleared to `false` at the end of the same turn.
  // Reset on switch (fresh entrant never starts recharging).
  my_must_recharge : Array[Bool]
  opp_must_recharge : Array[Bool]
  // 急所の揮発ブースト (きあいだめ = 2)。スロット単位で、交代で出ていく側は 0 に戻す
  // (volatile)。0 のときは急所ランクに寄与しない。`PKDX_NO_CRIT=1` では書かない。
  // 長さ 0 は未追跡 (テスト fixture)。読みは境界チェックして 0 とみなす。
  my_crit_boost : Array[Int]
  opp_crit_boost : Array[Int]
  // P5 (#97): per-slot held-item consumption flag. Set to `true` once the
  // slot's held item triggers (resist berry weakness reduction, きあいのタスキ
  // KO survival, フィラのみ HP heal, しろいハーブ negative-stage reset — see
  // `held_item_stat_reset.mbt`). Persists across switches — a consumed
  // berry doesn't reappear when the holder switches back in. Length = team
  // size; aligns with my_megaed / my_status indexing.
  my_item_consumed : Array[Bool]
  opp_item_consumed : Array[Bool]
  // 移された持ち物は消費フラグと組で今の持ち物を決める。名簿を書き換えないので DP の鍵に含める。
  my_item_override : Array[String?]
  opp_item_override : Array[String?]
  // ばけのかわ (Disguise, ミミッキュ専用) の per-slot 消費フラグ。false =
  // 未消費 (intact)、true = 剥がれ済み (busted)。最初のダメージ技被弾で
  // `apply_damage_variants_fanout` が true を立てる。**1 戦闘 1 回のみ — Switch
  // arm ではリセットしない** (switch-out で "" に戻る protean_locked と対照的
  // に、交代しても回復しない本家仕様)。`my_item_consumed` と同じ「交代を跨いで
  // 持続する slot-scoped フラグ」パターン。長さ = チーム数。
  my_disguise_busted : Array[Bool]
  opp_disguise_busted : Array[Bool]
  // Per-slot bitmask of moves used so far (bit `i` = move index `i` was used
  // at least once). Persists across switches — とっておき (Last Resort) needs
  // every other move to have been used before it becomes legal, and that
  // memory survives switch-out.
  // Convention: length 0 = "not tracked" (test fixtures default; alive_actions
  // skips the Last Resort filter). Length = team size = "tracked" (production
  // initial state). Mixed length is treated as untracked for safety.
  my_moves_used : Array[Int]
  opp_moves_used : Array[Int]
  // Stage 2 (healing-moves plan): infrastructure fields for upcoming healing /
  // weather / leech-seed / wish semantics. Stage 2 only adds these fields and
  // wires their propagation through every state helper / clone path; the
  // read/write logic that consumes them lands in stages 3–11. Default values
  // are no-op: `Weather::None` / `0` turns left / no slot seeded / `-1` wish
  // pending. Existing 943+ tests must observe identical behaviour with these
  // defaults — verified by stage 2's "behaviour unchanged" gate.
  // - weather: current battlefield weather. Read by WeatherDependent healing
  //   and post-hit weather-setting moves in later stages.
  // - weather_turns_left: remaining turns of `weather` (5 base, stone-extended
  //   not modeled in this PR). When 0 the next EOT clears to `None`.
  // - my_leech_seeded / opp_leech_seeded: per-slot seeded flag. Persists slot-
  //   scoped (Switch clears the switched-out slot's flag in stage 8).
  // - my_wish_turns / opp_wish_turns: pending Wish counter for the side's
  //   single active battle slot. pkdx's payoff layer models single battle —
  //   exactly one active slot per side — so the Wish state collapses to one
  //   scalar per side. This is observationally equivalent to a per-active-
  //   slot `Array[Int]` of length 1; we use `Int` directly to keep the state
  //   `derive(Hash)`-friendly and the struct lean. If pkdx ever extends to
  //   double battle, this becomes `Array[Int]` indexed by battle position.
  //   Sentinel values:
  //     `-1` = idle (no pending wish)
  //      `0` = fires on the next EOT (atomic tick-and-fire; see `apply_eot`)
  //     `>0` = ticks down by 1 each EOT
  //   Receiver semantics (mainline Gen5+): the heal lands on whoever is in
  //   the side's active battle slot at fire time — that is, the replacement
  //   if the original Wisher switched out. The "Wish, then switch to receive
  //   on the replacement" pattern is captured by `state.my_active` /
  //   `state.opp_active` being read at fire time inside `apply_eot`.
  //   Non-stacking: a fresh Wish overwrites a pending one (Gen5+ rule that
  //   only one Wish can be queued per side at any time). See `with_post_hit_
  //   effects`'s `Wish` arm and `model/move.mbt :: HealingEffect :: Wish`.
  //   Timing (set value = 2): used on turn T → counter = 2 at end of T's
  //   action phase → EOT(T) ticks 2→1 → EOT(T+1) ticks 1→0 and fires. So
  //   Wish set on turn T heals at EOT(T+1) — "at the end of the next turn"
  //   per Bulbapedia's Gen5+ wording. Two EOTs elapse between set and fire.
  weather : @model.Weather
  weather_turns_left : Int
  my_leech_seeded : Array[Bool]
  opp_leech_seeded : Array[Bool]
  // per-slot Protean/Libero ロックタイプ。""=未発動、型名=ロック中。
  // switch-out と mega でリセット（後段）。
  my_protean_locked : Array[String]
  opp_protean_locked : Array[String]
  my_wish_turns : Int
  opp_wish_turns : Int
  // Stage D (field semantics): mirror weather / weather_turns_left for terrain.
  // Stage D only adds these fields, threads them through state helpers, and
  // pins their inclusion in derive(Hash) so the DP cache cannot collide two
  // distinct states that differ only on terrain. The Move.field_set consumption,
  // EOT counter tick, Grassy heal, Misty status block, Psychic priority block,
  // and damage multipliers all land in stages E–G. Default no-op values:
  // Field::None / 0 turns left.
  // - field: current battlefield terrain. Read by damage / heal / status /
  //   priority arms in later stages.
  // - field_turns_left: remaining turns of `field` (5 base, terrain-extender
  //   not modeled in this PR). When 0 the next EOT clears to `None`.
  field : @model.Field
  field_turns_left : Int
  // もらいび状態 (champout `50e7233` `BTR_STATE_SYN_121_02`: ほのお技の威力 1.5 倍)。
  // slot ごと。炎技を吸収したとき true。交代で出ていく slot は false に戻す
  // (Showdown の volatile。champout は継続ターン数を書かない)。メガでは消さない。
  // 長さ 0 は未追跡 (false と同じ)。
  my_flash_fire : Array[Bool]
  opp_flash_fire : Array[Bool]
  // ひるみ (Champions wazainfo_syn.json の「N% chance of making the target flinch」) のターン内
  // フラグ。先攻の技が命中して相手が生存し、ひるみ抽選に当たると相手側を true にする。後攻の
  // 試行はこのフラグを行動時点で読み、true なら行動しない (`flinched_outcomes`)。ターン末
  // (`attempt_turn_with_cache` の出口) で必ず false に戻すので、ひるみは持ち越さない。
  // ターン外の状態では常に false (DP のキャッシュ鍵もこの前提で同一になる)。
  my_flinched : Bool
  opp_flinched : Bool
  // こんらん (揮発。major status とは独立)。0 = こんらんしていない。
  // 値は行動前のカウンタ (Showdown `random(2, 6)` と同じ 2..5)。行動時に 1 減らし、
  // 0 になったら自傷抽選をせず解除する。交代で 0。控えには持たない (場のアクティブだけ)。
  my_confusion : Int
  opp_confusion : Int
  // メロメロ (揮発。major status ともこんらんとも独立)。0 = していない。1 = している。
  // ターン数は無い。付与した側が場にいるあいだ、行動前に 50% で技を出せない。
  // 交代 (付与された側も付与した側も) で 0。控えには持たない。シングルの付与元は相手。
  my_attract : Int
  opp_attract : Int
  // バインド (揮発。major status とも独立)。0 = していない。
  // 値は残りのターン終了ダメージ回数 (付与時 4 か 5)。EOT で 1 減らし、0 で解除。
  // 交代 (付与された側も付与した側も) で 0。控えには持たない。シングルの付与元は相手。
  my_bind : Int
  opp_bind : Int
  // こだわりスカーフの技固定。-1 は未固定。スカーフ以外は -1 のまま。
  // 交代するか持ち物を失うと -1。詳細は choice_item.mbt。
  my_choice : Int
  opp_choice : Int
  // 2ターン技の溜め。-1 は溜めていない。0 以上は次に撃つ技 index。
  // 姿隠しの種類は技名から引く。詳細は two_turn.mbt。
  my_two_turn : Int
  opp_two_turn : Int
  // まもる系の連続カウンタ。0 は次が初回 (確率 1)。詳細は protect.mbt。
  // フィールド初期値は無い。完全リテラルは 0 を書き、`{ ..state }` はコピーする。
  my_stall : Int
  opp_stall : Int
  // このターンに成功した守りの種類。0 は無し。ターン末で 0 に戻す。
  my_protect : Int
  opp_protect : Int
  // 壁の残りターン。0 は無し。交代しても残る。詳細は screen.mbt。
  // フィールド初期値は 0。完全リテラルは 0 を書き、`{ ..state }` はコピーする。
  my_reflect : Int
  opp_reflect : Int
  my_light : Int
  opp_light : Int
  my_aurora : Int
  opp_aurora : Int
  // 設置技のサイド状態。交代しても残る。0 は無し。詳細は hazard.mbt。
  // ステルスロック / ねばねばネットは 0 か 1。まきびしは 0..3。どくびしは 0..2。
  // フィールド初期値は 0。完全リテラルは 0 を書き、`{ ..state }` はコピーする。
  my_stealth : Int
  opp_stealth : Int
  my_spikes : Int
  opp_spikes : Int
  my_toxic : Int
  opp_toxic : Int
  my_web : Int
  opp_web : Int
  // ほろびのうたの残カウント。0 は付いていない。場のアクティブだけ。
  // 交代した側は 0。詳細は perish.mbt。ダメージ計算には使わない。
  my_perish : Int
  opp_perish : Int
  my_sub : Int
  opp_sub : Int
  // ねこだまし (WAZAINFO_SYN_252) の「登場後の最初の技」ゲート。
  // `None` は未指定 (select の既定)。失敗もひるみも掛けず、交代しても None のまま。
  // バトル開始のリードで撃たせるときは呼び出し側が Some(true) を渡す。
  // 詳細は fake_out.mbt。
  my_fresh : Bool?
  opp_fresh : Bool?
  turn : Int
  // トレースでコピーした特性。"" はその slot が素の特性のまま。
  // 長さ 0 は未追跡（旧 fixture）。書き込みも、コピーしたいかくも no-op。
  // 交代で出ていく slot と、そのターンにメガ進化した slot は "" に戻す。
  my_traced : Array[String]
  opp_traced : Array[String]
  // 0 のときものまねハーブの前後比較をしない。しろいハーブの既存呼び出しは残す。
  // 探索の開始で roster から一度だけ立て、完全リテラルは同じ値を渡す。
  stat_herb_live : Int
} derive(Debug, Eq, Hash)

///|
pub extend SwitchingGameState with Debug::{to_repr}

///|
pub extend SwitchingGameState with Eq::{not_equal, equal}

///|
pub extend SwitchingGameState with Hash::{hash, hash_combine}

///|
/// Fresh `None`-filled status array sized for a team. Used at game entry
/// and in test construction.
pub fn zero_status(team_size : Int) -> Array[@model.StatusCondition] {
  Array::make(team_size, @model.None)
}

///|
/// Default value for the per-side Wish pending counter. `-1` encodes "no
/// pending wish" so we can keep `wish_turns : Int` (scalar) and stay
/// derive(Hash)-friendly. Values:
///   -1 = idle (no Wish pending)
///    0 = fires on the next EOT
///   >0 = ticks down
/// `_team_size` is unused (kept for API symmetry with `zero_status`; the
/// underscore prefix silences the MoonBit unused-parameter warning).
pub fn no_wish_pending(_team_size : Int) -> Int {
  -1
}

///|
/// In-place: set bit `mv_idx` on `masks[slot]`. Length-0 masks (untracked
/// fixtures) and out-of-range slots are no-ops; production state always has
/// `length == team size`.
fn mark_move_used_inplace(masks : Array[Int], slot : Int, mv_idx : Int) -> Unit {
  if slot < 0 || slot >= masks.length() {
    return
  }
  if mv_idx < 0 {
    return
  }
  masks[slot] = masks[slot] | (1 << mv_idx)
}

///|
/// Return a fresh `masks` copy with bit `mv_idx` set on slot `slot`. Used
/// when a state must be passed by value (e.g. into `resolve_moves`) without
/// mutating the caller's array.
fn mark_move_used(masks : Array[Int], slot : Int, mv_idx : Int) -> Array[Int] {
  let out = masks.copy()
  mark_move_used_inplace(out, slot, mv_idx)
  out
}

///|
/// Check whether `mv_idx` is the `とっておき` (Last Resort) slot on this team
/// member and whether it is currently barred. Last Resort is barred until
/// every OTHER move on this slot has been used at least once during the
/// battle (used-state persists across switches in mainline rules).
///
/// `moves_used` is the slot-level bitmask. Length 0 (untracked) is treated
/// as "not barred" — keeps legacy test fixtures, which never construct
/// Last-Resort movesets, working without per-fixture updates.
fn last_resort_barred(
  moves : Array[@model.Move],
  mv_idx : Int,
  moves_used_for_slot : Int,
) -> Bool {
  if mv_idx < 0 || mv_idx >= moves.length() {
    return false
  }
  if moves[mv_idx].name != "とっておき" {
    return false
  }
  // 1 技だけ覚えている (= とっておき のみ) は条件を満たしようがないので
  // mainline でもそのまま発動する。
  if moves.length() <= 1 {
    return false
  }
  for j in 0..<moves.length() {
    if j == mv_idx {
      continue
    }
    if ((moves_used_for_slot >> j) & 1) == 0 {
      return true
    }
  }
  false
}

///|
/// Per-side outcome of an action attempt (Task 5). Paralyze / sleep / move
/// accuracy can cause the side's declared action to fail or the sleep counter
/// to tick without an act. The `post_status` field carries the active slot's
/// status after this attempt resolves (pre-EOT-tick), so the caller can
/// thread it into the resulting next-state.
///
/// `miss` is `true` only for the accuracy-miss branch (a move that was used and
/// missed). Sleep / paralysis skips and recharge leave it `false`, because only
/// a missed move reaches Showdown's `MoveFail` (the crash of 崩れ技 and the
/// recoil of てっていこうせん).
pub(all) struct SideAttempt {
  prob : Double
  acts : Bool
  action : ActionKind
  post_status : @model.StatusCondition
  miss : Bool
} derive(Debug)

///|
pub extend SideAttempt with Debug::{to_repr}

///|
/// A single-turn action: use a move from the active Pokemon's moveset, or
/// switch to another (alive, non-active) Pokemon on the same team.
pub(all) enum ActionKind {
  UseMove(Int)
  Switch(Int)
  // `Mega(mi)`: mega evolve the current active and use move index `mi` this
  // turn. Legal only when the active's `mega_form` is `Some(_)` and this
  // side's `*_mega_used` flag is still false. Mega flips the side's flag and
  // marks `*_megaed[active] = true` so the post-mega stats/type/ability persist
  // across later switches.
  Mega(Int)
  // `SelfSwitch(mi, bench)`: use move `mi`, and if it hits, switch to `bench`.
  // Legal only when that move is とんぼがえり / ボルトチェンジ / クイックターン /
  // すてゼリフ / バトンタッチ, and a living bench exists. とんぼがえり系と
  // バトンタッチは交代できるときだけ。すてゼリフはバインド中でも出す。
  // With no bench the same move stays `UseMove`.
  SelfSwitch(Int, Int)
  // Mega-evolve and use the move, then switch to `bench` if it hits.
  MegaSelfSwitch(Int, Int)
} derive(Debug, Eq)

///|
pub extend ActionKind with Debug::{to_repr}

///|
pub extend ActionKind with Eq::{not_equal, equal}

///|
/// Live progress events emitted from the SwitchingGame DP and the screened
/// pipeline. Sinks may format these to stderr (`--progress=stderr`) or to
/// JSON Lines (`--progress=json`); the default sink is a no-op.
///
/// - `PhaseStart(name, total)` — Phase A/B/C boundary; `total` is the unit
///   count for the phase (cells for A/C, 1 for B).
/// - `PhaseProgress(name, current, total)` — increment marker within a phase.
/// - `PhaseEnd(name)` — phase completion.
/// - `CellStart(team_indices, opp_indices, row, col, phase)` — entering a
///   selection cell of the team-payoff matrix. `row` / `col` are the indices
///   in the original `combinations_with_lead(n, k)` enumeration
///   (0..size_a × 0..size_b), so a visualiser can paint a fixed grid (e.g.
///   60×60 for 6-vs-6 single) regardless of whether the screened pipeline
///   has dropped some cells. `phase` carries the originating phase name
///   ("screening" / "dp-refine" / "dp-full") so a visualiser can colour the
///   cell without consulting the surrounding `PhaseStart` / `PhaseEnd`
///   brackets — under parallel fan-out, child shards write to the parent's
///   inherited stderr, and the kernel pipe does not guarantee ordering
///   between a child's last `CellDone` and the parent's next `PhaseStart`,
///   so phase has to travel with the event.
/// - `CellDone(team_indices, opp_indices, row, col, phase)` — paired
///   completion event for `CellStart`. Emitted when the per-cell compute
///   finishes; carries the same `phase` string as its matching `CellStart`.
/// - `DpNode(visited, hits, depth, rows, cols, outcomes, classification)` —
///   DP recursion checkpoint (emitted from `value()` every
///   `ValueStats::log_every` cache misses). `visited` is the running miss
///   count, `hits` the running cache-hit count, `depth` the recursion depth
///   of the sample node, `rows × cols` the per-turn action matrix at that
///   node, `outcomes` the stochastic edges walked from it, and
///   `classification` one of `"saddle"` / `"nash"` / `"pruned"` (β-cutoff) /
///   `"alpha_pruned"` (α-cutoff at node level when `upper ≤ alpha + eps`).
pub(all) enum ProgressEvent {
  PhaseStart(String, Int)
  PhaseProgress(String, Int, Int)
  PhaseEnd(String)
  CellStart(Array[Int], Array[Int], Int, Int, String)
  CellDone(Array[Int], Array[Int], Int, Int, String)
  DpNode(Int, Int, Int, Int, Int, Int, String)
} derive(Debug)

///|
pub extend ProgressEvent with Debug::{to_repr}

///|
/// Observability hooks for memoization: callers can inspect hit/miss counts
/// without relying on wall-clock timing. Used by tests and by CLI diagnostics
/// to verify that larger `turn_limit` values stay cache-bound.
///
/// The `progress` closure receives DP-node checkpoints when `log_every > 0`.
/// `last_logged` tracks the miss count at the previous emission so the gating
/// stays O(1) per visit.
pub(all) struct ValueStats {
  mut hits : Int
  mut misses : Int
  mut cached_states : Int
  mut last_logged : Int
  log_every : Int
  progress : (ProgressEvent) -> Unit
}

///|
fn noop_progress(_event : ProgressEvent) -> Unit {
  ()
}

///|
pub fn new_stats() -> ValueStats {
  {
    hits: 0,
    misses: 0,
    cached_states: 0,
    last_logged: 0,
    log_every: 0,
    progress: noop_progress,
  }
}

///|
/// Build a `ValueStats` that emits `DpNode` events through `progress` every
/// `log_every` cache misses. `log_every <= 0` disables emission and returns a
/// value identical to `new_stats()` (the supplied `progress` closure is
/// discarded in favour of `noop_progress`), so disabled-progress callers stay
/// observationally equivalent to the legacy `new_stats()` path.
pub fn new_stats_with_progress(
  progress : (ProgressEvent) -> Unit,
  log_every : Int,
) -> ValueStats {
  if log_every <= 0 {
    return new_stats()
  }
  { hits: 0, misses: 0, cached_states: 0, last_logged: 0, log_every, progress }
}

///|
/// Fresh zero-rank vector for a newly switched-in Pokemon.
fn zero_ranks() -> Array[Int] {
  zero_ranks7()
}

///|
/// Is this side allowed to declare a `Mega` action right now?
/// `mega_used = false` (side has not spent its one mega), the active is alive,
/// and the active has a `mega_form` attached. The mega-stone item name is not
/// part of the gate — the presence of `mega_form = Some(_)` is the single
/// source of truth (mega-stone validation happens upstream in cache / CLI).
fn can_mega(
  active : Int,
  hps : Array[Int],
  team : Array[Combatant],
  mega_used : Bool,
) -> Bool {
  if mega_used {
    return false
  }
  if hps[active] <= 0 {
    return false
  }
  match team[active].mega_form {
    None => false
    Some(_) => true
  }
}

///|
/// Is at least one Pokemon on this side still alive?
fn any_alive(hps : Array[Int]) -> Bool {
  for hp in hps {
    if hp > 0 {
      return true
    }
  }
  false
}

///|
/// Average HP ratio across a team: `Σ max(hp_i, 0)/max_hp_i / N`, in [0, 1].
fn hp_ratio(hps : Array[Int], team : Array[Combatant]) -> Double {
  let n = hps.length()
  if n == 0 {
    return 0.0
  }
  let mut total = 0.0
  for i in 0..<n {
    let max_hp = combatant_max_hp(team[i])
    if max_hp > 0 {
      let cur = if hps[i] > 0 { hps[i] } else { 0 }
      total += cur.to_double() / max_hp.to_double()
    }
  }
  total / n.to_double()
}

///|
/// Terminal value of `state`:
/// - `Some(-1.0)` if all `my_hps` are 0 (my team wiped)
/// - `Some(+1.0)` if all `opp_hps` are 0 (opp team wiped)
/// - `Some((my_ratio - opp_ratio) / 2)` if both still alive but
///   `turn >= turn_limit`; clamped to [-1, +1]
/// - `None` otherwise (non-terminal)
pub fn terminal_value(
  state : SwitchingGameState,
  my_team : Array[Combatant],
  opp_team : Array[Combatant],
  turn_limit : Int,
) -> Double? {
  let my_alive = any_alive(state.my_hps)
  let opp_alive = any_alive(state.opp_hps)
  if !my_alive {
    return Some(-1.0)
  }
  if !opp_alive {
    return Some(1.0)
  }
  if state.turn >= turn_limit {
    let my_r = hp_ratio(state.my_hps, my_team)
    let opp_r = hp_ratio(state.opp_hps, opp_team)
    let delta = (my_r - opp_r) / 2.0
    let clamped = if delta > 1.0 {
      1.0
    } else if delta < -1.0 {
      -1.0
    } else {
      delta
    }
    return Some(clamped)
  }
  None
}

///|
/// Build a shallow combatant view with mega-form stats / type / ability applied
/// when `is_mega` is true and the original has a `mega_form`. HP is intentionally
/// preserved from the base Pokemon (mega does not change max or current HP).
/// Items and move list stay untouched.
///
/// Precedence (適用順):
///   1. mega form 解決 — `is_mega && mega_form` のとき type/ability/stats を override
///   2. tera 中 (`c.tera_type != ""`) は Protean override 無効 — テラスタルが
///      タイプを支配し、後段の Tera 処理 (engine の `tera_type` 経路) に委ねる
///   3. Protean lock を最後に適用 — `protean_locked != "" && tera_type == ""` の
///      とき返す Pokemon を `type1=protean_locked, type2=""` に上書きする
///      (へんげんじざい / リベロ は使用者を変化技タイプの単タイプにする)
///
/// override を最後に適用することで mega 解決結果にも一律でかぶせられる。mega と
/// Protean は同ターン両立しない (mega が Protean をリセットする) が、順序非依存に
/// するため override を末尾に置く。
fn effective_combatant(
  c : Combatant,
  is_mega : Bool,
  protean_locked? : String = "",
) -> Combatant {
  let base_or_mega : Combatant = match (is_mega, c.mega_form) {
    (true, Some(m)) => {
      let base = c.pokemon
      let effective_pokemon : @model.Pokemon = {
        global_no: base.global_no,
        name_ja: m.name_ja,
        name_en: base.name_en,
        type1: m.type1,
        type2: m.type2,
        hp: base.hp,
        atk: m.atk,
        def_: m.def_,
        spa: m.spa,
        spd: m.spd,
        spe: m.spe,
        bst: base.hp + m.atk + m.def_ + m.spa + m.spd + m.spe,
        ability1: m.ability,
        ability2: "",
        dream_ability: "",
        weight: base.weight,
        forms: [],
      }
      // mega 後は base が変化するため、pre-mega `actual_stats` はそのまま
      // 使えない。`stat_points` + `nature` が残っていれば post-mega base から
      // 実数値を再計算する。残っていないときは A〜D を engine 既定投資に落とし、
      // H と S だけ `mega_carried_stats` が pre-mega から引き継ぐ。
      let post_mega_actual_stats = match
        recompute_actual_stats_for_mega(effective_pokemon, c) {
        Some(arr) => Some(arr)
        None => mega_carried_stats(effective_pokemon, c)
      }
      {
        pokemon: effective_pokemon,
        moves: c.moves,
        ability: m.ability,
        item: c.item,
        tera_type: c.tera_type,
        stat_system: c.stat_system,
        mega_form: c.mega_form,
        nature: c.nature,
        stat_points: c.stat_points,
        actual_stats: post_mega_actual_stats,
        ivs: c.ivs,
        // 表示名がメガ名に変わる前の性別を残す (メガニャオニクスは名前だけでは決まらない)。
        gender: resolve_gender(c),
      }
    }
    _ => c
  }
  // Protean lock: tera 中は型固定なので override しない (テラスが支配)。
  if protean_locked != "" && base_or_mega.tera_type == "" {
    let p = base_or_mega.pokemon
    let locked_pokemon : @model.Pokemon = {
      ..p,
      type1: protean_locked,
      type2: "",
    }
    { ..base_or_mega, pokemon: locked_pokemon }
  } else {
    base_or_mega
  }
}

///|
/// Recompute `actual_stats` for the post-mega Pokemon using the combatant's
/// `stat_points` and `nature`. Returns `None` when either input is missing
/// (the caller keeps only the HP and Speed via `mega_carried_stats`, so the
/// engine falls back to its default investment for the other post-mega stats).
///
/// HP is not changed by mega evolution, so HP is the pre-mega
/// `combatant_max_hp` (pre-mega `actual_stats` H when present, otherwise the
/// engine's defender default). Other stats are always recomputed from the
/// post-mega base to stay in sync with the post-mega form.
///
/// Standard format: `pre.ivs` が与えられていればユーザ指定の IV 配列を
/// そのまま流し込み、欠損時のみ 31 揃い (完璧個体) を仮定する。0 Atk
/// 特殊アタッカーや 0 Spe トリル等で IV を敢えて下げた構築は、ここで IV を
/// 引き継がないと post-mega の A / Spe が「勝手に 31 基準」へ流されて
/// しまうため、pre-mega `actual_stats` で守った user spread が壊れる。
/// Champions format は IV 廃止なので `ivs` フィールドは読み飛ばす。
fn recompute_actual_stats_for_mega(
  post_mega : @model.Pokemon,
  pre : Combatant,
) -> Array[Int]? {
  let sp = match pre.stat_points {
    Some(p) if p.length() == 6 => p
    _ => return None
  }
  let nature = match pre.nature {
    Some(n) => n
    None => return None
  }
  let model = combatant_stat_model(pre)
  let bases : FixedArray[Int] = [
    post_mega.hp,
    post_mega.atk,
    post_mega.def_,
    post_mega.spa,
    post_mega.spd,
    post_mega.spe,
  ]
  let stat_indices : FixedArray[@model.StatIndex] = [
    HP,
    Atk,
    Def,
    SpA,
    SpD,
    Spe,
  ]
  let out : Array[Int] = Array::make(6, 0)
  // HP: mega は HP を変えない。pre-mega のダメージ計算と HP プールが使う
  // 最大 HP をそのまま引き継ぐ。
  out[0] = combatant_max_hp(pre)
  for i in 1..<6 {
    let (num, den) = @model.nature_mult_int(nature, stat_indices[i])
    out[i] = model.calc_other(i, bases[i], sp[i], num, den)
  }
  Some(out)
}

///|
/// `stat_points` か `nature` が無く再計算できないメガ後の `actual_stats`。
/// H は pre-mega の `actual_stats` の H、S は pre-mega の S をメガの種族値へ
/// 移した数 (`mega_speed_from_actual`)。A〜D は 0 (engine の override なし =
/// 既定投資)。H も S も無ければ `None` (既定 HP は種族値から同じ数になり、
/// S は `combatant_speed` がメガの種族値と残った `stat_points` / `nature`
/// から計算する)。
fn mega_carried_stats(
  post_mega : @model.Pokemon,
  pre : Combatant,
) -> Array[Int]? {
  let (h, s) = match pre.actual_stats {
    Some(a) => {
      let h = if a.length() > 0 && a[0] > 0 { a[0] } else { 0 }
      let s = if a.length() > 5 && a[5] > 0 {
        mega_speed_from_actual(pre, a[5], post_mega.spe)
      } else {
        0
      }
      (h, s)
    }
    None => (0, 0)
  }
  if h > 0 || s > 0 {
    Some([h, 0, 0, 0, 0, s])
  } else {
    None
  }
}

///|
/// pre-mega の S 実数値を、同じ振りのままメガの種族値へ移す。振り (SP / IV・EV)
/// は性格補正の前に種族値へ足されるので、補正を外した数に種族値の差を足して
/// 補正を掛け直す。性格が無いときは S と種族値で決める: 無補正で届く範囲
/// (無振り〜最大振り) なら無補正、上なら 1.1、下なら 0.9。範囲が重なる S は
/// 無補正として扱う。
fn mega_speed_from_actual(
  pre : Combatant,
  pre_s : Int,
  mega_base : Int,
) -> Int {
  let base = pre.pokemon.spe
  let (num, den) = match pre.nature {
    Some(_) => speed_nature_mult(pre)
    None => {
      let max_pt = combatant_stat_model(pre).limits().max_per_stat
      if pre_s > speed_stat(pre, base, max_pt, 1, 1) {
        (11, 10)
      } else if pre_s < speed_stat(pre, base, 0, 1, 1) {
        (9, 10)
      } else {
        (1, 1)
      }
    }
  }
  let raw = (pre_s * den + num - 1) / num
  let s = (raw + mega_base - base) * num / den
  if s > 0 {
    s
  } else {
    0
  }
}

///|
/// Apply burn to a pre-burn mean damage. Single source of truth for burn
/// semantics so L1-only and L2-backed paths cannot drift: both reduce the
/// 16-roll table to a mean first (`s / 16`), then this helper halves the
/// mean when the attacker is burned and the move is Physical. Special /
/// Status moves are unaffected.
fn apply_burn_to_mean(
  mean : Int,
  category : @model.MoveCategory,
  atk_burn : Bool,
) -> Int {
  if atk_burn {
    match category {
      @model.Physical => mean / 2
      _ => mean
    }
  } else {
    mean
  }
}

///|
/// Convert engine `r.variants[]` to per-variant `DamageOutcome` records
/// with burn folded in. Single source of truth for the engine-result →
/// outcome adapter, used by both `compute_damage_variants` (in-memory
/// path) and `compute_and_populate_disk` (L2 populate path) so the per-
/// variant 16-roll mean + burn computation lives in exactly one place.
fn outcomes_from_calc_result(
  r : @model.DamageCalcResult,
  category : @model.MoveCategory,
  atk_burn : Bool,
  def_disguise_intact? : Bool = false,
) -> Array[@model.DamageOutcome] {
  let outcomes : Array[@model.DamageOutcome] = []
  // ばけのかわ intact のとき: 初段被弾をブロックし、代わりに固定 chip
  // (= 防御側最大HP/8 床) で剥がす。engine は `disguise_active=false` 固定で
  // 呼ばれる (build_input_with_ranks) ため r.variants の total_damages は素の
  // 全ヒット合算値であり、初段減算 + chip 付与は payoff 層の transform で行う。
  // r.defender_hp は engine が def_hp_override 込みで解いた防御側最大HP
  // (= combatant_max_hp と一致) なので chip の SSoT として使う。
  let chip = r.defender_hp / 8
  for i = 0; i < r.variants.length(); i = i + 1 {
    let v = r.variants[i]
    let mean = if def_disguise_intact {
      disguise_reduced_mean(v, category, atk_burn, chip)
    } else {
      let mut s = 0
      for j in 0..<16 {
        s += v.total_damages[j]
      }
      apply_burn_to_mean(s / 16, category, atk_burn)
    }
    outcomes.push({
      probability: v.probability,
      mean_damage: mean,
      hits_count: v.hits_count,
      hit_steps: v.hits,
    })
  }
  outcomes
}

///|
/// Mirror of `outcomes_from_calc_result` for the L2 read-side path: convert
/// `ParsedVariant`s decoded from the disk JSON to `DamageOutcome` with burn
/// folded in. `hit_steps` is empty because the wire format intentionally
/// omits per-hit detail to keep entries compact — call sites that need
/// per-hit metadata recompute via `calc_damage`.
fn outcomes_from_parsed(
  parsed : Array[@damage_cache.ParsedVariant],
  category : @model.MoveCategory,
  atk_burn : Bool,
) -> Array[@model.DamageOutcome] {
  let outcomes : Array[@model.DamageOutcome] = []
  for i = 0; i < parsed.length(); i = i + 1 {
    let v = parsed[i]
    let n = v.total_damages.length()
    let raw_mean = if n == 0 {
      0
    } else {
      let mut s = 0
      for j = 0; j < n; j = j + 1 {
        s = s + v.total_damages[j]
      }
      s / n
    }
    let mean = apply_burn_to_mean(raw_mean, category, atk_burn)
    outcomes.push({
      probability: v.probability,
      mean_damage: mean,
      hits_count: v.hits_count,
      hit_steps: [],
    })
  }
  outcomes
}

///|
/// Probability-weighted mean of `DamageOutcome`s, floored to Int. Floors
/// at the very end (not per-variant) to match the legacy `s / 16`
/// integer-division convention exactly. Single source of truth shared by
/// L1 (`compute_mean_damage`), L2 read (`mean_damage_via_disk`), and L2
/// populate (`compute_and_populate_disk`) so future changes to the floor
/// convention land in one place.
fn weighted_mean_floor(outcomes : Array[@model.DamageOutcome]) -> Int {
  let mut acc = 0.0
  for i = 0; i < outcomes.length(); i = i + 1 {
    acc = acc + outcomes[i].probability * outcomes[i].mean_damage.to_double()
  }
  acc.to_int()
}

///|
/// Compute the mean damage for the given `(attacker, defender, move, ranks)`
/// tuple directly, without cache lookup. The numeric kernel underneath
/// `mean_damage_cached` — call-sites should reach it via the cache wrapper
/// so the 16-roll table is not recomputed on every state transition.
///
/// Phase 2-B (#91): now derives the scalar mean from `r.variants[]` so it
/// matches `damage_variants_cached`'s probability-weighted aggregation.
/// The legacy `r.damages` path used the most-likely variant's 16-roll
/// average, which collapsed Triple Axel / Random2to5 / PopulationBomb
/// into a single hits_count instead of weighting all hit-count branches.
fn compute_mean_damage(
  attacker : Combatant,
  defender : Combatant,
  mv : @model.Move,
  atk_rank : Int,
  def_rank : Int,
  atk_burn? : Bool = false,
  atk_ranks_full? : Array[Int]? = None,
  def_ranks_full? : Array[Int]? = None,
  weather? : @model.Weather = @model.Weather::None,
  field? : @model.Field = @model.Field::None,
  protean_consumed? : Bool = false,
  def_disguise_intact? : Bool = false,
  atk_flash_fire? : Bool = false,
  def_flash_fire? : Bool = false,
  wall? : @model.Wall = @model.Wall::NoWall,
  crit_key? : Int = CRIT_KEY_NONE,
) -> Int {
  weighted_mean_floor(
    compute_damage_variants(
      attacker,
      defender,
      mv,
      atk_rank,
      def_rank,
      atk_burn~,
      atk_ranks_full~,
      def_ranks_full~,
      weather~,
      field~,
      protean_consumed~,
      def_disguise_intact~,
      atk_flash_fire~,
      def_flash_fire~,
      wall~,
      crit_key~,
    ),
  )
}

///|
/// #91: Compute hit-count-fanned damage outcomes for the payoff layer.
///
/// Returns one `DamageOutcome` per chance-node leaf (1 entry for single
/// hits / Skill Link, 3 for Triple Axel, 4 for Random2to5, 10 for
/// PopulationBomb). `mean_damage` is the variant's 16-roll mean folded
/// through `apply_burn_to_mean` so callers do not need to re-apply burn
/// — matching the contract `compute_mean_damage` already exposes.
///
/// Immune matchups produce `[(1.0, 0, 0, [])]` so callers always have at
/// least one outcome to fan out. `hits_count = 0` is *not* used to
/// represent move miss — that is `per_side_attempt`'s job.
fn compute_damage_variants(
  attacker : Combatant,
  defender : Combatant,
  mv : @model.Move,
  atk_rank : Int,
  def_rank : Int,
  atk_burn? : Bool = false,
  allow_reflect? : Bool = true,
  atk_ranks_full? : Array[Int]? = None,
  def_ranks_full? : Array[Int]? = None,
  weather? : @model.Weather = @model.Weather::None,
  field? : @model.Field = @model.Field::None,
  protean_consumed? : Bool = false,
  def_disguise_intact? : Bool = false,
  atk_flash_fire? : Bool = false,
  def_flash_fire? : Bool = false,
  wall? : @model.Wall = @model.Wall::NoWall,
  crit_key? : Int = CRIT_KEY_NONE,
) -> Array[@model.DamageOutcome] {
  // Status moves and zero-power moves never deal damage. Mirror the early
  // return in `mean_damage_cached` so the variants pipeline does not invent
  // a stray damage point from the engine's variant table for moves whose
  // power was clamped to 0 upstream.
  if mv.power <= 0 {
    return [{ probability: 1.0, mean_damage: 0, hits_count: 1, hit_steps: [] }]
  }
  // 反射技 (カウンター / ミラーコート / メタルバースト / ほうふく) は通常の
  // 威力ベース計算を走らせず、相手の各候補攻撃技から「後手確率 × 命中確率 ×
  // Step1 期待値」の平均 × 反射倍率として静的評価する。Step1 計算は反転再帰
  // (defender→attacker) で行うため、再入を構造的に防ぐ `allow_reflect=false`
  // を渡す。`*_ranks_full` が渡されていれば各候補技のカテゴリで rank を再
  // 振り分けし、外側の反射技カテゴリで一括ディスパッチされた値を使わない。
  if allow_reflect {
    match @damage.is_reflect_move(mv.name) {
      Some(kind) => {
        let reflected = reflect_damage_outcomes(
          kind,
          attacker,
          defender,
          atk_rank,
          def_rank,
          atk_burn~,
          atk_ranks_full~,
          def_ranks_full~,
          weather~,
          field~,
          step1_flash_fire=def_flash_fire,
        )
        // ばけのかわ intact な defender へ反射ダメージが返るケースも初撃扱いで
        // ブロックされ chip のみになる。reflect は outcomes_from_calc_result を
        // 通らず単一 outcome を直接返すので、ここで chip 化する。chip は
        // combatant_max_hp(defender)/8 (engine の def_hp_override と整合、= 変数
        // 経路の r.defender_hp/8 と同値)。
        //
        // ただし反射ダメージが 0 (相手のタイプ無効 / 候補技なし / 期待値が 0 に
        // 丸まる) のケースは「ダメージ技が当たっていない」= ばけのかわ は剥がれず
        // chip も受けない (本家: 0 ダメージ被弾では Disguise は発動しない)。この
        // ときは immune と同じ sentinel (mean_damage=0, hits_count=0) に落とし、
        // fanout の bust ゲート (power>0 && hits_count>0) と chip 減算の両方を
        // skip する。reflect の immune 早期 return は hits_count=1 を返すため、
        // ここで明示的に hits_count=0 へ畳まないと 0 ダメージでも剥がれてしまう。
        if def_disguise_intact {
          let chip = combatant_max_hp(defender) / 8
          return reflected.map(fn(o) {
            if o.mean_damage > 0 {
              { ..o, mean_damage: chip }
            } else {
              { ..o, hits_count: 0 }
            }
          })
        }
        return reflected
      }
      None => ()
    }
  }
  // 未発動のもらいびの炎技は能力名を外してから engine に渡す。発動中は
  // `apply_atk_ability_power` の威力 3/2 (BTR_STATE の 1.5 倍) をそのまま使う。
  let atk_for_calc = attacker_for_flash_fire(attacker, mv, weather, atk_flash_fire)
  let base_input = build_input_with_ranks(
    atk_for_calc,
    defender,
    mv,
    atk_rank,
    def_rank,
    weather~,
    field~,
    protean_consumed~,
    wall~,
  )
  let p = crit_probability(crit_key)
  if p <= 0.0 {
    let r = @damage.calc_damage(base_input)
    if r.is_immune {
      return [{ probability: 1.0, mean_damage: 0, hits_count: 0, hit_steps: [] }]
    }
    return outcomes_from_calc_result(r, mv.category, atk_burn, def_disguise_intact~)
  }
  // 急所あり (`crit_key >= 0`)。急所率 1 のときは急所表だけで足りる。
  // それ以外は通常表と急所表を、ヒットごとに混ぜる (`crit_mixed_outcomes`)。
  if p >= 1.0 {
    let r_c = @damage.calc_damage({ ..base_input, critical: true })
    if r_c.is_immune {
      return [{ probability: 1.0, mean_damage: 0, hits_count: 0, hit_steps: [] }]
    }
    return crit_mixed_outcomes(
      r_c, r_c, 1.0, mv.category, atk_burn, def_disguise_intact,
    )
  }
  let r = @damage.calc_damage(base_input)
  if r.is_immune {
    return [{ probability: 1.0, mean_damage: 0, hits_count: 0, hit_steps: [] }]
  }
  let r_c = @damage.calc_damage({ ..base_input, critical: true })
  crit_mixed_outcomes(r, r_c, p, mv.category, atk_burn, def_disguise_intact)
}

///|
/// 16 ロールの平均（小数）。ヒットごとの平均を混ぜるための単位。
fn roll_mean(rolls : FixedArray[Int]) -> Double {
  let mut s = 0
  for j = 0; j < rolls.length(); j = j + 1 {
    s = s + rolls[j]
  }
  s.to_double() / 16.0
}

///|
/// 急所を混ぜた variant 表。`r_n` は急所なし、`r_c` は急所あり（同じ入力で
/// `critical = true`）。ヒット数と確率は `r_n` のものを使う（急所はヒット数を
/// 変えない）。
///
/// 連続技は 1 発ごとに独立に急所判定する (Showdown は `getDamage` を発ごとに
/// 呼ぶ)。よって variant のダメージ期待値は Σ_h [(1−p)·M^n_h + p·M^c_h]。
/// `M` は 16 ロール平均。線形性より独立性は平均に効かない。
///
/// 物理やけばヒットごとの平均に ×1/2（急所と独立）。ばけのかわ intact なら
/// 初段を 0 にして chip (= `r_n.defender_hp / 8`) を足す。chip は急所・やけど
/// とも掛からない固定ダメージ。結果は variant ごとに floor する。
fn crit_mixed_outcomes(
  r_n : @model.DamageCalcResult,
  r_c : @model.DamageCalcResult,
  p : Double,
  category : @model.MoveCategory,
  atk_burn : Bool,
  def_disguise_intact : Bool,
) -> Array[@model.DamageOutcome] {
  let chip = r_n.defender_hp / 8
  let outcomes : Array[@model.DamageOutcome] = []
  // `r_c` は `r_n` と同じ variant 順序・同じヒット数で返る (急所は確率と
  // ヒット数を変えない)。`p >= 1` では `r_c` を両方に渡す。
  for i = 0; i < r_n.variants.length(); i = i + 1 {
    let vn = r_n.variants[i]
    let vc = if i < r_c.variants.length() { r_c.variants[i] } else { vn }
    let mut total = 0.0
    for h = 0; h < vn.hits.length(); h = h + 1 {
      if def_disguise_intact && h == 0 {
        continue
      }
      let mn = roll_mean(vn.hits[h].damage_per_roll)
      let mc = if h < vc.hits.length() {
        roll_mean(vc.hits[h].damage_per_roll)
      } else {
        mn
      }
      let m = (1.0 - p) * mn + p * mc
      let burned = atk_burn && category == @model.Physical
      total = total + (if burned { m / 2.0 } else { m })
    }
    if def_disguise_intact {
      total = total + chip.to_double()
    }
    outcomes.push({
      probability: vn.probability,
      mean_damage: total.to_int(),
      hits_count: vn.hits_count,
      hit_steps: vn.hits,
    })
  }
  outcomes
}

///|
/// Aggregate reflect-move outcomes for the nash payoff matrix.
///
/// `attacker` is the reflect user, `defender` is the opponent whose attacks
/// are being reflected. We iterate the opponent's moves, keep only those the
/// reflect kind accepts (Counter→physical, MirrorCoat→special, MetalBurst /
/// Revenge→both), skip reflect moves (no double-reflect loops), compute each
/// candidate's mean Step1 damage via reverse `compute_damage_variants`
/// (`allow_reflect=false` to lock out further recursion), then weight by
/// `p_slow_i × p_hit_i` and average.
///
/// Rank routing: `atk_ranks_full` / `def_ranks_full` are the FULL 5-slot
/// `[A, B, C, D, S]` rank arrays of the reflect user / opponent respectively.
/// When provided, Step1 picks `(attacker_rank, defender_rank)` per
/// `mv_i.category` instead of reusing the outer reflect-move-category
/// dispatch — Mirror Coat's outer ranks resolve to (SpA, SpD) but Step1 for
/// a physical candidate needs (opponent Atk, our Def), and Metal Burst /
/// Comeuppance accept both categories so any single fixed pair would
/// mis-evaluate mixed candidates. `None` falls back to the pre-dispatched
/// `atk_rank` / `def_rank` for the test fixtures that pass rank 0 directly.
///
/// MVP simplifications:
///   - Speed ranks default to 0 (`combatant_speed` comparison). Compute-time
///     speed rank is not propagated through `compute_damage_variants` today.
///   - Status / burn of the opponent side is not propagated into Step 1.
fn reflect_damage_outcomes(
  kind : @damage.ReflectKind,
  attacker : Combatant,
  defender : Combatant,
  atk_rank : Int,
  def_rank : Int,
  atk_burn~ : Bool,
  atk_ranks_full? : Array[Int]? = None,
  def_ranks_full? : Array[Int]? = None,
  weather? : @model.Weather = @model.Weather::None,
  field? : @model.Field = @model.Field::None,
  step1_flash_fire? : Bool = false,
) -> Array[@model.DamageOutcome] {
  let _ = atk_burn
  // Type immunity check: reflect move's own type vs the OPPONENT (defender,
  // because the reflect damage is dealt back to them).
  let reflect_type = @damage.reflect_move_type(kind)
  let type_immune = match @types.type_from_jp(reflect_type) {
    Some(rt) =>
      match @types.type_from_jp(defender.pokemon.type1) {
        Some(t1) => {
          let t2 = if defender.pokemon.type2.length() > 0 {
            @types.type_from_jp(defender.pokemon.type2)
          } else {
            None
          }
          @types.get_dual_effectiveness(rt, t1, t2) == 0.0
        }
        None => false
      }
    None => false
  }
  if type_immune {
    return [{ probability: 1.0, mean_damage: 0, hits_count: 1, hit_steps: [] }]
  }
  // Filter candidate incoming moves: category accepted, non-zero power,
  // and itself non-reflect (so a reflect-only defender produces 0).
  let mut accumulator : Double = 0.0
  let mut candidate_count = 0
  for i = 0; i < defender.moves.length(); i = i + 1 {
    let mv_i = defender.moves[i]
    if mv_i.power <= 0 {
      continue
    }
    if @damage.is_reflect_move(mv_i.name) is Some(_) {
      continue
    }
    if !@damage.reflect_accepts_category(kind, mv_i.category) {
      continue
    }
    // Step 1: reverse direction, allow_reflect=false to prevent re-entry.
    // Pick the rank pair from each side's FULL rank array using `mv_i`'s
    // category, NOT the outer reflect move's category. Step1's attacker
    // is the opponent (outer defender) so its offensive rank comes from
    // `def_ranks_full`; Step1's defender is the reflect user (outer
    // attacker) so its defensive rank comes from `atk_ranks_full`.
    let step1_atk_rank = match def_ranks_full {
      Some(arr) =>
        match mv_i.category {
          @model.Physical => arr[0]
          @model.Special => arr[2]
          @model.Status => 0
        }
      None => def_rank
    }
    let step1_def_rank = match atk_ranks_full {
      Some(arr) =>
        match mv_i.category {
          @model.Physical => arr[1]
          @model.Special => arr[3]
          @model.Status => 0
        }
      None => atk_rank
    }
    let step1_outcomes = compute_damage_variants(
      defender,
      attacker,
      mv_i,
      step1_atk_rank,
      step1_def_rank,
      atk_burn=false,
      allow_reflect=false,
      weather~,
      field~,
      atk_flash_fire=step1_flash_fire,
    )
    let step1_mean = avg_mean_damage(step1_outcomes)
    let p_slow_i = compute_p_slow(kind, mv_i, attacker, defender)
    let p_hit_i = if mv_i.accuracy <= 0 {
      1.0
    } else if mv_i.accuracy >= 100 {
      1.0
    } else {
      mv_i.accuracy.to_double() / 100.0
    }
    accumulator = accumulator + p_slow_i * p_hit_i * step1_mean.to_double()
    candidate_count = candidate_count + 1
  }
  if candidate_count == 0 {
    return [{ probability: 1.0, mean_damage: 0, hits_count: 1, hit_steps: [] }]
  }
  let (mult_num, mult_den) = @damage.reflect_multiplier(kind)
  let expected = accumulator *
    mult_num.to_double() /
    mult_den.to_double() /
    candidate_count.to_double()
  [
    {
      probability: 1.0,
      mean_damage: expected.to_int(),
      hits_count: 1,
      hit_steps: [],
    },
  ]
}

///|
/// Mean of `DamageOutcome.mean_damage` weighted by probability.
fn avg_mean_damage(outcomes : Array[@model.DamageOutcome]) -> Int {
  if outcomes.is_empty() {
    return 0
  }
  let mut weighted : Double = 0.0
  let mut total_p : Double = 0.0
  for i = 0; i < outcomes.length(); i = i + 1 {
    let o = outcomes[i]
    weighted = weighted + o.mean_damage.to_double() * o.probability
    total_p = total_p + o.probability
  }
  if total_p <= 0.0 {
    return 0
  }
  (weighted / total_p).to_int()
}

///|
/// Probability that the reflect user goes AFTER the opponent's chosen move
/// `mv` — required for the reflect to land at all. Counter / MirrorCoat have
/// priority -5 (always go last among equal-priority brackets but still lose
/// to opponent priority moves with priority >= -5). MetalBurst / Revenge
/// have priority 0 and must lose the speed roll to land.
///
/// MVP: speed rank defaults to 0 since `compute_damage_variants` does not
/// propagate speed rank. Item / ability modifiers (Scarf / Sand Rush etc.)
/// are also not factored in for now; same-speed defaults to 0.5 per the
/// in-game random tie-break.
fn compute_p_slow(
  kind : @damage.ReflectKind,
  mv : @model.Move,
  attacker : Combatant,
  defender : Combatant,
) -> Double {
  let reflect_priority = match kind {
    @damage.Counter => -5
    @damage.MirrorCoat => -5
    @damage.MetalBurst => 0
    @damage.Revenge => 0
  }
  if mv.priority > reflect_priority {
    // Opponent move has higher priority → always outspeeds the reflect.
    return 1.0
  }
  if mv.priority < reflect_priority {
    // Opponent priority < reflect priority → reflect actually goes first
    // (very rare; would require opponent using a -6 priority move and
    // reflect at -5). Reflect fails.
    return 0.0
  }
  // Equal priority → Lv50 speed comparison at rank 0 since
  // compute_damage_variants does not currently propagate per-side speed ranks.
  let atk_spe = combatant_speed(attacker)
  let def_spe = combatant_speed(defender)
  if atk_spe < def_spe {
    1.0
  } else if atk_spe > def_spe {
    0.0
  } else {
    0.5
  }
}

///|
/// Phase 2-D (#91): expand a single attack-resolution into chance-node leaves
/// fanning out across hit-count variants.
///
/// For each `DamageOutcome` returned by `compute_damage_variants` (1 entry for
/// Single / Skill Link, 3 for Triple Axel, 4 for Random2to5, 10 for
/// PopulationBomb), the variant-specific `mean_damage` is applied to defender
/// HP and the resulting per-variant state is threaded through the four
/// post-hit fanouts with `hits_count` fixed to that variant's count. The four
/// fanouts were extended in Phase 2-C to accept `hits_count` so per-hit
/// secondaries (status secondary, contact proc) compound across the variant's
/// hits without double-counting through the legacy `resolve_hit_distribution`
/// fold.
///
/// Returns leaves with `outcome.probability * sub_leaf_probability` so summing
/// over all leaves equals 1.0 within float drift bounds.
fn apply_damage_variants_fanout(
  state : SwitchingGameState,
  outcomes : Array[@model.DamageOutcome],
  attacker_is_me~ : Bool,
  attacker_active~ : Int,
  defender_active~ : Int,
  attacker_move~ : @model.Move,
  attacker_team~ : Array[Combatant],
  defender_team~ : Array[Combatant],
  pre_dmg_defender_hp~ : Int,
  extra_live? : Int = 0,
  pivot_bench? : Int = -1,
  my_team_base? : Array[Combatant] = [],
  opp_team_base? : Array[Combatant] = [],
) -> Array[(Double, SwitchingGameState)] {
  // Phase 2-E (#91): outcomes are resolved by the caller via
  // `damage_variants_cached` so that the engine's variant table is
  // memoised across recursion. Inside this helper we own the per-variant
  // state mutation and the four post-hit fanouts only.
  let target_is_me = !attacker_is_me
  let target_slot = defender_active
  let attacker_slot = attacker_active
  // 吸収: 防御側が技を吸収すると、技は当たらず (ダメージ / 状態異常 / 自己効果 /
  // 接触 proc なし) ランク上昇か 1/4 回復だけが起きる。命中判定より前なので、outcomes
  // の分布によらず単一 leaf (確率 1.0) を返す。`attempt_turn_with_cache` が同じ
  // 判定で命中率を 100 に固定するため、ここでは外れ枝が来ない。
  if move_absorbed_by_holder(
    state,
    attacker_is_me,
    attacker_slot,
    target_slot,
    attacker_team,
    defender_team,
    attacker_move,
  ) {
    return [
      (
        1.0,
        with_absorb_effects(
          state,
          attacker_is_me,
          attacker_slot,
          target_slot,
          attacker_team,
          defender_team,
          attacker_move,
        ),
      ),
    ]
  }
  // ばけのかわ: 被弾側 slot が intact なら (a) 初段被弾を無効化して chip で剥がす、
  // (b) reflect / 通常技いずれも outcome.mean_damage は既に「初段減算 + chip」
  // 済みで届く (compute_damage_variants / outcomes_from_calc_result の transform)。
  // fanout 側では chip を差し引いた「技が実際に HP へ与えたダメージ」で recoil /
  // drain を計算し、初撃なら剥がれフラグを立てる。`state` は攻撃解決前の状態なので
  // intact 判定に使える。chip は engine の def_hp_override と整合する
  // combatant_max_hp/8 (= transform 側 r.defender_hp/8 と同値)。
  let atk_megaed_arr = if attacker_is_me {
    state.my_megaed
  } else {
    state.opp_megaed
  }
  let atk_is_mega = attacker_slot < atk_megaed_arr.length() &&
    atk_megaed_arr[attacker_slot]
  let atk_break_ability = effective_combatant(
    attacker_team[attacker_slot],
    atk_is_mega,
  ).ability
  let def_disguise_intact = disguise_intact_of(
    state,
    attacker_is_me,
    defender_team,
    target_slot,
    attacker_ability=atk_break_ability,
  )
  let disguise_chip = if def_disguise_intact &&
    target_slot >= 0 &&
    target_slot < defender_team.length() {
    combatant_max_hp(defender_team[target_slot]) / 8
  } else {
    0
  }
  let leaves : Array[(Double, SwitchingGameState)] = []
  for i = 0; i < outcomes.length(); i = i + 1 {
    let outcome = outcomes[i]
    // タイプ / 特性で無効 (`compute_damage_variants` の hits_count=0 sentinel) な leg は
    // 技が当たらない。自己ダウン / 反動 / 回復 / 自己 recharge / 相手ダウン / 状態異常 /
    // 接触 proc は起きず、自爆 (self_ko) と Protean 記録だけが残る (`with_immune_effects`)。
    if outcome.hits_count == 0 {
      // 崩れ技の免疫 leg は使用者が崩れ HP を失う (Showdown `MoveFail`)。外れ枝は
      // attempt 段 (`miss_self_loss_outcomes`) で処理する。`with_crash_damage` と
      // `with_max_hp_recoil` は互いの技では恒等 (崩れ技 と てっていこうせん は別集合)。
      let immune_state = with_immune_effects(
        state, attacker_is_me, attacker_slot, attacker_team, attacker_move,
      )
      leaves.push((
        outcome.probability,
        // 免疫 (MoveFail) の使用者 HP 消費: 崩れ技は対象の生死によらず消費する (main)、
        // てっていこうせん は対象生存時のみ (反動)。どちらも非該当の技では恒等。
        with_max_hp_recoil(
          with_crash_damage(
            immune_state, attacker_is_me, attacker_slot, attacker_team, attacker_move,
          ),
          attacker_is_me,
          attacker_slot,
          attacker_team,
          attacker_move,
          pre_dmg_defender_hp > 0,
        ),
      ))
      continue
    }
    // ドレイン / 反動 が overkill 分を吸わないように、実 dealt = min(theoretical,
    // pre_dmg_defender_hp) でクランプ。本家挙動 (Showdown / Gen9) は「与えた
    // ダメージ」基準で吸収・反動を計算するため、防御側 HP が技の理論値を
    // 下回るときは その HP までしか吸えない。Drain / Liquid Ooze だけでなく
    // recoil 系も同じく overkill 分を 吸わないので、共通の `actual_dmg` を
    // 後段の with_post_hit_effects へ渡す。HP 自体の減算は `with_hp_damage`
    // が `clamp_zero` で 0 床にするので、theoretical を渡しても結果は同じ。
    let actual_dmg = if outcome.mean_damage > pre_dmg_defender_hp {
      pre_dmg_defender_hp
    } else {
      outcome.mean_damage
    }
    // ばけのかわ精度: recoil / drain (apply_healing の dmg 引数) は「技が実際に
    // 与えたダメージ」= actual_dmg - chip で計算する。単発技ブロック時は
    // outcome.mean_damage = chip なので dmg_for_effects = 0 → 反動なし・ドレイン
    // 回復 0 (本家準拠)。非 intact 時は chip=0 で actual_dmg と同値。自己 stat_
    // effects / 接触 proc / secondary status は with_post_hit_effects / 後段の
    // fanout でブロック有無に関わらず従来どおり発生する。
    let dmg_for_effects = if disguise_chip > 0 {
      let d = actual_dmg - disguise_chip
      if d > 0 {
        d
      } else {
        0
      }
    } else {
      actual_dmg
    }
    // 二次状態異常 (追加効果) の写し: この命中で相手の HP が減ったときだけ付く。ばけのかわ の
    // 吸収 chip は HP を減らすので付く (Showdown fallback)。ちからずく の使用者は追加効果を失う。
    // `secondary_gated_move` が SSoT。
    let secondary_move = secondary_gated_move(
      state,
      attacker_is_me,
      attacker_slot,
      attacker_team,
      attacker_move,
      actual_dmg,
    )
    // HP 減算は chip 込みの full damage (outcome.mean_damage) で行う。
    let state_dmg0 = with_hp_damage(
      state,
      target_is_me,
      target_slot,
      outcome.mean_damage,
    )
    // ばけのかわ剥がれフラグを立てる: intact かつ ダメージ技 (power>0) かつ
    // 実ヒット (hits_count>0 = immune でない)。immune (hits_count=0) は剥がさない。
    // miss は per_side_attempt が fanout 到達前に止めるのでここには来ない。
    // 1 戦闘 1 回のみ (Switch でリセットしない) は state 構築各サイトが busted を
    // copy で持ち越すことで担保される。
    let state_dmg = if def_disguise_intact &&
      attacker_move.power > 0 &&
      outcome.hits_count > 0 {
      with_disguise_busted(state_dmg0, target_is_me, target_slot)
    } else {
      state_dmg0
    }
    // Phase 2-E (#91): per-variant post-hit state effects so recoil /
    // self_ko / recharge / stat_effects compound on the variant-specific
    // damage rather than a single mean. State remains immutable; with_-
    // post_hit_effects produces a fresh copy with updated arrays.
    // 相手への確定能力低下 (ダメージ技の追加効果): ちからずく / りんぷん / HP 減少なしで落とす。
    // SSoT は `opp_drop_secondary_gated`。対象 1 の無い技は同じ `attacker_move` を返す。
    let opp_drop_move = opp_drop_secondary_gated(
      attacker_move,
      actual_dmg,
      atk_break_ability,
      defender_ability_for_move(
        atk_break_ability,
        defender_team[target_slot].ability,
      ),
    )
    let state_v0 = with_post_hit_effects(
      state_dmg, attacker_is_me, attacker_slot, target_slot, attacker_team, defender_team,
      opp_drop_move, dmg_for_effects,
    )
    // てっていこうせん の最大 HP 反動: 命中は実ダメージ (dmg_for_effects) > 0 のときだけ
    // 発動する (Showdown `totalDamage` が真のときのみ `applyRecoilDamage`)。
    let state_v = with_max_hp_recoil(
      state_v0,
      attacker_is_me,
      attacker_slot,
      attacker_team,
      attacker_move,
      dmg_for_effects > 0,
    )
    // こおり: 与ダメージのある炎タイプの攻撃技は凍った相手を解凍する (本文 help_syn.json:26184
    // "if it takes damage from a Fire-type move"; Showdown `frz.onDamagingHit`)。状態異常の
    // 二次効果より前に解凍するので、解凍された相手には同じ技の二次効果が付与できる。
    // 変化技 (ひのこ系の状態技) とダメージ 0 (ばけのかわ / 無効) では解凍しない。
    let state_thawed = if dmg_for_effects > 0 &&
      attacker_move.category != @model.Status &&
      @damage.resolve_effective_move_type(
          attacker_move,
          state.weather,
          attacker_team[attacker_slot].ability,
        ) ==
        "ほのお" {
      with_thaw(state_v, target_is_me, target_slot)
    } else {
      state_v
    }
    let sub0 = compose_fanouts(state_thawed, [
      fn(s) {
        apply_item_pre_damage_proc_fanout(
          s,
          target_is_me,
          target_slot,
          defender_team,
          attacker_team,
          pre_dmg_defender_hp,
          attacker_move,
          hits_count=outcome.hits_count,
        )
      },
      fn(s) {
        apply_item_post_damage_proc_fanout(
          s,
          target_is_me,
          target_slot,
          defender_team,
          attacker_team,
          pre_dmg_defender_hp,
          attacker_move,
          hits_count=outcome.hits_count,
        )
      },
      fn(s) {
        maybe_apply_status_fanout(
          s,
          target_is_me,
          target_slot,
          defender_team,
          secondary_move,
          hits_count=outcome.hits_count,
          attacker_ability=atk_break_ability,
        )
      },
      // ひるみ (追加効果): 相手が生存し、特性で遮断されないときに命中数ぶんの独立抽選で成立し、
      // 成立枝には相手側の `*_flinched` が立つ。後攻の行動はその後 `resolve_pending_attempt` が止める。
      fn(s) {
        maybe_apply_flinch_fanout(
          s,
          target_is_me,
          target_slot,
          defender_team,
          secondary_move,
          hits_count=outcome.hits_count,
          attacker_ability=atk_break_ability,
        )
      },
      // こんらん。chance が 0 の技は同じ state を確率 1 で返す。
      fn(s) {
        maybe_apply_confusion_fanout(
          s,
          target_is_me,
          target_slot,
          defender_team,
          secondary_move,
          hits_count=outcome.hits_count,
          attacker_ability=atk_break_ability,
        )
      },
      // メロメロ。技名が違うときは同じ state を確率 1 で返す。
      fn(s) {
        maybe_apply_attract_fanout(
          s,
          target_is_me,
          target_slot,
          attacker_slot,
          attacker_team,
          defender_team,
          attacker_move,
          attacker_ability=atk_break_ability,
        )
      },
      // こおり: 解凍技 (Scald / Scorching Sands 等) は命中後に相手を解凍する。Showdown
      // `onAfterMoveSecondary` と同順なので、凍っている間は二次効果の状態異常は付かない。
      fn(s) {
        if dmg_for_effects > 0 && @damage.is_thaws_target_move(attacker_move.name) {
          [(1.0, with_thaw(s, target_is_me, target_slot))]
        } else {
          [(1.0, s)]
        }
      },
      fn(s) {
        apply_contact_proc_fanout(
          s,
          attacker_is_me,
          attacker_slot,
          target_slot,
          attacker_team,
          defender_team,
          attacker_move,
          hits_count=Some(outcome.hits_count),
        )
      },
      // メロメロボディ。特性が違うときは同じ state を確率 1 で返す。
      // 接触特性の categorical roll には混ぜない (まひ等の加算順を変えない)。
      fn(s) {
        maybe_apply_cute_charm_fanout(
          s,
          attacker_is_me,
          attacker_slot,
          target_slot,
          attacker_team,
          defender_team,
          attacker_move,
          hits_count=outcome.hits_count,
        )
      },
      // バインド。技名が違うときは同じ state を確率 1 で返す。
      fn(s) {
        maybe_apply_bind_fanout(s, target_is_me, target_slot, attacker_move)
      },
    ])
    let sub = if extra_live == 0 {
      sub0
    } else {
      let extra : Array[(Double, SwitchingGameState)] = []
      for leaf in sub0 {
        let (p0, s0) = leaf
        // 確率つき能力変化のゲートは、この命中で相手の HP が減ったか (ばけのかわ の chip を含む)。
        // MC の `hp_lost` と同じ量で、`opp_drop_secondary_gated` と状態異常のゲートに揃える。
        // `dmg_for_effects` (chip を除く) を渡すと、剥がれ時の chip だけの命中で抽選が落ちる。
        let more = maybe_apply_v130_fanout(
          s0,
          attacker_is_me,
          attacker_slot,
          target_slot,
          attacker_team,
          defender_team,
          attacker_move,
          actual_dmg,
        )
        for leaf2 in more {
          let (p1, s1) = leaf2
          extra.push((p0 * p1, s1))
        }
      }
      extra
    }
    let hit_sub = if pivot_bench < 0 || outcome.hits_count <= 0 {
      sub
    } else {
      let my_base = if my_team_base.length() == 0 {
        if attacker_is_me { attacker_team } else { defender_team }
      } else {
        my_team_base
      }
      let opp_base = if opp_team_base.length() == 0 {
        if attacker_is_me { defender_team } else { attacker_team }
      } else {
        opp_team_base
      }
      let my_view = if attacker_is_me { attacker_team } else { defender_team }
      let opp_view = if attacker_is_me { defender_team } else { attacker_team }
      pivot_hit_leaves(
        sub, attacker_is_me, attacker_slot, pivot_bench, my_view, opp_view,
        my_base, opp_base, move_name=attacker_move.name, pre_state=Some(state),
      )
    }
    let forced_sub = if outcome.hits_count <= 0 {
      hit_sub
    } else {
      let my_base = if my_team_base.length() == 0 {
        if attacker_is_me { attacker_team } else { defender_team }
      } else {
        my_team_base
      }
      let opp_base = if opp_team_base.length() == 0 {
        if attacker_is_me { defender_team } else { attacker_team }
      } else {
        opp_team_base
      }
      let my_view = if attacker_is_me { attacker_team } else { defender_team }
      let opp_view = if attacker_is_me { defender_team } else { attacker_team }
      force_switch_hit_leaves(
        hit_sub, attacker_is_me, attacker_move, my_view, opp_view, my_base,
        opp_base,
      )
    }
    for j = 0; j < forced_sub.length(); j = j + 1 {
      let (p, s) = forced_sub[j]
      leaves.push((outcome.probability * p, s))
    }
  }
  leaves
}

///|
/// Phase 2-D (#91): copy `state` and subtract `damage` from the defender HP
/// at `target_slot`, clamped to 0. Other arrays are spread-shared from the
/// input state (post-hit fanouts return fresh states rather than mutating).
fn with_hp_damage(
  state : SwitchingGameState,
  target_is_me : Bool,
  target_slot : Int,
  damage : Int,
) -> SwitchingGameState {
  let my_hps = state.my_hps.copy()
  let opp_hps = state.opp_hps.copy()
  if target_is_me {
    my_hps[target_slot] = clamp_zero(my_hps[target_slot] - damage)
  } else {
    opp_hps[target_slot] = clamp_zero(opp_hps[target_slot] - damage)
  }
  { ..state, my_hps, opp_hps }
}

///|
/// ばけのかわ の被弾側 slot 消費フラグを `true` に立てた fresh state を返す。
/// `target_is_me` = 防御側が自分側か。1 戦闘 1 回のみ剥がれ、Switch でリセット
/// しない (state 構築各サイトが copy で持ち越す)。他配列は `..state` spread で
/// 共有 (以降の fanout が fresh state を返すため in-place mutation にはならない)。
/// bounds check は他の per-slot フラグと同じ防御スタイル。
fn with_disguise_busted(
  state : SwitchingGameState,
  target_is_me : Bool,
  target_slot : Int,
) -> SwitchingGameState {
  let my_disguise_busted = state.my_disguise_busted.copy()
  let opp_disguise_busted = state.opp_disguise_busted.copy()
  if target_is_me {
    if target_slot >= 0 && target_slot < my_disguise_busted.length() {
      my_disguise_busted[target_slot] = true
    }
  } else if target_slot >= 0 && target_slot < opp_disguise_busted.length() {
    opp_disguise_busted[target_slot] = true
  }
  { ..state, my_disguise_busted, opp_disguise_busted }
}

///|
/// Phase 2-E (#91): immutable counterpart of `resolve_post_hit_effects`.
///
/// Applies the same fixed-order post-hit side effects (stat_effects on
/// attacker / defender, recoil to attacker, self_ko, recharge) but
/// returns a fresh state instead of mutating workspace arrays. Used by
/// `apply_damage_variants_fanout` so each chance-node leaf gets its own
/// per-variant recoil / self_ko / recharge bookkeeping based on the
/// variant's `mean_damage`.
fn with_post_hit_effects(
  state : SwitchingGameState,
  attacker_is_me : Bool,
  attacker_active : Int,
  defender_active : Int,
  attacker_team : Array[Combatant],
  defender_team : Array[Combatant],
  mv : @model.Move,
  dmg : Int,
) -> SwitchingGameState {
  let my_hps = state.my_hps.copy()
  let opp_hps = state.opp_hps.copy()
  let my_ranks = state.my_ranks.copy()
  let opp_ranks = state.opp_ranks.copy()
  let my_must_recharge = state.my_must_recharge.copy()
  let opp_must_recharge = state.opp_must_recharge.copy()
  // Stage 7 (Rest): attacker_status は apply_healing で書き換わる可能性が
  // あるので copy on write。Rest が attacker_status[active] を RestSleep(2) で
  // 上書きする本家挙動を反映する。non-Rest pathways では unchanged のまま
  // 最終 state にスレッドされる。
  let my_status = state.my_status.copy()
  let opp_status = state.opp_status.copy()
  // Stage 9 (LeechSeed): defender 側の leech_seeded 配列を書き換える可能性が
  // あるため copy on write。LeechSeed 以外の経路では unchanged のまま base
  // state を経由して最終 state にスレッドされる。植え付けは attacker 側で
  // なく defender 側のフラグを立てる (attacker_is_me=true → opp_leech_seeded、
  // attacker_is_me=false → my_leech_seeded)。
  let my_leech_seeded = state.my_leech_seeded.copy()
  let opp_leech_seeded = state.opp_leech_seeded.copy()
  let my_protean_locked = state.my_protean_locked.copy()
  let opp_protean_locked = state.opp_protean_locked.copy()
  // しろいハーブ (held_item_stat_reset.mbt) の消費フラグ。技の効果の後に両 active を判定する。
  let my_item_consumed = state.my_item_consumed.copy()
  let opp_item_consumed = state.opp_item_consumed.copy()
  // Stage 11 (Wish): attacker 側の wish_turns scalar を書き換える可能性があるため
  // ローカルに展開。Wish 以外の経路では unchanged のまま base state を経由して
  // 最終 state にスレッドされる。Wish の発動は attacker_is_me に応じて
  // my_wish_turns / opp_wish_turns のどちらかを書き換える (defender 側は
  // 触らない、これは LeechSeed と対照的)。pkdx single battle は active が常に
  // 1 つなので per-side scalar で十分で、これは長さ 1 の per-active-slot 配列と
  // 観測上等価。受け取りは EOT 発火時の current active がスレッドする (= Wisher
  // が Switch 後でも交代先が受ける、Bulbapedia Gen5+ 仕様)。
  let mut my_wish_turns = state.my_wish_turns
  let mut opp_wish_turns = state.opp_wish_turns
  let attacker_hps = if attacker_is_me { my_hps } else { opp_hps }
  let attacker_ranks = if attacker_is_me { my_ranks } else { opp_ranks }
  let defender_hps = if attacker_is_me { opp_hps } else { my_hps }
  let defender_ranks = if attacker_is_me { opp_ranks } else { my_ranks }
  let attacker_status = if attacker_is_me { my_status } else { opp_status }
  let attacker_must_recharge = if attacker_is_me {
    my_must_recharge
  } else {
    opp_must_recharge
  }
  let opp_alive = defender_hps[defender_active] > 0
  // raw ability で足りる: あまのじゃく を持つ mega form は存在しないため raw =
  // mega 後実効と常に一致し、drain 経路の defender_ability raw 慣例とも整合する。
  let attacker_ability = attacker_team[attacker_active].ability
  let defender_ability = defender_team[defender_active].ability
  // 相手ダウン (stat_effects) の防御特性は mega 後の実効特性で判定する。Mega Metagross は
  // クリアボディ を失い かたいツメ になる (Mega Pinsir は かいりきバサミ を失う)。mega で
  // なければ raw と同値なので、従来経路と結果は変わらない。フラワーベールのくさ判定も
  // 同じ実効個体の type1 / type2 を見る (メガでくさを失えばブロックしない)。
  let defender_megaed = if attacker_is_me {
    state.opp_megaed
  } else {
    state.my_megaed
  }
  let defender_is_mega = defender_active < defender_megaed.length() &&
    defender_megaed[defender_active]
  let defender_for_drop = defender_team[defender_active]
  let (defender_stat_ability, defender_type1, defender_type2) = if defender_is_mega {
    let eff = effective_combatant(defender_for_drop, true)
    (eff.ability, eff.pokemon.type1, eff.pokemon.type2)
  } else {
    (
      defender_ability,
      defender_for_drop.pokemon.type1,
      defender_for_drop.pokemon.type2,
    )
  }
  // かたやぶりのときだけ、技の解決で見る受け手特性を外す。それ以外は同じ文字列。
  let attacker_megaed_break = if attacker_is_me {
    state.my_megaed
  } else {
    state.opp_megaed
  }
  let atk_mega_break = attacker_active < attacker_megaed_break.length() &&
    attacker_megaed_break[attacker_active]
  let atk_break_ability = if atk_mega_break {
    effective_combatant(attacker_team[attacker_active], true).ability
  } else {
    attacker_ability
  }
  let defender_stat_seen = defender_ability_for_move(
    atk_break_ability,
    defender_stat_ability,
  )
  let defender_drain_seen = defender_ability_for_move(
    atk_break_ability,
    defender_ability,
  )
  let before_attacker = stage_snapshot(state.stat_herb_live, attacker_ranks)
  let before_defender = stage_snapshot(state.stat_herb_live, defender_ranks)
  apply_stat_effects(
    attacker_ranks,
    defender_ranks,
    opp_alive,
    mv,
    attacker_ability~,
    defender_ability=defender_stat_seen,
    defender_type1~,
    defender_type2~,
  )
  apply_acc_eva_effects(
    attacker_ranks,
    defender_ranks,
    opp_alive,
    mv,
    attacker_ability,
    defender_stat_seen,
    dmg,
    defender_type1~,
    defender_type2~,
  )
  apply_parting_shot_drops(
    defender_ranks, opp_alive, mv, defender_stat_seen, defender_type1, defender_type2,
  )
  apply_recoil(attacker_hps, attacker_active, mv, dmg)
  // 回復技 (HealingEffect) は self_ko の **手前** で適用する。本家挙動と
  // 整合: じばく + healing 等の組合せは現状ゲーム内で存在しないが、ある
  // 場合は self_ko 側 (= HP=0 への強制上書き) が後勝ち。recoil → heal →
  // self_ko の順は本段階以降の追加バリアントでも維持する。
  let attacker_max = combatant_max_hp(attacker_team[attacker_active])
  // state.weather を渡して WeatherDependent (つきのひかり等) が動的に倍率を
  // 選択できるようにする。FixedFraction では参照されない。
  // Stage 7: attacker_status と attacker_ability を追加で渡す。Rest が
  // ability_blocks_status(SleepKind) を見て免疫 ability の場合は失敗し、
  // それ以外では attacker_status[active] を RestSleep(2) に上書きする。
  // Stage 8: dmg と defender_ability を追加で渡す。Drain (ギガドレイン等) が
  // dmg * n / d を吸収し、defender_ability=ヘドロえき なら反転して attacker
  // が damage を受ける。defender_ability は damage 計算で参照される mega 後の
  // ability ではなく raw な defender_team[active].ability を読む (定義は
  // apply_stat_effects 手前へ移動済み)。回復計算は attacker mega 形態と独立
  // (Drain 倍率は move 側の n/d で決まる) なので mega 解決経路を再通する
  // 必要はない。
  // Stage H (terrain × sleep): Rest がエレキ / ミストフィールド下で grounded
  // 使用者に失敗する判定のため `state.field` と attacker の grounded 状態を
  // 渡す。grounded は mega 後の type/ability/item で解くため、status fanout
  // (`maybe_apply_status_fanout`) と同じく attacker 側 megaed を見て
  // `effective_combatant` 経由で評価する (Mega Gengar が grounded 化する等)。
  let attacker_megaed = if attacker_is_me {
    state.my_megaed
  } else {
    state.opp_megaed
  }
  let atk_is_mega = attacker_active < attacker_megaed.length() &&
    attacker_megaed[attacker_active]
  let atk_eff = effective_combatant(attacker_team[attacker_active], atk_is_mega)
  let attacker_grounded = @damage.is_grounded(
    type1=atk_eff.pokemon.type1,
    type2=atk_eff.pokemon.type2,
    ability=atk_eff.ability,
    item=atk_eff.item,
  )
  apply_healing(
    mv,
    attacker_active,
    attacker_hps,
    attacker_max,
    state.weather,
    attacker_status,
    atk_eff.ability,
    dmg,
    defender_drain_seen,
    field=state.field,
    attacker_grounded~,
    attacker_type1=atk_eff.pokemon.type1,
    attacker_type2=atk_eff.pokemon.type2,
  )
  // Stage 9 (LeechSeed planting): `apply_healing` は attacker 側のバッファ
  // (HP / status) しか書き換えられない設計だが、LeechSeed は defender 側の
  // フラグを立てる必要があるため専用パスとして外出ししている。判定:
  //   - mv.healing == Some(LeechSeed) のときのみ発火
  //   - defender が くさタイプ (mega 後 effective type) なら失敗
  //   - すでに seeded な相手にもう一度撃っても観測上 no-op (true 上書きは無害)
  //   - Magic Guard は植え付け自体は許容する (EOT tick 側で 0 化される)
  // attacker_is_me=true (= 自分が技を撃った) なら opp 側 = opp_leech_seeded、
  // false なら my 側 = my_leech_seeded を書き換える。defender の mega 状態は
  // 撃った側から見た相手側 megaed 配列を参照する。
  match mv.healing {
    Some(@model.LeechSeed) => {
      let def_megaed = if attacker_is_me {
        state.opp_megaed[defender_active]
      } else {
        state.my_megaed[defender_active]
      }
      let defender_eff = effective_combatant(
        defender_team[defender_active],
        def_megaed,
      )
      let is_grass = defender_eff.pokemon.type1 == "くさ" ||
        defender_eff.pokemon.type2 == "くさ"
      if !is_grass {
        // Defensive: legacy test fixtures may size leech_seeded shorter than
        // the team. Out-of-bounds slots are treated as no-op (the cache key
        // / state ignores them entirely).
        if attacker_is_me {
          if defender_active < opp_leech_seeded.length() {
            opp_leech_seeded[defender_active] = true
          }
        } else if defender_active < my_leech_seeded.length() {
          my_leech_seeded[defender_active] = true
        }
      }
    }
    // Stage 10 (PainSplit / いたみわけ): `apply_healing` は attacker 側 HP
    // バッファしか書けない設計のため LeechSeed と同じく外出しで処理する。
    // 双方の現 HP を合算し floor 除算で avg を作り、各側 max_hp で independent
    // にクランプする (asymmetric max への対応)。my_hps / opp_hps は本関数
    // 冒頭で copy-on-write 済みなので、ここで直接書き換えれば最終 state に
    // 反映される。defender_max は defender_team[defender_active] から
    // combatant_max_hp で取得し、attacker_max は外で計算済みの値を流用する。
    //
    // fainted defender (HP=0) への PainSplit は mainline では失敗扱いだが、
    // 本 PR では alive_actions が ひんし を action 候補から外すため通常の
    // ゲーム木では到達しない。テスト都合で直接呼んだときの挙動を pin する
    // (= 失敗扱いではなく avg=attacker_cur/2 で素直に動く)。重複ガードは
    // 入れない (= alive_actions 側で担保)。
    Some(@model.PainSplit) => {
      let defender_max = combatant_max_hp(defender_team[defender_active])
      let attacker_cur = attacker_hps[attacker_active]
      let defender_cur = defender_hps[defender_active]
      let avg = (attacker_cur + defender_cur) / 2
      let new_attacker = if avg > attacker_max { attacker_max } else { avg }
      let new_defender = if avg > defender_max { defender_max } else { avg }
      attacker_hps[attacker_active] = new_attacker
      defender_hps[defender_active] = new_defender
    }
    // Stage 11 (Wish / ねがいごと): attacker 側の wish_turns を 2 にセット。
    // 既に pending な wish_turns があっても上書きする (Gen5+ 仕様: 重ね掛け
    // 不可、後着優先)。`apply_healing` のシグネチャは wish_turns を取らない
    // ため、LeechSeed / PainSplit と同じく専用パスで処理する。発動は EOT 側
    // (`apply_eot` の wish-trigger ブロック) で行う。set 値 2 は「EOT を 2 回
    // 経て発火」の tick 残数。詳しいタイミング契約は struct definition の
    // wish_turns docstring を参照。
    //
    // attacker_is_me=true なら my_wish_turns、false なら opp_wish_turns を
    // 書き換える。pkdx single battle は active が常に 1 つなので per-side
    // scalar で十分 (長さ 1 の per-active-slot 配列と観測上等価)。
    Some(@model.Wish) =>
      if attacker_is_me {
        my_wish_turns = 2
      } else {
        opp_wish_turns = 2
      }
    _ => ()
  }
  // Stage 2 (Protean / Libero): へんげんじざい / リベロ は技を撃った瞬間に
  // 使用者をその技のタイプ 1 つに変える。記録は attacker 側 (LeechSeed が
  // defender 側だったのと対照的) の `*_protean_locked[active]` に `mv.type_`
  // を書き込む。発動条件:
  //   - ability が へんげんじざい / リベロ
  //   - tera_type == "" (テラスタル中は型固定で Protean 非発動)
  //   - 当該 slot が未ロック ("") — once per switch-in。既にロック済みなら
  //     何度撃っても最初のタイプのまま (再変化しない)
  //   - カテゴリゲートなし: Status 技でも発動する
  // ダメージ計算は本フックより前に走るため、発動技自身のダメージは pre-lock
  // 状態で計算済み。ここで記録するロックは「次手以降」の damage / type-chart に
  // 効く。記録値は解決後の技タイプ (`protean_lock_type`) で variant 非依存なので、
  // `apply_damage_variants_fanout` から variant ごとに呼ばれても全 leaf が同一値に
  // 収束する。命中外れは `with_miss_self_loss` / `partial_act_with_miss_protean`。
  //
  // Stage 5: 発動判定は base ability ではなく **mega 後の実効特性** (`atk_eff`)
  // を見る。base げきりゅう → mega へんげんじざい のように mega で初めて Protean
  // を得る個体でも正しく発動を記録するため。`atk_eff` は上で grounded 判定用に
  // `effective_combatant(_, atk_is_mega)` で解決済み (mega 解決のみ・protean
  // override なしなので ability は base/mega いずれも正しく出る)。tera 判定も
  // `atk_eff.tera_type` で統一する (effective_combatant は tera_type を変えない
  // ので atk.tera_type と等価だが、実効 combatant 経由で一貫させる)。
  let attacker_protean = if attacker_is_me {
    my_protean_locked
  } else {
    opp_protean_locked
  }
  if attacker_active < attacker_team.length() {
    record_protean_on_use(
      atk_eff, attacker_protean, attacker_active, mv, state.weather,
    )
  }
  if mv.self_ko {
    attacker_hps[attacker_active] = 0
  }
  if mv.recharge && attacker_hps[attacker_active] > 0 {
    attacker_must_recharge[attacker_active] = true
  }
  // しろいハーブ: 技の効果 (相手ダウン / 自己ダウン / まけんき・かちき の反応) の後に
  // 両 active を判定する。自己ダウンで負になった技の使用者も、ここで解除される。
  // self_ko 後に判定するので、技で ひんし になった所持者は消費されない。
  let attacker_item_consumed = if attacker_is_me {
    my_item_consumed
  } else {
    opp_item_consumed
  }
  let defender_item_consumed = if attacker_is_me {
    opp_item_consumed
  } else {
    my_item_consumed
  }
  if state.stat_herb_live != 0 {
    if attacker_is_me {
      copy_rises_both(
        before_attacker,
        attacker_ranks,
        attacker_team,
        attacker_active,
        attacker_hps,
        attacker_item_consumed,
        before_defender,
        defender_ranks,
        defender_team,
        defender_active,
        defender_hps,
        defender_item_consumed,
      )
    } else {
      copy_rises_both(
        before_defender,
        defender_ranks,
        defender_team,
        defender_active,
        defender_hps,
        defender_item_consumed,
        before_attacker,
        attacker_ranks,
        attacker_team,
        attacker_active,
        attacker_hps,
        attacker_item_consumed,
      )
    }
  }
  apply_held_item_stat_reset(
    attacker_team,
    attacker_active,
    attacker_hps,
    attacker_ranks,
    attacker_item_consumed,
  )
  apply_held_item_stat_reset(
    defender_team,
    defender_active,
    defender_hps,
    defender_ranks,
    defender_item_consumed,
  )
  // Stage 5 (healing-moves plan): 天候設定技 (にほんばれ / あまごい /
  // すなあらし / ゆきげしき) の効果を state に反映する。`mv.weather_set` が
  // `Some(w)` なら weather と weather_turns_left を上書き、`None` なら維持。
  // Gen9 base の 5 ターン (天候石なし) を本段階では固定値とし、天候石による
  // 8 ターン延長は後続 PR で `Pokemon.item` から派生させる。HP に対する damage
  // はそもそも status カテゴリの技なので変化しない (apply_healing 直後でも HP
  // は不変)。天候設定の上書きは self_ko / recharge と独立 (じばく + 天候設定の
  // 同居技は本家に存在しないが、ある場合は self_ko 後に weather を書き換える
  // 順序で問題なし — 天候はサイド非依存のグローバル state)。
  let (new_weather, new_weather_turns) = match mv.weather_set {
    Some(w) => (w, 5)
    None => (state.weather, state.weather_turns_left)
  }
  // Stage E (field-setting moves): エレキ / グラス / ミスト / サイコフィールド
  // の効果を state に反映する。`mv.field_set` が `Some(f)` なら field と
  // field_turns_left を上書き、`None` なら維持。Gen9 base の 5 ターン (Terrain
  // Extender なし) を本段階では固定値とし、Terrain Extender (8 ターン延長) は
  // 後続 PR で `Pokemon.item` から派生させる。weather_set と完全に対称な
  // 構造で、weather と同様に side 非依存のグローバル state。同じ field を
  // 撃ち直すと field_turns_left は 5 にリセット (later-wins、weather と同じ
  // semantics)。
  let (new_field, new_field_turns) = match mv.field_set {
    Some(f) => (f, 5)
    None => (state.field, state.field_turns_left)
  }
  {
    ..state,
    my_hps,
    opp_hps,
    my_ranks,
    opp_ranks,
    my_item_consumed,
    opp_item_consumed,
    my_must_recharge,
    opp_must_recharge,
    my_status,
    opp_status,
    weather: new_weather,
    weather_turns_left: new_weather_turns,
    my_leech_seeded,
    opp_leech_seeded,
    my_protean_locked,
    opp_protean_locked,
    my_wish_turns,
    opp_wish_turns,
    field: new_field,
    field_turns_left: new_field_turns,
  }
}

///|
/// Type Protean / Libero would lock to, or `""` when the ability does not
/// change the user.
///
/// Champions `TOKUSEIINFO_SYN_168` / `_236`: "Changes the Pokémon’s type to
/// the type of the move it’s about to use. This works only once per time the
/// Pokémon enters battle." The type is the move's resolved type (Weather Ball
/// via `resolve_effective_move_type`, then skin). A user that is already
/// exactly that single type does not change, so the once-per-entry is not
/// consumed (Showdown `getTypes().join() !== type` inside `onPrepareHit`).
fn protean_lock_type(
  atk_eff : Combatant,
  mv : @model.Move,
  weather : @model.Weather,
) -> String {
  if atk_eff.tera_type != "" {
    return ""
  }
  if atk_eff.ability != "へんげんじざい" && atk_eff.ability != "リベロ" {
    return ""
  }
  let t = @damage.resolve_effective_move_type(mv, weather, atk_eff.ability)
  if t == "" {
    return ""
  }
  let type2 = atk_eff.pokemon.type2
  let already_single = atk_eff.pokemon.type1 == t && (type2 == "" || type2 == t)
  if already_single {
    ""
  } else {
    t
  }
}

///|
/// Protean / Libero: the user's type becomes the resolved type of the move it
/// is about to use, once per switch-in (`locked[active]` keeps the first
/// type). `atk_eff` is the effective combatant (mega-resolved); a
/// Terastallized user keeps its type. Shared by the hit, absorb, immune, and
/// accuracy-miss paths: Showdown runs `PrepareHit` before `TryHit` and
/// Accuracy, so a miss still sets the lock.
fn record_protean_on_use(
  atk_eff : Combatant,
  locked : Array[String],
  attacker_active : Int,
  mv : @model.Move,
  weather : @model.Weather,
) -> Unit {
  if attacker_active < 0 ||
    attacker_active >= locked.length() ||
    locked[attacker_active] != "" {
    return
  }
  let t = protean_lock_type(atk_eff, mv, weather)
  if t != "" {
    locked[attacker_active] = t
  }
}

///|
/// Whether an accuracy miss would write a new Protean / Libero lock.
///
/// False when the slot is already locked, Terastallized, not Protean / Libero,
/// or already exactly the move's resolved type. Callers must then keep the
/// pre-change transition: one `partial_act_outcomes`, with no speed-order
/// split. Splitting two identical orders changes a cell by 1 ULP and moves
/// the selection simplex off the previous vertex.
fn protean_miss_would_lock(
  state : SwitchingGameState,
  user_is_me : Bool,
  user_slot : Int,
  user_team : Array[Combatant],
  mv : @model.Move,
) -> Bool {
  if user_slot < 0 || user_slot >= user_team.length() {
    return false
  }
  let locked = if user_is_me {
    state.my_protean_locked
  } else {
    state.opp_protean_locked
  }
  if user_slot >= locked.length() || locked[user_slot] != "" {
    return false
  }
  let megaed = if user_is_me { state.my_megaed } else { state.opp_megaed }
  let is_mega = user_slot < megaed.length() && megaed[user_slot]
  protean_lock_type(
    effective_combatant(user_team[user_slot], is_mega),
    mv,
    state.weather,
  ) != ""
}

///|
/// Record Protean / Libero on `state` for a move the user is about to use
/// (including an accuracy miss). Mega-resolved ability and types. Returns
/// `state` unchanged when the ability does not fire.
fn with_protean_on_use_state(
  state : SwitchingGameState,
  user_is_me : Bool,
  user_slot : Int,
  user_team : Array[Combatant],
  mv : @model.Move,
) -> SwitchingGameState {
  if user_slot < 0 || user_slot >= user_team.length() {
    return state
  }
  let my_protean_locked = state.my_protean_locked.copy()
  let opp_protean_locked = state.opp_protean_locked.copy()
  let locked = if user_is_me {
    my_protean_locked
  } else {
    opp_protean_locked
  }
  let megaed = if user_is_me { state.my_megaed } else { state.opp_megaed }
  let is_mega = user_slot < megaed.length() && megaed[user_slot]
  record_protean_on_use(
    effective_combatant(user_team[user_slot], is_mega),
    locked,
    user_slot,
    mv,
    state.weather,
  )
  { ..state, my_protean_locked, opp_protean_locked }
}

///|
/// The ability that acts for the holder at `slot`: the mega-resolved ability
/// when that slot has mega-evolved, otherwise the raw ability (the convention
/// `with_post_hit_effects` uses for the defender).
fn holder_ability_of(
  state : SwitchingGameState,
  holder_is_me : Bool,
  slot : Int,
  holder_team : Array[Combatant],
) -> String {
  let megaed = if holder_is_me { state.my_megaed } else { state.opp_megaed }
  if slot < megaed.length() && megaed[slot] {
    effective_combatant(holder_team[slot], true).ability
  } else {
    holder_team[slot].ability
  }
}

///|
/// Mega for this hit: already mega-evolved, or the side megas at the start of
/// this turn. `attempt_accuracy` runs before `turn_start_mega` writes the flag,
/// so the this-turn trigger has to be passed in. Fanout runs after the flag is
/// set and can leave the trigger false.
fn slot_mega_for_hit(
  megaed : Array[Bool],
  slot : Int,
  mega_trigger : Bool,
) -> Bool {
  mega_trigger || (slot >= 0 && slot < megaed.length() && megaed[slot])
}

///|
/// Protean lock seen by this hit. `resolve_moves` clears the lock whenever the
/// slot is on mega stats this turn (`*_mega_now`, already megaed or triggered),
/// before damage. The accuracy check uses the same view.
fn protean_for_hit(
  locked : Array[String],
  slot : Int,
  is_mega : Bool,
) -> String {
  if is_mega {
    ""
  } else if slot >= 0 && slot < locked.length() {
    locked[slot]
  } else {
    ""
  }
}

///|
/// Attacker and defender as the hit resolves them: post-mega ability and types,
/// then the Protean override (cleared when that side is mega this turn).
fn effective_hit_pair(
  state : SwitchingGameState,
  attacker_is_me : Bool,
  attacker_slot : Int,
  defender_slot : Int,
  attacker_team : Array[Combatant],
  defender_team : Array[Combatant],
  attacker_mega_trigger : Bool,
  defender_mega_trigger : Bool,
) -> (Combatant, Combatant)? {
  if attacker_slot < 0 ||
    attacker_slot >= attacker_team.length() ||
    defender_slot < 0 ||
    defender_slot >= defender_team.length() {
    return None
  }
  let atk_megaed = if attacker_is_me {
    state.my_megaed
  } else {
    state.opp_megaed
  }
  let def_megaed = if attacker_is_me {
    state.opp_megaed
  } else {
    state.my_megaed
  }
  let atk_locked = if attacker_is_me {
    state.my_protean_locked
  } else {
    state.opp_protean_locked
  }
  let def_locked = if attacker_is_me {
    state.opp_protean_locked
  } else {
    state.my_protean_locked
  }
  let atk_mega = slot_mega_for_hit(
    atk_megaed, attacker_slot, attacker_mega_trigger,
  )
  let def_mega = slot_mega_for_hit(
    def_megaed, defender_slot, defender_mega_trigger,
  )
  let atk = effective_combatant(
    attacker_team[attacker_slot],
    atk_mega,
    protean_locked=protean_for_hit(atk_locked, attacker_slot, atk_mega),
  )
  let def0 = effective_combatant(
    defender_team[defender_slot],
    def_mega,
    protean_locked=protean_for_hit(def_locked, defender_slot, def_mega),
  )
  Some((atk, defender_for_mold_breaker(atk, def0)))
}

///|
/// Absorb check: does the defender at `defender_slot` absorb `mv` from the
/// attacker at `attacker_slot`? Both sides are
/// `effective_hit_pair` (post-mega ability and types, Protean override). The
/// move type is the same pre-immunity chain the engine uses
/// (`resolve_effective_move_type`). Covers damaging and status moves alike,
/// since Showdown's `onTryHit` runs for both.
fn move_absorbed_by_holder(
  state : SwitchingGameState,
  attacker_is_me : Bool,
  attacker_slot : Int,
  defender_slot : Int,
  attacker_team : Array[Combatant],
  defender_team : Array[Combatant],
  mv : @model.Move,
  attacker_mega_trigger? : Bool = false,
  defender_mega_trigger? : Bool = false,
) -> Bool {
  match effective_hit_pair(
    state,
    attacker_is_me,
    attacker_slot,
    defender_slot,
    attacker_team,
    defender_team,
    attacker_mega_trigger,
    defender_mega_trigger,
  ) {
    None => false
    Some((atk_eff, def_eff)) => {
      let move_type = @damage.resolve_effective_move_type(
        mv,
        state.weather,
        atk_eff.ability,
      )
      ability_absorbs_move(def_eff.ability, mv.name, move_type)
    }
  }
}

///|
/// 変化技が、実効の受け手に効かない。命中しても外れても結果が同じなので
/// 命中分岐を作らない。`atk` と `def` はメガと Protean を解決済み。
///
/// 吸収は false。回復と上昇は吸収経路に残す (Showdown の TryHit は
/// TryImmunity より前)。無効の中身は新しい表を持たず、次をそのまま呼ぶ。
/// - `prankster_status_blocked` (あく)
/// - `powder_move_blocked` (粉技のくさタイプ / ぼうじん)
/// - `immune_to_status` と `ability_blocks_status`
/// - こおりだけ `ability_blocks_freeze` と はれ
///   (`secondary_blocked_by_holder` と同じ条件)
/// - でんじは だけ `move_effectiveness_slots_x4` の 0 倍。じめんは
///   `immune_to_status` のまひに入らない (にらみつけるは当たる)。
///   Showdown で変化技の `ignoreImmunity: false` はでんじはだけ。
///
/// どくタイプが使うどくどくの必中、フィールド、すでに状態異常の相手、
/// ぼうじんゴーグルはここでは見ない。
fn status_move_fails_on_foe(
  atk : Combatant,
  mv : @model.Move,
  def : Combatant,
  weather : @model.Weather,
  field? : @model.Field = @model.Field::None,
) -> Bool {
  if mv.category != @model.Status {
    return false
  }
  let move_type = @damage.resolve_effective_move_type(mv, weather, atk.ability)
  if ability_absorbs_move(def.ability, mv.name, move_type) {
    return false
  }
  if prankster_status_blocked(atk, false, mv, def, false, "") {
    return true
  }
  // 粉は TryHit (吸収) の後。くさタイプとぼうじんだけ。道具は見ない。
  if powder_move_blocked(
    mv.name,
    def.pokemon.type1,
    def.pokemon.type2,
    def.ability,
  ) {
    return true
  }
  if mv.name == "でんじは" {
    let (e1, e2) = @damage.move_effectiveness_slots_x4(
      mv.name,
      move_type,
      def.pokemon.type1,
      def.pokemon.type2,
    )
    if e1 == 0 || e2 == 0 {
      return true
    }
  }
  if pure_confusion_move_blocked(atk.ability, def, field, mv) {
    return true
  }
  match mv.status_effect {
    None => false
    Some((kind, chance)) => {
      if chance <= 0 {
        return false
      }
      if @model.immune_to_status(kind, def.pokemon.type1, def.pokemon.type2) {
        return true
      }
      if ability_blocks_status(
        def.ability,
        kind,
        weather~,
        type1=def.pokemon.type1,
        type2=def.pokemon.type2,
        self_inflicted=false,
      ) {
        return true
      }
      kind == @model.FreezeKind &&
      (weather == @model.Weather::Sun || ability_blocks_freeze(def.ability))
    }
  }
}

///|
/// Showdown runs TryHit (absorb abilities), TypeImmunity, and TryImmunity
/// before Accuracy. A move that is absorbed, a damaging move the effective
/// defender is immune to, or a status move `status_move_fails_on_foe` rejects,
/// has no miss branch. Other status moves still roll accuracy: the damage
/// pipeline does not treat `power <= 0` as the immune sentinel, and forcing
/// accuracy to 100 would make でんじは paralyze じめん.
fn move_skips_accuracy(
  state : SwitchingGameState,
  attacker_is_me : Bool,
  attacker_slot : Int,
  defender_slot : Int,
  attacker_team : Array[Combatant],
  defender_team : Array[Combatant],
  mv : @model.Move,
  attacker_mega_trigger : Bool,
  defender_mega_trigger : Bool,
) -> Bool {
  // waza.json の accuracy 101 は必中。101/100 は命中枝が 1.01 になるので、
  // ほろびのうたとみがわりだけ 100 扱いにする。他の技の命中は変えない。
  if is_perish_song(mv.name) || is_substitute_move(mv.name) {
    return true
  }
  match effective_hit_pair(
    state,
    attacker_is_me,
    attacker_slot,
    defender_slot,
    attacker_team,
    defender_team,
    attacker_mega_trigger,
    defender_mega_trigger,
  ) {
    None => false
    Some((atk_eff, def_eff)) => {
      let move_type = @damage.resolve_effective_move_type(
        mv,
        state.weather,
        atk_eff.ability,
      )
      ability_absorbs_move(def_eff.ability, mv.name, move_type) ||
      damaging_move_immune(
        def_eff.ability,
        mv.name,
        move_type,
        mv.power,
        def_eff.pokemon.type1,
        def_eff.pokemon.type2,
      ) ||
      status_move_fails_on_foe(
        atk_eff, mv, def_eff, state.weather, field=state.field,
      )
    }
  }
}

///|
/// State transition for an absorbed move (`move_absorbed_by_holder` is true).
/// The move never reaches the holder, so no damage, status, self or opponent
/// stat effect, recoil, drain, recharge, self-KO, or contact / item proc happens.
/// The holder gets `ability_absorb_boost` (capped at +6 by `clamp_rank_for`)
/// and `absorb_healed_hp` (1/4 max HP, capped). A fainted holder gains neither.
/// サンダーダイブ still crashes: `onTryHit` returning null is a MoveFail, so
/// `with_crash_damage` runs after the absorb (identity for every other move).
/// The attacker's Protean / Libero lock is still recorded.
fn with_absorb_effects(
  state : SwitchingGameState,
  attacker_is_me : Bool,
  attacker_slot : Int,
  defender_slot : Int,
  attacker_team : Array[Combatant],
  defender_team : Array[Combatant],
  mv : @model.Move,
) -> SwitchingGameState {
  let my_ranks = state.my_ranks.copy()
  let opp_ranks = state.opp_ranks.copy()
  let my_hps = state.my_hps.copy()
  let opp_hps = state.opp_hps.copy()
  let holder_is_me = !attacker_is_me
  let holder_ability = holder_ability_of(
    state,
    holder_is_me,
    defender_slot,
    defender_team,
  )
  let holder_ranks = if holder_is_me { my_ranks } else { opp_ranks }
  let holder_hps = if holder_is_me { my_hps } else { opp_hps }
  // A holder that has already fainted is not a valid target (Showdown fails
  // the move before `onTryHit`), so it gains no boost and no heal.
  let holder_alive = defender_slot < holder_hps.length() &&
    holder_hps[defender_slot] > 0
  let before_holder = stage_snapshot(state.stat_herb_live, holder_ranks)
  if holder_alive && defender_slot < defender_team.length() {
    match ability_absorb_boost(holder_ability) {
      Some((stat, delta)) =>
        apply_self_stage_delta(holder_ranks, holder_ability, stat, delta)
      None => ()
    }
    let megaed = if holder_is_me { state.my_megaed } else { state.opp_megaed }
    let is_mega = defender_slot < megaed.length() && megaed[defender_slot]
    let max_hp = combatant_max_hp(
      effective_combatant(defender_team[defender_slot], is_mega),
    )
    holder_hps[defender_slot] = absorb_healed_hp(
      holder_ability,
      holder_hps[defender_slot],
      max_hp,
    )
  }
  // もらいび状態は生存中の吸収でのみ付く。瀕死には技が通らない。
  // こおりはダメージを受けたときだけ解ける (help_syn `help_11_04_01`)。吸収は
  // ダメージ 0 なので解かず、状態だけ付ける。
  let my_flash_fire = if holder_alive && holder_ability == "もらいび" && holder_is_me {
    with_flash_fire_lit(state.my_flash_fire, defender_slot)
  } else {
    state.my_flash_fire
  }
  let opp_flash_fire = if holder_alive &&
    holder_ability == "もらいび" &&
    !holder_is_me {
    with_flash_fire_lit(state.opp_flash_fire, defender_slot)
  } else {
    state.opp_flash_fire
  }
  let my_protean_locked = state.my_protean_locked.copy()
  let opp_protean_locked = state.opp_protean_locked.copy()
  let attacker_protean = if attacker_is_me {
    my_protean_locked
  } else {
    opp_protean_locked
  }
  if attacker_slot < attacker_team.length() {
    let atk_megaed = if attacker_is_me {
      state.my_megaed
    } else {
      state.opp_megaed
    }
    let atk_is_mega = attacker_slot < atk_megaed.length() &&
      atk_megaed[attacker_slot]
    record_protean_on_use(
      effective_combatant(attacker_team[attacker_slot], atk_is_mega),
      attacker_protean,
      attacker_slot,
      mv,
      state.weather,
    )
  }
  let mut my_item_consumed = state.my_item_consumed
  let mut opp_item_consumed = state.opp_item_consumed
  if state.stat_herb_live != 0 {
    let deltas = positive_stage_deltas(before_holder, holder_ranks)
    if deltas.length() > 0 {
      my_item_consumed = state.my_item_consumed.copy()
      opp_item_consumed = state.opp_item_consumed.copy()
      let atk_ranks = if attacker_is_me { my_ranks } else { opp_ranks }
      let atk_hps = if attacker_is_me { my_hps } else { opp_hps }
      let atk_consumed = if attacker_is_me {
        my_item_consumed
      } else {
        opp_item_consumed
      }
      let atk_ability = if attacker_slot >= 0 && attacker_slot < attacker_team.length() {
        attacker_team[attacker_slot].ability
      } else {
        ""
      }
      let _ = try_mirror_copy(
        attacker_team,
        attacker_slot,
        atk_hps,
        atk_ranks,
        atk_consumed,
        atk_ability,
        deltas,
      )
    }
  }
  let absorbed = {
    ..state,
    my_ranks,
    opp_ranks,
    my_hps,
    opp_hps,
    my_protean_locked,
    opp_protean_locked,
    my_flash_fire,
    opp_flash_fire,
    my_item_consumed,
    opp_item_consumed,
  }
  // onTryHit null still MoveFails, so サンダーダイブ crashes. Other moves are
  // unchanged (`with_crash_damage` is identity when `is_crash_move` is false).
  with_crash_damage(
    absorbed, attacker_is_me, attacker_slot, attacker_team, mv,
  )
}

///|
/// State transition for an immune leg (type or ability immunity; the
/// `hits_count = 0` sentinel from `compute_damage_variants`). Showdown fails
/// the move before `spreadMoveHit`: `hitStepTypeImmunity` / `TryHit` remove the
/// target (battle-actions.ts:705-727), so `runMoveEffects`, `selfDrops` and the
/// recoil in `hitStepMoveHitLoop` never run. What still happens:
///
///   - `selfdestruct: 'always'` (じばく / だいばくはつ = `mv.self_ko`): the user
///     faints in `useMove` before the target steps (battle-actions.ts:564-566).
///   - Protean / Libero: `PrepareHit` runs before the steps (:652-654), so the
///     lock is still recorded.
///
/// Not applied: self and opponent stat effects, recoil, healing / drain,
/// `mustrecharge` (self volatile), self-switch, status, contact and item procs,
/// and the post-move White Herb check (see payoff_semantics.md). `self_ko` is
/// the only self-KO flag in `move_meta`, so `ifHit` self-faint moves (e.g.
/// Memento, Final Gambit) are never reached here.
fn with_immune_effects(
  state : SwitchingGameState,
  attacker_is_me : Bool,
  attacker_slot : Int,
  attacker_team : Array[Combatant],
  mv : @model.Move,
) -> SwitchingGameState {
  let my_hps = state.my_hps.copy()
  let opp_hps = state.opp_hps.copy()
  let my_protean_locked = state.my_protean_locked.copy()
  let opp_protean_locked = state.opp_protean_locked.copy()
  let attacker_hps = if attacker_is_me { my_hps } else { opp_hps }
  let attacker_protean = if attacker_is_me {
    my_protean_locked
  } else {
    opp_protean_locked
  }
  if attacker_slot < attacker_team.length() {
    let atk_megaed = if attacker_is_me {
      state.my_megaed
    } else {
      state.opp_megaed
    }
    let atk_is_mega = attacker_slot < atk_megaed.length() &&
      atk_megaed[attacker_slot]
    record_protean_on_use(
      effective_combatant(attacker_team[attacker_slot], atk_is_mega),
      attacker_protean,
      attacker_slot,
      mv,
      state.weather,
    )
  }
  if mv.self_ko && attacker_slot < attacker_hps.length() {
    attacker_hps[attacker_slot] = 0
  }
  { ..state, my_hps, opp_hps, my_protean_locked, opp_protean_locked }
}

///|
fn clamp_zero(x : Int) -> Int {
  if x > 0 {
    x
  } else {
    0
  }
}

///|
/// Apply `mv.stat_effects` in-place, routing each entry to either the
/// attacker's or the defender's rank array by its `target` field.
///
/// - `target = 0` → self (attacker). Always applied.
/// - `target = 1` → opp (defender). Skipped when `opp_alive` is `false`
///   (a hit that fainted the target doesn't land a rank drop).
/// Other target values are ignored for forward-compat.
///
/// `attacker_ability~` / `defender_ability~` feed the あまのじゃく (Contrary)
/// check: when the entry's holder (attacker for `target=0`, defender for
/// `target=1`) has an ability for which `ability_reverses_stat_changes` is
/// true, the delta's sign is flipped before clamping. Both arguments are
/// required (no default) so every call site states which abilities it
/// resolved — non-Contrary inputs are bit-identical to the pre-Contrary
/// behaviour. `defender_ability~` also feeds まけんき / かちき: a drop that
/// lands on such a holder (`target=1`, `delta < 0` after the Contrary flip)
/// goes through `apply_opp_stat_drop`. Each stat that landed reacts once
/// (`apply_opp_drop_reaction`), after all of the move's drops are applied:
/// くすぐる / なみだめ react twice when both stats land, and repeated entries
/// for one stat react once. Because the reactions run last, a drop is judged
/// against the rank at the start of the move, as Showdown's `boost()` does (it
/// caps the whole table first): a stat already at -6 does not drop even if a
/// reaction lifted it earlier in the same move. Self drops (`target=0`) never
/// react.
///
/// Delta is added and clamped via `clamp_rank_for` against the holder's
/// ability: `[-2, +2]` for ordinary holders, `[-6, +6]` for まけんき / かちき.
///
/// An opponent-inflicted drop (`target=1`, `delta<0` after the flip) is first
/// checked against the holder's block (`ability_blocks_opp_stat_drop`:
/// クリアボディ / しろいけむり / メタルプロテクト on every stat, かいりきバサミ on
/// Attack only, はとむね on Defense only, フラワーベール on every stat only when
/// `defender_type1` / `defender_type2` is くさ). A blocked drop changes neither the
/// rank nor the reaction (`landed` stays false), as Showdown's `onTryBoost`
/// removes it before `AfterEachBoost` runs. Self drops (`target=0`) are never
/// blocked. Absorb boosts (そうしょく / ひらいしん) are raises on a different
/// path and do not set `landed`. `defender_type*` default to `""`; only the
/// フラワーベール arm reads them, so other abilities stay on the previous branch.
fn apply_stat_effects(
  self_ranks : Array[Int],
  opp_ranks : Array[Int],
  opp_alive : Bool,
  mv : @model.Move,
  attacker_ability~ : String,
  defender_ability~ : String,
  defender_type1? : String = "",
  defender_type2? : String = "",
) -> Unit {
  // 相手ダウンは全エントリを適用してから、実際に下がった能力ごとに反応を 1 回ずつ行う。
  // 反応は opp_ranks (= 所持者の ranks) にしか書かず、自己ダウン (self_ranks) とは独立。
  // landed[stat] は相手の能力 stat が実際に下がったことを表す (重複エントリは 1 回)。
  let landed : Array[Bool] = Array::make(opp_ranks.length(), false)
  for eff in mv.stat_effects {
    let (ranks, holder_ability) = if eff.target == 0 {
      (self_ranks, attacker_ability)
    } else if eff.target == 1 && opp_alive {
      (opp_ranks, defender_ability)
    } else {
      continue
    }
    if eff.stat >= 0 && eff.stat < ranks.length() {
      let delta = self_stage_delta(holder_ability, eff.delta)
      if eff.target == 1 && delta < 0 {
        if !ability_blocks_opp_stat_drop(
          holder_ability,
          eff.stat,
          type1=defender_type1,
          type2=defender_type2,
        ) &&
          apply_opp_stat_drop(holder_ability, ranks, eff.stat, delta) {
          landed[eff.stat] = true
        }
      } else {
        apply_self_stage_delta(ranks, holder_ability, eff.stat, eff.delta)
      }
    }
  }
  for stat in 0..<landed.length() {
    if landed[stat] {
      apply_opp_drop_reaction(defender_ability, opp_ranks)
    }
  }
}

///|
/// Apply recoil HP loss to the attacker based on damage dealt. No-op when
/// `mv.recoil_num == 0` or `dmg <= 0`. Enforces a minimum of 1 HP loss for
/// any recoil move that actually landed (matches mainline behaviour on tiny
/// damage values), and clamps attacker HP at 0.
fn apply_recoil(
  attacker_hps : Array[Int],
  attacker_active : Int,
  mv : @model.Move,
  dmg : Int,
) -> Unit {
  if mv.recoil_num <= 0 || dmg <= 0 {
    return
  }
  let raw = dmg * mv.recoil_num / mv.recoil_den
  let recoil = if raw < 1 { 1 } else { raw }
  attacker_hps[attacker_active] = clamp_zero(
    attacker_hps[attacker_active] - recoil,
  )
}

///|
/// Workspace-mutating post-hit side effects (legacy attack-site helper).
///
/// As of Phase 2-E (#91) the production attack sites use `with_post_hit_-
/// effects` (immutable, per-variant) — but white-box tests and Monte Carlo
/// helpers still call this entry point directly to verify the underlying
/// recoil / self_ko / recharge / stat_effects ordering against a workspace
/// mutation. Keeping it preserves the semantic contract for both layers.
///
/// Order (deliberate — changing it alters observable behaviour):
///   1. opp-target `stat_effects` (gated on opp_alive)
///   2. self-target `stat_effects`
///   3. recoil (attacker HP loss; minimum 1 HP for any landed recoil hit)
///   4. self_ko (attacker HP forced to 0, regardless of `dmg`)
///   5. recharge (set only if attacker is still alive after 3 & 4)
///
/// `attacker_ability~` / `defender_ability~` thread the あまのじゃく
/// (Contrary) check into `apply_stat_effects` (see there); pass `""` for
/// ability-less fixtures to keep the legacy behaviour bit-identical.
///
/// `pub` purely so the lib build sees it as exported; production sites
/// have moved to `with_post_hit_effects`, leaving only white-box tests
/// as callers — which the lib check would otherwise flag as unused.
pub fn resolve_post_hit_effects(
  attacker_hps : Array[Int],
  attacker_active : Int,
  attacker_ranks : Array[Int],
  defender_hps : Array[Int],
  defender_active : Int,
  defender_ranks : Array[Int],
  attacker_must_recharge : Array[Bool],
  mv : @model.Move,
  dmg : Int,
  attacker_ability~ : String,
  defender_ability~ : String,
  defender_type1? : String = "",
  defender_type2? : String = "",
) -> Unit {
  let opp_alive = defender_hps[defender_active] > 0
  apply_stat_effects(
    attacker_ranks,
    defender_ranks,
    opp_alive,
    mv,
    attacker_ability~,
    defender_ability~,
    defender_type1~,
    defender_type2~,
  )
  apply_acc_eva_effects(
    attacker_ranks,
    defender_ranks,
    opp_alive,
    mv,
    attacker_ability,
    defender_ability,
    dmg,
    defender_type1~,
    defender_type2~,
  )
  apply_recoil(attacker_hps, attacker_active, mv, dmg)
  if mv.self_ko {
    attacker_hps[attacker_active] = 0
  }
  if mv.recharge && attacker_hps[attacker_active] > 0 {
    attacker_must_recharge[attacker_active] = true
  }
}
