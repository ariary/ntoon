# Package
version       = "0.1.0"
author        = "ariary"
description   = "Nim implementation of TOON (Token-Oriented Object Notation)"
license       = "MIT"
srcDir        = "src"

# Dependencies
requires "nim >= 2.0.0"

# Tasks
task test, "Run all tests":
  exec "nim r tests/test_strhelpers.nim"
  exec "nim r tests/test_encoder.nim"
  exec "nim r tests/test_decoder.nim"
  exec "nim r tests/test_fixtures.nim"
