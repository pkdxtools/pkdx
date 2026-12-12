///|
/// Repair path for a primary simplex result that fails `verify_simplex` or
/// raises an error (see `solve_with_fallback`).
///
/// nash-mbt's tableau simplex (`@nash.solve_zero_sum`) has no re-inversion, uses
/// absolute pivot and tie tolerances, and can pivot on rounding noise (pivot
/// elements of 1e-12). On the 60×60 choice games of single-format `select`
/// those pivots turn the tableau into garbage: the row LP reports Σy = 11.78
/// where the optimum is 0.9255, or it runs into the iteration limit.
///
/// This repair solves the column LP of the game after an affine map of its
/// payoffs onto [1, 2] (by their own range R = max − min):
///
/// ```text
/// maximize Σ_j x_j   subject to   S x ≤ 1,   x ≥ 0,   S = (A − min) / R + 1
/// ```
///
/// The value of the game is then (1 / Σx − 1) · R + min. The LP is solved with
/// a dense tableau that is re-inverted from the original data every
/// `REPAIR_REINVERT_EVERY` pivots, a two-pass Harris ratio test (the largest
/// pivot among the near-ties is taken), and Bland's entering rule. The origin
/// is feasible, so no phase-1 pivoting is needed. The row strategy is the dual
/// solution `y = c_B B⁻¹` of the same LP, which is optimal for the row player
/// when the reduced costs are non-positive. The result is accepted only when
/// `verify_simplex` passes, so this path cannot weaken the certificate.

///|
/// Pivot elements below this magnitude are treated as rounding noise.
const REPAIR_PIVOT_TOL : Double = 1.0e-9

///|
/// The Harris ratio test may let a basic value dip below zero by this much.
const REPAIR_FEAS_TOL : Double = 1.0e-9

///|
/// Reduced-cost tolerance for optimality.
const REPAIR_OPT_TOL : Double = 1.0e-9

///|
/// A Gauss-Jordan pivot below this magnitude means the basis is singular.
const REPAIR_SINGULAR_TOL : Double = 1.0e-12

///|
/// Pivots between two re-inversions of the basis.
const REPAIR_REINVERT_EVERY : Int = 40

///|
/// Pivot cap. Beyond it the repair gives up and the fallback chain runs.
const REPAIR_MAX_PIVOTS : Int = 20000

///|
/// Dense tableau of the column LP `max Σx s.t. S x ≤ 1`. `t` holds `B⁻¹ [S | I | 1]`
/// for the current basis (columns `0..<n` structural, `n..<n+m` slacks, last
/// column the right-hand side). `z` is the objective row `c_B t − c` (its last
/// entry is the objective value), so an entering column has `z[j] < 0`.
priv struct RepairLp {
  m : Int
  n : Int
  s : Array[Array[Double]]
  t : Array[Array[Double]]
  z : Array[Double]
  basis : Array[Int]
  mut pivots : Int
}

///|
/// Column `j` of `[S | I]`: the structural column for `j < n`, else a unit vector.
fn RepairLp::column(self : RepairLp, j : Int) -> Array[Double] {
  let col = Array::make(self.m, 0.0)
  if j < self.n {
    for i in 0..<self.m {
      col[i] = self.s[i][j]
    }
  } else {
    col[j - self.n] = 1.0
  }
  col
}

///|
/// Objective coefficient of the basic variable in row `i` (1 for structural, 0 for slack).
fn RepairLp::basic_cost(self : RepairLp, i : Int) -> Double {
  if self.basis[i] < self.n {
    1.0
  } else {
    0.0
  }
}

///|
/// Recompute the objective row `z = c_B t − c` from the current tableau.
fn RepairLp::compute_z(self : RepairLp) -> Unit {
  let width = self.n + self.m + 1
  for j in 0..<width {
    let mut acc = 0.0
    for i in 0..<self.m {
      acc = acc + self.basic_cost(i) * self.t[i][j]
    }
    // Structural columns cost 1; slacks and the right-hand side cost 0.
    self.z[j] = if j < self.n { acc - 1.0 } else { acc }
  }
}

///|
/// Rebuild the tableau from the original data: `t = B⁻¹ [S | I | 1]` with `B`
/// the basis columns, by Gauss-Jordan elimination with partial pivoting.
/// Returns false when the basis is singular.
fn RepairLp::reinvert(self : RepairLp) -> Bool {
  let m = self.m
  let w = 2 * m
  let aug : Array[Array[Double]] = Array::make(m, [])
  for r in 0..<m {
    aug[r] = Array::make(w, 0.0)
  }
  for k in 0..<m {
    let col = self.column(self.basis[k])
    for i in 0..<m {
      aug[i][k] = col[i]
    }
  }
  for i in 0..<m {
    aug[i][m + i] = 1.0
  }
  for c in 0..<m {
    let mut piv = c
    for r in c..<m {
      if aug[r][c].abs() > aug[piv][c].abs() {
        piv = r
      }
    }
    if aug[piv][c].abs() < REPAIR_SINGULAR_TOL {
      return false
    }
    if piv != c {
      let tmp = aug[c]
      aug[c] = aug[piv]
      aug[piv] = tmp
    }
    let p = aug[c][c]
    for k in 0..<w {
      aug[c][k] = aug[c][k] / p
    }
    for r in 0..<m {
      if r != c {
        let f = aug[r][c]
        if f != 0.0 {
          for k in 0..<w {
            aug[r][k] = aug[r][k] - f * aug[c][k]
          }
        }
      }
    }
  }
  // Now the right half of `aug` is B⁻¹: row k of B⁻¹ is `aug[k][m..<2m]`.
  let width = self.n + m + 1
  for k in 0..<m {
    for j in 0..<(self.n + m) {
      let col = self.column(j)
      let mut acc = 0.0
      for i in 0..<m {
        acc = acc + aug[k][m + i] * col[i]
      }
      self.t[k][j] = acc
    }
    let mut rhs = 0.0
    for i in 0..<m {
      rhs = rhs + aug[k][m + i]
    }
    self.t[k][width - 1] = rhs
  }
  self.compute_z()
  true
}

///|
/// Gauss-Jordan pivot on `(r, e)`. The entering column becomes basic in row `r`.
/// Right-hand sides that dip below zero by at most `REPAIR_FEAS_TOL` (Harris
/// step) are reset to zero.
fn RepairLp::pivot(self : RepairLp, r : Int, e : Int) -> Unit {
  let width = self.n + self.m + 1
  let piv = self.t[r][e]
  for c in 0..<width {
    self.t[r][c] = self.t[r][c] / piv
  }
  for i in 0..<self.m {
    if i != r {
      let f = self.t[i][e]
      if f != 0.0 {
        for c in 0..<width {
          self.t[i][c] = self.t[i][c] - f * self.t[r][c]
        }
      }
    }
  }
  let fz = self.z[e]
  if fz != 0.0 {
    for c in 0..<width {
      self.z[c] = self.z[c] - fz * self.t[r][c]
    }
  }
  self.basis[r] = e
  self.pivots = self.pivots + 1
  for i in 0..<self.m {
    let v = self.t[i][width - 1]
    if v < 0.0 && v >= -REPAIR_FEAS_TOL {
      self.t[i][width - 1] = 0.0
    }
  }
}

///|
/// Run the simplex from the slack basis until no reduced cost is below
/// `-REPAIR_OPT_TOL`. Returns false on a singular basis, an unbounded ray (which
/// cannot occur for a positive `S`), or the pivot cap. On success the tableau is
/// re-inverted once more so that `primal` and `dual` read accurate values.
fn RepairLp::solve(self : RepairLp) -> Bool {
  if !self.reinvert() {
    return false
  }
  let width = self.n + self.m + 1
  let mut done = false
  while !done {
    if self.pivots > REPAIR_MAX_PIVOTS {
      return false
    }
    // Bland: the smallest-index column with a negative reduced cost.
    let mut e = -1
    for j in 0..<(self.n + self.m) {
      if self.z[j] < -REPAIR_OPT_TOL {
        e = j
        break
      }
    }
    if e == -1 {
      done = true
    } else {
      // Harris pass 1: the smallest step that keeps every basic value above -REPAIR_FEAS_TOL.
      let mut theta_max = 0.0
      let mut bounded = false
      for i in 0..<self.m {
        let a = self.t[i][e]
        if a > REPAIR_PIVOT_TOL {
          let step = (self.t[i][width - 1] + REPAIR_FEAS_TOL) / a
          if !bounded || step < theta_max {
            theta_max = step
            bounded = true
          }
        }
      }
      if !bounded {
        return false
      }
      // Harris pass 2: among the rows that fit under theta_max, the largest pivot.
      let mut r = -1
      let mut best_a = 0.0
      for i in 0..<self.m {
        let a = self.t[i][e]
        if a > REPAIR_PIVOT_TOL && self.t[i][width - 1] / a <= theta_max {
          if r == -1 || a > best_a || (a == best_a && self.basis[i] < self.basis[r]) {
            r = i
            best_a = a
          }
        }
      }
      if r == -1 {
        return false
      }
      self.pivot(r, e)
      if self.pivots % REPAIR_REINVERT_EVERY == 0 {
        if !self.reinvert() {
          return false
        }
      }
    }
  }
  self.reinvert()
}

///|
/// Primal solution `x` of the column LP (`x_j` for basic structural columns).
fn RepairLp::primal(self : RepairLp) -> Array[Double] {
  let width = self.n + self.m + 1
  let x = Array::make(self.n, 0.0)
  for i in 0..<self.m {
    let bj = self.basis[i]
    if bj < self.n {
      x[bj] = self.t[i][width - 1]
    }
  }
  x
}

///|
/// Dual solution `y = c_B B⁻¹` read from the slack columns of the tableau. At
/// an optimal basis `y ≥ 0` and `Aᵀ y ≥ 1`: `y` is an optimal row strategy up to scale.
fn RepairLp::dual(self : RepairLp) -> Array[Double] {
  let y = Array::make(self.m, 0.0)
  for i in 0..<self.m {
    let mut acc = 0.0
    for k in 0..<self.m {
      acc = acc + self.basic_cost(k) * self.t[k][self.n + i]
    }
    y[i] = acc
  }
  y
}

///|
/// Clamp rounding noise (components ≥ -1e-9) to zero and normalise to a
/// probability vector. Returns None for a real negative component, a NaN, or a zero sum.
fn repair_normalise(probs : Array[Double]) -> Array[Double]? {
  let n = probs.length()
  let cleaned = Array::make(n, 0.0)
  let mut sum = 0.0
  for i in 0..<n {
    let v = probs[i]
    if v.is_nan() || v < -1.0e-9 {
      return None
    }
    let c = if v < 0.0 { 0.0 } else { v }
    cleaned[i] = c
    sum = sum + c
  }
  if !(sum > 0.0) {
    return None
  }
  for i in 0..<n {
    cleaned[i] = cleaned[i] / sum
  }
  Some(cleaned)
}

///|
/// Solve the matrix game by the repair LP and accept the pair only if
/// `verify_simplex` certifies it. Returns None when the LP, the strategy
/// extraction, or the certificate fails; the caller then runs the fallback chain.
fn repair_simplex(matrix : @nash.FiniteMatrix) -> NashSolverResult? {
  let rows = matrix.rows()
  let cols = matrix.cols()
  let mut min_e = matrix.at(0, 0)
  let mut max_e = matrix.at(0, 0)
  for r in 0..<rows {
    for c in 0..<cols {
      let v = matrix.at(r, c)
      if v < min_e {
        min_e = v
      }
      if v > max_e {
        max_e = v
      }
    }
  }
  // Map the payoffs affinely onto [1, 2] by their own range. The map is
  // positive, so the strategies are unchanged, and the value of the game is
  // (1 / Σx − 1) · range + min. The LP tolerances then act on O(1) entries at
  // any payoff scale (a 1e-10 matrix would otherwise sit entirely inside them).
  let range = max_e - min_e
  if !(range > 0.0) {
    return None
  }
  let s : Array[Array[Double]] = Array::make(rows, [])
  for r in 0..<rows {
    let row = Array::make(cols, 0.0)
    for c in 0..<cols {
      row[c] = (matrix.at(r, c) - min_e) / range + 1.0
    }
    s[r] = row
  }
  let t : Array[Array[Double]] = Array::make(rows, [])
  for r in 0..<rows {
    t[r] = Array::make(cols + rows + 1, 0.0)
  }
  let basis = Array::make(rows, 0)
  for i in 0..<rows {
    basis[i] = cols + i
  }
  let lp = RepairLp::{
    m: rows,
    n: cols,
    s,
    t,
    z: Array::make(cols + rows + 1, 0.0),
    basis,
    pivots: 0,
  }
  if !lp.solve() {
    return None
  }
  let x = lp.primal()
  let y = lp.dual()
  let mut sum_x = 0.0
  for j in 0..<cols {
    sum_x = sum_x + x[j]
  }
  let mut sum_y = 0.0
  for i in 0..<rows {
    sum_y = sum_y + y[i]
  }
  if !(sum_x > 0.0) || !(sum_y > 0.0) {
    return None
  }
  let q_probs = Array::make(cols, 0.0)
  for j in 0..<cols {
    q_probs[j] = x[j] / sum_x
  }
  let p_probs = Array::make(rows, 0.0)
  for i in 0..<rows {
    p_probs[i] = y[i] / sum_y
  }
  let p_clean = match repair_normalise(p_probs) {
    Some(v) => v
    None => return None
  }
  let q_clean = match repair_normalise(q_probs) {
    Some(v) => v
    None => return None
  }
  let row_strategy = match @nash.MixedStrategy::new(p_clean) {
    Ok(v) => v
    Err(_) => return None
  }
  let col_strategy = match @nash.MixedStrategy::new(q_clean) {
    Ok(v) => v
    Err(_) => return None
  }
  let value = (1.0 / sum_x - 1.0) * range + min_e
  match verify_simplex(matrix, value, row_strategy, col_strategy) {
    Ok(expl) =>
      Some({
        value,
        row_strategy,
        col_strategy,
        exploitability: expl,
        solver_path: Simplex,
      })
    Err(_) => None
  }
}
