import unittest
import std/[json, strutils]
import ../src/ntoon/encoder
import ../src/ntoon/types

suite "encode primitives":
  test "string": check encode(newJString("hello")) == "hello"
  test "integer": check encode(newJInt(42)) == "42"
  test "true": check encode(newJBool(true)) == "true"
  test "null": check encode(newJNull()) == "null"
  test "empty string": check encode(newJString("")) == "\"\""
  test "float zero": check encode(newJFloat(-0.0)) == "0"
  test "decimal": check encode(newJFloat(3.14)) == "3.14"
  test "empty root object": check encode(newJObject()) == ""

suite "encode objects":
  test "flat object":
    check encode(%*{"id": 123, "name": "Ada", "active": true}) == "id: 123\nname: Ada\nactive: true"
  test "nested object":
    check encode(%*{"a": {"b": {"c": "deep"}}}) == "a:\n  b:\n    c: deep"
  test "empty nested":
    check encode(%*{"user": newJObject()}) == "user:"
  test "quotes colon in value":
    check encode(%*{"note": "a:b"}) == "note: \"a:b\""
  test "quotes key with colon":
    check encode(%*{"order:id": 7}) == "\"order:id\": 7"
  test "null value":
    check encode(%*{"id": 123, "value": nil}) == "id: 123\nvalue: null"

suite "encode primitive arrays":
  test "string array":
    check encode(%*{"tags": ["reading", "gaming"]}) == "tags[2]: reading,gaming"
  test "number array":
    check encode(%*{"nums": [1, 2, 3]}) == "nums[3]: 1,2,3"
  test "empty array":
    check encode(%*{"items": newJArray()}) == "items[0]:"
  test "quotes values with comma":
    check encode(%*{"items": ["a", "b,c", "d:e"]}) == "items[3]: a,\"b,c\",\"d:e\""
  test "root array":
    check encode(%*["x", "y", "true", true, 10]) == "[5]: x,y,\"true\",true,10"
  test "root empty array":
    check encode(newJArray()) == "[0]:"
  test "empty string in array":
    check encode(%*{"items": ["a", "", "b"]}) == "items[3]: a,\"\",b"

suite "encode tabular":
  test "uniform objects":
    check encode(%*{"items": [{"sku": "A1", "qty": 2, "price": 9.99}, {"sku": "B2", "qty": 1, "price": 14.5}]}) == "items[2]{sku,qty,price}:\n  A1,2,9.99\n  B2,1,14.5"
  test "root tabular":
    check encode(%*[{"id": 1}, {"id": 2}]) == "[2]{id}:\n  1\n  2"
  test "field order from first object":
    check encode(%*{"items": [{"a": 1, "b": 2, "c": 3}, {"c": 30, "b": 20, "a": 10}]}) == "items[2]{a,b,c}:\n  1,2,3\n  10,20,30"

suite "encode nested arrays":
  test "arrays of arrays":
    check encode(%*{"pairs": [["a", "b"], ["c", "d"]]}) == "pairs[2]:\n  - [2]: a,b\n  - [2]: c,d"
  test "empty inner":
    check encode(%*{"pairs": [newJArray(), newJArray()]}) == "pairs[2]:\n  - [0]:\n  - [0]:"

suite "encode non-uniform":
  test "different fields":
    check encode(%*{"items": [{"id": 1, "name": "First"}, {"id": 2, "name": "Second", "extra": true}]}) == "items[2]:\n  - id: 1\n    name: First\n  - id: 2\n    name: Second\n    extra: true"
  test "mixed types":
    check encode(%*{"items": [1, {"a": 1}, "text"]}) == "items[3]:\n  - 1\n  - a: 1\n  - text"
  test "empty object list item":
    check encode(%*{"items": ["first", "second", newJObject()]}) == "items[3]:\n  - first\n  - second\n  -"

suite "encode objects-as-list-items":
  test "tabular first field":
    check encode(%*{"items": [{"users": [{"id": 1, "name": "Ada"}, {"id": 2, "name": "Bob"}], "status": "active"}]}) == "items[1]:\n  - users[2]{id,name}:\n      1,Ada\n      2,Bob\n    status: active"
  test "nested object in list item":
    check encode(%*{"items": [{"id": 1, "nested": {"x": 1}}]}) == "items[1]:\n  - id: 1\n    nested:\n      x: 1"
  test "inline array first field":
    check encode(%*{"items": [{"nums": [1, 2, 3], "name": "Ada"}]}) == "items[1]:\n  - nums[3]: 1,2,3\n    name: Ada"

suite "encode delimiters":
  test "tab":
    check encode(%*{"tags": ["reading", "gaming", "coding"]}, EncodeOptions(indent: 2, delimiter: delimTab)) == "tags[3\t]: reading\tgaming\tcoding"
  test "pipe":
    check encode(%*{"tags": ["reading", "gaming", "coding"]}, EncodeOptions(indent: 2, delimiter: delimPipe)) == "tags[3|]: reading|gaming|coding"
  test "tab does not quote commas":
    check encode(%*{"items": ["a,b", "c,d"]}, EncodeOptions(indent: 2, delimiter: delimTab)) == "items[2\t]: a,b\tc,d"
  test "custom indent":
    check encode(%*{"user": {"name": "Ada", "role": "admin"}}, EncodeOptions(indent: 4, delimiter: delimComma)) == "user:\n    name: Ada\n    role: admin"

suite "encode whitespace":
  test "no trailing newline":
    check not encode(%*{"id": 123}).endsWith("\n")
