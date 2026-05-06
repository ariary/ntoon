import unittest
import std/json
import ../src/ntoon/decoder
import ../src/ntoon/types

suite "decode primitives":
  test "string": check decode("hello") == newJString("hello")
  test "integer": check decode("42") == newJInt(42)
  test "float": check decode("3.14") == newJFloat(3.14)
  test "true": check decode("true") == newJBool(true)
  test "false": check decode("false") == newJBool(false)
  test "null": check decode("null") == newJNull()
  test "quoted string": check decode("\"hello\"") == newJString("hello")
  test "empty document": check decode("") == newJObject()
  test "leading-zero string": check decode("05") == newJString("05")
  test "exponent": check decode("1e6").kind == JFloat

suite "decode objects":
  test "flat":
    let r = decode("id: 123\nname: Ada\nactive: true")
    check r["id"] == newJInt(123)
    check r["name"] == newJString("Ada")
    check r["active"] == newJBool(true)
  test "nested":
    let r = decode("a:\n  b:\n    c: deep")
    check r["a"]["b"]["c"] == newJString("deep")
  test "empty nested":
    let r = decode("user:")
    check r["user"] == newJObject()
  test "quoted key":
    let r = decode("\"order:id\": 7")
    check r["order:id"] == newJInt(7)
  test "quoted value":
    check decode("note: \"a:b\"")["note"] == newJString("a:b")
  test "null value":
    check decode("value: null")["value"] == newJNull()

suite "decode inline arrays":
  test "string array":
    let r = decode("tags[2]: reading,gaming")
    check r["tags"].len == 2
    check r["tags"][0] == newJString("reading")
  test "number array":
    check decode("nums[3]: 1,2,3")["nums"][0] == newJInt(1)
  test "empty array":
    check decode("items[0]:")["items"].len == 0
  test "root array":
    let r = decode("[3]: a,b,c")
    check r.kind == JArray
    check r.len == 3
  test "root empty array":
    check decode("[0]:").kind == JArray

suite "decode tabular":
  test "uniform objects":
    let r = decode("items[2]{sku,qty,price}:\n  A1,2,9.99\n  B2,1,14.5")
    check r["items"][0]["sku"] == newJString("A1")
    check r["items"][0]["qty"] == newJInt(2)
    check r["items"][1]["price"] == newJFloat(14.5)
  test "root tabular":
    let r = decode("[2]{id}:\n  1\n  2")
    check r.kind == JArray
    check r[0]["id"] == newJInt(1)
  test "row ends at key-value":
    let r = decode("items[2]{id,name}:\n  1,Alice\n  2,Bob\ncount: 2")
    check r["items"].len == 2
    check r["count"] == newJInt(2)

suite "decode nested arrays":
  test "arrays of arrays":
    let r = decode("pairs[2]:\n  - [2]: a,b\n  - [2]: c,d")
    check r["pairs"][0][0] == newJString("a")
    check r["pairs"][1][1] == newJString("d")

suite "decode non-uniform":
  test "list items with objects":
    let r = decode("items[2]:\n  - id: 1\n    name: First\n  - id: 2\n    name: Second\n    extra: true")
    check r["items"][0]["id"] == newJInt(1)
    check r["items"][1]["extra"] == newJBool(true)
  test "empty object list item":
    let r = decode("items[3]:\n  - first\n  - second\n  -")
    check r["items"][2] == newJObject()
  test "mixed types":
    let r = decode("items[3]:\n  - 1\n  - a: 1\n  - text")
    check r["items"][0] == newJInt(1)
    check r["items"][1]["a"] == newJInt(1)
    check r["items"][2] == newJString("text")

suite "decode objects-as-list-items":
  test "tabular first field":
    let r = decode("items[1]:\n  - users[2]{id,name}:\n      1,Ada\n      2,Bob\n    status: active")
    check r["items"][0]["users"][0]["id"] == newJInt(1)
    check r["items"][0]["status"] == newJString("active")

suite "decode strict mode":
  test "array length mismatch":
    expect(ToonError):
      discard decode("tags[2]: a,b,c")
  test "list length mismatch":
    expect(ToonError):
      discard decode("items[1]:\n  - 1\n  - 2")
  test "two root primitives":
    expect(ToonError):
      discard decode("hello\nworld")

suite "decode numbers":
  test "exponent forms":
    let r = decode("value: -1E+03")
    # -1000 could be int or float depending on implementation
    check r["value"].kind in {JInt, JFloat}
  test "leading-zero as string":
    check decode("value: 05")["value"] == newJString("05")
  test "negative zero":
    let r = decode("value: -0")
    check r["value"].kind == JInt
    check r["value"].getInt == 0

suite "decode delimiters":
  test "tab delimiter":
    let r = decode("tags[3\t]: a\tb\tc")
    check r["tags"].len == 3
    check r["tags"][0] == newJString("a")
  test "pipe delimiter":
    let r = decode("tags[3|]: a|b|c")
    check r["tags"].len == 3
