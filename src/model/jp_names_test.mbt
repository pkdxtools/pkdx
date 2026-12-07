///|
test "every weather round-trips through its Japanese name" {
  assert_eq(@model.all_weathers.map(w => w.to_jp()), [
    "はれ", "あめ", "すなあらし", "ゆき",
  ])
  for w in @model.all_weathers {
    assert_true(@model.weather_from_jp(w.to_jp()) == w)
  }
  assert_eq(@model.Weather::None.to_jp(), "")
}

///|
test "every field round-trips through its Japanese name" {
  assert_eq(@model.all_fields.map(f => f.to_jp()), [
    "エレキ", "グラス", "ミスト", "サイコ",
  ])
  for f in @model.all_fields {
    assert_true(@model.field_from_jp(f.to_jp()) == f)
  }
  assert_eq(@model.Field::None.to_jp(), "")
}

///|
test "every wall round-trips through its Japanese name" {
  assert_eq(@model.all_walls.map(w => w.to_jp()), [
    "リフレクター", "ひかりのかべ", "オーロラベール",
  ])
  for w in @model.all_walls {
    assert_true(@model.wall_from_str(w.to_jp()) == w)
  }
  assert_eq(@model.Wall::NoWall.to_jp(), "")
}
