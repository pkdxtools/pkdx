///|
/// きあいだめ / ドラゴンエールの付与・排他・交代リセット・毒判定（シングル /
/// ダブル共通の純粋ヘルパと状態関数）。
fn cb_single_state() -> SwitchingGameState {
  { ..ss_state(200, 200, @model.None, @model.None), my_crit_boost: [0, 0], opp_crit_boost: [0, 0] }
}

///|
test "crit boost (single): きあいだめ sets the user's slot to 2, is idempotent and is no-op under PKDX_NO_CRIT" {
  crit_override(Some(true))
  let st = cb_single_state()
  let mv = crit_move("きあいだめ", "ノーマル", @model.Status, 0)
  match focus_energy_or_none(st, true, 1, mv) {
    Some(outs) => {
      assert_eq(outs.length(), 1)
      let (p, next) = outs[0]
      assert_eq(p, 1.0)
      assert_eq(next.my_crit_boost[1], 2)
      assert_eq(next.my_crit_boost[0], 0)
      assert_eq(next.opp_crit_boost[1], 0)
      // 既に付いていれば何も変わらない (排他 / 二重付与は失敗)。
      match focus_energy_or_none(next, true, 1, mv) {
        Some(again) => assert_eq(again[0].1.my_crit_boost[1], 2)
        None => assert_true(false)
      }
    }
    None => assert_true(false)
  }
  // 相手側の付与は相手の配列に入る。
  match focus_energy_or_none(st, false, 0, mv) {
    Some(outs) => assert_eq(outs[0].1.opp_crit_boost[0], 2)
    None => assert_true(false)
  }
  // 他の技は対象外。
  let tackle = crit_move("たいあたり", "ノーマル", @model.Physical, 40)
  assert_eq(focus_energy_or_none(st, true, 0, tackle) is None, true)
  // PKDX_NO_CRIT=1 では付与しない（旧 DP 木のまま）。
  crit_override(Some(false))
  assert_eq(focus_energy_or_none(st, true, 1, mv) is None, true)
  crit_override(None)
}

///|
test "crit boost: switching out clears only the switched-out slot, and out-of-range is a no-op" {
  let b = [2, 1, 2]
  clear_crit_boost_slot(b, 1)
  assert_eq(b[0], 2)
  assert_eq(b[1], 0)
  assert_eq(b[2], 2)
  clear_crit_boost_slot(b, 7)
  assert_eq(b.length(), 3)
  // 未追跡 (長さ 0) は読みも書きも 0 / no-op。
  let empty : Array[Int] = []
  assert_eq(crit_boost_at(empty, 0), 0)
  clear_crit_boost_slot(empty, 0)
  assert_eq(empty.length(), 0)
}

///|
test "crit boost (single): mc_apply_focus_energy only touches the user slot and only for きあいだめ" {
  crit_override(Some(true))
  let b = [0, 0]
  mc_apply_focus_energy(crit_move("たいあたり", "ノーマル", @model.Physical, 40), b, 0)
  assert_eq(b[0], 0)
  mc_apply_focus_energy(crit_move("きあいだめ", "ノーマル", @model.Status, 0), b, 1)
  assert_eq(b[0], 0)
  assert_eq(b[1], 2)
  crit_override(Some(false))
  let c = [0, 0]
  mc_apply_focus_energy(crit_move("きあいだめ", "ノーマル", @model.Status, 0), c, 0)
  assert_eq(c[0], 0)
  crit_override(None)
}

///|
test "crit boost: poison codes (毒 = 3, もうどく = 100 + n) and the lookup helpers" {
  assert_eq(is_poisoned_code(3), true)
  assert_eq(is_poisoned_code(100), true)
  assert_eq(is_poisoned_code(105), true)
  assert_eq(is_poisoned_code(2), false)
  assert_eq(is_poisoned_code(0), false)
  assert_eq(is_poisoned_code(200), false)
  assert_eq(is_poisoned_status(@model.Poison), true)
  assert_eq(is_poisoned_status(@model.BadPoison(1)), true)
  assert_eq(is_poisoned_status(@model.Burn), false)
  assert_eq(flag_at_or_false([true], 0), true)
  assert_eq(flag_at_or_false([true], 3), false)
}

///|
fn cb_double_fixture() -> (DoubleFieldHp, Array[Combatant], Array[Combatant]) {
  let my = [
    crit_mk(crit_pokemon("ドラゴン", "ドラゴン", "", 150, 100, 100, 100, 100, 100), [crit_move("たいあたり", "ノーマル", @model.Physical, 40)]),
    crit_mk(crit_pokemon("ノーマル", "ノーマル", "", 150, 100, 100, 100, 100, 100), [crit_move("たいあたり", "ノーマル", @model.Physical, 40)]),
  ]
  let opp = [
    crit_mk(crit_pokemon("相手A", "ノーマル", "", 150, 100, 100, 100, 100, 100), [crit_move("たいあたり", "ノーマル", @model.Physical, 40)]),
    crit_mk(crit_pokemon("相手B", "ノーマル", "", 150, 100, 100, 100, 100, 100), [crit_move("たいあたり", "ノーマル", @model.Physical, 40)]),
  ]
  let s = fresh_field(my, opp)
  s.pos[0] = 0
  s.pos[1] = 1
  s.pos[2] = 0
  s.pos[3] = 1
  (s, my, opp)
}

///|
test "crit boost (double): きあいだめ marks the origin slot; ドラゴンエール marks the ally by receiver type; they exclude each other" {
  crit_override(Some(true))
  let (s, my, opp) = cb_double_fixture()
  // きあいだめ (自分の左 = 0)
  mark_double_focus_energy(s, @doubles.MyLeft)
  assert_eq(s.crit[0], 2)
  // 既に 2 なら変わらない。
  mark_double_focus_energy(s, @doubles.MyLeft)
  assert_eq(s.crit[0], 2)
  // ドラゴンエール: 使用者は左 (0)、味方は右 (1)。味方はノーマルなので 1。
  let cheer_actor : DoubleActor = {
    is_me: true,
    squad: 0,
    slot: @doubles.MyLeft,
    move_idx: 0,
    target_code: 0,
    chosen: Some(@doubles.MyRight),
    priority: 0,
    speed: 0,
    pivot_squad: -1,
  }
  // 排他は受け手 (味方・右) の揮発で見る (Showdown dragoncheer.onStart)。使用者の
  // きあいだめは味方に効かないので、味方 (右) は未付与なので 1 が付く。
  mark_double_dragon_cheer(s, cheer_actor, my, opp)
  assert_eq(s.crit[1], 1)
  // 受け手が既に きあいだめ (2) なら失敗する。
  s.crit[1] = 2
  mark_double_dragon_cheer(s, cheer_actor, my, opp)
  assert_eq(s.crit[1], 2)
  // 別の盤面で、右にドラゴンエール。右の squad は 1 (ノーマル) → 1。
  let (t, my2, opp2) = cb_double_fixture()
  mark_double_dragon_cheer(t, cheer_actor, my2, opp2)
  assert_eq(t.crit[1], 1)
  // 受け手がドラゴンなら 2: 右の squad を 0 (ドラゴン) に置き換える。
  let (u, my3, opp3) = cb_double_fixture()
  u.pos[1] = 0
  mark_double_dragon_cheer(u, cheer_actor, my3, opp3)
  assert_eq(u.crit[1], 2)
  // 味方が居ない (ひんし) なら失敗。
  let (w, my4, opp4) = cb_double_fixture()
  w.my_hp[1] = 0
  mark_double_dragon_cheer(w, cheer_actor, my4, opp4)
  assert_eq(w.crit[1], 0)
  // 相手に付けるのは対象外 (chosen が味方でないなら変わらない)。
  let foe_pick : DoubleActor = { ..cheer_actor, chosen: Some(@doubles.FoeLeft) }
  let (x, my5, opp5) = cb_double_fixture()
  mark_double_dragon_cheer(x, foe_pick, my5, opp5)
  assert_eq(x.crit[2], 0)
  assert_eq(x.crit[1], 0)
  crit_override(None)
}

///|
test "crit boost (double): PKDX_NO_CRIT=1 leaves the double state untouched via the helpers' callers" {
  crit_override(Some(false))
  let (s, _, _) = cb_double_fixture()
  // 呼び出し側 (eval_actor_move) は crit_enabled() で分岐する。ここでは付与関数の
  // 前提 (crit_enabled が false) を確かめる。
  assert_eq(crit_enabled(), false)
  assert_eq(double_crit_at(s, 0), 0)
  crit_override(None)
}

///|
test "crit boost (double): clear on leave resets only that slot; double_side_poison follows living order" {
  let (s, _, opp) = cb_double_fixture()
  s.crit[0] = 2
  s.crit[2] = 1
  clear_double_crit_slot(s, 0)
  assert_eq(s.crit[0], 0)
  assert_eq(s.crit[2], 1)
  // 相手 0 が毒、相手 1 は健康。両方生存なら [true, false]。
  s.opp_status[0] = 3
  let flags = double_side_poison(s, false, s.opp_hp, opp.length())
  assert_eq(flags.length(), 2)
  assert_eq(flags[0], true)
  assert_eq(flags[1], false)
  // 相手 0 がひんしなら生存の並びから外れ、毒フラグは次の生存（相手 1）のもの。
  s.opp_hp[0] = 0
  let after = double_side_poison(s, false, s.opp_hp, opp.length())
  assert_eq(after.length(), 1)
  assert_eq(after[0], false)
}

///|
test "crit boost (double): double_attack_crit combines the slot boost, the target poison and the move" {
  crit_override(Some(true))
  let (s, my, opp) = cb_double_fixture()
  s.crit[0] = 2
  let mv = crit_move("たいあたり", "ノーマル", @model.Physical, 40)
  let atk = crit_mk(
    crit_pokemon("ひとでなし持ち", "どく", "", 150, 100, 100, 100, 100, 100),
    [mv],
    ability="ひとでなし",
  )
  // 相手 0 (= 場の敵左, slot 2) は健康 → 2 (きあいだめ)
  assert_eq(double_attack_crit(s, 0, atk, opp[0], mv, 2), 2)
  // 同じ相手が毒なら ひとでなし で 3
  s.opp_status[0] = 3
  assert_eq(double_attack_crit(s, 0, atk, opp[0], mv, 2), CRIT_KEY_ALWAYS)
  crit_override(None)
  let _ = my
}

///|
/// キャッシュキー完全性: 急所ブースト（きあいだめ）と防御側の毒は L1 の `DamageKey.crit_key`
/// に入る。同じ技・同じ組でも、ブーストが違えば別のキーになる。
test "crit boost: DamageKey.crit_key separates an きあいだめ boost and a poisoned defender" {
  crit_override(Some(true))
  let mv = crit_move("たいあたり", "ノーマル", @model.Physical, 40)
  let atk = crit_mk(crit_pokemon("アタッカー", "ノーマル", "", 150, 100, 100, 100, 100, 100), [mv])
  let dfn = crit_mk(crit_pokemon("ターゲット", "ノーマル", "", 150, 100, 100, 100, 100, 100), [mv])
  let ranks = [0, 0, 0, 0, 0]
  let (_, k0, _, _, _) = prepare_damage_lookup(
    true, 0, ranks, 0, ranks, 0, [atk], [dfn], false, false, false, false, false,
    @model.Weather::None, @model.Field::None,
  )
  let (_, k2, _, _, _) = prepare_damage_lookup(
    true, 0, ranks, 0, ranks, 0, [atk], [dfn], false, false, false, false, false,
    @model.Weather::None, @model.Field::None, atk_crit_boost=2,
  )
  assert_eq(k0.crit_key, 0)
  assert_eq(k2.crit_key, 2)
  assert_true(k0 != k2)
  // 防御側が毒なら、ひとでなし持ちの攻撃は 3 (確率 1)。
  let merciless = crit_mk(crit_pokemon("ヒトデナシ", "どく", "", 150, 100, 100, 100, 100, 100), [mv], ability="ひとでなし")
  let (_, km0, _, _, _) = prepare_damage_lookup(
    true, 0, ranks, 0, ranks, 0, [merciless], [dfn], false, false, false, false, false,
    @model.Weather::None, @model.Field::None, def_poisoned=true,
  )
  let (_, km1, _, _, _) = prepare_damage_lookup(
    true, 0, ranks, 0, ranks, 0, [merciless], [dfn], false, false, false, false, false,
    @model.Weather::None, @model.Field::None, def_poisoned=false,
  )
  assert_eq(km0.crit_key, CRIT_KEY_ALWAYS)
  assert_eq(km1.crit_key, 0)
  // PKDX_NO_CRIT=1 では全部 NONE (キーも同じ)。
  crit_override(Some(false))
  let (_, kn, _, _, _) = prepare_damage_lookup(
    true, 0, ranks, 0, ranks, 0, [atk], [dfn], false, false, false, false, false,
    @model.Weather::None, @model.Field::None, atk_crit_boost=2,
  )
  assert_eq(kn.crit_key, CRIT_KEY_NONE)
  crit_override(None)
}

///|
/// ダブルのアリースイッチ: 急所ブーストは体に付く（揮発）。位置を入れ替えると、
/// 同じ体の急所ブーストも一緒に動く。相手側は動かない。失敗したときは動かさない。
test "crit boost (double): an ally switch moves the boost with the Pokémon; a failed switch keeps it" {
  crit_override(Some(true))
  let (s, _, opp) = cb_double_fixture()
  s.crit[0] = 2
  s.crit[1] = 1
  s.crit[2] = 1
  let actor : DoubleActor = {
    is_me: true,
    squad: 0,
    slot: @doubles.MyLeft,
    move_idx: 0,
    target_code: 0,
    chosen: Some(@doubles.MyRight),
    priority: 0,
    speed: 0,
    pivot_squad: -1,
  }
  commit_ally_switch(s, actor, true)
  assert_eq(s.crit[0], 1)
  assert_eq(s.crit[1], 2)
  assert_eq(s.crit[2], 1)
  assert_eq(opp.length(), 2)
  // 失敗したアリースイッチは位置も急所ブーストも動かさない。
  let (f, _, _) = cb_double_fixture()
  f.crit[0] = 2
  f.crit[1] = 1
  commit_ally_switch(f, actor, false)
  assert_eq(f.crit[0], 2)
  assert_eq(f.crit[1], 1)
  crit_override(None)
}

///|
/// DP: きあいだめ後の攻撃は、同じ盤面で急所ブーストが無い場合より DP 値が高い。
/// `PKDX_NO_CRIT=1`（急所なし）では、ブーストの有無で値が変わらない。
test "crit boost (double): a きあいだめ boost raises the DP value of the next attack; PKDX_NO_CRIT=1 keeps it equal" {
  let tackle = crit_move("たいあたり", "ノーマル", @model.Physical, 80)
  let me = de_mon("Me", "ノーマル", 200, 130, 80, 40, 80, 150, tackle)
  let foe = de_mon("Foe", "ノーマル", 1000, 40, 80, 40, 80, 40, dst_splash())
  let my = de_pair(me, dst_dead())
  let opp = de_pair(foe, dst_dead())
  crit_override(Some(true))
  let (plain, _) = de_cont(
    fresh_field(my, opp), my, opp, de_codes(0, 7), de_codes(0, 7),
    Some(@doubles.Use(0)), None, Some(@doubles.Use(0)), None,
  )
  let boosted = fresh_field(my, opp)
  boosted.crit[0] = 2
  let (with_boost, _) = de_cont(
    boosted, my, opp, de_codes(0, 7), de_codes(0, 7),
    Some(@doubles.Use(0)), None, Some(@doubles.Use(0)), None,
  )
  assert_true(with_boost > plain)
  crit_override(Some(false))
  let (off_plain, _) = de_cont(
    fresh_field(my, opp), my, opp, de_codes(0, 7), de_codes(0, 7),
    Some(@doubles.Use(0)), None, Some(@doubles.Use(0)), None,
  )
  let off_boosted = fresh_field(my, opp)
  off_boosted.crit[0] = 2
  let (off_with, _) = de_cont(
    off_boosted, my, opp, de_codes(0, 7), de_codes(0, 7),
    Some(@doubles.Use(0)), None, Some(@doubles.Use(0)), None,
  )
  assert_eq(off_with, off_plain)
  crit_override(None)
}

///|
/// サンプルロールアウト（`resolve_actor_sampled`）も きあいだめ を使用者スロットに付ける。
/// 味方のスロットは動かない（DP の `eval_actor_move` と同じ付与）。
test "crit boost (double): the sampled rollout applies きあいだめ to the user slot only" {
  crit_override(Some(true))
  let fe = crit_move("きあいだめ", "ノーマル", @model.Status, 0)
  let me = de_mon("Me", "ノーマル", 200, 80, 80, 40, 80, 150, fe)
  let ally = de_mon("Ally", "ノーマル", 200, 80, 80, 40, 80, 90, dst_splash())
  let foe = de_mon("Foe", "ノーマル", 200, 40, 80, 40, 80, 40, dst_splash())
  let my = de_pair(me, ally)
  let opp = de_pair(foe, dst_dead())
  let state = fresh_field(my, opp)
  let actor : DoubleActor = {
    is_me: true,
    squad: 0,
    slot: @doubles.MyLeft,
    move_idx: 0,
    target_code: 0,
    chosen: None,
    priority: 0,
    speed: 150,
    pivot_squad: -1,
  }
  resolve_actor_sampled(new_double_eval(), state, actor, seeded_rng(3), my, opp)
  assert_eq(state.crit[0], 2)
  assert_eq(state.crit[1], 0)
  crit_override(None)
}

///|
/// DP のメモ化キー (`dp_key_of`): 急所ブーストだけが違う 2 状態は別キーになり、同じ
/// ブーストなら同じキーになる。キーに入っていないと、きあいだめ後の状態と前の状態で
/// 値が混ざる。
test "crit boost (double): the DP memo key separates states that differ only by a crit boost" {
  let (s, _, _) = cb_double_fixture()
  let (t, _, _) = cb_double_fixture()
  t.crit[0] = 2
  assert_true(dp_key_of(s, 1) != dp_key_of(t, 1))
  let (u, _, _) = cb_double_fixture()
  u.crit[0] = 2
  assert_true(dp_key_of(t, 1) == dp_key_of(u, 1))
  // スロットが違えば別の値（4 進のずれ）。
  let (v, _, _) = cb_double_fixture()
  v.crit[1] = 2
  assert_true(dp_key_of(t, 1) != dp_key_of(v, 1))
  assert_eq(pack_crit_boosts(t), 2)
  assert_eq(pack_crit_boosts(v), 8)
}
