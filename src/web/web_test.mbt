///|
fn web_side(
  name : String,
  global_no : String,
  types : Array[String],
  base : Array[Int32],
  ability~ : String = "",
  item~ : String = "",
  nature~ : String = "",
  points~ : Array[Int32] = [0, 0, 0, 0, 0, 0],
  rank~ : Int32 = 0,
  rank_up_count~ : Int32 = 0,
  status~ : String = "",
) -> Json {
  {
    "pokemon": {
      "name": Json(name),
      "global_no": Json(global_no),
      "types": Json(types),
      "base": Json(base),
      "weight": Json(0.0),
    },
    "ability": Json(ability),
    "item": Json(item),
    "nature": Json(nature),
    "points": Json(points),
    "rank": Json(rank),
    "rank_up_count": Json(rank_up_count),
    "status": Json(status),
  }
}

///|
fn web_input(
  attacker : Json,
  defender : Json,
  move_name : String,
  move_type : String,
  category : String,
  power : Int32,
  weather~ : String = "",
  field~ : String = "",
  critical~ : Bool = false,
  wall~ : String = "",
  stat_system~ : String = "champions",
  ailment~ : String = "",
  ailment_chance~ : Int32 = 0,
  flinch_chance~ : Int32 = 0,
  confusion_chance~ : Int32 = 0,
) -> String {
  let input : Json = {
    "stat_system": Json(stat_system),
    "attacker": attacker,
    "defender": defender,
    "move": {
      "name": Json(move_name),
      "type": Json(move_type),
      "category": Json(category),
      "power": Json(power),
      "ailment": Json(ailment),
      "ailment_chance": Json(ailment_chance),
      "flinch_chance": Json(flinch_chance),
      "confusion_chance": Json(confusion_chance),
    },
    "weather": Json(weather),
    "field": Json(field),
    "critical": Json(critical),
    "wall": Json(wall),
    "is_double": Json(false),
  }
  input.stringify()
}

///|
fn mega_golisopod(
  ability~ : String = "",
  nature~ : String = "",
  points~ : Array[Int32] = [0, 0, 0, 0, 0, 0],
  rank~ : Int32 = 0,
) -> Json {
  web_side(
    "メガグソクムシャ",
    "0768",
    ["むし", "はがね"],
    [75, 150, 175, 70, 120, 40],
    ability~,
    nature~,
    points~,
    rank~,
  )
}

///|
fn primarina(
  nature~ : String = "",
  points~ : Array[Int32] = [0, 0, 0, 0, 0, 0],
  rank~ : Int32 = 0,
  rank_up_count~ : Int32 = 0,
) -> Json {
  web_side(
    "アシレーヌ",
    "0730",
    ["みず", "フェアリー"],
    [80, 74, 74, 126, 116, 60],
    nature~,
    points~,
    rank~,
    rank_up_count~,
  )
}

///|
fn field_of(j : Json, key : String) -> Json {
  match j {
    Object(m) =>
      match m.get(key) {
        Some(v) => v
        None => abort("missing key: " + key)
      }
    _ => abort("not an object while reading " + key)
  }
}

///|
fn int_of(j : Json) -> Int32 {
  match j {
    Number(n, ..) => n.to_int()
    _ => abort("not a number")
  }
}

///|
fn ints_of(j : Json) -> Array[Int32] {
  match j {
    Array(xs) => xs.map(int_of)
    _ => abort("not an array")
  }
}

///|
fn ok_result(output : String) -> Json {
  let j = @json.parse(output) catch { _ => abort("output is not json") }
  match field_of(j, "ok") {
    True => field_of(j, "result")
    _ => abort("calc failed: " + output)
  }
}

///|
test "physical move with SP and nature matches native CLI golden" {
  let out = ok_result(
    @web.calc(
      web_input(
        mega_golisopod(
          nature="いじっぱり",
          points=[0, 32, 0, 0, 0, 0],
          rank=4,
        ),
        primarina(nature="ずぶとい", points=[32, 0, 32, 0, 0, 0]),
        "きゅうけつ",
        "むし",
        "物理",
        80,
      ),
    ),
  )
  assert_eq(ints_of(field_of(out, "damages")), [
    108, 110, 111, 112, 114, 114, 116, 117, 119, 120, 121, 123, 123, 125, 126, 128,
  ])
  assert_eq(field_of(out, "ko"), Json("確定2発"))
  assert_eq(int_of(field_of(out, "defender_hp")), 187)
  assert_eq(int_of(field_of(out, "attacker_stat")), 222)
  assert_eq(int_of(field_of(out, "defender_stat")), 138)
}

///|
test "attacker ability is applied" {
  let out = ok_result(
    @web.calc(
      web_input(
        mega_golisopod(
          ability="かたいツメ",
          nature="いじっぱり",
          points=[0, 32, 0, 0, 0, 0],
          rank=4,
        ),
        primarina(nature="ずぶとい", points=[32, 0, 32, 0, 0, 0]),
        "きゅうけつ",
        "むし",
        "物理",
        80,
      ),
    ),
  )
  assert_eq(ints_of(field_of(out, "damages")), [
    141, 142, 144, 146, 147, 149, 151, 153, 154, 156, 157, 159, 161, 162, 164, 166,
  ])
}

///|
test "special move uses SpA and SpD with weather and critical" {
  let out = ok_result(
    @web.calc(
      web_input(
        primarina(nature="ひかえめ", points=[0, 0, 0, 32, 0, 0]),
        mega_golisopod(nature="わんぱく", points=[32, 0, 0, 0, 0, 0]),
        "ハイドロポンプ",
        "みず",
        "特殊",
        110,
        weather="あめ",
        critical=true,
      ),
    ),
  )
  assert_eq(ints_of(field_of(out, "damages")), [
    195, 198, 199, 202, 205, 207, 210, 211, 214, 216, 219, 220, 223, 225, 228, 231,
  ])
  assert_eq(int_of(field_of(out, "attacker_stat")), 195)
  assert_eq(int_of(field_of(out, "defender_stat")), 140)
  assert_eq(ints_of(field_of(out, "defender_stats")), [
    182, 170, 214, 81, 140, 60,
  ])
}

///|
test "stats reports all six actual values for both sides" {
  let out = ok_result(
    @web.calc(
      web_input(
        mega_golisopod(nature="いじっぱり", points=[0, 32, 0, 0, 0, 0]),
        primarina(nature="ずぶとい", points=[32, 0, 32, 0, 0, 0]),
        "きゅうけつ",
        "むし",
        "物理",
        80,
      ),
    ),
  )
  assert_eq(ints_of(field_of(out, "attacker_stats")), [
    150, 222, 195, 81, 140, 60,
  ])
  assert_eq(ints_of(field_of(out, "defender_stats")), [
    187, 84, 138, 146, 136, 80,
  ])
}

///|
test "rejects SP beyond the Champions cap" {
  let out = @web.calc(
    web_input(
      mega_golisopod(points=[0, 33, 0, 0, 0, 0]),
      primarina(),
      "きゅうけつ",
      "むし",
      "物理",
      80,
    ),
  )
  let j = @json.parse(out) catch { _ => abort("output is not json") }
  assert_eq(field_of(j, "ok"), Json(false))
}

///|
test "rejects malformed json with an error payload" {
  let j = @json.parse(@web.calc("{not json")) catch {
    _ => abort("output is not json")
  }
  assert_eq(field_of(j, "ok"), Json(false))
}

///|
test "secondary effects let sheer force apply" {
  let out = ok_result(
    @web.calc(
      web_input(
        mega_golisopod(ability="ちからずく", nature="いじっぱり", points=[
          0, 32, 0, 0, 0, 0,
        ]),
        primarina(nature="ずぶとい", points=[32, 0, 32, 0, 0, 0]),
        "ほのおのパンチ",
        "ほのお",
        "物理",
        75,
        ailment="やけど",
        ailment_chance=10,
      ),
    ),
  )
  assert_eq(ints_of(field_of(out, "damages")), [
    30, 30, 30, 31, 31, 31, 33, 33, 33, 33, 34, 34, 34, 34, 35, 35,
  ])
}

///|
test "stored power counts every raised stage" {
  let out = ok_result(
    @web.calc(
      web_input(
        primarina(
          nature="ひかえめ",
          points=[0, 0, 0, 32, 0, 0],
          rank=2,
          rank_up_count=4,
        ),
        mega_golisopod(nature="わんぱく", points=[32, 0, 0, 0, 0, 0]),
        "アシストパワー",
        "エスパー",
        "特殊",
        20,
      ),
    ),
  )
  assert_eq(ints_of(field_of(out, "damages")), [
    52, 53, 53, 54, 55, 55, 56, 57, 57, 58, 58, 59, 60, 60, 61, 62,
  ])
}

///|
fn with_field(side : Json, key : String, value : Json) -> Json {
  match side {
    Object(m) => {
      let copy : Map[String, Json] = Map([])
      for k, v in m {
        copy[k] = v
      }
      copy[key] = value
      Json::object(copy)
    }
    _ => abort("side must be an object")
  }
}

///|
test "dynamax doubles the defender's HP without changing the damage" {
  let attacker = mega_golisopod(
    ability="かたいツメ",
    nature="いじっぱり",
    points=[0, 32, 0, 0, 0, 0],
    rank=4,
  )
  let defender = primarina(nature="ずぶとい", points=[32, 0, 32, 0, 0, 0])
  let out = ok_result(
    @web.calc(
      web_input(
        attacker,
        with_field(defender, "dynamax", Json(true)),
        "きゅうけつ",
        "むし",
        "物理",
        80,
      ),
    ),
  )
  assert_eq(int_of(field_of(out, "defender_hp")), 374)
  assert_eq(ints_of(field_of(out, "damages")), [
    141, 142, 144, 146, 147, 149, 151, 153, 154, 156, 157, 159, 161, 162, 164, 166,
  ])
  assert_eq(field_of(out, "ko"), Json("確定3発"))
}

///|
test "dynamax must be a boolean when given" {
  let output = @web.calc(
    web_input(
      mega_golisopod(),
      with_field(primarina(), "dynamax", Json("yes")),
      "きゅうけつ",
      "むし",
      "物理",
      80,
    ),
  )
  let j = @json.parse(output) catch { _ => abort("output is not json") }
  assert_eq(field_of(j, "ok"), Json(false))
}
