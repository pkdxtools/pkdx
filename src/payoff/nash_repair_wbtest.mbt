///|
/// Whitebox tests for the repair LP in nash_repair.mbt.
///
/// The fixtures are the two 60×60 choice games on which nash-mbt's simplex
/// fails: the wrong-value game (row LP reports Σy = 11.78 for the optimum
/// 0.9255) and the iteration-limit game. The expected values were computed by
/// the stabilised prototype and agree with the exact game value to 1e-12.

///|
fn repair_random_matrix(n : Int, seed : Int) -> @nash.FiniteMatrix {
  let mut state = seed
  let rows : Array[Array[Double]] = Array::make(n, [])
  for i in 0..<n {
    let row = Array::make(n, 0.0)
    for j in 0..<n {
      state = (state * 75 + 74) % 65537
      row[j] = state.to_double() / 32768.0 - 1.0
    }
    rows[i] = row
  }
  match @nash.FiniteMatrix::new(rows) {
    Ok(m) => m
    Err(_) => abort("random repair matrix was rejected")
  }
}

///|
test "repair LP certifies the wrong-value choice game" {
  let m = load_matrix_fixture("tests/fixtures/nash_simplex_wrong_value_60x60.json")
  match repair_simplex(m) {
    Some(r) => {
      inspect(r.solver_path, content="Simplex")
      assert_true(r.exploitability <= verify_tolerance(m))
      assert_true((r.value - (-0.02292356510909)).abs() < 1.0e-9)
      assert_prob(r.row_strategy.to_array(), 60)
      assert_prob(r.col_strategy.to_array(), 60)
    }
    None => fail("repair LP rejected the wrong-value fixture")
  }
}

///|
test "repair LP certifies the iteration-limit choice game" {
  let m = load_matrix_fixture("tests/fixtures/nash_simplex_failure_60x60.json")
  match repair_simplex(m) {
    Some(r) => {
      inspect(r.solver_path, content="Simplex")
      assert_true(r.exploitability <= verify_tolerance(m))
      assert_true((r.value - (-0.0424705972952)).abs() < 1.0e-9)
    }
    None => fail("repair LP rejected the iteration-limit fixture")
  }
}

///|
test "repair LP gives the mixed equilibrium of matching pennies" {
  let m = match @nash.FiniteMatrix::new([[1.0, -1.0], [-1.0, 1.0]]) {
    Ok(mat) => mat
    Err(_) => abort("matching pennies was rejected")
  }
  match repair_simplex(m) {
    Some(r) => {
      assert_true(r.value.abs() < 1.0e-12)
      assert_true((r.row_strategy.at(0) - 0.5).abs() < 1.0e-12)
      assert_true((r.col_strategy.at(1) - 0.5).abs() < 1.0e-12)
      assert_true(r.exploitability <= SIMPLEX_VERIFY_TOL)
    }
    None => fail("repair LP rejected matching pennies")
  }
}

///|
test "repair LP certifies random games" {
  // Sizes 3..16, deterministic seeds. A repair that is rejected on any of
  // these is a numerical gap, not a fixture artefact.
  for k in 0..<40 {
    let n = 3 + k % 14
    let m = repair_random_matrix(n, 7 + 31 * k)
    match repair_simplex(m) {
      Some(r) => assert_true(r.exploitability <= verify_tolerance(m))
      None => fail("repair LP rejected a random " + n.to_string() + "x" + n.to_string() + " game")
    }
  }
}

///|
test "repair LP certifies the 1e-10 noise matrix exactly" {
  // The payoffs are O(1e-10), so the certificate is relative: the width must
  // be within 1e-9 of the payoff scale, not 1e-9 absolute.
  let m = scaled_noise_matrix(16, 20, 1.0e-10)
  match repair_simplex(m) {
    Some(r) => {
      inspect(r.solver_path, content="Simplex")
      assert_true(r.exploitability <= 1.0e-19)
    }
    None => fail("repair LP rejected the 1e-10 noise matrix")
  }
}

///|
test "verify_simplex does not certify a 1e-10-scale matrix by an absolute tolerance" {
  // Every strategy pair has a width below 3e-10 on this matrix, which is
  // inside the absolute 1e-9. The relative tolerance must reject the uniform pair.
  let m = scaled_noise_matrix(16, 20, 1.0e-10)
  let u = @nash.MixedStrategy::uniform(16)
  match verify_simplex(m, 0.0, u, u) {
    Ok(_) => fail("uniform strategies were certified on a 1e-10-scale matrix")
    Err(_) => ()
  }
}

///|
test "repair normalisation clamps rounding noise and rejects real negatives" {
  match repair_normalise([0.5, -1.0e-12, 0.5]) {
    Some(v) => {
      assert_true(v[1] == 0.0)
      assert_true((v[0] - 0.5).abs() < 1.0e-15)
      assert_true((v[2] - 0.5).abs() < 1.0e-15)
    }
    None => fail("rounding noise must be clamped, not rejected")
  }
  match repair_normalise([0.5, -0.1, 0.6]) {
    Some(_) => fail("a real negative component must be rejected")
    None => ()
  }
  match repair_normalise([0.0, 0.0]) {
    Some(_) => fail("a zero sum must be rejected")
    None => ()
  }
}

///|
test "iterative chain still certifies the wrong-value game when the repair is bypassed" {
  let m = load_matrix_fixture("tests/fixtures/nash_simplex_wrong_value_60x60.json")
  let result = iterative_fallback(m, NashSolverConfig::default(), "test")
  assert_true(result.solver_path != Simplex)
  assert_true(result.exploitability < 0.05)
}
