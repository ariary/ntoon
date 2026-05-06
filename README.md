# ntoon

Nim implementation of [TOON](https://github.com/toon-format/spec) (Token-Oriented Object Notation) -- a compact serialization format for the JSON data model, designed for LLM prompts.

```
users[2]{id,name,role}:
  1,Alice,admin
  2,Bob,user
```

## Install

```bash
nimble install ntoon
```

## Usage

```nim
import ntoon

# Encode
let toon = encode(%*{
  "users": [
    {"id": 1, "name": "Alice", "role": "admin"},
    {"id": 2, "name": "Bob", "role": "user"}
  ],
  "count": 2
})
echo toon
# users[2]{id,name,role}:
#   1,Alice,admin
#   2,Bob,user
# count: 2

# Decode
let json = decode("name: Ada\ntags[2]: nim,dev")
echo json["name"]  # "Ada"
echo json["tags"]  # ["nim", "dev"]
```

## Options

```nim
# Custom delimiter (tab or pipe)
let opts = EncodeOptions(indent: 2, delimiter: delimTab)
echo encode(%*{"items": ["a", "b", "c"]}, opts)
# items[3	]: a	b	c

# Strict mode (default: on)
let decOpts = DecodeOptions(indent: 2, strict: false)
let json = decode(input, decOpts)
```

## Spec compliance

Implements [TOON spec v3.0](https://github.com/toon-format/spec). Passes 333/333 official conformance tests.

**Supported:** encode, decode, all 3 delimiters (comma/tab/pipe), strict mode, tabular arrays, objects-as-list-items, canonical number formatting.

**Not yet implemented:** key folding, path expansion, streaming.

## Test

```bash
nimble test
```
