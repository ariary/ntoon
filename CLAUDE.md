# ntoon -- project guidelines

## What ntoon is

ntoon is a Nim implementation of the TOON (Token-Oriented Object Notation) specification. TOON is a compact, line-oriented, indentation-based serialization format for the JSON data model, designed for LLM prompts.

- **Spec repo:** https://github.com/toon-format/spec (canonical, version 3.0)
- **Reference implementation (TypeScript):** https://github.com/toon-format/toon
- **Spec test fixtures:** https://github.com/toon-format/spec/tree/main/tests/fixtures

## Spec compliance is the only goal

ntoon must faithfully implement the TOON spec. Every encoding and decoding behavior must match the spec. When in doubt, the spec is right and our code is wrong.

The spec test fixtures in `tests/fixtures/` are copied from `toon-format/spec`. They are the ground truth. If a fixture test fails, fix the implementation -- never modify the fixture.

### Keeping up with the spec

The spec evolves. When updating ntoon:

1. Check the spec repo for new versions: `gh api repos/toon-format/spec/releases/latest`
2. Re-download test fixtures: fetch from `toon-format/spec/tests/fixtures/`
3. Run `nimble test` and fix any new failures
4. Features we deliberately skip (for now): key folding (`keyFolding`), path expansion (`expandPaths`), streaming encode/decode

### What the spec covers

- **Sections 1-4:** Data model, number canonicalization, encoding normalization, decoding interpretation
- **Sections 5-6:** Root form detection, array header syntax (ABNF grammar)
- **Section 7:** String escaping (only `\\`, `\"`, `\n`, `\r`, `\t`), quoting rules, key encoding
- **Section 8:** Object encoding (indentation-based nesting)
- **Section 9:** Arrays -- inline primitive (9.1), arrays-of-arrays (9.2), tabular (9.3), mixed/expanded (9.4)
- **Section 10:** Objects as list items (depth +2 for tabular first field, +1 for siblings)
- **Section 11:** Delimiter scoping (comma/tab/pipe)
- **Section 12:** Indentation and whitespace invariants
- **Section 13:** Conformance requirements, encoder/decoder checklists
- **Section 14:** Strict mode error catalog

## Code structure

```
src/
  ntoon.nim              # Public API: encode(), decode()
  ntoon/
    types.nim            # Delimiter, EncodeOptions, DecodeOptions, ToonError
    strhelpers.nim       # Escaping, quoting, splitting, primitive parsing, headers
    encoder.nim          # JsonNode -> TOON string
    decoder.nim          # TOON string -> JsonNode
tests/
  test_strhelpers.nim    # Unit tests for string helpers
  test_encoder.nim       # Encoder tests
  test_decoder.nim       # Decoder tests
  test_fixtures.nim      # Spec conformance test runner
  fixtures/              # Copied from toon-format/spec (do NOT modify)
```

## Code style

- Nim 2.0+, no external dependencies (only `std/json`, `std/strutils`, `std/math`)
- Tests use `std/unittest`
- Run tests: `nimble test`
- No emojis in code or docs

## Rules

- Do not modify files under `tests/fixtures/` -- they come from the spec repo
- The public API is `encode(JsonNode, EncodeOptions): string` and `decode(string, DecodeOptions): JsonNode`
- Both use `std/json`'s `JsonNode` as the data model
- Number encoding must be canonical: no exponent notation, no trailing zeros, no leading zeros, `-0` becomes `0`
- Strict mode (default) must validate array lengths, indentation, and reject invalid escapes
- Encoder output must never have trailing spaces or trailing newlines
