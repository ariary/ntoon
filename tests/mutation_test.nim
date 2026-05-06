## Mutation testing for ntoon.
##
## Strategy: apply targeted mutations to source code, verify tests catch them.
## Each mutation that survives (tests still pass) indicates a test gap.
##
## We test by creating modified source files, compiling+running tests,
## and checking if they fail.

import std/[os, osproc, strutils, sequtils, json, times]

type
  Mutation = object
    file: string         # source file path (relative to project root)
    lineNum: int         # 1-based
    original: string     # original line content
    mutated: string      # mutated line content
    description: string  # what the mutation does

  MutationResult = object
    mutation: Mutation
    killed: bool         # true = tests caught it (good)
    output: string       # test output if survived

proc applyMutation(projectDir: string, m: Mutation): string =
  ## Apply mutation, return original file content for restoration.
  let path = projectDir / m.file
  let content = readFile(path)
  let lines = content.splitLines()
  var mutatedLines = lines
  mutatedLines[m.lineNum - 1] = m.mutated
  writeFile(path, mutatedLines.join("\n"))
  return content

proc restore(projectDir: string, file: string, content: string) =
  writeFile(projectDir / file, content)

proc runTests(projectDir: string): (bool, string) =
  ## Run all tests, return (passed, output).
  let cmd = "cd " & projectDir & " && nim r --hints:off tests/test_strhelpers.nim 2>&1 && nim r --hints:off tests/test_encoder.nim 2>&1 && nim r --hints:off tests/test_decoder.nim 2>&1 && nim r --hints:off tests/test_fixtures.nim 2>&1 && nim r --hints:off tests/test_mutations.nim 2>&1"
  let (output, exitCode) = execCmdEx(cmd, options = {poUsePath})
  return (exitCode == 0, output)

proc generateMutations(projectDir: string): seq[Mutation] =
  result = @[]

  # --- strhelpers.nim mutations ---
  let sh = "src/ntoon/strhelpers.nim"
  let shLines = readFile(projectDir / sh).splitLines()

  for i, line in shLines:
    let ln = i + 1
    let stripped = line.strip()

    # Skip comments, empty lines, imports
    if stripped.len == 0 or stripped.startsWith("#") or stripped.startsWith("import"): continue
    if stripped.startsWith("##"): continue

    # Mutation: negate boolean returns
    if "return true" in stripped and "proc" notin stripped:
      result.add(Mutation(file: sh, lineNum: ln, original: line,
        mutated: line.replace("return true", "return false"),
        description: "negate 'return true' to 'return false'"))
    if "return false" in stripped and "proc" notin stripped:
      result.add(Mutation(file: sh, lineNum: ln, original: line,
        mutated: line.replace("return false", "return true"),
        description: "negate 'return false' to 'return true'"))

    # Mutation: change == to != in conditions
    if "== 0" in stripped and "if" in stripped:
      result.add(Mutation(file: sh, lineNum: ln, original: line,
        mutated: line.replace("== 0", "!= 0"),
        description: "change '== 0' to '!= 0'"))
    if "== '\"'" in stripped and "if" in stripped:
      result.add(Mutation(file: sh, lineNum: ln, original: line,
        mutated: line.replace("== '\"'", "!= '\"'"),
        description: "negate quote check"))

    # Mutation: change escape characters
    if "of '\\\\':" in stripped:
      result.add(Mutation(file: sh, lineNum: ln, original: line,
        mutated: line.replace("of '\\\\':", "of 'x':"),
        description: "break backslash escape recognition"))
    if "of '\"':" in stripped and "result.add" notin stripped:
      result.add(Mutation(file: sh, lineNum: ln, original: line,
        mutated: line.replace("of '\"':", "of 'x':"),
        description: "break quote escape recognition"))

    # Mutation: remove quoting conditions
    if "return true" in stripped and ("s ==" in stripped or "s[0]" in stripped):
      result.add(Mutation(file: sh, lineNum: ln, original: line,
        mutated: "    discard # MUTANT: removed quoting condition",
        description: "remove a quoting condition"))

    # Mutation: break delimiter symbol
    if "of delimComma: \"\"" in stripped:
      result.add(Mutation(file: sh, lineNum: ln, original: line,
        mutated: line.replace("\"\"", "\",\""),
        description: "add comma to delimComma symbol (should be empty)"))

    # Mutation: break number formatting
    if "\"null\"" in stripped and "isNaN" in stripped:
      result.add(Mutation(file: sh, lineNum: ln, original: line,
        mutated: line.replace("\"null\"", "\"0\""),
        description: "change NaN/Inf result from 'null' to '0'"))
    if "\"0\"" in stripped and "0.0" in stripped and "return" in stripped:
      result.add(Mutation(file: sh, lineNum: ln, original: line,
        mutated: line.replace("\"0\"", "\"-0\""),
        description: "change zero formatting from '0' to '-0'"))

    # Mutation: break parsePrimitiveToken boolean/null
    if "== \"true\"" in stripped and "return" in line:
      result.add(Mutation(file: sh, lineNum: ln, original: line,
        mutated: line.replace("newJBool(true)", "newJBool(false)"),
        description: "swap true/false in parsePrimitiveToken"))
    if "== \"null\"" in stripped and "return" in line:
      result.add(Mutation(file: sh, lineNum: ln, original: line,
        mutated: line.replace("newJNull()", "newJBool(false)"),
        description: "return false instead of null"))

    # Mutation: break key quoting check
    if "{'A'..'Z', 'a'..'z', '_'}" in stripped:
      result.add(Mutation(file: sh, lineNum: ln, original: line,
        mutated: line.replace("{'A'..'Z', 'a'..'z', '_'}", "{'A'..'Z', 'a'..'z', '_', '-'}"),
        description: "allow hyphens in unquoted keys (wrong)"))

    # Mutation: break header format - remove delimiter symbol
    if "delimiterSymbol(delimiter)" in stripped:
      result.add(Mutation(file: sh, lineNum: ln, original: line,
        mutated: line.replace("delimiterSymbol(delimiter)", "\"\""),
        description: "remove delimiter symbol from header brackets"))

  # --- encoder.nim mutations ---
  let enc = "src/ntoon/encoder.nim"
  let encLines = readFile(projectDir / enc).splitLines()

  for i, line in encLines:
    let ln = i + 1
    let stripped = line.strip()
    if stripped.len == 0 or stripped.startsWith("#") or stripped.startsWith("import"): continue

    # Mutation: change indentation depth
    if "depth + 1" in stripped and "encodeObject" in stripped:
      result.add(Mutation(file: enc, lineNum: ln, original: line,
        mutated: line.replace("depth + 1", "depth"),
        description: "remove depth increment in nested object encoding"))
    if "depth + 2" in stripped and "indent(" in stripped:
      result.add(Mutation(file: enc, lineNum: ln, original: line,
        mutated: line.replace("depth + 2", "depth + 1"),
        description: "change depth+2 to depth+1 for tabular rows in list items"))

    # Mutation: change list item prefix
    if "\"- \"" in stripped and "lines.add" in stripped:
      result.add(Mutation(file: enc, lineNum: ln, original: line,
        mutated: line.replace("\"- \"", "\"\""),
        description: "remove '- ' prefix from list items"))

    # Mutation: break empty object encoding
    if "\"-\"" in stripped and "lines.add" in stripped and "prefix" in stripped:
      result.add(Mutation(file: enc, lineNum: ln, original: line,
        mutated: line.replace("\"-\"", "\"- \""),
        description: "change bare hyphen to hyphen-space for empty objects"))

    # Mutation: break tabular detection
    if "isTabular" in stripped and "tabularFields" in stripped and "let" in stripped:
      result.add(Mutation(file: enc, lineNum: ln, original: line,
        mutated: "    let tabularFields: seq[string] = @[]  # MUTANT: disable tabular",
        description: "disable tabular array detection"))

    # Mutation: break allPrimitive check
    if "allPrimitive(node)" in stripped and "if" in stripped:
      result.add(Mutation(file: enc, lineNum: ln, original: line,
        mutated: line.replace("allPrimitive(node)", "false"),
        description: "always use expanded format instead of inline"))

    # Mutation: break key: value spacing
    if "\": \"" in stripped and "encodedKey" in stripped:
      result.add(Mutation(file: enc, lineNum: ln, original: line,
        mutated: line.replace("\": \"", "\":\""),
        description: "remove space after colon in key-value"))

    # Mutation: break join with wrong separator
    if "join(\"\\n\")" in stripped:
      result.add(Mutation(file: enc, lineNum: ln, original: line,
        mutated: line.replace("join(\"\\n\")", "join(\" \")"),
        description: "join lines with space instead of newline"))

    # Mutation: break empty root object
    if "return \"\"" in stripped and "node.len == 0" in line:
      result.add(Mutation(file: enc, lineNum: ln, original: line,
        mutated: line.replace("return \"\"", "return \"{}\""),
        description: "return '{}' instead of '' for empty object"))

  # --- decoder.nim mutations ---
  let dec = "src/ntoon/decoder.nim"
  let decLines = readFile(projectDir / dec).splitLines()

  for i, line in decLines:
    let ln = i + 1
    let stripped = line.strip()
    if stripped.len == 0 or stripped.startsWith("#") or stripped.startsWith("import"): continue

    # Mutation: break root form detection
    if "return newJObject()" in stripped and "nonEmptyLines.len == 0" in line:
      result.add(Mutation(file: dec, lineNum: ln, original: line,
        mutated: line.replace("return newJObject()", "return newJArray()"),
        description: "return array instead of object for empty document"))

    # Mutation: break depth calculation
    if "spaces div indentSize" in stripped:
      result.add(Mutation(file: dec, lineNum: ln, original: line,
        mutated: line.replace("spaces div indentSize", "spaces"),
        description: "use raw spaces instead of depth calculation"))

    # Mutation: break strict mode checks
    if "raise toonError" in stripped and "length mismatch" in stripped.toLowerAscii:
      result.add(Mutation(file: dec, lineNum: ln, original: line,
        mutated: "      discard # MUTANT: skip length validation",
        description: "skip strict array length validation"))

    # Mutation: break tabular row disambiguation
    if "delimPos < colonPos" in stripped:
      result.add(Mutation(file: dec, lineNum: ln, original: line,
        mutated: line.replace("delimPos < colonPos", "delimPos > colonPos"),
        description: "invert tabular row disambiguation logic"))

    # Mutation: break empty object detection in list items
    if "content == \"-\"" in stripped:
      result.add(Mutation(file: dec, lineNum: ln, original: line,
        mutated: line.replace("content == \"-\"", "content == \"--\""),
        description: "break bare hyphen empty object detection"))

    # Mutation: break inline content detection
    if "header.inlineContent.len > 0" in stripped:
      result.add(Mutation(file: dec, lineNum: ln, original: line,
        mutated: line.replace("header.inlineContent.len > 0", "false"),
        description: "disable inline array content parsing"))

    # Mutation: break sibling field depth
    if "itemDepth + 1" in stripped and "parseSiblingFields" in stripped:
      result.add(Mutation(file: dec, lineNum: ln, original: line,
        mutated: line.replace("itemDepth + 1", "itemDepth"),
        description: "read siblings at wrong depth"))

    # Mutation: break delimiter parsing in header
    if "delimTab" in stripped and "content[pos] == '\\t'" in stripped:
      result.add(Mutation(file: dec, lineNum: ln, original: line,
        mutated: line.replace("delimTab", "delimComma"),
        description: "parse tab delimiter as comma"))

    # Mutation: negate hasKey
    if "hasKey = true" in stripped and "pos" in stripped:
      result.add(Mutation(file: dec, lineNum: ln, original: line,
        mutated: line.replace("hasKey = true", "hasKey = false"),
        description: "negate hasKey detection"))

    # Mutation: break quoted key parsing
    if "parseKeyFromRaw" in stripped and "unescapeString" in stripped:
      result.add(Mutation(file: dec, lineNum: ln, original: line,
        mutated: line.replace("unescapeString(rawKey[1 ..< ^1])", "rawKey"),
        description: "skip key unescaping"))

    # Mutation: break list item after-hyphen extraction
    if "content[2 .. ^1]" in stripped:
      result.add(Mutation(file: dec, lineNum: ln, original: line,
        mutated: line.replace("content[2 .. ^1]", "content[3 .. ^1]"),
        description: "off-by-one in list item content extraction"))

    # Mutation: break tabular field parsing depth
    if "hyphenDepth + 2" in stripped and "rowDepth" in stripped:
      result.add(Mutation(file: dec, lineNum: ln, original: line,
        mutated: line.replace("hyphenDepth + 2", "hyphenDepth + 1"),
        description: "wrong depth for tabular rows in list-item objects"))

when isMainModule:
  let projectDir = getCurrentDir()
  echo "Generating mutations..."
  let mutations = generateMutations(projectDir)
  echo "Generated ", mutations.len, " mutations"
  echo ""

  # First verify baseline passes
  echo "Verifying baseline tests pass..."
  let (basePass, baseOut) = runTests(projectDir)
  if not basePass:
    echo "FATAL: Baseline tests don't pass!"
    echo baseOut[max(0, baseOut.len - 500) .. ^1]
    quit(1)
  echo "Baseline OK"
  echo ""

  var survived: seq[Mutation] = @[]
  var killed = 0
  var compileErrors = 0
  var total = 0

  for i, m in mutations:
    total += 1
    let pct = (i * 100) div mutations.len
    stdout.write("\r[" & $pct & "%] Testing mutation " & $(i+1) & "/" & $mutations.len & ": " & m.description[0 .. min(50, m.description.len - 1)])
    stdout.flushFile()

    let original = applyMutation(projectDir, m)
    let (passed, output) = runTests(projectDir)
    restore(projectDir, m.file, original)

    if passed:
      survived.add(m)
    elif "Error:" in output and "FAIL" notin output and "[OK]" notin output:
      compileErrors += 1
      killed += 1  # compile error = effectively killed
    else:
      killed += 1

  echo ""
  echo ""
  echo "=== MUTATION TESTING RESULTS ==="
  echo "Total mutations:   ", total
  echo "Killed:            ", killed, " (", (killed * 100) div max(1, total), "%)"
  echo "Compile errors:    ", compileErrors
  echo "Survived:          ", survived.len, " (", (survived.len * 100) div max(1, total), "%)"
  echo "Mutation score:    ", (killed * 100) div max(1, total), "%"
  echo ""

  if survived.len > 0:
    echo "=== SURVIVING MUTANTS (test gaps!) ==="
    for i, m in survived:
      echo ""
      echo "--- Mutant #", i+1, " ---"
      echo "File: ", m.file, ":", m.lineNum
      echo "Description: ", m.description
      echo "Original:  ", m.original.strip()
      echo "Mutated:   ", m.mutated.strip()
  else:
    echo "All mutations killed! Test suite is robust."
