///|
test "select_item_refs: 両チームの持ち物を場所つきで返し、空は持ち物なしとして飛ばす" {
  let input =
    #|{"team":[{"name":"A","item":"きあいのタスキ"},{"name":"B","item":""},{"name":"C"}],
    #| "opponent":[{"name":"D","item":"こだわりスカーフ"},{"name":"E","item":"きあいのたすき"}]}
  @debug.debug_inspect(
    @payoff.select_item_refs(input),
    content=(
      #|[
      #|  ("team[0].item", "きあいのタスキ"),
      #|  ("opponent[0].item", "こだわりスカーフ"),
      #|  ("opponent[1].item", "きあいのたすき"),
      #|]
    ),
  )
}

///|
test "select_item_refs: stat_system が standard なら確かめない" {
  let input =
    #|{"stat_system":"standard","team":[{"name":"A","item":"きあいのタスキ"}],"opponent":[]}
  @debug.debug_inspect(@payoff.select_item_refs(input), content="[]")
}

///|
test "select_item_refs: 壊れた入力は空を返し、エラーは run_select に任せる" {
  @debug.debug_inspect(@payoff.select_item_refs("not json"), content="[]")
  @debug.debug_inspect(
    @payoff.select_item_refs(
      (
        #|{"team":[{"name":"A","item":3}],"opponent":"x"}
      ),
    ),
    content="[]",
  )
}
