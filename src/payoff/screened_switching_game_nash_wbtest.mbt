///|
/// Phase B of the screened pipeline ranks selections with an equilibrium of
/// the screening matrix. These tests pin that the equilibrium is the verified
/// `solve_with_fallback` pair, not the raw `@nash.solve_zero_sum` result.

///|
fn scores_from_pair(
  screen : Array[Array[Double]],
  p : @nash.MixedStrategy,
  q : @nash.MixedStrategy,
) -> (Array[Double], Array[Double]) {
  let rows = screen.length()
  let cols = screen[0].length()
  let row_score = Array::make(rows, 0.0)
  for i in 0..<rows {
    let mut s = 0.0
    for j in 0..<cols {
      s += q.at(j) * screen[i][j]
    }
    row_score[i] = s
  }
  let col_score = Array::make(cols, 0.0)
  for j in 0..<cols {
    let mut s = 0.0
    for i in 0..<rows {
      s += p.at(i) * screen[i][j]
    }
    col_score[j] = -s
  }
  (row_score, col_score)
}

///|
fn raw_simplex_pair(
  m : @nash.FiniteMatrix,
) -> (@nash.MixedStrategy, @nash.MixedStrategy) {
  let lp = @nash.solve_zero_sum(m) catch { _ => abort("solve_zero_sum raised") }
  match lp {
    Optimal(row_strategy~, col_strategy~, ..) => (row_strategy, col_strategy)
    _ => abort("expected Optimal from the raw simplex")
  }
}

///|
fn matrix_rows(m : @nash.FiniteMatrix) -> Array[Array[Double]] {
  Array::makei(m.rows(), fn(i) { Array::makei(m.cols(), fn(j) { m.at(i, j) }) })
}

///|
fn max_of(xs : Array[Double]) -> Double {
  let mut best = xs[0]
  for x in xs {
    if x > best {
      best = x
    }
  }
  best
}

///|
fn support_of(s : @nash.MixedStrategy) -> Array[Int] {
  let out : Array[Int] = []
  for i in 0..<s.len() {
    if s.at(i) > 1.0e-9 {
      out.push(i)
    }
  }
  out
}

///|
test "screening scores match the raw simplex bit for bit when it passes verification" {
  let screen = [[0.9, -0.4, -0.4], [-0.2, 0.6, 0.0], [-0.2, 0.0, 0.6]]
  let m = match @nash.FiniteMatrix::new(screen) {
    Ok(x) => x
    Err(_) => abort("3x3 matrix was rejected")
  }
  let (p, q) = raw_simplex_pair(m)
  let (expect_rows, expect_cols) = scores_from_pair(screen, p, q)
  let (row_score, col_score) = screen_nash_scores(screen, 3, 3)
  assert_eq(row_score, expect_rows)
  assert_eq(col_score, expect_cols)
}

///|
test "screening keeps the equilibrium support on the wrong-value 60x60 matrix" {
  let m = wrong_value_fixture()
  let screen = matrix_rows(m)
  let (row_score, col_score) = screen_nash_scores(screen, m.rows(), m.cols())
  // max_i (Aq)_i + max_j −(pᵀA)_j is the interval width of the scoring pair.
  assert_true(max_of(row_score) + max_of(col_score) <= verify_tolerance(m))
  let verified = solve_with_fallback(m)
  let row_keep = retain_top_indices(row_score, 0.3)
  let col_keep = retain_top_indices(col_score, 0.3)
  for i in support_of(verified.row_strategy) {
    assert_true(row_keep.contains(i))
  }
  for j in support_of(verified.col_strategy) {
    assert_true(col_keep.contains(j))
  }
  // The raw simplex pair scores with a width of about 0.023 and drops a
  // column of the equilibrium support. If nash-mbt is fixed so that this no
  // longer holds, update the fixture rather than the assertions above.
  let (raw_p, raw_q) = raw_simplex_pair(m)
  let (raw_rows, raw_cols) = scores_from_pair(screen, raw_p, raw_q)
  assert_true(max_of(raw_rows) + max_of(raw_cols) > 0.01)
  let raw_col_keep = retain_top_indices(raw_cols, 0.3)
  let mut raw_drops_support = false
  for j in support_of(verified.col_strategy) {
    if !raw_col_keep.contains(j) {
      raw_drops_support = true
    }
  }
  assert_true(raw_drops_support)
}
