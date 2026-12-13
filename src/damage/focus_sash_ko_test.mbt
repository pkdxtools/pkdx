///|
fn sash_attacker() -> @model.Pokemon {
  e2e_pokemon("sash-atk", "ノーマル", 100, 150, 80, 80, 80, 80)
}

///|
fn sash_defender() -> @model.Pokemon {
  e2e_pokemon("sash-dfn", "ノーマル", 50, 80, 40, 80, 40, 80)
}

///|
test "きあいのタスキ: 満タンで受けた一撃は HP1 で耐えるので確定数が1つ増える" {
  let mv = mk_move("タスキテスト技", "ノーマル", @model.Physical, 150)
  let plain = @damage.calc_damage(
    mk_damage_input(sash_attacker(), sash_defender(), mv),
  )
  @debug.debug_inspect(
    plain.ko_text,
    content=(
      #|"確定1発"
    ),
  )
  let sash = @damage.calc_damage(
    mk_damage_input(
      sash_attacker(),
      sash_defender(),
      mv,
      def_item="きあいのタスキ",
    ),
  )
  @debug.debug_inspect(
    sash.ko_text,
    content=(
      #|"確定2発"
    ),
  )
  @debug.debug_inspect(sash.min_damage == plain.min_damage, content="true")
  @debug.debug_inspect(sash.max_damage == plain.max_damage, content="true")
}

///|
test "きあいのタスキ: 一撃で倒せない乱数は2発目の判定にそのまま残る" {
  let mv = mk_move("タスキテスト技", "ノーマル", @model.Physical, 55)
  let plain = @damage.calc_damage(
    mk_damage_input(sash_attacker(), sash_defender(), mv),
  )
  assert_true(plain.ko_text.has_prefix("乱数1発"))
  let sash = @damage.calc_damage(
    mk_damage_input(
      sash_attacker(),
      sash_defender(),
      mv,
      def_item="きあいのタスキ",
    ),
  )
  @debug.debug_inspect(
    sash.ko_text,
    content=(
      #|"確定2発"
    ),
  )
}

///|
test "きあいのタスキ: 連続技の2発目以降は満タンでないので確定数を変えない" {
  let mv = mk_move("タスキテスト技", "ノーマル", @model.Physical, 150)
  let plain = @damage.calc_damage(
    mk_damage_input(
      sash_attacker(),
      sash_defender(),
      mv,
      atk_ability="おやこあい",
    ),
  )
  let sash = @damage.calc_damage(
    mk_damage_input(
      sash_attacker(),
      sash_defender(),
      mv,
      atk_ability="おやこあい",
      def_item="きあいのタスキ",
    ),
  )
  @debug.debug_inspect(sash.hits_dealt, content="2")
  @debug.debug_inspect(sash.ko_text == plain.ko_text, content="true")
  let fixed = @damage.calc_damage(
    mk_damage_input(
      sash_attacker(),
      sash_defender(),
      mv,
      def_item="きあいのタスキ",
      multi_hit_mode=@model.MultiHit::Fixed(3),
    ),
  )
  @debug.debug_inspect(
    fixed.ko_text,
    content=(
      #|"確定1発"
    ),
  )
}
