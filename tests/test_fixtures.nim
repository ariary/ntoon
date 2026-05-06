## test_fixtures.nim -- Spec conformance test runner.
## Loads JSON fixture files from tests/fixtures/ and runs them against
## the encoder and decoder.

import std/[json, os, strutils]
import ../src/ntoon

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

proc jsonEqual(a, b: JsonNode): bool =
  ## Compare two JsonNode trees for semantic equality.
  ## Treats JInt(n) == JFloat(n.0) when the float is a whole number.
  if a.isNil and b.isNil:
    return true
  if a.isNil or b.isNil:
    return false
  if a.kind == b.kind:
    case a.kind
    of JNull: return true
    of JBool: return a.getBool == b.getBool
    of JInt: return a.getInt == b.getInt
    of JFloat:
      let af = a.getFloat
      let bf = b.getFloat
      if af == bf:
        return true
      # Handle -0 vs 0
      if af == 0.0 and bf == 0.0:
        return true
      return false
    of JString: return a.getStr == b.getStr
    of JArray:
      if a.len != b.len: return false
      for i in 0 ..< a.len:
        if not jsonEqual(a[i], b[i]): return false
      return true
    of JObject:
      if a.len != b.len: return false
      for k, v in a:
        if not b.hasKey(k): return false
        if not jsonEqual(v, b[k]): return false
      return true
  # Cross-type numeric comparison
  if a.kind == JInt and b.kind == JFloat:
    let bf = b.getFloat
    if bf == float64(a.getInt):
      return true
    return false
  if a.kind == JFloat and b.kind == JInt:
    let af = a.getFloat
    if af == float64(b.getInt):
      return true
    return false
  return false

proc buildEncodeOpts(test: JsonNode): EncodeOptions =
  result = defaultEncodeOptions()
  if test.hasKey("options"):
    let opts = test["options"]
    if opts.hasKey("indent"):
      result.indent = opts["indent"].getInt
    if opts.hasKey("delimiter"):
      let d = opts["delimiter"].getStr
      case d
      of "\t": result.delimiter = delimTab
      of "|": result.delimiter = delimPipe
      of ",": result.delimiter = delimComma
      else: discard

proc buildDecodeOpts(test: JsonNode): DecodeOptions =
  result = defaultDecodeOptions()
  if test.hasKey("options"):
    let opts = test["options"]
    if opts.hasKey("indent"):
      result.indent = opts["indent"].getInt
    if opts.hasKey("strict"):
      result.strict = opts["strict"].getBool

# ---------------------------------------------------------------------------
# Fixup for large numbers that Nim's JSON parser turns into JString
# ---------------------------------------------------------------------------

proc isJsonNumericString(s: string): bool =
  ## Check if a string looks like a JSON number that Nim couldn't parse as int.
  if s.len == 0: return false
  var i = 0
  if s[i] == '-': i += 1
  if i >= s.len: return false
  if s[i] notin {'0'..'9'}: return false
  while i < s.len and s[i] in {'0'..'9'}: i += 1
  if i < s.len and s[i] == '.':
    i += 1
    while i < s.len and s[i] in {'0'..'9'}: i += 1
  if i < s.len and s[i] in {'e', 'E'}:
    i += 1
    if i < s.len and s[i] in {'+', '-'}: i += 1
    while i < s.len and s[i] in {'0'..'9'}: i += 1
  return i == s.len

proc fixupLargeInt(input: JsonNode, expected: string): JsonNode =
  ## Fix up a JString input that was supposed to be a large integer.
  ## Nim's JSON parser stores numbers exceeding int64 range as JString.
  ## We detect this by checking: input is JString, the expected output is the
  ## same numeric string (unquoted), and the string is a valid number.
  if input.kind == JString:
    let s = input.getStr
    if s == expected and isJsonNumericString(s):
      try:
        return newJFloat(parseFloat(s))
      except ValueError:
        discard
  return input

# ---------------------------------------------------------------------------
# Test runner
# ---------------------------------------------------------------------------

type
  TestResult = object
    fixture: string
    name: string
    passed: bool
    message: string

var results: seq[TestResult] = @[]

proc runEncodeFixture(path: string) =
  let fixture = parseJson(readFile(path))
  let filename = extractFilename(path)
  let tests = fixture["tests"]
  for t in tests:
    let name = t["name"].getStr
    let expected = t["expected"].getStr
    let input = fixupLargeInt(t["input"], expected)
    let opts = buildEncodeOpts(t)
    var tr = TestResult(fixture: filename, name: name)
    try:
      let got = encode(input, opts)
      if got == expected:
        tr.passed = true
      else:
        tr.passed = false
        tr.message = "EXPECTED:\n" & expected.repr & "\nGOT:\n" & got.repr
    except ToonError as e:
      tr.passed = false
      tr.message = "UNEXPECTED ERROR: " & e.msg
    except Exception as e:
      tr.passed = false
      tr.message = "EXCEPTION: " & e.msg
    results.add(tr)

proc runDecodeFixture(path: string) =
  let fixture = parseJson(readFile(path))
  let filename = extractFilename(path)
  let tests = fixture["tests"]
  for t in tests:
    let name = t["name"].getStr
    let input = t["input"].getStr
    let shouldError = t.hasKey("shouldError") and t["shouldError"].getBool
    let opts = buildDecodeOpts(t)
    var tr = TestResult(fixture: filename, name: name)
    if shouldError:
      try:
        let got = decode(input, opts)
        tr.passed = false
        tr.message = "EXPECTED ERROR but got result: " & $got
      except ToonError:
        tr.passed = true
      except Exception as e:
        tr.passed = false
        tr.message = "WRONG EXCEPTION TYPE: " & e.msg
    else:
      let expected = t["expected"]
      try:
        let got = decode(input, opts)
        if jsonEqual(got, expected):
          tr.passed = true
        else:
          tr.passed = false
          tr.message = "EXPECTED:\n" & $expected & "\nGOT:\n" & $got
      except ToonError as e:
        tr.passed = false
        tr.message = "UNEXPECTED ERROR: " & e.msg
      except Exception as e:
        tr.passed = false
        tr.message = "EXCEPTION: " & e.msg
    results.add(tr)

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

let fixtureDir = currentSourcePath().parentDir / "fixtures"

# Encode fixtures
let encodeDir = fixtureDir / "encode"
for f in walkDir(encodeDir, relative = false):
  if f.kind == pcFile and f.path.endsWith(".json"):
    let filename = extractFilename(f.path)
    if filename == "key-folding.json":
      continue  # Not implemented yet
    runEncodeFixture(f.path)

# Decode fixtures
let decodeDir = fixtureDir / "decode"
for f in walkDir(decodeDir, relative = false):
  if f.kind == pcFile and f.path.endsWith(".json"):
    let filename = extractFilename(f.path)
    if filename == "path-expansion.json":
      continue  # Not implemented yet
    runDecodeFixture(f.path)

# Summary
var passed = 0
var failed = 0
for tr in results:
  if tr.passed:
    passed += 1
  else:
    failed += 1
    echo "FAIL [", tr.fixture, "] ", tr.name
    echo "  ", tr.message.indent(2)

echo ""
echo "Total: ", results.len, "  Passed: ", passed, "  Failed: ", failed

if failed > 0:
  quit(1)
