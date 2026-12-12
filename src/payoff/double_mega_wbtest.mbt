///|
fn dm_form(
  atk : Int,
  def_ : Int,
  spa : Int,
  spd : Int,
  spe : Int,
  type1 : String,
  ability : String,
) -> @model.MegaForm {
  { atk, def_, spa, spd, spe, type1, type2: "", ability, name_ja: "メガテスト" }
}

///|
fn dm_mon(
  name : String,
  type1 : String,
  hp : Int,
  atk : Int,
  def_ : Int,
  spa : Int,
  spd : Int,
  spe : Int,
  mv : @model.Move,
  ability? : String = "",
  mega? : @model.MegaForm? = None,
) -> Combatant {
  {
    ..with_pool_hp(
      mk_combatant(mk_pokemon(name, type1, "", hp, atk, def_, spa, spd, spe), [mv]),
    ),
    ability,
    mega_form: mega,
  }
}

///|
fn dm_pad() -> Combatant {
  dm_mon(
    "Pad",
    "ノーマル",
    200,
    40,
    80,
    40,
    80,
    10,
    mk_move("まもる", "ノーマル", @model.Status, 0),
  )
}

///|
fn dm_side(left : Combatant, right : Combatant) -> Array[Combatant] {
  let pad = dm_pad()
  [left, right, pad, pad]
}

///|
fn dm_has(actions : Array[@doubles.DoubleAction], want : @doubles.DoubleAction) -> Bool {
  let mut found = false
  for action in actions {
    if action == want {
      found = true
    }
  }
  found
}

///|
test "a missed move still mega evolves before the foe hits" {
  let miss = mk_move("はずす", "ノーマル", @model.Physical, 80, accuracy=0)
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let user = dm_mon(
    "User",
    "ノーマル",
    200,
    80,
    40,
    40,
    40,
    30,
    miss,
    mega=Some(dm_form(80, 250, 40, 40, 30, "ノーマル", "")),
  )
  let ally = dm_pad()
  let foe = dm_mon("Foe", "ノーマル", 200, 180, 80, 40, 80, 100, hit)
  let my = dm_side(user, ally)
  let opp = dm_side(foe, dm_pad())
  let targets = [[0], [7], [7], [7]]
  let cache = new_double_eval()
  let (_, plain) = scripted_turn_field(
    cache,
    my,
    opp,
    targets,
    targets,
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    None,
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    None,
    [],
  )
  let (_, evolved) = scripted_turn_field(
    cache,
    my,
    opp,
    targets,
    targets,
    Some(@doubles.MegaOn(0, @doubles.FoeLeft)),
    None,
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    None,
    [],
  )
  assert_true(plain.my_mega[0] == 0)
  assert_true(evolved.my_mega[0] == 1)
  assert_true(plain.my_hp[0] < evolved.my_hp[0])
  assert_true(evolved.my_hp[0] < 200)
}

///|
test "sleep and paralysis still commit mega before the move" {
  let miss = mk_move("はずす", "ノーマル", @model.Physical, 40, accuracy=0)
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let user = dm_mon(
    "User",
    "ノーマル",
    220,
    70,
    40,
    40,
    40,
    40,
    miss,
    mega=Some(dm_form(70, 240, 40, 40, 40, "ノーマル", "")),
  )
  let foe = dm_mon("Foe", "ノーマル", 200, 160, 80, 40, 80, 80, hit)
  let my = dm_side(user, dm_pad())
  let opp = dm_side(foe, dm_pad())
  let targets = [[0], [7], [7], [7]]
  let cache = new_double_eval()
  let check = fn(status : @model.StatusCondition) -> Unit raise {
    let plain = fresh_field(my, opp)
    let evolved = fresh_field(my, opp)
    set_status(plain, @doubles.MyLeft, status)
    set_status(evolved, @doubles.MyLeft, status)
    let (plain_v, plain_f) = resolve_opening_turn(
      cache,
      plain,
      my,
      opp,
      targets,
      targets,
      Some(@doubles.UseOn(0, @doubles.FoeLeft)),
      None,
      Some(@doubles.UseOn(0, @doubles.MyLeft)),
      None,
    )
    let (mega_v, mega_f) = resolve_opening_turn(
      cache,
      evolved,
      my,
      opp,
      targets,
      targets,
      Some(@doubles.MegaOn(0, @doubles.FoeLeft)),
      None,
      Some(@doubles.UseOn(0, @doubles.MyLeft)),
      None,
    )
    assert_true(mega_f.my_mega[0] == 1)
    assert_true(plain_f.my_mega[0] == 0)
    assert_true(mega_v > plain_v)
  }
  check(@model.Sleep(2))
  check(@model.Paralyze)
}

///|
test "one mega per side, and an already-mega species cannot" {
  let mv = mk_move("たいあたり", "ノーマル", @model.Physical, 40)
  let left = dm_mon(
    "Left",
    "ノーマル",
    180,
    80,
    80,
    40,
    80,
    50,
    mv,
    mega=Some(dm_form(120, 80, 40, 80, 50, "ノーマル", "")),
  )
  let right = dm_mon(
    "Right",
    "ノーマル",
    180,
    80,
    80,
    40,
    80,
    150,
    mv,
    mega=Some(dm_form(120, 80, 40, 80, 180, "ノーマル", "")),
  )
  let my = dm_side(left, right)
  let opp = dm_side(dm_pad(), dm_pad())
  let state = fresh_field(my, opp)
  assert_true(slot_mega_available(state, @doubles.MyLeft, my, opp))
  assert_true(slot_mega_available(state, @doubles.MyRight, my, opp))
  commit_turn_megas(
    state,
    Some(@doubles.Mega(0)),
    Some(@doubles.Mega(0)),
    None,
    None,
    my,
    opp,
  )
  assert_true(state.my_mega[0] == 0)
  assert_true(state.my_mega[1] == 1)
  assert_true(!slot_mega_available(state, @doubles.MyLeft, my, opp))
  let tied = fresh_field(my, opp)
  commit_turn_megas(
    tied,
    Some(@doubles.Mega(0)),
    Some(@doubles.Mega(0)),
    None,
    None,
    [left, { ..right, pokemon: { ..right.pokemon, spe: 50 } }, my[2], my[3]],
    opp,
  )
  assert_true(tied.my_mega[0] == 1)
  assert_true(tied.my_mega[1] == 0)
  let species = dm_mon("メガテスト", "ノーマル", 180, 80, 80, 40, 80, 80, mv)
  let posed = fresh_field(dm_side(species, dm_pad()), opp)
  assert_true(!slot_mega_available(posed, @doubles.MyLeft, dm_side(species, dm_pad()), opp))
  let targets = [[5], [5], [7], [7]]
  let joints = side_joints(left, right, [5], [5])
  let plain_joints = side_joints(species, species, [5], [5])
  assert_true(joints.length() > plain_joints.length())
  for joint in joints {
    assert_true(!(option_declares_mega(joint.left) && option_declares_mega(joint.right)))
  }
  let searched = joints_for(
    new_double_eval(), fresh_field(my, opp), true, false, my, opp, targets,
  )
  for joint in searched {
    assert_true(!(option_declares_mega(joint.left) && option_declares_mega(joint.right)))
  }
}

///|
test "mega changes speed order and the move type" {
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 200)
  let wave = mk_move("なみのり", "みず", @model.Special, 40)
  let user = dm_mon(
    "User",
    "ノーマル",
    80,
    220,
    40,
    40,
    40,
    30,
    hit,
    mega=Some(dm_form(220, 40, 40, 40, 200, "ノーマル", "")),
  )
  let foe = dm_mon("Foe", "ノーマル", 80, 220, 40, 40, 40, 100, hit)
  let my = dm_side(user, dm_pad())
  let opp = dm_side(foe, dm_pad())
  let targets = [[0], [7], [7], [7]]
  let cache = new_double_eval()
  let (_, slow) = scripted_turn_field(
    cache,
    my,
    opp,
    targets,
    targets,
    Some(@doubles.UseOn(0, @doubles.FoeLeft)),
    None,
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    None,
    [],
  )
  let (_, fast) = scripted_turn_field(
    cache,
    my,
    opp,
    targets,
    targets,
    Some(@doubles.MegaOn(0, @doubles.FoeLeft)),
    None,
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    None,
    [],
  )
  assert_true(slow.my_hp[0] == 0 && slow.opp_hp[0] == 80)
  assert_true(fast.opp_hp[0] == 0 && fast.my_hp[0] == 80)
  let caster = dm_mon(
    "Caster",
    "ノーマル",
    200,
    40,
    80,
    140,
    80,
    80,
    wave,
    mega=Some(dm_form(40, 80, 140, 80, 80, "みず", "")),
  )
  let wall = dm_mon("Wall", "ノーマル", 400, 40, 160, 40, 160, 20, dm_pad().moves[0])
  let mine = dm_side(caster, dm_pad())
  let theirs = dm_side(wall, dm_pad())
  let spread = [[5], [7], [7], [7]]
  let (_, base_hit) = scripted_turn_field(
    cache,
    mine,
    theirs,
    spread,
    spread,
    Some(@doubles.Use(0)),
    None,
    None,
    None,
    [],
  )
  let (_, stab) = scripted_turn_field(
    cache,
    mine,
    theirs,
    spread,
    spread,
    Some(@doubles.Mega(0)),
    None,
    None,
    None,
    [],
  )
  let base_loss = 400 - base_hit.opp_hp[0]
  let mega_loss = 400 - stab.opp_hp[0]
  assert_true(base_loss > 0 && mega_loss > base_loss)
}

///|
test "mega does not intimidate, and a switch sees the mega ability" {
  let protect = mk_move("まもる", "ノーマル", @model.Status, 0)
  let user = dm_mon(
    "User",
    "ノーマル",
    180,
    80,
    80,
    40,
    80,
    80,
    protect,
    mega=Some(dm_form(80, 80, 40, 80, 80, "ノーマル", "いかく")),
  )
  let foe = dm_mon("Foe", "ノーマル", 180, 80, 80, 40, 80, 70, protect)
  let cache = new_double_eval()
  let targets = [[7], [7], [7], [7]]
  let (_, field) = scripted_turn_field(
    cache,
    dm_side(user, dm_pad()),
    dm_side(foe, dm_pad()),
    targets,
    targets,
    Some(@doubles.Mega(0)),
    None,
    Some(@doubles.Use(0)),
    None,
    [],
  )
  assert_true(read_ranks(field, 2)[0] == 0)
  let body = dm_mon(
    "Body",
    "ノーマル",
    180,
    90,
    80,
    40,
    80,
    80,
    protect,
    mega=Some(dm_form(90, 80, 40, 80, 80, "ノーマル", "クリアボディ")),
  )
  let lead = dm_mon("Lead", "ノーマル", 180, 40, 80, 40, 80, 40, protect)
  let intim = dm_mon(
    "Intim", "ノーマル", 180, 40, 80, 40, 80, 90, protect, ability="いかく",
  )
  let opp = [lead, dm_pad(), intim, dm_pad()]
  let my = dm_side(body, dm_pad())
  let (_, blocked) = scripted_turn_field(
    cache,
    my,
    opp,
    targets,
    targets,
    Some(@doubles.Mega(0)),
    None,
    Some(@doubles.BenchTo(0)),
    None,
    [],
  )
  let (_, dropped) = scripted_turn_field(
    cache,
    my,
    opp,
    targets,
    targets,
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.BenchTo(0)),
    None,
    [],
  )
  assert_true(read_ranks(blocked, 0)[0] == 0)
  assert_true(read_ranks(dropped, 0)[0] == -1)
}

///|
test "prune does not drop mega or the unmegaed move across that boundary" {
  let weak = mk_move("ひっかく", "ノーマル", @model.Physical, 40)
  let strong = mk_move("たいあたり", "ノーマル", @model.Physical, 120)
  let mon = {
    ..mk_combatant(
      mk_pokemon("User", "ノーマル", "", 180, 80, 80, 40, 80, 80),
      [weak, strong],
    ),
    mega_form: Some(dm_form(200, 80, 40, 80, 80, "ノーマル", "")),
  }
  let foe = dm_mon("Foe", "ノーマル", 300, 40, 80, 40, 80, 40, weak)
  let cache = new_double_eval()
  let kept = prune_slot_actions(
    cache,
    mon,
    [0, 0],
    [@doubles.Use(0), @doubles.Use(1), @doubles.Mega(0), @doubles.Mega(1)],
    [foe],
    [],
    true,
  )
  assert_true(dm_has(kept, @doubles.Use(1)))
  assert_true(dm_has(kept, @doubles.Mega(1)))
  assert_true(!dm_has(kept, @doubles.Use(0)))
  assert_true(!dm_has(kept, @doubles.Mega(0)))
  let same = {
    ..mk_combatant(
      mk_pokemon("Same", "ノーマル", "", 180, 100, 40, 40, 40, 80),
      [strong],
    ),
    mega_form: Some(dm_form(100, 200, 40, 40, 80, "ノーマル", "")),
  }
  let wall = prune_slot_actions(
    cache, same, [0], [@doubles.Use(0), @doubles.Mega(0)], [foe], [], true,
  )
  assert_true(dm_has(wall, @doubles.Use(0)) && dm_has(wall, @doubles.Mega(0)))
}

///|
test "prune compares damage against the mega form already on the field" {
  let water = mk_move("みずでっぽう", "みず", @model.Special, 80)
  let grass = mk_move("マジカルリーフ", "くさ", @model.Special, 80)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let user = dm_mon("User", "ノーマル", 180, 40, 80, 180, 80, 80, water)
  let user2 = { ..user, moves: [water, grass] }
  let foe = dm_mon(
    "Foe",
    "ほのお",
    300,
    40,
    80,
    40,
    80,
    40,
    splash,
    mega=Some(dm_form(40, 80, 40, 80, 40, "みず", "")),
  )
  let my = dm_side(user2, dm_pad())
  let opp = dm_side(foe, dm_pad())
  let actions = [@doubles.Use(0), @doubles.Use(1)]
  let targets = [[0, 0], [7], [7], [7]]
  let cache = new_double_eval()
  let base = fresh_field(my, opp)
  let evolved = copy_field(base)
  evolved.opp_mega[0] = 1
  let kept_base = prune_one_slot(
    cache, base, true, true, actions, my, opp, targets, true,
  )
  let kept_mega = prune_one_slot(
    cache, evolved, true, true, actions, my, opp, targets, true,
  )
  assert_true(dm_has(kept_base, @doubles.Use(0)))
  assert_true(!dm_has(kept_base, @doubles.Use(1)))
  assert_true(dm_has(kept_mega, @doubles.Use(1)))
  assert_true(!dm_has(kept_mega, @doubles.Use(0)))
}

///|
test "a strictly worse mega does not change the one-turn nash value" {
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let mega = dm_mon(
    "User",
    "ノーマル",
    180,
    200,
    80,
    40,
    80,
    80,
    hit,
    mega=Some(dm_form(20, 80, 40, 80, 80, "ノーマル", "")),
  )
  let plain = dm_mon("User", "ノーマル", 180, 200, 80, 40, 80, 80, hit)
  let foe = dm_mon("Foe", "ノーマル", 220, 40, 90, 40, 90, 40, splash)
  let targets = [[5], [7], [7], [7]]
  let cache = new_double_eval()
  let config = NashSolverConfig::default()
  let with_mega = joint_matrix_value(
    cache, dm_side(mega, dm_pad()), dm_side(foe, dm_pad()), targets, targets, config,
  )
  let without = joint_matrix_value(
    cache, dm_side(plain, dm_pad()), dm_side(foe, dm_pad()), targets, targets, config,
  )
  assert_true(with_mega == without)
}

///|
test "double_dp turn_limit 2 values a beneficial mega above the base form" {
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 200)
  let user = dm_mon(
    "User",
    "ノーマル",
    90,
    220,
    40,
    40,
    40,
    30,
    hit,
    mega=Some(dm_form(220, 40, 40, 40, 200, "ノーマル", "")),
  )
  let plain = dm_mon("User", "ノーマル", 90, 220, 40, 40, 40, 30, hit)
  let foe = dm_mon("Foe", "ノーマル", 90, 220, 40, 40, 40, 100, hit)
  let targets = [[0], [7], [7], [7]]
  let cache = new_double_eval()
  let config = NashSolverConfig::default()
  let evolved = double_dp_cell(
    cache, dm_side(user, dm_pad()), dm_side(foe, dm_pad()), targets, targets, config, 2,
  )
  let base = double_dp_cell(
    cache, dm_side(plain, dm_pad()), dm_side(foe, dm_pad()), targets, targets, config, 2,
  )
  assert_true(evolved > base)
}

///|
test "epsilon 0 rollout picks mega only when its damage is strictly higher" {
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let better = dm_mon(
    "User",
    "ノーマル",
    180,
    80,
    80,
    40,
    80,
    80,
    hit,
    mega=Some(dm_form(200, 80, 40, 80, 80, "ノーマル", "")),
  )
  let tied = dm_mon(
    "User",
    "ノーマル",
    180,
    80,
    80,
    40,
    80,
    80,
    hit,
    mega=Some(dm_form(80, 80, 40, 80, 80, "ノーマル", "")),
  )
  let foe = dm_mon("Foe", "ノーマル", 240, 40, 80, 40, 80, 40, hit)
  let targets = [[5], [7], [7], [7]]
  let rng = seeded_rng(1)
  let cache = new_double_eval()
  let mine = dm_side(better, dm_pad())
  let opp = dm_side(foe, dm_pad())
  let state = fresh_field(mine, opp)
  let (picked, greedy) = pick_slot_action(
    cache,
    rng,
    0.0,
    state,
    true,
    0,
    better,
    @doubles.MyLeft,
    targets,
    [],
    [],
    mine,
    opp,
  )
  assert_true(greedy)
  match picked {
    Some(@doubles.Mega(0)) => assert_true(true)
    _ => assert_true(false)
  }
  let tied_team = dm_side(tied, dm_pad())
  let (same, _) = pick_slot_action(
    cache,
    rng,
    0.0,
    fresh_field(tied_team, opp),
    true,
    0,
    tied,
    @doubles.MyLeft,
    targets,
    [],
    [],
    tied_team,
    opp,
  )
  match same {
    Some(@doubles.Use(0)) => assert_true(true)
    _ => assert_true(false)
  }
}
