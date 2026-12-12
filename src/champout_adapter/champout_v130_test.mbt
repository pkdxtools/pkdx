///|
/// champout `55b49cd`（Champions masterdata / rom-text v1.3.0）を
/// 既存の mapper に通したときの技・道具・個体・覚える技。
/// submodule が無い環境では skip する。ディレクトリがあるのに読めないときは失敗する。

///|
fn v130_champout_dir() -> String? {
  let candidates = ["champout", "../champout", "../../champout", "../../../champout"]
  for i = 0; i < candidates.length(); i = i + 1 {
    let dir = candidates[i]
    match @db.read_file(dir + "/masterdata/waza.json") {
      Some(_) => return Some(dir)
      None => ()
    }
  }
  None
}

///|
fn v130_json(path : String) -> Result[Json, String] {
  let raw = match @db.read_file(path) {
    Some(s) => s
    None => return Err("missing " + path)
  }
  let json = @json.parse(raw) catch {
    e => return Err("parse " + path + ": " + e.to_string())
  }
  Ok(json)
}

///|
fn v130_move(
  entries : Array[@champions_schema.MoveEntry],
  name : String,
) -> @champions_schema.MoveEntry? {
  for i = 0; i < entries.length(); i = i + 1 {
    if entries[i].waza == name {
      return Some(entries[i])
    }
  }
  None
}

///|
fn v130_mon(
  entries : Array[@champions_schema.PokemonEntry],
  name : String,
) -> @champions_schema.PokemonEntry? {
  for i = 0; i < entries.length(); i = i + 1 {
    if entries[i].name_jpn == name {
      return Some(entries[i])
    }
  }
  None
}

///|
fn v130_has_item(entries : Array[@champions_schema.ItemEntry], name : String) -> Bool {
  for i = 0; i < entries.length(); i = i + 1 {
    if entries[i].name_ja == name {
      return true
    }
  }
  false
}

///|
fn v130_learns(
  entries : Array[@champions_schema.LearnsetEntry],
  id : String,
  waza : String,
) -> Bool {
  for i = 0; i < entries.length(); i = i + 1 {
    if entries[i].id == id && entries[i].waza == waza {
      return true
    }
  }
  false
}

///|
fn v130_expect_move(
  entries : Array[@champions_schema.MoveEntry],
  name : String,
  category : String,
  power : String,
  accuracy : String,
) -> Unit raise {
  match v130_move(entries, name) {
    None => fail(name + " should be available")
    Some(m) => {
      assert_true(m.category == category)
      assert_true(m.power == power)
      assert_true(m.accuracy == accuracy)
    }
  }
}

///|
test "champout 55b49cd maps move stats, items, pokemon, and learnsets" {
  let dir = match v130_champout_dir() {
    Some(d) => d
    None => return
  }
  let bundle = match @champout_adapter.load_label_bundle(dir) {
    Ok(b) => b
    Err(e) => {
      fail(e)
      return
    }
  }
  let personal = match v130_json(dir + "/masterdata/personal.json") {
    Ok(j) => j
    Err(e) => {
      fail(e)
      return
    }
  }
  let waza = match v130_json(dir + "/masterdata/waza.json") {
    Ok(j) => j
    Err(e) => {
      fail(e)
      return
    }
  }
  let learn = match v130_json(dir + "/masterdata/waza_learn.json") {
    Ok(j) => j
    Err(e) => {
      fail(e)
      return
    }
  }
  let items_json = match v130_json(dir + "/masterdata/item.json") {
    Ok(j) => j
    Err(e) => {
      fail(e)
      return
    }
  }
  let pokemon = match @champout_adapter.map_pokemon_entries(bundle, personal) {
    Ok(xs) => xs
    Err(e) => {
      fail(e)
      return
    }
  }
  let moves = match @champout_adapter.map_move_entries(bundle, waza) {
    Ok(xs) => xs
    Err(e) => {
      fail(e)
      return
    }
  }
  let valid : Map[String, Bool] = Map([])
  for i = 0; i < pokemon.length(); i = i + 1 {
    valid[pokemon[i].id] = true
  }
  let learnset = match @champout_adapter.map_learnset_entries(bundle, learn, valid) {
    Ok(xs) => xs
    Err(e) => {
      fail(e)
      return
    }
  }
  let items = match @champout_adapter.map_item_entries(bundle, items_json) {
    Ok(xs) => xs
    Err(e) => {
      fail(e)
      return
    }
  }
  assert_true(pokemon.length() == 428)
  assert_true(moves.length() == 522)
  assert_true(items.length() == 178)
  let mut megas = 0
  for i = 0; i < pokemon.length(); i = i + 1 {
    if pokemon[i].form.has_prefix("メガ") {
      megas = megas + 1
    }
  }
  assert_true(megas == 88)
  // 命中が上がった技。威力は waza.json の値のまま。
  v130_expect_move(moves, "いやなおと", "変化", "-", "100")
  v130_expect_move(moves, "いわなだれ", "物理", "75", "95")
  v130_expect_move(moves, "はがねのつばさ", "物理", "70", "100")
  v130_expect_move(moves, "きんぞくおん", "変化", "-", "100")
  v130_expect_move(moves, "こおりのいぶき", "特殊", "60", "100")
  // 威力が決まり available = 1。HP 比例の特殊効果は mapper では見ない。
  v130_expect_move(moves, "にぎりつぶす", "物理", "120", "100")
  v130_expect_move(moves, "ハードプレス", "物理", "100", "100")
  v130_expect_move(moves, "テクスチャー", "変化", "-", "101")
  v130_expect_move(moves, "テクスチャー２", "変化", "-", "101")
  v130_expect_move(moves, "ラスターパージ", "特殊", "95", "100")
  v130_expect_move(moves, "ミストボール", "特殊", "95", "100")
  v130_expect_move(moves, "マグマストーム", "特殊", "100", "75")
  v130_expect_move(moves, "サンダープリズン", "特殊", "80", "90")
  v130_expect_move(moves, "ドラゴンエナジー", "特殊", "150", "100")
  v130_expect_move(moves, "いっちょうあがり", "物理", "80", "100")
  v130_expect_move(moves, "うつしえ", "変化", "-", "100")
  assert_true(v130_move(moves, "ほごしょく") == None)
  assert_true(v130_move(moves, "こうげきしれい") == None)
  assert_true(v130_move(moves, "キノコのほうし") == None)
  let new_items = [
    "こだわりハチマキ", "こだわりメガネ", "とつげきチョッキ", "ものまねハーブ", "ビビリだま",
    "じゃくてんほけん", "どくどくだま", "かえんだま", "ラティアスナイト", "ラティオスナイト",
    "ヒードラナイト", "シャリタツナイト",
  ]
  for i = 0; i < new_items.length(); i = i + 1 {
    assert_true(v130_has_item(items, new_items[i]))
  }
  assert_true(!v130_has_item(items, "しんかのきせき"))
  assert_true(!v130_has_item(items, "メタルパウダー"))
  match v130_mon(pokemon, "レジギガス") {
    None => fail("レジギガス should be valid")
    Some(m) => {
      assert_true(m.hp == 110 && m.attack == 160 && m.speed == 100)
      assert_true(m.ability1 == "スロースタート")
      assert_true(v130_learns(learnset, m.id, "にぎりつぶす"))
    }
  }
  match v130_mon(pokemon, "シャリタツ") {
    None => fail("シャリタツ should be valid")
    Some(m) => {
      assert_true(m.ability1 == "しれいとう")
      assert_true(m.dream_ability == "よびみず")
    }
  }
  match v130_mon(pokemon, "ヘイラッシャ") {
    None => fail("ヘイラッシャ should be valid")
    Some(m) => assert_true(m.dream_ability == "みずのベール")
  }
  match v130_mon(pokemon, "ポリゴンＺ") {
    None => fail("ポリゴンＺ should be valid")
    Some(m) => {
      assert_true(m.ability2 == "ダウンロード")
      assert_true(v130_learns(learnset, m.id, "テクスチャー"))
      assert_true(v130_learns(learnset, m.id, "テクスチャー２"))
    }
  }
  assert_true(v130_mon(pokemon, "ノココッチ") == None)
  assert_true(v130_mon(pokemon, "ミュウツー") == None)
  let mut mega_tatsugiri = 0
  for i = 0; i < pokemon.length(); i = i + 1 {
    if pokemon[i].name_jpn == "メガシャリタツ" {
      mega_tatsugiri = mega_tatsugiri + 1
    }
  }
  assert_true(mega_tatsugiri == 3)
  match v130_mon(pokemon, "スピアー") {
    None => fail("スピアー should stay valid")
    Some(m) => assert_true(v130_learns(learnset, m.id, "はねやすめ"))
  }
}

///|
test "champout waza.json priority reaches the move entries" {
  let dir = match v130_champout_dir() {
    Some(d) => d
    None => return
  }
  let bundle = match @champout_adapter.load_label_bundle(dir) {
    Ok(b) => b
    Err(e) => fail(e)
  }
  let waza = match v130_json(dir + "/masterdata/waza.json") {
    Ok(j) => j
    Err(e) => fail(e)
  }
  let moves = match @champout_adapter.map_move_entries(bundle, waza) {
    Ok(xs) => xs
    Err(e) => fail(e)
  }
  let expected = [
    ("でんこうせっか", "1"),
    ("しんそく", "2"),
    ("まもる", "4"),
    ("ねこだまし", "3"),
    ("このゆびとまれ", "2"),
    ("てだすけ", "5"),
    ("トリックルーム", "-7"),
    ("はたく", "0"),
  ]
  for pair in expected {
    let (name, priority) = pair
    match v130_move(moves, name) {
      Some(m) => assert_eq((name, m.priority), (name, priority))
      None => fail("missing move " + name)
    }
  }
}
