///|
/// ダブルの命中後自己交代。とんぼがえり / ボルトチェンジ / クイックターン / すてゼリフ / バトンタッチ。

///|
fn dss_four(
  a : Combatant,
  b : Combatant,
  c : Combatant,
  d : Combatant,
) -> Array[Combatant] {
  [a, b, c, d]
}

///|
fn dss_codes() -> Array[Array[Int]] {
  [[0], [0], [0], [0]]
}

///|
fn dss_has(actions : Array[@doubles.DoubleAction], want : @doubles.DoubleAction) -> Bool {
  for a in actions {
    if a == want {
      return true
    }
  }
  false
}

///|
test "ダブル自己交代: とんぼがえりは命中のあと控えに出て、後攻は控えを殴る" {
  crit_override(Some(false))
  let pivot = mk_move("とんぼがえり", "むし", @model.Physical, 70)
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let lead = dt_mon("Lead", "むし", 180, 160, 80, 40, 80, 200, pivot)
  let ally = dt_mon("Ally", "ノーマル", 180, 40, 80, 40, 80, 30, splash)
  let bench0 = dt_mon("Bench0", "ノーマル", 180, 40, 80, 40, 80, 20, splash)
  let bench1 = dt_mon("Bench1", "ノーマル", 180, 40, 80, 40, 80, 10, splash)
  let foe = dt_mon("Foe", "ノーマル", 180, 140, 80, 40, 80, 50, hit)
  let foe_ally = dt_mon("FoeAlly", "ノーマル", 180, 40, 80, 40, 80, 40, splash)
  let my = dss_four(lead, ally, bench0, bench1)
  let opp = dss_four(foe, foe_ally, dt_status("OB0", 15, 180), dt_status("OB1", 12, 180))
  let (_, field) = de_open(
    my, opp, dss_codes(), dss_codes(),
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.UseOn(0, @doubles.MyLeft)),
    Some(@doubles.Use(0)),
  )
  let pivot_dmg = double_move_mean(lead, foe, pivot)
  let hit_dmg = double_move_mean(foe, bench0, hit)
  assert_true(pivot_dmg > 0)
  assert_true(hit_dmg > 0)
  assert_eq(field.pos[0], 2)
  assert_eq(field.my_hp[0], 180)
  assert_eq(field.my_hp[2], 180 - hit_dmg)
  assert_eq(field.opp_hp[0], 180 - pivot_dmg)
  crit_override(None)
}

///|
test "ダブル自己交代: ボルトチェンジとクイックターンも命中後に交代する" {
  crit_override(Some(false))
  let names = ["ボルトチェンジ", "クイックターン"]
  let types = ["でんき", "みず"]
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  for n in 0..<names.length() {
    let pivot = mk_move(names[n], types[n], @model.Special, 70)
    let lead = dt_mon("Lead", types[n], 160, 40, 80, 160, 80, 180, pivot)
    let ally = dt_mon("Ally", "ノーマル", 160, 40, 80, 40, 80, 30, splash)
    let bench0 = dt_mon("Bench0", "ノーマル", 160, 40, 80, 40, 80, 20, splash)
    let bench1 = dt_mon("Bench1", "ノーマル", 160, 40, 80, 40, 80, 10, splash)
    let foe = dt_mon("Foe", "ノーマル", 160, 40, 80, 40, 80, 40, splash)
    let my = dss_four(lead, ally, bench0, bench1)
    let opp = dss_four(foe, foe, foe, foe)
    let (_, field) = de_open(
      my, opp, dss_codes(), dss_codes(),
      Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 1)),
      Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
    )
    assert_eq(field.pos[0], 3)
    assert_true(field.opp_hp[0] < 160)
  }
  crit_override(None)
}

///|
test "ダブル自己交代: 外れ・まもる・タイプ無効・使用者のひんしでは出ない" {
  crit_override(Some(false))
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let miss = mk_move("とんぼがえり", "むし", @model.Physical, 70, accuracy=0)
  let pivot = mk_move("とんぼがえり", "むし", @model.Physical, 70)
  let volt = mk_move("ボルトチェンジ", "でんき", @model.Special, 70)
  let wall = mk_move("まもる", "ノーマル", @model.Status, 0, priority=4)
  let ko = mk_move("たいあたり", "ノーマル", @model.Physical, 200)
  let lead_miss = dt_mon("Lead", "むし", 120, 160, 40, 40, 40, 200, miss)
  let lead = dt_mon("Lead", "むし", 120, 160, 40, 40, 40, 80, pivot)
  let volt_lead = dt_mon("Volt", "でんき", 120, 40, 40, 160, 40, 200, volt)
  let ally = dt_mon("Ally", "ノーマル", 120, 40, 80, 40, 80, 30, splash)
  let bench0 = dt_mon("Bench0", "ノーマル", 120, 40, 80, 40, 80, 20, splash)
  let bench1 = dt_mon("Bench1", "ノーマル", 120, 40, 80, 40, 80, 10, splash)
  let my_miss = dss_four(lead_miss, ally, bench0, bench1)
  let my = dss_four(lead, ally, bench0, bench1)
  let my_volt = dss_four(volt_lead, ally, bench0, bench1)
  let foe_splash = dt_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 40, splash)
  let foe_wall = dt_mon("Wall", "ノーマル", 200, 40, 80, 40, 80, 40, wall)
  let ground = dt_mon("Ground", "じめん", 200, 40, 80, 40, 80, 40, splash)
  let foe_ko = dt_mon("KO", "ノーマル", 200, 200, 80, 40, 80, 200, ko)
  let opp_splash = dss_four(foe_splash, foe_splash, foe_splash, foe_splash)
  let (_, missed) = de_open(
    my_miss, opp_splash, dss_codes(), dss_codes(),
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(missed.pos[0], 0)
  let opp_wall = dss_four(foe_wall, foe_splash, foe_splash, foe_splash)
  let (_, blocked) = de_open(
    my, opp_wall, dss_codes(), [[7], [0], [0], [0]],
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(blocked.pos[0], 0)
  let opp_ground = dss_four(ground, foe_splash, foe_splash, foe_splash)
  let (_, immune) = de_open(
    my_volt, opp_ground, dss_codes(), dss_codes(),
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(immune.pos[0], 0)
  let opp_ko = dss_four(foe_ko, foe_splash, foe_splash, foe_splash)
  let (_, fainted) = de_open(
    my, opp_ko, dss_codes(), dss_codes(),
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.UseOn(0, @doubles.MyLeft)),
    Some(@doubles.Use(0)),
  )
  assert_eq(fainted.my_hp[0], 0)
  assert_eq(fainted.pos[0], 0)
  crit_override(None)
}

///|
test "ダブル自己交代: 生きている控えが無い、または味方スロットにいる控えは出さない" {
  let pivot = mk_move("とんぼがえり", "むし", @model.Physical, 70)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let lead = dt_mon("Lead", "むし", 160, 120, 80, 40, 80, 100, pivot)
  let ally = dt_mon("Ally", "ノーマル", 160, 40, 80, 40, 80, 80, splash)
  let dead = dst_dead()
  let my_none = dss_four(lead, ally, dead, dead)
  let opp = dss_four(ally, ally, ally, ally)
  let state = fresh_field(my_none, opp)
  let none = legal_slot_actions(
    lead, [0], @doubles.MyLeft, field_of(state), bench_occupants(
      state, true, bench_squads(state, true),
    ),
  )
  assert_true(dss_has(none, @doubles.UseOn(0, @doubles.FoeLeft)))
  assert_true(!dss_has(none, @doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)))
  let bench0 = dt_mon("Bench0", "ノーマル", 160, 40, 80, 40, 80, 20, splash)
  let bench1 = dt_mon("Bench1", "ノーマル", 160, 40, 80, 40, 80, 10, splash)
  let my = dss_four(lead, ally, bench0, bench1)
  let live = fresh_field(my, opp)
  let acts = legal_slot_actions(
    lead, [0], @doubles.MyLeft, field_of(live), bench_occupants(
      live, true, bench_squads(live, true),
    ),
  )
  assert_true(dss_has(acts, @doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)))
  assert_true(dss_has(acts, @doubles.UseOnSwitch(0, @doubles.FoeLeft, 1)))
  assert_true(!dss_has(acts, @doubles.UseOn(0, @doubles.FoeLeft)))
  let joints = side_joints(lead, ally, [0], [0])
  for joint in joints {
    assert_true(!double_claims_conflict(joint.left, joint.right))
  }
}

///|
test "ダブル自己交代: 解決時に行き先が場にいれば出ない" {
  crit_override(Some(false))
  let pivot = mk_move("とんぼがえり", "むし", @model.Physical, 70)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let lead = dt_mon("Lead", "むし", 160, 140, 80, 40, 80, 200, pivot)
  let ally = dt_mon("Ally", "ノーマル", 160, 40, 80, 40, 80, 30, splash)
  let bench0 = dt_mon("Bench0", "ノーマル", 160, 40, 80, 40, 80, 20, splash)
  let bench1 = dt_mon("Bench1", "ノーマル", 160, 40, 80, 40, 80, 10, splash)
  let foe = dt_mon("Foe", "ノーマル", 160, 40, 80, 40, 80, 40, splash)
  let my = dss_four(lead, ally, bench0, bench1)
  let opp = dss_four(foe, foe, foe, foe)
  let (_, field) = de_open(
    my, opp, dss_codes(), dss_codes(),
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.BenchTo(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(field.pos[1], 2)
  assert_eq(field.pos[0], 0)
  crit_override(None)
}

///|
test "ダブル自己交代: ロールアウトも命中後に控えへ出す" {
  crit_override(Some(false))
  let pivot = mk_move("とんぼがえり", "むし", @model.Physical, 70)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let lead = dt_mon("Lead", "むし", 160, 140, 80, 40, 80, 120, pivot)
  let ally = dt_mon("Ally", "ノーマル", 160, 40, 80, 40, 80, 30, splash)
  let bench0 = dt_mon("Bench0", "ノーマル", 160, 40, 80, 40, 80, 20, splash)
  let bench1 = dt_mon("Bench1", "ノーマル", 160, 40, 80, 40, 80, 10, splash)
  let foe = dt_mon("Foe", "ノーマル", 160, 40, 80, 40, 80, 40, splash)
  let my = dss_four(lead, ally, bench0, bench1)
  let opp = dss_four(foe, foe, foe, foe)
  let state = fresh_field(my, opp)
  let actor : DoubleActor = {
    is_me: true,
    squad: 0,
    slot: @doubles.MyLeft,
    move_idx: 0,
    target_code: 0,
    chosen: Some(@doubles.FoeLeft),
    priority: 0,
    speed: 120,
    pivot_squad: 2,
  }
  resolve_actor_sampled(new_double_eval(), state, actor, seeded_rng(1), my, opp)
  assert_eq(state.pos[0], 2)
  assert_true(state.opp_hp[0] < 160)
  crit_override(None)
}

///|
fn dss_parting_shot() -> @model.Move {
  mk_move("すてゼリフ", "あく", @model.Status, 0, accuracy=100)
}

///|
fn dss_baton_pass() -> @model.Move {
  mk_move("バトンタッチ", "ノーマル", @model.Status, 0, accuracy=101)
}

///|
test "ダブルすてゼリフ: 攻撃と特攻を下げて控えへ出て、後攻は控えを殴り、このゆびとまれに吸われる" {
  crit_override(Some(false))
  let shot = dss_parting_shot()
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let follow = mk_move("このゆびとまれ", "ノーマル", @model.Status, 0, priority=2)
  let lead = dt_mon("Lead", "あく", 180, 80, 80, 40, 80, 200, shot)
  let ally = dt_mon("Ally", "ノーマル", 180, 40, 80, 40, 80, 30, splash)
  let bench0 = dt_mon("Bench0", "ノーマル", 180, 40, 80, 40, 80, 20, splash)
  let bench1 = dt_mon("Bench1", "ノーマル", 180, 40, 80, 40, 80, 10, splash)
  let foe = dt_mon("Foe", "ノーマル", 180, 140, 80, 40, 80, 50, hit)
  let foe_ally = dt_mon("FoeAlly", "ノーマル", 180, 40, 80, 40, 80, 40, splash)
  let my = dss_four(lead, ally, bench0, bench1)
  let opp = dss_four(foe, foe_ally, dt_status("OB0", 15, 180), dt_status("OB1", 12, 180))
  let (_, field) = de_open(
    my, opp, dss_codes(), dss_codes(),
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.UseOn(0, @doubles.MyLeft)),
    Some(@doubles.Use(0)),
  )
  let lowered_dmg = double_move_mean(foe, bench0, hit, stage=-1)
  assert_true(lowered_dmg > 0)
  assert_eq(field.pos[0], 2)
  assert_eq(field_rank(field, 2, 0), -1)
  assert_eq(field_rank(field, 2, 2), -1)
  assert_eq(field.my_hp[0], 180)
  assert_eq(field.my_hp[2], 180 - lowered_dmg)
  // このゆびとまれ: 相手左を狙ったすてゼリフが相手右に吸われ、相手右の攻撃・特攻が下がって交代する。
  let foe_draw = dt_mon("Draw", "ノーマル", 180, 40, 80, 40, 80, 40, follow)
  let opp_draw = dss_four(foe, foe_draw, dt_status("OB0", 15, 180), dt_status("OB1", 12, 180))
  let (_, redir) = de_open(
    my, opp_draw, dss_codes(), [[0], [7], [0], [0]],
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(redir.pos[0], 2)
  assert_eq(field_rank(redir, 2, 0), 0)
  assert_eq(field_rank(redir, 3, 0), -1)
  assert_eq(field_rank(redir, 3, 2), -1)
  crit_override(None)
}

///|
test "ダブルすてゼリフ: クリアボディ・フラワーベール・まもる・ぼうおん・下限では交代しない" {
  crit_override(Some(false))
  let shot = dss_parting_shot()
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let wall = mk_move("まもる", "ノーマル", @model.Status, 0, priority=4)
  let lead = dt_mon("Lead", "あく", 160, 80, 80, 40, 80, 200, shot)
  let mold = { ..lead, ability: "かたやぶり" }
  let ally = dt_mon("Ally", "ノーマル", 160, 40, 80, 40, 80, 30, splash)
  let bench0 = dt_mon("Bench0", "ノーマル", 160, 40, 80, 40, 80, 20, splash)
  let bench1 = dt_mon("Bench1", "ノーマル", 160, 40, 80, 40, 80, 10, splash)
  let my = dss_four(lead, ally, bench0, bench1)
  let my_mold = dss_four(mold, ally, bench0, bench1)
  let plain = dt_mon("Foe", "ノーマル", 160, 40, 80, 40, 80, 40, splash)
  // クリアボディ: 下がらず交代しない。かたやぶりは貫通して交代する。
  let clear = { ..plain, ability: "クリアボディ" }
  let opp_clear = dss_four(clear, plain, plain, plain)
  let (_, cb) = de_open(
    my, opp_clear, dss_codes(), dss_codes(),
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(cb.pos[0], 0)
  assert_eq(field_rank(cb, 2, 0), 0)
  assert_eq(field_rank(cb, 2, 2), 0)
  let (_, cb_mb) = de_open(
    my_mold, opp_clear, dss_codes(), dss_codes(),
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(cb_mb.pos[0], 2)
  assert_eq(field_rank(cb_mb, 2, 0), -1)
  assert_eq(field_rank(cb_mb, 2, 2), -1)
  // 味方のフラワーベール（くさ対象）: 下がらず交代しない。
  let grass = dt_mon("Grass", "くさ", 160, 40, 80, 40, 80, 40, splash)
  let veil = { ..plain, ability: "フラワーベール" }
  let opp_veil = dss_four(grass, veil, plain, plain)
  let (_, fv) = de_open(
    my, opp_veil, dss_codes(), dss_codes(),
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(fv.pos[0], 0)
  assert_eq(field_rank(fv, 2, 0), 0)
  assert_eq(field_rank(fv, 2, 2), 0)
  // まもる: 下がらず交代しない。
  let foe_wall = dt_mon("Wall", "ノーマル", 160, 40, 80, 40, 80, 40, wall)
  let opp_wall = dss_four(foe_wall, plain, plain, plain)
  let (_, prot) = de_open(
    my, opp_wall, dss_codes(), [[7], [0], [0], [0]],
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(prot.pos[0], 0)
  assert_eq(field_rank(prot, 2, 0), 0)
  // ぼうおん: 下がらず交代しない。かたやぶりは貫通して交代する。
  let deaf = { ..plain, ability: "ぼうおん" }
  let opp_deaf = dss_four(deaf, plain, plain, plain)
  let (_, sp) = de_open(
    my, opp_deaf, dss_codes(), dss_codes(),
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(sp.pos[0], 0)
  assert_eq(field_rank(sp, 2, 0), 0)
  let (_, sp_mb) = de_open(
    my_mold, opp_deaf, dss_codes(), dss_codes(),
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(sp_mb.pos[0], 2)
  assert_eq(field_rank(sp_mb, 2, 0), -1)
  // 下限 (-2, -2): 動かないので交代しない。
  let opp_plain = dss_four(plain, plain, plain, plain)
  let floored = fresh_field(my, opp_plain)
  set_rank(floored, 2, 0, -2)
  set_rank(floored, 2, 2, -2)
  let (_, fl) = resolve_opening_turn(
    new_double_eval(), floored, my, opp_plain, dss_codes(), dss_codes(),
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(fl.pos[0], 0)
  assert_eq(field_rank(fl, 2, 0), -2)
  assert_eq(field_rank(fl, 2, 2), -2)
  crit_override(None)
}

///|
test "ダブルすてゼリフ: まけんき・あまのじゃく・ミラーアーマー・しろいハーブでは交代する" {
  crit_override(Some(false))
  let shot = dss_parting_shot()
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let lead = dt_mon("Lead", "あく", 160, 80, 80, 40, 80, 200, shot)
  let ally = dt_mon("Ally", "ノーマル", 160, 40, 80, 40, 80, 30, splash)
  let bench0 = dt_mon("Bench0", "ノーマル", 160, 40, 80, 40, 80, 20, splash)
  let bench1 = dt_mon("Bench1", "ノーマル", 160, 40, 80, 40, 80, 10, splash)
  let my = dss_four(lead, ally, bench0, bench1)
  let plain = dt_mon("Foe", "ノーマル", 160, 40, 80, 40, 80, 40, splash)
  // まけんき: 攻撃 -1 / 特攻 -1 が先に入り、まけんき +2 が 2 回乗って攻撃 +3 / 特攻 -1、交代する。
  let opp_def = dss_four({ ..plain, ability: "まけんき" }, plain, plain, plain)
  let (_, def_f) = de_open(
    my, opp_def, dss_codes(), dss_codes(),
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(def_f.pos[0], 2)
  assert_eq(field_rank(def_f, 2, 0), 3)
  assert_eq(field_rank(def_f, 2, 2), -1)
  // あまのじゃく: 攻撃 +1 / 特攻 +1 で boost が成功するので交代する。
  let opp_con = dss_four({ ..plain, ability: "あまのじゃく" }, plain, plain, plain)
  let (_, con_f) = de_open(
    my, opp_con, dss_codes(), dss_codes(),
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(con_f.pos[0], 2)
  assert_eq(field_rank(con_f, 2, 0), 1)
  assert_eq(field_rank(con_f, 2, 2), 1)
  // ミラーアーマー: シングル #307 と同じ扱い（所持者に低下が乗り交代する）。
  let opp_ma = dss_four({ ..plain, ability: "ミラーアーマー" }, plain, plain, plain)
  let (_, ma_f) = de_open(
    my, opp_ma, dss_codes(), dss_codes(),
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(ma_f.pos[0], 2)
  assert_eq(field_rank(ma_f, 2, 0), -1)
  assert_eq(field_rank(ma_f, 2, 2), -1)
  // しろいハーブ: 下がったあと戻して消費するが、命中前の判定で交代する。
  let opp_wh = dss_four({ ..plain, item: "しろいハーブ" }, plain, plain, plain)
  let (_, wh_f) = de_open(
    my, opp_wh, dss_codes(), dss_codes(),
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(wh_f.pos[0], 2)
  assert_eq(field_rank(wh_f, 2, 0), 0)
  assert_eq(field_rank(wh_f, 2, 2), 0)
  assert_true(item_used(wh_f, false, 0))
  crit_override(None)
}

///|
test "ダブル自己交代: バインド中でもすてゼリフは交代を残し、バトンタッチは外す" {
  let shot = dss_parting_shot()
  let baton = dss_baton_pass()
  let bind_mv = mk_move("ほのおのうず", "ほのお", @model.Special, 35)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let lead = mk_combatant(
    mk_pokemon("Lead", "ノーマル", "", 160, 80, 80, 40, 80, 120),
    [shot, baton],
  )
  let ally = dt_mon("Ally", "ノーマル", 160, 40, 80, 40, 80, 30, splash)
  let bench0 = dt_mon("Bench0", "ノーマル", 160, 40, 80, 40, 80, 20, splash)
  let bench1 = dt_mon("Bench1", "ノーマル", 160, 40, 80, 40, 80, 10, splash)
  let foe = dt_mon("Foe", "ほのお", 160, 40, 80, 40, 80, 40, bind_mv)
  let my = dss_four(lead, ally, bench0, bench1)
  let opp = dss_four(foe, ally, ally, ally)
  let state = fresh_field(my, opp)
  assert_eq(state.bind_live, 1)
  state.bind = with_nibble(state.bind, 0, 4)
  state.bind_src = with_nibble(state.bind_src, 0, bind_src_code(false, 0))
  let acts = raw_slot_actions(
    state, true, true, my, opp, [[0, 7], [0], [0], [0]],
  )
  assert_true(dss_has(acts, @doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)))
  assert_true(dss_has(acts, @doubles.UseOnSwitch(0, @doubles.FoeLeft, 1)))
  assert_true(dss_has(acts, @doubles.Use(1)))
  assert_true(!dss_has(acts, @doubles.UseSwitch(1, 0)))
  assert_true(!dss_has(acts, @doubles.UseSwitch(1, 1)))
  assert_true(!dss_has(acts, @doubles.BenchTo(0)))
}

///|
test "ダブルバトンタッチ: 長さ7のランク・こんらん・急所ブーストを渡し、メロメロ・もらいびは消す" {
  crit_override(Some(true))
  let baton = dss_baton_pass()
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let wall = mk_move("まもる", "ノーマル", @model.Status, 0, priority=4)
  let conf = { ..mk_move("あやしいひかり", "ゴースト", @model.Status, 0), confusion_chance: 100 }
  let lead = { ..dt_mon("Lead", "ノーマル", 180, 40, 80, 40, 80, 200, baton), ability: "もらいび" }
  let ally = dt_mon("Ally", "ノーマル", 180, 40, 80, 40, 80, 30, conf)
  let bench0 = dt_mon("Bench0", "ノーマル", 180, 40, 80, 40, 80, 20, hit)
  let bench1 = dt_mon("Bench1", "ノーマル", 180, 40, 80, 40, 80, 10, hit)
  let foe = dt_mon("Foe", "ノーマル", 180, 140, 80, 40, 80, 50, hit)
  let foe_wall = dt_mon("Wall", "ノーマル", 180, 40, 80, 40, 80, 40, wall)
  let my = dss_four(lead, ally, bench0, bench1)
  let opp = dss_four(foe, foe_wall, dt_status("OB0", 15, 180), dt_status("OB1", 12, 180))
  // 直接の交代: 長さ 7 のランク・こんらん・急所ブーストを残し、メロメロ・もらいびは消す。
  let direct = fresh_field(my, opp)
  write_ranks(direct, 0, [2, 1, -1, 1, -1, 1, 2])
  direct.confusion = with_nibble(direct.confusion, 0, 4)
  direct.attract = with_nibble(direct.attract, 0, 1)
  direct.crit[0] = 2
  direct.flash = with_flag(direct.flash, 0, true)
  set_slot_squad(direct, 0, 2, baton=true)
  assert_eq(direct.pos[0], 2)
  assert_eq(read_ranks(direct, 0), [2, 1, -1, 1, -1, 1, 2])
  assert_eq(nibble_at(direct.confusion, 0), 4)
  assert_eq(direct.crit[0], 2)
  assert_eq(nibble_at(direct.attract, 0), 0)
  assert_eq(flag_at(direct.flash, 0), 0)
  let plain_sw = fresh_field(my, opp)
  plain_sw.confusion = with_nibble(plain_sw.confusion, 0, 4)
  set_slot_squad(plain_sw, 0, 2)
  assert_eq(plain_sw.pos[0], 2)
  assert_eq(nibble_at(plain_sw.confusion, 0), 0)
  // ターン解決: まもるを抜け、ランクと急所ブーストを残して後攻は控えを殴る。
  crit_override(Some(false))
  let st = fresh_field(my, opp)
  write_ranks(st, 0, [2, 2, 1, 0, -1, 1, 0])
  st.crit[0] = 2
  let (_, field) = resolve_opening_turn(
    new_double_eval(), st, my, opp, [[7], [0], [0], [0]], [[0], [7], [0], [0]],
    Some(@doubles.UseSwitch(0, 0)),
    Some(@doubles.Use(0)),
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
    Some(@doubles.Use(0)),
  )
  let boosted_def_dmg = double_move_mean(foe, bench0, hit, def_stage=2)
  assert_eq(field.pos[0], 2)
  assert_eq(read_ranks(field, 0), [2, 2, 1, 0, -1, 1, 0])
  assert_eq(field.crit[0], 2)
  assert_eq(field.my_hp[0], 180)
  assert_eq(field.my_hp[2], 180 - boosted_def_dmg)
  crit_override(None)
}

///|
test "ダブルバトンタッチ: 味方スロットの控えや競合は出さず、控え無しは Use のまま" {
  let baton = dss_baton_pass()
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let lead = dt_mon("Lead", "ノーマル", 160, 40, 80, 40, 80, 200, baton)
  let ally = dt_mon("Ally", "ノーマル", 160, 40, 80, 40, 80, 30, splash)
  let bench0 = dt_mon("Bench0", "ノーマル", 160, 40, 80, 40, 80, 20, splash)
  let bench1 = dt_mon("Bench1", "ノーマル", 160, 40, 80, 40, 80, 10, splash)
  let foe = dt_mon("Foe", "ノーマル", 160, 40, 80, 40, 80, 40, splash)
  let my_none = dss_four(lead, ally, dst_dead(), dst_dead())
  let opp = dss_four(foe, foe, foe, foe)
  let none_st = fresh_field(my_none, opp)
  let none_acts = legal_slot_actions(
    lead, [7], @doubles.MyLeft, field_of(none_st), bench_occupants(
      none_st, true, bench_squads(none_st, true),
    ),
  )
  assert_true(dss_has(none_acts, @doubles.Use(0)))
  assert_true(!dss_has(none_acts, @doubles.UseSwitch(0, 0)))
  let my = dss_four(lead, ally, bench0, bench1)
  let joints = side_joints(lead, ally, [7], [0])
  for joint in joints {
    assert_true(!double_claims_conflict(joint.left, joint.right))
  }
  // 解決時に味方がすでに bench0 を場へ出していたらバトンタッチは出ない。
  let (_, conflict) = de_open(
    my, opp, [[7], [0], [0], [0]], dss_codes(),
    Some(@doubles.UseSwitch(0, 0)),
    Some(@doubles.BenchTo(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(conflict.pos[1], 2)
  assert_eq(conflict.pos[0], 0)
}

///|
test "ダブルすてゼリフ・バトンタッチ: ロールアウト (MC) でも同様に解決する" {
  crit_override(Some(false))
  let shot = dss_parting_shot()
  let baton = dss_baton_pass()
  let conf = { ..mk_move("あやしいひかり", "ゴースト", @model.Status, 0), confusion_chance: 100 }
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let lead_ps = dt_mon("LeadPS", "あく", 160, 80, 80, 40, 80, 200, shot)
  let lead_bp = dt_mon("LeadBP", "ノーマル", 160, 80, 80, 40, 80, 200, baton)
  let ally = dt_mon("Ally", "ノーマル", 160, 40, 80, 40, 80, 30, conf)
  let bench0 = dt_mon("Bench0", "ノーマル", 160, 40, 80, 40, 80, 20, splash)
  let bench1 = dt_mon("Bench1", "ノーマル", 160, 40, 80, 40, 80, 10, splash)
  let foe = dt_mon("Foe", "ノーマル", 160, 40, 80, 40, 80, 40, splash)
  // MC すてゼリフ: 通常は低下して交代、クリアボディとぼうおんは交代せず、まけんきは +3 / -1 で交代。
  let my_ps = dss_four(lead_ps, ally, bench0, bench1)
  let opp_plain = dss_four(foe, foe, foe, foe)
  let actor_ps : DoubleActor = {
    is_me: true,
    squad: 0,
    slot: @doubles.MyLeft,
    move_idx: 0,
    target_code: 0,
    chosen: Some(@doubles.FoeLeft),
    priority: 0,
    speed: 200,
    pivot_squad: 2,
  }
  let s_ps = fresh_field(my_ps, opp_plain)
  resolve_actor_sampled(new_double_eval(), s_ps, actor_ps, seeded_rng(1), my_ps, opp_plain)
  assert_eq(s_ps.pos[0], 2)
  assert_eq(field_rank(s_ps, 2, 0), -1)
  assert_eq(field_rank(s_ps, 2, 2), -1)
  let opp_cb = dss_four({ ..foe, ability: "クリアボディ" }, foe, foe, foe)
  let s_cb = fresh_field(my_ps, opp_cb)
  resolve_actor_sampled(new_double_eval(), s_cb, actor_ps, seeded_rng(1), my_ps, opp_cb)
  assert_eq(s_cb.pos[0], 0)
  assert_eq(field_rank(s_cb, 2, 0), 0)
  let opp_sp = dss_four({ ..foe, ability: "ぼうおん" }, foe, foe, foe)
  let s_sp = fresh_field(my_ps, opp_sp)
  resolve_actor_sampled(new_double_eval(), s_sp, actor_ps, seeded_rng(1), my_ps, opp_sp)
  assert_eq(s_sp.pos[0], 0)
  let opp_def = dss_four({ ..foe, ability: "まけんき" }, foe, foe, foe)
  let s_def = fresh_field(my_ps, opp_def)
  resolve_actor_sampled(new_double_eval(), s_def, actor_ps, seeded_rng(1), my_ps, opp_def)
  assert_eq(s_def.pos[0], 2)
  assert_eq(field_rank(s_def, 2, 0), 3)
  assert_eq(field_rank(s_def, 2, 2), -1)
  // MC バトンタッチ: 長さ 7 のランク・急所ブーストを残して交代する。
  let my_bp = dss_four(lead_bp, ally, bench0, bench1)
  let s_bp = fresh_field(my_bp, opp_plain)
  write_ranks(s_bp, 0, [2, 0, 1, 0, 1, 1, 2])
  s_bp.crit[0] = 2
  let actor_bp : DoubleActor = {
    is_me: true,
    squad: 0,
    slot: @doubles.MyLeft,
    move_idx: 0,
    target_code: 7,
    chosen: None,
    priority: 0,
    speed: 200,
    pivot_squad: 2,
  }
  resolve_actor_sampled(new_double_eval(), s_bp, actor_bp, seeded_rng(1), my_bp, opp_plain)
  assert_eq(s_bp.pos[0], 2)
  assert_eq(read_ranks(s_bp, 0), [2, 0, 1, 0, 1, 1, 2])
  assert_eq(s_bp.crit[0], 2)
  crit_override(None)
}

///|
test "ダブルすてゼリフ・バトンタッチ: 刈り込みはすてゼリフを落とさず、DP 値にも反映される" {
  crit_override(Some(false))
  let shot = dss_parting_shot()
  let uturn = mk_move("とんぼがえり", "むし", @model.Physical, 70)
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let both = mk_combatant(
    mk_pokemon("Both", "あく", "", 160, 120, 80, 40, 80, 180),
    [uturn, shot],
  )
  let foe = dt_mon("Foe", "ノーマル", 180, 140, 80, 40, 80, 50, hit)
  let kept = prune_slot_actions(
    new_double_eval(),
    both,
    [0, 0],
    [
      @doubles.UseOnSwitch(0, @doubles.FoeLeft, 0),
      @doubles.UseOnSwitch(1, @doubles.FoeLeft, 0),
    ],
    [foe],
    [both],
    true,
  )
  assert_true(dss_has(kept, @doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)))
  assert_true(dss_has(kept, @doubles.UseOnSwitch(1, @doubles.FoeLeft, 0)))
  // DP: すてゼリフで相手の攻撃を下げてゴースト控えへ出ると、はねるより DP 値が上がる。
  let lead_ps = dt_mon("LeadPS", "ノーマル", 180, 40, 80, 40, 80, 200, shot)
  let lead_sp = dt_mon("LeadSP", "ノーマル", 180, 40, 80, 40, 80, 200, splash)
  let ally = dt_mon("Ally", "ノーマル", 180, 40, 80, 40, 80, 30, splash)
  let ghost = dt_mon("Ghost", "ゴースト", 180, 40, 80, 40, 80, 20, splash)
  let opp = dss_four(foe, ally, ally, ally)
  let v_ps = double_dp_cell(
    new_double_eval(),
    dss_four(lead_ps, ally, ghost, ally),
    opp,
    dss_codes(),
    dss_codes(),
    NashSolverConfig::default(),
    1,
  )
  let v_sp = double_dp_cell(
    new_double_eval(),
    dss_four(lead_sp, ally, ghost, ally),
    opp,
    dss_codes(),
    dss_codes(),
    NashSolverConfig::default(),
    1,
  )
  assert_true(v_ps > v_sp)
  // DP 深さ 2: 攻撃 +2 を持った先発がバトンタッチで控えの攻撃役へ渡すと、通常交代より値が高い。
  let baton = dss_baton_pass()
  let passer = dt_mon("Passer", "ノーマル", 180, 40, 80, 40, 80, 200, baton)
  let plain_lead = dt_mon("Plain", "ノーマル", 180, 40, 80, 40, 80, 200, splash)
  let sweeper = dt_mon("Sweeper", "ノーマル", 180, 160, 80, 40, 80, 150, hit)
  let wall_foe = dt_mon("Wall", "ノーマル", 400, 40, 80, 40, 80, 30, splash)
  let bp_my = dss_four(passer, ally, sweeper, ally)
  let no_my = dss_four(plain_lead, ally, sweeper, ally)
  let bp_opp = dss_four(wall_foe, wall_foe, wall_foe, wall_foe)
  let st_bp = fresh_field(bp_my, bp_opp)
  set_rank(st_bp, 0, 0, 2)
  let st_no = fresh_field(no_my, bp_opp)
  set_rank(st_no, 0, 0, 2)
  let v_bp = double_dp_value(
    new_dp_search(), new_double_eval(), st_bp, 2, bp_my, bp_opp,
    [[7], [0], [0], [0]], dss_codes(), NashSolverConfig::default(),
  )
  let v_no = double_dp_value(
    new_dp_search(), new_double_eval(), st_no, 2, no_my, bp_opp,
    dss_codes(), dss_codes(), NashSolverConfig::default(),
  )
  assert_true(v_bp > v_no)
  crit_override(None)
}

///|
test "ダブルすてゼリフ: 命中率 0 の外れ枝では低下も交代もしない" {
  crit_override(Some(false))
  let shot = mk_move("すてゼリフ", "あく", @model.Status, 0, accuracy=0)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let lead = dt_mon("Lead", "あく", 160, 80, 80, 40, 80, 200, shot)
  let ally = dt_mon("Ally", "ノーマル", 160, 40, 80, 40, 80, 30, splash)
  let bench0 = dt_mon("Bench0", "ノーマル", 160, 40, 80, 40, 80, 20, splash)
  let bench1 = dt_mon("Bench1", "ノーマル", 160, 40, 80, 40, 80, 10, splash)
  let foe = dt_mon("Foe", "ノーマル", 160, 40, 80, 40, 80, 40, splash)
  let my = dss_four(lead, ally, bench0, bench1)
  let opp = dss_four(foe, foe, foe, foe)
  let (_, field) = de_open(
    my, opp, dss_codes(), dss_codes(),
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(field.pos[0], 0)
  assert_eq(field_rank(field, 2, 0), 0)
  assert_eq(field_rank(field, 2, 2), 0)
  crit_override(None)
}

///|
test "ダブルすてゼリフ: ロールアウトは外れた試行で低下も交代もせず、命中した試行だけ交代する" {
  crit_override(Some(false))
  let shot = mk_move("すてゼリフ", "あく", @model.Status, 0, accuracy=50)
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let lead = dt_mon("Lead", "あく", 160, 80, 80, 40, 80, 200, shot)
  let ally = dt_mon("Ally", "ノーマル", 160, 40, 80, 40, 80, 30, splash)
  let bench0 = dt_mon("Bench0", "ノーマル", 160, 40, 80, 40, 80, 20, splash)
  let bench1 = dt_mon("Bench1", "ノーマル", 160, 40, 80, 40, 80, 10, splash)
  let foe = dt_mon("Foe", "ノーマル", 160, 40, 80, 40, 80, 40, splash)
  let my = dss_four(lead, ally, bench0, bench1)
  let opp = dss_four(foe, foe, foe, foe)
  let actor : DoubleActor = {
    is_me: true,
    squad: 0,
    slot: @doubles.MyLeft,
    move_idx: 0,
    target_code: 0,
    chosen: Some(@doubles.FoeLeft),
    priority: 0,
    speed: 200,
    pivot_squad: 2,
  }
  let mut hits = 0
  let mut misses = 0
  let mut seed = 1UL
  while seed <= 40UL {
    let s = fresh_field(my, opp)
    resolve_actor_sampled(new_double_eval(), s, actor, seeded_rng(seed), my, opp)
    if s.pos[0] == 2 {
      hits = hits + 1
      assert_eq(field_rank(s, 2, 0), -1)
      assert_eq(field_rank(s, 2, 2), -1)
    } else {
      misses = misses + 1
      assert_eq(s.pos[0], 0)
      assert_eq(field_rank(s, 2, 0), 0)
      assert_eq(field_rank(s, 2, 2), 0)
    }
    seed = seed + 1UL
  }
  assert_true(hits > 0)
  assert_true(misses > 0)
  crit_override(None)
}

///|
test "ダブルすてゼリフ: いたずらごころでもあくに低下して交代する（シングルの判定と同じ。あく無効は未対応）" {
  crit_override(Some(false))
  let shot = dss_parting_shot()
  let splash = mk_move("はねる", "ノーマル", @model.Status, 0)
  let lead = { ..dt_mon("Lead", "あく", 160, 80, 80, 40, 80, 200, shot), ability: "いたずらごころ" }
  let ally = dt_mon("Ally", "ノーマル", 160, 40, 80, 40, 80, 30, splash)
  let bench0 = dt_mon("Bench0", "ノーマル", 160, 40, 80, 40, 80, 20, splash)
  let bench1 = dt_mon("Bench1", "ノーマル", 160, 40, 80, 40, 80, 10, splash)
  let dark = dt_mon("Dark", "あく", 160, 40, 80, 40, 80, 40, splash)
  let my = dss_four(lead, ally, bench0, bench1)
  let opp = dss_four(dark, dark, dark, dark)
  assert_true(!status_move_fails_on_foe(lead, shot, dark, @model.Weather::None))
  let (_, field) = de_open(
    my, opp, dss_codes(), dss_codes(),
    Some(@doubles.UseOnSwitch(0, @doubles.FoeLeft, 0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), Some(@doubles.Use(0)),
  )
  assert_eq(field.pos[0], 2)
  assert_eq(field_rank(field, 2, 0), -1)
  assert_eq(field_rank(field, 2, 2), -1)
  let actor : DoubleActor = {
    is_me: true,
    squad: 0,
    slot: @doubles.MyLeft,
    move_idx: 0,
    target_code: 0,
    chosen: Some(@doubles.FoeLeft),
    priority: 0,
    speed: 200,
    pivot_squad: 2,
  }
  let s = fresh_field(my, opp)
  resolve_actor_sampled(new_double_eval(), s, actor, seeded_rng(1), my, opp)
  assert_eq(s.pos[0], 2)
  assert_eq(field_rank(s, 2, 0), -1)
  crit_override(None)
}
