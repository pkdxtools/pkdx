///|
/// Pkdx-side wrapper around `@nash.solve_zero_sum` with approximate-Nash
/// fallbacks.
///
/// CLI-bound only: recursive DP callsites in `switching_game_turn.mbt`
/// intentionally stay on `@nash.solve_zero_sum` directly — their per-node
/// value-cache semantics differ and the silent-degrade behavior is tracked
/// separately via `silent_dp_fallback_count` (Stage 3).
///
/// Stage 1c: primary simplex with a two-step iterative fallback chain.
/// On `SimplexFailure` or `InconsistentGame`, retry with `fictitious_play`;
/// if its exploitability still exceeds `config.tol`, retry once more with
/// `mwu` (learning rate `η = sqrt(ln(max(rows,cols))/iterations)` per Freund
/// & Schapire). When both iterative learners exceed tol, raise
/// `NashFallbackExhausted` with the primary solver error and both observed
/// exploitabilities so the CLI can report how close each approximate solver
/// came.
///
/// A simplex result that returns without error is still checked
/// (`verify_simplex`) before it is used: the value must lie in the guaranteed
/// interval of the returned strategy pair and that interval must be narrow.
/// A result that fails the check takes the same fallback chain as an error,
/// but only after one repair attempt: the stabilised column LP of
/// `nash_repair.mbt`, accepted under the same check (see `repair_or_fallback`).
///
/// `InconsistentGame` is included because a finite zero-sum matrix game
/// always has a mixed equilibrium (von Neumann). nash-mbt raises it only
/// when the shift-and-normalize LP contradicts that fact — unbounded or
/// infeasible status, a non-positive LP sum, or a strategy with NaN / a
/// large negative weight. Those are numerical failures, same as an
/// iteration limit. Empty matrices and NaN/Inf never reach this function:
/// `FiniteMatrix::new` rejects them, and the CLI maps that to `InvalidJson`.

///|
pub(all) enum NashSolverPath {
  Simplex
  FictitiousPlay
  Mwu
} derive(Eq)

///|
pub extend NashSolverPath with Eq::{not_equal, equal}

///|
/// Manual Show impl so callers can `inspect` / interpolate solver paths
/// without dragging Debug requirements through transitive fields.
pub impl Show for NashSolverPath with output(self, logger) {
  match self {
    Simplex => logger.write_string("Simplex")
    FictitiousPlay => logger.write_string("FictitiousPlay")
    Mwu => logger.write_string("Mwu")
  }
}

///|
pub extend NashSolverPath with Show::{to_string, output}

///|
/// Tuning knobs for the fallback chain. `tol` is the exploitability tolerance
/// (winrate units) used to accept an approximate solution; `iterations` is the
/// per-solver iteration budget. Defaults are chosen for `pkdx select`-grade
/// matrices (few-dozen rows/cols, winrate-scaled payoffs).
pub(all) struct NashSolverConfig {
  tol : Double
  iterations : Int
}

///|
pub fn NashSolverConfig::default() -> NashSolverConfig {
  { tol: 0.05, iterations: 10000 }
}

///|
/// Result of a fallback solve. `solver_path` records which solver actually
/// produced the strategies, and `exploitability` is the `@nash.exploitability`
/// of `(row_strategy, col_strategy)` on `matrix`, measured for every path. The
/// simplex path is not exactly zero: it is the interval width of the verified
/// pair, which is within `verify_tolerance`.
pub(all) struct NashSolverResult {
  value : Double
  row_strategy : @nash.MixedStrategy
  col_strategy : @nash.MixedStrategy
  exploitability : Double
  solver_path : NashSolverPath
}

///|
/// JSON-stable lowercase tag for a solver path. Used by CLI emitters to
/// surface which fallback path was taken.
pub fn solver_path_string(p : NashSolverPath) -> String {
  match p {
    Simplex => "simplex"
    FictitiousPlay => "fictitious_play"
    Mwu => "mwu"
  }
}

///|
/// Try the `@nash.fictitious_play` fallback. Returns `Ok((p, q, expl))` when
/// the iterative solution lands within `tol` of the equilibrium; `Err(expl)`
/// carries the observed exploitability when the result is above tolerance, so
/// the caller can surface it via `NashFallbackExhausted` after escalating.
fn try_fictitious(
  matrix : @nash.FiniteMatrix,
  iterations : Int,
  tol : Double,
) -> Result[(@nash.MixedStrategy, @nash.MixedStrategy, Double), Double] {
  let (p, q) = @nash.fictitious_play(matrix, iterations)
  let expl = @nash.exploitability(matrix, p, q)
  if expl < tol {
    Ok((p, q, expl))
  } else {
    Err(expl)
  }
}

///|
/// Try the `@nash.mwu` (Multiplicative Weights Update) fallback. Same
/// `Ok((p, q, expl))` / `Err(expl)` contract as `try_fictitious`. Learning rate
/// follows Freund & Schapire: `η = sqrt(ln(max(rows, cols)) / iterations)`,
/// which trades off exploration vs. convergence for finite-horizon MWU.
fn try_mwu(
  matrix : @nash.FiniteMatrix,
  iterations : Int,
  tol : Double,
) -> Result[(@nash.MixedStrategy, @nash.MixedStrategy, Double), Double] {
  let max_dim = if matrix.rows() > matrix.cols() {
    matrix.rows()
  } else {
    matrix.cols()
  }
  let eta = (@math.ln(max_dim.to_double()) / iterations.to_double()).sqrt()
  let (p, q) = @nash.mwu(matrix, iterations, eta)
  let expl = @nash.exploitability(matrix, p, q)
  if expl < tol {
    Ok((p, q, expl))
  } else {
    Err(expl)
  }
}

///|
/// Tolerance for accepting a simplex result in `verify_simplex`, for a matrix
/// whose largest payoff magnitude is at least 1. It bounds both the offset of
/// the value from its guaranteed interval and the interval width. For smaller
/// payoffs the tolerance is scaled down (`verify_tolerance`).
///
/// Measured on the probe inputs, correct simplex results have widths below
/// 2e-15 and values within 2e-13 of their interval. The wrong result in
/// `nash_solver_verify_wbtest.mbt` lies about 0.97 outside its interval. A
/// tolerance of 1e-9 keeps several orders of margin on both sides.
const SIMPLEX_VERIFY_TOL : Double = 1.0e-9

///|
/// Verification tolerance for `matrix`: `SIMPLEX_VERIFY_TOL` times the largest
/// payoff magnitude, capped at `SIMPLEX_VERIFY_TOL`. An absolute tolerance is
/// meaningless for a matrix with tiny payoffs: on a matrix whose entries are
/// all near 1e-10, every strategy pair has a width below 1e-9 and would be
/// certified. The cap keeps the tolerance for payoffs of magnitude 1 and above
/// unchanged, so it never accepts more than the absolute check did.
fn verify_tolerance(matrix : @nash.FiniteMatrix) -> Double {
  let mut scale = 0.0
  for r in 0..<matrix.rows() {
    for c in 0..<matrix.cols() {
      let a = matrix.at(r, c).abs()
      if a > scale {
        scale = a
      }
    }
  }
  SIMPLEX_VERIFY_TOL * (if scale < 1.0 { scale } else { 1.0 })
}

///|
/// `true` when `s` is a probability vector: every component is non-negative
/// (NaN fails) and the components sum to 1 within 1e-9. `MixedStrategy::new`
/// already enforces this at construction; the verifier repeats it so that its
/// preconditions are stated in one place.
fn is_distribution(s : @nash.MixedStrategy) -> Bool {
  let mut sum = 0.0
  for i in 0..<s.len() {
    let x = s.at(i)
    if !(x >= 0.0) {
      return false
    }
    sum += x
  }
  (sum - 1.0).abs() <= 1.0e-9
}

///|
/// Guaranteed value interval of a strategy pair `(p, q)` on `matrix`.
///
/// `lower = min_j (pᵀA)_j` is the payoff `p` secures for the row player and
/// `upper = max_i (Aq)_i` is the payoff `q` holds the row player to. For any
/// pair the game value lies in `[lower, upper]`, so `upper − lower` (which is
/// `@nash.exploitability`) bounds the error of any value inside the interval.
fn guaranteed_interval(
  matrix : @nash.FiniteMatrix,
  p : @nash.MixedStrategy,
  q : @nash.MixedStrategy,
) -> (Double, Double) {
  let (_, lower) = @nash.best_response(matrix, @nash.PlayerAxis::Col, fn(i) {
    p.at(i)
  })
  let (_, upper) = @nash.best_response(matrix, @nash.PlayerAxis::Row, fn(j) {
    q.at(j)
  })
  (lower, upper)
}

///|
/// Check a primary simplex result before it is used.
///
/// The result is accepted only when both strategies are probability vectors,
/// the value lies in the guaranteed interval of the pair (within
/// `verify_tolerance`), and the interval width is within `verify_tolerance`.
/// On success returns the measured exploitability (the interval width);
/// otherwise returns the reason, which becomes the `simplex_err` text of the
/// fallback chain.
fn verify_simplex(
  matrix : @nash.FiniteMatrix,
  value : Double,
  p : @nash.MixedStrategy,
  q : @nash.MixedStrategy,
) -> Result[Double, String] {
  if !is_distribution(p) {
    return Err("row strategy is not a probability vector")
  }
  if !is_distribution(q) {
    return Err("col strategy is not a probability vector")
  }
  let (lower, upper) = guaranteed_interval(matrix, p, q)
  let tol = verify_tolerance(matrix)
  // Positive comparisons, so that a NaN value is rejected.
  if !(value >= lower - tol && value <= upper + tol) {
    return Err(
      "value " +
      value.to_string() +
      " lies outside the guaranteed interval [" +
      lower.to_string() +
      ", " +
      upper.to_string() +
      "]",
    )
  }
  let expl = upper - lower
  if !(expl <= tol) {
    return Err("exploitability " + expl.to_string() + " exceeds " + tol.to_string())
  }
  // The interval can collapse to a tiny negative width through rounding;
  // exploitability is non-negative by definition, so clamp that case only.
  Ok(if expl > 0.0 { expl } else { 0.0 })
}

///|
/// Run fictitious play, then MWU, after the primary simplex has already
/// failed numerically or failed `verify_simplex`. The first solver whose
/// exploitability is below `config.tol` wins. If both exceed tol, raise
/// `NashFallbackExhausted`. `primary_err` is the text of the reason that
/// triggered the chain: the `Show` text of `SimplexFailure` or
/// `InconsistentGame`, or the `verify_simplex` rejection.
fn iterative_fallback(
  matrix : @nash.FiniteMatrix,
  config : NashSolverConfig,
  primary_err : String,
) -> NashSolverResult raise NashCliError {
  // Fallback 1: fictitious_play.
  let fp_expl = match try_fictitious(matrix, config.iterations, config.tol) {
    Ok((p, q, expl)) => {
      let v = @nash.expected_payoff(p, matrix, q)
      return {
        value: v,
        row_strategy: p,
        col_strategy: q,
        exploitability: expl,
        solver_path: FictitiousPlay,
      }
    }
    Err(expl) => expl
  }
  // Fallback 2: mwu.
  let mwu_expl = match try_mwu(matrix, config.iterations, config.tol) {
    Ok((p, q, expl)) => {
      let v = @nash.expected_payoff(p, matrix, q)
      return {
        value: v,
        row_strategy: p,
        col_strategy: q,
        exploitability: expl,
        solver_path: Mwu,
      }
    }
    Err(expl) => expl
  }
  raise NashFallbackExhausted(simplex_err=primary_err, fp_expl~, mwu_expl~)
}

///|
/// Second attempt after the primary simplex failed (raised, or returned a pair
/// that fails `verify_simplex`). The stabilised column LP of `repair_simplex`
/// (nash_repair.mbt) runs first, and its result is accepted only when
/// `verify_simplex` certifies it. A repaired result is a simplex result:
/// `solver_path` is `Simplex` and `exploitability` is its verified width. When
/// the repair is rejected, the iterative chain runs as before.
fn repair_or_fallback(
  matrix : @nash.FiniteMatrix,
  config : NashSolverConfig,
  primary_err : String,
) -> NashSolverResult raise NashCliError {
  match repair_simplex(matrix) {
    Some(result) => result
    None => iterative_fallback(matrix, config, primary_err)
  }
}

///|
/// Solve a zero-sum game with the pkdx fallback chain.
///
/// Primary simplex (`@nash.solve_zero_sum`). When it raises `SimplexFailure`
/// (iteration limit, or an internal LP-shape error on a matrix
/// `FiniteMatrix::new` already accepted) or `InconsistentGame` (numerical
/// infeasible / unbounded / non-probability strategy), or when its result
/// returns without error but fails `verify_simplex`, the repair LP runs
/// (`repair_or_fallback`). Only when the repair is also rejected does the
/// two-step iterative chain run. The first solver whose exploitability is
/// below `config.tol` wins. If both exceed tol, raise `NashFallbackExhausted`
/// carrying the primary error message and both observed exploitabilities.
///
/// An accepted simplex result keeps the value `solve_zero_sum` returned, with
/// `solver_path` `Simplex` and `exploitability` set to the measured interval
/// width of the returned pair. A repaired result is reported the same way.
/// `LpResult::Infeasible` / `Unbounded` stay hard errors: `solve_zero_sum` does
/// not return them (it raises `InconsistentGame` instead), so those arms are
/// not a numeric-failure path.
pub fn solve_with_fallback(
  matrix : @nash.FiniteMatrix,
  config? : NashSolverConfig = NashSolverConfig::default(),
) -> NashSolverResult raise NashCliError {
  let lp = @nash.solve_zero_sum(matrix) catch {
    @nash.SimplexFailure(_) as err =>
      return repair_or_fallback(matrix, config, err.to_string())
    @nash.InconsistentGame(_) as err =>
      return repair_or_fallback(matrix, config, err.to_string())
  }
  match lp {
    Optimal(value~, row_strategy~, col_strategy~) =>
      match verify_simplex(matrix, value, row_strategy, col_strategy) {
        Ok(expl) => {
          value,
          row_strategy,
          col_strategy,
          exploitability: expl,
          solver_path: Simplex,
        }
        Err(reason) =>
          return repair_or_fallback(
            matrix,
            config,
            "simplex verification failed: " + reason,
          )
      }
    Infeasible => raise InfeasibleGame
    Unbounded => raise UnboundedGame
  }
}
