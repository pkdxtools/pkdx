///|
test "available_regulations: contains M-D" {
  let regs = @db.available_regulations()
  assert_true(regs.contains("M-D"))
}

///|
test "canonicalize_regulation: accepts lowercase 'm-d'" {
  assert_true(@db.canonicalize_regulation("m-d") == Some("M-D"))
}

///|
test "canonicalize_regulation: accepts canonical 'M-D'" {
  assert_true(@db.canonicalize_regulation("M-D") == Some("M-D"))
}

///|
test "canonicalize_regulation: rejects unknown names" {
  assert_true(@db.canonicalize_regulation("M-Z") == None)
}

///|
test "canonicalize_regulation: rejects retired M-A" {
  // M-A は M-B 移行に伴い退役。`pkdx regulation set M-A` は弾く。
  assert_true(@db.canonicalize_regulation("M-A") == None)
}

///|
test "canonicalize_regulation: rejects retired M-B" {
  // M-B は M-C 移行に伴い退役。`pkdx regulation set M-B` は弾く。
  assert_true(@db.canonicalize_regulation("M-B") == None)
}

///|
test "canonicalize_regulation: rejects retired M-C" {
  // M-C は M-D 移行に伴い退役。`pkdx regulation set M-C` は弾く。
  assert_true(@db.canonicalize_regulation("M-C") == None)
  assert_true(@db.canonicalize_regulation("m-c") == None)
}

///|
test "default_regulation: is the first available regulation" {
  assert_true(@db.default_regulation() == "M-D")
  assert_true(@db.default_regulation() == @db.available_regulations()[0])
}
