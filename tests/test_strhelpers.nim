## test_strhelpers.nim -- Comprehensive unit tests for strhelpers.

import std/[unittest, json]
import ../src/ntoon/types
import ../src/ntoon/strhelpers

suite "escapeString":
  test "no special characters":
    check escapeString("hello") == "hello"

  test "backslash":
    check escapeString("a\\b") == "a\\\\b"

  test "double quote":
    check escapeString("say \"hi\"") == "say \\\"hi\\\""

  test "newline":
    check escapeString("line1\nline2") == "line1\\nline2"

  test "carriage return":
    check escapeString("a\rb") == "a\\rb"

  test "tab":
    check escapeString("a\tb") == "a\\tb"

  test "mixed escapes":
    check escapeString("\\\"\n\r\t") == "\\\\\\\"\\n\\r\\t"

  test "empty string":
    check escapeString("") == ""

suite "unescapeString":
  test "no escapes":
    check unescapeString("hello") == "hello"

  test "backslash":
    check unescapeString("a\\\\b") == "a\\b"

  test "double quote":
    check unescapeString("say \\\"hi\\\"") == "say \"hi\""

  test "newline":
    check unescapeString("line1\\nline2") == "line1\nline2"

  test "carriage return":
    check unescapeString("a\\rb") == "a\rb"

  test "tab":
    check unescapeString("a\\tb") == "a\tb"

  test "mixed escapes":
    check unescapeString("\\\\\\\"\\n\\r\\t") == "\\\"\n\r\t"

  test "empty string":
    check unescapeString("") == ""

  test "invalid escape raises ToonError":
    expect ToonError:
      discard unescapeString("\\x")

  test "trailing backslash raises ToonError":
    expect ToonError:
      discard unescapeString("abc\\")

  test "roundtrip":
    let original = "hello \"world\"\nnew\\line\ttab\rreturn"
    check unescapeString(escapeString(original)) == original

suite "isUnquotedKey":
  test "simple identifier":
    check isUnquotedKey("name") == true

  test "with underscore":
    check isUnquotedKey("my_key") == true

  test "starts with underscore":
    check isUnquotedKey("_private") == true

  test "with digits":
    check isUnquotedKey("item2") == true

  test "with dots":
    check isUnquotedKey("a.b.c") == true

  test "mixed":
    check isUnquotedKey("Config_v2.beta") == true

  test "empty string":
    check isUnquotedKey("") == false

  test "starts with digit":
    check isUnquotedKey("2fast") == false

  test "starts with dot":
    check isUnquotedKey(".hidden") == false

  test "contains space":
    check isUnquotedKey("has space") == false

  test "contains hyphen":
    check isUnquotedKey("kebab-case") == false

  test "contains colon":
    check isUnquotedKey("key:val") == false

suite "encodeKey":
  test "unquoted key":
    check encodeKey("name") == "name"

  test "key with space needs quoting":
    check encodeKey("first name") == "\"first name\""

  test "key starting with digit":
    check encodeKey("2x") == "\"2x\""

  test "empty key":
    check encodeKey("") == "\"\""

  test "key with special chars escaped":
    check encodeKey("a\"b") == "\"a\\\"b\""

  test "key with backslash":
    check encodeKey("path\\to") == "\"path\\\\to\""

suite "needsQuoting":
  test "empty string":
    check needsQuoting("", delimComma) == true

  test "leading space":
    check needsQuoting(" hello", delimComma) == true

  test "trailing space":
    check needsQuoting("hello ", delimComma) == true

  test "true (reserved)":
    check needsQuoting("true", delimComma) == true

  test "false (reserved)":
    check needsQuoting("false", delimComma) == true

  test "null (reserved)":
    check needsQuoting("null", delimComma) == true

  test "TRUE does not need quoting (case-sensitive per spec 7.2)":
    check needsQuoting("TRUE", delimComma) == false

  test "False does not need quoting (case-sensitive per spec 7.2)":
    check needsQuoting("False", delimComma) == false

  test "NULL does not need quoting (case-sensitive per spec 7.2)":
    check needsQuoting("NULL", delimComma) == false

  test "starts with minus":
    check needsQuoting("-hello", delimComma) == true

  test "numeric-like":
    check needsQuoting("42", delimComma) == true

  test "zero":
    check needsQuoting("0", delimComma) == true

  test "contains colon":
    check needsQuoting("a:b", delimComma) == true

  test "contains double quote":
    check needsQuoting("say\"hi", delimComma) == true

  test "contains backslash":
    check needsQuoting("a\\b", delimComma) == true

  test "contains open bracket":
    check needsQuoting("a[0]", delimComma) == true

  test "contains close bracket":
    check needsQuoting("a]", delimComma) == true

  test "contains open brace":
    check needsQuoting("{}", delimComma) == true

  test "contains close brace":
    check needsQuoting("x}", delimComma) == true

  test "contains newline":
    check needsQuoting("a\nb", delimComma) == true

  test "contains carriage return":
    check needsQuoting("a\rb", delimComma) == true

  test "contains tab":
    check needsQuoting("a\tb", delimComma) == true

  test "contains active delimiter (comma)":
    check needsQuoting("a,b", delimComma) == true

  test "comma not active delimiter (pipe active)":
    check needsQuoting("a,b", delimPipe) == false

  test "pipe needs quoting when pipe is active":
    check needsQuoting("a|b", delimPipe) == true

  test "tab needs quoting when tab is active":
    check needsQuoting("a\tb", delimTab) == true

  test "plain word does not need quoting":
    check needsQuoting("hello", delimComma) == false

  test "word with dots does not need quoting":
    check needsQuoting("hello.world", delimComma) == false

  test "word with underscore does not need quoting":
    check needsQuoting("hello_world", delimComma) == false

suite "encodePrimitive":
  test "null":
    check encodePrimitive(newJNull(), delimComma) == "null"

  test "true":
    check encodePrimitive(newJBool(true), delimComma) == "true"

  test "false":
    check encodePrimitive(newJBool(false), delimComma) == "false"

  test "integer zero":
    check encodePrimitive(newJInt(0), delimComma) == "0"

  test "positive integer":
    check encodePrimitive(newJInt(42), delimComma) == "42"

  test "negative integer":
    check encodePrimitive(newJInt(-7), delimComma) == "-7"

  test "float 3.14":
    check encodePrimitive(newJFloat(3.14), delimComma) == "3.14"

  test "float 14.5 (not truncated to 14)":
    check encodePrimitive(newJFloat(14.5), delimComma) == "14.5"

  test "float whole number 14.0 becomes 14":
    check encodePrimitive(newJFloat(14.0), delimComma) == "14"

  test "float -0 becomes 0":
    check encodePrimitive(newJFloat(-0.0), delimComma) == "0"

  test "float NaN becomes null":
    check encodePrimitive(newJFloat(NaN), delimComma) == "null"

  test "float Inf becomes null":
    check encodePrimitive(newJFloat(Inf), delimComma) == "null"

  test "float -Inf becomes null":
    check encodePrimitive(newJFloat(-Inf), delimComma) == "null"

  test "float 0.5":
    check encodePrimitive(newJFloat(0.5), delimComma) == "0.5"

  test "float 100.0 becomes 100":
    check encodePrimitive(newJFloat(100.0), delimComma) == "100"

  test "plain string not quoted":
    check encodePrimitive(newJString("hello"), delimComma) == "hello"

  test "string needing quoting":
    check encodePrimitive(newJString("true"), delimComma) == "\"true\""

  test "empty string quoted":
    check encodePrimitive(newJString(""), delimComma) == "\"\""

  test "string with special chars escaped and quoted":
    check encodePrimitive(newJString("a\nb"), delimComma) == "\"a\\nb\""

  test "string with delimiter quoted":
    check encodePrimitive(newJString("a,b"), delimComma) == "\"a,b\""

  test "string with delimiter not quoted when different delimiter active":
    check encodePrimitive(newJString("a,b"), delimPipe) == "a,b"

  test "precise float 0.3333333333333333":
    let s = encodePrimitive(newJFloat(1.0 / 3.0), delimComma)
    # Must preserve full precision (16 significant digits)
    check s == "0.3333333333333333"

  test "non-primitive raises ToonError":
    expect ToonError:
      discard encodePrimitive(newJArray(), delimComma)
    expect ToonError:
      discard encodePrimitive(newJObject(), delimComma)

suite "splitDelimitedValues":
  test "simple comma split":
    check splitDelimitedValues("a, b, c", ',') == @["a", "b", "c"]

  test "single value":
    check splitDelimitedValues("hello", ',') == @["hello"]

  test "empty fields":
    check splitDelimitedValues(",", ',') == @["", ""]

  test "quoted string with delimiter inside":
    check splitDelimitedValues("\"a,b\", c", ',') == @["\"a,b\"", "c"]

  test "escaped quote inside quoted string":
    check splitDelimitedValues("\"say \\\"hi\\\"\", x", ',') ==
      @["\"say \\\"hi\\\"\"", "x"]

  test "pipe delimiter":
    check splitDelimitedValues("a | b | c", '|') == @["a", "b", "c"]

  test "tab delimiter":
    check splitDelimitedValues("a\tb\tc", '\t') == @["a", "b", "c"]

  test "empty string":
    check splitDelimitedValues("", ',') == @[""]

  test "values are stripped":
    check splitDelimitedValues("  hello  ,  world  ", ',') ==
      @["hello", "world"]

suite "parsePrimitiveToken":
  test "quoted string":
    let node = parsePrimitiveToken("\"hello\"")
    check node.kind == JString
    check node.getStr == "hello"

  test "quoted string with escapes":
    let node = parsePrimitiveToken("\"a\\nb\"")
    check node.kind == JString
    check node.getStr == "a\nb"

  test "quoted empty string":
    let node = parsePrimitiveToken("\"\"")
    check node.kind == JString
    check node.getStr == ""

  test "true":
    let node = parsePrimitiveToken("true")
    check node.kind == JBool
    check node.getBool == true

  test "false":
    let node = parsePrimitiveToken("false")
    check node.kind == JBool
    check node.getBool == false

  test "null":
    let node = parsePrimitiveToken("null")
    check node.kind == JNull

  test "integer":
    let node = parsePrimitiveToken("42")
    check node.kind == JInt
    check node.getInt == 42

  test "negative integer":
    let node = parsePrimitiveToken("-7")
    check node.kind == JInt
    check node.getInt == -7

  test "zero":
    let node = parsePrimitiveToken("0")
    check node.kind == JInt
    check node.getInt == 0

  test "float":
    let node = parsePrimitiveToken("3.14")
    check node.kind == JFloat
    check abs(node.getFloat - 3.14) < 1e-10

  test "negative float":
    let node = parsePrimitiveToken("-0.5")
    check node.kind == JFloat
    check abs(node.getFloat - (-0.5)) < 1e-10

  test "float with exponent":
    let node = parsePrimitiveToken("1e5")
    check node.kind == JFloat
    check abs(node.getFloat - 100000.0) < 1e-10

  test "0.5 is valid number":
    let node = parsePrimitiveToken("0.5")
    check node.kind == JFloat
    check abs(node.getFloat - 0.5) < 1e-10

  test "leading zero forbidden: 05 becomes string":
    let node = parsePrimitiveToken("05")
    check node.kind == JString
    check node.getStr == "05"

  test "leading zero forbidden: 007 becomes string":
    let node = parsePrimitiveToken("007")
    check node.kind == JString
    check node.getStr == "007"

  test "leading zero forbidden: -05 becomes string":
    let node = parsePrimitiveToken("-05")
    check node.kind == JString
    check node.getStr == "-05"

  test "unquoted plain text becomes string":
    let node = parsePrimitiveToken("hello")
    check node.kind == JString
    check node.getStr == "hello"

  test "empty token becomes empty string":
    let node = parsePrimitiveToken("")
    check node.kind == JString
    check node.getStr == ""

  test "unterminated quoted string raises ToonError":
    expect ToonError:
      discard parsePrimitiveToken("\"hello")

  test "invalid escape in quoted string raises ToonError":
    expect ToonError:
      discard parsePrimitiveToken("\"\\x\"")

suite "formatHeader":
  test "simple array header":
    check formatHeader(3) == "[3]:"

  test "with key":
    check formatHeader(2, key = "items", hasKey = true) == "items[2]:"

  test "with fields":
    check formatHeader(2, fields = @["name", "age"]) == "[2]{name,age}:"

  test "with key and fields":
    check formatHeader(2, key = "users", fields = @["name", "age"],
                       hasKey = true) == "users[2]{name,age}:"

  test "with pipe delimiter":
    check formatHeader(2, fields = @["name", "age"],
                       delimiter = delimPipe) == "[2|]{name|age}:"

  test "with tab delimiter":
    check formatHeader(2, fields = @["name", "age"],
                       delimiter = delimTab) == "[2\t]{name\tage}:"

  test "with quoted field names":
    check formatHeader(2, fields = @["first name", "age"]) ==
      "[2]{\"first name\",age}:"

  test "key needing quoting":
    check formatHeader(1, key = "my items", hasKey = true) ==
      "\"my items\"[1]:"

  test "zero length":
    check formatHeader(0) == "[0]:"

  test "single field":
    check formatHeader(3, fields = @["x"]) == "[3]{x}:"

  test "key with pipe delimiter and fields":
    check formatHeader(2, key = "data", fields = @["a", "b"],
                       delimiter = delimPipe, hasKey = true) ==
      "data[2|]{a|b}:"
