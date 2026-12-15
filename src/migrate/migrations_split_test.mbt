///|
/// Tests for the pokedex / champions migration split. Champions マスター
/// データを champout 由来 + champions.db 専用 migration に切り替えた後の
/// 期待値を反映する。

///|
test "migrations() is the concatenation of pokedex + champions" {
  let pdx = @migrate.migrations_pokedex()
  let cmp = @migrate.migrations_champions()
  let all = @migrate.migrations()
  assert_true(pdx.length() + cmp.length() == all.length())
  let names : Array[String] = []
  for i = 0; i < all.length(); i = i + 1 {
    names.push(all[i].name)
  }
  @debug.debug_inspect(
    names,
    content=(
      #|[
      #|  "001_mega_legendsza",
      #|  "002_move_meta",
      #|  "003_mega_forms",
      #|  "004_move_meta_ailment",
      #|  "005_move_meta_posthit",
      #|  "006_form_name_aliases",
      #|  "007_gender_symbol_aliases",
      #|  "014_move_meta_healing",
      #|  "015_move_meta_field",
      #|  "016_move_meta_steelbeam",
      #|  "017_move_meta_freeze",
      #|  "018_move_meta_status",
      #|  "019_move_meta_flinch",
      #|  "020_move_meta_fake_out",
      #|  "021_move_meta_upper_hand",
      #|  "022_move_meta_confusion",
      #|  "023_move_meta_chance_stat",
      #|  "024_move_meta_damage_stat",
      #|  "025_move_meta_status_stat",
      #|  "008_champions_init_schema",
      #|  "009_champions_pokemon",
      #|  "010_champions_moves",
      #|  "011_champions_learnset",
      #|  "012_champions_items",
      #|  "013_champions_form_aliases",
      #|]
    ),
  )
}

///|
test "migrations_champions hosts the champions.db lineup" {
  let cmp = @migrate.migrations_champions()
  @debug.debug_inspect(cmp.length(), content="6")
  let expected = [
    "008_champions_init_schema", "009_champions_pokemon", "010_champions_moves",
    "011_champions_learnset", "012_champions_items", "013_champions_form_aliases",
  ]
  for i = 0; i < expected.length(); i = i + 1 {
    let mut found = false
    for j = 0; j < cmp.length(); j = j + 1 {
      if cmp[j].name == expected[i] {
        found = true
      }
    }
    assert_true(found)
  }
}

///|
test "migrations_pokedex hosts the live pokedex-side entries" {
  let pdx = @migrate.migrations_pokedex()
  let expected = [
    "001_mega_legendsza", "002_move_meta", "003_mega_forms", "004_move_meta_ailment",
    "005_move_meta_posthit", "006_form_name_aliases", "007_gender_symbol_aliases",
    "014_move_meta_healing", "015_move_meta_field", "016_move_meta_steelbeam",
    "017_move_meta_freeze", "018_move_meta_status", "019_move_meta_flinch",
    "020_move_meta_fake_out",
    "021_move_meta_upper_hand",
    "022_move_meta_confusion",
    "023_move_meta_chance_stat",
    "024_move_meta_damage_stat",
    "025_move_meta_status_stat",
  ]
  assert_true(pdx.length() == expected.length())
  for i = 0; i < expected.length(); i = i + 1 {
    let mut found = false
    for j = 0; j < pdx.length(); j = j + 1 {
      if pdx[j].name == expected[i] {
        found = true
      }
    }
    assert_true(found)
  }
}
