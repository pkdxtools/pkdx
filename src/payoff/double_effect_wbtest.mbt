///|
fn de_gap(a : Double, b : Double) -> Double {
  (a - b).abs()
}

///|
fn de_flinch(
  name : String,
  power : Int,
  chance : Int,
  priority : Int,
) -> @model.Move {
  let base = mk_move(name, "ノーマル", @model.Physical, power, priority=priority)
  { ..base, flinch_chance: chance }
}

///|
fn de_stat(
  name : String,
  category : @model.MoveCategory,
  power : Int,
  stat : Int,
  delta : Int,
  target : Int,
  accuracy? : Int = 100,
) -> @model.Move {
  mk_move(
    name, "ノーマル", category, power, accuracy=accuracy, stat_effects=[
      @model.StatEffect::{ stat, delta, target },
    ],
  )
}

///|
fn de_pair(a : Combatant, b : Combatant) -> Array[Combatant] {
  [a, b, dst_dead(), dst_dead()]
}

///|
fn de_codes(a : Int, b : Int) -> Array[Array[Int]] {
  [[a], [b], [7], [7]]
}

///|
fn de_open(
  my : Array[Combatant],
  opp : Array[Combatant],
  my_t : Array[Array[Int]],
  opp_t : Array[Array[Int]],
  ml : @doubles.DoubleAction?,
  mr : @doubles.DoubleAction?,
  ol : @doubles.DoubleAction?,
  or_ : @doubles.DoubleAction?,
  branch? : Bool = true,
) -> (Double, DoubleFieldHp) {
  let state = fresh_field(my, opp)
  resolve_opening_turn(
    new_double_eval(),
    state,
    my,
    opp,
    my_t,
    opp_t,
    ml,
    mr,
    ol,
    or_,
    branch_secondary=branch,
  )
}

///|
fn de_cont(
  field : DoubleFieldHp,
  my : Array[Combatant],
  opp : Array[Combatant],
  my_t : Array[Array[Int]],
  opp_t : Array[Array[Int]],
  ml : @doubles.DoubleAction?,
  mr : @doubles.DoubleAction?,
  ol : @doubles.DoubleAction?,
  or_ : @doubles.DoubleAction?,
  branch? : Bool = true,
) -> (Double, DoubleFieldHp) {
  resolve_opening_turn(
    new_double_eval(),
    field,
    my,
    opp,
    my_t,
    opp_t,
    ml,
    mr,
    ol,
    or_,
    branch_secondary=branch,
  )
}

///|
test "double effect flags stay off when nobody has flinch or rank moves" {
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 40)
  let me = de_mon("Me", "ノーマル", 200, 100, 80, 40, 80, 100, hit)
  let foe = de_mon("Foe", "ノーマル", 200, 100, 80, 40, 80, 50, hit)
  let quiet = fresh_field(de_pair(me, dst_dead()), de_pair(foe, dst_dead()))
  @debug.assert_eq(quiet.effect_live, 0)
  @debug.assert_eq(quiet.fresh_live, 0)
  @debug.assert_eq(quiet.fresh, 0)
  let fake = de_flinch("ねこだまし", 40, 100, 3)
  let user = de_mon("User", "ノーマル", 200, 100, 80, 40, 80, 100, fake)
  let live = fresh_field(de_pair(user, dst_dead()), de_pair(foe, dst_dead()))
  @debug.assert_eq(live.effect_live, 1)
  @debug.assert_eq(live.fresh_live, 1)
  @debug.assert_eq(live.fresh, 15)
  live.fresh = 0
  set_slot_squad(live, 0, 2)
  @debug.assert_eq(flag_at(live.fresh, 0), 1)
  set_slot_squad(quiet, 0, 2)
  @debug.assert_eq(flag_at(quiet.fresh, 0), 0)
}

///|
test "double effect faster flinch stops the slower attack" {
  crit_override(Some(false))
  let bite = de_flinch("かみつく", 40, 100, 0)
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let me = de_mon("Me", "ノーマル", 220, 120, 80, 40, 80, 200, bite)
  let foe = de_mon("Foe", "ノーマル", 200, 140, 80, 40, 80, 40, hit)
  let my = de_pair(me, dst_dead())
  let opp = de_pair(foe, dst_dead())
  let (_, fast) = de_open(
    my, opp, de_codes(0, 7), de_codes(0, 7), Some(@doubles.Use(0)), None,
    Some(@doubles.Use(0)), None,
  )
  let dmg = double_move_mean(me, foe, bite)
  assert_true(dmg > 0)
  @debug.assert_eq(fast.my_hp[0], 220)
  @debug.assert_eq(fast.opp_hp[0], 200 - dmg)
  let slow_me = de_mon("Me", "ノーマル", 220, 120, 80, 40, 80, 30, bite)
  let fast_foe = de_mon("Foe", "ノーマル", 200, 140, 80, 40, 80, 180, hit)
  let (_, slow) = de_open(
    de_pair(slow_me, dst_dead()),
    de_pair(fast_foe, dst_dead()),
    de_codes(0, 7),
    de_codes(0, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  let back = double_move_mean(fast_foe, slow_me, hit)
  assert_true(back > 0)
  @debug.assert_eq(slow.my_hp[0], 220 - back)
  @debug.assert_eq(slow.opp_hp[0], 200 - double_move_mean(slow_me, fast_foe, bite))
  crit_override(None)
}

///|
test "double effect spread flinch is independent and inner focus still moves" {
  crit_override(Some(false))
  let slide = de_flinch("いわなだれ", 40, 100, 0)
  let strong = mk_move("たいあたり", "ノーマル", @model.Physical, 90)
  let weak = mk_move("たいあたり", "ノーマル", @model.Physical, 40)
  let me = de_mon("Me", "ノーマル", 240, 130, 90, 40, 90, 250, slide)
  let ally = de_mon("Ally", "ノーマル", 180, 40, 80, 40, 80, 10, dst_splash())
  let focus = de_mon(
    "Focus", "ノーマル", 200, 150, 80, 40, 80, 60, strong, ability="せいしんりょく",
  )
  let plain = de_mon("Plain", "ノーマル", 200, 110, 80, 40, 80, 40, weak)
  let my = de_pair(me, ally)
  let opp = de_pair(focus, plain)
  let (_, field) = de_open(
    my, opp, de_codes(5, 7), de_codes(0, 0), Some(@doubles.Use(0)),
    Some(@doubles.Use(0)), Some(@doubles.UseOn(0, @doubles.MyLeft)),
    Some(@doubles.UseOn(0, @doubles.MyLeft)),
  )
  let d_focus = double_move_mean(focus, me, strong)
  assert_true(d_focus > 0)
  @debug.assert_eq(field.my_hp[0], 240 - d_focus)
  @debug.assert_eq(field.opp_hp[0], 200 - double_move_mean(me, focus, slide))
  @debug.assert_eq(field.opp_hp[1], 200 - double_move_mean(me, plain, slide))
  crit_override(None)
}

///|
test "double effect sheer force and shield dust block flinch" {
  crit_override(Some(false))
  let bite = de_flinch("かみつく", 40, 100, 0)
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 70)
  let sheer = de_mon(
    "Sheer", "ノーマル", 220, 120, 80, 40, 80, 200, bite, ability="ちからずく",
  )
  let dust = de_mon(
    "Dust", "ノーマル", 200, 130, 80, 40, 80, 40, hit, ability="りんぷん",
  )
  let (_, field) = de_open(
    de_pair(sheer, dst_dead()),
    de_pair(dust, dst_dead()),
    de_codes(0, 7),
    de_codes(0, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  let back = double_move_mean(dust, sheer, hit)
  assert_true(back > 0)
  @debug.assert_eq(field.my_hp[0], 220 - back)
  assert_true(field.opp_hp[0] < 200)
  crit_override(None)
}

///|
test "double effect steadfast boosts speed only when the flinch stops the action" {
  let bite = de_flinch("かみつく", 40, 100, 0)
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 70)
  let me = de_mon("Me", "ノーマル", 220, 120, 80, 40, 80, 200, bite)
  let steady = de_mon(
    "Steady", "ノーマル", 200, 120, 80, 40, 80, 40, hit, ability="ふくつのこころ",
  )
  let (_, awake) = de_open(
    de_pair(me, dst_dead()),
    de_pair(steady, dst_dead()),
    de_codes(0, 7),
    de_codes(0, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(awake.my_hp[0], 220)
  @debug.assert_eq(field_rank(awake, 2, 4), 1)
  let state = fresh_field(de_pair(me, dst_dead()), de_pair(steady, dst_dead()))
  set_status(state, @doubles.FoeLeft, @model.Sleep(2))
  let (_, asleep) = resolve_opening_turn(
    new_double_eval(),
    state,
    de_pair(me, dst_dead()),
    de_pair(steady, dst_dead()),
    de_codes(0, 7),
    de_codes(0, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(asleep.my_hp[0], 220)
  @debug.assert_eq(field_rank(asleep, 2, 4), 0)
}

///|
test "double effect fake out and first impression only work on the fresh turn" {
  crit_override(Some(false))
  let fake = de_flinch("ねこだまし", 40, 100, 3)
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let me = de_mon("Me", "ノーマル", 220, 110, 80, 40, 80, 80, fake)
  let foe = de_mon("Foe", "ノーマル", 200, 140, 80, 40, 80, 40, hit)
  let my = de_pair(me, dst_dead())
  let opp = de_pair(foe, dst_dead())
  let codes = de_codes(0, 7)
  let (_, t1) = de_open(
    my, opp, codes, codes, Some(@doubles.Use(0)), None, Some(@doubles.Use(0)),
    None,
  )
  let dmg = double_move_mean(me, foe, fake)
  assert_true(dmg > 0)
  @debug.assert_eq(t1.opp_hp[0], 200 - dmg)
  @debug.assert_eq(t1.my_hp[0], 220)
  @debug.assert_eq(flag_at(t1.fresh, 0), 0)
  let (_, t2) = de_cont(
    t1, my, opp, codes, codes, Some(@doubles.Use(0)), None, Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(t2.opp_hp[0], t1.opp_hp[0])
  assert_true(t2.my_hp[0] < t1.my_hp[0])
  let first = mk_move("であいがしら", "むし", @model.Physical, 80, priority=2)
  let lead = de_mon("Lead", "むし", 210, 130, 80, 40, 80, 90, first)
  let wall = de_mon("Wall", "ノーマル", 200, 40, 80, 40, 80, 20, dst_splash())
  let mine = de_pair(lead, dst_dead())
  let theirs = de_pair(wall, dst_dead())
  let (_, a) = de_open(
    mine, theirs, codes, codes, Some(@doubles.Use(0)), None, Some(@doubles.Use(0)),
    None,
  )
  let dealt = double_move_mean(lead, wall, first)
  assert_true(dealt > 0)
  @debug.assert_eq(a.opp_hp[0], 200 - dealt)
  let (_, b) = de_cont(
    a, mine, theirs, codes, codes, Some(@doubles.Use(0)), None,
    Some(@doubles.Use(0)), None,
  )
  @debug.assert_eq(b.opp_hp[0], a.opp_hp[0])
  crit_override(None)
}

///|
test "double effect upper hand fails without priority and against a switch" {
  crit_override(Some(false))
  let hand = de_flinch("はやてがえし", 70, 100, 3)
  let splash = dst_splash()
  let mach = mk_move("マッハパンチ", "かくとう", @model.Physical, 40, priority=1)
  let jet = mk_move("バレットパンチ", "はがね", @model.Physical, 40, priority=5)
  let me = de_mon("Me", "かくとう", 220, 140, 80, 40, 80, 50, hand)
  let quiet = de_mon("Quiet", "ノーマル", 200, 40, 90, 40, 90, 40, splash)
  let my = de_pair(me, dst_dead())
  let codes = de_codes(0, 7)
  let (_, missed) = de_open(
    my, de_pair(quiet, dst_dead()), codes, codes, Some(@doubles.Use(0)), None,
    Some(@doubles.Use(0)), None,
  )
  @debug.assert_eq(missed.opp_hp[0], 200)
  let bench = de_mon("Bench", "ノーマル", 180, 40, 80, 40, 80, 30, splash)
  let opp = [quiet, dst_dead(), bench, dst_dead()]
  let (_, switched) = de_open(
    my, opp, codes, de_codes(7, 7), Some(@doubles.Use(0)), None,
    Some(@doubles.BenchTo(0)), None,
  )
  @debug.assert_eq(switched.opp_hp[2], 180)
  let pri = de_mon("Pri", "かくとう", 200, 120, 80, 40, 80, 20, mach)
  let (_, hit) = de_open(
    my, de_pair(pri, dst_dead()), codes, codes, Some(@doubles.Use(0)), None,
    Some(@doubles.Use(0)), None,
  )
  let dmg = double_move_mean(me, pri, hand)
  assert_true(dmg > 0)
  @debug.assert_eq(hit.opp_hp[0], 200 - dmg)
  @debug.assert_eq(hit.my_hp[0], 220)
  let fast = de_mon("Fast", "はがね", 200, 130, 80, 40, 80, 10, jet)
  let (_, first) = de_open(
    my, de_pair(fast, dst_dead()), codes, codes, Some(@doubles.Use(0)), None,
    Some(@doubles.Use(0)), None,
  )
  let back = double_move_mean(fast, me, jet)
  assert_true(back > 0)
  @debug.assert_eq(first.my_hp[0], 220 - back)
  @debug.assert_eq(first.opp_hp[0], 200 - double_move_mean(me, fast, hand))
  crit_override(None)
}

///|
test "double effect rank changes hit the user, both foes, or the ally" {
  let dance = de_stat("つるぎのまい", @model.Status, 0, 0, 2, 0)
  let growl = de_stat("なきごえ", @model.Status, 0, 0, -1, 1)
  let coach = de_stat("コーチング", @model.Status, 0, 0, 1, 1)
  let me = de_mon("Me", "ノーマル", 200, 80, 80, 40, 80, 100, dance)
  let ally = de_mon("Ally", "ノーマル", 180, 70, 80, 40, 80, 40, dst_splash())
  let my = de_pair(me, ally)
  let opp = de_pair(
    de_mon("Foe", "ノーマル", 180, 70, 80, 40, 80, 20, dst_splash()),
    dst_dead(),
  )
  let (_, danced) = de_open(
    my, opp, de_codes(7, 7), de_codes(7, 7), Some(@doubles.Use(0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), None,
  )
  @debug.assert_eq(field_rank(danced, 0, 0), 2)
  @debug.assert_eq(field_rank(danced, 1, 0), 0)
  let (_, again) = de_cont(
    danced, my, opp, de_codes(7, 7), de_codes(7, 7), Some(@doubles.Use(0)),
    Some(@doubles.Use(0)), Some(@doubles.Use(0)), None,
  )
  @debug.assert_eq(field_rank(again, 0, 0), 2)
  let growler = de_mon("Growl", "ノーマル", 180, 40, 80, 40, 80, 90, growl)
  let foe_l = de_mon("L", "ノーマル", 180, 80, 80, 40, 80, 30, dst_splash())
  let foe_r = de_mon("R", "ノーマル", 180, 80, 80, 40, 80, 20, dst_splash())
  let (_, roared) = de_open(
    de_pair(growler, dst_dead()),
    de_pair(foe_l, foe_r),
    de_codes(5, 7),
    de_codes(7, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
  )
  @debug.assert_eq(field_rank(roared, 2, 0), -1)
  @debug.assert_eq(field_rank(roared, 3, 0), -1)
  @debug.assert_eq(field_rank(roared, 0, 0), 0)
  let coach_user = de_mon("Coach", "ノーマル", 180, 40, 80, 40, 80, 80, coach)
  let (_, helped) = de_open(
    de_pair(coach_user, ally),
    de_pair(foe_l, dst_dead()),
    de_codes(2, 7),
    de_codes(7, 7),
    Some(@doubles.UseOn(0, @doubles.MyRight)),
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(field_rank(helped, 1, 0), 1)
  @debug.assert_eq(field_rank(helped, 0, 0), 0)
}

///|
test "double effect close combat drops the user once and not on a miss" {
  let fight = mk_move(
    "インファイト",
    "かくとう",
    @model.Physical,
    40,
    stat_effects=[
      @model.StatEffect::{ stat: 1, delta: -1, target: 0 },
      @model.StatEffect::{ stat: 3, delta: -1, target: 0 },
    ],
  )
  let miss = mk_move(
    "インファイト",
    "かくとう",
    @model.Physical,
    40,
    accuracy=0,
    stat_effects=[
      @model.StatEffect::{ stat: 1, delta: -1, target: 0 },
      @model.StatEffect::{ stat: 3, delta: -1, target: 0 },
    ],
  )
  let me = de_mon("Me", "かくとう", 200, 140, 90, 40, 90, 100, fight)
  let l = de_mon("L", "ノーマル", 180, 40, 80, 40, 80, 20, dst_splash())
  let r = de_mon("R", "ノーマル", 180, 40, 80, 40, 80, 10, dst_splash())
  let (_, hit) = de_open(
    de_pair(me, dst_dead()),
    de_pair(l, r),
    de_codes(5, 7),
    de_codes(7, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
  )
  @debug.assert_eq(field_rank(hit, 0, 1), -1)
  @debug.assert_eq(field_rank(hit, 0, 3), -1)
  assert_true(hit.opp_hp[0] < 180 && hit.opp_hp[1] < 180)
  let misser = de_mon("Miss", "かくとう", 200, 140, 90, 40, 90, 100, miss)
  let (_, missed) = de_open(
    de_pair(misser, dst_dead()),
    de_pair(l, r),
    de_codes(5, 7),
    de_codes(7, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
  )
  @debug.assert_eq(field_rank(missed, 0, 1), 0)
  @debug.assert_eq(missed.opp_hp[0], 180)
  let wall = mk_move("まもる", "ノーマル", @model.Status, 0, priority=4)
  let shielded = de_mon("Shield", "ノーマル", 180, 40, 80, 40, 80, 10, wall)
  let (_, blocked) = de_open(
    de_pair(me, dst_dead()),
    de_pair(shielded, dst_dead()),
    de_codes(0, 7),
    de_codes(7, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(field_rank(blocked, 0, 1), 0)
  @debug.assert_eq(blocked.opp_hp[0], 180)
  let normal = de_stat("たいあたり", @model.Physical, 40, 1, -1, 0)
  let ghost = de_mon("Ghost", "ゴースト", 180, 40, 80, 40, 80, 10, dst_splash())
  let normal_user = de_mon("Normal", "ノーマル", 200, 140, 90, 40, 90, 100, normal)
  let (_, immune) = de_open(
    de_pair(normal_user, dst_dead()),
    de_pair(ghost, dst_dead()),
    de_codes(0, 7),
    de_codes(7, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(field_rank(immune, 0, 1), 0)
  @debug.assert_eq(immune.opp_hp[0], 180)
}

///|
test "double effect clear body mold breaker contrary and defiant" {
  let growl = de_stat("なきごえ", @model.Status, 0, 0, -1, 1)
  let user = de_mon("User", "ノーマル", 180, 40, 80, 40, 80, 90, growl)
  let clear = de_mon(
    "Clear", "ノーマル", 180, 80, 80, 40, 80, 20, dst_splash(), ability="クリアボディ",
  )
  let (_, blocked) = de_open(
    de_pair(user, dst_dead()),
    de_pair(clear, dst_dead()),
    de_codes(0, 7),
    de_codes(7, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(field_rank(blocked, 2, 0), 0)
  let breaker = de_mon(
    "Break", "ノーマル", 180, 40, 80, 40, 80, 90, growl, ability="かたやぶり",
  )
  let (_, broken) = de_open(
    de_pair(breaker, dst_dead()),
    de_pair(clear, dst_dead()),
    de_codes(0, 7),
    de_codes(7, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(field_rank(broken, 2, 0), -1)
  let contrary = de_mon(
    "Contrary", "ノーマル", 180, 80, 80, 40, 80, 20, dst_splash(), ability="あまのじゃく",
  )
  let (_, flipped) = de_open(
    de_pair(user, dst_dead()),
    de_pair(contrary, dst_dead()),
    de_codes(0, 7),
    de_codes(7, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(field_rank(flipped, 2, 0), 1)
  let defiant = de_mon(
    "Defiant", "ノーマル", 180, 80, 80, 40, 80, 20, dst_splash(), ability="まけんき",
  )
  let (_, angry) = de_open(
    de_pair(user, dst_dead()),
    de_pair(defiant, dst_dead()),
    de_codes(0, 7),
    de_codes(7, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(field_rank(angry, 2, 0), 1)
  let competitive = de_mon(
    "Comp", "ノーマル", 180, 80, 80, 40, 80, 20, dst_splash(), ability="かちき",
  )
  let (_, comp) = de_open(
    de_pair(user, dst_dead()),
    de_pair(competitive, dst_dead()),
    de_codes(0, 7),
    de_codes(7, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(field_rank(comp, 2, 0), -1)
  @debug.assert_eq(field_rank(comp, 2, 2), 2)
}

///|
test "double effect protect accuracy and a ko skip the target drop" {
  let bite = de_flinch("かみつく", 40, 100, 0)
  let drop = {
    ..bite,
    stat_effects: [@model.StatEffect::{ stat: 0, delta: -1, target: 1 }],
  }
  let wall = mk_move("まもる", "ノーマル", @model.Status, 0, priority=4)
  let me = de_mon("Me", "ノーマル", 200, 120, 80, 40, 80, 50, drop)
  let shielded = de_mon("Shield", "ノーマル", 180, 80, 80, 40, 80, 10, wall)
  let (_, blocked) = de_open(
    de_pair(me, dst_dead()),
    de_pair(shielded, dst_dead()),
    de_codes(0, 7),
    de_codes(7, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(blocked.opp_hp[0], 180)
  @debug.assert_eq(field_rank(blocked, 2, 0), 0)
  let growl = de_stat("なきごえ", @model.Status, 0, 0, -1, 1, accuracy=0)
  let quiet = de_mon("Quiet", "ノーマル", 180, 40, 80, 40, 80, 80, growl)
  let foe = de_mon("Foe", "ノーマル", 180, 80, 80, 40, 80, 20, dst_splash())
  let (_, missed) = de_open(
    de_pair(quiet, dst_dead()),
    de_pair(foe, dst_dead()),
    de_codes(0, 7),
    de_codes(7, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    None,
  )
  @debug.assert_eq(field_rank(missed, 2, 0), 0)
  let smack = de_stat("かみつく", @model.Physical, 200, 0, -1, 1)
  let hitter = de_mon("Hit", "ノーマル", 200, 180, 80, 40, 80, 100, smack)
  let frail = de_mon("Frail", "ノーマル", 30, 40, 40, 40, 40, 20, dst_splash())
  let bulky = de_mon("Bulky", "ノーマル", 400, 40, 200, 40, 200, 10, dst_splash())
  let chip = double_move_mean(hitter, frail, smack)
  let poke = double_move_mean(hitter, bulky, smack)
  assert_true(chip >= 30 && poke > 0 && poke < 400)
  let (_, ko) = de_open(
    de_pair(hitter, dst_dead()),
    de_pair(frail, bulky),
    de_codes(5, 7),
    de_codes(7, 7),
    Some(@doubles.Use(0)),
    None,
    Some(@doubles.Use(0)),
    Some(@doubles.Use(0)),
  )
  @debug.assert_eq(ko.opp_hp[0], 0)
  @debug.assert_eq(field_rank(ko, 2, 0), 0)
  @debug.assert_eq(field_rank(ko, 3, 0), -1)
}

///|
test "double effect a partial flinch is weighted only on the last branch" {
  let some = de_flinch("かみつく", 40, 30, 0)
  let none = de_flinch("かみつく", 40, 0, 0)
  let full = de_flinch("かみつく", 40, 100, 0)
  let hit = mk_move("たいあたり", "ノーマル", @model.Physical, 80)
  let play = fn(mv : @model.Move, branch : Bool) -> Double {
    let me = de_mon("Me", "ノーマル", 240, 100, 100, 40, 100, 200, mv)
    let foe = de_mon("Foe", "ノーマル", 240, 120, 100, 40, 100, 40, hit)
    let (v, _) = de_open(
      de_pair(me, dst_dead()),
      de_pair(foe, dst_dead()),
      de_codes(0, 7),
      de_codes(0, 7),
      Some(@doubles.Use(0)),
      None,
      Some(@doubles.Use(0)),
      None,
      branch=branch,
    )
    v
  }
  let v0 = play(none, true)
  let v1 = play(full, true)
  let v = play(some, true)
  let off = play(some, false)
  assert_true(de_gap(v1, v0) > 1.0e-4)
  assert_true(de_gap(v, v0 * 0.7 + v1 * 0.3) < 1.0e-9)
  assert_true(de_gap(off, v0) < 1.0e-9)
}

///|
test "double effect prune keeps a rank move and a flinch the keeper lacks" {
  let weak = mk_move("たいあたり", "ノーマル", @model.Physical, 40)
  let bite = de_flinch("かみつく", 80, 30, 0)
  let growl = de_stat("なきごえ", @model.Status, 0, 0, -1, 1)
  let mon = mk_combatant(
    mk_pokemon("Mon", "ノーマル", "", 180, 140, 80, 40, 80, 100),
    [weak, bite, growl],
  )
  let foe = de_mon("Foe", "ノーマル", 180, 40, 80, 40, 80, 20, weak)
  let targets = [0, 0, 0]
  let actions : Array[@doubles.DoubleAction] = [
    @doubles.Use(0),
    @doubles.Use(1),
    @doubles.Use(2),
  ]
  let leaf = prune_slot_actions(
    new_double_eval(), mon, targets, actions, [foe], [], true,
  )
  let mut saw_weak = false
  let mut saw_bite = false
  let mut saw_growl = false
  for action in leaf {
    match double_slot_move(mon, action) {
      Some(mv) =>
        if mv.name == "たいあたり" {
          saw_weak = true
        } else if mv.flinch_chance > 0 {
          saw_bite = true
        } else if mv.stat_effects.length() > 0 {
          saw_growl = true
        }
      None => ()
    }
  }
  assert_true(!saw_weak && saw_bite && saw_growl)
  let early = prune_slot_actions(
    new_double_eval(), mon, targets, actions, [foe], [], false,
  )
  assert_true(early.length() == 3)
}
