# ntoon Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Implement a Nim library (`ntoon`) that encodes/decodes TOON (Token-Oriented Object Notation) v3.0 -- a compact, line-oriented serialization format for the JSON data model, optimized for LLM prompts.

**Architecture:** The library wraps Nim's `std/json` `JsonNode` type. `encode(JsonNode) -> string` and `decode(string) -> JsonNode`. The encoder recursively walks the JsonNode tree emitting lines; the decoder is a line-by-line state machine tracking depth. Spec test fixtures from `toon-format/spec` validate conformance. No external dependencies.

**Tech Stack:** Nim 2.0+, `std/json`, `std/strutils`, `std/math`, `std/unittest`. Zero external deps.

---

## File Structure

```
ntoon/
  ntoon.nimble                    # Package manifest
  src/
    ntoon.nim                     # Public API: encode(), decode(), re-exports types
    ntoon/
      types.nim                   # Delimiter enum, EncodeOptions, DecodeOptions, ToonError
      strhelpers.nim              # Escaping, quoting, key encoding, primitive formatting, delimiter splitting, header formatting
      encoder.nim                 # JsonNode -> TOON string (recursive line emitter)
      decoder.nim                 # TOON string -> JsonNode (line-by-line state machine)
  tests/
    test_strhelpers.nim           # Unit tests for string helpers
    test_encoder.nim              # Encoder tests from spec fixtures
    test_decoder.nim              # Decoder tests from spec fixtures
    fixtures/                     # Spec test fixture JSON files (copied from toon-format/spec)
      encode/
        primitives.json
        objects.json
        arrays-primitive.json
        arrays-tabular.json
        arrays-nested.json
        arrays-objects.json
        delimiters.json
        whitespace.json
      decode/
        primitives.json
        objects.json
        arrays-primitive.json
        arrays-tabular.json
        arrays-nested.json
        numbers.json
        delimiters.json
        whitespace.json
        root-form.json
        validation-errors.json
        blank-lines.json
        indentation-errors.json
```

**Responsibilities:**
- `types.nim` -- Pure data definitions. No logic beyond defaults.
- `strhelpers.nim` -- All string-level operations: escape/unescape (spec 7.1), key quoting (7.3), value quoting (7.2), canonical number formatting (spec 2), delimiter-aware splitting (appendix B.3), primitive token parsing (spec 4), array header formatting (spec 6).
- `encoder.nim` -- Structural encoding: objects (spec 8), primitive arrays inline (9.1), arrays-of-arrays expanded (9.2), tabular arrays (9.3), mixed arrays (9.4), objects-as-list-items (spec 10), delimiter options (11), indentation (12).
- `decoder.nim` -- Line scanning, depth computation, root form detection (spec 5), header parsing (6), object parsing (8), all array forms (9.1-9.4), list-item objects (10), strict mode validation (14).
- `ntoon.nim` -- Thin public API layer.

---

### Task 1: Project scaffold and types

**Files:**
- Create: `ntoon/ntoon.nimble`
- Create: `ntoon/src/ntoon/types.nim`

- [ ] **Step 1: Create nimble file**

```nim
# ntoon.nimble
version       = "0.1.0"
author        = "ariary"
description   = "Token-Oriented Object Notation (TOON) encoder/decoder for Nim"
license       = "MIT"
srcDir        = "src"

requires "nim >= 2.0.0"

task test, "Run tests":
  exec "nim r tests/test_strhelpers.nim"
  exec "nim r tests/test_encoder.nim"
  exec "nim r tests/test_decoder.nim"
```

- [ ] **Step 2: Create types.nim**

```nim
## Types and constants for TOON encoding/decoding.

type
  Delimiter* = enum
    delimComma = ","
    delimTab = "\t"
    delimPipe = "|"

  EncodeOptions* = object
    indent*: int
    delimiter*: Delimiter

  DecodeOptions* = object
    indent*: int
    strict*: bool

  ToonError* = object of CatchableError

proc defaultEncodeOptions*(): EncodeOptions =
  EncodeOptions(indent: 2, delimiter: delimComma)

proc defaultDecodeOptions*(): DecodeOptions =
  DecodeOptions(indent: 2, strict: true)

proc delimiterSymbol*(d: Delimiter): string =
  case d
  of delimComma: ""
  of delimTab: "\t"
  of delimPipe: "|"

proc delimChar*(d: Delimiter): char =
  case d
  of delimComma: ','
  of delimTab: '\t'
  of delimPipe: '|'
```

- [ ] **Step 3: Verify it compiles**

Run: `cd ntoon && nim check src/ntoon/types.nim`
Expected: Success, no errors.

- [ ] **Step 4: Commit**

```bash
git add ntoon.nimble src/ntoon/types.nim
git commit -m "feat: scaffold ntoon project with types"
```

---

### Task 2: String helpers -- escaping and key encoding

**Files:**
- Create: `ntoon/src/ntoon/strhelpers.nim`
- Create: `ntoon/tests/test_strhelpers.nim`

- [ ] **Step 1: Write failing tests for escapeString and unescapeString**

```nim
# tests/test_strhelpers.nim
import unittest
import ../src/ntoon/strhelpers

suite "escapeString":
  test "escapes backslash":
    check escapeString("a\\b") == "a\\\\b"
  test "escapes double quote":
    check escapeString("say \"hi\"") == "say \\\"hi\\\""
  test "escapes newline":
    check escapeString("a\nb") == "a\\nb"
  test "escapes tab":
    check escapeString("a\tb") == "a\\tb"
  test "escapes carriage return":
    check escapeString("a\rb") == "a\\rb"
  test "leaves normal text alone":
    check escapeString("hello world") == "hello world"

suite "unescapeString":
  test "unescapes backslash":
    check unescapeString("a\\\\b") == "a\\b"
  test "unescapes double quote":
    check unescapeString("say \\\"hi\\\"") == "say \"hi\""
  test "unescapes newline":
    check unescapeString("a\\nb") == "a\nb"
  test "unescapes tab":
    check unescapeString("a\\tb") == "a\tb"
  test "unescapes carriage return":
    check unescapeString("a\\rb") == "a\rb"
  test "rejects invalid escape":
    expect(ValueError):
      discard unescapeString("a\\xb")
  test "rejects unterminated escape":
    expect(ValueError):
      discard unescapeString("trailing\\")

suite "encodeKey":
  test "simple key unquoted":
    check encodeKey("name") == "name"
  test "key with underscore":
    check encodeKey("user_id") == "user_id"
  test "key with dot":
    check encodeKey("a.b") == "a.b"
  test "key with hyphen needs quoting":
    check encodeKey("my-key") == "\"my-key\""
  test "key with space needs quoting":
    check encodeKey("full name") == "\"full name\""
  test "key with colon needs quoting":
    check encodeKey("order:id") == "\"order:id\""
  test "empty key needs quoting":
    check encodeKey("") == "\"\""
  test "numeric key needs quoting":
    check encodeKey("123") == "\"123\""
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `cd ntoon && nim r tests/test_strhelpers.nim`
Expected: Compilation error -- `strhelpers` module doesn't exist yet.

- [ ] **Step 3: Implement escapeString, unescapeString, key encoding**

```nim
## String quoting, escaping, and parsing helpers per TOON spec sections 7.1-7.4.
import std/[strutils, math, json]
import types

# ---- Escaping (spec 7.1) ----

proc escapeString*(s: string): string =
  result = newStringOfCap(s.len)
  for c in s:
    case c
    of '\\': result.add("\\\\")
    of '"': result.add("\\\"")
    of '\n': result.add("\\n")
    of '\r': result.add("\\r")
    of '\t': result.add("\\t")
    else: result.add(c)

proc unescapeString*(s: string): string =
  result = newStringOfCap(s.len)
  var i = 0
  while i < s.len:
    if s[i] == '\\':
      if i + 1 >= s.len:
        raise newException(ValueError, "Unterminated escape sequence")
      case s[i + 1]
      of '\\': result.add('\\')
      of '"': result.add('"')
      of 'n': result.add('\n')
      of 'r': result.add('\r')
      of 't': result.add('\t')
      else:
        raise newException(ValueError, "Invalid escape sequence: \\" & s[i + 1])
      i += 2
    else:
      result.add(s[i])
      i += 1

# ---- Key encoding (spec 7.3) ----

proc isUnquotedKey*(s: string): bool =
  ## ^[A-Za-z_][A-Za-z0-9_.]*$
  if s.len == 0: return false
  if s[0] notin {'A'..'Z', 'a'..'z', '_'}: return false
  for i in 1 ..< s.len:
    if s[i] notin {'A'..'Z', 'a'..'z', '0'..'9', '_', '.'}: return false
  return true

proc encodeKey*(key: string): string =
  if isUnquotedKey(key): key
  else: "\"" & escapeString(key) & "\""
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `cd ntoon && nim r tests/test_strhelpers.nim`
Expected: All tests PASS.

- [ ] **Step 5: Commit**

```bash
git add src/ntoon/strhelpers.nim tests/test_strhelpers.nim
git commit -m "feat: add escaping and key encoding helpers"
```

---

### Task 3: String helpers -- quoting rules and primitive encoding

**Files:**
- Modify: `ntoon/src/ntoon/strhelpers.nim`
- Modify: `ntoon/tests/test_strhelpers.nim`

- [ ] **Step 1: Add failing tests for needsQuoting and encodePrimitive**

Append to `tests/test_strhelpers.nim`:

```nim
import std/json

suite "needsQuoting":
  test "empty string needs quoting":
    check needsQuoting("", delimComma) == true
  test "leading space needs quoting":
    check needsQuoting(" hello", delimComma) == true
  test "trailing space needs quoting":
    check needsQuoting("hello ", delimComma) == true
  test "true needs quoting":
    check needsQuoting("true", delimComma) == true
  test "false needs quoting":
    check needsQuoting("false", delimComma) == true
  test "null needs quoting":
    check needsQuoting("null", delimComma) == true
  test "numeric-like needs quoting":
    check needsQuoting("42", delimComma) == true
    check needsQuoting("-3.14", delimComma) == true
    check needsQuoting("1e-6", delimComma) == true
    check needsQuoting("05", delimComma) == true
  test "hyphen prefix needs quoting":
    check needsQuoting("-", delimComma) == true
    check needsQuoting("- item", delimComma) == true
  test "colon needs quoting":
    check needsQuoting("a:b", delimComma) == true
  test "comma needs quoting with comma delimiter":
    check needsQuoting("a,b", delimComma) == true
  test "comma does NOT need quoting with pipe delimiter":
    check needsQuoting("a,b", delimPipe) == false
  test "pipe needs quoting with pipe delimiter":
    check needsQuoting("a|b", delimPipe) == true
  test "safe string does not need quoting":
    check needsQuoting("hello", delimComma) == false
    check needsQuoting("hello world", delimComma) == false
    check needsQuoting("cafe", delimComma) == false

suite "encodePrimitive":
  test "encodes null":
    check encodePrimitive(newJNull(), delimComma) == "null"
  test "encodes true":
    check encodePrimitive(newJBool(true), delimComma) == "true"
  test "encodes false":
    check encodePrimitive(newJBool(false), delimComma) == "false"
  test "encodes integer":
    check encodePrimitive(newJInt(42), delimComma) == "42"
  test "encodes negative integer":
    check encodePrimitive(newJInt(-7), delimComma) == "-7"
  test "encodes zero":
    check encodePrimitive(newJInt(0), delimComma) == "0"
  test "encodes decimal":
    check encodePrimitive(newJFloat(3.14), delimComma) == "3.14"
  test "encodes safe string unquoted":
    check encodePrimitive(newJString("hello"), delimComma) == "hello"
  test "quotes string that looks like true":
    check encodePrimitive(newJString("true"), delimComma) == "\"true\""
  test "quotes string with colon":
    check encodePrimitive(newJString("a:b"), delimComma) == "\"a:b\""
  test "quotes empty string":
    check encodePrimitive(newJString(""), delimComma) == "\"\""
```

- [ ] **Step 2: Run tests to verify new tests fail**

Run: `cd ntoon && nim r tests/test_strhelpers.nim`
Expected: Compilation error -- `needsQuoting`, `encodePrimitive` not defined.

- [ ] **Step 3: Implement needsQuoting and encodePrimitive**

Append to `src/ntoon/strhelpers.nim`:

```nim
# ---- String quoting rules (spec 7.2) ----

proc isNumericLike(s: string): bool =
  if s.len == 0: return false
  # Leading-zero decimals like "05"
  if s.len >= 2 and s[0] == '0' and s[1] in {'0'..'9'}:
    for c in s:
      if c notin {'0'..'9'}: return false
    return true
  var i = 0
  if i < s.len and s[i] == '-': inc i
  if i >= s.len or s[i] notin {'0'..'9'}: return false
  while i < s.len and s[i] in {'0'..'9'}: inc i
  if i < s.len and s[i] == '.':
    inc i
    if i >= s.len or s[i] notin {'0'..'9'}: return false
    while i < s.len and s[i] in {'0'..'9'}: inc i
  if i < s.len and s[i] in {'e', 'E'}:
    inc i
    if i < s.len and s[i] in {'+', '-'}: inc i
    if i >= s.len or s[i] notin {'0'..'9'}: return false
    while i < s.len and s[i] in {'0'..'9'}: inc i
  return i == s.len

proc needsQuoting*(s: string, activeDelimiter: Delimiter): bool =
  if s.len == 0: return true
  if s[0] == ' ' or s[^1] == ' ': return true
  if s in ["true", "false", "null"]: return true
  if isNumericLike(s): return true
  if s[0] == '-': return true
  let dc = delimChar(activeDelimiter)
  for c in s:
    case c
    of ':', '"', '\\', '[', ']', '{', '}': return true
    of '\n', '\r', '\t': return true
    else:
      if c == dc: return true
  return false

proc encodePrimitive*(node: JsonNode, activeDelimiter: Delimiter): string =
  case node.kind
  of JNull: "null"
  of JBool: (if node.bval: "true" else: "false")
  of JString:
    let s = node.str
    if needsQuoting(s, activeDelimiter): "\"" & escapeString(s) & "\""
    else: s
  of JInt: $node.num
  of JFloat:
    let f = node.fnum
    if f.isNaN or f == Inf or f == NegInf: "null"
    elif f == 0.0: "0"
    elif f == f.floor and f.abs < 1e15: $(f.int64)
    else:
      var s = formatFloat(f, ffDecimal, -1)
      if '.' in s:
        while s.endsWith("0"): s = s[0 ..< s.len - 1]
        if s.endsWith("."): s = s[0 ..< s.len - 1]
      s
  else:
    raise newException(ToonError, "Not a primitive: " & $node.kind)
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `cd ntoon && nim r tests/test_strhelpers.nim`
Expected: All tests PASS.

- [ ] **Step 5: Commit**

```bash
git add src/ntoon/strhelpers.nim tests/test_strhelpers.nim
git commit -m "feat: add quoting rules and primitive encoding"
```

---

### Task 4: String helpers -- delimiter splitting, primitive parsing, header formatting

**Files:**
- Modify: `ntoon/src/ntoon/strhelpers.nim`
- Modify: `ntoon/tests/test_strhelpers.nim`

- [ ] **Step 1: Add failing tests**

Append to `tests/test_strhelpers.nim`:

```nim
suite "splitDelimitedValues":
  test "splits comma-separated values":
    check splitDelimitedValues("a,b,c", ',') == @["a", "b", "c"]
  test "respects quoted values with comma":
    check splitDelimitedValues("a,\"b,c\",d", ',') == @["a", "\"b,c\"", "d"]
  test "handles empty tokens":
    check splitDelimitedValues("a,,b", ',') == @["a", "", "b"]
  test "trims whitespace":
    check splitDelimitedValues("a , b , c", ',') == @["a", "b", "c"]
  test "splits tab-delimited":
    check splitDelimitedValues("a\tb\tc", '\t') == @["a", "b", "c"]
  test "splits pipe-delimited":
    check splitDelimitedValues("a|b|c", '|') == @["a", "b", "c"]

suite "parsePrimitiveToken":
  test "parses integer":
    check parsePrimitiveToken("42") == newJInt(42)
  test "parses float":
    check parsePrimitiveToken("3.14") == newJFloat(3.14)
  test "parses true":
    check parsePrimitiveToken("true") == newJBool(true)
  test "parses false":
    check parsePrimitiveToken("false") == newJBool(false)
  test "parses null":
    check parsePrimitiveToken("null") == newJNull()
  test "parses quoted string":
    check parsePrimitiveToken("\"hello\"") == newJString("hello")
  test "parses quoted string with escape":
    check parsePrimitiveToken("\"a\\nb\"") == newJString("a\nb")
  test "parses unquoted string":
    check parsePrimitiveToken("hello") == newJString("hello")
  test "treats leading-zero as string":
    check parsePrimitiveToken("05") == newJString("05")
  test "treats negative leading-zero as string":
    check parsePrimitiveToken("-05") == newJString("-05")
  test "empty token is empty string":
    check parsePrimitiveToken("") == newJString("")
  test "parses exponent notation":
    check parsePrimitiveToken("1e6").kind == JFloat
  test "parses negative zero as zero":
    let n = parsePrimitiveToken("-0")
    check n.kind == JInt
    check n.num == 0

suite "formatHeader":
  test "formats simple header":
    check formatHeader(3, "tags") == "tags[3]:"
  test "formats header with fields":
    check formatHeader(2, "items", @["id", "name"]) == "items[2]{id,name}:"
  test "formats root header":
    check formatHeader(5) == "[5]:"
  test "formats empty array":
    check formatHeader(0, "items") == "items[0]:"
  test "formats header with tab delimiter":
    check formatHeader(2, "items", @["a", "b"], delimTab) == "items[2\t]{a\tb}:"
  test "formats header with pipe delimiter":
    check formatHeader(2, "items", @["a", "b"], delimPipe) == "items[2|]{a|b}:"
  test "formats header with quoted field names":
    check formatHeader(2, "items", @["order:id", "full name"]) == "items[2]{\"order:id\",\"full name\"}:"
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `cd ntoon && nim r tests/test_strhelpers.nim`
Expected: Compilation error -- `splitDelimitedValues`, `parsePrimitiveToken`, `formatHeader` not defined.

- [ ] **Step 3: Implement the three functions**

Append to `src/ntoon/strhelpers.nim`:

```nim
# ---- Delimiter-aware value splitting (spec appendix B.3) ----

proc splitDelimitedValues*(line: string, delim: char): seq[string] =
  result = @[]
  var current = ""
  var inQuotes = false
  var i = 0
  while i < line.len:
    let c = line[i]
    if inQuotes:
      if c == '\\' and i + 1 < line.len:
        current.add(c)
        current.add(line[i + 1])
        i += 2
        continue
      elif c == '"':
        current.add(c)
        inQuotes = false
      else:
        current.add(c)
    else:
      if c == '"':
        current.add(c)
        inQuotes = true
      elif c == delim:
        result.add(current.strip())
        current = ""
      else:
        current.add(c)
    i += 1
  result.add(current.strip())

# ---- Primitive token parsing (spec section 4 / appendix B.4) ----

proc hasForbiddenLeadingZeros(s: string): bool =
  var start = 0
  if s.len > 0 and s[0] == '-': start = 1
  if start >= s.len: return false
  if s[start] != '0': return false
  if start + 1 >= s.len: return false
  if s[start + 1] in {'0'..'9'}: return true
  return false

proc parsePrimitiveToken*(token: string): JsonNode =
  let s = token.strip()
  if s.len == 0:
    return newJString("")
  # Quoted string
  if s.len >= 2 and s[0] == '"' and s[^1] == '"':
    let inner = s[1 ..< s.len - 1]
    return newJString(unescapeString(inner))
  # Boolean/null
  if s == "true": return newJBool(true)
  if s == "false": return newJBool(false)
  if s == "null": return newJNull()
  # Numeric -- validate shape first
  block tryNumber:
    if s.len == 0: break tryNumber
    var i = 0
    if s[i] == '-': inc i
    if i >= s.len or s[i] notin {'0'..'9'}: break tryNumber
    if hasForbiddenLeadingZeros(s): break tryNumber
    var hasDecimal = false
    var hasExponent = false
    while i < s.len and s[i] in {'0'..'9'}: inc i
    if i < s.len and s[i] == '.':
      hasDecimal = true
      inc i
      if i >= s.len or s[i] notin {'0'..'9'}: break tryNumber
      while i < s.len and s[i] in {'0'..'9'}: inc i
    if i < s.len and s[i] in {'e', 'E'}:
      hasExponent = true
      inc i
      if i < s.len and s[i] in {'+', '-'}: inc i
      if i >= s.len or s[i] notin {'0'..'9'}: break tryNumber
      while i < s.len and s[i] in {'0'..'9'}: inc i
    if i != s.len: break tryNumber
    # Valid number
    try:
      if hasDecimal or hasExponent:
        let f = parseFloat(s)
        if f == 0.0: return newJFloat(0.0)
        return newJFloat(f)
      else:
        # -0 integer case
        if s == "-0": return newJInt(0)
        try:
          return newJInt(parseBiggestInt(s))
        except OverflowDefect:
          return newJFloat(parseFloat(s))
    except ValueError:
      discard
  # Otherwise string
  return newJString(s)

# ---- Array header formatting (spec 6) ----

proc formatHeader*(length: int, key: string = "", fields: seq[string] = @[],
                   delimiter: Delimiter = delimComma): string =
  var h = ""
  if key.len > 0:
    h.add(encodeKey(key))
  h.add("[")
  h.add($length)
  h.add(delimiterSymbol(delimiter))
  h.add("]")
  if fields.len > 0:
    h.add("{")
    for i, f in fields:
      if i > 0: h.add($delimiter)
      h.add(encodeKey(f))
    h.add("}")
  h.add(":")
  return h
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `cd ntoon && nim r tests/test_strhelpers.nim`
Expected: All tests PASS.

- [ ] **Step 5: Commit**

```bash
git add src/ntoon/strhelpers.nim tests/test_strhelpers.nim
git commit -m "feat: add delimiter splitting, primitive parsing, header formatting"
```

---

### Task 5: Encoder -- objects and primitive values

**Files:**
- Create: `ntoon/src/ntoon/encoder.nim`
- Create: `ntoon/tests/test_encoder.nim`

- [ ] **Step 1: Write failing tests**

```nim
# tests/test_encoder.nim
import unittest
import std/json
import ../src/ntoon/encoder
import ../src/ntoon/types

suite "encode primitives":
  test "encodes string primitive":
    check encode(newJString("hello")) == "hello"
  test "encodes integer":
    check encode(newJInt(42)) == "42"
  test "encodes true":
    check encode(newJBool(true)) == "true"
  test "encodes null":
    check encode(newJNull()) == "null"
  test "encodes empty string":
    check encode(newJString("")) == "\"\""
  test "encodes negative zero float":
    check encode(newJFloat(-0.0)) == "0"

suite "encode objects":
  test "encodes flat object":
    let j = %*{"id": 123, "name": "Ada", "active": true}
    check encode(j) == "id: 123\nname: Ada\nactive: true"
  test "encodes empty object as empty string":
    check encode(newJObject()) == ""
  test "encodes nested object":
    let j = %*{"a": {"b": {"c": "deep"}}}
    check encode(j) == "a:\n  b:\n    c: deep"
  test "encodes empty nested object":
    let j = %*{"user": newJObject()}
    check encode(j) == "user:"
  test "quotes string values with colon":
    let j = %*{"note": "a:b"}
    check encode(j) == "note: \"a:b\""
  test "quotes keys with special chars":
    let j = %*{"order:id": 7}
    check encode(j) == "\"order:id\": 7"
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `cd ntoon && nim r tests/test_encoder.nim`
Expected: Compilation error -- `encoder` module doesn't exist.

- [ ] **Step 3: Implement encoder for objects and primitives**

```nim
## TOON encoder: JsonNode -> TOON string.
import std/[json, strutils]
import types, strhelpers

proc encodeValue(node: JsonNode, depth: int, opts: EncodeOptions, lines: var seq[string])

proc indent(depth: int, opts: EncodeOptions): string =
  repeat(' ', depth * opts.indent)

proc encodeObject(obj: JsonNode, depth: int, opts: EncodeOptions, lines: var seq[string]) =
  for key, val in obj.pairs:
    let ek = encodeKey(key)
    let pfx = indent(depth, opts)
    case val.kind
    of JObject:
      lines.add(pfx & ek & ":")
      if val.len > 0:
        encodeObject(val, depth + 1, opts, lines)
    of JArray:
      encodeArray(key, val, depth, opts, lines)
    else:
      lines.add(pfx & ek & ": " & encodePrimitive(val, opts.delimiter))

proc isPrimitiveArray(arr: JsonNode): bool =
  for item in arr:
    if item.kind notin {JString, JInt, JFloat, JBool, JNull}:
      return false
  return true

proc isArrayOfPrimitiveArrays(arr: JsonNode): bool =
  for item in arr:
    if item.kind != JArray: return false
    if not isPrimitiveArray(item): return false
  return true

proc isUniformObjectArray(arr: JsonNode): bool =
  ## All elements are objects with same keys, all values are primitives.
  if arr.len == 0: return false
  for item in arr:
    if item.kind != JObject: return false
  let firstKeys = toSeq(arr[0].keys)
  if firstKeys.len == 0: return false
  for item in arr:
    let keys = toSeq(item.keys)
    if keys.len != firstKeys.len: return false
    for k in firstKeys:
      if not item.hasKey(k): return false
      if item[k].kind notin {JString, JInt, JFloat, JBool, JNull}: return false
  return true

proc encodeInlinePrimitives(arr: JsonNode, delimiter: Delimiter): string =
  var parts: seq[string]
  for item in arr:
    parts.add(encodePrimitive(item, delimiter))
  return parts.join($delimiter)

proc encodeArray(key: string, arr: JsonNode, depth: int, opts: EncodeOptions, lines: var seq[string]) =
  let pfx = indent(depth, opts)
  let ek = if key.len > 0: encodeKey(key) else: ""

  if arr.len == 0:
    lines.add(pfx & formatHeader(0, key, delimiter = opts.delimiter))
    return

  # Primitive array -> inline
  if isPrimitiveArray(arr):
    let header = formatHeader(arr.len, key, delimiter = opts.delimiter)
    let vals = encodeInlinePrimitives(arr, opts.delimiter)
    lines.add(pfx & header & " " & vals)
    return

  # Array of primitive arrays -> expanded list
  if isArrayOfPrimitiveArrays(arr):
    lines.add(pfx & formatHeader(arr.len, key, delimiter = opts.delimiter))
    for inner in arr:
      let innerH = formatHeader(inner.len, delimiter = opts.delimiter)
      if inner.len == 0:
        lines.add(indent(depth + 1, opts) & "- " & innerH)
      else:
        let vals = encodeInlinePrimitives(inner, opts.delimiter)
        lines.add(indent(depth + 1, opts) & "- " & innerH & " " & vals)
    return

  # Tabular array of uniform objects
  if isUniformObjectArray(arr):
    let fields = toSeq(arr[0].keys)
    let header = formatHeader(arr.len, key, fields, opts.delimiter)
    lines.add(pfx & header)
    for row in arr:
      var vals: seq[string]
      for f in fields:
        vals.add(encodePrimitive(row[f], opts.delimiter))
      lines.add(indent(depth + 1, opts) & vals.join($opts.delimiter))
    return

  # Mixed / non-uniform -> expanded list
  lines.add(pfx & formatHeader(arr.len, key, delimiter = opts.delimiter))
  for item in arr:
    encodeListItem(item, depth + 1, opts, lines)

proc encodeListItem(item: JsonNode, depth: int, opts: EncodeOptions, lines: var seq[string]) =
  let pfx = indent(depth, opts)
  case item.kind
  of JObject:
    encodeObjectAsListItem(item, depth, opts, lines)
  of JArray:
    if isPrimitiveArray(item):
      let header = formatHeader(item.len, delimiter = opts.delimiter)
      if item.len == 0:
        lines.add(pfx & "- " & header)
      else:
        let vals = encodeInlinePrimitives(item, opts.delimiter)
        lines.add(pfx & "- " & header & " " & vals)
    else:
      # Nested non-primitive array
      let header = formatHeader(item.len, delimiter = opts.delimiter)
      lines.add(pfx & "- " & header)
      for inner in item:
        encodeListItem(inner, depth + 1, opts, lines)
  else:
    lines.add(pfx & "- " & encodePrimitive(item, opts.delimiter))

proc encodeObjectAsListItem(obj: JsonNode, depth: int, opts: EncodeOptions, lines: var seq[string]) =
  let pfx = indent(depth, opts)
  if obj.len == 0:
    lines.add(pfx & "-")
    return

  let entries = toSeq(obj.pairs)
  let (firstKey, firstVal) = entries[0]

  # Check if first field is a tabular array (spec 10)
  if firstVal.kind == JArray and isUniformObjectArray(firstVal):
    let fields = toSeq(firstVal[0].keys)
    let header = formatHeader(firstVal.len, firstKey, fields, opts.delimiter)
    lines.add(pfx & "- " & header)
    for row in firstVal:
      var vals: seq[string]
      for f in fields:
        vals.add(encodePrimitive(row[f], opts.delimiter))
      lines.add(indent(depth + 2, opts) & vals.join($opts.delimiter))
    # Remaining fields at depth + 1
    for i in 1 ..< entries.len:
      let (k, v) = entries[i]
      encodeFieldInListItem(k, v, depth + 1, opts, lines)
    return

  # First field on hyphen line
  encodeFirstFieldOnHyphenLine(firstKey, firstVal, depth, opts, lines)

  # Remaining fields at depth + 1
  for i in 1 ..< entries.len:
    let (k, v) = entries[i]
    encodeFieldInListItem(k, v, depth + 1, opts, lines)

proc encodeFirstFieldOnHyphenLine(key: string, val: JsonNode, depth: int, opts: EncodeOptions, lines: var seq[string]) =
  let pfx = indent(depth, opts)
  let ek = encodeKey(key)
  case val.kind
  of JObject:
    lines.add(pfx & "- " & ek & ":")
    if val.len > 0:
      encodeObject(val, depth + 2, opts, lines)
  of JArray:
    if val.len == 0:
      lines.add(pfx & "- " & formatHeader(0, key, delimiter = opts.delimiter))
    elif isPrimitiveArray(val):
      let header = formatHeader(val.len, delimiter = opts.delimiter)
      let vals = encodeInlinePrimitives(val, opts.delimiter)
      lines.add(pfx & "- " & ek & header & " " & vals)
    elif isArrayOfPrimitiveArrays(val):
      let header = formatHeader(val.len, delimiter = opts.delimiter)
      lines.add(pfx & "- " & ek & header)
      for inner in val:
        let innerH = formatHeader(inner.len, delimiter = opts.delimiter)
        if inner.len == 0:
          lines.add(indent(depth + 2, opts) & "- " & innerH)
        else:
          let ivals = encodeInlinePrimitives(inner, opts.delimiter)
          lines.add(indent(depth + 2, opts) & "- " & innerH & " " & ivals)
    else:
      let header = formatHeader(val.len, delimiter = opts.delimiter)
      lines.add(pfx & "- " & ek & header)
      for inner in val:
        encodeListItem(inner, depth + 2, opts, lines)
  else:
    lines.add(pfx & "- " & ek & ": " & encodePrimitive(val, opts.delimiter))

proc encodeFieldInListItem(key: string, val: JsonNode, depth: int, opts: EncodeOptions, lines: var seq[string]) =
  let pfx = indent(depth, opts)
  let ek = encodeKey(key)
  case val.kind
  of JObject:
    lines.add(pfx & ek & ":")
    if val.len > 0:
      encodeObject(val, depth + 1, opts, lines)
  of JArray:
    encodeArray(key, val, depth, opts, lines)
  else:
    lines.add(pfx & ek & ": " & encodePrimitive(val, opts.delimiter))

proc encodeValue(node: JsonNode, depth: int, opts: EncodeOptions, lines: var seq[string]) =
  case node.kind
  of JObject:
    encodeObject(node, depth, opts, lines)
  of JArray:
    encodeArray("", node, depth, opts, lines)
  else:
    lines.add(encodePrimitive(node, opts.delimiter))

proc encode*(node: JsonNode, opts: EncodeOptions = defaultEncodeOptions()): string =
  var lines: seq[string]
  encodeValue(node, 0, opts, lines)
  return lines.join("\n")
```

**Note:** Nim requires forward declarations for mutually recursive procs. Add forward declarations at the top of the file:

```nim
proc encodeArray(key: string, arr: JsonNode, depth: int, opts: EncodeOptions, lines: var seq[string])
proc encodeListItem(item: JsonNode, depth: int, opts: EncodeOptions, lines: var seq[string])
proc encodeObjectAsListItem(obj: JsonNode, depth: int, opts: EncodeOptions, lines: var seq[string])
proc encodeFirstFieldOnHyphenLine(key: string, val: JsonNode, depth: int, opts: EncodeOptions, lines: var seq[string])
proc encodeFieldInListItem(key: string, val: JsonNode, depth: int, opts: EncodeOptions, lines: var seq[string])
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `cd ntoon && nim r tests/test_encoder.nim`
Expected: All tests PASS.

- [ ] **Step 5: Commit**

```bash
git add src/ntoon/encoder.nim tests/test_encoder.nim
git commit -m "feat: implement encoder for objects and primitives"
```

---

### Task 6: Encoder -- arrays (all forms) and spec fixture tests

**Files:**
- Modify: `ntoon/tests/test_encoder.nim`

- [ ] **Step 1: Add tests for all array forms from spec fixtures**

Append to `tests/test_encoder.nim`:

```nim
suite "encode primitive arrays":
  test "inline string array":
    let j = %*{"tags": ["reading", "gaming"]}
    check encode(j) == "tags[2]: reading,gaming"
  test "inline number array":
    let j = %*{"nums": [1, 2, 3]}
    check encode(j) == "nums[3]: 1,2,3"
  test "inline mixed primitive array":
    let j = %*{"data": ["x", "y", true, 10]}
    check encode(j) == "data[4]: x,y,true,10"
  test "empty array":
    let j = %*{"items": newJArray()}
    check encode(j) == "items[0]:"
  test "quotes array values with comma":
    let j = %*{"items": ["a", "b,c", "d:e"]}
    check encode(j) == "items[3]: a,\"b,c\",\"d:e\""
  test "quotes boolean-like strings in array":
    let j = %*{"items": ["x", "true", "42", "-3.14"]}
    check encode(j) == "items[4]: x,\"true\",\"42\",\"-3.14\""
  test "root-level primitive array":
    let j = %*["x", "y", "true", true, 10]
    check encode(j) == "[5]: x,y,\"true\",true,10"
  test "root-level empty array":
    check encode(newJArray()) == "[0]:"
  test "empty string in array":
    let j = %*{"items": ["a", "", "b"]}
    check encode(j) == "items[3]: a,\"\",b"

suite "encode tabular arrays":
  test "uniform objects as tabular":
    let j = %*{"items": [{"sku": "A1", "qty": 2, "price": 9.99}, {"sku": "B2", "qty": 1, "price": 14.5}]}
    check encode(j) == "items[2]{sku,qty,price}:\n  A1,2,9.99\n  B2,1,14.5"
  test "tabular with null values":
    let j = %*{"items": [{"id": 1, "value": nil}, {"id": 2, "value": "test"}]}
    check encode(j) == "items[2]{id,value}:\n  1,null\n  2,test"
  test "root tabular":
    let j = %*[{"id": 1}, {"id": 2}]
    check encode(j) == "[2]{id}:\n  1\n  2"
  test "field order from first object":
    let j = %*{"items": [{"a": 1, "b": 2, "c": 3}, {"c": 30, "b": 20, "a": 10}]}
    check encode(j) == "items[2]{a,b,c}:\n  1,2,3\n  10,20,30"

suite "encode nested arrays":
  test "nested primitive arrays":
    let j = %*{"pairs": [["a", "b"], ["c", "d"]]}
    check encode(j) == "pairs[2]:\n  - [2]: a,b\n  - [2]: c,d"
  test "empty inner arrays":
    let j = %*{"pairs": [newJArray(), newJArray()]}
    check encode(j) == "pairs[2]:\n  - [0]:\n  - [0]:"
  test "root-level arrays of arrays":
    let j = %*[[1, 2], newJArray()]
    check encode(j) == "[2]:\n  - [2]: 1,2\n  - [0]:"

suite "encode non-uniform / mixed arrays":
  test "non-uniform objects use list format":
    let j = %*{"items": [{"id": 1, "name": "First"}, {"id": 2, "name": "Second", "extra": true}]}
    check encode(j) == "items[2]:\n  - id: 1\n    name: First\n  - id: 2\n    name: Second\n    extra: true"
  test "mixed primitives and objects":
    let j = %*{"items": [1, {"a": 1}, "text"]}
    check encode(j) == "items[3]:\n  - 1\n  - a: 1\n  - text"
  test "empty object list item is bare hyphen":
    let j = %*{"items": ["first", "second", newJObject()]}
    check encode(j) == "items[3]:\n  - first\n  - second\n  -"

suite "encode objects-as-list-items (spec 10)":
  test "tabular first field on hyphen line":
    let j = %*{"items": [{"users": [{"id": 1, "name": "Ada"}, {"id": 2, "name": "Bob"}], "status": "active"}]}
    check encode(j) == "items[1]:\n  - users[2]{id,name}:\n      1,Ada\n      2,Bob\n    status: active"
  test "objects with nested values":
    let j = %*{"items": [{"id": 1, "nested": {"x": 1}}]}
    check encode(j) == "items[1]:\n  - id: 1\n    nested:\n      x: 1"
  test "first field is inline array":
    let j = %*{"items": [{"nums": [1, 2, 3], "name": "Ada"}]}
    check encode(j) == "items[1]:\n  - nums[3]: 1,2,3\n    name: Ada"

suite "encode delimiters":
  test "tab delimiter":
    let j = %*{"tags": ["reading", "gaming", "coding"]}
    check encode(j, EncodeOptions(indent: 2, delimiter: delimTab)) == "tags[3\t]: reading\tgaming\tcoding"
  test "pipe delimiter":
    let j = %*{"tags": ["reading", "gaming", "coding"]}
    check encode(j, EncodeOptions(indent: 2, delimiter: delimPipe)) == "tags[3|]: reading|gaming|coding"
  test "tab delimiter does not quote commas":
    let j = %*{"items": ["a,b", "c,d"]}
    check encode(j, EncodeOptions(indent: 2, delimiter: delimTab)) == "items[2\t]: a,b\tc,d"

suite "encode whitespace":
  test "no trailing newline":
    let j = %*{"id": 123}
    let out = encode(j)
    check not out.endsWith("\n")
  test "custom indent size":
    let j = %*{"user": {"name": "Ada", "role": "admin"}}
    check encode(j, EncodeOptions(indent: 4, delimiter: delimComma)) == "user:\n    name: Ada\n    role: admin"
```

- [ ] **Step 2: Run tests**

Run: `cd ntoon && nim r tests/test_encoder.nim`
Expected: All tests PASS (if encoder from Task 5 is correct). If failures occur, debug and fix in the next step.

- [ ] **Step 3: Fix any failures found**

Debug test failures one by one. Common issues:
- `toSeq(node.keys)` or `toSeq(node.pairs)` may need `import std/sequtils`.
- The `%*` macro preserves insertion order in Nim 2.0 with `OrderedTable` in `std/json`.
- Tabular field ordering must follow the first object's key order, NOT alphabetical.

- [ ] **Step 4: Commit**

```bash
git add tests/test_encoder.nim src/ntoon/encoder.nim
git commit -m "feat: complete encoder with all array forms and delimiters"
```

---

### Task 7: Decoder -- line scanner and header parser

**Files:**
- Create: `ntoon/src/ntoon/decoder.nim`
- Create: `ntoon/tests/test_decoder.nim`

- [ ] **Step 1: Write failing tests for basic decoding**

```nim
# tests/test_decoder.nim
import unittest
import std/json
import ../src/ntoon/decoder
import ../src/ntoon/types

suite "decode primitives":
  test "decodes unquoted string":
    check decode("hello") == newJString("hello")
  test "decodes integer":
    check decode("42") == newJInt(42)
  test "decodes float":
    check decode("3.14") == newJFloat(3.14)
  test "decodes true":
    check decode("true") == newJBool(true)
  test "decodes false":
    check decode("false") == newJBool(false)
  test "decodes null":
    check decode("null") == newJNull()
  test "decodes quoted string":
    check decode("\"hello\"") == newJString("hello")
  test "decodes empty document as empty object":
    check decode("") == newJObject()
  test "decodes leading-zero number as string":
    check decode("05") == newJString("05")
  test "decodes exponent notation":
    let r = decode("1e6")
    check r.kind == JFloat

suite "decode objects":
  test "decodes flat object":
    let r = decode("id: 123\nname: Ada\nactive: true")
    check r["id"] == newJInt(123)
    check r["name"] == newJString("Ada")
    check r["active"] == newJBool(true)
  test "decodes nested object":
    let r = decode("a:\n  b:\n    c: deep")
    check r["a"]["b"]["c"] == newJString("deep")
  test "decodes empty nested object":
    let r = decode("user:")
    check r["user"] == newJObject()
  test "decodes quoted key":
    let r = decode("\"order:id\": 7")
    check r["order:id"] == newJInt(7)
  test "decodes quoted value":
    let r = decode("note: \"a:b\"")
    check r["note"] == newJString("a:b")
  test "decodes null value":
    let r = decode("id: 123\nvalue: null")
    check r["value"] == newJNull()
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `cd ntoon && nim r tests/test_decoder.nim`
Expected: Compilation error -- `decoder` module doesn't exist.

- [ ] **Step 3: Implement decoder core**

The decoder is a line-by-line state machine. Key components:
1. `ParsedLine` -- a line split into depth, content, lineNumber
2. `parseLines` -- splits input, computes depth, skips blanks
3. `parseArrayHeader` -- parses `key[N]{fields}:` or `[N]:` patterns
4. `decodeObject` -- parses key-value pairs at a given depth
5. `decodeValue` -- top-level dispatcher for root form detection

```nim
## TOON decoder: TOON string -> JsonNode.
import std/[json, strutils, sequtils]
import types, strhelpers

type
  ParsedLine = object
    depth: int
    content: string
    lineNumber: int

  ArrayHeader = object
    key: string
    length: int
    delimiter: Delimiter
    fields: seq[string]

  DecoderState = object
    lines: seq[ParsedLine]
    pos: int
    opts: DecodeOptions
    blankLineNumbers: seq[int]

proc parseLinesFromInput(input: string, indentSize: int, strict: bool): (seq[ParsedLine], seq[int]) =
  var parsed: seq[ParsedLine]
  var blanks: seq[int]
  let rawLines = input.split('\n')
  for i, raw in rawLines:
    let lineNum = i + 1
    var indent = 0
    while indent < raw.len and raw[indent] == ' ':
      inc indent
    let content = raw[indent .. ^1]
    if content.strip().len == 0:
      blanks.add(lineNum)
      continue
    if strict:
      # Check for tabs in indentation
      for ci in 0 ..< indent:
        if raw[ci] == '\t':
          raise newException(ToonError, "Line " & $lineNum & ": Tabs are not allowed in indentation")
      if indent > 0 and indent mod indentSize != 0:
        raise newException(ToonError, "Line " & $lineNum & ": Indentation must be exact multiple of " & $indentSize)
    let depth = indent div indentSize
    parsed.add(ParsedLine(depth: depth, content: content, lineNumber: lineNum))
  return (parsed, blanks)

proc atEnd(s: DecoderState): bool = s.pos >= s.lines.len

proc peek(s: DecoderState): ParsedLine = s.lines[s.pos]

proc advance(s: var DecoderState) = inc s.pos

proc tryParseArrayHeader(content: string): (bool, ArrayHeader) =
  ## Try to parse an array header from a content string.
  ## Handles: key[N]{fields}:, key[N]:, [N]{fields}:, [N]:
  ## Also quoted keys like "my-key"[N]:
  var h: ArrayHeader
  var i = 0

  # Parse optional key
  if i < content.len and content[i] == '"':
    # Quoted key
    inc i
    var key = ""
    while i < content.len and content[i] != '"':
      if content[i] == '\\' and i + 1 < content.len:
        key.add(content[i])
        key.add(content[i + 1])
        i += 2
      else:
        key.add(content[i])
        inc i
    if i >= content.len: return (false, h)
    inc i  # skip closing quote
    h.key = unescapeString(key)
  elif i < content.len and content[i] != '[':
    # Unquoted key
    var key = ""
    while i < content.len and content[i] != '[':
      key.add(content[i])
      inc i
    h.key = key

  # Must have [
  if i >= content.len or content[i] != '[': return (false, h)
  inc i

  # Parse length
  var lenStr = ""
  while i < content.len and content[i] in {'0'..'9'}:
    lenStr.add(content[i])
    inc i
  if lenStr.len == 0: return (false, h)
  h.length = parseInt(lenStr)

  # Parse optional delimiter symbol
  h.delimiter = delimComma
  if i < content.len and content[i] == '\t':
    h.delimiter = delimTab
    inc i
  elif i < content.len and content[i] == '|':
    h.delimiter = delimPipe
    inc i

  # Must have ]
  if i >= content.len or content[i] != ']': return (false, h)
  inc i

  # Parse optional fields {f1,f2}
  if i < content.len and content[i] == '{':
    inc i
    var fieldsStr = ""
    while i < content.len and content[i] != '}':
      fieldsStr.add(content[i])
      inc i
    if i >= content.len: return (false, h)
    inc i  # skip }
    let dc = delimChar(h.delimiter)
    let rawFields = splitDelimitedValues(fieldsStr, dc)
    for f in rawFields:
      h.fields.add(parsePrimitiveToken(f).getStr(f))
  
  # Check for non-whitespace before colon
  while i < content.len and content[i] == ' ': inc i
  
  # Must end with colon
  if i >= content.len or content[i] != ':': return (false, h)
  inc i

  return (true, h)

proc decodeObject(s: var DecoderState, depth: int): JsonNode
proc decodeArrayItems(s: var DecoderState, header: ArrayHeader, depth: int): JsonNode
proc decodeListItem(s: var DecoderState, depth: int, activeDelim: Delimiter): JsonNode

proc decodeObject(s: var DecoderState, depth: int): JsonNode =
  result = newJObject()
  while not s.atEnd and s.peek.depth >= depth:
    let line = s.peek
    if line.depth > depth: break  # belongs to a parent
    if line.depth < depth: break  # back to parent
    let content = line.content

    # Try array header first
    let (isHeader, header) = tryParseArrayHeader(content)
    if isHeader:
      s.advance()
      let arr = decodeArrayItems(s, header, depth)
      result[header.key] = arr
      continue

    # Key-value parsing
    let colonPos = findUnquotedColon(content)
    if colonPos < 0:
      if s.opts.strict:
        raise newException(ToonError, "Line " & $line.lineNumber & ": Missing colon after key")
      s.advance()
      continue

    let rawKey = content[0 ..< colonPos].strip()
    let key = if rawKey.len >= 2 and rawKey[0] == '"' and rawKey[^1] == '"':
                unescapeString(rawKey[1 ..< rawKey.len - 1])
              else: rawKey

    let afterColon = content[colonPos + 1 .. ^1].strip()
    s.advance()

    if afterColon.len == 0:
      # Nested object or empty object
      if not s.atEnd and s.peek.depth > depth:
        result[key] = decodeObject(s, depth + 1)
      else:
        result[key] = newJObject()
    else:
      # Check if afterColon starts with an array header (inline)
      let (isInline, inlineHeader) = tryParseArrayHeader(key & afterColon)
      # Actually, for "key: value" the value is just a primitive
      result[key] = parsePrimitiveToken(afterColon)

proc findUnquotedColon(s: string): int =
  ## Find the first unquoted colon in a string.
  var inQuotes = false
  var i = 0
  while i < s.len:
    if inQuotes:
      if s[i] == '\\' and i + 1 < s.len:
        i += 2
        continue
      if s[i] == '"':
        inQuotes = false
    else:
      if s[i] == '"':
        inQuotes = true
      elif s[i] == ':':
        return i
    inc i
  return -1

proc decodeInlinePrimitiveArray(valuesStr: string, header: ArrayHeader, s: DecoderState): JsonNode =
  result = newJArray()
  if valuesStr.strip().len == 0 and header.length == 0:
    return result
  let dc = delimChar(header.delimiter)
  let tokens = splitDelimitedValues(valuesStr, dc)
  if header.fields.len > 0:
    # Tabular: each token set = one object
    # This shouldn't be called for tabular -- tabular is multi-line
    discard
  else:
    for t in tokens:
      result.add(parsePrimitiveToken(t))
  if s.opts.strict and result.len != header.length:
    raise newException(ToonError, "Expected " & $header.length & " values, got " & $result.len)

proc decodeTabularRows(s: var DecoderState, header: ArrayHeader, depth: int): JsonNode =
  result = newJArray()
  let dc = delimChar(header.delimiter)
  var rowCount = 0
  while not s.atEnd and s.peek.depth >= depth:
    let line = s.peek
    if line.depth != depth: break
    # Check if this is a row or a key-value line (disambiguation per spec 9.3)
    let content = line.content
    let firstDelim = findFirstUnquoted(content, dc)
    let firstColon = findFirstUnquoted(content, ':')
    let isRow = if firstColon < 0: true
                elif firstDelim < 0: false
                elif firstDelim < firstColon: true
                else: false
    if not isRow: break
    s.advance()
    let tokens = splitDelimitedValues(content, dc)
    if s.opts.strict and tokens.len != header.fields.len:
      raise newException(ToonError, "Line " & $line.lineNumber & ": Expected " & $header.fields.len & " values, got " & $tokens.len)
    let obj = newJObject()
    for i, field in header.fields:
      if i < tokens.len:
        obj[field] = parsePrimitiveToken(tokens[i])
    result.add(obj)
    rowCount += 1
  if s.opts.strict and rowCount != header.length:
    raise newException(ToonError, "Expected " & $header.length & " tabular rows, got " & $rowCount)

proc findFirstUnquoted(s: string, target: char): int =
  var inQuotes = false
  var i = 0
  while i < s.len:
    if inQuotes:
      if s[i] == '\\' and i + 1 < s.len:
        i += 2
        continue
      if s[i] == '"':
        inQuotes = false
    else:
      if s[i] == '"':
        inQuotes = true
      elif s[i] == target:
        return i
    inc i
  return -1

proc decodeArrayItems(s: var DecoderState, header: ArrayHeader, depth: int): JsonNode =
  # Check for inline values (everything after ": " on the header line)
  # This is already handled by the caller for inline arrays
  # For expanded arrays, items are at depth + 1

  if header.fields.len > 0:
    # Tabular form
    return decodeTabularRows(s, header, depth + 1)

  # List form
  result = newJArray()
  var itemCount = 0
  while not s.atEnd and s.peek.depth >= depth + 1:
    let line = s.peek
    if line.depth < depth + 1: break
    if line.depth > depth + 1: break
    let content = line.content
    if content.startsWith("- ") or content == "-":
      s.advance()
      let itemContent = if content == "-": "" else: content[2 .. ^1]
      let item = decodeListItemContent(s, itemContent, depth + 1, header.delimiter)
      result.add(item)
      itemCount += 1
    else:
      break
  if s.opts.strict and itemCount != header.length:
    raise newException(ToonError, "Expected " & $header.length & " list items, got " & $itemCount)

proc decodeListItemContent(s: var DecoderState, content: string, depth: int, activeDelim: Delimiter): JsonNode =
  if content.len == 0:
    return newJObject()  # bare hyphen = empty object

  # Check if it's an array header
  let (isHeader, header) = tryParseArrayHeader(content)
  if isHeader:
    # Check for inline values after the colon
    let colonIdx = content.rfind(':')
    let afterColon = content[colonIdx + 1 .. ^1].strip()
    if afterColon.len > 0:
      return decodeInlinePrimitiveArray(afterColon, header, s)
    else:
      return decodeArrayItems(s, header, depth)

  # Check if it's a key-value line (has a colon)
  let colonPos = findUnquotedColon(content)
  if colonPos >= 0:
    # It's an object with first field on the hyphen line
    let rawKey = content[0 ..< colonPos].strip()
    let key = if rawKey.len >= 2 and rawKey[0] == '"' and rawKey[^1] == '"':
                unescapeString(rawKey[1 ..< rawKey.len - 1])
              else: rawKey
    let afterColon = content[colonPos + 1 .. ^1].strip()
    
    # The key might have an array header embedded: "key[N]{fields}:"
    let (isArrH, arrH) = tryParseArrayHeader(content)
    if isArrH:
      # This is an array field as first field of a list-item object
      let colonIdx2 = content.rfind(':')
      let afterC2 = content[colonIdx2 + 1 .. ^1].strip()
      var obj = newJObject()
      if afterC2.len > 0:
        obj[arrH.key] = decodeInlinePrimitiveArray(afterC2, arrH, s)
      elif arrH.fields.len > 0:
        obj[arrH.key] = decodeTabularRows(s, arrH, depth + 1)
      else:
        obj[arrH.key] = decodeArrayItems(s, arrH, depth)
      # Parse remaining sibling fields at depth
      while not s.atEnd and s.peek.depth >= depth:
        let nextLine = s.peek
        if nextLine.depth != depth: break
        # Parse as object field
        let nc = nextLine.content
        let nColon = findUnquotedColon(nc)
        if nColon < 0: break
        let nRawKey = nc[0 ..< nColon].strip()
        let nKey = if nRawKey.len >= 2 and nRawKey[0] == '"' and nRawKey[^1] == '"':
                     unescapeString(nRawKey[1 ..< nRawKey.len - 1])
                   else: nRawKey
        let nAfter = nc[nColon + 1 .. ^1].strip()
        s.advance()
        # Check for array header in sibling
        let (nIsH, nH) = tryParseArrayHeader(nc)
        if nIsH:
          let nC2 = nc[nc.rfind(':') + 1 .. ^1].strip()
          if nC2.len > 0:
            obj[nH.key] = decodeInlinePrimitiveArray(nC2, nH, s)
          else:
            obj[nH.key] = decodeArrayItems(s, nH, depth)
        elif nAfter.len == 0:
          if not s.atEnd and s.peek.depth > depth:
            obj[nKey] = decodeObject(s, depth + 1)
          else:
            obj[nKey] = newJObject()
        else:
          obj[nKey] = parsePrimitiveToken(nAfter)
      return obj

    # Simple key-value first field of list-item object
    var obj = newJObject()
    if afterColon.len == 0:
      if not s.atEnd and s.peek.depth > depth:
        obj[key] = decodeObject(s, depth + 1)
      else:
        obj[key] = newJObject()
    else:
      obj[key] = parsePrimitiveToken(afterColon)
    # Parse remaining sibling fields
    while not s.atEnd and s.peek.depth == depth:
      let nc = s.peek.content
      let nColon = findUnquotedColon(nc)
      if nColon < 0: break
      let nRawKey = nc[0 ..< nColon].strip()
      let nKey = if nRawKey.len >= 2 and nRawKey[0] == '"' and nRawKey[^1] == '"':
                   unescapeString(nRawKey[1 ..< nRawKey.len - 1])
                 else: nRawKey
      let nAfter = nc[nColon + 1 .. ^1].strip()
      s.advance()
      let (nIsH, nH) = tryParseArrayHeader(nc)
      if nIsH:
        let nC2 = nc[nc.rfind(':') + 1 .. ^1].strip()
        if nC2.len > 0:
          obj[nH.key] = decodeInlinePrimitiveArray(nC2, nH, s)
        else:
          obj[nH.key] = decodeArrayItems(s, nH, depth)
      elif nAfter.len == 0:
        if not s.atEnd and s.peek.depth > depth:
          obj[nKey] = decodeObject(s, depth + 1)
        else:
          obj[nKey] = newJObject()
      else:
        obj[nKey] = parsePrimitiveToken(nAfter)
    return obj

  # It's a primitive value
  return parsePrimitiveToken(content)

proc decode*(input: string, opts: DecodeOptions = defaultDecodeOptions()): JsonNode =
  let trimmed = input.strip(trailing = true, chars = {'\n', '\r'})
  if trimmed.len == 0:
    return newJObject()
  let (parsed, blanks) = parseLinesFromInput(trimmed, opts.indent, opts.strict)
  if parsed.len == 0:
    return newJObject()

  var state = DecoderState(lines: parsed, pos: 0, opts: opts, blankLineNumbers: blanks)

  # Root form detection (spec 5)
  let firstLine = parsed[0]
  if firstLine.depth == 0:
    let (isHeader, header) = tryParseArrayHeader(firstLine.content)
    if isHeader and header.key.len == 0:
      # Root array
      state.advance()
      let afterColon = firstLine.content[firstLine.content.rfind(':') + 1 .. ^1].strip()
      if afterColon.len > 0:
        return decodeInlinePrimitiveArray(afterColon, header, state)
      else:
        return decodeArrayItems(state, header, 0)

  # Single-line primitive check
  if parsed.len == 1:
    let content = parsed[0].content
    let (isHeader, _) = tryParseArrayHeader(content)
    let colonPos = findUnquotedColon(content)
    if not isHeader and colonPos < 0:
      return parsePrimitiveToken(content)

  # Check for two primitives at root (strict mode error per spec 5)
  if opts.strict and parsed.len >= 2:
    var allPrimitive = true
    for p in parsed:
      if p.depth != 0: allPrimitive = false; break
      let (isH, _) = tryParseArrayHeader(p.content)
      if isH: allPrimitive = false; break
      if findUnquotedColon(p.content) >= 0: allPrimitive = false; break
    if allPrimitive:
      raise newException(ToonError, "Two or more primitives at root depth in strict mode")

  # Object
  return decodeObject(state, 0)
```

**Note:** This is a large implementation. Add all forward declarations at the top. The critical helper procs are `findUnquotedColon`, `findFirstUnquoted`, `tryParseArrayHeader`. The decoder handles inline arrays by checking `afterColon` content from header lines.

- [ ] **Step 4: Run tests to verify they pass**

Run: `cd ntoon && nim r tests/test_decoder.nim`
Expected: All tests PASS.

- [ ] **Step 5: Commit**

```bash
git add src/ntoon/decoder.nim tests/test_decoder.nim
git commit -m "feat: implement decoder core with objects and primitives"
```

---

### Task 8: Decoder -- arrays and list items tests

**Files:**
- Modify: `ntoon/tests/test_decoder.nim`

- [ ] **Step 1: Add comprehensive array decoding tests**

Append to `tests/test_decoder.nim`:

```nim
suite "decode inline primitive arrays":
  test "decodes string array":
    let r = decode("tags[2]: reading,gaming")
    check r["tags"].len == 2
    check r["tags"][0] == newJString("reading")
  test "decodes number array":
    let r = decode("nums[3]: 1,2,3")
    check r["nums"][0] == newJInt(1)
  test "decodes empty array":
    let r = decode("items[0]:")
    check r["items"].len == 0
  test "decodes root primitive array":
    let r = decode("[3]: a,b,c")
    check r.kind == JArray
    check r.len == 3
  test "decodes empty root array":
    let r = decode("[0]:")
    check r.kind == JArray
    check r.len == 0

suite "decode tabular arrays":
  test "decodes uniform objects":
    let r = decode("items[2]{sku,qty,price}:\n  A1,2,9.99\n  B2,1,14.5")
    check r["items"][0]["sku"] == newJString("A1")
    check r["items"][0]["qty"] == newJInt(2)
    check r["items"][0]["price"] == newJFloat(9.99)
    check r["items"][1]["sku"] == newJString("B2")
  test "decodes root tabular":
    let r = decode("[2]{id}:\n  1\n  2")
    check r.kind == JArray
    check r[0]["id"] == newJInt(1)
    check r[1]["id"] == newJInt(2)

suite "decode nested arrays":
  test "decodes arrays of primitive arrays":
    let r = decode("pairs[2]:\n  - [2]: a,b\n  - [2]: c,d")
    check r["pairs"][0][0] == newJString("a")
    check r["pairs"][1][1] == newJString("d")

suite "decode non-uniform arrays":
  test "decodes list items with objects":
    let r = decode("items[2]:\n  - id: 1\n    name: First\n  - id: 2\n    name: Second\n    extra: true")
    check r["items"][0]["id"] == newJInt(1)
    check r["items"][1]["extra"] == newJBool(true)
  test "decodes empty object list item":
    let r = decode("items[3]:\n  - first\n  - second\n  -")
    check r["items"][2] == newJObject()
  test "decodes mixed types":
    let r = decode("items[3]:\n  - 1\n  - a: 1\n  - text")
    check r["items"][0] == newJInt(1)
    check r["items"][1]["a"] == newJInt(1)
    check r["items"][2] == newJString("text")

suite "decode objects-as-list-items (spec 10)":
  test "decodes tabular first field":
    let r = decode("items[1]:\n  - users[2]{id,name}:\n      1,Ada\n      2,Bob\n    status: active")
    check r["items"][0]["users"][0]["id"] == newJInt(1)
    check r["items"][0]["status"] == newJString("active")

suite "decode strict mode errors":
  test "throws on array length mismatch":
    expect(ToonError):
      discard decode("tags[2]: a,b,c")
  test "throws on list length mismatch":
    expect(ToonError):
      discard decode("items[1]:\n  - 1\n  - 2")
  test "throws on two root primitives in strict mode":
    expect(ToonError):
      discard decode("hello\nworld")

suite "decode numbers":
  test "decodes exponent forms":
    let r = decode("value: -1E+03")
    check r["value"].kind == JFloat
  test "decodes leading-zero as string":
    let r = decode("value: 05")
    check r["value"] == newJString("05")
  test "decodes negative zero":
    let r = decode("value: -0")
    check r["value"] == newJInt(0)

suite "decode delimiters":
  test "decodes tab-delimited array":
    let r = decode("tags[3\t]: a\tb\tc")
    check r["tags"].len == 3
    check r["tags"][0] == newJString("a")
  test "decodes pipe-delimited array":
    let r = decode("tags[3|]: a|b|c")
    check r["tags"].len == 3
```

- [ ] **Step 2: Run tests and fix failures iteratively**

Run: `cd ntoon && nim r tests/test_decoder.nim`

Fix each failure. The most likely issues:
- Inline array parsing: after parsing the header, `afterColon` must be extracted correctly. The header's colon position matters -- use the **last** colon in the header line (because URLs in values have colons).
- Tabular row disambiguation: `findFirstUnquoted(content, delimChar)` vs `findFirstUnquoted(content, ':')`.
- Depth tracking for objects-as-list-items: tabular rows at depth+2 vs sibling fields at depth+1.

- [ ] **Step 3: Commit**

```bash
git add tests/test_decoder.nim src/ntoon/decoder.nim
git commit -m "feat: complete decoder with all array forms and strict mode"
```

---

### Task 9: Public API and integration

**Files:**
- Create: `ntoon/src/ntoon.nim`

- [ ] **Step 1: Create the public API module**

```nim
## ntoon -- Token-Oriented Object Notation (TOON) encoder/decoder for Nim.
##
## Encode:
##   let toon = encode(%*{"name": "Ada", "tags": ["nim", "dev"]})
##
## Decode:
##   let json = decode("name: Ada\ntags[2]: nim,dev")

import std/json
export json

import ntoon/types
export types

import ntoon/encoder
export encode

import ntoon/decoder
export decode
```

- [ ] **Step 2: Verify the public API compiles**

Run: `cd ntoon && nim check src/ntoon.nim`
Expected: Success.

- [ ] **Step 3: Commit**

```bash
git add src/ntoon.nim
git commit -m "feat: add public API module"
```

---

### Task 10: Copy spec test fixtures and run conformance

**Files:**
- Create: `ntoon/tests/fixtures/encode/*.json` (copied from spec repo)
- Create: `ntoon/tests/fixtures/decode/*.json` (copied from spec repo)

- [ ] **Step 1: Copy fixture files**

```bash
cd ntoon
mkdir -p tests/fixtures/encode tests/fixtures/decode
# Download from toon-format/spec repo
for f in primitives objects arrays-primitive arrays-tabular arrays-nested arrays-objects delimiters whitespace; do
  gh api "repos/toon-format/spec/contents/tests/fixtures/encode/$f.json" --jq '.download_url' | xargs curl -sL > "tests/fixtures/encode/$f.json"
done
for f in primitives objects arrays-primitive arrays-tabular arrays-nested numbers delimiters whitespace root-form validation-errors blank-lines indentation-errors; do
  gh api "repos/toon-format/spec/contents/tests/fixtures/decode/$f.json" --jq '.download_url' | xargs curl -sL > "tests/fixtures/decode/$f.json"
done
```

- [ ] **Step 2: Write a fixture runner**

Add to `tests/test_encoder.nim` (or create a new `tests/test_fixtures.nim`):

```nim
# tests/test_fixtures.nim
import unittest
import std/[json, os, strutils]
import ../src/ntoon

proc runEncodeFixtures(fixturePath: string) =
  let data = parseJson(readFile(fixturePath))
  let tests = data["tests"]
  for t in tests:
    let name = t["name"].getStr
    test name:
      let input = t["input"]
      let expected = t["expected"].getStr
      var opts = defaultEncodeOptions()
      if t.hasKey("options"):
        let o = t["options"]
        if o.hasKey("indent"):
          opts.indent = o["indent"].getInt
        if o.hasKey("delimiter"):
          let d = o["delimiter"].getStr
          opts.delimiter = case d
            of "\t": delimTab
            of "|": delimPipe
            else: delimComma
      let result = encode(input, opts)
      check result == expected

proc runDecodeFixtures(fixturePath: string) =
  let data = parseJson(readFile(fixturePath))
  let tests = data["tests"]
  for t in tests:
    let name = t["name"].getStr
    let shouldError = t.getOrDefault("shouldError").getBool(false)
    test name:
      let input = t["input"].getStr
      var opts = defaultDecodeOptions()
      if t.hasKey("options"):
        let o = t["options"]
        if o.hasKey("indent"):
          opts.indent = o["indent"].getInt
        if o.hasKey("strict"):
          opts.strict = o["strict"].getBool
      if shouldError:
        expect(ToonError):
          discard decode(input, opts)
      else:
        let expected = t["expected"]
        let result = decode(input, opts)
        check result == expected

suite "spec encode fixtures":
  for file in walkFiles("tests/fixtures/encode/*.json"):
    let name = extractFilename(file).replace(".json", "")
    if name == "key-folding": continue  # skip v1.5 features for now
    suite name:
      runEncodeFixtures(file)

suite "spec decode fixtures":
  for file in walkFiles("tests/fixtures/decode/*.json"):
    let name = extractFilename(file).replace(".json", "")
    if name in ["path-expansion"]: continue  # skip v1.5 features
    suite name:
      runDecodeFixtures(file)
```

- [ ] **Step 3: Run conformance tests**

Run: `cd ntoon && nim r tests/test_fixtures.nim`

Record which tests pass and which fail. This is the first full conformance run.

- [ ] **Step 4: Commit fixtures and runner**

```bash
git add tests/fixtures/ tests/test_fixtures.nim
git commit -m "feat: add spec conformance test fixtures and runner"
```

---

### Task 11: Fix conformance failures

**Files:**
- Modify: `ntoon/src/ntoon/encoder.nim`
- Modify: `ntoon/src/ntoon/decoder.nim`
- Modify: `ntoon/src/ntoon/strhelpers.nim`

This task is iterative -- run the fixture tests, fix failures one category at a time.

- [ ] **Step 1: Run conformance and categorize failures**

Run: `cd ntoon && nim r tests/test_fixtures.nim 2>&1 | grep -E "FAIL|Error"`

Group failures by category: encoder vs decoder, primitives vs arrays vs objects.

- [ ] **Step 2: Fix encoder failures**

Common encoder issues to check:
- Number formatting: `0.000001` must not emit as `1e-06`. Use `formatFloat(f, ffDecimal, 16)` and strip trailing zeros.
- Float precision: `0.3333333333333333` must round-trip with full precision. Use 17 significant digits.
- The `%*` macro and `JsonNode` float handling: `newJFloat(14.5)` must emit `14.5` not `14.5000000000000000`.
- Tabular row values must use the active delimiter for quoting, not the document delimiter.
- Objects-as-list-items: empty arrays on hyphen line when first.

- [ ] **Step 3: Fix decoder failures**

Common decoder issues:
- Inline array on header line: must correctly extract `afterColon` from `key[N]: v1,v2`.
- Tabular header fields parsing: quoted field names must be unescaped.
- Strict mode blank line detection inside arrays.
- Object field key parsing when key itself contains brackets (fall through to key-value, not array header).

- [ ] **Step 4: Re-run conformance until all non-skipped tests pass**

Run: `cd ntoon && nim r tests/test_fixtures.nim`
Expected: All tests PASS (except deliberately skipped key-folding and path-expansion).

- [ ] **Step 5: Commit**

```bash
git add src/ntoon/encoder.nim src/ntoon/decoder.nim src/ntoon/strhelpers.nim
git commit -m "fix: resolve spec conformance failures"
```

---

### Task 12: Add nimble test task and final cleanup

**Files:**
- Modify: `ntoon/ntoon.nimble`

- [ ] **Step 1: Verify the nimble test task works**

Run: `cd ntoon && nimble test`
Expected: All 3 test files run and pass.

- [ ] **Step 2: Add a .gitignore**

```
# ntoon/.gitignore
nimcache/
bin/
*.exe
tests/nimcache/
```

- [ ] **Step 3: Initialize git repo**

```bash
cd ntoon && git init && git add -A && git commit -m "feat: ntoon - TOON encoder/decoder for Nim (v0.1.0)"
```

- [ ] **Step 4: Verify clean build from scratch**

```bash
cd /tmp && git clone /path/to/ntoon ntoon-test && cd ntoon-test && nimble test
```
Expected: All tests pass on a clean clone.
