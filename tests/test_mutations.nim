## test_mutations.nim -- Tests targeting gaps found by mutation testing.
## Each test here kills a specific surviving mutant.

import std/[unittest, json, strutils]
import ../src/ntoon/types
import ../src/ntoon/strhelpers
import ../src/ntoon/encoder
import ../src/ntoon/decoder

# --- Mutant #1: strhelpers.nim:158 - copySign check for -0.0 ---
# The copySign branch handles negative zero specifically.
# If we remove the == 0.0 check, -0.0 might not be caught.
suite "kill mutant: negative zero float formatting":
  test "formatCanonicalFloat handles -0.0 via encodePrimitive":
    # -0.0 should produce "0" not "-0"
    check encodePrimitive(newJFloat(-0.0), delimComma) == "0"
  test "positive 0.0 also produces '0'":
    check encodePrimitive(newJFloat(0.0), delimComma) == "0"
  test "encode -0.0 at root":
    check encode(newJFloat(-0.0)) == "0"
  test "encode 0.0 at root":
    check encode(newJFloat(0.0)) == "0"

# --- Mutants #2-#6: strhelpers.nim:245-278 - isValidNumber edge cases ---
# These test malformed number strings that should be treated as strings.
suite "kill mutant: isValidNumber edge cases in parsePrimitiveToken":
  test "empty string is not a number":
    check parsePrimitiveToken("") == newJString("")
  test "bare minus is a string":
    check parsePrimitiveToken("-") == newJString("-")
  test "minus with non-digit is a string":
    check parsePrimitiveToken("-abc") == newJString("-abc")
  test "starts with letter is a string":
    check parsePrimitiveToken("abc") == newJString("abc")
  test "trailing dot is a string":
    # "3." is not a valid number per spec
    check parsePrimitiveToken("3.") == newJString("3.")
  test "dot without trailing digits is a string":
    check parsePrimitiveToken("3.x") == newJString("3.x")
  test "exponent without digits is a string":
    check parsePrimitiveToken("3e") == newJString("3e")
  test "exponent with sign but no digits is a string":
    check parsePrimitiveToken("3e+") == newJString("3e+")
    check parsePrimitiveToken("3e-") == newJString("3e-")
  test "exponent with letter is a string":
    check parsePrimitiveToken("3ex") == newJString("3ex")
  test "valid numbers ARE parsed correctly":
    check parsePrimitiveToken("42") == newJInt(42)
    check parsePrimitiveToken("-7") == newJInt(-7)
    check parsePrimitiveToken("3.14").kind == JFloat
    check parsePrimitiveToken("1e6").kind == JFloat
    check parsePrimitiveToken("-2.5e-3").kind == JFloat

# --- Mutant #7: encoder.nim:156 - nested non-primitive array in array-of-arrays ---
# Path: arrays-of-arrays where inner array is not all-primitive.
# The inner array needs expanded list format with "- " prefix.
suite "kill mutant: nested non-primitive inner arrays":
  test "array of arrays with mixed inner types uses list items":
    # [[1, {"a": 1}]] -- inner array has object, so not all-primitive
    let inner = newJArray()
    inner.add(newJInt(1))
    inner.add(%*{"a": 1})
    let outer = newJArray()
    outer.add(inner)
    let j = %*{"data": outer}
    let output = encode(j)
    # Should use expanded list format with "- " prefixes
    check output.contains("- 1")
    check output.contains("- a: 1")

  test "nested non-primitive inner array round-trips":
    # This ensures the "- " prefix is present for round-trip correctness
    let inner = newJArray()
    inner.add(newJInt(1))
    inner.add(%*{"a": 1})
    let outer = newJArray()
    outer.add(inner)
    let j = %*{"data": outer}
    let output = encode(j)
    let decoded = decode(output)
    check decoded["data"][0][0] == newJInt(1)
    check decoded["data"][0][1]["a"] == newJInt(1)

# --- Mutant #8: encoder.nim:184 - empty array as list item ---
suite "kill mutant: empty array as list item":
  test "mixed array containing an empty array":
    let j = %*{"items": [1, newJArray(), "x"]}
    let output = encode(j)
    check output.contains("- [0]:")
    check output.contains("- 1")
    check output.contains("- x")

# --- Mutants #9-#10: encoder.nim:213,215 - object list item with nested object first field ---
suite "kill mutant: object list item with nested object first field":
  test "list-item object where first field is non-empty nested object":
    let j = %*{"items": [{"config": {"debug": true}, "name": "test"}]}
    let output = encode(j)
    # First field "- config:" must have the "- " prefix
    check output.contains("- config:")
    check output.contains("debug: true")
    check output.contains("name: test")

  test "list-item object where first field is empty nested object":
    let j = %*{"items": [{"meta": newJObject(), "value": 1}]}
    let output = encode(j)
    check output.contains("- meta:")
    check output.contains("value: 1")

# --- Mutant #11: encoder.nim:216 - wrong depth for nested object in first list field ---
suite "kill mutant: nested object depth in list-item first field":
  test "nested object in list-item first field round-trips correctly":
    # When first field is a nested object, the encoder places:
    # "  - config:" at depth 1, children at depth 2, siblings at depth 2
    # The decoder must reconstruct the nested structure correctly.
    let j = %*{"items": [{"config": {"a": 1, "b": 2}, "name": "x"}]}
    let output = encode(j)
    let decoded = decode(output)
    check decoded["items"][0]["config"]["a"] == newJInt(1)
    check decoded["items"][0]["config"]["b"] == newJInt(2)
    check decoded["items"][0]["name"] == newJString("x")

  test "first field nested object content is indented from hyphen":
    let j = %*{"items": [{"config": {"debug": true}}]}
    let output = encode(j)
    # "  - config:" has 2-space indent
    # "    debug: true" has 4-space indent (deeper)
    let lines = output.split('\n')
    var configLine = -1
    var debugLine = -1
    for i, line in lines:
      if line.contains("config:"): configLine = i
      if line.contains("debug: true"): debugLine = i
    check configLine >= 0
    check debugLine >= 0
    let configIndent = lines[configLine].len - lines[configLine].strip(leading=true).len
    let debugIndent = lines[debugLine].len - lines[debugLine].strip(leading=true).len
    check debugIndent > configIndent

# --- Mutant #12: decoder.nim:414 - tabular row disambiguation ---
# Need a test where both delimiter and colon appear in a tabular row,
# and the delimiter comes FIRST (so it's a row, not a key-value).
suite "kill mutant: tabular row disambiguation":
  test "tabular row with colon in quoted value":
    # Quoted colon should not confuse disambiguation
    let input = "items[2]{id,url}:\n  1,\"http://example.com\"\n  2,\"ftp://other.com\""
    let r = decode(input)
    check r["items"].len == 2
    check r["items"][0]["url"] == newJString("http://example.com")

  test "tabular row where delimiter appears before unquoted colon":
    # Row: "hello,world" -- comma before any colon → it's a row
    let input = "items[1]{a,b}:\n  hello,world"
    let r = decode(input)
    check r["items"][0]["a"] == newJString("hello")
    check r["items"][0]["b"] == newJString("world")

  test "key-value line ends tabular rows (colon before delimiter)":
    # After tabular rows, a line with colon before delimiter is a key-value
    let input = "items[1]{a,b}:\n  x,y\nstatus: ok"
    let r = decode(input)
    check r["items"][0]["a"] == newJString("x")
    check r["status"] == newJString("ok")

  test "row with both unquoted comma and colon (comma first = row)":
    # Critical: the row "a:b,c:d" has comma at pos 3 and colon at pos 1.
    # Colon comes FIRST here, so this would be key-value not row.
    # Instead test: "val1,key: val2" where comma at pos 4, colon at pos 8.
    # Comma first -> should be parsed as a tabular row.
    let input = "data[1]{x,y}:\n  val1,key: val2"
    let r = decode(input)
    check r["data"][0]["x"] == newJString("val1")
    check r["data"][0]["y"] == newJString("key: val2")

  test "row where colon before comma means key-value (end of rows)":
    # "count: 5" has colon at pos 5, no comma -> key-value
    let input = "data[1]{a,b}:\n  x,y\ncount: 5"
    let r = decode(input)
    check r["data"][0]["a"] == newJString("x")
    check r["count"] == newJInt(5)

# --- Additional robustness tests ---
suite "encode-decode round-trip robustness":
  test "empty nested structures round-trip":
    let j = %*{"a": {"b": {"c": newJObject()}}}
    let encoded = encode(j)
    let decoded = decode(encoded)
    check decoded["a"]["b"]["c"] == newJObject()

  test "deeply nested arrays round-trip":
    let j = %*{"data": [[1, 2], [3, 4], [5, 6]]}
    let encoded = encode(j)
    let decoded = decode(encoded)
    check decoded["data"][0][0] == newJInt(1)
    check decoded["data"][2][1] == newJInt(6)

  test "mixed complex structure round-trip":
    let j = %*{
      "users": [
        {"id": 1, "name": "Alice", "tags": ["admin", "dev"]},
        {"id": 2, "name": "Bob", "tags": ["user"]}
      ],
      "count": 2,
      "active": true
    }
    let encoded = encode(j)
    let decoded = decode(encoded)
    check decoded["count"] == newJInt(2)
    check decoded["active"] == newJBool(true)

  test "unicode round-trip":
    let j = %*{"msg": "hello 世界 🚀", "tags": ["café", "日本語"]}
    let encoded = encode(j)
    let decoded = decode(encoded)
    check decoded["msg"] == newJString("hello 世界 🚀")
    check decoded["tags"][0] == newJString("café")

  test "special characters in values round-trip":
    let j = %*{"path": "C:\\Users\\test", "quote": "say \"hi\"", "nl": "a\nb"}
    let encoded = encode(j)
    let decoded = decode(encoded)
    check decoded["path"] == newJString("C:\\Users\\test")
    check decoded["quote"] == newJString("say \"hi\"")
    check decoded["nl"] == newJString("a\nb")

  test "all delimiter types round-trip":
    let j = %*{"items": ["a", "b", "c"]}
    for delim in [delimComma, delimTab, delimPipe]:
      let opts = EncodeOptions(indent: 2, delimiter: delim)
      let encoded = encode(j, opts)
      let decoded = decode(encoded)
      check decoded["items"][0] == newJString("a")
      check decoded["items"][2] == newJString("c")
