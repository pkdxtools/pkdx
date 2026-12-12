///|
/// Whitebox tests for the simplex verification in `solve_with_fallback`.
///
/// Defect: nash-mbt 0.1.1's `solve_zero_sum` can return `Ok` with a value and
/// strategies that do not certify each other. On the choice matrix in
/// `tests/fixtures/nash_simplex_wrong_value_60x60.json` (the outer game of a
/// single-format select, probe `dir_team_stone`) the row LP ends on a singular
/// basis and reports Σy = 11.78, while the optimum is 0.9255. That gives the
/// value −1.0185, outside [−1, 1]. The strategies it returns have a guaranteed
/// interval of [−0.04584, −0.02292].

///|
fn rps_payoff_matrix() -> @nash.FiniteMatrix {
  match @nash.FiniteMatrix::new([
    [0.0, -1.0, 1.0],
    [1.0, 0.0, -1.0],
    [-1.0, 1.0, 0.0],
  ]) {
    Ok(m) => m
    Err(_) => abort("rps matrix was rejected")
  }
}

///|
fn wrong_value_fixture() -> @nash.FiniteMatrix {
  load_matrix_fixture("tests/fixtures/nash_simplex_wrong_value_60x60.json")
}

///|
test "verify_simplex accepts the RPS equilibrium with a rounding-sized width" {
  let m = rps_payoff_matrix()
  let u = @nash.MixedStrategy::uniform(3)
  match verify_simplex(m, 0.0, u, u) {
    Ok(expl) => assert_true(expl >= 0.0 && expl <= SIMPLEX_VERIFY_TOL)
    Err(msg) => fail("expected acceptance, got: " + msg)
  }
}

///|
test "verify_simplex rejects a value outside the guaranteed interval" {
  // Uniform strategies on RPS have the degenerate interval [0, 0], so 0.5 lies outside.
  let m = rps_payoff_matrix()
  let u = @nash.MixedStrategy::uniform(3)
  match verify_simplex(m, 0.5, u, u) {
    Ok(_) => fail("a value of 0.5 must not be accepted for an RPS interval of [0, 0]")
    Err(msg) => assert_true(msg.contains("outside the guaranteed interval"))
  }
}

///|
test "verify_simplex rejects a wide interval even when the value lies inside it" {
  // Uniform p = q = (1/2, 1/2) on [[1, 0], [0, 1/2]] gives the interval [1/4, 1/2].
  // The value 0.4 is inside it, but the width 1/4 is far above the tolerance.
  let m = match @nash.FiniteMatrix::new([[1.0, 0.0], [0.0, 0.5]]) {
    Ok(mat) => mat
    Err(_) => abort("2x2 matrix was rejected")
  }
  let u = @nash.MixedStrategy::uniform(2)
  match verify_simplex(m, 0.4, u, u) {
    Ok(_) => fail("a width of 0.25 must not be accepted")
    Err(msg) => assert_true(msg.contains("exceeds"))
  }
}

///|
test "verify_simplex rejects a NaN value" {
  let m = rps_payoff_matrix()
  let u = @nash.MixedStrategy::uniform(3)
  let nan = (-1.0).sqrt()
  match verify_simplex(m, nan, u, u) {
    Ok(_) => fail("a NaN value must not be accepted")
    Err(_) => ()
  }
}

///|
/// Documents the upstream defect the verifier guards against. If nash-mbt is
/// fixed so that the raw simplex on this matrix is correct, the first
/// assertion fails. Then update the fixture; do not weaken `verify_simplex`.
test "wrong simplex value on the 60x60 choice game: raw result is rejected" {
  let m = wrong_value_fixture()
  let raw = try @nash.solve_zero_sum(m) catch {
    _ => abort("solve_zero_sum raised on the wrong-value fixture")
  } noraise {
    r => r
  }
  match raw {
    Optimal(value~, row_strategy~, col_strategy~) => {
      assert_true(value < -1.0)
      match verify_simplex(m, value, row_strategy, col_strategy) {
        Ok(_) => fail("verify_simplex accepted a value outside its interval")
        Err(msg) => assert_true(msg.contains("outside the guaranteed interval"))
      }
    }
    _ => fail("expected Optimal from the raw simplex")
  }
}

///|
test "wrong simplex value on the 60x60 choice game: solve_with_fallback returns a repaired, verified pair" {
  let m = wrong_value_fixture()
  let result = solve_with_fallback(m)
  // The primary simplex is rejected; the repair LP certifies a pair itself.
  inspect(result.solver_path, content="Simplex")
  assert_true(result.value >= -1.0 && result.value <= 1.0)
  let (lower, upper) = guaranteed_interval(m, result.row_strategy, result.col_strategy)
  assert_true(
    result.value >= lower - SIMPLEX_VERIFY_TOL &&
    result.value <= upper + SIMPLEX_VERIFY_TOL,
  )
  // The reported exploitability is the measured width, within the verification tolerance.
  assert_true((result.exploitability - (upper - lower)).abs() < 1.0e-12)
  assert_true(result.exploitability <= verify_tolerance(m))
  assert_prob(result.row_strategy.to_array(), 60)
  assert_prob(result.col_strategy.to_array(), 60)
}

///|
test "rejected simplex keeps its reason when the fallback chain is exhausted" {
  let m = wrong_value_fixture()
  let tight : NashSolverConfig = { tol: 1.0e-10, iterations: 100 }
  // The repair certifies this matrix, so the chain is driven directly with the rejection reason.
  try iterative_fallback(m, tight, "simplex verification failed: test") catch {
    NashFallbackExhausted(simplex_err~, fp_expl~, mwu_expl~) => {
      assert_true(simplex_err.contains("simplex verification failed"))
      assert_true(fp_expl >= 1.0e-10)
      assert_true(mwu_expl >= 1.0e-10)
    }
    _ => fail("expected NashFallbackExhausted, got a different NashCliError")
  } noraise {
    _ => fail("expected NashFallbackExhausted but solver returned a strategy")
  }
}

///|
test "measured exploitability equals @nash.exploitability on the returned pair" {
  let m = rps_payoff_matrix()
  let result = solve_with_fallback(m)
  inspect(result.solver_path, content="Simplex")
  let e = @nash.exploitability(m, result.row_strategy, result.col_strategy)
  assert_true((result.exploitability - e).abs() < 1.0e-12)
}

///|
test "pure saddle keeps an exact measured exploitability of zero" {
  // Row minima (1, 0) and column maxima (1, 3) meet at (0, 0), so the value is 1.
  let m = match @nash.FiniteMatrix::new([[1.0, 2.0], [0.0, 3.0]]) {
    Ok(mat) => mat
    Err(_) => abort("saddle matrix was rejected")
  }
  let result = solve_with_fallback(m)
  inspect(result.solver_path, content="Simplex")
  inspect(result.value, content="1")
  inspect(result.exploitability, content="0")
}
